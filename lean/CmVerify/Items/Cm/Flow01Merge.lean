import CmVerify.Gen.Batches
import CmVerify.Item
import CmVerify.Spec.Float

/-!
# CM-FLOW-01 への追加: 分岐が合流した後の値

定数をブロックの外へ伝える最適化は、分岐の2つの道で入れた値が同じ定数なら、合流した後も定数として扱う。
2つの定数が同じかどうかの判断を誤ると、通らなかった道の値になる。
検証項目の説明は `docs/design/v0.18.0/lean-items/optimizer-rules.md` にある。

`merge_<値の組>_<形>`: 2つの道で値を入れ分け、両方の道について、合流した後の値を出力する。
小数は、ビット列で比べる（`0.0` と `-0.0` は、`==` では等しいが、別の値である）。
-/

namespace CmVerify.Items.Cm.Flow01Merge

open CmVerify.Spec

/-- 入れ分ける値の組（型、2つの式、それぞれの出力、値を出力する式を作る関数） -/
structure Values where
  tag : String
  ty : String
  a : String
  b : String
  outA : String
  outB : String
  show_ : String → String := id
  decls : List String := []

def bitsDecl (ty word : String) : String := s!"{word} merge_bits_{ty}({ty} d) \{ {word}* p = (&d) as {word}*; return *p; }"

/-- 小数の組（値は、整数 `num` を `10` で割ったもの） -/
def floating (tag ty word : String) (f : Float.Format) (a b : String × Int) : Values :=
  let bits (v : String × Int) : String := toString (Spec.Float.ofRat f v.2 10 (v.1.startsWith "-"))
  { tag, ty, a := a.1, b := b.1, outA := bits a, outB := bits b, show_ := fun e => s!"merge_bits_{ty}({e})", decls := [bitsDecl ty word] }

def double (tag : String) (a b : String × Int) : Values := floating tag "double" "ulong" Float.binary64 a b
def float (tag : String) (a b : String × Int) : Values := floating tag "float" "uint" Float.binary32 a b

/-- 全ての形で確かめる組 -/
def main : List Values := [
  double "double_zero" ("0.0", 0) ("-0.0", 0),
  double "double_zero_back" ("-0.0", 0) ("0.0", 0),
  double "double_sign" ("1.5", 15) ("-1.5", -15),
  float "float_zero" ("0.0", 0) ("-0.0", 0),
  float "float_zero_back" ("-0.0", 0) ("0.0", 0),
  { tag := "int", ty := "int", a := "0", b := "-1", outA := "0", outB := "-1" },
  { tag := "long", ty := "long", a := "1", b := "4294967297", outA := "1", outB := "4294967297" },
  { tag := "text", ty := "string", a := "\"left\"", b := "\"right\"", outA := "left", outB := "right" } ]

/-- 一部の形で確かめる組（同じ値の組と、ほかの型） -/
def extra : List Values := [
  double "double_same" ("1.5", 15) ("1.5", 15),
  double "double_near" ("0.1", 1) ("0.2", 2),
  { tag := "int_same", ty := "int", a := "7", b := "7", outA := "7", outB := "7" },
  { tag := "tiny", ty := "tiny", a := "1", b := "-1", outA := "1", outB := "-1" },
  { tag := "uint", ty := "uint", a := "1", b := "4294967295", outA := "1", outB := "4294967295" },
  { tag := "bool", ty := "bool", a := "false", b := "true", outA := "0", outB := "1", show_ := fun e => s!"{e} as int" },
  { tag := "char", ty := "char", a := "'a'", b := "'b'", outA := "97", outB := "98", show_ := fun e => s!"{e} as int" },
  { tag := "text_same", ty := "string", a := "\"same\"", b := "\"same\"", outA := "same", outB := "same" } ]

/-- 形（関数の前に置く宣言、関数の本体。`n` が `0` なら1つ目、`1` なら2つ目の値を返す） -/
def forms (v : Values) (s : String) : List (String × List String × List String) :=
  let z := s!"{v.ty} z = {v.a};"
  [ ("if", [], [z, s!"if (n == 1) \{ z = {v.b}; }", "return z;"]),
    ("if_else", [], [s!"{v.ty} z;", s!"if (n == 1) \{ z = {v.b}; } else \{ z = {v.a}; }", "return z;"]),
    ("else_if", [], [s!"{v.ty} z;", s!"if (n == 5) \{ z = {v.a}; } else if (n == 1) \{ z = {v.b}; } else \{ z = {v.a}; }", "return z;"]),
    ("nested", [], [z, s!"if (n > 0) \{ if (n == 1) \{ z = {v.b}; } }", "return z;"]),
    ("and", [], [z, s!"if (n > 0 && n < 2) \{ z = {v.b}; }", "return z;"]),
    ("ternary", [], [s!"{v.ty} z = n == 1 ? {v.b} : {v.a};", "return z;"]),
    ("ternary_result", [], [s!"return n == 1 ? {v.b} : {v.a};"]),
    ("switch", [], [z, s!"switch (n) \{ case (1) \{ z = {v.b}; } else \{ } }", "return z;"]),
    ("match_value", [], [s!"{v.ty} z = match (n) \{ 1 => {v.b}, _ => {v.a} };", "return z;"]),
    ("match_statement", [], [z, s!"match (n) \{ 1 => \{ z = {v.b}; } _ => \{ } }", "return z;"]),
    ("for", [], [z, s!"for (int i = 0; i < n; i++) \{ z = {v.b}; }", "return z;"]),
    ("while", [], [z, "int i = 0;", s!"while (i < n) \{ z = {v.b}; i++; }", "return z;"]),
    ("break", [], [z, "int i = 0;", s!"while (true) \{ if (i == n) \{ break; } z = {v.b}; i++; }", "return z;"]),
    ("copied", [], [s!"{v.ty} a = {v.a};", s!"{v.ty} b = {v.b};", "if (n == 1) { a = b; }", "return a;"]),
    ("returns", [], [s!"if (n == 1) \{ return {v.b}; }", s!"return {v.a};"]),
    ("constant", [s!"const {v.ty} SECOND_{s} = {v.b};"], [z, s!"if (n == 1) \{ z = SECOND_{s}; }", "return z;"]),
    ("element", [], [s!"{v.ty}[2] zs = [{v.a}, {v.a}];", s!"if (n == 1) \{ zs[0] = {v.b}; }", "return zs[0];"]),
    ("field", [s!"struct Spot_{s}x \{ {v.ty} z; int k; }"], [s!"Spot_{s}x spot = Spot_{s}x\{z: {v.a}, k: 1};", s!"if (n == 1) \{ spot.z = {v.b}; }", "return spot.z;"]) ]

def mergeCase (v : Values) (tag : String) : Option ExecCase :=
  let s := s!"merge_{v.tag}_{tag}"
  (forms v s).find? (·.1 == tag) |>.map fun (_, decls, body) =>
    { name := s
      decls := v.decls ++ decls ++ ["\n".intercalate ([s!"{v.ty} pick_{s}(int n) \{"] ++ body.map ("    " ++ ·) ++ ["}"])]
      body := [s!"{v.ty} first = pick_{s}(0);", s!"{v.ty} second = pick_{s}(1);", "println(\"{" ++ v.show_ "first" ++ "} {" ++ v.show_ "second" ++ "}\");"]
      expect := [Line.exact s!"{v.outA} {v.outB}" "2つの道の値"] }

def tags : List String := (forms (double "" ("0.0", 0) ("0.0", 0)) "").map (·.1)

def mergeCases : List ExecCase :=
  (main.flatMap fun v => tags.filterMap (mergeCase v)) ++ (extra.flatMap fun v => ["if", "if_else", "ternary", "for"].filterMap (mergeCase v))

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  Gen.batched "merge" 90 mergeCases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-FLOW-01", minCases := 176, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Flow01Merge
