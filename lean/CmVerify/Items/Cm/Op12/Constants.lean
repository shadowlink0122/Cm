import CmVerify.Items.Cm.Op12.Compare

/-!
# CM-OP-12 の、定数だけの式

被演算子が全て定数の連結と比較を、式を書く場所（経路）を変えて確かめる。
コンパイラが式をコンパイル時に計算する場合も、実行時に計算する場合も、値は同じになるはずである。

- 経路は `Path` に並べる
  - リテラルを被演算子にして、実引数、ローカル変数の初期化子、ローカルの `const`、グローバルの `const`、グローバル変数の初期化子、仮引数の無い関数の `return` に書く
  - 名前付きの定数（グローバルの `const`）と、リテラルで初期化したローカル変数を被演算子にする
  - 実行時の値の検査と同じ関数を、リテラルの実引数で呼ぶ
- グローバル変数の初期化子に書いた文字列の連結と比較は、入口の関数の本体より前に、宣言の順で計算される（`docs/design/CANONICAL_SPEC.md` の10.19節）
- 式の形は、実行時の値の検査と同じ木（`Shape` と、6つの比較）から、仮引数をリテラルや名前に置き換えて作る
- 期待する値は、同じ木を `CmVerify/Spec/Text.lean` の定義で計算して求める
- 波括弧を含む値をグローバルの `const` に入れる組は、別の検査（名前の終わりが `_brace`）に分ける
  - `docs/tutorials/ja/basics/string-interpolation.md` は、リテラルの波括弧は文脈を問わず `{{` と `}}` で書き、`\{` と `\}` も同じ意味だと書いている
  - グローバルの `const` を、波括弧のエスケープを含むリテラルで初期化したときの値を、他の経路と分けて確かめるためである
-/

namespace CmVerify.Items.Cm.Op12

open CmVerify.Gen
open CmVerify.Spec

/-- `bool` の値を出力する関数 -/
def showFlagDecl : String := "void show_flag(bool b) { println(\"{b}\"); }"

/-- 定数の式を書く場所 -/
inductive Path where
  /-- リテラルの式を、実引数にそのまま書く -/
  | arg
  /-- リテラルの式を、ローカル変数の初期化子に書く -/
  | localVar
  /-- リテラルの式を、ローカルの `const` の初期化子に書く -/
  | localConst
  /-- リテラルの式を、グローバルの `const` の初期化子に書く -/
  | globalConst
  /-- リテラルの式を、グローバル変数の初期化子に書く -/
  | globalVar
  /-- グローバルの `const` どうしの式を、関数の中に書く -/
  | named
  /-- グローバルの `const` どうしの式を、グローバル変数の初期化子に書く -/
  | globalNamed
  /-- リテラルで初期化したローカル変数どうしの式を書く -/
  | locals
  /-- リテラルの式を、仮引数の無い関数の `return` に書く -/
  | ret
  /-- 実行時の値の検査と同じ関数を、リテラルの実引数で呼ぶ -/
  | call
  deriving Repr, BEq, Inhabited

namespace Path

def all : List Path := [.arg, .localVar, .localConst, .globalConst, .globalVar, .named, .globalNamed, .locals, .ret, .call]

/-- 組み合わせの名前に入れる名前 -/
def name : Path → String
  | .arg => "arg"
  | .localVar => "local"
  | .localConst => "local_const"
  | .globalConst => "global_const"
  | .globalVar => "global_var"
  | .named => "named"
  | .globalNamed => "global_named"
  | .locals => "locals"
  | .ret => "ret"
  | .call => "call"

end Path

/-- 定数の経路で確かめる式の形 -/
inductive Form where
  /-- 連結の式 -/
  | cat (s : Shape)
  /-- 2つの文字列の比較 -/
  | rel (op : CmpOp)
  deriving Inhabited

namespace Form

/-- 組み合わせの名前に入れる名前 -/
def name : Form → String
  | .cat s => s.name
  | .rel op => op.name

/-- 被演算子の名前 -/
def params : Form → List String
  | .cat s => s.params
  | .rel _ => ["a", "b"]

/-- 式の型 -/
def ty : Form → Ty
  | .cat _ => .str
  | .rel _ => .bool

/-- 被演算子を `sub` で置き換えた、Cmのソースの式 -/
def src (f : Form) (sub : String → Expr) : String :=
  match f with
  | .cat s => (s.body.subst sub).src
  | .rel op => ({ op, l := sub "a", r := sub "b" } : Rel).src

/-- 式の値 -/
def val (f : Form) (env : List (String × String)) : V :=
  match f with
  | .cat s => .s (s.body.val env)
  | .rel op => .b (({ op, l := .var "a", r := .var "b" } : Rel).val env)

/-- 実行時の値の検査と同じ関数 -/
def fn : Form → Fn
  | .cat s => s.fn
  | .rel op => compareFn op

end Form

/--
1つの経路と1つの式の形について、被演算子の値の組（`insts`）ごとに、式を書いて値を出力する検査。
文字列の結果は、値ごとに、そのまま出力できるかどうかで出力の書き方を選ぶ。
-/
def constCase (path : Path) (form : Form) (insts : List (List String)) (suffix : String := "") : ExecCase :=
  let cname := s!"const_{path.name}_{form.name}{suffix}"
  -- 名前を付ける値（同じ内容の値は、1つの名前にする）
  let values := dedup insts.flatten
  let indexOf := fun (v : String) => (values.findIdx? (· == v)).getD 0
  let tyName := form.ty.name
  let rows := insts.zipIdx.map fun (vals, i) =>
    let env := form.params.zip vals
    let valueOf := fun (p : String) => (env.lookup p).getD ""
    let lits := fun (p : String) => Expr.str (valueOf p)
    let namedBy := fun (stem : String) (p : String) => Expr.var s!"{stem}{indexOf (valueOf p)}"
    let literalSrc := form.src lits
    let result := form.val env
    let display := Display.of [result.str]
    let showStmt := fun (e : String) =>
      match form.ty with
      | .str => display.stmt e
      | _ => s!"show_flag({e});"
    let showDecls :=
      match form.ty with
      | .str => display.decls
      | _ => [showFlagDecl]
    let lines :=
      match result with
      | .s v => display.lines literalSrc v
      | other => [Line.exact other.text literalSrc]
    let (decls, stmts) : List String × List String :=
      match path with
      | .arg => ([], [showStmt literalSrc])
      | .localVar => ([], [s!"{tyName} r{i} = {literalSrc};", showStmt s!"r{i}"])
      | .localConst => ([], [s!"const {tyName} r{i} = {literalSrc};", showStmt s!"r{i}"])
      | .globalConst => ([s!"const {tyName} k_{cname}_{i} = {literalSrc};"], [showStmt s!"k_{cname}_{i}"])
      | .globalVar => ([s!"{tyName} g_{cname}_{i} = {literalSrc};"], [showStmt s!"g_{cname}_{i}"])
      | .named => ([], [showStmt (form.src (namedBy s!"k_{cname}_v"))])
      | .globalNamed => ([s!"{tyName} g_{cname}_{i} = {form.src (namedBy s!"k_{cname}_v")};"], [showStmt s!"g_{cname}_{i}"])
      | .locals => ([], [showStmt (form.src (namedBy "v"))])
      | .ret => ([s!"{tyName} k_{cname}_{i}() \{ return {literalSrc}; }"], [showStmt s!"k_{cname}_{i}()"])
      | .call => ([], [showStmt s!"{form.fn.name}({", ".intercalate (vals.map lit)})"])
    (decls ++ showDecls, stmts, lines)
  -- 被演算子に付ける名前の宣言（グローバルの宣言は、それを使う初期化子より前に置く）
  let (headDecls, headStmts) : List String × List String :=
    match path with
    | .named | .globalNamed => (values.zipIdx.map fun (v, j) => s!"const string k_{cname}_v{j} = {lit v};", [])
    | .locals => ([], values.zipIdx.map fun (v, j) => s!"string v{j} = {lit v};")
    | .call => (form.fn.decls, [])
    | _ => ([], [])
  { name := cname
    decls := dedup (headDecls ++ rows.flatMap (·.1))
    body := headStmts ++ rows.flatMap (·.2.1)
    expect := rows.flatMap (·.2.2) }

/-- 値の全ての組（`n` 個ずつ） -/
def tuples (pool : List String) : Nat → List (List String)
  | 0 => [[]]
  | n + 1 => pool.flatMap fun x => (tuples pool n).map (x :: ·)

#guard tuples ["a", "b"] 2 == [["a", "a"], ["a", "b"], ["b", "a"], ["b", "b"]]

/-- 定数の経路の、2つの連結に使う値（非ASCIIの文字、波括弧、エスケープで書く文字を含む） -/
def constCatPool : List String := ["", "ab", "é", "{x}", "😀 ", "\t\\\"", "あい"]

/-- 定数の経路の、3つの連結に使う値 -/
def constCatFew : List String := ["", "x", "é\t"]

/-- 定数の経路の比較に使う値 -/
def constCmpPool : List String := ["ab", "", "é", "A", "b", "😀", "a", "abc", "～"]

-- 定数の経路の値は、埋め込みのNULを含まない（埋め込みのNULを含むリテラルは、専用の検査で確かめる）
#guard (constCatPool ++ constCatFew ++ constCmpPool).all (!hasNul ·)

/-- 定数の経路で確かめる式の形と、被演算子の値の組 -/
def constForms : List (Form × List (List String)) :=
  (concatShapes.filter fun s => ["cat2", "cat3", "cat3_right"].contains s.name).map (fun s =>
    (Form.cat s, tuples (if s.params.length == 2 then constCatPool else constCatFew) s.params.length)) ++
  cmpOps.map fun op => (Form.rel op, tuples constCmpPool 2)

/-- 波括弧を含むかどうか -/
def hasBrace (s : String) : Bool := s.toList.any fun c => c == '{' || c == '}'

/-- 被演算子の値を、グローバルの `const` に入れる経路かどうか -/
def Path.namesGlobals : Path → Bool
  | .named => true
  | .globalNamed => true
  | _ => false

/--
1つの経路の検査。
被演算子の値をグローバルの `const` に入れる経路では、波括弧を含む値の組を、別の検査に分ける。
-/
def constCases (path : Path) : List ExecCase :=
  constForms.flatMap fun (form, insts) =>
    if path.namesGlobals then
      let plain := insts.filter fun vals => !vals.any hasBrace
      let braced := insts.filter fun vals => vals.any hasBrace
      [constCase path form plain] ++ (if braced.isEmpty then [] else [constCase path form braced "_brace"])
    else [constCase path form insts]

-- 波括弧を含む値の組を分けた検査は、2つの経路に1つずつある
#guard (Path.all.flatMap constCases).filterMap (fun c => if c.name.endsWith "_brace" then some c.name else none) ==
  ["const_named_cat2_brace", "const_global_named_cat2_brace"]
-- 分けた後の検査は、グローバルの `const` を、波括弧を含むリテラルで初期化しない
#guard ([Path.named, Path.globalNamed].flatMap constCases).all fun c =>
  c.name.endsWith "_brace" || c.decls.all fun d => !(d.startsWith "const string") || (d.splitOn "\\{").length == 1

-- 確かめる式の形は、連結が3つと、比較が6つである
#guard constForms.map (·.1.name) == ["cat2", "cat3", "cat3_right", "eq", "ne", "lt", "le", "gt", "ge"]
-- 経路ごとの書き方
#guard (constCase .arg (.rel .lt) [["ab", "b"]]).body == ["show_flag(\"ab\" < \"b\");"]
#guard (constCase .localVar (.rel .ge) [["ab", "b"], ["", "é"]]).body ==
  ["bool r0 = \"ab\" >= \"b\";", "show_flag(r0);", "bool r1 = \"\" >= \"é\";", "show_flag(r1);"]
#guard (constCase .localConst (.rel .eq) [["ab", "b"]]).body == ["const bool r0 = \"ab\" == \"b\";", "show_flag(r0);"]
#guard (constCase .globalConst (.rel .ne) [["ab", "b"]]).decls == ["const bool k_const_global_const_ne_0 = \"ab\" != \"b\";", showFlagDecl]
#guard (constCase .globalConst (.rel .ne) [["ab", "b"]]).body == ["show_flag(k_const_global_const_ne_0);"]
#guard (constCase .globalVar (.rel .le) [["ab", "b"]]).decls == ["bool g_const_global_var_le_0 = \"ab\" <= \"b\";", showFlagDecl]
#guard (constCase .named (.rel .gt) [["ab", "b"], ["b", "b"]]).decls ==
  ["const string k_const_named_gt_v0 = \"ab\";", "const string k_const_named_gt_v1 = \"b\";", showFlagDecl]
#guard (constCase .named (.rel .gt) [["ab", "b"], ["b", "b"]]).body ==
  ["show_flag(k_const_named_gt_v0 > k_const_named_gt_v1);", "show_flag(k_const_named_gt_v1 > k_const_named_gt_v1);"]
#guard (constCase .globalNamed (.rel .lt) [["ab", "b"]]).decls == [
  "const string k_const_global_named_lt_v0 = \"ab\";", "const string k_const_global_named_lt_v1 = \"b\";",
  "bool g_const_global_named_lt_0 = k_const_global_named_lt_v0 < k_const_global_named_lt_v1;", showFlagDecl ]
#guard (constCase .locals (.rel .lt) [["ab", "b"]]).body == ["string v0 = \"ab\";", "string v1 = \"b\";", "show_flag(v0 < v1);"]
#guard (constCase .ret (.rel .lt) [["ab", "b"]]).decls == ["bool k_const_ret_lt_0() { return \"ab\" < \"b\"; }", showFlagDecl]
#guard (constCase .ret (.rel .lt) [["ab", "b"]]).body == ["show_flag(k_const_ret_lt_0());"]
#guard (constCase .call (.rel .lt) [["ab", "b"]]).body == ["show_flag(lt_text(\"ab\", \"b\"));"]
#guard (constCase .call (.rel .lt) [["ab", "b"]]).decls == ["bool lt_text(string a, string b) { return a < b; }", showFlagDecl]
-- 連結の結果は、値ごとに出力の書き方を選ぶ
#guard ((constForms.find? (·.1.name == "cat3_right")).map fun (form, _) => (constCase .arg form [["x", "", "x"], ["x", "é\t", ""]]).body) ==
  some ["show_text(\"x\" + (\"\" + \"x\"));", "show_bytes(\"x\" + (\"é\\t\" + \"\"));"]
#guard ((constForms.find? (·.1.name == "cat2")).map fun (form, _) => (constCase .globalVar form [["ab", "é"]]).decls) ==
  some ["string g_const_global_var_cat2_0 = \"ab\" + \"é\";", showBytesDecl, showTextDecl]
#guard ((constForms.find? (·.1.name == "cat2")).map fun (form, _) => ((constCase .globalVar form [["ab", "é"]]).expect.map (·.text))) ==
  some ["v=[abé]", "len=3 blen=4", "b=97", "b=98", "b=195", "b=169"]
#guard (constCase .arg (.rel .lt) [["ab", "b"], ["b", "ab"], ["é", "😀"], ["～", "😀"]]).expect.map (·.text) == ["true", "false", "true", "true"]

end CmVerify.Items.Cm.Op12
