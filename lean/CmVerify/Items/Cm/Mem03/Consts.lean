import CmVerify.Items.Cm.Mem03.Places

/-!
# CM-MEM-03 の、定数の添字

添字とずらす量に、定数（`const` の名前と、リテラル）を書いて、配列、スライス、ポインタを読み書きする。
定数の値は、`-O0` でもコンパイラが知っているので、実行時の値の添字とは、別の経路でコンパイルされることがある。

- `const_local_<整数>`: 関数の中の `const`
- `const_global_<整数>`: グローバルの `const`
- `const_put_<整数>`: 関数の中の `const` の添字への書き込み
- `const_far_<整数>`: 配列に収まらない大きい定数による、往復と差と、スライスの範囲の外の読み書き
- `lit_array`、`lit_pointer`、`lit_put`、`lit_slice`、`lit_far`: リテラル（`int` に入る値は `int`、入らない値は `long` のリテラルになる）
- `reject_<書き方>`: 固定長配列の範囲の外の、定数の添字（コンパイルエラーになる）
- `control_<書き方>`: 同じプログラムの、範囲の中の添字（コンパイルできて、動く）

## 範囲の外の定数の添字

`docs/tutorials/ja/basics/arrays.md` の「要素のアクセス」の「固定長配列への範囲外の定数添字（負値を含む）はコンパイルエラーになります」を根拠にする。

- この文は、定数の書き方を限っていないので、`const` の名前の添字も、定数の添字とした
- 添字の型は、幅と符号の違う6個の型を確かめる
- `long` では、上位の32ビットを捨てると配列の範囲の中に入る値（`4294967301`）を使う
- 照合する診断は、`error: ` と、型検査の診断がソースの位置を示す行の ` --> ` である
  - リテラルの添字は、診断の文面（`Array index -1 is out of bounds for an array of size 100`）も照合する
  - `const` の名前の添字は、文面が文書に無く、確かめられないので、文面を照合しない（同じプログラムの、範囲の中の添字を書いた対照の検査がコンパイルできるので、エラーは、添字によるものに限られる）
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Index (IndexTy)
open CmVerify.Spec.Decay (Pointer elemAddr)

/-- 定数の名前の先頭（関数の中の `const`） -/
def constName (t : IndexTy) (i : Nat) : String := s!"K_{t.name.toUpper}_{i}"

/-- 定数の宣言 -/
def constDecl (t : IndexTy) (name : String) (v : Int) : String := s!"const {t.name} {name} = {literal v};"

/-- 添字の式 `x` を書いた、読み出しの式の並び（`inside` は、配列の範囲の中かどうか） -/
def readForms (inside : Bool) (x : String) : List String :=
  (if inside then [s!"a[{x}]", s!"*(&a[{x}])"] else []) ++
  [s!"xs[{x}]", s!"p[{x}]", s!"*(p + {x})", s!"*({x} + p)", s!"*(q - {x})", s!"*(&p[{x}])"]

/-- `readForms` の期待する行 -/
def readLines (n base back : Nat) (v : Int) (label : String) : List Line :=
  let e := Elem.long
  let source := cells n
  let inside := decide (0 ≤ v)
  let element := cellLine e (Index.readArray source v)
  let ahead := Index.load source (elemAddr base) v
  (if inside then [element s!"{label} の a[x]", element s!"{label} の *(&a[x])"] else []) ++
  [ Line.exact (e.shown (Index.readSlice .zero source v)) s!"{label} の xs[x]",
    cellLine e ahead s!"{label} の p[x]（p = &a[{base}]）",
    cellLine e ahead s!"{label} の *(p + x)",
    cellLine e ahead s!"{label} の *(x + p)",
    cellLine e ((Index.minus (elemAddr back) v).bind (Decay.deref source)) s!"{label} の *(q - x)（q = &a[{back}]）",
    cellLine e ahead s!"{label} の *(&p[x])" ]

/-- `const` の名前を添字に書いて読む検査 -/
def constCase (global : Bool) (t : IndexTy) : ExecCase :=
  let n := placeLen t
  let base := forwardBase t n
  let back := backwardBase t n
  let vs := placeAhead t ++ placeBehind t
  let name := fun (i : Nat) => if global then "G" ++ constName t i else constName t i
  let consts := vs.zipIdx.map fun (v, i) => constDecl t (name i) v
  { name := s!"const_{if global then "global" else "local"}_{t.name}"
    decls := Elem.long.readDecls ++ (if global then consts else [])
    body := (if global then [] else consts) ++ placeSetup n base back ++
      vs.zipIdx.flatMap fun (v, i) => (readForms (decide (0 ≤ v)) (name i)).map Elem.long.showStmt
    expect := vs.flatMap fun v => readLines n base back v s!"{t.name} の定数 {v}" }

/-- `const` の名前を添字に書いて書き込む検査 -/
def constPutCase (t : IndexTy) : ExecCase :=
  let n := placeLen t
  let (b1, b2, b3) := placePutBases t n
  let e := Elem.long
  let v : Int := match t with
    | .tiny => 100
    | .short => 32000
    | .ushort => 40000
    | _ => if t.signed then 100 else 200
  let after := do
    let c1 ← Index.writeArray (cells n) v (.num (fresh 0))
    let c2 ← Index.store c1 (elemAddr b1) v (.num (fresh 1))
    let c3 ← Index.store c2 (elemAddr b2) v (.num (fresh 2))
    let c4 ← Index.store c3 (elemAddr b3) (-v) (.num (fresh 3))
    if t.signed then Index.store c4 (elemAddr b1) (-v) (.num (fresh 4)) else some c4
  let list := Index.writeSlice (cells n) v (.num (fresh 5))
  { name := s!"const_put_{t.name}"
    decls := e.writeDecls
    body := [constDecl t "SPOT" v] ++ (if t.signed then [constDecl t "BEHIND" (-v)] else []) ++
      placeSetup n b1 b3 ++ [s!"long* r = &a[{b2}];",
        s!"a[SPOT] = {e.gen (toString (fresh 0))};",
        s!"p[SPOT] = {e.gen (toString (fresh 1))};",
        s!"*(r + SPOT) = {e.gen (toString (fresh 2))};",
        s!"*(q - SPOT) = {e.gen (toString (fresh 3))};"] ++
      (if t.signed then [s!"p[BEHIND] = {e.gen (toString (fresh 4))};"] else []) ++
      [s!"xs[SPOT] = {e.gen (toString (fresh 5))};"] ++
      scan e "a" n ++ [printLine "list"] ++ scan e "xs" n "z" ++ [printLine "end"]
    expect := putLines e (cells n) after s!"{t.name} の定数 {v} による書き込み" ++ [Line.exact "list" "区切りの行"] ++
      scanLines e (cells n) list s!"{t.name} の定数 {v} による xs の書き込み" ++ [Line.exact "end" "最後の行"] }

/-- 大きい定数の候補のうち、往復と差に使えるもの -/
def constFarValues (t : IndexTy) : List Int := (tripValues .long t).filter farCandidates.contains

/-- 大きい定数による、往復と差と、スライスの範囲の外の読み書き -/
def constFarCase (t : IndexTy) : ExecCase :=
  let e := Elem.long
  let n := 100
  let vs := constFarValues t
  let p := farPointer e
  let gap := fun (q : Option Pointer) => ((q.map fun q => toString (Index.gap q p)).getD undefinedText)
  let after := vs.zipIdx.foldl (fun cells (v, i) => Index.writeSlice cells v (.num (fresh i))) (cells n)
  { name := s!"const_far_{t.name}"
    decls := e.writeDecls ++ [e.showDecl]
    body := (vs.zipIdx.map fun (v, i) => constDecl t (constName t i) v) ++
      ["long[] xs = [];"] ++ pushAll e "xs" n ++ [farDecl e "p"] ++
      (vs.zipIdx.flatMap fun (_, i) =>
        let k := constName t i
        [ printAll [s!"(p + {k}) - p", s!"({k} + p) - p", s!"&p[{k}] - p", s!"(p - {k}) - p", s!"((p + {k}) - {k}) - p"],
          e.showStmt s!"xs[{k}]", s!"xs[{k}] = {e.gen (toString (fresh i))};" ]) ++
      [printLine ("len " ++ hole "xs.len()")] ++ scan e "xs" n
    expect :=
      (vs.zipIdx.flatMap fun (v, i) =>
        let ahead := gap (Index.plus p v)
        let before := (vs.take i).zipIdx.foldl (fun cells (v, i) => Index.writeSlice cells v (.num (fresh i))) (cells n)
        [ Line.exact (" ".intercalate
              [ahead, ahead, ahead, gap (Index.minus p v), gap ((Index.plus p v).bind (Index.minus · v))])
            s!"{t.name} の定数 {v} のときの (p + x) - p、(x + p) - p、&p[x] - p、(p - x) - p、((p + x) - x) - p",
          Line.exact (e.shown (Index.readSlice .zero before v)) s!"{t.name} の定数 {v} のときの、長さ {n} の xs[x]" ]) ++
      [Line.exact s!"len {after.length}" "書き込みの後の長さ"] ++ scanLines e (cells n) after s!"{t.name} の定数の書き込み" }

/-! ## リテラル -/

/-- リテラルを添字に書く検査に使う値 -/
def literalAhead : List Int := [0, 1, 100, 128, 149]
/-- リテラルを添字に書く検査に使う、負の値 -/
def literalBehind : List Int := [-1, -2, -100, -128]

/-- リテラルの添字で、配列とスライスを読む検査 -/
def litArrayCase : ExecCase :=
  { name := "lit_array"
    decls := Elem.long.readDecls
    body := placeSetup 300 150 150 ++ literalAhead.flatMap fun v => (readForms true (toString v)).map Elem.long.showStmt
    expect := literalAhead.flatMap fun v => readLines 300 150 150 v s!"リテラル {v}" }

/-- 負のリテラルで、ポインタの手前を読む検査（`p + -1` の形は、括弧を付けて書く） -/
def litPointerCase : ExecCase :=
  let e := Elem.long
  { name := "lit_pointer"
    decls := e.readDecls
    body := placeSetup 300 150 150 ++ literalBehind.flatMap fun v =>
      ([s!"p[{v}]", s!"*(p + ({v}))", s!"*(({v}) + p)", s!"*(p - ({v}))", s!"*(p - {-v})", s!"*(&p[{v}])"]).map e.showStmt
    expect := literalBehind.flatMap fun v =>
      let behind := cellLine e (Index.load (cells 300) (elemAddr 150) v)
      [ behind s!"p[{v}]", behind s!"*(p + ({v}))", behind s!"*(({v}) + p)",
        cellLine e ((Index.minus (elemAddr 150) v).bind (Decay.deref (cells 300))) s!"*(p - ({v}))",
        cellLine e ((Index.minus (elemAddr 150) (-v)).bind (Decay.deref (cells 300))) s!"*(p - {-v})",
        behind s!"*(&p[{v}])" ] }

/-- リテラルの添字で書き込む検査 -/
def litPutCase : ExecCase :=
  let e := Elem.long
  let p := elemAddr 150
  let after := do
    let c1 ← Index.writeArray (cells 300) 7 (.num (fresh 0))
    let c2 ← Index.store c1 p (-1) (.num (fresh 1))
    let c3 ← Index.store c2 p (-100) (.num (fresh 2))
    let c4 ← Index.store c3 p 128 (.num (fresh 3))
    Index.store c4 p (-5) (.num (fresh 4))
  let list := Index.writeSlice (Index.writeSlice (cells 300) (-1) (.num (fresh 5))) 299 (.num (fresh 6))
  { name := "lit_put"
    decls := e.writeDecls
    body := placeSetup 300 150 150 ++ [
      s!"a[7] = {e.gen (toString (fresh 0))};",
      s!"p[-1] = {e.gen (toString (fresh 1))};",
      s!"*(p + (-100)) = {e.gen (toString (fresh 2))};",
      s!"*(128 + p) = {e.gen (toString (fresh 3))};",
      s!"*(p - 5) = {e.gen (toString (fresh 4))};",
      s!"xs[-1] = {e.gen (toString (fresh 5))};",
      s!"xs[299] = {e.gen (toString (fresh 6))};" ] ++
      scan e "a" 300 ++ [printLine ("list " ++ hole "xs.len()")] ++ scan e "xs" 300 "z" ++ [printLine "end"]
    expect := putLines e (cells 300) after "リテラルの添字による書き込み" ++ [Line.exact s!"list {list.length}" "スライスの長さ"] ++
      scanLines e (cells 300) list "リテラルの添字による xs の書き込み" ++ [Line.exact "end" "最後の行"] }

/-- リテラルの添字で、スライスの範囲の外を読む検査 -/
def litSliceCase : ExecCase :=
  let vs : List Int := [0, 99, 100, 255, -1, -100, 2147483647, -2147483648, 4294967301, -4294967291, 9223372036854775807]
  { name := "lit_slice"
    decls := Elem.long.readDecls
    body := ["long[] xs = [];"] ++ pushAll .long "xs" 100 ++ vs.map fun v => Elem.long.showStmt s!"xs[{v}]"
    expect := vs.map fun v => Line.exact (Elem.long.shown (Index.readSlice .zero (cells 100) v)) s!"長さ 100 の xs[{v}]" }

/-- 大きいリテラルによる、往復と差 -/
def litFarCase : ExecCase :=
  let vs : List Int := [2147483648, 3000000000, 4294967301, 100000000000000000, -2147483649, -4294967291]
  let p := farPointer .long
  let gap := fun (q : Option Pointer) => ((q.map fun q => toString (Index.gap q p)).getD undefinedText)
  { name := "lit_far"
    body := [farDecl .long "p"] ++ vs.map fun v =>
      printAll [s!"(p + ({v})) - p", s!"&p[{v}] - p", s!"(p - ({v})) - p", s!"((p + ({v})) - ({v})) - p"]
    expect := vs.map fun v =>
      let ahead := gap (Index.plus p v)
      Line.exact (" ".intercalate [ahead, ahead, gap (Index.minus p v), gap ((Index.plus p v).bind (Index.minus · v))])
        s!"リテラル {v} による (p + x) - p、&p[x] - p、(p - x) - p、((p + x) - x) - p" }

/-! ## コンパイラが拒否する添字 -/

/-- 型検査の診断であることを確かめる文字列（文面を確かめられない診断に使う） -/
def plainDiags : List String := ["error: ", " --> "]

/-- 範囲の外の定数の添字の診断に含まれるはずの文字列 -/
def indexDiags (index : Int) (size : Nat) : List String :=
  plainDiags ++ [s!"Array index {index} is out of bounds for an array of size {size}"]

/-- 範囲の外の定数の添字を書いたプログラムと、同じ形で範囲の中の添字を書いたプログラム -/
structure Refusal where
  /-- 検査の名前に使う名前 -/
  name : String
  /-- トップレベルの宣言（`$I` を、添字の値に置き換える） -/
  decls : List String := []
  /-- 検査の本体（`$I` を、添字の値に置き換える） -/
  body : List String
  /-- 範囲の外の添字 -/
  bad : Int
  /-- 範囲の中の添字 -/
  good : Nat := 5
  /-- 範囲の中の添字を書いたときの出力 -/
  output : String
  /-- 診断に含まれるはずの文字列 -/
  diags : List String := plainDiags
  deriving Inhabited

/-- 検査に使う配列の大きさ -/
def refusalSize : Nat := 100

/-- 配列を用意する文（要素5に `7` を入れる） -/
def refusalSetup : List String := [s!"long[{refusalSize}] a;", "a[5] = 7;"]

/-- リテラルの添字（負の値と、上位の32ビットを捨てると範囲の中に入る値） -/
def literalRefusals : List Refusal :=
  let diags := fun v => indexDiags v refusalSize
  [ { name := "lit_read", body := refusalSetup ++ [printAll ["a[$I]"]], bad := -1, output := "7", diags := diags (-1) },
    { name := "lit_write", body := refusalSetup ++ ["a[$I] = 9;", printAll ["a[5]"]], bad := -1, output := "9", diags := diags (-1) },
    { name := "lit_address", body := refusalSetup ++ ["long* p = &a[$I];", printAll ["*p"]], bad := -1, output := "7",
      diags := diags (-1) },
    { name := "lit_compound", body := refusalSetup ++ ["a[$I] += 2;", printAll ["a[5]"]], bad := -1, output := "9",
      diags := diags (-1) },
    { name := "lit_read_min", body := refusalSetup ++ [printAll ["a[$I]"]], bad := -2147483648, output := "7",
      diags := diags (-2147483648) },
    { name := "lit_read_wide", body := refusalSetup ++ [printAll ["a[$I]"]], bad := 4294967301, output := "7",
      diags := diags 4294967301 },
    { name := "lit_read_wide_neg", body := refusalSetup ++ [printAll ["a[$I]"]], bad := -4294967291, output := "7",
      diags := diags (-4294967291) } ]

/-- `const` の名前の添字に使う型と、大きさ100の配列の範囲の外になる値 -/
def refusalValues : List (IndexTy × Int) :=
  [ (.tiny, -1),
    -- 符号付きと取り違えると、負の数になる値
    (.utiny, 200),
    (.ushort, 40000),
    (.int, 200),
    (.uint, 4294967295),
    -- 上位の32ビットを捨てると、範囲の中に入る値
    (.long, 4294967301) ]

/-- `const` の名前の添字（読み出しは6個の型、書き込みとグローバルの `const` は1個の型） -/
def constRefusals : List Refusal :=
  (refusalValues.map fun (t, bad) =>
    { name := s!"const_{t.name}", body := [s!"const {t.name} SPOT = $I;"] ++ refusalSetup ++ [printAll ["a[SPOT]"]],
      bad, output := "7" }) ++
  [ { name := "const_write_utiny", body := ["const utiny SPOT = $I;"] ++ refusalSetup ++ ["a[SPOT] = 9;", printAll ["a[5]"]],
      bad := 200, output := "9" },
    { name := "const_global_utiny", decls := ["const utiny G_SPOT = $I;"], body := refusalSetup ++ [printAll ["a[G_SPOT]"]],
      bad := 200, output := "7" } ]

/-- 拒否を期待する検査 -/
def refusalCase (r : Refusal) : ExecCase :=
  let subst := fun (s : String) => s.replace "$I" (literal r.bad)
  { name := s!"reject_{r.name}", decls := r.decls.map subst, body := r.body.map subst, expect := [], ending := .reject r.diags }

/-- 範囲の中の添字を書いた、対照の検査 -/
def controlCase (r : Refusal) : ExecCase :=
  let subst := fun (s : String) => s.replace "$I" (toString r.good)
  { name := s!"control_{r.name}", decls := r.decls.map subst, body := r.body.map subst,
    expect := [Line.exact r.output "範囲の中の添字を書いたときの出力"] }

-- 拒否を期待する値は、型の範囲の中で、配列の範囲の外にある
#guard refusalValues.all fun (t, bad) => t.holds bad
#guard (literalRefusals ++ constRefusals).all fun r =>
  (Index.position refusalSize r.bad).isNone && (Index.position refusalSize r.good).isSome
-- 64ビットの値は、下位の32ビットだけを読むと、配列の範囲の中に入る
#guard (refusalValues.filter (·.1.width == 64)).all fun (_, bad) =>
  (Index.position refusalSize (BitVec.ofInt 32 bad).toInt).isSome

/-- 定数の添字の検査 -/
def constCases : List ExecCase :=
  IndexTy.all.flatMap (fun t => [constCase false t, constCase true t, constPutCase t, constFarCase t]) ++
  [litArrayCase, litPointerCase, litPutCase, litSliceCase, litFarCase]

/-- リテラルの添字の、拒否の検査と、対照の検査 -/
def literalRefusalCases : List ExecCase := literalRefusals.flatMap fun r => [refusalCase r, controlCase r]

/-- `const` の名前の添字の、拒否の検査と、対照の検査 -/
def constRefusalCases : List ExecCase := constRefusals.flatMap fun r => [refusalCase r, controlCase r]

end CmVerify.Items.Cm.Mem03
