import CmVerify.Items.Cm.Mem03.Spots
import CmVerify.Items.Cm.Mem03.Loops
import CmVerify.Items.Cm.Mem03.Consts
import CmVerify.Items.Cm.Mem03.Compound

/-!
# CM-MEM-03 の、場所ごとの、配列に収まらない大きい値

添字の値を置く場所と、ポインタを置く場所のそれぞれで、32ビットの符号付きの型に収まらない値を使って、読み書きする。
配列の長さより小さい値だけでは、上位のビットを捨てる誤りや、符号の取り違えがあっても、出力が変わらない。

1バイトの要素の、短い配列 `b` を使う。
配列の先頭から、大きい値の分だけ手前（または先）のポインタを、前もって書いた `long` の値で作り、大きい値を足して（または引いて）、配列の中へ戻る。
手前のポインタのアドレスが0より小さくならないことは、`CmVerify/Items/Cm/Mem03/Loops.lean` の `near` と同じである。

| 整数の型 | 使う値 | 誤りがあるときに指す先 |
|---|---|---|
| `uint` | `3000000000`、`4294967295` | 負の数と取り違えると、`2^32` バイト手前 |
| `long`、`isize` | `4294967301`、`-4294967291` | 上位の32ビットを捨てると `5` になり、`2^32` バイト離れる |
| `ulong`、`usize` | `4294967301`、`4294967298` | 上位の32ビットを捨てると `5` と `2` になり、`2^32` バイト離れる |

- `far_place_<場所>_<整数>`: `Place` の13個の場所に置いた値で、`p[x]`、`*(p + x)`、`*(x + p)`、`*(q - x)`、スライスの `xs[x]` を読み書きする
- `far_self_<整数>`: メソッドの中の `self` のフィールドの値
- `far_param_<整数>`: 仮引数のポインタと整数
- `far_seat_<場所>_<整数>`: `Seat` の7個の場所に置いたポインタ
- `far_step_<整数>`: `p[n++]` などの値の変わる式が、32ビットの型の境目をまたぐときと、境目の先で動くとき
- `far_compound_<整数>`: 複合代入と増減の左辺
- `far_member_<整数>`: 構造体の要素のフィールド（`p[n].v`、`(p + n)->v`、`(n + p)->v`、`(q - n)->v`）の読み書きと複合代入
- `far_const_local_<整数>`、`far_const_global_<整数>`: 関数の中とグローバルの `const` の名前
- `far_literal`: リテラル（`2147483648`、`4294967301`、`-2147483649`、`-4294967291`）
- `far_generic_<整数>`: 要素の型を型パラメータにした関数
- `far_loop_<整数>`: 32ビットの型の境目をまたいで数えるループ

構造体は、大きさが1バイトの `Dot`（`tiny` のフィールドが1つ）を使う（大きい要素では、起点のアドレスが0より小さくなる）。

スライスの `xs[x]` は、どの値でも範囲の外なので、読み出しはゼロ値で、書き込みは何もしない。
上位の32ビットを捨てると、`xs[5]` か `xs[2]` を読み書きする（`uint` の値は、負の数と取り違えても範囲の外なので、スライスでは見分けられない）。
固定長配列の `a[x]` は、範囲の外の値を定めていないので、使わない。
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Index (IndexTy)
open CmVerify.Spec.Decay (Pointer elemAddr)

/-! ## 使う値と、起点のポインタ -/

/-- 配列とスライスの長さ -/
def farLen : Nat := 16

/-- 場所ごとに使う大きい値 -/
def farPicks : IndexTy → List Int
  | .uint => [3000000000, 4294967295]
  | .long | .isize => [4294967301, -4294967291]
  | .ulong | .usize => [4294967301, 4294967298]
  | _ => []

/-- 大きい値を使う型 -/
def farTypes : List IndexTy := IndexTy.all.filter fun t => !(farPicks t).isEmpty

-- 使う値は、`int` に収まらない。64ビットの値は、上位の32ビットを捨てると、スライスの範囲の中の位置になる
#guard farTypes.length == 5 && farTypes.all fun t => (farPicks t).all fun v =>
  t.holds v && !IndexTy.int.holds v && (t.width == 32 || (Index.position farLen (BitVec.ofInt 32 v).toInt).isSome)

/-- 起点のポインタ -/
structure FarBase where
  /-- 変数の名前（ループの値の変数の名前を、前に付ける） -/
  name : String
  /-- 値を引いて戻るかどうか（`*(q - x)`） -/
  backward : Bool := false
  /-- 最初の値で戻る位置（次の値では、次の位置へ戻る） -/
  spot : Nat

namespace FarBase

/-- `i` 番目の値が `x` のときの、起点の位置（配列の先頭からの要素の数。負の値は手前） -/
def shift (b : FarBase) (i : Nat) (x : Int) : Int :=
  let spot : Int := b.spot + i
  if b.backward then spot + x else spot - x

/-- 起点から、値 `x` だけ動かした先の位置 -/
def target (b : FarBase) (i : Nat) (x : Int) : Option Nat := reachSpot (b.shift i x) b.backward x farLen

/-- 動かした先の要素を読んだ値 -/
def read (b : FarBase) (i : Nat) (x : Int) : Option Cell := (b.target i x).bind ((cellsOf farLen)[·]?)

/-- 動かした先の要素へ、番号 `k` の値を書いた後の中身 -/
def write (b : FarBase) (i : Nat) (x : Int) (k : Nat) (cells : List Cell) : Option (List Cell) :=
  (b.target i x).bind fun spot => Index.writeArray cells (spot : Int) (.num (fresh k))

/-- 動かした先の要素を、関数 `f` で書き換えた後の中身（要素は `tiny` の数で表す） -/
def update (b : FarBase) (i : Nat) (x : Int) (f : Int → Int) (cells : List Int) : Option (List Int) :=
  (b.target i x).bind fun (spot : Nat) => updateArray cells (spot : Int) f

end FarBase

/-- 配列 `b` の最初の中身（`tiny` の数で表す） -/
def farNumbers : List Int := (List.range farLen).map fun k => (Elem.tinyValue k : Int)

/-- 読み出しに使う起点 -/
def farReads : List FarBase := [{ name := "p", spot := 3 }, { name := "q", backward := true, spot := 9 }]

/-- 書き込みに使う起点（6つの書き込みの位置が、どれも違う） -/
def farWrites : List FarBase :=
  [{ name := "p", spot := 1 }, { name := "r", spot := 5 }, { name := "q", backward := true, spot := 10 }]

/-- 値と、添字の式の値の組（場所によっては、式の値が、変数の値と違う） -/
abbrev FarValue := Int × Int

/-- 配列 `b` を用意する文 -/
def farSetup : List String := [s!"tiny[{farLen}] b;"] ++ fill .tiny "b" farLen

/--
型 `t` の値を1つずつ変数 `v` に入れて、値ごとに起点のポインタを作るループ（ポインタの名前は、`v` に起点の名前を続ける）。
`ty` は要素の型、`array` は配列の名前である。
-/
def farLoop (t : IndexTy) (v : String) (bases : List FarBase) (xs : List FarValue) (body : List String)
    (ty : String := "tiny") (array : String := "b") : List String :=
  (bases.map fun b => valuesDecl .long s!"{v}{b.name}at" (xs.zipIdx.map fun ((_, x), i) => b.shift i x)) ++
  eachValue t v (xs.map (·.1)) ((bases.map fun b => s!"{ty}* {v}{b.name} = &{array}[0] + {v}{b.name}at[{v}i];") ++ body)

#guard farLoop .uint "n" [{ name := "p", spot := 3 }] [(3000000000, 3000000000)] ["show_tiny(np[n]);"] == [
  "long[1] npat = [-2999999997];",
  "uint[1] ns = [3000000000];",
  "for (int ni = 0; ni < 1; ni++) {",
  "    uint n = ns[ni];",
  "    tiny* np = &b[0] + npat[ni];",
  "    show_tiny(np[n]);",
  "}" ]

/-- 配列 `b` の全ての要素を調べる文 -/
def farScan : List String := scan .tiny "b" farLen ++ [printLine "end"]

/-- `farScan` の期待する行 -/
def farScanLines (after : Option (List Cell)) (what : String) : List Line :=
  putLines .tiny (cellsOf farLen) after what ++ [Line.exact "end" "最後の行"]

/-- 検査に使う宣言 -/
def farDecls : List String := Elem.tiny.writeDecls ++ [Elem.tiny.showDecl]

/-- 1バイトの値を出力する文 -/
def farShow (x : String) : String := Elem.tiny.showStmt x

/-- 番号 `k + {v}i` から作った値 -/
def farGen (v : String) (k : Nat) : String := Elem.tiny.gen s!"{fresh k} + {v}i"

/-- 読んだ要素の行 -/
def farLine (c : Option Cell) (what : String) : Line := cellLine .tiny c what

/-- 起点の並びから、名前の起点を取り出す -/
def farPick (bases : List FarBase) (name : String) : FarBase := (bases.find? (·.name == name)).getD { name, spot := 0 }

/-- 起点ごとの書き込みを、値の順に行った後の中身（組は、起点の名前と、番号の始まりの値） -/
def farAfter (bases : List FarBase) (xs : List FarValue) (writes : List (String × Nat)) (cells : List Cell) : Option (List Cell) :=
  xs.zipIdx.foldlM (fun cells ((_, x), i) =>
    writes.foldlM (fun cells (name, k) => (farPick bases name).write i x (k + i) cells) cells) cells

/-! ## 添字の値を置く場所 -/

/-- 添字の値を置く場所を変えて、大きい値で読み書きする検査 -/
def farPlaceCase (l : Place) (t : IndexTy) : ExecCase :=
  let vs := (farPicks t).map fun v => (v, l.value v)
  let x := fun v => l.expr t v
  let zero := cellsOf farLen
  let list := vs.zipIdx.foldl (fun cells ((_, x), i) => Index.writeSlice cells x (.num (fresh (30 + i)))) zero
  let after := farAfter farWrites vs [("p", 0), ("r", 10), ("q", 20)] zero
  { name := s!"far_place_{l.tag}_{t.name}"
    decls := farDecls ++ l.decls t
    body := farSetup ++ ["tiny[] xs = [];"] ++ pushAll .tiny "xs" farLen "u" ++
      l.before t "n" ++ farLoop t "n" farReads vs (l.setup t "n" ++ [
        farShow s!"np[{x "n"}]", farShow s!"*(np + ({x "n"}))", farShow s!"*(({x "n"}) + np)", farShow s!"*(nq - ({x "n"}))",
        farShow s!"xs[{x "n"}]" ]) ++
      l.before t "m" ++ farLoop t "m" farWrites vs (l.setup t "m" ++ [
        s!"mp[{x "m"}] = {farGen "m" 0};", s!"*(mr + ({x "m"})) = {farGen "m" 10};", s!"*(mq - ({x "m"})) = {farGen "m" 20};",
        s!"xs[{x "m"}] = {farGen "m" 30};" ]) ++
      farScan ++ scan .tiny "xs" farLen "z" ++ [printLine ("len " ++ hole "xs.len()")]
    expect :=
      (vs.zipIdx.flatMap fun ((_, x), i) =>
        let what := fun s => s!"{t.name} の値が {x} のときの {s}"
        let ahead := (farPick farReads "p").read i x
        [ farLine ahead (what "p[x]"), farLine ahead (what "*(p + x)"), farLine ahead (what "*(x + p)"),
          farLine ((farPick farReads "q").read i x) (what "*(q - x)"),
          Line.exact (Elem.tiny.shown (Index.readSlice .zero zero x)) (what s!"xs[x]（長さは {farLen}）") ]) ++
      farScanLines after s!"{t.name} の大きい値による p、r、q の書き込み" ++
      scanLines .tiny zero list s!"{t.name} の大きい値による xs の書き込み" ++
      [Line.exact s!"len {list.length}" "スライスの長さ"] }

/-- 大きい値を使う、添字の値を置く場所と型の組（`uint` の `n + 1` は、型を定めた文書が無いので除く） -/
def farPlacePairs : List (Place × IndexTy) :=
  Place.all.flatMap fun l => (farTypes.filter fun t => !(l == .sum && t == .uint)).map fun t => (l, t)

/-- メソッドの中の `self` のフィールドを、大きい値の添字に使う検査 -/
def farSelfCase (t : IndexTy) : ExecCase :=
  let name := s!"FarKey{t.name.capitalize}"
  let vs := (farPicks t).map fun v => (v, v)
  { name := s!"far_self_{t.name}"
    decls := farDecls ++ [
      s!"struct {name} \{ {t.name} lead; {t.name} at; {t.name} trail; }",
      s!"impl {name} \{ tiny look(tiny* p) \{ return p[self.at]; } tiny ahead(tiny* p) \{ return *(p + self.at); } tiny behind(tiny* q) \{ return *(q - self.at); } void mark(tiny* p, tiny v) \{ p[self.at] = v; } }"]
    body := farSetup ++
      farLoop t "n" farReads vs [
        s!"{name} nk = {name} \{ lead: 1, at: n, trail: 2 };",
        farShow "nk.look(np)", farShow "nk.ahead(np)", farShow "nk.behind(nq)" ] ++
      farLoop t "m" [farPick farWrites "p"] vs [
        s!"{name} mk = {name} \{ lead: 1, at: m, trail: 2 };", s!"mk.mark(mp, {farGen "m" 0});" ] ++ farScan
    expect :=
      (vs.zipIdx.flatMap fun ((_, x), i) =>
        let ahead := (farPick farReads "p").read i x
        [ farLine ahead s!"self.at = {x} のときの p[self.at]", farLine ahead s!"self.at = {x} のときの *(p + self.at)",
          farLine ((farPick farReads "q").read i x) s!"self.at = {x} のときの *(q - self.at)" ]) ++
      farScanLines (farAfter farWrites vs [("p", 0)] (cellsOf farLen)) s!"{t.name} の self.at による p[self.at] への書き込み" }

/-! ## ポインタを置く場所 -/

/-- 仮引数のポインタを、仮引数の大きい値で動かす検査 -/
def farParamCase (t : IndexTy) : ExecCase :=
  let e := Elem.tiny
  let vs := (farPicks t).map fun v => (v, v)
  let forms : List (Reach × String) := [(.index, "p"), (.plus, "p"), (.left, "p"), (.minus, "q")]
  let writes : List (Reach × String × Nat) := [(.index, "p", 0), (.plus, "r", 10), (.minus, "q", 20)]
  { name := s!"far_param_{t.name}"
    decls := farDecls ++ (forms.map fun (r, _) => lookSource r e t) ++ (writes.map fun (r, _, _) => markSource r e t)
    body := farSetup ++
      farLoop t "n" farReads vs (forms.map fun (r, b) => farShow s!"{lookName r e t}(n{b}, n)") ++
      farLoop t "m" farWrites vs (writes.map fun (r, b, k) => s!"{markName r e t}(m{b}, m, {farGen "m" k});") ++ farScan
    expect :=
      (vs.zipIdx.flatMap fun ((_, x), i) => forms.map fun (r, b) =>
        farLine ((farPick farReads b).read i x) s!"仮引数の {t.name} の n = {x} のときの {r.expr b "n"}") ++
      farScanLines (farAfter farWrites vs (writes.map fun (_, b, k) => (b, k)) (cellsOf farLen))
        s!"仮引数の {t.name} の大きい値による書き込み" }

/-- `*(P + n)` への書き込みに使う起点（`q` は、場所へ入れるだけで、使わない） -/
def farStars : List FarBase := [{ name := "p", spot := 5 }, { name := "q", backward := true, spot := 13 }]

/-- ポインタを置く場所を変えて、大きい値で読み書きする検査 -/
def farSeatCase (s : Seat) (t : IndexTy) : ExecCase :=
  let e := Elem.tiny
  let vs := (farPicks t).map fun v => (v, v)
  let (np, nq) := s.exprs e "n"
  let (mp, mq) := s.exprs e "m"
  let (kp, _) := s.exprs e "k"
  -- 関数の戻り値の添字への代入は、`spot_put_call_` の検査で確かめる
  let index := s != .call
  let after := (farAfter farWrites vs ((if index then [("p", 0)] else []) ++ [("q", 20)]) (cellsOf farLen)).bind
    (farAfter farStars vs [("p", 10)])
  { name := s!"far_seat_{s.tag}_{t.name}"
    decls := farDecls ++ s.decls e
    body := farSetup ++ s.before e ++
      farLoop t "n" farReads vs (s.setup e t "n" ++ [
        farShow s!"{np}[n]", farShow s!"*({np} + n)", farShow s!"*(n + {np})", farShow s!"*({nq} - n)", printAll [s!"&{np}[n] - &b[0]"] ]) ++
      farLoop t "m" (farWrites.filter (·.name != "r")) vs (s.setup e t "m" ++
        (if index then [s!"{mp}[m] = {farGen "m" 0};"] else []) ++ [s!"*({mq} - m) = {farGen "m" 20};"]) ++
      farLoop t "k" farStars vs (s.setup e t "k" ++ [s!"*({kp} + k) = {farGen "k" 10};"]) ++ farScan
    expect :=
      (vs.zipIdx.flatMap fun ((_, x), i) =>
        let what := fun f => s!"{t.name} の n = {x} のときの {f}"
        let p := farPick farReads "p"
        [ farLine (p.read i x) (what s!"{np}[n]"), farLine (p.read i x) (what s!"*({np} + n)"),
          farLine (p.read i x) (what s!"*(n + {np})"), farLine ((farPick farReads "q").read i x) (what s!"*({nq} - n)"),
          Line.exact (((p.target i x).map toString).getD undefinedText) (what s!"&{np}[n] の位置") ]) ++
      farScanLines after s!"{t.name} の大きい値による {np} と {nq} への書き込み" }

/-! ## 値の変わる式と、複合代入 -/

/-- 値の変わる式の、始まりの値（32ビットの型の境目をまたぐ値と、どの式の値も32ビットの型に収まらない値） -/
def farStarts : IndexTy → List Int
  | .uint => [2147483647, 3000000000]
  | .long | .isize => [4294967295, -4294967297]
  | .ulong | .usize => [4294967295, 4294967301]
  | _ => []

/-- 値の変わる式と、式の値（始まりの値との差）の組 -/
def farUses : List (String × Int) := [
  ("p[n++]", 0), ("p[n]", 1), ("p[++n]", 2), ("p[n--]", 2), ("p[n]", 1), ("p[--n]", 0), ("*(p + n++)", 0), ("*(p + n)", 1),
  ("*(p + --n)", 0), ("*(n-- + p)", 0), ("*(p + n)", -1) ]

/-- 値の変わる式が、32ビットの型の境目をまたぐときと、境目の先で動くときの検査 -/
def farStepCase (t : IndexTy) : ExecCase :=
  let spot : Int := 6
  let uses := farUses
  let runs := (farStarts t).zipIdx
  { name := s!"far_step_{t.name}"
    decls := farDecls
    body := farSetup ++ runs.flatMap fun (v, i) =>
      let rename := fun (x : String) => (x.replace "p" s!"p{i}").replace "n" s!"n{i}"
      [s!"long at{i} = {spot - v};", s!"tiny* p{i} = &b[0] + at{i};", s!"{t.name} n{i} = {v};"] ++
        uses.map fun (x, _) => farShow (rename x)
    expect := runs.flatMap fun (v, _) => uses.map fun (x, d) =>
      farLine ((reachSpot (spot - v) false (v + d) farLen).bind ((cellsOf farLen)[·]?))
        s!"{v} から始めた {t.name} の n で書いた {x}（添字の値は {v + d}）" }

/-- 複合代入と増減の左辺に、大きい値を使う検査 -/
def farCompoundCase (t : IndexTy) : ExecCase :=
  let vs := (farPicks t).map fun v => (v, v)
  let before := farNumbers
  let after := vs.zipIdx.foldlM (fun cells ((_, x), i) =>
    ((farPick farReads "p").update i x (fun v => (v + 5 + 1) * 2 - 3) cells).bind
      ((farPick farReads "q").update i x (fun v => v + 50))) before
  { name := s!"far_compound_{t.name}"
    decls := farDecls
    body := farSetup ++ farLoop t "n" farReads vs
      ["np[n] += 5;", "np[n]++;", "*(np + n) *= 2;", "*(n + np) -= 3;", "*(nq - n) += 50;"] ++ farScan
    expect := changedLines before after s!"{t.name} の大きい値による複合代入" ++ [Line.exact "end" "最後の行"] }

-- 複合代入の途中の値も、`tiny` の範囲に入る
#guard (List.range farLen).all fun k => (Elem.tinyValue k + 6) * 2 ≤ 127 && Elem.tinyValue k + 50 ≤ 127

/-! ## 構造体の要素のフィールドと、定数 -/

/-- フィールドの複合代入に使う起点（`farWrites` の書き込みの位置と重ならない） -/
def farFields : List FarBase := [{ name := "p", spot := 3 }, { name := "q", backward := true, spot := 13 }]

/-- 構造体の要素のフィールドを、大きい値で読み書きする検査 -/
def farMemberCase (t : IndexTy) : ExecCase :=
  let vs := (farPicks t).map fun v => (v, v)
  let writes : List (String × Nat) := [("p", 0), ("r", 10), ("q", 20)]
  let after := do
    let written ← vs.zipIdx.foldlM (fun cells ((_, x), i) =>
      writes.foldlM (fun cells (name, k) =>
        (farPick farWrites name).update i x (fun _ => Elem.tinyValue (fresh (k + i))) cells) cells) farNumbers
    vs.zipIdx.foldlM (fun cells ((_, x), i) =>
      ((farPick farFields "p").update i x (fun v => (v + 5 + 1) * 2) cells).bind
        ((farPick farFields "q").update i x (fun v => v - 3))) written
  let run := fun (v : String) (bases : List FarBase) (body : List String) => farLoop t v bases vs body "Dot" "d"
  { name := s!"far_member_{t.name}"
    decls := "struct Dot { tiny v; }" :: farDecls
    body := [s!"Dot[{farLen}] d;", s!"for (int w = 0; w < {farLen}; w++) \{ d[w].v = {Elem.tiny.gen "w"}; }"] ++
      run "n" farReads [farShow "np[n].v", farShow "(np + n)->v", farShow "(n + np)->v", farShow "(nq - n)->v"] ++
      run "m" farWrites [s!"mp[m].v = {farGen "m" 0};", s!"(mr + m)->v = {farGen "m" 10};", s!"(mq - m)->v = {farGen "m" 20};"] ++
      run "k" farFields ["kp[k].v += 5;", "kp[k].v++;", "(kp + k)->v *= 2;", "(kq - k)->v -= 3;"] ++
      loop "s" farLen ["if (!same_tiny(d[s].v, s)) { show_at_tiny(s, d[s].v); }"] ++ [printLine "end"]
    expect :=
      (vs.zipIdx.flatMap fun ((_, x), i) =>
        let what := fun f => s!"{t.name} の n = {x} のときの {f}"
        let ahead := (farPick farReads "p").read i x
        [ farLine ahead (what "p[n].v"), farLine ahead (what "(p + n)->v"), farLine ahead (what "(n + p)->v"),
          farLine ((farPick farReads "q").read i x) (what "(q - n)->v") ]) ++
      changedLines farNumbers after s!"{t.name} の大きい値によるフィールドへの書き込み" ++ [Line.exact "end" "最後の行"] }

-- フィールドの複合代入の位置は、書き込みの位置と重ならない
#guard [0, 1].all fun i => farFields.all fun b => [0, 1].all fun j => farWrites.all fun w => b.spot + i != w.spot + j
-- フィールドの複合代入の途中の値も、`tiny` の範囲に入る
#guard (List.range farLen).all fun k => (Elem.tinyValue k + 6) * 2 ≤ 127

/--
定数で書いた大きい値で読み書きする検査。
`consts` は定数の宣言、`xs` は、値と、添字に書く文字列の組である。
値ごとに、起点のポインタを、名前の違う変数に入れる。
-/
def farFixedCase (name : String) (decls consts : List String) (xs : List (Int × String)) : ExecCase :=
  let vs := xs.map fun (x, _) => (x, x)
  let wrap := fun (s : String) => if s.startsWith "-" then s!"({s})" else s
  let bases := fun (v : String) (bs : List FarBase) (i : Nat) (x : Int) => bs.flatMap fun b =>
    [s!"long {v}{b.name}at{i} = {b.shift i x};", s!"tiny* {v}{b.name}{i} = &b[0] + {v}{b.name}at{i};"]
  let value := fun (k : Nat) => Elem.tiny.gen (toString (fresh k))
  { name
    decls := farDecls ++ decls
    body := consts ++ farSetup ++
      (xs.zipIdx.flatMap fun ((x, s), i) => bases "n" farReads i x ++ [
        farShow s!"np{i}[{s}]", farShow s!"*(np{i} + {wrap s})", farShow s!"*({wrap s} + np{i})", farShow s!"*(nq{i} - {wrap s})",
        farShow s!"*(&np{i}[{s}])" ]) ++
      (xs.zipIdx.flatMap fun ((x, s), i) => bases "m" farWrites i x ++ [
        s!"mp{i}[{s}] = {value i};", s!"*(mr{i} + {wrap s}) = {value (10 + i)};", s!"*(mq{i} - {wrap s}) = {value (20 + i)};" ]) ++
      farScan
    expect :=
      (xs.zipIdx.flatMap fun ((x, s), i) =>
        let what := fun f => s!"定数 {s}（{x}）の {f}"
        let ahead := (farPick farReads "p").read i x
        [ farLine ahead (what "p[x]"), farLine ahead (what "*(p + x)"), farLine ahead (what "*(x + p)"),
          farLine ((farPick farReads "q").read i x) (what "*(q - x)"), farLine ahead (what "*(&p[x])") ]) ++
      farScanLines (farAfter farWrites vs [("p", 0), ("r", 10), ("q", 20)] (cellsOf farLen)) "定数の大きい値による p、r、q の書き込み" }

/-- 大きい値を、`const` の名前で書いて読み書きする検査 -/
def farConstCase (global : Bool) (t : IndexTy) : ExecCase :=
  let name := fun (i : Nat) => if global then "G" ++ constName t i else constName t i
  let consts := (farPicks t).zipIdx.map fun (v, i) => constDecl t (name i) v
  farFixedCase s!"far_const_{if global then "global" else "local"}_{t.name}" (if global then consts else []) (if global then [] else consts)
    ((farPicks t).zipIdx.map fun (v, i) => (v, name i))

/-- リテラルで書く大きい値（どれも、`int` に入らない `long` のリテラルになる） -/
def farLiterals : List Int := [2147483648, 4294967301, -2147483649, -4294967291]

/-- 大きい値を、リテラルで書いて読み書きする検査 -/
def farLiteralCase : ExecCase := farFixedCase "far_literal" [] [] (farLiterals.map fun v => (v, toString v))

/-! ## ジェネリック関数とループ -/

/-- 要素の型を型パラメータにした関数に、大きい値を渡す検査 -/
def farGenericCase (t : IndexTy) : ExecCase :=
  let vs := (farPicks t).map fun v => (v, v)
  { name := s!"far_generic_{t.name}"
    decls := farDecls ++ genericDecls t
    body := farSetup ++
      farLoop t "n" farReads vs [
        farShow s!"item_at_{t.name}(np, n)", farShow s!"item_ahead_{t.name}(np, n)", farShow s!"item_behind_{t.name}(nq, n)",
        printAll [s!"gap_after_{t.name}(np, n)"] ] ++
      farLoop t "m" [farPick farWrites "p"] vs [s!"put_at_{t.name}(mp, m, {farGen "m" 0});"] ++ farScan
    expect :=
      (vs.zipIdx.flatMap fun ((_, x), i) =>
        let p := farPick farReads "p"
        let start := elemAddr reachHead
        let gap := (Index.plus start (p.shift i x)).bind fun p => (Index.plus p x).map fun r => Index.gap r p
        [ farLine (p.read i x) s!"T が tiny、{t.name} の n = {x} のときの p[n]",
          farLine (p.read i x) s!"T が tiny、{t.name} の n = {x} のときの *(p + n)",
          farLine ((farPick farReads "q").read i x) s!"T が tiny、{t.name} の n = {x} のときの *(p - n)",
          Line.exact ((gap.map toString).getD undefinedText) s!"T が tiny、{t.name} の n = {x} のときの (p + n) - p" ]) ++
      farScanLines (farAfter farWrites vs [("p", 0)] (cellsOf farLen)) s!"T が tiny、{t.name} の n による p[n] への書き込み" }

/-- ループで数える範囲の、真ん中の値（32ビットの型の境目） -/
def farMiddles : IndexTy → List Int
  | .uint => [2147483648]
  | .long | .isize => [4294967296, -4294967296]
  | .ulong | .usize => [4294967296]
  | _ => []

/-- 32ビットの型の境目をまたいで数えるループの検査（境目の6つ手前から、6つ先の手前まで数える） -/
def farLoopCase (t : IndexTy) : ExecCase :=
  let half : Int := 6
  let runs := (farMiddles t).zipIdx
  -- 起点から、境目までの値を足すと、位置 `7` になる
  let spots := (List.range 12).map (· + 1)
  let total := (spots.map Elem.tinyValue).foldl (· + ·) 0
  { name := s!"far_loop_{t.name}"
    decls := farDecls
    body := farSetup ++ (runs.flatMap fun (middle, i) => [
      s!"long at{i} = {7 - middle};",
      s!"tiny* p{i} = &b[0] + at{i};",
      s!"long back{i} = {7 + middle};",
      s!"tiny* q{i} = &b[0] + back{i};",
      s!"{t.name} low{i} = {middle - half};",
      s!"{t.name} high{i} = {middle + half};",
      s!"long up{i} = 0;",
      s!"for ({t.name} f{i} = low{i}; f{i} < high{i}; f{i}++) \{ up{i} += p{i}[f{i}]; }",
      s!"long down{i} = 0;",
      s!"{t.name} g{i} = high{i};",
      s!"while (g{i} > low{i}) \{ g{i}--; down{i} += *(p{i} + g{i}); }",
      s!"long behind{i} = 0;",
      s!"for ({t.name} h{i} = high{i}; h{i} > low{i}; h{i}--) \{ behind{i} += *(q{i} - h{i}); }",
      printAll [s!"up{i}", s!"down{i}", s!"behind{i}"],
      s!"for ({t.name} k{i} = low{i}; k{i} < high{i}; k{i}++) \{ p{i}[k{i}] += 1; }" ]) ++ farScan
    expect :=
      let behind := fun (middle : Int) => (List.range 12).foldl (fun (total : Option Nat) (k : Nat) => do
        let spot ← reachSpot (7 + middle) true (middle + half - k) farLen
        return (← total) + Elem.tinyValue spot) (some 0)
      (runs.map fun (middle, i) =>
        Line.exact s!"{total + 12 * i} {total + 12 * i} {((behind middle).map fun s => toString (s + 12 * i)).getD undefinedText}"
          s!"{middle - half} から {middle + half} の手前まで数えたときの、p[f]、*(p + g)、*(q - h) の合計") ++
      (spots.map fun k => Line.exact s!"{k} {Elem.tinyValue k + runs.length}" s!"p[k] += 1 の後の、位置 {k} の要素") ++
      [Line.exact "end" "最後の行"] }

/-! ## 確認と、組み合わせの一覧 -/

/-- 起点のアドレスが、配列のアドレスから手前へ離れる量の最大（`CmVerify/Items/Cm/Mem03/Loops.lean` の `near` は `2^32` まで使う） -/
def farDepth : Int := 2 ^ 32 + 16

-- 起点のポインタは、配列の先頭から手前へ、`farDepth` より離れない
#guard farTypes.all fun t => (farReads ++ farWrites ++ farStars ++ farFields).all fun b => (farPicks t).zipIdx.all fun (v, i) =>
  -farDepth ≤ b.shift i v && (b.target i v).isSome
#guard (farReads ++ farWrites).all fun b => farLiterals.zipIdx.all fun (v, i) =>
  !IndexTy.int.holds v && -farDepth ≤ b.shift i v && (b.target i v).isSome
#guard farTypes.all fun t => (farStarts t).all fun v => t.holds v && -farDepth ≤ 6 - v
-- どの書き方も、32ビットの型（符号なしの64ビットの型では `uint`、他の型では `int`）に収まらない値で使う
#guard farTypes.all fun t => farUses.all fun (_, d) => (farStarts t).any fun v =>
  !(if t.width == 64 && !t.signed then IndexTy.uint else IndexTy.int).holds (v + d)
#guard farTypes.all fun t => (farMiddles t).all fun v => t.holds (v - 6) && t.holds (v + 6) && -farDepth ≤ 7 - v
-- 書き込みで入れる値は、最初に入れた値と違う（`tiny` の値は125個ごとに同じになる）
#guard (List.range farLen).all fun k => (List.range 40).all fun i => Elem.tinyValue k != Elem.tinyValue (fresh i)

/-- 場所ごとの、配列に収まらない大きい値の検査 -/
def farCases : List ExecCase :=
  (farPlacePairs.map fun (l, t) => farPlaceCase l t) ++
  farTypes.flatMap (fun t => [farSelfCase t, farParamCase t, farStepCase t, farCompoundCase t, farMemberCase t, farGenericCase t, farLoopCase t]) ++
  (Seat.all.flatMap fun s => farTypes.map fun t => farSeatCase s t) ++
  ([false, true].flatMap fun global => farTypes.map (farConstCase global)) ++ [farLiteralCase]

end CmVerify.Items.Cm.Mem03
