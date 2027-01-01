#!/bin/bash
# ============================================================
# エラーメッセージ・i18nのE2Eテスト
# ============================================================
# cmバイナリの実際の出力メッセージを英語（デフォルト）と日本語の両方で検証する。
# 言語の決定順序（--lang > CM_LANG > .cmconfig.yml language:)も確認する。
#
# 期待値は <ケース名>.expect（入力と同じ tests/i18n/ 直下・別置きフォルダは廃止） に1行1条件で記述する:
#   通常行   = 出力に含まれるべき部分文字列
#   ! 接頭辞 = 出力に含まれてはならない部分文字列
# ============================================================
set -u
cd "$(dirname "$0")/../.."

CM="${CM_EXECUTABLE:-./cm}"
DIR=tests/i18n
PASS=0
FAIL=0

# run_case <ケース名> <コマンド...>
# コマンドの出力を expects/<ケース名>.expect の各行と突き合わせる
run_case() {
    local name="$1"
    shift
    local expect_file="$DIR/$name.expect"
    if [ ! -f "$expect_file" ]; then
        echo "[FAIL] $name (expect file not found: $expect_file)"
        FAIL=$((FAIL + 1))
        return
    fi
    local out code
    out=$("$@" 2>&1)
    code=$?
    local ok=1 detail=""
    # 診断を出した後で異常終了しても、出力だけを見ると合格になるので、シグナルによる終了（128以上）は失敗にする
    if [ $code -ge 128 ]; then
        ok=0
        detail="crashed: exit code $code"
    fi
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        case "$line" in
            '!'*)
                if echo "$out" | grep -qF -- "${line#!}"; then
                    ok=0
                    detail="unexpected: ${line#!}"
                fi
                ;;
            *)
                if ! echo "$out" | grep -qF -- "$line"; then
                    ok=0
                    detail="expected: $line"
                fi
                ;;
        esac
    done < "$expect_file"
    if [ $ok -eq 1 ]; then
        echo "[PASS] $name"
        PASS=$((PASS + 1))
    else
        echo "[FAIL] $name ($detail)"
        echo "$out" | sed 's/^/    /' | head -6
        FAIL=$((FAIL + 1))
    fi
}

# ---------- CLIメッセージ（コマンドエラー） ----------
run_case cli-unknown-command-en "$CM" nosuchcmd
run_case cli-unknown-command-ja "$CM" nosuchcmd --lang=ja
run_case cli-unknown-option-en  "$CM" check --nope
run_case cli-unknown-option-ja  "$CM" check --nope --lang=ja
run_case cli-invalid-lang       "$CM" check --lang=xx "$DIR/ok.cm"
run_case cli-missing-input      "$CM" compile

# ---------- help（言語別・プレースホルダ置換） ----------
run_case help-en "$CM" help
run_case help-ja "$CM" help --lang=ja

# ---------- checkサマリー（言語別） ----------
run_case check-summary-en "$CM" check "$DIR/bad_var.cm"
run_case check-summary-ja "$CM" check --lang=ja "$DIR/bad_var.cm"

# ---------- 命名規則（L001・プレースホルダ埋め込み） ----------
run_case naming-l001-en "$CM" check --strict "$DIR/bad_naming.cm"
run_case naming-l001-ja "$CM" check --strict --lang=ja "$DIR/bad_naming.cm"

# ---------- const集約への代入警告（M3・checkモード限定の段階導入） ----------
run_case const-aggregate-en "$CM" check "$DIR/const_aggregate_assign.cm"
run_case const-aggregate-ja "$CM" check --lang=ja "$DIR/const_aggregate_assign.cm"

# ---------- const値への非constポインタ取得警告（M3段階3） ----------
run_case const-addr-of-en "$CM" check "$DIR/const_addr_of.cm"
run_case const-addr-of-ja "$CM" check --lang=ja "$DIR/const_addr_of.cm"

# ---------- 非exportヘルパーの非修飾公開の抑止（H7段階4） ----------
run_case non-export-helper-hidden "$CM" check "$DIR/non_export_helper/main.cm"
run_case non-export-helper-ok     "$CM" check "$DIR/non_export_helper/main_ok.cm"

# ---------- 確定代入・return網羅の--strictエラー昇格（H6段階3） ----------
run_case h6-check-warn-en   "$CM" check "$DIR/h6_strict_promotion.cm"
run_case h6-strict-error-en "$CM" check --strict "$DIR/h6_strict_promotion.cm"
run_case h6-strict-error-ja "$CM" check --strict --lang=ja "$DIR/h6_strict_promotion.cm"
# return網羅の警告はcheck/lintに限らずrun/compileでも表示する（エラーにはしない）
run_case h6-run-warn-en     "$CM" run "$DIR/h6_strict_promotion.cm"
run_case h6-run-warn-ja     "$CM" run --lang=ja "$DIR/h6_strict_promotion.cm"
run_case h6-compile-warn-en "$CM" compile --target=js "$DIR/h6_strict_promotion.cm" -o /dev/null

# ---------- 縮小/符号変化の暗黙変換診断と--strictエラー昇格（Z5） ----------
run_case z5-check-warn-en   "$CM" check "$DIR/z5_narrowing.cm"
run_case z5-strict-error-en "$CM" check --strict "$DIR/z5_narrowing.cm"
run_case z5-strict-error-ja "$CM" check --strict --lang=ja "$DIR/z5_narrowing.cm"

# ---------- 総称呼び出しの型パラメータ束縛の矛盾診断 ----------
run_case conflicting-type-param-en "$CM" check "$DIR/conflicting_type_param.cm"
run_case conflicting-type-param-ja "$CM" check --lang=ja "$DIR/conflicting_type_param.cm"

# ---------- インターフェース値の比較の拒否診断 ----------
run_case interface-compare-en "$CM" check "$DIR/interface_compare.cm"
run_case interface-compare-ja "$CM" check --lang=ja "$DIR/interface_compare.cm"

# ---------- 型パラメータへの単項演算子と演算子境界（<T: Neg>・<T: BitNot>）の診断 ----------
run_case unary-bound-en "$CM" check "$DIR/unary-bound.cm"
run_case unary-bound-ja "$CM" check --lang=ja "$DIR/unary-bound.cm"

# ---------- for-inイテレータプロトコル検査（Q1） ----------
run_case q1-forin-iter-en "$CM" check "$DIR/q1_forin_iterator.cm"
run_case q1-forin-iter-ja "$CM" check --lang=ja "$DIR/q1_forin_iterator.cm"

# ---------- 未宣言インターフェースへのimpl診断（Q4） ----------
run_case q4-undeclared-iface-en "$CM" check "$DIR/q4_undeclared_interface.cm"
run_case q4-undeclared-iface-ja "$CM" check --lang=ja "$DIR/q4_undeclared_interface.cm"

# ---------- implのインターフェース適合性検査（実装漏れ・シグネチャ不一致） ----------
run_case impl-conformance-en "$CM" check "$DIR/conformance.cm"
run_case impl-conformance-ja "$CM" check --lang=ja "$DIR/conformance.cm"

# ---------- インターフェース型が関わるasキャストの診断 ----------
run_case iface-cast-en "$CM" check "$DIR/iface-cast.cm"
run_case iface-cast-ja "$CM" check --lang=ja "$DIR/iface-cast.cm"

# ---------- プリプロセッサの閉じ忘れ診断（R6） ----------
run_case r6-unclosed-en "$CM" check "$DIR/r6_unclosed_ifdef.cm"
run_case r6-unclosed-ja "$CM" check --lang=ja "$DIR/r6_unclosed_ifdef.cm"

# ---------- 文字列エスケープ診断（R5） ----------
run_case r5-invalid-escape-en "$CM" check "$DIR/r5_invalid_escape.cm"
run_case r5-invalid-escape-ja "$CM" check --lang=ja "$DIR/r5_invalid_escape.cm"

# ---------- クロージャのキャプチャ変数書き込み診断（R4） ----------
run_case r4-capture-assign-en "$CM" check "$DIR/r4_closure_capture_assign.cm"
run_case r4-capture-assign-ja "$CM" check --lang=ja "$DIR/r4_closure_capture_assign.cm"

# ---------- キャプチャ付きクロージャのキャスト拒否 ----------
run_case capturing-closure-cast-en "$CM" check "$DIR/capturing-closure-cast.cm"
run_case capturing-closure-cast-ja "$CM" check --lang=ja "$DIR/capturing-closure-cast.cm"

# ---------- デフォルト引数の前パラメータ参照診断（R8） ----------
run_case r8-default-arg-en "$CM" check "$DIR/r8_default_arg_param.cm"
run_case r8-default-arg-ja "$CM" check --lang=ja "$DIR/r8_default_arg_param.cm"

# ---------- 属性の検証レジストリ（R7） ----------
run_case r7-attr-typo-en "$CM" check "$DIR/r7_attr_typo.cm"
run_case r7-attr-typo-ja "$CM" check --lang=ja "$DIR/r7_attr_typo.cm"
run_case r7-deprecated-en "$CM" check "$DIR/r7_deprecated.cm"
run_case r7-deprecated-ja "$CM" check --lang=ja "$DIR/r7_deprecated.cm"
run_case r7-inline-parses "$CM" run "$DIR/r7_inline_attr.cm"

# ---------- 同名シンボルの多重import診断（M2） ----------
run_case dup-import-en "$CM" check "$DIR/dup_import/main.cm"
run_case dup-import-ja "$CM" check --lang=ja "$DIR/dup_import/main.cm"

# ---------- 非export関数の選択importエラー（構造化importで警告から昇格） ----------
run_case non-export-import-en "$CM" check "$DIR/non_export_import/main.cm"
run_case non-export-import-ja "$CM" check --lang=ja "$DIR/non_export_import/main.cm"

# ---------- no_stdチェッカー（B001・複数プレースホルダ） ----------
run_case nostd-exit-en "$CM" compile --target=bm "$DIR/bad_nostd.cm" -o /dev/null
run_case nostd-exit-ja "$CM" compile --target=bm "$DIR/bad_nostd.cm" -o /dev/null --lang=ja

# ---------- 構文エラーの位置情報とラベル（R14） ----------
run_case r14-syntax-en "$CM" check "$DIR/r14_syntax_error.cm"
run_case r14-syntax-ja "$CM" check --lang=ja "$DIR/r14_syntax_error.cm"

# ---------- //! platform: タイポの専用診断（R14） ----------
run_case r14-platform-typo "$CM" run "$DIR/r14_platform_typo.cm"

# ---------- コンパイルターゲットの名前と別名（//! platform: と #[target(...)] が同じ名前の表で判定される。#807・#828） ----------
# 不明な値の一覧と不一致のヒントは名前の表から作る（ヒントは存在しない --target=baremetal でなく実在の値を並べる）
run_case platform-unknown-en "$CM" run "$DIR/r14_platform_typo.cm"
run_case platform-unknown-ja "$CM" run --lang=ja "$DIR/r14_platform_typo.cm"
run_case platform-mismatch-en "$CM" compile --target=uefi "$DIR/platform-baremetal.cm" -o /dev/null
run_case platform-mismatch-ja "$CM" compile --target=uefi "$DIR/platform-baremetal.cm" -o /dev/null --lang=ja
# 名前の表に無い --target（baremetal、jit など）は、//! platform: の不一致より先に未知のターゲットとして診断する（不一致のメッセージに未知の名前を現在のターゲットとして出さない）
run_case platform-unknown-target-en "$CM" compile --target=baremetal "$DIR/platform-baremetal.cm" -o /dev/null
run_case platform-unknown-target-ja "$CM" run --target=jit --lang=ja "$DIR/platform-jit.cm"
# --target=bm-x86 は //! platform: baremetal-x86 に一致し、baremetal-x86 と同じ宣言を選ぶ（MIRの呼び出し先で確かめる。オブジェクトファイルは捨てる）
run_case target-alias-x86 "$CM" compile --target=bm-x86 --mir "$DIR/target-pick.cm" -o /dev/null
# #[target(...)] に書ける名前は //! platform: と同じで、未知の名前の警告は書ける名前を並べる
run_case target-names-known "$CM" check "$DIR/target-names.cm"
# 同じファイルを cm run でも実行できる（ファイルのコメントがディレクティブとして読まれない）
run_case target-names-run "$CM" run "$DIR/target-names.cm"
run_case target-unknown-name-en "$CM" check "$DIR/target-unknown-name.cm"
run_case target-unknown-name-ja "$CM" check --lang=ja "$DIR/target-unknown-name.cm"
# cm run --target=js（ts、web）は cm compile --target=js と同じ宣言を選んでNode.jsで実行する（web もブラウザ向けの宣言を選ばない）
if command -v node >/dev/null 2>&1; then
    run_case target-run-js "$CM" run --target=js "$DIR/target-which.cm"
    run_case target-run-ts "$CM" run --target=ts "$DIR/target-which.cm"
    run_case target-run-web "$CM" run --target=web "$DIR/target-which.cm"
else
    echo "[SKIP] target-run-js/ts/web (node not found)"
fi
# cm run --target=uefi とベアメタルの名前はホストのJITで実行するので、native の宣言を選ぶ（JITで実行すること自体は #809）
run_case target-run-uefi "$CM" run --target=uefi "$DIR/target-host.cm"
run_case target-run-bm-x86 "$CM" run --target=bm-x86 "$DIR/target-host.cm"
# cm run（cm test のJITフローを含む）は wasm と sv を実行できないので、宣言の絞り込みや型検査より前に拒否の案内を出す（main や helper が native の版にしか無くても、別のエラーに置き換わらない）
run_case target-run-wasm "$CM" run --target=wasm "$DIR/target-native-only.cm"
run_case target-run-sv "$CM" run --target=sv "$DIR/target-native-only.cm"
run_case target-test-sv "$CM" test --target=sv "$DIR/target-native-only.cm"

# ---------- SV構文のnative流入への専用診断（R14） ----------
run_case r14-sv-construct-en "$CM" check "$DIR/r14_sv_construct.cm"
run_case r14-sv-construct-ja "$CM" check --lang=ja "$DIR/r14_sv_construct.cm"

# ---------- 標準エラー出力の組み込み（eprint/eprintln）の引数型診断 ----------
run_case eprintln-type-mismatch-en "$CM" check "$DIR/eprintln_type_mismatch.cm"
run_case eprintln-type-mismatch-ja "$CM" check --lang=ja "$DIR/eprintln_type_mismatch.cm"

# ---------- 呼び出し式の診断位置（import先ファイルの先頭でなく呼び出し箇所を指す） ----------
run_case call-not-function-en "$CM" check "$DIR/call_not_function.cm"
run_case call-not-function-ja "$CM" check --lang=ja "$DIR/call_not_function.cm"

# ---------- 同じ関数の中での同名の変数の再宣言の診断（再宣言した箇所と以前の宣言の位置の注記） ----------
run_case redeclaration-en "$CM" check "$DIR/redeclaration.cm"
run_case redeclaration-ja "$CM" check --lang=ja "$DIR/redeclaration.cm"
# グローバル変数と同じ名前のローカルの宣言は警告にとどめ、check/lintに限らずrunでも表示する（エラーにはしない）
run_case global-shadow-check-en "$CM" check "$DIR/global-shadow.cm"
run_case global-shadow-check-ja "$CM" check --lang=ja "$DIR/global-shadow.cm"
run_case global-shadow-run-en   "$CM" run "$DIR/global-shadow.cm"
run_case global-shadow-run-ja   "$CM" run --lang=ja "$DIR/global-shadow.cm"
# importしたモジュールの中の診断は、モジュールの本文が2通りで検査されても1箇所につき1回だけ表示して1件と数える
run_case module-shadow-en "$CM" check "$DIR/module-shadow/main.cm"
run_case module-shadow-ja "$CM" check --lang=ja "$DIR/module-shadow/main.cm"
# ---------- 同名関数の重複定義とextern宣言・Cm定義の併記の診断 ----------
run_case redefinition-en "$CM" check "$DIR/redefinition.cm"
run_case redefinition-ja "$CM" check --lang=ja "$DIR/redefinition.cm"

# ---------- ベアメタルARMのリンカスクリプトの雛形（--emit-linker-script） ----------
# baremetal-arm 以外のターゲットとの組み合わせはエラー
run_case emit-linker-script-target-en "$CM" compile --target=baremetal-x86 --emit-linker-script "$DIR/firmware.cm" -o /dev/null
run_case emit-linker-script-target-ja "$CM" compile --lang=ja --target=baremetal-x86 --emit-linker-script "$DIR/firmware.cm" -o /dev/null
# cm compile 以外のコマンドとの組み合わせはエラー（黙って無視しない）
run_case emit-linker-script-run-en "$CM" run --target=baremetal-arm --emit-linker-script "$DIR/firmware.cm"
run_case emit-linker-script-run-ja "$CM" run --lang=ja --target=baremetal-arm --emit-linker-script "$DIR/firmware.cm"
# 1回目は雛形を書き出し、2回目以降は既にあるファイルを残して警告する（一時ディレクトリで検証）
TMPDIR_LDS=$(mktemp -d)
run_case emit-linker-script-written-en "$CM" compile --target=baremetal-arm --emit-linker-script "$DIR/firmware.cm" -o "$TMPDIR_LDS/app.o"
run_case emit-linker-script-kept-en    "$CM" compile --target=baremetal-arm --emit-linker-script "$DIR/firmware.cm" -o "$TMPDIR_LDS/app.o"
run_case emit-linker-script-kept-ja    "$CM" compile --lang=ja --target=baremetal-arm --emit-linker-script "$DIR/firmware.cm" -o "$TMPDIR_LDS/app.o"
# 書き出し先を指定した場合は、そのパスへ書き出す
run_case emit-linker-script-path-en "$CM" compile --target=baremetal-arm --emit-linker-script="$TMPDIR_LDS/board.ld" "$DIR/firmware.cm" -o "$TMPDIR_LDS/app2.o"
# IRを表示して終わる --lir-opt でも、雛形を書き出したことを表示する
run_case emit-linker-script-lir-opt-en "$CM" compile --target=baremetal-arm --lir-opt --emit-linker-script="$TMPDIR_LDS/lir.ld" "$DIR/firmware.cm" -o "$TMPDIR_LDS/lir.o"
# 書き出し先が出力ファイルと同じ場合と、書き出し先のディレクトリが無い場合は、出力ファイルを書き出す前にエラーにする
# コマンドの後に一時ディレクトリに残ったファイルを「left: 名前」で出力し、出力ファイルが残らないことを確かめる
run_and_list_lds() {
    local f code=0
    "$@" || code=$?
    for f in "$TMPDIR_LDS"/*; do
        [ -e "$f" ] && echo "left: $(basename "$f")"
    done
    return $code
}
run_case emit-linker-script-same-output-en run_and_list_lds "$CM" compile --target=baremetal-arm --emit-linker-script "$DIR/firmware.cm" -o "$TMPDIR_LDS/same.ld"
run_case emit-linker-script-same-output-ja run_and_list_lds "$CM" compile --lang=ja --target=baremetal-arm --emit-linker-script "$DIR/firmware.cm" -o "$TMPDIR_LDS/same.ld"
run_case emit-linker-script-no-dir-en run_and_list_lds "$CM" compile --target=baremetal-arm --emit-linker-script="$TMPDIR_LDS/nodir/x.ld" "$DIR/firmware.cm" -o "$TMPDIR_LDS/nodir-app.o"
run_case emit-linker-script-no-dir-ja run_and_list_lds "$CM" compile --lang=ja --target=baremetal-arm --emit-linker-script="$TMPDIR_LDS/nodir/x.ld" "$DIR/firmware.cm" -o "$TMPDIR_LDS/nodir-app.o"
# 書き出し先が既存のディレクトリの場合も、出力ファイルを書き出す前にエラーにする（既にあるファイルとして警告するだけにしない）
mkdir -p "$TMPDIR_LDS/dir"
run_case emit-linker-script-directory-en run_and_list_lds "$CM" compile --target=baremetal-arm --emit-linker-script="$TMPDIR_LDS/dir" "$DIR/firmware.cm" -o "$TMPDIR_LDS/dir-app.o"
run_case emit-linker-script-directory-ja run_and_list_lds "$CM" compile --lang=ja --target=baremetal-arm --emit-linker-script="$TMPDIR_LDS/dir/" "$DIR/firmware.cm" -o "$TMPDIR_LDS/dir-app.o"
# 書き出せない場合（書き込めないディレクトリ）は日英のエラーにし、出力ファイルを残さない（権限を無視できる root では確かめられない）
if [ "$(id -u)" != 0 ]; then
    mkdir -p "$TMPDIR_LDS/ro" && chmod 555 "$TMPDIR_LDS/ro"
    run_case emit-linker-script-write-failed-en run_and_list_lds "$CM" compile --target=baremetal-arm --emit-linker-script="$TMPDIR_LDS/ro/x.ld" "$DIR/firmware.cm" -o "$TMPDIR_LDS/ro-app.o"
    run_case emit-linker-script-write-failed-ja run_and_list_lds "$CM" compile --lang=ja --target=baremetal-arm --emit-linker-script="$TMPDIR_LDS/ro/x.ld" "$DIR/firmware.cm" -o "$TMPDIR_LDS/ro-app.o"
    chmod 755 "$TMPDIR_LDS/ro"
else
    echo "[SKIP] emit-linker-script-write-failed-en/ja (running as root)"
fi
# 大文字小文字を区別しないファイルシステムでは、大文字小文字だけが違う出力ファイルと書き出し先も同じファイルとしてエラーにし、出力ファイルを残さない
touch "$TMPDIR_LDS/case-probe"
if [ -e "$TMPDIR_LDS/CASE-PROBE" ]; then
    run_case emit-linker-script-same-output-case-en run_and_list_lds "$CM" compile --target=baremetal-arm --emit-linker-script="$TMPDIR_LDS/FW.LD" "$DIR/firmware.cm" -o "$TMPDIR_LDS/fw.ld"
else
    echo "[SKIP] emit-linker-script-same-output-case-en (case-sensitive file system)"
fi
rm -rf "$TMPDIR_LDS"
# 書き出し先を空にした指定はエラー
run_case emit-linker-script-empty-path-en "$CM" compile --target=baremetal-arm --emit-linker-script= "$DIR/firmware.cm" -o /dev/null
run_case emit-linker-script-empty-path-ja "$CM" compile --lang=ja --target=baremetal-arm --emit-linker-script= "$DIR/firmware.cm" -o /dev/null

# ---------- ベアメタルARMのスタートアップコード（mainの仮引数と、_startが呼ぶmemsetの形） ----------
# _startを定義しないプログラムの仮引数を持つmainは、mainの名前の位置でエラーにする（LLVMの検証エラーにしない）
run_case baremetal-arm-main-params-en "$CM" compile --target=baremetal-arm "$DIR/firmware-params.cm" -o /dev/null
run_case baremetal-arm-main-params-ja "$CM" compile --lang=ja --target=baremetal-arm "$DIR/firmware-params.cm" -o /dev/null
# _startが呼べない形のmemsetは、期待する形を示すエラーにする
run_case baremetal-arm-memset-signature-en "$CM" compile --target=baremetal-arm "$DIR/firmware-memset.cm" -o /dev/null
run_case baremetal-arm-memset-signature-ja "$CM" compile --lang=ja --target=baremetal-arm "$DIR/firmware-memset.cm" -o /dev/null
# 長さを32ビットより狭い整数型で受けるmemcpyも、.dataの大きさを切り詰めて渡さずに、期待する形を示すエラーにする
run_case baremetal-arm-memcpy-length-en "$CM" compile --target=baremetal-arm "$DIR/firmware-memcpy.cm" -o /dev/null
run_case baremetal-arm-memcpy-length-ja "$CM" compile --lang=ja --target=baremetal-arm "$DIR/firmware-memcpy.cm" -o /dev/null

# ---------- 言語の決定順序 ----------
run_case lang-env-ja       env CM_LANG=ja "$CM" nosuchcmd
run_case lang-cli-over-env env CM_LANG=ja "$CM" nosuchcmd --lang=en

# .cmconfig.yml の language: ja（一時ディレクトリで検証）
TMPDIR_I18N=$(mktemp -d)
cp "$DIR/bad_var.cm" "$TMPDIR_I18N/"
printf 'language: ja\n' > "$TMPDIR_I18N/.cmconfig.yml"
CM_ABS=$(cd "$(dirname "$CM")" && pwd)/$(basename "$CM")
run_case lang-config-ja       env -C "$TMPDIR_I18N" "$CM_ABS" check bad_var.cm
run_case lang-cli-over-config env -C "$TMPDIR_I18N" "$CM_ABS" check bad_var.cm --lang=en
rm -rf "$TMPDIR_I18N"

echo ""
echo "i18n E2E: PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
