// ============================================================
// Cmランタイム 書式指定子の正準解釈（native/wasm共通コア）
// プレースホルダの書式指定子 ":[[fill]align][0][width][.precision][type]" の解析と、幅・整列・フィルの適用、:cの文字コード変換を一本化する。
// jsランタイムの__cm_format（codegen/js/emit/runtime.cpp）と同一規則に保ち、全バックエンドで同じ出力にする。
// 値の型に適用できない部分（文字列への精度・浮動小数への基数等）は無視し、文法に合わない指定子は全体を無視して既定表示にする。
// インクルード元はcm_str_alloc・cm_string_byte_len・cm_string_from_bytes・cm_string_freeを先に宣言しておく
// ============================================================

// 幅・精度の上限（巨大な指定で整数が溢れないよう飽和させる。jsランタイムと同値）
#define CM_FMT_NUM_MAX 1048576

typedef struct {
    int valid;      // 文法に合致したか（不正なら指定子全体を無視する）
    char fill[4];   // フィル文字（UTF-8で1〜4バイト）
    int fill_len;   // フィル文字のバイト数（0は未指定）
    char align;     // '<' '>' '^'（0は未指定）
    int zero;       // '0'フラグ（数値の符号を保つゼロ埋め）
    int width;      // 最小幅（コードポイント数。0は指定なし）
    int precision;  // 精度（-1は指定なし）
    char type;      // x X b o e E c f（0は指定なし）
} CmFmtSpec;

static int cm_fmt_is_align(char c) {
    return c == '<' || c == '>' || c == '^';
}

// UTF-8の先頭バイトから1コードポイントのバイト数を求める（不正・途切れた列は1バイト扱い）
static int cm_fmt_utf8_len(const char* p) {
    unsigned char c = (unsigned char)p[0];
    int n = 1;
    if ((c & 0xE0) == 0xC0)
        n = 2;
    else if ((c & 0xF0) == 0xE0)
        n = 3;
    else if ((c & 0xF8) == 0xF0)
        n = 4;
    for (int i = 1; i < n; i++) {
        if (((unsigned char)p[i] & 0xC0) != 0x80)
            return 1;
    }
    return n;
}

// 10進数字列を読み進めて値を返す（CM_FMT_NUM_MAXで飽和）
static int cm_fmt_read_num(const char** pp) {
    const char* p = *pp;
    int n = 0;
    while (*p >= '0' && *p <= '9') {
        n = n * 10 + (*p - '0');
        if (n > CM_FMT_NUM_MAX)
            n = CM_FMT_NUM_MAX;
        p++;
    }
    *pp = p;
    return n;
}

// 指定子（"{...}"の中身で先頭が':'）を解析する。指定子なし（空文字列・':'のみ）は既定表示として有効
static void cm_fmt_parse(const char* specifier, CmFmtSpec* sp) {
    sp->valid = 1;
    sp->fill_len = 0;
    sp->align = 0;
    sp->zero = 0;
    sp->width = 0;
    sp->precision = -1;
    sp->type = 0;
    if (!specifier || specifier[0] != ':')
        return;
    const char* p = specifier + 1;
    if (*p) {
        // 整列文字の直前の1文字はフィル文字（多バイト文字も可）
        int cl = cm_fmt_utf8_len(p);
        if (cm_fmt_is_align(p[cl])) {
            for (int i = 0; i < cl; i++)
                sp->fill[i] = p[i];
            sp->fill_len = cl;
            sp->align = p[cl];
            p += cl + 1;
        } else if (cm_fmt_is_align(*p)) {
            sp->align = *p;
            p++;
        }
    }
    if (*p == '0' && p[1] >= '0' && p[1] <= '9') {
        sp->zero = 1;
        p++;
    }
    sp->width = cm_fmt_read_num(&p);
    int bad = 0;
    if (*p == '.') {
        p++;
        // 精度は1桁以上の数字が必須（"{d:.}"は文法違反）
        if (*p < '0' || *p > '9')
            bad = 1;
        sp->precision = cm_fmt_read_num(&p);
    }
    if (*p == 'x' || *p == 'X' || *p == 'b' || *p == 'o' || *p == 'e' || *p == 'E' || *p == 'c' ||
        *p == 'f') {
        sp->type = *p;
        p++;
    }
    if (bad || *p != '\0') {
        // 文法に合わない指定子は全体を無視して既定表示にする
        sp->valid = 0;
        sp->fill_len = 0;
        sp->align = 0;
        sp->zero = 0;
        sp->width = 0;
        sp->precision = -1;
        sp->type = 0;
    }
}

// UTF-8文字列のコードポイント数（継続バイト以外を数える）
static size_t cm_fmt_cp_count(const char* s, size_t len) {
    size_t n = 0;
    for (size_t i = 0; i < len; i++) {
        if (((unsigned char)s[i] & 0xC0) != 0x80)
            n++;
    }
    return n;
}

// 幅・整列・フィルを整形済みの値へ適用する（valueの所有権を受け取り、必要なら差し替えて返す）。
// 幅はコードポイント数で数える。numericが真の数値表示は既定が右詰めで'0'フラグが符号を保つゼロ埋めになり、
// 文字列・char・boolは既定が左詰めで'0'フラグを無視する
static char* cm_fmt_pad(const CmFmtSpec* sp, char* value, int numeric) {
    if (!value || !sp->valid || sp->width <= 0)
        return value;
    size_t len = cm_string_byte_len(value);
    size_t count = cm_fmt_cp_count(value, len);
    if ((size_t)sp->width <= count)
        return value;
    const char* fill = " ";
    size_t fill_len = 1;
    if (sp->fill_len > 0) {
        fill = sp->fill;
        fill_len = (size_t)sp->fill_len;
    }
    char align = sp->align;
    if (numeric && sp->zero) {
        fill = "0";
        fill_len = 1;
        if (!align)
            align = '>';
    }
    if (!align)
        align = numeric ? '>' : '<';
    size_t pad = (size_t)sp->width - count;
    size_t left = (align == '<') ? 0 : ((align == '^') ? pad / 2 : pad);
    size_t right = pad - left;
    // 右詰めのゼロ埋めは負号を先頭に保つ（-42 幅6 → -00042）
    size_t sign = (numeric && align == '>' && fill_len == 1 && fill[0] == '0' && len > 0 &&
                   value[0] == '-')
                      ? 1
                      : 0;
    char* out = cm_str_alloc(len + pad * fill_len);
    if (!out)
        return value;
    size_t w = 0;
    if (sign)
        out[w++] = '-';
    for (size_t i = 0; i < left; i++) {
        for (size_t k = 0; k < fill_len; k++)
            out[w++] = fill[k];
    }
    for (size_t i = sign; i < len; i++)
        out[w++] = value[i];
    for (size_t i = 0; i < right; i++) {
        for (size_t k = 0; k < fill_len; k++)
            out[w++] = fill[k];
    }
    cm_string_free(value);
    return out;
}

// 指定子の型文字（x/X/b/o/e/E/c/f）を返す（指定なし・文法に合わない指定子は0）
static char cm_spec_type_char(const char* specifier) {
    CmFmtSpec sp;
    cm_fmt_parse(specifier, &sp);
    return sp.type;
}

// 指定子の精度（".N"）を返す（指定なし・文法に合わない指定子は-1）
static int cm_spec_precision(const char* specifier) {
    CmFmtSpec sp;
    cm_fmt_parse(specifier, &sp);
    return sp.precision;
}

// 数値の整形済み文字列へ幅・整列・ゼロ埋めを適用する（base_valueの所有権を受け取る）
static char* cm_apply_numeric_spec(const char* specifier, char* base_value) {
    CmFmtSpec sp;
    cm_fmt_parse(specifier, &sp);
    return cm_fmt_pad(&sp, base_value, 1);
}

// 文字列・char・boolの表示文字列へ幅・整列・フィルを適用した新しい文字列を返す（精度・型文字は適用できないため無視する）
static char* cm_apply_text_spec(const char* specifier, const char* value) {
    CmFmtSpec sp;
    cm_fmt_parse(specifier, &sp);
    if (!value)
        value = "";
    char* copy = cm_string_from_bytes(value, (int64_t)cm_string_byte_len(value));
    return cm_fmt_pad(&sp, copy, 0);
}

// 整数値をUnicodeコードポイントとしてUTF-8の1文字へ変換する（:c）。
// 負数・0x10FFFF超・サロゲート（U+D800〜U+DFFF）は置換文字U+FFFDにする
static char* cm_format_codepoint(long long cp) {
    unsigned long v = 0xFFFD;
    if (cp >= 0 && cp <= 0x10FFFF && !(cp >= 0xD800 && cp <= 0xDFFF))
        v = (unsigned long)cp;
    char buf[4];
    int n;
    if (v < 0x80) {
        buf[0] = (char)v;
        n = 1;
    } else if (v < 0x800) {
        buf[0] = (char)(0xC0 | (v >> 6));
        buf[1] = (char)(0x80 | (v & 0x3F));
        n = 2;
    } else if (v < 0x10000) {
        buf[0] = (char)(0xE0 | (v >> 12));
        buf[1] = (char)(0x80 | ((v >> 6) & 0x3F));
        buf[2] = (char)(0x80 | (v & 0x3F));
        n = 3;
    } else {
        buf[0] = (char)(0xF0 | (v >> 18));
        buf[1] = (char)(0x80 | ((v >> 12) & 0x3F));
        buf[2] = (char)(0x80 | ((v >> 6) & 0x3F));
        buf[3] = (char)(0x80 | (v & 0x3F));
        n = 4;
    }
    return cm_string_from_bytes(buf, n);
}
