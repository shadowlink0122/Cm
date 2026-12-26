import CmVerify.Items.Cm.Call08.Functions
import CmVerify.Items.Cm.Call08.Others
import CmVerify.Items.Cm.Call08.Rejects
import CmVerify.Items.Cm.Call08.Runtime

/-!
# CM-CALL-08: 利用者が付けた名前と、組み込み、Cライブラリ、生成した名前の衝突

利用者が定義した関数や変数の名前が、組み込みの関数、Cライブラリの関数、ランタイムの関数、コンパイラが生成した名前と同じでも、利用者の定義どおりに動くことを確かめる。
文書が予約している名前（`__` を含む名前）を宣言すると、コンパイルエラーになることも確かめる。
意味論の定義は `CmVerify/Spec/Names.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-call-08.md` にある。

方法は、実行の照合だけである。

検査は、名前1つにつき1つである。
`quick` では、今の `cm` で動く名前を、種類ごとに1つのプログラムへまとめる（コンパイルの失敗、異常終了、出力の消失が起きると、枠組みがまとまりを半分ずつに分けて動かし直し、原因の名前だけを失敗にする）。
`full` では、名前ごとに別のプログラムにする。
今の `cm` でコンパイルできない名前、異常終了する名前、組み込みの機能を壊す名前は、`quick` でも、名前ごとに別のプログラムにする。
-/

namespace CmVerify.Items.Cm.Call08

open CmVerify.Gen
open CmVerify.Spec.Names

/-- 今の `cm` で、同じプログラムの他の検査を巻き込まない検査のまとまり -/
def sharedBatches : List Batch := [
  { name := "builtins", cases := intsCases .builtin builtinNames },
  { name := "memory", cases := intsCases .libc memoryNames },
  { name := "stdio", cases := intsCases .libc stdioNames },
  { name := "process", cases := intsCases .libc processNames },
  { name := "math-ints", cases := intsCases .math mathNames },
  { name := "math-const", cases := mathConstCases },
  { name := "math-runtime", cases := mathRuntimeCases },
  { name := "same-signature", cases := sameCases },
  { name := "runtime", cases := intsCases .runtime runtimeNames ++ intsCases .linker linkerNames },
  { name := "runtime-skipped", cases := skippedCases },
  { name := "generated", cases := genCases ++ [genGlobalCase] },
  { name := "pairs", cases := pairCases },
  { name := "globals", cases := globalNames.map globalCase },
  { name := "locals", cases := localNames.map localCase },
  { name := "members", cases := memberNames.map memberCase },
  { name := "forms", cases := formCases },
  { name := "allowed", cases := allowedCases } ]

/-- 検査ごとに別のプログラムにする検査（コンパイルできない、異常終了する、組み込みの機能を壊す、コンパイルエラーを期待する） -/
def isolatedCases : List ExecCase :=
  [printExample, printlnCase, printIntsCase, panicMessageCase, panicIntsCase] ++ typedBuiltinCases ++
  prefixCases ++ [strlenTypeCase] ++ hijackCases ++ [strcmpIntsCase] ++ compilerCases ++
  globalImportedCases ++ [globalRuntimeCase] ++
  (reservedSites ++ reservedGaps).map (·.toCase) ++ externalCases

/-- 検査を、検査ごとに別のまとまりにする -/
def separate (cs : List ExecCase) : List Batch := cs.map fun c => { name := c.name.replace "_" "-", cases := [c] }

/-- 実行の照合のまとまり（`full` では、名前ごとに別のプログラムにして、コンパイルエラーの検査を足す） -/
def batches (level : Level) (_ : Nat) : List Batch :=
  match level with
  | .quick => sharedBatches ++ separate isolatedCases
  | .full => separate (sharedBatches.flatMap (·.cases) ++ isolatedCases ++
      reservedMore.map (·.toCase) ++ externalMore)

/-- 検査の数 -/
def countOf (level : Level) : Nat := ((batches level 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-CALL-08"
    minCases := 395
    exec := batches }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .full 1).flatMap (·.cases)

/-- コンパイルエラーを期待する検査かどうか -/
def isReject (c : ExecCase) : Bool :=
  match c.ending with
  | .reject _ => true
  | _ => false

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard item.minCases == countOf .quick
-- `full` は、`quick` の検査を全て含む
#guard (batches .quick 1).all fun b => b.cases.all fun c => allCases.any (·.name == c.name)
-- 検査とまとまりの名前は重ならない（まとまりの名前はファイルの名前になるので、大文字と小文字だけの違いも認めない）
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard (dedup ((batches .full 1).map fun b => b.name.toLower)).length == (batches .full 1).length
#guard (dedup ((batches .quick 1).map (·.name))).length == (batches .quick 1).length
-- 1つのまとまりの中で、同じ宣言は同じ文字列であり、利用者の関数の定義は名前ごとに1つである
#guard sharedBatches.all fun b =>
  let ds := dedup (b.cases.flatMap (·.decls))
  let heads := ds.filterMap fun d => (d.splitOn "(").head?
  (dedup heads).length == heads.length
-- `@N` が残っていない
#guard allCases.all fun c => (c.decls ++ c.body).all (!hasText · "@N")
-- 目印（`#` で始まる行）と紛れる行を出力しない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- コンパイルエラーを期待する検査の名前は、`reserved_` か `external_` で始まる
#guard allCases.all fun c => isReject c == (c.name.startsWith "reserved_" || c.name.startsWith "external_")
-- 途中で止まる検査は、1つも期待しない
#guard allCases.all fun c => isReject c || c.ending == .normal
-- `__` を含む名前を書くのは、コンパイルエラーを期待する検査と、予約の対象にならない書き方の検査だけである
#guard allCases.all fun c =>
  isReject c || c.name.startsWith "allowed_" || (c.decls ++ c.body).all (!hasText · "__")

end CmVerify.Items.Cm.Call08
