import CmVerify.Items.Cm.Builtin01.Script

/-!
# CM-BUILTIN-01 の、要素の型の表に入らない検査

- `receiver_`: レシーバの式の形（リテラル、戻り値、フィールド、配列の要素、部分スライス、ポインタ越し、グローバル変数、メソッドの戻り値）
- `length_`、`grow_`: 数百個の要素の配列とスライス
- `own_`: 自分の要素を `push` する形
- `idiom_`: よく使う書き方（構造体のメソッドの中の `self` のフィールド、戻り値を式の中で直接使う形、先頭から取り出す列、`const`）
- `example_`: チュートリアルの例を、書かれたとおりの式で確かめる
- `dim_`: 多次元の配列とスライスの、次元の数と、行の要素の数
- `get_`: 範囲を確かめる読み出し
- `alias_`: 要素の型を `typedef` の別名で書いたスライスと、スライスの型の全体に付けた別名
- `row_`: 固定長配列とスライスを要素とする型の `first()` と `last()`
- `reject_`: コンパイルエラーになる形
- `random_`: 疑似乱数で作った、メソッドの呼び出しの列
-/

namespace CmVerify.Items.Cm.Builtin01

open CmVerify.Gen
open CmVerify.Gen.Elements
open CmVerify.Spec
open CmVerify.Spec.SliceOps (Call)

/-- 式 `e` の値を出力する文 -/
def out (e : String) : String := "println(\"" ++ hole e ++ "\");"

/-! ## レシーバの形 -/

/-- 中身を変えないメソッドの並び（結果のスライスは、変数に入れてから出力する） -/
def readers : List Act :=
  [size, indexOf 5 false, .call "includes" (.includes 6) false, first, last, sort, reverse, part (some 1) (some 3)]

/-- 式 `x` をレシーバにした検査（`fixed` は、固定長配列の式か） -/
def receiver (name : String) (k : Kind) (decls setup : List String) (x : String) (xs : List Nat) (acts : List Act) (fixed : Bool := false) : ExecCase :=
  { name := s!"receiver_{name}_{k.tag}", decls := k.decls ++ decls, body := setup ++ codeOf k x acts (if fixed then some xs.length else none)
    expect := exacts (linesOf k xs acts) }

/-- スライスと固定長配列のフィールドを持つ構造体 -/
def bag (k : Kind) : String := s!"struct Bag_{k.tag} \{ tiny head; {k.ty}[] list; {k.ty}[4] fixed; int tail; }"

/-- 中身を変えるメソッドの並び -/
def changers : List Act := [push 6, all, remove 0, pop, delete 1 false, all, clear, size, push 2 false, all]

def receiverCases (k : Kind) : List ExecCase :=
  let xs := [3, 1, 5, 2]
  let bagLit := s!"Bag_{k.tag} h = Bag_{k.tag}\{head: 1, list: {k.arr xs}, fixed: {k.arr xs}, tail: 2};"
  let made := s!"{k.ty}[] made_{k.tag}() \{ {k.ty}[] r = {k.arr xs}; return r; }"
  let fixed := s!"{k.ty}[4] fixed_{k.tag}() \{ {k.ty}[4] r = {k.arr xs}; return r; }"
  let slice := s!"{k.ty}[] xs = {k.arr xs};"
  [ receiver "result" k [made] [] s!"made_{k.tag}()" xs readers,
    receiver "array_result" k [fixed] [] s!"fixed_{k.tag}()" xs (readers.drop 1) true,
    receiver "field" k [bag k] [bagLit] "h.list" xs (readers ++ changers),
    receiver "array_field" k [bag k] [bagLit] "h.fixed" xs (readers ++ [all]) true,
    receiver "element" k [] [s!"{k.ty}[][] rows = [{k.arr [1, 4]}, {k.arr xs}, {k.arr [2]}];"] "rows[1]" xs (readers ++ changers),
    receiver "array_element" k [] [s!"{k.ty}[4][2] rows = [{k.arr [1, 4, 0, 0]}, {k.arr xs}];"] "rows[1]" xs (readers ++ [all]) true,
    receiver "part" k [] [s!"{k.ty}[] xs = {k.arr ([0, 4] ++ xs ++ [6])};"] "xs[2:6]" xs readers,
    receiver "pointer" k [] [slice, s!"{k.ty}[]* p = &xs;"] "(*p)" xs readers,
    receiver "global" k [s!"{k.ty}[] glob_{k.tag} = {k.arr xs};"] [] s!"glob_{k.tag}" xs (readers ++ changers),
    receiver "parameter" k [s!"void each_{k.tag}({k.ty}[] v) \{\n" ++ "\n".intercalate ((codeOf k "v" readers).map ("    " ++ ·)) ++ "\n}"] [slice, s!"each_{k.tag}(xs);"] "xs" xs []
      |> fun c => { c with expect := exacts (linesOf k xs readers) } ]

/-- リテラルをそのままレシーバにした形 -/
def literalReceiver : ExecCase :=
  { name := "receiver_literal"
    body := ["int n = [1, 2, 3].len();", out "n", "int i = [40, 50].indexOf(50);", out "i", "bool b = [40, 50].contains(45);", out "b",
      "int f = [7, 8].first();", out "f", "int[] r = [3, 1, 2].sort();", "int g = r[0];", out "g"]
    expect := exacts ["3", "1", "false", "7", "1"] }

/-- 番号の並びへ、スライスを返すメソッドを順に使った結果 -/
def chained (k : Kind) (xs : List Nat) (cs : List (Call Nat)) : List Nat :=
  cs.foldl (init := xs) fun ys c => match SliceOps.step (elemOf k) ys c with
    | some (_, .list zs) => zs
    | _ => []

/-- メソッドの戻り値をレシーバにした形（元の中身も出力する） -/
def chainCase (k : Kind) : ExecCase :=
  let xs := [3, 1, 5, 2, 1, 4]
  let chains : List (String × List (Call Nat) × List Act) := [
    ("xs.sort().reverse()", [.sort, .reverse], [first, last, size]), ("xs.reverse()", [.reverse], [indexOf 3 false, sort, part (some 1) none]),
    ("xs.sort()[1:4]", [.sort, .part (some 1) (some 4)], [size, last, reverse]), ("xs[2:].sort()", [.part (some 2) none, .sort], [first, indexOf 4 false])]
  { name := s!"receiver_chain_{k.tag}", decls := k.decls
    body := s!"{k.ty}[] xs = {k.arr xs};" :: chains.zipIdx.flatMap (fun ((x, _, acts), i) => codeOf k x acts none (i * 50)) ++ codeOf k "xs" [all] none 900
    expect := exacts (chains.flatMap (fun (_, cs, acts) => linesOf k (chained k xs cs) acts) ++ [k.line xs]) }

/-! ## 多くの要素 -/

/-- 300個の固定長配列（ループで値を入れ、最後の要素だけを違う値にする） -/
def lengthCase (k : Kind) : ExecCase :=
  let xs := (List.range 299).map (fun i => i % 5) ++ [6]
  let acts := [size, indexOf 6 false, indexOf 7 false, indexOf 4, first, last, sort, reverse, part (some 290) none]
  { name := s!"length_{k.tag}", decls := k.decls
    body := [s!"{k.ty}[300] a;", s!"for (int i = 0; i < 299; i++) \{ a[i] = gen_{k.tag}(i % 5); }", s!"a[299] = gen_{k.tag}(6);"] ++ codeOf k "a" acts (some 300)
    expect := exacts (linesOf k xs acts) }

/-- `count` 個の `pop` と、`more` の値の `push` を行った後の、最後に取り出した値と中身 -/
def popMany (xs : List Nat) (count : Nat) (more : List Nat) : Nat × List Nat :=
  let keep := xs.length - count
  (xs[keep]!, xs.take keep ++ more)

/-- 500個までの `push` の後で、90個の `pop` と30個の `push` を5回繰り返す -/
def growCase (k : Kind) : ExecCase :=
  let acts := [.fill 0 500, size, roomy "cap", part (some 480) none, indexOf 1, remove 250, delete 0, size, part (some 245) (some 255), last]
  let start := (((SliceOps.run (elemOf k) [] (acts.flatMap Act.calls)).map (·.1)).getD [])
  let (final, popped) := (List.range 5).foldl (init := (start, [])) fun (xs, seen) r =>
    let (v, ys) := popMany xs 90 ((List.range 30).map (· + r))
    (ys, seen ++ [(k.val v).out])
  { name := s!"grow_{k.tag}", decls := k.decls
    body := [s!"{k.ty}[] xs = [];"] ++ codeOf k "xs" acts ++
      ["for (int r = 0; r < 5; r++) {", s!"    for (int i = 0; i < 90; i++) \{ {k.ty} e = xs.pop(); if (i == 89) \{ println(show_{k.tag}(e)); } }",
        s!"    for (int j = 0; j < 30; j++) \{ xs.push(gen_{k.tag}(j + r)); }", "}"] ++ codeOf k "xs" [size, all] none 100
    expect := exacts (linesOf k [] acts ++ popped ++ linesOf k final [size, all]) }

/-! ## 自分の要素を足す形と、よく使う書き方 -/

/-- 自分の要素を `push` する（容量を広げるときに、足す値が古い領域を指していないこと） -/
def ownCase (k : Kind) (ends : Bool) : ExecCase :=
  let grown := (List.range 40).foldl (init := [1, 3, 2]) fun (xs : List Nat) i => xs ++ [xs[i]!]
  let more := if ends then ["xs.push(xs.first());", "xs.push(xs.last());", "xs.push(xs.pop());"] else []
  { name := s!"own_{k.tag}", decls := k.decls
    body := [s!"{k.ty}[] xs = {k.arr [1, 3, 2]};", "for (int i = 0; i < 40; i++) { xs.push(xs[i]); }"] ++ more ++ [s!"println(line_{k.tag}(xs));"]
    expect := exacts [k.line (grown ++ if ends then [grown.head!, grown.head!] else [])] }

/-- 構造体のメソッドの中で、`self` のフィールドのスライスを使う -/
def stackCase (k : Kind) : ExecCase :=
  let ty := s!"Stack_{k.tag}"
  { name := s!"idiom_stack_{k.tag}"
    decls := k.decls ++ [s!"struct {ty} \{ int count; {k.ty}[] items; }",
      "\n".intercalate [s!"impl {ty} \{", s!"    void add({k.ty} v) \{ self.items.push(v); self.count = self.items.len(); }",
        s!"    {k.ty} take() \{ {k.ty} v = self.items.pop(); self.count = self.items.len(); return v; }", s!"    bool has({k.ty} v) \{ return self.items.includes(v); }",
        s!"    int find({k.ty} v) \{ return self.items.indexOf(v); }", s!"    {k.ty}[] sorted() \{ return self.items.sort(); }", s!"    {k.ty} top() \{ return self.items.last(); }",
        "    void drop(int i) { self.items.remove(i); self.count = self.items.len(); }", "}"]]
    body := [s!"{ty} s = \{count: 0, items: []};"] ++ ([3, 1, 5, 2].map fun n => s!"s.add(gen_{k.tag}({n}));") ++
      [out "s.count", out s!"s.has(gen_{k.tag}(5))", out s!"s.has(gen_{k.tag}(4))", out s!"s.find(gen_{k.tag}(5))", s!"println(line_{k.tag}(s.sorted()));", s!"println(show_{k.tag}(s.top()));",
        s!"println(show_{k.tag}(s.take()));", s!"println(show_{k.tag}(s.top()));", "s.drop(0);", out "s.count", s!"println(line_{k.tag}(s.items));"]
    expect := exacts ["4", "true", "false", "2", k.line (SliceOps.sort (elemOf k) [3, 1, 5, 2]), (k.val 2).out, (k.val 2).out, (k.val 5).out, "2", k.line [1, 5]] }

/-- 戻り値を、for-in、条件、実引数、添字、三項演算子の中で直接使う -/
def usesCase (k : Kind) : ExecCase :=
  let xs := [3, 1, 5, 2]
  let each := fun (e : String) => s!"for ({k.ty} x in {e}) \{ println(show_{k.tag}(x)); }"
  let shown := fun (ns : List Nat) => ns.map fun n => (k.val n).out
  let sorted := SliceOps.sort (elemOf k) xs
  { name := s!"idiom_uses_{k.tag}", decls := k.decls ++ [fn2 k]
    body := [s!"{k.ty}[] xs = {k.arr xs};", s!"{k.ty}[] ys = {k.arr [4]};", each "xs.sort()", each "xs.reverse()", each "xs[1:3]",
      s!"if (xs.includes(gen_{k.tag}(5)) && xs.len() > 3 && !xs.contains(gen_{k.tag}(4))) \{ println(\"yes\"); } else \{ println(\"no\"); }",
      s!"println(both_{k.tag}(xs.len(), xs.first(), xs.last()));", s!"println(show_{k.tag}(xs.sort()[0]));", s!"println(show_{k.tag}(xs[xs.indexOf(gen_{k.tag}(5))]));",
      "bool c = xs.len() > 1;", out "(c ? xs : ys).len()", s!"println(show_{k.tag}((c ? ys : xs).first()));", "int n = 0;", s!"while (xs.len() > 0) \{ {k.ty} e = xs.pop(); if (xs.len() % 2 == 0) \{ println(show_{k.tag}(e)); } n++; }", out "n"]
    expect := exacts (shown sorted ++ shown xs.reverse ++ shown [1, 5] ++ ["yes", s!"4 {(k.val 3).out} {(k.val 2).out}"] ++ shown [sorted.head!, 5] ++ ["4"] ++ shown [4] ++ shown [5, 3] ++ ["4"]) }
where
  fn2 (k : Kind) : String := s!"string both_{k.tag}(int n, {k.ty} a, {k.ty} b) \{ return \"\{n} \" + show_{k.tag}(a) + \" \" + show_{k.tag}(b); }"

/-- 先頭から取り出す列と、探して削除する書き方と、`const` の配列とスライス -/
def queueCases : List ExecCase := [
  { name := "idiom_queue", decls := int.decls
    body := ["int[] q = [1, 2, 3];", "while (q.len() > 0) {", "    int head = q.first();", "    q.remove(0);", "    if (head == 1) { q.push(9); }", "    println(\"{head} {q.len()}\");", "}",
      "int[] ys = [5, 3, 9, 1];", "ys.remove(ys.indexOf(3));", "ys.remove(ys.indexOf(100));", "ys.remove(ys.len() - 1);", "println(line_int(ys));"]
    expect := exacts ["1 3", "2 2", "3 1", "9 0", "2: 5 9"] },
  { name := "idiom_const", decls := int.decls ++ ["const int[] FIXED = [4, 2, 9];", "const int[3] TABLE = [6, 5, 8];"]
    body := ["const int[] cs = [3, 2];"] ++ ["FIXED.len()", "FIXED.indexOf(9)", "FIXED.first()", "TABLE.len()", "TABLE.last()", "TABLE.includes(5)", "cs.len()", "cs.first()", "cs.includes(4)"].map out ++
      ["println(line_int(FIXED.sort()));", "println(line_int(TABLE.reverse()));", "println(line_int(cs.sort()));"]
    expect := exacts ["3", "2", "4", "3", "8", "true", "2", "3", "false", "3: 2 4 9", "3: 8 5 6", "2: 2 3"] } ]

/-! ## チュートリアルの例 -/

def exampleCases : List ExecCase := [
  { name := "example_search"
    body := ["int[5] numbers = [1, 2, 3, 4, 5];", "int pos = numbers.indexOf(3);", "int not_found = numbers.indexOf(10);", "bool has_3 = numbers.includes(3);",
      "bool has_5 = numbers.contains(5);", "println(\"{pos} {not_found} {has_3} {has_5}\");"]
    expect := exacts ["2 -1 true true"] },
  { name := "example_order", decls := int.decls
    body := ["int[5] nums = [3, 1, 4, 1, 5];", "int[] sorted = nums.sort();", "int[] rev = nums.reverse();", "int f = nums.first();", "int l = nums.last();",
      "println(line_int(sorted));", "println(line_int(rev));", "println(\"{f} {l}\");"]
    expect := exacts ["5: 1 1 3 4 5", "5: 5 1 4 1 3", "3 5"] },
  { name := "example_slice_only", decls := int.decls
    body := ["int[] xs = [];", "xs.push(10);", "xs.push(20);", "xs.push(30);", "int p = xs.pop();", "xs.remove(0);", "println(\"{p}\");", "println(line_int(xs));",
      "println(\"{xs.cap() >= xs.len()}\");", "xs.clear();", "println(\"{xs.len()}\");"]
    expect := exacts ["30", "1: 20", "true", "0"] },
  { name := "example_part", decls := int.decls
    body := ["int[5] arr = [1, 2, 3, 4, 5];", "int[] mid = arr[1:4];", "int[] head = arr[:2];", "int[] tail = arr[3:];", "println(line_int(mid));", "println(line_int(head));",
      "println(line_int(tail));", "int[] zs = [1, 2, 3, 4, 5];", "int[] rest = zs[3:];", "int[] whole = zs[:];", "int[] last2 = zs[-2:];", "int[] clamped = zs[3:99];",
      "int[] none = zs[4:2];", "println(\"{rest.len()} {whole.len()} {last2[0]} {clamped.len()} {none.len()}\");"]
    expect := exacts ["3: 2 3 4", "2: 1 2", "2: 4 5", "2 5 4 2 0"] },
  { name := "example_rows"
    body := ["int[][] rows = [];", "int[] r0 = [1];", "rows.push(r0);", "rows[0].push(42);", "println(rows[0].len());", "println(rows[0][1]);", "rows[0].pop();", "println(rows[0].len());"]
    expect := exacts ["2", "42", "1"] } ]

/-! ## 次元の数、`get`、別名、行を要素とする型 -/

def dimCase : ExecCase :=
  let shapes : List (String × SliceOps.Shape × List (String × Nat)) := [
    ("m", .array 3 (.array 4 .elem), [("m", 3), ("m[1]", 4)]), ("c", .array 4 (.array 3 (.array 2 .elem)), [("c", 4), ("c[3]", 3), ("c[3][2]", 2)]),
    ("rows", .slice (.slice .elem), [("rows", 2), ("rows[0]", 1)]), ("grid", .slice (.array 3 .elem), [("grid", 2), ("grid[1]", 3)])]
  { name := "dim_nested"
    body := ["int[4][3] m;", "int[2][3][4] c;", "int[][] rows = [[1], [2, 3]];", "int[3][] grid = [[1, 2, 3], [4, 5, 6]];"] ++
      shapes.flatMap fun (x, _, ls) => out s!"{x}.dim()" :: ls.map fun (e, _) => out s!"{e}.len()"
    expect := exacts (shapes.flatMap fun (_, s, ls) => toString (SliceOps.dim s) :: ls.map fun (_, n) => toString n) }

/-- 範囲を確かめる読み出し（`Option` を返す） -/
def getCase (k : Kind) : ExecCase :=
  let xs := [3, 5, 2]
  { name := s!"get_{k.tag}", decls := k.decls
    body := s!"{k.ty}[] xs = {k.arr xs};" :: [0, 2, 3, -1].zipIdx.flatMap fun ((i, n) : Int × Nat) =>
      [s!"Option<{k.ty}> o{n} = xs.get({i});", s!"match (o{n}) \{", s!"    Option::Some(v) => \{ println(show_{k.tag}(v)); }", "    Option::None => { println(\"none\"); }", "}"]
    expect := exacts ([0, 2, 3, -1].map fun i => ((Bounds.get xs i).map fun v => (k.val v).out).getD "none") }

/-- 型 `k` を、`typedef` の別名で書いた要素の型 -/
def aliased (k : Kind) (name : String) : Kind := { k with tag := "alias_" ++ k.tag, ty := name, uses := k.uses ++ [s!"typedef {name} = {k.ty};"] }

def idKind : Kind := aliased long "Id"

/-- 別名の要素でも、正しい結果になるメソッドの検査と、スライスの型の全体に付けた別名の検査 -/
def aliasCases : List ExecCase := [sizeCase idKind, popCase idKind, removeCase idKind, reverseSlice idKind, reverseArray idKind, partSlice idKind,
  { name := "alias_whole", decls := long.decls ++ ["typedef Longs = long[];"]
    body := s!"Longs xs = {long.arr mixed};" :: codeOf long "xs" (readers ++ changers), expect := exacts (linesOf long mixed (readers ++ changers)) } ]

/-- 固定長配列、スライス、ポインタを要素とする型の、`first()` と `last()` -/
def rowEnds : List ExecCase :=
  let ends := fun (k : Kind) (fixed : Bool) (acts : List Act) => tableCase ("row_ends_" ++ if fixed then "array" else "slice") k fixed [([3, 1, 5, 4], acts)]
  [ends row false [first, all], ends row true [first, last, all], ends nest false [first, last, all], ends nest true [first, last], ends ref false [first, last, all],
    ends tone false [first, last, all], ends tone true [first, last, all]]

/-- 値だけのenumの検索と並べ替え -/
def toneCases : List ExecCase := [tableCase "tone_find" tone false [([3, 1, 5, 1, 4], find 1 true ++ find 4 false ++ find 2 true)],
  tableCase "tone_sort" tone false [([3, 1, 5, 2, 1, 4, 0], [sort, all])]]

/-! ## コンパイルエラーになる形 -/

/-- 構造体のスライスの `first()` と `last()`（文書は、jsとtsの専用で、nativeではコンパイルエラーになると書いている） -/
def rejectCases : List ExecCase := [("first", pair), ("last", wide), ("last", named)].map fun (m, k) =>
  { name := s!"reject_{m}_{k.tag}", decls := k.uses, body := [s!"{k.ty}[] xs = {k.arr [1, 2]};", s!"{k.ty} r = xs.{m}();", out "xs.len()"]
    expect := [], ending := .reject ["error: ", " --> "] }

/-! ## 疑似乱数 -/

/-- 疑似乱数1つから、操作を1つ作る（`len` は、そのときの要素の数） -/
def randomAct (r len : Nat) : Act :=
  let v := r / 64 % 8
  let lit := r / 16 % 2 == 0
  let i : Int := (r / 1024 % (len + 3) : Nat) - 1
  match r % 16 with
  | 0 | 1 | 2 | 3 => push v lit
  | 4 | 5 => pop
  | 6 => remove i lit
  | 7 => delete i false
  | 8 => sort
  | 9 => reverse
  | 10 => part (some (i - 1)) (some (r / 4096 % (len + 3) : Nat))
  | 11 | 12 => indexOf v lit
  | 13 => .call "includes" (.includes v) lit
  | 14 => first
  | _ => last

/-- 番号 `n` の列（値を定めない操作は、飛ばす） -/
def randomCase (seed n : Nat) : ExecCase :=
  let k := scalars[n % scalars.length]!
  let start := [3, 1, 5, 2, 1, 4]
  let (_, acts) := (randoms (seed * 1000 + n) 40).foldl (init := (start, ([] : List Act))) fun (xs, acts) r =>
    let a := randomAct r xs.length
    match SliceOps.run (elemOf k) xs a.calls with
    | some (ys, _) => (ys, acts ++ [a])
    | none => (xs, acts)
  { tableCase "random" k false [(start, acts ++ [size, all])] with name := s!"random_{n}_{k.tag}" }

def randomCount : Level → Nat
  | .quick => 15
  | .full => 150

/-! ## 今の `cm` で誤る形（1件ずつ、別のプログラムにする） -/

/-- 行の長さだけを比べて出力する検査（壊れた行の要素は読まない） -/
def rowLengths (name expr : String) (lens : List Nat) : ExecCase :=
  { name, body := ["int[][2] rows = [[1, 2], [3, 4, 5]];", s!"int[][] r = {expr};", out "r.len()"] ++ lens.zipIdx.flatMap fun (n, i) => [s!"bool b{i} = r[{i}].len() == {n};", out s!"b{i}"]
    expect := exacts (toString lens.length :: lens.map fun _ => "true") }

/--
今の `cm` で誤る形の検査。

- 別名の要素は、元の型が4バイト以上のものだけを使う（小さい要素では、今の `cm` がスライスの領域の外を読み、結果が決まらない）
- 固定長配列の部分スライスは、要素の間隔を8バイトとして読んでも、配列の領域の中に収まる範囲と個数にする
-/
def oddCases : List ExecCase :=
  let one := fun (name : String) (k : Kind) (fixed : Bool) (acts : List Act) => tableCase ("odd_" ++ name ++ if fixed then "_array" else "_slice") k fixed [([3, 1, 5, 2, 7, 4], acts)]
  let other := fun (k : Kind) => aliased k "Other"
  [ one "last" idKind false [last], one "last" idKind true [last], one "index" idKind false [indexOf 7], one "index" idKind true [indexOf 7 false],
    one "includes" idKind false [.call "includes" (.includes 7)], one "sort" idKind false [sort], one "sort" idKind true [sort],
    one "sort" (other (intKind "uint" .uint)) false [sort], one "index" (other double) false [indexOf 5], one "index" (other text) false [indexOf 7] ] ++
  [ufloat, wide, tone, row].map partArray ++
  [ { name := "odd_last_slice_row", body := ["int[3][] rows = [[1, -2, 3], [4, -5, 6]];", "int[3] r = rows.last();", "bool b = r[1] == -5;", out "b"], expect := exacts ["true"] },
    { name := "odd_pop_slice_nest", body := ["int[][] rows = [[1, 2], [3, 4, 5]];", "int[] top = rows.pop();", out "rows.len()", out "top.len()"], expect := exacts ["1", "3"] },
    rowLengths "odd_reverse_array_nest" "rows.reverse()" [3, 2], rowLengths "odd_part_array_nest" "rows[0:2]" [2, 3] ] ++
  [text, ref].flatMap fun k => [one "first" k true [first], one "last" k true [last]]

#guard (rejectCases.all fun c => c.expect.isEmpty) && (growCase int).expect.length > 10

end CmVerify.Items.Cm.Builtin01
