# nativeバックエンドが受け付ける構文

`source.bnf`（文法の名前は `native.source`）は、nativeバックエンド（`cm compile --target=native`）が受け付けるCmの構文の文法である。
共通の文法（[`common/README.md`](../common/README.html)）を取り込み、nativeが受け付けない選択肢を `@reject` で書く（記法は [`notation.md`](../notation.html)）。
同じディレクトリの `output.bnf` は、出力するLLVM IRの文法である（[`llvm/README.md`](../llvm/README.html)）。

## 受け付けない選択肢

| 選択肢 | 構文 | 診断 | 例 |
|---|---|---|---|
| `modifiers.Async` | `async` を書いた修飾子 | `CliAsyncAwaitIsOnlySupported` | `reject/modifiers/Async.cm` |
| `unary.Await` | `await` の式 | `CliAsyncAwaitIsOnlySupported` | `reject/unary/Await.cm` |
| `called.CallOfValue` | 呼び出しか添字の結果を、そのまま呼ぶ式（`fs[0](1)`、`getf()(1)`、`m.getf()(1)`） | `TcIndirectCallExprUnsupported` | `reject/called/CallOfValue.cm` |
| `match_called.CallOfValue` | かっこで包まない `match` の対象に書いた、同じ形の式（`match getf()(1) { … }`） | `TcIndirectCallExprUnsupported` | `reject/match_called/CallOfValue.cm` |

- 実装（`src/cmd/cm/build.cpp`）は、JavaScriptとSystemVerilogのほかへの出力で、`async` の関数と、関数の呼び出しの `await` を、`error: async/await is only supported on the JS target` で拒否する
- 実装（`src/internal/types/checking/call/function.cpp`）は、JavaScriptとTypeScript（`js`、`ts`、`web`）のほかへの出力で、式が作る関数ポインタの呼び出し（呼び出し先が、添字、呼び出し、メソッドの呼び出しの式）を拒否する
  - 拒否するのが正しい動作と決まっている（まだ対応していない機能ではない。jsとtsは、今は受け付ける）
  - 変数に入れてから呼ぶ形（`auto f = fs[0]; f(1)`）と、ラムダ式をその場で呼ぶ形（`((int x) => x + 1)(1)`）は、`called.Call` で読み、受け付ける
- 共通の文法のほかの選択肢は、全て受け付ける（nativeだけが受け付ける構文は無いので、`@extend` は書いていない）
- 実装は、次の形を拒否しない（文法は、選択肢の全体を受け付けないことにしてあり、実装より狭い）
  - どこからも使われない `async` の関数（実装は、最適化の後に残った関数と呼び出しだけを調べる。`main` と、`export` した関数は、使われなくても残るので、拒否する。#1392）
  - 関数でない宣言と、`constexpr` の関数の前の `async`（`async struct`、`async impl`、`async constexpr int f()`。構文解析が、`async` を捨てる。#1395）
  - ジェネリック関数の `async`（`async <T> T id(T x)`。型引数ごとに作る関数に、`async` の印が引き継がれない。#1398）
  - ジェネリック関数と、ジェネリック構造体のメソッドの本体の `await`（型引数ごとに作る関数に、`await` の印が引き継がれない。#1409）
  - 関数の呼び出しでない式の `await`（`await x`。#1395）
  - 検査より前に消える `async` と `await`（組み込みの関数とメソッドの呼び出し、`return` などの後、使わない既定の引数、`typeof` の中、呼ばれないジェネリック関数。#1410）
  - 実装が検査の前に取り除く宣言の中の、4つの選択肢（nativeを選ばない `#[target(...)]` の宣言（`#[target(js)] async int f()`）、`cm test` と `--test` のほかでの `#[test]` の宣言、名前を選ぶ取り込み（`import ./lib::{one};`）で選ばず、選んだものからも使われない関数）
  - 取り込みを展開した後のソースのどこかに `//! platform: js`、`//! platform: ts`、`//! platform: web` という文字列があるときの、式が作る関数ポインタの呼び出し（初めの5行の `//! platform: js|native` のような有効な指示、注釈の中、取り込んだモジュールの中を含む。実装は、この検査をするかどうかを、文字列を探して決める。#1405）

## `@reject` の書き方

- `@reject 規則.名前 診断` と書く（`規則.名前` は、取り込んだ文法の選択肢）
- 書くのは、実装が、出力先を理由に拒否する構文だけである（構文としては受け付けて、型や意味の誤りで失敗する形は、書かない）
- 診断は、エラーコード（`error[SV004]` の `SV004`）があればそれを、無ければ、メッセージの識別子（`src/internal/base/messages/ids.hpp` の `MsgId` の名前）を書く
- 拒否する構文が、共通の文法で1つの選択肢になっていなければ、共通の文法を、読める入力を変えずに分け直す（`async` を書いた修飾子は `modifiers.Async` にまとめ、呼び出しは、呼び出し先の形で `Call` と `CallOfValue` に分けてある）

## `@reject` の確認

`cmbnf source`（`lean/CmVerify/Bnf/Source/`）が、`@reject` が実装と合うことを確かめる（`make verify-bnf-programs` が、`cmbnf programs` の後に動かす。`cm` が無ければ、失敗にする）。

1. 診断が、実装にある（メッセージの識別子は、`ids.hpp` の一覧と、同じ順に並んだ `messages.cpp` の本文の表から探す）
2. `@reject` ごとに、その選択肢を使うプログラムを、`cm compile --lang=en --target=native -O0` が、診断を出して拒否する
   - `reject/規則/名前.cm` に手で書いた例があれば、それを使う（無ければ、その選択肢を使う最小のプログラムを作る）
   - 例は、`@reject` を全て外した文法と、その `@reject` だけを外した文法で読めて、`native.source` では読めないものにする
   - 終了コードが1以上127以下で、出力のエラーの行（`error:` か `error[` で始まる行）に診断があれば、拒否したとする（警告、ヒント、字下げした続きの行は、数えない）
   - メッセージの識別子は、英語の本文の初めの行を `{0}` などの所で分け、分けたものがエラーの行にこの順に現れることで、エラーコードは、行の初めの `error[コード]` で見分ける
3. `@reject` の無い選択肢ごとの最小のプログラムに、`@reject` に書いた診断と同じ種類の診断（同じ本文か、先頭の英字が同じエラーコード）が出ない
   - 識別子を `main` にして作る（実装は、使われない関数を診断の前に取り除くので、関数をプログラムの入口の名前にして残す）
   - `main` という名前のために構文エラーになる形（`export` した関数など）は、`cmbnf programs` と同じ識別子で作り直す
   - 型の誤りなどの、ほかの診断での失敗と、コンパイラの異常終了は、失敗にしない（数を出す）。時間切れ（60秒）は、失敗にする
   - 異常終了するのは、`void` 型のグローバル変数を宣言した最小のプログラムである（型検査が、`void` 型の変数を通す。#1394）
4. `reject/` の例に、当たる `@reject` がある（`@reject` を消したのに、例が残っていれば、失敗にする）

`@reject` の数、選択肢、診断、使ったプログラム、出力の中の診断の行を、合格したものも出す（作ったプログラムと結果の一覧は、`.tmp/verify/bnf-source/` に残る）。

`cmbnf check`（`make verify-bnf`）は、nativeで動かすテスト（`tests/common/` と `tests/llvm/` の、`.error` の無い `.cm`）を、`native.source` で全て構文解析できることも確かめる（`cm` は使わない）。

- nativeが受け付ける構文に `@reject` を足すと、その構文を使うテストを読めなくなるので、失敗する
- nativeでは動かさないテストが、`@reject` した構文を使うときは、理由と一緒に `docs/bnf/native/parse-exclude.txt` に書く（書き方は `docs/bnf/parse-exclude.txt` と同じ。今は、式が作る関数ポインタの呼び出しを使う、`//! platform: js` のテスト2つ）

## 対応表との照合

`cmbnf check`（`make verify-bnf`）が、[バックエンドの対応表](../../design/backend_support_matrix.html)のNativeの列と、`@reject` を比べる（`lean/CmVerify/Bnf/Matrix.lean`。`cm` は使わない）。
対応表の行と、文法の選択肢の対応づけは、`docs/bnf/support-matrix.txt` に書く（1行に、初めの語と、中身を書く。全てのバックエンドの文法で共通）。

- `行 名前`: 対応表の行の名前（初めの欄）を、そのまま書く
  - 次の行に、その機能だけが使う選択肢を `選択肢 規則.名前 …` で書くか、選択肢で決まらない理由を `構文で決まらない 理由` で書く
- `表に無い機能 名前`: 対応表に行が無い機能を書き、続けて、`選択肢 …`、`受け付けない バックエンド …`、`理由 …` を書く（式が作る関数ポインタの呼び出しは、拒否するのが正しいと決まっている形で、対応表に行が無い）
- 対応表からは、見出しにバックエンドの列がある表（言語コア構文、型、標準ライブラリ）だけを読む（欄の状態は、先頭の記号で決める）

次のどれかに当たれば、失敗にする（比べた行は、食い違いの無いものも出す）。

- 対応表の行が、対応づけに無い（対応づけの名前が、対応表の行に無いときと、選択肢が、文法に無いときも）
- ✅ の行の選択肢を、`@reject` している
- ❌ の行の選択肢に、`@reject` の無いものがある（Nativeの列が ❌ の行は、`async / await`）
- 表に無い機能の選択肢を、受け付けないと書いたバックエンドの文法が `@reject` していないか、ほかのバックエンドの文法が `@reject` している
- `@reject` した選択肢が、対応づけのどこにも無い

⚠️ と ― の行の選択肢は、`@reject` があっても、無くてもよい（― は、対応表が「エラーになるとは限らない」としていて、`@reject` に書く診断が決まらない）。

## 文法を変えるときの手順

1. 実装が、出力先を理由に拒否することを、コンパイルして確かめる（`./cm compile --lang=en --target=native -O0 <ファイル>`）
2. `source.bnf` の `@reject` を、足すか、消す
   - 拒否する構文が選択肢になっていなければ、先に共通の文法を分け直し、`make verify-bnf` で、構文解析できるファイルの数が変わらないことを確かめる
3. 最小のプログラムが、その診断で失敗しない選択肢には、`main` から使う形の例を `reject/規則/名前.cm` に書く（消した `@reject` の例は、消す）
4. `docs/bnf/support-matrix.txt` と、この文書の「受け付けない選択肢」の表を直す
5. `make verify-bnf` と `make verify-bnf-programs` を動かす
   - 対応表の行を足したときと、行の名前を変えたときも、`support-matrix.txt` を直して、`make verify-bnf` を動かす
   - 実装のメッセージの一覧の書き方が変わって、診断を読めなくなったときは、`lean/CmVerify/Bnf/Diagnostic.lean` の読み方を直す

## 文法に書けないもの

nativeが、出力先を理由に拒否するが、選択肢では決まらないので、`@reject` で書けないものである（文法は受け付けたままで、実装より広い）。

| 拒否するもの | 診断 | 決まり方 |
|---|---|---|
| macOSでの `--sanitize=memory` | `CliSanitizeMemoryLinuxOnly` | コマンドの引数と、動かすOSで決まる（ほかのサニタイザは使える） |
| `//! platform:` の指示に、nativeが無いファイル | `CliThisFileTargetsPlatformCurrent` | 注釈の中の指示で決まる（注釈は、字句に分けるときに読み飛ばす） |
| かっこで包んだ、式が作る関数ポインタの呼び出し（`(fs[0])(1)`、`(getf())(1)`） | `TcIndirectCallExprUnsupported` | かっこは構文木に残らず、実装は、中の式の形で拒否する。文法は、かっこの式を呼ぶ形として `called.Call` で読む（選択肢で分けるには、かっこの中が呼び出しか添字の結果かどうかで、式の規則を全て分け直すことになる） |
| 2通りに読める、式が作る関数ポインタの呼び出し（`fs[E::A](1)`、`pick<T>(0)(1)`、式の本体のラムダ式の終わりに書いた `(int y) => fs[0](y)`） | `TcIndirectCallExprUnsupported` | 文法は、`@reject` していない方の導出（切り出しの結果の呼び出し、比較の式、本体が `fs[0]` のラムダ式を `(y)` で呼ぶ式）で読める（[`common/README.md`](../common/README.html) の「導出が2通りある所」。ラムダ式を呼ぶ導出は、実装が `(int y) => y as int (1)` を受け付けるので、消せない） |
| 文字列の中の `{式}` に書いた、`await` と、式が作る関数ポインタの呼び出し | `CliAsyncAwaitIsOnlySupported`、`TcIndirectCallExprUnsupported` | 文字列は1つの字句で、中の式を、文法で読まない |
| 要素がスカラーでない配列の `map` や `forEach` と、型の組み合わせが無い `reduce` | `TcArraySearchUnsupportedElem`、`TcArrayReduceUnsupportedAcc` | 配列の要素の型と、畳み込みの型で決まる |
| 型の名前が `posedge` などのローカル変数 | `TcSvConstructRequiresSvTarget` | 宣言されていない型の、名前の文字列で決まる |

## 確かめていないもの

- `@reject` の無い選択肢の確認が検出できるのは、最小のプログラムを実装が拒否する選択肢だけである（最小のプログラムの多くは、型の誤りで止まり、実装が出力先を調べる所まで進まない）
  - `@reject` した4つの選択肢の最小のプログラム（`async enum main { }`、`void main = await 0 ;`、`void main = 0 ( ) ( ) ;`、`void main = match 0 ( ) ( ) { } ;`）は、実装がその診断で拒否しないので、`@reject` を例と一緒に消すと、`cmbnf source` は検出できない（`cmbnf check` の、対応表との照合が検出する）
  - 式が作る関数ポインタの呼び出しは、対応表に行が無いので、対応づけの `表に無い機能` と、`parse-exclude.txt` の2つのテストも一緒に消すと、どの確認も検出しない
- `@reject` に書いた診断が、その選択肢のために出たことは、確かめていない（例が、同じ診断を出す別の構文も含んでいて、nativeで動かすテストがその選択肢を使っていなければ、通る）
- 条件式、`match`、キャストが作る関数ポインタの呼び出し（`(c ? f : g)(1)`、`match k { … }(1)`、`(fs[0] as int*(int))(1)`）は、実装が受け付けるので、`@reject` にしていない
- SystemVerilog向けの構文（ポートの属性、`#[sv::priority]`、`+:` と `-:` の切り出しなど）は、nativeが診断を出さずに受け付けるので、`@reject` にしていない
- JavaScript向けの取り込み（`use "パッケージ" { }`、`use js { }`、`extern "js" { }`）は、宣言を受け付け、宣言した関数を呼ぶとリンクで失敗する（出力先を理由にした診断が無いので、`@reject` にしていない。#1399）
- 対応づけの選択肢が、その行の機能だけのものであることは、SystemVerilogのテストが使う選択肢を外しただけで、ほかは確かめていない（ほかのバックエンドの文法を足すときに見直す）
- 対応表の ⚠️ と ― の行と、バックエンドの列が無い表（プラットフォーム固有機能など）は、`@reject` と比べない
- native以外のバックエンドの文法は、まだ無いので、対応表のほかの列は比べない
