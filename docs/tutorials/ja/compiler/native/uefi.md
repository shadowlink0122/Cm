---
title: UEFIベアメタル開発
parent: Compiler
nav_order: 9
---

# UEFIベアメタル開発チュートリアル

**対象バージョン:** v0.18.0  
**難易度:** 🔴 上級  
**前提知識:** インラインアセンブリ、ポインタ操作

---

## 概要

Cm言語は `--target=uefi` オプションにより、OSを介さないベアメタル環境（UEFI）で動作するアプリケーションを生成できます。標準ライブラリ（std）を使用しない **no_std** モードで動作し、UEFI Boot Servicesを直接利用してハードウェアと対話します。

### no_std とは

通常のCmプログラムは `println` や `malloc` などの標準ライブラリ関数を使用しますが、これらはOSの機能（システムコール）に依存しています。UEFI環境ではOSが起動する前に実行されるため、標準ライブラリは使用できません。代わりに：

- **画面出力**: UEFI `ConOut->OutputString`
- **メモリ管理**: UEFI Boot Servicesの `AllocatePool`
- **入力**: UEFI `ConIn->ReadKeyStroke`

を直接呼び出す必要があります。

### コンパイル時に拒否される機能（v0.17.0で強制を強化）

no_std制約はコンパイル時に検査され、違反はエラーになります:

- **OS依存関数の直接呼び出し**: `println`・`malloc`・ファイルI/O・pthread等
- **禁止関数のアドレス取得**: `&putchar` のような関数ポインタ経由の間接呼び出しも回避手段になりません
- **ヒープ確保を伴う言語機能**: 文字列連結（`a + b`）・数値→文字列変換・文字列補間の整形・動的スライス操作・配列高階メソッド（いずれも内部でヒープ確保するため）

浮動小数点は、UEFI（x86_64 ABIはSSE有効）では使用できますが、`--target=baremetal-x86`（SSE無効）では専用診断で拒否されます。

---

## 環境構築

### 必要なツール

| ツール | 用途 | インストール |
|--------|------|-------------|
| **QEMU** | x86_64エミュレータ | `brew install qemu` |
| **OVMF** | UEFIファームウェア | 自動ダウンロード（Makefile） |
| **lld-link** | PE/COFF リンカー | LLVM 17に付属 |
| **Cm** | コンパイラ | `make build` |

### ディレクトリ構成

```
tests/uefi/
├── Makefile              # ビルド・実行自動化
├── hello_world.cm        # エントリポイント
├── libs/
│   ├── efi_core.cm       # SystemTableアクセスヘルパー
│   └── efi_text.cm       # テキスト出力（ASM実装）
└── esp/                  # EFI System Partition（自動生成）
    └── EFI/BOOT/
        └── BOOTX64.EFI   # 生成されたEFIバイナリ
```

---

## Hello World

### エントリポイント

UEFIアプリケーションのエントリポイントは `efi_main` です。OSの `main` とは異なり、UEFIファームウェアから直接呼び出されます。

```cm
// hello_world.cm - UEFI Hello World
import ./libs/efi_core;
import ./libs/efi_text;

ulong efi_main(void* image_handle, void* system_table) {
    // 画面クリア
    efi_clear_screen(system_table);

    // メッセージ出力
    string msg = "Hello World from Cm!";
    efi_println(system_table, msg as void*);

    // 停止（画面を維持）
    while (true) {
        __asm__("hlt");
    }

    return 0;
}
```

**ポイント:**

- **`efi_main(void* image_handle, void* system_table)`**: UEFIの標準エントリポイント。`system_table`を通じて全てのUEFIサービスにアクセスします
- **`string msg`のvoid*キャスト**: Cmのstring型は内部表現が異なるため、`as void*`でポインタに変換して渡します
- **`__asm__("hlt")`**: CPUを停止し、画面を維持します

### UEFIサービスへのアクセス

UEFIの `SystemTable` はポインタのテーブルで、各サービスへのアドレスを保持しています：

```cm
// libs/efi_core.cm - SystemTableアクセスヘルパー

/// SystemTable から ConOut (offset 0x40) を取得
export void* efi_get_con_out(void* system_table) {
    ulong* st = system_table as ulong*;
    ulong con_out_addr = *(st + 8);  // 8 * 8 = offset 0x40
    return con_out_addr as void*;
}

/// SystemTable から BootServices (offset 0x60) を取得
export void* efi_get_boot_services(void* system_table) {
    ulong* st = system_table as ulong*;
    ulong bs_addr = *(st + 12);  // 12 * 8 = offset 0x60
    return bs_addr as void*;
}
```

### テキスト出力（ASM実装）

UEFI の `OutputString` は UCS-2エンコーディングが必要なため、ASCII→UCS-2変換をインラインASMで行います：

```cm
// libs/efi_text.cm - UCS-2変換 + OutputString呼出

export void efi_puts_raw(void* system_table, void* msg_data, ulong msg_len) {
    // ConOut と OutputString のアドレスを取得
    ulong* st = system_table as ulong*;
    ulong con_out_addr = *(st + 8);
    void* con_out = con_out_addr as void*;
    ulong* co = con_out as ulong*;
    ulong output_fn_addr = *(co + 1);

    ulong fn_val = output_fn_addr as ulong;
    ulong co_val = con_out as ulong;
    ulong md_val = msg_data as ulong;

    // pushq/popqパターンで安全にレジスタ転送
    must {
        __asm__(`
            pushq ${r:fn_val};
            pushq ${r:co_val};
            pushq ${r:md_val};
            pushq ${r:msg_len};
            popq %rbx;          // msg_len
            popq %r12;          // msg_data
            popq %r14;          // con_out
            popq %r13;          // OutputString
            subq $$512, %rsp;   // UCS-2バッファ確保
            xorq %rcx, %rcx;
            0:                  // ASCII→UCS-2変換ループ
                cmpq %rbx, %rcx;
                jge 1f;
                movzbl (%r12, %rcx), %eax;
                movw %ax, (%rsp, %rcx, 2);
                incq %rcx;
                jmp 0b;
            1:
                movw $$0, (%rsp, %rcx, 2);  // NUL終端
                movq %r14, %rcx;  // Win64 ABI: RCX = ConOut
                movq %rsp, %rdx;  // Win64 ABI: RDX = UCS-2文字列
                subq $$32, %rsp;  // シャドウスペース
                callq *%r13;      // OutputString呼出
                addq $$544, %rsp  // スタック復元
        `);
    }
}
```

---

## ビルドと実行

### Makefileを使う（推奨）

```bash
cd tests/uefi

# ビルド＆実行
make clean && make && make run

# 個別ステップ
make compile    # .cm → .o
make link       # .o → .EFI
make setup-esp  # ESP構造作成
make run        # QEMU起動
```

### 手動ビルド

```bash
# 1. コンパイル（UEFI PE/COFFオブジェクトファイル生成）
cm compile --target=uefi -o hello.o hello_world.cm

# 2. リンク（EFIアプリケーション生成）
lld-link /subsystem:efi_application /entry:efi_main /out:BOOTX64.EFI hello.o

# 3. ESP構造作成
mkdir -p esp/EFI/BOOT
cp BOOTX64.EFI esp/EFI/BOOT/BOOTX64.EFI

# 4. QEMU起動
qemu-system-x86_64 \
    -drive if=pflash,format=raw,readonly=on,file=OVMF.fd \
    -drive format=raw,file=fat:rw:esp \
    -net none -nographic -serial mon:stdio
```

---

## 注意事項

### Win64 ABI (Microsoft x64 Calling Convention)

UEFIはx86_64で **Win64 ABI** を使用します。引数は `RCX`, `RDX`, `R8`, `R9` の順に渡され、32バイトのシャドウスペースが必要です。

```
引数1: RCX
引数2: RDX
引数3: R8
引数4: R9
戻り値: RAX
シャドウスペース: RSP-32 (呼出前に確保)
```

### pushq/popq パターン

インラインASMでハードコードレジスタに値を転送する際は、必ず `pushq`/`popq` を使用してください。LLVMのレジスタ割り当てと競合する可能性があります。

```cm
// ❌ 危険: LLVMが同じレジスタを使用する可能性がある
__asm__("movq ${r:val}, %rcx");

// ✅ 安全: pushq/popqで競合を回避
__asm__(`
    pushq ${r:val};
    popq %rcx;
`);
```

`pushq` はスタックポインタより下へ書き込みますが、UEFI（Win64 ABI）と `--target=baremetal-x86` の関数はスタックポインタより下の領域（レッドゾーン）に局所変数を置かないため、局所変数は壊れません（[ベアメタル開発](baremetal.html)）。

### 自動クロバー検出

v0.14.0以降、コンパイラはインラインASM内のハードコードレジスタを自動的に検出し、LLVMのクロバーリストに追加します。
これにより、ASMの前後で生きている値（引数など）がそのレジスタに置かれたまま壊れることを防ぎます。

- オペランドの無い `__asm__` にも適用されます
- `%ecx`・`%r8d`・`%r9w`・`%dl`・`%sil` のような32bit・16bit・8bitの名前も、64bitのレジスタとして検出します
- `cpuid`・`rdmsr`・`callq` のように命令が暗黙に書き換えるレジスタは検出しないので、`pushq`/`popq` などで自分で退避してください

v0.18.0以降は、オペランド付きのインラインASMでも条件フラグ（EFLAGS）をクロバーリストに加えます。
`__asm__` の前に計算した比較の結果を、`__asm__` の後の分岐で使い回すことはありません。

### 本体が `__asm__` だけの関数

戻り値の無い（`void` の）関数で、本体が `__asm__` だけで `ret` や `iretq` を含む関数は、プロローグ無しで出力されます。
オペランドは、変数名が指す仮引数のWin64の引数レジスタ（第1引数から `rcx`・`rdx`・`r8`・`r9`）へ置き換わります。

```cm
// val は rdx、dst は rcx になる（オペランドを書いた順番は関係しない）
export void store(ulong* dst, ulong val) {
    __asm__("movq ${r:val}, (${r:dst}); ret");
}
```

- 32bitの仮引数は `%ecx`・`%edx` などの名前になります
- 第5引数以降はスタックで渡されるので、オペランドに書くとコンパイルエラーになります
- 仮引数ではない変数（ローカル変数・グローバル変数）もオペランドに書けません
- 制約は `r`・`=r`・`+r`・`g` だけを書けます（`m` などはコンパイルエラーになります）
- ラベル名や注釈に `ret` を含むだけの関数は、通常の関数として出力されます

プロローグのある通常の関数でも、ポインタ型の仮引数をオペランドに書くと、指す先の値ではなくポインタの値（アドレス）が渡ります。
詳しい規則は [インラインアセンブリ](../../advanced/inline-asm.html) を参照してください。

---

### グローバル変数の初期化（v0.18.0）

UEFIアプリケーションでもグローバル変数を使えます。

- 定数だけの初期化子（配列・構造体リテラル、`0xB8000 as ushort*` のようなキャスト、`usize` や `ufloat` の演算、`&別のグローバル変数`）は、EFIイメージのデータの初期値になります
  - 対象になる式と、定数どうしでも実行時に評価される式の一覧は、[変数と型](../../basics/variables.html) の「グローバル変数の初期化（v0.18.0）」を参照してください
- 関数呼び出しなど実行時にしか決まらない初期化子は、`efi_main` の本体より前に宣言順で1回だけ評価されます

```cm
struct Cfg {
    ulong base;
    ulong irq;
}

ulong seed() {
    return 4242;
}

Cfg g_cfg = Cfg { base: 0x3F8, irq: 4 };  // EFIイメージのデータ
ushort* g_vga = 0xB8000 as ushort*;       // EFIイメージのデータ
ulong g_seed = seed();                    // efi_mainの本体より前に評価される

ulong efi_main(void* image_handle, void* system_table) {
    return g_cfg.base + g_seed;
}
```

v0.17まではこれらの初期化子が `main` の先頭でしか実行されなかったため、`efi_main` から始まるUEFIアプリケーションでは黙って `0` や `null` のままになっていました。

---

## 関連リンク

- [インラインアセンブリ](../../advanced/inline-asm.html) - `__asm__` の詳細
- [リリースノート v0.14.0](../../../../releases/v0.14.0.html) - UEFI対応の変更内容
- [UEFI仕様書](https://uefi.org/specs/UEFI/2.10/) - UEFI公式仕様

---

<!-- nav -->
← 前: [コンパイラ編 - LLVMバックエンド](index.html) ｜ [目次](index.html) ｜ 次: [ベアメタル開発チュートリアル](baremetal.html) →
