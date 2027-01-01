import CmVerify.Spec.Int

/-!
# 値enumと整数の変換の意味論

ペイロードの無いバリアントだけを持つenum（値enum）について、バリアントに割り当てられる値と、整数との変換を書く。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/types/enums.md` の「値の指定とオートインクリメント」
  - 「メンバには整数値を割り当てることができます。省略した場合は 0 から始まり、前の値に +1 された値が自動的に割り当てられます。」
  - `enum Color { Red = 1, Green = 2, Blue = 4 }`
  - `enum Direction { North, East, South = 10, West }` の注釈は、`North` が `0`、`East` が `1`、`West` が `11 (10 + 1)` である
  - `println("North: {Direction::North as int}");` の注釈は `0`、`println("South: {Direction::South as int}");` の注釈は `10` である
- `docs/tutorials/ja/types/enums.md` の「ネスト型宣言（enum内enum・enum内struct）」
  - 「ネスト型宣言はvariantではないため、外側enumの値割り当てには影響しません。」
  - `enum Category { enum Sub { MEM = 10, REG, }, A = 5, B, }` で、`Category::A as int` の注釈は `5`、`Category::Sub::MEM as int` の注釈は `10` である
- `docs/design/CANONICAL_SPEC.md` の6.2節: 同じ宣言の注釈は「ネスト宣言は値スロットを消費しない（A=5, B=6）」である
- `docs/design/CANONICAL_SPEC.md` の10.16節: 「ペイロードの無いバリアントだけを持つenum（値enum）は、従来どおり`int`と互換である。」
- `docs/tutorials/ja/types/enums.md` の「ユニットバリアントを値として書く」: 「データを持つバリアントが1つも無いEnum（`enum Status { Ok, Error }` など）のメンバは、従来どおり `int` としても扱えます。」
- `docs/tutorials/ja/types/enums.md` の「Enumのメソッド（inherent impl）」: 「値enumの `self` は値渡し（int表現）」
- `docs/design/CANONICAL_SPEC.md` の10.17節: ペイロード無しのenumの `__sizeof__` は「`4`（`int`と同じ）」である
- `docs/design/CANONICAL_SPEC.md` の10.3節
  - `int→long` の拡大は「暗黙可・無診断」である
  - 「整数同士の幅違いは従来どおりコード生成の幅合わせ（2の補数ラップ）による。」
- `docs/tutorials/ja/advanced/match.md` の「Enum値パターン」: `int status = Status::Ok;` と書き、`int` の値を `Status::Ok` などのパターンで照合する
- `docs/design/missing-features.md` の「4. エラー処理・安全性」: 「範囲外int→enumのas-castが無検査」（どのバリアントの値でもない整数からの `as` の結果は、設計の判断が済んでいない）

規則は次のとおりである。

1. 値を書いたバリアントの値は、書いた値である
2. 値を省いたバリアントの値は、最初のバリアントなら `0`、それ以外は前のバリアントの値に `1` を足した値である
3. 入れ子の型の宣言は、外側のenumの値の割り当てに影響しない（入れ子のenumの値は、そのenumの中だけで、規則の1と2で決まる）
4. 値enumの値は、バリアントの値を `int` として持つ（`E::V as int` は、バリアント `V` の値である）
5. 値enumの値から整数の型 `T` への変換は、`int` の値を `T` へ変換した結果である（`Spec.Int.cast` と同じ。`int` へは値がそのまま、広い型へは符号拡張、狭い型へは切り詰め）
6. 整数から値enumへの変換は、数として同じ値を持つバリアントになる

仕様に明記が無く、次のように決めた（人が確認する点）。

- バリアントの値は、`int` に収まる整数だけを扱う（`fits`）
  - チュートリアルは「整数値」とだけ書いていて、範囲を定めていない
  - 10.16節の「`int`と互換」と、10.17節の大きさ（`int` と同じ `4`）から、`int` に収まる値だけを対象にした
  - 負の値を書いた宣言の例は、文書に無い（「整数値」に負の値を含めた）
- 同じ値を持つバリアントが2つある宣言と、定数の式で値を書いた宣言は扱わない（受理するかどうかを定めた文書が無い）
- 規則の5のうち、`int` 以外の型への変換は、文書に例が無い
  - 例があるのは `as int` だけである
  - 10.16節の「`int`と互換」から、`int` の値を変換するのと同じとした
- 規則の6は、文書に直接の文が無い
  - 10.16節の「`int`と互換」を、両方の向き（enumから `int` へ、`int` からenumへ）と読んだ
  - どのバリアントの値とも数として等しくない整数からの変換は、結果を規定しない（`unspec`）
  - 符号なしの型や広い型の値は、ビット列を `int` として読んだ値ではなく、その型の数としての値で比べる（`uint` の `4294967291` は、値が `-5` のバリアントと等しくない）
- どのバリアントの値でもないビット列を持つenumの値から整数への変換も、結果を規定しない（そのような値は、規定しない変換でしか作れない）
-/

namespace CmVerify.Spec.Enum

/-- 値enumの値を持つ幅（`int` と同じ、10.17節） -/
def width : Nat := 32

/--
宣言に書いた値の並び（省いたものは `none`）から、バリアントに割り当てられる値を求める。
省いた値は、最初なら `0`、それ以外は前の値に `1` を足した値になる（チュートリアルの「値の指定とオートインクリメント」）。
-/
def assign (written : List (Option Int)) : List Int :=
  go written 0
where
  /-- `next` は、次のバリアントが値を省いたときに割り当てる値である -/
  go : List (Option Int) → Int → List Int
    | [], _ => []
    | none :: rest, next => next :: go rest (next + 1)
    | some v :: rest, _ => v :: go rest (v + 1)

/-- 値が `int` に収まるか -/
def fits (v : Int) : Bool := IntTy.int.minVal ≤ v && v ≤ IntTy.int.maxVal

/-- バリアントの値の、`int` としてのビット列 -/
def bits (vals : List Int) : List (BitVec 32) := vals.map (BitVec.ofInt 32)

/--
整数の値 `a`（符号付きかどうかは `s`）が、`int` の値 `v` と、数として等しいか。
両方を、どちらの値も表せる幅へ拡張してから比べる。
-/
@[cm_spec] def same (s : Bool) (a : BitVec ws) (v : BitVec 32) : Bool :=
  (if s then a.signExtend (ws + 33) else a.zeroExtend (ws + 33)) == v.signExtend (ws + 33)

/-- 整数の値 `a` が、どれかのバリアントの値（`vals`）と、数として等しいか -/
@[cm_spec] def known (s : Bool) : List (BitVec 32) → BitVec ws → Bool
  | [], _ => false
  | v :: rest, a => same s a v || known s rest a

/--
値enumの値 `x` から、幅 `wd` の整数の型への変換（`x as T` と、`as` を書かない変換）。
`int` の値を変換した結果になる。
`x` がどのバリアントの値でもないときは、結果を規定しない。
-/
@[cm_spec] def toInt (vals : List (BitVec 32)) (wd : Nat) (x : BitVec 32) : Res (BitVec wd) :=
  { panic := false, unspec := !known true vals x, val := Spec.Int.cast true wd x }

/--
整数の値 `a`（符号付きかどうかは `s`）から、値enumへの変換（`a as E` と、`as` を書かない変換）。
数として同じ値を持つバリアントになり、その値を `int` として持つ。
どのバリアントの値とも等しくないときは、結果を規定しない。
-/
@[cm_spec] def ofInt (vals : List (BitVec 32)) (s : Bool) (a : BitVec ws) : Res (BitVec 32) :=
  { panic := false, unspec := !known s vals a, val := Spec.Int.cast s 32 a }

/-- 値が `n` のバリアントの番号（宣言の順に `0` から。無ければ `none`） -/
def index (vals : List Int) (n : Int) : Option Nat := vals.findIdx? (· == n)

end CmVerify.Spec.Enum
