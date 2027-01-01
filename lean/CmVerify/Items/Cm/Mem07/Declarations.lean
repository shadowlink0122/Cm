import CmVerify.Items.Cm.Mem07.Shapes

/-!
# CM-MEM-07 の、利用者が定義した型へのポインタの並びと、ポインタへのポインタの宣言

`docs/tutorials/ja/basics/pointers.md` の「ポインタへのポインタ」は、`int*[2] table = [&a, &b];` と `int** pp = &table[0];` を、ローカル変数の宣言の例に挙げている。
指す先を、プリミティブ型に限る文は無いので、構造体、enum、インターフェースへのポインタでも、同じ形で宣言できることを確かめる。

- `declare_local_`: `const` を付けないローカル変数の宣言
- `declare_global_`: グローバル変数の宣言（`docs/design/CANONICAL_SPEC.md` の10.19節は、グローバル変数のアドレスを、初期化子に書ける定数に挙げている）
- `declare_const_`、`declare_other_`: 同じ型を、`const` を付けたローカル変数、仮引数、フィールドに書いた形

ほかの検査は、宣言の書き方の違いで失敗しないように、`typedef` の別名で宣言している。
-/

namespace CmVerify.Items.Cm.Mem07

private def dog : String := "struct Dog { int n; }"
private def hue : String := "enum Hue { RED = 3, BLUE = 9 }"
private def two : List String := ["Dog a = Dog{n: 41};", "Dog b = Dog{n: 52};"]
private def cat : List String := [dog, "interface Named { int id(); }", "impl Dog for Named { int id() { return self.n; } }"]

/-- `const` を付けないローカル変数の宣言 -/
def localDeclarations : List ExecCase := [
  plain "declare_local_struct_array" [dog] (two ++ ["Dog*[2] refs = [&a, &b];", "println(\"{refs[0]->n} {refs[1]->n}\");"]) ["41 52"],
  plain "declare_local_struct_slice" [dog] (two ++ ["Dog*[] refs = [&a, &b];", "println(\"{refs[0]->n} {refs[1]->n}\");"]) ["41 52"],
  plain "declare_local_struct_pointer" [dog] (two ++ ["Dog* p = &b;", "Dog** pp = &p;", "println(\"{(*pp)->n}\");"]) ["52"],
  plain "declare_local_struct_row" [dog] ["Dog[2] ds = [Dog{n: 41}, Dog{n: 52}];", "Dog[2]* row = &ds;", "println(\"{(*row)[1].n}\");"] ["52"],
  plain "declare_local_enum_array" [hue] ["Hue a = Hue::RED;", "Hue b = Hue::BLUE;", "Hue*[2] refs = [&a, &b];", "int x = *refs[0] as int;", "int y = *refs[1] as int;", "println(\"{x} {y}\");"] ["3 9"],
  plain "declare_local_interface_array" cat (two ++ ["Named*[2] refs = [&a, &b];", "println(\"{refs[0]->id()} {refs[1]->id()}\");"]) ["41 52"] ]

/-- グローバル変数の宣言（`const` を付けた形も並べる） -/
def globalDeclarations : List ExecCase :=
  let dogs := [dog, "Dog g_left = Dog{n: 41};", "Dog g_right = Dog{n: 52};"]
  let both := "println(\"{g_refs[0]->n} {g_refs[1]->n}\");"
  [ plain "declare_global_struct_array" (dogs ++ ["Dog*[2] g_refs = [&g_left, &g_right];"]) [both] ["41 52"],
    plain "declare_global_struct_pointer" (dogs ++ ["Dog* g_one = &g_right;", "Dog** g_two = &g_one;"]) ["println(\"{(*g_two)->n}\");"] ["52"],
    plain "declare_global_int_array" ["int g_left = 41;", "int g_right = 52;", "int*[2] g_refs = [&g_left, &g_right];"] ["println(\"{*g_refs[0]} {*g_refs[1]}\");"] ["41 52"],
    plain "declare_global_const_array" (dogs ++ ["const Dog*[2] g_refs = [&g_left, &g_right];"]) [both] ["41 52"] ]

/-- 同じ型を、ほかの場所に書いた形 -/
def otherDeclarations : List ExecCase := [
  plain "declare_const_struct_array" [dog] (two ++ ["const Dog*[2] refs = [&a, &b];", "println(\"{refs[0]->n} {refs[1]->n}\");"]) ["41 52"],
  plain "declare_const_struct_row" [dog] ["Dog[2] ds = [Dog{n: 41}, Dog{n: 52}];", "const Dog[2]* row = &ds;", "println(\"{(*row)[1].n}\");"] ["52"],
  plain "declare_other_param" [dog, "typedef DogRef = Dog*;", "int second_of(Dog*[2] refs) { return refs[1]->n; }"] (two ++ ["DogRef[2] refs = [&a, &b];", "println(\"{second_of(refs)}\");"]) ["52"],
  plain "declare_other_field" [dog, "struct Pack { Dog*[2] refs; }"] (two ++ ["Pack p = Pack{refs: [&a, &b]};", "println(\"{p.refs[0]->n} {p.refs[1]->n}\");"]) ["41 52"] ]

/-- 宣言の検査は、コンパイルできない形が他の検査を巻き込まないように、1件ずつ別のプログラムにする -/
def declarationBatches : List Batch :=
  [{ name := "declare-other", cases := otherDeclarations }] ++ (localDeclarations ++ globalDeclarations).map fun c => { name := c.name.replace "_" "-", cases := [c] }

#guard localDeclarations.length == 6 && globalDeclarations.length == 4 && otherDeclarations.length == 4

end CmVerify.Items.Cm.Mem07
