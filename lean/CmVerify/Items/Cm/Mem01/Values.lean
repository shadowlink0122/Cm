import CmVerify.Items.Cm.Mem01.Types

/-!
# CM-MEM-01 の、フィールドの値が重ならないことの検査

構造体の配列の、全ての要素の全てのフィールドへ、置き場所ごとに違う値を書いてから読み、書いた値がそのまま読めることを確かめる。
配置の規則では、フィールドどうしと、隣り合う要素どうしは重ならないので、ある置き場所への書き込みは、他の置き場所の値を変えない。

- 1回目は、手前の置き場所から順に書く（後ろへの書き込みが、手前の値を変えないこと）
- 2回目は、後ろの置き場所から順に、別の値を書く（手前への書き込みが、後ろの値を変えないこと）
- 2回目を書く前に、1回目の値を読む（`-O3` では、読まれない代入が消えるので、読んでから次を書く）
- 配列の前後に置いたローカル変数の値が、変わらないことも確かめる

値を書くのは、整数、`bool`、`char` のフィールドである（浮動小数、ポインタ、`string` などのフィールドは、位置と大きさだけを確かめる）。
整数の値は、どのバイトも違う値にして、型の幅の全体を使う（上位が欠けたり、隣と重なったりすると、値が変わる）。

- 読み方は、補間の中へ直接書く形（`store_`）と、同じ型のローカル変数へ受けてから出力する形（`store_local_`）の2つである
- ジェネリック構造体の具体化をフィールドに持つ構造体は、今の `cm` で、入れ子のフィールドの読み出しが誤る
  - 他の検査を巻き込まないように、検査ごとに別のプログラムにする（ローカル変数へ受ける形の `store_local_` と、直接書く形の `nested_direct_`）
  - ローカル変数へ受ける形は、要素の番号をループで回して、同じ文で全ての要素を読む
    - 今の `cm` の `-O0` は、型の違うフィールドを持つジェネリック構造体の、2番目以降のフィールドを読むときに、受ける変数の下位のバイトだけを書く
    - 同じ文は同じ変数へ読むので、書かれないバイトは、どの要素を読むときも同じ値になる
    - 要素ごとの値は、下位の1バイトを除いても互いに違うので、書かれないバイトがどんな値でも、全ての要素の行が期待と一致することは無い
-/

namespace CmVerify.Items.Cm.Mem01

open CmVerify.Gen
open CmVerify.Spec

/-- `k` 番目の置き場所に書く値の、`j` 番目のバイト（1から127。どのバイトも、置き場所と桁で変わる） -/
def byteAt (k j : Nat) : Nat := (k * 7 + j * 29 + 3) % 127 + 1

/-- `k` 番目の置き場所に書く値（書く式と、読んだときの表記） -/
def leafValue (p : Layout.Prim) (k : Nat) : String × String :=
  match p with
  | .bool => if k % 2 == 0 then ("true", "true") else ("false", "false")
  | .char =>
    let n := 65 + k % 26
    (s!"{n} as char", toString n)
  | _ =>
    let n := (List.range p.size).foldl (fun acc j => acc * 256 + byteAt k j) 0
    (s!"{n} as {p.name}", toString n)

/-- 置き場所の値を出力する式（`char` は、数として出力する） -/
def readExpr (place : String) (p : Layout.Prim) : String :=
  if p == .char then s!"{place} as int" else place

/-- 配列の前に置くローカル変数の値 -/
def guardBefore : Nat := 0x0102030405060708
/-- 配列の後に置くローカル変数の値 -/
def guardAfter : Nat := 0x1112131415161718

/-- 読み方 -/
inductive Read where
  /-- 補間の中へ直接書く -/
  | direct
  /-- 同じ型のローカル変数へ受けてから出力する -/
  | received
  /-- 要素の番号をループで回して、同じ型のローカル変数へ受けてから出力する -/
  | looped
  deriving Repr, DecidableEq, BEq

/-- 1つの要素の、全ての置き場所を読んで1行に出力する文（`first` は、受ける変数の番号の始まり） -/
def readLines (read : Read) (elem : String) (leaves : List (Path × Layout.Prim)) (first : Nat) : List String :=
  match read with
  | .direct => [printAll (leaves.map fun (p, k) => readExpr s!"{elem}{p.access}" k)]
  | .received | .looped =>
    let named := leaves.zipIdx.map fun ((p, k), i) => (s!"r{first + i}", p, k)
    named.map (fun (r, p, k) => s!"{k.name} {r} = {elem}{p.access};") ++
    [printAll (named.map fun (r, _, k) => readExpr r k)]

/-- 全ての要素の、全ての置き場所を読む文（`pass` は、何回目の読み出しか。`first` は、受ける変数の番号の始まり） -/
def readAll (read : Read) (count : Nat) (leaves : List (Path × Layout.Prim)) (pass first : Nat) : List String :=
  match read with
  | .looped =>
    let idx := s!"e{pass}"
    [s!"for (int {idx} = 0; {idx} < {count}; {idx}++) " ++ "{"] ++
    (readLines read s!"arr[{idx}]" leaves first).map (s!"    {·}") ++ ["}"]
  | _ => (List.range count).flatMap fun e => readLines read s!"arr[{e}]" leaves (first + e * leaves.length)

/-- 構造体の配列の、全ての置き場所へ書いて読む検査（`count` は、配列の要素の数） -/
def storeBody (t : CmTy) (read : Read) (count : Nat) : List String × List Line :=
  let leaves := t.leaves
  let per := leaves.length
  let elems := List.range count
  -- 置き場所（要素の番号、置き場所の番号、道、型）
  let slots := elems.flatMap fun e => leaves.zipIdx.map fun ((p, k), i) => (e, e * per + i, p, k)
  let write := fun (shift : Nat) (s : Nat × Nat × Path × Layout.Prim) =>
    s!"arr[{s.1}]{s.2.2.1.access} = {(leafValue s.2.2.2 (s.2.1 + shift)).1};"
  let line := fun (shift e : Nat) =>
    Line.exact (" ".intercalate (leaves.zipIdx.map fun ((_, k), i) => (leafValue k (e * per + i + shift)).2))
      s!"{t.src} の配列の {e} 番目の要素の、{", ".intercalate (leaves.map (·.1.access))}"
  let total := count * per
  let body :=
    [s!"long before = {guardBefore} as long;"] ++ t.prelude ++
    [s!"{t.varSrc}[{count}] arr;", s!"long after = {guardAfter} as long;"] ++
    -- 1回目: 手前から順に書いて、読む
    slots.map (write 0) ++
    readAll read count leaves 0 0 ++
    -- 2回目: 後ろから順に、別の値を書いて、読む
    slots.reverse.map (write total) ++
    readAll read count leaves 1 total ++
    [printAll ["before", "after"]]
  let expect :=
    elems.map (line 0) ++ elems.map (line total) ++
    [Line.exact s!"{guardBefore} {guardAfter}" "配列の前後に置いたローカル変数"]
  (body, expect)

/-- 構造体の配列へ書いて読む検査 -/
def storeCase (read : Read) (t : CmTy) : Option ExecCase :=
  if !t.isRecord || t.leaves.isEmpty then none
  else
    let (body, expect) := storeBody t read 2
    let prefix_ := if read == .direct then "store" else "store_local"
    some { name := s!"{prefix_}_{t.tag}", decls := t.decls, body, expect }

/-- `k` 番目の置き場所に書く値から、下位の1バイトを除いた値 -/
def upperBytes (p : Layout.Prim) (k : Nat) : Nat := ((leafValue p k).2.toNat?.getD 0) / 256

/--
ジェネリック構造体の具体化をフィールドに持つ構造体の変数へ書いて、入れ子のフィールドを補間の中へ直接書いて読む検査。
前後に置いたローカル変数の値が変わらないことも確かめる。
-/
def nestedDirectCase (t : CmTy) : Option ExecCase :=
  let leaves := t.leaves
  if leaves.isEmpty then none
  else
    let values := leaves.zipIdx.map fun ((_, k), i) => leafValue k i
    some { name := s!"nested_direct_{t.tag}"
           decls := t.decls
           body :=
             [s!"long before = {guardBefore} as long;"] ++ t.prelude ++
             [s!"{t.varSrc} v;", s!"long after = {guardAfter} as long;"] ++
             (leaves.zip values).map (fun ((p, _), w) => s!"v{p.access} = {w.1};") ++
             [printAll (leaves.map fun (p, k) => readExpr s!"v{p.access}" k), printAll ["before", "after"]]
           expect :=
             [Line.exact (" ".intercalate (values.map (·.2))) s!"{t.src} の変数の、{", ".intercalate (leaves.map (·.1.access))}",
              Line.exact s!"{guardBefore} {guardAfter}" "変数の前後に置いたローカル変数"] }

/-- 補間の中へ直接書いて読む構造体（ジェネリック構造体の具体化をフィールドに持つ構造体は、`nested_direct_` で確かめる） -/
def directTypes : List CmTy := records ++ permRecords ++ duoRecords ++ genericInstances

/-- ローカル変数へ受けてから読む構造体（ジェネリック構造体の具体化をフィールドに持つ構造体は、ループで読む） -/
def localTypes : List CmTy := records ++ genericInstances

def storeCases : List ExecCase := directTypes.filterMap (storeCase .direct)
def storeLocalCases : List ExecCase :=
  localTypes.filterMap (storeCase .received) ++ genericHolders.filterMap (storeCase .looped)
/-- 入れ子のフィールドを直接書いて読む検査（検査ごとに別のプログラムにする） -/
def nestedDirectCases : List ExecCase := genericHolders.filterMap nestedDirectCase

-- 値のバイトは、1から127である（符号付きの型でも、正の値になる）
#guard (List.range 200).all fun k => (List.range 8).all fun j => 0 < byteAt k j && byteAt k j < 128
-- 同じ幅の値は、置き場所ごとに違う
#guard [Layout.Prim.tiny, .short, .int, .long].all fun p =>
  let vs := (List.range 60).map fun k => (leafValue p k).2
  (dedup vs).length == vs.length
-- 値は、型の幅に収まる（符号付きの型の最大値を超えない）
#guard [Layout.Prim.tiny, .utiny, .short, .ushort, .int, .uint, .long, .ulong, .isize, .usize].all fun p =>
  (List.range 200).all fun k =>
    match (leafValue p k).2.toNat? with
    | some n => n < 2 ^ (p.size * 8 - 1)
    | none => false
-- 入れ子のフィールドを直接書いて読む検査は、全ての構造体にある
#guard nestedDirectCases.length == genericHolders.length
-- ループで読む構造体の、2バイト以上の置き場所の値は、下位の1バイトを除いても、要素ごとに違う（1回目と2回目のどちらでも）
#guard genericHolders.all fun t =>
  let per := t.leaves.length
  t.leaves.zipIdx.all fun ((_, k), i) =>
    k.size < 2 || (upperBytes k i != upperBytes k (per + i) && upperBytes k (2 * per + i) != upperBytes k (3 * per + i))
-- ループで読む構造体には、2バイト以上の置き場所がある
#guard genericHolders.all fun t => t.leaves.any fun (_, k) => k.size >= 2

end CmVerify.Items.Cm.Mem01
