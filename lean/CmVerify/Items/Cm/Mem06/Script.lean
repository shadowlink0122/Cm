import CmVerify.Items.Cm.Mem06.Kinds
import CmVerify.Spec.Compound

/-!
# CM-MEM-06 の検査の本体の書き方と、要素の型ごとの検査

検査の本体を操作の並び（`Act`）で書き、Cmの文と、期待する行の両方を、同じ並びから作る。
期待する行は、`Spec/Nested.lean` の `run` が返す、読んだものの並びから作る。
添字は、操作の順番によって、数字のリテラルと、`int` の変数を、交互に使う。
-/

namespace CmVerify.Items.Cm.Mem06

open CmVerify.Gen (dedup)
open CmVerify.Spec
open CmVerify.Spec.Nested (Op Place Tree Seen Env ofRows)

/-- 検査の操作（要素の値は、番号で指す） -/
inductive Act where
  | op (o : Op Nat)
  /-- 要素のアドレスを関数へ渡して書く（`poke(&rows[i][j], v);`） -/
  | poke (p : Place) (v : Nat)
  /-- 番号から値を作る関数の戻り値を書く（`rows[i][j] = gen(v);`。値の型が、要素の型と同じになる） -/
  | writeGen (p : Place) (v : Nat)
  /-- 番号 `a` の値の入った要素を、数の差の `+=` で、番号 `b` の値にする（`step` なら、値を使わない `++` を先に行い、残りの差を足す） -/
  | shift (p : Place) (a b : Nat) (step : Bool)
  /-- 行を変数へ取り出しながら、変数の全体を出力する -/
  | dump (x : Nat)
  /-- 2段の添字だけで、変数の全体を出力する -/
  | grid (x : Nat)
  deriving Inhabited

/-- 検査で使う変数（Cmの式と、形と、最初の値） -/
structure Slot where
  expr : String
  form : Form
  init : Tree Nat
  /-- 宣言の文（`none` なら、配列リテラルで初期化する） -/
  code : Option (List String) := none
  deriving Inhabited

/-- 整数の要素を、番号 `a` の値から番号 `b` の値へ、複合代入と `++` で進める文 -/
def numShift (name e : String) (a b : Nat) (step : Bool) : List String :=
  let n := (nums.find? (·.name == name)).getD default
  let d := n.value b - n.value a
  if step then [s!"{e}++;", s!"{e} += {d - 1};"] else [s!"{e} += {d};"]

/-- 要素を、番号 `a` の値から番号 `b` の値へ進める文（構造体 `Mixed` は、フィールドごとに進める） -/
def shiftCode (k : Kind) (e : String) (a b : Nat) (step : Bool) : List String :=
  if k.tag == mixed.tag then
    numShift "tiny" (e ++ ".a") a b step ++ numShift "long" (e ++ ".b") a b step ++ [s!"{e}.c = {text.lit b};"] ++ numShift "short" (e ++ ".d") a b step
  else numShift k.tag e a b step

/-- 1段の並び -/
def row (vs : List Nat) : Tree Nat := .node (vs.map .leaf)

/-- 変数の番号 `x` の、添字の列 `p` の場所 -/
def at' (x : Nat) (p : List Nat) : Place := ⟨x, p⟩

namespace Act

/-- 意味論の操作 -/
def ops : Act → List (Op Nat)
  | .op o => [o]
  | .poke p v | .writeGen p v | .shift p _ v _ => [.write p (.leaf v)]
  | .dump x | .grid x => [.read (at' x [])]

/-- 場所の、宣言と式と、残りの形（`n` が奇数のときは、添字を変数に入れる） -/
def place (slots : List Slot) (n : Nat) (sub : String) (p : Place) : List String × String × Form :=
  let s := slots.getD p.var default
  let named := p.path.zipIdx.map fun (i, d) => (s!"i{n}{sub}{d}", i)
  let ix := named.map fun (v, i) => if n % 2 == 1 then s!"[{v}]" else s!"[{i}]"
  (if n % 2 == 1 then named.map fun (v, i) => s!"int {v} = {i};" else [], s.expr ++ String.join ix, s.form.drop p.path.length)

/-- 値を出力する文（1段以上の値は、変数へ取り出してから出力する） -/
def show' (k : Kind) (n : Nat) (f : Form) (e : String) : List String :=
  [s!"{f.ty k.ty} v{n} = {e};", if f.isEmpty then s!"println(show_{k.tag}(v{n}));" else s!"println(dump_{k.tag}_{f.tag}(v{n}));"]

/-- Cmの文（`n` は、変数の名前を分ける番号） -/
def code (k : Kind) (slots : List Slot) (n : Nat) : Act → List String
  | .op (.write p t) => let (ds, e, _) := place slots n "a" p; ds ++ [s!"{e} = {litTree k.lit t};"]
  | .op (.copy p q) => let (ds, e, _) := place slots n "a" p; let (cs, g, _) := place slots n "b" q; ds ++ cs ++ [s!"{e} = {g};"]
  | .op (.push p t) => let (ds, e, _) := place slots n "a" p; ds ++ [s!"{e}.push({litTree k.lit t});"]
  | .op (.pushCopy p q) => let (ds, e, _) := place slots n "a" p; let (cs, g, _) := place slots n "b" q; ds ++ cs ++ [s!"{e}.push({g});"]
  | .op (.pop p) => let (ds, e, f) := place slots n "a" p; ds ++ show' k n (f.drop 1) s!"{e}.pop()"
  | .op (.drop p) => let (ds, e, _) := place slots n "a" p; ds ++ [s!"{e}.pop();"]
  | .op (.remove p i) => let (ds, e, _) := place slots n "a" p; ds ++ [s!"{e}.{if n % 2 == 1 then "delete" else "remove"}({i});"]
  | .op (.clear p) => let (ds, e, _) := place slots n "a" p; ds ++ [s!"{e}.clear();"]
  | .op (.read p) => let (ds, e, f) := place slots n "a" p; ds ++ show' k n f e
  | .op (.len p) => let (ds, e, _) := place slots n "a" p; ds ++ [s!"int v{n} = {e}.len();", "println(\"{v" ++ toString n ++ "}\");"]
  | .poke p v => let (ds, e, _) := place slots n "a" p; ds ++ [s!"poke_{k.tag}(&{e}, gen_{k.tag}({v}));"]
  | .writeGen p v => let (ds, e, _) := place slots n "a" p; ds ++ [s!"{e} = gen_{k.tag}({v});"]
  | .shift p a b step => let (ds, e, _) := place slots n "a" p; ds ++ shiftCode k e a b step
  | .dump x => let s := slots.getD x default; [s!"println(dump_{k.tag}_{s.form.tag}({s.expr}));"]
  | .grid x => let s := slots.getD x default; [s!"println(grid_{k.tag}_{s.form.tag}({s.expr}));"]

end Act

/-- 操作の並びのCmの文 -/
def codeOf (k : Kind) (slots : List Slot) (acts : List Act) : List String := acts.zipIdx.flatMap fun (a, n) => a.code k slots n

/-- 変数の宣言 -/
def declOf (k : Kind) (s : Slot) : List String := s.code.getD [s!"{s.form.ty k.ty} {s.expr} = {litTree k.lit s.init};"]

/-- 読んだものの、出力の行 -/
def seenLine (k : Kind) : Seen Nat → String
  | .value t => shownTree k.shown t
  | .size n => toString n

/-- 変数の並びから、意味論の変数の並びを作る -/
def envOf (slots : List Slot) : Env Nat := slots.map fun s => ⟨s.form, s.init⟩

/-- 操作の並びの出力（値を定めない操作を含むときは、目印の `@` にする） -/
def linesOf (k : Kind) (slots : List Slot) (acts : List Act) : List Line :=
  match Nested.run (envOf slots) (acts.flatMap Act.ops) with
  | some (_, seen) => seen.map fun s => Line.exact (seenLine k s)
  | none => [Line.exact "@"]

/-- 操作の並びの後の、番号 `x` の変数の値 -/
def after (slots : List Slot) (acts : List Act) (x : Nat) : Tree Nat :=
  ((Nested.run (envOf slots) (acts.flatMap Act.ops)).bind fun (e, _) => e[x]?.map (·.tree)).getD default

/-- 操作の並びが使う宣言 -/
def declsOf (k : Kind) (slots : List Slot) (acts : List Act) : List String :=
  let grids := acts.flatMap fun | .grid x => [gridDecl k (slots.getD x default).form] | _ => []
  let pokes := acts.flatMap fun | .poke _ _ => [s!"void poke_{k.tag}({k.ty}* p, {k.ty} v) \{\n    *p = v;\n}"] | _ => []
  dedup (k.base ++ slots.flatMap (fun s => dumpDecls k s.form) ++ grids ++ pokes)

/-- ローカル変数で、操作の並びを行う検査 -/
def localCase (name : String) (k : Kind) (slots : List Slot) (acts : List Act) : ExecCase :=
  { name, decls := declsOf k slots acts, body := slots.flatMap (declOf k) ++ codeOf k slots acts, expect := linesOf k slots acts }

/-! ## 操作の並び（変数 `0` が入れ子、変数 `1` が入れ子へ入れる行） -/

/-- 長さの違う3つの行 -/
def jagged : Tree Nat := ofRows [[4, 5, 6], [7], [8, 9]]
/-- 長さの同じ3つの行 -/
def square : Tree Nat := ofRows [[4, 5, 6], [7, 8, 9], [10, 11, 12]]

/-- 形ごとの最初の値（内側がスライスなら、長さの違う行にする） -/
def initial (f : Form) : Tree Nat := if f == sa3 then square else jagged

def rowsSlot (f : Form) (expr : String := "rows") : Slot := ⟨expr, f, initial f, none⟩
def srcSlot (f : Form) (vs : List Nat) : Slot := ⟨"src", f.drop 1, row vs, none⟩

/-- 2段の添字の読み書き（`a3s` は、2段の添字の読み出しを別の検査に分けて、行を取り出して読む） -/
def cellActs (f : Form) : List Act :=
  let direct := if f == a3s then [] else [Act.op (.read (at' 0 [0, 1])), .op (.read (at' 0 [2, 1])), .grid 0]
  [.dump 0] ++ direct ++ [.op (.write (at' 0 [0, 1]) (.leaf 20)), .dump 0, .op (.write (at' 0 [2, 0]) (.leaf 0)), .op (.write (at' 0 [1, 0]) (.leaf 1)), .dump 0,
    .op (.write (at' 0 [0, 2]) (.leaf 3)), .op (.write (at' 0 [2, 1]) (.leaf 2))] ++
  (if f == sa3 then [.poke (at' 0 [1, 2]) 21, .dump 0, .poke (at' 0 [0, 0]) 22] else []) ++
  (if f == a3s then [.dump 0] else [.grid 0]) ++ [.op (.read (at' 0 [0])), .op (.read (at' 0 [2]))]

/-- 内側のスライスへの操作 -/
def innerActs (f : Form) : List Act :=
  [.op (.push (at' 0 [1]) (.leaf 20)), .op (.len (at' 0 [1])), .op (.len (at' 0 [0])), .dump 0, .op (.pop (at' 0 [0])), .op (.len (at' 0 [0])), .dump 0,
    .op (.push (at' 0 [0]) (.leaf 21)), .op (.push (at' 0 [0]) (.leaf 22)), .op (.remove (at' 0 [0]) 1), .dump 0, .op (.clear (at' 0 [2])), .op (.len (at' 0 [2])),
    .op (.push (at' 0 [2]) (.leaf 23)), .op (.remove (at' 0 [1]) 0)] ++ (if f == a3s then [] else [.grid 0]) ++ [.dump 0]

/-- 外側への `push` と、元の変数からの独立性、外側の `remove`、`pop`、`clear`（`f` の外側はスライス） -/
def outerActs (f : Form) : List Act :=
  let inner := f == ss
  let when' := fun (acts : List Act) => if inner then acts else []
  [.op (.pushCopy (at' 0 []) (at' 1 [])), .op (.len (at' 0 [])), .op (.write (at' 1 [0]) (.leaf 24))] ++ when' [.op (.push (at' 1 []) (.leaf 25))] ++ [.dump 0, .dump 1] ++
    [.op (.write (at' 0 [3, 1]) (.leaf 26))] ++ when' [.op (.push (at' 0 [3]) (.leaf 27))] ++ [.dump 0, .dump 1, .op (.pushCopy (at' 0 []) (at' 1 [])),
    .op (.copy (at' 1 []) (at' 2 [])), .op (.push (at' 0 []) (row (if inner then [28, 29] else [28, 29, 30]))), .grid 0, .op (.remove (at' 0 []) 1), .op (.drop (at' 0 [])),
    .op (.len (at' 0 [])), .dump 0, .op (.clear (at' 0 [])), .op (.len (at' 0 [])), .op (.pushCopy (at' 0 []) (at' 1 [])), .op (.len (at' 0 [])), .dump 0]

/-- 行の置き換え（スライスのスライスは、別の検査に分ける） -/
def rowActs (f : Form) : List Act :=
  [.op (.copy (at' 0 [1]) (at' 1 [])), .dump 0, .op (.copy (at' 0 [0]) (at' 2 [])), .dump 0] ++
    (if f == sa3 then [.op (.write (at' 1 [0]) (.leaf 24)), .op (.write (at' 0 [0, 1]) (.leaf 25)), .dump 0, .dump 1, .dump 2, .op (.copy (at' 0 [2]) (at' 0 [1])),
      .op (.write (at' 0 [1, 2]) (.leaf 26)), .grid 0, .op (.write (at' 0 [1]) (row [27, 28, 29])), .op (.pop (at' 0 [])), .op (.len (at' 0 [])), .dump 0]
    else [])

/-- ループの中で、同じ変数を使って行を作り、外側へ `push` を繰り返す（行の数と長さが、容量の拡張をまたぐ）
スライスの行は、`push` の後で先頭の要素を書き換え、途中で `clear()` して別の値を入れ直すので、データの領域を共有すると、前の行の値が変わる -/
def loopCase (k : Kind) (f : Form) : ExecCase :=
  let slot : Slot := ⟨"rows", f, .node [], none⟩
  let decls := declsOf k [slot] [.dump 0, .grid 0]
  let outs := ["println(dump_" ++ k.tag ++ "_" ++ f.tag ++ "(rows));", "println(grid_" ++ k.tag ++ "_" ++ f.tag ++ "(rows));"]
  let inner := f == ss
  let ops : List (Op Nat) := (List.range 12).flatMap fun i =>
    if inner then (if i == 6 then [.clear (at' 1 [])] else []) ++ [.push (at' 1 []) (.leaf (2 * i + 1)), .pushCopy (at' 0 []) (at' 1 []), .write (at' 1 [0]) (.leaf (36 + i))]
    else (List.range 3).map (fun j => .write (at' 1 [j]) (.leaf (3 * i + j))) ++ [.pushCopy (at' 0 []) (at' 1 [])]
  let line : Slot := ⟨"line", f.drop 1, if inner then .node [] else row [40, 40, 40], none⟩
  let t := ((Nested.run (envOf [slot, line]) ops).bind fun (e, _) => e[0]?.map (·.tree)).getD default
  { name := s!"loop_{f.tag}_{k.tag}", decls
    body := [s!"{f.ty k.ty} rows = [];"] ++
      (if inner then [s!"{k.ty}[] line = [];", "for (int i = 0; i < 12; i++) {", "    if (i == 6) { line.clear(); }", s!"    line.push(gen_{k.tag}(2 * i + 1));", "    rows.push(line);",
          s!"    line[0] = gen_{k.tag}(36 + i);", "}"]
        else [s!"{k.ty}[3] line = {k.lit 40 |> fun l => s!"[{l}, {l}, {l}]"};", "for (int i = 0; i < 12; i++) {",
          s!"    for (int j = 0; j < 3; j++) \{ line[j] = gen_{k.tag}(3 * i + j); }", "    rows.push(line);", "}"]) ++ outs
    expect := [Line.exact (shownTree k.shown t), Line.exact (shownTree k.shown t)] }

/-- 1つの要素の型の検査 -/
def kindCases (k : Kind) : List ExecCase :=
  let named := fun (what : String) (f : Form) => s!"{what}_{f.tag}_{k.tag}"
  let src := fun (f : Form) => if f == sa3 then [13, 14, 15] else [13, 14]
  let more := fun (f : Form) => if f == sa3 then [16, 17, 18] else [16, 17, 18, 19]
  let three := fun (f : Form) => [rowsSlot f, srcSlot f (src f), { srcSlot f (more f) with expr := "more" }]
  [ss, sa3, a3s].map (fun f => localCase (named "cell" f) k [rowsSlot f] (cellActs f)) ++
  [ss, a3s].map (fun f => localCase (named "inner" f) k [rowsSlot f] (innerActs f)) ++
  [ss, sa3].map (fun f => localCase (named "outer" f) k (three f) (outerActs f)) ++
  [sa3, a3s].map (fun f => localCase (named "row" f) k (three f) (rowActs f)) ++ [ss, sa3].map (loopCase k)

/-! ## 入れ子を置く場所 -/

/-- 場所ごとの検査で行う操作（`f` の外側と内側の、使える操作を1回ずつ）
番号 `3` の整数は `-1` なので、`long` の要素へ、幅の違う整数のリテラルを書く形になる。複合代入は、`a3s` ではコンパイルできず、`++` は、`ss` では異常終了するので、別の検査に分ける -/
def placeActs (f : Form) : List Act :=
  [.dump 0, .op (.write (at' 0 [0, 1]) (.leaf 20)), .op (.write (at' 0 [2, 0]) (.leaf 21))] ++
    (if f == a3s then [] else [.op (.read (at' 0 [0, 1])), .op (.push (at' 0 []) (row [22, 23, 24])), .op (.write (at' 0 [3, 2]) (.leaf 25)), .op (.len (at' 0 [])), .grid 0]) ++
    (if f == sa3 then [.poke (at' 0 [1, 1]) 26] else [.op (.push (at' 0 [1]) (.leaf 27)), .op (.len (at' 0 [1])), .op (.pop (at' 0 [0]))]) ++
    [.op (.write (at' 0 [1, 0]) (.leaf 3))] ++ (if f == a3s then [] else [.shift (at' 0 [2, 1]) (if f == sa3 then 11 else 9) 28 (f == sa3)]) ++ [.dump 0]

/-- 入れ子を置く場所 -/
inductive Spot where
  | field | nested | sliceElem | arrayElem | pointer | self | param | global
  deriving Repr, BEq, Inhabited

def Spot.all : List Spot := [.field, .nested, .sliceElem, .arrayElem, .pointer, .self, .param, .global]

def Spot.name : Spot → String
  | .field => "field" | .nested => "nested" | .sliceElem => "sliceelem" | .arrayElem => "arrayelem"
  | .pointer => "pointer" | .self => "self" | .param => "param" | .global => "global"

/-- 場所ごとの検査（最後に、隣のフィールドと、隣の要素も出力する） -/
def spotCase (k : Kind) (f : Form) (sp : Spot) : ExecCase :=
  let t := s!"{f.tag}_{k.tag}"
  let hold := s!"Hold_{t}"
  let acts := placeActs f
  let lit := fun (v : Tree Nat) (a b : Nat) => hold ++ "{head: " ++ toString a ++ ", cells: " ++ litTree k.lit v ++ ", tail: " ++ toString b ++ "}"
  let slot := fun (e : String) => rowsSlot f e
  let code := fun (e : String) => codeOf k [slot e] acts
  let fn := fun (head e : String) => head ++ " {\n" ++ String.join ((code e).map fun l => s!"    {l}\n") ++ "}"
  let ends := fun (e : String) => "println(\"{" ++ e ++ ".head} {" ++ e ++ ".tail}\");"
  let dumpOf := fun (e : String) => s!"println(dump_{k.tag}_{f.tag}({e}));"
  let final := after [slot "rows"] acts 0
  let whole := Line.exact (shownTree k.shown final)
  let two := Line.exact "11 -22"
  let other := ofRows [[30, 31, 32], [33, 34, 35], [36, 37, 38]]
  let otherLine := Line.exact (shownTree k.shown other)
  let types := [s!"struct {hold} \{ tiny head; {f.ty k.ty} cells; short tail; }"]
  let base := linesOf k [slot "rows"] acts
  let made := fun (decls body : List String) (more : List Line) =>
    ({ name := s!"{sp.name}_{t}", decls := declsOf k [slot "rows"] acts ++ decls, body, expect := base ++ more } : ExecCase)
  match sp with
  | .field => made types ([s!"{hold} h = {lit (initial f) 11 22};", "h.tail = -22;"] ++ code "h.cells" ++ [ends "h"]) [two]
  | .nested => made (types ++ [s!"struct Room_{t} \{ long id; {hold} box; int last; }"])
      ([s!"Room_{t} m = Room_{t}\{id: 5000000001, box: {lit (initial f) 11 22}, last: -7};", "m.box.tail = -22;"] ++ code "m.box.cells" ++
        [ends "m.box", "println(\"{m.id} {m.last}\");"]) [two, Line.exact "5000000001 -7"]
  | .sliceElem => made types ([s!"{hold}[] hs = [];", s!"{hold} h0 = {lit other 1 2};", s!"{hold} h1 = {lit (initial f) 11 22};", "h1.tail = -22;", "hs.push(h0);", "hs.push(h1);"] ++
      code "hs[1].cells" ++ [ends "hs[1]", dumpOf "hs[0].cells"]) [two, otherLine]
  | .arrayElem => made types ([s!"{hold}[2] hs = [{lit other 1 2}, {lit (initial f) 11 22}];", "hs[1].tail = -22;"] ++ code "hs[1].cells" ++ [ends "hs[1]", dumpOf "hs[0].cells"])
      [two, otherLine]
  | .pointer => made (types ++ [fn s!"void through_{t}({hold}* p)" "p->cells"])
      [s!"{hold} h = {lit (initial f) 11 22};", "h.tail = -22;", s!"through_{t}(&h);", dumpOf "h.cells", ends "h"] [whole, two]
  | .self => made (types ++ [s!"impl {hold} \{\n" ++ fn "void work()" "self.cells" ++ "\n}"])
      [s!"{hold} h = {lit (initial f) 11 22};", "h.tail = -22;", "h.work();", dumpOf "h.cells", ends "h"] [whole, two]
  | .param => made [fn s!"void inside_{t}({f.ty k.ty} p)" "p", s!"{f.ty k.ty} made_{t}() \{\n    {f.ty k.ty} out = {litTree k.lit (initial f)};\n    return out;\n}"]
      [s!"{f.ty k.ty} rows = made_{t}();", dumpOf "rows", s!"inside_{t}(rows);"] [] |> fun c => { c with expect := Line.exact (shownTree k.shown (initial f)) :: c.expect }
  -- スライスのスライスのグローバル変数は、空で初期化してから、行を足す（リテラルでの初期化は、別の検査に分ける）
  | .global => made [s!"{f.ty k.ty} g_{t} = {if f == ss then "[]" else litTree k.lit (initial f)};"]
      ((if f == ss then [[4, 5, 6], [7], [8, 9]].zipIdx.flatMap fun (vs, i) => [s!"{k.ty}[] w{i} = {litTree k.lit (row vs)};", s!"g_{t}.push(w{i});"] else []) ++
        code s!"g_{t}" ++ [dumpOf s!"g_{t}"]) [whole]

/-- 場所ごとの検査（要素の型は、`long` と、`string` の入った構造体） -/
def spotCases (k : Kind) : List ExecCase := [ss, sa3, a3s].flatMap fun f => Spot.all.map (spotCase k f)

/-! ## 3段の入れ子 -/

/-- 3段のスライス（入れた後の変数は使わない。独立性は、別の検査に分ける） -/
def deepSlices (k : Kind) : ExecCase :=
  let slots : List Slot := [⟨"cube", [.slice, .slice, .slice], .node [], none⟩, ⟨"p", ss, ofRows [[4, 5], [6]], none⟩, ⟨"q", ss, ofRows [[7], [], [8, 9]], none⟩, ⟨"src", [.slice], row [10, 11], none⟩]
  let w := fun (p : List Nat) (v : Nat) => Act.op (.write (at' 0 p) (.leaf v))
  localCase s!"deep_sss_{k.tag}" k slots [.op (.pushCopy (at' 0 []) (at' 1 [])), .op (.pushCopy (at' 0 []) (at' 2 [])), .dump 0, .op (.read (at' 0 [0, 1, 0])),
    .op (.read (at' 0 [1, 2, 1])), .op (.len (at' 0 [1])), .op (.len (at' 0 [1, 2])), w [0, 0, 1] 20, w [1, 2, 0] 21, .dump 0, .op (.push (at' 0 [0, 1]) (.leaf 22)),
    .op (.push (at' 0 [1, 1]) (.leaf 23)), .op (.pushCopy (at' 0 [1]) (at' 3 [])), .op (.write (at' 3 [0]) (.leaf 24)), .dump 0, .op (.pop (at' 0 [0, 0])),
    .op (.read (at' 0 [1, 3])), .op (.drop (at' 0 [0])), .op (.read (at' 0 [0])), .dump 0]

/-- 2次元の固定長配列を要素とするスライス（要素へ書く値は、要素と同じ型にする。幅の違う整数を書く形は、別の検査に分ける） -/
def deepArrays (k : Kind) : ExecCase :=
  let plane := fun (n : Nat) => ofRows [[n, n + 1], [n + 2, n + 3], [n + 4, n + 5]]
  let slots : List Slot := [⟨"cube", [.slice, .fixed 3, .fixed 2], .node [], none⟩, ⟨"p", [.fixed 3, .fixed 2], plane 4, none⟩, ⟨"src", [.fixed 2], row [10, 11], none⟩]
  let w := fun (x : Nat) (p : List Nat) (v : Nat) => Act.writeGen (at' x p) v
  localCase s!"deep_sa3a2_{k.tag}" k slots [.op (.pushCopy (at' 0 []) (at' 1 [])), w 1 [2, 0] 20, .op (.pushCopy (at' 0 []) (at' 1 [])), .dump 0, .op (.read (at' 0 [0, 2, 1])),
    .op (.read (at' 0 [1, 2, 0])), .op (.len (at' 0 [1])), .op (.len (at' 0 [1, 2])), w 0 [0, 1, 1] 21, w 0 [1, 0, 0] 22, .dump 0, .dump 1, .op (.copy (at' 0 [1, 1]) (at' 2 [])),
    .op (.read (at' 0 [0, 2])), .poke (at' 0 [1, 2, 1]) 23, .op (.push (at' 0 []) (plane 30)), .op (.copy (at' 0 [0]) (at' 1 [])), .dump 0]

def deepCases (k : Kind) : List ExecCase := [deepSlices k, deepArrays k]

#guard (Act.op (.write (at' 0 [2, 1]) (.leaf 3))).code int [rowsSlot ss] 0 == ["rows[2][1] = -1;"]
#guard (Act.op (.push (at' 0 [1]) (.leaf 3))).code int [rowsSlot ss] 1 == ["int i1a0 = 1;", "rows[i1a0].push(-1);"]
-- 複合代入で進めた値は、番号 `b` の値と同じである
#guard ["tiny", "short", "long"].all fun t => [9, 11].all fun a =>
  let n := (nums.find? (·.name == t)).getD default
  let r := Compound.intInt .add n.ty .long (n.value a) (n.value 28 - n.value a)
  !r.panic && !r.unspec && r.val == n.value 28
#guard numShift "long" "x" 11 28 true == ["x++;", "x += 510000000000000322;"] && numShift "tiny" "x" 9 28 false == ["x += 57;"]
#guard ((kindCases int).map (·.expect.length)).all (· ≥ 2)

end CmVerify.Items.Cm.Mem06
