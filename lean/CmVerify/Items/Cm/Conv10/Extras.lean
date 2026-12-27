import CmVerify.Items.Cm.Conv10.Places

/-!
# CM-CONV-10 の、場所によらない検査

- 定数として見たときの値が同じ2つの値を、続けて変換する検査と、間に出力を挟む検査の対（値の同じ定数の変換が、先の変換の結果に置き換わらないこと）
- 同じ変数へ、変種の違う値を続けて入れる検査（前の値の残りが見えないことと、前後に置いた変数の値が変わらないこと）
- ユニオンの値の複製（代入と実引数）が、元の値と独立であること
- チュートリアルのコードの例を、そのまま動かす検査
- `as` を書かない格納が、型エラーになるはずの検査
-/

namespace CmVerify.Items.Cm.Conv10

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Union

/-- 値をユニオンへ入れた後の行（規定しない組は、検査の作り方の誤りの目印） -/
def wantLine (sub : Subject) (s : Sample) : String := (wantOf sub s).getD missing

/-- 値を、名前 `var` の変数に入れる文と、その値を使う場所に書く式（変数に入れられない値は、リテラルを書く） -/
def bind (s : Sample) (var : String) : List String × String :=
  if s.var then (s.pre ++ [s.tyText ++ " " ++ var ++ " = " ++ s.expr ++ ";"], var) else ([], s.lit.getD missing)

/-- 定数として見たときの値が同じになる、2つの値 -/
structure Twin where
  /-- 名前に使う語 -/
  word : String
  first : Subject × Sample
  second : Subject × Sample
  /-- リテラルで初期化した変数を経由して書く（リテラルを直接書けない型の値を含む組） -/
  viaVar : Bool := false

namespace Twin

/-- 値を書く式と、その前に置く文 -/
def src (t : Twin) (s : Sample) (var : String) : List String × String :=
  match (if t.viaVar then none else s.lit) with
  | some l => ([], l)
  | none => bind s var

/-- 2つの値を、`as` を書かない初期化で変換する検査（`between` は、2つの変換の間に出力を挟む） -/
def toCase (t : Twin) (between : Bool) : ExecCase :=
  let (sa, a) := t.first
  let (sb, b) := t.second
  let (preA, srcA) := t.src a "n"
  let (preB, srcB) := t.src b "w"
  let declA := sa.spell ++ " a = " ++ srcA ++ ";"
  let declB := sb.spell ++ " b = " ++ srcB ++ ";"
  { name := "pair_" ++ t.word ++ (if between then "_between" else "_adjacent")
    decls := dedup (sa.decls ++ sb.decls)
    body := preA ++ preB ++
      (if between then [declA, sa.say "a", declB, sb.say "b"] else [declA, declB, sa.say "a", sb.say "b"])
    expect := [.exact (wantLine sa a) "先に変換した値", .exact (wantLine sb b) "後に変換した値"] }

end Twin

/-- `char` の `'a'` と、`int` の `97`（定数として見たときの値が同じ） -/
def twinChar : Sample := sChar 97 (some "'a'")
def twinInt : Sample := sInt .int 97

/-- 定数として見たときの値が同じになる組 -/
def twins : List Twin :=
  [ { word := "char_int", first := (uFl, twinChar), second := (uFl, twinInt) },
    { word := "null_zero", first := (uNu, sNull), second := (uNu, sInt .int 0) },
    { word := "int_long", first := (uIl, sInt .int 5), second := (uIl, sInt .long 5), viaVar := true },
    { word := "other_union", first := (uNu, sInt .int 1), second := (uFl, sInt .int 1) },
    { word := "text", first := (uIs, sText "x" "x"), second := (uSn, sText "x" "x") },
    { word := "bool_int", first := (uFl, sBool true), second := (uFl, sInt .int 1) } ]

/-- 定数の対の検査（続けて変換する形と、間に出力を挟む形） -/
def twinCases : List ExecCase := twins.flatMap fun t => [t.toCase false, t.toCase true]

/-- `'a'` と `97` を、初期化のほかの場所で続けて変換する検査 -/
def twinPlaceCases : List ExecCase :=
  let sub := uFl
  let two : List Line := [.exact (wantLine sub twinChar) "先に変換した値", .exact (wantLine sub twinInt) "後に変換した値"]
  let show2 := [sub.say "a", sub.say "b"]
  [ { name := "pair_char_int_as", decls := sub.decls
      body := ["Fl a = 'a' as Fl;", "Fl b = 97 as Fl;"] ++ show2, expect := two },
    { name := "pair_char_int_assign", decls := sub.decls
      body := ["Fl a = false;", "Fl b = false;", "a = 'a';", "b = 97;"] ++ show2, expect := two },
    { name := "pair_char_int_arg"
      decls := sub.decls ++ ["string cv_two_Fl(Fl x, Fl y) { return cv_show_Fl(x) + \"|\" + cv_show_Fl(y); }"]
      body := ["println(cv_two_Fl('a', 97));"]
      expect := [.exact (wantLine sub twinChar ++ "|" ++ wantLine sub twinInt) "2つの実引数の値"] },
    { name := "pair_char_int_field", decls := sub.decls ++ ["struct CvDuoFl { Fl first; Fl second; }"]
      body := ["CvDuoFl d = CvDuoFl{first: 'a', second: 97};", sub.say "d.first", sub.say "d.second"], expect := two },
    { name := "pair_char_int_elem", decls := sub.decls
      body := ["Fl[2] xs = ['a', 97];", sub.say "xs[0]", sub.say "xs[1]"], expect := two } ]

/-- `'a'` と `97` を、2つのグローバル変数の初期化子で変換する検査（グローバル変数の初期化子は、プログラムの全体で1つの並びになる） -/
def twinGlobalCase : ExecCase :=
  let sub := uFl
  { name := "pair_char_int_global"
    decls := sub.decls ++ ["Fl cv_pair_first = 'a' as Fl;", "Fl cv_pair_second = 97 as Fl;"]
    body := [sub.say "cv_pair_first", sub.say "cv_pair_second"]
    expect := [.exact (wantLine sub twinChar) "先に宣言した変数の値", .exact (wantLine sub twinInt) "後に宣言した変数の値"] }

/-- 同じ変数へ、変種の違う値を続けて入れる検査（前後に `long` の変数を置き、入れるたびに3つの値を出力する） -/
def switchCase (word : String) (sub : Subject) (steps : List Sample) : ExecCase :=
  let bound := steps.zipIdx.map fun (s, i) => bind s ("s" ++ toString i)
  let srcs := bound.map (·.2)
  let line := "println(\"{before}|\" + " ++ sub.showFn ++ "(u) + \"|{after}\");"
  { name := "switch_" ++ word
    decls := dedup (sub.decls ++ steps.flatMap fun s => tyDecls s.val.ty)
    body := bound.flatMap (·.1) ++
      ["long before = 11;", sub.spell ++ " u = " ++ srcs.headD missing ++ ";", "long after = 22;", line] ++
      (srcs.drop 1).flatMap fun e => ["u = " ++ e ++ ";", line]
    expect := steps.map fun s =>
      .exact ("11|" ++ wantLine sub s ++ "|22") (s.tyText ++ " の値を入れた後の、前の変数、ユニオンの値、後の変数") }

/-- 変種を続けて入れ替える検査（大きい変種の値の後に、小さい変種の値を入れる並びを含む） -/
def switchCases : List ExecCase :=
  let trio := sTrio "big" (-1) 5000000000 9223372036854775807
  [ switchCase "agg" uAgg
      [trio, sPt (-3) 2000000000, sSlice "three" [7, 8, 9], sPointer 77, sNull, sSlice "none" [], trio],
    switchCase "num" uNum
      [ sInt .long (-9223372036854775808), sInt .tiny (-128), sInt .ulong 18446744073709551615, sInt .utiny 255,
        sInt .int (-2147483648), sInt .ushort 65535, sInt .uint 4294967295, sInt .short (-32768) ],
    switchCase "mix" uMix
      [ sText "mix" "mix", sBool true, sFloat .double "0p1" "0.1" bitsD01, sChar 200,
        sFloat .float "1p5" "1.5" bitsF15, sText "mix" "mix" ],
    switchCase "tri" uTri
      [ sText "long" "the quick brown fox jumps over the lazy dog 0123456789", sInt .int 42, sBool false,
        sText "empty" "", sInt .int (-2147483648) ],
    switchCase "il" uIl [sInt .long 5000000000, sInt .int (-7), sInt .long (-8), sInt .int 10],
    switchCase "nu" uNu [sInt .int 9, sNull, sInt .int (-1), sNull],
    switchCase "inline" uInT [sNull, sText "three" "three", sInt .int 7, sNull] ]

/-- 代入で複製したユニオンの値が、元の値と独立であること（複製へ別の値を入れても、元は変わらない。元へ別の値を入れても、複製は変わらない） -/
def copyAssignCase (word : String) (sub : Subject) (x y z : Sample) : ExecCase :=
  let (px, ex) := bind x "sx"
  let (py, ey) := bind y "sy"
  let (pz, ez) := bind z "sz"
  let line := "println(" ++ sub.showFn ++ "(a) + \"|\" + " ++ sub.showFn ++ "(b));"
  { name := "copy_assign_" ++ word
    decls := dedup (sub.decls ++ [x, y, z].flatMap fun s => tyDecls s.val.ty)
    body := px ++ py ++ pz ++
      [sub.spell ++ " a = " ++ ex ++ ";", sub.spell ++ " b = a;", line, "b = " ++ ey ++ ";", line, "a = " ++ ez ++ ";", line]
    expect :=
      [ .exact (wantLine sub x ++ "|" ++ wantLine sub x) "複製した直後の、元と複製",
        .exact (wantLine sub x ++ "|" ++ wantLine sub y) "複製へ別の値を入れた後の、元と複製",
        .exact (wantLine sub z ++ "|" ++ wantLine sub y) "元へ別の値を入れた後の、元と複製" ] }

/-- 実引数で複製したユニオンの値が、元の値と独立であること（呼び出し先で仮引数へ別の値を入れても、呼び出し元の変数は変わらない） -/
def copyArgCase (word : String) (sub : Subject) (x y : Sample) : ExecCase :=
  let (px, ex) := bind x "sx"
  let (py, ey) := bind y "sy"
  let fn := "cv_change_" ++ word
  { name := "copy_arg_" ++ word
    decls := dedup (sub.decls ++ [x, y].flatMap (fun s => tyDecls s.val.ty) ++
      [ "string " ++ fn ++ "(" ++ sub.spell ++ " v, " ++ y.tyText ++ " w) { string was = " ++ sub.showFn ++
          "(v); v = w; return was + \"|\" + " ++ sub.showFn ++ "(v); }" ])
    body := px ++ py ++ [sub.spell ++ " a = " ++ ex ++ ";", "println(" ++ fn ++ "(a, " ++ ey ++ "));", sub.say "a"]
    expect :=
      [ .exact (wantLine sub x ++ "|" ++ wantLine sub y) "呼び出し先の仮引数の、書き換える前と後",
        .exact (wantLine sub x) "呼び出しの後の、呼び出し元の変数" ] }

/-- 複製の検査 -/
def copyCases : List ExecCase :=
  let trio := sTrio "big" (-1) 5000000000 9223372036854775807
  [ copyAssignCase "tri" uTri (sText "hello" "hello") (sInt .int 42) (sBool true),
    copyAssignCase "agg" uAgg trio (sSlice "three" [7, 8, 9]) (sPt (-3) 2000000000),
    copyAssignCase "num" uNum (sInt .long (-9223372036854775808)) (sInt .utiny 255) (sInt .uint 4294967295),
    copyAssignCase "nu" uNu (sInt .int 9) sNull (sInt .int (-1)),
    copyArgCase "tri" uTri (sText "hello" "hello") (sInt .int 42),
    copyArgCase "agg" uAgg trio (sSlice "three" [7, 8, 9]),
    copyArgCase "num" uNum (sInt .long (-9223372036854775808)) (sInt .utiny 255),
    copyArgCase "mix" uMix (sFloat .double "0p1" "0.1" bitsD01) (sText "mix" "mix") ]

/-- 値をユニオンへ入れてから、型 `t` の変種として取り出した値の表記（規定しないときは、検査の作り方の誤りの目印） -/
def takenText (u : UnionTy) (v : Val) (t : Ty) : String :=
  match (wrap u v).bind fun x => take u x t with
  | some (.value (.int _ n)) => toString n
  | some (.value (.bool b)) => if b then "true" else "false"
  | some (.value (.text s)) => s
  | _ => missing

/-- 値をユニオンへ入れてから、型 `t` を `is` で調べた結果（規定しないときは `none`） -/
def heldOf (u : UnionTy) (v : Val) (t : Ty) : Option Bool := (wrap u v).bind fun x => holds u x t

/-- `is` の結果の表記 -/
def heldText (u : UnionTy) (v : Val) (t : Ty) : String :=
  match heldOf u v t with
  | some true => "true"
  | some false => "false"
  | none => missing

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

/-- `docs/tutorials/ja/types/typedef.md` の「実行時型判別」の、`is` 演算子のコードの例 -/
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

/-- `docs/tutorials/ja/types/typedef.md` の「実行時型判別」の、`match` の型パターンのコードの例 -/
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

/-- `docs/tutorials/ja/types/typedef.md` の「インラインユニオン型」のコードの例 -/
def tutInlineSource : String := "\n".intercalate [
  "import std::io::println;",
  "",
  "int main() {",
  "    // null許容型（intまたはnull）",
  "    int | null a = null;",
  "    int | null b = 42 as int | null;",
  "    ",
  "    // 3型以上のユニオン",
  "    int | string | null c = null;",
  "    ",
  "    // 構造体フィールドでも使用可能",
  "    // struct Config {",
  "    //     int | null timeout;",
  "    //     string | null host;",
  "    // }",
  "    ",
  "    println(\"インラインユニオン型のテスト完了\");",
  "    return 0;",
  "}",
  "" ]

/-- `docs/tutorials/ja/types/typedef.md` の「ユニオン型の配列」のコードの例 -/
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

/-- `docs/tutorials/ja/types/typedef.md` の「関数の引数・戻り値でのユニオン型」のコードの例 -/
def tutPassingSource : String := "\n".intercalate [
  "import std::io::println;",
  "",
  "typedef Value = string | int | bool;",
  "",
  "// ユニオン型配列を返す関数",
  "Value[3] make_values() {",
  "    Value[3] arr = [",
  "        \"hello\" as Value,",
  "        42 as Value,",
  "        true as Value",
  "    ];",
  "    return arr;",
  "}",
  "",
  "// ユニオン型配列を受け取る関数",
  "void print_values(Value[3] vals) {",
  "    string s = vals[0] as string;",
  "    int n = vals[1] as int;",
  "    bool b = vals[2] as bool;",
  "    println(\"s={s}, n={n}, b={b}\");",
  "}",
  "",
  "int main() {",
  "    Value[3] v = make_values();",
  "    print_values(v);",
  "    // 出力: s=hello, n=42, b=true",
  "    return 0;",
  "}",
  "" ]

/-- `docs/tutorials/ja/types/enums.md` の「ユニオン型配列で複数の値を返す」のコードの例 -/
def tutTupleSource : String := "\n".intercalate [
  "import std::io::println;",
  "",
  "typedef Value = int | long;",
  "",
  "// 商と余りを返す（ペア風）",
  "Value[2] divide_with_remainder(int a, int b) {",
  "    Value[2] pair;",
  "    pair[0] = (a / b) as Value;",
  "    pair[1] = (a % b) as Value;",
  "    return pair;",
  "}",
  "",
  "// 座標を返す（3要素タプル風）",
  "Value[3] get_point() {",
  "    Value[3] point;",
  "    point[0] = 10 as Value;",
  "    point[1] = 20 as Value;",
  "    point[2] = 30 as Value;",
  "    return point;",
  "}",
  "",
  "int main() {",
  "    // ユニオン型配列を受け取り、キャストで値を取り出す",
  "    Value[2] dr = divide_with_remainder(17, 5);",
  "    int quotient = dr[0] as int;",
  "    int remainder = dr[1] as int;",
  "    println(\"17 / 5 = {quotient} remainder {remainder}\");",
  "",
  "    Value[3] pt = get_point();",
  "    int x = pt[0] as int;",
  "    int y = pt[1] as int;",
  "    int z = pt[2] as int;",
  "    println(\"Point: ({x}, {y}, {z})\");",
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

/-- `string | int | bool`（`typedef.md` の例の `Value`） -/
def docTri : UnionTy := { arms := [.text, .int .int, .bool] }

/-- `int | string`（`typedef.md` の「実行時型判別」と、`slices.md` の例の `Value`） -/
def docIs : UnionTy := { arms := [.int .int, .text] }

/-- `int | string | bool`（`typedef.md` の `match` の型パターンの例の `Value`） -/
def docIsb : UnionTy := { arms := [.int .int, .text, .bool] }

/-- `int | long`（`enums.md` の例の `Value`） -/
def docIl : UnionTy := { arms := [.int .int, .int .long] }

/-- `s=…, n=…, b=…` の形の行（`string | int | bool` へ3つの値を入れて、それぞれの型で取り出す） -/
def triLine (s : String) (n : Int) (b : Bool) : String :=
  "s=" ++ takenText docTri (.text s) .text ++ ", n=" ++ takenText docTri (.int .int n) (.int .int) ++ ", b=" ++
    takenText docTri (.bool b) .bool

/-- チュートリアルのコードの例を、そのまま動かす検査 -/
def documentCases : List ExecCase :=
  let asInt := fun (n : Int) => takenText docIl (.int .int n) (.int .int)
  [ { name := "tut_union", whole := some tutUnionSource
      expect := [.exact (triLine "hello" 42 true) "as で入れた3つの値を、それぞれの型で取り出した値"] },
    { name := "tut_is", whole := some tutIsSource
      expect :=
        (if heldOf docIs (.int .int 42) (.int .int) == some true then
          [Line.exact ("int: " ++ takenText docIs (.int .int 42) (.int .int)) "as を書かずに初期化した値"]
         else []) ++
        [.exact ("is string: " ++ heldText docIs (.text "hello") .text) "as を書かずに代入した後の、is string"] },
    { name := "tut_match", whole := some tutMatchSource
      expect :=
        [ .exact
            (match (wrap docIsb (.int .int 42)).bind (active docIsb) with
             | some (.int .int) => "int: " ++ takenText docIsb (.int .int 42) (.int .int)
             | some .text => "str: " ++ missing
             | some .bool => "bool: " ++ missing
             | _ => "other")
            "as を書かずに初期化した値を、match の型パターンで調べた結果" ] },
    { name := "tut_inline", whole := some tutInlineSource
      expect := [.exact "インラインユニオン型のテスト完了" "例が最後に出力する行"] },
    { name := "tut_array", whole := some tutArraySource
      expect := [.exact (triLine "test" 999 true) "配列リテラルの要素に入れた3つの値"] },
    { name := "tut_passing", whole := some tutPassingSource
      expect := [.exact (triLine "hello" 42 true) "関数が返した配列を、別の関数へ渡して取り出した3つの値"] },
    { name := "tut_tuple", whole := some tutTupleSource
      expect :=
        [ .exact ("17 / 5 = " ++ asInt (17 / 5) ++ " remainder " ++ asInt (17 % 5)) "要素への代入で入れた、商と余り",
          .exact ("Point: (" ++ asInt 10 ++ ", " ++ asInt 20 ++ ", " ++ asInt 30 ++ ")") "要素への代入で入れた、3つの定数" ] },
    { name := "tut_slice", whole := some tutSliceSource
      expect :=
        [ .exact ("n=" ++ takenText docIs (.int .int 42) (.int .int) ++ " s=" ++ takenText docIs (.text "hello") .text)
            "push で入れた2つの値" ] } ]

#guard triLine "hello" 42 true == "s=hello, n=42, b=true"
#guard (documentCases.map fun c => c.expect.map (·.text)) ==
  [ ["s=hello, n=42, b=true"], ["int: 42", "is string: true"], ["int: 42"], ["インラインユニオン型のテスト完了"],
    ["s=test, n=999, b=true"], ["s=hello, n=42, b=true"], ["17 / 5 = 3 remainder 2", "Point: (10, 20, 30)"],
    ["n=42 s=hello"] ]

/-- `as` を書かない格納が、型エラーになる組（`null` の変種を持たないユニオンへの `null` と、どの変種への変換も「意味変化」になる値） -/
def refusedNull : Subject × Sample := (uIs, sNull)
def refusedText : Subject × Sample := (uIl, sText "refused" "refused")
def refusedBool : Subject × Sample := (uSb, sInt .int 3)
def refusedChar : Subject × Sample := (uCs, sInt .int 99)

/-- 型エラーになるはずの検査の、場所と、診断に含まれるはずの文字列 -/
def rejectPlaces : List (Place × List String) :=
  let declared := ["Type mismatch in variable declaration"]
  let other := ["mismatch"]
  [ ({ name := "init", pl := "PL-01", group := "reject", pairs := [refusedNull, refusedText, refusedBool, refusedChar],
       forms := bare, shape := initShape }, declared),
    ({ name := "assign", pl := "PL-02", group := "reject", pairs := [refusedNull, refusedText], forms := bare,
       shape := assignShape }, other),
    ({ name := "arg", pl := "PL-04", group := "reject", pairs := [refusedNull, refusedText, refusedBool], forms := [.val, .lit],
       shape := argShape }, other),
    ({ name := "ret", pl := "PL-05", group := "reject", pairs := [refusedNull, refusedChar], forms := [.val, .lit],
       shape := retShape }, other),
    ({ name := "field_init", pl := "PL-12", group := "reject", pairs := [refusedNull, refusedText], forms := [.lit],
       shape := fieldInitShape }, []),
    ({ name := "field_assign", pl := "PL-13", group := "reject", pairs := [refusedNull], forms := [.lit],
       shape := fieldAssignShape }, other),
    ({ name := "array_lit", pl := "PL-14", group := "reject", pairs := [refusedNull], forms := [.lit],
       shape := arrayLitShape }, declared) ]

/-- `as` を書かない格納が、型エラーになるはずの検査 -/
def rejectCases : List ExecCase :=
  rejectPlaces.flatMap fun (p, diags) =>
    p.cases.map fun c => { c with name := "reject_" ++ c.name, expect := [], ending := .reject (["error: "] ++ diags) }

-- 型エラーを期待する組は、どれも、意味論の定義で型エラーになる組である
#guard rejectPlaces.all fun (p, _) => p.pairs.all fun (sub, s) => refuses sub.ty s.val.ty

/-! ## 直接書いたユニオンの宣言 -/

/-- ユニオンの型を直接書いた変数の宣言（先頭の変種と、宣言の場所によらない） -/
def inlineDeclCases : List ExecCase :=
  let pair := "struct CvPair { long a; long b; }"
  let mk (name : String) (decls body : List String) (test : String) : ExecCase :=
    { name := s!"inline_{name}", decls, body := body ++ [s!"int cv_got = {test} ? 1 : 0;", "println(\"{cv_got}\");"], expect := [.exact "1"] }
  [ mk "text_first" [pair] ["CvPair p = CvPair{a: 1, b: 2};", "string | CvPair | null b = p;"] "b is CvPair",
    mk "struct_first" [pair] ["CvPair p = CvPair{a: 1, b: 2};", "CvPair | null b = p;"] "b is CvPair",
    mk "null_first" [] ["int n = 5;", "null | int b = n;"] "b is int",
    mk "global" ["int | null g_count = 5;"] [] "g_count is int" ]

end CmVerify.Items.Cm.Conv10
