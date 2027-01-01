---
title: 制御構文
parent: Tutorials
---

[English](../../en/basics/control-flow.html)

# 基本編 - 制御構文

**難易度:** 🟢 初級  
**所要時間:** 30分

## 📚 この章で学ぶこと

- if文による条件分岐
- while/forループ
- switch文
- defer文
- break/continue

---

## if文

### 基本的なif文

```cm
int score = 85;

if (score >= 90) {
    println("Grade: A");
} else if (score >= 80) {
    println("Grade: B");
} else if (score >= 70) {
    println("Grade: C");
} else if (score >= 60) {
    println("Grade: D");
} else {
    println("Grade: F");
}
```

### 条件式

```cm
const int x = 10;  // constで不変にする

if (x > 0) {
    println("Positive");
}

if (x % 2 == 0) {
    println("Even");
}

if (x >= 5 && x <= 15) {
    println("Between 5 and 15");
}
```

### ネストしたif

```cm
const int age = 25;  // 年齢は変更しないのでconst
const bool has_license = true;  // ライセンス有無も不変

if (age >= 18) {
    if (has_license) {
        println("Can drive");
    } else {
        println("Need license");
    }
} else {
    println("Too young");
}
```

---

## 三項演算子

```cm
const int a = 10;  // constで不変
const int b = 20;  // constで不変
const int max = (a > b) ? a : b;  // 結果も不変

const int age = 25;
const string status = (age >= 20) ? "Adult" : "Minor";

// ネスト可能（ただし可読性に注意）
const int x = 5;
const int sign = (x > 0) ? 1 : (x < 0) ? -1 : 0;
```

両枝には無名構造体リテラルも書ける（宣言・代入・引数などの期待型から型名が補われる）。

```cm
struct Point { int x; int y; }

Point p = cond ? {x: 1, y: 2} : {x: 3, y: 4};
```

---

## while文

### 基本的なwhile

```cm
int i = 0;
while (i < 5) {
    println("{i}");
    i++;
}
// 出力: 0, 1, 2, 3, 4
```

### 無限ループ

```cm
int count = 0;
while (true) {
    println("{count}");
    count++;

    if (count >= 5) {
        break;  // ループを抜ける
    }
}
```

### 条件ループ

```cm

while (sum < 100) {
}

println("Sum: {sum}");
```

---

## for文

### C風のforループ

```cm
// 基本形
for (int i = 0; i < 5; i++) {
    println("{i}");
}

// 初期化式なし
int j = 0;
for (; j < 5; j++) {
    println("{j}");
}
```

初期化宣言の変数はfor文の中だけで有効です。
同じ関数の中で既に見えている変数と同じ名前は付けられません（v0.18.0からコンパイルエラー。規則の全体は[変数と型](variables.html)を参照）。

```cm
int n = 100;
for (int n = 0; n < 3; n++) {  // ❌ エラー: 変数 'n' は外側のスコープで既に宣言されています
    println("{n}");
}

for (int i = 0; i < 3; i++) {
    println("{i}");
}
for (int i = 0; i < 3; i++) {  // ✅ OK: 並んだfor文は別々のスコープ
    println("{i}");
}
int i = 100;                   // ✅ OK: for文を抜けた後
```

### 範囲ベースfor（for-in）

```cm

// 型指定あり
for (int n in arr) {
    println("{n}");
}

// 型推論
for (n in arr) {
    println("{n}");
}
```

for-inのループ変数も、既に見えている変数と同じ名前にはできません（v0.18.0からコンパイルエラー）。

反復対象の式（`in` の右側）は、ループの開始時に1回だけ評価されます（v0.18.0）。
関数呼び出しのような副作用のある式を書いても、反復のたびに評価し直されることはありません。

```cm
int calls = 0;

int[] make_slice() {
    calls++;
    int[] xs = [10, 20, 30];
    return xs;
}

int main() {
    for (x in make_slice()) {
        println("{x}");   // → 10 / 20 / 30
    }
    println("{calls}");   // → 1
    return 0;
}
```

文字列も for-in で反復できます（v0.17.0）。
`byte_len()`/`byte_at()` と同じバイト単位で、`char` を1つずつ取り出します（ASCII文字列では1文字=1反復）。
非ASCII文字はUTF-8のバイト数だけ反復し、各要素はそのバイトの値（`0`〜`255`）になります。
コードポイント単位で反復するには `s.chars()` を使います（[文字列の長さ](../stdlib/strings/length.html)を参照）。

```cm
string s = "abc";
for (char ch in s) {
    println(ch);   // → a / b / c
}

string t = "aé";         // 2文字・3バイト
for (char ch in t) {
    println(ch as int);  // → 97 / 195 / 169（バイト単位）
}
for (cp in t.chars()) {
    println(cp);         // → 97 / 233（コードポイント単位）
}
```

### 構造体配列のループ

```cm
struct Point {
    int x;
    int y;
}

int main() {
    Point[3] points;
    points[0] = Point { x: 10, y: 20 };
    points[1] = Point { x: 30, y: 40 };
    points[2] = Point { x: 50, y: 60 };

    for (p in points) {
        println("({p.x}, {p.y})");
    }

    return 0;
}
```

### 独自イテレータ（iter()プロトコル）

`iter()` メソッドを持つ構造体はfor-inで反復できます。`iter()` が返すイテレータ型は `bool has_next()` と要素型を直接返す `next()` の両方を実装する必要があります。

```cm
struct Counter { int cur; int max; }
struct CounterIter { int cur; int max; }

impl Counter {
    CounterIter iter() { return CounterIter { cur: self.cur, max: self.max }; }
}

impl CounterIter {
    bool has_next() { return self.cur < self.max; }
    int next() { self.cur = self.cur + 1; return self.cur; }
}

int main() {
    Counter c = Counter { cur: 0, max: 3 };
    for (v in c) { println("{v}"); }  // 1 2 3
    return 0;
}
```

`has_next()` や `next()` の欠如・`has_next()` のbool以外の戻り値・`Option<T>` を返す `next()` はコンパイルエラーになります（v0.17.0。従来はリンクエラーや的外れな型エラーになっていました）。`next()` は要素型を直接返し、終端判定は `has_next()` が担います。

---

## switch文

**重要:** Cmのswitch文はcase()構文を使い、自動的にbreakします。
スクルーチニ（判別式）には整数・charに加えて文字列も使えます（v0.17.0。文字列は内容比較の逐次チェーンへ脱糖され、case値は文字列リテラルのみ指定できます）。

```cm
string classify(string s) {
    switch (s) {
        case("alpha") {
            return "a";
        }
        case("beta") {
            return "b";
        }
        else {
            return "other";
        }
    }
    return "";
}
```

### 基本的なswitch

```cm
switch (day) {
    case(1) {
        println("Monday");
    }
    case(2) {
        println("Tuesday");
    }
    case(3) {
        println("Wednesday");
    }
    case(4) {
        println("Thursday");
    }
    case(5) {
        println("Friday");
    }
    case(6 | 7) {
        println("Weekend");
    }
    else {
        println("Invalid day");
    }
}
```

**構文の特徴:**
- `case(値)` - 括弧で値を囲む
- `{ }` - 各caseはブロックで囲む
- `break不要` - 自動的にbreak（フォールスルーなし）
- `else` - デフォルトケース（defaultの代わり）

### Enum値とswitch

```cm
enum Status {
    Ok = 0,
    Error = 1,
    Pending = 2
}

int main() {
    Status status = Status::Ok;
    switch (status) {
        case(Status::Ok) {
            println("Success");
        }
        case(Status::Error) {
            println("Failed");
        }
        case(Status::Pending) {
            println("Waiting");
        }
    }

    return 0;
}
```

### ORパターン（複数値）

```cm
switch (x) {
    case(1 | 2 | 3) {
        println("1, 2, or 3");
    }
    case(4 | 5) {
        println("4 or 5");
    }
    else {
        println("Other");
    }
}
```

### 範囲パターン

```cm
switch (score) {
    case(90...100) {
        println("Grade: A");
    }
    case(80...89) {
        println("Grade: B");
    }
    case(70...79) {
        println("Grade: C");
    }
    case(60...69) {
        println("Grade: D");
    }
    else {
        println("Grade: F");
    }
}
```

### 複合パターン

```cm
switch (x) {
    case(1...5 | 10 | 20...30) {
        // (1 <= x <= 5) || x == 10 || (20 <= x <= 30)
        println("Matched!");
    }
    else {
        println("Not matched");
    }
}
```

---

## break/continue

### break - ループを抜ける

```cm
// while文
int i = 0;
while (true) {
    if (i >= 5) {
        break;
    }
    println("{i}");
    i++;
}

// for文
for (int j = 0; j < 10; j++) {
    if (j == 5) {
        break;
    }
    println("{j}");
}
```

### continue - 次の繰り返しへ

```cm
// 偶数のみ出力
for (int i = 0; i < 10; i++) {
    if (i % 2 != 0) {
        continue;  // 奇数はスキップ
    }
    println("{i}");
}

// while文
int n = 0;
while (n < 10) {
    n++;
    if (n % 2 != 0) {
        continue;
    }
    println("{n}");
}
```

---

## defer文

deferは宣言されたブロックの退出時に実行される処理を登録します（関数末尾ではありません）。
ブロックとは関数本体・if/elseの分岐本体・matchのアーム・while/forの本体・単独の`{}`ブロックを指し、どのブロックでも同じ規則で動作します。
同じブロック内に複数のdeferがある場合は、登録の逆順（LIFO）で実行されます。

### 基本的な使い方

```cm
void example() {
    defer println("3rd");
    defer println("2nd");
    defer println("1st");
    println("Start");
}
// 出力: Start, 1st, 2nd, 3rd
```

### 分岐内のdefer

deferはdefer文が実行された時点で登録されるため、実行されなかった分岐内のdeferは発火しません。
実行された分岐のdeferは、その分岐ブロックの退出時に実行されます。

```cm
void branch_example(int x) {
    if (x > 0) {
        defer println("positive done");
        println("positive");
    }
    // if分岐のdeferは分岐ブロックの退出時に実行済み（x <= 0なら実行されない）
    println("end");
}
// branch_example(1) の出力: positive, positive done, end
// branch_example(-1) の出力: end
```

return・break・continueで早期脱出する場合も、脱出時点で有効な（脱出により退出する）全ブロックのdeferが内側から順に実行されます。

### リソース管理

```cm
void process_file() {
    // ファイルを開く（仮想的な例）
    println("Opening file");
    defer println("Closing file");
    
    println("Processing...");
    
    // deferはブロック退出時（ここでは関数本体の終わり）に自動実行される
}
```

### エラーハンドリング

```cm
int divide(int a, int b) {
    defer println("divide() finished");

    if (b == 0) {
        println("Error: division by zero");
        return -1;
    }

    return a / b;
}
```

### deferが参照する変数のmove（v0.18.0）

実行待ちの `defer` が参照している変数は、その `defer` を登録したブロックを抜けるまで `move` できません（コンパイルエラー）。
`defer` はブロックの退出時、つまり `move` の後に実行されるため、move済みの値を使うことになるからです。
`defer` を内側のブロックへ入れ、そのブロックを抜けてから `move` すれば受理されます（`move` については[所有権と借用](../types/ownership.html)を参照）。

```cm
struct Buf {
    int id;
}

void consume(Buf b) {
    println("consume {b.id}");
}

int main() {
    Buf a = Buf { id: 1 };
    {
        defer println("defer sees {a.id}");
        // consume(move a);  // ❌ エラー: 登録済みのdeferが参照している変数 'a' はmoveできません
        println("working");
    }
    consume(move a);  // ✅ OK: deferのブロックを抜けた後なのでmoveできる
    return 0;
}
// 出力: working, defer sees 1, consume 1
```

---

## ループのネスト

### 2重ループ

```cm
// 九九の表
for (int i = 1; i <= 9; i++) {
    for (int j = 1; j <= 9; j++) {
        print("{i * j} ");  // print() は改行なしで出力する
    }
    println("");
}
```

### breakでネストを抜ける

```cm
bool found = false;
for (int i = 0; i < 10 && !found; i++) {
    for (int j = 0; j < 10; j++) {
        if (i * j == 42) {
            println("Found: {i}*{j} = 42");
            found = true;
            break;  // 内側のループを抜ける
        }
    }
}
```

---

## よくある間違い

### ❌ breakを使おうとする

**Cmではbreak不要です！**

```cm
switch (x) {
    case(1) {
        println("One");
        // breakは不要！自動的に次のcaseに進まない
    }
    case(2) {
        println("Two");
    }
}
// 出力: "One"のみ
```

### ❌ C++風の構文を使う

```cm
// 間違い: C++風の構文
switch (x) {
    case 1:  // エラー: case()を使う必要がある
        println("One");
        break;
}

// 正しい: Cm構文
switch (x) {
    case(1) {
        println("One");
    }
}
```

### ❌ default を使う

```cm
// 間違い
switch (x) {
    case(1) { println("One"); }
    default:  // エラー: elseを使う
        println("Other");
}

// 正しい
switch (x) {
    case(1) { println("One"); }
    else {
        println("Other");
    }
}
```

### ❌ 無限ループ

```cm
// ループ条件が常にtrue
while (i < 10) {
    println("{i}");
    // i++を忘れている！
}
```

### ❌ セミコロンの位置

```cm
while (i < 5);  // セミコロンがある！
{
    println("{i}");
}
// 無限ループになる
```

---

## 練習問題

### 問題1: FizzBuzz
1から100までの数について、3の倍数なら"Fizz"、5の倍数なら"Buzz"、両方の倍数なら"FizzBuzz"、それ以外は数値を出力してください。

<details>
<summary>解答例</summary>

```cm
int main() {
    for (int i = 1; i <= 100; i++) {
        if (i % 15 == 0) {
            println("FizzBuzz");
        } else if (i % 3 == 0) {
            println("Fizz");
        } else if (i % 5 == 0) {
            println("Buzz");
        } else {
            println("{i}");
        }
    }
    return 0;
}
```
</details>

### 問題2: 階乗計算
整数nの階乗を計算する関数を実装してください。

<details>
<summary>解答例</summary>

```cm
int factorial(int n) {
    int result = 1;
    for (int i = 1; i <= n; i++) {
        result *= i;
    }
    return result;
}

int main() {
    println("5! = {factorial(5)}");   // 120
    println("10! = {factorial(10)}"); // 3628800
    return 0;
}
```
</details>

### 問題3: 素数判定
与えられた数が素数かどうか判定してください。

<details>
<summary>解答例</summary>

```cm
bool is_prime(int n) {
    if (n < 2) {
        return false;
    }
    for (int i = 2; i * i <= n; i++) {
        if (n % i == 0) {
            return false;
        }
    }
    return true;
}

int main() {
    for (int i = 2; i <= 20; i++) {
        if (is_prime(i)) {
            println("{i} is prime");
        }
    }
    return 0;
}
```
</details>

---

## 次のステップ

✅ if文で条件分岐ができる  
✅ while/forでループが書ける  
✅ switchで多分岐ができる  
✅ defer文でリソース管理ができる  
⏭️ 次は [関数](functions.html) を学びましょう

## 関連リンク

- [match式](../advanced/match.html) - 高度なパターンマッチング
- [演算子](operators.html) - 条件式で使う演算子

---

**前の章:** [演算子](operators.html)  
**次の章:** [関数](functions.html)

---

**最終更新:** 2026-02-08

---

<!-- nav -->
← 前: [基本編 - 演算子](operators.html) ｜ [目次](index.html) ｜ 次: [基本編 - 関数](functions.html) →
