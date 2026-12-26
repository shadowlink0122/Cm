import CmVerify.Items.Cm.Mem09.Checks

/-!
# CM-MEM-09 の、ジェネリックenumの検査

`Option<T>`、`Result<T, E>`、利用者が定義したジェネリックenumについて、入れた値がそのまま取り出せることを確かめる。
大きさとバイトの並びは、文書が定めていないので、値を期待値にしない。

今の `cm` で誤る形は、検査ごとに別のプログラムにする。

- 8バイトを超えるペイロードを入れる型と同じenumが、構造体のフィールドの型に現れるプログラム（`beside_`、`field_`）
- 8バイトを超えるペイロードを持つ型のスライス（`slice_`）
- `__sizeof__` と、実際の要素の間隔の一致（`agree_`）と、`__sizeof__` で領域を確保する `Vector` の要素（`vector_`）

8バイトを超えるペイロードを入れるプログラムと、構造体のフィールドに同じenumを置くプログラムは、まとまりを分ける。
-/

namespace CmVerify.Items.Cm.Mem09

open CmVerify.Gen

/-- 組み込みの `Option<T>` -/
def option (tag : String) (k : Kind) : Sum :=
  { tag, name := "Option", ty := s!"Option<{k.ty}>", arms := [("Some", some k), ("None", none)], declare := false }

/-- 組み込みの `Result<T, E>` -/
def result (tag : String) (k err : Kind) : Sum :=
  { tag, name := "Result", ty := s!"Result<{k.ty}, {err.ty}>", arms := [("Ok", some k), ("Err", some err)], declare := false }

/-- 利用者が定義したジェネリックenum（型引数を、2つのバリアントで使う） -/
def maybe (tag : String) (k : Kind) : Sum :=
  { tag, name := "Maybe", ty := s!"Maybe<{k.ty}>", arms := [("Nothing", none), ("Just", some k), ("Again", some k)]
    decl := some "enum Maybe<T> { Nothing, Just(T), Again(T) }" }

def optTiny : Sum := option "opttiny" tiny
def optLong : Sum := option "optlong" long
def optText : Sum := option "opttext" text
def resText : Sum := result "restext" double text
def mayLong : Sum := maybe "maylong" long
def optBig : Sum := option "optbig" triple
def resBig : Sum := result "resbig" mixed text
def mayBig : Sum := maybe "maybig" trio
/-- enumをペイロードに持つ `Option`（入れ子の内側は、ジェネリックでないenumである） -/
def optEnum : Sum := option "optenum" s12.kind
def optTone : Sum := option "opttone" tone
def optArray : Sum := option "optarray" (array "int3" "Int3" int 3)

/-- 8バイト以下のペイロードの検査 -/
def smallCases : List ExecCase :=
  [optTiny, optTone].map (·.valueCase) ++ [optLong.valueCase, optLong.literalCase, optLong.reuseCase, optLong.sliceCase, optLong.fieldCase] ++
    [optText.valueCase, optText.sliceCase, optText.fieldCase] ++ [resText.valueCase, resText.reuseCase, resText.arrayCase, resText.fieldCase, resText.callCase] ++
    [mayLong.valueCase, mayLong.arrayCase, mayLong.sliceCase]

/-- 8バイトを超えるペイロードの検査 -/
def bigCases : List ExecCase :=
  [optBig.valueCase, optBig.literalCase, optBig.reuseCase, optBig.arrayCase, optBig.callCase] ++ [resBig.valueCase, resBig.reuseCase, resBig.callCase] ++
    [mayBig.valueCase, mayBig.arrayCase] ++ [optEnum, optArray].map (·.valueCase)

/-- 同じenumの別の具体化をフィールドに持つ構造体を、同じプログラムに置いて、大きいペイロードの値を取り出す -/
def besideCase (e other : Sum) : ExecCase :=
  let base := e.valueCase
  { name := s!"beside_{e.tag}", decls := other.kind.base ++ [s!"struct Beside \{ {other.ty} v; int id; }"] ++ base.decls
    body := [s!"Beside b = Beside\{v: {other.gen "0"}, id: 7};", out s!"{other.view "b.v"} + \" \{b.id}\""] ++ base.body
    expect := [.exact s!"{other.shown 0} 7"] ++ base.expect }

/-- `__sizeof__` と、配列の要素の間隔が同じであること（大きさの値は規定しない） -/
def agreeCase (e : Sum) : ExecCase :=
  e.test "agree" [] [s!"{e.ty}[3] arr = {e.genList [0, 1, 2]};", out s!"\"\{((&arr[1]) as long - (&arr[0]) as long) == (__sizeof__({e.ty}) as long)}\"", out (e.view "arr[1]")]
    ["true", e.shown 1]

/-- `Vector` の要素（`Vector` は、`__sizeof__` で要素の領域を確保する） -/
def vectorCase (e : Sum) : ExecCase :=
  { e.test "vector" []
      [s!"Vector<{e.ty}> v;", s!"for (int k = 0; k < 12; k++) \{ {e.ty} x = {e.gen "k"}; v.push(x); }",
       s!"for (int k = 0; k < 12; k++) \{ {e.ty}* p = v.get(k); println({e.view "*p"}); }"]
      ((List.range 12).map e.shown) with imports := ["std::collections::vector::Vector"] }

/-- 今の `cm` で誤る形の検査（1件ずつ、別のプログラムにする） -/
def genericOdd : List ExecCase :=
  [besideCase optBig (option "optint" int), besideCase resBig (result "resint" int text), besideCase mayBig (maybe "mayint" int), optBig.fieldCase,
   optBig.sliceCase, resBig.sliceCase, mayBig.sliceCase, agreeCase (option "optint" int), agreeCase optBig, vectorCase (option "optint" int)]

end CmVerify.Items.Cm.Mem09
