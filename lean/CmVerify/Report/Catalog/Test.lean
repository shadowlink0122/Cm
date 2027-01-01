import CmVerify.Report.Catalog

/-!
# 検証項目の一覧の読み取りの確認

ビルドのときに、小さな文書で結果を確かめる。
-/

namespace CmVerify.Report.Catalog.Test

/-- 確認に使う文書 -/
def sample : String :=
"# 一覧

## 検証の仕組みの項目

| 番号 | 確かめること |
|---|---|
| `GATE-01` | 対象にしない項目 |

## 共通の項目

### 演算

| 番号 | 確かめること | 方法 | 検出するはずの不具合 |
|---|---|---|---|
| `CM-OP-03` | ビット演算 `&`、`\\|`、`^` | 証明、実行 |  |
| `CM-OP-07` | 型の異なる数値 | 証明、実行 | #365、#707 |

## jit に固有の項目

| 番号 | 確かめること | 方法 | 今の状態 | 関連issue |
|---|---|---|---|---|
| `JIT-SYM-01` | 対象にしない項目 | 検査 | 不一致 |  |

## native に固有の項目

| 番号 | 確かめること | 方法 | 今の状態 | 関連issue |
|---|---|---|---|---|
| `NAT-LOOP-01` | 止まらないプログラム | 検査 | 不一致。`-O1` 以上で拒否する | #495 |
| `NAT-LINK-02` | リンクの指定 | 検査 | 不一致（`link.cpp:157-193`） |  |
"

-- 共通の項目と、指定したバックエンドに固有の項目だけを、文書の順に取り出す
#guard (parse sample "native").map (·.id) == ["CM-OP-03", "CM-OP-07", "NAT-LOOP-01", "NAT-LINK-02"]
#guard (parse sample "jit").map (·.id) == ["CM-OP-03", "CM-OP-07", "JIT-SYM-01"]
-- `\|` は区切りにしない
#guard ((parse sample "native").map (·.title)).head? == some "ビット演算 `&`、`|`、`^`"
#guard (parse sample "native").map (·.methods) == ["証明、実行", "証明、実行", "検査", "検査"]
-- issueの番号は最後の列から読む（空の列は読み飛ばされるので、「今の状態」の列の数は番号にしない）
#guard (parse sample "native").map (·.issues) == [[], [365, 707], [495], []]

end CmVerify.Report.Catalog.Test
