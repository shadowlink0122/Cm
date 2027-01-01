#!/usr/bin/env python3
"""コマンドを、時間の上限つきで動かす（macOSのランナーには timeout が無いので、どのOSでもこれを使う）。

使い方: limit.py <秒> <コマンド> [引数]...

上限を過ぎたら、コマンドが起動したプログラムも含めて止めて、終了コード124で終わる。
シグナルで終わったコマンドの終了コードは、シェルと同じく、シグナルの番号に128を足した値にする。
"""

import os
import signal
import subprocess
import sys

# 上限を過ぎてから、片付けのために待つ秒数（過ぎたら強制的に止める）
GRACE_SECONDS = 5


def stop(process, sig):
    # コマンドは自分のプロセスグループで動かしているので、グループの全体にシグナルを送る
    try:
        os.killpg(process.pid, sig)
    except (ProcessLookupError, PermissionError):
        # 送る相手が残っていない（macOSは、終わったプロセスだけが残るグループにも PermissionError を返す）
        pass


def main():
    if len(sys.argv) < 3:
        print("使い方: limit.py <秒> <コマンド> [引数]...", file=sys.stderr)
        return 2
    limit = float(sys.argv[1])
    process = subprocess.Popen(sys.argv[2:], start_new_session=True)
    try:
        code = process.wait(timeout=limit)
    except subprocess.TimeoutExpired:
        print(f"時間の上限（{limit:g}秒）を過ぎたので止めた", file=sys.stderr, flush=True)
        stop(process, signal.SIGTERM)
        try:
            process.wait(timeout=GRACE_SECONDS)
        except subprocess.TimeoutExpired:
            pass
        code = 124
    except KeyboardInterrupt:
        code = 130
    finally:
        # 途中で止めたときに、起動したプログラムを残さない（残ると、出力を受け取る側が終わりを待ち続ける）
        stop(process, signal.SIGKILL)
    return code if code >= 0 else 128 - code


if __name__ == "__main__":
    sys.exit(main())
