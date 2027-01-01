import CmVerify.Attr
import CmVerify.Witness

/-!
# 具象の型からインターフェースへの変換の意味論

インターフェースを実装した構造体の値やそのポインタを、インターフェースの型が期待される場所へ書いたときにできるインターフェース値が、どの記憶域を指すかと、インターフェース値を通した変更がどの値に届くかを書く。
記憶域は、番号つきのセル（具象の値を1つずつ持つ）の並びで表し、インターフェース値は、`data` が指すセルの番号と、メソッドの表 `vtable` の組で表す。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.18節「インターフェース値のコピーと変換」
  - 「インターフェース値は、ペイロードを指す`data`とメソッド表`vtable`の組である。」
  - 「値からのupcast（`I i = s;`）は、ペイロードを複製してから包む（`i`経由の変更は元の具象値`s`へ反映されない）」
  - 「ポインタからのupcast（`I* p = &s;`）は、元の記憶域を指す（`p`経由の変更は`s`へ反映される）」
  - 「インターフェース値のコピー（変数への代入・引数・戻り値・構造体フィールドと固定長配列への格納）は`data`を共有する（コピー先のメソッド呼び出しによる変更は、コピー元からも見える）」
  - 「インターフェースへの変換は`as`でも明示できる（`s as I`・`&s as I*`）。」と、コードの例の注釈「値からのupcast: cの複製を包む（c as Counter も同じ）」
  - コードの例は、`C c = {n: 0}; Counter k = c; Counter k2 = k; k2.inc();` の後の `k.get()`、`k2.get()`、`c.n` を `1 1 0` とし、続く `Counter* p = &c; p->inc();` の後の `c.n` を `1` としている
- `docs/tutorials/ja/types/interfaces.md` の「インターフェース値」
  - 「インターフェースを実装した構造体の値は、インターフェース型の変数へ代入できます（構造体へのポインタは、インターフェースへのポインタへ代入できます）。」
  - 「インターフェース型を通したメソッド呼び出しは、実行時に元の構造体の実装へ振り分けられます（動的ディスパッチ）。」
  - 「構造体の値からの変換は、値を複製してから包みます。インターフェース値を通した変更は、元の変数へ反映されません。」
  - 「インターフェース値のコピー（`Counter b = a;`）は、内部のデータを共有します。どちらを通した変更も、両方から見えます。」
  - コードの例は、`Tally t = Tally{n: 0}; Counter a = t; Counter b = a; a.inc(); b.inc();` の後の `a.get()`、`b.get()`、`t.n` を `2 2 0` とし、続く `Counter* p = &t; (*p).inc();` の後の `t.n` を `1`、その後の `Counter c = t as Counter;` の `c.get()` を `1` としている
  - コードの例の注釈は、`t as Counter` を「asによる明示的な変換（暗黙の変換と同じ結果）」と書いている
- `docs/tutorials/ja/compiler/native/uefi.md` の「インターフェース値の寿命（v0.18.0）」
  - 「複製は元の値と独立しているので、変換後に元の変数を変更しても、インターフェース値からは見えません（ホストと同じです）。」
  - コードの例は、グローバル変数の宣言の初期化子（`Shape g_shape = Sq{s: 1};`）、その中の構造体リテラルのフィールド（`Console{dev: Sq{s: 1}}`）、`return` の式（`return q;`）、メソッドの実引数（`local.attach(q);`）に、変換を書いている
- `docs/tutorials/ja/advanced/slices.md` の「スライス専用メソッド」
  - 「インターフェース値の要素は、具象値をインターフェース型へ変換する時点で具象値が複製されるため、具象型の変数を `push` した後にその変数を変更しても格納済みの要素は変わりません（インターフェース型の変数を `push` した場合は、その変数と格納済みの要素が同じ具象値を共有します）。」

次の文書は、実装の構成を説明する文書であり、仕様書とチュートリアルが例を書いていない場所でも変換が起こると読む支えにした（規則の根拠は、上の文書である）。

- `docs/architecture/interface/dynamic-dispatch.md` の「fat pointerの構築（coercion）」と「落とし穴とケア」
  - 「この機構の正しさは「具象型の値がインターフェイス型のスロットへ入る全経路でfat pointer構築（coercion）が行われる」ことに懸かっており」
  - 「構築が必要な経路は代入・引数渡し・集約格納の全てに及ぶ。」
  - 「coercionの要否は「代入先の静的型がインターフェイス型か」で判定するのが不変条件であり」

規則は次のとおりである。

1. 値からの変換は、変換元の値を新しいセルへ複製し、そのセルを指すインターフェース値を作る（変換元のセルと、新しいセルは、変換の後は互いに独立である）
2. ポインタからの変換は、変換元のセルそのものを指す（新しいセルを作らない）
3. インターフェース値のコピーは、`data` と `vtable` をそのまま写す（コピー元と同じセルを指す）
4. インターフェース値を通したメソッドの呼び出しは、`vtable` が表す型の実装を呼び、その実装による変更は、`data` が指すセルに届く
5. `vtable` は、変換元の型と、変換先のインターフェースの組で決まり、変換の後は変わらない

仕様に明記が無く、次のように決めた（人が確認する点）。

- 変換元の式
  - 10.18節の例は、ローカル変数の名前（`s`、`&s`）だけである
  - 「値からのupcast」は、変換元の式の形を分けていないので、フィールド、配列の要素、ポインタのデリファレンス、関数の戻り値、構造体リテラルのどれでも、その式の値を複製するとした
  - 「ポインタからのupcast」は、ポインタの作り方を分けていないので、`&s` のほか、フィールドや要素のアドレス、ポインタの変数のどれでも、そのポインタが指す記憶域を指すとした
  - メソッドの中の `self` そのものを変換元にする形（`I k = self;`）は、扱わない（チュートリアルは `self` を構造体へのポインタと説明していて、値からの変換の規則を当てはめてよいかが決まらない。`self` のフィールドを変換元にする形は扱う）
  - 型の名前を書かない構造体リテラル（`I k = {n: 41};`）は、扱わない（インターフェースの型からは、リテラルの構造体の型が決まらない。型の名前を書いたリテラルは扱う）
- 変換が起こる場所
  - 10.18節と `interfaces.md` が例を書いているのは、宣言の初期化（`I i = s;`、`I* p = &s;`）と `as` だけである
  - `interfaces.md` の「インターフェース型の変数へ代入できます」は、宣言の初期化と代入の両方を含むと読んだ
  - `uefi.md` のコードの例は、グローバル変数の宣言の初期化子、構造体リテラルのフィールド、`return` の式、メソッドの実引数に、変換を書いている
  - 10.18節のコピーの文は、変数への代入、引数、戻り値、構造体のフィールド、固定長配列への格納を挙げ、ヒープの無い出力先の制限の文は、`return`、グローバル変数と `static` 変数（宣言の初期化子を含む）、ポインタの先への格納、引数、メソッドとコンストラクタ、インターフェースや関数ポインタを通した呼び出し、構造体と配列と列挙型の中の値を挙げている
  - 構成の文書は、具象の型の値がインターフェースの型の場所へ入る全ての経路で変換を行うことと、変換の要否を宛先の型で決めることを、実装が守る条件として書いている
  - これらから、インターフェースの型が期待される場所へ具象の値を書いて、コンパイラが受理したときの結果は、どの場所でも規則1（ポインタは規則2）と同じとした
  - 受理されたのに変換されない結果（具象の値のバイトが、`data` と `vtable` の組として読まれる）を正しいとする読み方は、どの文書からも出てこない
  - 仕様書とチュートリアルが例を書いている場所だけを、定められた場所とする、と狭く読む場合は、それ以外の場所の結果は、仕様書とチュートリアルからは決まらない
- 既にあるインターフェース値の変数への代入（`k = s;`）
  - 代入のたびに、新しい複製を作るとした（前の複製は、それを指す他のインターフェース値から、そのまま読める）
- 同じ値から2回変換した2つのインターフェース値
  - 変換のたびに複製を作るので、互いに独立であるとした
- 値からの変換で複製する範囲
  - 「ペイロードを複製してから包む」は、構造体の値のコピー（代入や値渡し）と同じ範囲を複製すると読んだ（整数、配列、`string` のフィールドは、どれも値として複製される）
  - ポインタやスライスのフィールドが指す先を複製するかどうかは、定めた文が無いので、扱わない（検査の構造体は、ポインタとスライスのフィールドを持たない）
- 同じインターフェースへの `as`（`k as I`）
  - 10.18節は「受理する」と書くだけで、結果が複製か共有かを定めていないので、この定義には入れない（検査では、変換の直後に読める値だけを確かめる）
- 境界を持つ型パラメータの値からの変換（`<T: I>` の本体の `t as I`）
  - 10.18節は `as` の形だけを例に挙げているので、`as` の形だけを扱い、結果は規則1と同じとした（`t` は、型引数に決まった具象の型の値である）
- デストラクタ、ヒープの無い出力先の制限、インターフェース値の比較は、この定義では扱わない
-/

namespace CmVerify.Spec.Upcast

/-- メソッドの表（規則5。どの具象の型の、どのインターフェースへの実装かで決まる） -/
structure Table where
  /-- 具象の型の名前 -/
  type : String
  /-- インターフェースの名前 -/
  iface : String
  deriving Repr, BEq, DecidableEq, Inhabited

/-- インターフェース値（`data` と `vtable` の組。インターフェースへのポインタも、同じ組で表す） -/
structure Value where
  /-- ペイロードを持つセルの番号 -/
  data : Nat
  /-- メソッドの表 -/
  vtable : Table
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 記憶域と、インターフェース値の並び（番号は、どちらも並びの中の位置） -/
structure State (α : Type) where
  /-- セル（具象の値を1つずつ持つ） -/
  cells : List α := []
  /-- インターフェース値 -/
  values : List Value := []
  deriving Repr, Inhabited

/-- セルの値を書き換える（番号がセルの並びの外なら、何も変えない） -/
@[cm_spec] def update (cells : List α) (cell : Nat) (f : α → α) : List α :=
  match cells[cell]? with
  | some v => cells.set cell (f v)
  | none => cells

/-- 具象の変数の宣言（新しいセルを足す） -/
@[cm_spec] def declare (s : State α) (v : α) : State α := { s with cells := s.cells ++ [v] }

/-- 値からの変換（規則1。変換元のセルの値を新しいセルへ複製し、そのセルを指すインターフェース値を足す） -/
@[cm_spec] def upcastValue (s : State α) (cell : Nat) (t : Table) : State α :=
  match s.cells[cell]? with
  | some v => { cells := s.cells ++ [v], values := s.values ++ [{ data := s.cells.length, vtable := t }] }
  | none => s

/-- ポインタからの変換（規則2。変換元のセルを指すインターフェース値を足す） -/
@[cm_spec] def upcastPointer (s : State α) (cell : Nat) (t : Table) : State α :=
  { s with values := s.values ++ [{ data := cell, vtable := t }] }

/-- インターフェース値のコピー（規則3。同じ `data` と `vtable` を持つインターフェース値を足す） -/
@[cm_spec] def copy (s : State α) (value : Nat) : State α :=
  match s.values[value]? with
  | some v => { s with values := s.values ++ [v] }
  | none => s

/-- 既にあるインターフェース値への、値から変換した値の代入（`k = s;`。新しい複製を指すようになる） -/
@[cm_spec] def assignValue (s : State α) (dst cell : Nat) (t : Table) : State α :=
  match s.cells[cell]? with
  | some v => { cells := s.cells ++ [v], values := s.values.set dst { data := s.cells.length, vtable := t } }
  | none => s

/-- 既にあるインターフェースへのポインタへの、ポインタから変換した値の代入（`p = &s;`） -/
@[cm_spec] def assignPointer (s : State α) (dst cell : Nat) (t : Table) : State α :=
  { s with values := s.values.set dst { data := cell, vtable := t } }

/-- 既にあるインターフェース値への、別のインターフェース値の代入（`k = k2;`。規則3） -/
@[cm_spec] def assignCopy (s : State α) (dst src : Nat) : State α :=
  match s.values[src]? with
  | some v => { s with values := s.values.set dst v }
  | none => s

/-- インターフェース値を通したメソッドの呼び出しによる変更（規則4。`data` が指すセルを書き換える） -/
@[cm_spec] def call (s : State α) (value : Nat) (f : α → α) : State α :=
  match s.values[value]? with
  | some v => { s with cells := update s.cells v.data f }
  | none => s

/-- 具象の変数への、直接の変更 -/
@[cm_spec] def write (s : State α) (cell : Nat) (f : α → α) : State α :=
  { s with cells := update s.cells cell f }

/-- インターフェース値を通して読める具象の値（規則4） -/
@[cm_spec] def view (s : State α) (value : Nat) : Option α :=
  match s.values[value]? with
  | some v => s.cells[v.data]?
  | none => none

/-- インターフェース値を通した呼び出しが使うメソッドの表（規則4と規則5） -/
@[cm_spec] def tableOf (s : State α) (value : Nat) : Option Table := (s.values[value]?).map (·.vtable)

/-- 記憶域とインターフェース値を変える操作 -/
inductive Step (α : Type) where
  /-- 具象の変数の宣言 -/
  | declare (v : α)
  /-- 値からの変換（`I i = s;`、`s as I`） -/
  | upcastValue (cell : Nat) (t : Table)
  /-- ポインタからの変換（`I* p = &s;`、`&s as I*`） -/
  | upcastPointer (cell : Nat) (t : Table)
  /-- インターフェース値のコピー（`I k2 = k;`） -/
  | copy (value : Nat)
  /-- 値から変換した値の代入（`k = s;`） -/
  | assignValue (dst cell : Nat) (t : Table)
  /-- ポインタから変換した値の代入（`p = &s;`） -/
  | assignPointer (dst cell : Nat) (t : Table)
  /-- インターフェース値の代入（`k = k2;`） -/
  | assignCopy (dst src : Nat)
  /-- インターフェース値を通したメソッドの呼び出しによる変更 -/
  | call (value : Nat) (f : α → α)
  /-- 具象の変数への、直接の変更 -/
  | write (cell : Nat) (f : α → α)

/-- 操作を1つ行った後の状態 -/
@[cm_spec] def step (s : State α) : Step α → State α
  | .declare v => declare s v
  | .upcastValue cell t => upcastValue s cell t
  | .upcastPointer cell t => upcastPointer s cell t
  | .copy value => copy s value
  | .assignValue dst cell t => assignValue s dst cell t
  | .assignPointer dst cell t => assignPointer s dst cell t
  | .assignCopy dst src => assignCopy s dst src
  | .call value f => call s value f
  | .write cell f => write s cell f

/-- 操作を順に行った後の状態 -/
@[cm_spec] def exec (s : State α) (steps : List (Step α)) : State α := steps.foldl step s

/-- 操作を順に行った後の、全てのセルの値（最初のセルは、宣言した順の具象の変数である） -/
@[cm_spec] def run (cells : List α) (steps : List (Step α)) : List α := (exec { cells } steps).cells

/-- 書き換えは、セルの数を変えない -/
theorem length_update (cells : List α) (cell : Nat) (f : α → α) : (update cells cell f).length = cells.length := by
  unfold update
  split <;> simp

/-- 書き換えたセルからは、書き換えた後の値が読める -/
theorem getElem?_update_same (cells : List α) (cell : Nat) (f : α → α) :
    (update cells cell f)[cell]? = (cells[cell]?).map f := by
  unfold update
  split
  · next v h =>
    obtain ⟨hlt, hv⟩ := List.getElem?_eq_some_iff.mp h
    simp [hlt, hv]
  · next h => simp [h]

/-- 書き換えは、他のセルを変えない -/
theorem getElem?_update_other (cells : List α) (cell other : Nat) (f : α → α) (h : cell ≠ other) :
    (update cells cell f)[other]? = cells[other]? := by
  unfold update
  split
  · simp [h]
  · rfl

witness getElem?_update_other [1, 2] 0 1 (· + 1) (by decide)

/-- 値からの変換でできたインターフェース値を通して、変換元と同じ値が読める -/
theorem view_upcastValue (s : State α) (cell : Nat) (t : Table) (v : α) (h : s.cells[cell]? = some v) :
    view (upcastValue s cell t) s.values.length = some v := by
  simp [view, upcastValue, h]

witness view_upcastValue ⟨[5], []⟩ 0 ⟨"T", "I"⟩ 5 rfl

/-- 値からの変換は、新しいセルを1つ作る -/
theorem length_upcastValue (s : State α) (cell : Nat) (t : Table) (v : α) (h : s.cells[cell]? = some v) :
    (upcastValue s cell t).cells.length = s.cells.length + 1 := by
  simp [upcastValue, h]

witness length_upcastValue ⟨[5], []⟩ 0 ⟨"T", "I"⟩ 5 rfl

/-- 値からの変換でできたインターフェース値を通した変更は、変換元のセルに届かない（規則1） -/
theorem call_upcastValue_keeps_source (s : State α) (cell : Nat) (t : Table) (f : α → α) (v : α)
    (h : s.cells[cell]? = some v) :
    (call (upcastValue s cell t) s.values.length f).cells[cell]? = some v := by
  have hlt : cell < s.cells.length := (List.getElem?_eq_some_iff.mp h).1
  have hne : s.cells.length ≠ cell := Nat.ne_of_gt hlt
  simp [call, upcastValue, h, getElem?_update_other _ _ _ _ hne, List.getElem?_append_left hlt]

witness call_upcastValue_keeps_source ⟨[5], []⟩ 0 ⟨"T", "I"⟩ (· + 1) 5 rfl

/-- 値からの変換でできたインターフェース値を通した変更は、そのインターフェース値から読める -/
theorem view_call_upcastValue (s : State α) (cell : Nat) (t : Table) (f : α → α) (v : α)
    (h : s.cells[cell]? = some v) :
    view (call (upcastValue s cell t) s.values.length f) s.values.length = some (f v) := by
  simp [view, call, upcastValue, h, getElem?_update_same]

witness view_call_upcastValue ⟨[5], []⟩ 0 ⟨"T", "I"⟩ (· + 1) 5 rfl

/-- 値からの変換の後で変換元を書き換えても、インターフェース値を通して読める値は変わらない（規則1） -/
theorem view_write_upcastValue (s : State α) (cell : Nat) (t : Table) (f : α → α) (v : α)
    (h : s.cells[cell]? = some v) :
    view (write (upcastValue s cell t) cell f) s.values.length = some v := by
  have hlt : cell < s.cells.length := (List.getElem?_eq_some_iff.mp h).1
  have hne : cell ≠ s.cells.length := Nat.ne_of_lt hlt
  simp [view, write, upcastValue, h, getElem?_update_other _ _ _ _ hne]

witness view_write_upcastValue ⟨[5], []⟩ 0 ⟨"T", "I"⟩ (· + 1) 5 rfl

/-- ポインタからの変換は、セルを増やさない（規則2） -/
theorem cells_upcastPointer (s : State α) (cell : Nat) (t : Table) : (upcastPointer s cell t).cells = s.cells := rfl

/-- ポインタからの変換でできたインターフェース値を通して、変換元のセルの値が読める -/
theorem view_upcastPointer (s : State α) (cell : Nat) (t : Table) :
    view (upcastPointer s cell t) s.values.length = s.cells[cell]? := by
  simp [view, upcastPointer]

/-- ポインタからの変換でできたインターフェース値を通した変更は、変換元のセルに届く（規則2） -/
theorem call_upcastPointer_reaches_source (s : State α) (cell : Nat) (t : Table) (f : α → α) :
    (call (upcastPointer s cell t) s.values.length f).cells[cell]? = (s.cells[cell]?).map f := by
  simp [call, upcastPointer, getElem?_update_same]

/-- ポインタからの変換の後で変換元を書き換えると、インターフェース値を通して、書き換えた後の値が読める（規則2） -/
theorem view_write_upcastPointer (s : State α) (cell : Nat) (t : Table) (f : α → α) :
    view (write (upcastPointer s cell t) cell f) s.values.length = (s.cells[cell]?).map f := by
  simp [view, write, upcastPointer, getElem?_update_same]

/-- コピーしたインターフェース値は、コピー元と同じ `data` と `vtable` を持つ（規則3） -/
theorem getElem?_copy (s : State α) (value : Nat) (v : Value) (h : s.values[value]? = some v) :
    (copy s value).values[s.values.length]? = some v := by
  simp [copy, h]

witness getElem?_copy (α := Nat) ⟨[5], [⟨0, ⟨"T", "I"⟩⟩]⟩ 0 ⟨0, ⟨"T", "I"⟩⟩ rfl

/-- コピーしたインターフェース値を通した変更は、コピー元を通した変更と同じ結果になる（規則3） -/
theorem call_copy (s : State α) (value : Nat) (f : α → α) (v : Value) (h : s.values[value]? = some v) :
    call (copy s value) s.values.length f = call (copy s value) value f := by
  have hlt : value < s.values.length := (List.getElem?_eq_some_iff.mp h).1
  simp [call, copy, h, List.getElem?_append_left hlt]

witness call_copy ⟨[5], [⟨0, ⟨"T", "I"⟩⟩]⟩ 0 (· + 1) ⟨0, ⟨"T", "I"⟩⟩ rfl

/-- コピーは、セルを増やさない（規則3） -/
theorem cells_copy (s : State α) (value : Nat) : (copy s value).cells = s.cells := by
  unfold copy
  split <;> rfl

/-- メソッドの表は、値からの変換で決まる（規則5） -/
theorem tableOf_upcastValue (s : State α) (cell : Nat) (t : Table) (v : α) (h : s.cells[cell]? = some v) :
    tableOf (upcastValue s cell t) s.values.length = some t := by
  simp [tableOf, upcastValue, h]

witness tableOf_upcastValue ⟨[5], []⟩ 0 ⟨"T", "I"⟩ 5 rfl

/-- メソッドの表は、ポインタからの変換で決まる（規則5） -/
theorem tableOf_upcastPointer (s : State α) (cell : Nat) (t : Table) :
    tableOf (upcastPointer s cell t) s.values.length = some t := by
  simp [tableOf, upcastPointer]

/-- メソッドの呼び出しと、具象の変数の書き換えは、メソッドの表を変えない（規則5） -/
theorem values_call (s : State α) (value : Nat) (f : α → α) : (call s value f).values = s.values := by
  unfold call
  split <;> rfl

/-- 具象の変数の書き換えは、インターフェース値を変えない -/
theorem values_write (s : State α) (cell : Nat) (f : α → α) : (write s cell f).values = s.values := rfl

end CmVerify.Spec.Upcast
