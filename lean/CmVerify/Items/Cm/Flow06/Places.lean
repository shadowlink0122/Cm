import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-06 のうち、式を書く場所と、枝の値の型

`a && b || c` の形の式を、いろいろな場所に書き、どの場所でも、右側を評価するかどうかが同じになることを確かめる。
三項演算子の枝には、いろいろな型の値を返す関数の呼び出しを書き、選ばれた枝の関数だけが呼ばれることを確かめる。
-/

namespace CmVerify.Items.Cm.Flow06

open CmVerify.Gen.Flow

/-! ## 式を書く場所 -/

/-- 番号を出力して、`v` が `0` かどうかを返す関数 -/
def askText : String := "bool ask(int k, int v) {\n    println(\"ask {k}\");\n    return v != 0;\n}"

/-- `x` の3つのビットを、左から順に調べる式 -/
def mixed (x : String) : String := s!"ask(1, {x} & 4) && ask(2, {x} & 2) || ask(3, {x} & 1)"

/-- `mixed` を評価したときに出る行と、値 -/
def mixedResult (x : Nat) : List String × Bool :=
  let a := x &&& 4 != 0
  let b := x &&& 2 != 0
  (["ask 1"] ++ (if a then ["ask 2"] else []) ++ (if a && b then [] else ["ask 3"]), a && b || x &&& 1 != 0)

/-- `x` を `0` から `7` まで変えて、関数 `at_<name>` を呼び出す検査（`tail` は、式の値と `x` から、最後の行を求める） -/
def atCase (name : String) (body : List String) (tail : Bool → Nat → List String) (decls : List String := []) : ExecCase :=
  let fn := s!"at_{name}"
  written fn ["for (int x = 0; x < 8; x++) {", s!"    {fn}(x);", "}"]
    ((List.range 8).flatMap fun x => (mixedResult x).1 ++ tail (mixedResult x).2 x)
    ([askText] ++ decls ++ [s!"void {fn}(int x) \{\n{"\n".intercalate (body.map ("    " ++ ·))}\n}"])

def placeCases : List ExecCase :=
  let e := mixed "x"
  let plain := fun (b : Bool) (_ : Nat) => [s!"= {b}"]
  let number := fun (b : Bool) (_ : Nat) => [if b then "= 1" else "= 0"]
  [ atCase "init" [s!"bool r = {e};", "println(\"= {r}\");"] plain,
    atCase "assign" ["bool r = false;", s!"r = {e};", "println(\"= {r}\");"] plain,
    atCase "return" ["println(\"= {returning(x)}\");"] plain [s!"bool returning(int x) \{\n    return {e};\n}"],
    atCase "arg" [s!"show({e}, x);"] (fun b x => [s!"= {b} {x}"]) ["void show(bool b, int x) {\n    println(\"= {b} {x}\");\n}"],
    atCase "text" [s!"println(\"= \{{e}}\");"] plain,
    atCase "element" [s!"bool[2] xs = [{e}, true];", "println(\"= {xs[0]} {xs[1]}\");"] fun b _ => [s!"= {b} true"],
    atCase "push" ["bool[] xs = [];", s!"xs.push({e});", "println(\"= {xs[0]} {xs.len()}\");"] fun b _ => [s!"= {b} 1"],
    atCase "field" [s!"Flag f = Flag \{ on: {e}, tail: x };", "println(\"= {f.on} {f.tail}\");"] (fun b x => [s!"= {b} {x}"]) ["struct Flag { bool on; int tail; }"],
    atCase "global" [s!"g_flag = {e};", "println(\"= {g_flag}\");"] plain ["bool g_flag = false;"],
    atCase "not" [s!"bool r = !({e});", "println(\"= {r}\");"] fun b _ => [s!"= {!b}"],
    atCase "equal" [s!"bool r = ({e}) == false;", "println(\"= {r}\");"] fun b _ => [s!"= {!b}"],
    atCase "if" [s!"if ({e}) \{", "    println(\"= 1\");", "} else {", "    println(\"= 0\");", "}"] number,
    -- 先の条件が真なら、`else if` の条件は評価しない（`x` は全て `9` より小さいので、いつも評価する）
    atCase "else_if" ["if (x > 9) {", "    println(\"= 2\");", s!"} else if ({e}) \{", "    println(\"= 1\");", "} else {", "    println(\"= 0\");", "}"] number,
    atCase "while" [s!"while ({e}) \{", "    println(\"= 1\");", "    return;", "}", "println(\"= 0\");"] number,
    atCase "for" [s!"for (int i = 0; {e}; i++) \{", "    println(\"= 1\");", "    return;", "}", "println(\"= 0\");"] number,
    atCase "ternary" [s!"int r = {e} ? 1 : 0;", "println(\"= {r}\");"] number,
    atCase "compound" ["int s = 10;", s!"s += {e} ? 1 : 0;", "println(\"= {s}\");"] fun b _ => [if b then "= 11" else "= 10"],
    atCase "index" ["int[2] xs = [40, 41];", s!"println(\"= \{xs[{e} ? 1 : 0]}\");"] fun b _ => [if b then "= 41" else "= 40"],
    atCase "match_value" [s!"int r = match ({e}) \{ true => 1, false => 0 };", "println(\"= {r}\");"] number,
    atCase "match_statement" [s!"match ({e}) \{", "    true => { println(\"= 1\"); }", "    false => { println(\"= 0\"); }", "}"] number,
    atCase "guard" [s!"int r = match (x) \{ v if {mixed "v"} => 1, _ => 0 };", "println(\"= {r}\");"] number,
    atCase "arm" [s!"bool r = match (x) \{ 9 => true, _ => {e} };", "println(\"= {r}\");"] plain,
    atCase "defer" ["bool r = false;", "{", s!"    defer \{ r = {e}; }", "}", "println(\"= {r}\");"] plain,
    atCase "case" ["bool r = false;", "switch (x) {", s!"    case(3) \{ r = {e}; }", s!"    else \{ r = {e}; }", "}", "println(\"= {r}\");"] plain,
    atCase "method_arg" ["Keep k = Keep { on: false };", s!"k.put({e});", "println(\"= {k.on}\");"] plain
      ["struct Keep { bool on; }", "impl Keep {\n    void put(bool v) { self.on = v; }\n}"],
    atCase "receiver" ["string a = \"a\";", "string b = \"bb\";", s!"println(\"= \{({e} ? a : b).len()}\");"] fun b _ => [if b then "= 1" else "= 2"] ]

/-! ## 枝の値の型 -/

/-- 選ばれた枝の関数だけが呼ばれることを、枝の値の型ごとに確かめる（初期化子、実引数、`return` に書く） -/
def typeCase (t : ValueType) : ExecCase :=
  let mk := s!"make_{t.name}"
  let fn := s!"type_{t.name}"
  let choose := s!"x > 1 ? {mk}(0) : x > 0 ? {mk}(1) : {mk}(2)"
  let picked := fun (x : Nat) => if x > 1 then 0 else if x > 0 then 1 else 2
  { written fn ["for (int x = 0; x < 3; x++) {", s!"    {fn}(x);", "}"] []
      (t.decls ++ [t.showText,
        s!"{t.type} {mk}(int k) \{\n    println(\"make \{k}\");\n    if (k == 0) \{ return {t.source 0}; }\n    if (k == 1) \{ return {t.source 1}; }\n    return {t.source 2};\n}",
        s!"{t.type} {fn}_value(int x) \{\n    return {choose};\n}",
        s!"void {fn}(int x) \{\n    {t.type} v = {choose};\n    {t.show}(v);\n    {t.show}({choose});\n    {t.show}({fn}_value(x));\n}"]) with
    expect := (List.range 3).flatMap fun x => (List.replicate 3 [s!"make {picked x}", t.line (picked x)]).flatten.map fun l => .exact l s!"{fn}({x})" }

def typeCases : List ExecCase := valueTypes.map typeCase

end CmVerify.Items.Cm.Flow06
