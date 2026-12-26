import CmVerify.Items.Cm.Life07.Script

/-!
# CM-LIFE-07 の、要素の型ごとの検査

全ての要素の型で、右辺の形ごとに、ローカル変数への再代入を確かめる。
構造体のフィールドと、グローバル変数への再代入も、全ての要素の型で確かめる。
-/

namespace CmVerify.Items.Cm.Life07

open CmVerify.Gen
open CmVerify.Spec

/-- 関数の戻り値（長くする、短くする、空にする、容量の拡張をまたぐ長さにする） -/
def callCase (k : Kind) : ExecCase :=
  localCase "call" k [("xs", [0, 1, 2])] [.set 0 (.call 3 7), .show 0, .set 0 (.call 10 2), .show 0, .push 0 5, .show 0,
    .set 0 (.call 0 0), .show 0, .push 0 4, .push 0 5, .show 0, .set 0 (.call 1 20), .show 0, .pop 0, .show 0]

/-- 別の変数（長くする、短くする。右辺の変数は、再代入の直後に読む） -/
def varCase (k : Kind) : ExecCase :=
  localCase "var" k [("xs", [0, 1, 2]), ("ys", [3, 4, 5, 6, 7]), ("zs", [8])] [.set 0 (.var 1), .show 0, .show 1, .push 0 9, .show 0,
    .set 0 (.var 2), .show 0, .show 2, .push 0 10, .show 0, .pop 0, .show 0]

/-- 部分スライス（別の変数のものと、自分自身のもの） -/
def partCase (k : Kind) : ExecCase :=
  localCase "part" k [("xs", [9]), ("ys", seq 0 8)] [.set 0 (.part 1 2 (some 6)), .show 0, .show 1, .set 0 (.part 0 1 none), .show 0,
    .set 0 (.part 0 0 (some 2)), .show 0, .push 0 10, .show 0, .set 0 (.part 0 (-1) none), .show 0, .set 0 (.part 0 5 none), .show 0,
    .push 0 11, .show 0]

/-- 同じ長さの配列リテラルと、空の配列リテラル -/
def evenCase (k : Kind) : ExecCase :=
  localCase "even" k [("xs", [0, 1, 2])] [.set 0 (.lit [5, 6, 7]), .show 0, .push 0 8, .show 0, .set 0 (.lit []), .show 0,
    .push 0 9, .push 0 10, .show 0]

/-- 空の配列リテラル（入れ子のスライスは、同じ長さのリテラルを別のプログラムで確かめる） -/
def emptyCase (k : Kind) : ExecCase :=
  localCase "even" k [("xs", [0, 1, 2])] [.set 0 (.lit []), .show 0, .push 0 9, .push 0 10, .show 0]

/--
前より長い配列リテラル。
今の `cm` は、長さの先の位置へもそのまま書くので、他の検査のデータを壊さないように、先に要素を取り除いて、容量の中に収まる長さにする。
-/
def growCase (k : Kind) : ExecCase :=
  localCase "grow" k [("xs", seq 0 5)] [.pop 0, .pop 0, .pop 0, .pop 0, .show 0, .set 0 (.lit [5, 6, 7]), .show 0]

/-- 前より短い配列リテラル -/
def shrinkCase (k : Kind) : ExecCase := localCase "shrink" k [("xs", seq 0 4)] [.set 0 (.lit [6, 7]), .show 0]

/--
固定長配列（変換は要素のコピーなので、再代入の後の書き換えは、元の配列へ届かない）。
要素への代入は、`push` で領域が新しくなる前と後の両方で行い、そのたびに元の配列を読む。
-/
def fixedCase (k : Kind) : ExecCase :=
  let vs := [3, 4, 5, 6, 7]
  let same := fun (i : String) => Act.raw ["println(\"{arr.len()}\");", s!"for (int {i} = 0; {i} < 5; {i}++) \{ println(show_{k.tag}(arr[{i}])); }"] ("5" :: vs.map k.shown)
  let r := play k [("xs", [0, 1])] [.set 0 (.text "arr" (.fresh vs)), .show 0, .write 0 1 9, .show 0, same "i", .push 0 8, .write 0 2 10, .show 0, same "j",
    .set 0 (.call 1 1), .show 0]
  { name := s!"fixed_{k.tag}", decls := k.decls, body := [s!"{k.ty}[5] arr = {k.arr vs};", declare k "xs" [0, 1]] ++ r.code, expect := r.expect }

/-- 自分自身と、別の変数の、`map` と `filter` の結果 -/
def hofCase (k : Kind) : ExecCase :=
  localCase "hof" k [("xs", seq 0 6), ("ys", seq 1 9)] [.set 0 (.map 0), .show 0, .set 0 (.filter 0), .show 0, .push 0 0, .show 0,
    .set 0 (.map 1), .show 0, .set 0 (.filter 1), .show 0, .pop 0, .show 0, .show 1] k.hofDecls

/-- 前後に他のフィールドを持つ構造体のフィールド（配列リテラルを変換できない型は、中身のあるリテラルの代入を別のプログラムで確かめる） -/
def fieldCase (k : Kind) : ExecCase :=
  let lits : List Act := [.set 0 (.lit [5, 6, 7, 8]), .show 0, .set 0 (.lit [9]), .show 0, .push 0 10, .show 0]
  let r := play k [("h.items", [0, 1]), ("ys", [3, 4, 5])] ((if k.convert then lits else []) ++ [.set 0 (.call 2 6), .show 0, .set 0 (.part 0 4 none), .show 0, .set 0 (.lit []), .show 0, .set 0 (.var 1), .show 0, .show 1,
    .raw ["println(\"{h.head} {h.tail}\");"] ["-101 -5000000001"]])
  { name := s!"field_{k.tag}", decls := k.decls ++ [s!"struct Bag_{k.tag} \{ tiny head; {k.ty}[] items; long tail; }"]
    body := [s!"Bag_{k.tag} h = Bag_{k.tag}\{head: -101, items: {k.arr [0, 1]}, tail: -5000000001};", declare k "ys" [3, 4, 5]] ++ r.code
    expect := r.expect }

/-- グローバル変数（空で初期化したものと、別の関数から読むもの） -/
def globalCase (k : Kind) : ExecCase :=
  let g := s!"g_{k.tag}"
  let r := play k [(g, []), ("ys", [3, 4, 5])] [.set 0 (.call 1 6), .show 0, .set 0 (.call 7 2), .show 0, .push 0 9, .show 0, .set 0 (.var 1), .show 0,
    .set 0 (.part 0 1 none), .raw [s!"println(read_{k.tag}(2));"] [k.line [4, 5]], .set 0 (.lit []), .show 0, .push 0 10, .show 0]
  { name := s!"global_{k.tag}"
    decls := k.decls ++ [s!"{k.globalTy}[] {g} = [];", s!"string read_{k.tag}(int n) \{ return line_{k.tag}({g}, n); }"]
    body := declare k "ys" [3, 4, 5] :: r.code, expect := r.expect }

/-- 1つの要素の型の検査 -/
def kindCases (k : Kind) : List ExecCase :=
  [callCase k, varCase k, partCase k] ++ (if k.pop then [evenCase k, growCase k, shrinkCase k] else [emptyCase k]) ++ (if k.convert then [fixedCase k] else []) ++
    (if k.hof then [hofCase k] else []) ++ [fieldCase k, globalCase k]

end CmVerify.Items.Cm.Life07
