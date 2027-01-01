import CmVerify.Items.Cm.Cond01.Places

/-!
# CM-COND-01 の、対応しないディレクティブと、診断の行番号

- `refused_<形>`: 閉じ忘れた `#ifdef`、対応する `#ifdef` の無い `#else` と `#end`、つづりの違うディレクティブ
- `reject_line_<形>`: ディレクティブの行と捨てた行の後ろにある誤りの、診断の行番号（元のソースの行番号と同じになる）
-/

namespace CmVerify.Items.Cm.Cond01

/-- 対応しないディレクティブ（名前、本体、診断に出るはずの文字列） -/
def unpaired : List (String × List String × List String) := [
  ("open_kept", ["#ifdef __CM__", show' "kept"], ["__CM__"]), ("open_dropped", ["#ifdef CMV_OFF", show' "never"], ["CMV_OFF"]), ("open_ifndef", ["#ifndef CMV_OFF", show' "kept"], ["CMV_OFF"]), ("open_else", ["#ifdef CMV_OFF", "#else", show' "kept"], ["CMV_OFF"]),
  ("open_outer", ["#ifdef CMV_OUTER", "#ifdef __CM__", show' "never", "#end"], ["CMV_OUTER"]), ("open_two", ["#ifdef CMV_OUTER", "#ifdef CMV_INNER", show' "never"], ["CMV_OUTER"]),
  ("end_only", [show' "kept", "#end"], ["#end"]), ("end_twice", ["#ifdef __CM__", show' "kept", "#end", "#end"], ["#end"]), ("else_only", [show' "kept", "#else"], ["#else"]), ("else_after", ["#ifdef __CM__", show' "kept", "#end", "#else"], ["#else"]),
  ("typo_start", ["#ifdfe __CM__", show' "kept", "#end"], ["#end"]), ("typo_end", ["#ifdef __CM__", show' "kept", "#ned"], ["__CM__"]), ("typo_alone", ["#ifdfe __CM__", show' "kept"], ["syntax error", "#ifdfe"]) ]

def unpairedCases : List ExecCase := unpaired.map fun (n, body, diags) => { name := s!"refused_{n}", body, expect := [], ending := .reject ("error" :: diags) }

/-- 誤りの行 `bad` を含むプログラム（名前と、行の並び） -/
def located : List (String × List String) :=
  let pre := ["import std::io::println;", "", "int main() {"]
  let post := ["    return 0;", "}"]
  let bad := "    int q = missing_name;"
  [ ("after_dropped", pre ++ ["#ifdef CMV_OFF", "} } }", "int x = ;", "#end", bad] ++ post), ("after_kept", pre ++ ["#ifdef __CM__", "    int x = 1;", "#end", bad] ++ post),
    ("inside_kept", pre ++ ["#ifdef __CM__", "    int x = 1;", bad, "#end"] ++ post), ("inside_else", pre ++ ["#ifdef CMV_OFF", "junk junk", "#else", bad, "#end"] ++ post),
    ("nested", pre ++ ["#ifdef __CM__", "#ifdef CMV_OFF", "junk", "#else", "#ifndef CMV_OFF", "", bad, "#end", "#end", "#end"] ++ post),
    ("after_blocks", pre ++ ["#ifdef CMV_OFF", "1", "2", "3", "#end", "#ifndef __CM__", "4", "#else", "#end", "", bad] ++ post),
    ("function_after", ["import std::io::println;", "#ifdef CMV_OFF", "int broken(", "#end", "int twice(int x) {", "    return missing_name * 2;", "}", "int main() {", "    return twice(1);", "}"]),
    ("type", ["import std::io::println;", "#ifdef __CM__", "struct Spot { int x; }", "#else", "struct Spot { long x; }", "#end", "int main() {", "    Spot p = Spot{x: 1};", "    string s = p;", "    return 0;", "}"]) ]

/-- 誤りのある行の番号（`missing_name` か、`string s = p;` を含む行） -/
def badLine (ls : List String) : Nat := 1 + ((ls.zipIdx.find? fun (l, _) => (l.splitOn "missing_name").length > 1 || (l.splitOn "string s = p;").length > 1).map (·.2)).getD 0

def syntaxLocated : List (String × List String) := [
  ("after_dropped", ["import std::io::println;", "int main() {", "#ifdef CMV_OFF", "a", "b", "#end", "    int missing_name = ;", "    return 0;", "}"]),
  ("inside_else", ["import std::io::println;", "int main() {", "#ifdef CMV_OFF", "a", "#else", "    int missing_name = ;", "#end", "    return 0;", "}"]) ]

def locatedCases : List ExecCase :=
  (located.map fun (n, ls) => { name := s!"reject_line_{n}", whole := some ("\n".intercalate ls ++ "\n"), expect := [], ending := .reject ["error: ", s!".cm:{badLine ls}:"] }) ++
  syntaxLocated.map fun (n, ls) => { name := s!"reject_line_syntax_{n}", whole := some ("\n".intercalate ls ++ "\n"), expect := [], ending := .reject ["syntax error: ", s!".cm:{badLine ls}:"] }

end CmVerify.Items.Cm.Cond01
