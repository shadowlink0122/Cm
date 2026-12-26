import CmVerify.Gen.Compose
import CmVerify.Spec.Memory
import CmVerify.Spec.Text

/-!
# CM-LIFE-09 の検査の作り方

1つの形（`Form`）は、反復を `n` 回行うCmの関数と、1回の反復で確保する領域の扱い（`fates`）と、計算の結果の組である。
検査は、同じ関数を、反復の回数を変えて3回呼び、使用中のヒープの量を測る。

1. 1回目の呼び出しは準備で、最初の1回だけ確保される領域（標準出力のバッファなど）を、測る値から除く
2. 2回目と3回目の呼び出しの、増え方の差を求める（呼ぶたびに決まって残る量は、打ち消し合う）
3. 差が上限より小さいかどうかの判定だけを出力する（増えた量は、アロケータの丸めで変わるので、出力しない）
4. 計算の結果の合計を出力する（使った値が、使う前に壊れていないことを確かめる）
-/

namespace CmVerify.Items.Cm.Life09

open CmVerify.Gen
open CmVerify.Spec

/--
使用中のヒープのバイト数を返すCの関数。
OSの統計（`malloc_zone_statistics` と `mallinfo2`）は、解放した領域のうち、アロケータの控えに入ったものを使用中と数えることがあり、値が揺れる。
そこで、割り当ての関数を実行ファイルの中で置き換えて、確保した量と解放した量を数える。
-/
def heapSource : String := "\n".intercalate [
  "/* 割り当ての関数を置き換えて、使用中のヒープのバイト数（確保して、まだ解放していない量）を数える */",
  "#include <stddef.h>",
  "#if defined(__APPLE__)",
  "#include <malloc/malloc.h>",
  "static malloc_zone_t* zone_of(void* p) {",
  "    malloc_zone_t* z = p ? malloc_zone_from_ptr(p) : 0;",
  "    return z ? z : malloc_default_zone();",
  "}",
  "static void* raw_malloc(size_t n) { return malloc_zone_malloc(malloc_default_zone(), n); }",
  "static void* raw_calloc(size_t k, size_t n) { return malloc_zone_calloc(malloc_default_zone(), k, n); }",
  "static void* raw_realloc(void* p, size_t n) { return malloc_zone_realloc(zone_of(p), p, n); }",
  "static void raw_free(void* p) { malloc_zone_free(zone_of(p), p); }",
  "static long size_of(void* p) { return p ? (long)malloc_size(p) : 0; }",
  "#else",
  "#include <malloc.h>",
  "extern void* __libc_malloc(size_t n);",
  "extern void* __libc_calloc(size_t k, size_t n);",
  "extern void* __libc_realloc(void* p, size_t n);",
  "extern void __libc_free(void* p);",
  "static void* raw_malloc(size_t n) { return __libc_malloc(n); }",
  "static void* raw_calloc(size_t k, size_t n) { return __libc_calloc(k, n); }",
  "static void* raw_realloc(void* p, size_t n) { return __libc_realloc(p, n); }",
  "static void raw_free(void* p) { __libc_free(p); }",
  "static long size_of(void* p) { return p ? (long)malloc_usable_size(p) : 0; }",
  "#endif",
  "static long in_use = 0;",
  "static void* taken(void* p) {",
  "    in_use += size_of(p);",
  "    return p;",
  "}",
  "void* malloc(size_t n) { return taken(raw_malloc(n)); }",
  "void* calloc(size_t k, size_t n) { return taken(raw_calloc(k, n)); }",
  "void* realloc(void* p, size_t n) {",
  "    long old = size_of(p);",
  "    void* q = raw_realloc(p, n);",
  "    if (q || n == 0) in_use -= old;",
  "    return taken(q);",
  "}",
  "void free(void* p) {",
  "    if (!p) return;",
  "    in_use -= size_of(p);",
  "    raw_free(p);",
  "}",
  "long heap_in_use(void) { return in_use; }",
  "" ]

/-- 全ての検査が渡す文字列（64文字。連結の結果が、小さい領域の区分に入らない長さ） -/
def base : String := String.join (List.replicate 4 "0123456789abcdef")

/-- 検査が使うCの関数の宣言と、判定の関数 -/
def meterDecls : List String := [
  "extern \"C\" long heap_in_use();",
  "\n".intercalate [
    "string heap_verdict(long before, long between, long after, long span) {",
    s!"    if ((after - between) - (between - before) < {Memory.slack} * span) \{ return \"ok\"; }",
    "    return \"grow\";",
    "}" ] ]

/-- 反復を `n` 回行う関数の形（`a` は `base`、`i` は反復の番号、`t` は計算の結果） -/
structure Form where
  name : String
  imports : List String := []
  /-- トップレベルの宣言（名前は、形ごとに違うものにする） -/
  decls : List String := []
  /-- ループの前の文 -/
  pre : List String := []
  /-- ループの本体の文 -/
  body : List String
  /-- ループの後の文 -/
  post : List String := []
  /-- 1回の反復で確保する領域の扱い -/
  fates : List Memory.Fate
  /-- `i` 回目の反復で、`t` に足す値 -/
  gain : Nat → Nat := fun _ => 0
  /-- `n` 回の反復の後で、`t` に足す値 -/
  last : Nat → Nat := fun _ => 0
  /-- `i` 回目の反復で出力する行 -/
  says : Nat → List String := fun _ => []
  /-- `n` 回の反復の後で出力する行 -/
  ends : Nat → List String := fun _ => []
  /-- 3回の呼び出しの反復の回数 -/
  warm : Nat := 4
  small : Nat := 100
  large : Nat := 1100

instance : Inhabited Form := ⟨{ name := "", body := [], fates := [] }⟩

/-- 出力する形にする（反復の回数を減らして、行の数を抑える） -/
def Form.brief (f : Form) : Form := { f with warm := 2, small := 4, large := 12 }

/-- 関数の戻り値 -/
def Form.total (f : Form) (n : Nat) : Nat := ((List.range n).map f.gain).foldl (· + ·) 0 + f.last n

/-- 関数が出力する行 -/
def Form.lines (f : Form) (n : Nat) : List String := (List.range n).flatMap f.says ++ f.ends n

/-- 判定の結果（文書が定めていない扱いを含む形は、検査にしない） -/
def Form.verdict (f : Form) : Option String := Memory.expected f.fates f.small f.large

/-- 反復を `n` 回行う関数 -/
def Form.function (f : Form) : String := "\n".intercalate (
  [s!"long run_{f.name}(int n, string a) \{", "    long t = 0;"] ++ f.pre.map ("    " ++ ·) ++
  ["    for (int i = 0; i < n; i++) {"] ++ f.body.map ("        " ++ ·) ++ ["    }"] ++
  f.post.map ("    " ++ ·) ++ ["    return t;", "}"])

/-- 形から、検査を作る -/
def Form.case (f : Form) : ExecCase :=
  let call (n : Nat) := s!"t = t + run_{f.name}({n}, a);"
  { name := f.name
    imports := f.imports
    decls := meterDecls ++ f.decls ++ [f.function]
    body := [
      s!"string a = \"{base}\";", "long t = 0;",
      call f.warm, "long before = heap_in_use();",
      call f.small, "long between = heap_in_use();",
      call f.large, "long after = heap_in_use();",
      s!"println(heap_verdict(before, between, after, {f.large - f.small}));",
      "println(\"{t}\");" ]
    expect :=
      ([f.warm, f.small, f.large].flatMap f.lines).map (Line.exact · "反復の中の出力") ++
      [ Line.exact (f.verdict.getD "規定しない") "使用量の増え方",
        Line.exact (toString (f.total f.warm + f.total f.small + f.total f.large)) "計算の結果の合計" ] }

/-- 10進の表記の桁の数 -/
def digits (i : Nat) : Nat := (toString i).length

/-- 真なら `1`、偽なら `0` -/
def one (b : Bool) : Nat := if b then 1 else 0

end CmVerify.Items.Cm.Life09
