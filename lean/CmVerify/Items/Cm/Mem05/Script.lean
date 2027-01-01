import CmVerify.Items.Cm.Mem05.Kinds

/-!
# CM-MEM-05 の検査の本体の書き方

検査の本体を操作の並び（`Act`）で書き、Cmの文と、期待する行の両方を、同じ並びから作る。
期待する行は、`Spec/Store.lean` の `run` が返す、読んだものの並びから作る。
-/

namespace CmVerify.Items.Cm.Mem05

open CmVerify.Gen
open CmVerify.Spec

/-- 検査の操作（値は、番号で指す） -/
inductive Act where
  /-- リテラルを書いた `push` -/
  | push (v : Nat)
  /-- 番号から値を作る関数の戻り値の `push` -/
  | pushGen (v : Nat)
  /-- `a` から `b` の手前までの番号の値を、ループで `push` する -/
  | fill (a b : Nat)
  /-- リテラルを書いた、定数の添字への代入 -/
  | write (i v : Nat)
  /-- 変数に入れた値の、変数の添字への代入 -/
  | writeVar (i v : Nat)
  /-- 要素を変数へ読んでから出力する -/
  | read (i : Nat)
  /-- 要素を、関数の実引数へ直接書いて出力する -/
  | readArg (i : Nat)
  | pop
  | first
  | last
  | len
  /-- 補助の関数で、長さと全ての要素を1行に出力する -/
  | all
  /-- `for-in` で、全ての要素を1行ずつ出力する（`n` は、そのときの要素の数） -/
  | each (n : Nat)
  deriving Repr, BEq, Inhabited

namespace Act

/-- 意味論の操作 -/
def ops : Act → List (Store.Op Nat)
  | .push v | .pushGen v => [.push v]
  | .fill a b => (List.range (b - a)).map fun i => .push (a + i)
  | .write i v | .writeVar i v => [.write i v]
  | .read i | .readArg i => [.read i]
  | .pop => [.pop]
  | .first => [.first]
  | .last => [.last]
  | .len => [.len]
  | .all => [.all]
  | .each n => .len :: (List.range n).map .read

/-- Cmの文（`xs` はスライスの式、`n` は変数の名前を分ける番号） -/
def code (k : Kind) (xs : String) (n : Nat) : Act → List String
  | .push v => [s!"{xs}.push({k.lit v});"]
  | .pushGen v => [s!"{xs}.push(gen_{k.tag}({v}));"]
  | .fill a b => [s!"for (int i{n} = {a}; i{n} < {b}; i{n}++) \{ {xs}.push(gen_{k.tag}(i{n})); }"]
  | .write i v => [s!"{xs}[{i}] = {k.lit v};"]
  | .writeVar i v => [s!"int i{n} = {i};", s!"{k.ty} v{n} = gen_{k.tag}({v});", s!"{xs}[i{n}] = v{n};"]
  | .read i => [s!"{k.ty} v{n} = {xs}[{i}];", s!"println(show_{k.tag}(v{n}));"]
  | .readArg i => [s!"println(show_{k.tag}({xs}[{i}]));"]
  | .pop => [s!"{k.ty} v{n} = {xs}.pop();", s!"println(show_{k.tag}(v{n}));"]
  | .first => [s!"{k.ty} v{n} = {xs}.first();", s!"println(show_{k.tag}(v{n}));"]
  | .last => [s!"{k.ty} v{n} = {xs}.last();", s!"println(show_{k.tag}(v{n}));"]
  | .len => ["println(\"{" ++ xs ++ ".len()}\");"]
  | .all => [s!"println(line_{k.tag}({xs}));"]
  | .each _ => ["println(\"{" ++ xs ++ ".len()}\");", s!"for ({k.ty} v{n} in {xs}) \{ println(show_{k.tag}(v{n})); }"]

end Act

/-- 操作の並びのCmの文 -/
def codeOf (k : Kind) (xs : String) (acts : List Act) (start : Nat := 0) : List String :=
  acts.zipIdx.flatMap fun (a, i) => a.code k xs (start + i)

/-- 読んだものの、出力の行 -/
def seenLine (k : Kind) : Store.Seen Nat → String
  | .value v => k.shown v
  | .size n => toString n
  | .whole vs => k.line vs

/-- 番号の並び `init` から始めて、操作の並びを行ったときの出力（値を定めない操作を含むときは、目印の `@` にする） -/
def linesOf (k : Kind) (init : List Nat) (acts : List Act) : List String :=
  match Store.run init (acts.flatMap Act.ops) with
  | some (_, seen) => seen.map (seenLine k)
  | none => ["@"]

/-- 操作の並びを行った後の中身 -/
def after (init : List Nat) (acts : List Act) : List Nat := ((Store.run init (acts.flatMap Act.ops)).map (·.1)).getD []

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

/-! ## 要素の型ごとの検査 -/

/-- ローカル変数のスライスへ、操作の並びを行う検査 -/
def localCase (name : String) (k : Kind) (init : List Nat) (acts : List Act) : ExecCase :=
  { name := s!"{name}_{k.tag}", decls := k.decls
    body := [s!"{k.ty}[] xs = {k.arr init};"] ++ codeOf k "xs" acts
    expect := exacts (linesOf k init acts) }

/-- リテラルで作って、定数の添字と、ループで読む -/
def literalCase (k : Kind) : ExecCase :=
  localCase "literal" k (List.range 6) [.len, .read 0, .readArg 1, .read 2, .readArg 3, .read 4, .readArg 5, .all]

/-- 空のスライスへ足していく（容量の拡張をまたいで、100個まで） -/
def pushCase (k : Kind) : ExecCase :=
  localCase "push" k [] [.len, .all, .push 0, .len, .pushGen 1, .push 2, .pushGen 3, .all, .push 4, .len, .all, .fill 5 100, .len, .all,
    .read 0, .readArg 99]

/-- 1つの位置へ書いて、全ての位置を読む -/
def writeCase (k : Kind) : ExecCase :=
  localCase "write" k [] [.fill 0 7, .write 0 20, .all, .writeVar 6 21, .all, .write 3 22, .read 3, .all, .writeVar 3 17, .readArg 3, .all]

/-- 取り出して、足して、空になるまで取り出して、また足す -/
def popCase (k : Kind) : ExecCase :=
  localCase "pop" k [] ([.fill 0 9, .pop, .pop, .len, .push 20, .all] ++ List.replicate 8 .pop ++ [.len, .pushGen 21, .all])

/-- `for-in` で読む -/
def eachCase (k : Kind) : ExecCase := localCase "each" k [0, 1, 2] [.fill 3 12, .each 12]

/-- `first` と `last` で読む -/
def endsCase (k : Kind) : ExecCase :=
  localCase "ends" k (List.range 5) [.first, .last, .len, .push 20, .last, .pop, .pop, .last, .first, .all]

/-- 配列リテラルを返す関数の宣言 -/
def fixedDecl (k : Kind) (vs : List Nat) : String := s!"{k.ty}[] fixed_{k.tag}() \{\n    return {k.arr vs};\n}"

/-- 戻り値と仮引数で受け渡す（戻り値から直接読む形を含む。`convert` の型は、`return` と実引数に直接書いた配列リテラルも通す） -/
def passCase (k : Kind) : ExecCase :=
  let t := k.tag
  let conv := fun (α : Type) (xs : List α) => if k.convert then xs else []
  let poke : List Act := [.writeVar 1 20, .all, .pushGen 21, .last]
  { name := s!"pass_{t}"
    decls := k.decls ++ conv _ [fixedDecl k [2, 3, 4]] ++ [
      s!"{k.ty}[] made_{t}(int n) \{\n    {k.ty}[] out = [];\n    for (int i = 0; i < n; i++) \{\n        out.push(gen_{t}(i));\n    }\n    return out;\n}",
      s!"string at_{t}({k.ty}[] xs, int i) \{\n    return show_{t}(xs[i]);\n}",
      s!"void poke_{t}({k.ty}[] xs, int i, {k.ty} v) \{\n    xs[i] = v;\n    println(line_{t}(xs));\n    xs.push(gen_{t}(21));\n    {k.ty} w = xs.pop();\n    println(show_{t}(w));\n}"]
    body := [s!"{k.ty}[] xs = made_{t}(12);", s!"println(line_{t}(xs));"] ++
      conv _ [s!"println(line_{t}(fixed_{t}()));", s!"println(line_{t}({k.arr [3, 4, 5]}));"] ++
      ["println(\"{made_" ++ t ++ "(11).len()}\");", s!"println(show_{t}(made_{t}(12)[7]));", s!"println(at_{t}(xs, 4));", s!"poke_{t}(xs, 1, gen_{t}(20));"]
    expect := exacts (linesOf k (List.range 12) [.all] ++ conv _ (linesOf k [2, 3, 4] [.all] ++ linesOf k [3, 4, 5] [.all]) ++
      linesOf k (List.range 11) [.len] ++ linesOf k (List.range 12) [.read 7, .read 4] ++ linesOf k (List.range 12) poke) }

/-- 構造体のフィールドに置く（前後のフィールドも読む） -/
def fieldCase (k : Kind) : ExecCase :=
  let acts : List Act := [.all, .fill 3 20, .write 2 22, .writeVar 19 23, .pop, .len, .read 7, .all]
  { name := s!"field_{k.tag}"
    decls := k.decls ++ [s!"struct Bag_{k.tag} \{ tiny head; {k.ty}[] items; int tail; }"]
    body := [s!"Bag_{k.tag} h = Bag_{k.tag}\{head: 11, items: {k.arr [0, 1, 2]}, tail: 22};"] ++ codeOf k "h.items" acts ++
      ["println(\"{h.head} {h.tail}\");"]
    expect := exacts (linesOf k [0, 1, 2] acts ++ ["11 22"]) }

/-- グローバル変数に置く（リテラルで初期化したものと、空で初期化したもの。`convert` でない型は、どちらも空で初期化する） -/
def globalCase (k : Kind) : ExecCase :=
  let g := s!"g_{k.tag}"
  let e := s!"e_{k.tag}"
  let a : List Act := [.all, .fill 4 12, .write 0 20, .writeVar 11 21, .pop, .len, .all]
  let b : List Act := [.len, .push 1, .fill 2 9, .readArg 7, .all]
  { name := s!"global_{k.tag}"
    decls := k.decls ++ [s!"{k.globalTy}[] {g} = {k.arr (if k.convert then [0, 1, 2, 3] else [])};", s!"{k.globalTy}[] {e} = [];"]
    body := (if k.convert then [] else codeOf k g [.fill 0 4] 40) ++ codeOf k g a ++ codeOf k e b 20 ++ [s!"println(line_{k.tag}({g}));"]
    expect := exacts (linesOf k [0, 1, 2, 3] a ++ linesOf k [] b ++ [k.line (after [0, 1, 2, 3] a)]) }

/-- 1つの要素の型の検査 -/
def kindCases (k : Kind) : List ExecCase :=
  [literalCase k, pushCase k, writeCase k, popCase k, eachCase k] ++ (if k.ends then [endsCase k] else []) ++
    [passCase k, fieldCase k, globalCase k]

#guard linesOf int [0, 1] [.len, .readArg 1, .pop, .all] == ["2", "2147483647", "2147483647", "len=1 -2147483648"]
#guard linesOf int [0] [.write 1 2] == ["@"]
#guard codeOf int "xs" [.push 1, .read 0] == ["xs.push(2147483647);", "int v1 = xs[0];", "println(show_int(v1));"]
#guard (writeCase int).expect.length == 6

end CmVerify.Items.Cm.Mem05
