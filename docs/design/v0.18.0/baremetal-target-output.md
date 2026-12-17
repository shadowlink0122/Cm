# ベアメタル向け出力の仕様（レッドゾーン・スタートアップコード・リンカスクリプト）（#784, #800, #801, #802）

## 問題

### baremetal-x86のレッドゾーン（#784）

- 観測
  - 他の関数を呼ばない関数（葉関数）の局所変数が、スタックポインタより下の128バイト（System V ABIのレッドゾーン）に置かれていた
  - 割り込みを実行中のスタックで受けると、CPUが積む戻り先の情報（`SS`・`RSP`・`RFLAGS`・`CS`・`RIP`）が局所変数を上書きした
  - `__asm__` の `pushq` も同じ領域へ書き込むため、局所変数を壊した
  - QEMUでの再現では、`3333` になるはずの和が `1121`（既定・`-O3`）や `108099`（`-O0`）になった
- 期待
  - カーネルやファームウェアのコードは、GCCとClangの `-mno-red-zone` と同じく、レッドゾーンを使わないのが正しい

### baremetal-armのリンカスクリプト（#800）

- 観測
  - `cm compile --target=baremetal-arm` は、カレントディレクトリの `link.ld` を毎回無条件に上書きしていた
  - `link.ld` がシンボリックリンクの場合は、リンク先のファイルを上書きしていた
  - 上書きしたことは何も表示されなかった
- 期待
  - 利用者のファイルを黙って上書きしないのが正しい

### baremetal-armのリンカスクリプトの内容（#801）

- 観測
  - 書き出していた `link.ld` は、同じオブジェクトの `_start` が参照する `_sidata` を定義しておらず、そのままではリンクできなかった（`undefined symbol: _sidata`）
  - `.got` の置き場所の指定が無く、リンカが `.data` の後ろのRAMへ置いていた（ロードアドレスもRAMで、フラッシュのイメージに含まれない）
  - ベアメタルARMのコード生成は位置独立コードで、`_start` はシンボルのアドレスを `.got` から読む
- 期待
  - コンパイラが書き出すリンカスクリプトは、同じコンパイラが生成する `_start` の参照するシンボルを全て定義し、`.got` をフラッシュに置くのが正しい

### baremetal-armのスタートアップコード（#802）

- 観測
  - 合成した `_start` は `.data` と `.bss` を初期化した後、`main` を呼ばずに停止ループへ入っていた
  - `_start` をMIRからの変換より前に作っていたため、その時点で `main` が無く、呼び出しが抜けていた
  - 利用者が `void _start()` を定義すると、その本体が合成した `_start` の後ろへ、到達できないブロックとして連結された
- 期待
  - スタートアップコードは `main` を呼ぶのが正しい
  - 利用者が `_start` を定義した場合の扱いが決まっていて、文書に書かれているのが望ましい

## 採用した仕様

### 1. baremetal-x86は全ての関数でレッドゾーンを使わない

- ターゲット設定 `TargetConfig` に `noRedZone` を設け、baremetal-x86でだけ有効にする
- MIRからの変換を終えたモジュールの全ての関数定義へ、LLVMの関数属性 `noredzone` を付ける
  - 変換の後にまとめて付けるため、関数の定義を作る箇所ごとに付ける必要が無い
  - 現在のbaremetal-x86の関数定義は全てMIRから変換したものだが、変換の中で関数を合成する処理を後から足しても漏れない
  - 最適化パスが後から作る関数は、元の関数の属性を引き継ぐ
- 他のターゲットの出力は変えない
  - UEFI（x86_64）はWin64 ABIで、もともとレッドゾーンが無い（修正の前後で機械語が同一であることを確認した）
  - baremetal-arm（32bitのARM）にはレッドゾーンが無い
  - native（OSの上で動くプログラム）では、OSがシグナルを届けるときにレッドゾーンを避けるため、レッドゾーンを使っても壊れない

### 2. リンカスクリプトの雛形は、求められたときだけ新しいファイルとして書き出す

- 既定ではリンカスクリプトを書き出さない
- `--emit-linker-script` を指定すると、出力ファイルの隣へ拡張子 `.ld` で雛形を書き出す
  - 例: `-o out/app.o` なら `out/app.ld`、`-o` を省略すると `firmware.ld`
  - `--emit-linker-script=PATH` で書き出し先を指定できる（空のパスはエラー）
  - 書き出したときは、書き出したパスを表示する（`--quiet` では表示しない）
  - IRを表示して終わる `--lir-opt` と組み合わせた場合も、書き出したことを表示する
- 組み合わせの誤りは、コンパイルを始める前にエラーにする（オブジェクトだけを書き出して失敗することが無い）
  - `cm compile` 以外のコマンド（`cm run`・`cm test`）との組み合わせ（雛形はオブジェクトと組で使うため。黙って無視しない）
  - baremetal-arm（`bm`）以外のターゲットとの組み合わせ
  - 書き出し先が出力ファイルと同じパスになる場合（例: `-o fw.ld --emit-linker-script`。オブジェクトを書いた後に「既にある」と紛らわしく警告しない）
  - 書き出し先のディレクトリが無い場合
  - 書き出し先が既存のディレクトリの場合（既にあるファイルとして警告するだけで終わらせない）
- コンパイルの後でしか分からない失敗も、エラー（終了コード `1`）にして出力ファイルを残さない
  - 雛形を書き出せない場合（書き込めないディレクトリなど）は、理由を添えた日英のエラーにする
  - 大文字小文字を区別しないファイルシステム（macOSの既定のAPFSなど）では、大文字小文字だけが違うパス（例: `-o fw.ld --emit-linker-script=FW.LD`）は同じファイルになる
    - コンパイルの前はどちらのファイルも無く、パスを比べても同じファイルかどうかが分からない
    - オブジェクトを書き出した後、雛形の書き出し先が既にあり、それがいま書いた出力ファイルそのもの（`std::filesystem::equivalent`）なら、同じパスのエラーにする
  - どちらもオブジェクトを書き出した後に分かるため、書き出したオブジェクトファイルを消す（失敗したコマンドの出力が残ると、make などが最新の出力として扱い、次のビルドでコンパイルし直さない）
- 書き出しは新しいファイルの作成に限る（`O_CREAT|O_EXCL` と同じ）
  - 同じパスにファイルがあれば、書き出さずに既存のファイルを残し、警告を表示する（終了コードは0）
  - シンボリックリンクは、リンク先があってもなくてもたどらない
  - 「一度書き出して、ボードに合わせて編集し、同じコマンドを使い続ける」使い方でも、編集した内容が失われない
- 雛形の内容
  - 合成した `_start` が参照するシンボル（`_estack`・`_sdata`・`_edata`・`_sidata`・`_sbss`・`_ebss`）を全て定義する（従来は `_sidata` が無く、そのままではリンクできなかった）
  - 位置独立コードがシンボルのアドレスを読む `.got` と、例外処理表 `.ARM.exidx` をフラッシュに置く（従来は `.got` の置き場所の指定が無く、リンカがRAMへ置いていた）
  - メモリマップ（`MEMORY`）は従来どおり固定の値で、利用者がボードに合わせて書き換える
  - 冒頭のコメントに、自動生成であることと、書き換える箇所と、利用者が用意するものを書く

### 3. スタートアップコード（`_start`）の規則

- 合成する条件
  - モジュールが `main` を定義し、`_start` を定義していない場合にだけ合成する
  - `main` を定義しないモジュール（他のオブジェクトとリンクする部品）には合成しない
- 合成する `_start` の処理
  1. スタックポインタ（MSP）を `_estack` に設定する（ブートローダから分岐して入る場合に備える）
  2. `.data` の初期値をフラッシュ（`_sidata`）からRAM（`_sdata` から `_edata`）へ `memcpy` で写す
  3. `.bss`（`_sbss` から `_ebss`）を `memset` でゼロにする
  4. `main` を引数なしで呼ぶ（戻り値は返す先が無いため捨てる）
  5. `main` から戻ったら停止ループに入る（`_start` は戻らない）
- `main` の仮引数
  - `_start` を定義しないプログラムでは、`main` に仮引数を書けない（`cm compile --target=baremetal-arm` の型検査で、`main` の名前の位置をエラーにする）
  - 合成する `_start` には `main` へ渡す値が無く、引数なしで呼ぶため
  - プログラムが `_start` を定義した場合は合成しないため、仮引数を持つ `main` も書ける（利用者の `_start` が引数を渡す）
  - 型検査を通さずにコード生成を呼んだ場合も、合成の時点で同じメッセージのエラーにし、引数の数が合わない呼び出し（LLVMの検証エラー）を作らない
  - 他のターゲット（baremetal-x86・UEFI・native）の扱いは変えない（`_start` を合成しないため）
- 利用者が `_start` を定義した場合
  - 同じモジュールで定義した `_start` は、引数と戻り値の型によらずそのまま使い、合成しない
  - その場合の初期化（スタックポインタ・`.data`・`.bss`）は利用者の `_start` が行う（Cの `-nostartfiles` と同じ扱い）
  - 合成した `_start` は弱いシンボルにするため、アセンブリやCの別のオブジェクトで定義した `_start` がリンク時に優先される
    - この場合も合成した `_start` の本体はオブジェクトに残るため、それが参照する `memcpy`・`memset` とリンカスクリプトのシンボルは定義しておく必要がある
  - `_start` を宣言だけした場合（ベクタテーブルから参照するなど）は、合成した定義へ置き換える
- 利用者が用意するもの
  - ベクタテーブル（初期スタックポインタとリセットベクタ）を `.vectors` セクションに置き、リセットベクタには `_start` を指定する
  - `memcpy` と `memset` を用意する（Cmで定義する場合は `export` を付ける。付けないと、どこからも呼ばれない関数として取り除かれる）
- 利用者がCmで定義した `memcpy` と `memset` の形
  - 期待する形は `void* memcpy(void* dst, void* src, uint n)` と `void* memset(void* dst, int c, uint n)`
  - 長さ `n` は、32ビット以上の整数型（`uint`・`int`・`ulong` など）で受ける
    - 合成した `_start` は、`.data` と `.bss` の大きさをポインタの幅（32ビット）の整数で求め、それより広い型の仮引数へは広げて渡す
  - `memset` の埋める値 `c` は、任意の整数型で受けてよい（合成した `_start` が渡す値は定数の `0` で、狭い型でも値が変わらない）
  - 戻り値は使わないため、戻り値の型は問わない
  - 次の定義は正しく呼べないため、期待する形を示すエラー（日本語と英語）にする
    - 仮引数の数が違う定義
    - ポインタを受ける位置に整数を受ける定義
    - 長さを32ビットより狭い整数型（`utiny`・`ushort` など）で受ける定義（大きさを切り詰めて渡すと、`.data` の写しか `.bss` のゼロ埋めが途中で黙って終わるため。例えば長さが `utiny` なら、320バイトの `.data` のうち先頭の64バイトしか写さない）
  - 修正前はこれらの定義もエラーにならず、合成した `_start` は定義と合わない引数（長さは常に32ビットの値）で `memcpy` や `memset` を呼んでいた

## 使用例と出力例

### リンカスクリプトの雛形

`--emit-linker-script` を付けると、出力ファイルの隣へ雛形を書き出す。

```bash
cm compile --target=baremetal-arm --emit-linker-script -o out/app.o app.cm
```

```
✓ compilation complete: out/app.o (60ms)
✓ linker script template written: out/app.ld (adjust MEMORY to your board before linking)
```

同じコマンドをもう一度実行すると、編集済みかもしれない `out/app.ld` を残して警告する。

```
warning: linker script template was not written because out/app.ld already exists (the existing file was kept)
✓ compilation complete: out/app.o (61ms)
```

baremetal-arm以外のターゲットと組み合わせるとエラーになる。

```
error: --emit-linker-script is only supported with --target=baremetal-arm (target: baremetal-x86)
```

書き出し先が出力ファイルと同じ場合と、書き出し先のディレクトリが無い場合は、オブジェクトを書き出す前にエラーになる。

```bash
cm compile --target=baremetal-arm --emit-linker-script -o fw.ld app.cm
cm compile --target=baremetal-arm --emit-linker-script=boards/x.ld -o app.o app.cm
```

```
error: the linker script template path fw.ld is the same as the output file (specify another path with --emit-linker-script=PATH)
error: cannot write the linker script template to boards/x.ld: directory boards does not exist
```

書き出し先が既存のディレクトリの場合も、オブジェクトを書き出す前にエラーになる。

```
error: cannot write the linker script template to boards: it is a directory (specify a file path with --emit-linker-script=PATH)
```

雛形を書き出せない場合は、書き出したオブジェクトファイルを消してエラーになる（終了コード `1`）。

```bash
cm compile --target=baremetal-arm --emit-linker-script=ro/x.ld -o app.o app.cm
```

```
error: cannot write the linker script template to ro/x.ld: Permission denied (the output file was not kept)
```

### 仮引数を持つ `main`

`_start` を定義しないプログラムで `main` に仮引数を書くと、`main` の名前の位置でエラーになる。

```cm
int main(int argc, int argv) {
    return argc;
}
```

```
error: 'main' cannot take parameters with --target=baremetal-arm: the startup code '_start' generated by the compiler calls 'main' with no arguments (remove the parameters, or define '_start' in your program so that the compiler does not generate it)
   --> app.cm:1:5
   |
 1 | int main(int argc, int argv) {
   |     ^
```

### 呼べない形の `memset` と `memcpy`

仮引数の数が違う `memset` の例。

```cm
export void memset(void* d, uint n) {
}
```

```
LLVM code generation error: the startup code '_start' generated for --target=baremetal-arm calls 'memset', but the parameters of 'memset' do not match (define it as 'void* memset(void* dst, int c, uint n)'; the length 'n' needs an integer type of 32 bits or more, such as uint or ulong, because '_start' passes the size of .data or .bss as a 32-bit value)
```

長さを `utiny` で受ける `memcpy` も、同じエラーになる（`'memcpy'` と、`memcpy` の期待する形を示す）。

```cm
export void* memcpy(void* d, void* s, utiny n) {
    return d;
}
```

### 合成した `_start`

`-O0` の `--lir-opt` の出力の抜粋（サイズの計算は省略）。

```llvm
define weak void @_start() #1 {
entry:
  call void asm sideeffect "msr msp, $0", "r"(ptr @_estack)
  %1 = call ptr @memcpy(ptr @_sdata, ptr @_sidata, i32 %0)
  %3 = call ptr @memset(ptr @_sbss, i32 0, i32 %2)
  %4 = call i32 @main()
  br label %hang

hang:
  br label %hang
}
```

### baremetal-x86の葉関数

`__asm__` で `pushq` を使う葉関数の `-O0` の機械語の先頭。

修正前は、フレームを確保した後も引数の写しをスタックポインタより下（`-0x80(%rsp)` など）に置いていた。

```
subq    $0x60, %rsp
movq    %rdi, -0x80(%rsp)
movq    %rsi, -0x78(%rsp)
```

修正後は、全ての局所変数をフレームの中（スタックポインタ以上）に置く。

```
subq    $0xe0, %rsp
movq    %rdi, (%rsp)
movq    %rsi, 0x8(%rsp)
```

## 検討した代替案

### レッドゾーン

- 関数のシグネチャを作る箇所で属性を付ける案
  - 不採用: LLVMの関数の定義を作る箇所はシグネチャの変換だけではなく（配列の高階関数のサンクを作る箇所など）、箇所ごとに付けると、後から足す箇所で漏れやすい
  - 配列の高階関数はno_stdで拒否するため、現在のbaremetal-x86の出力にはサンクは現れない
- ターゲット全体の設定（`TargetOptions`）で無効にする案
  - 不採用: LLVMにはレッドゾーンを無効にするターゲット全体の設定が無く、Clangの `-mno-red-zone` も関数属性 `noredzone` で実現している

### リンカスクリプト

- 従来どおり `link.ld` を書き出し、既存のファイルがあれば書き出さない案
  - 不採用: 求めていないファイルをカレントディレクトリに作り続ける
- 既定で出力ファイルの隣へ書き出す案
  - 不採用: 求めていないファイルを作る点は同じで、手で管理しているリンカスクリプトと名前が衝突しうる
- 既存のファイルを上書きするオプション（`--force` など）を設ける案
  - 見送り: 雛形は一度書き出して編集する前提のため、書き出し直したい場合は利用者がファイルを消せばよい
- 出力ファイルと書き出し先を、コンパイルの前に大文字小文字を無視して比べる案
  - 不採用: 大文字小文字を区別するファイルシステム（Linuxの多くのファイルシステムなど）では別のファイルで、正しい指定を拒否してしまう
  - 区別するかどうかはファイルシステムごとに違い（macOSのAPFSは既定で区別せず、Unicodeの正規化の違いも同じ名前として扱う）、確実に分かるのはファイルを作った後である
- 雛形を書き出せない場合に、書き出したオブジェクトファイルを残す案
  - 不採用: 失敗したコマンドの出力が残ると、make などが最新の出力として扱い、次のビルドでコンパイルし直さない

### スタートアップコード

- 利用者の `_start` を禁止し、名前の衝突をエラーにする案
  - 不採用: 自前の初期化を書きたい利用者の手段を奪う
- 利用者の `_start` の前に、合成した初期化を差し込む案
  - 不採用: 利用者の `_start` が自分でスタックポインタや `.data` を設定する場合に、二重の初期化や順序の問題が起きる
- `main` を定義しないモジュールにも `_start` を合成する案
  - 不採用: 呼ぶ相手のいない `_start` を作ることになる
- 合成した `_start` を通常の（強い）シンボルにする案
  - 不採用: アセンブリやCの別のオブジェクトで `_start` を定義すると、リンク時に重複定義のエラーになり、Cmの `main` と自前のスタートアップを組み合わせられない
  - 弱いシンボルのリセットハンドラは、マイコンのベンダが配るスタートアップファイルでも一般的な形である

### 仮引数を持つ `main`

- 合成する `_start` が、仮引数ごとに0（ポインタはヌル）を渡す案
  - 不採用: 渡す値が無いことを黙って隠し、誤った値で動き続ける
  - `int main(string[] args)` のスライスや、ポインタの仮引数、ポインタで渡す大きな構造体の仮引数は、アドレス0を読む
  - Cortex-Mではアドレス0はベクタテーブルかフラッシュで、読んでも例外にならないため、誤りに気づけない
  - Cmの `main` は仮引数を持たない形が基本で、実行時の引数は `std::env::args()` で受け取る（no_stdでは使えない）ため、0を渡して受け付ける利点が無い
- 型検査ではなく、コード生成（`_start` の合成）の時点でだけエラーにする案
  - 不採用: MIRには位置の情報が無く、どこを直せばよいかをソースの位置で示せない
  - コード生成の時点の検査は、型検査を通さずにコード生成を呼んだ場合に、LLVMの検証エラーを作らないための備えとして残す
- 全てのベアメタル系のターゲットで仮引数を持つ `main` を拒否する案
  - 不採用: baremetal-x86とUEFIは `_start` を合成せず、利用者のエントリポイントから `main` を呼ぶため、仮引数の値は利用者が渡せる

### 利用者が定義した `memcpy` と `memset` の形

- 長さを狭い整数型の仮引数へ切り詰めて渡す案
  - 不採用: `.data` の写しか `.bss` のゼロ埋めが途中で黙って終わり、大域変数が初期値を持たないまま `main` が始まる
  - 利用者が `uint` の値を `utiny` の仮引数へ渡すと型検査が警告する（暗黙の縮小変換）のに、合成した呼び出しだけが黙って切り詰めることになる
- 狭い整数型の長さに警告だけを出して切り詰める案
  - 不採用: 警告を見落とすとデータが黙って壊れ、実行して初めて気づく種類の誤りになる
  - `.data` と `.bss` の大きさは実行時（リンク後）に決まるため、コンパイルの時点では切り詰めが起きるかどうかが分からない
- 型検査で `memcpy` と `memset` の定義の形を確かめ、ソースの位置つきのエラーにする案
  - 不採用: 合成した `_start` が実際に呼ぶ定義かどうかは、コード生成の時点で決まる
  - `export` を付けずにどこからも呼ばれない定義は取り除かれ、合成した `_start` は別のオブジェクトの `memcpy` と `memset` を呼ぶ
  - 型検査で確かめると、このように呼ばれない定義まで拒否してしまう

## 実装

- `src/internal/codegen/llvm/core/context.hpp` — `TargetConfig::noRedZone`（baremetal-x86でだけ有効）
- `src/internal/codegen/llvm/native/target.cpp`
  - `TargetManager::finalizeModule` — MIRからの変換を終えたモジュールに、スタートアップコードの合成と関数属性の付与を行う
  - `TargetManager::generateStartupCode` — 上記の規則で `_start` を合成する（`main` が仮引数を持つ場合は合成せずにエラーにする）
  - `callRuntimeFunction` — 合成した `_start` から `memcpy` と `memset` を呼ぶ（利用者の定義の整数の幅へ広げて渡し、値が変わらない定数のほかは狭い型へ切り詰めずに、呼べない形としてエラーにする）
  - `TargetManager::applyFunctionAttributes` — `noredzone` を全ての関数定義へ付ける
  - `TargetManager::generateLinkerScript` — 新しいファイルとしてだけ雛形を書き出し、結果（書き出した・既にあった・書き出せなかった）を返す（書き出せなかった理由も返し、例外にしない）
- `src/internal/codegen/llvm/native/codegen/driver.cpp` — `finalizeModule` をMIRからの変換の直後に呼ぶ（全体のコンパイルとモジュール分割のコンパイルの両方）
- `src/internal/codegen/llvm/native/codegen/emit.cpp` — 書き出し先の指定があるときだけ雛形を書き出す
- `src/internal/types/checking/checker.hpp` / `src/internal/types/checking/decl/function.cpp` — `set_main_called_without_arguments` を有効にしたとき、`_start` を定義しないプログラムの仮引数を持つ `main` を、`main` の名前の位置でエラーにする
- `src/cmd/cm/build.cpp` — `cm compile --target=baremetal-arm`（`bm`）のときに上記の検査を有効にし、コンパイルの前に `--emit-linker-script` の組み合わせを検査する
- `src/cmd/cm/backend/llvm.cpp`
  - `resolve_linker_script_template` — コンパイルの前に `--emit-linker-script` の組み合わせを検査し、書き出し先を決める
    - 検査するのは、コマンド、ターゲット、出力ファイルとの重なり、ディレクトリの有無、書き出し先がディレクトリかどうか
  - `emit_llvm` — 雛形の書き出し先をコード生成へ渡し、結果を表示する（`--lir-opt` の経路を含む）
  - `reject_linker_script_result` — 書き出せなかった場合と、書き出し先が出力ファイルそのものだった場合に、出力ファイルを消してエラーにする
- `src/cmd/cm/options.cpp` — `--emit-linker-script[=PATH]` の受け付け

## 実装の段階

4つの問題はいずれもベアメタル向けの出力の仕上げ（MIRからの変換の後の処理と、オブジェクトと一緒に使うリンカスクリプト）に関わり、合成する `_start` とリンカスクリプトの雛形は互いのシンボルに依存するため、1つの変更で次の順に実装する。

1. MIRからの変換の直後にターゲットの仕上げを行う `finalizeModule` を設け、スタートアップコードの合成を初期化の段階からここへ移す
2. `finalizeModule` で、baremetal-x86の全ての関数定義へ `noredzone` を付ける
3. `_start` の合成に、`main` の呼び出しと、利用者の `_start` の扱いと、弱いシンボルの指定を加える
4. 合成した `_start` が呼べない `main`（仮引数を持つ）と `memcpy`・`memset`（呼べない形。長さを32ビットより狭い整数型で受ける形を含む）を、位置つきの型検査のエラーと、期待する形を示すエラーにする
5. リンカスクリプトの雛形に、合成した `_start` が参照する `_sidata` の定義と、`.got` と `.ARM.exidx` のフラッシュへの配置を加える
6. リンカスクリプトの雛形の書き出しを、新しいファイルの作成に限り、既定では書き出さないようにする（書き出せない場合は例外にせず結果で返す）
7. CLIに `--emit-linker-script[=PATH]` を加え、組み合わせの誤りをコンパイルの前に検査して、結果を表示する
8. コンパイルの後でしか分からない失敗（書き出せない場合と、大文字小文字だけが違う同じファイル）を、出力ファイルを残さないエラーにする

## テスト計画

- 回帰テスト `tests/regression/baremetal/codegen_test.cpp`（ケースは `tests/regression/cases/baremetal/` の `redzone/` と `start/`）
  - baremetal-x86の全ての関数定義に `noredzone` が付く（`-O0`・`-O2`・`-O3`）
  - baremetal-x86の葉関数の機械語が、スタックポインタより下（`-N(%rsp)`）を読み書きしない（`-O0`・`-O2`・`-O3`。機械語の生成もコンパイラと同じ最適化レベルで行う）
  - native・UEFI・baremetal-armの関数属性は変わらない
  - 合成した `_start` は `memcpy`・`memset`・`main` の順に呼び、戻らず、弱いシンボルである
  - `-O2` で `main` がインライン展開されても、`main` の処理が `.bss` の初期化の後に実行される
  - 利用者の `_start` はそのまま使われ、到達できないブロックができない
  - 利用者の `_start` が仮引数を持つ `main` へ引数を渡すプログラムは、正しいIRになる
  - `main` を定義しないモジュールには `_start` を合成しない
  - 宣言だけの `_start` は合成した定義に置き換わる
  - 利用者が定義した `memcpy` と `memset` の引数の型に合わせて呼ぶ（長さを広い整数型で受ける定義と、`memset` の埋める値を `utiny` で受ける定義）
  - 呼べない形の `memcpy` と `memset` は、期待する形を示すエラーになる（`-O0` と `-O3`）
    - 仮引数の数が違う定義
    - ポインタの位置に整数を受ける定義
    - 長さを32ビットより狭い整数型（`utiny` と `ushort`）で受ける定義
  - 仮引数を持つ `main`（整数とスライス）は、検査を有効にした型検査で `main` の名前の位置のエラーになる
  - 同じプログラムでも、`_start` を定義した場合と、検査を有効にしない場合（他のターゲット）はエラーにならない
  - 型検査を通さずにコード生成を呼んでも、LLVMの検証エラーではなく同じメッセージのエラーになる
  - 既定ではリンカスクリプトを書き出さず、指定すれば必要なシンボルを全て定義した雛形を書き出す
  - 既存のファイルとシンボリックリンク（リンク先が無いものを含む）を上書きしない
  - 書き込めないディレクトリへは、例外ではなく結果（`WriteFailed`）と理由を返し、雛形のファイルを作らない
- i18nのE2Eテスト `tests/i18n/run_tests.sh`（英語と日本語）
  - `--emit-linker-script[=PATH]` のエラー・警告・完了の表示と、指定した書き出し先への書き出し
  - 次の書き出し先がエラーになり、出力ファイルが残らない
    - `cm run` との組み合わせ
    - 出力ファイルと同じパス（大文字小文字を区別しないファイルシステムでは、大文字小文字だけが違うパスも）
    - 無いディレクトリの中のパス
    - 既存のディレクトリ
    - 書き込めないディレクトリの中のパス（root で実行した場合は省く）
  - `--lir-opt` の経路でも書き出したことを表示する
  - 仮引数を持つ `main` のエラーが、位置（`firmware-params.cm:2:5`）つきで表示される
  - 呼べない形の `memset` と、長さを `utiny` で受ける `memcpy` のエラーが、期待する形とともに表示される
- QEMUでの確認（テストスイートには含めない）
  - baremetal-x86で、割り込みと `__asm__` の `pushq` を受けても葉関数の局所変数が壊れない（`-O0`・既定・`-O3`）
  - baremetal-arm（`lm3s6965evb`）で、リセットから入った `_start` が `.data` と `.bss` を初期化して `main` を呼ぶ（`-O0`・既定・`-O3`）
  - baremetal-armで、Cの別のオブジェクトで定義した `_start` が、合成した弱い `_start` より優先される（`-O0`・既定・`-O3`）
  - baremetal-armで、Cmで定義した `_start` が、仮引数を持つ `main` へ引数を渡して呼ぶ（`-O0`・既定・`-O3`）
  - 書き出した雛形の `FLASH` の `ORIGIN` をボードに合わせて書き換えるだけで、`ld.lld` でリンクして起動できる
  - 書き出した雛形をそのまま使って、`ld.lld` とGNU ld（`arm-none-eabi-ld`）でリンクでき、`.got` がフラッシュに置かれる
  - baremetal-armで、長さを `uint` で受ける `memcpy` をCmで定義したプログラムは、320バイトの `.data` を全て写してから `main` を呼ぶ（`-O0`）

## 既知の残課題

- リンカスクリプトの雛形のメモリマップは固定の値で、ボードごとの値をコンパイラに指定する手段は無い
- ベクタテーブルは合成しない
- baremetal-armかどうかの判定（`main` の仮引数の検査と `--emit-linker-script` の検査）は、ターゲット名の文字列（`baremetal-arm` と `bm`）の比較で行っている（ターゲット名の別名を1か所で扱う表ができたら、そちらで判定するのが望ましい）
- 別のオブジェクトで `_start` を定義した場合も、合成した `_start` の本体はオブジェクトに残り、その参照先（`memcpy`・`memset`・リンカスクリプトのシンボル）の定義が必要になる（合成を止める指定は無い）
- Cmで定義した `memcpy` と `memset` は、`export` を付けないと取り除かれる（MIRの段階では、後から合成する `_start` が呼ぶことが分からないため）
- 合成した `_start` が呼べない `memcpy` と `memset` のエラーは、コード生成の時点の検査のため、ソースの位置を示さない（関数名と期待する形を示す）
- `cm check` は `--target` を参照しないため、`main` の仮引数の検査とno_stdの検査を行わない（`cm compile` でだけ行う。`cm check` が `--target` を無視する問題は #804）
