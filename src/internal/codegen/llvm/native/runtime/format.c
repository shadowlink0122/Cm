// Cm Language Runtime - Format Functions (LLVM Backend)
// String formatting and conversion implementations

// Define this to use our optimized mem functions instead of platform.h's
#define CM_HAVE_OPTIMIZED_MEM

#include "../../../common/runtime/alloc.h"
#include "../../../common/runtime/platform.h"

#ifndef CM_NO_STD
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#endif

#include "../../../common/runtime/common.h"

#include <stdbool.h>
#include <stdint.h>

// ============================================================
// Low-level String Functions (no_std compatible)
// These can be used without libc in freestanding environments
// ============================================================


// ============================================================
// 長さヘッダ付き文字列（H9第4段）
// ランタイムが生成する文字列はデータ直前に{magic, byte_len}の8バイトヘッダを持ち、
// データ自体は従来どおりNUL終端のchar*としてどのAPI・FFIにもそのまま渡せる（SDS方式）。
// これによりO(1)のバイト長取得と、長さ対応APIでの埋め込みNUL保持を互換のまま実現する。
// リテラル等ヘッダ無し文字列はmagic不一致でstrlenへフォールバックする
// ============================================================

#define CM_STR_MAGIC 0x434D5331u  /* "CMS1" */
#define CM_STR_MAGIC2 0x53315243u /* "S1RC" */

typedef struct {
    uint32_t magic;
    uint32_t byte_len;
    uint32_t magic2;
    uint32_t reserved;
} CmStrHdr;

// ヘッダ付きで確保し、データ先頭ポインタを返す（末尾NULは呼び出し側で書く前提だが
// ここでも安全のため終端しておく）
static inline char* cm_str_alloc(size_t len) {
    // ページ先頭16バイト未満にデータが落ちると読み取りゲートが自前文字列を
    // 判別できなくなるため、その場合は16バイトずらして配置し、シフト量込みの
    // 確保起点オフセットをreservedへ記録する（freeはdata - reservedを解放する）
    char* raw = (char*)cm_alloc(sizeof(CmStrHdr) + len + 1 + 16);
    if (!raw)
        return NULL;
    char* data = raw + sizeof(CmStrHdr);
    if (((uintptr_t)data & 4095u) < sizeof(CmStrHdr)) {
        data += 16;
    }
    CmStrHdr* hdr = (CmStrHdr*)(data - sizeof(CmStrHdr));
    hdr->magic = CM_STR_MAGIC;
    hdr->byte_len = (uint32_t)len;
    hdr->magic2 = CM_STR_MAGIC2;
    hdr->reserved = (uint32_t)(data - raw);
    data[len] = 0;
    return data;
}

// ヘッダの有無を判定する（magic一致かつ格納長の位置がNUL終端であることを二重検証）
static inline const CmStrHdr* cm_str_hdr(const char* s) {
    if (!s)
        return NULL;
    // 前方読みの安全ゲート: ヘッダ付き文字列のデータは必ず16バイト整列（raw+16）で、
    // 同一オブジェクト内にヘッダがあるため読める。未整列ポインタはヘッダ無し確定、
    // ページ先頭16バイト未満は前方が未マップの可能性があるため読まずにフォールバックする
    if (((uintptr_t)s & 15u) != 0)
        return NULL;
    if (((uintptr_t)s & 4095u) < sizeof(CmStrHdr))
        return NULL;
    const CmStrHdr* hdr = (const CmStrHdr*)(s - sizeof(CmStrHdr));
    if (hdr->magic != CM_STR_MAGIC || hdr->magic2 != CM_STR_MAGIC2)
        return NULL;
    if (s[hdr->byte_len] != 0)
        return NULL;
    return hdr;
}

// バイト長: ヘッダがあればO(1)、無ければstrlen
size_t cm_string_byte_len(const char* s) {
    if (!s)
        return 0;
    const CmStrHdr* hdr = cm_str_hdr(s);
    if (hdr)
        return hdr->byte_len;
    const char* p = s;
    while (*p)
        p++;
    return (size_t)(p - s);
}

// 内容コピーでヘッダ付き文字列を作る（NUL終端文字列用）
static inline char* cm_str_dup(const char* src) {
    size_t len = 0;
    if (src) {
        const char* p = src;
        while (*p)
            p++;
        len = (size_t)(p - src);
    }
    char* out = cm_str_alloc(len);
    if (out && len) {
        for (size_t i = 0; i < len; i++)
            out[i] = src[i];
    }
    return out;
}

// バイト列から文字列を構築する（埋め込みNULを保持する第一級コンストラクタ）
char* cm_string_from_bytes(const void* data, int64_t len) {
    if (len < 0)
        len = 0;
    char* out = cm_str_alloc((size_t)len);
    if (out && len) {
        const char* src = (const char*)data;
        for (int64_t i = 0; i < len; i++)
            out[i] = src[i];
    }
    return out;
}

// 自前のstrlen実装 (O(n))
static inline size_t cm_strlen_impl(const char* str) {
    if (!str)
        return 0;
    const char* p = str;
    while (*p)
        p++;
    return (size_t)(p - str);
}

// 自前のstrcpy実装
static inline char* cm_strcpy_impl(char* dst, const char* src) {
    if (!dst)
        return NULL;
    if (!src) {
        dst[0] = '\0';
        return dst;
    }
    char* d = dst;
    while ((*d++ = *src++))
        ;
    return dst;
}

// 自前のstrncpy実装
static inline char* cm_strncpy_impl(char* dst, const char* src, size_t n) {
    if (!dst)
        return NULL;
    char* d = dst;
    if (src) {
        while (n > 0 && *src) {
            *d++ = *src++;
            n--;
        }
    }
    while (n > 0) {
        *d++ = '\0';
        n--;
    }
    return dst;
}

// 自前のstrcat実装
static inline char* cm_strcat_impl(char* dst, const char* src) {
    if (!dst)
        return NULL;
    char* d = dst;
    while (*d)
        d++;
    if (src) {
        while ((*d++ = *src++))
            ;
    }
    return dst;
}

// 自前のstrcmp実装 (文字列比較)
// 戻り値: 0 = 等しい, <0 = str1 < str2, >0 = str1 > str2
// 長さ対応比較: ヘッダ付き文字列はNUL混入でも全バイトを比較する（#60）。
// ヘッダ無し（リテラル等のC文字列）はcm_string_byte_lenがstrlenへフォールバックするため従来のNUL終端比較と同じ結果になる
int cm_strcmp(const char* str1, const char* str2) {
    if (!str1 && !str2)
        return 0;
    if (!str1)
        return -1;
    if (!str2)
        return 1;

    size_t len1 = cm_string_byte_len(str1);
    size_t len2 = cm_string_byte_len(str2);
    size_t n = len1 < len2 ? len1 : len2;
    for (size_t i = 0; i < n; i++) {
        unsigned char c1 = (unsigned char)str1[i];
        unsigned char c2 = (unsigned char)str2[i];
        if (c1 != c2)
            return (int)c1 - (int)c2;
    }
    if (len1 == len2)
        return 0;
    return len1 < len2 ? -1 : 1;
}

// 自前のstrncmp実装
int cm_strncmp(const char* str1, const char* str2, size_t n) {
    if (!str1 && !str2)
        return 0;
    if (!str1)
        return -1;
    if (!str2)
        return 1;

    while (n > 0 && *str1 && (*str1 == *str2)) {
        str1++;
        str2++;
        n--;
    }
    if (n == 0)
        return 0;
    return (unsigned char)*str1 - (unsigned char)*str2;
}

// 自前のatoi実装
static inline int cm_atoi_impl(const char* str) {
    if (!str)
        return 0;
    int result = 0;
    int sign = 1;

    // 空白スキップ
    while (*str == ' ' || *str == '\t')
        str++;

    // 符号
    if (*str == '-') {
        sign = -1;
        str++;
    } else if (*str == '+') {
        str++;
    }

    // 数字
    while (*str >= '0' && *str <= '9') {
        result = result * 10 + (*str - '0');
        str++;
    }

    return sign * result;
}

// 自前のmemcpy実装 (最適化: 8バイトアラインメント)
void* cm_memcpy(void* dest, const void* src, size_t n) {
    if (!dest || !src)
        return dest;

    unsigned char* d = (unsigned char*)dest;
    const unsigned char* s = (const unsigned char*)src;

    // 8バイト単位でコピー（アラインメントが合っている場合）
    if (((uintptr_t)d & 7) == 0 && ((uintptr_t)s & 7) == 0) {
        while (n >= 8) {
            *(uint64_t*)d = *(const uint64_t*)s;
            d += 8;
            s += 8;
            n -= 8;
        }
    }

    // 残りをバイト単位でコピー
    while (n > 0) {
        *d++ = *s++;
        n--;
    }

    return dest;
}

// 自前のmemset実装
void* cm_memset(void* dest, int c, size_t n) {
    if (!dest)
        return dest;

    unsigned char* d = (unsigned char*)dest;
    unsigned char val = (unsigned char)c;

    // 8バイト単位で埋める
    if (n >= 8 && ((uintptr_t)d & 7) == 0) {
        uint64_t val64 = val;
        val64 |= val64 << 8;
        val64 |= val64 << 16;
        val64 |= val64 << 32;

        while (n >= 8) {
            *(uint64_t*)d = val64;
            d += 8;
            n -= 8;
        }
    }

    while (n > 0) {
        *d++ = val;
        n--;
    }

    return dest;
}

// 自前のmemmove実装（オーバーラップ対応）
void* cm_memmove(void* dest, const void* src, size_t n) {
    if (!dest || !src || n == 0)
        return dest;

    unsigned char* d = (unsigned char*)dest;
    const unsigned char* s = (const unsigned char*)src;

    if (d < s || d >= s + n) {
        // 前方コピー（オーバーラップなし、またはdestがsrcより前）
        return cm_memcpy(dest, src, n);
    } else {
        // 後方コピー（オーバーラップあり、destがsrcより後）
        d += n;
        s += n;
        while (n > 0) {
            *--d = *--s;
            n--;
        }
    }

    return dest;
}

// 自前のstrchr実装
char* cm_strchr(const char* str, int c) {
    if (!str)
        return NULL;

    while (*str) {
        if (*str == (char)c)
            return (char*)str;
        str++;
    }
    return (c == '\0') ? (char*)str : NULL;
}

// 自前のstrstr実装 (Boyer-Moore-Horspoolアルゴリズムの簡易版)
char* cm_strstr(const char* haystack, const char* needle) {
    if (!haystack || !needle)
        return NULL;
    if (*needle == '\0')
        return (char*)haystack;

    size_t needle_len = cm_strlen_impl(needle);
    size_t haystack_len = cm_strlen_impl(haystack);

    if (needle_len > haystack_len)
        return NULL;

    // 単純な検索（短い文字列用）
    for (size_t i = 0; i <= haystack_len - needle_len; i++) {
        size_t j;
        for (j = 0; j < needle_len; j++) {
            if (haystack[i + j] != needle[j])
                break;
        }
        if (j == needle_len)
            return (char*)(haystack + i);
    }

    return NULL;
}

// ============================================================
// Number to String Conversion (no_std compatible)
// ============================================================

// 整数を文字列に変換（バッファに書き込み、書き込んだ文字数を返す）
static inline int cm_itoa_buf(int value, char* buf, size_t bufsize) {
    if (!buf || bufsize == 0)
        return 0;

    char temp[16];
    int i = 0;
    bool negative = false;

    if (value < 0) {
        negative = true;
        // INT_MINの特別処理
        if (value == (-2147483647 - 1)) {
            const char* min_str = "-2147483648";
            size_t len = 11;
            if (len >= bufsize)
                len = bufsize - 1;
            for (size_t j = 0; j < len; j++)
                buf[j] = min_str[j];
            buf[len] = '\0';
            return (int)len;
        }
        value = -value;
    }

    // 逆順で数字を格納
    do {
        temp[i++] = '0' + (value % 10);
        value /= 10;
    } while (value > 0 && i < 15);

    // 結果をバッファに書き込み
    int pos = 0;
    if (negative && pos < (int)bufsize - 1) {
        buf[pos++] = '-';
    }
    while (i > 0 && pos < (int)bufsize - 1) {
        buf[pos++] = temp[--i];
    }
    buf[pos] = '\0';
    return pos;
}

// unsigned intを文字列に変換
static inline int cm_utoa_buf(unsigned int value, char* buf, size_t bufsize) {
    if (!buf || bufsize == 0)
        return 0;

    char temp[16];
    int i = 0;

    do {
        temp[i++] = '0' + (value % 10);
        value /= 10;
    } while (value > 0 && i < 15);

    int pos = 0;
    while (i > 0 && pos < (int)bufsize - 1) {
        buf[pos++] = temp[--i];
    }
    buf[pos] = '\0';
    return pos;
}

// long longを文字列に変換
static inline int cm_ltoa_buf(long long value, char* buf, size_t bufsize) {
    if (!buf || bufsize == 0)
        return 0;

    char temp[24];
    int i = 0;
    bool negative = false;

    if (value < 0) {
        negative = true;
        // LLONG_MINの特別処理
        if (value == (-9223372036854775807LL - 1)) {
            const char* min_str = "-9223372036854775808";
            size_t len = 20;
            if (len >= bufsize)
                len = bufsize - 1;
            for (size_t j = 0; j < len; j++)
                buf[j] = min_str[j];
            buf[len] = '\0';
            return (int)len;
        }
        value = -value;
    }

    do {
        temp[i++] = '0' + (value % 10);
        value /= 10;
    } while (value > 0 && i < 23);

    int pos = 0;
    if (negative && pos < (int)bufsize - 1) {
        buf[pos++] = '-';
    }
    while (i > 0 && pos < (int)bufsize - 1) {
        buf[pos++] = temp[--i];
    }
    buf[pos] = '\0';
    return pos;
}

// unsigned long longを文字列に変換
static inline int cm_ultoa_buf(unsigned long long value, char* buf, size_t bufsize) {
    if (!buf || bufsize == 0)
        return 0;

    char temp[24];
    int i = 0;

    do {
        temp[i++] = '0' + (value % 10);
        value /= 10;
    } while (value > 0 && i < 23);

    int pos = 0;
    while (i > 0 && pos < (int)bufsize - 1) {
        buf[pos++] = temp[--i];
    }
    buf[pos] = '\0';
    return pos;
}

// 16進数変換（小文字）
static inline int cm_itoa_hex_buf(unsigned long long value, char* buf, size_t bufsize,
                                  bool uppercase) {
    if (!buf || bufsize == 0)
        return 0;

    const char* digits = uppercase ? "0123456789ABCDEF" : "0123456789abcdef";
    char temp[20];
    int i = 0;

    if (value == 0) {
        if (bufsize > 1) {
            buf[0] = '0';
            buf[1] = '\0';
            return 1;
        }
        buf[0] = '\0';
        return 0;
    }

    while (value > 0 && i < 19) {
        temp[i++] = digits[value & 0xF];
        value >>= 4;
    }

    int pos = 0;
    while (i > 0 && pos < (int)bufsize - 1) {
        buf[pos++] = temp[--i];
    }
    buf[pos] = '\0';
    return pos;
}

// 8進数変換
static inline int cm_itoa_oct_buf(unsigned long long value, char* buf, size_t bufsize) {
    if (!buf || bufsize == 0)
        return 0;

    char temp[24];
    int i = 0;

    if (value == 0) {
        if (bufsize > 1) {
            buf[0] = '0';
            buf[1] = '\0';
            return 1;
        }
        buf[0] = '\0';
        return 0;
    }

    while (value > 0 && i < 23) {
        temp[i++] = '0' + (value & 7);
        value >>= 3;
    }

    int pos = 0;
    while (i > 0 && pos < (int)bufsize - 1) {
        buf[pos++] = temp[--i];
    }
    buf[pos] = '\0';
    return pos;
}

// 10のべき乗を計算
static inline double cm_pow10(int n) {
    double result = 1.0;
    if (n > 0) {
        for (int i = 0; i < n; i++)
            result *= 10.0;
    } else {
        for (int i = 0; i < -n; i++)
            result /= 10.0;
    }
    return result;
}

// 最短round-trip表現での浮動小数→文字列変換（M8: 有効桁6固定の桁化けを撤廃）
// JSのNumber→String規則と整合させる: 小数点位置nが(-6, 21]は10進表記、それ以外は指数表記。
// 桁数を1から増やしながらround-tripで元の値へ戻る最小の表現を選ぶ（精度喪失なし）。
// float_sourceが真のときはfloat由来の値としてstrtof（float精度・最大9桁）で判定する。
// 従来は「(double)(float)value == value ならfloat精度を採用」の値ベース判定だったが、
// 2^53等floatでも偶然正確に表現できる純粋なdouble値へ誤発火し7桁へ桁落ちしていた（#58）。
// float由来かは値からは判別できないため、呼び出し側が型情報で経路を分ける。
static inline int cm_fp_toa_shortest(double value, char* buf, size_t bufsize, int float_source) {
    if (!buf || bufsize == 0)
        return 0;

    // NaN/Inf/0は従来トークンを維持する
    if (value != value) {
        int n = snprintf(buf, bufsize, "nan");
        return n > 0 ? n : 0;
    }
    if (value > 1.7976931348623157e308) {
        int n = snprintf(buf, bufsize, "inf");
        return n > 0 ? n : 0;
    }
    if (value < -1.7976931348623157e308) {
        int n = snprintf(buf, bufsize, "-inf");
        return n > 0 ? n : 0;
    }
    if (value == 0.0) {
        int n = snprintf(buf, bufsize, "0");
        return n > 0 ? n : 0;
    }

    // 指数表記（%.*e）でround-tripする最小桁数を求め、桁列と10進指数を得る。
    // double値は常にstrtod（double精度・最大17桁）で判定する。
    // float由来の値はstrtof（float精度・最大9桁）で判定し、3.14fが
    // 3.140000104904175のような冗長表現になるのを防ぐ
    char tmp[64];
    int digits_count = 17;
    if (float_source) {
        for (int p = 1; p <= 9; ++p) {
            snprintf(tmp, sizeof(tmp), "%.*e", p - 1, value);
            if ((double)strtof(tmp, NULL) == value) {
                digits_count = p;
                break;
            }
        }
    } else {
        for (int p = 1; p <= 17; ++p) {
            snprintf(tmp, sizeof(tmp), "%.*e", p - 1, value);
            if (strtod(tmp, NULL) == value) {
                digits_count = p;
                break;
            }
        }
    }
    snprintf(tmp, sizeof(tmp), "%.*e", digits_count - 1, value);

    // "-d.ddddde±xx" をパース: 桁列（dotなし）と指数
    char digits[24];
    int nd = 0;
    bool negative = false;
    int exp10 = 0;
    {
        const char* s = tmp;
        if (*s == '-') {
            negative = true;
            s++;
        }
        for (; *s && *s != 'e' && *s != 'E'; ++s) {
            if (*s >= '0' && *s <= '9' && nd < 20)
                digits[nd++] = *s;
        }
        if (*s == 'e' || *s == 'E')
            exp10 = (int)strtol(s + 1, NULL, 10);
    }
    // 末尾の0を除去（%.*eは指定桁まで0詰めするため）
    while (nd > 1 && digits[nd - 1] == '0')
        nd--;

    // JS互換の整形: n = 小数点の位置（桁列の先頭からn桁が整数部）
    int n = exp10 + 1;
    int pos = 0;
    if (negative && pos < (int)bufsize - 1)
        buf[pos++] = '-';

    if (n >= 1 && n <= 21) {
        if (nd <= n) {
            // 整数のみ: 桁列 + (n-nd)個の0
            for (int i = 0; i < nd && pos < (int)bufsize - 1; ++i)
                buf[pos++] = digits[i];
            for (int i = 0; i < n - nd && pos < (int)bufsize - 1; ++i)
                buf[pos++] = '0';
        } else {
            // 整数部n桁 + '.' + 残り
            for (int i = 0; i < n && pos < (int)bufsize - 1; ++i)
                buf[pos++] = digits[i];
            if (pos < (int)bufsize - 1)
                buf[pos++] = '.';
            for (int i = n; i < nd && pos < (int)bufsize - 1; ++i)
                buf[pos++] = digits[i];
        }
    } else if (n <= 0 && n > -6) {
        // 0.00...桁列
        if (pos < (int)bufsize - 2) {
            buf[pos++] = '0';
            buf[pos++] = '.';
        }
        for (int i = 0; i < -n && pos < (int)bufsize - 1; ++i)
            buf[pos++] = '0';
        for (int i = 0; i < nd && pos < (int)bufsize - 1; ++i)
            buf[pos++] = digits[i];
    } else {
        // 指数表記: d[.ddd]e±(n-1)
        if (pos < (int)bufsize - 1)
            buf[pos++] = digits[0];
        if (nd > 1) {
            if (pos < (int)bufsize - 1)
                buf[pos++] = '.';
            for (int i = 1; i < nd && pos < (int)bufsize - 1; ++i)
                buf[pos++] = digits[i];
        }
        int written = snprintf(buf + pos, bufsize - pos, "e%+d", n - 1);
        if (written > 0)
            pos += written;
    }
    buf[pos] = '\0';
    return pos;
}

// double値の最短round-trip表現（strtod判定）
static inline int cm_dtoa_shortest(double value, char* buf, size_t bufsize) {
    return cm_fp_toa_shortest(value, buf, bufsize, 0);
}

// 簡易double→文字列変換（丸め処理付き、%gスタイル）
static inline int cm_dtoa_buf(double value, char* buf, size_t bufsize, int precision) {
    if (!buf || bufsize == 0)
        return 0;

    // M8: 精度未指定（precision<0）は最短round-trip表現で出力する
    // （従来の有効桁6固定は123456789.5→123457000のような桁化けを起こしていた）
    if (precision < 0) {
        return cm_dtoa_shortest(value, buf, bufsize);
    }

    int pos = 0;

    // NaN/Inf処理
    if (value != value) {  // NaN
        const char* s = "nan";
        while (*s && pos < (int)bufsize - 1)
            buf[pos++] = *s++;
        buf[pos] = '\0';
        return pos;
    }

    // 負の数
    bool negative = false;
    if (value < 0) {
        negative = true;
        value = -value;
    }

    // 無限大
    if (value > 1e308) {
        if (negative && pos < (int)bufsize - 1)
            buf[pos++] = '-';
        const char* s = "inf";
        while (*s && pos < (int)bufsize - 1)
            buf[pos++] = *s++;
        buf[pos] = '\0';
        return pos;
    }

    // 符号を出力
    if (negative && pos < (int)bufsize - 1) {
        buf[pos++] = '-';
    }

    // 0の特別処理
    if (value < 1e-15) {
        buf[pos++] = '0';
        if (precision > 0) {
            buf[pos++] = '.';
            for (int i = 0; i < precision && pos < (int)bufsize - 1; i++) {
                buf[pos++] = '0';
            }
        }
        buf[pos] = '\0';
        return pos;
    }

    int frac_precision;

    if (precision > 0) {
        // precision > 0: 小数点以下N桁を明示指定
        frac_precision = precision;

        // 丸めを適用
        double rounding = 0.5 * cm_pow10(-frac_precision);
        value += rounding;
    } else {
        // precision < 0: %gスタイル（有効数字6桁）
        int significant_digits = 6;

        // 整数部の桁数を計算
        int int_digits = 0;
        double temp = value;
        while (temp >= 1.0) {
            temp /= 10.0;
            int_digits++;
        }
        if (int_digits == 0)
            int_digits = 1;

        // 小数点以下の精度を計算
        frac_precision = significant_digits - int_digits;
        if (frac_precision < 0)
            frac_precision = 0;

        // 丸めを適用
        if (frac_precision > 0) {
            double rounding = 0.5 * cm_pow10(-frac_precision);
            value += rounding;
        } else {
            double scale = cm_pow10(int_digits - significant_digits);
            value = (long long)(value / scale + 0.5) * scale;
        }
    }

    // 整数部
    long long int_part = (long long)value;
    double frac_part = value - (double)int_part;

    // 整数部を変換
    char int_buf[24];
    int int_len = cm_ltoa_buf(int_part, int_buf, sizeof(int_buf));
    for (int i = 0; i < int_len && pos < (int)bufsize - 1; i++) {
        buf[pos++] = int_buf[i];
    }

    // 小数部
    if (frac_precision > 0) {
        // precision > 0 の場合は必ず小数点を出力
        // precision < 0 の場合は小数部がある場合のみ出力
        bool has_frac = (precision > 0) || (frac_part >= 1e-10);

        if (has_frac) {
            if (pos < (int)bufsize - 1)
                buf[pos++] = '.';

            char frac_buf[20];
            int frac_pos = 0;
            int last_nonzero = -1;

            for (int i = 0; i < frac_precision && frac_pos < 19; i++) {
                frac_part *= 10;
                int digit = (int)(frac_part + 1e-9);  // 微小誤差補正
                if (digit > 9)
                    digit = 9;
                frac_buf[frac_pos++] = '0' + digit;
                if (digit != 0)
                    last_nonzero = frac_pos;
                frac_part -= digit;
            }

            // precision指定時は末尾0を保持、そうでなければ除去
            int frac_len;
            if (precision > 0) {
                frac_len = frac_pos;
            } else {
                frac_len = (last_nonzero > 0) ? last_nonzero : 0;
            }

            // 末尾が0のみなら小数点を削除
            if (frac_len == 0 && pos > 0 && buf[pos - 1] == '.') {
                pos--;
            } else {
                for (int i = 0; i < frac_len && pos < (int)bufsize - 1; i++) {
                    buf[pos++] = frac_buf[i];
                }
            }
        }
    }

    buf[pos] = '\0';
    return pos;
}


// ============================================================
// QuickSort Implementation (no_std compatible)
// ============================================================

static void cm_swap(void* a, void* b, size_t size) {
    unsigned char* pa = (unsigned char*)a;
    unsigned char* pb = (unsigned char*)b;
    for (size_t i = 0; i < size; i++) {
        unsigned char tmp = pa[i];
        pa[i] = pb[i];
        pb[i] = tmp;
    }
}

static void cm_qsort_impl(void* base, size_t nmemb, size_t size,
                          int (*compar)(const void*, const void*)) {
    if (nmemb <= 1)
        return;

    unsigned char* arr = (unsigned char*)base;

    // 挿入ソート（小さい配列用）
    if (nmemb <= 16) {
        for (size_t i = 1; i < nmemb; i++) {
            size_t j = i;
            while (j > 0 && compar(arr + (j - 1) * size, arr + j * size) > 0) {
                cm_swap(arr + (j - 1) * size, arr + j * size, size);
                j--;
            }
        }
        return;
    }

    // クイックソート
    // ピボットは中央値を選択
    size_t mid = nmemb / 2;
    if (compar(arr, arr + mid * size) > 0)
        cm_swap(arr, arr + mid * size, size);
    if (compar(arr, arr + (nmemb - 1) * size) > 0)
        cm_swap(arr, arr + (nmemb - 1) * size, size);
    if (compar(arr + mid * size, arr + (nmemb - 1) * size) > 0)
        cm_swap(arr + mid * size, arr + (nmemb - 1) * size, size);

    // ピボットを末尾-1に移動
    cm_swap(arr + mid * size, arr + (nmemb - 2) * size, size);
    void* pivot = arr + (nmemb - 2) * size;

    size_t i = 0;
    size_t j = nmemb - 2;

    while (1) {
        while (compar(arr + (++i) * size, pivot) < 0)
            ;
        while (j > 0 && compar(arr + (--j) * size, pivot) > 0)
            ;
        if (i >= j)
            break;
        cm_swap(arr + i * size, arr + j * size, size);
    }

    // ピボットを正しい位置に
    cm_swap(arr + i * size, arr + (nmemb - 2) * size, size);

    // 再帰
    cm_qsort_impl(arr, i, size, compar);
    cm_qsort_impl(arr + (i + 1) * size, nmemb - i - 1, size, compar);
}

// 公開qsort関数
void cm_qsort(void* base, size_t nmemb, size_t size, int (*compar)(const void*, const void*)) {
    if (!base || nmemb <= 1 || size == 0 || !compar)
        return;
    cm_qsort_impl(base, nmemb, size, compar);
}

// ============================================================
// String Builtin Functions
// ============================================================
size_t __builtin_string_len(const char* str) {
    // ヘッダ付き文字列はO(1)、リテラル等はstrlenフォールバック（埋め込みNULも正しく数える）
    return cm_string_byte_len(str);
}

// UTF-8コードポイント数を返す（H9第3段のlen()実体。継続バイト0b10xxxxxxを数えない）。
// 不正なUTF-8列でも各バイトの上位2ビット判定のみのため停止せず、バイト数以下の値を返す
size_t __builtin_string_codepoint_len(const char* str) {
    if (!str) {
        return 0;
    }
    // バイト長境界で走査する（埋め込みNULも1コードポイントとして数える。H9第4段）
    const size_t blen = cm_string_byte_len(str);
    size_t count = 0;
    const unsigned char* p = (const unsigned char*)str;
    for (size_t i = 0; i < blen; i++) {
        if ((p[i] & 0xC0) != 0x80) {
            count++;
        }
    }
    return count;
}

uint32_t __builtin_string_codepoint_at(const char* str, int64_t index);

// R2: charAt/atはlen()と同じコードポイント添字の要素アクセス。charで忠実に表現できるASCII（<=0x7F）のみ値を返し、それ以外のコードポイント・範囲外は'\0'（値が必要な場合はcodepoint_at、生バイトはbyte_at）
char __builtin_string_charAt(const char* str, int64_t index) {
    uint32_t cp = __builtin_string_codepoint_at(str, index);
    return (cp <= 0x7F) ? (char)cp : '\0';
}

// R2: バイト系アクセス（byte_lenと対）。バイト添字の生バイト値（0..255）を返し、範囲外は0
int32_t __builtin_string_byte_at(const char* str, int64_t index) {
    if (!str || index < 0)
        return 0;
    if ((size_t)index >= cm_string_byte_len(str))
        return 0;
    return (int32_t)(unsigned char)str[index];
}

char __builtin_string_first(const char* str) {
    if (!str || str[0] == '\0')
        return '\0';
    return str[0];
}

char __builtin_string_last(const char* str) {
    if (!str || str[0] == '\0')
        return '\0';
    size_t len = cm_strlen_impl(str);
    return str[len - 1];
}

// コードポイント添字に対応するバイトオフセットを返す（cp_index個のコードポイント開始をスキップ）。
// 末尾を越える添字は文字列末尾のバイトオフセットを返す
static size_t cm_cp_index_to_byte(const char* str, int64_t cp_index) {
    // バイト長境界で走査する（埋め込みNULを越えて正しく添字を解決する。H9第4段）
    const size_t blen = cm_string_byte_len(str);
    const unsigned char* p = (const unsigned char*)str;
    int64_t seen = 0;
    size_t i = 0;
    while (i < blen) {
        if ((p[i] & 0xC0) != 0x80) {
            if (seen == cp_index) {
                break;
            }
            seen++;
        }
        i++;
    }
    // 継続バイトの途中で止まらないよう、次のコードポイント開始または終端まで進める
    while (i < blen && (p[i] & 0xC0) == 0x80) {
        i++;
    }
    return i;
}

// substring/sliceの添字はコードポイント単位（H9第3段）。
// 従来はnative=バイト・js=UTF-16単位で意味が食い違っており、マルチバイト文字の途中で切れて壊れたUTF-8を生んでいた。
// 負添字のPython風意味論（末尾からの位置）は維持する
char* __builtin_string_substring(const char* str, int64_t start, int64_t end) {
    if (!str)
        return NULL;
    int64_t cp_len = (int64_t)__builtin_string_codepoint_len(str);
    // Python風: 負の値は末尾からの位置
    if (start < 0) {
        start = cp_len + start;
        if (start < 0)
            start = 0;
    }
    if (end < 0) {
        end = cp_len + end + 1;  // -1 => cp_len
    }
    if (end > cp_len)
        end = cp_len;
    if (start >= end) {
        return cm_str_alloc(0);
    }
    size_t byte_start = cm_cp_index_to_byte(str, start);
    size_t byte_end = cm_cp_index_to_byte(str, end);
    size_t result_len = byte_end - byte_start;
    char* result = cm_str_alloc(result_len);
    if (!result)
        return NULL;
    memcpy(result, str + byte_start, result_len);
    return result;
}

// コードポイント添字indexのUnicodeスカラ値を返す（H9第3段）。範囲外・不正列は0
uint32_t __builtin_string_codepoint_at(const char* str, int64_t index) {
    if (!str || index < 0)
        return 0;
    size_t off = cm_cp_index_to_byte(str, index);
    const unsigned char* p = (const unsigned char*)str + off;
    if (!*p)
        return 0;
    unsigned char b0 = *p;
    if (b0 < 0x80) {
        return b0;
    }
    if ((b0 & 0xE0) == 0xC0 && (p[1] & 0xC0) == 0x80) {
        return ((uint32_t)(b0 & 0x1F) << 6) | (uint32_t)(p[1] & 0x3F);
    }
    if ((b0 & 0xF0) == 0xE0 && (p[1] & 0xC0) == 0x80 && (p[2] & 0xC0) == 0x80) {
        return ((uint32_t)(b0 & 0x0F) << 12) | ((uint32_t)(p[1] & 0x3F) << 6) |
               (uint32_t)(p[2] & 0x3F);
    }
    if ((b0 & 0xF8) == 0xF0 && (p[1] & 0xC0) == 0x80 && (p[2] & 0xC0) == 0x80 &&
        (p[3] & 0xC0) == 0x80) {
        return ((uint32_t)(b0 & 0x07) << 18) | ((uint32_t)(p[1] & 0x3F) << 12) |
               ((uint32_t)(p[2] & 0x3F) << 6) | (uint32_t)(p[3] & 0x3F);
    }
    return 0;
}

// 長さ対応の部分文字列探索（memmem相当）: haystack・needleともNUL混入文字列を扱える（#60）。
// ヘッダ無し文字列はstrlen長で従来のstrstrと同じ結果になる
static const char* cm_str_find(const char* haystack, const char* needle) {
    size_t hlen = cm_string_byte_len(haystack);
    size_t nlen = cm_string_byte_len(needle);
    if (nlen == 0)
        return haystack;
    if (nlen > hlen)
        return NULL;
    for (size_t i = 0; i + nlen <= hlen; i++) {
        size_t j = 0;
        while (j < nlen && haystack[i + j] == needle[j])
            j++;
        if (j == nlen)
            return haystack + i;
    }
    return NULL;
}

// indexOfの戻り値はコードポイント添字（H9。従来はバイトオフセットでjs=UTF-16単位と不一致だった）。未検出は-1
int64_t __builtin_string_indexOf(const char* str, const char* substr) {
    if (!str || !substr)
        return -1;
    const char* pos = cm_str_find(str, substr);
    if (!pos)
        return -1;
    int64_t cp_index = 0;
    for (const unsigned char* p = (const unsigned char*)str; p < (const unsigned char*)pos; p++) {
        if ((*p & 0xC0) != 0x80) {
            cp_index++;
        }
    }
    return cp_index;
}

char* __builtin_string_toUpperCase(const char* str) {
    if (!str)
        return NULL;
    size_t len = cm_strlen_impl(str);
    char* result = cm_str_alloc(len);
    if (!result)
        return NULL;
    for (size_t i = 0; i < len; i++) {
        char c = str[i];
        if (c >= 'a' && c <= 'z')
            c = c - 'a' + 'A';
        result[i] = c;
    }
    result[len] = '\0';
    return result;
}

char* __builtin_string_toLowerCase(const char* str) {
    if (!str)
        return NULL;
    size_t len = cm_strlen_impl(str);
    char* result = cm_str_alloc(len);
    if (!result)
        return NULL;
    for (size_t i = 0; i < len; i++) {
        char c = str[i];
        if (c >= 'A' && c <= 'Z')
            c = c - 'A' + 'a';
        result[i] = c;
    }
    result[len] = '\0';
    return result;
}

char* __builtin_string_trim(const char* str) {
    if (!str)
        return NULL;
    size_t len = cm_strlen_impl(str);
    size_t start = 0, end = len;
    while (start < len &&
           (str[start] == ' ' || str[start] == '\t' || str[start] == '\n' || str[start] == '\r'))
        start++;
    while (end > start && (str[end - 1] == ' ' || str[end - 1] == '\t' || str[end - 1] == '\n' ||
                           str[end - 1] == '\r'))
        end--;
    size_t result_len = end - start;
    char* result = cm_str_alloc(result_len);
    if (!result)
        return NULL;
    memcpy(result, str + start, result_len);
    result[result_len] = '\0';
    return result;
}

bool __builtin_string_startsWith(const char* str, const char* prefix) {
    if (!str || !prefix)
        return false;
    size_t str_len = cm_strlen_impl(str);
    size_t prefix_len = strlen(prefix);
    if (prefix_len > str_len)
        return false;
    return strncmp(str, prefix, prefix_len) == 0;
}

bool __builtin_string_endsWith(const char* str, const char* suffix) {
    if (!str || !suffix)
        return false;
    size_t str_len = cm_strlen_impl(str);
    size_t suffix_len = strlen(suffix);
    if (suffix_len > str_len)
        return false;
    return strcmp(str + str_len - suffix_len, suffix) == 0;
}

bool __builtin_string_includes(const char* str, const char* substr) {
    if (!str || !substr)
        return false;
    // NUL混入文字列対応の長さベース探索を使う（#60）
    return cm_str_find(str, substr) != NULL;
}

char* __builtin_string_repeat(const char* str, int64_t count) {
    if (!str || count <= 0) {
        char* empty = cm_str_alloc(0);
        if (empty)
            empty[0] = '\0';
        return empty;
    }
    size_t len = cm_strlen_impl(str);
    size_t total_len = len * (size_t)count;
    char* result = cm_str_alloc(total_len);
    if (!result)
        return NULL;
    for (int64_t i = 0; i < count; i++) {
        memcpy(result + (i * len), str, len);
    }
    result[total_len] = '\0';
    return result;
}

char* __builtin_string_replace(const char* str, const char* from, const char* to) {
    if (!str)
        return NULL;
    if (!from || !to) {
        char* copy = (char*)cm_alloc(cm_strlen_impl(str) + 1);
        if (copy)
            strcpy(copy, str);
        return copy;
    }
    const char* pos = strstr(str, from);
    if (!pos) {
        char* copy = (char*)cm_alloc(cm_strlen_impl(str) + 1);
        if (copy)
            strcpy(copy, str);
        return copy;
    }
    size_t str_len = cm_strlen_impl(str);
    size_t from_len = strlen(from);
    size_t to_len = strlen(to);
    size_t result_len = str_len - from_len + to_len;
    char* result = cm_str_alloc(result_len);
    if (!result)
        return NULL;
    size_t prefix_len = (size_t)(pos - str);
    memcpy(result, str, prefix_len);
    memcpy(result + prefix_len, to, to_len);
    strcpy(result + prefix_len + to_len, pos + from_len);
    return result;
}

// ============================================================
// Array Slice Functions
// ============================================================
// 配列スライス・HOF/検索ビルトイン: native/wasm共通コア（runtime-hof-common-source 第1段）
// 実装本体はcommon/runtime/hof_core.incへ一本化した。プラットフォーム差はCM_RT_*フックで注入する
// ============================================================
#define CM_RT_ALLOC(size) cm_alloc(size)
#define CM_RT_FREE(ptr) cm_dealloc(ptr)
#define CM_RT_MEMCPY(dst, src, n) memcpy((dst), (src), (size_t)(n))
#include "../../../common/runtime/hof_core.inc"

// ============================================================
// Escape Processing
// ============================================================
char* cm_unescape_braces(const char* str) {
    if (!str)
        return NULL;

    size_t len = cm_strlen_impl(str);
    char* result = cm_str_alloc(len);
    if (!result)
        return NULL;

    size_t j = 0;
    for (size_t i = 0; i < len; i++) {
        if (str[i] == '{' && i + 1 < len && str[i + 1] == '{') {
            result[j++] = '{';
            i++;
        } else if (str[i] == '}' && i + 1 < len && str[i + 1] == '}') {
            result[j++] = '}';
            i++;
        } else {
            result[j++] = str[i];
        }
    }
    result[j] = '\0';
    // unescapeで本文が短縮されるため、ヘッダのbyte_lenを生バイト長から正規化後長へ更新する
    ((CmStrHdr*)(result - sizeof(CmStrHdr)))->byte_len = (uint32_t)j;
    return result;
}

char* cm_format_unescape_braces(const char* str) {
    return cm_unescape_braces(str);
}

// ============================================================
// Type to String Conversion (no_std compatible)
// ============================================================
char* cm_format_int(int value) {
    char tmp[32];
    tmp[0] = 0;
        cm_itoa_buf(value, tmp, 32);
    return cm_str_dup(tmp);
}

char* cm_format_uint(unsigned int value) {
    char tmp[32];
    tmp[0] = 0;
        cm_utoa_buf(value, tmp, 32);
    return cm_str_dup(tmp);
}

char* cm_format_long(long long value) {
    char tmp[32];
    tmp[0] = 0;
        cm_ltoa_buf(value, tmp, 32);
    return cm_str_dup(tmp);
}

char* cm_format_ulong(unsigned long long value) {
    char tmp[32];
    tmp[0] = 0;
        cm_ultoa_buf(value, tmp, 32);
    return cm_str_dup(tmp);
}

char* cm_format_double(double value) {
    char* buffer = (char*)cm_alloc(64);
    if (buffer) {
        if (value == (long long)value && value > -1e15 && value < 1e15) {
            cm_ltoa_buf((long long)value, buffer, 64);
        } else {
            cm_dtoa_buf(value, buffer, 64, -1);  // デフォルト精度
        }
    }
    return buffer;
}

char* cm_format_float(float value) {
    // float値はfloat精度の最短round-trip桁で整形する（#58: 型情報ベースの専用経路。
    // doubleへ昇格してcm_format_doubleに渡すと3.14fが3.140000104904175になる）。
    // 整数ファストパスは従来のcm_format_double経由と同一条件を保つ
    double v = (double)value;
    char* buffer = (char*)cm_alloc(64);
    if (buffer) {
        if (v == (long long)v && v > -1e15 && v < 1e15) {
            cm_ltoa_buf((long long)v, buffer, 64);
        } else {
            cm_fp_toa_shortest(v, buffer, 64, 1);
        }
    }
    return buffer;
}

char* cm_format_double_precision(double value, int precision) {
    // libcのprintf（%.*f）で整形する（#73問題3。
    // 従来のcm_dtoa_buf精度経路は+0.5e-N加算の二重丸めで2.675:.2→2.68系の誤差を生んでいた）
    if (precision < 0)
        precision = 6;
    if (precision > 330)
        precision = 330;
    // 非有限値・-0はランタイム共通トークンへ正規化する
    if (value != value)
        return cm_str_dup("nan");
    if (value > 1.7976931348623157e308)
        return cm_str_dup("inf");
    if (value < -1.7976931348623157e308)
        return cm_str_dup("-inf");
    if (value == 0.0)
        value = 0.0;
    int need = snprintf(NULL, 0, "%.*f", precision, value);
    if (need < 0)
        return cm_str_dup("");
    char* buffer = (char*)cm_alloc((size_t)need + 1);
    if (!buffer)
        return NULL;
    snprintf(buffer, (size_t)need + 1, "%.*f", precision, value);
    return buffer;
}

char* cm_format_bool(char value) {
    if (value) {
        char* buffer = (char*)cm_alloc(5);
        if (buffer)
            cm_strcpy_impl(buffer, "true");
        return buffer;
    } else {
        char* buffer = (char*)cm_alloc(6);
        if (buffer)
            cm_strcpy_impl(buffer, "false");
        return buffer;
    }
}

char* cm_format_char(char value) {
    char* buffer = (char*)cm_alloc(2);
    if (buffer) {
        buffer[0] = value;
        buffer[1] = '\0';
    }
    return buffer;
}

// ============================================================
// Integer Format Variants (no_std compatible)
// ============================================================
char* cm_format_int_hex(long long value) {
    char tmp[32];
    tmp[0] = 0;
        cm_itoa_hex_buf((unsigned long long)value, tmp, 32, false);
    return cm_str_dup(tmp);
}

char* cm_format_int_HEX(long long value) {
    char tmp[32];
    tmp[0] = 0;
        cm_itoa_hex_buf((unsigned long long)value, tmp, 32, true);
    return cm_str_dup(tmp);
}

char* cm_format_int_binary(long long value) {
    char* buffer = (char*)cm_alloc(65);
    if (!buffer)
        return NULL;

    if (value == 0) {
        cm_strcpy_impl(buffer, "0");
        return buffer;
    }

    unsigned long long uval = (unsigned long long)value;
    char temp[65];
    int i = 0;

    while (uval > 0) {
        temp[i++] = (uval & 1) ? '1' : '0';
        uval >>= 1;
    }

    int j = 0;
    while (i > 0) {
        buffer[j++] = temp[--i];
    }
    buffer[j] = '\0';

    return buffer;
}

char* cm_format_int_octal(long long value) {
    char tmp[32];
    tmp[0] = 0;
        cm_itoa_oct_buf((unsigned long long)value, tmp, 32);
    return cm_str_dup(tmp);
}

// ============================================================
// Double Format Variants (no_std compatible)
// ============================================================
char* cm_format_double_exp(double value) {
    return cm_format_double_exp_prec(value, -1, 0);
}

char* cm_format_double_EXP(double value) {
    return cm_format_double_exp_prec(value, -1, 1);
}

// 精度指定つき指数表記（{pi:.2e} → 3.14e+00。指数はC/printf互換の2桁ゼロ埋めが正準仕様。R20）
char* cm_format_double_exp_prec(double value, int precision, int uppercase) {
    // libcのprintf（%.*e）で整形する（#73問題3。
    // 従来のcm_dtoa_exp_buf（反復スケーリング+0.5加算の近似丸め）は二重丸め誤差があり、infで無限ループしていた）
    if (precision < 0)
        precision = 6;
    if (precision > 60)
        precision = 60;
    // 非有限値・-0はランタイム共通の小文字トークンへ正規化する（%Eは"NAN"/"INF"になるため前置きで処理）
    if (value != value)
        return cm_str_dup("nan");
    if (value > 1.7976931348623157e308)
        return cm_str_dup("inf");
    if (value < -1.7976931348623157e308)
        return cm_str_dup("-inf");
    if (value == 0.0)
        value = 0.0;
    char tmp[128];
    snprintf(tmp, sizeof(tmp), uppercase ? "%.*E" : "%.*e", precision, value);
    return cm_str_dup(tmp);
}

// ============================================================
// 数値書式指定子の一元適用（R20: 従来は幅・整列・:06ゼロ埋めがnative/jitで無視されjs/tsと分裂していた）
// ============================================================

// spec末尾の型文字（x/X/b/o/e/E/f）を返す（無ければ0）
static char cm_spec_type_char(const char* specifier) {
    if (!specifier || specifier[0] != ':')
        return 0;
    size_t len = 0;
    while (specifier[len])
        len++;
    char c = specifier[len - 1];
    if (c == 'x' || c == 'X' || c == 'b' || c == 'o' || c == 'e' || c == 'E' || c == 'f' ||
        c == 'c')
        return c;
    return 0;
}

// specの精度（".N"）を返す（無ければ-1）
static int cm_spec_precision(const char* specifier) {
    if (!specifier)
        return -1;
    const char* p = specifier;
    while (*p && *p != '.')
        p++;
    if (*p != '.')
        return -1;
    p++;
    int prec = 0;
    while (*p >= '0' && *p <= '9') {
        prec = prec * 10 + (*p - '0');
        p++;
    }
    return prec;
}

void cm_string_free(char* str);  // 前方宣言（定義は後方）

// 幅・整列・ゼロ埋め（":6"・":<6"・":^6"・":06"・":0>6"）を変換済み値文字列へ適用する。
// base_valueの所有権を受け取り、パディングが必要なら差し替えて返す。数値の既定整列は右詰め。
// ゼロ埋め右詰めの負数は符号を先頭に保つ（-3 幅4 → -003）
static char* cm_apply_numeric_spec(const char* specifier, char* base_value) {
    if (!base_value || !specifier || specifier[0] != ':')
        return base_value;
    const char* p = specifier + 1;
    char align = 0;
    char fill = ' ';
    int width = 0;
    if (*p == '<' || *p == '>' || *p == '^') {
        align = *p;
        p++;
    } else if (*p && (p[1] == '<' || p[1] == '>' || p[1] == '^')) {
        fill = *p;
        align = p[1];
        p += 2;
    }
    if (*p == '0' && p[1] >= '0' && p[1] <= '9') {
        fill = '0';
        if (!align)
            align = '>';
        p++;
    }
    while (*p >= '0' && *p <= '9') {
        width = width * 10 + (*p - '0');
        p++;
    }
    if (width <= 0)
        return base_value;
    size_t len = 0;
    while (base_value[len])
        len++;
    if ((size_t)width <= len)
        return base_value;
    if (!align)
        align = '>';
    char* padded = cm_str_alloc(width);
    if (!padded)
        return base_value;
    size_t pad = (size_t)width - len;
    if (align == '<') {
        for (size_t i = 0; i < len; i++)
            padded[i] = base_value[i];
        for (size_t i = len; i < (size_t)width; i++)
            padded[i] = fill;
    } else if (align == '^') {
        size_t lp = pad / 2;
        for (size_t i = 0; i < lp; i++)
            padded[i] = fill;
        for (size_t i = 0; i < len; i++)
            padded[lp + i] = base_value[i];
        for (size_t i = lp + len; i < (size_t)width; i++)
            padded[i] = fill;
    } else if (fill == '0' && base_value[0] == '-') {
        padded[0] = '-';
        for (size_t i = 1; i <= pad; i++)
            padded[i] = '0';
        for (size_t i = 1; i < len; i++)
            padded[pad + i] = base_value[i];
    } else {
        for (size_t i = 0; i < pad; i++)
            padded[i] = fill;
        for (size_t i = 0; i < len; i++)
            padded[pad + i] = base_value[i];
    }
    padded[width] = '\0';
    cm_string_free(base_value);
    return padded;
}

char* cm_format_double_scientific(double value, int uppercase) {
    if (uppercase) {
        return cm_format_double_EXP(value);
    } else {
        return cm_format_double_exp(value);
    }
}

// ============================================================
// String Utilities
// ============================================================
// 連結チェーン最適化（H9第5段）: a+b+c(+d)を1回の確保で連結する
char* cm_string_concat3(const char* a, const char* b, const char* c) {
    if (!a)
        a = "";
    if (!b)
        b = "";
    if (!c)
        c = "";
    size_t la = cm_string_byte_len(a);
    size_t lb = cm_string_byte_len(b);
    size_t lc = cm_string_byte_len(c);
    char* result = cm_str_alloc(la + lb + lc);
    if (result) {
        memcpy(result, a, la);
        memcpy(result + la, b, lb);
        memcpy(result + la + lb, c, lc);
    }
    return result;
}

char* cm_string_concat4(const char* a, const char* b, const char* c, const char* d) {
    if (!a)
        a = "";
    if (!b)
        b = "";
    if (!c)
        c = "";
    if (!d)
        d = "";
    size_t la = cm_string_byte_len(a);
    size_t lb = cm_string_byte_len(b);
    size_t lc = cm_string_byte_len(c);
    size_t ld = cm_string_byte_len(d);
    char* result = cm_str_alloc(la + lb + lc + ld);
    if (result) {
        memcpy(result, a, la);
        memcpy(result + la, b, lb);
        memcpy(result + la + lb, c, lc);
        memcpy(result + la + lb + lc, d, ld);
    }
    return result;
}

char* cm_string_concat(const char* left, const char* right) {
    if (!left)
        left = "";
    if (!right)
        right = "";

    size_t len1 = cm_string_byte_len(left);
    size_t len2 = cm_string_byte_len(right);
    char* result = cm_str_alloc(len1 + len2);

    if (result) {
        memcpy(result, left, len1);
        memcpy(result + len1, right, len2);
    }

    return result;
}

// 文一時文字列の解放（C12 dropパス）。cm_string_concat・cm_*_to_string等が返した無名一時の解放に使う。NULLは無視する
void cm_string_free(char* str) {
    if (str) {
        // ヘッダ付き文字列は確保起点（ヘッダ先頭）を解放する（H9第4段）
        if (cm_str_hdr(str)) {
            // 解放前にマジックを消去し、ブロック再利用時の残留ヘッダ誤認を防ぐ。
            // 確保起点はページ回避シフトを含むreservedオフセットから復元する
            CmStrHdr* hdr = (CmStrHdr*)(str - sizeof(CmStrHdr));
            char* raw = str - hdr->reserved;
            hdr->magic = 0;
            hdr->magic2 = 0;
            cm_dealloc(raw);
        } else {
            cm_dealloc(str);
        }
    }
}

// ============================================================
// StringBuilder（H9第1段）: 容量倍増の可変バッファへ償却O(1)で追記する。
// ループ連結のO(n²)（毎回strlen+全コピー）をO(n)へ置き換える
// ============================================================

typedef struct {
    char* data;
    size_t len;
    size_t cap;
} CmStringBuilder;

int64_t cm_sb_create(void) {
    CmStringBuilder* sb = (CmStringBuilder*)cm_alloc(sizeof(CmStringBuilder));
    if (!sb) {
        return 0;
    }
    sb->cap = 16;
    sb->len = 0;
    sb->data = (char*)cm_alloc(sb->cap);
    if (!sb->data) {
        cm_dealloc(sb);
        return 0;
    }
    return (int64_t)(intptr_t)sb;
}

void cm_sb_append(int64_t handle, const char* s) {
    CmStringBuilder* sb = (CmStringBuilder*)(intptr_t)handle;
    if (!sb || !s) {
        return;
    }
    size_t add = strlen(s);
    if (add == 0) {
        return;
    }
    if (sb->len + add > sb->cap) {
        size_t new_cap = sb->cap;
        while (sb->len + add > new_cap) {
            new_cap *= 2;
        }
        char* new_data = (char*)cm_alloc(new_cap);
        if (!new_data) {
            return;
        }
        memcpy(new_data, sb->data, sb->len);
        cm_dealloc(sb->data);
        sb->data = new_data;
        sb->cap = new_cap;
    }
    memcpy(sb->data + sb->len, s, add);
    sb->len += add;
}

// 現在の内容をNUL終端の新規バッファで返す（呼び出し側所有。builderは継続使用可能）
char* cm_sb_to_string(int64_t handle) {
    CmStringBuilder* sb = (CmStringBuilder*)(intptr_t)handle;
    if (!sb) {
        char* empty = cm_str_alloc(0);
        if (empty) {
            empty[0] = '\0';
        }
        return empty;
    }
    char* result = cm_str_alloc(sb->len);
    if (!result) {
        return NULL;
    }
    memcpy(result, sb->data, sb->len);
    result[sb->len] = '\0';
    return result;
}

int64_t cm_sb_len(int64_t handle) {
    CmStringBuilder* sb = (CmStringBuilder*)(intptr_t)handle;
    return sb ? (int64_t)sb->len : 0;
}

// 内容を空にする（容量は維持し、再利用時の再確保を避ける）
void cm_sb_clear(int64_t handle) {
    CmStringBuilder* sb = (CmStringBuilder*)(intptr_t)handle;
    if (sb) {
        sb->len = 0;
    }
}

void cm_sb_destroy(int64_t handle) {
    CmStringBuilder* sb = (CmStringBuilder*)(intptr_t)handle;
    if (sb) {
        if (sb->data) {
            cm_dealloc(sb->data);
        }
        cm_dealloc(sb);
    }
}

// Type to string conversion aliases
char* cm_int_to_string(int value) {
    return cm_format_int(value);
}

char* cm_uint_to_string(unsigned int value) {
    return cm_format_uint(value);
}

char* cm_long_to_string(long long value) {
    return cm_format_long(value);
}

char* cm_ulong_to_string(unsigned long long value) {
    return cm_format_ulong(value);
}

char* cm_char_to_string(char value) {
    return cm_format_char(value);
}

char* cm_bool_to_string(char value) {
    return cm_format_bool(value);
}

char* cm_double_to_string(double value) {
    char* buffer = (char*)cm_alloc(64);
    if (buffer) {
        if (value == (long long)value && value > -1e15 && value < 1e15) {
            cm_ltoa_buf((long long)value, buffer, 64);
        } else {
            cm_dtoa_buf(value, buffer, 64, -1);
        }
    }
    return buffer;
}

char* cm_float_to_string(float value) {
    // float値の文字列化はfloat精度の整形経路を使う（#58）
    return cm_format_float(value);
}

// ============================================================
// Format Replace Functions
// ============================================================
// エスケープされた{{を飛ばして次のプレースホルダ開始位置を返す（cm_format_replace系の共通スキャン。
// 従来は最初の'{'を無条件に開始とみなし、エスケープ済みリテラル{a}が誤って置換対象になっていた）
static const char* cm_find_placeholder_start(const char* s) {
    while (s && *s) {
        if (*s == '{') {
            if (*(s + 1) == '{') {
                s += 2;
                continue;
            }
            return s;
        }
        s++;
    }
    return NULL;
}

char* cm_format_replace(const char* format, const char* value) {
    if (!format)
        return NULL;
    if (!value)
        value = "";

    const char* start = cm_find_placeholder_start(format);
    if (!start) {
        char* result = (char*)cm_alloc(cm_strlen_impl(format) + 1);
        if (result)
            cm_strcpy_impl(result, format);
        return result;
    }

    const char* end = cm_strchr(start, '}');
    if (!end) {
        char* result = (char*)cm_alloc(cm_strlen_impl(format) + 1);
        if (result)
            cm_strcpy_impl(result, format);
        return result;
    }

    // 値中の波括弧はエスケープ（{→{{・}→}}）して挿入する（R24: Debug出力等の評価済み値に含まれる
    // 波括弧を後続のプレースホルダ走査が再解釈し、以降の対応が総崩れになるのを防ぐ。
    // 最終段のcm_format_unescape_bracesが{{/}}をリテラルへ復元する）
    size_t extra = 0;
    for (const char* p = value; *p; p++) {
        if (*p == '{' || *p == '}')
            extra++;
    }

    size_t placeholder_len = end - start + 1;
    size_t formatLen = cm_strlen_impl(format);
    size_t valueLen = strlen(value);
    size_t resultLen = formatLen - placeholder_len + valueLen + extra + 1;

    char* result = (char*)cm_alloc(resultLen);
    if (!result)
        return NULL;

    size_t prefixLen = start - format;
    strncpy(result, format, prefixLen);
    size_t w = prefixLen;
    for (const char* p = value; *p; p++) {
        if (*p == '{' || *p == '}')
            result[w++] = *p;
        result[w++] = *p;
    }
    result[w] = '\0';
    strcat(result, end + 1);

    return result;
}

char* cm_format_replace_int(const char* format, int value) {
    if (!format)
        return NULL;

    const char* start = cm_find_placeholder_start(format);
    if (!start) {
        char* result = (char*)cm_alloc(strlen(format) + 1);
        if (result)
            strcpy(result, format);
        return result;
    }

    const char* end = strchr(start, '}');
    if (!end) {
        char* result = (char*)cm_alloc(strlen(format) + 1);
        if (result)
            strcpy(result, format);
        return result;
    }

    char specifier[32] = {0};
    size_t spec_len = end - start - 1;
    if (spec_len > 0 && spec_len < sizeof(specifier)) {
        strncpy(specifier, start + 1, spec_len);
    }

    // 基数書式は32bit幅の2の補数を符号なしとして表記する（負数の64bit符号拡張防止。int以下は昇格幅=32bit、long系はreplace_long側で64bit）
    // 型文字（末尾）でディスパッチし、幅・整列・ゼロ埋めはcm_apply_numeric_specで一元適用する（R20）
    char type = cm_spec_type_char(specifier);
    char* formatted_value = NULL;
    if (type == 'x') {
        formatted_value = cm_format_int_hex((long long)(unsigned int)value);
    } else if (type == 'X') {
        formatted_value = cm_format_int_HEX((long long)(unsigned int)value);
    } else if (type == 'b') {
        formatted_value = cm_format_int_binary((long long)(unsigned int)value);
    } else if (type == 'o') {
        formatted_value = cm_format_int_octal((long long)(unsigned int)value);
    } else if (type == 'c') {
        // 文字変換（#73問題1: :cはjsのみ対応だった。ASCII域を想定）
        formatted_value = cm_format_char((char)value);
    } else {
        formatted_value = cm_format_int(value);
    }
    formatted_value = cm_apply_numeric_spec(specifier, formatted_value);

    if (!formatted_value)
        return NULL;

    char* result = cm_format_replace(format, formatted_value);
    cm_string_free(formatted_value);
    return result;
}

char* cm_format_replace_uint(const char* format, unsigned int value) {
    if (!format)
        return NULL;

    // 基数書式（:x/:X/:b/:o）は32bit値を符号なし基数表記する（従来は10進のみでjsと分裂していた）
    char* formatted_value = NULL;
    const char* spec_start = cm_find_placeholder_start(format);
    const char* spec_end = spec_start ? strchr(spec_start, '}') : NULL;
    char specifier[32] = {0};
    if (spec_start && spec_end && spec_end - spec_start - 1 > 0 &&
        (size_t)(spec_end - spec_start - 1) < sizeof(specifier)) {
        strncpy(specifier, spec_start + 1, spec_end - spec_start - 1);
    }
    char type = cm_spec_type_char(specifier);
    if (type == 'x') {
        formatted_value = cm_format_int_hex((long long)value);
    } else if (type == 'X') {
        formatted_value = cm_format_int_HEX((long long)value);
    } else if (type == 'b') {
        formatted_value = cm_format_int_binary((long long)value);
    } else if (type == 'o') {
        formatted_value = cm_format_int_octal((long long)value);
    } else if (type == 'c') {
        // 文字変換（#73問題1: :cはjsのみ対応だった。ASCII域を想定）
        formatted_value = cm_format_char((char)value);
    } else {
        formatted_value = cm_format_uint(value);
    }
    formatted_value = cm_apply_numeric_spec(specifier, formatted_value);
    if (!formatted_value)
        return NULL;

    char* result = cm_format_replace(format, formatted_value);
    cm_string_free(formatted_value);
    return result;
}

// ポインタ専用のフォーマット関数（デフォルトで10進数表示）
char* cm_format_replace_ptr(const char* format, long long value) {
    if (!format)
        return NULL;

    const char* start = cm_find_placeholder_start(format);
    if (!start) {
        char* result = (char*)cm_alloc(strlen(format) + 1);
        if (result)
            strcpy(result, format);
        return result;
    }

    const char* end = strchr(start, '}');
    if (!end) {
        char* result = (char*)cm_alloc(strlen(format) + 1);
        if (result)
            cm_strcpy_impl(result, format);
        return result;
    }

    char specifier[32] = {0};
    size_t spec_len = end - start - 1;
    if (spec_len > 0 && spec_len < sizeof(specifier)) {
        cm_strncpy_impl(specifier, start + 1, spec_len);
    }

    char* formatted_value = NULL;
    if (cm_strcmp(specifier, ":x") == 0) {
        // 小文字16進数（ポインタなので0xプレフィックス付き）
        char* hex_str = cm_format_int_hex(value);
        if (hex_str) {
            size_t hex_len = cm_strlen_impl(hex_str);
            formatted_value = (char*)cm_alloc(hex_len + 3);
            if (formatted_value) {
                formatted_value[0] = '0';
                formatted_value[1] = 'x';
                cm_strcpy_impl(formatted_value + 2, hex_str);
            }
            cm_string_free(hex_str);
        }
    } else if (cm_strcmp(specifier, ":X") == 0) {
        // 大文字16進数（ポインタなので0xプレフィックス付き）
        char* hex_str = cm_format_int_HEX(value);
        if (hex_str) {
            size_t hex_len = cm_strlen_impl(hex_str);
            formatted_value = (char*)cm_alloc(hex_len + 3);
            if (formatted_value) {
                formatted_value[0] = '0';
                formatted_value[1] = 'x';
                cm_strcpy_impl(formatted_value + 2, hex_str);
            }
            cm_string_free(hex_str);
        }
    } else if (cm_strcmp(specifier, ":b") == 0) {
        formatted_value = cm_format_int_binary(value);
    } else if (cm_strcmp(specifier, ":o") == 0) {
        formatted_value = cm_format_int_octal(value);
    } else {
        // デフォルトは10進数
        formatted_value = cm_format_long(value);
    }

    if (!formatted_value)
        return NULL;

    char* result = cm_format_replace(format, formatted_value);
    cm_string_free(formatted_value);
    return result;
}

char* cm_format_replace_long(const char* format, long long value) {
    if (!format)
        return NULL;

    const char* start = cm_find_placeholder_start(format);
    if (!start) {
        char* result = (char*)cm_alloc(cm_strlen_impl(format) + 1);
        if (result)
            cm_strcpy_impl(result, format);
        return result;
    }

    const char* end = cm_strchr(start, '}');
    if (!end) {
        char* result = (char*)cm_alloc(cm_strlen_impl(format) + 1);
        if (result)
            cm_strcpy_impl(result, format);
        return result;
    }

    char specifier[32] = {0};
    size_t spec_len = end - start - 1;
    if (spec_len > 0 && spec_len < sizeof(specifier)) {
        strncpy(specifier, start + 1, spec_len);
    }

    char type = cm_spec_type_char(specifier);
    char* formatted_value = NULL;
    if (type == 'x') {
        formatted_value = cm_format_int_hex(value);
    } else if (type == 'X') {
        formatted_value = cm_format_int_HEX(value);
    } else if (type == 'b') {
        formatted_value = cm_format_int_binary(value);
    } else if (type == 'o') {
        formatted_value = cm_format_int_octal(value);
    } else if (type == 'c') {
        // 文字変換（#73問題1: :cはjsのみ対応だった。ASCII域を想定）
        formatted_value = cm_format_char((char)value);
    } else {
        formatted_value = cm_format_long(value);
    }
    formatted_value = cm_apply_numeric_spec(specifier, formatted_value);

    if (!formatted_value)
        return NULL;

    char* result = cm_format_replace(format, formatted_value);
    cm_string_free(formatted_value);
    return result;
}

char* cm_format_replace_ulong(const char* format, unsigned long long value) {
    if (!format)
        return NULL;

    // 基数・幅指定に対応する（R20。従来は10進のみだった）
    char specifier[32] = {0};
    const char* spec_start = cm_find_placeholder_start(format);
    const char* spec_end = spec_start ? cm_strchr(spec_start, '}') : NULL;
    if (spec_start && spec_end && spec_end - spec_start - 1 > 0 &&
        (size_t)(spec_end - spec_start - 1) < sizeof(specifier)) {
        strncpy(specifier, spec_start + 1, spec_end - spec_start - 1);
    }

    char type = cm_spec_type_char(specifier);
    char* formatted_value = NULL;
    if (type == 'x') {
        formatted_value = cm_format_int_hex((long long)value);
    } else if (type == 'X') {
        formatted_value = cm_format_int_HEX((long long)value);
    } else if (type == 'b') {
        formatted_value = cm_format_int_binary((long long)value);
    } else if (type == 'o') {
        formatted_value = cm_format_int_octal((long long)value);
    } else if (type == 'c') {
        // 文字変換（#73問題1: :cはjsのみ対応だった。ASCII域を想定）
        formatted_value = cm_format_char((char)value);
    } else {
        formatted_value = cm_format_ulong(value);
    }
    formatted_value = cm_apply_numeric_spec(specifier, formatted_value);
    if (!formatted_value)
        return NULL;

    char* result = cm_format_replace(format, formatted_value);
    cm_string_free(formatted_value);
    return result;
}

// アドレス表示用の専用関数 - &変数名:アドレス値 の形式で表示
char* cm_format_address(const char* var_name, void* address) {
    // 変数名が空の場合は単純にアドレス値のみを返す
    if (!var_name || cm_strlen_impl(var_name) == 0) {
        char* buffer = (char*)cm_alloc(32);
        if (buffer) {
            cm_ltoa_buf((long long)(uintptr_t)address, buffer, 32);
        }
        return buffer;
    }

    // &変数名:アドレス値 の形式でフォーマット
    size_t name_len = cm_strlen_impl(var_name);
    char* buffer = (char*)cm_alloc(name_len + 32);
    if (buffer) {
        buffer[0] = '&';
        cm_strcpy_impl(buffer + 1, var_name);
        buffer[name_len + 1] = ':';
        cm_ltoa_buf((long long)(uintptr_t)address, buffer + name_len + 2, 30);
    }
    return buffer;
}

// 文字列補間用のアドレス置換関数
char* cm_format_replace_address(const char* format, const char* var_name, void* address) {
    if (!format)
        return NULL;

    char* formatted_address = cm_format_address(var_name, address);
    if (!formatted_address)
        return NULL;

    char* result = cm_format_replace(format, formatted_address);
    cm_string_free(formatted_address);
    return result;
}

char* cm_format_replace_double(const char* format, double value) {
    if (!format)
        return NULL;

    const char* start = cm_find_placeholder_start(format);
    if (!start) {
        char* result = (char*)cm_alloc(cm_strlen_impl(format) + 1);
        if (result)
            cm_strcpy_impl(result, format);
        return result;
    }

    const char* end = cm_strchr(start, '}');
    if (!end) {
        char* result = (char*)cm_alloc(cm_strlen_impl(format) + 1);
        if (result)
            cm_strcpy_impl(result, format);
        return result;
    }

    char specifier[32] = {0};
    size_t spec_len = end - start - 1;
    if (spec_len > 0 && spec_len < sizeof(specifier)) {
        cm_strncpy_impl(specifier, start + 1, spec_len);
    }

    char type = cm_spec_type_char(specifier);
    int precision = cm_spec_precision(specifier);
    char* formatted_value = NULL;
    if (type == 'e' || type == 'E') {
        // {pi:.2e} 等の精度つき指数表記（指数はC/printf互換の2桁ゼロ埋め。R20）
        formatted_value = cm_format_double_exp_prec(value, precision, type == 'E');
    } else if (precision >= 0) {
        formatted_value = cm_format_double_precision(value, precision);
    } else {
        formatted_value = cm_format_double(value);
    }
    formatted_value = cm_apply_numeric_spec(specifier, formatted_value);

    if (!formatted_value)
        return NULL;

    char* result = cm_format_replace(format, formatted_value);
    cm_string_free(formatted_value);
    return result;
}

char* cm_format_replace_float(const char* format, float value) {
    // 既定整形（型指定子・精度なし）のみfloat精度で整形し、指定子付きは桁数が明示されるためdouble整形へ委譲する（#58）
    if (!format)
        return NULL;

    const char* start = cm_find_placeholder_start(format);
    const char* end = start ? cm_strchr(start, '}') : NULL;
    if (start && end) {
        char specifier[32] = {0};
        size_t spec_len = end - start - 1;
        if (spec_len > 0 && spec_len < sizeof(specifier)) {
            cm_strncpy_impl(specifier, start + 1, spec_len);
        }

        char type = cm_spec_type_char(specifier);
        int precision = cm_spec_precision(specifier);
        if (type != 'e' && type != 'E' && precision < 0) {
            char* formatted_value = cm_apply_numeric_spec(specifier, cm_format_float(value));
            if (!formatted_value)
                return NULL;

            char* result = cm_format_replace(format, formatted_value);
            cm_string_free(formatted_value);
            return result;
        }
    }
    return cm_format_replace_double(format, (double)value);
}

char* cm_format_replace_string(const char* format, const char* value) {
    if (!format)
        return NULL;
    if (!value)
        value = "";

    const char* start = cm_find_placeholder_start(format);
    if (!start) {
        char* result = (char*)cm_alloc(strlen(format) + 1);
        if (result)
            strcpy(result, format);
        return result;
    }

    const char* end = strchr(start, '}');
    if (!end) {
        char* result = (char*)cm_alloc(strlen(format) + 1);
        if (result)
            strcpy(result, format);
        return result;
    }

    char specifier[32] = {0};
    size_t spec_len = end - start - 1;
    if (spec_len > 0 && spec_len < sizeof(specifier)) {
        strncpy(specifier, start + 1, spec_len);
    }

    char* formatted_value = NULL;
    if (strncmp(specifier, ":<", 2) == 0 || strncmp(specifier, ":>", 2) == 0 ||
        strncmp(specifier, ":^", 2) == 0) {
        char align = specifier[1];
        int width = atoi(specifier + 2);
        int val_len = strlen(value);

        if (width <= val_len) {
            formatted_value = cm_str_alloc(val_len);
            if (formatted_value)
                strcpy(formatted_value, value);
        } else {
            formatted_value = cm_str_alloc(width);
            if (formatted_value) {
                int padding = width - val_len;
                if (align == '<') {
                    strcpy(formatted_value, value);
                    for (int i = val_len; i < width; i++)
                        formatted_value[i] = ' ';
                } else if (align == '>') {
                    for (int i = 0; i < padding; i++)
                        formatted_value[i] = ' ';
                    strcpy(formatted_value + padding, value);
                } else if (align == '^') {
                    int left_pad = padding / 2;
                    for (int i = 0; i < left_pad; i++)
                        formatted_value[i] = ' ';
                    strcpy(formatted_value + left_pad, value);
                    for (int i = left_pad + val_len; i < width; i++)
                        formatted_value[i] = ' ';
                }
                formatted_value[width] = '\0';
            }
        }
    } else {
        formatted_value = (char*)cm_alloc(strlen(value) + 1);
        if (formatted_value)
            strcpy(formatted_value, value);
    }

    if (!formatted_value)
        return NULL;

    char* result = cm_format_replace(format, formatted_value);
    cm_string_free(formatted_value);
    return result;
}

// ============================================================
// Format String Functions
// ============================================================
char* cm_format_string(const char* format, int num_args, ...) {
    if (!format)
        return NULL;

    va_list args;
    va_start(args, num_args);

    char* result = NULL;
    size_t result_len = 0;
    const char* p = format;
    int arg_idx = 0;

    while (*p) {
        if (*p == '{' && *(p + 1) == '{') {
            // エスケープされた{{は置換対象にせず素通しする（後段のunescapeが{へ復元する）
            result = (char*)realloc(result, result_len + 3);
            if (result) {
                result[result_len++] = '{';
                result[result_len++] = '{';
                result[result_len] = '\0';
            }
            p += 2;
            continue;
        }
        if (*p == '{' && *(p + 1) == '}') {
            if (arg_idx < num_args) {
                const char* arg = va_arg(args, const char*);
                if (!arg)
                    arg = "";
                size_t arg_len = strlen(arg);
                result = (char*)realloc(result, result_len + arg_len + 1);
                if (result) {
                    strcpy(result + result_len, arg);
                    result_len += arg_len;
                }
                arg_idx++;
            }
            p += 2;
        } else {
            result = (char*)realloc(result, result_len + 2);
            if (result) {
                result[result_len++] = *p;
                result[result_len] = '\0';
            }
            p++;
        }
    }

    va_end(args);

    if (!result) {
        result = cm_str_alloc(0);
        if (result)
            result[0] = '\0';
    }

    return result;
}

char* cm_format_string_1(const char* fmt, const char* arg1) {
    return cm_format_replace(fmt, arg1);
}

char* cm_format_string_2(const char* fmt, const char* arg1, const char* arg2) {
    char* temp = cm_format_replace(fmt, arg1);
    char* result = cm_format_replace(temp, arg2);
    cm_string_free(temp);
    return result;
}

char* cm_format_string_3(const char* fmt, const char* arg1, const char* arg2, const char* arg3) {
    char* temp1 = cm_format_replace(fmt, arg1);
    char* temp2 = cm_format_replace(temp1, arg2);
    char* result = cm_format_replace(temp2, arg3);
    cm_string_free(temp1);
    cm_string_free(temp2);
    return result;
}

char* cm_format_string_4(const char* fmt, const char* arg1, const char* arg2, const char* arg3,
                         const char* arg4) {
    char* temp1 = cm_format_replace(fmt, arg1);
    char* temp2 = cm_format_replace(temp1, arg2);
    char* temp3 = cm_format_replace(temp2, arg3);
    char* result = cm_format_replace(temp3, arg4);
    cm_string_free(temp1);
    cm_string_free(temp2);
    cm_string_free(temp3);
    return result;
}

// ============================================================
// Panic
// ============================================================
void __cm_panic(const char* message) {
#ifdef CM_NO_STD
    // no_std: 無限ループで停止
    (void)message;
    while (1) {
        // Halt
    }
#else
    // 標準モード: stderr出力してabort
    if (message) {
        const char* prefix = "panic: ";
        size_t prefix_len = 7;
        size_t msg_len = cm_strlen_impl(message);
        cm_write_stderr(prefix, prefix_len);
        cm_write_stderr(message, msg_len);
        cm_write_stderr("\n", 1);
    }
    // abort()の代わりに__builtin_trapを使用（より移植性が高い）
    __builtin_trap();
#endif
}
