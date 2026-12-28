import CmVerify.Report.Markdown

/-!
# 検証が足りていることの確認

全ての方法を最後まで動かしたときに、検証が足りないまま成功になるのを防ぐ。

- 検証した組み合わせの数が、検証項目ごとの下限を下回っていない
- わざと壊した出力を、検証項目ごとに1件は試している
- 既知の失敗の登録が、今回の結果のどれかに当たる
-/

namespace CmVerify.Report

/-- 今回動かした最適化レベルについて、当たる結果が1件も無い登録 -/
def staleKnown (known : List Known) (opts : List Nat) (rows : List Row) : List Known :=
  known.filter fun k => (k.opt.filter opts.contains).any fun o => !rows.any fun r => r.opt == o && k.matches r

/-- 検証した組み合わせの数が下限を下回る、検証項目と最適化レベルの説明（`items` は、番号と下限の組） -/
def shortfalls (items : List (String × Nat)) (opts : List Nat) (rows : List (Row × Status)) : List String :=
  items.flatMap fun (id, minCases) => opts.filterMap fun opt =>
    let n := (rows.filter fun (r, st) => r.item == id && r.opt == opt && st.counted).length
    if n < minCases then some s!"{id} -O{opt}: 検証した組み合わせが {n} 件で、下限の {minCases} 件を下回る" else none

/-- わざと壊した出力を1件も試していない検証項目の説明 -/
def unguarded (items : List String) (mutants : List MutantResult) : List String :=
  (items.filter fun id => !mutants.any (·.mutant.item == id)).map fun id =>
    s!"{id}: わざと壊した出力が1件も登録されていない（検証が誤りを見逃さないことを確かめられない）"

end CmVerify.Report
