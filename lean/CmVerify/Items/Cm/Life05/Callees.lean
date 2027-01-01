import CmVerify.Gen.Drop.Forms

/-!
# `CM-LIFE-05` の、`move` した値を受け取る関数の種類と、意味論の言語で書けない移動先の検査

- `move` で渡した値の所有者は、呼び出し先の仮引数になり、呼び出し先を抜けるときに1回だけ破棄される
- 移動先が、スライスの要素、インターフェース型の変数、ジェネリック関数の仮引数の場合も、分岐を通る経路と通らない経路を確かめる
-/

namespace CmVerify.Items.Cm.Life05

open CmVerify.Gen
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

def sinkDecl : String := Gen.Drop.function library (sinker res)
def deskDecls : List String := ["struct Desk { int id; }", "impl Desk {\n    void put(Res v) { println(\"put{v.id}\"); }\n    void put_if(int n, Res v) {\n        if (n == 1) {\n            sink_Res(move v);\n        }\n        println(\"left\");\n    }\n}"]

/-- 受け取る関数の種類 -/
def calleeCases : List ExecCase := [
  raw "callee_method" ([sinkDecl] ++ deskDecls) ["Desk d = Desk{id: 1};", "Res a = Res{id: 1};", "d.put(move a);", "println(\"after\");"] ["put1", "D1", "after"],
  raw "callee_method_pointer" ([sinkDecl] ++ deskDecls) ["Desk d = Desk{id: 1};", "Desk* p = &d;", "Res a = Res{id: 1};", "p->put(move a);", "println(\"after\");"] ["put1", "D1", "after"],
  raw "callee_method_if" ([sinkDecl] ++ deskDecls) ["Desk d = Desk{id: 1};", "Res a = Res{id: 1};", "d.put_if(1, move a);", "println(\"after\");"] ["sink", "D1", "left", "after"],
  raw "callee_function_pointer" ["typedef Eat = void*(Res);", sinkDecl] ["Eat f = sink_Res;", "Res a = Res{id: 1};", "f(move a);", "println(\"after\");"] ["sink", "D1", "after"],
  raw "callee_lambda" [] ["auto f = (Res v) => { println(\"lambda{v.id}\"); };", "Res a = Res{id: 1};", "f(move a);", "println(\"after\");"] ["lambda1", "D1", "after"],
  -- 同じ値を、再帰の一番内側まで渡していく
  raw "callee_recursive" ["void descend(Res v, int n) {\n    if (n == 0) {\n        println(\"bottom{v.id}\");\n        return;\n    }\n    descend(move v, n - 1);\n    println(\"up{n}\");\n}"] ["Res a = Res{id: 1};", "descend(move a, 2);", "println(\"after\");"] ["bottom1", "D1", "up1", "up2", "after"],
  -- `defer` の本体の中の `move` は、ブロックを抜けるときに実行される
  raw "callee_defer" [sinkDecl] ["Res a = Res{id: 1};", "Res b = Res{id: 2};", "defer sink_Res(move a);", "println(\"last\");"] ["last", "sink", "D1", "D2"],
  -- 仮引数の一部を返すと、残りの部分は、呼び出し先を抜けるときに破棄される
  raw "callee_field" (Gen.Drop.typeDecls pair ++ ["Res left_of(Pair v) { return move v.x; }"]) ["Pair p = Pair{x: Res{id: 1}, y: Res{id: 2}};", "Res got = left_of(move p);", "println(\"got{got.id}\");", "println(\"after\");"] ["D2", "D0", "got1", "after", "D1"],
  -- 2つの仮引数を、戻り値の構造体へ移す
  raw "callee_pack" (Gen.Drop.typeDecls pair ++ ["Pair pack(Res a, Res b) { return Pair{x: move a, y: move b}; }"]) ["Res a = Res{id: 1};", "Res b = Res{id: 2};", "Pair p = pack(move a, move b);", "println(\"p{p.x.id}{p.y.id}\");", "println(\"after\");"] ["p12", "after", "D2", "D1"],
  -- 別のブロックの、同じ名前の変数は、別の変数である
  raw "callee_sibling" [sinkDecl] ["{", "    Res a = Res{id: 1};", "    sink_Res(move a);", "}", "{", "    Res a = Res{id: 2};", "    println(\"a{a.id}\");", "}", "println(\"after\");"] ["sink", "D1", "a2", "D2", "after"]]

/-- 1つの引数 `n` の関数を、値を変えて呼び出す検査 -/
def branched (name : String) (decls body : List String) (calls : List Int) (expect : List String) : ExecCase :=
  { name
    decls := dedup (resDecls ++ decls) ++ [s!"void {name}(int n) \{\n{"\n".intercalate (Gen.Drop.indent body)}\n}"]
    body := calls.map (s!"{name}({·});") ++ ["println(\"end\");"]
    expect := (expect.map fun l => Line.exact l "本体と破棄の行") ++ [.exact "end" "検査の終わり"] }

def showDecls' : List String := ["interface Show { int peek(); }", "impl Res for Show { int peek() { return self.id; } }"]
def anyDecl : String := "<T> void take_any(T v) { println(\"any\"); }"

/-- 移動先ごとの本体（スライスへ入れた値は、破棄されない） -/
def otherBodies : List (String × List String × List String × List String × List String) := [
  ("push", [], ["Res[] xs = [];", "Res a = Res{id: 1};", "if (n == 1) {", "    xs.push(move a);", "}", "println(\"len{xs.len()}\");"], ["len1"], ["len0", "D1"]),
  ("show", showDecls', ["Res a = Res{id: 1};", "if (n == 1) {", "    Show s = move a;", "    println(\"s{s.peek()}\");", "}", "println(\"after\");"], ["s1", "D1", "after"], ["after", "D1"]),
  ("show_assign", showDecls', ["Show s = Res{id: 5};", "Res a = Res{id: 1};", "if (n == 1) {", "    s = move a;", "}", "println(\"s{s.peek()}\");"], ["D5", "s1", "D1"], ["s5", "D1", "D5"]),
  ("generic", [anyDecl], ["Res a = Res{id: 1};", "if (n == 1) {", "    take_any(move a);", "}", "println(\"after\");"], ["any", "D1", "after"], ["after", "D1"])]

def otherHits : List ExecCase := otherBodies.map fun (name, decls, body, hit, _) => branched s!"hit_{name}" decls body [1] hit
def otherMisses : List ExecCase := otherBodies.map fun (name, decls, body, _, miss) => branched s!"miss_{name}" decls body [0] miss

def calleeBatches : List Batch := [{ name := "callee", cases := calleeCases ++ otherHits }, { name := "miss-other", cases := otherMisses }]

end CmVerify.Items.Cm.Life05
