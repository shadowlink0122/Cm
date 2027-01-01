import CmVerify.Gen.Child
import CmVerify.Items.Nat.Abi02.Shapes

/-!
# Cの関数との受け渡し

形ごとに、Cのソースを1つと、受け渡しの向きと位置を変えた検査を作る。

- 渡す: 先頭（`in`）、ほかの引数の間（`mid`）、レジスタが足りなくなる位置（`late5`、`late7`、`late8`）、ポインタで渡す（`pointer`）
- 返す: Cの関数が作った値を返す（`out`）、受け取ってから別の値を返す（`turn`）
- 呼び返す: Cmの関数を関数ポインタでCへ渡し、Cから、構造体を渡す（`call`）、構造体を受け取る（`ask`）
- 渡す値の書き方: リテラル、関数の戻り値、グローバル変数、フィールド、要素、ポインタの先（`source`）

誤った受け渡しでも、レジスタやスタックに残った値が、偶然に期待値と同じになることがあるので、次のようにする。

- どの検査も、同じ関数を、違う値で2回呼ぶか、違う値の構造体を2つ渡す
- Cの関数が返す値は、Cのソースだけにある

誤った受け渡しは、スタックを壊すことがあるので、どの検査も、子プロセスで動かす（`CmVerify/Gen/Child.lean`）。
-/

namespace CmVerify.Items.Nat.Abi02

open CmVerify.Gen CmVerify.Gen.Generic

/-- Cの側で使う番号（Cmの側の値は `0` と `1`） -/
def other : Nat := 2
def third : Nat := 3

/-- 整数のレジスタを `n` 個使う仮引数（`late8` は、浮動小数のレジスタも8個使う） -/
def lead (n : Nat) (double : Bool) (int64 : String) : String :=
  ", ".intercalate (((List.range n).map fun i => s!"{int64} p{i}") ++ (if double then (List.range 8).map fun i => s!"double d{i}" else []))

def leadArgs (n : Nat) (double : Bool) : String :=
  ", ".intercalate (((List.range n).map fun i => s!"({i + 11} as long)") ++ (if double then (List.range 8).map fun i => s!"{i}.5" else []))

def leadNotes (n : Nat) (double : Bool) : String :=
  " ".intercalate (((List.range n).map fun i => s!"note(p{i});") ++ (if double then (List.range 8).map fun i => s!"note((int64_t)(d{i} * 2.0));" else []))

def leadCodes (n : Nat) (double : Bool) : List String := ((List.range n).map fun i => toString (i + 11)) ++ (if double then (List.range 8).map fun i => toString (2 * i + 1) else [])

/-- レジスタが足りなくなる位置（前に置く整数の数と、浮動小数を置くか） -/
def lates : List (String × Nat × Bool) := [("late5", 5, false), ("late7", 7, false), ("late8", 8, true)]

/-- Cのソース -/
def cSource (s : Shape) : String × String :=
  let T := s.cName
  let t := s.tag
  (s!"{t}.c", "\n".intercalate (Foreign.prelude ++ dedup s.part.cDecls ++ [
    s!"static {T} made(int32_t k) \{ {T} s; memset(&s, 0, sizeof s); if (k == {other}) \{ {s.fill "s" other} } else \{ {s.fill "s" third} } return s; }",
    s!"void abi_in_{t}({T} s) \{ {s.notes "s"} }",
    s!"void abi_mid_{t}(int64_t a, double b, {T} s, int32_t c, float d, {T} t) \{ note(a); note((int64_t)(b * 2.0)); {s.notes "s"} note(c); note((int64_t)(d * 2.0f)); {s.notes "t"} }"]
    ++ lates.map (fun (name, n, double) => s!"void abi_{name}_{t}({lead n double "int64_t"}, {T} s, {T} t) \{ {leadNotes n double} {s.notes "s"} {s.notes "t"} }")
    ++ [s!"void abi_pointer_{t}(const {T}* p, {T}* q) \{ {s.notes "(*p)"} *q = made({other}); }",
    s!"{T} abi_out_{t}(int32_t k) \{ return made(k); }",
    s!"{T} abi_turn_{t}({T} s, int32_t k) \{ {s.notes "s"} return made(k); }",
    s!"void abi_call_{t}(void (*f)({T}, int32_t), int32_t k) \{ f(made(k), k); }",
    s!"void abi_ask_{t}({T} (*f)(int32_t), int32_t k) \{ {T} s = f(k); {s.notes "s"} }", ""]))

/-- Cmの側の宣言 -/
def externs (s : Shape) : List String :=
  let T := s.kind.ty
  let t := s.tag
  Foreign.decls ++ [s!"extern \"C\" void abi_in_{t}({T} s);", s!"extern \"C\" void abi_mid_{t}(long a, double b, {T} s, int c, float d, {T} t);"]
  ++ lates.map (fun (name, n, double) => s!"extern \"C\" void abi_{name}_{t}({lead n double "long"}, {T} s, {T} t);")
  ++ [s!"extern \"C\" void abi_pointer_{t}({T}* p, {T}* q);", s!"extern \"C\" {T} abi_out_{t}(int k);", s!"extern \"C\" {T} abi_turn_{t}({T} s, int k);",
   s!"extern \"C\" void abi_call_{t}(void*({T}, int) f, int k);", s!"extern \"C\" void abi_ask_{t}({T}*(int) f, int k);"]

/-- 1つの検査（本体は、子プロセスで動かす） -/
def boundary (name : String) (s : Shape) (decls body want : List String) : ExecCase :=
  let fnName := s!"run_{name}_{s.tag}"
  { name := s!"{name}_{s.tag}", decls := s.kind.uses ++ externs s ++ Child.decls ++ decls ++ [fn s!"void {fnName}()" body], body := Child.call fnName
    expect := lines ("code 0" :: want.map ("out|" ++ ·)) }

def valueOf (s : Shape) (x : String) (k : Nat) : String := s!"{s.kind.ty} {x} = {s.kind.lit k};"
def dump (s : Shape) (p : String) : String := say (s.kind.view p)

def passing (s : Shape) : List ExecCase :=
  let t := s.tag
  [boundary "in" s [] [valueOf s "v" 0, valueOf s "w" 1, s!"abi_in_{t}(v);", s!"abi_in_{t}(w);", "show_seen();"] (s.codes 0 ++ s.codes 1),
   boundary "mid" s [] [valueOf s "v" 0, valueOf s "w" 1, s!"abi_mid_{t}(5000000000, 2.5, v, -7, 1.5 as float, w);", "show_seen();"] (["5000000000", "5"] ++ s.codes 0 ++ ["-7", "3"] ++ s.codes 1)]
  ++ lates.map (fun (name, n, double) =>
    boundary name s [] [valueOf s "v" 0, valueOf s "w" 1, s!"abi_{name}_{t}({leadArgs n double}, v, w);", "show_seen();"] (leadCodes n double ++ s.codes 0 ++ s.codes 1))
  ++ [boundary "pointer" s [] [valueOf s "v" 0, valueOf s "w" 1, s!"abi_pointer_{t}(&v, &w);", "show_seen();", dump s "w"] (s.codes 0 ++ [s.kind.shown other])]

def returning (s : Shape) : List ExecCase :=
  let t := s.tag
  let T := s.kind.ty
  [boundary "out" s [] [s!"{T} x = abi_out_{t}({other});", dump s "x", s!"x = abi_out_{t}({third});", dump s "x"] [s.kind.shown other, s.kind.shown third],
   boundary "turn" s [] [valueOf s "v" 0, valueOf s "w" 1, s!"{T} x = abi_turn_{t}(v, {other});", dump s "x", s!"x = abi_turn_{t}(w, {third});", dump s "x", "show_seen();"]
     ([s.kind.shown other, s.kind.shown third] ++ s.codes 0 ++ s.codes 1)]

def calling (s : Shape) : List ExecCase :=
  let t := s.tag
  let T := s.kind.ty
  [boundary "call" s [fn s!"void taken_{t}({T} s, int k)" [dump s "s", say "{k}"]] [s!"abi_call_{t}(taken_{t}, {other});", s!"abi_call_{t}(taken_{t}, {third});"]
     [s.kind.shown other, toString other, s.kind.shown third, toString third],
   boundary "ask" s [fn s!"{T} given_{t}(int k)" [s!"if (k == 0) \{ return {s.kind.lit 0}; }", s!"return {s.kind.lit 1};"]] [s!"abi_ask_{t}(given_{t}, 0);", s!"abi_ask_{t}(given_{t}, 1);", "show_seen();"]
     (s.codes 0 ++ s.codes 1)]

/-- 渡す値の書き方を変えた検査 -/
def sources (s : Shape) : ExecCase :=
  let t := s.tag
  let T := s.kind.ty
  boundary "source" s [s!"{T} global_{t} = {s.kind.lit 1};", s!"struct Hold_{t} \{ int level; {T} inner; }", fn s!"{T} make_{t}(int k)" [s!"if (k == 0) \{ return {s.kind.lit 0}; }", s!"return {s.kind.lit 1};"]]
    [s!"abi_in_{t}({s.kind.lit 0});", s!"abi_in_{t}(make_{t}(1));", s!"abi_in_{t}(global_{t});", s!"Hold_{t} h = Hold_{t}\{level: 1, inner: {s.kind.lit 0}};", s!"abi_in_{t}(h.inner);",
     s!"{T}[2] cells = [{s.kind.lit 0}, {s.kind.lit 1}];", "for (int i = 0; i < 2; i++) { " ++ s!"abi_in_{t}(cells[i]);" ++ " }", s!"{T}* p = &cells[1];", s!"abi_in_{t}(*p);", s!"abi_in_{t}(abi_out_{t}({other}));", "show_seen();"]
    ([0, 1, 1, 0, 0, 1, 1, other].flatMap s.codes)

/-- Cライブラリの関数 -/
def library : List ExecCase :=
  let run := fun (name T int f : String) =>
    let pairs : List (Int × Int) := [(17, 5), (-23, 7)]
    { name := s!"library_{name}", decls := Child.decls ++ [s!"struct {T} \{ {int} quot; {int} rem; }", s!"extern \"C\" {T} {f}({int} a, {int} b);",
        fn s!"void run_{name}()" (pairs.zipIdx.flatMap fun ((a, b), i) => [s!"{T} d{i} = {f}({a}, {b});", say s!"\{d{i}.quot} \{d{i}.rem}"])]
      body := Child.call s!"run_{name}", expect := lines ("code 0" :: pairs.map fun (a, b) => s!"out|{a.tdiv b} {a.tmod b}") : ExecCase }
  [run "div" "DivInt" "int" "div", run "ldiv" "DivLong" "long" "ldiv"]

/-- 1つの形に当てはまる全ての検査 -/
def everything (s : Shape) : List ExecCase := passing s ++ returning s ++ calling s ++ [sources s]

/-! ## 検査にする組 -/

/-- レジスタを2つ使う整数の構造体 -/
def paired : List String := ["i64x2", "i8i64", "i64i32", "i32i64", "in_i64x2", "arr_i64x2", "text_i64", "ref_i64"]

/-- arm64とx86-64のどちらでも、レジスタが足りる位置では、今の `cm` が正しく受け渡す構造体 -/
def sound : List String := ["i8", "i32", "i64", "f32", "f64", "f64x2", "in_f64x2"] ++ paired

/-- 誤る形の代表（向きや位置と、構造体。片方の機械だけで誤るものを含む） -/
def departures : List (String × List String) := [
  ("in", ["i32x2", "arr_i32x4", "f32x2", "i32f64", "f64x3", "i64x3"]), ("mid", ["i64f64", "f32x4", "i64x3"]), ("late5", ["i64x2", "f32x2", "i64x3"]), ("late7", ["i64x2", "f32x2"]),
  ("late8", ["i8", "i64x3"]), ("out", ["i32x2", "f32x2", "i32f64", "i32x5", "i64x3", "f64x4"]), ("turn", ["i8x2", "i64x3"]), ("call", ["i32x2", "f32x2", "i64f64", "i64x3"]), ("ask", ["i32x2", "f32x2", "i64f64", "i64x3"])]

/-- 検査にするか

今の `cm` は、多くの組で受け渡しを誤るので、正しい組と、誤る組の代表だけを検査にする。
誤りが直ったら、ここを常に `true` にすると、全ての組を確かめられる。 -/
def chosen (form tag : String) : Bool :=
  let roomy := match form with
    | "late5" | "late7" => sound.contains tag && !paired.contains tag
    | "late8" => sound.contains tag && !["i8", "i32"].contains tag
    -- ポインタで渡す形は、構造体の配置だけで決まり、どの構造体でも正しい
    | "pointer" => true
    | _ => sound.contains tag
  roomy || departures.any fun (f, tags) => f == form && tags.contains tag

/-- 1つの形の検査 -/
def checks (s : Shape) : List ExecCase := (everything s).filter fun c => chosen (c.name.dropEnd (s.tag.length + 1)).toString s.tag

end CmVerify.Items.Nat.Abi02
