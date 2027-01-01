import CmVerify.Items.Cm.Op15.Unions

/-!
# CM-OP-15 の、変種を型の別名で書いたユニオンの検査

ユニオンの宣言の変種を、`typedef` で付けた型の別名で書く（`typedef Count = int;` の後の `typedef AU = Count | Label | Spot | Row;`）。

- 別名の元の型は、整数、`string`、`Eq` を導出した構造体、スライスの4つである
- 別名を使うのは、ユニオンの宣言だけである（値は、元の型の変数に入れてから、ユニオンへ変換する）
- 値どうしを、`Unions.lean` と同じ3つの分け方（同じ変種で同じ値、同じ変種で違う値、違う変種）で比べる
- ユニオンは、2つ用意する
  - `AU` は、4つの変種の全てを別名で書く
  - `AN` は、`null` の変種の後に、整数の別名で書いた変種を置く（整数の値が、`null` の変種の値と取り違えられないことを確かめる）

別名は、元の型の別の名前なので、期待値は、元の型で書いたユニオンと同じ規則（タグの一致と、アクティブな変種の中身の比較）で求める。
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- 型の別名と、元の型の変種 -/
def aliasBases : List (String × Arm) :=
  [("Count", intArm "int" 32), ("Label", textArm), ("Spot", ptArm), ("Row", sliceArm)]

/-- 型の別名の宣言 -/
def aliasDecl (b : String × Arm) : String := s!"typedef {b.1} = {b.2.ty};"

/-- 型の別名で書いた変種（ゼロ値は、元の型と同じ） -/
def aliasArm (b : String × Arm) : Arm := { ty := b.1, label := b.1, zero := b.2.zero }

/-- 変種を型の別名で書いたユニオン（値は、どの変種にも2つずつ用意する） -/
def aliasSubject : Subject :=
  { name := "AU"
    structs := [ptDecl] ++ aliasBases.map aliasDecl
    arms := aliasBases.map aliasArm
    samples := [
      intSample 0 "int" 32 1, intSample 0 "int" 32 2, textSample 1 "" "a", textSample 1 "b" "",
      ptSample 2 1 2, ptSample 2 1 3, sliceSample 3 [1, 2], sliceSample 3 [1, 3] ] }

/-- `null` の変種の後に、整数の別名で書いた変種を置いたユニオン -/
def aliasNullSubject : Subject :=
  { name := "AN"
    structs := (aliasBases.take 1).map aliasDecl
    arms := [nullArm] ++ (aliasBases.take 1).map aliasArm
    samples := [nullSample 0, intSample 1 "int" 32 1, intSample 1 "int" 32 2] }

/-- 変種を型の別名で書いたユニオン -/
def aliasSubjects : List Subject := [aliasSubject, aliasNullSubject]

/-- 変種を型の別名で書いたユニオンの、値どうしの検査 -/
def aliasCases : List ExecCase := aliasSubjects.flatMap pairCasesOf

-- 宣言は、構造体、型の別名、ユニオンの順に並ぶ
#guard aliasBases.map aliasDecl ==
  ["typedef Count = int;", "typedef Label = string;", "typedef Spot = Pt;", "typedef Row = int[];"]
#guard aliasSubject.typedefDecl == "typedef AU = Count | Label | Spot | Row;"
#guard aliasSubject.decls.take 6 == [ptDecl] ++ aliasBases.map aliasDecl ++ [aliasSubject.typedefDecl]
#guard aliasNullSubject.typedefDecl == "typedef AN = null | Count;"
#guard aliasNullSubject.decls.take 2 == ["typedef Count = int;", aliasNullSubject.typedefDecl]
-- 別名を使うのは、ユニオンの宣言だけである（値を作る関数と、比べる関数には、別名が出ない）
#guard aliasSubjects.all fun s =>
  aliasBases.all fun (n, _) =>
    (s.decls.drop (s.structs.length + 1)).all fun d => !hasPart d n
-- どの値も、変種の番号が変種の数より小さい
#guard aliasSubjects.all fun s => (List.range s.size).all fun i => (s.sample i).tag < s.arms.length
-- `AU` のどの値も、元の型の変数を作る文で始まる
#guard (List.range aliasSubject.size).all fun i =>
  let x := aliasSubject.sample i
  [x.make "v", x.alt "v"].all fun stmts =>
    (stmts.headD "").startsWith s!"{(aliasBases.getD x.tag default).2.ty} v"
-- どの2つの値も、互いに違う値である（番号が同じことと、値が等しいことが一致する）
#guard aliasSubjects.all fun s =>
  (allPairs s.size).all fun (i, j) =>
    let r := Variant.eq (s.value i) (s.value j)
    !r.unspec && r.val == (i == j)
-- `AU` は、どの変種にも値が2つある
#guard (List.range aliasSubject.arms.length).all fun t => (aliasSubject.ofArm t).length == 2
-- 分け方は、全ての組を、重なりなく分ける（並びは、同じ変種で同じ値、同じ変種で違う値、違う変種の数）
#guard PairClass.all.map (fun c => (aliasSubject.pairs c).length) == [8, 8, 48]
#guard PairClass.all.map (fun c => (aliasNullSubject.pairs c).length) == [3, 2, 4]
-- 同じ変種で同じ値の組は `==` が真で、ほかの組は偽である（`!=` は、その逆になる）
#guard aliasSubjects.all fun s =>
  PairClass.all.all fun c =>
    (pairCase s .eq c).expect.all (fun l => l.text == (if c == .same then "true true true" else "false false false")) &&
    (pairCase s .ne c).expect.all (fun l => l.text == (if c == .same then "false false false" else "true true true"))
#guard aliasCases.map (·.name) == [
  "pair_eq_AU_same", "pair_eq_AU_differ", "pair_eq_AU_cross",
  "pair_ne_AU_same", "pair_ne_AU_differ", "pair_ne_AU_cross",
  "pair_eq_AN_same", "pair_eq_AN_differ", "pair_eq_AN_cross",
  "pair_ne_AN_same", "pair_ne_AN_differ", "pair_ne_AN_cross" ]
#guard aliasSubject.branch false 4 == "Pt v4 = Pt{x: 1, y: 2}; return v4 as AU;"
#guard aliasSubject.branch true 6 == "int[] v6 = []; v6.push(1); v6.push(2); return v6 as AU;"
#guard aliasNullSubject.branch false 0 == "return null as AN;"
#guard aliasNullSubject.branch false 2 == "int v2 = 2; return v2 as AN;"

end CmVerify.Items.Cm.Op15
