# Cm言語 正式仕様（矛盾解決版）

このドキュメントはCm言語の**唯一の正式仕様**です。他のドキュメントと矛盾がある場合、この仕様が優先されます。
本仕様は言語を単一に定義します。構文・機能がどのバックエンド（JIT/Native/WASM/JS/SV/UEFI/baremetal）で使えるかは [バックエンド対応マトリクス](backend_support_matrix.html) を参照してください。

## 1. 関数定義構文

**正式構文：C++スタイル（fnキーワードなし）**

```cm
// 正しい
int add(int a, int b) {
    return a + b;
}

void print(string message) {
    println(message);
}

// 間違い（Rust風は使用しない）
fn add(a: int, b: int) -> int {  // ❌
    return a + b;
}
```

## 2. ジェネリック関数構文

**正式構文：先頭に型パラメータ宣言**

```cm
// 正しい
<T: Ord> T max(T a, T b) {
    return a > b ? a : b;
}

<T, U> U convert(T from, U default_val) {
    // 実装
}

// 間違い
fn max<T: Ord>(a: T, b: T) -> T { }  // ❌ Rust風
T max(T a, T b) { }                   // ❌ 暗黙的推論
```

## 2.1 インターフェース境界

**すべての制約はインターフェース境界として解釈される**

インターフェース境界は「型Tがインターフェースを実装している」ことを要求します。具体的な型を直接指定することはできません。

```cm
// 単一インターフェース境界
// TはEqインターフェースを実装している型
<T: Eq> bool equals(T a, T b) {
    return a == b;
}

// AND境界（複合実装要求）
// TはEqとOrdの両方を実装している型
<T: Eq + Ord> T max_if_equal(T a, T b) {
    if (a == b) { return a; }
    return a > b ? a : b;
}

// OR境界（いずれかの実装要求）
// TはEqまたはHashのいずれかを実装している型
<T: Eq | Hash> void process(T value) {
    // EqかHashのどちらかが使える
}
```

### where句による境界指定

where句は、関数シグネチャの後でインターフェース境界を指定します。

```cm
// where句での境界指定
<T, U> T combine(T a, U b) where T: Eq, U: Clone {
    // TはEqを実装、UはCloneを実装
}

// 複合境界をwhere句で指定
<T> T process(T value) where T: Eq + Ord + Clone {
    // TはEq, Ord, Cloneのすべてを実装
}
```

### 境界の種類

| 構文 | 意味 |
|------|------|
| `T: I` | TはインターフェースIを実装している |
| `T: I + J` | TはIとJの両方を実装している（AND） |
| `T: I \| J` | TはIまたはJを実装している（OR） |

**注意**: 境界はインターフェースを指定します。具体的な型（int, stringなど）を直接境界として使用することはできません。

## 3. オーバーロード（2026-07-06 実装準拠改訂）

### 3.0 自由関数のオーバーロード: 未対応

**自由関数のオーバーロードは実装されていない。** 同名で異なるシグネチャの自由関数を定義するとコンパイルエラーになる（v0.15.1で診断を追加。それ以前は診断なしで不正なコード生成に至っていた）:

```cm
int process(int x) { return x; }
double process(double x) { return x; }
// エラー: 関数 'process' は既に異なるシグネチャで定義されています
```

旧仕様にあった自由関数への `overload` キーワードはパーサが受理しない。将来オーバーロードを導入する場合の構文として予約する。

同名の関数を本体付きで2回定義すると、シグネチャが同じ場合もコンパイルエラーになる（v0.18.0確定。ジェネリック関数も対象）:

```cm
int f() { return 1; }
int f() { return 2; }
// エラー: 関数 'f' は既に定義されています
```

extern宣言（前置の `extern`・`extern "C"` ブロック）や `use` のFFI宣言と同名の関数を本体付きで定義する併記も、宣言の順序に関わらずコンパイルエラーになる（v0.18.0確定。どちらの定義が実体になるかをバックエンドや最適化に委ねない）:

```cm
extern double sin(double x);
double sin(double x) { return 1.25; }
// エラー: 関数 'sin' は本体付きで定義されていますが、同名の外部関数の宣言（externまたはuseのFFI宣言。import先の宣言を含む）もあります
```

同じ外部関数のextern宣言を複数回書く再宣言は、従来どおり受理される。

### 3.1 コンストラクタのオーバーロード（実装済み）

コンストラクタのみ `overload` キーワードによる多重定義が可能:

```cm
struct Resource { int value; }

impl Resource {
    // デフォルトコンストラクタ（overload不要）
    self() {
        self.value = 0;
    }

    // 追加コンストラクタ（overload必須）
    overload self(int v) {
        self.value = v;
    }

    // デストラクタ（オーバーロード不可）
    ~self() {
        // 解放処理
    }
}
```

引数の数が同じで型だけが違うコンストラクタの多重定義（`overload self(int v)` と `overload self(double d)` の併記等）は未対応である（#422）。
LLVMでコードを生成する出力先（`jit`・`native`・`wasm`・`baremetal-*`・`uefi`）では、`functions named 'Resource__ctor_1' have different parameter or return types: ...` の内部エラーでコンパイルが止まる。
`js` は診断せずに最初のコンストラクタを呼ぶため、誤った値になるか実行時に失敗する。
多重定義は引数の数で区別するか、型ごとに別の名前の`static`メソッドで値を作る。

メモリ管理は `malloc`/`free`（`use libc`）とスライスを使用する。旧仕様の `new T[n]` / `delete[]` 構文は存在しない。

### 3.2 演算子オーバーロード（実装済み・interface経由）

演算子はinterface内で `operator 戻り値型 演算子(引数)` として宣言し、`with` または `impl ... for` で実装する:

```cm
interface Eq<T> {
    operator bool ==(T other);
}

struct Point with Eq {
    int x;
    int y;
}
```

旧仕様の自由関数形式 `Complex operator+(const Complex& a, ...)` は存在しない（`const T&` 参照型も未実装。ポインタ `T*` を使用する）。

**計画**: 自動実装の指定として `#[derive(...)]` 属性を追加予定（`with` はそのまま有効。第6節の計画注記を参照）。

## 4. impl ブロック構文

**2つの形式：**

```cm
// 形式1：コンストラクタ・デストラクタ専用
impl<T> Vec<T> {
    self() { }                    // コンストラクタ
    overload self(size_t) { }     // オーバーロード
    ~self() { }                   // デストラクタ
}

// 形式2：メソッド実装（for インターフェース）
impl<T> Vec<T> for Container<T> {
    void push(T item) { }         // publicメソッド（デフォルト）
    T pop() { }

    // privateメソッド（impl内からのみ呼び出し可能）
    private void grow() {
        // 内部ヘルパー関数
    }
}
```

メソッドのオーバーロード（`overload`修飾子つきメソッド）は未対応であり、専用診断で拒否される（`overload`が使えるのは第3.1節のコンストラクタのみ）。

### 4.1 privateメソッド

`private`修飾子をメソッドの前に付けると、そのメソッドは同じimplブロック内からのみ呼び出し可能になります。

```cm
interface Calculator {
    int calculate(int x);
}

struct MyCalc {
    int base;
}

impl MyCalc for Calculator {
    // privateメソッド：外部から呼び出し不可
    private int helper(int n) {
        return n * 2;
    }

    // publicメソッド：外部から呼び出し可能
    int calculate(int x) {
        return self.helper(x) + self.base;  // impl内からはprivateを呼べる
    }
}

void main() {
    MyCalc c;
    c.base = 10;
    int result = c.calculate(5);  // OK: publicメソッド
    // c.helper(5);                // エラー: privateメソッドは外部から呼べない
}
```

### 4.2 インターフェースへの適合（v0.18.0確定）

`impl 型 for インターフェース` は、インターフェースが宣言する全てのメソッドと全ての演算子を、宣言と同じシグネチャで実装しなければならない。
実装漏れとシグネチャの不一致は、型検査のコンパイルエラーになる（`Type 'S' does not implement method 'g' required by interface 'Iface'`・`Method 'f' of type 'S' does not match the signature declared in interface 'Iface': expected 'int f(int)', found 'double f(int)'`。演算子も同様）。

- シグネチャは戻り値型と引数の個数・型の完全一致で判定する（`int` を `double` や `long` で実装するような代入互換の型も不一致とする。typedef別名は実体の型へ展開してから比較する）
- インターフェースに無い追加のメソッド（`private` のヘルパーを含む）は実装してよい
- 比較演算子は自動導出の規則に従い、`!=` は `==` の実装で、`>`・`<=`・`>=` は `<` の実装で要求を満たす
- 組み込みの演算子インターフェース（`Add` など）は演算子の有無だけを要求する（右辺の型は実装ごとに異なってよい）

ジェネリックインターフェースの型パラメータは、次の規則で束縛してからシグネチャを照合する。

- 型引数を明示した場合（`impl S for Holder<int>`）は、その型引数で束縛する
- 型引数を省略した場合（`impl S for Holder`）は、実装側のシグネチャで最初に現れた型で束縛し、以降の出現にはその型との一致を求める

```cm
interface Holder<T> {
    T get();
    void set(T v);
}

struct S { int v; }

impl S for Holder {            // T は実装側で最初に現れた int で束縛される
    int get() { return self.v; }
    void set(string v) { }     // エラー: expected 'void set(int)', found 'void set(string)'
}
```

## 5. 型エイリアス

**正式キーワード：`typedef`（C++互換）**

```cm
// 正しい
typedef Int32 = int;
typedef StringList = Vec<string>;
typedef Result<T> = Ok(T) | Err(string);

// リテラル型・ユニオン型
typedef HttpMethod = "GET" | "POST" | "PUT" | "DELETE";
typedef Primitive = int | double | string | bool;

// 間違い（typeは使用しない）
type Int32 = int;  // ❌
```

## 6. 構造体定義

```cm
// 構造体
struct Point {
    double x;
    double y;
}

// withキーワードで自動トレイト実装
struct Point3D with Debug, Clone {
    double x;
    double y;
    double z;
}

// #[derive(...)] 属性でも同じ自動実装を指定できる（withと等価な別記法）
#[derive(Debug, Clone)]
struct Point3D2 {
    double x;
    double y;
    double z;
}
```

**v0.16.0で実装済み**: `#[derive(...)]` 属性は `with` と完全に等価な自動実装記法である（`with` は破壊的変更なしでそのまま有効）。詳細は [設計10](../archive/v0.16.0/10_derive_attribute.html) を参照。なお `with` を構造体メンバ埋め込みへ転用する案は見送りとした（[経緯](../archive/unimplemented/with_struct_embedding.html)）。

### 6.1 メンバ修飾子

#### private修飾子
`private`修飾子を持つメンバは直接アクセス不可。コンストラクタ・デストラクタ内の`this`ポインタからのみアクセス可能。

```cm
struct Person {
    string name;        // 外部からアクセス可能
    private int age;    // コンストラクタ/デストラクタ内からのみアクセス可能
}

impl Person {
    self(string name, int age) {
        this.name = name;
        this.age = age;   // ✓ コンストラクタ内からアクセス可能
    }
}

// アクセサはフリー関数として定義
int getAge(const Person& p);  // 実装はfriend関数等で別途提供

void main() {
    Person p("Alice", 30);
    p.name = "Bob";     // ✓ OK
    // p.age = 30;      // ❌ エラー: privateメンバへの直接アクセス
}
```

#### default修飾子
`default`修飾子はデフォルトメンバを指定。構造体に1つだけ設定可能。メンバ名を省略した場合にこのメンバにアクセス。

```cm
struct Wrapper {
    default int value;  // デフォルトメンバ
    string tag;
}

void main() {
    Wrapper w;
    w.value = 10;  // 通常のアクセス
    w = 20;        // デフォルトメンバへのアクセス（w.value = 20と同等）
    int x = w;     // デフォルトメンバの取得（x = w.valueと同等）
}
```

**制約：**
- `default`修飾子は構造体に1つのメンバにのみ指定可能
- 複数のdefaultメンバはコンパイルエラー

### 6.2 ネスト型宣言（v0.17.1）

struct/enum本体の中に別のstruct/enum型を宣言できる。
ネスト型は外側の型の名前空間に属する独立した型（C++のネストクラス相当）で、外側のインスタンスとメモリ上の関係は持たない。

```cm
struct Outer {
    struct Inner {
        int mem;
    };
    enum Mode {
        FAST,
        SLOW,
    }
    Inner inner;
    Mode mode;
}

enum Category {
    enum Sub {
        MEM = 10,
        REG,
    },
    A = 5,   // ネスト宣言は値スロットを消費しない（A=5, B=6）
    B,
}
```

**意味論：**
- 正準名はフラット名 `Outer::Inner`。ネスト深度は任意（`Outer::Mid::Inner`）
- 外側の型本体の中では非修飾名（`Inner`）・部分修飾名（`Mid::Inner`）で参照でき、外側からは完全修飾パスで参照する
- ネストenumの値は `Outer::Inner::MEM` の修飾チェーンで参照する（variantは常に最終セグメント）
- ネスト型の可視性は外側の型に追従する
- `impl Outer::Inner { ... }` によるメソッド・静的メソッド定義が可能

### 6.3 C/C++スタイルの単一宣言（v0.17.1）

型定義と同時に変数/フィールドを宣言できる（C/C++の `struct {...} x;` と同じ方式）。
匿名struct/enumは宣言子必須で、内部的には先頭宣言子から `__anon_<宣言子>` 名を合成した通常の型として扱われる。

```cm
// トップレベル: 宣言子はゼロ初期化のグローバル変数になる
struct {
    struct {
        int mem;
    } str;
} STR;              // STR.str.mem でアクセス

struct Named {
    int v;
} g1, g2;           // 型Namedの定義とグローバルg1,g2の宣言

// struct本体内: 宣言子はフィールドになる
struct Outer {
    struct Inner {
        int mem;
    } a, b;         // 型Outer::Innerの定義とフィールドa,b
    enum { FAST, SLOW } mode;
};
```

- 末尾`;`省略構文（`struct X {}`）の直後に来る通常宣言（`P make()` 等）と区別するため、宣言子は「識別子の直後が `;` か `,`」の場合のみ受理される
- 宣言子への初期化子（`struct X {} g = ...;`）は未対応（別文 `X g = ...;` で書く）
- enum本体内（値スロットのみの文脈）では宣言子は使えない

**制約：**
- ジェネリックstruct/enumの本体にはネスト型を宣言できない
- ネスト型宣言自身にジェネリックパラメータは付けられず、ジェネリック型宣言に宣言子は付けられない
- extern struct内のネスト型・宣言子なしの匿名struct/enumは未対応

## 7. マクロ定義

**正式構文：`#macro`キーワード**

```cm
// 正しい
#macro void LOG(string msg) {
    println("[LOG] " + msg);
}

#macro <T> void SWAP(T& a, T& b) {
    T temp = a;
    a = b;
    b = temp;
}

// 間違い（バックスラッシュ継続は使わない）
#define LOG(msg) \     // ❌
    println(msg)
```

## 8. 関数ディレクティブ

```cm
#test
void test_addition() {
    assert(add(1, 2) == 3);
}

#bench
void bench_sort() {
    // ベンチマークコード
}

// inline修飾子はキーワード形式（LLVMのinlinehint属性としてコード生成へ伝搬する）
inline int square(int x) {
    return x * x;
}

#deprecated("Use new_function instead")
void old_function() { }
```

## 9. モジュールシステム

```cm
// インポート
import std::io;
import std::collections::{Vec, HashMap};
import math::*;

// エクスポート
export struct MyStruct { }
export void my_function() { }
export typedef MyType = int;
```

## 10. 型推論規則

**明示的宣言必須（暗黙的推論なし）**

```cm
// 正しい：型パラメータを明示的に宣言
<T> T identity(T value) {
    return value;
}

// 間違い：暗黙的な型推論
T identity(T value) {  // ❌ Tが未宣言
    return value;
}
```

### 例外：単一大文字の自動認識（検討中）

```cm
// 将来的に許可される可能性
T max(T a, T b) {  // Tは自動的にジェネリックと認識
    return a > b ? a : b;
}
```

## 10.1 シフト演算の境界意味論（v0.17.0確定）

シフト量は演算幅でmodを取る（`int`値 `<< 32` は `<< 0`、`long`値 `<< 65` は `<< 1` と等価）。
演算幅は両オペランドの型のうち広い側の幅であり、同じ型同士では左オペランドの型幅に等しい（`utiny`値を`int`値でシフトする場合は32でmodを取る）。
C言語のような未定義動作にはせず、全バックエンド（native/jit/js/wasm/sv）・全最適化レベルで同一結果を保証する（定数畳み込みとコード生成の両方が同じマスクを適用する）。
グローバル`const`の初期化式のコンパイル時評価も同じ規則に従う（`const int K = 1 << 32;` は `1`）。

右シフトは、どちらかのオペランドが符号なし整数型なら論理シフト、両方が符号付きなら算術シフトである（v0.18.0確定。SVを含む全バックエンドで共通であり、`int`の`-16`を`uint`の`2`で右シフトした結果は`1073741820`になる）。

SVバックエンドでは、次のように出力する（v0.18.0確定）。

- 両オペランドが整数スカラ型のシフトは、シフト量を演算幅でマスクして出力する（`one << (n & 32'd31)`）
- `bit[N]`を含むシフトはシフト量をマスクせず、SV本来の意味論（幅以上のシフト量で全ビットが押し出される）になる

## 10.2 混合数値二項演算の昇格（v0.17.0確定）

算術（`+ - * / %`）・比較（`== != < > <= >=`）の二項演算で浮動小数と整数が混在する場合、整数オペランドは浮動小数側の型へ暗黙昇格する（`int × double → double`、`float × double → double`。C言語のusual arithmetic conversionsの浮動小数規則に準拠）。
複合代入（`+= -= *= /= %=`）は宛先型（左辺）へ右辺を揃える（`double += int` はsitofp、`int += double` はfptosi切り詰め）。
昇格Castの挿入は型検査（`infer_binary`）が唯一の判断点であり、MIR loweringは「二項演算のオペランドは同型」を前提に混合到達を診断で停止する。
整数同士の幅混在（`int × long` 等）は従来どおりコード生成の幅合わせによる（結果型はより広い方）。
floatオペランドと浮動小数リテラルの混合（`f / 2.0`）はdoubleへ昇格せず、リテラル側をfloatへ適合させて演算をfloat幅で行う（リテラルの型は文脈で決まる）。

## 10.3 数値変換の暗黙/明示の境界（v0.17.0確定・段階導入）

代入的文脈（let初期化・代入・複合代入・return）の数値変換は、次の分類表で扱いを決める（型検査`classify_numeric_conversion`が唯一の定義点）。

| 分類 | 例 | 扱い |
|---|---|---|
| 拡大（値を保存） | `int→long`・`short→int`・`uint→long`・`int→float/double`・`float→double` | 暗黙可・無診断 |
| 縮小（情報を失いうる） | `long→int`・`int→short`・`double→float`・`double/float→int` | 受理するが警告（`as`の付与を提案）。`check/lint --strict`ではエラー |
| 符号解釈の変化 | `int→uint`・`int→ulong` | 受理するが警告。`--strict`ではエラー |
| 符号なし→符号付き整数 | `uint→int`・`usize→int` | 現段階は暗黙可・無診断（`len()`/`cap()`/`sizeof`等の読み出しイディオムを維持。2^31超の縮小リスクは--strictでの診断化を将来検討） |
| 意味変化 | `int↔char`・`int↔bool`・`数値↔string` | `as`必須（従来どおり型エラー） |

宛先に適合するリテラル（`short s = 5;`・`uint u = 7;`・`float f = 2.5;`・`ulong u = 0xFFFFFFFFFFFFFFFF;`）は縮小・符号変化に該当しても診断しない（明示的な負値リテラルの符号なし宛先は診断する）。
受理された変換のうち浮動小数が絡むもの（整数→浮動小数・浮動小数幅違い・浮動小数→整数）は、MIR loweringの`coerce_numeric_context`がlet/代入/引数/デフォルト引数/return/構造体フィールドの各文脈で変換Cast（sitofp/fptrunc/fptosi相当）を挿入し、「受理したのに未変換」のビット再解釈を構造的に排除する。
整数同士の幅違いは従来どおりコード生成の幅合わせ（2の補数ラップ）による。
`as`で明示する変換のうち、`char`との変換の値は10.8節、`bool`との変換の値は10.12節で定める。

## 10.4 文字列APIの添字単位（v0.17.0確定）

文字列APIは「コードポイント系」と「バイト系」の2系統に分離し、系統内で長さと添字の単位を一致させる（混用が非ASCII文字列の走査を壊すため）。

| 系統 | 長さ | 要素アクセス | 反復 | 部分列・検索 |
|---|---|---|---|---|
| コードポイント系 | `len()`（コードポイント数） | `codepoint_at(i)`（uintスカラ・範囲外0）・`charAt(i)`/`at(i)`（char・ASCIIのみ値を返し非ASCIIコードポイントと範囲外は`'\0'`）・`first()`/`last()`（char・`charAt(0)`/`charAt(len() - 1)`と同じ値）・`chars()`（uint[]実体化） | `for (cp in s.chars())`（コードポイントごと） | `substring(a,b)`/`slice(a,b)`・`indexOf(t)`（いずれもコードポイント添字） |
| バイト系 | `byte_len()`（UTF-8バイト数） | `byte_at(i)`（int・生バイト0..255・範囲外0） | `for (char ch in s)`（文字列のfor-in。バイトごと） | （バイト添字の部分列APIは未提供。バイト列が必要な場合は`std::strings::from_bytes`と組で扱う） |

`charAt`/`at`の戻り型`char`は1バイトでありASCII範囲のコードポイントのみ忠実に表現できるため、非ASCIIの値取得には`codepoint_at`を使う。生バイト走査（プロトコル解析等）は`byte_len()`+`byte_at()`を対で使う。全バックエンド（native/jit/wasm/js/ts）で同一の値を返す（jsはUTF-16内部表現だがAPI境界でUTF-8バイト/コードポイントへ変換して揃える）。

文字列のfor-in（`for (char ch in s)`）はバイト系に属する（v0.18.0確定）。
`byte_len()`回反復し、各要素は`byte_at(i)`の生バイト（0..255）を`char`で持つ（`"aé😀"`は7回反復し、`97,195,169,240,159,152,128`を取り出す）。
コードポイント単位で反復する場合は`for (cp in s.chars())`を使う（同じ文字列で3回反復し、`97,233,128512`を取り出す）。

`first()`/`last()`は`charAt(0)`/`charAt(len() - 1)`と同じ値を返す（v0.18.0確定）。
先頭・末尾のコードポイントがASCIIならその文字を返し、非ASCIIの場合と空文字列の場合は`'\0'`を返す（`"あbc".first()`は`'\0'`、`"あbc".last()`は`'c'`）。

`trim()`が両端から取り除く空白は、スペース（0x20）と0x09〜0x0D（`\t`・`\n`・`\v`・`\f`・`\r`）の6種である（v0.18.0確定。`std::strings::chars::is_space`と同じ集合）。
NBSP（U+00A0）などのUnicodeの空白は取り除かない。

## 10.5 deferのスコープ意味論（v0.18.0確定）

`defer`は宣言されたブロックの退出時に実行される（関数末尾ではない）。
ここでのブロックとは関数本体・`if`/`else`の分岐本体・`match`のアーム・`while`/`for`の本体・`must {}`の本体・単独の`{}`ブロックであり、全ての文ブロックが同一のdefer境界を持つ。
同一ブロック内に複数の`defer`がある場合は登録の逆順（LIFO）で実行される。
`defer`はdefer文が実行された時点で登録されるため、実行されなかった分岐内の`defer`は発火しない。
ループ本体の`defer`は反復ごとに登録・発火する（周回をまたいで持ち越されない）。
`return`・`break`・`continue`による早期脱出では、脱出により退出する全スコープの`defer`が内側のスコープから順に実行される（`return`は関数本体まで、`break`/`continue`は対象ループ本体まで）。
各スコープの退出時は`defer`実行後にスコープ内変数のデストラクタが実行される（defer→デストラクタの順）。

```cm
int main() {
    int n = 1;
    if (n > 100) {
        defer println("never");  // 分岐が実行されないため発火しない
    }
    println("end");
    return 0;  // 出力: end
}
```

実行待ちの`defer`（登録済みでまだ実行されていない`defer`）の本体が参照する変数は、その`defer`のブロックを抜けるまで`move`できない（型検査のコンパイルエラー）。
`defer`はブロックの退出時、つまり`move`の後に実行され、move済みの値を使うことになるためである。

- 内側のブロックや分岐の中での`move`と、`return move a;`も対象になる
- `defer`のブロックを抜けた後の`move`と、`defer`が参照しない変数の`move`は受理される

```cm
struct R { int id; }

void sink(R r) { println("sink {r.id}"); }

int main() {
    R a = {id: 1};
    R b = {id: 2};
    {
        defer println("inner defer sees {b.id}");
    }
    sink(move b);  // OK: bを参照するdeferのブロックは退出済み
    defer println("defer sees {a.id}");
    sink(move a);  // エラー: Cannot move variable 'a' while a registered defer uses it
    return 0;
}
```

### デストラクタの実行順と破棄の時点（v0.18.0確定）

- スコープ内の変数は、`defer`の実行後に宣言の逆順で破棄される
- `for`の初期化宣言で宣言した変数は、ループを抜けた時点で破棄される（囲むブロックの終了までは持ち越さない）
- 集約の破棄は、内包する値のデストラクタへ連鎖する
  - 構造体はフィールドを宣言の逆順に破棄する（明示デストラクタ`~self()`を持つ構造体は、その本体を実行した後にフィールドを破棄する）
  - 固定長配列は末尾の要素から破棄する
  - ペイロード付きenumは保持中のバリアントのペイロードを破棄する
  - 対象はジェネリックでない構造体・ペイロード付きenumと固定長配列であり、動的スライスの要素とジェネリック型に内包された値は破棄されない
- 代入は、右辺を評価した後・書き込みの前に、代入先の旧値を破棄する（`R a(1); R b(2); b = move a;`は代入の時点で`b`の旧値を破棄する）
- 初期化子なしで宣言した変数やフィールドが保持するゼロ値（10.6節）も、1つの値として破棄される
- 関数が値で返したデストラクタ持ち構造体の一時オブジェクト（メソッドのレシーバ・フィールドの読み出し・値を捨てる式文に使ったもの）は、次の時点で生成の逆順に破棄される
  - 通常の文では文末
  - 分岐とループの条件式では分岐の前（ループの条件式は反復ごと）
  - `return`の式では戻り値の確定後
  - メソッドの戻り値が`string`やポインタなどレシーバの資源を共有し得る型のときは、一時オブジェクトを破棄しない

## 10.6 未初期化ローカル変数のゼロ初期化（v0.18.0確定）

初期化子なしで宣言されたローカル変数は型ごとのゼロ値で初期化される（全バックエンド・全最適化レベルで共通）。
ゼロ値は整数型が`0`、浮動小数点型が`0.0`、`bool`が`false`、`char`が`'\0'`、`string`が空文字列`""`、ポインタ・関数ポインタが`null`である。
構造体・ユニオン・固定長配列はフィールド/要素が再帰的にゼロ初期化され、スライスは空スライス（長さ0）になる。
グローバル変数・`static`変数は従来どおりゼロ初期化される（本節はローカル変数の意味論をこれに揃えるもの）。
`null`の関数ポインタの呼び出しは未定義動作である（ゼロ初期化は読み出し値の決定性を保証するもので、呼び出しの安全性までは保証しない）。
初期化前の読み出し・呼び出しは`cm check`の初期化前使用診断（通常は警告・`--strict`はエラー）の対象であり、関数ポインタ変数の呼び出しも変数読み出しとして検査される。

```cm
int main() {
    int a;        // 0
    double d;     // 0.0
    bool b;       // false
    string s;     // ""
    int* p;       // null
    int*(int) f;  // null（呼び出しは未定義動作）
    println("{a} {d} {b}");  // 出力: 0 0 false
    return 0;
}
```

ジェネリック関数とジェネリックimplのメソッドの中で、型パラメータ`T`そのものを型として初期化子なしで宣言したローカル（`T z;`）も、単相化で確定した具体型のゼロ値で初期化される。
`T = int`なら`0`、`T = double`なら`0.0`、`T = bool`なら`false`、`T = string`なら`""`になり、`T`が構造体なら全フィールドがゼロになる。
この宣言では、`T`が引数なしコンストラクタを持つ構造体であってもコンストラクタは呼ばれない。

```cm
<T> T zero_like(T sample) {
    T z;
    return z;
}

int main() {
    string s = zero_like("abc");
    bool empty = s == "";
    println("{zero_like(5)} {zero_like(2.5)} {zero_like(true)} {empty}");  // 出力: 0 0 false true
    return 0;
}
```

## 10.7 構造体・enumの等値比較（v0.18.0確定）

構造体同士の `==` / `!=` は `Eq` 実装（`with Eq`・`#[derive(Eq)]`・`impl ... for Eq`）が必須であり、未実装の構造体比較は型検査段のコンパイルエラーになる（`Cannot compare values of struct type '<型名>' with '==' / '!=': implement Eq (with Eq) for '<型名>'`）。
従来は無診断で受理され、コード生成が構造体の生バイトをC文字列として比較する壊れた結果（`P{256,1} == P{512,2}` が `true`）を黙って返していた。

ペイロード付きenum（タグ付きユニオン）同士の `==` / `!=` は言語組込みの構造比較であり、タグとペイロードの内容の両方を比較する（`Opt::Some(5) == Opt::Some(6)` は `false`）。
`Eq` 実装は不要。
`string`のペイロードはポインタではなく内容で比較する（`S::Txt("abc")` と、連結で作った同じ内容の `S::Txt(a + b)` は等しい）。
enum値とバリアント名定数の比較（`opt == Option::Some`）は従来どおりタグのみの比較である。

`#[derive(Eq)]` / `with Eq` が合成する比較本体では、`Eq` 未実装のネスト構造体フィールドも構造比較として扱われ、その中の`string`フィールドは内容で比較する（フィールド型が `Eq` を実装していればその `operator==` が使われる）。
この等値意味論は全バックエンド（native/jit/wasm/js）で一致する。
ただし、浮動小数のペイロード（`NaN`同士、`0.0`と`-0.0`）と、`string`を要素とする動的スライスのペイロードは、LLVM系がバイト列の一致で、jsが値の一致で判定するため結果が分かれる（未解決の差異であり、この2つの場合の結果は規定しない）。

インターフェース値（インターフェース型の値）は組込みの等値と順序を持たず、インターフェース値を被演算子とする `==` / `!=` / `<` / `>` / `<=` / `>=` は型検査のコンパイルエラーになる（`Cannot compare values of interface type '<型名>' with '==': interface values have no built-in equality or ordering (compare values obtained through the interface's methods instead)`）。
組込みの比較がインターフェース値へ到達する値の `==` / `!=` も、同じく型検査のコンパイルエラーになる（`Cannot compare values of type '<型名>' with '==': the comparison reaches a value of interface type '<インターフェース名>', which has no built-in equality`）。

- インターフェース値を要素に持つ配列とスライス
- インターフェース値をペイロードに持つenum（`Option`・`Result`を含む）
- インターフェースを変種に持つユニオン
- インターフェース値のフィールドを持つ構造体（`with Eq` / `#[derive(Eq)]` は `Cannot derive 'Eq' for struct '<型名>'` の診断になる）

境界の無い型パラメータの値を比較するジェネリック関数（`<T> bool same(T x, T y) { return x == y; }`）へ、インターフェース型やインターフェース値へ到達する型を束縛する呼び出しもコンパイルエラーになる（`Cannot use 'Shape' as type parameter 'T' of 'same': ...`）。
バリアント名との比較（`e == E::N`・`o == Option::None`）はタグだけを比べるため、ペイロードがインターフェース値でも受理される。
インターフェース値の比較が必要な場合は、インターフェースのメソッドで取り出した値どうしを比較する（`a.area() == b.area()`）。

## 10.8 charの符号性（v0.18.0確定）

`char`は符号なし8bit（値域0..255）である（`byte_at()`が「生バイト0..255のint」を返す仕様との整合）。
整数型への変換（`c as int`・`c as long` 等）はゼロ拡張であり、`(128 as char) as int` は全バックエンド・全最適化レベルで`128`になる（`-128`への符号拡張はしない）。
整数型から`char`への変換（`i as char`）は下位8bitへの切り詰め（mod 256）である（`322 as char` は `66`）。
`char`同士の比較（`== != < > <= >=`）は符号なし比較であり、`(128 as char) < 'a'` は `false`（128 < 97）になる。
定数畳み込み（MIR）と実行時コード生成（LLVM/js）は同一の符号性で評価し、最適化レベルによる出力差を生じない。

## 10.9 ジェネリック呼び出しの型引数推論（v0.18.0確定）

呼び出しサイトの型引数は、仮引数型と実引数型の構造的単一化で推論する。照合は`T`そのもの・ポインタ/参照/配列の要素型（`T*`・`T&`・`T[]`・多段）・ジェネリック構造体の型引数（`Box<T>`）・関数ポインタのシグネチャ（`U*(T)`の戻り値型と各引数型）を再帰的に辿る。
関数ポインタ引数の戻り値型にのみ現れる型パラメータ（`<T, U> U[] mapv(T[] xs, U*(T) f)`の`U`）も、渡されたラムダ・名前付き関数のシグネチャから束縛される。
明示型引数（`mapv<int, double>(xs, f)`）は単一化より優先され、推論結果に上書きされない。
引数位置に現れる型パラメータが束縛できない呼び出し（例: 関数ポインタ引数へ`null`を渡す）はコンパイルエラーとする（`Cannot infer type parameter 'U' in call to generic function 'f'`）。無診断のまま既定`int`で特殊化する従来挙動は、`double`/`long`でゴミ値・`string`でSIGSEGVを引き起こすため廃止した。
戻り値型にのみ現れる型パラメータは、従来どおり代入先の型から単相化時に推論される。

同じ型パラメータへ食い違う型が束縛される呼び出しはコンパイルエラーとする（`Conflicting types for type parameter 'T' in call to generic function 'second': 'int' from argument 1, but 'string' from argument 2`）。
明示型引数と実引数の食い違いも同じくエラーになる（`second<int>(1, "two")`）。
束縛は、型が文脈で決まる実引数（後述）を除く実引数を左から順に照合して決まり、束縛済みの型パラメータに対する後続の実引数は、仮引数型の中で型パラメータが現れる位置に応じて次のように扱う。

- 型パラメータそのもの（`T`）の位置では、非ジェネリック関数の引数と同じく10.3節の規則で実引数を束縛型へ暗黙変換する（`double d`と`int i`に対する`second(d, i)`は`T = double`で`i`を`double`へ変換する。縮小変換は警告付きで受理し、`--strict`ではエラー）
- 値の変換が起きないネスト位置（`T*`・`T[]`の要素型、`Box<T>`の型引数、`U*(T)`のシグネチャ）では、束縛型と同一の型でなければエラーになる（`T*`へ`int*`と`long*`を渡す呼び出しは数値同士でもエラー）

暗黙変換が起きるのは型パラメータそのものの位置だけである。
型が文脈で決まる実引数は、次のように扱う。

- 数値リテラルと`null`は、他の実引数で束縛が決まらない型パラメータに対してだけ束縛元になる（`long big`に対する`maxv(1, big)`は`T = long`。リテラル同士では浮動小数を優先し、整数は幅の広い型を優先する）
- 無名の構造体リテラル（`{x: 1, y: 2}`）と、リテラルだけから成る配列リテラル（`[1, 3000000000]`）は、他の実引数で決まった束縛を期待型として推論される

型パラメータを含まない仮引数は、非ジェネリック関数の呼び出しと同じ規則で検査する。
ジェネリック構造体のメソッド呼び出しでも、実引数の型を束縛済みの型引数と照合する（`Box<int>`の`void set(T x)`へ`string`を渡す呼び出しはエラー）。

## 10.10 符号付き整数除算のオーバーフロー意味論（v0.18.0確定）

符号付き整数の最小値を`-1`で割る除算（`INT_MIN / -1`・`LONG_MIN / -1`等）は2の補数でラップし、商は被除数自身（`INT_MIN`）、剰余（`%`）は`0`になる。
C言語のような未定義動作にはせず、全バックエンド（native/jit/js/wasm）・全最適化レベルで同一結果を保証する（定数畳み込みとコード生成の両方が同じラップ値へ確定させる）。
最小値以外の`-1`除算は通常の符号反転（`7 / -1 == -7`・`-2147483647 / -1 == 2147483647`）であり、ゼロ除算は従来どおり実行時エラー「integer division by zero」で停止する。

## 10.11 整数の単項マイナス・ビットNOTのオーバーフロー意味論（v0.18.0確定）

整数の単項マイナス（`-x`）とビットNOT（`~x`）は、被演算子の型の幅で2の補数としてラップする。

- 符号付き整数の最小値の符号反転は、その値自身になる（`-INT_MIN == INT_MIN`・`-LONG_MIN == LONG_MIN`）
- 符号なし整数の`-x`と`~x`は、型の幅の符号なしの値になる（`uint`の`5`に対して`-x`は`4294967291`、`~x`は`4294967290`。`uint`の`0`に対して`~x`は`4294967295`）
- 64bit整数の`~x`は64bit幅で評価する（`long`の`5000000000`に対して`~x`は`-5000000001`）

C言語のような未定義動作にはせず、全バックエンド（native/jit/js/wasm）・全最適化レベルで同一結果を保証する（定数畳み込み・`const`の初期化式のコンパイル時評価・コード生成が同じラップ値へ確定させる）。

```cm
int neg(int x) { return -x; }
uint neg_u(uint x) { return -x; }
uint not_u(uint x) { return ~x; }

int main() {
    int imin = -2147483648;
    uint five = 5;
    println("{neg(imin)} {neg_u(five)} {not_u(five)}");  // 出力: -2147483648 4294967291 4294967290
    return 0;
}
```

## 10.12 boolとの明示変換（v0.18.0確定）

`x as bool`は数値変換（下位ビットへの切り詰め）ではなく、`0`との比較`x != 0`として評価する。

- 整数は`0`以外が全て`true`になる（`256 as bool`・`4294967296 as bool`は`true`）
- 浮動小数は`!=`と同じ比較であり、`0.5`は`true`、`-0.0`は`false`、NaNは`true`になる
- ポインタは`null`との比較であり、`null`以外は`true`になる
- `char`は`'\0'`以外が`true`になる

`bool`から数値型への変換（`b as int`・`b as long`・`b as double`等）は、`false`が`0`、`true`が`1`になる（`(5 as bool) as int`は`1`）。
同じ式の結果は全バックエンド（native/jit/js/wasm/sv）・全最適化レベルで一致する。
`string`からの`as bool`の結果は規定しない（バックエンド間で一致しない）。

```cm
int main() {
    int i = 256;
    double h = 0.5;
    bool a = i as bool;      // true（下位8bitへ切り詰めない）
    bool b = h as bool;      // true（0.5 != 0.0）
    int n = a as int;        // 1
    println("{a} {b} {n}");  // 出力: true true 1
    return 0;
}
```

## 10.13 return漏れ経路の戻り値（v0.18.0確定）

戻り値型が`void`でない関数で、`return`を実行せずに関数の末尾へ到達する経路（return漏れ）の戻り値は、10.6節と同じ型ごとのゼロ値になる（全バックエンド・全最適化レベルで共通）。

- 整数は`0`、浮動小数は`0.0`、`bool`は`false`、`string`は空文字列`""`（`== ""`が真になる）
- スライスは空スライス、構造体と固定長配列は再帰的にゼロ
- 戻り値型が型パラメータ`T`の関数は、単相化後の具体型がスカラまたは`string`のとき、その型のゼロ値を返す
- implのメソッドの戻り値にも同じ規則を適用する

return漏れの経路を持つトップレベルの関数には警告を出す（`non-void function 'name' has a path that falls off the end without returning a value`）。
この警告は`cm check`/`cm lint`に加えて`cm run`/`cm compile`でも表示する。
エラーへの昇格は`--strict`付きの`cm check`/`cm lint`に限り、通常のビルドは止めない。

```cm
string name(int x) {
    if (x > 0) { return "pos"; }
}  // 警告: non-void function 'name' has a path that falls off the end without returning a value

int main() {
    string s = name(-1);
    bool empty = s == "";
    println("{empty}");  // 出力: true
    return 0;
}
```

## 10.14 変数の再宣言とグローバル変数の隠蔽（v0.18.0確定）

同じ関数の中では、宣言の時点で見えているローカル変数または仮引数と同名の変数を宣言できない（コンパイルエラー。`--strict`の有無に関わらない）。
入れ子のスコープでの宣言も対象であり、外側の変数を内側で隠すシャドーイングは無い。

- 対象となる宣言は次のとおり
  - ローカル変数の宣言
  - `for`の初期化宣言とfor-inのループ変数
  - `match`のアームの束縛（変数パターン・バリアントのペイロードの束縛・型パターン）
  - ラムダの仮引数と、ラムダ本体の中の宣言（ラムダ本体からは囲む関数のローカル変数が見えるため、囲む関数の変数と照合する）
- スコープの単位は次のとおり
  - 仮引数は関数本体の直下と同じスコープに属する（同名の仮引数の重複もエラー）
  - `for`の初期化宣言は`for`文の中だけで有効であり、`for`本体の直下と同じスコープに属する
  - `match`のアームの束縛はアーム本体の直下と同じスコープに属する
- 互いに見えない兄弟のスコープでの同名の宣言と、入れ子のスコープを抜けた後の同名の宣言は、別の変数として受理する
- 同じスコープでの再宣言は`Variable 'x' is already declared in this scope`、外側のスコープの変数の再宣言は`Variable 'x' is already declared in an enclosing scope (...)`を報告し、以前の宣言の位置を注記で示す
- 同じファイルのトップレベルにある同名のグローバル変数どうしの重複もコンパイルエラーになる

グローバル変数と同名のローカル宣言は受理し、警告を出す（`Variable 'g' has the same name as a global variable and hides it in this scope`）。

- 警告は`cm check`に加えて`cm run`/`cm compile`でも表示する
- 宣言の初期化子の中の同名の参照と、宣言の有効範囲の外の参照は、グローバル変数を指す

```cm
int g = 42;

int main() {
    int x = 1;
    {
        int x = 2;                   // エラー: Variable 'x' is already declared in an enclosing scope
    }
    for (int x = 0; x < 3; x++) { }  // エラー: 同上
    {
        int y = 1;
    }
    int y = 2;                       // OK: 入れ子のスコープを抜けた後の宣言は別の変数
    int g = g + 1;                   // 警告: Variable 'g' has the same name as a global variable and hides it in this scope
    println("{x} {y} {g}");          // エラーの2行を除くと出力は 1 2 43（初期化子のgはグローバル変数を指す）
    return 0;
}
```

## 10.15 matchのアームの評価順・ガード・網羅性（v0.18.0確定）

`match`のアームは記述順に評価し、最初に一致したアームを選ぶ（文形式と式形式で共通）。

- ガード（`パターン if 条件`）付きのアームは、パターンが一致してもガードが偽なら選ばれず、次のアームへ進む
- 無条件に一致するアーム（ガードの無い`_`と変数束縛）より後ろのアームには到達しない
- パターンの束縛（変数束縛・バリアントのペイロードの束縛・ユニオンの型パターンの束縛）は、ガードとアーム本体の両方から参照できる
- 網羅性にはガードの無いアームだけを数える（ガードが偽になる値を取りこぼすため）

ガード付きのアームを数えれば網羅できていた`match`は、専用の診断でコンパイルエラーになる（`Non-exhaustive match: arms with a guard do not count toward exhaustiveness because the guard may be false (add an arm without a guard, such as '_')`）。

```cm
string size(int v) {
    return match (v) {
        1 => "one",
        n if n > 100 => "big {n}",  // ガードが偽なら次のアームへ進む
        _ => "small",
    };
}

int main() {
    println("{size(1)} / {size(200)} / {size(3)}");  // 出力: one / big 200 / small
    return 0;
}
```

## 10.16 enumバリアントの値としての扱い（v0.18.0確定）

ペイロード付きenum（タグ付きユニオン）のユニットバリアント（ペイロードの無いバリアント。`Opt::None`）は、そのenum型の値である。

- 関数とメソッドの引数、配列リテラルの要素、`push`の引数、三項演算子の枝、`match`式のアームなど、値を書ける位置へ直接書ける（`unwrap_or(Opt::None, 7)`）
- 期待型の無い位置（`auto n = Opt::None;`・ジェネリック関数の型パラメータ）でもenum型に推論される
- `int`の変数や引数へ渡すと、型不一致のコンパイルエラーになる
- ジェネリックenum（`Option<T>`など）のユニットバリアントは、期待型が決まる位置でそのenum型の値になる

ペイロード付きバリアントの裸名（`Opt::Some`）は値ではなく、引数付きの構築（`Opt::Some(3)`）以外の位置ではコンパイルエラーになる（`Enum variant 'Opt::Some' has a payload and cannot be used without arguments (construct it as 'Opt::Some(...)')`）。
例外として、同じenumの値との`==`/`!=`の被演算子に書いた裸名（`s == Opt::Some`）は、10.7節のタグだけの比較として受理する。
ペイロードの無いバリアントだけを持つenum（値enum）は、従来どおり`int`と互換である。

```cm
enum Opt { Some(int), None }

int unwrap_or(Opt o, int d) {
    return match (o) {
        Opt::Some(v) => v,
        Opt::None => d,
    };
}

int main() {
    println("{unwrap_or(Opt::None, 7)}");  // 出力: 7
    Opt s = Opt::Some(2);
    bool is_some = s == Opt::Some;         // タグだけの比較（10.7節）
    println("{is_some}");                  // 出力: true
    // Opt o = Opt::Some;                  // エラー: Enum variant 'Opt::Some' has a payload and cannot be used without arguments
    // int k = Opt::None;                  // エラー: Type mismatch in variable declaration 'k': expected 'int', got 'Opt'
    return 0;
}
```

## 10.17 enum・typedefユニオンのサイズとアライメント（v0.18.0確定）

`__sizeof__`と`__alignof__`は、enumとtypedefユニオンに対して次の値を返す（コード生成の実レイアウトと一致し、全バックエンドで共通）。

| 型 | `__sizeof__` | `__alignof__` |
|---|---|---|
| ペイロード無しのenum | `4`（`int`と同じ） | `4` |
| ペイロード付きenum・typedefユニオン | `4 + N` | `4` |

ペイロード付きenumとtypedefユニオンのレイアウトは`{i32 tag, [N x i8] payload}`であり、`N`は最大のペイロードのサイズを最低8へ切り上げた値である。

- 最大のペイロードが8バイト以下なら`N = 8`でサイズは`12`になる（`enum E { A(int), B }`・`typedef IL = int | long;`）
- 最大のペイロードが12バイトなら`N = 12`でサイズは`16`、16バイトなら`N = 16`でサイズは`20`になる

ジェネリックenumの具体化（`Option<T>`など）には、この規則を適用しない。

## 10.18 インターフェース値のコピーと変換（v0.18.0確定）

インターフェース値は、ペイロードを指す`data`とメソッド表`vtable`の組である。

- 値からのupcast（`I i = s;`）は、ペイロードを複製してから包む（`i`経由の変更は元の具象値`s`へ反映されない）
- ポインタからのupcast（`I* p = &s;`）は、元の記憶域を指す（`p`経由の変更は`s`へ反映される）
- インターフェース値のコピー（変数への代入・引数・戻り値・構造体フィールドと固定長配列への格納）は`data`を共有する（コピー先のメソッド呼び出しによる変更は、コピー元からも見える）

インターフェースへの変換は`as`でも明示できる（`s as I`・`&s as I*`）。

- 受理するのは暗黙変換と同じく、そのインターフェースを実装した構造体の値かそのポインタと、境界にそのインターフェースを持つ型パラメータの値（`<T: I>`の本体の`t as I`）である
- それ以外の型からインターフェースへの`as`はコンパイルエラーになる（`Cannot cast 'D' to interface type 'I' with 'as': ...`）

インターフェース値とそのポインタからの`as`によるダウンキャスト（`i as S`・`p as S*`）と、別の型への変換（別のインターフェース・スカラ等）は、コンパイルエラーになる（`Cannot cast 'I' to 'S' with 'as': downcasting an interface value (or a pointer to one) to a concrete type, or converting it to another type, is not supported (call the interface's methods instead)`）。
インターフェース値は具象型を実行時に判別する情報を持たないためである。
同一インターフェースへの`as`と、そのインターフェースを変種に持つユニオンへの`as`は受理する。
インターフェースへのポインタと`void*`の暗黙変換は、どちら向きも受理しない。
インターフェース値の比較の扱いは10.7節で定める。

```cm
interface Counter {
    void inc();
    int get();
}

struct C { int n; }

impl C for Counter {
    void inc() { self.n = self.n + 1; }
    int get() { return self.n; }
}

int main() {
    C c = {n: 0};
    Counter k = c;       // 値からのupcast: cの複製を包む（c as Counter も同じ）
    Counter k2 = k;      // コピー: dataを共有する
    k2.inc();
    println("{k.get()} {k2.get()} {c.n}");  // 出力: 1 1 0
    Counter* p = &c;     // ポインタからのupcast: cの記憶域を指す
    p->inc();
    println("{c.n}");    // 出力: 1
    // C back = k as C;  // エラー: Cannot cast 'Counter' to 'C' with 'as'
    return 0;
}
```

## 10.19 グローバル変数の初期化（v0.18.0確定）

グローバル変数の初期化子は、入口の関数の本体より前に1回だけ評価する（SV以外の全バックエンド・全最適化レベルで共通。SVは初期化子から初期値を出力する）。
入口の関数は、ホスト・wasm・JS・ベアメタルでは`main`、UEFIでは`efi_main`、テストでは各`#[test]`関数である。

- 定数だけで決まる初期化子はコンパイル時に評価し、データ領域の初期値にする（プログラムの最初の命令より前に値が揃い、入口の関数やブートコードの経路に依存しない）
  - リテラルと`const`の参照（`const`の配列・構造体の参照は値の複製）
  - 整数（`isize`・`usize`を含む）・浮動小数（`ufloat`・`udouble`を含む）・`bool`・`char`の単項演算・二項演算・比較・論理演算（値は実行時に計算した場合と同じになる）
    - ただし配列と構造体の外のスカラの初期化子と`const`の値は、従来どおり64ビットの整数で計算し、宣言型の幅での折り返しと符号なしの演算をしない（既知の問題 #461。例: `long g = 2147483647 + 1;`は実行時の`-2147483648`ではなく`2147483648`になる）
  - 条件が定数の三項演算子（選ぶ値が配列・構造体・ポインタの場合を含む）
  - `as`による整数・浮動小数・`bool`・`char`の変換と、整数・ポインタ・文字列リテラルからポインタへの変換（値は実行時に変換した場合と同じになる）
  - 定数だけを要素・フィールドに持つ固定長配列のリテラルと構造体リテラル（省いた末尾の要素と省いたフィールドはゼロ値）
  - ジェネリック構造体（typedef経由を含む）の構造体リテラルと、その固定長配列
  - `null`と、グローバル変数全体のアドレス（`&g`）
  - 0でない要素を含む固定長配列は、配列全体の大きさがデータ領域に載る（全ての要素がゼロの配列は、ゼロで埋める領域になる）
- それ以外の初期化子は、入口の関数の本体より前に宣言順で評価する
  - 関数呼び出し・スライス・インターフェース値・ペイロード付きenum・非`const`のグローバル変数の値の参照・要素やフィールドのアドレスが該当する
  - 文字列の連結と比較、ポインタどうしの比較、ポインタから整数への変換も該当する
  - 関数名とラムダ（関数への参照）も該当する
  - 実行時のパニックになる整数の0での除算・剰余と、結果がNaNになる浮動小数の演算も該当する
  - フィールド（入れ子の構造体のフィールドを含む）にジェネリック構造体を持つ構造体の値も該当する
  - 型の異なる整数を混ぜた演算のうち、実行時の値が最適化レベルによって変わる次の式も該当する
    - `int`・`uint`を左辺、`isize`・`usize`を右辺に置いた除算・剰余・シフト
    - 次の組の演算の結果を、さらに演算する式
      - `int`・`uint`を左辺、`isize`・`usize`を右辺に置いた組
      - `long`・`isize`を左辺、`ulong`を右辺に置いた組
      - `usize`を左辺、`long`を右辺に置いた組
  - 評価は1回だけであり、`main`をプログラムから再び呼んでも再評価しない
  - 定数だけの初期化子の値は実行時の初期化子より前に揃うため、実行時の初期化子が後で宣言した変数へ書き込んだ値は上書きされない
  - 整数の値は宣言型の幅と符号へ変換してから格納する（10.3節の折り返しと同じ値になり、宣言型より広い値が後ろの変数を上書きしない）
  - 初期化子の中で読み出した、まだ評価していないグローバル変数は、定数だけの初期化子ならその値、それ以外はゼロ値である
- UEFIとベアメタルで、宣言順に評価する初期化子があるのに入口の関数が無いプログラムはコンパイルエラーになる（`the initializer of global variable 'g' must be evaluated at run time, but this target has no entry function 'main' to run it ...`）
  - ブートコードが`main`以外の関数（`kmain`など）を呼ぶカーネルでは、定数だけの初期化子にするか、入口の関数の先頭で代入する
  - 型の異なる整数を混ぜた演算は、被演算子を`as`で同じ型に揃えると定数だけの初期化子になる（例: `((1 as usize) - PAGE) / 2`）
  - 計算の途中の値に`const`で名前を付けて参照する初期化子も、定数だけの初期化子になる（例: `const usize HEAP_SIZE = PAGE * 16;`と`usize[2] g_heap = [HEAP_SIZE, PAGE];`）
    - `const`の値そのものは、桁あふれや符号なしの割り算を含むと実行時と異なる値になることがある（既知の問題 #461）

```cm
struct Console {
    ushort* buffer;
    int column;
}

int next_id() { return 100; }

int g_column = 0;
Console g_console = Console { buffer: 0xB8000 as ushort*, column: 2 };  // データ領域の初期値
int* g_column_ptr = &g_column;                                          // データ領域の初期値
int g_id = next_id();                                                   // mainの本体より前に1回だけ評価

int main() {
    println("{g_console.column} {g_id}");  // 出力: 2 100
    return 0;
}
```

## 10.20 インラインアセンブリのオペランド（v0.18.0確定）

`__asm__` の命令列に書く `${制約:名前}` と `${名前}` の名前は、通常の識別子と同じ有効範囲の規則で解決する。

- `${制約:名前}` の名前は変数名でなければならない
  - 存在しない名前と関数名はコンパイルエラーになる
  - フィールドや式（`r.a`、`arr[0]` など）は書けず、先にローカル変数へ代入してから書く
  - 制約が空の `${:x}` はコンパイルエラーになる
- `${名前}`（制約なし）には `const` か `macro` の定数だけを書け、その値を命令列へ埋め込む
- 名前空間の中では、同じ名前空間の定数と変数を修飾せずに書ける
- ラムダの中では、外側の関数の変数をレジスタやメモリのオペランドに書くと、通常の識別子と同じくキャプチャになる
  - キャプチャは値の複製なので、`=`・`+` の制約で書き込むとコンパイルエラーになる
  - 外側の関数の定数は、即値（`i`・`n` の制約）と `${名前}` に使えない（ラムダの中かグローバルで宣言した定数を使う）
  - グローバル変数は、命令列だけで使う場合はキャプチャにならず、名前で直接読み書きする
  - 本体の式でも読むグローバル変数は値キャプチャになり、オペランドもその複製を指すので、`=`・`+` の制約での書き込みは代入と同じくコンパイルエラーになる
- ジェネリック関数の中では、型引数に依存する定数（`__sizeof__(T)` の値と、それを使って計算した `const`）を即値と `${名前}` に使えない（命令列の即値は特殊化ごとの値にならないため、レジスタのオペランドで渡す）

オペランドが渡す値は次のとおりである。

- `r`・`+r` は変数の値を渡す
  - ポインタ型の変数（仮引数と `self` を含む）はポインタの値（アドレス）を渡し、指す先の値は読まない
  - プリミティブ型へのimplのメソッド（`impl long for I` など）の `self` はプリミティブ型の値なので、値を渡す（`+r` で書き込んだ値は `self` に残り、呼び出し元の変数は変わらない）
  - 関数ポインタの変数は関数のアドレスを渡す
- `m` は変数の置き場所（メモリ）を指す

戻り値の無い（`void` の）関数のうち、本体が `__asm__` だけで、命令の位置に戻り命令がある関数は、プロローグ無しの関数として出力する。

- 戻り値のある関数は、本体が `__asm__` だけで戻り命令を含んでいても通常の関数として出力するため、命令列の戻り命令はエピローグを通らずに戻る（既知の問題 #794）
- 戻り命令は、ラベルと注釈を除いた命令の位置のニーモニックだけで判定する（注釈と文の区切りはターゲットに従う）
- `baremetal-arm` では判定せず、常に通常の関数として出力する
- オペランドは、変数名が指す仮引数の引数レジスタ（呼び出し規約どおりで、仮引数の型の幅の名前）に置き換える
- 置き換え先の無いオペランドはコンパイルエラーになる
  - 仮引数ではない変数と、スタックで渡される仮引数
  - 浮動小数点数の仮引数と、構造体の仮引数とそれより後ろの仮引数
  - `r`・`g` 以外の制約（`m` など）

命令列が直書きで書き換える汎用レジスタは、オペランドの有無と名前の幅に関係なく、自動でクロバーとして扱う。

- 対象はx86_64とAArch64で、32bit ARMは対象外である
- スタックポインタと命令ポインタは除く
- AArch64ではフレームポインタ `x29` と、Apple系とWindows系が予約する `x18` も除く

条件フラグを `__asm__` が書き換えうるかどうかの扱いは、ターゲットで異なる。

- x86のターゲットでは、オペランドの有無に関係なく、`__asm__` は条件フラグ（EFLAGS）を書き換えうるものとして扱う
  - `__asm__` の前に計算した比較の結果を、`__asm__` の後の分岐やループの条件で使い回さない
- AArch64と32bit ARMでは、条件フラグ（NZCV）を `__asm__` が書き換えないものとして扱う
  - `adds` や `cmp` など、フラグを変える命令は書かない

```cm
ulong addr_of(ulong* p) {
    ulong r = 0;
    __asm__("movq ${r:p}, ${=r:r}");  // r は p の値（アドレス）になる（*p ではない）
    return r;
}

namespace hw {
    const ulong K = 5;
    ulong read_k() {
        ulong r = 0;
        __asm__("movq ${i:K}, ${=r:r}");  // K は hw::K を指す
        return r;
    }
}
```

## 識別子の予約（v0.17.1）

`__`（連続する2つのアンダースコア）を含む識別子はコンパイラ予約であり、ユーザ宣言（struct/enum/interface/typedef/関数/メソッド/変数/定数/フィールド/enumメンバ/引数/宣言子）には使用できない（構文エラー）。
予約の理由は、コンパイラ内部のマングル名（`Type__method`）・匿名型の合成名（`__anon_<宣言子>`）・SV出力の写像名（`Outer::Inner`→`Outer__Inner`）・組み込みシンボル（`__println__` 等）との衝突を構文レベルで排除するためである。

```cm
struct Box__int { int raw; }  // エラー: Identifiers containing '__' are reserved for the compiler
int x__y = 1;                 // エラー: 同上
int _helper() { ... }         // OK: 単一アンダースコアは自由
```

**例外（検査対象外）:**
- extern宣言・`use`（FFI）ブロック内の宣言は外部シンボル名（`__errno_location` 等）を写すため対象外
- `__asm__`・`__sizeof__` 等の組み込みキーワード、`#ifdef __x86_64__` 等のプリプロセッサシンボルの参照は宣言ではないため対象外
- 既存の識別子の参照（`Outer::__anon_mode::SLOW` のような合成名の参照）は可能

## 優先順位

このドキュメントの仕様が最優先。矛盾がある場合の優先順位：

1. **CANONICAL_SPEC.md**（このファイル）
2. overload_unified.md
3. impl_blocks.md
4. その他の設計ドキュメント

## 更新履歴

- 2025-12-XX: 初版作成（矛盾解決版）
- 2026-07-06: 第3節を実装準拠に全面改訂（自由関数オーバーロード未対応の明記、new/delete・const参照・自由関数operator構文の削除、実在構文への差し替え）
- 2026-08-14: 6.2節ネスト型宣言を追加（v0.17.1）
- 2026-08-14: 6.3節C/C++スタイルの単一宣言（匿名struct/enum・宣言子）を追加（v0.17.1）
- 2026-08-14: 識別子の予約（`__`を含む宣言名の禁止）を追加（v0.17.1）
- 2026-12-12: 10.5節 deferのスコープ意味論（宣言ブロック退出時のLIFO発火・未実行分岐の不発火・早期脱出時の内側から発火）を追加（v0.18.0）
- 2026-12-12: 10.6節 未初期化ローカル変数のゼロ初期化（全バックエンド共通の型別ゼロ値）を追加（v0.18.0）
- 2026-12-12: 10.7節 構造体・enumの等値比較（Eq未実装struct比較のエラー化・ペイロード付きenumの構造比較）を追加（v0.18.0）
- 2026-12-12: 10.8節 charの符号性（符号なし8bit・ゼロ拡張・符号なし比較）を追加（v0.18.0）
- 2026-12-12: 10.9節 ジェネリック呼び出しの型引数推論（構造的単一化・関数ポインタ戻り値型からの束縛・推論不能のエラー化）を追加（v0.18.0）
- 2026-12-12: 10.10節 符号付き整数除算のオーバーフロー意味論（`INT_MIN / -1`は`INT_MIN`へラップ・`%`は`0`、全バックエンド・全最適化レベルで統一）を追加（v0.18.0）
- 2026-12-14: 3.0節へ同じシグネチャの関数の重複定義とextern宣言・FFI宣言と同名のCm定義の併記のエラー化を追記（v0.18.0）
- 2026-12-14: 4.2節 インターフェースへの適合（全メソッド・全演算子の同一シグネチャでの実装、型引数を省略したジェネリックインターフェースの束縛）を追加（v0.18.0）
- 2026-12-14: 10.1節の保証対象へSVを追加し、演算幅の定義・符号なし整数型を含む右シフトの論理シフト・`bit[N]`を含むシフトの扱いを追記（v0.18.0）
- 2026-12-14: 10.4節へ文字列のfor-in（バイト系）・`first()`/`last()`の値・`trim()`の空白の集合を追記（v0.18.0）
- 2026-12-14: 10.5節へ実行待ちの`defer`が参照する変数の`move`禁止と、デストラクタの実行順・破棄の時点（集約の破棄順、代入時の旧値の破棄、一時オブジェクトの破棄）を追記（v0.18.0）
- 2026-12-14: 10.6節へ型パラメータ`T`のローカルのゼロ初期化を追記（v0.18.0）
- 2026-12-14: 10.7節へインターフェース値とそれを含む値の比較のエラー化を追記し、`string`を含むペイロードとフィールドの内容比較を明記（v0.18.0）
- 2026-12-14: 10.9節へ型パラメータの束縛の矛盾のエラー化・暗黙変換が起きる位置・型が文脈で決まる実引数の扱いを追記（v0.18.0）
- 2026-12-14: 10.11節 整数の単項マイナス・ビットNOTのオーバーフロー意味論（被演算子の型の幅での2の補数ラップ）を追加（v0.18.0）
- 2026-12-14: 10.12節 boolとの明示変換（`as bool`は`x != 0`、`bool`から数値は`0`/`1`）を追加（v0.18.0）
- 2026-12-14: 10.13節 return漏れ経路の戻り値（型ごとのゼロ値、`cm run`/`cm compile`での警告表示）を追加（v0.18.0）
- 2026-12-14: 10.14節 変数の再宣言とグローバル変数の隠蔽（同じ関数の中の再宣言のエラー化、グローバル変数と同名の宣言の警告）を追加（v0.18.0）
- 2026-12-14: 10.15節 matchのアームの評価順・ガード・網羅性を追加（v0.18.0）
- 2026-12-14: 10.16節 enumバリアントの値としての扱い（ユニットバリアントはenum型の値、ペイロード付きバリアントの裸名のエラー化）を追加（v0.18.0）
- 2026-12-14: 10.17節 enum・typedefユニオンのサイズとアライメントを追加（v0.18.0）
- 2026-12-14: 10.18節 インターフェース値のコピーと変換（`data`の共有、明示upcast、`as`によるダウンキャストのエラー化）を追加（v0.18.0）
