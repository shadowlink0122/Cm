import CmVerify.Items.Cm.Conv05.Types

/-!
# CM-CONV-05 の、バリアントに割り当てられる値

宣言の形を変えた値enumについて、それぞれのバリアントを `int` へ変換した値が、`CmVerify/Spec/Enum.lean` の `assign` の値と同じであることを確かめる。

- `value_name_<enum>`: バリアントの名前を、出力する式の中で直接 `as int` で変換する
- `value_var_<enum>`: バリアントをローカル変数に入れ、`as int` で変換するだけの関数へ渡す
- `value_global_<enum>`: グローバルの `const` の初期化子で、バリアントの名前を `as int` で変換する

入れ子のenumの型は、配列の要素の型として宣言できないので、値は1つずつローカル変数に入れる。
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen
open CmVerify.Spec

/-- バリアントの値の行 -/
def valueLines (e : EnumDecl) : List Line := e.members.map (toLine e .int)

/-- enumの値を `as int` で変換するだけの関数 -/
def codeSource (e : EnumDecl) : String := s!"int code_{e.tag}({e.ty} d) \{ return d as int; }"

/-- バリアントの名前を、出力する式の中で直接変換する検査 -/
def valueNameCase (e : EnumDecl) : ExecCase :=
  { name := s!"value_name_{e.tag}"
    decls := [e.source]
    body := e.names.map fun n => s!"println(\"\{{e.variant n} as int}\");"
    expect := valueLines e }

/-- バリアントをローカル変数に入れ、変換するだけの関数へ渡す検査 -/
def valueVarCase (e : EnumDecl) : ExecCase :=
  { name := s!"value_var_{e.tag}"
    decls := [e.source, codeSource e]
    body := e.names.zipIdx.flatMap fun (n, i) =>
      [s!"{e.ty} d{i} = {e.variant n};", s!"println(\"\{code_{e.tag}(d{i})}\");"]
    expect := valueLines e }

/-- グローバルの `const` の初期化子で変換する検査 -/
def valueGlobalCase (e : EnumDecl) : ExecCase :=
  let name := fun (i : Nat) => s!"VK_{e.tag}_{i}"
  { name := s!"value_global_{e.tag}"
    decls := e.source :: e.names.zipIdx.map fun (n, i) => s!"const int {name i} = {e.variant n} as int;"
    body := e.names.zipIdx.map fun (_, i) => s!"println(\"\{{name i}}\");"
    expect := valueLines e }

/-- バリアントに割り当てられる値の検査の全て -/
def valueCases : List ExecCase :=
  valueEnums.flatMap fun e => [valueNameCase e, valueVarCase e, valueGlobalCase e]

-- チュートリアルの `Direction` の値（`North` は `0`、`East` は `1`、`South` は `10`、`West` は `11`）
#guard (valueNameCase directionEnum).expect.map (·.text) == ["0", "1", "10", "11"]
-- チュートリアルと仕様書の6.2節の `Category` の値（`A` は `5`、`B` は `6`）と、`Category::Sub` の値（`MEM` は `10`）
#guard (valueNameCase categoryEnum).expect.map (·.text) == ["5", "6"]
#guard (valueNameCase subEnum).expect.map (·.text) == ["10", "11"]
#guard (valueNameCase subEnum).body == [
  "println(\"{Category::Sub::MEM as int}\");",
  "println(\"{Category::Sub::REG as int}\");" ]
#guard (valueVarCase subEnum).body.take 2 == [
  "Category::Sub d0 = Category::Sub::MEM;",
  "println(\"{code_sub(d0)}\");" ]
#guard (valueGlobalCase levelEnum).decls == [
  "enum Level { Low = -5, Mid, High = 100 }",
  "const int VK_level_0 = Level::Low as int;",
  "const int VK_level_1 = Level::Mid as int;",
  "const int VK_level_2 = Level::High as int;" ]
-- 入れ子の宣言の次のバリアントの値は、入れ子の宣言が無いときと同じである
#guard (valueNameCase mixedEnum).expect.map (·.text) == ["0", "1", "7", "8"]
#guard (valueNameCase frontEnum).expect.map (·.text) == ["0", "1"]
#guard (valueNameCase innerEnum).expect.map (·.text) == ["3", "4"]
-- 値を大きい方から書いたenumの、省いた値は、前の値に `1` を足した値である
#guard (valueNameCase downEnum).expect.map (·.text) == ["30", "20", "10", "11"]
#guard (valueNameCase edgeEnum).expect.map (·.text) ==
  ["-2147483648", "-2147483647", "-1", "0", "1", "255", "256", "32768", "65536", "2147483647"]

end CmVerify.Items.Cm.Conv05
