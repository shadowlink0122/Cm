import CmVerify.Items.Cm.Conv12.Extras
import CmVerify.Items.Cm.Conv12.Shapes

/-!
# CM-CONV-12: コンストラクタの実引数の個数と型の検査

コンストラクタの呼び出しで、実引数の個数と型が検査されることを確かめる。
合うものは受理されて、実引数の値が正しくコンストラクタへ届き、合わないものはコンパイルエラーになる。
意味論の定義は `CmVerify/Spec/Construct.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-conv-12.md` にある。

方法は、実行の照合だけである（確かめるのは、呼ばれるコンストラクタと、構造体のフィールドに入った値なので、証明の対象にしない）。

- 実引数の個数で、呼ばれるコンストラクタが決まること（`shape_`）
- 仮引数の型ごとに、同じ型の値が届くこと（`kind_`）と、10.3節の表の「拡大」の行の組の値が届くこと（`widen_`）
- 実引数に書いた式の値が届くこと（`expr_`）
- コンストラクタを呼ぶ場所によらないこと（`place_`）
- ジェネリック構造体（`generic_`）、`static` の変数（`static_`）、グローバル変数（`global_`）、チュートリアルの例（`example_`）
- 式の形の呼び出しを、宣言の初期化子の外に書けること（`position_`）
- 個数の合わない呼び出し（`reject_count_`）と、型の合わない呼び出し（`reject_type_`、`reject_generic_`）が、コンパイルエラーになること
- コンパイルエラーの検査が照合する文字列が、型検査の診断の出力と一致すること（`reject_control_`。関数の実引数に書いた対照）

今の `cm` でコンパイルできない検査（`position_`、`global_`、`generic_expr_`）は、同じプログラムの他の検査を巻き込むので、検査ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Conv12

open CmVerify.Gen
open CmVerify.Spec

/-- 個数の並びで選んだ形の検査をまとめる -/
def shapeBatch (name : String) (arities : List (List Nat)) : Batch :=
  { name, cases := (shapes.filter fun s => arities.contains s.arities).flatMap shapeCasesOf }

/-- スカラーと `string` の種類の名前 -/
def scalarNames : List String := ["bool", "char", "string"]

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  [ -- 実引数の個数で、呼ばれるコンストラクタが決まること
    shapeBatch "shapes-single" [[0], [1], [2]],
    shapeBatch "shapes-default" [[0, 1], [0, 2], [0, 1, 2]],
    shapeBatch "shapes-many" [[0, 1, 2, 3]],
    shapeBatch "shapes-ordered" [[1, 3], [3, 1]],
    -- 仮引数の型ごとの検査
    { name := "kinds-ints", cases := intKinds.flatMap kindCasesOf },
    { name := "kinds-scalars"
      cases := (floatKinds ++ otherKinds.filter fun k => scalarNames.contains k.name).flatMap kindCasesOf },
    { name := "kinds-objects"
      cases := (otherKinds.filter fun k => !scalarNames.contains k.name).flatMap kindCasesOf },
    { name := "widen", cases := widenCases },
    -- 実引数に式を書く検査と、呼ぶ場所を変えた検査
    { name := "exprs", cases := exprAllCases },
    { name := "places", cases := placeCases },
    { name := "wide", cases := wideCases },
    -- ジェネリック構造体、`static` の変数、チュートリアルの例
    { name := "generics", cases := genericCases },
    { name := "statics", cases := staticCases },
    -- グローバル変数の宣言の初期化子（今の `cm` でリンクできないので、別のプログラムにする）
    { name := "globals", cases := [globalCase] },
    { name := "examples", cases := exampleCases },
    { name := "examples-inherent", cases := [inherentCase] },
    -- コンパイラが拒否する呼び出し
    { name := "rejects-count", cases := countRejectCases },
    { name := "rejects-type", cases := typeRejectCases ++ genericRejectCases },
    -- 照合する文字列が、型検査の診断の出力と一致することの対照
    { name := "rejects-control", cases := [controlReject] } ] ++
  -- 宣言の初期化子の外の位置と、ジェネリック構造体の式の形（検査ごとに別のプログラム）
  (positionCases ++ genericExprCases).map fun c => { name := c.name.replace "_" "-", cases := [c] }

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-CONV-12"
    minCases := 322
    exec := batches }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- 検査のソース（宣言と本体）の全ての行 -/
def sourceLines (c : ExecCase) : List String :=
  match c.whole with
  | some src => src.splitOn "\n"
  | none => (c.decls ++ c.body).flatMap (·.splitOn "\n")

/-- コンパイルエラーを期待する検査かどうか -/
def isReject (c : ExecCase) : Bool :=
  match c.ending with
  | .reject _ => true
  | _ => false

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
-- 全ての形が、どれかのまとまりに入っている
#guard ((batches .quick 1).filter fun b => b.name.startsWith "shapes-").foldl (fun n b => n + b.cases.length) 0 ==
  (shapes.flatMap shapeCasesOf).length
-- 全ての種類が、どれかのまとまりに入っている
#guard ((batches .quick 1).filter fun b => b.name.startsWith "kinds-").foldl (fun n b => n + b.cases.length) 0 ==
  ((intKinds ++ floatKinds ++ otherKinds).flatMap kindCasesOf).length
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (sourceLines c).all fun l => !hasText l "__"
-- 出力されるはずの行は、検査の区切りの目印（`#` で始まる行）と紛れない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- コンパイルエラーを期待する検査の名前は `reject_` で始まり、それ以外の検査は `reject_` で始まらない
#guard allCases.all fun c => isReject c == c.name.startsWith "reject_"
-- コンパイルエラーを期待する検査のほかは、どの検査も1行以上を出力する
#guard allCases.all fun c => isReject c || !c.expect.isEmpty
-- コンパイルエラーを期待する検査は、エラーの診断の先頭と、型検査の診断にだけ出る位置の行の印を照合する
#guard allCases.all fun c =>
  match c.ending with
  | .reject diags => diags == ["error: ", " --> "]
  | _ => true
-- リンクできない検査（宣言の初期化子の外の位置と、グローバル変数の宣言の初期化子）は、検査ごとに別のまとまりにある
#guard (batches .quick 1).all fun b =>
  !b.cases.any (fun c => c.name.startsWith "position_" || c.name.startsWith "global_") || b.cases.length == 1
-- デストラクタを持つ構造体は使わない
#guard allCases.all fun c => (sourceLines c).all fun l => !hasText l "~self"
-- 1つの関数の中で、同じ名前の変数を2回宣言しない（検査の本体）
#guard allCases.all fun c =>
  let names := c.body.filterMap fun l =>
    match (l.trimAscii.toString.splitOn " = ").head? with
    | some lhs =>
      let words := lhs.splitOn " "
      if (words.length == 2 || (words.length == 3 && words.head? == some "const")) && !hasText lhs "." && !hasText lhs "(" then
        words.getLast?
      else none
    | none => none
  (dedup names).length == names.length

end CmVerify.Items.Cm.Conv12
