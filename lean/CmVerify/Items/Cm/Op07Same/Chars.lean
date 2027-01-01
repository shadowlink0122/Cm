import CmVerify.Gen.Basic
import CmVerify.Item

/-!
# CM-OP-07: 値の違う2つの文字の定数との比較

同じ `char` の変数を、文字の番号から作った2つの定数と、続けて比べる。
変数の値は、2つの比較の結果が必ず違うものを選ぶ。

| 名前の始まり | 変えるもの |
|---|---|
| `same_char_<比較>_<定数の書き方>` | 6つの比較と、定数の書き方（`_left` は、定数を左に書く） |
| `same_char_in_` | 比較を書く場所 |
| `same_char_union_` | 比べずに、ユニオンへ変換する |
-/

namespace CmVerify.Items.Cm.Op07Same

/-- 比較（名前、記号、番号どうしの比較） -/
def charCompares : List (String × String × (Nat → Nat → Bool)) := [
  ("eq", "==", fun a b => a == b), ("ne", "!=", fun a b => a != b), ("lt", "<", fun a b => decide (a < b)),
  ("le", "<=", fun a b => decide (a ≤ b)), ("gt", ">", fun a b => decide (a > b)), ("ge", ">=", fun a b => decide (a ≥ b)) ]

/-- 2つの文字（`a` と `b`） -/
def charA : Nat := 97
def charB : Nat := 98

/-- 定数の書き方（前に置く宣言、文、2つの式） -/
def charConstants (s : String) : List (String × List String × List String × String × String) := [
  ("cast", [], [], s!"({charA} as char)", s!"({charB} as char)"),
  ("variable", [], [s!"char p = {charA} as char;", s!"char q = {charB} as char;"], "p", "q"),
  ("local_const", [], [s!"const char p = {charA} as char;", s!"const char q = {charB} as char;"], "p", "q"),
  ("number", [], [s!"const utiny p = {charA};", s!"const utiny q = {charB};"], "(p as char)", "(q as char)"),
  ("int_number", [], [s!"const int p = {charA};", s!"const int q = {charB};"], "(p as char)", "(q as char)"),
  ("computed", [], [s!"int p = {charA};"], "(p as char)", "((p + 1) as char)"),
  ("letter", [], [], "'a'", "'b'"),
  ("letter_first", [], [], "'a'", s!"({charB} as char)"),
  ("letter_second", [], [], s!"({charA} as char)", "'b'"),
  ("global_const", [s!"const char FIRST_{s} = {charA} as char;", s!"const char SECOND_{s} = {charB} as char;"], [], s!"FIRST_{s}", s!"SECOND_{s}"),
  ("global_number", [s!"const utiny FIRST_{s} = {charA};", s!"const utiny SECOND_{s} = {charB};"], [], s!"(FIRST_{s} as char)", s!"(SECOND_{s} as char)") ]

/-- 番号の文字を返す関数（値が定数にならないようにする） -/
def charDecl : String := "char same_letter(int n) { return n as char; }"

def bit (b : Bool) : String := if b then "1" else "0"

def charCases : List ExecCase :=
  charCompares.flatMap fun (o, sym, go) => [false, true].flatMap fun left => ((charConstants "").map (·.1)).filterMap fun tag =>
    let name := s!"same_char_{o}_{tag}{if left then "_left" else ""}"
    let side (x c : Nat) : Bool := if left then go c x else go x c
    ((charConstants name).find? (·.1 == tag)).bind fun (_, decls, pre, p, q) =>
      ([charA, charB].find? fun x => side x charA != side x charB).map fun x =>
        let e (k : String) : String := if left then s!"{k} {sym} c" else s!"c {sym} {k}"
        { name, decls := charDecl :: decls
          body := [s!"char c = same_letter({x});"] ++ pre ++ [s!"bool a = {e p};", s!"bool b = {e q};", "println(\"{a as int} {b as int}\");"]
          expect := [Line.exact s!"{bit (side x charA)} {bit (side x charB)}" "2つの比較の結果"] }

/-- 比較を書く場所（宣言、本体、出力）。`c` の値は、どれも `b` である -/
def charPlaces (s : String) : List (String × List String × List String × List String) := [
  ("text", [], ["println(\"{(c == (97 as char)) as int} {(c == (98 as char)) as int}\");"], ["0 1"]),
  ("arguments", [s!"void two_{s}(bool a, bool b) \{ println(\"\{a as int} \{b as int}\"); }"], [s!"two_{s}(c == (97 as char), c == (98 as char));"], ["0 1"]),
  ("array", [], ["bool[2] xs = [c == (97 as char), c == (98 as char)];", "println(\"{xs[0] as int} {xs[1] as int}\");"], ["0 1"]),
  ("conditions", [], ["int k = 0;", "if (c == (97 as char)) { k = k + 1; }", "if (c == (98 as char)) { k = k + 2; }", "println(\"{k}\");"], ["2"]),
  ("else_branch", [], ["string w = \"none\";", "if (c == (97 as char)) { w = \"first\"; } else if (c == (98 as char)) { w = \"second\"; }", "println(w);"], ["second"]),
  ("either", [], ["bool any = c == (97 as char) || c == (98 as char);", "bool both = c != (97 as char) && c != (98 as char);", "println(\"{any as int} {both as int}\");"], ["1 0"]),
  ("ternary", [], ["int k = c == (97 as char) ? 1 : c == (98 as char) ? 2 : 3;", "println(\"{k}\");"], ["2"]),
  ("kept_result", [], ["bool first = c == (97 as char);", "bool second = c == (98 as char);", "int k = first ? 1 : second ? 2 : 3;", "println(\"{k}\");"], ["2"]),
  ("range", [], ["bool inside = c >= (98 as char);", "bool above = c >= (99 as char);", "println(\"{inside as int} {above as int}\");"], ["1 0"]),
  ("loop", [], ["string word = \"a b\\tc\\td\";", "int spaces = 0;", "int tabs = 0;", "for (char w in word) {", "    bool space = w == (32 as char);", "    bool tab = w == (9 as char);", "    if (space) { spaces++; }", "    if (tab) { tabs++; }", "}", "println(\"{spaces} {tabs}\");"], ["1 2"]),
  ("index", [], ["string word = \"cab\";", "char w = word[2];", "bool first = w == (97 as char);", "bool second = w == (98 as char);", "println(\"{first as int} {second as int}\");"], ["0 1"]),
  ("parameter", [s!"int kind_{s}(char w) \{ bool a = w == (97 as char); bool b = w == (98 as char); return (a ? 1 : 0) + (b ? 2 : 0); }"], [s!"println(\"\{kind_{s}(c)}\");"], ["2"]),
  ("field", [s!"struct Key_{s}x \{ char letter; int n; }"], [s!"Key_{s}x key = Key_{s}x\{letter: c, n: 1};", "bool a = key.letter == (97 as char);", "bool b = key.letter == (98 as char);", "println(\"{a as int} {b as int}\");"], ["0 1"]),
  ("returned", [s!"bool after_{s}(char w) \{ bool a = w == (97 as char); return !a && w == (98 as char); }"], [s!"println(\"\{after_{s}(c) as int}\");"], ["1"]) ]

def charPlaceCases : List ExecCase := ((charPlaces "").map (·.1)).filterMap fun tag =>
  let name := s!"same_char_in_{tag}"
  (charPlaces name).find? (·.1 == tag) |>.map fun (_, decls, body, want) =>
    { name, decls := charDecl :: decls, body := "char c = same_letter(98);" :: body, expect := want.map fun w => Line.exact w "文字の比較の結果" }

/-- ユニオンへの変換（2つの式と、2つの値） -/
def charUnions : List (String × String × String × String) := [
  ("cast", "(97 as char) as Flag_same", "(98 as char) as Flag_same", "97 98"),
  ("far", "(65 as char) as Flag_same", "(122 as char) as Flag_same", "65 122"),
  ("letter", "'a' as Flag_same", "'b' as Flag_same", "97 98"),
  ("number", "97 as Flag_same", "98 as Flag_same", "97 98") ]

def charUnionCases : List ExecCase := charUnions.map fun (tag, p, q, want) =>
  let read := if tag == "number" then "int" else "char"
  { name := s!"same_char_union_{tag}", decls := ["typedef Flag_same = char | int;"]
    body := [s!"Flag_same f = {p};", s!"Flag_same g = {q};", s!"int a = (f as {read}) as int;", s!"int b = (g as {read}) as int;", "println(\"{a} {b}\");"]
    expect := [Line.exact want "2つのユニオンの値"] }

end CmVerify.Items.Cm.Op07Same
