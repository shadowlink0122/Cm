import CmVerify.Gen.Drop

/-!
# デストラクタを持つ型と、値を作る関数

デストラクタを持つ値の内包の形（構造体、固定長配列、ペイロード付きenumと、その入れ子）と、大きさを変えた型を並べる。
どの型も、値の中の番号が全て違うので、破棄の行の並びから、破棄の回数と順序が分かる。
デストラクタの回数と順序を確かめる検証項目が、共通に使う。
-/

namespace CmVerify.Gen.Drop.Types

open CmVerify.Spec.Drop

/-- 番号だけを持つ構造体 -/
def res : Ty := .record "Res" (some "D") true []
/-- 番号の後ろに、デストラクタの無いフィールドを持つ構造体（24バイト） -/
def wide : Ty := .record "Wide" (some "W") true [("a", .plain "long" "-5000000001"), ("b", .plain "double" "2.5")]
/-- デストラクタを持たず、デストラクタを持つフィールドを2つ持つ構造体 -/
def pair : Ty := .record "Pair" none false [("x", res), ("y", res)]
/-- デストラクタと、デストラクタを持つフィールドの両方を持つ構造体 -/
def owner : Ty := .record "Owner" (some "O") true [("r", res)]
/-- デストラクタを持つフィールドの間に、デストラクタの無いフィールドを挟んだ構造体 -/
def mixed : Ty := .record "Mixed" none false [("a", .plain "tiny" "-7"), ("r", res), ("s", .plain "string" "\"pad\""), ("w", wide), ("n", .plain "long" "9"), ("q", res)]
/-- 入れ子の構造体 -/
def nest : Ty := .record "Nest" (some "N") true [("a", res), ("p", pair), ("o", owner)]
/-- 固定長配列をフィールドに持つ構造体 -/
def rack : Ty := .record "Rack" none false [("rs", .array 2 res), ("os", .array 2 owner), ("z", res)]
/-- 番号を持たないデストラクタと、デストラクタを持つフィールドを持つ構造体 -/
def stamp : Ty := .record "Stamp" (some "S") false [("x", res), ("y", owner)]
/-- 160バイトを超える構造体（値渡しの引数と戻り値を、ポインタで受け渡す大きさ） -/
def bulk : Ty := .record "Bulk" (some "B") true [("pad", .plain "long[16]" "[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]"), ("r", res), ("o", owner)]
/-- ペイロード付きenum -/
def slot : Ty := .enum "Slot" [("Empty", none), ("Full", some res), ("Both", some pair), ("Own", some owner), ("Plain", some (.plain "int" "5"))]
/-- enumをフィールドに持つ構造体 -/
def cabin : Ty := .record "Cabin" (some "C") true [("s", slot), ("r", res), ("t", slot)]

/-- 検査で使う型（検査の名前に使う語、型、enumのバリアントの番号） -/
def subjects : List (String × Ty × Nat) := [
  ("res", res, 0), ("wide", wide, 0), ("pair", pair, 0), ("owner", owner, 0), ("mixed", mixed, 0), ("nest", nest, 0), ("rack", rack, 0), ("stamp", stamp, 0), ("bulk", bulk, 0),
  ("res3", .array 3 res, 0), ("pair2", .array 2 pair, 0), ("owner2", .array 2 owner, 0), ("grid", .array 3 (.array 2 res), 0),
  ("empty", slot, 0), ("full", slot, 1), ("both", slot, 2), ("own", slot, 3), ("plain", slot, 4), ("cabin", cabin, 1), ("cabin2", cabin, 2)]

/-! ## 型の性質 -/

/-- ゼロ値が文書で決まっている型かどうか（enumを含まない） -/
def zeroable (t : Ty) : Bool := (t.fill 0 0).1.zero.isSome

/-- 固定長配列でない型かどうか -/
def single (t : Ty) : Bool := match t with | .array .. => false | _ => true

/-- 値の中に、`first` で読める番号があるかどうか -/
def readable (t : Ty) : Bool := (Gen.Drop.firstPath t).isSome && (match t with | .record .. => true | _ => false)

/-! ## 値を作る関数と、受け取る関数 -/

/-- 型と、enumのバリアントの番号から作る、名前の語 -/
def word (t : Ty) (pick : Nat) : String := Gen.Drop.tag t ++ (if pick == 0 then "" else s!"_{pick}")

/-- リテラルを返す関数 `T make_T(int n)` -/
def maker (t : Ty) (pick : Nat) : Fn := { name := s!"make_{word t pick}", params := [("n", none)], kind := .own t, body := [.retOwn (.literal t pick (.var "n"))] }

/-- ローカル変数に作った値を、`move` で返す関数 `T moved_T(int n)` -/
def mover (t : Ty) (pick : Nat) : Fn :=
  { name := s!"moved_{word t pick}", params := [("n", none)], kind := .own t, body := [.bind "v" t (.literal t pick (.var "n")), .retOwn (.take ⟨"v", []⟩)] }

/-- 値を受け取って、破棄する関数 `void sink_T(T v)` -/
def sinker (t : Ty) : Fn := { name := s!"sink_{word t 0}", params := [("v", some t)], body := [.say "sink"] }

/-- 値を受け取って、`move` で返す関数 `T pass_T(T v)` -/
def passer (t : Ty) : Fn := { name := s!"pass_{word t 0}", params := [("v", some t)], kind := .own t, body := [.say "pass", .retOwn (.take ⟨"v", []⟩)] }

/-- 全ての型の、値を作る関数と、受け取る関数 -/
def library : List Fn :=
  let ts := subjects.map (·.2)
  (ts.map fun (t, pick) => maker t pick) ++ (ts.map fun (t, pick) => mover t pick) ++ (ts.map fun (t, _) => sinker t) ++ (ts.map fun (t, _) => passer t)

/-- `make_T(n)` -/
def made (t : Ty) (pick : Nat) (n : Num) : Make := .call (maker t pick).name [.num n]

/-- 変数の全体の `move` -/
def moved (x : String) : Make := .take ⟨x, []⟩

/-- 変数の場所 -/
def at' (x : String) (path : Path := []) : Place := ⟨x, path⟩

-- 値の中の番号は、続く数で、全て違う
#guard subjects.all fun (_, t, pick) => let v := (t.fill pick 1).1; (v.ends.map fun l => (l.toList.filter Char.isDigit)).filter (!·.isEmpty) |> fun ns => ns.eraseDups.length == ns.length

end CmVerify.Gen.Drop.Types
