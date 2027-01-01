import CmVerify.Items.Cm.Op17.Uses

/-!
# CM-OP-17 の、部分ビットの演算と、部分ビットへの複合代入

- `operand_<演算>_<型>`: 4ビットの部分ビットと整数の演算の値を、前後にフィールドのある構造体のフィールドへ入れて、前後のフィールドが変わらないことも確かめる
- `wrap_<演算>_<型>`: 4ビットに収まらない演算の値が、4ビットで折り返す
  - 部分ビットの型は `bit[w]` で、`bit[w]` と整数の演算の結果の型は `bit[w]` である（`docs/tutorials/ja/compiler/sv/types.md`）
- `operand_right_<演算>`、`operand_two_<演算>`: 部分ビットを、右の被演算子と、両方の被演算子にする
- `operand_to_<行き先>`: 演算の値の行き先を変える
- `value_<使い方>`: 部分ビットの式を、型を推論する位置や、別の部分ビットへの代入に使う
- `compound_<演算>_<型>`: 部分ビットへ複合代入する（書く値は、下位4ビットだけが使われるので、折り返しの規則によらない）
- `effect_<場所>`: 部分ビットの読み書きの中の関数の呼び出しが、1回だけである
-/

namespace CmVerify.Items.Cm.Op17

open CmVerify.Gen
open CmVerify.Spec

/-- 演算の名前、記号、4ビットの値の計算 -/
def ops : List (String × String × (BitVec 4 → BitVec 4 → BitVec 4)) := [
  ("add", "+", (· + ·)), ("sub", "-", (· - ·)), ("mul", "*", (· * ·)), ("div", "/", BitVec.udiv), ("mod", "%", BitVec.umod),
  ("and", "&", (· &&& ·)), ("or", "|", (· ||| ·)), ("xor", "^", (· ^^^ ·)), ("shl", "<<", fun a b => a <<< b.toNat), ("shr", ">>", fun a b => a >>> b.toNat) ]

/-- 4ビットに収まる演算の、右の被演算子（左は `4`） -/
def fits : String → Nat
  | "and" | "xor" => 6
  | "shl" | "shr" => 1
  | _ => 3

/-- 4ビットに収まらない演算の、右の被演算子（左は `11`） -/
def wraps : List (String × Nat) := [("add", 9), ("sub", 12), ("mul", 3), ("shl", 2)]

/-- 4ビットの演算の値 -/
def opValue (op : String) (a b : Nat) : Nat :=
  ((ops.lookup op).map fun (_, f) => (f (BitVec.ofNat 4 a) (BitVec.ofNat 4 b)).toNat).getD 0

/-- 演算の記号 -/
def symbol (op : String) : String := ((ops.lookup op).map (·.1)).getD ""

/-- 演算の値を、前後にフィールドのある構造体のフィールドへ入れる検査 -/
def fieldCase (name text : String) (t : IntTy) (value : Nat) : ExecCase :=
  let ty := t.name
  let (x, _) := placeValues t
  { name, decls := [trio ty]
    body := [s!"{ty} x = {x};", s!"Trio_{ty} p = {trioValue ty "0"};", s!"p.value = {text};", valuesLine ["p.before", "p.value", "p.after"], valuesLine ["x"]]
    expect := [.exact s!"17 {value} 23" text, .exact (toString x) "もとの変数"] }

/-- 演算の検査（型ごと） -/
def operandCases (t : IntTy) : List ExecCase :=
  (ops.map fun (op, sym, _) => fieldCase s!"operand_{op}_{t.name}" s!"x[7:4] {sym} {fits op}" t (opValue op 4 (fits op))) ++
  (wraps.map fun (op, k) => fieldCase s!"wrap_{op}_{t.name}" s!"x[3:0] {symbol op} {k}" t (opValue op 11 k))

/-- 被演算子の位置を変える検査 -/
def positionCases : List ExecCase :=
  (ops.take 8).map (fun (op, sym, _) => fieldCase s!"operand_right_{op}" s!"13 {sym} x[7:4]" .uint (opValue op 13 4)) ++
  (ops.take 8).map (fun (op, sym, _) => fieldCase s!"operand_two_{op}" s!"x[3:0] {sym} x[6:3]" .uint (opValue op 11 9)) ++
  -- シフト量が部分ビットのとき、結果の型は、シフト量の側の `bit[3]` である
  [fieldCase "operand_right_shl" "1 << x[4:2]" .uint 4, fieldCase "operand_right_shr" "13 >> x[4:2]" .uint 3] ++
  [fieldCase "operand_chain" "(x[3:0] + x[6:3]) % 3" .uint ((11 + 9) % 16 % 3), fieldCase "operand_not" "~x[7:4]" .uint (15 - 4)]

/-- 演算の値の行き先（宣言、文、期待する行）。`x` は `0xF1E2D4B` の `uint` である -/
def destinations : List (String × List String × List String × List String) := [
  ("local", [], ["uint before = 17;", "uint y = x[7:4] + 3;", "uint after = 23;", "println(\"{before} {y} {after}\");"], ["17 7 23"]),
  ("local_ulong", [], ["ulong before = 17;", "ulong y = x[7:4] + 3;", "ulong after = 23;", "println(\"{before} {y} {after}\");"], ["17 7 23"]),
  ("assign", [], ["uint before = 17;", "uint y = 0;", "uint after = 23;", "y = x[7:4] + 3;", "println(\"{before} {y} {after}\");"], ["17 7 23"]),
  ("element", [], ["uint[4] a = [17, 0, 23, 29];", "a[1] = x[7:4] + 3;", "println(\"{a[0]} {a[1]} {a[2]} {a[3]}\");"], ["17 7 23 29"]),
  ("slice_element", [], ["uint[] a = [17, 0, 23, 29];", "a[1] = x[7:4] + 3;", "println(\"{a[0]} {a[1]} {a[2]} {a[3]}\");"], ["17 7 23 29"]),
  ("global_field", ["struct Kept { uint before; uint value; uint after; }", "Kept kept = Kept{before: 17, value: 0, after: 23};"], ["kept.value = x[7:4] + 3;", "println(\"{kept.before} {kept.value} {kept.after}\");"], ["17 7 23"]),
  ("pointer", [], ["uint[4] a = [17, 0, 23, 29];", "uint* q = &a[1];", "*q = x[7:4] + 3;", "println(\"{a[0]} {a[1]} {a[2]} {a[3]}\");"], ["17 7 23 29"]),
  ("argument", ["uint twice(uint v) { return v * 2; }"], ["println(\"{twice(x[7:4] + 3)}\");"], ["14"]),
  ("return", ["uint raised(uint v) { return v[7:4] + 3; }"], ["println(\"{raised(x)}\");"], ["7"]),
  ("interpolation", [], ["println(\"{x[7:4] + 3} {x}\");"], ["7 253635915"]),
  ("print", [], ["println(x[7:4] + 3);"], ["7"]),
  ("compare", [], ["bool r = x[7:4] + 3 == 7;", "println(\"{r}\");"], ["true"]),
  ("condition", [], ["if (x[7:4] + 3 > 6) { println(\"then\"); } else { println(\"else\"); }"], ["then"]),
  ("cast", [], ["uint y = (x[7:4] + 3) as uint;", "println(\"{y}\");"], ["7"]),
  ("initializer", ["struct Pair { uint a; uint b; uint c; }"], ["Pair p = Pair{a: 17, b: x[7:4] + 3, c: 23};", "println(\"{p.a} {p.b} {p.c}\");"], ["17 7 23"]),
  ("push", [], ["uint[] s = [17];", "s.push(x[7:4] + 3);", "println(\"{s.len()} {s[0]} {s[1]}\");"], ["2 17 7"]),
  ("base", [], ["uint y = x[x[7:4] + 4 +: 4];", "println(\"{y}\");"], ["13"]),
  ("written", [], ["uint z = 0;", "z[7:4] = x[7:4] + 3;", "println(\"{z} {x}\");"], ["112 253635915"]),
  ("compound_right", [], ["uint before = 17;", "uint y = 1;", "uint after = 23;", "y += x[7:4];", "y <<= x[1:1];", "y ^= x[3:0];", "println(\"{before} {y} {after}\");"], ["17 1 23"]),
  ("variable_left", [], ["uint k = 10;", "uint a = k + x[7:4];", "uint b = k - x[7:4];", "uint c = k / x[7:4];", "println(\"{k} {a} {b} {c}\");"], ["10 14 6 2"]) ]

/-- 部分ビットの式を、型を推論する位置や、別の部分ビットへの代入に使う形 -/
def valueRows : List (String × List String × List String × List String) := [
  ("ternary", [], ["bool w = true;", "uint before = 17;", "uint y = w ? x[7:4] : x[3:0];", "uint after = 23;", "println(\"{before} {y} {after}\");"], ["17 4 23"]),
  ("ternary_field", [trio "uint"], ["bool w = true;", "Trio_uint p = Trio_uint{before: 17, value: 0, after: 23};", "p.value = w ? x[7:4] : x[3:0];", "println(\"{p.before} {p.value} {p.after}\");"], ["17 4 23"]),
  ("match", [], ["uint before = 17;", "int k = 1;", "uint y = match (k) { 1 => x[7:4], _ => x[3:0], };", "uint after = 23;", "println(\"{before} {k} {y} {after} {x}\");"], ["17 1 4 23 253635915"]),
  ("match_field", [trio "uint"], ["int k = 1;", "Trio_uint p = Trio_uint{before: 17, value: 0, after: 23};", "p.value = match (k) { 1 => x[7:4], _ => x[3:0], };", "println(\"{p.before} {p.value} {p.after}\");"], ["17 4 23"]),
  ("copy", [], ["uint z = 0;", "z[7:4] = x[3:0];", "println(\"{z} {x}\");"], ["176 253635915"]),
  ("copy_self", [], ["x[3:0] = x[7:4];", "println(\"{x}\");"], ["253635908"]),
  ("auto", [], ["auto y = x[7:4];", "println(\"{y} {x}\");"], ["4 253635915"]),
  ("auto_assigned", [], ["uint before = 17;", "auto y = x[7:4];", "uint a = y;", "uint after = 23;", "uint b = y;", "println(\"{before} {a} {after} {b} {x}\");"], ["17 4 23 4 253635915"]),
  ("auto_field", [trio "uint"], ["Trio_uint p = Trio_uint{before: 17, value: 0, after: 23};", "auto y = x[7:4];", "p.value = y;", "println(\"{p.before} {p.value} {p.after}\");"], ["17 4 23"]),
  ("auto_compare", [], ["auto y = x[7:4];", "println(\"{y == 4} {y == 5} {x}\");"], ["true false 253635915"]),
  ("generic", ["<T> T same(T v) { return v; }"], ["uint y = same(x[7:4]);", "println(\"{y} {x}\");"], ["4 253635915"]),
  ("nested", [], ["uint y = x[15:4][7:4];", "println(\"{y}\");"], ["13"]),
  ("nested_base", [], ["uint k = 4;", "uint y = x[k[2:0] +: 4];", "println(\"{y}\");"], ["4"]) ]

/-- 部分ビットへの複合代入の検査 -/
def compoundCases (t : IntTy) : List ExecCase :=
  let ty := t.name
  let x : Nat := 0x4B
  ops.map fun (op, sym, _) =>
    -- `&` は、書いた後の値が前の値と違うように、下位の4ビット（`11`）を使う
    let (range, low, left) := if op == "and" then ("3:0", 0, 11) else ("7:4", 4, 4)
    let r := (BitSlice.write 4 false (BitVec.ofNat 8 x) (BitVec.ofNat 32 low) (BitVec.ofNat 8 (opValue op left (fits op)))).toNat
    { name := s!"compound_{op}_{ty}"
      decls := [trio ty]
      body := [s!"Trio_{ty} p = {trioValue ty (toString x)};", s!"p.value[{range}] {sym}= {fits op};", valuesLine ["p.before", "p.value", "p.after"]]
      -- `tiny` では、書いた後の最上位のビットが符号になる
      expect := [.exact s!"17 {wrap t r} 23" "書いた後の値"] }

/-- 複合代入の、範囲の書き方と置き場所を変える検査 -/
def compoundRows : List (String × List String × List String × List String) := [
  ("up", [], ["int i = 1;", "x[i * 4 +: 4] += 3;", "println(\"{x}\");"], ["253635963"]),
  ("down", [], ["int i = 7;", "x[i -: 4] += 3;", "println(\"{x}\");"], ["253635963"]),
  ("wrap", [], ["x[3:0] += 9;", "println(\"{x}\");"], ["253635908"]),
  ("element", [], ["uint[3] a = [17, 0x4B, 23];", "int i = 1;", "a[i][7:4] += 3;", "println(\"{a[0]} {a[1]} {a[2]}\");"], ["17 123 23"]),
  ("global", ["uint kept = 0x4B;"], ["kept[7:4] += 3;", "println(\"{kept}\");"], ["123"]),
  ("variable", [], ["uint k = 3;", "x[7:4] += k;", "println(\"{x}\");"], ["253635963"]),
  ("twice", [], ["x[7:4] += 1;", "x[7:4] += 2;", "println(\"{x}\");"], ["253635963"]) ]

/-- 呼び出しの回数を数える関数 -/
def counted : List String := ["int calls = 0;", "int next(int v) { calls++; return v; }"]

/-- 部分ビットの読み書きの中の関数の呼び出しの回数の検査 -/
def effectRows : List (String × List String × List String) := [
  ("read_base", ["uint y = x[next(4) +: 4];", "println(\"{y} {calls}\");"], ["4 1"]),
  ("read_base_down", ["uint y = x[next(7) -: 4];", "println(\"{y} {calls}\");"], ["4 1"]),
  ("read_index", ["uint[3] a = [17, 0x4B, 23];", "uint y = a[next(1)][7:4];", "println(\"{y} {calls}\");"], ["4 1"]),
  ("read_object", ["uint y = (next(75) as uint)[7:4];", "println(\"{y} {calls}\");"], ["4 1"]),
  ("write_value", ["x[7:4] = next(7);", "println(\"{x} {calls}\");"], ["253635963 1"]),
  ("write_base", ["x[next(4) +: 4] = 7;", "println(\"{x} {calls}\");"], ["253635963 1"]),
  ("write_base_down", ["x[next(7) -: 4] = 7;", "println(\"{x} {calls}\");"], ["253635963 1"]),
  ("write_index", ["uint[3] a = [17, 0x4B, 23];", "a[next(1)][7:4] = 7;", "println(\"{a[0]} {a[1]} {a[2]} {calls}\");"], ["17 123 23 1"]) ]

/-- 表の1行から検査を作る（`x` は `0xF1E2D4B` の `uint`） -/
def rowCase (tag : String) (decls : List String) (name : String) (body expect : List String) : ExecCase :=
  { name := s!"{tag}_{name}", decls, body := "uint x = 253635915;" :: body, expect := lines expect }

/-- 演算、複合代入、呼び出しの回数の検査の全て（まとまりの名前と検査） -/
def operandBatches : List (String × List ExecCase) :=
  types.map (fun t => (s!"operand-{t.name}", operandCases t)) ++ types.map (fun t => (s!"compound-{t.name}", compoundCases t)) ++
  [("operand-positions", positionCases)] ++
  destinations.map (fun (name, decls, body, expect) => (s!"operand-to-{name.replace "_" "-"}", [rowCase "operand_to" decls name body expect])) ++
  valueRows.map (fun (name, decls, body, expect) => (s!"value-{name.replace "_" "-"}", [rowCase "value" decls name body expect])) ++
  compoundRows.map (fun (name, decls, body, expect) => (s!"compound-to-{name.replace "_" "-"}", [rowCase "compound_to" decls name body expect])) ++
  effectRows.map (fun (name, body, expect) => (s!"effect-{name.replace "_" "-"}", [rowCase "effect" counted name body expect]))

-- 折り返さない演算の値は、折り返しの規則によらずに同じで、フィールドの初めの値の `0` とは違う
#guard ops.map (fun (op, _) => opValue op 4 (fits op)) == [7, 1, 12, 1, 1, 4, 7, 2, 8, 2]
-- 複合代入の値は、どれも前の値と違う（代入が行われないことに気づけるようにする）
#guard (compoundCases .uint).all fun c => c.expect.all fun l => l.text != "17 75 23"
#guard wraps.map (fun (op, k) => opValue op 11 k) == [4, 15, 1, 12]

end CmVerify.Items.Cm.Op17
