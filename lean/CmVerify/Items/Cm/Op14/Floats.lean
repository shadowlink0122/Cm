import CmVerify.Items.Cm.Op14.Kinds

/-!
# CM-OP-14 の、`Eq` を実装していない入れ子の構造体の中の、浮動小数の特別な値の検査

`Eq` を導出した構造体が、`Eq` を実装していない構造体をフィールドに持ち、その中に浮動小数のフィールドがある形を確かめる。

```
struct Probe_double { double v; int n; }
struct Holder_double with Eq { Probe_double inner; int k; }
```

- `with-keyword.md` は「ネストした構造体フィールドは再帰的に比較されます」と書いているので、中の浮動小数も、スカラーの `==` と同じ規則で比べるものとして、期待値を決める
  - `NaN` は、同じビット列どうしでも等しくない
  - `0.0` と `-0.0` は等しい
- バイトの並びを比べても同じ結果になる組（普通の値、無限大、`NaN` と `NaN` でない値、ビット列の違う `NaN` どうし、符号の同じ零どうし）は、1つの検査にまとめる
- バイトの並びを比べると違う結果になる組（同じビット列の `NaN` どうしと、`0.0` と `-0.0`）は、組ごと、演算子ごとに、別の検査にする
- 直接のフィールド、`Eq` を導出した入れ子の構造体、配列、スライスの中の浮動小数の特別な値は、`Derived.lean` の検査で確かめる
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- 入れ子にする、`Eq` を実装していない構造体の名前 -/
def probeTy (t : FTy) : String := s!"Probe_{t.name}"

/-- 外側の、`Eq` を導出した構造体の名前 -/
def holderTy (t : FTy) : String := s!"Holder_{t.name}"

/-- 型の宣言と、ビット列から値を作る関数、仮引数で受け取って比べる関数 -/
def holderDecls (t : FTy) (rel : Rel) : List String := [
  t.helper,
  s!"struct {probeTy t} \{ {t.name} v; int n; }",
  s!"struct {holderTy t} with Eq \{ {probeTy t} inner; int k; }",
  fnDecl s!"{holderTy t} make_{holderTy t}({t.bitsTy} b)" [
    s!"{holderTy t} r = {holderTy t}\{inner: {probeTy t}\{v: {t.ofBits}(b), n: 1}, k: 2};",
    "return r;" ],
  s!"bool {rel.name}_{holderTy t}({holderTy t} x, {holderTy t} y) \{ return x {rel.symbol} y; }" ]

/-- ビット列 `bits` の値を持つ、外側の構造体の値 -/
def holderValue (t : FTy) (bits : Nat) : Equal.Value :=
  .record .derived [.record .plain [.float t.fmt bits, .int 32 1], .int 32 2]

/-- 特別な値の番号の組（左と右）を順に比べる検査 -/
def holderCase (name : String) (t : FTy) (rel : Rel) (pairs : List (Nat × Nat)) : ExecCase :=
  let bits := specialBits t
  { name
    decls := holderDecls t rel
    body := [
      table t.bitsTy "ls" (pairs.map fun (i, _) => toString (bits.getD i 0)),
      table t.bitsTy "rs" (pairs.map fun (_, j) => toString (bits.getD j 0)),
      s!"for (int p = 0; p < {pairs.length}; p++) \{",
      s!"    {holderTy t} x = make_{holderTy t}(ls[p]);",
      s!"    {holderTy t} y = make_{holderTy t}(rs[p]);",
      "    println(\"{" ++ s!"{rel.name}_{holderTy t}(x, y)" ++ "} {" ++ s!"x {rel.symbol} y" ++ "}\");",
      "}" ]
    expect := pairs.map fun (i, j) =>
      resultLine (rel.eval (holderValue t (bits.getD i 0)) (holderValue t (bits.getD j 0))) 2
        s!"{holderTy t} の {specialLabels.getD i "?"} {rel.symbol} {specialLabels.getD j "?"}" }

/--
バイトの並びを比べても、値を比べても、同じ結果になる組（番号は、`1.5`、`0.0`、`-0.0`、`NaN`、別のビット列の `NaN`、正の無限大の順）。
-/
def agreeingPairs : List (Nat × Nat) :=
  [(0, 0), (0, 5), (5, 5), (5, 0), (1, 1), (2, 2), (0, 1), (2, 0), (3, 0), (0, 3), (3, 4), (4, 3), (3, 5), (1, 3)]

/-- 同じビット列の `NaN` どうしの組 -/
def nanPairs : List (Nat × Nat) := [(3, 3), (4, 4)]

/-- `0.0` と `-0.0` の組 -/
def zeroPairs : List (Nat × Nat) := [(1, 2), (2, 1)]

/-- 検査する浮動小数の型（負の値を入れない `ufloat` と `udouble` は、`-0.0` を値として持てるかどうかを定めた文が無いので、使わない） -/
def probeTypes : List FTy := [.double, .float]

/-- `Eq` を実装していない入れ子の構造体の中の、浮動小数の特別な値の検査 -/
def plainFloatCases : List ExecCase :=
  probeTypes.flatMap fun t => Rel.all.flatMap fun rel => [
    holderCase s!"plain_float_{rel.name}_{t.name}_agree" t rel agreeingPairs,
    holderCase s!"plain_float_{rel.name}_{t.name}_nan" t rel nanPairs,
    holderCase s!"plain_float_{rel.name}_{t.name}_zero" t rel zeroPairs ]

/-- バイトの並びが同じかどうか（ビット列が同じかどうか） -/
def sameBits (t : FTy) (i j : Nat) : Bool := (specialBits t).getD i 0 == (specialBits t).getD j 1

-- 生成する宣言の形
#guard holderDecls .double .eq == [
  "double double_of_bits(ulong b) { double* p = (&b) as double*; return *p; }",
  "struct Probe_double { double v; int n; }",
  "struct Holder_double with Eq { Probe_double inner; int k; }",
  "Holder_double make_Holder_double(ulong b) {\n    Holder_double r = Holder_double{inner: Probe_double{v: double_of_bits(b), n: 1}, k: 2};\n    return r;\n}",
  "bool eq_Holder_double(Holder_double x, Holder_double y) { return x == y; }" ]
#guard (holderCase "c" .float .ne nanPairs).body == [
  "uint[2] ls = [2143289344, 2143289345];",
  "uint[2] rs = [2143289344, 2143289345];",
  "for (int p = 0; p < 2; p++) {",
  "    Holder_float x = make_Holder_float(ls[p]);",
  "    Holder_float y = make_Holder_float(rs[p]);",
  "    println(\"{ne_Holder_float(x, y)} {x != y}\");",
  "}" ]
-- どの組でも、結果は決まる
#guard probeTypes.all fun t => (agreeingPairs ++ nanPairs ++ zeroPairs).all fun (i, j) =>
  !(Equal.eq (holderValue t ((specialBits t).getD i 0)) (holderValue t ((specialBits t).getD j 0))).unspec
-- まとめた組では、値を比べた結果と、バイトの並びを比べた結果が同じである
#guard probeTypes.all fun t => agreeingPairs.all fun (i, j) =>
  (Equal.eq (holderValue t ((specialBits t).getD i 0)) (holderValue t ((specialBits t).getD j 0))).val == sameBits t i j
-- 分けた組では、値を比べた結果と、バイトの並びを比べた結果が違う
#guard probeTypes.all fun t => (nanPairs ++ zeroPairs).all fun (i, j) =>
  (Equal.eq (holderValue t ((specialBits t).getD i 0)) (holderValue t ((specialBits t).getD j 0))).val != sameBits t i j
-- 期待する行（同じビット列の `NaN` どうしは等しくなく、`0.0` と `-0.0` は等しい）
#guard ((holderCase "c" .double .eq nanPairs).expect.map (·.text)) == ["false false", "false false"]
#guard ((holderCase "c" .double .ne nanPairs).expect.map (·.text)) == ["true true", "true true"]
#guard ((holderCase "c" .float .eq zeroPairs).expect.map (·.text)) == ["true true", "true true"]
#guard ((holderCase "c" .float .ne zeroPairs).expect.map (·.text)) == ["false false", "false false"]

end CmVerify.Items.Cm.Op14
