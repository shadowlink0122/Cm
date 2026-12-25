import CmVerify.Items.Cm.Op14.Derived

/-!
# CM-OP-14 の、利用者が書いた `operator ==` の検査

`impl ... for Eq` の中に `operator ==` を書いた構造体どうしの `==` と `!=` を確かめる。

- 一部のフィールド（鍵）だけを比べる実装を使う
  - 鍵が同じで、他のフィールドが違う値の組を必ず入れる（全てのフィールドを比べても、バイトの並びを比べても、等しくないと判定される組）
  - 鍵が違い、他のフィールドが同じ値の組も入れる
- `!=` は、`==` の実装から導かれるので、`==` の否定になる
- 鍵の型は、`int`、`string`（内容で比べる）、詰め物に挟まれた `long` の3通り
- 全てのフィールドを本体に書いた実装（チュートリアルの例の形）も確かめる
- 外側の構造体が `Eq` を導出しているときに、内側の `operator ==` が使われることは、`Derived.lean` の検査（`Keyed` と `Tagged` のフィールド）で確かめる
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- `string` の鍵（`tag`）だけを比べる `operator ==` の宣言 -/
def taggedDecl : String := "\n".intercalate [
  "struct Tagged { string tag; int note; }",
  "impl Tagged for Eq {",
  "    operator bool ==(Tagged other) { return self.tag == other.tag; }",
  "}" ]

/-- 鍵にする文字列の番号（番号0と3、番号1と4は、鍵が同じ） -/
def taggedKeys : List Nat := [0, 1, 2, 0, 1, 5]

/-- 鍵でないフィールドの値（鍵が同じ値どうしで違い、番号2と5は同じ） -/
def taggedNotes : List Int := [10, 20, 30, 99, 77, 30]

/-- `string` の鍵だけを比べる構造体 -/
def taggedKind : Kind :=
  let tables := [intTable "keys" taggedKeys, table "int" "notes" (taggedNotes.map toString)]
  { name := "Tagged"
    ty := "Tagged"
    decls := [taggedDecl]
    atoms := (taggedKeys.zip taggedNotes).map fun (key, n) =>
      Equal.Value.record (.custom [0]) [.text (textWhole.getD key ""), .int 32 n]
    labels := (taggedKeys.zip taggedNotes).map fun (key, n) => s!"Tagged\{tag: {textLit (textWhole.getD key "")}, note: {n}}"
    src := { tables := textTables ++ tables, value := fun i => s!"Tagged\{tag: texts[keys[{i}]], note: notes[{i}]}" }
    alt := some
      { tables := textParts ++ tables
        value := fun i => s!"Tagged\{tag: heads[keys[{i}]] + tails[keys[{i}]], note: notes[{i}]}" } }

/-- 全てのフィールドを本体に書いた `operator ==` の宣言（`operators.md` の例と同じ形） -/
def wholeDecl : String := "\n".intercalate [
  "struct Whole { int x; int y; }",
  "impl Whole for Eq {",
  "    operator bool ==(Whole other) { return self.x == other.x && self.y == other.y; }",
  "}" ]

/-- 全てのフィールドを本体で比べる構造体 -/
def wholeKind : Kind :=
  pairKind "Whole" (.custom [0, 1]) wholeDecl "x" "y" .int .int (pairValues .int .int)

/-- 詰め物に挟まれた鍵（`id`）だけを比べる `operator ==` の宣言 -/
def wideDecl : String := "\n".intercalate [
  "struct Wide { tiny flag; long id; tiny extra; }",
  "impl Wide for Eq {",
  "    operator bool ==(Wide other) { return self.id == other.id; }",
  "}" ]

/-- `flag`、`id`、`extra` の値の組（番号0と3、番号1と4は、鍵が同じ。番号0と5は、鍵だけが違う） -/
def wideValues : List (Int × Int × Int) :=
  [(1, 100, 1), (2, 200, 2), (3, 300, 3), (-1, 100, 9), (0, 200, -1), (1, 4294967396, 1)]

/-- 詰め物に挟まれた鍵だけを比べる構造体 -/
def wideKind : Kind :=
  { name := "Wide"
    ty := "Wide"
    decls := [wideDecl]
    atoms := wideValues.map fun (f, i, e) => Equal.Value.record (.custom [1]) [.int 8 f, .int 64 i, .int 8 e]
    labels := wideValues.map fun (f, i, e) => s!"Wide\{flag: {f}, id: {i}, extra: {e}}"
    src :=
      { tables := [
          table "tiny" "col_flag" (wideValues.map fun (f, _, _) => toString f),
          table "long" "col_id" (wideValues.map fun (_, i, _) => toString i),
          table "tiny" "col_extra" (wideValues.map fun (_, _, e) => toString e) ]
        value := fun i => s!"Wide\{flag: col_flag[{i}], id: col_id[{i}], extra: col_extra[{i}]}" } }

/-- 利用者が `operator ==` を書いた構造体 -/
def customKinds : List Kind := [keyedKind, taggedKind, wholeKind, wideKind]

/-- 利用者が書いた `operator ==` の検査（構造体どうしを直接比べる） -/
def customCases : List ExecCase := customKinds.flatMap (directCases "custom")

/-- 外側の構造体が `Eq` を導出し、フィールドが `string` の鍵だけを比べる構造体である検査 -/
def customNestedCases : List ExecCase := derivedCases taggedKind

-- 生成する宣言と式の形
#guard taggedKind.src.value "n" == "Tagged{tag: texts[keys[n]], note: notes[n]}"
#guard taggedKind.altOr.value "n" == "Tagged{tag: heads[keys[n]] + tails[keys[n]], note: notes[n]}"
#guard atomMakerDecl keyedKind false == "\n".intercalate [
  "Keyed make_Keyed(int n) {",
  "    int[6] col_key = [1, 2, 3, 1, 2, 4];",
  "    int[6] col_note = [10, 20, 30, 99, 77, 40];",
  "    Keyed r = Keyed{key: col_key[n], note: col_note[n]};",
  "    return r;",
  "}" ]
#guard atomFnDecl keyedKind .ne == "bool ne_Keyed(Keyed x, Keyed y) { return x != y; }"
#guard (directCase "custom" keyedKind .eq false).name == "custom_eq_Keyed"
#guard (directCase "custom" taggedKind .ne true).name == "custom_ne_Tagged_mixed"

/-- 値の木がそのまま等しい（全てのフィールドが等しい）かどうか -/
def sameTree (k : Kind) (i j : Nat) : Bool := k.atom i == k.atom j

-- 鍵だけを比べる構造体には、全てのフィールドを比べた結果と違う結果になる組（鍵が同じで、他のフィールドが違う組）がある
#guard [keyedKind, taggedKind, wideKind].all fun k =>
  (allPairs 6).any fun (i, j) => (Equal.eq (k.atom i) (k.atom j)).val && !sameTree k i j
-- 鍵が違えば、他のフィールドが同じでも、等しくない
#guard !(Equal.eq (taggedKind.atom 2) (taggedKind.atom 5)).val && taggedNotes.getD 2 0 == taggedNotes.getD 5 1
#guard !(Equal.eq (wideKind.atom 0) (wideKind.atom 5)).val
-- 鍵の下位32ビットだけが同じ値（`100` と `4294967396`）は、等しくない
#guard (4294967396 : Int) % 4294967296 == 100
-- 全てのフィールドを本体に書いた実装は、全てのフィールドを比べた結果と同じになる
#guard (allPairs 6).all fun (i, j) => (Equal.eq (wholeKind.atom i) (wholeKind.atom j)).val == sameTree wholeKind i j
-- どの構造体でも、全ての組で結果が決まり、`!=` は `==` の否定になる
#guard customKinds.all fun k => (allPairs 6).all fun (i, j) =>
  let e := Equal.eq (k.atom i) (k.atom j)
  let n := Equal.ne (k.atom i) (k.atom j)
  !e.unspec && !n.unspec && n.val == !e.val
-- 期待する行（鍵だけを比べる構造体の、番号0の値と、全ての値の組）
#guard (((directCase "custom" keyedKind .eq false).expect.take 6).map (·.text)) == [
  "true true true", "false false false", "false false false", "true true true", "false false false", "false false false" ]
#guard (((directCase "custom" keyedKind .ne false).expect.take 6).map (·.text)) == [
  "false false false", "true true true", "true true true", "false false false", "true true true", "true true true" ]

end CmVerify.Items.Cm.Op14
