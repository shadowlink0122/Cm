import CmVerify.Items.Cm.Mem02.Base

/-!
# CM-MEM-02 の、配列の形と、読み書きの文の作り方

配列の形（次元ごとの大きさと、その書き方）、添字を並べた式、全ての要素へ書く文、全ての要素を出力する文を置く。

- 添字は、外側から書く（`Spec.Grid` の規則2）
- 全ての要素へ書く文は、要素の位置（外側の添字の小さい順に数えた番号）から決まる番号の値を入れる
  - 位置は、Cmのプログラムでは `(i0 * n1 + i1) * n2 + i2` の形の式で求め、Leanでは `Spec.Grid.offset?` で求める（同じ値になることを、下の `#guard` で確かめる）
- 配列の中身は、いちばん内側の配列ごとに1行にして出力する（1次元の配列は、全体が1行になる）
- 同じ関数の中で、同じ名前の変数を2回宣言できないので、ループの変数の名前は、文のまとまりごとに違う名前（`label`）から作る
-/

namespace CmVerify.Items.Cm.Mem02

open CmVerify.Gen
open CmVerify.Spec

/-- 1つの次元の大きさと、Cmのソースでの書き方 -/
structure Dim where
  n : Nat
  src : String
  deriving Repr, BEq, Inhabited

/-- 配列の形 -/
structure Shape where
  /-- 検査の名前に使う名前 -/
  tag : String
  /-- 型に書いた順の次元 -/
  dims : List Dim
  /-- 大きさの式が使うトップレベルの宣言（`const` の宣言） -/
  decls : List String := []
  deriving Repr, BEq, Inhabited

namespace Shape

/-- 大きさを数字で書いた形（`[4, 3]` は `T[4][3]`） -/
def plain (ns : List Nat) : Shape :=
  { tag := "x".intercalate (ns.map toString), dims := ns.map fun n => { n, src := toString n } }

/-- 型に書いた順の、次元ごとの大きさ -/
def nums (s : Shape) : List Nat := s.dims.map (·.n)

/-- 添字を書く順（外側から）の、次元ごとの大きさ -/
def sizes (s : Shape) : List Nat := s.nums.reverse

/-- 全ての次元を合わせた要素の数 -/
def count (s : Shape) : Nat := Grid.product s.nums

/-- 次元の数 -/
def rank (s : Shape) : Nat := s.dims.length

/-- 型の名前の後ろに付ける表記（`[4][3]`） -/
def suffix (s : Shape) : String := String.join (s.dims.map fun d => s!"[{d.src}]")

/-- 大きさを数字で書き直した形 -/
def numeric (s : Shape) : Shape := plain s.nums

/-- 外側から `k` 個の添字で取り出した部分配列の形 -/
def inner (s : Shape) (k : Nat) : Shape := plain (s.nums.take (s.rank - k))

/-- 型の名前の一部に使う名前（英数字だけ） -/
def camel (s : Shape) : String := String.join ((s.tag.splitOn "_").map String.capitalize)

end Shape

/-- 要素の型が `e` で、形が `sh` の配列の型 -/
def arrayTy (e : Elem) (sh : Shape) : String := e.ty ++ sh.suffix

/-- 添字を並べた式（`a[i][j]`） -/
def access (path : String) (idx : List String) : String :=
  path ++ String.join (idx.map fun i => s!"[{i}]")

/-- ループの変数の名前 -/
def loopVars (label : String) (rank : Nat) : List String := (List.range rank).map fun i => s!"{label}{i}"

/-- 添字の並び（外側から）が指す位置（`(i0 * n1 + i1) * n2 + i2` の形で求めた値） -/
def flatNat (sizes idx : List Nat) : Nat :=
  match sizes.zip idx with
  | [] => 0
  | (_, v) :: rest => rest.foldl (fun acc (n, v) => acc * n + v) v

/-- 添字の式の並び（外側から）が指す位置を求める、Cmの式 -/
def flatExpr (sizes : List Nat) (idx : List String) : String :=
  match sizes.zip idx with
  | [] => "0"
  | (_, v) :: rest => rest.foldl (fun acc (n, v) => s!"({acc} * {n} + {v})") v

/-- 位置の式 `p` から、要素に入れる番号を求める、Cmの式（`codeAt` と同じ値になる） -/
def codeExpr (e : Elem) (sh : Shape) (p : String) (shift : Nat := 0) : String :=
  if sh.count + shift ≤ e.period then s!"{p} + {shift + 1}" else s!"({p} + {shift}) % {e.period} + 1"

/-- 入れ子の `for` 文（`vars` と `sizes` は外側から） -/
def loops : (vars : List String) → (sizes : List Nat) → (body : List String) → List String
  | v :: vs, n :: ns, body => [s!"for (int {v} = 0; {v} < {n}; {v}++) \{"] ++ indent (loops vs ns body) ++ ["}"]
  | _, _, body => body

/-- 全ての要素へ、ループの変数の添字で書く文 -/
def fillLoop (label : String) (e : Elem) (sh : Shape) (path : String) (shift : Nat := 0) : List String :=
  let vars := loopVars label sh.rank
  loops vars sh.sizes [s!"{access path vars} = {e.gen (codeExpr e sh (flatExpr sh.sizes vars) shift)};"]

/-- 全ての要素へ、定数の添字で書く文（要素ごとに1つの文） -/
def fillConst (e : Elem) (sh : Shape) (path : String) (shift : Nat := 0) : List String :=
  (Grid.indices sh.sizes).zipIdx.map fun (idx, p) =>
    s!"{access path (idx.map toString)} = {e.gen (toString (codeAt e p shift))};"

/--
全ての要素へ、式の添字で書く文。
いちばん外側の添字は大きい方から（`n - 1 - i`）、他の添字は1つずらして（`(i + 1) % n`）書く。
入れる値は、書く先の位置から決める。
-/
def fillExpr (label : String) (e : Elem) (sh : Shape) (path : String) (shift : Nat := 0) : List String :=
  let vars := loopVars label sh.rank
  let targets := loopVars s!"{label}t" sh.rank
  let exprs := (vars.zip sh.sizes).zipIdx.map fun ((v, n), i) =>
    if i == 0 then s!"{n - 1} - {v}" else s!"({v} + 1) % {n}"
  loops vars sh.sizes (
    (targets.zip exprs).map (fun (t, x) => s!"int {t} = {x};") ++
    [s!"{access path exprs} = {e.gen (codeExpr e sh (flatExpr sh.sizes targets) shift)};"])

/-- 1つの行（いちばん内側の配列）を、定数の添字で出力する文 -/
def rowConst (e : Elem) (path : String) (outer : List String) (n : Nat) : String :=
  printLine (" ".intercalate ((List.range n).map fun j => e.render (access path (outer ++ [toString j]))))

/-- 全ての要素を、定数の添字で出力する文（行ごとに1つの文） -/
def dumpConst (e : Elem) (sh : Shape) (path : String) : List String :=
  (Grid.indices sh.sizes.dropLast).map fun outer => rowConst e path (outer.map toString) (sh.sizes.getLast?.getD 0)

/--
全ての要素を、ループの変数の添字で出力する文。
行の最後の要素のほかは、改行なしで出力し、最後の要素を、改行つきで出力する。
-/
def dumpLoop (label : String) (e : Elem) (sh : Shape) (path : String) : List String :=
  let vars := loopVars label sh.rank
  let outer := vars.dropLast
  let last := sh.sizes.getLast?.getD 1
  let v := vars.getLast?.getD label
  let row :=
    (if last > 1 then
      [s!"for (int {v} = 0; {v} < {last - 1}; {v}++) \{", "    " ++ printPart (e.render (access path vars) ++ " "), "}"]
     else []) ++
    [printLine (e.render (access path (outer ++ [toString (last - 1)])))]
  loops outer sh.sizes.dropLast row

/-- 全ての要素に、位置から決まる番号の値を入れた配列 -/
def filled (e : Elem) (sh : Shape) (shift : Nat := 0) : Grid (Option Nat) :=
  { dims := sh.nums, cells := (List.range sh.count).map fun p => some (codeAt e p shift) }

/-- 全ての要素がゼロ値の配列 -/
def zeroed (sh : Shape) : Grid (Option Nat) := Grid.replicate sh.nums none

/-- 配列の中身を、行ごとに出力した行 -/
def dumpLines (e : Elem) (g : Grid (Option Nat)) (what : String := "") : List Line :=
  g.rows.map fun r => .exact (" ".intercalate (r.map e.shown)) what

/-- 並びを、内側の大きさから順にまとめて、入れ子の配列リテラルにする（`sizes` は外側から） -/
def nestLiteral (sizes : List Nat) (items : List String) : String :=
  let wrapped := sizes.reverse.foldl
    (fun xs n => (Grid.chunks n xs).map fun g => "[" ++ ", ".intercalate g ++ "]") items
  wrapped.headD "[]"

/-- 全ての要素を書いた、入れ子の配列リテラル -/
def fullLiteral (e : Elem) (sh : Shape) (g : Grid (Option Nat)) : String :=
  nestLiteral sh.sizes (g.cells.map fun c => e.lit (c.getD 1))

/-- 添字の並びを、検査の名前に使う名前にする -/
def indexTag (idx : List Nat) : String := "_".intercalate (idx.map toString)

/-- 変数の前後に置く値（どのバイトも違う値にする） -/
def beforeValue : Nat := 72623859790382856

/-- 変数の後ろに置く値 -/
def afterValue : Nat := 1230066625199609624

/-- 前後に置いた変数の値の行 -/
def guardLine (what : String := "前後に置いた変数") : Line := .exact s!"{beforeValue} {afterValue}" what

-- 位置を求める式は、`Spec.Grid.offset?` と同じ値になる
#guard Grid.Test.shapes.all fun d =>
  let sizes := d.reverse
  (Grid.indices sizes).all fun idx => some (flatNat sizes idx) == Grid.offset? sizes idx
#guard flatExpr [3, 4] ["i", "j"] == "(i * 4 + j)"
#guard flatExpr [5, 3, 2] ["a", "b", "c"] == "((a * 3 + b) * 2 + c)"
#guard flatExpr [5] ["i"] == "i"
-- 番号の式は、要素の数が周期を超えるときだけ、周期で折り返す
#guard codeExpr .int (Shape.plain [4, 3]) "p" == "p + 1"
#guard codeExpr .tiny (Shape.plain [300]) "p" == "(p + 0) % 114 + 1"
#guard codeExpr .int (Shape.plain [4, 3]) "p" 20 == "p + 21"
-- 形の表記
#guard (Shape.plain [4, 3]).suffix == "[4][3]" && (Shape.plain [4, 3]).sizes == [3, 4] && (Shape.plain [4, 3]).tag == "4x3"
#guard ((Shape.plain [2, 3, 5]).inner 1).nums == [2, 3] && ((Shape.plain [2, 3, 5]).inner 2).nums == [2]
-- 文の例
#guard fillLoop "w" .int (Shape.plain [4, 3]) "a" == [
  "for (int w0 = 0; w0 < 3; w0++) {",
  "    for (int w1 = 0; w1 < 4; w1++) {",
  "        a[w0][w1] = gen_int((w0 * 4 + w1) + 1);",
  "    }",
  "}" ]
#guard (fillConst .int (Shape.plain [2, 2]) "a").head? == some "a[0][0] = gen_int(1);"
#guard (fillConst .int (Shape.plain [2, 2]) "a").getLast? == some "a[1][1] = gen_int(4);"
#guard fillExpr "x" .int (Shape.plain [4, 3]) "a" == [
  "for (int x0 = 0; x0 < 3; x0++) {",
  "    for (int x1 = 0; x1 < 4; x1++) {",
  "        int xt0 = 2 - x0;",
  "        int xt1 = (x1 + 1) % 4;",
  "        a[2 - x0][(x1 + 1) % 4] = gen_int((xt0 * 4 + xt1) + 1);",
  "    }",
  "}" ]
#guard dumpLoop "r" .int (Shape.plain [4, 3]) "a" == [
  "for (int r0 = 0; r0 < 3; r0++) {",
  "    for (int r1 = 0; r1 < 3; r1++) {",
  "        print(\"{a[r0][r1]} \");",
  "    }",
  "    println(\"{a[r0][3]}\");",
  "}" ]
#guard dumpLoop "r" .int (Shape.plain [1]) "a" == ["println(\"{a[0]}\");"]
#guard dumpConst .int (Shape.plain [2, 3]) "a" == [
  "println(\"{a[0][0]} {a[0][1]}\");", "println(\"{a[1][0]} {a[1][1]}\");", "println(\"{a[2][0]} {a[2][1]}\");" ]
#guard nestLiteral [3, 2] ["1", "2", "3", "4", "5", "6"] == "[[1, 2], [3, 4], [5, 6]]"
#guard nestLiteral [2, 1, 2] ["1", "2", "3", "4"] == "[[[1, 2]], [[3, 4]]]"
#guard nestLiteral [3] ["1", "2", "3"] == "[1, 2, 3]"
-- 全ての要素を入れた配列は、要素の数が周期までなら、全ての要素が違う番号になる
#guard (filled .int (Shape.plain [2, 3, 5])).cells == (List.range 30).map fun p => some (p + 1)
#guard (dumpLines .int (filled .int (Shape.plain [2, 2]))).map (·.text) == ["-1743000760 -1736000757", "-1729000754 -1722000751"]

end CmVerify.Items.Cm.Mem02
