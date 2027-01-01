import CmVerify.Items.Cm.Mem10.Extras

/-!
# CM-MEM-10 の、証明の対象

`__sizeof__` と `__alignof__` の値を返すだけの関数が、10.17節の規則から求めた値と同じ定数を返すことを証明する。
`__sizeof__` の結果の型は `uint` なので、関数の戻り値の型も `uint` にする。
定理の右辺には、数を書かずに、`Spec.Layout.sizeOf` と `Spec.Layout.alignOf` に、ユニオンの宣言を表す値を渡した式を書く。
-/

namespace CmVerify.Items.Cm.Mem10

open CmVerify.Spec

/-- 値を返すだけの関数（`align` が真なら `__alignof__`、偽なら `__sizeof__`。`term` は、型 `lay` を表すLeanの式） -/
def probe (tag ty term : String) (lay : Layout.Ty) (decls : List String) (align : Bool) : ProofCase :=
  let name := (if align then "alignof_" else "sizeof_") ++ tag
  let (op, fn) := if align then ("__alignof__", "alignOf") else ("__sizeof__", "sizeOf")
  let source := s!"uint {name}() \{ return {op}({ty}); }"
  let value := (if align then Layout.alignOf else Layout.sizeOf) lay
  { name, decls := decls ++ [source], call := s!"println(\"\{{name}()}\");", binders := [], irArgs := []
    val := s!"(Spec.Layout.word 32 (Spec.Layout.{fn} {term}))", imports := ["CmVerify.Spec.Layout.Union"]
    confirm := fun _ => value.map fun n =>
      { name := s!"confirm_{name}", decls := decls ++ [source], body := [s!"println(\"\{{name}()}\");"], expect := [Line.exact (toString n)] } }

def probeUnion (align : Bool) (u : Union) : ProofCase := probe u.tag u.name (Layout.Union.term u.variants) u.lay u.kind.base align

/-- ユニオンのフィールドを持つ構造体 -/
def probeHold (align : Bool) (u : Union) : ProofCase :=
  let t := Layout.Union.term u.variants
  let (tiny, short, long) := ((Layout.Ty.prim .tiny).term, (Layout.Ty.prim .short).term, (Layout.Ty.prim .long).term)
  probe s!"hold_{u.tag}" s!"Hold_{u.tag}" s!"(Spec.Layout.Ty.struct [{tiny}, {t}, {short}, {t}, {long}])" (.struct u.holdFields) (u.kind.base ++ [u.holdDecl]) align

/-- 大きさを証明するユニオン -/
def sizeTargets : List Union := [bits8, refs, s12, s16, s20, mix, s40, huge, nest, trios, grids, cell, outer, shaped]

/-- アライメントを証明するユニオン（大きさを規定しない `odd13` も、アライメントは決まる） -/
def alignTargets : List Union := [bits64, odd13, cell]

/-- 証明の対象 -/
def proofCases : List ProofCase := sizeTargets.map (probeUnion false) ++ alignTargets.map (probeUnion true) ++ [probeHold false mix, probeHold true s12]

-- 大きさの証明の対象は、大きさが決まっていて、8通り以上の違う値を含む
#guard sizeTargets.all fun u => (Layout.sizeOf u.lay).isSome
#guard (Gen.dedup (sizeTargets.map fun u => toString (Layout.sizeOf u.lay))).length ≥ 8
#guard alignTargets.all fun u => Layout.alignOf u.lay == some 4

end CmVerify.Items.Cm.Mem10
