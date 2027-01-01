import CmVerify.Item
import CmVerify.Spec.Implicit

/-!
# CM-OP-11 への追加: 2つの枝の数値の型が違う三項演算子

`docs/architecture/types/inference.md` は、三項演算子の枝の数値の型が違うときの、式の型を次のように定めている。

- 整数どうしなら、幅の広い方の型。幅が同じなら、符号なしの型
- `float` と `double` なら、`double`

選ばれなかった枝の型でも、選ばれた枝の値は、式の型へ変換される。
値は `CmVerify/Spec/Implicit.lean` の、整数どうしの変換の定義で求める。

- `mixed_<then側の型>_<else側の型>`: 整数の型の全ての組（10 × 9）で、`auto` の変数、補間、`println` の引数に書いた値と、型の大きさ
- `mixed_use_<使う場所>_<組>`: 代表の組で、ほかの場所に書いた値
- `mixed_literal_`: 片方の枝が整数リテラルの形
- `mixed_nested_`: 入れ子にして、3つの型を混ぜた形
- `mixed_float_`: `float` と `double` の組

元の `CM-OP-11` は、2つの枝の型が同じ式だけを確かめている。
-/

namespace CmVerify.Items.Cm.Op11Mixed

open CmVerify.Spec

/-- 整数の型（`isize` と `usize` を含む） -/
def tys : List IntTy := IntTy.arith ++ IntTy.sized

/-- 枝の型が `a` と `b` のときの、式の型 -/
def merged (a b : IntTy) : IntTy :=
  if a.width > b.width then a else if b.width > a.width then b else if a.signed then b else a

#guard merged .int .uint == .uint && merged .uint .int == .uint && merged .tiny .ushort == .ushort && merged .long .uint == .long && merged .utiny .short == .short

/-- 枝に使う値（負の値か、符号付きでは表せない値と、小さい正の値） -/
def samples (t : IntTy) : List Int := [if t.signed then -5 else t.maxVal - 2, 7]

/-- 値 `v`（型は `t`）を、式の型 `r` へ変換した値 -/
def asResult (t r : IntTy) (v : Int) : Int := (Implicit.intToInt t r v).val

#guard asResult .int .ulong (-5) == 18446744073709551611 && asResult .tiny .ushort (-5) == 65531 && asResult .uint .long 4294967293 == 4294967293

def sizeOf (t : IntTy) : Nat := t.width / 8

/-- 値の書き方（`long` の最大値を超える値は、16進数で書く） -/
def text (v : Int) : String := if v ≥ 2 ^ 63 then "0x" ++ String.ofList (Nat.toDigits 16 v.toNat) else s!"{v}"

def pairName (a b : IntTy) : String := s!"{a.name}_{b.name}"

/-- 選ぶ枝（名前と、条件の値） -/
def sides : List (String × Bool) := [("then", true), ("else", false)]

/-- 選ばれた枝の値（2つの値の組ごと） -/
def chosen (a b : IntTy) : List Int :=
  (samples a).zip (samples b) |>.flatMap fun (x, y) => sides.map fun (_, c) => if c then asResult a (merged a b) x else asResult b (merged a b) y

/-- 検査の関数を、値の組と枝ごとに呼ぶ文 -/
def calls (f : String) (a b : IntTy) : List String :=
  (samples a).zip (samples b) |>.flatMap fun (x, y) => sides.map fun (_, c) => s!"{f}({c}, {text x}, {text y});"

def matrixCase (a b : IntTy) : ExecCase :=
  let r := merged a b
  let f := s!"mix_{pairName a b}"
  { name := s!"mixed_{pairName a b}"
    decls := [s!"void {f}(bool c, {a.name} x, {b.name} y) \{\n    auto r = c ? x : y;\n    println(\"\{r} \{sizeof(r)} \{c ? x : y} \{sizeof(c ? x : y)}\");\n    println(c ? x : y);\n}"]
    body := calls f a b
    expect := (chosen a b).flatMap fun v =>
      [.exact s!"{v} {sizeOf r} {v} {sizeOf r}" s!"{a.name} と {b.name} の枝を持つ式の値と、型の大きさ", .exact s!"{v}" "println の引数に書いた値"] }

def matrix : List ExecCase := tys.flatMap fun a => (tys.filter (· != a)).map fun b => matrixCase a b

/-- 代表の組 -/
def pairs : List (IntTy × IntTy) := [(.int, .long), (.long, .int), (.int, .uint), (.uint, .int), (.tiny, .utiny), (.ushort, .tiny), (.uint, .long), (.ulong, .long), (.int, .ulong), (.utiny, .int), (.short, .usize), (.isize, .ulong)]

/-- 式を書く場所（名前、宣言、値を出力する文。`@E` は式、`@N` は組の名前） -/
def places : List (String × List String × List String) := [
  ("var", [], ["var r = @E;", "println(\"{r}\");"]),
  ("const_auto", [], ["const auto r = @E;", "println(\"{r}\");"]),
  ("list", [], ["auto xs = [@E, @E];", "println(\"{xs[1]}\");"]),
  ("lambda", [], ["auto f = (bool d, @A u, @B w) => d ? u : w;", "println(\"{f(c, x, y)}\");"]),
  ("lambda_capture", [], ["auto f = (int k) => c ? x : y;", "println(\"{f(0)}\");"]),
  ("generic", ["<T> T same_of(T x) { return x; }"], ["println(\"{same_of(@E)}\");"]),
  ("arm", [], ["int n = 1;", "auto r = match (n) { 1 => @E, _ => @E, };", "println(\"{r}\");"]),
  ("typeof", [], ["typeof(@E) r = @E;", "println(\"{r}\");"]),
  ("negated", [], ["println(\"{!c ? y : x}\");"]),
  ("concat", [], ["string s = \"\" + (@E);", "println(s);"]),
  ("while", [], ["int n = 0;", "auto r = @E;", "while (n < 2) { r = n == 0 ? (@E) : r; n++; }", "println(\"{r}\");"]) ]

def placeCase (p : String × List String × List String) (a b : IntTy) : ExecCase :=
  let (n, ds, lines) := p
  let f := s!"use_{n}_{pairName a b}"
  let fill := fun (s : String) => ((s.replace "@E" "c ? x : y").replace "@A" a.name).replace "@B" b.name
  { name := s!"mixed_use_{n}_{pairName a b}"
    decls := ds ++ ["\n".intercalate ([s!"void {f}(bool c, {a.name} x, {b.name} y) \{"] ++ lines.map (fun l => "    " ++ fill l) ++ ["}"])]
    body := calls f a b
    expect := (chosen a b).map fun v => .exact s!"{v}" s!"{n} に書いた、{a.name} と {b.name} の枝を持つ式の値" }

def placeCases : List ExecCase := places.flatMap fun p => pairs.map fun (a, b) => placeCase p a b

/-- 片方の枝がリテラルの形（名前、変数の宣言、式、式の型の大きさ、真の枝と偽の枝の値） -/
def literals : List (String × String × String × Nat × String × String) := [
  ("zero_uint", "uint v = 4000000000 as uint;", "c ? 0 : v", 4, "0", "4000000000"),
  ("uint_zero", "uint v = 4000000000 as uint;", "c ? v : 0", 4, "4000000000", "0"),
  ("one_long", "long v = -9000000000;", "c ? 1 : v", 8, "1", "-9000000000"),
  ("long_one", "long v = -9000000000;", "c ? v : 1", 8, "-9000000000", "1"),
  ("negative_ulong", "ulong v = 7 as ulong;", "c ? v : -1", 8, "7", "18446744073709551615"),
  ("int_big", "int v = -5;", "c ? v : 3000000000", 8, "-5", "3000000000"),
  ("big_int", "int v = -5;", "c ? 3000000000 : v", 8, "3000000000", "-5"),
  ("tiny_one", "tiny v = -5 as tiny;", "c ? v : 1000", 4, "-5", "1000"),
  ("both", "int v = 0;", "c ? 1 : 3000000000", 8, "1", "3000000000"),
  ("both_hex", "int v = 0;", "c ? 1 : 0xFFFFFFFFFFFFFFFF", 8, "1", "18446744073709551615") ]

def literalCase (l : String × String × String × Nat × String × String) : ExecCase :=
  let (n, d, e, size, x, y) := l
  let show_ := fun (c : Bool) => [s!"c = {c};", s!"println(\"\{{e}} \{sizeof({e})}\");"]
  { name := s!"mixed_literal_{n}"
    body := ["bool c = true;", d, "if (v == 99) { println(\"?\"); }"] ++ show_ true ++ show_ false ++ [s!"auto r = {e};", "println(\"{r}\");"]
    expect := [.exact s!"{x} {size}" s!"{e}（真の枝）", .exact s!"{y} {size}" s!"{e}（偽の枝）", .exact y "auto の変数に入れた値"] }

/-- 入れ子の三項演算子（3つの型。内側の式の型と、外側の枝の型から、式の型が決まる） -/
def triples : List (IntTy × IntTy × IntTy) := [(.tiny, .utiny, .int), (.int, .uint, .long), (.long, .int, .uint), (.utiny, .tiny, .short), (.int, .long, .ulong), (.uint, .tiny, .int), (.short, .ushort, .ulong), (.ulong, .tiny, .utiny)]

def nestedCase (t : IntTy × IntTy × IntTy) : ExecCase :=
  let (a, b, d) := t
  let inner := merged b d
  let outer := merged a inner
  let f := s!"nest_{a.name}_{b.name}_{d.name}"
  let (x, y, z) := ((samples a)[0]!, (samples b)[0]!, (samples d)[0]!)
  let inside := fun (v : IntTy) (w : Int) => asResult inner outer (asResult v inner w)
  { name := s!"mixed_nested_{a.name}_{b.name}_{d.name}"
    decls := [s!"void {f}(int k, {a.name} x, {b.name} y, {d.name} z) \{\n    auto r = k == 0 ? x : (k == 1 ? y : z);\n    println(\"\{r} \{sizeof(r)}\");\n}"]
    body := (List.range 3).map fun k => s!"{f}({k}, {text x}, {text y}, {text z});"
    expect := [asResult a outer x, inside b y, inside d z].map fun v => .exact s!"{v} {sizeOf outer}" "3つの型を混ぜた式の値と、型の大きさ" }

/-- `float` と `double`（`0.1` は、`float` と `double` で値が違うので、どちらの型で計算したかが分かる） -/
def floatCase (n a b : String) : ExecCase :=
  { name := s!"mixed_float_{n}"
    decls := [s!"void pick_{n}(bool c, {a} x, {b} y) \{\n    auto r = c ? x : y;\n    println(\"\{r == (x as double)} \{r == (y as double)} \{sizeof(r)} \{sizeof(c ? x : y)}\");\n}"]
    body := [s!"pick_{n}(true, 0.1 as {a}, 0.2 as {b});", s!"pick_{n}(false, 0.1 as {a}, 0.2 as {b});"]
    expect := [.exact "true false 8 8" "真の枝の値を double へ変換した値", .exact "false true 8 8" "偽の枝の値を double へ変換した値"] }

def others : List ExecCase := literals.map literalCase ++ triples.map nestedCase ++ [floatCase "float_double" "float" "double", floatCase "double_float" "double" "float"]

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [
  { name := "mixed-matrix", cases := matrix },
  { name := "mixed-places", cases := placeCases },
  { name := "mixed-others", cases := others } ]

def item : Item := { id := "CM-OP-11", minCases := 242, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Op11Mixed
