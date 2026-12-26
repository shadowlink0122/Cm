---
title: FFI
parent: Advanced
---

[English](../../en/advanced/ffi.html)

# FFI（Foreign Function Interface）

**学習目標:** CライブラリやOS APIをCm言語から呼び出す方法を学びます。  
**所要時間:** 25分  
**難易度:** 🔴 上級

---

## 概要

FFI（Foreign Function Interface）を使うと、CライブラリやOS APIをCm言語から直接呼び出せます。

---

## use宣言

### libcの使用

```cm
use libc {
    void* malloc(int size);
    void free(void* ptr);
    void* memcpy(void* dst, void* src, int n);
    void* memset(void* ptr, int value, int n);
}

int main() {
    // malloc で 1024 バイト確保
    void* ptr = malloc(1024);

    if (ptr != null) {
        // メモリを 0 で初期化
        memset(ptr, 0, 1024);

        // 使い終わったら解放
        free(ptr);
    }

    return 0;
}
```

### 可変長引数の関数

Cのプロトタイプに `...` がある関数（`open`、`printf` など）は、Cmの宣言でも固定引数の後ろに `...` を書きます。

```cm
use libc {
    int open(string path, int flags, ...);
    long write(int fd, string buf, long count);
    int close(int fd);
}

int main() {
    // O_WRONLY | O_CREAT | O_TRUNC（macOSでは 0x601、Linuxでは 0x241）
    const int fd = open("out.txt", 0x601, 0x1A4);   // 0x1A4 = 0644（rw-r--r--）
    if (fd < 0) {
        return 1;
    }
    write(fd, "hello\n", 6);
    close(fd);
    return 0;
}
```

- `...` を付けずに固定引数で宣言すると、arm64のmacOSでは可変長部分の実引数が関数へ正しく渡らず、不定な値として読まれます。
- 例えば `int dprintf(int fd, string format, int value);` と宣言して `dprintf(1, "value=%d\n", 42)` を呼ぶと、`42` ではなく不定な値が表示されます。
- `...` は `use` ブロックの宣言だけで書けます（`extern "C"` の宣言に書くと構文エラーになります）。
- `open` はコンパイラがCのプロトタイプどおり可変長引数の関数として扱うため、宣言の書き方によらず `mode` が正しく渡ります（v0.18.0以降）。

---

## std::memモジュール

安全なメモリ操作用のラッパー：

```cm
import std::mem::{alloc, dealloc};

int main() {
    // アロケータ経由でメモリ確保（int 10個分）
    int* arr = alloc(10 * sizeof(int));

    // 使用
    for (int i = 0; i < 10; i++) {
        arr[i] = i * i;
    }

    // 解放
    dealloc(arr);

    return 0;
}
```

---

## カスタム外部関数

### 宣言

```cm
// C関数の宣言
extern "C" {
    double sin(double x);
    double cos(double x);
}

int main() {
    double angle = 3.14159 / 4.0;
    println("sin(pi/4) = {sin(angle)}");
    return 0;
}
```

### 外部関数と同名の関数は定義できない

外部関数（`extern "C"` の宣言と `use` ブロックの宣言）と同じ名前で、本体を持つCm関数を定義するとコンパイルエラーになります（v0.18.0以降。従来は診断が出ず、どちらが呼ばれるかがバックエンドや最適化レベルで変わっていました）。

```cm
extern "C" {
    double sin(double x);
}

// コンパイルエラー: 外部関数と同名の関数は定義できない
double sin(double x) {
    return 1.25;
}
```

```
error: function 'sin' is defined with a body but is also declared as an external function (extern or FFI use block, possibly in an imported module); an external function cannot be redefined, so rename the Cm function
```

- 宣言と定義のどちらを先に書いても、同じエラーになります。
- Cm側の関数を `my_sin` のような別の名前に変えると解決します。
- 同じ外部関数を複数回宣言するだけなら、エラーになりません。

### intより狭い整数の受け渡し

intより狭い整数（`tiny`、`short`、`utiny`、`ushort`、`char`、`bool`）を `extern "C"` の関数と受け渡すときは、Cの側を同じ幅と符号の型で宣言します。

| Cmの型 | Cの型 |
|---|---|
| `tiny` | `signed char`（`int8_t`） |
| `short` | `short`（`int16_t`） |
| `utiny` | `unsigned char`（`uint8_t`） |
| `ushort` | `unsigned short`（`uint16_t`） |
| `char` | `unsigned char`（Cmの `char` は符号なし） |
| `bool` | `bool` |

```c
// narrow.c
int c_sum(signed char a, short b, unsigned char c, unsigned short d) {
    return a + b + c + d;
}
```

```cm
extern "C" {
    int c_sum(tiny a, short b, utiny c, ushort d);
}

int main() {
    tiny a = -100;
    short b = -30000;
    utiny c = 200;
    ushort d = 60000;
    println("c_sum = {c_sum(a, b, c, d)}");  // c_sum = 30100
    return 0;
}
```

- v0.18.0以降、Cmはこれらの値をCの呼び出し規約どおりに拡張してから渡します（`tiny` と `short` は符号拡張、それ以外はゼロ拡張）。
- Cmの関数がこれらの型の値を返す場合も、返す前に同じように拡張するため、`export` した関数や、関数ポインタとしてCへ渡した関数をCから呼んでも正しい値になります。
- 従来は拡張せずに渡していたため、arm64のmacOS、x86_64、ベアメタルのARMなどで、Cの関数が `-30000` を `35536` のような誤った値として受け取ることがありました。
- Cから受け取った値は、Cmの側で拡張し直してから使うため、Cのコンパイラや呼び出し規約に依らず正しい値になります。
- Cの `char` の符号はターゲットで変わるため、負の値を受け渡す場合はCの側を `signed char`、Cmの側を `tiny` にそろえます。

---

## ターゲット別対応

| 機能 | LLVM | WASM |
|------|------|------|
| libc | ✅ | ✅（WASI経由） |
| システムコール | ✅ | ❌ |
| ポインタ | ✅ | ✅ |

---

## 安全なFFI利用

### ラッパー作成

```cm
// 安全なラッパー
struct SafeBuffer {
    void* ptr;
    int size;
}

SafeBuffer create_buffer(int size) {
    void* p = malloc(size);
    return SafeBuffer { ptr: p, size: size };
}

void destroy_buffer(SafeBuffer* buf) {
    if (buf->ptr != null) {
        free(buf->ptr);
        buf->ptr = null as void*;
    }
}
```

## 構造体の受け渡し

```cm
struct Point {
    int x;
    int y;
}

extern "C" {
    void process_point(Point p);
}
```

> **v0.11.0の重要アップデート**: C ABI互換性が修正されました。小さな構造体はポインタではなく、標準のC ABIに従って値として正しくレジスタまたはスタックで渡されるようになりました。これにより、既存のCライブラリとの連携がより安全かつ確実になります。

---

## 次のステップ

- [ポインタ](../basics/pointers.html) - ポインタ操作の基礎
- [WASMバックエンド](../compiler/wasm/index.html) - WASI FFI

---

**最終更新:** 2026-02-08

---

<!-- nav -->
← 前: [スライス型](slices.html) ｜ [目次](index.html) ｜ 次: [extern宣言 — 外部関数の呼び出し](extern.html) →
