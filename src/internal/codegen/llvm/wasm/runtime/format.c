// Cm Language Runtime - Format Functions (WASM Backend)
// String formatting and conversion implementations for WASM

#include <stddef.h>
#include <stdint.h>

// Boolean type
#ifndef __cplusplus
typedef int bool;
#define true 1
#define false 0
#endif

// ============================================================
// CmSlice Structure (used by array methods)
// ============================================================
#ifndef CM_SLICE_DEFINED
#define CM_SLICE_DEFINED
typedef struct {
    void* data;
    int64_t len;
    int64_t cap;
    int64_t elem_size;
} CmSlice;
#endif

// ============================================================
// String Length Function (defined here to avoid dependency issues)
// ============================================================
static size_t wasm_strlen(const char* str) {
    if (!str) return 0;
    size_t len = 0;
    while (str[len]) len++;
    return len;
}


// ============================================================
// 長さヘッダ付き文字列（H9第4段。native側と同一設計のSDS方式）
// ============================================================
#define CM_STR_MAGIC 0x434D5331u  /* "CMS1" */
#define CM_STR_MAGIC2 0x53315243u /* "S1RC" */

typedef struct {
    uint32_t magic;
    uint32_t byte_len;
    uint32_t magic2;
    uint32_t reserved;
} CmStrHdr;

void* wasm_alloc(size_t size);
void wasm_free(void* ptr);

static char* cm_str_alloc(size_t len) {
    char* raw = (char*)wasm_alloc(sizeof(CmStrHdr) + len + 1);
    if (!raw)
        return NULL;
    CmStrHdr* hdr = (CmStrHdr*)raw;
    hdr->magic = CM_STR_MAGIC;
    hdr->byte_len = (uint32_t)len;
    hdr->magic2 = CM_STR_MAGIC2;
    hdr->reserved = (uint32_t)sizeof(CmStrHdr);
    char* data = raw + sizeof(CmStrHdr);
    data[len] = 0;
    return data;
}

static const CmStrHdr* cm_str_hdr(const char* s) {
    if (!s)
        return NULL;
    // wasmの線形メモリは連続でヘッダ位置の前方読みが常に安全なため、
    // アドレス下限と4バイト整列（u32フィールド読み）のみ確認する
    if ((uintptr_t)s < sizeof(CmStrHdr) || (((uintptr_t)s & 3u) != 0))
        return NULL;
    const CmStrHdr* hdr = (const CmStrHdr*)(s - sizeof(CmStrHdr));
    if (hdr->magic != CM_STR_MAGIC || hdr->magic2 != CM_STR_MAGIC2)
        return NULL;
    if (s[hdr->byte_len] != 0)
        return NULL;
    return hdr;
}

size_t cm_string_byte_len(const char* s) {
    if (!s)
        return 0;
    const CmStrHdr* hdr = cm_str_hdr(s);
    if (hdr)
        return hdr->byte_len;
    size_t len = 0;
    while (s[len])
        len++;
    return len;
}

static char* cm_str_dup(const char* src) {
    size_t len = 0;
    if (src) {
        while (src[len])
            len++;
    }
    char* out = cm_str_alloc(len);
    if (out) {
        for (size_t i = 0; i < len; i++)
            out[i] = src[i];
    }
    return out;
}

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

// Builtin string length function (used by Cm .len() method)
// Returns uint64_t to match the Cm type system
uint64_t __builtin_string_len(const char* str) {
    // ヘッダ付き文字列はO(1)、リテラル等はstrlenフォールバック（埋め込みNULも正しく数える）
    return (uint64_t)cm_string_byte_len(str);
}

// UTF-8コードポイント数を返す（H9第3段のlen()実体。継続バイト0b10xxxxxxを数えない）。
// 不正なUTF-8列でも各バイトの上位2ビット判定のみのため停止せず、バイト数以下の値を返す
uint64_t __builtin_string_codepoint_len(const char* str) {
    if (!str) {
        return 0;
    }
    const size_t blen = cm_string_byte_len(str);
    uint64_t count = 0;
    const unsigned char* p = (const unsigned char*)str;
    for (size_t i = 0; i < blen; i++) {
        if ((p[i] & 0xC0) != 0x80) {
            count++;
        }
    }
    return count;
}

// ============================================================
// Memory Allocator (segregated free list with linear-memory growth)
// ============================================================
// H11対応: 従来は解放不可能な単調バンプで、論理的に解放しても実メモリが返らず
// 長時間実行プログラムは総確保量に比例して線形メモリが増え続けた。
// 各割り当ての直前に8バイトヘッダ（サイズ+マジック）を置き、解放されたブロックを
// サイズクラス別フリーリストへ返却して再利用する。マジック検証により、ヒープ由来で
// ないポインタ（文字列リテラル・スタック等）のfreeは安全に無視する。
// 確保はフリーリスト→初期プール→memory.growの順で行い、生存中の割り当てを
// 上書きしない性質は従来どおり維持する。

// ヘッダ: [uint32_t 使用可能サイズ][uint32_t マジック]。本体は直後（8バイト整列）
#define WASM_HEAP_MAGIC 0xC3A110C8u
#define WASM_HEAP_FREED 0xF4EEF4EEu

// サイズクラス: 8, 16, 32, ..., 65536（2のべき乗、14クラス）。超過分はラージリスト
#define WASM_NUM_CLASSES 14
#define WASM_MAX_CLASS_SIZE 65536u

typedef struct WasmFreeBlock {
    struct WasmFreeBlock* next;
} WasmFreeBlock;

static WasmFreeBlock* free_lists[WASM_NUM_CLASSES];
static WasmFreeBlock* large_free_list;  // WASM_MAX_CLASS_SIZE超のブロック（先頭適合探索）

__attribute__((aligned(8))) static char
    memory_pool[65536];  // 初期プール（64KB）: 小さなプログラムはmemory.grow不要
static size_t pool_offset = 0;
static int use_grown_heap = 0;  // プール枯渇後は拡張領域から配る
static size_t grown_ptr = 0;  // 拡張領域の次アドレス（線形メモリ先頭からのバイトオフセット）

// サイズ（8整列済み）→サイズクラスindex。8→0, 16→1, ..., 65536→13
static int wasm_size_class(size_t size) {
    int cls = 0;
    size_t c = 8;
    while (c < size) {
        c <<= 1;
        cls++;
    }
    return cls;
}

// バンプ確保（ヘッダ込みの生バイト列を切り出す。フリーリストに無い場合のフォールバック）
static void* wasm_bump_alloc(size_t total) {
    // 高速パス: 初期プールに収まる間はプールから配る
    if (!use_grown_heap && pool_offset + total <= sizeof(memory_pool)) {
        void* ptr = &memory_pool[pool_offset];
        pool_offset += total;
        return ptr;
    }

    // プール枯渇: 以降は線形メモリを伸ばして拡張領域から配る（巻き戻さない）
    use_grown_heap = 1;
    if (grown_ptr == 0) {
        // 現在のメモリ末尾（=全静的データ・スタックの上）から開始する
        grown_ptr = (size_t)__builtin_wasm_memory_size(0) << 16;
    }
    size_t addr = grown_ptr;
    size_t end = addr + total;
    size_t mem_bytes = (size_t)__builtin_wasm_memory_size(0) << 16;
    if (end > mem_bytes) {
        size_t need = end - mem_bytes;
        size_t pages = (need + 65535u) >> 16;  // 64KBページ単位で切り上げ
        if ((size_t)__builtin_wasm_memory_grow(0, (int)pages) == (size_t)-1) {
            return 0;  // メモリ拡張失敗
        }
    }
    grown_ptr = end;
    return (void*)addr;
}

// Non-static for use in slice.c
void* wasm_alloc(size_t size) {
    // 8バイト境界に整列（誤整列アクセス回避）
    size = (size + 7u) & ~(size_t)7u;
    if (size == 0)
        size = 8;

    uint32_t* header;
    if (size <= WASM_MAX_CLASS_SIZE) {
        // サイズクラスへ切り上げ、フリーリストを先に探す
        int cls = wasm_size_class(size);
        size_t class_size = (size_t)8 << cls;
        WasmFreeBlock* block = free_lists[cls];
        if (block) {
            free_lists[cls] = block->next;
            header = (uint32_t*)((char*)block - 8);
            header[1] = WASM_HEAP_MAGIC;  // 再利用: FREED→MAGICへ戻す
            return (void*)block;
        }
        header = (uint32_t*)wasm_bump_alloc(class_size + 8);
        if (!header)
            return 0;
        header[0] = (uint32_t)class_size;
        header[1] = WASM_HEAP_MAGIC;
        return (void*)((char*)header + 8);
    }

    // ラージブロック: フリーリストを先頭適合で探索（サイズが足りる最初のブロックを再利用）
    WasmFreeBlock** prev = &large_free_list;
    for (WasmFreeBlock* block = large_free_list; block; block = block->next) {
        uint32_t* bh = (uint32_t*)((char*)block - 8);
        if ((size_t)bh[0] >= size) {
            *prev = block->next;
            bh[1] = WASM_HEAP_MAGIC;
            return (void*)block;
        }
        prev = &block->next;
    }
    header = (uint32_t*)wasm_bump_alloc(size + 8);
    if (!header)
        return 0;
    header[0] = (uint32_t)size;
    header[1] = WASM_HEAP_MAGIC;
    return (void*)((char*)header + 8);
}

// 解放: ヘッダのマジックを検証し、該当サイズクラスのフリーリストへ返す。
// ヒープ由来でないポインタ（リテラル・スタック・二重解放）は安全に無視する
void wasm_free(void* ptr) {
    if (!ptr)
        return;
    uint32_t* header = (uint32_t*)((char*)ptr - 8);
    if (header[1] != WASM_HEAP_MAGIC)
        return;  // ヒープ由来でない、または二重解放
    header[1] = WASM_HEAP_FREED;
    size_t block_size = header[0];
    WasmFreeBlock* block = (WasmFreeBlock*)ptr;
    if (block_size <= WASM_MAX_CLASS_SIZE) {
        int cls = wasm_size_class(block_size);
        block->next = free_lists[cls];
        free_lists[cls] = block;
    } else {
        block->next = large_free_list;
        large_free_list = block;
    }
}

// ヒープ由来ブロックの使用可能サイズ（reallocの正確なコピーに使用。非ヒープは0）
size_t wasm_alloc_size(const void* ptr) {
    if (!ptr)
        return 0;
    const uint32_t* header = (const uint32_t*)((const char*)ptr - 8);
    if (header[1] != WASM_HEAP_MAGIC)
        return 0;
    return header[0];
}

// ============================================================
// String Builtin Functions
// ============================================================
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
    if (!str || str[0] == '\0') return '\0';
    return str[0];
}

char __builtin_string_last(const char* str) {
    if (!str || str[0] == '\0') return '\0';
    size_t len = wasm_strlen(str);
    return str[len - 1];
}

// コードポイント添字に対応するバイトオフセットを返す（native版と同一ロジック）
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
    while (i < blen && (p[i] & 0xC0) == 0x80) {
        i++;
    }
    return i;
}

// substring/sliceの添字はコードポイント単位（H9第3段）。負添字のPython風意味論は維持
char* __builtin_string_substring(const char* str, int64_t start, int64_t end) {
    if (!str) {
        char* empty = cm_str_alloc(0);
        empty[0] = '\0';
        return empty;
    }
    int64_t cp_len = (int64_t)__builtin_string_codepoint_len(str);
    // Python風: 負の値は末尾からの位置
    if (start < 0) {
        start = cp_len + start;
        if (start < 0) start = 0;
    }
    if (end < 0) {
        end = cp_len + end + 1;  // -1 => cp_len
    }
    if (end > cp_len) end = cp_len;
    if (start >= end) {
        char* empty = cm_str_alloc(0);
        empty[0] = '\0';
        return empty;
    }
    size_t byte_start = cm_cp_index_to_byte(str, start);
    size_t byte_end = cm_cp_index_to_byte(str, end);
    size_t result_len = byte_end - byte_start;
    char* result = cm_str_alloc(result_len);
    for (size_t i = 0; i < result_len; i++) {
        result[i] = str[byte_start + i];
    }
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

// Simple strstr implementation for WASM
static const char* wasm_strstr(const char* haystack, const char* needle) {
    if (!haystack || !needle) return 0;
    if (!*needle) return haystack;
    for (; *haystack; haystack++) {
        const char* h = haystack;
        const char* n = needle;
        while (*n && *h == *n) { h++; n++; }
        if (!*n) return haystack;
    }
    return 0;
}

// 長さ対応の部分文字列探索（memmem相当）: haystack・needleともNUL混入文字列を扱える（#60）。
// ヘッダ無し文字列はstrlen長で従来のwasm_strstrと同じ結果になる（replace等の他経路はwasm_strstrを維持）
static const char* cm_str_find(const char* haystack, const char* needle) {
    size_t hlen = cm_string_byte_len(haystack);
    size_t nlen = cm_string_byte_len(needle);
    if (nlen == 0) return haystack;
    if (nlen > hlen) return 0;
    for (size_t i = 0; i + nlen <= hlen; i++) {
        size_t j = 0;
        while (j < nlen && haystack[i + j] == needle[j]) j++;
        if (j == nlen) return haystack + i;
    }
    return 0;
}

// indexOfの戻り値はコードポイント添字（H9。従来はバイトオフセットでjs=UTF-16単位と不一致だった）。未検出は-1
int64_t __builtin_string_indexOf(const char* str, const char* substr) {
    if (!str || !substr) return -1;
    const char* pos = cm_str_find(str, substr);
    if (!pos) return -1;
    int64_t cp_index = 0;
    for (const unsigned char* p = (const unsigned char*)str; p < (const unsigned char*)pos; p++) {
        if ((*p & 0xC0) != 0x80) {
            cp_index++;
        }
    }
    return cp_index;
}

char* __builtin_string_toUpperCase(const char* str) {
    if (!str) {
        char* empty = cm_str_alloc(0);
        empty[0] = '\0';
        return empty;
    }
    size_t len = wasm_strlen(str);
    char* result = cm_str_alloc(len);
    for (size_t i = 0; i < len; i++) {
        char c = str[i];
        if (c >= 'a' && c <= 'z') c = c - 'a' + 'A';
        result[i] = c;
    }
    result[len] = '\0';
    return result;
}

char* __builtin_string_toLowerCase(const char* str) {
    if (!str) {
        char* empty = cm_str_alloc(0);
        empty[0] = '\0';
        return empty;
    }
    size_t len = wasm_strlen(str);
    char* result = cm_str_alloc(len);
    for (size_t i = 0; i < len; i++) {
        char c = str[i];
        if (c >= 'A' && c <= 'Z') c = c - 'A' + 'a';
        result[i] = c;
    }
    result[len] = '\0';
    return result;
}

char* __builtin_string_trim(const char* str) {
    if (!str) {
        char* empty = cm_str_alloc(0);
        empty[0] = '\0';
        return empty;
    }
    size_t len = wasm_strlen(str);
    size_t start = 0, end = len;
    while (start < len && (str[start] == ' ' || str[start] == '\t' || 
           str[start] == '\n' || str[start] == '\r')) start++;
    while (end > start && (str[end-1] == ' ' || str[end-1] == '\t' || 
           str[end-1] == '\n' || str[end-1] == '\r')) end--;
    size_t result_len = end - start;
    char* result = cm_str_alloc(result_len);
    for (size_t i = 0; i < result_len; i++) {
        result[i] = str[start + i];
    }
    result[result_len] = '\0';
    return result;
}

bool __builtin_string_startsWith(const char* str, const char* prefix) {
    if (!str || !prefix) return false;
    while (*prefix) {
        if (*str != *prefix) return false;
        str++;
        prefix++;
    }
    return true;
}

bool __builtin_string_endsWith(const char* str, const char* suffix) {
    if (!str || !suffix) return false;
    size_t str_len = wasm_strlen(str);
    size_t suffix_len = wasm_strlen(suffix);
    if (suffix_len > str_len) return false;
    const char* str_end = str + str_len - suffix_len;
    while (*suffix) {
        if (*str_end != *suffix) return false;
        str_end++;
        suffix++;
    }
    return true;
}

bool __builtin_string_includes(const char* str, const char* substr) {
    if (!str || !substr) return false;
    // NUL混入文字列対応の長さベース探索を使う（#60）
    return cm_str_find(str, substr) != 0;
}

char* __builtin_string_repeat(const char* str, int64_t count) {
    if (!str || count <= 0) {
        char* empty = cm_str_alloc(0);
        empty[0] = '\0';
        return empty;
    }
    size_t len = wasm_strlen(str);
    size_t total_len = len * (size_t)count;
    char* result = cm_str_alloc(total_len);
    for (int64_t i = 0; i < count; i++) {
        for (size_t j = 0; j < len; j++) {
            result[i * len + j] = str[j];
        }
    }
    result[total_len] = '\0';
    return result;
}

char* __builtin_string_replace(const char* str, const char* from, const char* to) {
    if (!str) {
        char* empty = cm_str_alloc(0);
        empty[0] = '\0';
        return empty;
    }
    if (!from || !to) {
        size_t len = wasm_strlen(str);
        char* copy = cm_str_alloc(len);
        for (size_t i = 0; i <= len; i++) copy[i] = str[i];
        return copy;
    }
    const char* pos = wasm_strstr(str, from);
    if (!pos) {
        size_t len = wasm_strlen(str);
        char* copy = cm_str_alloc(len);
        for (size_t i = 0; i <= len; i++) copy[i] = str[i];
        return copy;
    }
    size_t str_len = wasm_strlen(str);
    size_t from_len = wasm_strlen(from);
    size_t to_len = wasm_strlen(to);
    size_t result_len = str_len - from_len + to_len;
    char* result = cm_str_alloc(result_len);
    size_t prefix_len = (size_t)(pos - str);
    for (size_t i = 0; i < prefix_len; i++) result[i] = str[i];
    for (size_t i = 0; i < to_len; i++) result[prefix_len + i] = to[i];
    const char* rest = pos + from_len;
    size_t rest_len = wasm_strlen(rest);
    for (size_t i = 0; i <= rest_len; i++) result[prefix_len + to_len + i] = rest[i];
    return result;
}


// ============================================================
// Integer to String Conversion
// ============================================================
static void wasm_int_to_str(int value, char* buffer, size_t* len) {
    int is_negative = 0;
    unsigned int uval;

    if (value < 0) {
        is_negative = 1;
        if (value == -2147483648) {
            const char* int_min = "-2147483648";
            int i = 0;
            while (int_min[i]) {
                buffer[i] = int_min[i];
                i++;
            }
            *len = i;
            return;
        }
        uval = -value;
    } else {
        uval = value;
    }

    char temp[32];
    int i = 0;
    do {
        temp[i++] = '0' + (uval % 10);
        uval /= 10;
    } while (uval > 0);

    int j = 0;
    if (is_negative) {
        buffer[j++] = '-';
    }

    while (i > 0) {
        buffer[j++] = temp[--i];
    }

    *len = j;
}

static void wasm_uint_to_str(unsigned int value, char* buffer, size_t* len) {
    char temp[32];
    int i = 0;
    do {
        temp[i++] = '0' + (value % 10);
        value /= 10;
    } while (value > 0);

    int j = 0;
    while (i > 0) {
        buffer[j++] = temp[--i];
    }

    *len = j;
}

static void wasm_int64_to_str(long long value, char* buffer, size_t* len) {
    int is_negative = 0;
    unsigned long long uval;

    if (value < 0) {
        is_negative = 1;
        uval = (unsigned long long)(-value);
    } else {
        uval = (unsigned long long)value;
    }

    char temp[32];
    int i = 0;
    do {
        temp[i++] = '0' + (uval % 10);
        uval /= 10;
    } while (uval > 0);

    int j = 0;
    if (is_negative) {
        buffer[j++] = '-';
    }

    while (i > 0) {
        buffer[j++] = temp[--i];
    }

    *len = j;
}

// ============================================================
// Escape Processing
// ============================================================
char* cm_unescape_braces(const char* str) {
    if (!str) return 0;

    size_t len = wasm_strlen(str);
    char* result = cm_str_alloc(len);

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
// Type to String Conversion
// ============================================================
char* cm_format_int(int value) {
    char* buffer = (char*)wasm_alloc(32);
    size_t len;
    wasm_int_to_str(value, buffer, &len);
    buffer[len] = '\0';
    return buffer;
}

char* cm_format_uint(unsigned int value) {
    char* buffer = (char*)wasm_alloc(32);
    size_t len;
    wasm_uint_to_str(value, buffer, &len);
    buffer[len] = '\0';
    return buffer;
}

char* cm_format_long(long long value) {
    char* buffer = (char*)wasm_alloc(32);
    size_t len = 0;

    if (value == 0) {
        buffer[0] = '0';
        buffer[1] = '\0';
        return buffer;
    }

    int is_negative = value < 0;
    unsigned long long abs_value = is_negative ? -value : value;

    // 数値を文字列に変換（逆順）
    char temp[32];
    int temp_len = 0;
    while (abs_value > 0) {
        temp[temp_len++] = '0' + (abs_value % 10);
        abs_value /= 10;
    }

    // 負の符号を追加
    if (is_negative) {
        buffer[len++] = '-';
    }

    // 逆順を正順に
    for (int i = temp_len - 1; i >= 0; i--) {
        buffer[len++] = temp[i];
    }

    buffer[len] = '\0';
    return buffer;
}

char* cm_format_ulong(unsigned long long value) {
    char* buffer = (char*)wasm_alloc(32);
    size_t len = 0;

    if (value == 0) {
        buffer[0] = '0';
        buffer[1] = '\0';
        return buffer;
    }

    // 数値を文字列に変換（逆順）
    char temp[32];
    int temp_len = 0;
    while (value > 0) {
        temp[temp_len++] = '0' + (value % 10);
        value /= 10;
    }

    // 逆順を正順に
    for (int i = temp_len - 1; i >= 0; i--) {
        buffer[len++] = temp[i];
    }

    buffer[len] = '\0';
    return buffer;
}

char* cm_format_bool(char value) {
    if (value) {
        char* buffer = (char*)wasm_alloc(5);
        buffer[0] = 't'; buffer[1] = 'r'; buffer[2] = 'u'; buffer[3] = 'e'; buffer[4] = '\0';
        return buffer;
    } else {
        char* buffer = (char*)wasm_alloc(6);
        buffer[0] = 'f'; buffer[1] = 'a'; buffer[2] = 'l'; buffer[3] = 's'; buffer[4] = 'e'; buffer[5] = '\0';
        return buffer;
    }
}

char* cm_format_char(char value) {
    char* buffer = (char*)wasm_alloc(2);
    buffer[0] = value;
    buffer[1] = '\0';
    return buffer;
}

// ============================================================
// double→最短round-trip文字列（M8: 5桁固定を撤廃し全バックエンドの出力を統一）
// ============================================================
// libc（snprintf/strtod）が無いため、桁列生成と復元検証を自前実装する。
// JSのNumber→String規則と整合: 小数点位置nが(-6, 21]は10進表記、それ以外は指数表記。

// ============================================================
// 正確な10進整形コア（#59: Dragon4系・u32リム固定長bignum）
// ============================================================
// 従来のdouble近似演算（wasm_pow10d/wasm_dtoa_prec/wasm_atod_digits）は
// 10^±300級の値で桁誤り・1ULPずれ・サブノーマル桁落ちを生んでいたため、
// 値の正確な10進展開と中点比較による整数演算のみの桁生成へ置換した。
// libc・__int128・大型テーブルは使わない（wasm32-wasi -nostdlibビルド適合）。


typedef unsigned int cm_u32;
typedef unsigned long long cm_u64;
typedef int cm_i32;

// 最大リム数: 5^1075×2^53（約2550bit）に余裕を持たせる
#define CM_BIG_LIMBS 112
// 正確な10進展開の最大桁数: doubleの最長有限展開は約767有効桁（subnormal）
#define CM_DEC_MAX 800

typedef struct {
    cm_u32 limb[CM_BIG_LIMBS];  // リトルエンディアン（limb[0]が最下位）
    int n;                      // 使用リム数（0なら値0）
} cm_big;

static void cm_big_from_u64(cm_big* x, cm_u64 v) {
    x->limb[0] = (cm_u32)(v & 0xffffffffu);
    x->limb[1] = (cm_u32)(v >> 32);
    x->n = x->limb[1] ? 2 : (x->limb[0] ? 1 : 0);
}

// x *= mul（mulは32bit）
static void cm_big_mul_u32(cm_big* x, cm_u32 mul) {
    cm_u64 carry = 0;
    for (int i = 0; i < x->n; ++i) {
        cm_u64 t = (cm_u64)x->limb[i] * mul + carry;
        x->limb[i] = (cm_u32)(t & 0xffffffffu);
        carry = t >> 32;
    }
    while (carry && x->n < CM_BIG_LIMBS) {
        x->limb[x->n++] = (cm_u32)(carry & 0xffffffffu);
        carry >>= 32;
    }
}

// x *= 5^k（5^13 = 1220703125 < 2^31 ずつ掛ける）
static void cm_big_mul_pow5(cm_big* x, int k) {
    static const cm_u32 pow5tab[14] = {1u,       5u,        25u,        125u,      625u,
                                       3125u,    15625u,    78125u,     390625u,   1953125u,
                                       9765625u, 48828125u, 244140625u, 1220703125u};
    while (k >= 13) {
        cm_big_mul_u32(x, pow5tab[13]);
        k -= 13;
    }
    if (k > 0)
        cm_big_mul_u32(x, pow5tab[k]);
}

// x <<= k ビット
static void cm_big_shl(cm_big* x, int k) {
    if (x->n == 0 || k <= 0)
        return;
    int limb_shift = k >> 5;
    int bit_shift = k & 31;
    int new_n = x->n + limb_shift + (bit_shift ? 1 : 0);
    if (new_n > CM_BIG_LIMBS)
        new_n = CM_BIG_LIMBS;
    for (int i = new_n - 1; i >= 0; --i) {
        int src = i - limb_shift;
        cm_u32 hi = (src >= 0 && src < x->n) ? x->limb[src] : 0;
        cm_u32 lo = (src - 1 >= 0 && src - 1 < x->n) ? x->limb[src - 1] : 0;
        x->limb[i] = bit_shift ? ((hi << bit_shift) | (bit_shift ? (lo >> (32 - bit_shift)) : 0))
                               : hi;
    }
    x->n = new_n;
    while (x->n > 0 && x->limb[x->n - 1] == 0)
        x->n--;
}

// x /= div（32bit）し、余りを返す
static cm_u32 cm_big_divmod_u32(cm_big* x, cm_u32 div) {
    cm_u64 rem = 0;
    for (int i = x->n - 1; i >= 0; --i) {
        cm_u64 cur = (rem << 32) | x->limb[i];
        x->limb[i] = (cm_u32)(cur / div);
        rem = cur % div;
    }
    while (x->n > 0 && x->limb[x->n - 1] == 0)
        x->n--;
    return (cm_u32)rem;
}

// 比較: a<b→-1, a==b→0, a>b→1
static int cm_big_cmp(const cm_big* a, const cm_big* b) {
    if (a->n != b->n)
        return a->n < b->n ? -1 : 1;
    for (int i = a->n - 1; i >= 0; --i) {
        if (a->limb[i] != b->limb[i])
            return a->limb[i] < b->limb[i] ? -1 : 1;
    }
    return 0;
}

// ------------------------------------------------------------
// 正確な10進展開
// ------------------------------------------------------------

// v = m×2^E（m>0）の正確な10進展開。
// digits（'1'..'9'始まりの有効桁列、NUL終端）と exp10（先頭桁の10進指数）を返し、桁数を返す。
// 展開は有限（2^-kは有限小数）なので誤差は一切ない
static int cm_exact_decimal(cm_u64 m, int E, char* digits, int* exp10_out) {
    cm_big big;
    int frac_digits = 0;  // 小数部の桁数（10^-frac_digitsの位まで）
    cm_big_from_u64(&big, m);
    if (E >= 0) {
        cm_big_shl(&big, E);
    } else {
        // m / 2^-E = m×5^-E / 10^-E
        cm_big_mul_pow5(&big, -E);
        frac_digits = -E;
    }
    // 10進文字列化（1e9ずつ割る）
    char tmp[CM_DEC_MAX + 16];
    int len = 0;
    while (big.n > 0) {
        cm_u32 r = cm_big_divmod_u32(&big, 1000000000u);
        for (int i = 0; i < 9; ++i) {
            tmp[len++] = (char)('0' + (r % 10u));
            r /= 10u;
        }
    }
    while (len > 1 && tmp[len - 1] == '0')
        len--;  // 先頭（=tmp末尾）の余分な0を除去
    // tmpは逆順（tmp[0]が最下位桁）。末尾の0（最下位）は有効桁から外し、位置はexp10で表す
    int low_zeros = 0;
    while (low_zeros < len - 1 && tmp[low_zeros] == '0')
        low_zeros++;
    int nd = len - low_zeros;
    for (int i = 0; i < nd; ++i)
        digits[i] = tmp[len - 1 - i];
    digits[nd] = 0;
    // 先頭桁の10進指数: 整数としての桁数len、全体はさらに10^-frac_digits倍
    *exp10_out = (len - 1) - frac_digits;
    return nd;
}

// ------------------------------------------------------------
// 半偶数丸め（正確展開からp桁を切り出す）
// ------------------------------------------------------------

// full（nd桁・正確）からp有効桁へ半偶数丸めする。
// out（NUL終端）に桁列、戻り値は丸め繰り上がりで桁が増えた場合1（exp10を+1する）
static int cm_round_digits(const char* full, int nd, int p, char* out) {
    if (p >= nd) {
        for (int i = 0; i < nd; ++i)
            out[i] = full[i];
        for (int i = nd; i < p; ++i)
            out[i] = '0';
        out[p] = 0;
        return 0;
    }
    for (int i = 0; i < p; ++i)
        out[i] = full[i];
    out[p] = 0;
    // 丸め判定: 次桁と残りの正確な情報
    char next = full[p];
    int round_up;
    if (next > '5') {
        round_up = 1;
    } else if (next < '5') {
        round_up = 0;
    } else {
        // 残りが全て0なら正確な半分→偶数へ、そうでなければ切り上げ
        int exact_half = 1;
        for (int i = p + 1; i < nd; ++i) {
            if (full[i] != '0') {
                exact_half = 0;
                break;
            }
        }
        round_up = exact_half ? ((out[p - 1] - '0') & 1) : 1;
    }
    if (round_up) {
        int i = p - 1;
        while (i >= 0) {
            if (out[i] != '9') {
                out[i]++;
                break;
            }
            out[i] = '0';
            i--;
        }
        if (i < 0) {
            // 全桁繰り上がり: 1000...0
            out[0] = '1';
            for (int j = 1; j < p; ++j)
                out[j] = '0';
            out[p] = 0;
            return 1;
        }
    }
    return 0;
}

// ------------------------------------------------------------
// round-trip判定（中点との正確比較）
// ------------------------------------------------------------

// c×10^k と M×2^F の比較（c,Mはu64に収まる整数）: -1/0/1
static int cm_cmp_scaled(cm_u64 c, int k, cm_u64 M, int F) {
    cm_big L, R;
    cm_big_from_u64(&L, c);
    cm_big_from_u64(&R, M);
    // 10^k = 2^k×5^k。5の冪は片側に掛けて消し、2の指数（l2/r2）は別途正規化する
    int l2 = k, r2 = F;
    if (k >= 0) {
        cm_big_mul_pow5(&L, k);
    } else {
        // 両辺×5^-k: 5の冪はR側に移る。2の指数はl2=k, r2=Fのまま変わらない
        cm_big_mul_pow5(&R, -k);
    }
    // 2の指数差を非負側に寄せる
    int d = l2 - r2;
    if (d >= 0) {
        cm_big_shl(&L, d);
    } else {
        cm_big_shl(&R, -d);
    }
    return cm_big_cmp(&L, &R);
}

// 候補 c×10^k が v=m×2^E（mant_bits桁の仮数、正規化最小仮数min_m）へ正しく丸まるか。
// 隣接表現との中点（半開区間+偶数タイ）で判定する
static int cm_roundtrips(cm_u64 c, int k, cm_u64 m, int E, cm_u64 min_m, int E_min) {
    // 上側中点: (2m+1)×2^(E-1)
    int hi_cmp = cm_cmp_scaled(c, k, 2 * m + 1, E - 1);
    // 下側中点: 仮数が正規化最小（かつE>E_min）なら指数が1下がる側の隙間は半分
    int lo_cmp;
    if (m == min_m && E > E_min) {
        lo_cmp = cm_cmp_scaled(c, k, 4 * m - 1, E - 2);
    } else {
        lo_cmp = cm_cmp_scaled(c, k, 2 * m - 1, E - 1);
    }
    // 開区間内は常にOK。中点ちょうどは偶数仮数のときのみv側へ丸まる
    if (hi_cmp < 0 && lo_cmp > 0)
        return 1;
    if ((hi_cmp == 0 || lo_cmp == 0) && (m & 1) == 0)
        return 1;
    return 0;
}

// ------------------------------------------------------------
// 公開インターフェース
// ------------------------------------------------------------

// IEEE754分解の結果
typedef struct {
    cm_u64 m;     // 仮数（暗黙ビット込み。subnormalは生のまま）
    int E;        // v = m×2^E
    cm_u64 min_m; // 正規化数の最小仮数（2^52 / 2^23）
    int E_min;    // 最小指数（subnormal含む最下限）
} cm_fp_parts;

static void cm_decompose_double(double value, cm_fp_parts* out) {
    union {
        double d;
        cm_u64 u;
    } bits;
    bits.d = value;
    cm_u64 frac = bits.u & 0xfffffffffffffull;
    int biased = (int)((bits.u >> 52) & 0x7ff);
    if (biased == 0) {
        out->m = frac;
        out->E = -1074;
    } else {
        out->m = frac | (1ull << 52);
        out->E = biased - 1075;
    }
    out->min_m = 1ull << 52;
    out->E_min = -1074;
}

static void cm_decompose_float(float value, cm_fp_parts* out) {
    union {
        float f;
        cm_u32 u;
    } bits;
    bits.f = value;
    cm_u32 frac = bits.u & 0x7fffffu;
    int biased = (int)((bits.u >> 23) & 0xff);
    if (biased == 0) {
        out->m = frac;
        out->E = -149;
    } else {
        out->m = frac | (1u << 23);
        out->E = biased - 150;
    }
    out->min_m = 1u << 23;
    out->E_min = -149;
}

// 最短round-trip桁列の生成（value > 0・有限）。
// float_sourceが真ならfloat精度（最大9桁・float中点）で判定する。
// digitsへ桁列（NUL終端）、*exp10_outへ先頭桁の10進指数を書き、桁数を返す
static int cm_exact_shortest(double value, int float_source, char* digits, int* exp10_out) {
    cm_fp_parts fp;
    if (float_source) {
        cm_decompose_float((float)value, &fp);
    } else {
        cm_decompose_double(value, &fp);
    }
    static char full[CM_DEC_MAX];
    int full_exp10 = 0;
    int nd = cm_exact_decimal(fp.m, fp.E, full, &full_exp10);
    int max_p = float_source ? 9 : 17;
    char cand[24];
    for (int p = 1; p <= max_p; ++p) {
        int bumped = cm_round_digits(full, nd, p, cand);
        int e10 = full_exp10 + bumped;
        // 候補を整数cへ（p<=17なのでu64に収まる）
        cm_u64 c = 0;
        for (int i = 0; i < p; ++i)
            c = c * 10ull + (cm_u64)(cand[i] - '0');
        int k = e10 - p + 1;
        if (cm_roundtrips(c, k, fp.m, fp.E, fp.min_m, fp.E_min)) {
            for (int i = 0; i <= p; ++i)
                digits[i] = cand[i];
            *exp10_out = e10;
            return p;
        }
    }
    // 到達しない（17桁/9桁は常にround-tripする）が、安全側で正確展開の先頭max_p桁を返す
    int bumped = cm_round_digits(full, nd, max_p, digits);
    *exp10_out = full_exp10 + bumped;
    return max_p;
}

// p有効桁への正確な丸め（value > 0・有限、p >= 1）。
// digitsへ桁列（NUL終端）、*exp10_outへ先頭桁の10進指数を書く
static void cm_exact_prec(double value, int p, char* digits, int* exp10_out) {
    cm_fp_parts fp;
    cm_decompose_double(value, &fp);
    static char full[CM_DEC_MAX];
    int full_exp10 = 0;
    int nd = cm_exact_decimal(fp.m, fp.E, full, &full_exp10);
    if (p > CM_DEC_MAX - 1)
        p = CM_DEC_MAX - 1;
    int bumped = cm_round_digits(full, nd, p, digits);
    *exp10_out = full_exp10 + bumped;
}

// 小数点以下N桁の固定表記（printfの%.Nf相当・半偶数丸め）を正確に生成する（value > 0・有限）。
// out_int: 整数部（NUL終端・最低"0"）、out_frac: 小数部N桁（NUL終端。N=0なら空文字列）
static void cm_exact_fixed(double value, int N, char* out_int, int out_int_cap, char* out_frac) {
    cm_fp_parts fp;
    cm_decompose_double(value, &fp);
    static char full[CM_DEC_MAX];
    int full_exp10 = 0;
    int nd = cm_exact_decimal(fp.m, fp.E, full, &full_exp10);
    // 有効桁数に換算: 小数点以下N桁 = 先頭から (full_exp10 + 1 + N) 桁
    int p = full_exp10 + 1 + N;
    char rounded[CM_DEC_MAX];
    int e10;
    if (p <= 0) {
        // 全桁が丸め落ち: 0.5×10^-N との比較で0か10^-Nかを決める（半偶数: ちょうど半分は0側=偶数）
        // full×10^full_exp10 と 0.5×10^-N の比較 = 先頭桁位置で判定
        int cmp;
        if (full_exp10 + 1 + N == 0) {
            // 先頭桁が丸め位置の直後: 5より上なら繰り上げ、5ちょうどは残りが0なら偶数(0)側
            if (full[0] > '5') {
                cmp = 1;
            } else if (full[0] < '5') {
                cmp = -1;
            } else {
                cmp = (nd > 1) ? 1 : 0;
            }
        } else {
            cmp = -1;  // さらに小さい（先頭桁がもっと下の位）
        }
        out_int[0] = '0';
        out_int[1] = 0;
        for (int i = 0; i < N; ++i)
            out_frac[i] = '0';
        out_frac[N] = 0;
        if (cmp > 0 && N > 0)
            out_frac[N - 1] = '1';
        else if (cmp > 0 && N == 0)
            out_int[0] = '1';
        return;
    }
    int bumped = cm_round_digits(full, nd, p, rounded);
    e10 = full_exp10 + bumped;
    int int_len = e10 + 1;  // 整数部の桁数（1以上とは限らない）
    int w = 0;
    // roundedは常にp文字（繰り上がり時は"10..0"でe10が+1済み）。p文字以降の位は'0'
    if (int_len <= 0) {
        out_int[w++] = '0';
    } else {
        for (int i = 0; i < int_len && w < out_int_cap - 1; ++i)
            out_int[w++] = (i < p) ? rounded[i] : '0';
    }
    out_int[w] = 0;
    // 小数部: 位置 int_len .. int_len+N-1（負位置は'0'）
    for (int i = 0; i < N; ++i) {
        int pos = int_len + i;
        char ch = '0';
        if (pos >= 0 && pos < p)
            ch = rounded[pos];
        out_frac[i] = ch;
    }
    out_frac[N] = 0;
}


// 浮動小数の最短round-trip整形（native実装と同一規則）。
// float_sourceが真のときはfloat由来の値としてfloat精度（最大9桁）でround-trip判定する。
// 従来は「(double)(float)value == value ならfloat精度を採用」の値ベース判定だったが、
// 2^53等floatでも偶然正確に表現できる純粋なdouble値へ誤発火し7桁へ桁落ちしていた（#58）。
// float由来かは値からは判別できないため、呼び出し側が型情報で経路を分ける
static char* wasm_format_fp(double value, int float_source) {
    char* buffer = (char*)wasm_alloc(64);

    // NaN/Inf/0（従来トークンを維持）
    if (value != value) {
        buffer[0] = 'n';
        buffer[1] = 'a';
        buffer[2] = 'n';
        buffer[3] = 0;
        return buffer;
    }
    int is_negative = 0;
    if (value < 0) {
        is_negative = 1;
        value = -value;
    }
    if (value > 1.7976931348623157e308) {
        size_t len = 0;
        if (is_negative)
            buffer[len++] = '-';
        buffer[len++] = 'i';
        buffer[len++] = 'n';
        buffer[len++] = 'f';
        buffer[len] = 0;
        return buffer;
    }
    if (value == 0.0) {
        buffer[0] = '0';
        buffer[1] = 0;
        return buffer;
    }

    // round-tripする最小桁数の桁列を正確整数演算で選ぶ（#59）。
    // double値は常にdouble精度（最大17桁）、float由来の値はfloat精度（最大9桁・float中点）で判定する
    char digits[24];
    int exp10 = 0;
    int nd = cm_exact_shortest(value, float_source, digits, &exp10);
    // 末尾の0を除去（保険。最短選択では通常発生しない）
    while (nd > 1 && digits[nd - 1] == '0')
        nd--;

    // JS互換の整形: n = 小数点の位置
    int n = exp10 + 1;
    size_t len = 0;
    if (is_negative)
        buffer[len++] = '-';

    if (n >= 1 && n <= 21) {
        if (nd <= n) {
            for (int i = 0; i < nd; ++i)
                buffer[len++] = digits[i];
            for (int i = 0; i < n - nd; ++i)
                buffer[len++] = '0';
        } else {
            for (int i = 0; i < n; ++i)
                buffer[len++] = digits[i];
            buffer[len++] = '.';
            for (int i = n; i < nd; ++i)
                buffer[len++] = digits[i];
        }
    } else if (n <= 0 && n > -6) {
        buffer[len++] = '0';
        buffer[len++] = '.';
        for (int i = 0; i < -n; ++i)
            buffer[len++] = '0';
        for (int i = 0; i < nd; ++i)
            buffer[len++] = digits[i];
    } else {
        buffer[len++] = digits[0];
        if (nd > 1) {
            buffer[len++] = '.';
            for (int i = 1; i < nd; ++i)
                buffer[len++] = digits[i];
        }
        buffer[len++] = 'e';
        int ev = n - 1;
        if (ev >= 0) {
            buffer[len++] = '+';
        } else {
            buffer[len++] = '-';
            ev = -ev;
        }
        char eb[8];
        int el = 0;
        if (ev == 0)
            eb[el++] = '0';
        while (ev > 0) {
            eb[el++] = (char)('0' + ev % 10);
            ev /= 10;
        }
        while (el > 0)
            buffer[len++] = eb[--el];
    }
    buffer[len] = 0;
    return buffer;
}

char* cm_format_double(double value) {
    return wasm_format_fp(value, 0);
}

char* cm_format_float(float value) {
    // float値はfloat精度の最短round-trip桁で整形する（#58: 型情報ベースの専用経路）
    return wasm_format_fp((double)value, 1);
}

// 明示stringキャスト用（M8: 従来wasmに実体が無くリンク切れの危険があった）
char* cm_double_to_string(double value) {
    return cm_format_double(value);
}

char* cm_float_to_string(float value) {
    // float値の文字列化はfloat精度の整形経路を使う（#58）
    return cm_format_float(value);
}

char* cm_format_double_precision(double value, int precision) {
    // printfの%.Nfと同じ半偶数丸めの固定小数表記を正確な10進展開から生成する（#73問題3。
    // 従来の+0.5e-N加算は二重丸めで2.675:.2→2.68系の誤差を生み、precision=0で末尾ドットが残り、
    // 整数部のint切り捨ては32bitで溢れていた）
    if (precision < 0)
        precision = 6;
    if (precision > 330)
        precision = 330;  // doubleの小数部有限展開の上限+余裕（バッファ保護）
    if (value != value) {
        char* buffer = (char*)wasm_alloc(4);
        buffer[0] = 'n'; buffer[1] = 'a'; buffer[2] = 'n'; buffer[3] = 0;
        return buffer;
    }
    int is_negative = 0;
    if (value < 0) {
        is_negative = 1;
        value = -value;
    }
    if (value > 1.7976931348623157e308) {
        char* buffer = (char*)wasm_alloc(5);
        size_t len = 0;
        if (is_negative)
            buffer[len++] = '-';
        buffer[len++] = 'i'; buffer[len++] = 'n'; buffer[len++] = 'f';
        buffer[len] = 0;
        return buffer;
    }
    static char ipart[340];
    static char fpart[340];
    if (value == 0.0) {
        ipart[0] = '0';
        ipart[1] = 0;
        for (int i = 0; i < precision; ++i)
            fpart[i] = '0';
        fpart[precision] = 0;
        is_negative = 0;  // -0は0へ正規化（ランタイム共通表記）
    } else {
        cm_exact_fixed(value, precision, ipart, (int)sizeof(ipart), fpart);
    }
    size_t ilen = wasm_strlen(ipart);
    char* buffer = (char*)wasm_alloc(ilen + (size_t)precision + 4);
    size_t len = 0;
    if (is_negative)
        buffer[len++] = '-';
    for (size_t i = 0; i < ilen; ++i)
        buffer[len++] = ipart[i];
    if (precision > 0) {
        buffer[len++] = '.';
        for (int i = 0; i < precision; ++i)
            buffer[len++] = fpart[i];
    }
    buffer[len] = 0;
    return buffer;
}

// ============================================================
// Integer Format Variants
// ============================================================
char* cm_format_int_hex(long long value) {
    char* buffer = (char*)wasm_alloc(32);
    unsigned long long uval = (unsigned long long)value;

    char hex_chars[] = "0123456789abcdef";
    char temp[32];
    int i = 0;

    if (uval == 0) {
        buffer[0] = '0';
        buffer[1] = '\0';
        return buffer;
    }

    while (uval > 0) {
        temp[i++] = hex_chars[uval % 16];
        uval /= 16;
    }

    // WASMでは線形メモリオフセットなので0xプレフィックスは付けない
    int j = 0;
    while (i > 0) {
        buffer[j++] = temp[--i];
    }
    buffer[j] = '\0';

    return buffer;
}

char* cm_format_int_HEX(long long value) {
    char* buffer = (char*)wasm_alloc(32);
    unsigned long long uval = (unsigned long long)value;

    char hex_chars[] = "0123456789ABCDEF";
    char temp[32];
    int i = 0;

    if (uval == 0) {
        buffer[0] = '0';
        buffer[1] = '\0';
        return buffer;
    }

    while (uval > 0) {
        temp[i++] = hex_chars[uval % 16];
        uval /= 16;
    }

    // WASMでは線形メモリオフセットなので0xプレフィックスは付けない
    int j = 0;
    while (i > 0) {
        buffer[j++] = temp[--i];
    }
    buffer[j] = '\0';

    return buffer;
}

char* cm_format_int_binary(long long value) {
    char* buffer = (char*)wasm_alloc(65);
    unsigned long long uval = (unsigned long long)value;

    if (uval == 0) {
        buffer[0] = '0';
        buffer[1] = '\0';
        return buffer;
    }

    char temp[64];
    int i = 0;

    while (uval > 0) {
        temp[i++] = (uval % 2) ? '1' : '0';
        uval /= 2;
    }

    int j = 0;
    while (i > 0) {
        buffer[j++] = temp[--i];
    }
    buffer[j] = '\0';

    return buffer;
}

char* cm_format_int_octal(long long value) {
    char* buffer = (char*)wasm_alloc(32);
    unsigned long long uval = (unsigned long long)value;

    if (uval == 0) {
        buffer[0] = '0';
        buffer[1] = '\0';
        return buffer;
    }

    char temp[32];
    int i = 0;

    while (uval > 0) {
        temp[i++] = '0' + (uval % 8);
        uval /= 8;
    }

    int j = 0;
    while (i > 0) {
        buffer[j++] = temp[--i];
    }
    buffer[j] = '\0';

    return buffer;
}

// ============================================================
// Double Format Variants
// ============================================================
// 精度指定つき指数表記（{pi:.2e} → 3.14e+00。指数はC/printf互換の2桁ゼロ埋めが正準仕様。R20）
char* cm_format_double_exp_prec(double value, int precision, int uppercase) {
    // printfの%.Neと同じ半偶数丸めの指数表記を正確な10進展開から生成する（#59。
    // 従来は反復スケーリング+0.5加算の近似丸めで、指数は2桁固定のため|exp|>=100が壊れていた）
    int frac_digits = (precision < 0) ? 6 : precision;
    if (frac_digits > 40)
        frac_digits = 40;  // バッファ保護（実用域を十分覆う）
    char* buffer = (char*)wasm_alloc(64 + (size_t)frac_digits);
    if (value != value) {
        buffer[0] = 'n'; buffer[1] = 'a'; buffer[2] = 'n'; buffer[3] = 0;
        return buffer;
    }
    int is_negative = 0;
    if (value < 0) {
        is_negative = 1;
        value = -value;
    }
    if (value > 1.7976931348623157e308) {
        size_t ilen = 0;
        if (is_negative)
            buffer[ilen++] = '-';
        buffer[ilen++] = 'i'; buffer[ilen++] = 'n'; buffer[ilen++] = 'f';
        buffer[ilen] = 0;
        return buffer;
    }
    static char digits[48];
    int exp10 = 0;
    if (value == 0.0) {
        for (int i = 0; i <= frac_digits; ++i)
            digits[i] = '0';
        digits[frac_digits + 1] = 0;
        is_negative = 0;  // -0は0へ正規化
    } else {
        cm_exact_prec(value, frac_digits + 1, digits, &exp10);
    }
    size_t idx = 0;
    if (is_negative)
        buffer[idx++] = '-';
    buffer[idx++] = digits[0];
    if (frac_digits > 0) {
        buffer[idx++] = '.';
        for (int i = 1; i <= frac_digits; ++i)
            buffer[idx++] = digits[i];
    }
    buffer[idx++] = uppercase ? 'E' : 'e';
    int exponent = exp10;
    if (exponent < 0) {
        buffer[idx++] = '-';
        exponent = -exponent;
    } else {
        buffer[idx++] = '+';
    }
    // printf互換: 指数は最低2桁ゼロ埋め、3桁以上はそのまま
    char eb[8];
    int el = 0;
    while (exponent > 0) {
        eb[el++] = (char)('0' + exponent % 10);
        exponent /= 10;
    }
    while (el < 2)
        eb[el++] = '0';
    while (el > 0)
        buffer[idx++] = eb[--el];
    buffer[idx] = 0;
    return buffer;
}

char* cm_format_double_scientific(double value, int uppercase) {
    return cm_format_double_exp_prec(value, -1, uppercase);
}

char* cm_format_double_exp(double value) {
    return cm_format_double_scientific(value, 0);
}

char* cm_format_double_EXP(double value) {
    return cm_format_double_scientific(value, 1);
}

// ============================================================
// 数値書式指定子の一元適用（R20: nativeのcm_apply_numeric_specと同一規則）
// ============================================================
void cm_string_free(char* str);

// spec文字列（\"{...}\"内のコロン以降・コロン含む）から末尾の型文字を返す
static char wasm_spec_type_char(const char* specifier) {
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

// specの精度（\".N\"）を返す（無ければ-1）
static int wasm_spec_precision(const char* specifier) {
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

// 幅・整列・ゼロ埋めを変換済み値文字列へ適用する（数値の既定整列は右詰め・ゼロ埋め負数は符号保持）
static char* wasm_apply_numeric_spec(const char* specifier, char* base_value) {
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

// \"{...}\"のコロン以降（コロン含む）をbufへ抽出する
static void wasm_extract_specifier(const char* format, size_t start, size_t end, char* buf,
                                   size_t bufsize) {
    buf[0] = '\0';
    for (size_t i = start + 1; i < end; i++) {
        if (format[i] == ':') {
            size_t n = end - i;
            if (n >= bufsize)
                n = bufsize - 1;
            for (size_t k = 0; k < n; k++)
                buf[k] = format[i + k];
            buf[n] = '\0';
            return;
        }
    }
}

// ============================================================
// String Utilities
// ============================================================
// 連結チェーン最適化（H9第5段）: a+b+c(+d)を1回の確保で連結する
char* cm_string_concat3(const char* a, const char* b, const char* c) {
    if (!a) a = "";
    if (!b) b = "";
    if (!c) c = "";
    size_t la = cm_string_byte_len(a);
    size_t lb = cm_string_byte_len(b);
    size_t lc = cm_string_byte_len(c);
    char* result = cm_str_alloc(la + lb + lc);
    for (size_t i = 0; i < la; i++) result[i] = a[i];
    for (size_t i = 0; i < lb; i++) result[la + i] = b[i];
    for (size_t i = 0; i < lc; i++) result[la + lb + i] = c[i];
    result[la + lb + lc] = '\0';
    return result;
}

char* cm_string_concat4(const char* a, const char* b, const char* c, const char* d) {
    if (!a) a = "";
    if (!b) b = "";
    if (!c) c = "";
    if (!d) d = "";
    size_t la = cm_string_byte_len(a);
    size_t lb = cm_string_byte_len(b);
    size_t lc = cm_string_byte_len(c);
    size_t ld = cm_string_byte_len(d);
    char* result = cm_str_alloc(la + lb + lc + ld);
    for (size_t i = 0; i < la; i++) result[i] = a[i];
    for (size_t i = 0; i < lb; i++) result[la + i] = b[i];
    for (size_t i = 0; i < lc; i++) result[la + lb + i] = c[i];
    for (size_t i = 0; i < ld; i++) result[la + lb + lc + i] = d[i];
    result[la + lb + lc + ld] = '\0';
    return result;
}

char* cm_string_concat(const char* left, const char* right) {
    if (!left) left = "";
    if (!right) right = "";

    size_t len1 = cm_string_byte_len(left);
    size_t len2 = cm_string_byte_len(right);
    char* result = cm_str_alloc(len1 + len2);

    for (size_t i = 0; i < len1; i++) {
        result[i] = left[i];
    }
    for (size_t i = 0; i < len2; i++) {
        result[len1 + i] = right[i];
    }

    return result;
}

// 文一時文字列の解放（C12 dropパス）。cm_string_concat・cm_*_to_string等が返した無名一時の解放に使う。NULLは無視する
void cm_string_free(char* str) {
    if (str) {
        // ヘッダ付き文字列は確保起点（ヘッダ先頭）を解放する（H9第4段）
        if (cm_str_hdr(str)) {
            // 解放前にマジックを消去し、ブロック再利用時の残留ヘッダ誤認を防ぐ
            CmStrHdr* hdr = (CmStrHdr*)(str - sizeof(CmStrHdr));
            char* raw = str - hdr->reserved;
            hdr->magic = 0;
            hdr->magic2 = 0;
            wasm_free(raw);
        } else {
            wasm_free(str);
        }
    }
}

// ============================================================
// StringBuilder（H9第1段）: 容量倍増の可変バッファへ償却O(1)で追記する。
// ループ連結のO(n²)（毎回strlen+全コピー）をO(n)へ置き換える（native版と同一シグネチャ）
// ============================================================

typedef struct {
    char* data;
    size_t len;
    size_t cap;
} CmStringBuilder;

int64_t cm_sb_create(void) {
    CmStringBuilder* sb = (CmStringBuilder*)wasm_alloc(sizeof(CmStringBuilder));
    if (!sb) {
        return 0;
    }
    sb->cap = 16;
    sb->len = 0;
    sb->data = (char*)wasm_alloc(sb->cap);
    if (!sb->data) {
        wasm_free(sb);
        return 0;
    }
    return (int64_t)(intptr_t)sb;
}

void cm_sb_append(int64_t handle, const char* s) {
    CmStringBuilder* sb = (CmStringBuilder*)(intptr_t)handle;
    if (!sb || !s) {
        return;
    }
    size_t add = wasm_strlen(s);
    if (add == 0) {
        return;
    }
    if (sb->len + add > sb->cap) {
        size_t new_cap = sb->cap;
        while (sb->len + add > new_cap) {
            new_cap *= 2;
        }
        char* new_data = (char*)wasm_alloc(new_cap);
        if (!new_data) {
            return;
        }
        for (size_t i = 0; i < sb->len; i++) {
            new_data[i] = sb->data[i];
        }
        wasm_free(sb->data);
        sb->data = new_data;
        sb->cap = new_cap;
    }
    for (size_t i = 0; i < add; i++) {
        sb->data[sb->len + i] = s[i];
    }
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
    for (size_t i = 0; i < sb->len; i++) {
        result[i] = sb->data[i];
    }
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
            wasm_free(sb->data);
        }
        wasm_free(sb);
    }
}

char* cm_int_to_string(int value) {
    return cm_format_int(value);
}

char* cm_uint_to_string(unsigned int value) {
    return cm_format_uint(value);
}

char* cm_long_to_string(int64_t value) {
    return cm_format_long(value);
}

char* cm_ulong_to_string(uint64_t value) {
    return cm_format_ulong(value);
}

char* cm_char_to_string(char value) {
    return cm_format_char(value);
}

char* cm_bool_to_string(char value) {
    return cm_format_bool(value);
}

// ============================================================
// Format Spec Extraction
// ============================================================
// プレースホルダーからフォーマット指定子を抽出
// 例: "{name:x}" -> 'x', "{value:b}" -> 'b', "{foo}" -> '\0'
static char extract_format_spec(const char* format, size_t start, size_t end) {
    // start は '{' の位置、end は '}' の位置
    for (size_t i = start + 1; i < end; i++) {
        if (format[i] == ':' && i + 1 < end) {
            return format[i + 1];  // ':' の次の文字を返す
        }
    }
    return '\0';  // フォーマット指定子なし
}

// ============================================================
// Format Replace Functions
// ============================================================
char* cm_format_replace(const char* format, const char* value) {
    if (!format) return 0;
    if (!value) value = "";

    size_t fmt_len = wasm_strlen(format);

    size_t start = 0;
    int found = 0;
    for (size_t i = 0; i < fmt_len; i++) {
        if (format[i] == '{') {
            if (i + 1 < fmt_len && format[i + 1] == '{') {
                // エスケープされた{{はプレースホルダ開始とみなさない
                i++;
                continue;
            }
            start = i;
            found = 1;
            break;
        }
    }

    if (!found) {
        char* result = cm_str_alloc(fmt_len);
        for (size_t i = 0; i < fmt_len; i++) {
            result[i] = format[i];
        }
        result[fmt_len] = '\0';
        return result;
    }

    size_t end = start;
    for (size_t i = start + 1; i < fmt_len; i++) {
        if (format[i] == '}') {
            end = i;
            break;
        }
    }

    if (end == start) {
        char* result = cm_str_alloc(fmt_len);
        for (size_t i = 0; i < fmt_len; i++) {
            result[i] = format[i];
        }
        result[fmt_len] = '\0';
        return result;
    }

    // 値中の波括弧はエスケープ（{→{{・}→}}）して挿入する（R24: 評価済み値の{}を後続の
    // プレースホルダ走査が再解釈し補間が総崩れになるのを防ぐ。最終段のunescapeが復元する）
    size_t extra = 0;
    for (size_t i = 0; value[i]; i++) {
        if (value[i] == '{' || value[i] == '}')
            extra++;
    }

    size_t placeholder_len = end - start + 1;
    size_t val_len = wasm_strlen(value);
    size_t result_len = fmt_len - placeholder_len + val_len + extra + 1;
    char* result = (char*)wasm_alloc(result_len);

    size_t result_idx = 0;
    for (size_t i = 0; i < start; i++) {
        result[result_idx++] = format[i];
    }

    for (size_t i = 0; i < val_len; i++) {
        if (value[i] == '{' || value[i] == '}')
            result[result_idx++] = value[i];
        result[result_idx++] = value[i];
    }

    for (size_t i = end + 1; i < fmt_len; i++) {
        result[result_idx++] = format[i];
    }
    result[result_idx] = '\0';

    return result;
}

char* cm_format_replace_int(const char* format, int value) {
    if (!format) return 0;

    size_t fmt_len = wasm_strlen(format);

    // プレースホルダーを探す
    size_t start = 0;
    int found = 0;
    for (size_t i = 0; i < fmt_len; i++) {
        if (format[i] == '{') {
            if (i + 1 < fmt_len && format[i + 1] == '{') {
                // エスケープされた{{はプレースホルダ開始とみなさない
                i++;
                continue;
            }
            start = i;
            found = 1;
            break;
        }
    }

    if (!found) {
        char* result = cm_str_alloc(fmt_len);
        for (size_t i = 0; i < fmt_len; i++) {
            result[i] = format[i];
        }
        result[fmt_len] = '\0';
        return result;
    }

    size_t end = start;
    for (size_t i = start + 1; i < fmt_len; i++) {
        if (format[i] == '}') {
            end = i;
            break;
        }
    }

    // フォーマット指定子を抽出
    char spec = extract_format_spec(format, start, end);
    
    // 指定子に応じた値の文字列化（幅・整列・ゼロ埋めはwasm_apply_numeric_specで一元適用。R20）
    char specifier[32];
    wasm_extract_specifier(format, start, end, specifier, sizeof(specifier));
    // 型文字は末尾から取り直す（":8x"等の幅+基数複合はextract_format_specでは拾えない）
    {
        char tc = wasm_spec_type_char(specifier);
        if (tc)
            spec = tc;
    }

    char* value_str;
    switch (spec) {
        case 'x':
            value_str = cm_format_int_hex((long long)(unsigned int)value);  // 整数には0xプレフィックスなし
            break;
        case 'X':
            value_str = cm_format_int_HEX((long long)(unsigned int)value);  // 整数には0xプレフィックスなし
            break;
        case 'b':
            value_str = cm_format_int_binary((long long)(unsigned int)value);
            break;
        case 'o':
            value_str = cm_format_int_octal((long long)(unsigned int)value);
            break;
        case 'c':
            // 文字変換（#73問題1: :cはjsのみ対応だった。ASCII域を想定）
            value_str = cm_format_char((char)value);
            break;
        default:
            value_str = cm_format_int(value);
            break;
    }

    char* formatted_value = wasm_apply_numeric_spec(specifier, value_str);

    // 置換は共通のcm_format_replaceへ委譲する（R24の波括弧エスケープを共有）
    return cm_format_replace(format, formatted_value);
}

char* cm_format_replace_uint(const char* format, unsigned int value) {
    if (!format) return 0;

    size_t fmt_len = wasm_strlen(format);

    // プレースホルダーを探す
    size_t start = 0;
    int found = 0;
    for (size_t i = 0; i < fmt_len; i++) {
        if (format[i] == '{') {
            if (i + 1 < fmt_len && format[i + 1] == '{') {
                // エスケープされた{{はプレースホルダ開始とみなさない
                i++;
                continue;
            }
            start = i;
            found = 1;
            break;
        }
    }

    if (!found) {
        char* result = cm_str_alloc(fmt_len);
        for (size_t i = 0; i < fmt_len; i++) {
            result[i] = format[i];
        }
        result[fmt_len] = '\0';
        return result;
    }

    size_t end = start;
    for (size_t i = start + 1; i < fmt_len; i++) {
        if (format[i] == '}') {
            end = i;
            break;
        }
    }

    // フォーマット指定子を抽出
    char spec = extract_format_spec(format, start, end);
    
    // 指定子に応じた値の文字列化
    char* value_str;
    switch (spec) {
        case 'x':
            value_str = cm_format_int_hex((long long)value);  // 整数には0xプレフィックスなし
            break;
        case 'X':
            value_str = cm_format_int_HEX((long long)value);  // 整数には0xプレフィックスなし
            break;
        case 'b':
            value_str = cm_format_int_binary((long long)value);
            break;
        case 'o':
            value_str = cm_format_int_octal((long long)value);
            break;
        case 'c':
            // 文字変換（ASCII域を想定）
            value_str = cm_format_char((char)value);
            break;
        default:
            value_str = cm_format_uint(value);
            break;
    }
    
    return cm_format_replace(format, value_str);
}

// ポインタ専用のフォーマット関数（デフォルトで10進数表示）
char* cm_format_replace_ptr(const char* format, long long value) {
    if (!format) return 0;

    size_t fmt_len = wasm_strlen(format);

    // プレースホルダーを探す
    size_t start = 0;
    int found = 0;
    for (size_t i = 0; i < fmt_len; i++) {
        if (format[i] == '{') {
            if (i + 1 < fmt_len && format[i + 1] == '{') {
                // エスケープされた{{はプレースホルダ開始とみなさない
                i++;
                continue;
            }
            start = i;
            found = 1;
            break;
        }
    }

    if (!found) {
        char* result = cm_str_alloc(fmt_len);
        for (size_t i = 0; i < fmt_len; i++) {
            result[i] = format[i];
        }
        result[fmt_len] = '\0';
        return result;
    }

    size_t end = start;
    for (size_t i = start + 1; i < fmt_len; i++) {
        if (format[i] == '}') {
            end = i;
            break;
        }
    }

    // フォーマット指定子を抽出
    char spec = extract_format_spec(format, start, end);

    // 指定子に応じた値の文字列化
    char* value_str;
    if (spec == 'x') {
        // 小文字16進数（明示的指定時は0xプレフィックス付き）
        char* hex_str = cm_format_int_hex(value);
        size_t hex_len = wasm_strlen(hex_str);
        value_str = (char*)wasm_alloc(hex_len + 3);  // "0x" + hex + '\0'
        value_str[0] = '0';
        value_str[1] = 'x';
        for (size_t i = 0; i <= hex_len; i++) {
            value_str[i + 2] = hex_str[i];
        }
    } else if (spec == 'X') {
        // 大文字16進数（明示的指定時は0xプレフィックス付き）
        char* hex_str = cm_format_int_HEX(value);
        size_t hex_len = wasm_strlen(hex_str);
        value_str = (char*)wasm_alloc(hex_len + 3);  // "0x" + hex + '\0'
        value_str[0] = '0';
        value_str[1] = 'x';
        for (size_t i = 0; i <= hex_len; i++) {
            value_str[i + 2] = hex_str[i];
        }
    } else if (spec == 'b') {
        value_str = cm_format_int_binary(value);
    } else if (spec == 'o') {
        value_str = cm_format_int_octal(value);
    } else {
        // デフォルトは10進数
        value_str = cm_format_long(value);
    }

    return cm_format_replace(format, value_str);
}

char* cm_format_replace_long(const char* format, long long value) {
    if (!format) return 0;

    size_t fmt_len = wasm_strlen(format);

    // プレースホルダーを探す
    size_t start = 0;
    int found = 0;
    for (size_t i = 0; i < fmt_len; i++) {
        if (format[i] == '{') {
            if (i + 1 < fmt_len && format[i + 1] == '{') {
                // エスケープされた{{はプレースホルダ開始とみなさない
                i++;
                continue;
            }
            start = i;
            found = 1;
            break;
        }
    }

    if (!found) {
        char* result = cm_str_alloc(fmt_len);
        for (size_t i = 0; i < fmt_len; i++) {
            result[i] = format[i];
        }
        result[fmt_len] = '\0';
        return result;
    }

    size_t end = start;
    for (size_t i = start + 1; i < fmt_len; i++) {
        if (format[i] == '}') {
            end = i;
            break;
        }
    }

    // フォーマット指定子を抽出
    char spec = extract_format_spec(format, start, end);

    // 指定子に応じた値の文字列化（幅・整列・ゼロ埋めも適用。R20）
    char specifier[32];
    wasm_extract_specifier(format, start, end, specifier, sizeof(specifier));
    // 型文字は末尾から取り直す（":8x"等の幅+基数複合対応）
    {
        char tc = wasm_spec_type_char(specifier);
        if (tc)
            spec = tc;
    }

    char* value_str;
    switch (spec) {
        case 'x':
            // 小文字16進数（整数には0xプレフィックスなし。native/jsと表記を統一）
            value_str = cm_format_int_hex(value);
            break;
        case 'X':
            value_str = cm_format_int_HEX(value);
            break;
        case 'b':
            value_str = cm_format_int_binary(value);
            break;
        case 'o':
            value_str = cm_format_int_octal(value);
            break;
        case 'c':
            // 文字変換（ASCII域を想定）
            value_str = cm_format_char((char)value);
            break;
        default:
            value_str = cm_format_long(value);
            break;
    }
    value_str = wasm_apply_numeric_spec(specifier, value_str);

    return cm_format_replace(format, value_str);
}

char* cm_format_replace_ulong(const char* format, unsigned long long value) {
    // 従来は指定子を無視して素の10進のみだった（#73問題2）。
    // replace_longと同じR20パターン（指定子抽出+型文字ディスパッチ+幅・整列・ゼロ埋めの一元適用）で実装する
    if (!format) return 0;

    size_t fmt_len = wasm_strlen(format);

    size_t start = 0;
    int found = 0;
    for (size_t i = 0; i < fmt_len; i++) {
        if (format[i] == '{') {
            if (i + 1 < fmt_len && format[i + 1] == '{') {
                // エスケープされた{{はプレースホルダ開始とみなさない
                i++;
                continue;
            }
            start = i;
            found = 1;
            break;
        }
    }

    if (!found) {
        char* result = cm_str_alloc(fmt_len);
        for (size_t i = 0; i < fmt_len; i++) {
            result[i] = format[i];
        }
        result[fmt_len] = '\0';
        return result;
    }

    size_t end = start;
    for (size_t i = start + 1; i < fmt_len; i++) {
        if (format[i] == '}') {
            end = i;
            break;
        }
    }

    char spec = extract_format_spec(format, start, end);

    char specifier[32];
    wasm_extract_specifier(format, start, end, specifier, sizeof(specifier));
    // 型文字は末尾から取り直す（":8x"等の幅+基数複合対応）
    {
        char tc = wasm_spec_type_char(specifier);
        if (tc)
            spec = tc;
    }

    char* value_str;
    switch (spec) {
        case 'x':
            // 基数変換は符号なし値のビットをそのまま使う（0xプレフィックスなし）
            value_str = cm_format_int_hex((long long)value);
            break;
        case 'X':
            value_str = cm_format_int_HEX((long long)value);
            break;
        case 'b':
            value_str = cm_format_int_binary((long long)value);
            break;
        case 'o':
            value_str = cm_format_int_octal((long long)value);
            break;
        case 'c':
            // 文字変換（ASCII域を想定）
            value_str = cm_format_char((char)value);
            break;
        default:
            value_str = cm_format_ulong(value);
            break;
    }
    value_str = wasm_apply_numeric_spec(specifier, value_str);

    return cm_format_replace(format, value_str);
}

char* cm_format_replace_double(const char* format, double value) {
    if (!format) return 0;

    size_t fmt_len = wasm_strlen(format);

    // プレースホルダーを探す
    size_t start = 0;
    int found = 0;
    for (size_t i = 0; i < fmt_len; i++) {
        if (format[i] == '{') {
            if (i + 1 < fmt_len && format[i + 1] == '{') {
                // エスケープされた{{はプレースホルダ開始とみなさない
                i++;
                continue;
            }
            start = i;
            found = 1;
            break;
        }
    }

    if (!found) {
        char* result = cm_str_alloc(fmt_len);
        for (size_t i = 0; i < fmt_len; i++) {
            result[i] = format[i];
        }
        result[fmt_len] = '\0';
        return result;
    }

    size_t end = start;
    for (size_t i = start + 1; i < fmt_len; i++) {
        if (format[i] == '}') {
            end = i;
            break;
        }
    }

    // フォーマット指定子を抽出（精度も含む）
    // 例: ":e", ":E", ":.2" など
    char spec = '\0';
    int precision = -1;
    
    for (size_t i = start + 1; i < end; i++) {
        if (format[i] == ':') {
            // ':' の後を解析
            size_t j = i + 1;
            // 精度指定があるか確認 (例: .2)
            if (j < end && format[j] == '.') {
                j++;
                precision = 0;
                while (j < end && format[j] >= '0' && format[j] <= '9') {
                    precision = precision * 10 + (format[j] - '0');
                    j++;
                }
            }
            // 型指定子があるか確認
            if (j < end) {
                spec = format[j];
            }
            break;
        }
    }
    
    // 指定子に応じた値の文字列化（{pi:.2e}の精度つき指数・幅整列に対応。R20）
    char specifier[32];
    wasm_extract_specifier(format, start, end, specifier, sizeof(specifier));

    char* value_str;
    switch (spec) {
        case 'e':
            value_str = cm_format_double_exp_prec(value, precision, 0);
            break;
        case 'E':
            value_str = cm_format_double_exp_prec(value, precision, 1);
            break;
        default:
            if (precision >= 0) {
                value_str = cm_format_double_precision(value, precision);
            } else {
                value_str = cm_format_double(value);
            }
            break;
    }
    value_str = wasm_apply_numeric_spec(specifier, value_str);

    return cm_format_replace(format, value_str);
}

char* cm_format_replace_float(const char* format, float value) {
    if (!format) return 0;

    // 既定整形（指定子なし）のみfloat精度で整形し、指定子付きは桁数が明示されるためdouble整形へ委譲する（#58）
    size_t fmt_len = wasm_strlen(format);
    for (size_t i = 0; i < fmt_len; i++) {
        if (format[i] == '{') {
            if (i + 1 < fmt_len && format[i + 1] == '{') {
                // エスケープされた{{はプレースホルダ開始とみなさない
                i++;
                continue;
            }
            for (size_t j = i + 1; j < fmt_len && format[j] != '}'; j++) {
                if (format[j] == ':') {
                    return cm_format_replace_double(format, (double)value);
                }
            }
            break;
        }
    }

    char* value_str = cm_format_float(value);
    return cm_format_replace(format, value_str);
}

char* cm_format_replace_string(const char* format, const char* value) {
    if (!format) return 0;
    if (!value) value = "";
    
    size_t fmt_len = wasm_strlen(format);
    
    // プレースホルダーを探す
    size_t start = 0;
    int found = 0;
    for (size_t i = 0; i < fmt_len; i++) {
        if (format[i] == '{') {
            if (i + 1 < fmt_len && format[i + 1] == '{') {
                // エスケープされた{{はプレースホルダ開始とみなさない
                i++;
                continue;
            }
            start = i;
            found = 1;
            break;
        }
    }
    
    if (!found) {
        return cm_format_replace(format, value);
    }
    
    size_t end = start;
    for (size_t i = start + 1; i < fmt_len; i++) {
        if (format[i] == '}') {
            end = i;
            break;
        }
    }
    
    // フォーマット指定子を解析 {:align width}
    size_t placeholder_len = end - start + 1;
    char align = '\0';
    int width = 0;
    char fill_char = ' ';
    
    // 指定子を解析
    if (end > start + 1 && format[start + 1] == ':') {
        size_t spec_start = start + 2;
        
        // アライメントとフィル文字をチェック
        if (spec_start < end) {
            // {:<width}, {:>width}, {:^width} または {:0>width}
            char c = format[spec_start];
            if (c == '<' || c == '>' || c == '^') {
                align = c;
                spec_start++;
            } else if (spec_start + 1 < end && 
                       (format[spec_start + 1] == '<' || 
                        format[spec_start + 1] == '>' || 
                        format[spec_start + 1] == '^')) {
                fill_char = c;
                align = format[spec_start + 1];
                spec_start += 2;
            }
        }
        
        // 幅を解析
        while (spec_start < end && format[spec_start] >= '0' && format[spec_start] <= '9') {
            width = width * 10 + (format[spec_start] - '0');
            spec_start++;
        }
    }
    
    // 幅指定がある場合
    size_t val_len = wasm_strlen(value);
    char* formatted_value;
    
    if (width > 0 && (size_t)width > val_len && align != '\0') {
        formatted_value = cm_str_alloc(width);
        size_t padding = width - val_len;
        
        if (align == '<') {
            // 左揃え
            for (size_t i = 0; i < val_len; i++) formatted_value[i] = value[i];
            for (size_t i = val_len; i < (size_t)width; i++) formatted_value[i] = fill_char;
        } else if (align == '>') {
            // 右揃え
            for (size_t i = 0; i < padding; i++) formatted_value[i] = fill_char;
            for (size_t i = 0; i < val_len; i++) formatted_value[padding + i] = value[i];
        } else if (align == '^') {
            // 中央揃え
            size_t left_pad = padding / 2;
            for (size_t i = 0; i < left_pad; i++) formatted_value[i] = fill_char;
            for (size_t i = 0; i < val_len; i++) formatted_value[left_pad + i] = value[i];
            for (size_t i = left_pad + val_len; i < (size_t)width; i++) formatted_value[i] = fill_char;
        }
        formatted_value[width] = '\0';
    } else {
        formatted_value = cm_str_alloc(val_len);
        for (size_t i = 0; i < val_len; i++) formatted_value[i] = value[i];
        formatted_value[val_len] = '\0';
    }
    
    // 置換は共通のcm_format_replaceへ委譲する（R24の波括弧エスケープを共有）
    return cm_format_replace(format, formatted_value);
}

// ============================================================
// Format String Functions
// ============================================================
char* cm_format_string_1(const char* fmt, const char* arg1) {
    return cm_format_replace(fmt, arg1);
}

char* cm_format_string_2(const char* fmt, const char* arg1, const char* arg2) {
    char* temp = cm_format_replace(fmt, arg1);
    return cm_format_replace(temp, arg2);
}

char* cm_format_string_3(const char* fmt, const char* arg1, const char* arg2, const char* arg3) {
    char* temp1 = cm_format_replace(fmt, arg1);
    char* temp2 = cm_format_replace(temp1, arg2);
    return cm_format_replace(temp2, arg3);
}

char* cm_format_string_4(const char* fmt, const char* arg1, const char* arg2, const char* arg3, const char* arg4) {
    char* temp1 = cm_format_replace(fmt, arg1);
    char* temp2 = cm_format_replace(temp1, arg2);
    char* temp3 = cm_format_replace(temp2, arg3);
    return cm_format_replace(temp3, arg4);
}

// wasmでは可変長引数版は未使用（コード生成はcm_format_string_1〜4を使う）。リンク完全性のためのスタブだが、シグネチャはレジストリ宣言（fmt, argc, ...）と一致させる
char* cm_format_string(const char* fmt, int num_args, ...) {
    (void)num_args;
    return (char*)fmt;  // Simplified
}

// ============================================================
// String Compare (Cm runtime functions)
// ============================================================
// 長さ対応比較: ヘッダ付き文字列はNUL混入でも全バイトを比較する（#60）。
// ヘッダ無し（リテラル等のC文字列）はcm_string_byte_lenがstrlenへフォールバックするため従来のNUL終端比較と同じ結果になる
int cm_strcmp(const char* s1, const char* s2) {
    if (!s1 && !s2) return 0;
    if (!s1) return -1;
    if (!s2) return 1;

    size_t len1 = cm_string_byte_len(s1);
    size_t len2 = cm_string_byte_len(s2);
    size_t n = len1 < len2 ? len1 : len2;
    for (size_t i = 0; i < n; i++) {
        unsigned char c1 = (unsigned char)s1[i];
        unsigned char c2 = (unsigned char)s2[i];
        if (c1 != c2) return (int)c1 - (int)c2;
    }
    if (len1 == len2) return 0;
    return len1 < len2 ? -1 : 1;
}

int cm_strncmp(const char* s1, const char* s2, size_t n) {
    if (!s1 && !s2) return 0;
    if (!s1) return -1;
    if (!s2) return 1;
    
    while (n > 0 && *s1 && (*s1 == *s2)) {
        s1++;
        s2++;
        n--;
    }
    if (n == 0) return 0;
    return (unsigned char)*s1 - (unsigned char)*s2;
}

// libc compatibility alias
int strcmp(const char* s1, const char* s2) {
    return cm_strcmp(s1, s2);
}

// ============================================================
// 配列スライス・HOF/検索ビルトイン: native/wasm共通コア（runtime-hof-common-source 第1段）
// 実装本体はcommon/runtime/hof_core.incへ一本化した。フック定義は後続includeのslice.cと同一テキストにして良性再定義に保つ
// ============================================================
// cm_freeは同一TU後続のcore.c側定義（wasm_allocは本ファイル冒頭で宣言済み）
void cm_free(void* ptr);
#define CM_RT_ALLOC(size) wasm_alloc(size)
#define CM_RT_FREE(ptr) cm_free(ptr)
#define CM_RT_MEMCPY(dst, src, n) memcpy((dst), (src), (size_t)(n))
#include "../../../common/runtime/hof_core.inc"


