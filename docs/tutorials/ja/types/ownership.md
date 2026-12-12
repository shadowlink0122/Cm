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
    int mutable = 10;
    int* ptr = &mutable;  // mutableは借用中になる
    *ptr = 20;  // ポインタ経由での変更はOK（ポインタ自体はconstでない）

    // ただし、mutable自体への直接操作は不可:
    // mutable = 30;  // エラー: 借用中は直接変更不可
    // mutable++;     // エラー: 借用中は変更操作不可

    return 0;
}
```

### 現在の制限事項

**注意:** 現在の実装では以下の制限があります：

1. **借用カウントの解放タイミング** - スコープ終了時まで借用が維持される（手動解放は未実装）
2. **複数借用** - 同一変数への複数ポインタ取得は可能だが、すべてカウントされる
3. **関数引数での借用** - 関数にポインタを渡しても借用は追跡されない

```cm
void use_pointer(int* p) {
    *p = 100;
}

int main() {
    int x = 50;
    use_pointer(&x);  // 関数呼び出し時の借用は追跡されない
    x = 60;  // これは現在エラーにならない（実装上の制限）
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
