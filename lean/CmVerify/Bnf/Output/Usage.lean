import CmVerify.Bnf.Output.Parse
import CmVerify.Str

/-!
# 出力に現れる形の判定

出力の文法の選択肢と、選択肢の中の分かれ方（`?`、`*`、`+`、`( )`）が、読んだ出力に1回は現れることを判定する。
文法が、実装の出さない形を含んでいないことの確認である。

- 現れない形は、失敗にする。実装が出すことをソースで確かめた形だけを、理由と一緒に、一覧（`output-unused.txt`）に書く
  - 実装が出せない形は、文法をきつくして無くす（繰り返しの下限が大きくて文法に書けない形だけは、出せない理由を書いて、一覧に置く）
- 一覧にあるのに現れた形と、文法に無い形は、失敗にする（一覧が古くなったことに気づくため）
- 片方のOSの出力にだけ現れない形は、一覧の名前の後ろに `@macos` か `@linux` を付ける（確かめているOSに当たる行だけを使う）
- 選択肢の中の分かれ方は、`?` の省く形と書く形、`*` の1回も書かない形と1回以上書く形、`+` のちょうど1回書く形と2回以上書く形、`( )` の中の選択ごとの形である
  - 名前は、`規則.名前#番号` の後ろに、形の種類を付ける（番号は、選択肢の中で何番目の `?`、`*`、`+`、`( )` か。種類は、`?0`、`?1`、`*0`、`*1`、`+1`、`+2`、`|番号`）
  - 種類を名前に入れるのは、文法を変えて同じ場所が別の形になったとき（`+` を `*` に戻したときなど）に、一覧の古い行が、新しい形を隠さないようにするためである
  - 繰り返しの回数の少ない方の形も確かめるのは、`*` を `+` に、`X+` を `X X+` にきつくできる文法（回数の少ない方の形を、実装が出さない文法）を、見逃さないためである
- 選択肢の中の分かれ方は、それを書いた場所に1回も届かなければ、判定しない（外側の形が現れないことを、先に報告する）
-/

namespace CmVerify.Bnf.Output

open CmVerify.Bnf.Parse (AltInfo)

/-- 一覧に書けるOSの名前 -/
def systems : List String := ["macos", "linux"]

/-- 現れない形の一覧の1件 -/
structure Unused where
  /-- 形の名前（選択肢は `規則.名前`、選択肢の中の分かれ方は `規則.名前#番号` の後ろに、形の種類を付けたもの） -/
  label : String
  /-- 現れないOS（`none` は、どのOSでも現れないこと） -/
  os : Option String
  reason : String
  /-- 一覧の中の行 -/
  line : Nat
  deriving Repr, BEq, Inhabited

/--
現れない形の一覧を読む。
1行に、形の名前と理由を空白で区切って書く（`#` で始まる行と空行は読み飛ばす）。
返すのは、読めた件と、書式の誤りである。
-/
def parseUnused (text : String) : List Unused × List String :=
  (text.splitOn "\n").zipIdx.foldl (init := (([] : List Unused), ([] : List String))) fun (out, errors) (raw, i) =>
    let line := Str.trim raw
    if line.isEmpty || line.startsWith "#" then (out, errors)
    else
      let name := String.ofList (line.toList.takeWhile (!·.isWhitespace))
      let reason := Str.trim (Str.dropFirst line name.length)
      let parts := name.splitOn "@"
      let label := parts.headD ""
      let os := parts[1]?
      if reason.isEmpty then (out, errors ++ [s!"{i + 1} 行: 理由が無い（形の名前の後ろに、空白で区切って書く）: {name}"])
      else if label.isEmpty || parts.length > 2 || (os.map (!systems.contains ·)).getD false then
        (out, errors ++ [s!"{i + 1} 行: OSの指定は、形の名前の後ろに `@macos` か `@linux` で書く: {name}"])
      else if out.any (·.label == label) then
        (out, errors ++ [s!"{i + 1} 行: 同じ形が2回ある（どちらのOSでも現れない形は、OSを付けずに1行で書く）: {label}"])
      else (out ++ [{ label, os, reason, line := i + 1 }], errors)

/-- 現れることを確かめる形（選択肢か、選択肢の中の分かれ方） -/
structure Form where
  /-- 名前（選択肢は `規則.名前`、選択肢の中の分かれ方は `規則.名前#番号` の後ろに、形の種類を付けたもの） -/
  label : String
  /-- 選択肢の中の分かれ方の説明（選択肢は空） -/
  note : String
  file : String
  line : Nat
  /-- この形を使ったことを表す生成規則 -/
  prod : Nat
  /-- 回数に足す生成規則（繰り返しを書く形の、2回目より後ろの分。`prod` を使わない出力では、使われない） -/
  extra : Array Nat := #[]
  /-- 書いた場所に届いたことを表す生成規則（どれかを1回でも使っていれば、届いている） -/
  reach : Array Nat
  deriving Repr, Inhabited

/-- 選択肢かどうか -/
def Form.isAlt (f : Form) : Bool := f.note.isEmpty

/-- 形の現れた回数（`uses` は、生成規則ごとの使った回数。繰り返しを書く形は、中身を書いた回数で、`+` は2回目から数える） -/
def Form.count (f : Form) (uses : Array Nat) : Nat := f.extra.foldl (fun n q => n + uses[q]!) uses[f.prod]!

/-- 報告に出す形（`名前（ファイル:行…）`） -/
def Form.text (f : Form) : String :=
  if f.isAlt then s!"選択肢 {f.label}（{f.file}:{f.line}）" else s!"選択肢の中の分かれ方 {f.label}（{f.file}:{f.line} の {f.note}）"

/--
表の、現れることを確かめる形の全て。

選択肢の中の `?`、`*`、`+`、`( )` には、選択肢ごとに、書いた順の番号を付ける（外側の `( )` や `?` が、中のものより先になる）。
分かれ方の名前は、その番号の後ろに、形の種類を付けたものである（`?0` は省く形、`?1` は書く形、`*0` は1回も書かない形、`*1` は1回以上書く形、`+1` はちょうど1回書く形、`+2` は2回以上書く形、`|番号` は `( )` の中の選択）。
`*` と `+` は、初めの1回（`+` は2回目）を書くかどうかの規則の、空の生成規則を使えば、回数の少ない方の形である。
繰り返しの後ろを続けるかどうかの規則は、形にしない（続ける回数は、書く形の回数に足す）。
-/
def forms (t : Table) : Array Form := Id.run do
  let mut out : Array Form := #[]
  for p in t.prods, q in [0:t.prods.size] do
    if let some a := p.alt then
      let info := t.alts[a]!
      out := out.push { label := info.label, note := "", file := info.file, line := info.line, prod := q, reach := #[q] }
  -- 繰り返しの初めの規則ごとの、後ろを続ける生成規則
  let mut again : Array (Array Nat) := Array.replicate t.helpers.size #[]
  for helper in t.helpers, id in [0:t.helpers.size] do
    if let some head := helper.bind (·.head) then
      again := again.set! head ((t.prodsOf[id]!).extract 1)
  let mut parts := Array.replicate t.alts.size 0
  for helper in t.helpers, id in [0:t.helpers.size] do
    if let some h := helper then
      let info := t.alts[h.alt]!
      let own := t.prodsOf[id]!
      let notes : List (Nat × String × String) := match h.shape with
        | .star => [(0, "*0", "`*` の中身を、1回も書かない形"), (1, "*1", "`*` の中身を、1回以上書く形")]
        | .plus => [(0, "+1", "`+` の中身を、ちょうど1回書く形"), (1, "+2", "`+` の中身を、2回以上書く形")]
        | .more _ => []
        | .opt => [(0, "?0", "`?` の中身を省く形"), (1, "?1", "`?` の中身を書く形")]
        | .group => (List.range own.size).map fun k => (k, s!"|{k + 1}", s!"`( )` の中の {k + 1} 番目の選択")
      let looped := h.shape == .star || h.shape == .plus
      if !notes.isEmpty then parts := parts.modify h.alt (· + 1)
      for (k, kind, note) in notes do
        out := out.push {
          label := s!"{info.label}#{parts[h.alt]!}{kind}", note, file := info.file, line := h.line, prod := own[k]!
          extra := if looped && k == 1 then again[id]! else #[], reach := own }
  return out

/-- 形の判定の結果 -/
structure Judged where
  errors : List String := []
  /-- 一覧にあって、現れなかった形（名前と理由） -/
  listed : List (String × String) := []
  /-- 現れた選択肢の数と、現れた選択肢の中の分かれ方の数 -/
  alts : Nat := 0
  parts : Nat := 0
  deriving Repr, Inhabited

/--
形ごとの現れた回数から、判定する。

- `uses` は、生成規則ごとの使った回数
- `first` は、生成規則ごとの、初めに使った出力の名前（報告に使う）
- `os` は、確かめているOSの名前
-/
def judge (fs : Array Form) (uses : Array Nat) (first : Array String) (unused : List Unused) (os : String) : Judged := Id.run do
  let applies := fun (e : Unused) => e.os.isNone || e.os == some os
  let mut r : Judged := {}
  for f in fs do
    let count := f.count uses
    let reached := f.reach.any fun q => uses[q]! != 0
    let entry := unused.find? (·.label == f.label)
    if count != 0 then
      if f.isAlt then r := { r with alts := r.alts + 1 } else r := { r with parts := r.parts + 1 }
      if let some e := entry then
        if applies e then
          r := { r with errors := r.errors ++ [s!"{f.text}: 一覧（{e.line} 行）にあるのに、出力に現れた（一覧から消す）: {count} 回（初めは {first[f.prod]!}）"] }
    else if !f.isAlt && !reached then
      if let some e := entry then
        r := { r with errors := r.errors ++ [s!"{f.text}: 一覧（{e.line} 行）にあるが、書いた場所に1回も届かないので、判定しない（一覧から消し、外側の形を書く）"] }
    else
      match entry with
      | some e =>
        if applies e then r := { r with listed := r.listed ++ [(f.label, e.reason)] }
        else
          let other := e.os.getD ""
          r := { r with errors := r.errors ++ [s!"{f.text}が、どの出力にも現れない（一覧の {e.line} 行は、{other} の出力にだけ現れないとしている。どちらのOSでも現れないなら、`@{other}` を消す）"] }
      | none =>
        r := { r with errors := r.errors ++ [s!"{f.text}が、どの出力にも現れない（文法から消すか、実装が出すことをソースで確かめて、一覧に理由を書く）"] }
  for e in unused do
    if !fs.any (·.label == e.label) then
      r := { r with errors := r.errors ++ [s!"一覧（{e.line} 行）の {e.label} が、文法の形に無い（名前を確かめる）"] }
  return r

/-- `cm compile --lir-opt` が、IRの前に出す見出しの行 -/
def header : String := "=== LLVM IR (after optimization) ==="

/-- `cm compile --lir-opt` が、IRの後ろに出す区切りの行 -/
def footer : String := "========================"

/--
`cm` の標準出力から、IRの前の見出しの行と、後ろの区切りの行を取り除く。
行の番号が変わらないように、見出しの行は、空の行にする。
決まった文字列でなければ、理由を返す（ほかの行は、取り除かずに、文法で読む）。
-/
def body (bytes : ByteArray) : Except String ByteArray :=
  let head := (header ++ "\n").toUTF8
  let tail := (footer ++ "\n").toUTF8
  if bytes.size < head.size || (bytes.extract 0 head.size).data != head.data then
    .error s!"1行目が、決まった見出し（`{header}`）でない"
  else if bytes.size < head.size + tail.size || (bytes.extract (bytes.size - tail.size) bytes.size).data != tail.data then
    .error s!"最後の行が、決まった区切り（`{footer}`）でない"
  else .ok (ByteArray.mk #[10] ++ bytes.extract head.size (bytes.size - tail.size))

/-- 開始の規則が直接に並べる規則（モジュールの中の定義）の、生成規則の番号 -/
def definitionProds (t : Table) : Array Nat := Id.run do
  -- 開始の規則の右辺から、補助の規則をたどって、文法の規則に届く
  let mut seen := Array.replicate t.nts.size false
  let mut frontier := #[t.start]
  let mut rules : Array Nat := #[]
  for _ in [0:t.nts.size + 1] do
    let mut next : Array Nat := #[]
    for a in frontier do
      for q in t.prodsOf[a]! do
        for s in t.prods[q]!.rhs do
          if let .nt id := s then
            if !seen[id]! then
              seen := seen.set! id true
              if t.helpers[id]!.isSome then next := next.push id else rules := rules.push id
    if next.isEmpty then break
    frontier := next
  return rules.flatMap fun a => t.prodsOf[a]!

end CmVerify.Bnf.Output
