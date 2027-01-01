import CmVerify.Items.Cm.Conv02.Cases

/-!
# CM-CONV-02 への追加: 範囲の外の浮動小数と、NaNを、整数へ変換した値

`docs/architecture/codegen-native/numeric-and-casts.md` は、浮動小数から整数への `as` を、次のように定めている。

- 小数部を切り捨てた値が変換先の型の範囲の外にあるときは、近い方の端の値（最大値か最小値）になる
- NaNは `0` になる

元の `CM-CONV-02` は、この値を比べない（出力の形だけを見る）。
ここでは、範囲の外の値だけを集めて、結果の値を確かめる。
変換を通す経路は、元の項目と同じである（`CmVerify/Items/Cm/Conv02/Cases.lean`）。
加えて、`as` を書かずに整数の変数へ入れる形（縮小の警告が出る）と、整数を `float` へ丸めてから整数へ戻す形も確かめる。

| 名前の始まり | 形 |
|---|---|
| `out_run_` | 変換だけを行う関数に、配列の値を渡す（実行時の変換） |
| `out_arg_` | 同じ関数に、定数の実引数を渡す |
| `out_store_` | `as` を書かずに、整数の変数へ入れる |
| `out_lit_`、`out_let_`、`out_var_`、`out_const_`、`out_global_`、`out_init_` | 定数を変換する（元の項目の `lit_` などと同じ形） |
-/

namespace CmVerify.Items.Cm.Conv02Saturate

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float
open CmVerify.Items.Cm.Conv02

/-- 範囲の外の値を近い方の端の値にし、NaNを `0` にする変換 -/
def saturate (src : FloatTy) (dst : IntTy) (bits : Nat) : Int :=
  match truncate src.fmt bits with
  | some v => max dst.minVal (min dst.maxVal v)
  | none => if isNaN src.fmt bits then 0 else if isNeg src.fmt bits then dst.minVal else dst.maxVal

-- `3000000000.0` を `int` へ変換すると、最大値になる
#guard saturate .double .int 0x41E65A0BC0000000 == 2147483647
-- `-1.0` を `uint` へ変換すると、`0` になる
#guard saturate .double .uint 0xBFF0000000000000 == 0
#guard saturate .double .tiny 0xC072C00000000000 == -128
#guard saturate .float .long 0x7F800000 == 9223372036854775807
#guard saturate .float .long 0xFF800000 == -9223372036854775808
#guard saturate .float .int 0x7FC00000 == 0

/-- 変換の並びの結果（最後の変換だけが、浮動小数から整数への変換である） -/
def value (r : Route) (x : Num) : Option Int :=
  match r.steps.reverse with
  | .int d :: before =>
    match ({ r with steps := before.reverse } : Route).apply x with
    | .val (.flt s bits) => some (saturate s d bits)
    | _ => none
  | _ => none

/-- 元の項目が値を規定しない、範囲の外の値かどうか -/
def outside (r : Route) (x : Num) : Bool := !r.specified x && (value r x).isSome

def lines (r : Route) (xs : List Num) : List Line :=
  xs.map fun x => Line.exact (((value r x).map toString).getD "?") (what r x)

/-- 元の項目の検査を、範囲の外の値で作り直す -/
def remake (path : String) (r : Route) (xs : List Num) (mk : Route → String → List Num → ExecCase) : List ExecCase :=
  let ys := xs.filter (outside r)
  if ys.isEmpty then [] else [{ mk r "_out" ys with name := s!"out_{path}_{r.tag}", expect := lines r ys }]

/-- `as` を書かずに、整数の変数へ入れる検査 -/
def storeCase (r : Route) (suffix : String) (xs : List Num) : ExecCase :=
  let fn := s!"store_{r.tag}{suffix}"
  { name := fn
    decls := r.src.loadDecls ++ [s!"{r.dst.name} {fn}({r.src.name} a) \{ {r.dst.name} r = a; return r; }"]
    body := xs.map fun x => s!"println(\"\{{fn}({r.src.load x.store})}\");"
    expect := [] }

/-- 変換先の整数の型 -/
def targets : List IntTy := IntTy.arith ++ IntTy.sized

/-- 実行時の値で変換する検査（`float`、`double`、`ufloat`、`udouble` から） -/
def runCases (level : Level) (seed : Nat) (s : FloatTy) : List ExecCase :=
  targets.flatMap fun d =>
    let r : Route := { src := .flt s, steps := [.int d] }
    remake "run" r (runtimeValues r.src level seed) (fun r _ xs => loopCase r xs) ++
    remake "arg" r (argValues r) argCase ++
    remake "store" r (argValues r) storeCase

/-- リテラルで書ける、範囲の外の値 -/
def written (s : FloatTy) (r : Route) : List Num :=
  ((floatConsts s r).map (Num.flt s)).filter (·.writable)

/-- 定数を変換する検査（`float` と `double` から） -/
def constCases (s : FloatTy) : List ExecCase :=
  targets.flatMap fun d =>
    let r : Route := { src := .flt s, steps := [.int d] }
    (["lit", "let", "var", "const", "global", "init"].zip constPaths).flatMap fun (n, mk) => remake n r (written s r) mk

/-- 整数を `float` か `double` へ丸めると、元の型の範囲を超える値になる式 -/
def roundCases : List ExecCase :=
  ([(.int, .float), (.uint, .float), (.long, .float), (.ulong, .float), (.long, .double), (.ulong, .double)] : List (IntTy × FloatTy)).flatMap fun (t, f) =>
    let r : Route := { src := .int t, steps := [.flt f, .int t] }
    let xs := [Num.int t t.maxVal, .int t (t.maxVal - 1)]
    remake "run" r xs (fun r _ xs => loopCase r xs) ++
    (["lit", "let", "var", "const", "global", "init"].zip constPaths).flatMap fun (n, mk) => remake n r xs mk

def batches (level : Level) (seed : Nat) : List Batch :=
  (FloatTy.all.map fun s => ({ name := s!"out-{s.name}", cases := runCases level seed s } : Batch)) ++
  ([.float, .double].map fun s => ({ name := s!"out-const-{FloatTy.name s}", cases := constCases s } : Batch)) ++
  [{ name := "out-round", cases := roundCases }]

def item : Item := { id := "CM-CONV-02", minCases := 282, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Conv02Saturate
