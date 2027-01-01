import CmVerify.Item

/-!
# 検査を1つのCmのプログラムにまとめ、出力を検査ごとに分ける

- 検査ごとに関数を1つ作り、`main` から順に呼ぶ
- 呼ぶ前に目印の行（`#1`、`#2`、…）を出し、最後に `#end` を出す
- 出力は目印で区切り、検査ごとの行の並びにして期待と比べる
- 検査の出力には、`#` で始まる行を含めない
-/

namespace CmVerify.Gen

/-- 検査の関数の名前 -/
def caseFn (i : Nat) : String := s!"cmverify_case_{i}"

/-- 最後に出す目印 -/
def endMarker : String := "#end"

/-- 検査の並びをプログラムにする（`whole` を持つ検査は、1つだけで渡す） -/
def compose (cases : List ExecCase) : String :=
  match cases with
  | [c] =>
    match c.whole with
    | some src => src
    | none => build [c]
  | cs => build cs
where
  build (cs : List ExecCase) : String :=
    let imports := dedup ("std::io::println" :: cs.flatMap (·.imports))
    let decls := dedup (cs.flatMap (·.decls))
    let fns := cs.zipIdx.flatMap fun (c, i) =>
      [s!"void {caseFn (i + 1)}() \{"] ++ c.body.map (s!"    {·}") ++ ["}", ""]
    let calls := cs.zipIdx.flatMap fun (_, i) =>
      [s!"    println(\"#{i + 1}\");", s!"    {caseFn (i + 1)}();"]
    "\n".intercalate (
      [banner] ++ imports.map (s!"import {·};") ++ [""] ++ decls ++ [""] ++ fns ++
      ["int main() {"] ++ calls ++ [s!"    println(\"{endMarker}\");", "    return 0;", "}", ""])

/-- 標準出力を行に分ける（最後の改行の後の空の行は除く） -/
def outputLines (stdout : String) : List String :=
  let ls := stdout.splitOn "\n"
  match ls.getLast? with
  | some "" => ls.dropLast
  | _ => ls

/-- 目印の行なら、その番号を返す -/
def markerOf (l : String) : Option Nat :=
  match l.toList with
  | '#' :: rest => (String.ofList rest).toNat?
  | _ => none

/--
行の並びを、目印の番号ごとに分ける。`#end` まで出ていれば `true` を付けて返す。

壊れたプログラムは、目印だけを何十万行も出すことがある。
並びの末尾へ足すと、行の数の2乗の時間がかかって終わらなくなるので、先頭へ足して、最後に逆順にする。
-/
def segments (lines : List String) : List (Nat × List String) × Bool := go lines [] none
where
  /-- 途中の区切りを終える（行も区切りも、新しいものが先） -/
  close (segs : List (Nat × List String)) : Option (Nat × List String) → List (Nat × List String)
    | some (k, ls) => (k, ls.reverse) :: segs
    | none => segs
  go : List String → List (Nat × List String) → Option (Nat × List String) → List (Nat × List String) × Bool
    | [], segs, cur => ((close segs cur).reverse, false)
    | l :: rest, segs, cur =>
      if l == endMarker then ((close segs cur).reverse, true)
      else
        match markerOf l with
        | some k => go rest (close segs cur) (some (k, []))
        | none => go rest segs (cur.map fun (k, ls) => (k, l :: ls))

/-- 実際の行の並びを期待と比べる（一致すれば `none`、違えば理由） -/
def compareLines (expect : List Line) (actual : List String) : Option String :=
  let rec go : Nat → List Line → List String → Option String
    | _, [], [] => none
    | i, e :: _, [] => some s!"{i + 1} 行目から後の出力が無い（期待 {expect.length} 行、実際 {actual.length} 行。次の期待: {label e}{e.describe}）"
    | i, [], a :: _ => some s!"余分な出力がある（期待 {expect.length} 行、実際 {actual.length} 行。{i + 1} 行目: {a}）"
    | i, e :: es, a :: as =>
      if e.accepts a then go (i + 1) es as
      else some s!"{i + 1} 行目が違う（{label e}期待 {e.describe}、実際 {a}）"
  go 0 expect actual
where
  label (e : Line) : String := if e.what.isEmpty then "" else s!"{e.what}: "

end CmVerify.Gen
