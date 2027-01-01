import CmVerify.Bnf.Matrix

/-!
# 対応表との照合の確認

ビルドのときに、小さな対応表と対応づけで、読み方と、食い違いの見つけ方を確かめる。
-/

namespace CmVerify.Bnf.Matrix.Test

/-- 確認に使う対応表（2つ目の表には、バックエンドの列が無い） -/
def doc : String :=
"# 表

| 構文 | JIT | Native | SV |
|---|---|---|---|
| 関数 | ✅ | ✅ | ✅ |
| ラムダ | ✅ | ✅ | ❌ 非合成 |
| 小数 | ✅ | ⚠️ 一部 | ❌ SV004 |
| ビット | ― | ―（SV専用） | ✅ |
| 検査 `--check` | ✅ | ✅ | ― |
| 待つ / 待たせる | ❌ | ❌ | ― |

説明の文

| 機能 | 対応バックエンド | 備考 |
|---|---|---|
| ポート | SVのみ | 属性 |
"

/-- 確認に使う対応づけ -/
def map : String :=
"# 注釈
行 関数
選択肢 f.Plain call.Call

行 ラムダ
選択肢 prim.Lambda
行 小数
選択肢 type.Float
選択肢 atom.Float
行 ビット
選択肢 e.Part
行 検査 `--check`
構文で決まらない コマンドの引数で決まる
行 待つ / 待たせる
選択肢 mod.Wait un.Wait
表に無い機能 値の呼び出し
選択肢 call.OfValue pick.OfValue
受け付けない jit native
理由 言語の決まりで拒否する
"

/-- 文法の選択肢 -/
def known : List String :=
  ["f.Plain", "call.Call", "prim.Lambda", "type.Float", "atom.Float", "e.Part", "mod.Wait", "un.Wait", "call.OfValue", "pick.OfValue", "other.X"]

def sheet : Sheet := parse doc

def entries : List Entry := (parseMap map).1

/-- `native` の文法が `rejected` を `@reject` したときの、食い違い -/
def native (rejected : List String) : List String :=
  (compare sheet entries known [{ name := "native", grammar := "native.source", rejected }]).errors

/-- `sv` の文法が `rejected` を `@reject` したときの、食い違い -/
def sv (rejected : List String) : List String :=
  (compare sheet entries known [{ name := "sv", grammar := "sv.source", rejected }]).errors

/-- `native` の文法が `@reject` するはずの選択肢（Native が ❌ の行と、native が受け付けないと書いた、表に無い機能） -/
def nativeRejects : List String := ["mod.Wait", "un.Wait", "call.OfValue", "pick.OfValue"]

-- 対応表からは、バックエンドの列がある表だけを読む
#guard sheet.errors == []
#guard sheet.tables.map (fun t => (t.title, t.columns, t.line, t.rows.length)) == [("構文", ["JIT", "Native", "SV"], 3, 6)]
#guard sheet.skipped == [("機能", 14, 1)]
#guard sheet.rows.map (·.name) == ["関数", "ラムダ", "小数", "ビット", "検査 `--check`", "待つ / 待たせる"]
#guard (sheet.rows.find? (·.name == "小数")).map (fun r => (r.cells, r.line)) ==
  some ([("JIT", "✅"), ("Native", "⚠️ 一部"), ("SV", "❌ SV004")], 7)
-- 欄の状態は、先頭の記号で決まる
#guard Status.of "✅ JIT実行" == some .supported
#guard Status.of "⚠️ 一部" == some .limited
#guard Status.of "❌" == some .refused
#guard Status.of "―（SV専用）" == some .outside
#guard Status.of "対応" == none
#guard Status.of "" == none

-- 読めない表は、行と一緒に誤りにする（欄の数が合わない、記号で始まらない欄、知らない列、同じ名前の行）
#guard (parse "| 構文 | Native |\n|---|---|\n| 関数 | ✅ | ✅ |\n| 型 | 対応 |\n| 型 | ✅ |\n| 型 | ✅ |\n").errors == [
  "3 行: 欄が 3 個で、見出しの欄は 2 個である",
  "4 行: `型` の Native の欄 `対応` が、✅、⚠️、❌、― のどれでも始まらない",
  "同じ名前の行 `型` が、2つ以上ある"]
#guard (parse "| 構文 | Native | Other |\n|---|---|---|\n| 関数 | ✅ | ✅ |\n").errors ==
  ["1 行: 列 `Other` が、どのバックエンドの列か分からない（`lean/CmVerify/Bnf/Matrix.lean` の `columns` に足す）"]
#guard (parse "| 構文 | Native |\n|---|---|\n| 関数 | |\n").errors == ["3 行: 欄が 1 個で、見出しの欄は 2 個である"]

-- 対応づけは、件ごとに、名前と中身を読む
#guard (parseMap map).2 == []
#guard entries.map (fun e => (e.name, e.extra, e.alts, e.line)) == [
  ("関数", false, ["f.Plain", "call.Call"], 2),
  ("ラムダ", false, ["prim.Lambda"], 5),
  ("小数", false, ["type.Float", "atom.Float"], 7),
  ("ビット", false, ["e.Part"], 10),
  ("検査 `--check`", false, [], 12),
  ("待つ / 待たせる", false, ["mod.Wait", "un.Wait"], 14),
  ("値の呼び出し", true, ["call.OfValue", "pick.OfValue"], 16)]
#guard (entries.find? (·.extra)).map (fun e => (e.refusedBy, e.reason)) == some (["jit", "native"], "言語の決まりで拒否する")
#guard (entries.find? (·.name == "検査 `--check`")).map (·.reason) == some "コマンドの引数で決まる"
-- 書式の誤り
#guard (parseMap "選択肢 a.B\n").2 == ["1 行: `選択肢` の前に、`行` か `表に無い機能` の行が無い"]
#guard (parseMap "行\n").2 == ["1 行: `行` の後ろに、何も書いていない"]
#guard (parseMap "行 a\n選択肢 a.B\n行 a\n選択肢 a.C\n").2 == ["3 行: 同じ名前が2回ある: a"]
#guard (parseMap "行 a\n理由 r\n").2 == ["2 行: `理由` は、`表に無い機能` の後ろにだけ書ける", "1 行: `行 a` には、`選択肢` か `構文で決まらない` の、どちらか1つが要る"]
#guard (parseMap "行 a\n選択肢 a.B\n構文で決まらない r\n").2 == ["1 行: `行 a` には、`選択肢` か `構文で決まらない` の、どちらか1つが要る"]
#guard (parseMap "行 a\n受け付けない native\n構文で決まらない r\n構文で決まらない s\n").2 ==
  ["2 行: `受け付けない` は、`表に無い機能` の後ろにだけ書ける", "4 行: `構文で決まらない` が、2回ある"]
#guard (parseMap "表に無い機能 a\n選択肢 a.B\n構文で決まらない r\n").2 ==
  ["3 行: `構文で決まらない` は、`行` の後ろにだけ書ける", "1 行: `表に無い機能 a` には、`選択肢`、`受け付けない`、`理由` の3つが要る"]
#guard (parseMap "行 a\n名前 x\n選択肢 a.B\n").2 == ["2 行: 知らない語で始まる: 名前"]

-- 対応表と `@reject` が合っていれば、食い違いは無い
#guard native nativeRejects == []
#guard sv ["prim.Lambda", "type.Float", "atom.Float"] == []
-- ⚠️ と ― の行の選択肢は、`@reject` しても、しなくてもよい
#guard native (nativeRejects ++ ["type.Float", "e.Part"]) == []
#guard sv ["prim.Lambda", "type.Float", "atom.Float", "mod.Wait"] == []
#guard sv ["prim.Lambda", "type.Float", "atom.Float", "e.Part"] ==
  ["sv.source: 対応表の行 `ビット` は、SV が ✅ なのに、選択肢 e.Part を `@reject` している"]
-- ✅ の行の選択肢を `@reject` していれば、食い違い
#guard native (nativeRejects ++ ["call.Call"]) ==
  ["native.source: 対応表の行 `関数` は、Native が ✅ なのに、選択肢 call.Call を `@reject` している"]
-- ❌ の行の選択肢に `@reject` が無ければ、食い違い
#guard native ["mod.Wait", "call.OfValue", "pick.OfValue"] ==
  ["native.source: 対応表の行 `待つ / 待たせる` は、Native が ❌ なのに、選択肢 un.Wait に `@reject` が無い"]
#guard native ["call.OfValue", "pick.OfValue"] ==
  ["native.source: 対応表の行 `待つ / 待たせる` は、Native が ❌ なのに、選択肢 mod.Wait、un.Wait に `@reject` が無い"]
#guard sv ["prim.Lambda", "type.Float"] ==
  ["sv.source: 対応表の行 `小数` は、SV が ❌ なのに、選択肢 atom.Float に `@reject` が無い"]
#guard sv [] == [
  "sv.source: 対応表の行 `ラムダ` は、SV が ❌ なのに、選択肢 prim.Lambda に `@reject` が無い",
  "sv.source: 対応表の行 `小数` は、SV が ❌ なのに、選択肢 type.Float、atom.Float に `@reject` が無い"]
-- 表に無い機能は、受け付けないと書いたバックエンドでだけ、全て `@reject` する
#guard native ["mod.Wait", "un.Wait", "call.OfValue"] ==
  ["native.source: 表に無い機能 `値の呼び出し` は、native が受け付けないと書いてあるのに、選択肢 pick.OfValue に `@reject` が無い"]
#guard native ["mod.Wait", "un.Wait"] ==
  ["native.source: 表に無い機能 `値の呼び出し` は、native が受け付けないと書いてあるのに、選択肢 call.OfValue、pick.OfValue に `@reject` が無い"]
#guard native [] == [
  "native.source: 対応表の行 `待つ / 待たせる` は、Native が ❌ なのに、選択肢 mod.Wait、un.Wait に `@reject` が無い",
  "native.source: 表に無い機能 `値の呼び出し` は、native が受け付けないと書いてあるのに、選択肢 call.OfValue、pick.OfValue に `@reject` が無い"]
#guard sv ["prim.Lambda", "type.Float", "atom.Float", "call.OfValue"] ==
  ["sv.source: 表に無い機能 `値の呼び出し` は、sv が受け付けないと書いていないのに、選択肢 call.OfValue を `@reject` している"]
-- 対応づけに無い選択肢を `@reject` していれば、食い違い
#guard native (nativeRejects ++ ["other.X"]) ==
  ["native.source: `@reject` した選択肢 other.X が、対応づけのどこにも無い（`support-matrix.txt` の、対応表の行か、`表に無い機能` に書く）"]
-- 対応表に列の無いバックエンド
#guard (compare sheet entries known [{ name := "wasm", grammar := "wasm.source", rejected := [] }]).errors ==
  ["wasm.source: 列 WASM のある表が、対応表に無い"]
#guard (compare sheet entries known [{ name := "x86", grammar := "x86.source", rejected := [] }]).errors ==
  ["x86.source: バックエンド x86 の列が、対応表のどれか分からない（`lean/CmVerify/Bnf/Matrix.lean` の `columns` に足す）"]

/-- 対応づけを `text` にしたときの、対応表との食い違い（バックエンドの文法は無い） -/
def mapped (text : String) : List String := (compare sheet (parseMap text).1 known []).errors

-- 対応表の行は、全て、対応づけに書く
#guard mapped map == []
#guard mapped (map.replace "行 ラムダ\n選択肢 prim.Lambda\n" "") ==
  ["対応表の行 `ラムダ`（6 行）が、対応づけに無い（`行 名前` の後ろに、`選択肢` か `構文で決まらない` を書く）"]
-- 対応表に無い名前、文法に無い選択肢、知らないバックエンド
#guard mapped (map ++ "行 型\n選択肢 type.Float\n") == ["対応づけの 20 行: `型` が、対応表の行に無い（名前を確かめる）"]
#guard mapped (map.replace "prim.Lambda" "prim.Lamda") == ["対応づけの 5 行: 選択肢 prim.Lamda が、文法に無い"]
#guard mapped (map.replace "jit native" "jit linux") ==
  ["対応づけの 16 行: 知らないバックエンド linux（書けるのは、jit、native、wasm、js、sv、uefi、baremetal）"]
-- 対応表に行がある機能と、行に対応づけた選択肢は、表に無い機能に書けない
#guard mapped (map.replace "表に無い機能 値の呼び出し" "表に無い機能 ビット" |>.replace "行 ビット\n選択肢 e.Part\n" "") ==
  ["対応表の行 `ビット`（8 行）が、対応づけに無い（`行 名前` の後ろに、`選択肢` か `構文で決まらない` を書く）",
   "対応づけの 14 行: `ビット` は、対応表に行がある（`行` で書く）"]
#guard mapped (map.replace "選択肢 call.OfValue pick.OfValue" "選択肢 call.OfValue e.Part") ==
  ["対応づけの 16 行: 選択肢 e.Part は、対応表の行 `ビット` にも対応づけてある（`表に無い機能` から消す）"]

-- 食い違いが無いときも、比べた行を全て出す
#guard (compare sheet entries known [{ name := "native", grammar := "native.source", rejected := nativeRejects }]).lines == [
  "- 対応表: バックエンドの列がある表 1 個（構文（6 行））の、行 6 個を読んだ",
  "- バックエンドの列が無いので、読まなかった表 1 個（機能（14 行から、1 行））",
  "- 対応づけ: 選択肢を書いた行 5 個（選択肢 8 個）、構文で決まらない行 1 個、対応表に行が無い機能 1 個",
  "- 文法が無いので、比べない列 6 個（JIT、WASM、JS、SV、UEFI、baremetal）",
  "- native.source（列 Native）: ✅ 3 行、⚠️ 1 行、❌ 1 行、― 1 行と、`@reject` 4 個を比べる",
  "  - 関数: ✅、選択肢 2 個のうち `@reject` 0 個",
  "  - ラムダ: ✅、選択肢 1 個のうち `@reject` 0 個",
  "  - 小数: ⚠️、選択肢 2 個のうち `@reject` 0 個",
  "  - ビット: ―、選択肢 1 個のうち `@reject` 0 個",
  "  - 検査 `--check`: ✅、構文で決まらない（コマンドの引数で決まる）",
  "  - 待つ / 待たせる: ❌、選択肢 2 個のうち `@reject` 2 個",
  "  - 表に無い機能 値の呼び出し: 受け付けない、選択肢 2 個のうち `@reject` 2 個（言語の決まりで拒否する）"]

end CmVerify.Bnf.Matrix.Test
