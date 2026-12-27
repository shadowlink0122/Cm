import CmVerify.Items.Nat.RtStr01.Grid

/-!
# NAT-RT-STR-01 の、表に入らない検査

- `many_`: 多数の文字列を同時に持っても、全ての内容が保たれ、データが文書の定める位置（16バイトの境界で、4096の倍数の番地の直後の16バイトを除く）に置かれる
- `owner_`: Cの側で確保した領域を、ランタイムが解放しない
- `large_`: 大きな文字列
- `builder_`: `StringBuilder` の領域を広げる境目
- `libc_`: Cの標準ライブラリの関数が返した文字列
-/

namespace CmVerify.Items.Nat.RtStr01

open CmVerify.Gen
open CmVerify.Spec

/-- 1つの検査（どの検査にも要る宣言を足す） -/
def extra (name : String) (decls body expect : List String) : ExecCase := written name (common ++ decls) body expect

/-- `libc` の関数の宣言 -/
def libc (fns : List String) : String := "use libc {\n" ++ String.join (fns.map fun f => "    " ++ f ++ ";\n") ++ "}"

/-- 大きな文字列の内容（`k` 回の繰り返し） -/
def large (k : Nat) : String := String.join (List.replicate k "0123456789あbcdef\n")

def extraCases : List ExecCase := [
  -- 48バイトずつ進む番地が、4096の倍数の手前と直後を何度も通る
  extra "many_kept" [] ["utiny[] raw = [65, 0, 66];", "string seed = from_bytes(raw);", "string[] kept = [];", "for (int i = 0; i < 8000; i++) {", "    kept.push(seed.repeat(1 + i % 5));", "}",
      "int bad = 0;", "for (int i = 0; i < 8000; i++) {", "    string s = kept[i];", "    int n = 3 * (1 + i % 5);", "    if (s.byte_len() != n || s.byte_at(n - 1) != 66 || s.byte_at(n - 2) != 0) {", "        bad = bad + 1;", "    }", "}", sayAll ["kept.len()", "bad"]] ["8000 0"],
  extra "many_placed" [] ["string seed = \"abc\";", "string[] kept = [];", "int[3] wrong = [0, 0, 0];", "for (int i = 0; i < 8000; i++) {", "    string s = seed + i;", "    kept.push(s);", "    int at = rtstr_offset(s);", "    if (at % 16 != 0) {", "        wrong[0] = wrong[0] + 1;", "    }", "    if (at < 16) {", "        wrong[1] = wrong[1] + 1;", "    }", "}",
      "for (int i = 0; i < 8000; i++) {", "    string s = kept[i];", "    if (rtstr_len(s) != s.byte_len() as int) {", "        wrong[2] = wrong[2] + 1;", "    }", "}", sayAll ["wrong[0]", "wrong[1]", "wrong[2]"]] ["0 0 0"],
  extra "owner_malloc" [] ["string text = \"kept by C\";", "int total = 0;", "for (int i = 0; i < 300; i++) {", "    total = total + (rtstr_put(text, i % 10, 12).len() as int);", "    string s = rtstr_put(text, i % 10, 12);", "    total = total + ((s + rtstr_put(text, 3, 12)).toUpperCase().len() as int);", "}", say "total", say "rtstr_release()"]
    [toString ((List.range 300).foldl (fun a i => a + 2 * min (i % 10) 9 + 3) 0), "900"],
  extra "large_own" [] ["string unit = \"0123456789あbcdef\\n\";", "string s = unit.repeat(4000);", say "view_text(s)", say "view_text(s.toUpperCase() + s[0:3])", "string mark = \"\\n\";", say "s.trim().len()", "string last = s.substring((s.len() as int) - 2, s.len() as int);", say "view_text(last)"]
    [view (large 4000), view (StringOps.upper (large 4000) ++ "012"), toString (Text.len (large 4000) - 1), view "f\n"],
  extra "large_from_c" [] ["string unit = \"0123456789あbcdef\\n\";", "string own = unit.repeat(4000);", "int n = own.byte_len() as int;", "for (int place = 0; place < 12; place++) {", "    string s = rtstr_put(own, n, place);", "    string t = s + \"\";", "    println(\"{s.len()} {s.byte_len()} {s == own} {t == own} {rtstr_sum(t) == rtstr_sum(own)}\");", "}"]
    (List.replicate 12 s!"{Text.len (large 4000)} {Text.byteLen (large 4000)} true true true"),
  extra "builder_grow" [] ["StringBuilder sb();", "string piece = \"12345\";", "for (int i = 0; i < 60; i++) {", "    sb.append(piece);", "    string t = sb.to_string();", "    println(\"{sb.len()} {t.len()} {rtstr_sum(t)}\");", "}"]
    ((List.range 60).map fun i => let t := String.join (List.replicate (i + 1) "12345"); s!"{t.length} {t.length} {sumOf (Text.utf8 t)}"),
  extra "builder_exact" [] ["int bad = 0;", "for (int n = 0; n < 130; n++) {", "    StringBuilder sb();", "    string one = \"x\";", "    sb.append(one.repeat(n));", "    sb.append(\"é\");", "    string t = sb.to_string();", "    if (t != one.repeat(n) + \"é\" || sb.len() != n + 2) {", "        bad = bad + 1;", "    }", "    sb.clear();", "    sb.append(\"ab\");", "    if (sb.to_string() != \"ab\") {", "        bad = bad + 1;", "    }", "}", say "bad"] ["0"],
  extra "libc_getenv" [libc ["int setenv(string name, string value, int overwrite)", "string getenv(string name)"]] ["string name = \"CMVERIFY_RT_STR\";", "string value = \"あ=b c\";", "setenv(name, value, 1);", "string got = getenv(name);", say "view_text(got)", sayAll ["got == value", "got != name", "got < name"], say "view_text(got + \"|\" + got)", say "view_text(got.replace(value, name))"]
    [view "あ=b c", bools [true, true, Text.lt "あ=b c" "CMVERIFY_RT_STR"], view "あ=b c|あ=b c", view "CMVERIFY_RT_STR"],
  extra "libc_strchr" [libc ["string strchr(string s, int c)"]] ["string text = \"key=value=あ\";", "string rest = strchr(text, 61);", say "view_text(rest)", "string value = rest[1:];", say "view_text(value)", say "view_text(strchr(value, 61))", sayAll ["text.indexOf(rest)", "text.endsWith(value)"]]
    [view "=value=あ", view "value=あ", view "=あ", "3 true"],
  extra "libc_strerror" [libc ["string strerror(int e)"]] ["string s = strerror(2);", say "s", say "s.toLowerCase()", say "s.len()"] ["No such file or directory", "no such file or directory", "25"] ]

end CmVerify.Items.Nat.RtStr01
