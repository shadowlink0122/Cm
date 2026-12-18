---
title: プリプロセッサ
parent: Compiler
nav_order: 7
---

[English](../../../en/compiler/common/preprocessor.html)

# コンパイラ編 - プリプロセッサ（条件付きコンパイル）

**難易度:** 🟡 中級  
**所要時間:** 15分

## 📚 この章で学ぶこと

- 条件付きコンパイルの基本（`#ifdef` / `#ifndef` / `#else` / `#end`）
- 組み込み定数一覧（アーキテクチャ・OS・コンパイラ情報）
- マルチプラットフォーム対応の実践例
- `--target` に応じた切り替え（`//! platform:` と `#[target(...)]`）

---

## 条件付きコンパイルとは

Cmのプリプロセッサは、**ソースコードをコンパイル前にフィルタリング**する仕組みです。ターゲットのアーキテクチャやOSに応じてコードを切り替えることができます。

```cm
import std::io::println;

int main() {
    #ifdef __x86_64__
        println("x86_64アーキテクチャで実行中");
    #end

    #ifdef __arm64__
        println("ARM64アーキテクチャで実行中");
    #end

    return 0;
}
```

---

## ディレクティブ一覧

| ディレクティブ | 説明 |
|-------------|------|
| `#ifdef SYMBOL` | シンボルが定義されていれば、以下のコードを有効化 |
| `#ifndef SYMBOL` | シンボルが定義されていなければ、以下のコードを有効化 |
| `#else` | 直前の `#ifdef` / `#ifndef` の条件が偽の場合に有効化 |
| `#end` | 条件ブロックを終了 |

> ⚠️ C/C++の `#endif` ではなく `#end` であることに注意してください。

---

## 基本的な使い方

### ifdef / end

```cm
#ifdef __macos__
    // macOSでのみ実行されるコード
    println("macOS detected");
#end
```

### ifdef / else / end

```cm
#ifdef __x86_64__
    println("x86_64アーキテクチャ");
#else
    println("その他のアーキテクチャ");
#end
```

### ifndef

```cm
#ifndef __DEBUG__
    // リリースビルドでのみ実行
    println("Release mode");
#end
```

### ネスト

```cm
#ifdef __macos__
    #ifdef __arm64__
        println("Apple Silicon Mac");
    #else
        println("Intel Mac");
    #end
#end
```

---

## 組み込み定数一覧

### アーキテクチャ

| 定数 | 説明 |
|-----|------|
| `__x86_64__` | x86_64（64ビットIntel/AMD） |
| `__x86__` | x86（32ビット互換含む） |
| `__arm64__` | ARM64（Apple Silicon等） |
| `__aarch64__` | AArch64（`__arm64__`と同義） |
| `__i386__` | i386（32ビットx86） |
| `__riscv__` | RISC-V |

### OS

| 定数 | 説明 |
|-----|------|
| `__macos__` | macOS |
| `__apple__` | Apple系OS |
| `__linux__` | Linux |
| `__windows__` | Windows |
| `__freebsd__` | FreeBSD |
| `__unix__` | Unix系（macOS/Linux/FreeBSD） |

### コンパイラ・ビルド情報

| 定数 | 説明 |
|-----|------|
| `__CM__` | Cmコンパイラ（常に定義） |
| `__DEBUG__` | デバッグビルド時に定義 |
| `__64BIT__` | 64ビット環境 |
| `__32BIT__` | 32ビット環境 |

---

## 実践例

### マルチアーキテクチャ対応のインラインアセンブリ

```cm
import std::io::println;

int main() {
    int x = 50;

    #ifdef __x86_64__
        // x86_64: AT&T構文
        __asm__("addl $$10, ${+r:x}");
    #else
        // ARM64: AArch64構文
        __asm__("add ${+r:x}, ${+r:x}, #10");
    #end

    println("Result: {x}");  // 60
    return 0;
}
```

### OS固有の処理

```cm
int main() {
    #ifdef __macos__
        println("macOS版の処理");
    #end

    #ifdef __linux__
        println("Linux版の処理");
    #end

    #ifdef __windows__
        println("Windows版の処理");
    #end

    return 0;
}
```

### デバッグ専用コード

```cm
import std::io::println;

void process_data(int value) {
    #ifdef __DEBUG__
        println("デバッグ: process_data({value})");
    #end

    // ... 本処理 ...
}
```

---

## ターゲットに応じた切り替え（`//! platform:` と `#[target(...)]`）

`#ifdef` のアーキテクチャやOSの定数はホストの環境を表すため、`--target` で選んだ出力先に合わせて切り替えるには次の2つを使います。

- `//! platform:` — ファイル全体が対象とするターゲットを宣言し、別のターゲットでビルドしようとするとエラーにする
- `#[target(...)]` — 関数や構造体などの宣言ごとに、そのターゲットでだけ残す

### 書ける名前

どちらにも `--target` に書ける名前と別名をそのまま書けます。

| 名前 | 一致するターゲット |
|-----|------------------|
| `native`・`jit` | ネイティブ（`cm run` と `cm test` のJIT実行を含む） |
| `wasm` | WebAssembly |
| `js`・`ts` | JavaScript と TypeScript |
| `web` | ブラウザ向けのJavaScript |
| `sv`・`verilog`・`systemverilog` | SystemVerilog |
| `uefi` | UEFIアプリケーション |
| `baremetal`・`bm` | ベアメタルの全ターゲット（ARMとx86） |
| `baremetal-arm` | ベアメタル ARM Cortex-M（`--target=bm` を含む） |
| `baremetal-x86`・`bm-x86` | ベアメタル x86_64 |

- `jit` と `baremetal` は条件にだけ書ける名前で、`--target` には指定できません
- `--target=bm` は `baremetal-arm` を選ぶ短縮形ですが、条件に書いた `bm` は `baremetal` と同じくベアメタルの全ターゲットに一致します
- `#[target(...)]` では、`bm-x86` のようにハイフンを含む名前を `"bm-x86"` と文字列で書きます

### //! platform:

ファイルの先頭5行以内に書きます。

```cm
//! platform: baremetal-x86

int main() {
    return 0;
}
```

- `js|web` のように `|` で区切ると、いずれかのターゲットでビルドできます
- `!js|sv` のように先頭に `!` を付けると、列挙したターゲット以外でビルドできます
- コマンドによらず、指定した `--target` で判定します（`--target` が無いときは、`--emit-js` なら `js`、それ以外は `native`）
- このディレクティブを書いたファイルに、`--target` に書けない名前（`jit` や `baremetal`）を `--target` で指定すると、`unknown target` のエラーになります
- `cm test` は、SVの名前（`sv` とその別名）を列挙したディレクティブのファイルをSVのシミュレーションで、それ以外のファイルをJITで実行します（`!js|sv` のような否定形はJITで実行します）
- 一致しないターゲットでビルドすると、ビルドできる `--target` の値を案内します

```
error: this file targets platform 'baremetal-x86' (current: baremetal-arm)
  file: kernel.cm
hint: this file can be built with --target=baremetal-x86
```

### #[target(...)]

構文解析の直後に、現在のターゲットに一致しない宣言を取り除きます。
型検査より前に取り除くので、他のターゲット専用のAPIを呼ぶ宣言があってもエラーになりません。

```cm
import std::io::println;

#[target(native)]
string backend() {
    return "native";
}

#[target(js)]
string backend() {
    return "js";
}

int main() {
    println(backend());
    return 0;
}
```

```bash
cm run program.cm
cm run --target=js program.cm
cm compile --target=ts program.cm -o program.ts
```

- `cm run program.cm` は `#[target(native)]` の版を選んで `native` を出力します
- `cm run --target=js` はJavaScriptへ変換してNode.jsで実行するので、`#[target(js)]` の版を選んで `js` を出力します
- `cm compile --target=ts` の出力にも `#[target(js)]` の版が入ります

`#[target(...)]` の条件の規則は次のとおりです。

- 1つの属性の引数はOR条件（`#[target(js, wasm)]` は js か wasm）で、複数の属性はAND条件です
- `!` を付けると否定になり（`#[target(!sv)]`）、`active` は常に一致します
- `js` と `ts` は `web` にも一致します（`//! platform:` では一致しません）
- ベアメタルの名前は、ARMとx86を区別せずにベアメタルの全ターゲットに一致します（`//! platform:` では上の表のとおり区別します）

現在のターゲットは、実際に生成して実行するコードの出力先で決まります。

- `cm compile` は `--target` の出力先で判定します（`--target` が無いときは、`--emit-js` なら `js`、それ以外は `native`）
- `cm run` と `cm test` は、プログラムを実行する環境で判定します
  - `--target=js`・`ts`・`web` はJavaScriptへ変換してNode.jsで実行するので、`js` として判定します（`--target=web` でもブラウザ向けの `#[target(web)]` の宣言は選ばれません）
  - `--target` が無いときと、`--target=uefi` やベアメタルの名前のときは、ホストのJITで実行するので `native` として判定します
  - `--target=wasm` と `sv` は実行できないので、宣言を絞り込む前にエラーにします（`cm compile` でビルドしてください。SVのシミュレーションは `cm test` で行います）

ベアメタルとUEFIのターゲットでは、`#ifdef` 用に `__BAREMETAL__` と `__NO_STD__` も定義されます（UEFIでは加えて `__UEFI__` と `__EFI__`）。

---

## 処理の仕組み

プリプロセッサは**レキサーの前**にソースコードレベルで動作します：

```
ソースコード → ImportPreprocessor → ConditionalPreprocessor → Lexer → Parser
```

- ディレクティブ行は**空行に置換**されるため、行番号が保持されます
- エラーメッセージの行番号はソースファイルと一致します

---

## 注意事項

- `#ifdef` / `#end` は必ず**対応**させてください。閉じ忘れるとエラーになります
- ディレクティブは**行頭**に記述してください（先頭の空白は許容）
- 組み込み定数は**ホストコンパイラの環境**を検出します

---

## 次のステップ

✅ 条件付きコンパイルの基本を理解した  
✅ 組み込み定数の使い方がわかった  
✅ マルチプラットフォーム対応の方法を学んだ  
✅ `//! platform:` と `#[target(...)]` でターゲットごとに切り替える方法を学んだ  
⏭️ 次は [最適化](optimization.html) を学びましょう

---

**前の章:** [Wasm](../wasm/index.html)  
**次の章:** [最適化](optimization.html)

## 関連項目

- [mustキーワード](../../advanced/must.html) - デッドコード削除の防止
- [マクロ](../../advanced/macros.html) - コンパイル時定数

---

**最終更新:** 2026-12-16

---

<!-- nav -->
← 前: [コンパイラ編 - コンパイラの使い方](usage.html) ｜ [目次](../index.html) ｜ 次: [Linter (cm lint)](linter.html) →
