# Cの関数、スライス、メモリの規則の追加の検査

[検証の項目の一覧](../lean-verification-items.md) のうち、13の項目に、nativeバックエンドについて足した検査をまとめて書く。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

コンパイラの構成の文書（`docs/architecture/` の `lowering`、`memory`、`slices`、`strings`）が定めているのに、元の項目に検査が無かった規則を確かめる。
検査のソースは `lean/CmVerify/Items/Cm/` と `lean/CmVerify/Items/Nat/` にあり、件数は1つの最適化レベルのものである（全て、実行の照合である）。

| 項目 | 確かめる規則 | ソース | 件数 |
|---|---|---|---|
| `CM-CALL-01` | 宣言したCの関数の呼び出しも、実引数の個数と型を検査する。可変長引数の関数では、固定の部分だけを検査する | `Call01Extern.lean` | 49 |
| `CM-CALL-03` | `a.f()[0].g()` のように、呼び出しの結果の要素へ、続けてメソッドを呼べる | `Call03Element.lean` | 180 |
| `CM-CALL-08` | 前もって宣言されているCの関数は、利用者が書いた宣言の型でなく、正しい型で呼ぶ。文字列で書いた `use` と、別名を付けた `use` の中にも、宣言を書ける | `Call08Foreign.lean` | 107 |
| `CM-FLOW-02` | 外の変数を使うラムダを、ループの中で何回渡しても、スタックの使用量は増えない | `Flow02Closure.lean` | 27 |
| `CM-FLOW-07` | 文字列の連結は、いくつつないでも、左から順に1回ずつ評価する | `Flow07Text.lean` | 96 |
| `CM-LIFE-03` | 大きな固定長配列のフィールドを持つ構造体も、複製すると独立した値になる | `Life03Large.lean` | 25 |
| `CM-LIFE-06` | 入れ子の `Vector` を破棄すると、一番内側の要素まで、デストラクタを1回ずつ実行する | `Life06Vector.lean` | 31 |
| `CM-LIFE-09` | `set_allocator_fns` で登録した関数を、スライス、文字列、`Vector` の確保と解放も通る | `Life09Hooks.lean` | 25 |
| `CM-MEM-05` | 関数の戻り値などの一時的なスライスを変えるメソッドは、コンパイルエラーになる | `Mem05Returned.lean` | 84 |
| `CM-MEM-06` | 実引数や右辺の評価の中で外側のスライスが伸びても、要素への変更は失われない | `Mem06Grow.lean` | 26 |
| `CM-MEM-07` | ポインタの大小の比較は、指す先の内容でなく、アドレスの順になる | `Mem07Order.lean` | 28 |
| `CM-BUILTIN-03` | 正しくないUTF-8を含む文字列でも、`len`、`codepoint_at`、`charAt`、`chars` の数え方がそろう | `Builtin03Invalid.lean` | 60 |
| `NAT-LIMIT-01` | `--sanitize=` は、決められた5つの名前だけを受け付ける | `Limit01Sanitize.lean` | 15 |

検査の名前と形は、それぞれのソースの先頭にある。
わざと壊した出力は `lean/mutants/native/` の、既知の失敗は `lean/known-failures/native/` の、`<項目>.<名前>.json` にある（名前は、ソースの名前の後ろの部分を小文字にしたものである）。

## 期待値の根拠

| 文書（`docs/architecture/` の下） | 使った規則 |
|---|---|
| `lowering/ffi-extern.md` | 呼び出しの検査、可変長引数、前もって宣言した型、`use` の書き方と別名 |
| `lowering/method-chains.md` | 呼び出しの結果の要素への呼び出し、連結の評価の順序 |
| `lowering/closures.md` | 外の変数の値を渡す領域は、関数の入り口に置く |
| `memory/aggregate-copy.md` | 大きな構造体の複製 |
| `memory/drop-and-ownership.md` | 入れ子の `Vector` の要素のデストラクタ |
| `memory/allocator.md` | 登録した関数を通る処理、`null` を含む登録、元へ戻す関数 |
| `slices/chain-receiver.md` | 一時的なスライスを変えるメソッドの拒否、要素への参照を持ち続けないこと |
| `slices/bounds-checking.md` | `--sanitize=` の値 |
| `strings/representation.md` | 内容の比較になるのは、`string` と `cstring` だけである |
| `strings/utf8.md` | 文字の数え方と、正しくない並びの値 |

### 仕様に明記が無く、定義で決めた点

- ポインタの大小は、同じ配列の要素どうしでは、添字の大小と同じとした
- 登録した関数が呼ばれた回数は、`alloc` と `dealloc` だけで数を決め、ほかの処理では0でないことだけを確かめる

## 対象にしないもの

- 大きな構造体のコンパイルにかかる時間（#1529。時間のかかる2つの形は、16384個の要素では検査にしていない）
- 正しくないUTF-8を含む文字列の、検索、切り出し、置換、大文字と小文字の変換の結果
- スライスのスライスの要素そのものの置き換え（`rows[i] = other;`。#748）
- インラインアセンブリ（LLVMを使うバックエンドに共通の項目で扱う。[llvm.md](../lean-verification-items/llvm.md)）

## 既知の失敗

| issue | 件数 | 内容 |
|---|---|---|
| #1506 | 18 | 実引数の評価で外側のスライスの領域が確保し直されると、要素への変更が、解放された領域へ書かれる（`CM-MEM-06`） |
| #1524 | 5 | どの文字の一部でもない継続バイトの後ろの文字が、`chars()` で失われる（`CM-BUILTIN-03`） |
| #1508 | 2 | 別名を付けた `use` の中の関数を、`別名::関数名` で呼べない（`CM-CALL-08`） |
