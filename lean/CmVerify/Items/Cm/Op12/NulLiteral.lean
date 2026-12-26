import CmVerify.Items.Cm.Op12.Examples
import CmVerify.Str

/-!
# CM-OP-12 の、埋め込みのNULを含むリテラル

埋め込みのNULを含む文字列リテラルを、連結と比較の被演算子にする。

`docs/tutorials/ja/advanced/strings.md` は、「埋め込みNUL（`\0`）を含む文字列は、NULの後ろまで保持されます」と書き、補間、連結、`println` の出力のいずれもNULで打ち切られないとしている。
同じ節の例は、リテラル `"A\0B"` を補間で `<` と `>` の間に挟んだ文字列（`"<{nul}>"`）が5バイトになることを示している。
ここでは、`+` で同じように挟む連結（`"<" + nul + ">"`）と、NULより前の部分だけの文字列との比較を確かめる。

埋め込みのNULを含むリテラルは、実行ファイルの中での置き場所によって、NULの後ろが切り捨てられることがある（リテラルのデータが、ページの先頭、つまり4096の倍数の番地に置かれたとき）。
リテラルを数個だけ書いた検査は、置き場所によって結果が変わるので、ここでは、同じ大きさのリテラルを多数並べて、どの置き方でも同じ結果になるようにする。

- リテラルの置き方は、`docs/architecture/strings/representation.md` に書いてある（16バイトのヘッダと、NULで終わるデータを並べた定数で、16バイトの境界に揃える）
- リテラルの内容は、どれも16バイトにする（`nulText`）
  - 内容が16バイトから31バイトのリテラルは、ヘッダと合わせて48バイトごとに並ぶ
  - 48バイトごとに並ぶ256個のリテラルのデータの番地を4096で割った余りは、16の倍数の全ての値を1回ずつ取る（`pageStarts` で確かめる）
  - 256個以上を続けて並べると、どこから並べ始めても、データがページの先頭に置かれるリテラルが1つ以上できる
  - 式の被演算子に書く検査では、他のリテラル（`"<"` と `">"`、NULより前の部分）が間に並ぶことがあるが、そのときの間隔（112バイト、80バイト）でも同じことが成り立つ
- 検査は、全てのリテラルについて、結果を1行ずつ出力する

リテラルを書く場所は、配列のリテラルの要素（ループで回す）と、式の被演算子（文を並べる）の2通りにする。
-/

namespace CmVerify.Items.Cm.Op12

open CmVerify.Gen
open CmVerify.Spec

/-- 並べるリテラルの数（256個以上にする） -/
def nulCount : Nat := 300

/-- 3桁の番号 -/
def pad3 (k : Nat) : String := Str.padLeft (toString k) 3 '0'

/-- `k` 番目のリテラルの、NULより前の部分 -/
def nulHead (k : Nat) : String := "k" ++ pad3 k

/-- `k` 番目のリテラルの内容（NULより前の部分、NUL、後ろの部分） -/
def nulText (k : Nat) : String := nulHead k ++ "\x00" ++ "tail-of-" ++ pad3 k

/-- リテラルの内容のバイト数 -/
def nulBytes : Nat := 16

/-- 内容が `n` バイトのリテラルが占める大きさ（16バイトのヘッダ、内容、終わりのNULを、16バイトの境界に揃える） -/
def literalSize (n : Nat) : Nat := (16 + n + 1 + 15) / 16 * 16

/-- `start` の番地から `stride` ごとに `count` 個並べたときに、ページの先頭に置かれるものの数 -/
def pageStarts (stride start count : Nat) : Nat := ((List.range count).filter fun k => (start + stride * k) % 4096 == 0).length

-- リテラルの内容は、どれも16バイトで、互いに違い、NULより前の部分も互いに違う
#guard (List.range nulCount).all fun k => Text.byteLen (nulText k) == nulBytes && hasNul (nulText k) && !hasNul (nulHead k)
#guard (dedup ((List.range nulCount).map nulText)).length == nulCount && (dedup ((List.range nulCount).map nulHead)).length == nulCount
-- リテラルは48バイトごとに並び、256個を続けて並べると、どの番地（16の倍数）から始めても、ちょうど1つがページの先頭に置かれる
#guard literalSize nulBytes == 48
#guard (List.range 256).all fun slot => pageStarts (literalSize nulBytes) (16 * slot) 256 == 1
#guard nulCount ≥ 256
-- `"<"` と `">"` が間に並ぶとき（112バイトごと）と、NULより前の部分が間に並ぶとき（80バイトごと）も同じである
#guard literalSize 1 + literalSize nulBytes + literalSize 1 == 112 && literalSize nulBytes + literalSize 4 == 80
#guard [112, 80].all fun stride => (List.range 256).all fun slot => pageStarts stride (16 * slot) 256 == 1
-- NULで打ち切ると、NULより前の部分と同じ内容になる（打ち切られたときに、比較の結果が変わる）
#guard (List.range nulCount).all fun k =>
  String.ofList ((nulText k).toList.takeWhile (·.toNat != 0)) == nulHead k &&
  Text.cmp .ne (nulText k) (nulHead k) && Text.cmp .gt (nulText k) (nulHead k)

/-- リテラルの配列の宣言 -/
def nulArrayDecl : String :=
  s!"string[{nulCount}] nuls = [{", ".intercalate ((List.range nulCount).map fun k => lit (nulText k))}];"

/-- NULより前の部分だけのリテラルの配列の宣言 -/
def headArrayDecl : String :=
  s!"string[{nulCount}] heads = [{", ".intercalate ((List.range nulCount).map fun k => lit (nulHead k))}];"

/-- リテラルを `<` と `>` で挟んだ文字列 -/
def wrapped (k : Nat) : String := Text.concat (Text.concat "<" (nulText k)) ">"

/-- 配列の要素にしたリテラルを、`<` と `>` で挟む連結 -/
def nulConcatCase : ExecCase :=
  { name := "nul_literal_concat"
    decls := Display.sum.decls
    body := [
      nulArrayDecl,
      s!"for (int i = 0; i < {nulCount}; i++) \{",
      "    show_sum(\"<\" + nuls[i] + \">\");",
      "}" ]
    expect := (List.range nulCount).flatMap fun k => Display.sum.lines s!"\"<\" + {lit (nulText k)} + \">\"" (wrapped k) }

/-- 配列の要素にしたリテラルと、NULより前の部分だけの文字列の `==` と `!=` -/
def nulEqualCase : ExecCase :=
  { name := "nul_literal_equal"
    body := [
      nulArrayDecl,
      headArrayDecl,
      s!"for (int i = 0; i < {nulCount}; i++) \{",
      "    bool same = nuls[i] == heads[i];",
      "    bool differ = nuls[i] != heads[i];",
      "    println(\"{same} {differ}\");",
      "}" ]
    expect := (List.range nulCount).map fun k =>
      Line.exact s!"{boolText (Text.cmp .eq (nulText k) (nulHead k))} {boolText (Text.cmp .ne (nulText k) (nulHead k))}"
        s!"{lit (nulText k)} と {lit (nulHead k)} の == と !=" }

/-- 配列の要素にしたリテラルと、NULより前の部分だけの文字列の順序の比較 -/
def nulOrderCase : ExecCase :=
  { name := "nul_literal_order"
    body := [
      nulArrayDecl,
      headArrayDecl,
      s!"for (int i = 0; i < {nulCount}; i++) \{",
      "    bool below = nuls[i] < heads[i];",
      "    bool below_eq = nuls[i] <= heads[i];",
      "    bool above = nuls[i] > heads[i];",
      "    bool above_eq = nuls[i] >= heads[i];",
      "    println(\"{below} {below_eq} {above} {above_eq}\");",
      "}" ]
    expect := (List.range nulCount).map fun k =>
      Line.exact (" ".intercalate ([CmpOp.lt, .le, .gt, .ge].map fun op => boolText (Text.cmp op (nulText k) (nulHead k))))
        s!"{lit (nulText k)} と {lit (nulHead k)} の <、<=、>、>=" }

/-- 式の被演算子に書いたリテラルを、`<` と `>` で挟む連結 -/
def nulConstConcatCase : ExecCase :=
  { name := "nul_literal_const_concat"
    decls := Display.sum.decls
    body := (List.range nulCount).map fun k => s!"show_sum(\"<\" + {lit (nulText k)} + \">\");"
    expect := (List.range nulCount).flatMap fun k => Display.sum.lines s!"\"<\" + {lit (nulText k)} + \">\"" (wrapped k) }

/-- 式の被演算子に書いたリテラルと、NULより前の部分だけのリテラルの `==` -/
def nulConstEqualCase : ExecCase :=
  { name := "nul_literal_const_equal"
    decls := [showFlagDecl]
    body := (List.range nulCount).map fun k => s!"show_flag({lit (nulText k)} == {lit (nulHead k)});"
    expect := (List.range nulCount).map fun k =>
      Line.exact (boolText (Text.cmp .eq (nulText k) (nulHead k))) s!"{lit (nulText k)} == {lit (nulHead k)}" }

/-- 埋め込みのNULを含むリテラルの検査 -/
def nulLiteralCases : List ExecCase := [nulConcatCase, nulEqualCase, nulOrderCase, nulConstConcatCase, nulConstEqualCase]

#guard nulText 7 == "k007\x00tail-of-007" && nulHead 7 == "k007"
#guard lit (nulText 7) == "\"k007\\0tail-of-007\""
#guard nulConcatCase.expect.length == nulCount && nulConstConcatCase.expect.length == nulCount
#guard (nulConcatCase.expect.map (·.text)).all (·.startsWith "len=18 blen=18 sum=")
#guard (nulEqualCase.expect.map (·.text)).all (· == "false true")
#guard (nulOrderCase.expect.map (·.text)).all (· == "false false true true")
#guard (nulConstEqualCase.expect.map (·.text)).all (· == "false")
#guard nulConstConcatCase.body.take 1 == ["show_sum(\"<\" + \"k000\\0tail-of-000\" + \">\");"]
#guard nulConstEqualCase.body.take 1 == ["show_flag(\"k000\\0tail-of-000\" == \"k000\");"]
-- 同じ節の例の注釈の値（`"A\0B"` を `<` と `>` の間に挟むと5バイト）は、連結の定義で計算した値と合う
#guard Text.byteLen (Text.concat (Text.concat "<" "A\x00B") ">") == 5

end CmVerify.Items.Cm.Op12
