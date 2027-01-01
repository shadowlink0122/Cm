import CmVerify.Witness

/-!
# 値の複製

代入、実引数、戻り値、要素への格納で値を複製した後に、片方を書き換えると、もう片方が何になるかを定める。

根拠にした文書は、次のとおりである。

- `docs/tutorials/ja/types/structs.md` の「コピーの意味論」: 構造体の素のコピーは浅いコピーで、スライスのフィールドは、元とコピーが同じデータを見る。`#[derive(Clone)]` の `clone()` は、スライスのフィールドを1段複製する
- `docs/tutorials/ja/types/structs.md` の「値渡し」と、`docs/tutorials/ja/basics/functions.md` の「値渡し」「固定長配列の引数」: 仮引数への書き込みは、呼び出し元の値を変えない
- `docs/tutorials/ja/basics/arrays.md` の「低次元部分配列の取り出し」: 部分配列は複製で取り出され、書き換えても元の配列へ波及しない
- `docs/tutorials/ja/advanced/slices.md` の「スライス専用メソッド」: 構造体、ユニオン、ペイロード付きenum、固定長配列の要素は、格納した時点の値の複製である

変数の値を、部品の木で表す。
スライスは、要素を置いた記憶域の番号で表すので、番号を複製した変数どうしは、同じ要素を見る。
-/

namespace CmVerify.Spec.Copy

/-- 値 -/
inductive Value where
  /-- 部品に分けない値（数値、文字列、ポインタなど。値の表記で持つ） -/
  | leaf (text : String)
  | struct (fields : List Value)
  /-- ユニオンとenumの値（変種の番号と、中身。中身が無いときは、空の並び） -/
  | variant (tag : Nat) (payload : List Value)
  /-- 固定長配列 -/
  | array (elems : List Value)
  /-- スライス（要素を置いた記憶域の番号） -/
  | slice (store : Nat)
  /-- 記憶域に置く前のスライス（リテラルの要素と、読み出した要素の並び） -/
  | elems (elems : List Value)
  deriving Repr, BEq, Inhabited

/-- 変数の値と、スライスの要素を置く記憶域 -/
structure State where
  vars : List Value := []
  stores : List (List Value) := []
  deriving Repr, BEq, Inhabited

/-- 並びの `i` 番目を書き換える（範囲の外なら、そのまま） -/
def set {α : Type} (xs : List α) (i : Nat) (x : α) : List α := match xs, i with
  | [], _ => []
  | _ :: rest, 0 => x :: rest
  | y :: rest, n + 1 => y :: set rest n x

mutual

/-- リテラルの中のスライスの要素を、新しい記憶域へ置く -/
def store (stores : List (List Value)) : Value → List (List Value) × Value
  | .struct fs => let (st, vs) := storeAll stores fs; (st, .struct vs)
  | .variant t ps => let (st, vs) := storeAll stores ps; (st, .variant t vs)
  | .array xs => let (st, vs) := storeAll stores xs; (st, .array vs)
  | .elems xs => let (st, vs) := storeAll stores xs; (st ++ [vs], .slice st.length)
  | v => (stores, v)

def storeAll (stores : List (List Value)) : List Value → List (List Value) × List Value
  | [] => (stores, [])
  | v :: vs =>
    let (st, w) := store stores v
    let (st, ws) := storeAll st vs
    (st, w :: ws)

end

/-- 値の中の場所（部品の番号の並び）へ、`f` で新しい値を書く。スライスを通るときは、記憶域の中を書き換える -/
def modify (f : List (List Value) → Value → List (List Value) × Value) (stores : List (List Value)) (v : Value) : List Nat → List (List Value) × Value
  | [] => f stores v
  | i :: path =>
    let part (xs : List Value) : List (List Value) × List Value :=
      let (st, w) := modify f stores (xs.getD i default) path
      (st, set xs i w)
    match v with
    | .struct fs => let (st, ws) := part fs; (st, .struct ws)
    | .variant t ps => let (st, ws) := part ps; (st, .variant t ws)
    | .array xs => let (st, ws) := part xs; (st, .array ws)
    | .slice n => let (st, ws) := part (stores.getD n []); (set st n ws, .slice n)
    | v => (stores, v)

/-- 操作 -/
inductive Op where
  /-- 新しい変数を、リテラルの値で作る -/
  | make (v : Value)
  /-- 新しい変数を、変数 `src` の素の複製で作る -/
  | copy (src : Nat)
  /-- 新しい変数を、変数 `src` の `clone()` で作る（直下のスライスのフィールドを、1段だけ複製する） -/
  | clone (src : Nat)
  /-- 変数 `to` の全体へ、変数 `src` を代入する -/
  | assign (to src : Nat)
  /-- 変数 `to` の中の場所へ、リテラルの値を書く -/
  | write (to : Nat) (path : List Nat) (v : Value)
  /-- 変数 `to` の中のスライスの後ろへ、リテラルの値を足す -/
  | push (to : Nat) (path : List Nat) (v : Value)
  deriving Repr, Inhabited

/-- 直下のスライスのフィールドを、新しい記憶域へ1段だけ複製する -/
def cloneFields (stores : List (List Value)) : List Value → List (List Value) × List Value
  | [] => (stores, [])
  | .slice n :: vs =>
    let (st, ws) := cloneFields (stores ++ [stores.getD n []]) vs
    (st, .slice stores.length :: ws)
  | v :: vs => let (st, ws) := cloneFields stores vs; (st, v :: ws)

/-- 操作を1つ行った後の状態 -/
def step (s : State) : Op → State
  | .make v => let (st, w) := store s.stores v; { vars := s.vars ++ [w], stores := st }
  | .copy src => { s with vars := s.vars ++ [s.vars.getD src default] }
  | .clone src => match s.vars.getD src default with
    | .struct fs => let (st, ws) := cloneFields s.stores fs; { vars := s.vars ++ [.struct ws], stores := st }
    | v => { s with vars := s.vars ++ [v] }
  | .assign to src => { s with vars := set s.vars to (s.vars.getD src default) }
  | .write to path v =>
    let (st, w) := modify (fun st _ => store st v) s.stores (s.vars.getD to default) path
    { vars := set s.vars to w, stores := st }
  | .push to path v =>
    let add (st : List (List Value)) (old : Value) : List (List Value) × Value :=
      let (st, w) := store st v
      match old with
      | .slice n => (set st n (st.getD n [] ++ [w]), .slice n)
      | old => (st, old)
    let (st, w) := modify add s.stores (s.vars.getD to default) path
    { vars := set s.vars to w, stores := st }

/-- 操作の列を行った後の状態 -/
def run (s : State) (ops : List Op) : State := ops.foldl step s

mutual

/-- 値の中のスライスを、要素の並びに置き換える（`depth` は、スライスの入れ子の段の上限） -/
def resolve (depth : Nat) (stores : List (List Value)) (v : Value) : Value := match v with
  | .struct fs => .struct (resolveAll depth stores fs)
  | .variant t ps => .variant t (resolveAll depth stores ps)
  | .array xs => .array (resolveAll depth stores xs)
  | .slice n => match depth with
    | 0 => .elems []
    | d + 1 => .elems (resolveAll d stores (stores.getD n []))
  | v => v
termination_by (depth, sizeOf v)

def resolveAll (depth : Nat) (stores : List (List Value)) (vs : List Value) : List Value := match vs with
  | [] => []
  | v :: vs => resolve depth stores v :: resolveAll depth stores vs
termination_by (depth, sizeOf vs)

end

/-- 変数の値を読む（スライスは、要素の並びにする） -/
def read (s : State) (v : Nat) : Value := resolve 4 s.stores (s.vars.getD v default)

mutual

/-- スライスを持たない値かどうか -/
def plain : Value → Bool
  | .leaf _ => true
  | .struct fs => plainAll fs
  | .variant _ ps => plainAll ps
  | .array xs => plainAll xs
  | .slice _ => false
  | .elems _ => false

def plainAll : List Value → Bool
  | [] => true
  | v :: vs => plain v && plainAll vs

end

/-! ## 性質 -/

/-- 書き換えた場所を読むと、書いた値になる -/
theorem get_set_same {α : Type} (xs : List α) (i : Nat) (x d : α) (h : i < xs.length) : (set xs i x).getD i d = x := by
  induction xs generalizing i with
  | nil => simp at h
  | cons y ys ih =>
    cases i with
    | zero => simp [set]
    | succ n => simpa [set] using ih n (by simpa using h)

witness get_set_same [1, 2] 0 5 0 (by decide)

/-- 別の番号は、書き換える前の値のままである -/
theorem get_set_other {α : Type} (xs : List α) (i j : Nat) (x d : α) (h : i ≠ j) : (set xs i x).getD j d = xs.getD j d := by
  induction xs generalizing i j with
  | nil => simp [set]
  | cons y ys ih =>
    cases i with
    | zero =>
      cases j with
      | zero => exact absurd rfl h
      | succ m => simp [set]
    | succ n =>
      cases j with
      | zero => simp [set]
      | succ m => simpa [set] using ih n m (by omega)

witness get_set_other [1, 2] 0 1 5 0 (by decide)

/-- 変数の全体へ書いても、他の変数の値（スライスの記憶域の番号を含む）は変わらない -/
theorem write_other (s : State) (to other : Nat) (path : List Nat) (v : Value) (h : to ≠ other) :
    (step s (.write to path v)).vars.getD other default = s.vars.getD other default := by
  simp only [step]
  exact get_set_other _ _ _ _ _ h

witness write_other {} 0 1 [] (.leaf "a") (by decide)

mutual

/-- スライスを持たない値は、記憶域の中身によらず、そのままの値で読まれる -/
theorem resolve_plain (depth : Nat) (stores : List (List Value)) (v : Value) (h : plain v = true) : resolve depth stores v = v := by
  match v with
  | .leaf t => simp [resolve]
  | .struct fs => simp only [plain] at h; simp [resolve, resolveAll_plain depth stores fs h]
  | .variant t ps => simp only [plain] at h; simp [resolve, resolveAll_plain depth stores ps h]
  | .array xs => simp only [plain] at h; simp [resolve, resolveAll_plain depth stores xs h]
  | .slice n => simp [plain] at h
  | .elems xs => simp [plain] at h
termination_by sizeOf v

theorem resolveAll_plain (depth : Nat) (stores : List (List Value)) (vs : List Value) (h : plainAll vs = true) : resolveAll depth stores vs = vs := by
  match vs with
  | [] => simp [resolveAll]
  | v :: vs =>
    simp only [plainAll, Bool.and_eq_true] at h
    simp [resolveAll, resolve_plain depth stores v h.1, resolveAll_plain depth stores vs h.2]
termination_by sizeOf vs

end

witness resolve_plain 0 [] (.leaf "a") rfl
witness resolveAll_plain 0 [] [.leaf "a"] rfl

/-- スライスへ要素を足しても、他の変数の値（スライスの記憶域の番号を含む）は変わらない -/
theorem push_other (s : State) (to other : Nat) (path : List Nat) (v : Value) (h : to ≠ other) :
    (step s (.push to path v)).vars.getD other default = s.vars.getD other default := by
  simp only [step]
  exact get_set_other _ _ _ _ _ h

witness push_other {} 0 1 [] (.leaf "a") (by decide)

/-- 複製した直後は、複製と元が、同じ値で読まれる -/
theorem copy_same (s : State) (src : Nat) : read (step s (.copy src)) s.vars.length = read s src := by
  simp [read, step]

/-- スライスを持たない値の変数は、他の変数への書き込みの後も、同じ値で読まれる（複製は独立している） -/
theorem write_independent (s : State) (to other : Nat) (path : List Nat) (v : Value) (h : to ≠ other) (p : plain (s.vars.getD other default) = true) :
    read (step s (.write to path v)) other = read s other := by
  unfold read
  rw [write_other s to other path v h, resolve_plain _ _ _ p, resolve_plain _ _ _ p]

witness write_independent {} 0 1 [] (.leaf "a") (by decide) rfl

end CmVerify.Spec.Copy
