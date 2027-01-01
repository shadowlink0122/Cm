import CmVerify.Item

/-!
# CM-CALL-08 への追加: 前もって宣言されているCの関数と、文字列で書いた `use`

`docs/architecture/lowering/ffi-extern.md` は、次のように定めている。

- コンパイラが前もって宣言しているCの関数（`malloc`、`read` など）は、利用者が書いた宣言の型でなく、前もって宣言した型で呼ぶ
- `use "パッケージ名" { … }` の中にも、Cの関数の宣言を書ける
- `use … as 別名 { … }` で宣言した関数は、`別名::関数名` で呼べる
- 宣言の型には、`const char*` や `void*` を書ける

| 名前の始まり | 形 |
|---|---|
| `width_<型>_` | 大きさと位置の仮引数を、Cと違う幅の整数の型で宣言する（実引数は、正しい幅へ広げて渡す） |
| `result_` | 戻り値を、Cと違う幅の整数の型で宣言する |
| `package_` | 文字列で書いた `use` の中の宣言 |
| `alias_` | 別名を付けた `use` の中の宣言 |
-/

namespace CmVerify.Items.Cm.Call08Foreign

/-- 大きさの仮引数に書く整数の型と、渡す個数（符号なしの狭い型では、最上位のビットが立つ値にする） -/
def widths : List (String × Nat) := [
  ("tiny", 100), ("utiny", 200), ("short", 3000), ("ushort", 40000), ("int", 5000), ("uint", 5000), ("long", 5000), ("ulong", 5000), ("isize", 5000), ("usize", 5000) ]

/-- 大きさの仮引数の型を `t` にした宣言（戻り値の整数の型は `r`） -/
def libc (t r : String) : String :=
  s!"use libc \{ void* malloc({t} size); void* calloc({t} count, {t} size); void* realloc(void* p, {t} size); void free(void* p); void* memset(void* dst, int value, {t} size); void* memcpy(void* dst, void* src, {t} size); void* memmove(void* dst, void* src, {t} size); {r} read(int fd, void* buf, {t} count); {r} write(int fd, void* buf, {t} count); {r} lseek(int fd, {t} offset, int whence); int close(int fd); int open(string path, int flags); int mkstemp(void* path); int unlink(void* path); }"

/-- 領域を調べる関数（`k` 番目のバイトの初めの値は `k % 251` にする） -/
def helpers : List String := [
  "int cells_sum(utiny* p, int n) { int total = 0; for (int i = 0; i < n; i++) { total = total + (p[i] as int); } return total; }",
  "void cells_fill(utiny* p, int n) { for (int i = 0; i < n; i++) { p[i] = (i % 251) as utiny; } }",
  "int cells_wrong(utiny* p, int n, int shift) { int bad = 0; for (int i = 0; i < n; i++) { if ((p[i] as int) != (i + shift) % 251) { bad = bad + 1; } } return bad; }",
  "void cells_set(utiny* p, int n, int v) { for (int i = 0; i < n; i++) { p[i] = v as utiny; } }" ]

def fillSum (n : Nat) : Nat := (List.range n).foldl (fun a i => a + i % 251) 0

/-- 一時的なファイルを作って開く文（`fd` に番号を入れて、名前はすぐに消す） -/
def openTemp : List String := [
  "utiny[20] path = [47, 116, 109, 112, 47, 99, 109, 118, 101, 114, 105, 102, 121, 88, 88, 88, 88, 88, 88, 0];",
  "int fd = mkstemp(&path[0] as void*);", "unlink(&path[0] as void*);" ]

-- `/tmp/cmverifyXXXXXX` の文字の並びである
#guard ("/tmp/cmverifyXXXXXX".toList.map Char.toNat) ++ [0] == [47, 116, 109, 112, 47, 99, 109, 118, 101, 114, 105, 102, 121, 88, 88, 88, 88, 88, 88, 0]

/-- 幅 `t` で宣言した関数の検査（`n` は渡す個数） -/
def widthCases (t : String) (n : Nat) : List ExecCase :=
  let mk := fun (name : String) (body : List String) (expect : List (String × String)) =>
    ({ name := s!"width_{t}_{name}", decls := libc t "int" :: helpers, body := s!"{t} n = {n};" :: body, expect := expect.map fun (v, w) => .exact v w } : ExecCase)
  let guarded := [s!"utiny[{n + 8}] raw;", "utiny* p = &raw[0];", s!"cells_set(p, {n + 8}, 9);"]
  [ mk "malloc" ["utiny* p = malloc(n) as utiny*;", s!"cells_fill(p, {n});", s!"println(\"\{cells_sum(p, {n})}\");", "free(p as void*);"] [(toString (fillSum n), s!"`malloc` で確保した {n} バイトの合計")],
    mk "calloc" ["utiny* p = calloc(n, 2) as utiny*;", s!"println(\"\{cells_sum(p, {2 * n})}\");", s!"cells_fill(p, {2 * n});", s!"println(\"\{cells_sum(p, {2 * n})}\");", "free(p as void*);"]
      [("0", "`calloc` で確保した領域の初めの合計"), (toString (fillSum (2 * n)), "書いた後の合計")],
    mk "realloc" ["utiny* p = malloc(16) as utiny*;", "cells_fill(p, 16);", "p = realloc(p as void*, n) as utiny*;", "println(\"{cells_wrong(p, 16, 0)}\");", s!"cells_fill(p, {n});", s!"println(\"\{cells_sum(p, {n})}\");", "free(p as void*);"]
      [("0", "`realloc` の後で、値の変わったバイトの数"), (toString (fillSum n), "書いた後の合計")],
    mk "memset" (guarded ++ ["memset(p as void*, 7, n);", s!"println(\"\{cells_sum(p, {n})} \{p[{n - 1}]} \{p[{n}]}\");"]) [(s!"{7 * n} 7 9", "書いた範囲の合計、最後のバイト、その次のバイト")],
    mk "memcpy" (guarded ++ [s!"utiny[{n + 8}] src;", s!"cells_fill(&src[0], {n + 8});", "memcpy(p as void*, &src[0] as void*, n);", s!"println(\"\{cells_wrong(p, {n}, 0)} \{p[{n}]}\");"]) [("0 9", "違うバイトの数と、その次のバイト")],
    mk "memmove" (guarded ++ [s!"cells_fill(p, {n + 4});", "memmove(p as void*, &raw[4] as void*, n);", s!"println(\"\{cells_wrong(p, {n}, 4)} \{p[{n}]}\");"]) [(s!"0 {n % 251}", "重なる領域を動かした後の、違うバイトの数と、その次のバイト")],
    mk "read" (guarded ++ ["int fd = open(\"/dev/zero\", 0);", "int got = read(fd, p as void*, n);", "close(fd);", s!"println(\"\{got} \{cells_sum(p, {n})} \{p[{n}]}\");"]) [(s!"{n} 0 9", "読んだバイト数、読んだ範囲の合計、その次のバイト")],
    mk "write" (["utiny* p = calloc(n, 1) as utiny*;", s!"cells_fill(p, {n});"] ++ openTemp ++ ["int put = write(fd, p as void*, n);", "int place = lseek(fd, 0, 1);", "close(fd);", "println(\"{put} {place}\");", "free(p as void*);"])
      [(s!"{n} {n}", "書いたバイト数と、書いた後の位置")],
    mk "lseek" (openTemp ++ ["int place = lseek(fd, n, 0);", "int next = lseek(fd, 1, 1);", "close(fd);", "println(\"{place} {next}\");"]) [(s!"{n} {n + 1}", "先頭から進めた位置と、1つ進めた位置")] ]

/-- 負の位置を渡せる型 -/
def signedOnes : List String := ["tiny", "short", "int", "long", "isize"]

/-- 負の位置を、正しい幅へ広げて渡す検査 -/
def backCase (t : String) : ExecCase :=
  { name := s!"width_{t}_back", decls := libc t "int" :: helpers
    body := openTemp ++ [s!"{t} far = 100;", s!"{t} back = -30;", "int first = lseek(fd, far, 0);", "int second = lseek(fd, back, 1);", "int third = lseek(fd, -1000, 1);".replace "-1000" (if t == "tiny" then "-128" else "-1000"), "close(fd);", "println(\"{first} {second} {third}\");"]
    expect := [.exact "100 70 -1" "先頭から、戻した位置、先頭より前（失敗）"] }

/-- 戻り値の整数の型 -/
def resultTypes : List String := ["tiny", "short", "int", "long", "isize"]

/-- 戻り値を、Cと違う幅で宣言する検査 -/
def resultCases (r : String) : List ExecCase := [
  { name := s!"result_{r}_count", decls := [libc "long" r] ++ helpers
    body := ["utiny[120] raw;", "int fd = open(\"/dev/zero\", 0);", s!"{r} got = read(fd, &raw[0] as void*, 100);", s!"{r} none = read(-1, &raw[0] as void*, 100);", "close(fd);", "println(\"{got} {none} {none < 0}\");"]
    expect := [.exact "100 -1 true" "読んだバイト数、失敗の戻り値"] } ]

/-- 文字列で書いた `use` -/
def packageCases : List ExecCase := [
  { name := "package_values", decls := ["use \"c\" { int abs(int n); int atoi(cstring text); double atof(string text); }"]
    body := ["int n = -7;", "cstring digits = \"42x\";", "string half = \"0.5\";", "println(\"{abs(n)} {atoi(digits)} {atof(half)}\");"], expect := [.exact "7 42 0.5" "`use \"c\"` で宣言した関数の結果"] },
  { name := "package_pointers", decls := ["use \"c\" { long strtol(const char* text, void* end, int base); ulong strlen(const char* text); int memcmp(const void* a, const void* b, ulong n); }"]
    body := ["string hex = \"ff\";", "println(\"{strtol(hex, null as void*, 16)} {strlen(hex)}\");", "int[2] a = [1, 2];", "int[2] b = [1, 2];", "int[2] c = [1, 3];", "println(\"{memcmp(&a[0] as void*, &b[0] as void*, 8)} {memcmp(&a[0] as void*, &c[0] as void*, 8) == 0}\");"]
    expect := [.exact "255 2" "文字列を渡した結果", .exact "0 false" "配列の先頭のアドレスを渡した結果"] },
  { name := "package_variadic", decls := ["use \"c\" { int snprintf(void* dst, ulong size, const char* form, ...); }"]
    body := ["utiny[16] raw;", "string form = \"%d-%s\";", "string tail = \"ab\";", "int n = snprintf(&raw[0] as void*, 16, form, 42, tail);", "println(\"{n} {raw[0]} {raw[4]} {raw[5]}\");"], expect := [.exact "5 52 98 0" "書いた文字の数と、一部の文字"] },
  { name := "package_user", decls := ["use \"packed\" { int package_user(int a, int b); }"], body := ["println(\"{package_user(3, 4)}\");"], expect := [.exact "34" "一緒にリンクしたCの関数の結果"] },
  { name := "package_two", decls := ["use \"c\" { int abs(int n); }", "use \"m\" { double floor(double v); }"], body := ["int n = -9;", "double v = 2.75;", "println(\"{abs(n)} {floor(v)}\");"], expect := [.exact "9 2" "2つの `use` で宣言した関数の結果"] } ]

/-- 別名を付けた `use` -/
def aliasCases : List ExecCase := [
  { name := "alias_path", decls := ["use libc as sys { int abs(int n); }"], body := ["int n = -7;", "println(\"{sys::abs(n)}\");"], expect := [.exact "7" "`use libc as sys` で宣言した関数の結果"] },
  { name := "alias_package", decls := ["use \"c\" as base { int abs(int n); }"], body := ["int n = -8;", "println(\"{base::abs(n)}\");"], expect := [.exact "8" "`use \"c\" as base` で宣言した関数の結果"] } ]

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  (widths.map fun (t, n) => { name := s!"width-{t}", cases := widthCases t n ++ (if signedOnes.contains t then [backCase t] else []) }) ++
  (resultTypes.map fun r => { name := s!"result-{r}", cases := resultCases r }) ++
  [ { name := "package", cases := packageCases, cSources := [("packed.c", "int package_user(int a, int b) { return a * 10 + b; }\n")] } ] ++
  aliasCases.map fun c => { name := c.name.replace "_" "-", cases := [c] }

def item : Item := { id := "CM-CALL-08", minCases := 107, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Call08Foreign
