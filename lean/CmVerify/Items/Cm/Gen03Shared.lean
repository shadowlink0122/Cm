import CmVerify.Items.Cm.Gen03Letters

/-!
# CM-GEN-03 への追加: 構造体と同じ名前の型パラメータが、関係の無いジェネリックにあっても、構造体の使い方に影響しない

型パラメータの名前は、宣言したジェネリックの中だけで意味を持つ。
コンパイラが、型パラメータかどうかをプログラムの全体で名前だけから決めると、`<Item>` を使うジェネリックがどこかにあるだけで、構造体の `Item` を型引数にしたときの結果が壊れる。

- 検査の名前は `shared_<型パラメータのある場所>_<構造体の使い方>` である
- 構造体の使い方は、`letter_` の検査と同じ18通りである
- 同じ名前の型パラメータを持つジェネリックも使い、その結果（7）を2行目に出力する
- 型パラメータのある場所ごとに、別のプログラムにする（1つあると、プログラムの全体に影響するため）
-/

namespace CmVerify.Items.Cm.Gen03Shared

open CmVerify.Gen

/-- 同じ名前の型パラメータのある場所の1つ（`own` は、7を出力する文） -/
structure Place where
  tag : String
  title : String
  decls : List String
  own : String
  imports : List String := []
  modules : List (String × String) := []

def places : List Place := [
  { tag := "none", title := "同じ名前の型パラメータが無い（対照）", decls := ["<Other> Other last(Other a, Other b) { return b; }"], own := "println(\"{last(6, 7)}\");" },
  { tag := "function", title := "ジェネリック関数の型パラメータ", decls := ["<Item> Item last(Item a, Item b) { return b; }"], own := "println(\"{last(6, 7)}\");" },
  { tag := "unused", title := "呼び出さないジェネリック関数の型パラメータ", decls := ["<Item> Item last(Item a, Item b) { return b; }"], own := "println(\"7\");" },
  { tag := "second", title := "ジェネリック関数の2つ目の型パラメータ", decls := ["<Key, Item> Item second(Key a, Item b) { return b; }"], own := "int e = second('k', 7); println(\"{e}\");" },
  { tag := "struct", title := "ジェネリック構造体の型パラメータ", decls := ["struct Case<Item> { Item w; }"], own := "Case<int> e = Case<int>{w: 7}; println(\"{e.w}\");" },
  { tag := "method", title := "メソッドを持つジェネリック構造体の型パラメータ", decls := ["struct Case<Item> { Item w; }", "impl<Item> Case<Item> { Item take() { return self.w; } }"]
    own := "Case<int> e = Case<int>{w: 7}; println(\"{e.take()}\");" },
  { tag := "enum", title := "ジェネリックなenumの型パラメータ", decls := ["enum Case<Item> { Full(Item), Bare }"]
    own := "Case<int> e = Case::Full(7); match (e) { Case::Full(n) => { println(\"{n}\"); } Case::Bare => { println(\"bare\"); } }" },
  { tag := "module", title := "取り込んだモジュールの、公開していないジェネリック関数の型パラメータ", decls := [], own := "println(\"{number()}\");"
    imports := ["./tools::number"], modules := [("tools.cm", "<Item> Item last(Item a, Item b) { return b; }\n\nexport int number() { return last(6, 7); }\n")] } ]

def sharedCase (p : Place) (u : Gen03Letters.Use) : ExecCase :=
  let fill (t : String) : String := t.replace "@" "Item"
  { name := s!"shared_{p.tag}_{u.tag}"
    imports := p.imports
    decls := (["struct @ { int x; long y; }"] ++ u.decls).map fill ++ p.decls
    body := u.body.map fill ++ ["println(\"{p.x} {p.y}\");", p.own]
    expect := [.exact u.want s!"{p.title}が構造体と同じ名前のときに、{u.title}に構造体を使う", .exact "7" "同じ名前の型パラメータを持つジェネリックの結果"] }

def batches (_ : Level) (_ : Nat) : List Batch := places.map fun p => { name := s!"shared-{p.tag}", modules := p.modules, cases := Gen03Letters.uses.map (sharedCase p) }

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-GEN-03", minCases := 144, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Gen03Shared
