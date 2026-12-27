import CmVerify.Items.Nat.RtSort01.Checks

/-!
# NAT-RT-SORT-01 の、列の置き場所の検査

並べる列が、確保した領域の途中から始まる場合や、列の後ろに使わない要素が残っている場合も確かめる。
並べた列は元の列と別の領域にあるので、元の列を消しても変わらない。
-/

namespace CmVerify.Items.Nat.RtSort01

open CmVerify.Gen
open CmVerify.Spec

/-- 置き場所の検査に使う型（要素の大きさが1、2、4、8バイトの型と、文字列） -/
def placeKinds : List Kind := ["utiny", "short", "float", "long", "text", "word"].map kindOf

/-- 元の列の長さ -/
def placeLength : Nat := 40

/-- 部分スライスの範囲（空の範囲、16個、17個、全体を含む） -/
def parts : List (Nat × Nat) := [(0, 0), (20, 20), (0, 1), (39, 40), (3, 5), (1, 17), (1, 18), (7, 40), (0, 39), (0, 40)]

/-- 全ての形の列を作り、1つの形につき1行を出力する -/
def placeCase (tag : String) (k : Kind) (rest : List String) (lines : List Nat → List Nat → List String) (computed : Bool) : ExecCase :=
  let name := s!"{tag}_{k.tag}"
  let n := placeLength
  written k name [s!"void {name}(int shape) \{\n    int n = {n};\n    {k.ty}[] xs = [];\n    for (int i = 0; i < n; i++) \{\n        xs.push(make_{k.tag}(rank_of(shape, i, n) as ulong, n as ulong));\n    }\n" ++ String.join (rest.map fun l => s!"    {l}\n") ++ "}"]
    [s!"for (int shape = 0; shape < {shapes.length}; shape++) \{", s!"    {name}(shape);", "}"]
    (if computed then shapes.flatMap fun s => let xs := (k.codes (ranks s n) n).1; lines xs (ranks s n) else [])

/-- 並べた列の数（順位の並びの一部から求める） -/
def sortedCodes (k : Kind) (rs : List Nat) : List Nat := (k.codes rs placeLength).2

def placeCases (computed : Bool) : List ExecCase := placeKinds.flatMap fun k =>
  let sum (var from_ : String) (pad : String) : List String := [s!"{pad}ulong {var} = 7;", s!"{pad}for ({k.ty} e in {from_}) \{", s!"{pad}    {var} = {var} * (31 as ulong) + code_{k.tag}(e);", s!"{pad}}"]
  [ -- 部分スライスを並べる。元の列は、範囲の外も中も変わらない
    placeCase "part" k ([intArray "starts" (parts.map (·.1)), intArray "ends" (parts.map (·.2)), "ulong all = 7;", s!"for (int i = 0; i < {parts.length}; i++) \{", s!"    {k.ty}[] ys = xs[starts[i]:ends[i]].sort();"] ++ sum "one" "ys" "    " ++ ["    all = all * (31 as ulong) + one + (ys.len() as ulong);", "}"] ++ sum "rest" "xs" "" ++ ["println(\"{all} {rest}\");"])
      (fun xs rs => [s!"{mix (parts.map fun (a, b) => mix (sortedCodes k ((rs.drop a).take (b - a))) + (b - a))} {mix xs}"]) computed,
    -- 取り除いた要素は、並べた列に現れない
    placeCase "popped" k (["for (int i = 0; i < 21; i++) {", "    xs.pop();", "}", "xs.remove(0);", s!"{k.ty}[] ys = xs.sort();"] ++ sum "made" "ys" "" ++ ["println(\"{ys.len()} {made}\");"])
      (fun _ rs => [s!"18 {mix (sortedCodes k ((rs.take 19).drop 1))}"]) computed,
    -- 元の列を書き換えて消しても、並べた列は変わらない
    placeCase "kept" k ([s!"{k.ty}[] ys = xs.sort();", "for (int i = 0; i < n; i++) {", s!"    xs[i] = make_{k.tag}((n - 1 - i) as ulong, n as ulong);", "}", "xs.clear();", "for (int i = 0; i < 2 * n; i++) {", s!"    xs.push(make_{k.tag}((i / 2) as ulong, n as ulong));", "}"] ++ sum "made" "ys" "" ++ ["println(\"{ys.len()} {made} {xs.len()}\");"])
      (fun _ rs => [s!"40 {mix (sortedCodes k rs)} 80"]) computed ]

end CmVerify.Items.Nat.RtSort01
