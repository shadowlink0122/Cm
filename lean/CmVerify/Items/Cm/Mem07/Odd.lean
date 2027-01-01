import CmVerify.Items.Cm.Mem07.Shapes

/-!
# CM-MEM-07 の、今の `cm` で誤る形の検査

期待する行は、他の検査と同じく `Spec/Pointer.lean` の定義で求める。
コンパイルできない形が他の検査を巻き込まないように、1件ずつ別のプログラムにする。
-/

namespace CmVerify.Items.Cm.Mem07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Pointer (Ptr Memory)

private def five : List Int := [1, 2, 3, 4, 5]
private def setup5 : List String := [s!"int[5] arr = {ints five};", "int* p = arr;"]
private def at5 (p : Ptr) : String := cell five p.at'

/-- ポインタの変数を動かす文と、その後に指す位置 -/
def moves : List (String × String × Ptr) := [
  ("inc_post", "q++;", Pointer.next (at_ 2)), ("inc_pre", "++q;", Pointer.next (at_ 2)), ("dec_post", "q--;", Pointer.prev (at_ 2)), ("dec_pre", "--q;", Pointer.prev (at_ 2)),
  ("add_assign", "q += 2;", Pointer.add (at_ 2) 2), ("sub_assign", "q -= 2;", Pointer.sub (at_ 2) 2)]

/-- ポインタの `++`、`--`、`+=`、`-=` と、配列の名前の加算 -/
def moveCases : List ExecCase :=
  moves.map (fun (n, s, p) => plain n [] (setup5 ++ ["int* q = p + 2;", s, "println(\"{*q} {q - p}\");"]) [s!"{at5 p} {((Pointer.diff p (at_ 0)).getD 0)}"]) ++ [
  plain "array_add" [] (setup5 ++ ["println(\"{*(arr + 2)}\");"]) [at5 (at_ 2)],
  plain "doc_loop" [] ["int[5] arr = [1, 2, 3, 4, 5];", "int* end = arr + 5;", "for (int* iter = arr; iter != end; iter++) {", "    println(\"{*iter}\");", "}"]
    (((Pointer.walk (at_ 5) 1 9 (at_ 0)).getD []).map at5)]

/-- 行を指すポインタの添字の読み出し -/
def rowCases : List ExecCase :=
  let g : Memory (List Int) := [[[1, 2, 3], [4, 5, 6], [7, 8, 9]]]
  let rd := fun (i : Int) (j : Nat) => (((Pointer.index g (at_ 0) i).bind (·[j]?)).map (toString ·)).getD "@"
  [plain "row_value" [] ["int[3][3] g = [[1, 2, 3], [4, 5, 6], [7, 8, 9]];", "int[3]* pa = &g[0];", "int[3] row = pa[1];", "println(\"{row[0]} {row[1]} {row[2]}\");"] [spaced [rd 1 0, rd 1 1, rd 1 2]],
    plain "row_index" ["int cell_at(int[3]* p, int i, int j) {\n    return p[i][j];\n}"] ["int[3][3] g = [[1, 2, 3], [4, 5, 6], [7, 8, 9]];", "println(\"{cell_at(&g[0], 1, 2)} {cell_at(&g[0], 2, 0)}\");"] [spaced [rd 1 2, rd 2 0]]]

/-- 2段の添字のアドレス -/
def addressCases : List ExecCase := [
  plain "address_ref" [] ["long[3] a = [1, 2, 3];", "long*[1] t = [&a[0]];", "long** pp = &t[0];", "long* q = &pp[0][1];", "println(\"{*q}\");"]
    [((Pointer.index2 [[⟨0, 0⟩]] ([[1, 2, 3]] : Memory Int) (at_ 0) 0 1).map (toString ·)).getD "@"],
  plain "address_row" [] ["int[3][2] g = [[1, 2, 3], [4, 5, 6]];", "int[3]* pa = &g[0];", "int* q = &pa[1][2];", "println(\"{*q}\");"] [cell [1, 2, 3, 4, 5, 6] (1 * 3 + 2)]]

/-- ポインタの添字で書いた直後に、配列と変数の名前で読む -/
def staleCases : List ExecCase := [
  plain "stale_assign" [] ["int[4] a = [1, 2, 3, 4];", "int* p = &a[0];", "p[2] = 9;", "int r = a[2];", "println(\"{r}\");"] [cell (poked [1, 2, 3, 4] [(2, 9)]) 2],
  plain "stale_step" [] ["int[4] a = [1, 2, 3, 4];", "int* p = &a[0];", "p[2]++;", "int r = a[2];", "println(\"{r}\");"] [cell (poked [1, 2, 3, 4] [(2, 3 + 1)]) 2]]

/-- 括弧で包んだデリファレンスの `++`、式で指した構造体のフィールドのアドレス、インターフェースの値を指すポインタ -/
def otherCases : List ExecCase := [
  plain "deref_step" [] (setup5 ++ ["(*(p + 1))++;", "for (int i = 0; i < 5; i++) { println(\"{arr[i]}\"); }"]) ((poked five [(1, 2 + 1)]).map (toString ·)),
  plain "deref_pre" [] (setup5 ++ ["++*(p + 1);", "for (int i = 0; i < 5; i++) { println(\"{arr[i]}\"); }"]) ((poked five [(1, 2 + 1)]).map (toString ·)),
  plain "deref_used" [] (setup5 ++ ["int old = (*(p + 3))++;", "println(\"{old}\");", "for (int i = 0; i < 5; i++) { println(\"{arr[i]}\"); }"]) (at5 (at_ 3) :: (poked five [(3, 4 + 1)]).map (toString ·)),
  plain "address_field" ["struct Tag { int a; long b; }"]
    ["Tag[3] t = [Tag{a: 1, b: 10}, Tag{a: 2, b: 20}, Tag{a: 3, b: 30}];", "Tag* p = &t[0];", "long* f = &(p + 1)->b;", "*f = 99;", "for (int i = 0; i < 3; i++) { println(\"{t[i].b}\"); }"]
    ((poked [10, 20, 30] [(1, 99)]).map (toString ·)),
  plain "interface_ptr" ["interface Speaker { int speak(); }", "struct Dog { int n; }", "struct Cat { long n; }", "impl Dog for Speaker { int speak() { return self.n; } }", "impl Cat for Speaker { int speak() { return self.n as int + 100; } }"]
    ["Dog d = Dog{n: 1};", "Cat c = Cat{n: 2};", "Speaker[2] xs = [d, c];", "Speaker* p = &xs[0];", "for (int i = 0; i < 2; i++) { println(\"{(p + i)->speak()}\"); }"] ["1", "102"]]

/-- スライスを指すポインタの添字の読み出し（値として取り出す検査は、誤って読まれる整数がポインタと同じ8バイトになる `long` を使い、止まり方が実行のたびに変わらないようにする） -/
def sliceCases : List ExecCase :=
  let xs : Memory (List Int) := [[[10, 11, 12], [20, 21, 22]]]
  let rd := fun (i : Int) (j : Nat) => (((Pointer.index xs (at_ 0) i).bind (·[j]?)).map (toString ·)).getD "@"
  let two := fun (t : String) => [s!"{t}[] a = [10, 11, 12];", s!"{t}[] b = [20, 21, 22];", s!"{t}[][2] t = [a, b];", s!"{t}[]* p = &t[0];"]
  [plain "slice_value" [] (two "long" ++ ["long[] q = p[1];", "println(\"{q.len()} {q[0]}\");"]) [s!"3 {rd 1 0}"],
    plain "slice_index" ["int cell_of(int[]* p, int i, int j) {\n    return p[i][j];\n}"] (two "int" ++ ["println(\"{cell_of(p, 1, 0)}\");"]) [rd 1 0]]

/-- `string` を指すポインタの、2段の添字の読み出し（2つ目の添字は、文字の位置である。添字の和も並びの範囲に入れて、誤って読む位置を決める） -/
def textCases : List ExecCase :=
  let words : Memory String := [["abc", "de", "fghi", "xyz"]]
  let rd := fun (i : Int) (j : Nat) => (((Pointer.index words (at_ 0) i).bind (·.toList[j]?)).map fun c => toString c.toNat).getD "@"
  let four := ["string[4] s = [\"abc\", \"de\", \"fghi\", \"xyz\"];", "string* p = &s[0];"]
  [plain "string_near" [] (four ++ ["char c = p[0][1];", "int n = c as int;", "println(\"{n}\");"]) [rd 0 1],
    plain "string_far" [] (four ++ ["char c = p[2][1];", "int n = c as int;", "println(\"{n}\");"]) [rd 2 1]]

/-- 1件ずつのまとまり -/
def oddBatches : List Batch :=
  (moveCases ++ rowCases ++ addressCases ++ staleCases ++ otherCases ++ sliceCases ++ textCases).map fun c => { name := s!"odd-{c.name}", cases := [c] }

#guard (moveCases.map fun c => c.expect.map (·.text)) == [["4 3"], ["4 3"], ["2 1"], ["2 1"], ["5 4"], ["1 0"], ["3"], ["1", "2", "3", "4", "5"]]
#guard (textCases.map fun c => c.expect.map (·.text)) == [["98"], ["103"]]

end CmVerify.Items.Cm.Mem07
