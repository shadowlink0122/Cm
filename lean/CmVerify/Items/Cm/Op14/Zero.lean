import CmVerify.Items.Cm.Op14.Kinds

/-!
# CM-OP-14 の、ゼロ値の構造体の `==` と `!=` の検査

初期化子なしで宣言した構造体（ゼロ値）を、`Eq` を導出した `==` と `!=` で比べる。

- `CANONICAL_SPEC.md` の10.6節は、初期化子なしで宣言したローカル変数が、型ごとのゼロ値になると定めている
  - 整数は `0`、浮動小数は `0.0`、`bool` は `false`、`string` は空文字列 `""`、スライスは空のスライスで、構造体と固定長の配列は、フィールドと要素が再帰的にゼロ値になる
- `with-keyword.md` の「Eq - 等価比較」の例も、初期化子なしで宣言した構造体を比べている
- 比べる相手は、次の3通りである
  - もう1つのゼロ値（`pair`）
  - 同じ内容を、構造体リテラルで明示した値（`explicit`）
  - 1つのフィールドだけがゼロ値と違う値（`other`）
- 1つの検査では、仮引数で受け取って比べた結果と、ローカル変数どうしを比べた結果を、1行に並べて出力する
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- ゼロ値を比べる構造体 -/
structure ZeroSubject where
  /-- 型の名前 -/
  name : String
  /-- 型の宣言 -/
  decl : String
  /-- 構造体リテラルの前に要る文 -/
  setup : List String := []
  /-- ゼロ値と同じ内容を明示した構造体リテラル -/
  explicit : String
  /-- 1つのフィールドだけがゼロ値と違う構造体リテラル -/
  other : String
  /-- ゼロ値（意味論の値） -/
  zero : Equal.Value
  /-- 1つのフィールドだけが違う値（意味論の値） -/
  otherValue : Equal.Value
  deriving Inhabited

/-- 整数、`bool`、浮動小数のフィールド -/
def zeroNumbers : ZeroSubject :=
  { name := "ZNum"
    decl := "struct ZNum with Eq { tiny a; long b; bool c; double d; }"
    explicit := "ZNum{a: 0, b: 0, c: false, d: 0.0}"
    other := "ZNum{a: 0, b: 1, c: false, d: 0.0}"
    zero := .record .derived [.int 8 0, .int 64 0, .bool false, .float Equal.binary64 0]
    otherValue := .record .derived [.int 8 0, .int 64 1, .bool false, .float Equal.binary64 0] }

/-- `string` のフィールド -/
def zeroText : ZeroSubject :=
  { name := "ZText"
    decl := "struct ZText with Eq { int id; string name; }"
    explicit := "ZText{id: 0, name: \"\"}"
    other := "ZText{id: 0, name: \"a\"}"
    zero := .record .derived [.int 32 0, .text ""]
    otherValue := .record .derived [.int 32 0, .text "a"] }

/-- `string` の固定長の配列のフィールド -/
def zeroTextArray : ZeroSubject :=
  { name := "ZArr"
    decl := "struct ZArr with Eq { string[2] names; int n; }"
    explicit := "ZArr{names: [\"\", \"\"], n: 0}"
    other := "ZArr{names: [\"\", \"a\"], n: 0}"
    zero := .record .derived [.seq [.text "", .text ""], .int 32 0]
    otherValue := .record .derived [.seq [.text "", .text "a"], .int 32 0] }

/-- スライスのフィールド -/
def zeroSlice : ZeroSubject :=
  { name := "ZSlice"
    decl := "struct ZSlice with Eq { int[] items; int n; }"
    setup := ["int[] none = [];", "int[] one = [0];"]
    explicit := "ZSlice{items: none, n: 0}"
    other := "ZSlice{items: one, n: 0}"
    zero := .record .derived [.seq [], .int 32 0]
    otherValue := .record .derived [.seq [.int 32 0], .int 32 0] }

/-- ゼロ値を比べる構造体の全て -/
def zeroSubjects : List ZeroSubject := [zeroNumbers, zeroText, zeroTextArray, zeroSlice]

/-- ゼロ値と比べる相手 -/
inductive Against where
  /-- もう1つのゼロ値 -/
  | pair
  /-- 同じ内容を明示した値 -/
  | explicit
  /-- 1つのフィールドだけが違う値 -/
  | other
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Against

/-- 名前（検査の名前に使う） -/
def name : Against → String
  | .pair => "pair"
  | .explicit => "explicit"
  | .other => "other"

/-- 全ての相手 -/
def all : List Against := [.pair, .explicit, .other]

end Against

/-- ゼロ値の構造体を、相手 `w` と比べる検査 -/
def zeroCase (s : ZeroSubject) (w : Against) (rel : Rel) : ExecCase :=
  let fn := s!"{rel.name}_{s.name}"
  let rhs : List String := match w with
    | .pair => [s!"{s.name} w;"]
    | .explicit => s.setup ++ [s!"{s.name} w = {s.explicit};"]
    | .other => s.setup ++ [s!"{s.name} w = {s.other};"]
  let wv := if w == .other then s.otherValue else s.zero
  { name := s!"zero_{w.name}_{rel.name}_{s.name}"
    decls := [s.decl, s!"bool {fn}({s.name} x, {s.name} y) \{ return x {rel.symbol} y; }"]
    body := [s!"{s.name} z;"] ++ rhs ++ ["println(\"{" ++ s!"{fn}(z, w)" ++ "} {" ++ s!"z {rel.symbol} w" ++ "}\");"]
    expect := [resultLine (rel.eval s.zero wv) 2 s!"{s.name} のゼロ値と、{w.name} の値の {rel.symbol}"] }

/-- ゼロ値の構造体の検査の全て -/
def zeroCases : List ExecCase :=
  zeroSubjects.flatMap fun s => Against.all.flatMap fun w => Rel.all.map (zeroCase s w)

-- 生成するプログラムの形
#guard (zeroCase zeroText .explicit .eq).decls ==
  ["struct ZText with Eq { int id; string name; }", "bool eq_ZText(ZText x, ZText y) { return x == y; }"]
#guard (zeroCase zeroText .explicit .eq).body ==
  ["ZText z;", "ZText w = ZText{id: 0, name: \"\"};", "println(\"{eq_ZText(z, w)} {z == w}\");"]
#guard (zeroCase zeroSlice .other .ne).body ==
  ["ZSlice z;", "int[] none = [];", "int[] one = [0];", "ZSlice w = ZSlice{items: one, n: 0};", "println(\"{ne_ZSlice(z, w)} {z != w}\");"]
#guard (zeroCase zeroNumbers .pair .eq).body == ["ZNum z;", "ZNum w;", "println(\"{eq_ZNum(z, w)} {z == w}\");"]
-- ゼロ値は、同じ内容を明示した値と等しく、1つのフィールドだけが違う値とは等しくない
#guard zeroSubjects.all fun s =>
  (Equal.eq s.zero s.zero).val && !(Equal.eq s.zero s.zero).unspec &&
  !(Equal.eq s.zero s.otherValue).val && !(Equal.eq s.zero s.otherValue).unspec
-- 期待する行
#guard ((zeroCase zeroText .explicit .eq).expect.map (·.text)) == ["true true"]
#guard ((zeroCase zeroText .explicit .ne).expect.map (·.text)) == ["false false"]
#guard ((zeroCase zeroTextArray .other .eq).expect.map (·.text)) == ["false false"]
#guard ((zeroCase zeroTextArray .other .ne).expect.map (·.text)) == ["true true"]
#guard zeroCases.length == 24

end CmVerify.Items.Cm.Op14
