# CM-MEM-01 型の大きさ、アライメント、フィールドの位置

[検証の項目の一覧](../lean-verification-items.md) の `CM-MEM-01` を、nativeバックエンドについて実装した内容を書く。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

- `__sizeof__` と `__alignof__` が返す値と、実際のデータの配置について、次の3つを確かめる
  - `__sizeof__(T)` と `__alignof__(T)` の値が、文書の規則から求めた値と一致すること
  - 実際の配置が、同じ規則から求めた値と一致すること
    - 構造体のフィールドの位置（入れ子の構造体のフィールドと、固定長配列のフィールドの要素を含む）
    - 配列の要素の間隔と、ポインタに整数を足したときに進む量
    - 変数、配列の要素、フィールドのアドレスが、アライメントの倍数であること
  - 値と実際の配置が、互いに食い違わないこと
    - 構造体の配列の、あるフィールドへ書いた値が、他のフィールド、隣の要素、配列の前後の変数の値を変えない
- 型は、197個である（下の「型」）
  - プリミティブの16個の型（整数の8つ、`isize`、`usize`、`bool`、`char`、浮動小数の4つ）
  - ポインタ、関数ポインタ、`string`、`cstring`、インターフェース値、スライス、リテラル型
  - 固定長配列（1次元から3次元）
  - ペイロードの無いenum、ペイロード付きenum、typedefユニオン（大きさとアライメントの値だけ）
  - 構造体の125個
    - 手で並びを決めた構造体
      - 同じ幅のフィールドだけのもの、幅の違うフィールドを混ぜたもの、フィールドが1つのもの、`bool` と `char` だけのもの
      - 2段と3段の入れ子（内側の構造体のアライメントが、外側に及ぶもの）
      - 固定長配列、ポインタ、関数ポインタ、`string`、インターフェース値、スライス、enum、typedefユニオン、リテラル型のフィールドを持つもの
    - 4つの整数の型のフィールドの、全ての並べ替え（24個）
    - 6つの型から2つを選んだフィールドの、全ての組（36個）
    - ジェネリック構造体の具体化（11個）と、それをフィールドに持つジェネリックでない構造体（5個）
- `__sizeof__` と `__alignof__` を書く場所は、次のとおりである
  - 式に直接書く形と、値を返すだけの関数にして呼ぶ形
  - `typedef` の別名を書く形
  - 定数の式として使う形（グローバルとローカルの `const`、グローバル変数と `static` の変数の初期化子、固定長配列の要素の数、算術の式、関数の実引数）
  - 式を渡す形（`sizeof(x)`）
  - ジェネリック関数の中の `__sizeof__(T)`
- 方法は、証明と、実行の照合である
  - 証明の対象は、`__sizeof__(T)` か `__alignof__(T)` を返すだけの関数である（IRでは、定数を返す関数になる）
  - 実際の配置（アドレスの差と、書いて読んだ値）は、実行の照合だけで確かめる
    - アドレスを整数へ変換する命令と、メモリの読み書きは、IRを読む部分（`lean/CmVerify/Target/Llvm/Translate.lean`）が対応していない

## 期待値の根拠

期待値は、`lean/CmVerify/Spec/Layout.lean` の `sizeOf`、`alignOf`、`offsetAt` で求める。
この項目で足した定義で、型を表す値から、`__sizeof__` と `__alignof__` が返す値と、構造体のフィールドの位置を決める。
文書が定めている規則だけを書いてあり、文書が値を定めていない型は、結果を規定しない（`none`）。
対象は、ポインタが64ビットのターゲット（nativeバックエンドの、macOSのarm64と、Linuxのx86_64）である。

| 定義 | 内容 |
|---|---|
| `Prim`、`Prim.name`、`Prim.all`、`Prim.size` | プリミティブの16個の型と、Cmのソースでの名前と、大きさ |
| `Ty` | 配置を決めるのに要る情報だけを持つ型（下の表） |
| `pointerSize`、`tagSize`、`minPayload` | ポインタの大きさ（`8`）、enumとユニオンのタグの大きさ（`4`）、ペイロードの領域の最低の大きさ（`8`） |
| `alignUp`、`larger` | ある数の倍数への切り上げと、2つの数の大きい方 |
| `taggedSize` | 最大のペイロードの大きさから、ペイロード付きenumとtypedefユニオンの大きさ（`4 + N`）を求める |
| `sizeOf`、`alignOf` | 型の大きさと、アライメント（文書が定めていなければ `none`） |
| `place`、`maxPayload` | 構造体のフィールドを順に置いたときの、終わりの位置とアライメントの最大。ペイロードの大きさの最大 |
| `offsets`、`offsetsFrom`、`offsetOf` | 構造体のフィールドの位置（構造体の先頭からのバイト数） |
| `offsetAt` | 入れ子の構造体のフィールドと、固定長配列の要素をたどった先の位置 |
| `word` | バイト数を、証明の定理で戻り値と比べるための、決まった幅のビット列にする |
| `Ty.term`、`termList` | 型を表す値を、定理に書くLeanの式にする |

`Ty` の構成子は、次のとおりである。

| 構成子 | 表す型 |
|---|---|
| `prim p` | プリミティブ |
| `pointer` | ポインタ（`T*` と `void*`。指す先の型は、配置に関係しない。インターフェースへのポインタは含めない） |
| `function` | 関数ポインタ |
| `text` | `string` と `cstring` |
| `slice` | スライス（`T[]`） |
| `interface` | インターフェース値 |
| `array elem len` | 固定長配列（`int[4][3]` は、`int[4]` を要素とする、長さ3の配列である） |
| `struct fields` | 構造体（フィールドの型を、宣言の順に並べる。ジェネリック構造体の具体化は、型引数を入れたフィールドの並びで表す） |
| `plainEnum` | ペイロードの無いenum |
| `tagged payloads` | 型引数を持たないペイロード付きenumと、typedefユニオン（ペイロードの型の並び） |
| `unspecified` | 文書が配置を定めていない型 |

検査は、型を、Cmのソースでの書き方と、`Ty` の値の組で持つ（`lean/CmVerify/Items/Cm/Mem01/Base.lean` の `CmTy`）。
検査のプログラムの文と、出力されるはずの行の両方を、この組から作る。
どの検査の期待値も、`sizeOf`、`alignOf`、`offsetAt` に、`Ty` の値を渡して求める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/variables.md` の「型のサイズ」
  - 表は、`tiny` と `utiny` を8bit、`short` と `ushort` を16bit、`int` と `uint` を32bit、`long` と `ulong` を64bit、`float` と `ufloat` を32bit、`double` と `udouble` を64bit、`bool` と `char` を8bitとしている
  - 「型のバイト数は `__sizeof__(型)`、アライメントは `__alignof__(型)` で取得できます。」
  - 「型引数を持たない」enumとtypedefユニオンの「サイズとアライメントは次の規則で決まり、全バックエンドで同じ値になります（v0.18.0）。」
  - 「ペイロード無しのenumは `int` と同じ4バイトです」
  - 「ペイロード付きのenumとtypedefユニオンは、4バイトのタグの後ろに、最大のペイロードを最低8バイトへ切り上げた領域が続きます」
  - 「アライメントはどちらも4です」
  - コードの例は、`enum Color { Red, Green, Blue }` の `__sizeof__` を `4`、`enum Shape { Circle(int), Rect(long) }` を `12`、`enum Slot { Empty, Full(Pair) }`（`Pair` は、`long` が2つの構造体）を `20`、`typedef IntOrChar = int | char;` を `12`、`__alignof__(Shape)` を `4` としている
- `docs/design/CANONICAL_SPEC.md` の10.17節（enum・typedefユニオンのサイズとアライメント）
  - 「`__sizeof__`と`__alignof__`は、enumとtypedefユニオンに対して次の値を返す（コード生成の実レイアウトと一致し、全バックエンドで共通）。」
  - 表は、ペイロード無しのenumの `__sizeof__` を「`4`（`int`と同じ）」、`__alignof__` を `4` とし、ペイロード付きenumとtypedefユニオンの `__sizeof__` を `4 + N`、`__alignof__` を `4` としている
  - 「ペイロード付きenumとtypedefユニオンのレイアウトは`{i32 tag, [N x i8] payload}`であり、`N`は最大のペイロードのサイズを最低8へ切り上げた値である。」
  - 「最大のペイロードが8バイト以下なら`N = 8`でサイズは`12`になる」
  - 「最大のペイロードが12バイトなら`N = 12`でサイズは`16`、16バイトなら`N = 16`でサイズは`20`になる」
  - 「ジェネリックenumの具体化（`Option<T>`など）には、この規則を適用しない。」
- `docs/architecture/codegen-native/mir-to-llvm.md` の「型マッピング」の表
  - `bool`、`tiny`、`utiny`、`char` は `i8`、`short` と `ushort` は `i16`、`int` と `uint` は `i32`、`long`、`ulong`、`isize`、`usize` は `i64` である
  - `string`、`cstring`、ポインタは `ptr`、スライスは `ptr`、固定長配列は `[N x elem]` である
  - インターフェースへのポインタは、「fat pointer構造体」である
- `docs/architecture/codegen/structs/struct-decl-access.md`
  - 「フィールドは宣言順のままLLVM型の要素順に並ぶ」
  - 「ネストした構造体はポインタではなく`%Point`そのものが埋め込まれる（値セマンティクス）」
  - 「パディングと合計サイズの計算はLLVM DataLayoutに一本化されている」
  - 「ジェネリック構造体は使用された型引数の組ごとに単相化され」、「独立したLLVM型が生成される」
- `docs/architecture/codegen/pointers-ffi/pointers.md`
  - 「`__sizeof__(T)` はDataLayoutに基づくコンパイル時定数に解決され」る
  - `struct Node { int value; Node* next; }` は、「`Node = { i32, ptr }` はパディング込みで16バイト」である
  - 「ジェネリクス内の `__sizeof__(T)` も単相化後に同様の定数へ落ちる」
  - 「関数ポインタ型 `int*(int, int)` も値としてはただの `ptr`」
  - 「ポインタ加算はC同様に要素サイズでスケーリングされ」る
  - 「ポインタと整数の相互変換は命令になり、`p as long` は `ptrtoint ptr %arg0 to i64`」になる
- `docs/tutorials/ja/basics/pointers.md`
  - 「ポインタ演算」は、「ポインタの加減算は、整数の型によらず要素単位で進みます。」としている
  - 「ポインタへのポインタ」は、ポインタの大きさを、「64bitのターゲットで8バイト、wasmなどの32bitのターゲットで4バイト」としている
  - 「実装状況」の表は、「`void*` / ポインタ⇔整数キャスト」の、LLVMの欄を「✅」としている
- `docs/architecture/codegen/operators/cast-is.md` の「ポインタと整数（ptrtoint/inttoptr）」
  - コードの例は、`ulong addr = p as ulong;` で、ポインタを整数にしている
- `docs/architecture/interface/dynamic-dispatch.md`
  - インターフェース値は、データへのポインタとvtableへのポインタの組（`{ptr data, ptr vtable}`）である
  - 「インターフェイス値の配列・スライスの要素strideはポインタ2個分である」
  - 「インターフェイスへのポインタ型`Shape*`も隠し領域を介さずfat pointer値そのものとして表現される」
- `docs/architecture/generics/monomorphization.md`
  - 特殊化した型の大きさとアライメントは、「自然アライメントのCレイアウトで再帰計算する」
- `docs/tutorials/ja/types/structs.md` と `docs/tutorials/en/types/structs.md` の「型のサイズ」
  - 日本語版は、「構造体のサイズは、全フィールドのサイズの合計です。」と書き、`int` が2つの `Point` に、「合計: 8 bytes」の注釈を付けている
  - 英語版は、「The size of a struct is the sum of the sizes of all its fields (plus padding).」と書いている
- `docs/tutorials/ja/types/typedef.md` の「関数引数・戻り値でのリテラル型」
  - 「文字列リテラル型は `string` として、整数リテラル型は `int` として扱われます。」
- `docs/architecture/types/union-types.md`
  - ユニオン型は、「実行時には`{i32 tag, [N x i8] payload}`のタグ付きunion構造体として表現される」
  - リテラル型のユニオンは、「実行時タグを持たず、基底型の値そのものとして扱われる。」
- `docs/architecture/slices/runtime-representation.md` と `docs/architecture/strings/representation.md`
  - スライスは、「Cm側の値としてはこのヘッダへのポインタ（`CmSlice*`）が受け渡される」
  - 「Cmの`string`はLLVMレベルでは素の`char*`（opaqueポインタ）」である
- `docs/architecture/memory/aggregate-copy.md`
  - 大きさとアライメントの計算は、「Array（要素サイズ×要素数）・ネスト構造体（フィールド再帰）・Union（最大バリアント）を正しく扱う」
- `docs/tutorials/ja/basics/arrays.md`
  - 「配列サイズにはコンパイル時定数の整数式も書けます」、「const名や `sizeof` を含む式も使えます。」
  - コードの例は、`int[sizeof(int)] d;` に、「int[4]（プリミティブ・ポインタ・その固定長配列のsizeof）」の注釈を付けている
  - 「多次元配列」は、「`int[4][3]` は「`int[4]` が3個」」としている
- `docs/tutorials/ja/stdlib/mem.md` の「型情報」
  - コードの例は、`uint s = size_of<int>();` に `4`、`uint a = align_of<double>();` に `8` の注釈を付けている
  - 表は、`size_of<T>()` と `align_of<T>()` の戻り値を、`uint` としている
- `docs/design/cm_grammar.md` の文法
  - 単項の式の規則に、`'sizeof' '(' type ')'` と `'sizeof' unary_expr` がある（型と、式の両方を書ける）
  - `__sizeof__` と `__alignof__` は、この文書に無い（`variables.md` の「型のサイズ」にある）

`__sizeof__` と `__alignof__` の結果の型は、`uint` である。

- 結果の型を書いた文書は無い（`mem.md` の表は、同じ値を返す `size_of<T>()` と `align_of<T>()` の戻り値を `uint` としている）
- 型エラーの文面で確かめた
  - `string s = __sizeof__(int);` は、`error: Type mismatch in variable declaration 's': expected 'string', got 'uint'` になる
  - `string t = __alignof__(int);` も、同じ文面で `got 'uint'` になる
- 証明の対象の関数は、戻り値の型を `ulong` にしたもの（`uint` からの拡大が入る）と、`uint` にしたものを用意した

### 規則

1. プリミティブの大きさは、「型のサイズ」の表のビット数を8で割った値である。`isize` と `usize` は `8` である
2. ポインタ、関数ポインタ、`string`、`cstring`、スライスの大きさは、ポインタの大きさ（`8`）である
3. インターフェース値の大きさは、ポインタ2個分（`16`）である
4. 固定長配列の大きさは、要素の大きさに要素の数を掛けた値で、アライメントは要素と同じである
5. 構造体は、フィールドを宣言の順に、それぞれの型のアライメントの倍数の位置へ置く。構造体のアライメントは、フィールドのアライメントの最大である。大きさは、最後のフィールドの終わりを、構造体のアライメントの倍数へ切り上げた値である
6. ペイロードの無いenumは、大きさもアライメントも `4` である
7. 型引数を持たないペイロード付きenumとtypedefユニオンは、大きさが `4 + N`（`N` は、最大のペイロードの大きさと `8` の大きい方）、アライメントが `4` である

- 規則1から規則4と、規則6、規則7は、`sizeOf` と `alignOf` の、型ごとの場合である
- 規則5は、`place`（大きさとアライメント）と、`offsetsFrom`（フィールドの位置）である
- 入れ子の構造体は、構造体そのものが埋め込まれるので、内側のフィールドの位置は、外側での位置に、内側での位置を足した値になる（`offsetAt`）
- 固定長配列の要素は、要素の大きさの間隔で並ぶ（`offsetAt`）
- ジェネリック構造体の具体化は、型引数を入れたフィールドの並びの構造体として、規則5で求める

実際の配置の検査は、規則の値から、次のことを期待する。

- 構造体のフィールドのアドレスと、構造体の先頭のアドレスの差は、`offsetAt` の値である
- 配列の隣り合う要素のアドレスの差と、ポインタに `1` を足したときに進む量は、`sizeOf` の値である
- 変数、配列の要素、フィールドのアドレスは、`alignOf` の値の倍数である

### 仕様に明記が無く、定義で決めた点

次の点は、上の文書に明記が無いか、文書の読み方が分かれる。
定義を人が確認するときに見てほしい点である。

- 構造体の配置（規則5）
  - 構造体のフィールドの位置と詰め物を、値で定めた文書は無い
  - 根拠にしたのは、次の4つである
    - `struct-decl-access.md` の「フィールドは宣言順のままLLVM型の要素順に並ぶ」と、「パディングと合計サイズの計算はLLVM DataLayoutに一本化されている」
    - `pointers.md` の、`int` とポインタの構造体が「パディング込みで16バイト」という例
    - `monomorphization.md` の「自然アライメントのCレイアウトで再帰計算する」
    - 英語版の `structs.md` の「(plus padding)」
  - 規則5は、LLVMのDataLayoutが、詰め物を指定しない構造体の型に使う配置を、そのまま書いたものである
    - 対象の2つのターゲット（arm64とx86_64）では、検査に使うプリミティブとポインタのアライメントが、大きさと同じである
  - 日本語版の `structs.md` の「構造体のサイズは、全フィールドのサイズの合計です。」とは、詰め物のある構造体で食い違う
    - `struct Mixed { tiny a; int b; tiny c; }` は、合計なら `6` で、規則5では `12` である
    - 例の `Point` は、`int` が2つで詰め物が無いので、どちらの読み方でも `8` である
    - この文に詰め物が抜けていることは、#545 が扱っている（文書の誤りで、nativeの出力の誤りではないので、既知の失敗にはしていない）
  - 今のnativeは、規則5の値を出力する（詰め物のある構造体の検査は、全て一致した）
  - 「合計」の読み方を採るなら、`place` と `offsetsFrom` の `alignUp` を外すことになる
- プリミティブとポインタのアライメント
  - アライメントの値を、型ごとに書いた表は無い
  - 大きさと同じ値（自然アライメント）とした
  - `monomorphization.md` の「自然アライメントのCレイアウト」、`pointers.md` の `Node` の例、`mem.md` の `align_of<double>()` の `8` に合う
- `isize` と `usize` の大きさ
  - 「型のサイズ」の表に、行が無い
  - `mir-to-llvm.md` の表（`i64`）から、`8` とした
- インターフェース値のアライメント
  - ポインタ2個の組なので、ポインタと同じ `8` とした
- リテラル型（`typedef Digit = 0 | 1 | 2 | 3;` と `typedef Method = "GET" | "POST";`）の配置
  - 大きさを書いた文書は無い
  - `typedef.md` の「文字列リテラル型は `string` として、整数リテラル型は `int` として扱われます。」と、`union-types.md` の「実行時タグを持たず、基底型の値そのものとして扱われる。」から、整数のリテラル型は `int` と同じ配置、文字列のリテラル型は `string` と同じ配置とした
  - `typedef.md` の文は、関数の引数と戻り値の説明の中にあり、`union-types.md` の文は、実行時の表現の説明である（`__sizeof__` の値を直接定めた文ではない）
  - 別の読み方は、リテラル型もtypedefユニオンの1つとして、10.17節の `4 + N` を当てる読み方である（整数のリテラル型は `12` になる）
    - この読み方は、`union-types.md` の「実行時タグを持たず」と合わない
  - 今のnativeは、整数のリテラル型の `__sizeof__` と `__alignof__` に、どちらの読み方とも違う `8` を返す（下の「既知の失敗」の #1087）
  - 文字列のリテラル型は、今のnativeも `8` を返し、検査は一致する
- インターフェースへのポインタの大きさ
  - `docs/tutorials/ja/basics/pointers.md` は、ポインタの大きさを「64bitのターゲットで8バイト」としている
  - `mir-to-llvm.md` の表と、`dynamic-dispatch.md` は、インターフェースへのポインタを、ポインタ2個の「fat pointer値そのもの」としている
  - どちらの値になるかが決まらないので、値は規定しない（`Ty.unspecified`）
  - 値を規定しなくても成り立つこと（`__sizeof__` の値と、配列の要素の間隔が同じであること）だけを確かめる（下の「大きさと実際の配置の一致」）
- `4 + N` が4の倍数にならないペイロード
  - 10.17節の表の `4 + N` と、`{i32 tag, [N x i8] payload}` という配置（アライメントが `4` なので、要素の間隔は4の倍数になる）の、どちらの値になるかが決まらない
  - 最大のペイロードが9バイトなら、表では `13` で、配置では `16` である
  - 値は規定せず、`__sizeof__` の値と、配列の要素の間隔が同じであることだけを確かめる
  - 今のnativeは、`__sizeof__` も、要素の間隔も `16` である
- フィールドの無い構造体と、要素の数が0の固定長配列
  - 大きさを定めた文書が無い（要素の数が0の配列は、書けるかどうかを定めた文書も無い）
  - 値は規定しない
  - フィールドの無い構造体は、`__sizeof__` の値と、配列の要素の間隔が同じであることだけを確かめる
- `sizeof` と `__sizeof__` の関係
  - `cm_grammar.md` にあるのは `sizeof` だけで、`variables.md` にあるのは `__sizeof__` だけである
  - 2つが同じ値を返すと書いた文書は無い
  - `arrays.md` の `int[sizeof(int)]` が `int[4]` であることから、`sizeof(型)` は、`__sizeof__(型)` と同じ値とした
- 式を渡す形（`sizeof(x)`、`__sizeof__(z)`）の値
  - `cm_grammar.md` の `'sizeof' unary_expr` から、式を書ける
  - 値を説明した文は無い
  - 式の型の大きさとした（変数は宣言した型、フィールドはフィールドの型、要素は要素の型）
- 配列の要素の間隔と、アドレスの倍数
  - 「配列の要素の間隔は、`__sizeof__` の値である」と書いた文は無い
  - 要素の間隔は、`aggregate-copy.md` の「Array（要素サイズ×要素数）」と、`pointers.md` の「要素サイズでスケーリング」から、要素の大きさとした
  - 「アライメント」の意味（その型の値のアドレスが、`__alignof__` の値の倍数であること）を説明した文は無い
  - 一般の意味のとおり、変数、要素、フィールドのアドレスが、`__alignof__` の値の倍数であることを確かめる

### 定義の確認

`lean/CmVerify/Spec/Layout/Test.lean` に、定義を `#guard` で確かめる例（74個）と、`example`（7個）を置いた（ビルドのたびに確かめる）。

- 文書に書かれた値
  - 「型のサイズ」の表の14個の型の大きさと、`isize` と `usize` の大きさ
  - `variables.md` の例の、`Color` の `4`、`Shape` の `12`、`Slot` の `20`、`IntOrChar` の `12`、`__alignof__(Shape)` の `4`
  - 10.17節の例の、`enum E { A(int), B }` と `typedef IL = int | long;` の `12` と、最大のペイロードが12バイトのときの `16`、16バイトのときの `20`
  - `pointers.md` の `Node` の `16` と、`structs.md` の `Point` の `8`
  - `arrays.md` の `int[4][3]` が、`int[4]` の3個分（`48`）であること
- 規則から手で決まる例
  - `struct Mixed { tiny a; int b; tiny c; }` の大きさ `12`、アライメント `4`、フィールドの位置 `0`、`4`、`8`
  - 同じフィールドを、幅の大きい順に並べると、詰め物が減ること
  - `struct Inner { tiny t; long l; }` をフィールドに持つ `struct Outer { tiny h; Inner i; short s; }` の大きさ `32` と、フィールドの位置（内側の構造体のアライメントが、外側に及ぶ）
  - 3段の入れ子の `struct Deep { tiny d; Outer o; tiny e; }` の `o.i.l` の位置が、`8 + 8 + 8` であること
  - フィールドが1つの構造体、`bool` と `char` だけの構造体、ポインタや `string` やスライスやインターフェース値やenumのフィールドを持つ構造体
  - 固定長配列、構造体の配列、配列のフィールドの大きさと、要素の位置
  - enumとユニオンの大きさが、変種の順によらず、最大のペイロードで決まること
- 結果を規定しない型
  - フィールドの無い構造体、要素の数が0の配列、`Ty.unspecified`
  - 最大のペイロードが9バイトのペイロード付きenum（大きさは規定せず、アライメントは `4` である）
  - 規定しない型を、フィールド、要素、ペイロードに持つ型
- 定義の性質を、24個の型から3個までを選んで並べた、全ての構造体（`24 + 24 * 24 + 24 * 24 * 24` 個）で調べたもの
  - 最初のフィールドが、先頭に置かれること
  - それぞれのフィールドの位置が、フィールドのアライメントの倍数であること
  - フィールドが、宣言の順に、重ならずに並ぶこと
  - 構造体のアライメントが、フィールドのアライメントの最大であること
  - 大きさが、アライメントの倍数で、最後のフィールドの終わりから、アライメントより小さい詰め物しか足さないこと
  - フィールドの間の詰め物が、次のフィールドのアライメントより小さいこと
  - `offsetAt` で1段だけたどった位置が、`offsetOf` と同じであること
  - 構造体を固定長配列にしたときの大きさが、構造体の大きさに要素の数を掛けた値であること
- 同じ幅のプリミティブだけを、1個から4個並べた構造体に、詰め物が無いこと
- 証明で使う形の式を、`simp only [cm_spec]` が、数まで計算できること（`example`）

検査の表の側にも、`#guard` を置いた（`lean/CmVerify/Items/Cm/Mem01.lean` と `lean/CmVerify/Items/Cm/Mem01/` の39個）。

- 組み合わせの数が、件数の下限と同じであること
- 全ての型に、`__sizeof__` と `__alignof__` の検査があり、全ての構造体に、フィールドの位置の検査があること
- 表の全ての型の大きさ、アライメント、フィールドの位置が、規則から決まること（値を規定しない型を、値を照合する検査に使っていない）
- 4つの整数の型を並べ替えた構造体が、どれも同じフィールドを持ち、大きさが並びで変わること
- 検査の名前と、まとまりの名前が、重ならないこと
- 証明の対象の関数が、どれも、実行の照合でも呼ばれること
- 値を書いて読む検査の値が、次の性質を持つこと
  - どのバイトも `1` から `127` の値で、同じ幅の値は、置き場所ごとに違う
  - 値は、型の幅に収まる
  - ループで読む構造体の、2バイト以上の置き場所の値は、下位の1バイトを除いても、要素ごとに違う
- 入れ子のフィールドを読む検査、型の値を作らない検査、`__alignof__` に型をそのまま書く検査が、検査ごとに別のまとまりであること

## 値の受け渡し

検査ごとに、型の宣言と、値を出力する文を作る。
次のコードは、生成したプログラムから、8つの検査が使う宣言と本体を抜き出したものである（検査の名前の注釈は、説明のために足した）。

```cm
struct Mixed { tiny a; int b; tiny c; }
struct Inner { tiny t; long l; }
struct Outer { tiny h; Inner i; short s; }
typedef AlIntX3 = int[3];
ulong sizeof_mixed() { return __sizeof__(Mixed); }

// size_mixed
println("{__sizeof__(Mixed)}");

// align_int_x3
println("{__alignof__(AlIntX3)}");

// sizeof_mixed
println("{sizeof_mixed()}");

// offset_outer
Outer v;
println("{(&v.h) as long - (&v) as long} {(&v.i) as long - (&v) as long} {(&v.i.t) as long - (&v) as long} {(&v.i.l) as long - (&v) as long} {(&v.s) as long - (&v) as long}");

// stride_outer
Outer[3] arr;
println("{(&arr[1]) as long - (&arr[0]) as long} {(&arr[2]) as long - (&arr[0]) as long}");

// advance_outer
Outer[3] arr;
Outer* p = &arr[0];
Outer* q = p + 1;
println("{q as long - p as long} {(p + 2) as long - p as long} {q as long - (&arr[1]) as long}");

// aligned_outer
tiny shift = 1 as tiny;
Outer v;
Outer[3] arr;
println("{(&v) as long % 8} {(&arr[1]) as long % 8} {(&arr[2]) as long % 8} {(&v.i) as long % 8} {(&v.i.l) as long % 8} {(&v.s) as long % 2}");
println("{shift}");

// store_mixed
long before = 72623859790382856 as long;
Mixed[2] arr;
long after = 1230066625199609624 as long;
arr[0].a = 4 as tiny;
arr[0].b = 187188578 as int;
arr[0].c = 18 as tiny;
arr[1].a = 25 as tiny;
arr[1].b = 540891767 as int;
arr[1].c = 39 as tiny;
println("{arr[0].a} {arr[0].b} {arr[0].c}");
println("{arr[1].a} {arr[1].b} {arr[1].c}");
arr[1].c = 81 as tiny;
arr[1].b = 1248265506 as int;
arr[1].a = 67 as tiny;
arr[0].c = 60 as tiny;
arr[0].b = 894594829 as int;
arr[0].a = 46 as tiny;
println("{arr[0].a} {arr[0].b} {arr[0].c}");
println("{arr[1].a} {arr[1].b} {arr[1].c}");
println("{before} {after}");
```

出力されるはずの行は、次のとおりである。

| 検査 | 期待する出力 | 求め方 |
|---|---|---|
| `size_mixed` | `12` | `sizeOf` |
| `align_int_x3` | `4` | `alignOf` |
| `sizeof_mixed` | `12` | `sizeOf`（証明の対象と同じ関数を、実行でも呼ぶ） |
| `offset_outer` | `0 8 8 16 24` | `offsetAt` に、フィールドの番号の並びを渡した値 |
| `stride_outer` | `32 64` | `sizeOf` と、その2倍 |
| `advance_outer` | `32 64 0` | `sizeOf` と、その2倍と、`0` |
| `aligned_outer` | `0 0 0 0 0 0` と `1` | アドレスを `alignOf` の値で割った余りは、どれも `0` である |
| `store_mixed` | `4 187188578 18`、`25 540891767 39`、`46 894594829 60`、`67 1248265506 81`、`72623859790382856 1230066625199609624` | 書いた値が、そのまま読める |

- `__sizeof__` と `__alignof__` の値は、文字列の補間で、10進の数として出力する
- アドレスそのものは、実行のたびに変わるので、出力しない
  - 出力するのは、2つのアドレスの差と、アドレスをアライメントで割った余りだけである
  - アドレスは、`&` で取ったポインタを、`as long` で整数にして求める
- `__alignof__` には、後ろに `[N]` や `[]` の付く型と、`*` が2つ以上付く型を、`typedef` の別名で書く
  - そのまま書く形は、今の `cm` では構文エラーになるので、別の検査（`align_direct_`）で確かめる
- `aligned_` の検査は、手前に `tiny` の変数を置く
  - 続く変数が、何もしなくてもアライメントの倍数の位置から始まる、ということが起きにくいようにしている
  - `tiny` の変数は、出力に使って、消されないようにする
  - アライメントが `1` の型と、アライメントが `1` のフィールドは、確かめることが無いので、式を作らない
- `store_` の検査は、構造体の配列の、全ての要素の全てのフィールドへ、置き場所ごとに違う値を書いてから読む
  - 1回目は、手前の置き場所から順に書く（後ろへの書き込みが、手前の値を変えないこと）
  - 2回目は、後ろの置き場所から順に、別の値を書く（手前への書き込みが、後ろの値を変えないこと）
  - 2回目を書く前に、1回目の値を読む（`-O3` では、読まれない代入が消えるので、読んでから次を書く）
  - 配列の前後に置いたローカル変数の値が、変わらないことも確かめる
  - 整数の値は、どのバイトも `1` から `127` の違う値にして、型の幅の全体を使う（上位が欠けたり、隣と重なったりすると、値が変わる）
  - 値を書くのは、整数、`bool`、`char` のフィールドである（浮動小数、ポインタ、`string` などのフィールドは、位置と大きさだけを確かめる）

生成するプログラムでは、検査ごとに、`void cmverify_case_N() { … }` という関数になる。
`main` は、検査の番号の行（`#N`）を出力してから、その関数を呼ぶ。
検査ごとに、別の関数の、別のスタックフレームになるので、ある検査のローカル変数は、他の検査の結果に影響しない。

この方法は、次のことが正しいことを前提にしている。

- 整数と `bool` の、文字列の補間での出力
- `&` でのアドレスの取得と、ポインタから `long` への変換と、`long` の引き算と余り
- ローカル変数への代入と、読み出し

配置の誤りと、この前提の誤りが、同じ出力になって打ち消し合うことは、考えにくい。
フィールドの位置は、アドレスの差（`offset_`）と、書いた値の読み出し（`store_`）の、2つの方法で確かめている。

## 組み合わせ

| 組み合わせ | 確かめること |
|---|---|
| `size_<型>`、`align_<型>` | 式に直接書いた `__sizeof__(T)` と `__alignof__(T)` の値 |
| `sizeof_<型>`、`alignof_<型>`、`sizeof32_<型>`、`alignof32_<型>` | `__sizeof__(T)` か `__alignof__(T)` を返すだけの関数の戻り値（証明と、実行の照合の両方） |
| `alias_<型>` | `typedef` の別名の `__sizeof__` と `__alignof__` の値 |
| `const_<場所>` | 定数の式として使ったときの値 |
| `expr_<形>` | 式を渡す形（`sizeof(x)`）と、`sizeof` と書く形の値 |
| `generic_value_<型>`、`generic_pointer_<型>`、`generic_second_<型>_<型>` | ジェネリック関数の中の `__sizeof__(T)` の値 |
| `generic_name_<型>`、`generic_array_<型>`、`generic_align_<型>` | ジェネリック関数の中の、今の `cm` で誤る形の値 |
| `example_<名前>` | 文書のコードの例 |
| `offset_<構造体>` | フィールドの位置 |
| `stride_<型>` | 配列の要素の間隔 |
| `advance_<型>` | ポインタに整数を足したときに進む量 |
| `aligned_<型>`、`aligned_global_<型>` | ローカル変数とグローバル変数の、アドレスがアライメントの倍数であること |
| `store_<構造体>` | フィールドと要素の値が重ならないこと（補間の中で、直接読む形） |
| `store_local_<構造体>` | フィールドと要素の値が重ならないこと（同じ型のローカル変数へ受けてから、出力する形） |
| `nested_direct_<構造体>` | ジェネリック構造体の具体化をフィールドに持つ構造体の、入れ子のフィールドを、補間の中で直接読む形 |
| `consistent_<形>` | 値を規定しない型の、`__sizeof__` の値と、配列の要素の間隔の一致 |
| `consistent_unused_<形>` | 型の値をどこでも作らない形の、`__sizeof__` の値と、配列の要素の間隔の一致 |
| `align_direct_<型>` | `__alignof__` に、`typedef` の別名を使わずに、型をそのまま書く形 |

- 型の語は、型の名前を小文字にして、`_` でつないだものである
  - `mixed` は `Mixed`、`int_x3` は `int[3]`、`int_x4_x3` は `int[4][3]`、`p_int` は `int*`、`pp_int` は `int**`、`slice_int` は `int[]`、`pair_tiny_long` は `Pair<tiny, long>` である
- 検査は、58個のまとまりにして、まとまりごとに1つのプログラムで動かす
  - 40個のまとまりは、種類と型の集まりごとに、幾つかの検査を1つのプログラムにする
  - 次の18件は、検査ごとに別のプログラムにする
    - ジェネリック構造体の具体化をフィールドに持つ構造体の、入れ子のフィールドを読む検査（`store_local_` の5件と、`nested_direct_` の5件）
      - 今の `cm` は、この読み出しで、読み出す先の変数の外へ書き込むことがあるので、同じプログラムの他の検査を巻き込まないようにする
    - 型の値をどこでも作らない形の検査（`consistent_unused_` の4件）
      - 同じ型のローカル変数が、同じプログラムのどこかにあると、結果が変わる
    - `__alignof__` に型をそのまま書く検査（`align_direct_` の4件）
      - 今の `cm` では構文エラーになり、同じプログラムの他の検査を動かせなくなる
- 既知の失敗に登録した検査は、枠組みが、同じまとまりの別のプログラムへ分ける

### 型

型は、197個である。
表の大きさとアライメントは、`Spec.Layout.sizeOf` と `Spec.Layout.alignOf` で求めた値で、位置は、`Spec.Layout.offsetAt` で求めた値である（表は、Leanの定義から作った）。

プリミティブは、16個である。

| 型 | 大きさ | アライメント |
|---|---|---|
| `bool` | 1 | 1 |
| `char` | 1 | 1 |
| `tiny` | 1 | 1 |
| `utiny` | 1 | 1 |
| `short` | 2 | 2 |
| `ushort` | 2 | 2 |
| `int` | 4 | 4 |
| `uint` | 4 | 4 |
| `long` | 8 | 8 |
| `ulong` | 8 | 8 |
| `isize` | 8 | 8 |
| `usize` | 8 | 8 |
| `float` | 4 | 4 |
| `double` | 8 | 8 |
| `ufloat` | 4 | 4 |
| `udouble` | 8 | 8 |

ポインタ、関数ポインタ、`string`、`cstring`、インターフェース値は、13個である。

| 型 | 大きさ | アライメント |
|---|---|---|
| `int*` | 8 | 8 |
| `void*` | 8 | 8 |
| `tiny*` | 8 | 8 |
| `long*` | 8 | 8 |
| `double*` | 8 | 8 |
| `Mixed*` | 8 | 8 |
| `int**` | 8 | 8 |
| `string*` | 8 | 8 |
| `AlFnBinary` | 8 | 8 |
| `AlFnVoid` | 8 | 8 |
| `string` | 8 | 8 |
| `cstring` | 8 | 8 |
| `Named` | 16 | 8 |

- `AlFnBinary` は `typedef AlFnBinary = int*(int, int);`、`AlFnVoid` は `typedef AlFnVoid = void*(long);` である（関数ポインタの型は、どの場所でも、`typedef` の別名で書く）
- `Named` は、`interface Named { int ident(); }` で、`struct Tagged { int id; }` が実装している

スライスは、5個である。

| 型 | 大きさ | アライメント |
|---|---|---|
| `int[]` | 8 | 8 |
| `long[]` | 8 | 8 |
| `tiny[]` | 8 | 8 |
| `Mixed[]` | 8 | 8 |
| `string[]` | 8 | 8 |

リテラル型は、2個である。

| 宣言 | 大きさ | アライメント |
|---|---|---|
| `typedef Digit = 0 \| 1 \| 2 \| 3;` | 4 | 4 |
| `typedef Method = "GET" \| "POST";` | 8 | 8 |

固定長配列は、21個である。

| 型 | 大きさ | アライメント |
|---|---|---|
| `int[3]` | 12 | 4 |
| `tiny[5]` | 5 | 1 |
| `long[2]` | 16 | 8 |
| `bool[7]` | 7 | 1 |
| `char[10]` | 10 | 1 |
| `short[3]` | 6 | 2 |
| `double[3]` | 24 | 8 |
| `float[5]` | 20 | 4 |
| `int[4][3]` | 48 | 4 |
| `tiny[2][3]` | 6 | 1 |
| `short[3][2][2]` | 24 | 2 |
| `Mixed[4]` | 48 | 4 |
| `Inner[2]` | 32 | 8 |
| `Outer[3]` | 96 | 8 |
| `AlPInt[3]` | 24 | 8 |
| `string[2]` | 16 | 8 |
| `Color[3]` | 12 | 4 |
| `Shape[2]` | 24 | 4 |
| `IntOrChar[2]` | 24 | 4 |
| `long[1]` | 8 | 8 |
| `Mixed[1]` | 12 | 4 |

- `AlPInt` は、`typedef AlPInt = int*;` である
- `Mixed`、`Inner`、`Outer`、`Color`、`Shape`、`IntOrChar` は、下の表の型である

enumとtypedefユニオンは、15個である。

| 宣言 | 大きさ | アライメント |
|---|---|---|
| `enum Color { Red, Green, Blue }` | 4 | 4 |
| `enum Level { Low = 1, Mid = 5, High = 10 }` | 4 | 4 |
| `enum Single { A(int), B }` | 12 | 4 |
| `enum Shape { Circle(int), Rect(long) }` | 12 | 4 |
| `enum Slot { Empty, Full(PairL) }` | 20 | 4 |
| `enum Cell { Blank, Filled(Triple), Mark(tiny) }` | 16 | 4 |
| `enum Small { Bit(bool), Byte(utiny), Nothing }` | 12 | 4 |
| `enum Token { Word(string), Number(double), End }` | 12 | 4 |
| `enum Crate { Loaded(Outer), Vacant }` | 36 | 4 |
| `typedef IntOrChar = int \| char;` | 12 | 4 |
| `typedef IntOrLong = int \| long;` | 12 | 4 |
| `typedef IntOrPair = int \| PairL;` | 20 | 4 |
| `typedef TinyOrTriple = tiny \| Triple;` | 16 | 4 |
| `typedef TextOrInt = string \| int;` | 12 | 4 |
| `typedef MaybeInt = int \| null;` | 12 | 4 |

- `PairL` は `struct PairL { long a; long b; }`、`Triple` は `struct Triple { int a; int b; int c; }`、`Outer` は下の表の構造体である
- ペイロードの構造体は、検査のプログラムに、同じ型のローカル変数を置く（下の「検査の作り方で避けた不具合」）

手で並びを決めた構造体は、44個である。

| 宣言 | 大きさ | アライメント | 位置 |
|---|---|---|---|
| `struct Point { int x; int y; }` | 8 | 4 | `.x` 0、`.y` 4 |
| `struct PairL { long a; long b; }` | 16 | 8 | `.a` 0、`.b` 8 |
| `struct Triple { int a; int b; int c; }` | 12 | 4 | `.a` 0、`.b` 4、`.c` 8 |
| `struct Bytes { tiny a; utiny b; tiny c; }` | 3 | 1 | `.a` 0、`.b` 1、`.c` 2 |
| `struct Shorts { short a; ushort b; }` | 4 | 2 | `.a` 0、`.b` 2 |
| `struct Wides { long a; ulong b; long c; }` | 24 | 8 | `.a` 0、`.b` 8、`.c` 16 |
| `struct Mixed { tiny a; int b; tiny c; }` | 12 | 4 | `.a` 0、`.b` 4、`.c` 8 |
| `struct Packed { int b; tiny a; tiny c; }` | 8 | 4 | `.b` 0、`.a` 4、`.c` 5 |
| `struct Lead { tiny a; tiny c; int b; }` | 8 | 4 | `.a` 0、`.c` 1、`.b` 4 |
| `struct Inner { tiny t; long l; }` | 16 | 8 | `.t` 0、`.l` 8 |
| `struct Trail { long l; tiny t; }` | 16 | 8 | `.l` 0、`.t` 8 |
| `struct Ladder { tiny a; short b; int c; long d; }` | 16 | 8 | `.a` 0、`.b` 2、`.c` 4、`.d` 8 |
| `struct Slide { long d; int c; short b; tiny a; }` | 16 | 8 | `.d` 0、`.c` 8、`.b` 12、`.a` 14 |
| `struct Zigzag { tiny a; long d; tiny b; long e; tiny c; }` | 40 | 8 | `.a` 0、`.d` 8、`.b` 16、`.e` 24、`.c` 32 |
| `struct Sizes { isize a; tiny b; usize c; }` | 24 | 8 | `.a` 0、`.b` 8、`.c` 16 |
| `struct Unsigned { utiny a; uint b; ushort c; ulong d; }` | 24 | 8 | `.a` 0、`.b` 4、`.c` 8、`.d` 16 |
| `struct OneTiny { tiny a; }` | 1 | 1 | `.a` 0 |
| `struct OneLong { long a; }` | 8 | 8 | `.a` 0 |
| `struct OneArray { int[3] a; }` | 12 | 4 | `.a` 0、`.a[0]` 0、`.a[2]` 8 |
| `struct Flags { bool b; char c; bool d; }` | 3 | 1 | `.b` 0、`.c` 1、`.d` 2 |
| `struct Letter { char c; bool b; }` | 2 | 1 | `.c` 0、`.b` 1 |
| `struct Reading { tiny t; double d; }` | 16 | 8 | `.t` 0、`.d` 8 |
| `struct Sample { float f; tiny t; }` | 8 | 4 | `.f` 0、`.t` 4 |
| `struct Wave { float f; double d; float g; }` | 24 | 8 | `.f` 0、`.d` 8、`.g` 16 |
| `struct Positive { tiny t; ufloat f; udouble d; tiny u; }` | 24 | 8 | `.t` 0、`.f` 4、`.d` 8、`.u` 16 |
| `struct Outer { tiny h; Inner i; short s; }` | 32 | 8 | `.h` 0、`.i` 8、`.i.t` 8、`.i.l` 16、`.s` 24 |
| `struct Deep { tiny d; Outer o; tiny e; }` | 48 | 8 | `.d` 0、`.o` 8、`.o.h` 8、`.o.i` 16、`.o.i.t` 16、`.o.i.l` 24、`.o.s` 32、`.e` 40 |
| `struct Twin { Mixed a; Mixed b; }` | 24 | 4 | `.a` 0、`.a.a` 0、`.a.b` 4、`.a.c` 8、`.b` 12、`.b.a` 12、`.b.b` 16、`.b.c` 20 |
| `struct Nest { tiny t; Mixed m; tiny u; Inner i; }` | 40 | 8 | `.t` 0、`.m` 4、`.m.a` 4、`.m.b` 8、`.m.c` 12、`.u` 16、`.i` 24、`.i.t` 24、`.i.l` 32 |
| `struct HasArray { tiny t; int[3] a; tiny u; }` | 20 | 4 | `.t` 0、`.a` 4、`.a[0]` 4、`.a[2]` 12、`.u` 16 |
| `struct HasGrid { tiny t; short[3][2] g; int u; }` | 20 | 4 | `.t` 0、`.g` 2、`.g[0]` 2、`.g[0][0]` 2、`.g[0][2]` 6、`.g[1]` 8、`.g[1][0]` 8、`.g[1][2]` 12、`.u` 16 |
| `struct HasItems { tiny t; Inner[2] items; tiny u; }` | 48 | 8 | `.t` 0、`.items` 8、`.items[0]` 8、`.items[0].t` 8、`.items[0].l` 16、`.items[1]` 24、`.items[1].t` 24、`.items[1].l` 32、`.u` 40 |
| `struct HasPointer { tiny t; int* p; tiny u; }` | 24 | 8 | `.t` 0、`.p` 8、`.u` 16 |
| `struct HasPointers { tiny t; void* v; int** pp; Mixed* m; tiny u; }` | 40 | 8 | `.t` 0、`.v` 8、`.pp` 16、`.m` 24、`.u` 32 |
| `struct HasFn { tiny t; AlFnBinary f; tiny u; }` | 24 | 8 | `.t` 0、`.u` 16 |
| `struct HasText { tiny t; string s; tiny u; }` | 24 | 8 | `.t` 0、`.s` 8、`.u` 16 |
| `struct HasCText { tiny t; cstring c; tiny u; }` | 24 | 8 | `.t` 0、`.c` 8、`.u` 16 |
| `struct Link { int value; void* next; }` | 16 | 8 | `.value` 0、`.next` 8 |
| `struct HasNamed { tiny t; Named n; tiny u; }` | 32 | 8 | `.t` 0、`.u` 24 |
| `struct HasColor { tiny t; Color c; tiny u; }` | 12 | 4 | `.t` 0、`.c` 4、`.u` 8 |
| `struct HasShape { tiny t; Shape s; long u; }` | 24 | 8 | `.t` 0、`.s` 4、`.u` 16 |
| `struct HasSlot { tiny t; Slot s; tiny u; }` | 28 | 4 | `.t` 0、`.s` 4、`.u` 24 |
| `struct HasUnion { tiny t; IntOrChar v; long u; }` | 24 | 8 | `.t` 0、`.v` 4、`.u` 16 |
| `struct HasCell { short s; Cell c; long l; }` | 32 | 8 | `.s` 0、`.c` 4、`.l` 24 |

- 位置の欄は、検査で位置を確かめる全ての置き場所である（入れ子の構造体のフィールドと、固定長配列のフィールドの、最初と最後の要素を含む）
- 関数ポインタのフィールド（`HasFn` の `.f`）と、インターフェース値のフィールド（`HasNamed` の `.n`）は、位置を確かめない（前後のフィールドの位置で確かめる）
  - 今の `cm` では、`&v.f` が、フィールドのアドレスではなく、関数ポインタの値そのものになる（関数ポインタの変数と配列の要素について、#892 が扱っている動作と同じである）
  - インターフェース値へのポインタは、`as long` で整数にできない（型エラーになる）

スライスのフィールドを持つ構造体は3個、リテラル型のフィールドを持つ構造体は2個である。

| 宣言 | 大きさ | アライメント | 位置 |
|---|---|---|---|
| `struct HasSliceInt { tiny t; int[] xs; tiny u; }` | 24 | 8 | `.t` 0、`.xs` 8、`.u` 16 |
| `struct HasSliceLong { tiny t; long[] xs; tiny u; }` | 24 | 8 | `.t` 0、`.xs` 8、`.u` 16 |
| `struct HasSliceTiny { tiny t; tiny[] xs; tiny u; }` | 24 | 8 | `.t` 0、`.xs` 8、`.u` 16 |
| `struct HasDigit { tiny t; Digit d; tiny u; }` | 12 | 4 | `.t` 0、`.d` 4、`.u` 8 |
| `struct HasMethod { tiny t; Method m; tiny u; }` | 24 | 8 | `.t` 0、`.m` 8、`.u` 16 |

`tiny`、`short`、`int`、`long` のフィールドを1つずつ持つ構造体は、全ての並べ替えの24個である（フィールドの名前は、`f0` から `f3`）。

| 構造体 | フィールドの型の並び | 大きさ | アライメント | 位置 |
|---|---|---|---|---|
| `PermTsil` | `tiny`、`short`、`int`、`long` | 16 | 8 | 0、2、4、8 |
| `PermStil` | `short`、`tiny`、`int`、`long` | 16 | 8 | 0、2、4、8 |
| `PermSitl` | `short`、`int`、`tiny`、`long` | 24 | 8 | 0、4、8、16 |
| `PermSilt` | `short`、`int`、`long`、`tiny` | 24 | 8 | 0、4、8、16 |
| `PermTisl` | `tiny`、`int`、`short`、`long` | 24 | 8 | 0、4、8、16 |
| `PermItsl` | `int`、`tiny`、`short`、`long` | 16 | 8 | 0、4、6、8 |
| `PermIstl` | `int`、`short`、`tiny`、`long` | 16 | 8 | 0、4、6、8 |
| `PermIslt` | `int`、`short`、`long`、`tiny` | 24 | 8 | 0、4、8、16 |
| `PermTils` | `tiny`、`int`、`long`、`short` | 24 | 8 | 0、4、8、16 |
| `PermItls` | `int`、`tiny`、`long`、`short` | 24 | 8 | 0、4、8、16 |
| `PermIlts` | `int`、`long`、`tiny`、`short` | 24 | 8 | 0、8、16、18 |
| `PermIlst` | `int`、`long`、`short`、`tiny` | 24 | 8 | 0、8、16、18 |
| `PermTsli` | `tiny`、`short`、`long`、`int` | 24 | 8 | 0、2、8、16 |
| `PermStli` | `short`、`tiny`、`long`、`int` | 24 | 8 | 0、2、8、16 |
| `PermSlti` | `short`、`long`、`tiny`、`int` | 24 | 8 | 0、8、16、20 |
| `PermSlit` | `short`、`long`、`int`、`tiny` | 24 | 8 | 0、8、16、20 |
| `PermTlsi` | `tiny`、`long`、`short`、`int` | 24 | 8 | 0、8、16、20 |
| `PermLtsi` | `long`、`tiny`、`short`、`int` | 16 | 8 | 0、8、10、12 |
| `PermLsti` | `long`、`short`、`tiny`、`int` | 16 | 8 | 0、8、10、12 |
| `PermLsit` | `long`、`short`、`int`、`tiny` | 24 | 8 | 0、8、12、16 |
| `PermTlis` | `tiny`、`long`、`int`、`short` | 24 | 8 | 0、8、16、20 |
| `PermLtis` | `long`、`tiny`、`int`、`short` | 24 | 8 | 0、8、12、16 |
| `PermLits` | `long`、`int`、`tiny`、`short` | 16 | 8 | 0、8、12、14 |
| `PermList` | `long`、`int`、`short`、`tiny` | 16 | 8 | 0、8、12、14 |

`char`、`tiny`、`short`、`int`、`long`、`double` から2つを選んだフィールドを持つ構造体は、全ての組の36個である（フィールドの名前は、`f0` と `f1`）。

| 構造体 | フィールドの型の並び | 大きさ | アライメント | 位置 |
|---|---|---|---|---|
| `DuoCc` | `char`、`char` | 2 | 1 | 0、1 |
| `DuoCt` | `char`、`tiny` | 2 | 1 | 0、1 |
| `DuoCs` | `char`、`short` | 4 | 2 | 0、2 |
| `DuoCi` | `char`、`int` | 8 | 4 | 0、4 |
| `DuoCl` | `char`、`long` | 16 | 8 | 0、8 |
| `DuoCd` | `char`、`double` | 16 | 8 | 0、8 |
| `DuoTc` | `tiny`、`char` | 2 | 1 | 0、1 |
| `DuoTt` | `tiny`、`tiny` | 2 | 1 | 0、1 |
| `DuoTs` | `tiny`、`short` | 4 | 2 | 0、2 |
| `DuoTi` | `tiny`、`int` | 8 | 4 | 0、4 |
| `DuoTl` | `tiny`、`long` | 16 | 8 | 0、8 |
| `DuoTd` | `tiny`、`double` | 16 | 8 | 0、8 |
| `DuoSc` | `short`、`char` | 4 | 2 | 0、2 |
| `DuoSt` | `short`、`tiny` | 4 | 2 | 0、2 |
| `DuoSs` | `short`、`short` | 4 | 2 | 0、2 |
| `DuoSi` | `short`、`int` | 8 | 4 | 0、4 |
| `DuoSl` | `short`、`long` | 16 | 8 | 0、8 |
| `DuoSd` | `short`、`double` | 16 | 8 | 0、8 |
| `DuoIc` | `int`、`char` | 8 | 4 | 0、4 |
| `DuoIt` | `int`、`tiny` | 8 | 4 | 0、4 |
| `DuoIs` | `int`、`short` | 8 | 4 | 0、4 |
| `DuoIi` | `int`、`int` | 8 | 4 | 0、4 |
| `DuoIl` | `int`、`long` | 16 | 8 | 0、8 |
| `DuoId` | `int`、`double` | 16 | 8 | 0、8 |
| `DuoLc` | `long`、`char` | 16 | 8 | 0、8 |
| `DuoLt` | `long`、`tiny` | 16 | 8 | 0、8 |
| `DuoLs` | `long`、`short` | 16 | 8 | 0、8 |
| `DuoLi` | `long`、`int` | 16 | 8 | 0、8 |
| `DuoLl` | `long`、`long` | 16 | 8 | 0、8 |
| `DuoLd` | `long`、`double` | 16 | 8 | 0、8 |
| `DuoDc` | `double`、`char` | 16 | 8 | 0、8 |
| `DuoDt` | `double`、`tiny` | 16 | 8 | 0、8 |
| `DuoDs` | `double`、`short` | 16 | 8 | 0、8 |
| `DuoDi` | `double`、`int` | 16 | 8 | 0、8 |
| `DuoDl` | `double`、`long` | 16 | 8 | 0、8 |
| `DuoDd` | `double`、`double` | 16 | 8 | 0、8 |

ジェネリック構造体の具体化は、11個である。

| 型 | 大きさ | アライメント | 位置 |
|---|---|---|---|
| `Pair<tiny, long>` | 16 | 8 | `.first` 0、`.second` 8 |
| `Pair<long, tiny>` | 16 | 8 | `.first` 0、`.second` 8 |
| `Pair<int, tiny>` | 8 | 4 | `.first` 0、`.second` 4 |
| `Pair<tiny, tiny>` | 2 | 1 | `.first` 0、`.second` 1 |
| `Pair<long, long>` | 16 | 8 | `.first` 0、`.second` 8 |
| `Both<int>` | 8 | 4 | `.x` 0、`.y` 4 |
| `Both<tiny>` | 2 | 1 | `.x` 0、`.y` 1 |
| `Both<long>` | 16 | 8 | `.x` 0、`.y` 8 |
| `Both<short>` | 4 | 2 | `.x` 0、`.y` 2 |
| `Trio<tiny, int, tiny>` | 12 | 4 | `.head` 0、`.body` 4、`.tail` 8 |
| `Trio<tiny, long, short>` | 24 | 8 | `.head` 0、`.body` 8、`.tail` 16 |

- 宣言は、`struct Pair<A, B> { A first; B second; }`、`struct Both<T> { T x; T y; }`、`struct Trio<A, B, C> { A head; B body; C tail; }` である

ジェネリック構造体の具体化をフィールドに持つ、ジェネリックでない構造体は、5個である。

| 宣言 | 大きさ | アライメント | 位置 |
|---|---|---|---|
| `struct Wrap { tiny t; Pair<tiny, long> p; tiny u; }` | 32 | 8 | `.t` 0、`.p` 8、`.p.first` 8、`.p.second` 16、`.u` 24 |
| `struct Nums { Both<int> v; int z; }` | 12 | 4 | `.v` 0、`.v.x` 0、`.v.y` 4、`.z` 8 |
| `struct Longs { Both<long> w; long z; }` | 24 | 8 | `.w` 0、`.w.x` 0、`.w.y` 8、`.z` 16 |
| `struct Tinies { tiny a; Both<tiny> w; short z; }` | 6 | 2 | `.a` 0、`.w` 1、`.w.x` 1、`.w.y` 2、`.z` 4 |
| `struct Mix { short s; Trio<tiny, int, tiny> q; long l; }` | 24 | 8 | `.s` 0、`.q` 4、`.q.head` 4、`.q.body` 8、`.q.tail` 12、`.l` 16 |

### 証明

- 証明の対象は、`__sizeof__(T)` か `__alignof__(T)` を返すだけの、240個の関数である
  - 106個の型について、戻り値の型が `ulong` の `sizeof_<型>` と `alignof_<型>`（`uint` から `ulong` への拡大が入る）
  - 14個の型について、戻り値の型が `uint` の `sizeof32_<型>` と `alignof32_<型>`
- 106個の型は、次のとおりである
  - プリミティブの16個
  - `int*`、`void*`、`Mixed*`、`int**`、関数ポインタの `AlFnBinary`、`string`、`cstring`、インターフェース値の `Named`、スライスの `long[]`
  - 固定長配列の `int[3]`、`tiny[5]`、`int[4][3]`、`Mixed[4]`、`Outer[3]`、`Shape[2]`
  - 手で並びを決めた構造体の44個
  - ジェネリック構造体の具体化の11個と、それをフィールドに持つ構造体の5個
  - enumとtypedefユニオンの15個
- 14個の型は、`tiny`、`long`、`int*`、`Named`、`int[3]`、`Mixed`、`Inner`、`Outer`、`Deep`、`Pair<tiny, long>`、`Color`、`Shape`、`Slot`、`IntOrChar` である
- 関数は仮引数を持たないので、量化する値は無い
- 定理は、関数が実行時エラーで止まらないことと、戻り値が、型を表す値に `Spec.Layout.sizeOf` か `Spec.Layout.alignOf` を当てた式の値と一致することを述べる
  - `sizeof_mixed` の定理の右辺は、`Spec.Layout.word 64 (Spec.Layout.sizeOf (Spec.Layout.Ty.struct [(Spec.Layout.Ty.prim Spec.Layout.Prim.tiny), (Spec.Layout.Ty.prim Spec.Layout.Prim.int), (Spec.Layout.Ty.prim Spec.Layout.Prim.tiny)]))` である
  - 定理の右辺には、数を書かない（規則の定義が、型を表す値から数を計算する）
- IRは、どちらの最適化レベルでも、定数を返す関数になる
  - `sizeof_mixed` の `-O0` のIRは、`store i32 12` で変数へ入れた値を、`i64` へ拡大して返す
  - `-O3` のIRは、`ret i64 12` である
- 同じ関数を、実行の照合でも呼ぶ（`probe-plain`、`probe-records`、`probe-generics` のまとまり）
- 次の型は、証明の対象にせず、実行の照合だけで確かめる
  - 並べ替えで作った60個の構造体（証明の数を抑える。同じ規則の値を、手で並びを決めた44個の構造体で証明している）
  - 残りのポインタ、固定長配列、スライス
  - リテラル型と、スライスやリテラル型のフィールドを持つ構造体
- 今の `cm` が誤った値を返す型（要素のアライメントが `8` でないスライス、整数のリテラル型、それらをフィールドに持つ構造体）は、証明の対象に入っていない
  - これらの型の誤りは、実行の照合の `size_` と `align_` が、失敗として検出する

### `__sizeof__` と `__alignof__` の値

197個の型の全てについて、`size_<型>` と `align_<型>` を作る（394件）。
型の集まりごとに、10個のまとまりにする。

| まとまり | 型 | 件数 |
|---|---|---|
| `size-prims` | プリミティブの16個 | 32 |
| `size-pointers` | ポインタ、関数ポインタ、`string`、`cstring`、インターフェース値の13個 | 26 |
| `size-slices` | スライスの5個と、スライスのフィールドを持つ構造体の3個 | 16 |
| `size-literals` | リテラル型の2個と、リテラル型のフィールドを持つ構造体の2個 | 8 |
| `size-arrays` | 固定長配列の21個 | 42 |
| `size-enums` | enumとtypedefユニオンの15個 | 30 |
| `size-records` | 手で並びを決めた構造体の44個 | 88 |
| `size-perms` | 4つの整数の型を並べ替えた構造体の24個 | 48 |
| `size-duos` | 2つのフィールドの組の構造体の36個 | 72 |
| `size-generics` | ジェネリック構造体の具体化の11個と、それをフィールドに持つ構造体の5個 | 32 |

`typedef` の別名（`alias_`）は、10件である。
別名の `__sizeof__` と `__alignof__` を、1行に出力する。

| 検査 | 宣言 | 期待する出力 |
|---|---|---|
| `alias_tiny` | `typedef SameTiny = tiny;` | `1 1` |
| `alias_long` | `typedef SameLong = long;` | `8 8` |
| `alias_double` | `typedef SameDouble = double;` | `8 8` |
| `alias_mixed` | `typedef SameMixed = Mixed;` | `12 4` |
| `alias_outer` | `typedef SameOuter = Outer;` | `32 8` |
| `alias_pair_tiny_long` | `typedef SamePairTinyLong = Pair<tiny, long>;` | `16 8` |
| `alias_color` | `typedef SameColor = Color;` | `4 4` |
| `alias_shape` | `typedef SameShape = Shape;` | `12 4` |
| `alias_int_or_char` | `typedef SameIntOrChar = IntOrChar;` | `12 4` |
| `alias_p_int` | `typedef SamePInt = AlPInt;`（別名の別名） | `8 8` |

定数の式として使う形（`const_`）は、12件である。

| 検査 | 書く場所 | 期待する出力 |
|---|---|---|
| `const_global_uint` | グローバルの `const uint`（`const uint G_MIXED_SIZE = __sizeof__(Mixed);` と `const uint G_OUTER_ALIGN = __alignof__(Outer);`） | `12 8` |
| `const_global_ulong` | グローバルの `const ulong`（`__sizeof__(Outer)` と `__alignof__(Deep)`） | `32 8` |
| `const_global_int` | グローバルの `const int` と `const long`（`__sizeof__(Inner)` と `__sizeof__(Shape)`） | `16 12` |
| `const_local` | ローカルの `const`（`__sizeof__(Deep)`、`__alignof__(Mixed)`、`__sizeof__(Mixed[4])`） | `48 4 48` |
| `const_global_variable` | グローバル変数の初期化子（`__sizeof__(Outer)`、`__sizeof__(Slot)`、`__alignof__(Slot)`） | `32 20 4` |
| `const_static_variable` | `static` の変数の初期化子（`__sizeof__(Outer)` と `__alignof__(Outer)`） | `32 8` |
| `const_arithmetic` | 算術の式（`__sizeof__(Mixed) * 2`、`__sizeof__(Mixed) as ulong + __sizeof__(Outer) as ulong`、`__sizeof__(Mixed) + __alignof__(Mixed)`） | `24 44 16` |
| `const_argument` | 関数の実引数（`pass_size(__sizeof__(Inner))` と `pass_size(__alignof__(Inner))`。`pass_size` は、`1` を足して返す） | `17 9` |
| `const_array_length_int` | 固定長配列の要素の数（`int[sizeof(int)] d;` の `d.len()` と `__sizeof__(d)`） | `4 16` |
| `const_array_length_prims` | 固定長配列の要素の数（`tiny[sizeof(long)]`、`tiny[sizeof(short) + 1]`、`tiny[sizeof(double) * 2]`、`tiny[sizeof(tiny)]` の `len()`） | `8 3 16 1` |
| `const_array_length_pointer` | 固定長配列の要素の数（`tiny[sizeof(int*)]` と `tiny[sizeof(int[3])]` の `len()`） | `8 12` |
| `const_array_length_field` | フィールドの固定長配列の要素の数（`struct Buffer { tiny[sizeof(long)] raw; tiny tail; }` の `raw.len()`、`__sizeof__(Buffer)`、`tail` の位置） | `8 9 8` |

- 固定長配列の要素の数に書くのは、`arrays.md` の例の注釈のとおり、プリミティブ、ポインタ、その固定長配列の `sizeof` だけである
- `const int` と `const long` とグローバル変数の `ulong` へ入れる形は、`uint` からの暗黙の変換が入る（値は、どの型でも表せる）

式を渡す形と、`sizeof` と書く形（`expr_`）は、4件である。

| 検査 | 式 | 期待する出力 |
|---|---|---|
| `expr_variable` | `Inner x; long y = 0; Outer z;` の、`sizeof(x)`、`sizeof(y)`、`__sizeof__(z)` | `16 8 32` |
| `expr_field` | `Outer z;` の、`sizeof(z.i)`、`sizeof(z.i.l)`、`sizeof(z.h)`、`sizeof(z.s)` | `16 8 1 2` |
| `expr_array` | `int[3] a; Mixed[4] b;` の、`sizeof(a)`、`sizeof(b)`、`sizeof(a[0])`、`sizeof(b[1])` | `12 48 4 12` |
| `expr_keyword` | `sizeof(Mixed)`、`sizeof(long)`、`sizeof(Shape)`、`sizeof(int[3])` | `12 8 12 12` |

ジェネリック関数の中の `__sizeof__(T)`（`generic_`）は、30件である。
`pointers.md` の「ジェネリクス内の `__sizeof__(T)` も単相化後に同様の定数へ落ちる」から、型引数の大きさになる。

| 検査 | 関数 | 型引数 | 件数 |
|---|---|---|---|
| `generic_value_<型>` | `<T> uint size_by_value(T x) { return __sizeof__(T); }` | `tiny`、`short`、`int`、`long`、`double`、`bool`、`char`、`Mixed`、`Inner`、`Outer`、`Deep` | 11 |
| `generic_pointer_<型>` | `<T> uint size_by_pointer(T* p) { return __sizeof__(T); }` | `tiny`、`short`、`int`、`long`、`double`、`bool`、`char`、`Mixed`、`Inner`、`Outer` | 10 |
| `generic_second_<型>_<型>` | `<T, U> uint size_of_second(T x, U y) { return __sizeof__(U); }` | `tiny` と `long`、`long` と `tiny`、`int` と `short` | 3 |
| `generic_name_<型>` | `<Elem> uint size_by_name(Elem x) { return __sizeof__(Elem); }` | `tiny`、`int` | 2 |
| `generic_array_<型>` | `<T> uint size_of_four(T x) { return __sizeof__(T[4]); }` | `tiny`、`int` | 2 |
| `generic_align_<型>` | `<T> uint align_by_value(T x) { return __alignof__(T); }` | `tiny`、`int` | 2 |

- 型引数は、実引数の型から決まる形だけにする（`size_by_value(x)`。明示した型引数は、下の「対象にしないもの」）
- 下の3つの関数の6件は、今の `cm` で誤る形である（下の「既知の失敗」の #926 と #491）
  - 他の検査と分けて、`generic-broken` のまとまりにする

文書のコードの例（`example_`）は、3件である。

| 検査 | 例 | 期待する出力 |
|---|---|---|
| `example_variables` | `variables.md` の「型のサイズ」の例の5行（`Pair` の名前だけ、他の検査の宣言と重ならないように `PairL` にした） | `4`、`12`、`20`、`12`、`4` |
| `example_mem` | `mem.md` の「型情報」の `uint s = size_of<int>();` と `uint a = align_of<double>();` | `4 8` |
| `example_node` | `pointers.md` の `struct Node { int value; Node* next; }` の `__sizeof__(Node) as long` | `16` |

### 実際の配置

| 種類 | 対象 | 件数 |
|---|---|---|
| `offset_` | 構造体の125個 | 125 |
| `stride_` | 関数ポインタの2個、インターフェース値、スライスの5個を除く、189個の型 | 189 |
| `advance_` | プリミティブの16個、構造体の125個、enumとtypedefユニオンの15個 | 156 |
| `aligned_` | 位置を取れて、アライメントが `2` 以上の型 | 171 |
| `aligned_global_` | グローバル変数の `short`、`int`、`long`、`double`、`Mixed`、`Inner`、`Outer` | 7 |

- `offset_` は、構造体の変数を宣言して、位置を確かめる全ての置き場所について、アドレスと先頭のアドレスの差を出力する
  - 置き場所は、フィールド、入れ子の構造体のフィールド、固定長配列のフィールドの最初と最後の要素である（上の「型」の表の、位置の欄）
  - スライスのフィールドの位置は、確かめる（`HasSliceInt` の `.xs` は `8`）
- `stride_` は、要素が3個の配列を宣言して、隣の要素までの距離と、2つ先の要素までの距離を出力する
  - 固定長配列の型は、その配列を要素にした配列で確かめる（`int[4][3]` は、`int[4][3][3] arr;`）
  - 次の型は、要素の位置を取れないので、対象にしない
    - 関数ポインタは、要素の `&` が、関数ポインタの値そのものになる（#892）
    - インターフェース値は、要素へのポインタを、`as long` で整数にできない
    - スライスの配列は、`CM-MEM-06` で扱う
- `advance_` は、配列の先頭の要素を指すポインタに、`1` と `2` を足して進む量と、`1` を足したポインタが次の要素を指すこと（距離が `0`）を出力する
  - ポインタの型と、固定長配列の型を指すポインタは、`CM-MEM-07` で扱う
- `aligned_` は、変数、配列の2番目と3番目の要素、フィールドのアドレスを、その型のアライメントで割った余りを出力する（どれも `0`）
  - フィールドは、フィールドの型のアライメントで割る
- `aligned_global_` は、グローバル変数のアドレスの余りと、フィールドの位置を出力する
  - グローバル変数の手前にも、`tiny` のグローバル変数を置く
  - 構造体のグローバル変数は、構造体リテラルで初期化する

### 値の重なり

| 種類 | 対象 | 件数 |
|---|---|---|
| `store_` | 整数、`bool`、`char` のフィールドを持つ構造体（手で並びを決めた43個、並べ替えの24個、2つのフィールドの組の35個、ジェネリック構造体の具体化の11個） | 113 |
| `store_local_` | 手で並びを決めた43個、ジェネリック構造体の具体化の11個、それをフィールドに持つ構造体の5個 | 59 |
| `nested_direct_` | ジェネリック構造体の具体化をフィールドに持つ構造体の5個 | 5 |

- `store_` は、上の「値の受け渡し」の `store_mixed` の形である
- `store_local_` は、読み出しを、同じ型のローカル変数へ受けてから出力する（`tiny r0 = arr[0].a;` の後で、`r0` を出力する）
- 値を書けるフィールドの無い構造体（`float` と `double` だけの `Wave` と、`double` が2つの `DuoDd`）は、対象にしない
- ジェネリック構造体の具体化をフィールドに持つ5個の構造体（`Wrap`、`Nums`、`Longs`、`Tinies`、`Mix`）は、入れ子のフィールド（`arr[0].p.second`）の読み出しが、今の `cm` で誤った値になる形がある（下の「既知の失敗」の #745 と #1089）
  - 補間の中で直接読む形は、配列でなく、1つの変数で確かめる（`nested_direct_`）
  - ローカル変数へ受ける形（`store_local_`）は、要素の番号をループで回して、同じ文で全ての要素を読む
    - 誤った値が実行のたびに変わっても、期待と一致しないと言えるようにするためである（下の「値が変わる検査」）

```cm
struct Pair<A, B> { A first; B second; }
struct Wrap { tiny t; Pair<tiny, long> p; tiny u; }

// store_local_wrap
long before = 72623859790382856 as long;
Pair<tiny, long> keep_pair_tiny_long;
Wrap[2] arr;
long after = 1230066625199609624 as long;
arr[0].t = 4 as tiny;
arr[0].p.first = 11 as tiny;
arr[0].p.second = 1310350030563197278 as long;
arr[0].u = 25 as tiny;
arr[1].t = 32 as tiny;
arr[1].p.first = 39 as tiny;
arr[1].p.second = 3335874324568497530 as long;
arr[1].u = 53 as tiny;
for (int e0 = 0; e0 < 2; e0++) {
    tiny r0 = arr[e0].t;
    tiny r1 = arr[e0].p.first;
    long r2 = arr[e0].p.second;
    tiny r3 = arr[e0].u;
    println("{r0} {r1} {r2} {r3}");
}
arr[1].u = 109 as tiny;
arr[1].p.second = 7351037043481777715 as long;
arr[1].p.first = 95 as tiny;
arr[1].t = 88 as tiny;
arr[0].u = 81 as tiny;
arr[0].p.second = 5361259526057916695 as long;
arr[0].p.first = 67 as tiny;
arr[0].t = 60 as tiny;
for (int e1 = 0; e1 < 2; e1++) {
    tiny r8 = arr[e1].t;
    tiny r9 = arr[e1].p.first;
    long r10 = arr[e1].p.second;
    tiny r11 = arr[e1].u;
    println("{r8} {r9} {r10} {r11}");
}
println("{before} {after}");

// nested_direct_wrap
long before = 72623859790382856 as long;
Pair<tiny, long> keep_pair_tiny_long;
Wrap v;
long after = 1230066625199609624 as long;
v.t = 4 as tiny;
v.p.first = 11 as tiny;
v.p.second = 1310350030563197278 as long;
v.u = 25 as tiny;
println("{v.t} {v.p.first} {v.p.second} {v.u}");
println("{before} {after}");
```

- `store_local_wrap` が出力するはずの行は、`4 11 1310350030563197278 25`、`32 39 3335874324568497530 53`、`60 67 5361259526057916695 81`、`88 95 7351037043481777715 109`、`72623859790382856 1230066625199609624` である
- `nested_direct_wrap` が出力するはずの行は、`4 11 1310350030563197278 25` と `72623859790382856 1230066625199609624` である
- `keep_pair_tiny_long` は、同じ具体化のローカル変数である（下の「検査の作り方で避けた不具合」）

### 大きさと実際の配置の一致

値を規定しない型でも、`__sizeof__` の値と、配列の要素の間隔は、同じになる。
根拠は、`pointers.md` の「`__sizeof__(T)` はDataLayoutに基づくコンパイル時定数に解決され」ると、10.17節の「コード生成の実レイアウトと一致し」である。
検査は、要素が3個の配列を宣言して、`__sizeof__` の値と、隣の要素までの距離が等しいかどうかを出力する。
最後のフィールドがある型は、そのフィールドの位置が、`__sizeof__` の値より小さいかどうかも出力する。

```cm
struct Tagged { int id; }
interface Named { int ident(); }
impl Tagged for Named { int ident() { return self.id; } }
struct HasNamedRef { tiny t; Named* n; tiny u; }

// consistent_interface_pointer
HasNamedRef[3] arr;
long size = __sizeof__(HasNamedRef) as long;
long stride = (&arr[1]) as long - (&arr[0]) as long;
long last = (&arr[0].u) as long - (&arr[0]) as long;
println("{size == stride} {last < size}");
```

`consistent_` は、8件である（期待する出力は、`true true` か `true`）。

| 検査 | 型 | 値を規定しない理由 |
|---|---|---|
| `consistent_interface_pointer` | `struct HasNamedRef { tiny t; Named* n; tiny u; }` | インターフェースへのポインタの大きさは、文書の読み方が分かれる |
| `consistent_interface_pointer_alone` | `typedef NamedRef = Named*;` | 同上 |
| `consistent_interface_value` | `struct HasNamedValue { tiny t; Named n; tiny u; }` | 対照（インターフェース値のフィールド。値は、規則で決まる） |
| `consistent_struct_pointer` | `struct HasTaggedRef { tiny t; Tagged* n; tiny u; }` | 対照（構造体へのポインタのフィールド。値は、規則で決まる） |
| `consistent_empty_struct` | `struct Empty {}` | フィールドの無い構造体の大きさを定めた文書が無い |
| `consistent_empty_field` | `struct HasEmpty { tiny t; Empty e; tiny u; }` | 同上 |
| `consistent_odd_enum` | `enum OddEnum { Nothing, Filled(Nine) }`（`Nine` は、`struct Nine { tiny[9] b; }`） | `4 + N` が、4の倍数にならない |
| `consistent_odd_union` | `typedef OddUnion = int \| Nine;` | 同上 |

`consistent_unused_` は、4件である。
型の値を、プログラムのどこでも作らない形で、同じことを確かめる（他の検査は、同じ型のローカル変数を置いて、この形を避けている）。
型は、どれも、規則で値が決まる型である。

| 検査 | 宣言 | 配列の要素の型 |
|---|---|---|
| `consistent_unused_specialization` | `struct Both<T> { T x; T y; }` と `struct Span { Both<int> v; int z; }` | `Span`（具体化を、構造体のフィールドの型としてだけ使う） |
| `consistent_unused_element` | `struct Both<T> { T x; T y; }` | `Both<int>`（具体化を、固定長配列の要素の型としてだけ使う） |
| `consistent_unused_payload` | `struct Wide { long a; long b; }` と `typedef IntOrWide = int \| Wide;` | `IntOrWide`（構造体を、typedefユニオンの変種としてだけ使う） |
| `consistent_unused_enum_payload` | `struct Wide { long a; long b; }` と `enum Holder { Nothing, Filled(Wide) }` | `Holder`（構造体を、ペイロード付きenumのペイロードとしてだけ使う） |

### `__alignof__` に型をそのまま書く形

`variables.md` の「アライメントは `__alignof__(型)` で取得できます。」から、`__alignof__` には、型をそのまま書ける。
`align_direct_` は、`typedef` の別名を使わずに型を書く、4件である。

| 検査 | 文 | 期待する出力 |
|---|---|---|
| `align_direct_pp_int` | `uint a = __alignof__(int**);` | `8` |
| `align_direct_int_x3` | `uint a = __alignof__(int[3]);` | `4` |
| `align_direct_slice_long` | `uint a = __alignof__(long[]);` | `8` |
| `align_direct_mixed_x4` | `uint a = __alignof__(Mixed[4]);` | `4` |

- スライスは、要素のアライメントが `8` のものを使う（今の `cm` は、スライスのアライメントとして、要素のアライメントを返す。下の「既知の失敗」の #1085）
- 4件とも、今の `cm` では、構文エラーになる（下の「既知の失敗」の #1084）

### 件数

1つの最適化レベルで、1774件である（証明が240件、実行の照合が1534件）。
まとまりは58個である。
既知の失敗に登録した検査と、ほかの検査の両方を持つ3個のまとまり（`consistent`、`size-literals`、`size-slices`）は、枠組みが2本のプログラムへ分けるので、動かすプログラムは、`-O0` も `-O3` も61本である（そのうち、`align_direct_` の4本は、今の `cm` ではコンパイルできない）。

- 証明が240件（`sizeof_` と `alignof_` が106件ずつ、`sizeof32_` と `alignof32_` が14件ずつ）
- 実行の照合が1534件
  - `__sizeof__` と `__alignof__` の値が697件
    - `size_` と `align_` が197件ずつ
    - 証明の対象と同じ関数を呼ぶ検査が240件
    - `alias_` が10件、`const_` が12件、`expr_` が4件、`generic_` が30件、`example_` が3件
    - `align_direct_` が4件
  - 実際の配置が648件（`offset_` が125件、`stride_` が189件、`advance_` が156件、`aligned_` が171件、`aligned_global_` が7件）
  - 値の重なりが177件（`store_` が113件、`store_local_` が59件、`nested_direct_` が5件）
  - 大きさと実際の配置の一致が12件（`consistent_` が8件、`consistent_unused_` が4件）

検査は、検査の量（`LEVEL`）と種によらず、同じである。

## 規定しない動作

形だけを確かめる行は無い。
次の動作は、文書が定めていないので、検査の結果が依存しない形にしてある。

- アドレスの値そのもの
  - 出力するのは、同じ変数の中の2つのアドレスの差、同じ配列の2つの要素のアドレスの差、アドレスをアライメントで割った余りだけである
- 変数どうしの並び（どの変数が、どの順に、どれだけ離れて置かれるか）
  - 別々の変数のアドレスの差は、出力しない
  - 配列の前後に置いた変数（`before` と `after`）は、値が変わらないことだけを確かめる
- 構造体の詰め物のバイトの値
  - 詰め物は読まない
- 代入していないフィールドの値
  - 値を読む検査は、読む前に、全ての置き場所へ代入する
- 値を規定しない型の、`__sizeof__` と `__alignof__` の値
  - インターフェースへのポインタ、フィールドの無い構造体、`4 + N` が4の倍数にならないペイロードは、`__sizeof__` の値と、配列の要素の間隔が等しいかどうかだけを出力する
- 関数ポインタとインターフェース値の、フィールドと要素の位置
  - 位置を取る式を書かない（前後のフィールドの位置で確かめる）

## 対象にしないもの

- 他の項目で扱うもの
  - ペイロード付きenumの配置の詳細（ペイロードの読み書き、入れ子、ジェネリックenum）は、`CM-MEM-09` で扱う
  - ユニオンの配置の詳細は、`CM-MEM-10` で扱う
  - この項目は、enumとtypedefユニオンについて、大きさとアライメントの値と、配列の要素の間隔だけを確かめる
  - 固定長配列の読み書きは `CM-MEM-02`、添字とポインタの加算に使う整数の型は `CM-MEM-03` で扱う
  - スライスへの格納と取り出しは `CM-MEM-05`、入れ子のスライスと、スライスの配列は `CM-MEM-06` で扱う
  - ポインタの加減算と添字（ポインタへのポインタを含む）は `CM-MEM-07`、アドレスの取得そのものは `CM-MEM-08` で扱う
  - 多段の左辺値への代入は、`CM-MEM-11` で扱う
  - ジェネリック関数の型引数（明示した型引数を含む）は、`CM-GEN-01` で扱う
  - `extern "C"` の構造体の受け渡しは、`NAT-ABI-02` で扱う
- 他のバックエンドと、`cm run`
- ポインタが32ビットのターゲット（ポインタの大きさが `4` になる）

次の形は、結果を定めた文書が無いか、他の項目の範囲なので、検査に入れていない。
今のnativeの動作は、arm64の `cm` と、x86-64向けにビルドした `cm`（macOSのRosettaで動かす）で、`-O0` と `-O3` で作って、20回ずつ動かして確かめたものである（期待値にはしていない）。
最後の行のほかは、どちらの `cm` でも、`-O0` と `-O3` で同じ動作で、20回とも同じ出力だった。

| 形 | 今のnativeの動作 | 検査に入れない理由 |
|---|---|---|
| 要素の数が0の固定長配列（`int[0] a;` と、`struct HasZero { tiny t; int[0] z; tiny u; }`） | `__sizeof__(int[0])` と `sizeof(a)` は `0` で、`HasZero` の `__sizeof__` と要素の間隔は `8` である | 要素の数が0の配列を書けるかどうかと、大きさを定めた文書が無い |
| ジェネリックenumの具体化（`enum Maybe<T> { Nothing, Just(T) }` の `Maybe<int>`、`Maybe<long>`、`Maybe<Wide>`。`Wide` は、`long` が2つの構造体） | どれも、`__sizeof__` が `12`、`__alignof__` が `4`、要素の間隔が `16` である | 10.17節が、規則を適用しないとしている。`__sizeof__` と要素の間隔の食い違いは、#403 が扱っていて、`CM-MEM-09` の範囲である |
| `4 + N` が4の倍数にならないペイロードの、`__sizeof__` の値（ペイロードが、9バイトの構造体と、10バイトの構造体） | ペイロード付きenumも、typedefユニオンも、`__sizeof__` が `16`、`__alignof__` が `4`、要素の間隔が `16` である | 値は規定しない（一致だけを、`consistent_odd_enum` と `consistent_odd_union` で確かめる） |
| `__alignof__` に式を渡す形（`long x = 0;` の `__alignof__(x)`） | `8` を返す | `__alignof__` に式を書けると定めた文書が無い（`cm_grammar.md` にあるのは、`sizeof` の式の形だけである） |
| 明示した型引数（`size_of<tiny>()`、`size_of<int>()`、`size_of<long>()` と、`align_of<tiny>()`、`align_of<int>()`、`align_of<double>()`） | `size_of` はどれも `4` を返し、`align_of` はどれも `8` を返す | `CM-GEN-01` の範囲である。#488 と #491 が扱っている |
| スライスの配列（`int[][3] arr;`）の要素の間隔 | `8` である | `CM-MEM-06` で扱う |
| ポインタを指すポインタと、固定長配列を指すポインタの進む量（`int** p` と `int[3]* p` に `1` を足す） | `8` と `12` である | `CM-MEM-07` で扱う |
| 関数ポインタの配列の要素の位置（`BinFn[3] arr;` の `(&arr[1]) as long - (&arr[0]) as long`） | `0` になる | `&arr[i]` が、要素のアドレスではなく、関数ポインタの値そのものになる（#892） |
| インターフェース値の配列の要素の位置（`Named[3] arr;` の `(&arr[1]) as long`） | `error: Cannot cast '*Named' to 'long' with 'as'` で始まる型エラーになる | アドレスを整数にできない |
| 関数ポインタのフィールドの位置（`(&v.f) as long - (&v) as long`） | 実行のたびに変わる値になる（20回の出力は、20種類だった） | `&v.f` が、フィールドのアドレスではなく、関数ポインタの値そのものになる |

- `example_mem` は、文書の例の値（`4` と `8`）と、今の `cm` が明示した型引数によらずに返す値（`size_of` の `4` と、`align_of` の `8`）が、たまたま同じなので、一致する
  - この検査は、#488 と #491 を検出しない

## わざと壊した出力

`lean/mutants/native/CM-MEM-01.json` に、11件を登録した。
2件は、証明の対象の関数のIRを壊して、証明が通らなくなることを確かめる。
9件は、生成したソースを壊して、実行の照合が不一致になることを確かめる。

| 名前 | 対象 | 壊し方 | 検出する理由 |
|---|---|---|---|
| `struct-size-without-padding` | IR | `sizeof32_mixed` の `i32 12` を、`i32 6` にする | 構造体の大きさが、詰め物を入れずに、フィールドの大きさを足した値になる誤りと、同じIRである |
| `struct-align-of-first-field` | IR | `alignof32_outer` の `i32 8` を、`i32 1` にする | 構造体のアライメントが、フィールドのアライメントの最大でなく、最初のフィールドのアライメントになる誤りと、同じIRである |
| `fields-in-reverse-order` | ソース | `offset_inner` の `struct Inner { tiny t; long l; }` を、`struct Inner { long l; tiny t; }` にする | フィールドが、宣言の順と逆に並ぶ誤りと、同じ出力である（`0 8` が `8 0` になる） |
| `field-at-next-field-offset` | ソース | `offset_mixed` の `(&v.b) as long` を、`(&v.c) as long` にする | 2番目のフィールドが、3番目のフィールドと同じ位置に置かれる誤りと、同じ出力である（`0 4 8` が `0 8 8` になる） |
| `outer-size-of-inner-struct` | ソース | `size_outer` の `__sizeof__(Outer)` を、`__sizeof__(Inner)` にする | 入れ子の構造体を持つ構造体の大きさが、内側の構造体の大きさになる誤りと、同じ出力である（`32` が `16` になる） |
| `struct-align-of-smallest-field` | ソース | `align_inner` の `__alignof__(Inner)` を、`__alignof__(tiny)` にする | 構造体のアライメントが、いちばん小さいフィールドのアライメントになる誤りと、同じ出力である（`8` が `1` になる） |
| `second-element-overlaps-first` | ソース | `stride_mixed` の `(&arr[2]) as long` を、`(&arr[1]) as long` にする | 配列の2つ先の要素が、隣の要素と同じ位置に置かれる誤りと、同じ出力である（`12 24` が `12 12` になる） |
| `pointer-advances-two-elements` | ソース | `advance_mixed` の `p + 1` を、`p + 2` にする | ポインタに `1` を足すと、要素2つ分進む誤りと、同じ出力である（`12 24 0` が `24 24 12` になる） |
| `write-lands-in-previous-element` | ソース | `store_mixed` の `arr[1].a = ` を、`arr[0].a = ` にする | 配列の2番目の要素のフィールドへの書き込みが、1番目の要素の同じフィールドへ届く誤りと、同じ出力である（1行目の `4 187188578 18` が `25 187188578 18` になる） |
| `array-length-from-wrong-size` | ソース | `const_array_length_int` の `int[sizeof(int)] d;` を、`int[sizeof(long)] d;` にする | 配列の要素の数に書いた `sizeof(int)` が、`long` の大きさになる誤りと、同じ出力である（`4 16` が `8 32` になる） |
| `generic-size-ignores-type-argument` | ソース | `generic_value_tiny` の `__sizeof__(T)` を、`__sizeof__(long)` にする | ジェネリック関数の中の `__sizeof__(T)` が、型引数によらない値になる誤りと、同じ出力である（`1` が `8` になる） |

- 変異の対象は、どれも、既知の失敗に登録していない検査で、両方の最適化レベルで一致する検査である
- IRを壊した2件は、「証明が通らない: 主張が前処理で偽になった（IRの結果が意味論の値と違う）」として検出した
- 11件の全てを、両方の最適化レベルで検出した（22件）

## 既知の失敗

`lean/known-failures/native/` の13個のファイルに、36個の検査を登録した。
最適化レベルごとに数えると、69件である（`-O0` が36件、`-O3` が33件）。

| ファイル | issue | 検査 | 最適化レベル | 内容 |
|---|---|---|---|---|
| `CM-MEM-01.nested-generic-field.json` | #745 | 5個 | `-O0` | ジェネリックでない構造体が持つ、ジェネリック構造体のフィールドの先を、補間の中で直接読むと、誤った値になる |
| `CM-MEM-01.generic-sizeof.json` | #926 | 4個 | `-O0`、`-O3` | ジェネリック関数の中の `__sizeof__` が、名前が `Elem` の型パラメータと、`T[4]` で、型引数によらない値を返す |
| `CM-MEM-01.generic-alignof.json` | #491 | 2個 | `-O0`、`-O3` | ジェネリック関数の中の `__alignof__(T)` が、型引数によらず `8` を返す |
| `CM-MEM-01.unused-specialization.json` | #722 | 1個 | `-O0`、`-O3` | ジェネリック構造体の具体化を、構造体のフィールドの型としてだけ使うと、実際の配置が、宣言と違うものになる |
| `CM-MEM-01.unused-payload.json` | #1075 | 1個 | `-O0`、`-O3` | 構造体を、typedefユニオンの変種としてだけ使うと、ユニオンの実際の配置が、宣言より小さくなる |
| `CM-MEM-01.alignof-type-syntax.json` | #1084 | 4個 | `-O0`、`-O3` | `__alignof__` の括弧の中に、配列、スライス、ポインタへのポインタの型をそのまま書くと、構文エラーになる |
| `CM-MEM-01.slice-alignment.json` | #1085 | 7個 | `-O0`、`-O3` | スライスの `__alignof__` が、要素のアライメントを返し、スライスをフィールドに持つ構造体の `__sizeof__` が、実際の大きさより小さくなる |
| `CM-MEM-01.interface-pointer-size.json` | #1086 | 2個 | `-O0`、`-O3` | インターフェースへのポインタの `__sizeof__` が `8` を返すが、実際は、16バイトを占める |
| `CM-MEM-01.integer-literal-type.json` | #1087 | 4個 | `-O0`、`-O3` | 整数のリテラル型の `__sizeof__` と `__alignof__` が `8` を返すが、実際の配置は、`int` と同じ4バイトである |
| `CM-MEM-01.empty-struct.json` | #1088 | 2個 | `-O0`、`-O3` | フィールドの無い構造体の `__sizeof__` が `1` を返すが、実際は、0バイトである |
| `CM-MEM-01.nested-generic-field-width.json` | #1089 | 4個 | 検査によって違う | フィールドの型が揃っていないジェネリック構造体の具体化をフィールドに持つ構造体で、入れ子のフィールドを読むと、誤った値になる |
| `CM-MEM-01.specialization-array-element.json` | #1090 | 1個 | `-O0`、`-O3` | ジェネリック構造体の具体化を、ローカルの固定長配列の要素の型としてだけ使うと、実際の配置が、宣言と違うものになる |
| `CM-MEM-01.enum-payload-struct.json` | #1091 | 1個 | `-O0`、`-O3` | 構造体を、ペイロード付きenumのペイロードとしてだけ使うと、enumの実際の配置が、宣言より小さくなる |

- 表の検査の数を足すと38個になるが、`nested_direct_wrap` と `nested_direct_mix` は、`-O0` を #745 に、`-O3` を #1089 に登録しているので、検査は36個である
- #1089 の4個の検査の最適化レベルは、下の「#1089 の4件」に書く

一覧の「検出するはずの不具合」の欄は、#745 である。
#926、#491、#722、#1075 は、一覧の欄には無いが、この項目が確かめる動作（`__sizeof__` と `__alignof__` の値と、実際の配置との一致）の不具合である。
#1084 から #1091 の8つは、内容の合うissueが無かったので、この項目で見つけて起票した。

登録した検査の出力は、「値が変わる検査」の4件のほかは、動かすたびに変わらない。

- 検査のプログラムは、最適化レベルごとに61本で、そのうち、コンパイルできる57本を、arm64の `cm` で作ったものと、x86-64の `cm` で作ったものの両方で、20回ずつ動かした
- `-O3` は、どちらの機械でも、全てのプログラムの出力が、20回とも同じだった
- `-O0` は、次のプログラムのほかは、20回とも同じだった
  - arm64は、`nested_direct_mix` と `store_local_wrap`（どちらも、ほぼ毎回、違う出力になった）
  - x86-64は、`store_local_wrap`（毎回、違う出力になった）と `store_local_mix`（出力は、2種類だった）
- `align_direct_` の4本は、コンパイルできないので、プログラムを動かさずに結果が決まる

### 値が変わる検査

次の4件は、`-O0` で、誤った値の一部が、書かれないままのメモリの中身で決まる。
どの値が読まれても、期待と一致しない。

- 仕組みは、4件とも同じである（arm64の `cm` と、x86-64の `cm` が出力した、`-O0` のLLVM IRと機械語で確かめた）
  - 入れ子のフィールドの読み出しが、フィールドの型ではなく、親のジェネリック構造体の型でロードされる
  - ロードした構造体の値が、フィールドの型の大きさの一時変数へ、構造体のまま書き込まれる
  - `Pair<tiny, long>`（LLVMの型は `{ i8, i64 }`）の値を、`long` の変数（`alloca i64`）へ書くと、変数の0バイト目と、変数の外の8バイト目から15バイト目だけが書かれる
    - 変数の1バイト目から7バイト目は、どの命令も書かないので、前からメモリにあった値のままになる
  - `Trio<tiny, int, tiny>`（`{ i8, i32, i8 }`）の値を、`int` の変数（`alloca i32`）へ書くと、変数の0バイト目と、変数の外の4バイト目から8バイト目だけが書かれる
    - 変数の1バイト目から3バイト目が、書かれない
- `store_local_wrap` の `-O0`（#1089 に登録した）
  - 1行目と2行目は、`4 11 <数> 25` と `32 39 <数> 53` で、2つの数は、下位の1バイト（`0x5E` と `0x7A`）だけが違う
    - arm64のある実行では、`0x10463C05E` と `0x10463C07A` で、x86-64のある実行では、`0x100E2F35E` と `0x100E2F37A` だった
    - 上位の7バイトは、どちらの機械でも、実行のたびに変わった
  - 期待は、`4 11 1310350030563197278 25` と `32 39 3335874324568497530 53` である
  - ループの本体の `long r2 = arr[e0].p.second;` は、IRでは `%field_load85 = load %"Pair$2$4$tiny4$long", ptr %field_ptr84`、`store %"Pair$2$4$tiny4$long" %field_load85, ptr %local_52`、`%load86 = load i64, ptr %local_52` になる（`%local_52` は `alloca i64`）
  - 同じ文を、要素の番号を変えて2回実行するので、2回とも、同じ変数の同じ7バイトが読まれる
    - 機械語の、関数の中の全ての書き込みの命令と、入口のゼロ埋めの範囲を調べて、その7バイトへ書く命令が無いことを確かめた（arm64では、スタックポインタから `0x209` から `0x20f` の位置で、x86-64では、`0x1d9` から `0x1df` の位置である）
  - 期待する2つの値は、下位の1バイトを除いても、互いに違う（`0x122F4C690724415E` と `0x2E4B680623405D7A`）
  - そのため、書かれない7バイトが何であっても、1行目と2行目の両方が、期待と一致することは無い
  - 3行目と4行目（2つ目のループ）も、同じ仕組みである（どちらの機械でも、20回とも同じ値だった。arm64は `0x100000017` と `0x100000033`、x86-64は `23` と `51` で、下位の1バイトだけが、書いた値と同じである）
- `store_local_mix` の `-O0`（#1089 に登録した）
  - 4つの行は、`1057 11 <数> 25 2323112450296270700`、`10052 46 <数> 60 4855017954168107536`、`19047 81 <数> 95 7351037043481777715`、`27915 116 <数> 3 731628649989290326` である
    - arm64では、数は、20回とも `105`、`13`、`48`、`83` だった（書かれない3バイトが、`0` だった）
    - x86-64では、1行目と2行目の数は、20回とも `105` と `13` で、3行目と4行目の数は、実行によって、`-1447399632` と `-1447399597` か、`-1459335376` と `-1459335341` になった（同じ実行の2つの数は、下位の1バイトだけが違う）
  - 期待する数は、`305089641`（`0x122F4C69`）、`894594829`（`0x35526F0D`）、`1484067632`（`0x58751330`）、`2065249875`（`0x7B193653`）である
  - `int r2 = arr[e0].q.body;` は、IRでは `store %"Trio$3$4$tiny3$int4$tiny" %field_load99, ptr %local_58` と `%load100 = load i32, ptr %local_58` になる（`%local_58` は `alloca i32`）
  - 書かれない3バイトへ書く命令が無いことは、`store_local_wrap` と同じ方法で、どちらの機械でも確かめた
  - 同じループの2つの行は、書かれない3バイトが同じで、期待する2つの値は、下位の1バイトを除いても、互いに違う
  - そのため、書かれない3バイトが何であっても、1行目と2行目の両方が、期待と一致することは無い
- `nested_direct_wrap` の `-O0`（#745 に登録した）
  - 出力は、`0 0 <数> 25` である（期待は、`4 11 1310350030563197278 25`）
    - 数は、arm64では `6631752798`、x86-64では `140703476874078` で、どちらも、20回とも同じだった
    - 数の下位の1バイトは、書いた値の下位の1バイト（`0x5E`）で、残りの7バイトは、書かれないままのメモリの中身である
    - 機械を再起動した後も、同じ数になるかどうかは、確かめていない
  - `.p.second` の読み出しは、IRでは `store %"Pair$2$4$tiny4$long" %field_load25, ptr %local_22` になる（`%local_22` は `alloca i64`）
  - 変数の外の8バイトには、`.u` の値と、その後ろの詰め物の7バイトが書かれる
    - 詰め物は、`0` である（変数 `v` は、関数の入口で、全体が `0` で埋められる）
  - 機械語では、この8バイトが、先に `.t` と `.p.first` を受けた変数に重なる
    - arm64でも、x86-64でも、`%local_22` はスタックポインタから `0x18` の位置にあり、`.p.first` を受けた変数は `0x21`、`.t` を受けた変数は `0x22` にある（上書きされるのは、`0x20` から `0x27` である）
  - 上書きするのは、詰め物の `0` なので、1つ目と2つ目の値は、常に `0 0` になる
  - 3つ目の数が何であっても、1つ目と2つ目が期待（`4 11`）と違うので、一致しない
- `nested_direct_mix` の `-O0`（#745 に登録した）
  - 出力は、`30485 50 <数> 25 2323112450296270700` である（期待は、`1057 11 305089641 25 2323112450296270700`）
    - arm64では、数が、実行のたびに変わった（`0x6CE47169`、`0x6C4EB169`、`0x6CC2B169` など）
    - x86-64では、20回とも `1824652137`（`0x6CC1FB69`）だった
  - `.q.tail` の読み出しが、変数の外へ、`.l`（`0x203D5A7715324F6C`）の下位の5バイトを書く
  - 機械語では、この5バイトが、先に `.s`、`.q.head`、`.q.body` を受けた変数に重なる（arm64でも、x86-64でも、同じ並びである）
    - `.s` を受けた変数は、`0x15` と `0x77` になり、`30485`（`0x7715`）と読まれる
    - `.q.head` を受けた変数は、`0x32` になり、`50` と読まれる
    - `.q.body` を受けた変数は、3バイト目が `0x6C` になる（0バイト目は、書いた値の下位の1バイトの `0x69` で、1バイト目と2バイト目が、書かれないままのメモリの中身である）
  - 1つ目と2つ目の値は、常に `30485 50` で、期待（`1057 11`）と違う
  - 3つ目の数も、3バイト目が、期待（`0x12`）と違う `0x6C` なので、書かれない2バイトが何であっても、一致しない

`nested_direct_wrap` と `nested_direct_mix` の説明は、`-O0` のコード生成が、一時変数をスタックへ並べる順に頼っている。
arm64の `cm` と、x86-64の `cm` の機械語では、同じ並びだった（Linuxでは確かめていない）。
`store_local_wrap` と `store_local_mix` の説明は、同じ変数を2回読むことと、読まれるのに書かれないバイトへ、関数の中の他の命令が書かないことに頼っている。
入れ子のフィールドの他の読み出しも、変数の外へ書くので、その書き込みが、読まれるバイトに重ならないことを、arm64の `cm` と、x86-64の `cm` の機械語で確かめた（Linuxでは確かめていない）。

### #745 の5件

| 検査 | 読む文 | 期待 | `-O0` の実際 |
|---|---|---|---|
| `nested_direct_nums` | `println("{v.v.x} {v.v.y} {v.z}");`（`struct Nums { Both<int> v; int z; }`） | `69287515 187188578 305089641` | `305089641 187188578 305089641` |
| `nested_direct_longs` | `println("{v.w.x} {v.w.y} {v.z}");`（`struct Longs { Both<long> w; long z; }`） | `297587612960830288 803968822827366999 1310350030563197278` | `1310350030563197278 803968822827366999 1310350030563197278` |
| `nested_direct_tinies` | `println("{v.a} {v.w.x} {v.w.y} {v.z}");`（`struct Tinies { tiny a; Both<tiny> w; short z; }`） | `4 11 18 6454` | `18 0 18 6454` |
| `nested_direct_wrap` | `println("{v.t} {v.p.first} {v.p.second} {v.u}");`（`struct Wrap { tiny t; Pair<tiny, long> p; tiny u; }`） | `4 11 1310350030563197278 25` | `0 0 <数> 25` |
| `nested_direct_mix` | `println("{v.s} {v.q.head} {v.q.body} {v.q.tail} {v.l}");`（`struct Mix { short s; Trio<tiny, int, tiny> q; long l; }`） | `1057 11 305089641 25 2323112450296270700` | `30485 50 <数> 25 2323112450296270700` |

- 5件とも、2行目（変数の前後に置いたローカル変数の値）は、期待と同じ `72623859790382856 1230066625199609624` である
- 登録は、`-O0` だけである
  - `-O3` では、`nested_direct_nums`、`nested_direct_longs`、`nested_direct_tinies` は一致する
  - `nested_direct_wrap` と `nested_direct_mix` は、`-O3` でも失敗するが、#745 の本文と合わないので、#1089 に登録した（下の「#1089 の4件」）

#745 と合うと判断した理由は、次のとおりである。

- 影響範囲が、「ジェネリックでない構造体が、ジェネリック構造体の特殊化（`V2<int>` など）を型とするフィールドを持ち、その先のフィールドを `n.v.x` の形で読むコード」で、検査の形と同じである
- 影響範囲が、「native（`-O0`）とwasm（`-O0`）で、誤った値や異常終了になる」としている
- 観測の「`ints 3 2 3`」と「`longs 6 5 6`」（先頭の値が、最後の値に置き換わる）が、`nested_direct_nums` と `nested_direct_longs` の結果と同じ形である
- 観測のLLVM IR（`load %"V2$1$3$int"` と、`store %"V2$1$3$int" %field_load, ptr %local_15`）が、検査のプログラムのIRと同じ形である

#745 の本文に無い点は、次のとおりである。

- 本文の再現は、型の揃ったフィールドの具体化（`V2<int>`、`V2<long>`、`V2<string>`）で、入れ子のフィールドが、先頭にある
- この項目は、型の揃っていない具体化（`Pair<tiny, long>` と `Trio<tiny, int, tiny>`）と、入れ子のフィールドが、先頭でない構造体（`Tinies`、`Wrap`、`Mix`）も確かめた
- 型の揃っていない具体化では、誤った値の一部が、書かれないままのメモリの中身になる（上の「値が変わる検査」）

### #926 の4件

| 検査 | 関数 | 型引数 | 期待 | 実際 |
|---|---|---|---|---|
| `generic_name_tiny` | `<Elem> uint size_by_name(Elem x) { return __sizeof__(Elem); }` | `tiny` | `1` | `8` |
| `generic_name_int` | 同上 | `int` | `4` | `8` |
| `generic_array_tiny` | `<T> uint size_of_four(T x) { return __sizeof__(T[4]); }` | `tiny` | `4` | `32` |
| `generic_array_int` | 同上 | `int` | `16` | `32` |

- `-O0` と `-O3` で、同じ値になる

#926 と合うと判断した理由は、次のとおりである。

- 影響範囲が、「ジェネリック関数の中の `__sizeof__` で、型引数の名前が大文字1文字（`T`）か大文字1文字と数字1文字（`T2`）でない場合と、型引数を含む配列型（`T[4]`）の場合」で、検査の形と同じである
- 観測の「`<Elem> ulong se(Elem u) { return __sizeof__(Elem); }` は、`char` でも `long` でも `8` を返す」と、「`<T>` の `__sizeof__(T[4])` は、`char` と `long` の両方で `32` を返す」が、検査の結果と同じ値である
- 原因が、HIRへの変換（全てのバックエンドに共通の段階）にあるとしていて、ラベルも `frontend` である

#926 の本文に無い点は、次のとおりである。

- 本文の影響範囲と実行コマンドは、jitとjsだけを書いていて、nativeの結果は書いていない
  - nativeの `-O0` と `-O3` でも、同じ値になることを、この項目で確かめた
- 本文の型引数は、`char`、`long`、16バイトの構造体で、この項目は、`tiny` と `int` である
- 名前が `T` の型パラメータの `__sizeof__(T)` は、正しい値になる（`generic_value_`、`generic_pointer_`、`generic_second_` の24件は、一致した）

### #491 の2件

| 検査 | 関数 | 型引数 | 期待 | 実際 |
|---|---|---|---|---|
| `generic_align_tiny` | `<T> uint align_by_value(T x) { return __alignof__(T); }` | `tiny` | `1` | `8` |
| `generic_align_int` | 同上 | `int` | `4` | `8` |

- `-O0` と `-O3` で、同じ値になる

#491 と合うと判断した理由は、次のとおりである。

- 影響範囲が、「jit、native、wasmの全ての最適化レベル」と、「ジェネリック関数の本体で型パラメータへ `__alignof__` と `__typename__` を適用する全てのコード」である
- 観測の「型パラメータ `T` が実引数から決まるジェネリック関数でも、本体の `__alignof__(T)` は `tiny`、`int`、`double` のどれを渡しても `8` を返す」が、検査の結果と同じである

#491 の本文に無い点は、無い。

### #722 の1件

| 検査 | 期待 | 実際 |
|---|---|---|
| `consistent_unused_specialization` | `true true` | `false false` |

- `struct Span { Both<int> v; int z; }` の配列を宣言して、`__sizeof__(Span)` と要素の間隔が等しいかどうかと、`.z` の位置が `__sizeof__(Span)` より小さいかどうかを出力する
- `Both<int>` を型とするローカル変数は、プログラムのどこにも無い
- `-O0` のLLVM IRでは、型が `%"Both$1$3$int" = type { i32, [8 x i8] }` と `%Span = type { %"Both$1$3$int", i32 }` になる
  - `Both<int>` が、`int` が2つの8バイトではなく、12バイトになる
  - 要素の間隔は `16` で、`.z` の位置は `12` である（`__sizeof__(Span)` は、宣言のとおりの `12` を返す）
- `-O0` と `-O3` で、同じ出力になる

#722 と合うと判断した理由は、次のとおりである。

- 影響範囲が、「ジェネリックでない構造体のフィールドの型にジェネリック構造体の特殊化（`Pair<long, long>`、`Box<string>`、`Vector<long>` など）を書き、その特殊化を型とするローカル変数がプログラムのどこにも無い場合」で、検査の形と同じである
- 影響範囲が、「jit、native（`-O0`、`-O3`）、wasm（`-O0`、`-O3`）で起きる」としている
- 観測の「フィールドの型が `%"Pair$2$4$long4$long" = type { i32, [8 x i8] }` になっており」が、検査のプログラムのIRと同じ形である
- 観測の「同じ特殊化のローカル変数（`Pair<long, long> unused;`）を1つ宣言するだけで」正しい型になる、という点も、同じである（他の検査は、同じ具体化のローカル変数を置いていて、一致する）

#722 の本文に無い点は、次のとおりである。

- 本文は、入れ子のフィールドへ書いた値が壊れることを書いている
- この項目は、値を書かずに、`__sizeof__` の値と、実際の配置（要素の間隔と、フィールドの位置）の食い違いとして検出する

### #1075 の1件

| 検査 | 期待 | 実際 |
|---|---|---|
| `consistent_unused_payload` | `true` | `false` |

- `struct Wide { long a; long b; }` と `typedef IntOrWide = int | Wide;` を宣言して、`IntOrWide` の配列の、`__sizeof__(IntOrWide)` と要素の間隔が等しいかどうかを出力する
- `Wide` の値は、プログラムのどこでも作らない
- `-O0` のLLVM IRでは、ユニオンの型が `%__anon_union_12 = type { i32, [12 x i8] }` になる
  - ペイロードの領域が、`Wide` の16バイトではなく、12バイトになる
  - 要素の間隔は `16` である（`__sizeof__(IntOrWide)` は、規則のとおりの `20` を返す）
- `-O0` と `-O3` で、同じ出力になる

#1075 と合うと判断した理由は、次のとおりである。

- 影響範囲が、「構造体を変種に書いたtypedefユニオンを使い、その構造体の型の変数、仮引数、戻り値、フィールドが、実行される関数のどこにも無いプログラム」で、検査の形と同じである
- 本文が、「nativeの `-O0`、`-O1`、`-O2`、`-O3` で確認した」としている
- 観測が、構造体の型が `{ i32, [8 x i8] }` になることと、「ユニオン `Pt | null` のペイロードの大きさも、8バイトではなく、12バイトになる」ことを書いていて、検査のプログラムのIR（ペイロードの領域が12バイト）と合う
- 本文の「構造体の値を、プログラムのどこかで1つでも作る形」は正しく動く、という点も、同じである（変種の構造体のローカル変数を置いた検査は、一致する。`typedef IntOrPair = int | PairL;` の `stride_int_or_pair` など）

#1075 の本文に無い点は、次のとおりである。

- 本文の題と観測の中心は、`is` の結果が誤ることである
- この項目は、`is` を使わずに、`__sizeof__` の値と、要素の間隔の食い違いとして検出する
- 本文は、ペイロードの大きさについて、`Pt | null` のペイロードが「8バイトではなく、12バイトになる」ことを書いていて、宣言より小さくなる場合（この項目の、16バイトの構造体が12バイトになる形）には触れていない

### #1084 の4件

| 検査 | 文 | 期待 | 実際 |
|---|---|---|---|
| `align_direct_pp_int` | `uint a = __alignof__(int**);` | `8` | コンパイルできない（7行目の30文字目で `Expected ')'`） |
| `align_direct_int_x3` | `uint a = __alignof__(int[3]);` | `4` | コンパイルできない（7行目の29文字目で `Expected ')'`） |
| `align_direct_slice_long` | `uint a = __alignof__(long[]);` | `8` | コンパイルできない（7行目の30文字目で `Expected ')'`） |
| `align_direct_mixed_x4` | `uint a = __alignof__(Mixed[4]);` | `4` | コンパイルできない（8行目の31文字目で `Expected ')'`） |

`__alignof__` の括弧の中に、後ろに `[N]` や `[]` の付く型と、`*` が2つ以上付く型をそのまま書くと、構文エラーになる。
内容の合うissueが無かったので、#1084 を起票して、その番号で登録した。

- 観測
  - エラーの位置は、2つ目の `*` か、`[` である
  - 同じ型を書いた `__sizeof__` は、コンパイルできる（`size_` の検査は、型をそのまま書いている）
  - 同じ型を `typedef` の別名で書いた `__alignof__` は、コンパイルできて、期待と一致する（`align_pp_int`、`align_int_x3`、`align_slice_long`、`align_mixed_x4`）
  - `-O0` と `-O3` で、同じエラーになる
- 期待の根拠
  - `variables.md` の「型のバイト数は `__sizeof__(型)`、アライメントは `__alignof__(型)` で取得できます。」は、書ける型を限っていない
  - `cm_grammar.md` の「型」の規則は、後ろに `[N]` や `*` の付く形を、型として定めている
- 原因
  - `__alignof__` の構文解析（`src/internal/syntax/parser/expr/primary.cpp`）は、括弧の中を `parse_type()` だけで読み、すぐ後ろに `)` を期待する
  - `__sizeof__` の構文解析は、`parse_type()` の後で、後ろに付く `[N]` や `*` を読む処理（`check_array_suffix`）を呼んでいる

起票の前からあるissueと合わないと判断した理由は、次のとおりである。

- #491 は、ジェネリック関数の中の `__alignof__(T)` の値の問題で、構文解析の問題ではない
- #1067 は、`Named** p` の形の宣言が、式として解釈される問題で、`__alignof__` の括弧の中の型に触れていない
- `__alignof__` の括弧の中に書ける型に触れたissueは、見つからなかった

### #1085 の7件

| 検査 | 型 | 期待 | 実際 |
|---|---|---|---|
| `align_slice_int` | `typedef AlSliceInt = int[];` の `__alignof__` | `8` | `4` |
| `align_slice_tiny` | `typedef AlSliceTiny = tiny[];` の `__alignof__` | `8` | `1` |
| `align_slice_mixed` | `typedef AlSliceMixed = Mixed[];` の `__alignof__` | `8` | `4` |
| `size_has_slice_int` | `struct HasSliceInt { tiny t; int[] xs; tiny u; }` の `__sizeof__` | `24` | `16` |
| `size_has_slice_tiny` | `struct HasSliceTiny { tiny t; tiny[] xs; tiny u; }` の `__sizeof__` | `24` | `10` |
| `align_has_slice_int` | `HasSliceInt` の `__alignof__` | `8` | `4` |
| `align_has_slice_tiny` | `HasSliceTiny` の `__alignof__` | `8` | `1` |

スライスの `__alignof__` が、要素のアライメントを返し、スライスをフィールドに持つ構造体の `__sizeof__` と `__alignof__` が、実際の配置と食い違う。
内容の合うissueが無かったので、#1085 を起票して、その番号で登録した。

- 観測
  - スライスの `__alignof__` が、要素のアライメントになる
  - スライスをフィールドに持つ構造体の `__sizeof__` と `__alignof__` が、スライスを、要素のアライメントの倍数の位置へ置いたものとして求めた値になる
    - `HasSliceInt` は、`xs` を位置 `4` に、`u` を位置 `12` に置いた `16` である
    - `HasSliceTiny` は、`xs` を位置 `1` に、`u` を位置 `9` に置いた `10` である
  - 実際の配置は、スライスを、8バイト境界に置いている
    - `-O0` のLLVM IRでは、構造体の型が `%HasSliceInt = type { i8, ptr, i8 }` である
    - `offset_has_slice_int` が出力するフィールドの位置は `0 8 16` で、`stride_has_slice_int` が出力する要素の間隔は `24 48` である（どちらも、期待と一致する）
  - `__sizeof__(HasSliceInt)` の `16` は、実際の要素の間隔の `24` より小さく、最後のフィールド `u` は、`__sizeof__` の値の外にある
  - `-O0` と `-O3` で、同じ値になる
- 一致する検査
  - スライスの `__sizeof__`（`size_slice_` の5件は、どれも `8`）
  - 要素のアライメントが `8` のスライスの `__alignof__`（`long[]` と `string[]`）と、それをフィールドに持つ構造体（`size_has_slice_long` と `align_has_slice_long`）
  - スライスをフィールドに持つ3個の構造体の、フィールドの位置、要素の間隔、ポインタの加算、アドレスの倍数
- 期待の根拠
  - スライスは、ポインタの大きさで置かれる（規則2）ので、アライメントは、ポインタと同じ `8` である
  - `HasSliceInt` は、規則5から、`t` が位置 `0`、`xs` が位置 `8`、`u` が位置 `16` で、大きさが `24` になる
- 原因
  - アライメントを求める `HirLowering::calculate_type_align`（`src/internal/hir/lowering/impl.cpp`）の配列の分岐が、要素の数があるかどうか（固定長配列か、スライスか）を見ずに、要素の型のアライメントを返す
  - 構造体の大きさを求める `calculate_struct_layout` は、この値でフィールドを並べる

起票の前からあるissueと合わないと判断した理由は、次のとおりである。

- #491 は、ジェネリック関数の中の `__alignof__(T)` が、型引数によらず `8` を返す問題である（本文は、ジェネリック関数の外に書いた `__alignof__` を、正しいとしている。原因の箇所も違う）
- スライスのアライメントと、スライスをフィールドに持つ構造体の `__sizeof__` に触れたissueは、見つからなかった

### #1086 の2件

| 検査 | 配列の要素の型 | 期待 | 実際 |
|---|---|---|---|
| `consistent_interface_pointer` | `struct HasNamedRef { tiny t; Named* n; tiny u; }` | `true true` | `false false` |
| `consistent_interface_pointer_alone` | `typedef NamedRef = Named*;` | `true` | `false` |

インターフェースへのポインタの `__sizeof__` が `8` を返すが、実際は、ポインタ2個分の16バイトを占める。
内容の合うissueが無かったので、#1086 を起票して、その番号で登録した。

- 観測
  - `__sizeof__(NamedRef)` は `8` で、`NamedRef` の配列の要素の間隔は `16` である
  - `__sizeof__(HasNamedRef)` は `24` で、`HasNamedRef` の配列の要素の間隔は `32`、最後のフィールド `u` の位置は `24` である
  - `-O0` のLLVM IRでは、インターフェースへのポインタが、ポインタ2個の構造体になる（`%Named_fat_ptr = type { ptr, ptr }` と `%HasNamedRef = type { i8, %Named_fat_ptr, i8 }`）
  - `-O0` と `-O3` で、同じ出力になる
- 一致する検査
  - インターフェース値のフィールドを持つ構造体（`consistent_interface_value`）
  - 構造体へのポインタのフィールドを持つ構造体（`consistent_struct_pointer`）
- 期待の根拠
  - 大きさの値そのものは、規定していない（「仕様に明記が無く、定義で決めた点」の「インターフェースへのポインタの大きさ」）
  - `__sizeof__` の値と、実際に占める大きさが同じであることは、`pointers.md` の「`__sizeof__(T)` はDataLayoutに基づくコンパイル時定数に解決され」ると、10.17節の「コード生成の実レイアウトと一致し」から言える
- 原因
  - コード生成は、インターフェースへのポインタを、ポインタ2個の構造体にする（`src/internal/codegen/llvm/core/types.cpp`）
  - `__sizeof__` を求める `HirLowering::calculate_type_size`（`src/internal/hir/lowering/impl.cpp`）は、ポインタの型に、指す先の型を見ずに、ポインタ1個分の大きさを返す
- 影響
  - 標準ライブラリの `Vector<T>` は、要素1つ分を `__sizeof__(T)` バイトとして領域を確保するので、インターフェースへのポインタを含む型を要素にすると、確保した領域の外へ書き込む（この項目の検査には無い。別のプログラムで確かめて、#1086 の本文に書いた）

起票の前からあるissueと合わないと判断した理由は、次のとおりである。

- #215（解決済み）は、インターフェース値そのものの大きさの問題で、インターフェースへのポインタを扱っていない
- #744 は、インターフェース値を指すポインタを通した代入と呼び出しの問題で、`__sizeof__` の値に触れていない
- #403 は、ジェネリックenumの `__sizeof__` の問題である（型も、原因の箇所も違う）

### #1087 の4件

| 検査 | 型 | 期待 | 実際 |
|---|---|---|---|
| `size_digit` | `typedef Digit = 0 \| 1 \| 2 \| 3;` の `__sizeof__` | `4` | `8` |
| `align_digit` | `Digit` の `__alignof__` | `4` | `8` |
| `size_has_digit` | `struct HasDigit { tiny t; Digit d; tiny u; }` の `__sizeof__` | `12` | `24` |
| `align_has_digit` | `HasDigit` の `__alignof__` | `4` | `8` |

整数のリテラル型の `__sizeof__` と `__alignof__` が `8` を返すが、実際の配置は、`int` と同じ4バイトである。
内容の合うissueが無かったので、#1087 を起票して、その番号で登録した。

- 観測
  - 実際の配置は、`int` と同じである
    - `-O0` のLLVM IRでは、構造体の型が `%HasDigit = type { i8, i32, i8 }` である
    - `offset_has_digit` が出力するフィールドの位置は `0 4 8` で、`stride_has_digit` が出力する要素の間隔は `12 24` である（どちらも、期待と一致する）
  - `__sizeof__(HasDigit)` の `24` は、実際の要素の間隔の `12` の2倍である
  - `-O0` と `-O3` で、同じ値になる
- 一致する検査
  - 整数のリテラル型と、それをフィールドに持つ構造体の、フィールドの位置、要素の間隔、ポインタの加算、アドレスの倍数
  - 文字列のリテラル型（`typedef Method = "GET" \| "POST";`）と、それをフィールドに持つ構造体の、全ての検査
- 期待の根拠
  - 整数のリテラル型は、`int` と同じ配置とした（「仕様に明記が無く、定義で決めた点」の、リテラル型の配置の項）
  - 別の読み方（10.17節の `4 + N` を当てる読み方）では、`__sizeof__(Digit)` は `12` になる
  - どちらの読み方でも、今の `8` と `24` は、期待と一致しない
  - 読み方によらず、`__sizeof__(HasDigit)` の値が、実際の要素の間隔と食い違っている
- 原因
  - MIRへの変換は、整数のリテラル型を、`int` へ置き換える（`src/internal/mir/lowering/context.cpp`）ので、実際の配置は、`int` と同じになる
  - `__sizeof__` を求める `HirLowering::calculate_type_size` は、リテラル型に、リテラルの種類を見ずに `8` を返す
  - `__alignof__` を求める `HirLowering::calculate_type_align` には、リテラル型の分岐が無く、既定の `8` を返す

起票の前からあるissueと合わないと判断した理由は、次のとおりである。

- リテラル型のissueは、#555（値の検査が、宣言の初期化子にしか無い）と、#766（値を `string` や `int` として使えない）で、どちらも型検査の問題である（大きさに触れていない）

### #1088 の2件

| 検査 | 配列の要素の型 | 期待 | 実際 |
|---|---|---|---|
| `consistent_empty_struct` | `struct Empty {}` | `true` | `false` |
| `consistent_empty_field` | `struct HasEmpty { tiny t; Empty e; tiny u; }` | `true true` | `false true` |

フィールドの無い構造体の `__sizeof__` が `1` を返すが、実際は、0バイトである。
内容の合うissueが無かったので、#1088 を起票して、その番号で登録した。

- 観測
  - `__sizeof__(Empty)` は `1` で、`Empty` の配列の要素の間隔は `0` である
  - `__sizeof__(HasEmpty)` は `3` で、`HasEmpty` の配列の要素の間隔は `2`、最後のフィールド `u` の位置は `1` である
  - `-O0` のLLVM IRでは、構造体の型が `%Empty = type {}` と `%HasEmpty = type { i8, %Empty, i8 }` である
  - `-O0` と `-O3` で、同じ出力になる
- 期待の根拠
  - 大きさの値そのものは、規定していない（「仕様に明記が無く、定義で決めた点」の「フィールドの無い構造体と、要素の数が0の固定長配列」）
  - `__sizeof__` の値と、実際に占める大きさが同じであることは、#1086 の「期待の根拠」と同じ文から言える
- 原因
  - コード生成は、フィールドの無い構造体を、要素の無い構造体の型にするので、実際の大きさは0バイトになる
  - 構造体の大きさを求める `HirLowering::calculate_struct_layout`（`src/internal/hir/lowering/impl.cpp`）は、大きさが `0` のときに、`1` を返す

起票の前からあるissueと合わないと判断した理由は、次のとおりである。

- フィールドの無い構造体の大きさに触れたissueは、見つからなかった

### #1089 の4件

| 検査 | 最適化レベル | 期待（1行目） | 実際（1行目） |
|---|---|---|---|
| `store_local_wrap` | `-O0` | `4 11 1310350030563197278 25` | `4 11 <数> 25`（数は、実行のたびに変わる） |
| `store_local_wrap` | `-O3` | `4 11 1310350030563197278 25` | `4 11 94 25` |
| `store_local_mix` | `-O0` | `1057 11 305089641 25 2323112450296270700` | `1057 11 105 25 2323112450296270700` |
| `store_local_mix` | `-O3` | `1057 11 305089641 25 2323112450296270700` | `1057 11 105 25 2323112450296270700` |
| `nested_direct_wrap` | `-O3` | `4 11 1310350030563197278 25` | `4 11 94 25` |
| `nested_direct_mix` | `-O3` | `1057 11 305089641 25 2323112450296270700` | `1057 11 105 25 2323112450296270700` |

フィールドの型が揃っていないジェネリック構造体の具体化をフィールドに持つ構造体で、入れ子のフィールドを読んだ値が、書いた値と違うものになる。
内容の合うissueが無かったので、#1089 を起票して、その番号で登録した。

- 登録は、4個の検査の、上の表の6件である
  - `store_local_wrap` と `store_local_mix` は、`-O0` と `-O3` の両方を登録した
  - `nested_direct_wrap` と `nested_direct_mix` は、`-O3` だけを登録した（`-O0` は、#745 に登録した）
- 対象は、フィールドの型が揃っていないジェネリック構造体の具体化を、フィールドに持つ構造体である
  - `struct Wrap { tiny t; Pair<tiny, long> p; tiny u; }`（`struct Pair<A, B> { A first; B second; }`）
  - `struct Mix { short s; Trio<tiny, int, tiny> q; long l; }`（`struct Trio<A, B, C> { A head; B body; C tail; }`）
- 観測
  - 入れ子のフィールド（`p.second` と `q.body`）を読んだ値が、書いた値の下位の1バイトだけになる
    - `94` は、`1310350030563197278`（`0x122F4C690724415E`）の下位の1バイトで、`105` は、`305089641`（`0x122F4C69`）の下位の1バイトである
  - `-O3` は、どちらの機械でも、毎回、同じ値になる
    - `store_local_wrap` の4つの行は、`4 11 94 25`、`32 39 122 53`、`60 67 23 81`、`88 95 51 109` である
    - `-O3` のLLVM IRでは、出力の関数へ渡す値が、定数の `94` などに畳まれている
  - `-O0` は、下位の1バイトのほかが、書かれないままのメモリの中身になる（上の「値が変わる検査」）
  - 書き込みは、フィールドの型で行われている（`-O0` のLLVM IRでは、`p.second` への代入が `store i64` である）
  - ほかのフィールド（`t`、`p.first`、`u`）と、変数の前後に置いたローカル変数は、期待と一致する
- 一致する検査
  - 型の揃った具体化をフィールドに持つ構造体を、ローカル変数へ受ける形（`store_local_nums`、`store_local_longs`、`store_local_tinies`）
  - 同じ3個の構造体を、補間の中で直接読む形の `-O3`（`nested_direct_nums`、`nested_direct_longs`、`nested_direct_tinies`）
  - ジェネリック構造体の具体化そのものの配列（`store_pair_tiny_long` と `store_local_pair_tiny_long` など）
- 期待の根拠
  - フィールドへ書いた値は、同じフィールドを読むと、そのまま読める（「値の受け渡し」の `store_mixed` と同じ）
- 原因
  - フィールドの読み出しのコード生成（`src/internal/codegen/llvm/core/operand.cpp`）が、入れ子のフィールドを、フィールドの型ではなく、親のジェネリック構造体の型でロードして、フィールドの型の大きさの一時変数へ、構造体のまま書き込む
  - `Pair<tiny, long>` の `second` では、一時変数の0バイト目だけが書かれ、残りの7バイトが書かれない
  - `-O0` は、書かれなかったバイトに、前からメモリにあった値が入り、`-O3` は、書かれなかったバイトが `0` として扱われる

起票の前からあるissueと合わないと判断した理由は、次のとおりである。

- #745 は、原因が同じと考えられる（入れ子のフィールドが、親の構造体の型でロードされる）が、本文と合わない点がある
  - #745 の本文は、「jit、native（`-O3`）、wasm（`-O3`）、jsは正しい値を出力する」と書いていて、`-O3` の4件と合わない
  - #745 の本文は、「同じフィールドを関数の中で1つずつ変数へ受けた場合（`sum_ints` と `sum_longs`）は、全バックエンドで正しい値になる」と書いていて、ローカル変数へ受ける `store_local_wrap` と `store_local_mix` と合わない
  - #745 の再現は、型の揃った具体化（`V2<int>`、`V2<long>`、`V2<string>`）だけで、型の揃っていない具体化に触れていない
  - 補間の中で直接読む形の `-O0`（`nested_direct_wrap` と `nested_direct_mix`）は、#745 の本文と合うので、#745 に登録した
- #722 は、具体化の型の定義が生成されない問題で、この失敗では、型の定義は正しく生成されている（`%"Pair$2$4$tiny4$long" = type { i8, i64 }`）
- #758 は、外側の構造体もジェネリックの場合の問題で、この失敗は、外側の構造体がジェネリックでない

### #1090 の1件

| 検査 | 配列 | 期待 | 実際 |
|---|---|---|---|
| `consistent_unused_element` | `Both<int>[3] arr;`（`struct Both<T> { T x; T y; }`） | `true true` | `false true` |

ジェネリック構造体の具体化を、ローカルの固定長配列の要素の型としてだけ使うと、具体化の型が生成されず、配列の要素の間隔が、宣言と違うものになる。
内容の合うissueが無かったので、#1090 を起票して、その番号で登録した。

- 観測
  - `__sizeof__(Both<int>)` は `8` で、配列の要素の間隔は `12`、`y` の位置は `4` である
  - `-O0` のLLVM IRでは、具体化の型が、`int` が2つの構造体ではなく、`%"Both$1$3$int" = type { i32, [8 x i8] }` になる
  - `Both<int>` を型とするローカル変数は、プログラムのどこにも無い
  - 同じ具体化のローカル変数を置いた検査（`stride_both_int` など）は、一致する
  - `-O0` と `-O3` で、同じ出力になる
- 期待の根拠
  - `Both<int>` は、規則5から、大きさが `8` で、要素の間隔も `8` である
  - `struct-decl-access.md` は、「ジェネリック構造体は使用された型引数の組ごとに単相化され」ると書いていて、使われ方で配置が変わるとは書いていない
- 原因
  - 必要な具体化を集める処理（`src/internal/mir/lowering/mono/structs.cpp`）が、ローカル変数の型が固定長配列のときに、要素の型をたどらない
  - 定義の無い名前の型は、コード生成で `{ i32, [8 x i8] }` になる（`src/internal/codegen/llvm/core/types.cpp`）

起票の前からあるissueと合わないと判断した理由は、次のとおりである。

- #722 は、原因が同じ所にあると考えられる（生成される型と、ローカル変数を置くと正しくなる点が、同じである）が、本文の範囲に入らない
  - #722 の本文は、影響範囲を「ジェネリックでない構造体のフィールドの型にジェネリック構造体の特殊化（`Pair<long, long>`、`Box<string>`、`Vector<long>` など）を書き、その特殊化を型とするローカル変数がプログラムのどこにも無い場合」としていて、固定長配列の要素の型としてだけ使う形に触れていない
  - #722 の原因の説明は、構造体のフィールドの型を走査しないことを挙げていて、固定長配列の要素の型をたどらないことは書いていない

### #1091 の1件

| 検査 | 配列 | 期待 | 実際 |
|---|---|---|---|
| `consistent_unused_enum_payload` | `Holder[3] arr;`（`struct Wide { long a; long b; }` と `enum Holder { Nothing, Filled(Wide) }`） | `true` | `false` |

構造体を、ペイロード付きenumのペイロードとしてだけ使うと、構造体の定義が消えて、enumの実際の配置が、宣言より小さくなる。
内容の合うissueが無かったので、#1091 を起票して、その番号で登録した。

- 観測
  - `__sizeof__(Holder)` は `20` で、配列の要素の間隔は `16` である
  - `-O0` のLLVM IRでは、enumの型が `%__TaggedUnion_Holder = type { i32, [12 x i8] }` になる（ペイロードの領域が、`Wide` の16バイトではなく、12バイトである）
  - `Wide` の値は、プログラムのどこでも作らない
  - ペイロードの構造体のローカル変数を置いた検査（`enum Slot { Empty, Full(PairL) }` の `stride_slot` など）は、一致する
  - `-O0` と `-O3` で、同じ出力になる
- 期待の根拠
  - `Holder` は、規則7から、大きさが `4 + 16` の `20` で、要素の間隔も `20` である
- 原因
  - 使われない定義を消す処理（`src/internal/mir/passes/cleanup/program_dce.cpp`）が、enumのペイロードの型をたどらないので、ペイロードにしか現れない構造体の定義が消える
  - 定義の無い名前の型は、コード生成で `{ i32, [8 x i8] }`（12バイト）になり、ペイロードの領域が、その大きさになる

起票の前からあるissueと合わないと判断した理由は、次のとおりである。

- #1075 は、原因が同じ所にあると考えられる（構造体の定義が消える点と、値を1つ作ると正しくなる点が、同じである）が、本文の範囲に入らない
  - #1075 の本文は、対象を「構造体を変種に書いたtypedefユニオン」としていて、ペイロード付きenumに触れていない
  - #1075 の対応案（ユニオンの変種の型をたどる）だけでは、この形は直らない
- #403、#782、#783 は、ジェネリックenumの配置の問題で、この失敗は、型引数を持たないenumで起きる

## この項目を作る中で見つけた、他の不具合

次の動作は、検査に入れていない形で見つけた。
どれも、検査が検出する形ではないので、既知の失敗には登録していない。

| 内容 | 扱い |
|---|---|
| 日本語版の `structs.md` の「構造体のサイズは、全フィールドのサイズの合計です。」が、詰め物のある構造体で、実際の値と合わない | #545 にある（文書の誤りで、nativeは、規則5の値を出力する） |
| 明示した型引数の `size_of<T>()` が、どの型でも `4` を返し、`align_of<T>()` が、どの型でも `8` を返す | #488 と #491 にある。`CM-GEN-01` の範囲なので、検査に入れていない |
| ジェネリックenumの具体化（`Maybe<long>` など）の `__sizeof__`（`12`）と、配列の要素の間隔（`16`）が食い違う | #403 にある。10.17節が、規則を適用しないとしていて、`CM-MEM-09` の範囲なので、検査に入れていない |
| 関数ポインタのフィールドのアドレス（`&v.f`）が、フィールドのアドレスではなく、関数ポインタの値そのものになる | #892 と同じ動作である（#892 の本文は、変数と配列の要素を挙げていて、フィールドには触れていない）。検査は、関数ポインタの位置を取らない |
| 入れ子のフィールドの読み出しが、関数の実引数、算術、比較、仮引数の構造体、メソッドの中の `self` でも、誤った値になる | #1089 と同じ仕組みである（#1089 の本文に書いた） |
| インターフェースへのポインタを含む構造体を、2つの `Vector` の要素にすると、片方の要素が、もう片方の要素の値になるか、異常終了する | #1086 の影響である（#1086 の本文に書いた） |
| ジェネリック関数の中の `__sizeof__(T)` が、フィールドの無い構造体に `8` を、それをフィールドに持つ構造体に `10` を返す（外に書いた `__sizeof__` は、`1` と `3`） | #1088 と同じ型の問題である（#1088 の本文に書いた） |
| `__alignof__(int[3])` を、文字列の補間の中に書くと、警告だけでコンパイルが通り、式が文字のまま出力される | #1084 と同じ原因である（#1084 の本文に書いた） |

## 検査の作り方で避けた不具合

次の不具合は、この項目が確かめる動作とは別のものか、検査の出力を不安定にするものなので、検査が巻き込まれない形にしてある。

| 不具合 | 避け方 |
|---|---|
| #722 と #1090（具体化を型とするローカル変数が無いと、具体化の配置が変わる） | ジェネリック構造体の具体化を使う検査は、同じ具体化のローカル変数（`Pair<tiny, long> keep_pair_tiny_long;` など）を、関数の先頭に置く（この形そのものは、`consistent_unused_specialization` と `consistent_unused_element` だけで確かめる） |
| #1075 と #1091（構造体の値を作らないと、enumとユニオンの配置が変わる） | ペイロードや変種に構造体を持つenumとtypedefユニオンの検査は、その構造体のローカル変数（`PairL keep_slot_pair_l;` など）を、関数の先頭に置く（この形そのものは、`consistent_unused_payload` と `consistent_unused_enum_payload` だけで確かめる） |
| #745 と #1089（入れ子のフィールドの読み出しが、一時変数の外へ書く） | ジェネリック構造体の具体化をフィールドに持つ5個の構造体の、値を読む検査（`store_local_` の5件と、`nested_direct_` の5件）は、検査ごとに別のプログラムにする。位置と大きさの検査は、入れ子のフィールドの値を読まない |
| #1084（`__alignof__` に、後ろに `[N]` や `[]` の付く型と、`*` が2つ以上付く型をそのまま書くと、構文エラーになる） | `__alignof__` には、後ろに `[N]` や `[]` の付く型と、`*` が2つ以上付く型を、`typedef` の別名で書く（そのまま書く形は、`align_direct_` の4件だけで確かめる） |
| #1067（ポインタの配列などのローカル変数の宣言が、式として解釈される） | 変数の宣言では、ポインタの型を、`typedef` の別名で書く（`AlPMixed[3] arr;`） |
| #892（関数ポインタの変数や配列の要素の `&` が、関数ポインタの値そのものになる） | 関数ポインタの位置を、`&` で取らない（関数ポインタのフィールドの大きさは、前後のフィールドの位置で確かめる） |
| #926（ジェネリック関数の中の `__sizeof__` が、`Elem` のような名前の型パラメータと、`T[4]` で、型引数によらない値を返す） | 型パラメータの名前は、`T` と `U` にする（誤る形は、`generic_name_` と `generic_array_` の4件だけで確かめて、別のプログラムにする） |
| #491（ジェネリック関数の中の `__alignof__(T)` が、型引数によらず `8` を返す） | ジェネリック関数の中に `__alignof__(T)` を書くのは、`generic_align_` の2件だけにして、別のプログラムにする |
| #488（明示した型引数が、単相化へ伝わらない） | 型引数は、実引数の型から決まる形だけにする |
| #403（ジェネリックenumの具体化の `__sizeof__` が、実際の大きさより小さい） | ジェネリックenumを使わない（enumは、型引数を持たないものだけにする） |
| #1085（スライスの `__alignof__` が、要素のアライメントになる） | `__alignof__` に型をそのまま書く形のスライスは、要素のアライメントが `8` の `long[]` にする（構文エラーが直った後に、別の失敗にならないようにするためである） |

## 結果

macOS（arm64）での結果は、次のとおりである。

- 証明は、240個の関数の全てが、両方の最適化レベルで通った（480件）
- 実行の照合は、最適化レベルごとに1534件である
  - `-O0` は、1498件が一致し、36件が既知の失敗だった
  - `-O3` は、1501件が一致し、33件が既知の失敗だった
  - 新しい失敗と、未実施の組み合わせは無かった
- わざと壊した出力は、11件の全てを、両方の最適化レベルで検出した（22件）
- `make verify-native ITEM=CM-MEM-01 VERIFY_JOBS=3` は、1分20秒から1分40秒ほどで終わる
- 検査の量と種を変えた `make verify-native ITEM=CM-MEM-01 LEVEL=full SEED=7` でも、同じ組み合わせで、同じ結果になった

型ごとの結果は、次のとおりである。

- プリミティブ、関数ポインタ、`string`、`cstring`、インターフェース値、ペイロードの無いenumは、全ての検査が一致した
- ポインタと固定長配列は、`__alignof__` に型をそのまま書く形（`align_direct_` の3件）のほかは、全ての検査が一致した
- 構造体（手で並びを決めた44個、並べ替えの24個、2つのフィールドの組の36個）は、`__sizeof__`、`__alignof__`、フィールドの位置、要素の間隔、ポインタの加算、アドレスの倍数、値の重なりの、全ての検査が一致した
- 型引数を持たないペイロード付きenumとtypedefユニオンは、ペイロードの構造体のローカル変数を置いた形では、全ての検査が一致した
- ジェネリック構造体の具体化は、同じ具体化のローカル変数を置いた形では、全ての検査が一致した
- 一致しなかったのは、次の形だけで、どれも既知の失敗である
  - `__alignof__` に型をそのまま書く形（#1084）
  - スライスのアライメントと、スライスをフィールドに持つ構造体の大きさとアライメント（#1085）
  - インターフェースへのポインタの、`__sizeof__` と実際の配置の一致（#1086）
  - 整数のリテラル型と、それをフィールドに持つ構造体の大きさとアライメント（#1087）
  - フィールドの無い構造体の、`__sizeof__` と実際の配置の一致（#1088）
  - ジェネリック構造体の具体化をフィールドに持つ構造体の、入れ子のフィールドの値の読み出し（#745 と #1089）
  - 型の値をどこでも作らない形の、`__sizeof__` と実際の配置の一致（#722、#1075、#1090、#1091）
  - ジェネリック関数の中の、名前が `Elem` の型パラメータの `__sizeof__`、`__sizeof__(T[4])`、`__alignof__(T)`（#926 と #491）

x86-64向けにビルドした `cm`（macOSのRosettaで動かす）でも、同じ結果になった。

- 件数は、arm64と同じである（証明が480件、一致が2999件、既知の失敗が69件、新しい失敗が0件。わざと壊した出力は、22件の全てを検出）
- 失敗する検査も、arm64と同じである
- 検証の報告は、作業フォルダのパスを含む行と、「値が変わる検査」の3件（`store_local_wrap`、`nested_direct_wrap`、`nested_direct_mix` の `-O0`）の実際の値の行のほかは、arm64の報告と同じである
- かかった時間は、2分ほどである

Linuxでは動かしていない。
