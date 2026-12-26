import CmVerify.Str
import CmVerify.Items.Cm.Life09.Base

/-!
# 文の一時の値の検査

宣言、代入、式の文の中で作った一時の値が、文の終わりで解放されることを確かめる。

- 連結と文字列への変換の式の全てを、文の4つの種類（宣言、代入、複合代入、式の文）に書く（`text_`）
- 一時の値の使い方を変える（`use_`）
- `map` と `filter` の結果を、要素の型と使い方を変えて使う（`slice_`）
- 三項演算子、`&&`、`||` の腕の中の一時の値（`arm_`）
-/

namespace CmVerify.Items.Cm.Life09

open CmVerify.Gen
open CmVerify.Spec

/-- 文字列の一時の値を作る式 -/
structure Text where
  tag : String
  /-- 式の前に置く文 -/
  setup : List String := []
  expr : String
  /-- `i` 回目の反復での値（コードポイントの並び） -/
  value : Nat → String
  /-- 作る領域の数 -/
  regions : Nat := 1
  deriving Inhabited

/-- 連結と文字列への変換の式（変換は、変換した文字列と、連結の結果の2つの領域を作る） -/
def texts : List Text := [
  { tag := "two", expr := "(a + a)", value := fun _ => base ++ base },
  { tag := "three", expr := "(a + \"-\" + a)", value := fun _ => base ++ "-" ++ base },
  { tag := "four", expr := "(a + \"-\" + a + \"+\")", value := fun _ => base ++ "-" ++ base ++ "+" },
  { tag := "five", expr := "(a + \"-\" + a + \"-\" + a)", value := fun _ => base ++ "-" ++ base ++ "-" ++ base, regions := 2 },
  { tag := "eight", expr := "(a + a + a + a + a + a + a + a)", value := fun _ => String.join (List.replicate 8 base), regions := 3 },
  { tag := "paren", expr := "((a + a) + (a + \"!\"))", value := fun _ => base ++ base ++ base ++ "!", regions := 3 },
  { tag := "wide", expr := "(a + \"あ😀\")", value := fun _ => base ++ "あ😀" },
  { tag := "int", expr := "(a + i)", value := fun i => base ++ toString i, regions := 2 },
  { tag := "int_left", expr := "(i + a)", value := fun i => toString i ++ base, regions := 2 },
  { tag := "tiny", setup := ["tiny d = -5;"], expr := "(a + d)", value := fun _ => base ++ "-5", regions := 2 },
  { tag := "ushort", setup := ["ushort d = 65535;"], expr := "(a + d)", value := fun _ => base ++ "65535", regions := 2 },
  { tag := "uint", setup := ["uint d = 4000000000;"], expr := "(a + d)", value := fun _ => base ++ "4000000000", regions := 2 },
  { tag := "long", setup := ["long d = -5000000001;"], expr := "(a + d + a)", value := fun _ => base ++ "-5000000001" ++ base, regions := 2 },
  { tag := "ulong", setup := ["ulong d = 0xFFFFFFFFFFFFFFFF;"], expr := "(a + d)", value := fun _ => base ++ "18446744073709551615", regions := 2 },
  { tag := "double", setup := ["double d = 1.5;"], expr := "(a + d)", value := fun _ => base ++ "1.5", regions := 2 },
  { tag := "bool", setup := ["bool d = i % 2 == 0;"], expr := "(a + d)", value := fun i => base ++ (if i % 2 == 0 then "true" else "false"), regions := 2 },
  { tag := "char", setup := ["char d = 'z';"], expr := "(a + d)", value := fun _ => base ++ "z", regions := 2 } ]

/-- 文の種類 -/
inductive Stmt where
  | decl
  | assign
  | compound
  | expr
  deriving Repr, BEq, Inhabited

def Stmt.all : List Stmt := [.decl, .assign, .compound, .expr]

def Stmt.tag : Stmt → String
  | .decl => "decl"
  | .assign => "assign"
  | .compound => "compound"
  | .expr => "expr"

/-- 一時の値の長さを `t` に足す文（式の文では、長さを捨てて `1` を足す） -/
def Stmt.write (e : String) : Stmt → List String
  | .decl => [s!"long k = {e}.len() as long;", "t = t + k;"]
  | .assign => [s!"t = t + {e}.len() as long;"]
  | .compound => [s!"t += {e}.len() as long;"]
  | .expr => [s!"{e}.len();", "t = t + 1;"]

def textForm (x : Text) (s : Stmt) : Form :=
  { name := s!"text_{x.tag}_{s.tag}"
    body := x.setup ++ s.write x.expr
    fates := List.replicate x.regions .temp
    gain := fun i => if s == .expr then 1 else Text.len (x.value i) }

/-- 一時の値を1つ作って使う形 -/
def tempForm (name : String) (body : List String) (gain : Nat → Nat) (regions : Nat := 1) (pre : List String := []) (last : Nat → Nat := fun _ => 0) (post : List String := []) : Form :=
  { name, pre, body, post, gain, last, fates := List.replicate regions .temp }

/-- 真偽の式を変数に入れて、真なら `1` を足す形 -/
def flagForm (name expr : String) (value : Nat → Bool) (regions : Nat := 1) (pre : List String := []) : Form :=
  tempForm name [s!"bool k = {expr};", "if (k) { t = t + 1; }"] (fun i => one (value i)) regions pre

/-- 文字列の一時の値の使い方 -/
def useForms : List Form := [
  tempForm "use_byte_len" ["t = t + (a + \"あ😀\").byte_len() as long;"] fun _ => Text.byteLen (base ++ "あ😀"),
  flagForm "use_eq" "(a + \"x\") == b" (fun _ => Text.eq (base ++ "x") (base ++ "x")) 1 ["string b = a + \"x\";"],
  flagForm "use_eq_right" "b == (a + \"x\")" (fun _ => Text.eq (base ++ "x") (base ++ "x")) 1 ["string b = a + \"x\";"],
  flagForm "use_eq_both" "(a + \"x\") == (a + \"x\")" (fun _ => Text.eq (base ++ "x") (base ++ "x")) 2,
  flagForm "use_ne" "(a + a) != a" (fun _ => !Text.eq (base ++ base) base),
  flagForm "use_lt" "a < (a + \"x\")" (fun _ => Text.lt base (base ++ "x")),
  flagForm "use_ge" "(a + \"x\") >= a" (fun _ => !Text.lt (base ++ "x") base),
  flagForm "use_index" "(a + \"xyz\")[65] == 'y'" fun _ => (base ++ "xyz").toList[65]? == some 'y',
  flagForm "use_char_at" "(a + \"xyz\").charAt(66) == 'z'" fun _ => (base ++ "xyz").toList[66]? == some 'z',
  flagForm "use_includes" "(a + \"xyz\").includes(\"fxy\")" fun _ => Str.hasSub (base ++ "xyz") "fxy",
  flagForm "use_starts" "(a + \"xyz\").startsWith(\"0123\")" fun _ => (base ++ "xyz").startsWith "0123",
  flagForm "use_ends" "(a + \"xyz\").endsWith(\"fxyz\")" fun _ => (base ++ "xyz").endsWith "fxyz",
  tempForm "use_index_of" ["t = t + (a + \"xyz\").indexOf(\"xyz\") as long;"] fun _ => base.length,
  tempForm "use_two" ["t = t + ((a + a).len() as long) * ((a + \"x\").len() as long);"] (fun _ => 128 * 65) 2,
  tempForm "use_array_element" ["c[i % 3] = (a + i).len() as long;"] (fun _ => 0) 2 ["long[3] c = [0, 0, 0];"]
    (fun n => [n - 1, n - 2, n - 3].map (64 + digits ·) |>.foldl (· + ·) 0) ["t = c[0] + c[1] + c[2];"],
  tempForm "use_pointer" ["*p = (a + a).len() as long;"] (fun _ => 0) 1 ["long z = 0;", "long* p = &z;"] (fun _ => 128) ["t = *p;"],
  { (tempForm "use_println" ["println(a + \"x\");"] fun _ => 0).brief with says := fun _ => [base ++ "x"] },
  { (tempForm "use_println_int" ["println(a + i);"] (fun _ => 0) 2).brief with says := fun i => [base ++ toString i] },
  { (tempForm "use_println_chain" ["println(\"<\" + a + \"|\" + i + \">\");"] (fun _ => 0) 3).brief with says := fun i => ["<" ++ base ++ "|" ++ toString i ++ ">"] } ]

/-- `map` と `filter` に渡す関数の宣言 -/
def sliceFns : List String := [
  "int life_twice(int v) { return v * 2; }",
  "bool life_big(int v) { return v > 2; }",
  "int life_add(int x, int y) { return x + y; }" ]

/-- `map` と `filter` の結果を使う形（`xs` は `[1, 2, 3, 4, 5]`） -/
def sliceForm (name : String) (body : List String) (gain : Nat → Nat) (regions : Nat := 1) (pre : List String := ["int[] xs = [1, 2, 3, 4, 5];"]) : Form :=
  { tempForm name body gain regions pre with decls := sliceFns }

/-- 要素の型ごとの、`map` の結果の一時の値（型の名前、リテラルの要素、渡すラムダ） -/
def elemForms : List Form :=
  [ ("tiny", "1, -2, 3", "(tiny x) => x"), ("short", "1, -300, 3", "(short x) => x"), ("uint", "1, 2, 3", "(uint x) => x"),
    ("long", "1, 5000000001, 3", "(long x) => x + 1"), ("double", "1.5, 2.5, 3.5", "(double x) => x + 1.0"),
    ("float", "1.5, 2.5, 3.5", "(float x) => x"), ("char", "'a', 'b', 'c'", "(char x) => x"), ("bool", "true, false, true", "(bool x) => !x") ].map
    fun (ty, elems, fn) => sliceForm s!"slice_map_{ty}" [s!"t = t + xs.map({fn}).len() as long;"] (fun _ => 3) 1 [s!"{ty}[] xs = [{elems}];"]

/-- `map` の結果に `first()` か `last()` を呼ぶ検査の、要素の型（型の名前、リテラルの要素、先頭と末尾の値） -/
def edgeTypes : List (String × String × String × String) := [
  ("tiny", "-5, 2, 3", "-5", "3"), ("utiny", "1, 2, 200", "1", "200"), ("short", "-300, 2, 3", "-300", "3"), ("ushort", "1, 2, 65535", "1", "65535"),
  ("uint", "1, 2, 4000000000", "1", "4000000000"), ("long", "-5000000001, 2, 3", "-5000000001", "3"), ("ulong", "1, 2, 5000000001", "1", "5000000001"),
  ("float", "1.5, 2.5, 3.5", "1.5", "3.5"), ("double", "1.5, 2.5, 3.5", "1.5", "3.5"), ("char", "'a', 'b', 'c'", "'a'", "'c'"), ("bool", "true, true, false", "true", "false") ]

/-- 要素の型 `tys` ごとの、`map` の結果の一時の値に `first()` と `last()` を呼ぶ形 -/
def edgeForms (group : String) (tys : List String) : List Form :=
  (edgeTypes.filter (tys.contains ·.1)).flatMap fun (ty, elems, first, last) =>
    [("first", first), ("last", last)].map fun (method, value) =>
      sliceForm s!"{group}_{method}_{ty}" [s!"{ty} v = xs.map(({ty} x) => x).{method}();", s!"if (v == {value}) \{ t = t + 1; }"] (fun _ => 1) 1 [s!"{ty}[] xs = [{elems}];"]

def sliceForms : List Form := [
  sliceForm "slice_map_decl" ["long k = xs.map(life_twice).len() as long;", "t = t + k;"] fun _ => 5,
  sliceForm "slice_map_assign" ["t = t + xs.map(life_twice).len() as long;"] fun _ => 5,
  sliceForm "slice_map_compound" ["t += xs.map(life_twice).len() as long;"] fun _ => 5,
  sliceForm "slice_map_expr" ["xs.map(life_twice);", "t = t + 1;"] fun _ => 1,
  sliceForm "slice_filter" ["t = t + xs.filter(life_big).len() as long;"] fun _ => 3,
  sliceForm "slice_filter_expr" ["xs.filter(life_big);", "t = t + 1;"] fun _ => 1,
  sliceForm "slice_index" ["t = t + xs.map(life_twice)[i % 5] as long;"] fun i => (i % 5 + 1) * 2,
  sliceForm "slice_first" ["t = t + xs.map(life_twice).first() as long;"] fun _ => 2,
  sliceForm "slice_last" ["t = t + xs.map(life_twice).last() as long;"] fun _ => 10,
  sliceForm "slice_reduce" ["t = t + xs.map(life_twice).reduce(life_add, 0) as long;"] fun _ => 30,
  sliceForm "slice_every" ["bool k = xs.map(life_twice).every(life_big);", "if (!k) { t = t + 1; }"] fun _ => 1,
  sliceForm "slice_find" ["t = t + xs.map(life_twice).find(life_big) as long;"] fun _ => 4,
  sliceForm "slice_find_index" ["t = t + xs.map(life_twice).findIndex(life_big) as long;"] fun _ => 1,
  sliceForm "slice_index_of" ["t = t + xs.map(life_twice).indexOf(6) as long;"] fun _ => 2,
  sliceForm "slice_includes" ["bool k = xs.map(life_twice).includes(10);", "if (k) { t = t + 1; }"] fun _ => 1,
  sliceForm "slice_some" ["bool k = xs.map(life_twice).some(life_big);", "if (k) { t = t + 1; }"] fun _ => 1,
  sliceForm "slice_map_filter" ["t = t + xs.map(life_twice).filter(life_big).len() as long;"] (fun _ => 4) 2,
  sliceForm "slice_filter_map" ["t = t + xs.filter(life_big).map(life_twice)[i % 3] as long;"] (fun i => (i % 3 + 3) * 2) 2,
  sliceForm "slice_three" ["t = t + xs.map(life_twice).filter(life_big).map(life_twice).reduce(life_add, 0) as long;"] (fun _ => 56) 3,
  sliceForm "slice_lambda" ["t = t + xs.map((int x) => x + 1)[4] as long;"] fun _ => 6,
  sliceForm "slice_capture" ["int k = i;", "t = t + xs.map((int x) => x + k)[2] as long;"] fun i => 3 + i,
  sliceForm "slice_two" ["t = t + xs.map(life_twice)[i % 5] as long + xs.filter(life_big)[i % 3] as long;"] (fun i => (i % 5 + 1) * 2 + i % 3 + 3) 2 ] ++ elemForms ++ edgeForms "slice" ["uint", "long", "ulong"]

/-- 腕の中の一時の値の形 -/
def armForm (name : String) (body : List String) (gain : Nat → Nat) (regions : Nat := 1) (pre : List String := []) : Form :=
  { name, pre, body, gain, decls := sliceFns, fates := List.replicate regions .arm }

def armForms : List Form := [
  armForm "arm_result" ["t = t + (i % 2 == 0 ? (a + \"1\") : (a + \"23\")).len() as long;"] fun i => if i % 2 == 0 then 65 else 66,
  armForm "arm_result_decl" ["long k = (i % 2 == 0 ? (a + \"1\") : (a + \"23\")).len() as long;", "t = t + k;"] fun i => if i % 2 == 0 then 65 else 66,
  armForm "arm_inside" ["long k = i % 2 == 0 ? (a + \"1\").len() as long : (a + \"23\").len() as long;", "t = t + k;"] fun i => if i % 2 == 0 then 65 else 66,
  armForm "arm_one_inside" ["long k = i % 4 == 0 ? (a + a).len() as long : 7;", "t = t + k;"] fun i => if i % 4 == 0 then 128 else 7,
  armForm "arm_nested" ["t = t + (i % 3 == 0 ? (a + \"1\") : (i % 3 == 1 ? (a + \"23\") : (a + \"456\"))).len() as long;"] fun i => 65 + i % 3,
  armForm "arm_and" ["bool k = i % 2 == 0 && (a + \"x\") != a;", "if (k) { t = t + 1; }"] fun i => one (i % 2 == 0),
  armForm "arm_or" ["bool k = i % 2 == 0 || (a + \"x\") == a;", "if (k) { t = t + 1; }"] fun i => one (i % 2 == 0),
  armForm "arm_and_both" ["bool k = (a + i) != a && (a + \"x\") != a;", "if (k) { t = t + 1; }"] (fun _ => 1) 3,
  armForm "arm_slice" ["t = t + (i % 2 == 0 ? xs.map(life_twice) : xs.filter(life_big)).len() as long;"] (fun i => if i % 2 == 0 then 5 else 3) 1 ["int[] xs = [1, 2, 3, 4, 5];"],
  armForm "arm_slice_and" ["bool k = i % 2 == 0 && xs.filter(life_big).len() == 3;", "if (k) { t = t + 1; }"] (fun i => one (i % 2 == 0)) 1 ["int[] xs = [1, 2, 3, 4, 5];"] ]

def tempForms : List Form := texts.flatMap (fun x => Stmt.all.map (textForm x)) ++ useForms ++ sliceForms ++ armForms

end CmVerify.Items.Cm.Life09
