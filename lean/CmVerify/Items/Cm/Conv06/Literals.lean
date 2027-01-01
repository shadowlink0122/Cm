import CmVerify.Items.Cm.Conv06.Shape

/-!
# CM-CONV-06 のジェネリック関数の実引数に書いたリテラル

`docs/design/CANONICAL_SPEC.md` の10.9節は、ジェネリック関数の実引数のうち、型が文脈で決まるものの扱いを定めている。

- 数値のリテラルは、他の実引数で束縛が決まらない型パラメータに対してだけ束縛元になり、リテラルどうしでは浮動小数を優先し、整数は幅の広い型を優先する
- リテラルだけから成る配列リテラルは、他の実引数で決まった束縛を、期待される型として推論される

どちらの場合も、リテラルの値は、束縛された型へ変換される。
期待値は、リテラルの型（整数は `int` か `long`、小数は `double`）の値を、束縛された型へ変換した値である。
負の数は、リテラルに単項の `-` を付けた式なので、書かない（リテラルだけから成る配列リテラルに含まれるかどうかを、文書が定めていない）。
-/

namespace CmVerify.Items.Cm.Conv06

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float

/-- 整数のリテラルの値 -/
def intLit (v : Nat) : Num := .int (literalTy v) v

/-- 小数のリテラルの値（`num / den`。倍精度で正確に表せる値だけに使う） -/
def fracLit (num den : Nat) : Num := .flt .double (ofRat binary64 num den false)

#guard (intLit 70000).init == "70000"
#guard (intLit 3000000000).ty == .int .long
#guard (fracLit 5 2).init == "2.5"

/-- 値を出力する式を、補間に書いた文字列 -/
def shownIn (d : NumTy) (e : String) : String := "{" ++ d.shown e ++ "}"

/--
型パラメータを、数値のリテラルどうしで束縛する検査。
結果を、束縛されるはずの型 `d` の変数に受けて出力する。
-/
def literalPairCase (tag : String) (d : NumTy) (a b : Num) : ExecCase :=
  { name := s!"generic_literal_{tag}"
    decls := d.showDecls ++ ["<T> T lit_first(T a, T b) { return a; }", "<T> T lit_second(T a, T b) { return b; }"]
    body := [
      s!"{d.name} first = lit_first({a.init}, {b.init});",
      s!"{d.name} second = lit_second({a.init}, {b.init});",
      s!"println(\"{shownIn d "first"} {shownIn d "second"}\");" ]
    expect := [lineOfCells [cellOf d (convert a d), cellOf d (convert b d)]
      s!"リテラル {a.init} と {b.init} で束縛した {d.name} の値"] }

/--
他の実引数で束縛の決まった型パラメータの、スライスの仮引数へ、リテラルだけから成る配列リテラルを渡す検査。
要素を1つずつ取り出して出力する。
-/
def arrayLiteralCase (tag : String) (d : NumTy) (lits : List Num) : ExecCase :=
  { name := s!"generic_array_literal_{tag}_{d.name}"
    decls := d.showDecls ++ ["<T> T lit_elem(T first, T[] xs, int k) { return xs[k]; }"]
    body := [
      s!"{d.name} first = {(small d 0).atom};",
      s!"for (int k = 0; k < {lits.length}; k++) \{",
      s!"    {d.name} target = lit_elem(first, [{", ".intercalate (lits.map (·.init))}], k);",
      s!"    println(\"{shownIn d "target"}\");",
      "}" ]
    expect := lits.map fun x => lineOfCells [cellOf d (convert x d)] s!"リテラル {x.init} を {d.name} の要素にした値" }

/-- 配列リテラルに書く整数のリテラル（`int` に収まる値、`short` に収まらない値、`float` で表せない値、`int` に収まらない値） -/
def arrayInts : List Num := [intLit 1, intLit 70000, intLit 16777217, intLit 3000000000]

/-- 配列リテラルに書く、整数と小数のリテラル -/
def arrayFracs : List Num := [intLit 1, fracLit 5 2]

/-- ジェネリック関数の実引数に書いたリテラルの検査 -/
def literalCases : List ExecCase :=
  [ literalPairCase "int_long" (.int .long) (intLit 1) (intLit 5000000000),
    literalPairCase "long_int" (.int .long) (intLit 5000000000) (intLit 1),
    literalPairCase "int_double" (.flt .double) (intLit 1) (fracLit 5 2),
    literalPairCase "double_int" (.flt .double) (fracLit 5 2) (intLit 1),
    literalPairCase "long_double" (.flt .double) (intLit 3000000000) (fracLit 5 2) ] ++
  [NumTy.int .long, .int .short, .int .uint, .flt .double, .flt .float].map (arrayLiteralCase "int" · arrayInts) ++
  [NumTy.flt .double, .flt .float, .int .int].map (arrayLiteralCase "frac" · arrayFracs)

-- 組み合わせの名前は重ならない
#guard (literalCases.map (·.name)).length == (dedup (literalCases.map (·.name))).length

-- 期待値は、全て決まった値である（規定しない行を含まない）
#guard literalCases.all fun c => c.expect.all fun l =>
  match l with
  | .exact _ _ => true
  | _ => false

end CmVerify.Items.Cm.Conv06
