/-!
# 前から残っている値で、検査の結果を変えない

初期化していない値を読む不具合は、スタックかレジスタに前から残っていた値しだいで、偶然に正しく動く。
既知の失敗に登録した検査が、どの機械でも失敗するように、読む直前に、スタックとレジスタを決まった値で埋める。

- 値を読む文は、別の関数に書く（埋めた領域が、その関数の変数の場所になる）
- 関数の結果が文字列なら `careful` を、結果の無い関数なら `carefulCall` を使う
-/

namespace CmVerify.Gen.Leftover

/-- スタックを `v` で埋める関数（8バイトより小さい一時変数ができると、その場所だけ別の値が残るので、`long` の値の写しだけで書く） -/
def scrub : String :=
  "long scrub(long v) {\n" ++ String.join ((List.range 40).map fun i => s!"    long a{i} = v;\n") ++
    "    return " ++ " | ".intercalate ((List.range 40).map fun i => s!"a{i}") ++ ";\n}"

/-- スタックとレジスタを埋める値（アドレスの上位の32ビットに入ると、指す先が必ず無くなる値にする） -/
def filler : Nat := 0x1111111111111111

/-- スタックを埋める文 -/
def scrubCall : String := s!"long z = scrub({filler});"

/-- 呼び出しをまたいで使う変数の数（呼び出し先が元に戻す約束のレジスタは、arm64で10個、x86-64で6個なので、それより多くする） -/
def heldCount : Nat := 16

/-- レジスタを埋める文（`rand` は負の値を返さないので値は変わらないが、最適化はそれを知らないので、変数を定数に置き換えない） -/
def hold : List String :=
  (List.range heldCount).flatMap fun i => [s!"long h{i} = {filler};", s!"if (rand() < 0) \{ h{i} = {i}; }"]

/-- レジスタを埋めた変数を、呼び出しの後で使う文（同じ値が偶数個なので、`^` の結果は0になる） -/
def heldUse : List String :=
  [s!"long h = {" ^ ".intercalate ((List.range heldCount).map fun i => s!"h{i}")};", "if (h != 0) { println(\"held\"); }"]

/-- 取り出した値を使う前後の文（`use` は、取り出して文字列にする関数の呼び出し） -/
def careful (use : String) : List String :=
  hold ++ [scrubCall, s!"string r = {use};"] ++ heldUse ++ ["println(r);", "if (z == 0) { println(\"zero\"); }"]

/-- `careful` の文が使う宣言 -/
def carefulDecls : List String := ["use libc { int rand(); }", scrub]

/-- 結果の無い関数 `use` を、スタックとレジスタを埋めてから呼ぶ文 -/
def carefulCall (use : String) : List String :=
  hold ++ [scrubCall, s!"{use};"] ++ heldUse ++ ["if (z == 0) { println(\"zero\"); }"]

end CmVerify.Gen.Leftover
