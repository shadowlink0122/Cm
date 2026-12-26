import CmVerify.Items.Cm.Life06.Kept

/-!
# `CM-LIFE-06` の、今の `cm` で誤る形

1つの検査で、1つの形だけを確かめる。
期待する行は、書ける形なら意味論の言語で書いて評価器で求め、書けない形は直接書く。
-/

namespace CmVerify.Items.Cm.Life06

open CmVerify.Gen
open CmVerify.Spec.Drop
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

/-- 固定長配列の値渡し（呼び出し先を抜けるときに、末尾の要素から破棄する） -/
def arrayForms : List Form := [("res2", Ty.array 2 res, 0), ("pair2", .array 2 pair, 0), ("owner2", .array 2 owner, 0), ("slot2", .array 2 slot, 1), ("grid", .array 3 (.array 2 res), 0)].flatMap fun (tag, t, pick) =>
  let fns := [sinker t, passer t, maker t pick]
  let form := fun (name : String) (body : List Stmt) => { solo s!"array_{name}_{tag}" body with fns := (solo s!"array_{name}_{tag}" body).fns ++ fns }
  [form "move" [.bind "a" t (lit t pick 10), sink t (moved "a"), .say "last"],
    form "literal" [sink t (lit t pick 10), .say "last"],
    form "result" [sink t (call t pick 10), .say "last"],
    form "pass" [.bind "a" t (lit t pick 10), .bind "b" t (pass t (moved "a")), .say "last"]]

/-- `for` の更新式の中の一時の値（更新式の終わりに破棄する） -/
def updateForms : List Form := [
  solo "update_receiver" [.forLoop (.num "i" (.lit 0)) (.less (.var "i") 3) (.addNum "i" (.first (mk 1))) [.tell "i" (.var "i")], .say "last"],
  solo "update_field" [.forLoop (.num "i" (.lit 0)) (.less (.var "i") 3) (.setNum "i" (.plus (.field (mkBy (.var "i")) []) 1)) [.tell "i" (.var "i")], .say "last"],
  solo "update_drop" [.num "i" (.lit 0), .forLoop (.num "j" (.lit 0)) (.less (.var "i") 2) (.discard (mkBy (.var "i"))) [.addNum "i" (.lit 1), .tell "i" (.var "i")], .say "last"],
  solo "update_continue" [.forLoop (.num "i" (.lit 0)) (.less (.var "i") 3) (.addNum "i" (.first (mk 1))) [.bind "a" res (.literal res 0 (.plus (.var "i") 10)), .branch (.same (.var "i") 1) [.cont] none, .tell "i" (.var "i")], .say "last"]]

/-- `?` で抜けるときの、同じ文の中の一時の値（変数より先に破棄する） -/
def questionForms : List Form :=
  let half : Fn := { name := "half_of", params := [("n", none)], kind := .result, body := [.branch (.less (.var "n") 0) [.fail (.var "n")] none, .retNum (.plus (.var "n") 1)] }
  let form := fun (name : String) (body : List Stmt) (calls : List Int) => ({ name, calls := calls.map ([·]), fns := [{ name, params := [("n", none)], kind := .result, body }, half] } : Form)
  [form "question_receiver" [local' "a" 1, .attempt "x" "half_of" [.num (.first (mkBy (.var "n")))], .tell "x" (.var "x"), .retNum (.var "x")] [-5],
    form "question_field" [local' "a" 1, .attempt "x" "half_of" [.num (.field (made owner 0 (.var "n")) [0])], .tell "x" (.var "x"), .retNum (.var "x")] [-5],
    form "question_loop" [.forLoop (.num "i" (.lit 0)) (.less (.var "i") 3) (.addNum "i" (.lit 1)) [local' "a" 1, .addNum "n" (.lit (-1)), .attempt "x" "half_of" [.num (.first (mkBy (.var "n")))], .tell "x" (.var "x")], .retNum (.lit 0)] [1]]

/-- 関数の戻り値の、配列のフィールドの要素や、フィールドのメソッドを使う文（文の終わりに破棄する） -/
def partCases : List ExecCase := [
  (solo "part_element" [.num "k" (.field (call rack 0 1) [0, 1]), .tell "k" (.var "k"), .say "last"]).toCase,
  (solo "part_inner" [.num "k" (.field (call rack 0 1) [1, 0, 0]), .tell "k" (.var "k"), .say "last"]).toCase,
  -- フィールドのメソッド、要素のメソッド
  (solo "part_method" [.num "k" (.field (call pair 0 1) [0]), .tell "k" (.var "k"), .say "last"]).rewrite [("make_Pair(1).x.id", "make_Pair(1).x.first()")],
  (solo "part_element_method" [.num "k" (.field (call rack 0 1) [0, 1]), .tell "k" (.var "k"), .say "last"]).rewrite [("make_Rack(1).rs[1].id", "make_Rack(1).rs[1].first()")],
  -- スライスのフィールドの長さと要素
  raw "part_slice_length" ["struct Bundle { int id; int[] items; }", "impl Bundle { ~self() { println(\"N{self.id}\"); } }", "Bundle make_Bundle(int n) { return Bundle{id: n, items: [n, n + 10]}; }"] ["int k = make_Bundle(1).items.len() as int;", "println(\"k{k}\");", "println(\"last\");"] ["N1", "k2", "last"],
  raw "part_slice_element" ["struct Bundle { int id; int[] items; }", "impl Bundle { ~self() { println(\"N{self.id}\"); } }", "Bundle make_Bundle(int n) { return Bundle{id: n, items: [n, n + 10]}; }"] ["int k = make_Bundle(1).items[1];", "println(\"k{k}\");", "println(\"last\");"] ["N1", "k11", "last"]]

/-- 演算子のオペランドと結果（演算子の仮引数は、デストラクタの無い型にして、オペランドの複製を避ける） -/
def operandCases : List ExecCase :=
  let sum := ["struct Sum { int id; }", "impl Sum {\n    ~self() { println(\"S{self.id}\"); }\n    int first() { return self.id; }\n    operator Sum +(int k) { return Sum{id: self.id + k}; }\n}", "Sum make_Sum(int n) { return Sum{id: n}; }"]
  let key := ["struct Key { int k; }", "impl Key { operator bool ==(Res o) { return self.k == o.id; } }"]
  [raw "operand_left" ["struct Mark { int id; }", "impl Mark {\n    ~self() { println(\"M{self.id}\"); }\n    operator bool ==(int k) { return self.id == k; }\n}", "Mark make_Mark(int n) { return Mark{id: n}; }"] ["bool q = make_Mark(1) == 1;", "println(\"{q}\");", "println(\"last\");"] ["M1", "true", "last"],
    raw "operand_right" key ["Key k = Key{k: 1};", "bool q = k == make_Res(1);", "println(\"{q}\");", "println(\"last\");"] ["D1", "true", "last"],
    raw "operand_move" key ["Key k = Key{k: 1};", "Res a = Res{id: 1};", "bool q = k == move a;", "println(\"{q}\");", "println(\"last\");"] ["D1", "true", "last"],
    raw "result_receiver" sum ["Sum a = Sum{id: 1};", "int k = (a + 5).first();", "println(\"k{k}\");", "println(\"last\");"] ["S6", "k6", "last", "S1"],
    raw "result_field" sum ["Sum a = Sum{id: 1};", "int k = (a + 5).id;", "println(\"k{k}\");", "println(\"last\");"] ["S6", "k6", "last", "S1"],
    raw "result_drop" sum ["Sum a = Sum{id: 1};", "a + 5;", "println(\"last\");"] ["S6", "last", "S1"],
    raw "result_chain" sum ["Sum a = Sum{id: 1};", "Sum b = a + 5 + 10;", "println(\"b{b.id}\");", "println(\"last\");"] ["S6", "b16", "last", "S16", "S1"]]

/-- 演算子の本体 -/
def operatorCases : List ExecCase :=
  let home : Home :=
    { name := "operator"
      decls := fun ls => [inImpl "impl HomeO for Eq" "operator bool ==(HomeO o)" ("    int n = o.k;" :: ls.map fun l => (l.replace "return 0;" "return false;").replace "return 1;" "return true;")]
      setup := ["HomeO h = HomeO{k: 5};"], call := fun k => s!"(h == HomeO\{k: {k}} ? 1 : 0)" }
  [("local", [local' "a" 1, .say "last", .retNum (.lit 1)], [0]), ("block", [.block [local' "a" 1, .say "in"], .say "last", .retNum (.lit 1)], [0]),
    ("loop", [.forLoop (.num "i" (.lit 0)) (.less (.var "i") 2) (.addNum "i" (.lit 1)) [.bind "a" res (.literal res 0 (.var "i"))], .say "last", .retNum (.lit 1)], [0]),
    ("temporary", [.num "k" (.first (mk 1)), .tell "k" (.var "k"), .say "last", .retNum (.lit 1)], [0]), ("early", [local' "a" 1, .branch (is 1) [.say "early", .retNum (.lit 1)] none, .say "last", .retNum (.lit 0)], [0, 1])].map
    fun (name, body, calls) =>
      let f := s!"operator_{name}"
      let c := homeCase f { home with decls := fun ls => [s!"struct HomeO_{name} \{ int k; }"] ++ (home.decls ls).map (·.replace "HomeO" s!"HomeO_{name}"), setup := home.setup.map (·.replace "HomeO" s!"HomeO_{name}"), call := fun k => (home.call k).replace "HomeO" s!"HomeO_{name}" } body calls
      c

/-- `move` で初期化した変数（変数の宣言の位置で、破棄の順序と時点が決まる） -/
def rebindForms : List Form := [
  solo "rebind_order" [local' "a" 1, local' "b" 2, .bind "c" res (moved "a"), .say "last"],
  solo "rebind_block" [local' "a" 1, .block [.bind "c" res (moved "a"), .say "in"], .say "last"],
  solo "rebind_loop" [.forLoop (.num "i" (.lit 0)) (.less (.var "i") 2) (.addNum "i" (.lit 1)) [.bind "a" res (.literal res 0 (.plus (.var "i") 10)), .bind "b" res (.literal res 0 (.plus (.var "i") 20)), .bind "c" res (moved "a"), .tell "i" (.var "i")], .say "last"],
  solo "rebind_owner" [.bind "a" owner (lit owner 0 1), local' "b" 5, .bind "c" owner (moved "a"), .say "last"],
  solo "rebind_array" [.bind "a" (.array 3 res) (lit (.array 3 res) 0 1), local' "b" 5, .bind "c" (.array 3 res) (moved "a"), .say "last"],
  solo "rebind_enum" [.bind "a" slot (lit slot 1 1), local' "b" 5, .bind "c" slot (moved "a"), .say "last"],
  { name := "rebind_param"
    fns := [{ name := "rebind_param", body := [.call "rebind_param_of" [.own (r 1)], .say "last"] }, { name := "rebind_param_of", params := [("v", some res)], body := [local' "b" 2, .bind "c" res (moved "v"), .say "in"] }] }]

/-- 入れ子の配列リテラルの中の `move`（1つの検査を、1つのプログラムにする） -/
def nestedForms : List Form := [
  solo "nested_array" [local' "a" 1, .bind "g" (.array 2 (.array 2 res)) (.build (.array 2 (.array 2 res)) 0 0 [lit (.array 2 res) 0 5, .build (.array 2 res) 0 0 [r 7, moved "a"]]), .say "last"]]

/-- ジェネリック関数の引数に直接書いた値（関数を抜けるときに破棄する） -/
def literalCases : List ExecCase :=
  let take := fun (k : String) => s!"<T> void take_{k}(T v) \{ println(\"take\"); }"
  [raw "literal_record" [take "record"] ["take_record(Res{id: 1});", "println(\"last\");"] ["take", "D1", "last"],
    raw "literal_enum" (Gen.Drop.typeDecls slot ++ [take "enum"]) ["take_enum(Slot::Full(Res{id: 1}));", "println(\"last\");"] ["take", "D1", "last"],
    raw "literal_static" (plant ++ [take "static"]) ["take_static(Plant::create(1));", "println(\"last\");"] ["take", "D1", "last"],
    raw "literal_generic" ["<T> T echo(T v) { return move v; }", take "generic"] ["take_generic(echo(make_Res(1)));", "println(\"last\");"] ["take", "D1", "last"],
    raw "literal_ternary" [take "ternary"] ["int c = 1;", "take_ternary(c == 1 ? make_Res(1) : make_Res(2));", "println(\"last\");"] ["take", "D1", "last"],
    -- 同じ関数の、ほかの呼び出しで `move` した値も破棄する
    raw "literal_shared" [take "shared"] ["Res a = Res{id: 1};", "take_shared(move a);", "println(\"one\");", "take_shared(Res{id: 2});", "println(\"last\");"] ["take", "D1", "one", "take", "D2", "last"]]

/-- `Option` と `Result` の `match` の束縛（値を所有しないので、枝の終わりには破棄しない。ジェネリック型に内包された値なので、最後まで破棄しない） -/
def payloadCases : List ExecCase :=
  let look := fun (e label : String) => s!"match ({e}) \{ Option::Some(q) => \{ println(\"{label}\{q.id}\"); } Option::None => \{ println(\"none\"); } }"
  [raw "payload_option" [] ["Option<Res> o = Option::Some(make_Res(1));", look "o" "a", look "o" "b", "println(\"last\");"] ["a1", "b1", "last"],
    raw "payload_result" [] ["Result<Res, int> o = Result::Ok(make_Res(1));", "match (o) { Result::Ok(q) => { println(\"a{q.id}\"); } Result::Err(e) => { println(\"e{e}\"); } }", "println(\"last\");"] ["a1", "last"],
    raw "payload_error" [] ["Result<int, Res> o = Result::Err(make_Res(1));", "match (o) { Result::Ok(q) => { println(\"a{q}\"); } Result::Err(e) => { println(\"e{e.id}\"); } }", "println(\"last\");"] ["e1", "last"],
    raw "payload_generic" ["enum Maybe<T> { Nothing, Just(T) }"] ["Maybe<Res> o = Maybe::Just(make_Res(1));", "match (o) { Maybe::Just(q) => { println(\"a{q.id}\"); } Maybe::Nothing => { println(\"none\"); } }", "println(\"last\");"] ["a1", "last"],
    raw "payload_argument" [s!"void look_option(Option<Res> v) \{\n    {look "v" "p"}\n}"] ["Option<Res> o = Option::Some(make_Res(1));", "look_option(move o);", "println(\"last\");"] ["p1", "last"]]

/-- 2つ以上のブロックから、一度に抜ける文（内側のブロックの `defer` と変数、外側のブロックの `defer` と変数の順に実行する） -/
def exitForms : List Form :=
  let nest := fun (leave : List Stmt) => [Stmt.forLoop (.num "i" (.lit 0)) (.less (.var "i") 2) (.addNum "i" (.lit 1)) ([local' "a" 1, .defer (.say "outer"), .block ([local' "b" 2, .defer (.say "inner")] ++ leave ++ [.say "never"])]), .say "last"]
  [solo "exit_return" [local' "a" 1, .defer (.say "outer"), .block [local' "b" 2, .defer (.say "inner"), .branch (is 1) [.ret] none, .say "in"], .say "last"] [1],
    solo "exit_break" (nest [.branch (is 1) [.brk] none]) [1], solo "exit_continue" (nest [.branch (is 1) [.cont] none]) [1],
    { name := "exit_question", calls := [[-1]]
      fns := [{ name := "exit_question", params := [("n", none)], kind := .result, body := [local' "a" 1, .defer (.say "outer"), .block [local' "b" 2, .defer (.say "inner"), .attempt "x" "exit_question_of" [.num (.var "n")], .tell "x" (.var "x")], .retNum (.lit 0)] },
        { name := "exit_question_of", params := [("n", none)], kind := .result, body := [.branch (.less (.var "n") 0) [.fail (.var "n")] none, .retNum (.var "n")] }] }]

/-- 固定長配列の戻り値の一時の値 -/
def arrayResultForms : List Form := [
  solo "array_result_drop" [.discard (call (.array 3 res) 0 1), .say "last"],
  solo "array_result_field" [.num "k" (.field (call (.array 3 res) 0 1) [1]), .tell "k" (.var "k"), .say "last"]]

/-- グローバル変数への代入（旧い値を、代入の時点で破棄する。プログラムの終わりの破棄は、確かめない） -/
def globalCases : List ExecCase := [
  raw "global_whole" ["Res g_whole = Res{id: 1};"] ["g_whole = Res{id: 2};", "println(\"g{g_whole.id}\");", "g_whole = make_Res(3);", "println(\"last\");"] ["D1", "g2", "D2", "last"],
  raw "global_field" (Gen.Drop.typeDecls pair ++ ["Pair g_pair = Pair{x: Res{id: 1}, y: Res{id: 2}};"]) ["g_pair.y = make_Res(3);", "println(\"g{g_pair.x.id} {g_pair.y.id}\");", "println(\"last\");"] ["D2", "g1 3", "last"],
  raw "global_element" ["Res[2] g_row = [Res{id: 1}, Res{id: 2}];"] ["g_row[1] = make_Res(3);", "println(\"g{g_row[0].id} {g_row[1].id}\");", "println(\"last\");"] ["D2", "g1 3", "last"]]

/-- 1つのプログラムにまとめられる検査 -/
def defectCases : List ExecCase :=
  (arrayForms ++ arrayResultForms ++ updateForms ++ questionForms ++ rebindForms ++ exitForms).map Form.toCase ++ partCases ++ operandCases ++ operatorCases ++ literalCases ++ payloadCases ++ globalCases

/-- 1つずつ別のプログラムにする検査（今の `cm` では、コンパイルエラーになる） -/
def aloneCases : List ExecCase := nestedForms.map Form.toCase

#guard (defectCases ++ aloneCases).all (!·.expect.isEmpty)

end CmVerify.Items.Cm.Life06
