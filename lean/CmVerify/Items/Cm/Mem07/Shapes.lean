import CmVerify.Items.Cm.Mem07.Checks
import CmVerify.Spec.Compound
import CmVerify.Spec.Step

/-!
# CM-MEM-07 の、式の形と使い方ごとの検査

要素の更新、フィールドとメソッド、配列を指すポインタ、ジェネリクス、位置の整数の型、文書の例を確かめる。
期待する行は、整数の並びに対する `Spec/Pointer.lean` の定義で求める。
-/

namespace CmVerify.Items.Cm.Mem07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Pointer (Ptr Memory)

/-- 整数の並びの `i` 番目の要素（範囲の外は目印の `@`） -/
def cell (xs : List Int) (i : Int) : String := ((Pointer.index [xs] (at_ 0) i).map (toString ·)).getD "@"

/-- 書き込みの列（位置と値）の後の、整数の並び -/
def poked (xs : List Int) (ws : List (Int × Int)) : List Int :=
  ((ws.foldlM (fun (m : Memory Int) (w : Int × Int) => Pointer.storeAt m (at_ 0) w.1 w.2) [xs]).getD []).getD 0 []

/-- 整数の配列リテラル -/
def ints (xs : List Int) : String := "[" ++ ", ".intercalate (xs.map (toString ·)) ++ "]"

/-- 名前、宣言、本体、期待する行から検査を作る -/
def plain (name : String) (decls body expect : List String) : ExecCase := { name, decls, body, expect := exacts expect }

/-! ## 要素の更新 -/

/-- 要素の更新（複合代入、値を使わない `++` と `--`、値を使う `++` と `--`） -/
inductive Act where
  | comp (op : BinOp) (y : Int)
  | step (f : Step.Fix) (d : Step.Dir)
  | used (f : Step.Fix) (d : Step.Dir)

/-- 更新1つ分（左辺、並びの中の位置、更新） -/
abbrev Edit := String × Int × Act

/-- 更新の文（値を使う形は、変数 `x<番号>` に入れる） -/
def Edit.stmt (ty : String) (e : Edit) (n : Nat) : String :=
  match e.2.2 with
  | .comp op y => s!"{e.1} {Compound.symbol op} {y};"
  | .step f d => Step.expr f d e.1 ++ ";"
  | .used f d => s!"{ty} x{n} = {Step.expr f d e.1};"

/-- 更新の後の並びと、式としての値と、仕様が値を定めるか（値は `Spec/Compound.lean` と `Spec/Step.lean` で求める） -/
def Edit.run (t : IntTy) (xs : List Int) (e : Edit) : List Int × List Int × Bool :=
  let x := ((Pointer.index [xs] (at_ 0) e.2.1).getD 0)
  let (r, v) := match e.2.2 with
    | .comp op y => (Compound.intInt op t t x y, [])
    | .step _ d => (Step.intStoredOf d t x, [])
    | .used f d => (Step.intStoredOf d t x, [(Step.intValueOf f d t x).val])
  (poked xs [(e.2.1, r.val)], v, !r.panic && !r.unspec && t.minVal ≤ r.val && r.val ≤ t.maxVal && r.val != x)

/-- 更新の列の後の並びと、式としての値の列と、全ての更新で仕様が値を定め、要素の値が変わるか -/
def runEdits (t : IntTy) (xs : List Int) (es : List Edit) : List Int × List Int × Bool :=
  es.foldl (fun (acc : List Int × List Int × Bool) e => let r := e.run t acc.1; (r.1, acc.2.1 ++ r.2.1, acc.2.2 && r.2.2)) (xs, [], true)

/-- 更新の列の文（値を使う形があるときは、値を1行に出力する） -/
def editStmts (ty : String) (es : List Edit) : List String :=
  let used := es.zipIdx.filterMap fun (e, n) => match e.2.2 with | .used .. => some (hole s!"x{n}") | _ => none
  es.zipIdx.map (fun (e, n) => e.stmt ty n) ++ if used.isEmpty then [] else ["println(\"" ++ spaced used ++ "\");"]

/-- `T*` を通した複合代入 -/
def updates : List Edit := [
  ("*(p + 5)", 5, .comp .add 5), ("p[2]", 2, .comp .sub 7), ("*(p + 3)", 3, .comp .mul 3), ("p[4]", 4, .comp .bxor 85), ("*(q - 6)", 0, .comp .bor 64), ("q[0]", 6, .comp .shl 2)]

/-- `T*` を通した、前置と後置の `++` と `--` -/
def steps : List Edit := [
  ("p[0]", 0, .step .post .inc), ("p[3]", 3, .step .post .dec), ("p[1]", 1, .step .pre .dec), ("p[5]", 5, .step .pre .inc), ("(*q)", 6, .step .post .dec), ("*p", 0, .step .pre .inc),
  ("p[2]", 2, .used .pre .inc), ("p[4]", 4, .used .post .dec), ("q[-3]", 3, .used .post .inc), ("p[1]", 1, .used .pre .dec), ("(*p)", 0, .used .post .dec), ("*q", 6, .used .pre .inc)]

/-- 更新の後の並びの行 -/
def intLine (xs : List Int) : String := String.join (xs.map fun x => s!" {x}")

/-- ポインタを通した複合代入と、`++`、`--` -/
def updateCase (n : Num) : ExecCase :=
  let k := n.kind
  let mid := runEdits n.ty ((List.range size).map n.value) updates
  let last := runEdits n.ty mid.1 steps
  { name := s!"update_{k.tag}", decls := k.base
    body := [declare k "a", s!"{k.ptr} p = &a[0];", s!"{k.ptr} q = p + 6;"] ++ editStmts k.ty updates ++
      dump k "s1" (fun i => s!"a[{i}]") ++ editStmts k.ty steps ++ dump k "s2" (fun i => s!"a[{i}]")
    expect := exacts [intLine mid.1, spaced (last.2.1.map (toString ·)), intLine last.1] }

/-- ポインタの表（1つの並びの、先頭と4番目の要素を指す） -/
def halves : Memory Ptr := [[at_ 0, at_ 4]]

/-- `T**` を通した更新（左辺、1つ目と2つ目の添字、更新） -/
def refUpdates : List Edit :=
  let one := fun (l : String) (i j : Int) (a : Act) => (l, ((Pointer.index halves (at_ 0) i).map fun p => (Pointer.add p j).at').getD (-1), a)
  [one "pp[1][2]" 1 2 (.comp .add 5), one "*(pp[1] + 1)" 1 1 (.comp .mul 3), one "*(*(pp + 0) + 0)" 0 0 (.comp .add 1), one "pp[0][3]" 0 3 (.step .post .inc), one "pp[0][1]" 0 1 (.step .pre .dec),
    one "*pp[1]" 1 0 (.step .pre .inc), one "pp[0][2]" 0 2 (.used .pre .inc), one "pp[1][0]" 1 0 (.used .post .inc), one "pp[1][2]" 1 2 (.used .pre .dec)]

/-- ポインタへのポインタを通した複合代入と、`++`、`--` -/
def refUpdateCase (n : Num) : ExecCase :=
  let k := n.kind
  let r := runEdits n.ty ((List.range size).map n.value) refUpdates
  { name := s!"refupdate_{k.tag}", decls := k.base
    body := [declare k "a", s!"{k.ptr}[2] t = [&a[0], &a[4]];", s!"{k.ptr}* pp = &t[0];"] ++ editStmts k.ty refUpdates ++ dump k "s1" (fun i => s!"a[{i}]")
    expect := exacts [spaced (r.2.1.map (toString ·)), intLine r.1] }

/-- 更新の値は、どの型でも仕様が値を定め、どの更新も要素の値を変える -/
def updatesDefined (n : Num) : Bool :=
  let start := (List.range size).map n.value
  let mid := runEdits n.ty start updates
  mid.2.2 && (runEdits n.ty mid.1 steps).2.2 && (runEdits n.ty start refUpdates).2.2

/-! ## フィールドとメソッド -/

/-- 構造体を指すポインタの宣言（`Part` の大きさは48バイト） -/
def partDecls : List String := ["struct Tag { int a; int b; int c; }",
  "struct Part { tiny t; Tag tag; int[3] cells; long z; int[] xs; }",
  "impl Part { int sum() { return self.tag.a + self.tag.b + self.tag.c; } void bump(int n) { self.tag.b = self.tag.b + n; } }",
  "Part make_part(int n) { Part v; v.t = n as tiny; v.tag = Tag{a: n * 10, b: n * 10 + 1, c: n * 10 + 2}; v.cells = [n * 100, n * 100 + 1, n * 100 + 2]; v.z = n * 1000; v.xs = [n * 7, n * 7 + 1]; return v; }"]

def partSetup : List String := ["Part[4] a = [make_part(1), make_part(2), make_part(3), make_part(4)];", "Part* p = &a[0];"]

/-- `i` 番目の `Part` の番号 -/
def partNo (i : Int) : Int := (Pointer.index [[1, 2, 3, 4]] (at_ 0) i).getD 0

def fieldCases : List ExecCase := [
  plain "field_read" partDecls (partSetup ++ ["println(\"{(p + 2)->tag.c} {p[1].tag.b} {(*(p + 3)).z} {(p + 1)->t}\");",
      "for (int i = 0; i < 4; i++) { println(\"{(p + i)->cells[i % 3]} {p[i].cells[2]} {(p + i)->xs[1]} {p[i].xs.len()}\"); }"])
    ([s!"{partNo 2 * 10 + 2} {partNo 1 * 10 + 1} {partNo 3 * 1000} {partNo 1}"] ++
      (List.range 4).map fun (i : Nat) => s!"{partNo i * 100 + (i : Int) % 3} {partNo i * 100 + 2} {partNo i * 7 + 1} 2"),
  plain "field_write" partDecls (partSetup ++ ["(p + 2)->tag.c = 5;", "p[1].tag.b = 6;", "(*(p + 3)).z = 7;", "(p + 1)->cells[1] = 8;", "p[2].cells[0] = 9;", "(p + 3)->xs[0] = 4;",
      "int* f = &p[2].tag.a;", "*f = 11;", "int* g = &p[1].tag.c;", "*g = 12;",
      "for (int i = 0; i < 4; i++) { println(\"{a[i].tag.a} {a[i].tag.b} {a[i].tag.c} {a[i].cells[0]} {a[i].cells[1]} {a[i].z} {a[i].xs[0]}\"); }"])
    ((List.range 4).map fun (i : Nat) =>
      let col := fun (f : Int → Int) (ws : List (Int × Int)) => cell (poked ([1, 2, 3, 4].map f) ws) i
      spaced [col (· * 10) [(2, 11)], col (· * 10 + 1) [(1, 6)], col (· * 10 + 2) [(2, 5), (1, 12)], col (· * 100) [(2, 9)], col (· * 100 + 1) [(1, 8)], col (· * 1000) [(3, 7)], col (· * 7) [(3, 4)]]),
  plain "field_update" partDecls (partSetup ++ ["(p + 2)->tag.c += 5;", "p[1].tag.b *= 6;", "(*(p + 3)).z -= 5000000001;", "(p + 1)->cells[1] += 8;", "p[2].cells[0] -= 9;", "p[3].xs[0] += 4;",
      "p[1].tag.a++;", "++p[2].tag.b;", "p[3].z--;", "--p[3].t;", "Part* q = p + 1;", "q->tag.c++;", "p[0].xs[0]++;", "int x = p[1].cells[1]++;", "int y = --p[2].cells[0];", "println(\"{x} {y}\");",
      "for (int i = 0; i < 4; i++) { println(\"{a[i].t} {a[i].tag.a} {a[i].tag.b} {a[i].tag.c} {a[i].cells[0]} {a[i].cells[1]} {a[i].z} {a[i].xs[0]}\"); }"])
    (spaced [toString (partNo 1 * 100 + 1 + 8), toString (partNo 2 * 100 - 9 - 1)] :: (List.range 4).map fun (i : Nat) =>
      let col := fun (f : Int → Int) (ws : List (Int × (Int → Int))) =>
        cell (poked ([1, 2, 3, 4].map f) (ws.map fun (j, g) => (j, g (f (partNo j))))) i
      spaced [col id [(3, (· - 1))], col (· * 10) [(1, (· + 1))], col (· * 10 + 1) [(1, (· * 6)), (2, (· + 1))], col (· * 10 + 2) [(2, (· + 5)), (1, (· + 1))], col (· * 100) [(2, (· - 9 - 1))],
        col (· * 100 + 1) [(1, (· + 8 + 1))], col (· * 1000) [(3, (· - 5000000001 - 1))], col (· * 7) [(3, (· + 4)), (0, (· + 1))]]),
  plain "method" partDecls (partSetup ++ ["(p + 1)->bump(100);", "p[2].bump(200);", "(*(p + 3)).bump(300);",
      "println(\"{(p + 1)->sum()} {p[2].sum()} {(*(p + 3)).sum()} {p->sum()}\");", "println(\"{a[0].tag.b} {a[1].tag.b} {a[2].tag.b} {a[3].tag.b}\");"])
    [spaced ([1, 2, 3, 0].map fun (i : Int) => toString (partNo i * 30 + 3 + i * 100)), spaced ([0, 1, 2, 3].map fun (i : Int) => toString (partNo i * 10 + 1 + i * 100))]]

/-! ## 配列を指すポインタ -/

/-- `T[3]*` の検査（`rows` は、行を要素とする並びである。構造体の行は、ローカル変数に書けるように、別名で書く） -/
def rowPtrCase (k : Kind) : ExecCase :=
  let ty := if k.tag == "tri" then "RowTri" else k.ty ++ "[3]"
  let rows : Memory (List Nat) := [[[0, 1, 2], [3, 4, 5], [6, 7, 8]]]
  let rd := fun (m : Memory (List Nat)) (i : Int) (j : Nat) => seen k ((Pointer.index m (at_ 0) i).bind (·[j]?))
  let line := fun (m : Memory (List Nat)) => collected ((List.range 9).map fun (n : Nat) => rd m (n / 3 : Nat) (n % 3))
  let m1 := ((Pointer.storeAt rows (at_ 0) 1 [3, 4, 20]).bind fun m => Pointer.storeAt m (at_ 0) 0 [6, 7, 8]).getD []
  { name := s!"rowptr_{k.tag}", decls := k.base ++ (if k.tag == "tri" then ["typedef RowTri = Tri[3];"] else []) ++ [s!"string cell_{k.tag}({ty}* pa, int i, int j) \{\n    return show_{k.tag}((*(pa + i))[j]);\n}"]
    body := [s!"{k.ty}[3][3] g = [{", ".intercalate ([[0, 1, 2], [3, 4, 5], [6, 7, 8]].map k.arr)}];", s!"{ty}* pa = &g[0];"] ++
      collect "s1" "i1" "0" "9" s!"cell_{k.tag}(pa, i1 / 3, i1 % 3)" ++
      [s!"{ty} row = *(pa + 2);", s!"pa[1][2] = {k.make 20};", "*pa = row;"] ++ collect "s2" "i2" "0" "9" (k.text "g[i2 / 3][i2 % 3]") ++
      [s!"{ty}* q = &g[2];", "println(\"{q - pa} {(q - 1) == &g[1]}\");", s!"println({k.text "(*q)[1]"});", "q = q - 1;", s!"println({k.text "(*q)[0]"});"]
    expect := exacts [line rows, line m1, "2 true", rd m1 2 1, rd m1 1 0] }

/-- 2次元の配列を指すポインタ -/
def cubeCase : ExecCase :=
  let v := fun (k i j : Int) => k * 100 + i * 10 + j
  plain "cubeptr" ["int cube_at(int[3][2]* p, int k, int i, int j) {\n    return (*(p + k))[i][j];\n}"]
    ["int[3][2][3] cube;", "for (int k = 0; k < 3; k++) { for (int i = 0; i < 2; i++) { for (int j = 0; j < 3; j++) { cube[k][i][j] = k * 100 + i * 10 + j; } } }",
      "int[3][2]* p = &cube[0];", "int[3][2]* q = p + 2;", "println(\"{cube_at(p, 1, 1, 2)} {cube_at(q, 0, 1, 0)} {cube_at(q, -1, 0, 1)} {q - p}\");"]
    [spaced ([v 1 1 2, v 2 1 0, v 1 0 1, 2].map (toString ·))]

/-! ## ジェネリクス -/

/-- 型パラメータに渡す型と、書く位置と値の番号 -/
def genericKinds : List Kind := kinds.filter fun k => ["tiny", "long", "string", "tri", "opt"].contains k.tag
def genericWrites : List (Int × Nat) := [(3, 20), (5, 21)]

/-- 型パラメータの型を指すポインタの検査 -/
def genericCase (k : Kind) : ExecCase :=
  let m := written block genericWrites
  { name := s!"generic_{k.tag}"
    decls := k.base ++ [s!"typedef Ref_{k.tag} = {k.ptr};", "<T> T at(T* p, int n) {\n    return *(p + n);\n}", "<T> T nth(T* p, int n) {\n    return p[n];\n}",
      "<T> void put(T* p, int n, T v) {\n    *(p + n) = v;\n}", "<T> void set(T* p, int n, T v) {\n    p[n] = v;\n}", "<T> long gap(T* p, T* q) {\n    return q - p;\n}",
      "<T> T* step(T* p, int n) {\n    return p + n;\n}", "<T> T at2(T** pp, int i, int j) {\n    return pp[i][j];\n}"]
    body := [declare k "a", s!"{k.ptr} p = &a[0];"] ++ collect "s1" "i1" "0" "7" (k.text "at(p, i1)") ++ collect "s2" "i2" "0" "7" (k.text "nth(p, i2)") ++
      [s!"put(p, 3, {k.make 20});", s!"set(p, 5, {k.make 21});"] ++ dump k "s3" (fun i => s!"a[{i}]") ++
      [s!"{k.ptr} q = step(p, 6);", "println(\"{gap(p, q)} {gap(q, p)}\");", s!"println({k.text "*step(q, -3)"});",
        s!"Ref_{k.tag}[2] t = [&a[1], &a[4]];", s!"Ref_{k.tag}* pp = &t[0];", s!"println({k.text s!"at2<{k.ty}>(pp, 1, 1)"});", s!"println({k.text s!"at2<{k.ty}>(pp, 0, 0)"});"]
    expect := exacts [dumped k block, dumped k block, dumped k m, "6 -6", seen k (Pointer.load m (at_ 3)), seen k (Pointer.load m (at_ 5)), seen k (Pointer.load m (at_ 1))] }

/-! ## 位置の整数の型 -/

/-- `p + n` の `n` の型（負の値と、最上位のビットが立つ値で、拡張のしかたを確かめる） -/
def offsetTypes : List (String × List Int) := [("tiny", [-100, 100]), ("utiny", [200, 255]), ("short", [-300, 300]), ("ushort", [40000, 65535]), ("int", [-300, 40000]),
  ("uint", [40000]), ("long", [-300, 40000]), ("ulong", [40000]), ("isize", [-300]), ("usize", [40000])]

/-- 位置 `400` を指すポインタを、いろいろな型の整数だけ動かす（要素の値は、位置を `251` で割った余り） -/
def offsetCase (t : String) (ns : List Int) : ExecCase :=
  plain s!"offset_{t}" [s!"string off_{t}(utiny* p, {t} n) \{\n    utiny x = *(p + n);\n    utiny y = p[n];\n    utiny z = *(n + p);\n    long d = (p + n) - p;\n    return \"\{x} \{y} \{z} \{d}\";\n}",
      s!"string sub_{t}(utiny* p, {t} n) \{\n    utiny* q = p + n;\n    utiny x = *(q - n);\n    return \"\{x} \{(q - n) == p}\";\n}"]
    (["utiny[66000] field;", "for (int i = 0; i < 66000; i++) { field[i] = (i % 251) as utiny; }", "utiny* p = &field[400];"] ++ ns.flatMap fun n => [s!"println(off_{t}(p, {n}));", s!"println(sub_{t}(p, {n}));"])
    (ns.flatMap fun n =>
      let v := fun (i : Int) => toString (((at_ i).at') % 251)
      let q := Pointer.add (at_ 400) n
      [spaced [v q.at', v q.at', v q.at', toString ((Pointer.diff q (at_ 400)).getD 0)], s!"{v (Pointer.sub q n).at'} true"])

/-! ## 文書の例と、使い方 -/

/-- `docs/tutorials/ja/basics/pointers.md` と `arrays.md` の例（`p++` を使う行は、別の検査に分ける） -/
def docCases : List ExecCase :=
  let a := [10, 20, 30, 40]
  [plain "doc_arith" [] ["int[5] arr = [1, 2, 3, 4, 5];", "int* p = arr;", "println(\"{*p}\");", "println(\"{*(p+1)}\");", "println(\"{*(p+2)}\");"] ([0, 1, 2].map (cell [1, 2, 3, 4, 5])),
    plain "doc_long" ["long at(long* p, int i) {\n    return p[i];\n}"]
      ["long[4] a = [10, 20, 30, 40];", "long* p = &a[0];", "int step = 2;", "println(\"{*(p + step)}\");", "println(\"{p[step]}\");", "println(\"{*(1 + p)}\");", "long* last = &a[3];", "println(\"{last - p}\");", "println(\"{at(p, 3)}\");"]
      [cell a 2, cell a 2, cell a 1, "3", cell a 3],
    plain "doc_table" [] ["int a = 10;", "int b = 20;", "int*[2] table = [&a, &b];", "int** pp = &table[0];", "int* second = pp[1];", "println(\"{*second}\");"]
      [((Pointer.index2 [[⟨0, 0⟩, ⟨1, 0⟩]] ([[10], [20]] : Memory Int) (at_ 0) 1 0).map (toString ·)).getD "@"],
    plain "doc_process" ["void process(int* data, int size) {\n    for (int i = 0; i < size; i++) {\n        data[i] *= 2;\n    }\n}"]
      ["int[5] arr = [1, 2, 3, 4, 5];", "process(arr, 5);", "for (int i = 0; i < 5; i++) { println(\"{arr[i]}\"); }"] ([2, 4, 6, 8, 10].map (toString ·)),
    plain "doc_equal" [] ["int[5] arr = [10, 20, 30, 40, 50];", "int* p = arr;", "println(\"{arr[2]} {p[2]} {*(p + 2)}\");"] [spaced (List.replicate 3 (cell [10, 20, 30, 40, 50] 2))],
    plain "doc_voids" [] ["int n = 42;", "string s = \"hi\";", "void*[2] arr = [&n, &s];", "void** pv = &arr[0];", "println(\"{*(pv[0] as int*)}\");", "println(*(*(pv + 1) as string*));"] ["42", "hi"]]

/-- ポインタだけを使う処理（入れ替え、整列、逆順、写し、終わりの印までの長さ、離れた位置） -/
def useCases : List ExecCase := [
  plain "use_sort" ["void swap_at(long* x, long* y) {\n    long t = *x;\n    *x = *y;\n    *y = t;\n}",
      "void sort_range(long* first, long* end) {\n    for (long* i = first; i != end; i = i + 1) {\n        for (long* j = i; j != first && *(j - 1) > *j; j = j - 1) { swap_at(j - 1, j); }\n    }\n}"]
    [s!"long[8] a = {ints [5, -3, 9000000000, 0, 7, -9000000000, 5, 1]};", "sort_range(&a[0], &a[0] + 8);", "for (int i = 0; i < 8; i++) { println(\"{a[i]}\"); }"]
    (([5, -3, 9000000000, 0, 7, -9000000000, 5, 1] : List Int).mergeSort (· ≤ ·) |>.map (toString ·)),
  plain "use_copy" (vast.base ++ ["void copy_back(Vast* from_, Vast* to_, int n) {\n    for (int i = 0; i < n; i++) { *(to_ + (n - 1 - i)) = *(from_ + i); }\n}"])
    [declare vast "a", declare vast "b" (List.replicate size 30), "copy_back(&a[0], &b[0] + 1, 5);", "for (int i = 0; i < 7; i++) { println(show_vast(b[i])); }"]
    (([30, 4, 3, 2, 1, 0, 30] : List Nat).map vast.shown),
  plain "use_length" ["int length(short* p) {\n    short* it = p;\n    while (*it != 0) { it = it + 1; }\n    return (it - p) as int;\n}"]
    ["short[6] a = [7, 256, -1, 0, 5, 0];", "println(\"{length(&a[0])} {length(&a[3])} {length(&a[4])}\");"] ["3 0 1"],
  plain "use_far" [] ["int[1000] a;", "for (int i = 0; i < 1000; i++) { a[i] = i * i; }", "int* p = &a[0];", "int* end = p + 1000;", "long sum = 0;", "for (int* it = p; it != end; it = it + 1) { sum = sum + *it; }",
      "println(\"{*(p + 300)} {p[999]} {*(end - 1000)} {end - p} {sum}\");"]
    [spaced ([300 * 300, 999 * 999, 0, 1000, ((List.range 1000).map fun i => i * i).foldl (· + ·) 0].map (toString ·))],
  plain "use_forms" [] ["int[7] a = [0, 10, 20, 30, 40, 50, 60];", "const int* c = &a[0];", "auto p = &a[1];", "int x = *&p[2];", "int y = *(&*p + 1);",
      "println(\"{(p + 3)[-1]} {*(p + 4 - 2)} {*(1 + p + 1)} {*(c + 6)} {c[5]} {x} {y}\");"]
    [spaced ([1 + 3 - 1, 1 + 4 - 2, 1 + 1 + 1, 6, 5, 1 + 2, 1 + 1].map (cell [0, 10, 20, 30, 40, 50, 60]))],
  plain "use_mixed" [] ["double[4] d = [0.5, 1.5, 2.5, 3.5];", "double* p = &d[0];", "*(p + 1) += 2.25;", "p[2] *= 2.0;", "println(\"{d[0]} {d[1]} {d[2]} {d[3]}\");",
      "string[3] s = [\"a\", \"b\", \"c\"];", "string* q = &s[0];", "*(q + 1) += \"x\";", "q[2] += \"y\";", "println(\"{s[0]} {s[1]} {s[2]} {(q + 1)->len()}\");"] ["0.5 3.75 5 3.5", "a bx cy 2"]]

/-- 仮引数の `T*` の添字、配列とポインタを指す仮引数を経由した書き込み、`T**` の加減算を、4バイトではない要素の型と2次元の配列で確かめる（どれも、以前の `cm` が、4バイトの刻みか別の位置にした形である） -/
def pastCases : List ExecCase :=
  let twelve : List Int := [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
  [
  plain "past_param" ["long long_at(long* p, int i) { return p[i]; }", "tiny byte_at(tiny* p, int i) { return p[i]; }", "short short_at(short* p, int i) { return p[i]; }", "double double_at(double* p, int i) { return p[i]; }",
      "void set_long(long[4]* out, long v) { (*out)[1] = v; }", "void set_cell(int[3][2]* out, int v) { (*out)[1][2] = v; }", "void set_far(long** out, long v) { (*out)[1] = v; }", "void set_byte(tiny** out, tiny v) { (*out)[2] = v; }"]
    ["long[4] l = [10, 20, 30, 40];", "tiny[4] b = [1, 2, 3, 4];", "short[4] s = [1, 2, 3, 4];", "double[4] d = [1.5, 2.5, 3.5, 4.5];",
      "println(\"{long_at(&l[0], 2)} {byte_at(&b[0], 2)} {short_at(&s[0], 2)} {double_at(&d[0], 2)}\");", "long[4] a = [10, 20, 30, 40];", "set_long(&a, -5000000001);", "println(\"{a[0]} {a[1]} {a[2]} {a[3]}\");",
      "int[3][2] g = [[1, 2, 3], [4, 5, 6]];", "set_cell(&g, -2000000001);", "println(\"{g[0][0]} {g[0][1]} {g[0][2]} {g[1][0]} {g[1][1]} {g[1][2]}\");",
      "long[4] e = [10, 20, 30, 40];", "long* p = &e[0];", "set_far(&p, -5000000002);", "println(\"{e[0]} {e[1]} {e[2]} {e[3]}\");",
      s!"tiny[12] c = {ints twelve};", "tiny* q = &c[0];", "set_byte(&q, -100);", "string s1 = \"\";", "for (int i = 0; i < 12; i++) { s1 = s1 + \" {c[i]}\"; }", "println(s1);"]
    [s!"{cell [10, 20, 30, 40] 2} {cell [1, 2, 3, 4] 2} {cell [1, 2, 3, 4] 2} 3.5", spaced ((poked [10, 20, 30, 40] [(1, -5000000001)]).map (toString ·)),
      spaced ((poked [1, 2, 3, 4, 5, 6] [(1 * 3 + 2, -2000000001)]).map (toString ·)), spaced ((poked [10, 20, 30, 40] [(1, -5000000002)]).map (toString ·)), intLine (poked twelve [(2, -100)])],
  plain "past_table" [] ["int x = 10;", "int y = 20;", "int z = 30;", "int*[3] table = [&x, &y, &z];", "int** pp = &table[0];", "println(\"{**(pp + 2)} {*pp[1]} {(pp + 1) == &table[1]} {(pp + 2) == &table[1]}\");",
      "void*[2] vs = [&x, &y];", "void** vp = &vs[0];", "void* vy = &y;", "bool same = vp[1] == vy;", "println(\"{same}\");"] ["30 20 true false", "true"]]

/-- 式の形ごとの検査のまとまり -/
def shapeBatches : List Batch := [
  { name := "update", cases := nums.map updateCase ++ nums.map refUpdateCase },
  { name := "field", cases := fieldCases ++ useCases },
  { name := "row", cases := [rowPtrCase (nums[0]!).kind, rowPtrCase int, rowPtrCase long, rowPtrCase text, rowPtrCase tri, cubeCase] ++ genericKinds.map genericCase },
  { name := "doc", cases := docCases ++ pastCases ++ offsetTypes.map fun (t, ns) => offsetCase t ns }]

#guard nums.all updatesDefined
#guard genericKinds.length == 5 && genericKinds.all fun k => changing k block genericWrites
#guard poked [1, 2, 3] [(0, 9), (2, 8)] == [9, 2, 8] && cell [1, 2] 2 == "@"
-- 位置は、並びの範囲に入る
#guard offsetTypes.all fun (_, ns) => ns.all fun n => 0 ≤ 400 + n && 400 + n < 66000

end CmVerify.Items.Cm.Mem07
