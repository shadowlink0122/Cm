---
title: スライス型
parent: Advanced
---

[English](../../en/advanced/slices.html)

# スライス型

**学習目標:** 動的スライス型と高階関数の使い方を学びます。
**所要時間:** 20分
**難易度:** 🟡 中級

---

## 概要

スライス型 `T[]` は可変長の配列を表し、push/pop等の変更操作と高階関数を提供します。

---

## スライスの作成

```cm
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
    return 0;
}
```

### 部分スライス

部分スライス `xs[a:b]` は、添字 `a` から `b` の手前までの要素を持つスライスを返します（固定長配列にもスライスにも使えます）。
スライスに対する部分スライスは、次の規則で全バックエンドが同じ結果を返します。

- 開始を省略すると先頭から、終端を省略すると末尾までになります
- 負の開始は末尾からの位置です
- 範囲はスライスの長さに合わせて切り詰められ、空の範囲は空スライスになります
- 添字には `int` と `long` のどちらの値も使えます

```cm
import std::io::println;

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
```

---

## 要素のアクセスと書き込み

```cm
import std::io::println;

int main() {
    int[] xs = [1, 2, 3];
    int a = xs[0];   // 読み出し
    xs[1] = 99;      // 書き込み
    println("x1={xs[1]}");
    return 0;
}
```

### 範囲外アクセスの既定挙動（v0.18.0で統一）

スライスの範囲外アクセスは全バックエンドで同じ既定挙動になります。

- 範囲外・負添字の読み出しは `0` を黙って返します
- 範囲外への書き込みは無害なno-opで、長さ・既存要素は変わりません
- 空スライスの `pop()`/`first()`/`last()` は `0` を返し、長さは変わりません
- `remove(i)`/`delete(i)` に範囲外・負の添字を渡しても何も起こりません
- 範囲外アクセスを実行時に検出したい場合は `--sanitize=bounds` でコンパイルします（全最適化レベルで有効）

構造体・ユニオン・ペイロード付きenum・固定長配列を要素とするスライスも同じ規約に従い、範囲外・負添字の読み出しは要素型のゼロ値を返します。

- 構造体要素は、全フィールドがゼロ値（数値は `0`、文字列は空）の構造体になります
- ユニオン要素とペイロード付きenum要素は、宣言の先頭の変種で、ペイロードがゼロ値の値になります
- 固定長配列要素は、要素全体を読むと（`int[2] row = cells[i];`）全要素がゼロ値の配列になります
- 範囲外の要素に続けてメンバを読んだり（`ps[i].x`）メソッドを呼んだりしても停止しません
- 範囲外の要素のフィールドへの代入（`ps[i].x = 9;`）と、範囲外の要素に対する自身を書き換えるメソッドの呼び出しは、何も起こしません
- 構造体要素の空スライスの `pop()` も、要素型のゼロ値を返します

```cm
import std::io::println;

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
```

次の2つはこの規約の対象外で、結果がバックエンドによって異なります。
`len()` で範囲を確かめてから読み出してください。

- `string` 要素のスライスの範囲外の読み出しと、空スライスの `pop()`/`first()`/`last()` で得た値（出力すると、空文字列になる場合と `0` や `null` になる場合があります）
- 固定長配列を要素とするスライスを、範囲外の添字に続けて二重の添字で読む場合（`cells[i][j]`）

---

## スライス専用メソッド

固定長配列のメソッド（[配列](../basics/arrays.html)のメソッド一覧参照）に加えて、スライスでは以下が使用できます。

| メソッド | 戻り値 | 説明 |
|---|---|---|
| `.push(v)` | `void` | 末尾に要素を追加 |
| `.pop()` | `T` | 末尾の要素を取り出して削除 |
| `.remove(i)` / `.delete(i)` | `void` | 位置iの要素を削除 |
| `.clear()` | `void` | 全要素を削除 |
| `.cap()` / `.capacity()` | `int` | 確保済み容量 |

```cm
import std::io::println;

int main() {
    int[] xs = [];
    xs.push(10);
    xs.push(20);
    xs.push(30);

    int p = xs.pop();      // 30
    xs.remove(0);          // [20]
    println("len={xs.len()} cap={xs.cap()}");
    xs.clear();            // []
    return 0;
}
```

要素型は任意です（プリミティブ・string・構造体・ユニオン型・ペイロード付きenum・固定長配列・インターフェース・ネストしたスライス `T[][]`）。
構造体・ユニオン要素は値としてコピー格納されるため、push後に元の変数を変更してもスライスの内容は変わりません。
ペイロード付きenum要素と固定長配列要素も同じく格納時点の値がコピーされ、ループの中でリテラルを `push` しても各要素は独立した値になります（全バックエンド共通）。
インターフェース値の要素は、具象値をインターフェース型へ変換する時点で具象値が複製されるため、具象型の変数を `push` した後にその変数を変更しても格納済みの要素は変わりません（インターフェース型の変数を `push` した場合は、その変数と格納済みの要素が同じ具象値を共有します）。
ネストしたスライス要素も同様に格納時点のスナップショット（データバッファごとの深コピー）として格納されるため、push後に元のスライス変数をpushや代入で変更しても格納済み要素には影響しません（逆に `rows[0].push(v)` のような格納済み要素への変更も元の変数へは波及しません）。

---

## 高階関数

`map` / `filter` / `reduce` / `find` / `findIndex` / `some` / `every` / `forEach` / `sort` / `sortBy` / `reverse` / `first` / `last` が使用できます（固定長配列と共通）。

```cm
import std::io::println;

bool is_even(int x) {
    return x % 2 == 0;
}

int main() {
    int[] nums = [1, 2, 3, 4, 5];

    int[] doubled = nums.map((int x) => { return x * 2; });    // [2, 4, 6, 8, 10]
    int[] evens = nums.filter(is_even);                        // [2, 4]
    int total = nums.reduce((int acc, int x) => { return acc + x; }, 0);  // 15
    int found = nums.find(is_even);                            // 2
    bool has_even = nums.some(is_even);                        // true
    bool all_even = nums.every(is_even);                       // false
    println("total={total} found={found}");
    return 0;
}
```

### チェーン呼び出し

高階関数は連続して呼び出せます（ラムダの引数には型注釈が必要です。`reduce` の引数順は `reduce(関数, 初期値)` です）：

```cm
int[10] numbers = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];

int total = numbers
    .filter((int x) => { return x % 2 == 0; })  // [2, 4, 6, 8, 10]
    .map((int x) => { return x * x; })          // [4, 16, 36, 64, 100]
    .reduce((int acc, int x) => { return acc + x; }, 0);
// 220
```

文字列補間内での関数引数付きメソッド呼び出し（`{xs.some(fn)}` 等）もそのまま利用できます。

### 空スライスに対する高階関数

空スライスに高階関数を呼んでも安全で、連鎖しても全バックエンドで同じ結果になります。

- `map` / `filter` は空スライスを返します（返ったスライスへは通常どおり `push` できます）
- `reduce` は初期値をそのまま返します

```cm
import std::io::println;

int main() {
    int[] empty = [];

    int[] doubled = empty.map((int x) => { return x * 2; });
    int total = empty
        .filter((int x) => { return x > 0; })
        .map((int x) => { return x * x; })
        .reduce((int acc, int x) => { return acc + x; }, 100);
    println("len={doubled.len()} total={total}");  // len=0 total=100

    doubled.push(7);  // 空の結果にも通常どおりpushできる
    println("len={doubled.len()}");                // len=1
    return 0;
}
```

---

## スライスの比較

数値や `string` を要素とするスライスどうしの `==` / `!=` は、長さと各要素の内容で比較します。
空スライスどうしは、作り方（空リテラル、高階関数の結果、`pop()` で空になったものなど）に依らず全バックエンドで等しくなります。

```cm
import std::io::println;

int main() {
    int[] a = [1, 2, 3];
    int[] b = [1, 2, 3];
    int[] c = [1, 2];
    println("{a == b} {a == c} {a != c}");  // true false true

    // 空スライスどうしは作り方に依らず等しい
    int[] lit = [];
    int[] filtered = a.filter((int x) => { return x > 10; });
    int[] popped = [1];
    popped.pop();
    println("{lit == filtered} {lit == popped}");  // true true
    return 0;
}
```

---

## 構造体のスライス

```cm
struct Person {
    string name;
    int age;
}

Person[] people = [
    Person { name: "Alice", age: 30 },
    Person { name: "Bob", age: 25 },
    Person { name: "Carol", age: 35 }
];

// 30歳以上の名前を取得
string[] names = people
    .filter((Person p) => { return p.age >= 30; })
    .map((Person p) => { return p.name; });
// ["Alice", "Carol"]
```

> バックエンド注記: スカラー要素（tiny/short/int/long/float/double とその符号なし版）の高階メソッドは全バックエンドで動作します。構造体スライスの高階メソッド（filter/map等）と `first()`/`last()` は js/ts バックエンド専用で（JS配列に対応）、native/jit/wasm ではコンパイルエラーになります（従来は無診断で誤動作していました）。native/jit の構造体スライスは基本操作（push/pop/len/添字/for-in/引数・戻り値/要素フィールド更新）に限られます。`string` 要素とポインタ要素のスライスの `first()`/`last()` は、全バックエンドで先頭・末尾の要素の値を返します。可変長の構造体データを扱うWeb開発等では `--target=ts` を使ってください。

---

## ユニオン型のスライス

ユニオン型を要素にすると、異なる型の値を1つのスライスに混在できます。
要素の実型は静的には決まらないため、取り出しは `as` で行います（誤った型での取り出しは実行時エラーで停止します）。

```cm
import std::io::println;

typedef Value = int | string;

int main() {
    Value[] vals = [];
    vals.push(42 as Value);
    vals.push("hello" as Value);

    int n = vals[0] as int;
    string s = vals[1] as string;
    println("n={n} s={s}");
    return 0;
}
```

---

## 固定長配列をスライス引数へ渡す

固定長配列は、スライス型（`T[]`）のパラメータへそのまま渡せます。渡す際に配列の内容がヒープ上のスライスへコピーされるため、呼び出し先での`push`や要素代入は呼び出し元の配列へは反映されません。

```cm
int sum(int[] xs) {
    int s = 0;
    for (int i = 0; i < xs.len(); i++) {
        s = s + xs[i];
    }
    return s;
}

int main() {
    int[3] fixed = [1, 2, 3];
    println("{sum(fixed)}");
    // 6（コピーが渡るため、sum内で変更しても fixed は変わらない）
    return 0;
}
```

## 次のステップ

- [配列](../basics/arrays.html) - 配列の基礎とメソッド一覧
- [ラムダ式](lambda.html) - 無名関数の詳細

---

**最終更新:** 2026-12-13

---

<!-- nav -->
← 前: [高度な機能編 - 文字列操作](strings.html) ｜ [目次](index.html) ｜ 次: [FFI（Foreign Function Interface）](ffi.html) →
