# move値渡し引数のcallee所有モデル（#67）

## 問題

- `consume(move x)` のように値渡し引数へmoveすると、dtorがどこでも一度も走らず所有リソースがサイレントリークしていた
- 呼び出し側は `move` で `x` のdtor登録を解除する一方、callee側のパラメータはdtor登録されていなかったため、所有者が消滅していた

## 採用した仕様（callee所有モデル）

- dtorを持つ型の値渡しパラメータは、calleeが所有しcallee退出時（関数末尾・return・`?` 早期return）にdtorを丁度1回実行する
- callee本体が `move param` で格納・返却した場合は、既存の `is_moved_from` 経路で登録解除され、所有権の移動先が1回だけ破棄する
- `self` はポインタ渡し（enum値selfも呼び出し側所有）のため対象外
- dtor持ち型を `move` なしで引数に渡す暗黙コピーは、let/代入/returnと同じ `TcImplicitDtorCopy` 診断（警告・`--strict` でエラー）の対象になり、両方のコピーでdtorが走る

## 期待出力の変更

```
C1
consume 1
D1          ← callee退出時（after consumeの前）
after consume
```

- issue #67 記載の期待（`after consume` の後に `D1`）は「破棄は移動元スコープ末尾」（v0.17.2の文言）に沿った案だったが、呼び出し側復活方式はコンテナのmove格納イディオム（`outer.push(move inner)` が格納後に呼び出し側で破棄されない前提）と両立せず二重解放を起こすため、callee所有を採用した
- `return move r` / `Res d = passthrough(move c)` のパススルーは従来どおり最終所有者のスコープ末尾で破棄される

## 実装

- `src/internal/mir/lowering/impl.cpp` — `lower_function` のパラメータ登録時に、dtor持ちStruct型の値渡しパラメータを関数ルートスコープへ `register_destructor_var` する（`self` と非Struct型は除外）
- `src/internal/types/checking/call/function.cpp` / `method.cpp` — 関数・静的メソッド・メソッド呼び出しの引数検査へ `check_dtor_copy_policy` を追加（move式・右辺値は従来どおり対象外）

## 既知の残課題

- 総称パラメータ（`T value`）はMIR lowering時点でdtor有無が確定しないため未登録のまま（総称関数がmoveで受けて格納しない場合のリークは残る）。mono特殊化後の `T__dtor` 具象化（`mono/specialize.cpp` の要素dtor特殊化の前例）での対応が将来課題
- フィールドへmoveした資源（`self.r = move param`）は従来どおり追跡されない（`move_assign.cm` の文書化済み挙動と同じ）
- 条件分岐内のmoveはlowering時の静的解除のため、分岐を通らない実行経路では破棄されない（ローカル変数と同じ既存制限）
