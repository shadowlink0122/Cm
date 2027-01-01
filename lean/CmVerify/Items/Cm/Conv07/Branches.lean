import CmVerify.Item

/-!
# CM-CONV-07 のうち、三項演算子と `match` の枝に書いた配列リテラル

スライスが要る場所に、枝が配列リテラルの三項演算子か式形式の `match` を書いて、選んだ枝の要素を持つスライスになることを確かめる。

- 期待する値は、選んだ枝に書いた要素そのものである（枝の外に直接書いたときと同じ）
- 枝の組は、長さの同じもの、違うもの、空のもの、要素の型をリテラルだけからは決められないもの、スライスの変数と混ざるものである
- 検査の名前は `branch_<式>_<場所>_<枝の組>_<選ぶ枝>` である
- 結果は `differs` で、比べるためのスライスの変数と、長さ、要素の順に比べ、違う所の番号を出力する（全て合えば `0`）
  - 長さが違えば要素を読まないので、壊れた長さで読み続けることがない
-/

namespace CmVerify.Items.Cm.Conv07

/-- 枝に書く値の組（`base` は、スライスの変数） -/
structure Fork where
  name : String
  elem : String
  first : String
  second : String

def baseElems : String := "[5, 6, 7]"

def forks : List Fork := [
  ⟨"same", "int", "[1, 2]", "[3, 4]"⟩, ⟨"longer", "int", "[1, 2, 3]", "[4]"⟩, ⟨"shorter", "int", "[1]", "[2, 3, 4]"⟩,
  ⟨"empty_second", "int", "[1, 2]", "[]"⟩, ⟨"empty_first", "int", "[]", "[1, 2]"⟩,
  ⟨"slice_second", "int", "[1, 2]", "base"⟩, ⟨"slice_first", "int", "base", "[1, 2]"⟩, ⟨"slice_or_empty", "int", "base", "[]"⟩, ⟨"empty_or_slice", "int", "[]", "base"⟩,
  ⟨"long", "long", "[1, 4294967298]", "[-3, 4]"⟩, ⟨"long_small", "long", "[1, 2]", "[3, 4]"⟩, ⟨"tiny", "tiny", "[1, -2]", "[3, 4]"⟩, ⟨"uint", "uint", "[1, 4000000000]", "[3, 4]"⟩,
  ⟨"double", "double", "[0.5, 1.5]", "[2.5, 3.5]"⟩, ⟨"double_whole", "double", "[1, 2]", "[3, 4]"⟩, ⟨"float", "float", "[0.5, 1.5]", "[2.5, 3.5]"⟩,
  ⟨"bool", "bool", "[true, false]", "[false, false]"⟩, ⟨"char", "char", "['a', 'b']", "['c', 'd']"⟩,
  ⟨"string", "string", "[\"a\", \"bc\"]", "[\"\", \"def\"]"⟩, ⟨"string_longer", "string", "[\"a\", \"bc\"]", "[\"x\"]"⟩]

/-- 全ての場所で確かめる枝の組 -/
def commonForks : List String := ["same", "longer", "empty_second", "slice_or_empty", "long"]

/-- 枝を書く場所。`@` は枝の式、`T` は要素の型で、作るのは、宣言、検査の本体の文、スライスを表す式である -/
structure ForkPlace where
  name : String
  decls : List String := []
  body : List String := []
  value : String

def forkPlaces : List ForkPlace := [
  { name := "local", body := ["T[] v = @;"], value := "v" }, { name := "assign", body := ["T[] v = [];", "v = @;"], value := "v" },
  { name := "argument", decls := ["int through(T[] v, T[] w) {\n    return differs(v, w);\n}"], value := "" },
  { name := "method", decls := ["struct Tool { int n; }", "impl Tool {\n    int through(T[] v, T[] w) { return differs(v, w); }\n}"], body := ["Tool tool = Tool{n: 1};"], value := "" },
  { name := "returned", decls := ["T[] pick(int k, T[] base) {\n    return @;\n}"], body := ["T[] v = pick(k, base);"], value := "v" },
  { name := "field", decls := ["struct Bag { int n; T[] v; }"], body := ["Bag bag = Bag{n: 1, v: @};"], value := "bag.v" },
  { name := "field_assign", decls := ["struct Bag { int n; T[] v; }"], body := ["Bag bag = Bag{n: 1, v: []};", "bag.v = @;"], value := "bag.v" },
  { name := "push", body := ["T[][] rows = [];", "rows.push(@);"], value := "rows[0]" }]

/-- 枝を選ぶ式（`k` は、選ぶ枝の番号の変数） -/
def forkText (kind first second : String) : String :=
  if kind == "ternary" then s!"k == 1 ? {first} : {second}" else "match (k) { 1 => " ++ first ++ ", _ => " ++ second ++ " }"

def forkCase (kind : String) (p : ForkPlace) (f : Fork) (chosen : Nat) : ExecCase :=
  let tag := s!"{kind}_{p.name}_{f.name}_{chosen}"
  let expr := forkText kind f.first f.second
  -- 名前を検査ごとに変え、要素の型と、枝の式を入れる
  let fill := fun (l : String) =>
    ["differs", "through", "pick", "Tool", "Bag"].foldl (fun l n => l.replace n s!"{n}_{tag}") (l.replace "T[]" s!"{f.elem}[]") |>.replace "@" expr
  let written := if chosen == 1 then f.first else f.second
  let call := match p.name with
    | "argument" => "through(@, want)"
    | "method" => "tool.through(@, want)"
    | _ => s!"differs({p.value}, want)"
  { name := s!"branch_{tag}"
    decls := ("int differs(T[] v, T[] w) {\n    if (v.len() != w.len()) { return 1; }\n    for (int i = 0; i < w.len(); i++) {\n        if (v[i] != w[i]) { return 2 + i; }\n    }\n    return 0;\n}" :: p.decls).map fill
    body := [s!"int k = {chosen};", s!"{f.elem}[] base = {if f.elem == "int" then baseElems else "[]"};", s!"{f.elem}[] want = {if written == "base" then baseElems else written};"] ++ p.body.map fill ++
      ["int found = " ++ fill call ++ ";", "println(\"{found}\");"]
    expect := [.exact "0" "選んだ枝の要素との違い（`0` は、全て同じ）"] }

def forkKinds : List String := ["ternary", "match"]

/-- 枝の組ごと、場所ごとの検査 -/
def forkCases : List ExecCase :=
  forkPlaces.flatMap fun p => (forks.filter fun f => p.name == "local" || commonForks.contains f.name).flatMap fun f => forkKinds.flatMap fun kind => [1, 2].map (forkCase kind p f)

/-- 3つ以上の枝（三項演算子の入れ子と、3つのアーム） -/
def threeCases : List ExecCase := forkKinds.flatMap fun kind => [1, 2, 3].map fun chosen =>
  let tag := s!"{kind}_three_{chosen}"
  let expr := if kind == "ternary" then "k == 1 ? [1, 2] : k == 2 ? [3, 4] : [5, 6]" else "match (k) { 1 => [1, 2], 2 => [3, 4], _ => [5, 6] }"
  { name := s!"branch_{tag}", body := [s!"int k = {chosen};", s!"int[] v = {expr};", "println(\"{v.len()} {v[0]} {v[1]}\");"]
    expect := [.exact s!"2 {chosen * 2 - 1} {chosen * 2}" "長さと要素"] }

/-- 場所ごとと、要素の型ごとに分けたまとまり -/
def forkBatches : List Batch :=
  let elems := forks.foldl (fun acc f => if acc.contains f.elem then acc else acc ++ [f.elem]) []
  let cases := fun (p : ForkPlace) (e : String) => forkCases.filter fun c => forks.any fun f => f.elem == e && forkKinds.any fun k => [1, 2].any fun n => c.name == s!"branch_{k}_{p.name}_{f.name}_{n}"
  (forkPlaces.flatMap fun p => elems.filterMap fun e => let cs := cases p e; if cs.isEmpty then none else some { name := s!"branch-{p.name}-{e}", cases := cs }) ++ [{ name := "branch-three", cases := threeCases }]

#guard (forkBatches.map (·.cases.length)).foldl (· + ·) 0 == forkCases.length + threeCases.length
#guard commonForks.all fun n => forks.any (·.name == n)

end CmVerify.Items.Cm.Conv07
