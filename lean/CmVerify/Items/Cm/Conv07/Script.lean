import CmVerify.Items.Cm.Conv07.Elems

/-!
# CM-CONV-07 の検査の組み立て

検査の本体を、段（変換、配列への代入、スライスへの代入、`push`、出力）の並びとして書き、Cmの文と、出力されるはずの行の両方を、同じ並びから作る。

- 段ごとに、`CmVerify/Spec/SliceCopy.lean` の `step` で状態（配列の中身と、変換して作ったスライスの中身）を進める
- 出力の段は、その時点の状態から、出力されるはずの行を作る
- 変換元の経路（ローカル変数、配列リテラル、仮引数、ループで作った配列、`const`、グローバル変数、フィールド、配列の配列の要素、関数の戻り値）ごとに、配列を用意する文と、変換する位置に書く式を作る
- 書き換えに使う値は、検査の本体の先頭に置いた表 `alt`（要素が3つの固定長の配列）から読む
-/

namespace CmVerify.Items.Cm.Conv07

open CmVerify.Gen
open CmVerify.Spec

/-- 出力の1行に並べる欄 -/
inductive Out where
  /-- `k` 番目のスライスの中身（Cmの式は、期待する長さから作る） -/
  | sl (k : Nat) (call : Nat → String)
  /-- 配列の中身（Cmの式は、配列の式） -/
  | arr (expr : String)
  /-- 中身の決まったスライス -/
  | slOf (vals : List Atom) (call : Nat → String)
  /-- 中身の決まった配列 -/
  | arrOf (vals : List Atom) (expr : String)
  /-- 決まった表記（Cmの文字列の式と、出力されるはずの表記） -/
  | fixed (expr text : String)

/-- 検査の本体の1つの段 -/
inductive Act where
  /-- 状態を変えない文 -/
  | code (lines : List String)
  /-- 配列をスライスへ変換する文（変換が次の出力の式の中で起こるときは、文を空にする） -/
  | conv (lines : List String)
  /-- 配列の要素への代入 -/
  | wrArr (i : Nat) (v : Atom) (lines : List String)
  /-- `k` 番目のスライスの要素への代入 -/
  | wrSl (k i : Nat) (v : Atom) (lines : List String)
  /-- `k` 番目のスライスへの `push` -/
  | push (k : Nat) (v : Atom) (lines : List String)
  /-- 欄を ` | ` で区切って1行に出力する -/
  | out (parts : List Out) (what : String)
  /-- 何行かを出力する文（出力されるはずの行は、呼び出す側が意味論の定義から作って渡す） -/
  | say (lines : List String) (texts : List String) (what : String)

/-- 段の並びから作ったもの -/
structure Played where
  /-- Cmの文 -/
  body : List String := []
  /-- 出力されるはずの行 -/
  expect : List Line := []
  /-- 配列を出力する関数が要る、配列の長さ -/
  arrLens : List Nat := []
  /-- 出力の欄が、まだ作っていないスライスを指していないかどうか -/
  sound : Bool := true
  deriving Inhabited

/-- 段の並びを、状態を進めながら、Cmの文と期待する行にする -/
def play (e : Elem) (vals : List Atom) (acts : List Act) : Played :=
  let (_, played) := acts.foldl (init := (SliceCopy.start vals, ({} : Played))) fun (st, p) act =>
    match act with
    | .code ls => (st, { p with body := p.body ++ ls })
    | .conv ls => (SliceCopy.step st .convert, { p with body := p.body ++ ls })
    | .wrArr i v ls => (SliceCopy.step st (.writeArray i v), { p with body := p.body ++ ls })
    | .wrSl k i v ls => (SliceCopy.step st (.writeSlice k i v), { p with body := p.body ++ ls })
    | .push k v ls => (SliceCopy.step st (.pushSlice k v), { p with body := p.body ++ ls })
    | .say ls texts what =>
      (st, { p with body := p.body ++ ls, expect := p.expect ++ texts.map fun t => Line.exact t what })
    | .out parts what =>
      let pieces := parts.map fun part =>
        match part with
        | .sl k call =>
          let xs := st.slices.getD k []
          (call (SliceCopy.len xs), Elem.render xs, ([] : List Nat), decide (k < st.slices.length))
        | .arr expr => (s!"{e.arrFn st.array.length}({expr})", Elem.renderArr st.array, [st.array.length], true)
        | .slOf xs call => (call (SliceCopy.len xs), Elem.render xs, [], true)
        | .arrOf xs expr => (s!"{e.arrFn xs.length}({expr})", Elem.renderArr xs, [xs.length], true)
        | .fixed expr text => (expr, text, [], true)
      let stmt := "println(" ++ " + \" | \" + ".intercalate (pieces.map (·.1)) ++ ");"
      let line := Line.exact (" | ".intercalate (pieces.map (·.2.1))) what
      (st, { body := p.body ++ [stmt], expect := p.expect ++ [line],
             arrLens := dedup (p.arrLens ++ pieces.flatMap (·.2.2.1)),
             sound := p.sound && pieces.all (·.2.2.2) })
  played

/-- 変換元の経路 -/
inductive Src where
  /-- 配列リテラルで初期化したローカル変数 -/
  | var
  /-- 変換する位置へ直接書いた配列リテラル -/
  | lit
  /-- 固定長の配列の仮引数（検査の本体を、配列を受け取る関数の中に置く） -/
  | param
  /-- 表の値をループで写して作ったローカル変数 -/
  | built
  /-- グローバルの `const` の配列 -/
  | const
  /-- グローバル変数の配列 -/
  | global
  /-- 構造体のフィールドの配列 -/
  | field
  /-- ポインタを経由して読む、構造体のフィールドの配列 -/
  | ptrField
  /-- 配列の配列の要素 -/
  | elem
  /-- 配列を返す関数の戻り値 -/
  | call
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 組み合わせの名前に付ける語 -/
def Src.word : Src → String
  | .var => "var"
  | .lit => "lit"
  | .param => "param"
  | .built => "built"
  | .const => "const"
  | .global => "global"
  | .field => "field"
  | .ptrField => "ptrfield"
  | .elem => "elem"
  | .call => "call"

/-- 検査の形へ渡すもの -/
structure Ctx where
  e : Elem
  /-- 配列の長さ -/
  n : Nat
  /-- 組み合わせの名前（検査ごとの宣言の名前の一部にも使う） -/
  name : String
  /-- 配列の中身 -/
  vals : List Atom
  /-- 変換する位置に書く式（配列の式か、配列リテラル） -/
  src : String
  /-- 要素へ代入できる配列の式（配列リテラル、`const`、関数の戻り値には無い） -/
  w : Option String
  /-- 後から中身を読める配列の式（配列リテラルと関数の戻り値には無い） -/
  r : Option String
  /-- 配列リテラルを直接書く経路かどうか -/
  lit : Bool
  /-- 値の番号をずらす量 -/
  shift : Nat
  deriving Inhabited

namespace Ctx

/-- ひな形の中の目印を置き換える -/
def fill (c : Ctx) (t : String) : String :=
  [ ("@SHOW", c.e.showFn), ("@SLICE", c.e.sliceTy), ("@ARRAY", c.e.arrayTy c.n), ("@SRC", c.src), ("@CASE", c.name),
    ("@LIT", c.e.arrLit c.vals), ("@T", c.e.name), ("@G", c.e.tag), ("@N", toString c.n) ].foldl
    (fun acc (k, v) => acc.replace k v) t

/-- スライスを1行にする式のひな形から、期待する長さを受け取って式を作る関数を作る（`@LEN` が、期待する長さになる） -/
def call (c : Ctx) (t : String) : Nat → String := fun n => (c.fill t).replace "@LEN" (toString n)

/-- スライスの式を1行にする呼び出し -/
def view (c : Ctx) (expr : String) : Nat → String := c.call ("@SHOW(" ++ expr ++ ", @LEN)")

/-- 後から読める配列があれば、その中身を出力する欄 -/
def arrOut (c : Ctx) : List Out :=
  match c.r with
  | some a => [.arr a]
  | none => []

/-- 書き換えに使う値（表 `alt` の `i` 番目） -/
def alt (c : Ctx) (i : Nat) : Atom := c.e.atom (3 + c.shift + i)

/-- 配列の中身と違う並び（長さ `n`。もう1つの配列や、先に入れておくスライスに使う） -/
def other (c : Ctx) (n : Nat) : List Atom := (List.range n).map fun i => c.e.atom (i + c.shift + 2)

/-- 配列へ書ける経路で、配列の先頭の要素を書き換えてから、もう一度出力する段 -/
def follow (c : Ctx) (outs : List Out) : List Act :=
  match c.w with
  | some a =>
    [ .wrArr 0 (c.alt 0) [s!"{a}[0] = alt[0];"],
      .out (outs ++ [.arr a]) "変換の後で配列の要素を書き換えた後" ]
  | none => []

end Ctx

/-- 検査の形が作るもの -/
structure Built where
  /-- トップレベルの宣言 -/
  decls : List String := []
  /-- 検査の本体の段 -/
  acts : List Act

/-- 変換の前後に置いた2つの値を出力する欄（`11 22` と出力されるはず） -/
def guard2 (before after : String) : Out := .fixed ("\"{" ++ before ++ "} {" ++ after ++ "}\"") "11 22"

/--
変換したスライスを持ち続ける形（`view` は、スライスを1行にする式のひな形）。

1. 変換する
2. スライスを出力する
3. 配列へ書ける経路では、配列の先頭の要素を書き換えてから、スライスと配列を出力する（スライスは変わらない）
-/
def heldBy (c : Ctx) (decls pre conv : List String) (view : String) (extra : List Out := [])
    (follow : Bool := true) : Built :=
  let shown := Out.sl 0 (c.call view)
  { decls := decls.map c.fill,
    acts := [.code (pre.map c.fill), .conv (conv.map c.fill), .out (extra ++ [shown]) "変換したスライス"] ++
      (if follow then c.follow (extra ++ [shown]) else []) }

/-- 変換したスライスを、式 `dst` で読める場所に持ち続ける形 -/
def held (c : Ctx) (decls pre conv : List String) (dst : String) (extra : List Out := [])
    (follow : Bool := true) : Built :=
  heldBy c decls pre conv ("@SHOW(" ++ dst ++ ", @LEN)") extra follow

/--
出力の式を評価するたびに変換が起こる形（実引数など。`view` は、変換を含む、スライスを1行にする式のひな形）。

1. 変換して出力する
2. 配列へ書ける経路では、配列の先頭の要素を書き換えてから、もう一度変換して出力する（書き換えた後の中身が変換される）
-/
def fresh (c : Ctx) (decls pre : List String) (view : String) (follow : Bool := true) : Built :=
  { decls := decls.map c.fill,
    acts := [.code (pre.map c.fill), .conv [], .out [.sl 0 (c.call view)] "変換したスライス"] ++
      (match follow, c.w with
       | true, some a =>
         [ .wrArr 0 (c.alt 0) [s!"{a}[0] = alt[0];"], .conv [],
           .out [.sl 1 (c.call view), .arr a] "配列の要素を書き換えてから、もう一度変換したスライス" ]
       | _, _ => []) }

/--
先に別のスライスが入っている場所へ、変換したスライスを入れる形。

1. 先に入っているスライスを出力する（先の代入が最適化で消えないようにする）
2. 変換して入れる
3. スライスを出力する（先に入っていた値が残らない）
4. 配列へ書ける経路では、配列の先頭の要素を書き換えてから、スライスと配列を出力する
-/
def stored (c : Ctx) (decls pre : List String) (target : String) (old : List Atom) (store : List String)
    (extra : List Out := []) : Built :=
  let call := c.view target
  { decls := decls.map c.fill,
    acts := [.code (pre.map c.fill), .out (extra ++ [.slOf old call]) "先に入れた値",
             .conv (store.map c.fill), .out (extra ++ [.sl 0 call]) "変換したスライス"] ++
      c.follow (extra ++ [.sl 0 call]) }

/-- 構造体のフィールドに配列を置く経路で使う構造体の宣言 -/
def holdDecl (e : Elem) (n : Nat) : String :=
  s!"struct Hold{n}_{e.tag} \{ int before; {e.arrayTy n} cells; int after; }"

/-- 変換元の経路ごとの、配列を用意する文と、変換する位置に書く式 -/
structure Prep where
  decls : List String := []
  pre : List String := []
  expr : String
  /-- 要素へ代入できる配列の式 -/
  w : Option String := none
  /-- 要素へは代入できないが、後から中身を読める配列の式 -/
  ro : Option String := none
  vals : List Atom
  deriving Inhabited

/-- 変換元を用意する（`fixed` を渡すと、配列の中身をその並びにする） -/
def prepare (e : Elem) (n : Nat) (name : String) (src : Src) (shift : Nat) (fixed : Option (List Atom)) : Prep :=
  let vals := fixed.getD ((List.range n).map fun i => e.atom (i + shift))
  let lit := e.arrLit vals
  match src with
  | .var => { pre := [s!"{e.arrayTy n} a = {lit};"], expr := "a", w := some "a", vals }
  | .lit => { expr := lit, vals }
  | .param => { expr := "a", w := some "a", vals }
  | .built =>
    let table := (List.range 6).map fun j => e.atom (j + shift)
    let made := (List.range n).map fun i => e.atom ((i * 5 + 2) % 6 + shift)
    { pre := [ s!"{e.arrayTy 6} table = {e.arrLit table};",
               s!"{e.arrayTy n} a = {e.arrLit ((List.range n).map fun _ => e.atom shift)};",
               s!"for (int i = 0; i < {n}; i++) \{ a[i] = table[(i * 5 + 2) % 6]; }" ],
      expr := "a", w := some "a", vals := made }
  | .const => { decls := [s!"const {e.arrayTy n} KC_{name} = {lit};"], expr := s!"KC_{name}", ro := some s!"KC_{name}", vals }
  | .global =>
    { decls := [s!"{e.arrayTy n} gv_{name} = {lit};"], expr := s!"gv_{name}", w := some s!"gv_{name}", vals }
  | .field =>
    { decls := [holdDecl e n], pre := [s!"Hold{n}_{e.tag} h = \{before: 11, cells: {lit}, after: 22};"],
      expr := "h.cells", w := some "h.cells", vals }
  | .ptrField =>
    { decls := [holdDecl e n],
      pre := [s!"Hold{n}_{e.tag} h = \{before: 11, cells: {lit}, after: 22};", s!"Hold{n}_{e.tag}* hp = &h;"],
      expr := "hp->cells", w := some "hp->cells", vals }
  | .elem =>
    let row := e.arrLit ((List.range n).map fun i => e.atom (i + shift + 2))
    { pre := [s!"{e.name}[{n}][2] grid = [{row}, {lit}];"], expr := "grid[1]", w := some "grid[1]", vals }
  | .call =>
    { decls := [s!"{e.arrayTy n} mk_{name}() \{ {e.arrayTy n} made = {lit}; return made; }"],
      expr := s!"mk_{name}()", vals }

/-- 検査を作る（`.param` の経路では、本体を、配列を受け取る関数の中に置く） -/
def mkCase (name : String) (e : Elem) (n : Nat) (src : Src) (shape : Ctx → Built) (shift : Nat := 0)
    (fixed : Option (List Atom) := none) : ExecCase :=
  let prep := prepare e n name src shift fixed
  let c : Ctx :=
    { e, n, name, vals := prep.vals, src := prep.expr, w := prep.w, r := prep.w <|> prep.ro, lit := src == .lit, shift }
  let b := shape c
  let altLine := s!"{e.arrayTy 3} alt = {e.arrLit [c.alt 0, c.alt 1, c.alt 2]};"
  let played := play e prep.vals ([Act.code (prep.pre ++ [altLine])] ++ b.acts)
  let helpers := e.typeDecls ++ [e.showDecl] ++ played.arrLens.map e.arrDecl
  -- まだ作っていないスライスを出力しようとした検査は、必ず失敗する行を足して、気づけるようにする
  let expect := if played.sound then played.expect else played.expect ++ [Line.exact "検査の作り方の誤り" "段の並び"]
  match src with
  | .param =>
    let fn := s!"void run_{name}({e.arrayTy n} a) \{\n" ++ "\n".intercalate (played.body.map ("    " ++ ·)) ++ "\n}"
    { name, decls := helpers ++ prep.decls ++ b.decls ++ [fn],
      body := [s!"{e.arrayTy n} origin = {e.arrLit prep.vals};", s!"run_{name}(origin);"], expect }
  | _ => { name, decls := helpers ++ prep.decls ++ b.decls, body := played.body, expect }

-- 段の並びから、Cmの文と期待する行が作られる
#guard
  let p := play (.int .int) [.n 1, .n 2, .n 3]
    [ .conv ["int[] s = a;"], .out [.sl 0 fun n => s!"show_int(s, {n})"] "",
      .wrArr 0 (.n 9) ["a[0] = 9;"], .push 0 (.n 4) ["s.push(4);"],
      .out [.sl 0 (fun n => s!"show_int(s, {n})"), .arr "a", .fixed "\"x\"" "x"] "" ]
  p.body == ["int[] s = a;", "println(show_int(s, 3));", "a[0] = 9;", "s.push(4);",
             "println(show_int(s, 4) + \" | \" + arr3_int(a) + \" | \" + \"x\");"] &&
  p.expect.map (·.text) == ["len=3 1 2 3", "len=4 1 2 3 4 | arr 9 2 3 | x"] && p.arrLens == [3] && p.sound
-- まだ作っていないスライスを出力する並びは、誤りとして分かる
#guard !(play (.int .int) [.n 1] [.out [.sl 0 fun _ => "x"] ""]).sound
-- 目印の置き換え
#guard
  let c : Ctx := { e := .int .long, n := 3, name := "x_long", vals := (Elem.int .long).base 3, src := "a", w := some "a",
                   r := some "a", lit := false, shift := 0 }
  c.fill "@SLICE got = keep@N_@G(@SRC); // @ARRAY @T @CASE @SHOW @LIT" ==
    "long[] got = keep3_long(a); // long[3] long x_long show_long [0, 1, 9223372036854775807]" &&
  c.call "@SHOW(@SRC, @LEN)" 4 == "show_long(a, 4)" && c.view "got" 3 == "show_long(got, 3)"
-- 変換元の経路ごとの式
#guard (prepare (.int .int) 3 "c" .var 0 none).pre == ["int[3] a = [0, 1, 2147483647];"]
#guard (prepare (.int .int) 3 "c" .lit 0 none).expr == "[0, 1, 2147483647]"
#guard (prepare (.int .int) 3 "c" .elem 0 none).pre == ["int[3][2] grid = [[2147483647, -2147483648, 16777217], [0, 1, 2147483647]];"]
#guard (prepare (.int .int) 4 "c" .built 0 none).vals == [.n 2147483647, .n 1, .n 0, .n (-1)]
#guard (prepare (.int .int) 4 "c" .var 0 (some [.n 0, .n 0, .n 30, .n 40])).pre == ["int[4] a = [0, 0, 30, 40];"]

end CmVerify.Items.Cm.Conv07
