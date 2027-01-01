import CmVerify.Item

/-!
# NAT-SYM-01 への追加: `--sanitize=address` が誤りを見つけること

`docs/architecture/codegen-native/llvm-optimization.md` は、`--sanitize=address` の計装は最適化とは別に行うので、`-O0` でも働くと定めている。
`docs/tutorials/ja/compiler/common/sanitizer.md` は、見つける誤りと、異常終了することを説明している。

- `address_` で始まる検査のうち `address_clean_` 以外は、誤りを1つ含むプログラムが、その種類の報告を標準エラー出力へ出して、異常終了すること
- `address_clean_`: 誤りの無いプログラムが、計装を付けても正しく動くこと（解放漏れの検査は、止めておく）
- `address_default_`: 誤りの無いプログラムが、AddressSanitizerの設定を何も変えなくても、正しく終わること

計装は最適化の後に行うので、最適化で消える書き込みの誤りは見つからない（値を使う読み出しと、二重の解放で確かめる）。

元の `NAT-SYM-01` は、計装を付けたプログラムをリンクできることだけを確かめている。
-/

namespace CmVerify.Items.Nat.Sym01Detect

def libc : String := "use libc { void* malloc(ulong size); void free(void* p); int getpid(); }"

/-- 確保と読み書きの関数と、コンパイル時には値の分からない `n` を返す関数 -/
def helpers : List String := [libc, "int hidden(int n) { return getpid() > 0 ? n : 0; }", "int peek(int* p, int i) { return p[hidden(i)]; }", "void poke(int* p, int i, int v) { p[hidden(i)] = v; }", "int* block(int n) { int* p = malloc((n * 4) as ulong) as int*; for (int i = 0; i < n; i++) { p[i] = i + 5; } return p; }"]

/-- 誤り（名前、本体、誤りの前に出る行、報告の文面） -/
def faults : List (String × List String × List String × String) := [
  ("freed_read", ["int* p = block(4);", "println(\"live {peek(p, 0)}\");", "free(p as void*);", "println(\"lost {peek(p, 0)}\");"], ["live 5"], "heap-use-after-free"),
  ("past_end_read", ["int* p = block(4);", "println(\"live {peek(p, 3)}\");", "println(\"lost {peek(p, 4)}\");"], ["live 8"], "heap-buffer-overflow"),
  ("local_array", ["int[4] xs = [5, 6, 7, 8];", "for (int i = 0; i < 4; i++) { xs[i] += hidden(1); }", "println(\"live {xs[hidden(3)]}\");", "println(\"lost {xs[hidden(4)]}\");"], ["live 9"], "buffer-overflow"),
  ("global_array", ["println(\"live {shared_cells[hidden(3)]}\");", "println(\"lost {shared_cells[hidden(4)]}\");"], ["live 8"], "global-buffer-overflow"),
  ("freed_twice", ["int* p = block(4);", "println(\"live {peek(p, 2)}\");", "free(p as void*);", "free(p as void*);", "println(\"lost\");"], ["live 7"], "attempting double-free") ]

def faultCases : List ExecCase :=
  faults.map fun (n, body, before, report) =>
    { name := s!"address_{n}", decls := helpers ++ ["int[4] shared_cells = [5, 6, 7, 8];"], body, expect := before.map (.exact · "誤りの前の出力"), ending := .abort ["AddressSanitizer", report] }

def cleanCases : List ExecCase := [
  { name := "address_clean_heap", decls := helpers, body := ["int* p = block(4);", "poke(p, 3, 9);", "println(\"{peek(p, 0)} {peek(p, 3)}\");", "free(p as void*);", "println(\"freed\");"], expect := [.exact "5 9" "確保した範囲の読み書き", .exact "freed" "解放の後"] },
  { name := "address_clean_values", decls := ["struct Row { string name; int[3] cells; }"]
    body := ["Row[] rows = [];", "for (int i = 0; i < 20; i++) { rows.push(Row{name: \"r\", cells: [i, i + 1, i + 2]}); }", "string text = \"\";", "for (int i = 0; i < 20; i++) { text += rows[i].name; }", "println(\"{rows.len()} {rows[19].cells[2]} {text.len()}\");"]
    expect := [.exact "20 21 20" "スライス、構造体、文字列の値"] } ]

/-- 設定を変えないときの検査（LinuxのAddressSanitizerは、初めの設定では、終わるときに解放漏れも調べる） -/
def defaultCases : List ExecCase := [
  { name := "address_default_text", decls := [], body := ["int n = 3;", "println(\"{n}\");"], expect := [.exact "3" "文字列の補間"] } ]

/-- 解放漏れの検査を止める設定（ランタイムが、初めにこの関数を呼ぶ） -/
def options : String := "const char *__asan_default_options(void) { return \"detect_leaks=0\"; }\n"

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [
  { name := "address-clean", flags := ["--sanitize=address"], cSources := [("options.c", options)], cases := cleanCases },
  { name := "address-default", flags := ["--sanitize=address"], cases := defaultCases },
  { name := "address-fault", flags := ["--sanitize=address"], cases := faultCases } ]

def item : Item := { id := "NAT-SYM-01", minCases := 8, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Nat.Sym01Detect
