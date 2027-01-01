import CmVerify.Items.Cm.Lit01.Forms

/-!
# CM-LIT-01 の、整数のリテラルを書く場所

`int`、`long`、`ulong` になるリテラルを、値を使う場所のそれぞれに書く。
変数の型は、リテラルの型と同じにする（型の違う場所の変換は、`CM-CONV-06` が確かめる）。
-/

namespace CmVerify.Items.Cm.Lit01

open CmVerify.Spec

/-- 型ごとのリテラル -/
def placed : List (String × String) := [
  ("dec_int", "1_234_567"), ("hex_int", "0x7FFF_FFFF"), ("bin_int", "0b1010_0101"), ("oct_int", "0O17"),
  ("dec_long", "2_147_483_648"), ("dec_long_max", "9223372036854775807"), ("hex_long", "0x8000_0000"), ("hex_long_ones", "0xFFFFFFFF"), ("bin_long", "0b1" ++ String.ofList (List.replicate 33 '0')), ("oct_long", "0o7_777_777_777_777"),
  ("hex_ulong", "0x8000_0000_0000_0000"), ("hex_ulong_ones", "0XFFFFFFFFFFFFFFFF"), ("bin_ulong", "0b" ++ String.ofList (List.replicate 64 '1')), ("oct_ulong", "0o1777777777777777777777")]

/-- 値を1つ書く場所（名前、宣言、文。値は `x` に入れる） -/
def spots : List (String × List String × List String) := [
  ("init", [], ["@T x = @L;"]),
  ("assign", [], ["@T x = 1;", "x = @L;"]),
  ("argument", ["@T same@N(@T v) { return v; }"], ["@T x = same@N(@L);"]),
  ("second", ["@T second@N(int a, @T v, int b) { return a < b ? v : 0; }"], ["@T x = second@N(1, @L, 2);"]),
  ("returned", ["@T give@N() { return @L; }"], ["@T x = give@N();"]),
  ("method", ["struct Host@N { int w; }", "impl Host@N { @T take(@T v) { return v; } }"], ["Host@N h = Host@N{w: 1};", "@T x = h.take(@L);"]),
  ("static_method", ["struct Shop@N { int w; }", "impl Shop@N { static @T take(@T v) { return v; } }"], ["@T x = Shop@N::take(@L);"]),
  ("constructor", ["struct Made@N { @T v; }", "impl Made@N { self(@T v) { self.v = v; } }"], ["Made@N m = Made@N(@L);", "@T x = m.v;"]),
  ("field", ["struct Pair@N { int a; @T v; int b; }"], ["Pair@N p = Pair@N{a: 1, v: @L, b: 2};", "@T x = p.v;"]),
  ("field_assign", ["struct Slot@N { int a; @T v; int b; }"], ["Slot@N p;", "p.v = @L;", "@T x = p.a + p.b == 0 ? p.v : 0;"]),
  ("element", [], ["@T[3] a = [1, @L, 2];", "@T x = a[1];"]),
  ("element_first", [], ["@T[2] a = [@L, 2];", "@T x = a[0];"]),
  ("element_assign", [], ["@T[3] a = [1, 2, 3];", "a[1] = @L;", "@T x = a[0] + a[2] == 4 ? a[1] : 0;"]),
  ("slice", [], ["@T[] a = [1, @L];", "@T x = a[1];"]),
  ("push", [], ["@T[] a = [];", "a.push(@L);", "@T x = a[0];"]),
  ("pointer", [], ["@T x = 1;", "@T* p = &x;", "*p = @L;"]),
  ("global", ["@T whole@N = @L;"], ["@T x = whole@N;"]),
  ("global_const", ["const @T FIXED@N = @L;"], ["@T x = FIXED@N;"]),
  ("global_array", ["@T[2] row@N = [1, @L];"], ["@T x = row@N[1];"]),
  ("local_const", [], ["const @T k = @L;", "@T x = k;"]),
  ("static_variable", ["@T kept@N() { static @T k = @L; return k; }"], ["@T x = kept@N();"]),
  ("default_argument", ["@T open@N(@T v = @L) { return v; }"], ["@T x = open@N();"]),
  ("ternary", [], ["bool c = true;", "@T x = c ? @L : @L;"]),
  ("match_value", [], ["int k = 3;", "@T x = match (k) { 1 => 0, _ => @L };"]),
  ("lambda", [], ["auto f = (int k) => @L;", "@T x = f(1);"]),
  ("generic", ["<T> T keep(T v) { return v; }"], ["@T x = keep(@L);"]),
  ("generic_explicit", ["<T> T keep(T v) { return v; }"], ["@T x = keep<@T>(@L);"]),
  ("generic_struct", ["struct Cell<T> { T v; }"], ["Cell<@T> c = Cell<@T>{v: @L};", "@T x = c.v;"]),
  ("payload", [], ["Option<@T> o = Option::Some(@L);", "@T x = o.unwrap_or(0);"]),
  ("parens", [], ["@T x = ((@L));"]),
  ("cast", [], ["@T x = @L as @T;"])]

/-- 値をそのまま使う式（名前と、式。`v` は、リテラルと同じ値の変数） -/
def exprs : List (String × String) := [
  ("hole", "@L"), ("less", "v < @L"), ("same", "v == @L"), ("differs", "@L != v"), ("half", "@L / 2"), ("rest", "@L % 10"), ("difference", "v - @L"), ("quotient", "v / @L"), ("mask", "v & @L"), ("flip", "v ^ @L"),
  ("shifted", "@L >> 4"), ("negated", "-@L"), ("inverted", "~@L"), ("low", "@L as utiny"), ("high", "(@L >> 24) as int"), ("positive", "@L > 0"), ("narrow", "@L as int"), ("wide", "@L as ulong")]

/-- 式の値（`t` はリテラルの型、`v` は値） -/
def valueOf (t : IntTy) (v : Nat) : String → Option String :=
  let a : BitVec t.width := BitVec.ofNat t.width v
  let two (o : BinOp) (b : Nat) : Option String := let r := Spec.Int.binop o t.signed a (BitVec.ofNat t.width b); if r.panic then none else some (toString (if t.signed then r.val.toInt else Int.ofNat r.val.toNat))
  let cast (u : IntTy) : String := let r := Spec.Int.cast t.signed u.width a; toString (if u.signed then r.toInt else Int.ofNat r.toNat)
  fun
  | "hole" => some (toString v)
  | "less" | "differs" => some "false"
  | "same" | "positive" => some "true"
  | "half" => two .div 2
  | "rest" => two .mod 10
  | "difference" => two .sub v
  | "quotient" => two .div v
  | "mask" => two .band v
  | "flip" => two .bxor v
  | "shifted" => two .shr 4
  | "negated" => let r := BitVec.neg a; some (toString (if t.signed then r.toInt else Int.ofNat r.toNat))
  | "inverted" => let r := ~~~a; some (toString (if t.signed then r.toInt else Int.ofNat r.toNat))
  | "low" => some (cast .utiny)
  | "high" => let r := (Spec.Int.binop .shr t.signed a (BitVec.ofNat t.width 24)).val; some (toString (Spec.Int.cast t.signed 32 r).toInt)
  | "narrow" => some (cast .int)
  | "wide" => some (cast .ulong)
  | _ => none

def placeCases : List ExecCase := placed.flatMap fun (tag, src) =>
  match Literal.read src with
  | some (.int radix v) =>
    match Literal.intTy radix v with
    | none => []
    | some t =>
      let marks (n : String) := [("@L", src), ("@T", t.name), ("@N", n)]
      let here := spots.map fun (spot, decls, body) =>
        let m := marks s!"_{spot}_{tag}"
        { name := s!"place_{spot}_{tag}", decls := decls.map (fill m), body := (body ++ ["println(\"{x}\");"]).map (fill m), expect := [.exact (toString v) s!"`{src}` を書いた値"] }
      let inside := exprs.filterMap fun (name, e) => (valueOf t v name).map fun out =>
        { name := s!"expr_{name}_{tag}", body := [s!"{t.name} v = {src};", "println(\"{" ++ fill (marks "") e ++ "}\");"], expect := [.exact out s!"`{fill (marks "") e}` の値（`v` は同じ値の `{t.name}`）"] }
      let hits := [
        ("switch", ["switch (v) { case (@L) { println(\"hit\"); } else { println(\"miss\"); } }"]),
        ("match", ["match (v) { @L => { println(\"hit\"); }, _ => { println(\"miss\"); } }"]),
        ("range", ["match (v) { 1...@L => { println(\"hit\"); }, _ => { println(\"miss\"); } }"]),
        ("condition", ["if (v >= @L) { println(\"hit\"); } else { println(\"miss\"); }"]),
        ("direct", ["println(@L);"])].map fun (spot, body) =>
        { name := s!"place_{spot}_{tag}", body := s!"{t.name} v = {src};" :: body.map (fill (marks "")), expect := [.exact (if spot == "direct" then toString v else "hit") s!"`{src}` を書いた結果"] }
      here ++ inside ++ hits
  | _ => []

#guard placed.length * (spots.length + exprs.length + 5) == placeCases.length

end CmVerify.Items.Cm.Lit01
