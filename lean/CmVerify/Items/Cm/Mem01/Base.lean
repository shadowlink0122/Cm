import CmVerify.Item
import CmVerify.Spec.Layout.Test

/-!
# CM-MEM-01 の、検査に共通の部品

検査に使う型を、Cmのソースでの書き方と、配置を求めるための値（`Spec.Layout.Ty`）の組で表す。
期待値は、どの検査でも、`Spec/Layout.lean` の `sizeOf`、`alignOf`、`offsetAt` に、この値を渡して求める。

型の書き方は、書く場所で変わる。

- `__sizeof__` には、型をそのまま書ける（`int[3]`、`Pair<tiny, long>`、`int[]`）
- `__alignof__` には、後ろに `[N]` や `[]` の付く型と、`*` が2つ以上付く型を、`typedef` の別名で書く（そのまま書くと、今の `cm` では構文エラーになる。そのまま書く形は、`align_direct_` の検査で確かめる）
- 変数の宣言では、ポインタの配列を `typedef` の別名で書く（`Mixed*[3] arr;` の形は、今の `cm` で構文エラーになる）
- 関数ポインタの型は、どの場所でも `typedef` の別名で書く

アドレスは、実行のたびに変わるので、そのものは出力しない。
出力するのは、2つのアドレスの差と、アドレスをアライメントで割った余りだけである。
-/

namespace CmVerify.Items.Cm.Mem01

open CmVerify.Gen
open CmVerify.Spec

/-- 文字列 `s` が `sub` を含むかどうか -/
def hasText (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- 補間の中に式 `e` を書く（`{e}`） -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 式の並びを、空白で区切って1行に出力する文 -/
def printAll (exprs : List String) : String :=
  "println(\"" ++ " ".intercalate (exprs.map hole) ++ "\");"

/-- 数の並びを、空白で区切った1行にする -/
def numbers (ns : List Nat) : String := " ".intercalate (ns.map toString)

/-- 検査の名前に使う名前（`has_slice`）を、型の名前の形（`HasSlice`）にする -/
def camel (tag : String) : String := String.join ((tag.splitOn "_").map String.capitalize)

/-- 型の名前の形（`HasSlice`）を、検査の名前に使う名前（`has_slice`）にする -/
def snake (name : String) : String :=
  String.ofList (name.toList.zipIdx.flatMap fun (c, i) =>
    if c.isUpper then (if i == 0 then [c.toLower] else ['_', c.toLower]) else [c])

/-- 型 `src` の `typedef` の別名の名前 -/
def aliasName (tag : String) : String := "Al" ++ camel tag

/-- 値を書いて読む検査に使えるプリミティブかどうか（整数、`bool`、`char`） -/
def storable : Layout.Prim → Bool
  | .float | .double | .ufloat | .udouble => false
  | _ => true

/-- 構造体の変数から、フィールドや要素をたどる道 -/
structure Path where
  /-- 変数の名前の後ろに付ける式（`.i.l`、`.a[2]`） -/
  access : String
  /-- それぞれの段でたどる番号（`Spec.Layout.offsetAt` に渡す） -/
  indices : List Nat
  /-- 行き先の型 -/
  ty : Layout.Ty
  /-- `&` で位置を取って、`long` へ変換できるかどうか -/
  placeable : Bool
  /-- 行き先がプリミティブなら、その型 -/
  prim : Option Layout.Prim
  deriving Inhabited

/-- 検査に使う型 -/
structure CmTy where
  /-- 検査の名前に使う名前（英小文字、数字、1つずつの `_`） -/
  tag : String
  /-- `__sizeof__` と、構造体のフィールドの宣言に書く表記 -/
  src : String
  /-- `__alignof__` に書く表記 -/
  alignSrc : String
  /-- 変数の宣言に書く表記 -/
  varSrc : String
  /-- 型を使うのに要るトップレベルの宣言（頼る宣言を先に並べる） -/
  decls : List String := []
  /-- 配置を求めるための型 -/
  ty : Layout.Ty
  /-- フィールドと要素をたどる道（構造体と固定長配列） -/
  paths : List Path := []
  /--
  この型の変数を宣言する関数の中に、先に書く文。
  ジェネリック構造体の具体化と、ペイロードに書いた構造体は、その型のローカル変数がプログラムに無いと、今の `cm` が別の配置にする。
  -/
  prelude : List String := []
  /-- 変数や要素の位置を `&` で取って、`long` へ変換できるかどうか -/
  placeable : Bool := true
  /-- 変数や要素の位置は取らないが、構造体のフィールドに置いたときの位置は `&` で取るかどうか -/
  fieldPlaceable : Bool := false
  /-- `T* p = &arr[0];` の形で、ポインタの変数を宣言できるかどうか -/
  pointable : Bool := false
  /-- 構造体かどうか（フィールドの位置を確かめる） -/
  isRecord : Bool := false
  /-- プリミティブなら、その型 -/
  prim : Option Layout.Prim := none
  deriving Inhabited

namespace CmTy

/-- 規則から求めた大きさ -/
def size (t : CmTy) : Option Nat := Layout.sizeOf t.ty

/-- 規則から求めたアライメント -/
def align (t : CmTy) : Option Nat := Layout.alignOf t.ty

/-- 道の先の位置（規則から求めた値） -/
def offsetOf (t : CmTy) (p : Path) : Option Nat := Layout.offsetAt t.ty p.indices

/-- 位置を取れる道 -/
def placeablePaths (t : CmTy) : List Path := t.paths.filter (·.placeable)

/-- 値を書いて読む道（行き先が、整数、`bool`、`char` のもの） -/
def leaves (t : CmTy) : List (Path × Layout.Prim) :=
  t.paths.filterMap fun p =>
    match p.prim with
    | some k => if storable k then some (p, k) else none
    | none => none

end CmTy

/-- プリミティブ -/
def primTy (p : Layout.Prim) : CmTy :=
  { tag := p.name, src := p.name, alignSrc := p.name, varSrc := p.name, ty := .prim p
    pointable := true, prim := some p }

/-- ポインタ（`src` は `int*` の形。変数の宣言には、別名を書く。`alignDirect` が偽なら、`__alignof__` にも別名を書く） -/
def ptrTy (tag src : String) (decls : List String := []) (alignDirect : Bool := true) : CmTy :=
  { tag, src, alignSrc := if alignDirect then src else aliasName tag, varSrc := aliasName tag
    decls := decls ++ [s!"typedef {aliasName tag} = {src};"], ty := .pointer }

/-- 関数ポインタ（`sig` は `int*(int, int)` の形。どの場所でも、別名を書く。位置を `&` で取る形は使わない） -/
def fnTy (tag sig : String) : CmTy :=
  { tag, src := aliasName tag, alignSrc := aliasName tag, varSrc := aliasName tag
    decls := [s!"typedef {aliasName tag} = {sig};"], ty := .function, placeable := false }

/-- `string` と `cstring` -/
def textTy (name : String) : CmTy :=
  { tag := name, src := name, alignSrc := name, varSrc := name, ty := .text }

/-- スライス（`__alignof__` には、別名を書く。スライスの配列は作らないので、位置を取るのは、構造体のフィールドに置いたときだけである） -/
def sliceTy (elem : CmTy) : CmTy :=
  let tag := s!"slice_{elem.tag}"
  { tag, src := s!"{elem.src}[]", alignSrc := aliasName tag, varSrc := aliasName tag
    decls := elem.decls ++ [s!"typedef {aliasName tag} = {elem.src}[];"], ty := .slice
    placeable := false, fieldPlaceable := true }

/-- 固定長配列（`__alignof__` には、別名を書く） -/
def arrayTy (elem : CmTy) (n : Nat) : CmTy :=
  let tag := s!"{elem.tag}_x{n}"
  let src := s!"{elem.varSrc}[{n}]"
  let ends := dedup [0, n - 1]
  { tag, src, alignSrc := aliasName tag, varSrc := src
    decls := elem.decls ++ [s!"typedef {aliasName tag} = {src};"]
    ty := .array elem.ty n
    paths := ends.flatMap fun i =>
      { access := s!"[{i}]", indices := [i], ty := elem.ty, placeable := elem.placeable, prim := elem.prim } ::
      elem.paths.map fun p => { p with access := s!"[{i}]" ++ p.access, indices := i :: p.indices }
    prelude := elem.prelude
    placeable := elem.placeable }

/-- フィールドの並びから、道を作る -/
def fieldPaths (fields : List (String × CmTy)) : List Path :=
  fields.zipIdx.flatMap fun ((name, ft), i) =>
    { access := s!".{name}", indices := [i], ty := ft.ty, placeable := ft.placeable || ft.fieldPlaceable
      prim := ft.prim } ::
    ft.paths.map fun p => { p with access := s!".{name}" ++ p.access, indices := i :: p.indices }

/-- フィールドの宣言の並び（`tiny a; int b;`） -/
def fieldList (fields : List (String × CmTy)) : String :=
  " ".intercalate (fields.map fun (name, ft) => s!"{ft.src} {name};")

/-- 構造体 -/
def structTy (name : String) (fields : List (String × CmTy)) : CmTy :=
  { tag := snake name, src := name, alignSrc := name, varSrc := name
    decls := dedup (fields.flatMap (·.2.decls) ++ [s!"struct {name} \{ {fieldList fields} }"])
    ty := .struct (fields.map (·.2.ty))
    paths := fieldPaths fields
    prelude := dedup (fields.flatMap (·.2.prelude))
    pointable := true, isRecord := true }

/--
ジェネリック構造体の具体化。
`params` は型パラメータの名前、`fields` はフィールドの名前と、型パラメータの番号である。
配置は、型引数を入れたフィールドの並びで求める。
-/
def genericTy (name : String) (params : List String) (fields : List (String × Nat)) (args : List CmTy) : CmTy :=
  let tag := "_".intercalate (snake name :: args.map (·.tag))
  let src := s!"{name}<{", ".intercalate (args.map (·.src))}>"
  let decl := s!"struct {name}<{", ".intercalate params}> \{ " ++
    " ".intercalate (fields.map fun (f, i) => s!"{params.getD i "T"} {f};") ++ " }"
  let actual := fields.map fun (f, i) => (f, args.getD i default)
  { tag, src, alignSrc := src, varSrc := src
    decls := dedup (args.flatMap (·.decls) ++ [decl])
    ty := .struct (actual.map (·.2.ty))
    paths := fieldPaths actual
    prelude := dedup (args.flatMap (·.prelude) ++ [s!"{src} keep_{tag};"])
    pointable := true, isRecord := true }

/-- ペイロードの無いenum（`body` は、波括弧の中身） -/
def plainEnumTy (name body : String) : CmTy :=
  { tag := snake name, src := name, alignSrc := name, varSrc := name
    decls := [s!"enum {name} \{ {body} }"], ty := .plainEnum, pointable := true }

/-- ペイロードに書いた型の、ローカル変数を置く文（構造体のペイロードだけ） -/
def keepPayload (owner : String) (payloads : List CmTy) : List String :=
  payloads.flatMap fun p =>
    p.prelude ++ (if p.isRecord then [s!"{p.varSrc} keep_{owner}_{p.tag};"] else [])

/-- ペイロード付きenum（変種の名前と、ペイロードの型） -/
def taggedEnumTy (name : String) (variants : List (String × Option CmTy)) : CmTy :=
  let payloads := variants.filterMap (·.2)
  let body := ", ".intercalate (variants.map fun (v, p) =>
    match p with
    | some t => s!"{v}({t.src})"
    | none => v)
  { tag := snake name, src := name, alignSrc := name, varSrc := name
    decls := dedup (payloads.flatMap (·.decls) ++ [s!"enum {name} \{ {body} }"])
    ty := .tagged (payloads.map (·.ty))
    prelude := dedup (keepPayload (snake name) payloads)
    pointable := true }

/-- typedefユニオン（変種の型。`null` の変種は、ペイロードが無いので、`withNull` で足す） -/
def unionTy (name : String) (variants : List CmTy) (withNull : Bool := false) : CmTy :=
  let body := " | ".intercalate (variants.map (·.src) ++ (if withNull then ["null"] else []))
  { tag := snake name, src := name, alignSrc := name, varSrc := name
    decls := dedup (variants.flatMap (·.decls) ++ [s!"typedef {name} = {body};"])
    ty := .tagged (variants.map (·.ty))
    prelude := dedup (keepPayload (snake name) variants)
    pointable := true }

#guard hole "x.a" == "{x.a}"
#guard printAll ["x.a", "x.b"] == "println(\"{x.a} {x.b}\");"
#guard numbers [0, 4, 8] == "0 4 8"
#guard camel "has_slice" == "HasSlice" && camel "int_x3" == "IntX3"
#guard snake "HasSlice" == "has_slice" && snake "Mixed" == "mixed" && snake "PermTsil" == "perm_tsil"
#guard aliasName "p_int" == "AlPInt"

end CmVerify.Items.Cm.Mem01
