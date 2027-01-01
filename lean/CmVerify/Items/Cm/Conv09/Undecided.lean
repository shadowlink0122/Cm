import CmVerify.Item

/-!
# CM-CONV-09 の、受理するかどうかを文書が決めていない書き方

構造体をインターフェースの位置へ書く形のうち、仕様書とチュートリアルに、受理するかどうかを定めた文が無いものを確かめる。
コンパイラが診断を出して拒否するか、受理するなら、値の位置では構造体の複製を包み、ポインタの位置では元の構造体を指すことを求める（`ExecCase.undecided`）。
受理したうえで異常終了することと、別の型の実装が呼ばれることは、どちらに決めても誤りである。

- `undecided_branch_`: 三項演算子と式形式の `match` で、インターフェース値の枝と、構造体の枝が混ざる
- `undecided_self_`: メソッドの中の `self` を、インターフェースの位置へ書く
  - 型検査は `self` を構造体の値として扱い、チュートリアルは構造体へのポインタと説明している
  - `&self` は、受け取ったポインタそのものになる（`docs/architecture/codegen/pointers-ffi/pointers.md`）ので、`self_pointer_address` は受理されなければならない

構造体の2つのフィールドは、インターフェース値として読み誤られたときに、どちらもアドレスにならない小さい値にする。
-/

namespace CmVerify.Items.Cm.Conv09

open CmVerify.Gen

/-- インターフェースと、それを実装する2つの構造体 -/
def namedDecls : List String := [
  "interface Named { long id(); }",
  "struct Dog { long n; long m; }",
  "impl Dog for Named { long id() { return self.n * 10 + self.m; } }",
  "struct Cat { long a; long b; }",
  "impl Cat for Named { long id() { return self.a + 1000; } }" ]

/-- 枝の型が混ざる検査（選ぶのは、2つ目に書いた枝） -/
def branchCases : List ExecCase :=
  let values := ["Dog d = Dog{n: 4, m: 1};", "Dog e = Dog{n: 5, m: 2};", "Named wrapped = e;"]
  let say := ["long got = picked.id();", "println(\"{got}\");"]
  [ .undecided "branch_ternary_interface_first" namedDecls
      (values ++ ["bool first = false;", "Named picked = first ? wrapped : d;"] ++ say) [.exact "41"],
    .undecided "branch_match_interface_first" namedDecls
      (values ++ ["int key = 2;", "Named picked = match (key) { 1 => wrapped, _ => d, };"] ++ say) [.exact "41"],
    .undecided "branch_ternary_struct_first" namedDecls
      (values ++ ["bool first = false;", "Named picked = first ? d : wrapped;"] ++ say) [.exact "52"],
    .undecided "branch_match_struct_first" namedDecls
      (values ++ ["int key = 2;", "Named picked = match (key) { 1 => d, _ => wrapped, };"] ++ say) [.exact "52"] ]

/-- メソッド `via` の中で `self` を使い、レシーバの `id` の値を返す検査（`more` は、メソッドより前に置く宣言） -/
def selfCase (word : String) (lines : List String) (more : List String := []) : ExecCase :=
  .undecided s!"self_{word}" (namedDecls ++ more ++ ["impl Dog { long via() { " ++ " ".intercalate lines ++ " } }"])
    ["Dog d = Dog{n: 4, m: 1};", "long got = d.via();", "println(\"{got}\");"] [.exact "41"]

/-- メソッドの中の `self` を、インターフェースの位置へ書く検査 -/
def selfCases : List ExecCase := [
  selfCase "init" ["Named k = self;", "return k.id();"],
  selfCase "as" ["Named k = self as Named;", "return k.id();"],
  -- 前の値は別の構造体なので、代入が値の中身だけを書き換えると、別の構造体の実装が呼ばれる
  selfCase "assign" ["Cat c = Cat{a: 5, b: 2};", "Named k = c;", "k = self;", "return k.id();"],
  selfCase "arg" ["return ask_named(self);"] ["long ask_named(Named k) { return k.id(); }"],
  selfCase "field" ["Holder h = Holder{held: self};", "return h.held.id();"] ["struct Holder { Named held; }"],
  selfCase "push" ["Named[] ks = [];", "ks.push(self);", "Named k = ks[0];", "return k.id();"],
  selfCase "array_literal" ["Named[1] ks = [self];", "return ks[0].id();"],
  .undecided "self_ret" (namedDecls ++ ["impl Dog { Named via() { return self; } }"])
    ["Dog d = Dog{n: 4, m: 1};", "Named k = d.via();", "long got = k.id();", "println(\"{got}\");"] [.exact "41"],
  -- インターフェースへのポインタの位置
  selfCase "pointer" ["Named* p = self;", "return p->id();"] ]

/-- `self` のアドレスを、インターフェースへのポインタの位置へ書く検査 -/
def selfAddress : ExecCase :=
  { name := "self_pointer_address"
    decls := ["interface Marked { long mark(); }", "struct Fox { long n; long m; }",
      "impl Fox for Marked { long mark() { return self.n * 10 + self.m; } }", "impl Fox { long via() { Marked* p = &self; return p->mark(); } }"]
    body := ["Fox f = Fox{n: 4, m: 1};", "long got = f.via();", "println(\"{got}\");"]
    expect := [.exact "41"] }

/-- 受理するかどうかを文書が決めていない書き方の検査 -/
def undecidedCases : List ExecCase := branchCases ++ selfCases

#guard undecidedCases.length == 13

end CmVerify.Items.Cm.Conv09
