# インラインアセンブリのlowering

Cmのインラインアセンブリは、`__asm__("...")` に単一の文字列リテラルとしてアセンブリコードとCm独自のオペランド記法 `${制約:変数名}` を書き、HIR loweringで記法を `$N` 番号へ展開、MIRでは最適化から隔離される専用の `Asm` 文として保持し、LLVMコード生成（`convertAsmStatement`）でGCC互換の制約文字列を組み立てて `llvm::InlineAsm` の呼び出しに変換する設計である。
本書は表層構文からHIR/MIRでの表現、LLVM `InlineAsm` への変換アルゴリズム（制約の並べ替え・オペランド番号の再マッピング・clobberの自動付与・レジスタ非リマップ方針）、x86_64/arm64のアーキテクチャ差、`runtime/asm.c` が提供するランタイム関数、jitでの動作までを記述する。

## 概要

対象はnative/jit（LLVMバックエンド）のみで、js/ts/wasm/svターゲットではインラインアセンブリは使用できない（svでのエラー確定は `tests/regression/cases/sv/errors/sv007_inline_asm.cm`）。
表層構文は関数呼び出しの形をした組み込み `__asm__`（後方互換の別名 `__llvm__`）で、引数はちょうど1つの文字列リテラルでなければならない（`src/internal/types/checking/call/function.cpp:102-195` が検査する）。
型検査はオペランドの名前も解決し、存在しない名前・フィールドや式・関数名・空の制約・定数でない `${NAME}` をソースの位置つきのエラーにする（`tests/common/errors/asm/`）。
名前空間の中で修飾せずに書いた名前は、型検査が解決した修飾名（`hw::K` など）へ命令列を書き換え、後段のHIR・MIRが同じ名前で解決する（回帰: `tests/llvm/asm/namespace-operand.cm`）。
ラムダの中のレジスタ・メモリのオペランドに書いた外側の関数の変数は、キャプチャの解析（`src/internal/types/checking/expr/lambda.cpp` の `collect_asm_operands`）が識別子と同じくキャプチャへ加え、`=`・`+` の制約は値キャプチャへの書き込みとして拒否する（回帰: `tests/llvm/asm/lambda-capture.cm`）。
グローバル変数はオペランドだけではキャプチャへ加えないが、`=`・`+` の制約は書き込みとして記録する。
本体の式でも読まれて値キャプチャになった場合（#399）は、代入と同じく値キャプチャへの書き込みとして拒否する（回帰: `AsmOperandInLambdaRejectsOuterImmediateAndWrite`、`tests/common/errors/asm/lambda-global-write.cm`）。
外側の関数の定数はキャプチャでコンパイル時の値を渡せないため、ラムダの中で即値（`i`・`n`）や `${NAME}` の埋め込みに使うと型検査がエラーにする（`tests/common/errors/asm/lambda-outer-constant.cm`）。
複数行のコードはバッククォートのraw文字列で書ける（`tests/uefi/uefi_compile/asm/scratch-reg.cm`）。
アーキテクチャごとの命令の違いはプリプロセッサの `#ifdef __x86_64__` / `#ifdef __ARM64__` で分岐する（`tests/llvm/asm/asm_basic.cm` ほかテストスイート全体がこの形をとる）。

```cm
// tests/llvm/asm/llvm_input_output.cm より
const int val = 50;
__asm__("addl $$10, ${+r:val}");   // +r: 読み書きレジスタ、$$10 は即値10
println(val);  // 60

const int orig = 42;
const int copy = 0;
__asm__("movl ${r:orig}, ${=r:copy}");  // r: 入力、=r: 出力
println(copy);  // 42
```

パイプラインは AST（`CallExpr`）→ HIR（`HirAsm`）→ MIR（`MirStatement::Asm` + `AsmData`）→ LLVM（`InlineAsm` を呼ぶ `CallInst`）と流れ、native（オブジェクト出力+リンク）とjit（LLJIT）は同一の `MIRToLLVM::convertAsmStatement` を共有する。
MIR最適化パスでのAsm文と出力オペランド変数の隔離（`no_opt` と定数・コピー追跡からの除外）は [MIR設計](../pipeline/mir-design.md) の不変条件節を参照。

## データ構造とアルゴリズム

### HIR lowering: `${制約:変数名}` の番号化

`src/internal/hir/lowering/stmt.cpp:609-670` が `__asm__` / `__llvm__` の呼び出し式を検出し、共通の解析 `inlineasm::find_placeholders`（`src/internal/base/inlineasm/operand.hpp`）で取り出した `${制約:変数名}` を `$N` へ置換しながら `HirAsm::operands` に `AsmOperand{constraint, var_name}` を積む。
`$$`（`$` のエスケープ）は読み飛ばし、`__asm__` 文の位置（`Span`）をHIRの文へ引き継ぐ。
同じ変数名かつ同じ制約の再出現は既存のオペランド番号を再利用し、同じ変数でも制約が異なれば別オペランドとして登録する（`${r:x}` と `${=r:x}` は別番号になる）。
コロンを含まない `${NAME}` はこの段階では素通しされ、MIR loweringでconst定数の即値へ展開される。
`HirAsm::is_must` は常にtrueに設定され、生成コードが「実行される」ことを保証する側に倒している。

### MIR: `AsmData` と定数展開

MIRの文は `MirStatement::Kind::Asm` で表され、データは `src/internal/mir/nodes.hpp:302-307` の `AsmData` が持つ。

```cpp
struct AsmData {
    std::string code;                     // $N 番号化済みのasmコード
    bool is_must;                         // must修飾（最適化抑制）
    std::vector<std::string> clobbers;
    std::vector<MirAsmOperand> operands;  // 制約 + LocalId または定数値
};
```

`MirAsmOperand` は制約文字列（`"+r"`, `"=r"`, `"r"`, `"m"`, `"i"`, `"n"` 等）と、変数参照（`local_id`）か定数（`is_constant` + `const_value`）のどちらかを持つ。
`src/internal/mir/lowering/stmt/asm.cpp` のloweringは2つの解決を行う: (1) コード文字列中の `${CONST_NAME}` をconst定数テーブルから引いて `$$0x<hex>` 形式の即値リテラルへ展開する（`tests/llvm/asm/asm_const_expand.cm` が回帰）、(2) `i`/`n` 制約のオペランドはmacro/const定数を優先解決して `const_value` 化し、それ以外は変数名を `LocalId` へ解決する。
どちらも解決できない名前は捨てずに `__asm__` 文の位置つきのエラーにする（捨てると後ろのオペランドの番号がずれ、`+r` の入力側の番号へ黙って結び付くため。回帰は `tests/regression/mir_lowering_test.cpp` の `AsmUnresolvedOperandIsReportedNotDropped`）。
型検査は名前空間の修飾名への書き換えとラムダのキャプチャを含めて同じ名前を同じ実体へ解決し、解決できない名前を先に拒否するので、これは型検査を経ない経路（MIRを直接組み立てる回帰テストなど）の防御である。
ジェネリック関数の中で型引数に依存する定数（`__sizeof__(T)` の値と、それを使って計算した `const`）を即値や `${NAME}` の埋め込みに使うと、位置つきのエラーにする。
原本での値は暫定値で、単相化は文の中の定数を特殊化ごとに置き換えるが命令列に埋め込んだ即値は置き換えないため、黙って全ての特殊化が同じ値を使うのを防ぐ。
依存する定数は `lower_let`（`src/internal/mir/lowering/stmt/let.cpp`）が `LoweringContext::type_dependent_consts` に記録し、レジスタのオペランド（`${r:SZ}`）は実行時の値を渡すので受理する（回帰は `AsmTypeDependentConstantIsNotImmediate` と `tests/common/errors/asm/generic-immediate.cm`）。

```cm
// tests/llvm/asm/asm_immediate.cm より: i制約でmacro定数を即値として埋め込む
macro int CONST_42 = 42;
const int result1 = 0;
__asm__("movl ${i:CONST_42}, ${=r:result1}");  // result1 == 42
```

`clobbers` フィールドはIR上の拡張点として存在するが、表層構文からの明示指定経路はなく、後述のコード生成段の自動付与が安全性を担う。

### LLVM変換: `convertAsmStatement`

`src/internal/codegen/llvm/core/statement/asm.cpp` の `convertAsmStatement` が `AsmData` を `llvm::InlineAsm::get(funcTy, code, constraints, hasSideEffects)` への `CreateCall` に変換する。
オペランドなしの場合は制約を `"~{memory},~{dirflag},~{fpsr},~{flags}"` と直書きのレジスタのclobber（後述の5と同じ規則）・`hasSideEffects=true` で発行し、`is_must` なら空asmのコンパイラバリアを前後に挿入して、`must { __asm__("hlt"); }` のような文の後続をLLVMが到達不能と誤判定してループごと消す最適化を阻止する（ハードウェアfenceでなくコンパイラバリアなのは、UEFIベアメタルで `mfence` がGPFを起こしうるため）。

オペランドありの場合のアルゴリズムは以下の順で進む。

1. **オペランド分類**: 制約の先頭文字で出力（`=`/`+`）と純粋入力に分け、`m` を含むものはメモリ制約として区別する。`+r` はtied入力として入力列にも積む。値は置き場所（alloca・グローバル変数）を持つ変数だけを `volatile load` で読み、置き場所を持たないSSAの値はそのまま渡す。`m` 系は置き場所のポインタを渡し、置き場所を持たない値には一時的なallocaを関数のエントリブロックに作って渡す（ループ内でスタックが伸びないようにする）。`__asm__` が書き込む仮引数（`=`・`+`）とメモリのオペランド（`m`）の仮引数は関数の入口でallocaへ写し（判定は `inlineasm::constraint_needs_storage`）、入力だけの `r`・`g` の仮引数は写さずにLLVMの引数の値をそのまま渡すため、ポインタ型の仮引数の `r` はポインタの値（アドレス）、`m` は仮引数の置き場所になる（回帰: `tests/llvm/asm/pointer-param.cm`）。入力だけの仮引数まで写すと、入出力用の小さな関数（`outb` 等）がスタックを使い、ベアメタルではレッドゾーンへ書いてから読み直すコードになる。関数を代入したローカル変数は `locals` が関数（`llvm::Function`）そのものに置き換わるため、置き場所とみなさず関数のアドレスを渡す（回帰: `tests/llvm/asm/fnptr-local.cm`）。プリミティブ型へのimplのメソッドの `self` は、MIRでは値の在りかを指すポインタ（`*long` 等）だが言語の上では値のため、指す先を置き場所として値を読み、書き込みは指す先へ格納して `locals` の対応を変えない（回帰: `tests/llvm/asm/primitive-self.cm` と `LlvmAsmTest.PrimitiveSelfOperandPassesValue`）。
2. **入力列の結合順序**: 純粋入力 → tied入力 → メモリ出力ポインタの順で `CreateCall` の引数列を作り、制約文字列側も同じ順序で組み立てて対応を保つ。
3. **制約文字列のLLVM形式化**: 出力制約（`=r`、`+r` は `=r` に正規化）を先頭に置き、続けて入力制約を並べる。`+r` の入力側は出力番号を参照するtied制約（`"0"` 等）に、`m` 系は間接メモリ `"*m"` に変換する。`=m`/`+m` はLLVMでは出力でなく「ポインタを渡す入力」なので出力制約から除外して入力末尾に回す。
4. **オペランド番号の再マッピング**: 出力先行の並べ替えで `$N` の意味が変わるため、`$N → __TMP_N__ → $REMAP[N]` の2段階置換で番号を振り直す。1段階置換だと `$0→$1` と `$1→$0` の交差で衝突するための設計であり、`$$N`（即値エスケープ）はスキップする。
5. **clobberの付与**: `is_must` なら `~{memory}` を自動追加し、x86のターゲット（`llvm::Triple::isX86()`）ではオペランドなしの場合と同じ `~{dirflag}`・`~{fpsr}`・`~{flags}` を追加する。さらにasmコード中のハードコードレジスタ表記を `inlineasm::append_clobber_constraints`（`src/internal/base/inlineasm/scan.hpp`）で検出して `~{rax}` 形式のclobberを自動追加する。
   - フラグのclobberは、asmが条件フラグ（EFLAGS）を書き換えうることをLLVMへ伝える（GCCとClangがx86のインラインアセンブリに必ず付けるものと同じ）。無いとLLVMはループの数え下げの `dec` や比較をasmの前へ移し、asmが書き換えたフラグで分岐する（AMDのZen系やIntelのAtom系などの命令スケジューリングで、ループが終わらなくなった）。
   - レジスタのclobberは、x86_64では `rax`〜`rbp`・`r8`〜`r15` の8/16/32/64bitの全ての別名（`%r8d`・`%sil`・`%ah` 等）を64bit名へ正規化し（`rsp`・`rip` は対象外）、AArch64では `xN`・`wN`・`lr`・`ip0`・`ip1` を `xN` へ正規化する（`x29`・`sp`・ゼロレジスタと、Apple系・Windows系の `x18` は対象外）。注釈の中の名前は数えず、32bit ARMは検出しない。これはLLVMのインライン展開時にスクラッチ利用中のレジスタ値が再利用される破壊を防ぐ。入出力オペランドと重複するclobberはLLVM側が無視するため除外処理は不要である。
6. **結果の書き戻し**: 出力が1個なら戻り値をそのまま、複数なら構造体戻り値から `extractvalue` で取り出し、各出力変数へ `volatile store` する。書き戻した変数は `allocatedLocals` に登録され、後続の読み取りが `volatile load` になることでLLVMのキャッシュを防ぐ。`*m` 制約の引数には `elementtype` 属性を付与する（LLVMの間接メモリ制約の要件）。

### レジスタ非リマップ方針

`convertAsmStatement` はasmコード中のレジスタ名を一切書き換えない。
`%rdi`/`%rsi` 等はSystem V ABIの引数レジスタであると同時に汎用スクラッチレジスタとしても使われるため、ターゲットABI（例: UEFIのMicrosoft x64）に合わせた一律の自動リマップは、スクラッチ用途のコードを壊してカーネルクラッシュを引き起こす。
ABI引数を参照したい場合はレジスタ名を直書きせず `${r:引数名}` でLLVMのレジスタアロケータに割り当てを委ねるのが正しい書き方であり、この方針の回帰テストが `tests/uefi/uefi_compile/asm/scratch-reg.cm` である。
ただし後述のプロローグ無しの関数では、UEFI向けに `%rdi`・`%rsi` を `%rcx`・`%rdx` へ置き換える従来の文字列置換が残っている（#798）。

```cm
// %rdiをABI引数でなくスクラッチとして使う（リマップされないことが前提）
export ulong read_byte(ulong addr) {
    const ulong result = 0;
    __asm__(`
        movq ${r:addr}, %rdi;
        xorq %rax, %rax;
        movb (%rdi), %al;
        movq %rax, ${=r:result}
    `);
    return result;
}
```

### プロローグ無しの関数（naked）

本体が `__asm__` 文だけで、命令の位置に戻り命令を含む関数は、LLVMの `naked` 属性を付けてプロローグ・エピローグ無しで出力する（判定は `src/internal/codegen/llvm/core/translate/signature.cpp`、変換は `translate/naked.cpp` の `convertNakedFunction`）。

- 戻り命令の判定は `inlineasm::has_return_instruction` が行い、命令列を改行とターゲットの文の区切りで文に分け、注釈を除き、先頭のラベルと接頭辞（`rep`・`lock` 等）を読み飛ばした最初の語だけを見る
  - x86_64は `#`・`//` が注釈で `;` が文の区切り、戻り命令は `ret`・`retq`・`retl`・`retw` と `iret` 系
  - AArch64は `ret`・`retaa`・`retab`・`eret` 系が戻り命令で、ELFでは `//` が注釈で `;` が文の区切り、Apple系では `;`・`//` が注釈で `%%` が文の区切り
  - 文字定数（`'#'` と閉じる引用符の無い `'#`）と文字列（`"..."`）の中の注釈記号と区切り記号は数えない（`movb $$'#', %cl` の `%cl` のクロバーと、同じ行の `ret` を見落とさないため。回帰: `LlvmAsmTest.QuotedHashDoesNotHideRegistersOrReturn`）
  - 32bit ARMは判定せず、常に通常の関数として出力する
  - ラベル名や注釈に `ret` を含むだけの関数は通常の関数になる（回帰: `tests/llvm/asm/ret-label.cm`）
- オペランドはLLVMの制約を使わず、変数が何番目の仮引数かから呼び出し規約で求めた引数レジスタの名前へ直接置き換える（`inlineasm::assign_arguments`、`src/internal/base/inlineasm/abi.hpp`）
  - System V は `rdi`・`rsi`・`rdx`・`rcx`・`r8`・`r9`、Win64（UEFI）は位置ごとに `rcx`・`rdx`・`r8`・`r9`、AArch64は `x0`〜`x7`（構造体の戻り値の隠し引数は `x8`）
  - レジスタ名は仮引数の型の幅に合わせ（`int` は `%edi`・`w0`）、`i`・`n` 制約の定数は即値として埋め込む
  - 仮引数ではない変数、スタックで渡される仮引数、浮動小数点数の仮引数、構造体の仮引数とそれより後ろの仮引数、`r`・`g` 以外の制約は、関数名とオペランドを示すエラーで生成を止める（回帰: `tests/llvm/asm/naked-global-operand.cm`、`tests/uefi/uefi_compile/asm/naked-stack-param.cm`、`tests/baremetal/errors/naked/stack-param.cm`）
  - 従来は N 番目のオペランドを System V の N 番目の引数レジスタへ置き換えていたため、オペランドの出現順が仮引数の順と違うと別の引数を読み書きしていた（回帰: `tests/llvm/asm/naked-operand-order.cm`）
- エラーはコード生成段の例外 `CodegenSourceError`（`src/internal/codegen/llvm/core/mir_to_llvm.hpp`）で報告し、関数の変換を監視する処理が無限ループの検出として扱う `std::runtime_error` と区別する

### アーキテクチャ差（x86_64 / arm64）

- asmコードはターゲットのGAS構文をそのまま書く: x86_64はAT&T構文でレジスタに `%`・即値に `$$`（LLVMの `$` エスケープ）、arm64はレジスタ名を素で書き即値は `#` を使う（`addl $$10, ${+r:x}` vs `add ${+r:x}, ${+r:x}, #10`）。
- AArch64ターゲットでは、32bit以下の整数型のレジスタオペランドに `:w` 修飾子（`${N:w}`）を自動付与し、LLVMが64bitのxレジスタでなくwレジスタを割り当てるよう強制する。x86_64ではこの処理は行わない。
- ハードコードレジスタの自動clobber検出はx86_64とAArch64を対象とし、32bit ARM（`baremetal-arm`）と浮動小数点数・ベクトルのレジスタは対象外である。
- 条件フラグのclobberはx86のレジスタ名（`~{flags}` 等）だけで、AArch64の条件フラグ（NZCV）を表す `~{cc}` はどちらの経路でも付けない。arm64で `adds` や `cmp` などフラグを書き換える命令をasmに書くと、LLVMがasmをまたいでフラグを使い回しうる（GCCとClangもAArch64では暗黙に付けない）。
- `${CONST_NAME}` 展開は `$$0x<hex>` 形式を生成するため、x86_64（およびUEFI）向けの即値記法である。
- ターゲット判定は `module->getTargetTriple()` を `inlineasm::target_from_triple`（`src/internal/base/inlineasm/target.hpp`）で分類して行い、native/jit/クロスコンパイルのいずれでも同じ分岐が働く。ただしオペランドありのasmの条件フラグのclobberだけは `llvm::Triple::isX86()` で判定する（32bitのx86も対象になるが、Cmに32bitのx86のターゲットは無いため、対応するターゲットでは2つの判定は一致する）。

## 実装箇所

| 役割 | ファイル |
|---|---|
| 命令列の解析（`${...}`・戻り命令・直書きレジスタ・呼び出し規約） | `src/internal/base/inlineasm/`（`operand.hpp`・`scan.hpp`・`abi.hpp`・`target.hpp`） |
| `__asm__` 引数の型検査・オペランド名の解決と診断・修飾名への書き換え | `src/internal/types/checking/call/function.cpp:102-195` |
| ラムダの中のオペランドのキャプチャ | `src/internal/types/checking/expr/lambda.cpp`（`collect_asm_operands`） |
| HIR文ノード（`HirAsm`: code/is_must/clobbers/operands） | `src/internal/hir/nodes.hpp:334-338` |
| `${制約:変数}` → `$N` 展開とオペランド重複排除 | `src/internal/hir/lowering/stmt.cpp:609-670` |
| MIR文表現（`AsmData`, `MirAsmOperand`, ファクトリ `asm_stmt`） | `src/internal/mir/nodes.hpp:297-320`, `nodes.cpp:228` |
| MIR lowering（`${CONST}` 即値展開・i/n制約の定数解決・LocalId解決・未解決と型引数に依存する即値の診断） | `src/internal/mir/lowering/stmt/asm.cpp` |
| 型引数に依存する定数の記録 | `src/internal/mir/lowering/stmt/let.cpp`（`depends_on_type_param`）、`context.hpp`（`type_dependent_consts`） |
| Asm文を保持したまま複製するパス（インライン化・ループ展開・単相化） | `src/internal/mir/passes/interprocedural/inlining.cpp:250`, `passes/loop/const_unroll.cpp:89`, `lowering/monomorphization_utils.cpp:107` |
| LLVM `InlineAsm` 変換本体 | `src/internal/codegen/llvm/core/statement/asm.cpp` |
| プロローグ無しの関数の判定と変換 | `src/internal/codegen/llvm/core/translate/signature.cpp`, `translate/naked.cpp` |
| `__asm__` が書き込む仮引数とメモリのオペランドの仮引数のallocaへの退避 | `src/internal/codegen/llvm/core/translate/function.cpp:183-202` |
| 変換ディスパッチ（`MirStatement::Asm` ケース） | `src/internal/codegen/llvm/core/statement.cpp:59` |
| ランタイム補助関数（`cm_asm_*`） | `src/internal/codegen/llvm/native/runtime/asm.c`（`runtime.c` 経由で `cm_runtime.o` に含まれる） |
| jit実行エンジン（同一IRをLLJITで実行、AsmParser初期化） | `src/internal/codegen/llvm/jit/jit_engine.cpp:41-42,198` |
| MIRダンプでのAsm文表示 | `src/internal/mir/printer.cpp:290-320` |

### runtime/asm.c が提供するもの

`runtime/asm.c` はコンパイラが生成する `InlineAsm` とは独立の、C側で `__asm__ volatile` を使って実装されたランタイム関数群である。
`nop`/`pause`(`yield`)/`mfence`(`dmb sy`)/`sfence`/`lfence` に対応する `cm_asm_nop`・`cm_asm_pause`・`cm_asm_barrier`・`cm_asm_store_barrier`・`cm_asm_load_barrier`、算術検証用の `cm_asm_add`・`cm_asm_mul`、タイムスタンプの `cm_asm_rdtsc_low`（arm64では `cntvct_el0` を読む）、アーキテクチャ検出の `cm_asm_is_x86`・`cm_asm_is_arm64`、ポインタ入出力の `cm_asm_ptr`/`cm_asm_val`/`cm_asm_inout_*` 系を含む。
各関数はx86_64/arm64それぞれのアセンブリ実装と、その他アーキテクチャ向けのC実装フォールバックを持つため、どの環境でもリンク可能である。
これらは `extern "C"` 宣言によるFFIで呼び出す通常のランタイムシンボルであり、nativeでは `cm_runtime.o` のリンクで、jitではホストプロセス（cm本体にリンク済み）のシンボル解決で束縛される（解決経路は [FFIとextern宣言のlowering](ffi-extern.md) と同一）。

### jitでの動作

jit（`cm run`）はnativeと同一の `MIRToLLVM` でIRを生成するため、インラインアセンブリの変換経路・制約生成・リマップ処理に差はなく、機能制限もない。
LLJITがホストトリプル向けに機械語化する際にasm文字列をアセンブルするため、`jit_engine.cpp` の初期化で `InitializeNativeTargetAsmParser()` を呼んでいることが動作の前提である（エンジン全体は [LLJITエンジン](../codegen-jit/lljit-engine.md) を参照）。
ターゲットは常にホストなので、`#ifdef __x86_64__` / `#ifdef __ARM64__` の分岐は実行マシンのアーキテクチャで選択される。

## 落とし穴とケア

- **番号再マッピングの交差**: 制約並べ替え後の `$N` 置換を1段階で行うと `$0→$1` と `$1→$0` が衝突して誤ったオペランドを参照する。2段階置換（一時プレースホルダー経由）と `$$N` スキップを維持すること。
- **制約順序と引数順序の一致**: LLVMの制約文字列（出力→tied→入力→間接メモリ→clobber）と `CreateCall` の引数列（純粋入力→tied入力→メモリ出力ポインタ）の対応がずれると、コンパイルは通るのに別の変数へ読み書きするサイレント破壊になる。順序を変える変更は `tests/llvm/asm/llvm_constraints.cm`・`llvm_input_output.cm`・`llvm_plusm.cm`・`llvm_m_input.cm` で必ず検証する。
- **volatileの一貫性**: asmの入力ロード・出力ストアと、出力変数の後続読み取り（`allocatedLocals` 経由）はすべてvolatileでなければ、LLVMがasmを跨いで値をキャッシュし古い値を読む（回帰: `tests/llvm/asm/asm_volatile_opt.cm`、ループ不変扱いの誤りは `asm_licm_regression.cm`）。
- **自動リマップの禁止**: レジスタ名の自動書き換えを再導入すると、スクラッチ用途の `%rdi` 等を使うベアメタルコードが壊れる。ABI参照はオペランド記法で書かせる方針を崩さないこと（回帰: `tests/uefi/uefi_compile/asm/scratch-reg.cm`）。
- **制御フロー最適化との衝突**: `hlt` のような復帰しない命令を含むasmの後続コードをLLVMが削除しないよう、無オペランドasmの `hasSideEffects=true`・フラグclobber・`is_must` 時のコンパイラバリアを維持する（回帰: `tests/uefi/uefi_compile/bug/must-hlt.cm`、`bug/compiler-barrier.cm`）。
- **置き場所と値の区別**: `allocatedLocals` に無い変数（allocaへ写していない仮引数など）の値をアドレスとみなして読み込むと、ポインタ型の仮引数で指す先の値を読み、整数型の仮引数の `m` で検証エラーになる。読み込みは置き場所を持つ変数に限ること（回帰: `tests/llvm/asm/pointer-param.cm`）。関数を代入したローカル変数は `allocatedLocals` に残ったまま `locals` が `llvm::Function` に置き換わるため、関数を置き場所とみなさないこと（回帰: `tests/llvm/asm/fnptr-local.cm`）。逆に、プリミティブ型へのimplのメソッドの `self` はMIRの型がポインタでも値として読むこと（MIRの型だけで判定するとアドレスを渡す。回帰: `tests/llvm/asm/primitive-self.cm`）。
- **仮引数の退避の範囲**: allocaへ写す仮引数は書き込み（`=`・`+`）とメモリ（`m`）のオペランドに限ること。入力だけのオペランドまで写すと、最適化したビルドでも入出力用の小さな関数がスタックを読み書きする（回帰: `LlvmAsmTest.InputOnlyParamOperandIsNotSpilled`。判定規則の単体テストは `InlineAsmOperand.ConstraintNeedsStorage`）。
- **型検査と後段の名前の一致**: 型検査で受理した名前は、HIR・MIRでも同じ実体へ解決できなければならない。名前の解決規則（名前空間・ラムダのキャプチャ）を変えるときは、命令列の書き換え（`function.cpp`）とキャプチャの解析（`lambda.cpp`）も合わせて直すこと（回帰: `AsmNamespaceOperandUsesResolvedName`・`AsmOperandInLambdaCapturesOuterVariable`）。
- **ターゲットごとの構文**: 戻り命令や直書きレジスタの判定に文字列の部分一致を使うと、ラベル名・注釈・Apple系arm64の `;` 注釈で誤判定する。判定は `src/internal/base/inlineasm/scan.hpp` の文単位の解析に集約し、ターゲットの規則を変えるときは `tests/unit/inlineasm_test.cpp` を更新すること。
- **x86のフラグclobber**: オペランドありのasmからもx86のフラグclobberを外さないこと。外すと、命令の並びがCPUのスケジューリングのモデルで変わるため、AMDのZen系やIntelのAtom系などのホストのjitでだけループが終わらなくなり、IntelのCore系とXeon系のマシンやエミュレーションでは再現しない。回帰テストの `tests/regression/llvm/asm_test.cpp` は、`znver3`、`znver4`、`tremont` 向けのコードをホストに依らず検査し、オペランドの無いasmとプロローグ無しの関数のasmにもフラグのclobberが付くことを検査する（統合テストは `tests/llvm/asm/flags.cm`）。
- **`*m` 制約の `elementtype`**: 間接メモリ制約の引数に `elementtype` 属性を付け忘れるとLLVMのIR検証で落ちる。メモリ制約の追加箇所（純粋入力・tied入力・メモリ出力の3系統）すべてで属性付与が必要である。
- **MIRパスでの隔離**: 新しい最適化パスはAsm文の出力オペランド変数を値追跡から除外し、文複製時に `AsmData` 全体と `no_opt` を引き継ぐこと（詳細は [MIR設計](../pipeline/mir-design.md)）。
- **回帰テストの場所**: 統合テストは `tests/llvm/asm/`（`make test-llvm`、jit側は `cm run` 経由の共通スイート）、オペランドの名前のエラーは `tests/common/errors/asm/`、ベアメタルは `tests/uefi/uefi_compile/` と `tests/baremetal/errors/naked/`、命令列の解析の単体テストは `tests/unit/inlineasm_test.cpp`、型検査とMIRへの変換の診断の文言は `tests/regression/mir_lowering_test.cpp` の `Asm*`、LLVM IRの制約と生成コードは `tests/regression/llvm/asm_test.cpp`（ケースは `tests/regression/cases/llvm/asm*.cm`）、非対応ターゲットのエラー確定は `tests/regression/cases/sv/errors/sv007_inline_asm.cm` にある。
- **エラーテストの判定**: ランナーは `.error` のテストを終了コードだけで合否にし、文言を比べない。`llvm-baremetal` のエラーテストは `baremetal-x86` の結果だけで判定する（x86で誤って受理したコードが `baremetal-arm` のアセンブルで失敗して合格扱いになるのを防ぐ）。文言は回帰テストで照合すること。

## 関連資料

- [MIR設計](../pipeline/mir-design.md) — Asm文の `no_opt` 不変条件と最適化パスからの隔離
- [FFIとextern宣言のlowering](ffi-extern.md) — `cm_asm_*` を含むランタイムシンボルのnative/jit解決経路
- [LLJITエンジン](../codegen-jit/lljit-engine.md) — jit実行の初期化とシンボル解決
- [コンパイルパイプライン全体像](../pipeline/overview.md)
- [インラインアセンブリのオペランド解決とプロローグ無し関数の引数レジスタ](../../design/v0.18.0/inline-asm-operands-and-naked.md) — 本書の命令列の解析・プロローグ無しの関数の設計判断
- [言語仕様 10.20節](../../design/CANONICAL_SPEC.md) — オペランドの名前の解決・オペランドが渡す値・プロローグ無しの関数の言語仕様としての規則
- チュートリアル: `docs/tutorials/ja/advanced/inline-asm.md`
