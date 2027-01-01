#!/usr/bin/env bash
# 証明の外部の検査（lake check と lake comparator）に共通の処理（check.sh、compare.sh、selftest.sh が読み込む）
#
# 検査するコードを隔離する仕組み（bwrap）がLinuxにしか無いので、どちらもLinuxでしか動かない。
# 動かせない環境での扱いは、LEAN_GATE で決める。
#   auto（既定）: 動かさなかったことを表示して、成功で終わる
#   require: 失敗にする（CIで使う）
case "${LEAN_GATE:-auto}" in
    auto | require) ;;
    *)
        # 書き誤った値を auto として扱うと、動かせない検査が、何も言わずに成功になる
        echo "::error::LEAN_GATE の値が正しくありません（auto か require を指定する）: ${LEAN_GATE}" >&2
        exit 2
        ;;
esac

# lake が検査を始められなかった（終了コード 2）ときの説明（理由は、その前に出すログの error: の行にある）
# 動かせる環境かどうかは gate_ready が先に確かめるので、ここへ来るのは、設定の誤り（lake-manifest.json が無い、照合する定理が無い、など）である
GATE_BLOCKED="検査を始められない（終了コード 2。理由は、上の error: の行にある）"

# gate_skip <検査の名前> <理由>: 検査を動かせないときに呼ぶ
gate_skip() {
    if [ "${LEAN_GATE:-auto}" = require ]; then
        echo "::error::$1 を実行できません（$2）"
        exit 1
    fi
    echo "⚠️  $1 は実行していません（$2）"
    exit 0
}

# gate_blocker: 外部の検査を動かせない理由を出す（動かせるなら、何も出さない）
# bwrap があっても、名前空間を作れない設定のLinuxでは動かない（そのとき lake は、不合格と同じ終了コード 1 を返すので、先に確かめる）
gate_blocker() {
    if [ "$(uname -s)" != Linux ]; then
        echo "Linuxでしか動かない"
    elif ! command -v bwrap > /dev/null 2>&1; then
        echo "隔離の仕組み（bwrap）が無い"
    elif ! bwrap --ro-bind / / --unshare-all true > /dev/null 2>&1; then
        echo "隔離の仕組み（bwrap）が、名前空間を作れない"
    fi
}

# gate_ready <検査の名前>: 外部の検査を動かせなければ、検査を動かさない
gate_ready() {
    local why
    why="$(gate_blocker)"
    if [ -n "$why" ]; then
        gate_skip "$1" "$why"
    fi
}

# gate_run <ログのファイル> <ディレクトリ> <コマンド...>: コマンドを動かし、出力をログに書いて、終了コードを返す
# lake check と lake comparator の終了コードは、0 が合格、1 が不合格（隔離の中のコマンドの失敗を含む）、2 が検査を始められなかった（設定の誤りなど）である
gate_run() {
    local log="$1" dir="$2"
    shift 2
    (cd "$dir" && "$@") > "$log" 2>&1
}

# gate_log <ログのファイル>: ログのうち、結果の分かる行を出す（書き出した宣言の名前の一覧は、1行が数千文字あるので除く）
gate_log() {
    grep -v -e '^Exporting #\[' -e 'declaration uses `sorry`' -e '^[✔ℹ⚠] \[' "$1" | cut -c1-400 | tail -n 30
}
