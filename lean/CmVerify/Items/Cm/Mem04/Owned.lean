import CmVerify.Items.Cm.Mem04.Elems

/-!
# CM-MEM-04 のうち、`Option` を自分で宣言したプログラムの `get` の検査

`docs/tutorials/ja/types/enums.md` は、組み込みの `Option` と同じ名前のenumを自分で定義すると、自分の定義が優先されるとしている。
同じ文書は、`arr.get(i)` が `Option<T>` を返すとしている。
バリアントを書く順番と個数は自由なので、宣言の形を変えても、範囲の中では `Some`、範囲の外では `None` になる。

検査の名前は `own_<宣言の形>_<slice か array>_<型>` と `own_<宣言の形>_use_<使い方>` である。
-/

namespace CmVerify.Items.Cm.Mem04

open CmVerify.Spec (Bounds.get)

/-- 自分で書く `Option` の宣言と、`Some` と `None` のほかのバリアントのアーム -/
def ownOptions : List (String × String × List String) := [
  ("some_first", "enum Option<T> { Some(T), None }", []),
  ("none_first", "enum Option<T> { None, Some(T) }", []),
  ("other_last", "enum Option<T> { Some(T), None, Later }", ["    Option::Later => { println(\"later\"); }"]),
  ("other_first", "enum Option<T> { Later, Some(T), None }", ["    Option::Later => { println(\"later\"); }"]) ]

/-- 大きさと種類の違う要素の型 -/
def ownElems : List Elem := elems.filter fun e => ["tiny", "int", "long", "double", "bool", "char", "string", "big"].contains e.tag

def ownIndices : List Int := [0, 2, 3, 1000000, -1]

/-- `get` の結果を `match` で分ける（`fixed` なら固定長配列） -/
def ownCase (form decl : String) (more : List String) (e : Elem) (fixed : Bool) : ExecCase :=
  let xs := [0, 1, 2].map e.val
  { name := s!"own_{form}_{if fixed then "array" else "slice"}_{e.tag}", decls := decl :: e.helpers
    body := (if fixed then [s!"{e.name}[3] xs = [mk_{e.tag}(0), mk_{e.tag}(1), mk_{e.tag}(2)];"] else build e "xs" [0, 1, 2]) ++
      overIndices ownIndices (["match (xs.get(i)) {", s!"    Option::Some(v) => \{ string s = str_{e.tag}(v); println(\"some \{s}\"); }", "    Option::None => { println(\"none\"); }"] ++ more ++ ["}"])
    expect := ownIndices.map fun i => match Bounds.get xs i with
      | some v => .exact s!"some {render v}" s!"get({i})"
      | none => .exact "none" s!"get({i})" }

/-- `get` の結果の使い方（要素は `long`） -/
def ownUses (form decl : String) (more : List String) : List ExecCase :=
  let xs : List Int := [7, -8, 5000000009]
  let arms := ["    Option::Some(v) => { println(\"some {v}\"); }", "    Option::None => { println(\"none\"); }"] ++ more
  let shown (x : Option Int) : String := match x with | some v => s!"some {v}" | none => "none"
  let one (name : String) (decls body : List String) (want : Option Int → String := shown) : ExecCase :=
    { name := s!"own_{form}_use_{name}", decls := decl :: decls, body := "long[] xs = [7, -8, 5000000009];" :: overIndices ownIndices body, expect := ownIndices.map fun i => .exact (want (Bounds.get xs i)) s!"get({i})" }
  [ one "variable" [] (["Option<long> o = xs.get(i);", "match (o) {"] ++ arms ++ ["}"]),
    one "auto" [] (["auto o = xs.get(i);", "match (o) {"] ++ arms ++ ["}"]),
    one "param" ["void show_own(Option<long> o) {\n" ++ "\n".intercalate (["match (o) {"] ++ arms ++ ["}"]) ++ "\n}"] ["show_own(xs.get(i));"],
    one "result" ["Option<long> find_own(long[] v, int i) { return v.get(i); }"] (["Option<long> o = find_own(xs, i);", "match (o) {"] ++ arms ++ ["}"]),
    one "value" [] (["Option<long> o = xs.get(i);", "long r = match (o) {", "    Option::Some(v) => v,", "    Option::None => -1,"] ++ (if more.isEmpty then [] else ["    Option::Later => -2,"]) ++ ["};", "println(\"{r}\");"]) (fun x => s!"{x.getD (-1)}"),
    one "equal" [] ["Option<long> o = xs.get(i);", "println(\"{o == Option::None}\");"] (fun x => s!"{x.isNone}") ]

/-- `Option` の宣言が違うものは、同じプログラムに置けない（ほかのバリアントもある宣言では、型を3つに絞る） -/
def ownBatches : List Batch := ownOptions.map fun (form, decl, more) =>
  let elems := if more.isEmpty then ownElems else ownElems.filter fun e => ["int", "string", "big"].contains e.tag
  { name := s!"own-{form}", cases := elems.flatMap (fun e => [ownCase form decl more e false, ownCase form decl more e true]) ++ ownUses form decl more }

#guard ownElems.length == 8

end CmVerify.Items.Cm.Mem04
