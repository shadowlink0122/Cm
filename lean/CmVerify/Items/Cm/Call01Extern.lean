import CmVerify.Item

/-!
# CM-CALL-01 への追加: Cの関数の呼び出しの、実引数の検査

`docs/architecture/lowering/ffi-extern.md` は、宣言したCの関数の呼び出しを、普通の関数と同じく検査すると定めている。

- 実引数の個数と型が、宣言に合わなければ、コンパイルエラーになる
- 可変長引数の関数では、固定の部分の個数を下限とし、固定の部分の型だけを調べる

| 名前の始まり | 形 |
|---|---|
| `reject_foreign_<宣言>_` | 個数か型の合わない呼び出し（宣言の5つの書き方） |
| `reject_variadic_<宣言>_` | 固定の部分が足りないか、型の合わない呼び出し |
| `foreign_<宣言>`、`variadic_<宣言>` | 同じ宣言での、正しい呼び出し |
-/

namespace CmVerify.Items.Cm.Call01Extern

/-- 宣言の書き方（名前と、宣言の文） -/
def forms : List (String × (String → String)) := [
  ("prefix", fun d => s!"extern \"C\" {d};"), ("block", fun d => s!"extern \"C\" \{ {d}; }"), ("bare", fun d => s!"extern {d};"), ("use", fun d => s!"use libc \{ {d}; }"), ("package", fun d => s!"use \"c\" \{ {d}; }") ]

/-- 可変長引数を宣言できる書き方 -/
def openForms : List (String × (String → String)) := forms.filter fun (n, _) => n == "use" || n == "package"

def spot : String := "struct Spot { int a; int b; }"

def setup : List String := ["int n = -7;", "string text = \"x\";", "Spot s = Spot{a: 1, b: 2};", "int[2] xs = [1, 2];"]

def wrong : List (String × String) := [("none", "abs()"), ("more", "abs(n, n)"), ("string", "abs(text)"), ("struct", "abs(s)"), ("pointer", "abs(&n)"), ("array", "abs(xs)")]

def foreign : List ExecCase :=
  forms.flatMap fun (fn, form) =>
    { name := s!"foreign_{fn}", decls := [form "int abs(int n)"], body := ["int n = -7;", "println(\"{abs(n)}\");"], expect := [.exact "7" "`abs(-7)`"] } ::
    wrong.map fun (n, call) => { name := s!"reject_foreign_{fn}_{n}", decls := [form "int abs(int n)", spot], body := setup ++ [s!"int got = {call};", "println(\"{got}\");"], expect := [], ending := .reject ["error: ", " --> "] }

def variadicWrong : List (String × String) := [
  ("none", "snprintf()"), ("one", "snprintf(room)"), ("two", "snprintf(room, 16)"), ("first", "snprintf(text, 16, form)"), ("second", "snprintf(room, text, form)"), ("third", "snprintf(room, 16, n)") ]

def variadic : List ExecCase :=
  openForms.flatMap fun (fn, form) =>
    let d := form "int snprintf(void* dst, ulong size, string form, ...)"
    let setup := ["int n = 42;", "string text = \"ab\";", "string form = \"%d\";", "utiny[16] raw;", "void* room = &raw[0] as void*;"]
    { name := s!"variadic_{fn}", decls := [d], body := setup ++ ["string plain = \"xyz\";", "string more = \"%d-%s-%d\";", "int a = snprintf(room, 16, plain);", "println(\"{a} {raw[0]}\");", "int b = snprintf(room, 16, form, n);", "println(\"{b} {raw[0]}\");", "int c = snprintf(room, 16, more, n, text, 7);", "println(\"{c} {raw[3]} {raw[6]}\");"]
      expect := [.exact "3 120" "可変長の部分が無い呼び出し", .exact "2 52" "可変長の部分が1個の呼び出し", .exact "7 97 55" "可変長の部分が3個の呼び出し"] } ::
    variadicWrong.map fun (n, call) => { name := s!"reject_variadic_{fn}_{n}", decls := [d], body := setup ++ [s!"int got = {call};", "println(\"{got}\");"], expect := [], ending := .reject ["error: ", " --> "] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  let all := foreign ++ variadic
  (all.filter fun c => c.ending == .normal).map (fun c => ({ name := c.name.replace "_" "-", cases := [c] } : Batch)) ++ [{ name := "foreign-reject", cases := all.filter fun c => c.ending != .normal }]

def item : Item := { id := "CM-CALL-01", minCases := 49, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Call01Extern
