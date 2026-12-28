import CmVerify.Attr
import CmVerify.Witness

/-!
# 関数の中の `static` 変数の意味論

関数を、「`static` 変数の今の値と実引数から、新しい値と結果を決めるもの」で表し、呼び出しの列を実行したときの、結果の並びを定める。
変数の置き場所（`Cell`）は、1つの宣言につき1つで、まだ初期化していない状態（`none`）から始まる。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/variables.md` の「static変数」
  - 「関数内で状態を保持する静的変数です。」と、`counter()` を3回呼ぶと `Count: 1`、`Count: 2`、`Count: 3` になる例
  - 「初回のみ初期化 - 初めて実行される時だけ初期化」
  - 「値が保持される - 関数を抜けても値が残る」
  - 「関数内スコープ - 関数の外からはアクセス不可」
- `docs/design/CANONICAL_SPEC.md` の10.6節
  - 「グローバル変数・`static`変数は従来どおりゼロ初期化される」（初期化子の無い `static` 変数の、最初の値）
- `docs/design/CANONICAL_SPEC.md` の10.14節
  - 「互いに見えない兄弟のスコープでの同名の宣言と、入れ子のスコープを抜けた後の同名の宣言は、別の変数として受理する」
- `docs/design/CANONICAL_SPEC.md` の10.5節
  - 「代入は、右辺を評価した後・書き込みの前に、代入先の旧値を破棄する」（`docs/tutorials/ja/types/ownership.md` の「代入による旧値の破棄」は、対象を「変数、フィールド、固定長配列の要素」と書いている）
- `docs/releases/v0.18.0.md` の「move初期化とグローバル変数・static変数の初期化で、宣言型への暗黙変換が欠落する」
  - 「static変数のmove初期化（`static int total = move x;`）が呼び出しのたびに初期化元の値へ戻る不具合も解消した。」（定数でない初期化子も、2回目の呼び出しからは評価しない）

規則は次のとおりである。

1. 宣言を初めて実行するときに、初期化子を評価して、変数へ入れる（宣言を通らない呼び出しでは、初期化しない）
2. 2回目からは、宣言を実行しても初期化子を評価せず、変数は、前に入れた値のままである
3. 関数を抜けても、変数の値は残り、次の呼び出しは、その値から始まる
4. 変数は、宣言ごとに1つである（別の関数の変数と、同じ関数の別の宣言の変数は、名前が同じでも、互いに影響しない）
5. デストラクタを持つ値を `static` 変数へ代入すると、代入した場所の前の値が、1回だけ破棄される
-/

namespace CmVerify.Spec.Static

/-- 実引数を決めたときの、関数の1回の呼び出しの動き（`σ` は `static` 変数の値、`β` は呼び出しの結果） -/
inductive Body (σ β : Type) where
  /-- `static` 変数の宣言を通らずに戻る -/
  | skip (out : β)
  /-- 宣言を通る。`init` は、この呼び出しで初期化子を評価したときの値、`use` は、宣言の後の本体（変数の値から、戻るときの変数の値と、結果を決める） -/
  | decl (init : σ) (use : σ → σ × β)

/-- 関数（`α` は実引数） -/
abbrev Fn (σ α β : Type) := α → Body σ β

/-- `static` 変数の置き場所（まだ初期化していなければ `none`） -/
abbrev Cell (σ : Type) := Option σ

/-- 関数を1回呼び出した後の置き場所と、呼び出しの結果（規則1から規則3） -/
@[cm_spec] def call (f : Fn σ α β) (cell : Cell σ) (a : α) : Cell σ × β :=
  match f a with
  | .skip out => (cell, out)
  | .decl init use =>
    let (s, out) := use (cell.getD init)
    (some s, out)

/-- 置き場所の状態 `cell` から、関数を順に呼び出したときの、結果の並び -/
@[cm_spec] def runFrom (f : Fn σ α β) (cell : Cell σ) : List α → List β
  | [] => []
  | a :: rest =>
    let (next, out) := call f cell a
    out :: runFrom f next rest

/-- プログラムの初めから、関数を順に呼び出したときの、結果の並び -/
@[cm_spec] def run (f : Fn σ α β) (args : List α) : List β := runFrom f none args

/-- 呼び出しの列の中で、初期化子が評価される回数（宣言を通る呼び出しがあれば1回、無ければ0回） -/
@[cm_spec] def inits (f : Fn σ α β) (args : List α) : Nat :=
  if args.any fun a => match f a with
    | .skip _ => false
    | .decl _ _ => true
  then 1 else 0

/-- 幾つかの宣言の置き場所（宣言の番号ごとに1つ） -/
abbrev Cells (σ : Type) := Nat → Cell σ

/-- 番号 `i` の置き場所だけを置き換える -/
@[cm_spec] def Cells.put (cells : Cells σ) (i : Nat) (cell : Cell σ) : Cells σ := fun j => if j = i then cell else cells j

/-- 置き場所の状態 `cells` から、幾つかの関数（番号で指す）を順に呼び出したときの、結果の並び（規則4） -/
@[cm_spec] def runAllFrom (fs : Nat → Fn σ α β) (cells : Cells σ) : List (Nat × α) → List (Nat × β)
  | [] => []
  | (i, a) :: rest =>
    let (next, out) := call (fs i) (cells i) a
    (i, out) :: runAllFrom fs (cells.put i next) rest

/-- プログラムの初めから、幾つかの関数を順に呼び出したときの、結果の並び -/
@[cm_spec] def runAll (fs : Nat → Fn σ α β) (calls : List (Nat × α)) : List β := (runAllFrom fs (fun _ => none) calls).map (·.2)

/-- デストラクタを持つ値の代入（場所の値と、それまでに破棄した値の並びから、代入した後のものを決める。規則5） -/
@[cm_spec] def overwrite (s : σ × List σ) (v : σ) : σ × List σ := (v, s.2 ++ [s.1])

/-- 本体が、呼び出しのたびに宣言を通る関数（初期化子の値は、実引数によらない） -/
def always (init : σ) (use : σ → α → σ × β) : Fn σ α β := fun a => .decl init fun s => use s a

/-- 初期化した後の呼び出しは、初期化子の値によらない（規則2） -/
theorem call_ignores_init (use : σ → α → σ × β) (s i j : σ) (a : α) :
    call (always i use) (some s) a = call (always j use) (some s) a := rfl

/-- 宣言を通らない呼び出しは、置き場所を変えない（規則1） -/
theorem call_skip (f : Fn σ α β) (cell : Cell σ) (a : α) (out : β) (h : f a = .skip out) : call f cell a = (cell, out) := by
  simp [call, h]

witness call_skip (σ := Nat) (α := Nat) (β := Nat) (fun _ => .skip 1) none 0 1 rfl

/-- 呼び出しの間に、別の関数の呼び出しを幾つ挟んでも、番号 `i` の関数の結果の並びは、その関数だけを同じ順に呼んだときと同じである（規則4） -/
theorem runAllFrom_independent (fs : Nat → Fn σ α β) (i : Nat) (calls : List (Nat × α)) (cells : Cells σ) :
    ((runAllFrom fs cells calls).filter (·.1 == i)).map (·.2) =
      runFrom (fs i) (cells i) ((calls.filter (·.1 == i)).map (·.2)) := by
  induction calls generalizing cells with
  | nil => rfl
  | cons c rest ih =>
    obtain ⟨k, a⟩ := c
    by_cases h : k = i
    · subst h
      simp [runAllFrom, runFrom, ih, Cells.put]
    · have h' : ¬ i = k := fun e => h e.symm
      simp [runAllFrom, ih, Cells.put, h, h']

end CmVerify.Spec.Static
