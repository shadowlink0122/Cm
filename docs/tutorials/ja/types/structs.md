---
title: 構造体
parent: Tutorials
---

[English](../../en/types/structs.html)

# 型システム編 - 構造体

**難易度:** 🟡 中級  
**所要時間:** 30分

## 📚 この章で学ぶこと

- 構造体の定義と使い方
- フィールドアクセス
- コンストラクタの実装
- ネストした構造体
- 構造体配列

---

## 構造体の定義

### 基本的な定義

```cm
struct Point {
    int x;
    int y;
}

struct Rectangle {
    int width;
    int height;
    string color;
}

struct Person {
    string name;
    int age;
    double height;
}
```

### 型のサイズ

構造体のサイズは、全フィールドのサイズの合計です。

```cm
struct Point {
    int x;    // 4 bytes
    int y;    // 4 bytes
}
// 合計: 8 bytes
```

---

## 構造体の初期化

### フィールド初期化

```cm
Point p1;
p1.x = 10;
p1.y = 20;

println("Point: ({p1.x}, {p1.y})");
```

### デフォルト値

```cm
struct Config {
    int timeout;
    bool debug;
}

int main() {
    Config cfg;
    // 初期化子なしの宣言では、各フィールドは型ごとのゼロ値（0、falseなど）になる
    cfg.timeout = 30;
    cfg.debug = false;
    return 0;
}
```

### 構造体リテラル（名前付き初期化）

`フィールド名: 値` を波括弧の中に並べると、宣言と同時にフィールドを初期化できます。
型名を書く形（`Point{x: 1, y: 2}`）と、型名を省略する形（`{x: 1, y: 2}`）があります。

```cm
struct Point {
    int x;
    int y;
}

struct Line {
    Point start;
    Point end;
}

int sum(Point p) {
    return p.x + p.y;
}

int main() {
    Point a = Point{x: 1, y: 2};  // 型名を書いたリテラル
    Point b = {x: 3, y: 4};       // 型名を省略（宣言した型から決まる）
    auto c = Point{y: 6, x: 5};   // フィールドの順序は自由

    // 入れ子のリテラル
    Line l = Line{start: {x: 0, y: 0}, end: {x: 10, y: 20}};

    println("{a.x} {a.y}");          // 1 2
    println("{b.x} {b.y}");          // 3 4
    println("{c.x} {c.y}");          // 5 6
    println("{l.end.x} {l.end.y}");  // 10 20
    println("{sum({x: 1, y: 2})}");  // 3（関数の引数にも書ける）
    return 0;
}
```

型名を省略したリテラルは、変数の宣言型、関数の引数、`return`、代入のように、構造体の型が決まる位置で使えます。

次の書き方はコンパイルエラーになります（v0.18.0）。

- 定義に無いフィールド名（`Point{x: 1, z: 2}`）は `Unknown field 'z' in struct 'Point'` になります。
- 同じフィールドの重複指定（`Point{x: 1, x: 2, y: 3}`）は `Field 'x' is specified more than once in the literal of struct 'Point'` になります。
- 型を決められない無名リテラル（`auto p = {x: 1, y: 2};`）は `Cannot infer the struct type of an anonymous struct literal (write the type name as in 'Name{...}', or declare the type of the variable)` になります。
  - メソッド呼び出しの引数に書いた無名リテラル（`acc.sum({x: 1, y: 2})`）も、引数へ型が伝わらないため同じエラーになります。
  - メソッドの引数には `acc.sum(Point{x: 1, y: 2})` のように型名を書いてください。
- フィールド名を書かない位置指定の初期化（`Point{1, 2}`）は `Expected field name in struct literal (named initialization required)` の構文エラーになります。

---

## コンストラクタ

### デフォルトコンストラクタ

```cm
struct Point {
    int x;
    int y;
}

impl Point {
    self() {
        self.x = 0;
        self.y = 0;
    }
}

int main() {
    Point origin;  // (0, 0)で初期化
    println("({origin.x}, {origin.y})");
    return 0;
}
```

### 引数付きコンストラクタ

```cm
impl Point {
    overload self(int x, int y) {
        self.x = x;
        self.y = y;
    }
}

int main() {
    Point p1;           // デフォルト: (0, 0)
    Point p2(10, 20);   // 引数付き: (10, 20)
    return 0;
}
```

### 複数のコンストラクタ

```cm
struct Rectangle {
    int width;
    int height;
}

impl Rectangle {
    // デフォルト: 1x1
    self() {
        self.width = 1;
        self.height = 1;
    }
    
    // 正方形
    overload self(int size) {
        self.width = size;
        self.height = size;
    }
    
    // 長方形
    overload self(int w, int h) {
        self.width = w;
        self.height = h;
    }
}

int main() {
    Rectangle r1;        // 1x1
    Rectangle r2(5);     // 5x5
    Rectangle r3(3, 4);  // 3x4
    return 0;
}
```

複数のコンストラクタは引数の数で区別します。
引数の数が同じで型だけが違うコンストラクタ（`overload self(long n)` と `overload self(string s)` の併記等）はまだ書けません（#422）。
LLVMでコードを生成する出力先（`jit`、`native`、`wasm`、`baremetal-*`、`uefi`）では `functions named 'Value__ctor_1' have different parameter or return types: ...` のエラーでコンパイルが止まり、`js` では誤った値になるか実行時に失敗します。
型ごとに値を作り分けたい場合は、別の名前の静的メソッドを使います。

```cm
struct Value {
    long number;
    string text;
}

impl Value {
    self() {
        self.number = 0;
        self.text = "";
    }

    overload self(long n) {
        self.number = n;
        self.text = "";
    }

    // overload self(string s) { ... }  // 引数の数が self(long n) と同じため書けない

    // 型ごとに別の名前の静的メソッドで値を作る
    static Value from_text(string s) {
        return Value{number: 0, text: s};
    }
}

int main() {
    Value a(5);
    Value b = Value::from_text("hello");
    println("{a.number} {b.text}");  // 5 hello
    return 0;
}
```

---

## メソッドの実装

### 直接実装 (Inherent Impl)

インターフェースを使わずに、構造体に直接メソッドを定義できます。`self` は構造体へのポインタとして扱われるため、フィールドの値を変更できます。

```cm
struct Point {
    int x;
    int y;
}

impl Point {
    // コンストラクタ
    self(int x, int y) {
        self.x = x;
        self.y = y;
    }

    // メソッド（selfは自動的に *Point 型になる）
    void translate(int dx, int dy) {
        // self.x は (*self).x と同等（自動デリファレンス）
        self.x += dx;
        self.y += dy;
    }

    void print() {
        println("Point({self.x}, {self.y})");
    }
}

int main() {
    Point p(10, 20);
    p.print();      // Point(10, 20)
    
    p.translate(5, 5);   // 状態を変更
    p.print();      // Point(15, 25)
    
    return 0;
}
```

### インターフェース実装

特定の振る舞いを共有したい場合は、インターフェースを使用します。

```cm
interface Printable {
    void print();
}

impl Point for Printable {
    void print() {
        println("Point({self.x}, {self.y})");
    }
}
```

---

## ネストした構造体

### 構造体フィールド

```cm
struct Point {
    int x;
    int y;
}

struct Line {
    Point start;
    Point end;
}

int main() {
    Line line;
    line.start.x = 0;
    line.start.y = 0;
    line.end.x = 100;
    line.end.y = 100;
    
    println("Line from ({line.start.x}, {line.start.y}) to ({line.end.x}, {line.end.y})");
    
    return 0;
}
```

### ネストした初期化

```cm
struct Point {
    int x;
    int y;
}

struct Circle {
    Point center;
    double radius;
}

int main() {
    Circle c;
    c.center.x = 50;
    c.center.y = 50;
    c.radius = 10.0;
    
    return 0;
}
```

### ネスト型宣言（struct内struct・struct内enum）

構造体の本体の中に別のstruct/enum型を宣言できます。
ネスト型は外側の型の名前空間に属する独立した型で、外側からは `Outer::Inner` という修飾パスで参照します。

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

int main() {
    Outer o;
    o.inner.mem = 42;            // メンバチェーンでアクセス
    o.mode = Outer::Mode::FAST;  // ネストenum値は修飾チェーンで参照

    Outer::Inner i;              // 外側からは修飾パスで型を利用
    i.mem = 99;
    return 0;
}
```

ネストの深さは任意で、`Outer::Mid::Inner` のように多段の修飾パスで参照できます。
`impl Outer::Inner { ... }` でネスト型にメソッドを定義することもできます。

### C/C++スタイルの単一宣言（宣言子）

C/C++と同様に、型定義と同時に変数やフィールドを宣言できます。
匿名struct/enumは宣言子が必須です。

```cm
// トップレベル: 宣言子はゼロ初期化のグローバル変数になる
struct {
    struct {
        int mem;
    } str;
} STR;

// struct本体内: 宣言子はフィールドになる（カンマ区切りで複数可）
struct Outer {
    struct Inner {
        int mem;
    } a, b;
    enum { FAST, SLOW } mode;
};

int main() {
    STR.str.mem = 42;   // 匿名ネストもチェーンでアクセスできる
    println(STR.str.mem);

    Outer o;
    o.a.mem = 1;
    o.b.mem = 2;
    return 0;
}
```

**制限事項:**

- ジェネリックstruct/enumの本体にはネスト型を宣言できません
- ネスト型宣言自身にジェネリックパラメータは付けられず、ジェネリック型宣言に宣言子は付けられません
- 宣言子への初期化子（`struct X {} g = ...;`）は未対応です（別文 `X g = ...;` で書きます）

---

## 構造体配列

```cm
struct Point {
    int x;
    int y;
}

int main() {
    Point[3] points;
    
    points[0].x = 0;
    points[0].y = 0;
    
    points[1].x = 10;
    points[1].y = 20;
    
    points[2].x = 30;
    points[2].y = 40;
    
    // 配列のループ
    for (int i = 0; i < 3; i++) {
        println("Point[{i}]: ({points[i].x}, {points[i].y})");
    }
    
    return 0;
}
```

---

## 構造体のコピー

### コピーの意味論（v0.18.0で統一）

構造体の素のコピー（`Bag b = a;`）は浅いコピーで、スライスフィールドはヘッダ共有（元とコピーが同じデータを見る）になります。
独立した複製が欲しい場合は `#[derive(Clone)]` の `clone()` を使います（スライスフィールドは1段複製され、clone先への変更は元へ波及しません）。
どちらの意味論も全バックエンドで同一です。

### 値渡し

```cm
void modify(Point p) {
    p.x = 100;  // ローカルコピーを変更
}

int main() {
    Point p1(10, 20);
    modify(p1);
    println("{p1.x}");  // 10（変更されない）
    return 0;
}
```

### ポインタ渡し

```cm
void modify(Point* p) {
    (*p).x = 100;  // 元のオブジェクトを変更
}

int main() {
    Point p1(10, 20);
    modify(&p1);
    println("{p1.x}");  // 100（変更される）
    return 0;
}
```

---

## よくある間違い

### ❌ フィールド名の誤り

```cm
struct Point {
    int x;
    int y;
}

Point p;
// p.z = 10;  // エラー: フィールドzは存在しない
```

### ❌ 未初期化フィールドの使用

```cm
Point p;
// println("{p.x}");  // 警告: 未初期化の可能性
```

### ❌ 構造体の直接比較

構造体同士の `==` / `!=` は `Eq` の実装が必須です。未実装のままの比較はコンパイルエラーになります（v0.18.0で診断を厳格化）。

```cm
Point p1(10, 20);
Point p2(10, 20);
// if (p1 == p2) { }  // エラー: implement Eq (with Eq) for 'Point'
// 解決策: struct Point with Eq { ... } / #[derive(Eq)] / operator==を実装
```

---

## 練習問題

### 問題1: 円の構造体
円を表す構造体を作成し、面積を計算するメソッドを実装してください。

<details>
<summary>解答例</summary>

```cm
struct Circle {
    double x;
    double y;
    double radius;
}

interface Shape {
    double area();
}

impl Circle for Shape {
    double area() {
        const double PI = 3.14159;
        return PI * self.radius * self.radius;
    }
}

int main() {
    Circle c;
    c.x = 0.0;
    c.y = 0.0;
    c.radius = 5.0;
    
    println("Area: {c.area():.2}");
    return 0;
}
```
</details>

---

## 次のステップ

✅ 構造体の定義と初期化ができる  
✅ コンストラクタが実装できる  
✅ ネストした構造体が使える  
⏭️ 次は [Enum型](enums.html) を学びましょう

## 関連リンク

- [インターフェース](interfaces.html) - メソッド定義
- [ジェネリクス](generics.html) - ジェネリック構造体
- [with自動実装](../advanced/with-keyword.html) - 自動トレイト実装

---

**前の章:** [関数](../basics/functions.html)  
**次の章:** [Enum型](enums.html)

---

**最終更新:** 2026-12-13

---

<!-- nav -->
← 前: [型システム編](index.html) ｜ [目次](index.html) ｜ 次: [型システム編 - Enum型](enums.html) →
