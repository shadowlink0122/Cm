import CmVerify.Item
import CmVerify.Spec.Literal

/-!
# CM-LIT-01 の、整数のリテラルの書き方と型

- `plain_`: 型の決まっていない所（`auto` の変数）に書いた整数の、値と型
- `typed_`: 整数の型ごとに、最小値から最大値までの境の値を、4つの基数で書く
- `small_`: 配列の大きさ、添字、範囲など、整数の定数を書く場所
- `random_`: 疑似乱数で選んだ値と書き方

値と型は、書いた文字の並びを `Spec/Literal.lean` で読んで求める。
-/

namespace CmVerify.Items.Cm.Lit01

open CmVerify.Spec

/-- 書き方 -/
structure Style where
  /-- 接頭辞と16進の数字を大文字にする -/
  upper : Bool := false
  /-- 後ろから何個ごとに `_` を入れるか（`0` なら入れない） -/
  gap : Nat := 0
  /-- 前に付ける `0` の個数 -/
  zeros : Nat := 0
  deriving Inhabited

def radixName : Nat → String
  | 16 => "hex"
  | 8 => "oct"
  | 2 => "bin"
  | _ => "dec"

/-- 整数を、基数と書き方のとおりに書く -/
def write (radix : Nat) (s : Style) (v : Nat) : String :=
  let ds := List.replicate s.zeros '0' ++ Nat.toDigits radix v
  let ds := if s.upper then ds.map Char.toUpper else ds
  let marked := ds.zipIdx.flatMap fun (c, i) => if s.gap > 0 && i > 0 && (ds.length - i) % s.gap == 0 then ['_', c] else [c]
  let pre := match radix with | 16 => "0x" | 8 => "0o" | 2 => "0b" | _ => ""
  (if s.upper then pre.toUpper else pre) ++ String.ofList marked

/-- 型の名前（検査の名前に使う、符号を付けない数） -/
def styles : List (String × Nat × Style) := [
  ("dec", 10, {}), ("dec_gap", 10, { gap := 3 }), ("dec_zeros", 10, { zeros := 2, gap := 1 }),
  ("hex", 16, {}), ("hex_upper", 16, { upper := true }), ("hex_gap", 16, { gap := 4 }), ("hex_zeros", 16, { upper := true, gap := 1, zeros := 3 }),
  ("bin", 2, {}), ("bin_gap", 2, { upper := true, gap := 4 }),
  ("oct", 8, {}), ("oct_gap", 8, { upper := true, gap := 3, zeros := 1 })]

/-- 型の境と、桁の変わる所の値 -/
def edges : List Nat := [0, 1, 2, 7, 8, 9, 10, 15, 16, 63, 64, 99, 100, 127, 128, 255, 256, 1000, 32767, 32768, 65535, 65536, 1000000,
  2 ^ 31 - 2, 2 ^ 31 - 1, 2 ^ 31, 2 ^ 31 + 1, 3000000000, 2 ^ 32 - 1, 2 ^ 32, 2 ^ 32 + 1, 2 ^ 40, 2 ^ 53, 2 ^ 53 + 1, 2 ^ 62, 2 ^ 63 - 2, 2 ^ 63 - 1, 2 ^ 63, 2 ^ 63 + 1, 2 ^ 64 - 2, 2 ^ 64 - 1]

/-- 型の決まっていない所に書いた整数の、値、大きさ、`0` から `1` を引いた値（符号の有無で変わる） -/
def plainCase (name src : String) : List ExecCase :=
  match Literal.read src with
  | some (.int radix v) =>
    match Literal.intTy radix v with
    | some t =>
      let below := if t.signed then "-1" else toString t.maxVal
      [{ name, body := [s!"auto a = {src};", "println(\"{a} {sizeof(a) as int} {a - a - 1}\");"], expect := [.exact s!"{v} {t.width / 8} {below}" s!"`{src}` の値と型"] }]
    | none => []
  | _ => []

def plainCases : List ExecCase := edges.flatMap fun v => styles.flatMap fun (tag, radix, s) => plainCase s!"plain_{tag}_{v}" (write radix s v)

/-- 整数の型ごとの、境の値 -/
def typedCases : List ExecCase :=
  (IntTy.arith ++ IntTy.sized).flatMap fun t =>
    let vs := [(0 : Int), 1, t.maxVal - 1, t.maxVal] ++ (if t.signed then [-1, t.minVal + 1, t.minVal] else [])
    [("dec", 10, ({ gap := 3 } : Style)), ("hex", 16, { upper := true, gap := 2 }), ("bin", 2, { gap := 8 }), ("oct", 8, {})].flatMap fun (tag, radix, s) =>
      vs.zipIdx.map fun (v, i) =>
        let src := (if v < 0 then "-" else "") ++ write radix s v.natAbs
        { name := s!"typed_{t.name}_{tag}_{i}", body := [s!"{t.name} a = {src};", "println(\"{a}\");"], expect := [.exact (toString v) s!"`{src}` で初期化した `{t.name}` の値"] }

/-! ## 整数の定数を書く場所 -/

/-- 目印（`@L` はリテラル、`@T` は型の名前、`@N` は検査ごとに違う名前）を置き換える -/
def fill (marks : List (String × String)) (s : String) : String := marks.foldl (fun s (m, v) => s.replace m v) s

/-- `3` の、いろいろな書き方 -/
def threes : List (String × String) := [("dec", "3"), ("zeros", "03"), ("gap", "0_3"), ("hex", "0x3"), ("bin", "0B11"), ("oct", "0o3")]

/-- 場所の名前、文、出力 -/
def smallSpots : List (String × List String × String) := [
  ("size", ["int[@L] a;", "println(\"{a.len()} {sizeof(a) as int}\");"], "3 12"),
  ("index", ["int[5] a = [10, 11, 12, 13, 14];", "a[@L] += 100;", "println(\"{a[2]} {a[@L]} {a[4]}\");"], "12 113 14"),
  ("range", ["int[5] a = [10, 11, 12, 13, 14];", "int[] b = a[1:@L];", "println(\"{b.len()} {b[0]} {b[1]}\");"], "2 11 12"),
  ("shift", ["int v = 5;", "println(\"{v << @L} {160 >> @L}\");"], "40 20"),
  ("text", ["string s = \"abcdef\";", "println(\"{s[@L]} {s[@L:]}\");"], "d def"),
  ("loop", ["int sum = 0;", "for (int i = 0; i < @L; i++) { sum += @L; }", "println(\"{sum}\");"], "9"),
  ("cases", ["int v = 3;", "switch (v) { case (1 | @L) { println(\"hit\"); } else { println(\"miss\"); } }"], "hit"),
  ("between", ["int v = 2;", "match (v) { 1...@L => { println(\"in\"); }, _ => { println(\"out\"); } }"], "in"),
  ("size_expr", ["int[@L + 1] a = [1, 2, 3, 4];", "println(\"{a.len()} {a[@L]}\");"], "4 4"),
  ("write", ["int[][] a = [[1, 2], [3, 4, 5, 6]];", "println(\"{a[1][@L]} {a[1].len() - @L}\");"], "6 1")]

def smallCases : List ExecCase := smallSpots.flatMap fun (tag, body, out) => threes.map fun (style, src) =>
  { name := s!"small_{tag}_{style}", body := body.map (fill [("@L", src)]), expect := [.exact out s!"`3` を `{src}` と書いた値"] }

/-! ## 疑似乱数 -/

def randomCase (i seed : Nat) : List ExecCase :=
  match Gen.randoms seed 7 with
  | [a, b, c, d, e, f, g] =>
    let radix := [10, 16, 2, 8].getD (a % 4) 10
    -- どの桁数の値も、同じくらい選ばれるようにする
    let v := (b * 2 ^ 32 + c) % 2 ^ (d % 64 + 1)
    plainCase s!"random_{i}_{radixName radix}" (write radix { upper := e % 2 == 0, gap := f % 6, zeros := g % 3 } v)
  | _ => []

def randomCases (level : Gen.Level) (seed : Nat) : List ExecCase :=
  (List.range (match level with | .quick => 200 | .full => 2000)).flatMap fun (i : Nat) => randomCase i (seed * 1000003 + i * 7919)

#guard write 10 { gap := 3 } 1234567 == "1_234_567"
#guard write 16 { upper := true, gap := 2 } 0xBEEF == "0XBE_EF"
#guard (styles.all fun (_, radix, s) => edges.all fun v => Literal.read (write radix s v) == some (.int radix v))
#guard threes.all fun (_, src) => match Literal.read src with | some (.int _ v) => v == 3 | _ => false

end CmVerify.Items.Cm.Lit01
