import CmVerify.Bnf.Parse.Earley
import CmVerify.Bnf.Prepare

/-!
# 構文の文法の例

`common.decl` で構文解析した結果を、決めておく入力である。
読める入力（導出が使う選択肢）と、読めない入力（止まる字句の位置）を、`cmbnf check` が毎回確かめる（文法のファイルを読むので、`#guard` にはしない）。
小さな文法での確認（`Bnf/Parse/Test.lean`）と同じ点を、Cmの文法で確かめる。

結果は、実装（`cm check`）と比べて決めた。
読める入力は、実装が構文エラーにせず、読めない入力は、実装も構文エラーにする（止まる位置は、実装と同じとは限らない）。
-/

namespace CmVerify.Bnf.Parse

/-- 入力と、構文解析した結果 -/
structure Sample where
  input : String
  /-- 読めない入力の、止まる字句の行と列（入力の終わりで止まるときは、0 と 0）。読める入力は `none` -/
  stop : Option (Nat × Nat) := none
  /-- 読める入力の導出が使う選択肢のうち、確かめるもの（`規則.名前` の形。導出が2つ以上ある入力には、書かない） -/
  uses : List String := []
  /-- 読める入力の導出が使わないことを確かめる選択肢（文法にある選択肢を書く。導出が2つ以上ある入力には、書かない） -/
  avoids : List String := []

namespace Sample

/-- 例を読む文法の名前 -/
def grammarName : String := "common.decl"

/-- 読める入力 -/
def ok (input : String) (uses : List String := []) (avoids : List String := []) : Sample := { input, uses, avoids }

/-- 読めない入力（`line` と `col` は、止まる字句の位置） -/
def no (input : String) (line col : Nat) : Sample := { input, stop := some (line, col) }

/-- 入力の終わりで止まる入力 -/
def cut (input : String) : Sample := { input, stop := some (0, 0) }

/-- 関数の本体に、文を書いた入力 -/
def body (statements : String) : String := "int main() { " ++ statements ++ " }"

/-- `piece` を `n` 個、`sep` で区切って並べる -/
def chain (n : Nat) (piece sep : String) : String := sep.intercalate (List.replicate n piece)

/-- 例の全て -/
def all : List Sample := [
  -- 左再帰の規則（2項の演算子と、後置の式）
  ok (body "return 1 + 2 - 3 * 4 / 5 % 6;") ["additive.Add", "additive.Sub", "multiplicative.Mul", "multiplicative.Div", "multiplicative.Mod"],
  ok (body "return a.b.c(1)[2].d->e;") ["callee.Member", "called.MethodCall", "called.Index", "callee.ArrowMember"],
  ok (body ("return " ++ chain 400 "1" " + " ++ ";")) ["additive.Add"],
  ok (body ("return a" ++ chain 300 ".b" "" ++ ";")) ["callee.Member"],
  ok (body ("return " ++ chain 60 "(" "" ++ "1" ++ chain 60 ")" "" ++ ";")) ["primary.Paren"],
  no (body "return 1 + ;") 1 25,
  no (body "1 +;") 1 17,
  -- 右に結合する規則
  ok (body "x = y = z; return 0;") ["assignment.Assign"],
  ok (body "return c ? a : b ? d : e;") ["ternary.Conditional"],
  -- 導出が2つ以上ある入力（宣言とも式とも読める）
  ok (body "a * b; return 0;"),
  ok (body "a < b > c; return 0;"),
  ok (body "f(a < b, c > (d)); return 0;"),
  -- `*`（0回と、複数回）
  ok "" ["program.Program"],
  ok "struct S { }" ["struct_decl.Struct"],
  ok "int f() { }" ["block.Block"],
  ok (chain 200 "int f() { return 0; }" "\n") ["top_function.Plain"],
  ok "import ../../a/b::{c, d as e};" ["import_prefix.Parent", "import_items.Names"],
  ok "import a/ *;" ["import_wildcard.Directory"],
  no "int f() { ;; }" 1 11,
  -- 大きい入力（文が多い関数。読む時間が入力の大きさの2乗になると、ここで、分かるほど遅くなる）
  ok (body ("int x = 0; " ++ chain 5000 "x = x + 1;" " " ++ " return x;")) ["assignment.Assign", "additive.Add"],
  -- `+`（1回と、複数回。0回では読めない）
  ok (body "int | string | bool u; return 0;") ["union_tail.Alternatives"],
  ok "typedef T = \"a\" | \"b\" | \"c\";" ["typedef_decl.Literals"],
  ok (body "return a::b::c;") ["name_expr.Qualified"],
  no (body "int | u; return 0;") 1 21,
  -- `?`（書いた形と、省略した形）
  ok (body "return;") ["statement.Return"],
  ok "struct S { int a; }" ["field.Field"],
  ok "struct S { int a; };" ["field.Field"],
  ok "enum E { A B, C }" ["enum_variant.Unit"],
  no "struct S { int a }" 1 18,
  -- 空に導出できる規則（`for` の3つの部分と、構造体の `with` の部分）
  ok (body "for (;;) { } return 0;") ["for_init.Empty", "statement.For"],
  ok "struct S { int x; } impl S { self() { } ~self() { } }" ["struct_traits.Traits", "destructor.Destructor"],
  -- 2文字以上のリテラルは、続けて書いた字句にだけ一致する
  ok (body "return a >> b;") ["shift.ShiftRight"],
  no (body "return a > > b;") 1 25,
  ok (body "return a << b;") ["shift.ShiftLeft"],
  no (body "return a < < b;") 1 25,
  ok (body "a >>= 1; return 0;") ["assignment.ShiftRightAssign"],
  no (body "a >> = 1; return 0;") 1 19,
  ok (body "a <<= 1; return 0;") ["assignment.ShiftLeftAssign"],
  no (body "a << = 1; return 0;") 1 19,
  ok (body "x += 1; return 0;") ["assignment.AddAssign"],
  no (body "x + = 1; return 0;") 1 18,
  ok (body "return a <= b;") ["relational.LessEqual"],
  no (body "return a < = b;") 1 25,
  ok (body "return a == b;") ["equality.Equal"],
  no (body "return a = = b;") 1 25,
  ok (body "return a != b;") ["equality.NotEqual"],
  no (body "return a ! = b;") 1 25,
  ok (body "return a || b;") ["logical_or.LogicalOr"],
  no (body "return a | | b;") 1 25,
  ok (body "return a->b;") ["callee.ArrowMember"],
  no (body "return a - > b;") 1 25,
  ok (body "x++; return 0;") ["plain_callee.PostIncrement"],
  no (body "x + +; return 0;") 1 19,
  ok (body "x--; return 0;") ["plain_callee.PostDecrement"],
  no (body "x - -; return 0;") 1 19,
  no (body "return a: :b;") 1 24,
  ok (body "auto f = (int x) => x; return 0;") ["primary.LambdaWithParams"],
  no (body "auto f = (int x) = > x; return 0;") 1 33,
  ok (body "match x { 1 => 2, _ => 3 } return 0;") ["match_arm.Arm", "match_element.Wildcard"],
  no (body "match x { 1 = > 2 } return 0;") 1 28,
  ok (body "switch (x) { case (1 ... 3) { } } return 0;") ["switch_value.Range"],
  no (body "switch (x) { case (1 .. . 3) { } } return 0;") 1 38,
  ok (body "return a[1 +: 2];") ["plain_callee.PartSelectUp"],
  no (body "return a[1 + : 2];") 1 27,
  -- 1文字のリテラルの並びは、続けて書いても、離して書いても一致する（型引数の終わりの `>` と、`&` の2つ）
  ok (body "a<b<int>> x; return 0;") ["generic_args.Arguments"],
  ok (body "a<b<int> > x; return 0;") ["generic_args.Arguments"],
  ok (body "return a && b;") ["logical_and.LogicalAnd"],
  ok (body "return a & & b;") ["bit_and.BitAnd", "unary.AddressOf"],
  -- 予約語は、識別子として読まない
  no "int if = 1;" 1 5,
  no (body "int match = 1; return 0;") 1 18,
  -- 宣言
  ok "#[inline] export int f() { return 1; }" ["hash_attribute.Hash", "item.ExportFunction"],
  ok "<T: I + J> T f(T a) { return a; }" ["top_function.Generic", "constraint.All"],
  ok "interface I { int f(); operator bool ==(I o); }" ["interface_member.Method", "interface_member.Operator"],
  ok "struct S { int x; } impl I for S { int f() { return 1; } }" ["impl_decl.Interface"],
  ok "enum E { A, B(int), C = 3 }" ["enum_variant.Unit", "enum_variant.Data", "enum_variant.Value"],
  ok "namespace n { export int f() { return 1; } }" ["item.Namespace"],
  ok "extern \"C\" { int puts(const char* s); }" ["extern_decl.Block"],
  ok "use libc { int puts(cstring s); }" ["use_decl.Module"],
  ok "export { a, b as c };" ["top_level.ExportGroup"],
  ok "module a.b;\nimport ./a/*;\nconst int X = 1;\nmacro int Y = 2;\nint z = 3;" ["item.Module", "import_segment.Slash", "const_decl.Const", "macro_decl.Macro", "global_variable.Variable"],
  -- 関数の修飾子（`static`、`inline`、`async` を、この順に書く。`async` を書いた形は、どれも `modifiers.Async` で読む）
  ok "static int f() { return 1; }" ["modifiers.Static"],
  ok "static inline int f() { return 1; }" ["modifiers.Static"],
  ok "inline int f() { return 1; }" ["modifiers.Inline"],
  ok "async int f() { return 1; }" ["modifiers.Async"],
  ok "static async int f() { return 1; }" ["modifiers.Async"],
  ok "inline async int f() { return 1; }" ["modifiers.Async"],
  ok "static inline async int f() { return 1; }" ["modifiers.Async"],
  ok "export static inline async int f() { return 1; }" ["exported_function.Modified", "modifiers.Async"],
  no "async static int f() { return 1; }" 1 7,
  no "inline static int f() { return 1; }" 1 8,
  no "async inline int f() { return 1; }" 1 7,
  no "static static int f() { return 1; }" 1 8,
  no "int x;" 1 6,
  no "int | string u = 1;" 1 16,
  no "main() { return 0; }" 1 5,
  no "int main( { return 0; }" 1 11,
  no "enum E { A = }" 1 14,
  no "import ;" 1 8,
  cut "struct { int x; }",
  -- 属性や型の名前で決まる構文（リテラルが、識別子の字句の文字列と一致する）
  ok "#[input] int a;\n#[foo] #[output(x)] export uint b;\nposedge clk;" ["top_level.Port", "port_direction.Input", "port_direction.Output", "global_variable.EdgePort"],
  no "#[foo] int a;" 1 13,
  no "#[sv::input] int a;" 1 19,
  no "wire a;" 1 7,
  ok (body "#[sv::priority] switch (x) { case (1) { } } #[sv::unique0] match x { 1 => { } } return 0;") ["case_modifier.Priority", "case_modifier.Unique0", "statement.Match"],
  no (body "#[sv::unique] switch (x) { } return 0;") 1 20,
  no (body "#[sv::priority] if (x) { } return 0;") 1 30,
  ok "struct S { #[output] uint count = 0; #[sv::param] uint w = 8; int n; }" ["field.Initialized", "value_attribute.Port", "value_attribute.Parameter"],
  no "struct S { uint count = 0; }" 1 23,
  no "struct S { #[sv::pin] uint count = 0; }" 1 34,
  -- 文と式
  ok (body "int[3] a = [1, 2, 3]; int* p = &a[0]; return *p;") ["declared_type.Primitive", "atom.ArrayLiteral", "unary.Dereference"],
  -- ジェネリクスの型の後ろの、大きさが名前の配列は、宣言として読む（ジェネリクスでない型と、`for` の `in` の前の型では、読まない）
  ok (body "Box<int>[N] a; Box<int>[2][N][] b; return 0;") ["declared_type.GenericSized"],
  ok "export Box<int>[N] f() { return x; }" ["exported_function.Plain", "declared_type.GenericSized"],
  no (body "P[N] a; return 0;") 1 19,
  no (body "for (Box<int>[N] a in b) { } return 0;") 1 33,
  ok (body "auto f = () => { return 1; }; return f();") ["primary.Lambda", "lambda_body.Block"],
  ok (body "if (x) { } else if (y) { } else { } return 0;") ["if_statement.IfElseIf", "if_statement.IfElse"],
  ok (body "while (x) { break; } defer f(); return 0;") ["statement.While", "statement.Break", "statement.Defer"],
  ok (body "return \"a\" + 'b' + 1.5 + 0x10 + true + null;") ["atom.String", "atom.Char", "atom.Float", "atom.Integer", "atom.True", "atom.Null"],
  ok (body "S s = S { x: 1 }; return f<int>(s.x) as int + sizeof(int) + a[1:2];") ["plain_callee.StructLiteral", "called.GenericCall", "cast.Cast", "atom.Sizeof", "plain_callee.Slice"],
  -- 呼び出しは、呼び出し先の形で、2つの選択肢に分かれる（呼び出しか添字の結果を呼ぶ形だけを、`CallOfValue` で読む）
  ok (body "return f(1) + a::b(2) + x++(3) + S { x: 1 }(4) + a[1:2](5);") ["called.Call", "plain_callee.PostIncrement", "plain_callee.StructLiteral", "plain_callee.Slice"] ["called.CallOfValue"],
  ok (body "return ((int x) => x)(1) + (fs[0])(2) + (getf())(3) + (c ? f : g)(4);") ["called.Call", "primary.Paren", "primary.LambdaWithParams", "called.Index"] ["called.CallOfValue"],
  -- かっこで包まないラムダ式も、本体がブロックか、型で終わる式なら、直後の `(` で呼べる（実装も、ラムダ式の呼び出しとして読む。本体を読み続けられる式なら、実装は `(` を本体に含める）
  ok (body "int a = (int y) => { return y + 1; }(1); int b = (int y) => y as int (2); return a + b;") ["called.Call", "primary.LambdaWithParams", "lambda_body.Block", "cast.Cast"] ["called.CallOfValue"],
  ok (body "auto f = fs[0]; return f(1) + a.b(2) + p->c(3) + g<int>(4);") ["called.Call", "called.MethodCall", "called.ArrowMethodCall", "called.GenericCall"] ["called.CallOfValue"],
  ok (body "return fs[0](1);") ["called.Index", "called.CallOfValue"] ["called.Call"],
  ok (body "return getf()(1)(2);") ["called.Call", "called.CallOfValue"],
  ok (body "return a.b()(1) + p->c()(2) + g<int>(3)(4) + a.b[0](5);") ["called.MethodCall", "called.ArrowMethodCall", "called.GenericCall", "called.CallOfValue"] ["called.Call"],
  ok (body "return match f(1) { 1 => 0 } + match a.b(2) { 1 => 0 } + match fs[0] { 1 => 0 };") ["match_called.Call", "match_called.MethodCall", "match_called.Index"] ["match_called.CallOfValue", "called.CallOfValue"],
  ok (body "return match fs[0](1) { 1 => 0 } + match getf()(2) { 1 => 0 } + match g<int>(3)(4) { 1 => 0 };") ["match_called.Index", "match_called.Call", "match_called.GenericCall", "match_called.CallOfValue"] ["called.CallOfValue"],
  ok (body "return match (fs[0](1)) { 1 => 0 };") ["match_subject.Paren", "called.CallOfValue"] ["match_called.CallOfValue"],
  no (body "if (x) return 0;") 1 21,
  no (body "return 0") 1 23,
  no (body "return (1;") 1 23,
  no (body "int x = 1 return 0;") 1 24,
  no "int main() { return 0; } }" 1 26,
  cut "int main() { return 0;",
  cut "int main() { return 0; } int",
  -- 止まる位置は、行と列で返す
  no "int main() {\n    int x = 1\n    return x;\n}" 3 5]

/-- 例が、決めた通りにならなければ、その説明を返す -/
def mismatch (t : Table) (lx : Lexer) (s : Sample) : Option String :=
  let shown := if s.input.length > 80 then (s.input.take 80).toString ++ "…" else s.input
  match lx.tokenize (Prepare.apply [] s.input.toUTF8).bytes with
  | .error e => some s!"構文の例 `{shown}` を、字句に分けられない（{e.line} 行 {e.col} 列の {e.char}）"
  | .ok tokens =>
    match t.parse tokens, s.stop with
    | .ok found _, none =>
      let names := found.toList.map fun a => t.alts[a]!.label
      let known := t.alts.toList.map (·.label)
      match s.uses.filter (!names.contains ·), s.avoids.filter (!known.contains ·), s.avoids.filter names.contains with
      | [], [], [] => none
      | [], [], used => some s!"構文の例 `{shown}` の導出が、使わないと決めた選択肢を使っている: {"、".intercalate used}"
      | [], strange, _ => some s!"構文の例 `{shown}` に、使わないと決めた選択肢が、文法に無い: {"、".intercalate strange}"
      | missing, _, _ => some s!"構文の例 `{shown}` の導出が、決めた選択肢を使っていない: {"、".intercalate missing}"
    | .ok _ _, some (line, col) => some s!"読めないと決めた構文の例 `{shown}` が、読めた（決めた位置は {line} 行 {col} 列）"
    | .stop index expected, none => some s!"読めると決めた構文の例が、読めない: {describe "例" tokens index expected}: `{shown}`"
    | .stop index _, some (line, col) =>
      let found := match tokens[index]? with
        | some tok => (tok.line, tok.col)
        | none => (0, 0)
      if found == (line, col) then none
      else some s!"構文の例 `{shown}` が、決めた位置（{line} 行 {col} 列）でなく、{found.1} 行 {found.2} 列で止まった（0 行 0 列は、入力の終わり）"

end Sample

end CmVerify.Bnf.Parse
