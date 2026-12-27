import CmVerify.Items.Nat.RtFmt02.Values

/-!
# NAT-RT-FMT-02 の、値の範囲の全体の検査

ビットの並びを奇数の倍数で散らばらせて、`double` と `float` の値を選ぶ。

- `sweep_any_`: 全ての指数の値（NaN、無限大、非正規化数を含む）を、既定の表記と科学記法で整形する
- `sweep_near_`: 指数が -40 から 60 の値を、小数点以下の桁数の指定と、幅の指定で整形する（`-0.0` は現れない）

整形した文字列は、128個ずつの検査値にして比べる。
既定の表記が文書から決まらない、`2^24` 以上で `10^15` より小さい `float` の値は、両方のプログラムで読み飛ばす。
-/

namespace CmVerify.Items.Nat.RtFmt02

open CmVerify.Gen
open CmVerify.Spec

/-- 値を散らばらせるための奇数 -/
def step : Nat := 11400714819323198485

/-- `i` 番目のビットの並びと、同じ値を求めるCmの式（`raw` は、`i` と `step` の積の下位の64ビット） -/
structure Source where
  tag : String
  bits : Nat → Nat
  expr : String

/-- 全ての指数の値 -/
def anyBits (t : Ty) : Source := { tag := "any", bits := fun i => (i * step % 2 ^ 64) >>> (64 - t.format.width), expr := s!"raw >> {64 - t.format.width}" }

/-- 指数が -40 から 60 の値（符号は、`i` の偶奇で決める） -/
def nearBits (t : Ty) : Source :=
  let f := t.format
  { tag := "near", bits := fun i => (i * step % 2 ^ 64) >>> (64 - f.fw) + (f.bias - 40 + i * 37 % 101) * 2 ^ f.fw + i % 2 * 2 ^ (f.ew + f.fw)
    expr := s!"(raw >> {64 - f.fw}) + ((({f.bias - 40} + i * 37 % 101) as ulong) << {f.fw}) + (((i % 2) as ulong) << {f.ew + f.fw})" }

/-- 既定の表記が決まらない、`float` の大きい整数の値の範囲にあるか -/
def skipped (t : Ty) (s : Format.Spec) (bits : Nat) : Bool :=
  t.format.fw < 30 && s.prec.isNone && s.kind.isNone && match Float.decode t.format bits with
    | .fin _ m e => let (num, den) := Float.toRat false m e; num ≥ (2 ^ 24 * den : Nat) && num < (10 ^ 15 * den : Nat)
    | _ => false

/-- `i` 番目までの値を順に整形して、128個ずつの検査値を出力する検査 -/
def sweepCase (blocks : Nat) (t : Ty) (src : Source) (tag : String) (s : Format.Spec) : ExecCase :=
  let name := s!"sweep_{src.tag}_{t.name}_{tag}"
  let guard := if t.format.fw < 30 && s.prec.isNone && s.kind.isNone then "            double a = v as double;\n            if (a < 0.0) {\n                a = -a;\n            }\n            if (a >= 16777216.0 && a < 1000000000000000.0) {\n                continue;\n            }\n" else ""
  written name
    [t.ofBits, mixDecl, s!"void {name}() \{\n    for (int b = 0; b < {blocks}; b++) \{\n        uint h = 7;\n        for (int k = 0; k < 128; k++) \{\n            int i = b * 128 + k;\n            ulong raw = (i as ulong) * ({step} as ulong);\n            {t.name} v = {t.name}_of(({src.expr}) as {t.carrier});\n{guard}            string s = \"{hole "v" s}\";\n            h = mix(h, s);\n        }\n        println(\"\{b} \{h}\");\n    }\n}"]
    [s!"{name}();"]
    ((List.range blocks).map fun (b : Nat) => s!"{b} {(List.range 128).foldl (fun h (k : Nat) => let v := src.bits (b * 128 + k); if skipped t s v then h else mix h ((t.textOf s v).getD "?")) (7 : UInt32)}")

def sweepCases (blocks : Nat) : List ExecCase := [double, float].flatMap fun t =>
  ([("plain", {}), ("sci0", sci 0), ("sci2", sci 2), ("sci6", { kind := some .scientific }), ("sci16", sci 16), ("sci_wide", { width := 30, align := some ('*', .center), prec := some 5, kind := some .scientific })] : List (String × Format.Spec)).map (fun (tag, s) => sweepCase blocks t (anyBits t) tag s) ++
  ([("plain", {}), ("fix0", fixed 0), ("fix1", fixed 1), ("fix2", fixed 2), ("fix6", fixed 6), ("fix15", fixed 15), ("fix20", fixed 20), ("fix_wide", { width := 24, prec := some 3 }), ("fix_zero", { width := 24, zero := true, prec := some 2 })] : List (String × Format.Spec)).map fun (tag, s) => sweepCase blocks t (nearBits t) tag s

end CmVerify.Items.Nat.RtFmt02
