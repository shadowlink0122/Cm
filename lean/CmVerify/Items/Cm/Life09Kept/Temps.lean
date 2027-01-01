import CmVerify.Items.Cm.Life09Kept.Base

/-!
# 受け取った一時の文字列を残す

文の中で作った名前の無い文字列を、変数へ入れるか、関数やメソッドへ渡して残す。
文の終わりで解放されてよいのは、どこにも残っていない文字列だけである。

- `kept_temp_<式>_<残す形>`: 文字列を作る式と、残す形の全ての組
-/

namespace CmVerify.Items.Cm.Life09Kept

/-- 文字列を作る式（名前、式、値） -/
def temps : List (String × String × String) := [
  ("concat", "base + \"-added-to-the-base\"", "base-of-the-text-added-to-the-base"),
  ("chain", "base + \"-\" + n + \"-\" + base", "base-of-the-text-7-base-of-the-text"),
  ("interp", "\"<{base}>-{n}-interpolated\"", "<base-of-the-text>-7-interpolated"),
  ("upper", "base.toUpperCase()", "BASE-OF-THE-TEXT"),
  ("sub", "base.substring(0, 11)", "base-of-the"),
  ("replace", "base.replace(\"text\", \"page-of-words\")", "base-of-the-page-of-words"),
  ("repeat", "base.repeat(2)", "base-of-the-textbase-of-the-text"),
  ("trim", "padded.trim()", "padded-text-of-the-case"),
  ("range", "base[0:7]", "base-of"),
  ("call", "kept_make(n)", "made-by-function-7"),
  ("passed", "kept_same(base + \"-passed\")", "base-of-the-text-passed"),
  ("choice", "(n > 0 ? base + \"-if-positive\" : base + \"-if-not\")", "base-of-the-text-if-positive") ]

/-- 文字列の変数を使わずに、値を残す形の追加 -/
def moreHolds : List Hold := [
  { tag := "field_write", decls := fun s _ => [s!"struct Box_{s}x \{ string word; int k; }"], run := fun s p => [s!"Box_{s}x box = Box_{s}x\{word: \"none\", k: 2};", s!"box.word = {p};"], read := fun _ => "box.word" },
  { tag := "element_write", run := fun _ p => ["string[3] held = [\"none\", \"none\", \"none\"];", s!"held[1] = {p};"], read := fun _ => "held[1]" },
  { tag := "global_write", decls := fun s _ => [s!"string seen_{s} = \"none\";"], run := fun s p => [s!"seen_{s} = {p};"], read := fun s => s!"seen_{s}" },
  { tag := "interface", decls := fun s _ => [s!"interface Put_{s}x \{ void put(string v); }", s!"string seen_{s} = \"none\";", s!"struct Tool_{s}x \{ int k; }", s!"impl Tool_{s}x for Put_{s}x \{ void put(string v) \{ seen_{s} = v; } }"]
    run := fun s p => [s!"Tool_{s}x tool = Tool_{s}x\{k: 1};", s!"Put_{s}x view = tool;", s!"view.put({p});"], read := fun s => s!"seen_{s}" },
  { tag := "static_put", decls := fun s _ => [s!"string seen_{s} = \"none\";", s!"struct Tool_{s}x \{ int k; }", s!"impl Tool_{s}x \{ static void put(string v) \{ seen_{s} = v; } }"], run := fun s p => [s!"Tool_{s}x::put({p});"], read := fun s => s!"seen_{s}" },
  { tag := "pointer_put", decls := fun s _ => [s!"string seen_{s} = \"none\";", s!"void give_{s}(string v) \{ seen_{s} = v; }"], run := fun s p => [s!"void*(string) put = give_{s};", s!"put({p});"], read := fun s => s!"seen_{s}" },
  { tag := "generic_put", decls := fun s _ => [s!"struct Slot_{s}x<T> \{ T v; int k; }", s!"impl<T> Slot_{s}x<T> \{ void put(T v) \{ self.v = v; } }"], run := fun s p => [s!"Slot_{s}x<string> slot = Slot_{s}x<string>\{v: \"none\", k: 1};", s!"slot.put({p});"], read := fun _ => "slot.v" },
  { tag := "returned", decls := fun s p => [s!"string give_{s}(string base, string padded, int n) \{ return {p}; }"], run := fun s _ => [s!"string kept = give_{s}(base, padded, n);"], read := fun _ => "kept" },
  { tag := "payload", decls := fun s p => [s!"enum Note_{s}x \{ Word(string), Empty }", s!"Note_{s}x note_{s}(string base, string padded, int n) \{ return Note_{s}x::Word({p}); }"]
    run := fun s _ => [s!"Note_{s}x note = note_{s}(base, padded, n);", "string kept = \"none\";", s!"match (note) \{ Note_{s}x::Word(w) => \{ kept = w; } Note_{s}x::Empty => \{ } }"], read := fun _ => "kept" },
  { tag := "pair_of_calls", decls := fun s _ => [s!"string first_{s} = \"none\";", s!"string second_{s} = \"none\";", s!"void both_{s}(string a, string b) \{ first_{s} = a; second_{s} = b; }"], run := fun s p => [s!"both_{s}(\"second-\" + base, {p});"], read := fun s => s!"second_{s}" } ]

def sameDecl : String := "string kept_same(string v) { return v; }"

def tempCases : List ExecCase := temps.flatMap fun (t, e, v) => (holds ++ moreHolds).map fun h =>
  let name := s!"kept_temp_{t}_{h.tag}"
  { name, decls := [fillDecl, makeDecl, sameDecl] ++ h.decls name e
    body := ["int n = 7;", "string base = \"base-of-the-text\";", "string padded = \"  padded-text-of-the-case  \";"] ++ h.run name e ++ ["int filled = kept_fill(n);", s!"string seen = {h.read name};", "println(seen);", "println(\"{base} {filled}\");"]
    expect := [.exact v "残した値", .exact "base-of-the-text 119" "もとの変数の値と、埋めた領域の数"] }

end CmVerify.Items.Cm.Life09Kept
