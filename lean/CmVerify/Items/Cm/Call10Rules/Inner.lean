import CmVerify.Items.Cm.Call10Rules.Base

/-!
# CM-CALL-10: モジュールの中だけで使う物の検査

取り込む側は、公開した関数を1つ呼ぶだけで、その関数が使う物は、モジュールの中にある。
1つのファイルに書いた場合（`_alone`）と、同じ値になることを確かめる。

- `block_` — モジュールの中の `namespace` のブロック
- `derived_` — モジュールの中の構造体に付けた `with` と `#[derive(…)]`
- `foreign_` — Cの関数と同じ名前の、公開した関数
-/

namespace CmVerify.Items.Cm.Call10Rules

open CmVerify.Gen

/-- 公開した関数 `answer` が使う宣言（名前、宣言、`answer` の本体、期待する出力） -/
abbrev Hidden := String × List String × String × String

def blockKinds : List Hidden := [
  ("function", ["namespace inner { int total() { return 9; } }"], "return inner::total();", "9"),
  ("generic", ["namespace inner { <T> T same(T x) { return x; } }"], "return inner::same(9);", "9"),
  ("constant", ["namespace inner { const int LIMIT = 9; }"], "return inner::LIMIT;", "9"),
  ("variable", ["namespace inner { int level = 8; }"], "inner::level += 1; return inner::level;", "9"),
  ("struct", ["namespace inner { struct Spot { int x; } }"], "inner::Spot s = inner::Spot{x: 9}; return s.x;", "9"),
  ("nested", ["namespace inner { namespace deep { int total() { return 9; } } }"], "return inner::deep::total();", "9"),
  ("lines", ["namespace inner {", "    int first() { return 4; }", "", "    int total() { return first() + 5; }", "}"], "return inner::total();", "9") ]

/-- 導出するインターフェースと、使う文 -/
def derivedKinds : List Hidden :=
  let uses : List (String × String × String) := [
    ("Eq", "Pin p = Pin{n: 3, m: 4}; Pin q = Pin{n: 3, m: 4}; Pin r = Pin{n: 3, m: 5}; return (p == q ? 1 : 0) * 10 + (p == r ? 1 : 0);", "10"),
    ("Ord", "Pin p = Pin{n: 3, m: 4}; Pin q = Pin{n: 3, m: 5}; return (p < q ? 1 : 0) * 10 + (q < p ? 1 : 0);", "10"),
    ("Clone", "Pin p = Pin{n: 3, m: 4}; Pin q = p.clone(); q.n = 7; return p.n * 10 + q.n;", "37"),
    ("Debug", "Pin p = Pin{n: 3, m: 4}; return p.debug().len() as int;", "18") ]
  uses.flatMap fun (trait, use, want) => [
    ("with_" ++ trait.toLower, [s!"struct Pin with {trait} \{ int n; int m; }"], use, want),
    ("derive_" ++ trait.toLower, [s!"#[derive({trait})]", "struct Pin { int n; int m; }"], use, want) ]

def hiddenCases (group : String) (kinds : List Hidden) : List Probe := kinds.flatMap fun (kind, decls, inner, want) =>
  let answer := "int answer() { " ++ inner ++ " }"
  { name := s!"{group}_{kind}_alone", files := [], decls := ["\n".intercalate decls, answer], body := [say "{answer()}"], expect := [want] } ::
  (styles "./shop" ["answer"]).map fun (tag, imp, pre) =>
    { name := s!"{group}_{kind}_{tag}", files := [("shop", decls ++ ["export " ++ answer])], imports := [imp], body := [say ("{" ++ pre ++ "answer()}")], expect := [want] }

/-- Cの関数と同じ名前の関数（初めの5つは、`println` を取り込むと、標準ライブラリの中で宣言される） -/
def foreignCases : List Probe := ["read", "write", "malloc", "free", "strlen", "open", "close", "send", "time", "puts"].flatMap fun f =>
  let decl := s!"int {f}(int n) \{ return n * 2 + 1; }"
  { name := s!"foreign_{f}_alone", files := [], decls := [decl], body := [s!"int v = {f}(4);", say "{v}"], expect := ["9"] } ::
  (styles "./shop" [f]).map fun (tag, imp, pre) => { name := s!"foreign_{f}_{tag}", files := [("shop", ["export " ++ decl])], imports := [imp], body := [s!"int v = {pre}{f}(4);", say "{v}"], expect := ["9"] }

def innerCases : List Probe := hiddenCases "block" blockKinds ++ hiddenCases "derived" derivedKinds ++ foreignCases

end CmVerify.Items.Cm.Call10Rules
