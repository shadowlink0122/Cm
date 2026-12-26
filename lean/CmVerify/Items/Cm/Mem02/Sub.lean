import CmVerify.Items.Cm.Mem02.Places

/-!
# CM-MEM-02 の、低い次元の部分配列を取り出す検査

多次元の配列に、次元の数より少ない添字を付けて、部分配列を取り出す（`Spec.Grid` の規則5）。
取り出した配列が複製であることを、両方向で確かめる。

1. 元の配列の全ての要素へ、位置から決まる違う値を書く
2. 部分配列を取り出して、全ての要素を読む（元の配列の、同じ添字の要素と同じ値である）
3. 取り出した配列の最後の要素へ書いて、取り出した配列と、元の配列の全体を読む（元の配列は変わらない）
4. 元の配列の、取り出した部分の最初の要素へ書いて、元の配列と、取り出した配列の全体を読む（取り出した配列は変わらない）

取り出し方は、次の4つである。

- `typed`: 型を書いた宣言の初期化（`int[4] s = a[1];`）
- `auto`: `auto` の宣言の初期化（`auto s = a[1];`）
- `arg`: 関数の実引数（`take(a[1]);`。関数の中で読み、書き換える。手順は1から3まで）
- `ret`: 関数の戻り値（`return m[i];`）
-/

namespace CmVerify.Items.Cm.Mem02

open CmVerify.Gen
open CmVerify.Spec

/-- 部分配列の取り出し方 -/
inductive Take where
  | typed
  | auto
  | arg
  | ret
  deriving Repr, BEq, Inhabited

namespace Take

/-- 検査の名前に使う名前 -/
def tag : Take → String
  | .typed => "typed"
  | .auto => "auto"
  | .arg => "arg"
  | .ret => "ret"

end Take

/-- 形の、全ての添字が最後の要素を指す添字の並び -/
def lastIndex (sh : Shape) : List Nat := sh.sizes.map (· - 1)

/-- 形の、全ての添字が最初の要素を指す添字の並び -/
def firstIndex (sh : Shape) : List Nat := sh.sizes.map fun _ => 0

/-- 形の、真ん中あたりの要素を指す添字の並び -/
def midIndex (sh : Shape) : List Nat := sh.sizes.map (· / 2)

/-- 部分配列を取り出して、取り出した配列と元の配列を、それぞれ書き換える検査（`outer` は、取り出しに使う添字の並び） -/
def subCase (take : Take) (spot : Spot) (e : Elem) (sh : Shape) (outer : List Nat) : ExecCase :=
  let name := s!"sub_{take.tag}_{caseTail spot e sh}_at_{indexTag outer}"
  let p := place spot e sh name
  let inner := sh.inner outer.length
  let a0 := filled e sh
  let s0 := (a0.sub? outer).getD (zeroed inner)
  let idx1 := lastIndex inner
  let idx2 := outer ++ firstIndex inner
  let k1 := otherCode e (s0.get? idx1 |>.getD none) (sh.count + 6)
  let k2 := otherCode e (a0.get? idx2 |>.getD none) (sh.count + 11)
  let s1 := (s0.set? idx1 (some k1)).getD s0
  let a1 := (a0.set? idx2 (some k2)).getD a0
  let picked := access p.path (outer.map toString)
  let innerTy := arrayTy e inner
  let changeSub (v : String) : List String := [s!"{access v (idx1.map toString)} = {e.gen (toString k1)};"]
  let both : List String :=
    dumpLoop "p" e inner "s" ++ changeSub "s" ++ dumpLoop "q" e inner "s" ++ dumpLoop "r" e sh p.path ++
    [s!"{access p.path (idx2.map toString)} = {e.gen (toString k2)};"] ++
    dumpLoop "t" e sh p.path ++ dumpLoop "u" e inner "s"
  let bothExpect : List Line :=
    dumpLines e s0 "取り出した部分配列" ++ dumpLines e s1 "書き換えた後の、取り出した配列" ++
    dumpLines e a0 "取り出した配列を書き換えた後の、元の配列" ++ dumpLines e a1 "書き換えた後の、元の配列" ++
    dumpLines e s1 "元の配列を書き換えた後の、取り出した配列"
  let fill := p.setup ++ fillLoop "w" e sh p.path
  match take with
  | .typed =>
    { name, imports := ["std::io::print"], decls := p.decls
      body := fill ++ [s!"{innerTy} s = {picked};"] ++ both
      expect := bothExpect }
  | .auto =>
    { name, imports := ["std::io::print"], decls := p.decls
      body := fill ++ [s!"auto s = {picked};"] ++ both
      expect := bothExpect }
  | .arg =>
    let fn := s!"take_{name}"
    { name, imports := ["std::io::print"]
      decls := p.decls ++ [
        "\n".intercalate ([s!"void {fn}({innerTy} m) \{"] ++
          indent (dumpLoop "p" e inner "m" ++ changeSub "m" ++ dumpLoop "q" e inner "m") ++ ["}"]) ]
      body := fill ++ [s!"{fn}({picked});"] ++ dumpLoop "r" e sh p.path
      expect :=
        dumpLines e s0 "関数が受け取った部分配列" ++ dumpLines e s1 "関数の中で書き換えた後の配列" ++
        dumpLines e a0 "関数が書き換えた後の、元の配列" }
  | .ret =>
    let fn := s!"pick_{name}"
    let params := (List.range outer.length).map fun k => s!"int i{k}"
    let args := (List.range outer.length).map fun k => s!"i{k}"
    { name, imports := ["std::io::print"]
      decls := p.decls ++ [
        s!"{innerTy} {fn}({arrayTy e sh} m, {", ".intercalate params}) \{\n    return {access "m" args};\n}" ]
      body := fill ++ [s!"{innerTy} s = {fn}({p.path}, {", ".intercalate (outer.map toString)});"] ++ both
      expect := bothExpect }

-- 取り出しの文の例
#guard ((subCase .typed .local .int (Shape.plain [4, 3]) [1]).body.filter (hasText · " s = ")) == ["int[4] s = a[1];"]
#guard ((subCase .auto .local .int (Shape.plain [2, 3, 5]) [3]).body.filter (hasText · " s = ")) == ["auto s = a[3];"]
#guard ((subCase .typed .local .long (Shape.plain [2, 3, 5]) [3, 1]).body.filter (hasText · " s = ")) == ["long[2] s = a[3][1];"]
#guard (subCase .ret .local .int (Shape.plain [2, 3, 5]) [3, 1]).decls.getLast? == some
  "int[2] pick_sub_ret_local_int_2x3x5_at_3_1(int[2][3][5] m, int i0, int i1) {\n    return m[i0][i1];\n}"
-- 取り出した配列へ書く要素と、元の配列へ書く要素は、違う位置である（部分配列の要素が2個以上のとき）
#guard lastIndex (Shape.plain [4]) == [3] && firstIndex (Shape.plain [4]) == [0]
-- 期待値の例（`int[4][3]` の `a[1]` は、5番目から8番目の要素である）
#guard ((subCase .typed .local .utiny (Shape.plain [4, 3]) [1]).expect.map (·.text)).take 2 == ["11 13 15 17", "11 13 15 39"]

end CmVerify.Items.Cm.Mem02
