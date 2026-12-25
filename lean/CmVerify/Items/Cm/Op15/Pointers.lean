import CmVerify.Items.Cm.Op15.Kinds

/-!
# CM-OP-15 の、ポインタの `==` と `!=` の検査

ポインタと `null` の比較と、ポインタどうしの比較を確かめる。

- ポインタの型は、`int*`、構造体へのポインタ（`Node*`）、`void*` である
- ポインタの値の作り方
  - 変数のアドレス（`&x`）
  - `null` を変換した値（`null as int*`）
  - 初期化子なしで宣言した変数（ゼロ値は `null`。`docs/design/CANONICAL_SPEC.md` の10.6節）
  - 構造体リテラルのフィールドに書いた `null`
  - 後から代入し直した値、関数の戻り値、グローバル変数、構造体のフィールド、配列の要素
- `null` との比較は、仮引数で受け取って比べた結果、`null` を右に書いた結果、`null` を左に書いた結果を、1行に並べて出力する
- ポインタどうしの比較は、`int*` だけで、少数の組を確かめる（同じ変数のアドレス、内容が同じ別の変数のアドレス、`null` どうし）
- `null` に着くまでリストをたどる処理と、終わりの位置に着くまで配列をたどる処理も確かめる

チュートリアルの「Null ポインタ」の例（`int* p = null;`）は、書かれたとおりの文で確かめる。
ほかの検査では、`null` のポインタを、`null as int*` の形、構造体リテラルのフィールド、グローバル変数の初期化子で作る。
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- ポインタの値を表す式 -/
structure PtrExpr where
  /-- Cmの式 -/
  expr : String
  /-- 値 -/
  ref : Variant.Ref
  /-- 説明 -/
  note : String
  deriving Inhabited

/-- 検査するポインタの型と、その値 -/
structure PtrSubject where
  /-- 名前（生成する関数と、検査の名前に使う） -/
  name : String
  /-- Cmのソースでの型 -/
  ty : String
  /-- 指す先の型の宣言 -/
  structs : List String := []
  /-- 値を用意する文 -/
  setup : List String
  /-- 比べる式 -/
  exprs : List PtrExpr
  deriving Inhabited

namespace PtrSubject

/-- ポインタを仮引数で受け取って、`null` と比べる関数の名前 -/
def nullName (s : PtrSubject) (rel : Rel) : String := s!"null_{rel.name}_{s.name}"

/-- ポインタを仮引数で受け取って、`null` と比べる関数 -/
def nullDecl (s : PtrSubject) (rel : Rel) : String :=
  s!"bool {s.nullName rel}({s.ty} p) \{ return p {rel.symbol} null; }"

/-- 2つのポインタを仮引数で受け取って比べる関数の名前 -/
def pairName (s : PtrSubject) (rel : Rel) : String := s!"ptr_{rel.name}_{s.name}"

/-- 2つのポインタを仮引数で受け取って比べる関数 -/
def pairDecl (s : PtrSubject) (rel : Rel) : String :=
  s!"bool {s.pairName rel}({s.ty} a, {s.ty} b) \{ return a {rel.symbol} b; }"

/-- 1つの式を `null` と比べて出力する文 -/
def nullLine (s : PtrSubject) (rel : Rel) (e : String) : String :=
  printExprs [s!"{s.nullName rel}({e})", s!"{e} {rel.symbol} null", s!"null {rel.symbol} {e}"]

end PtrSubject

/-- 連結リストの節 -/
def nodeDecl : String := "struct Node { int v; Node* next; }"

/-- `int*` -/
def intPtr : PtrSubject :=
  { name := "int"
    ty := "int*"
    setup := [
      "int x = 10;",
      "int y = 10;",
      "int* px = &x;",
      "int* py = &y;",
      "int* pn = null as int*;",
      "int* pz;",
      "int* pq = &x;" ]
    exprs := [
      { expr := "px", ref := .to 0, note := "x のアドレス" },
      { expr := "py", ref := .to 1, note := "y のアドレス（内容は x と同じ）" },
      { expr := "pn", ref := .null, note := "null as int*" },
      { expr := "pz", ref := .null, note := "初期化子なしで宣言した変数" },
      { expr := "pq", ref := .to 0, note := "x のアドレス（別の変数に入れた）" } ] }

/-- 構造体へのポインタ -/
def nodePtr : PtrSubject :=
  { name := "Node"
    ty := "Node*"
    structs := [nodeDecl]
    setup := [
      "Node tail = Node{v: 2, next: null};",
      "Node head = Node{v: 1, next: &tail};",
      "Node* pt = &tail;",
      "Node* pn = null as Node*;",
      "Node* pz;" ]
    exprs := [
      { expr := "tail.next", ref := .null, note := "構造体リテラルのフィールドに書いた null" },
      { expr := "head.next", ref := .to 0, note := "フィールドに入れた tail のアドレス" },
      { expr := "pt", ref := .to 0, note := "tail のアドレス" },
      { expr := "pn", ref := .null, note := "null as Node*" },
      { expr := "pz", ref := .null, note := "初期化子なしで宣言した変数" } ] }

/-- `void*` -/
def voidPtr : PtrSubject :=
  { name := "void"
    ty := "void*"
    setup := [
      "int x = 10;",
      "void* v1 = &x as void*;",
      "void* v2 = null as void*;",
      "void* v3;" ]
    exprs := [
      { expr := "v1", ref := .to 0, note := "x のアドレスを void* に変換した値" },
      { expr := "v2", ref := .null, note := "null as void*" },
      { expr := "v3", ref := .null, note := "初期化子なしで宣言した変数" } ] }

/-- ポインタの型 -/
def ptrSubjects : List PtrSubject := [intPtr, nodePtr, voidPtr]

/-- ポインタの値を、`null` と比べる検査 -/
def ptrNullCase (s : PtrSubject) (rel : Rel) : ExecCase :=
  { name := s!"ptr_null_{rel.name}_{s.name}"
    decls := s.structs ++ [s.nullDecl rel]
    body := s.setup ++ s.exprs.map fun e => s.nullLine rel e.expr
    expect := s.exprs.map fun e =>
      resultLine (rel.evalRef e.ref .null) 3 s!"{s.ty} の {e.expr}（{e.note}）と null の {rel.symbol}" }

/-- ポインタの値どうしを、全ての組について比べる検査 -/
def ptrPairCase (s : PtrSubject) (rel : Rel) : ExecCase :=
  let ps := allPairs s.exprs.length
  let ex := fun (i : Nat) => s.exprs.getD i default
  { name := s!"ptr_pair_{rel.name}_{s.name}"
    decls := s.structs ++ [s.pairDecl rel]
    body := s.setup ++ ps.map fun (i, j) =>
      printExprs [s!"{s.pairName rel}({(ex i).expr}, {(ex j).expr})", s!"{(ex i).expr} {rel.symbol} {(ex j).expr}"]
    expect := ps.map fun (i, j) =>
      resultLine (rel.evalRef (ex i).ref (ex j).ref) 2
        s!"{s.ty} の {(ex i).expr}（{(ex i).note}）と {(ex j).expr}（{(ex j).note}）の {rel.symbol}" }

/-- 値の移り変わりを、順に `null` と比べる検査（`steps` は、値を変える文と、その後の値） -/
def ptrStepsCase (name : String) (s : PtrSubject) (rel : Rel) (decls setup : List String)
    (steps : List (List String × PtrExpr)) : ExecCase :=
  { name := s!"ptr_{name}_{rel.name}"
    decls := s.structs ++ decls ++ [s.nullDecl rel]
    body := setup ++ steps.flatMap fun (stmts, e) => stmts ++ [s.nullLine rel e.expr]
    expect := steps.map fun (_, e) =>
      resultLine (rel.evalRef e.ref .null) 3 s!"{e.expr}（{e.note}）と null の {rel.symbol}" }

/-- 変数へ、アドレス、`null`、別のアドレスを、順に代入し直す検査 -/
def ptrReassignCase (rel : Rel) : ExecCase :=
  ptrStepsCase "reassign" intPtr rel [] ["int x = 10;", "int y = 20;", "int* q = &x;"] [
    ([], { expr := "q", ref := .to 0, note := "x のアドレスで初期化した" }),
    (["q = null as int*;"], { expr := "q", ref := .null, note := "null を代入し直した" }),
    (["q = &y;"], { expr := "q", ref := .to 1, note := "y のアドレスを代入し直した" }) ]

/-- ポインタか `null` を返す関数 -/
def givePtrDecl : String :=
  fnDecl "int* give_ptr(int* a, bool give)" ["if (give) { return a; }", "return null as int*;"]

/-- 関数の戻り値のポインタを、`null` と比べる検査 -/
def ptrReturnCase (rel : Rel) : ExecCase :=
  let s := intPtr
  { name := s!"ptr_return_{rel.name}"
    decls := [givePtrDecl, s.nullDecl rel]
    body := [
      "int x = 10;",
      "bool[2] gives = [true, false];",
      "for (int p = 0; p < 2; p++) {",
      "    " ++ s.nullLine rel "give_ptr(&x, gives[p])",
      "}" ]
    expect := [
      resultLine (rel.evalRef (.to 0) .null) 3 s!"関数が返した x のアドレスと null の {rel.symbol}",
      resultLine (rel.evalRef .null .null) 3 s!"関数が返した null と null の {rel.symbol}" ] }

/--
グローバル変数のポインタを、`null` と比べる検査。

グローバル変数の初期化子には、`null` と、別のグローバル変数のアドレスを書ける（`docs/tutorials/ja/basics/variables.md` の「グローバル変数の初期化」）。
-/
def ptrGlobalCase (rel : Rel) : ExecCase :=
  ptrStepsCase "global" intPtr rel ["int g_target = 7;", "int* g_none = null;", "int* g_addr = &g_target;"] [] [
    ([], { expr := "g_none", ref := .null, note := "null で初期化したグローバル変数" }),
    ([], { expr := "g_addr", ref := .to 0, note := "別のグローバル変数のアドレスで初期化したグローバル変数" }),
    ([], { expr := "&g_target", ref := .to 0, note := "グローバル変数のアドレス" }) ]

/-- ポインタのフィールドを持つ構造体 -/
def holderDecl : String := "struct Holder { int* p; void* raw; }"

/-- 構造体のフィールドのポインタを、`null` と比べる検査 -/
def ptrFieldCase (rel : Rel) : ExecCase :=
  let exprs : List (PtrSubject × PtrExpr) := [
    (intPtr, { expr := "h.p", ref := .null, note := "構造体リテラルのフィールドに書いた null" }),
    (voidPtr, { expr := "h.raw", ref := .null, note := "構造体リテラルのフィールドに書いた null" }),
    (intPtr, { expr := "k.p", ref := .to 0, note := "フィールドに入れた x のアドレス" }),
    (voidPtr, { expr := "k.raw", ref := .to 0, note := "フィールドに入れた x のアドレス" }),
    (intPtr, { expr := "z.p", ref := .null, note := "初期化子なしで宣言した構造体のフィールド" }),
    (voidPtr, { expr := "z.raw", ref := .null, note := "初期化子なしで宣言した構造体のフィールド" }) ]
  { name := s!"ptr_field_{rel.name}"
    decls := [holderDecl, intPtr.nullDecl rel, voidPtr.nullDecl rel]
    body := [
      "int x = 10;",
      "Holder h = Holder{p: null, raw: null};",
      "Holder k = Holder{p: &x, raw: &x as void*};",
      "Holder z;" ] ++ exprs.map fun (s, e) => s.nullLine rel e.expr
    expect := exprs.map fun (_, e) =>
      resultLine (rel.evalRef e.ref .null) 3 s!"{e.expr}（{e.note}）と null の {rel.symbol}" }

/-- 配列の要素のポインタを、`null` と比べる検査 -/
def ptrElementCase (rel : Rel) : ExecCase :=
  ptrStepsCase "element" intPtr rel []
    ["int x = 10;", "int y = 20;", "int*[3] ps = [&x, null as int*, &y];", "int*[2] zs;"] [
    ([], { expr := "ps[0]", ref := .to 0, note := "要素に入れた x のアドレス" }),
    ([], { expr := "ps[1]", ref := .null, note := "要素に入れた null as int*" }),
    ([], { expr := "ps[2]", ref := .to 1, note := "要素に入れた y のアドレス" }),
    ([], { expr := "zs[0]", ref := .null, note := "初期化子なしで宣言した配列の要素" }),
    (["zs[1] = &y;"], { expr := "zs[1]", ref := .to 1, note := "要素へ代入した y のアドレス" }) ]

/-- `null` に着くまでたどった節の数（`next` は、節の番号から次の節へのポインタ。`fuel` は、たどる数の上限） -/
def walkCount (next : Nat → Variant.Ref) : Nat → Variant.Ref → Nat
  | 0, _ => 0
  | fuel + 1, cur =>
    if (Variant.refNe cur .null).val then
      match cur with
      | .to i => 1 + walkCount next fuel (next i)
      | .null => 0
    else 0

/-- 連結リストの節の数を、`null` に着くまでたどって数える関数 -/
def countDecl : String :=
  fnDecl "int count_nodes(Node* head)" [
    "int n = 0;",
    "Node* cur = head;",
    "while (cur != null) {",
    "    n = n + 1;",
    "    cur = cur->next;",
    "}",
    "return n;" ]

/-- `null` に着くまで、連結リストをたどる検査（`tail` は節 `0` で、`head` は節 `1` である） -/
def ptrListCase : ExecCase :=
  let next : Nat → Variant.Ref := fun i => if i == 1 then .to 0 else .null
  let counts := [Variant.Ref.to 1, .to 0, .null].map (walkCount next 8)
  { name := "ptr_list"
    decls := [nodeDecl, countDecl]
    body := [
      "Node tail = Node{v: 2, next: null};",
      "Node head = Node{v: 1, next: &tail};",
      printExprs ["count_nodes(&head)", "count_nodes(&tail)", "count_nodes(null as Node*)"] ]
    expect := [
      Line.exact (" ".intercalate (counts.map toString)) "head から、tail から、null から、cur != null の間たどった節の数" ] }

#guard ptrListCase.expect.map (·.text) == ["2 1 0"]

/-- 位置 `pos` から、終わりの位置 `stop` に着くまで進んだ回数（`fuel` は、進む数の上限） -/
def stepsUntil (stop : Nat) : Nat → Nat → Nat
  | 0, _ => 0
  | fuel + 1, pos => if (Variant.refNe (.to pos) (.to stop)).val then 1 + stepsUntil stop fuel (pos + 1) else 0

/--
終わりの位置に着くまで、配列の要素を1つずつたどる検査。

チュートリアルの「ポインタ演算」の例（`for (int* iter = arr; iter != end; iter++)`）と同じ形のループである。
配列の先頭のアドレスは `&arr[0]` で取り、次の要素へは `iter = iter + 1` で進む（配列からポインタへの変換と、ポインタの `++` は、別の検証項目が扱う）。
-/
def ptrWalkCase : ExecCase :=
  let arr : List Nat := [1, 2, 3, 4, 5]
  let steps := stepsUntil arr.length 16 0
  { name := "ptr_walk"
    body := [
      intTable "arr" arr,
      s!"int* stop = &arr[0] + {arr.length};",
      "int total = 0;",
      "int steps = 0;",
      "for (int* iter = &arr[0]; iter != stop; iter = iter + 1) {",
      "    total = total + *iter;",
      "    steps = steps + 1;",
      "}",
      printExprs ["steps", "total"] ]
    expect := [
      Line.exact s!"{steps} {(arr.take steps).foldl (· + ·) 0}" "iter != stop の間に進んだ回数と、たどった要素の和" ] }

#guard ptrWalkCase.expect.map (·.text) == ["5 15"]

/--
`docs/tutorials/ja/basics/pointers.md` の「Null ポインタ」の例（最後に、検査の終わりを出力する文を足した）。

`int* p = null;` の後の `p == null` は真なので、`Pointer is null` を出力する。
-/
def nullPointerExample : ExecCase :=
  { name := "example_null_pointer"
    body := [
      "int* p = null;",
      "if (p == null) {",
      "    println(\"Pointer is null\");",
      "}",
      "println(\"end\");" ]
    expect :=
      (if (Variant.refEq .null .null).val then [Line.exact "Pointer is null" "p == null が真のときの出力"] else []) ++
      [Line.exact "end" "検査の終わり"] }

#guard nullPointerExample.expect.map (·.text) == ["Pointer is null", "end"]

/-- ポインタの検査 -/
def ptrCases : List ExecCase :=
  Rel.all.flatMap (fun rel =>
    ptrSubjects.map (ptrNullCase · rel) ++
    [ptrPairCase intPtr rel, ptrReassignCase rel, ptrReturnCase rel, ptrGlobalCase rel, ptrFieldCase rel, ptrElementCase rel]) ++
  [ptrListCase, ptrWalkCase]

-- `null` を入れたポインタと `null` の `==` は真で、アドレスを入れたポインタと `null` の `==` は偽である
#guard (ptrNullCase intPtr .eq).expect.map (·.text) ==
  ["false false false", "false false false", "true true true", "true true true", "false false false"]
#guard (ptrNullCase intPtr .ne).expect.map (·.text) ==
  ["true true true", "true true true", "false false false", "false false false", "true true true"]
-- 同じ変数のアドレスどうしと、`null` どうしは等しく、内容が同じ別の変数のアドレスどうしは等しくない
#guard ((ptrPairCase intPtr .eq).expect.map (·.text)).take 5 ==
  ["true true", "false false", "false false", "false false", "true true"]
#guard (((ptrPairCase intPtr .eq).expect.map (·.text)).drop 10).take 5 ==
  ["false false", "false false", "true true", "true true", "false false"]
#guard (ptrNullCase intPtr .eq).body.getD 7 "" == "println(\"{null_eq_int(px)} {px == null} {null == px}\");"
#guard (ptrReassignCase .eq).expect.map (·.text) == ["false false false", "true true true", "false false false"]
#guard (ptrReturnCase .ne).body == [
  "int x = 10;",
  "bool[2] gives = [true, false];",
  "for (int p = 0; p < 2; p++) {",
  "    println(\"{null_ne_int(give_ptr(&x, gives[p]))} {give_ptr(&x, gives[p]) != null} {null != give_ptr(&x, gives[p])}\");",
  "}" ]

end CmVerify.Items.Cm.Op15
