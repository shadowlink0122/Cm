import CmVerify.Item
import CmVerify.Spec.Names.Test
import CmVerify.Spec.Text

/-!
# CM-CALL-08 の、検査に共通の部品

利用者が定義した関数を呼び、戻り値、本体が実行された回数、同じプログラムの組み込みの機能の結果を出力する検査を作る。

- Cmのソースは、名前の場所に `@N` と書いた文字列に、名前を当てはめて作る
- 実引数は、リテラル（コンパイル時に決まる値）と、`push` で作ったスライスから読んだ値（実行時に決まる値）の両方を使う
- 浮動小数の結果は、整数になる値だけを使い、`as int` を付けて出力する（桁の選び方に左右されないようにするため）
-/

namespace CmVerify.Items.Cm.Call08

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Names

/-- 文字列 `s` が `sub` を含むかどうか -/
def hasText (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- `@N` に名前を当てはめる -/
def fill (name src : String) : String := src.replace "@N" name

/-- 複数の行に名前を当てはめる -/
def fillAll (name : String) (src : List String) : List String := src.map (fill name)

/--
組み込みの機能を使う関数。
文字列の連結、長さ、比較、スライスの `push`、長さ、添字、補間、補間の無い出力を使う。
ランタイムの関数の参照が、利用者の関数へ横取りされると、値が変わるか、出力が消える。
-/
def featureDecl : String := r#"void cv_features(int n) {
    string l = "ab";
    string r = "cd";
    string s = l + r;
    bool same = s == "abcd";
    bool less = l < r;
    println("{s} {s.len()} {same} {less}");
    int[] v;
    v.push(n);
    v.push(n + 1);
    int sum = v[0] + v[1];
    println("{v.len()} {sum} {-n}");
    println("plain");
}"#

/-- `cv_features(n)` が出力する行 -/
def featureLines (n : Int) : List String :=
  let s := Text.concat "ab" "cd"
  [ s!"{s} {Text.len s} {Text.eq s "abcd"} {Text.lt "ab" "cd"}",
    s!"2 {n + (n + 1)} {-n}",
    "plain" ]

/-- 検査の最後に置く、組み込みの機能を使う文 -/
def featureCall : String := "cv_features(3);"

/-- 期待する行（検査に固有の行の後ろに、組み込みの機能の行を続ける） -/
def withFeatures (ls : List String) : List Line := (ls ++ featureLines 3).map (Line.exact ·)

/-- 組み込みの機能の行を後ろに続ける検査を作る（`name` を `@N` に当てはめる） -/
def featured (caseName name : String) (decls body expect : List String) : ExecCase :=
  { name := caseName
    decls := featureDecl :: fillAll name decls
    body := fillAll name body ++ [featureCall]
    expect := withFeatures expect }

/-- 本体が実行された回数を数えるグローバル変数の宣言 -/
def countDecl : String := "int callsOf@N = 0;"

/-- 0.25を単位にした数の、Cmの小数のリテラル -/
def quarter (q : Int) : String :=
  let frac := match q % 4 with
    | 0 => "0"
    | 1 => "25"
    | 2 => "5"
    | _ => "75"
  s!"{q / 4}.{frac}"

#guard [2, 1, 8, 16, 11].map quarter == ["0.5", "0.25", "2.0", "4.0", "2.75"]

/-- 関数の定義 -/
def entryDecl (e : Entry) : String :=
  let count := "callsOf@N = callsOf@N + 1;"
  fill e.name (match e.sig with
    | .ints => "int @N(int a, int b) { " ++ count ++ " return a * 7 + b * 3 + 1000; }"
    | .real => "double @N(double a) { " ++ count ++ " return a * 8.0 + 100.0; }"
    | .reals => "double @N(double a, double b) { " ++ count ++ " return a * 8.0 + b * 4.0 + 100.0; }")

/-- 実引数のリテラル -/
def entryLiteral (e : Entry) (v : Int) : String :=
  match e.sig with
  | .ints => toString v
  | _ => quarter v

/-- 値の型の名前 -/
def entryType (e : Entry) : String :=
  match e.sig with
  | .ints => "int"
  | _ => "double"

/-- 関数を呼んで、戻り値を出力する文 -/
def entryCall (e : Entry) (i : Nat) (args : List String) : List String :=
  let shown := match e.sig with
    | .ints => s!"r{i}"
    | _ => s!"r{i} as int"
  [ s!"{entryType e} r{i} = {e.name}({", ".intercalate args});", s!"println(\"\{{shown}}\");" ]

/--
関数を呼ぶ検査（`consts` はリテラルの実引数、`runs` はスライスから読んだ実引数。この順に1回ずつ呼ぶ）。
`wholes` を渡すと、最後に、整数のスライスから読んで `double` へ変換した実引数でも呼ぶ（引数が1つの浮動小数の関数だけ）。
-/
def entryCase (e : Entry) (caseName : String) (consts runs : List (List Int)) (wholes : List Int := []) : ExecCase :=
  let flat := runs.flatten
  let width := (runs.head?.map (·.length)).getD 0
  let setup := if flat.isEmpty then [] else
    s!"{entryType e}[] src;" :: flat.map fun v => s!"src.push({entryLiteral e v});"
  let wholeSetup := if wholes.isEmpty then [] else "int[] whole;" :: wholes.map fun v => s!"whole.push({v});"
  let constCalls := consts.zipIdx.flatMap fun (args, i) => entryCall e i (args.map (entryLiteral e))
  let runCalls := runs.zipIdx.flatMap fun (args, i) =>
    entryCall e (consts.length + i) (args.zipIdx.map fun (_, j) => s!"src[{i * width + j}]")
  let wholeCalls := wholes.zipIdx.flatMap fun (_, i) =>
    entryCall e (consts.length + runs.length + i) [s!"whole[{i}] as double"]
  featured caseName e.name [countDecl, entryDecl e]
    (setup ++ wholeSetup ++ constCalls ++ runCalls ++ wholeCalls ++ ["println(\"{callsOf@N}\");"])
    (e.expected (consts ++ runs ++ wholes.map fun v => [v * 4]))

/-- 引数2つの整数の関数の検査（リテラルの実引数と、実行時に決まる実引数で1回ずつ呼ぶ） -/
def intsCase (kind : Kind) (name : String) : ExecCase :=
  entryCase { name, kind } s!"fn_{name}" [[2, 5]] [[5, 9]]

/-- 名前の並びから、引数2つの整数の関数の検査を作る（空白で区切った文字列で渡す） -/
def intsCases (kind : Kind) (names : String) : List ExecCase :=
  ((names.splitOn " ").filter (!·.isEmpty)).map (intsCase kind)

/-- 単独の `main` を持つプログラム（組み込みの出力の関数を、利用者が定義する検査に使う） -/
def wholeCase (caseName : String) (src : String) (expect : List String) : ExecCase :=
  { name := caseName, whole := some (banner ++ "\n" ++ src ++ "\n"), expect := expect.map (Line.exact ·) }

-- 生成するソースの例
#guard (intsCase .libc "malloc").decls.drop 1 == [
  "int callsOfmalloc = 0;",
  "int malloc(int a, int b) { callsOfmalloc = callsOfmalloc + 1; return a * 7 + b * 3 + 1000; }"]
#guard (intsCase .libc "malloc").body == [
  "int[] src;", "src.push(5);", "src.push(9);",
  "int r0 = malloc(2, 5);", "println(\"{r0}\");",
  "int r1 = malloc(src[0], src[1]);", "println(\"{r1}\");",
  "println(\"{callsOfmalloc}\");", "cv_features(3);"]
#guard (intsCase .libc "malloc").expect.map (·.text) == ["1029", "1062", "2", "abcd 4 true true", "2 7 -3", "plain"]

/-- 整数から変換した実引数でも呼ぶ検査の例 -/
def wholeExample : ExecCase := entryCase { name := "floor", kind := .math, sig := .real } "example" [] [[2]] [3]

#guard wholeExample.body == [
  "double[] src;", "src.push(0.5);", "int[] whole;", "whole.push(3);",
  "double r0 = floor(src[0]);", "println(\"{r0 as int}\");",
  "double r1 = floor(whole[0] as double);", "println(\"{r1 as int}\");",
  "println(\"{callsOffloor}\");", "cv_features(3);"]
#guard (wholeExample.expect.map (·.text)).take 3 == ["104", "124", "2"]

end CmVerify.Items.Cm.Call08
