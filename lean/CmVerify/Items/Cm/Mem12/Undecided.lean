import CmVerify.Items.Cm.Mem12.Kinds

/-!
# CM-MEM-12 の、文書が形を決めていない `default` のメンバの使い方

`docs/design/CANONICAL_SPEC.md` の6.1節は、メンバの名前を省くと `default` のメンバを使うと定めているが、例は `w = 20;` と `int x = w;` だけである。
ほかの場所（実引数、`return`、比較など）は、`default` のメンバを使うか、コンパイルエラーになるかの、どちらかならよいとする（名前は `undecided_` で始める）。

- `undecided_member_`: 構造体の値を、メンバの型の値が要る場所に書く
- `undecided_struct_`: メンバの型の値を、構造体の値が要る場所に書く
- `undecided_deep_`: `default` のメンバの型が、`default` のメンバを持つ構造体のときに、内側の `default` のメンバの型の値を書く
-/

namespace CmVerify.Items.Cm.Mem12

def located : List String := ["error: ", " --> "]

private def either (name : String) (decls body : List String) (want : List String) (what : String) : ExecCase :=
  { name := s!"undecided_{name}", decls, body, expect := want.map (.exact · what), ending := .rejectOr located }

/-- 構造体の値を、メンバの型の値が要る場所に書く -/
def memberUses : List ExecCase :=
  let base := int.base; let w := "Wrap_int w = make_int(1, 5);"
  let use := fun (tag : String) (decls body want : List String) => either s!"member_{tag}" (base ++ decls) (w :: body) want "構造体の代わりに使う `default` のメンバの値"
  [ use "assign" [] ["int x = 1;", "x = w;", "println(\"{x}\");"] ["5"],
    use "argument" ["int twice(int v) { return v * 2; }"] ["println(\"{twice(w)}\");"] ["10"],
    use "method_argument" ["struct Adder { int base; }", "impl Adder { int add(int v) { return self.base + v; } }"] ["Adder a = Adder{base: 100};", "println(\"{a.add(w)}\");"] ["105"],
    use "return" ["int unwrap_int(Wrap_int v) { return v; }"] ["println(\"{unwrap_int(w)}\");"] ["5"],
    use "equal" [] ["println(\"{w == 5}\");", "println(\"{w != 5}\");"] ["true", "false"],
    use "equal_right" [] ["println(\"{5 == w}\");"] ["true"],
    use "less" [] ["println(\"{w < 9}\");"] ["true"],
    use "add" [] ["println(\"{w + 1}\");"] ["6"],
    use "negate" [] ["println(\"{-w}\");"] ["-5"],
    use "array" [] ["int[2] xs = [w, 7];", "println(\"{xs[0]} {xs[1]}\");"] ["5 7"],
    use "slice" [] ["int[] xs = [7, w];", "println(\"{xs[0]} {xs[1]}\");"] ["7 5"],
    use "push" [] ["int[] xs = [7];", "xs.push(w);", "println(\"{xs[1]}\");"] ["5"],
    use "element" [] ["int[2] xs = [1, 7];", "xs[0] = w;", "println(\"{xs[0]} {xs[1]}\");"] ["5 7"],
    use "struct_field" ["struct Point2 { int x; int y; }"] ["Point2 p = Point2{x: w, y: 2};", "println(\"{p.x} {p.y}\");"] ["5 2"],
    use "field_assign" ["struct Point2 { int x; int y; }"] ["Point2 p = Point2{x: 1, y: 2};", "p.x = w;", "println(\"{p.x} {p.y}\");"] ["5 2"],
    use "constructor" ["struct Built { int n; }", "impl Built { self(int n) { self.n = n * 3; } }"] ["Built b(w);", "println(\"{b.n}\");"] ["15"],
    use "pointer_assign" [] ["int x = 1;", "int* p = &x;", "*p = w;", "println(\"{*p}\");"] ["5"],
    use "global_assign" ["int shared_place = 1;"] ["shared_place = w;", "println(\"{shared_place}\");"] ["5"],
    use "index" [] ["int[7] xs = [0, 10, 20, 30, 40, 50, 60];", "println(\"{xs[w]}\");"] ["50"],
    use "cast" [] ["println(\"{w as int}\");"] ["5"],
    use "cast_long" [] ["println(\"{w as long}\");"] ["5"],
    use "compound" [] ["int x = 1;", "x += w;", "println(\"{x}\");"] ["6"],
    use "compound_left" [] ["w += 3;", int.all "w"] ["1 8 2 t"],
    use "increment" [] ["w++;", int.all "w"] ["1 6 2 t"],
    use "switch" [] ["switch (w) { case(5) { println(\"five\"); } else { println(\"other\"); } }"] ["five"],
    use "match" [] ["match (w) { 5 => { println(\"five\"); } _ => { println(\"other\"); } }"] ["five"],
    use "payload" [] ["Option<int> o = Option::Some(w);", "println(\"{o.unwrap()}\");"] ["5"],
    use "ternary" [] ["bool c = w.before == 1;", "int x = c ? w : 3;", "println(\"{x}\");"] ["5"],
    use "default_argument" ["Wrap_int preset = Wrap_int{before: 1, value: 5, after: 2, tag: \"t\"};", "int plus_one(int v = preset) { return v + 1; }"] ["println(\"{plus_one()}\");"] ["6"],
    use "assignment_value" [] ["int x = (w = 20);", "println(\"{x} {w.value}\");"] ["20 20"],
    use "generic_call" ["<T: Number> T doubled(T v) { return v + v; }"] ["println(\"{doubled<int>(w)}\");"] ["10"],
    use "for_bound" [] ["int n = 0;", "for (int i = 0; i < w; i++) { n += i; }", "println(\"{n}\");"] ["10"],
    either "member_condition" ["struct Gate { int before; default bool on; }"] ["Gate g = Gate{before: 0, on: true};", "if (g) { println(\"on\"); } else { println(\"off\"); }"] ["on"] "`if` の条件に書いた構造体",
    either "member_not" ["struct Gate { int before; default bool on; }"] ["Gate g = Gate{before: 1, on: false};", "println(\"{!g}\");"] ["true"] "`!` の後に書いた構造体",
    either "member_text_add" text.base ["Wrap_string w = make_string(1, \"old\");", "string s = \"<\" + w;", "println(\"{s}\");"] ["<old"] "文字列の連結に書いた構造体",
    either "member_text_argument" (text.base ++ ["ulong size_of_text(string s) { return s.len(); }"]) ["Wrap_string w = make_string(1, \"old\");", "println(\"{size_of_text(w)}\");"] ["3"] "`string` の仮引数に渡した構造体" ]

/-- メンバの型の値を、構造体の値が要る場所に書く（ほかのメンバの値は文書に無いので、`default` のメンバだけを見る） -/
def structUses : List ExecCase :=
  let use := fun (tag : String) (decls body want : List String) => either s!"struct_{tag}" (int.base ++ decls) body want "構造体の代わりに書いた値"
  [ use "declare" [] ["Wrap_int w = 20;", "println(\"{w.value}\");"] ["20"],
    use "argument" ["int value_of(Wrap_int w) { return w.value; }"] ["println(\"{value_of(20)}\");"] ["20"],
    use "return" ["Wrap_int wrap_up(int n) { return n; }"] ["println(\"{wrap_up(20).value}\");"] ["20"],
    use "array" [] ["Wrap_int[2] ws = [make_int(1, 5), 20];", "println(\"{ws[0].value} {ws[1].value}\");"] ["5 20"],
    use "push" [] ["Wrap_int[] ws = [make_int(1, 5)];", "ws.push(20);", "println(\"{ws[0].value} {ws[1].value}\");"] ["5 20"],
    use "field" ["struct Carrier { int a; Wrap_int w; }"] ["Carrier h = Carrier{a: 3, w: 20};", "println(\"{h.a} {h.w.value}\");"] ["3 20"],
    use "ternary" [] ["bool c = false;", "Wrap_int w = c ? make_int(1, 5) : 20;", "println(\"{w.value}\");"] ["20"],
    use "payload" [] ["Option<Wrap_int> o = Option::Some(20);", "println(\"{o.unwrap().value}\");"] ["20"],
    use "global" ["Wrap_int preset_global = 20;"] ["println(\"{preset_global.value}\");"] ["20"] ]

/-- 内側の `default` のメンバまでたどる形 -/
def deepUses : List ExecCase :=
  let decls := ["struct Inner { int pad; default int v; }", "struct Outer { int before; default Inner inner; string tag; }", "Outer make_outer() { return Outer{before: 1, inner: Inner{pad: 2, v: 5}, tag: \"t\"}; }"]
  [ either "deep_write" decls ["Outer o = make_outer();", "o = 20;", "println(\"{o.before} {o.inner.pad} {o.inner.v} {o.tag}\");"] ["1 2 20 t"] "内側の `default` のメンバの型の値の代入",
    either "deep_read" decls ["Outer o = make_outer();", "int x = o;", "println(\"{x}\");"] ["5"] "内側の `default` のメンバの型の変数への読み出し" ]

def undecidedCases : List ExecCase := memberUses ++ structUses ++ deepUses

end CmVerify.Items.Cm.Mem12
