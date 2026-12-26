import CmVerify.Items.Cm.Mem10.Kinds

/-!
# CM-MEM-10 の、ユニオンごとの検査

1つのユニオンから、次の検査を作る（Cmの文と期待する行の両方を、同じ番号の並びから作る）。

- 大きさと間隔（`layout_`。今の `cm` が大きさの値だけを誤るユニオンでは、大きさの値を `size_` に分ける）、タグとペイロードの位置のバイト（`bytes_`）
- 格納と取り出し（`value_`）、リテラルからの格納（`literal_`）、同じ変数への入れ直し（`reuse_`）
- 固定長配列（`array_`）、スライス（`slice_`）、構造体のフィールド（`field_`）、グローバル変数と `static` 変数（`global_`）
- 仮引数、戻り値、ポインタ越しの書き込み（`call_`）、固定長配列を値で受け取る関数と返す関数（`pass_`）

`pass_` のほかの検査では、固定長配列の要素を続けて読む関数は、先頭の要素へのポインタを受け取る。
-/

namespace CmVerify.Items.Cm.Mem10

open CmVerify.Gen
open CmVerify.Spec

namespace Union

/-- `value_` と `reuse_` で使う番号の数（全ての変種で、値の番号 `0` から `rounds - 1` を通す） -/
def span (u : Union) : Nat := max 12 (u.rounds * u.arms.length)

/-- 値を文字列にする式 -/
def view (u : Union) (x : String) : String := s!"show_{u.tag}({x})"

/-- 番号から値を作る式 -/
def gen (u : Union) (k : String) : String := s!"gen_{u.tag}({k})"

/-- `match` の型パターンで値を文字列にする関数の宣言（型パターンに書けない変種は、`_` のアームで `show_…` を呼ぶ） -/
def pickDecl (u : Union) : String :=
  let able := u.arms.filterMap fun a => a.bind fun q => if q.pattern then some q else none
  func s!"string pick_{u.tag}({u.name} v)"
    (["match (v) {"] ++ able.map (fun q => s!"    {q.ty} x => \{ return \"{q.tag}:\" + show_{q.tag}(x); }") ++
      (if able.length < u.arms.length then [s!"    _ => \{ return {u.view "v"}; }"] else []) ++ ["}", "return \"?\";"])

/-- 番号 `k` の値を、リテラルから作って `target` へ入れる文（`id` は、途中の変数の名前に使う） -/
def put (u : Union) (target : String) (k id : Nat) : List String :=
  let (i, j) := u.pick k
  match u.arm i with
  | some q =>
    if q.direct then [s!"{target} = {q.lit j} as {u.name};"]
    else [s!"{q.ty} p{id} = {q.lit j};", s!"{target} = p{id} as {u.name};"]
  | none => [s!"{target} = null as {u.name};"]

/-- 値の並びを、角括弧で囲んだ `gen_…` の呼び出しにする -/
def genList (u : Union) (ks : List Nat) : String := "[" ++ ", ".intercalate (ks.map fun k => u.gen (toString k)) ++ "]"

/-- 並びの全ての値の、1行の表記 -/
def line (u : Union) (ks : List Nat) : String := String.join (ks.map fun k => u.shown k ++ ";")

/-- 先頭の要素へのポインタから、`n` 個の要素を1行の文字列にする関数の宣言 -/
def rowDecl (u : Union) : String :=
  func s!"string row_{u.tag}({u.name}* p, int n)" ["string s = \"\";", s!"for (int i = 0; i < n; i++) \{ s = s + {u.view "*(p + i)"} + \";\"; }", "return s;"]

/-- スライスの全ての要素を1行の文字列にする関数の宣言 -/
def allDecl (u : Union) : String :=
  func s!"string all_{u.tag}({u.name}[] xs)" ["string s = \"\";", s!"for (int i = 0; i < xs.len(); i++) \{ s = s + {u.view "xs[i]"} + \";\"; }", "return s;"]

/-- 検査を作る（宣言は、値を作って出力するのに要るものを足す） -/
def test (u : Union) (stem : String) (decls body lines : List String) : ExecCase :=
  { name := s!"{stem}_{u.tag}", decls := u.kind.base ++ decls, body, expect := lines.map (Line.exact ·) }

/-- ユニオンのフィールドの前後に、大きさの違うフィールドを置いた構造体（後ろの `long` は、ユニオンより大きいアライメントを持つ） -/
def holdDecl (u : Union) : String := s!"struct Hold_{u.tag} \{ tiny a; {u.name} e; short b; {u.name} f; long c; }"

/-- その構造体のフィールドの型 -/
def holdFields (u : Union) : List Layout.Ty := [.prim .tiny, u.lay, .prim .short, u.lay, .prim .long]

/-- `__sizeof__` の値だけの検査 -/
def sizeCase (u : Union) : ExecCase :=
  let s := (Layout.sizeOf u.lay).getD 0
  u.test "size" [u.holdDecl] [out s!"\"{hole s!"__sizeof__({u.name})"} {hole s!"__sizeof__({u.name}[4])"} {hole s!"__sizeof__(Hold_{u.tag})"}\""]
    [s!"{s} {4 * s} {(Layout.sizeOf (.struct u.holdFields)).getD 0}"]

/-- 大きさ、アライメント、配列とスライスの要素の間隔、ポインタの進む量、フィールドの位置（`withSize` が偽なら、大きさの値は `sizeCase` に任せる） -/
def layoutCase (u : Union) (withSize : Bool) : ExecCase :=
  let (n, h) := (u.name, s!"Hold_{u.tag}")
  let diff (a b : String) := s!"({a}) as long - ({b}) as long"
  let gaps := [(diff "&arr[1]" "&arr[0]", 1), (diff "&arr[3]" "&arr[0]", 3), (diff "p + 2" "p", 2), (diff "&xs[2]" "&xs[1]", 1)]
  let setup := [s!"{n}[4] arr = {u.genList [0, 1, 2, 3]};", s!"{n}* p = &arr[0];", s!"{n}[] xs = {u.genList [0, 1, 2]};"]
  let align := (Layout.alignOf u.lay).getD 0
  match Layout.sizeOf u.lay, Layout.offsets u.holdFields, Layout.sizeOf (.struct u.holdFields) with
  | some s, some os, some hs =>
    u.test "layout" [u.holdDecl]
      (setup ++ [s!"{h}[2] hs = [{h}\{a: (1 as tiny), e: {u.gen "0"}, b: (2 as short), f: {u.gen "1"}, c: 3}, {h}\{a: (4 as tiny), e: {u.gen "2"}, b: (5 as short), f: {u.gen "3"}, c: 6}];",
          out (if withSize then s!"\"{hole s!"__sizeof__({n})"} {hole s!"__alignof__({n})"} {hole s!"__sizeof__({n}[4])"} {hole s!"__sizeof__({h})"}\"" else s!"\"{hole s!"__alignof__({n})"}\"")] ++
        gaps.map (fun (d, _) => out s!"\"{hole d}\"") ++
        [out ("\"" ++ " ".intercalate (["e", "b", "f", "c"].map fun f => hole (diff s!"&hs[0].{f}" "&hs[0]")) ++ " " ++ hole (diff "&hs[1]" "&hs[0]") ++ "\"")])
      ((if withSize then s!"{s} {align} {4 * s} {hs}" else toString align) :: gaps.map (fun (_, k) => toString (k * s)) ++
        [" ".intercalate ((os.drop 1).map toString) ++ s!" {hs}"])
  | _, _, _ =>
    -- 大きさを規定しないユニオンでは、大きさの値を出力せずに、間隔が `__sizeof__` と同じことだけを確かめる
    u.test "layout" [] (setup ++ [out s!"\"{hole s!"__alignof__({n})"}\""] ++
        gaps.map fun (d, k) => out s!"\"{hole s!"({d}) == (__sizeof__({n}) as long) * ({k} as long)"}\"")
      (toString align :: gaps.map fun _ => "true")

/-- バイトの並びを読む関数の宣言 -/
def peekDecl : String :=
  func "string peek(utiny* p, int at, int n)" ["string s = \"@{at}:\";", "for (int i = 0; i < n; i++) { utiny b = *(p + (at + i)); s = s + \" {b}\"; }", "return s;"]

/-- 値のバイトの並びのうち、文書から決まる範囲を読む行 -/
def imageLines (im : Layout.Enum.Image) : List String := (Layout.Enum.runs im).map fun (at', n) =>
  s!"@{at'}:" ++ String.join (((im.drop at').take n).map fun b => s!" {b.getD 0}")

/-- 値を置いた領域のうち、文書から決まるバイト（タグ、ペイロード）を読む検査（バイトの並びが文書から決まらない値では、タグだけを読む） -/
def bytesCase (u : Union) : ExecCase :=
  let n := u.arms.length
  let ks := List.range (if n > 6 then n else 3 * n)
  let rows := ks.map fun k => (k, (u.kind.image k).getD (Layout.Enum.bytes Layout.tagSize (u.pick k).1))
  u.test "bytes" [peekDecl]
    (rows.flatMap fun (k, im) => [s!"{u.name} e{k} = {u.gen (toString k)};", s!"utiny* p{k} = (&e{k}) as utiny*;"] ++
      (Layout.Enum.runs im).map fun (at', n) => out s!"peek(p{k}, {at'}, {n})")
    (rows.flatMap fun (_, im) => imageLines im)

/-- 値を入れて戻り値で返し、仮引数で受けて、`is` と `as` の組と、`match` の型パターンで取り出す -/
def valueCase (u : Union) : ExecCase :=
  u.test "value" [u.pickDecl]
    [s!"for (int k = 0; k < {u.span}; k++) \{ {u.name} e = {u.gen "k"}; println({u.view "e"} + \" \" + pick_{u.tag}(e)); }"]
    ((List.range u.span).map fun k => s!"{u.shown k} {u.shown k}")

/-- リテラルから作った値（全ての変種で、値の番号 `0` と `3`） -/
def literalCase (u : Union) : ExecCase :=
  let n := u.arms.length
  let ks := (List.range n) ++ (List.range n).map (· + 3 * n)
  u.test "literal" [] (ks.zipIdx.flatMap fun (k, i) => u.put s!"{u.name} e{i}" k i ++ [out (u.view s!"e{i}")]) (ks.map u.shown)

/-- 大きい変種から順に並べた変種の番号と、その逆の順（大きさは、配置の定義から求める） -/
def bySize (u : Union) : List Nat :=
  let size (i : Nat) := ((u.arm i).map fun q => (Layout.sizeOf q.lay).getD 1000).getD 0
  let down := (List.range u.arms.length).mergeSort fun a b => size a ≥ size b
  down ++ down.reverse

/-- 同じ変数へ、大きさの違う変種を入れ直す（途中で読む形と、続けて入れる形。途中で写した値は、後の入れ直しで変わらない） -/
def reuseCase (u : Union) : ExecCase :=
  let n := u.arms.length
  let order := u.bySize.zipIdx.map fun (i, s) => i + n * (s % 6)
  let short := (u.bySize.take n).take 4
  u.test "reuse" []
    ([s!"{u.name} e = {u.gen "1"};", out (u.view "e")] ++ order.zipIdx.flatMap (fun (k, i) => u.put "e" k i ++ [out (u.view "e")]) ++
      [s!"{u.name} kept = e;", s!"{u.name} f = {u.gen "0"};"] ++ short.zipIdx.flatMap (fun (i, s) => [s!"f = {u.gen (toString (i + n))};"] ++ u.put "f" ((i + 1) % n + 2 * n) (100 + s)) ++
      [out (u.view "f"), s!"for (int k = {u.span - 1}; k > 0; k = k - 2) \{ e = {u.gen "k"}; println({u.view "e"}); }", out (u.view "kept")])
    ([u.shown 1] ++ order.map u.shown ++ [u.shown (((short.getLast?.getD 0) + 1) % n + 2 * n)] ++
      (List.range (u.span / 2)).map (fun i => u.shown (u.span - 1 - 2 * i)) ++ [u.shown (order.getLast?.getD 1)])

/-- 固定長配列の要素への書き込みが、隣の要素を変えない -/
def arrayCase (u : Union) : ExecCase :=
  let start := [0, 1, 2, 3, 4]
  let states := [2, 0, 3, 1, 4].foldl (fun acc i => acc ++ [((acc.getLast?.getD start).set i (3 * i + 5))]) [start]
  let last := (states.getLast?.getD start).set 1 7
  let row (a : String) := out s!"row_{u.tag}(&{a}[0], 5)"
  u.test "array" [u.rowDecl]
    ([s!"{u.name}[5] arr = {u.genList start};", row "arr",
      s!"for (int s = 0; s < 5; s++) \{ int i = (s * 3 + 2) % 5; arr[i] = {u.gen "3 * i + 5"}; println(row_{u.tag}(&arr[0], 5)); }"] ++
      u.put "arr[1]" 7 0 ++ [row "arr", s!"{u.name}[5] copy = arr;"] ++ u.put "copy[3]" 6 1 ++
      [row "copy", s!"for ({u.name} x in arr) \{ println({u.view "x"}); }"])
    (states.map u.line ++ [u.line last, u.line (last.set 3 6)] ++ last.map u.shown)

/-- スライスの要素への書き込み、`pop`、途中の要素の削除が、他の要素を変えない -/
def sliceCase (u : Union) : ExecCase :=
  let start := [0, 1, 2]
  let grown := start ++ (List.range 7).map (· + 3)
  let after := (grown.set 4 11).set 5 7
  u.test "slice" [u.allDecl]
    ([s!"{u.name}[] xs = {u.genList start};", out s!"all_{u.tag}(xs)",
      s!"for (int k = 3; k < 10; k++) \{ {u.name} v = {u.gen "k"}; xs.push(v); v = {u.gen "0"}; }", out s!"all_{u.tag}(xs)",
      "int at = 4;", s!"xs[at] = {u.gen "11"};"] ++ u.put "xs[5]" 7 0 ++
      [out s!"all_{u.tag}(xs)", s!"{u.name} last = xs.pop();", out (u.view "last"), "xs.remove(1);", s!"for ({u.name} x in xs) \{ println({u.view "x"}); }"])
    ([u.line start, u.line grown, u.line after, u.shown 9] ++ (after.dropLast.eraseIdx 1).map u.shown)

/-- 前後に他のフィールドを持つ構造体のフィールドと、その構造体の配列 -/
def fieldCase (u : Union) : ExecCase :=
  let t := u.tag
  let line (a b : Nat) (n : Nat) := s!"-{n + 5} {u.shown a} {n * 1000 + 300} {u.shown b} {-(n : Int) - 5000000001}"
  let mk (a b n : Nat) := s!"Hold_{t}\{a: (-{n + 5} as tiny), e: {u.gen (toString a)}, b: ({n * 1000 + 300} as short), f: {u.gen (toString b)}, c: -{n + 5000000001}}"
  u.test "field"
    [u.holdDecl, func s!"string hold_{t}(Hold_{t} h)" ["return \"{h.a} \" + " ++ u.view "h.e" ++ " + \" {h.b} \" + " ++ u.view "h.f" ++ " + \" {h.c}\";"]]
    ([s!"Hold_{t} h = {mk 0 1 0};", out s!"hold_{t}(h)",
      s!"for (int k = 2; k < 8; k++) \{ h.e = {u.gen "k"}; println(hold_{t}(h)); h.f = {u.gen "k + 3"}; println(hold_{t}(h)); }"] ++
      u.put "h.e" 6 0 ++ [out s!"hold_{t}(h)", s!"Hold_{t}[3] hs = [{mk 0 1 1}, {mk 2 3 2}, {mk 4 5 3}];",
        s!"hs[1].e = {u.gen "9"};", "int at = 1;", s!"hs[at].f = {u.gen "8"};", s!"for (int i = 0; i < 3; i++) \{ println(hold_{t}(hs[i])); }"])
    ([line 0 1 0] ++ (List.range 6).flatMap (fun i => [line (i + 2) (if i == 0 then 1 else i + 4) 0, line (i + 2) (i + 5) 0]) ++
      [line 6 10 0, line 0 1 1, line 9 8 2, line 4 5 3])

/-- グローバル変数と `static` 変数（関数の戻り値での初期化と、関数の中からの書き込み） -/
def globalCase (u : Union) : ExecCase :=
  let (n, t) := (u.arms.length, u.tag)
  let init (k : Nat) := u.gen (toString k)
  let k0 := n + (u.bySize.head?.getD 0)
  u.test "global"
    [s!"{u.name} one_{t} = {init k0};", s!"{u.name}[3] trio_{t} = [{init 0}, {init 1}, {init 2}];", s!"long tail_{t} = -5000000001;",
     func s!"void set_{t}(int i, int k)" [s!"one_{t} = {u.gen "k"};", s!"trio_{t}[i] = {u.gen "k + 1"};"],
     func s!"string seen_{t}()" [s!"return {u.view s!"one_{t}"} + \" \" + {u.view s!"trio_{t}[0]"} + \" \" + {u.view s!"trio_{t}[1]"} + \" \" + {u.view s!"trio_{t}[2]"} + \" \{tail_{t}}\";"],
     func s!"string turn_{t}(int k)" [s!"static {u.name} kept = {init (k0 + 1)};", s!"string s = {u.view "kept"};", s!"kept = {u.gen "k"};", "return s;"]]
    ([out s!"seen_{t}()", s!"for (int i = 0; i < 3; i++) \{ set_{t}(i, i * 4 + 3); println(seen_{t}()); }"] ++
      [5, 6, 7, 8].map fun k => out s!"turn_{t}({k})")
    ([(k0, [0, 1, 2]), (3, [4, 1, 2]), (7, [4, 8, 2]), (11, [4, 8, 12])].map (fun (o, ks) => " ".intercalate ((o :: ks).map u.shown) ++ " -5000000001") ++
      [k0 + 1, 5, 6, 7].map u.shown)

/-- 仮引数の書き換え、ポインタ越しの書き込み、他の引数と並べた受け渡し、三項演算子で選んだ値を返す関数 -/
def callCase (u : Union) : ExecCase :=
  let (t, n) := (u.tag, u.name)
  u.test "call"
    [func s!"void fill_{t}({n}* p, int k)" [s!"*p = {u.gen "k"};"],
     func s!"string change_{t}({n} v, int k)" [s!"string s = {u.view "v"};", s!"v = {u.gen "k"};", s!"return s + \">\" + {u.view "v"};"],
     func s!"{n} choose_{t}(tiny a, {n} x, long b, {n} y, bool first)" ["bool hit = first && b == 5000000001 && a == -3;", s!"{n} r = hit ? x : y;", "return r;"]]
    [s!"{n} e = {u.gen "0"};", out s!"change_{t}(e, 1)", out (u.view "e"), s!"fill_{t}(&e, 2);", out (u.view "e"),
      s!"{n}[3] arr = {u.genList [3, 4, 5]};", s!"fill_{t}(&arr[1], 7);", out s!"{u.view "arr[0]"} + {u.view "arr[1]"} + {u.view "arr[2]"}",
      out (u.view s!"choose_{t}(-3 as tiny, e, 5000000001, arr[2], true)"), out (u.view s!"choose_{t}(-3 as tiny, e, 5000000001, arr[2], false)")]
    [s!"{u.shown 0}>{u.shown 1}", u.shown 0, u.shown 2, u.shown 3 ++ u.shown 7 ++ u.shown 5, u.shown 2, u.shown 5]

/-- 固定長配列を返す関数、前後に他の引数を置いて値で受け取る関数、受け取った配列を書き換えて返す関数（呼び出した側の配列は変わらない） -/
def passCase (u : Union) : ExecCase :=
  let (t, n) := (u.tag, u.name)
  let three (a : String) := " + \";\" + ".intercalate ((List.range 3).map fun i => u.view s!"{a}[{i}]") ++ " + \";\""
  u.test "pass"
    [func s!"{n}[3] made_{t}(int k)" [s!"{n}[3] a = [{u.gen "k"}, {u.gen "k + 1"}, {u.gen "k + 2"}];", "return a;"],
     func s!"string told_{t}(tiny p, {n}[3] vs, long q)" [s!"string s = {three "vs"};", s!"vs[1] = {u.gen "9"};", "return \"{p} \" + s + " ++ u.view "vs[1]" ++ " + \" {q}\";"],
     func s!"{n}[3] swap_{t}({n}[3] vs, int at, {n} v)" ["vs[at] = v;", "return vs;"]]
    [s!"{n}[3] a = made_{t}(4);", out s!"told_{t}(-3 as tiny, a, -5000000001)", s!"{n}[3] b = swap_{t}(a, 2, {u.gen "8"});", out (three "b"), out (three "a"),
      out s!"told_{t}(-7 as tiny, made_{t}(1), 5000000001)"]
    [s!"-3 {u.line [4, 5, 6]}{u.shown 9} -5000000001", u.line [4, 5, 8], u.line [4, 5, 6], s!"-7 {u.line [1, 2, 3]}{u.shown 9} 5000000001"]

end Union

/-! ## ユニオンの一覧 -/

def bits8 : Union := { tag := "bits8", name := "Bits8", arms := [bool, tiny, char, utiny] }
def bits16 : Union := { tag := "bits16", name := "Bits16", arms := [short, ushort] }
def bits32 : Union := { tag := "bits32", name := "Bits32", arms := [int, uint, float, ufloat] }
def bits64 : Union := { tag := "bits64", name := "Bits64", arms := [long, ulong, double, udouble, isize, usize] }
/-- 1バイトから8バイトまでの、大きさの違う変種 -/
def ladder : Union := { tag := "ladder", name := "Ladder", arms := [tiny, long, short, double, int, none, text] }
/-- `null` が先頭の変種 -/
def refs : Union := { tag := "refs", name := "Refs", arms := [none, ref, text] }
def code : Union := { tag := "code", name := "Code", arms := [fnptr, cstr, short] }
/-- 8バイトに満たない構造体（3バイト、6バイト、8バイト） -/
def small : Union := { tag := "small", name := "Small", arms := [rgb, same "six" "Six" short 3, record "duo" "Duo" [(int, "a"), (tiny, "b")]] }
def s12 : Union := { tag := "s12", name := "Size12", arms := [tiny, trio] }
def s16 : Union := { tag := "s16", name := "Size16", arms := [pad, none, int] }
def s20 : Union := { tag := "s20", name := "Size20", arms := [short, same "five" "Five" int 5] }
/-- 大きさの違う変種を混ぜたユニオン（1バイト、24バイト、8バイト、12バイト、16バイト） -/
def mix : Union := { tag := "mix", name := "Mix", arms := [tiny, triple, none, long, trio, wide, bool] }
def s40 : Union := { tag := "s40", name := "Size40", arms := [mixed, utiny] }
def huge : Union := { tag := "huge", name := "Huge", arms := [int, record "block" "Block" [(array "cells" long 16, "cells"), (int, "n")]] }
/-- 大きさが4の倍数でない構造体（10バイトと13バイト） -/
def odd10 : Union := { tag := "odd10", name := "Odd10", arms := [tiny, same "ten" "Ten" short 5] }
def odd13 : Union := { tag := "odd13", name := "Odd13", arms := [record "raw" "Raw" [(array "raw13" tiny 13, "b")], long] }
def people : Union := { tag := "people", name := "People", arms := [text, named, int] }
def nest : Union := { tag := "nest", name := "Nest", arms := [record "tree" "Tree" [(tiny, "head"), (wide, "body"), (named, "tail"), (rgb, "color")], tiny] }
def pack : Union := { tag := "pack", name := "Pack", arms := [bundle, long] }
def ints : Union := { tag := "ints", name := "Ints", arms := [array "int3" int 3, long] }
/-- 構造体の配列と、2次元の配列の中に入る大きさの変種 -/
def trios : Union := { tag := "trios", name := "Trios", arms := [tiny, array "trio2" trio 2, wide] }
def longs : Union := { tag := "longs", name := "Longs", arms := [array "long4" long 4, short] }
def grids : Union := { tag := "grids", name := "Grids", arms := [int, array "grid" (array "short2" short 2) 3, none] }
def words : Union := { tag := "words", name := "Words", arms := [array "str3" text 3, text] }
def slices : Union := { tag := "slices", name := "Slices", arms := [slice "intlist" int, text, none] }
def wides : Union := { tag := "wides", name := "Wides", arms := [long, slice "widelist" wide] }
/-- ユニオンのフィールドを持つ構造体の変種 -/
def cell : Union := { tag := "cell", name := "Cell", rounds := 12, arms := [record "slot" "Slot" [(tiny, "a"), (s12.kind, "v"), (short, "b")], long] }
/-- 値だけのenumの変種（先頭に置く） -/
def toned : Union := { tag := "toned", name := "Toned", arms := [tone, text, none] }
def voices : Union := { tag := "voices", name := "Voices", arms := [long, speak] }
/-- 変種が18個あるユニオン -/
def many : Union := { tag := "many", name := "Many", rounds := 2, arms :=
  [bool, char, tiny, utiny, short, ushort, int, uint, long, ulong, float, double, none, text, trio, wide, rgb, ref] }

/-- 全てのユニオン（64ビットの整数の配列を持つものと、`string` の配列を持つものを、離して並べる） -/
def unions : List Union := [bits8, bits16, bits32, bits64, ladder, refs, code, small, s12, s16, s20, mix, s40, huge, odd10, odd13, people, nest,
  pack, ints, trios, longs, grids, words, slices, wides, cell, toned, voices, many]

/-- `__sizeof__` の値だけを、今の `cm` が誤るユニオン（大きさの値の検査を分けて、間隔の検査を既知の失敗に巻き込まない） -/
def sizeApart (u : Union) : Bool := u.tag == "pack"

/-- フィールドの多い値を何度も写す形を省くユニオン（`-O3` のコンパイルに長くかかる） -/
def heavy (u : Union) : Bool := u.tag == "huge"

/-- ユニオンの全ての検査 -/
def casesOf (u : Union) : List ExecCase :=
  (if sizeApart u then [u.sizeCase] else []) ++ [u.layoutCase (!sizeApart u), u.bytesCase, u.valueCase, u.literalCase, u.reuseCase, u.sliceCase, u.fieldCase] ++
    (if heavy u then [] else [u.arrayCase, u.globalCase, u.callCase, u.passCase])

#guard mix.shown 8 == "triple:(9223372036854775807,-1,72057594037927937,)"
#guard mix.kind.lit 9 == "(null as Mix)" && s12.kind.lit 0 == "((-128 as tiny) as Size12)"
#guard (dedup (unions.map (·.tag))).length == unions.length
-- `cell` の `value_` は、内側のユニオンの全ての変種を通す
#guard ["tiny:", "trio:"].all fun w => (cell.valueCase).expect.any fun l => (l.text.splitOn s!",{w}").length > 1

-- `char` を持つユニオンの `value_` は、最上位のビットが立つ文字コードを通す
#guard [(bits8, "char:128"), (many, "char:255"), (small, ",200,")].all fun (u, w) => (u.valueCase).expect.any fun l => (l.text.splitOn w).length > 1

end CmVerify.Items.Cm.Mem10
