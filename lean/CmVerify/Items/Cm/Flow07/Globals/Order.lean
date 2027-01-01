import CmVerify.Gen.Basic
import CmVerify.Items.Cm.Flow07.Globals
import CmVerify.Spec.Int

/-!
# CM-FLOW-07 のうち、グローバル変数の初期化子を評価する順序

- `init_order_<形>` は、数える関数の呼び出しを初期化子の中に書き、前後の2つの変数の初期化子と、宣言の順に1回ずつ評価されることを確かめる
- `init_chain_<形>` は、変数どうしで値を読み書きする、手で書いたプログラムである
- `init_random_<番号>` は、8個の変数が互いに読み書きする、乱数で作ったプログラムである（期待する値は `Spec/GlobalInit.lean` の定義で求める）
- `init_start_<形>` は、`main` の本体より前に評価することを、出力の順と、止まるまでの出力で確かめる
-/

namespace CmVerify.Items.Cm.Flow07

open CmVerify.Gen CmVerify.Spec.GlobalInit

/-- 数える関数の呼び出し（`tick@(2)`）を書く初期化子の形 -/
structure TickForm where
  name : String
  /-- 前に置く宣言 -/
  decls : List String := []
  /-- 変数 `g@` の宣言 -/
  line : String
  /-- `main` で読む補間と、その値 -/
  shown : String := "{g@}"
  want : String
  /-- 呼ばれた順に並べた番号 -/
  log : String := "123"

def passDecl : String := "int pass@(int x) { return x + 1; }"
def wordDecl : String := "string word@(int n) { return \"w{tick@(n)}\"; }"
def findDecl : String := "Option<int> find@(int n) {\n    if (n > 0) { return Option::Some(n); }\n    return Option::None;\n}"
def pickDecls : List String := ["int cell@ = 8;", "int* pick@(int n) {\n    cell@ = cell@ + n;\n    return &cell@;\n}"]

def tickForms : List TickForm := [
  { name := "int", line := "int g@ = tick@(2);", want := "2" }, { name := "const", line := "const int g@ = tick@(2);", want := "2" },
  { name := "long", line := "long g@ = (tick@(2) as long) * 3;", want := "6" }, { name := "double", line := "double g@ = (tick@(2) as double) / 4.0;", want := "0.5" },
  { name := "bool", line := "bool g@ = tick@(2) == 2;", want := "true" }, { name := "narrow", line := "utiny g@ = (tick@(2) + 300) as utiny;", want := "46" },
  { name := "string", decls := [wordDecl], line := "string g@ = word@(2);", want := "w2" }, { name := "join", decls := [wordDecl], line := "string g@ = \"a\" + word@(2);", want := "aw2" },
  { name := "text_length", decls := [wordDecl], line := "int g@ = word@(2).len() as int;", want := "2" }, { name := "interpolation", line := "string g@ = \"n{tick@(2)}\";", want := "n2" },
  { name := "element", line := "int[2] g@ = [tick@(2), 7];", shown := "{g@[0]} {g@[1]}", want := "2 7" }, { name := "slice", line := "int[] g@ = [7, tick@(2)];", shown := "{g@.len()} {g@[1]}", want := "2 2" },
  { name := "field", decls := [pointDecl2], line := "Pt@ g@ = Pt@{x: tick@(2), y: 4};", shown := "{g@.x} {g@.y}", want := "2 4" },
  { name := "nested_field", decls := [pointDecl2, "struct Out@ { tiny h; Pt@ p; }"], line := "Out@ g@ = Out@{h: 3, p: Pt@{x: tick@(2), y: 4}};", shown := "{g@.h} {g@.p.x}", want := "3 2" },
  { name := "payload", decls := shapeDecls, line := "Shape@ g@ = Shape@::Circle(tick@(2));", shown := "{text@(g@)}", want := "circle 2" },
  { name := "constructor", decls := ["struct Pc@ { int v; }", "impl Pc@ {\n    self(int v) { self.v = v; }\n}"], line := "Pc@ g@ = Pc@(tick@(2));", shown := "{g@.v}", want := "2" },
  { name := "argument", decls := [passDecl], line := "int g@ = pass@(tick@(2));", want := "3" }, { name := "generic", decls := ["<T> T same@(T x) { return x; }"], line := "int g@ = same@(tick@(2));", want := "2" },
  { name := "receiver", decls := ["struct Pc@ { int v; }", "impl Pc@ {\n    int get() { return self.v; }\n}", "Pc@ make@(int v) { return Pc@{v: v}; }"], line := "int g@ = make@(tick@(2)).get();", want := "2" },
  { name := "index", decls := ["int[3] t@ = [4, 5, 6];"], line := "int g@ = t@[tick@(2)];", want := "6" }, { name := "dereference", decls := pickDecls, line := "int g@ = *pick@(tick@(2));", want := "10" },
  { name := "pointer", decls := pickDecls, line := "int* g@ = pick@(tick@(2));", shown := "{*g@}", want := "10" },
  { name := "condition", line := "int g@ = tick@(2) > 1 ? 5 : 6;", want := "5" }, { name := "chosen", decls := [cellDecl], line := "int g@ = a@ > 1 ? tick@(2) : 9;", want := "2" },
  { name := "not_chosen", decls := [cellDecl], line := "int g@ = a@ > 1 ? 9 : tick@(2);", want := "9", log := "13" }, { name := "and_right", decls := [cellDecl], line := "bool g@ = a@ > 1 && tick@(2) == 2;", want := "true" },
  { name := "and_skipped", decls := [cellDecl], line := "bool g@ = a@ > 7 && tick@(2) == 2;", want := "false", log := "13" }, { name := "or_right", decls := [cellDecl], line := "bool g@ = a@ > 7 || tick@(2) == 2;", want := "true" },
  { name := "or_skipped", decls := [cellDecl], line := "bool g@ = a@ > 1 || tick@(2) == 2;", want := "true", log := "13" },
  { name := "lambda_call", decls := ["typedef Fn@ = int*(int);", "Fn@ f@ = (int x) => x * 3;"], line := "int g@ = f@(tick@(2));", want := "6" }, { name := "pointer_call", decls := ["typedef Fn@ = int*(int);", passDecl, "Fn@ f@ = pass@;"], line := "int g@ = f@(tick@(2));", want := "3" },
  { name := "interface_call", decls := ["interface Named@ { int id(int k); }", "struct Dog@ { int n; }", "impl Dog@ for Named@ {\n    int id(int k) { return self.n + k; }\n}", "Dog@ dog@ = Dog@{n: 8};", "Named@ named@ = dog@;"], line := "int g@ = named@.id(tick@(2));", want := "10" },
  { name := "match", decls := [findDecl], line := "int g@ = match (find@(tick@(2))) { Option::Some(v) => v * 10, Option::None => -1 };", want := "20" }, { name := "fallback", decls := [findDecl], line := "int g@ = find@(tick@(2)).unwrap_or(-1);", want := "2" },
  { name := "namespace", line := "namespace box@ {\n    int g@ = tick@(2);\n    int peek@() { return g@; }\n}", shown := "{box@::peek@()}", want := "2" },
  { name := "unused", line := "int g@ = tick@(2);", shown := "", want := "" }, { name := "unused_string", decls := [wordDecl], line := "string g@ = word@(2);", shown := "", want := "" },
  { name := "unused_struct", decls := [pointDecl2], line := "Pt@ g@ = Pt@{x: tick@(2), y: 4};", shown := "", want := "" }]

def TickForm.toCase (f : TickForm) : ExecCase :=
  let fill := fun (l : String) => l.replace "@" s!"_order_{f.name}"
  { name := s!"init_order_{f.name}"
    decls := (["int log@ = 0;", "int tick@(int n) {\n    log@ = log@ * 10 + n;\n    return n;\n}"] ++ f.decls ++ ["int before@ = tick@(1);", f.line, "int after@ = tick@(3);"]).map fill
    body := ["println(\"{log@}\");"].map fill ++ if f.shown.isEmpty then [] else ["println(\"" ++ fill f.shown ++ "\");"]
    expect := Line.exact f.log "評価した順に並べた番号" :: if f.shown.isEmpty then [] else [Line.exact f.want "変数の値"] }

/-- 変数どうしで値を読み書きするプログラム（名前、宣言、`main` で読む補間、期待する値） -/
def chains : List (String × List String × String × String) := [
  ("forward", ["int next@(int x) { return x * 2 + 1; }", "int a@ = next@(1);", "int b@ = next@(a@);", "int c@ = next@(b@) + a@;"], "{a@} {b@} {c@}", "3 7 18"),
  ("between", ["int peek@() { return c@ * 100 + b@; }", "int a@ = peek@();", "int b@ = peek@() + 1;", "int c@ = 4;", "int d@ = peek@();"], "{a@} {b@} {c@} {d@}", "400 401 4 801"),
  ("itself", ["int peek@() { return a@ + 5; }", "int a@ = peek@();"], "{a@}", "5"),
  ("names", ["int log@ = 0;", "int tick@(int n) {\n    log@ = log@ * 10 + n;\n    return n;\n}", "int z_last@ = tick@(1);", "int m_middle@ = tick@(2);", "int a_first@ = tick@(3);"], "{log@} {z_last@} {m_middle@} {a_first@}", "123 1 2 3"),
  ("overwrite", ["int make@() { return 3; }", "int put@() {\n    b@ = 50;\n    c@ = 60;\n    return 1;\n}", "int a@ = put@();", "int b@ = make@();", "int c@ = 7;"], "{a@} {b@} {c@}", "1 3 60"),
  ("table", ["int put@() {\n    t@[1] = 90;\n    return t@[0] + t@[2];\n}", "int a@ = put@();", "int[3] t@ = [1, 2, 3];", "int b@ = t@[1] + 1;"], "{a@} {b@} {t@[0]} {t@[1]} {t@[2]}", "4 91 1 90 3"),
  ("push", ["int put@() {\n    v@.push(5);\n    return v@.len() as int;\n}", "int a@ = put@();", "int[] v@ = [1, 2];", "int b@ = put@();"], "{a@} {b@} {v@.len()} {v@[2]}", "1 3 3 5"),
  ("text", ["string peek@() { return \"[{s@}]\"; }", "string a@ = peek@();", "string s@ = \"x\" + \"y\";", "string b@ = peek@();"], "{a@} {b@}", "[] [xy]"),
  ("structs", [pointDecl2, "Pt@ shift@(Pt@ p) { return Pt@{x: p.x + 1, y: p.y * 2}; }", "Pt@ a@ = Pt@{x: 1, y: 3};", "Pt@ b@ = shift@(a@);", "Pt@ c@ = shift@(b@);"], "{a@.x} {b@.y} {c@.x} {c@.y}", "1 6 3 12"),
  ("many", ["int count@ = 0;", "int next@(int k) {\n    count@ = count@ + 1;\n    return count@ * 1000 + k;\n}"] ++ (List.range 60).map (fun i => s!"int m{i}@ = next@({i});") ++
    ["int wrong@() {\n    int bad = 0;\n" ++ String.join ((List.range 60).map fun i => s!"    if (m{i}@ != {(i + 1) * 1000 + i}) \{ bad++; }\n") ++ "    return bad;\n}"], "{count@} {wrong@()}", "60 0")]

def chainCases : List ExecCase := chains.map fun (name, decls, shown, want) =>
  let fill := fun (l : String) => l.replace "@" s!"_chain_{name}"
  { name := s!"init_chain_{name}", decls := decls.map fill, body := ["println(\"" ++ fill shown ++ "\");"], expect := [Line.exact want "`main` で読んだ値"] }

/-! ## 乱数で作るプログラム -/

/-- 変数を読む式（定数と、係数を付けた変数の和を、`1000` で割った余り。余りにするのは、値があふれないようにするためである） -/
structure Mix where
  base : Int
  terms : List (Int × Nat)

def Mix.eval (m : Mix) (s : Vals Int) : Int := (m.terms.foldl (fun acc (c, i) => acc + c * s i) m.base).tmod 1000
def Mix.text (m : Mix) : String := "(" ++ " + ".intercalate (s!"({m.base})" :: m.terms.map fun (c, i) => s!"({c}) * g{i}@") ++ ") % 1000"

/-- 1つの変数の初期化子 -/
inductive Plan where
  /-- リテラル -/
  | literal (n : Int)
  /-- `const` を使う式 -/
  | named (n step : Int)
  /-- 前に宣言した変数を読む式 -/
  | direct (m : Mix)
  /-- 変数へ書き込んでから値を返す関数の呼び出し -/
  | call (writes : List (Nat × Mix)) (result : Mix)

def Plan.init : Plan → Init Int
  | .literal n => .fixed n
  | .named n k => .fixed (n + k)
  | .direct m => .run fun s => (s, m.eval s)
  | .call ws r => .run fun s =>
    -- 組にして持ち回る（関数だけを持ち回ると、書き込んだ値を読むたびに計算し直して、とても遅くなる）
    let t := ws.foldl (fun (t, n) (i, m) => let v := m.eval t; (store t i v, n + 1)) (s, 0)
    (t.1, r.eval t.1)

def Plan.decls (k : Nat) : Plan → List String
  | .literal n => [s!"int g{k}@ = {n};"]
  | .named n step => [s!"const int base{k}@ = {n};", s!"int g{k}@ = base{k}@ + ({step});"]
  | .direct m => [s!"int g{k}@ = {m.text};"]
  | .call ws r => [s!"int f{k}@() \{\n" ++ String.join (ws.map fun (i, m) => s!"    g{i}@ = {m.text};\n") ++ s!"    return {r.text};\n}", s!"int g{k}@ = f{k}@();"]

/-- 乱数の並びから、変数の数が `n` のプログラムを作る -/
def randomPlans (n seed : Nat) : List Plan :=
  let rs := (List.range (n * 16)).foldl (fun (acc : List Nat × Nat) _ => let s := lcgNext acc.2; ((s / 2 ^ 33) :: acc.1, s)) ([], seed)
  let at_ := fun (k j : Nat) => rs.1.getD (k * 16 + j) 0
  let coef := fun (r : Nat) => ((r % 7 : Nat) : Int) - 3
  (List.range n).map fun k =>
    let mix := fun (j limit : Nat) => Mix.mk ((at_ k j % 40 : Nat) - 20) (if limit = 0 then [] else [(coef (at_ k (j + 1)), at_ k (j + 2) % limit), (coef (at_ k (j + 3)), at_ k (j + 4) % limit)])
    match at_ k 0 % 8 with
    | 0 | 1 => .literal ((at_ k 1 % 200 : Nat) - 100)
    | 2 => .named (at_ k 1 % 50 : Nat) (coef (at_ k 2))
    | 3 | 4 => if k = 0 then .call [] (mix 1 n) else .direct (mix 1 k)
    | _ => .call [(at_ k 1 % n, mix 2 n), (at_ k 7 % n, mix 8 n)] (mix 11 n)

def planCount : Nat := 8

/-- `main` の本体に入るときの値 -/
def values (ps : List Plan) : List Int := finals (ps.map Plan.init)

/-- 定数だけの初期化子も宣言の順に評価すると読んだときの値（規則の違いが値に現れるプログラムを数えるために使う） -/
def valuesInOrder (ps : List Plan) : List Int :=
  finals (ps.map fun p => match p.init with | .fixed v => .run fun s => (s, v) | run => run)

def randomCase (i : Nat) (ps : List Plan) : ExecCase :=
  let fill := fun (l : String) => l.replace "@" s!"_random_{i}"
  { name := s!"init_random_{i}", decls := (ps.zipIdx.flatMap fun (p, k) => p.decls k).map fill
    body := ["println(\"" ++ fill (" ".intercalate ((List.range ps.length).map fun k => "{g" ++ toString k ++ "@}")) ++ "\");"]
    expect := [Line.exact (" ".intercalate ((values ps).map toString)) "`main` で読んだ値"] }

def randomPrograms (count seed : Nat) : List (List Plan) := (List.range count).map fun i => randomPlans planCount (lcgNext (seed * 1000 + i))

/-! ## `main` の本体より前であること -/

def sayDecl : String := "int say(int n) {\n    println(\"init {n}\");\n    return n;\n}"

def startCase (name : String) (decls : List String) (body : List String) (expect : List String) (ending : Ending := .normal) : ExecCase :=
  { name := s!"init_start_{name}", whole := some ("import std::io::println;\n\n" ++ "\n".intercalate (sayDecl :: decls) ++ "\n\nint main() {\n" ++ String.join (body.map fun l => s!"    {l}\n") ++ "    return 0;\n}\n")
    expect := expect.map (Line.exact · "出力の順"), ending }

def startCases : List ExecCase :=
  let stops := fun (name line : String) (before : List String) => startCase name (["int a = say(1);"] ++ before ++ [line, "int c = say(2);"]) ["println(\"main {a} {c}\");"] ["init 1", CmVerify.Spec.divZeroMsg] (.stop 1)
  [ startCase "print" ["int a = say(1);", "int b = 5;", "int c = say(2);"] ["println(\"main {a} {b} {c}\");"] ["init 1", "init 2", "main 1 5 2"],
    startCase "print_unused" ["int a = say(1);", "int c = say(2);"] ["println(\"main\");"] ["init 1", "init 2", "main"],
    stops "divide" "int b = 10 / ZERO;" ["const int ZERO = 0;"], stops "remainder" "int b = 10 % ZERO;" ["const int ZERO = 0;"], stops "divide_element" "int[2] b = [10 / ZERO, 1];" ["const int ZERO = 0;"],
    stops "divide_call" "int b = share(1, 0);" ["int share(int x, int y) { return x / y; }"] ]

def orderCases : List ExecCase := tickForms.map (·.toCase) ++ chainCases

#guard ["forward", "between", "itself", "overwrite"].all fun n => chains.any (·.1 == n)
-- 定数だけの初期化子が先に揃うかどうかで値の変わるプログラムが、十分にある
#guard (randomPrograms 24 1).countP (fun ps => values ps != valuesInOrder ps) ≥ 12

end CmVerify.Items.Cm.Flow07
