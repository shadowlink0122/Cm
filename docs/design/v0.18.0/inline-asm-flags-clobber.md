# x86のオペランド付き `__asm__` の条件フラグのクロバー

## 背景

`__asm__` は `convertAsmStatement`（`src/internal/codegen/llvm/core/statement/asm.cpp`）でLLVMのインラインアセンブリ（`InlineAsm`）の呼び出しに変換される。
LLVMは、制約文字列のクロバーに無いレジスタを `__asm__` が書き換えないものとして扱い、その値を `__asm__` の前後で使い回す。
Cmには利用者がクロバーを書く構文が無いため、コンパイラが付けるクロバーだけが `__asm__` の書き換えをLLVMへ伝える。

### 観測（修正前）

- CIのubuntu-24.04（x86_64）の `jit -O3` で、`tests/llvm/asm/generic/function.cm` が15秒の上限を超えて失敗する
  - 2回の実行で、ランナーのCPUは `znver3`（AMD EPYC 7763）と `znver4` だった
  - 同じ実行の `native -O3` と `jit -O0`、macOS（arm64）の `jit -O3` は成功する
- ループの中のオペランド付き `__asm__` で、ループが終わらない
  - テストの `count_up` は `while (i < n) { __asm__("addq $$2, ${+r:total}"); i = i + 1; }` である
  - `znver3` 向けのコードは `decl %esi; movq ...; #APP addq $2, %rax #NO_APP; movq ...; jne .LBB6_1` になる
  - `jne` が読むのは `decl` の結果ではなく `addq` が書いたフラグで、`total` は0にならないためZFが立たず、ループを抜けない
- 原因は、オペランド付きの `__asm__` の制約にフラグのクロバーが無いことである
  - LLVM IRは `call i64 asm sideeffect "addq $$2, $0", "=r,0,~{memory}"(i64 %0)` になる
  - オペランドの無い `__asm__` には、従来から `~{memory},~{dirflag},~{fpsr},~{flags}` が付いている
  - LLVMはフラグを `__asm__` が保つものとして扱い、ループの数え下げの `dec` を `__asm__` の前へ移してよいと判断する
- 命令の並びはCPUの命令スケジューリングのモデルで決まり、`dec` が `__asm__` の前に来るのは一部のモデルである（LLVM 17の `opt -O3` と `llc -O2` で確かめた）
  - 前に来るモデル
    - AMDのZen系（`znver1` から `znver4`）
    - IntelのAtom系（`atom`、`silvermont`、`goldmont`、`goldmont-plus`、`tremont`）
    - AMDの古いモデル（`btver2`、`bdver1`、`bdver2`）
  - 後に来るモデル
    - IntelのCore系とXeon系（`haswell`、`skylake`、`alderlake`、`raptorlake`、`icelake-server`、`sapphirerapids`）
    - `westmere`、`x86-64`、`x86-64-v3`
  - jitはホストのCPU（`JITTargetMachineBuilder::detectHost()`）向けにコードを生成するため、CIではAMDのランナーでだけ失敗した
  - IntelのCore系とXeon系のマシン、Rosetta 2、エミュレーションのx86_64では再現しない
- 修正前からの問題で、#878 の回帰テスト（`tests/llvm/asm/generic/function.cm`）が、この形を初めてCIのx86_64で実行して表に出た

### 期待

- x86のターゲットでは、オペランドの有無によらず、全ての `__asm__` が条件フラグを書き換えうるものとしてLLVMへ伝わる
  - GCCとClangは、x86のインラインアセンブリを常に条件フラグを書き換えるものとして扱う
- ループの終了判定と比較の分岐は、`__asm__` の後に計算したフラグを読む

## 方針

- オペランド付きの `__asm__` の制約に、x86のターゲットでだけ `~{dirflag}`、`~{fpsr}`、`~{flags}` を足す
  - オペランドの無い `__asm__` に付けているものと同じ3つで、Clangがx86のインラインアセンブリに必ず付けるものとも同じである
  - `~{flags}` は条件フラグ（EFLAGS）、`~{dirflag}` は方向フラグ、`~{fpsr}` はx87の状態語を表す
- ターゲットの判定は `llvm::Triple::isX86()` で行い、x86_64と32ビットのx86の両方を対象にする
  - jit、native、`--target=baremetal-x86`、`--target=uefi` の全てに効く
- 足す位置は、明示的なクロバーの後、命令列に直書きしたレジスタの自動クロバーの前にする
  - 既に同じクロバーがあれば足さない
  - オペランドの形（`+r`、`=r`、`r`、`=m`、`+m`、`m`）と `must {}` の有無によらず、全てのオペランド付きの `__asm__` が同じ制約文字列を通る

## 挙動の変化

- x86のオペランド付きの `__asm__` の前後で、LLVMはフラグの値を使い回さなくなる
  - `__asm__` の後に比較の命令が増えることがある
  - 修正前にフラグを使い回していたコードは、AMDのZen系やIntelのAtom系などのCPUで誤った分岐をしていた
- AArch64、32ビットのARM、wasmの出力は変わらない

## 既知の制限

- AArch64では、条件フラグ（NZCV）のクロバー `~{cc}` を付けていない
  - オペランドの無い `__asm__` に付けている3つは、x86のレジスタの名前で、AArch64では効かない
  - `adds` や `cmp` などのフラグを書き換える命令を `__asm__` に書くと、LLVMが `__asm__` をまたいでフラグを使い回しうる
  - GCCとClangもAArch64では暗黙に付けないが、Cmには利用者がクロバーを書く構文が無い
  - `apple-m1`、`cortex-a72`、`generic` 向けに試した範囲では、ループの数え下げが `__asm__` の前に来るコードにならなかったため、本変更には含めない

## テスト計画

- 回帰テスト `tests/regression/llvm/asm_test.cpp`（ケースは `tests/regression/cases/llvm/asmflags.cm`）
  - `OperandAsmClobbersFlagsOnX86`: x86の3つのターゲットで、オペランドの各形（`+r`、`=r`、`r`、`+m`、`must {}` の中）の `__asm__` の制約に3つのクロバーが付く
  - `LoopBranchDoesNotReadFlagsWrittenByAsm`: jit -O3 と同じ最適化とコード生成を `znver3`、`znver4`、`tremont` 向けに行い、ループの条件分岐が `__asm__` の書いたフラグを読まない
  - どちらもホストのCPUとアーキテクチャに依らず実行でき、修正前のコードで失敗することを確かめる
- 統合テスト `tests/llvm/asm/flags.cm`
  - ループの中の読み書きのオペランド、ループの中の読み込みだけのオペランド、`__asm__` の前に計算した比較で後から分岐する形を、x86_64とarm64で同じ期待値で実行する
  - 修正前の版がAMDのZen系やIntelのAtom系などに向けて出すコードでは、`count_up` のループが終わらない
- 既存の `tests/llvm/asm/generic/function.cm` が、CIのx86_64の `jit -O3` で時間内に終わる
