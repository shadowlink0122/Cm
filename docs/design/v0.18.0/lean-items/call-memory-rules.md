# 呼び出し、メモリ、実行時の規則の追加の検査

[検証の項目の一覧](../lean-verification-items.md) のうち、10の項目に、nativeバックエンドについて足した検査をまとめて書く。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

コンパイラの構成の文書（`docs/architecture/`）が定めているのに、元の項目に検査が無かった規則を確かめる。
検査のソースは `lean/CmVerify/Items/Cm/` と `lean/CmVerify/Items/Nat/` にあり、件数は1つの最適化レベルのものである（全て、実行の照合である）。

| 項目 | 確かめる規則 | ソース | 件数 |
|---|---|---|---|
| `CM-CALL-01` | `main` に渡された引数は、`std::env::args()` で取得できる | `Call01Args.lean` | 1 |
| `CM-CALL-07` | 組み込みの型に演算子を定義しても、組み込みの型の演算の結果は変わらない | `Call07Builtin.lean` | 7 |
| `CM-CALL-08` | 同じCの関数を2回宣言できて、型が食い違うときは最初の宣言を使う | `Call08Extern.lean` | 34 |
| `CM-GEN-05` | 構造体と `impl` に書いた境界（`where` 句を含む）を、型引数が満たすかどうかを調べる | `Gen05Bound.lean` | 13 |
| `CM-MEM-05` | スライスの容量は、リテラルでは要素の数になり、`push` で足りなくなると2倍になる | `Mem05Capacity.lean` | 36 |
| `CM-MEM-07` | ポインタと整数は `as` で互いに変換でき、要素の大きさの倍数でない差は、端数を切り捨てる | `Mem07Integers.lean` | 48 |
| `CM-BUILTIN-04` | ユニオンの構造体の変種は、`<struct>` と表示する | `Builtin04Union.lean` | 2 |
| `NAT-PANIC-01` | `Err` の値の `unwrap()` は、`called unwrap on an Err value` という文面で止まる | `Panic01Unwrap.lean` | 3 |
| `NAT-SYM-01` | `--sanitize=address` は、`-O0` でも `-O3` でも、範囲の外の読み出し、解放の後の読み出し、二重の解放を見つけ、誤りの無いプログラムには何も報告しない | `Sym01Detect.lean` | 8 |
| `NAT-LIMIT-01` | `-O<n>` は、`0` から `3` だけを受け付ける | `Limit01Level.lean` | 8 |

検査の名前と形は、それぞれのソースの先頭にある。
わざと壊した出力は `lean/mutants/native/` の、既知の失敗は `lean/known-failures/native/` の、`<項目>.<名前>.json` にある（名前は、ソースの名前の後ろの部分を小文字にしたものである）。

## 期待値の根拠

| 文書（`docs/architecture/` の下） | 使った規則 |
|---|---|
| `codegen/functions/function-decl-call.md` | コマンドラインの引数と `std::env::args()` |
| `codegen/operators/operator-overload.md` | 組み込みの型の演算は、利用者が定義した演算子を探さない |
| `codegen-native/mir-to-llvm.md` | `extern` の宣言どうしの型が食い違うときは、最初の宣言を使う、宣言の無い `exit` はリンクのときに結び付ける |
| `codegen/pointers-ffi/ffi-calls.md` | Cの関数へは、宣言された型のとおりに渡す |
| `codegen/functions/generic-functions.md` | `impl` の `where` 句は、型引数への制約の検査に使う |
| `codegen/strings-slices/slice-ops.md`、`slices/runtime-representation.md` | スライスの容量の初めの値と、増え方 |
| `codegen/pointers-ffi/pointers.md` | ポインタと整数の変換、ポインタどうしの差 |
| `codegen-native/print-and-interpolation.md` | ユニオンの表示 |
| `codegen/enums-unions/result-option.md` | `unwrap()` の文面 |
| `codegen-native/llvm-optimization.md` | サニタイザの計装と、最適化レベルの範囲 |

- 構造体の境界は `docs/design/CANONICAL_SPEC.md` の2.1節（`T: I` は、`T` が `I` を実装しているという要求である）も、2回の宣言を受理することは同じ文書の3.0節も根拠にした

## 対象にしないもの

- 計装は最適化の後に行うので、最適化で消える書き込みの誤り（`--sanitize=address`）
- `--sanitize=thread` がデータの競合を見つけること（Linuxの設定によって、計装した実行ファイルが起動しないことがある）
- `int main(string[] args)` の形で受け取る引数（#889）

## 既知の失敗

| issue | 件数 | 内容 |
|---|---|---|
| #436 | 7 | 構造体と `impl` に書いた境界が、型引数について調べられない（`CM-GEN-05`） |
| #1488 | 5 | 型の違う宣言が2つあると、後の宣言の型で実引数を渡す（`CM-CALL-08`） |
| #627 | 2 | `-O10` と `-O3x` が、先頭の1桁だけで受理される（`NAT-LIMIT-01`） |
| #1541 | 1 | Linuxでは、文字列を補間するだけの正しいプログラムが、解放漏れの報告を出して失敗する（`NAT-SYM-01`） |
