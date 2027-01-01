import CmVerify.Items.Cm.Diag01Misuse.Methods

/-!
# CM-DIAG-01 の誤った使い方の検査のうち、`import` の書き方と `main`

- `accept_import_<形>`、`reject_import_<形>`: `import` の構文（`docs/bnf/common/decl.bnf`）
- `reject_main_<形>`: `main` の重複、`export` を付けた `main`、`main` の無いプログラム
-/

namespace CmVerify.Items.Cm.Diag01Misuse

open CmVerify.Gen.Lines

def importAccepted : List ExecCase :=
  [("one", "std::math::gcd", "gcd"), ("list", "std::math::{gcd}", "gcd"), ("renamed", "std::math::{gcd as shared}", "shared"), ("module", "std::math as numbers", "numbers::gcd")].map fun (name, path, call) =>
    { name := s!"accept_import_{name}", imports := [path], body := [s!"int r = {call}(12, 18);", "println(\"{r}\");"], expect := [.exact "6" "取り込んだ関数の値"] }

def importRefused : List ExecCase :=
  let wrong := [("dots", "..nope"), ("dot", ".nope"), ("empty", ""), ("scope_end", "std::"), ("list_empty", "std::io::{}"), ("list_open", "std::io::{print"), ("list_comma", "std::io::{,}"), ("list_as_empty", "std::io::{print as}"), ("as_empty", "std::io::print as"), ("as_number", "std::io::print as 5"),
    ("as_twice", "std::io::print as p as q"), ("number", "5"), ("text", "\"std::io\""), ("two", "std::io::print std::io::println"), ("star_middle", "std::*::print"), ("from", "print from std::io")]
  wrong.map fun (name, path) =>
    let c : ExecCase := { name := s!"reject_import_{name}", imports := [path], body := ["println(\"end\");"], expect := [] }
    pointing c.name c (lineOf c fun l => l == s!"import {path};")

/-- プログラムの全体を書く検査（行の番号は、`text` の中で数える） -/
def mainRefused : List ExecCase :=
  let whole := fun (name text : String) (diags : List String) => ({ name := s!"reject_main_{name}", whole := some text, expect := [], ending := .reject diags } : ExecCase)
  [ whole "twice" "int main() { return 0; }\nint main() { return 1; }\n" ["error", "reject_main_twice.cm:2:"], whole "export" "export int main() { return 0; }\n" ["error", "reject_main_export.cm:1:"], whole "none" "int other() { return 0; }\n" ["error", "main"] ]

end CmVerify.Items.Cm.Diag01Misuse
