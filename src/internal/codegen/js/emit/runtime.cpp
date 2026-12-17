// JSランタイムヘルパーの実装
#include "internal/codegen/js/emit/runtime.hpp"

#include <string>
#include <unordered_set>

namespace cm::codegen::js {

// ランタイムヘルパーコードを出力
void emitRuntime(JSEmitter& emitter, const std::unordered_set<std::string>& used_helpers) {
    auto needs = [&](const char* name) { return used_helpers.count(name) > 0; };
    bool need_format = needs("__cm_format") || needs("__cm_format_string");

    emitter.emitLine("// Cm Runtime Helpers");

    // 64ビット整数のBigInt正規化（H5）: BigIntはそのまま、Numberは切り捨ててBigInt化。
    // len()等のNumber戻り値と64bit演算の混在をTypeErrorなしで吸収する（冪等）
    if (needs("__cm_big")) {
        emitter.emitLine("function __cm_big(v) {");
        emitter.increaseIndent();
        emitter.emitLine("return typeof v === \"bigint\" ? v : BigInt(Math.trunc(v));");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // BigInt透過のtrunc（H5）: BigIntはそのまま、Numberは小数切り捨て
    if (needs("__cm_trunc")) {
        emitter.emitLine("function __cm_trunc(v) {");
        emitter.increaseIndent();
        emitter.emitLine("return typeof v === \"bigint\" ? v : Math.trunc(v);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // ボックス化された値を展開
    if (needs("__cm_unwrap")) {
        emitter.emitLine("function __cm_unwrap(val) {");
        emitter.increaseIndent();
        emitter.emitLine("if (val && val.__boxed) return val[0];");
        emitter.emitLine("return val;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // ポインタ等値比較ヘルパー（null/undefinedを許容し、fat pointerは__arr+__idx、それ以外は参照同一性で比較する）
    // fat pointer先への書き込み。fat pointerなら指し先へ、構造体直接参照ならObject.assignで各フィールドを更新する（TS上は (p: any, v: any)）
    if (needs("__cm_deref_set")) {
        emitter.emitLine("function __cm_deref_set(p, v) {");
        emitter.increaseIndent();
        emitter.emitLine(
            "if (p && p.__arr !== undefined) { p.__arr[p.__idx] = v; } else { Object.assign(p, v); "
            "}");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // 範囲外格納の吸収: 範囲内は実要素を指すfat pointer、範囲外は使い捨て配列を指し実スライスを疎成長させない（TS上は (arr: any[], idx: any, mk?: () => any)）。
    // 使い捨て配列にはゼロ値の代替要素を置き、構造体要素のメンバ格納（__cm_deref(p).x = v）も例外なく捨てられるようにする
    if (needs("__cm_slice_store_ptr")) {
        emitter.emitLine("function __cm_slice_store_ptr(arr, idx, mk) {");
        emitter.increaseIndent();
        emitter.emitLine("const i = Number(idx);");
        emitter.emitLine(
            "return (arr && i >= 0 && i < arr.length) ? {__arr: arr, __idx: i} : {__arr: [mk ? "
            "mk() : undefined], __idx: 0};");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // 範囲外読みのゼロ値供給: 範囲内は実要素を指すfat pointer、範囲外・負添字は呼び出しごとに作るゼロ値の要素を指す（TS上は (arr: any[], idx: any, mk: () => any)）。
    // ネイティブのcm_slice_elem_ptr_for_loadと同じく、構造体・ユニオン・固定長配列要素の範囲外読みを例外ではなくゼロ値にする
    if (needs("__cm_slice_load_ptr")) {
        emitter.emitLine("function __cm_slice_load_ptr(arr, idx, mk) {");
        emitter.increaseIndent();
        emitter.emitLine("const i = Number(idx);");
        emitter.emitLine(
            "return (arr && i >= 0 && i < arr.length) ? {__arr: arr, __idx: i} : {__arr: [mk()], "
            "__idx: 0};");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // fat pointer（{__arr, __idx}）の間接参照。生値・構造体直接参照はそのまま返す（TS上は (p: any) => any）
    if (needs("__cm_deref")) {
        emitter.emitLine("function __cm_deref(p) {");
        emitter.increaseIndent();
        emitter.emitLine("return (p && p.__arr !== undefined) ? p.__arr[p.__idx] : p;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    if (needs("__cm_ptr_eq")) {
        emitter.emitLine("function __cm_ptr_eq(a, b) {");
        emitter.increaseIndent();
        emitter.emitLine("if (a == null || b == null || a === 0 || b === 0) {");
        emitter.increaseIndent();
        emitter.emitLine("return (a == null || a === 0) && (b == null || b === 0);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine(
            "if (a.__arr !== undefined && b.__arr !== undefined) { return a.__arr === b.__arr && "
            "a.__idx === b.__idx; }");
        emitter.emitLine("return a === b;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // 文字列のコードポイント順比較（a<b: -1, a==b: 0, a>b: 1）。
    // JSの素の<はUTF-16コード単位順で、非BMP文字（サロゲートペア）の順序が
    // LLVM系ランタイムのUTF-8バイト順（=コードポイント順）と食い違うため、コードポイント単位で比較する
    if (needs("__cm_str_cmp")) {
        emitter.emitLine("function __cm_str_cmp(a, b) {");
        emitter.increaseIndent();
        emitter.emitLine("let i = 0, j = 0;");
        emitter.emitLine("while (i < a.length && j < b.length) {");
        emitter.increaseIndent();
        emitter.emitLine("const ca = a.codePointAt(i), cb = b.codePointAt(j);");
        emitter.emitLine("if (ca !== cb) { return ca < cb ? -1 : 1; }");
        emitter.emitLine("i += ca > 0xFFFF ? 2 : 1;");
        emitter.emitLine("j += cb > 0xFFFF ? 2 : 1;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine("if (i < a.length) { return 1; }");
        emitter.emitLine("if (j < b.length) { return -1; }");
        emitter.emitLine("return 0;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // ポインタ演算ヘルパー。
    // 変位はNumberへ揃える（long・ulong・isize・usizeの値はBigIntで、そのまま__idxへ足すとNumberとの混在でTypeErrorになる）
    if (needs("__cm_ptr_add")) {
        emitter.emitLine("function __cm_ptr_add(p, n) {");
        emitter.increaseIndent();
        emitter.emitLine("return {__arr: p.__arr, __idx: p.__idx + Number(n)};");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    if (needs("__cm_ptr_sub")) {
        emitter.emitLine("function __cm_ptr_sub(p, n) {");
        emitter.increaseIndent();
        emitter.emitLine("return {__arr: p.__arr, __idx: p.__idx - Number(n)};");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // 配列スライス
    if (needs("__cm_slice")) {
        emitter.emitLine("function __cm_slice(arr, start, end) {");
        emitter.increaseIndent();
        emitter.emitLine("if (start < 0) start = arr.length + start;");
        emitter.emitLine("if (end === undefined) end = arr.length;");
        emitter.emitLine("else if (end < 0) end = arr.length + end;");
        emitter.emitLine("return arr.slice(start, end);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // 動的スライスの部分スライス（a[x:y]）はネイティブランタイムのcm_slice_subsliceと同じ意味論にする
    // 素のArray.prototype.sliceは負の終端を末尾からの相対位置と解釈し、long由来のBigInt添字ではTypeErrorになるため直結しない
    // 負の開始は末尾からの位置（0で下限クランプ）、負の終端は len + end + 1（終端省略時にHIRが渡す-1は末尾まで）とし、終端は長さで上限クランプして空範囲は空配列を返す
    if (needs("__cm_slice_subslice")) {
        emitter.emitLine("function __cm_slice_subslice(arr, start, end) {");
        emitter.increaseIndent();
        emitter.emitLine("if (!arr) return [];");
        emitter.emitLine("const len = arr.length;");
        emitter.emitLine("start = Number(start);");
        emitter.emitLine("end = Number(end);");
        emitter.emitLine("if (start < 0) start = len + start;");
        emitter.emitLine("if (start < 0) start = 0;");
        emitter.emitLine("if (end < 0) end = len + end + 1;");
        emitter.emitLine("if (end > len) end = len;");
        emitter.emitLine("if (start >= end || start >= len) return [];");
        emitter.emitLine("return arr.slice(start, end);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // スライス要素の削除（delete）はネイティブランタイムのcm_slice_deleteと同じく範囲外・負添字を無害なno-opにする
    // 素のspliceは負添字で末尾要素を消し、long由来のBigInt添字ではTypeErrorになるため直結しない
    if (needs("__cm_slice_delete")) {
        emitter.emitLine("function __cm_slice_delete(arr, idx) {");
        emitter.increaseIndent();
        emitter.emitLine("const i = Number(idx);");
        emitter.emitLine("if (arr && i >= 0 && i < arr.length) arr.splice(i, 1);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // 文字列スライス
    if (needs("__cm_str_slice")) {
        emitter.emitLine("function __cm_str_slice(str, start, end) {");
        emitter.increaseIndent();
        // H5: BigInt添字（long由来）をNumberへ正規化
        emitter.emitLine("start = Number(start);");
        emitter.emitLine("if (end !== undefined && end !== null) end = Number(end);");
        // 添字はコードポイント単位（H9第3段。スプレッドでサロゲートペアを1要素に分解）
        emitter.emitLine("const cps = [...str];");
        emitter.emitLine("const len = cps.length;");
        emitter.emitLine("if (start < 0) start = len + start;");
        emitter.emitLine("if (start < 0) start = 0;");
        emitter.emitLine("if (end === undefined || end === null) end = len;");
        emitter.emitLine("else if (end < 0) end = len + end + 1;");
        emitter.emitLine("if (end < 0) end = 0;");
        emitter.emitLine("if (start > len) start = len;");
        emitter.emitLine("if (end > len) end = len;");
        emitter.emitLine("if (start > end) return '';");
        emitter.emitLine("return cps.slice(start, end).join(\"\");");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // 文字列のUTF-8バイト長（StringBuilderのlen()が使う）
    // JSのStringはUTF-16なので、コード単位を走査してUTF-8で符号化したときの長さを合計する
    // サロゲートペアは4バイト、孤立サロゲートはTextEncoderと同じくU+FFFDの3バイトとして数え、byte_len()のTextEncoder計数と常に一致させる
    // TextEncoderは呼び出しごとにバイト列を確保し、DOM型を含まないlib（--lib es2020等）でのTS型検査では未宣言にもなるため使わない
    if (needs("__cm_utf8_len")) {
        emitter.emitLine("function __cm_utf8_len(s) {");
        emitter.increaseIndent();
        emitter.emitLine("let n = 0;");
        emitter.emitLine("for (let i = 0; i < s.length; i++) {");
        emitter.increaseIndent();
        emitter.emitLine("const c = s.charCodeAt(i);");
        emitter.emitLine("if (c < 0x80) n += 1;");
        emitter.emitLine("else if (c < 0x800) n += 2;");
        // 上位サロゲートの直後に下位サロゲートが続くときだけペアとして4バイトで数え、下位側を読み飛ばす
        emitter.emitLine(
            "else if ((c & 0xFC00) === 0xD800 && i + 1 < s.length && "
            "(s.charCodeAt(i + 1) & 0xFC00) === 0xDC00) { n += 4; i++; }");
        emitter.emitLine("else n += 3;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine("return n;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // 深い比較
    if (needs("__cm_deep_equal")) {
        emitter.emitLine("function __cm_deep_equal(a, b) {");
        emitter.increaseIndent();
        emitter.emitLine("if (a === b) return true;");
        emitter.emitLine("if (a === null || b === null) return false;");
        emitter.emitLine("if (typeof a !== 'object' || typeof b !== 'object') return false;");
        emitter.emitLine("if (Array.isArray(a)) {");
        emitter.increaseIndent();
        emitter.emitLine("if (!Array.isArray(b) || a.length !== b.length) return false;");
        emitter.emitLine("for (let i = 0; i < a.length; i++) {");
        emitter.increaseIndent();
        emitter.emitLine("if (!__cm_deep_equal(a[i], b[i])) return false;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine("return true;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine("// struct comparison");
        emitter.emitLine("const keysA = Object.keys(a);");
        emitter.emitLine("const keysB = Object.keys(b);");
        emitter.emitLine("if (keysA.length !== keysB.length) return false;");
        emitter.emitLine("for (const key of keysA) {");
        emitter.increaseIndent();
        emitter.emitLine(
            "if (!keysB.includes(key) || !__cm_deep_equal(a[key], b[key])) return false;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine("return true;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // 配列初期化
    if (needs("__cm_array_init")) {
        emitter.emitLine("function __cm_array_init(size, defaultVal) {");
        emitter.increaseIndent();
        emitter.emitLine(
            "return Array(size).fill(typeof defaultVal === 'object' ? null : defaultVal);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // 構造体の深いコピー
    if (needs("__cm_clone")) {
        emitter.emitLine("function __cm_clone(obj) {");
        emitter.increaseIndent();
        emitter.emitLine("if (obj === null || typeof obj !== 'object') return obj;");
        emitter.emitLine("if (Array.isArray(obj)) return obj.map(__cm_clone);");
        emitter.emitLine("const result = {};");
        emitter.emitLine("for (const key in obj) result[key] = __cm_clone(obj[key]);");
        emitter.emitLine("return result;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // インターフェース値（{data, vtable}のfatオブジェクト）の浅いコピー: dataは共有し、外側は別実体にする。
    // 外側を共有しないのは、__cm_deref_setのObject.assignによるfatオブジェクトの書き換えを他のコピーへ漏らさないため
    if (needs("__cm_iface_copy")) {
        emitter.emitLine("function __cm_iface_copy(v) {");
        emitter.increaseIndent();
        emitter.emitLine("if (v === null || typeof v !== 'object') return v;");
        emitter.emitLine("return { data: v.data, vtable: v.vtable };");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // float（f32）整形: 32bit精度へ丸めたうえで、fround往復が一致する最短桁のtoPrecision表現を選ぶ。
    // nativeランタイムのfloat最短round-trip表示（0.1f→0.1・1/3→0.33333334）と一致させる
    if (needs("__cm_fmt_float")) {
        emitter.emitLine("function __cm_fmt_float(v) {");
        emitter.increaseIndent();
        emitter.emitLine("if (v === Infinity) return \"inf\";");
        emitter.emitLine("if (v === -Infinity) return \"-inf\";");
        emitter.emitLine("if (v !== v) return \"nan\";");
        emitter.emitLine("const f = Math.fround(v);");
        emitter.emitLine("for (let p = 1; p <= 9; p++) {");
        emitter.increaseIndent();
        emitter.emitLine("const s = f.toPrecision(p);");
        emitter.emitLine("if (Math.fround(Number(s)) === f) return __cm_fmt_double(Number(s));");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine("return __cm_fmt_double(f);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // double整形（非有限値・-0の表記をnativeランタイムと一致させる: inf/-inf/nan/0）
    if (needs("__cm_fmt_double")) {
        emitter.emitLine("function __cm_fmt_double(v) {");
        emitter.increaseIndent();
        emitter.emitLine("if (v === Infinity) return \"inf\";");
        emitter.emitLine("if (v === -Infinity) return \"-inf\";");
        emitter.emitLine("if (v !== v) return \"nan\";");
        emitter.emitLine("return String(v);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // フォーマット関数（書式指定子の解釈はnative/wasmの共通コア common/runtime/format/spec.inc と同一規則）
    if (need_format) {
        // doubleを正確な仮数×2の冪（m×2^e）へ分解する
        emitter.emitLine("function __cm_fmt_bits(v) {");
        emitter.increaseIndent();
        emitter.emitLine("const dv = new DataView(new ArrayBuffer(8));");
        emitter.emitLine("dv.setFloat64(0, v);");
        emitter.emitLine("const hi = dv.getUint32(0);");
        emitter.emitLine("const be = (hi >>> 20) & 0x7ff;");
        emitter.emitLine("let m = (BigInt(hi & 0xfffff) << 32n) | BigInt(dv.getUint32(4));");
        emitter.emitLine("let e = -1074;");
        emitter.emitLine("if (be !== 0) { m = m | (1n << 52n); e = be - 1075; }");
        emitter.emitLine("return { m: m, e: e };");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
        // 有理数num/den（BigInt）を半偶数丸めした整数を返す（TypeScript出力でも型が通るようBigIntで包む）
        emitter.emitLine("function __cm_fmt_round(num, den) {");
        emitter.increaseIndent();
        emitter.emitLine("let q = BigInt(num / den);");
        emitter.emitLine("const r2 = BigInt(num % den) * 2n;");
        emitter.emitLine("if (r2 > den || (r2 === den && (q & 1n) === 1n)) q += 1n;");
        emitter.emitLine("return q;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
        // 小数点以下n桁の固定表記（printfの%.nfと同じ正確な半偶数丸め）。
        // toFixedは丁度半分を切り上げ、100桁超で例外、1e21以上で指数表記になるため使わない
        emitter.emitLine("function __cm_fmt_fixed(v, n) {");
        emitter.increaseIndent();
        emitter.emitLine("if (n > 330) n = 330;");
        emitter.emitLine("if (v !== v) return 'nan';");
        emitter.emitLine("if (v === Infinity) return 'inf';");
        emitter.emitLine("if (v === -Infinity) return '-inf';");
        emitter.emitLine("const neg = v < 0;");
        emitter.emitLine("const p = __cm_fmt_bits(neg ? -v : v);");
        emitter.emitLine("let num = p.m * 10n ** BigInt(n);");
        emitter.emitLine("let den = 1n;");
        emitter.emitLine("if (p.e >= 0) num = num << BigInt(p.e); else den = den << BigInt(-p.e);");
        emitter.emitLine("let s = __cm_fmt_round(num, den).toString();");
        emitter.emitLine("if (n > 0) {");
        emitter.increaseIndent();
        emitter.emitLine("if (s.length <= n) s = '0'.repeat(n - s.length + 1) + s;");
        emitter.emitLine("s = s.slice(0, s.length - n) + '.' + s.slice(s.length - n);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine("return (neg ? '-' : '') + s;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
        // 仮数部の小数n桁の指数表記（printfの%.neと同じ正確な半偶数丸め。指数は最低2桁）
        emitter.emitLine("function __cm_fmt_exp(v, n, upper) {");
        emitter.increaseIndent();
        emitter.emitLine("if (n > 60) n = 60;");
        emitter.emitLine("if (v !== v) return 'nan';");
        emitter.emitLine("if (v === Infinity) return 'inf';");
        emitter.emitLine("if (v === -Infinity) return '-inf';");
        emitter.emitLine("const neg = v < 0;");
        emitter.emitLine("if (neg) v = -v;");
        emitter.emitLine("let digits = '0'.repeat(n + 1);");
        emitter.emitLine("let ex = 0;");
        emitter.emitLine("if (v !== 0) {");
        emitter.increaseIndent();
        emitter.emitLine("const p = __cm_fmt_bits(v);");
        emitter.emitLine("const scaled = (k) => {");
        emitter.increaseIndent();
        emitter.emitLine("let num = p.m;");
        emitter.emitLine("let den = 1n;");
        emitter.emitLine("if (p.e >= 0) num = num << BigInt(p.e); else den = den << BigInt(-p.e);");
        emitter.emitLine(
            "if (k >= 0) num = num * 10n ** BigInt(k); else den = den * 10n ** BigInt(-k);");
        emitter.emitLine("return { num: num, den: den };");
        emitter.decreaseIndent();
        emitter.emitLine("};");
        // 10^ex <= v < 10^(ex+1) となる先頭桁の指数を正確に求める
        emitter.emitLine("ex = Math.floor(Math.log10(v));");
        emitter.emitLine("let r = scaled(-ex);");
        emitter.emitLine("while (r.num < r.den) { ex--; r = scaled(-ex); }");
        emitter.emitLine("r = scaled(-ex - 1);");
        emitter.emitLine("while (r.num >= r.den) { ex++; r = scaled(-ex - 1); }");
        emitter.emitLine("r = scaled(n - ex);");
        emitter.emitLine("digits = __cm_fmt_round(r.num, r.den).toString();");
        emitter.emitLine("if (digits.length > n + 1) { ex++; digits = digits.slice(0, n + 1); }");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine("const ae = Math.abs(ex);");
        emitter.emitLine(
            "return (neg ? '-' : '') + digits[0] + (n > 0 ? '.' + digits.slice(1) : '') + (upper "
            "? 'E' : 'e') + (ex < 0 ? '-' : '+') + (ae < 10 ? '0' : '') + ae;");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();

        emitter.emitLine("function __cm_format(val, spec) {");
        emitter.increaseIndent();
        // float/double引数は{__f32: v}/{__f64: v}でタグ付けされて届く（整数値のdoubleにも精度・指数指定を適用するため型で区別する）
        emitter.emitLine("let kind = 'text';");
        emitter.emitLine(
            "if (val !== null && typeof val === 'object' && val.__f32 !== undefined) { kind = "
            "'f32'; val = val.__f32; }");
        emitter.emitLine(
            "else if (val !== null && typeof val === 'object' && val.__f64 !== undefined) { kind "
            "= 'f64'; val = val.__f64; }");
        emitter.emitLine("else if (typeof val === 'bigint') kind = 'int';");
        emitter.emitLine(
            "else if (typeof val === 'number') kind = Number.isInteger(val) ? 'int' : 'f64';");
        // 書式指定子の正準文法 [[fill]align][0][width][.precision][type]。
        // 型に適用できない部分は無視し、文法に合わない指定子は全体を無視して既定表示にする
        emitter.emitLine(
            "const m = /^(?:(.)?([<>^]))?(0(?=\\d))?(\\d*)(?:\\.(\\d+))?([xXboeEcf]?)$/su.exec("
            "spec || '');");
        emitter.emitLine("const type = m ? m[6] : '';");
        emitter.emitLine(
            "const prec = (m && m[5] !== undefined) ? Math.min(Number(m[5]), 1048576) : -1;");
        emitter.emitLine("let s;");
        emitter.emitLine("if (kind === 'int') {");
        emitter.increaseIndent();
        // 基数指定は型幅の2の補数で表記する（bigint=64bit、number=32bit。nativeと一致させる）
        emitter.emitLine(
            "const r = (typeof val === 'bigint') ? BigInt.asUintN(64, val) : (val >>> 0);");
        emitter.emitLine("if (type === 'x') s = r.toString(16);");
        emitter.emitLine("else if (type === 'X') s = r.toString(16).toUpperCase();");
        emitter.emitLine("else if (type === 'b') s = r.toString(2);");
        emitter.emitLine("else if (type === 'o') s = r.toString(8);");
        emitter.emitLine("else if (type === 'c') {");
        emitter.increaseIndent();
        // :cは文字コードをUnicodeの1文字へ変換する（範囲外・サロゲートはU+FFFD）
        emitter.emitLine("const cp = Number(val);");
        emitter.emitLine(
            "s = (cp >= 0 && cp <= 0x10ffff && !(cp >= 0xd800 && cp <= 0xdfff)) ? "
            "String.fromCodePoint(cp) : '\\ufffd';");
        emitter.decreaseIndent();
        emitter.emitLine("} else s = String(val);");
        emitter.decreaseIndent();
        emitter.emitLine("} else if (kind === 'f32' || kind === 'f64') {");
        emitter.increaseIndent();
        emitter.emitLine(
            "if (type === 'e' || type === 'E') s = __cm_fmt_exp(val, prec < 0 ? 6 : prec, type "
            "=== 'E');");
        emitter.emitLine("else if (prec >= 0) s = __cm_fmt_fixed(val, prec);");
        emitter.emitLine("else s = (kind === 'f32') ? __cm_fmt_float(val) : __cm_fmt_double(val);");
        emitter.decreaseIndent();
        emitter.emitLine("} else {");
        emitter.increaseIndent();
        emitter.emitLine("s = String(val);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine("if (!m || !m[4]) return s;");
        // 幅・整列・フィル（幅はコードポイント数）。
        // 数値は既定右詰めで0フラグが符号を保つゼロ埋めになり、文字列・char・boolは既定左詰めで0フラグを無視する
        emitter.emitLine("const width = Math.min(Number(m[4]), 1048576);");
        emitter.emitLine("const count = [...s].length;");
        emitter.emitLine("if (width <= count) return s;");
        emitter.emitLine("const numeric = kind !== 'text';");
        emitter.emitLine("let fill = (m[1] !== undefined) ? m[1] : ' ';");
        emitter.emitLine("let align = m[2] || '';");
        emitter.emitLine("if (numeric && m[3]) { fill = '0'; if (!align) align = '>'; }");
        emitter.emitLine("if (!align) align = numeric ? '>' : '<';");
        emitter.emitLine("const pad = width - count;");
        emitter.emitLine(
            "const left = (align === '<') ? 0 : ((align === '^') ? Math.floor(pad / 2) : pad);");
        emitter.emitLine(
            "const sign = (numeric && align === '>' && fill === '0' && s[0] === '-') ? 1 : 0;");
        emitter.emitLine(
            "return (sign ? '-' : '') + fill.repeat(left) + s.slice(sign) + fill.repeat(pad - "
            "left);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // フォーマット文字列関数
    if (needs("__cm_format_string")) {
        emitter.emitLine("function __cm_format_string(format, values) {");
        emitter.increaseIndent();
        emitter.emitLine("let idx = 0;");
        // {{/}}のエスケープ解除とプレースホルダ置換を1回の走査で行い、挿入した値に含まれる波括弧は縮約しない
        emitter.emitLine("return format.replace(/\\{\\{|\\}\\}|\\{[^}]*\\}/g, (match) => {");
        emitter.increaseIndent();
        emitter.emitLine("if (match === '{{') return '{';");
        emitter.emitLine("if (match === '}}') return '}';");
        emitter.emitLine(
            "// 値が尽きたプレースホルダはリテラル保持する（R20: パース不能な内容の位置ずれで"
            "後続まで巻き込みundefined置換するデータ破壊をやめ、native/jitの安全側と揃える）");
        emitter.emitLine("if (idx >= values.length) return match;");
        emitter.emitLine("const inner = match.slice(1, -1);");
        emitter.emitLine("const colonIdx = inner.indexOf(':');");
        emitter.emitLine(
            "return __cm_format(values[idx++], colonIdx >= 0 ? inner.slice(colonIdx + 1) : '');");
        emitter.decreaseIndent();
        emitter.emitLine("});");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }

    // 文字列連結ヘルパー
    if (needs("__cm_str_concat")) {
        emitter.emitLine("function __cm_str_concat(a, b) {");
        emitter.increaseIndent();
        emitter.emitLine("return String(a) + String(b);");
        emitter.decreaseIndent();
        emitter.emitLine("}");
        emitter.emitLine();
    }
}

// Webランタイム出力
void emitWebRuntime(JSEmitter& emitter) {
    emitter.emitLine("// Cm Web Runtime");
    emitter.emitLine("(function() {");
    emitter.increaseIndent();
    emitter.emitLine("if (typeof globalThis === \"undefined\") return;");
    emitter.emitLine("const root = globalThis.cm || (globalThis.cm = {});");
    emitter.emitLine("const web = root.web || (root.web = {});");
    emitter.emitLine("const set = web.set || (web.set = {});");
    emitter.emitLine("const append = web.append || (web.append = {});");
    emitter.emitLine("const get = web.get || (web.get = {});");
    emitter.emitLine("function ensureRoot() {");
    emitter.increaseIndent();
    emitter.emitLine("if (typeof document === \"undefined\") return null;");
    emitter.emitLine("let el = document.getElementById(\"cm-root\");");
    emitter.emitLine("if (!el) el = document.body || document.documentElement;");
    emitter.emitLine("return el;");
    emitter.decreaseIndent();
    emitter.emitLine("}");
    emitter.emitLine("function ensureStyle() {");
    emitter.increaseIndent();
    emitter.emitLine("if (typeof document === \"undefined\") return null;");
    emitter.emitLine("let style = document.getElementById(\"cm-style\");");
    emitter.emitLine("if (!style) {");
    emitter.increaseIndent();
    emitter.emitLine("style = document.createElement(\"style\");");
    emitter.emitLine("style.id = \"cm-style\";");
    emitter.emitLine("(document.head || document.documentElement).appendChild(style);");
    emitter.decreaseIndent();
    emitter.emitLine("}");
    emitter.emitLine("return style;");
    emitter.decreaseIndent();
    emitter.emitLine("}");
    emitter.emitLine("set.html = set.html || function(html) {");
    emitter.increaseIndent();
    emitter.emitLine("const el = ensureRoot();");
    emitter.emitLine("if (!el) return;");
    emitter.emitLine("el.innerHTML = html;");
    emitter.decreaseIndent();
    emitter.emitLine("};");
    emitter.emitLine("append.html = append.html || function(html) {");
    emitter.increaseIndent();
    emitter.emitLine("const el = ensureRoot();");
    emitter.emitLine("if (!el) return;");
    emitter.emitLine("el.insertAdjacentHTML(\"beforeend\", html);");
    emitter.decreaseIndent();
    emitter.emitLine("};");
    emitter.emitLine("set.css = set.css || function(css) {");
    emitter.increaseIndent();
    emitter.emitLine("const style = ensureStyle();");
    emitter.emitLine("if (!style) return;");
    emitter.emitLine("style.textContent = css;");
    emitter.decreaseIndent();
    emitter.emitLine("};");
    emitter.emitLine("append.css = append.css || function(css) {");
    emitter.increaseIndent();
    emitter.emitLine("const style = ensureStyle();");
    emitter.emitLine("if (!style) return;");
    emitter.emitLine("style.textContent += css;");
    emitter.decreaseIndent();
    emitter.emitLine("};");
    emitter.emitLine("get.html = get.html || function() {");
    emitter.increaseIndent();
    emitter.emitLine("const el = ensureRoot();");
    emitter.emitLine("return el ? el.innerHTML : \"\";");
    emitter.decreaseIndent();
    emitter.emitLine("};");
    emitter.emitLine("get.css = get.css || function() {");
    emitter.increaseIndent();
    emitter.emitLine("const style = ensureStyle();");
    emitter.emitLine("return style ? style.textContent : \"\";");
    emitter.decreaseIndent();
    emitter.emitLine("};");
    emitter.emitLine("set.title = set.title || function(title) {");
    emitter.increaseIndent();
    emitter.emitLine("if (typeof document !== \"undefined\") document.title = title;");
    emitter.decreaseIndent();
    emitter.emitLine("};");
    emitter.emitLine("web.on = web.on || function(event, selectorOrCallback, callback) {");
    emitter.increaseIndent();
    emitter.emitLine("if (typeof document === \"undefined\") return;");
    emitter.emitLine("if (typeof selectorOrCallback === \"function\") {");
    emitter.increaseIndent();
    emitter.emitLine("document.addEventListener(event, selectorOrCallback);");
    emitter.decreaseIndent();
    emitter.emitLine("} else {");
    emitter.increaseIndent();
    emitter.emitLine("document.addEventListener(event, function(e) {");
    emitter.increaseIndent();
    emitter.emitLine("if (e.target && e.target.matches(selectorOrCallback)) callback(e);");
    emitter.decreaseIndent();
    emitter.emitLine("});");
    emitter.decreaseIndent();
    emitter.emitLine("}");
    emitter.decreaseIndent();
    emitter.emitLine("};");
    emitter.emitLine("web.query = web.query || function(selector) {");
    emitter.increaseIndent();
    emitter.emitLine("if (typeof document === \"undefined\") return null;");
    emitter.emitLine("return document.querySelector(selector);");
    emitter.decreaseIndent();
    emitter.emitLine("};");
    emitter.emitLine("web.queryAll = web.queryAll || function(selector) {");
    emitter.increaseIndent();
    emitter.emitLine("if (typeof document === \"undefined\") return [];");
    emitter.emitLine("return Array.from(document.querySelectorAll(selector));");
    emitter.decreaseIndent();
    emitter.emitLine("};");
    emitter.decreaseIndent();
    emitter.emitLine("})();");
    emitter.emitLine();
}

}  // namespace cm::codegen::js
