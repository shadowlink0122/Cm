import CmVerify.Gen.Drop.Types

/-!
# 破棄の検査を短く書くための、式と文の略記と、1つの形の検査

`CmVerify/Gen/Drop/Types.lean` の型と関数を使う検査を、1行か2行で書けるようにする。
-/

namespace CmVerify.Gen.Drop.Forms

open CmVerify.Gen
open CmVerify.Spec.Drop
open CmVerify.Gen.Drop.Types

/-! ## 条件、式、文 -/

/-- `n == k` -/
def is (k : Int) : Cond := .same (.var "n") k

/-- `n` から始まる番号のリテラル -/
def lit (t : Ty) (pick : Nat) (n : Int) : Make := .literal t pick (.lit n)

/-- `make_T(n)` を、リテラルの実引数で呼び出す式 -/
def call (t : Ty) (pick : Nat) (n : Int) : Make := made t pick (.lit n)

/-- `moved_T(n)` -/
def viaMove (t : Ty) (pick : Nat) (n : Int) : Make := .call (mover t pick).name [.num (.lit n)]

/-- `sink_T(m);` -/
def sink (t : Ty) (m : Make) : Stmt := .call (sinker t).name [.own m]

/-- `pass_T(m)` -/
def pass (t : Ty) (m : Make) : Make := .call (passer t).name [.own m]

/-- `make_Res(n)` -/
def mk (n : Int) : Make := call res 0 n

/-- `make_Res(n)`（実引数が、リテラルでない式） -/
def mkBy (n : Num) : Make := made res 0 n

/-- `Res{id: n}` -/
def r (n : Int) : Make := lit res 0 n

/-- `Res x = Res{id: n};` -/
def local' (x : String) (n : Int) : Stmt := .bind x res (r n)

/-! ## 1つの形の検査 -/

/-- 1つの形（検査の名前、呼び出しの実引数の組、関数の並び。先頭の関数を呼び出す） -/
structure Form where
  name : String
  calls : List (List Int) := [[]]
  fns : List Fn
  deriving Inhabited

/-- 1つの関数だけの形 -/
def solo (name : String) (body : List Stmt) (calls : List Int := []) (kind : Kind := .unit) : Form :=
  { name, calls := if calls.isEmpty then [[]] else calls.map ([·])
    fns := [{ name, params := if calls.isEmpty then [] else [("n", none)], kind, body }] }

/-- 形から作る検査 -/
def Form.toCase (f : Form) : ExecCase := Gen.Drop.case f.name (f.fns.headD default).name f.calls (f.fns ++ library)

/-- ソースの文字列を置き換えた検査（期待する行は変えない） -/
def Form.rewrite (f : Form) (rules : List (String × String)) (decls : List String := []) : ExecCase := Gen.Drop.rewrite f.toCase rules decls

/-- `Res` と `make_Res` の宣言（生成器が出すものと同じ文字列） -/
def resDecls : List String := Gen.Drop.typeDecls res ++ [Gen.Drop.function library (maker res 0)]

/-- 期待する行を直接書く検査（`lines` は、関数の本体の文） -/
def raw (name : String) (decls : List String) (lines : List String) (expect : List String) : ExecCase :=
  { name
    decls := dedup (resDecls ++ decls) ++ [s!"void {name}() \{\n{"\n".intercalate (Gen.Drop.indent lines)}\n}"]
    body := [s!"{name}();", "println(\"end\");"]
    expect := (expect.map fun l => Line.exact l "本体と破棄の行") ++ [.exact "end" "検査の終わり"] }

/-- 並びを、`n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

end CmVerify.Gen.Drop.Forms
