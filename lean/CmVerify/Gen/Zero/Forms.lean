import CmVerify.Gen.Basic
import CmVerify.Gen.Zero

/-!
# 疑似乱数で作る型

構造体と固定長配列を入れ子にした型を、疑似乱数で作る。
葉（一番内側のフィールドと要素）の型は、`CmVerify/Gen/Zero.lean` の一覧から選ぶ。
-/

namespace CmVerify.Gen.Zero

/-- 型の形 -/
inductive Form where
  | leaf (k : Kind)
  /-- 構造体（名前と、フィールド） -/
  | record (name : String) (fields : List Form)
  /-- 固定長配列 -/
  | many (n : Nat) (elem : Form)
  deriving Inhabited

namespace Form

/-- 型のソース（`T[2][3]` は、`T[2]` を3つ並べた型である） -/
def type : Form → String
  | leaf k => k.type
  | record name _ => name
  | many n e => s!"{e.type}[{n}]"

/-- 使う宣言（内側の構造体を先に置く） -/
partial def decls : Form → List String
  | leaf k => k.helpers
  | record name fs => fs.flatMap decls ++ [s!"struct {name} \{ {" ".intercalate ((List.range fs.length).zip fs |>.map fun (i, f) => s!"{f.type} f{i};")} }"]
  | many _ e => e.decls

/-- 葉の並び（場所の式と、型） -/
partial def leaves (place : String) : Form → List (String × Kind)
  | leaf k => [(place, k)]
  | record _ fs => ((List.range fs.length).zip fs).flatMap fun (i, f) => f.leaves s!"{place}.f{i}"
  | many n e => (List.range n).flatMap fun i => e.leaves s!"{place}[{i}]"

/-- 全ての葉に、ゼロ値と違う値を入れたリテラル -/
partial def source : Form → String
  | leaf k => k.source
  | record name fs => s!"{name} \{ {", ".intercalate ((List.range fs.length).zip fs |>.map fun (i, f) => s!"f{i}: {f.source}")} }"
  | many n e => s!"[{", ".intercalate (List.replicate n e.source)}]"

end Form

/-- 疑似乱数の状態を進めて、`n` 未満の数を取り出す -/
def draw (n : Nat) : StateM Nat Nat := fun s =>
  let s' := lcgNext s
  ((s' >>> 33) % n, s')

/-- 型を1つ作る（`depth` は、あと何段まで入れ子にできるか） -/
partial def form (name : String) (depth : Nat) : StateM Nat Form := do
  let shape ← draw 10
  if depth == 0 || shape < 5 then
    return .leaf (kinds.getD (← draw kinds.length) default)
  if shape < 7 then
    return .many ((← draw 3) + 1) (← form (name ++ "a") (depth - 1))
  let count := (← draw 3) + 1
  let mut fields := []
  for i in List.range count do
    fields := fields ++ [← form s!"{name}{i}" (depth - 1)]
  return .record name fields

/-- 一番外側を構造体にした型（葉が2つから14個のもの） -/
def forms (seed n : Nat) : List Form := Id.run do
  let mut s := seed
  let mut out : List Form := []
  for i in List.range (n * 8) do
    if out.length < n then
      let name := s!"R{i}x"
      let (fields, s') := (do
        let count := (← draw 4) + 2
        let mut fs := []
        for j in List.range count do
          fs := fs ++ [← form s!"{name}{j}" 2]
        return fs : StateM Nat (List Form)).run s
      s := s'
      let f := Form.record name fields
      let size := (f.leaves "").length
      if size ≤ 14 then
        out := out ++ [f]
  return out

/-- 葉の値を、1つの文字列にする式 -/
def textOf (leaves : List (String × Kind)) : String := " + \" \" + ".intercalate (leaves.map fun (p, k) => s!"{k.text}({p})")

-- 頼んだ数の型ができ、どの型も、葉を2個から14個持つ
#guard (forms 1 20).length == 20 && (forms 1 20).all fun f => (f.leaves "v").length ≥ 2 && (f.leaves "v").length ≤ 14

end CmVerify.Gen.Zero
