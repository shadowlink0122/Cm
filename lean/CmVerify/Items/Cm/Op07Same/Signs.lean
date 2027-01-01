import CmVerify.Items.Cm.Op07Same.Widths

/-!
# CM-OP-07: 値と幅が同じで、符号の有無だけが違う定数での右シフト

右シフトは、どちらかのオペランドが符号なしなら論理シフト、両方が符号付きなら算術シフトである。
負の値を、値が同じで符号の有無だけが違う2つの定数で、続けてシフトする。

- `same_sign_<変数の型>_<符号付きの定数の型>`: 算術シフトを先に書く（`_unsigned_first` は、論理シフトを先に書く）
-/

namespace CmVerify.Items.Cm.Op07Same

open CmVerify.Spec

/-- 幅が同じで、符号の有無だけが違う型 -/
def unsignedOf (t : IntTy) : IntTy := (IntTy.arith.find? fun u => !u.signed && u.width == t.width).getD t

/-- 符号付きの型 -/
def signedTypes : List IntTy := IntTy.arith.filter (·.signed)

/-- シフトする値と、シフトの回数 -/
def signShift : Int × Int := (-16, 2)

/-- 2つの結果（算術シフトの値と、論理シフトの値を、演算の幅の型で読んだもの） -/
def signValues (t c : IntTy) : Int × Int :=
  let w := (resultTy t c).width
  let go (d : IntTy) : BitVec w :=
    let r := Mixed.intRule t d
    BitVec.ofNat w (Mixed.intBinop .shr t.signed d.signed r.result r.eval r.width (BitVec.ofInt t.width signShift.1) (BitVec.ofInt d.width signShift.2)).val.toNat
  ((go c).toInt, (go (unsignedOf c)).toNat)

def signCases : List ExecCase :=
  signedTypes.flatMap fun t => signedTypes.flatMap fun c => [false, true].map fun unsignedFirst =>
    let w := resultTy t c
    let (x, y) := signValues t c
    let a := s!"{w.name} a = (n >> p) as {w.name};"
    let b := s!"{(unsignedOf w).name} b = (n >> q) as {(unsignedOf w).name};"
    { name := s!"same_sign_{t.name}_{c.name}{if unsignedFirst then "_unsigned_first" else ""}", decls := [getDecl t]
      body := [s!"{t.name} n = same_get_{t.name}({signShift.1});", s!"const {c.name} p = {signShift.2};", s!"const {(unsignedOf c).name} q = {signShift.2};"] ++ (if unsignedFirst then [b, a] else [a, b]) ++ ["println(\"{a} {b}\");"]
      expect := [Line.exact s!"{x} {y}" "算術シフトと論理シフトの値"] }

-- どの組も、2つの結果が、ビット列として違う
#guard signedTypes.all fun t => signedTypes.all fun c =>
  let (x, y) := signValues t c
  BitVec.ofInt (resultTy t c).width x != BitVec.ofInt (resultTy t c).width y

end CmVerify.Items.Cm.Op07Same
