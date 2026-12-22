import CmVerify.Items.Cm.Op14.Kinds

/-!
# CM-OP-14 の、コンパイラが拒否する比較の検査

`docs/design/CANONICAL_SPEC.md` の10.7節が、型検査のコンパイルエラーと定めている比較を確かめる。

- `Eq` を実装していない構造体どうしの `==` と `!=`
  - 「未実装の構造体比較は型検査段のコンパイルエラーになる」
  - 診断は `Cannot compare values of struct type '<型名>' with '==' / '!=': implement Eq (with Eq) for '<型名>'` である（`==` でも `!=` でも、同じ文面になる）
  - `docs/tutorials/ja/types/structs.md` の「構造体の直接比較」にも、同じ規則がある
- インターフェース値のフィールドを持つ構造体への `Eq` の導出
  - 「インターフェース値のフィールドを持つ構造体（`with Eq` / `#[derive(Eq)]` は `Cannot derive 'Eq' for struct '<型名>'` の診断になる）」
- インターフェース値をペイロードに持つenumどうしの `==` と `!=`
  - 「組込みの比較がインターフェース値へ到達する値の `==` / `!=` も、同じく型検査のコンパイルエラーになる」
  - 診断は `Cannot compare values of type '<型名>' with '==': the comparison reaches a value of interface type '<インターフェース名>', which has no built-in equality` である
  - 到達する値の例に「インターフェース値をペイロードに持つenum（`Option`・`Result`を含む）」が挙がっている

10.7節の2つ目の診断の文面は `==` の形で書かれているので、`!=` の検査では、演算子より前の部分と、後ろの部分を別々に探す。

10.7節は「バリアント名との比較（`e == E::N`・`o == Option::None`）はタグだけを比べるため、ペイロードがインターフェース値でも受理される」とも定めているので、受理されて、タグだけで結果が決まることも確かめる。

インターフェースと構造体は、チュートリアルの「インターフェース値」の節の `Counter` と `Tally` と同じ形にする。
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- `Eq` を実装していない構造体 -/
def bareDecl : String := "struct Bare { int key; int note; }"

/-- `Eq` を実装していない構造体どうしの比較の診断（`==` でも `!=` でも同じ） -/
def bareDiag : String := "Cannot compare values of struct type 'Bare' with '==' / '!=': implement Eq (with Eq) for 'Bare'"

/-- `Eq` を実装していない構造体の値を2つ作る文 -/
def bareValues : List String := ["Bare x = Bare{key: 1, note: 10};", "Bare y = Bare{key: 1, note: 10};"]

/-- `Eq` を実装していない構造体どうしを比べ、結果を `bool` の変数へ入れる -/
def rejectBareBool (rel : Rel) : ExecCase :=
  { name := s!"reject_plain_{rel.name}_bool"
    decls := [bareDecl]
    body := bareValues ++ [s!"bool r = x {rel.symbol} y;", "println(\"{r}\");"]
    expect := []
    ending := .reject [bareDiag] }

/-- `Eq` を実装していない構造体どうしを、`if` の条件で比べる -/
def rejectBareIf (rel : Rel) : ExecCase :=
  { name := s!"reject_plain_{rel.name}_if"
    decls := [bareDecl]
    body := bareValues ++ [s!"if (x {rel.symbol} y) \{ println(\"yes\"); }"]
    expect := []
    ending := .reject [bareDiag] }

/-- `Eq` を実装していない構造体を仮引数で受け取り、関数の中で比べる（値を1つも作らなくても拒否される） -/
def rejectBareParam (rel : Rel) : ExecCase :=
  { name := s!"reject_plain_{rel.name}_param"
    decls := [bareDecl, s!"bool compare_bare(Bare x, Bare y) \{ return x {rel.symbol} y; }"]
    body := ["println(\"unreachable\");"]
    expect := []
    ending := .reject [bareDiag] }

/-- インターフェースと、それを実装する構造体 -/
def counterDecls : List String := [
  "interface Counter { void inc(); int get(); }",
  "struct Tally { int n; }",
  "impl Tally for Counter { void inc() { self.n = self.n + 1; } int get() { return self.n; } }" ]

/-- インターフェース値のフィールドを持つ構造体へ、`Eq` を導出する（比較を1つも書かなくても拒否される） -/
def rejectDerive (sx : String) (decl : String) : ExecCase :=
  { name := s!"reject_derive_interface_{sx}"
    decls := counterDecls ++ [decl]
    body := ["println(\"unreachable\");"]
    expect := []
    ending := .reject ["Cannot derive 'Eq' for struct 'Holder'"] }

/-- 診断のうち、型の名前までの部分（`ty` は、比べた値の型） -/
def reachHead (ty : String) : String := s!"Cannot compare values of type '{ty}' with"

/-- 診断のうち、演算子より後ろの部分 -/
def reachTail : String := "the comparison reaches a value of interface type 'Counter', which has no built-in equality"

/-- 診断に含まれるはずの文字列（`==` は、10.7節の文面どおりに演算子まで続けて探す） -/
def reachDiags (ty : String) (rel : Rel) : List String :=
  match rel with
  | .eq => [s!"{reachHead ty} '=='", reachTail]
  | .ne => [reachHead ty, reachTail]

/-- インターフェース値を1つ作る文 -/
def counterValue : List String := ["Tally t = Tally{n: 3};", "Counter a = t;"]

/-- インターフェース値をペイロードに持つenum -/
def slotDecl : String := "enum Slot { Empty, Filled(Counter) }"

/-- インターフェース値をペイロードに持つenumどうしを比べる -/
def rejectSlot (rel : Rel) : ExecCase :=
  { name := s!"reject_enum_interface_{rel.name}"
    decls := counterDecls ++ [slotDecl]
    body := counterValue ++ [
      "Slot s = Slot::Filled(a);",
      "Slot e = Slot::Filled(a);",
      "println(\"{" ++ s!"s {rel.symbol} e" ++ "}\");" ]
    expect := []
    ending := .reject (reachDiags "Slot" rel) }

/-- インターフェース値をペイロードに持つ `Option` どうしを比べる -/
def rejectOption (rel : Rel) : ExecCase :=
  { name := s!"reject_option_interface_{rel.name}"
    decls := counterDecls
    body := counterValue ++ [
      "Option<Counter> s = Option::Some(a);",
      "Option<Counter> e = Option::Some(a);",
      "println(\"{" ++ s!"s {rel.symbol} e" ++ "}\");" ]
    expect := []
    ending := .reject (reachDiags "Option<Counter>" rel) }

/-- コンパイラが拒否する比較の検査 -/
def rejectCases : List ExecCase :=
  Rel.all.flatMap (fun rel => [rejectBareBool rel, rejectBareIf rel, rejectBareParam rel]) ++
  [ rejectDerive "with" "struct Holder with Eq { Counter c; int k; }",
    rejectDerive "derive" "#[derive(Eq)]\nstruct Holder { int k; Counter c; }" ] ++
  Rel.all.flatMap fun rel => [rejectSlot rel, rejectOption rel]

/--
インターフェース値をペイロードに持つenumの値と、バリアントの名前の `==` か `!=`（受理されて、タグだけで結果が決まる）。

意味論の値のペイロードには、仮の値を置く（タグだけの比較は、ペイロードを見ない）。
-/
def acceptSlotName (rel : Rel) : ExecCase :=
  let filled : Equal.Value := .variant 1 (some (.int 32 0))
  let empty : Equal.Value := .variant 0 none
  { name := s!"accept_enum_interface_name_{rel.name}"
    decls := counterDecls ++ [slotDecl]
    body := counterValue ++ [
      "Slot s = Slot::Filled(a);",
      "Slot e = Slot::Empty;",
      "println(\"{" ++ s!"s {rel.symbol} Slot::Filled" ++ "} {" ++ s!"s {rel.symbol} Slot::Empty" ++ "} {" ++
        s!"e {rel.symbol} Slot::Filled" ++ "} {" ++ s!"e {rel.symbol} Slot::Empty" ++ "}\");" ]
    expect := [
      lineOf [rel.evalTag filled 1, rel.evalTag filled 0, rel.evalTag empty 1, rel.evalTag empty 0]
        s!"Slot::Filled の値と Slot::Empty の値を、2つのバリアントの名前と {rel.symbol} で比べた結果" ] }

/-- インターフェース値をペイロードに持つ `Option` の値と、`Option::None` の `==` か `!=`（受理されて、タグだけで結果が決まる） -/
def acceptOptionName (rel : Rel) : ExecCase :=
  let some' : Equal.Value := .variant 1 (some (.int 32 0))
  let none' : Equal.Value := .variant 0 none
  { name := s!"accept_option_interface_name_{rel.name}"
    decls := counterDecls
    body := counterValue ++ [
      "Option<Counter> o = Option::Some(a);",
      "Option<Counter> n = Option::None;",
      "println(\"{" ++ s!"o {rel.symbol} Option::None" ++ "} {" ++ s!"n {rel.symbol} Option::None" ++ "}\");" ]
    expect := [
      lineOf [rel.evalTag some' 0, rel.evalTag none' 0]
        s!"Option::Some の値と Option::None の値を、Option::None と {rel.symbol} で比べた結果" ] }

/-- インターフェース値をペイロードに持つenumの、バリアントの名前との比較の検査 -/
def acceptCases : List ExecCase := Rel.all.flatMap fun rel => [acceptSlotName rel, acceptOptionName rel]

#guard reachDiags "Slot" .eq == [
  "Cannot compare values of type 'Slot' with '=='",
  "the comparison reaches a value of interface type 'Counter', which has no built-in equality" ]
#guard reachDiags "Option<Counter>" .ne == [
  "Cannot compare values of type 'Option<Counter>' with",
  "the comparison reaches a value of interface type 'Counter', which has no built-in equality" ]
#guard (rejectBareBool .eq).body == ["Bare x = Bare{key: 1, note: 10};", "Bare y = Bare{key: 1, note: 10};", "bool r = x == y;", "println(\"{r}\");"]
#guard (rejectBareIf .ne).body.getLast? == some "if (x != y) { println(\"yes\"); }"
#guard (rejectBareParam .ne).decls.getLast? == some "bool compare_bare(Bare x, Bare y) { return x != y; }"
#guard (rejectSlot .eq).body.getLast? == some "println(\"{s == e}\");"
#guard rejectCases.length == 12 && rejectCases.all (·.alone)
-- 拒否されるはずの検査は、どれも、診断に含まれるはずの文字列を1つ以上持つ
#guard rejectCases.all fun c =>
  match c.ending with
  | .reject diags => !diags.isEmpty && c.expect.isEmpty
  | _ => false
#guard (acceptSlotName .eq).body.getLast? ==
  some "println(\"{s == Slot::Filled} {s == Slot::Empty} {e == Slot::Filled} {e == Slot::Empty}\");"
#guard ((acceptSlotName .eq).expect.map (·.text)) == ["true false false true"]
#guard ((acceptSlotName .ne).expect.map (·.text)) == ["false true true false"]
#guard ((acceptOptionName .eq).expect.map (·.text)) == ["false true"]
#guard ((acceptOptionName .ne).expect.map (·.text)) == ["true false"]

end CmVerify.Items.Cm.Op14
