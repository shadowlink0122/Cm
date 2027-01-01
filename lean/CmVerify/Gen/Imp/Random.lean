import CmVerify.Gen.Imp.Random.Prog

/-!
# 小さい命令型の言語のプログラムを、疑似乱数で作る

構造体、ジェネリック構造体、値を持つenum、`Option`、インターフェース、グローバル変数、関数、メソッドを宣言し、`main` から使うプログラムを作る。
ブロックの終わりでは、そのブロックの番号と、見えている変数の値を、1つのグローバル変数に混ぜる（通った道筋と途中の値の違いが、最後の出力に表れる）。
最後に、見えている全ての変数の値を出力する。

評価できないプログラムを作らないように、次の決まりで作る。

- 配列の添字は、範囲の中に収まる式だけにする（定数、範囲の決まったループの変数、`&` と `%` で範囲に収めた式）
- 除数は、定数か、`0` にならない式にする
- ループの回数を決める変数へは、本体の中で代入しない
- 再帰する関数は、1つ目の引数を1ずつ減らし、`0` で止まる

また、`cm` が正しく拒否するプログラムと、規則を定めた文書の無いプログラムを作らないように、次の決まりで作る。

- 変数の全体のアドレスを取ったら、後の文では、その変数へ直接代入しない（`docs/tutorials/ja/types/ownership.md`）
  - 今のコンパイラは、ポインタの範囲を抜けても、別の関数に移っても、この制限を解かない
  - フィールドと配列の要素のアドレスは、この制限にかからない
- 1つの関数の中で、変数の名前は重ならない
- `for-in` の本体では、反復している配列とスライスを変えない
- スライスの仮引数は、読むだけにする
-/

namespace CmVerify.Gen.Imp

open CmVerify.Spec CmVerify.Spec.Imp

/-- リテラルの値 -/
def litOf : Expr → Option Int
  | .lit _ v => some v
  | .cast _ _ a => litOf a
  | _ => none

/-- 始めの値と境界がリテラルの `for` の、反復の数（`most` より多ければ `none`） -/
def trips (most : Nat) (start : Expr) (o : CmpOp) (bound : Expr) (by_ : Int) : Option Nat := do
  let (first, last) := (← litOf start, ← litOf bound)
  (List.range (most + 1)).find? fun n =>
    let i := first + by_ * n
    !(match o with | .lt => i < last | .le => i ≤ last | .gt => i > last | .ge => i ≥ last | .eq => i == last | .ne => i != last)

/-- `most` 回までの反復を展開した後の、文の長さの目安（展開しない `for-in` は、3回分と数える） -/
partial def spread (ss : Structs) (most : Nat) (body : List Stmt) : Nat :=
  let go := spread ss most
  (body.map fun
    | .loop _ _ start o bound _ by_ b => 60 + max 1 ((trips most start o bound by_).getD 1) * (go b + 40)
    | .forIn _ _ _ b => 60 + 3 * (go b + 40)
    | .wh _ b => 60 + go b
    | .ite _ a b => 40 + go a + go b
    | .switch _ _ cs d => 60 + go (cs.flatMap (·.2)) + go d
    | .arms _ _ cs d => 60 + go (cs.flatMap (·.2.2)) + go (d.getD [])
    | .block b => go b
    | s => ((stmtLines ss s).map String.length).sum).sum

/-- 評価でき、出力とコンパイルの時間が長くなりすぎないプログラムが見つかるまで、種を変えて作る（見つからないときは、必ず失敗する検査にする）。`most` は、コンパイラがループを展開する反復の数の上限である -/
def rollCase (name tag : String) (seed most : Nat) : Nat → ExecCase
  | 0 => { name, expect := [.exact "作れた" "プログラムを作れる"] }
  | tries + 1 =>
    let p := ((rollProg tag).run { seed := seed * 7919 + tries * 104729 + 17 }).1
    match toCase name "評価器で求めた値になる" p with
    | some c => if c.expect.length ≤ 60 && spread p.structs most (p.fns.flatMap (·.body) ++ p.main) ≤ 30000 then c else rollCase name tag seed most tries
    | none => rollCase name tag seed most tries

end CmVerify.Gen.Imp
