import CmVerify.Attr
import CmVerify.Witness

/-!
# 入れ子の並びの意味論

スライスのスライス、固定長配列を要素とするスライス、スライスを要素とする固定長配列（3段以上を含む）の値を、入れ子の並び（`Tree`）で表す。
`int[][]` の値は、2段の入れ子（Leanの `List (List α)` と同じもの。`ofRows`）である。
変数の並び（`Env`）の上で、添字の列（`path`）で指した場所への操作を定め、操作の列を実行した後の、全ての変数の中身と、読んだものを求める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/arrays.md` の「多次元スライスの要素操作」
  - 「可変長スライスの要素（内側スライス）へは、添字レシーバで直接メソッドを呼び出せます。」（例の出力は、`push` の後の `rows[0].len()` が `2`、`rows[0][1]` が `42`）
  - 「pop/delete/clear/len/capも同様」と、「構造体フィールド経由の混合チェーン（`grid.cells[i].push(v)`）も解決されます。」
- `docs/tutorials/ja/basics/arrays.md` の「低次元部分配列の取り出し」
  - 低次元の添字で「部分配列がコピーで取り出せます」とし、「スライスにも対応します」と書いている
- `docs/tutorials/ja/advanced/slices.md` の「スライス専用メソッド」
  - 「要素型は任意です（プリミティブ・string・構造体・ユニオン型・ペイロード付きenum・固定長配列・インターフェース・ネストしたスライス `T[][]`）。」
  - 固定長配列の要素は「格納時点の値がコピーされ、ループの中でリテラルを `push` しても各要素は独立した値になります」
  - 入れ子のスライスの要素は「格納時点のスナップショット（データバッファごとの深コピー）として格納されるため、push後に元のスライス変数をpushや代入で変更しても格納済み要素には影響しません（逆に `rows[0].push(v)` のような格納済み要素への変更も元の変数へは波及しません）」
- `docs/tutorials/ja/advanced/slices.md` の「要素のアクセスと書き込み」
  - `xs[1] = 99;` は「書き込み」である（要素がスライスや固定長配列のときは、その段の値の置き換えになる）

規則は次のとおりである。

1. 書き込みと、内側の `push`、`pop`、`remove`、`clear` は、添字の列で指した場所だけを変える
2. 外側へ入れた値は、入れた時点の複製であり、入れた後で、元の変数と、格納した要素のどちらを変えても、もう片方は変わらない
3. 読み出しと `len` は、中身を変えない

次の場合は、この定義では値を定めない（結果を `none` にする）。

- 添字の列の途中か最後が、範囲の外にある操作
- 空のスライスの `pop`
- 固定長配列の長さが変わる操作（型の検査で拒否されるはずのもの）
-/

namespace CmVerify.Spec.Nested

/-- 入れ子の並びの値（`leaf` は一番内側の要素、`node` はスライスか固定長配列） -/
inductive Tree (α : Type) where
  | leaf (v : α)
  | node (xs : List (Tree α))
  deriving Repr, BEq

instance : Inhabited (Tree α) := ⟨.node []⟩

/-- 型の1段分（外側から数える。`int[3][]` は `[.slice, .fixed 3]`、`int[][3]` は `[.fixed 3, .slice]`） -/
inductive Level where
  | slice
  | fixed (n : Nat)
  deriving Repr, BEq, Inhabited

/-- 値が、型の段の並びに合うかどうか（固定長配列の段は、要素の数が大きさと同じである） -/
@[cm_spec] def fits : List Level → Tree α → Bool
  | [], .leaf _ => true
  | .slice :: ls, .node xs => xs.all (fits ls)
  | .fixed n :: ls, .node xs => xs.length == n && xs.all (fits ls)
  | _, _ => false

/-- 添字の列で指した場所の値 -/
@[cm_spec] def get (t : Tree α) : List Nat → Option (Tree α)
  | [] => some t
  | i :: p =>
    match t with
    | .leaf _ => none
    | .node xs => xs[i]?.bind fun x => get x p

/-- 添字の列で指した場所の値だけを、`f` で変える -/
@[cm_spec] def modify (f : Tree α → Option (Tree α)) (t : Tree α) : List Nat → Option (Tree α)
  | [] => f t
  | i :: p =>
    match t with
    | .leaf _ => none
    | .node xs => xs[i]?.bind fun x => (modify f x p).map fun y => .node (xs.set i y)

/-- 変数の番号と、そこからの添字の列 -/
structure Place where
  var : Nat
  path : List Nat := []
  deriving Repr, BEq, Inhabited

/-- 変数の、型の段の並びと、値 -/
structure Var (α : Type) where
  levels : List Level
  tree : Tree α
  deriving Repr, BEq, Inhabited

/-- 全ての変数 -/
abbrev Env (α : Type) := List (Var α)

/-- 場所の値 -/
@[cm_spec] def look (e : Env α) (p : Place) : Option (Tree α) := e[p.var]?.bind fun v => get v.tree p.path

/-- 場所の値だけを変える（変えた後の値が、変数の型に合わないときは、値を定めない） -/
@[cm_spec] def update (e : Env α) (p : Place) (f : Tree α → Option (Tree α)) : Option (Env α) :=
  e[p.var]?.bind fun v => (modify f v.tree p.path).bind fun t =>
    if fits v.levels t then some (e.set p.var { v with tree := t }) else none

/-- 操作 -/
inductive Op (α : Type) where
  /-- 値を書く（`rows[i][j] = v;`、`rows[i] = [..];`） -/
  | write (p : Place) (t : Tree α)
  /-- 別の場所の値を書く（`rows[i] = other;`） -/
  | copy (p q : Place)
  /-- 末尾に足す（`rows[i].push(v);`、`rows.push([..]);`） -/
  | push (p : Place) (t : Tree α)
  /-- 別の場所の値の複製を、末尾に足す（`rows.push(line);`） -/
  | pushCopy (p q : Place)
  /-- 末尾を取り出して読む（`rows[i].pop()`） -/
  | pop (p : Place)
  /-- 末尾を捨てる（値を使わない `rows.pop();`） -/
  | drop (p : Place)
  /-- 位置 `i` の要素を取り除く（`rows[i].delete(k);`） -/
  | remove (p : Place) (i : Nat)
  /-- 空にする（`rows[i].clear();`） -/
  | clear (p : Place)
  /-- 読む（`rows[i][j]`、`rows[i]`、変数の全体） -/
  | read (p : Place)
  /-- 要素の数を読む（`rows[i].len()`） -/
  | len (p : Place)
  deriving Repr, BEq, Inhabited

/-- 操作で読んだもの -/
inductive Seen (α : Type) where
  | value (t : Tree α)
  | size (n : Nat)
  deriving Repr, BEq, Inhabited

/-- 並びの値だけに働く関数（一番内側の要素には、値を定めない） -/
@[cm_spec] def onNode (f : List (Tree α) → Option (List (Tree α))) : Tree α → Option (Tree α)
  | .leaf _ => none
  | .node xs => (f xs).map .node

/-- 並びの要素 -/
@[cm_spec] def kids : Tree α → Option (List (Tree α))
  | .leaf _ => none
  | .node xs => some xs

/-- 操作を1つ行った後の変数と、読んだもの（値を定めない場合は `none`） -/
@[cm_spec] def step (e : Env α) : Op α → Option (Env α × List (Seen α))
  | .write p t => (update e p fun _ => some t).map (·, [])
  | .copy p q => (look e q).bind fun t => (update e p fun _ => some t).map (·, [])
  | .push p t => (update e p (onNode fun xs => some (xs ++ [t]))).map (·, [])
  | .pushCopy p q => (look e q).bind fun t => (update e p (onNode fun xs => some (xs ++ [t]))).map (·, [])
  | .pop p => ((look e p).bind kids).bind fun xs => xs.getLast?.bind fun t =>
      (update e p (onNode fun xs => some xs.dropLast)).map (·, [.value t])
  | .drop p => ((look e p).bind kids).bind fun xs => xs.getLast?.bind fun _ =>
      (update e p (onNode fun xs => some xs.dropLast)).map (·, [])
  | .remove p i => (update e p (onNode fun xs => if i < xs.length then some (xs.eraseIdx i) else none)).map (·, [])
  | .clear p => (update e p (onNode fun _ => some [])).map (·, [])
  | .read p => (look e p).map fun t => (e, [.value t])
  | .len p => ((look e p).bind kids).map fun xs => (e, [.size xs.length])

/-- 操作の列を順に行った後の変数と、読んだものの並び -/
@[cm_spec] def run (e : Env α) : List (Op α) → Option (Env α × List (Seen α))
  | [] => some (e, [])
  | op :: rest => do
    let (e', seen) ← step e op
    let (e'', more) ← run e' rest
    return (e'', seen ++ more)

/-- 2段の入れ子（`List (List α)`）を、値にする -/
def ofRows (rows : List (List α)) : Tree α := .node (rows.map fun r => .node (r.map .leaf))

/-! ## 性質 -/

/-- 2つの添字の列が、途中で別の要素へ分かれるかどうか -/
def apart : List Nat → List Nat → Bool
  | i :: p, j :: q => i != j || apart p q
  | _, _ => false

/-- 変えた場所を読むと、変えた後の値になる -/
theorem get_modify_same (f : Tree α → Option (Tree α)) (p : List Nat) :
    ∀ (t u : Tree α), modify f t p = some u → get u p = (get t p).bind f := by
  induction p with
  | nil => intro t u h; simpa [get, modify] using h.symm
  | cons i p ih =>
    intro t u h
    cases t with
    | leaf v => simp [modify] at h
    | node xs =>
      simp only [modify, Option.bind_eq_some_iff, Option.map_eq_some_iff] at h
      obtain ⟨x, hx, y, hy, rfl⟩ := h
      obtain ⟨hi, he⟩ := List.getElem?_eq_some_iff.mp hx
      simp [get, hi, he, ih x y hy]

witness get_modify_same (fun t => some t) [] (.leaf (1 : Nat)) _ rfl

/-- 変えた場所と別の要素へ分かれる場所は、前と同じ値のままである（他の行も、同じ行の他の位置も変わらない） -/
theorem get_modify_apart (f : Tree α → Option (Tree α)) (p : List Nat) :
    ∀ (q : List Nat) (t u : Tree α), apart p q = true → modify f t p = some u → get u q = get t q := by
  induction p with
  | nil => intro q t u h; simp [apart] at h
  | cons i p ih =>
    intro q t u ha h
    cases q with
    | nil => simp [apart] at ha
    | cons j q =>
      cases t with
      | leaf v => simp [modify] at h
      | node xs =>
        simp only [modify, Option.bind_eq_some_iff, Option.map_eq_some_iff] at h
        obtain ⟨x, hx, y, hy, rfl⟩ := h
        by_cases hij : i = j
        · subst hij
          obtain ⟨hi, he⟩ := List.getElem?_eq_some_iff.mp hx
          have ha' : apart p q = true := by simpa [apart] using ha
          simp [get, hi, he, ih q x y ha' hy]
        · simp [get, List.getElem?_set_ne hij]

witness get_modify_apart (fun t => some t) [0] [1] (.node [.leaf (1 : Nat), .leaf 2]) _ rfl rfl

/-- 1つの変数の中身を変えても、他の変数は変わらない（格納した要素は、元の変数から独立した複製である） -/
theorem look_update_other (e e' : Env α) (p q : Place) (f : Tree α → Option (Tree α)) (hv : p.var ≠ q.var)
    (h : update e p f = some e') : look e' q = look e q := by
  simp only [update, Option.bind_eq_some_iff] at h
  obtain ⟨v, _, t, _, ht⟩ := h
  split at ht
  · cases ht
    simp [look, List.getElem?_set_ne hv]
  · simp at ht

witness look_update_other [⟨[], .leaf (1 : Nat)⟩, ⟨[], .leaf 2⟩] _ ⟨0, []⟩ ⟨1, []⟩ (fun t => some t) (by decide) rfl

end CmVerify.Spec.Nested
