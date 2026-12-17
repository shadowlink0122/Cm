# 配列・スライスの境界検査ポリシー

Cmの境界検査は「既定は無検査（性能優先）、`--sanitize=bounds`指定時は全実行系で統一トラップ」という二段構えを取る。スライスはランタイム関数呼び出し越しのアクセスでありLLVMの静的境界検査が届かないため、MIRレベルの計装パス`instrument_bounds_checks`が添字アクセス呼び出しの直前へ`0 <= index < len`の検査を挿入し、違反時は`cm_bounds_error`が統一メッセージ・終了コード1で停止する。固定長配列はLLVMの`BoundsCheckingPass`が補完する。

## 概要

既定ビルドでは、スライスの境界外アクセス（負の添字とNULLスライスを含む）はランタイム関数側の代替値に委ねられ、読みは要素型のゼロ値、書き込みは無害なno-opになる。
native/jitとwasmは共通コア（`src/internal/codegen/common/runtime/slice_core.inc`）の次の規約に従う。

- スカラ・ポインタ・文字列要素の読み（`cm_slice_get_i32`等のスカラget、`cm_slice_get_ptr`）: 範囲外で0/NULLを返す。
- 構造体・ユニオン・固定長配列などインラインで格納されるblob要素の読み（`cm_slice_elem_ptr_for_load`）: 範囲内は実要素のアドレスを返し、範囲外では呼び出しごとにゼロで埋め直した代替領域のアドレスを返す。呼び出し側のデリファレンスは要素型のゼロ値を読む。
- 要素への格納（`cm_slice_elem_ptr_for_store`）: 範囲内は実要素のアドレスを返し、範囲外では書き捨ての代替領域（シンク）のアドレスを返す。格納はスライスの実体に届かず、長さも変わらない。
- 内側スライスを経由する格納（`cm_slice_subslice_ref_for_store`）: 範囲外では呼び出しごとにリセットされる空のダミーヘッダを返し、後続の内側への格納もシンクへ吸収させる。
- `cm_slice_delete`: 範囲外は何もしない。

低水準の`cm_slice_get_element_ptr`は範囲外でNULLを返すが、MIR loweringはこの関数を直接は呼ばず、読み用と格納用の関数を経由する（NULLをそのままデリファレンスする経路を作らないため）。
読み用の代替領域を呼び出しごとにゼロへ戻すのは、要素の場所化（メンバ読みやメソッドのレシーバ）が同じ領域へ書き込むことがあり、その書き込みを後続の範囲外読みへ漏らさないためである。
jsバックエンドは同じ規約を`__cm_slice_load_ptr`/`__cm_slice_store_ptr`で実現し、範囲外では要素型のゼロ値を1つ持つ使い捨ての配列を指すポインタを返す。
この既定挙動には検査コストが無い代わりに、範囲外アクセスが「黙ってゼロ値を返す、または捨てられる」ことを許す。

`--sanitize=bounds`を指定すると、検査は2系統で挿入される。スライスはMIR計装パス（LLVMに依存しないため全実行系で同一動作）、固定長配列はLLVMの`BoundsCheckingPass`（alloca等の静的にサイズが分かるアクセスへのトラップ挿入）である。両者は補完関係にあり、`src/cmd/cm/build.cpp:671-673`のコメントがこの分担を明記している。

## データ構造とアルゴリズム

### 検査の挿入位置（MIR計装パス）

`--sanitize=bounds`時、MIR最適化の後に`instrument_bounds_checks`（`src/internal/mir/passes/instrumentation/bounds.cpp:173-180`）が全関数へ1回適用される。適用箇所は`src/cmd/cm/build.cpp:674-677`で、sv以外の全ターゲット（native/jit/wasm/js）が対象になる。

検査対象は「第0引数=スライス、第1引数=インデックス」契約のランタイム呼び出しで、名前で判定する（`bounds.cpp`の`is_indexed_slice_access`）:

```cpp
bool is_indexed_slice_access(const std::string& name) {
    if (name.rfind("cm_slice_get_", 0) == 0) {
        // subsliceは(start, end)の2インデックスで契約が異なるため対象外
        return name != "cm_slice_get_subslice";
    }
    // 読み・格納経路の要素ポインタ取得も契約（第0引数=スライス、第1引数=インデックス）が同じ検査対象
    if (name == "cm_slice_elem_ptr_for_load" || name == "cm_slice_elem_ptr_for_store" ||
        name == "cm_slice_subslice_ref_for_store") {
        return true;
    }
    return name == "cm_slice_delete";
}
```

これにより添字読み（`cm_slice_get_i32`等のスカラgetと、blob要素の`cm_slice_elem_ptr_for_load`）、格納（`cm_slice_elem_ptr_for_store`と`cm_slice_subslice_ref_for_store`）、`delete`が検査される。
読み書きどちらも要素アクセスは必ずこれらの`Call`ターミネータを経由するため、MIRでの呼び出し前検査が「添字アクセスの検査挿入位置」として網羅的に機能する。
既定ビルドではゼロ値やno-opになる範囲外アクセスも、sanitize有効時は代替領域へ到達する前に`cm_bounds_error`で停止する。

挿入されるCFGはブロック分割方式で、`bounds.cpp:1-8`のコメントどおり次の形になる。

```
B:    ...既存文...; Call cm_slice_len(slice) -> len_local, success=B1
B1:   t1 = Lt(index, 0);   SwitchInt(t1, {0 -> B2}, otherwise -> ERR)
B2:   t2 = Lt(index, len); SwitchInt(t2, {0 -> ERR}, otherwise -> CONT)
CONT: 元のスライスアクセス呼び出し
ERR:  Call cm_bounds_error(index, len) -> Unreachable
```

実装は`bounds.cpp:71-171`で、`cm_slice_len`呼び出しの挿入（:117-128）、負判定（:130-146）、範囲判定（:148-162）、エラーブロック生成（:50-67）から成る。インデックスが符号なし定数で負になり得ない場合も一律に検査する（単純さ優先、`bounds.cpp:8`）。

### トラップの実装

`cm_bounds_error`はランタイムのnoreturn関数で、`src/internal/codegen/llvm/native/runtime/print.c:261-266`:

```c
__attribute__((noreturn)) void cm_bounds_error(long long index, long long len) {
    printf("error: index out of bounds: index %lld, length %lld\n", index, len);
    fflush(stdout);
    exit(1);
}
```

wasmランタイムにも同名関数があり（`src/internal/codegen/llvm/wasm/runtime/core.c:118`）、全実行系で同一メッセージ・終了コード1に統一されている。シグナルではなくメッセージ付きの正常系exitであるため、テストハーネスが出力を検証できる。

### 固定長配列（LLVM BoundsCheckingPass）

固定長配列（alloca上の`[N x T]`）へのアクセスはGEPとして静的にサイズが見えるため、LLVMの`BoundsCheckingPass`で検査する。nativeでは`instrumentSanitizers`（`src/internal/codegen/llvm/native/codegen.cpp:945-990`）が`options.sanitizeBounds`のときパスを追加し、JITでは`JITEngine::execute`が最適化後に同じパスを適用する（`src/internal/codegen/llvm/jit/jit_engine.cpp:222-237`）。違反時は`llvm.trap`による即時停止で、ランタイム関数を必要としないためnative/jit両対応である。

スライスがこのパスの対象外である理由は、データバッファが`cm_alloc`による不透明なヒープ確保であり、アクセスが関数呼び出し越しのためLLVMから割り当てサイズが見えないことにある。この「見えない」領域をMIR計装パスが埋める、という役割分担である。

### オプションの流れとO0/O2の扱い

- CLIパース: `--sanitize=`の有効値は`{"address","thread","memory","bounds","undefined"}`（`src/cmd/cm/options.cpp:28-31`）。
- native AOT: `sanitizeBounds`フラグ設定は`src/cmd/cm/backend/llvm.cpp:117-125`。
- JIT: `cm run`は`opts.sanitizers`から`bounds`を検出して`JITEngine::execute`へ渡す（`src/cmd/cm/backend/run.cpp:112-117, :141-143`）。JITはプロセス内実行のためASan等のランタイム後付けが不可能であり、`bounds`/`undefined`のみ許可される（`src/cmd/cm/build.cpp:649-655`）。
- 最適化レベルとの関係: 検査挿入は`--sanitize=bounds`の有無だけで決まり、O0/O2いずれでも既定ビルドには検査コードが一切入らない（性能への影響ゼロ）。sanitize有効時は、MIR計装がMIR最適化後に適用され（`build.cpp:667-677`）、JITのLLVMパスも`optimizeModule`の後に適用される（`jit_engine.cpp:220-237`）ため、最適化が検査を除去してしまうことはない。

## 実装箇所

| ファイル | 役割 |
|---|---|
| src/internal/mir/passes/instrumentation/bounds.cpp | スライスアクセスへのMIRレベル境界検査挿入パス |
| src/internal/mir/passes/instrumentation/bounds.hpp | パスのインターフェイス（`instrument_bounds_checks`） |
| src/cmd/cm/build.cpp:667-677 | sanitize検証と計装パスの適用（MIR最適化後・コード生成前） |
| src/internal/codegen/llvm/native/runtime/print.c:261-266 | `cm_bounds_error`トラップ関数（native/jit） |
| src/internal/codegen/llvm/native/codegen.cpp:945-990 | 固定長配列向け`BoundsCheckingPass`の適用（native AOT） |
| src/internal/codegen/llvm/jit/jit_engine.cpp:183-237 | JITでの`BoundsCheckingPass`適用（`sanitizeBounds`引数） |
| src/cmd/cm/options.cpp:28-31 | `--sanitize=`の有効値定義 |
| src/cmd/cm/backend/llvm.cpp:117-125 / run.cpp:112-143 | AOT/JITそれぞれへのフラグ伝搬 |
| src/internal/codegen/common/runtime/slice_core.inc | 既定ビルドの範囲外挙動（スカラgetの0/NULL、`cm_slice_elem_ptr_for_load`のゼロ埋め領域、`cm_slice_elem_ptr_for_store`のシンク） |
| src/internal/mir/lowering/expr/access.cpp / expr/slice.cpp / expr/binary.cpp | blob要素の読み・`pop()`・格納を読み用／格納用の要素ポインタ取得へ低下 |
| src/internal/codegen/js/emit/runtime.cpp | jsの`__cm_slice_load_ptr`/`__cm_slice_store_ptr`（範囲外はゼロ値の使い捨て要素） |

## 落とし穴とケア

- 防ぐバグのクラス: 境界外アクセスの挙動がバックエンドごとに分裂する問題と、「範囲外読みが黙ってゼロ値を返し計算が静かに壊れる」問題。前者は既定ビルドの規約（読みはゼロ値、書きはno-op）を全実行系でそろえることで防ぎ、後者はsanitize有効時に全実行系が同一メッセージのトラップで停止することで検出する。
- 要素ポインタをNULLのままデリファレンスさせない: 範囲外でNULLを返す`cm_slice_get_element_ptr`を読みや格納の低下に直接使うと、native/jitはSIGSEGVになり、wasmは線形メモリの番地0近傍を読み書きして値が後続の読みへ漏れる。blob要素を読む低下は`cm_slice_elem_ptr_for_load`、格納の低下は`cm_slice_elem_ptr_for_store`を使うこと。
- 代替領域のサイズは静的な要素サイズで決める: 読み用と格納用の要素ポインタ取得は、コンパイラが第3引数で渡す静的な要素サイズ（`layout::slice_elem_size_operand`）以上の領域を用意する。要素サイズを持たないNULLスライス（範囲外読みで得たゼロ値の構造体が持つスライスフィールドなど）でも、領域が要素より小さくならないようにするためである。ジェネリック関数の特殊化では、この定数を具体型のサイズで再計算する。
- 維持すべき不変条件: 添字1つを取る新しいスライスアクセス関数をランタイムへ追加するときは、`is_indexed_slice_access`の対象に含まれるか必ず確認すること。名前プレフィクス`cm_slice_get_`の規約に従えば自動で対象になるが、`cm_slice_elem_ptr_for_load`のようにプレフィクスの異なる関数は名前を明示して加える必要があり、契約が「第0引数=スライス、第1引数=インデックス」でない関数（subslice系）は明示的に除外する必要がある。
- 固定長配列を要素とするスライスの二重添字（`cells[i][j]`）は、要素ポインタ取得を通らず、コード生成がスライスのヘッダから直接アドレスを計算する。この経路は既定ビルドのゼロ値の規約の対象外で、範囲外の結果がバックエンドで異なる。
- 検査はMIRの`Call`ターミネータ名に基づくため、スライスアクセスをランタイム呼び出しを経ない形（直接GEP等）へ最適化・変更した場合、その経路は検査から漏れる。スライス要素アクセスは必ずランタイム関数経由という設計を崩さないこと。
- 固定長配列の`BoundsCheckingPass`は`llvm.trap`によるシグナル停止であり、スライスのメッセージ形式（`error: index out of bounds: ...`）とは出力が異なる。メッセージの完全統一は性能とランタイム依存のトレードオフとして未統一のままである。
- 既定ビルド（sanitize無効）の範囲外書き込みは代替領域へ吸収されるno-op、範囲外読みはゼロ値であり、どちらもクラッシュしない代わりにバグを隠す。境界起因が疑われる不具合の調査ではまず`--sanitize=bounds`を付けて再現すること。
- 回帰テスト: `tests/sanitize/cases/oob/`（`slice_read.cm`・`slice_write.cm`がスライス、`read.cm`・`write.cm`が固定長配列）を`tests/sanitize/run_tests.sh`が実行し、sanitize有効時のトラップメッセージと、無効時の既定挙動維持の両方を検証する。既定ビルドの規約は`tests/common/arrays/slice/`の`oob_read.cm`・`oob_write.cm`・`pop_empty.cm`（スカラ要素）と、`oob/`配下（構造体・ユニオン・ペイロード付きenum・固定長配列の各要素、空スライスの`pop()`、範囲外格納）が検証する。

## 関連資料

- [スライスのランタイム表現](runtime-representation.md) — 検査対象となるランタイム関数群の定義
- [境界チェック統一ポリシー設計文書（archive）](../../archive/v0.17.0/arrays-slices/bounds-checking-policy.md) — バックエンド分裂の調査記録と設計判断
