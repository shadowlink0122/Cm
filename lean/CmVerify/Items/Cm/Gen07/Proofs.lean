import CmVerify.Gen.Constant.Term
import CmVerify.Items.Cm.Gen07.Base

/-!
# CM-GEN-07 の、全ての入力についての証明

証明の対象は、次の3つの形の関数である。

- `call_<演算>_<型>`: 関数マクロそのもの（`macro T*(T, T) f = (T p0, T p1) => p0 / p1;` は、`f` という名前の関数になる）
- `right_<演算>_<型>`: 仮引数と定数マクロの演算を返す関数（`T f(T p0) { return p0 / B_int_7; }`）
- `left_<演算>_<型>`: 定数マクロを左に書いた演算を返す関数（`T f(T p0) { return B_int_7 << p0; }`。演算の型が、マクロの型で決まる）

定理に書く値は、`CmVerify/Gen/Constant/Term.lean` が、演算ごとの定義を組み合わせて作る。
証明が通らず、反例が出たときは、反例の値で関数を呼び、実行でも意味論の値と違うかどうかを確かめる。

値を作る式の初期化子を持つマクロ（`made`）と、負の値のマクロは、`-O0` のIRではグローバル変数からの読み出しになるので、証明の対象にしない（実行の照合で確かめる）。
-/

namespace CmVerify.Items.Cm.Gen07

open CmVerify.Gen
open CmVerify.Gen.Constant
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 仮引数の目印にする値（定数マクロの値と重ならない） -/
def slot (t : IntTy) (j : Nat) : Expr := .num t (90 + j)

/-- 証明する関数 -/
structure Claim where
  name : String
  /-- 関数マクロかどうか -/
  asMacro : Bool
  ret : Ty
  /-- 仮引数の型 -/
  params : List IntTy
  /-- 返す式（仮引数は `slot` で書き、残りの葉は定数マクロである） -/
  body : Expr
  deriving Inhabited

namespace Claim

def slots (c : Claim) : List Expr := c.params.zipIdx.map fun (t, j) => slot t j

/-- 仮引数の番号 -/
def indexOf (c : Claim) (e : Expr) : Option Nat := c.slots.findIdx? (· == e)

/-- 使う定数マクロの値 -/
def constants (c : Claim) : List Expr := (leaves c.body).filter fun e => (c.indexOf e).isNone

/-- 関数の宣言 -/
def source (c : Claim) : String :=
  let leaf := fun (e : Expr) => match c.indexOf e with | some j => s!"p{j}" | none => macroName .bare e
  let params := ", ".intercalate (c.params.zipIdx.map fun (t, j) => s!"{t.name} p{j}")
  let body := renderTop leaf c.body
  if c.asMacro then s!"macro {c.ret.name}*({", ".intercalate (c.params.map (·.name))}) {c.name} = ({params}) => {body};"
  else s!"{c.ret.name} {c.name}({params}) \{ return {body}; }"

def decls (c : Claim) : List String := c.constants.map (macroDecl .bare) ++ [c.source]

/-- 反例の値で関数を1回呼ぶ検査 -/
def confirm (c : Claim) (assign : List (String × String)) : Option ExecCase :=
  let vs := c.slots.zipIdx.map fun (l, j) => counterLeaf assign l j
  let actual := replaceLeaves c.slots vs c.body
  let call := s!"{c.name}({", ".intercalate (vs.map litLeaf)})"
  let body := [s!"{c.ret.name} r = {call};", printOf c.ret "r"]
  match (eval [] actual).bind (store c.ret) with
  | .invalid => none
  | .panic => some { name := c.name, decls := c.decls, body, expect := [Line.exact divZeroMsg call], ending := .stop 1 }
  | o => some { name := c.name, decls := c.decls, body, expect := [lineOf c.ret call o] }

/-- 証明の検査 -/
def proof (c : Claim) : Option ProofCase :=
  let leaf := fun (e : Expr) => match c.indexOf e, e with
    | some j, _ => some s!"x{j}"
    | none, .num t v => some s!"({bitsOf t.width v}#{t.width})"
    | _, _ => none
  ((termOf leaf c.body).bind (storeTerm c.ret)).map fun t =>
    { name := c.name, decls := c.decls
      call := printOf c.ret s!"{c.name}({", ".intercalate (c.params.zipIdx.map fun (_, j) => s!"({3 + j})")})"
      binders := c.params.zipIdx.map fun (t, j) => (s!"x{j}", s!"BitVec {t.width}")
      irArgs := c.params.zipIdx.map fun (_, j) => s!"x{j}"
      panic := orAll t.panics, unspec := orAll t.unspecs
      val := if c.ret == .bool then s!"(Spec.Int.ofBool 8 {t.val})" else t.val
      imports := ["CmVerify.Spec.Mixed", "CmVerify.Spec.Logic"]
      confirm := c.confirm }

end Claim

/-- 演算（名前、式、戻り値が `bool` かどうか） -/
def claimOps : List (String × (Expr → Expr → Expr) × Bool) :=
  [("add", .bin .add, false), ("sub", .bin .sub, false), ("mul", .bin .mul, false), ("div", .bin .div, false), ("mod", .bin .mod, false), ("and", .bin .band, false), ("xor", .bin .bxor, false),
   ("shl", .bin .shl, false), ("shr", .bin .shr, false), ("lt", .cmp .lt, true), ("ge", .cmp .ge, true), ("eq", .cmp .eq, true)]

/--
関数マクロそのもの。
32ビット以上の乗算は、証明に時間がかかるので除く。
`isize` と `usize` は、仮引数の1つ目に書くと構文エラーになるので除く（`fn_echo_isize` などで確かめる）。
-/
def callClaims : List Claim := (intTypes.filter fun t => !IntTy.sized.contains t).flatMap fun t => (claimOps.filter fun (n, _, _) => n != "mul" || t.width < mulLimit).map fun (n, f, b) =>
  { name := s!"call_{n}_{t.name}", asMacro := true, ret := if b then .bool else .int t, params := [t, t], body := f (slot t 0) (slot t 1) }

/-- 定数マクロを右に書いた演算 -/
def rightClaims : List Claim := intTypes.flatMap fun t => (claimOps.filter fun (n, _, _) => n != "mul" || t.width < mulLimit).map fun (n, f, b) =>
  { name := s!"right_{n}_{t.name}", asMacro := false, ret := if b then .bool else .int t, params := [t], body := f (slot t 0) (.num t 7) }

/-- 定数マクロを左に書いた演算（左右を入れ替えると、値の変わるもの） -/
def leftClaims : List Claim := intTypes.flatMap fun t => (claimOps.filter fun (n, _, _) => ["sub", "div", "mod", "shl", "shr", "lt"].contains n).map fun (n, f, b) =>
  { name := s!"left_{n}_{t.name}", asMacro := false, ret := if b then .bool else .int t, params := [t], body := f (.num t 7) (slot t 0) }

def claims : List Claim := callClaims ++ rightClaims ++ leftClaims

def proofs : List ProofCase := claims.filterMap (·.proof)

#guard proofs.length == claims.length
#guard ((claims.find? (·.name == "right_div_uint")).map fun c => (c.decls, (c.proof.map fun p => (p.val, p.panic, p.call)))) ==
  some (["macro uint B_uint_7 = 7;", "uint right_div_uint(uint p0) { return p0 / B_uint_7; }"],
    some ("(Spec.Int.binop .div false x0 (7#32)).val", "(Spec.Int.binop .div false x0 (7#32)).panic", "println(\"{right_div_uint((3))}\");"))
#guard ((claims.find? (·.name == "call_lt_tiny")).map (·.decls)) == some ["macro bool*(tiny, tiny) call_lt_tiny = (tiny p0, tiny p1) => p0 < p1;"]
#guard ((claims.find? (·.name == "right_div_uint")).bind fun c => c.confirm [("x0", "4294967295#32")]).map (fun c => (c.body.take 1, c.expect.map (·.text))) ==
  some (["uint r = right_div_uint((4294967295 as uint));"], ["613566756"])

end CmVerify.Items.Cm.Gen07
