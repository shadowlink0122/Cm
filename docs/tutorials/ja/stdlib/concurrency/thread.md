---
title: スレッド
---

# native::thread - スレッド管理

pthreadベースのスレッド生成・管理モジュール。

> **対応バックエンド:** Native (LLVM) のみ

**最終更新:** 2026-02-08

---

## 基本的な使い方

```cm
import native::thread::spawn;
import native::thread::join;
import native::thread::sleep_ms;
import std::io::println;

void* worker(void* arg) {
    println("Worker started");
    sleep_ms(100);
    println("Worker done");
    return 0 as void*;
}

int main() {
    ulong handle = spawn(worker as void*);
    join(handle);
    println("All done");
    return 0;
}
```

---

## 引数付きスレッド

```cm
import native::thread::spawn_with_arg;
import native::thread::join;
import std::io::println;

void* compute(void* arg) {
    int n = arg as int;
    println("Computing: {n}");
    return (n * 2) as void*;
}

int main() {
    ulong t = spawn_with_arg(compute as void*, 21 as void*);
    const long result = join(t);  // v0.17.0でlong（64bit）に。pthreadのvoid*戻り値を全幅で受ける
    println("Result: {result}");  // 42
    return 0;
}
```

### ラムダを渡す場合の制限（v0.18.0）

`spawn` と `spawn_with_arg` の `fn` には、名前付き関数のほかにキャプチャしないラムダも渡せます。
外側の変数をキャプチャするラムダは渡せません（キャプチャ付きクロージャは `as void*` へキャストできず、コンパイルエラーになります）。

```cm
int value = 123;
ulong t = spawn(((void* arg) => {
    println("value={value}");  // value をキャプチャしている
    return 0 as void*;
}) as void*);  // エラー: Cannot cast a capturing closure to '*void'
```

スレッドで使う値は、`spawn_with_arg` の引数で渡します。

```cm
import native::thread::spawn_with_arg;
import native::thread::join;
import std::io::println;

int main() {
    int value = 123;
    ulong t = spawn_with_arg(((void* arg) => {
        int n = arg as int;  // 値は引数で受け取る
        println("value={n}");  // value=123
        return 0 as void*;
    }) as void*, value as void*);
    join(t);
    return 0;
}
```

グローバル変数を使うラムダもキャプチャ付きとして扱われるため、グローバル変数を使う処理は名前付き関数に書きます（キャプチャの規則は[ラムダ式](../../advanced/lambda.html)を参照してください）。

---

## 複数スレッドの一括待機

```cm
import native::thread::spawn;
import native::thread::join_all;

int main() {
    ulong[4] handles;
    for (int i = 0; i < 4; i++) {
        handles[i] = spawn(worker as void*);
    }
    join_all(handles as ulong*, 4);
    return 0;
}
```

---

## API一覧

| 関数 | 説明 |
|------|------|
| `spawn(fn)` | スレッド生成（引数なし） |
| `spawn_with_arg(fn, arg)` | スレッド生成（引数あり） |
| `join(handle)` | 完了待機、戻り値取得（`long`・64bit。v0.17.0で32bit切り詰めを解消） |
| `join_all(handles, count)` | 複数スレッド一括待機 |
| `detach(handle)` | バックグラウンド実行 |
| `current_id()` | 現在のスレッドID取得 |
| `sleep_ms(ms)` | ミリ秒スリープ |
| `sleep(seconds)` | 秒スリープ |

---

**関連:** [Mutex](mutex.html) · [Channel](channel.html) · [Atomic](atomic.html)

---

<!-- nav -->
← 前: [並行処理 - 概要](index.html) ｜ [目次](index.html) ｜ 次: [native::sync::mutex - 排他制御](mutex.html) →
