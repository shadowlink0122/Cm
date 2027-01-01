import CmVerify.Item

/-!
# CM-MEM-03 の、文書の例と、報告された不具合の再現プログラム

文書の例（`example_`）は、期待する出力も、文書に書かれている。

- `docs/design/v0.18.0/pointer-arithmetic-and-param-address.md` の「構文例と修正前後の出力」
- `docs/tutorials/ja/basics/pointers.md` の「ポインタ演算」の、2つ目の例
- `docs/tutorials/ja/advanced/slices.md` の「スライスの作成」、「部分スライス」、「範囲外アクセスの既定挙動」の例

報告された不具合の再現プログラム（`report_`）は、直った後の動作を確かめるために使う。
本文のプログラムから、`main` の本体と、`main` の手前の宣言を取り出して、1つのプログラムにまとめる（`inShared`）。
期待する出力は、`CmVerify/Spec/Index.lean` の規則から求めた値である。

- `report_index_`: `long` と `ulong` の添字で、ポインタの指す先を読む（報告は、nativeではなく、jsの不具合についてである）
- `report_move_`: ポインタに `long` や `ulong` の値を足し引きする
- `report_sign_`: `utiny` や `ushort` の変数を、添字とポインタの加算に使う
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen

/-- 1つのプログラムと、期待する出力 -/
def programCase (name : String) (lines : List String) (what : String) (source : String) : ExecCase :=
  { name, whole := some source, expect := lines.map fun l => Line.exact l what }

/--
単独のプログラムの検査を、他の検査と1つのプログラムにまとめられる形にする。
`import` の行を除いた `main` の手前を宣言にし、`main` の本体から最後の `return 0;` を除いたものを、検査の本体にする。
-/
def inShared (c : ExecCase) : ExecCase :=
  match (c.whole.getD "").splitOn "int main() {\n" with
  | [head, tail] =>
    let decls := (head.splitOn "\n").drop 1
    let body := (tail.splitOn "    return 0;\n}\n").headD ""
    { c with
      whole := none
      decls := if decls.all (·.isEmpty) then [] else ["\n".intercalate (decls.filter (!·.isEmpty))]
      body := (body.splitOn "\n").filter (!·.isEmpty) }
  | _ => c

/-- 設計文書の「構文例と修正前後の出力」のプログラム（注釈も含めて、そのままの形） -/
def exampleDesign : ExecCase :=
  programCase "example_design" [
    "*(p + step) = 30",
    "*(1 + p) = 20",
    "last - p = 3",
    "at(p, 3) = 40",
    "t.hi[code] = 22",
    "*pp[1] = 20",
    "next(5) = 6"] "設計文書の「修正後の出力」"
    r#"import std::io::println;

struct Tables {
    utiny[256] lo;
    utiny[256] hi;
}

void bump(int* p) {
    *p = *p + 1;
}

int next(int x) {
    bump(&x);  // 仮引数xを書き換える
    return x;
}

long at(long* p, ulong i) {
    return p[i];  // 仮引数のポインタへの添字
}

int main() {
    long[4] a = [10, 20, 30, 40];
    long* p = &a[0];
    long* last = &a[3];
    ulong step = 2;
    println("*(p + step) = {*(p + step)}");
    println("*(1 + p) = {*(1 + p)}");
    println("last - p = {last - p}");
    println("at(p, 3) = {at(p, 3)}");

    Tables t;
    t.lo[200] = 11;
    t.hi[200] = 22;
    utiny code = 200;
    println("t.hi[code] = {t.hi[code]}");

    int x = 10;
    int y = 20;
    int*[2] table = [&x, &y];
    int** pp = &table[0];
    int* second = pp[1];
    println("*pp[1] = {*second}");

    println("next(5) = {next(5)}");
    return 0;
}
"#

/-- `pointers.md` の「ポインタ演算」の、2つ目の例（最後に、変数を出力する文だけを足した） -/
def examplePointers : ExecCase :=
  programCase "example_pointers" [
    "30 30 20 3 40 7"] "注釈に書かれた値"
    r#"import std::io::println;

// 仮引数で受け取ったポインタも要素単位で進む
long at(long* p, ulong i) {
    return p[i];
}

int main() {
    long[4] a = [10, 20, 30, 40];
    long* p = &a[0];
    long* last = &a[3];

    ulong step = 2;
    long x = *(p + step);  // 30
    long w = p[step];      // 30（*(p + step) と同じ）
    long y = *(1 + p);     // 20
    long n = last - p;     // 3（要素数の差）
    long z = at(p, 3);     // 40

    utiny[256] table;
    table[200] = 7;
    utiny code = 200;
    utiny t = table[code];  // 7
    println("{x} {w} {y} {n} {z} {t}");
    return 0;
}
"#

/-- `slices.md` の「スライスの作成」の例の、固定長配列の部分スライス（最後に、要素を出力する文だけを足した） -/
def exampleSlicesArray : ExecCase :=
  programCase "example_slices_array" [
    "3 2 3 4",
    "2 1 2",
    "2 4 5"] "注釈に書かれた値"
    r#"import std::io::println;

int main() {
    // 空のスライスを作成してpush
    int[] xs = [];
    xs.push(10);
    xs.push(20);

    // リテラルで初期化
    int[] ys = [1, 2, 3];

    // 固定長配列から変換（要素はコピーされる）
    int[5] arr = [1, 2, 3, 4, 5];
    int[] zs = arr;

    // 部分スライス
    int[] mid = arr[1:4];   // [2, 3, 4]
    int[] head = arr[:2];   // [1, 2]
    int[] tail = arr[3:];   // [4, 5]
    println("{mid.len()} {mid[0]} {mid[1]} {mid[2]}");
    println("{head.len()} {head[0]} {head[1]}");
    println("{tail.len()} {tail[0]} {tail[1]}");
    return 0;
}
"#

/-- `slices.md` の「部分スライス」の例（そのままの形） -/
def exampleSlicesPart : ExecCase :=
  programCase "example_slices_part" [
    "2 5 4 2 0"] "注釈に書かれた出力"
    r#"import std::io::println;

int main() {
    int[] zs = [1, 2, 3, 4, 5];

    int[] rest = zs[3:];       // [4, 5]（終端の省略は末尾まで）
    int[] all = zs[:];         // [1, 2, 3, 4, 5]
    int[] last2 = zs[-2:];     // [4, 5]（負の開始は末尾からの位置）
    int[] clamped = zs[3:99];  // [4, 5]（範囲は長さに合わせて切り詰められる）
    int[] none = zs[4:2];      // []（空の範囲は空スライス）
    println("{rest.len()} {all.len()} {last2[0]} {clamped.len()} {none.len()}");  // 2 5 4 2 0
    return 0;
}
"#

/-- `slices.md` の「範囲外アクセスの既定挙動」の例（そのままの形） -/
def exampleSlicesRange : ExecCase :=
  programCase "example_slices_range" [
    "0 0",
    "1 0"] "注釈に書かれた出力"
    r#"import std::io::println;

struct Point {
    int x;
    int y;
}

int main() {
    Point[] ps = [];
    ps.push(Point { x: 1, y: 2 });
    int i = 5;

    Point p = ps[i];                  // 範囲外: 全フィールドがゼロ値のPoint
    println("{p.x} {p.y}");           // 0 0
    ps[i].x = 9;                      // 範囲外への書き込みは何も起こさない
    println("{ps.len()} {ps[i].x}");  // 1 0
    return 0;
}
"#

/-- `ulong` のループの変数で、ポインタの指す先を読む -/
def reportIndexLoop : ExecCase :=
  programCase "report_index_loop" [
    "sum = 11110"] "規則から求めた値"
    r#"import std::io::println;

int main() {
    long[4] a = [1111, 2222, 3333, 4444];
    long* p = &a[0];
    long sum = 0;
    for (ulong i = 0; i < 4; i++) {
        sum = sum + p[i];
    }
    println("sum = {sum}");
    return 0;
}
"#

/-- リテラルで初期化した変数を、ポインタの添字に使う -/
def reportIndexVariable : ExecCase :=
  programCase "report_index_variable" [
    "p[int 1]   = 2222",
    "p[long 2]  = 3333",
    "p[ulong 3] = 4444"] "規則から求めた値"
    r#"import std::io::println;

int main() {
    long[4] a = [1111, 2222, 3333, 4444];
    long* p = &a[0];
    int i = 1;
    println("p[int 1]   = {p[i]}");
    long j = 2;
    println("p[long 2]  = {p[j]}");
    ulong k = 3;
    println("p[ulong 3] = {p[k]}");
    return 0;
}
"#

/-- ポインタの仮引数を、`long` と `ulong` の添字で読む -/
def reportIndexParam : ExecCase :=
  programCase "report_index_param" [
    "pick(a, 2) = 3333",
    "total(a, 4) = 11110"] "規則から求めた値"
    r#"import std::io::println;

long pick(long* p, long j) {
    return p[j];
}

long total(long* p, ulong n) {
    long sum = 0;
    for (ulong i = 0; i < n; i++) {
        sum = sum + p[i];
    }
    return sum;
}

int main() {
    long[4] a = [1111, 2222, 3333, 4444];
    long two = 2;
    println("pick(a, 2) = {pick(&a[0], two)}");
    ulong four = 4;
    println("total(a, 4) = {total(&a[0], four)}");
    return 0;
}
"#

/-- `ulong` のループの変数で、固定長配列を読む -/
def reportIndexArray : ExecCase :=
  programCase "report_index_array" [
    "sum = 11110"] "規則から求めた値"
    r#"import std::io::println;

int main() {
    long[4] a = [1111, 2222, 3333, 4444];
    long sum = 0;
    for (ulong i = 0; i < 4; i++) {
        sum = sum + a[i];
    }
    println("sum = {sum}");
    return 0;
}
"#

/-- `int`、`long`、`ulong` の値でポインタを動かしたときの、アドレスの差（アドレスを出力する行は、差を出力する形に変えた） -/
def reportMoveOffset : ExecCase :=
  programCase "report_move_offset" [
    "p + int(2):    offset=16",
    "p + long(8):   offset=64",
    "p + ulong(16): offset=128",
    "e - long(8):   offset=-40",
    "int(2) + p == p + int(2): true"] "規則から求めた値"
    r#"import std::io::println;

int main() {
    long[4] a = [1111, 2222, 3333, 4444];
    long* p = &a[0];
    ulong base = p as ulong;

    int k = 2;
    long* t = p + k;
    println("p + int(2):    offset={(t as ulong) - base}");

    long j = 8;
    long* r = p + j;
    println("p + long(8):   offset={(r as ulong) - base}");

    ulong i = 16;
    long* q = p + i;
    println("p + ulong(16): offset={(q as ulong) - base}");

    long* e = &a[3];
    long m = 8;
    long* s = e - m;
    println("e - long(8):   offset={(s as long) - (p as long)}");

    long* u = k + p;
    println("int(2) + p == p + int(2): {(u as ulong) == (t as ulong)}");
    return 0;
}
"#

/-- `ulong` のカウンタで、ポインタを進めて読む -/
def reportMoveLoop : ExecCase :=
  programCase "report_move_loop" [
    "sum = 11110"] "規則から求めた値"
    r#"import std::io::println;

long sum(long* p, ulong n) {
    long total = 0;
    ulong i = 0;
    while (i < n) {
        total = total + *(p + i);
        i = i + 1;
    }
    return total;
}

int main() {
    long[4] a = [1111, 2222, 3333, 4444];
    println("sum = {sum(&a[0], 4)}");
    return 0;
}
"#

/-- ポインタどうしの差 -/
def reportMoveGap : ExecCase :=
  programCase "report_move_gap" [
    "e - p = 3"] "規則から求めた値"
    r#"import std::io::println;

int main() {
    long[4] a = [1111, 2222, 3333, 4444];
    long* p = &a[0];
    long* e = &a[3];
    long d = e - p;
    println("e - p = {d}");
    return 0;
}
"#

/-- 全ての整数の型の加算と、減算 -/
def reportMoveTypes : ExecCase :=
  programCase "report_move_types" [
    "p + tiny:   true",
    "p + utiny:  true",
    "p + short:  true",
    "p + ushort: true",
    "p + int:    true",
    "p + uint:   true",
    "p + long:   true",
    "p + ulong:  true",
    "p + isize:  true",
    "p + usize:  true",
    "tiny + p:   true",
    "utiny + p:  true",
    "short + p:  true",
    "ushort + p: true",
    "int + p:    true",
    "uint + p:   true",
    "long + p:   true",
    "ulong + p:  true",
    "isize + p:  true",
    "usize + p:  true",
    "e - int:    true",
    "e - uint:   true",
    "e - long:   true",
    "e - ulong:  true",
    "e - usize:  true"] "規則から求めた値"
    r#"import std::io::println;

int main() {
    long[4] a = [1111, 2222, 3333, 4444];
    long* p = &a[0];
    ulong want = (&a[1]) as ulong;
    tiny v1 = 1; utiny v2 = 1; short v3 = 1; ushort v4 = 1; int v5 = 1; uint v6 = 1; long v7 = 1; ulong v8 = 1; isize v9 = 1; usize v10 = 1;
    println("p + tiny:   {((p + v1) as ulong) == want}");
    println("p + utiny:  {((p + v2) as ulong) == want}");
    println("p + short:  {((p + v3) as ulong) == want}");
    println("p + ushort: {((p + v4) as ulong) == want}");
    println("p + int:    {((p + v5) as ulong) == want}");
    println("p + uint:   {((p + v6) as ulong) == want}");
    println("p + long:   {((p + v7) as ulong) == want}");
    println("p + ulong:  {((p + v8) as ulong) == want}");
    println("p + isize:  {((p + v9) as ulong) == want}");
    println("p + usize:  {((p + v10) as ulong) == want}");
    println("tiny + p:   {((v1 + p) as ulong) == want}");
    println("utiny + p:  {((v2 + p) as ulong) == want}");
    println("short + p:  {((v3 + p) as ulong) == want}");
    println("ushort + p: {((v4 + p) as ulong) == want}");
    println("int + p:    {((v5 + p) as ulong) == want}");
    println("uint + p:   {((v6 + p) as ulong) == want}");
    println("long + p:   {((v7 + p) as ulong) == want}");
    println("ulong + p:  {((v8 + p) as ulong) == want}");
    println("isize + p:  {((v9 + p) as ulong) == want}");
    println("usize + p:  {((v10 + p) as ulong) == want}");
    long* e = &a[2];
    println("e - int:    {((e - v5) as ulong) == want}");
    println("e - uint:   {((e - v6) as ulong) == want}");
    println("e - long:   {((e - v7) as ulong) == want}");
    println("e - ulong:  {((e - v8) as ulong) == want}");
    println("e - usize:  {((e - v10) as ulong) == want}");
    return 0;
}
"#

/-- `long` と `ulong` の添字で、ポインタの指す先を読む -/
def reportMoveIndex : ExecCase :=
  programCase "report_move_index" [
    "p[j] = 3333, p[u] = 4444"] "規則から求めた値"
    r#"import std::io::println;

int main() {
    long[4] a = [1111, 2222, 3333, 4444];
    long* p = &a[0];
    long j = 2;
    ulong u = 3;
    println("p[j] = {p[j]}, p[u] = {p[u]}");
    return 0;
}
"#

/-- `utiny` の `200` で、構造体のフィールドの配列を読み書きする -/
def reportSignField : ExecCase :=
  programCase "report_sign_field" [
    "t.hi[utiny 100] = 22",
    "t.hi[utiny 200] = 22",
    "t.hi[int 200]   = 22",
    "after t.hi[utiny 200] = 99: hi[200]=99 lo[200]=11"] "規則から求めた値"
    r#"import std::io::println;

struct Tables {
    utiny[256] lo;
    utiny[256] hi;
}

int main() {
    Tables t;
    for (int i = 0; i < 256; i++) {
        t.lo[i] = 11;
        t.hi[i] = 22;
    }

    utiny small = 100;
    println("t.hi[utiny 100] = {t.hi[small]}");
    utiny b = 200;
    println("t.hi[utiny 200] = {t.hi[b]}");
    int wide = 200;
    println("t.hi[int 200]   = {t.hi[wide]}");

    t.hi[b] = 99;
    println("after t.hi[utiny 200] = 99: hi[200]={t.hi[200]} lo[200]={t.lo[200]}");
    return 0;
}
"#

/-- `utiny`、`ushort`、`uint` の大きい値を、ポインタに足す -/
def reportSignPointer : ExecCase :=
  programCase "report_sign_pointer" [
    "p + utiny(200):        offset=200",
    "p + ushort(40000):     offset=40000",
    "p + uint(3000000000):  offset=3000000000",
    "&p[utiny(200)]:        offset=200",
    "&p[ushort(40000)]:     offset=40000",
    "&p[uint(3000000000)]:  offset=3000000000"] "規則から求めた値"
    r#"import std::io::println;

int main() {
    utiny[256] table;
    utiny* p = &table[0];
    long base = p as long;

    utiny b = 200;
    utiny* q = p + b;
    println("p + utiny(200):        offset={(q as long) - base}");

    ushort s = 40000;
    utiny* r = p + s;
    println("p + ushort(40000):     offset={(r as long) - base}");

    uint u = 3000000000;
    utiny* w = p + u;
    println("p + uint(3000000000):  offset={(w as long) - base}");

    utiny* q2 = &p[b];
    println("&p[utiny(200)]:        offset={(q2 as long) - base}");
    utiny* r2 = &p[s];
    println("&p[ushort(40000)]:     offset={(r2 as long) - base}");
    utiny* w2 = &p[u];
    println("&p[uint(3000000000)]:  offset={(w2 as long) - base}");
    return 0;
}
"#

/-- `utiny` の `200` で、スライスを読む -/
def reportSignSlice : ExecCase :=
  programCase "report_sign_slice" [
    "sl[utiny 200] = 200, sl[int 200] = 200"] "規則から求めた値"
    r#"import std::io::println;

int main() {
    int[] sl = [];
    for (int i = 0; i < 256; i++) {
        sl.push(i);
    }
    utiny b = 200;
    int wide = 200;
    println("sl[utiny 200] = {sl[b]}, sl[int 200] = {sl[wide]}");
    return 0;
}
"#

/-- 文書の例の検査 -/
def exampleCases : List ExecCase :=
  [exampleDesign, examplePointers, exampleSlicesArray, exampleSlicesPart, exampleSlicesRange]

/-- 報告された不具合の再現プログラム -/
def reportPrograms : List ExecCase := [
  reportIndexLoop, reportIndexVariable, reportIndexParam, reportIndexArray,
  reportMoveOffset, reportMoveLoop, reportMoveGap, reportMoveTypes,
  reportMoveIndex, reportSignField, reportSignPointer, reportSignSlice ]

/-- 報告された不具合の再現プログラムの検査 -/
def reportCases : List ExecCase := reportPrograms.map inShared

-- 全ての再現プログラムから、`main` の本体を取り出せている
#guard reportCases.all fun c => c.whole.isNone && !c.body.isEmpty && !c.body.any fun l => (l.splitOn "return 0;").length > 1
#guard (inShared reportIndexParam).decls.length == 1 && (inShared reportIndexParam).body.length == 5
#guard (inShared reportMoveGap).decls.isEmpty

end CmVerify.Items.Cm.Mem03
