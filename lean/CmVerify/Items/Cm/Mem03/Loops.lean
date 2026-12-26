import CmVerify.Items.Cm.Mem03.Pointers

/-!
# CM-MEM-03 の、ループの変数の添字と、届きにくい大きい値

- `loop_<整数>`: ループの変数の型を `T` にして、`T` の最大値の近くまで数えながら、配列を読み書きする
  - 前へ数えるループ、後ろへ数えるループ、符号付きの型の負の値から数えるループを使う
  - `-O3` では、ループの変数が64ビットへ広げられて、アドレスを進める形に変わるので、1回ずつの添字とは別に確かめる
- `reach_<要素>_<整数>`: 32ビット以上の型の、配列に収まらない大きい値と小さい値で、実際に読み書きする
  - 配列の先頭から、大きい値 `K` だけ先のポインタ `far` を作り、`*(far - n)`（`n` が `K` に近い値）や、`far[n]`（`n` が `-K` に近い値）で、配列の中へ戻る
  - 1バイトの要素では、配列の先頭から `K` だけ手前のポインタ `near` も作り、`near[n]`（`n` が `K` に近い値）で、配列の中へ戻る

`near` のアドレスは、配列のアドレスから `K` バイトを引いた値なので、配列のアドレスが `K` より小さいと、0より小さくなる。
`K` は `2^32` 以下で、macOS（arm64とx86-64）とLinuxの64ビットのプログラムのローカル変数のアドレスは、どれも `2^32` より大きいので、アドレスは64ビットに収まる。
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Index (IndexTy)
open CmVerify.Spec.Decay (Pointer elemAddr)

/-! ## ループの変数 -/

/-- ループの上限（この値の手前まで数える） -/
def loopLimit : IndexTy → Nat
  | .tiny => 127
  | .utiny => 255
  | .short => 32767
  | .ushort => 65535
  | _ => 70000

/-- 配列の長さ -/
def loopLen (t : IndexTy) : Nat := if t.width == 8 then 256 else longLen

/-- 負の値から数えるループの、始まりの値の絶対値 -/
def loopBelow : IndexTy → Nat
  | .tiny => 128
  | .short => 32768
  | _ => 35000

/-- ループの検査の、位置 `k` の要素の値 -/
def loopValue (k : Nat) : Nat := k * 7 + 3

/-- 位置 `start` から `stop` の手前までの、要素の値の合計 -/
def loopSum (start stop : Nat) : Nat := (List.range (stop - start)).foldl (fun total k => total + loopValue (start + k)) 0

#guard loopSum 0 3 == 3 + 10 + 17 && loopSum 2 4 == 17 + 24

/-- ループの変数を添字にする検査 -/
def loopCase (t : IndexTy) : ExecCase :=
  let n := loopLen t
  let limit := loopLimit t
  let below := loopBelow t
  let half := n / 2
  let total := loopSum 0 limit
  { name := s!"loop_{t.name}"
    body := [
      s!"static long[{n}] a;",
      s!"for (int w = 0; w < {n}; w++) \{ a[w] = (w as long) * 7 + 3; }",
      "long* p = &a[0];",
      "long up = 0;",
      s!"for ({t.name} i = 0; i < {limit}; i++) \{ up += a[i]; }",
      "long down = 0;",
      s!"{t.name} j = {limit};",
      "while (j > 0) { j--; down += a[j]; }",
      "long through = 0;",
      s!"for ({t.name} k = 0; k < {limit}; k++) \{ through += p[k]; }",
      "long ahead = 0;",
      s!"for ({t.name} m = 0; m < {limit}; m++) \{ ahead += *(p + m); }",
      s!"long* last = &a[{n - 1}];",
      "long behind = 0;",
      s!"for ({t.name} b = 0; b < {limit}; b++) \{ behind += *(last - b); }",
      printAll ["up", "down", "through", "ahead", "behind"] ] ++
      (if t.signed then [
        s!"long* mid = &a[{half}];",
        "long low = 0;",
        s!"for ({t.name} q = -{below}; q < 0; q++) \{ low += mid[q]; }",
        printAll ["low"] ] else []) ++ [
      s!"for ({t.name} r = 0; r < {limit}; r++) \{ a[r] = a[r] * 2 + 1; }",
      s!"for ({t.name} s = 0; s < {limit}; s++) \{ p[s] += 5; }",
      "long wrong = 0;" ] ++
      loop "c" n [
        "long want = (c as long) * 7 + 3;",
        s!"if (c < {limit}) \{ want = want * 2 + 6; }",
        "if (a[c] != want) { wrong++; }" ] ++ [printAll ["wrong"]]
    expect := [
      Line.exact s!"{total} {total} {total} {total} {loopSum (n - limit) n}"
        s!"{t.name} のループの変数の添字で読んだ合計（前へ、後ろへ、p[k]、*(p + m)、*(last - b)）" ] ++
      (if t.signed then [Line.exact s!"{loopSum (half - below) half}" s!"{t.name} の -{below} から数えた合計"] else []) ++
      [Line.exact "0" "書き込みの後の、値の違う要素の数"] }

/-! ## 届きにくい大きい値 -/

/-- `far` の位置（配列の先頭からの要素の数）と、そこから手前へ戻る量（`*(far - n)` の `n`） -/
def reachBack (t : IndexTy) : List (Int × List Int) :=
  match t with
  | .int => [(2147483647, [2147483647, 2147483600, 2147483400])]
  | .uint => [(4294967295, [4294967295, 4294967290, 4294967096]), (2147483700, [2147483648, 2147483647, 2147483500])]
  | .long | .ulong | .isize | .usize =>
    [(4294967400, [4294967301, 4294967296, 4294967295]), (100000000000000000, [100000000000000000, 99999999999999800])]
  | _ => []

/-- `far` の位置と、`far[n]` の `n`（符号付きの型の、小さい値） -/
def reachBelow (t : IndexTy) : List (Int × List Int) :=
  match t with
  | .int => [(2147483648, [-2147483648, -2147483600, -2147483400])]
  | .long | .isize => [(4294967296, [-4294967296, -4294967291, -4294967100]), (100000000000000000, [-100000000000000000, -99999999999999800])]
  | _ => []

/-- `near` の位置（配列の先頭より手前の要素の数）と、`near[n]` の `n`（1バイトの要素だけで使う） -/
def reachAbove (t : IndexTy) : List (Int × List Int) :=
  match t with
  | .int => [(2147483348, [2147483348, 2147483647])]
  | .uint => [(4294966996, [4294966996, 4294967295]), (2147483600, [2147483647, 2147483648, 2147483800])]
  | .long | .ulong | .isize | .usize => [(4294967296, [4294967296, 4294967301, 4294967500])]
  | _ => []

/-- 配列の先頭の、アドレス `0` を先頭とする並びの中の位置（どの検査の `near` よりも、先頭から離れている） -/
def reachHead : Nat := 2 ^ 40

/-- 配列の先頭から `shift` 要素先のポインタを、`n` だけ動かした先の、長さ `len` の配列の中の位置 -/
def reachSpot (shift : Int) (backward : Bool) (n : Int) (len : Nat := 300) : Option Nat :=
  ((Index.plus (elemAddr reachHead) shift).bind fun p => if backward then Index.minus p n else Index.plus p n).bind fun q =>
    Index.position len (Index.gap q (elemAddr reachHead))

/-- 1つの起点と、そこから動かす量の並び -/
structure ReachGroup where
  /-- 起点の位置（配列の先頭からの要素の数。負の値は手前） -/
  shift : Int
  /-- `*(far - n)` の形で戻るかどうか（偽なら `far[n]` の形で動かす） -/
  backward : Bool
  /-- 動かす量 -/
  values : List Int
  /-- 組の番号（変数の名前に使う） -/
  index : Nat := 0
  /-- 書き込みに使う番号の、始まりの値 -/
  start : Nat := 0
  deriving Inhabited

/-- 要素の型 `e` と整数の型 `t` の検査に使う、起点と量の並び（番号は、並びの全体を通して順に付ける） -/
def reachGroups (e : Elem) (t : IndexTy) : List ReachGroup :=
  let back := (reachBack t).map fun (shift, ns) => { shift, backward := true, values := ns : ReachGroup }
  let below := (reachBelow t).map fun (shift, ns) => { shift, backward := false, values := ns : ReachGroup }
  let above := if e.size == 1 then (reachAbove t).map fun (shift, ns) => { shift := -shift, backward := false, values := ns : ReachGroup }
    else []
  (back ++ below ++ above).foldl (fun acc g =>
    let start := match acc.getLast? with
      | some last => last.start + last.values.length
      | none => 0
    acc ++ [{ g with index := acc.length, start }]) []

/-- 届きにくい大きい値で読み書きする検査 -/
def reachCase (e : Elem) (t : IndexTy) : ExecCase :=
  let groups := reachGroups e t
  let source := cells 300
  let forms := fun (backward : Bool) (far n : String) =>
    if backward then [s!"*({far} - {n})"] else [s!"{far}[{n}]", s!"*({far} + {n})", s!"*({n} + {far})"]
  let after := groups.foldlM (fun cells g =>
    g.values.zipIdx.foldlM (fun cells (n, i) =>
      (reachSpot g.shift g.backward n).bind fun (at_ : Nat) =>
        Index.writeArray cells (at_ : Int) (.num (fresh (g.start + i)))) cells) source
  { name := s!"reach_{e.tag}_{t.name}"
    decls := e.writeDecls ++ [e.showDecl]
    body := [s!"{e.ty}[300] a;"] ++ fill e "a" 300 ++
      (groups.flatMap fun g =>
        let far := s!"far{g.index}"
        let n := s!"n{g.index}"
        [s!"long shift{g.index} = {g.shift};", s!"{e.ty}* {far} = &a[0] + shift{g.index};"] ++
        eachValue t n g.values ((forms g.backward far n).map e.showStmt)) ++
      (groups.flatMap fun g =>
        let m := s!"m{g.index}"
        let target := if g.backward then s!"*(far{g.index} - {m})" else s!"far{g.index}[{m}]"
        eachValue t m g.values [s!"{target} = {e.gen s!"{fresh g.start} + {m}i"};"]) ++
      scan e "a" 300 ++ [printLine "end"]
    expect :=
      (groups.flatMap fun g => g.values.flatMap fun n =>
        (forms g.backward "far" "n").map fun form =>
          cellLine e ((reachSpot g.shift g.backward n).bind (source[·]?))
            s!"far = &a[0] + ({g.shift})、{t.name} の n = {n} のときの {form}") ++
      putLines e source after s!"{t.name} の大きい値による書き込み" ++ [Line.exact "end" "最後の行"] }

-- 使う値は、型の範囲に入り、動かした先が配列の中になる
#guard IndexTy.all.all fun t =>
  ((reachBack t).all fun (shift, ns) => ns.all fun n => t.holds n && (reachSpot shift true n).isSome) &&
  ((reachBelow t).all fun (shift, ns) => ns.all fun n => t.holds n && (reachSpot shift false n).isSome) &&
  ((reachAbove t).all fun (shift, ns) => ns.all fun n => t.holds n && shift ≤ 2 ^ 32 && (reachSpot (-shift) false n).isSome)
-- 32ビットの型の最大値と最小値を使っている
#guard (reachBack .uint).any (fun (_, ns) => ns.contains 4294967295) && (reachBelow .int).any (fun (_, ns) => ns.contains (-2147483648))

/-- 32ビット以上の型 -/
def bigTypes : List IndexTy := IndexTy.all.filter (·.width ≥ 32)

/-- ループの変数の検査 -/
def loopCases : List ExecCase := IndexTy.all.map loopCase

/-- 届きにくい大きい値の検査 -/
def reachCases : List ExecCase := (elemIndexPairs Elem.all bigTypes).map fun (e, t) => reachCase e t

end CmVerify.Items.Cm.Mem03
