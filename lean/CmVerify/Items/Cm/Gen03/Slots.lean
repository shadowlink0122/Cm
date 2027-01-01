import CmVerify.Items.Cm.Gen03.Enums

/-!
# CM-GEN-03 の、enumのフィールドを直接使う検査

ジェネリック構造体の、`Option<U>`、`Result<U, string>`、利用者が定義した `Maybe<U>`、型パラメータを使わない `Option<int>` のフィールド `v` を、変数へ写さずに使う（`s.v.is_some()`、`match (s.v)`、`s.v?` など）。

検査の名前は `slot_<場所>_<使い方>_<フィールドの型>_<型引数>` である。

- 場所
  - `self`: メソッドの中の `self.v`
  - `open`: ジェネリック関数の仮引数の `s.v`
  - `plain`: ジェネリックでない関数の仮引数の `s.v`
  - `arrow`: ポインタの先の `s->v`
  - `item`: 固定長配列の要素の `s[1].v`
- 使い方
  - `ask`、`take`、`other`、`expect`: 組み込みのメソッド（`is_some` と `is_none`、`unwrap`、`unwrap_or`、`expect`）
  - `branch`、`choose`: 文と式の `match`
  - `leave`: `?`
  - `equal`、`whole`: 値の無いバリアントの名前との比較、写した値との比較（左右を入れ替えた `==` と `!=`）
  - `copy`、`pass`、`give`、`pick`、`hand`、`push`: 変数への複製、実引数、戻り値、三項演算子の枝、別の構造体のフィールドへの代入、スライスへの追加
  - `fill`、`clear`: 値のあるバリアントと無いバリアントの代入

フィールドを使った後に、先に宣言した変数 `x` と `y` も出力するので、一時変数からはみ出した書き込みが分かる。
-/

namespace CmVerify.Items.Cm.Gen03

open CmVerify.Gen
open CmVerify.Gen.Generic

/-- フィールドの型 -/
structure Slot where
  tag : String
  /-- 構造体の宣言に書く型（型パラメータは `U`） -/
  ty : String
  /-- 型引数を当てはめた型と、取り出す値の型 -/
  whole : Kind → Kind
  part : Kind → Kind := id
  /-- 値のあるバリアントの名前、値の無いバリアントを作る式とその表記、値の無いほうの枝の書き方 -/
  full : String
  empty : String
  gone : String
  rest : String
  /-- 判別するメソッド（利用者が定義したenumには無い） -/
  asks : Option (String × String) := none

/-- 値の無いバリアントが、名前だけで書けるかどうか（`Result` は、どちらのバリアントも値を持つ） -/
def Slot.bare (s : Slot) : Bool := s.empty == s.rest

def slots : List Slot := [
  { tag := "option", ty := "Option<U>", whole := option, full := "Option::Some", empty := "Option::None", gone := "none", rest := "Option::None", asks := some ("is_some", "is_none") },
  { tag := "result", ty := "Result<U, string>", whole := (result · text), full := "Result::Ok", empty := "Result::Err(\"bad\")", gone := "err([bad])", rest := "Result::Err(e)", asks := some ("is_ok", "is_err") },
  { tag := "maybe", ty := "Maybe<U>", whole := maybe, full := "Maybe::Just", empty := "Maybe::Nothing", gone := "nothing", rest := "Maybe::Nothing" },
  { tag := "fixed", ty := "Option<int>", whole := fun _ => option int, part := fun _ => int, full := "Option::Some", empty := "Option::None", gone := "none", rest := "Option::None", asks := some ("is_some", "is_none") } ]

/-- 構造体の名前と宣言 -/
def Slot.holder (s : Slot) : String := "Keep_" ++ s.tag
def Slot.decl (s : Slot) : String := s!"struct {s.holder}<U> \{ tiny head; {s.ty} v; long tail; }"

/-- 値の番号が、値のあるバリアントを表すかどうか（`enumKind` の決め方と同じ） -/
def isFull (n : Nat) : Bool := n % 4 != 3

/-- 使う場所 -/
inductive Spot | self | open | plain | arrow | item
  deriving BEq

def Spot.tag : Spot → String
  | .self => "self" | .open => "open" | .plain => "plain" | .arrow => "arrow" | .item => "item"

/-- フィールドの式 -/
def Spot.place : Spot → String
  | .self => "self.v" | .open | .plain => "s.v" | .arrow => "s->v" | .item => "s[1].v"

/-- 型パラメータのまま書く場所かどうか -/
def Spot.generic : Spot → Bool
  | .self | .open => true
  | _ => false

/-- 代入が、呼び出した側の構造体に届くかどうか -/
def Spot.reaches : Spot → Bool
  | .self | .arrow => true
  | _ => false

/-- 使い方 -/
inductive Use | ask | take | other | expect | branch | choose | leave | equal | whole | copy | pass | give | pick | hand | push | fill | clear
  deriving BEq

def Use.tag : Use → String
  | .ask => "ask" | .take => "take" | .other => "other" | .expect => "expect" | .branch => "branch" | .choose => "choose"
  | .leave => "leave" | .equal => "equal" | .whole => "whole" | .copy => "copy" | .pass => "pass" | .give => "give" | .pick => "pick" | .hand => "hand" | .push => "push"
  | .fill => "fill" | .clear => "clear"

def ways : List Use := [.ask, .take, .other, .expect, .branch, .choose, .leave, .equal, .whole, .copy, .pass, .give, .pick, .hand, .push, .fill, .clear]

/-- 組み込みのメソッドか `?` を使うかどうか（`Option` と `Result` だけにある） -/
def Use.builtIn : Use → Bool
  | .ask | .take | .other | .expect | .leave => true
  | _ => false

/-- 値の無いバリアントで異常終了する使い方かどうか -/
def Use.stops : Use → Bool
  | .take | .expect => true
  | _ => false

/-- 結果の型 -/
inductive Shape | number | flag | part | whole

def Use.shape : Use → Shape
  | .ask => .number
  | .equal | .whole => .flag
  | .take | .other | .expect | .branch | .choose => .part
  | _ => .whole

/-- 結果の変数 `r` の宣言と、フィールドを使う文（`e` はフィールドの式、`part` と `whole` は型の書き方、`d` は代わりの値の変数、`through` は受け取った値を返す関数、`holder` は構造体の型） -/
def Use.code (u : Use) (s : Slot) (e part whole through holder : String) : List String × List String :=
  let (yes, no) := s.asks.getD ("", "")
  let value := [s!"{part} r = d;"]
  let sum := [s!"{whole} r = {s.empty};"]
  match u with
  | .ask => (["int r = 0;"], [s!"if ({e}.{yes}()) \{ r = r + 1; }", s!"if ({e}.{no}()) \{ r = r + 2; }"])
  | .take => (value, [s!"r = {e}.unwrap();"])
  | .other => (value, [s!"r = {e}.unwrap_or(d);"])
  | .expect => (value, [s!"r = {e}.expect(\"no value\");"])
  | .branch => (value, [s!"match ({e}) \{", s!"    {s.full}(p) => \{ r = p; }", s!"    {s.rest} => \{ y = 3; }", "}"])
  | .choose => (value, [s!"r = match ({e}) \{ {s.full}(p) => p, {s.rest} => d, };"])
  | .leave => ([s!"{part} p = d;"], [s!"p = {e}?;", s!"{whole} r = {s.full}(p);"])
  | .equal => (["bool r = false;"], [s!"r = {e} == {s.empty};"])
  | .whole => ([s!"{whole} t = {e};", "bool r = false;"], [s!"r = {e} == t && t == {e} && !({e} != t) && !(t != {e});"])
  | .copy => (sum, [s!"r = {e};"])
  | .pass => (sum, [s!"r = {through}({e});"])
  | .give => (sum, [])
  | .pick => (sum, [s!"r = one > two ? r : {e};"])
  | .hand => (s!"{holder} t;" :: sum, [s!"t.v = {e};", "r = t.v;"])
  | .push => (sum, [s!"{whole}[] xs = [];", s!"xs.push({e});", "r = xs[0];"])
  | .fill => (sum, [s!"{e} = {s.full}(d);", s!"r = {e};"])
  | .clear => ([s!"{whole} r = {s.full}(d);"], [s!"{e} = {s.empty};", s!"r = {e};"])

/-- 番号 `n` の値を持つフィールドを、代わりの値の番号を `d` として使ったときの、変数 `y` の値（`?` で戻るときは `none`）、結果の表記、使った後のフィールドの表記 -/
def Use.result (u : Use) (s : Slot) (k : Kind) (n d : Nat) : Option Nat × String × String :=
  let part := (s.part k).shown
  let whole := (s.whole k).shown
  match u with
  | .ask => (some 2, if isFull n then "1" else "2", whole n)
  | .take | .expect => (some 2, part n, whole n)
  | .other | .choose => (some 2, part (if isFull n then n else d), whole n)
  | .branch => (some (if isFull n then 2 else 3), part (if isFull n then n else d), whole n)
  | .leave => (if isFull n then some 2 else none, whole n, whole n)
  | .equal => (some 2, toString (!isFull n), whole n)
  | .whole => (some 2, "true", whole n)
  | .fill => (some 2, whole d, whole d)
  | .clear => (some 2, s.gone, s.gone)
  | .copy | .pass | .give | .pick | .hand | .push => (some 2, whole n, whole n)

/--
スタックを `0` でない値で埋めて、`n` を返す関数。

今の `cm` は、フィールドと変数を比べるとき、値の外にある、初期化していない4バイトまで比べる。
呼び出しの前に埋めておかないと、そこに残っていた値が `0` のときだけ、正しく動いたように見える。
-/
def stain : String :=
  fn "int stain(int n)" (["int[48] marks;"] ++ (List.range 48).map (fun i => s!"marks[{i}] = n + {i + 1};") ++ ["return marks[n & 31] - (n & 31) - 1;"])

/-- フィールドを使う関数かメソッドの宣言（先に置く補助の関数を含む）と、変数 `v` の構造体を渡す呼び出しの式 -/
def slotFunction (p : Spot) (u : Use) (s : Slot) (k : Kind) : List String × (String → String) :=
  let written := fun (param actual : String) => if p.generic then param else actual
  let part := if s.tag == "fixed" then "int" else written "U" (s.part k).ty
  let whole := if s.tag == "fixed" then "Option<int>" else written s.ty (s.whole k).ty
  let result := match u.shape with | .number => "int" | .flag => "bool" | .part => part | .whole => whole
  let suffix := s.tag ++ (if p.generic then "" else "_" ++ k.tag)
  let holder := s!"{s.holder}<{written "U" k.ty}>"
  let through := "through_" ++ suffix
  let (start, code) := u.code s p.place part whole through holder
  -- `x` と `y` は、フィールドを使う文が作る一時変数の、すぐ隣に置かれる
  let body := start ++ ["int x = one;", "int y = two;"] ++ code ++ [say "{x} {y}", if u == .give then s!"return {p.place};" else "return r;"]
  let params := s!"{part} d, int one, int two"
  let name := s!"{u.tag}_{p.tag}_{suffix}"
  let helper := match u with
    | .pass => [fn s!"{if p.generic && s.tag != "fixed" then "<U> " else ""}{whole} {through}({whole} o)" ["return o;"]]
    | .whole => [stain]
    | _ => []
  let args := if u == .whole then "d, stain(1), 2" else "d, 1, 2"
  let with' := fun (decl : String) (call : String → String) => (helper ++ [decl], call)
  match p with
  | .self => with' (fn s!"impl<U> {holder}" [fn s!"{result} {name}({params})" body]) fun v => s!"{v}.{name}({args})"
  | .open => with' (fn s!"<U> {result} {name}({holder} s, {params})" body) fun v => s!"{name}({v}, {args})"
  | .plain => with' (fn s!"{result} {name}({holder} s, {params})" body) fun v => s!"{name}({v}, {args})"
  | .arrow => with' (fn s!"{result} {name}({holder}* s, {params})" body) fun v => s!"{name}(&{v}, {args})"
  | .item => with' (fn s!"{result} {name}({holder} given, {params})" ([s!"{holder}[3] s;", "s[1] = given;"] ++ body)) fun v => s!"{name}({v}, {args})"

/-- 値のあるフィールドと、値の無いフィールドを、順に使う -/
def slotCase (p : Spot) (u : Use) (s : Slot) (k : Kind) : ExecCase :=
  let (decls, call) := slotFunction p u s k
  let part := s.part k
  let whole := s.whole k
  let (ty, view) := match u.shape with | .number => ("int", hole) | .flag => ("bool", hole) | .part => (part.ty, part.view) | .whole => (whole.ty, whole.view)
  let one := fun (v : String) (n : Nat) =>
    let (y, result, after) := u.result s k n 9
    ([s!"{s.holder}<{k.ty}> {v};", s!"{v}.head = ((-7) as tiny);", s!"{v}.tail = 7000000000000000003;", s!"{v}.v = {whole.lit n};", s!"{ty} r{v} = {call v};", say (view s!"r{v}"),
        s!"{whole.ty} t{v} = {v}.v;", say (s!"\{{v}.head} " ++ whole.view s!"t{v}" ++ s!" \{{v}.tail}")],
      (match y with | some y => [s!"1 {y}"] | none => []) ++ [result, s!"-7 {if p.reaches then after else whole.shown n} 7000000000000000003"])
  let runs := one "a" 5 :: (if u.stops then [] else [one "b" 7])
  written s!"slot_{p.tag}_{u.tag}_{s.tag}_{k.tag}" (dedup (k.uses ++ part.uses ++ whole.uses ++ s.decl :: decls))
    (s!"{part.ty} d = {part.lit 9};" :: runs.flatMap (·.1)) (runs.flatMap (·.2))

/-- 検査に使う組（全ての場所と使い方は `int` で、ほかの型引数は、メソッドの中と、ジェネリックでない関数の中だけで確かめる） -/
def slotCases : List ExecCase :=
  let spots : List Spot := [.self, .open, .plain, .arrow, .item]
  let all := spots.flatMap fun p => ways.flatMap fun u => slots.map fun s => (p, u, s, int)
  let more := [Spot.self, .plain].flatMap fun p => ways.flatMap fun u => (slots.take 3).flatMap fun s => [text, tiny, double].map fun k => (p, u, s, k)
  (all ++ more).filterMap fun (p, u, s, k) =>
    -- 組み込みのメソッドの無い型、名前だけのバリアントの無い型、型パラメータのままの値の比較は、飛ばす
    if (u.builtIn && s.asks.isNone) || (u == .equal && !s.bare) || (u == .whole && p.generic) then none else some (slotCase p u s k)

end CmVerify.Items.Cm.Gen03
