import CmVerify.Items.Cm.Op16.Places

/-!
# CM-OP-16 の、`const` を何段か経由する式

`const` の初期化子に、先に宣言した `const` の名前を書いた並び（連鎖）を、2つの場所に書く。

- グローバルの `const` の並び（コンパイル時に評価される）
- 関数の中の `const` の並び（実行時に計算する。最適化が畳み込むことはある）

期待値は、宣言を順に評価した値（`Spec.Constant.declare`）であり、どちらの場所でも同じである。
既知の不具合に当たる連鎖は、当たらない連鎖と別の検査にする。
-/

namespace CmVerify.Items.Cm.Op16

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 式の中の `const` の名前を置き換える -/
def renameRefs (f : String → String) : Expr → Expr
  | .ref name => .ref (f name)
  | .un op a => .un op (renameRefs f a)
  | .lnot a => .lnot (renameRefs f a)
  | .bin op a b => .bin op (renameRefs f a) (renameRefs f b)
  | .cmp op a b => .cmp op (renameRefs f a) (renameRefs f b)
  | .land a b => .land (renameRefs f a) (renameRefs f b)
  | .lor a b => .lor (renameRefs f a) (renameRefs f b)
  | .cond c x y => .cond (renameRefs f c) (renameRefs f x) (renameRefs f y)
  | .cast to a => .cast to (renameRefs f a)
  | e => e

/--
宣言の初期化子をCmのソースにする。
初期化子が、宣言の型と同じ型の1つの値なら、リテラルだけで書く（`const uint UA = 4000000000;`）。
-/
def initSource (ty : Ty) (e : Expr) : String :=
  match ty, e with
  | .int .char, .num .char v => s!"{v} as char"
  | .int t, .num s v => if t == s then intText v else renderTop litLeaf e
  | .flt t, .flt s bits => if t == s then floatText t.fmt bits else renderTop litLeaf e
  | _, _ => renderTop litLeaf e

/-- `const` の並び -/
structure Chain where
  /-- 検査の名前に使う語 -/
  name : String
  decls : List Decl
  deriving Repr, Inhabited

/-- 宣言を1つ書く -/
def decl (name : String) (ty : Ty) (init : Expr) : Decl := { name, ty, init }

/-- `const` の参照 -/
def ref (name : String) : Expr := .ref name

/-- `int` の値 -/
def k (v : Int) : Expr := .num .int v

/-- 連鎖を、グローバルの `const` の並びか、関数の中の `const` の並びとして書く -/
def chainCase (global : Bool) (c : Chain) : ExecCase :=
  let stem := s!"{if global then "gchain" else "lchain"}_{c.name}"
  let place := if global then "グローバルの const の連鎖" else "関数の中の const の連鎖"
  let rename := fun (name : String) => s!"{stem}_{name}"
  let values := declare [] c.decls
  let rows := c.decls.map fun d =>
    let id := rename d.name
    let src := s!"const {d.ty.name} {id} = {initSource d.ty (renameRefs rename d.init)};"
    let what := s!"{place}: const {d.ty.name} {d.name} = {initSource d.ty d.init}"
    (src, printOf d.ty id, lineOf d.ty what ((values.lookup d.name).getD .invalid))
  let helperDecls := dedup (c.decls.flatMap fun d => helpers d.ty)
  if global then
    { name := stem
      decls := helperDecls ++ rows.map (·.1)
      body := rows.map (·.2.1)
      expect := rows.map (·.2.2) }
  else
    { name := stem
      decls := helperDecls
      -- 宣言のたびに出力する
      body := rows.flatMap fun (src, show_, _) => [src, show_]
      expect := rows.map (·.2.2) }

/-- チュートリアル「定数と定数式」の例 -/
def tutorialChain : Chain :=
  { name := "tutorial"
    decls := [
      decl "A" (.int .int) (k 10),
      decl "B" (.int .int) (k 20),
      decl "SUM" (.int .int) (.bin .add (ref "A") (ref "B")),
      decl "PRODUCT" (.int .int) (.bin .mul (ref "A") (ref "B")),
      decl "SHIFTED" (.int .int) (.bin .shl (ref "A") (k 2)),
      decl "MAX" (.int .int) (.cond (.cmp .gt (ref "A") (ref "B")) (ref "A") (ref "B")),
      decl "SIZE" (.int .int) (k 10),
      decl "DOUBLE_SIZE" (.int .int) (.bin .mul (ref "SIZE") (k 2)) ] }

/-- 型の幅以上のシフト量（10.1節の `const int K = 1 << 32;`） -/
def shiftChain : Chain :=
  { name := "shift"
    decls := [
      decl "K" (.int .int) (.bin .shl (k 1) (k 32)),
      decl "K2" (.int .int) (.bin .shl (ref "K") (k 33)),
      decl "SUM" (.int .int) (.bin .add (ref "K") (ref "K2")),
      decl "L40" (.int .long) (.bin .shl (ref "K") (k 40)),
      decl "ONE" (.int .long) (k 1),
      decl "WIDE" (.int .long) (.bin .shl (ref "ONE") (k 40)),
      decl "BACK" (.int .long) (.bin .shr (ref "WIDE") (k 104)) ] }

/-- 符号なしの `uint` の、最上位のビットが立った値 -/
def unsignedChain : Chain :=
  { name := "unsigned"
    decls := [
      decl "UA" (.int .uint) (.num .uint 4000000000),
      decl "U3" (.int .uint) (k 3),
      decl "UQ" (.int .uint) (.bin .div (ref "UA") (ref "U3")),
      decl "UR" (.int .uint) (.bin .mod (ref "UA") (ref "U3")),
      decl "UH" (.int .uint) (.bin .shr (ref "UA") (k 4)),
      decl "UBIG" .bool (.cmp .gt (ref "UA") (ref "U3")),
      decl "UN" (.int .uint) (.un .neg (ref "U3")),
      decl "UC" (.int .uint) (.un .bnot (ref "UA")),
      decl "UD" (.int .uint) (.bin .div (ref "UN") (ref "U3")),
      decl "UE" .bool (.cmp .gt (ref "UN") (ref "UA")) ] }

/-- 最小値を `-1` で割った値を、さらに使う（10.10節） -/
def wrapChain : Chain :=
  { name := "wrap"
    decls := [
      decl "IMIN" (.int .int) (.bin .sub (k (-2147483647)) (k 1)),
      decl "M1" (.int .int) (k (-1)),
      decl "Q" (.int .int) (.bin .div (ref "IMIN") (ref "M1")),
      decl "R" (.int .int) (.bin .mod (ref "IMIN") (ref "M1")),
      decl "W" (.int .long) (ref "Q"),
      decl "H" (.int .int) (.bin .div (ref "Q") (k 2)),
      decl "NEG" (.int .int) (.un .neg (ref "IMIN")) ] }

/-- 最小値を `-1` で割った値を、宣言の型のまま使う -/
def wrapKeepChain : Chain :=
  { name := "wrap_keep"
    decls := [
      decl "IMIN" (.int .int) (.bin .sub (k (-2147483647)) (k 1)),
      decl "M1" (.int .int) (k (-1)),
      decl "Q" (.int .int) (.bin .div (ref "IMIN") (ref "M1")),
      decl "R" (.int .int) (.bin .mod (ref "IMIN") (ref "M1")),
      decl "NEG" (.int .int) (.un .neg (ref "IMIN")),
      decl "INV" (.int .int) (.un .bnot (ref "IMIN")),
      decl "LOW" .bool (.cmp .lt (ref "Q") (k 0)) ] }

/-- `ulong` の、最上位のビットが立った値の割り算と剰余 -/
def ulongTopChain : Chain :=
  { name := "ulong_top"
    decls := [
      decl "ULA" (.int .ulong) (.num .ulong 18000000000000000000),
      decl "UL7" (.int .ulong) (k 7),
      decl "UQ" (.int .ulong) (.bin .div (ref "ULA") (ref "UL7")),
      decl "UR" (.int .ulong) (.bin .mod (ref "ULA") (ref "UL7")),
      decl "UQ1" (.int .ulong) (.bin .add (ref "UQ") (ref "UL7")) ] }

/-- `ulong` の、最上位のビットが立った値の比較、シフト、ビット演算 -/
def ulongKeepChain : Chain :=
  { name := "ulong_keep"
    decls := [
      decl "ULA" (.int .ulong) (.num .ulong 18000000000000000000),
      decl "UL7" (.int .ulong) (k 7),
      decl "UGT" .bool (.cmp .gt (ref "ULA") (ref "UL7")),
      decl "USH" (.int .ulong) (.bin .shr (ref "ULA") (k 60)),
      decl "UNOT" (.int .ulong) (.un .bnot (ref "ULA")),
      decl "UOR" (.int .ulong) (.bin .bor (ref "ULA") (ref "UL7")),
      decl "UNEG" (.int .ulong) (.un .neg (ref "UL7")),
      decl "ULT" .bool (.cmp .lt (ref "UNEG") (ref "ULA")) ] }

/-- `as` で狭めた値を、次の宣言で使う -/
def narrowChain : Chain :=
  { name := "narrow"
    decls := [
      decl "BIG" (.int .int) (k 70000),
      decl "S" (.int .short) (.cast (.int .short) (ref "BIG")),
      decl "T" (.int .tiny) (.cast (.int .tiny) (ref "S")),
      decl "U" (.int .utiny) (.cast (.int .utiny) (.bin .shr (ref "BIG") (k 4))),
      decl "L" (.int .long) (.bin .shl (.cast (.int .long) (ref "U")) (k 40)),
      decl "NT" (.int .int) (.un .neg (ref "T")),
      decl "POS" .bool (.cmp .gt (ref "L") (k 0)) ] }

/-- 先に宣言した `const` の値を、型の違う宣言へ入れる（宣言の型へ変換されて、値が変わるものを含む） -/
def implicitChain : Chain :=
  { name := "implicit"
    decls := [
      decl "BIG" (.int .int) (k 70000),
      decl "S" (.int .short) (ref "BIG"),
      decl "L" (.int .long) (ref "BIG"),
      decl "NEG" (.int .int) (k (-1)),
      decl "UL" (.int .ulong) (ref "NEG"),
      decl "UT" (.int .utiny) (ref "NEG"),
      decl "X" (.int .uint) (ref "NEG"),
      decl "WIDE" (.int .long) (ref "NEG") ] }

/-- 宣言の型へ変換されて値が変わった `const` を、次の宣言で読む -/
def rereadChain : Chain :=
  { name := "reread"
    decls := [
      decl "BIG" (.int .int) (k 70000),
      decl "S" (.int .short) (ref "BIG"),
      decl "BACK" (.int .int) (ref "S"),
      decl "NEG" (.int .int) (k (-1)),
      decl "UT" (.int .utiny) (ref "NEG"),
      decl "W" (.int .long) (ref "UT"),
      decl "X" (.int .uint) (ref "NEG"),
      decl "Y" (.int .long) (ref "X"),
      decl "SUM" (.int .long) (.bin .add (ref "UT") (k 0)) ] }

/-- 比較、論理演算、三項演算子の結果を、次の宣言で使う -/
def logicChain : Chain :=
  { name := "logic"
    decls := [
      decl "A" (.int .int) (k 10),
      decl "B" (.int .int) (k 20),
      decl "LT" .bool (.cmp .lt (ref "A") (ref "B")),
      decl "BOTH" .bool (.land (ref "LT") (.cmp .gt (ref "B") (k 15))),
      decl "NEITHER" .bool (.lor (.lnot (ref "LT")) (.cmp .eq (ref "A") (ref "B"))),
      decl "PICK" (.int .int) (.cond (ref "BOTH") (ref "A") (ref "B")),
      decl "DEEP" (.int .int) (.cond (ref "NEITHER") (ref "A") (.cond (ref "LT") (.bin .mul (ref "B") (k 2)) (.bin .mul (ref "A") (k 2)))),
      decl "FLAG" (.int .int) (.cast (.int .int) (ref "BOTH")) ] }

/-- `char` の値（整数からの `as` で作る） -/
def charChain : Chain :=
  { name := "chars"
    decls := [
      decl "CA" (.int .char) (.num .char 97),
      decl "CB" (.int .char) (.num .char 200),
      decl "CLT" .bool (.cmp .lt (ref "CA") (ref "CB")),
      decl "CI" (.int .int) (.cast (.int .int) (ref "CB")),
      decl "CN" (.int .char) (.cast (.int .char) (.bin .add (ref "CI") (k 1))),
      decl "CEQ" .bool (.cmp .eq (ref "CN") (ref "CB")),
      decl "CP" (.int .char) (.cond (ref "CLT") (ref "CA") (ref "CB")) ] }

/-- 浮動小数の値 -/
def floatChain : Chain :=
  { name := "floats"
    decls := [
      decl "D" (.flt .double) (.flt .double (dyadic Float.binary64 3 1)),
      decl "E" (.flt .double) (.bin .mul (ref "D") (.flt .double (dyadic Float.binary64 5 1))),
      decl "F" (.flt .double) (.bin .sub (ref "E") (.bin .div (ref "D") (.flt .double (dyadic Float.binary64 4 0)))),
      decl "G" (.flt .double) (.un .neg (ref "F")),
      decl "LESS" .bool (.cmp .lt (ref "G") (ref "D")),
      decl "I" (.int .int) (.cast (.int .int) (ref "F")),
      decl "H" (.flt .float) (.cast (.flt .float) (ref "F")),
      decl "HH" (.flt .float) (.bin .add (ref "H") (ref "H")) ] }

/-- 連鎖の全て -/
def chains : List Chain :=
  [tutorialChain, shiftChain, unsignedChain, wrapChain, wrapKeepChain, ulongTopChain, ulongKeepChain, narrowChain,
   implicitChain, rereadChain, logicChain, charChain, floatChain]

/-- 連鎖の検査（グローバルの `const` の並びと、関数の中の `const` の並び） -/
def chainCases (global : Bool) : List ExecCase := chains.map (chainCase global)

/-- 連鎖の値の表記（確認に使う） -/
def chainTexts (c : Chain) : List String := (chainCase true c).expect.map (·.text)

-- 全ての宣言の値が決まる（値を規定しない宣言と、型の合わない宣言は無い）
#guard chains.all fun c => (declare [] c.decls).all fun (_, o) =>
  match o with
  | .val v => (valText v).isSome
  | _ => false
-- チュートリアル「定数と定数式」に書かれた値
#guard chainTexts tutorialChain == ["10", "20", "30", "200", "40", "20", "10", "20"]
-- 10.1節: `const int K = 1 << 32;` は `1`
#guard chainTexts shiftChain == ["1", "2", "3", "256", "1", "1099511627776", "1"]
-- 符号なしの割り算、剰余、比較、右シフトと、10.11節の符号なしの `-` と `~`
#guard chainTexts unsignedChain ==
  ["4000000000", "3", "1333333333", "1", "250000000", "true", "4294967293", "294967295", "1431655764", "true"]
-- 10.10節: 最小値を `-1` で割ると、商は被除数、余りは `0`
#guard chainTexts wrapChain == ["-2147483648", "-1", "-2147483648", "0", "-2147483648", "-1073741824", "-2147483648"]
#guard chainTexts wrapKeepChain == ["-2147483648", "-1", "-2147483648", "0", "-2147483648", "2147483647", "true"]
#guard chainTexts ulongTopChain == ["18000000000000000000", "7", "2571428571428571428", "4", "2571428571428571435"]
#guard chainTexts ulongKeepChain ==
  ["18000000000000000000", "7", "true", "15", "446744073709551615", "18000000000000000007", "18446744073709551609", "false"]
#guard chainTexts narrowChain == ["70000", "4464", "112", "23", "25288767438848", "-112", "true"]
#guard chainTexts implicitChain == ["70000", "4464", "70000", "-1", "18446744073709551615", "255", "4294967295", "-1"]
-- `const short S = BIG;` の値は `4464`、`const utiny UT = NEG;` の値は `255`、`const uint X = NEG;` の値は `4294967295` なので、それを読む宣言は、その値になる
#guard chainTexts rereadChain == ["70000", "4464", "4464", "-1", "255", "255", "4294967295", "4294967295", "255"]
#guard chainTexts logicChain == ["10", "20", "true", "true", "false", "10", "40", "1"]
#guard chainTexts charChain == ["97", "200", "true", "200", "201", "false", "97"]
-- `1.5`、`3.75`、`3.375`、`-3.375` と、`float` の `3.375`、`6.75`
#guard chainTexts floatChain == [toString 0x3FF8000000000000, toString 0x400E000000000000, toString 0x400B000000000000,
  toString 0xC00B000000000000, "true", "3", toString 0x40580000, toString 0x40D80000]
-- グローバルの `const` の並びは、トップレベルの宣言になる
#guard (chainCase true wrapChain).decls == [
  "const int gchain_wrap_IMIN = (-2147483647) - 1;",
  "const int gchain_wrap_M1 = -1;",
  "const int gchain_wrap_Q = gchain_wrap_IMIN / gchain_wrap_M1;",
  "const int gchain_wrap_R = gchain_wrap_IMIN % gchain_wrap_M1;",
  "const long gchain_wrap_W = gchain_wrap_Q;",
  "const int gchain_wrap_H = gchain_wrap_Q / 2;",
  "const int gchain_wrap_NEG = -gchain_wrap_IMIN;" ]
-- 関数の中の `const` の並びは、宣言のたびに出力する
#guard ((chainCase false unsignedChain).body.take 4) == [
  "const uint lchain_unsigned_UA = 4000000000;", "println(\"{lchain_unsigned_UA}\");",
  "const uint lchain_unsigned_U3 = 3;", "println(\"{lchain_unsigned_U3}\");" ]
#guard (chainCase false unsignedChain).decls.isEmpty
#guard (chainCase true charChain).decls.take 2 == ["const char gchain_chars_CA = 97 as char;", "const char gchain_chars_CB = 200 as char;"]
#guard (chainCase true floatChain).decls.take 3 == [
  "ulong bits_of_double(double d) { ulong* p = (&d) as ulong*; return *p; }",
  "uint bits_of_float(float d) { uint* p = (&d) as uint*; return *p; }",
  "const double gchain_floats_D = 1.5;" ]

end CmVerify.Items.Cm.Op16
