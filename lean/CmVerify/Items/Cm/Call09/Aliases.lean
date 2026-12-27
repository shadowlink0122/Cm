import CmVerify.Item

/-!
# CM-CALL-09 の、別名を付けた `import`

`docs/tutorials/ja/basics/modules.md` の「エイリアスインポート」は、`import std::io as io;` と書いて、`io::println(...)` の形で呼ぶ例を挙げている。
別名を付けて取り込んだモジュールの関数を、別名で修飾して呼べることを、標準ライブラリのモジュールごとに確かめる。

Cの関数の宣言（`extern "C"`）を含むモジュールでも、別名は、Cの関数の名前を変えない。
-/

namespace CmVerify.Items.Cm.Call09

/-- モジュールごとの、別名を付けた `import`（Cの関数の宣言を含む `native::math` は、別名を付けない `import` も並べる） -/
def moduleAliasCases : List ExecCase :=
  let one := fun (name path body out : String) (more : List String) =>
    ({ name := s!"module_{name}", imports := [path], body := more ++ [s!"println(\"\{{body}}\");"], expect := [.exact out] } : ExecCase)
  [ one "alias_io" "std::io as out" "7" "7" ["out::println(\"first\");"] |> fun c => { c with expect := [.exact "first", .exact "7"] },
    one "alias_core" "std::core as base" "base::max(3, 4)" "4" [],
    one "alias_math" "std::math as whole" "whole::gcd(6, 4)" "2" [],
    one "alias_native" "native::math as real" "root as int" "4" ["double root = real::sqrt(16.0);"],
    one "plain_native" "native::math" "root as int" "4" ["double root = math::sqrt(16.0);"] ]

#guard moduleAliasCases.length == 5

end CmVerify.Items.Cm.Call09
