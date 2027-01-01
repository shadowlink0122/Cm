import CmVerify.Items.Cm.Call02.Base

/-!
# `CM-CALL-02` の、書いてよい定義の集まりからの選択の検査

- `order_*`: 仮引数の個数が `0` から `3` の、重なりの無い全ての並び（64通り）
- `block_*`: 定義を、幾つかの `impl` ブロックに分けた形
- `wide_*`: 個数の多い集まり
- `type_*`: 仮引数の型ごとの集まり
- `random_*`: 疑似乱数で作った集まり
-/

namespace CmVerify.Items.Cm.Call02

open CmVerify.Gen

/-! ## 個数の全ての並び -/

/-- 重なりの無い、長さが1以上の並びの全て -/
def orders : Nat → List Nat → List (List Nat)
  | 0, _ => []
  | k + 1, pool => pool.flatMap fun n => [n] :: (orders k (pool.erase n)).map (n :: ·)

/-- 呼び出しの書き方を、番号ごとに変える -/
def formOf (i arity : Nat) : Form :=
  if arity == 0 then [Form.decl, .init, .paren, .auto', .const'].getD (i % 5) .decl else [Form.decl, .init, .auto', .const'].getD (i % 4) .decl

/-- `overload` を付けない定義の選び方（`0`: 引数なしの定義か、最初の定義、`1`: 無し、`2`: 最後の定義） -/
def mark (style : Nat) (cs : List Ctor) : List Ctor :=
  let bare := match style with
    | 0 => some ((cs.findIdx? (·.params.isEmpty)).getD 0)
    | 1 => none
    | _ => some (cs.length - 1)
  (numbered cs).map fun (i, c) => { c with marked := bare != some i }

/-- 個数 `n` の仮引数の型（`int` を基本にして、個数ごとに別の型を混ぜる） -/
def mixed (n : Nat) : List Kind := (List.range n).map fun i => kind (["int", "string", "long", "bool", "double", "tiny", "char", "uint"].getD ((i * n) % 8) "int")

def orderCases : List ExecCase := (numbered (orders 4 [0, 1, 2, 3])).map fun (i, ns) =>
  let cs := mark (i % 3) ((numbered ns).map fun (j, n) => { params := mixed n, number := j + 1 })
  let calls := (numbered (List.range 4)).filterMap fun (k, n) =>
    if ns.contains n then some { arity := n, form := formOf (i + k) n, pick := i + k } else if n == 0 then some { arity := 0 } else none
  selection s!"order_{"_".intercalate (ns.map toString)}" [cs] (calls ++ [{ arity := 0 }])

/-! ## `impl` ブロックを分けた形 -/

def four : List Ctor := [{ marked := false, params := [], number := 1 }, { params := mixed 1, number := 2 }, { params := mixed 2, number := 3 }, { params := mixed 3, number := 4 }]
def fourCalls : List Call := (numbered [2, 0, 3, 1]).map fun (i, n) => { arity := n, form := formOf i n, pick := i }

def pickCtors (is : List Nat) : List Ctor := is.filterMap (four[·]?)

def blockCases : List ExecCase := [
  selection "block_each" [pickCtors [0], pickCtors [1], pickCtors [2], pickCtors [3]] fourCalls,
  selection "block_reversed" [pickCtors [3], pickCtors [2], pickCtors [1], pickCtors [0]] fourCalls,
  selection "block_pairs" [pickCtors [2, 0], pickCtors [3, 1]] fourCalls,
  selection "block_default_last" [pickCtors [1, 2, 3], pickCtors [0]] fourCalls,
  -- `impl` ブロックの間と、コンストラクタの後に、メソッド、演算子、デストラクタを置く
  let base := selection "block_members" [] []
  let r := "R_block_members"
  let made := (numbered fourCalls).map fun (i, c) => callLines r s!"v{i}" four c
  { base with
    decls := kindDecls four ++ [structDecl r, s!"interface Peek_members \{ int peek(); }", implBlock r (pickCtors [1]) ["int twice() { return self.tag * 2; }", s!"static {r} make() \{ return {r}\{tag: 9, text: \"made\", last: 5}; }"],
      s!"impl {r} for Peek_members \{\n    int peek() \{ return self.tag; }\n}", implBlock r (pickCtors [3, 0]) [s!"operator bool ==({r} other) \{ return self.tag == other.tag; }"], implBlock r (pickCtors [2]) ["int thrice() { return self.tag * 3; }"]]
    body := made.flatMap (·.1) ++ ["println(\"{v0.twice()} {v1.thrice()} {v2.peek()}\");", s!"{r} w = {r}::make();", "println(\"{w.tag} {w.text} {w.last}\");", "bool e = v0 == v1;", "println(\"{e}\");"]
    expect := ((made.mapM fun (m : List String × Option String) => m.2).getD []).map (.exact · "選ばれたコンストラクタが書いた値") ++ [.exact "6 3 4" "メソッドの戻り値", .exact "9 made 5" "静的メソッドで作った値", .exact "false" "演算子の結果"] }]

/-! ## 個数の多い集まり -/

/-- 個数の並びから、集まりと、全ての個数の呼び出しを作る -/
def spread (name : String) (ns : List Nat) (style : Nat) : ExecCase :=
  let cs := mark style ((numbered ns).map fun (j, n) => { params := (List.range n).map fun i => everyKind.getD ((i * 5 + n * 3) % everyKind.length) default, number := j + 1 })
  selection name [cs] ((numbered (ns.mergeSort (· ≤ ·))).map fun (i, n) => { arity := n, form := formOf (i + style) n, pick := i })

def wideCases : List ExecCase := [
  spread "wide_up" [0, 1, 2, 3, 4, 5, 6, 7, 8] 0,
  spread "wide_down" [8, 7, 6, 5, 4, 3, 2, 1, 0] 1,
  spread "wide_mixed" [5, 0, 8, 2, 7, 1, 6, 3, 4] 2,
  spread "wide_gaps" [9, 2, 5, 12] 0,
  spread "wide_only_many" [10] 0,
  spread "wide_no_default" [6, 1, 4, 3] 1]

/-! ## 仮引数の型ごとの集まり -/

/-- 型 `T` と `int` を並べた、個数の違う4つの定義 -/
def typeCases : List ExecCase := (numbered everyKind).map fun (i, k) =>
  let int := kind "int"
  let cs := mark (i % 3) [{ params := [], number := 1 }, { params := [k], number := 2 }, { params := [int, k], number := 3 }, { params := [k, int, k], number := 4 }]
  selection s!"type_{k.tag}" [cs] ((numbered [3, 1, 2, 0]).map fun (j, n) => { arity := n, form := formOf (i + j) n, pick := j })

/-! ## 疑似乱数で作った集まり -/

/-- 並びを、乱数で並べ替える -/
partial def shuffle (s : Nat) (xs : List α) : List α × Nat :=
  if xs.isEmpty then ([], s) else
    let s := lcgNext s
    let i := (s / 2 ^ 20) % xs.length
    match xs[i]? with
    | some x => let (rest, s) := shuffle s (xs.eraseIdx i); (x :: rest, s)
    | none => ([], s)

/-- 並びを、乱数で幾つかに分ける -/
def splitAt' (s : Nat) (cs : List Ctor) : List (List Ctor) × Nat :=
  cs.foldl (init := ([], s)) fun (blocks, s) c =>
    let s := lcgNext s
    match blocks.reverse with
    | b :: rest => if (s / 2 ^ 20) % 3 == 0 then (blocks ++ [[c]], s) else (rest.reverse ++ [b ++ [c]], s)
    | [] => ([[c]], s)

def randomCase (seed i : Nat) : ExecCase :=
  let s := lcgNext (lcgNext (seed * 7919 + i * 104729 + 17))
  let (order, s) := shuffle s (List.range 8)
  let count := 2 + (s / 2 ^ 20) % 5
  let ns := order.take count
  let (cs, s) := (numbered ns).foldl (init := (([] : List Ctor), s)) fun (cs, s) (j, n) =>
    let (ps, s) := (List.range n).foldl (init := (([] : List Kind), s)) fun (ps, s) _ => let s := lcgNext s; (ps ++ [everyKind.getD ((s / 2 ^ 20) % everyKind.length) default], s)
    (cs ++ [{ params := ps, number := j + 1 }], s)
  let s := lcgNext s
  let cs := mark ((s / 2 ^ 20) % 3) cs
  let (blocks, s) := splitAt' s cs
  let (calls, s) := shuffle s ns
  let calls := (numbered calls).foldl (init := (([] : List Call), s)) fun (out, s) (j, n) => let s := lcgNext s; (out ++ [{ arity := n, form := formOf (s / 2 ^ 20) n, pick := (s / 2 ^ 30) % 12 + j }], s)
  selection s!"random_{i}" blocks calls.1

def randomCases (level : Level) (seed : Nat) : List ExecCase := (List.range (if level == .full then 300 else 40)).map (randomCase seed)

end CmVerify.Items.Cm.Call02
