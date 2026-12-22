import CmVerify.Items.Cm.Op11.Cases

/-!
# CM-OP-11 の、疑似乱数で作る式

`&&`、`||`、`!`、`bool` どうしの `==` と `!=`、三項演算子を、疑似乱数で組み合わせた式を作る。
式の木（意味）を先に作り、ソースの式は、木から文法の規則で要る括弧だけを付けて作る（`Term.source`）。
木の値は `CmVerify/Spec/Logic.lean` の定義で求めるので、優先順位や結合の向きの解釈がコンパイラと食い違えば、値が変わる。

- `bool` の式は、`bool` の変数4つの全ての組で確かめる
- 整数を選ぶ式は、条件に整数の比較も混ぜ、`bool` の変数4つの全ての組と、整数の変数3つの値の組で確かめる

式の数は、種によらず同じである（種が変わると、式が変わる）。
-/

namespace CmVerify.Items.Cm.Op11

open CmVerify.Gen
open CmVerify.Spec

/-- `bool` の変数 -/
def randomBools : List String := ["a", "b", "c", "d"]

/-- 整数の変数 -/
def randomInts : List String := ["x", "y", "z"]

/-- 整数の比較の演算子 -/
def randomOps : List CmpOp := [.eq, .ne, .lt, .le, .gt, .ge]

/-- 疑似乱数を1つ取り出す -/
def draw (rs : List Nat) : Nat × List Nat := (rs.headD 0, rs.tail)

/-- 整数の葉（変数か、小さなリテラル） -/
def intLeaf (rs : List Nat) : Term × List Nat :=
  let (r, rs) := draw rs
  if r % 4 == 3 then (.num (Int.ofNat (r / 4 % 9) - 3), rs)
  else (.var (randomInts.getD (r / 4 % randomInts.length) "x"), rs)

/-- `bool` の葉（変数。`ints` が真なら、整数の比較も混ぜる） -/
def boolLeaf (ints : Bool) (rs : List Nat) : Term × List Nat :=
  let (r, rs) := draw rs
  if ints && r % 3 == 0 then
    let (x, rs) := intLeaf rs
    let (y, rs) := intLeaf rs
    (.cmp (randomOps.getD (r / 3 % randomOps.length) .eq) x y, rs)
  else (.var (randomBools.getD (r / 3 % randomBools.length) "a"), rs)

/-- `bool` の式を、深さ `depth` まで作る -/
def genBool (ints : Bool) : Nat → List Nat → Term × List Nat
  | 0, rs => boolLeaf ints rs
  | depth + 1, rs =>
    let (r, rs) := draw rs
    match r % 10 with
    | 0 | 1 | 2 =>
      let (x, rs) := genBool ints depth rs
      let (y, rs) := genBool ints depth rs
      (.and x y, rs)
    | 3 | 4 | 5 =>
      let (x, rs) := genBool ints depth rs
      let (y, rs) := genBool ints depth rs
      (.or x y, rs)
    | 6 =>
      let (x, rs) := genBool ints depth rs
      (.not x, rs)
    | 7 =>
      let (x, rs) := genBool ints depth rs
      let (y, rs) := genBool ints depth rs
      (.same (r / 10 % 2 == 1) x y, rs)
    | 8 =>
      let (c, rs) := genBool ints depth rs
      let (x, rs) := genBool ints depth rs
      let (y, rs) := genBool ints depth rs
      (.cond c x y, rs)
    | _ => boolLeaf ints rs

/-- 整数を選ぶ式を、深さ `depth` まで作る -/
def genInt : Nat → List Nat → Term × List Nat
  | 0, rs => intLeaf rs
  | depth + 1, rs =>
    let (r, rs) := draw rs
    if r % 5 == 4 then intLeaf rs
    else
      let (c, rs) := genBool true depth rs
      let (x, rs) := genInt depth rs
      let (y, rs) := genInt depth rs
      (.cond c x y, rs)

/-- `n` 番目の `bool` の式の形（いちばん外側は、必ず演算子にする） -/
def randomBoolShape (seed n : Nat) : Shape :=
  let (r, rs) := draw (randoms (seed * 7919 + 2 * n) 96)
  let (x, rs) := genBool false 2 rs
  let (y, rs) := genBool false 2 rs
  let (z, _) := genBool false 2 rs
  let t := match r % 5 with
    | 0 => Term.and x y
    | 1 => Term.or x y
    | 2 => Term.cond x y z
    | 3 => Term.same (r / 5 % 2 == 1) x y
    | _ => Term.not (Term.and x y)
  { stem := s!"random{n}", params := conds randomBools, ret := .cond, src := t.source, meaning := t, tys := [.bool], proved := false }

/-- `n` 番目の、整数を選ぶ式の形（いちばん外側は、必ず三項演算子にする） -/
def randomIntShape (seed n : Nat) : Shape :=
  let rs := randoms (seed * 7919 + 2 * n + 1) 160
  let (c, rs) := genBool true 2 rs
  let (x, rs) := genInt 2 rs
  let (y, _) := genInt 2 rs
  let t := Term.cond c x y
  { stem := s!"random_pick{n}", params := conds randomBools ++ vals randomInts, ret := .val, src := t.source, meaning := t
    tys := [.int .int], proved := false }

/-- 式の数（`bool` の式と、整数を選ぶ式） -/
def randomCount (level : Level) : Nat × Nat :=
  match level with
  | .quick => (16, 8)
  | .full => (96, 48)

/-- 整数の変数に入れる値 -/
def randomPool : List V := [.n (-7), .n 9]

/-- 疑似乱数で作った式の検査 -/
def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  let (nb, ni) := randomCount level
  (List.range nb).map (fun n => loopCase { shape := randomBoolShape seed n, ty := .bool } []) ++
  (List.range ni).map (fun n => loopCase { shape := randomIntShape seed n, ty := .int .int } randomPool)

/-- 種 `seed` で作る形の全て -/
def randomShapes (level : Level) (seed : Nat) : List Shape :=
  let (nb, ni) := randomCount level
  (List.range nb).map (randomBoolShape seed) ++ (List.range ni).map (randomIntShape seed)

-- 作った式は、型が合う（`bool` の式の被演算子と条件は `bool`、三項演算子の2つの枝は同じ種類）
#guard [1, 2, 3, 20261222].all fun seed => (randomShapes .full seed).all fun sh => kindOf sh.params sh.meaning == some sh.ret
-- 式に現れる変数は、仮引数である
#guard [1, 2, 3].all fun seed => (randomShapes .full seed).all fun sh => sh.meaning.vars.all (sh.params.map (·.1)).contains
-- 式の数は、種によらない
#guard [1, 2, 99].all fun seed => (randomCases .quick seed).length == 24
-- 種が変われば、式が変わる
#guard (randomShapes .quick 1).map (·.src) != (randomShapes .quick 2).map (·.src)
-- 1つの検査は、`bool` の変数の全ての組を通る
#guard (randomCases .quick 1).all fun c => c.expect.length == 16 || c.expect.length == 16 * 8

end CmVerify.Items.Cm.Op11
