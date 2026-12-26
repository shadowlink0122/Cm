import CmVerify.Items.Cm.Conv12.Positions

/-!
# CM-CONV-12 の、実引数の型が合わない呼び出しの検査

個数の合うコンストラクタの仮引数の型と、実引数の型が合わない呼び出しが、コンパイルエラーになることを確かめる。

型エラーになる組の根拠は、次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.3節の表の「意味変化」の行: `int↔char`、`int↔bool`、`数値↔string` は「`as`必須（従来どおり型エラー）」である
- `docs/design/CANONICAL_SPEC.md` の10.16節: ペイロード付きenumのユニットバリアントは、「`int`の変数や引数へ渡すと、型不一致のコンパイルエラーになる」

検査は `reject_type_<仮引数の型>_<実引数の型>_<実引数の書き方>_<形>` で、実引数の書き方は、リテラル（`lit`）か、変数（`var`）である。
3個の仮引数の、2番目と3番目だけが合わない呼び出し（`reject_type_middle_decl`、`reject_type_last_init`）と、複数のコンストラクタを持つ構造体の、個数の合うコンストラクタと型が合わない呼び出し（`reject_type_overload_decl`）も確かめる。

プログラムは、型の合わない実引数のほかに、警告やエラーになる所を持たない形にする（照合する ` --> ` が、他の診断の位置の行と一致しないようにするため）。

対照の検査（`reject_control_function_int_string`）は、同じ組を関数の実引数に書いた呼び出しで、照合する文字列が、型検査の診断の出力と一致することを確かめる。
-/

namespace CmVerify.Items.Cm.Conv12

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Construct

/-- 実引数の型が合わない呼び出し -/
structure TypeReject where
  /-- 検査の名前に使う名前 -/
  name : String
  /-- 仮引数のCmの型と、意味論の定義での型 -/
  params : List (String × Ty)
  /-- 足す宣言 -/
  decls : List String := []
  /-- 先に置く文 -/
  setup : List String := []
  /-- 実引数の式と、意味論の定義での型 -/
  args : List (String × Ty)
  /-- 呼び出しの形 -/
  form : Form

/-- `int` の仮引数 -/
def pInt : String × Ty := ("int", .int .int)
/-- `string` の仮引数 -/
def pString : String × Ty := ("string", .string)
/-- `bool` の仮引数 -/
def pBool : String × Ty := ("bool", .bool)
/-- `char` の仮引数 -/
def pChar : String × Ty := ("char", .int .char)
/-- `double` の仮引数 -/
def pDouble : String × Ty := ("double", .float .double)
/-- `long` の仮引数 -/
def pLong : String × Ty := ("long", .int .long)

/-- ペイロード付きenumの宣言（10.16節の例と同じ形） -/
def optDecl : String := "enum Opt { Some(int), None }"

/-- 実引数の型が合わない呼び出しの一覧 -/
def typeRejects : List TypeReject := [
  -- `int` の仮引数へ `string`
  { name := "int_string_lit_decl", params := [pInt], args := [("\"x\"", .string)], form := .decl },
  { name := "int_string_lit_init", params := [pInt], args := [("\"x\"", .string)], form := .init },
  { name := "int_string_lit_auto", params := [pInt], args := [("\"x\"", .string)], form := .auto },
  { name := "int_string_var_decl", params := [pInt], setup := ["string src = \"x\";"], args := [("src", .string)], form := .decl },
  -- `string` の仮引数へ `int`
  { name := "string_int_lit_decl", params := [pString], args := [("5", .int .int)], form := .decl },
  { name := "string_int_var_init", params := [pString], setup := ["int src = 5;"], args := [("src", .int .int)], form := .init },
  -- `int` と `bool`
  { name := "int_bool_lit_decl", params := [pInt], args := [("true", .bool)], form := .decl },
  { name := "int_bool_var_decl", params := [pInt], setup := ["bool src = true;"], args := [("src", .bool)], form := .decl },
  { name := "bool_int_var_decl", params := [pBool], setup := ["int src = 1;"], args := [("src", .int .int)], form := .decl },
  { name := "bool_int_lit_init", params := [pBool], args := [("1", .int .int)], form := .init },
  -- `int` と `char`
  { name := "int_char_lit_decl", params := [pInt], args := [("'c'", .int .char)], form := .decl },
  { name := "char_int_var_decl", params := [pChar], setup := ["int src = 65;"], args := [("src", .int .int)], form := .decl },
  -- `int` のほかの数値と `string`
  { name := "double_string_var_decl", params := [pDouble], setup := ["string src = \"x\";"], args := [("src", .string)], form := .decl },
  { name := "string_double_lit_decl", params := [pString], args := [("1.5", .float .double)], form := .decl },
  { name := "long_string_var_decl", params := [pLong], setup := ["string src = \"x\";"], args := [("src", .string)], form := .decl },
  -- `int` の仮引数へ、ペイロード付きenumの値
  { name := "int_tagged_lit_decl", params := [pInt], decls := [optDecl], args := [("Opt::None", .tagged "Opt")], form := .decl },
  { name := "int_tagged_var_decl", params := [pInt], decls := [optDecl], setup := ["Opt src = Opt::None;"]
    args := [("src", .tagged "Opt")], form := .decl },
  -- 3個の仮引数の、2番目と3番目だけが合わない
  { name := "middle_decl", params := [pInt, pInt, pInt]
    args := [("1", .int .int), ("\"x\"", .string), ("3", .int .int)], form := .decl },
  { name := "last_init", params := [pInt, pInt, pInt]
    args := [("1", .int .int), ("2", .int .int), ("\"x\"", .string)], form := .init } ]

namespace TypeReject

/-- 構造体の名前（仮引数の型の名前をつなぐ） -/
def struct (r : TypeReject) : String := "Rj_" ++ "_".intercalate (r.params.map (·.1))

/-- 構造体と、コンストラクタの宣言 -/
def structDecls (r : TypeReject) : List String :=
  let fields := String.join (r.params.zipIdx.map fun ((t, _), i) => s!" {t} f{i};")
  let sets := String.join (r.params.zipIdx.map fun (_, i) => s!" self.f{i} = a{i};")
  [ s!"struct {r.struct} \{{fields} }",
    s!"impl {r.struct} \{ self({paramList (r.params.map (·.1))}) \{{sets} } }" ]

/-- 意味論の定義での結果 -/
def outcome (r : TypeReject) : Option Outcome := Construct.call [r.params.map (·.2)] (r.args.map (·.2))

/-- 検査 -/
def toCase (r : TypeReject) : ExecCase :=
  { name := s!"reject_type_{r.name}"
    decls := r.decls ++ r.structDecls
    body := r.setup ++ [r.form.stmt r.struct "x" (r.args.map (·.1)), printAll ["x.f0"]]
    expect := []
    ending := .reject rejectDiags }

end TypeReject

/-- 複数のコンストラクタを持つ構造体の、個数の合うコンストラクタと型が合わない呼び出し -/
def overloadReject : ExecCase :=
  { name := "reject_type_overload_decl"
    decls := [
      "struct Rj_many { int f0; int f1; }",
      "\n".intercalate [
        "impl Rj_many {",
        "    self() { self.f0 = 1; self.f1 = 2; }",
        "    overload self(int a0) { self.f0 = a0; self.f1 = 20; }",
        "    overload self(int a0, int a1) { self.f0 = a0; self.f1 = a1; }",
        "}" ] ]
    body := ["Rj_many x(3, \"y\");", printAll ["x.f0"]]
    expect := []
    ending := .reject rejectDiags }

/-- 実引数の型が合わない呼び出しが、コンパイルエラーになることの検査 -/
def typeRejectCases : List ExecCase := typeRejects.map (·.toCase) ++ [overloadReject]

/--
対照の検査: 同じ組（`int` の仮引数へ `string`）を、関数の実引数に書いた呼び出し。

コンストラクタの検査が照合する文字列（`rejectDiags`）が、型検査の診断の出力と一致することを確かめるために置く。
関数の実引数の型の検査そのものは、他の検証項目が扱う。
-/
def controlReject : ExecCase :=
  { name := "reject_control_function_int_string"
    decls := ["int ctl_take(int a0) { return a0; }"]
    body := ["int got = ctl_take(\"x\");", printAll ["got"]]
    expect := []
    ending := .reject rejectDiags }

-- 一覧の呼び出しは、全て、意味論の定義でコンパイルエラーになる
#guard typeRejects.all fun r => r.outcome == some .reject
-- 複数のコンストラクタを持つ構造体の呼び出しも、意味論の定義でコンパイルエラーになる
#guard Construct.call [[], [.int .int], [.int .int, .int .int]] [.int .int, .string] == some .reject
-- リテラルの実引数の型は、意味論の定義のリテラルの型と同じである
#guard (intLitTy .string 5) == some (.int .int) && (intLitTy .bool 1) == some (.int .int)
#guard floatLitTy .string == .float .double
-- 実引数の個数は、仮引数の個数と同じである（個数の合うコンストラクタがある）
#guard typeRejects.all fun r => r.params.length == r.args.length
-- 生成するソースの例
#guard (typeRejects.map (·.toCase))[0]?.map (fun c => (c.decls, c.body)) == some (
  ["struct Rj_int { int f0; }", "impl Rj_int { self(int a0) { self.f0 = a0; } }"],
  ["Rj_int x(\"x\");", "println(\"{x.f0}\");"])
#guard (typeRejects.map (·.toCase))[17]?.map (fun c => c.body) == some [
  "Rj_int_int_int x(1, \"x\", 3);", "println(\"{x.f0}\");" ]
#guard typeRejectCases.length == 20 && typeRejectCases.all (·.alone)
-- 対照の検査の組は、コンストラクタの検査の先頭の組と同じで、意味論の定義で型エラーになる
#guard fit (.int .int) .string == some .mismatch
#guard (typeRejects.head?.map fun r => (r.params.map (·.2), r.args.map (·.2))) == some ([.int .int], [.string])
#guard controlReject.alone && controlReject.body == ["int got = ctl_take(\"x\");", "println(\"{got}\");"]

end CmVerify.Items.Cm.Conv12
