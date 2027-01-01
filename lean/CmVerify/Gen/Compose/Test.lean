import CmVerify.Gen.Compose

/-!
# 検査の出力を分ける処理と、行の比較の確認

ビルドのときに、具体的な入力で結果を確かめる。
-/

namespace CmVerify.Gen.Compose.Test

open CmVerify CmVerify.Gen

-- 目印の行の読み取り
#guard markerOf "#12" == some 12
#guard markerOf "#end" == none
#guard markerOf "12" == none
#guard markerOf "#" == none

-- 最後の改行の後の空の行だけを除く
#guard outputLines "a\nb\n" == ["a", "b"]
#guard outputLines "a\n\n" == ["a", ""]
#guard outputLines "" == []

-- 目印で区切る
#guard segments ["#1", "a", "b", "#2", "#3", "c", "#end"] == ([(1, ["a", "b"]), (2, []), (3, ["c"])], true)
-- `#end` が無ければ、最後まで動いていない
#guard segments ["#1", "a", "#2"] == ([(1, ["a"]), (2, [])], false)
-- 最初の目印より前の行と、`#end` より後の行は使わない
#guard segments ["x", "#1", "a", "#end", "y"] == ([(1, ["a"])], true)
-- 目印や行がとても多くても、行の数に比例する時間で終わる（2乗の時間がかかる形に戻ると、ビルドが終わらない）
#guard
  let (segs, ended) := segments (List.replicate 200000 "#1" ++ List.replicate 200000 "a")
  segs.length == 200000 && (segs.getLast?.map (·.2.length)) == some 200000 && !ended

-- 行の比較（一致すれば `none`）
#guard (compareLines [Line.exact "1", Line.exact "2"] ["1", "2"]).isNone
#guard (compareLines [] []).isNone
#guard (compareLines [Line.exact "1"] ["2"]).isSome
#guard (compareLines [Line.exact "1", Line.exact "2"] ["1"]).isSome
#guard (compareLines [Line.exact "1"] ["1", "2"]).isSome
#guard (compareLines [Line.unspec "数" (·.toNat?.isSome)] ["42"]).isNone
#guard (compareLines [Line.unspec "数" (·.toNat?.isSome)] ["x"]).isSome

-- まとめたプログラムには、検査ごとの関数と目印がある
#guard
  let src := compose [
    { name := "a", decls := ["int f() { return 1; }"], body := ["println(\"{f()}\");"], expect := [Line.exact "1"] },
    { name := "b", decls := ["int f() { return 1; }"], imports := ["std::core::panic"], body := ["println(\"x\");"], expect := [Line.exact "x"] }]
  let ls := src.splitOn "\n"
  ls.contains "import std::io::println;" && ls.contains "import std::core::panic;" &&
  (ls.filter (· == "int f() { return 1; }")).length == 1 &&
  ls.contains "void cmverify_case_1() {" && ls.contains "void cmverify_case_2() {" &&
  ls.contains "    println(\"#1\");" && ls.contains "    cmverify_case_2();" && ls.contains "    println(\"#end\");"

-- プログラムの全体を指定した検査は、そのまま使う
#guard compose [{ name := "w", whole := some "int main() { return 0; }\n", expect := [] }] == "int main() { return 0; }\n"

end CmVerify.Gen.Compose.Test
