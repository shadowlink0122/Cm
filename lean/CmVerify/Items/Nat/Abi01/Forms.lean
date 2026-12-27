import CmVerify.Items.Nat.Abi01.Shapes

/-!
# 構造体を受け渡す形

型ごとに、受け渡しの形を当てはめて、受け取った側と返された側で、全てのフィールドを出力する。
どの検査も、値の違う2つの構造体（変数 `v` と `w`）を使う。

- 引数の位置: 先頭（`first`）、ほかの引数の間（`middle`）、レジスタを使い切った後（`late`）
- 値であること: 受け取った側での書き換えが、渡した側に見えない（`change`）
- 戻り値: 返す（`give`）、返された値をそのまま渡す（`through`）、受け取った変数へ書き戻す（`store`）
- 呼び出しの種類: 再帰（`turn`、`tree`）、メソッド（`method`）、コンストラクタ（`build`）、演算子（`operator`）、ジェネリック関数（`generic`）、ラムダ（`lambda`）、関数ポインタ（`pointer_…`）、インターフェース（`interface_…`）
- 渡す値の置き場所: 配列の要素（`element`）、グローバル変数とフィールドとポインタの先（`place`）
- 浮動小数から整数への変換を、片方の関数だけに置く（`cast_…`）
  - arm64の `-O0` では、変換を含む関数だけ、LLVMの命令選択の方式が変わるので、2つの方式で引数の位置が同じかどうかを確かめられる
-/

namespace CmVerify.Items.Nat.Abi01

open CmVerify.Gen.Generic

/-- 変数 `v` と `w` に、2つの値を入れる文 -/
def both (k : Kind) : List String := [s!"{k.ty} v = {k.lit k.picks.1};", s!"{k.ty} w = {k.lit k.picks.2};"]

/-- 全ての値を1行に出力する文 -/
def dump (k : Kind) (p : String) : String := say (k.view p)

/-- 1つの検査（`want` の `false` は `v` の値、`true` は `w` の値の行） -/
def form (name : String) (k : Kind) (decls body : List String) (want : List String) : ExecCase :=
  { name := s!"{name}_{k.tag}", decls := k.uses ++ decls, body, expect := lines want }

def valueV (k : Kind) : String := k.shown k.picks.1
def valueW (k : Kind) : String := k.shown k.picks.2

/-! ## 引数の位置 -/

def firstDecl (k : Kind) : String := fn s!"void first_{k.tag}({k.ty} s)" [dump k "s"]

def first (k : Kind) : ExecCase :=
  form "first" k [firstDecl k] (both k ++ [s!"first_{k.tag}(w);", s!"first_{k.tag}(v);", s!"first_{k.tag}({k.lit k.picks.2});"]) [valueW k, valueV k, valueW k]

def middle (k : Kind) : ExecCase :=
  form "middle" k [fn s!"int middle_{k.tag}(long x, {k.ty} s, double y, {k.ty} t, int z)" [dump k "s", dump k "t", say "{x} {y} {z}", "return z;"]]
    (both k ++ [say (hole s!"middle_{k.tag}(5000000000, v, 2.5, w, 7)")]) [valueV k, valueW k, "5000000000 2.5 7", "7"]

/-- 整数と浮動小数のレジスタを使い切る仮引数と、その実引数 -/
def filler : String := ", ".intercalate (((List.range 8).map fun i => s!"long p{i}") ++ (List.range 8).map fun i => s!"double d{i}")
def filling : String := ", ".intercalate (((List.range 8).map fun i => toString (i + 1)) ++ (List.range 8).map fun i => s!"{i}.5")

def lateDecl (k : Kind) : String :=
  fn s!"int late_{k.tag}({filler}, {k.ty} s, {k.ty} t, tiny last)" [dump k "s", dump k "t", say "{p0} {p7} {d0} {d7} {last}", "return 3;"]

def lateCall (k : Kind) : String := say (hole s!"late_{k.tag}({filling}, v, w, -9 as tiny)")
def lateWant (k : Kind) : List String := [valueV k, valueW k, "1 8 0.5 7.5 -9", "3"]

def late (k : Kind) : ExecCase := form "late" k [lateDecl k] (both k ++ [lateCall k]) (lateWant k)

/-! ## 値であること -/

def change (s : Shape) : ExecCase :=
  let k := s.kind
  form "change" k
    [fn s!"void change_{k.tag}({k.ty} s)" (s.fields.map (fun (f, lit) => s!"s.{f} = {lit k.picks.2};") ++ [dump k "s"]), fn s!"void replace_{k.tag}({k.ty} s, {k.ty} t)" ["s = t;", dump k "s"]]
    (both k ++ [s!"change_{k.tag}(v);", dump k "v", s!"replace_{k.tag}(w, v);", dump k "w"]) [valueW k, valueV k, valueV k, valueW k]

/-! ## 戻り値 -/

/-- 番号で値を選んで返す関数の本体 -/
def giving (k : Kind) : List String := [s!"if (n == 0) \{ return {k.lit k.picks.1}; }", s!"{k.ty} r = {k.lit k.picks.2};", "return r;"]

def give (k : Kind) : ExecCase :=
  form "give" k [fn s!"{k.ty} give_{k.tag}(int n)" (giving k)]
    [s!"{k.ty} x = give_{k.tag}(0);", dump k "x", s!"{k.ty} y = give_{k.tag}(1);", dump k "y", s!"x = give_{k.tag}(1);", dump k "x"] [valueV k, valueW k, valueW k]

def through (k : Kind) : ExecCase :=
  form "through" k [firstDecl k, fn s!"{k.ty} same_{k.tag}({k.ty} s)" ["return s;"]]
    (both k ++ [s!"{k.ty} x = same_{k.tag}(same_{k.tag}(v));", dump k "x", s!"first_{k.tag}(same_{k.tag}(w));"]) [valueV k, valueW k]

def pickDecl (k : Kind) : String := fn s!"{k.ty} pick_{k.tag}({k.ty} s, {k.ty} t, int n)" ["if (n == 0) { return s; }", "return t;"]

def store (k : Kind) : ExecCase :=
  form "store" k [pickDecl k]
    (both k ++ [s!"v = pick_{k.tag}(v, w, 1);", dump k "v", s!"w = pick_{k.tag}(w, {k.lit k.picks.1}, 1);", dump k "w", s!"v = pick_{k.tag}(w, v, 0);", dump k "v"])
    [valueW k, valueV k, valueV k]

/-! ## 呼び出しの種類 -/

def turn (k : Kind) : ExecCase :=
  form "turn" k [fn s!"{k.ty} turn_{k.tag}({k.ty} s, {k.ty} t, int n)" ["if (n == 0) { return s; }", s!"return turn_{k.tag}(t, s, n - 1);"]]
    (both k ++ [s!"{k.ty} x = turn_{k.tag}(v, w, 5);", dump k "x", s!"{k.ty} y = turn_{k.tag}(v, w, 4);", dump k "y"]) [valueW k, valueV k]

/-- 2回の再帰の結果を次の再帰へ渡す関数の、期待する値（`fuel` は、呼び出しの深さの上限） -/
def treeValue : Nat → String → String → Int → String
  | 0, s, _, _ => s
  | fuel + 1, s, t, n =>
    if n ≤ 0 then s
    else
      let l := treeValue fuel t s (n - 1)
      let r := treeValue fuel l t (n - 2)
      if n % 3 == 1 then l else r

/-- 2回の再帰（末尾の呼び出しではないので、最適化でループにならない） -/
def tree (k : Kind) : ExecCase :=
  form "tree" k
    [fn s!"{k.ty} tree_{k.tag}({k.ty} s, {k.ty} t, int n)"
      ["if (n <= 0) { return s; }", s!"{k.ty} l = tree_{k.tag}(t, s, n - 1);", s!"{k.ty} r = tree_{k.tag}(l, t, n - 2);", "if (n % 3 == 1) { return l; }", "return r;"]]
    (both k ++ [3, 4].flatMap fun (n : Nat) => [s!"{k.ty} x{n} = tree_{k.tag}(v, w, {n});", dump k s!"x{n}"]) ([3, 4].map fun n => treeValue 10 (valueV k) (valueW k) n)

def method (k : Kind) : ExecCase :=
  let keep := s!"Keep_{k.tag}"
  form "method" k
    [s!"struct {keep} \{ {k.ty} kept; int count; }",
     s!"impl {keep} \{\n    void put({k.ty} s, int n) \{ self.kept = s; self.count = n; }\n    {k.ty} get() \{ return self.kept; }\n    {k.ty} trade({k.ty} s) \{ {k.ty} old = self.kept; self.kept = s; return old; }\n}"]
    (both k ++ [s!"{keep} h = {keep}\{kept: v, count: 1};", s!"{k.ty} x = h.get();", dump k "x", "h.put(w, 7);", s!"{k.ty} a = h.kept;", dump k "a", s!"{k.ty} y = h.trade(v);", dump k "y", s!"{k.ty} b = h.kept;", dump k "b", say "{h.count}"])
    [valueV k, valueW k, valueW k, valueV k, "7"]

def build (k : Kind) : ExecCase :=
  let made := s!"Made_{k.tag}"
  form "build" k [s!"struct {made} \{ {k.ty} kept; int count; }", s!"impl {made} \{\n    self({k.ty} s, int n) \{ self.kept = s; self.count = n; }\n}"]
    (both k ++ [s!"{made} m(w, 7);", s!"{k.ty} x = m.kept;", dump k "x", say "{m.count}"]) [valueW k, "7"]

def operator (k : Kind) : ExecCase :=
  form "operator" k [s!"impl {k.ty} for Add \{\n    operator {k.ty} +({k.ty} o) \{ {dump k "o"} return o; }\n}"]
    (both k ++ [s!"{k.ty} x = v + w;", dump k "x"]) [valueW k, valueW k]

def generically (k : Kind) : ExecCase :=
  form "generic" k [fn "<U> U keep_value(U a)" ["return a;"], fn "<U> U choose_value(U a, U b, int n)" ["if (n == 0) { return a; }", "return b;"]]
    (both k ++ [s!"{k.ty} x = keep_value(v);", dump k "x", s!"{k.ty} y = choose_value(v, w, 1);", dump k "y"]) [valueV k, valueW k]

def lambda (k : Kind) : ExecCase :=
  form "lambda" k [s!"typedef Same_{k.tag} = {k.ty}*({k.ty}, int);"]
    (both k ++ [s!"Same_{k.tag} f = ({k.ty} s, int n) => \{ return s; };", s!"{k.ty} x = f(w, 1);", dump k "x"]) [valueW k]

/-! ## 関数ポインタ -/

def makeDecls (k : Kind) : List String := [s!"typedef Make_{k.tag} = {k.ty}*(int);", fn s!"{k.ty} held_{k.tag}(int n)" (giving k)]

/-- 関数の名前で初期化した変数から呼ぶ -/
def pointerLocal (k : Kind) : ExecCase :=
  form "pointer_local" k [s!"typedef Pass_{k.tag} = {k.ty}*({k.ty}, {k.ty}, int);", pickDecl k]
    (both k ++ [s!"Pass_{k.tag} f = pick_{k.tag};", s!"{k.ty} x = f(v, w, 1);", dump k "x"]) [valueW k]

/-- 仮引数の関数ポインタが返す（同じ関数を、名前でも呼ぶ） -/
def pointerGive (k : Kind) : ExecCase :=
  form "pointer_give" k (makeDecls k ++ [fn s!"{k.ty} ask_{k.tag}(Make_{k.tag} f, int n)" ["return f(n);"]])
    [s!"{k.ty} x = ask_{k.tag}(held_{k.tag}, 1);", dump k "x", s!"{k.ty} y = held_{k.tag}(0);", dump k "y"] [valueW k, valueV k]

/-- フィールドの関数ポインタが返す -/
def pointerField (k : Kind) : ExecCase :=
  form "pointer_field" k (makeDecls k ++ [s!"struct Hook_{k.tag} \{ Make_{k.tag} make; int count; }"])
    [s!"Hook_{k.tag} h = Hook_{k.tag}\{make: held_{k.tag}, count: 1};", s!"Make_{k.tag} f = h.make;", s!"{k.ty} x = f(h.count);", dump k "x"] [valueW k]

/-- 仮引数の関数ポインタへ渡す -/
def pointerTake (k : Kind) : ExecCase :=
  form "pointer_take" k [firstDecl k, s!"typedef Tell_{k.tag} = void*({k.ty});", fn s!"void tell_{k.tag}(Tell_{k.tag} f, {k.ty} s)" ["f(s);"]]
    (both k ++ [s!"tell_{k.tag}(first_{k.tag}, w);"]) [valueW k]

/-! ## インターフェース -/

def takeDecls (k : Kind) : List String :=
  [s!"interface Taker_{k.tag} \{ void take({k.ty} s, int n); }", s!"struct Dock_{k.tag} \{ int level; }",
   s!"impl Dock_{k.tag} for Taker_{k.tag} \{\n    void take({k.ty} s, int n) \{ {dump k "s"} {say "{self.level} {n}"} }\n}"]

def giveDecls (k : Kind) : List String :=
  [s!"interface Giver_{k.tag} \{ {k.ty} make(int n); }", s!"struct Mint_{k.tag} \{ int level; }", s!"impl Mint_{k.tag} for Giver_{k.tag} \{\n    {k.ty} make(int n) \{ {" ".intercalate (giving k)} }\n}"]

/-- 実装のメソッドを、構造体の変数から呼ぶ -/
def implemented (k : Kind) : ExecCase :=
  form "implemented" k (takeDecls k ++ giveDecls k)
    (both k ++ [s!"Dock_{k.tag} d = Dock_{k.tag}\{level: 3};", "d.take(w, 4);", s!"Mint_{k.tag} m = Mint_{k.tag}\{level: 3};", s!"{k.ty} x = m.make(0);", dump k "x"]) [valueW k, "3 4", valueV k]

/-- インターフェースの値から、構造体を受け取るメソッドを呼ぶ -/
def interfaceTake (k : Kind) : ExecCase :=
  form "interface_take" k (takeDecls k) (both k ++ [s!"Dock_{k.tag} d = Dock_{k.tag}\{level: 3};", s!"Taker_{k.tag} i = d;", "i.take(w, 4);"]) [valueW k, "3 4"]

/-- インターフェースの値から、構造体を返すメソッドを呼ぶ -/
def interfaceGive (k : Kind) : ExecCase :=
  form "interface_give" k (giveDecls k) [s!"Mint_{k.tag} m = Mint_{k.tag}\{level: 3};", s!"Giver_{k.tag} i = m;", s!"{k.ty} x = i.make(1);", dump k "x"] [valueW k]

/-! ## 渡す値の置き場所 -/

def element (k : Kind) : ExecCase :=
  form "element" k [firstDecl k, pickDecl k]
    (both k ++ [s!"{k.ty}[3] cells = [v, w, v];", s!"for (int i = 0; i < 3; i++) \{ first_{k.tag}(cells[i]); cells[i] = pick_{k.tag}(cells[i], cells[(i + 1) % 3], 1); }"]
      ++ (List.range 3).map fun i => s!"first_{k.tag}(cells[{i}]);") [valueV k, valueW k, valueV k, valueW k, valueV k, valueW k]

def place (k : Kind) : ExecCase :=
  form "place" k [firstDecl k, pickDecl k, s!"{k.ty} shelf_{k.tag} = {k.lit k.picks.1};", s!"struct Place_{k.tag} \{ int level; {k.ty} inner; }"]
    (both k ++ [s!"Place_{k.tag} p = Place_{k.tag}\{level: 1, inner: w};", s!"first_{k.tag}(shelf_{k.tag});", s!"first_{k.tag}(p.inner);", s!"p.inner = pick_{k.tag}(p.inner, shelf_{k.tag}, 1);", dump k "p.inner",
      s!"shelf_{k.tag} = pick_{k.tag}(shelf_{k.tag}, w, 1);", dump k s!"shelf_{k.tag}", s!"{k.ty}* q = &p.inner;", s!"first_{k.tag}(*q);", s!"*q = pick_{k.tag}(*q, shelf_{k.tag}, 1);", dump k "p.inner", say "{p.level}"])
    [valueV k, valueW k, valueV k, valueW k, valueV k, valueW k, "1"]

/-! ## 浮動小数から整数への変換を含む関数 -/

/-- 受け取る関数だけに変換がある（先頭の引数） -/
def castFirst (k : Kind) : ExecCase :=
  form "cast_first" k [fn s!"long cast_first_{k.tag}({k.ty} s, double x)" [dump k "s", "return x as long;"]] (both k ++ [say (hole s!"cast_first_{k.tag}(w, 2.5)")]) [valueW k, "2"]

/-- 受け取る関数だけに変換がある（レジスタを使い切った後の引数） -/
def castLate (k : Kind) : ExecCase :=
  form "cast_late" k [fn s!"long cast_late_{k.tag}({filler}, {k.ty} s, {k.ty} t)" [dump k "s", dump k "t", "return d7 as long;"]] (both k ++ [say (hole s!"cast_late_{k.tag}({filling}, v, w)")])
    [valueV k, valueW k, "7"]

/-- 渡す関数だけに変換がある -/
def castCaller (k : Kind) : ExecCase :=
  form "cast_caller" k [lateDecl k] (both k ++ [lateCall k, "double x = 2.5;", say "{x as long}"]) (lateWant k ++ ["2"])

end CmVerify.Items.Nat.Abi01
