import CmVerify.Items.Nat.RtStr01.Values
import CmVerify.Spec.Format.Test

/-!
# NAT-RT-STR-01 の、文字列の操作の表

1つの操作は、次の3つの文字列を受け取って、結果を出力する。

- `s`: 確かめる置き場所にある文字列
- `part`: `s` の中に1回だけ現れる部分（リテラル）
- `same`: `s` と同じ内容の文字列（リテラルか、バイトの並びから作ったもの）

`s` は、レシーバと左の辺だけでなく、引数と右の辺にも置く。
期待する値は、`CmVerify/Spec/StringOps.lean`、`CmVerify/Spec/Text.lean`、`CmVerify/Spec/Format.lean` で求める。
文書から値が決まらない組（空の文字列を探すときなど）は、`none` にして、検査に入れない。
-/

namespace CmVerify.Items.Nat.RtStr01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.StringOps
open CmVerify.Items.Cm.Op12 (lit hasNul boolText)

/-- 操作（`body` は、仮引数 `s`、`part`、`same` を使う文。`lines` は、`s` の内容と `part` の内容から求めた、出力する行） -/
structure Op where
  tag : String
  body : List String
  lines : String → String → Option (List String)

/-- 数の並びの行 -/
def nums (xs : List Nat) : String := " ".intercalate (xs.map toString)
def bools (xs : List Bool) : String := " ".intercalate (xs.map boolText)

/-- 1つの文字列を返す操作 -/
def giving (tag e : String) (f : String → String → Option String) (pre : List String := []) : Op :=
  { tag, body := pre ++ [say s!"view_text({e})"], lines := fun s p => (f s p).map fun r => [view r] }

/-- 文字列を探すときに使う、どの内容にも現れない文字列 -/
def absent : String := "?!"

/-- 長さと、要素の読み出し -/
def readOps : List Op := [
  { tag := "len", body := [say "s.len()"], lines := fun s _ => some [toString (Text.len s)] },
  { tag := "byte_len", body := [say "s.byte_len()"], lines := fun s _ => some [toString (Text.byteLen s)] },
  { tag := "byte_at", body := ["int n = s.byte_len() as int;", sayAll ["s.byte_at(0)", "s.byte_at(1)", "s.byte_at(n - 1)", "s.byte_at(n)", "s.byte_at(100000)", "s.byte_at(-1)"]],
    lines := fun s _ => let n := Text.byteLen s; some [nums (([0, 1, n - 1, n, 100000, -1] : List Int).map (byteAt s))] },
  { tag := "char_at", body := ["int n = s.len() as int;", sayAll ["s.charAt(0) as int", "s.charAt(1) as int", "s.at(n - 1) as int", "s.charAt(n) as int", "s[0] as int", "s[n - 1] as int"]],
    lines := fun s _ => let n := Text.len s; some [nums (([0, 1, n - 1, n, 0, n - 1] : List Int).map (charAt s))] },
  { tag := "first_last", body := [sayAll ["s.first() as int", "s.last() as int"]], lines := fun s _ => some [nums [first s, last s]] },
  { tag := "codepoint_at", body := ["int n = s.len() as int;", sayAll ["s.codepoint_at(0)", "s.codepoint_at(1)", "s.codepoint_at(n - 1)", "s.codepoint_at(n)"]],
    lines := fun s _ => let n := Text.len s; some [nums (([0, 1, n - 1, n] : List Int).map (codepointAt s))] },
  { tag := "chars", body := ["uint[] cs = s.chars();", "uint sum = 7;", "for (uint c in cs) {", "    sum = sum * 31 + c;", "}", sayAll ["cs.len()", "sum"]],
    lines := fun s _ => some [nums [Text.len s, sumOf (Text.codepoints s)]] },
  { tag := "loop", body := ["uint sum = 7;", "int n = 0;", "for (char c in s) {", "    sum = sum * 31 + ((c as utiny) as uint);", "    n = n + 1;", "}", sayAll ["n", "sum"]],
    lines := fun s _ => some [nums [Text.byteLen s, sumOf (Text.utf8 s)]] } ]

/-- 新しい文字列を返すメソッドと、部分文字列 -/
def makeOps : List Op := [
  giving "substring" "s.substring(1, 3)" fun s _ => some (substring s 1 3),
  giving "substring_all" "s.substring(0, s.len() as int)" fun s _ => some s,
  giving "slice" "s.slice(1, 100000)" fun s _ => some (substring s 1 100000),
  giving "range" "s[0:2]" fun s _ => some (substring s 0 2),
  giving "range_from" "s[1:]" fun s _ => some (drop s 1),
  giving "range_all" "s[:]" fun s _ => some s,
  giving "upper" "s.toUpperCase()" fun s _ => some (upper s),
  giving "lower" "s.toLowerCase()" fun s _ => some (lower s),
  giving "trim" "s.trim()" fun s _ => some (trim s),
  giving "repeat_0" "s.repeat(0)" fun s _ => repeated s 0,
  giving "repeat_3" "s.repeat(3)" fun s _ => repeated s 3,
  giving "replace" "s.replace(part, \"<あ>\")" fun s p => replace s p "<あ>",
  giving "replace_none" "s.replace(gone, \"x\")" (fun s _ => replace s absent "x") [s!"string gone = {lit absent};"],
  giving "replace_from" "box.replace(s, \"-\")" (fun s _ => replace ("[" ++ s ++ "]") s "-") ["string box = \"[\" + same + \"]\";"],
  giving "replace_to" "box.replace(mark, s)" (fun s _ => replace "[%]" "%" s) ["string box = \"[%]\";", "string mark = \"%\";"],
  giving "replace_self" "s.replace(s, part)" fun s p => replace s s p ]

/-- 部分を探すメソッド -/
def findOps : List Op := [
  { tag := "index_of", body := [s!"string gone = {lit absent};", sayAll ["s.indexOf(part)", "s.indexOf(gone)"]],
    lines := fun s p => do let a ← indexOf s p; let b ← indexOf s absent; return [s!"{a} {b}"] },
  { tag := "index_of_argument", body := ["string box = \"あ[\" + same + \"]\";", sayAll ["box.indexOf(s)", "part.indexOf(s)", "s.indexOf(s)"]],
    lines := fun s p => do let a ← indexOf ("あ[" ++ s ++ "]") s; let b ← indexOf p s; let c ← indexOf s s; return [s!"{a} {b} {c}"] },
  { tag := "contains", body := [s!"string gone = {lit absent};", sayAll ["s.contains(part)", "s.contains(gone)"]],
    lines := fun s p => do let a ← contains s p; let b ← contains s absent; return [bools [a, b]] },
  { tag := "contains_argument", body := ["string box = \"あ[\" + same + \"]\";", sayAll ["box.contains(s)", "part.contains(s)"]],
    lines := fun s p => do let a ← contains ("あ[" ++ s ++ "]") s; let b ← contains p s; return [bools [a, b]] },
  { tag := "starts_with", body := ["string head = same[0:1];", sayAll ["s.startsWith(part)", "s.startsWith(head)"]],
    lines := fun s p => do let a ← startsWith s p; let b ← startsWith s (substring s 0 1); return [bools [a, b]] },
  { tag := "starts_with_argument", body := ["string box = same + \"|\";", "string other = \"|\" + same;", sayAll ["box.startsWith(s)", "other.startsWith(s)"]],
    lines := fun s _ => do let a ← startsWith (s ++ "|") s; let b ← startsWith ("|" ++ s) s; return [bools [a, b]] },
  { tag := "ends_with", body := ["string tail = same[1:];", "string box = \"_\" + s;", sayAll ["s.endsWith(part)", "box.endsWith(tail)"]],
    lines := fun s p => do let a ← endsWith s p; let b ← endsWith ("_" ++ s) (drop s 1); return [bools [a, b]] },
  { tag := "ends_with_argument", body := ["string box = same + \"|\";", "string other = \"|\" + same;", sayAll ["box.endsWith(s)", "other.endsWith(s)"]],
    lines := fun s _ => do let a ← endsWith (s ++ "|") s; let b ← endsWith ("|" ++ s) s; return [bools [a, b]] } ]

/-- 連結（つなぐ数によって、呼び出すランタイムの関数が変わる）と、補間 -/
def joinOps : List Op := [
  giving "concat_left" "s + part" fun s p => some (s ++ p),
  giving "concat_right" "part + s" fun s p => some (p ++ s),
  giving "concat_self" "s + s" fun s _ => some (s ++ s),
  giving "concat_3" "part + s + part" fun s p => some (p ++ s ++ p),
  giving "concat_4" "s + part + s + part" fun s p => some (s ++ p ++ s ++ p),
  giving "concat_6" "part + s + part + s + part + s" fun s p => some (p ++ s ++ p ++ s ++ p ++ s),
  giving "concat_number" "s + 42" fun s _ => some (s ++ "42"),
  giving "concat_char" "s + '-'" fun s _ => some (s ++ "-"),
  giving "accumulate" "total" (fun s _ => some (s ++ s ++ s)) ["string total = \"\";", "for (int i = 0; i < 3; i++) {", "    total = total + s;", "}"],
  { tag := "builder", body := ["StringBuilder sb();", "sb.append(s);", "sb.append(part);", "sb.append(s);", say "view_text(sb.to_string())", say "sb.len()"], lines := fun s p => some [view (s ++ p ++ s), toString (Text.byteLen (s ++ p ++ s))] },
  giving "interpolate" "\"<{s}>\"" fun s _ => some s!"<{s}>",
  giving "interpolate_3" "\"{s}{part}{s}\"" fun s p => some (s ++ p ++ s),
  giving "align" "\"{s:>20}{s:_<3}{s:*^25}\"" fun s _ => do
    return (← Format.text { align := some (' ', .right), width := 20 } s) ++ (← Format.text { align := some ('_', .left), width := 3 } s) ++ (← Format.text { align := some ('*', .center), width := 25 } s) ]

/-- 比較と、文字列による分岐 -/
def compareOps : List Op := [
  { tag := "equal", body := [sayAll ["s == same", "same == s", "s != same", "s == part", "s != part", "s == s"]],
    lines := fun s p => some [bools [true, true, false, s == p, s != p, true]] },
  { tag := "order", body := [sayAll ["s < same", "s <= same", "s < part", "part < s", "s > part", "s >= part"]],
    lines := fun s p => some [bools [false, true, Text.lt s p, Text.lt p s, Text.lt p s, !Text.lt s p]] },
  { tag := "switch", body := ["switch (s) {", "    case(\"\") {", "        println(\"empty\");", "    }", "    case(\"a\") {", "        println(\"one\");", "    }", "    case(\"あいう\") {", "        println(\"kana\");", "    }", "    else {", "        println(\"other\");", "    }", "}"],
    lines := fun s _ => some [if s == "" then "empty" else if s == "a" then "one" else if s == "あいう" then "kana" else "other"] },
  { tag := "match", body := ["match (s) {", "    \"\" => { println(\"empty\"); }", "    \"Hello World\" => { println(\"hello\"); }", "    _ => { println(\"other\"); }", "}"],
    lines := fun s _ => some [if s == "" then "empty" else if s == "Hello World" then "hello" else "other"] } ]

/-- 1行にそのまま出力できる内容（制御文字と改行を含まない） -/
def showable (s : String) : Bool := s.toList.all fun c => c.toNat ≥ 32 && c.toNat != 127

/-- 出力、Cの関数への受け渡し、変数と要素とフィールドへの代入 -/
def passOps : List Op := [
  { tag := "println", body := ["println(s);"], lines := fun s _ => if showable s then some [s] else none },
  { tag := "print", body := ["print(s);", "println(\"|\");"], lines := fun s _ => if showable s then some [s ++ "|"] else none },
  { tag := "to_c", body := [sayAll ["rtstr_len(s)", "rtstr_sum(s)"]], lines := fun s _ => let c := CString.content s; some [nums [Text.byteLen c, sumOf (Text.utf8 c)]] },
  { tag := "through_c", body := [say "view_text(rtstr_same(s))"], lines := fun s _ => if hasNul s then none else some [view s] },
  { tag := "variable", body := ["string t = part;", "t = s;", say "view_text(t)"], lines := fun s _ => some [view s] },
  { tag := "slice_element", body := ["string[] xs = [part, s];", "xs.push(s);", "xs[0] = s;", say "view_text(xs[0])", say "view_text(xs[1])", say "view_text(xs[2])"], lines := fun s _ => some [view s, view s, view s] },
  { tag := "array_element", body := ["string[2] xs = [part, s];", "xs[0] = s;", say "view_text(xs[0])", say "view_text(xs[1])"], lines := fun s _ => some [view s, view s] },
  { tag := "struct_field", body := ["Cell c = {id: 1, text: s};", "Cell d = c;", say "view_text(d.text)"], lines := fun s _ => some [view s] },
  { tag := "payload", body := ["Option<string> v = Option::Some(s);", "match (v) {", "    Option::Some(t) => { println(view_text(t)); }", "    Option::None => { println(\"none\"); }", "}"], lines := fun s _ => some [view s] },
  { tag := "union", body := ["Mixed m = s as Mixed;", "if (m is string) {", "    println(view_text(m as string));", "}"], lines := fun s _ => some [view s] } ]

def ops : List Op := readOps ++ makeOps ++ findOps ++ joinOps ++ compareOps ++ passOps

#guard (dedup (ops.map (·.tag))).length == ops.length && ops.length == 59

/-- 操作の関数が使う型の宣言 -/
def opTypes : List String := ["struct Cell {\n    int id;\n    string text;\n}", "typedef Mixed = string | int;"]

/-- 操作の関数の宣言（結果の後に、元の文字列が変わっていないことも出力する） -/
def Op.decl (o : Op) : String :=
  "void op_" ++ o.tag ++ "(string s, string part, string same) {\n" ++ String.join ((o.body ++ [sayAll ["view_text(s)", "view_text(part)"]]).map fun l => "    " ++ l ++ "\n") ++ "}"

/-- 操作の出力の全体 -/
def Op.expect (o : Op) (s part : String) : Option (List String) := (o.lines s part).map (· ++ [view s ++ " " ++ view part])

end CmVerify.Items.Nat.RtStr01
