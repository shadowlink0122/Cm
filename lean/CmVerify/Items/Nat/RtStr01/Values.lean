import CmVerify.Item
import CmVerify.Items.Cm.Op12.Values
import CmVerify.Spec.CString.Test
import CmVerify.Spec.StringOps.Test
import CmVerify.Str

/-!
# NAT-RT-STR-01 の、文字列の内容と置き場所

同じ内容の文字列を、いろいろな作り方と置き場所で作る。

- Cmの側で作った文字列は、データの直前に、長さを書いた16バイトのヘッダを持つ
- Cの関数が返した文字列は、ヘッダを持たない（`rtstr_put` が、置き場所を選んで複製する）

ランタイムは、データの番地とその直前の16バイトから、ヘッダがあるかどうかを判定する（`docs/architecture/strings/representation.md` の「前方読みの安全ゲートとO(1)バイト長」）。
そこで、判定の全ての枝を通る置き場所を選ぶ。
読めないページで挟んだ領域に置くので、文字列の前か後ろを読みすぎると異常終了し、書き換えることもできない。
-/

namespace CmVerify.Items.Nat.RtStr01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Items.Cm.Op12 (lit hasNul)

/-- 式 `e` の値を出力する文 -/
def say (e : String) : String := "println(" ++ e ++ ");"

/-- 式の並びを、空白で区切って1行に出力する文 -/
def sayAll (es : List String) : String := "println(\"" ++ " ".intercalate (es.map fun e => "{" ++ e ++ "}") ++ "\");"

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

/-- 名前、宣言、文、行から作る検査（`from_bytes` と `StringBuilder` を使う検査には、そのimportを足す） -/
def written (name : String) (decls body expect : List String) : ExecCase :=
  let uses (t : String) : Bool := (decls ++ body).any (Str.hasSub · t)
  { name, imports := (if uses "from_bytes(" then [Cm.Op12.fromBytesImport] else []) ++ (if uses "StringBuilder" then ["std::strings::StringBuilder"] else []), decls, body, expect := exacts expect }

/-! ## 結果の文字列の書き方 -/

/-- 文字の数、バイトの数、先頭の24バイトの16進の表記、全てのバイトから計算した検査値を、1つの文字列にする関数 -/
def viewDecl : String := "string view_text(string t) {
    int n = t.byte_len() as int;
    uint sum = 7;
    string head = \"\";
    for (int i = 0; i < n; i++) {
        int b = t.byte_at(i);
        sum = sum * 31 + (b as uint);
        if (i < 24) {
            head = head + \"{b:02x}\";
        }
    }
    return \"{t.len()}/{n}:{head}:{sum}\";
}"

/-- バイトの並びの検査値 -/
def sumOf (bs : List Nat) : Nat := bs.foldl (fun h b => (h * 31 + b) % 2 ^ 32) 7

/-- `view_text` の結果 -/
def view (s : String) : String :=
  let bs := Text.utf8 s
  s!"{Text.len s}/{bs.length}:{String.join ((bs.take 24).map (Cm.Op12.hex 2))}:{sumOf bs}"

#guard view "a\x00é" == "3/4:6100c3a9:" ++ toString ((((7 * 31 + 97) * 31 * 31 + 0xc3) * 31 + 0xa9) % 2 ^ 32)

/-! ## Cの関数 -/

/-- 置き場所を選んで文字列を複製する関数と、Cの側から見た内容を返す関数 -/
def cSource : String := "#define _DARWIN_C_SOURCE 1
#define _DEFAULT_SOURCE 1
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

static size_t page_size(void) { return (size_t)sysconf(_SC_PAGESIZE); }

/* 前後を読めないページで挟んだ、size バイト以上の領域を作る（中は 0x5a で埋める） */
static char* fenced(size_t size, size_t* got) {
    size_t page = page_size();
    size_t body = (size + page - 1) / page * page;
    char* all = mmap(NULL, body + 2 * page, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (all == MAP_FAILED) abort();
    memset(all + page, 0x5a, body);
    if (mprotect(all, page, PROT_NONE) != 0 || mprotect(all + page + body, page, PROT_NONE) != 0) abort();
    *got = body;
    return all + page;
}

/* malloc で作った文字列（rtstr_release が解放する） */
enum { OWNED = 4096 };
static char* owned[OWNED];
static int32_t owned_count = 0;

/* 0-6: 読めないページの直後から offset バイトの位置、7: 終端のNULが領域の最後のバイト、
   8-11: 直前にヘッダに似た16バイトがある、12: malloc、13: 静的な領域 */
char* rtstr_put(const char* text, int32_t n, int32_t place) {
    static const int offset[] = {0, 1, 8, 15, 16, 17, 4096};
    static _Alignas(16) char pool[1 << 20];
    static size_t used = 0;
    size_t size = (size_t)n + 1;
    if (place == 12) {
        char* m = malloc(size);
        if (!m || owned_count == OWNED) abort();
        memcpy(m, text, (size_t)n);
        m[n] = 0;
        owned[owned_count++] = m;
        return m;
    }
    if (place == 13) {
        char* p = pool + used;
        used += (size + 15) / 16 * 16;
        if (used > sizeof(pool)) abort();
        memcpy(p, text, (size_t)n);
        p[n] = 0;
        return p;
    }
    size_t body;
    char* area = fenced(size + 4096 + 64, &body);
    char* s = place < 7 ? area + offset[place] : place == 7 ? area + body - size : area + 32;
    memcpy(s, text, (size_t)n);
    s[n] = 0;
    if (place >= 8) {
        uint32_t h[4] = {0x434D5331u, 0, 0x53315243u, 16u};
        /* 長さの位置がNULだと、本物のヘッダと区別できないので、NULでない位置を選ぶ */
        int32_t k = n;
        while (k > 0 && s[k - 1] == 0) k--;
        if (place == 8) h[1] = k > 0 ? (uint32_t)k - 1 : (uint32_t)n + 1;
        if (place == 9) h[1] = (uint32_t)n + 3;
        if (place >= 10) {
            h[1] = (uint32_t)n + 5;
            s[n + 5] = 0;
            h[place == 10 ? 2 : 0] = 0;
        }
        memcpy(s - 16, h, 16);
    }
    if (mprotect(area, body, PROT_READ) != 0) abort();
    return s;
}

/* 文字列の途中を指すポインタ */
char* rtstr_skip(char* s, int32_t k) { return s + k; }

/* 受け取ったポインタを、そのまま返す */
char* rtstr_same(char* s) { return s; }

/* malloc で作った文字列を全て解放し、その数を返す（ランタイムが先に解放していると、2回目の解放で異常終了する） */
int32_t rtstr_release(void) {
    int32_t n = owned_count;
    while (owned_count > 0) free(owned[--owned_count]);
    return n;
}

/* データの番地を4096で割った余り */
int32_t rtstr_offset(const char* s) { return (int32_t)((uintptr_t)s & 4095u); }

/* Cの側から見た長さ（NULL は -1） */
int32_t rtstr_len(const char* s) { return s ? (int32_t)strlen(s) : -1; }

/* Cの側から見た内容の検査値（NULL は 0） */
uint32_t rtstr_sum(const char* s) {
    uint32_t h = 7;
    if (!s) return 0;
    for (; *s; s++) h = h * 31 + (unsigned char)*s;
    return h;
}
"

def cSources : List (String × String) := [("place.c", cSource)]

/-- Cの関数の宣言 -/
def cDecl : String := "extern \"C\" {
    string rtstr_put(string text, int n, int place);
    string rtstr_skip(string s, int k);
    string rtstr_same(string s);
    int rtstr_release();
    int rtstr_offset(string s);
    int rtstr_len(string s);
    uint rtstr_sum(string s);
}"

/-! ## 文字列の内容 -/

/-- 内容（`part` は、`text` の中に1回だけ現れる部分。`text` が空のときは、現れない文字列） -/
structure Sample where
  text : String
  part : String
  deriving Inhabited

/-- NULを含まない内容（空、1文字、空白、非ASCII、16バイトの境界の前後の長さ、長い文字列） -/
def plains : List Sample := [
  ⟨"", "z"⟩, ⟨"a", "a"⟩, ⟨"Hello World", "World"⟩, ⟨" \t trim me \r\n", "me"⟩, ⟨"あいう", "い"⟩, ⟨"aあb", "あb"⟩, ⟨"banana", "b"⟩, ⟨"😀é", "é"⟩,
  ⟨"abcdefghijklmno", "mno"⟩, ⟨"abcdefghijklmnop", "abc"⟩, ⟨"abcdefghijklmnopq", "pq"⟩, ⟨"0123456789ABCDEあ0123456789", "Eあ0"⟩,
  ⟨"!" ++ String.join (List.replicate 60 "Long text, long "), "!"⟩ ]

/-- NULを含む内容（先頭、中ほど、末尾、連続、非ASCIIの間、16バイトの境界、長い文字列の中ほど） -/
def withNuls : List Sample := [
  ⟨"\x00", "\x00"⟩, ⟨"\x00ab", "\x00a"⟩, ⟨"ab\x00", "b\x00"⟩, ⟨"a\x00b", "\x00"⟩, ⟨"\x00\x00a\x00\x00", "a\x00"⟩, ⟨"あ\x00い", "\x00い"⟩,
  ⟨"abcdefghijklmno\x00pqr", "o\x00p"⟩, ⟨"abcdefghijklmnop\x00qr", "\x00q"⟩, ⟨String.join (List.replicate 40 "Xy") ++ "\x00" ++ String.join (List.replicate 40 "zW"), "y\x00z"⟩ ]

/-- Cの側に置くと、最初のNULまでが内容になるもの -/
def cutTexts : List String := ["cut\x00off", "\x00rest", "あ\x00い", "0123456789abcdef\x00x"]

-- `part` は、`text` の中にちょうど1回現れる（`text` が空のときは、現れない）
#guard (plains ++ withNuls).all fun s => StringOps.count s.part.toList s.text.toList == (if s.text.isEmpty then 0 else 1)
#guard plains.all fun s => !hasNul s.text
#guard (withNuls.map (·.text) ++ cutTexts).all hasNul

/-! ## 内容の表 -/

/-- 1つの内容（`raw` は、置くバイトの並び。`text` は、文字列としての内容） -/
structure Entry where
  raw : String
  text : String
  part : String
  deriving Inhabited

def entryOf (s : Sample) : Entry := { raw := s.text, text := s.text, part := s.part }

/-- NULを含む並びをCの側に置いたもの -/
def cutEntries : List Entry := cutTexts.map fun t => let c := CString.content t; { raw := t, text := c, part := if c.isEmpty then "z" else c }

/-- 内容を作る式（NULを含むときは、バイトの並びから作る。NULを含むリテラルは、実行ファイルの中の置き場所によって途中で切れることがあり、`CM-OP-12` で確かめる） -/
def source (stem : String) (text : String) : List String × String := let b := Cm.Op12.build stem [text]; (b.prelude, b.exprs.head!)

/-- 番号から文字列を返す関数 -/
def tableDecl (name : String) (texts : List String) : String :=
  let arm (t : String) (i : Nat) : String :=
    let (p, x) := source "bytes" t
    s!"        case({i}) \{\n" ++ String.join (p.map fun l => s!"            {l}\n") ++ s!"            return {x};\n        }\n"
  s!"string {name}(int i) \{\n    switch (i) \{\n" ++ String.join (texts.zipIdx.map fun (t, i) => arm t i) ++ "        else {\n            return \"\";\n        }\n    }\n}"

/-- 内容の表（`raw_of` は置くバイトの並び、`same_of` は文字列としての内容、`part_of` はその一部を返す） -/
def tables (es : List Entry) : List String := [tableDecl "raw_of" (es.map (·.raw)), tableDecl "same_of" (es.map (·.text)), tableDecl "part_of" (es.map (·.part))]

/-! ## 置き場所 -/

/-- 置き場所（`pre` は、`raw` の内容の文字列を作る式 `expr` の前に置く文） -/
structure Place where
  tag : String
  decls : List String := []
  pre : List String := []
  expr : String

/-- Cmの側で作る方法 -/
def ownPlaces : List Place := [
  { tag := "literal", expr := "raw" },
  { tag := "joined", decls := ["string join_two(string a, string b) {\n    return a + b;\n}"], pre := ["string left = raw[0:2];", "string right = raw[2:];"], expr := "join_two(left, right)" },
  { tag := "method", pre := ["string wide = \"[\" + raw + \"]\";"], expr := "wide.substring(1, (wide.len() as int) - 1)" },
  { tag := "bytes", decls := ["string bytes_of(string t) {\n    utiny[] bytes = [];\n    for (int i = 0; i < (t.byte_len() as int); i++) {\n        bytes.push(t.byte_at(i) as utiny);\n    }\n    return from_bytes(bytes);\n}"], expr := "bytes_of(raw)" },
  { tag := "template", decls := ["string fill_two(string a, string b) {\n    return \"{a}{b}\";\n}"], pre := ["string left = raw[0:2];", "string right = raw[2:];"], expr := "fill_two(left, right)" } ]

/-- Cの関数が作った文字列（`rtstr_put` の番号の順） -/
def putTags : List String := ["page_0", "page_1", "page_8", "page_15", "page_16", "page_17", "page_4096", "page_end", "fake_short", "fake_long", "fake_first", "fake_second", "malloc", "static"]

def putPlace (k : Nat) (tag : String) : Place := { tag, expr := s!"rtstr_put(raw, raw.byte_len() as int, {k})" }

/-- Cmの文字列の途中を指すポインタ（前の `k` バイトは、文字列の内容である） -/
def insidePlace (k : Nat) : Place :=
  { tag := s!"inside_{k}", pre := [s!"string whole = \"{String.ofList ("0123456789abcdef".toList.take k)}\" + raw;"], expr := s!"rtstr_skip(whole, {k})" }

def foreignPlaces : List Place := putTags.zipIdx.map (fun (t, k) => putPlace k t) ++ [insidePlace 3, insidePlace 16]

/-- 値を入れていない `string`（空文字列だけを作れる） -/
def zeroPlaces : List Place := [
  { tag := "local", pre := ["string none;"], expr := "none" },
  { tag := "field", decls := ["struct Unset {\n    int id;\n    string text;\n}"], pre := ["Unset none;"], expr := "none.text" },
  { tag := "element", pre := ["string[2] none;"], expr := "none[1]" } ]

#guard (dedup ((ownPlaces ++ foreignPlaces ++ zeroPlaces).map (·.tag))).length == 24

end CmVerify.Items.Nat.RtStr01
