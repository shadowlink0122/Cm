import CmVerify.Backend.Native
import CmVerify.Items.Nat.RtReg01.Table

/-!
# NAT-RT-REG-01 の、リンクによる定義の確かめ方

表の全てのシンボルのアドレスを使うCのオブジェクトファイルを作り、`cm compile` のリンクに足す。
リンクするランタイムとライブラリは、`cm` が選んだものになるので、`cm` が呼び出しを生成したときと同じ条件で、定義の有無が分かる。

リンカは使われない部分を捨てる指定で動くので、始まりの処理（`constructor`）の中でアドレスを読んで、参照を残す。
-/

namespace CmVerify.Items.Nat.RtReg01

open CmVerify.Backend CmVerify.Backend.Native

/-- 全てのシンボルのアドレスを使うCのソース（宣言の型の違いで断られないように、Cの名前とシンボルの名前を分ける） -/
def refSource (symbols : List String) : String :=
  "#include <stdio.h>\n#define TEXT2(x) #x\n#define TEXT(x) TEXT2(x)\n#define REF(id, name) extern char id[] __asm__(TEXT(__USER_LABEL_PREFIX__) name);\n" ++
  String.join (symbols.zipIdx.map fun (s, i) => s!"REF(ref{i}, \"{s}\")\n") ++
  s!"static char *const volatile refs[] = \{{", ".intercalate ((List.range symbols.length).map fun i => s!"ref{i}")}};\n" ++
  "__attribute__((constructor)) static void count(void) {\n    int n = 0;\n    for (unsigned i = 0; i < sizeof refs / sizeof refs[0]; i++) n += refs[i] != 0;\n    printf(\"%d\\n\", n);\n    fflush(stdout);\n}\n"

/-- リンクの相手のプログラム -/
def refMain : String := "int main() {\n    println(\"linked\");\n    return 0;\n}\n"

/-- リンクの結果 -/
structure Linked where
  /-- 定義の無いシンボル -/
  missing : List String := []
  /-- 実行ファイルの中に定義のあるシンボル（残りは、Cライブラリが定義する） -/
  inside : List String := []
  /-- 調べられなかった理由 -/
  error : Option String := none
  deriving Inhabited

/--
定義の無いシンボルを除きながら、リンクできるまで繰り返す。
1回の診断に全ての名前が出ないリンカがあるので、除いた後でもう一度リンクする。
-/
partial def link (mac : Bool) (cfg : ExecConfig) (symbols missing : List String) : IO Linked := do
  match ← compileC (cfg.dir / "c") [("refs.c", refSource symbols)] with
  | .error why => return { missing, error := some why }
  | .ok objects =>
    let out ← compileRun { cfg with objects } "refs" refMain
    if let some why := out.compileError then
      let found := (undefinedIn mac out.compileOutput).filter symbols.contains
      if found.isEmpty then return { missing, error := some why }
      return ← link mac cfg (symbols.filter (!found.contains ·)) (missing ++ found)
    if out.run.code != some 0 || out.run.stdout != s!"{symbols.length}\nlinked\n" then
      return { missing, error := some s!"リンクしたプログラムの出力が違う: {firstLines (out.run.stdout ++ out.run.stderr)}" }
    let names ← run "nm" #[(cfg.dir / "refs").toString] (env := cleanEnv)
    if names.code != some 0 then return { missing, error := some s!"`nm` を動かせない: {firstLines names.stderr}" }
    return { missing, inside := definedIn mac names.stdout }

end CmVerify.Items.Nat.RtReg01
