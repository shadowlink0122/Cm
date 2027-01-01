import CmVerify.Item

/-!
# CM-CALL-01 への追加: コマンドライン引数

`docs/architecture/codegen/functions/function-decl-call.md` は、`main` に渡された引数を `std::env::args()` で取得できると定めている。
プログラムが自分の実行ファイルを引数つきで動かし直し、受け取った引数を出力して、個数を終了コードにする。
-/

namespace CmVerify.Items.Cm.Call01Args

/-- 渡す引数（シェルに書く形と、受け取る値） -/
def given : List (String × String) := [("one", "one"), ("'two words'", "two words"), ("''", ""), ("日本語", "日本語"), ("-O3", "-O3"), ("--help", "--help"), ("'a\"b'", "a\"b"), ("'{x}'", "{x}")]

/-- Cmの文字列リテラルの中に書く形 -/
def literal (s : String) : String := ((s.replace "\"" "\\\"").replace "{" "{{").replace "}" "}}"

def source : String := "\n".intercalate [
  "import std::io::println;", "import std::env::args;", "", "use libc { int system(string command); }", "",
  "int show(string[] a) {", "    println(\"{a.len()}\");", "    for (int i = 1; i < a.len(); i++) { println(\"[{a[i]}]\"); }", "    return a.len() as int;", "}", "",
  "int main() {", "    string[] a = args();", "    if (a.len() > 1) { return show(a); }",
  "    string command = \"'\" + a[0];", s!"    command += \"' {literal (" ".intercalate (given.map (·.1)))}\";", "    int status = system(command);", "    println(\"{status / 256}\");", "    return 0;", "}", ""]

def argsCase : ExecCase :=
  { name := "args_given", whole := some source
    expect := [.exact (toString (given.length + 1)) "引数の個数（実行ファイルの名前を含む）"] ++ given.map (fun (s, v) => .exact s!"[{v}]" s!"引数 {s}") ++ [.exact (toString (given.length + 1)) "`main` の戻り値にした、引数の個数"] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "args", cases := [argsCase] }]

def item : Item := { id := "CM-CALL-01", minCases := 1, exec := batches }

end CmVerify.Items.Cm.Call01Args
