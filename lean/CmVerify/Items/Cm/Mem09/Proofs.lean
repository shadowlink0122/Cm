import CmVerify.Items.Cm.Mem09.Checks

/-!
# CM-MEM-09 の、証明の対象

`__sizeof__` と `__alignof__` の値を返すだけの関数が、10.17節の規則から求めた値と同じ定数を返すことを証明する。
`__sizeof__` の結果の型は `uint` なので、関数の戻り値の型も `uint` にする。
定理の右辺には、数を書かずに、`Spec.Layout.sizeOf` と `Spec.Layout.alignOf` に、enumの宣言を表す値を渡した式を書く。
-/

namespace CmVerify.Items.Cm.Mem09

open CmVerify.Spec

/-- 値を返すだけの関数（`align` が真なら `__alignof__`、偽なら `__sizeof__`） -/
def probe (e : Sum) (align : Bool) : ProofCase :=
  let name := (if align then "alignof_" else "sizeof_") ++ e.tag
  let (op, fn) := if align then ("__alignof__", "alignOf") else ("__sizeof__", "sizeOf")
  let source := s!"uint {name}() \{ return {op}({e.ty}); }"
  let value := (if align then Layout.alignOf else Layout.sizeOf) (Layout.Enum.ty e.variants)
  { name, decls := e.kind.base ++ [source], call := s!"println(\"\{{name}()}\");", binders := [], irArgs := []
    val := s!"(Spec.Layout.word 32 (Spec.Layout.{fn} {Layout.Enum.term e.variants}))", imports := ["CmVerify.Spec.Layout.Enum"]
    confirm := fun _ => value.map fun n =>
      { name := s!"confirm_{name}", decls := e.kind.base ++ [source], body := [s!"println(\"\{{name}()}\");"], expect := [Line.exact (toString n)] } }

/-- 大きさを証明するenum -/
def sizeTargets : List Sum := [bits8, bits16, bits64, refs, small, s12, only, s16, s20, mix, s40, huge, people, nest, arrays, longs, words, slices, plain,
  outer, deep, cell, unions, boxes]

/-- アライメントを証明するenum（大きさを規定しない `odd13` も、アライメントは決まる） -/
def alignTargets : List Sum := [bits8, bits64, mix, odd13, deep]

/-- 証明の対象 -/
def proofCases : List ProofCase := sizeTargets.map (probe · false) ++ alignTargets.map (probe · true)

-- 大きさの証明の対象は、大きさが決まっていて、8通り以上の違う値を含む
#guard sizeTargets.all fun e => (Layout.sizeOf (Layout.Enum.ty e.variants)).isSome
#guard (Gen.dedup (sizeTargets.map fun e => toString (Layout.sizeOf (Layout.Enum.ty e.variants)))).length ≥ 8
#guard alignTargets.all fun e => Layout.alignOf (Layout.Enum.ty e.variants) == some 4

end CmVerify.Items.Cm.Mem09
