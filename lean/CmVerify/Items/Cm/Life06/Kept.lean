import CmVerify.Items.Cm.Life06.Homes

/-!
# `CM-LIFE-06` の、インターフェース型の変数、ジェネリック関数の引数、破棄しない値の検査

- インターフェース型の変数が保持する値は、再代入とスコープの終わりに、1回ずつ破棄する
- ジェネリック関数へ `move` で渡した値は、呼び出し先を抜けるときに破棄する
- 文書が「破棄しない」と書いている値（スライスの要素、ジェネリック型に内包された値、共有されうるインターフェース値など）は、1回も破棄しない
-/

namespace CmVerify.Items.Cm.Life06

open CmVerify.Gen
open CmVerify.Spec.Drop
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

/-! ## インターフェース型の変数 -/

def showDecls : List String := ["interface Show { int peek(); }", "impl Res for Show { int peek() { return self.id; } }"]

/-- `Res s` を `Show s` に変えた検査（保持する値の破棄の時点は、構造体の変数と同じである） -/
def showForms : List Form := [
  solo "show_locals" [local' "a" 1, .bind "s" res (mk 2), .tell "s" (.id (at' "s")), local' "b" 3, .say "last"],
  solo "show_literal" [.bind "s" res (r 1), .tell "s" (.id (at' "s")), .say "last"],
  solo "show_move" [local' "a" 1, .bind "s" res (moved "a"), .tell "s" (.id (at' "s")), .say "last"],
  -- 再代入は、右辺を評価した後に、旧い値を破棄する
  solo "show_assign" [.bind "s" res (mk 1), .set (at' "s") (mk 2), .tell "s" (.id (at' "s")), local' "a" 3, .set (at' "s") (moved "a"), .say "one", .forLoop (.num "i" (.lit 0)) (.less (.var "i") 2) (.addNum "i" (.lit 1)) [.set (at' "s") (mkBy (.plus (.var "i") 10)), .tell "i" (.var "i")], .say "last"],
  solo "show_block" [local' "a" 1, .block [.bind "s" res (mk 2), .say "in"], .say "last"],
  { name := "show_loop", calls := [[0], [1], [2]]
    fns := [{ name := "show_loop", params := [("n", none)], kind := .num, body := [local' "a" 1, .forLoop (.num "i" (.lit 0)) (.less (.var "i") 3) (.addNum "i" (.lit 1))
      [.bind "s" res (mkBy (.plus (.var "i") 10)), .branch (.same (.var "i") 0) [.cont] none, .branch (is 1) [.brk] none, .branch (is 2) [.retNum (.lit 7)] none, .tell "s" (.id (at' "s"))], .retNum (.lit 0)] }] },
  solo "show_defer" [local' "a" 1, .bind "s" res (mk 2), .defer (.say "d"), .say "last"]]

def showCases : List ExecCase := (showForms.map fun f =>
  f.rewrite ([("Res s = ", "Show s = ")] ++ (if f.name == "show_block" || f.name == "show_defer" then [] else [("s.id", "s.peek()")])) showDecls) ++ [
  -- 型の違う値への入れ替え
  raw "show_other" (showDecls ++ Gen.Drop.typeDecls wide ++ ["impl Wide for Show { int peek() { return self.id + 100; } }"])
    ["Show s = make_Res(1);", "println(\"s{s.peek()}\");", "s = Wide{id: 2, a: -5000000001, b: 2.5};", "println(\"s{s.peek()}\");", "s = make_Res(3);", "println(\"last\");"] ["s1", "D1", "s102", "W2", "last", "D3"]]

/-! ## ジェネリック関数の引数 -/

/-- ジェネリック関数へ渡した値（関数ごとに、別の名前にする） -/
def genericCases : List ExecCase := [
  -- `move` と、関数の戻り値
  raw "generic_move" ["<T> void take_move(T v) { println(\"take\"); }"] ["Res a = Res{id: 1};", "Res b = Res{id: 2};", "take_move(move a);", "println(\"one\");", "take_move(make_Res(3));", "println(\"last\");"] ["take", "D1", "one", "take", "D3", "last", "D2"],
  raw "generic_two" ["<T, U> void take_two(T v, U w) { println(\"take\"); }"] ["Res a = Res{id: 1};", "take_two(move a, 5);", "println(\"last\");"] ["take", "D1", "last"],
  raw "generic_pass" ["<T> T pass_on(T v) { println(\"pass\"); return move v; }"] ["Res a = Res{id: 1};", "Res b = pass_on(move a);", "println(\"b{b.id}\");", "println(\"last\");"] ["pass", "b1", "last", "D1"],
  -- 本体が引数の値を使う関数へ渡した値は、破棄しない
  raw "generic_used" (showDecls ++ ["<T: Show> void take_used(T v) { println(\"used{v.peek()}\"); }"]) ["Res a = Res{id: 1};", "take_used(move a);", "println(\"last\");"] ["used1", "last"],
  -- `move` を付けない呼び出しがあると、同じ型引数の呼び出しで渡した値は、破棄しない
  raw "generic_copied" ["<T> void take_copied(T v) { println(\"take\"); }"] ["Res a = Res{id: 1};", "Res b = Res{id: 2};", "take_copied(move a);", "println(\"one\");", "take_copied(b);", "println(\"last\");"] ["take", "one", "take", "last", "D2"]]

/-! ## 破棄しない値 -/

def titled : List String := ["int g_kept = 7;", "struct Titled { int id; string name; int* p; }",
  "impl Titled {\n    ~self() { println(\"T{self.id}\"); }\n    string title() { return self.name; }\n    int* place() { return self.p; }\n}",
  "Titled make_Titled(int n) { return Titled{id: n, name: \"abc\", p: &g_kept}; }"]

def keptCases : List ExecCase := [
  -- 動的スライスの要素
  raw "kept_slice" [] ["Res a = Res{id: 1};", "Res[] xs = [];", "xs.push(move a);", "xs.push(make_Res(2));", "xs.push(Res{id: 3});", "Res[] ys = [Res{id: 4}, Res{id: 5}];", "println(\"n{xs.len()} {ys.len()}\");", "println(\"last\");"] ["n3 2", "last"],
  raw "kept_slice_write" [] ["Res[] xs = [Res{id: 1}, Res{id: 2}];", "xs[0] = make_Res(3);", "xs[1] = Res{id: 4};", "xs = [Res{id: 5}, Res{id: 6}];", "println(\"x{xs[0].id}\");", "xs.clear();", "println(\"last\");"] ["x5", "last"],
  raw "kept_slice_field" ["struct Crate { int id; Res[] rs; }", "impl Crate { ~self() { println(\"C{self.id}\"); } }"] ["Crate c = Crate{id: 1, rs: [Res{id: 2}, Res{id: 3}]};", "println(\"last\");"] ["last", "C1"],
  -- スライスから取り出した値は、受け取った変数が持つ
  raw "kept_slice_pop" [] ["Res[] xs = [Res{id: 1}, Res{id: 2}];", "Res a = xs.pop();", "println(\"a{a.id}\");", "println(\"last\");"] ["a2", "last", "D2"],
  -- ジェネリック型に内包された値
  raw "kept_generic" ["struct Cell<T> { T value; }", "struct Couple<A, B> { A a; B b; }"] ["Res a = Res{id: 1};", "Cell<Res> c = Cell<Res>{value: move a};", "Couple<int, Res> d = Couple<int, Res>{a: 5, b: Res{id: 2}};", "println(\"c{c.value.id} {d.b.id}\");", "println(\"last\");"] ["c1 2", "last"],
  raw "kept_option" [] ["Res a = Res{id: 1};", "Option<Res> o = Option::Some(move a);", "Result<Res, int> q = Result::Ok(make_Res(2));", "Option<Res> z = Option::None;", "println(\"last\");"] ["last"],
  -- 複製したインターフェース値と、引数へ渡したインターフェース値
  raw "kept_show_copy" showDecls ["Show s = make_Res(1);", "Show t = s;", "println(\"t{t.peek()}\");", "println(\"last\");"] ["t1", "last"],
  raw "kept_show_argument" (showDecls ++ ["void look_show(Show v) { println(\"v{v.peek()}\"); }"]) ["Show s = make_Res(1);", "look_show(s);", "println(\"last\");"] ["v1", "last"],
  -- 文字列とポインタを返すメソッドのレシーバ
  raw "kept_string_result" titled ["println(\"{make_Titled(1).title()}\");", "string s = make_Titled(2).title();", "println(\"{s}\");", "println(\"last\");"] ["abc", "abc", "last"],
  raw "kept_pointer_result" titled ["int* p = make_Titled(1).place();", "println(\"{*p}\");", "println(\"last\");"] ["7", "last"],
  -- ポインタのフィールドが指す値
  raw "kept_pointer" ["struct Handle { int id; Res* to; }", "impl Handle { ~self() { println(\"H{self.id}\"); } }"] ["Res a = Res{id: 1};", "{", "    Handle h = Handle{id: 2, to: &a};", "    println(\"h{h.to->id}\");", "}", "println(\"last\");"] ["h1", "H2", "last", "D1"],
  -- クロージャがキャプチャした値は、外側の変数だけが破棄する
  raw "kept_capture" [] ["Res a = Res{id: 1};", "{", "    const int*(int) f = (int x) => { return a.id + x; };", "    println(\"f{f(5)} {f(6)}\");", "}", "println(\"last\");"] ["f6 7", "last", "D1"]]

#guard showCases.all (!·.expect.isEmpty)

end CmVerify.Items.Cm.Life06
