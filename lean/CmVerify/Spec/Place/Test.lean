import CmVerify.Spec.Place

/-!
# 多段の左辺値の意味論の確認

`CmVerify/Spec/Place.lean` の定義が、チュートリアルの例のとおりの値になることと、書いた経路の先だけが変わることを、具体的な値で確かめる。
-/

namespace CmVerify.Spec.Place.Test

open CmVerify.Spec.Place

/-- 2つのスカラを持つ構造体 -/
def pair (a b : Int) : Val Int := .struct [("x", .leaf a), ("y", .leaf b)]

/-- 構造体の配列と、2次元の配列を持つ構造体 -/
def sample : Val Int :=
  .struct [("tag", .leaf 1), ("items", .array [pair 2 3, pair 4 5, pair 6 7]),
    ("grid", .array [.array [.leaf 8, .leaf 9], .array [.leaf 10, .leaf 11], .array [.leaf 12, .leaf 13]])]

/-- 代入の並びを、順に行う -/
def assign (v : Val Int) (ws : List (Path × Int)) : Option (Val Int) :=
  ws.foldlM (fun v (p, n) => set? v p (.leaf n)) v

/-- 全てのスカラの値 -/
def flat (v : Val Int) : List Int := (leaves v).map (·.2)

-- 「ネストした構造体」の例（`line.start.x = 0;` から `line.end.y = 100;` まで）
#guard (assign (.struct [("start", pair 7 7), ("end", pair 7 7)])
  [([.field "start", .field "x"], 0), ([.field "start", .field "y"], 0), ([.field "end", .field "x"], 100), ([.field "end", .field "y"], 100)]).map flat
  == some [0, 0, 100, 100]
-- 「構造体配列」の例（`points[1].x = 10;` と `points[2].y = 40;`）
#guard (assign (.array [pair 0 0, pair 0 0, pair 0 0]) [([.index 1, .field "x"], 10), ([.index 2, .field "y"], 40)]).map flat
  == some [0, 0, 10, 0, 0, 40]
-- 「多次元配列」の例（`int[4][3]` は4個の要素の行が3個で、`matrix[i][j] = i * 4 + j` は、並びの順の番号になる）
#guard (assign (.array (List.replicate 3 (.array (List.replicate 4 (.leaf 0)))))
  ((List.range 3).flatMap fun i => (List.range 4).map fun j => ([.index i, .index j], ((i * 4 + j : Nat) : Int)))).map flat
  == some ((List.range 12).map Int.ofNat)
-- `sample.items[1].y = 50;` と `sample.grid[2][0] = 120;` は、指したスカラだけを変える
#guard (set? sample [.field "items", .index 1, .field "y"] (.leaf 50)).map flat == some [1, 2, 3, 4, 50, 6, 7, 8, 9, 10, 11, 12, 13]
#guard (set? sample [.field "grid", .index 2, .index 0] (.leaf 120)).map flat == some [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 120, 13]
-- 構造体と行の全体の代入は、その中の全てのスカラを変え、外のスカラを変えない
#guard (set? sample [.field "items", .index 0] (pair 20 30)).map flat == some [1, 20, 30, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]
#guard (set? sample [.field "grid", .index 1] (.array [.leaf 100, .leaf 110])).map flat == some [1, 2, 3, 4, 5, 6, 7, 8, 9, 100, 110, 12, 13]
-- どのスカラに書いても、同じ経路で書いた値が読め、他の全てのスカラは元の値のままである
#guard (leaves sample).all fun (p, _) =>
  match set? sample p (.leaf 99) with
  | none => false
  | some w => leaf? w p == some 99 && (leaves w).map (·.1) == (leaves sample).map (·.1) &&
      (leaves sample).all fun (q, a) => q == p || (apart p q && leaf? w q == some a)
-- 全てのスカラの経路は重ならず、経路で読んだ値は、並びの値と同じである
#guard (leaves sample).all fun (p, a) => leaf? sample p == some a && ((leaves sample).filter (·.1 == p)).length == 1
-- 無いフィールド、範囲の外の添字、種類の違う段、スカラの先は、値を定めない
#guard (set? sample [.field "none"] (.leaf 0)).isNone && (set? sample [.field "items", .index 3, .field "x"] (.leaf 0)).isNone
#guard (set? sample [.index 0] (.leaf 0)).isNone && (set? sample [.field "tag", .field "x"] (.leaf 0)).isNone
-- 片方がもう片方を含む経路は、分かれていない
#guard !apart [.field "items"] [.field "items", .index 0] && apart [.field "items", .index 0] [.field "items", .index 1, .field "x"]

end CmVerify.Spec.Place.Test
