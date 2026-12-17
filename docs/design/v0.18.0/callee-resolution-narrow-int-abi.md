# 関数呼び出しの呼び出し先の確定と、C ABIの境界でのint未満の整数の拡張（#785, #805）

LLVMでコードを生成する全ての出力先で、関数呼び出しの生成に関する2つの問題を直す。

- 対象の出力先
  - jit、native、wasm
  - `--target=baremetal-arm`、`--target=baremetal-x86`、`--target=uefi`
- #785: 実引数の型が仮引数の型と違う呼び出しと、インターフェース経由の呼び出しが、名前が「関数名_」で始まる別の関数を黙って呼ぶ
- #805: `extern "C"` の境界で、intより狭い整数（`tiny`、`short`、`utiny`、`ushort`、`char`、`bool`）の引数と戻り値が、Cの呼び出し規約どおりに拡張されない

jsは独自のコード生成を使うため、どちらの問題も起きず、この変更の影響も受けない。

## 問題

### 呼び出し先の取り違え（#785）

**観測**:

- `void item(ulong a)` と `void item_array(ulong n)` があるプログラムで、`item(5)` が `item_array` の本体を実行する
- 自由関数以外の呼び出しでも同じように誤る
  - メソッド（`d.put(5)` が `put_hex` を呼ぶ）
  - 静的メソッド（`Dev::make(5)` が `make_all` を呼ぶ）
  - importした関数と、モジュール名で修飾した呼び出し（`lib::put(7)`）
  - ジェネリック構造体のメソッド（`Cell<int>` の `c.put(7)` が `put_all` を呼ぶ）
- 選ばれる側の関数の仮引数の型は照合されない
  - `show(7)` が、真偽値を受け取る `show_flag` を呼んで `true` を出力する
  - 選ばれる側が構造体を受け取る場合は、LLVMの検証が `Call parameter type does not match function signature!` で失敗してコンパイルできない
  - 選ばれる側がどこからも呼ばれない場合は、jitが `Symbols not found` で停止する
- インターフェース値を経由した `s.size()` が、通常のメソッドの `size_all()` の結果を返す
- どの関数が選ばれるかは、プログラムにある関数の組み合わせで変わる

**原因**:

1. LLVMのコード生成の関数表（`MIRToLLVM::functions`）のキーは、MIRの関数名に仮引数の型の略号を連ねた「関数ID」（例: `item` に対して `item_u64`）だった
2. 呼び出し側は、実引数の型から同じ規則で関数IDを作り直して関数表を引いていた
3. MIRは整数の幅や符号の暗黙の変換を実引数に挿入しないため、`item(5)` の実引数（`int`）から作ったID（`item_i`）は、定義側のID（`item_u64`）と一致しない
4. 一致しない場合の代わりの探索が、関数表を「関数名 + `_`」の前方一致で走査し、最初に見つかった関数を呼び出し先にしていた
   - 関数表は順序の無いハッシュ表のため、`item_u64` と `item_array_u64` のどちらが先に見つかるかは関数の組み合わせで変わる
5. vtableの生成も、実装関数を関数IDではなくMIRの関数名で引くため完全一致せず、同じ前方一致の走査で別のメソッドを入れていた
   - テストスイートの中でも、標準ライブラリの `DefaultAllocator` のvtableの `alloc` の枠に `alloc_zeroed` が入っていた

### int未満の整数の拡張漏れ（#805）

**観測**:

- `extern "C"` で宣言したCの関数（`int c_tiny(signed char a)` 等）へ負の `tiny` や `short` を渡すと、Cの関数が誤った値を受け取る
  - arm64のmacOSのjitで、`c_short(-30000)` が `35536` を返し、`c_tiny(-100)` が `-O3` で `156` を返す
  - `--target=baremetal-x86` のQEMUで、`c_tiny(-100)` が `156`、`c_short(-30000)` が `35536` を返す
- Cから呼ばれたCmの関数の `tiny`、`short`、`utiny`、`ushort` の戻り値を、Cが誤った値として受け取る
  - arm64のmacOSのjitと `--target=baremetal-arm` のQEMUで、`ret_tiny(496)`（期待値は `-16`）が `496` として見える
- 生成したLLVM IRの宣言と定義に `signext` と `zeroext` が無い（clangは `declare i32 @c_tiny(i8 noundef signext)` と `define signext i8 @ret_tiny(i32 noundef %0)` を生成する）

**原因**:

1. 多くのC ABIは、intより狭い整数をレジスタで渡すときに、上位ビットを拡張しておく責任を渡す側に負わせる
   - x86_64のSystem V（clangとの事実上の互換）、arm64のmacOS、32bitのARM（AAPCS）、wasm32では、受け取る側は拡張済みとして値を読む
2. LLVMではこの約束を関数の宣言と呼び出しの `signext` と `zeroext` 属性で表し、属性が無いと渡す側は拡張する命令を生成しない
3. Cmのコード生成はこれらの属性を一切付けていなかったため、上位ビットに残った値がそのままCの関数へ渡り、Cmの関数の戻り値も拡張されずにCへ返っていた

## 採用した仕様

### 呼び出し先はMIRの関数名の完全一致で決める（#785）

- 関数表のキーをMIRの関数名にする
  - Cmは自由関数とメソッドのオーバーロードを持たない（`docs/design/CANONICAL_SPEC.md` の3.0節と4節）ため、MIRの関数名はプログラム内で一意で、LLVMの関数のシンボル名とも一致する
  - ただし、引数の数が同じで型だけが違うコンストラクタの多重定義は、MIRで同じ名前（`R__ctor_1` 等）になるため、この前提が成り立たない（#422、この変更では直さない）
  - 同じ名前の関数が複数現れた場合（標準ライブラリの `extern` 宣言の重複等）は、最初の関数だけを登録する
    - 後の関数の仮引数か戻り値の型が最初の関数と食い違う場合は、後の関数を黙って捨てずにコンパイルを止める（下記）
    - `extern` 宣言どうしは本体を持たず同じCの関数を指すため、型が食い違っても従来どおり最初の宣言を使う
- 直接呼び出しは、名前が完全に一致する関数だけを呼び出し先にする
  - 実引数の型と仮引数の型の違い（整数の幅や符号、整数から浮動小数点数）は、呼び出し先を探し直さずに、実引数を仮引数の型へ変換して吸収する
  - 符号なしの実引数（`utiny`、`ushort`、`uint`、`ulong`、`usize`、`char`、`bool`）はゼロ拡張し、それ以外は符号拡張する
- vtableの枠には、名前が完全に一致する実装関数だけを入れる
  - 同じ名前の関数が無い枠はnullにし、名前の似た別のメソッドでは埋めない
  - ジェネリック型の特殊化前のvtable（`Container<T>` に対するもの等）は、実装関数がMIRに無いため全ての枠がnullになる（従来も同じ）
- 名前の前方一致で関数を探す処理は全て削除する
  - 直接呼び出しの呼び出し先の解決
  - vtableの実装関数の検索
  - 外部関数の宣言（`declareExternalFunction`）

呼び出し先を一意に決められない場合は、別の関数を黙って呼ばずにコンパイルを止める。

- 同じ名前で仮引数か戻り値の型が違う関数がある場合は、関数を宣言する時点で内部エラーとして報告する
  - 例: `functions named 'R__ctor_1' have different parameter or return types: (*R, int) -> void and (*R, double) -> void; the callee cannot be determined (constructors of 'R' with the same number of parameters cannot yet be overloaded by parameter type)`
  - 括弧内の説明は、関数名がコンストラクタの名前（`<型名>__ctor_<引数の数>`）の場合だけ添える
  - 型はtypedefを解決してから比べるため、typedefを挟んで同じ型になる宣言どうしは食い違いとみなさない
  - プログラム全体の変換と、モジュールごとの変換（`CM_MODULE_CODEGEN=1`）のどちらでも同じように止まる
  - 型検査を通ったプログラムでこれが起きるのは #422 のコンストラクタの多重定義だけで、標準ライブラリ、テスト、サンプルには該当するコンストラクタが無い
- 名前が一致する関数があるのに実引数の数が合わない場合は、内部エラーとして報告する
  - 例: `call to 'f' passes 2 argument(s), but the function takes 1 parameter(s); the callee cannot be determined (in function 'main')`
  - 型検査を通ったプログラムでは通常起きない不整合で、テストスイート全体で一度も起きないことを確かめた
  - 例外として、ホストOSで動くターゲットの `main` はコード生成で `argc` と `argv` の仮引数を持つため、Cmのコードから `main()` を呼ぶとこの診断になる（#787、従来はコンパイラかプログラムが異常終了していた）
- どちらの内部エラーも、jitでは `内部エラー（codegen）: …`、それ以外の出力先では `LLVM コード生成エラー: …` として表示され、コンパイルが止まる
- プログラムにもランタイムにも無い外部シンボル（`exit` 等）は、従来どおり実引数の型から宣言してリンク時に解決する

### int未満の整数は渡す側が拡張し、受け取る側は拡張済みを仮定しない（#805）

LLVMの関数の宣言と呼び出しに、Cの型に対応する拡張属性を付ける。

| Cmの型 | 対応するCの型 | 属性 |
|---|---|---|
| `tiny` | `signed char` | `signext` |
| `short` | `short` | `signext` |
| `utiny` | `unsigned char` | `zeroext` |
| `ushort` | `unsigned short` | `zeroext` |
| `char` | `unsigned char`（Cmの `char` は符号なし） | `zeroext` |
| `bool` | `bool` | `zeroext` |

属性を付ける位置は、「渡す側が必ず拡張し、受け取る側は拡張済みを仮定しない」という方針で決める。

- `extern "C"` で宣言した関数の仮引数に付ける（呼び出す側のCmが拡張する）
- 本体を持つCmの関数の戻り値に付ける（返す側のCmが拡張する）
  - `export` してCから呼ばれる関数と、関数ポインタとしてCへ渡す関数の両方に効く
  - 本体の無い宣言（アセンブリやCで実装した関数の前方宣言）と、アセンブリの `ret` 命令で直接戻る関数（naked関数を含む）には付けない（戻り値はアセンブリが置いたレジスタの値そのもので、拡張を保証できない）
- 直接呼び出しの命令には、呼び出し先の宣言と同じ属性を付ける
- 関数ポインタ経由の呼び出しでは、関数ポインタの型の仮引数に付ける（呼び出し先がCの関数でも値が化けない）
- 次の位置には付けない
  - 本体を持つCmの関数の仮引数（拡張しない呼び出し元から呼ばれても値が化けないよう、受け取る側では拡張済みを仮定しない）
  - `extern "C"` で宣言した関数の戻り値（Cの関数が拡張したとは限らないため、受け取った側で拡張し直す）
  - 関数ポインタ経由の呼び出しの戻り値（同じ理由）

ターゲットごとの違いはLLVMが属性の意味として吸収するため、Cmのコード生成はターゲットで分岐しない。

- x86_64のSystem V、arm64のmacOS、32bitのARM、wasm32: 属性どおりに渡す側が拡張し、受け取る側の前提と一致する
- AArch64の汎用のAAPCS64（Linux等）とWindows x64（`--target=uefi`）: 受け取る側が自分で拡張する規約のため、渡す側の拡張は余分な1命令になるだけで害は無い
- 受け取る側では拡張済みを仮定しないため、GCCやMSVCでコンパイルしたCのように拡張せずに渡す呼び出し元とも正しく動く

## 検討した代替案

### #785

- MIRに整数の幅と符号の変換を挿入し、呼び出し側と定義側の関数IDを一致させる案は採らなかった
  - 変換の挿入漏れが1か所でもあれば同じ取り違えが再発し、前方一致の代わりの探索も残ってしまう
  - オーバーロードの無いCmでは、関数IDという仕組みそのものが不要である
- 前方一致の候補のうち、仮引数の型が実引数と合う関数を選ぶ案は採らなかった
  - 候補の関数の仮引数の型も実引数と一致しないことがあり（`item(5)` の `ulong` と `int`）、どの候補が正しいかを型から決められない
- 実装関数が見つからないvtableの枠を内部エラーにする案は採らなかった
  - ジェネリック型の特殊化前のvtableは実装関数を持たないまま出力され、使われないため、エラーにすると正しいプログラムがコンパイルできなくなる

### #805

- Cmの関数の仮引数にも属性を付け、受け取る側で拡張済みを仮定する案（clangの既定）は採らなかった
  - 標準ライブラリの高階関数のランタイム（C）は、`utiny`、`char`、`ushort` の配列の要素を `int8_t` や `int16_t` としてCmのコールバックへ渡す
  - AArch64のLinuxのclangやGCC、Windows x64のMSVCの呼び出し元は拡張しないため、受け取る側が仮定すると値が化ける
- `extern "C"` の関数の戻り値にも属性を付ける案は採らなかった
  - Cmの宣言の型が、Cの実際の型より狭いことがある（例: `libs/native/sync` はCで `int` を返す関数を `bool` として宣言している）
  - 属性が無い場合の費用は、受け取った側での拡張の1命令だけである
- ターゲットごとに属性の有無を切り替える案は採らなかった
  - 属性はABIの意味として常に正しく、ターゲットごとの扱いはLLVMが既に持っている（clangも全ターゲットで同じ属性を付ける）

## 期待出力の変更

#785の例（`tests/common/functions/resolve/width.cm` の一部）は次のとおり。

```
item(5)
put(10)
fl(-4)
```

- 従来は `item_array(5)`、`put_hex(10)`、`fl_x(-4)` を出力していた
- インターフェース値を経由した `s.size()` は、従来の `300`（`size_all()` の結果）ではなく `3` を返す

引数の数が同じで型だけが違うコンストラクタの多重定義（#422）を持つプログラムは、LLVMでコードを生成する出力先でコンパイルできなくなる。

- `self()`、`self(int)`、`self(double)`、`self(string)` を持つ構造体 `R` を `R()`、`R(5)`、`R(2.5)`、`R("x")` で作り、どのコンストラクタが動いたかを `0`〜`3` で表示する例
  - 従来は、最初のコンストラクタ（`self(int)`）の本体が3回とも実行され、`0 1 1 1` を出力していた
  - 引数が `long` と `string` の組でも、`R("x")` が `long` の本体を実行して誤った値を出力していた
  - この変更の後は、上記の内部エラー（`functions named 'R__ctor_1' have different parameter or return types: ...`）でコンパイルが止まる
- jsは独自のコード生成を使うため、従来どおりコンパイルでき、`0 1 1 1` を出力する
- 書き換え方
  - コンストラクタの引数の数を変える
  - 型ごとに別の名前の関数（`static` メソッド等）で値を作る

#805の例（`--target=baremetal-arm` のQEMUで、Cの関数が受け取った値と、Cが受け取ったCmの関数の戻り値を32bitの16進数で表示したもの）は次のとおり。

```
ffffff9c
ffff8ad0
fffffff0
ffff8000
000000f0
00008000
```

- 従来は `0000009c`、`00008ad0`、`000000f0`、`00008000`、`000000f0`、`00008000`（`-O3` では戻り値が `000001f0`、`00018000` 等）だった

生成するLLVM IRは次のように変わる。

```llvm
declare i32 @c_tiny(i8 signext)
declare i32 @c_sum(i8 signext, i16 signext, i8 zeroext, i16 zeroext)
define signext i8 @ret_tiny(i32 %arg0)
%0 = call i32 @c_tiny(i8 signext %load)
```

## 実装

- 関数表のキーと呼び出し先の解決（#785）
  - `src/internal/codegen/llvm/core/translate/program.cpp` — 宣言と本体生成のループで、関数表のキーをMIRの関数名にし、同名の関数は最初の1つだけを扱う（プログラム全体の変換とモジュールごとの変換の両方）
  - `src/internal/codegen/llvm/core/translate/signature.cpp` — 関数IDを作る `generateFunctionId` と `generateCallFunctionId` を削除する
    - 宣言のループで関数名を登録し、同じ名前で型の違う関数を内部エラーにする `registerFunctionName` を新設する
    - 比較とエラーの表示に使うシグネチャの表記（例: `(*R, int) -> void`）を作る `signatureText` を新設する
  - `src/internal/codegen/llvm/core/translate/function.cpp` — 本体を生成する関数を関数名で引き、宣言されていなければ内部エラーにする
  - `src/internal/codegen/llvm/core/terminator/invoke.cpp` — 直接呼び出しの呼び出し先を解決する `resolveDirectCallee` を新設し、前方一致の探索を削除する
  - `src/internal/codegen/llvm/core/interface.cpp` — vtableの実装関数とdtorを関数名の完全一致で引く
  - `src/internal/codegen/llvm/core/utils.cpp` — `declareExternalFunction` から前方一致の探索を削除する
  - `src/internal/codegen/llvm/core/terminator/dispatch.cpp` — 静的ディスパッチとプリミティブ型のimplの呼び出しで、関数表を `operator[]` ではなく `find` で引く（存在しない名前を空の項目として登録しない）
- int未満の整数の拡張（#805）
  - `src/internal/codegen/llvm/core/abi/extension.hpp`、`src/internal/codegen/llvm/core/abi/extension.cpp` — Cmの型から拡張属性を決める `narrowIntExtension` と、呼び出し先の宣言から呼び出し命令へ属性を写す `copyExtensionAttrs`
  - `src/internal/codegen/llvm/core/translate/signature.cpp` — 関数の宣言と定義へ属性を付ける `applyNarrowIntAbi`
  - `src/internal/codegen/llvm/core/terminator/invoke.cpp`、`src/internal/codegen/llvm/core/terminator/dispatch.cpp` — 呼び出しの命令へ属性を付ける
    - 直接呼び出し、クロージャの呼び出し、静的ディスパッチの呼び出しには、呼び出し先の宣言の属性を写す
    - 関数ポインタ経由の呼び出しには、関数ポインタの型の仮引数から属性を付ける

## テスト計画

- unitテスト: `tests/unit/codegen/llvm/abi/extension_test.cpp`
  - 型ごとの属性の対応表と、呼び出し命令へ写す属性が拡張属性だけであることを確かめる
- regressionテスト: `tests/regression/llvm/call_test.cpp`（ケースは `tests/regression/cases/llvm/`）
  - Cmのプログラムを型検査からLLVM IRまで変換し、直接呼び出しとvtableの呼び出し先が名前の一致する関数になることを確かめる
  - 呼び出し規約の異なる7つのターゲットで、属性が付くことを確かめる
    - ターゲットは、x86_64のLinux、arm64のmacOS、AArch64のLinux、`baremetal-arm`、`baremetal-x86`、`uefi`、wasm32
    - 確かめる位置は、`extern "C"` の宣言と呼び出し、Cmの関数の戻り値、関数ポインタ経由の呼び出し
  - アセンブリの `ret` 命令で直接戻る関数の戻り値に属性が付かないことを確かめる
  - MIRを書き換えて、型検査を通ったプログラムでは作れない状況でも名前の似た別の関数を選ばないことを確かめる
    - 名前が一致する関数があるのに実引数の数が合わない呼び出しは、内部エラーになる
    - vtableの実装関数が無い枠は、名前が前方一致する別のメソッドではなくnullになる
  - vtableの実装関数が名前の一致する関数になることの確認（`VtableEntryUsesExactImplementation`）は、正しい出力を確かめるだけである
    - 修正前の前方一致の探索も、ハッシュ表の順序でたまたま正しい関数を選ぶことがあり、このケースでは修正前のコードでも成功する
    - 取り違えの再発は、修正前に必ず失敗する上記の実装関数が無い枠のテストで検出する
  - 型だけが違う同じ引数の数のコンストラクタ（`overload.cm`、#422）が、関数名を示す内部エラーになることを確かめる
    - プログラム全体の変換と、MIRをモジュールに分けたモジュールごとの変換の両方で確かめる
    - モジュールごとの変換では、他のモジュールの関数を宣言するループで食い違いを見つける場合も確かめる
  - 同じ外部関数の `extern` 宣言を型を変えて2つ並べても、最初の宣言を使ってコンパイルできることを確かめる
- integrationテスト（jit、llvm、llvm-wasm、jsの全てで同じ期待値）
  - `tests/common/functions/resolve/` — 名前が「関数名_」で始まる関数と対にした呼び出し
    - 自由関数、メソッド、静的メソッド（`width.cm`、`method.cm`）
    - ジェネリック関数とジェネリック構造体のメソッド（`generic.cm`）
    - インターフェース経由の呼び出し（`vtable.cm`、`interface.cm`）
    - 仮引数の種類が違う関数と、呼ばれない関数（`sibling.cm`、`unused.cm`）
  - `tests/common/modules/callee/` — モジュール名で修飾した呼び出しと、選択importした関数の呼び出し
  - `tests/baremetal/allowed/callee.cm`、`tests/uefi/uefi_compile/callee.cm` — 従来はLLVMの検証で失敗していた呼び出しと、int未満の整数を受け渡す呼び出しがコンパイルできること
- 手動の確認（テストランナーはCのオブジェクトをリンクできないため）
  - arm64のmacOSのjitで、Cの共有ライブラリを読み込んで #805 の再現コードを実行する
  - `--target=baremetal-arm` と `--target=baremetal-x86` で、Cのオブジェクトとリンクした実行ファイルをQEMUで実行する
  - `--target=uefi` で、Cの `efi_main` からCmの関数を呼び、Cmから関数ポインタ経由でCの関数を呼ぶ実行ファイルをQEMUとOVMFで実行する

## 既知の残課題

- インターフェース値を経由したメソッドの呼び出しは、実引数を仮引数の型へ変換しない（#454）
  - vtableの枠は正しい実装関数になったが、`int` の実引数を `long` の仮引数へ渡すと、wasmで `indirect call type mismatch` になる
- 関数ポインタ経由の呼び出しは、実引数の整数の幅を仮引数の型へ変換しない（#730）
  - この変更は、int未満の整数の実引数へ拡張属性を付けるだけで、幅の変換には手を付けていない
- 引数の数が同じで型だけが違うコンストラクタの多重定義は、MIRで同じ名前になる（#422）
  - この変更では多重定義そのものは直さず、LLVMでコードを生成する出力先では関数名を示す内部エラーでコンパイルを止める
  - jsは従来どおり最初のコンストラクタを呼ぶ
- ランタイムの組み込み関数のうち、int未満の整数を受け取るもの（`cm_print_bool`、`cm_print_char`、`__builtin_array_includes_i16` 等）の宣言には拡張属性を付けていない
  - これらのCの関数は、拡張済みの値を受け取る前提でコンパイルされることがある（arm64のmacOSのclangは、`cm_print_bool` の `char` の真偽判定を32bitの比較にする）
  - Cmのコードから負の値や切り詰めた値を渡しても、誤った結果は再現していない
- `--target=uefi` では、`extern "C"` の宣言やインターフェースの実装があるプログラムで、`export` していない `efi_main` の本体が出力されない（#688 と同じ到達性の判定による。この変更の前後で同じ）
  - そのため、UEFIでの `extern "C"` の呼び出しの実行は、Cの `efi_main` から呼ぶ形でしか確かめていない
