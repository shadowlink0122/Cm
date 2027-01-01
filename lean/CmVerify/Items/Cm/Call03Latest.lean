import CmVerify.Items.Cm.Call03First

/-!
# CM-CALL-03 への追加: 引数に渡る値は、呼び出したときの値である

変数を書き換えてから渡すと、書き換えた後の値が渡る。呼び出しの後で書き換えても、渡した値は変わらない。

- 検査の名前は `latest_<型>_<呼ぶもの>_<値の変え方>` である
- 型は `Call03First` と同じ4種類である
- 呼ぶもの: ジェネリック構造体の静的メソッド、ジェネリックでない構造体の静的メソッド、メソッド、関数、演算子の左、レシーバ
- 値の変え方: フィールドと全体の代入、写し、入れ替え、ループ、分岐、三項演算子、`match`、ポインタ、メソッド、`defer` など
-/

namespace CmVerify.Items.Cm.Call03Latest

open CmVerify.Gen
open CmVerify.Items.Cm.Call03First (Kind kinds)

/-- 呼ぶもの（`call` は、渡す式から、受け取った値を読む式を作る） -/
structure Owner where
  tag : String
  title : String
  decl : Kind → List String
  setup : List String := []
  call : String → String
  /-- 使う型の条件 -/
  fits : Kind → Bool := fun _ => true

def peekDecl (k : Kind) : String := "int peek@S(@N s) { return " ++ k.read "s" ++ "; }"
def bin (body : String) : List String := ["struct Bin@S<Each> { int n; }", "impl<Each> Bin@S<Each> { " ++ body ++ " }"]
def tool (body : String) : List String := ["struct Tool@S { int n; }", "impl Tool@S { " ++ body ++ " }"]
def simple (k : Kind) : Bool := k.tag == "small" || k.tag == "wide"

def owners : List Owner := [
  { tag := "generic_fixed", title := "ジェネリック構造体の静的メソッドの第1引数（型は決まっている）", decl := fun k => bin ("static int peek(@N s) { return " ++ k.read "s" ++ "; }"), call := fun a => "Bin@S<int>::peek(" ++ a ++ ")" },
  { tag := "generic_item", title := "ジェネリック構造体の静的メソッドの第1引数（型は型パラメータ）", decl := fun k => peekDecl k :: bin "static Each same(Each s) { return s; }", call := fun a => "peek@S(Bin@S<@N>::same(" ++ a ++ "))" },
  { tag := "generic_own", title := "そのジェネリック構造体の静的メソッドの第1引数", decl := fun _ => ["impl<Item> @S<Item> { static Item peek(@S<Item> s) { return s.x; } }"], call := fun a => "@S<int>::peek(" ++ a ++ ")", fits := fun k => k.tag == "generic" },
  { tag := "generic_second", title := "ジェネリック構造体の静的メソッドの第2引数", decl := fun k => bin ("static int peek(int z, @N s) { return " ++ k.read "s" ++ "; }"), call := fun a => "Bin@S<int>::peek(0, " ++ a ++ ")" },
  { tag := "generic_method", title := "ジェネリック構造体のメソッドの引数", decl := fun k => bin ("int peek(@N s) { return " ++ k.read "s" ++ "; }"), setup := ["Bin@S<int> by = Bin@S<int>{n: 0};"], call := fun a => "by.peek(" ++ a ++ ")" },
  { tag := "generic_function", title := "ジェネリック関数の引数", decl := fun k => [peekDecl k, "<Each> Each same@S(Each s) { return s; }"], call := fun a => "peek@S(same@S(" ++ a ++ "))" },
  { tag := "static", title := "ジェネリックでない構造体の静的メソッドの第1引数", decl := fun k => tool ("static int peek(@N s) { return " ++ k.read "s" ++ "; }"), call := fun a => "Tool@S::peek(" ++ a ++ ")" },
  { tag := "method", title := "ジェネリックでない構造体のメソッドの引数", decl := fun k => tool ("int peek(@N s) { return " ++ k.read "s" ++ "; }"), setup := ["Tool@S by = Tool@S{n: 0};"], call := fun a => "by.peek(" ++ a ++ ")" },
  { tag := "function", title := "関数の引数", decl := fun k => [peekDecl k], call := fun a => "peek@S(" ++ a ++ ")" },
  { tag := "operator", title := "演算子の左の値", decl := fun k => [peekDecl k, "@N none@S() { return " ++ k.make "0" ++ "; }", "impl @S { operator @S +(@S o) { return " ++ k.make "self.x + o.x" ++ "; } }"], call := fun a => "peek@S((" ++ a ++ ") + none@S())", fits := simple },
  { tag := "receiver", title := "メソッドのレシーバ", decl := fun k => if k.tag == "generic" then ["impl<Item> @S<Item> { Item peek() { return self.x; } }"] else if k.tag == "payload" then ["impl @S { int peek() { int r = 0; match (self) { @S::Near(n) => { r = n; } @S::Far => { r = -1; } } return r; } }"] else ["impl @S { int peek() { return self.x; } }"], call := fun a => "(" ++ a ++ ").peek()" } ]

/-- 値の変え方（`body` の `c` は、渡す式から、受け取った値を読む式を作る） -/
structure History where
  tag : String
  title : String
  decl : Kind → List String → (String → String) → List String := fun _ _ _ => []
  body : Kind → (String → String) → List String
  want : List String
  fits : Kind → Owner → Bool := fun _ _ => true

def out (i : Nat) (e : String) : List String := [s!"int r{i} = {e};", "println(\"{r" ++ toString i ++ "}\");"]
def start (k : Kind) (v n : String) : String := "@N " ++ v ++ " = " ++ k.make n ++ ";"
def setDecl : Kind → List String
  | k => if k.tag == "generic" then ["impl<Item> @S<Item> { void renew(Item n) { self.x = n; } }"] else ["impl @S { void renew(int n) { self.x = n; } }"]

def histories : List History := [
  { tag := "field", title := "フィールドへの代入の後", body := fun k c => [start k "v" "1", k.set "v" "51"] ++ out 0 (c "v"), want := ["51"] },
  { tag := "whole", title := "全体への代入の後", body := fun k c => [start k "v" "1", "v = " ++ k.make "52" ++ ";"] ++ out 0 (c "v"), want := ["52"] },
  { tag := "later", title := "後で代入する変数", body := fun k c => [start k "v" "1"] ++ out 0 (c "v") ++ ["v = " ++ k.make "52" ++ ";"] ++ out 1 (c "v"), want := ["1", "52"] },
  { tag := "copy", title := "写してから、写した先を変える", body := fun k c => [start k "v" "1", "@N w = v;", k.set "w" "51"] ++ out 0 (c "w") ++ out 1 (c "v"), want := ["51", "1"] },
  { tag := "source", title := "写してから、元を変える", body := fun k c => [start k "v" "1", "@N w = v;", k.set "v" "51"] ++ out 0 (c "w") ++ out 1 (c "v"), want := ["1", "51"] },
  { tag := "chain", title := "3つの変数へ順に写して、最後を変える", body := fun k c => [start k "v" "1", "@N w = v;", "@N u = w;", k.set "u" "51"] ++ out 0 (c "u") ++ out 1 (c "w"), want := ["51", "1"] },
  { tag := "swap", title := "2つの変数を入れ替える", body := fun k c => [start k "v" "1", start k "w" "2", "@N t = v;", "v = w;", "w = t;"] ++ out 0 (c "v") ++ out 1 (c "w"), want := ["2", "1"] },
  { tag := "loop", title := "ループの中で入れ直す", body := fun k c => [start k "v" "0", "for (int i = 1; i < 4; i++) {", "    " ++ start k "now" "i", "    v = now;", "    " ++ k.set "v" "i * 10", "    int r = " ++ c "v" ++ ";", "    println(\"{r}\");", "}"], want := ["10", "20", "30"] },
  { tag := "branch", title := "分岐の中で入れ直す", body := fun k c => ["bool yes = true;", start k "v" "1", "if (yes) {", "    v = " ++ k.make "2" ++ ";", "} else {", "    v = " ++ k.make "3" ++ ";", "}"] ++ out 0 (c "v"), want := ["2"] },
  { tag := "ternary", title := "三項演算子の式", body := fun k c => ["bool yes = true;", start k "v" "1", start k "w" "2"] ++ out 0 (c "yes ? v : w") ++ out 1 (c "!yes ? v : w"), want := ["1", "2"] },
  { tag := "matched", title := "値の形の `match` の式", body := fun k c => ["int k = 1;", start k "v" "1", start k "w" "2"] ++ out 0 (c "match (k) { 1 => v, _ => w }") ++ out 1 (c "match (k) { 0 => v, _ => w }"), want := ["1", "2"] },
  { tag := "parameter", title := "仮引数を変えてから渡す", decl := fun k s c => ["int inner@S(@N v) {\n    " ++ "\n    ".intercalate (s ++ [k.set "v" "51", "return " ++ c "v" ++ ";"]) ++ "\n}"], body := fun k _ => [start k "v" "1"] ++ out 0 "inner@S(v)" ++ out 1 (k.read "v"), want := ["51", "1"] },
  { tag := "pointer", title := "ポインタを通した代入の後", body := fun k c => [start k "v" "1", "@N* p = &v;", "*p = " ++ k.make "52" ++ ";"] ++ out 0 (c "v"), want := ["52"] },
  { tag := "loaded", title := "ポインタの指す先を写してから変える", body := fun k c => [start k "v" "1", "@N* p = &v;", "@N w = *p;", k.set "w" "51"] ++ out 0 (c "w") ++ out 1 (c "v"), want := ["51", "1"] },
  { tag := "renewed", title := "メソッドで変えた後", decl := fun k _ _ => setDecl k, body := fun k c => [start k "v" "1", "v.renew(51);"] ++ out 0 (c "v"), want := ["51"], fits := fun k _ => k.tag != "payload" },
  { tag := "each", title := "`for` の要素の変数", body := fun k c => ["@N[3] vs = [" ++ ", ".intercalate (["1", "2", "3"].map k.make) ++ "];", "for (@N e in vs) {", "    int r = " ++ c "e" ++ ";", "    println(\"{r}\");", "}"], want := ["1", "2", "3"] },
  { tag := "element", title := "固定長配列の要素", body := fun k c => ["@N[2] vs = [" ++ k.make "1" ++ ", " ++ k.make "2" ++ "];", "int i = 1;", "vs[i] = " ++ k.make "52" ++ ";"] ++ out 0 (c "vs[i]") ++ out 1 (c "vs[0]"), want := ["52", "1"] },
  { tag := "member", title := "構造体のフィールド", decl := fun _ _ _ => ["struct Hold@S { int k; @N s; }"], body := fun k c => ["Hold@S h = Hold@S{k: 3, s: " ++ k.make "1" ++ "};", "h.s = " ++ k.make "52" ++ ";"] ++ out 0 (c "h.s"), want := ["52"] },
  { tag := "global", title := "グローバル変数", decl := fun k _ _ => [(if k.tag == "generic" then "Name@S" else "@S") ++ " g@S = " ++ k.make "1" ++ ";"], body := fun k c => out 0 (c "g@S") ++ ["g@S = " ++ k.make "52" ++ ";"] ++ out 1 (c "g@S"), want := ["1", "52"] },
  { tag := "moved", title := "`move` を付けた変数", body := fun k c => [start k "v" "1", k.set "v" "51"] ++ out 0 (c "move v"), want := ["51"], fits := fun _ o => o.tag != "receiver" && o.tag != "operator" },
  { tag := "returned", title := "関数の戻り値", decl := fun k _ _ => ["@N make@S(int k) { return " ++ k.make "k" ++ "; }"], body := fun _ c => out 0 (c "make@S(1)") ++ ["int k = 52;"] ++ out 1 (c "make@S(k)"), want := ["1", "52"] },
  { tag := "deferred", title := "`defer` で遅らせた呼び出し", decl := fun _ _ _ => ["void tell@S(int r) { println(\"{r}\"); }"], body := fun k c => ["{", "    " ++ start k "v" "1", "    defer tell@S(" ++ c "v" ++ ");", "    " ++ k.set "v" "51", "    println(\"in\");", "}"], want := ["in", "51"] },
  { tag := "twice", title := "1つの式の中の2つの呼び出し", body := fun k c => [start k "v" "1", "@N w = v;", k.set "w" "5"] ++ out 0 (c "v" ++ " * 10 + " ++ c "w"), want := ["15"] },
  { tag := "condition", title := "ループの条件", body := fun k c => [start k "v" "0", "int n = 0;", "while (n < 9 && " ++ c "v" ++ " < 3) {", "    n++;", "    " ++ k.set "v" "n", "}", "println(\"{n}\");"], want := ["3"] },
  { tag := "interpolated", title := "文字列の補間の中", body := fun k c => [start k "v" "1", k.set "v" "51", "println(\"[{" ++ c "v" ++ "}]\");"], want := ["[51]"] } ]

def latestCase (k : Kind) (o : Owner) (h : History) (i : Nat) : ExecCase :=
  let fill (t : String) : String := (t.replace "@N" k.name).replace "@S" s!"Unit{i}"
  { name := s!"latest_{k.tag}_{o.tag}_{h.tag}"
    decls := (k.decl ++ o.decl k ++ h.decl k o.setup o.call).map fill
    body := (o.setup ++ h.body k o.call).map fill
    expect := h.want.map fun l => .exact l s!"{k.title}の値（{h.title}）を、{o.title}にする" }

def latestCases : List ExecCase :=
  (kinds.flatMap fun k => (owners.filter (·.fits k)).flatMap fun o => (histories.filter fun h => h.fits k o).map fun h => (k, o, h)).zipIdx.map fun ((k, o, h), i) => latestCase k o h i

def batches (_ : Level) (_ : Nat) : List Batch := Gen.batched "latest" 120 latestCases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-CALL-03", minCases := 960, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Call03Latest
