import CmVerify.Gen.Drop.Forms

/-!
# `CM-LIFE-06` の、型ごとに繰り返す場面

値を持つ変数の置き場所、抜け方、代入、一時の値の場面を、型 `t` と、enumのバリアントの番号 `pick` から作る。
どの場面も、本体の行（`in`、`out` など）の間に、破棄の行がどう並ぶかを確かめる。
-/

namespace CmVerify.Items.Cm.Life06

open CmVerify.Gen
open CmVerify.Spec.Drop
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

/-- 1つの場面（検査の名前の先頭、場面の関数を作る式、呼び出しの実引数、使える型かどうか） -/
structure Scene where
  name : String
  /-- 場面の関数の本体（仮引数は `int n` の1つか、無し） -/
  body : Ty → Nat → List Stmt
  /-- 呼び出しごとの `n` の値（空なら、仮引数の無い関数を1回呼び出す） -/
  calls : List Int := []
  kind : Kind := .unit
  /-- 使える型かどうか -/
  ok : Ty → Bool := fun _ => true

/-- 型ごとに繰り返す場面 -/
def scenes : List Scene := [
  -- 宣言の逆順、入れ子のブロック
  { name := "locals"
    body := fun t p => [.bind "a" t (lit t p 100), .bind "b" t (call t p 200), .block [.bind "c" t (viaMove t p 300), .say "in", .bind "d" t (lit t p 400)], .say "out", .bind "e" t (call t p 500), .say "last"] },
  -- `if`、`else`、`switch`、`match` の枝の変数
  { name := "arms", calls := [0, 1, 2]
    body := fun t p => [.branch (is 0) [.bind "a" t (lit t p 100), .say "yes"] (some [.bind "b" t (call t p 200), .say "no"]), .say "mid",
      .switchOn (.var "n") [(1, [.bind "c" t (lit t p 300), .say "one"]), (2, [.bind "d" t (call t p 400), .say "two"])] [.say "other"],
      .matchOn (.var "n") [(0, [.bind "e" t (call t p 500), .say "zero"])] [.bind "f" t (lit t p 600), .say "some"], .say "last"] },
  -- ループの本体の変数（反復ごとに破棄する）と、`break`、`continue`
  { name := "loops", calls := [0, 1]
    body := fun t p => [.bind "a" t (lit t p 100),
      .forLoop (.num "i" (.lit 0)) (.less (.var "i") 4) (.addNum "i" (.lit 1)) [.bind "b" t (made t p (.plus (.var "i") 200)), .branch (.same (.var "i") 1) [.bind "c" t (lit t p 300), .cont] none,
        .branch (.same (.var "i") 2) [.branch (is 1) [.bind "d" t (call t p 400), .brk] none] none, .tell "i" (.var "i")],
      .num "k" (.lit 0), .whileLoop (.less (.var "k") 2) [.bind "e" t (lit t p 500), .addNum "k" (.lit 1), .tell "k" (.var "k")],
      .forIn "x" [7, 8] [.tell "x" (.var "x"), .bind "f" t (made t p (.plus (.var "x") 600))], .say "last"] },
  -- 入れ子のブロックの中の `return`（抜ける全てのブロックの変数を、内側から破棄する）
  { name := "leave", calls := [0, 1, 2, 3], kind := .num
    body := fun t p => [.bind "a" t (lit t p 100), .branch (is 0) [.retNum (.lit 10)] none, .bind "b" t (call t p 200),
      .block [.bind "c" t (lit t p 300), .forLoop (.num "i" (.lit 0)) (.less (.var "i") 3) (.addNum "i" (.lit 1)) [.bind "d" t (made t p (.plus (.var "i") 400)), .branch (.and (.same (.var "i") 1) (is 1)) [.retNum (.plus (.var "i") 20)] none],
        .branch (is 2) [.bind "e" t (call t p 500), .retNum (.lit 30)] none, .say "in"], .bind "f" t (lit t p 600), .retNum (.lit 40)] },
  -- 引数（呼び出し先を抜けるときに破棄する）と、受け取った値を返す関数
  { name := "params", ok := single
    body := fun t p => [.bind "a" t (lit t p 100), .bind "b" t (call t p 200), sink t (.take ⟨"a", []⟩), .say "one", sink t (call t p 300), .say "two", sink t (lit t p 400), .say "three",
      .bind "c" t (pass t (.take ⟨"b", []⟩)), .say "four", .bind "d" t (pass t (call t p 500)), .say "last"] },
  -- 代入（右辺を評価した後、書き込みの前に、旧い値を破棄する）
  { name := "assign", calls := [0, 1]
    body := fun t p => [.bind "a" t (lit t p 100), .bind "b" t (call t p 200), .set ⟨"b", []⟩ (lit t p 300), .say "one", .set ⟨"a", []⟩ (call t p 400), .say "two", .set ⟨"b", []⟩ (.take ⟨"a", []⟩), .say "three",
      .forLoop (.num "i" (.lit 0)) (.less (.var "i") 2) (.addNum "i" (.lit 1)) [.set ⟨"b", []⟩ (made t p (.plus (.var "i") 500)), .tell "i" (.var "i")],
      .branch (is 1) [.bind "c" t (lit t p 600), .set ⟨"b", []⟩ (.take ⟨"c", []⟩), .say "in"] none, .set ⟨"b", []⟩ (pass t (lit t p 700)), .say "last"] },
  -- 初期化子の無い変数（ゼロ値も破棄する）と、その後の代入
  { name := "zero", ok := zeroable
    body := fun t p => [.zero "a" t, .say "one", .zero "b" t, .set ⟨"b", []⟩ (lit t p 100), .say "two", .block [.zero "c" t, .say "in"], .zero "d" t, .set ⟨"a", []⟩ (.take ⟨"d", []⟩), .say "last"] },
  -- `for` の初期化の宣言の変数（ループを抜けた時点で破棄する）
  { name := "head", calls := [0, 1]
    body := fun t p => [.num "i" (.lit 0), .forLoop (.bind "a" t (lit t p 100)) (.less (.var "i") 3) (.addNum "i" (.lit 1)) [.bind "b" t (made t p (.plus (.var "i") 200)), .branch (.and (.same (.var "i") 1) (is 1)) [.brk] none, .tell "i" (.var "i")],
      .say "mid", .forLoop (.bind "c" t (call t p 300)) (.bool true) (.addNum "i" (.lit 1)) [.branch (.less (.var "i") 4) [.cont] none, .say "in", .ret], .say "never"] },
  -- `defer` を実行した後に、そのブロックの変数を破棄する
  { name := "defers"
    body := fun t p => [.bind "a" t (lit t p 100), .defer (.say "d1"), .bind "b" t (call t p 200), .defer (.say "d2"),
      .block [.bind "c" t (lit t p 300), .defer (.say "d3"), .say "in"], .must [.bind "d" t (call t p 400), .defer (.say "d4"), .say "must"],
      .forLoop (.num "i" (.lit 0)) (.less (.var "i") 2) (.addNum "i" (.lit 1)) [.defer (.tell "d" (.var "i")), .bind "e" t (made t p (.plus (.var "i") 500)), .tell "i" (.var "i")], .say "last"] },
  -- 変数へ束縛しない値（文の終わりに破棄する）
  { name := "discard", ok := single
    body := fun t p => [.bind "a" t (lit t p 100), .discard (call t p 200), .say "one", .discard (viaMove t p 300), .say "two", .discard (pass t (call t p 400)), .say "three",
      .forLoop (.num "i" (.lit 0)) (.less (.var "i") 2) (.addNum "i" (.lit 1)) [.discard (made t p (.plus (.var "i") 500)), .tell "i" (.var "i")], .discard (pass t (.take ⟨"a", []⟩)), .say "last"] },
  -- 一時の値をレシーバにしたメソッドの呼び出し
  { name := "receiver", calls := [0, 1], ok := readable
    body := fun t p => [.tell "a" (.first (call t p 100)), .num "k" (.first (viaMove t p 200)), .tell "k" (.var "k"), .setNum "k" (.plus (.first (call t p 300)) 1), .tell "k" (.var "k"),
      .branch (.same (.first (made t p (.plus (.var "n") 400))) 400) [.say "yes"] (some [.say "no"]), .num "i" (.lit 0), .whileLoop (.less (.first (made t p (.var "i"))) 2) [.addNum "i" (.lit 1), .tell "i" (.var "i")],
      .tell "b" (.first (made t p (.plus (.first (call t p 500)) 10))), .bind "c" t (made t p (.first (call t p 600))), .say "last"] }]

/-- 場面と型から作る検査 -/
def sceneCase (s : Scene) (sub : String × Ty × Nat) : ExecCase :=
  let (tag, t, pick) := sub
  let f := s!"{s.name}_{tag}"
  let fn : Fn := { name := f, params := if s.calls.isEmpty then [] else [("n", none)], kind := s.kind, body := s.body t pick }
  Gen.Drop.case f f (if s.calls.isEmpty then [[]] else s.calls.map ([·])) (fn :: library)

def sceneCases : List ExecCase := scenes.flatMap fun s => (subjects.filter fun (_, t, _) => s.ok t).map (sceneCase s)

-- 期待する値を定められなかった検査は無い
#guard sceneCases.all (!·.expect.isEmpty)

end CmVerify.Items.Cm.Life06
