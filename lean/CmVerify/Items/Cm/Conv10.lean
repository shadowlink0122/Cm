import CmVerify.Items.Cm.Conv10.Extras
import CmVerify.Items.Cm.Conv10.Undecided
import CmVerify.Spec.Union.Test

/-!
# CM-CONV-10: 値からユニオンへの変換（全ての使う場所）

値を、ユニオンの型（`typedef Value = string | int | bool;` の形の型と、型の位置へ直接書いた `int | null` の形の型）が期待される場所へ書いたときに、正しい変種が有効になり、値がその変種の型で入ることを、変換が起こる場所ごとに確かめる。
意味論の定義は `CmVerify/Spec/Union.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-conv-10.md` にある。

方法は、実行の照合だけである（変換した後の値を、全ての変種について `is` で調べ、真になった変種の名前と、その変種の型で取り出した値を、1行に出力して照合する）。
ペイロード付きのenumの変種だけは、`is` で調べずに、他の変種がどれも真でないときに `as` で取り出して出力する（理由は `Conv10/Kinds.lean` の `lateArm` に書く）。

- 使う場所ごとの検査（`Conv10/Places.lean` の表）
  - 型が変種と一致する値は、初期化では全ての値で、代入、実引数、戻り値、構造体リテラルのフィールドでは変種の型ごとに1つの値で、ほかの場所では少数の値で確かめる
  - 変換元の書き方は、変数、変数に `as` を書いた式、リテラル、リテラルに `as` を書いた式
  - 型が変種と一致しない数値（10.3節の「拡大」で、ただ1つの数値の変種へ入る値）と、固定長の配列（スライスの変種へ入る値）
  - インターフェースの変種、固定長の配列の変種、enumの変種を持つユニオン
  - インラインのユニオンと、変種を型の別名で書いたユニオン
- 場所によらない検査（`Conv10/Extras.lean`）
  - 定数として見たときの値が同じ2つの値を、続けて変換する検査と、間に出力を挟む検査の対
  - 同じ変数へ、変種の違う値を続けて入れる検査
  - ユニオンの値の複製（代入と実引数）が、元の値と独立であること
  - チュートリアルのコードの例
  - `as` を書かない格納が、型エラーになるはずの検査
  - ユニオンの型を直接書いた変数の宣言
- 受理するかどうかを文書が決めていない書き方（`Conv10/Undecided.lean`）

まとまりは、場所の組ごとに分ける。
今のコンパイラで変換が入らない場所と、コンパイルできない形は、検査ごとに別のまとまりにする（コンパイルの失敗や異常終了に、他の検査を巻き込まない）。
-/

namespace CmVerify.Items.Cm.Conv10

open CmVerify.Gen
open CmVerify.Spec

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  placeBatches ++
  [ { name := "pairs", cases := twinCases ++ twinPlaceCases },
    { name := "pairs-global", cases := [twinGlobalCase] },
    { name := "switch", cases := switchCases },
    { name := "copy", cases := copyCases },
    { name := "document", cases := documentCases },
    { name := "reject", cases := rejectCases },
    { name := "undecided", cases := undecidedCases } ] ++
  inlineDeclCases.map fun c => { name := c.name.replace "_" "-", cases := [c] }

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-CONV-10"
    minCases := 1204
    exec := batches }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- 検査のソース（宣言と本体）の全ての行 -/
def sourceLines (c : ExecCase) : List String :=
  match c.whole with
  | some src => src.splitOn "\n"
  | none => (c.decls ++ c.body).flatMap (·.splitOn "\n")

/-- 検査ごとに別のまとまりにする場所の、まとまりを分ける語 -/
def apartGroups : List String := dedup ((places.filter (·.apart)).map (·.group))

/-- 本体の文が宣言する変数の名前（`型 名前 = 式;` の形の文だけを見る。型に空白を含む宣言は見ない） -/
def declared (line : String) : Option String :=
  match (line.trimAscii.toString.splitOn " = ").head? with
  | some lhs =>
    let words := lhs.splitOn " "
    let plain := words.length == 2 || (words.length == 3 && (words.head? == some "static" || words.head? == some "const"))
    if plain && (line.splitOn " = ").length > 1 && !hasPart lhs "." && !hasPart lhs "(" && !hasPart lhs "*p" then
      words.getLast?
    else none
  | none => none

#guard declared "int s = 5;" == some "s" && declared "const Tri u = s;" == some "u" && declared "u = s;" == none
#guard declared "Tri[2] arr = [s, b];" == some "arr" && declared "h.held = s;" == none && declared "*p = s;" == none

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard item.minCases == quickCount
-- 検査の数は、検査の量と種によらない
#guard [2, 3, 65537].all fun seed =>
  ((batches .full seed).map (·.cases.length)).foldl (· + ·) 0 == quickCount
-- 検査の名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
-- まとまりの名前は重ならない
#guard
  let names := (batches .quick 1).map (·.name)
  (dedup names).length == names.length
-- 空のまとまりは無い
#guard (batches .quick 1).all fun b => !b.cases.isEmpty
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (sourceLines c).all fun l => !hasPart l "__"
-- 出力されるはずの行は、検査の区切りの目印（`#` で始まる行）と紛れない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- 型エラーを確かめる検査のほかは、どの検査も1行以上を出力する
#guard allCases.all fun c => c.name.startsWith "reject_" || !c.expect.isEmpty
-- 型エラーを確かめる検査は、コンパイラが拒否することを期待する
#guard rejectCases.all fun c =>
  match c.ending with
  | .reject diags => !diags.isEmpty
  | _ => false
-- 検査の作り方の誤りの目印（規定しない値、その値では書けない書き方）は、ソースにも、出力されるはずの行にも無い
#guard allCases.all fun c => (sourceLines c).all (fun l => !hasPart l "@") && c.expect.all fun l => !hasPart l.text "@"
-- 1つの関数の中で、同じ名前の変数を2回宣言しない（検査の本体）
#guard allCases.all fun c =>
  let names := c.body.filterMap declared
  (dedup names).length == names.length
-- 検査ごとに別のまとまりにする場所の検査は、1つのまとまりに1つだけある
#guard apartGroups.all fun g =>
  ((batches .quick 1).filter fun b => b.name.startsWith (g ++ "-")).all (·.cases.length == 1) &&
    (batches .quick 1).any fun b => b.name.startsWith (g ++ "-")
-- ユニオンの値を、出力や文字列の補間へ直接渡さない（出力するのは、補助の関数が作った行と、整数の値だけである）
#guard allCases.all fun c => c.whole.isSome || c.body.all fun l =>
  !hasPart l "println(" || hasPart l "cv_" || hasPart l ".len()" || hasPart l "fp(" || hasPart l ".take(" ||
    hasPart l "::take(" || hasPart l ".put(" || hasPart l "println(\"blank\")" || hasPart l "println(\"none\")"
-- 初期化は、型が変種と一致する全ての値で確かめる（代入、実引数、戻り値、構造体リテラルのフィールドは、変種の型ごとに確かめる）
#guard [("init", exactAll), ("assign", exactTypes), ("arg", exactTypes), ("ret", exactTypes), ("field_init", exactTypes)].all
  fun (place, pairs) =>
    pairs.all fun (sub, s) =>
      allCases.any fun c => c.name == place ++ "_val_" ++ sub.name.toLower ++ "_" ++ s.word ||
        c.name == place ++ "_lit_" ++ sub.name.toLower ++ "_" ++ s.word
-- ユニオンの型は、変種の個数が2つ、3つ、それより多いものを含む
#guard [2, 3, 5, 8].all fun n => subjects.any (·.arms.length == n)

end CmVerify.Items.Cm.Conv10
