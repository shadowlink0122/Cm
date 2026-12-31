import CmVerify.Items.Cm.Op17.Uses

/-!
# CM-OP-17 の、コンパイラが拒否する形

- `reject_<理由>`: 文書がエラーと定めている形が、コンパイルエラーになる
- `accept_<理由>`: エラーになる部分だけを正しく書いたプログラムが、コンパイルできて、正しい値になる（別の誤りで拒否されたのを、成功と取り違えないための対）

エラーにする根拠は、次の文書にある。

- 範囲と幅は整数リテラルで、幅は64ビットまで、対象は整数、基点は整数の式である（`docs/tutorials/ja/compiler/sv/data.md` の「ビットスライス」と `docs/releases/v0.16.0.md`）
- `bit[N]` の型は、SVのほかのバックエンドでは、未定義の型として拒否される（`docs/tutorials/ja/compiler/sv/types.md`）
- `const` の変数は変更できない（`docs/tutorials/ja/basics/variables.md` の「const修飾子」）

文面を定めた文書は無いので、診断は `error: ` だけを照合する。
-/

namespace CmVerify.Items.Cm.Op17

open CmVerify.Gen

/-- 拒否される形と、受理される形の組（`x` は `0xABCD` の `uint`、`y` は `0` の `uint` で、最後に2つを表示する） -/
structure Pair where
  name : String
  badDecls : List String := []
  goodDecls : List String := []
  bad : List String
  good : List String
  expect : String
  deriving Inhabited

/-- 文だけが違う組 -/
def pair (name : String) (setup : List String) (bad good expect : String) : Pair :=
  { name, bad := setup ++ [bad], good := setup ++ [good], expect }

/-- 宣言だけが違う組 -/
def declPair (name bad good : String) (body : List String) (expect : String) : Pair :=
  { name, badDecls := [bad], goodDecls := [good], bad := body, good := body, expect }

def pairs : List Pair := [
  -- 範囲の両端
  pair "range_variable" ["int hi = 7;"] "y = x[hi:4];" "y = x[7:4];" "43981 12",
  pair "range_low_variable" ["int lo = 4;"] "y = x[7:lo];" "y = x[7:4];" "43981 12",
  pair "range_constant" ["const int HI = 7;"] "y = x[HI:4];" "y = x[7:4];" "43981 12",
  pair "range_expression" [] "y = x[3 + 4:4];" "y = x[7:4];" "43981 12",
  pair "range_reversed" [] "y = x[4:7];" "y = x[7:4];" "43981 12",
  pair "range_over" ["ulong z = 5;"] "y = z[64:0];" "y = z[63:0];" "43981 5",
  pair "range_write_variable" ["int hi = 7;"] "x[hi:4] = 3;" "x[7:4] = 3;" "43837 0",
  pair "range_write_reversed" [] "x[4:7] = 3;" "x[7:4] = 3;" "43837 0",
  -- 幅
  pair "width_variable" ["int w = 4;"] "y = x[4 +: w];" "y = x[4 +: 4];" "43981 12",
  pair "width_constant" ["const int W = 4;"] "y = x[4 +: W];" "y = x[4 +: 4];" "43981 12",
  pair "width_expression" [] "y = x[4 +: 2 + 2];" "y = x[4 +: 4];" "43981 12",
  pair "width_down_variable" ["int w = 4;"] "y = x[7 -: w];" "y = x[7 -: 4];" "43981 12",
  pair "width_zero" [] "y = x[4 +: 0];" "y = x[4 +: 4];" "43981 12",
  pair "width_negative" [] "y = x[4 +: -1];" "y = x[4 +: 4];" "43981 12",
  pair "width_over" ["ulong z = 5;"] "y = z[0 +: 65];" "y = z[0 +: 64];" "43981 5",
  pair "width_write_variable" ["int w = 4;"] "x[4 +: w] = 3;" "x[4 +: 4] = 3;" "43837 0",
  -- 基点の型
  pair "base_double" ["double b = 4.0;"] "y = x[b +: 4];" "y = x[(b as int) +: 4];" "43981 12",
  pair "base_string" ["string b = \"4\";"] "y = x[b +: 4];" "y = x[4 +: 4];" "43981 12",
  pair "base_bool" ["bool b = true;"] "y = x[b +: 4];" "y = x[4 +: 4];" "43981 12",
  -- 対象の型
  pair "object_double" ["double d = 75.0;"] "y = d[7:4];" "y = (d as uint)[7:4];" "43981 4",
  pair "object_float" ["float f = 75.0;"] "y = f[7:4];" "y = (f as uint)[7:4];" "43981 4",
  pair "object_bool" ["bool b = true;"] "y = b[0:0];" "y = (b as uint)[0:0];" "43981 1",
  pair "object_char" ["char c = 'K';"] "y = c[7:4];" "y = (c as uint)[7:4];" "43981 4",
  { name := "object_struct", badDecls := ["struct Cell { uint v; }"], goodDecls := ["struct Cell { uint v; }"]
    bad := ["Cell c = Cell{v: 75};", "y = c[7:4];"], good := ["Cell c = Cell{v: 75};", "y = c.v[7:4];"], expect := "43981 4" },
  pair "object_write_double" ["double d = 75.0;"] "d[7:4] = 3;" "x[7:4] = 3;" "43837 0",
  -- 受け取る型と、書く値の型
  pair "read_string" [] "string s = x[7:4];" "string s = \"a\";" "43981 0",
  pair "write_string" ["string s = \"3\";"] "x[7:4] = s;" "x[7:4] = 3;" "43837 0",
  -- 型の名前としての `bit[N]`
  pair "type_local" [] "bit[4] v = x[7:4];" "uint v = x[7:4];" "43981 0",
  declPair "type_global" "bit[4] kept = 3;" "uint kept = 3;" ["y = kept;"] "43981 3",
  declPair "type_parameter" "uint widen(bit[4] v) { return v; }" "uint widen(uint v) { return v; }" ["y = widen(3);"] "43981 3",
  declPair "type_return" "bit[4] three() { return 3; }" "uint three() { return 3; }" ["y = three();"] "43981 3",
  declPair "type_field" "struct Cell { bit[4] v; }" "struct Cell { uint v; }" ["Cell c = Cell{v: 3};", "y = c.v;"] "43981 3",
  -- `const` の変数への代入
  pair "const_range" ["const uint k = 75;"] "k[7:4] = 3;" "x[7:4] = 3;" "43837 0",
  pair "const_up" ["const uint k = 75;"] "k[4 +: 4] = 3;" "x[4 +: 4] = 3;" "43837 0",
  pair "const_down" ["const uint k = 75;"] "k[7 -: 4] = 3;" "x[7 -: 4] = 3;" "43837 0",
  pair "const_compound" ["const uint k = 75;"] "k[7:4] += 3;" "x[7:4] = 3;" "43837 0",
  pair "const_long" ["const long k = 75;"] "k[7:4] = 3;" "x[7:4] = 3;" "43837 0",
  { name := "const_global", badDecls := ["const uint KEPT = 75;"], goodDecls := ["uint KEPT = 75;"], bad := ["KEPT[7:4] = 3;", "y = KEPT;"], good := ["KEPT[7:4] = 3;", "y = KEPT;"], expect := "43981 59" },
  declPair "const_parameter" "uint change(const uint v) { v[7:4] = 3; return v; }" "uint change(uint v) { v[7:4] = 3; return v; }" ["y = change(75);"] "43981 59" ]

/-- 1つの形のプログラム -/
def pairCase (name : String) (decls body expect : List String) (ending : Ending) : ExecCase :=
  { name, decls, body := ["uint x = 0xABCD;", "uint y = 0;"] ++ body ++ ["println(\"{x} {y}\");"], expect := lines expect, ending }

def rejectCases : List ExecCase := pairs.map fun p => pairCase s!"reject_{p.name}" p.badDecls p.bad [] (.reject ["error: "])

def acceptCases : List ExecCase := pairs.map fun p => pairCase s!"accept_{p.name}" p.goodDecls p.good [p.expect] .normal

-- 2つの形は、1か所だけ違う
#guard pairs.all fun p => (p.badDecls != p.goodDecls) != (p.bad != p.good)

end CmVerify.Items.Cm.Op17
