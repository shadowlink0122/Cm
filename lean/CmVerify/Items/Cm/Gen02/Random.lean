import CmVerify.Items.Cm.Gen02.Methods

/-!
# CM-GEN-02 の、擬似乱数で作るジェネリック構造体の検査

検査ごとに、ジェネリック構造体を1つ作り、2通りの型引数で特殊化する。

- 型パラメータは1つから3つで、フィールドは2つから6つである。フィールドの型は、型パラメータか、決まった型である
- メソッドは、フィールドごとの読み書き、同じ型のフィールドの入れ替え、複製、一部のフィールドの写し、全てのフィールドを受け取る静的メソッドである
- 操作は、2つの変数と、固定長配列の2つの要素への、フィールドの代入、メソッドの呼び出し、構造体の代入である

操作のたびに、変えた値の全てのフィールドを出力する。
期待する値は、`Spec/GenericStruct.lean` の `Obj` で求める。
-/

namespace CmVerify.Items.Cm.Gen02

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.GenericStruct (Template)
open Build

namespace Random

/-- 乱数と、組み立て中のプログラム -/
abbrev Gen := StateT Nat Build

/-- `0` 以上 `n` 未満の乱数 -/
def below (n : Nat) : Gen Nat := modifyGet fun s => let s' := lcgNext s; (s' / 2 ^ 24 % n, s')

def pickFrom {α : Type} [Inhabited α] (xs : List α) : Gen α := return xs[← below xs.length]!

/-! ## ひな形 -/

/-- 型引数にする型（ユニオンとスライスは、特殊化を要素や戻り値に使う形が正しく動かないので、入れない） -/
def pool : List Kind := [
  tiny, utiny, short, ushort, int, uint, long, ulong, bool, char, float, double, text, record "li" [long, int], record "l3" [long, ulong, long], record "t1" [tiny],
  record "mix" [tiny, double, short, float, long, bool], tone, shape ]

/-- フィールドの、決まった型 -/
def fixed : List Kind := [tiny, short, int, long, text, double, bool]

/-- フィールドの型（型パラメータの番号か、決まった型） -/
inductive Slot where
  | param (i : Nat)
  | fixed (k : Kind)
  deriving Inhabited

structure Shape where
  name : String
  params : List String
  slots : List Slot
  deriving Inhabited

namespace Shape

def paramOf (s : Shape) (i : Nat) : String := s.params.getD i "?"

/-- フィールド `j` の型の、宣言での書き方 -/
def typeOf (s : Shape) : Slot → String
  | .param i => s.paramOf i
  | .fixed k => k.ty

def self (s : Shape) : String := s!"{s.name}<{", ".intercalate s.params}>"

/-- 同じ型パラメータを持つ、フィールドの番号の組 -/
def twins (s : Shape) : List (Nat × Nat) :=
  let ids := s.slots.zipIdx.filterMap fun (t, j) => match t with | .param i => some (i, j) | .fixed _ => none
  ids.flatMap fun (i, a) => (ids.filter fun (i', b) => i == i' && a < b).map fun (_, b) => (a, b)

/-- `Spec/GenericStruct.lean` のひな形 -/
def form (s : Shape) : Template :=
  { name := s.name, params := s.params, fields := s.slots.zipIdx.map fun (t, j) => (s!"f{j}", match t with | .param i => .param (s.paramOf i) | .fixed k => k.spec) }

/-- 構造体と、メソッドの宣言 -/
def decls (s : Shape) : List String :=
  let fields := s.slots.zipIdx.map fun (t, j) => (s.typeOf t, j)
  [ source s.form,
    fn s!"impl<{", ".intercalate s.params}> {s.self}" (
      fields.flatMap (fun (t, j) => [s!"{t} get{j}() \{ return self.f{j}; }", s!"void set{j}({t} v) \{ self.f{j} = v; }"]) ++
      (s.twins.map fun (a, b) => s!"void swap{a}x{b}() \{ {s.typeOf (s.slots[a]!)} t = self.f{a}; self.f{a} = self.f{b}; self.f{b} = t; }") ++
      [ s!"{s.self} doubled() \{ {s.self} c; " ++ " ".intercalate (fields.map fun (_, j) => s!"c.f{j} = self.f{j};") ++ " return c; }",
        s!"void half({s.self} o) \{ " ++ " ".intercalate ((fields.filter (·.2 % 2 == 0)).map fun (_, j) => s!"self.f{j} = o.f{j};") ++ " }",
        s!"static {s.self} make(" ++ ", ".intercalate (fields.map fun (t, j) => s!"{t} p{j}") ++ s!") \{ {s.self} c; " ++ " ".intercalate (fields.map fun (_, j) => s!"c.f{j} = p{j};") ++ " return c; }" ]) ]

end Shape

def shape (n : Nat) : Gen Shape := do
  let count := 1 + (← below 3)
  let size := max count (2 + (← below 5))
  let names ← pickFrom [["A", "B", "C"], ["T", "U", "V"], ["X", "Y", "Z"]]
  -- 初めの `count` 個のフィールドで、全ての型パラメータを使い、残りは、型パラメータと決まった型を混ぜる
  let mut slots : List Slot := []
  for j in List.range size do
    if j < count then slots := slots ++ [.param j]
    else if (← below 2) == 0 then slots := slots ++ [.param (← below count)]
    else slots := slots ++ [.fixed (← pickFrom fixed)]
  let turn ← below size
  return { name := s!"Rnd{n}", params := names.take count, slots := slots.drop turn ++ slots.take turn }

/-! ## 操作 -/

/-- 型 `k` の値の番号と、その式（番号で決まる値を、実行時の関数か、リテラルで書く） -/
def valueOf (k : Kind) : Gen (Nat × String) := do
  if (← below 2) == 0 then
    let n := if (← below 2) == 0 then k.picks.1 else k.picks.2
    return (n, k.run n)
  let n := (if k.picks.1 ≥ 5 then 5 else 0) + (← below 5)
  return (n, k.lit n)

/-- 操作の対象（`Obj` の名前と、式） -/
def places : List (String × String) := [("x", "x"), ("y", "y"), ("r[0]", "r[0]"), ("r[1]", "r[i]")]

def step (sh : Shape) (s : Special) : Gen Unit := do
  let (x, at_) ← pickFrom places
  let (y, from_) ← pickFrom places
  let j ← below s.fields.length
  let (f, k) := s.fields[j]!
  let old ← object x
  let src ← object y
  match ← below 8 with
  | 0 | 1 =>
    let (n, e) ← valueOf k
    emit [s!"{at_}.{f} = {e};"]
    store x (old.set f (some n))
  | 2 | 3 =>
    let (n, e) ← valueOf k
    emit [s!"{at_}.set{j}({e});"]
    store x (old.set f (some n))
  | 4 =>
    match sh.twins with
    | [] => emit [s!"{at_} = {from_};"]; store x src
    | ts =>
      let (a, b) ← pickFrom ts
      let (fa, fb) := (s!"f{a}", s!"f{b}")
      emit [s!"{at_}.swap{a}x{b}();"]
      store x ((old.set fa ((old.get fb).getD none)).set fb ((old.get fa).getD none))
  | 5 => emit [s!"{at_} = {from_}.doubled();"]; store x src
  | 6 =>
    emit [s!"{at_}.half({from_});"]
    store x (old.map fun (g, v) => if (s.fields.findIdx (·.1 == g)) % 2 == 0 then (g, (src.get g).getD none) else (g, v))
  | _ =>
    let vs ← s.fields.mapM fun (_, k) => valueOf k
    emit [s!"{at_} = {s.ty}::make({", ".intercalate (vs.map (·.2))});"]
    store x ((s.fields.zip vs).map fun ((g, _), n, _) => (g, some n))
  display s x (at_ ++ ".")

/-- 1つの特殊化の、変数の宣言と操作 -/
def session (sh : Shape) (s : Special) (steps : Nat) : Gen Unit := do
  emit ["{", s!"{s.ty} x;", s!"{s.ty} y;", s!"{s.ty}[2] r;", "int i = 1;"]
  for (p, _) in places do store p (blank s)
  for _ in List.range steps do step sh s
  for (p, at_) in places do display s p (at_ ++ ".")
  let j ← below s.fields.length
  let (f, k) := s.fields[j]!
  emit [s!"{k.ty} last = y.get{j}();"]
  value k (((← object "y").get f).getD none) "last"
  emit [say (hole ("__sizeof__(" ++ s.ty ++ ")")), "}"]
  expect (toString s.size)

/-- `n` 番目の検査 -/
def case (seed n : Nat) : ExecCase :=
  let build : Gen (List Kind) := do
    let sh ← shape n
    let args ← sh.params.mapM fun _ => pickFrom pool
    let others ← sh.params.mapM fun _ => pickFrom pool
    session sh (special sh.form (args.map plain)) 7
    session sh (special sh.form (others.map plain)) 5
    return args ++ others ++ sh.slots.filterMap fun t => match t with | .fixed k => some k | .param _ => none
  let start := lcgNext (seed * 1000003 + n * 7919 + 17)
  let ((ks, _), w) := (build.run start).run {}
  let sh := ((shape n).run start).run {} |>.1.1
  written s!"random_{n}" (dedup (ks.flatMap (·.decls)) ++ sh.decls) w.src w.out

def cases (seed count : Nat) : List ExecCase := (List.range count).map (case seed ·)

end Random

end CmVerify.Items.Cm.Gen02
