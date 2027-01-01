import CmVerify.Items.Cm.Expr02.Pair

/-!
# 値がスライスの式と、固定長の配列の式

どの形の値も `[5, 6]` である。
-/

namespace CmVerify.Items.Cm.Expr02

/-- 前に角かっこを書く形の型（ラムダの仮引数と、型引数に使う） -/
private def front (seq : String) : String := if seq == "int[]" then "[int]" else "[int; 2]"

/-- `seq` は `int[]` か `int[2]` である -/
private def prelude (seq : String) : List String :=
  [ "int calls_made = 0;",
    s!"struct Row \{ int k; {seq} cells; }",
    "struct Shelf { int k; Row row; }",
    "struct Box<T> { T v; }",
    s!"typedef Fold = int*({front seq});",
    s!"enum Parcel \{ Filled({front seq}), Count(int), Empty }",
    s!"impl Row \{\n    {seq} get() \{ calls_made++; return self.cells; }\n    Row twin() \{ return self; }\n    int add({seq} x) \{ return self.k + x[0] + x[1]; }\n    static {seq} made() \{ calls_made++; {seq} x = [5, 6]; return x; }\n    static {seq} echo_row({seq} x) \{ calls_made++; return x; }\n}",
    s!"namespace tools \{ {seq} made() \{ calls_made++; {seq} x = [5, 6]; return x; } }",
    s!"{seq} made() \{ calls_made++; {seq} x = [5, 6]; return x; }",
    s!"{seq} echo_row({seq} x) \{ calls_made++; return x; }",
    "<T> T same(T x) { calls_made++; return x; }" ]

/-- どちらの型にもある形 -/
private def commonForms (seq : String) : List Form :=
  [ { tag := "literal", expr := "[5, 6]" },
    { tag := "literal_names", expr := "[a, b]", setup := ["int a = 5;", "int b = 6;"] },
    { tag := "name", expr := "a", setup := [s!"{seq} a = [5, 6];"] },
    { tag := "constant", expr := "a", setup := [s!"const {seq} a = [5, 6];"] },
    { tag := "global", expr := "stored_row" },
    { tag := "paren", expr := "(a)", setup := [s!"{seq} a = [5, 6];"] },
    { tag := "field", expr := "s.cells", setup := ["Row s = Row{k: 1, cells: [5, 6]};"] },
    { tag := "field_field", expr := "o.row.cells", setup := ["Shelf o = Shelf{k: 1, row: Row{k: 1, cells: [5, 6]}};"] },
    { tag := "field_generic", expr := "b.v", setup := [s!"{seq} a = [5, 6];"] ++ (if seq == "int[]" then ["Box<[int]> b = Box<[int]>{v: a};"] else ["Box<[int; 2]> b;", "b.v = a;"]) },
    { tag := "arrow", expr := "p->cells", setup := ["Row s = Row{k: 1, cells: [5, 6]};", "Row* p = &s;"] },
    { tag := "index_field", expr := "rs[1].cells", setup := ["Row[2] rs = [Row{k: 1, cells: [1, 2]}, Row{k: 2, cells: [5, 6]}];"] },
    { tag := "slice_index_field", expr := "rs[1].cells", setup := ["Row[] rs = [Row{k: 1, cells: [1, 2]}, Row{k: 2, cells: [5, 6]}];"] },
    { tag := "deref", expr := "*p", setup := [s!"{seq} a = [5, 6];", s!"{seq}* p = &a;"], level := 1 },
    { tag := "call", expr := "made()", calls := 1 },
    { tag := "call_call", expr := "echo_row(echo_row(a))", setup := [s!"{seq} a = [5, 6];"], calls := 2 },
    { tag := "call_literal", expr := "echo_row([5, 6])", calls := 1 },
    { tag := "namespace_call", expr := "tools::made()", calls := 1 },
    { tag := "static_call", expr := "Row::made()", calls := 1 },
    { tag := "method", expr := "s.get()", setup := ["Row s = Row{k: 1, cells: [5, 6]};"], calls := 1 },
    { tag := "method_method", expr := "s.twin().get()", setup := ["Row s = Row{k: 1, cells: [5, 6]};"], calls := 1 },
    { tag := "lambda_call", expr := "h(a)", setup := [s!"{seq} a = [5, 6];", s!"auto h = ({front seq} x) => \{ return Row::echo_row(x); };"], calls := 1 },
    { tag := "ternary", expr := "c ? a : b", setup := ["bool c = true;", s!"{seq} a = [5, 6];", s!"{seq} b = [1, 2];"], level := 4 },
    { tag := "ternary_call", expr := "c ? echo_row(b) : echo_row(a)", setup := ["bool c = false;", s!"{seq} a = [5, 6];", s!"{seq} b = [1, 2];"], calls := 1, level := 4 },
    { tag := "ternary_literal", expr := "c ? [5, 6] : [1, 2]", setup := ["bool c = true;"], level := 4 },
    { tag := "match", expr := "match (k) { 1 => a, _ => b, }", setup := ["int k = 1;", s!"{seq} a = [5, 6];", s!"{seq} b = [1, 2];"], level := 4 },
    { tag := "match_call", expr := "match (k) { 1 => echo_row(b), _ => echo_row(a), }", setup := ["int k = 2;", s!"{seq} a = [5, 6];", s!"{seq} b = [1, 2];"], calls := 1, level := 4 },
    { tag := "match_literal", expr := "match (k) { 1 => [5, 6], _ => [1, 2], }", setup := ["int k = 1;"], level := 4 } ]

private def sliceOnly : List Form :=
  [ { tag := "generic_call", expr := "same(a)", setup := ["int[] a = [5, 6];"], calls := 1 },
    { tag := "slice_index", expr := "r[1]", setup := ["int[][] r = [];", "int[] r0 = [1, 2];", "int[] r1 = [5, 6];", "r.push(r0);", "r.push(r1);"] },
    { tag := "range", expr := "xs[1:3]", setup := ["int[4] xs = [1, 5, 6, 2];"] },
    { tag := "slice_range", expr := "v[1:3]", setup := ["int[] v = [1, 5, 6, 2];"] },
    { tag := "range_open", expr := "v[1:]", setup := ["int[] v = [1, 5, 6];"] },
    { tag := "map", expr := "v.map((int x) => x + 4)", setup := ["int[] v = [1, 2];"] },
    { tag := "filter", expr := "v.filter((int x) => x > 4)", setup := ["int[] v = [1, 5, 2, 6];"] },
    { tag := "map_filter", expr := "v.filter((int x) => x < 3).map((int x) => x + 4)", setup := ["int[] v = [1, 5, 2, 6];"] },
    { tag := "unwrap", expr := "w.unwrap()", setup := ["int[] a = [5, 6];", "Option<int[]> w = Option::Some(a);"] } ]

private def arrayOnly : List Form :=
  [ { tag := "index", expr := "g[1]", setup := ["int[2][2] g = [[1, 2], [5, 6]];"] } ]

private def show1 (e : String) : List String := ["println(\"{" ++ e ++ "[0]} {" ++ e ++ "[1]}\");"]

private def rowPlaces (seq : String) (slice : Bool) : List Place :=
  let nested := if slice then ["int[][] target = [];", "target.push(#E);"] else ["int[2][] target = [];", "target.push(#E);"]
  [ -- 宣言と代入
    { tag := "declare", body := [s!"{seq} result = #E;"] ++ show1 "result", want := ["5 6"] },
    { tag := "declare_const", body := [s!"const {seq} result = #E;"] ++ show1 "result", want := ["5 6"] },
    { tag := "assign", body := [s!"{seq} result = [0, 0];", "result = #E;"] ++ show1 "result", want := ["5 6"] },
    { tag := "assign_global", decls := [s!"{seq} kept = [0, 0];"], body := ["kept = #E;"] ++ show1 "kept", want := ["5 6"] },
    { tag := "assign_field", body := ["Row target = Row{k: 1, cells: [0, 0]};", "target.cells = #E;"] ++ show1 "target.cells", want := ["5 6"] },
    { tag := "assign_arrow", body := ["Row target = Row{k: 1, cells: [0, 0]};", "Row* link = &target;", "link->cells = #E;"] ++ show1 "target.cells", want := ["5 6"] },
    { tag := "assign_deref", body := [s!"{seq} target = [0, 0];", s!"{seq}* link = &target;", "*link = #E;"] ++ show1 "target", want := ["5 6"] },
    -- 実引数
    { tag := "argument", decls := [s!"int folded({seq} x) \{ return x[0] * 10 + x[1]; }"], body := ["int result = folded(#E);", "println(\"{result}\");"], want := ["56"] },
    { tag := "argument_second", decls := [s!"int folded_with(int y, {seq} x) \{ return y * 100 + x[0] * 10 + x[1]; }"], body := ["int result = folded_with(1, #E);", "println(\"{result}\");"], want := ["156"] },
    { tag := "argument_method", body := ["Row target = Row{k: 1, cells: [0, 0]};", "int result = target.add(#E);", "println(\"{result}\");"], want := ["12"] },
    { tag := "argument_pointer", decls := [s!"int folded({seq} x) \{ return x[0] * 10 + x[1]; }"], body := [s!"Fold target = folded;", "int result = target(#E);", "println(\"{result}\");"], want := ["56"] },
    { tag := "argument_lambda", body := [s!"auto target = ({front seq} x) => \{ return x[0] + x[1]; };", "int result = target(#E);", "println(\"{result}\");"], want := ["11"] },
    { tag := "argument_push", body := nested ++ ["println(\"{target[0][0]} {target[0][1]}\");"], want := ["5 6"] },
    -- 値の組み立て
    { tag := "member", body := ["Row target = Row{k: 1, cells: #E};"] ++ show1 "target.cells", want := ["5 6"] },
    { tag := "member_member", body := ["Shelf target = Shelf{k: 1, row: Row{k: 1, cells: #E}};"] ++ show1 "target.row.cells", want := ["5 6"] },
    { tag := "member_generic", body := (if seq == "int[]" then ["Box<[int]> target = Box<[int]>{v: #E};"] else ["Box<[int; 2]> target;", "target.v = #E;"]) ++ show1 "target.v", want := ["5 6"] },
    { tag := "payload", body := ["Parcel target = Parcel::Filled(#E);", "match (target) { Parcel::Filled(x) => { println(\"{x[0]} {x[1]}\"); } _ => { println(\"other\"); } }"], want := ["5 6"] },
    -- 値そのものの使い方
    { tag := "subscript", body := ["int result = #P[1];", "println(\"{result}\");"], want := ["6"] },
    { tag := "receiver", body := ["int result = #P.len() as int;", "println(\"{result}\");"], want := ["2"] },
    { tag := "receiver_contains", body := ["bool result = #P.contains(6);", "println(\"{result}\");"], want := ["true"] },
    { tag := "receiver_reduce", body := ["int result = #P.reduce((int acc, int x) => acc * 10 + x, 0);", "println(\"{result}\");"], want := ["56"] },
    { tag := "receiver_map", body := ["int[] result = #P.map((int x) => x + 1);"] ++ show1 "result", want := ["6 7"] },
    { tag := "range", body := ["int[] result = #P[0:1];", "println(\"{result.len()} {result[0]}\");"], want := ["1 5"] },
    { tag := "operand_equal", body := [s!"{seq} wanted = [5, 6];", "bool result = #P == wanted;", "println(\"{result}\");"], want := ["true"] },
    { tag := "operand_differ", body := [s!"{seq} wanted = [5, 7];", "bool result = wanted != #P;", "println(\"{result}\");"], want := ["true"] },
    { tag := "branch_then", body := ["bool yes = true;", s!"{seq} nothing = [0, 0];", s!"{seq} result = yes ? #T : nothing;"] ++ show1 "result", want := ["5 6"] },
    { tag := "branch_else", body := ["bool no = false;", s!"{seq} nothing = [0, 0];", s!"{seq} result = no ? nothing : #T;"] ++ show1 "result", want := ["5 6"] },
    { tag := "branch_skipped", body := ["bool yes = true;", s!"{seq} nothing = [0, 0];", s!"{seq} result = yes ? nothing : #T;"] ++ show1 "result", want := ["0 0"], times := 0 },
    -- 制御の構文
    { tag := "for_in", body := ["for (x in #E) { println(\"{x}\"); }"], want := ["5", "6"] },
    { tag := "match_arm", body := ["int key = 1;", s!"{seq} nothing = [0, 0];", s!"{seq} result = match (key) \{ 1 => #E, _ => nothing, };"] ++ show1 "result", want := ["5 6"] },
    { tag := "match_arm_skipped", body := ["int key = 1;", s!"{seq} nothing = [0, 0];", s!"{seq} result = match (key) \{ 1 => nothing, _ => #E, };"] ++ show1 "result", want := ["0 0"], times := 0 },
    { tag := "block", body := [s!"{seq} result = [0, 0];", s!"\{ {seq} inner = #E; result = inner; }"] ++ show1 "result", want := ["5 6"] },
    -- 戻り値と文字列の補間
    { tag := "return", inside := some (seq, ["return #E;"]), body := [s!"{seq} result = #R();"] ++ show1 "result", want := ["5 6"] },
    { tag := "text", body := ["println(\"[{#P[1]}]\");"], want := ["[6]"], inText := true } ]

def sliceKind : Kind :=
  { tag := "slice", prelude := prelude "int[]" ++ ["int[] stored_row = [5, 6];"], forms := commonForms "int[]" ++ sliceOnly, places := rowPlaces "int[]" true }

def arrayKind : Kind :=
  { tag := "array", prelude := prelude "int[2]" ++ ["int[2] stored_row = [5, 6];"], forms := commonForms "int[2]" ++ arrayOnly, places := rowPlaces "int[2]" false }

def rowGroups : List (String × List ExecCase) := [group sliceKind, group arrayKind]

end CmVerify.Items.Cm.Expr02
