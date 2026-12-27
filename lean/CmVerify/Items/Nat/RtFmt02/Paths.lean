import CmVerify.Items.Nat.RtFmt02.Edges

/-!
# NAT-RT-FMT-02 の、整形の関数を呼ぶ経路の検査

- `path_`: 出力、補間、連結、`Display` と `Debug` の自動の実装、ユニオン、要素とフィールドの取り出しで、同じ既定の表記になること
  - `udouble` と `ufloat` は、`println` への直接の引数、連結、`Display`、`Debug` を除く（今の `cm` ではコンパイルできず、`CM-BUILTIN-05` などで扱う）
- `const_`: `const` の変数と、`println` の引数に直接書いたリテラル（コンパイルの時に計算されうる）
- `many_`: 1つのリテラルに、型と書式の違うプレースホルダを並べる
-/

namespace CmVerify.Items.Nat.RtFmt02

open CmVerify.Gen
open CmVerify.Spec

/-- 経路の検査に使う値（どれも、既定の表記が1つに決まる） -/
def pathValues (t : Ty) : List Nat :=
  let f := t.format
  ([t.near 1 10, t.near (-5) 2, t.near (10 ^ 21), t.near 1 (10 ^ 7), t.near 123456789 1000, 1, f.expAll * 2 ^ f.fw - 1, f.expAll * 2 ^ f.fw, Float.signBit f true + f.expAll * 2 ^ f.fw, Float.nanBits f, t.near 100, t.near (-1) 3]).filter fun b => t.signed || !Float.isNeg f b

/-- 経路（検査の名前に使う名前、値 `v` を出力する文、要る宣言、値の表記から求める行、符号なしの型でも使えるか） -/
structure Path where
  tag : String
  body : List String
  decls : String → List String := fun _ => []
  expect : String → String := id
  unsigned : Bool := true

def paths : List Path := [
  { tag := "println", body := ["println(v);"], unsigned := false },
  { tag := "print", body := ["print(v);", "println(\"\");"] },
  { tag := "hole", body := ["println(\"{v}\");"] },
  { tag := "print_hole", body := ["print(\"{v}|\");", "println(\"\");"], expect := (· ++ "|") },
  { tag := "assign", body := ["string s = \"\";", "s = \"{v}\";", "println(s);"] },
  { tag := "concat", body := ["string s = \"<\" + v;", "println(s + \">\");"], expect := fun x => s!"<{x}>", unsigned := false },
  { tag := "returned", body := ["println(text_of(v));"], decls := fun ty => [s!"string text_of({ty} v) \{\n    return \"<\{v}>\";\n}"], expect := fun x => s!"<{x}>" },
  { tag := "field", body := ["Cell c = Cell{pad: 1, value: v};", "println(\"{c.value}\");"], decls := fun ty => [s!"struct Cell \{ tiny pad; {ty} value; }"] },
  { tag := "element", body := ["int k = 1;", "println(\"{xs[k]}\");"] },
  { tag := "pointer", body := ["println(\"{*p}\");"] },
  { tag := "display", body := ["Pair w = Pair{first: v, second: v};", "println(w.toString());"], decls := fun ty => [s!"struct Pair with Display \{ {ty} first; {ty} second; }"], expect := fun x => s!"({x}, {x})", unsigned := false },
  { tag := "debug", body := ["Note w = Note{first: v, second: v};", "println(w.debug());"], decls := fun ty => [s!"struct Note with Debug \{ {ty} first; {ty} second; }"], expect := fun x => s!"Note \{ first: {x}, second: {x} }", unsigned := false },
  { tag := "variant", body := ["Mixed m = v as Mixed;", "println(\"{m}\");"], decls := fun ty => [s!"typedef Mixed = string | {ty} | bool;"] }]

def pathCase (t : Ty) (p : Path) : ExecCase :=
  let fn := s!"path_{t.name}_{p.tag}"
  -- 型の名前は、1つのプログラムにまとめても重ならないように、検査ごとに変える
  let own (l : String) : String := ["Cell", "Pair", "Note", "Mixed", "text_of"].foldl (fun l n => l.replace n s!"{n}_{t.name}") l
  let pre := if p.tag == "element" then [s!"{t.name}[3] xs = [{t.lit (t.near 7)}, v, {t.lit (t.near 8)}];"] else if p.tag == "pointer" then [s!"{t.name}* p = &v;"] else []
  written fn ([t.ofBits] ++ (p.decls t.name).map own ++ [s!"void {fn}({t.name} v) \{\n" ++ String.join ((pre ++ p.body).map fun l => "    " ++ own l ++ "\n") ++ "}"])
    ((pathValues t).map fun b => s!"{fn}({t.lit b});") ((pathValues t).map fun b => own (p.expect ((t.textOf {} b).getD "?")))

def pathCases : List ExecCase := tys.flatMap fun t => (paths.filter fun p => t.signed || p.unsigned).map (pathCase t)

/-- 10進のリテラルと、その値（有効桁の6桁より前で、互いに違う値だけを使う） -/
def decimals : List (String × Int × Nat) := [("0.1", 1, 10), ("2.5", 5, 2), ("-7.125", -57, 8), ("123456.789", 123456789, 1000), ("0.00001", 1, 100000), ("99.995", 99995, 1000), ("1000000.0", 1000000, 1)]

/-- リテラル（`double`）を型 `t` へ変換した値 -/
def Ty.ofDecimal (t : Ty) (num : Int) (den : Nat) : Nat :=
  match Float.decode Float.binary64 (Float.ofRat Float.binary64 num den false) with
  | .fin neg m e => let (n, k) := Float.toRat neg m e; t.near n k
  | _ => 0

def constSpecs : List Format.Spec := [{}, fixed 0, fixed 2, fixed 12, { kind := some .scientific }, sci 2, { width := 12, zero := true, prec := some 1 }]

def constCases : List ExecCase := tys.flatMap fun t =>
  let vs := decimals.filter fun (_, n, _) => t.signed || n ≥ 0
  let expect := vs.map fun (_, n, d) => " ".intercalate (constSpecs.map fun s => (t.textOf s (t.ofDecimal n d)).getD "?")
  [written s!"const_{t.name}" [] (vs.zipIdx.flatMap fun ((x, _, _), i) => [s!"const {t.name} c{i} = {x};", s!"println(\"{" ".intercalate (constSpecs.map (hole s!"c{i}"))}\");"]) expect,
   written s!"const_direct_{t.name}" [] (vs.map fun (x, _, _) => s!"println(\"{" ".intercalate (constSpecs.map (hole s!"(({x}) as {t.name})"))}\");") expect]

def manyCases : List ExecCase :=
  let vars := tys.flatMap fun t => ((pathValues t).take 3).zipIdx.map fun (b, k) => (t, b, s!"{t.name}_v{k}")
  let mixture := vars.flatMap fun (t, b, x) => constSpecs.map fun s => (hole x s, (t.textOf s b).getD "?")
  let decls := tys.map (·.ofBits)
  let init := vars.map fun (t, b, x) => s!"{t.name} {x} = {t.lit b};"
  [written "many_println" decls (init ++ [s!"println(\"{" ".intercalate (mixture.map (·.1))}\");"]) [" ".intercalate (mixture.map (·.2))],
   written "many_text" decls (init ++ [s!"string s = \"{",".intercalate (mixture.map (·.1))}\";", "println(s.len());", "println(s);"]) (let x := ",".intercalate (mixture.map (·.2)); [toString (Text.len x), x])]

end CmVerify.Items.Nat.RtFmt02
