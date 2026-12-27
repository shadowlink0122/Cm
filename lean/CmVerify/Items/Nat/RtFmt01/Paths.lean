import CmVerify.Items.Nat.RtFmt01.Values

/-!
# NAT-RT-FMT-01 の、整形の関数を呼ぶ経路の検査

同じ値でも、書き方によって、呼び出すランタイムの関数が変わる。
どの書き方でも、同じ表記になることを確かめる。

- `path_`: 出力、補間、連結、`Display` と `Debug` の自動の実装、ユニオン、要素とフィールドの取り出し
- `const_`: `const` の変数と、`println` の引数に直接書いたリテラル（コンパイルの時に計算されうる）
- `many_`: 1つのリテラルに、型と書式の違うプレースホルダを並べる
-/

namespace CmVerify.Items.Nat.RtFmt01

open CmVerify.Gen
open CmVerify.Spec

/-- 経路の検査に使う値 -/
def pathValues (ty : Ty) : List Int := dedup [ty.minVal, ty.maxVal, 0, 9, if ty.signed then -10 else 10, if ty.signed then -1 else 100, ty.maxVal / 2 + 1]

/-- 経路（検査の名前に使う名前、値 `v` を出力する文、要る宣言、値の表記から求める行） -/
structure Path where
  tag : String
  body : List String
  decls : String → List String := fun _ => []
  expect : String → String := id

def paths : List Path := [
  { tag := "println", body := ["println(v);"] },
  { tag := "print", body := ["print(v);", "println(\"\");"] },
  { tag := "hole", body := ["println(\"{v}\");"] },
  { tag := "print_hole", body := ["print(\"{v}|\");", "println(\"\");"], expect := (· ++ "|") },
  { tag := "assign", body := ["string s = \"\";", "s = \"{v}\";", "println(s);"] },
  { tag := "concat", body := ["string s = \"<\" + v;", "println(s + \">\");"], expect := fun t => s!"<{t}>" },
  { tag := "returned", body := ["println(text_of(v));"], decls := fun ty => [s!"string text_of({ty} v) \{\n    return \"<\{v}>\";\n}"], expect := fun t => s!"<{t}>" },
  { tag := "field", body := ["Cell c = Cell{pad: 1, value: v};", "println(\"{c.value}\");"], decls := fun ty => [s!"struct Cell \{ tiny pad; {ty} value; }"] },
  { tag := "element", body := ["int k = 1;", "println(\"{xs[k]}\");"], decls := fun _ => [] },
  { tag := "pointer", body := ["println(\"{*p}\");"] },
  { tag := "display", body := ["Pair w = Pair{first: v, second: v};", "println(w.toString());"], decls := fun ty => [s!"struct Pair with Display \{ {ty} first; {ty} second; }"], expect := fun t => s!"({t}, {t})" },
  { tag := "debug", body := ["Note w = Note{first: v, second: v};", "println(w.debug());"], decls := fun ty => [s!"struct Note with Debug \{ {ty} first; {ty} second; }"], expect := fun t => s!"Note \{ first: {t}, second: {t} }" },
  { tag := "variant", body := ["Mixed m = v as Mixed;", "println(\"{m}\");"], decls := fun ty => [s!"typedef Mixed = string | {ty} | bool;"] }]

/-- 値を受け取って、経路ごとに出力する関数を、値ごとに呼び出す検査 -/
def pathCase (ty : Ty) (p : Path) : ExecCase :=
  let fn := s!"path_{ty.name}_{p.tag}"
  -- 型の名前は、1つのプログラムにまとめても重ならないように、検査ごとに変える
  let own (l : String) : String := ["Cell", "Pair", "Note", "Mixed", "text_of"].foldl (fun l n => l.replace n s!"{n}_{ty.name}") l
  let pre := if p.tag == "element" then [s!"{ty.name}[3] xs = [{lit ty 0}, v, {lit ty 1}];"] else if p.tag == "pointer" then [s!"{ty.name}* p = &v;"] else []
  written fn ((p.decls ty.name).map own ++ [s!"void {fn}({ty.name} v) \{\n" ++ String.join ((pre ++ p.body).map fun l => "    " ++ own l ++ "\n") ++ "}"])
    ((pathValues ty).map fun v => s!"{fn}({lit ty v});") ((pathValues ty).map fun v => own (p.expect (textOf ty {} v)))

def pathCases : List ExecCase := Index.IndexTy.all.flatMap fun ty => paths.map (pathCase ty)

def constCases : List ExecCase := Index.IndexTy.all.flatMap fun ty =>
  let specs := forms.map (·.2)
  let vs := pathValues ty
  [written s!"const_{ty.name}" [] (vs.zipIdx.flatMap fun (v, i) => [s!"const {ty.name} c{i} = {lit ty v};", s!"println(\"{" ".intercalate (specs.map (hole s!"c{i}"))}\");"]) (vs.map fun v => " ".intercalate (specs.map fun s => textOf ty s v)),
   written s!"const_direct_{ty.name}" [] (vs.map fun v => s!"println(\"{" ".intercalate (specs.map (hole (lit ty v)))}\");") (vs.map fun v => " ".intercalate (specs.map fun s => textOf ty s v))]

/-- 全ての型と書式の組の、値と式 -/
def mixture : List (Ty × Int × Format.Spec × String) :=
  Index.IndexTy.all.flatMap fun ty => (pathValues ty).take 2 |>.zipIdx.flatMap fun (v, k) => forms.map fun (_, s) => (ty, v, s, s!"{ty.name}_{k}")

def manyCases : List ExecCase :=
  let vars := Index.IndexTy.all.flatMap fun ty => ((pathValues ty).take 2).zipIdx.map fun (v, k) => s!"{ty.name} {ty.name}_{k} = {lit ty v};"
  let holes (sep : String) : String := sep.intercalate (mixture.map fun (_, _, s, x) => hole x s)
  let texts (sep : String) : String := sep.intercalate (mixture.map fun (ty, v, s, _) => textOf ty s v)
  [written "many_println" [] (vars ++ [s!"println(\"{holes " "}\");"]) [texts " "],
   written "many_text" [] (vars ++ [s!"string s = \"{holes ","}\";", "println(s.len());", "println(s);"]) [toString (Text.len (texts ",")), texts ","],
   written "many_adjacent" [] (vars ++ [s!"string s = \"{holes ""}\";", "println(s.len());", "println(s);"]) [toString (Text.len (texts "")), texts ""]]

end CmVerify.Items.Nat.RtFmt01
