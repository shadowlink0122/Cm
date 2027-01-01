import CmVerify.Items.Cm.Conv08.Places
import CmVerify.Spec.Decay.Test

/-!
# CM-CONV-08: 配列からポインタへの変換（全ての使う場所）

固定長の配列の値を、ポインタの型が期待される場所へ渡したときに、その配列の先頭の要素を指すポインタへ変換されること（複製ではなく、同じ配列を指すこと）を、変換が起こる場所ごとに確かめる。
意味論の定義は `CmVerify/Spec/Decay.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-conv-08.md` にある。

方法は、実行の照合だけである（変換そのものは値を計算しないので、証明の対象にしない）。

- 文書が変換を定めている場所（宣言の初期化と、ポインタの仮引数への実引数）の検査
  - 要素の型は、整数の8つの型、`bool`、`char`、浮動小数の4つの型、`string`、構造体、ポインタ
  - 変換元は、ローカル変数と、仮引数（値渡しされた複製）
- 変換元の種類を変えた検査（グローバル変数、`static` 変数）
- 配列の長さを変えた検査（1、40）
- それ以外の場所と、変数の名前でない式を変換元にした検査（`Conv08/Places.lean` の表）
- チュートリアルの例を、そのまま動かす検査

まとまりは、要素の型ごとに分ける。
64ビットの整数の配列を値で受け取る関数と、`string` の配列を値で受け取る同じ形の関数を1つのプログラムに並べると、`-O2` 以上でコンパイラが異常終了するので、要素の型の違う検査を同じまとまりに入れない。
今のコンパイラで変換が入らない場所は、場所ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Conv08

open CmVerify.Gen
open CmVerify.Spec

/-- 文書が変換を定めている場所の検査（変換元は、ローカル変数と仮引数） -/
def documentedCases (e : Elem) : List ExecCase :=
  documented.flatMap fun (name, shape) =>
    [Src.var, .param].map fun src => mkCase s!"{name}_{src.word}_{e.tag}" e 3 src shape

/-- 変換元の種類を変えた検査（グローバル変数と `static` 変数） -/
def sourceCases (e : Elem) : List ExecCase :=
  [("init", initShape), ("twice", twiceShape), ("arg", argShape), ("arg_fill", argFillShape)].flatMap fun (name, shape) =>
    [Src.global, .static].map fun src => mkCase s!"{name}_{src.word}_{e.tag}" e 3 src shape

/-- 配列の長さを変えた検査（宣言の初期化と、呼び出し先での書き込み。長さは1と40） -/
def lengthCases (e : Elem) : List ExecCase :=
  [1, 40].flatMap fun n =>
    [("init", initShape), ("arg", argShape), ("arg_fill", argFillShape)].map fun (name, shape) =>
      mkCase s!"{name}_var_{e.tag}_len{n}" e n .var shape

/-- 表の場所の、まとまりを分ける語（表に出てくる順） -/
def groups : List String := dedup (places.map (·.group))

/-- 表の場所のまとまり（まとまりを分ける語と要素の型ごと） -/
def placeBatches : List Batch :=
  groups.flatMap fun g =>
    Elem.all.filterMap fun e =>
      let cases := (places.filter fun p => p.group == g && p.elems.contains e).flatMap (·.cases e)
      if cases.isEmpty then none else some { name := s!"{g}-{e.tag}", cases }

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  Elem.all.map (fun e => { name := s!"doc-{e.tag}", cases := documentedCases e }) ++
  Elem.mid.map (fun e => { name := s!"src-{e.tag}", cases := sourceCases e }) ++
  Elem.few.map (fun e => { name := s!"len-{e.tag}", cases := lengthCases e }) ++
  placeBatches ++
  [ { name := "tutorial", cases := tutorialCases },
    { name := "tutorial-plus", cases := tutorialPlusCases } ]

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-CONV-08"
    minCases := 424
    exec := batches }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- 検査のソース（宣言と本体）の全ての行 -/
def sourceLines (c : ExecCase) : List String := (c.decls ++ c.body).flatMap (·.splitOn "\n")

/-- 文字列が、もう1つの文字列を含むかどうか -/
def hasText (s part : String) : Bool := (s.splitOn part).length > 1

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard item.minCases == quickCount
-- 検査の数は、検査の量と種によらない
#guard [2, 3, 65537].all fun seed =>
  ((batches .full seed).map (·.cases.length)).foldl (· + ·) 0 == quickCount
-- 検査の名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
-- まとまりの名前は重ならない
#guard
  let names := (batches .quick 1).map (·.name)
  (dedup names).length == names.length
-- 空のまとまりは無い
#guard (batches .quick 1).all fun b => !b.cases.isEmpty
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (sourceLines c).all fun l => !hasText l "__"
-- 出力されるはずの行は、検査の区切りの目印（`#` で始まる行）と紛れない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- どの検査も、1行以上を出力する
#guard allCases.all fun c => !c.expect.isEmpty
-- 段の並びの誤り（配列の外の位置の読み書き）は無い
#guard allCases.all fun c => c.expect.all fun l => !hasText l.text "検査の作り方の誤り"
-- ひな形の目印は、全て置き換わっている
#guard allCases.all fun c => (sourceLines c).all fun l => !hasText l "@"
-- 1つの関数の中で、同じ名前の変数を2回宣言しない（検査の本体と、本体を中に置く関数やメソッド）
#guard allCases.all fun c =>
  let wrapped := c.decls.filter fun d => d.startsWith "void run_" || d.startsWith "struct Own_"
  let bodies := [c.body] ++ wrapped.map (·.splitOn "\n")
  bodies.all fun lines =>
    let names := lines.filterMap fun l =>
      match (l.trimAscii.toString.splitOn " = ").head? with
      | some lhs =>
        let words := lhs.splitOn " "
        if words.length == 2 && !hasText lhs "." && !hasText lhs "(" then words.getLast? else none
      | none => none
    (dedup names).length == names.length
-- 文書が変換を定めている場所の検査は、全ての要素の型にある
#guard Elem.all.all fun e =>
  documented.all fun (name, _) =>
    [Src.var, .param].all fun src => allCases.any (·.name == s!"{name}_{src.word}_{e.tag}")
-- 要素の幅の違う型（`tiny`、`short`、`long`）は、変換元の種類を変えた検査にもある
#guard [Elem.int .tiny, .int .short, .int .long].all fun e =>
  [Src.global, .static].all fun src => allCases.any (·.name == s!"init_{src.word}_{e.tag}")
-- 表の場所は、設計の文書の番号のうち、検査に入れると決めたものを全て含む
#guard
  ["PL-01", "PL-02", "PL-04", "PL-05", "PL-06", "PL-07", "PL-08", "PL-09", "PL-10", "PL-11", "PL-12", "PL-13",
   "PL-14", "PL-15", "PL-16", "PL-17", "PL-19", "PL-20", "PL-21", "PL-22", "PL-23", "PL-24", "PL-25",
   "PL-27"].all fun pl => places.any (·.pl == pl)
-- ポインタ越しに読む式は、配列の先頭の要素のアドレスと比べる補助の関数を通る（本体にポインタの添字の読みを直接書くのは、`const` のポインタの検査と、チュートリアルの例だけである）
#guard allCases.all fun c =>
  c.name.startsWith "const_ptr_" || c.name.startsWith "tut_" || c.body.all fun l => !hasText l "p[" && !hasText l "got["
-- ポインタの添字での書き込みの直後に、同じ関数の中で配列を読む形は無い（本体のポインタ越しの書き込みは、`*p` と `*(p + i)` だけ）
#guard allCases.all fun c =>
  let wrapped := c.decls.filter fun d => d.startsWith "void run_" || d.startsWith "struct Own_"
  ([c.body] ++ wrapped.map (·.splitOn "\n")).all fun lines =>
    lines.all fun l => !hasText l "] = alt[" || hasText l "a[" || hasText l "cells[" || hasText l "grid[1][" ||
      hasText l "sa[" || hasText l "gv_"

end CmVerify.Items.Cm.Conv08
