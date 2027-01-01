---
title: 所有権と借用
parent: Tutorials
---

[English](../../en/types/ownership.html)

# 型システム編 - 所有権と借用

**難易度:** 🔴 上級  
**所要時間:** 40分

## 📚 この章で学ぶこと

- 所有権システム (Ownership System)
- 移動セマンティクス (Move Semantics)
- 値の破棄の順序と時点 (Destruction Order)
- 借用 (Borrowing)
- 参照 (References)

---

## 所有権とは

Cm言語（v0.11.0以降）では、所有権システムにより、ガベージコレクションなしでメモリ安全性を保証します。

**所有権の4つのルール:**
1. 各値は、ある時点で1つの変数（所有者）だけが所有する
2. 所有者がスコープを抜けると、値は破棄される
3. 所有権は `move` キーワードで明示的に移動できる
4. 移動後、元の変数は使用できなくなる

---

## 移動セマンティクス (v0.11.0以降)

`move`キーワードを使用して、値の所有権を明示的に移動します。

### moveキーワードの使用

```cm
int main() {
    // プリミティブ型も移動可能
    int x = 42;
    int y = move x;  // xの所有権がyへ移動

    println("{y}");     // OK: yが値を所有
    // println("{x}");  // エラー: xは移動済みで使用不可

    // 移動後の再代入も禁止
    // x = 50;  // エラー: 移動した変数への代入不可

    return 0;
}
```

### 構造体の移動

```cm
struct Box { int value; }

int main() {
    Box a = {value: 10};
    Box b = move a;  // 明示的な移動

    println("{b.value}"); // OK: bが所有者
    // println("{a.value}"); // エラー: aは移動済み

    return 0;
}
```

### コピー vs 移動

プリミティブ型は明示的に移動しない限り、デフォルトでコピーされます：

```cm
int main() {
    // デフォルトのコピー動作
    int x = 10;
    int y = x;        // コピー（xとy両方が有効）
    println("{x} {y}"); // OK: 両方アクセス可能

    // 明示的な移動
    int a = 20;
    int b = move a;   // 移動
    println("{b}");    // OK
    // println("{a}"); // エラー: aは移動済み

    return 0;
}
```

### 型変換を伴うmove初期化（v0.18.0）

宣言した型と初期化元の型が異なる場合、`move` での初期化もコピー初期化と同じ暗黙の型変換を経ます。
インターフェース型、ユニオン型、数値型への変換がこれに当たります。

```cm
interface Counter {
    void bump();
    int get();
}

struct Tally { int n; }

impl Tally for Counter {
    void bump() { self.n += 100; }
    int get() { return self.n; }
}

int main() {
    Tally t = {n: 1};
    Counter c = move t;    // インターフェース型への変換を伴うmove
    c.bump();
    println("{c.get()}");  // 101

    int i = 7;
    double d = move i;     // 数値型への変換を伴うmove
    println("{d / 2.0}");  // 3.5

    return 0;
}
```

### デストラクタ持ち構造体の暗黙コピー診断（v0.17.2）

構造体の代入は浅いコピーのため、デストラクタ（`~self()`）を持つ構造体を値としてコピーすると、両方のインスタンスでデストラクタが実行され二重解放になります。
このパターンはコンパイラが検出して警告します（`cm check --strict` / `cm lint --strict` ではエラー）。

```cm
struct Res {
    int* p;
}

impl Res {
    ~self() { /* self.p を解放 */ }
}

struct Holder {
    Res r;
}

int main() {
    Res a;
    Res b = a;      // 警告: dtor持ち構造体の暗黙コピー（二重解放）
    Holder h;
    h.r = a;        // 警告: フィールドへの代入コピーも同様
    return 0;
}
```

所有権を渡す意図なら `move` を使います。moveは初期化・代入・returnのいずれでも使え、移動元のデストラクタは実行されなくなります：

```cm
int main() {
    Res a;
    Res b = move a;   // OK: 所有権移動（aのdtorは走らない）
    Res c;
    Holder h;
    h.r = move c;     // OK: move代入
    return 0;
}

Res make() {
    Res r;
    return move r;    // OK: 値返しはreturn moveで
}
```

コンストラクタ呼び出しやメソッドの戻り値など、コピー元が残らない一時値の代入は診断されません。
ペイロード付きenumのユニットバリアントを値として書く式（`Slot::Empty`）も、新しい値を作る式でコピー元の変数が無いため診断されません。

v0.18.0以降は、次のコピーも警告（`--strict` ではエラー）の対象です。

- デストラクタを持つ値を内包する集約（構造体、固定長配列、ペイロード付きenum）のコピー
- デストラクタを持つ値の、クロージャによる値キャプチャ

クロージャはキャプチャした値のデストラクタを実行しないため二重解放にはなりませんが、キャプチャした値は元の資源を共有する浅いコピーになります。
値の代わりにポインタ（`Res* p = &a;`）をキャプチャします。

```cm
enum Slot {
    Empty,
    Full(Res)
}

int main() {
    Holder h;
    Holder h2 = h;         // 警告: デストラクタを持つ値を内包する構造体のコピー
    Slot s = Slot::Empty;  // OK: バリアント名は新しい値を作る式で、コピー元の変数が無い
    Slot s2 = s;           // 警告: 変数からのコピー
    Res a;
    const bool*() f = () => { return a.p == null; };  // 警告: クロージャによる値キャプチャ
    return 0;
}
```

### move引数のcallee所有（v0.18.0）

デストラクタ持ちの値を `move` で値渡し引数へ渡すと、所有権は呼び出し先（callee）へ移り、呼び出し先の退出時にデストラクタが丁度1回実行されます。

```cm
struct Res { int id; }

impl Res {
    self(int id) { self.id = id; }
    ~self() { println("D{self.id}"); }
}

void consume(Res r) {
    println("consume {r.id}");
}   // ここでrのデストラクタが実行される

int main() {
    Res x(1);
    consume(move x);   // 所有権はconsumeへ移動
    println("after");  // 出力順: consume 1 → D1 → after
    return 0;
}
```

- 呼び出し先が `move param` でフィールドへ格納・返却した場合は移動先が所有者となり、二重破棄は起きません
- `move` なしでデストラクタ持ち型を引数へ渡す暗黙コピーは、let・代入・returnと同じ警告（`--strict` ではエラー）の対象です
- ジェネリック関数（`<T> void sink(T r)` など）へ `move` で渡した値も、呼び出し先の退出時に1回破棄されます
- ただし、二重破棄を避けるため、次のような場合はジェネリック関数へ `move` で渡した値は破棄されません（その値のデストラクタは実行されません）
  - 関数の本体が引数の値を使う場合（メソッド呼び出しなど）
  - 同じ型引数での呼び出しの中に、`move` を付けずに変数を渡すものがある場合

### ループ内moveの制限（v0.18.0）

ループの外で宣言した変数をループ本体内で `move` すると、2周目以降がmove済み変数の使用になるため、コンパイルエラーとして拒否されます。

```cm
int main() {
    string msg = "hello";
    while (has_next()) {
        take(move msg);  // エラー: ループ外で宣言された変数のループ内move
    }
    return 0;
}
```

ループ本体内で宣言した変数を毎周 `move` するのは、毎周新しい束縛になるため引き続き正当です。

### deferが参照する変数のmove（v0.18.0）

`defer` の本体はブロックの退出時に実行されるため、登録済みの `defer` が参照している変数は、そのブロックを抜けるまで `move` できません。

```cm
int main() {
    Res x(1);
    defer println("defer sees {x.id}");
    consume(move x);  // エラー: 登録済みのdeferが参照している変数のmove
    return 0;
}
```

`defer` を登録したブロックを抜けた後であれば `move` できます。
`defer` の詳細は[制御構文](../basics/control-flow.html)を参照してください。

---

## 値の破棄の順序と時点（v0.18.0）

デストラクタ（`~self()`）を持つ値は、所有者がスコープを抜けるときに1回だけ破棄されます。
この節の例は、次の `Res` と `make` を使います。

```cm
struct Res { int id; }

impl Res {
    self(int id) { self.id = id; }
    ~self() { println("D{self.id}"); }
    int get() { return self.id; }
}

Res make(int id) {
    Res r(id);
    return move r;
}
```

### 集約の破棄順

デストラクタを持つ値を内包する構造体、固定長配列、ペイロード付きenumを破棄すると、内包する値も1回ずつ破棄されます。

- 構造体は、フィールドを宣言の逆順に破棄します
- 構造体自身がデストラクタを持つ場合は、その本体を実行した後にフィールドを破棄します
- 固定長配列は、末尾の要素から破棄します
- ペイロード付きenumは、保持しているバリアントのペイロードだけを破棄します

```cm
struct Pair {
    Res x;
    Res y;
}

impl Pair {
    ~self() { println("Dpair"); }
}

int main() {
    Res a(1);
    Res b(2);
    Pair p = Pair{x: move a, y: move b};
    Res[2] arr = [Res{id: 3}, Res{id: 4}];
    println("body");
    return 0;
}   // 出力順: body → D4 → D3 → Dpair → D2 → D1
```

ジェネリック構造体（`Cell<Res>` など）のフィールドと動的スライス（`Res[]`）の要素は、所有者を破棄しても破棄されません。

### 代入による旧値の破棄

デストラクタを持つ値を保持する変数、フィールド、固定長配列の要素へ代入すると、右辺を評価した後、書き込む前に旧値が破棄されます。
初期化子なしで宣言した変数やフィールドはゼロ値を保持しており、ゼロ値も1つの値として破棄されます。

```cm
int main() {
    Res a(1);
    Res b(2);
    b = move a;           // 旧値（id=2）を破棄してから書き込む
    println("b={b.id}");
    Res c;                // ゼロ値（id=0）
    println("end");
    return 0;
}   // 出力順: D2 → b=1 → end → D0 → D1
```

ゼロ値に対してもデストラクタが実行されるため、デストラクタはゼロ値を受け取っても安全なように書きます。

### moveで取り出した場所とmatchの束縛

- フィールドや固定長配列の要素から `move` で値を取り出すと、取り出した場所にはゼロ値が残ります
- `match` のペイロード束縛は照合対象を参照するだけで、値を所有しません（ペイロードはアームの終わりではなく、照合対象の所有者が破棄されるときに1回だけ破棄されます）

```cm
struct Holder { Res r; }

enum Slot {
    Empty,
    Full(Res)
}

int main() {
    Res a(1);
    Holder h = Holder{r: move a};
    Res got = move h.r;        // h.r にはゼロ値が残る
    println("got {got.id}");

    Res b(2);
    Slot s = Slot::Full(move b);
    match (s) {
        Slot::Full(r) => { println("full {r.id}"); }  // r は s のペイロードを参照するだけ
        Slot::Empty => { println("empty"); }
    }
    println("after match");
    return 0;
}   // 出力順: got 1 → full 2 → after match → D2 → D1 → D0
```

### 一時オブジェクトの破棄

関数が値で返したデストラクタ持ちの構造体を、変数へ束縛せずにメソッドのレシーバやフィールドの読み出しに使ったり、式文として捨てたりすると、その一時オブジェクトは次の時点で破棄されます。

- 通常は、その文の終わり
- `if` や `while` の条件式、`switch` の判別式の中で作った一時は、分岐の前
- `return` の式の中で作った一時は、戻り値が確定した後

```cm
int from_return() {
    return make(3).get();
}

int main() {
    println("v={make(1).get()}");  // v=1 → D1
    if (make(2).get() == 2) {      // D2 → cond
        println("cond");
    }
    println("r={from_return()}");  // D3 → r=3
    return 0;
}
```

一時に対して呼んだメソッドが文字列やポインタを返す場合は、戻り値が一時の資源を指している可能性があるため、その一時は破棄されません。

### インターフェース型の変数が保持する値

デストラクタを持つ構造体の値をインターフェース型の変数へ入れると、変数が保持する値は、再代入のときとスコープを抜けるときに破棄されます。
ただし、そのインターフェース値を別の変数へコピーしたり、関数の引数へ渡したりして共有されうる場合は、二重破棄を避けるため破棄されません。

---

## 借用（アドレス取得による借用カウント）

**重要:** Cm v0.11.0では、変数のアドレスを取得（`&`演算子）すると、その変数は「借用中」として記録されます。

### 借用の仕組み

```cm
int main() {
    int x = 100;
    int* px = &x;  // &演算子でxのアドレスを取得 → xは借用中になる

    // 借用中の制限:
    // int y = move x;  // コンパイルエラー: 借用中は移動不可
    // x = 200;         // コンパイルエラー: 借用中は変更不可
    // x++;             // コンパイルエラー: 借用中は変更操作不可

    println("*px = {*px}");  // ポインタ経由でのアクセスはOK
    return 0;
}
```

### constポインタと通常のポインタ

```cm
int main() {
    // constポインタ - 参照先を変更できない
    const int value = 42;
    const int* cptr = &value;
    // *cptr = 50;  // エラー: constポインタ経由での変更は不可

    // 通常のポインタ - 参照先を変更可能
    int counter = 10;
    int* ptr = &counter;  // counterは借用中になる
    *ptr = 20;  // ポインタ経由での変更はOK（ポインタ自体はconstでない）

    // ただし、counter自体への直接操作は不可:
    // counter = 30;  // エラー: 借用中は直接変更不可
    // counter++;     // エラー: 借用中は変更操作不可

    return 0;
}
```

### 現在の制限事項

**注意:** 現在の実装では以下の制限があります：

1. **借用カウントの解放タイミング** - スコープ終了時まで借用が維持される（手動解放は未実装）
2. **複数借用** - 同一変数への複数ポインタ取得は可能だが、すべてカウントされる
3. **関数引数での借用** - 関数の引数へ渡すために取ったアドレスも借用として記録され、呼び出しが終わっても解除されない

```cm
void use_pointer(int* p) {
    *p = 100;
}

int main() {
    int x = 50;
    use_pointer(&x);  // 引数へ渡すために取ったアドレスでも、xは借用中になる
    // x = 60;        // コンパイルエラー: 呼び出しが終わっても借用は解除されない
    println("{x}");   // 100
    return 0;
}
```

---

## 借用の制限

Cmでは、借用中の変数に以下の制限があります：

1. **借用中の変数は移動できない** - ポインタが取得された変数はmove不可
2. **借用中の変数は変更できない** - ポインタで参照中の変数への代入は禁止
3. **借用中の変数は変更操作できない** - インクリメント等も禁止

---

## 次のステップ

✅ 所有権と移動を理解した  
✅ 借用（参照）の使い方がわかった  
⏭️ 次は [ライフタイム](lifetimes.html) を学びましょう

---

**前の章:** [Enum型](enums.html)  
**次の章:** [ライフタイム](lifetimes.html)

---

**最終更新:** 2026-12-13

---

<!-- nav -->
← 前: [型システム編 - 型制約](constraints.html) ｜ [目次](index.html) ｜ 次: [型システム編 - スコープと有効性](lifetimes.html) →
