import CmVerify.Item
import CmVerify.Spec.Int

/-!
# CM-OP-03 への追加: `bool` どうしの `&`、`|`、`^`

`docs/architecture/codegen/operators/bitwise.md` は、「`bool` 同士の `& | ^` も同じ命令で、`i8` 幅のまま演算される」と定めている。
`bool` の値は `0` か `1` なので、結果はそれぞれ、論理積、論理和、排他的論理和と同じ値になる。

元の `CM-OP-03` は、演算の表から作っていて、整数だけを確かめている。

- `bool_bit_`: 二項演算を、`return`、ローカル変数の初期化、`if` の条件、いくつも続けた式に書く
- `bool_set_`: 複合代入 `&=`、`|=`、`^=` を、変数、フィールド、配列の要素に書く（変数の形は、全ての入力についての証明も行う）
-/

namespace CmVerify.Items.Cm.Op03Bool

/-- 演算（名前、記号、値、Leanの式） -/
structure Bit where
  name : String
  symbol : String
  value : Bool → Bool → Bool
  term : String

def bits : List Bit := [
  { name := "and", symbol := "&", value := fun a b => a && b, term := "(b0 && b1)" },
  { name := "or", symbol := "|", value := fun a b => a || b, term := "(b0 || b1)" },
  { name := "xor", symbol := "^", value := fun a b => a != b, term := "(b0 != b1)" } ]

def pairs : List (Bool × Bool) := [false, true].flatMap fun a => [false, true].map fun b => (a, b)

/-- 4つの組の全てで、関数を呼ぶ検査 -/
def callCase (name source : String) (value : Bool → Bool → Bool) : ExecCase :=
  { name, decls := [source]
    body := pairs.map fun (a, b) => s!"println(\"\{{name}({a}, {b})}\");"
    expect := pairs.map fun (a, b) => Line.exact (toString (value a b)) s!"{name}({a}, {b})" }

/-- 二項演算の検査 -/
def bitCases : List ExecCase :=
  (bits.map fun o => callCase s!"bool_bit_{o.name}" s!"bool bool_bit_{o.name}(bool a, bool b) \{ return a {o.symbol} b; }" o.value) ++
  [ callCase "bool_bit_local" "bool bool_bit_local(bool a, bool b) { bool both = a & b; bool any = a | b; return both ^ any; }" fun a b => (a && b) != (a || b),
    callCase "bool_bit_if" "bool bool_bit_if(bool a, bool b) { if (a ^ b) { return true; } return false; }" fun a b => a != b,
    callCase "bool_bit_chain" "bool bool_bit_chain(bool a, bool b) { return a | b & !a ^ b; }" fun a b => a || ((b && !a) != b) ]

/-- 複合代入の関数 -/
def setSource (o : Bit) : String := s!"bool bool_set_{o.name}(bool a, bool b) \{ a {o.symbol}= b; return a; }"

/-- 複合代入の検査 -/
def setCases : List ExecCase :=
  (bits.map fun o => callCase s!"bool_set_{o.name}" (setSource o) o.value) ++
  [ { name := "bool_set_places"
      decls := ["struct Flags { bool left; bool right; }", "bool shared = true;"]
      body := ["Flags f = Flags{left: true, right: false};", "f.left &= false;", "f.right |= true;", "println(\"{f.left} {f.right}\");",
        "bool[3] xs = [true, false, true];", "xs[0] ^= true;", "xs[1] ^= true;", "xs[2] &= xs[0];", "println(\"{xs[0]} {xs[1]} {xs[2]}\");",
        "shared ^= xs[1];", "println(\"{shared}\");", "bool* p = &xs[0];", "*p |= f.right;", "println(\"{xs[0]} {(xs[0] as int) + (xs[1] as int)}\");"]
      expect := [.exact "false true" "フィールドへの複合代入", .exact "false true false" "配列の要素への複合代入", .exact "false" "グローバル変数への複合代入", .exact "true 2" "ポインタ越しの複合代入"] } ]

/-- 複合代入の、全ての入力についての証明 -/
def setProof (o : Bit) : ProofCase :=
  { name := s!"bool_set_{o.name}", decls := [setSource o]
    call := s!"println(\"\{bool_set_{o.name}(true, true)}\");"
    binders := [("b0", "Bool"), ("b1", "Bool")]
    irArgs := ["(Spec.Int.ofBool 8 b0)", "(Spec.Int.ofBool 8 b1)"]
    val := s!"(Spec.Int.ofBool 8 {o.term})" }

/-- 二項演算は、今はコンパイルエラーになるので、1つずつ別のプログラムにする -/
def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  { name := "bool-set", cases := setCases } :: bitCases.map fun c => { name := (c.name.splitOn "_").getLast! ++ "-bool", cases := [c] }

def item : Item := { id := "CM-OP-03", minCases := 13, proof := bits.map setProof, exec := batches }

#guard item.minCases == item.proof.length + ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Op03Bool
