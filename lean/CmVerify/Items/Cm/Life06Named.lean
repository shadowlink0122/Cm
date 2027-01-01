import CmVerify.Gen.Batches
import CmVerify.Item

/-!
# CM-LIFE-06 への追加: 一時の値の破棄は、関数の名前によらない

関数が値で返した、デストラクタのある構造体を、変数に入れずに使うと、その値は、文の終わり（条件の式では、分岐の前）に破棄される。
`docs/design/CANONICAL_SPEC.md` の10.5節の規則で、関数の名前による例外は無い。
同じ本体の関数を、ランタイムの関数の名前に似た名前と、そうでない名前で書き、同じ出力になることを確かめる。

- `named_<名前>_<使い方>`: 名前（5種類）と、返した値の使い方（12種類）の全ての組
-/

namespace CmVerify.Items.Cm.Life06Named

/-- 関数の名前（`s` は検査ごとの名前） -/
def names : List (String × (String → String)) := [
  ("runtime", fun s => s!"cm_open_{s}"), ("format", fun s => s!"cm_format_{s}"), ("slice", fun s => s!"cm_slice_get_{s}"), ("plain", fun s => s!"open_{s}"), ("middle", fun s => s!"open_cm_{s}") ]

/-- 返した値の使い方（`s` は検査ごとの名前、`f` は関数の名前） -/
structure Use where
  tag : String
  decls : String → String → List String := fun _ _ => []
  body : String → String → List String
  want : List String

def uses : List Use := [
  { tag := "method", body := fun _ f => [s!"int a = {f}(1).twice();", "println(\"{a}\");"], want := ["close 1", "2"] },
  { tag := "field", body := fun _ f => [s!"int a = {f}(2).n;", "println(\"{a}\");"], want := ["close 2", "2"] },
  { tag := "discard", body := fun _ f => [s!"{f}(3);", "println(\"end\");"], want := ["close 3", "end"] },
  { tag := "text", body := fun _ f => [s!"println(\"twice \{{f}(4).twice()}\");", "println(\"end\");"], want := ["twice 8", "close 4", "end"] },
  { tag := "condition", body := fun _ f => [s!"if ({f}(5).twice() > 9) \{ println(\"yes\"); }", "println(\"end\");"], want := ["close 5", "yes", "end"] },
  { tag := "argument", decls := fun s _ => [s!"int plus_{s}(int k) \{ println(\"in \{k}\"); return k + 1; }"], body := fun s f => [s!"int a = plus_{s}({f}(6).twice());", "println(\"{a}\");"], want := ["in 12", "close 6", "13"] },
  { tag := "chain", body := fun _ f => [s!"int a = {f}(7).next().twice();", "println(\"{a}\");"], want := ["close 8", "close 7", "16"] },
  { tag := "returned", decls := fun s f => [s!"int via_{s}() \{ return {f}(8).twice(); }"], body := fun s _ => [s!"println(\"\{via_{s}()}\");"], want := ["close 8", "16"] },
  { tag := "loop", body := fun _ f => ["int total = 0;", s!"for (int i = 1; i < 3; i++) \{ total += {f}(i).twice(); println(\"\{total}\"); }"], want := ["close 1", "2", "close 2", "6"] },
  { tag := "bound", decls := fun s f => [s!"void hold_{s}() \{ Res_{s}x r = {f}(9); println(\"\{r.n}\"); }"], body := fun s _ => [s!"hold_{s}();", "println(\"end\");"], want := ["9", "close 9", "end"] },
  { tag := "assigned", decls := fun s f => [s!"void hold_{s}() \{ Res_{s}x r = {f}(1); r = {f}(2); println(\"\{r.n}\"); }"], body := fun s _ => [s!"hold_{s}();", "println(\"end\");"], want := ["close 1", "2", "close 2", "end"] },
  { tag := "passed", decls := fun s _ => [s!"void take_{s}(Res_{s}x r) \{ println(\"take \{r.n}\"); }"], body := fun s f => [s!"take_{s}({f}(3));", "println(\"end\");"], want := ["take 3", "close 3", "end"] } ]

def structDecls (s : String) : List String := [
  s!"struct Res_{s}x \{ int n; }",
  "\n".intercalate [s!"impl Res_{s}x \{", "    self(int n) { self.n = n; }", "    ~self() { println(\"close {self.n}\"); }", "    int twice() { return self.n * 2; }", s!"    Res_{s}x next() \{ Res_{s}x r(self.n + 1); return move r; }", "}"] ]

def namedCases : List ExecCase := names.flatMap fun (tag, f) => uses.map fun u =>
  let s := s!"named_{tag}_{u.tag}"
  { name := s, decls := structDecls s ++ [s!"Res_{s}x {f s}(int n) \{ Res_{s}x r(n); return move r; }"] ++ u.decls s (f s), body := u.body s (f s), expect := u.want.map fun w => Line.exact w "出力" }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := Gen.batched "named" 80 namedCases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-LIFE-06", minCases := 60, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Life06Named
