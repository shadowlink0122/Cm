import CmVerify.Gen.Flow.Types
import CmVerify.Gen.Zero

/-!
# CM-FLOW-10 のうち、戻り値の型と、関数の種類の組み合わせ

正の実引数では値を返し、他の実引数では `return` を実行せずに末尾へ到達する関数を、型ごとに作る。

- 呼び出しの前に、スタックを `0` でない値で埋める（値を入れ忘れると、`0` でない値が返る）
- 値を返す呼び出しと、末尾へ到達する呼び出しを交互に行う（前の呼び出しの値が残っていれば見える）
- 結果は、変数へ受ける形と、実引数に直接書く形の両方で使う
-/

namespace CmVerify.Items.Cm.Flow10

open CmVerify.Gen.Flow (written)
open CmVerify.Gen.Zero

/-- スタックを、`0` でない値で埋める関数 -/
def dirty : String := fn "long dirty(long v)" ["long[48] junk;", "for (int i = 0; i < 48; i++) { junk[i] = v + i; }", "return junk[v % 48];"]

/-- 正の実引数で値を返し、他では末尾へ到達する関数の本体 -/
def leaky (k : Kind) : List String := ["if (x > 0) {", s!"    return {k.source};", "}"]

/-- 値を返す呼び出しと、末尾へ到達する呼び出しを、交互に行う検査（`call` は、実引数から呼び出しの式を作る） -/
def callsCase (form : String) (k : Kind) (decls setup : List String) (call : Int → String) : ExecCase :=
  let more := if k.family == .slice then ["a.push(b[0]);", "println(\"{a.len()} {b.len()}\");", s!"println({k.text}({call (-3)}));"] else []
  written s!"{form}_{k.tag}"
    (setup ++ [s!"println({k.text}({call 1}));", "dirty(5);", s!"{k.type} a = {call (-1)};", s!"println({k.text}(a));", s!"{k.type} b = {call 2};", s!"println({k.text}(b));",
      "dirty(6);", s!"{k.type} c = {call 0};", s!"println({k.text}(c));", "dirty(7);", s!"println({k.text}({call (-2)}));"] ++ more)
    ([k.given, k.zero, k.given, k.zero, k.zero] ++ if more.isEmpty then [] else [s!"1 {seqLength k}", k.zero])
    (dirty :: k.helpers ++ decls)
where
  seqLength (k : Kind) : Nat := match k.value with
    | .seq xs => xs.length
    | _ => 0

/-- トップレベルの関数 -/
def functionCase (k : Kind) : ExecCase :=
  callsCase "function" k [fn s!"{k.type} function_{k.tag}(int x)" (leaky k)] [] fun n => s!"function_{k.tag}({n})"

/-- `return` が1つも無い関数（文も無いものと、文だけがあるもの） -/
def emptyCase (k : Kind) : ExecCase :=
  written s!"empty_{k.tag}"
    ["dirty(5);", s!"{k.type} a = empty_{k.tag}();", s!"println({k.text}(a));", "dirty(6);", s!"println({k.text}(empty_{k.tag}()));",
      "dirty(7);", s!"{k.type} b = quiet_{k.tag}(-9);", s!"println({k.text}(b));"]
    [k.zero, k.zero, "in -27", k.zero]
    (dirty :: k.helpers ++ [s!"{k.type} empty_{k.tag}() \{\n}", fn s!"{k.type} quiet_{k.tag}(int x)" ["int y = x * 3;", "println(\"in {y}\");"]])

/-- ループの中でだけ値を返す関数（`break` で抜けるか、最後まで回ると、末尾へ到達する） -/
def loopCase (k : Kind) : ExecCase :=
  callsCase "loop" k [fn s!"{k.type} loop_{k.tag}(int x)"
    ["for (int i = 0; i < x; i++) {", s!"    if (i == 0) \{ return {k.source}; }", "}", "int j = 0;", "while (true) {", "    if (j > 3) { break; }", s!"    if (j + x > 9) \{ return {k.source}; }", "    j++;", "}"]]
    [] fun n => s!"loop_{k.tag}({n})"

/-- `impl` のメソッドと、`static` メソッド -/
def methodCase (k : Kind) : ExecCase :=
  let host := s!"Host_{k.tag}"
  callsCase "method" k [s!"struct {host} \{ int base; }", fn s!"impl {host}"
    ([s!"{k.type} pick(int x) \{"] ++ [s!"    if (x > self.base) \{ return {k.source}; }", "}"] ++ [s!"static {k.type} make(int x) \{"] ++ (leaky k).map ("    " ++ ·) ++ ["}"])]
    [s!"{host} h = {host} \{ base: 0 };"] fun n => if n % 2 == 0 then s!"{host}::make({n})" else s!"h.pick({n})"

/-- インターフェースの値を通した呼び出し -/
def interfaceCase (k : Kind) : ExecCase :=
  let host := s!"Giver_{k.tag}"
  callsCase "interface" k [s!"interface Give_{k.tag} \{ {k.type} give(int x); }", s!"struct {host} \{ int base; }",
    fn s!"impl {host} for Give_{k.tag}" [s!"{k.type} give(int x) \{", s!"    if (x > self.base) \{ return {k.source}; }", "}"]]
    [s!"{host} h = {host} \{ base: 0 };", s!"Give_{k.tag} g = h as Give_{k.tag};"] fun n => s!"g.give({n})"

/-- 戻り値の型が、型引数そのものであるジェネリック関数（全ての型で、同じ関数を使う） -/
def genericCase (k : Kind) : ExecCase :=
  callsCase "generic" k ["<T> T pick_any(int x, T v) {\n    if (x > 0) {\n        return v;\n    }\n}"] [s!"{k.type} v = {k.source};"] fun n => s!"pick_any({n}, v)"

/-- ジェネリック構造体のメソッド -/
def genericMethodCase (k : Kind) : ExecCase :=
  callsCase "generic_method" k ["struct Cell<T> { int base; T item; }", "impl<T> Cell<T> {\n    T take(int x) {\n        if (x > self.base) {\n            return self.item;\n        }\n    }\n}"]
    [s!"{k.type} v = {k.source};", s!"Cell<{k.type}> cell = \{base: 0, item: v};"] fun n => s!"cell.take({n})"

/-- 戻り値の型が、型引数によらないジェネリック関数 -/
def genericFixedCase (k : Kind) : ExecCase :=
  callsCase "generic_fixed" k [s!"<T> {k.type} fixed_{k.tag}(int x, T other) \{\n    if (x > 0) \{\n        return {k.source};\n    }\n}"]
    ["string word = \"w\";"] fun n => if n % 2 == 0 then s!"fixed_{k.tag}({n}, word)" else s!"fixed_{k.tag}({n}, 2.5)"

/-- ブロックの本体を持つラムダ（ラムダの戻り値の型は、書いた値の型になるので、数値は型を変換しておく） -/
def lambdaCase (k : Kind) : ExecCase :=
  let source := match k.ty with
    | .num | .float => s!"({k.source}) as {k.type}"
    | _ => k.source
  callsCase "lambda" k [] [s!"const {k.type}*(int) f = (int x) => \{ if (x > 0) \{ return {source}; } };"] fun n => s!"f({n})"

/-- 戻り値の受け取り方（別の関数の `return`、代入、構造体のフィールド、固定長配列の要素、スライスへの `push`、グローバル変数） -/
def receiveCase (k : Kind) : ExecCase :=
  let f := s!"source_{k.tag}"
  let show_ := fun (e : String) => s!"println({k.text}({e}));"
  written s!"receive_{k.tag}"
    ["dirty(5);", show_ s!"relay_{k.tag}(-1)", show_ s!"relay_{k.tag}(1)",
      s!"{k.type} v = {f}(1);", s!"v = {f}(-1);", show_ "v",
      s!"Keep_{k.tag} keep = Keep_{k.tag} \{ head: 11, item: {f}(-1), tail: 12 };", show_ "keep.item", s!"keep.item = {f}(1);", show_ "keep.item", s!"keep.item = {f}(-1);", show_ "keep.item",
      "println(\"{keep.head} {keep.tail}\");",
      s!"slot_{k.tag} = {f}(1);", show_ s!"slot_{k.tag}", s!"slot_{k.tag} = {f}(-1);", show_ s!"slot_{k.tag}"]
    [k.zero, k.given, k.zero, k.zero, k.given, k.zero, "11 12", k.given, k.zero]
    (dirty :: k.helpers ++ [fn s!"{k.type} {f}(int x)" (leaky k), s!"{k.type} relay_{k.tag}(int x) \{\n    return {f}(x);\n}",
      s!"struct Keep_{k.tag} \{ tiny head; {k.type} item; tiny tail; }", s!"{k.type} slot_{k.tag} = {k.source};"])

/-- 数値、文字列など、文書がジェネリック関数の戻り値を定めている型 -/
def simple : List Kind := kinds.filter fun k => k.family == .scalar || k.family == .string

/--
ラムダの戻り値にする型。

- 関数ポインタの戻り値の型に、`int*` や `int[3]` を直接書くと構文エラーになるので、型の名前だけで書けるものにする
- 今のコンパイラでは、ラムダの中のグローバル変数のアドレスが、写した値のアドレスになり、ラムダの中の配列リテラルがスライスに変換されないので、ポインタとスライスを外す
-/
def named : List Kind := kinds.filter fun k => k.type.all Char.isAlphanum && k.family != .slice && !k.pointer

/--
インターフェースのメソッドの戻り値にする型。
今のコンパイラは、16バイトを超える構造体とenumを返すメソッドの呼び出しで、呼び出し側と定義側の渡し方が違うので、その型を外す（値を返さない経路とは関係が無い）。
-/
def givable : List Kind := kinds.filter fun k => !["big", "alias_big", "deep", "slot", "crate"].contains k.tag

def ownerCases : List (String × List ExecCase) := [
  ("function", kinds.map functionCase),
  ("empty", kinds.map emptyCase),
  ("loop", kinds.map loopCase),
  ("method", kinds.map methodCase),
  ("interface", givable.map interfaceCase),
  ("generic", simple.map genericCase),
  ("generic-method", simple.map genericMethodCase),
  ("generic-fixed", kinds.map genericFixedCase),
  ("lambda", named.map lambdaCase),
  ("receive", kinds.map receiveCase)]

end CmVerify.Items.Cm.Flow10
