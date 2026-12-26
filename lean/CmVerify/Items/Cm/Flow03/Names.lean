import CmVerify.Items.Cm.Flow03.Values

/-!
# CM-FLOW-03 の、enumと文字列の `switch`、文書の例、拒否される書き方

- `enum_*`: 値だけのenumのバリアントを `case` に書く
- `text_*`: 文字列を判別する（内容で比べる）
- `example_*`: チュートリアルの例を、値を渡せる関数にしたもの
- `reject_*`: チュートリアルの「よくある間違い」が、コンパイルエラーになること
-/

namespace CmVerify.Items.Cm.Flow03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Switch

/-- 値だけのenum（名前と、バリアントの名前、宣言での書き方、値） -/
structure EnumDecl where
  name : String
  variants : List (String × String × Int)

/-- enumの宣言 -/
def EnumDecl.text (e : EnumDecl) : String :=
  s!"enum {e.name} \{ {", ".intercalate (e.variants.map fun (n, src, _) => n ++ src)} }"

/-- 値からバリアントの名前を引く -/
def EnumDecl.nameOf (e : EnumDecl) (v : Int) : String :=
  ((e.variants.find? (·.2.2 == v)).map fun (n, _, _) => s!"{e.name}::{n}").getD "?"

/-- 値を省いたenum -/
def plainEnum : EnumDecl := { name := "Side", variants := [("North", "", 0), ("East", "", 1), ("South", "", 2), ("West", "", 3)] }

/-- 値を飛び飛びに指定したenum（省いたものは、前の値の次になる） -/
def sparseEnum : EnumDecl :=
  { name := "Level", variants := [("Low", " = -5", -5), ("Mid", "", -4), ("High", " = 40", 40), ("Top", " = 2147483647", 2147483647)] }

/-- enumを判別する検査 -/
def enumCase (name : String) (e : EnumDecl) (cases : List (List Int)) (other : Bool) : ExecCase :=
  let fn := s!"enum_{name}"
  let tb : Table := { name, cases := cases.map (·.map .one), other }
  { name := fn
    decls := [e.text, giveSource e.name fn e.nameOf tb]
    body := e.variants.map fun (_, _, v) => s!"println(\"\{{fn}({e.nameOf v})}\");"
    expect := e.variants.map fun (n, _, v) => Line.exact (toString (codeOf tb v)) s!"{fn}({n})" }

/-- enumの検査 -/
def enumCases : List ExecCase := [
  enumCase "plain" plainEnum [[0], [1], [2], [3]] false,
  enumCase "else" plainEnum [[2]] true,
  enumCase "or" plainEnum [[0, 2], [1, 3]] false,
  enumCase "or_else" plainEnum [[3, 0]] true,
  enumCase "reversed" plainEnum [[3], [2], [1], [0]] false,
  enumCase "sparse" sparseEnum [[-5], [-4], [40], [2147483647]] false,
  enumCase "sparse_or" sparseEnum [[-5, 2147483647], [40]] true ]

/-- 文字列のリテラル -/
def quote (s : String) : String :=
  let one := fun (c : Char) =>
    if c == '\n' then "\\n" else if c == '\t' then "\\t" else if c == '"' then "\\\"" else if c == '\\' then "\\\\"
    else String.singleton c
  s!"\"{"".intercalate (s.toList.map one)}\""

#guard quote "a\n\t\"\\あ" == "\"a\\n\\t\\\"\\\\あ\""

/-- 文字列を判別する検査（`cases` は文字列の並び、`args` は渡す文字列） -/
def textCase (name : String) (cases : List (List String)) (args : List String) (other : Bool := true)
    (setup : List String := []) (more : List (String × String) := []) : ExecCase :=
  let fn := s!"text_{name}"
  let lit := quote
  let block := fun (head : String) (l : String) => [s!"        {head} \{", s!"            {l}", "        }"]
  let src := "\n".intercalate ([s!"int {fn}(string s) \{", "    switch (s) {"] ++
    (cases.zipIdx.flatMap fun (ps, k) => block s!"case({" | ".intercalate (ps.map lit)})" s!"return {code k};") ++
    (if other then block "else" s!"return {otherCode};" else []) ++
    ["    }", s!"    return {afterCode};", "}"])
  let value := fun (s : String) =>
    match select (· == s) cases with
    | some k => code k
    | none => if other then otherCode else afterCode
  { name := fn
    decls := [src]
    body := (args.zipIdx.flatMap fun (a, i) => [s!"string s{i} = {lit a};", s!"println(\"\{{fn}(s{i})}\");"]) ++ setup ++
      more.map fun (x, _) => s!"println(\"\{{fn}({x})}\");"
    expect := (args.map fun a => Line.exact (toString (value a)) s!"{fn}({lit a})") ++
      more.map fun (x, a) => Line.exact (toString (value a)) s!"{fn}({x})（内容は {lit a}）" }

/-- 文字列の検査 -/
def textCases : List ExecCase := [
  textCase "basic" [["alpha"], ["beta"], ["gamma"]] ["alpha", "beta", "gamma", "delta"],
  textCase "bare" [["alpha"], ["beta"]] ["alpha", "beta", "other"] (other := false),
  textCase "empty" [[""], ["a"]] ["", "a", " "],
  textCase "prefix" [["al"], ["alpha"], ["alphabet"]] ["a", "al", "alp", "alpha", "alphabe", "alphabet", "alphabets"],
  textCase "letter_case" [["Alpha"], ["alpha"], ["ALPHA"]] ["Alpha", "alpha", "ALPHA", "aLPHA"],
  textCase "wide_letters" [["あ"], ["あい"], ["é"]] ["あ", "あい", "い", "é", "e"],
  textCase "escapes" [["a\nb"], ["\t"], ["\""], ["\\"]] ["a\nb", "a", "\t", " ", "\"", "\\", "\\\\"],
  textCase "digits" [["1"], ["01"], ["10"]] ["1", "01", "10", "0"],
  -- 作り方の違う文字列も、内容が同じなら当たる
  textCase "joined" [["alpha"], ["alphabeta"]] ["alpha"]
    (setup := ["string x = \"al\";", "string y = x + \"pha\";", "string z = y + \"beta\";", "string w = z.substring(0, 5);"])
    (more := [("x", "al"), ("y", "alpha"), ("z", "alphabeta"), ("w", "alpha")]),
  textCase "many" ((List.range 40).map fun k => [s!"key{k * 7 % 40}"]) ["key0", "key7", "key33", "key39", "key40", "key"] ]

/-- 仮引数を1つ取る例の検査 -/
def exampleCase (name : String) (decls : List String) (body : List String) (expect : List String) : ExecCase :=
  { name := s!"example_{name}", decls, body
    expect := expect.zipIdx.map fun (t, i) => Line.exact t s!"例の {i + 1} 行目" }

/-- 文書の例 -/
def exampleCases : List ExecCase := [
  -- `docs/tutorials/ja/basics/control-flow.md` の「switch文」の初めの例
  exampleCase "classify" [r#"string classify(string s) {
    switch (s) {
        case("alpha") {
            return "a";
        }
        case("beta") {
            return "b";
        }
        else {
            return "other";
        }
    }
    return "";
}"#]
    ["println(classify(\"alpha\"));", "println(classify(\"beta\"));", "println(classify(\"gamma\"));"] ["a", "b", "other"],
  -- 「基本的なswitch」
  exampleCase "day" [r#"void show_day(int day) {
    switch (day) {
        case(1) {
            println("Monday");
        }
        case(2) {
            println("Tuesday");
        }
        case(3) {
            println("Wednesday");
        }
        case(4) {
            println("Thursday");
        }
        case(5) {
            println("Friday");
        }
        case(6 | 7) {
            println("Weekend");
        }
        else {
            println("Invalid day");
        }
    }
}"#]
    ["for (int day = 0; day < 9; day++) {", "    show_day(day);", "}"]
    ["Invalid day", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Weekend", "Weekend", "Invalid day"],
  -- 「Enum値とswitch」
  exampleCase "status" [r#"enum Status {
    Ok = 0,
    Error = 1,
    Pending = 2
}"#, r#"void show_status(Status status) {
    switch (status) {
        case(Status::Ok) {
            println("Success");
        }
        case(Status::Error) {
            println("Failed");
        }
        case(Status::Pending) {
            println("Waiting");
        }
    }
}"#]
    ["show_status(Status::Ok);", "show_status(Status::Error);", "show_status(Status::Pending);"] ["Success", "Failed", "Waiting"],
  -- 「ORパターン（複数値）」
  exampleCase "or" [r#"void show_group(int x) {
    switch (x) {
        case(1 | 2 | 3) {
            println("1, 2, or 3");
        }
        case(4 | 5) {
            println("4 or 5");
        }
        else {
            println("Other");
        }
    }
}"#]
    ["show_group(1);", "show_group(3);", "show_group(4);", "show_group(5);", "show_group(6);"]
    ["1, 2, or 3", "1, 2, or 3", "4 or 5", "4 or 5", "Other"],
  -- 「範囲パターン」
  exampleCase "score" [r#"void show_grade(int score) {
    switch (score) {
        case(90...100) {
            println("Grade: A");
        }
        case(80...89) {
            println("Grade: B");
        }
        case(70...79) {
            println("Grade: C");
        }
        case(60...69) {
            println("Grade: D");
        }
        else {
            println("Grade: F");
        }
    }
}"#]
    ["show_grade(100);", "show_grade(90);", "show_grade(89);", "show_grade(75);", "show_grade(60);", "show_grade(59);", "show_grade(101);"]
    ["Grade: A", "Grade: A", "Grade: B", "Grade: C", "Grade: D", "Grade: F", "Grade: F"],
  -- 「複合パターン」
  exampleCase "mixed" [r#"void show_match(int x) {
    switch (x) {
        case(1...5 | 10 | 20...30) {
            println("Matched!");
        }
        else {
            println("Not matched");
        }
    }
}"#]
    ["show_match(0);", "show_match(5);", "show_match(6);", "show_match(10);", "show_match(20);", "show_match(30);", "show_match(31);"]
    ["Not matched", "Matched!", "Not matched", "Matched!", "Matched!", "Matched!", "Not matched"],
  -- 「よくある間違い」の「breakを使おうとする」（「出力: "One"のみ」）
  exampleCase "no_break" [r#"void show_one(int x) {
    switch (x) {
        case(1) {
            println("One");
        }
        case(2) {
            println("Two");
        }
    }
}"#]
    ["show_one(1);", "println(\"end\");"] ["One", "end"],
  -- `docs/tutorials/ja/types/enums.md` の「switch文での利用」
  exampleCase "handle_status" ["enum Status { Ok, Error, Pending }", r#"void handle_status(Status s) {
    switch (s) {
        case(Status::Ok) {
            println("All good.");
        }
        case(Status::Error) {
            println("Something went wrong.");
        }
        else {
            println("Still waiting...");
        }
    }
}"#]
    ["handle_status(Status::Error);", "handle_status(Status::Pending);"] ["Something went wrong.", "Still waiting..."] ]

/-- 拒否される書き方（プログラム全体を書く） -/
def rejectCase (name why stmt diag : String) : ExecCase :=
  { name := s!"reject_{name}"
    whole := some (s!"import std::io::println;\n\nint main() \{\n    int x = 1;\n    // {why}\n    switch (x) \{\n{stmt}\n    }\n    return 0;\n}\n")
    expect := []
    ending := .reject [diag] }

/-- 「よくある間違い」の、コンパイルエラーになる書き方 -/
def rejectCases : List ExecCase := [
  -- 「C++風の構文を使う」（「エラー: case()を使う必要がある」）
  rejectCase "colon" "case の値を括弧で囲まない" "        case 1:\n            println(\"One\");" "Expected '('",
  -- 「default を使う」（「エラー: elseを使う」）
  rejectCase "default" "default を書く" "        case(1) { println(\"One\"); }\n        default:\n            println(\"Other\");" "requires case or else" ]

end CmVerify.Items.Cm.Flow03
