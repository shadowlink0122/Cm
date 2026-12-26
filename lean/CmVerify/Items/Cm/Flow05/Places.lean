import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-05 のうち、アームの値の型と、式形式の `match` を書く場所

アームの値の型ごとに、式形式の `match` を8つの場所に書き、どのアームの値になるかを、実行時の値で確かめる。
他の場所は、1つか2つの型で確かめる。
-/

namespace CmVerify.Items.Cm.Flow05

open CmVerify.Gen.Flow

/-- 式形式の `match` を書く場所 -/
inductive Place where
  /-- `return match … ;` -/
  | ret
  /-- 変数の初期化子 -/
  | init
  /-- 代入の右辺 -/
  | assign
  /-- 関数の実引数 -/
  | arg
  /-- 配列リテラルの要素 -/
  | element
  /-- 構造体リテラルのフィールド -/
  | field
  /-- 別の `match` のアームの値 -/
  | nested
  /-- 三項演算子の枝 -/
  | branch
  deriving Repr, BEq

def Place.all : List (Place × String) :=
  [(.ret, "return"), (.init, "init"), (.assign, "assign"), (.arg, "arg"), (.element, "element"), (.field, "field"), (.nested, "nested"), (.branch, "branch")]

/-- `n` が `0`、`1`、`2` か `3`、それ以外のときに、それぞれ `0` 番目から `3` 番目の値になる `match` -/
def picking (t : ValueType) : String :=
  s!"match (n) \{ 0 => {t.source 0}, 1 => {t.source 1}, 2 | 3 => {t.source 2}, _ => {t.source 3} }"

/-- 入力ごとの、選ばれる値の番号 -/
def chosen : List (Int × Nat) := [(0, 0), (1, 1), (2, 2), (3, 2), (4, 3), (-1, 3)]

/-- 型と場所の検査 -/
def placeCase (t : ValueType) (p : Place) (placeName : String) : ExecCase :=
  let name := s!"{t.name}_{placeName}"
  let fn := s!"pick_{name}"
  let m := picking t
  let shown := s!"{t.show}(x);"
  let body := match p with
    | .ret => [s!"{t.type} {fn}_value(int n) \{ return {m}; }", s!"void {fn}(int n) \{ {t.type} x = {fn}_value(n); {shown} }"]
    | .init => [s!"void {fn}(int n) \{ {t.type} x = {m}; {shown} }"]
    | .assign => [s!"void {fn}(int n) \{ {t.type} x = {t.source 3}; x = {m}; {shown} }"]
    | .arg => [s!"void {fn}(int n) \{ {t.show}({m}); }"]
    | .element => [s!"void {fn}(int n) \{ {t.type}[2] xs = [{m}, {t.source 1}]; {t.show}(xs[0]); {t.show}(xs[1]); }"]
    | .field =>
      [s!"struct Box_{name} \{ {t.type} item; int tail; }",
        s!"void {fn}(int n) \{ Box_{name} b = Box_{name} \{ item: {m}, tail: 77 }; {t.show}(b.item); println(\"tail \{b.tail}\"); }"]
    | .nested => [s!"void {fn}(int n) \{ {t.type} x = match (n) \{ 9 => {t.source 1}, 8 => {m}, k if k > 1 => {m}, _ => {m} }; {shown} }"]
    | .branch => [s!"void {fn}(int n) \{ {t.type} x = n < 9 ? {m} : {t.source 1}; {shown} }"]
  let after := match p with
    | .element => [t.line 1]
    | .field => ["tail 77"]
    | _ => []
  { written name (chosen.map fun (n, _) => s!"{fn}({n});") (chosen.flatMap fun (_, k) => t.line k :: after) (t.decls ++ [t.showText] ++ body) with
    expect := chosen.flatMap fun (n, k) => (t.line k :: after).map fun l => Line.exact l s!"{fn}({n})" }

def placeCases : List ExecCase :=
  valueTypes.flatMap fun t => Place.all.map fun (p, name) => placeCase t p name

/-! ## 他の場所 -/

/-- `n` を `0` から `3` まで変えて、`body` を実行する検査（`lines` は、`n` ごとの行。`setup` は、ループの前の文） -/
def atCase (name : String) (setup body : List String) (lines : Nat → List String) (decls : List String := []) (after : List String := []) (last : List String := []) : ExecCase :=
  written s!"at_{name}" (setup ++ ["for (int n = 0; n < 4; n++) {"] ++ body.map ("    " ++ ·) ++ ["}"] ++ after) ((List.range 4).flatMap lines ++ last) decls

/-- `n` が `1` なら `10`、`2` なら `20`、他は `30` になる `match` -/
def tens : String := "match (n) { 1 => 10, 2 => 20, _ => 30 }"

/-- `tens` の値 -/
def ten (n : Nat) : Int := if n == 1 then 10 else if n == 2 then 20 else 30

def otherCases : List ExecCase :=
  [ atCase "text" [] [s!"println(\"= \{{tens}} \{n}\");"] fun n => [s!"= {ten n} {n}"],
    atCase "operand" [] [s!"int a = 1 + {tens};", s!"int b = ({tens}) * 2 - {tens};", "println(\"{a} {b}\");"] fun n => [s!"{1 + ten n} {ten n}"],
    atCase "compare" [] [s!"if (({tens}) == 20) \{ println(\"twenty\"); } else \{ println(\"not\"); }"] fun n => [if n == 2 then "twenty" else "not"],
    atCase "cast" [] [s!"long a = (({tens}) as long) * 4294967296;", "println(\"{a}\");"] fun n => [toString (ten n * 4294967296)],
    atCase "index_read" ["int[4] xs = [5, 6, 7, 8];"] ["int a = xs[match (n) { 1 => 0, 2 => 3, _ => 1 }];", "println(\"{a}\");"]
      fun n => [toString (if n == 1 then 5 else if n == 2 then 8 else 6)],
    atCase "index_write" ["int[4] xs = [0, 0, 0, 0];"] ["xs[match (n) { 1 => 0, 2 => 3, _ => 1 }] = n + 5;"] (fun _ => []) []
      ["println(\"{xs[0]} {xs[1]} {xs[2]} {xs[3]}\");"] ["6 8 0 7"],
    atCase "compound" ["int s = 5;"] [s!"s += {tens};", "println(\"{s}\");", "s *= match (n) { 1 => 2, _ => 1 };", "println(\"{s}\");"]
      fun n => [["35", "35"], ["45", "90"], ["110", "110"], ["140", "140"]].getD n [],
    atCase "deref" ["int a = 5;", "int b = 6;"] ["int* p = match (n) { 2 => &a, _ => &b };", s!"*p = *p + {tens};", "println(\"{a} {b}\");"]
      fun n => [["5 36"], ["5 46"], ["25 46"], ["25 76"]].getD n [],
    atCase "member" ["Pair a = Pair { x: 1, y: 2 };", "Pair b = Pair { x: 3, y: 4 };", "string s = \"abc\";", "string t = \"de\";"]
      ["int k = (match (n) { 1 => a, _ => b }).y;", "int l = (match (n) { 1 => s, _ => t }).len() as int;", "println(\"{k} {l}\");"]
      (fun n => [if n == 1 then "2 3" else "4 2"]) ["struct Pair { int x; int y; }"],
    atCase "method_arg" ["Total t = Total { sum: 100 };"] [s!"t.add({tens}, n);", "println(\"{t.sum}\");"] (fun n => [["130"], ["141"], ["163"], ["196"]].getD n [])
      ["struct Total { int sum; }", "impl Total {\n    void add(int a, int b) { self.sum += a + b; }\n}"],
    atCase "array" ["int[2] a = [1, 2];", "int[2] b = [3, 4];"] ["int[2] c = match (n) { 2 => a, _ => b };", "c[0] += 100;", "println(\"{c[0]} {c[1]} {a[0]} {b[0]}\");"]
      fun n => [if n == 2 then "101 2 1 3" else "103 4 1 3"],
    atCase "push" ["int[] xs = [];"] [s!"xs.push({tens});"] (fun _ => []) [] ["println(\"{xs.len()} {xs[0]} {xs[1]} {xs[2]} {xs[3]}\");"] ["4 30 10 20 30"],
    atCase "auto" [] [s!"auto a = {tens};", "auto b = match (n) { 2 => \"two\", _ => \"other\" };", "println(\"{a} {b}\");"] fun n => [s!"{ten n} {if n == 2 then "two" else "other"}"],
    atCase "arm_ternary" [] ["int a = match (n) { 1 => n > 0 ? 11 : 12, v => v > 2 ? v * 7 : -v };", "println(\"{a}\");"] fun n => [["0"], ["11"], ["-2"], ["21"]].getD n [],
    atCase "generic" ["string a = \"a\";", "string b = \"b\";"] ["println(\"{pick(n, 5, 6)} {pick(n, a, b)}\");"] (fun n => [if n == 1 then "5 a" else "6 b"])
      ["<T> T pick(int n, T a, T b) {\n    return match (n) { 1 => a, _ => b };\n}"],
    -- 初期化子の値がコンパイルのときに決まるもの
    written "at_constant" ["const int c = match (4) { 4 => 44, _ => 0 };", "static int s = match (5) { 5 => 55, _ => 0 };", "println(\"{g_base} {g_next} {c} {s}\");"] ["33 1 44 55"]
      ["const int g_base = match (3) { 3 => 33, _ => 0 };", "int g_next = match (g_base) { 33 => 1, _ => 2 };"],
    written "at_lambda" ["int[] xs = [1, 2, 3];", "int[] ys = xs.map((int v) => match (v) { 1 => 10, 2 => 20, w => w * 3 });", "println(\"{ys[0]} {ys[1]} {ys[2]}\");"] ["10 20 9"] ]

end CmVerify.Items.Cm.Flow05
