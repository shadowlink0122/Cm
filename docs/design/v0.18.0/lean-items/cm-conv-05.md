# CM-CONV-05 enumの値と整数の変換

[検証の項目の一覧](../lean-verification-items.md) の `CM-CONV-05` を、nativeバックエンドについて実装した内容を書く。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

- 対象は、ペイロードの無いバリアントだけを持つenum（値enum）である
- 確かめるのは、次の3つである
  - バリアントに割り当てられる整数の値（値を書いたバリアント、値を省いたバリアント、入れ子の型の宣言を含む宣言）
  - enumの値から整数への変換（`as` を書く形と、書かない形）
  - 整数からenumの値への変換（`as` を書く形と、書かない形）
- 変換する整数の型は、次のとおりである
  - `as` を書く変換は、整数8種（`tiny`、`utiny`、`short`、`ushort`、`int`、`uint`、`long`、`ulong`）
  - `as` を書かない変換は、enumから `int` と `long` へ、`int` からenumへ
- 値の経路は、実行時の値と、定数の両方を通す
  - 実行時の値は、次の場所から読む
    - 仮引数
    - 配列の要素と、スライスの要素
    - 関数の戻り値
    - 構造体のフィールドと、ポインタの指す先
    - メソッドの `self`
    - グローバル変数
  - 定数は、次の場所に書く
    - バリアントの名前を式に直接書く
    - ローカルの `const` と、グローバルの `const`
    - グローバル変数の初期化子
- 変換した値の使い方は、次のとおりである
  - 出力
  - 算術、ビット演算、シフト、比較、単項演算の被演算子と、複合代入の右辺
  - 配列の添字
  - `switch` と `match` の対象
- 型エラーになる変換も確かめる
  - ペイロード付きenumのユニットバリアントを `int` へ渡す
  - 値enumの値を、別の値enumの変数へ渡す
- 方法は、証明と実行の照合である
  - 証明の対象は、変換だけを行う小さな関数106個である
  - グローバル変数、配列、構造体、ポインタ、ループを含むIRは、証明の仕組みが読めないので、実行の照合だけで確かめる
- 次のものは、他の項目が扱う
  - enumの `==` と `!=` の網羅は `CM-OP-14`
  - enumの配置（大きさとアライメント）は `CM-MEM` の項目
  - `match` の網羅性と評価の順は `CM-FLOW` の項目
  - 数値どうしの暗黙の変換は `CM-CONV-06`

## 期待値の根拠

期待値は `lean/CmVerify/Spec/Enum.lean` の定義で求める。

| 定義 | 内容 |
|---|---|
| `assign` | 宣言に書いた値の並び（省いたものは無し）から、バリアントに割り当てられる値を求める |
| `fits` | 値が `int` に収まるか |
| `bits` | バリアントの値の、`int` としてのビット列 |
| `same` | 整数の値が、`int` の値と、数として等しいか |
| `known` | 整数の値が、どれかのバリアントの値と、数として等しいか |
| `toInt` | enumの値から、整数の型への変換 |
| `ofInt` | 整数の値から、enumの値への変換 |
| `index` | 値から、バリアントの番号（宣言の順）を求める |

- 整数の型への変換そのものには、`lean/CmVerify/Spec/Int.lean` の `cast` を使う
- 被演算子にしたときの演算と比較には、`lean/CmVerify/Spec/Int.lean` の `binop`、`cmp`、`unop` を使う
- 複合代入には `lean/CmVerify/Spec/Compound.lean` の `intAssign`、`long` との比較には `lean/CmVerify/Spec/Mixed.lean` の `intCmp` を使う
- 検査の側は、宣言に書いた値の並びだけを持ち、バリアントの値は `assign` で求める

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/types/enums.md` の「値の指定とオートインクリメント」
  - 「メンバには整数値を割り当てることができます。省略した場合は 0 から始まり、前の値に +1 された値が自動的に割り当てられます。」
  - `enum Color { Red = 1, Green = 2, Blue = 4 }`
  - `enum Direction { North, East, South = 10, West }` の注釈は、`North` が `0`、`East` が `1`、`West` が `11 (10 + 1)` である
  - `println("North: {Direction::North as int}");` の注釈は `0`、`println("South: {Direction::South as int}");` の注釈は `10` である
- `docs/tutorials/ja/types/enums.md` の「ネスト型宣言（enum内enum・enum内struct）」
  - 「ネスト型宣言はvariantではないため、外側enumの値割り当てには影響しません。」
  - `enum Category { enum Sub { MEM = 10, REG, }, A = 5, B, }` で、`Category::A as int` の注釈は `5`、`Category::Sub::MEM as int` の注釈は `10` である
- `docs/design/CANONICAL_SPEC.md` の6.2節
  - 同じ宣言の注釈は「ネスト宣言は値スロットを消費しない（A=5, B=6）」である
  - 構造体の中に宣言したenum（`Outer::Mode`）の例がある
  - 入れ子の深さは任意である
- `docs/design/cm_grammar.md` の `enum_decl`
  - `enum_body_item ::= enum_variant | nested_type_decl` で、バリアントと入れ子の型の宣言を、どの順にも並べられる
  - 注釈は「ネスト型宣言（v0.17.1）はvariantではなく値スロットを消費しない」である
  - 最後のバリアントの後のカンマを許す
- `docs/design/cm_grammar.md` の `integer_literal`
  - 10進、16進（`0x`）、2進（`0b`）、8進（`0o`）のリテラルと、桁区切りのアンダースコアがある
- `docs/design/CANONICAL_SPEC.md` の10.16節
  - 「ペイロードの無いバリアントだけを持つenum（値enum）は、従来どおり`int`と互換である。」
  - ペイロード付きenumのユニットバリアントは、「`int`の変数や引数へ渡すと、型不一致のコンパイルエラーになる」
  - 例の `int k = Opt::None;` の注釈は、`エラー: Type mismatch in variable declaration 'k': expected 'int', got 'Opt'` である
- `docs/tutorials/ja/types/enums.md` の「ユニットバリアントを値として書く」
  - 「`int k = Opt::None;` は `Type mismatch in variable declaration 'k': expected 'int', got 'Opt'` になります。」
  - 「データを持つバリアントが1つも無いEnum（`enum Status { Ok, Error }` など）のメンバは、従来どおり `int` としても扱えます。」
- `docs/tutorials/ja/types/enums.md` の「Enumのメソッド（inherent impl）」
  - 「値enumの `self` は値渡し（int表現）」である
- `docs/design/CANONICAL_SPEC.md` の10.17節
  - ペイロードの無いenumの `__sizeof__` は「`4`（`int`と同じ）」である
- `docs/design/CANONICAL_SPEC.md` の10.3節
  - `int→long` の拡大は「暗黙可・無診断」である
  - 「整数同士の幅違いは従来どおりコード生成の幅合わせ（2の補数ラップ）による。」
- `docs/design/CANONICAL_SPEC.md` の10.7節
  - 「enum値とバリアント名定数の比較（`opt == Option::Some`）は従来どおりタグのみの比較である。」
- `docs/tutorials/ja/advanced/match.md` の「Enum値パターン」と「Enumとワイルドカード」
  - `int status = Status::Ok;` と書き、`int` の値を `Status::Ok` などのパターンで照合する
  - どのパターンにも一致しない値は、`_` のアームが選ばれる
- `docs/tutorials/ja/basics/control-flow.md` の「Enum値とswitch」と、`docs/tutorials/ja/types/enums.md` の「制御構文での利用」
  - enumの値を、`switch` の `case(Enum::Member)` と、`match` のバリアントのパターンで場合分けする
- `docs/tutorials/ja/types/enums.md` の「よくある間違い」の「異なるEnum型間の代入」
  - 「名前が異なる Enum は別の型として扱われるため、直接代入することはできません。」
  - 値enumどうしの例 `B val_b = val_a;` の注釈は「エラー: 型が一致しません」である（英語版の注釈は `Error: Type mismatch`）
- `docs/tutorials/ja/compiler/sv/semantics.md` の「5. enum は明示タグ値から幅を計算」
  - 整数の値をenumへ変換する `st = raw as Status;` の例がある（整数からenumへの `as` の例は、ここだけにある）
- `docs/design/missing-features.md` の「4. エラー処理・安全性」
  - 「範囲外int→enumのas-castが無検査」で、設計の判断が要ると書かれている

### 規則

1. 値を書いたバリアントの値は、書いた値である
2. 値を省いたバリアントの値は、最初のバリアントなら `0`、それ以外は前のバリアントの値に `1` を足した値である
3. 入れ子の型の宣言は、外側のenumの値の割り当てに影響しない（入れ子のenumの値は、そのenumの中だけで、規則の1と2で決まる）
4. 値enumの値は、バリアントの値を `int` として持つ（`E::V as int` は、バリアント `V` の値である）
5. 値enumの値から整数の型 `T` への変換は、`int` の値を `T` へ変換した結果である
   - `int` へは、値がそのままである
   - 広い型へは、符号拡張である
   - 狭い型へは、下位のビットを残す切り詰めである
   - 同じ幅の符号なしの型へは、ビット列をそのまま読み替える
6. 整数から値enumへの変換は、数として同じ値を持つバリアントになる
7. ペイロード付きenumのユニットバリアントを `int` の変数や引数へ渡すと、コンパイルエラーになる
8. 値enumの値を、名前の異なる値enumの変数へ代入すると、コンパイルエラーになる

規則の1から6は、`lean/CmVerify/Spec/Enum.lean` の定義に書いてある。
規則の7と8は、定義には無く、コンパイラが拒否することを確かめる検査（「型エラーになる変換」）で確かめる。

### 仕様に明記が無く、定義で決めた点

次の点は、定義を人が確認するときに見てほしい点である。

- 「`int`と互換」の向き
  - 10.16節の「ペイロードの無いバリアントだけを持つenum（値enum）は、従来どおり`int`と互換である。」を、両方の向きと読んだ
    - enumの値を `int` の位置に書けて、`int` の値をenumの位置に `as` を書かずに書ける
  - 別の読み方は、チュートリアルの「メンバは、従来どおり `int` としても扱えます」のとおり、enumから `int` への向きだけを指す、と読む読み方である
    - この読み方では、`int` の値をenumの位置に書くには `as` が要り、`as` を書かなければコンパイルエラーになる
    - 文書にある整数からenumへの変換の例は、`as` を書いた `st = raw as Status;` だけである
  - 2つの読み方で結果が分かれるのは、`int` の値を、`as` を書かずにenumの位置に書く入力だけである
    - enumの位置は、初期化、代入、実引数、`return`、構造体リテラルのフィールド、配列リテラルの要素、グローバルの初期化子である
  - 次の入力は、どちらの読み方でも同じ結果になる
    - enumから整数への変換
    - `as` を書いた整数からenumへの変換
    - `int` の値をバリアントの名前で照合する `match` と `switch`
  - 今のnativeは、`as` を書かない `int` からenumへの変換を、診断なしで受理する（採った読み方と合う）
  - #549 の備考も、`int` の値を値enumへ代入する `Color s = n;` が診断なしで通ることを、仕様の「`int` と互換」に沿った挙動としている
  - 別の読み方を採るなら、定義（`ofInt`）は変えずに、次の検査を、コンパイルエラーを確かめる検査に変えることになる
    - 証明と実行の照合の両方にある関数11個（`imp_ret_<enum>`、`imp_init_<enum>`、`imp_assign_<enum>`、`imp_arg_<enum>` の8個と、`const_imp_<バリアント>_level` の3個）
    - 整数からenumへの変換の経路のうち、`as` を書かない8つの経路の16件（`into_implit`、`into_impvar`、`into_impglobalconst`、`into_impglobalinit`、`into_array`、`into_field`、`into_store`、`into_pass`）
    - `unknown_implicit_<enum>` の2件
    - わざと壊した出力の `int-converts-to-previous-variant`（対象の `into_implit_level` が無くなる）
- バリアントの値の範囲
  - `int` に収まる整数だけを扱う（`fits`）
  - チュートリアルは「整数値」とだけ書いていて、範囲を定めていない
  - 10.16節の「`int`と互換」と、10.17節の大きさ（`int` と同じ `4`）から、`int` に収まる値だけを対象にした
  - `int` に収まらない値の宣言は、「対象にしないもの」に書く
- バリアントの値の書き方
  - `docs/design/cm_grammar.md` の `enum_variant` には、値を書く形（`名前 = 値`）の規則が無い
  - 負の値を書いた宣言の例は、文書に無い（チュートリアルの「整数値」に、負の値を含めた）
  - 16進、2進、8進のリテラルと、桁区切りのあるリテラルで値を書いた宣言の例も、文書に無い（`integer_literal` の値を、そのまま値とした）
- `int` 以外の型への変換
  - 例があるのは `as int` だけである
  - 10.16節の「`int`と互換」から、`int` の値を変換するのと同じとした（規則の5）
- `as` を書かない `long` への変換
  - 10.3節が「暗黙可・無診断」としているのは、初期化、代入、複合代入、`return` である
  - 実引数、構造体リテラルのフィールド、配列リテラルの要素、グローバルの初期化子に書いた場合も、`int` の値を `long` へ広げた値になるものとした
- 整数からenumへの変換（規則の6）
  - 文書に直接の文が無い
  - 符号なしの型や広い型の値は、ビット列を `int` として読んだ値ではなく、その型の数としての値で比べる（`uint` の `4294967291` は、値が `-5` のバリアントと等しくない）
  - どのバリアントの値とも数として等しくない整数からの変換は、結果を規定しない
    - `docs/design/missing-features.md` は「無検査」と書いていて、今の実装では実行時エラーにならない
    - 証明の定理は、全ての入力について、止まるかどうかが定義と同じであることを求めるので、定義は「止まらない」とした
    - 範囲の検査を入れると決まれば、`ofInt` の `panic` と、`unknown_<種類>_<enum>` の検査を変える
- どのバリアントの値でもないビット列を持つenumの値
  - そのような値からの変換の結果も、規定しない（そのような値は、規定しない変換でしか作れない）
- 演算子の被演算子
  - enumの値を、算術、ビット演算、シフト、比較、単項演算の被演算子と、複合代入の右辺に書けることは、10.16節の「`int`と互換」から読んだ
  - 結果は、`int` へ変換した値で計算した結果とした
  - `long` の値との比較は、`int` の値を `long` へ広げて比べるものとした（10.2節の「整数同士の幅混在（`int × long` 等）は従来どおりコード生成の幅合わせによる（結果型はより広い方）。」）
- 配列の添字と、`switch` の `case`
  - enumの値を配列の添字に書く例と、`int` の値を `case(Enum::Member)` で照合する例は、文書に無い
  - 10.16節の「`int`と互換」から、`int` としての値で、要素と `case` を選ぶものとした
- `-2147483648` の書き方
  - `Edge` の宣言と、enumへ変換する整数のリテラルに、`-2147483648` を書いている
  - リテラルの `2147483648` は `int` に収まらないので、単項の `-` を付けた式の型が `int` か `long` かを、文書から決められない
  - 値は、どちらに読んでも、数として `-2147483648` で、`int` に収まる
  - `as` を書かずにenumの位置に書いた `-2147483648` は、`long` と読む場合も、10.3節の「宛先に適合するリテラル」と同じに、受理されるものとした（`as` を書かない経路の `Edge` の検査のうち、最初のバリアントの行が、これに当たる）
  - 期待値は、どちらに読んでも同じになる
  - 今のnativeは、診断なしで受理し、値は `-2147483648` になる

### 定義の確認

`lean/CmVerify/Spec/Enum/Test.lean` が、ビルドのときに定義を確かめる。

- チュートリアルと仕様書に書かれた例
  - `Status { Ok, Error, Pending }` は `0`、`1`、`2`
  - `Color { Red = 1, Green = 2, Blue = 4 }` は `1`、`2`、`4`
  - `Direction { North, East, South = 10, West }` は `0`、`1`、`10`、`11`
  - `Category { A = 5, B }` は `5`、`6`、`Sub { MEM = 10, REG }` は `10`、`11`
  - `Direction::North as int` は `0`、`Direction::South as int` は `10`、`Category::A as int` は `5`、`Category::Sub::MEM as int` は `10`
- 規則から手で決まる例
  - 値を省いたバリアントが、それまでの最大の値ではなく、前の値から決まること（`{ 30, 20, 10, 省く }` は `11`）
  - 負の値から、省いた値で `0` をまたぐ宣言（`{ -1, 省く, 省く }` は `-1`、`0`、`1`）
  - `int` の範囲の両端
  - 広い型への符号拡張、符号なしの型への読み替え、狭い型への切り詰め
  - 符号なしの型の値と、広い型の値からの変換（`utiny` の `255` は値が `255` のバリアントになり、値が `-1` のバリアントにはならない）
- 8ビットの全ての値と、16ビットの境目の近くの値について、バリアントの値かどうかの判定（`known`）が、数として比べた結果と同じであること
- 全ての値について成り立つ性質の定理
  - `int` への変換と、`int` からの変換は、ビット列を変えない
  - enumの値を `int` へ変換してenumへ戻すと、元の値になり、規定するかどうかも変わらない
  - 変換は、実行時エラーにならない
  - バリアントの値からの変換は、どの幅の型へも、必ず規定される

## 値の受け渡し

変換だけを行う小さな関数を作り、引数で値を渡す。

```cm
enum Level { Low = -5, Mid, High = 100 }

long to_long_level(Level d) { return d as long; }
int ret_int_level(Level d) { return d; }
Level from_utiny_level(utiny n) { return n as Level; }
Level imp_assign_level(int n) { Level d = Level::Low; d = n; return d; }
int add_level(Level d, int n) { return d + n; }
bool lt_level(Level a, Level b) { return a < b; }
utiny const_low_utiny_level() { return Level::Low as utiny; }
```

- 整数は、その型の値として渡し、結果を10進で出力する
- enumの値は、バリアントの名前で渡す
- enumの値を返す関数の結果は、呼び出した側で `as int` を付けて、`int` の値として出力する
- `bool` は、`true` か `false` として出力する
- 実行時の値の検査は、値の配列をループで回して、仮引数の値の全ての組を渡す

```cm
Level[3] a0 = [Level::Low, Level::Mid, Level::High];
for (int i = 0; i < 3; i++) {
    println("{to_long_level(a0[i])}");
}
utiny[1] a0 = [100];
for (int i = 0; i < 1; i++) {
    println("{from_utiny_level(a0[i]) as int}");
}
```

この方法は、整数と `bool` の出力が正しいことと、enumの値の `as int` が正しいことを前提にしている。
`as int` そのものは、`to_int_<enum>` の証明と、バリアントに割り当てられる値の検査で確かめる。

## 組み合わせ

検査は、次の10種類である。

| 種類 | 内容 | 方法 | 件数 |
|---|---|---|---|
| 変換だけを行う関数 | 仮引数で受けた値と、バリアントの名前を、1つの関数の中で変換する | 証明、実行 | 106 |
| バリアントに割り当てられる値 | 宣言の形を変えた20のenumの、全てのバリアントの値 | 実行 | 60 |
| `as` で整数へ変換する経路 | 値の置き場所を変えて、enumの値を整数8種へ変換する | 実行 | 208 |
| `as` を書かない変換の経路 | バリアントの名前とenumの値を、`int` と `long` の位置に書く | 実行 | 36 |
| 演算子の被演算子と配列の添字 | enumの値を、演算子の被演算子と、配列の添字に書く | 実行 | 103 |
| 整数からenumへの変換 | バリアントの値と同じ整数と、どのバリアントの値でもない整数を変換する | 実行 | 38 |
| `switch` と `match` の対象 | enumの値と `int` の値を、バリアントの名前で場合分けする | 実行 | 12 |
| 疑似乱数で作る値enum | 種から作った宣言で、値の割り当てと変換を確かめる | 実行 | 28 |
| 型エラーになる変換 | コンパイラが拒否することを確かめる | 実行 | 8 |
| チュートリアルの例 | チュートリアルに書かれたとおりのプログラム | 実行 | 15 |

変換を、型と経路の全ての組で確かめるenumは、次の2つである。

| enum | 宣言 | バリアントの値 |
|---|---|---|
| `Level` | `enum Level { Low = -5, Mid, High = 100 }` | `-5`、`-4`、`100` |
| `Edge` | `enum Edge { Lowest = -2147483648, AfterLowest, Minus = -1, Zero, One, Byte = 255, ByteNext, Half = 32768, Big = 65536, Highest = 2147483647 }` | `-2147483648`、`-2147483647`、`-1`、`0`、`1`、`255`、`256`、`32768`、`65536`、`2147483647` |

- `Level` は、負の値から始まり、値を省いたバリアントと、値が飛ぶバリアントを持つ
- `Edge` は、`int` の範囲の両端と、狭い型の範囲の境目の値を持つ（`255` と `256` は8ビット、`32768` と `65536` は16ビットの境目である）

### 証明

- 証明の対象は、変換だけを行う小さな関数106個である（`lean/CmVerify/Items/Cm/Conv05/Functions.lean`）
- enumの仮引数と戻り値は、IRでは `i32` である（`cm compile --lir-opt` の出力で確かめた）
- enumの仮引数は32ビットのビット列の全ての値で、整数の仮引数は型の幅のビット列の全ての値で量化する
- 定理は、次のことを述べる
  - 関数が、未定義の動作にならず、実行時エラーで止まらず、何も出力しない
  - 定義が値を規定する入力では、戻り値が、`Spec.Enum` の定義で書いた式の値と一致する
- どのバリアントの値でもない入力については、未定義の動作にならず、止まらず、何も出力しないことだけを確かめる（値は規定しない）
- 証明が通らないときは、反例の値で関数を実行し、実行でも値が違うことを確かめる
  - enumの仮引数の反例が、どのバリアントの値でもないときは、実行では確かめられない（値を書く方法が無い）
- 次のものは、証明の対象にしない（実行の照合で確かめる）

| 対象にしないもの | 理由 |
|---|---|
| 値の置き場所を変えた経路 | グローバル変数、配列、スライス、構造体、ポインタを通した読み書きと、ループになる |
| 演算子の被演算子の検査のうち、関数にしていないもの | 配列とループを使う（関数にした `add_level` などの6個は、証明の対象である） |
| `switch` と `match` の関数 | 場合分けは `CM-FLOW` の項目が扱うので、実行の照合だけにした |
| 疑似乱数で作る値enumの関数 | 種で宣言が変わる（証明の対象は、種を受け取らない） |
| チュートリアルの例 | 例のプログラムの全体を動かして、出力を確かめるものである |

### 変換だけを行う関数

`lean/CmVerify/Items/Cm/Conv05/Functions.lean` の106個である。
どの関数も、証明の対象と、実行の照合の両方に使う。
表の `<Enum>` は `Level` か `Edge`、`<型>` は整数の型である。

| 名前 | 関数の本体 | 型 | 数 |
|---|---|---|---|
| `to_<型>_<enum>` | `return d as <型>;` | 整数8種 | 16 |
| `ret_<型>_<enum>` | `return d;`（戻り値の型が `<型>`） | `int`、`long` | 4 |
| `init_<型>_<enum>` | `<型> x = d; return x;` | `int`、`long` | 4 |
| `assign_<型>_<enum>` | `<型> x = 0; x = d; return x;` | `int`、`long` | 4 |
| `arg_<型>_<enum>` | `return take_<型>(d);`（仮引数の型が `<型>`） | `int`、`long` | 4 |
| `from_<型>_<enum>` | `return n as <Enum>;` | 整数8種 | 16 |
| `imp_ret_<enum>` | `return n;`（戻り値の型が `<Enum>`） | `int` | 2 |
| `imp_init_<enum>` | `<Enum> d = n; return d;` | `int` | 2 |
| `imp_assign_<enum>` | `<Enum> d = <最初のバリアント>; d = n; return d;` | `int` | 2 |
| `imp_arg_<enum>` | `return same_<enum>(n);`（仮引数の型が `<Enum>`） | `int` | 2 |
| `round_<型>_<enum>` | `return (n as <Enum>) as <型>;` | `int`、`long`、`utiny` | 6 |
| `round_enum_<enum>` | `return (d as int) as <Enum>;` | | 2 |
| `add_level` | `return d + n;` | | 1 |
| `lt_level`、`eq_level`、`ge_edge` | `return a < b;`（演算子は名前のとおり） | | 3 |
| `eq_int_level`、`gt_int_level` | `return d == n;`（`n` は `int`。演算子は名前のとおり） | | 2 |
| `const_<バリアント>_<型>_level` | `return Level::Low as <型>;` | 整数8種 | 24 |
| `ret_const_<バリアント>_<型>_level` | `return Level::Low;`（戻り値の型が `<型>`） | `int`、`long` | 6 |
| `const_from_<バリアント>_level` | `return (-5) as Level;` | | 3 |
| `const_imp_<バリアント>_level` | `return (-5);`（戻り値の型が `Level`） | | 3 |

実行の照合で渡す値は、次のとおりである。

- enumの仮引数には、全てのバリアントを渡す
- 整数からenumへ変換する関数には、バリアントの値のうち、仮引数の型に収まるものを渡す（`from_utiny_edge` には `0`、`1`、`255`）
- `add_level` には、全てのバリアントと、`0`、`1`、`-1`、`1000`、`-1000` の全ての組を渡す（あふれない組だけである）
- enumの値どうしを比べる関数には、バリアントの全ての組を渡す
- enumの値と `int` の値を比べる関数には、全てのバリアントと、バリアントの値とその前後の値の、全ての組を渡す

### バリアントに割り当てられる値

`lean/CmVerify/Items/Cm/Conv05/Values.lean` である。
宣言の形を変えた20のenumについて、全てのバリアントの値を、3つの書き方で確かめる。

| 検査 | 内容 |
|---|---|
| `value_name_<enum>` | バリアントの名前を、出力する式の中で直接 `as int` で変換する |
| `value_var_<enum>` | バリアントをローカル変数に入れ、`as int` で変換するだけの関数へ渡す |
| `value_global_<enum>` | グローバルの `const` の初期化子で、バリアントの名前を `as int` で変換する |

| enum | 宣言 | バリアントの値 | 確かめること |
|---|---|---|---|
| `Plain` | `enum Plain { First, Second, Third, Fourth }` | `0`、`1`、`2`、`3` | 値を全て省く |
| `Fixed` | `enum Fixed { Red = 1, Green = 2, Blue = 4 }` | `1`、`2`、`4` | 値を全て書く（チュートリアルの `Color` と同じ値） |
| `Direction` | `enum Direction { North, East, South = 10, West }` | `0`、`1`、`10`、`11` | 途中だけ書く（チュートリアルの例） |
| `Level` | `enum Level { Low = -5, Mid, High = 100 }` | `-5`、`-4`、`100` | 負の値の次を省く |
| `Cross` | `enum Cross { Below = -1, Origin, Above }` | `-1`、`0`、`1` | 省いた値で `0` をまたぐ |
| `Edge` | 上の表のとおり | 上の表のとおり | `int` の範囲の両端 |
| `Down` | `enum Down { Top = 30, Middle = 20, Bottom = 10, After }` | `30`、`20`、`10`、`11` | 省いた値が、最大の値ではなく、前の値から決まる |
| `Tail` | `enum Tail { Head, Next, Last = 7 }` | `0`、`1`、`7` | 最後だけ書く |
| `Lead` | `enum Lead { Start = 3, Follow, Finish }` | `3`、`4`、`5` | 最初だけ書く |
| `Single` | `enum Single { Only = 42 }` | `42` | バリアントが1つ |
| `Comma` | `enum Comma { Pre, Set = 5, Post, }` | `0`、`5`、`6` | 最後のバリアントの後のカンマ |
| `Category` | `enum Category { enum Sub { MEM = 10, REG, }, A = 5, B, }` | `5`、`6` | 入れ子の宣言を持つenum（チュートリアルと6.2節の例） |
| `Category::Sub` | 同じ宣言 | `10`、`11` | enumの中に宣言したenum |
| `Outer::Mode` | `struct Outer { struct Inner { int mem; }; enum Mode { FAST, SLOW, } Inner inner; Mode mode; }` | `0`、`1` | 構造体の中に宣言したenum（6.2節の例） |
| `Shell::Core::Run` | `struct Shell { struct Core { enum Run { Idle = 7, Busy, Halt = -1 } int load; }; int rank; }` | `7`、`8`、`-1` | 2段の入れ子の中に宣言したenum |
| `Mixed` | `enum Mixed { Zero, enum Inner { P = 3, Q, }, One, Two = 7, struct Extra { int n; }, Eight }` | `0`、`1`、`7`、`8` | 入れ子の宣言の次の、値を省いたバリアント |
| `Mixed::Inner` | 同じ宣言 | `3`、`4` | バリアントの間に宣言したenum |
| `Front` | `enum Front { enum Tag { T = 9, U, }, Head, Next }` | `0`、`1` | 入れ子の宣言の次の、最初のバリアント |
| `Front::Tag` | 同じ宣言 | `9`、`10` | 最初のバリアントの前に宣言したenum |
| `Radix` | `enum Radix { Hex = 0x10, Bin = 0b101, Oct = 0o17, Sep = 1_000, After, Top = 0x7FFF_FFFF }` | `16`、`5`、`15`、`1000`、`1001`、`2147483647` | 10進でないリテラルと、桁区切りのあるリテラル |

- チュートリアルと6.2節の例（`Category`）は、入れ子の宣言の次のバリアントに値を書いているので、入れ子の宣言が値を消費しても、結果が変わらない
- `Mixed` と `Front` は、入れ子の宣言の直後に、値を省いたバリアントを置いて、入れ子の宣言が値を消費しないことを確かめる
- 入れ子のenumの値は、1つずつローカル変数に入れる（理由は「検査の作り方で避けた不具合」に書く）

### `as` で整数へ変換する経路

`lean/CmVerify/Items/Cm/Conv05/Paths.lean` である。
`Level` と `Edge` の全てのバリアントを、整数8種へ `as` で変換する。
値の置き場所を変えた13の経路があり、経路、enum、型の組ごとに1つの検査を作る（13 × 2 × 8 = 208件）。
どの検査も、宣言の順に、バリアントごとに1行ずつ、変換した値を出力する。

| 検査 | 内容 |
|---|---|
| `name_<型>_<enum>` | バリアントの名前を、出力する式の中で直接変換する |
| `local_<型>_<enum>` | バリアントで初期化したローカル変数を変換する |
| `localconst_<型>_<enum>` | ローカルの `const` を変換して、ローカルの `const` に入れる |
| `globalconst_<型>_<enum>` | グローバルの `const` の初期化子で、バリアントの名前を変換する |
| `globalinit_<型>_<enum>` | グローバル変数の初期化子で、バリアントの名前を変換する |
| `constenum_<型>_<enum>` | 型がenumのグローバルの `const` を変換する |
| `globalenum_<型>_<enum>` | 型がenumのグローバル変数を変換する |
| `array_<型>_<enum>` | enumの配列の要素を、ループの中で変換する |
| `slice_<型>_<enum>` | enumのスライスの要素を、ループの中で変換する |
| `result_<型>_<enum>` | 関数の戻り値を変換する |
| `field_<型>_<enum>` | 構造体のフィールドを変換する（前後に `tiny` のフィールドを置く） |
| `pointer_<型>_<enum>` | ポインタ越しに読んだ値を変換する |
| `method_<型>_<enum>` | メソッドの中で `self` を変換する |

- 仮引数で受けた値を変換する経路は、「変換だけを行う関数」の `to_<型>_<enum>` が通す
- 期待する行は、経路によらず同じである（`Level` を `utiny` へ変換すると `251`、`252`、`100`）

### `as` を書かない変換の経路

`lean/CmVerify/Items/Cm/Conv05/Implicit.lean` である。
`Level` と `Edge` の全てのバリアントを、`as` を書かずに、`int` と `long` の位置に書く。
9つの経路があり、経路、enum、型の組ごとに1つの検査を作る（9 × 2 × 2 = 36件）。

| 検査 | 内容 |
|---|---|
| `imp_name_<型>_<enum>` | バリアントの名前でローカル変数を初期化する（`int x0 = Level::Low;`） |
| `imp_local_<型>_<enum>` | enumのローカル変数で、ローカル変数を初期化する |
| `imp_store_<型>_<enum>` | バリアントの名前を、ローカル変数へ代入する |
| `imp_pass_<型>_<enum>` | バリアントの名前を、実引数に書く |
| `imp_field_<型>_<enum>` | バリアントの名前を、構造体リテラルのフィールドに書く |
| `imp_array_<型>_<enum>` | バリアントの名前を、配列リテラルの要素に書く |
| `imp_localconst_<型>_<enum>` | バリアントの名前でローカルの `const` を初期化する |
| `imp_globalconst_<型>_<enum>` | バリアントの名前でグローバルの `const` を初期化する |
| `imp_globalinit_<型>_<enum>` | バリアントの名前でグローバル変数を初期化する |

- 仮引数で受けた値を変換する形（`return`、初期化、代入、実引数）は、「変換だけを行う関数」の `ret_<型>_<enum>` などが通す
- `long` の位置に書いた負の値のバリアントは、符号拡張した値になる（`Level::Low` は `-5`）

### 演算子の被演算子と、配列の添字

`lean/CmVerify/Items/Cm/Conv05/Operands.lean` である。
enumの値を、演算子の被演算子と、配列の添字に書いた結果が、`int` へ変換した値で計算した結果になることを確かめる。
演算そのものの網羅は `CM-OP` の項目が扱うので、あふれない値と、`0` でない除数と、負でないシフト量だけを使う。

二項演算は、`+`、`-`、`*`、`/`、`%`、`&`、`|`、`^`、`<<`、`>>` の10個である。
検査の名前の `<演算>` は、順に `add`、`sub`、`mul`、`div`、`mod`、`and`、`or`、`xor`、`shl`、`shr` である。
相手にする `int` の値は、演算ごとに3つか4つである（`/` と `%` は `1`、`-1`、`3`、`-7`）。

| 検査 | 内容 | 数 |
|---|---|---|
| `operand_<演算>_level` | バリアントの名前を左に、`int` のリテラルを右に書く | 10 |
| `operand_global_<演算>_level` | 同じ式を、グローバルの `const` の初期化子に書く | 10 |
| `operand_<演算>_rev_level` | `int` のリテラルを左に、バリアントの名前を右に書く（シフトを除く） | 8 |
| `operand_var_<演算>_level` | 配列から読んだenumの値を左に、配列から読んだ `int` の値を右に書く | 10 |
| `operand_var_<演算>_rev_level` | 配列から読んだ `int` の値を左に、配列から読んだenumの値を右に書く（シフトを除く） | 8 |

比較は、`==`、`!=`、`<`、`<=`、`>`、`>=` の6個である。
検査の名前の `<比較>` は、順に `eq`、`ne`、`lt`、`le`、`gt`、`ge` である。

| 検査 | 内容 | 数 |
|---|---|---|
| `operand_<比較>_level` | バリアントの名前どうしを比べる | 6 |
| `operand_global_<比較>_level` | 同じ式を、グローバルの `const` の初期化子に書く | 6 |
| `operand_<比較>_int_level` | バリアントの名前と、`int` のリテラルを比べる | 6 |
| `operand_var_<比較>_level` | enumの変数と、バリアントの名前を比べる | 6 |
| `operand_int_<比較>_level` | `int` の変数と、バリアントの名前を比べる | 6 |
| `operand_int_<比較>_rev_level` | バリアントの名前と、`int` の変数を比べる | 6 |
| `operand_long_<比較>_level` | `long` の変数と、バリアントの名前を比べる | 6 |

- `int` の値は、バリアントの値と、その前後の値である
- `long` の値は、バリアントの値と、それに `4294967296` を足した値と引いた値である（下位32ビットだけが同じ値を、等しいとしないことを確かめる）

そのほかの検査は、次のとおりである。

| 検査 | 内容 | 数 |
|---|---|---|
| `operand_lt_edge` | `int` の範囲の両端の値を持つバリアントの名前どうしの `<` | 1 |
| `operand_sum_level` | バリアントの名前どうしの `+` | 1 |
| `operand_neg_level`、`operand_not_level` | バリアントの名前に、単項の `-` と `~` を書く | 2 |
| `operand_var_neg_level`、`operand_var_not_level` | enumの変数に、単項の `-` と `~` を書く | 2 |
| `operand_compound_<演算>_level` | `int` の変数への `+=`、`-=`、`*=` の右辺に、バリアントの名前を書く | 3 |
| `index_name_<enum>` | バリアントの名前を、配列の添字に書いて読む | 2 |
| `index_param_<enum>` | 仮引数で受けたenumの値を、配列の添字に書いて読む | 2 |
| `index_store_<enum>` | バリアントの名前を添字に書いて書き込み、配列の全ての要素を読む | 2 |

- 添字の検査のenumは、値が小さく、負でない `Plain` と `Direction` である
  - 配列の長さは `12` で、`Direction::West`（値は `11`）が最後の要素を指す
  - `Direction` は、バリアントの値（`0`、`1`、`10`、`11`）と、宣言の順の番号（`0`、`1`、`2`、`3`）が違うので、どちらで要素を選んだかを見分けられる
- 演算子の式の結果は、ローカル変数に入れてから出力する（グローバルの `const` の初期化子に書く検査は、その `const` を出力する）
- 添字の検査は、読んだ要素を、そのまま出力する

### 整数からenumへの変換

`lean/CmVerify/Items/Cm/Conv05/FromInt.lean` である。
バリアントの値と同じ整数を、`as` を書く形と書かない形でenumへ変換し、数として同じ値を持つバリアントになることを確かめる。

変換した結果を `int` へ戻して出力する検査は、13の経路を `Level` と `Edge` に当てはめた26件である。

| 検査 | 内容 | `as` |
|---|---|---|
| `into_aslit_<enum>` | 整数のリテラルで、enumのローカル変数を初期化する | 書く |
| `into_implit_<enum>` | 同上 | 書かない |
| `into_asvar_<enum>` | `int` のローカル変数で、enumのローカル変数を初期化する | 書く |
| `into_impvar_<enum>` | 同上 | 書かない |
| `into_localconst_<enum>` | 整数のリテラルで、ローカルの `const` を初期化する | 書く |
| `into_globalconst_<enum>` | 整数のリテラルで、グローバルの `const` を初期化する | 書く |
| `into_impglobalconst_<enum>` | 同上 | 書かない |
| `into_globalinit_<enum>` | 整数のリテラルで、グローバル変数を初期化する | 書く |
| `into_impglobalinit_<enum>` | 同上 | 書かない |
| `into_array_<enum>` | 整数のリテラルを、enumの配列リテラルの要素に書く | 書かない |
| `into_field_<enum>` | 整数のリテラルを、構造体リテラルのenumのフィールドに書く | 書かない |
| `into_store_<enum>` | 整数のリテラルを、enumのローカル変数へ代入する | 書かない |
| `into_pass_<enum>` | 整数のリテラルを、enumの仮引数へ渡す | 書かない |

変換した結果がどのバリアントかを確かめる検査は、6件である。

| 検査 | 内容 |
|---|---|
| `which_equal_<enum>` | 変換した値を、全てのバリアントの名前と `==` で比べる（一致するのは、1つだけである） |
| `which_match_<enum>` | 変換した値を、式形式の `match` で、バリアントの番号にする |
| `which_switch_<enum>` | 変換した値を、`switch` で、バリアントの番号にする |

どのバリアントの値でもない整数からの変換の検査は、6件である。
結果を規定しないので、プログラムが止まらずに、`int` の値を1行ずつ出力することだけを確かめる。

| 検査 | 内容 |
|---|---|
| `unknown_as_<enum>` | バリアントの値の近くの、どのバリアントの値でもない `int` の値（`Level` では `-6`、`2`、`-3`、`3`）を、`as` で変換する |
| `unknown_implicit_<enum>` | 同じ値を、`as` を書かずに変換する |
| `unknown_wide_<enum>` | `int` に収まらない `long` と `uint` の値を、`as` で変換する（下位32ビットは、バリアントの値と同じである） |

- 整数8種の値を仮引数で受けて変換する形は、「変換だけを行う関数」の `from_<型>_<enum>` が通す

### `switch` と `match` の対象

`lean/CmVerify/Items/Cm/Conv05/Select.lean` である。
enumの値と `int` の値を、バリアントの名前で場合分けする（`Level` と `Edge` で12件）。

| 検査 | 内容 |
|---|---|
| `match_enum_<enum>` | enumの値を、式形式の `match` で、バリアントの番号にする |
| `switch_enum_<enum>` | enumの値を、`switch` の `case(Enum::Member)` で、バリアントの番号にする |
| `match_name_<enum>` | バリアントの名前を、実引数に直接書いて、同じ関数へ渡す |
| `match_int_<enum>` | `int` の値を、バリアントの名前のパターンで照合する |
| `switch_int_<enum>` | `int` の値を、`switch` の `case(Enum::Member)` で照合する |
| `match_print_<enum>` | enumの値を、文形式の `match` で場合分けして、バリアントの名前を出力する |

- `match_int_<enum>` と `switch_int_<enum>` には、バリアントの値と、どのバリアントの値でもない値を渡す
  - バリアントの値は、宣言の順の番号ではなく、`int` としての値で照合される
  - どのバリアントの値でもない値は、`_` のアームと、`else` のブロックが選ばれる
- `match` の網羅性と、アームの評価の順は、この項目では確かめない

### 疑似乱数で作る値enum

`lean/CmVerify/Items/Cm/Conv05/Random.lean` である。
種から値enumの宣言を作り、宣言ごとに7つの検査を作る。

- バリアントは2つから8つで、バリアントごとに、値を書くか省くかと、書く値を、疑似乱数で決める
- 値は、小さい値、`int` の範囲の両端の近く、狭い型の範囲の境目、中くらいの値から選ぶ
- 同じ値のバリアントができないように、使った値を避ける
- 期待値は、作った宣言に書いた値の並びから、`Spec.Enum` の定義で求める（宣言を作るときに選んだ値は、期待値に使わない）
- 宣言の数は、`LEVEL=quick` で4つ、`LEVEL=full` で24である

| 検査 | 内容 |
|---|---|
| `value_name_rnd<番号>` | バリアントの名前を `as int` で変換する |
| `to_long_rnd<番号>`、`to_uint_rnd<番号>`、`to_short_rnd<番号>`、`to_utiny_rnd<番号>` | 仮引数で受けた値を変換する |
| `from_int_rnd<番号>` | バリアントの値と同じ `int` の値を、enumへ変換して戻す |
| `which_match_rnd<番号>` | 変換した値を、式形式の `match` で、バリアントの番号にする |

作った宣言が、どの種でも検査に使えること（値が `int` に収まり、同じ値のバリアントが無いこと）と、値を省いたバリアント、負の値、16ビットに収まらない値が出ることは、ビルドのときに6つの種で確かめる。

### 型エラーになる変換

`lean/CmVerify/Items/Cm/Conv05/Rejects.lean` である。
コンパイラが拒否することを、診断の文面と、コンパイルの終了コードが `0` でないことで確かめる。

ペイロード付きenumのユニットバリアントを `int` へ渡す検査は、5件である。

| 検査 | 内容 | 探す診断 |
|---|---|---|
| `reject_payload_decl` | `int k = Opt::None;` | `Type mismatch in variable declaration 'k': expected 'int', got 'Opt'` |
| `reject_payload_local` | `Opt o = Opt::None; int k = o;` | `mismatch` |
| `reject_payload_store` | `int k = 0; k = Opt::None;` | `mismatch` |
| `reject_payload_arg` | `take_int(Opt::None)` | `mismatch` |
| `reject_payload_arg_local` | `Opt o = Opt::None; take_int(o)` | `mismatch` |

- 拒否されることの根拠は、10.16節の「`int`の変数や引数へ渡すと、型不一致のコンパイルエラーになる」である
- `reject_payload_decl` は、10.16節とチュートリアルが載せている診断の文面を探す
- 他の4件は、文面を文書が載せていないので、エラーであること（`error: `）と、型の不一致であること（`mismatch`）だけを探す
- 宣言は、10.16節の例の `enum Opt { Some(int), None }` である

別の値enumの値を代入する検査は、3件である。

| 検査 | 内容 |
|---|---|
| `reject_other_enum_decl` | `A val_a = A::X; B val_b = val_a;`（チュートリアルの例） |
| `reject_other_enum_name` | `B val_b = A::X;` |
| `reject_other_enum_store` | `A val_a = A::X; B val_b = B::X; val_b = val_a;` |

- 拒否されることの根拠は、チュートリアルの「異なるEnum型間の代入」の「名前が異なる Enum は別の型として扱われるため、直接代入することはできません」と、例の注釈の「エラー: 型が一致しません」である
- 宣言は、同じ例の `enum A { X }` と `enum B { X }` である
- 診断は、`error: ` と `mismatch` を探す
- 今のnativeは、3件とも拒否しない（「既知の失敗」に書く）

`return` に書いたユニットバリアントと、別のenumの値の実引数と `return` は、拒否されることを直接に定めた文が無いので、検査にしていない。

### チュートリアルの例

`lean/CmVerify/Items/Cm/Conv05/Examples.lean` である。
チュートリアルに載っている例を、書かれたとおりのプログラムで確かめる。
例は、同じ名前のenum（`Status`、`Color`）を別の内容で宣言しているので、例ごとに1つのプログラムにする。

| 検査 | 例 | 足したもの |
|---|---|---|
| `tutorial_auto_increment` | `enums.md` の「値の指定とオートインクリメント」 | `import` |
| `tutorial_auto_increment_rest` | 同じ宣言の、注釈に値がある残りのメンバと、`Color` のメンバ | `import` と `main` |
| `tutorial_nested` | `enums.md` の「ネスト型宣言」 | `import` |
| `tutorial_status_pattern` | `match.md` の「Enum値パターン」の「基本的な使い方」 | `import` |
| `tutorial_status_pattern_rest` | 同じ関数へ、残りのメンバと、メンバの値と同じ整数を渡す | `import` と `main` |
| `tutorial_color_wildcard` | `match.md` の「Enumとワイルドカード」 | `import` と `main` |
| `tutorial_traffic_light` | `match.md` の「網羅性チェック」の「Enum型の網羅」と「ワイルドカードで解決」の関数 | `import` と `main` |
| `tutorial_http_status` | `match.md` の「実践例」の「HTTPステータスコード」 | `import` と `main` |
| `tutorial_game_state` | `match.md` の「実践例」の「ゲームの状態管理」 | `import` と `main` |
| `tutorial_switch_status` | `control-flow.md` の「Enum値とswitch」 | `import` |
| `tutorial_switch_else` | `enums.md` の「switch文での利用」 | `import` |
| `tutorial_match_safe` | `enums.md` の「match式での利用（推奨）」 | `import` |
| `tutorial_definition` | `enums.md` の「Enum型の定義」 | `import` |
| `tutorial_weekend` | `enums.md` の「練習問題」の解答例 | `import` |
| `tutorial_weekend_rest` | 同じ関数へ、全てのメンバを渡す | `import` と `main` |

- 例の注釈に値が書いてあるものは、その値を期待値にする（`North: 0`、`South: 10`、`5`、`10`）
- 注釈に値が無いものは、規則から期待値を決める
  - 選ばれるアームや `case` が、渡したバリアントの名前か、宣言に書いた値から直接決まる例は、そのアームの出力を期待値に書く
  - 次の3つは、`Spec.Enum` の定義（`assign` と `index`）で求める
    - `tutorial_auto_increment_rest` の `Color` のメンバの値
    - `tutorial_http_status` の出力（メンバの値と同じ整数ならそのメンバのアーム、それ以外はガードの条件が真になる最初のアームを選ぶ）
    - `tutorial_weekend_rest` の出力（`Saturday` と `Sunday` の値と同じ値のメンバだけが真になる）

### まとまりの分け方

検査は、27個のまとまりに分け、まとまりごとに1つのプログラムにして実行する。

- 変換だけを行う関数と、バリアントに割り当てられる値は、それぞれ1つのまとまりにする
- `as` で整数へ変換する経路は、経路ごとに1つのまとまりにする（13個）
- `as` を書かない変換の経路、整数からenumへの変換、結果を規定しない変換、`switch` と `match`、疑似乱数で作る値enumは、それぞれ1つのまとまりにする
- 被演算子と添字の検査は、定数だけの式と、実行時の値を使う式の、2つのまとまりにする
- 型エラーになる変換は、ペイロード付きenumの検査と、別の値enumの検査の、2つのまとまりにする
  - 拒否されるはずの検査は、検査ごとに1つのプログラムになる
  - 既知の失敗として登録した3件は、どれも拒否されるはずの検査なので、他の検査と同じプログラムに入らない
- チュートリアルの例は、3つのまとまりにする（例ごとに1つのプログラムになる）
- 検査ごとに1つのプログラムになる検査を、複数のまとまりに分けるのは、同時に動かせるようにするためである

### 件数

`LEVEL=quick` では、1つの最適化レベルで720件である（証明が106件、実行の照合が614件）。

実行の照合の、まとまりごとの件数は、次のとおりである（期待する行は、種が `1` のときの数である）。

| まとまり | 内容 | 件数 | 期待する行 |
|---|---|---|---|
| `functions` | 変換だけを行う関数 | 106 | 580 |
| `values` | バリアントに割り当てられる値（20のenum × 3つの書き方） | 60 | 198 |
| `path-<経路>` の13個 | `as` で整数へ変換する経路 | 16ずつで208 | 104ずつで1352 |
| `implicit` | `as` を書かない変換の経路 | 36 | 234 |
| `operands-const` | 被演算子（バリアントの名前とリテラルだけの式） | 53 | 682 |
| `operands-runtime` | 被演算子と添字（実行時の値を使う式） | 50 | 724 |
| `into` | 整数からenumへの変換 | 32 | 208 |
| `unknown` | どのバリアントの値でもない整数からの変換 | 6 | 34 |
| `select` | `switch` と `match` の対象 | 12 | 94 |
| `random` | 疑似乱数で作る値enum | 28 | 133 |
| `reject-payload` | ペイロード付きenumのユニットバリアントを `int` へ渡す | 5 | 0 |
| `reject-other-enum` | 別の値enumの値を代入する | 3 | 0 |
| `examples-values` | チュートリアルの例（値と、`int` の値の照合） | 5 | 13 |
| `examples-match` | チュートリアルの例（`int` の値の `match`） | 4 | 22 |
| `examples-switch` | チュートリアルの例（enumの値の `switch`、`match`、`==`） | 6 | 12 |

- 期待する行は、1つの最適化レベルで4286行あり、そのうち `unknown` の34行が、値を規定しない結果である
- 検査の数は、種（`SEED`）によらない
  - 期待する行の数は、疑似乱数で作る値enumのバリアントの数で変わる（確かめた6つの種では、4265行から4307行である）
- `LEVEL=full` では、`random` が168件になり、実行の照合は754件になる
- `make verify-native ITEM=CM-CONV-05` は、ビルドの済んだ状態で、1分ほどで終わる

## 規定しない動作

次の結果は、出力の形（`int` の値の表記であること）だけを確かめる。

- どのバリアントの値でもない整数を、enumへ変換した結果（`unknown_<種類>_<enum>` の34行）
  - `int` の値のうち、どのバリアントの値でもないもの
  - `int` に収まらない `long` の値
  - 負の値のバリアントと同じビット列を持つ、`uint` の値

証明では、次の入力について、関数が、未定義の動作にならず、止まらず、何も出力しないことだけを確かめる。

- enumの仮引数の、どのバリアントの値でもないビット列
- 整数の仮引数の、どのバリアントの値とも数として等しくない値
- `add_level` の、和が `int` に収まらない組（整数のあふれは、`lean/CmVerify/Spec/Int.lean` が規定しない）

## 対象にしないもの

- `int` に収まらない値のバリアント（`Top = 0x80000000`、`A = 2147483647, B` の `B` など）
  - 値の範囲を定めた文書が無いので、受理するかどうかと、受理したときの値を決められない
  - 今のnativeは、診断なしで受理し、変数に入れた値が、同じバリアントの名前と等しくならない（`Mask m = Mask::Top;` の後の `m == Mask::Top` が `false` になる）
  - この動作は、検査にも、既知の失敗にも入れていない
  - この動作は、#1040 に起票した
- 同じ値を持つバリアントが2つある宣言
  - 受理するかどうかを定めた文書が無い
  - 今のnativeは、`enum value <値> is already used` の構文エラーにする（値を書いた場合も、省いた値が重なる場合も同じである。期待値にはしていない）
- 値を定数の式で書いた宣言（`First = BASE`、`First = 1 + 2`）
  - 書けるかどうかを定めた文書が無い
  - 今のnativeは、どちらも構文エラーにする（期待値にはしていない）
- 値を文字リテラルで書いた宣言（`A = 'a'`）
  - 文書に無い
  - 今のnativeは受理し、`A` は `97` になる（期待値にはしていない）
- enumの値から、整数でない型への `as`（`bool`、`char`、浮動小数）
  - 10.8節と10.12節は、整数の値と `char`、`bool` の間の変換を定めていて、enumの値を直接変換できるかどうかは書いていない
  - 今のnativeは、`int` の値を変換した結果と同じ値にする（期待値にはしていない）
- `isize` と `usize`（整数の意味論の定義 `lean/CmVerify/Spec/Int.lean` の型の一覧に無い）
- `as` を書かずに、enumの値を `int` と `long` 以外の型の位置に書く形
  - 10.3節は、`int` から狭い型と符号なしの型への変換を、警告つきで受理するとしている
  - 警告と、使う場所ごとの変換は、`CM-CONV-06` が扱う
- `as` を書かずに、`int` 以外の型の値を、enumの位置に書く形（10.16節が定めているのは、`int` との互換だけである。`-2147483648` のリテラルの扱いは、「仕様に明記が無く、定義で決めた点」に書く）
- 符号なしの型の値と、enumの値の比較と演算（符号の違う型どうしの演算は、`CM-OP-07` が扱う）
- ペイロード付きenumの、`as` を書いた整数への変換（#405）
- 修飾しないバリアントの名前（#397）
- 名前の異なるenumどうしの `==`（#212。`CM-OP-14` が扱う）
- enumの値を、変換せずに出力した結果（`println("{d}")`）
  - 出力の形を定めた文書が無い
  - 今のnativeは、`int` としての値を出力する（期待値にはしていない）
- バリアントの名前を `auto` の変数で受けたときの型（10.16節が定めているのは、ペイロード付きenumのユニットバリアントだけである）
- バリアントの名前に、メソッドの呼び出しを直接書く形（`Color::Red.is_warm()`）
  - チュートリアルの例は、変数に入れてから呼ぶ形だけである
  - 今のnativeは、`Unknown method 'is_warm' for type 'int'` のエラーにする（期待値にはしていない）
  - `auto a = Color::Red;` で受けた変数の `a.is_warm()` も、同じエラーになる
  - この動作は、#1042 に起票した
- ジェネリクスの型引数に値enumを渡す形（`CM-GEN` の項目が扱う。値enumに実装したインターフェースを制約に使う形には、#765 がある）
- `return` に書いたペイロード付きenumのユニットバリアントと、別のenumの値の実引数と `return` が拒否されること（直接に定めた文が無い）
- enumの配置（`CM-MEM` の項目）と、`match` の網羅性と評価の順（`CM-FLOW` の項目）

## わざと壊した出力

`lean/mutants/native/CM-CONV-05.json` に、15件を登録した。
IRを壊す変異は証明で、生成したソースを壊す変異は実行の照合で検出する。

| 名前 | 対象 | 壊し方 | 検出する理由 |
|---|---|---|---|
| `enum-widened-with-zero-extension` | IR | `to_long_level` の `sext i32` を `zext i32` にする | enumの値を `long` へ広げるときに、ゼロ拡張になる |
| `unsigned-byte-sign-extended-into-enum` | IR | `from_utiny_edge` の `zext i8` を `sext i8` にする | `utiny` の `255` が、値が `-1` のバリアントになる |
| `variant-constant-is-next-value` | IR | `const_low_int_level` の `i32 -5` を `i32 -4` にする | バリアントの名前を変換した定数が、次のバリアントの値になる |
| `enum-compared-as-unsigned` | IR | `lt_level` の `icmp slt i32` を `icmp ult i32` にする | enumの値どうしの `<` が、符号なしの比較になる |
| `omitted-value-uses-position` | ソース | `value_name_direction` の `South = 10, West` を `South = 10, West = 3` にする | 値を省いたバリアントに、宣言の順の番号が割り当てられる |
| `nested-declaration-consumes-value` | ソース | `value_name_mixed` の `}, One,` を `}, One = 2,` にする | 入れ子の型の宣言が、外側のenumの値を1つ消費する |
| `global-initializer-not-sign-extended` | ソース | `imp_globalinit_long_level` の `long iv_long_level_0 = Level::Low;` を `long iv_long_level_0 = 4294967291;` にする | `long` のグローバル変数の初期化子の、負の値のバリアントが、符号拡張されない |
| `int-converts-to-previous-variant` | ソース | `into_implit_level` の `Level a1 = (-4);` を `Level a1 = (-5);` にする | 整数からenumへの変換で、前のバリアントになる |
| `pattern-uses-position-not-value` | ソース | `match_int_level` の宣言を `enum Level { Low, Mid, High }` にする | `int` の値を照合するパターンが、宣言の順の番号で照合される |
| `index-uses-position-not-value` | ソース | `index_name_direction` の `table[Direction::South]` を `table[2]` にする | 配列の添字に書いたバリアントが、宣言の順の番号として読まれる |
| `narrowing-saturates` | ソース | `name_utiny_edge` の `Edge::ByteNext as utiny` を `Edge::Byte as utiny` にする | 狭い型への変換が、切り詰めでなく、型の最大値で止まる |
| `long-comparison-truncates` | ソース | `operand_long_eq_level` の `w == Level::Low` を `(w as int) == Level::Low` にする | `long` の値との `==` が、下位32ビットだけで比べられる |
| `enum-right-shift-is-logical` | ソース | `operand_var_shr_level` の `xs[i] >> ns[j]` を `((xs[i] as uint) >> ns[j]) as int` にする | enumの値の `>>` が、論理シフトになる |
| `tutorial-variant-value-shifted` | ソース | `tutorial_http_status` の `NotFound = 404,` を `NotFound = 403,` にする | 値を書いたバリアントの値が1つずれる |
| `payload-unit-variant-accepted-as-int` | ソース | `reject_payload_decl` の `int k = Opt::None;` を `int k = 0;` にする | ペイロード付きenumのユニットバリアントを `int` へ渡しても、型エラーにならない |

## 既知の失敗

`lean/known-failures/native/CM-CONV-05.json` に、3件を登録した。

| 組み合わせ | 最適化 | issue | 内容 |
|---|---|---|---|
| `reject_other_enum_decl` | `-O0`、`-O3` | #549 | 別の値enumの変数で、変数を初期化する（チュートリアルの例） |
| `reject_other_enum_name` | `-O0`、`-O3` | #549 | 別の値enumのバリアントの名前で、変数を初期化する |
| `reject_other_enum_store` | `-O0`、`-O3` | #549 | 別の値enumの変数を、変数へ代入する |

### #549 の3件

値enumの値を、名前の異なる値enumの変数へ渡しても、コンパイルエラーにならない。

**観測**:
- `enum A { X }` と `enum B { X }` で、`A val_a = A::X; B val_b = val_a;` が、診断なしでコンパイルできる
- `B val_b = A::X;` と、代入の `val_b = val_a;` も、診断なしでコンパイルできる
- 実行すると、`val_b as int` は `0` になる
- どちらの最適化レベルでも同じである
- ペイロード付きenumのユニットバリアントを `int` へ渡す検査（`reject_payload_<種類>` の5件）は、どちらの最適化レベルでも拒否される

**期待**:
- チュートリアルの「異なるEnum型間の代入」のとおり、コンパイルエラーになるのが正しい（#549 の「期待」と同じ）

#549 と合うと判断した理由は、次のとおりである。

- issueの本文が、同じ観測（値enumの値を別の値enumの変数へ代入する `Level a = color;` と、バリアントを直接書いた `Level b = Color::Green;` が、警告もエラーも無く通る）を挙げている
- issueの本文が、同じ根拠（`docs/tutorials/ja/types/enums.md` の「名前が異なる Enum は別の型として扱われるため、直接代入することはできません」と、例の注釈）から、コンパイルエラーが正しいとしている
- issueの本文の影響範囲が「全バックエンド（型検査はフロントエンド共通）」で、型検査の段階の話なので、nativeの最適化レベルによらない
- issueの本文の原因の説明（ペイロード付きenumは整数と互換でないので、同じ経路を通らずに拒否される）が、ペイロード付きenumの検査（`reject_payload_<種類>`）が拒否される観測と合う

次の点は、issueの本文に無い。

- 代入の文（`val_b = val_a;`）の例（本文の例は、変数の初期化、実引数、`return` である。題名には、代入が挙がっている）
- nativeでの再現（本文の実行コマンドは、`cm run`、`--target=js`、`cm check --strict` である）

#549 は、一覧では、この項目の「検出するはずの不具合」に挙がっていない（この項目の欄は空である）。
#549 が直ったら、この登録を消す。

### 登録していないissue

- #360（どのバリアントの値でもない整数からenumへの `as` が検査されない）
  - この項目は、その変換の結果を規定しないものとして扱うので、登録していない
  - 検査を入れると決まれば、「仕様に明記が無く、定義で決めた点」に書いたとおり、定義と検査を変える
- #1040（値enumのバリアントに `int` に収まらない値を書くと、診断なしで受理され、変数に入れた値が、同じバリアントの名前と等しくならない）
  - この項目の作業の中で見つけ、新しく起票した
  - バリアントの値の範囲を定めた文書が無いので、この項目は、`int` に収まる値のバリアントだけを検査している（「対象にしないもの」に書いた）
  - 範囲が決まれば、範囲の外の値の検査（コンパイルエラーの検査か、切り詰めた値の検査）を足す
- #1041（ペイロード付きenumのバリアントの式をレシーバに直接書いたメソッド呼び出しが、型検査を通った後に、リンクエラーになる）
  - この項目の作業の中で見つけ、新しく起票した
  - ペイロード付きenumのメソッド呼び出しは、この項目の対象ではない
- #1042（値enumのバリアントの名前の式が `int` 型になり、バリアントの名前や、`auto` で受けた変数からメソッドを呼ぶと、型エラーになる）
  - この項目の作業の中で見つけ、新しく起票した
  - バリアントの名前の式の型を定めた文書が無いので、この項目は、メソッドの中の `self` を整数へ変換する経路（`method_<型>_<enum>`）を、型を書いた変数をレシーバにした呼び出しで検査している（「対象にしないもの」に書いた）

## 検査の作り方で避けた不具合

- 入れ子のenumの型を要素やポインタの指す先にした、ローカル変数の宣言
  - `Category::Sub[2] subs = [...];` は `Expected ';'` の構文エラー、`Category::Sub[] subs = [...];` は `Expected expression` の構文エラーになる
  - `Category::Sub* p = &s;` は、`Undefined variable 'p'` と `Arithmetic operators require numeric operands` のエラーになる
  - 仮引数の型と、構造体のフィールドの型に書いた `Category::Sub[2]` は、受理される
  - #871（名前空間で修飾した型へのポインタと配列のローカル変数宣言が、式として解釈される）と同じ診断になる
    - 文の先頭が宣言かどうかを決める構文解析の、識別子の後に `::` が続く場合の分岐を、入れ子の型の名前も通る
    - #871 の本文の例は、名前空間で修飾した型だけである
  - バリアントに割り当てられる値の検査（`value_var_<enum>`）は、入れ子のenumの値を、1つずつローカル変数に入れて避けている
- グローバル変数の値を別の変数へコピーしてから、元の変数へ代入する形（#1011）
  - 型がenumのグローバル変数を変換する経路（`globalenum_<型>_<enum>`）は、初期化子で入れた値を読むだけにして、この形を使っていない
- 幅の違う整数の、グローバル変数への代入（#682）
  - グローバル変数を使う検査は、初期化子で値を入れるだけにして、代入していない

## 結果

macOS（arm64）での結果は、次のとおりである。

- `-O0`
  - 証明は、106件の全てが通った
  - 実行の照合は、614件のうち611件が一致し、3件が既知の失敗（#549）だった
- `-O3`
  - 証明は、106件の全てが通った
  - 実行の照合は、614件のうち611件が一致し、3件が既知の失敗（#549）だった
- 既知の失敗のほかに、新しい失敗は無く、検証は成功した
- 結果を規定しない34行は、どちらの最適化レベルでも、`int` の値だった
  - 今のnativeは、変換する前の整数の下位32ビットを、`int` として読んだ値を出力する（期待値にはしていない）
- わざと壊した出力は、15件の全てを、両方の最適化レベルで検出した
- 既知の失敗の登録を空にして実行すると、失敗するのは、登録した3件と同じ組み合わせだった（どちらの最適化レベルでも同じ）
- 証明は全て通るので、反例の値で関数を呼ぶ検査は、検証の中では動かない
  - 定理に書く値をわざと変えた4つの関数で、この検査を動かした（`-O0` で確かめた）
  - 引数のある3つ（`to_long_level`、`from_utiny_edge`、`lt_level`）では、反例が出て、反例の値での実行が意味論の値と一致すると判定された
  - 引数の無い1つ（`const_low_int_level`）では、主張が偽になったと報告された
- `LEVEL=full`（実行の照合が754件）でも、同じ結果だった
- 種を `0`、`2`、`3`、`7`、`20261223` に変えた `LEVEL=full` の実行の照合でも、同じ結果だった
- 同じ `src/` からx86-64向けにビルドした `cm` を、macOSのRosettaで動かした検証でも、件数と結果は同じだった
  - この `cm` が作る実行ファイルは、x86-64向けである
  - 検査のプログラムの出力は、結果を規定しない行を含めて、arm64の `cm` で作ったものと同じだった
- 確かめた範囲は、macOSだけである（Linuxでは動かしていない）
