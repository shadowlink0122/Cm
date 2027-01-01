import CmVerify.Item

/-!
# CM-OP-07: 変数を変えた後に、もう一度書く同じ式

同じ字面の式でも、オペランドの値が変わった後は、計算し直した値になる。

- `same_again_<変え方>`: 変数を変えてから、式を書く
- `same_around_<変え方>`: 式を書き、変数を変えてから、同じ式をもう一度書く
-/

namespace CmVerify.Items.Cm.Op07Same

/-- 変え方（文、変えた後の値）。初めの値は `x` が `5`、`y` が `3` である -/
def changes : List (String × List String × Int) := [
  ("plus", ["x = x + 1;"], 6), ("plus_left", ["x = 1 + x;"], 6), ("compound", ["x += 1;"], 6), ("post_step", ["x++;"], 6), ("pre_step", ["++x;"], 6),
  ("twice", ["x = x + 1;", "x = x + 1;"], 7), ("minus", ["x = x - 1;"], 4), ("times", ["x *= 2;"], 10), ("negated", ["x = -x;"], -5), ("flipped", ["x = ~x;"], -6),
  ("copied", ["x = y;"], 3), ("literal", ["x = 9;"], 9), ("by_call", ["x = again_get(8);"], 8), ("by_branch", ["if (y == 3) { x = x + 4; }"], 9),
  ("by_loop", ["for (int i = 0; i < 3; i++) { x = x + 1; }"], 8), ("by_pointer_call", ["again_add(&x);"], 15), ("by_shift", ["x = x << 1;"], 10), ("by_ternary", ["x = y > 1 ? 20 : 30;"], 20) ]

def getDecl' : String := "int again_get(int n) { return n; }"
def addDecl : String := "void again_add(int* p) { *p = *p + 10; }"

def againCases : List ExecCase := changes.flatMap fun (tag, change, v) =>
  let start := ["int x = again_get(5);", "int y = again_get(3);"]
  [ { name := s!"same_again_{tag}", decls := [getDecl', addDecl]
      body := start ++ change ++ ["int z = x + 1;", "println(\"{x} {z} {y}\");"], expect := [Line.exact s!"{v} {v + 1} 3" "変数と式の値"] },
    { name := s!"same_around_{tag}", decls := [getDecl', addDecl]
      body := start ++ ["int a = x + 1;"] ++ change ++ ["int z = x + 1;", "println(\"{a} {x} {z} {y}\");"], expect := [Line.exact s!"6 {v} {v + 1} 3" "変数と式の値"] } ]

/-- 変数のほかの場所と、ほかの演算で、変えた後に同じ式を書く -/
def spotCases : List ExecCase :=
  let row (tag : String) (decls body : List String) (want : String) : ExecCase :=
    { name := s!"same_spot_{tag}", decls := getDecl' :: decls, body, expect := [Line.exact want "変数と式の値"] }
  [ row "field" ["struct Box_same_spot_fieldx { int v; }"] ["Box_same_spot_fieldx b = Box_same_spot_fieldx{v: again_get(5)};", "int p = b.v + 1;", "b.v = b.v + 1;", "int q = b.v + 1;", "println(\"{p} {q}\");"] "6 7",
    row "whole_struct" ["struct Box_same_spot_whole_structx { int v; }"] ["Box_same_spot_whole_structx b = Box_same_spot_whole_structx{v: again_get(5)};", "int p = b.v + 1;", "b = Box_same_spot_whole_structx{v: 8};", "int q = b.v + 1;", "println(\"{p} {q}\");"] "6 9",
    row "element" [] ["int[2] a = [again_get(5), 1];", "int p = a[0] + 1;", "a[0] = a[0] + 1;", "int q = a[0] + 1;", "println(\"{p} {q}\");"] "6 7",
    row "slice_element" [] ["int[] a = [again_get(5), 1];", "int p = a[0] + 1;", "a[0] = a[0] + 1;", "int q = a[0] + 1;", "println(\"{p} {q}\");"] "6 7",
    row "index" [] ["int[3] a = [again_get(5), 9, 20];", "int i = again_get(0);", "int p = a[i] + 1;", "i = i + 1;", "int q = a[i] + 1;", "println(\"{p} {q}\");"] "6 10",
    row "pointer" [] ["int x = again_get(5);", "int* r = &x;", "int p = *r + 1;", "*r = *r + 1;", "int q = *r + 1;", "println(\"{p} {q}\");"] "6 7",
    row "pointer_moved" [] ["int[2] a = [again_get(5), 9];", "int* r = &a[0];", "int p = *r + 1;", "r = r + 1;", "int q = *r + 1;", "println(\"{p} {q}\");"] "6 10",
    row "global" ["int seen_same_spot_global = 0;", "void bump_same_spot_global() { seen_same_spot_global = seen_same_spot_global + 1; }"]
      ["seen_same_spot_global = again_get(5);", "int p = seen_same_spot_global + 1;", "bump_same_spot_global();", "int q = seen_same_spot_global + 1;", "println(\"{p} {q}\");"] "6 7",
    row "static" [] ["static int g = 0;", "g = again_get(5);", "int p = g + 1;", "g = g + 1;", "int q = g + 1;", "println(\"{p} {q}\");"] "6 7",
    row "unsigned_division" [] ["int i = again_get(-294967296);", "uint u = i as uint;", "uint p = u / 2;", "int q = i / 2;", "println(\"{p} {q}\");"] "2000000000 -147483648",
    row "casts" [] ["int i = again_get(300);", "tiny p = i as tiny;", "utiny q = i as utiny;", "short r = i as short;", "bool s = i as bool;", "println(\"{p} {q} {r} {s as int}\");"] "44 44 300 1",
    row "negations" [] ["int i = again_get(5);", "int p = -i;", "int q = ~i;", "int r = -p;", "int s = ~q;", "println(\"{p} {q} {r} {s}\");"] "-5 -6 5 5",
    row "swapped_operands" [] ["int i = again_get(5);", "int j = again_get(3);", "int p = i - j;", "int q = j - i;", "println(\"{p} {q}\");"] "2 -2",
    row "comparison" [] ["int i = again_get(5);", "bool p = i > 5;", "i = i + 1;", "bool q = i > 5;", "println(\"{p as int} {q as int}\");"] "0 1",
    row "text" [] ["string s = \"a\";", "string t = s + \"b\";", "s = s + \"b\";", "string u = s + \"b\";", "println(\"{t} {s} {u}\");"] "ab ab abb" ]

end CmVerify.Items.Cm.Op07Same
