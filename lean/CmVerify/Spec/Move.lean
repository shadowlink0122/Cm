import CmVerify.Spec.Drop
import CmVerify.Witness

/-!
# `move` の規則

`move` した変数の使い方（コンパイルエラーになる使い方）と、`move` した場所に残る値を定める。

- 使い方の規則は、1つの変数 `x` への操作の並びについて定める
  - 並びを検査する関数 `checkAll` と、並びを実行する関数 `runAll` を分けて書く
  - 検査が受理した並びは、`move` した変数を読まずに最後まで実行できること（`sound`）を証明した
- 場所に残る値は、`CmVerify/Spec/Drop.lean` の `take` について、次の2つを証明した
  - 変数の全体を取り出すと、その変数は読めない（`take_whole`）
  - 一部を取り出すと、その場所にゼロ値が残り、変数の中にある、デストラクタを持つ値の数は変わらない（`take_part`）

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/types/ownership.md`
  - 「所有権とは」: `move` の後、元の変数は使えない
  - 「moveキーワードの使用」: `move` した変数への再代入も禁止する
  - 「ループ内moveの制限」: ループの外で宣言した変数を、ループの中で `move` できない（本体の中で宣言した変数は、`move` できる）
  - 「deferが参照する変数のmove」: 登録済みの `defer` が参照する変数は、その `defer` を登録したブロックを抜けるまで `move` できない
  - 「借用の制限」: アドレスを取った変数は、`move` も代入もできない
  - 「moveで取り出した場所とmatchの束縛」: フィールドと固定長配列の要素から取り出すと、取り出した場所にゼロ値が残る
- `docs/design/CANONICAL_SPEC.md` の10.5節: `defer` の本体は、ブロックを抜けるときに実行する

仕様に明記が無く、次のように決めた（人が確認する点）。

- 分岐の中で `move` した変数は、分岐の後では使えない（分岐を通った経路では、`move` した変数の使用になる）
- 分岐の中で `move` しただけで、その後で使わないプログラムは、受理する
-/

namespace CmVerify.Spec.Move

/-! ## 操作の並びと、使い方の規則 -/

/-- 変数 `x` への操作 -/
inductive Op where
  /-- 値を読む -/
  | use
  /-- 番号 `k` の値を代入する -/
  | assign (k : Nat)
  /-- 別の変数へ `move` する -/
  | move
  /-- アドレスを取る -/
  | borrow
  /-- `x` を読む `defer` を登録する -/
  | defer
  /-- その場で宣言した別の変数を `move` する -/
  | fresh
  /-- ブロック `{ … }` -/
  | block (body : List Op)
  /-- `else` の無い `if` -/
  | branch (body : List Op)
  /-- 本体を2回繰り返すループ -/
  | loop (body : List Op)
  deriving Repr, Inhabited

/-- 規則の違反 -/
inductive Fault where
  /-- `move` した変数の使用 -/
  | used
  /-- `move` した変数への代入 -/
  | assigned
  /-- 借用している変数の `move` -/
  | borrowed
  /-- 借用している変数への代入 -/
  | changed
  /-- ループの外の変数の、ループの中での `move` -/
  | looped
  /-- 登録済みの `defer` が参照する変数の `move` -/
  | deferred
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 検査の途中の、`x` の状態 -/
structure State where
  moved : Bool := false
  /-- アドレスを取った後、そのブロックの中かどうか -/
  held : Bool := false
  /-- `x` を読む `defer` が、実行を待っているかどうか -/
  pending : Bool := false
  /-- ループの中かどうか（`x` は、ループの外で宣言してある） -/
  looping : Bool := false
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 条件が成り立つときの違反 -/
def broken (b : Bool) (f : Fault) : List Fault := if b then [f] else []

/-- `x` を読む操作の違反 -/
def readFaults (s : State) : List Fault := broken s.moved .used

/-- 代入の違反 -/
def assignFaults (s : State) : List Fault := broken s.moved .assigned ++ broken s.held .changed

/-- `move` の違反（2つ以上の規則に反することがある） -/
def moveFaults (s : State) : List Fault := broken s.moved .used ++ broken s.held .borrowed ++ broken s.looping .looped ++ broken s.pending .deferred

/-- 違反が無ければ、次の状態へ進む -/
def step (faults : List Fault) (next : State) : Except (List Fault) State := if faults.isEmpty then .ok next else .error faults

mutual

/-- 1つの操作を検査する -/
def Op.check (s : State) : Op → Except (List Fault) State
  | .use => step (readFaults s) s
  | .assign _ => step (assignFaults s) s
  | .move => step (moveFaults s) { s with moved := true }
  | .borrow => step (readFaults s) { s with held := true }
  | .defer => step (readFaults s) { s with pending := true }
  | .fresh => .ok s
  | .block body | .branch body =>
    match checkAll s body with
    | .ok s' => .ok { s' with held := s.held, pending := s.pending }
    | .error f => .error f
  | .loop body =>
    match checkAll { s with looping := true } body with
    | .ok s' => .ok { s' with held := s.held, pending := s.pending, looping := s.looping }
    | .error f => .error f

/-- 操作の並びを、順に検査する -/
def checkAll (s : State) : List Op → Except (List Fault) State
  | [] => .ok s
  | op :: rest =>
    match op.check s with
    | .ok s' => checkAll s' rest
    | .error f => .error f

end

/-! ## 受理した並びの実行 -/

/-- 実行の途中の状態 -/
structure Run where
  /-- `x` の値の番号（`move` した後は `none`） -/
  value : Option Nat
  /-- 分岐を通るかどうか -/
  taken : Bool := true
  /-- 標準出力の行（操作を表す文字と、値の番号の組。後に出したものが先頭） -/
  out : List (String × Nat) := []
  deriving Repr, Inhabited

/-- `x` の値を読んで出力する（`move` した後なら、実行できない） -/
def Run.read (r : Run) (mark : String) : Option Run :=
  match r.value with
  | some v => some { r with out := (mark, v) :: r.out }
  | none => none

/-- ブロックを抜けるときに、登録した `defer`（`n` 個）を実行する -/
def finish (r : Run) : Nat → Option Run
  | 0 => some r
  | n + 1 =>
    match r.read "d" with
    | some r => finish r n
    | none => none

mutual

/-- 1つの操作を実行する（`pending` は、今のブロックで登録した `defer` の数） -/
def Op.run (r : Run) (pending : Nat) : Op → Option (Run × Nat)
  | .use => (r.read "u").map (·, pending)
  | .assign k =>
    match r.value with
    | some _ => some ({ r with value := some k }, pending)
    | none => none
  | .move => (r.read "m").map fun r => ({ r with value := none }, pending)
  | .borrow => (r.read "b").map (·, pending)
  | .defer =>
    match r.value with
    | some _ => some (r, pending + 1)
    | none => none
  | .fresh => some ({ r with out := ("f", 0) :: r.out }, pending)
  | .block body => (inBlock r body).map (·, pending)
  | .branch body => if r.taken then (inBlock r body).map (·, pending) else some (r, pending)
  | .loop body =>
    match inBlock r body with
    | some r => (inBlock r body).map (·, pending)
    | none => none

/-- ブロックの中で、操作の並びと、登録した `defer` を実行する -/
def inBlock (r : Run) (body : List Op) : Option Run :=
  match runAll r 0 body with
  | some (r, n) => finish r n
  | none => none

/-- 操作の並びを、順に実行する -/
def runAll (r : Run) (pending : Nat) : List Op → Option (Run × Nat)
  | [] => some (r, pending)
  | op :: rest =>
    match op.run r pending with
    | some (r, pending) => runAll r pending rest
    | none => none

end

/-- 関数の本体としての検査（受理するときは、空の並び） -/
def faults (body : List Op) : List Fault :=
  match checkAll {} body with
  | .ok _ => []
  | .error fs => fs

/-- 関数の本体としての実行（`x` は、最初に番号 `0` の値を持つ。`move` した変数を読むなら `none`） -/
def output (taken : Bool) (body : List Op) : Option (List (String × Nat)) :=
  (inBlock { value := some 0, taken } body).map (·.out.reverse)

/-! ## 受理した並びは、`move` した変数を読まない -/

/-- 検査の状態と、実行の状態が合っていること -/
def Fits (s : State) (r : Run) (n : Nat) : Prop :=
  (s.moved = false → r.value.isSome = true) ∧ (0 < n → s.pending = true ∧ s.moved = false)

theorem read_some (r : Run) (mark : String) (h : r.value.isSome = true) : ∃ r', r.read mark = some r' ∧ r'.value = r.value ∧ r'.taken = r.taken := by
  obtain ⟨v, hv⟩ := Option.isSome_iff_exists.mp h
  exact ⟨{ r with out := (mark, v) :: r.out }, by simp only [Run.read, hv], rfl, rfl⟩

witness read_some ⟨some 0, true, []⟩ "u" rfl

theorem finish_some (r : Run) (n : Nat) (h : 0 < n → r.value.isSome = true) : ∃ r', finish r n = some r' ∧ r'.value = r.value := by
  induction n generalizing r with
  | zero => exact ⟨r, rfl, rfl⟩
  | succ n ih =>
    obtain ⟨r1, h1, h2, _⟩ := read_some r "d" (h (Nat.succ_pos n))
    obtain ⟨r2, h3, h4⟩ := ih r1 (fun _ => h2 ▸ h (Nat.succ_pos n))
    exact ⟨r2, by simp only [finish, h1, h3], h4.trans h2⟩

witness finish_some ⟨some 0, true, []⟩ 1 (fun _ => rfl)

theorem step_ok {fs : List Fault} {next s : State} (h : step fs next = .ok s) : fs = [] ∧ s = next := by
  unfold step at h
  split at h
  · next he => exact ⟨List.isEmpty_iff.mp he, (Except.ok.inj h).symm⟩
  · cases h

witness step_ok (fs := []) (next := {}) rfl

theorem broken_nil {b : Bool} {f : Fault} (h : broken b f = []) : b = false := by
  cases b
  · rfl
  · cases h

witness broken_nil (b := false) (f := .used) rfl

/-- 並びを実行できれば、ブロックの本体としても、最後まで実行できる -/
theorem inBlock_some {s : State} {r r1 : Run} {n1 : Nat} {body : List Op} (h : runAll r 0 body = some (r1, n1)) (hf : Fits s r1 n1) :
    ∃ r2, inBlock r body = some r2 ∧ (s.moved = false → r2.value.isSome = true) := by
  obtain ⟨r2, h2, h3⟩ := finish_some r1 n1 (fun hn => hf.1 (hf.2 hn).2)
  exact ⟨r2, by simp only [inBlock, h, h2], fun hm => h3 ▸ hf.1 hm⟩

witness inBlock_some (s := {}) (r := ⟨some 0, true, []⟩) (r1 := ⟨some 0, true, []⟩) (n1 := 0) (body := []) (by simp [runAll])
  (And.intro (fun _ => rfl) (fun h => absurd h (Nat.lt_irrefl 0)))

theorem fits_zero {s : State} {r : Run} (h : s.moved = false → r.value.isSome = true) : Fits s r 0 := ⟨h, fun h => absurd h (Nat.lt_irrefl 0)⟩

witness fits_zero (s := {}) (r := ⟨some 0, true, []⟩) (fun _ => rfl)

mutual

/-- 受理した操作は、`move` した変数を読まずに実行できる -/
theorem Op.sound (op : Op) (s s' : State) (h : op.check s = .ok s') :
    (s.pending = true → s'.pending = true ∧ s'.moved = s.moved) ∧ (s.looping = true → s'.looping = true ∧ s'.moved = s.moved) ∧
    (s'.moved = false → s.moved = false) ∧ ∀ r n, Fits s r n → ∃ r' n', op.run r n = some (r', n') ∧ Fits s' r' n' := by
  match op with
  | .use =>
    obtain ⟨hf, rfl⟩ := step_ok (by simpa only [Op.check] using h)
    refine ⟨fun h => ⟨h, rfl⟩, fun h => ⟨h, rfl⟩, id, fun r n hr => ?_⟩
    obtain ⟨r1, h1, h2, _⟩ := read_some r "u" (hr.1 (broken_nil hf))
    exact ⟨r1, n, by simp only [Op.run, h1, Option.map_some], fun hm => h2 ▸ hr.1 hm, hr.2⟩
  | .assign k =>
    obtain ⟨hf, rfl⟩ := step_ok (by simpa only [Op.check] using h)
    refine ⟨fun h => ⟨h, rfl⟩, fun h => ⟨h, rfl⟩, id, fun r n hr => ?_⟩
    obtain ⟨v, hv⟩ := Option.isSome_iff_exists.mp (hr.1 (broken_nil (List.append_eq_nil_iff.mp hf).1))
    exact ⟨{ r with value := some k }, n, by simp only [Op.run, hv], fun _ => rfl, hr.2⟩
  | .move =>
    obtain ⟨hf, rfl⟩ := step_ok (by simpa only [Op.check] using h)
    simp only [moveFaults, List.append_eq_nil_iff] at hf
    obtain ⟨⟨⟨h1, _⟩, h3⟩, h4⟩ := hf
    have hm := broken_nil h1
    have hl := broken_nil h3
    have hp := broken_nil h4
    refine ⟨fun h => ?_, fun h => ?_, fun h => ?_, fun r n hr => ?_⟩
    · rw [hp] at h; cases h
    · rw [hl] at h; cases h
    · cases h
    · obtain ⟨r1, h1, _, _⟩ := read_some r "m" (hr.1 hm)
      refine ⟨{ r1 with value := none }, n, by simp only [Op.run, h1, Option.map_some], fun h => ?_, fun hn => ?_⟩
      · cases h
      · have := (hr.2 hn).1
        rw [hp] at this; cases this
  | .borrow =>
    obtain ⟨hf, rfl⟩ := step_ok (by simpa only [Op.check] using h)
    refine ⟨fun h => ⟨h, rfl⟩, fun h => ⟨h, rfl⟩, id, fun r n hr => ?_⟩
    obtain ⟨r1, h1, h2, _⟩ := read_some r "b" (hr.1 (broken_nil hf))
    exact ⟨r1, n, by simp only [Op.run, h1, Option.map_some], fun hm => h2 ▸ hr.1 hm, hr.2⟩
  | .defer =>
    obtain ⟨hf, rfl⟩ := step_ok (by simpa only [Op.check] using h)
    have hm := broken_nil hf
    refine ⟨fun _ => ⟨rfl, rfl⟩, fun h => ⟨h, rfl⟩, id, fun r n hr => ?_⟩
    obtain ⟨v, hv⟩ := Option.isSome_iff_exists.mp (hr.1 hm)
    exact ⟨r, n + 1, by simp only [Op.run, hv], hr.1, fun _ => ⟨rfl, hm⟩⟩
  | .fresh =>
    simp only [Op.check, Except.ok.injEq] at h
    subst h
    exact ⟨fun h => ⟨h, rfl⟩, fun h => ⟨h, rfl⟩, id, fun r n hr => ⟨{ r with out := ("f", 0) :: r.out }, n, by simp only [Op.run], hr⟩⟩
  | .block body =>
    simp only [Op.check] at h
    split at h
    · next s1 h1 =>
      cases h
      obtain ⟨p1, l1, b1, r1⟩ := sound body s s1 h1
      refine ⟨fun hp => ⟨hp, (p1 hp).2⟩, l1, b1, fun r n hr => ?_⟩
      obtain ⟨_, _, ha, hb⟩ := r1 r 0 (fits_zero hr.1)
      obtain ⟨r2, h2, h3⟩ := inBlock_some ha hb
      exact ⟨r2, n, by simp only [Op.run, h2, Option.map_some], h3, fun hn => ⟨(hr.2 hn).1, (p1 (hr.2 hn).1).2.trans (hr.2 hn).2⟩⟩
    · cases h
  | .branch body =>
    simp only [Op.check] at h
    split at h
    · next s1 h1 =>
      cases h
      obtain ⟨p1, l1, b1, r1⟩ := sound body s s1 h1
      refine ⟨fun hp => ⟨hp, (p1 hp).2⟩, l1, b1, fun r n hr => ?_⟩
      have hn' : 0 < n → s.pending = true ∧ s1.moved = false := fun hn => ⟨(hr.2 hn).1, (p1 (hr.2 hn).1).2.trans (hr.2 hn).2⟩
      by_cases ht : r.taken = true
      · obtain ⟨_, _, ha, hb⟩ := r1 r 0 (fits_zero hr.1)
        obtain ⟨r2, h2, h3⟩ := inBlock_some ha hb
        exact ⟨r2, n, by simp only [Op.run, ht, h2, ↓reduceIte, Option.map_some], h3, hn'⟩
      · exact ⟨r, n, by simp only [Op.run, ht, Bool.false_eq_true, ↓reduceIte], fun hm => hr.1 (b1 hm), hn'⟩
    · cases h
  | .loop body =>
    simp only [Op.check] at h
    split at h
    · next s1 h1 =>
      cases h
      obtain ⟨_, l1, b1, r1⟩ := sound body { s with looping := true } s1 h1
      have hm : s1.moved = s.moved := (l1 rfl).2
      refine ⟨fun hp => ⟨hp, hm⟩, fun hl => ⟨hl, hm⟩, b1, fun r n hr => ?_⟩
      obtain ⟨_, _, ha, hb⟩ := r1 r 0 (fits_zero hr.1)
      obtain ⟨r2, h2, h3⟩ := inBlock_some ha hb
      obtain ⟨_, _, hc, hd⟩ := r1 r2 0 (fits_zero (fun h => h3 (hm.trans h)))
      obtain ⟨r3, h4, h5⟩ := inBlock_some hc hd
      exact ⟨r3, n, by simp only [Op.run, h2, h4, Option.map_some], h5, fun hn => ⟨(hr.2 hn).1, hm.trans (hr.2 hn).2⟩⟩
    · cases h

/-- 受理した並びは、`move` した変数を読まずに実行できる -/
theorem sound (ops : List Op) (s s' : State) (h : checkAll s ops = .ok s') :
    (s.pending = true → s'.pending = true ∧ s'.moved = s.moved) ∧ (s.looping = true → s'.looping = true ∧ s'.moved = s.moved) ∧
    (s'.moved = false → s.moved = false) ∧ ∀ r n, Fits s r n → ∃ r' n', runAll r n ops = some (r', n') ∧ Fits s' r' n' := by
  match ops with
  | [] =>
    simp only [checkAll, Except.ok.injEq] at h
    subst h
    exact ⟨fun h => ⟨h, rfl⟩, fun h => ⟨h, rfl⟩, id, fun r n hr => ⟨r, n, by simp only [runAll], hr⟩⟩
  | op :: rest =>
    simp only [checkAll] at h
    split at h
    · next s1 h1 =>
      obtain ⟨p1, l1, b1, r1⟩ := Op.sound op s s1 h1
      obtain ⟨p2, l2, b2, r2⟩ := sound rest s1 s' h
      refine ⟨fun hp => ⟨(p2 (p1 hp).1).1, (p2 (p1 hp).1).2.trans (p1 hp).2⟩, fun hl => ⟨(l2 (l1 hl).1).1, (l2 (l1 hl).1).2.trans (l1 hl).2⟩, fun hm => b1 (b2 hm), fun r n hr => ?_⟩
      obtain ⟨ra, na, ha, hb⟩ := r1 r n hr
      obtain ⟨rb, nb, hc, hd⟩ := r2 ra na hb
      exact ⟨rb, nb, by simp only [runAll, ha, hc], hd⟩
    · cases h

end

witness Op.sound .use {} _ rfl
witness sound [.use] {} _ rfl

/-- 検査が受理した関数の本体は、分岐を通っても通らなくても、`move` した変数を読まずに最後まで実行できる -/
theorem accepted_runs (taken : Bool) (body : List Op) (s : State) (h : checkAll {} body = .ok s) : (output taken body).isSome = true := by
  obtain ⟨_, _, _, r1⟩ := sound body {} s h
  obtain ⟨_, _, ha, hb⟩ := r1 { value := some 0, taken } 0 (fits_zero (fun _ => rfl))
  obtain ⟨r2, h2, _⟩ := inBlock_some ha hb
  simp only [output, h2, Option.map_some, Option.isSome_some]

witness accepted_runs true [.use] _ rfl

/-! ## 取り出した場所に残る値 -/

section Take

open CmVerify.Spec.Drop

/-- 変数の持つものを置き換えた後に読むと、置き換えたものになる -/
theorem lookup_store (vars : List (String × Slot)) (x : String) (slot : Slot) (h : (vars.lookup x).isSome = true) :
    (vars.map fun p => if p.1 == x then (p.1, slot) else p).lookup x = some slot := by
  induction vars with
  | nil => simp at h
  | cons head rest ih =>
    obtain ⟨y, old⟩ := head
    by_cases hy : y == x
    · have he : y = x := eq_of_beq hy
      subst he
      simp only [List.map_cons, beq_self_eq_true, ↓reduceIte, List.lookup_cons]
    · have hx : (x == y) = false := by
        have := eq_of_beq (a := x) (b := y)
        cases hc : x == y
        · rfl
        · have := this hc; subst this; simp at hy
      simp only [List.map_cons, hy, Bool.false_eq_true, ↓reduceIte, List.lookup_cons, hx] at h ⊢
      exact ih h

witness lookup_store [("x", .gone)] "x" .gone rfl

/-- 場所に値があれば、その場所の値を置き換えられる -/
theorem put_some (v old new : Value) (p : Path) (h : v.at p = some old) : ∃ w, v.put p new = some w := by
  induction p generalizing v with
  | nil => exact ⟨new, by simp [Value.put]⟩
  | cons i rest ih =>
    cases hi : v.parts[i]? with
    | none => simp [Value.at, hi] at h
    | some part =>
      have hr : part.at rest = some old := by simpa [Value.at, hi] using h
      obtain ⟨w, hw⟩ := ih part hr
      cases v <;> simp_all [Value.put, Value.parts]

witness put_some .plain .plain .plain [] rfl

theorem ownersAll_set (vs : List Value) (i : Nat) (old new : Value) (h : vs[i]? = some old) :
    ownersAll (vs.set i new) + old.owners = ownersAll vs + new.owners := by
  induction vs generalizing i with
  | nil => simp at h
  | cons v rest ih =>
    cases i with
    | zero =>
      simp only [List.getElem?_cons_zero, Option.some.injEq] at h
      subst h
      simp only [List.set_cons_zero, ownersAll]
      omega
    | succ i =>
      have := ih i (by simpa using h)
      simp only [List.set_cons_succ, ownersAll]
      omega

witness ownersAll_set [.plain] 0 .plain .plain rfl

/-- 場所の値を置き換えると、値の中の、デストラクタを持つ値の数は、置き換えた部分の差だけ変わる -/
theorem put_owners (v old new w : Value) (p : Path) (ha : v.at p = some old) (hp : v.put p new = some w) : w.owners + old.owners = v.owners + new.owners := by
  induction p generalizing v w with
  | nil =>
    simp only [Value.at, Option.some.injEq] at ha
    simp only [Value.put, Option.some.injEq] at hp
    subst ha hp
    omega
  | cons i rest ih =>
    simp only [Value.at, Option.bind_eq_bind, Option.bind_eq_some_iff] at ha
    obtain ⟨part, hpart, ha⟩ := ha
    simp only [Value.put, hpart, Option.bind_eq_bind, Option.bind_some, Option.bind_eq_some_iff] at hp
    obtain ⟨part', hput, hp⟩ := hp
    have hi := ih part part' ha hput
    cases v with
    | record mark id vs =>
      simp only [Option.some.injEq] at hp
      subst hp
      have := ownersAll_set vs i part part' hpart
      simp only [Value.owners]
      omega
    | array vs =>
      simp only [Option.some.injEq] at hp
      subst hp
      have := ownersAll_set vs i part part' hpart
      simp only [Value.owners]
      omega
    | variant => simp at hp
    | plain => simp at hp

witness put_owners .plain .plain .plain _ [] rfl rfl

/-- 変数 `x` の持つものを `slot` に置き換えた状態 -/
def stored (s : St) (x : String) (slot : Slot) : St := { s with vars := s.vars.map fun (y, old) => if y == x then (y, slot) else (y, old) }

theorem store_run (s : St) (x : String) (slot : Slot) : (store x slot).run s = some ((), stored s x slot) := rfl

theorem owned_run (s : St) (x : String) (v : Value) (h : s.vars.lookup x = some (.own v)) : (owned x).run s = some (v, s) := by
  simp only [owned, StateT.run_bind, StateT.run_get, Option.pure_def, Option.bind_eq_bind, Option.bind_some, h, StateT.run_pure]

witness owned_run ⟨[("x", .own .plain)], [], [], []⟩ "x" .plain rfl

theorem owned_gone (s : St) (x : String) (h : s.vars.lookup x = some .gone) : (owned x).run s = none := by
  simp only [owned, StateT.run_bind, StateT.run_get, Option.pure_def, Option.bind_eq_bind, Option.bind_some, h]
  rfl

witness owned_gone ⟨[("x", .gone)], [], [], []⟩ "x" rfl

theorem lift_run (s : St) (a : α) : (Drop.lift (some a)).run s = some (a, s) := rfl

theorem require_run (s : St) : (require true).run s = some ((), s) := rfl

/-- 変数の全体を取り出すと、取り出した値は元の値で、その変数は読めない -/
theorem take_whole (s : St) (x : String) (v : Value) (hv : s.vars.lookup x = some (.own v)) (hp : s.pinned.contains x = false) :
    ∃ s', (take ⟨x, []⟩).run s = some (v, s') ∧ (owned x).run s' = none := by
  refine ⟨stored s x .gone, ?_, owned_gone _ x (lookup_store s.vars x .gone (by rw [hv]; rfl))⟩
  simp only [take, StateT.run_bind, StateT.run_get, StateT.run_pure, Option.pure_def, Option.bind_eq_bind, Option.bind_some, hp, Bool.not_false, require_run, owned_run s x v hv,
    Value.at, lift_run, List.isEmpty_nil, ↓reduceIte, store_run]

witness take_whole ⟨[("x", .own .plain)], [], [], []⟩ "x" .plain rfl rfl

/-- 一部を取り出すと、取り出した値は元の部分で、その場所にはゼロ値が残り、変数の中の、デストラクタを持つ値の数は変わらない -/
theorem take_part (s : St) (x : String) (i : Nat) (rest : Path) (v part z : Value) (hv : s.vars.lookup x = some (.own v)) (hp : s.pinned.contains x = false)
    (ha : v.at (i :: rest) = some part) (hz : part.zero = some z) :
    ∃ s' w, (take ⟨x, i :: rest⟩).run s = some (part, s') ∧ (owned x).run s' = some (w, s') ∧ w.at (i :: rest) = some z ∧ w.owners = v.owners := by
  obtain ⟨w, hw⟩ := put_some v part z (i :: rest) ha
  refine ⟨stored s x (.own w), w, ?_, owned_run _ x w (lookup_store s.vars x (.own w) (by rw [hv]; rfl)), at_put v z w (i :: rest) hw, ?_⟩
  · simp only [take, StateT.run_bind, StateT.run_get, StateT.run_pure, Option.pure_def, Option.bind_eq_bind, Option.bind_some, hp, Bool.not_false, require_run, owned_run s x v hv,
      ha, hz, hw, lift_run, List.isEmpty_cons, Bool.false_eq_true, ↓reduceIte, store_run]
  · have h1 := put_owners v part z w (i :: rest) ha hw
    have h2 := zero_owners part z hz
    omega

witness take_part ⟨[("x", .own (.array [.plain]))], [], [], []⟩ "x" 0 [] (.array [.plain]) .plain .plain rfl rfl rfl rfl

end Take

end CmVerify.Spec.Move
