import CmVerify.Items.Cm.Call01.Defaults

/-!
# CM-CALL-01: 関数の呼び出し

関数の引数の個数と型、構造体の値渡しと戻り値、再帰、相互再帰が正しく動くことを確かめる。
意味論の定義は `CmVerify/Spec/Call.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-call-01.md` にある。

方法は、実行の照合だけである（呼び出しの規約と再帰は、演算1つだけの関数の証明の対象にならない）。

- 引数の並び（`args_`、`mix_`）と、疑似乱数で選んだ並び（`random_`）
- 型ごとの往復（`type_`、`struct_`）
- 再帰（`rec_`）と相互再帰（`mutual_`）
- 呼び出しの形（`form_`）、デフォルト引数（`default_`）、文書の例（`example_`）
- コンパイルエラー（`reject_`）
- `main` の呼び出し（`main_`）

64ビットの整数を要素にする固定長配列を値で受け渡す関数と、`string` を要素にする固定長配列を値で受け渡す関数は、別のプログラムに分ける。
-/

namespace CmVerify.Items.Cm.Call01

open CmVerify.Gen
open CmVerify.Spec

/--
疑似乱数で選んだ引数の並び（スカラーと、固定長配列を持たない構造体と、enumとユニオン）。
値の番号も、疑似乱数で選んだ数だけずらす（1つの並びの中では同じ数だけずらすので、隣にある同じ型の引数とは違う番号のままになる）。
-/
def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  let count := match level with
    | .quick => 12
    | .full => 72
  let pool := scalars ++ (integerShapes ++ floatShapes ++ mixedShapes.take 6) ++ [tone, shape, either, ref]
  (List.range count).map fun i =>
    let rs := randoms (seed * 1000 + i) 17
    let size := 3 + rs.headD 0 % 13
    let ks := (rs.drop 1).take size |>.map fun r => pool.getD (r % pool.length) int
    argsCase "random" (toString i) ks (if i % 2 == 0 then "run" else "lit") (rs.getD 16 0 % 1000)

/-- `n` 個ずつのまとまりに分ける -/
def chunk (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * n)).take n }

/-- 構造体の形ごとの検査（仮引数を返す検査に、ローカルを返す検査を続ける） -/
def structCasesOf (k : Kind) : List ExecCase :=
  let echo := echoCase "struct" k
  let made := localCase "struct" k
  [ { echo with decls := echo.decls ++ made.decls, body := echo.body ++ made.body, expect := echo.expect ++ made.expect },
    keepCase "struct" k, chainCase k ]

/-- 検査ごとに別のプログラムにするまとまり -/
def single (c : ExecCase) : Batch := { name := c.name.replace "_" "-", cases := [c] }

def batches (level : Level) (seed : Nat) : List Batch :=
  chunk "args" 12 argCases ++ chunk "mix" 12 mixCases ++
  (kindGroups.map fun (n, ks) => { name := "type-" ++ n, cases := ks.flatMap (kindCasesOf "type") }) ++
  [ { name := "struct-integer-small", cases := (integerShapes.take 9).flatMap structCasesOf },
    { name := "struct-integer-large", cases := (integerShapes.drop 9).flatMap structCasesOf },
    { name := "struct-float", cases := floatShapes.flatMap structCasesOf },
    { name := "struct-mixed", cases := (mixedShapes.take 7).flatMap structCasesOf },
    { name := "struct-fields", cases := (mixedShapes.drop 7).flatMap structCasesOf },
    { name := "recursion", cases := recursionCases },
    { name := "mutual", cases := mutualCases ++ forwardCases },
    { name := "forms", cases := formCases },
    single largeArrayCase,
    { name := "defaults", cases := defaultCases },
    single staticDefaultCase,
    { name := "examples", cases := exampleCases },
    { name := "rejects", cases := rejectCases },
    { name := "rejects-default-type", cases := defaultTypeCases },
    { name := "main-calls", cases := mainCases } ] ++
  chunk "default-value" 28 valueCases ++ [{ name := "rejects-default-param", cases := paramCases }] ++
  chunk "random" 12 (randomCases level seed)

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

def item : Item :=
  { id := "CM-CALL-01"
    minCases := 532
    exec := batches }

/-- 検査のソースの全ての行 -/
def sourceLines (c : ExecCase) : List String :=
  match c.whole with
  | some src => src.splitOn "\n"
  | none => (c.decls ++ c.body).flatMap (·.splitOn "\n")

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard item.minCases == allCases.length
-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard
  let names := (batches .quick 1).map (·.name)
  (dedup names).length == names.length
#guard
  let names := (batches .full 3).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (sourceLines c).all fun l => !Str.hasSub l "__"
-- 出力されるはずの行は、検査の区切りの目印（`#` で始まる行）と紛れない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- 意味論が値を定めない呼び出しは、検査に入れない
#guard allCases.all fun c => c.expect.all fun l => l.text != "定義されない呼び出し" && !Str.hasSub l.text "範囲の外の値"
-- コンパイルエラーを期待する検査は、名前が `reject_` で始まり、照合する診断を持つ。ほかの検査は、1行以上を出力する
#guard allCases.all fun c =>
  match c.ending with
  | .reject diags => c.name.startsWith "reject_" && !diags.isEmpty && c.expect.isEmpty
  | _ => !c.name.startsWith "reject_" && !c.expect.isEmpty
-- 64ビットの整数の配列を値で渡す検査と、`string` の配列を値で渡す検査は、同じプログラムに入らない
#guard (batches .quick 1).all fun b =>
  let has := fun (ty : String) => b.cases.any fun c => c.decls.any (Str.hasSub · (ty ++ " v"))
  !(has "long[2][3]" && has "string[2]")

end CmVerify.Items.Cm.Call01
