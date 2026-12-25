import CmVerify.Items.Cm.Conv11.Rejects

/-!
# CM-CONV-11 の、表の形にならない検査

- チュートリアルのコードの例を、そのまま動かす検査
- 取り出した値が、ユニオンの変数と独立であることを確かめる検査
- 型の別名を、`is` と `as` の対象に書く検査（ユニオンの変種は、元の型で書く）
- 今のコンパイラで誤った結果になる形の検査（検査ごとに、別のまとまりにする）
  - 型の別名で書いた変種を持つユニオン
  - enumの変種を持つユニオン
  - 値を1つも作らない構造体を、変種に持つユニオン
  - 同じ種類の型（要素の型の違うスライス、指す先の違うポインタ、長さの違う固定長の配列）の変種を、2つ持つユニオン
  - ジェネリック構造体を特殊化した型を、変種に持つユニオン
  - `null`、スライス、固定長の配列、型の別名を書いた型パターン
-/

namespace CmVerify.Items.Cm.Conv11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Union

/-- `docs/tutorials/ja/types/typedef.md` の「ユニオン型」のコードの例 -/
def tutUnionSource : String := "\n".intercalate [
  "import std::io::println;",
  "",
  "// 複数の型を持てるユニオン型を定義",
  "typedef Value = string | int | bool;",
  "",
  "int main() {",
  "    // ユニオン型の変数に異なる型の値を格納",
  "    Value v1 = \"hello\" as Value;",
  "    Value v2 = 42 as Value;",
  "    Value v3 = true as Value;",
  "",
  "    // as で元の型に戻す",
  "    string s = v1 as string;",
  "    int n = v2 as int;",
  "    bool b = v3 as bool;",
  "",
  "    println(\"s={s}, n={n}, b={b}\");",
  "    // 出力: s=hello, n=42, b=true",
  "    return 0;",
  "}",
  "" ]

/-- `docs/tutorials/ja/types/typedef.md` の「実行時型判別」の、`is` のコードの例 -/
def tutIsSource : String := "\n".intercalate [
  "import std::io::println;",
  "",
  "typedef Value = int | string;",
  "",
  "int main() {",
  "    Value v = 42;",
  "",
  "    if (v is int) {",
  "        int n = v as int;",
  "        println(\"int: {n}\");",
  "    }",
  "",
  "    v = \"hello\";",
  "    bool s = v is string;",
  "    println(\"is string: {s}\");",
  "    // 出力: int: 42 / is string: true",
  "    return 0;",
  "}",
  "" ]

/-- `docs/tutorials/ja/types/typedef.md` の「実行時型判別」の、型パターンのコードの例 -/
def tutMatchSource : String := "\n".intercalate [
  "import std::io::println;",
  "",
  "typedef Value = int | string | bool;",
  "",
  "int main() {",
  "    Value v = 42;",
  "    match (v) {",
  "        int i => println(\"int: {i}\"),",
  "        string s => println(\"str: {s}\"),",
  "        bool b => println(\"bool: {b}\"),",
  "        _ => println(\"other\"),",
  "    }",
  "    // 出力: int: 42",
  "    return 0;",
  "}",
  "" ]

/-- `docs/tutorials/ja/types/typedef.md` の「ユニオン型の配列（タプル的な使い方）」のコードの例 -/
def tutArraySource : String := "\n".intercalate [
  "import std::io::println;",
  "",
  "typedef Value = string | int | bool;",
  "",
  "int main() {",
  "    // 異なる型の値を一つの配列にまとめる（タプル的な使い方）",
  "    Value[3] data = [",
  "        \"test\" as Value,",
  "        999 as Value,",
  "        true as Value",
  "    ];",
  "",
  "    // インデックスで取り出してキャスト",
  "    string s = data[0] as string;",
  "    int n = data[1] as int;",
  "    bool b = data[2] as bool;",
  "",
  "    println(\"s={s}, n={n}, b={b}\");",
  "    // 出力: s=test, n=999, b=true",
  "    return 0;",
  "}",
  "" ]

/-- `docs/tutorials/ja/advanced/slices.md` の「ユニオン型のスライス」のコードの例 -/
def tutSliceSource : String := "\n".intercalate [
  "import std::io::println;",
  "",
  "typedef Value = int | string;",
  "",
  "int main() {",
  "    Value[] vals = [];",
  "    vals.push(42 as Value);",
  "    vals.push(\"hello\" as Value);",
  "",
  "    int n = vals[0] as int;",
  "    string s = vals[1] as string;",
  "    println(\"n={n} s={s}\");",
  "    return 0;",
  "}",
  "" ]

/-- `string | int | bool`（「ユニオン型」と「ユニオン型の配列」の例の `Value`） -/
def docTri : UnionTy := { arms := [.text, .int .int, .bool] }

/-- `int | string`（「実行時型判別」の `is` の例と、「ユニオン型のスライス」の例の `Value`） -/
def docIs : UnionTy := { arms := [.int .int, .text] }

/-- `int | string | bool`（「実行時型判別」の型パターンの例の `Value`） -/
def docIsb : UnionTy := { arms := [.int .int, .text, .bool] }

/-- チュートリアルの例が出力する、値の表記（文字列は、そのまま出力される） -/
def plainText : Val → String
  | .text s => s
  | v => valText v

/-- 値 `v` を入れたユニオンから、型 `t` で取り出した値の表記（取り出せなければ、誤りの目印） -/
def docTaken (u : UnionTy) (v : Val) (t : Ty) : String :=
  match (wrap u v).bind fun x => take u x t with
  | some (.value w) => plainText w
  | _ => missing

/-- 値 `v` を入れたユニオンの、型 `t` についての `is` の結果 -/
def docHolds (u : UnionTy) (v : Val) (t : Ty) : Option Bool := (wrap u v).bind fun x => holds u x t

/-- `s=…, n=…, b=…` の形の行（`string | int | bool` へ入れた3つの値を、それぞれの型で取り出す） -/
def triLine (s : String) (n : Int) (b : Bool) : String :=
  "s=" ++ docTaken docTri (.text s) .text ++ ", n=" ++ docTaken docTri (.int .int n) (.int .int) ++ ", b=" ++
    docTaken docTri (.bool b) .bool

/-- チュートリアルの型パターンの例の、アームの並び（`int i`、`string s`、`bool b`、`_`）と、アームが出力する行の先頭 -/
def docArms : List (Arm × String) :=
  [({ pat := .ty (.int .int) }, "int: "), ({ pat := .ty .text }, "str: "), ({ pat := .ty .bool }, "bool: "),
   ({ pat := .wild }, "other")]

/-- チュートリアルの型パターンの例が出力する行 -/
def docMatchLine (v : Val) : String :=
  match (wrap docIsb v).map fun x => choose docIsb x (docArms.map (·.1)) with
  | some (.arm i bound) =>
    match docArms[i]?, bound with
    | some (_, head), some w => head ++ plainText w
    | some (_, head), none => head
    | none, _ => missing
  | _ => missing

/-- チュートリアルのコードの例を、そのまま動かす検査 -/
def documentCases : List ExecCase :=
  [ { name := "tut_union", whole := some tutUnionSource
      expect := [.exact (triLine "hello" 42 true) "as で入れた3つの値を、それぞれの型で取り出した値"] },
    { name := "tut_is", whole := some tutIsSource
      expect :=
        (if docHolds docIs (.int .int 42) (.int .int) == some true then
          [Line.exact ("int: " ++ docTaken docIs (.int .int 42) (.int .int)) "is int が真のときに取り出した値"]
         else []) ++
        [ .exact ("is string: " ++ ((docHolds docIs (.text "hello") .text).map boolText).getD missing)
            "文字列を代入した後の is string" ] },
    { name := "tut_match", whole := some tutMatchSource
      expect := [.exact (docMatchLine (.int .int 42)) "型パターンで選ばれたアームの出力"] },
    { name := "tut_array", whole := some tutArraySource
      expect := [.exact (triLine "test" 999 true) "配列の要素から取り出した3つの値"] },
    { name := "tut_slice", whole := some tutSliceSource
      expect :=
        [ .exact ("n=" ++ docTaken docIs (.int .int 42) (.int .int) ++ " s=" ++ docTaken docIs (.text "hello") .text)
            "スライスの要素から取り出した2つの値" ] } ]

-- チュートリアルが書いている出力と同じである
#guard (documentCases.map fun c => c.expect.map (·.text)) ==
  [["s=hello, n=42, b=true"], ["int: 42", "is string: true"], ["int: 42"], ["s=test, n=999, b=true"], ["n=42 s=hello"]]

/-- 値 `s` を、変数 `t` へ入れてから、ユニオンの変数 `u` へ代入する文（`null` は、そのまま代入する） -/
def assignAgain (sub : Subject) (s : Sample) : List String :=
  if s.var then [tyName s.ty ++ " t = " ++ s.expr ++ ";", "u = t as " ++ sub.castTo ++ ";"]
  else ["u = null as " ++ sub.castTo ++ ";"]

/--
取り出した後で、ユニオンの変数へ別の値を入れても、取り出した変数の値は変わらないことを確かめる検査。
2つの変換の間に、出力の文を挟む。
-/
def afterCase (sub : Subject) (first second : Sample) : ExecCase :=
  { name := "indep_after_" ++ sub.key ++ "_" ++ first.word ++ "_" ++ second.word
    decls := sub.decls
    body := sub.enter first ++
      [ tyName first.ty ++ " x = u as " ++ sub.armName first.ty ++ ";", "println(" ++ sub.flagsExpr "u" ++ ");" ] ++
      assignAgain sub second ++ ["println(" ++ sub.flagsExpr "u" ++ ");", sayValue first.ty "x"]
    expect :=
      [ .exact (flagsOf sub first) (about sub first ++ " の、全ての変種の is"),
        .exact (flagsOf sub second) ("続けて " ++ second.word ++ " を入れた後の、全ての変種の is"),
        .exact (valueLineOf sub first) "別の値を入れる前に取り出した値" ] }

/-- 同じユニオンの値から2回取り出すと、同じ値になり、ユニオンの値は変わらないことを確かめる検査 -/
def twiceCase (sub : Subject) (s : Sample) : ExecCase :=
  { name := "indep_twice_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls
    body := sub.enter s ++
      [ tyName s.ty ++ " x = u as " ++ sub.armName s.ty ++ ";", tyName s.ty ++ " y = u as " ++ sub.armName s.ty ++ ";",
        sayValue s.ty "x", sayValue s.ty "y", "println(" ++ sub.flagsExpr "u" ++ ");" ]
    expect :=
      [ .exact (valueLineOf sub s) (about sub s ++ " から、1回目に取り出した値"),
        .exact (valueLineOf sub s) "2回目に取り出した値",
        .exact (flagsOf sub s) "2回取り出した後の、全ての変種の is" ] }

/-- 取り出した構造体の変数のフィールドを書き換えても、ユニオンの値は変わらないことを確かめる検査 -/
def writeCase (sub : Subject) (s : Sample) (field : String) : ExecCase :=
  { name := "indep_write_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls
    body := sub.enter s ++
      [ tyName s.ty ++ " x = u as " ++ sub.armName s.ty ++ ";", "x." ++ field ++ " = 100;",
        tyName s.ty ++ " y = u as " ++ sub.armName s.ty ++ ";", sayValue s.ty "y" ]
    expect := [.exact (valueLineOf sub s) "取り出した変数のフィールドを書き換えた後で、もう1度取り出した値"] }

/-- 取り出した値が、ユニオンの変数と独立であることを確かめる検査 -/
def indepCases : List ExecCase :=
  [ afterCase uTri (sInt .int 42) (sText "hello" "hello"), afterCase uTri (sText "hello" "hello") (sBool true),
    afterCase uAgg (sPt 3 (-4)) (sSlice "three" [7, 8, 9]), afterCase uMix (sFloat .double "0p1" "0.1" bitsD01) (sChar 122 (some "'z'")),
    afterCase uNu (sInt .int 31337) sNull,
    twiceCase uTri (sText "hello" "hello"), twiceCase uAgg (sTrio 1 (-2) 9000000000),
    twiceCase uNum (sInt .ulong 18446744073709551615),
    writeCase uAgg (sPt 3 (-4)) "x", writeCase uPk (sTrio (-1) 2 (-9000000000)) "b" ]

/-- 型の別名を、`is` と `as` の対象にだけ書くユニオン（変種は、元の型で書く） -/
def uAt : Subject :=
  { name := "At", arms := [.int .int, .text, .record "Pt", .slice (.int .int), .pointer (.int .int)],
    extra := [ (.int .int, "CvCount"), (.text, "CvLabel"), (.record "Pt", "CvSpot"), (.slice (.int .int), "CvRow"),
               (.pointer (.int .int), "CvRef") ],
    samples := [sInt .int 5, sText "label" "label", sPt 3 (-4), sSlice "three" [7, 8, 9], sPointer .int 31] }

/-- 型 `t` の別名（別名が無ければ、型の表記） -/
def aliasOf (sub : Subject) (t : Ty) : String := ((sub.extra.find? (·.1 == t)).map (·.2)).getD (tyName t)

/-- 型の別名を、`is` と `as` の対象に書く検査（別名は、元の型と同じ型として照合される） -/
def aliasTargetCases : List ExecCase :=
  uAt.samples.flatMap fun s =>
    let alias := aliasOf uAt s.ty
    [ { name := "alias_target_is_" ++ s.word
        decls := uAt.decls
        body := uAt.enter s ++
          ["println(\"" ++ " ".intercalate (uAt.arms.map fun t => "{u is " ++ aliasOf uAt t ++ "}") ++ "\");"]
        expect := [.exact (flagsOf uAt s) (about uAt s ++ " の、別名で書いた全ての変種の is")] },
      { name := "alias_target_as_" ++ s.word
        decls := uAt.decls
        body := uAt.enter s ++ [tyName s.ty ++ " x = u as " ++ alias ++ ";", sayValue s.ty "x"]
        expect := [.exact (valueLineOf uAt s) (about uAt s ++ " を、別名 " ++ alias ++ " で取り出した値")] },
      { name := "alias_target_var_" ++ s.word
        decls := uAt.decls
        body := uAt.enter s ++ [alias ++ " x = u as " ++ alias ++ ";", sayValue s.ty "x"]
        expect := [.exact (valueLineOf uAt s) (about uAt s ++ " を、別名 " ++ alias ++ " の変数へ取り出した値")] } ]

/-- 変種を型の別名で書いたユニオン -/
def uAk : Subject :=
  { name := "Ak", arms := [.int .int, .text], alias := [(.int .int, "CvCount")],
    samples := [sInt .int 5, sText "label" "label"] }
def uAl : Subject :=
  { name := "Al", arms := [.text, .int .int], alias := [(.text, "CvLabel")],
    samples := [sText "label" "label", sInt .int 5] }
def uAp : Subject :=
  { name := "Ap", arms := [.record "Pt", .int .int], alias := [(.record "Pt", "CvSpot")],
    samples := [sPt 3 (-4), sInt .int 5] }
def uAn : Subject :=
  { name := "An", arms := [.null, .int .int], alias := [(.int .int, "CvCount")], samples := [sInt .int 5, sNull] }
def uAr : Subject :=
  { name := "Ar", arms := [.slice (.int .int), .int .int], alias := [(.slice (.int .int), "CvRow")],
    samples := [sSlice "three" [7, 8, 9], sInt .int 5] }

/-- 変種を型の別名で書いたユニオンの全て -/
def aliasSubjects : List Subject := [uAk, uAl, uAp, uAn, uAr]

/-- 1つの値についての `is` の検査（`kind` は、名前の先頭の語） -/
def oddIsCase (kind : String) (sub : Subject) (s : Sample) : ExecCase :=
  { name := kind ++ "_is_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls
    body := sub.enter s ++ ["println(" ++ sub.flagsExpr "u" ++ ");"]
    expect := [.exact (flagsOf sub s) (about sub s ++ " の、全ての変種の is")] }

/-- 1つの値についての、有効な変種の取り出しの検査 -/
def oddAsCase (kind : String) (sub : Subject) (s : Sample) : ExecCase :=
  { name := kind ++ "_as_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls
    body := sub.enter s ++ [tyName s.ty ++ " x = u as " ++ sub.armName s.ty ++ ";", sayValue s.ty "x"]
    expect := [.exact (valueLineOf sub s) (about sub s ++ " を " ++ tyName s.ty ++ " で取り出した値")] }

/-- 有効でない変種の取り出しが、実行時パニックになる検査 -/
def oddStopCase (kind : String) (sub : Subject) (s : Sample) (t : Ty) : ExecCase :=
  { name := kind ++ "_panic_" ++ stopKey sub s t
    decls := sub.decls
    body := sub.enter s ++ takeLines sub t "u"
    expect := panicExpect
    ending := .abort [] }

/--
変種を型の別名で書いたユニオンの検査のうち、今のコンパイラで誤った結果になるもの（検査ごとに、別のまとまりにする）。

- 別名で書いた変種の値を入れたユニオンの `is`（別名で調べる形と、元の型の名前で調べる形）
- 別名で書いた変種の型での、有効でない変種の取り出し

別名の元の型が `string`、構造体、スライスの変種を取り出す検査は、置かない。
今のコンパイラでは、取り出した値が実行のたびに変わるか、異常終了するので、失敗の内容が決まらない。
-/
def aliasArmOdd : List ExecCase :=
  [ oddIsCase "aliasarm" uAk (sInt .int 5), oddIsCase "aliasarm" uAl (sText "label" "label"),
    oddIsCase "aliasarm" uAp (sPt 3 (-4)), oddIsCase "aliasarm" uAn (sInt .int 5),
    oddIsCase "aliasarm" uAr (sSlice "three" [7, 8, 9]),
    { name := "aliasarm_plain_is_ak_int_5"
      decls := uAk.decls
      body := uAk.enter (sInt .int 5) ++ ["println(\"{u is int} {u is string}\");"]
      expect := [.exact (flagsOf uAk (sInt .int 5)) "別名で書いた変種を、元の型の名前で調べた is"] },
    oddStopCase "aliasarm" uAk (sText "label" "label") (.int .int) ]

/--
変種を型の別名で書いたユニオンの検査のうち、今のコンパイラでも正しく動くもの。

- 型を直接書いた変種の値を入れたユニオンの `is`
- 有効な変種の取り出し（別名の元の型が整数の変種と、型を直接書いた変種）
- 型を直接書いた変種の型での、有効でない変種の取り出し
-/
def aliasArmSound : List ExecCase :=
  [ oddIsCase "aliasarm" uAk (sText "label" "label"), oddIsCase "aliasarm" uAl (sInt .int 5),
    oddIsCase "aliasarm" uAp (sInt .int 5), oddIsCase "aliasarm" uAn sNull, oddIsCase "aliasarm" uAr (sInt .int 5),
    oddAsCase "aliasarm" uAk (sInt .int 5), oddAsCase "aliasarm" uAk (sText "label" "label"),
    oddAsCase "aliasarm" uAn (sInt .int 5), oddAsCase "aliasarm" uAl (sInt .int 5),
    oddAsCase "aliasarm" uAp (sInt .int 5), oddAsCase "aliasarm" uAr (sInt .int 5),
    oddStopCase "aliasarm" uAk (sInt .int 5) .text ]

/-- enumの変種を持つユニオン -/
def uEc : Subject :=
  { name := "Ec", arms := [.choice "Color", .text], samples := [sColor "Green" 5, sText "paint" "paint"] }
def uEi : Subject :=
  { name := "Ei", arms := [.choice "Color", .int .int], samples := [sColor "Green" 5, sInt .int 7] }
def uEs : Subject :=
  { name := "Es", arms := [.choice "Shape", .int .int],
    samples := [sShape 1 (some (.long, 123456789012)), sShape 2 none, sInt .int 7] }

/-- 全ての変種の型パターンと、最後の `_` のアーム -/
def allThenWild (sub : Subject) : List Branch := allArms sub ++ [{ pat := .wild }]

/--
enumの変種を持つユニオンの検査のうち、今のコンパイラで誤った結果になるもの（検査ごとに、別のまとまりにする）。

- ペイロードの無いenumの値を入れたユニオンの `is` と、型パターン
- ペイロードの無いenumと `int` を並べたユニオンの `is`
- ペイロード付きのenumの値を入れたユニオンからの取り出し
- enumの型での、有効でない変種の取り出しと、enumと `int` を並べたユニオンからの、有効でない変種の取り出し

ペイロード付きのenumの変種を持つユニオンの `is` は、今のコンパイラでは、結果が最適化レベルと機械で変わるので、置かない。
-/
def enumOdd : List ExecCase :=
  [ oddIsCase "enumarm" uEc (sColor "Green" 5), oddIsCase "enumarm" uEi (sColor "Green" 5),
    oddIsCase "enumarm" uEi (sInt .int 7),
    oddAsCase "enumarm" uEs (sShape 1 (some (.long, 123456789012))), oddAsCase "enumarm" uEs (sShape 2 none),
    oddStopCase "enumarm" uEc (sText "paint" "paint") (.choice "Color"),
    oddStopCase "enumarm" uEi (sInt .int 7) (.choice "Color"), oddStopCase "enumarm" uEi (sColor "Green" 5) (.int .int),
    oddStopCase "enumarm" uEs (sInt .int 7) (.choice "Shape"),
    armCase "enumarm" "全ての変種の型パターンと _ を並べた、文の形の match" uEc (sColor "Green" 5) (allThenWild uEc) stmtForm ]

/-- enumの変種を持つユニオンの検査のうち、今のコンパイラでも正しく動くもの -/
def enumSound : List ExecCase :=
  [ oddIsCase "enumarm" uEc (sText "paint" "paint"),
    oddAsCase "enumarm" uEc (sColor "Green" 5), oddAsCase "enumarm" uEc (sText "paint" "paint"),
    oddAsCase "enumarm" uEi (sColor "Green" 5), oddAsCase "enumarm" uEi (sInt .int 7), oddAsCase "enumarm" uEs (sInt .int 7),
    oddStopCase "enumarm" uEc (sColor "Green" 5) .text, oddStopCase "enumarm" uEs (sShape 2 none) (.int .int),
    armCase "enumarm" "全ての変種の型パターンと _ を並べた、文の形の match" uEc (sText "paint" "paint") (allThenWild uEc) stmtForm ]

/-- 値を1つも作らない構造体を、変種に持つユニオン -/
def uLi : Subject := { name := "Li", arms := [.int .int, .record "CvLone"], samples := [sInt .int 5] }

/-- `Li` の値が、値を1つも作らない構造体を持つかどうかで分岐する関数の宣言 -/
def loneDecl : String := "string cv_if_Li(Li v) { if (v is CvLone) { return \"yes\"; } return \"no\"; }"

/--
値を1つも作らない構造体を変種に持つユニオンの、`is` の検査（ユニオンの値を、仮引数で受け取って、`if` の条件で調べる）。

- ほかの検査と違って、構造体の値を作る文（`Subject.keep`）を、本体に置かない
- `is` の結果を、文字列へ直接入れない
  - 今のコンパイラの `-O1` 以上では、この `is` の結果は、未定義の値になる
  - 文字列へ入れると、出力は、そのときのレジスターの中身で決まるので、機械の種類によっては、期待する行と同じになる
  - `if` の条件に書くと、コンパイルのときに、分岐から後ろの文が全て取り除かれるので、どの機械でも、期待する行が出力されない
-/
def loneCases : List ExecCase :=
  [ { name := "lone_if_li_int_5"
      decls := uLi.decls ++ [loneDecl]
      body := uLi.hold (sInt .int 5) ++ ["println(cv_if_Li(u));"]
      expect := [.exact (((holdsOf uLi (sInt .int 5) (.record "CvLone")).map yesNo).getD missing)
        "値を作らない構造体の変種を持つユニオンの、その構造体への is で分岐した結果"] } ]

/-- 同じ種類の型の変種を、2つ持つユニオン -/
def uSs : Subject :=
  { name := "Ss", arms := [.slice (.int .int), .slice .text],
    samples := [sSlice "three" [7, 8, 9], sTexts "two" ["a", "bc"]] }
def uPp : Subject :=
  { name := "Pp", arms := [.pointer (.int .int), .pointer (.int .long)], samples := [sPointer .int 31, sPointer .long 41] }
def uAa : Subject :=
  { name := "Aa", arms := [.array (.int .int) 2, .array (.int .int) 3],
    samples := [sArray "two" [5, 6], sArray "three" [5, 6, 7]] }

/-- 同じ種類の型の変種を、2つ持つユニオンの全て -/
def kindSubjects : List Subject := [uSs, uPp, uAa]

/--
同じ種類の型の変種を2つ持つユニオンの検査のうち、今のコンパイラで誤った結果になるもの（検査ごとに、別のまとまりにする）。

- 全ての変種の `is`
- 有効でない変種の取り出し
- 後ろに書いた変種の値を、全ての変種の型パターンで調べる `match`（型パターンに書けるのは、ポインタの変種だけである）
-/
def kindOdd : List ExecCase :=
  (kindSubjects.flatMap fun sub => sub.samples.map (oddIsCase "kind" sub)) ++
  [ oddStopCase "kind" uSs (sTexts "two" ["a", "bc"]) (.slice (.int .int)),
    oddStopCase "kind" uPp (sPointer .long 41) (.pointer (.int .int)),
    oddStopCase "kind" uAa (sArray "two" [5, 6]) (.array (.int .int) 3),
    armCase "kind" "全ての変種の型パターンを並べた、文の形の match" uPp (sPointer .long 41) (allArms uPp) stmtForm ]

/-- 同じ種類の型の変種を2つ持つユニオンの検査のうち、今のコンパイラでも正しく動くもの（有効な変種の取り出しと、先頭の変種の値の `match`） -/
def kindSound : List ExecCase :=
  (kindSubjects.flatMap fun sub => sub.samples.map (oddAsCase "kind" sub)) ++
  [armCase "kind" "全ての変種の型パターンを並べた、文の形の match" uPp (sPointer .int 31) (allArms uPp) stmtForm]

/-- ジェネリック構造体を特殊化した型を、変種に持つユニオン -/
def uGb : Subject := { name := "Gb", arms := [.record "CvWrap<int>", .text], samples := [sWrap 5, sText "note" "note"] }

/--
ジェネリック構造体を特殊化した型の変種を持つユニオンの検査のうち、今のコンパイラで誤った結果になるもの（検査ごとに、別のまとまりにする）。
構造体の値を入れたユニオンの `is` と、有効な変種の取り出しである。
-/
def genericOdd : List ExecCase := [oddIsCase "genericarm" uGb (sWrap 5), oddAsCase "genericarm" uGb (sWrap 5)]

/--
ジェネリック構造体を特殊化した型の変種を持つユニオンの検査のうち、今のコンパイラでも正しく動くもの。
`string` の値を入れたユニオンの `is`、取り出し、構造体の型での取り出しの実行時パニックである。

構造体の値を入れたユニオンを、`string` で取り出す検査は、置かない。
今のコンパイラでは、実行時パニックにならずに、構造体の値のバイト列が、文字列として読まれる。
-/
def genericSound : List ExecCase :=
  [ oddIsCase "genericarm" uGb (sText "note" "note"), oddAsCase "genericarm" uGb (sText "note" "note"),
    oddStopCase "genericarm" uGb (sText "note" "note") (.record "CvWrap<int>") ]

/-- `null` の変種の型パターンを持つアーム（`null =>`）と、`int` の変種のアーム -/
def nullArms : List Branch := [{ pat := .ty (.int .int) }, { pat := .ty .null }]

/-- スライスの変種の型パターンを含む、`Agg` のアーム -/
def sliceArms : List Branch :=
  [ { pat := .ty (.record "Pt") }, { pat := .ty (.record "Trio") }, { pat := .ty (.slice (.int .int)) },
    { pat := .ty (.pointer (.int .int)) }, { pat := .wild } ]

/-- 今のコンパイラで書けない型パターンの検査（`null`、スライス、型の別名、固定長の配列） -/
def brokenCases : List ExecCase :=
  [ armCase "null_stmt" "null のアームを持つ、文の形の match" uNu sNull nullArms stmtForm,
    armCase "null_expr" "null のアームを持つ、式の形の match" uNu sNull nullArms matchExpr,
    armCase "slice_stmt" "スライスの型パターンを持つ、文の形の match" uAgg (sSlice "three" [7, 8, 9]) sliceArms stmtForm,
    armCase "slice_expr" "スライスの型パターンを持つ、式の形の match" uSt (sTexts "two" ["a", "bc"]) (allArms uSt) matchExpr,
    armCase "alias_slice" "スライスの別名の型パターンを持つ、文の形の match" uAt (sSlice "three" [7, 8, 9])
      [{ pat := .ty (.int .int) }, { pat := .ty (.slice (.int .int)), spell := some "CvRow" }, { pat := .wild }] stmtForm,
    armCase "alias_int" "int の別名の型パターンを持つ、文の形の match" uAt (sInt .int 5)
      [{ pat := .ty (.int .int), spell := some "CvCount" }, { pat := .wild }] stmtForm,
    armCase "array_stmt" "固定長の配列の型パターンを持つ、文の形の match" uAv (sArray "three" [7, 8, 9]) (allArms uAv) stmtForm ]

/-- 検査ごとに、別のまとまりにする検査（今のコンパイラで誤った結果になるか、コンパイルできない形） -/
def oddCases : List ExecCase := aliasArmOdd ++ enumOdd ++ loneCases ++ kindOdd ++ genericOdd ++ brokenCases

/-- 不具合に当たる形のユニオンの検査のうち、今のコンパイラでも正しく動くもの -/
def soundCases : List ExecCase := aliasArmSound ++ enumSound ++ kindSound ++ genericSound

/-- 不具合に当たる形の検査のまとまり（誤った結果になる検査は、検査ごとの、別のまとまり） -/
def oddBatches : List Batch :=
  oddCases.map (fun c => ({ name := "odd-" ++ c.name, cases := [c] } : Batch)) ++
  [ { name := "sound-aliasarm", cases := aliasArmSound }, { name := "sound-enumarm", cases := enumSound },
    { name := "sound-kind", cases := kindSound }, { name := "sound-genericarm", cases := genericSound } ]

-- どの検査の期待値も、意味論から決まっている（誤りの目印が無い）
#guard (documentCases ++ indepCases ++ aliasTargetCases ++ oddCases ++ soundCases).all fun c =>
  c.expect.all fun l => !hasPart l.text missing
-- 別名、enum、同じ種類の変種、ジェネリック構造体の変種のユニオンの値は、どれも、型が変種のどれかと完全に一致する
#guard ([uAt] ++ aliasSubjects ++ [uEc, uEi, uEs, uLi, uGb] ++ kindSubjects).all fun sub =>
  sub.samples.all fun s => (sub.put s).isSome && valueLineOf sub s == lineOf s.val
-- 同じ種類の変種を2つ持つユニオンでも、`is` が真になるのは、入れた値の型の変種だけである
#guard kindSubjects.all fun sub => sub.samples.all fun s =>
  ((flagsOf sub s).splitOn " ").filter (· == "true") == ["true"]
#guard flagsOf uSs (sTexts "two" ["a", "bc"]) == "false true" && flagsOf uAa (sArray "two" [5, 6]) == "true false"
-- 同じ種類の変種を2つ持つユニオンでも、型パターンは、入れた値の型の変種のアームを選ぶ
#guard ((kindOdd ++ kindSound).filter (·.name.startsWith "match_")).map (fun c => (c.name, c.expect.map (·.text))) ==
  [("match_kind_pp_ptr_long", ["long*=41;"]), ("match_kind_pp_ptr_int", ["int*=31;"])]
-- ジェネリック構造体を特殊化した型の変種は、構造体の値を入れたときだけ有効になり、入れた値が取り出せる
#guard flagsOf uGb (sWrap 5) == "true false" && flagsOf uGb (sText "note" "note") == "false true" &&
  valueLineOf uGb (sWrap 5) == "CvWrap<int>=5;"
#guard uGb.decls == ["struct CvWrap<T> { T value; }", "string cv_text_CvWrap_int(CvWrap<int> r) { return \"{r.value}\"; }",
  "typedef Gb = CvWrap<int> | string;"]
#guard (oddAsCase "genericarm" uGb (sWrap 5)).body ==
  ["CvWrap<int> keep0 = CvWrap<int>{value: 0};", "CvWrap<int> s = CvWrap<int>{value: 5};", "Gb u = s as Gb;",
   "CvWrap<int> x = u as CvWrap<int>;", "println(\"CvWrap<int>=\" + cv_text_CvWrap_int(x) + \";\");"]
-- 実行時パニックを期待する検査は、どれも、意味論の定義で実行時パニックになる組である
#guard [ (uAk, sText "label" "label", Ty.int .int), (uAk, sInt .int 5, .text), (uEc, sText "paint" "paint", .choice "Color"),
         (uEc, sColor "Green" 5, .text), (uEi, sInt .int 7, .choice "Color"), (uEi, sColor "Green" 5, .int .int),
         (uEs, sInt .int 7, .choice "Shape"), (uEs, sShape 2 none, .int .int),
         (uSs, sTexts "two" ["a", "bc"], .slice (.int .int)), (uPp, sPointer .long 41, .pointer (.int .int)),
         (uAa, sArray "two" [5, 6], .array (.int .int) 3),
         (uGb, sText "note" "note", .record "CvWrap<int>") ].all fun (sub, s, t) => takenOf sub s t == some .panic
-- 書けない型パターンの検査も、意味論では、有効な変種のアームが選ばれる
#guard (brokenCases.map fun c => c.expect.map (·.text)) ==
  [["null=;"], ["null=;"], ["int[]=3: 7 8 9;"], ["string[]=2: [a] [bc];"], ["int[]=3: 7 8 9;"], ["int=5;"],
   ["int[3]=7,8,9;"]]
-- 値を作らない構造体の検査は、構造体の値を作る文を持たず、`is` の結果を、分岐の条件だけに使う
#guard loneCases.all fun c => c.body.all fun l => !hasPart l "CvLone{" && !hasPart l " is "
#guard loneDecl == "string cv_if_Li(Li v) { if (v is CvLone) { return \"yes\"; } return \"no\"; }"
#guard loneCases.map (fun c => (c.body, c.expect.map (·.text))) ==
  [(["int s = 5;", "Li u = s as Li;", "println(cv_if_Li(u));"], ["no"])]

#guard (afterCase uNu (sInt .int 31337) sNull).body ==
  ["int s = 31337;", "Nu u = s as Nu;", "int x = u as int;", "println(\"{u is int} {u is null}\");",
   "u = null as Nu;", "println(\"{u is int} {u is null}\");", "println(\"int=\" + \"{x}\" + \";\");"]
#guard uAk.decls == ["typedef CvCount = int;", "typedef Ak = CvCount | string;"]
#guard (oddIsCase "aliasarm" uAk (sInt .int 5)).body ==
  ["int s = 5;", "Ak u = s as Ak;", "println(\"{u is CvCount} {u is string}\");"]

end CmVerify.Items.Cm.Conv11
