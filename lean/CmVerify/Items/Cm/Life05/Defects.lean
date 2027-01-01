import CmVerify.Items.Cm.Life05.Places
import CmVerify.Items.Cm.Life05.Rejects

/-!
# `CM-LIFE-05` の、今の `cm` で誤る形

1つの検査で、1つの形だけを確かめる。
-/

namespace CmVerify.Items.Cm.Life05

open CmVerify.Gen
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

/-! ## ポインタの指す先と `self` の全体の `move` -/

def wholeDecls : List String := [Gen.Drop.function library (sinker res), "impl Res {\n    Res with_id(int n) {\n        self.id = n;\n        return move self;\n    }\n}"]

/-- 取り出した場所にゼロ値が残り、取り出した値と、ゼロ値が、1回ずつ破棄される -/
def wholeCases : List ExecCase := [
  raw "deref_move" [Gen.Drop.function library (sinker res)] ["Res a = Res{id: 1};", "Res* p = &a;", "sink_Res(move *p);", "println(\"a{a.id}\");", "println(\"after\");"] ["sink", "D1", "a0", "after", "D0"],
  raw "deref_init" [] ["Res a = Res{id: 1};", "Res* p = &a;", "Res b = move *p;", "println(\"a{a.id} b{b.id}\");", "println(\"after\");"] ["a0 b1", "after", "D1", "D0"],
  raw "deref_parameter" [Gen.Drop.function library (sinker res), "void steal(Res* p) {\n    sink_Res(move *p);\n}"] ["Res a = Res{id: 1};", "steal(&a);", "println(\"a{a.id}\");", "println(\"after\");"] ["sink", "D1", "a0", "after", "D0"],
  raw "deref_element" [Gen.Drop.function library (sinker res)] ["Res[2] xs = [Res{id: 1}, Res{id: 2}];", "Res* p = &xs[1];", "sink_Res(move *p);", "println(\"x{xs[1].id}\");", "println(\"after\");"] ["sink", "D2", "x0", "after", "D0", "D1"],
  raw "deref_pair" (Gen.Drop.typeDecls pair ++ [Gen.Drop.function library (sinker pair)]) ["Pair a = Pair{x: Res{id: 1}, y: Res{id: 2}};", "Pair* p = &a;", "sink_Pair(move *p);", "println(\"a{a.x.id}{a.y.id}\");", "println(\"after\");"] ["sink", "D2", "D1", "a00", "after", "D0", "D0"],
  raw "self_move" wholeDecls ["Res a = Res{id: 1};", "Res b = a.with_id(40);", "println(\"a{a.id} b{b.id}\");", "println(\"after\");"] ["a0 b40", "after", "D40", "D0"],
  raw "self_move_temporary" wholeDecls ["Res b = make_Res(1).with_id(50);", "println(\"b{b.id}\");", "println(\"after\");"] ["D0", "b50", "after", "D50"]]

/-! ## 検査から漏れている `move` -/

/-- ループの中で繰り返し評価する場所の `move` -/
def loopHeadRejects : List ExecCase := [
  bad "loop_while_condition" (loopMove "a") ["Res a = Res{id: 1};", "int n = 0;", "while (more(move a, n)) {", "    n++;", "}"] ["bool more(Res v, int n) {\n    println(\"more\");\n    return n < 2;\n}"],
  bad "loop_while_condition_inner" (loopMove "a") ["for (int i = 0; i < 2; i++) {", "    int a = i;", "    int n = 0;", "    while (plus(move a) > n) {", "        n++;", "    }", "}"],
  bad "loop_head" (loopMove "a") ["int n = 0;", "for (Res a = Res{id: 1}; n < 2; n++) {", "    sink(move a);", "}"],
  bad "loop_head_string" (loopMove "a") ["int n = 0;", "for (string a = \"abc\"; n < 2; n++) {", "    string b = move a;", "    println(b);", "}"],
  bad "loop_head_counter" (loopMove "a") ["for (int a = 0; a < 2; a++) {", "    int b = move a;", "    println(\"{b}\");", "}"]]

/-- 右辺で `move` した変数への代入 -/
def reassignRejects : List ExecCase :=
  let moved := "Cannot assign to moved variable 'a'"
  [ bad "reassign_call" moved ["Res a = Res{id: 1};", "a = renew(move a);"] ["Res renew(Res v) {\n    return Res{id: v.id + 1};\n}"],
    bad "reassign_itself" moved ["Res a = Res{id: 1};", "a = move a;"],
    bad "reassign_number" moved ["int a = 1;", "a = plus(move a);"],
    bad "reassign_parameter" moved ["again(Res{id: 1});"] ["Res renew(Res v) {\n    return Res{id: v.id + 1};\n}", "void again(Res a) {\n    a = renew(move a);\n}"]]

/-- `move` する関数を呼び出さないプログラムの、グローバル変数の使用（受理する） -/
def globalCases : List ExecCase := [
  { name := "global_not_called", decls := ["int g_source = 5;", "void steal() {\n    int x = move g_source;\n    println(\"stole {x}\");\n}", "void global_not_called() {\n    println(\"g{g_source}\");\n}"]
    body := ["global_not_called();"], expect := [.exact "g5" "`move` する関数を呼び出していないグローバル変数の値"] }]

def defectBatches : List Batch :=
  [{ name := "whole", cases := wholeCases }, { name := "loop-head", cases := loopHeadRejects }, { name := "reassign", cases := reassignRejects }, { name := "global", cases := globalCases }]

end CmVerify.Items.Cm.Life05
