import CmVerify.Items.Cm.Flow03.Forms

/-!
# CM-FLOW-03 の、判別する値の出どころと、`switch` を置く場所

- `from_*`: 判別する値を、変数、フィールド、要素、関数の戻り値、演算の結果などから読む
- 判別した値の後の動き: ループ、別の `switch`、メソッド、ジェネリック関数などの中に置いて、`switch` の後の文まで確かめる
- `alias_*`、`literal_forms`: 別の名前の整数の型と、10進以外のリテラル
- `many_*`: `case` の個数を、1個から600個まで変える（続いた値と、離れた値）
-/

namespace CmVerify.Items.Cm.Flow03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Switch

/-- 判別する値の出どころ -/
structure Source where
  name : String
  /-- 関数より前に置く宣言 -/
  decls : List String := []
  /-- `switch` より前に置く文（仮引数 `v` を使う） -/
  setup : List String := []
  /-- 判別する式 -/
  value : String
  /-- 判別する式の値（`v` の値から求める） -/
  seen : Int → Int := id
  /-- `v` に渡す値 -/
  args : List Int := [0, 5, 9, 10, 19, 20, 21, 30, 31]
  deriving Inhabited

/-- 出どころを変えるときに使う、`case` の並び -/
def baseTable : Table := tableOf .int "touch"

/-- `Pair` の宣言 -/
def pairDecls : List String := [
  "struct Pair { int a; int b; }",
  "impl Pair {\n    int second() {\n        return self.b;\n    }\n}" ]

/-- 判別する値の出どころの全て -/
def sources : List Source := [
  { name := "local", setup := ["int w = v + 1;"], value := "w", seen := (· + 1) },
  { name := "literal", value := "15", seen := fun _ => 15, args := [0] },
  { name := "const_local", setup := ["const int K = 25;"], value := "K", seen := fun _ => 25, args := [0] },
  { name := "const_global", decls := ["const int g_fixed = 9;"], value := "g_fixed", seen := fun _ => 9, args := [0] },
  { name := "global", decls := ["int g_value = 3;"], setup := ["g_value = v;"], value := "g_value" },
  { name := "field", decls := pairDecls, setup := ["Pair p = Pair { a: 77, b: v };"], value := "p.b" },
  { name := "method", decls := pairDecls, setup := ["Pair p = Pair { a: 77, b: v };"], value := "p.second()" },
  { name := "element", setup := ["int[3] a = [77, v, 88];"], value := "a[1]" },
  { name := "slice", setup := ["int[] xs = [77, v, 88];"], value := "xs[1]" },
  { name := "pointer", setup := ["int w = v;", "int* p = &w;"], value := "*p" },
  { name := "arrow", decls := pairDecls, setup := ["Pair p = Pair { a: 77, b: v };", "Pair* q = &p;"], value := "q->b" },
  { name := "call", decls := ["int add_two(int a) {\n    return a + 2;\n}"], value := "add_two(v)", seen := (· + 2) },
  { name := "generic_call", decls := ["<T> T same_of(T a) {\n    return a;\n}"], value := "same_of(v)" },
  { name := "arithmetic", value := "v * 3 - 4", seen := fun v => v * 3 - 4 },
  { name := "remainder", value := "v % 7", seen := fun v => v % 7, args := [0, 6, 7, 20, 41] },
  { name := "from_long", setup := ["long w = v;"], value := "w as int" },
  { name := "from_char", setup := ["char c = v as char;"], value := "c as int" },
  { name := "ternary", value := "v > 9 ? 20 : 3", seen := fun v => if v > 9 then 20 else 3, args := [9, 10] },
  { name := "option", setup := ["Option<int> o = Option::Some(v);"], value := "o.unwrap()" },
  { name := "paren", value := "(v)" } ]

/-- 判別する値の出どころの検査 -/
def sourceCase (s : Source) : ExecCase :=
  let fn := s!"from_{s.name}"
  let src := "\n".intercalate ([s!"int {fn}(int v) \{"] ++ s.setup.map ("    " ++ ·) ++
    (switchLines s.value toString baseTable (fun k => [s!"return {code k};"]) [s!"return {otherCode};"]).map ("    " ++ ·) ++
    [s!"    return {afterCode};", "}"])
  { name := fn
    decls := s.decls ++ [src]
    body := s.args.map fun v => s!"println(\"\{{fn}({v})}\");"
    expect := s.args.map fun v => Line.exact (toString (codeOf baseTable (s.seen v))) s!"{fn}({v})（判別する値は {s.seen v}）" }

/-- `case` の個数を変える表（`gap` が偽なら続いた値、真なら離れた値） -/
def manyTable (n : Nat) (gap : Bool) : Table :=
  { name := s!"{n}{if gap then "_apart" else ""}"
    cases := (List.range n).map fun k => [.one (if gap then (k * k + k * 3 : Nat) else k)] }

/-- `case` の個数 -/
def manySizes : List Nat := [1, 2, 3, 4, 5, 8, 16, 33, 64, 100, 150, 257, 600]

/-- `case` の個数を変える検査（全ての `case` の値と、その間の値を渡す） -/
def manyCase (n : Nat) (gap : Bool) : ExecCase :=
  let tb := manyTable n gap
  let fn := s!"many_{tb.name}"
  let last := ((tb.cases.flatten.map lowest).foldl max 0).toNat
  -- 離れた値では、間隔を空けて渡す（渡す回数を1000回までにする）
  let stride := last / 1000 + 1
  let count := last / stride + 4
  let step := fun (h : Int) (i : Nat) => mix h (codeOf tb ((i * stride : Nat) - 2))
  let total := (List.range count).foldl step 7
  let ends : List Int := [-1, 0, last, last + 1]
  let hits : List Int := (dedup [0, n / 3, n / 2, n - 1]).flatMap fun k => (tb.cases[k]?.getD []).map lowest
  let ps := dedup (ends ++ hits)
  { name := fn
    decls := [giveSource "int" fn toString tb]
    body := (ps.map fun v => s!"println(\"\{{fn}({v})}\");") ++
      [ "int h = 7;",
        s!"for (int i = 0; i < {count}; i++) \{",
        s!"    h = (h * 31 + {fn}(i * {stride} - 2)) % 1000003;",
        "}",
        "println(\"{h}\");" ]
    expect := (ps.map fun v => Line.exact (toString (codeOf tb v)) s!"{fn}({v})") ++
      [Line.exact (toString total) s!"{count} 個の値をまとめた数"] }

/-- 出力の行（見出しと値） -/
def lines (xs : List (String × String)) : List Line := xs.map fun (what, text) => Line.exact text what

/-- `switch` を置く場所の検査 -/
def placeCases : List ExecCase := [
  -- ループの中の `continue` と `break` は、`switch` でなくループに効く（「break - ループを抜ける」「continue - 次の繰り返しへ」）
  { name := "in_for"
    decls := [r#"int in_for(int n) {
    int r = 0;
    for (int i = 0; i < n; i++) {
        switch (i) {
            case(2) { continue; }
            case(5) { break; }
            else { r = r + i; }
        }
        r = r + 100;
    }
    return r;
}"#]
    body := ["println(\"{in_for(2)}\");", "println(\"{in_for(3)}\");", "println(\"{in_for(5)}\");", "println(\"{in_for(9)}\");"]
    expect := lines [("0と1", "201"), ("2を飛ばす", "201"), ("0から4", "408"), ("5で抜ける", "408")] },
  { name := "in_while"
    decls := [r#"int in_while(int n) {
    int r = 0;
    int i = 0;
    while (i < n) {
        i++;
        switch (i % 4) {
            case(0) { r = r + 1000; }
            case(1 | 3) { continue; }
            else { }
        }
        r = r + 1;
    }
    return r;
}"#]
    body := ["println(\"{in_while(3)}\");", "println(\"{in_while(9)}\");"]
    expect := lines [("1から3", "1"), ("1から9", "2004")] },
  { name := "loop_in_arm"
    decls := [r#"int loop_in_arm(int v) {
    int r = 0;
    switch (v) {
        case(1) {
            for (int i = 0; i < 10; i++) {
                if (i == 3) {
                    break;
                }
                r = r + 1;
            }
            r = r + 50;
        }
        case(2) {
            while (r < 7) {
                r = r + 2;
            }
        }
        else { r = 1; }
    }
    return r;
}"#]
    body := ["println(\"{loop_in_arm(1)}\");", "println(\"{loop_in_arm(2)}\");", "println(\"{loop_in_arm(3)}\");"]
    expect := lines [("枝の中のforを抜ける", "53"), ("枝の中のwhile", "8"), ("else", "1")] },
  { name := "nested"
    decls := [r#"int nested(int a, int b) {
    int r = 0;
    switch (a) {
        case(1) {
            switch (b) {
                case(1) { r = 11; }
                case(2...4) { r = 12; }
                else { r = 19; }
            }
            r = r + 100;
        }
        case(2) { r = 20; }
        else {
            switch (b) {
                case(1) { r = 31; }
            }
            r = r + 200;
        }
    }
    return r + 1000;
}"#]
    body := ["println(\"{nested(1, 1)} {nested(1, 3)} {nested(1, 9)}\");", "println(\"{nested(2, 1)}\");", "println(\"{nested(7, 1)} {nested(7, 2)}\");"]
    expect := lines [("内側の3つの枝", "1111 1112 1119"), ("内側の無い枝", "1020"), ("elseの内側", "1231 1200")] },
  { name := "in_method"
    decls := [r#"struct Machine { int state; int count; }
impl Machine {
    void step() {
        switch (self.state) {
            case(0) { self.state = 1; }
            case(1) { self.state = 2; }
            case(2) { self.state = 0; }
            else { self.state = 0; self.count = 500; }
        }
        self.count = self.count + 1;
    }
}"#]
    body := ["Machine m = Machine { state: 0, count: 0 };", "m.step();", "println(\"{m.state} {m.count}\");", "m.step();", "println(\"{m.state} {m.count}\");",
      "m.step();", "println(\"{m.state} {m.count}\");", "m.state = 9;", "m.step();", "println(\"{m.state} {m.count}\");"]
    expect := lines [("0から1へ", "1 1"), ("1から2へ", "2 2"), ("2から0へ", "0 3"), ("elseから0へ", "0 501")] },
  { name := "in_generic"
    decls := [r#"<T> T in_generic(int v, T a, T b) {
    switch (v) {
        case(1) { return a; }
        case(2...3) { return b; }
    }
    return a;
}"#]
    body := ["println(\"{in_generic(1, 10, 20)} {in_generic(3, 10, 20)} {in_generic(4, 10, 20)}\");",
      "long p = 5000000000;", "long q = -1;", "println(\"{in_generic(1, p, q)} {in_generic(2, p, q)} {in_generic(0, p, q)}\");"]
    expect := lines [("int", "10 20 10"), ("long", "5000000000 -1 5000000000")] },
  -- 枝の中で判別した変数を変えても、別の `case` へは進まない
  { name := "changed_value"
    decls := [r#"int changed_value(int v) {
    int r = 0;
    switch (v) {
        case(1) { v = 2; r = r + 1; }
        case(2) { v = 1; r = r + 10; }
        else { r = r + 100; }
    }
    return r * 1000 + v;
}"#]
    body := ["println(\"{changed_value(1)} {changed_value(2)} {changed_value(3)}\");"]
    expect := lines [("1つの枝だけ", "1002 10001 100003")] },
  -- 空の枝は何もせず、次の `case` へも進まない
  { name := "empty_arm"
    decls := [r#"int empty_arm(int v) {
    int r = 1;
    switch (v) {
        case(1) { }
        case(2) { r = 2; }
        else { r = 3; }
    }
    return r;
}"#]
    body := ["println(\"{empty_arm(1)} {empty_arm(2)} {empty_arm(3)}\");"]
    expect := lines [("空の枝", "1 2 3")] },
  { name := "return_in_arm"
    decls := [r#"void return_in_arm(int v) {
    switch (v) {
        case(1) {
            println("one");
            return;
        }
        case(2) { println("two"); }
    }
    println("end {v}");
}"#]
    body := ["return_in_arm(1);", "return_in_arm(2);", "return_in_arm(3);"]
    expect := lines [("1の枝", "one"), ("2の枝", "two"), ("2の後", "end 2"), ("3の後", "end 3")] },
  { name := "two_in_a_row"
    decls := [r#"int two_in_a_row(int v) {
    int r = 0;
    switch (v) {
        case(1...3) { r = 5; }
        else { r = 6; }
    }
    switch (r) {
        case(5) { r = r * 10 + v; }
        case(6) { r = r * 100 + v; }
    }
    return r;
}"#]
    body := ["println(\"{two_in_a_row(2)} {two_in_a_row(4)}\");"]
    expect := lines [("続けた2つ", "52 604")] },
  { name := "in_if"
    decls := [r#"int in_if(bool c, int v) {
    if (c) {
        switch (v) {
            case(1) { return 1; }
        }
    } else {
        switch (v) {
            case(1) { return 2; }
            else { return 3; }
        }
    }
    return 4;
}"#]
    body := ["println(\"{in_if(true, 1)} {in_if(true, 2)} {in_if(false, 1)} {in_if(false, 2)}\");"]
    expect := lines [("ifとelseの中", "1 4 2 3")] } ]

/-- 64ビットの整数の、別の名前の型の検査 -/
def aliasCase (ty : String) (decls : List String) (args : List Int) : ExecCase :=
  let fn := s!"alias_{ty.toLower}"
  let tb : Table := { name := "", cases := [[.one 7], [.range 10 20], [.one 4294967303]] }
  { name := fn
    decls := decls ++ [giveSource ty fn toString tb]
    body := args.map fun v => s!"println(\"\{{fn}({v})}\");"
    expect := args.map fun v => Line.exact (toString (codeOf tb v)) s!"{fn}({v})" }

/-- 型の名前と、`case` の値の書き方の検査 -/
def spellingCases : List ExecCase := [
  aliasCase "usize" [] [0, 6, 7, 8, 10, 20, 21, 4294967302, 4294967303],
  aliasCase "isize" [] [-1, 0, 7, 10, 20, 21, 4294967303],
  aliasCase "Number" ["typedef Number = long;"] [-1, 0, 7, 10, 20, 21, 4294967303],
  -- `docs/design/cm_grammar.md` の `integer_literal`（16進、2進、8進、桁の区切り）
  { name := "literal_forms"
    decls := [r#"int literal_forms(int v) {
    switch (v) {
        case(0x10) { return 1; }
        case(0b101) { return 2; }
        case(0o17) { return 3; }
        case(1_000) { return 4; }
        case(0x20...0x2F) { return 5; }
        else { return 9; }
    }
    return 0;
}"#]
    body := ["println(\"{literal_forms(16)} {literal_forms(5)} {literal_forms(15)} {literal_forms(1000)}\");",
      "println(\"{literal_forms(31)} {literal_forms(32)} {literal_forms(47)} {literal_forms(48)} {literal_forms(17)}\");"]
    expect := lines [("16、5、15、1000", "1 2 3 4"), ("範囲の境目", "9 5 5 9 9")] } ]

/-- 出どころ、置く場所、書き方の検査 -/
def placeAll : List ExecCase :=
  sources.map sourceCase ++ placeCases ++ spellingCases

/-- 個数の検査 -/
def manyCases : List ExecCase := manySizes.map (manyCase · false) ++ (manySizes.filter (· > 1)).map (manyCase · true)

end CmVerify.Items.Cm.Flow03
