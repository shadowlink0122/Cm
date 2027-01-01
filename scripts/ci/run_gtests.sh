#!/usr/bin/env bash
# ビルド済みのgtestの実行ファイル（*_test）を全て実行する（引数で探す場所を変えられる。既定は build/bin）
# tests/unit と tests/regression のテストは、CMakeLists.txt へ足すだけでCIの対象になる（ワークフローに一覧を持たない）
# 回帰テストのケースファイルはビルド時に埋め込んだソースツリーの絶対パスから読むため、ビルドと同じ場所へcheckoutして実行する
set -uo pipefail

BIN_DIR="${1:-build/bin}"
shopt -s nullglob
tests=("$BIN_DIR"/*_test)
if [ "${#tests[@]}" -eq 0 ]; then
    # 成果物の取り違えで1件も実行せずに合格しないよう、見つからなければ失敗にする
    echo "::error::${BIN_DIR} にgtestの実行ファイル（*_test）がありません" >&2
    exit 1
fi

failed=()
for t in "${tests[@]}"; do
    name="$(basename "$t")"
    echo "::group::${name}"
    if "$t" --gtest_brief=1; then
        echo "::endgroup::"
    else
        echo "::endgroup::"
        echo "::error::${name} が失敗しました"
        failed+=("$name")
    fi
done

echo "実行したテスト: ${#tests[@]} 件、失敗: ${#failed[@]} 件"
if [ "${#failed[@]}" -ne 0 ]; then
    printf '  %s\n' "${failed[@]}"
    exit 1
fi
