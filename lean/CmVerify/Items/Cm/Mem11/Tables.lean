import CmVerify.Items.Cm.Mem11.Script

/-!
# CM-MEM-11 の、表から作る検査

- 値の型の表（幅の違う葉を隣に置いた構造体、構造体の配列、配列を持つ構造体の配列、多次元の配列）
- 左辺の根元の書き方の全てと、経路の形の組（`root_`）
- 葉の型の全てと、置き場所の組（`leaf_` はフィールド、`item_` は配列の要素）
- 複合代入、`++`、`--`（`op_`、`scale_`）
- 全ての葉を順に書き換える検査（`each_`）、構造体と配列の全体の代入（`whole_`）、配列から始まる左辺（`array_`）、添字の書き方（`index_`）
- 疑似乱数で、型、経路、値、代入の種類を選ぶ検査（`random_`）
-/

namespace CmVerify.Items.Cm.Mem11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Place (Step Path)

/-- `mids.1.tag` の形の文字列を、経路にする（数字だけの段は添字） -/
def path (s : String) : Path :=
  (s.splitOn ".").map fun w => match w.toNat? with
    | some i => .index i
    | none => .field w

def tiny : Ty := .leaf (.num .tiny)
def utiny : Ty := .leaf (.num .utiny)
def short : Ty := .leaf (.num .short)
def ushort : Ty := .leaf (.num .ushort)
def int : Ty := .leaf (.num .int)
def long : Ty := .leaf (.num .long)

/-- 幅の違う整数を隣に置いた構造体（詰め物が入る） -/
def leafTy : Ty := .struct "Leaf" [("t", tiny), ("l", long), ("s", short), ("i", int)]
/-- 構造体の配列を持つ構造体 -/
def midTy : Ty := .struct "Mid" [("leaves", .array leafTy 2), ("tag", int)]
/-- 配列を持つ構造体の配列を持つ構造体 -/
def topTy : Ty := .struct "Top" [("pad", tiny), ("mid", midTy), ("mids", .array midTy 3), ("flag", .leaf .bool)]

/-- フィールドだけを5段重ねた構造体（どの段でも、前後に幅の違うフィールドを置く） -/
def chainTy : Ty :=
  let five := Ty.struct "Five" [("x", tiny), ("w", ushort), ("y", tiny)]
  let four := Ty.struct "Four" [("x", short), ("v", long), ("five", five), ("y", tiny)]
  let three := Ty.struct "Three" [("x", utiny), ("four", four), ("y", int)]
  let two := Ty.struct "Two" [("x", ushort), ("three", three), ("y", utiny)]
  .struct "Chain" [("x", .leaf .bool), ("two", two), ("y", short)]

/-- 構造体の2次元の配列（正方でない）と、数の2次元の配列を持つ構造体 -/
def boardTy : Ty :=
  let tile := Ty.struct "Tile" [("r", utiny), ("v", .array ushort 2)]
  .struct "Board" [("head", tiny), ("tiles", .array (.array tile 3) 2), ("grid", .array (.array short 2) 3), ("mark", .leaf (.num .char))]

/-- 狭い型と広い型が隣り合う、葉の型の並び -/
def mixed : List Kind :=
  let narrow : List Kind := [.num .tiny, .num .utiny, .bool, .num .char, .num .short, .num .ushort, .num .int, .num .uint, .float]
  let wide : List Kind := [.num .long, .double, .text, .ref, .num .ulong, .udouble, .tone, .ufloat, .num .isize, .num .usize]
  (narrow.zip wide).flatMap (fun (a, b) => [a, b]) ++ narrow.drop wide.length ++ wide.drop narrow.length

/-- 文書に出てくる葉の型の全てを、フィールドに持つ構造体の、配列の配列 -/
def rigTy : Ty :=
  let every := Ty.struct "Every" (mixed.map fun k => ("f_" ++ k.tag, .leaf k))
  let nest := Ty.struct "Nest" [("head", utiny), ("cells", .array every 2), ("tail", short)]
  .struct "Rig" [("on", .leaf .bool), ("nests", .array nest 2), ("tail", tiny)]

/-- 葉の型 `k` の配列を持つ構造体の配列 -/
def shelfTy (k : Kind) : Ty :=
  let rack := Ty.struct s!"Rack_{k.tag}" [("pad", tiny), ("xs", .array (.leaf k) 3), ("tail", short)]
  .struct s!"Shelf_{k.tag}" [("pad", ushort), ("racks", .array rack 2), ("tail", tiny)]

/-- 書き方を順に変える代入（`=`）の並び -/
def sets (ps : List String) : List Act := ps.zipIdx.map fun (p, i) => { path := path p, op := .set (i % 3) }

/-- 根元の書き方の名前の全て -/
def rootTags : List String := (structRoots leafTy "x").map (·.tag)

/-- 根元の書き方の全てと、3つの型の、深さの違う経路 -/
def rootCases : List ExecCase := rootTags.zipIdx.flatMap fun (tag, i) =>
  [onRoot "root_top" topTy tag (sets ["mids.1.leaves.1.s", "mid.tag", "mids.2.leaves.0.l", "mids.0.tag", "mid.leaves.1.t", "flag"]) i,
   onRoot "root_chain" chainTy tag (sets ["two.three.four.five.w", "two.three.x", "two.three.four.v", "two.three.y", "two.three.four.y", "y"]) i,
   onRoot "root_board" boardTy tag (sets ["tiles.1.2.v.0", "grid.2.1", "tiles.0.1.r", "tiles.1.0.v.1", "grid.1.0", "mark"]) i]

/-- 葉の型を変える検査で使う根元 -/
def leafRoots : List String := ["local", "arrow", "self", "global"]

/-- 葉の型ごとの、構造体のフィールドへの代入 -/
def leafCases : List (List ExecCase) := leafRoots.zipIdx.map fun (tag, i) => Kind.basic.map fun k =>
  onRoot s!"leaf_{k.tag}" rigTy tag (sets [s!"nests.1.cells.0.f_{k.tag}", s!"nests.0.cells.1.f_{k.tag}", s!"nests.1.cells.1.f_{k.tag}"]) i

/-- 葉の型ごとの、配列の要素への代入 -/
def itemCases : List ExecCase := Kind.all.flatMap fun k => leafRoots.zipIdx.map fun (tag, i) =>
  onRoot s!"item_{k.tag}" (shelfTy k) tag (sets ["racks.0.xs.2", "racks.1.xs.0", "racks.1.xs.1"]) i

/-- 整数の複合代入、`++`、`--` の並び（`t` の幅の上のほうのビットも使う） -/
def updates (t : IntTy) (p : Path) : List Act :=
  let top : Int := (2 : Int) ^ (t.width - 2)
  ([.comp .shr 3, .comp .mul 2, .comp .add 9, .step .inc .post false, .comp .sub 7, .step .dec .pre false, .comp .bor top,
    .step .inc .pre true, .comp .bxor 37, .step .dec .post true, .comp .div 3, .comp .shl 1, .comp .mod 101, .comp .band 93] : List Op).map ({ path := p, op := · })

/-- 整数の型ごとの、複合代入、`++`、`--`（フィールドと、配列の要素） -/
def updateCases : List ExecCase := Kind.intTypes.flatMap fun t => leafRoots.zipIdx.map fun (tag, i) =>
  if i % 2 == 0 then onRoot s!"op_field_{t.name}" rigTy tag (updates t (path s!"nests.1.cells.0.f_{t.name}")) i
  else onRoot s!"op_item_{t.name}" (shelfTy (.num t)) tag (updates t (path "racks.1.xs.1")) i

/-- 浮動小数と文字列の複合代入 -/
def scaleCases : List ExecCase := ["local", "self"].zipIdx.flatMap fun (tag, i) =>
  ([.float, .ufloat, .double, .udouble] : List Kind).map (fun k =>
    onRoot s!"scale_{k.tag}" (shelfTy k) tag (([.scale .add 8, .scale .mul 2, .scale .sub 6, .scale .div 2] : List Op).map ({ path := path "racks.1.xs.1", op := · })) i) ++
  [onRoot "append_string" (shelfTy .text) tag [{ path := path "racks.0.xs.1", op := .append "yz" }, { path := path "racks.1.xs.0", op := .append "日本" }] i]

/-- 全ての葉を、順に1つずつ書き換える -/
def eachCases : List ExecCase :=
  [("mid", midTy), ("chain", chainTy), ("board", boardTy), ("shelf", shelfTy (.num .tiny))].flatMap fun (name, t) =>
    ["local", "arrow", "self"].zipIdx.map fun (tag, i) => onRoot s!"each_{name}" t tag (t.paths.zipIdx.map fun (p, j) => { path := p, op := .set (j % 3) }) i

/-- 構造体と配列の全体の代入と、同じ値の別の場所からの複製 -/
def wholeCases : List ExecCase := ["local", "arrow", "star", "self", "global", "elem", "refarray"].zipIdx.flatMap fun (tag, i) =>
  [onRoot "whole_top" topTy tag (sets ["mids.1", "mids.2.leaves.0", "mid.leaves", "mid"] ++
     [{ path := path "mids.0", op := .copy (path "mids.2") }, { path := path "mid.leaves.0", op := .copy (path "mids.1.leaves.1") }]) i,
   onRoot "whole_board" boardTy tag (sets ["tiles.1", "grid.1", "tiles.0.2.v", "tiles.1.0"] ++
     [{ path := path "tiles.0", op := .copy (path "tiles.1") }, { path := path "grid.2", op := .copy (path "grid.0") }]) i]

/-- 2つの場所の入れ替え（葉、構造体、配列） -/
def swapCases : List ExecCase := ["local", "arrow", "self", "global", "fieldrefs"].zipIdx.flatMap fun (tag, i) =>
  let swaps (ps : List (String × String)) : List Act := ps.map fun (p, q) => { path := path p, op := .swap (path q) }
  [onRoot "swap_top" topTy tag (swaps [("mids.0.leaves.1", "mids.1.leaves.0"), ("mids.0.leaves.0.l", "mids.2.leaves.1.l"), ("mids.0", "mids.2"), ("mid.leaves", "mids.1.leaves"), ("mid.leaves.0.t", "mid.leaves.1.t")]) i,
   onRoot "swap_board" boardTy tag (swaps [("grid.0", "grid.2"), ("tiles.0.2", "tiles.1.0"), ("tiles.1.1.v.0", "tiles.0.0.v.1"), ("grid.1.0", "grid.2.1")]) i]

/-- 途中にスライスのある左辺 -/
def sliceCases : List ExecCase :=
  let rows := Ty.struct "Rows" [("pad", tiny), ("items", .slice leafTy 3), ("nums", .slice short 4), ("tail", short)]
  let hall := Ty.struct "Hall" [("pad", short), ("rooms", .array rows 2), ("tail", tiny)]
  (["local", "arrow", "self"].zipIdx.map fun (tag, i) =>
    onRoot "slice_field" hall tag (sets ["rooms.1.items.2.s", "rooms.0.nums.3", "rooms.0.items.1.l", "rooms.1.nums.0", "rooms.1.tail"]) i) ++
  [build "slice_root" (.slice midTy 3) (bare "local" (.slice midTy 3) "a.") (sets ["1.leaves.0.l", "2.leaves.1.t", "0.tag", "1.leaves.1"]) 1]

/-- 葉の型より幅の狭い値、広い値を、変換しながら入れる代入（ローカル変数を根元にした、変換が入る形） -/
def wides (ps : List (String × Int)) : List Act := ps.zipIdx.map fun ((p, n), i) => { path := path p, op := .wide n (i % 2 == 1) }

/-- 配列から始まる左辺 -/
def arrayCases : List ExecCase :=
  [("leaf", Ty.array (.array leafTy 3) 2, ["1.2.s", "0.1.l", "1.0.t", "0.2.i"]),
   ("cube", .array (.array (.array tiny 2) 3) 2, ["1.2.0", "0.1.1", "1.0.0", "0.2.1"]),
   ("mids", .array midTy 3, ["1.leaves.0.l", "2.leaves.1.t", "0.tag", "1.leaves.1"])].flatMap fun (name, t, ps) =>
    [build s!"array_{name}_local" t (bare "local" t "a.") (sets ps) 1,
     build s!"array_{name}_static" t (bare "static" t "a." (word := "static ")) (sets ps) 2,
     build s!"array_{name}_global" t (bareGlobal "global" t s!"array_{name}" s!"g_array_{name}.") (sets ps) 3]

/-- 添字の書き方の全て（`index_top_` は、番兵を置かずに、変数そのものから左辺を始める） -/
def indexCases : List ExecCase := (List.range 6).flatMap fun s =>
  let root := [bare "local" topTy "a.", bareGlobal "global" topTy s!"index_top_{s}" s!"g_index_top_{s}.", bare "static" topTy "a." (word := "static ")].getD (s % 3) (bare "local" topTy "a.")
  [build s!"index_top_{s}" topTy root (sets ["mids.1.leaves.1.s", "mids.2.leaves.0.l", "mids.0.leaves.1.t"]) s,
   build s!"index_board_{s}" boardTy (pickRoot boardTy s!"index_board_{s}" "arrow") (sets ["tiles.1.2.v.1", "tiles.0.1.r", "grid.2.1"]) s]

/-! ## 疑似乱数で作る検査 -/

/-- 並びから、番号で1つ選ぶ -/
def pick [Inhabited α] (xs : List α) (n : Nat) : α := xs[n % xs.length]!

/-- 疑似乱数の並びから、構造体の型を作る（`depth` は、内側に置ける構造体の段の数） -/
def randomTy (name : String) : Nat → List Nat → Ty × List Nat
  | depth, rs =>
    let count := 2 + rs.headD 0 % 3
    let (fields, rs) := (List.range count).foldl (init := (([] : List (String × Ty)), rs.drop 1)) fun (acc, rs) i =>
      let a := rs.headD 0
      let b := rs.getD 1 0
      let (elem, rest) : Ty × List Nat := match depth with
        | 0 => (.leaf (pick Kind.basic a), rs.drop 2)
        | d + 1 => if i == 0 || a % 3 == 0 then randomTy s!"{name}_{i}" d (rs.drop 2) else (.leaf (pick Kind.basic (a / 3)), rs.drop 2)
      let t := match b % 5 with
        | 0 | 1 => elem
        | 2 | 3 => .array elem 2
        | _ => if elem.size ≤ 4 then .array (.array elem 2) 3 else elem
      (acc ++ [(s!"m{i}", t)], rest)
    (.struct name fields, rs)

/-- 疑似乱数で選んだ、型、根元、代入の並びの検査 -/
def randomCase (seed i : Nat) : ExecCase :=
  let rs := randoms (seed * 1000 + i) 260
  let t := ((List.range 8).map fun j => (randomTy s!"Rnd_{i}" 2 (rs.drop (j * 23))).1).find? (fun t => 6 ≤ t.size && t.size ≤ 60) |>.getD topTy
  let paths := t.paths
  let acts : List Act := (List.range 6).map fun j =>
    let p := pick paths (rs.getD (200 + j) 0)
    let op : Op := match t.at? p, rs.getD (210 + j) 0 % 6 with
      | some (.leaf (.num .char)), _ => .set j
      | some (.leaf (.num _)), 0 => .comp .bxor 37
      | some (.leaf (.num _)), 1 => .comp .band 93
      | some (.leaf (.num _)), 2 => .comp .shr 2
      | _, n => .set (n % 3)
    { path := p, op }
  onRoot s!"random_{i}" t (pick rootTags (rs.getD 220 0)) acts (rs.getD 221 0 % 6)

/-- 疑似乱数の検査の数 -/
def randomCount : Level → Nat
  | .quick => 24
  | .full => 240

end CmVerify.Items.Cm.Mem11
