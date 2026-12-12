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

シフト量は左オペランドの型幅でmodを取る（`int`値 `<< 32` は `<< 0`、`long`値 `<< 65` は `<< 1` と等価）。
C言語のような未定義動作にはせず、全バックエンド（native/jit/js/wasm）・全最適化レベルで同一結果を保証する（定数畳み込みとコード生成の両方が同じマスクを適用する）。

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

## 10.4 文字列APIの添字単位（v0.17.0確定）

文字列APIは「コードポイント系」と「バイト系」の2系統に分離し、系統内で長さと添字の単位を一致させる（混用が非ASCII文字列の走査を壊すため）。

| 系統 | 長さ | 要素アクセス | 部分列・検索 |
|---|---|---|---|
| コードポイント系 | `len()`（コードポイント数） | `codepoint_at(i)`（uintスカラ・範囲外0）・`charAt(i)`/`at(i)`（char・ASCIIのみ値を返し非ASCIIコードポイントと範囲外は`'\0'`）・`chars()`（uint[]実体化） | `substring(a,b)`/`slice(a,b)`・`indexOf(t)`（いずれもコードポイント添字） |
| バイト系 | `byte_len()`（UTF-8バイト数） | `byte_at(i)`（int・生バイト0..255・範囲外0） | （バイト添字の部分列APIは未提供。バイト列が必要な場合は`std::strings::from_bytes`と組で扱う） |

`charAt`/`at`の戻り型`char`は1バイトでありASCII範囲のコードポイントのみ忠実に表現できるため、非ASCIIの値取得には`codepoint_at`を使う。生バイト走査（プロトコル解析等）は`byte_len()`+`byte_at()`を対で使う。全バックエンド（native/jit/wasm/js/ts）で同一の値を返す（jsはUTF-16内部表現だがAPI境界でUTF-8バイト/コードポイントへ変換して揃える）。

## 10.5 deferのスコープ意味論（v0.18.0確定）

`defer`は宣言されたブロックの退出時に実行される（関数末尾ではない）。
ここでのブロックとは関数本体・`if`/`else`の分岐本体・`match`のアーム・`while`/`for`の本体・単独の`{}`ブロックであり、全ての文ブロックが同一のdefer境界を持つ。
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

## 10.7 構造体・enumの等値比較（v0.18.0確定）

構造体同士の `==` / `!=` は `Eq` 実装（`with Eq`・`#[derive(Eq)]`・`impl ... for Eq`）が必須であり、未実装の構造体比較は型検査段のコンパイルエラーになる（`Cannot compare values of struct type '<型名>' with '==' / '!=': implement Eq (with Eq) for '<型名>'`）。
従来は無診断で受理され、コード生成が構造体の生バイトをC文字列として比較する壊れた結果（`P{256,1} == P{512,2}` が `true`）を黙って返していた。

ペイロード付きenum（タグ付きユニオン）同士の `==` / `!=` は言語組込みの構造比較であり、タグとペイロード領域の両方を比較する（`Opt::Some(5) == Opt::Some(6)` は `false`）。`Eq` 実装は不要。
enum値とバリアント名定数の比較（`opt == Option::Some`）は従来どおりタグのみの比較である。

`#[derive(Eq)]` / `with Eq` が合成する比較本体では、`Eq` 未実装のネスト構造体フィールドも全バイトの構造比較として扱われる（フィールド型が `Eq` を実装していればその `operator==` が使われる）。
この等値意味論は全バックエンド（native/jit/wasm/js）で一致する。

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

## 10.10 符号付き整数除算のオーバーフロー意味論（v0.18.0確定）

符号付き整数の最小値を`-1`で割る除算（`INT_MIN / -1`・`LONG_MIN / -1`等）は2の補数でラップし、商は被除数自身（`INT_MIN`）、剰余（`%`）は`0`になる。
C言語のような未定義動作にはせず、全バックエンド（native/jit/js/wasm）・全最適化レベルで同一結果を保証する（定数畳み込みとコード生成の両方が同じラップ値へ確定させる）。
最小値以外の`-1`除算は通常の符号反転（`7 / -1 == -7`・`-2147483647 / -1 == 2147483647`）であり、ゼロ除算は従来どおり実行時エラー「integer division by zero」で停止する。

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
