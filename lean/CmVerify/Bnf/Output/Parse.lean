import CmVerify.Bnf.Output.Table
import CmVerify.Bnf.Parse.Earley

/-!
# 出力の構文解析

出力の文法の表（`Output/Table.lean`）を引いて、字句の並びを先頭から1回だけ読む。
後戻りをしないので、かかる時間は入力の長さに比例する。

- これから読む記号の並びをスタックに持ち、先頭が規則なら、次の字句（決まらない所は、その次の字句も）から選択肢を引いて、その右辺に置き換える
- 先頭が字句なら、次の字句と比べて、1つ進む
- 読みながら、使った生成規則を数える（選択肢ごとの回数は、ここから分かる）
- 読めない字句があれば、その位置と、そこで期待した字句を返す（期待した字句は、最後に字句を読んだ直後のスタックから求める）
- 繰り返す回数には、入力と文法の大きさから決まる上限を付ける（再帰は末尾の呼び出しだけなので、大きい入力でもスタックを使わない）
-/

namespace CmVerify.Bnf.Output

open CmVerify.Bnf.Parse (Sym Prod)

/-- 構文解析の結果 -/
structure Parsed where
  /-- 生成規則ごとの、使った回数 -/
  uses : Array Nat
  /-- 読めなかった字句の番号（入力の終わりなら、字句の数）と、そこで期待した字句。読めたら `none` -/
  stop : Option (Nat × List String)
  deriving Inhabited

/-- 読めたかどうか -/
def Parsed.ok (p : Parsed) : Bool := p.stop.isNone

/-- 記号の並び（スタック）の先頭に来る字句の類の集合 -/
def expectedOf (t : Table) : List Sym → Nat → Nat
  | [], set => set ||| (1 <<< t.endClass)
  | .term id :: _, set => set ||| t.termSets[id]!
  | .nt a :: rest, set => if t.nullable[a]! then expectedOf t rest (set ||| t.heads[a]!) else set ||| t.heads[a]!

/-- 非終端ごとの、空に導出するときの生成規則の数（空に導出できないものは0） -/
def emptySizes (t : Table) : Array Nat := Id.run do
  let mut size := Array.replicate t.nts.size 0
  for _ in [0:t.nts.size + 1] do
    let mut changed := false
    for p in t.prods do
      if size[p.lhs]! == 0 then
        let inner := p.rhs.foldl (init := some 0) fun total s =>
          match total, s with
          | some n, .nt id => if size[id]! == 0 then none else some (n + size[id]!)
          | _, _ => none
        if let some n := inner then
          size := size.set! p.lhs (n + 1)
          changed := true
    if !changed then break
  return size

/--
字句 `count` 個の入力を読むときの、繰り返す回数の上限。

左再帰の無い文法では、導出の木の節のうち、字句を1つ以上含むものは、先頭の字句ごとに非終端の数までしか無い。
字句を含まない節は、その子として、右辺の長さの分だけぶら下がり、それぞれが、空に導出するときの生成規則の数だけの節を持つ。
-/
def fuelFor (t : Table) (count : Nat) : Nat :=
  let longest := t.prods.foldl (fun n p => max n p.rhs.size) 0
  let empty := (emptySizes t).foldl max 0
  (count + 1) * (t.nts.size * (1 + longest * empty) + 1) + empty + 2

/--
スタック `stack` の記号の並びを、字句の類の並び `classes` の `pos` 番目から読む。
`mark` は、最後に字句を読んだ直後のスタックである。
返すのは、生成規則ごとの使った回数と、読めなかった字句の番号と、そこで期待した字句の類の集合である。
-/
def run (t : Table) (classes : Array Nat) (count : Nat) : Nat → List Sym → List Sym → Nat → Array Nat → Array Nat × Option (Nat × Nat)
  | 0, _, _, pos, uses => (uses, some (pos, 0))
  | _ + 1, [], _, pos, uses =>
    if pos == count then (uses, none) else (uses, some (pos, 1 <<< t.endClass))
  | fuel + 1, .term id :: rest, mark, pos, uses =>
    if t.scans[classes[pos]! * t.terms.size + id]! != 0 then run t classes count fuel rest rest (pos + 1) uses
    else (uses, some (pos, expectedOf t mark 0))
  | fuel + 1, .nt a :: rest, mark, pos, uses =>
    let c := classes[pos]!
    let v := t.choose1[a * t.classes + c]!
    if v == 0 then (uses, some (pos, expectedOf t mark 0))
    else
      let chosen : Except (Nat × Nat) Nat :=
        if v ≤ t.prods.size then .ok (v - 1)
        else
          let fit := t.choose2[v - t.prods.size - 1]!
          match fit.find? (·.2.testBit classes[pos + 1]!) with
          | some (p, _) => .ok p
          | none =>
            -- 次の字句が、この場所に書けるものなら、読めないのは、その次の字句である
            let here := expectedOf t mark 0
            if here.testBit c then .error (pos + 1, fit.foldl (fun set x => set ||| x.2) 0) else .error (pos, here)
      match chosen with
      | .ok p => run t classes count fuel (t.prods[p]!.rhs.foldr (· :: ·) rest) mark pos (uses.modify p (· + 1))
      | .error stop => (uses, some stop)

/-- 字句の並びを、開始の規則から読む -/
def parse (t : Table) (tokens : Array Token) : Parsed :=
  if !t.cycles.isEmpty || !t.conflicts.isEmpty then
    { uses := Array.replicate t.prods.size 0, stop := some (0, ["（文法に、先読みで決められない所があるので、読めない）"]) }
  else
    let classes := (tokens.map t.classOf).push t.endClass |>.push t.endClass
    let (uses, stop) := run t classes tokens.size (fuelFor t tokens.size) [.nt t.start] [.nt t.start] 0 (Array.replicate t.prods.size 0)
    { uses, stop := stop.map fun (pos, set) =>
        (min pos tokens.size, if set == 0 then ["（繰り返す回数の上限を超えた）"] else t.classTexts set) }

/-- 選択肢ごとの、使った回数 -/
def altUses (t : Table) (uses : Array Nat) : Array Nat :=
  t.prods.zipIdx.foldl (init := Array.replicate t.alts.size 0) fun out (p, i) =>
    match p.alt with
    | some a => out.modify a (· + uses[i]!)
    | none => out

/-- 入力を字句に分けて読む（読めなければ、`ファイル:行:列: …` の形の説明を返す） -/
def parseBytes (t : Table) (lexer : Lexer) (file : String) (bytes : ByteArray) : Except String (Array Nat × Nat) :=
  match lexer.tokenize bytes with
  | .error e => .error s!"{file}:{e.line}:{e.col}: どの字句の規則にも一致しない: {e.char}"
  | .ok tokens =>
    let r := parse t tokens
    match r.stop with
    | some (index, expected) => .error (Parse.describe file tokens index expected)
    | none => .ok (r.uses, tokens.size)

end CmVerify.Bnf.Output
