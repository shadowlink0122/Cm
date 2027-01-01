import CmVerify.Item

/-!
# CM-CONV-06 への追加: 型を書かない場所のリテラルの型

`docs/architecture/types/inference.md` は、型を書かない変数（`auto`、`var`）が、初期化子の型をそのまま採ると定めている。
整数リテラルの型は、次のとおりである。

- `int` の範囲に収まれば `int`、超えれば `long`
- 16進数、2進数、8進数で `long` の最大値も超えれば `ulong`

検査の名前は `infer_<場所>_<リテラル>` で、値、型の大きさ、符号の有無（`x - x - 1` が `-1` になるか）を1行で出力する。
初期化子の無い `auto` の宣言がコンパイルエラーになること（`reject_auto_`）も確かめる。

元の `CM-CONV-06` は、型を書いた場所へのリテラルの変換だけを確かめている。
-/

namespace CmVerify.Items.Cm.Conv06Infer

/-- リテラル（名前、書き方、出力の行） -/
structure Lit where
  name : String
  text : String
  line : String
  /-- 変数 `x` から、出力の行を作る式 -/
  probe : String := "{x} {sizeof(x)} {x - x - 1}"

/-- `int` か `long` の整数リテラル -/
def signedLit (name text : String) (value size : Nat) : Lit := { name, text, line := s!"{value} {size} -1" }

/-- `ulong` の整数リテラル（`2` で割った値で、符号なしの除算になることも確かめる） -/
def unsignedLit (name text : String) (value : Nat) : Lit :=
  { name, text, line := s!"{value} 8 {value / 2}", probe := "{x} {sizeof(x)} {x / 2}" }

/-- `0` か `1` を `n` 個並べた文字列 -/
def digits (d : Char) (n : Nat) : String := String.ofList (List.replicate n d)

def lits : List Lit := [
  signedLit "dec_one" "1" 1 4,
  signedLit "dec_int_max" "2147483647" (2 ^ 31 - 1) 4,
  signedLit "dec_above_int" "2147483648" (2 ^ 31) 8,
  signedLit "dec_uint_max" "4294967295" (2 ^ 32 - 1) 8,
  signedLit "dec_above_uint" "4294967296" (2 ^ 32) 8,
  signedLit "dec_long_max" "9223372036854775807" (2 ^ 63 - 1) 8,
  signedLit "hex_int_max" "0x7FFFFFFF" (2 ^ 31 - 1) 4,
  signedLit "hex_above_int" "0x80000000" (2 ^ 31) 8,
  signedLit "hex_uint_max" "0xFFFFFFFF" (2 ^ 32 - 1) 8,
  signedLit "hex_above_uint" "0x100000000" (2 ^ 32) 8,
  signedLit "hex_long_max" "0x7FFFFFFFFFFFFFFF" (2 ^ 63 - 1) 8,
  unsignedLit "hex_above_long" "0x8000000000000000" (2 ^ 63),
  unsignedLit "hex_ulong_max" "0xFFFFFFFFFFFFFFFF" (2 ^ 64 - 1),
  signedLit "bin_int_max" ("0b" ++ digits '1' 31) (2 ^ 31 - 1) 4,
  signedLit "bin_above_int" ("0b1" ++ digits '0' 31) (2 ^ 31) 8,
  signedLit "bin_long_max" ("0b" ++ digits '1' 63) (2 ^ 63 - 1) 8,
  unsignedLit "bin_above_long" ("0b1" ++ digits '0' 63) (2 ^ 63),
  unsignedLit "bin_ulong_max" ("0b" ++ digits '1' 64) (2 ^ 64 - 1),
  signedLit "oct_int_max" "0o17777777777" (2 ^ 31 - 1) 4,
  signedLit "oct_above_int" "0o20000000000" (2 ^ 31) 8,
  signedLit "oct_long_max" "0o777777777777777777777" (2 ^ 63 - 1) 8,
  unsignedLit "oct_above_long" "0o1000000000000000000000" (2 ^ 63),
  unsignedLit "oct_ulong_max" "0o1777777777777777777777" (2 ^ 64 - 1),
  { name := "double", text := "0.1", line := "0.1 8 0.025", probe := "{x} {sizeof(x)} {x / 4}" },
  { name := "char", text := "'a'", line := "a 1 97", probe := "{x} {sizeof(x)} {x as int}" },
  { name := "bool", text := "true", line := "true 1 false", probe := "{x} {sizeof(x)} {!x}" } ]

-- 2進数と8進数の書き方が、同じ値の10進数と合っている
#guard (digits '1' 31).length == 31
#guard (8 ^ 21 : Nat) == 2 ^ 63 && (2 * 8 ^ 21 : Nat) == 2 ^ 64 && (2 * 8 ^ 10 : Nat) == 2 ^ 31

/-- 型を書かずにリテラルを使う場所（`@L` はリテラル、`@S` は変数 `x` を出力する文） -/
structure Place where
  name : String
  body : List String
  decls : List String := []

def places : List Place := [
  { name := "auto", body := ["auto x = @L;", "@S"] },
  { name := "var", body := ["var x = @L;", "@S"] },
  { name := "const_auto", body := ["const auto x = @L;", "@S"] },
  { name := "paren", body := ["auto x = (@L);", "@S"] },
  { name := "copy", body := ["auto first = @L;", "auto x = first;", "@S"] },
  { name := "list", body := ["auto xs = [@L, @L];", "auto x = xs[1];", "@S"] },
  { name := "lambda", body := ["auto f = () => @L;", "auto x = f();", "@S"] },
  { name := "lambda_block", body := ["auto f = () => { return @L; };", "auto x = f();", "@S"] },
  { name := "for_start", body := ["for (auto x = @L; ; ) {", "    @S", "    break;", "}"] },
  { name := "branch", body := ["bool yes = true;", "auto x = yes ? @L : @L;", "@S"] },
  { name := "arm", body := ["int n = 1;", "auto x = match (n) { 1 => @L, _ => @L, };", "@S"] },
  { name := "typeof", body := ["typeof(@L) x = @L;", "@S"] },
  { name := "generic", body := ["auto x = same_of(@L);", "@S"], decls := ["<T> T same_of(T x) { return x; }"] } ]

def Place.build (p : Place) (l : Lit) : ExecCase :=
  { name := s!"infer_{p.name}_{l.name}"
    decls := p.decls
    body := p.body.map fun b => (b.replace "@L" l.text).replace "@S" s!"println(\"{l.probe}\");"
    expect := [.exact l.line s!"{l.text} の型（値、大きさ、演算の結果）"] }

/-- 変数に入れずに、リテラルを直接書いた式（整数だけ） -/
def directCase (l : Lit) : ExecCase :=
  let parts := l.line.splitOn " "
  { name := s!"infer_direct_{l.name}"
    body := [s!"println({l.text});", s!"println(\"\{{l.text}} \{sizeof({l.text})}\");"]
    expect := [.exact parts[0]! "println の引数に直接書いた値", .exact s!"{parts[0]!} {parts[1]!}" "補間に直接書いた値と、型の大きさ"] }

def accepted : List ExecCase :=
  places.flatMap (fun p => lits.map p.build) ++ (lits.filter fun l => !["double", "char", "bool"].contains l.name).map directCase

/-- 初期化子の無い `auto` の宣言 -/
def missing : List (String × List String × List String) := [
  ("local", [], ["auto x;", "x = 5;", "println(\"{x}\");"]),
  ("unused", [], ["auto x;", "println(\"end\");"]),
  ("var", [], ["var x;", "x = 5;", "println(\"{x}\");"]),
  ("const", [], ["const auto x;", "println(\"end\");"]),
  ("for_start", [], ["for (auto i; i < 3; i++) {", "    println(\"{i}\");", "}"]),
  ("block", [], ["if (true) {", "    auto x;", "    x = 5;", "    println(\"{x}\");", "}"]),
  ("lambda", [], ["auto f = (int k) => {", "    auto x;", "    x = k;", "    return x;", "};", "println(\"{f(1)}\");"]),
  ("function", ["int run(int k) { auto x; x = k; return x; }"], ["println(\"{run(1)}\");"]),
  ("method", ["struct Holder { int n; }", "impl Holder { int run() { auto x; x = self.n; return x; } }"], ["Holder h = Holder{n: 1};", "println(\"{h.run()}\");"]) ]

def refused : List ExecCase := missing.map fun (n, ds, b) =>
  { name := s!"reject_auto_{n}", decls := ds, body := b, expect := [], ending := .reject ["error: ", " --> "] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  (List.range 3).map (fun k => { name := s!"infer-{k}", cases := (accepted.drop (k * 121)).take 121 }) ++
  [{ name := "infer-reject", cases := refused }]

def item : Item := { id := "CM-CONV-06", minCases := 370, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0
#guard ((accepted ++ refused).map (·.name)).eraseDups.length == (accepted ++ refused).length

end CmVerify.Items.Cm.Conv06Infer
