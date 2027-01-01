import CmVerify.Items.Cm.Conv09.Extras
import CmVerify.Items.Cm.Conv09.Undecided
import CmVerify.Spec.Upcast.Test

/-!
# CM-CONV-09: 具象の型からインターフェースへの変換（全ての使う場所）

インターフェースを実装した構造体の値（かそのポインタ）を、インターフェースの型が期待される場所へ書いたときに、値からの変換は複製を包み、ポインタからの変換は元の記憶域を指し、インターフェース値のコピーは同じ値を共有することを、変換が起こる場所ごとに確かめる。
意味論の定義は `CmVerify/Spec/Upcast.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-conv-09.md` にある。

方法は、実行の照合だけである（変換そのものは値を計算しないので、証明の対象にしない）。

- 使う場所ごとの検査（`Conv09/Places.lean` の表）
  - 10.18節が名前を挙げている場所は、大きさの違う5つの構造体で確かめる
  - 変換の形は、値からの暗黙の変換、ポインタからの暗黙の変換、`as` による変換（値とポインタ）、境界を持つ型パラメータの値からの `as` による変換
- 場所によらない検査（`Conv09/Extras.lean`）
  - コピー（変数、戻り値、フィールド、配列の要素）、同じ値からの2回の変換、インターフェース値の代入
  - 変換元の式の形を変えた検査
  - 1つのインターフェースを実装した複数の構造体と、複数のインターフェースを実装した1つの構造体
  - 枝ごとに `as` で変換を書いた、三項演算子と式形式の `match`
  - 仕様書とチュートリアルのコードの例
  - コンパイルエラーになるはずの変換
  - ジェネリックな `impl` で実装した構造体からの変換
- 受理するかどうかを文書が決めていない書き方の検査（`Conv09/Undecided.lean`。枝の型の混在と、メソッドの中の `self`）

まとまりは、場所の組と構造体ごとに分ける。
今のコンパイラで変換が入らない場所と、コンパイルできない形は、検査ごとに別のまとまりにする（異常終了やコンパイルの失敗に、他の検査を巻き込まない）。
-/

namespace CmVerify.Items.Cm.Conv09

open CmVerify.Gen
open CmVerify.Spec

/-- 表の場所の、まとまりを分ける語（表に出てくる順） -/
def groups : List String := dedup (places.map (·.group))

/-- 表の場所のまとまり（まとまりを分ける語と構造体ごと） -/
def placeBatches : List Batch :=
  groups.flatMap fun g =>
    (Kind.all ++ [kLow]).filterMap fun k =>
      let cases := (places.filter (·.group == g)).flatMap fun p =>
        if p.kinds.any (·.word == k.word) then ({ p with kinds := [k] } : Place).cases else []
      if cases.isEmpty then none else some { name := s!"{g}-{k.word}", cases }

/-- 10.18節の規則を、構造体ごとに確かめる検査 -/
def ruleCases (k : Kind) : List ExecCase :=
  [copyCase k .val, copyCase k .ptr, twiceCase k .val, twiceCase k .ptr, shareAssignCase k, sharePlacesCase k]

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  placeBatches ++
  Kind.all.map (fun k => { name := s!"rules-{k.word}", cases := ruleCases k }) ++
  Kind.few.map (fun k => { name := s!"source-{k.word}", cases := valueSourceCases k }) ++
  [ { name := "source-more-duo", cases := pointerSourceCases kDuo ++ argSourceCases kDuo },
    { name := "dispatch", cases := dispatchCases ++ sameCases kDuo },
    { name := "branch-each", cases := branchEachCases } ] ++
  Kind.few.map (fun k => { name := s!"multi-{k.word}", cases := [multiCase k .val, multiCase k .as] }) ++
  [ { name := "document", cases := documentCases },
    { name := "reject", cases := rejectCases },
    { name := "undecided", cases := undecidedCases },
    { name := "self-address", cases := [selfAddress] } ] ++
  genericImplCases.map (fun c => { name := c.name.replace "_" "-", cases := [c] })

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-CONV-09"
    minCases := 339
    exec := batches }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- 検査のソース（宣言と本体）の全ての行 -/
def sourceLines (c : ExecCase) : List String :=
  match c.whole with
  | some src => src.splitOn "\n"
  | none => (c.decls ++ c.body).flatMap (·.splitOn "\n")

/-- 今のコンパイラで変換が入らない場所と、コンパイルできない形の、まとまりを分ける語 -/
def aloneGroups : List String :=
  ["static-first-val", "static-first-ptr", "ctor-decl-val", "ctor-decl-ptr", "ctor-expr-val", "iface-arg-val", "iface-arg-ptr", "fnptr-param",
   "enum-payload-val", "enum-payload-ptr", "option-some-val", "global-init-ptr", "global-assign-ptr", "static-init-ptr"]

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
#guard allCases.all fun c => (sourceLines c).all fun l => !hasText l "__"
-- 出力されるはずの行は、検査の区切りの目印（`#` で始まる行）と紛れない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- コンパイルエラーを確かめる検査のほかは、どの検査も1行以上を出力する
#guard allCases.all fun c => c.name.startsWith "reject_" || !c.expect.isEmpty
-- コンパイルエラーを確かめる検査は、診断に含まれるはずの文字列を2つ以上持つ
#guard rejectCases.all fun c =>
  match c.ending with
  | .reject diags => diags.length ≥ 2
  | _ => false
-- 段の並びの誤り（無いセルやインターフェース値を指す、値の世代が足りない）は無い
#guard allCases.all fun c => c.expect.all fun l => !hasText l.text unsoundMark
-- ひな形の目印は、全て置き換わっている
#guard allCases.all fun c => (sourceLines c).all fun l => !hasText l "@"
-- 1つの関数の中で、同じ名前の変数を2回宣言しない（検査の本体）
#guard allCases.all fun c =>
  let names := c.body.filterMap fun l =>
    match (l.trimAscii.toString.splitOn " = ").head? with
    | some lhs =>
      let words := lhs.splitOn " "
      if (words.length == 2 || (words.length == 3 && words.head? == some "static")) && !hasText lhs "." && !hasText lhs "(" then
        words.getLast?
      else none
    | none => none
  (dedup names).length == names.length
-- 表の場所は、設計の文書の番号のうち、検査に入れると決めたものを全て含む
#guard
  ["PL-01", "PL-02", "PL-04", "PL-05", "PL-06", "PL-07", "PL-08", "PL-09", "PL-10", "PL-11", "PL-12", "PL-13",
   "PL-14", "PL-15", "PL-16", "PL-17", "PL-19", "PL-20", "PL-21", "PL-22", "PL-23", "PL-24", "PL-25", "PL-26",
   "PL-27"].all fun pl => places.any (·.pl == pl)
-- 10.18節が名前を挙げている場所（変数、引数、戻り値、構造体のフィールド、固定長配列、グローバル変数と `static` 変数の初期化子）は、全ての構造体にある
#guard ["init_val", "assign_val", "arg_val", "ret_val", "field_init_val", "field_assign_val", "array_lit_val",
        "elem_assign_val", "global_init_val", "static_init_val"].all fun name =>
  Kind.all.all fun k => allCases.any (·.name == s!"{name}_{k.word}")
-- ポインタからの変換は、文書が例を書いている場所（宣言の初期化）で、全ての構造体にある
#guard Kind.all.all fun k => allCases.any (·.name == s!"init_ptr_{k.word}") && allCases.any (·.name == s!"init_ptras_{k.word}")
-- 変換が入らない場所と、コンパイルできない形の検査は、検査ごとに別のまとまりにある
#guard aloneGroups.all fun g =>
  ((batches .quick 1).filter fun b => b.name.startsWith (g ++ "-")).all (·.cases.length == 1) &&
    (batches .quick 1).any fun b => b.name.startsWith (g ++ "-")
#guard (batches .quick 1).all fun b => !b.name.startsWith "generic-impl-" || b.cases.length == 1
-- 値が小さい数だけの構造体 `Low` は、変換が入らない場所の検査だけに使う
#guard (batches .quick 1).all fun b =>
  aloneGroups.any (fun g => b.name.startsWith (g ++ "-") && g != "fnptr-param") ||
    b.cases.all fun c => (sourceLines c).all fun l => !hasText l "Low"
#guard (batches .quick 1).all fun b =>
  !aloneGroups.any (fun g => b.name.startsWith (g ++ "-") && g != "fnptr-param") || b.name.endsWith "-low"
-- インターフェース値を、出力や文字列の補間へ直接渡さない（メソッドの戻り値か、補助の関数が作った行だけを出力する）
#guard allCases.all fun c => c.body.all fun l =>
  !l.startsWith "println(" || !(hasText l "{k}" || hasText l "{p}" || hasText l "{h.p}")

end CmVerify.Items.Cm.Conv09
