import CmVerify.Items.Cm.Op14.Kinds

/-!
# CM-OP-14 の、チュートリアルと仕様書の例

チュートリアルと仕様書に載っている、構造体とenumの `==` と `!=` の例を、書かれたとおりの宣言と文で確かめる。

- 期待する行は、例の値をLeanの値に書き直して `CmVerify/Spec/Equal.lean` の定義で求め、例の注釈と同じであることを、ビルドのときに確かめる
- 例が結果を出力しないときは、結果を出力する文を足す
- 比較でない式（`match` を使う関数の値）が同じ行に出る例では、その部分だけ、例の注釈の値を期待値にする
- 同じ名前の型を違う形で宣言している例（`Point` と `Opt`）は、別のまとまりに分ける
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- 結果の表記（例の値は、どれも結果が決まる） -/
def shown (r : Res Bool) : String := boolText r.val

/-- `int` の値 -/
def i32 (v : Int) : Equal.Value := .int 32 v

/-- `int` の要素の並び -/
def intSeq (vs : List Int) : Equal.Value := .seq (vs.map i32)

/-- `docs/tutorials/ja/advanced/with-keyword.md` の「Eq - 等価比較」の例（結果を出力する文を足した） -/
def exampleDerivePoint : ExecCase :=
  let a : Equal.Value := .record .derived [i32 1, i32 2]
  let b : Equal.Value := .record .derived [i32 1, i32 2]
  { name := "example_derive_point"
    decls := ["#[derive(Eq)]\nstruct Point {\n    int x;\n    int y;\n}"]
    body := [
      "Point a;",
      "a.x = 1;",
      "a.y = 2;",
      "Point b;",
      "b.x = 1;",
      "b.y = 2;",
      "bool same = (a == b);",
      "bool different = (a != b);",
      "println(\"{same} {different}\");" ]
    expect := [Line.exact s!"{shown (Equal.eq a b)} {shown (Equal.ne a b)}" "same と different"] }

-- 注釈は「true（全フィールドの比較）」と「false（!= は == から自動導出）」である
#guard exampleDerivePoint.expect.map (·.text) == ["true false"]

/-- `docs/tutorials/ja/advanced/with-keyword.md` の「Eq - 等価比較」の、スライスと配列のフィールドの例 -/
def exampleBag : ExecCase :=
  let bag := fun (items fixed : List Int) => Equal.Value.record .derived [intSeq items, intSeq fixed]
  let a := bag [1, 2, 3] [7, 8, 9]
  let b := bag [1, 2, 3] [7, 8, 9]
  let pushed := bag ([1, 2, 3] ++ [4]) [7, 8, 9]
  { name := "example_bag"
    decls := ["const int N = 3;", "#[derive(Eq)]\nstruct Bag {\n    int[] items;\n    int[N] fixed;\n}"]
    body := [
      "Bag a;",
      "a.items = [1, 2, 3];",
      "a.fixed = [7, 8, 9];",
      "Bag b;",
      "b.items = [1, 2, 3];",
      "b.fixed = [7, 8, 9];",
      "println(\"{a == b}\");",
      "b.items.push(4);",
      "println(\"{a == b}\");" ]
    expect := [
      Line.exact (shown (Equal.eq a b)) "a == b",
      Line.exact (shown (Equal.eq a pushed)) "b.items.push(4) の後の a == b" ] }

-- 注釈は「true」と「false（スライスの長さが違う）」である
#guard exampleBag.expect.map (·.text) == ["true", "false"]

/-- `docs/tutorials/ja/advanced/with-keyword.md` の「ジェネリック構造体」の例 -/
def examplePair : ExecCase :=
  let p1 : Equal.Value := .record .derived [i32 1, .text "one"]
  let p2 : Equal.Value := .record .derived [i32 1, .text "one"]
  { name := "example_pair"
    decls := ["#[derive(Eq)]\nstruct Pair<T, U> {\n    T first;\n    U second;\n}"]
    body := [
      "Pair<int, string> p1;",
      "p1.first = 1;",
      "p1.second = \"one\";",
      "Pair<int, string> p2;",
      "p2.first = 1;",
      "p2.second = \"one\";",
      "if (p1 == p2) {",
      "    println(\"Equal pairs!\");",
      "}",
      "println(\"end\");" ]
    expect :=
      (if (Equal.eq p1 p2).val then [Line.exact "Equal pairs!" "p1 == p2 が真のときの出力"] else []) ++
      [Line.exact "end" "検査の終わり"] }

#guard examplePair.expect.map (·.text) == ["Equal pairs!", "end"]

/--
`docs/tutorials/ja/advanced/with-keyword.md` の「ユニオン・動的スライスの型引数」の例。

ユニオンの値は、変種の番号とペイロードで表す（同じ節に「ユニオンの等値はタグ一致＋アクティブな変種のペイロード比較」とある）。
-/
def exampleBox : ExecCase :=
  let box := fun (v : Equal.Value) => Equal.Value.record .derived [v]
  let a := box (.variant 0 (some (i32 1)))
  let b := box (.variant 0 (some (i32 1)))
  let s := box (.variant 1 (some (.text "x")))
  let p := box (intSeq [1, 2, 3])
  let q := box (intSeq [1, 2, 3])
  { name := "example_box"
    decls := ["typedef IU = int | string;", "#[derive(Eq)]\nstruct Box<T> { T v; }"]
    body := [
      "Box<IU> a = { v: 1 };",
      "Box<IU> b = { v: 1 };",
      "Box<IU> s = { v: \"x\" };",
      "println(\"{a == b}\");",
      "println(\"{a == s}\");",
      "Box<int[]> p = { v: [1, 2, 3] };",
      "Box<int[]> q = { v: [1, 2, 3] };",
      "println(\"{p == q}\");" ]
    expect := [
      Line.exact (shown (Equal.eq a b)) "a == b",
      Line.exact (shown (Equal.eq a s)) "a == s",
      Line.exact (shown (Equal.eq p q)) "p == q" ] }

-- 注釈は「true（同変種・同値）」「false（変種違い）」「true（スライスは内容比較）」である
#guard exampleBox.expect.map (·.text) == ["true", "false", "true"]

/-- `docs/tutorials/ja/types/enums.md` の「等値比較（==）」と「ユニットバリアントを値として書く」の例が使うenum -/
def exampleOptDecl : String := "enum Opt {\n    None,\n    Some(int)\n}"

/-- `docs/tutorials/ja/types/enums.md` の「等値比較（==）」の、1つ目の例 -/
def exampleEnumOpt : ExecCase :=
  let a : Equal.Value := .variant 1 (some (i32 5))
  let b : Equal.Value := .variant 1 (some (i32 6))
  { name := "example_enum_opt"
    decls := [exampleOptDecl]
    body := [
      "Opt a = Opt::Some(5);",
      "Opt b = Opt::Some(6);",
      "println(\"{a == b}\");",
      "println(\"{a == Opt::Some}\");" ]
    expect := [
      Line.exact (shown (Equal.eq a b)) "a == b",
      Line.exact (shown (Equal.tagIs a 1)) "a == Opt::Some" ] }

-- 注釈は「false（タグは同じでもペイロードが異なる）」と「true（バリアント名との比較はタグのみ）」である
#guard exampleEnumOpt.expect.map (·.text) == ["false", "true"]

/-- `docs/tutorials/ja/types/enums.md` の「等値比較（==）」の、2つ目の例 -/
def exampleEnumMsg : ExecCase :=
  let part := "ab"
  let a : Equal.Value := .variant 1 (some (.text "abc"))
  let b : Equal.Value := .variant 1 (some (.text (part ++ "c")))
  { name := "example_enum_msg"
    decls := ["enum Msg {\n    Quit,\n    Text(string)\n}"]
    body := [
      "string part = \"ab\";",
      "Msg a = Msg::Text(\"abc\");",
      "Msg b = Msg::Text(part + \"c\");",
      "println(\"{a == b}\");",
      "println(\"{a != b}\");" ]
    expect := [Line.exact (shown (Equal.eq a b)) "a == b", Line.exact (shown (Equal.ne a b)) "a != b"] }

-- 注釈は「true（別々に作った文字列でも内容が同じ）」と「false」である
#guard exampleEnumMsg.expect.map (·.text) == ["true", "false"]

/-- `docs/tutorials/ja/types/enums.md` の「ユニットバリアントを値として書く」の例の、`auto` での初期化の部分 -/
def exampleEnumAuto : ExecCase :=
  let n : Equal.Value := .variant 0 none
  { name := "example_enum_auto"
    decls := [exampleOptDecl]
    body := ["auto n = Opt::None;", "println(\"{n == Opt::None}\");"]
    expect := [Line.exact (shown (Equal.eq n (.variant 0 none))) "n == Opt::None"] }

-- 注釈は「true」である
#guard exampleEnumAuto.expect.map (·.text) == ["true"]

/-- `docs/tutorials/ja/types/enums.md` の「Enum型の定義」の例 -/
def exampleStatus : ExecCase :=
  let s : Equal.Value := .variant 0 none
  { name := "example_status"
    decls := ["enum Status {\n    Ok,\n    Error,\n    Pending\n}"]
    body := [
      "Status s = Status::Ok;",
      "if (s == Status::Ok) {",
      "    println(\"Success!\");",
      "}",
      "println(\"end\");" ]
    expect :=
      (if (Equal.tagIs s 0).val then [Line.exact "Success!" "s == Status::Ok が真のときの出力"] else []) ++
      [Line.exact "end" "検査の終わり"] }

#guard exampleStatus.expect.map (·.text) == ["Success!", "end"]

/--
`docs/tutorials/ja/types/enums.md` の「Enumのメソッド（inherent impl）」の例の、値だけのenumの部分。

`c.name()` は `match` の値なので、例の注釈の値（`green`）を期待値にする。
-/
def exampleColorMethod : ExecCase :=
  let c : Equal.Value := .variant 1 none
  { name := "example_color_method"
    decls := [
      "enum Color { Red, Green, Blue }",
      "\n".intercalate [
        "impl Color {",
        "    string name() {",
        "        return match (self) {",
        "            Color::Red => \"red\",",
        "            Color::Green => \"green\",",
        "            Color::Blue => \"blue\",",
        "        };",
        "    }",
        "    bool is_warm() { return self == Color::Red; }",
        "}" ] ]
    body := ["Color c = Color::Green;", "println(\"{c.name()} {c.is_warm()}\");"]
    expect := [Line.exact s!"green {shown (Equal.tagIs c 0)}" "c.name() と c.is_warm()"] }

-- 注釈は「green false」である
#guard exampleColorMethod.expect.map (·.text) == ["green false"]

/--
`docs/tutorials/ja/advanced/operators.md` の「比較演算子」の例の、`Eq` の部分。

2つの値は等しくないので、`equal` は出力されない。
-/
def exampleImplPoint : ExecCase :=
  let p1 : Equal.Value := .record (.custom [0, 1]) [i32 1, i32 2]
  let p2 : Equal.Value := .record (.custom [0, 1]) [i32 3, i32 4]
  { name := "example_impl_point"
    decls := [
      "struct Point {\n    int x;\n    int y;\n}",
      "\n".intercalate [
        "impl Point for Eq {",
        "    operator bool ==(Point other) {",
        "        return self.x == other.x && self.y == other.y;",
        "    }",
        "}" ] ]
    body := [
      "Point p1 = Point{x: 1, y: 2};",
      "Point p2 = Point{x: 3, y: 4};",
      "if (p1 == p2) { println(\"equal\"); }",
      "println(\"end\");" ]
    expect :=
      (if (Equal.eq p1 p2).val then [Line.exact "equal" "p1 == p2 が真のときの出力"] else []) ++
      [Line.exact "end" "検査の終わり"] }

#guard exampleImplPoint.expect.map (·.text) == ["end"]

/--
`docs/design/CANONICAL_SPEC.md` の10.16節の例。

`unwrap_or(Opt::None, 7)` は `match` の値なので、例の注釈の値（`7`）を期待値にする。
-/
def exampleSpecTag : ExecCase :=
  let s : Equal.Value := .variant 0 (some (i32 2))
  { name := "example_spec_tag"
    decls := [
      "enum Opt { Some(int), None }",
      "\n".intercalate [
        "int unwrap_or(Opt o, int d) {",
        "    return match (o) {",
        "        Opt::Some(v) => v,",
        "        Opt::None => d,",
        "    };",
        "}" ] ]
    body := [
      "println(\"{unwrap_or(Opt::None, 7)}\");",
      "Opt s = Opt::Some(2);",
      "bool is_some = s == Opt::Some;",
      "println(\"{is_some}\");" ]
    expect := [
      Line.exact "7" "注釈の値: unwrap_or(Opt::None, 7) は 7",
      Line.exact (shown (Equal.tagIs s 0)) "s == Opt::Some" ] }

-- 注釈は「出力: 7」と「出力: true」である
#guard exampleSpecTag.expect.map (·.text) == ["7", "true"]

/-- 例の検査（`Point` を `Eq` の導出で、`Opt` を `None` が先の形で宣言する例） -/
def exampleCases : List ExecCase :=
  [exampleDerivePoint, exampleBag, examplePair, exampleBox, exampleEnumOpt, exampleEnumMsg, exampleEnumAuto, exampleStatus, exampleColorMethod]

/-- 例の検査（`Point` に `operator ==` を書き、`Opt` を `Some` が先の形で宣言する例） -/
def exampleOtherCases : List ExecCase := [exampleImplPoint, exampleSpecTag]

-- 同じまとまりの例は、同じ名前の型を、違う形で宣言していない
#guard [exampleCases, exampleOtherCases].all fun cs =>
  let decls := dedup (cs.flatMap (·.decls))
  let heads := decls.filterMap fun d =>
    let ws := (d.replace "\n" " ").splitOn " "
    let ws := ws.filter (· != "#[derive(Eq)]")
    match ws with
    | "struct" :: n :: _ => some s!"struct {(n.splitOn "<").headD n}"
    | "enum" :: n :: _ => some s!"enum {n}"
    | _ => none
  (dedup heads).length == heads.length

end CmVerify.Items.Cm.Op14
