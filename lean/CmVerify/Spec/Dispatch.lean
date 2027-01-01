import CmVerify.Spec.Upcast
import CmVerify.Witness

/-!
# インターフェースを通した動的な呼び出しの意味論

- メソッドの実装は、`self` の値と引数から、戻り値と、終わったときの `self` の値を決める関数（`Method`）で表す
- `impl 型 for インターフェース` の本体（`Impl`）は、メソッドの名前と実装の組を、書いた順に持つ
- インターフェース値は、`CmVerify/Spec/Upcast.lean` の `Value`（`data` が指すセルの番号と、`vtable` が表す型とインターフェースの組）である
- インターフェース値を通した呼び出し（`invoke`）は、`vtable` の型の実装を選び、`data` が指すセルの値を `self` にして動かし、終わったときの `self` の値を、そのセルへ書く

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/types/interfaces.md` の「インターフェース値」
  - 「インターフェース型を通したメソッド呼び出しは、実行時に元の構造体の実装へ振り分けられます（動的ディスパッチ）。」
- `docs/tutorials/ja/types/interfaces.md` の「self の扱い」
  - `self` は、対象となる構造体へのポインタとして扱われ、「`self.field` でフィールドにアクセスしたり、値を変更したりすることができます。」
- `docs/design/CANONICAL_SPEC.md` の10.18節
  - 「インターフェース値は、ペイロードを指す`data`とメソッド表`vtable`の組である。」
  - 値からの変換は複製を包み、ポインタからの変換は元の記憶域を指し、インターフェース値のコピーは `data` を共有する（`CmVerify/Spec/Upcast.lean` が定めている）
- `docs/design/CANONICAL_SPEC.md` の4.2節
  - `impl` は、「インターフェースが宣言する全てのメソッドと全ての演算子を、宣言と同じシグネチャで実装しなければならない。」
  - 「インターフェースに無い追加のメソッド（`private` のヘルパーを含む）は実装してよい」
- `docs/architecture/interface/dynamic-dispatch.md` の「vtable生成」と「ディスパッチのコード生成」
  - メソッドの表は、インターフェースの宣言のメソッドの順に、実装の関数を並べたものである
  - 呼び出しは、宣言の中のメソッドの位置で、表の要素を選ぶ
-/

namespace CmVerify.Spec.Dispatch

open Upcast (Table State)

/-- メソッドの実装（`self` の値と引数から、戻り値と、終わったときの `self` の値を決める） -/
abbrev Method (σ α β : Type) := σ → α → β × σ

/-- `self` を書き換えないメソッド -/
def reads (f : σ → α → β) : Method σ α β := fun s a => (f s a, s)

/-- `impl 型 for インターフェース` の本体 -/
structure Impl (σ α β : Type) where
  /-- 実装する型とインターフェースの名前 -/
  table : Table
  /-- メソッドの名前と実装（書いた順） -/
  methods : List (String × Method σ α β)

/-- インターフェースの宣言 -/
structure Interface where
  name : String
  /-- メソッドの名前（宣言の順） -/
  methods : List String

/-- 名前の同じメソッドの実装 -/
def Impl.method (m : Impl σ α β) (name : String) : Option (Method σ α β) := m.methods.lookup name

/-- 実装が、宣言の全てのメソッドを持つかどうか（宣言に無いメソッドを持ってもよい） -/
def Impl.conforms (m : Impl σ α β) (i : Interface) : Bool := m.table.iface == i.name && i.methods.all fun n => (m.method n).isSome

/-- 型とインターフェースと、メソッドの名前で決まる実装 -/
def select (impls : List (Impl σ α β)) (t : Table) (name : String) : Option (Method σ α β) :=
  (impls.find? (·.table == t)).bind (·.method name)

/-- メソッドの表（宣言の順に、名前の同じ実装を並べる） -/
def Impl.slots (m : Impl σ α β) (i : Interface) : List (Option (Method σ α β)) := i.methods.map m.method

/-- インターフェース値を通した呼び出しの、戻り値と、呼び出しの後の状態（実装が無いか、値が無ければ `none`） -/
def invoke (impls : List (Impl σ α β)) (s : State σ) (value : Nat) (name : String) (arg : α) : Option (β × State σ) :=
  match Upcast.tableOf s value, Upcast.view s value with
  | some t, some self =>
    (select impls t name).map fun m =>
      let (result, after) := m self arg
      (result, Upcast.call s value fun _ => after)
  | _, _ => none

/-- 具象の変数に対する呼び出し（型の実装が、静的に決まる） -/
def direct (impls : List (Impl σ α β)) (s : State σ) (cell : Nat) (t : Table) (name : String) (arg : α) : Option (β × State σ) :=
  match s.cells[cell]? with
  | some self =>
    (select impls t name).map fun m =>
      let (result, after) := m self arg
      (result, Upcast.write s cell fun _ => after)
  | none => none

/-- 検査の文 -/
inductive Op (σ α : Type) where
  /-- 宣言、変換、コピー、代入 -/
  | step (s : Upcast.Step σ)
  /-- インターフェース値を通した呼び出し -/
  | invoke (value : Nat) (name : String) (arg : α)
  /-- 具象の変数に対する呼び出し -/
  | direct (cell : Nat) (t : Table) (name : String) (arg : α)

/-- 文を順に行った、呼び出しの戻り値の並びと、最後の状態 -/
def run (impls : List (Impl σ α β)) (s : State σ) : List (Op σ α) → Option (List β × State σ)
  | [] => some ([], s)
  | .step u :: rest => run impls (Upcast.step s u) rest
  | .invoke value name arg :: rest => do
    let (r, s') ← invoke impls s value name arg
    let (rs, last) ← run impls s' rest
    some (r :: rs, last)
  | .direct cell t name arg :: rest => do
    let (r, s') ← direct impls s cell t name arg
    let (rs, last) ← run impls s' rest
    some (r :: rs, last)

/-! ## 性質 -/

/-- 宣言の `k` 番目のメソッドを、表の `k` 番目の要素で呼ぶことは、名前で選ぶことと同じである -/
theorem slots_get (m : Impl σ α β) (i : Interface) (k : Nat) (name : String) (h : i.methods[k]? = some name) :
    (m.slots i)[k]? = some (m.method name) := by
  simp [Impl.slots, h]

witness slots_get (⟨⟨"T", "I"⟩, [("f", fun (s a : Nat) => (s + a, s))]⟩ : Impl Nat Nat Nat) ⟨"I", ["f"]⟩ 0 "f" rfl

/-- 宣言の全てのメソッドを実装していれば、表に空きは無い -/
theorem slots_full (m : Impl σ α β) (i : Interface) (h : m.conforms i = true) : (m.slots i).all Option.isSome = true := by
  simp only [Impl.conforms, Bool.and_eq_true] at h
  simpa [Impl.slots] using h.2

witness slots_full (⟨⟨"T", "I"⟩, [("f", fun (s a : Nat) => (s + a, s))]⟩ : Impl Nat Nat Nat) ⟨"I", ["f"]⟩ (by decide)

/-- 名前が重ならなければ、並べ替えても、名前で選ぶ実装は変わらない -/
theorem lookup_perm {xs ys : List (String × γ)} (p : xs.Perm ys) (d : (xs.map (·.1)).Nodup) (name : String) :
    xs.lookup name = ys.lookup name := by
  induction p with
  | nil => rfl
  | cons x _ ih =>
    simp only [List.map_cons, List.nodup_cons] at d
    rw [List.lookup_cons, List.lookup_cons, ih d.2]
  | swap x y l =>
    obtain ⟨k, v⟩ := x
    obtain ⟨k', v'⟩ := y
    simp only [List.map_cons, List.nodup_cons, List.mem_cons, not_or] at d
    simp only [List.lookup_cons]
    split <;> split <;> simp_all
  | trans p _ ih ih' => rw [ih d, ih' ((p.map (·.1)).nodup_iff.mp d)]

witness lookup_perm (xs := [("a", 1)]) (ys := [("a", 1)]) (List.Perm.refl _) (by simp) "a"

/-- メソッドを書く順番は、メソッドの表を変えない -/
theorem slots_order (t : Table) (i : Interface) {xs ys : List (String × Method σ α β)} (p : xs.Perm ys) (d : (xs.map (·.1)).Nodup) :
    ({ table := t, methods := xs } : Impl σ α β).slots i = ({ table := t, methods := ys } : Impl σ α β).slots i := by
  exact List.map_congr_left fun name _ => lookup_perm p d name

witness slots_order (σ := Nat) (α := Nat) (β := Nat) ⟨"T", "I"⟩ ⟨"I", ["f"]⟩ (xs := [("f", fun s a => (s + a, s))])
  (ys := [("f", fun s a => (s + a, s))]) (List.Perm.refl _) (by simp)

/-- 値から変換したインターフェース値を通した呼び出しは、変換元の型の実装を、変換元と同じ値の `self` で動かし、変換元を変えない -/
theorem invoke_upcastValue (impls : List (Impl σ α β)) (s : State σ) (cell : Nat) (t : Table) (v : σ) (m : Method σ α β) (name : String) (arg : α)
    (hv : s.cells[cell]? = some v) (hm : select impls t name = some m) :
    ∃ after, invoke impls (Upcast.upcastValue s cell t) s.values.length name arg = some ((m v arg).1, after) ∧ after.cells[cell]? = some v := by
  refine ⟨_, ?_, Upcast.call_upcastValue_keeps_source s cell t (fun _ => (m v arg).2) v hv⟩
  simp [invoke, Upcast.tableOf_upcastValue s cell t v hv, Upcast.view_upcastValue s cell t v hv, hm]

witness invoke_upcastValue [(⟨⟨"T", "I"⟩, [("f", fun (s a : Nat) => (s + a, s))]⟩ : Impl Nat Nat Nat)] ⟨[5], []⟩ 0 ⟨"T", "I"⟩ 5
  (fun s a => (s + a, s)) "f" 1 rfl rfl

/-- ポインタから変換したインターフェース値を通した呼び出しは、変換元の型の実装を動かし、終わったときの `self` の値を、変換元へ書く -/
theorem invoke_upcastPointer (impls : List (Impl σ α β)) (s : State σ) (cell : Nat) (t : Table) (v : σ) (m : Method σ α β) (name : String) (arg : α)
    (hv : s.cells[cell]? = some v) (hm : select impls t name = some m) :
    ∃ after, invoke impls (Upcast.upcastPointer s cell t) s.values.length name arg = some ((m v arg).1, after) ∧ after.cells[cell]? = some (m v arg).2 := by
  refine ⟨_, ?_, by rw [Upcast.call_upcastPointer_reaches_source s cell t (fun _ => (m v arg).2), hv]; rfl⟩
  simp [invoke, Upcast.tableOf_upcastPointer, Upcast.view_upcastPointer, hv, hm]

witness invoke_upcastPointer [(⟨⟨"T", "I"⟩, [("f", fun (s a : Nat) => (s + a, s))]⟩ : Impl Nat Nat Nat)] ⟨[5], []⟩ 0 ⟨"T", "I"⟩ 5
  (fun s a => (s + a, s)) "f" 1 rfl rfl

/-- コピーしたインターフェース値を通した呼び出しは、コピー元を通した呼び出しと、戻り値も、呼び出しの後の状態も同じである -/
theorem invoke_copy (impls : List (Impl σ α β)) (s : State σ) (value : Nat) (name : String) (arg : α) (v : Upcast.Value) (h : s.values[value]? = some v) :
    invoke impls (Upcast.copy s value) s.values.length name arg = invoke impls (Upcast.copy s value) value name arg := by
  have hlt : value < s.values.length := (List.getElem?_eq_some_iff.mp h).1
  have hs : (Upcast.copy s value).values[value]? = some v := by simp [Upcast.copy, h, List.getElem?_append_left hlt]
  have hn := Upcast.getElem?_copy s value v h
  have hc := fun f => Upcast.call_copy s value f v h
  simp only [invoke, Upcast.tableOf, Upcast.view, hs, hn, hc]

witness invoke_copy [(⟨⟨"T", "I"⟩, [("f", fun (s a : Nat) => (s + a, s))]⟩ : Impl Nat Nat Nat)] ⟨[5], [⟨0, ⟨"T", "I"⟩⟩]⟩ 0 "f" 1
  ⟨0, ⟨"T", "I"⟩⟩ rfl

end CmVerify.Spec.Dispatch
