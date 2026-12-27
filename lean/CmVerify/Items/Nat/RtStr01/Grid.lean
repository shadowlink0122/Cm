import CmVerify.Items.Nat.RtStr01.Ops

/-!
# NAT-RT-STR-01 の、置き場所と操作の組

1つの検査は、1つの置き場所と1つの操作について、内容の表の全てを確かめる。

- `<置き場所>_<操作>`: NULを含まない内容（Cの側に置くときは、NULを含む並びも置き、最初のNULまでが内容になることを確かめる）
- `nul_<置き場所>_<操作>`: 埋め込みのNULを含む内容（Cmの側で作る方法だけ）
-/

namespace CmVerify.Items.Nat.RtStr01

open CmVerify.Gen
open CmVerify.Spec

/-- どの検査にも要る宣言 -/
def common : List String := [cDecl, viewDecl]

/-- 1つの置き場所と1つの操作の検査（文書から出力が決まらない内容は、飛ばす。1つも決まらない組は、作らない） -/
def gridCase (pre : String) (p : Place) (o : Op) (es : List Entry) : Option ExecCase :=
  let rows := es.zipIdx.filterMap fun (e, i) => (o.expect e.text e.part).map (i, ·)
  let head := if rows.length == es.length then s!"for (int i = 0; i < {es.length}; i++) \{" else "for (int i in picks) {"
  let use := if rows.length == es.length then [] else [s!"int[{rows.length}] picks = [{", ".intercalate (rows.map fun (i, _) => toString i)}];"]
  if rows.isEmpty then none else some (written s!"{pre}{p.tag}_{o.tag}" (common ++ opTypes ++ tables es ++ p.decls ++ [o.decl])
    (use ++ [head, "    string raw = raw_of(i);"] ++ p.pre.map ("    " ++ ·) ++ [s!"    op_{o.tag}({p.expr}, part_of(i), same_of(i));", "}"]) (rows.flatMap (·.2)))

/-- 要素のゼロ値は、フィールドのゼロ値と同じ作りなので、操作を絞る -/
def elementOps : List String := ["len", "upper", "replace_to", "concat_self", "interpolate", "equal", "to_c"]

/-- 置き場所ごとの検査（まとまりの名前と検査） -/
def grid : List (String × List ExecCase) :=
  ownPlaces.map (fun p => (p.tag, ops.filterMap fun o => gridCase "" p o (plains.map entryOf))) ++
  foreignPlaces.map (fun p => (p.tag, ops.filterMap fun o => gridCase "" p o (plains.map entryOf ++ cutEntries))) ++
  zeroPlaces.map (fun p => (p.tag, (ops.filter fun o => p.tag != "element" || elementOps.contains o.tag).filterMap fun o => gridCase "" p o [entryOf ⟨"", "z"⟩])) ++
  -- NULを含むリテラルは、置き場所によって途中で切れることがあるので、使わない（`CM-OP-12` で確かめる）
  (ownPlaces.filter (·.tag != "literal")).map fun p => (s!"nul-{p.tag}", ops.filterMap fun o => gridCase "nul_" p o (withNuls.map entryOf))

end CmVerify.Items.Nat.RtStr01
