import CmVerify.Items.Cm.Conv12.Base

/-!
# CM-CONV-12 の、実引数の個数で呼ばれるコンストラクタが決まることの検査

コンストラクタの仮引数の個数の並びを変えた構造体を作り、実引数の個数ごとに、呼ばれるコンストラクタと、仮引数に届く値を確かめる。

- 構造体は、どのコンストラクタが呼ばれたかの目印 `mark` と、3つのフィールド `p0`、`p1`、`p2` を持つ
- コンストラクタは、`mark` に自分の目印を入れ、仮引数を順にフィールドへ入れ、仮引数の届かないフィールドへ決まった値を入れる
- 実引数は全て違う値にする（順序の取り違えを見つけるため）
- 期待する行は、`CmVerify/Spec/Construct.lean` の `bare` と `call` が選んだコンストラクタから求める

検査は次のとおりである。

- `shape_<個数の並び>_bare`: 初期化子の無い宣言 `T x;`（引数なしのコンストラクタがあれば呼ばれ、無ければゼロ値になる）
- `shape_<個数の並び>_<形>_0`: 引数なしのコンストラクタを、括弧だけで呼ぶ形（`T x();`、`T x = T();`、`auto x = T();`）
- `shape_<個数の並び>_<形>_<個数>_lit`: 実引数にリテラルを書く形
- `shape_<個数の並び>_<形>_<個数>_run`: 値の配列をループで回し、関数の仮引数で受けた値を実引数にする形
- `reject_count_<個数の並び>_<形>_<個数>`: 個数の合うコンストラクタが無い呼び出しが、コンパイルエラーになること

引数なしのコンストラクタは、必ず先頭に `overload` なしで書く（`docs/design/CANONICAL_SPEC.md` の3.1節の例と同じ並び）。
-/

namespace CmVerify.Items.Cm.Conv12

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Construct

/-- コンストラクタの仮引数の個数の並び（定義の順）で決まる構造体 -/
structure Shape where
  arities : List Nat
  deriving Repr

namespace Shape

/-- 個数の並びをつないだ文字列（名前に使う） -/
def tag (s : Shape) : String := String.join (s.arities.map toString)

/-- 構造体の名前 -/
def ty (s : Shape) : String := s!"Sh{s.tag}"

/-- 意味論の定義に渡す、コンストラクタの一覧（仮引数は全て `int`） -/
def ctors (s : Shape) : Ctors := s.arities.map fun n => List.replicate n (.int .int)

/-- 仮引数を受けるフィールドの数 -/
def slots : Nat := 3

/-- 定義の順で `i` 番目の、仮引数が `n` 個のコンストラクタが `mark` に入れる目印 -/
def mark (i n : Nat) : Int := ((i + 1) * 10 + n : Nat)

/-- 仮引数の届かないフィールド `p<k>` へ、コンストラクタが入れる値 -/
def filler (k : Nat) : Int := -(((k + 1) * 100 : Nat) : Int)

/-- 構造体と、コンストラクタの宣言 -/
def decls (s : Shape) : List String :=
  let fields := String.join ((List.range slots).map fun k => s!" int p{k};")
  let ctor := fun (n i : Nat) =>
    let head := if i == 0 then "self" else "overload self"
    let sets := String.join ((List.range slots).map fun k =>
      if k < n then s!" self.p{k} = a{k};" else s!" self.p{k} = {filler k};")
    s!"    {head}({paramList (List.replicate n "int")}) \{ self.mark = {mark i n};{sets} }"
  [ s!"struct {s.ty} \{ int mark;{fields} }",
    "\n".intercalate ([s!"impl {s.ty} \{"] ++ s.arities.zipIdx.map (fun (n, i) => ctor n i) ++ ["}"]) ]

/-- 変数 `x` の `mark` と3つのフィールドを、1行に出力する文 -/
def showStmt (x : String) : String :=
  printAll (s!"{x}.mark" :: (List.range slots).map fun k => s!"{x}.p{k}")

/-- 呼び出しの結果から決まる、出力の行（コンパイルエラーのときは `none`） -/
def shown (s : Shape) (o : Outcome) (args : List Int) : Option String :=
  match o with
  | .calls i =>
    s.arities[i]?.map fun n =>
      let ps := (List.range slots).map fun k => if k < n then args.getD k 0 else filler k
      " ".intercalate ((mark i n :: ps).map toString)
  | .zero => some (" ".intercalate (List.replicate (slots + 1) "0"))
  | .reject => none

end Shape

/-- 実引数にするリテラルの値（全て違う値） -/
def litArgs (n : Nat) : List Int := (List.range n).map fun k => (((k + 1) * 11 : Nat) : Int)

/-- 関数の仮引数で渡す値の元（配列に入れてループで回す） -/
def seeds : List Int := [7, -40, 2000000]

/-- 元の値 `b` から作る実引数の値（`k` 番目は `b + 500 * k`） -/
def seedArgs (n : Nat) (b : Int) : List Int := (List.range n).map fun (k : Nat) => b + ((500 * k : Nat) : Int)

/-- 初期化子の無い宣言の検査 -/
def bareCase (s : Shape) : Option ExecCase :=
  (bare s.ctors).bind fun o => (s.shown o []).map fun line =>
    { name := s!"shape_{s.tag}_bare"
      decls := s.decls
      body := [s!"{s.ty} x;", Shape.showStmt "x"]
      expect := [Line.exact line s!"{s.ty} x; の mark、p0、p1、p2"] }

/-- 実引数にリテラルを書く検査（個数の合うコンストラクタが無いときは、コンパイルエラーを期待する検査になる） -/
def litCase (s : Shape) (f : Form) (n : Nat) : Option ExecCase :=
  let args := litArgs n
  let call := f.stmt s.ty "x" (args.map toString)
  match Construct.call s.ctors (List.replicate n (.int .int)) with
  | some .reject =>
    some { name := s!"reject_count_{s.tag}_{f.name}_{n}"
           decls := s.decls
           body := [call, printAll ["x.mark"]]
           expect := []
           ending := .reject rejectDiags }
  | some o =>
    (s.shown o args).map fun line =>
      { name := s!"shape_{s.tag}_{f.name}_{n}" ++ (if n == 0 then "" else "_lit")
        decls := s.decls
        body := [call, Shape.showStmt "x"]
        expect := [Line.exact line s!"{call} の mark、p0、p1、p2"] }
  | none => none

/-- 値の配列をループで回し、関数の仮引数で受けた値を実引数にする検査（実引数が1個以上で、受理される呼び出しだけ） -/
def runCase (s : Shape) (f : Form) (n : Nat) : Option ExecCase :=
  if n == 0 then none
  else
    match Construct.call s.ctors (List.replicate n (.int .int)) with
    | some (.calls i) =>
      let fn := s!"sh{s.tag}_{f.name}_{n}"
      let params := (List.range n).map fun k => s!"a{k}"
      let call := f.stmt s.ty "x" params
      let passed := (List.range n).map fun k => if k == 0 then "bases[i]" else s!"bases[i] + {500 * k}"
      some
        { name := s!"shape_{s.tag}_{f.name}_{n}_run"
          decls := s.decls ++ [s!"void {fn}({paramList (List.replicate n "int")}) \{ {call} {Shape.showStmt "x"} }"]
          body := [
            s!"int[{seeds.length}] bases = [{", ".intercalate (seeds.map toString)}];",
            s!"for (int i = 0; i < {seeds.length}; i++) \{",
            s!"    {fn}({", ".intercalate passed});",
            "}" ]
          expect := seeds.filterMap fun b =>
            (s.shown (.calls i) (seedArgs n b)).map fun line =>
              Line.exact line s!"{call} の mark、p0、p1、p2（a0 = {b}）" }
    | _ => none

/-- 受理される呼び出しを確かめる構造体の形 -/
def shapes : List Shape :=
  [[0], [1], [2], [0, 1], [0, 2], [0, 1, 2], [0, 1, 2, 3], [1, 3], [3, 1]].map fun ar => { arities := ar }

/-- 1つの形の、受理される呼び出しの検査 -/
def shapeCasesOf (s : Shape) : List ExecCase :=
  (bareCase s).toList ++
  s.arities.flatMap fun n => Form.all.flatMap fun f =>
    ((litCase s f n).toList.filter fun c => !c.alone) ++ (runCase s f n).toList

/-- 個数の合うコンストラクタが無い呼び出し（個数の並び、実引数の個数、形） -/
def countRejects : List (List Nat × Nat × Form) := [
  -- 引数付きのコンストラクタが1つだけ（多い）
  ([1], 2, .decl), ([1], 3, .decl), ([1], 2, .init), ([1], 2, .auto),
  -- 引数付きのコンストラクタが1つだけ（少ない、多い）
  ([2], 1, .decl), ([2], 3, .decl), ([2], 1, .init),
  -- 引数なしのコンストラクタだけ
  ([0], 1, .decl), ([0], 1, .auto),
  -- 個数の違う複数のコンストラクタ（間の個数、どれよりも多い個数）
  ([0, 2], 1, .decl), ([0, 2], 3, .decl), ([0, 1, 2], 3, .decl), ([0, 1, 2, 3], 4, .decl),
  ([1, 3], 2, .decl), ([3, 1], 2, .init) ]

/-- 個数の合うコンストラクタが無い呼び出しが、コンパイルエラーになることの検査 -/
def countRejectCases : List ExecCase :=
  countRejects.filterMap fun (ar, n, f) => litCase { arities := ar } f n

-- 目印は、コンストラクタごとに違う
#guard shapes.all fun s => (dedup (s.arities.zipIdx.map fun (n, i) => Shape.mark i n)).length == s.arities.length
-- 仮引数の届かないフィールドへ入れる値は、実引数の値と重ならない
#guard (List.range Shape.slots).all fun k =>
  !(litArgs 4).contains (Shape.filler k) && seeds.all fun b => !(seedArgs 4 b).contains (Shape.filler k)
-- 実引数は、全て違う値である
#guard (dedup (litArgs 4)).length == 4 && seeds.all fun b => (dedup (seedArgs 4 b)).length == 4
-- 仮引数の個数は、フィールドの数を超えない
#guard shapes.all fun s => s.arities.all (· ≤ Shape.slots)
-- 個数の並びに、重なりは無い（同じ個数のコンストラクタを2つ書かない）
#guard shapes.all fun s => (dedup s.arities).length == s.arities.length
-- 引数なしのコンストラクタは、先頭に書く
#guard shapes.all fun s => !s.arities.contains 0 || s.arities.head? == some 0

-- 生成するソースの例
#guard (Shape.decls { arities := [0, 2] }) == [
  "struct Sh02 { int mark; int p0; int p1; int p2; }",
  "impl Sh02 {\n    self() { self.mark = 10; self.p0 = -100; self.p1 = -200; self.p2 = -300; }\n    overload self(int a0, int a1) { self.mark = 22; self.p0 = a0; self.p1 = a1; self.p2 = -300; }\n}" ]
#guard (bareCase { arities := [0, 2] }).map (·.body) == some ["Sh02 x;", "println(\"{x.mark} {x.p0} {x.p1} {x.p2}\");"]
-- `Sh02 x;` は引数なしのコンストラクタ、`Sh02 x(11, 22);` は2個のコンストラクタを呼ぶ
#guard (bareCase { arities := [0, 2] }).map (·.expect.map (·.text)) == some ["10 -100 -200 -300"]
#guard (litCase { arities := [0, 2] } .decl 2).map (·.expect.map (·.text)) == some ["22 11 22 -300"]
#guard (litCase { arities := [0, 2] } .decl 0).map (·.body) == some ["Sh02 x();", "println(\"{x.mark} {x.p0} {x.p1} {x.p2}\");"]
-- 引数なしのコンストラクタが無い構造体の、初期化子の無い宣言は、ゼロ値になる
#guard (bareCase { arities := [1, 3] }).map (·.expect.map (·.text)) == some ["0 0 0 0"]
-- 引数なしのコンストラクタが無い構造体の、括弧だけの呼び出しは、検査にしない
#guard (litCase { arities := [1, 3] } .decl 0).isNone
-- 定義の順が違っても、個数の合うコンストラクタが呼ばれる
#guard (litCase { arities := [3, 1] } .decl 1).map (·.expect.map (·.text)) == some ["21 11 -200 -300"]
#guard (litCase { arities := [3, 1] } .init 3).map (·.expect.map (·.text)) == some ["13 11 22 33"]
#guard (runCase { arities := [1, 3] } .decl 3).map (·.expect.map (·.text)) ==
  some ["23 7 507 1007", "23 -40 460 960", "23 2000000 2000500 2001000"]
-- 個数の合うコンストラクタが無い呼び出しは、全て、意味論の定義でコンパイルエラーになる
#guard countRejects.all fun (ar, n, _) =>
  Construct.call (Shape.ctors { arities := ar }) (List.replicate n (.int .int)) == some .reject
#guard countRejectCases.length == countRejects.length && countRejectCases.all (·.alone)
#guard (countRejectCases.map (·.name)).take 2 == ["reject_count_1_decl_2", "reject_count_1_decl_3"]
#guard (shapes.flatMap shapeCasesOf).all (!·.alone)

end CmVerify.Items.Cm.Conv12
