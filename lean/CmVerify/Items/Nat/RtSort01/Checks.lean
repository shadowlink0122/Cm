import CmVerify.Items.Nat.RtSort01.Kinds

/-!
# NAT-RT-SORT-01 の、`sort` と `sortBy` の検査

どの検査も、列を作って並べ、次の値を出力する。

- 列の長さと、結果の長さ
- 並べた後の、元の列の検査値（元の列が変わらないことを確かめる）
- 結果の列の検査値（位置によって変わるので、並びの違いも見つける）
- 8個以下の列では、結果の全ての要素

比較関数が等しいとみなす要素の順と、NaNを含む列の順は、文書に規則が無い。
その検査では、順の決まらない値を出力せず、キーの並びと、要素の集まりが元の列と同じであることを確かめる。
-/

namespace CmVerify.Items.Nat.RtSort01

open CmVerify.Gen
open CmVerify.Spec

/-- 長さ（16個以下と17個以上で、並べ替えの手順が変わる） -/
def lengths : List Nat := List.range 21 ++ [31, 32, 33, 47, 64, 100, 257]

def intArray (name : String) (xs : List Nat) : String := s!"int[{xs.length}] {name} = [{", ".intercalate (xs.map toString)}];"

/-- 列の全ての要素を、検査値に混ぜる文 -/
def mixing (k : Kind) (var from_ : String) (pad : String := "        ") : String := s!"{pad}ulong {var} = 7;\n{pad}for ({k.ty} e in {from_}) \{\n{pad}    {var} = {var} * (31 as ulong) + code_{k.tag}(e);\n{pad}}\n"

/-- 列 `xs` を作る文 -/
def filling (k : Kind) : String := s!"        {k.ty}[] xs = [];\n        for (int i = 0; i < n; i++) \{\n            xs.push(make_{k.tag}(rank_of(shape, i, n) as ulong, n as ulong));\n        }\n"

def ranks (s : Shape) (n : Nat) : List Nat := (List.range n).map (s.rank · n)

/-- 1つの検査 -/
def written (k : Kind) (name : String) (decls body expect : List String) : ExecCase := { name, imports := k.imports, decls := k.all ++ decls, body, expect := exacts expect }

/-! ## `sort` -/

/-- 全ての長さの列を並べる関数 -/
def sortDecl (k : Kind) (tag : String) (ns : List Nat) : String :=
  s!"void {tag}_{k.tag}(int shape) \{\n    {intArray "lengths" ns}\n    for (int n in lengths) \{\n" ++ filling k ++ s!"        {k.ty}[] ys = xs.sort();\n" ++ mixing k "before" "xs" ++ mixing k "after" "ys" ++
  s!"        string head = \"\";\n        if (n <= 8) \{\n            for ({k.ty} e in ys) \{\n                head = head + \" \{code_{k.tag}(e)}\";\n            }\n        }\n        println(\"\{n} \{ys.len()} \{before} \{after}\{head}\");\n    }\n}"

def sortLines (k : Kind) (s : Shape) (ns : List Nat) : List String := ns.map fun n =>
  let (before, after) := k.codes (ranks s n) n
  s!"{n} {n} {mix before} {mix after}" ++ if n ≤ 8 then String.join (after.map fun c => s!" {c}") else ""

/-- `<前置きの名前>_<型>_<形>`: 1つの型と1つの形の列を、長さを変えて並べる -/
def sortCases (tag : String) (k : Kind) (ns : List Nat) : List ExecCase := shapes.zipIdx.map fun (s, i) =>
  written k s!"{tag}_{k.tag}_{s.tag}" [sortDecl k tag ns] [s!"{tag}_{k.tag}({i});"] (sortLines k s ns)

def kindOf (tag : String) : Kind := (kinds.find? (·.tag == tag)).getD default

/-- 長い列に使う型 -/
def longKinds : List Kind := ["int", "ulong", "double", "text"].map kindOf

/-- 固定長配列の長さ -/
def arrayLengths : List Nat := [1, 2, 3, 16, 17, 40, 257]

/-- `array_<型>_<長さ>`: 固定長配列を並べる。1行に1つの形を出力する（`most` より長い配列の、期待する行は求めない） -/
def arrayCases (most : Nat) : List ExecCase := (["tiny", "ushort", "int", "ulong", "double", "text", "bool"].map kindOf).flatMap fun k => arrayLengths.map fun size =>
  let name := s!"array_{k.tag}_{size}"
  written k name [s!"void {name}(int shape) \{\n    int n = {size};\n    {k.ty}[{size}] xs;\n    for (int i = 0; i < n; i++) \{\n        xs[i] = make_{k.tag}(rank_of(shape, i, n) as ulong, n as ulong);\n    }\n    {k.ty}[] ys = xs.sort();\n" ++ mixing k "before" "xs" "    " ++ mixing k "after" "ys" "    " ++ "    println(\"{ys.len()} {before} {after}\");\n}"]
    [s!"for (int shape = 0; shape < {shapes.length}; shape++) \{", s!"    {name}(shape);", "}"]
    (if size > most then [] else shapes.map fun s => let (before, after) := k.codes (ranks s size) size; s!"{size} {mix before} {mix after}")

/-! ## `sortBy` -/

/-- 比較関数の渡し方（`decls` は宣言、`pre` は並べる前の文、`arg` は引数） -/
structure Way where
  tag : String
  decls : Kind → List String := fun _ => []
  pre : List String := []
  arg : Kind → String
  lambda : Bool := true
  /-- 昇順に並べた列から、期待する列を作る（`shape` は、列の形の番号） -/
  order : (shape : Nat) → List Nat → List Nat

/-- 1つの式で書く比較 -/
def compare (less more : String) : String := s!"a < b ? {less} : (a > b ? {more} : 0)"

/-- 結果の並びが1つに決まる比較関数 -/
def ways : List Way := [
  { tag := "named", decls := fun k => [s!"int up_{k.tag}({k.ty} a, {k.ty} b) \{\n    return {compare "-1" "1"};\n}"], arg := fun k => s!"up_{k.tag}", lambda := false, order := fun _ xs => xs },
  { tag := "wide", decls := fun k => [s!"int far_{k.tag}({k.ty} a, {k.ty} b) \{\n    return {compare "2147483647" "-2147483647"};\n}"], arg := fun k => s!"far_{k.tag}", lambda := false, order := fun _ xs => xs.reverse },
  { tag := "lambda", arg := fun k => s!"({k.ty} a, {k.ty} b) => {compare "1" "-1"}", order := fun _ xs => xs.reverse },
  { tag := "captured", pre := ["int sign = shape % 2 == 0 ? 1 : -1;"], arg := fun k => s!"({k.ty} a, {k.ty} b) => {compare "-sign" "sign"}", order := fun i xs => if i % 2 == 0 then xs else xs.reverse } ]

/-- `sortBy` で並べる列の長さ -/
def byLengths : List Nat := [0, 1, 2, 3, 5, 8, 16, 17, 33, 100]

/-- 1つの形の、全ての長さの列の検査値を、1行に出力する関数 -/
def byDecl (k : Kind) (name : String) (pre : List String) (arg : String) (after : String) (ns : List Nat) : String :=
  s!"void {name}(int shape) \{\n    {intArray "lengths" ns}\n    ulong before = 7;\n    ulong after = 7;\n" ++ String.join (pre.map fun l => s!"    {l}\n") ++ "    for (int n in lengths) {\n" ++ filling k ++ s!"        {k.ty}[] ys = xs.sortBy({arg});\n" ++ mixing k "old" "xs" ++
  after ++ "        before = before * (31 as ulong) + old;\n        after = after * (31 as ulong) + made + (ys.len() as ulong);\n    }\n    println(\"{before} {after}\");\n}"

def byBody (name : String) : List String := [s!"for (int shape = 0; shape < {shapes.length}; shape++) \{", s!"    {name}(shape);", "}"]

/-- `byDecl` の関数が出力する行 -/
def byLines (k : Kind) (ns : List Nat) (made : (shape : Nat) → List Nat → Nat) : List String := shapes.zipIdx.map fun (s, i) =>
  let rows := ns.map fun n => (n, k.codes (ranks s n) n)
  s!"{mix (rows.map fun (_, before, _) => mix before)} {mix (rows.map fun (n, _, after) => made i after + n)}"

/-- `by_<型>_<渡し方>`: 比較関数を渡して並べる -/
def byCases (k : Kind) (ns : List Nat) : List ExecCase := ((ways.filter fun w => k.lambda || !w.lambda).map fun w =>
    let name := s!"by_{k.tag}_{w.tag}"
    written k name (w.decls k ++ [byDecl k name w.pre (w.arg k) (mixing k "made" "ys") ns]) (byBody name) (byLines k ns fun i xs => mix (w.order i xs))) ++
  -- キーが等しい要素の順は決まらないので、キーの並びと、並べ直した列を確かめる
  [let name := s!"by_{k.tag}_key"
   written k name [s!"int key_{k.tag}({k.ty} v) \{\n    return (code_{k.tag}(v) % (10 as ulong)) as int;\n}", s!"int order_{k.tag}({k.ty} a, {k.ty} b) \{\n    return key_{k.tag}(a) - key_{k.tag}(b);\n}",
      byDecl k name [] s!"order_{k.tag}" (s!"        ulong keys = 7;\n        for ({k.ty} e in ys) \{\n            keys = keys * (31 as ulong) + (key_{k.tag}(e) as ulong);\n        }\n        {k.ty}[] zs = ys.sort();\n" ++ mixing k "elements" "zs" ++ "        ulong made = keys * (31 as ulong) + elements;\n") ns]
      (byBody name) (byLines k ns fun _ xs => (mix ((xs.map (· % 10)).mergeSort) * 31 + mix xs) % 2 ^ 64)]

/-! ## 順の決まらない要素を含む浮動小数の列 -/

/-- 要素の集まりの検査値（順によらない） -/
def bag (codes : List Nat) : Nat := codes.foldl (fun h c => (h + (c + 1) * (c % 1000003 + 7)) % 2 ^ 64) 0

/-- `special` の表の値を混ぜた列を並べて、`check` の文で確かめる -/
def specialCase (k : Kind) (tag carrier : String) (special : List Nat) (count : String) (lines : (n : Nat) → List Nat → String) (ns : List Nat) : ExecCase :=
  let name := s!"{tag}_{k.tag}"
  let value := s!"{tag}_value_{k.tag}"
  let pick (i n : Nat) : Nat := if i % 2 == 0 then special[i / 2 % special.length]! else (k.codes [scatter i n] n).1.head!
  let bagging (var from_ : String) := s!"        ulong {var} = 0;\n        for ({k.ty} e in {from_}) \{\n            ulong c = code_{k.tag}(e);\n            {var} = {var} + (c + (1 as ulong)) * (c % (1000003 as ulong) + (7 as ulong));\n        }\n"
  written k name [s!"{k.ty} {value}(int i, int n) \{\n    ulong[{special.length}] bits = [{", ".intercalate (special.map fun b => s!"({b}) as ulong")}];\n    if (i % 2 == 1) \{\n        return make_{k.tag}(rank_of({shapes.length - 2}, i, n) as ulong, n as ulong);\n    }\n    {carrier} b = bits[i / 2 % {special.length}] as {carrier};\n    {k.ty}* p = (&b) as {k.ty}*;\n    return *p;\n}",
      s!"void {name}() \{\n    {intArray "lengths" ns}\n    for (int n in lengths) \{\n        {k.ty}[] xs = [];\n        for (int i = 0; i < n; i++) \{\n            xs.push({value}(i, n));\n        }\n        {k.ty}[] ys = xs.sort();\n" ++ bagging "before" "xs" ++ bagging "after" "ys" ++
      s!"        int count = 0;\n        for (int i = 1; i < n; i++) \{\n            {k.ty} a = ys[i - 1];\n            {k.ty} b = ys[i];\n            if ({count}) \{\n                count = count + 1;\n            }\n        }\n        println(\"\{ys.len()} \{before} \{after} \{count}\");\n    }\n}"]
    [s!"{name}();"] (ns.map fun n => lines n ((List.range n).map fun i => pick i n))

def specialCases (ns : List Nat) : List ExecCase := [("float", "uint", Float.binary32), ("double", "ulong", Float.binary64)].flatMap fun (tag, carrier, f) =>
  let k := kindOf tag
  let sign := 2 ^ (f.ew + f.fw)
  [ -- `-0.0` と `0.0` は等しいので、どちらが前でもよい。逆順の組が無いことを確かめる
    specialCase k "zeros" carrier [sign, 0, sign, sign, 0] "a > b" (fun n xs => s!"{n} {bag xs} {bag xs} 0") ns,
    -- NaNを含む列の順は決まらない。要素が失われず、増えないことだけを確かめる
    specialCase k "nan" carrier [Spec.Float.nanBits f, 0, Spec.Float.nanBits f] "false" (fun n xs => s!"{n} {bag xs} {bag xs} 0") ns ]

end CmVerify.Items.Nat.RtSort01
