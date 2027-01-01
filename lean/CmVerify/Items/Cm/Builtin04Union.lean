import CmVerify.Item

/-!
# CM-BUILTIN-04 への追加: 構造体の変種を持つユニオンの表示

`docs/architecture/codegen-native/print-and-interpolation.md` は、ユニオンの値を補間に書くと、有効な変種の型で表示し、構造体の変種は `<struct>` になると定めている。
元の `CM-BUILTIN-04` のユニオンは、`int`、`string`、`double`、`bool`、`char` の変種だけを持つ。
-/

namespace CmVerify.Items.Cm.Builtin04Union

def decls : List String := [
  "struct Spot { int x; int y; }", "struct Wide { string name; long[3] body; }", "typedef Mixed = int | Spot | string | Wide;", "struct Holder { int id; Mixed value; }",
  "string show_mixed(Mixed v) { return \"[{v}]\"; }", "Mixed make_mixed(int n) { if (n == 0) { return 7; } if (n == 1) { return Spot{x: 1, y: 2}; } if (n == 2) { return \"text\"; } return Wide{name: \"w\", body: [1, 2, 3]}; }" ]

def shown : List String := ["7", "<struct>", "text", "<struct>"]

def cases : List ExecCase := [
  { name := "union_struct_call", decls, body := ["for (int i = 0; i < 4; i++) {", "    Mixed v = make_mixed(i);", "    println(\"{v} {show_mixed(v)}\");", "}"], expect := shown.map fun s => .exact s!"{s} [{s}]" "ローカル変数と仮引数の表示" },
  { name := "union_struct_places", decls
    body := ["Mixed[4] xs = [make_mixed(0), make_mixed(1), make_mixed(2), make_mixed(3)];", "for (int i = 0; i < 4; i++) {", "    Holder h = Holder{id: i, value: xs[i]};", "    Mixed* p = &xs[i];", "    println(\"{h.value}:{h.id}:{*p}\");", "}"]
    expect := (shown.zip (List.range 4)).map fun (s, i) => .exact s!"{s}:{i}:{s}" "フィールドと、ポインタの先の表示" } ]

def batches (_ : Gen.Level) (_ : Nat) : List Batch := cases.map fun c => { name := (c.name.splitOn "_").getLast! ++ "-union-struct", cases := [c] }

def item : Item := { id := "CM-BUILTIN-04", minCases := 2, exec := batches }

#guard item.minCases == cases.length

end CmVerify.Items.Cm.Builtin04Union
