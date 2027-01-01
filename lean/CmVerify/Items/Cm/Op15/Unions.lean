import CmVerify.Items.Cm.Op15.Kinds

/-!
# CM-OP-15 の、ユニオンの値どうしの `==` と `!=` の検査

ユニオンの型ごとに、値の全ての組を比べる。

- 組は、次の3つに分けて、別々の検査にする
  - `same`: 同じ変種で、同じ値（右の値は、別の作り方で作る）
  - `differ`: 同じ変種で、違う値
  - `cross`: 違う変種（ビットの並びが同じになる値の組を含む）
- 1つの組につき、仮引数で受け取って比べた結果、ローカル変数どうしを比べた結果、配列の要素に入れてから比べた結果を、1行に並べて出力する
- 値は、番号を受け取る関数で作り、番号は、関数の中の表からループで渡す
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- 値の組の分け方 -/
inductive PairClass where
  /-- 同じ変種で、同じ値 -/
  | same
  /-- 同じ変種で、違う値 -/
  | differ
  /-- 違う変種 -/
  | cross
  deriving Repr, BEq, DecidableEq, Inhabited

namespace PairClass

/-- 名前（検査の名前に使う） -/
def name : PairClass → String
  | .same => "same"
  | .differ => "differ"
  | .cross => "cross"

/-- 説明 -/
def note : PairClass → String
  | .same => "同じ変種で同じ値"
  | .differ => "同じ変種で違う値"
  | .cross => "違う変種"

/-- 全ての分け方 -/
def all : List PairClass := [.same, .differ, .cross]

end PairClass

/-- 分け方 `c` に入る、値の番号の組 -/
def Subject.pairs (s : Subject) (c : PairClass) : List (Nat × Nat) :=
  (allPairs s.size).filter fun (i, j) =>
    match c with
    | .same => i == j
    | .differ => i != j && (s.sample i).tag == (s.sample j).tag
    | .cross => (s.sample i).tag != (s.sample j).tag

/--
値の組を順に作って比べる、検査の本体。

左の値は `mk_<型>` で、右の値は `mk_<型>_alt` で作る（別々の呼び出しで作る）。
-/
def pairBody (s : Subject) (rel : Rel) (ps : List (Nat × Nat)) : List String := [
  intTable "ls" (ps.map (·.1)),
  intTable "rs" (ps.map (·.2)),
  s!"for (int p = 0; p < {ps.length}; p++) \{",
  s!"    {s.name} x = {s.makeName false}(ls[p]);",
  s!"    {s.name} y = {s.makeName true}(rs[p]);",
  s!"    {s.name}[2] box = [x, y];",
  "    " ++ printExprs [s!"{s.cmpName rel}(x, y)", s!"x {rel.symbol} y", s!"box[0] {rel.symbol} box[1]"],
  "}" ]

#guard pairBody isSubject .eq [(0, 1)] == [
  "int[1] ls = [0];",
  "int[1] rs = [1];",
  "for (int p = 0; p < 1; p++) {",
  "    IS x = mk_IS(ls[p]);",
  "    IS y = mk_IS_alt(rs[p]);",
  "    IS[2] box = [x, y];",
  "    println(\"{eq_IS(x, y)} {x == y} {box[0] == box[1]}\");",
  "}" ]

/-- ユニオン `s` の値どうしを、分け方 `c` の全ての組について比べる検査 -/
def pairCase (s : Subject) (rel : Rel) (c : PairClass) : ExecCase :=
  let ps := s.pairs c
  { name := s!"pair_{rel.name}_{s.name}_{c.name}"
    decls := s.decls
    body := pairBody s rel ps
    expect := ps.map fun (i, j) =>
      resultLine (rel.eval (s.value i) (s.value j)) 3
        s!"{s.name} の {(s.sample i).note} と {(s.sample j).note} の {rel.symbol}（{c.note}）" }

/-- ユニオン `s` の値どうしの検査（組が1つも無い分け方は、検査にしない） -/
def pairCasesOf (s : Subject) : List ExecCase :=
  Rel.all.flatMap fun rel => PairClass.all.filterMap fun c =>
    if (s.pairs c).isEmpty then none else some (pairCase s rel c)

-- 分け方は、全ての組を、重なりなく分ける
#guard allSubjects.all fun s =>
  ((PairClass.all.map fun c => (s.pairs c).length).foldl (· + ·) 0) == s.size * s.size
-- どのユニオンにも、3つの分け方の全てに組がある
#guard allSubjects.all fun s => PairClass.all.all fun c => !(s.pairs c).isEmpty
-- 同じ変種で同じ値の組は `==` が真で、ほかの組は偽である（`!=` は、その逆になる）
#guard allSubjects.all fun s => PairClass.all.all fun c =>
  (pairCase s .eq c).expect.all (fun l => l.text == (if c == .same then "true true true" else "false false false")) &&
  (pairCase s .ne c).expect.all (fun l => l.text == (if c == .same then "false false false" else "true true true"))
-- ビットの並びが同じで変種の違う組が、違う変種の組に入っている（`true` と `'\x01'` と `1`、`tiny` の `-1` と `utiny` の `255`、`'a'` と `97`）
#guard (flagSubject.pairs .cross).contains (0, 1) && (flagSubject.pairs .cross).contains (0, 2) &&
  (flagSubject.pairs .cross).contains (6, 7) && (numSubject.pairs .cross).contains (8, 9) &&
  (numSubject.pairs .cross).contains (4, 6)
-- 同じ変種で、下位のビットだけが同じ値の組が、同じ変種で違う値の組に入っている（`short` の `1` と `257`、`long` の `1` と `4294967297`）
#guard (numSubject.pairs .differ).contains (2, 16) && (numSubject.pairs .differ).contains (6, 17)

end CmVerify.Items.Cm.Op15
