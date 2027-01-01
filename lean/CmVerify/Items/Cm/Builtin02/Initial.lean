import CmVerify.Items.Cm.Builtin02.Captures

/-!
# CM-BUILTIN-02 の、`reduce` の初期値に書いたリテラル

`xs.reduce(add, 0)` の `0` のように、初期値へリテラルを直接書いた形を、アキュムレータの型ごとに確かめる。

- `docs/tutorials/ja/basics/arrays.md` の例は、`numbers.reduce(add, 0)` と書いている
- 同じ文書の「`reduce` の結果型はコールバックのアキュムレータ型に従います」により、初期値は、アキュムレータの型の値として扱われる
- ほかの検査は、リテラルの型がアキュムレータの型と違うときは、初期値を変数か `as` で渡す（`acc_same_` を除く）

幅の狭い整数、`ufloat`、`udouble` は、名前つきの関数だけで確かめる（ラムダは、`acc_same_` と、`Odd.lean` の `ufloat` と `udouble` の検査で確かめる）。
-/

namespace CmVerify.Items.Cm.Builtin02

open CmVerify.Gen
open CmVerify.Gen.Elements

/-- アキュムレータの型ごとの、並び、初期値のリテラル、確かめる式、期待する行 -/
def initialKinds : List (String × String × String × String × String) := [
  ("int", "[1, 2, 3]", "0", "r", "6"),
  ("uint", "[1, 2, 4000000000]", "5", "r", "4000000008"),
  ("long", "[1000000000, 2000000000, 3000000000]", "0", "r", "6000000000"),
  ("ulong", "[1, 2, 9000000000]", "7", "r", "9000000010"),
  ("double", "[1.5, 2.25]", "0", "r == 3.75", "true"),
  ("double", "[1.5, 2.25]", "1.5", "r == 5.25", "true"),
  ("float", "[1.5, 2.25]", "1.5", "r == 5.25", "true") ]

/-- 名前つきの関数だけで確かめる型（足し算の結果は、アキュムレータの型へ `as` で変換して返す） -/
def namedKinds : List (String × String × String × String × String) :=
  ["tiny", "utiny", "short", "ushort"].map (fun ty => (ty, "[10, 20, 30]", "1", "r", "61")) ++ [
  ("ufloat", "[1.5, 2.25]", "1.5", "r == 5.25", "true"),
  ("udouble", "[1.5, 2.25]", "0", "r == 3.75", "true"),
  ("udouble", "[1.5, 2.25]", "1.5", "r == 5.25", "true") ]

/-- 名前つきの関数と、ラムダで畳み込む -/
def initialCases : List ExecCase := (initialKinds.flatMap fun (ty, xs, start, shown, line) =>
  let tag := s!"{ty}_{(start.replace "." "p")}"
  [ written s!"initial_named_{tag}" [s!"{ty} plus_{tag}({ty} acc, {ty} x) \{ return acc + x; }"] [s!"{ty}[] xs = {xs};", s!"{ty} r = xs.reduce(plus_{tag}, {start});", out shown] [line],
    written s!"initial_lambda_{tag}" [] [s!"{ty}[] xs = {xs};", s!"{ty} r = xs.reduce(({ty} acc, {ty} x) => acc + x, {start});", out shown] [line] ]) ++
  namedKinds.map fun (ty, xs, start, shown, line) =>
    let tag := s!"{ty}_{(start.replace "." "p")}"
    written s!"initial_named_{tag}" [s!"{ty} plus_{tag}({ty} acc, {ty} x) \{ return (acc + x) as {ty}; }"] [s!"{ty}[] xs = {xs};", s!"{ty} r = xs.reduce(plus_{tag}, {start});", out shown] [line]

/-- リテラルの型がアキュムレータの型と違うもの（今の `cm` ではコンパイルできないので、1件ずつ別のプログラムにする） -/
def converted (c : ExecCase) : Bool := ["long_0", "ulong_7", "double_0", "float_1p5", "ufloat_1p5", "udouble_0"].any fun t => c.name == s!"initial_named_{t}" || c.name == s!"initial_lambda_{t}"

def initialBatches : List Batch :=
  { name := "initial", cases := initialCases.filter (!converted ·) } :: (initialCases.filter converted).map fun c => { name := c.name.replace "_" "-", cases := [c] }

#guard initialCases.length == 21 && (initialCases.filter converted).length == 10

end CmVerify.Items.Cm.Builtin02
