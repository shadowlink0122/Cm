import CmVerify.Spec.Interp

/-!
# `Interp` の定義の確認

文書の例を、書かれたとおりのリテラルの中身で確かめる。
-/

namespace CmVerify.Spec.Interp

-- `docs/tutorials/ja/basics/string-interpolation.md` の「中括弧のエスケープと補間の併用」の例
#guard eval [("val", "42")] "{{text {val} ...}}" == some "{text 42 ...}" && eval [("val", "42")] "{{{val}}}" == some "{42}"
#guard eval [("val", "42"), ("name", "cm")] "json: {{\\\"key\\\": {val}, \\\"name\\\": \\\"{name}\\\"}}" == some "json: {\"key\": 42, \"name\": \"cm\"}"
#guard eval [("val", "42")] "css {{ width: {val}px; }}" == some "css { width: 42px; }" && eval [] "{{x}}" == some "{x}" && eval [] "\\${x}" == some "${x}" && eval [] "\\$\\{x\\}" == some "${x}"

-- 「raw文字列（バッククォート）と複数行」の例
#guard evalRaw 4 [("twice(v)", "42")] "result=${twice(v)}\n        indented line\n    literal braces: {v}  quote: \"q\"  backslash: \\n" ==
  some "result=42\n    indented line\nliteral braces: {v}  quote: \"q\"  backslash: \\n"
#guard evalRaw 4 [] "items:\n      - a\n      - b" == some "items:\n  - a\n  - b"

-- `docs/tutorials/ja/advanced/strings.md` のエスケープの例
#guard eval [] "\\x41" == some "A" && eval [] "\\u00e9" == some "é" && eval [] "\\U0001F600" == some "😀" && evalRaw 0 [] "a\\`b" == some "a`b" && evalRaw 0 [] "C:\\path\\n" == some "C:\\path\\n"
#guard eval [] "\\n\\t\\r\\b\\f\\v\\a\\0\\\\\\\"\\'\\{\\}\\$" == some ("\n\t\r" ++ String.ofList ([8, 12, 11, 7, 0].map Char.ofNat) ++ "\\\"'{}$")

-- プレースホルダの内側の波括弧の対、隣り合うプレースホルダ、`$` のついたプレースホルダ
#guard eval [("P{x: 1}.x", "1"), ("n", "4")] "<{P{x: 1}.x}{n}${n}>" == some "<144>" && eval [("n", "4")] "$n {n}$" == some "$n 4$"
-- 閉じないプレースホルダと、値の無いプレースホルダは、値を定めない
#guard eval [("n", "4")] "{n" == none && eval [] "{n}" == none

end CmVerify.Spec.Interp
