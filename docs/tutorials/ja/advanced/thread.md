---
title: スレッド
parent: Advanced
nav_order: 10
---

# スレッド (native::thread)

Cmでは`native::thread`モジュールを使用してマルチスレッドプログラミングを行います。

## 基本的な使い方

### スレッドの生成と待機

```cm
import native::thread::spawn;
import native::thread::join;
import native::thread::sleep_ms;

void* worker(void* arg) {
    println("Worker: 開始");
    sleep_ms(100);
    println("Worker: 完了");
    return 42 as void*;
}

int main() {
    // スレッドを生成
    ulong t = spawn(worker as void*);
    
    // スレッド完了を待機し、結果を取得
    int result = join(t);
    println("結果: {result}");  // 結果: 42
    
    return 0;
}
```

## API リファレンス

### spawn

```cm
ulong spawn(void* fn);
```

新しいスレッドを生成します。

- **引数**: `fn` - スレッドで実行する関数（`void* fn(void*)` 型）
- **戻り値**: スレッドハンドル

### spawn_with_arg

```cm
ulong spawn_with_arg(void* fn, void* arg);
```

引数を1つ渡して新しいスレッドを生成します。

- **引数**: `fn` - スレッドで実行する関数（`void* fn(void*)` 型）、`arg` - `fn` へ渡す値
- **戻り値**: スレッドハンドル

### join

```cm
int join(ulong handle);
```

スレッドの完了を待機し、結果を取得します。

- **引数**: `handle` - `spawn`で取得したスレッドハンドル
- **戻り値**: スレッド関数の戻り値（int）

### detach

```cm
void detach(ulong handle);
```

スレッドをデタッチします。デタッチされたスレッドはバックグラウンドで実行され、メインスレッド終了時に自動的に終了します。

### sleep_ms

```cm
void sleep_ms(int ms);
```

現在のスレッドを指定ミリ秒停止します。

## 並列処理の例

```cm
import native::thread::spawn;
import native::thread::join;
import native::thread::sleep_ms;

void* calc10(void* arg) {
    sleep_ms(50);
    return 10 as void*;
}

void* calc20(void* arg) {
    sleep_ms(50);
    return 20 as void*;
}

int main() {
    // 並列にスレッド生成
    ulong t1 = spawn(calc10 as void*);
    ulong t2 = spawn(calc20 as void*);
    
    // 両方の完了を待機
    int r1 = join(t1);
    int r2 = join(t2);
    
    println("合計: {r1 + r2}");  // 合計: 30
    
    return 0;
}
```

## スレッドへ値を渡す

`spawn` と `spawn_with_arg` の `fn` には、名前付き関数のほかにキャプチャしないラムダも渡せます。
外側の変数をキャプチャするラムダは渡せません（v0.18.0。キャプチャ付きクロージャは `as void*` へキャストできず、コンパイルエラーになります）。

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

グローバル変数を使うラムダもキャプチャ付きとして扱われるため、グローバル変数を使う処理は名前付き関数に書きます（キャプチャの規則は[ラムダ式](lambda.html)を参照してください）。

## join vs detach

| 操作 | 動作 |
|-----|-----|
| `join(t)` | スレッド完了まで待機、結果を取得 |
| `detach(t)` | バックグラウンド実行、結果は取得不可 |

### detachの注意点

`detach`されたスレッドは、メインスレッドが終了すると強制終了されます：

```cm
void* long_task(void* arg) {
    // 1秒かかる処理
    sleep_ms(1000);
    println("完了");  // メインが先に終了すると出力されない
    return 0 as void*;
}

int main() {
    ulong t = spawn(long_task as void*);
    detach(t);
    
    // 100ms後にメイン終了
    sleep_ms(100);
    // → long_taskは途中で強制終了
    
    return 0;
}
```

## 内部実装

`native::thread`はPOSIXの`pthread`を直接使用しています：

- `spawn` → `pthread_create`
- `join` → `pthread_join`
- `detach` → `pthread_detach`
- `sleep_ms` → `usleep`

---

**最終更新:** 2026-02-08

---

<!-- nav -->
← 前: [マクロ](macros.html) ｜ [目次](index.html) ｜ 次: [Cm 標準ライブラリ (Native向け)](../stdlib/index.html) →
