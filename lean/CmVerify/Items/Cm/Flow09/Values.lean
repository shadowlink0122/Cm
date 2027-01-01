import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-09 のうち、取り出す値と、呼び出し元へ渡す失敗の値

`?` を付けた式の型と、囲む関数の戻り値の型は、成功の値の型が違ってよい。
失敗の値は、成功の値の型の大きさが違っても、変わらずに呼び出し元へ届く。

- `take_*`: 成功の値の型ごとに、`Result` と `Option` から取り出した値を確かめる
- `fail_*`: 失敗の値の型ごとに、`?` が呼び出し元へ渡した値を確かめる
- `carry_*`: 呼び出した関数の成功の値の型、囲む関数の成功の値の型、失敗の値の型の、大きさの組み合わせ
- `none_*`: `Option` の成功の値の型の、大きさの組み合わせ
-/

namespace CmVerify.Items.Cm.Flow09

open CmVerify.Gen.Flow

/-- 関数の定義 -/
def fn (head : String) (body : List String) : String := "\n".intercalate ([head ++ " {"] ++ body.map ("    " ++ ·) ++ ["}"])

/-- 24バイトの構造体 -/
def wide : ValueType :=
  { name := "wide", type := "Wide", shown := "{x.a} {x.b} {x.c}", decls := ["struct Wide { long a; long b; long c; }"]
    values := [("Wide { a: 1, b: 4294967296, c: -3 }", "1 4294967296 -3"), ("Wide { a: -4, b: 5, c: 6 }", "-4 5 6"), ("Wide { a: 7, b: 8, c: 9 }", "7 8 9"), ("Wide { a: 0, b: 0, c: 0 }", "0 0 0")] }

/-- 固定長配列と、ユニオン（どちらも、別名で書く） -/
def aliased : List ValueType :=
  [ { name := "array", type := "Row", shown := "{x[0]} {x[1]} {x[2]}", decls := ["typedef Row = int[3];", fn "Row row_from(int a, int b, int c)" ["Row r = [a, b, c];", "return r;"]]
      values := [("row_from(1, 2, 3)", "1 2 3"), ("row_from(-4, 5, 2147483647)", "-4 5 2147483647"), ("row_from(7, 8, 9)", "7 8 9")] },
    { name := "union", type := "Num", shown := "{num_text(x)}"
      decls := ["typedef Num = int | string;", fn "Num num_int(int v)" ["Num n = v;", "return n;"], fn "Num num_string(string v)" ["Num n = v;", "return n;"],
        fn "string num_text(Num n)" ["match (n) {", "    int i => { return \"int {i}\"; }", "    string s => { return \"string {s}\"; }", "}"]]
      values := [("num_int(5)", "int 5"), ("num_string(\"five\")", "string five"), ("num_int(-6)", "int -6")] } ]

/-- 名前で選んだ型 -/
def typeOf (name : String) : ValueType := ((valueTypes ++ [wide]).find? (·.name == name)).getD wide

/-- `0` から `2` までの番号の値を返す関数（値を作る式を、`Option` や `Result` を返す関数の外に置く） -/
def valueFn (t : ValueType) : String :=
  fn s!"{t.type} value_{t.name}(int k)" (([0, 1].map fun (k : Nat) => s!"if (k == {k}) \{ return {t.source k}; }") ++ [s!"return {t.source 2};"])

/-- `k` 番目の値を返す文（値を変数に入れてから包む） -/
def giving (t : ValueType) (k : Nat) (wrapper : String) : List String := [s!"{t.type} v{k} = value_{t.name}({k});", s!"return {wrapper}(v{k});"]

/-- `k` が `0` なら失敗し、他は `k` 番目の成功の値を返す関数 -/
def makeResult (ok err : ValueType) : String × String :=
  let name := s!"make_{ok.name}_{err.name}"
  (name, fn s!"Result<{ok.type}, {err.type}> {name}(int k)"
    (["if (k == 0) {"] ++ (giving err 0 "Result::Err").map ("    " ++ ·) ++ ["}", "if (k == 1) {"] ++ (giving ok 1 "Result::Ok").map ("    " ++ ·) ++ ["}"] ++ giving ok 2 "Result::Ok"))

/-- `k` が `0` なら失敗し、他は `k` 番目の値を返す関数 -/
def makeOption (t : ValueType) : String × String :=
  let name := s!"make_{t.name}"
  (name, fn s!"Option<{t.type}> {name}(int k)"
    (["if (k == 0) {", "    return Option::None;", "}", "if (k == 1) {"] ++ (giving t 1 "Option::Some").map ("    " ++ ·) ++ ["}"] ++ giving t 2 "Option::Some"))

/-- 使う型の宣言 -/
def declsOf (ts : List ValueType) : List String := ts.flatMap fun t => t.decls ++ [t.showText, valueFn t]

/-- `Result` を返す関数の中の `?`（取り出した値と、戻り値の両方を出力する） -/
def resultCase (name : String) (ok out err : ValueType) : ExecCase :=
  let (make, makeText) := makeResult ok err
  written name (([0, 1, 2].map fun (k : Nat) => [s!"match ({name}({k})) \{", s!"    Result::Ok(o) => \{ println(\"ok\"); {out.show}(o); }", s!"    Result::Err(e) => \{ println(\"err\"); {err.show}(e); }", "}"]).flatten)
    (["err", err.line 0] ++ [1, 2].flatMap fun k => [ok.line k, "ok", out.line k])
    (declsOf [ok, out, err] ++ [makeText,
      fn s!"Result<{out.type}, {err.type}> {name}(int k)" ([s!"{ok.type} taken = {make}(k)?;", s!"{ok.show}(taken);", "if (k == 1) {"] ++ (giving out 1 "Result::Ok").map ("    " ++ ·) ++ ["}"] ++ giving out 2 "Result::Ok")])

/-- `Option` を返す関数の中の `?` -/
def optionCase (name : String) (some_ out : ValueType) : ExecCase :=
  let (make, makeText) := makeOption some_
  written name (([0, 1, 2].map fun (k : Nat) => [s!"match ({name}({k})) \{", s!"    Option::Some(o) => \{ println(\"some\"); {out.show}(o); }", "    Option::None => println(\"none\"),", "}"]).flatten)
    (["none"] ++ [1, 2].flatMap fun k => [some_.line k, "some", out.line k])
    (declsOf [some_, out] ++ [makeText,
      fn s!"Option<{out.type}> {name}(int k)" ([s!"{some_.type} taken = {make}(k)?;", s!"{some_.show}(taken);", "if (k == 1) {"] ++ (giving out 1 "Option::Some").map ("    " ++ ·) ++ ["}"] ++ giving out 2 "Option::Some")])

def takeCases : List ExecCase :=
  (valueTypes ++ aliased).flatMap fun t => [resultCase s!"take_{t.name}_ok" t (typeOf "int") (typeOf "string"), optionCase s!"take_{t.name}_some" t (typeOf "int")]

/-- 失敗の値を、2つの関数の `?` を通して渡す検査 -/
def failCases : List ExecCase :=
  (valueTypes ++ aliased).map fun t =>
    let name := s!"fail_{t.name}"
    written name ([0, 1, 2, 3].flatMap fun (k : Nat) => [s!"match ({name}({k})) \{", "    Result::Ok(o) => println(\"ok {o}\"),", s!"    Result::Err(e) => {t.show}(e),", "}"]) [t.line 0, t.line 1, t.line 2, "ok 3"]
      (declsOf [t] ++
        [ fn s!"Result<int, {t.type}> {name}_inner(int k)" (([0, 1, 2].flatMap fun (k : Nat) => [s!"if (k == {k}) \{"] ++ (giving t k "Result::Err").map ("    " ++ ·) ++ ["}"]) ++ ["return Result::Ok(k);"]),
          fn s!"Result<string, {t.type}> {name}_middle(int k)" [s!"int n = {name}_inner(k)?;", "return Result::Ok(\"n{n}\");"],
          fn s!"Result<long, {t.type}> {name}(int k)" [s!"string s = {name}_middle(k)?;", "return Result::Ok(s == \"n3\" ? 3 as long : 4 as long);"] ])

/-- 大きさの違う型（1、8、16、24バイトと、文字列） -/
def sizes : List String := ["tiny", "ulong", "struct", "wide"]

def carryCases : List ExecCase :=
  sizes.flatMap fun ok => sizes.flatMap fun out => ["tiny", "string", "struct", "wide"].map fun err => resultCase s!"carry_{ok}_{out}_{err}" (typeOf ok) (typeOf out) (typeOf err)

def noneCases : List ExecCase := sizes.flatMap fun some_ => sizes.map fun out => optionCase s!"none_{some_}_{out}" (typeOf some_) (typeOf out)

end CmVerify.Items.Cm.Flow09
