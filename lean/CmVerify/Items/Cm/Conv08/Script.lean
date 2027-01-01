import CmVerify.Items.Cm.Conv08.Elems

/-!
# CM-CONV-08 の検査の組み立て

検査の本体を、段（配列への代入、ポインタ越しの書き込み、複製への代入、出力）の並びとして書き、Cmの文と、出力されるはずの行の両方を、同じ並びから作る。

- 段ごとに、`CmVerify/Spec/Decay.lean` の `step` で配列の中身を進める
- 出力の段は、その時点の配列の中身から、出力されるはずの行を作る（ポインタ越しに読んだ値は、`Decay.view` と `Decay.deref` で求める）
- 書き込む値は、段を進めるときに、その位置の今の値と違う値を選ぶ（書き込みが届かなかったときに、必ず出力が変わる）
  - 選んだ値は、検査の本体の先頭に置く表 `alt` に並べ、文の中の目印 `@V` を `alt[k]` に置き換える
- 変換元の種類ごとに、配列を用意する文と、変換する位置に書く式を作る
  - 変数の名前だけの式は、ローカル変数、仮引数、グローバル変数、`static` 変数である
  - 変数の名前でない式は、フィールド、ポインタ経由のフィールド、配列の配列の1行、`self` のフィールド、配列へのポインタのデリファレンス、グローバル変数の構造体のフィールドである
-/

namespace CmVerify.Items.Cm.Conv08

open CmVerify.Gen
open CmVerify.Spec

/-- 出力の1行に並べる欄 -/
inductive Out where
  /-- 配列の中身（Cmの式は、配列の式） -/
  | arr (expr : String)
  /-- 変換したポインタ越しに、全ての要素を添字で読んだ行（Cmの式は、行を返す式） -/
  | sub (expr : String)
  /-- 変換したポインタ越しに、全ての要素を `*(p + i)` で読んだ行（Cmの式は、行を返す式） -/
  | off (expr : String)
  /-- 変換したポインタ越しに、先頭の要素を `*p` で読んだ行（Cmの式は、行を返す式） -/
  | head (expr : String)
  /-- 変換したポインタと、同じ配列を指すポインタ `q` が等しいかどうか（`flag` は、比較の結果を入れた `bool` の変数の名前） -/
  | same (flag : String) (q : Decay.Pointer)
  /-- 中身の決まった別の配列を指すポインタ越しに、添字で読んだ行 -/
  | subOf (vals : List Atom) (expr : String)
  /-- 中身の決まった別の配列 -/
  | arrOf (vals : List Atom) (expr : String)
  /-- 決まった表記（Cmの文字列の式と、出力されるはずの表記） -/
  | fixed (expr text : String)

/-- 検査の本体の1つの段（書き込みの段の文では、目印 `@V` が、書く値の式になる） -/
inductive Act where
  /-- 配列の中身を変えない文 -/
  | code (lines : List String)
  /-- 配列の要素への代入 -/
  | wrArr (i : Nat) (lines : List String)
  /-- 変換したポインタ越しの、`i` 番目の要素への書き込み -/
  | wrPtr (i : Nat) (lines : List String)
  /-- 固定長の配列の仮引数（値渡しされた複製）の要素への代入 -/
  | wrCopy (i : Nat) (lines : List String)
  /-- 変換したポインタ越しの、全ての要素への同じ値の書き込み -/
  | fillPtr (lines : List String)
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
  /-- 書き込みに使った値（表 `alt` の中身） -/
  alts : List Atom := []
  /-- 全ての段の後の配列の中身 -/
  state : List Atom := []
  /-- 配列の外の位置を読み書きしていないかどうか -/
  sound : Bool := true
  deriving Inhabited

/-- `k` 回目の書き込みに使う値（今の値 `cur` と違う値を選ぶ） -/
def pick (e : Elem) (k : Nat) (cur : Option Atom) : Atom :=
  let a := e.atom (3 + k)
  if some a == cur then e.atom (4 + k) else a

/-- 段の並びを、配列の中身を進めながら、Cmの文と期待する行にする -/
def play (e : Elem) (vals : List Atom) (acts : List Act) : Played :=
  let (st, played) := acts.foldl (init := (vals, ({} : Played))) fun (st, p) act =>
    let k := p.alts.length
    let put (ls : List String) : List String := ls.map (·.replace "@V" s!"alt[{k}]")
    let write (i : Nat) (ls : List String) (mk : Nat → Atom → Decay.Step Atom) : List Atom × Played :=
      let v := pick e k st[i]?
      (Decay.step st (mk i v),
       { p with body := p.body ++ put ls, alts := p.alts ++ [v], sound := p.sound && decide (i < st.length) })
    match act with
    | .code ls => (st, { p with body := p.body ++ ls })
    | .wrArr i ls => write i ls .writeArray
    | .wrPtr i ls => write i ls .writePointer
    | .wrCopy i ls => write i ls .writeCopy
    | .fillPtr ls =>
      let v := pick e k st[0]?
      (Decay.run st ((List.range st.length).map fun i => .writePointer i v),
       { p with body := p.body ++ put ls, alts := p.alts ++ [v], sound := p.sound && !st.isEmpty })
    | .say ls texts what =>
      (st, { p with body := p.body ++ ls, expect := p.expect ++ texts.map fun t => Line.exact t what })
    | .out parts what =>
      let seen := Decay.view st st.length
      let whole := seen.all (·.isSome)
      let pieces := parts.map fun part =>
        match part with
        | .arr expr => (s!"{e.arrFn st.length}({expr})", Elem.renderArr st, [st.length], true)
        | .sub expr => (expr, Elem.renderRead "sub" (seen.filterMap id), ([] : List Nat), whole)
        | .off expr => (expr, Elem.renderRead "off" (seen.filterMap id), [], whole)
        | .head expr =>
          match Decay.deref st Decay.decay with
          | some v => (expr, Elem.renderRead "head" [v], [], true)
          | none => (expr, "head", [], false)
        | .same flag q => ("\"{" ++ flag ++ "}\"", toString (Decay.same Decay.decay q), [], true)
        | .subOf xs expr => (expr, Elem.renderRead "sub" xs, [], true)
        | .arrOf xs expr => (s!"{e.arrFn xs.length}({expr})", Elem.renderArr xs, [xs.length], true)
        | .fixed expr text => (expr, text, [], true)
      let stmt := "println(" ++ " + \" | \" + ".intercalate (pieces.map (·.1)) ++ ");"
      let line := Line.exact (" | ".intercalate (pieces.map (·.2.1))) what
      (st, { p with body := p.body ++ [stmt], expect := p.expect ++ [line],
                    arrLens := dedup (p.arrLens ++ pieces.flatMap (·.2.2.1)),
                    sound := p.sound && pieces.all (·.2.2.2) })
  { played with state := st }

/-- 変換元の種類 -/
inductive Src where
  /-- 配列リテラルで初期化したローカル変数 -/
  | var
  /-- 固定長の配列の仮引数（値渡しされた複製。検査の本体を、配列を受け取る関数の中に置く） -/
  | param
  /-- グローバル変数の配列 -/
  | global
  /-- `static` 変数の配列 -/
  | static
  /-- 構造体のフィールドの配列 -/
  | field
  /-- ポインタを経由して読む、構造体のフィールドの配列 -/
  | ptrField
  /-- 配列の配列の1行 -/
  | elem
  /-- メソッドの中の、`self` のフィールドの配列（検査の本体を、メソッドの中に置く） -/
  | self
  /-- 配列へのポインタのデリファレンス -/
  | deref
  /-- グローバル変数の構造体の、フィールドの配列（関数の外からも読める、変数の名前でない式） -/
  | globalField
  /-- 検査の形が、自分で配列を用意する -/
  | own
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 組み合わせの名前に付ける語 -/
def Src.word : Src → String
  | .var => "var"
  | .param => "param"
  | .global => "global"
  | .static => "static"
  | .field => "field"
  | .ptrField => "ptrfield"
  | .elem => "elem"
  | .self => "self"
  | .deref => "deref"
  | .globalField => "gfield"
  | .own => "own"

/-- 変換元が、変数の名前だけの式かどうか（今のコンパイラは、変数の名前のときだけ変換を入れる） -/
def Src.plain : Src → Bool
  | .var | .param | .global | .static => true
  | _ => false

/-- 検査の形へ渡すもの -/
structure Ctx where
  e : Elem
  /-- 配列の長さ -/
  n : Nat
  /-- 組み合わせの名前（検査ごとの宣言の名前の一部にも使う） -/
  name : String
  /-- 配列の中身 -/
  vals : List Atom
  /-- 変換する位置に書く式 -/
  src : String
  /-- 配列の式（中身を読むときと、要素へ代入するときに使う） -/
  arr : String
  /-- 配列の先頭の要素のアドレスの式 -/
  want : String
  /-- 配列の前後に置いた値を確かめる欄 -/
  guards : List Out
  deriving Inhabited

namespace Ctx

/-- 最後の要素の位置 -/
def last (c : Ctx) : Nat := c.n - 1

/-- 2つ目の要素の位置（長さが1のときは先頭） -/
def second (c : Ctx) : Nat := if c.n ≥ 2 then 1 else 0

/-- 配列の中身と違う並び（もう1つの配列に使う） -/
def other (c : Ctx) : List Atom := (List.range c.n).map fun i => c.e.atom (i + 2)

/-- ひな形の中の目印を置き換える -/
def fill (c : Ctx) (t : String) : String :=
  [ ("@ARRAY", c.e.arrayTy c.n), ("@ARR", c.arr), ("@SRC", c.src), ("@WANT", c.want), ("@CASE", c.name),
    ("@LIT", c.e.arrLit c.vals), ("@OTHER", c.e.arrLit c.other), ("@PTR", c.e.ptrTy), ("@T", c.e.name),
    ("@G", c.e.tag), ("@N", toString c.n), ("@LAST", toString c.last) ].foldl
    (fun acc (k, v) => acc.replace k v) t

/-- ポインタの式 `p` 越しに、全ての要素を添字で読む欄 -/
def sub (c : Ctx) (p : String) : Out := .sub (c.fill s!"sub_@G({p}, @WANT, @N)")

/-- ポインタの式 `p` 越しに、全ての要素を `*(p + i)` で読む欄 -/
def off (c : Ctx) (p : String) : Out := .off (c.fill s!"off_@G({p}, @WANT, @N)")

/-- ポインタの式 `p` 越しに、先頭の要素を読む欄 -/
def head (c : Ctx) (p : String) : Out := .head (c.fill s!"head_@G({p}, @WANT)")

/-- 配列の中身を出力する欄 -/
def shown (c : Ctx) : Out := .arr c.arr

/-- もう1つの配列 `other` を指すポインタの式 `p` 越しに読む欄 -/
def subOther (c : Ctx) (p : String) (otherArr : String := "other") : Out :=
  .subOf c.other (c.fill s!"sub_@G({p}, &{otherArr}[0], @N)")

end Ctx

/-- 検査の形が作るもの -/
structure Built where
  /-- トップレベルの宣言 -/
  decls : List String := []
  /-- 検査の本体の段 -/
  acts : List Act

/-- 構造体のフィールドに配列を置く変換元で使う構造体の宣言 -/
def holdDecl (e : Elem) (n : Nat) : String :=
  s!"struct Hold{n}_{e.tag} \{ int before; {e.arrayTy n} cells; int after; }"

/-- 前後に置いた2つの値を出力する欄（`11 22` と出力されるはず） -/
def guard2 (before after : String) : Out := .fixed ("\"{" ++ before ++ "} {" ++ after ++ "}\"") "11 22"

/-- 変換元の種類ごとの、配列を用意する文と、変換する位置に書く式 -/
structure Prep where
  decls : List String := []
  pre : List String := []
  /-- 変換する位置に書く式 -/
  expr : String := ""
  /-- 配列の式 -/
  arr : String := ""
  /-- 配列の先頭の要素のアドレスの式 -/
  want : String := ""
  /-- 配列の前後に置いた値を確かめる欄 -/
  guards : List Out := []
  deriving Inhabited

/-- 変換元を用意する -/
def prepare (e : Elem) (n : Nat) (name : String) (src : Src) (vals : List Atom) : Prep :=
  let lit := e.arrLit vals
  let ty := e.arrayTy n
  match src with
  | .var =>
    { pre := ["int before = 11;", s!"{ty} a = {lit};", "int after = 22;"],
      expr := "a", arr := "a", want := "&a[0]", guards := [guard2 "before" "after"] }
  | .param => { expr := "a", arr := "a", want := "&a[0]", guards := [guard2 "before" "after"] }
  | .global =>
    { decls := [s!"int gb_{name} = 11;\n{ty} gv_{name} = {lit};\nint gc_{name} = 22;"],
      expr := s!"gv_{name}", arr := s!"gv_{name}", want := s!"&gv_{name}[0]",
      guards := [guard2 s!"gb_{name}" s!"gc_{name}"] }
  | .static =>
    { pre := ["static int sb = 11;", s!"static {ty} sa = {lit};", "static int sc = 22;"],
      expr := "sa", arr := "sa", want := "&sa[0]", guards := [guard2 "sb" "sc"] }
  | .field =>
    { decls := [holdDecl e n], pre := [s!"Hold{n}_{e.tag} h = \{before: 11, cells: {lit}, after: 22};"],
      expr := "h.cells", arr := "h.cells", want := "&h.cells[0]", guards := [guard2 "h.before" "h.after"] }
  | .ptrField =>
    { decls := [holdDecl e n],
      pre := [s!"Hold{n}_{e.tag} h = \{before: 11, cells: {lit}, after: 22};", s!"Hold{n}_{e.tag}* hp = &h;"],
      expr := "hp->cells", arr := "h.cells", want := "&h.cells[0]", guards := [guard2 "h.before" "h.after"] }
  | .elem =>
    let row := (List.range n).map fun i => e.atom (i + 2)
    { pre := ["int before = 11;", s!"{e.name}[{n}][2] grid = [{e.arrLit row}, {lit}];", "int after = 22;"],
      expr := "grid[1]", arr := "grid[1]", want := "&grid[1][0]",
      guards := [guard2 "before" "after", .arrOf row "grid[0]"] }
  | .self =>
    { expr := "self.cells", arr := "self.cells", want := "&self.cells[0]",
      guards := [guard2 "self.before" "self.after"] }
  | .deref =>
    { pre := ["int before = 11;", s!"{ty} a = {lit};", "int after = 22;", s!"{ty}* pa = &a;"],
      expr := "*pa", arr := "a", want := "&a[0]", guards := [guard2 "before" "after"] }
  | .globalField =>
    { decls := [holdDecl e n, s!"Hold{n}_{e.tag} gh_{name} = \{before: 11, cells: {lit}, after: 22};"],
      expr := s!"gh_{name}.cells", arr := s!"gh_{name}.cells", want := s!"&gh_{name}.cells[0]",
      guards := [guard2 s!"gh_{name}.before" s!"gh_{name}.after"] }
  | .own => {}

/-- 文の並びを、字下げして、改行でつなぐ -/
def indent (pad : String) (lines : List String) : String := "\n".intercalate (lines.map (pad ++ ·))

/--
検査を作る。

- `.param` の変換元では、本体を、配列を受け取る関数の中に置き、呼び出しの後で、呼び出し元の配列が変わっていないことも確かめる
- `.self` の変換元では、本体を、配列のフィールドを持つ構造体のメソッドの中に置き、呼び出しの後で、レシーバの配列に書き込みが届いていることも確かめる
- `fixed` を渡すと、配列の中身をその並びにする
-/
def mkCase (name : String) (e : Elem) (n : Nat) (src : Src) (shape : Ctx → Built)
    (fixed : Option (List Atom) := none) : ExecCase :=
  let vals := fixed.getD (e.base n)
  let prep := prepare e n name src vals
  let c : Ctx := { e, n, name, vals, src := prep.expr, arr := prep.arr, want := prep.want, guards := prep.guards }
  let b := shape c
  let played := play e vals ([Act.code prep.pre] ++ b.acts)
  let altLine :=
    if played.alts.isEmpty then [] else [s!"{e.arrayTy played.alts.length} alt = {e.arrLit played.alts};"]
  let inner := altLine ++ played.body
  let helpers := e.helperDecls ++ (dedup ([n] ++ played.arrLens)).flatMap e.lenDecls
  -- 配列の外の位置を読み書きする検査は、必ず失敗する行を足して、気づけるようにする
  let expect := if played.sound then played.expect else played.expect ++ [Line.exact "検査の作り方の誤り" "段の並び"]
  let lit := e.arrLit vals
  match src with
  | .param =>
    let fn := s!"void run_{name}(int before, {e.arrayTy n} a, int after) \{\n" ++ indent "    " inner ++ "\n}"
    { name, decls := helpers ++ prep.decls ++ b.decls ++ [fn],
      body := [s!"{e.arrayTy n} origin = {lit};", s!"run_{name}(11, origin, 22);", s!"println({e.arrFn n}(origin));"],
      expect := expect ++
        [Line.exact (Elem.renderArr vals) "仮引数の配列から変換したポインタ越しに書いた後の、呼び出し元の配列（変わらない）"] }
  | .self =>
    let owner := "\n".intercalate [
      s!"struct Own_{name} \{ int before; {e.arrayTy n} cells; int after; }",
      s!"impl Own_{name} \{",
      "    void run() {",
      indent "        " inner,
      "    }",
      "}" ]
    { name, decls := helpers ++ prep.decls ++ b.decls ++ [owner],
      body := [ s!"Own_{name} m = \{before: 11, cells: {lit}, after: 22};", "m.run();",
                s!"println({e.arrFn n}(m.cells) + \" | \{m.before} \{m.after}\");" ],
      expect := expect ++
        [Line.exact (Elem.renderArr played.state ++ " | 11 22") "メソッドを呼び出した後の、レシーバのフィールドの配列"] }
  | _ => { name, decls := helpers ++ prep.decls ++ b.decls, body := inner, expect }

-- 段の並びから、Cmの文と期待する行が作られる
#guard
  let p := play (.int .int) [.n 1, .n 2, .n 3]
    [ .code ["int* p = a;"], .out [.sub "sub_int(p, &a[0], 3)", .head "head_int(p, &a[0])", .arr "a"] "",
      .wrArr 0 ["a[0] = @V;"], .wrPtr 2 ["*(p + 2) = @V;"], .wrCopy 1 ["fill_copy3_int(a, 1, @V);"],
      .out [.off "off_int(p, &a[0], 3)", .arr "a", .fixed "\"x\"" "x", .same "eq" Decay.decay] "" ]
  p.body == ["int* p = a;", "println(sub_int(p, &a[0], 3) + \" | \" + head_int(p, &a[0]) + \" | \" + arr3_int(a));",
             "a[0] = alt[0];", "*(p + 2) = alt[1];", "fill_copy3_int(a, 1, alt[2]);",
             "println(off_int(p, &a[0], 3) + \" | \" + arr3_int(a) + \" | \" + \"x\" + \" | \" + \"{eq}\");"] &&
  p.expect.map (·.text) == ["sub 1 2 3 | head 1 | arr 1 2 3",
                            "off -2147483648 2 16777217 | arr -2147483648 2 16777217 | x | true"] &&
  p.alts == [.n (-2147483648), .n 16777217, .n (-1)] && p.state == [.n (-2147483648), .n 2, .n 16777217] &&
  p.arrLens == [3] && p.sound
-- 全ての要素への書き込み
#guard
  let p := play (.int .int) [.n 1, .n 2, .n 3] [.fillPtr ["fill_all_int(a, &a[0], 3, @V);"], .out [.arr "a"] ""]
  p.body == ["fill_all_int(a, &a[0], 3, alt[0]);", "println(arr3_int(a));"] &&
  p.expect.map (·.text) == ["arr -2147483648 -2147483648 -2147483648"] && p.sound
-- 書く値は、その位置の今の値と違う（`bool` でも同じ）
#guard
  let p := play .bool [.b false, .b true] [.wrPtr 1 ["x"], .wrPtr 1 ["y"], .wrArr 0 ["z"]]
  p.alts == [.b false, .b true, .b true] && p.state == [.b true, .b true]
#guard pick (.int .int) 0 (some (.n (-2147483648))) == .n 16777217 && pick (.int .int) 0 none == .n (-2147483648)
-- 配列の外の位置への書き込みと、空の配列の先頭の読みは、誤りとして分かる
#guard !(play (.int .int) [.n 1] [.wrPtr 1 ["x"]]).sound
#guard !(play (.int .int) [] [.out [.head "x"] ""]).sound
-- 目印の置き換え
#guard
  let c : Ctx := { e := .int .long, n := 3, name := "x_long", vals := (Elem.int .long).base 3, src := "h.cells",
                   arr := "h.cells", want := "&h.cells[0]", guards := [] }
  c.fill "@PTR got = keep_@G(@SRC); // @ARRAY @ARR @T @CASE @WANT @N @LAST @LIT" ==
    "long* got = keep_long(h.cells); // long[3] h.cells long x_long &h.cells[0] 3 2 [0, 1, 9223372036854775807]" &&
  c.fill "@OTHER" == "[9223372036854775807, -9223372036854775808, 72057594037927937]"
-- 変換元の種類ごとの式
#guard (prepare (.int .int) 3 "c" .var ((Elem.int .int).base 3)).pre ==
  ["int before = 11;", "int[3] a = [0, 1, 2147483647];", "int after = 22;"]
#guard (prepare (.int .int) 2 "c" .elem [.n 1, .n 2]).pre ==
  ["int before = 11;", "int[2][2] grid = [[2147483647, -2147483648], [1, 2]];", "int after = 22;"]
#guard (prepare (.int .int) 2 "c" .global [.n 1, .n 2]).decls == ["int gb_c = 11;\nint[2] gv_c = [1, 2];\nint gc_c = 22;"]
#guard (prepare (.int .int) 2 "c" .deref [.n 1, .n 2]).expr == "*pa"
#guard (prepare (.int .int) 2 "c" .globalField [.n 1, .n 2]).decls ==
  ["struct Hold2_int { int before; int[2] cells; int after; }", "Hold2_int gh_c = {before: 11, cells: [1, 2], after: 22};"]
#guard (prepare (.int .int) 2 "c" .globalField [.n 1, .n 2]).expr == "gh_c.cells"

end CmVerify.Items.Cm.Conv08
