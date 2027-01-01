import CmVerify.Spec.Mixed

/-!
# `Spec/Mixed.lean` の定義の確認

仕様書（`docs/design/CANONICAL_SPEC.md`）に書かれた例と、規則から手で決まる例を、定義で計算して確かめる。
小さい幅では、全ての値の組について、次のことも確かめる。

- 左右の型が同じときは、`Spec/Int.lean` の定義と同じ結果になる
- 符号の有無が同じ組は、数としての値で計算した結果と同じになる
- 符号の有無が違う組で値を規定する場合は、符号付きで行っても、符号なしで行っても、数としての値で行っても、結果が同じになる
-/

namespace CmVerify.Spec.Mixed.Test

open CmVerify.Spec

/-- 型の組と値から、二項演算の結果を求める -/
def bin (o : BinOp) (ta tb : IntTy) (x y : _root_.Int) : Res (BitVec (intRule ta tb).width) :=
  let r := intRule ta tb
  intBinop o ta.signed tb.signed r.result r.eval r.width (BitVec.ofInt ta.width x) (BitVec.ofInt tb.width y)

/-- 型の組と値から、比較の結果を求める -/
def cmp (o : CmpOp) (ta tb : IntTy) (x y : _root_.Int) : Res Bool :=
  let r := intRule ta tb
  intCmp o ta.signed tb.signed r.eval r.width (BitVec.ofInt ta.width x) (BitVec.ofInt tb.width y)

/-- 結果を符号付きの数として読む -/
def sval (r : Res (BitVec w)) : _root_.Int := r.val.toInt

/-- 結果を符号なしの数として読む -/
def uval (r : Res (BitVec w)) : Nat := r.val.toNat

/-- 値を規定していて、その値が `v` である -/
def gives (r : Res Bool) (v : Bool) : Bool := !r.panic && !r.unspec && r.val == v

-- 10.2節: 幅の違う組の結果の型は広い方。幅が同じで符号の有無が違う組は決まっていない
#guard intRule .int .long == { width := 64, result := .signed, eval := .signed }
#guard intRule .ushort .ulong == { width := 64, result := .unsigned, eval := .unsigned }
#guard intRule .tiny .ulong == { width := 64, result := .unsigned, eval := .undecided }
#guard intRule .utiny .int == { width := 32, result := .signed, eval := .undecided }
#guard intRule .uint .int == { width := 32, result := .undecided, eval := .undecided }
#guard intRule .char .utiny == { width := 8, result := .unsigned, eval := .unsigned }
#guard intRule .char .tiny == { width := 8, result := .undecided, eval := .undecided }
#guard intRule .long .char == { width := 64, result := .signed, eval := .undecided }
#guard intRule .int .isize == { width := 64, result := .signed, eval := .signed }
#guard intRule .int .usize == { width := 64, result := .unsigned, eval := .undecided }
-- 幅も符号の有無も同じ組は、どちらの型でも値が同じなので、符号が決まる
#guard intRule .long .isize == { width := 64, result := .signed, eval := .signed }
#guard intRule .isize .ulong == { width := 64, result := .undecided, eval := .undecided }

-- 10.1節: `int` の `-16` を `uint` の `2` で右シフトした結果は `1073741820`（どちらかが符号なしなら論理シフト）
#guard uval (bin .shr .int .uint (-16) 2) == 1073741820
#guard uval (bin .shr .utiny .int 240 2) == 60
#guard uval (bin .shr .tiny .ulong (-16) 2) == 4611686018427387900
-- 10.1節: 両方が符号付きなら算術シフト
#guard sval (bin .shr .int .long (-16) 2) == -4
#guard sval (bin .shr .tiny .int (-16) 2) == -4
-- 10.1節: 演算の幅は広い方の幅で、シフト量はその幅で割った余りを使う（`utiny` の値を `int` の値でシフトするときは 32）
#guard uval (bin .shl .utiny .int 255 9) == 130560
#guard uval (bin .shl .utiny .int 1 33) == 2
#guard uval (bin .shl .int .long 1 40) == 1099511627776
#guard uval (bin .shl .int .long 1 64) == 1
#guard uval (bin .shl .long .tiny 1 40) == 1099511627776
-- 負のシフト量は規定しない（右の型が符号なしなら、最上位のビットが立っていても負ではない）
#guard (bin .shl .int .tiny 1 (-1)).unspec == true
#guard (bin .shr .long .int 1 (-1)).unspec == true
#guard (bin .shl .int .utiny 1 255).unspec == false

-- 10.2節と10.3節: 広い方の幅で計算し、狭い方は符号付きなら符号拡張、符号なしならゼロ拡張する
#guard sval (bin .add .int .long (-70000) 5000000000) == 4999930000
#guard sval (bin .add .tiny .int (-1) 1) == 0
#guard sval (bin .add .utiny .int 255 1) == 256
#guard sval (bin .add .int .utiny (-70000) 200) == -69800
#guard sval (bin .sub .utiny .long 0 1) == -1
#guard sval (bin .mul .short .long (-32768) 65536) == -2147483648
#guard uval (bin .mul .tiny .ulong (-1) 1) == 18446744073709551615
#guard uval (bin .band .tiny .ulong (-1) 12345678901234567890) == 12345678901234567890
#guard uval (bin .bor .utiny .int 255 256) == 511
#guard sval (bin .bxor .tiny .int (-1) 0) == -1
-- `+`、`-`、`*` のあふれは規定しない（結果の型の符号で判定する）
#guard (bin .add .int .long 2147483647 1).unspec == false
#guard (bin .add .long .int 9223372036854775807 1).unspec == true
#guard (bin .add .tiny .ulong (-1) 1).unspec == true
#guard (bin .sub .utiny .ulong 0 1).unspec == true
-- 幅が同じで符号の有無が違う組は、どちらかの符号であふれる場合を規定しない
#guard (bin .add .int .uint (-1) 1).unspec == true
#guard (bin .add .uint .int 4294967295 0).unspec == false
#guard (bin .add .int .uint 5 7).unspec == false
#guard sval (bin .add .int .uint 5 7) == 12

-- 10.10節: 最小値を `-1` で割ると、商は被除数、余りは `0`（狭い方を広げてから判定する）
#guard sval (bin .div .int .tiny (-2147483648) (-1)) == -2147483648
#guard sval (bin .mod .int .tiny (-2147483648) (-1)) == 0
#guard sval (bin .div .tiny .int (-128) (-1)) == 128
#guard sval (bin .div .tiny .long (-7) 2) == -3
#guard sval (bin .mod .tiny .long (-7) 2) == -1
#guard uval (bin .div .utiny .ulong 255 2) == 127
-- 10.10節: ゼロ除算は実行時エラー
#guard (bin .div .long .tiny 7 0).panic == true
#guard (bin .mod .utiny .int 7 0).panic == true
#guard (bin .div .utiny .int 7 1).panic == false

-- 符号の有無が違う組の除算と剰余は、両方の値の最上位のビットが立っていないときだけ規定する
#guard (bin .div .utiny .int 200 (-2)).unspec == true
#guard (bin .div .utiny .int 200 2).unspec == false
#guard sval (bin .div .utiny .int 200 2) == 100
#guard (bin .div .tiny .ulong (-6) 3).unspec == true
#guard (bin .mod .uint .int 4294967295 7).unspec == true
#guard uval (bin .mod .uint .int 100 7) == 2

-- 符号の有無が同じ組の比較は、数としての値の比較になる
#guard gives (cmp .lt .tiny .int (-1) 5) true
#guard gives (cmp .lt .utiny .uint 255 256) true
#guard gives (cmp .eq .short .long (-1) (-1)) true
#guard gives (cmp .gt .long .tiny (-9223372036854775808) (-128)) false
-- 符号の有無が違う組の比較は、両方の値の最上位のビットが立っていないときだけ規定する
#guard gives (cmp .lt .utiny .int 200 1000) true
#guard gives (cmp .eq .utiny .tiny 100 100) true
#guard (cmp .lt .utiny .int 255 (-1)).unspec == true
#guard (cmp .eq .ulong .long 18446744073709551615 (-1)).unspec == true
#guard (cmp .eq .utiny .tiny 255 (-1)).unspec == true
-- 10.8節: `char` は符号なし8ビットで、整数への変換はゼロ拡張
#guard gives (cmp .lt .char .int 200 1000) true
#guard gives (cmp .gt .char .utiny 200 100) true
#guard gives (cmp .eq .ushort .char 200 200) true
#guard (cmp .lt .char .int 200 (-56)).unspec == true

/-- 幅 `w` の全ての値 -/
def allBits (w : Nat) : List (BitVec w) := (List.range (2 ^ w)).map (BitVec.ofNat w)

/-- 数としての値（符号付きなら2の補数で読む） -/
def mathVal (s : Bool) (a : BitVec w) : _root_.Int := if s then a.toInt else a.toNat

/-- 数としての値の比較 -/
def mathCmp (o : CmpOp) (x y : _root_.Int) : Bool :=
  match o with
  | .eq => x == y
  | .ne => x != y
  | .lt => x < y
  | .le => x ≤ y
  | .gt => x > y
  | .ge => x ≥ y

def allBinOps : List BinOp := [.add, .sub, .mul, .div, .mod, .band, .bor, .bxor, .shl, .shr]

def allCmpOps : List CmpOp := [.eq, .ne, .lt, .le, .gt, .ge]

/-- 広げる向きの拡張が `Spec.Int.cast` と同じである -/
def extIsCast (wa w : Nat) : Bool :=
  [true, false].all fun s => (allBits wa).all fun a => ext s w a == Int.cast s w a

#guard extIsCast 4 4
#guard extIsCast 4 7

/-- 左右の型が同じときは、`Spec/Int.lean` の定義と同じ結果になる -/
def sameTypeIsInt (w : Nat) : Bool :=
  [true, false].all fun s =>
    (allBits w).all fun a => (allBits w).all fun b =>
      (allBinOps.all fun o =>
        let m := intBinop o s s (Sign.ofBool s) (Sign.ofBool s) w a b
        let i := Int.binop o s a b
        m.panic == i.panic && m.unspec == i.unspec && m.val == i.val) &&
      (allCmpOps.all fun o => gives (intCmp o s s (Sign.ofBool s) w a b) (Int.cmp o s a b))

#guard sameTypeIsInt 4

/-- 符号の有無が同じで幅の違う組は、数としての値で計算した結果と同じになる -/
def sameSignIsMath (wa wb : Nat) : Bool :=
  let w := max wa wb
  [true, false].all fun s =>
    (allBits wa).all fun a => (allBits wb).all fun b =>
      let x := mathVal s a
      let y := mathVal s b
      let run := fun (o : BinOp) => intBinop o s s (Sign.ofBool s) (Sign.ofBool s) w a b
      -- あふれない `+`、`-`、`*` は、数としての結果になる
      ((run .add).unspec || mathVal s (run .add).val == x + y) &&
      ((run .sub).unspec || mathVal s (run .sub).val == x - y) &&
      ((run .mul).unspec || mathVal s (run .mul).val == x * y) &&
      -- 除算と剰余は、ゼロへ向けて切り捨てた商と余りを、演算の幅に収めたものになる
      ((run .div).panic == (y == 0)) && ((run .mod).panic == (y == 0)) &&
      (y == 0 || ((run .div).val == BitVec.ofInt w (x.tdiv y) && (run .mod).val == BitVec.ofInt w (x.tmod y))) &&
      (allCmpOps.all fun o => gives (intCmp o s s (Sign.ofBool s) w a b) (mathCmp o x y))

#guard sameSignIsMath 4 6
#guard sameSignIsMath 6 4

/--
符号の有無が違う組で、除算、剰余、比較の値を規定する場合は、符号付きで行っても、符号なしで行っても、数としての値で行っても、結果が同じになる。
実行時エラーになるのは、右の値が `0` のときだけである。
-/
def mixedSignAgrees (wa wb : Nat) : Bool :=
  let w := max wa wb
  [(true, false), (false, true)].all fun (sa, sb) =>
    (allBits wa).all fun a => (allBits wb).all fun b =>
      let x := mathVal sa a
      let y := mathVal sb b
      let ea : BitVec w := ext sa w a
      let eb : BitVec w := ext sb w b
      let d := intBinop .div sa sb .undecided .undecided w a b
      let m := intBinop .mod sa sb .undecided .undecided w a b
      (d.panic == (y == 0)) && (m.panic == (y == 0)) &&
      (d.panic || d.unspec ||
        (d.val == (Int.binop .div true ea eb).val && d.val == (Int.binop .div false ea eb).val &&
          d.val == BitVec.ofInt w (x.tdiv y))) &&
      (m.panic || m.unspec ||
        (m.val == (Int.binop .mod true ea eb).val && m.val == (Int.binop .mod false ea eb).val &&
          m.val == BitVec.ofInt w (x.tmod y))) &&
      (allCmpOps.all fun o =>
        let c := intCmp o sa sb .undecided w a b
        c.unspec || (c.val == Int.cmp o true ea eb && c.val == Int.cmp o false ea eb && c.val == mathCmp o x y))

#guard mixedSignAgrees 4 4
#guard mixedSignAgrees 4 6
#guard mixedSignAgrees 6 4

/-- 符号付きの狭い型と符号なしの広い型の組でも、符号なしの狭い型と符号付きの広い型の組でも、あふれない `+`、`-`、`*` は2の補数の結果になる -/
def wrapIsPattern (wa wb : Nat) : Bool :=
  let w := max wa wb
  [(true, false), (false, true)].all fun (sa, sb) =>
    (allBits wa).all fun a => (allBits wb).all fun b =>
      let wideSigned := if wa ≥ wb then sa else sb
      let res := if wa == wb then Sign.undecided else Sign.ofBool wideSigned
      let ea : BitVec w := ext sa w a
      let eb : BitVec w := ext sb w b
      (intBinop .add sa sb res .undecided w a b).val == ea + eb &&
      (intBinop .sub sa sb res .undecided w a b).val == ea - eb &&
      (intBinop .mul sa sb res .undecided w a b).val == ea * eb

#guard wrapIsPattern 4 6
#guard wrapIsPattern 6 4
#guard wrapIsPattern 4 4

-- 10.2節: 整数は浮動小数の側の型へ昇格し、`float` と `double` の組は `double` になる
#guard opFormat (.int .int 0) (.flt .double 0) == Float.binary64
#guard opFormat (.flt .float 0) (.int .long 0) == Float.binary32
#guard opFormat (.int .ulong 0) (.flt .udouble 0) == Float.binary64
#guard opFormat (.flt .float 0) (.flt .double 0) == Float.binary64
#guard opFormat (.flt .udouble 0) (.flt .float 0) == Float.binary64
#guard opFormat (.flt .ufloat 0) (.flt .udouble 0) == Float.binary64
#guard opFormat (.flt .ufloat 0) (.flt .float 0) == Float.binary32

-- 整数は、正確に表せる値だけを昇格する（`16777217` は単精度では表せない）
#guard promote Float.binary32 (.int .int 16777216) == some 0x4B800000
#guard promote Float.binary32 (.int .int 16777217) == none
#guard promote Float.binary64 (.int .int 16777217) == some 0x4170000010000000
#guard promote Float.binary64 (.int .long 9007199254740993) == none
#guard promote Float.binary64 (.int .ulong 18446744073709551615) == none
#guard promote Float.binary64 (.int .long (-9223372036854775808)) == some 0xC3E0000000000000

-- 10.3節: `float` から `double` は値を保つ（同じ形式なら、ビット列をそのまま使う）
#guard promote Float.binary64 (.flt .float 0x3DCCCCCD) == some 0x3FB99999A0000000
#guard promote Float.binary64 (.flt .ufloat 0x3F800000) == some 0x3FF0000000000000
#guard promote Float.binary64 (.flt .double 0x3FB999999999999A) == some 0x3FB999999999999A
#guard promote Float.binary32 (.flt .float 0x3DCCCCCD) == some 0x3DCCCCCD

-- `int` と `double`: `1 + 0.1` は倍精度で計算する
#guard floatArith .add (.int .int 1) (.flt .double 0x3FB999999999999A) ==
  { unspec := false, fmt := Float.binary64, bits := 0x3FF199999999999A }
-- `int` と `float`: `1 + 16777216.0` は単精度で計算し、表せない和は仮数が偶数の側へ丸める
#guard floatArith .add (.int .int 1) (.flt .float 0x4B800000) ==
  { unspec := false, fmt := Float.binary32, bits := 0x4B800000 }
-- `float` と `double`: `16777216.0 + 1.0` は倍精度で計算する
#guard floatArith .add (.flt .float 0x4B800000) (.flt .double 0x3FF0000000000000) ==
  { unspec := false, fmt := Float.binary64, bits := 0x4170000010000000 }
-- `float` と `udouble` も、広い方の倍精度で計算する
#guard floatArith .add (.flt .float 0x4B800000) (.flt .udouble 0x3FF0000000000000) ==
  { unspec := false, fmt := Float.binary64, bits := 0x4170000010000000 }
-- 符号なしの整数は、符号なしの値として昇格する
#guard (floatArith .add (.int .uint 2147483648) (.flt .double 0)).bits == 0x41E0000000000000
#guard (floatArith .mul (.int .ulong 9223372036854775808) (.flt .double 0x3FE0000000000000)).bits == 0x43D0000000000000
-- 整数を正確に表せないときは規定しない
#guard (floatArith .add (.int .int 16777217) (.flt .float 0)).unspec == true
#guard (floatCmp .eq (.int .int 16777217) (.flt .float 0x4B800000)).unspec == true
#guard gives (floatCmp .eq (.int .int 16777217) (.flt .double 0x4170000010000000)) true
#guard gives (floatCmp .eq (.int .int 16777216) (.flt .double 0x4170000010000000)) false
-- 結果の型が負の値を入れない型になりうる組は、被演算子か結果が負になるときに規定しない
#guard (floatArith .sub (.int .int 1) (.flt .udouble 0x4000000000000000)).unspec == true
#guard (floatArith .add (.int .int (-1)) (.flt .ufloat 0x40000000)).unspec == true
#guard (floatCmp .lt (.flt .float 0xBF800000) (.flt .ufloat 0x40000000)).unspec == true
#guard (floatArith .add (.flt .float 0xBF800000) (.flt .udouble 0x4000000000000000)).unspec == true
#guard (floatArith .sub (.flt .ufloat 0x3F800000) (.flt .udouble 0x4000000000000000)).unspec == true
-- `ufloat` と `double` の組は、結果の型が `double` なので、負の値でも規定する（`-2.5 + 1.5` は `-1.0`）
#guard floatArith .add (.flt .double 0xC004000000000000) (.flt .ufloat 0x3FC00000) ==
  { unspec := false, fmt := Float.binary64, bits := 0xBFF0000000000000 }
#guard gives (floatCmp .lt (.flt .double 0xC004000000000000) (.flt .ufloat 0x3FC00000)) true
#guard floatArith .add (.int .int 1) (.flt .ufloat 0x40000000) ==
  { unspec := false, fmt := Float.binary32, bits := 0x40400000 }
-- 浮動小数のゼロ除算は実行時エラーにならない（整数の `0` も `0.0` へ昇格する）
#guard (floatArith .div (.flt .double 0x3FF8000000000000) (.int .int 0)).bits == 0x7FF0000000000000
#guard (floatArith .div (.int .int (-7)) (.flt .float 0)).bits == 0xFF800000
-- 比較は、昇格した後の値で行う
#guard gives (floatCmp .lt (.int .long 9007199254740991) (.flt .double 0x4340000000000000)) true
#guard gives (floatCmp .lt (.flt .float 0x3F800000) (.flt .double 0x3FF0000000000001)) true
#guard gives (floatCmp .ge (.int .utiny 200) (.flt .float 0x43480000)) true
#guard gives (floatCmp .ne (.flt .double 0x7FF8000000000000) (.int .int 0)) true

end CmVerify.Spec.Mixed.Test
