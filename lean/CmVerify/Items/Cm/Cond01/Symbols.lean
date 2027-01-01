import CmVerify.Items.Cm.Cond01.Places

/-!
# CM-COND-01 の、定義されているシンボル

- `symbol_`: 組み込みのシンボル（`cm` を動かす機械によって違うので、どの機械でも成り立つ関係だけを確かめる）
- `define_`: `-D名前`、`-D 名前`、`--define=名前` で定義したシンボル
-/

namespace CmVerify.Items.Cm.Cond01

/-- シンボルが定義されていれば `1`、いなければ `0` を変数 `v` に入れる文 -/
def probe (v sym : String) : List String := choose sym [s!"int {v} = 1;"] [s!"int {v} = 0;"]

def symbolCases : List ExecCase := [
  { name := "symbol_compiler", body := probe "cm" "__CM__" ++ [show' "{cm}"], expect := [.exact "1" "`__CM__` は、常に定義されている"] },
  { name := "symbol_arm64", body := probe "a" "__arm64__" ++ probe "b" "__aarch64__" ++ [show' "{a == b}"], expect := [.exact "true" "`__arm64__` と `__aarch64__` は、同じ意味である"] },
  { name := "symbol_x86", body := probe "a" "__x86_64__" ++ probe "b" "__i386__" ++ probe "c" "__x86__" ++ [show' "{(a + b > 0) == (c == 1)}"], expect := [.exact "true" "`__x86__` は、32ビットと64ビットのx86で定義される"] },
  { name := "symbol_one_cpu", body := probe "a" "__arm64__" ++ probe "b" "__x86_64__" ++ [show' "{a + b}"], expect := [.exact "1" "検証するarm64とx86-64の機械では、どちらか1つだけが定義される"] },
  { name := "symbol_apple", body := probe "a" "__macos__" ++ probe "b" "__apple__" ++ [show' "{a == b}"], expect := [.exact "true" "`__macos__` と `__apple__` は、macOSで定義される"] },
  { name := "symbol_one_os", body := probe "a" "__macos__" ++ probe "b" "__linux__" ++ probe "c" "__windows__" ++ probe "d" "__freebsd__" ++ [show' "{a + b + c + d} {c + d}"], expect := [.exact "1 0" "検証するmacOSとLinuxの機械では、どちらか1つだけが定義される"] },
  { name := "symbol_unix", body := probe "a" "__unix__" ++ [show' "{a}"], expect := [.exact "1" "`__unix__` は、macOSとLinuxで定義される"] },
  { name := "symbol_width", body := probe "a" "__64BIT__" ++ probe "b" "__32BIT__" ++ [show' "{a + b} {sizeof(void*) == 8} {a == 1}"], expect := [.exact "1 true true" "ポインタの幅のシンボルは、どちらか1つだけが定義される"] },
  { name := "symbol_target", body := probe "a" "__BAREMETAL__" ++ probe "b" "__NO_STD__" ++ probe "c" "__UEFI__" ++ probe "d" "__EFI__" ++ [show' "{a + b + c + d}"], expect := [.exact "0" "ベアメタルとUEFIのシンボルは、nativeでは定義されない"] },
  { name := "symbol_test", body := probe "a" "TEST" ++ [show' "{a}"], expect := [.exact "0" "`TEST` は、テストのときだけ定義される"] },
  { name := "symbol_riscv", body := probe "a" "__riscv__" ++ [show' "{a}"], expect := [.exact "0" "`__riscv__` は、検証する機械では定義されない"] },
  { name := "symbol_assembly", body := ["int x = 50;", "#ifdef __x86_64__", "__asm__(\"addl $$10, ${+r:x}\");", "#else", "__asm__(\"add ${+r:x}, ${+r:x}, #10\");", "#end", show' "{x}"], expect := [.exact "60" "機械に合う命令の行だけが残る（文書の例）"] } ]

/-- 定義の書き方（名前、コマンドへ足す指定、定義されるシンボル、定義されないシンボル） -/
def defines : List (String × List String × List String × List String) := [
  ("joined", ["-DCMV_A"], ["CMV_A"], ["CMV_B", "CMV_", "CMV_AA", "cmv_a", "CMV_A1", "DCMV_A"]), ("separate", ["-D", "CMV_A"], ["CMV_A"], ["CMV_B", "CMV_AB"]), ("long", ["--define=CMV_A"], ["CMV_A"], ["CMV_B", "CMV_AB"]),
  ("many", ["-DCMV_A", "-D", "CMV_B", "--define=CMV_C"], ["CMV_A", "CMV_B", "CMV_C"], ["CMV_D", "CMV_ABC"]), ("twice", ["-DCMV_A", "-DCMV_A"], ["CMV_A"], ["CMV_B"]),
  ("builtin", ["-D__CM__"], ["__CM__"], ["CMV_A"]), ("test", ["-DTEST"], ["TEST"], ["CMV_A"]), ("digits", ["-DV2", "-DX_1_Y"], ["V2", "X_1_Y"], ["V", "V22", "X_1", "X_1_YZ"]), ("lower", ["-Dfeature_x"], ["feature_x"], ["FEATURE_X", "feature"]),
  ("platform", ["-D__BAREMETAL__"], ["__BAREMETAL__"], ["__UEFI__"]), ("none", [], [], ["CMV_A", "CMV_ON"]) ]

def defineBatches : List Batch := defines.map fun (n, flags, yes, no) =>
  { name := s!"define-{n}", flags
    cases := [{ name := s!"define_{n}", body := (yes ++ no).zipIdx.flatMap (fun (s, i) => probe s!"v{i}" s) ++ [show' (" ".intercalate ((List.range (yes ++ no).length).map fun i => "{v" ++ toString i ++ "}"))]
                expect := [.exact (" ".intercalate (yes.map (fun _ => "1") ++ no.map fun _ => "0")) s!"`{" ".intercalate flags}` が定義するシンボル"] },
              { name := s!"define_{n}_absent", body := (yes ++ no).zipIdx.flatMap fun (s, i) => [s!"#ifndef {s}", show' (toString i), "#end"]
                expect := (List.range no.length).map fun i => .exact (toString (yes.length + i)) "`#ifndef` は、定義されていないシンボルの行だけを残す" }] }

end CmVerify.Items.Cm.Cond01
