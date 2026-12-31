import CmVerify.Items.Cm.Conv07.Branches
import CmVerify.Items.Cm.Conv07.Places
import CmVerify.Items.Cm.Conv07.Undecided
import CmVerify.Spec.SliceCopy.Test

/-!
# CM-CONV-07: 配列からスライスへの変換（全ての使う場所）

固定長の配列の値を、スライスの型が期待される場所へ渡したときに、同じ長さで同じ要素を持つスライスへ変換されることと、変換が要素の複製であることを、変換が起こる場所ごとに確かめる。
意味論の定義は `CmVerify/Spec/SliceCopy.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-conv-07.md` にある。

方法は、実行の照合だけである（変換は、ランタイムの関数の呼び出しになるので、証明の対象にしない）。

- 文書が変換を定めている場所（宣言の初期化と、スライスの仮引数）の検査
  - 要素の型は、整数の8つの型、`bool`、`char`、浮動小数の4つの型、`string`、構造体、ポインタ
  - 変換元は、ローカル変数、配列リテラル、仮引数
  - ユニオンのスライスの変種への `as` による格納も、文書が変換を定めているので、全ての要素の型で確かめる（`Conv07/Places.lean` の表の `union_cast`）
- 変換元の経路を変えた検査（ループで作った配列、`const`、グローバル変数、フィールド、ポインタ経由のフィールド、配列の配列の要素、関数の戻り値）
- 配列の長さを変えた検査（1、2、40）
- それ以外の場所の検査（`Conv07/Places.lean` の表）
- 三項演算子と式形式の `match` の枝に書いた配列リテラル（`Conv07/Branches.lean`）
- 受理するかどうかを文書が決めていない書き方、コンパイルエラーになる複合代入、メソッドへ渡す `double` の配列リテラル（`Conv07/Undecided.lean`）

まとまりは、要素の型ごとに分ける。
64ビットの整数の配列を値で受け取る関数と、`string` の配列を値で受け取る同じ形の関数を1つのプログラムに並べると、`-O2` 以上でコンパイラが異常終了するので、要素の型の違う検査を同じまとまりに入れない。
変換が入らない不具合が見つかっている場所は、場所ごとに別のまとまりにする。
-/

namespace CmVerify.Items.Cm.Conv07

open CmVerify.Gen
open CmVerify.Spec

/-- 文書が変換を定めている場所の検査（変換元は、ローカル変数、配列リテラル、仮引数） -/
def documentedCases (e : Elem) : List ExecCase :=
  documented.flatMap fun (name, shape) =>
    [Src.var, .lit, .param].map fun src => mkCase s!"{name}_{src.word}_{e.tag}" e 3 src shape

/-- 変換元の経路を変える検査に使う要素の型（要素の大きさの違う整数、浮動小数、`string`、構造体） -/
def sourceElems : List Elem := [.int .int, .int .tiny, .int .short, .int .long, .float .double, .text, .record]

/-- 変換元の経路を変えた検査（宣言の初期化と、スライスの仮引数） -/
def sourceCases (e : Elem) : List ExecCase :=
  [("init", initShape), ("arg", argShape)].flatMap fun (name, shape) =>
    [Src.built, .const, .global, .field, .ptrField, .elem, .call].map fun src =>
      mkCase s!"{name}_{src.word}_{e.tag}" e 3 src shape

/-- 配列の長さを変えた検査（宣言の初期化と、スライスの仮引数。長さは1、2、40） -/
def lengthCases (e : Elem) : List ExecCase :=
  [1, 2, 40].flatMap fun n =>
    [("init", initShape), ("arg", argShape)].flatMap fun (name, shape) =>
      [Src.var, .lit, .built].map fun src => mkCase s!"{name}_{src.word}_{e.tag}_len{n}" e n src shape

/-- 表の場所の、まとまりを分ける語（表に出てくる順） -/
def groups : List String := dedup (places.map (·.group))

/-- 表の場所のまとまり（まとまりを分ける語と要素の型ごと） -/
def placeBatches : List Batch :=
  groups.flatMap fun g =>
    Elem.all.filterMap fun e =>
      let cases := (places.filter fun p => p.group == g && p.elems.contains e).flatMap (·.cases e)
      if cases.isEmpty then none else some { name := s!"{g}-{e.tag}", cases }

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch :=
  Elem.all.map (fun e => { name := s!"doc-{e.tag}", cases := documentedCases e }) ++
  sourceElems.map (fun e => { name := s!"src-{e.tag}", cases := sourceCases e }) ++
  Elem.few.map (fun e => { name := s!"len-{e.tag}", cases := lengthCases e }) ++
  placeBatches ++ forkBatches ++
  [ { name := "literal-double", cases := doubleLiterals }, { name := "undecided", cases := undecidedCases }, { name := "reject", cases := compoundRejects } ]

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-CONV-07"
    minCases := 1096
    exec := batches }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

/-- 検査のソース（宣言と本体）の全ての行 -/
def sourceLines (c : ExecCase) : List String := (c.decls ++ c.body).flatMap (·.splitOn "\n")

/-- 文字列が、もう1つの文字列を含むかどうか -/
def hasText (s part : String) : Bool := (s.splitOn part).length > 1

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard item.minCases == quickCount
-- 検査の数は、検査の量と種によらない
#guard [2, 3, 20261223].all fun seed =>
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
-- 型エラーを確かめる検査のほかは、どの検査も1行以上を出力する
#guard allCases.all fun c => c.name.startsWith "reject_" || !c.expect.isEmpty
-- 段の並びの誤り（まだ作っていないスライスの出力）は無い
#guard allCases.all fun c => c.expect.all fun l => l.text != "検査の作り方の誤り"
-- 1つの関数の中で、同じ名前の変数を2回宣言しない（検査の本体と、仮引数で受け取る形の関数）
#guard allCases.all fun c =>
  let bodies := [c.body] ++ (c.decls.filter (·.startsWith "void run_")).map (·.splitOn "\n")
  bodies.all fun lines =>
    let names := lines.filterMap fun l =>
      match (l.trimAscii.toString.splitOn " = ").head? with
      | some lhs =>
        let words := lhs.splitOn " "
        if words.length == 2 && !hasText lhs "." && !hasText lhs "(" then words.getLast? else none
      | none => none
    (dedup names).length == names.length
-- 文書が変換を定めている場所の検査は、全ての要素の型にある
#guard Elem.all.all fun e =>
  documented.all fun (name, _) =>
    [Src.var, .lit, .param].all fun src => allCases.any (·.name == s!"{name}_{src.word}_{e.tag}")
-- ユニオンのスライスの変種への格納の検査は、全ての要素の型にある
#guard Elem.all.all fun e =>
  [Src.var, .param].all fun src => allCases.any (·.name == s!"union_cast_{src.word}_{e.tag}")
-- 表の場所は、設計の文書の番号 `PL-02` から `PL-27` のうち、`PL-03`（複合代入の右辺。対象にしない）と `PL-04`（関数の実引数。`documented` の形で確かめる）の他の全てを含む
#guard
  let want := (List.range 26).map (fun i => i + 2) |>.filter (· != 3) |>.filter (· != 4)
  want.all fun i => places.any (·.pl == (if i < 10 then s!"PL-0{i}" else s!"PL-{i}"))

end CmVerify.Items.Cm.Conv07
