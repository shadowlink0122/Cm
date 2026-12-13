// JS組み込み関数の実装
#include "internal/codegen/js/emit/builtins.hpp"

#include "internal/codegen/common/builtin_registry.hpp"

#include <string>
#include <unordered_set>
#include <vector>

namespace cm::codegen::js {

namespace {

// スカラ全幅化で増える幅サフィックス付きの配列HOF・スライス端アクセス名を、既存分岐が扱える正準名の候補列へ正規化する。
// JSバックエンドは要素型に依存しない構造的lowering（__cm_unwrap(arr).map(cb)形式）のため、幅違いの名前は同じJS出力へ落とせばよい。
// 対象は __builtin_array_* と cm_slice_first_* / cm_slice_last_* に限定し、呼び出し側でexact一致に外れた名前だけへ適用する（_i64のindexOf/includes等の既存特別扱いを壊さないため）。
// 候補は「幅を_i32へ置換（_acc64位置は保持）」→「_acc64を落として_i32へ置換」→「幅を除去した基底名」の順で返し、末尾の_closureは常に保持する。
std::vector<std::string> widthNormalizedCandidates(const std::string& name) {
    std::vector<std::string> candidates;
    const bool isArrayHof = name.rfind("__builtin_array_", 0) == 0;
    const bool isSliceEdge =
        name.rfind("cm_slice_first_", 0) == 0 || name.rfind("cm_slice_last_", 0) == 0;
    if (!isArrayHof && !isSliceEdge) {
        return candidates;
    }
    std::string base = name;
    // 末尾サフィックスが一致したらbaseから取り除く小ヘルパ
    auto stripSuffix = [&base](const std::string& suffix) {
        if (base.size() > suffix.size() &&
            base.compare(base.size() - suffix.size(), suffix.size(), suffix) == 0) {
            base.resize(base.size() - suffix.size());
            return true;
        }
        return false;
    };
    const bool hasClosure = stripSuffix("_closure");
    const bool hasAcc64 = stripSuffix("_acc64");
    // 幅サフィックス表（符号なし幅はJSでは同じ格納表現のため同列に正規化する）
    static const char* const kWidthSuffixes[] = {"_i8", "_i16", "_i32", "_i64", "_f32", "_f64",
                                                 "_u8", "_u16", "_u32", "_u64", "_ptr", "_ptrval"};
    bool hadWidth = false;
    for (const char* const width : kWidthSuffixes) {
        if (stripSuffix(width)) {
            hadWidth = true;
            break;
        }
    }
    if (!hadWidth && !hasAcc64) {
        // 幅情報を持たない名前（_str等や基底名そのもの）は正規化対象外
        return candidates;
    }
    const std::string closure = hasClosure ? "_closure" : "";
    // 元名と同一の候補を積まないための小ヘルパ
    auto pushUnlessSame = [&candidates, &name](std::string candidate) {
        if (candidate != name) {
            candidates.push_back(std::move(candidate));
        }
    };
    pushUnlessSame(base + "_i32" + (hasAcc64 ? "_acc64" : "") + closure);
    if (hasAcc64) {
        pushUnlessSame(base + "_i32" + closure);
    }
    pushUnlessSame(base + closure);
    return candidates;
}

}  // namespace

// 組み込み関数かどうかをチェック（exact一致のみ。幅サフィックス正規化は公開関数側で行う）
static bool isBuiltinFunctionExact(const std::string& name) {
    // 基本集合はビルトインレジストリ（codegen/common/builtin_registry.hpp）から導出する（runtime-builtin-registry 第2段）。
    // レジストリ未収容のjs固有・別経路宣言の関数のみここで列挙する（新規ビルトインはレジストリへ追加すること）
    if (cm::codegen::find_builtin_sig(name) != nullptr) {
        return true;
    }
    static const std::unordered_set<std::string> extra_builtins = {
        "__builtin_array_every_i64",
        "__builtin_array_findIndex_i64",
        "__builtin_array_forEach_i64",
        "__builtin_array_some_i64",
        "__builtin_string_concat",
        "__builtin_string_slice",
        "__cm_slice",
        "__cm_str_slice",
        "cm_format_long",
        "cm_format_string_1",
        "cm_format_string_2",
        "cm_format_string_3",
        "cm_format_string_4",
        "cm_format_ulong",
        "cm_make_slice",
        "cm_mem_alloc",
        "cm_mem_dealloc",
        "cm_mem_realloc",
        "cm_reset_allocator",
        "cm_sb_append",
        "cm_sb_clear",
        "cm_sb_create",
        "cm_sb_destroy",
        "cm_sb_len",
        "cm_sb_to_string",
        "cm_set_allocator_fns",
        "cm_slice_first",
        "cm_slice_last",
        "cm_slice_set_f32",
        "cm_slice_set_i32",
        "cm_slice_set_i64",
        "cm_slice_set_ptr",
        "cm_slice_to_array",
        "exit",
        "free",
        "malloc",
        "memcpy",
        "memset",
        "panic",
        "print",
        "println",
        "realloc",
    };
    return extra_builtins.count(name) > 0;
}

// 組み込み関数かどうかをチェック
bool isBuiltinFunction(const std::string& name) {
    if (isBuiltinFunctionExact(name)) {
        return true;
    }
    // 幅サフィックス付きの新名（例: __builtin_array_map_f64 / cm_slice_first_i8）は正準名候補で再判定する
    for (const std::string& candidate : widthNormalizedCandidates(name)) {
        if (isBuiltinFunctionExact(candidate)) {
            return true;
        }
    }
    return false;
}

// 組み込み関数呼び出しをJSコードに変換（exact一致のみ。未対応名は空文字列を返し、公開関数側で幅サフィックス正規化のフォールバックを行う）
static std::string emitBuiltinCallExact(const std::string& name,
                                        const std::vector<std::string>& argStrs) {
    // __cm_slice: (arr, start, end)
    if (name == "__cm_slice" && argStrs.size() >= 3) {
        return "__cm_slice(" + argStrs[0] + ", " + argStrs[1] + ", " + argStrs[2] + ")";
    }
    // __cm_str_slice: (str, start, end)
    if (name == "__cm_str_slice" && argStrs.size() >= 3) {
        return "__cm_str_slice(" + argStrs[0] + ", " + argStrs[1] + ", " + argStrs[2] + ")";
    }

    // exit(code): Node.jsでは process.exit、ブラウザ等では例外で停止する
    // 末尾の undefined 返却は、戻り値が型付き一時変数へ代入されるTS出力で void 型不一致にならないようにするため（JSでは実際には到達前に停止する）
    if (name == "exit") {
        std::string code = argStrs.empty() ? "0" : argStrs[0];
        return "((c) => { if (typeof process !== \"undefined\") process.exit(c); "
               "throw new Error(\"exit(\" + c + \")\"); return undefined; })(" +
               code + ")";
    }

    // 境界外アクセスのトラップ（--sanitize=bounds。M1。native/wasmのcm_bounds_errorと同一メッセージ・終了コード1）
    if (name == "cm_bounds_error") {
        std::string idx = argStrs.empty() ? "0" : argStrs[0];
        std::string len = argStrs.size() > 1 ? argStrs[1] : "0";
        return "((i, l) => { console.log(\"error: index out of bounds: index \" + i + \", length "
               "\" + "
               "l); if (typeof process !== \"undefined\") process.exit(1); throw new "
               "Error(\"index out of bounds\"); return undefined; })(" +
               idx + ", " + len + ")";
    }

    // panic(msg): "panic: <msg>" を出力して異常終了する（Result/Optionのunwrap等で使用。
    // ネイティブランタイムの__cm_panicと同じ形式・終了コード134）
    if (name == "panic") {
        std::string msg = argStrs.empty() ? "\"panic\"" : argStrs[0];
        return "((m) => { console.log(\"panic: \" + m); if (typeof process !== \"undefined\") "
               "process.exit(134); throw new Error(\"panic: \" + m); return undefined; })(" +
               msg + ")";
    }

    // println系
    if (name == "cm_println_double") {
        // 非有限値・-0の表記をnativeランタイム（inf/-inf/nan/0）へ統一する
        if (argStrs.empty()) {
            return "console.log()";
        }
        return "console.log(__cm_fmt_double(" + argStrs[0] + "))";
    }
    if (name == "cm_println_float") {
        // floatはf32精度へ丸めた最短表現で表示する（従来はdouble整形で桁が分裂していた）
        if (argStrs.empty()) {
            return "console.log()";
        }
        return "console.log(__cm_fmt_float(" + argStrs[0] + "))";
    }
    if (name == "cm_println_long") {
        // BigIntのconsole.log直渡しは"10n"表記になるため、64bit符号再解釈のうえStringで整形（H5）
        if (argStrs.empty()) {
            return "console.log()";
        }
        return "console.log(String(BigInt.asIntN(64, __cm_big(" + argStrs[0] + "))))";
    }
    if (name == "cm_println_ulong") {
        // ulongは符号なし再解釈（-1エンコードの定数が18446744073709551615と表示される）
        if (argStrs.empty()) {
            return "console.log()";
        }
        return "console.log(String(BigInt.asUintN(64, __cm_big(" + argStrs[0] + "))))";
    }
    if (name == "println" || name == "cm_println_string" || name == "cm_println_int" ||
        name == "cm_println_uint" || name == "cm_println_bool") {
        if (argStrs.empty()) {
            return "console.log()";
        }
        return "console.log(" + argStrs[0] + ")";
    }
    if (name == "cm_println_char") {
        if (argStrs.empty()) {
            return "console.log()";
        }
        return "console.log(String.fromCharCode(" + argStrs[0] + "))";
    }

    // 標準エラー出力（eprint/eprintln）: 改行付きはconsole.error、改行なしはprintと同じくprocess.stderrへ書き込む
    if (name == "cm_eprintln_string") {
        if (argStrs.empty()) {
            return "console.error()";
        }
        return "console.error(" + argStrs[0] + ")";
    }
    if (name == "cm_eprint_string" && argStrs.size() >= 1) {
        return "process.stderr.write(String(" + argStrs[0] + "))";
    }

    if (name == "cm_println_format" || name == "cm_print_format") {
        if (argStrs.size() >= 2) {
            std::string format = argStrs[0];
            std::string values;
            for (size_t i = 2; i < argStrs.size(); ++i) {
                if (i > 2)
                    values += ", ";
                values += argStrs[i];
            }
            std::string jsCode = "__cm_format_string(" + format + ", [" + values + "])";
            if (name == "cm_println_format") {
                return "console.log(" + jsCode + ")";
            } else {
                return "process.stdout.write(" + jsCode + ")";
            }
        }
        return "console.log()";
    }

    if (name == "cm_string_from_byte_slice" && argStrs.size() >= 1) {
        // バイト列（数値配列）をUTF-8として復号。埋め込みNULもJS文字列では保持される
        return "(new TextDecoder().decode(new Uint8Array(__cm_unwrap(" + argStrs[0] + "))))";
    }
    if (name == "cm_string_concat") {
        if (argStrs.size() >= 2) {
            return "(" + argStrs[0] + " + " + argStrs[1] + ")";
        }
        return "\"\"";
    }
    if (name == "cm_string_concat3" && argStrs.size() >= 3) {
        return "(" + argStrs[0] + " + " + argStrs[1] + " + " + argStrs[2] + ")";
    }
    if (name == "cm_string_concat4" && argStrs.size() >= 4) {
        return "(" + argStrs[0] + " + " + argStrs[1] + " + " + argStrs[2] + " + " + argStrs[3] +
               ")";
    }

    if (name == "cm_string_free" || name == "cm_slice_free") {
        // JS/TSはGC管理のため解放は不要（C12 dropパスのno-op）
        return "void 0";
    }

    // StringBuilder: ハンドルを{parts: [], n: UTF-8バイト長}オブジェクトへ写像する。
    // partsへのpush + 最後のjoinで償却O(1)追記になる。destroyはGC管理のためno-op
    if (name == "cm_sb_create") {
        return "({ parts: [], n: 0 })";
    }
    if (name == "cm_sb_append" && argStrs.size() >= 2) {
        // len()の契約はnative/wasmランタイムやbyte_len()と同じUTF-8バイト長なので、UTF-16コード単位数を返すString.lengthではなく__cm_utf8_lenで加算する
        return "((h, s) => { h.parts.push(s); h.n += __cm_utf8_len(String(s)); })(" + argStrs[0] +
               ", " + argStrs[1] + ")";
    }
    if (name == "cm_sb_to_string" && argStrs.size() >= 1) {
        return "(" + argStrs[0] + ").parts.join(\"\")";
    }
    if (name == "cm_sb_len" && argStrs.size() >= 1) {
        return "(" + argStrs[0] + ").n";
    }
    if (name == "cm_sb_clear" && argStrs.size() >= 1) {
        return "((h) => { h.parts.length = 0; h.n = 0; })(" + argStrs[0] + ")";
    }
    if (name == "cm_sb_destroy") {
        return "void 0";
    }

    // 型変換
    if ((name == "cm_int_to_string" || name == "cm_uint_to_string") && argStrs.size() >= 1) {
        return "String(" + argStrs[0] + ")";
    }
    if (name == "cm_long_to_string" && argStrs.size() >= 1) {
        return "String(BigInt.asIntN(64, __cm_big(" + argStrs[0] + ")))";
    }
    if (name == "cm_ulong_to_string" && argStrs.size() >= 1) {
        return "String(BigInt.asUintN(64, __cm_big(" + argStrs[0] + ")))";
    }
    if (name == "cm_double_to_string" && argStrs.size() >= 1) {
        return "__cm_fmt_double(" + argStrs[0] + ")";
    }
    if (name == "cm_float_to_string" && argStrs.size() >= 1) {
        // floatはf32精度の最短表現で文字列化する
        return "__cm_fmt_float(" + argStrs[0] + ")";
    }
    if (name == "cm_bool_to_string" && argStrs.size() >= 1) {
        return "String(" + argStrs[0] + ")";
    }

    // cm_format_*
    if ((name == "cm_format_int" || name == "cm_format_uint") && argStrs.size() >= 1) {
        return "String(" + argStrs[0] + ")";
    }
    if (name == "cm_format_long" && argStrs.size() >= 1) {
        return "String(BigInt.asIntN(64, __cm_big(" + argStrs[0] + ")))";
    }
    if (name == "cm_format_ulong" && argStrs.size() >= 1) {
        return "String(BigInt.asUintN(64, __cm_big(" + argStrs[0] + ")))";
    }
    if (name == "cm_format_double" && argStrs.size() >= 1) {
        return "__cm_fmt_double(" + argStrs[0] + ")";
    }
    if (name == "cm_format_float" && argStrs.size() >= 1) {
        // floatはf32精度の最短表現で整形する
        return "__cm_fmt_float(" + argStrs[0] + ")";
    }
    if (name == "cm_format_bool" && argStrs.size() >= 1) {
        return "(" + argStrs[0] + " ? \"true\" : \"false\")";
    }
    if (name == "cm_format_char" && argStrs.size() >= 1) {
        return "String.fromCharCode(" + argStrs[0] + ")";
    }
    // char を string へ変換する組み込み（string + char の連結でloweringが挿入する）。
    // JSではcharは数値表現なので文字コードから文字列を作る。定義しないと未定義参照で落ちる
    if (name == "cm_char_to_string" && argStrs.size() >= 1) {
        return "String.fromCharCode(" + argStrs[0] + ")";
    }

    if (name == "cm_format_string" || name == "cm_format_string_1" ||
        name == "cm_format_string_2" || name == "cm_format_string_3" ||
        name == "cm_format_string_4") {
        if (argStrs.size() >= 2) {
            std::string format = argStrs[0];
            std::string values;
            for (size_t i = 2; i < argStrs.size(); ++i) {
                if (i > 2)
                    values += ", ";
                values += argStrs[i];
            }
            return "__cm_format_string(" + format + ", [" + values + "])";
        }
        return "\"\"";
    }

    // print系
    if (name == "cm_print_double" && argStrs.size() >= 1) {
        return "process.stdout.write(__cm_fmt_double(" + argStrs[0] + "))";
    }
    if (name == "cm_print_float" && argStrs.size() >= 1) {
        // floatはf32精度へ丸めた最短表現で表示する
        return "process.stdout.write(__cm_fmt_float(" + argStrs[0] + "))";
    }
    if (name == "cm_print_long" && argStrs.size() >= 1) {
        return "process.stdout.write(String(BigInt.asIntN(64, __cm_big(" + argStrs[0] + "))))";
    }
    if (name == "cm_print_ulong" && argStrs.size() >= 1) {
        return "process.stdout.write(String(BigInt.asUintN(64, __cm_big(" + argStrs[0] + "))))";
    }
    if (name == "print" || name == "cm_print_string" || name == "cm_print_int" ||
        name == "cm_print_long" || name == "cm_print_ulong" || name == "cm_print_uint" ||
        name == "cm_print_bool" || name == "cm_print_char") {
        if (argStrs.empty()) {
            return "process.stdout.write('')";
        }
        return "process.stdout.write(String(" + argStrs[0] + "))";
    }

    // 文字列メソッド
    if (name == "__builtin_string_len" && argStrs.size() >= 1) {
        // byte_len(): JSのStringはUTF-16のため、UTF-8バイト長はエンコードして数える
        return "(new TextEncoder().encode(" + argStrs[0] + ")).length";
    }
    if (name == "__builtin_string_codepoint_len" && argStrs.size() >= 1) {
        // len(): コードポイント数（スプレッドはサロゲートペアを1要素として数える）
        return "[..." + argStrs[0] + "].length";
    }
    if (name == "__builtin_string_codepoint_at" && argStrs.size() >= 2) {
        // codepoint_at(i): コードポイント添字iのスカラ値（範囲外は0）。long添字のBigIntはNumber化（H5）
        return "(([..." + argStrs[0] + "][Number(" + argStrs[1] + ")] ?? \"\\0\").codePointAt(0))";
    }
    if (name == "__builtin_string_charAt" && argStrs.size() >= 2) {
        // R2: charAt/atはコードポイント添字（len()と同単位）。ASCII（<=0x7F）のみ値を返しそれ以外は0（従来のcharCodeAtはUTF-16単位でnative/wasmのバイト単位とも分裂していた）。long添字のBigIntはNumber化（H5）
        return "((cp) => (cp === undefined || cp > 0x7F ? 0 : cp))(([..." + argStrs[0] +
               "][Number(" + argStrs[1] + ")] ?? \"\\0\").codePointAt(0))";
    }
    if (name == "__builtin_string_byte_at" && argStrs.size() >= 2) {
        // R2: バイト系アクセス（byte_lenと対）。UTF-8バイト添字の生バイト値（0..255）、範囲外は0
        return "(((new TextEncoder().encode(" + argStrs[0] + "))[Number(" + argStrs[1] +
               ")]) ?? 0)";
    }
    if (name == "__builtin_string_substring" && argStrs.size() >= 3) {
        return "__cm_str_slice(" + argStrs[0] + ", " + argStrs[1] + ", " + argStrs[2] + ")";
    }
    if (name == "__builtin_string_indexOf" && argStrs.size() >= 2) {
        // 戻り値はコードポイント添字（.indexOfのUTF-16単位をスプレッドで変換。未検出は-1）
        return "((s, t) => { const i = s.indexOf(t); return i < 0 ? -1 : [...s.slice(0, "
               "i)].length; })(" +
               argStrs[0] + ", " + argStrs[1] + ")";
    }
    if (name == "__builtin_string_chars" && argStrs.size() >= 1) {
        // コードポイント列の配列（jsのスライスは配列表現）
        return "[..." + argStrs[0] + "].map((c) => c.codePointAt(0))";
    }
    if (name == "__builtin_string_toUpperCase" && argStrs.size() >= 1) {
        // nativeランタイムはASCIIのみ大文字化するため、jsもASCII限定に揃える
        // （JSのtoUpperCase()はUnicode対応でé→Éとなりバックエンド分裂する）
        return argStrs[0] + ".replace(/[a-z]/g, (c) => c.toUpperCase())";
    }
    if (name == "__builtin_string_toLowerCase" && argStrs.size() >= 1) {
        // ASCII限定（toUpperCaseと同じ理由）
        return argStrs[0] + ".replace(/[A-Z]/g, (c) => c.toLowerCase())";
    }
    if (name == "__builtin_string_trim" && argStrs.size() >= 1) {
        // 除去する空白はスペースと\t・\n・\v・\f・\r（std::strings::chars::is_spaceと同じ集合）に限定し、NBSPやU+3000等のUnicode空白も除去するString.prototype.trimは使わずにnative/wasmと揃える
        // 末尾側も線形走査にして、正規表現による末尾空白除去の二乗時間を避ける
        const std::string ws = "\" \\t\\n\\v\\f\\r\"";
        return "((s) => { let a = 0; let b = s.length; while (a < b && " + ws +
               ".includes(s.charAt(a))) a++; while (b > a && " + ws +
               ".includes(s.charAt(b - 1))) b--; return s.slice(a, b); })(" + argStrs[0] + ")";
    }
    if (name == "__builtin_string_startsWith" && argStrs.size() >= 2) {
        return argStrs[0] + ".startsWith(" + argStrs[1] + ")";
    }
    if (name == "__builtin_string_endsWith" && argStrs.size() >= 2) {
        return argStrs[0] + ".endsWith(" + argStrs[1] + ")";
    }
    if (name == "__builtin_string_includes" && argStrs.size() >= 2) {
        return argStrs[0] + ".includes(" + argStrs[1] + ")";
    }
    if (name == "__builtin_string_repeat" && argStrs.size() >= 2) {
        // 負数カウントはnativeランタイムのclamp（count <= 0 → 空文字列）と一致させる（JSのrepeatはRangeErrorでクラッシュする）。
        // Number()はBigIntカウント（long等）のToIntegerOrInfinity TypeErrorも防ぐ
        return argStrs[0] + ".repeat(Math.max(0, Number(" + argStrs[1] + ")))";
    }
    if (name == "__builtin_string_replace" && argStrs.size() >= 3) {
        // 置換文字列を関数置換で渡し、JSの特殊パターン（$&・$$・$'等）展開を無効化してnativeのリテラル置換と一致させる
        return argStrs[0] + ".replace(" + argStrs[1] + ", () => (" + argStrs[2] + "))";
    }
    if (name == "__builtin_string_slice" && argStrs.size() >= 3) {
        return argStrs[0] + ".slice(" + argStrs[1] + ", " + argStrs[2] + ")";
    }
    if (name == "__builtin_string_concat" && argStrs.size() >= 2) {
        return "__cm_str_concat(" + argStrs[0] + ", " + argStrs[1] + ")";
    }
    if (name == "__builtin_string_first" && argStrs.size() >= 1) {
        // first()はcharAt(0)と同じ規則（先頭コードポイントがASCIIならその値、非ASCII・空文字列は0）
        return "((cp) => (cp === undefined || cp > 0x7F ? 0 : cp))((" + argStrs[0] +
               ").codePointAt(0))";
    }
    if (name == "__builtin_string_last" && argStrs.size() >= 1) {
        // last()はcharAt(len() - 1)と同じ規則（末尾コードポイントがASCIIならその値、非ASCII・空文字列は0）
        // 末尾のUTF-16単位がASCIIならそれ自体が末尾コードポイントで、下位サロゲートや非ASCIIは0になる（空文字列はcharCodeAtのNaNで0）
        return "((s) => { const c = s.charCodeAt(s.length - 1); return c <= 0x7F ? c : 0; })(" +
               argStrs[0] + ")";
    }

    // 配列メソッド
    if ((name == "__builtin_array_indexOf_i64") && argStrs.size() >= 3) {
        // long要素はNumber（固定長配列）とBigInt（スライス）が混在するため、緩い等価（==）で数値比較する
        return "__cm_unwrap(" + argStrs[0] + ").findIndex((__e) => __e == " + argStrs[2] + ")";
    }
    if ((name == "__builtin_array_includes_i64") && argStrs.size() >= 3) {
        return "__cm_unwrap(" + argStrs[0] + ").some((__e) => __e == " + argStrs[2] + ")";
    }
    if ((name == "__builtin_array_indexOf_i32" || name == "__builtin_array_indexOf_i8" ||
         name == "__builtin_array_indexOf_i16" || name == "__builtin_array_indexOf_f32" ||
         name == "__builtin_array_indexOf_f64" || name == "__builtin_array_indexOf_str") &&
        argStrs.size() >= 3) {
        return "__cm_unwrap(" + argStrs[0] + ").indexOf(" + argStrs[2] + ")";
    }
    if ((name == "__builtin_array_includes_i32" || name == "__builtin_array_includes_i8" ||
         name == "__builtin_array_includes_i16" || name == "__builtin_array_includes_f32" ||
         name == "__builtin_array_includes_f64" || name == "__builtin_array_includes_str") &&
        argStrs.size() >= 3) {
        return "__cm_unwrap(" + argStrs[0] + ").includes(" + argStrs[2] + ")";
    }
    if ((name == "__builtin_array_find_i32" || name == "__builtin_array_find_i64") &&
        argStrs.size() >= 3) {
        return "(__cm_unwrap(" + argStrs[0] + ").find(" + argStrs[2] + ") ?? 0)";
    }
    if ((name == "__builtin_array_findIndex_i32" || name == "__builtin_array_findIndex_i64") &&
        argStrs.size() >= 3) {
        return "__cm_unwrap(" + argStrs[0] + ").findIndex(" + argStrs[2] + ")";
    }
    if ((name == "__builtin_array_some_i32" || name == "__builtin_array_some_i64") &&
        argStrs.size() >= 3) {
        return "__cm_unwrap(" + argStrs[0] + ").some(" + argStrs[2] + ")";
    }
    if ((name == "__builtin_array_every_i32" || name == "__builtin_array_every_i64") &&
        argStrs.size() >= 3) {
        return "__cm_unwrap(" + argStrs[0] + ").every(" + argStrs[2] + ")";
    }
    if ((name == "__builtin_array_reduce_i32" || name == "__builtin_array_reduce_i64" ||
         name == "__builtin_array_reduce_i32_acc64") &&
        argStrs.size() >= 4) {
        return "__cm_unwrap(" + argStrs[0] + ").reduce(" + argStrs[2] + ", " + argStrs[3] + ")";
    }
    if ((name == "__builtin_array_map_i32" || name == "__builtin_array_map_i64" ||
         name == "__builtin_array_map") &&
        argStrs.size() >= 3) {
        return "__cm_unwrap(" + argStrs[0] + ").map(" + argStrs[2] + ")";
    }
    if ((name == "__builtin_array_filter_i32" || name == "__builtin_array_filter_i64" ||
         name == "__builtin_array_filter") &&
        argStrs.size() >= 3) {
        return "__cm_unwrap(" + argStrs[0] + ").filter(" + argStrs[2] + ")";
    }
    if (name == "__builtin_array_slice" && argStrs.size() >= 5) {
        // 固定配列のスライスはランタイムもArray.prototype.sliceと同じ負添字の意味論のため直結し、long由来のBigInt添字だけNumberへ正規化する
        return "__cm_unwrap(" + argStrs[0] + ").slice(Number(" + argStrs[3] + "), Number(" +
               argStrs[4] + "))";
    }
    if (name == "__builtin_array_reverse" && argStrs.size() >= 1) {
        return "[...__cm_unwrap(" + argStrs[0] + ")].reverse()";
    }
    if ((name == "__builtin_array_first_i32" || name == "__builtin_array_first_i64") &&
        argStrs.size() >= 2) {
        return "__cm_unwrap(" + argStrs[0] + ")[0]";
    }
    if ((name == "__builtin_array_last_i32" || name == "__builtin_array_last_i64") &&
        argStrs.size() >= 2) {
        return "__cm_unwrap(" + argStrs[0] + ")[__cm_unwrap(" + argStrs[0] + ").length - 1]";
    }
    if ((name == "__builtin_array_sortBy_i32" || name == "__builtin_array_sortBy_i64" ||
         name == "__builtin_array_sortBy") &&
        argStrs.size() >= 3) {
        return "[...__cm_unwrap(" + argStrs[0] + ")].sort((a, b) => " + argStrs[2] + "(a, b))";
    }

    // クロージャー版（C6: 生成ラムダのパラメータは[キャプチャ..., 要素]の並び。
    // 従来はargStrs[3]の1個だけを要素の後ろに渡しており、2個目以降のキャプチャが
    // 黙って落ち、引数順も逆で可換演算のときだけ偶然正しかった）
    if ((name == "__builtin_array_map_closure" || name == "__builtin_array_map_i64_closure" ||
         name == "__builtin_array_filter_closure" ||
         name == "__builtin_array_filter_i64_closure") &&
        argStrs.size() >= 4) {
        std::string caps;
        for (size_t i = 3; i < argStrs.size(); ++i) {
            caps += argStrs[i] + ", ";
        }
        const bool isFilter = name.find("filter") != std::string::npos;
        return "__cm_unwrap(" + argStrs[0] + ")." + (isFilter ? "filter" : "map") + "((x) => " +
               argStrs[2] + "(" + caps + "x))";
    }
    // reduce（クロージャー版）: 初期値はargStrs[3]、キャプチャは[4..]（C6拡張）
    if ((name == "__builtin_array_reduce_i32_closure" ||
         name == "__builtin_array_reduce_i64_closure" ||
         name == "__builtin_array_reduce_i32_acc64_closure") &&
        argStrs.size() >= 5) {
        std::string caps;
        for (size_t i = 4; i < argStrs.size(); ++i) {
            caps += argStrs[i] + ", ";
        }
        return "__cm_unwrap(" + argStrs[0] + ").reduce((acc, x) => " + argStrs[2] + "(" + caps +
               "acc, x), " + argStrs[3] + ")";
    }
    // forEach/some/every/findIndex（クロージャー版）: キャプチャは[3..]（C6拡張）
    if ((name.rfind("__builtin_array_forEach_", 0) == 0 ||
         name.rfind("__builtin_array_some_", 0) == 0 ||
         name.rfind("__builtin_array_every_", 0) == 0 ||
         name.rfind("__builtin_array_findIndex_", 0) == 0) &&
        name.size() > 8 && name.compare(name.size() - 8, 8, "_closure") == 0 &&
        argStrs.size() >= 4) {
        std::string caps;
        for (size_t i = 3; i < argStrs.size(); ++i) {
            caps += argStrs[i] + ", ";
        }
        std::string method = "forEach";
        if (name.find("_some_") != std::string::npos) {
            method = "some";
        } else if (name.find("_every_") != std::string::npos) {
            method = "every";
        } else if (name.find("_findIndex_") != std::string::npos) {
            method = "findIndex";
        }
        return "__cm_unwrap(" + argStrs[0] + ")." + method + "((x) => " + argStrs[2] + "(" + caps +
               "x))";
    }
    // sortBy（クロージャー版）: キャプチャは[3..]で、比較子は(キャプチャ..., a, b)の並びで受ける
    if (name.rfind("__builtin_array_sortBy", 0) == 0 && name.size() > 8 &&
        name.compare(name.size() - 8, 8, "_closure") == 0 && argStrs.size() >= 4) {
        std::string caps;
        for (size_t i = 3; i < argStrs.size(); ++i) {
            caps += argStrs[i] + ", ";
        }
        return "[...__cm_unwrap(" + argStrs[0] + ")].sort((a, b) => " + argStrs[2] + "(" + caps +
               "a, b))";
    }

    // スライス操作。
    // 範囲外・空スライスの読みはランタイム規約（native/wasmと同じ0返却）に合わせ??でフォールバックする（素のa[idx]はundefinedになり演算をNaN汚染していた）
    if ((name == "cm_slice_get_i8" || name == "cm_slice_get_i16" || name == "cm_slice_get_i32" ||
         name == "cm_slice_get_f32" || name == "cm_slice_get_f64") &&
        argStrs.size() >= 2) {
        return "(__cm_unwrap(" + argStrs[0] + ")[" + argStrs[1] + "] ?? 0)";
    }
    if (name == "cm_slice_get_i64" && argStrs.size() >= 2) {
        return "(__cm_unwrap(" + argStrs[0] + ")[" + argStrs[1] + "] ?? 0n)";
    }
    if (name == "cm_slice_get_ptr" && argStrs.size() >= 2) {
        return "(__cm_unwrap(" + argStrs[0] + ")[" + argStrs[1] + "] ?? null)";
    }
    if (name == "cm_slice_first_i32" && argStrs.size() >= 1) {
        return "(__cm_unwrap(" + argStrs[0] + ")[0] ?? 0)";
    }
    if (name == "cm_slice_first_i64" && argStrs.size() >= 1) {
        return "(__cm_unwrap(" + argStrs[0] + ")[0] ?? 0n)";
    }
    if (name == "cm_slice_last_i32" && argStrs.size() >= 1) {
        return "(__cm_unwrap(" + argStrs[0] + ")[__cm_unwrap(" + argStrs[0] + ").length - 1] ?? 0)";
    }
    if (name == "cm_slice_last_i64" && argStrs.size() >= 1) {
        return "(__cm_unwrap(" + argStrs[0] + ")[__cm_unwrap(" + argStrs[0] +
               ").length - 1] ?? 0n)";
    }
    if ((name == "cm_slice_push_i8" || name == "cm_slice_push_i16" || name == "cm_slice_push_i32" ||
         name == "cm_slice_push_i64" || name == "cm_slice_push_f32" ||
         name == "cm_slice_push_f64" || name == "cm_slice_push_ptr") &&
        argStrs.size() >= 2) {
        return "__cm_unwrap(" + argStrs[0] + ").push(" + argStrs[1] + ")";
    }
    if ((name == "__builtin_array_forEach_i32" || name == "__builtin_array_forEach_i64") &&
        argStrs.size() >= 3) {
        // forEach: 第2引数（サイズ）はJSでは不要（配列自身が長さを持つ）
        return "__cm_unwrap(" + argStrs[0] + ").forEach((x) => " + argStrs[2] + "(x))";
    }
    if (name == "cm_slice_push_blob" && argStrs.size() >= 2) {
        // blob push: 参照が {__arr, __idx} 形式（ユニオン等のboxed値）なら指し先を、オブジェクト直接参照（構造体ローカルの&）ならそのままpushする
        return "__cm_unwrap(" + argStrs[0] + ").push(__cm_deref(" + argStrs[1] + "))";
    }
    if (name == "cm_slice_get_element_ptr" && argStrs.size() >= 2) {
        // 要素へのポインタオブジェクトを返す（デリファレンス構文 __arr[__idx] で要素を読む）
        return "({__arr: __cm_unwrap(" + argStrs[0] + "), __idx: " + argStrs[1] + "})";
    }
    if (name == "cm_slice_elem_ptr_for_load" && argStrs.size() >= 3) {
        // 読み用要素ポインタ: 範囲外・負添字は第3引数のサンクで作ったゼロ値の要素を指し、構造体等のblob要素もゼロ値を読む
        return "__cm_slice_load_ptr(__cm_unwrap(" + argStrs[0] + "), " + argStrs[1] + ", " +
               argStrs[2] + ")";
    }
    if (name == "cm_slice_elem_ptr_for_store" && argStrs.size() >= 2) {
        // 格納用要素ポインタ: 範囲外は使い捨て配列を指し、実スライスを疎成長させない。
        // 第3引数のゼロ値サンクで代替要素を用意し、構造体要素のメンバ格納も無害なno-opにする
        return "__cm_slice_store_ptr(__cm_unwrap(" + argStrs[0] + "), " + argStrs[1] +
               (argStrs.size() >= 3 ? ", " + argStrs[2] : std::string()) + ")";
    }
    if (name == "cm_slice_subslice_ref_for_store" && argStrs.size() >= 2) {
        // 格納経路の内側スライス参照: 範囲外は使い捨ての空配列へ吸収する
        return "(__cm_unwrap(" + argStrs[0] + ")[" + argStrs[1] + "] ?? [])";
    }
    // 空スライスのpopはランタイム規約（0返却）に合わせる
    if ((name == "cm_slice_pop_i16" || name == "cm_slice_pop_i32" || name == "cm_slice_pop_f32" ||
         name == "cm_slice_pop_f64") &&
        argStrs.size() >= 1) {
        return "(__cm_unwrap(" + argStrs[0] + ").pop() ?? 0)";
    }
    if (name == "cm_slice_pop_i64" && argStrs.size() >= 1) {
        return "(__cm_unwrap(" + argStrs[0] + ").pop() ?? 0n)";
    }
    if (name == "cm_slice_pop_ptr" && argStrs.size() >= 1) {
        return "(__cm_unwrap(" + argStrs[0] + ").pop() ?? null)";
    }
    if (name == "cm_slice_pop_blob" && argStrs.size() >= 1) {
        return "__cm_unwrap(" + argStrs[0] + ").pop()";
    }
    if (name == "cm_slice_delete" && argStrs.size() >= 2) {
        // 範囲外・負添字のno-opとBigInt添字をランタイムと同じ意味論で扱うヘルパーへ渡す
        return "__cm_slice_delete(__cm_unwrap(" + argStrs[0] + "), " + argStrs[1] + ")";
    }
    if (name == "cm_slice_clear" && argStrs.size() >= 1) {
        return "(__cm_unwrap(" + argStrs[0] + ").length = 0)";
    }
    if (name == "cm_slice_len" && argStrs.size() >= 1) {
        return "__cm_unwrap(" + argStrs[0] + ").length";
    }
    if (name == "cm_slice_cap" && argStrs.size() >= 1) {
        return "__cm_unwrap(" + argStrs[0] + ").length";
    }
    if (name == "cm_slice_subslice" && argStrs.size() >= 3) {
        // 終端省略の-1・範囲クランプ・BigInt添字をランタイムと同じ意味論で扱うヘルパーへ渡す
        return "__cm_slice_subslice(__cm_unwrap(" + argStrs[0] + "), " + argStrs[1] + ", " +
               argStrs[2] + ")";
    }
    if ((name == "cm_slice_set_i32" || name == "cm_slice_set_i64" || name == "cm_slice_set_f32" ||
         name == "cm_slice_set_ptr") &&
        argStrs.size() >= 3) {
        return "(__cm_unwrap(" + argStrs[0] + ")[" + argStrs[1] + "] = " + argStrs[2] + ")";
    }
    if (name == "cm_slice_push_slice" && argStrs.size() >= 2) {
        // 格納時スナップショット: ネイティブのcm_slice_push_sliceはdataバッファを深コピーするため、JSも参照pushではなく1段の配列コピーを格納して意味論を揃える
        return "__cm_unwrap(" + argStrs[0] + ").push([...__cm_unwrap(" + argStrs[1] + ")])";
    }
    if (name == "malloc" && argStrs.size() >= 1) {
        return "{value: 0}";
    }
    if (name == "realloc" && argStrs.size() >= 2) {
        return argStrs[0];
    }
    if (name == "free") {
        return "undefined";
    }
    // ランタイムアロケータFFI（M14）: jsはGC管理のためmalloc/freeと同じエミュレーション
    if (name == "cm_mem_alloc" && argStrs.size() >= 1) {
        return "{value: 0}";
    }
    if (name == "cm_mem_realloc" && argStrs.size() >= 2) {
        return argStrs[0];
    }
    if (name == "cm_mem_dealloc" || name == "cm_set_allocator_fns" ||
        name == "cm_reset_allocator") {
        return "undefined";
    }
    if (name == "memcpy" && argStrs.size() >= 3) {
        return "Object.assign(" + argStrs[0] + ", " + argStrs[1] + ")";
    }
    if (name == "memset" && argStrs.size() >= 3) {
        return argStrs[0];
    }
    if (name == "cm_make_slice" && argStrs.size() >= 2) {
        return "[]";
    }
    if (name == "cm_slice_get_subslice" && argStrs.size() >= 2) {
        return "__cm_unwrap(" + argStrs[0] + ")[" + argStrs[1] + "]";
    }
    if (name == "cm_slice_get_subslice_ref" && argStrs.size() >= 2) {
        // JS配列は参照型のため要素アクセスがそのまま共有参照になる
        return "__cm_unwrap(" + argStrs[0] + ")[" + argStrs[1] + "]";
    }
    if (name == "cm_slice_sort_str" && argStrs.size() >= 1) {
        // 文字列スライスは辞書順で安定ソートする（C5）
        return "[...__cm_unwrap(" + argStrs[0] + ")].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0))";
    }
    if ((name == "cm_slice_sort" || name == "cm_slice_sort_i8" || name == "cm_slice_sort_u8" ||
         name == "cm_slice_sort_i16" || name == "cm_slice_sort_u16" ||
         name == "cm_slice_sort_i32" || name == "cm_slice_sort_u32" ||
         name == "cm_slice_sort_i64" || name == "cm_slice_sort_u64" ||
         name == "cm_slice_sort_f32" || name == "cm_slice_sort_f64") &&
        argStrs.size() >= 1) {
        return "[...__cm_unwrap(" + argStrs[0] + ")].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0))";
    }
    if (name == "cm_slice_reverse" && argStrs.size() >= 1) {
        return "[...__cm_unwrap(" + argStrs[0] + ")].reverse()";
    }
    if (name == "cm_slice_first" && argStrs.size() >= 1) {
        return "__cm_unwrap(" + argStrs[0] + ")[0]";
    }
    if (name == "cm_slice_last" && argStrs.size() >= 1) {
        return "__cm_unwrap(" + argStrs[0] + ")[__cm_unwrap(" + argStrs[0] + ").length - 1]";
    }
    if (name == "cm_array_equal" && argStrs.size() >= 2) {
        return "__cm_deep_equal(" + argStrs[0] + ", " + argStrs[1] + ")";
    }
    if (name == "cm_slice_equal" && argStrs.size() >= 2) {
        return "__cm_deep_equal(" + argStrs[0] + ", " + argStrs[1] + ")";
    }
    if ((name == "__builtin_array_find" || name == "__builtin_array_find_i32" ||
         name == "__builtin_array_find_i64") &&
        argStrs.size() >= 3) {
        return "(__cm_unwrap(" + argStrs[0] + ").find(" + argStrs[2] + ") ?? 0)";
    }
    if ((name == "__builtin_array_sort" || name == "__builtin_array_sort_i32" ||
         name == "__builtin_array_sort_i64") &&
        argStrs.size() >= 2) {
        return "[...__cm_unwrap(" + argStrs[0] + ")].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0))";
    }
    if ((name == "__builtin_array_map" || name == "__builtin_array_map_i32" ||
         name == "__builtin_array_map_i64") &&
        argStrs.size() >= 3) {
        return argStrs[0] + ".map(" + argStrs[2] + ")";
    }
    if ((name == "__builtin_array_filter" || name == "__builtin_array_filter_i32" ||
         name == "__builtin_array_filter_i64") &&
        argStrs.size() >= 3) {
        return argStrs[0] + ".filter(" + argStrs[2] + ")";
    }
    if (name == "cm_array_to_slice" && argStrs.size() >= 3) {
        return "[...__cm_unwrap(" + argStrs[0] + ")]";
    }
    if (name == "cm_slice_to_array" && argStrs.size() >= 1) {
        return "[...__cm_unwrap(" + argStrs[0] + ")]";
    }
    if (name == "cm_slice_new" && argStrs.size() >= 2) {
        return "[]";
    }
    if (name == "__print__" && argStrs.size() >= 1) {
        return "process.stdout.write(String(" + argStrs[0] + "))";
    }

    // 未対応名（空文字列は「どの分岐にも一致しなかった」の印。全一致分岐は必ず非空文字列を返す）
    return "";
}

// 組み込み関数呼び出しをJSコードに変換
std::string emitBuiltinCall(const std::string& name, const std::vector<std::string>& argStrs) {
    std::string js = emitBuiltinCallExact(name, argStrs);
    if (!js.empty()) {
        return js;
    }
    // exact一致に外れた幅サフィックス付き新名は、正準名候補（_i32置換→基底名）で既存分岐へ落とす
    for (const std::string& candidate : widthNormalizedCandidates(name)) {
        js = emitBuiltinCallExact(candidate, argStrs);
        if (!js.empty()) {
            return js;
        }
    }
    // 不明な組み込み関数
    return "/* unknown builtin: " + name + " */ undefined";
}

}  // namespace cm::codegen::js
