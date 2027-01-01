import CmVerify.Gen.Imp

/-!
# CM-PROG-01 の、手で書いたプログラム

文書の規則を1つずつ使う短いプログラムを、小さい言語で書き、期待する出力を手で書いておく。
評価器の結果と、`cm` でコンパイルしたプログラムの出力の両方を、手で書いた出力と比べる。
-/

namespace CmVerify.Items.Cm.Prog01

open CmVerify.Spec
open CmVerify.Spec.Imp

private def n (k : Int) : Expr := .lit .int k
private def g (x : String) : Expr := .get (.var x)
private def at_ (x : String) (i : Expr) : Expr := .get (.idx (.var x) i)
private def dot (x f : String) : Expr := .get (.fld (.var x) f)
private def add (a b : Expr) : Expr := .bin .add .int a b
private def lt (a b : Expr) : Expr := .cmp .lt .int a b
private def eq (a b : Expr) : Expr := .cmp .eq .int a b
private def int : Ty := .num .int
private def let_ (x : String) (t : Ty) (e : Expr) : Stmt := .decl x t (some e)
private def inc (x : String) : Stmt := .step (.var x) .int true
private def count (x : String) (k : Int) (body : List Stmt) : Stmt := .loop x .int (n 0) .lt (n k) none 1 body

structure Written where
  name : String
  /-- 確かめる規則 -/
  rule : String
  prog : Prog
  out : List String

/-- 値を持つ変数1つと、配列1つを持つ構造体 -/
private def pair (s : String) : String × List (String × Ty) := (s, [(s!"a{s}", int), (s!"b{s}", .arr 2 int)])
private def pairOf (s : String) : Expr := .agg (.obj s) [n 1, .agg (.arr 2 int) [n 2, n 3]]

private def option : String × List (String × Option Ty) := ("Option<int>", [("Some", some int), ("None", none)])
private def some_ (e : Expr) : Expr := .mk "Option<int>" "Some" [e]
private def none_ : Expr := .mk "Option<int>" "None" []

def written : List Written := [
  { name := "defer_order", rule := "`defer` は、登録の逆順に実行する", out := ["3", "2", "1"]
    prog := { fns := [{ name := "ordered", params := [], body := [.defer (.print [n 1]), .defer (.print [n 2]), .print [n 3]] }], main := [.call .drop "ordered" []] } },
  { name := "defer_block", rule := "`defer` は、宣言したブロックを抜けるたびに実行する", out := ["0", "10", "1", "11"]
    prog := { main := [count "i" 2 [.defer (.print [add (g "i") (n 10)]), .print [g "i"]]] } },
  { name := "defer_return", rule := "`return` の式は、`defer` より前に評価する", out := ["1 5"]
    prog := { globals := [("late", int, n 1)], fns := [{ name := "early", params := [], ret := some int, body := [.defer (.set (.var "late") (n 5)), .ret (some (g "late"))] }]
              main := [.call (.decl "r" int) "early" [], .print [g "r", g "late"]] } },
  { name := "static_keeps", rule := "`static` 変数は、初めの1回だけ初期化し、値を保つ", out := ["11", "12", "13"]
    prog := { fns := [{ name := "ticket", params := [], ret := some int, body := [.static "last" int (n 10), inc "last", .ret (some (g "last"))] }]
              main := [count "i" 3 [.call (.decl "r" int) "ticket" [], .print [g "r"]]] } },
  { name := "switch_one", rule := "`switch` は、一致した `case` だけを実行する", out := ["0", "10", "10", "20", "0"]
    prog := { main := [count "i" 5 [.switch .int (g "i") [([1, 2], [.print [n 10]]), ([3], [.print [n 20]])] [.print [n 0]]]] } },
  { name := "short_circuit", rule := "`&&`、`||`、`?:` は、要る側だけを評価する", out := ["false true 7"]
    prog := { main := [let_ "a" (.arr 2 int) (.agg (.arr 2 int) [n 5, n 6]), let_ "i" int (n 2),
      .print [.and (lt (g "i") (n 2)) (eq (at_ "a" (g "i")) (n 5)), .or (eq (g "i") (n 2)) (eq (at_ "a" (g "i")) (n 5)), .cond (lt (g "i") (n 2)) (at_ "a" (g "i")) (n 7)]] } },
  { name := "copies", rule := "構造体の代入は、中の配列まで複製する", out := ["1 3 9 8"]
    prog := { structs := [pair "Cp"], main := [let_ "p" (.obj "Cp") (pairOf "Cp"), let_ "q" (.obj "Cp") (g "p"),
      .set (.fld (.var "q") "aCp") (n 9), .set (.idx (.fld (.var "q") "bCp") (n 1)) (n 8),
      .print [dot "p" "aCp", .get (.idx (.fld (.var "p") "bCp") (n 1)), dot "q" "aCp", .get (.idx (.fld (.var "q") "bCp") (n 1))]] } },
  { name := "derived_eq", rule := "`#[derive(Eq)]` の `==` は、全てのフィールドを比べる", out := ["true", "false"]
    prog := { eqs := ["Same"], structs := [pair "Same"], main := [let_ "p" (.obj "Same") (pairOf "Same"), let_ "q" (.obj "Same") (g "p"), .print [.same (g "p") (g "q")],
      .step (.idx (.fld (.var "q") "bSame") (n 1)) .int true, .print [.same (g "p") (g "q")]] } },
  { name := "payloads", rule := "`match` は、一致したバリアントのアームだけを実行し、中の値を変数に入れる", out := ["6", "0", "hi!"]
    prog := { enums := [("Figure", [("One", some int), ("Two", none), ("Three", some .str)])]
              main := [[("One", [n 5]), ("Two", []), ("Three", [.str "hi"])].map fun (v, xs) => Stmt.block [let_ s!"e{v}" (.tagged "Figure") (.mk "Figure" v xs),
                .arms (g s!"e{v}") "Figure" [("One", some "k", [.print [add (g "k") (n 1)]]), ("Two", none, [.print [n 0]]), ("Three", some "s", [let_ "t" .str (.cat (g "s") (.str "!")), .print [g "t"]])] none]].flatten } },
  { name := "question", rule := "`式?` は、`None` なら `defer` を実行してから `None` を返す", out := ["3 -1 false 24"]
    prog := { enums := [option], globals := [("steps", int, n 0)]
              fns := [{ name := "half", params := [("x", int)], ret := some (.tagged "Option<int>"), body := [.defer (inc "steps"),
                          .ite (.cmp .ne .int (.bin .mod .int (g "x") (n 2)) (n 0)) [.ret (some none_)] [], .ret (some (some_ (.bin .div .int (g "x") (n 2))))] },
                      { name := "quarter", params := [("x", int)], ret := some (.tagged "Option<int>"), body := [.defer (.upd (.var "steps") .add .int (n 10)),
                          .try_ "h" int "half" [g "x"], .try_ "q" int "half" [g "h"], .ret (some (some_ (g "q")))] }]
              main := [.call (.decl "a" (.tagged "Option<int>")) "quarter" [n 12], .call (.decl "b" (.tagged "Option<int>")) "quarter" [n 6],
                .print [.orElse (.var "a") (n (-1)), .orElse (.var "b") (n (-1)), .isSome (.var "b"), g "steps"]] } },
  { name := "lambda_reads", rule := "ラムダの本体は、外側の変数を、呼び出した時点の値で読む", out := ["6"]
    prog := let body := add (g "x") (g "k")
            { main := [let_ "k" int (n 1), .lambda "f" [("x", int)] body, .set (.var "k") (n 5), .print [.clos "f" ["x"] body [n 1]]] } },
  { name := "iface_copies", rule := "構造体の値をインターフェースの値にすると、複製を包む", out := ["1 7"]
    prog := let body := dot "self" "aHeld"
            { structs := [("Held", [("aHeld", int)])], ifaces := [("Readable", [("reading", [], int)])]
              fns := [{ name := "reading", self := some "Held", iface := some "Readable", params := [], ret := some int, body := [.ret (some body)] }]
              main := [let_ "s" (.obj "Held") (.agg (.obj "Held") [n 1]), let_ "i" (.iface "Readable") (.wrap "Readable" "Held" (g "s")), .set (.fld (.var "s") "aHeld") (n 7),
                .print [.dyn (.var "i") "reading" [] ["Held"] [body] [], dot "s" "aHeld"]] } },
  { name := "pointers", rule := "ポインタを通した代入は、指している変数を変える", out := ["6 5"]
    prog := { fns := [{ name := "exchange", params := [("x", .ptr int), ("y", .ptr int)], body := [let_ "t" int (.get (.deref (.var "x"))), .set (.deref (.var "x")) (.get (.deref (.var "y"))), .set (.deref (.var "y")) (g "t")] }]
              main := [let_ "a" (.arr 2 int) (.agg (.arr 2 int) [n 5, n 6]), .call .drop "exchange" [.addr (.idx (.var "a") (n 0)), .addr (.idx (.var "a") (n 1))], .print [at_ "a" (n 0), at_ "a" (n 1)]] } },
  { name := "for_in_grows", rule := "`for-in` は、長さを反復ごとに読み直す", out := ["1 2 3 4", "10"]
    prog := { main := [let_ "xs" (.slice int) (.agg (.slice int) [n 1, n 2]), let_ "sum" int (n 0),
      .forIn "x" int (.var "xs") [.upd (.var "sum") .add .int (g "x"), .ite (lt (g "x") (n 3)) [.push (.var "xs") (add (g "x") (n 2))] []],
      .print [at_ "xs" (n 0), at_ "xs" (n 1), at_ "xs" (n 2), at_ "xs" (n 3)], .print [g "sum"]] } },
  { name := "loop_control", rule := "`continue` は増分へ進み、`break` は内側のループだけを抜ける", out := ["0 0", "0 2", "1 0", "1 2"]
    prog := { main := [count "i" 2 [count "j" 9 [.ite (eq (g "j") (n 1)) [.cont] [], .ite (eq (g "j") (n 3)) [.brk] [], .print [g "i", g "j"]]]] } },
  { name := "wraps", rule := "あふれた整数は、型の幅で折り返す", out := ["-2147483648 4 255"]
    prog := { main := [let_ "m" int (n 2147483647), inc "m", let_ "u" (.num .utiny) (.lit .utiny 250), .upd (.var "u") .add .utiny (.lit .utiny 10), let_ "z" (.num .utiny) (.lit .utiny 0), .step (.var "z") .utiny false,
      .print [g "m", g "u", g "z"]] } },
  { name := "text_order", rule := "文字列は、コードポイントの順に比べる", out := ["true true false"]
    prog := { main := [let_ "a" .str (.str "a"), let_ "b" .str (.str "ab"), let_ "c" .str (.str "Z"), .print [.scmp .lt (g "a") (g "b"), .scmp .lt (g "c") (g "a"), .scmp .eq (g "a") (g "b")]] } },
  { name := "recursion", rule := "関数の呼び出しごとに、別の変数を持つ", out := ["55"]
    prog := { fns := [{ name := "fib", params := [("x", int)], ret := some int, body := [.ite (lt (g "x") (n 2)) [.ret (some (g "x"))] [],
                .call (.decl "p" int) "fib" [.bin .sub .int (g "x") (n 1)], .call (.decl "q" int) "fib" [.bin .sub .int (g "x") (n 2)], .ret (some (add (g "p") (g "q")))] }]
              main := [.call (.decl "r" int) "fib" [n 10], .print [g "r"]] } }]

-- 評価器の結果が、手で書いた出力になる
#guard written.all fun w => run w.prog == some w.out

def writtenCases : List ExecCase := written.filterMap fun w => (Gen.Imp.toCase s!"written_{w.name}" w.rule w.prog).map fun c => { c with expect := w.out.map fun l => .exact l w.rule }

end CmVerify.Items.Cm.Prog01
