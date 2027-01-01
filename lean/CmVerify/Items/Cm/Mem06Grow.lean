import CmVerify.Item

/-!
# CM-MEM-06 への追加: 実引数や右辺の評価の中で伸びる、外側のスライス

`docs/architecture/slices/chain-receiver.md` は、スライスの要素への参照は、外側への `push` で領域が確保し直されると無効になるので、外側への `push` をまたいで持ち続けてはならないと定めている。

要素をレシーバか代入先にして、実引数か右辺の関数が外側のスライスへ200個の要素を足す形で、変更が失われないことを確かめる。

| 名前の始まり | 形 |
|---|---|
| `grow_push_<置き場所>` | 内側のスライスへの `push`（外側のスライスは、ローカル変数、グローバル変数、フィールド、`self` のフィールド、ポインタの先、3段の入れ子） |
| `grow_method_<置き場所>` | 構造体の要素の、`self` を変えるメソッド |
| `grow_kids_<置き場所>` | 構造体の要素のフィールドにあるスライスへの `push` |
| `grow_store_<代入先>` | 要素への代入と複合代入 |
| `grow_first_<形>` | 実引数を、先に変数へ入れる形 |
-/

namespace CmVerify.Items.Cm.Mem06Grow

/--
要素の種類（名前、要素の型、`i` 番目の要素を作る文（`e` に入れる）、足す宣言）。
要素を作るたびに別の領域も確保して、外側のスライスの領域が、その場では広がらないようにする。
-/
structure Kind where
  name : String
  elem : String
  make : String → List String
  decls : List String := []
  /-- 1番目の要素（`@`）へ値 `#` を足す呼び出し -/
  call : String
  /-- 足した後に調べる式（`@` は要素） -/
  seen : String
  want : String
  deriving Inhabited

/--
外側のスライスの領域（16バイトの要素が4個か3個）と同じ大きさの確保。
解放された領域がすぐに使い直され、前の中身が残らないので、古い場所を読む誤りが、どのOSでも現れる。
-/
def reuse (i : String) : List String := [("wall", 16), ("fence", 12)].map fun (n, k) => s!"int[] {n} = [" ++ ", ".intercalate (List.replicate k i) ++ "];"

def kinds : List Kind := [
  { name := "push", elem := "int[]", make := fun i => [s!"int[] e = [{i}];"], call := "@.push(#)", seen := "{@.len()} {@[@.len() - 1]}", want := "2 7" },
  { name := "method", elem := "Tally", make := fun i => [s!"int[] wall = [{i}];", s!"Tally e = Tally\{sum: {i}, count: 1};"], decls := ["struct Tally { int sum; int count; }", "impl Tally { void add(int n) { self.sum = self.sum + n; self.count = self.count + 1; } }"]
    call := "@.add(#)", seen := "{@.sum} {@.count}", want := "8 2" },
  { name := "kids", elem := "Knot", make := fun i => reuse i ++ [s!"Knot e = Knot\{id: {i}, kids: []};"], decls := ["struct Knot { int id; int[] kids; }"], call := "@.kids.push(#)", seen := "{@.id} {@.kids.len()} {@.kids[0]}", want := "1 1 7" } ]

/-- 外側のスライス `p` へ200個の要素を足して `7` を返す関数 -/
def grow (fn elem : String) (make : String → List String) : String :=
  s!"int {fn}({elem}[]* p) \{ for (int i = 0; i < 200; i++) \{ {" ".intercalate (make "i")} (*p).push(e); } return 7; }"

/-- 置き場所（名前、足す宣言、3個の要素を入れた後に、式 `@` と、外側へのポインタ `&` を使う本体） -/
def places (k : Kind) : List (String × List String × List String) :=
  let fn := s!"grow_{k.name}"
  let fill := fun (rows : String) => [s!"for (int i = 0; i < 3; i++) \{ {" ".intercalate (k.make "i")} {rows}.push(e); }"]
  let act := fun (elem outer : String) => (k.call.replace "@" elem).replace "#" s!"{fn}({outer})"
  let show' := fun (elem rows : String) => s!"println(\"\{{rows}.len()} {k.seen.replace "@" elem}\");"
  let holder := s!"struct Nest{k.name} \{ int id; {k.elem}[] rows; }"
  [ ("local", [], [s!"{k.elem}[] rows = [];"] ++ fill "rows" ++ [act "rows[1]" "&rows" ++ ";", show' "rows[1]" "rows"]),
    ("global", [s!"{k.elem}[] pool_{k.name} = [];"], fill s!"pool_{k.name}" ++ [act s!"pool_{k.name}[1]" s!"&pool_{k.name}" ++ ";", show' s!"pool_{k.name}[1]" s!"pool_{k.name}"]),
    ("field", [holder], [s!"Nest{k.name} b = Nest{k.name}\{id: 1, rows: []};"] ++ fill "b.rows" ++ [act "b.rows[1]" "&b.rows" ++ ";", show' "b.rows[1]" "b.rows"]),
    ("self", [holder, s!"impl Nest{k.name} \{ void run() \{ {act "self.rows[1]" "&self.rows"}; } }"], [s!"Nest{k.name} b = Nest{k.name}\{id: 1, rows: []};"] ++ fill "b.rows" ++ ["b.run();", show' "b.rows[1]" "b.rows"]),
    ("pointer", [holder], [s!"Nest{k.name} b = Nest{k.name}\{id: 1, rows: []};", s!"Nest{k.name}* q = &b;"] ++ fill "b.rows" ++ [act "q->rows[1]" "&b.rows" ++ ";", show' "b.rows[1]" "b.rows"]),
    -- 内側のスライスのアドレスを渡す形は、別の不具合で誤るので、外側の全体のアドレスを渡す
    ("deep", [s!"int {fn}_deep({k.elem}[][]* p) \{ for (int i = 0; i < 200; i++) \{ {" ".intercalate (k.make "i")} (*p)[1].push(e); } return 7; }"],
      [s!"{k.elem}[][] cube = [];", "for (int j = 0; j < 2; j++) {", s!"    {k.elem}[] rows = [];"] ++ (fill "rows").map ("    " ++ ·) ++ ["    cube.push(rows);", "}", (act "cube[1][1]" "&cube").replace fn s!"{fn}_deep" ++ ";", show' "cube[1][1]" "cube[1]"]) ]

def lineOf (k : Kind) : Line := .exact s!"203 {k.want}" "外側の要素の数と、変えた要素の値"

def growCases : List ExecCase :=
  kinds.flatMap fun k => (places k).map fun (pn, ds, body) =>
    { name := s!"grow_{k.name}_{pn}", decls := k.decls ++ [grow s!"grow_{k.name}" k.elem k.make] ++ ds, body, expect := [lineOf k] }

/-- 実引数を、先に変数へ入れる形 -/
def firstCases : List ExecCase :=
  kinds.map fun k =>
    { name := s!"grow_first_{k.name}", decls := k.decls ++ [grow s!"grow_{k.name}" k.elem k.make]
      body := [s!"{k.elem}[] rows = [];", s!"for (int i = 0; i < 3; i++) \{ {" ".intercalate (k.make "i")} rows.push(e); }", s!"int n = grow_{k.name}(&rows);", (k.call.replace "@" "rows[1]").replace "#" "n" ++ ";", s!"println(\"\{rows.len()} {k.seen.replace "@" "rows[1]"}\");"]
      expect := [lineOf k] }

/-- 代入先（名前、種類の番号、文、調べる式、値） -/
def stores : List (String × Nat × String × String × String) := [
  ("element", 0, "rows[1][0] = grow_push(&rows);", "{rows[1].len()} {rows[1][0]}", "1 7"), ("element_add", 0, "rows[1][0] += grow_push(&rows);", "{rows[1].len()} {rows[1][0]}", "1 8"),
  ("field", 1, "rows[1].sum = grow_method(&rows);", "{rows[1].sum} {rows[1].count}", "7 1"), ("field_add", 1, "rows[1].sum += grow_method(&rows);", "{rows[1].sum} {rows[1].count}", "8 1"),
  ("whole", 1, "rows[1] = Tally{sum: grow_method(&rows), count: 5};", "{rows[1].sum} {rows[1].count}", "7 5") ]

def storeCases : List ExecCase :=
  stores.map fun (n, i, stmt, seen, want) =>
    let k : Kind := kinds[i]!
    { name := s!"grow_store_{n}", decls := k.decls ++ [grow s!"grow_{k.name}" k.elem k.make]
      body := [s!"{k.elem}[] rows = [];", s!"for (int i = 0; i < 3; i++) \{ {" ".intercalate (k.make "i")} rows.push(e); }", stmt, "println(\"{rows.len()} " ++ seen ++ "\");"], expect := [.exact s!"203 {want}" "外側の要素の数と、代入した要素の値"] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "grow", cases := growCases }, { name := "grow-safe", cases := firstCases ++ storeCases }]

def item : Item := { id := "CM-MEM-06", minCases := 26, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Mem06Grow
