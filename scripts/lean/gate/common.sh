#!/usr/bin/env bash
# 証明の外部の検査（lake check と lake comparator）に共通の処理（check.sh、compare.sh、selftest.sh が読み込む）
#
# 検査するコードを隔離する仕組み（bwrap）がLinuxにしか無いので、どちらもLinuxでしか動かない。
# 動かせない環境での扱いは、LEAN_GATE で決める。
#   auto（既定）: 動かさなかったことを表示して、成功で終わる
#   require: 失敗にする（CIで使う）

# lake が検査を始められなかった（終了コード 2）ときの理由（詳しい理由は、その前に出すログにある）
GATE_BLOCKED="検査を始められない。隔離の仕組み（bwrap）が、名前空間を作れないことが多い"

# gate_skip <検査の名前> <理由>: 検査を動かせないときに呼ぶ
gate_skip() {
    if [ "${LEAN_GATE:-auto}" = require ]; then
        echo "::error::$1 を実行できません（$2）"
        exit 1
    fi
    echo "⚠️  $1 は実行していません（$2）"
    exit 0
}

# gate_ready <検査の名前>: Linuxでないか、隔離の仕組み（bwrap）が無ければ、検査を動かさない
gate_ready() {
    if [ "$(uname -s)" != Linux ]; then
        gate_skip "$1" "Linuxでしか動かない"
    fi
    if ! command -v bwrap > /dev/null 2>&1; then
        gate_skip "$1" "隔離の仕組み（bwrap）が無い"
    fi
}

# gate_run <ログのファイル> <ディレクトリ> <コマンド...>: コマンドを動かし、出力をログに書いて、終了コードを返す
# lake check と lake comparator の終了コードは、0 が合格、1 が不合格、2 が動かせなかった（隔離の仕組みが無いなど）である
gate_run() {
    local log="$1" dir="$2"
    shift 2
    (cd "$dir" && "$@") > "$log" 2>&1
}

# gate_log <ログのファイル>: ログのうち、結果の分かる行を出す（書き出した宣言の名前の一覧は、1行が数千文字あるので除く）
gate_log() {
    grep -v -e '^Exporting #\[' -e 'declaration uses `sorry`' -e '^[✔ℹ⚠] \[' "$1" | cut -c1-400 | tail -n 30
}
