import CmVerify.Items.Cm.Conv02.Values

/-!
# CM-CONV-02 の検査

変換の並び1つについて、変換を通す経路ごとに検査を作る。

- `cast_<並び>`: 値の配列をループで回し、変換だけを行う関数を呼ぶ（実行時に変換する）
- `arg_<並び>`: 変換だけを行う関数を、定数の実引数で呼ぶ
- `lit_<並び>`: リテラルを、出力する式の中で直接変換する
- `let_<並び>`: リテラルを変換した結果でローカル変数を初期化する（初期化を全て並べてから、順に出力する）
- `var_<並び>`: リテラルで初期化したローカル変数を変換する
- `const_<並び>`: ローカルの定数を変換する
- `global_<並び>`: グローバルの定数を変換する
- `init_<並び>`: グローバル変数の初期化子の中で変換する

`let_<並び>` だけは、変換の式を、間に他の文を挟まずに並べる。
他の検査は、変換するたびに結果を出力する。

倍精度へ丸めてから単精度へ丸めると結果が変わる値は、`cast_<並び>` 以外では、名前の終わりに `_once` を付けた別の検査に分ける。
-/

namespace CmVerify.Items.Cm.Conv02

open CmVerify.Gen

/-- 何の結果か（`long_float(9007199791611905)` の形） -/
def what (r : Route) (x : Num) : String := s!"{r.tag}({x.describe})"

/-- 期待する行 -/
def expectOf (r : Route) (xs : List Num) : List Line := xs.map fun x => lineOf r.dst (what r x) (r.apply x)

/-- 変換した結果の式を、1行で出力する文 -/
def printOf (r : Route) (e : String) : String := s!"println(\"\{{r.dst.shown e}}\");"

/-- 変換だけを行う関数と、それが使う宣言 -/
def fnDecls (r : Route) : List String := r.src.loadDecls ++ r.dst.showDecls ++ [r.source]

/-- 値の配列をループで回し、実行時に変換する検査 -/
def loopCase (r : Route) (xs : List Num) : ExecCase :=
  let n := xs.length
  let elem := r.src.load "xs[i]"
  { name := s!"cast_{r.tag}"
    decls := fnDecls r
    body := [
      s!"{r.src.storeTy}[{n}] xs = [{", ".intercalate (xs.map (·.store))}];",
      s!"for (int i = 0; i < {n}; i++) \{",
      "    " ++ printOf r s!"{r.fn}({elem})",
      "}" ]
    expect := expectOf r xs }

/-- 変換だけを行う関数を、定数の実引数で呼ぶ検査 -/
def argCase (r : Route) (suffix : String) (xs : List Num) : ExecCase :=
  { name := s!"arg_{r.tag}{suffix}"
    decls := fnDecls r
    body := xs.map fun x => printOf r s!"{r.fn}({r.src.load x.store})"
    expect := expectOf r xs }

/-- リテラルを、出力する式の中で直接変換する検査 -/
def litCase (r : Route) (suffix : String) (xs : List Num) : ExecCase :=
  { name := s!"lit_{r.tag}{suffix}"
    decls := r.dst.showDecls
    body := xs.map fun x => printOf r (r.expr x.atom)
    expect := expectOf r xs }

/-- リテラルを変換した結果でローカル変数を初期化する検査（初期化を全て並べてから、順に出力する） -/
def letCase (r : Route) (suffix : String) (xs : List Num) : ExecCase :=
  { name := s!"let_{r.tag}{suffix}"
    decls := r.dst.showDecls
    body := (xs.zipIdx.map fun (x, i) => s!"{r.dst.name} r{i} = {r.expr x.atom};") ++
      xs.zipIdx.map fun (_, i) => printOf r s!"r{i}"
    expect := expectOf r xs }

/-- リテラルで初期化したローカル変数を変換する検査（変数を宣言したすぐ後で、変換して出力する） -/
def varCase (r : Route) (suffix : String) (xs : List Num) : ExecCase :=
  { name := s!"var_{r.tag}{suffix}"
    decls := r.dst.showDecls
    body := xs.zipIdx.flatMap fun (x, i) =>
      [s!"{r.src.name} v{i} = {x.init};", printOf r (r.expr s!"v{i}")]
    expect := expectOf r xs }

/-- ローカルの定数を変換する検査（定数を宣言したすぐ後で、変換して出力する） -/
def constCase (r : Route) (suffix : String) (xs : List Num) : ExecCase :=
  { name := s!"const_{r.tag}{suffix}"
    decls := r.dst.showDecls
    body := xs.zipIdx.flatMap fun (x, i) =>
      [s!"const {r.src.name} c{i} = {x.init};", printOf r (r.expr s!"c{i}")]
    expect := expectOf r xs }

/-- グローバルの定数を変換する検査（定数の名前は型と値で決まるので、同じ値の宣言は他の検査と共有する） -/
def globalCase (r : Route) (suffix : String) (xs : List Num) : ExecCase :=
  { name := s!"global_{r.tag}{suffix}"
    decls := r.dst.showDecls ++ xs.map fun x => s!"const {r.src.name} {x.globalName} = {x.init};"
    body := xs.map fun x => printOf r (r.expr x.globalName)
    expect := expectOf r xs }

/-- グローバル変数の初期化子の中で変換する検査 -/
def initCase (r : Route) (suffix : String) (xs : List Num) : ExecCase :=
  let name := fun (i : Nat) => s!"i_{r.tag}{suffix}_{i}"
  { name := s!"init_{r.tag}{suffix}"
    decls := r.dst.showDecls ++ xs.zipIdx.map fun (x, i) => s!"{r.dst.name} {name i} = {r.expr x.atom};"
    body := xs.zipIdx.map fun (_, i) => printOf r (name i)
    expect := expectOf r xs }

/-- 定数を変換する式の経路 -/
def constPaths : List (Route → String → List Num → ExecCase) :=
  [litCase, letCase, varCase, constCase, globalCase, initCase]

/-- 変換の並び1つの検査 -/
def routeCases (r : Route) (level : Level) (seed : Nat) : List ExecCase :=
  let consts := constValues r
  let once := onceValues r
  [loopCase r (runtimeValues r.src level seed), argCase r "" (argValues r)] ++
  constPaths.map (fun mk => mk r "" consts) ++
  (if once.isEmpty then [] else argCase r "_once" once :: constPaths.map fun mk => mk r "_once" once)

end CmVerify.Items.Cm.Conv02
