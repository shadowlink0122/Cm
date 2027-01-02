import CmVerify.Gen.Batches

/-!
# 戻り値の種類と、実引数の整数の幅の変換

関数の戻り値は、大きさと種類によって、レジスタで返すか、呼び出し元が用意した領域に書く。
実引数の渡り方が、戻り値の種類で変わらないことを確かめる。

検査の名前は `return_<戻り値>_<呼ぶもの>_<実引数>` である。

- 仮引数は `long` で、`int` の負の数、`uint` と `utiny` の一番上のビットが1の値を渡す
- 後ろの実引数の型（`bool`、`uint`、`int`、`string`）を変える
-/

namespace CmVerify.Items.Cm.Conv06Callee

open CmVerify.Gen

/-- 戻り値の種類（`@N` は検査ごとに違う番号。`make` は仮引数 `k` から作る値、`read` は変数 `v` から `long` を読む式） -/
structure Result where
  tag : String
  title : String
  decls : List String := []
  ty : String
  make : String
  read : String
  deriving Inhabited

def bodyDecl : String := "struct Body@N { long a; long b; long c; }"

def results : List Result := [
  { tag := "long", title := "`long`", ty := "long", make := "k", read := "v" },
  { tag := "pair", title := "16バイトの構造体", decls := ["struct Ret@N { long a; long b; }"], ty := "Ret@N", make := "Ret@N{a: k, b: 1}", read := "v.a" },
  { tag := "text", title := "文字列と `long` の構造体（24バイト）", decls := ["struct Ret@N { string n; long a; bool z; }"], ty := "Ret@N", make := "Ret@N{n: \"x\", a: k, z: true}", read := "v.a" },
  { tag := "wide", title := "48バイトの構造体", decls := ["struct Ret@N { long[6] q; }"], ty := "Ret@N", make := "Ret@N{q: [1, 2, 3, 4, 5, k]}", read := "v.q[5]" },
  { tag := "generic", title := "ジェネリック構造体", decls := ["struct Ret@N<Item> { Item a; long b; long c; }"], ty := "Ret@N<long>", make := "Ret@N<long>{a: k, b: 1, c: 2}", read := "v.a" },
  { tag := "payload", title := "構造体のペイロードを持つenum", decls := [bodyDecl, "enum Ret@N { Full(Body@N), Empty }", "long read@N(Ret@N v) { return match (v) { Ret@N::Full(b) => b.a, Ret@N::Empty => 0 as long }; }"], ty := "Ret@N", make := "Ret@N::Full(Body@N{a: k, b: 1, c: 2})", read := "read@N(v)" },
  { tag := "option", title := "構造体の `Option`", decls := [bodyDecl, "long read@N(Option<Body@N> v) { return match (v) { Option::Some(b) => b.a, Option::None => 0 as long }; }"], ty := "Option<Body@N>", make := "Option::Some(Body@N{a: k, b: 1, c: 2})", read := "read@N(v)" },
  { tag := "small_option", title := "`Option<long>`", ty := "Option<long>", make := "Option::Some(k)", read := "v.unwrap_or(0)" },
  { tag := "array", title := "固定長配列", decls := ["typedef Ret@N = long[3];"], ty := "Ret@N", make := "[k, 1, 2]", read := "v[0]" },
  { tag := "union", title := "構造体を変種に持つユニオン", decls := [bodyDecl, "typedef Ret@N = int | Body@N;", "long read@N(Ret@N v) { return (v as Body@N).a; }"], ty := "Ret@N", make := "(Body@N{a: k, b: 1, c: 2} as Ret@N)", read := "read@N(v)" },
  { tag := "slice", title := "スライス", ty := "long[]", make := "[k, 1, 2]", read := "v[0]" },
  { tag := "interface", title := "インターフェースの値", decls := ["interface Face@N { long area(); }", bodyDecl, "impl Body@N for Face@N { long area() { return self.a; } }"], ty := "Face@N", make := "Body@N{a: k, b: 1, c: 2}", read := "v.area()" },
  { tag := "string", title := "文字列", ty := "string", make := "\"{k}\"", read := "v" } ]

/-- 呼ぶもの（`@R` は戻り値の型、`@V` は戻り値、`@O` は後ろの仮引数の型、`@A` は実引数の並び） -/
structure Callee where
  tag : String
  title : String
  decls : List String
  pre : List String := []
  call : String
  deriving Inhabited

def callees : List Callee := [
  { tag := "function", title := "関数", decls := ["@R make@N(long k, @O o) { return @V; }"], call := "make@N(@A)" },
  { tag := "method", title := "メソッド", decls := ["struct Tool@N { int z; }", "impl Tool@N { @R make(long k, @O o) { return @V; } }"], pre := ["Tool@N t = Tool@N{z: 1};"], call := "t.make(@A)" },
  { tag := "static", title := "静的メソッド", decls := ["struct Tool@N { int z; }", "impl Tool@N { static @R make(int z, long k, @O o) { return @V; } }"], call := "Tool@N::make(1, @A)" },
  { tag := "generic_function", title := "ジェネリック関数", decls := ["<Item> @R make@N(Item z, long k, @O o) { return @V; }"], call := "make@N(\"q\", @A)" },
  { tag := "generic_method", title := "ジェネリック構造体のメソッド", decls := ["struct Tool@N<Item> { Item z; }", "impl<Item> Tool@N<Item> { @R make(long k, @O o) { return @V; } }"], pre := ["Tool@N<int> t = Tool@N<int>{z: 1};"], call := "t.make(@A)" } ]

/-- 実引数（名前、変数の型と値、後ろの仮引数の型、後ろの実引数） -/
def arguments : List (String × String × String × String × String) := [
  ("negative_bool", "int", "-7", "bool", "true"), ("negative_uint", "int", "-7", "uint", "(3 as uint)"), ("negative_int", "int", "-7", "int", "3"),
  ("high_int", "uint", "4000000000", "int", "3"), ("high_uint", "uint", "4000000000", "uint", "(3 as uint)"), ("byte_string", "utiny", "200", "string", "\"s\"") ]

def returnCase (r : Result) (c : Callee) (a : String × String × String × String × String) (i : Nat) : ExecCase :=
  let (tag, ty, value, next, arg) := a
  let fill (t : String) : String :=
    ((((t.replace "@R" r.ty).replace "@V" r.make).replace "@O" next).replace "@A" ("s, " ++ arg)).replace "@N" (toString i)
  { name := s!"return_{r.tag}_{c.tag}_{tag}"
    decls := (r.decls ++ c.decls).map fill
    body := ([s!"{ty} s = {value};"] ++ c.pre ++ ["@R v = " ++ c.call ++ ";", "println(\"{" ++ r.read ++ "}\");"]).map fill
    expect := [.exact value s!"{r.title}を返す{c.title}の、`long` の仮引数へ渡した `{ty}` の {value}（後ろの実引数は `{next}`）"] }

/-- 戻り値の種類ごとの検査 -/
def returnCases (r : Result) : List ExecCase :=
  (callees.flatMap fun c => arguments.map fun a => (c, a)).zipIdx.map fun ((c, a), i) => returnCase r c a i

/-- 戻り値の種類ごとに、別のプログラムにする（ジェネリックのenumの大きさは、プログラムの中の一番大きいペイロードで決まる） -/
def returnBatches : List Batch := results.map fun r => { name := s!"callee-return-{r.tag}", cases := returnCases r }

end CmVerify.Items.Cm.Conv06Callee
