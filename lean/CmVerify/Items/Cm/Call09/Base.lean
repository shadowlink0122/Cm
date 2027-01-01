import CmVerify.Item
import CmVerify.Spec.Scope.Test

/-!
# CM-CALL-09 の検査を作る部品

- 型を宣言する場所（`Site`。名前空間、構造体の中、enumの中と、その入れ子）と、その場所に宣言を置いたCmのソース
- 使う側の文（`Use`）を、外から完全に修飾した名前で書く形と、同じ名前空間の中で修飾しない名前で書く形の両方にする関数

1つのプログラムに多くの検査をまとめるので、宣言の名前には、検査ごとに違う末尾（`id`）を付ける。
-/

namespace CmVerify.Items.Cm.Call09

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Scope

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 1行を出力する文（`text` は、補間を含むCmの文字列の中身） -/
def say (text : String) : String := "println(\"" ++ text ++ "\");"

/-- 波括弧で囲んだまとまり（名前空間、関数、`impl`、型の宣言） -/
def block (head : String) (body : List String) : String :=
  "\n".intercalate ([head ++ " {"] ++ (body.flatMap (·.splitOn "\n")).map ("    " ++ ·) ++ ["}"])

/-- 期待する行を並べる -/
def lines (ls : List String) : List Line := ls.map (Line.exact ·)

/-- `n` 個ずつのまとまりに分ける -/
partial def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch := go 1 cs
where
  go (i : Nat) (cs : List ExecCase) : List Batch := if cs.isEmpty then [] else { name := s!"{name}-{i}", cases := cs.take n } :: go (i + 1) (cs.drop n)

/-! ## 宣言する場所 -/

/-- 型を囲む型の種類 -/
inductive Shell where
  | struct | enum
  deriving BEq, Repr, Inhabited

/-- 型を宣言する場所と、使う側を書く場所 -/
structure Site where
  tag : String
  /-- 囲む名前空間の深さ -/
  spaces : Nat := 0
  /-- その中で、型を囲む型（外側から） -/
  shells : List Shell := []
  /-- 使う側を、同じ名前空間の中に、名前空間を付けない名前で書くか -/
  inside : Bool := false
  deriving Inhabited

namespace Site

/-- 囲む名前空間の名前 -/
def spaceNames (s : Site) (id : String) : List String := (["area", "zone"].take s.spaces).map (· ++ id)

/-- 囲む型の名前 -/
def shellNames (s : Site) (id : String) : List String := (["Outer", "Middle"].take s.shells.length).map (· ++ id)

/-- 宣言の正準の名前（`name` は、宣言する型の名前） -/
def path (s : Site) (id name : String) : Path := s.spaceNames id ++ s.shellNames id ++ [name]

/-- 使う側を書く場所の有効範囲 -/
def from' (s : Site) (id : String) : Path := if s.inside then s.spaceNames id else []

/-- 使う側が書く名前 -/
def written (s : Site) (id name : String) : Path := if s.inside then s.shellNames id ++ [name] else s.path id name

/-- 囲む型の宣言（enumの値のスロットは、ネストした宣言を数えない） -/
def wrap : List (Shell × String) → String → String
  | [], d => d
  | (.struct, n) :: rest, d => block s!"struct {n}" [wrap rest d, "int tail;"]
  | (.enum, n) :: rest, d => block s!"enum {n}" [wrap rest d ++ ",", "LEFT = 5,", "RIGHT"]

/-- 宣言 `decl` をこの場所に置き、`impls` を同じ名前空間に、`users` を使う側の場所に置いた、トップレベルの宣言 -/
def place (s : Site) (id decl : String) (impls users : List String) : List String :=
  let own := [wrap (s.shells.zip (s.shellNames id)) decl] ++ impls ++ (if s.inside then users else [])
  let decls := (s.spaceNames id).foldr (fun n ds => [block s!"namespace {n}" ds]) own
  decls ++ (if s.inside then [] else users)

/-- 使う側の関数を、検査の本体から呼ぶときの名前 -/
def entry (s : Site) (id name : String) : String := Path.text (s.from' id ++ [name])

/-- 宣言の木（`name` の宣言だけを持つ） -/
def tree (s : Site) (id name : String) : Table String :=
  let own := (s.shellNames id).foldr (fun n d => Decl.type n n [d]) (Decl.type name "target" [])
  Decl.tables [] [(s.spaceNames id).foldr (fun n d => Decl.space n [d]) own]

/-- 使う側の名前が、2つの読み方のどちらでも、宣言した型を指すか -/
def resolves (s : Site) (id name : String) : Bool :=
  settled (s.tree id name) (s.from' id) (s.written id name) && resolve (s.tree id name) (s.from' id) (s.written id name) == some "target"

end Site

/-- 使う側の宣言、文、出力 -/
structure Parts where
  /-- 使う側の場所に置く宣言 -/
  helpers : List String := []
  body : List String
  out : List String
  deriving Inhabited

/-- 場所 `s` に `decl` を置いて使う検査（`impls` は `impl` などの、型と同じ名前空間に置く宣言） -/
def siteCase (s : Site) (name id decl : String) (impls : List String) (p : Parts) : ExecCase :=
  { name := s!"{name}_{s.tag}", decls := s.place id decl impls (p.helpers ++ [block s!"void go{id}()" p.body]), body := [s.entry id s!"go{id}" ++ "();"], expect := lines p.out }

end CmVerify.Items.Cm.Call09
