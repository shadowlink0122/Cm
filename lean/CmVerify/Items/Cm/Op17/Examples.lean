import CmVerify.Items.Cm.Op17.Uses

/-!
# CM-OP-17 の、部分ビットを使うプログラムの例

- `example_tutorial`: `docs/tutorials/ja/basics/operators.md` の「ビットスライス」の例
- 残りは、1つの整数に詰めたフィールドの読み書きと、ビットの並べ替えの、よくある書き方である
-/

namespace CmVerify.Items.Cm.Op17

open CmVerify.Gen

/-- 1つの宣言の行を、1つの文字列にする（同じ文字列の宣言は、1つのプログラムに1回だけ書かれる） -/
def declaration (ls : List String) : String := "\n".intercalate ls

/-- 例の検査 -/
def exampleCases : List ExecCase := [
  { name := "example_tutorial"
    body := ["uint x = 0xABCD;", "uint hi = (x[15:8]) as uint;", "x[3:0] = 0;", "println(\"{hi} {x}\");"]
    expect := lines ["171 43968"] },
  { name := "example_color"
    decls := [declaration ["ushort pack565(int r, int g, int b) {", "    ushort c = 0;", "    c[15:11] = r;", "    c[10:5] = g;", "    c[4:0] = b;", "    return c;", "}"]]
    body := ["ushort c = pack565(31, 42, 7);", "println(\"{c} {c[15:11]} {c[10:5]} {c[4:0]}\");", "c[10:5] = 21;", "println(\"{c} {c[15:11]} {c[10:5]} {c[4:0]}\");"]
    expect := lines ["64839 31 42 7", "64167 31 21 7"] },
  { name := "example_address"
    body := ["uint addr = 0xC0A8012A;", "println(\"{addr[31:24]}.{addr[23:16]}.{addr[15:8]}.{addr[7:0]}\");", "addr[7:0] = 1;",
      "println(\"{addr[31 -: 8]}.{addr[23 -: 8]}.{addr[15 -: 8]}.{addr[7 -: 8]}\");"]
    expect := lines ["192.168.1.42", "192.168.1.1"] },
  { name := "example_date"
    decls := ["struct Packed { uint bits; }",
      declaration ["impl Packed {", "    void put(int year, int month, int day) { self.bits[20:9] = year; self.bits[8:5] = month; self.bits[4:0] = day; }", "    int year() { return self.bits[20:9]; }", "    int month() { return self.bits[8:5]; }", "    int day() { return self.bits[4:0]; }", "}"]]
    body := ["Packed d = Packed{bits: 0xFFFFFFFF};", "d.put(2026, 12, 31);", "println(\"{d.year()} {d.month()} {d.day()} {d.bits[31:21]}\");"]
    expect := lines ["2026 12 31 2047"] },
  { name := "example_float_fields"
    body := ["uint pi = 0x40490FDB;", "int exponent = pi[30:23];", "exponent -= 127;", "println(\"{pi[31:31]} {exponent} {pi[22:0]}\");"]
    expect := lines ["0 1 4788187"] },
  { name := "example_reverse_bits"
    decls := [declaration ["uint reversed(uint x) {", "    uint r = 0;", "    for (int i = 0; i < 32; i++) {", "        uint one = x[i +: 1];", "        r[31 - i +: 1] = one;", "    }", "    return r;", "}"]]
    body := ["println(\"{reversed(0x12345678)} {reversed(1)} {reversed(reversed(0xDEADBEEF))}\");"]
    expect := lines ["510274632 2147483648 3735928559"] },
  { name := "example_swap_bytes"
    decls := [declaration ["ulong swapped(ulong x) {", "    ulong r = 0;", "    for (int i = 0; i < 8; i++) {", "        uint one = x[i * 8 +: 8];", "        r[63 - i * 8 -: 8] = one;", "    }", "    return r;", "}"]]
    body := ["println(\"{swapped(0x0102030405060708)} {swapped(swapped(0xFEDCBA9876543210))}\");"]
    expect := lines ["578437695752307201 18364758544493064720"] },
  { name := "example_count_ones"
    decls := [declaration ["int ones(ulong x) {", "    int n = 0;", "    for (int i = 0; i < 64; i++) {", "        if (x[i +: 1] == 1) { n++; }", "    }", "    return n;", "}"]]
    body := ["println(\"{ones(0)} {ones(0xFFFFFFFFFFFFFFFF)} {ones(0x8000000000000001)} {ones(0x5555555555555555)}\");"]
    expect := lines ["0 64 2 32"] },
  { name := "example_hex_digits"
    decls := [declaration ["string hex8(uint x) {", "    string digits = \"0123456789ABCDEF\";", "    string s = \"\";", "    for (int i = 31; i > 0; i -= 4) {", "        int d = x[i -: 4];", "        s = s + digits.substring(d, d + 1);", "    }", "    return s;", "}"]]
    body := ["println(\"{hex8(0xDEADBEEF)} {hex8(0x1A)}\");"]
    expect := lines ["DEADBEEF 0000001A"] },
  { name := "example_flags"
    decls := ["struct Status { ushort raw; }",
      declaration ["impl Status {", "    self() { self.raw = 0; }", "    void set(int flag, bool on) { self.raw[flag +: 1] = on ? 1 : 0; }", "    bool has(int flag) { return self.raw[flag +: 1] == 1; }", "}"]]
    body := ["Status s;", "s.set(0, true);", "s.set(9, true);", "s.set(15, true);", "s.set(9, false);", "println(\"{s.raw} {s.has(0)} {s.has(9)} {s.has(15)}\");"]
    expect := lines ["32769 true false true"] },
  { name := "example_shift_register"
    decls := [declaration ["uint next(uint state) {", "    uint a = state[15:15];", "    uint b = state[13:13];", "    uint c = state[12:12];", "    uint d = state[10:10];", "    uint low = state[14:0];", "    uint r = 0;", "    r[15:1] = low;", "    r[0:0] = a ^ b ^ c ^ d;", "    return r;", "}"]]
    body := ["uint s = 0xACE1;", "for (int i = 0; i < 5; i++) { s = next(s); }", "println(\"{s}\");"]
    expect := lines [toString (Nat.repeat (fun s => (s * 2) % 65536 + (s / 2 ^ 15 + s / 2 ^ 13 + s / 2 ^ 12 + s / 2 ^ 10) % 2) 5 0xACE1)] } ]

#guard (31 : Nat) * 2 ^ 11 + 42 * 2 ^ 5 + 7 == 64839 && (31 : Nat) * 2 ^ 11 + 21 * 2 ^ 5 + 7 == 64167
#guard (0x40490FDB : Nat) % 2 ^ 23 == 4788187 && (0x40490FDB : Nat) / 2 ^ 23 == 128
#guard (0x0807060504030201 : Nat) == 578437695752307201 && (0xFEDCBA9876543210 : Nat) == 18364758544493064720 && (0x1E6A2C48 : Nat) == 510274632

end CmVerify.Items.Cm.Op17
