import CmVerify.Items.Cm.Call08.Base

/-!
# CM-CALL-08 の、予約された名前と、外部の関数と同じ名前の検査

- `reserved_`: 予約された名前を宣言に書くと、コンパイルエラーになる
- `external_`: 外部の関数の宣言と同じ名前の関数を、本体つきで定義すると、コンパイルエラーになる
- `allowed_`: 予約の対象にならない書き方が、受理されて動く

コンパイルエラーを期待する検査は、`Spec/Names.lean` の `declare` と `define` で、宣言の種類と名前から、診断の文字列を求める。
-/

namespace CmVerify.Items.Cm.Call08

open CmVerify.Gen
open CmVerify.Spec.Names

/-- 宣言の結果から、検査の終わり方を決める -/
def endingOf : Declared → Ending
  | .accepted => .normal
  | .rejected diag => .reject [diag]

/-- 予約された名前を書いた宣言 -/
structure Reserved where
  /-- 検査の名前に使う名前 -/
  label : String
  site : Site
  name : String
  decls : List String := []
  body : List String := []

/-- 検査 -/
def Reserved.toCase (r : Reserved) : ExecCase :=
  { name := s!"reserved_{r.label}"
    decls := fillAll r.name r.decls
    body := fillAll r.name r.body
    expect := []
    ending := endingOf (declare r.site r.name) }

/-- 「識別子の予約」の一覧の12種類の宣言（変数は、グローバル変数とローカル変数） -/
def reservedSites : List Reserved := [
  { label := "struct", site := .struct, name := "Box__int", decls := ["struct @N { int raw; }"] },
  { label := "enum", site := .enum, name := "Co__lor", decls := ["enum @N { Red }"] },
  { label := "interface", site := .interface, name := "Na__med", decls := ["interface @N { int id(); }"] },
  { label := "typedef", site := .typedef, name := "My__int", decls := ["typedef @N = int;"] },
  { label := "function", site := .function, name := "make__it", decls := ["int @N(int a) { return a; }"] },
  { label := "method", site := .method, name := "get__x", decls := ["struct P { int x; }", "impl P { int @N() { return self.x; } }"] },
  { label := "variable", site := .variable, name := "x__y", decls := ["int @N = 1;"] },
  { label := "local", site := .variable, name := "x__y", body := ["int @N = 1;", "println(\"{@N}\");"] },
  { label := "constant", site := .constant, name := "X__Y", decls := ["const int @N = 1;"] },
  { label := "field", site := .field, name := "x__y", decls := ["struct P { int @N; }"] },
  { label := "member", site := .member, name := "Red__x", decls := ["enum Color { @N }"] },
  { label := "param", site := .param, name := "a__b", decls := ["int f(int @N) { return @N; }"] },
  { label := "declarator", site := .declarator, name := "de__cl", decls := ["struct P { int a; } @N;"] } ]

/-- 今の `cm` が受理してしまう場所の宣言 -/
def reservedGaps : List Reserved := [
  { label := "lambda_param", site := .param, name := "a__b", body := ["int*(int) h = (int @N) => @N + 1;", "println(\"{h(1)}\");"] },
  { label := "match_binding", site := .variable, name := "v__x", decls := ["enum Opt { Some(int), None }"]
    body := ["Opt o = Opt::Some(5);", "match (o) { Opt::Some(@N) => println(\"{@N}\"), Opt::None => println(\"none\"), }"] },
  { label := "payload_field", site := .field, name := "f__x", decls := ["enum Opt { Some(int @N), None }"] },
  { label := "private_prefix", site := .function, name := "__cm_priv_helper", decls := ["int @N(int a) { return a; }"] } ]

/-- `LEVEL=full` で足す、予約された名前の宣言（位置と、`__` の場所を変える） -/
def reservedMore : List Reserved := [
  { label := "function_leading", site := .function, name := "__helper", decls := ["int @N(int a) { return a; }"] },
  { label := "function_trailing", site := .function, name := "helper__", decls := ["int @N(int a) { return a; }"] },
  { label := "function_three", site := .function, name := "a___b", decls := ["int @N(int a) { return a; }"] },
  { label := "function_builtin", site := .function, name := "__println__", decls := ["void @N(string s) { }"] },
  { label := "generic_function", site := .function, name := "id__t", decls := ["<T> T @N(T a) { return a; }"] },
  { label := "generic_struct", site := .struct, name := "Bo__x", decls := ["struct @N<T> { T v; }"] },
  { label := "nested_struct", site := .struct, name := "In__ner", decls := ["struct Outer { struct @N { int a; } int b; }"] },
  { label := "static_method", site := .method, name := "get__x", decls := ["struct P { int x; }", "impl P { static int @N() { return 1; } }"] },
  { label := "interface_method", site := .method, name := "get__x", decls := ["interface Named { int @N(); }"] },
  { label := "method_param", site := .param, name := "a__b", decls := ["struct P { int x; }", "impl P { int g(int @N) { return @N; } }"] },
  { label := "constructor_param", site := .param, name := "a__b", decls := ["struct P { int x; }", "impl P { self(int @N) { self.x = @N; } }"] },
  { label := "payload_member", site := .member, name := "Red__x", decls := ["enum Color { @N(int), Blue }"] },
  { label := "static_local", site := .variable, name := "x__y", body := ["static int @N = 1;", "println(\"{@N}\");"] },
  { label := "for_variable", site := .variable, name := "i__j", body := ["for (int @N = 0; @N < 2; @N++) { println(\"{@N}\"); }"] },
  { label := "for_in_variable", site := .variable, name := "v__x", body := ["int[2] a = [1, 2];", "for (int @N in a) { println(\"{@N}\"); }"] } ]

/-- 外部の関数と同じ名前の定義（`name` は、外部の関数の名前） -/
def externalCase (label name : String) (decls : List String) : ExecCase :=
  { name := s!"external_{label}", decls := fillAll name decls, body := [], expect := []
    ending := endingOf (define [name] name) }

/-- 外部の関数と同じ名前の関数を、本体つきで定義する検査 -/
def externalCases : List ExecCase := [
  -- 3.0節の例
  externalCase "spec_example" "sin" ["extern double @N(double x);", "double @N(double x) { return 1.25; }"],
  -- `use` のFFIの宣言
  externalCase "use_block" "abs" ["use libc { int @N(int x); }", "int @N(int x) { return 7; }"] ]

/-- `LEVEL=full` で足す、外部の関数と同じ名前の定義 -/
def externalMore : List ExecCase := [
  -- 宣言の順序を逆にする
  externalCase "reversed" "sin" ["double @N(double x) { return 1.25; }", "extern double @N(double x);"],
  -- `extern "C"` のブロックと、シグネチャの違う定義
  externalCase "block_other_signature" "abs" ["extern \"C\" { int @N(int x); }", "double @N(double x, int y) { return 7.0; }"],
  externalCase "use_reversed" "abs" ["int @N(int x) { return 7; }", "use libc { int @N(int x); }"],
  externalCase "generic" "abs" ["extern \"C\" int @N(int x);", "<T> T @N(T x) { return x; }"],
  { externalCase "imported" "sin" ["double @N(double x) { return 1.25; }"] with imports := ["native::math::sin"] } ]

/-- 予約の対象にならない書き方の検査 -/
def allowedCases : List ExecCase := [
  -- 外部の関数の宣言の中の名前（呼ばないので、リンクする相手は要らない）
  featured "allowed_external" "" [
    "extern \"C\" { int __probe_block(int x); }", "extern \"C\" int __probe_prefix(int a__b);",
    "use libc { int __probe_use(int x); }" ] [] [],
  -- 同じ外部の関数の宣言を、2回書く（3.0節「従来どおり受理される」）
  featured "allowed_redeclaration" "" ["extern \"C\" int abs(int x);", "extern \"C\" { int abs(int x); }"]
    ["int r = abs(-3);", "println(\"{r}\");"] ["3"],
  -- 組み込みのキーワードとプリプロセッサのシンボルの参照
  featured "allowed_keywords" "" ["#ifdef __CV_NOT_DEFINED__\nint cv_branch() { return 1; }\n#else\nint cv_branch() { return 2; }\n#endif"]
    ["ulong size = __sizeof__(long);", "int b = cv_branch();", "println(\"{size} {b}\");"] ["8 2"],
  -- 合成された名前の参照
  featured "allowed_synthesized" "" ["struct Outer { enum { FAST, SLOW } mode; int b; }"]
    ["int s = Outer::__anon_mode::SLOW as int;", "println(\"{s}\");"] ["1"],
  -- 1つのアンダースコア
  featured "allowed_single_underscore" "" ["int _helper() { return 4; }", "int _a_b_c_(int _x) { return _x + 1; }"]
    ["int _r = _helper();", "int r_ = _a_b_c_(_r);", "println(\"{_r} {r_}\");"] ["4 5"] ]

-- 予約された名前の検査は、全てコンパイルエラーを期待する
#guard (reservedSites ++ reservedGaps ++ reservedMore).all fun r => declare r.site r.name == .rejected reservedDiag
-- 「識別子の予約」の一覧の12種類の宣言を、全て含む
#guard [Site.struct, .enum, .interface, .typedef, .function, .method, .variable, .constant, .field, .member, .param, .declarator].all
  fun s => reservedSites.any (·.site == s)
#guard (externalCases ++ externalMore).all (·.ending != .normal)
#guard (reservedSites.length, reservedGaps.length, externalCases.length, allowedCases.length) == (13, 4, 2, 5)

end CmVerify.Items.Cm.Call08
