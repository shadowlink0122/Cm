import CmVerify.Items.Cm.Call07Operand.Operand

/-!
# 定義を受理するかどうかを、文書が決めていない演算子の検査

`docs/tutorials/ja/advanced/operators.md` は、`==` と `<` を定義する形だけを載せている。
左と違う型を右に取る比較、`>`、`<=`、`>=`、`!=` の定義、enumへの定義を、受理するかどうかを決めた文書は無い。
そこで、全ての検査を、コンパイルエラーか、正しい結果のどちらかとする（名前の先頭に `undecided_` が付く）。

- `other_<右の値>_<eq か lt>`: `==` と `!=`、または `<` と `>=` が、定義した本体を呼ぶ
- `left_<左の書き方>_<右の値>_<eq か lt>` と `right_<右の書き方>_<右の値>_<eq か lt>`: 左と右の値を置く場所を変える
- `swapped_<右の値>_<gt か le>`: `<` から導かれる `>` と `<=` が、左右を取り違えない
- `own_<演算子>_<定義の形>_<構造体>`: 自分で定義した `>`、`<=`、`>=`、`!=` が呼ばれる
- `enum_<種類>_<演算子>`: enumに定義した演算子が呼ばれる

本体は、受け取った左右の値を出力する（呼ばれないことと、値の取り違えが、いつも出力に出る）。
-/

namespace CmVerify.Items.Cm.Call07Operand

/-- 比較の演算子の組（`==` と `!=`、`<` と `>=`） -/
structure Pair where
  tag : String
  /-- 定義する演算子と、それから導かれる演算子 -/
  base : String
  derived : String

def pairs : List Pair := [⟨"eq", "==", "!="⟩, ⟨"lt", "<", ">="⟩]

/-- 比較する左の構造体の名前 -/
def measure (r : Right) : String := s!"Of_{r.tag}"

/-- 比較の演算子を定義した構造体の宣言（左の鍵 `n * 2` を、右の鍵に足した数と比べる。`n` が 5 なら真、6 なら偽） -/
def compareDecls (r : Right) (p : Pair) : List String :=
  let n := measure r
  let bias := (if p.tag == "eq" then 10 else 11) - r.value
  r.decls ++ [s!"struct {n} \{ int n; int c; }",
    s!"impl {n} \{ operator bool {p.base}({r.ty} k) \{ int key = {r.key}; println(\"\{self.n} {p.base} \{key}\"); return self.n * 2 {p.base} key + ({bias}); } }"]

/-- 左の値 `a`（鍵が 5）と `b`（鍵が 6）を、右の値と比べる検査 -/
def compareCase (name title : String) (r : Right) (p : Pair) (more pre : List String) (a b right : String) : ExecCase :=
  let called (k : Nat) : Line := .exact s!"{k} {p.base} {r.value}" s!"{title}の `{p.base}` と `{p.derived}` の本体が受け取る値"
  .undecided name (compareDecls r p ++ more)
    (r.pre ++ pre ++ [s!"bool p = {a} {p.base} {right};", s!"bool q = {b} {p.base} {right};", s!"bool s = {a} {p.derived} {right};", s!"bool t = {b} {p.derived} {right};", "println(\"{p} {q} {s} {t}\");"])
    [called 5, called 6, called 5, called 6, .exact "true false false true" s!"{title}の `{p.base}` と `{p.derived}` の結果"]

/-- 左の構造体の値 -/
def leftValue (r : Right) (n : Nat) : String := s!"{measure r}\{n: {n}, c: 2}"

def leftVariables (r : Right) : List String := [s!"{measure r} a = {leftValue r 5};", s!"{measure r} b = {leftValue r 6};"]

def otherCases : List ExecCase := rights.flatMap fun r => pairs.map fun p =>
  compareCase s!"other_{r.tag}_{p.tag}" s!"右が{r.title}のとき" r p [] (leftVariables r) "a" "b" r.expr

/-- 左と右の書き方を変える検査に使う右の値 -/
def sampleTags : List String := ["int_variable", "double_variable", "string_literal", "slice_variable", "struct_literal", "payload_value"]
def samples : List Right := rights.filter fun r => sampleTags.contains r.tag

/-- 左の値の置き場所（名前、説明、宣言、準備、鍵が 5 の値と 6 の値を読む式。`@N` は構造体の名前、`@5` と `@6` はその値） -/
def leftForms : List (String × String × List String × List String × String × String) := [
  ("field", "フィールド", ["struct Room_@T { int z; @N one; @N two; }"], ["Room_@T h = Room_@T{z: 1, one: @5, two: @6};"], "h.one", "h.two"),
  ("array", "固定長配列の要素", [], ["@N[2] xs = [@5, @6];"], "xs[0]", "xs[1]"),
  ("slice", "スライスの要素", [], ["@N[] xs = [@5, @6];"], "xs[0]", "xs[1]"),
  ("pointer", "ポインタの指す先", [], ["@N a = @5;", "@N b = @6;", "@N* pa = &a;", "@N* pb = &b;"], "*pa", "*pb"),
  ("call", "関数の戻り値", ["@N make_@T(int n) { return @N{n: n, c: 2}; }"], [], "make_@T(5)", "make_@T(6)"),
  ("literal", "構造体リテラル", [], [], "@5", "@6") ]

def leftCases : List ExecCase := samples.flatMap fun r => pairs.flatMap fun p => leftForms.map fun (tag, title, more, pre, a, b) =>
  let fill (t : String) : String := (((t.replace "@5" (leftValue r 5)).replace "@6" (leftValue r 6)).replace "@N" (measure r)).replace "@T" r.tag
  compareCase s!"left_{tag}_{r.tag}_{p.tag}" s!"左が{title}、右が{r.title}のとき" r p (more.map fill) (pre.map fill) (fill a) (fill b) r.expr

/-- 右の値の置き場所（名前、説明、宣言、準備、読む式。`@R` は右の型、`@V` はその値） -/
def rightForms : List (String × String × List String × List String × String) := [
  ("field", "フィールド", ["struct Keep_@T { int z; @R r; int y; }"], ["Keep_@T h = Keep_@T{z: 1, r: @V, y: 2};"], "h.r"),
  ("element", "固定長配列の要素のフィールド", ["struct Keep_@T { int z; @R r; int y; }"], ["Keep_@T[2] hs = [Keep_@T{z: 1, r: @V, y: 2}, Keep_@T{z: 3, r: @V, y: 4}];"], "hs[1].r"),
  ("pointer", "ポインタの指す先のフィールド", ["struct Keep_@T { int z; @R r; int y; }"], ["Keep_@T h = Keep_@T{z: 1, r: @V, y: 2};", "Keep_@T* ph = &h;"], "ph->r"),
  ("call", "関数の戻り値", ["@R give_@T(@R v) { return v; }"], ["@R kept = @V;"], "give_@T(kept)"),
  ("paren", "括弧で囲んだ変数", [], ["@R kept = @V;"], "(kept)") ]

def rightCases : List ExecCase := samples.flatMap fun r => pairs.flatMap fun p => rightForms.map fun (tag, title, more, pre, e) =>
  let fill (t : String) : String := ((t.replace "@V" r.expr).replace "@R" r.ty).replace "@T" r.tag
  compareCase s!"right_{tag}_{r.tag}_{p.tag}" s!"右が{title}（{r.title}）のとき" r p (more.map fill) (pre.map fill ++ leftVariables r) "a" "b" (fill e)

/-- 右の値の構造体が、左と同じ大きさで、フィールドの順だけが違う右の値 -/
def turned : Right := { tag := "struct_turned", title := "フィールドの順が違う構造体の変数", decls := ["struct Turned { int z; int h; }"], ty := "Turned", key := "k.h", pre := ["Turned r = Turned{z: 1, h: 7};"], expr := "r" }

/-- 導かれる `>` と `<=` の検査に使う右の値（取り違えたときの結果が、変数の外の値で決まらないもの） -/
def turnedRights : List Right :=
  turned :: rights.filter fun r => ["int_variable", "int_short", "long_variable", "uint_utiny", "double_variable", "char_literal", "bool_expression", "fixed_variable", "enum_variant"].contains r.tag

def swappedCases : List ExecCase := turnedRights.flatMap fun r => [("gt", ">", "false true"), ("le", "<=", "true false")].map fun (tag, sym, want) =>
  let p : Pair := ⟨"lt", "<", ">="⟩
  let called (k : Nat) : Line := .exact s!"{k} < {r.value}" s!"右が{r.title}のときの、`{sym}` から呼ばれる `<` の本体が受け取る値"
  .undecided s!"swapped_{r.tag}_{tag}" (compareDecls r p) (r.pre ++ leftVariables r ++ [s!"bool p = a {sym} {r.expr};", s!"bool q = b {sym} {r.expr};", "println(\"{p} {q}\");"])
    [called 5, called 6, .exact want s!"右が{r.title}のときの `{sym}` の結果"]

/-- 自分で定義する、導かれる演算子（名前、記号、元になる演算子、鍵が 1 と 2 の値を「1と2」「2と1」「1と1」の順に比べた結果） -/
def ownOps : List (String × String × String × String) :=
  [("gt", ">", "<", "false true false"), ("le", "<=", "<", "true false true"), ("ge", ">=", "<", "false true true"), ("ne", "!=", "==", "true true false")]

/-- 構造体の形（名前、説明、フィールド、鍵が `@K` の値） -/
def ownKinds : List (String × String × String × String) :=
  [("small", "8バイトの構造体", "int key; int z;", "key: @K, z: 0"), ("wide", "40バイトの構造体", "long a; long b; long c; long d; int key;", "a: 1, b: 2, c: 3, d: 4, key: @K")]

def ownCases : List ExecCase := ownOps.flatMap fun (tag, sym, base, want) => ownKinds.flatMap fun (kind, title, fields, value) =>
  [("alone", "その演算子だけを定義する"), ("both", "元になる演算子も定義する"), ("interface", "その演算子を求めるインターフェースを実装する")].map fun (how, what) =>
    let n := s!"Own_{tag}_{kind}_{how}"
    let op (o : String) : String := s!"operator bool {o}({n} k) \{ println(\"\{self.key} {o} \{k.key}\"); return self.key {o} k.key; }"
    let impl := match how with
      | "both" => [s!"impl {n} \{ {op base} {op sym} }"]
      | "interface" => [s!"interface Has_{n}<Item> \{ operator bool {sym}(Item other); }", s!"impl {n} for Has_{n} \{ {op sym} }"]
      | _ => [s!"impl {n} \{ {op sym} }"]
    let line (a b : Nat) : Line := .exact s!"{a} {sym} {b}" s!"{title}で、{what}ときの、`{sym}` の本体が受け取る値"
    .undecided s!"own_{tag}_{how}_{kind}" ([s!"struct {n} \{ {fields} }"] ++ impl)
      [s!"{n} a = {n}\{{value.replace "@K" "1"}};", s!"{n} b = {n}\{{value.replace "@K" "2"}};", s!"bool p = a {sym} b;", s!"bool q = b {sym} a;", s!"bool s = a {sym} a;", "println(\"{p} {q} {s}\");"]
      [line 1 2, line 2 1, line 1 1, .exact want s!"{title}で、{what}ときの `{sym}` の結果"]

/-- enumに演算子を定義する検査の、左のenum（名前、説明、宣言、左の値、右の値、結果の値、整数を読む式の前と後ろ） -/
def enumKinds : List (String × String × List String × String × String × String × String × String) := [
  ("value", "値だけのenum", ["enum Grade { Low = 1, Mid = 5, High = 9 }"], "Grade::Low", "Grade::Mid", "Grade::High", "(", " as int)"),
  ("payload", "ペイロード付きのenum", ["enum Parcel { Nothing, Weight(int) }", "int weigh(Parcel v) { return match (v) { Parcel::Nothing => 0, Parcel::Weight(n) => n }; }"], "Parcel::Weight(1)", "Parcel::Weight(5)", "Parcel::Weight(9)", "weigh(", ")") ]

/-- enumに定義した演算子の検査（本体が呼ばれたことを、本体の出力で確かめる） -/
def enumCases : List ExecCase := enumKinds.flatMap fun (tag, title, decls, left, right, result, pre, post) =>
  let ty := if tag == "value" then "Grade" else "Parcel"
  let body (o : String) : String := "println(\"{" ++ pre ++ "self" ++ post ++ "} " ++ o ++ " {" ++ pre ++ "o" ++ post ++ "}\");"
  let vars := [s!"{ty} a = {left};", s!"{ty} b = {right};"]
  let called (o : String) : Line := .exact s!"1 {o} 5" s!"{title}に定義した `{o}` の本体が受け取る値"
  (ops.flatMap fun (sym, name, _) => [false, true].map fun assign =>
    .undecided s!"enum_{tag}_{name}{if assign then "_assign" else ""}" (decls ++ [s!"impl {ty} \{ operator {ty} {sym}({ty} o) \{ {body sym} return {result}; } }"])
      (vars ++ (if assign then [s!"a {sym}= b;", "println(\"{" ++ pre ++ "a" ++ post ++ "}\");"] else [s!"{ty} x = a {sym} b;", "println(\"{" ++ pre ++ "x" ++ post ++ "}\");"]))
      [called sym, .exact "9" s!"{title}に定義した `{sym}{if assign then "=" else ""}` の結果"]) ++
  [("eq", "==", "true"), ("lt", "<", "false")].map fun (name, sym, want) =>
    .undecided s!"enum_{tag}_{name}" (decls ++ [s!"impl {ty} \{ operator bool {sym}({ty} o) \{ {body sym} return {want}; } }"])
      (vars ++ [s!"bool p = a {sym} b;", "println(\"{p}\");"]) [called sym, .exact want s!"{title}に定義した `{sym}` の結果"]

def compareCases : List ExecCase := otherCases ++ leftCases ++ rightCases ++ swappedCases ++ ownCases ++ enumCases

end CmVerify.Items.Cm.Call07Operand
