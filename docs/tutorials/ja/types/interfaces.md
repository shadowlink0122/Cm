---
title: インターフェース
parent: Tutorials
---

[English](../../en/types/interfaces.html)

# 型システム編 - インターフェース

**難易度:** 🔴 上級  
**所要時間:** 30分

## 📚 この章で学ぶこと

- インターフェースの定義
- インターフェースの実装 (impl)
- 動的ディスパッチと抽象化
- private メソッドの活用

---

## インターフェースとは

インターフェースは、構造体が持つべきメソッドの「シグネチャ（名前、引数、戻り値）」だけを定義したものです。これにより、異なる構造体を同じように扱うことが可能になります。

```cm
interface Drawable {
    void draw();
}

interface Printable {
    void print();
}
```

---

## インターフェースの実装

`impl 構造体名 for インターフェース名` の形式でメソッドの実装を記述します。

```cm
struct Circle {
    int radius;
}

impl Circle for Drawable {
    void draw() {
        println("Drawing a circle with radius {self.radius}");
    }
}

struct Square {
    int side;
}

impl Square for Drawable {
    void draw() {
        println("Drawing a square with side {self.side}");
    }
}
```

### self の扱い

インターフェース内での `self` は、対象となる構造体へのポインタ（例: `*Circle`）として扱われます。したがって、`self.field` でフィールドにアクセスしたり、値を変更したりすることができます。

---

## インターフェースの使用

### メソッド呼び出し

インターフェースを実装した構造体のインスタンスに対して、そのメソッドを呼び出せます。

```cm
int main() {
    Circle c;
    c.radius = 10;
    c.draw();  // Circleのdrawが呼ばれる

    Square s;
    s.side = 5;
    s.draw();  // Squareのdrawが呼ばれる

    // 変更しない構造体はconstで宣言すべき
    // const Circle c2 = {radius: 15};  // constの場合

    return 0;
}
```

### インターフェース値

インターフェースを実装した構造体の値は、インターフェース型の変数へ代入できます（構造体へのポインタは、インターフェースへのポインタへ代入できます）。
インターフェース型を通したメソッド呼び出しは、実行時に元の構造体の実装へ振り分けられます（動的ディスパッチ）。

```cm
interface Counter {
    void inc();
    int get();
}

struct Tally {
    int n;
}

impl Tally for Counter {
    void inc() { self.n = self.n + 1; }
    int get() { return self.n; }
}

int main() {
    Tally t = Tally{n: 0};

    Counter a = t;             // 値からの変換: tを複製して包む
    Counter b = a;             // インターフェース値のコピー: aと同じデータを共有する
    a.inc();
    b.inc();
    println("{a.get()} {b.get()} {t.n}");  // 2 2 0

    Counter* p = &t;           // ポインタからの変換: tそのものを指す
    (*p).inc();
    println("{t.n}");          // 1

    Counter c = t as Counter;  // asによる明示的な変換（暗黙の変換と同じ結果）
    println("{c.get()}");      // 1
    return 0;
}
```

- 構造体の値からの変換は、値を複製してから包みます。インターフェース値を通した変更は、元の変数へ反映されません。
- 構造体へのポインタからの変換（`Counter* p = &t;`）は、元の記憶域を指します。`p`を通した変更は、元の変数へ反映されます。
- インターフェース値のコピー（`Counter b = a;`）は、内部のデータを共有します。どちらを通した変更も、両方から見えます。
- `as`による明示的な変換（`t as Counter`）も使えます（v0.18.0）。変換できるのは、そのインターフェースを実装した構造体の値とそのポインタ、および境界にそのインターフェースを持つ型パラメータの値です。
- UEFIとベアメタルではヒープが無いため、値からの変換の複製は関数の中でだけ有効です。関数の外へ持ち出す使い方（`return`・グローバル変数への格納など）はコンパイルエラーになります（[UEFIベアメタル開発チュートリアル](../compiler/native/uefi.html)の「インターフェース値の寿命」を参照）。

---

## 複数のインターフェース実装

1つの構造体に対して、複数のインターフェースを実装できます。

```cm
impl Circle for Printable {
    void print() {
        println("Circle(radius={self.radius})");
    }
}

int main() {
    Circle c;
    c.radius = 10;
    c.draw();
    c.print();
    return 0;
}
```

---

## private メソッド

同じ構造体の `impl` ブロック内でのみ使用できる補助メソッドを定義できます（C++のprivateと同様に構造体単位の可視性で、同じ構造体の別インターフェース実装からも呼び出せます）。これはインターフェースのシグネチャには含まれませんが、共通のロジックをまとめるのに便利です。

```cm
interface Calculator {
    int calculate(int x);
}

struct MyCalc {
    int base;
}

impl MyCalc for Calculator {
    // 同じ構造体の impl ブロック内でのみ呼び出し可能（外部からはエラー）
    private int helper(int n) {
        return n * 2;
    }
    
    int calculate(int x) {
        // self 経由で private メソッドを呼び出し
        return self.helper(x) + self.base;
    }
}
```

---

## よくある間違い

### ❌ シグネチャの不一致

インターフェースで定義されたメソッドと、実装するメソッドの戻り値の型・引数の個数・引数の型が異なるとコンパイルエラーになります。

```cm
interface Foo {
    void bar(int x);
}

struct S {}

impl S for Foo {
    // void bar(string s) { }
    // エラー: Method 'bar' of type 'S' does not match the signature declared in interface 'Foo': expected 'void bar(int)', found 'void bar(string)'
    void bar(int x) { }  // OK
}
```

型は完全に一致している必要があります。
`int`を返すメソッドを`long`で実装するような、暗黙に変換できる型の組み合わせも不一致として扱われます。

### ❌ 実装漏れ

インターフェースに含まれる全てのメソッドを実装する必要があります。
1つでも欠けているとコンパイルエラーになります。

```cm
interface Foo {
    void bar(int x);
    int baz();
}

struct S {}

impl S for Foo {
    void bar(int x) { }
}
// エラー: Type 'S' does not implement method 'baz' required by interface 'Foo'
```

インターフェースに無いメソッド（`private`の補助メソッドなど）を`impl`ブロックへ追加で定義するのは問題ありません。

### ❌ インターフェース値の比較

インターフェース値を`==`・`!=`・`<`などで比較すると、コンパイルエラーになります（v0.18.0）。
インターフェース値を含む値（配列、スライス、`Option`など）の`==`・`!=`も同じくエラーです。
比較が必要な場合は、インターフェースのメソッドで取り出した値どうしを比較します（`Counter`と`Tally`は「インターフェース値」の節の定義です）。

```cm
int main() {
    Tally t = Tally{n: 3};
    Counter a = t;
    Counter b = t;

    // if (a == b) { println("same"); }
    // エラー: Cannot compare values of interface type 'Counter' with '==': interface values have no built-in equality or ordering (compare values obtained through the interface's methods instead)

    if (a.get() == b.get()) {  // OK: メソッドで取り出した値どうしを比較する
        println("same count");
    }
    return 0;
}
```

### ❌ インターフェース値から元の型へ戻す

インターフェース値を`as`で元の構造体の型へ戻す変換（ダウンキャスト）は未対応で、コンパイルエラーになります。
必要な値は、インターフェースのメソッドを通して取り出します。

```cm
int main() {
    Tally t = Tally{n: 3};
    Counter k = t;

    // Tally back = k as Tally;
    // エラー: Cannot cast 'Counter' to 'Tally' with 'as': downcasting an interface value (or a pointer to one) to a concrete type, or converting it to another type, is not supported (call the interface's methods instead)

    int n = k.get();  // OK: 必要な値はメソッドで取り出す
    println("{n}");   // 3
    return 0;
}
```

---

## 練習問題

### 問題1: 面積の抽象化
`Shape` インターフェースを作成し、`area()` メソッドを定義してください。次に `Rectangle` と `Circle` 構造体にそれを実装させてください。

<details>
<summary>解答例</summary>

```cm
interface Shape {
    double area();
}

struct Rectangle {
    double w;
    double h;
}

impl Rectangle for Shape {
    double area() { return self.w * self.h; }
}

struct Circle {
    double radius;
}

impl Circle for Shape {
    double area() { return 3.14159 * self.radius * self.radius; }
}
```
</details>

---

## 次のステップ

✅ インターフェースの定義ができる  
✅ インターフェースの実装ができる  
✅ self ポインタの使い方がわかった  
⏭️ 次は [型制約](constraints.html) を学びましょう

## 関連リンク

- [構造体](structs.html) - 直接実装 (Inherent Impl)
- [型制約](constraints.html) - インターフェースを使った制約
- [ジェネリクス](generics.html) - 抽象的な型の扱い

---

**前の章:** [ジェネリクス](generics.html)  
**次の章:** [型制約](constraints.html)

---

**最終更新:** 2026-02-08

---

<!-- nav -->
← 前: [型システム編 - ジェネリクス](generics.html) ｜ [目次](index.html) ｜ 次: [型システム編 - 型制約](constraints.html) →
