import CmVerify.Gen.Leftover
import CmVerify.Items.Cm.Call06.Places

/-!
# CM-CALL-06 の、式と文の中での使い方の検査

- `for_`、`payload_`、`union_`、`choice_`、`lambda_`、`generic_`、`cast_`、`init_` — インターフェース値やポインタを、置き場所の表に無い形で得て呼ぶ
- `param_` — インターフェースの型の仮引数を持つ関数へ渡して呼ぶ
- `nested_`、`chain_`、`tree_`、`mutual_` — 呼び出しの結果を別の呼び出しに使い、メソッドの中から、別のインターフェース値のメソッドを呼ぶ
- `name_` — インターフェースに無いメソッドや、同じ名前のフィールドと関数を持つ型を呼ぶ
-/

namespace CmVerify.Items.Cm.Call06

open CmVerify.Gen
open CmVerify.Gen.Leftover
open CmVerify.Spec

/-- 3つの型の値 -/
def three : List Obj := [{ kind := 0, n := 3 }, { kind := 1, n := 5 }, { kind := 2, n := 9 }]

/-- `make_meter` の呼び出し3つ -/
def threeMade : String := ", ".intercalate (three.map fun o => (Source.made o).expr)

/-- 番号 `i` の要素の名前 -/
def at_ (xs : String) (i : Nat) : String := s!"{xs}[{i}]"

/-! ## 繰り返し -/

/-- `for-in` の変数を通して呼ぶ（変数はインターフェース値のコピーなので、変更は要素からも見える） -/
def forValues (name make : String) (makeCode : List String) : ExecCase := Build.case (name := name) (decls := [make]) do
  Build.code makeCode
  for (o, i) in three.zipIdx do Build.attach (at_ "xs" i) (.made o)
  Build.code ["for (Meter m in xs) {", "    m.add(2);", "    " ++ say "{m.read(1)} {m.label()}", "}"]
  Build.muted do
    for i in List.range 3 do
      Build.attach "m" (.value (at_ "xs" i))
      Build.add (dot "m") "m" 2
      Build.show' [.read (dot "m") "m" 1, .label (dot "m") "m"]
  Build.show' ((List.range 3).map fun i => .read (dot (at_ "xs" i)) (at_ "xs" i) 2)

/-- 3つの型の変数の宣言 -/
def declareThree : Build Unit := do for (v, o) in ["sm", "wi", "te"].zip three do Build.declare v o

/-- ポインタの配列を、`for-in` で順に呼ぶ -/
def forPointers : ExecCase := Build.case (name := "for_pointers") (decls := ["typedef MeterRef = Meter*;"]) do
  declareThree
  Build.code ["MeterRef[3] ps = [&sm, &wi, &te];", "for (p in ps) {", "    p->add(2);", "    " ++ say "{p->read(1)} {p->label()}", "}"]
  Build.muted do
    for v in ["sm", "wi", "te"] do
      Build.attach "p" (.addr v)
      Build.add (arrow "p") "p" 2
      Build.show' [.read (arrow "p") "p" 1, .label (arrow "p") "p"]
  Build.show' [.obj "sm", .obj "wi", .obj "te"]

/-- 同じ変数へ、反復ごとに別の型の値を入れる -/
def loopReassign : ExecCase := Build.case (name := "loop_reassign") do
  Build.code [s!"Meter m = {(Source.made { kind := 0, n := 0 }).expr};", "for (int i = 0; i < 7; i++) {", "    if (i % 2 == 0) { m = make_meter(i % 3, i); }", "    m.add(1);", "    " ++ say "{m.read(i)} {m.label()}", "}"]
  Build.muted do
    Build.attach "m" (.made { kind := 0, n := 0 })
    for i in List.range 7 do
      if i % 2 == 0 then Build.replace "m" (.made { kind := i % 3, n := (i : Nat) })
      Build.add (dot "m") "m" 1
      Build.show' [.read (dot "m") "m" (i : Nat), .label (dot "m") "m"]

/-! ## ペイロード、ユニオン、分岐、ラムダ、ジェネリクス -/

/-- `ty` 型の値 `e`（置き場所 `from'` の値）を、`match` の束縛で受け取って呼ぶ -/
def payload (name : String) (decls : List String) (before : Build Unit) (make : String) (arms : String → List String) (from' : Source) (callee : Callee) (tail : Build Unit) : ExecCase :=
  Build.case (name := name) (decls := decls) do
    before
    let body := callee "add" ++ "(2); " ++ say (hole (callee "read" ++ "(1)") ++ " " ++ hole (callee "label" ++ "()"))
    Build.code ([make, "match (held) {"] ++ (arms body).map ("    " ++ ·) ++ ["}"])
    Build.muted do
      Build.attach "m" from'
      Build.add callee "m" 2
      Build.show' [.read callee "m" 1, .label callee "m"]
    tail

def slotDecl (name ty : String) : String := s!"enum {name} \{ Empty, Full({ty}), Many(int) }"
def slotArms (name body : String) : List String := [s!"{name}::Empty => \{ println(\"empty\"); },", s!"{name}::Full(m) => \{ {body} },", name ++ "::Many(k) => { println(\"many {k}\"); },"]
def optionArms (body : String) : List String := ["Option::Some(m) => { " ++ body ++ " },", "Option::None => { println(\"none\"); },"]

def payloadCases : List ExecCase :=
  let src : Build Unit := Build.var "src" (.made { kind := 1, n := 5 })
  let seen : Build Unit := Build.show' [.read (dot "src") "src" 3]
  let ptr : Build Unit := do declareThree; Build.code ["Meter* q = &te;"]; Build.attach "q" (.addr "te")
  let seenPtr : Build Unit := Build.show' [.obj "te"]
  let lines := say (hole "m->read(1)" ++ " " ++ hole "m->label()")
  [ payload "payload_enum" [slotDecl "Slot" "Meter"] src "Slot held = Slot::Full(src);" (slotArms "Slot") (.value "src") (dot "m") seen,
    payload "payload_option" [] src "Option<Meter> held = Option::Some(src);" optionArms (.value "src") (dot "m") seen,
    payload "payload_enum_pointer" [slotDecl "SlotRef" "Meter*"] ptr "SlotRef held = SlotRef::Full(q);" (slotArms "SlotRef") (.value "q") (arrow "m") seenPtr,
    -- 取り出した値の上位の32ビットに、前から残っていた値が入る不具合があるので、スタックを埋めてから、別の関数の中で包んで取り出す
    Build.case (name := "payload_option_pointer")
        (decls := carefulDecls ++ ["void use_held(Meter* q) {\n    Option<Meter*> held = Option::Some(q);\n    match (held) {\n" ++ String.join ((optionArms s!"m->add(2); {lines}").map ("        " ++ · ++ "\n")) ++ "    }\n}"]) do
      ptr
      Build.code (carefulCall "use_held(q)")
      Build.muted do
        Build.attach "m" (.value "q")
        Build.add (arrow "m") "m" 2
        Build.show' [.read (arrow "m") "m" 1, .label (arrow "m") "m"]
      seenPtr ]

/-- ユニオンの変種から取り出した値を呼ぶ -/
def unionCase : ExecCase := Build.case (name := "union_variant") (decls := ["typedef Mixed = int | Meter;"]) do
  Build.var "src" (.made { kind := 2, n := 9 })
  Build.code ["Mixed u = src as Mixed;", say "{u is Meter}", "Meter m = u as Meter;"]
  Build.expect ["true"]
  Build.attach "m" (.value "src")
  Build.add (dot "m") "m" 2
  Build.show' [.read (dot "m") "m" 1, .label (dot "m") "m", .read (dot "src") "src" 1]

/-- 三項演算子と `match` の結果を呼ぶ（`kind` は、`ternary`、`match`） -/
def choice (name : String) (pointer : Bool) (expr : List String) : ExecCase := Build.case (name := name) do
  let c := if pointer then arrow "m" else dot "m"
  if pointer then
    declareThree
    Build.code ["Meter* a = &sm;", "Meter* b = &wi;"]
    Build.attach "a" (.addr "sm")
    Build.attach "b" (.addr "wi")
  else
    Build.var "a" (.made { kind := 0, n := 3 })
    Build.var "b" (.made { kind := 1, n := 5 })
  Build.code (["for (int i = 0; i < 3; i++) {"] ++ expr.map ("    " ++ ·) ++ ["    " ++ c "add" ++ "(i + 1);", "    " ++ say (hole (c "read" ++ "(i)") ++ " " ++ hole (c "label" ++ "()")), "}"])
  Build.muted do
    for i in List.range 3 do
      Build.attach "m" (.value (if i == 1 then "b" else "a"))
      Build.add c "m" ((i + 1 : Nat) : Int)
      Build.show' [.read c "m" (i : Nat), .label c "m"]
  let d := fun (p : String) => if pointer then arrow p else dot p
  Build.show' [.read (d "a") "a" 4, .read (d "b") "b" 4]

def choiceCases : List ExecCase := [
  choice "choice_ternary" false ["Meter m = i == 1 ? b : a;"], choice "choice_ternary_pointer" true ["Meter* m = i == 1 ? b : a;"],
  choice "choice_match" false ["Meter m = match (i) { 1 => b, _ => a, };"], choice "choice_match_pointer" true ["Meter* m = match (i) { 1 => b, _ => a, };"],
  choice "choice_branch" false ["Meter m = a;", "if (i == 1) { m = b; }"], choice "choice_branch_pointer" true ["Meter* m = a;", "if (i == 1) { m = b; }"]]

/-- ラムダがキャプチャした値とポインタを呼ぶ -/
def lambdaCases : List ExecCase := [
  Build.case (name := "lambda_value") do
    Build.var "m" (.made { kind := 1, n := 5 })
    Build.code ["long*(int) f = (int x) => m.read(x);", say "{f(3)}"]
    Build.muted (Build.show' [.read (dot "m") "m" 3])
    Build.add (dot "m") "m" 4
    Build.code [say "{f(4)}"]
    Build.muted (Build.show' [.read (dot "m") "m" 4]),
  Build.case (name := "lambda_pointer") do
    Build.declare "te" { kind := 2, n := 9 }
    Build.code ["Meter* p = &te;", "long*(int) f = (int x) => p->read(x);", say "{f(3)}"]
    Build.attach "p" (.addr "te")
    Build.muted (Build.show' [.read (arrow "p") "p" 3])
    Build.write "te" 20
    Build.code [say "{f(4)}"]
    Build.muted (Build.show' [.read (arrow "p") "p" 4]) ]

/-- ジェネリック関数とジェネリック構造体のメソッドを通した値を呼ぶ -/
def genericCases : List ExecCase := [
  Build.case (name := "generic_function") (decls := [block "<T> T given_back(int deep, T v)" ["if (deep > 99) { return given_back(deep - 100, v); }", "return v;"]]) do
    Build.var "a" (.made { kind := 1, n := 5 })
    Build.code ["Meter b = given_back(0, a);"]
    Build.attach "b" (.value "a")
    Build.add (dot "b") "b" 3
    Build.show' [.read (dot "a") "a" 1, .read (dot "b") "b" 2, .label (dot "b") "b"],
  Build.case (name := "generic_method") (decls := ["struct Case1<T> { long before; T v; long after; }", block "impl<T> Case1<T>" [block "T take()" ["return self.v;"], block "void put(T v)" ["self.v = v;"]]]) do
    Build.var "a" (.made { kind := 1, n := 5 })
    Build.code ["Case1<Meter> c = Case1<Meter>{before: 71, v: a, after: 72};", "Meter b = c.take();"]
    Build.attach "b" (.value "a")
    Build.add (dot "b") "b" 3
    Build.show' [.read (dot "a") "a" 1, .label (dot "b") "b"]
    Build.var "d" (.made { kind := 2, n := 9 })
    Build.code ["c.put(d);", "Meter e = c.take();"]
    Build.attach "e" (.value "d")
    Build.add (dot "e") "e" 3
    Build.show' [.read (dot "d") "d" 1, .label (dot "e") "e"]
    Build.code [say "{c.before} {c.after}"]
    Build.expect ["71 72"] ]

/-- `as` で変換した値を、束ねずに呼ぶ -/
def castCases : List ExecCase := [
  Build.case (name := "cast_value") do
    declareThree
    for (v, i) in ["sm", "wi", "te"].zipIdx do
      Build.attach s!"c{i}" (.cell v)
      Build.show' [.read (dot s!"({v} as Meter)") s!"c{i}" 1, .label (dot s!"({v} as Meter)") s!"c{i}"],
  Build.case (name := "cast_pointer") do
    declareThree
    for (v, i) in ["sm", "wi", "te"].zipIdx do
      let c := arrow s!"(&{v} as Meter*)"
      Build.attach s!"c{i}" (.addr v)
      Build.add c s!"c{i}" 2
      Build.show' [.read c s!"c{i}" 1, .label c s!"c{i}", .obj v] ]

/-- `const` のローカル変数を呼ぶ -/
def constCase : ExecCase := Build.case (name := "const_local") do
  Build.code [s!"const Meter m = {(Source.made { kind := 1, n := 5 }).expr};"]
  Build.attach "m" (.made { kind := 1, n := 5 })
  Build.show' [.read (dot "m") "m" 1, .label (dot "m") "m"]

/-- 宣言の初期化子で入れた、グローバル変数と `static` 変数の値とポインタを呼ぶ -/
def initCases : List ExecCase :=
  let from' := fun (id : String) => s!"init_{id}"
  let decl := fun (id : String) => s!"Wide {from' id} = {({ kind := 1, n := 5 } : Obj).lit};"
  let body := fun (id : String) (pointer : Bool) (p : String) => (do
    let c := if pointer then arrow p else dot p
    Build.declare (from' id) { kind := 1, n := 5 } (global := true)
    Build.attach p (if pointer then .addr (from' id) else .cell (from' id))
    Build.show' [.read c p 1, .label c p]
    Build.add c p 4
    Build.show' [.read c p 2, .obj (from' id)] : Build Unit)
  let staticBody := fun (id : String) (pointer : Bool) => (do
    let c := if pointer then arrow "kept" else dot "kept"
    Build.code [s!"for (int i = 0; i < 3; i++) \{ " ++ say (hole s!"tick_{id}(i)") ++ " }"]
    Build.declare (from' id) { kind := 1, n := 5 } (global := true)
    Build.attach "kept" (if pointer then .addr (from' id) else .cell (from' id))
    Build.muted do
      for i in List.range 3 do
        Build.add c "kept" 2
        Build.show' [.read c "kept" (i : Nat)]
    Build.show' [.obj (from' id)] : Build Unit)
  let staticDecls := fun (id ty e : String) (pointer : Bool) =>
    let c := if pointer then arrow "kept" else dot "kept"
    [decl id, block s!"long tick_{id}(int k)" [s!"static {ty} kept = {e};", c "add" ++ "(2);", s!"return {c "read"}(k);"]]
  [ Build.case (name := "init_global_value") (decls := [decl "global_value", s!"Meter g_init_value = {from' "global_value"};"]) (body "global_value" false "g_init_value"),
    Build.case (name := "init_global_pointer") (decls := [decl "global_pointer", s!"Meter* g_init_pointer = &{from' "global_pointer"};"]) (body "global_pointer" true "g_init_pointer"),
    Build.case (name := "init_static_value") (decls := staticDecls "static_value" "Meter" (from' "static_value") false) (staticBody "static_value" false),
    Build.case (name := "init_static_pointer") (decls := staticDecls "static_pointer" "Meter*" ("&" ++ from' "static_pointer") true) (staticBody "static_pointer" true) ]

/-! ## 仮引数 -/

/-- インターフェースの型の仮引数を持つ関数へ渡す検査 -/
def paramCases : List ExecCase := [
  -- 構造体の変数を、そのまま実引数に書く（値からの変換。変更は元の変数へ届かない）
  Build.case (name := "param_convert") (decls := [block "long after_add(Meter m, int d)" ["m.add(d);", "return m.read(d);"]]) do
    declareThree
    for (v, i) in ["sm", "wi", "te"].zipIdx do
      Build.attach s!"m{i}" (.cell v)
      let _ ← Build.result s!"m{i}" "add" ((i + 2 : Nat) : Int)
      let r ← Build.result s!"m{i}" "read" ((i + 2 : Nat) : Int)
      Build.code [s!"long r{i} = after_add({v}, {i + 2});", say (hole s!"r{i}")]
      Build.expect [r]
    Build.show' [.obj "sm", .obj "wi", .obj "te"],
  -- 構造体の変数のアドレスを、そのまま実引数に書く（ポインタからの変換。変更は元の変数へ届く）
  Build.case (name := "param_convert_pointer") (decls := [block "long after_add_at(Meter* m, int d)" ["m->add(d);", "return m->read(d);"]]) do
    declareThree
    for (v, i) in ["sm", "wi", "te"].zipIdx do
      Build.attach s!"m{i}" (.addr v)
      let _ ← Build.result s!"m{i}" "add" ((i + 2 : Nat) : Int)
      let r ← Build.result s!"m{i}" "read" ((i + 2 : Nat) : Int)
      Build.code [s!"long r{i} = after_add_at(&{v}, {i + 2});", say (hole s!"r{i}")]
      Build.expect [r]
    Build.show' [.obj "sm", .obj "wi", .obj "te"],
  -- 整数の引数の間に、3つのインターフェース値を渡す
  Build.case (name := "param_many") (decls := [block "void show_many(int a, Meter x, long b, Meter y, tiny c, Meter z, int d)" [
      say "{a} {b} {c} {d}", say "{x.read(1)} {y.read(2)} {z.read(3)}", "x.add(1);", "y.add(2);", "z.add(3);"]]) do
    for (o, i) in three.zipIdx do Build.var s!"m{i}" (.made o)
    Build.code ["show_many(11, m0, -5000000001, m1, -12 as tiny, m2, 13);"]
    Build.expect ["11 -5000000001 -12 13"]
    Build.muted (Build.show' ((List.range 3).map fun i => .read (dot s!"m{i}") s!"m{i}" ((i + 1 : Nat) : Int)))
    Build.muted (do for i in List.range 3 do Build.add (dot s!"m{i}") s!"m{i}" ((i + 1 : Nat) : Int))
    Build.show' ((List.range 3).map fun i => .read (dot s!"m{i}") s!"m{i}" 0),
  -- スライスと固定長配列の仮引数の要素を呼ぶ
  Build.case (name := "param_slice") (decls := [block "void each_of(Meter[] ms)" ["for (int i = 0; i < 3; i++) {", "    ms[i].add(i);", "    " ++ say "{ms[i].read(i)} {ms[i].label()}", "}"]]) do
    Build.code (["Meter[] xs;"] ++ three.map fun o => s!"xs.push({(Source.made o).expr});")
    for (o, i) in three.zipIdx do Build.attach (at_ "xs" i) (.made o)
    Build.code ["each_of(xs);"]
    Build.muted (eachOf 3),
  Build.case (name := "param_array") (decls := [block "void each_in(Meter[3] ms)" ["for (int i = 0; i < 3; i++) {", "    ms[i].add(i);", "    " ++ say "{ms[i].read(i)} {ms[i].label()}", "}"]]) do
    Build.code [s!"Meter[3] xs = [{threeMade}];", "each_in(xs);"]
    for (o, i) in three.zipIdx do Build.attach (at_ "xs" i) (.made o)
    Build.muted (eachOf 3)
    Build.show' ((List.range 3).map fun i => .read (dot (at_ "xs" i)) (at_ "xs" i) 1) ]
where
  eachOf (n : Nat) : Build Unit := do
    for i in List.range n do
      Build.add (dot (at_ "xs" i)) (at_ "xs" i) (i : Nat)
      Build.show' [.read (dot (at_ "xs" i)) (at_ "xs" i) (i : Nat), .label (dot (at_ "xs" i)) (at_ "xs" i)]

end CmVerify.Items.Cm.Call06
