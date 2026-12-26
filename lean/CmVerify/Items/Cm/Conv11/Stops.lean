import CmVerify.Items.Cm.Conv11.Places

/-!
# CM-CONV-11 の、有効でない変種の取り出し（実行時パニック）

有効でない変種を `as` で取り出すと、実行時パニックで止まることを確かめる。
どの検査も、1つのプログラムにして動かす。

- 取り出しの前の行（`before`）は出力され、後の行は出力されない
- 取り出しの前の行の次に、実行時パニックの行が出力される
  - 文面を定めた仕様の文は無いので、行が `invalid union cast` を含むことだけを確かめる
  - 出力先を定めた仕様の文も無いが、止まるまでの標準出力の行は、全てを照合するので、今の出力先（標準出力）の行として確かめる
- 終了コードは、`0` でないことだけを確かめる（終了コードの値を定めた仕様の文は無い）
- 取り出した値は、必ず出力に使う（使わない取り出しは、別の検査で確かめる）
-/

namespace CmVerify.Items.Cm.Conv11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Union

/-- 実行時パニックの文面のうち、照合する部分 -/
def panicMark : String := "invalid union cast"

/-- 実行時パニックで出力される行（文面の全体は、規定しない） -/
def panicLine : Line :=
  Line.unspec ("「" ++ panicMark ++ "」を含む行（実行時パニックの文面の全体は、規定しない）")
    (fun l => hasPart l panicMark) "有効でない変種を取り出したときの、実行時パニック"

/-- 実行時パニックで止まる検査の、出力されるはずの行 -/
def panicExpect : List Line := [Line.exact "before" "取り出しの前の行", panicLine]

/-- 取り出した値を使う文に挟んだ、取り出しの文（`target` は、ユニオンの値の式） -/
def takeLines (sub : Subject) (t : Ty) (target : String) : List String :=
  ["println(\"before\");", tyName t ++ " x = " ++ target ++ " as " ++ sub.armName t ++ ";", sayValue t "x", "println(\"after\");"]

/-- 実行時パニックになる組（ユニオンの型、入れておく値、取り出す変種の型） -/
def stopTargets : List (Subject × Sample × Ty) :=
  [ (uTri, sText "hello" "hello", .int .int), (uTri, sText "hello" "hello", .bool),
    (uTri, sInt .int 42, .text), (uTri, sInt .int 42, .bool),
    (uTri, sBool true, .text), (uTri, sBool true, .int .int),
    (uNum, sInt .int 2147483647, .int .long), (uNum, sInt .long (-9223372036854775808), .int .int),
    (uNum, sInt .tiny (-1), .int .utiny),
    (uMix, sChar 122 (some "'z'"), .bool), (uMix, sFloat .float "1p5" "1.5" bitsF15, .float .double),
    (uMix, sFloat .double "0p1" "0.1" bitsD01, .float .float), (uMix, sText "five" "five", .int .char),
    (uUf, sFloat .ufloat "1p5" "1.5" bitsF15, .float .float),
    (uAgg, sPt 3 (-4), .record "Trio"), (uAgg, sTrio 1 (-2) 9000000000, .record "Pt"),
    (uAgg, sSlice "three" [7, 8, 9], .pointer (.int .int)), (uAgg, sPointer .int 31, .slice (.int .int)),
    (uAgg, sNull, .record "Pt"),
    (uNu, sNull, .int .int),
    (uIl, sInt .int 5, .int .long), (uIl, sInt .long 5, .int .int),
    (uIu, sInt .int (-1), .int .uint),
    (uNi, sInt .int 6161, .face "Named"), (uNi, sNamed 77, .int .int),
    (uAv, sText "arr" "arr", .array (.int .int) 3),
    (uInT, sNull, .text), (uInT, sText "inl" "inl", .int .int) ]

/-- 実行時パニックで止まる検査の名前の、組を表す部分 -/
def stopKey (sub : Subject) (s : Sample) (t : Ty) : String := sub.key ++ "_" ++ s.word ++ "_as_" ++ tyKey t

/-- 説明 -/
def stopWhat (sub : Subject) (s : Sample) (t : Ty) : String := about sub s ++ " を " ++ tyName t ++ " で取り出す"

/-- ローカル変数から、有効でない変種を取り出す検査 -/
def stopCase (sub : Subject) (s : Sample) (t : Ty) : ExecCase :=
  { name := "panic_local_" ++ stopKey sub s t
    decls := sub.decls
    body := sub.enter s ++ takeLines sub t "u"
    expect := panicExpect
    ending := .abort [] }

/-- 仮引数で受け取った値から、有効でない変種を取り出す検査（取り出しは、呼び出した関数の中で起こる） -/
def stopParamCase (sub : Subject) (s : Sample) (t : Ty) : ExecCase :=
  { name := "panic_param_" ++ stopKey sub s t
    decls := sub.decls ++ [sub.getDecl t]
    body := sub.enter s ++
      ["println(\"before\");", "println(\"" ++ tyName t ++ "=\" + " ++ sub.getFn t ++ "(u) + \";\");", "println(\"after\");"]
    expect := panicExpect
    ending := .abort [] }

/-- 場所に置いた値から、有効でない変種を取り出す検査 -/
def stopPlaceCase (pl : Place) (sub : Subject) (s : Sample) (t : Ty) : ExecCase :=
  let (decls, setup, target) := placeParts pl sub s
  { name := "panic_" ++ pl.word ++ "_" ++ stopKey sub s t
    decls
    body := setup ++ takeLines sub t target
    expect := panicExpect
    ending := .abort [] }

/-- メソッドの中の `self` のフィールドから、有効でない変種を取り出す検査 -/
def stopSelfCase (sub : Subject) (s : Sample) (t : Ty) : ExecCase :=
  { name := "panic_self_" ++ stopKey sub s t
    decls := sub.decls ++ [sub.makerDecl s, holdDecl sub, selfDecl sub]
    body := sub.keep ++
      [ holdName sub ++ " h = " ++ holdLit sub 11 (sub.makerFn s ++ "()") 22 ++ ";",
        "println(\"before\");", "println(\"" ++ tyName t ++ "=\" + h.get_" ++ tyKey t ++ "() + \";\");", "println(\"after\");" ]
    expect := panicExpect
    ending := .abort [] }

/-- 場所ごとの検査に使う組（場所の番号で、2つの組を交互に使う） -/
def stopPlaceTargets : List (Subject × Sample × Ty) :=
  [(uTri, sInt .int 42, .text), (uAgg, sSlice "three" [7, 8, 9], .record "Pt")]

/-- 実行時パニックを確かめる場所（プログラムの数を抑えるために、場所の一部だけで確かめる） -/
def stopPlaces : List Place :=
  places.filter fun pl => ["ret", "field", "elem", "global", "deref", "rows"].contains pl.word

/-- 場所ごとの、実行時パニックで止まる検査 -/
def stopPlaceCases : List ExecCase :=
  stopPlaces.zipIdx.filterMap fun (pl, i) =>
    (stopPlaceTargets[i % 2]?).map fun (sub, s, t) => stopPlaceCase pl sub s t

/--
取り出した値を使わない検査。
取り出した値を使わなくても、有効でない変種の取り出しは、実行時パニックになる（取り出しの文が実行されるので）。
-/
def stopUnusedCase (sub : Subject) (s : Sample) (t : Ty) : ExecCase :=
  { name := "panic_unused_" ++ stopKey sub s t
    decls := sub.decls
    body := sub.enter s ++
      ["println(\"before\");", tyName t ++ " x = u as " ++ sub.armName t ++ ";", "println(\"after\");"]
    expect := panicExpect
    ending := .abort [] }

/-- 取り出した値を使わない検査の組 -/
def stopUnusedTargets : List (Subject × Sample × Ty) := [(uTri, sInt .int 42, .text), (uNu, sNull, .int .int)]

/-- 実行時パニックで止まる検査の全て -/
def stopCases : List ExecCase :=
  stopTargets.map (fun (sub, s, t) => stopCase sub s t) ++
  [ stopParamCase uTri (sText "hello" "hello") (.int .int), stopParamCase uAgg (sPt 3 (-4)) (.slice (.int .int)),
    stopSelfCase uTri (sBool true) (.int .int) ] ++
  stopPlaceCases ++
  stopUnusedTargets.map fun (sub, s, t) => stopUnusedCase sub s t

-- 実行時パニックを期待する組は、どれも、意味論の定義で実行時パニックになる組である
#guard (stopTargets ++ stopPlaceTargets ++ stopUnusedTargets).all fun (sub, s, t) => takenOf sub s t == some .panic
#guard takenOf uTri (sText "hello" "hello") (.int .int) == some .panic && takenOf uAgg (sPt 3 (-4)) (.slice (.int .int)) == some .panic
#guard takenOf uTri (sBool true) (.int .int) == some .panic
-- 取り出す型は、どれも、ユニオンの変種の型である（変種に無い型の取り出しは、コンパイルエラーの検査で確かめる）
#guard stopTargets.all fun (sub, _, t) => !sub.ty.lacks t
-- どの検査も、単独のプログラムにして動かす
#guard stopCases.all (·.alone)
-- 場所ごとの検査は、6つの場所で確かめる
#guard stopPlaceCases.length == 6
-- 取り出した値を使わない検査のほかは、取り出した値を出力に使う
#guard stopCases.all fun c => c.name.startsWith "panic_unused_" || c.body.any fun l => hasPart l "println(\"" && hasPart l "=\" + "
-- 実行時パニックの行の判定は、今の文面を受け付け、取り出しの前後の行を受け付けない
#guard panicLine.accepts "invalid union cast: active variant does not match target type" &&
  !panicLine.accepts "before" && !panicLine.accepts "after" && !panicLine.accepts ""

#guard (stopCase uTri (sInt .int 42) .text).body ==
  ["int s = 42;", "Tri u = s as Tri;", "println(\"before\");", "string x = u as string;",
   "println(\"string=\" + \"[{x}]\" + \";\");", "println(\"after\");"]

end CmVerify.Items.Cm.Conv11
