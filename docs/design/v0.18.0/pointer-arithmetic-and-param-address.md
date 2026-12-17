# ポインタ演算の型と刻み・符号なしの添字・仮引数のアドレス（#687, #786, #788, #789, #808, #817）

## 問題

ポインタの表をたどるコードや、バイト値の添字で変換表を引くコードなど、ベアメタルとUEFIのプログラムが多用する形で、診断なしに誤ったアドレスを読み書きしていた。

### ポインタと `long`・`ulong` の加減算、整数を左に書いた加算、ポインタどうしの差（#788）

- `p + j`（`long j`）が、進めたアドレスではなく途中のメモリの中身をポインタとして返していた
- `k + p` が `p + k` と違うアドレスになり、`e - p` は要素数ではなくバイト数の差になるか、jitとnativeで異常終了していた
- 原因は次のとおり
  1. MIR loweringの二項演算の結果型（`cm_binary_result_type`）が、型検査の決めた型を使わず整数の昇格規則で決まっていた
  2. その結果、`p + j` と `k + p` の一時変数が整数型に、`e - p` の一時変数がポインタ型になっていた
  3. コード生成は結果型がポインタでないため要素の大きさを掛けずにバイト単位で進め、さらにポインタ値を整数の一時変数へ格納するときにそのアドレスの中身を読み出していた
- jsは `long` の値（BigInt）をそのまま配列の位置に使い、`RangeError` で異常終了していた

### 符号なしの添字と変位（#789）

- `utiny b = 200` を添字にした `t.hi[b]` が、56バイト手前の別のフィールドを読み書きしていた
- 原因は、添字とポインタ演算の整数を64bitへ広げる処理が、型の符号を見ずに符号拡張していたことにある
  - 8bitと16bitの添字は拡張自体を省いており、`getelementptr` の符号付きの解釈に任されていた
  - 多次元の固定長配列では、`utiny` の添字と64bitの要素の大きさの掛け算でLLVM IRの検証に失敗していた

### ポインタへのポインタの刻み（#808）

- `int** pp` の `pp + 1` が4バイト、`void** vp` の `vp + 1` が1バイトしか進まなかった
- `pp[1]` は4バイトの位置から `int` として読み、`void**` の添字はコンパイラが異常終了していた
- 原因は次の2つである
  - 刻みを求める `getElementAllocSize` が、指す先がポインタのときに最も内側の型まで降りていた
  - MIRの射影の並び `[Deref, Index]` には2つの意味があり、コード生成がそれを区別していなかった
    - `p[i]`（ポインタの変数への添字）は「`p` から `i` 要素先」を意味し、`lower_index` が添字の射影に要素の型を付ける
    - `(*q)[i]`（デリファレンスした場所への添字）は「`*q` の `i` 番目」を意味し、添字の射影に型を付けない
    - コード生成は前者でもアドレスを `p` のまま、型だけを `*p` の要素へ1段降りて扱い、`int**` では `int` の刻みと読み出しに、`void**` では `void` の読み出しになっていた

### ポインタ型の仮引数への添字（#687）

- `long long_at(long* p, int i) { return p[i]; }` が、`i` 番目の要素ではなく `i × 4` バイト先を読んでいた
  - 要素が `long`、`utiny`、`short`、`double`、構造体のときに別の位置を読み、`int` のときだけ正しかった
  - 配列全体へのポインタの仮引数 `long[4]* out` を経由した `(*out)[1] = 7;` は、先頭の要素の上位32bitへ書き込んでいた
- 原因は次のとおり
  1. 本体で代入しない仮引数は、スタックへ置かれずに引数の値（`llvm::Argument`）のまま使われる
  2. `[Deref, Index]` の刻みを正しく決める分岐は、追跡中の型がポインタのときと、基底が読み出し命令の結果のときの2つだけだった
  3. 引数の値はどちらにも当たらず、刻みの型が既定の `i32` のまま `getelementptr` が作られていた
- `[Deref, Index]` の分類（#808）は基底の命令の種類によらず指す先の型で刻みを決めるため、同じ変更で直る

### jsのポインタの添字への `long`・`ulong` の値（#786）

- `ulong` のループ変数で `long* p` を `p[i]` と読む関数が、jsの `-O0` と `-O3` で `TypeError: Cannot mix BigInt and other types` になって異常終了していた
- 原因は、jsでは `long`・`ulong` の値がBigIntで表される一方、ポインタの位置（`__idx`）はNumberで、`p[i]` が `ptr.__arr[ptr.__idx + i]` の混在した足し算になっていたことにある
- リテラルで初期化した `long` の変数は、`-O0` ではNumberのまま渡り、`-O3` では定数の `2n` が埋め込まれるため、最適化レベルで結果が分かれていた

### 代入していない仮引数のアドレス（#817）

- 関数の本体で代入していない仮引数 `x` の `&x` が無効なポインタになり、異常終了するか誤った値を読み書きしていた
- 原因は次のとおり
  1. LLVMのコード生成は、代入されない仮引数をスタックへ置かずに引数の値（SSA値）のまま使う
  2. 退避の要否を決める事前走査が、アドレスを取られる仮引数を数えていなかった
  3. そのため `&x` は退避先のアドレスではなく引数の値そのものになり、ポインタの仮引数では `&p` が `p` と同じ値に、整数の仮引数では不正なIRになっていた

## 採用した仕様

### ポインタ演算の型と値

- 型検査（`infer_binary`）の規則をそのまま実行時の意味にする
  - `ポインタ ± 整数` はポインタ型で、整数は `tiny` から `ulong`、`isize`、`usize` のどの型でもよい
  - `整数 + ポインタ` は `ポインタ + 整数` と同じアドレスになる
  - `ポインタ - ポインタ` は `long` で、値は要素数の差になる
- 刻みは指す先の型の大きさであり、指す先がポインタなら対象のターゲットのポインタの大きさ（64bitのターゲットで8バイト、wasmとベアメタルARMで4バイト）になる
- `p[i]` は `*(p + i)` と同じ位置を指し、`p` がローカル変数か仮引数かによらない
- `T**` の `pp[i]` は `*(pp + i)` と同じく `i` 番目のポインタで、`pp[i][j]` はそのポインタの `j` 番目の要素になる
- `(*pp)[i]` は `*pp` が指す先の `i` 番目の要素になり、読み書きのどちらも同じ場所を指す

### 添字と変位の拡張

- 符号なしの型（`utiny`、`ushort`、`uint`、`char` など）はゼロ拡張し、符号付きの型は符号拡張する
- 固定長配列、スライス、ポインタの添字と、ポインタの加減算の全てで同じ規則を使う
- 32bitのターゲットでは、64bitへ広げた変位をLLVMがポインタの幅へ切り詰める（アドレス空間が4GiBなので、`uint` の大きな変位はアドレスの一周として扱われる）
- jsでは、BigIntで表される `long`、`ulong`、`isize`、`usize` の添字と変位を `Number` へ変換してから位置に使う

### 仮引数のアドレス

- 値渡しの仮引数の `&x` は、関数の入口で引数の値を退避したスタックの場所を指す
- `&x` を通した書き込みは仮引数 `x` 自身を書き換え、呼び出し側の変数は変わらない
- 構造体メソッドの `self` はもともとポインタで渡されるため、`&self` は従来どおり受け取ったポインタそのものになる

### 構文例と修正前後の出力

```cm
import std::io::println;

struct Tables {
    utiny[256] lo;
    utiny[256] hi;
}

void bump(int* p) {
    *p = *p + 1;
}

int next(int x) {
    bump(&x);  // 仮引数xを書き換える
    return x;
}

long at(long* p, ulong i) {
    return p[i];  // 仮引数のポインタへの添字
}

int main() {
    long[4] a = [10, 20, 30, 40];
    long* p = &a[0];
    long* last = &a[3];
    ulong step = 2;
    println("*(p + step) = {*(p + step)}");
    println("*(1 + p) = {*(1 + p)}");
    println("last - p = {last - p}");
    println("at(p, 3) = {at(p, 3)}");

    Tables t;
    t.lo[200] = 11;
    t.hi[200] = 22;
    utiny code = 200;
    println("t.hi[code] = {t.hi[code]}");

    int x = 10;
    int y = 20;
    int*[2] table = [&x, &y];
    int** pp = &table[0];
    int* second = pp[1];
    println("*pp[1] = {*second}");

    println("next(5) = {next(5)}");
    return 0;
}
```

修正後は、jit、native、wasm、jsの全てで次のように出力する。

```
*(p + step) = 30
*(1 + p) = 20
last - p = 3
at(p, 3) = 40
t.hi[code] = 22
*pp[1] = 20
next(5) = 6
```

修正前は、各行を単独のプログラムにして実行すると次の結果になっていた。

| 式 | jitとnative（64bitのホスト） | wasm | js |
|---|---|---|---|
| `*(p + step)` | 終了コード `139` で異常終了 | `0` | `RangeError` で異常終了 |
| `*(1 + p)` | 終了コード `139` で異常終了 | `0` | `RangeError` で異常終了 |
| `last - p` | `24`（バイト単位の差） | `24` | `[object Object]` |
| `at(p, 3)` | `128849018880`（`p` の12バイト先から読んだ値） | `128849018880` | `TypeError` で異常終了 |
| `t.hi[code]` | `11`（56バイト手前の `t.lo[200]`） | `11` | `22` |
| `*pp[1]` | 終了コード `139` で異常終了 | `20`（ポインタと `int` が同じ4バイトのため一致） | `20` |
| `next(5)` | jitと `-O3` は終了コード `133`、`-O0` は終了コード `139` | `-O0` は `5`、`-O3` は `unreachable` のトラップ | `6` |

## 実装

- `src/internal/mir/lowering/expr/binary.cpp` — `cm_pointer_arith_result_type` を追加し、`cm_binary_result_type` が整数の昇格規則より先にポインタ演算の結果型を決める
- `src/internal/codegen/llvm/core/operators.cpp`
  - `getElementAllocSize` は指す先の型の大きさをDataLayoutから求め、ポインタの先へは降りない
  - `pointerArithElementSize` は結果型とポインタ側のオペランドの型から刻みを求める
  - `widenIndexToI64` は整数の型の符号に応じてゼロ拡張か符号拡張を選ぶ
  - ポインタどうしの差は、バイト単位の差を要素の大きさで `sdiv` する
- `src/internal/codegen/llvm/core/operand.cpp`
  - `classifyDerefIndex` が `[Deref, Index]` を、添字の射影の型の有無と指す先の型から3通りに分類する
    - `PointerArith` は `p[i]` で、デリファレンスしたアドレスを指す先の型の刻みで進める（基底が引数の値でも読み出し命令の結果でも同じ）
    - `PointeeArray` は `(*q)[i]` で指す先が固定長配列のもので、配列の要素の刻みで進める
    - `PointeePointer` は `(*q)[i]` で指す先がポインタのもので、そのポインタを読んでから要素の刻みで進める
  - 型の追跡（`indexProjectionResultType`）とアドレス計算（`convertPlaceToAddress`）、代入先の型（`statement/assign.cpp`）が同じ分類を使う
  - 添字の読み出しは `loadIndexAsI64` にまとめ、`widenIndexToI64` で広げる
- `src/internal/codegen/llvm/core/translate/function.cpp` — 事前走査で仮引数そのもののアドレスを取る `Ref`（代入先の型が仮引数より1段深いポインタ）を数え、その仮引数を入口でスタックへ退避する
- `src/internal/codegen/js/emit/expressions.cpp`、`src/internal/codegen/js/emit/runtime.cpp`
  - `整数 + ポインタ` は引数を入れ替えて `__cm_ptr_add` へ渡す
  - `ポインタ - ポインタ` は位置の差を `long`（BigInt）で返す
  - BigIntの変位と添字は `Number` へ変換してから配列の位置に使う

## 検討した代替案

- `p[i]` 専用の射影（ポインタの変位）をMIRに追加する案
  - 射影の意味が並びに依存しなくなる一方、MIRの最適化パス、単相化、js、SVのバックエンドが `[Deref, Index]` の並びを前提にしているため、変更の範囲が広すぎる
  - `lower_index` が既に添字の射影へ要素の型を付けているので、その有無で区別すれば既存のMIRの形を変えずに済む
- 全ての仮引数を入口でスタックへ退避する案（clangの `-O0` と同じ形）
  - 単純だが、アドレスを取らない大多数の関数で `-O0` のIRとJITの実行が重くなる
  - アドレスを取る仮引数だけを退避すれば、従来の退避の判定（本体での代入など）と同じ仕組みで足りる
- ポインタどうしの差に `sdiv exact`（clangと同じ）を使う案
  - 要素の大きさの倍数でない差（キャストを挟んだポインタどうしなど）が `poison` になり、未定義の値が後段へ伝わる
  - 普通の `sdiv` なら倍数でない差は0方向への切り捨てになり、命令が数個増えるだけで済む

## テスト計画

- 統合テスト（jit、nativeの `-O0` と `-O3`、wasmの `-O0` と `-O3`、jsの `-O0` と `-O3`）
  - `tests/common/memory/pointer/offset/wide.cm` — `long`、`ulong`、`isize`、`usize` の加減算、整数を左に書いた加算、ポインタどうしの差、`ulong` のカウンタのループ（#788）
  - `tests/common/memory/pointer/offset/unsigned.cm` — `utiny`、`ushort`、`uint` の変位と添字、`*(p + b)` への書き込み（#789）
  - `tests/common/arrays/fixed/basic/unsigned-index.cm` — 構造体の配列フィールド、多次元配列の内側と外側の添字、`ushort` の添字の読み書き（#789）
  - `tests/common/memory/pointer/to-pointer/stride.cm` — `int**`、`long**`、構造体ポインタの表、`int***` の刻みと添字（#808）
  - `tests/common/memory/pointer/to-pointer/void-table.cm` — `void**` の添字と加減算（#808、jsは `void*` を明示エラーにするため対象外）
  - `tests/common/memory/pointer/to-pointer/deref-index.cm` — `pp[i][j]` と `(*pp)[i]` の読み書き（#808、jsは未対応の形のため対象外）
  - `tests/common/memory/pointer/offset/param-index.cm` — `long`、`utiny`、`short`、`double`、`int`、`bool` のポインタの仮引数の `p[i]` と、0の要素までを数えるループ（#687）
  - `tests/common/memory/pointer/struct/param-index.cm` — 構造体へのポインタの仮引数の `p[i].a` と `p[i].b = v`（#687、jsは #684 のため対象外）
  - `tests/common/memory/pointer/array/param-write.cm` — 固定長配列へのポインタの仮引数を経由した `(*out)[i] = v` と `(*out)[i][j] = v`（#687、jsは #750 のため対象外）
  - `tests/common/memory/pointer/offset/wide-index.cm` — `long`、`ulong`、`isize`、`usize` の変数を添字にした `p[i]`（#786）
  - `tests/common/functions/core/param-address.cm` — 各型の仮引数の `&x` の読み書き、ポインタの仮引数の付け替え、`&self`（#817）
- コンパイルのみのテスト
  - `tests/baremetal/allowed/pointer-table.cm` — `baremetal-x86` と `baremetal-arm`
  - `tests/uefi/uefi_compile/pointer-table.cm` — `uefi`
- 回帰テスト `tests/regression/mir_lowering_test.cpp` の `PointerArithmeticResultTypeMatchesTypeChecker` — MIRの結果型が型検査と一致することを確かめる（ケースは `tests/regression/cases/mir_lowering/pointer-arith/result-type.cm`）
- QEMUの上で、`baremetal-x86` と `uefi` の既定、`-O0`、`-O3` がホストと同じ出力になることを確かめる

## 既知の残課題

- jsは、デリファレンスで得たポインタの値への添字（`pp[i][j]`、`(*pp)[i]`）に対応しておらず、読み出しが `undefined` になり、書き込みは指す先へ届かずにポインタの表を書き換える（別のissueで扱う）
- jsは、構造体へのポインタの添字（`p[i].a`、#684）と、固定長配列へのポインタを経由した `(*p)[i]`（#750）が正しく動かない
- jsは、配列に格納したポインタとアドレスの比較（`table[1] == &b`）が、同じ変数を指していても `false` になる（別のissueで扱う）
- ポインタの変数への添字の書き込み（`p[i] = v`）の後に、元の配列を同じ関数の中で読むと古い値が見える場合がある（#624）
- 固定長配列へのポインタ `int[3]* pa` の `pa[i]` は、型検査では `i` 番目の配列（`int[3]`）になる一方、コード生成は従来どおり `(*pa)[i]` と同じ要素の位置を指す
  - そのため `int[3] row = pa[1];` は2行目ではなく `(*pa)[1]` の要素1つだけを写し、`pa[1][2]` は `(*pa)[3]` の位置を読む（本変更の前から同じで、jsは正しい行を読む）
  - `*(pa + 1)` は配列の大きさを刻みにするため、2行目を正しく指す
  - `lower_index` は添字を重ねた場合に全ての添字の射影へ最終的な要素型を付けるため、`pa[i][j]` の先頭の添字が配列単位の刻みかどうかを射影の型だけでは判定できない
  - 型検査に合わせるには、MIR loweringで添字ごとの型を射影へ付ける変更が要るため、本変更では従来の扱いを残した
