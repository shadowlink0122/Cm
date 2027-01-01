import CmVerify.Item

/-!
# CM-CONV-05 の、型エラーになる変換

値enumが `int` と互換であることの境目を、コンパイラが拒否するはずのプログラムで確かめる。

`docs/design/CANONICAL_SPEC.md` の10.16節は、ペイロード付きenumのユニットバリアントを「`int`の変数や引数へ渡すと、型不一致のコンパイルエラーになる」と定めている。

- `reject_payload_decl`: `int k = Opt::None;`（10.16節とチュートリアルが、診断の文面 `Type mismatch in variable declaration 'k': expected 'int', got 'Opt'` を載せている）
- `reject_payload_local`: ユニットバリアントを入れた変数で、`int` の変数を初期化する
- `reject_payload_store`: ユニットバリアントを、`int` の変数へ代入する
- `reject_payload_arg`: ユニットバリアントを、`int` の仮引数へ渡す
- `reject_payload_arg_local`: ユニットバリアントを入れた変数を、`int` の仮引数へ渡す

`docs/tutorials/ja/types/enums.md` の「よくある間違い」の「異なるEnum型間の代入」は、「名前が異なる Enum は別の型として扱われるため、直接代入することはできません」と書き、値enumどうしの例に「エラー: 型が一致しません」と注釈している（英語版の注釈は `Error: Type mismatch`）。

- `reject_other_enum_decl`: チュートリアルの例（`B val_b = val_a;`）
- `reject_other_enum_name`: 別のenumのバリアントの名前で、変数を初期化する
- `reject_other_enum_store`: 別のenumの値を、変数へ代入する

診断は、文面を文書が載せているものはその文面で、載せていないものは、エラーであることと、型の不一致であること（`mismatch`）で確かめる。
`return` に書いたユニットバリアントと、別のenumの値の実引数と `return` は、拒否されることを直接に定めた文が無いので、確かめない。
-/

namespace CmVerify.Items.Cm.Conv05

/-- 10.16節の例の、ペイロード付きenum -/
def optSource : String := "enum Opt { Some(int), None }"

/-- 文書が載せている、変数の宣言での診断の文面 -/
def payloadDeclDiag : List String := ["error: ", "Type mismatch in variable declaration 'k': expected 'int', got 'Opt'"]

/-- 文面を文書が載せていない、型の不一致の診断 -/
def mismatchDiag : List String := ["error: ", "mismatch"]

/-- ペイロード付きenumのユニットバリアントを `int` へ渡す検査 -/
def payloadRejects : List ExecCase := [
  { name := "reject_payload_decl"
    decls := [optSource]
    body := ["int k = Opt::None;", "println(\"{k}\");"]
    expect := []
    ending := .reject payloadDeclDiag },
  { name := "reject_payload_local"
    decls := [optSource]
    body := ["Opt o = Opt::None;", "int k = o;", "println(\"{k}\");"]
    expect := []
    ending := .reject mismatchDiag },
  { name := "reject_payload_store"
    decls := [optSource]
    body := ["int k = 0;", "k = Opt::None;", "println(\"{k}\");"]
    expect := []
    ending := .reject mismatchDiag },
  { name := "reject_payload_arg"
    decls := [optSource, "int take_int(int n) { return n; }"]
    body := ["println(\"{take_int(Opt::None)}\");"]
    expect := []
    ending := .reject mismatchDiag },
  { name := "reject_payload_arg_local"
    decls := [optSource, "int take_int(int n) { return n; }"]
    body := ["Opt o = Opt::None;", "println(\"{take_int(o)}\");"]
    expect := []
    ending := .reject mismatchDiag } ]

/-- チュートリアルの「異なるEnum型間の代入」の例の宣言 -/
def otherEnumDecls : List String := ["enum A { X }", "enum B { X }"]

/-- 別の値enumの値を代入する検査 -/
def otherEnumRejects : List ExecCase := [
  { name := "reject_other_enum_decl"
    decls := otherEnumDecls
    body := ["A val_a = A::X;", "B val_b = val_a;", "println(\"{val_b as int}\");"]
    expect := []
    ending := .reject mismatchDiag },
  { name := "reject_other_enum_name"
    decls := otherEnumDecls
    body := ["B val_b = A::X;", "println(\"{val_b as int}\");"]
    expect := []
    ending := .reject mismatchDiag },
  { name := "reject_other_enum_store"
    decls := otherEnumDecls
    body := ["A val_a = A::X;", "B val_b = B::X;", "val_b = val_a;", "println(\"{val_b as int}\");"]
    expect := []
    ending := .reject mismatchDiag } ]

/-- 型エラーになる変換の検査の全て -/
def rejectCases : List ExecCase := payloadRejects ++ otherEnumRejects

-- どの検査も、診断に含まれるはずの文字列を持つ
#guard rejectCases.all fun c =>
  match c.ending with
  | .reject diags => !diags.isEmpty && diags.all (!·.isEmpty) && c.expect.isEmpty
  | _ => false

end CmVerify.Items.Cm.Conv05
