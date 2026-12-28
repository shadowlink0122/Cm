#!/usr/bin/env bash
# 配布物（tar.gz）を ~/.cm と同じ形に広げて、リポジトリの外で使えることを確かめる（CI/ローカル共用）
# 使用法: check_dist.sh <配布物のtar.gz>
# 広げた場所は、失敗したときに中身を見られるように、消さずに表示する
set -euo pipefail

archive="${1:?配布物（tar.gz）を指定してください}"

# 利用者の ~/.cm を使わないように、ホームディレクトリも一時的な場所にする
work="$(mktemp -d)"
echo "配布物を広げる場所: ${work}"
mkdir -p "$work/home/.cm" "$work/use"
tar xzf "$archive" -C "$work/home/.cm" --strip-components=1
export HOME="$work/home"
cm="$HOME/.cm/bin/cm"

# cm は、ビルドした場所にある実行時ライブラリも探すので、配布物に入っていることは、ファイルの有無で確かめる
for file in lib/cm_runtime.o lib/cm_runtime_wasm.o; do
    if [ ! -s "$HOME/.cm/$file" ]; then
        echo "::error::配布物に ${file} がありません"
        exit 1
    fi
done
if [ -z "$(find "$HOME/.cm/vscode-extension" -name '*.vsix')" ]; then
    echo "::error::配布物に VSCode拡張（.vsix）がありません"
    exit 1
fi

cd "$work/use"
cat > hello.cm <<'CM'
import std::io::println;

int main() {
    println("hello");
    return 0;
}
CM

# expect_hello <名前> <コマンド...>（出力が hello でなければ失敗にする）
expect_hello() {
    local name="$1" out
    shift
    if ! out="$("$@" 2>&1)" || [ "$out" != "hello" ]; then
        echo "::error::配布物の cm で ${name} が動きません: ${out}"
        exit 1
    fi
    echo "✅ ${name}"
}

"$cm" --version
expect_hello "cm run" "$cm" run hello.cm
"$cm" compile hello.cm -o hello
expect_hello "cm compile（native）" ./hello
"$cm" compile --target=js hello.cm -o hello.js
expect_hello "cm compile（JS）" node hello.js
