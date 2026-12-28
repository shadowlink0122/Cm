#!/usr/bin/env bash
# 配布物（tar.gz）を ~/.cm と同じ形に広げて、リポジトリの外で使えることを確かめる（CI/ローカル共用）
# 使用法: check_dist.sh <配布物のtar.gz>
# 広げた場所は、失敗したときに中身を見られるように、消さずに表示する
set -euo pipefail

archive="${1:?配布物（tar.gz）を指定してください}"
build_lib="$(cd "$(dirname "$0")/../.." && pwd)/build/lib"
hidden_lib="${build_lib}.hidden-by-check-dist"

# 利用者の ~/.cm を使わないように、ホームディレクトリも一時的な場所にする
work="$(mktemp -d)"
echo "配布物を広げる場所: ${work}"
mkdir -p "$work/home/.cm" "$work/use"
tar xzf "$archive" -C "$work/home/.cm" --strip-components=1
export HOME="$work/home"
cm="$HOME/.cm/bin/cm"

# cm は、ビルドした場所に実行時ライブラリがあれば、配布物の lib/ より先に使う
# 配布物の lib/ だけで動くことを確かめるために、確認の間は、ビルドした場所の lib/ を別の名前にしておく
restore_build_lib() {
    if [ -d "$hidden_lib" ] && [ ! -e "$build_lib" ]; then
        mv "$hidden_lib" "$build_lib"
    fi
}
trap restore_build_lib EXIT
# 前の確認が途中で止められていたら、先に元へ戻す
restore_build_lib
if [ -e "$hidden_lib" ]; then
    echo "::error::${hidden_lib} が残っています（${build_lib} と見比べて、要らない方を消してください）"
    exit 1
fi
if [ -d "$build_lib" ]; then
    mv "$build_lib" "$hidden_lib"
    echo "確認の間、${build_lib} を見えなくする"
fi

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

# 配布物の lib/ を使ってコンパイルしたことを確かめる（配布物の実行時ライブラリを隠すと、コンパイルできなくなるはずである）
mv "$HOME/.cm/lib/cm_runtime.o" "$HOME/.cm/lib/cm_runtime.o.hidden"
if "$cm" compile hello.cm -o hello_without_runtime > /dev/null 2>&1; then
    echo "::error::配布物の lib/cm_runtime.o を隠してもコンパイルできました（別の場所の実行時ライブラリを使っているので、配布物の lib/ で動くことを確かめられません）"
    exit 1
fi
mv "$HOME/.cm/lib/cm_runtime.o.hidden" "$HOME/.cm/lib/cm_runtime.o"
echo "✅ cm compile（native）は、配布物の lib/cm_runtime.o を使う"

"$cm" compile --target=js hello.cm -o hello.js
expect_hello "cm compile（JS）" node hello.js
