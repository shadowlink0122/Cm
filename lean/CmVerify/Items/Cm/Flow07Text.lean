import CmVerify.Item

/-!
# CM-FLOW-07 への追加: 文字列の連結の、評価の順序

`docs/architecture/lowering/method-chains.md` は、3個以上の文字列の連結を1回の呼び出しにまとめても、左から右への評価の順序と、結果が変わらないと定めている。
連結する値を、自分の名前を出力する関数で作って、出力の順序と、つないだ結果を確かめる。

| 名前の始まり | 形 |
|---|---|
| `text_<形>_<種類>_<個数>` | 括弧の付け方（左から、右から、半分ずつ、交互）、値の種類、2個から9個の値 |
| `text_place_` | 連結を書く場所（変数、戻り値、実引数、複合代入、要素、フィールド、比較、条件、補間） |
-/

namespace CmVerify.Items.Cm.Flow07Text

/-- 連結の形（葉は、左から数えた番号） -/
inductive Tree where
  | leaf (k : Nat)
  | node (l r : Tree)
  deriving Inhabited

def leftward (n : Nat) : Tree := (List.range (n - 1)).foldl (fun t k => .node t (.leaf (k + 1))) (.leaf 0)

def rightward (n : Nat) : Tree := (List.range (n - 1)).foldr (fun k t => .node (.leaf k) t) (.leaf (n - 1))

/-- `s` 番目からの `n` 個を、半分ずつに分ける -/
def halved : Nat → Nat → Nat → Tree
  | 0, s, _ => .leaf s
  | fuel + 1, s, n => if n ≤ 1 then .leaf s else .node (halved fuel s (n / 2)) (halved fuel (s + n / 2) (n - n / 2))

/-- 2個ずつの組を、左からつなぐ -/
def paired (n : Nat) : Tree :=
  let group := fun (k : Nat) => if 2 * k + 1 < n then Tree.node (.leaf (2 * k)) (.leaf (2 * k + 1)) else .leaf (2 * k)
  (List.range ((n + 1) / 2 - 1)).foldl (fun t k => .node t (group (k + 1))) (group 0)

def shapes : List (String × (Nat → Tree)) := [("left", leftward), ("right", rightward), ("half", fun n => halved n 0 n), ("pair", paired)]

/-- 値の種類（式と、つないだときの文字列と、出力する行） -/
structure Leaf where
  expr : String
  text : String
  trace : List String
  deriving Inhabited

def decls : List String := [
  "string tell(string s) { println(s); return s; }", "int tell_int(int n) { println(\"{n}\"); return n; }", "bool tell_bool(bool b) { println(\"{b}\"); return b; }",
  "struct Teller { int id; }", "impl Teller { string name(int k) { println(\"m{self.id}{k}\"); return \"m{self.id}{k}\"; } }" ]

def letter (k : Nat) : String := String.singleton (Char.ofNat (97 + k))

def leafText (k : Nat) : Leaf := { expr := s!"tell(\"{letter k}\")", text := letter k, trace := [letter k] }

/-- 文字列と、ほかの種類の値を、交互に並べる（どの `+` にも、文字列が1つはある） -/
def leafMixed (k : Nat) : Leaf :=
  if k % 2 == 0 then leafText k
  else match k / 2 % 4 with
    | 0 => { expr := s!"tell_int({k + 10})", text := toString (k + 10), trace := [toString (k + 10)] }
    | 1 => { expr := s!"who.name({k})", text := s!"m7{k}", trace := [s!"m7{k}"] }
    | 2 => { expr := "tell_bool(true)", text := "true", trace := ["true"] }
    | _ => { expr := s!"\"<\{tell_int({k})}>\"", text := s!"<{k}>", trace := [toString k] }

def kinds : List (String × (Nat → Leaf)) := [("same", leafText), ("mixed", leafMixed)]

def Tree.leaves : Tree → List Nat
  | .leaf k => [k]
  | .node l r => l.leaves ++ r.leaves

def Tree.expr (f : Nat → Leaf) : Tree → String
  | .leaf k => (f k).expr
  | .node l r => s!"({l.expr f} + {r.expr f})"

/-- 一番外側の括弧を外した式（左からつないだ形では、括弧を書かない） -/
def Tree.source (f : Nat → Leaf) (t : Tree) : String :=
  let rec plain : Tree → Option String
    | .leaf k => some (f k).expr
    | .node l (.leaf k) => (plain l).map fun s => s!"{s} + {(f k).expr}"
    | .node _ (.node _ _) => none
  (plain t).getD (match t with | .node l r => s!"{l.expr f} + {r.expr f}" | .leaf k => (f k).expr)

def Tree.text (f : Nat → Leaf) (t : Tree) : String := String.join (t.leaves.map fun k => (f k).text)

def Tree.trace (f : Nat → Leaf) (t : Tree) : List String := t.leaves.flatMap fun k => (f k).trace

#guard (leftward 4).leaves == [0, 1, 2, 3] && (rightward 4).leaves == [0, 1, 2, 3] && (paired 5).leaves == [0, 1, 2, 3, 4] && (halved 5 0 5).leaves == [0, 1, 2, 3, 4]
#guard (leftward 3).source leafText == "tell(\"a\") + tell(\"b\") + tell(\"c\")"
#guard (paired 4).source leafText == "(tell(\"a\") + tell(\"b\")) + (tell(\"c\") + tell(\"d\"))"

def expected (f : Nat → Leaf) (t : Tree) : List Line := (t.trace f).map (.exact · "評価した値") ++ [.exact (t.text f) "つないだ文字列"]

def who : String := "Teller who = Teller{id: 7};"

def orderCases : List ExecCase :=
  shapes.flatMap fun (sn, shape) => kinds.flatMap fun (kn, f) => (List.range 8).map fun i =>
    let t := shape (i + 2)
    { name := s!"text_{sn}_{kn}_{i + 2}", decls, body := [who, s!"println({t.source f});"], expect := expected f t }

/-- 連結を書く場所（名前、足す宣言、`@` を連結の式にした文、結果の後に出る行） -/
def places : List (String × List String × List String × List String) := [
  ("declare", [], ["string s = @;", "println(s);"], []),
  ("assign", [], ["string s = \"old\";", "s = @;", "println(s);"], []),
  ("return", ["string place_return(Teller who) { return @; }"], ["println(place_return(who));"], []),
  ("argument", ["void place_show(string s, int n) { println(s); println(\"{n}\"); }"], ["place_show(@, tell_int(5));"], ["5"]),
  ("element", [], ["string[2] xs = [\"p\", \"q\"];", "xs[1] = @;", "println(xs[1]);", "println(xs[0]);"], ["p"]),
  ("field", ["struct Sign { string text; int n; }"], ["Sign g = Sign{text: @, n: 1};", "println(g.text);"], []),
  ("push", [], ["string[] xs = [];", "xs.push(@);", "println(xs[0]);"], []),
  ("length", [], ["string s = @;", "println(s);", "println(\"{s.len()}\");"], []),
  ("loop", [], ["string s = \"\";", "for (int i = 0; i < 1; i++) { s = @; }", "println(s);"], []) ]

def placeCases : List ExecCase :=
  places.flatMap fun (n, ds, body, after) => [3, 4, 6].map fun count =>
    let t := leftward count
    let fill := fun (s : String) => s.replace "@" (t.source leafMixed)
    let after := if n == "length" then [toString (t.text leafMixed).length] else after
    -- 実引数の後ろの値は、連結の後に評価する
    let (before, rest) := if n == "argument" then (["5"], ["5"]) else ([], after)
    { name := s!"text_place_{n}_{count}", decls := decls ++ (if ds.isEmpty then [] else ds.map fun d => (fill d).replace "place_return" s!"place_return_{count}"), body := who :: body.map fun b => (fill b).replace "place_return" s!"place_return_{count}"
      expect := (t.trace leafMixed).map (.exact · "評価した値") ++ before.map (.exact · "後ろの実引数") ++ [.exact (t.text leafMixed) "つないだ文字列"] ++ rest.map (.exact · "その後の出力") }

/-- 複合代入、比較、条件の中の連結 -/
def otherCases : List ExecCase := [
  { name := "text_place_append", decls, body := [who, "string s = \"z\";", "s += tell(\"a\") + tell_int(11) + tell(\"c\") + who.name(3);", "println(s);"], expect := ["a", "11", "c", "m73", "za11cm73"].map (.exact · "`+=` の右辺の連結") },
  { name := "text_place_compare", decls, body := [who, "bool b = tell(\"a\") + tell(\"b\") + tell(\"c\") == tell(\"ab\") + tell(\"c\");", "println(\"{b}\");"], expect := ["a", "b", "c", "ab", "c", "true"].map (.exact · "`==` の両辺の連結") },
  { name := "text_place_branch", decls, body := [who, "bool yes = true;", "println(yes ? tell(\"a\") + tell(\"b\") + tell(\"c\") : tell(\"d\") + tell(\"e\") + tell(\"f\"));", "println(!yes ? tell(\"a\") + tell(\"b\") + tell(\"c\") : tell(\"d\") + tell(\"e\") + tell(\"f\"));"],
    expect := ["a", "b", "c", "abc", "d", "e", "f", "def"].map (.exact · "三項演算子の枝の連結") },
  { name := "text_place_short", decls, body := [who, "bool no = false;", "if (no && tell(\"a\") + tell(\"b\") + tell(\"c\") == \"abc\") { println(\"wrong\"); }", "if (!no || tell(\"a\") + tell(\"b\") + tell(\"c\") == \"abc\") { println(\"right\"); }"], expect := [.exact "right" "評価しない側の連結"] },
  { name := "text_place_hole", decls, body := [who, "println(\"[{tell_int(1) + tell(who.name(2)) + tell_int(3)}]\");"], expect := ["1", "m72", "m72", "3", "[1m723]"].map (.exact · "補間の中の連結") } ]

def cases : List ExecCase := orderCases ++ placeCases ++ otherCases

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "text-order", cases }]

def item : Item := { id := "CM-FLOW-07", minCases := 96, exec := batches }

#guard item.minCases == cases.length

end CmVerify.Items.Cm.Flow07Text
