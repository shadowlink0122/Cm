---
title: 演算子オーバーロード
parent: Tutorials
---

[English](../../en/advanced/operators.html)

# 高度な機能編 - 演算子オーバーロード

**難易度:** 🔴 上級  
**所要時間:** 30分

## 概要

Cm言語では `operator` キーワードを使って、構造体に対する演算子をオーバーロードできます。演算子は `impl T { operator ... }` ブロック内で直接定義します。

## サポートされる演算子

### 比較演算子

| 演算子 | シグネチャ | 説明 |
|--------|-----------|------|
| `==`, `!=` | `operator bool ==(T other)` | 等価比較（`!=`は自動導出） |
| `<`, `>`, `<=`, `>=` | `operator bool <(T other)` | 順序比較（`>`, `<=`, `>=`は自動導出） |

### 算術演算子

| 演算子 | シグネチャ | 説明 |
|--------|-----------|------|
| `+` | `operator T +(T other)` | 加算 |
| `-` | `operator T -(T other)` | 減算 |
| `*` | `operator T *(T other)` | 乗算 |
| `/` | `operator T /(T other)` | 除算 |
| `%` | `operator T %(T other)` | 剰余 |

### ビット演算子

| 演算子 | シグネチャ | 説明 |
|--------|-----------|------|
| `&` | `operator T &(T other)` | ビットAND |
| `\|` | `operator T \|(T other)` | ビットOR |
| `^` | `operator T ^(T other)` | ビットXOR |
| `<<` | `operator T <<(T other)` | 左シフト |
| `>>` | `operator T >>(T other)` | 右シフト |

> **Note:** `!=`は`==`から、`>`, `<=`, `>=`は`<`から自動導出されます。

## 基本的な使い方

演算子は `impl T { ... }` ブロック内で定義します：

```cm
struct Vec2 {
    int x;
    int y;
}

impl Vec2 {
    operator Vec2 +(Vec2 other) {
        return Vec2{x: self.x + other.x, y: self.y + other.y};
    }

    operator Vec2 -(Vec2 other) {
        return Vec2{x: self.x - other.x, y: self.y - other.y};
    }

    operator Vec2 *(Vec2 other) {
        return Vec2{x: self.x * other.x, y: self.y * other.y};
    }
}

int main() {
    Vec2 a = Vec2{x: 10, y: 20};
    Vec2 b = Vec2{x: 3, y: 7};

    Vec2 sum = a + b;   // Vec2{13, 27}
    Vec2 diff = a - b;  // Vec2{7, 13}
    Vec2 prod = a * b;  // Vec2{30, 140}
    return 0;
}
```

## 比較演算子

比較演算子は `impl T for Eq` / `impl T for Ord` で定義します：

```cm
struct Point {
    int x;
    int y;
}

impl Point for Eq {
    operator bool ==(Point other) {
        return self.x == other.x && self.y == other.y;
    }
}

impl Point for Ord {
    operator bool <(Point other) {
        if (self.x != other.x) {
            return self.x < other.x;
        }
        return self.y < other.y;
    }
}

int main() {
    Point p1 = Point{x: 1, y: 2};
    Point p2 = Point{x: 3, y: 4};

    if (p1 == p2) { println("equal"); }
    if (p1 < p2) { println("p1 < p2"); }
    return 0;
}
```

> **Note:** `Eq`/`Ord`は組み込みinterfaceのため`impl T for Eq`構文が使えます。

## インターフェース指定付きの算術・ビット演算子impl

算術・ビット演算子にも組み込みinterfaceがあり、`impl T`（inherent形）と`impl T for Add`（インターフェース指定形）のどちらでも定義できます（v0.17.0）。対応は `+`=Add・`-`=Sub・`*`=Mul・`/`=Div・`%`=Mod・`&`=BitAnd・`|`=BitOr・`^`=BitXor・`<<`=Shl・`>>`=Shr です。

```cm
impl Vec2 for Add {
    operator Vec2 +(Vec2 other) {
        return Vec2{x: self.x + other.x, y: self.y + other.y};
    }
}

impl Vec2 for Sub {
    operator Vec2 -(Vec2 other) {
        return Vec2{x: self.x - other.x, y: self.y - other.y};
    }
}
```

どちらの形でも演算子の使い方・複合代入の自動対応は同じです。
存在しないインターフェース名を指定した場合（`impl T for Nope`）はコンパイルエラーになります。
インターフェース指定形の`impl`には、そのインターフェースの演算子の定義が必要です（空の`impl Vec2 for Add {}`は`Type 'Vec2' does not implement operator '+' required by interface 'Add'`のエラーになります）。

ジェネリック関数の本体での境界付き算術（`<T: Add> T sum(T a, T b) { return a + b; }`）は、`+`を定義した構造体の値に対して使えます。
`int`などのプリミティブ型は算術・ビット演算の境界（`Add`等）を満たさないため、プリミティブ型の値では呼び出せません（`Type 'int' does not satisfy constraint 'Add' for type parameter 'T' in function 'sum'`）。
比較演算子の`<T: Ord>`と、単項演算子の`<T: Neg>`・`<T: BitNot>`（後述）は、プリミティブ型でも使えます。

## ジェネリック構造体の比較演算子impl

ジェネリック構造体にも比較演算子（`Eq`/`Ord`）を`impl S<T> for Eq`・`impl S<T> for Ord`の形で実装できます。特殊化ごとに演算子が単相化され、`>`・`<=`・`>=`は`<`の実装から自動導出されます。

```cm
struct Vec2<T> {
    T x;
    T y;
}

impl Vec2<T> for Ord {
    operator bool <(Vec2<T> other) {
        if (self.x < other.x) { return true; }
        if (self.x > other.x) { return false; }
        return self.y < other.y;
    }
}

impl Vec2<T> for Eq {
    operator bool ==(Vec2<T> other) {
        return self.x == other.x && self.y == other.y;
    }
}

int main() {
    Vec2<int> a = Vec2<int>{x: 1, y: 2};
    Vec2<int> b = Vec2<int>{x: 1, y: 3};
    println("{a < b} {a == b}");  // true false
    return 0;
}
```

算術演算子（`Add`等）のジェネリック構造体implは、本体の`self.x + other.x`（`x`が型パラメータ`T`）が現時点の型検査で数値境界を持たないため未対応です（比較演算子のみ対応）。

## 型パラメータの値への単項演算子

ジェネリック関数の本体で型パラメータの値に単項の`-`・`~`を使うには、境界`<T: Neg>`・`<T: BitNot>`を宣言します（v0.18.0）。

```cm
<T: Neg> T negate(T x) {
    return -x;
}

<T: BitNot> T invert(T x) {
    return ~x;
}

int main() {
    println("{negate(5)} {negate(2.5)}");      // -5 -2.5
    println("{invert(5)}");                    // -6

    int imin = -2147483648;
    uint five = 5;
    println("{negate(imin)}");                 // -2147483648
    println("{negate(five)} {invert(five)}");  // 4294967291 4294967290
    return 0;
}
```

- `Neg`は数値型（整数型と浮動小数点数型）、`BitNot`は整数型が満たします。
- 境界を宣言せずに使うと、コンパイルエラーになります（`type parameter 'T' uses operator '-' but no declared bound provides it (declare <T: Neg>)`）。既に別の境界がある場合は、`<T: Ord + Neg>`のように`+`で並べます。
- 境界を満たさない型の値で呼び出すと、呼び出し側でコンパイルエラーになります（`Type 'string' does not satisfy constraint 'Neg' for type parameter 'T' in function 'negate'`）。
- `Neg`・`BitNot`は境界としてだけ使える組み込みの名前です。`impl V for Neg`のように構造体へ実装することはできず、構造体はこれらの境界を満たしません。
- 整数の単項マイナスとビットNOTは、被演算子の型の幅で2の補数としてラップします。`int`の最小値の符号を反転すると同じ値に戻り、`uint`の`5`に対する`-`は`4294967291`、`~`は`4294967290`になります。

## ビット演算子

```cm
struct Bits {
    int value;
}

impl Bits {
    operator Bits &(Bits other) {
        return Bits{value: self.value & other.value};
    }

    operator Bits |(Bits other) {
        return Bits{value: self.value | other.value};
    }

    operator Bits ^(Bits other) {
        return Bits{value: self.value ^ other.value};
    }

    operator Bits <<(Bits other) {
        return Bits{value: self.value << other.value};
    }

    operator Bits >>(Bits other) {
        return Bits{value: self.value >> other.value};
    }
}
```

## 複合代入演算子

二項演算子を定義すると、対応する複合代入演算子（`+=`, `-=`, `*=`, `/=`, `%=`, `&=`, `|=`, `^=`, `<<=`, `>>=`）が自動的に使えるようになります。

```cm
int main() {
    Vec2 v = Vec2{x: 10, y: 20};
    v += Vec2{x: 5, y: 3};   // v = v + Vec2{5, 3} と同等
    v -= Vec2{x: 2, y: 1};   // v = v - Vec2{2, 1} と同等
    v *= Vec2{x: 3, y: 2};   // v = v * Vec2{3, 2} と同等
    return 0;
}
```

## with自動実装との違い

```cm
// 全フィールドの比較が自動生成される
struct Point with Eq, Ord {
    int x;
    int y;
}
```

> 📖 with自動実装の詳細は [with自動実装](with-keyword.html) を参照。

---

**前の章:** [with自動実装](with-keyword.html)  
**次の章:** [関数ポインタ](function-pointers.html)

---

**最終更新:** 2026-02-10

---

<!-- nav -->
← 前: [withキーワード（自動トレイト実装）](with-keyword.html) ｜ [目次](index.html) ｜ 次: [高度な機能編 - 関数ポインタ](function-pointers.html) →
