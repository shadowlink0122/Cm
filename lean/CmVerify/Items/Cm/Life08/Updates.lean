import CmVerify.Items.Cm.Life08.Kinds
import CmVerify.Spec.Compound
import CmVerify.Spec.Step
import CmVerify.Spec.Text

/-!
# CM-LIFE-08 の、`static` 変数を書き換える形の検査

書き込みの形（代入、複合代入、`++` と `--`、フィールド、要素、メソッド、ポインタ越し）を、呼び出しごとに1つずつ通し、毎回、変数の全体を出力する。
-/

namespace CmVerify.Items.Cm.Life08

open CmVerify.Gen
open CmVerify.Spec

/-! ## 整数 -/

/-- 整数の変数を書き換える文（実引数の番号の順。`c` は、型を付けたリテラルを作る） -/
def intOps (t : IntTy) : List (String × (Int → Res Int)) :=
  let c := fun (v : Int) => intLit t.name v
  let bin := fun (op : BinOp) (v : Int) (x : Int) => Compound.intInt op t t x v
  [ ("s++;", Step.intStoredOf .inc t), ("++s;", Step.intStoredOf .inc t), ("s--;", Step.intStoredOf .dec t), ("--s;", Step.intStoredOf .dec t),
    (s!"s = s + {c 3};", bin .add 3), (s!"s += {c 5};", bin .add 5), (s!"s -= {c 9};", bin .sub 9), (s!"s ^= {c 85};", bin .bxor 85),
    (s!"s /= {c 3};", bin .div 3), (s!"s *= {c 2};", bin .mul 2), (s!"s |= {c 9};", bin .bor 9), (s!"s <<= {c 1};", bin .shl 1),
    (s!"s >>= {c 2};", bin .shr 2), (s!"s &= {c 61};", bin .band 61), (s!"s %= {c 7};", bin .mod 7) ]

/-- 番号の文を行う（番号が文の数以上なら、何もしない） -/
def intStep (t : IntTy) (s k : Int) : Res Int :=
  match (intOps t)[k.toNat]? with
  | some (_, f) => f s
  | none => { panic := false, unspec := false, val := s }

/-- 番号で選んだ文を行う本体 -/
def dispatch (stmts : List String) : String := " ".intercalate (stmts.zipIdx.map fun (s, i) => s!"if (k == {i}) \{ {s} }")

/-- 整数の型の変数へ、書き込みの形を1回ずつ通す検査 -/
def updateCase (t : IntTy) : ExecCase :=
  let first := (intValues t).headD 0
  let n := (intOps t).length
  seqCase s!"update_{t.name}" [s!"{t.name} update_{t.name}(int k) \{ static {t.name} s = {intLit t.name first}; {dispatch ((intOps t).map (·.1))} return s; }"]
    (fun a => hole s!"update_{t.name}({a})") (Static.always first fun s a => let v := (intStep t s a).val; (v, toString v)) ((List.range (n + 1)).map (Int.ofNat ·))

-- どの型でも、書き込みの列の途中の値は、全て仕様が定めている
#guard IntTy.arith.all fun t =>
  ((List.range (intOps t).length).foldl (init := ((intValues t).headD 0, true)) fun (s, ok) k =>
    let r := intStep t s (Int.ofNat k)
    (r.val, ok && !r.panic && !r.unspec)).2

/-! ## 浮動小数と文字列 -/

/-- 浮動小数の書き込みの形（値は `0.25` を単位とする整数で持ち、どの値も正確に表せる） -/
def floatOps : List (String × (Int → Int)) :=
  [("s = s + 0.5;", (· + 2)), ("s = s * 2.0;", (· * 2)), ("s += 0.25;", (· + 1)), ("s -= 1.0;", (· - 4)), ("s *= 4.0;", (· * 4)), ("s /= 2.0;", (· / 2))]

/-- 浮動小数の型の変数へ、書き込みの形を1回ずつ通す検査（`first` は初期の値の式で、`quarters` は、その値を4倍した整数） -/
def floatUpdateCase (ty first : String) (quarters : Int) : ExecCase :=
  seqCase s!"update_{ty}" [s!"long update_{ty}(int k) \{ static {ty} s = {first}; {dispatch (floatOps.map (·.1))} double d = s as double; return (d * 4.0) as long; }"]
    (fun a => hole s!"update_{ty}({a})")
    (Static.always quarters fun (s : Int) (a : Int) => let v := (floatOps[a.toNat]?.map (·.2 s)).getD s; (v, toString v)) [0, 1, 2, 3, 4, 5, 6, 5, 0]

/-- 文字列を伸ばす検査（`=` と `+` を交互に使い、最後は長さも出力する） -/
def textUpdateCase : ExecCase :=
  seqCase "update_string" ["string update_string(string t, bool front) { static string s = \"<\"; if (front) { s = t + s; } else { s = s + t; } return \"{s.len()} \" + s; }"]
    (fun (a : String × Bool) => s!"update_string(\"{a.1}\", {a.2})")
    (Static.always "<" fun s (t, front) => let v := if front then Text.concat t s else Text.concat s t; (v, s!"{Text.len v} {v}"))
    [("a", false), ("bc", false), ("", false), ("日本", false), ("z", true), ("0123456789012345678901234567890123456789", false), ("!", true)]

/-! ## 構造体と配列（書いた場所だけが変わる） -/

/-- 場所の並びを持つ変数へ、番号ごとに1つの場所を書き換える検査（書き込みごとに、全ての場所を出力する） -/
def slotsCase (name ty init : String) (decls : List String) (slots : List Int) (view : List String) (writes : List (String × Nat × Int)) (zero : Bool := false) : ExecCase :=
  seqCase s!"slots_{name}" (decls ++ [s!"string slots_{name}(int k) \{ static {ty} s{if zero then "" else " = " ++ init}; {dispatch (writes.map (·.1))} return {joined view}; }"])
    (fun (a : Int) => s!"slots_{name}({a})")
    (Static.always slots fun s a =>
      let v := match writes[a.toNat]? with
        | some (_, i, d) => s.set i (s.getD i 0 + d)
        | none => s
      (v, " ".intercalate (v.map toString)))
    ((99 :: (List.range writes.length ++ [99, 0])).map (Int.ofNat ·))

/-- 書き込みの形ごとに、構造体のフィールドと配列の要素の全ての場所を通す検査 -/
def slotCases : List ExecCase := [
  slotsCase "struct" "Rec" "Rec{a: 100, b: 5000000000, c: 300, d: -7}" ["struct Rec { utiny a; long b; short c; int d; }"] [100, 5000000000, 300, -7] ["s.a", "s.b", "s.c", "s.d"]
    [("s.a = s.a + (3 as utiny);", 0, 3), ("s.b += 5000000001 as long;", 1, 5000000001), ("s.c++;", 2, 1), ("s.d--;", 3, -1), ("++s.a;", 0, 1),
     ("s.b = s.b - (1 as long);", 1, -1), ("s.c -= 400 as short;", 2, -400), ("s.d += 70000;", 3, 70000)],
  slotsCase "method" "Acc" "Acc{lo: 1, hi: 5000000000}"
    ["struct Acc { int lo; long hi; }",
     "impl Acc { void add(int d) { self.lo = self.lo + d; } void raise(long d) { self.hi += d; } void bump() { self.lo++; self.add(6); } }"] [1, 5000000000] ["s.lo", "s.hi"]
    [("s.add(10);", 0, 10), ("s.raise(6000000000);", 1, 6000000000), ("s.bump();", 0, 7), ("s.raise(-1 as long);", 1, -1), ("s.add(-20);", 0, -20)],
  slotsCase "array" "int[5]" "[1, 20, 300, 4000, 50000]" [] [1, 20, 300, 4000, 50000] ((List.range 5).map fun i => s!"s[{i}]")
    [("s[0] = s[0] + 5;", 0, 5), ("int i = 4; s[i] += 7;", 4, 7), ("s[2]++;", 2, 1), ("int j = 1; s[j]--;", 1, -1), ("++s[3];", 3, 1), ("s[4] -= 100000;", 4, -100000)],
  slotsCase "arrayzero" "long[4]" "" [] [0, 0, 0, 0] ((List.range 4).map fun i => s!"s[{i}]")
    [("s[3] = s[3] + (5000000000 as long);", 3, 5000000000), ("s[0] += 1 as long;", 0, 1), ("s[2]--;", 2, -1), ("s[1]++;", 1, 1)] true,
  slotsCase "small" "tiny[4]" "[1, 2, 3, 4]" [] [1, 2, 3, 4] ((List.range 4).map fun i => s!"s[{i}]")
    [("s[0] = s[0] + (5 as tiny);", 0, 5), ("s[1]++;", 1, 1), ("s[2] += 100 as tiny;", 2, 100), ("s[3]--;", 3, -1), ("s[0] -= 100 as tiny;", 0, -100)],
  slotsCase "grid" "int[2][3]" "[[1, 2], [30, 40], [500, 600]]" [] [1, 2, 30, 40, 500, 600] ["s[0][0]", "s[0][1]", "s[1][0]", "s[1][1]", "s[2][0]", "s[2][1]"]
    [("s[0][1] = s[0][1] + 5;", 1, 5), ("s[1][0] += 7;", 2, 7), ("int r = 2; int c = 1; s[r][c]++;", 5, 1), ("s[2][0]--;", 4, -1)],
  slotsCase "deep" "Deep" "Deep{p: Pt{x: 1, y: 2}, ps: [Pt{x: 3, y: 4}, Pt{x: 5, y: 6}]}" ["struct Pt { int x; long y; }", "struct Deep { Pt p; Pt[2] ps; }"] [1, 2, 3, 4, 5, 6]
    ["s.p.x", "s.p.y", "s.ps[0].x", "s.ps[0].y", "s.ps[1].x", "s.ps[1].y"]
    [("s.p.y = s.p.y + (5000000000 as long);", 1, 5000000000), ("s.ps[1].x += 9;", 4, 9), ("s.p.x++;", 0, 1), ("s.ps[0].y -= 3 as long;", 3, -3),
     ("int n = 1; s.ps[n].y++;", 5, 1), ("Pt t = Pt{x: s.ps[0].x + 1, y: s.ps[0].y}; s.ps[0] = t;", 2, 1)],
  slotsCase "pointer" "int[3]" "[10, 20, 30]" ["void add_to(int* p, int d) { *p = *p + d; }", "void add_both(int* p, int* q) { *p = *p + 1; *q = *q + 0; }"] [10, 20, 30] ["s[0]", "s[1]", "s[2]"]
    [("add_to(&s[0], 5);", 0, 5), ("add_to(&s[2], -7);", 2, -7), ("int m = 1; add_to(&s[m], 100);", 1, 100), ("add_both(&s[1], &s[0]);", 1, 1)]]

/-- 書き込みの形の検査 -/
def updateCases : List ExecCase := IntTy.arith.map updateCase ++ ["float", "ufloat"].map (floatUpdateCase · "2.5" 10) ++
  -- 64ビットの型は、途中の値の全てが、32ビットの型では正確に表せない値から始める
  ["double", "udouble"].map (floatUpdateCase · "16777217.25" 67108869) ++ [textUpdateCase] ++ slotCases

end CmVerify.Items.Cm.Life08
