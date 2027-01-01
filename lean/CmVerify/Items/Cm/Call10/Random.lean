import CmVerify.Items.Cm.Call10.Base
import CmVerify.Spec.Module.Test

/-!
# CM-CALL-10: 疑似乱数で作った、取り込みの組の検査

モジュールの数と置き場所、取り込む組と書き方、公開する関数、中で呼ぶ関数を、疑似乱数で決める。
期待値は、`CmVerify/Spec/Module.lean` の定義で求める。

今の `cm` の不具合に当たる次の形は作らない（それぞれの検査は、ほかのファイルにある）。

- 別名で取り込んだモジュールの関数（公開していない関数を含む）と、同じ名前の関数が、ほかのファイルのトップレベルにある形
- 別名を付けて取り込むモジュールと、名前を変えて取り込む関数が、`::*` で取り込んだ関数を呼ぶ形
- 2つのモジュールの、同じ名前の変数
- 1つのモジュールを、2つの別名で取り込む形
-/

namespace CmVerify.Items.Cm.Call10

open CmVerify.Gen
open CmVerify.Spec.Module

/-- 疑似乱数の状態 -/
abbrev Rand := StateM Nat

/-- `0` 以上 `n` 未満の疑似乱数 -/
def below (n : Nat) : Rand Nat := modifyGet fun s => let s' := lcgNext s; ((s' / 2 ^ 20) % (max n 1), s')

/-- `src` のファイルから見た、`dst` のファイルの相対パス -/
def relative (src dst : String) : String :=
  let dir := (src.splitOn "/").dropLast
  let target := dst.splitOn "/"
  let common := ((dir.zip target).takeWhile fun (a, b) => a == b).length
  let ups := dir.length - common
  (if ups == 0 then "./" else String.join (List.replicate ups "../")) ++ "/".intercalate (target.drop common)

#guard relative "main" "util/size" == "./util/size"
#guard relative "util/size" "util/deep/cost" == "./deep/cost"
#guard relative "util/deep/cost" "util/size" == "../size"
#guard relative "util/deep/cost" "shop" == "../../shop"

/-- `import` の右側 -/
def importText (path : String) : Form → String
  | .whole => path
  | .renamed a => s!"{path} as {a}"
  | .star => path ++ "::*"
  | .chosen items => path ++ "::{" ++ ", ".intercalate (items.map fun (n, s) => if n == s then n else s!"{n} as {s}") ++ "}"

/-- ファイルの関数を呼んだ回数を数える変数の名前 -/
def counterOf (path : String) : String := "calls_" ++ path.replace "/" "_"

/-- 関数の宣言（`calls` は、書いた名前のまま呼ぶ） -/
def funcText (path : String) (f : Func) : String :=
  let c := counterOf path
  let parts := f.calls.zipIdx
  "\n".intercalate ([s!"{if f.exported then "export " else ""}int {f.name}(int x) \{", s!"    {c} = {c} + 1;", s!"    int n = {c};"] ++
    parts.map (fun (name, i) => s!"    int r{i} = {name}(x);") ++ [s!"    return {" + ".intercalate ([s!"x * {f.factor}", "n"] ++ parts.map fun (_, i) => s!"r{i}")};", "}"])

def importLines (u : File) : List String := u.imports.map fun (path, form) => importText (relative u.path path) form
def declLines (u : File) : List String := s!"int {counterOf u.path} = 0;" :: u.funcs.map (funcText u.path)

/-- ファイルの中で使える、取り込んだ名前 -/
def imported (files : List File) (u : File) : List String :=
  u.imports.flatMap fun (path, form) => match files.find? (·.path == path) with | some v => (visible form path v.exports).map (·.1) | none => []

/-- 置き場所の並び（前のファイルが、後のファイルを取り込む） -/
def paths : List String := ["shop", "util/size", "data/rate", "util/deep/cost", "base"]

/-- 取り込みの書き方を選ぶ（`exports` は、公開している名前。`alias` は、別名を付けてよいかどうか、`rename` は、関数の名前を変えてよいかどうか） -/
def randomForm (path : String) (exports : List String) (alias rename : Bool) : Rand Form := do
  match ← below (if alias then 4 else 3) with
  | 0 => pure .star
  | 1 => pure .whole
  | 2 =>
    let mut items := []
    for n in exports do
      if (← below 3) != 0 then items := items ++ [(n, if (← below 3) == 0 && rename then n ++ "_r" else n)]
    pure (.chosen (if items.isEmpty then exports.take 1 |>.map fun n => (n, n) else items))
  | _ => pure (.renamed ("m_" ++ spaceOf path))

/-- 1つの組（先頭が取り込む側。後ろのファイルから順に作り、前のファイルは、作り終えたファイルだけを取り込む） -/
def randomFiles : Rand (List File) := do
  let count := 3 + (← below 3)
  let start ← below paths.length
  let chosen := (List.range count).map fun i => paths[(start + i) % paths.length]!
  let mut files : List File := []
  let mut factor : Int := 2
  -- 別名を付けて取り込んでよいのは、1つのファイルだけから取り込むモジュールである
  let mut used : List String := []
  for (path, i) in ("main" :: chosen).zipIdx.reverse do
    let stem := (path.replace "/" "_")
    let mut imports := []
    for v in files do
      if (← below 3) != 0 || (i == 0 && !used.contains v.path) then
        let plain := v.imports.all fun (_, f) => f != .star
        let form ← randomForm v.path v.exports (plain && !used.contains v.path && (← below 2) == 0) plain
        imports := imports ++ [(v.path, form)]
        used := used ++ [v.path]
    let draft : File := { path, imports, funcs := [] }
    -- どこかで別名を付けたときは、取り込む側の関数の名前を、モジュールの公開していない関数の名前と変える
    let aliased := (imports ++ files.flatMap (·.imports)).any fun (_, f) => f matches .renamed _
    let own := if i == 0 && aliased then ["main_a", "main_b"] else ["helper", "scale"]
    let names := if i == 0 then own else [s!"{stem}_a", s!"{stem}_b"] ++ own
    let mut funcs : List Func := []
    for (n, k) in names.zipIdx.reverse do
      let options := imported files draft ++ funcs.map (·.name)
      let mut calls := []
      for _ in List.range (← below 3) do
        if !options.isEmpty then calls := calls ++ [options[← below options.length]!]
      funcs := { name := n, exported := i != 0 && k < 2, factor, calls } :: funcs
      factor := factor + 3
    files := { draft with funcs } :: files
  pure files

/-- 呼ぶ関数を選んで、取り込む側から順に呼ぶ検査 -/
def randomCase (seed n : Nat) : Program :=
  let (files, s) := randomFiles.run (lcgNext (seed * 1000 + n))
  let main := files.head!
  let names := imported files main ++ main.funcs.map (·.name)
  let picks := ((List.range 8).foldl (init := (([] : List (String × Int)), s)) fun (acc, s) i => let (k, s) := (below names.length).run s; (acc ++ [(names[k]!, (i : Int) + 1)], s)).1
  let values : Option (List Int) := (picks.mapM fun (name, x) => do call files 8 (← resolve files main name) x : StateT Counts Option (List Int)).run' []
  { name := s!"random_{n}", files := files.tail.map fun u => (u.path, (importLines u).map (s!"import {·};") ++ declLines u), imports := importLines main, decls := declLines main
    body := picks.zipIdx.map (fun ((name, x), i) => s!"int v{i} = {name}({x});") ++ [say (" ".intercalate (picks.zipIdx.map fun (_, i) => hole s!"v{i}"))]
    expect := match values with | some vs => [" ".intercalate (vs.map toString)] | none => [] }

def randomCases (level : Level) (seed : Nat) : List Program := (List.range (if level == .full then 80 else 16)).map (randomCase seed ·)

-- どの組も、呼ぶ名前が1つの関数に決まり、値が求まる
#guard (randomCases .full 1).all fun p => !p.expect.isEmpty

end CmVerify.Items.Cm.Call10
