// Cm Language Runtime - Print Functions (LLVM Backend)
// Platform-specific output implementations

// ヘッダ付き文字列対応の解放（format.c実装。H9第4段）
extern void cm_string_free(char* str);

#include "../../../common/runtime/alloc.h"
#include "../../../common/runtime/platform.h"
#include <stdint.h>

#ifndef CM_NO_STD
#include <stdio.h>
#endif

#include "../../../common/runtime/common.h"

// Forward declarations
size_t cm_string_byte_len(const char* s);
char* cm_format_int(int value);
char* cm_format_uint(unsigned int value);
char* cm_format_long(long long value);
char* cm_format_ulong(unsigned long long value);
char* cm_format_double(double value);
char* cm_format_float(float value);

// 内部ヘルパー: 文字列を標準出力に書き込む
static inline void cm_print_str(const char* str) {
    if (!str) return;
#ifdef CM_NO_STD
    // no_std: 出力は無効化（将来的にカスタムコールバックを実装可能）
    (void)str;
#else
    // ヘッダのバイト長で書き出す（埋め込みNULを含む文字列も全バイトを出力する）
    cm_write_stdout(str, cm_string_byte_len(str));
#endif
}

// ============================================================
// String Output
// ============================================================
void cm_print_string(const char* str) {
#ifdef CM_NO_STD
    (void)str;
#else
    if (str) {
        cm_print_str(str);
    }
#endif
}

// {{/}}のエスケープは文字列リテラル（書式文字列）の字句機能で、補間の整形段階で解決済みのため、ここでは値をそのまま出力する
// （実行時データの波括弧まで縮約するとprintやjsと出力が分裂する）
void cm_println_string(const char* str) {
#ifdef CM_NO_STD
    (void)str;
#else
    if (str) {
        cm_print_str(str);
    }
    cm_write_stdout("\n", 1);
#endif
}

// ============================================================
// 標準エラー出力（eprint/eprintln）
// ============================================================
// 引数の文字列値をそのまま書き出す（補間・波括弧のエスケープは呼び出し側の文字列値の生成時に処理済み）
void cm_eprint_string(const char* str) {
#ifdef CM_NO_STD
    (void)str;
#else
    if (str) {
        size_t len = 0;
        const char* p = str;
        while (*p++) len++;
        cm_write_stderr(str, len);
    }
#endif
}

void cm_eprintln_string(const char* str) {
#ifdef CM_NO_STD
    (void)str;
#else
    cm_eprint_string(str);
    cm_write_stderr("\n", 1);
#endif
}

// ============================================================
// Integer Output
// ============================================================
void cm_print_int(int value) {
#ifdef CM_NO_STD
    (void)value;
#else
    char* str = cm_format_int(value);
    if (str) {
        cm_print_str(str);
        cm_string_free((char*)str);
    }
#endif
}

void cm_println_int(int value) {
#ifdef CM_NO_STD
    (void)value;
#else
    char* str = cm_format_int(value);
    if (str) {
        cm_print_str(str);
        cm_write_stdout("\n", 1);
        cm_string_free((char*)str);
    }
#endif
}

void cm_print_uint(unsigned int value) {
#ifdef CM_NO_STD
    (void)value;
#else
    char* str = cm_format_uint(value);
    if (str) {
        cm_print_str(str);
        cm_string_free((char*)str);
    }
#endif
}

void cm_println_uint(unsigned int value) {
#ifdef CM_NO_STD
    (void)value;
#else
    char* str = cm_format_uint(value);
    if (str) {
        cm_print_str(str);
        cm_write_stdout("\n", 1);
        cm_string_free((char*)str);
    }
#endif
}

void cm_print_long(int64_t value) {
#ifdef CM_NO_STD
    (void)value;
#else
    char* str = cm_format_long((long long)value);
    if (str) {
        cm_print_str(str);
        cm_string_free((char*)str);
    }
#endif
}

void cm_println_long(int64_t value) {
#ifdef CM_NO_STD
    (void)value;
#else
    char* str = cm_format_long((long long)value);
    if (str) {
        cm_print_str(str);
        cm_write_stdout("\n", 1);
        cm_string_free((char*)str);
    }
#endif
}

void cm_print_ulong(uint64_t value) {
#ifdef CM_NO_STD
    (void)value;
#else
    char* str = cm_format_ulong((unsigned long long)value);
    if (str) {
        cm_print_str(str);
        cm_string_free((char*)str);
    }
#endif
}

void cm_println_ulong(uint64_t value) {
#ifdef CM_NO_STD
    (void)value;
#else
    char* str = cm_format_ulong((unsigned long long)value);
    if (str) {
        cm_print_str(str);
        cm_write_stdout("\n", 1);
        cm_string_free((char*)str);
    }
#endif
}

// ============================================================
// Floating Point Output
// ============================================================
void cm_print_double(double value) {
#ifdef CM_NO_STD
    (void)value;
#else
    char* str = cm_format_double(value);
    if (str) {
        cm_print_str(str);
        cm_string_free((char*)str);
    }
#endif
}

void cm_println_double(double value) {
#ifdef CM_NO_STD
    (void)value;
#else
    char* str = cm_format_double(value);
    if (str) {
        cm_print_str(str);
        cm_write_stdout("\n", 1);
        cm_string_free((char*)str);
    }
#endif
}

void cm_print_float(float value) {
#ifdef CM_NO_STD
    (void)value;
#else
    // doubleへ委譲すると型情報が失われるため、float精度の整形経路を使う
    char* str = cm_format_float(value);
    if (str) {
        cm_print_str(str);
        cm_string_free((char*)str);
    }
#endif
}

void cm_println_float(float value) {
#ifdef CM_NO_STD
    (void)value;
#else
    char* str = cm_format_float(value);
    if (str) {
        cm_print_str(str);
        cm_write_stdout("\n", 1);
        cm_string_free((char*)str);
    }
#endif
}

// ============================================================
// Boolean Output
// ============================================================
void cm_print_bool(char value) {
#ifdef CM_NO_STD
    (void)value;
#else
    cm_print_str(value ? "true" : "false");
#endif
}

void cm_println_bool(char value) {
#ifdef CM_NO_STD
    (void)value;
#else
    cm_print_str(value ? "true" : "false");
    cm_write_stdout("\n", 1);
#endif
}

// ============================================================
// Character Output
// ============================================================
void cm_print_char(char value) {
#ifdef CM_NO_STD
    (void)value;
#else
    cm_write_stdout(&value, 1);
#endif
}

void cm_println_char(char value) {
#ifdef CM_NO_STD
    (void)value;
#else
    cm_write_stdout(&value, 1);
    cm_write_stdout("\n", 1);
#endif
}

// 境界外アクセスのトラップ（--sanitize=bounds。M1）。
// wasm/jsランタイムと同一メッセージを出力して終了コード1で停止する
__attribute__((noreturn)) void cm_bounds_error(long long index, long long len) {
    printf("error: index out of bounds: index %lld, length %lld\n", index, len);
    fflush(stdout);
    exit(1);
}
