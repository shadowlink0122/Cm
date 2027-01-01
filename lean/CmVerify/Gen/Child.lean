import CmVerify.Item

/-!
# 止まる処理を、子プロセスで動かす

検査の本体を `fork` した子プロセスで動かし、終了コードと、標準出力と標準エラー出力の内容を、親プロセスが行にして出力する。
実行時エラーで止まる検査を、1つのプログラムに何個でも置ける。

親プロセスの出力は、次の行になる。

- `code <終了コード>`（シグナルで止まったときは、`128` にシグナルの番号を足した値）
- `out|<標準出力の行>`
- `err|<標準エラー出力の行>`

改行で終わらない最後の行には、`\` を付ける。
どの検査も、親プロセスの同じ状態から始まるので、ほかの検査の影響を受けない。
-/

namespace CmVerify.Gen.Child

/-- 補助のCのソース（`child_begin` は、子プロセスでは `1` を返し、親プロセスでは、子の結果を出力してから `0` を返す） -/
def source : String × String := ("child.c", "#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>

static void copy_lines(FILE* from, const char* name) {
    int c;
    int head = 1;
    rewind(from);
    while ((c = getc(from)) != EOF) {
        if (head) printf(\"%s|\", name);
        putchar(c);
        head = c == '\\n';
    }
    if (!head) printf(\"\\\\\\n\");
    fclose(from);
}

int child_begin(int merged) {
    FILE* out = tmpfile();
    FILE* err = tmpfile();
    if (!out || !err) {
        printf(\"no temporary file\\n\");
        exit(3);
    }
    fflush(NULL);
    pid_t pid = fork();
    if (pid == 0) {
        dup2(fileno(out), 1);
        dup2(fileno(merged ? out : err), 2);
        alarm(10);
        return 1;
    }
    int status = 0;
    if (pid < 0 || waitpid(pid, &status, 0) != pid) {
        printf(\"no child process\\n\");
        exit(3);
    }
    printf(\"code %d\\n\", WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status));
    copy_lines(out, \"out\");
    copy_lines(err, \"err\");
    fflush(stdout);
    return 0;
}

void child_end(void) {
    fflush(NULL);
    _exit(0);
}
")

/-- 補助の関数の宣言 -/
def decls : List String := ["extern \"C\" int child_begin(int merged);", "extern \"C\" void child_end();"]

/-- 引数の無い関数 `fn` を、子プロセスで呼ぶ文（`merged` なら、標準エラー出力を、標準出力と同じ出力先にする） -/
def call (fn : String) (merged : Bool := false) : List String := [s!"if (child_begin({if merged then "1" else "0"}) == 1) \{", s!"    {fn}();", "    child_end();", "}"]

/-- 出力の内容を、親プロセスが出力する行にする -/
def rows (name s : String) : List String :=
  if s.isEmpty then []
  else
    let ls := s.splitOn "\n"
    let last := ls.getLastD ""
    ls.dropLast.map (s!"{name}|{·}") ++ (if last.isEmpty then [] else [s!"{name}|{last}\\"])

#guard rows "out" "a\n\nb\n" == ["out|a", "out|", "out|b"] && rows "err" "a\nb" == ["err|a", "err|b\\"] && rows "out" "" == [] && rows "out" "\n" == ["out|"]

end CmVerify.Gen.Child
