import CmVerify.Items.Cm.Mem08.Script

/-!
# CM-MEM-08 のアドレスを取る場所ごとの検査

8つの場所（ローカル変数、仮引数、グローバル変数、`static` 変数、フィールド、固定長配列の要素、スライスの要素、ポインタ変数）を、全ての場所の型と組み合わせる。
入れ子の場所（入れ子のフィールド、ポインタ越しのフィールド、`self` のフィールドなど）は、大きさの違う型だけと組み合わせる。

どの検査も、アドレスを取る場所の両隣に、同じ型の別の場所を置き、最後に読む（`static` 変数の検査だけは、呼び出しごとに読む）。
-/

namespace CmVerify.Items.Cm.Mem08

open CmVerify.Gen

/-- 名前の並びを、場所の番号から引く -/
def names (lo x hi : String) (n : Nat) : String := pick [lo, x, hi] n

/-- 取ったアドレスを通して読み書きし、場所を直接読む（場所 `1` のアドレスを、`p` と `q` に取る） -/
def core : List Act := [
  .show 1, .point 3 1, .load 3, .loadFn 3, .store 3 1, .grab 1, .storeFn 3 2, .grab 1, .storeAt 1 3, .grab 1, .loadArg 3, .loadAt 1,
  .point 4 1, .same 3 4, .sameAt 3 1, .sameAt 3 0, .sameAt 4 2, .storeGen 4 4, .load 3, .show 1, .show 0, .show 2]

/-- アドレスを取った後で場所へ直接書き、先に取ったポインタ越しに読む（代入が借用の規則に当たらない場所だけで使う） -/
def after : List Act := [.set 1 5, .load 3, .setGen 1 2, .loadFn 4, .set 0 1, .set 2 3, .loadArg 3, .show 0, .show 2]

/-- 3つの場所の、始めの値の番号 -/
def start : List Nat := [6, 0, 7]

/-- 検査を1つ作る -/
def caseOf (name : String) (k : Kind) (decls body : List String) (expect : List String) : ExecCase :=
  { name := s!"{name}_{k.tag}", decls := k.decls ++ decls, body, expect := exacts expect }

/-! ## 全ての型と組み合わせる場所 -/

/-- ローカル変数（代入してから、アドレスを取る） -/
def localActs : List Act := .show 1 :: .set 1 5 :: core

def localCase (k : Kind) : ExecCase :=
  caseOf "local" k [] ([s!"{k.ty} lo = {k.gen 6};", s!"{k.ty} x = {k.gen 0};", s!"{k.ty} hi = {k.gen 7};"] ++ codeOf k (names "lo" "x" "hi") localActs)
    (linesOf k start localActs)

/-- 仮引数（関数の中で直接代入しない。呼び出し側の変数は変わらない） -/
def paramCase (k : Kind) : ExecCase :=
  let t := k.tag
  caseOf "param" k [block s!"void param_{t}({k.ty} lo, {k.ty} x, {k.ty} hi)" (codeOf k (names "lo" "x" "hi") core)]
    [s!"{k.ty} a = {k.gen 6};", s!"{k.ty} b = {k.gen 0};", s!"{k.ty} c = {k.gen 7};", s!"param_{t}(a, b, c);",
      s!"println(show_{t}(a));", s!"println(show_{t}(b));", s!"println(show_{t}(c));"]
    (linesOf k start core ++ start.map k.shown)

/-- グローバル変数（直接の書き込みは、アドレスを取る関数より前に宣言した関数で行う） -/
def globalCase (k : Kind) : ExecCase :=
  let g := fun n => s!"g{n}_{k.tag}"
  let first : List Act := if k.init then [.show 1, .show 0] else [.setFn 0 6, .setFn 1 0, .setFn 2 7]
  let acts := first ++ core ++ [.setFn 1 5, .load 3, .setFn 0 1, .setFn 2 3, .grab 0, .grab 2, .loadFn 4]
  caseOf "global" k ((List.range 3).flatMap fun n =>
      [s!"{k.globalTy} {g n} = {k.expr (start[n]?.getD 0)};", block s!"void put{n}_{k.tag}({k.ty} v)" [s!"{g n} = v;"]])
    (codeOf k g acts) (linesOf k start acts)

/-- `static` 変数（関数を呼ぶたびに、前の呼び出しで取ったポインタ越しの書き込みを直接読む） -/
def staticCase (k : Kind) : ExecCase :=
  let t := k.tag
  let acts : List Act := [.slot 3 none, .load 3, .store 3 1, .slot 4 (some 2), .load 3, .same 3 4, .storeFn 3 3, .slot 5 none, .loadFn 5]
  let decl := fun n v => s!"static {k.ty} {n} = {k.fixed v};"
  caseOf "static" k [block s!"{k.ty}* slot_{t}(int k)" ([decl "lo" 6, decl "x" 0, decl "hi" 7] ++
      ["lo", "x", "hi"].map (fun n => s!"println(show_{t}({n}));") ++ [s!"if (k >= 0) \{ x = gen_{t}(k); }", "return &x;"])]
    (codeOf k (fun _ => "") acts) (linesOf k start acts)

/-- 前後に別の型のフィールドを置いた構造体 -/
def holder (k : Kind) : String := s!"struct Hold_{k.tag} \{ tiny head; {k.ty} lo; {k.ty} x; {k.ty} hi; tiny tail; }"

/-- 構造体のリテラル -/
def held (k : Kind) : String := s!"Hold_{k.tag}\{head: 11, lo: {k.gen 6}, x: {k.gen 0}, hi: {k.gen 7}, tail: 22}"

/-- 構造体の前後のフィールドを読む文 -/
def ends (h : String) : String := "println(\"{" ++ h ++ "head} {" ++ h ++ "tail}\");"

/-- 構造体の式 `h`（末尾の `.` か `->` を含む）のフィールドを、場所として使う検査 -/
def fieldOf (name : String) (k : Kind) (decls setup : List String) (h : String) : ExecCase :=
  caseOf name k (holder k :: decls) (setup ++ codeOf k (names (h ++ "lo") (h ++ "x") (h ++ "hi")) (core ++ after) ++ [ends h])
    (linesOf k start (core ++ after) ++ ["11 22"])

def fieldCase (k : Kind) : ExecCase := fieldOf "field" k [] [s!"Hold_{k.tag} h = {held k};"] "h."

/-- 固定長配列の要素（アドレスを取る要素の添字は変数） -/
def elemCase (k : Kind) : ExecCase :=
  caseOf "elem" k [] ([s!"{k.ty}[3] a = [{k.gen 6}, {k.gen 0}, {k.gen 7}];", "int m = 1;"] ++ codeOf k (names "a[0]" "a[m]" "a[2]") (core ++ after))
    (linesOf k start (core ++ after))

/-- スライスの要素 -/
def sliceCase (k : Kind) : ExecCase :=
  caseOf "sliceelem" k [] ([s!"{k.ty}[] xs = [];"] ++ start.map (fun n => s!"xs.push({k.gen n});") ++ ["int m = 2;"] ++
    codeOf k (names "xs[0]" "xs[1]" "xs[m]") (core ++ after)) (linesOf k start (core ++ after))

/-- ポインタ変数（ポインタへのポインタ越しに、値と、指す先の両方を書き換える） -/
def pointerCase (k : Kind) : ExecCase :=
  let acts : List Act := [.point 3 1, .point2 3, .load2, .store2 1, .grab 1, .aim 0, .load 3, .sameAt 3 0, .sameAt 3 1, .store 3 2, .grab 0,
    .load2, .aimFn 2, .loadFn 3, .storeFn 3 4, .grab 2, .load2, .show 1, .show 0]
  caseOf "pointer" k [block s!"void aim_{k.tag}(({k.ty}*)* out, {k.ty}* to)" ["*out = to;"]]
    ([s!"{k.ty} lo = {k.gen 6};", s!"{k.ty} x = {k.gen 0};", s!"{k.ty} hi = {k.gen 7};"] ++ codeOf k (names "lo" "x" "hi") acts) (linesOf k start acts)

/-- 全ての型と組み合わせる検査（スライスの `static` 変数と、スライスのスライスの要素は、今の `cm` で値が決まらないので、型の表からは作らない） -/
def kindCases (k : Kind) : List ExecCase :=
  [localCase k, paramCase k, globalCase k, fieldCase k, elemCase k, pointerCase k] ++ if k.tag == "slice" then [] else [staticCase k, sliceCase k]

/-! ## 入れ子の場所 -/

/-- 入れ子の場所と組み合わせる型（大きさが1、8、16バイトを超えるものと、文字列） -/
def nestKinds : List Kind := kinds.filter fun k => ["tiny", "long", "string", "big"].contains k.tag

/-- 構造体を中に持つ構造体の宣言 -/
def outer (k : Kind) : String := s!"struct Outer_{k.tag} \{ short pad; Hold_{k.tag} mid; Hold_{k.tag}[2] row; Hold_{k.tag}[] items; }"

def outerLit (k : Kind) : String := s!"Outer_{k.tag}\{pad: 7, mid: {held k}, row: [{held k}, {held k}], items: [{held k}, {held k}]}"

def nestCases (k : Kind) : List ExecCase :=
  -- グローバル変数と `static` 変数の構造体のフィールドへは、フィールドと同じ型の値だけを代入する
  let k' := { k with direct := false }
  let t := k.tag
  let h := held k
  let o := s!"Outer_{t} o = {outerLit k};"
  let body := fun (at_ : String) => codeOf k (names (at_ ++ "lo") (at_ ++ "x") (at_ ++ "hi")) (core ++ after) ++ [ends at_]
  let lines := linesOf k start (core ++ after) ++ ["11 22"]
  let call := fun (name : String) (decls setup : List String) => caseOf name k (holder k :: decls) setup lines
  [ fieldOf "inner" k [outer k] [o] "o.mid.",
    fieldOf "arrow" k [] [s!"Hold_{t} h = {h};", s!"Hold_{t}* hp = &h;"] "hp->",
    fieldOf "deref" k [] [s!"Hold_{t} h = {h};", s!"Hold_{t}* hp = &h;"] "(*hp).",
    fieldOf "arrowinner" k [outer k] [o, s!"Outer_{t}* op = &o;"] "op->mid.",
    fieldOf "rowfield" k [] [s!"Hold_{t}[2] hs = [{h}, {h}];", "int m = 1;"] "hs[m].",
    fieldOf "slicefield" k [] [s!"Hold_{t}[] hs = [{h}, {h}];", "int m = 1;"] "hs[m].",
    fieldOf "fieldrow" k [outer k] [o, "int m = 1;"] "o.row[m].",
    fieldOf "fieldslice" k [outer k] [o, "int m = 0;"] "o.items[m].",
    fieldOf "globalfield" k' [s!"Hold_{t} gh_{t} = Hold_{t}\{head: 11, lo: {k.expr 6}, x: {k.expr 0}, hi: {k.expr 7}, tail: 22};"] [] s!"gh_{t}.",
    fieldOf "staticfield" k' [] [s!"static Hold_{t} h = Hold_{t}\{head: 11, lo: {k.expr 6}, x: {k.expr 0}, hi: {k.expr 7}, tail: 22};"] "h.",
    call "paramfield" [block s!"void paramfield_{t}(Hold_{t} h)" (body "h.")] [s!"Hold_{t} h = {h};", s!"paramfield_{t}(h);"] ,
    call "selffield" [s!"impl Hold_{t} \{\n{block "void work()" (body "self.")}\n}"] [s!"Hold_{t} h = {h};", "h.work();"],
    caseOf "grid" k [] ([s!"{k.ty}[2][3] m = [[{k.gen 1}, {k.gen 2}], [{k.gen 6}, {k.gen 0}], [{k.gen 7}, {k.gen 3}]];", "int i = 1;", "int j = 1;"] ++
      codeOf k (names "m[1][0]" "m[i][j]" "m[2][0]") (core ++ after) ++ (["m[0][0]", "m[0][1]", "m[2][1]"].map fun e => s!"println(show_{t}({e}));"))
      (linesOf k start (core ++ after) ++ [1, 2, 3].map k.shown) ]

-- 変数の全体のアドレスを取る検査は、借用の規則に合う
#guard lawful localActs && lawful core
#guard !lawful (core ++ after)
#guard (linesOf (intKind "int" .int) start (core ++ after)).length == 21

end CmVerify.Items.Cm.Mem08
