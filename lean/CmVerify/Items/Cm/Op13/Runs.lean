import CmVerify.Items.Cm.Op13.Elems

/-!
# CM-OP-13 の、実行時の値での検査

配列とスライスの値を実行時に作り、関数の仮引数とローカル変数の両方で比べる検査を置く。

- 値は、要素の番号の並びの集まり（`slicePool`、`arrayPools`）から選び、番号の表を持つ関数が実行時に作る
  - スライスは、空のスライスへ、表の値を1つずつ `push` して作る
  - 固定長の配列は、表の値を並べた配列リテラルで作る
- 比べる組は、同じ番号の並びどうし（別々に作った、同じ内容の値）と、それ以外の全ての組に分ける
  - `string` の要素は、作り方（リテラルの表、別の関数のリテラルの表、実行時の連結）の組でも分ける
- 1つの組につき、仮引数で受け取って比べた結果と、ローカル変数どうしを比べた結果を、1行に並べて出力する
- 固定長の配列は、単独の値のほかに、構造体のフィールドに置いた形でも比べる
  - フィールドの前後には、左右で違う値のフィールドを置く（配列のフィールドの代わりに、隣のフィールドまで比べる誤りがあると、同じ内容の配列どうしが等しくないと判定される）
-/

namespace CmVerify.Items.Cm.Op13

open CmVerify.Gen
open CmVerify.Spec

/-- スライスの値の集まり（要素の番号の並び） -/
def slicePool : List (List Nat) := [
  -- 空のスライス
  [],
  -- 要素が1つのスライス
  [0],
  [1],
  -- 基準にする並び
  [0, 1, 2],
  -- 基準と、先頭だけが違う並び
  [3, 1, 2],
  -- 基準と、中ほどだけが違う並び
  [0, 3, 2],
  -- 基準と、末尾だけが違う並び
  [0, 1, 3],
  -- 基準の先頭の部分
  [0, 1],
  -- 基準を先頭の部分に持つ並び
  [0, 1, 2, 0],
  -- 境界の値の並び
  [4, 5, 4, 5, 4],
  -- 基準と同じ要素を、違う順に並べたもの
  [1, 2, 0] ]

/-- 固定長の配列の値の集まり（長さと、要素の番号の並び） -/
def arrayPools : List (Nat × List (List Nat)) := [
  (1, [[0], [1], [4]]),
  -- 基準、先頭だけが違う並び、中ほどだけが違う並び、末尾だけが違う並び、順の違う並び、境界の値の並び
  (3, [[0, 1, 2], [3, 1, 2], [0, 3, 2], [0, 1, 3], [1, 2, 0], [4, 5, 4], [5, 4, 5]]),
  -- 基準、末尾だけが違う並び、先頭だけが違う並び、中ほどだけが違う並び（8番目より後ろの要素の違いを見落とす誤りを見つけるため、9要素にする）
  (9, [[0, 1, 2, 3, 4, 5, 0, 1, 2], [0, 1, 2, 3, 4, 5, 0, 1, 3], [5, 1, 2, 3, 4, 5, 0, 1, 2], [0, 1, 2, 3, 5, 5, 0, 1, 2]]) ]

/-- 構造体のフィールドに置く配列の値の集まり（長さ3） -/
def fieldPool : List (List Nat) := (arrayPools.lookup 3).getD []

#guard arrayPools.all fun (n, pool) => pool.all (·.length == n)
#guard fieldPool.length == 7
-- 値の集まりの中に、同じ並びは無い
#guard (dedup slicePool).length == slicePool.length
#guard arrayPools.all fun (_, pool) => (dedup pool).length == pool.length
-- 空でないスライスは、空の文字列でない値（番号2以外）を必ず含む（連結で作った文字列が、別の文字列と同じ実体にならないことを保つため）
#guard slicePool.all fun xs => xs.isEmpty || xs.any (· != 2)
#guard arrayPools.all fun (_, pool) => pool.all fun xs => xs.any (· != 2)

/-- 比べる組の選び方 -/
inductive Pick where
  /-- 同じ番号の、空でない並びどうし（別々に作った、同じ内容の値） -/
  | same
  /-- それ以外の全ての組（内容や長さの違う組と、空の並びどうし） -/
  | other
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 値の集まりから、比べる組（番号の組）を選ぶ -/
def pairsOf (pool : List (List Nat)) : Pick → List (Nat × Nat)
  | .same => (List.range pool.length).filterMap fun i => if (pool.getD i []).isEmpty then none else some (i, i)
  | .other => (List.range pool.length).flatMap fun i => (List.range pool.length).filterMap fun j =>
      if i == j && !(pool.getD i []).isEmpty then none else some (i, j)

#guard (pairsOf slicePool .same).length == 10 && (pairsOf slicePool .other).length == 111
#guard (pairsOf slicePool .other).contains (0, 0) && !(pairsOf slicePool .same).contains (0, 0)
#guard (pairsOf fieldPool .same).length == 7 && (pairsOf fieldPool .other).length == 42

/-- 検査の種類 -/
structure Variant where
  /-- 検査の名前に付ける語 -/
  label : String
  /-- 左の値の作り方 -/
  left : Make
  /-- 右の値の作り方 -/
  right : Make
  pick : Pick
  deriving Repr, BEq, Inhabited

/--
要素の型ごとの、検査の種類。

`string` の要素は、作り方の組で分ける。

- `same`: 左右を、別々に連結して作った、同じ内容の文字列にする
- `other`: 内容や長さの違う組と、空の並びどうし（文字列は連結で作る）
- `literal_concat`: 左をリテラル、右を連結の結果にした、同じ内容の組
- `literals`: 左右を、別の関数に書いた同じ内容のリテラルにした組
- `shared`: 左右を、同じ表のリテラルにした組（要素が同じ文字列の値を指す）
-/
def variants (e : Elem) : List Variant :=
  match e with
  | .text => [
      { label := "same", left := .concat, right := .concat, pick := .same },
      { label := "other", left := .concat, right := .concat, pick := .other },
      { label := "literal_concat", left := .plain, right := .concat, pick := .same },
      { label := "literals", left := .plain, right := .second, pick := .same },
      { label := "shared", left := .plain, right := .plain, pick := .same } ]
  | _ => [
      { label := "same", left := .plain, right := .plain, pick := .same },
      { label := "other", left := .plain, right := .plain, pick := .other } ]

/--
固定長の配列の、同じ内容どうしの比較を検査にするかどうか。

`ufloat` の配列は、検査にしない。
今のnativeは、`ufloat` の配列の比較で、配列の後ろの領域まで比べる。
比べる領域は、配列そのものではなく、配列を写した一時の領域になることがあり、その後ろに何が置かれているかは、プログラムからは決まらない。
同じ内容の配列どうしの結果が、後ろの領域の内容で変わるので、結果が合うことも合わないことも、検査として固定できない（単独の変数、仮引数、構造体のフィールドのどれに置いても同じである）。
内容の違う配列どうしの比較は、配列の中の違いで結果が決まるので、検査にする。
-/
def Elem.arraySame : Elem → Bool
  | .float .ufloat => false
  | _ => true

/-- スライスを作る関数の名前 -/
def seqName (e : Elem) (m : Make) : String := s!"seq_{tag e m}"

/-- 番号 `k` のスライスを作る関数（空のスライスへ、表の値を1つずつ `push` する） -/
def seqDecl (e : Elem) (m : Make) : String :=
  let src := source e m
  fnDecl s!"{e.name}[] {seqName e m}(int k)" (
    src.tables ++ [
      intTable "starts" (offsets slicePool),
      intTable "lens" (slicePool.map (·.length)),
      intTable "cells" (flatten slicePool),
      s!"{e.name}[] r = [];",
      "for (int i = 0; i < lens[k]; i++) {",
      "    int c = cells[starts[k] + i];",
      s!"    r.push({src.value "c"});",
      "}",
      "return r;" ])

/-- 固定長の配列を作る関数の名前 -/
def arrName (e : Elem) (m : Make) (n : Nat) : String := s!"arr{n}_{tag e m}"

/-- 番号の表から読んだ `n` 個の番号を、変数 `c0`、`c1`、… に入れる文 -/
def cellVars (n : Nat) : List String := (List.range n).map fun j => s!"int c{j} = cells[k * {n} + {j}];"

/-- 変数 `c0`、`c1`、… の指す値を並べた配列リテラル -/
def cellArray (src : Source) (n : Nat) : String :=
  "[" ++ ", ".intercalate ((List.range n).map fun j => src.value s!"c{j}") ++ "]"

/-- 番号 `k` の、長さ `n` の配列を作る関数（表の値を並べた配列リテラルで作る） -/
def arrDecl (e : Elem) (m : Make) (n : Nat) (pool : List (List Nat)) : String :=
  let src := source e m
  fnDecl s!"{e.name}[{n}] {arrName e m n}(int k)" (
    src.tables ++ [intTable "cells" (flatten pool)] ++ cellVars n ++ [
      s!"{e.name}[{n}] r = {cellArray src n};",
      "return r;" ])

/-- 配列をフィールドに持つ構造体の名前 -/
def holdTy (e : Elem) : String := s!"Hold_{e.name}"

/-- 配列をフィールドに持つ構造体（配列の前後に、同じ型のフィールドを置く） -/
def holdStruct (e : Elem) : String :=
  s!"struct {holdTy e} \{ {e.name} before; {e.name}[3] xs; {e.name} after; }"

/-- 配列をフィールドに持つ構造体を作る関数の名前 -/
def holdName (e : Elem) (m : Make) : String := s!"hold_{tag e m}"

/--
配列のフィールドが番号 `k` の値で、前後のフィールドが `side` で決まる値の構造体を作る関数。
`side` が `0` なら、前が番号4の値、後ろが番号5の値になり、`1` なら逆になる。
-/
def holdDecl (e : Elem) (m : Make) : String :=
  let src := source e m
  fnDecl s!"{holdTy e} {holdName e m}(int k, int side)" (
    src.tables ++ [intTable "cells" (flatten fieldPool)] ++ cellVars 3 ++ [
      "int cb = 4 + side;",
      "int ca = 5 - side;",
      s!"{holdTy e} h = {holdTy e}\{before: {src.value "cb"}, xs: {cellArray src 3}, after: {src.value "ca"}};",
      "return h;" ])

/-- スライスを仮引数で受け取って比べる関数の名前 -/
def sliceFn (e : Elem) (rel : Rel) : String := s!"slice_{rel.name}_{e.name}"

/-- スライスを仮引数で受け取って比べる関数 -/
def sliceFnDecl (e : Elem) (rel : Rel) : String :=
  s!"bool {sliceFn e rel}({e.name}[] a, {e.name}[] b) \{ return a {rel.symbol} b; }"

/-- 固定長の配列を仮引数で受け取って比べる関数の名前 -/
def arrayFn (e : Elem) (rel : Rel) (n : Nat) : String := s!"array{n}_{rel.name}_{e.name}"

/-- 固定長の配列を仮引数で受け取って比べる関数 -/
def arrayFnDecl (e : Elem) (rel : Rel) (n : Nat) : String :=
  s!"bool {arrayFn e rel n}({e.name}[{n}] a, {e.name}[{n}] b) \{ return a {rel.symbol} b; }"

/-- 構造体を仮引数で受け取って、配列のフィールドどうしを比べる関数の名前 -/
def fieldFn (e : Elem) (rel : Rel) : String := s!"field_{rel.name}_{e.name}"

/-- 構造体を仮引数で受け取って、配列のフィールドどうしを比べる関数 -/
def fieldFnDecl (e : Elem) (rel : Rel) : String :=
  s!"bool {fieldFn e rel}({holdTy e} p, {holdTy e} q) \{ return p.xs {rel.symbol} q.xs; }"

/-- 2つの式の値を、空白で区切って1行に出力する文 -/
def printTwo (a b : String) : String := "println(\"{" ++ a ++ "} {" ++ b ++ "}\");"

#guard printTwo "f(x, y)" "x == y" == "println(\"{f(x, y)} {x == y}\");"

/-- 番号の組ごとの期待（`pool` の番号の並びを値にして、比較の結果を求める） -/
def expectPairs (e : Elem) (rel : Rel) (pool : List (List Nat)) (ps : List (Nat × Nat)) : List Line :=
  ps.map fun (i, j) =>
    let xs := e.values (pool.getD i [])
    let ys := e.values (pool.getD j [])
    resultLine (rel.eval e xs ys) 2 (explain e rel xs ys)

/-- スライスどうしを比べる検査 -/
def sliceCase (e : Elem) (rel : Rel) (v : Variant) : ExecCase :=
  let ps := pairsOf slicePool v.pick
  { name := s!"slice_{rel.name}_{e.name}_{v.label}"
    decls := e.decls ++ dedup [seqDecl e v.left, seqDecl e v.right] ++ [sliceFnDecl e rel]
    body := [
      intTable "ls" (ps.map (·.1)),
      intTable "rs" (ps.map (·.2)),
      s!"for (int p = 0; p < {ps.length}; p++) \{",
      s!"    {e.name}[] x = {seqName e v.left}(ls[p]);",
      s!"    {e.name}[] y = {seqName e v.right}(rs[p]);",
      s!"    {printTwo s!"{sliceFn e rel}(x, y)" s!"x {rel.symbol} y"}",
      "}" ]
    expect := expectPairs e rel slicePool ps }

/-- 検査の一部分（宣言、本体の文、期待する行） -/
structure Part where
  decls : List String
  body : List String
  expect : List Line
  deriving Inhabited

/-- 固定長の配列どうしを比べる検査（長さごとに、値の集まりを回す） -/
def arrayCase (e : Elem) (rel : Rel) (v : Variant) : ExecCase :=
  let parts : List Part := arrayPools.map fun (n, pool) =>
    let ps := pairsOf pool v.pick
    let body := [
      intTable s!"ls{n}" (ps.map (·.1)),
      intTable s!"rs{n}" (ps.map (·.2)),
      s!"for (int p{n} = 0; p{n} < {ps.length}; p{n}++) \{",
      s!"    {e.name}[{n}] x{n} = {arrName e v.left n}(ls{n}[p{n}]);",
      s!"    {e.name}[{n}] y{n} = {arrName e v.right n}(rs{n}[p{n}]);",
      s!"    {printTwo s!"{arrayFn e rel n}(x{n}, y{n})" s!"x{n} {rel.symbol} y{n}"}",
      "}" ]
    { decls := dedup [arrDecl e v.left n pool, arrDecl e v.right n pool] ++ [arrayFnDecl e rel n]
      body
      expect := expectPairs e rel pool ps }
  { name := s!"array_{rel.name}_{e.name}_{v.label}"
    decls := e.decls ++ parts.flatMap (·.decls)
    body := parts.flatMap (·.body)
    expect := parts.flatMap (·.expect) }

/-- 構造体のフィールドに置いた固定長の配列どうしを比べる検査（配列の前後のフィールドは、左右で違う値にする） -/
def fieldCase (e : Elem) (rel : Rel) (v : Variant) : ExecCase :=
  let ps := pairsOf fieldPool v.pick
  { name := s!"field_{rel.name}_{e.name}_{v.label}"
    decls := e.decls ++ [holdStruct e] ++ dedup [holdDecl e v.left, holdDecl e v.right] ++ [fieldFnDecl e rel]
    body := [
      intTable "ls" (ps.map (·.1)),
      intTable "rs" (ps.map (·.2)),
      s!"for (int p = 0; p < {ps.length}; p++) \{",
      s!"    {holdTy e} h = {holdName e v.left}(ls[p], 0);",
      s!"    {holdTy e} g = {holdName e v.right}(rs[p], 1);",
      s!"    {printTwo s!"{fieldFn e rel}(h, g)" s!"h.xs {rel.symbol} g.xs"}",
      "}" ]
    expect := expectPairs e rel fieldPool ps }

/-- スライスの検査（要素の型ごとに、演算子と検査の種類の全ての組） -/
def sliceCases (e : Elem) : List ExecCase :=
  Rel.all.flatMap fun rel => (variants e).map (sliceCase e rel)

/-- 固定長の配列の検査 -/
def arrayCases (e : Elem) : List ExecCase :=
  Rel.all.flatMap fun rel =>
    ((variants e).filter fun v => v.pick != .same || e.arraySame).map (arrayCase e rel)

/-- 構造体のフィールドに置いた配列の検査（`string` は、連結で作った文字列だけを使う） -/
def fieldCases (e : Elem) : List ExecCase :=
  Rel.all.flatMap fun rel =>
    (((variants e).take 2).filter fun v => v.pick != .same || e.arraySame).map (fieldCase e rel)

-- 生成する関数の形
#guard seqDecl (.int .int) .plain == "\n".intercalate [
  "int[] seq_int(int k) {",
  "    int[6] atoms = [0, 1, 2147483647, -2147483648, 16777217, -1];",
  "    int[11] starts = [0, 0, 1, 2, 5, 8, 11, 14, 16, 20, 25];",
  "    int[11] lens = [0, 1, 1, 3, 3, 3, 3, 2, 4, 5, 3];",
  "    int[28] cells = [0, 1, 0, 1, 2, 3, 1, 2, 0, 3, 2, 0, 1, 3, 0, 1, 0, 1, 2, 0, 4, 5, 4, 5, 4, 1, 2, 0];",
  "    int[] r = [];",
  "    for (int i = 0; i < lens[k]; i++) {",
  "        int c = cells[starts[k] + i];",
  "        r.push(atoms[c]);",
  "    }",
  "    return r;",
  "}" ]
#guard arrDecl .text .concat 1 [[0], [1], [4]] == "\n".intercalate [
  "string[1] arr1_string_concat(int k) {",
  "    string[6] heads = [\"a\", \"c\", \"\", \"ab\", \"あ\", \"a\"];",
  "    string[6] tails = [\"b\", \"d\", \"\", \"c\", \"い\", \"B\"];",
  "    int[3] cells = [0, 1, 4];",
  "    int c0 = cells[k * 1 + 0];",
  "    string[1] r = [heads[c0] + tails[c0]];",
  "    return r;",
  "}" ]
#guard holdStruct (.float .ufloat) == "struct Hold_ufloat { ufloat before; ufloat[3] xs; ufloat after; }"
#guard holdDecl (.float .ufloat) .plain == "\n".intercalate [
  "Hold_ufloat hold_ufloat(int k, int side) {",
  "    uint[6] atoms = [0, 1069547520, 1075838976, 1210056704, 1048576000, 1149239296];",
  "    int[21] cells = [0, 1, 2, 3, 1, 2, 0, 3, 2, 0, 1, 3, 1, 2, 0, 4, 5, 4, 5, 4, 5];",
  "    int c0 = cells[k * 3 + 0];",
  "    int c1 = cells[k * 3 + 1];",
  "    int c2 = cells[k * 3 + 2];",
  "    int cb = 4 + side;",
  "    int ca = 5 - side;",
  "    Hold_ufloat h = Hold_ufloat{before: ufloat_of_bits(atoms[cb]), xs: [ufloat_of_bits(atoms[c0]), ufloat_of_bits(atoms[c1]), ufloat_of_bits(atoms[c2])], after: ufloat_of_bits(atoms[ca])};",
  "    return h;",
  "}" ]
#guard sliceFnDecl (.int .long) .ne == "bool slice_ne_long(long[] a, long[] b) { return a != b; }"
#guard arrayFnDecl .bool .eq 9 == "bool array9_eq_bool(bool[9] a, bool[9] b) { return a == b; }"
#guard fieldFnDecl .text .eq == "bool field_eq_string(Hold_string p, Hold_string q) { return p.xs == q.xs; }"
-- スライスの検査の形
#guard (sliceCase (.int .int) .eq { label := "same", left := .plain, right := .plain, pick := .same }).body == [
  "int[10] ls = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];",
  "int[10] rs = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];",
  "for (int p = 0; p < 10; p++) {",
  "    int[] x = seq_int(ls[p]);",
  "    int[] y = seq_int(rs[p]);",
  "    println(\"{slice_eq_int(x, y)} {x == y}\");",
  "}" ]
-- 同じ番号の並びどうしは、`==` が真で、`!=` が偽になる
#guard Elem.all.all fun e => (variants e).all fun v => v.pick != .same ||
  ((sliceCase e .eq v).expect.all (·.text == "true true") && (sliceCase e .ne v).expect.all (·.text == "false false") &&
   (arrayCase e .eq v).expect.all (·.text == "true true") && (fieldCase e .ne v).expect.all (·.text == "false false"))
-- それ以外の組は、`string` と構造体と整数と浮動小数では、空の並びどうしだけが等しい（`bool` は値が2つなので、別の番号の並びが同じ内容になることがある）
#guard Elem.all.all fun e => e == .bool ||
  (((sliceCase e .eq { label := "other", left := .plain, right := .plain, pick := .other }).expect.filter (·.text == "true true")).length == 1 &&
   (arrayCase e .eq { label := "other", left := .plain, right := .plain, pick := .other }).expect.all (·.text == "false false"))
#guard ((sliceCase .bool .eq { label := "other", left := .plain, right := .plain, pick := .other }).expect.filter (·.text == "true true")).length > 1
-- 行の数
#guard (sliceCase (.int .int) .eq { label := "other", left := .plain, right := .plain, pick := .other }).expect.length == 111
#guard (arrayCase (.int .int) .eq { label := "same", left := .plain, right := .plain, pick := .same }).expect.length == 3 + 7 + 4
#guard (arrayCase (.int .int) .eq { label := "other", left := .plain, right := .plain, pick := .other }).expect.length == 6 + 42 + 12
-- 検査の数
#guard (sliceCases (.int .int)).length == 4 && (sliceCases .text).length == 10
#guard (arrayCases (.int .int)).length == 4 && (arrayCases .text).length == 10 && (arrayCases (.float .ufloat)).length == 2
#guard (fieldCases (.int .int)).length == 4 && (fieldCases .text).length == 4 && (fieldCases (.float .ufloat)).length == 2

end CmVerify.Items.Cm.Op13
