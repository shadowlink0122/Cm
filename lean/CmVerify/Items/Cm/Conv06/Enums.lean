import CmVerify.Items.Cm.Conv06.Values

/-!
# CM-CONV-06 の、値enumの値を数値の型の位置に書く検査

`docs/design/CANONICAL_SPEC.md` の10.16節は、ペイロードの無いバリアントだけを持つenum（値enum）を「`int` と互換である」と定めている。
値enumの値を、`as` を書かずに、`int` 以外の数値の型の位置（宣言の初期化、実引数、`return`）に書いたときの値が、バリアントの値を `int` の値として変換した値と同じになることを確かめる。

- `enum_<場所>_var_<変換先>`: enumの型の変数（仮引数）を書く
- `enum_<場所>_name_<変換先>`: バリアントの名前を直接書く

`int` と `long` の位置は `CM-CONV-05` が確かめているので、ここでは扱わない。
バリアントの値は、宣言に全て書き、`int` に収まる値だけにする。
-/

namespace CmVerify.Items.Cm.Conv06

open CmVerify.Spec

/-- 値enumのバリアントの名前と値（負の値、小さい値、`short` に収まらない値、`float` で正確に表せない値） -/
def enumVariants : List (String × Int) :=
  [("Neg", -3), ("Small", 7), ("Wide", 70000), ("Top", 2147483647), ("Low", -2147483647)]

/-- 値enumの宣言 -/
def enumDecl : String :=
  "enum Lv { " ++ ", ".intercalate (enumVariants.map fun (n, v) => s!"{n} = {v}") ++ " }"

/-- 値enumの値を書く位置の型 -/
def enumDsts : List NumTy := [.int .short, .int .uint, .int .ulong, .flt .double, .flt .float]

/-- バリアントの値を、変換先の型へ変換した値の行（値enumの値は `int` の値として扱う） -/
def enumLine (d : NumTy) (what : String) (v : Int) : Line :=
  lineOfCells [cellOf d (convert (.int Implicit.enumSource v) d)] s!"{what} {d.name}({v})"

/-- 値を出力する式 -/
def enumShow (d : NumTy) (e : String) : String := s!"println(\"\{{d.shown e}}\");"

/-- 1つの変換先の型の検査 -/
def enumCasesOf (d : NumTy) : List ExecCase :=
  let dn := d.name
  let n := enumVariants.length
  let arr := s!"Lv[{n}] vs = [{", ".intercalate (enumVariants.map fun (v, _) => s!"Lv::{v}")}];"
  let loop := fun (call : String) => [arr, s!"for (int i = 0; i < {n}; i++) \{", s!"    {call}", "}"]
  let lines := fun (what : String) => enumVariants.map fun (_, v) => enumLine d what v
  let idDecl := s!"{dn} en_id_{dn}({dn} v) \{ return v; }"
  [ { name := s!"enum_init_var_{dn}"
      decls := d.showDecls ++ [enumDecl, s!"void en_init_{dn}(Lv v) \{ {dn} target = v; {enumShow d "target"} }"]
      body := loop s!"en_init_{dn}(vs[i]);"
      expect := lines "enum_init_var" },
    { name := s!"enum_init_name_{dn}"
      decls := d.showDecls ++ [enumDecl]
      body := enumVariants.flatMap fun (v, _) => [s!"{dn} t_{v} = Lv::{v};", enumShow d s!"t_{v}"]
      expect := lines "enum_init_name" },
    { name := s!"enum_arg_var_{dn}"
      decls := d.showDecls ++ [enumDecl, idDecl, s!"void en_arg_{dn}(Lv v) \{ {dn} target = en_id_{dn}(v); {enumShow d "target"} }"]
      body := loop s!"en_arg_{dn}(vs[i]);"
      expect := lines "enum_arg_var" },
    { name := s!"enum_arg_name_{dn}"
      decls := d.showDecls ++ [enumDecl, idDecl]
      body := enumVariants.flatMap fun (v, _) => [s!"{dn} t_{v} = en_id_{dn}(Lv::{v});", enumShow d s!"t_{v}"]
      expect := lines "enum_arg_name" },
    { name := s!"enum_return_var_{dn}"
      decls := d.showDecls ++ [enumDecl, s!"{dn} en_ret_{dn}(Lv v) \{ return v; }"]
      body := loop (enumShow d s!"en_ret_{dn}(vs[i])")
      expect := lines "enum_return_var" },
    { name := s!"enum_return_name_{dn}"
      decls := d.showDecls ++ [enumDecl] ++ enumVariants.map fun (v, _) => s!"{dn} en_ret_{dn}_{v}() \{ return Lv::{v}; }"
      body := enumVariants.map fun (v, _) => enumShow d s!"en_ret_{dn}_{v}()"
      expect := lines "enum_return_name" } ]

/-- 値enumの検査の全て -/
def enumCases : List ExecCase := enumDsts.flatMap enumCasesOf

#guard enumCases.length == 30

-- 期待値は、バリアントの値を `int` の値として変換した値である
#guard (enumLine (.int .short) "" 70000).accepts "4464"
#guard (enumLine (.int .uint) "" (-3)).accepts "4294967293"
#guard (enumLine (.int .ulong) "" (-3)).accepts "18446744073709551613"
#guard (enumLine (.flt .float) "" 2147483647).accepts "1325400064"
#guard (enumLine (.flt .double) "" (-3)).accepts "13837309855095848960"

end CmVerify.Items.Cm.Conv06
