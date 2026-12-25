import CmVerify.Items.Cm.Conv05.Types

/-!
# CM-CONV-05 の、enumの値を `as` で整数へ変換する経路

enumの値から整数の型への `as` を、値の置き場所を変えて確かめる。
enum（`Level` と `Edge`）と、変換先の型（整数の8つの型）の組ごとに、次の検査を作る。
どの検査も、宣言の順に、バリアントごとに1行ずつ、変換した値を出力する。

- `name_<型>_<enum>`: バリアントの名前を、出力する式の中で直接変換する
- `local_<型>_<enum>`: バリアントで初期化したローカル変数を変換する
- `localconst_<型>_<enum>`: ローカルの `const` を変換して、ローカルの `const` に入れる
- `globalconst_<型>_<enum>`: グローバルの `const` の初期化子で、バリアントの名前を変換する
- `globalinit_<型>_<enum>`: グローバル変数の初期化子で、バリアントの名前を変換する
- `constenum_<型>_<enum>`: 型がenumのグローバルの `const` を変換する
- `globalenum_<型>_<enum>`: 型がenumのグローバル変数を変換する
- `array_<型>_<enum>`: enumの配列の要素を、ループの中で変換する
- `slice_<型>_<enum>`: enumのスライスの要素を、ループの中で変換する
- `result_<型>_<enum>`: 関数の戻り値を変換する
- `field_<型>_<enum>`: 構造体のフィールドを変換する（前後に `tiny` のフィールドを置く）
- `pointer_<型>_<enum>`: ポインタ越しに読んだ値を変換する
- `method_<型>_<enum>`: メソッドの中で `self` を変換する

仮引数で受けた値を変換する経路は、`CmVerify/Items/Cm/Conv05/Functions.lean` の `to_<型>_<enum>` が通す。
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen
open CmVerify.Spec

/-- 変換を通す経路 -/
structure Path where
  /-- 組み合わせの名前の先頭 -/
  tag : String
  /-- トップレベルの宣言（enumの宣言を除く） -/
  decls : EnumDecl → IntTy → List String
  /-- 検査の本体 -/
  body : EnumDecl → IntTy → List String
  deriving Inhabited

/-- バリアントごとの文を、宣言の順に並べる -/
def perVariant (e : EnumDecl) (f : String → Nat → List String) : List String :=
  e.names.zipIdx.flatMap fun (n, i) => f (e.variant n) i

/-- 式を1行で出力する文 -/
def printOf (expr : String) : String := s!"println(\"\{{expr}}\");"

/-- バリアントを順に返す関数 -/
def pickSource (e : EnumDecl) : String :=
  s!"{e.ty} pick_{e.tag}(int i) \{ {e.ty}[{e.size}] xs = {e.arrayLiteral}; return xs[i]; }"

/-- enumのフィールドを、`tiny` のフィールドで挟んだ構造体 -/
def boxSource (e : EnumDecl) : String := s!"struct Box_{e.tag} \{ tiny head; {e.ty} item; tiny tail; }"

/-- `self` を整数の型へ変換するメソッド -/
def methodSource (e : EnumDecl) : String :=
  let methods := IntTy.arith.map fun t => s!"{t.name} as_{t.name}() \{ return self as {t.name}; }"
  s!"impl {e.ty} \{ {" ".intercalate methods} }"

/-- 経路の全て -/
def paths : List Path := [
  { tag := "name"
    decls := fun _ _ => []
    body := fun e t => perVariant e fun v _ => [printOf s!"{v} as {t.name}"] },
  { tag := "local"
    decls := fun _ _ => []
    body := fun e t => perVariant e fun v i =>
      [s!"{e.ty} d{i} = {v};", s!"{t.name} r{i} = d{i} as {t.name};", printOf s!"r{i}"] },
  { tag := "localconst"
    decls := fun _ _ => []
    body := fun e t => perVariant e fun v i =>
      [s!"const {e.ty} k{i} = {v};", s!"const {t.name} c{i} = k{i} as {t.name};", printOf s!"c{i}"] },
  { tag := "globalconst"
    decls := fun e t => perVariant e fun v i => [s!"const {t.name} GC_{t.name}_{e.tag}_{i} = {v} as {t.name};"]
    body := fun e t => perVariant e fun _ i => [printOf s!"GC_{t.name}_{e.tag}_{i}"] },
  { tag := "globalinit"
    decls := fun e t => perVariant e fun v i => [s!"{t.name} gv_{t.name}_{e.tag}_{i} = {v} as {t.name};"]
    body := fun e t => perVariant e fun _ i => [printOf s!"gv_{t.name}_{e.tag}_{i}"] },
  { tag := "constenum"
    decls := fun e _ => perVariant e fun v i => [s!"const {e.ty} GE_{e.tag}_{i} = {v};"]
    body := fun e t => perVariant e fun _ i => [printOf s!"GE_{e.tag}_{i} as {t.name}"] },
  { tag := "globalenum"
    decls := fun e _ => perVariant e fun v i => [s!"{e.ty} gx_{e.tag}_{i} = {v};"]
    body := fun e t => perVariant e fun _ i => [printOf s!"gx_{e.tag}_{i} as {t.name}"] },
  { tag := "array"
    decls := fun _ _ => []
    body := fun e t => [
      s!"{e.ty}[{e.size}] xs = {e.arrayLiteral};",
      s!"for (int i = 0; i < {e.size}; i++) \{",
      s!"    {t.name} r = xs[i] as {t.name};",
      "    " ++ printOf "r",
      "}" ] },
  { tag := "slice"
    decls := fun _ _ => []
    body := fun e t => [
      s!"{e.ty}[] xs = {e.arrayLiteral};",
      s!"for (int i = 0; i < {e.size}; i++) \{",
      "    " ++ printOf s!"xs[i] as {t.name}",
      "}" ] },
  { tag := "result"
    decls := fun e _ => [pickSource e]
    body := fun e t => [
      s!"for (int i = 0; i < {e.size}; i++) \{",
      "    " ++ printOf s!"pick_{e.tag}(i) as {t.name}",
      "}" ] },
  { tag := "field"
    decls := fun e _ => [boxSource e]
    body := fun e t => perVariant e fun v i =>
      [s!"Box_{e.tag} b{i} = Box_{e.tag} \{ head: 1, item: {v}, tail: 2 };", printOf s!"b{i}.item as {t.name}"] },
  { tag := "pointer"
    decls := fun _ _ => []
    body := fun e t => perVariant e fun v i =>
      [s!"{e.ty} d{i} = {v};", s!"{e.ty}* p{i} = &d{i};", s!"{t.name} r{i} = (*p{i}) as {t.name};", printOf s!"r{i}"] },
  { tag := "method"
    decls := fun e _ => [methodSource e]
    body := fun e t => perVariant e fun v i => [s!"{e.ty} d{i} = {v};", printOf s!"d{i}.as_{t.name}()"] } ]

/-- 経路、enum、型の組の検査 -/
def pathCase (p : Path) (e : EnumDecl) (t : IntTy) : ExecCase :=
  { name := s!"{p.tag}_{t.name}_{e.tag}"
    decls := e.source :: p.decls e t
    body := p.body e t
    expect := e.members.map (toLine e t) }

/-- 1つの経路の、全てのenumと型の検査 -/
def pathCases (p : Path) : List ExecCase :=
  convEnums.flatMap fun e => IntTy.arith.map (pathCase p e)

-- 経路の名前は重ならない
#guard (dedup (paths.map (·.tag))).length == paths.length
-- 検査の本体
#guard ((paths.find? (·.tag == "name")).map fun p => (pathCase p levelEnum .utiny).body) == some [
  "println(\"{Level::Low as utiny}\");",
  "println(\"{Level::Mid as utiny}\");",
  "println(\"{Level::High as utiny}\");" ]
#guard ((paths.find? (·.tag == "pointer")).map fun p => (pathCase p levelEnum .long).body.take 4) == some [
  "Level d0 = Level::Low;",
  "Level* p0 = &d0;",
  "long r0 = (*p0) as long;",
  "println(\"{r0}\");" ]
#guard ((paths.find? (·.tag == "globalconst")).map fun p => (pathCase p levelEnum .utiny).decls) == some [
  "enum Level { Low = -5, Mid, High = 100 }",
  "const utiny GC_utiny_level_0 = Level::Low as utiny;",
  "const utiny GC_utiny_level_1 = Level::Mid as utiny;",
  "const utiny GC_utiny_level_2 = Level::High as utiny;" ]
#guard pickSource levelEnum == "Level pick_level(int i) { Level[3] xs = [Level::Low, Level::Mid, Level::High]; return xs[i]; }"
#guard boxSource levelEnum == "struct Box_level { tiny head; Level item; tiny tail; }"
-- 期待する行は、経路によらない
#guard paths.all fun p => (pathCase p levelEnum .utiny).expect.map (·.text) == ["251", "252", "100"]
#guard paths.all fun p => (pathCase p edgeEnum .tiny).expect.map (·.text) ==
  ["0", "1", "-1", "0", "1", "-1", "0", "0", "0", "-1"]

end CmVerify.Items.Cm.Conv05
