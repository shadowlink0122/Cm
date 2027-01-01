import CmVerify.Items.Cm.Lit01.Forms

/-!
# CM-LIT-01 の、小数のリテラル

- `real_`: 小数の書き方と、丸めの境の値
- `random_real_`: 疑似乱数で作った、1桁から24桁の小数
- `spot_`: 小数のリテラルを書く場所
- `mixed_`: `float` か `double` の変数との演算

値は、ビット列で比べる。
10進の小数は有理数として読み、`Spec/Float.lean` で、最も近い値へ丸める。
-/

namespace CmVerify.Items.Cm.Lit01

open CmVerify.Spec

/-- ビット列を読む関数 -/
def bitDecls : List String := [
  "ulong bits_of_double(double d) { ulong* p = (&d) as ulong*; return *p; }",
  "uint bits_of_float(float d) { uint* p = (&d) as uint*; return *p; }",
  "ulong bits_of_udouble(udouble d) { ulong* p = (&d) as ulong*; return *p; }",
  "uint bits_of_ufloat(ufloat d) { uint* p = (&d) as uint*; return *p; }"]

/-- リテラルのビット列（2回の丸めで `float` の値が変わるものと、表せる範囲の外のものは除く） -/
def bitsIn (t : Float.FloatTy) (src : String) : Option Nat :=
  match Literal.read src with
  | some (.real num den) =>
    let b := Literal.bits t.fmt num den
    let inf := Float.infBits t.fmt false
    if b == inf || (t.fmt.width == 32 && !Literal.stable num den) then none else some b
  | _ => none

/-- 書き方と、丸めの境の値 -/
def reals : List (String × String) := [
  ("half", "0.5"), ("one", "1.0"), ("tenth", "0.1"), ("third", "0.3333333333333333"), ("pi", "3.141592653589793"), ("hundreds", "123.456"), ("zero", "0.0"), ("zeros", "0.000"), ("zero_exp", "0e5"), ("zero_neg_exp", "0.0e-7"),
  ("lead", "007.25"), ("trail", "2.5000"), ("gap", "1_000.5"), ("gap_tail", "3.141_592"), ("gap_both", "1_0.0_1"), ("gap_exp", "1_000e2"), ("gap_all", "1_2_3.4_5_6e1"),
  ("exp", "1e5"), ("exp_upper", "1E5"), ("exp_plus", "1e+5"), ("exp_minus", "1e-5"), ("exp_frac", "2.5e3"), ("exp_frac_minus", "2.5E-3"), ("exp_zero", "7.5e0"), ("exp_zeros", "7.5e007"), ("exp_large", "1e22"), ("exp_odd", "1e23"), ("exp_edge", "8.41e21"),
  ("exp_many", "12345678901234567890e-10"), ("exp_far", "1e300"), ("exp_near", "1e-300"), ("exp_shift", "0.000000000001e12"),
  ("double_max", "1.7976931348623157e308"), ("double_normal", "2.2250738585072014e-308"), ("float_max", "3.4028234e38"), ("float_normal", "1.17549435e-38"), ("float_small", "1e-40"),
  ("above_one", "1.0000000000000002"), ("below_one", "0.9999999999999999"), ("sum", "0.30000000000000004"),
  ("whole_odd", "9007199254740993.0"), ("whole_even", "9007199254740992.0"), ("whole_next", "9007199254740995.0"), ("whole_float", "16777217.0"), ("whole_float_next", "16777219.0"), ("whole_long", "123456789012345678901234567890.0"),
  ("tie", "1.00000000000000011102230246251565404236316680908203125"), ("tie_below", "1.00000000000000011102230246251565404236316680908203124"), ("tie_above", "1.00000000000000011102230246251565404236316680908203126"),
  ("tie_odd", "1.00000000000000033306690738754696212708950042724609375"), ("tie_odd_below", "1.00000000000000033306690738754696212708950042724609374"), ("tie_odd_above", "1.00000000000000033306690738754696212708950042724609376"),
  ("long_digits", "0.1000000000000000055511151231257827021181583404541015625"), ("long_digits_next", "0.1000000000000000055511151231257827021181583404541015624"),
  ("subnormal_min", "4.9e-324"), ("subnormal_edge", "2.2250738585072011e-308"), ("subnormal", "1e-310")]

/-- 1つのリテラルを、`auto`、`double`、`float`、`udouble`、`ufloat` の変数へ入れる検査 -/
def realCase (tag src : String) : List ExecCase :=
  let doubles := (bitsIn .double src).map fun b =>
    { name := s!"{tag}_auto", decls := bitDecls.take 1, body := [s!"auto a = {src};", "println(\"{bits_of_double(a)} {sizeof(a) as int}\");"], expect := [.exact s!"{b} 8" s!"`{src}` のビット列と大きさ"] }
  doubles.toList ++ [Float.FloatTy.double, .float, .udouble, .ufloat].filterMap fun t => (bitsIn t src).map fun b =>
    { name := s!"{tag}_{t.name}", decls := bitDecls.filter fun d => d.startsWith s!"{if t.fmt.width == 64 then "ulong" else "uint"} bits_of_{t.name}(",
      body := [s!"{t.name} a = {src};", "println(\"{bits_of_" ++ t.name ++ "(a)}\");"], expect := [.exact (toString b) s!"`{src}` で初期化した `{t.name}` のビット列"] }

def realCases : List ExecCase := reals.flatMap fun (tag, src) => realCase s!"real_{tag}" src

def randomReal (i seed : Nat) : List ExecCase :=
  match Gen.randoms seed 7 with
  | [a, b, c, d, e, f, g] =>
    let ds := (Nat.toDigits 10 (a * b * c)).take (d % 24 + 1)
    let dot := e % ds.length + 1
    let whole := String.ofList (ds.take dot)
    let frac := if dot < ds.length then "." ++ String.ofList (ds.drop dot) else ".0"
    -- 3つに1つは、`float` の範囲に収まる指数にする
    let span := if f % 3 == 0 then 30 else 280
    let k := g % (2 * span)
    let exp := if f % 4 == 1 then "" else if k < span then s!"e-{k + 1}" else s!"e{k - span}"
    let src := whole ++ frac ++ exp
    (realCase s!"random_real_{i}" src).filter fun c => !c.name.endsWith "_auto" && !c.name.endsWith "_udouble" && !c.name.endsWith "_ufloat"
  | _ => []

def randomReals (level : Gen.Level) (seed : Nat) : List ExecCase :=
  (List.range (match level with | .quick => 150 | .full => 1500)).flatMap fun (i : Nat) => randomReal i (seed * 1000033 + i * 6007)

/-! ## 小数のリテラルを書く場所 -/

def placedReals : List (String × String) := [("tenth", "0.1"), ("gap", "1_000.5e-3"), ("odd", "16777217.0"), ("large", "3.402_823E+38"), ("whole", "2e3")]

/-- 値を1つ書く場所（値は `x` に入れる） -/
def realSpots : List (String × List String × List String) := [
  ("assign", [], ["@T x = 1.0;", "x = @L;"]),
  ("argument", ["@T same@N(@T v) { return v; }"], ["@T x = same@N(@L);"]),
  ("returned", ["@T give@N() { return @L; }"], ["@T x = give@N();"]),
  ("method", ["struct Host@N { int w; }", "impl Host@N { @T take(@T v) { return v; } }"], ["Host@N h = Host@N{w: 1};", "@T x = h.take(@L);"]),
  ("field", ["struct Pair@N { int a; @T v; int b; }"], ["Pair@N p = Pair@N{a: 1, v: @L, b: 2};", "@T x = p.v;"]),
  ("field_assign", ["struct Slot@N { int a; @T v; int b; }"], ["Slot@N p;", "p.v = @L;", "@T x = p.v;"]),
  ("element", [], ["@T[3] a = [1.0, @L, 2.0];", "@T x = a[1];"]),
  ("element_first", [], ["@T[2] a = [@L, 2.0];", "@T x = a[0];"]),
  ("element_assign", [], ["@T[3] a = [1.0, 2.0, 3.0];", "a[1] = @L;", "@T x = a[1];"]),
  ("slice", [], ["@T[] a = [1.0, @L];", "@T x = a[1];"]),
  ("push", [], ["@T[] a = [];", "a.push(@L);", "@T x = a[0];"]),
  ("pointer", [], ["@T x = 1.0;", "@T* p = &x;", "*p = @L;"]),
  ("global", ["@T whole@N = @L;"], ["@T x = whole@N;"]),
  ("global_const", ["const @T FIXED@N = @L;"], ["@T x = FIXED@N;"]),
  ("global_array", ["@T[2] row@N = [1.0, @L];"], ["@T x = row@N[1];"]),
  ("local_const", [], ["const @T k = @L;", "@T x = k;"]),
  ("static_variable", ["@T kept@N() { static @T k = @L; return k; }"], ["@T x = kept@N();"]),
  ("default_argument", ["@T open@N(@T v = @L) { return v; }"], ["@T x = open@N();"]),
  ("ternary", [], ["bool c = true;", "@T x = c ? @L : @L;"]),
  ("match_value", [], ["int k = 3;", "@T x = match (k) { 1 => @L, _ => @L };"]),
  ("generic_explicit", ["<T> T keep(T v) { return v; }"], ["@T x = keep<@T>(@L);"]),
  ("generic_struct", ["struct Cell<T> { T v; }"], ["Cell<@T> c = Cell<@T>{v: @L};", "@T x = c.v;"]),
  ("payload", [], ["Option<@T> o = Option::Some(@L);", "@T x = o.unwrap_or(1.0);"]),
  ("parens", [], ["@T x = ((@L));"]),
  ("cast", [], ["@T x = @L as @T;"])]

def realPlaces : List ExecCase := [Float.FloatTy.double, .float].flatMap fun t => placedReals.flatMap fun (tag, src) =>
  match bitsIn t src with
  | none => []
  | some b =>
    let show_ := "println(\"{bits_of_" ++ t.name ++ "(x)}\");"
    let here := realSpots.map fun (spot, decls, body) =>
      let m := [("@L", src), ("@T", t.name), ("@N", s!"_{spot}_{t.name}_{tag}")]
      { name := s!"spot_{spot}_{t.name}_{tag}", decls := (bitDecls.filter fun d => (d.splitOn s!"bits_of_{t.name}(").length > 1) ++ decls.map (fill m), body := (body ++ [show_]).map (fill m), expect := [.exact (toString b) s!"`{src}` を書いた `{t.name}` のビット列"] }
    -- リテラルは、もう一方の変数の型で計算する
    let v := Float.ofRat t.fmt 3 1 false
    let back := (bitDecls.filter fun d => (d.splitOn s!"bits_of_{t.name}(").length > 1)
    let out (e : String) := "println(\"{bits_of_" ++ t.name ++ "(" ++ e ++ ")}\");"
    let mixed := [("sum", s!"v + {src}", Spec.Float.add t.fmt v b), ("rest", s!"{src} - v", Spec.Float.sub t.fmt b v), ("product", s!"v * {src}", Spec.Float.mul t.fmt v b), ("quotient", s!"v / {src}", Spec.Float.div t.fmt v b), ("negated", s!"-{src}", Spec.Float.neg t.fmt b)].filterMap fun (op, e, r) =>
      if r == Float.infBits t.fmt false || r == Float.infBits t.fmt true then none
      else some { name := s!"mixed_{op}_{t.name}_{tag}", decls := back, body := [s!"{t.name} v = 3.0;", s!"{t.name} x = {e};", out "x"], expect := [.exact (toString r) s!"`{e}` の `{t.name}` のビット列（`v` は `3.0`）"] }
    let same := [{ name := s!"mixed_same_{t.name}_{tag}", body := [s!"{t.name} v = {src};", "println(\"{v == " ++ src ++ "} {v < " ++ src ++ "} {" ++ src ++ " >= v}\");"], expect := [.exact "true false true" s!"同じ値の `{t.name}` の変数と `{src}` の比較"] }]
    here ++ mixed ++ same

#guard reals.all fun (_, src) => match Literal.read src with | some (.real _ _) => true | _ => false
#guard bitsIn .double "9007199254740993.0" == bitsIn .double "9007199254740992.0"
#guard bitsIn .double "1.00000000000000011102230246251565404236316680908203126" == some 0x3FF0000000000001

end CmVerify.Items.Cm.Lit01
