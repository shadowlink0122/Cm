import CmVerify.Items.Cm.Conv09.Kinds

/-!
# CM-CONV-09 の検査の組み立て

検査の本体を、段（具象の変数の宣言、変換、コピー、代入、書き換え、出力）の並びとして書き、Cmの文と、出力されるはずの行の両方を、同じ並びから作る。

- 段ごとに、`CmVerify/Spec/Upcast.lean` の `step` で、記憶域（セル）とインターフェース値を進める
- 出力の段は、その時点の状態から、出力されるはずの行を作る（インターフェース値を通して読む値は `Upcast.view`、呼ばれる実装は `Upcast.tableOf` で求める）
- 書き込む値は、段を進めるたびに世代を1つ進めて選ぶ（どの値も、その位置に前にあった値と違うので、書き込みが届かなかったときに必ず出力が変わる）
  - 具象の変数へ直接書く値は、フィールドの幅いっぱいを使う値にする
  - インターフェース値を通して書く値は、`put(i, 10 * 世代 + i)` にする（文の中の目印 `@B` が `10 * 世代` になる）
- 変換の形（値、`as` を書いた値、ポインタ、`as` を書いたポインタ）ごとに、変換する位置に書く式と、読み書きに使う補助の関数を選ぶ
-/

namespace CmVerify.Items.Cm.Conv09

open CmVerify.Gen
open CmVerify.Spec

/-- 変換の形 -/
inductive Form where
  /-- 値からの暗黙の変換（`I i = s;`） -/
  | val
  /-- 値からの、`as` による変換（`s as I`） -/
  | as
  /-- ポインタからの暗黙の変換（`I* p = &s;`） -/
  | ptr
  /-- ポインタからの、`as` による変換（`&s as I*`） -/
  | ptrAs
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Form

/-- ポインタからの変換かどうか -/
def isPtr : Form → Bool
  | .ptr | .ptrAs => true
  | _ => false

/-- `as` を書く変換かどうか -/
def isAs : Form → Bool
  | .as | .ptrAs => true
  | _ => false

/-- 検査の名前に使う語 -/
def word : Form → String
  | .val => "val"
  | .as => "as"
  | .ptr => "ptr"
  | .ptrAs => "ptras"

/-- 説明に使う語 -/
def label : Form → String
  | .val => "値からの暗黙の変換"
  | .as => "値からの as による変換"
  | .ptr => "ポインタからの暗黙の変換"
  | .ptrAs => "ポインタからの as による変換"

/-- 変換先の型 -/
def ty (f : Form) (iface : String := "Probe") : String := if f.isPtr then s!"{iface}*" else iface

/-- 変換する位置に書く式（`e` は、変換元の具象の値を表す式） -/
def src (f : Form) (e : String) (iface : String := "Probe") : String :=
  match f with
  | .val => e
  | .as => s!"{e} as {iface}"
  | .ptr => s!"&{e}"
  | .ptrAs => s!"&{e} as {iface}*"

/-- 変換した値 `e` を通して、全ての位置を読んだ行を返すCmの式 -/
def see (f : Form) (e : String) (n : Nat) : String :=
  if f.isPtr then s!"cv_pface({e}, {n})" else s!"cv_face({e}, {n})"

/-- 変換した値 `e` を通して、全ての位置へ書く文 -/
def poke (f : Form) (e : String) (n : Nat) : String :=
  if f.isPtr then s!"cv_ppoke({e}, {n}, @B);" else s!"cv_poke({e}, {n}, @B);"

/-- 受け取った値を通して読み、全ての位置へ書き、もう1回読んだ行を返す関数の名前 -/
def touch (f : Form) : String := if f.isPtr then "cv_ptouch" else "cv_touch"

/-- 全ての形 -/
def all : List Form := [.val, .as, .ptr, .ptrAs]

end Form

/-- 出力の1行に並べる欄 -/
inductive Out where
  /-- インターフェース値を通して、全ての位置を読んだ行（Cmの式は、行を返す式） -/
  | face (value : Nat) (expr : String)
  /-- インターフェース値を通して、1つの位置を読んだ値（Cmの式は、整数の式） -/
  | slot (value : Nat) (i : Nat) (expr : String)
  /-- `Alt` の値を通して読んだ行（Cmの式は、行を返す式） -/
  | alt (value : Nat) (expr : String)
  /-- 具象の変数を直接読んだ行（Cmの式は、変数を表す式） -/
  | cell (cell : Nat) (lv : String)
  /-- 前の段（`touch`）が作った行（Cmの式は、その行を持つ変数） -/
  | held (i : Nat) (expr : String)
  /-- 決まった表記（Cmの文字列の式と、出力されるはずの表記） -/
  | fixed (expr text : String)

/-- 検査の本体の1つの段 -/
inductive Act where
  /-- 状態を変えない文 -/
  | code (lines : List String)
  /-- 具象の変数の宣言（文の中の目印 `@I` が型の名前なしの構造体リテラルに、`@T` が型の名前つきの構造体リテラルになる） -/
  | var (k : Kind) (lines : List String)
  /-- 値からの変換（新しいインターフェース値ができる） -/
  | up (cell : Nat) (lines : List String) (iface : String := "Probe")
  /-- ポインタからの変換（新しいインターフェースへのポインタができる） -/
  | upPtr (cell : Nat) (lines : List String) (iface : String := "Probe")
  /-- インターフェース値のコピー（新しいインターフェース値ができる） -/
  | copy (value : Nat) (lines : List String)
  /-- 既にあるインターフェース値への、値から変換した値の代入 -/
  | setUp (dst cell : Nat) (lines : List String)
  /-- 既にあるインターフェースへのポインタへの、ポインタから変換した値の代入 -/
  | setUpPtr (dst cell : Nat) (lines : List String)
  /-- 既にあるインターフェース値への、別のインターフェース値の代入 -/
  | setCopy (dst src : Nat) (lines : List String)
  /-- インターフェース値を通した、全ての位置への書き込み（文の中の目印 `@B` が、書く値の先頭になる） -/
  | poke (value : Nat) (lines : List String)
  /-- インターフェース値を通して読み、全ての位置へ書き、もう1回読んだ行を作る（文の中の目印 `@B` が、書く値の先頭になる） -/
  | touch (value : Nat) (lines : List String)
  /-- 具象の変数 `lv` の全ての位置への、直接の書き込み -/
  | write (cell : Nat) (lv : String)
  /-- `Alt` の値を通した変更（最後の位置へ `amount` を足す） -/
  | shift (value : Nat) (amount : Int) (lines : List String)
  /-- 欄を ` | ` で区切って1行に出力する -/
  | out (parts : List Out) (what : String)
  /-- 前の段（`touch`）が作った行が、呼び出し先の中で1行として出力される（文は、前の段と宣言にある。`rest` は、同じ行に ` | ` で区切って続く欄で、期待する表記だけを使う） -/
  | said (i : Nat) (what : String) (rest : List Out := [])

/-- 段の並びから作ったもの -/
structure Played where
  /-- Cmの文 -/
  body : List String := []
  /-- 出力されるはずの行 -/
  expect : List Line := []
  /-- 記憶域とインターフェース値 -/
  state : Upcast.State (List Int) := {}
  /-- セルごとの構造体 -/
  kinds : List Kind := []
  /-- 宣言した具象の変数の数 -/
  vars : Nat := 0
  /-- 次の書き込みに使う値の世代 -/
  gen : Nat := 5
  /-- `touch` が作った行 -/
  held : List String := []
  /-- 段の並びに誤り（無いセルやインターフェース値を指す、世代が足りない）が無いかどうか -/
  sound : Bool := true
  deriving Inhabited

namespace Played

/-- インターフェース値が指す値と、呼ばれる実装の構造体 -/
def target (p : Played) (value : Nat) : Option (Kind × List Int) :=
  match Upcast.view p.state value, Upcast.tableOf p.state value with
  | some vals, some t => (Kind.byName t.type).map fun k => (k, vals)
  | _, _ => none

/-- インターフェース値を通して、全ての位置を読んだ行 -/
def faceText (p : Played) (value : Nat) : Option String := (p.target value).map fun (k, vals) => k.faceText vals

end Played

/-- 段を1つ進める -/
def advance (p : Played) (act : Act) : Played :=
  let fill (ls : List String) : List String := ls.map (·.replace "@B" (toString (10 * p.gen)))
  let bad : Played := { p with sound := false }
  -- 変換の段（`mk` は、変換元のセルとメソッドの表から、意味論の操作を作る）
  let convert (cell : Nat) (ls : List String) (iface : String) (fresh : Bool)
      (mk : Nat → Upcast.Table → Upcast.Step (List Int)) : Played :=
    match p.kinds[cell]? with
    | some k =>
      { p with body := p.body ++ ls
               state := Upcast.step p.state (mk cell { type := k.name, iface })
               kinds := if fresh then p.kinds ++ [k] else p.kinds }
    | none => bad
  -- インターフェース値を通して、全ての位置へ書く
  let poked (value : Nat) : Option Played :=
    (p.target value).map fun (k, _) =>
      { p with state := Upcast.step p.state (.call value fun _ => k.poked p.gen)
               gen := p.gen + 1
               sound := p.sound && p.gen ≤ 12 }
  -- 出力の欄の、Cmの式と、出力されるはずの表記
  let piece (part : Out) : Option (String × String) :=
    match part with
    | .face value expr => (p.faceText value).map fun text => (expr, text)
    | .slot value i expr =>
      (p.target value).bind fun (k, vals) =>
        match k.slots[i]?, vals[i]? with
        | some s, some v => some ("\"{" ++ expr ++ "}\"", Kind.seen s v)
        | _, _ => none
    | .alt value expr => (p.target value).map fun (k, vals) => (expr, k.altText vals)
    | .cell cell lv =>
      match p.kinds[cell]?, p.state.cells[cell]? with
      | some k, some vals => some (k.showCall lv, Kind.showText vals)
      | _, _ => none
    | .held i expr => (p.held[i]?).map fun text => (expr, text)
    | .fixed expr text => some (expr, text)
  match act with
  | .code ls => { p with body := p.body ++ ls }
  | .var k ls =>
    let put := fun (l : String) => (l.replace "@I" (k.lit p.vars)).replace "@T" (k.tlit p.vars)
    { p with body := p.body ++ ls.map put
             state := Upcast.step p.state (.declare (k.vals p.vars))
             kinds := p.kinds ++ [k]
             vars := p.vars + 1
             sound := p.sound && p.vars < 4 }
  | .up cell ls iface => convert cell ls iface true .upcastValue
  | .upPtr cell ls iface => convert cell ls iface false .upcastPointer
  | .copy value ls =>
    if (p.state.values[value]?).isSome then
      { p with body := p.body ++ ls, state := Upcast.step p.state (.copy value) }
    else bad
  | .setUp dst cell ls =>
    if (p.state.values[dst]?).isSome then convert cell ls ((p.state.values[dst]?).map (·.vtable.iface) |>.getD "Probe") true (.assignValue dst)
    else bad
  | .setUpPtr dst cell ls =>
    if (p.state.values[dst]?).isSome then convert cell ls ((p.state.values[dst]?).map (·.vtable.iface) |>.getD "Probe") false (.assignPointer dst)
    else bad
  | .setCopy dst src ls =>
    if (p.state.values[dst]?).isSome && (p.state.values[src]?).isSome then
      { p with body := p.body ++ ls, state := Upcast.step p.state (.assignCopy dst src) }
    else bad
  | .poke value ls =>
    match poked value with
    | some q => { q with body := p.body ++ fill ls }
    | none => bad
  | .touch value ls =>
    match p.faceText value, poked value with
    | some before, some q =>
      match q.faceText value with
      | some after => { q with body := p.body ++ fill ls, held := p.held ++ [s!"{before} > {after}"] }
      | none => bad
    | _, _ => bad
  | .write cell lv =>
    match p.kinds[cell]? with
    | some k =>
      let vals := k.wide p.gen
      { p with body := p.body ++ k.writeStmts lv vals
               state := Upcast.step p.state (.write cell fun _ => vals)
               gen := p.gen + 1
               sound := p.sound && p.gen ≤ 12 }
    | none => bad
  | .shift value amount ls =>
    if (p.target value).isSome then
      { p with body := p.body ++ ls
               state := Upcast.step p.state (.call value fun vals =>
                 match vals.getLast? with
                 | some last => vals.dropLast ++ [last + amount]
                 | none => vals) }
    else bad
  | .said i what rest =>
    let pieces := rest.map piece
    match p.held[i]?, pieces.all (·.isSome) with
    | some text, true =>
      { p with expect := p.expect ++ [Line.exact (" | ".intercalate ([text] ++ (pieces.filterMap id).map (·.2))) what] }
    | _, _ => bad
  | .out parts what =>
    let pieces := parts.map piece
    if pieces.all (·.isSome) then
      let ps := pieces.filterMap id
      let stmt := "println(" ++ " + \" | \" + ".intercalate (ps.map (·.1)) ++ ");"
      { p with body := p.body ++ [stmt], expect := p.expect ++ [Line.exact (" | ".intercalate (ps.map (·.2))) what] }
    else bad

/-- 段の並びを、状態を進めながら、Cmの文と期待する行にする -/
def play (acts : List Act) : Played := acts.foldl advance {}

/-- 段の並びに誤りがあったときに、期待する行の代わりに置く目印 -/
def unsoundMark : String := "検査の作り方の誤り"

/-- 段の並びから、1つの検査を作る（`decls` は、構造体と補助の関数のほかに要る宣言） -/
def mkCase (name : String) (decls : List String) (acts : List Act) : ExecCase :=
  let p := play acts
  let kinds := dedup (p.kinds.map (·.name)) |>.filterMap Kind.byName
  { name
    decls := [probeDecl] ++ kinds.flatMap (·.decls) ++ helperDecls ++ decls
    body := p.body
    expect := if p.sound && !p.expect.isEmpty then p.expect else [Line.exact unsoundMark] }

/-- 変換の段（形に合わせて、値からの変換かポインタからの変換にする） -/
def Form.up (f : Form) (cell : Nat) (lines : List String) : Act :=
  if f.isPtr then .upPtr cell lines else .up cell lines

/-- 代入の段（形に合わせて、値からの変換かポインタからの変換にする） -/
def Form.setUp (f : Form) (dst cell : Nat) (lines : List String) : Act :=
  if f.isPtr then .setUpPtr dst cell lines else .setUp dst cell lines

/--
変換した値を表す式 `e` で読める場所の、変換の後の確かめ。

1. 変換の直後に、インターフェース値を通して全ての位置を読む
2. 変換元 `lv` の全ての位置を直接書き換えて、インターフェース値と変換元を読む
3. インターフェース値を通して全ての位置を書き換えて、インターフェース値と変換元を読む
-/
def checkAfter (k : Kind) (f : Form) (value cell : Nat) (e lv : String) : List Act :=
  let n := k.size
  [ .out [.face value (f.see e n)] "変換の直後に読んだ値",
    .write cell lv,
    .out [.face value (f.see e n), .cell cell lv] "変換元を書き換えた後の、インターフェース値と変換元",
    .poke value [f.poke e n],
    .out [.face value (f.see e n), .cell cell lv] "インターフェース値を通して書き換えた後の、インターフェース値と変換元" ]

/-- 変換元を書き換えられない場所（関数の戻り値、構造体リテラル）の、変換の後の確かめ -/
def checkValue (k : Kind) (f : Form) (value : Nat) (e : String) : List Act :=
  let n := k.size
  [ .out [.face value (f.see e n)] "変換の直後に読んだ値",
    .poke value [f.poke e n],
    .out [.face value (f.see e n)] "インターフェース値を通して書き換えた後の値" ]

end CmVerify.Items.Cm.Conv09
