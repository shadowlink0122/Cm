import CmVerify.Items.Cm.Op14.Kinds

/-!
# CM-OP-14 の、使っていない領域の内容に結果が左右されないことの検査

比較の結果が、値の中の使っていない領域（フィールドの間の詰め物と、小さいバリアントが使わないペイロードの領域）の内容に左右されないことを確かめる。

- 対象の型
  - `tiny`、`long`、`tiny` の順のフィールドを持ち、`Eq` を導出した構造体（`PadW`）
  - 同じ並びの、`Eq` を実装していない構造体（`Gap`）をフィールドに持ち、`Eq` を導出した構造体（`PadOuter`）
  - `Gap` をペイロードに持つenum（`PadE`）
  - 大きさの違うペイロードを持つenum（`Mix` は `tiny` と `long`、`Note` は `string` と `tiny`）
- 確かめる値は、全てのビットが1の値や、大きいほうのバリアントを先に置いた場所へ、後から書いて作る
  - 変数への代入、配列の要素への代入、仮引数への代入、関数の中で書き換えてからの戻り値
  - 構造体は、フィールドを1つずつ書き換える経路も通す（変数、配列の要素、仮引数）
- 比べる相手は、新しく作った同じ内容の値と、末尾のフィールド（か、ペイロード）だけが違う値である
- 値を書くのは、代入とフィールドへの書き込みだけである（ポインタを通して、値のバイトを直接書き換えることはしない）
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- 検査する型と、その値の作り方 -/
structure Subject where
  /-- 名前（生成する関数と、検査の名前に使う） -/
  name : String
  /-- Cmのソースでの型 -/
  ty : String
  /-- 型の宣言と、値を作る2つの関数（`fresh_<名前>` は確かめる値、`dirty_<名前>` は先に置く値） -/
  decls : List String
  /-- `head`、`body`、`tail` の値から決まる、確かめる値 -/
  value : Int × Int × Int → Equal.Value
  /-- 式 `x` の指す値のフィールドを、1つずつ書き換える文（書き換えられない型は空） -/
  setFields : String → List String := fun _ => []
  /-- ペイロードにする構造体を書き換えてから、バリアントへ渡して、変数 `x` を作る文（enumの一部だけが持つ） -/
  wrapped : List String := []
  deriving Inhabited

/-- 確かめる値を作る式 -/
def Subject.fresh (s : Subject) (h b t : String) : String := s!"fresh_{s.name}({h}, {b}, {t})"

/-- 先に置く値を作る式 -/
def Subject.dirty (s : Subject) : String := s!"dirty_{s.name}()"

/-- 全てのビットが1の値を入れる変数の宣言（`tiny` と `long`） -/
def onesDecls : String := "tiny ones8 = -1; long ones64 = -1;"

/-- 詰め物のある構造体のフィールドの値（`Gap` の値と同じ） -/
def gapValue (v : Int × Int × Int) : List Equal.Value := [.int 8 v.1, .int 64 v.2.1, .int 8 v.2.2]

/-- `Eq` を導出した、詰め物のある構造体 -/
def padStruct : Subject :=
  { name := "PadW"
    ty := "PadW"
    decls := [
      "struct PadW with Eq { tiny head; long body; tiny tail; }",
      "PadW fresh_PadW(tiny h, long b, tiny t) { PadW r = PadW{head: h, body: b, tail: t}; return r; }",
      s!"PadW dirty_PadW() \{ {onesDecls} PadW r = PadW\{head: ones8, body: ones64, tail: ones8}; return r; }" ]
    value := fun v => .record .derived (gapValue v)
    setFields := fun x => [s!"{x}.head = h;", s!"{x}.body = b;", s!"{x}.tail = t;"] }

/-- 詰め物のある、`Eq` を実装していない構造体をフィールドに持つ構造体 -/
def padOuter : Subject :=
  { name := "PadOuter"
    ty := "PadOuter"
    decls := gapKind.decls ++ [
      "struct PadOuter with Eq { Gap inner; tiny k; }",
      "PadOuter fresh_PadOuter(tiny h, long b, tiny t) { PadOuter r = PadOuter{inner: Gap{head: h, body: b, tail: t}, k: 1}; return r; }",
      s!"PadOuter dirty_PadOuter() \{ {onesDecls} PadOuter r = PadOuter\{inner: Gap\{head: ones8, body: ones64, tail: ones8}, k: ones8}; return r; }" ]
    value := fun v => .record .derived [.record .plain (gapValue v), .int 8 1]
    setFields := fun x => [s!"{x}.inner.head = h;", s!"{x}.inner.body = b;", s!"{x}.inner.tail = t;", s!"{x}.k = 1;"] }

/-- 詰め物のある構造体をペイロードに持つenum -/
def padEnum : Subject :=
  { name := "PadE"
    ty := "PadE"
    decls := gapKind.decls ++ [
      "enum PadE { None, G(Gap) }",
      "PadE fresh_PadE(tiny h, long b, tiny t) { Gap g = Gap{head: h, body: b, tail: t}; return PadE::G(g); }",
      s!"Gap dirty_Gap() \{ {onesDecls} Gap g = Gap\{head: ones8, body: ones64, tail: ones8}; return g; }",
      "PadE dirty_PadE() { Gap g = dirty_Gap(); return PadE::G(g); }" ]
    value := fun v => .variant 1 (some (.record .plain (gapValue v)))
    wrapped := ["Gap g = dirty_Gap();", "g.head = h;", "g.body = b;", "g.tail = t;", "PadE x = PadE::G(g);"] }

/-- 大きさの違うペイロードを持つenumの宣言（`tiny` と `long`） -/
def mixDecl : String := "enum Mix { Small(tiny), Big(long), Unit }"

/-- 大きいバリアント（`Big`）の後に、小さいバリアント（`Small`）を入れる -/
def mixSmall : Subject :=
  { name := "MixSmall"
    ty := "Mix"
    decls := [
      mixDecl,
      "Mix fresh_MixSmall(tiny h, long b, tiny t) { return Mix::Small(t); }",
      "Mix dirty_MixSmall() { long ones64 = -1; return Mix::Big(ones64); }" ]
    value := fun v => .variant 0 (some (.int 8 v.2.2)) }

/-- 大きいバリアント（`Big`）の後に、ペイロードの無いバリアント（`Unit`）を入れる -/
def mixUnit : Subject :=
  { name := "MixUnit"
    ty := "Mix"
    decls := [
      mixDecl,
      "Mix fresh_MixUnit(tiny h, long b, tiny t) { return Mix::Unit; }",
      "Mix dirty_MixUnit() { long ones64 = -1; return Mix::Big(ones64); }" ]
    value := fun _ => .variant 2 none }

/-- `string` のバリアント（`Text`）の後に、`tiny` のバリアント（`Code`）を入れる -/
def noteCode : Subject :=
  { name := "NoteCode"
    ty := "Note"
    decls := [
      "enum Note { Text(string), Code(tiny), Blank }",
      "Note fresh_NoteCode(tiny h, long b, tiny t) { return Note::Code(t); }",
      "Note dirty_NoteCode() { string s = \"0123456789abcdefghijklmnopqrstuvwxyz\"; return Note::Text(s); }" ]
    value := fun v => .variant 1 (some (.int 8 v.2.2)) }

/-- 検査する型の全て -/
def subjects : List Subject := [padStruct, padOuter, padEnum, mixSmall, mixUnit, noteCode]

/-- 後から書く経路 -/
inductive Route where
  /-- 先に置いた値を持つ変数へ、値を代入する -/
  | assign
  /-- 先に置いた値を持つ配列の要素へ、値を代入してから、要素を読む -/
  | element
  /-- 先に置いた値を受け取った仮引数へ、値を代入して返す -/
  | param
  /-- 関数の中で、先に置いた値を持つ変数へ値を代入して返す -/
  | returned
  /-- 先に置いた値を持つ変数の、フィールドを1つずつ書き換える -/
  | field
  /-- 先に置いた値を持つ配列の要素の、フィールドを1つずつ書き換えてから、要素を読む -/
  | elementField
  /-- 先に置いた値を受け取った仮引数の、フィールドを1つずつ書き換えて返す -/
  | paramField
  /-- ペイロードにする構造体のフィールドを書き換えてから、バリアントへ渡す -/
  | wrapped
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Route

/-- 名前（検査の名前に使う） -/
def name : Route → String
  | .assign => "assign"
  | .element => "element"
  | .param => "param"
  | .returned => "returned"
  | .field => "field"
  | .elementField => "element_field"
  | .paramField => "param_field"
  | .wrapped => "wrapped"

/-- どの型でも通す経路 -/
def common : List Route := [.assign, .element, .param, .returned]

/-- フィールドを書き換えられる型だけが通す経路 -/
def fieldwise : List Route := [.field, .elementField, .paramField]

/-- 経路が使う関数の宣言 -/
def decls (r : Route) (s : Subject) : List String :=
  let args := "tiny h, long b, tiny t"
  match r with
  | .param => [s!"{s.ty} swap_{s.name}({s.ty} v, {args}) \{ v = {s.fresh "h" "b" "t"}; return v; }"]
  | .returned => [s!"{s.ty} later_{s.name}({args}) \{ {s.ty} r = {s.dirty}; r = {s.fresh "h" "b" "t"}; return r; }"]
  | .paramField => [fnDecl s!"{s.ty} tweak_{s.name}({s.ty} v, {args})" (s.setFields "v" ++ ["return v;"])]
  | _ => []

/-- 確かめる値を、変数 `x` に作る文 -/
def stmts (r : Route) (s : Subject) : List String :=
  let three := s!"[{s.dirty}, {s.dirty}, {s.dirty}]"
  match r with
  | .assign => [s!"{s.ty} x = {s.dirty};", s!"x = {s.fresh "h" "b" "t"};"]
  | .element => [s!"{s.ty}[3] arr = {three};", s!"arr[1] = {s.fresh "h" "b" "t"};", s!"{s.ty} x = arr[1];"]
  | .param => [s!"{s.ty} x = swap_{s.name}({s.dirty}, h, b, t);"]
  | .returned => [s!"{s.ty} x = later_{s.name}(h, b, t);"]
  | .field => [s!"{s.ty} x = {s.dirty};"] ++ s.setFields "x"
  | .elementField => [s!"{s.ty}[3] arr = {three};"] ++ s.setFields "arr[1]" ++ [s!"{s.ty} x = arr[1];"]
  | .paramField => [s!"{s.ty} x = tweak_{s.name}({s.dirty}, h, b, t);"]
  | .wrapped => s.wrapped

end Route

/-- 違う値にするときの、`tail` の値（`gapValues` の同じ番号の `tail` と違う値） -/
def otherTails : List Int := [4, 3, 4, 4, 127, 0]

/-- 確かめる値の、`head`、`body`、`tail` と、違う値にするときの `tail` -/
def padRows : List ((Int × Int × Int) × Int) := gapValues.zip otherTails

/-- 型 `s` の値を、経路 `r` で作って比べる検査 -/
def unusedCase (s : Subject) (r : Route) : ExecCase :=
  { name := s!"unused_{r.name}_{s.name}"
    decls := s.decls ++ r.decls s
    body := [
      table "tiny" "col_head" (padRows.map fun (v, _) => toString v.1),
      table "long" "col_body" (padRows.map fun (v, _) => toString v.2.1),
      table "tiny" "col_tail" (padRows.map fun (v, _) => toString v.2.2),
      table "tiny" "col_other" (padRows.map fun (_, o) => toString o),
      s!"for (int i = 0; i < {padRows.length}; i++) \{" ] ++
      indented ([
        "tiny h = col_head[i];",
        "long b = col_body[i];",
        "tiny t = col_tail[i];",
        "tiny o = col_other[i];",
        s!"{s.ty} same = {s.fresh "h" "b" "t"};",
        s!"{s.ty} differ = {s.fresh "h" "b" "o"};" ] ++
        r.stmts s ++
        ["println(\"{x == same} {x != same} {x == differ} {x != differ}\");"]) ++
      ["}"]
    expect := padRows.map fun (v, o) =>
      let x := s.value v
      let d := s.value (v.1, v.2.1, o)
      lineOf [Equal.eq x x, Equal.ne x x, Equal.eq x d, Equal.ne x d]
        s!"{s.name} の ({v.1}, {v.2.1}, {v.2.2}) を {r.name} の経路で作った値と、同じ内容の値、末尾が {o} の値" }

/-- 使っていない領域の検査の全て -/
def unusedCases : List ExecCase :=
  subjects.flatMap fun s =>
    Route.common.map (unusedCase s) ++
    (if (s.setFields "x").isEmpty then [] else Route.fieldwise.map (unusedCase s)) ++
    (if s.wrapped.isEmpty then [] else [unusedCase s .wrapped])

-- 違う値にするときの `tail` は、どの行でも、元の `tail` と違う
#guard padRows.length == 6 && padRows.all fun (v, o) => v.2.2 != o
-- 違う値の `tail` は、`tiny` の範囲にある
#guard otherTails.all fun o => IntTy.tiny.minVal ≤ o && o ≤ IntTy.tiny.maxVal
-- どの行でも、同じ内容の値とは等しく、違う値とは等しくない（ペイロードの無いバリアントは、どの行でも同じ値になる）
#guard subjects.all fun s => padRows.all fun (v, o) =>
  let x := s.value v
  let d := s.value (v.1, v.2.1, o)
  let e := Equal.eq x x
  let n := Equal.eq x d
  !e.unspec && e.val && !n.unspec && (n.val == (s.name == "MixUnit"))
-- 検査の数（どの型でも通す経路が4つ、構造体はさらに3つ、構造体のペイロードを持つenumはさらに1つ）
#guard unusedCases.length == 6 * 4 + 2 * 3 + 1
-- 生成する文の形
#guard Route.stmts .assign padStruct == ["PadW x = dirty_PadW();", "x = fresh_PadW(h, b, t);"]
#guard Route.stmts .elementField padOuter == [
  "PadOuter[3] arr = [dirty_PadOuter(), dirty_PadOuter(), dirty_PadOuter()];",
  "arr[1].inner.head = h;", "arr[1].inner.body = b;", "arr[1].inner.tail = t;", "arr[1].k = 1;",
  "PadOuter x = arr[1];" ]
#guard Route.decls .param mixSmall == ["Mix swap_MixSmall(Mix v, tiny h, long b, tiny t) { v = fresh_MixSmall(h, b, t); return v; }"]
#guard Route.decls .returned noteCode ==
  ["Note later_NoteCode(tiny h, long b, tiny t) { Note r = dirty_NoteCode(); r = fresh_NoteCode(h, b, t); return r; }"]
#guard Route.decls .paramField padStruct == ["\n".intercalate [
  "PadW tweak_PadW(PadW v, tiny h, long b, tiny t) {",
  "    v.head = h;",
  "    v.body = b;",
  "    v.tail = t;",
  "    return v;",
  "}" ]]
#guard (unusedCase padStruct .assign).body == [
  "tiny[6] col_head = [1, 1, 0, 1, 127, -1];",
  "long[6] col_body = [2, 2, 2, -1, -9223372036854775808, 72340172838076673];",
  "tiny[6] col_tail = [3, 4, 3, 3, -128, -1];",
  "tiny[6] col_other = [4, 3, 4, 4, 127, 0];",
  "for (int i = 0; i < 6; i++) {",
  "    tiny h = col_head[i];",
  "    long b = col_body[i];",
  "    tiny t = col_tail[i];",
  "    tiny o = col_other[i];",
  "    PadW same = fresh_PadW(h, b, t);",
  "    PadW differ = fresh_PadW(h, b, o);",
  "    PadW x = dirty_PadW();",
  "    x = fresh_PadW(h, b, t);",
  "    println(\"{x == same} {x != same} {x == differ} {x != differ}\");",
  "}" ]
#guard ((unusedCase padStruct .assign).expect.map (·.text)) == List.replicate 6 "true false false true"
#guard ((unusedCase mixUnit .assign).expect.map (·.text)) == List.replicate 6 "true false true false"

end CmVerify.Items.Cm.Op14
