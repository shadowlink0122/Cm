import CmVerify.Item

/-!
# CM-MEM-02 の、大きさを決められない配列と、大きさの合わない配列の引数

- `reject_size_`: 大きさに未定義の名前を書いた宣言（フィールド、仮引数、戻り値の型）と、大きさを名前や式で書いた仮引数へ、長さの違う配列を渡す呼び出し
  - `docs/tutorials/ja/basics/arrays.md` の「配列サイズにはコンパイル時定数の整数式も書けます」により、大きさは、コンパイル時に決まる値である
  - `docs/tutorials/ja/advanced/const.md` の「配列サイズにconstを使用」により、`const` の名前や式で書いた大きさは、その値を書いた大きさと同じである
  - 長さの違う配列は、固定長配列の仮引数へ渡せないとした（長さは型の一部で、同じ `arrays.md` は、要素数の合わない取り出しを型エラーと定めている）
- `accept_size_`: 同じ形で、大きさの決まる名前を書き、長さの合う配列を渡すプログラム
- `paired_`: 固定長配列を値で受け渡す、同じ形の関数を2つ並べたプログラム（要素は、64ビットの整数と、ポインタで表される型）
  - `docs/tutorials/ja/basics/arrays.md` は、仮引数が固定長配列なら、配列全体が値渡しになると定めている

大きさを数値で書いた仮引数の検査（`reject_size_param_number`）は、大きさの合わない呼び出しがコンパイルエラーになることの対照である。
-/

namespace CmVerify.Items.Cm.Mem02

/-- 大きさの誤りの検査（宣言と、本体） -/
def sizeReject (name : String) (decls body : List String) : ExecCase :=
  { name := s!"reject_size_{name}", decls, body, expect := [], ending := .reject ["error: ", " --> "] }

def twoCells : String := "int[2] two = [10, 20];"

def unresolvedCases : List ExecCase := [
  -- 大きさに書いた名前が、宣言されていない
  sizeReject "field_name" ["struct Row { int[MISSING] xs; int tail; }"] ["Row r;", "r.tail = 7;", "println(\"{r.tail}\");"],
  sizeReject "field_expression" ["struct Row { int[MISSING + 1] xs; int tail; }"] ["Row r;", "r.tail = 7;", "println(\"{r.tail}\");"],
  sizeReject "param_name" ["int first(int[MISSING] a) { return a[0]; }"] [twoCells, "println(\"{first(two)}\");"],
  sizeReject "return_name" ["int[MISSING] make() { int[2] r = [1, 2]; return r; }"] ["int[2] got = make();", "println(\"{got[0]}\");"],
  -- 仮引数の大きさと、渡す配列の長さが違う
  sizeReject "param_number" ["int first(int[4] a) { return a[0]; }"] [twoCells, "println(\"{first(two)}\");"],
  sizeReject "param_shorter" ["const int CELLS = 4;", "int first(int[CELLS] a) { return a[0]; }"] [twoCells, "println(\"{first(two)}\");"],
  sizeReject "param_longer" ["const int CELLS = 2;", "int first(int[CELLS] a) { return a[0]; }"] ["int[4] four = [10, 20, 30, 40];", "println(\"{first(four)}\");"],
  sizeReject "param_expression" ["const int CELLS = 2;", "int first(int[CELLS + 1] a) { return a[0]; }"] [twoCells, "println(\"{first(two)}\");"] ]

/-- 同じ形で、大きさの決まるプログラム -/
def resolvedCases : List ExecCase := [
  { name := "accept_size_forms"
    decls := ["const int KNOWN = 2;", "struct KnownRow { int[KNOWN] xs; int[KNOWN + 1] ys; int tail; }", "int known_first(int[KNOWN] a) { return a[0] + a.len(); }",
      "int known_next(int[KNOWN + 1] a) { return a[2] + a.len(); }"]
    body := ["KnownRow r;", "r.tail = 7;", twoCells, "int[3] three = [30, 40, 50];",
      "println(\"{r.xs.len()} {r.ys.len()} {r.tail} {known_first(two)} {known_next(three)}\");"]
    expect := [.exact "2 3 7 12 53"] } ]

/-- 同じ形の関数を2つ並べる検査 -/
def pairedCases : List ExecCase :=
  let three := ["int x = 1;", "int y = 2;", "int z = 3;", "int*[3] ps = [&x, &y, &z];", "long[3] ls = [10, 20, 30];"]
  [ { name := "paired_index_pointer", decls := ["long pick_long(long[3] a, int i) { return a[i]; }", "int* pick_ptr(int*[3] a, int i) { return a[i]; }"]
      body := three ++ ["println(\"{pick_long(ls, 1)} {*pick_ptr(ps, 2)}\");"], expect := [.exact "20 3"] },
    { name := "paired_index_text", decls := ["long pick_long(long[3] a, int i) { return a[i]; }", "string pick_text(string[3] a, int i) { return a[i]; }"]
      body := ["long[3] ls = [10, 20, 30];", "string[3] ts = [\"a\", \"b\", \"c\"];", "println(\"{pick_long(ls, 1)} {pick_text(ts, 2)}\");"], expect := [.exact "20 c"] },
    { name := "paired_generic", decls := ["<T> T pick_any(T[3] a, int i) { return a[i]; }"]
      body := three ++ ["long l = pick_any(ls, 1);", "int* p = pick_any(ps, 2);", "println(\"{l} {*p}\");"], expect := [.exact "20 3"] },
    { name := "paired_equal", decls := ["bool same_ids(ulong[3] a, ulong[3] b) { return a == b; }", "bool same_names(string[3] a, string[3] b) { return a == b; }"]
      body := ["ulong[3] ids = [1, 9000000000, 3];", "ulong[3] other = [1, 9000000000, 4];", "string[3] names = [\"a\", \"b\", \"c\"];", "string[3] more = [\"a\", \"b\", \"d\"];",
        "println(\"{same_ids(ids, ids)} {same_ids(ids, other)} {same_names(names, names)} {same_names(names, more)}\");"]
      expect := [.exact "true false true false"] },
    { name := "paired_return", decls := ["long[2] twice_long(long v) { long[2] r = [v, v]; return r; }", "int*[2] twice_ptr(int* v) { int*[2] r = [v, v]; return r; }"]
      body := ["long[2] ls = twice_long(7);", "int x = 5;", "int*[2] ps = twice_ptr(&x);", "println(\"{ls[0] + ls[1]} {*ps[0] + *ps[1]}\");"], expect := [.exact "14 10"] } ]

#guard unresolvedCases.length == 8 && resolvedCases.length == 1 && pairedCases.length == 5

end CmVerify.Items.Cm.Mem02
