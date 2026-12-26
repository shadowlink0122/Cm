---
title: ジェネリクス
parent: Tutorials
---

[English](../../en/types/generics.html)

# 型システム編 - ジェネリクス

**難易度:** 🔴 上級  
**所要時間:** 35分

## ジェネリック関数

```cm
<T> T identity(T value) {
    return value;
}

int main() {
    const int i = identity(42);  // 結果は不変
    const double d = identity(3.14);
    const string s = identity("Hello");
    return 0;
}
```

## 型推論

```cm
<T> T max(T a, T b) {
    return a > b ? a : b;
}

int main() {
    const int i = max(10, 20);  // 結果は不変
    const double d = max(3.14, 2.71);
    return 0;
}
```

## ジェネリック構造体

```cm
struct Box<T> {
    T value;
}

int main() {
    Box<int> int_box;
    int_box.value = 42;
    
    Box<string> str_box;
    str_box.value = "Hello";
    
    return 0;
}
```

## 複数の型パラメータ

```cm
struct Pair<T, U> {
    T first;
    U second;
}

<T, U> Pair<T, U> make_pair(T first, U second) {
    Pair<T, U> p;
    p.first = first;
    p.second = second;
    return p;
}

int main() {
    const Pair<int, string> p = make_pair(1, "one");  // 結果は不変
    return 0;
}
```

## ポインタ・配列引数からの型推論

型パラメータが引数のポインタ（`T*`）・配列（`T[]`）の内側に現れる場合も、実引数の対応する部分型から`T`が推論されます。

```cm
<T> void swap(T* a, T* b) {
    T tmp = *a;
    *a = *b;
    *b = tmp;
}

<T> T first(T[] xs) {
    return xs[0];
}

int main() {
    int a = 1;
    int b = 2;
    swap(&a, &b);           // T=int（&a・&bのint*からintを推論）
    println("{a} {b}");     // 2 1

    int[] xs = [10, 20, 30];
    println("{first(xs)}"); // 10
    return 0;
}
```

## 関数ポインタ引数のシグネチャからの型推論

型パラメータが関数ポインタ引数のシグネチャ（戻り値型・引数型）に現れる場合も、渡したラムダや名前付き関数のシグネチャから推論されます（v0.18.0）。

```cm
import std::io::println;

<T, U> U[] mapv(T[] xs, U*(T) f) {
    U[] out = [];
    for (int i = 0; i < xs.len(); i++) {
        out.push(f(xs[i]));
    }
    return out;
}

int main() {
    int[] xs = [1, 2, 3];
    double[] ds = mapv(xs, (int x) => x * 0.5);  // T=int、U=double（ラムダの戻り値型から推論）
    println("{ds[0]} {ds[1]} {ds[2]}");          // 0.5 1 1.5
    return 0;
}
```

明示型引数（`mapv<int, double>(xs, f)`）は推論より優先されます。引数位置に現れる型パラメータが推論できない呼び出し（例: 関数ポインタ引数に`null`を渡す）はコンパイルエラーになります（`Cannot infer type parameter 'U' in call to generic function 'mapv'`）。

## 型パラメータの束縛と実引数の変換

1つの型パラメータは、1回の呼び出しの中で1つの型に束縛されます。
同じ型パラメータへ互いに変換できない型の実引数を渡すと、コンパイルエラーになります（v0.18.0）。

```cm
<T> T second(T a, T b) {
    return b;
}

<T> void copy_to(T* dst, T* src) {
    *dst = *src;
}

struct Point { int x; int y; }

int main() {
    double half = 0.5;
    int n = 7;
    double d = second(half, n);         // T=double（nはdoubleへ変換される）
    println("{d}");                     // 7

    long big = 3000000000;
    long m = second(1, big);            // T=long（リテラルの1ではなく変数bigの型で決まる）
    println("{m}");                     // 3000000000

    Point p = Point{x: 9, y: 9};
    Point q = second(p, {x: 1, y: 2});  // 無名の構造体リテラルはT=Pointを期待型として推論される
    println("{q.x} {q.y}");             // 1 2

    // int x = second(1, "two");
    // エラー: Conflicting types for type parameter 'T' in call to generic function 'second': 'int' from argument 1, but 'string' from argument 2

    // int a = 1;
    // long b = 2;
    // copy_to(&a, &b);
    // エラー: Conflicting types for type parameter 'T' in call to generic function 'copy_to': 'int' from argument 1, but 'long' from argument 2
    return 0;
}
```

- 暗黙の型変換が行われるのは、仮引数の型が型パラメータそのもの（`T a`）である位置だけです。変換の規則は通常の関数の引数と同じで、`double`から`int`のような縮小変換は警告になります（`--strict`ではエラー）。
- `T*`・`T[]`・`Box<T>`・関数ポインタのシグネチャのように、型パラメータが型の内側に現れる位置では値を変換できないため、型が一致している必要があります。
- 数値リテラルと`null`は、他の実引数で束縛が決まらない場合だけ束縛の元になります。
- 無名の構造体リテラル（`{x: 1, y: 2}`）と、`T[]`の位置に渡したリテラルだけの配列リテラル（`[1, 2]`）は、他の実引数で決まった束縛を期待型として推論されます。
- 明示型引数と実引数が食い違う場合も同じくエラーになります（`second<int>(1, "two")`は`Conflicting types for type parameter 'T' in call to generic function 'second': explicitly specified as 'int', but 'string' from argument 2`）。

## ジェネリックコレクションのRAII

ジェネリックコレクション（`Vector<T>`など）は、`self()`コンストラクタと`~self()`デストラクタを持ちます。

```cm
import std::collections::vector::*;

struct TrackedObject {
    int id;
}

impl TrackedObject {
    ~self() {
        println("~TrackedObject({self.id})");
    }
}

int main() {
    {
        Vector<TrackedObject> objects();  // コンストラクタ呼び出し
        objects.push(TrackedObject { id: 100 });
        objects.push(TrackedObject { id: 200 });
        // スコープ終了時:
        // 1. ~Vector()が呼ばれる
        // 2. 各要素の~TrackedObject()が呼ばれる
    }
    return 0;
}
```

**出力:**
```
~TrackedObject(100)
~TrackedObject(200)
```

初期化子なしの宣言（`Vector<int> v;`）でも、引数なしコンストラクタ`self()`が暗黙に呼ばれます（v0.18.0）。
括弧形（`Vector<int> v();`）と同じ結果になります。

```cm
import std::collections::vector::*;

int main() {
    Vector<int> v;    // 引数なしコンストラクタが暗黙に呼ばれる
    v.push(10);
    v.push(20);

    Vector<int> w();  // 括弧形でも同じ結果
    w.push(10);
    w.push(20);

    println("{v.len()} {w.len()}");  // 2 2
    return 0;
}
```

---

**前の章:** [typedef](typedef.html)  
**次の章:** [インターフェース](interfaces.html)

---

**最終更新:** 2026-12-13

---

<!-- nav -->
← 前: [型システム編 - typedef型エイリアス](typedef.html) ｜ [目次](index.html) ｜ 次: [型システム編 - インターフェース](interfaces.html) →

## ジェネリック構造体のリテラル構築

宣言型から型引数が推論されるため、リテラルの型名には型引数を書かずに構築できます（v0.17.0）。

```cm
struct Box<T> { T v; }
struct Pair<A, B> { A first; B second; }

Box<int> b = Box{v: 7};                            // 裸名リテラル（推論）
Pair<int, string> p = {first: 7, second: "seven"}; // 無名リテラル（推論）

Box<int> b2 = Box<int>{v: 7};                       // 明示型引数付きリテラル
```

明示型引数付きリテラル（`Box<int>{v: 7}`）も書けます（v0.17.0）。実際の型引数はフィールド値からの推論で決まります。フィールド個別代入（`Box<int> b; b.v = 7;`）も従来どおり使えます。

## ネストした特殊化を型引数に持つ構造体

ジェネリック特殊化を別のジェネリックの型引数として渡せます。内側リテラルの型も宣言型から推論されます。

```cm
struct Box<T> { T v; }
struct Pair<A, B> { A first; B second; }

Pair<Box<int>, Box<string>> nested = Pair { first: Box { v: 42 }, second: Box { v: "deep" } };
println("{nested.first.v} {nested.second.v}");  // 42 deep

Box<Pair<int, string>> outer = Box { v: Pair { first: 5, second: "inner" } };
println("{outer.v.first} {outer.v.second}");    // 5 inner
```

式の中でもネストした型引数の終端 `>>` をそのまま書けます（v0.18.0。従来は `Box<Box<int> >` のような空白が必要でした）。
型名を明示した構造体リテラル・静的メソッド呼び出し・ジェネリック関数呼び出しの全てで有効です。

```cm
Box<Box<int>> bb = Box<Box<int>>{v: Box<int>{v: 7}};  // OK: 空白なしの>>
Box<Box<int>> made = Box<Box<int>>::new(Box<int>{v: 7});  // OK: 静的メソッドのネスト型引数置換も正しく解決される
```

ジェネリック関数の本体でも、`Box<Box<T>>::new(...)`のように型パラメータを含むネストした静的メソッド呼び出しを書けます（v0.18.0）。

```cm
struct Box<T> { T v; }

impl<T> Box<T> {
    static Box<T> new(T v) { return Box<T>{v: v}; }
}

<T> Box<Box<T>> wrap_twice(T x) {
    Box<T> inner = Box<T>::new(x);
    return Box<Box<T>>::new(inner);  // 型パラメータを含むネストした静的メソッド呼び出し
}

int main() {
    Box<Box<int>> bi = wrap_twice(42);
    Box<Box<string>> bs = wrap_twice("deep");
    println("{bi.v.v} {bs.v.v}");  // 42 deep
    return 0;
}
```
