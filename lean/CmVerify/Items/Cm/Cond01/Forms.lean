import CmVerify.Items.Cm.Cond01.Places

/-!
# CM-COND-01 の、ディレクティブの書式

ファイルの全体を1つのプログラムとして動かす。

- `form_<形>`: 行頭と行末の空白、後ろのコメント、CRLFの改行、ファイルの先頭と末尾の行、深い入れ子
- `form_import_<形>`: `#ifdef` で囲んだ `import`
-/

namespace CmVerify.Items.Cm.Cond01

/-- 1つのファイルの検査 -/
def file (name : String) (ls : List String) (out : List String) (what : String) (newline : String := "\n") : ExecCase :=
  { name, whole := some (newline.intercalate ls ++ newline), expect := out.map fun l => .exact l what }

def inMain (body : List String) : List String := ["import std::io::println;", "int main() {"] ++ body ++ ["    return 0;", "}"]

def formCases : List ExecCase :=
  let a := "    " ++ show' "a"; let b := "    " ++ show' "b"; let z := "    " ++ show' "z"
  let deep := 200
  [ file "form_indent" (inMain ["    #ifdef __CM__", a, "    #else", b, "    #end", z]) ["a", "z"] "行頭の空白は、あってもよい",
    file "form_tabs" (inMain ["\t#ifdef\t__CM__\t", a, "\t\t#else\t", b, "\t#end\t", z]) ["a", "z"] "行頭と、シンボルの前と、行末のタブ",
    file "form_spaces" (inMain ["#ifdef     CMV_OFF   ", a, "#else   ", b, "#end   ", z]) ["b", "z"] "シンボルの前と行末の、2つより多い空白",
    file "form_comment" (inMain ["#ifdef __CM__ // 条件", a, "#else // それ以外", b, "#end // 終わり", z]) ["a", "z"] "ディレクティブの後ろの、行コメント",
    file "form_endif" (inMain ["#ifdef CMV_OFF", a, "#else", b, "#endif", z]) ["b", "z"] "`#endif` は、`#end` と同じ意味である（チュートリアルのインラインアセンブリの例）",
    file "form_crlf" (inMain ["#ifdef __CM__", a, "#else", b, "#end", "#ifndef __CM__", a, "#end", z]) ["a", "z"] "改行がCRLFのファイル" "\r\n",
    file "form_first_line" (["#ifdef __CM__"] ++ ["import std::io::println;"] ++ ["#end", "int main() {", a, "    return 0;", "}"]) ["a"] "ファイルの先頭の行のディレクティブ",
    { name := "form_last_line", whole := some ("\n".intercalate (inMain [a] ++ ["#ifdef CMV_OFF", "junk junk", "#end"])), expect := [.exact "a" "改行で終わらないファイルの、末尾の行のディレクティブ"] },
    file "form_empty" (inMain (["#ifdef __CM__", "#end", "#ifdef CMV_OFF", "#else", "#end", "#ifndef CMV_OFF", "", "", "#else", "#end", a])) ["a"] "中に何も無いブロック",
    file "form_whole_file" (["#ifndef CMV_OFF"] ++ inMain [a] ++ ["#else"] ++ inMain [b] ++ ["#end"]) ["a"] "ファイルの全体を囲んだブロック",
    file "form_deep" (inMain (List.replicate deep "#ifdef __CM__" ++ [a] ++ List.replicate deep "#end" ++ [z])) ["a", "z"] "200段の入れ子",
    file "form_deep_off" (inMain ((List.range deep).map (fun i => if i == deep / 2 then "#ifdef CMV_OFF" else "#ifdef __CM__") ++ [a] ++ List.replicate deep "#end" ++ [z])) ["z"] "200段の入れ子の、途中の条件だけが成り立たない",
    file "form_deep_else" (inMain ((List.replicate deep ["#ifdef CMV_OFF", "junk", "#else"]).flatten ++ [a] ++ List.replicate deep "#end" ++ [z])) ["a", "z"] "`#else` の中の、200段の入れ子",
    file "form_long_symbol" (inMain [s!"#ifndef {String.ofList (List.replicate 3000 'X')}", a, "#end", z]) ["a", "z"] "3000字のシンボル",
    file "form_many" (inMain ((List.range 1000).flatMap fun i => [s!"#ifdef {if i % 250 == 7 then "__CM__" else "CMV_OFF"}", "    " ++ show' (toString i), "#end"])) ["7", "257", "507", "757"] "1000個のブロック",
    file "form_import_kept" (["#ifdef __CM__", "import std::io::println;", "#else", "import ./no_such_file;", "#end", "int main() {", a, "    return 0;", "}"]) ["a"] "捨てる側の `import` が、無いファイルを指していてもよい",
    file "form_import_choice" (["import std::io::println;", "#ifdef CMV_OFF", "import std::math::lcm;", "#else", "import std::math::gcd;", "#end", "int main() {", "    " ++ show' "{gcd(12, 18)}", "    return 0;", "}"]) ["6"] "`import` する名前の切り替え" ]

end CmVerify.Items.Cm.Cond01
