import CmVerify.Bnf.Check
import CmVerify.Bnf.Output.Usage

/-!
# 出力の構文解析の確認

ビルドのときに、小さい出力の文法で、先読みの検査と、出力の構文解析を確かめる。

- 先読み2個で決まる文法には、誤りが報告されない（1個では決まらない所を含む）
- 読める入力を読めて、使った選択肢の数が合う
- 読めない入力は、決めた字句で止まり、そこに書ける字句が合う
- 現れない形の一覧を読めて、形ごとの判定（現れない形、一覧にある形、OSの指定、届かない分かれ方）が合う
- 繰り返しの回数の少ない方の形（`*` の中身を1回も書かない形、`+` の中身をちょうど1回書く形）も、現れなければ報告する
- 一覧に、同じ場所の別の種類の形が書いてあっても、現れない形を報告する
- IRの前の見出しの行と、後ろの区切りの行を、決まった文字列のときだけ取り除く
-/

namespace CmVerify.Bnf.Output.Test

/-- 小さい出力の文法（`ret` の後ろと、`,` の後ろは、2個目の字句まで見ないと決まらない） -/
def files : List (String × String) := [
  ("lex.bnf",
"@grammar lex
@skip space ::= [ \\n]+
@skip comment ::= ';' [^\\n]*
@token local ::= '%' [a-z0-9]+
@token integer ::= [0-9]+
@token word ::= [a-z] [a-z0-9]*
@token sign ::= '=' | ',' | '(' | ')' | '.'
"),
  ("mini/output.bnf",
"@grammar mini.output
@import lex
@start module
module ::= @Module line*
line ::= @Assign local '=' value
       | @Ret 'ret' type operand
       | @RetVoid 'ret' 'void'
       | @Call 'call' word '(' params? ')'
params ::= @Params type ( ',' type )* ( ',' '...' )?
type ::= @Int 'i32'
       | @Ptr 'ptr'
value ::= @Add 'add' type operand ',' operand
        | @Phi 'phi' type ( operand | 'undef' )+
        | @Copy operand
operand ::= @Local local
          | @Number integer
")]

/-- 文法 `mini.output` の表と字句解析器 -/
def parser : Option (Table × Lexer) :=
  let checked := checkText files
  match checked.views.find? (·.grammar.name == "mini.output"), checked.lexers.lookup "mini.output" with
  | some v, some lx => ((Table.make v lx).toOption).map (·, lx)
  | _, _ => none

/-- 入力を読んだ結果（読めなければ、止まった字句の番号と、そこに書ける字句） -/
def read (input : String) : Option (Option (Nat × List String)) :=
  parser.bind fun (t, lx) => ((lx.tokenizeString input).toOption).map fun tokens => (parse t tokens).stop

/-- 入力を読んだときの、選択肢ごとの使った回数（1回以上のものだけ） -/
def used (input : String) : List (String × Nat) :=
  match parser with
  | some (t, lx) =>
    match lx.tokenizeString input with
    | .ok tokens =>
      let r := parse t tokens
      if r.ok then ((t.alts.map (·.label)).zip (altUses t r.uses)).toList.filter (·.2 != 0) else []
    | .error _ => []
  | none => []

/-- 入力が読めないときの説明 -/
def explain (input : String) : Option String :=
  parser.bind fun (t, lx) =>
    match parseBytes t lx "a.ll" input.toUTF8 with
    | .error e => some e
    | .ok _ => none

-- 文法に誤りは無く、表に、先読みで決められない所は無い
#guard (checkText files).problems.isEmpty
#guard (parser.map fun (t, _) => t.conflicts.isEmpty && t.cycles.isEmpty) == some true
#guard isOutput "mini.output" && isOutput "output" && !isOutput "mini.source" && !isOutput "common.decl" && !isOutput "myoutput"

-- 読める入力
#guard read "" == some none
#guard read "ret void" == some none
#guard read "%a = add i32 %b, 1 ; 注釈\nret i32 %a\ncall f(ptr, i32, ...)\nret void\n" == some none
#guard read "call f()\ncall g(i32)\ncall h(ptr, ...)\n%x = phi i32 1 undef %y\n%z = %x" == some none

-- 使った選択肢の数（空の入力でも、開始の規則の選択肢は使う）
#guard used "" == [("module.Module", 1)]
#guard used "%a = add i32 %b, 1\nret i32 %a\ncall f(ptr, i32, ...)\nret void\n" ==
  [("module.Module", 1), ("line.Assign", 1), ("line.Ret", 1), ("line.RetVoid", 1), ("line.Call", 1), ("params.Params", 1),
   ("type.Int", 3), ("type.Ptr", 1), ("value.Add", 1), ("operand.Local", 2), ("operand.Number", 1)]

-- 読めない入力は、決めた字句で止まり、そこに書ける字句を返す（リテラルは文法に初めて現れた順で、字句の種類の名前はその後ろ）
-- 入力の終わり（字句の数と同じ番号）
#guard read "ret i32" == some (some (2, ["local", "integer"]))
-- 並びの途中の字句
#guard read "%a = add i32 %b %c" == some (some (5, ["','"]))
-- 2個目の字句で選択肢を決める所では、2個目の字句で止まる
#guard read "ret foo %a" == some (some (1, ["'void'", "'i32'", "'ptr'"]))
#guard read "call f(ptr, )" == some (some (5, ["'.'", "'i32'", "'ptr'"]))
-- 3つの字句に分かれるリテラルの途中（前の字句に続けて書く字句だけが合う）
#guard read "call f(ptr, . ..)" == some (some (6, ["'.'（前の字句に続けて書く）"]))
-- どの選択肢も始まらない字句（空になれる規則の後ろの字句も、書ける字句に入る）
#guard read "foo" == some (some (0, ["'ret'", "'call'", "local", "入力の終わり"]))
#guard read "ret void )" == some (some (2, ["'ret'", "'call'", "local", "入力の終わり"]))
#guard read "call f(" == some (some (3, ["')'", "'i32'", "'ptr'"]))
-- 1回以上の繰り返しの、1回目が無い
#guard read "%x = phi i32\nret void" == some (some (4, ["'undef'", "local", "integer"]))
-- 字句に分けられない入力
#guard read "ret void $" == none

-- 説明には、ファイルの名前、行、列、字句の文字列が入る
#guard explain "ret void\n%a = add i32 %b %c\n" == some "a.ll:2:17: 構文の規則に一致しない字句 `%c`（ここに書ける字句: ','）"
#guard explain "ret void\nret i32" == some "a.ll:2:5: 最後の字句 `i32` の後ろで、入力が終わっている（ここに書ける字句: local、integer）"
#guard explain "ret void $" == some "a.ll:1:10: どの字句の規則にも一致しない: `$`（U+0024）"
#guard explain "ret void" == none

-- 大きい入力（繰り返しの回数だけ、選択肢を使う）
#guard used (String.join (List.replicate 3000 "%a = add i32 %b, 1\n")) ==
  [("module.Module", 1), ("line.Assign", 3000), ("type.Int", 3000), ("value.Add", 3000), ("operand.Local", 3000), ("operand.Number", 3000)]

-- 繰り返す回数の上限は、入力の長さに比例する
#guard (parser.map fun (t, _) => fuelFor t 1000 ≤ 2 * fuelFor t 500) == some true

/-! ## 現れない形の一覧と、形の判定 -/

-- 一覧は、注釈と空行を読み飛ばし、形の名前、OS、理由、行を読む
#guard parseUnused "# 注釈\n\nline.Call 理由 その1\nparams.Params#1*0@linux 理由2\n" ==
  ([{ label := "line.Call", os := none, reason := "理由 その1", line := 3 }, { label := "params.Params#1*0", os := some "linux", reason := "理由2", line := 4 }], [])
-- 理由の無い行、知らないOS、同じ形の2回目は、誤りにする
#guard (parseUnused "line.Call\n").2 == ["1 行: 理由が無い（形の名前の後ろに、空白で区切って書く）: line.Call"]
#guard (parseUnused "line.Call@windows 理由\n") == ([], ["1 行: OSの指定は、形の名前の後ろに `@macos` か `@linux` で書く: line.Call@windows"])
#guard (parseUnused "line.Call@macos 理由\nline.Call@linux 理由\n").2 == ["2 行: 同じ形が2回ある（どちらのOSでも現れない形は、OSを付けずに1行で書く）: line.Call"]

/-- 文法 `mini.output` の形の名前（選択肢と、選択肢の中の分かれ方） -/
def formNames : List String := match parser with
  | some (t, _) => (forms t).toList.map (·.label)
  | none => []

/-- 選択肢 `alt` の中の分かれ方の、名前と説明 -/
def partsOf (alt : String) : List (String × String) := match parser with
  | some (t, _) => ((forms t).toList.filter fun f => !f.isAlt && f.label.startsWith (alt ++ "#")).map fun f => (f.label, f.note)
  | none => []

-- 選択肢の中の `?`、`*`、`+`、`( )` には、選択肢ごとに、書いた順の番号が付き、分かれ方の名前は、その後ろに形の種類が付く
#guard formNames ==
  ["module.Module", "line.Assign", "line.Ret", "line.RetVoid", "line.Call", "params.Params", "type.Int", "type.Ptr",
   "value.Add", "value.Phi", "value.Copy", "operand.Local", "operand.Number",
   "module.Module#1*0", "module.Module#1*1", "line.Call#1?0", "line.Call#1?1", "params.Params#1*0", "params.Params#1*1", "params.Params#2?0", "params.Params#2?1",
   "value.Phi#1+1", "value.Phi#1+2", "value.Phi#2|1", "value.Phi#2|2"]
-- `*` は、1回も書かない形と1回以上書く形で、`?` は、省く形と書く形である
#guard partsOf "params.Params" ==
  [("params.Params#1*0", "`*` の中身を、1回も書かない形"), ("params.Params#1*1", "`*` の中身を、1回以上書く形"),
   ("params.Params#2?0", "`?` の中身を省く形"), ("params.Params#2?1", "`?` の中身を書く形")]
-- `+` は、ちょうど1回書く形と2回以上書く形で、その中の `( )` は、後ろの番号になる
#guard partsOf "value.Phi" ==
  [("value.Phi#1+1", "`+` の中身を、ちょうど1回書く形"), ("value.Phi#1+2", "`+` の中身を、2回以上書く形"),
   ("value.Phi#2|1", "`( )` の中の 1 番目の選択"), ("value.Phi#2|2", "`( )` の中の 2 番目の選択")]

/-- 入力を全て読んで、形を判定した結果（誤りと、一覧にあって現れなかった形の名前）。回数は、全ての入力を合わせて数える -/
def judged (inputs : List String) (list : String) (os : String := "macos") : Option (List String × List String) :=
  parser.bind fun (t, lx) =>
    let total := inputs.foldl (init := some (Array.replicate t.prods.size 0)) fun acc input =>
      match acc, lx.tokenizeString input with
      | some uses, .ok tokens =>
        let r := parse t tokens
        if r.ok then some ((uses.zip r.uses).map fun (a, b) => a + b) else none
      | _, _ => none
    total.map fun uses =>
      let j := judge (forms t) uses (Array.replicate uses.size "a.ll") (parseUnused list).1 os
      (j.errors, j.listed.map (·.1))

/-- 誤りの説明の、後ろの決まった部分 -/
def absent : String := "が、どの出力にも現れない（文法から消すか、実装が出すことをソースで確かめて、一覧に理由を書く）"

/-- `phi` と呼び出しのほかの行（どの入力にも入れる） -/
def common : String := "%a = add i32 %b, 1\nret i32 %a\nret void\n%z = %x\n"

/-- 呼び出しの行（引数の無いもの、型が1個のもの、型が2個で、可変長の引数のあるもの） -/
def calls : String := "call f()\ncall g(ptr)\ncall h(ptr, i32, ...)\n"

/-- `phi` の行（値が3個のものと、1個のもの） -/
def phis : String := "%x = phi i32 1 undef %y\n%w = phi i32 2\n"

/-- 全ての形が現れる入力の組（行の無い入力は、`module.Module` の `*` の中身を、1回も書かない形になる） -/
def every : List String := ["", common ++ calls ++ phis]

/-- `phi` の行が無い入力の組（`value.Phi` と、その中の分かれ方が現れない） -/
def noPhi : List String := ["", common ++ calls]

/-- 可変長の引数の呼び出しが無い入力の組（`params.Params` の `?` の、書く形だけが現れない） -/
def noDots : List String := ["", common ++ "call f()\ncall g(ptr)\ncall h(ptr, i32)\n" ++ phis]

/-- 行の無い入力が無い組（`module.Module` の `*` の、1回も書かない形だけが現れない） -/
def noEmpty : List String := [common ++ calls ++ phis]

/-- 型が1個の呼び出しが無い入力の組（`params.Params` の `*` の、1回も書かない形だけが現れない） -/
def noSingle : List String := ["", common ++ "call f()\ncall g(ptr, i32)\ncall h(ptr, i32, ...)\n" ++ phis]

/-- 値が1個の `phi` が無い入力の組（`value.Phi` の `+` の、ちょうど1回書く形だけが現れない） -/
def noOnce : List String := ["", common ++ calls ++ "%x = phi i32 1 undef %y\n"]

/-- 値が2個以上の `phi` が無い入力の組（`value.Phi` の `+` の、2回以上書く形だけが現れない） -/
def noTwice : List String := ["", common ++ calls ++ "%x = phi i32 undef\n%w = phi i32 2\n"]

-- 全ての形が現れれば、誤りは無い
#guard judged every "" == some ([], [])
-- 現れない選択肢は、誤りにする（その中の分かれ方は、書いた場所に届かないので、判定しない）
#guard judged noPhi "" == some (["選択肢 value.Phi（mini/output.bnf:13）" ++ absent], [])
-- 一覧にある形は、誤りにせずに、一覧にあって現れなかった形として返す
#guard judged noPhi "value.Phi 理由" == some ([], ["value.Phi"])
-- 選択肢の中の分かれ方も、現れなければ誤りにし、一覧に書ける
#guard judged noDots "" == some (["選択肢の中の分かれ方 params.Params#2?1（mini/output.bnf:9 の `?` の中身を書く形）" ++ absent], [])
#guard judged noDots "params.Params#2?1 理由" == some ([], ["params.Params#2?1"])
-- `*` の中身を1回も書かない形は、どの入力にも現れなければ誤りにし、一覧に書ける（1回以上書く形が現れていても、変わらない）
#guard judged noEmpty "" == some (["選択肢の中の分かれ方 module.Module#1*0（mini/output.bnf:4 の `*` の中身を、1回も書かない形）" ++ absent], [])
#guard judged noEmpty "module.Module#1*0 理由" == some ([], ["module.Module#1*0"])
#guard judged noSingle "" == some (["選択肢の中の分かれ方 params.Params#1*0（mini/output.bnf:9 の `*` の中身を、1回も書かない形）" ++ absent], [])
#guard judged noSingle "params.Params#1*0 理由" == some ([], ["params.Params#1*0"])
-- `+` の中身をちょうど1回書く形と、2回以上書く形も、同じに判定する
#guard judged noOnce "" == some (["選択肢の中の分かれ方 value.Phi#1+1（mini/output.bnf:13 の `+` の中身を、ちょうど1回書く形）" ++ absent], [])
#guard judged noOnce "value.Phi#1+1 理由" == some ([], ["value.Phi#1+1"])
#guard judged noTwice "" == some (["選択肢の中の分かれ方 value.Phi#1+2（mini/output.bnf:13 の `+` の中身を、2回以上書く形）" ++ absent], [])
#guard judged noTwice "value.Phi#1+2 理由" == some ([], ["value.Phi#1+2"])
-- 一覧にあるのに現れた形と、文法に無い形は、誤りにする
#guard (judged every "value.Phi 理由").map (·.1) ==
  some ["選択肢 value.Phi（mini/output.bnf:13）: 一覧（1 行）にあるのに、出力に現れた（一覧から消す）: 2 回（初めは a.ll）"]
#guard (judged every "value.Sub 理由").map (·.1) == some ["一覧（1 行）の value.Sub が、文法の形に無い（名前を確かめる）"]
-- 同じ場所の、別の種類の形を書いた行は、現れない形を隠さない（文法の `*` を `+` に変えた後に残った、古い行に当たる）
#guard (judged noOnce "value.Phi#1*0 理由").map (·.1) ==
  some ["選択肢の中の分かれ方 value.Phi#1+1（mini/output.bnf:13 の `+` の中身を、ちょうど1回書く形）" ++ absent, "一覧（1 行）の value.Phi#1*0 が、文法の形に無い（名前を確かめる）"]
-- 回数の少ない方の形の回数は、その形になった場所の数である（行の無い入力が1個、型が1個の呼び出しが1個、値が1個の `phi` が1個）
#guard (judged every "module.Module#1*0 理由\nparams.Params#1*0 理由\nvalue.Phi#1+1 理由").map (·.1) ==
  some ["選択肢の中の分かれ方 module.Module#1*0（mini/output.bnf:4 の `*` の中身を、1回も書かない形）: 一覧（1 行）にあるのに、出力に現れた（一覧から消す）: 1 回（初めは a.ll）",
        "選択肢の中の分かれ方 params.Params#1*0（mini/output.bnf:9 の `*` の中身を、1回も書かない形）: 一覧（2 行）にあるのに、出力に現れた（一覧から消す）: 1 回（初めは a.ll）",
        "選択肢の中の分かれ方 value.Phi#1+1（mini/output.bnf:13 の `+` の中身を、ちょうど1回書く形）: 一覧（3 行）にあるのに、出力に現れた（一覧から消す）: 1 回（初めは a.ll）"]
-- 書く形の回数は、中身を書いた回数である（`*` は、行が9個。`+` は、2回目からの値が2個）
#guard (judged every "module.Module#1*1 理由\nvalue.Phi#1+2 理由").map (·.1) ==
  some ["選択肢の中の分かれ方 module.Module#1*1（mini/output.bnf:4 の `*` の中身を、1回以上書く形）: 一覧（1 行）にあるのに、出力に現れた（一覧から消す）: 9 回（初めは a.ll）",
        "選択肢の中の分かれ方 value.Phi#1+2（mini/output.bnf:13 の `+` の中身を、2回以上書く形）: 一覧（2 行）にあるのに、出力に現れた（一覧から消す）: 2 回（初めは a.ll）"]
-- 書いた場所に届かない分かれ方を、一覧に書くと、誤りにする（外側の選択肢を書く）
#guard (judged noPhi "value.Phi 理由\nvalue.Phi#1+1 理由").map (·.1.length) == some 1
-- OSを付けた行は、そのOSを確かめているときだけ使う
#guard judged noPhi "value.Phi@linux 理由" "linux" == some ([], ["value.Phi"])
#guard (judged noPhi "value.Phi@linux 理由" "macos").map (·.1.length) == some 1
#guard judged every "value.Phi@linux 理由" "macos" == some ([], [])
#guard (judged every "value.Phi@linux 理由" "linux").map (·.1.length) == some 1

/-! ## IRの前後の行 -/

/-- `cm` の出力から、見出しの行と区切りの行を取り除いた結果（決まった文字列でなければ `none`） -/
def stripped (output : String) : Option String :=
  match body output.toUTF8 with
  | .ok bytes => String.fromUTF8? bytes
  | .error _ => none

-- 見出しの行は空の行にして（行の番号を変えない）、区切りの行は取り除く
#guard stripped "=== LLVM IR (after optimization) ===\ntarget\n========================\n" == some "\ntarget\n"
#guard stripped "=== LLVM IR (after optimization) ===\n========================\n" == some "\n"
-- 決まった文字列でなければ、取り除かない
#guard stripped "target\n========================\n" == none
#guard stripped "=== LLVM IR (最適化後) ===\ntarget\n========================\n" == none
#guard stripped "=== LLVM IR (after optimization) ===\ntarget\n" == none
#guard stripped "=== LLVM IR (after optimization) ===\ntarget\n========================\nwarning\n" == none
#guard stripped "" == none

-- 開始の規則が並べる規則（モジュールの中の定義）を数える
#guard (parser.bind fun (t, lx) => ((lx.tokenizeString "ret void\ncall f()\nret void").toOption).map fun tokens =>
  (definitionProds t).foldl (fun n q => n + (parse t tokens).uses[q]!) 0) == some 3

end CmVerify.Bnf.Output.Test
