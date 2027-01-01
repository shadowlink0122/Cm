import CmVerify.Witness

/-!
# 文字列リテラルの補間の意味論

ソースに書いたリテラルの中身を、そのまま出る文字と、プレースホルダの並びに分け、プレースホルダを値の文字列に置き換えた結果を定める。
値を文字列にする規則は `CmVerify/Spec/Format.lean` にある。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/string-interpolation.md`
  - 「中括弧のエスケープと補間の併用」: `{{` と `\{` は `{`、`}}` と `\}` は `}` になり、その内側にもプレースホルダを書ける（`{{{val}}}` は、`{` と値と `}` になる）
  - `\$` は `$` になり、`\${x}` は `${x}` という文字列になる
  - 「補間はすべての文字列リテラルで働きます」
  - 「raw文字列（バッククォート）と複数行」: raw文字列では、波括弧は常に文字で、補間は `${式}` だけであり、エスケープは区切りの文字だけである
  - 複数行のraw文字列は、リテラルを書き始めた行のインデントの幅を、2行目より後の行から取り除く
- `docs/tutorials/ja/advanced/strings.md` の「エスケープシーケンスとraw文字列」（制御文字、引用符、`\xHH`、`\uHHHH`、`\UHHHHHHHH`）

プレースホルダの終わりは、内側の波括弧の対を数えて決める。
-/

namespace CmVerify.Spec.Interp

/-- リテラルの中身の部分 -/
inductive Part where
  /-- そのまま出る文字 -/
  | char (c : Char)
  /-- プレースホルダ（波括弧の内側の文字の並び） -/
  | hole (content : List Char)
  deriving Repr, DecidableEq, Inhabited

/-- 16進の数字の並びの値 -/
def hexValue (ds : List Char) : Nat :=
  ds.foldl (fun a d => a * 16 + (if d.isDigit then d.toNat - 48 else if d.isUpper then d.toNat - 55 else d.toNat - 87)) 0

/-- `\` に続く文字の並びの、最初のエスケープが表す文字と、残り（`\x80` より大きいバイトは、1つでは文字にならないので扱わない） -/
def escape : List Char → Option (Char × List Char)
  | 'x' :: a :: b :: r => if hexValue [a, b] < 128 then some (Char.ofNat (hexValue [a, b]), r) else none
  | 'u' :: a :: b :: c :: d :: r => some (Char.ofNat (hexValue [a, b, c, d]), r)
  | 'U' :: a :: b :: c :: d :: e :: f :: g :: h :: r => some (Char.ofNat (hexValue [a, b, c, d, e, f, g, h]), r)
  | c :: r =>
    let table : List (Char × Nat) := [('n', 10), ('t', 9), ('r', 13), ('b', 8), ('f', 12), ('v', 11), ('a', 7), ('0', 0), ('\\', 92), ('"', 34), ('\'', 39), ('{', 123), ('}', 125), ('$', 36)]
    (table.lookup c).map fun n => (Char.ofNat n, r)
  | [] => none

/-- プレースホルダの内側と、閉じる波括弧の後ろ（`depth` は、内側で開いている波括弧の数） -/
def takeHole (depth : Nat) : List Char → Option (List Char × List Char)
  | [] => none
  | '}' :: r => match depth with
    | 0 => some ([], r)
    | d + 1 => (takeHole d r).map fun (h, t) => ('}' :: h, t)
  | c :: r => (takeHole (if c == '{' then depth + 1 else depth) r).map fun (h, t) => (c :: h, t)

/-- 通常のリテラルの中身を、部分に分ける（`fuel` は、文字の数） -/
def splitWith : Nat → List Char → Option (List Part)
  | _, [] => some []
  | 0, _ => none
  | n + 1, '{' :: '{' :: r => (splitWith n r).map (.char '{' :: ·)
  | n + 1, '}' :: '}' :: r => (splitWith n r).map (.char '}' :: ·)
  -- `\${x}` は、プレースホルダにならない
  | n + 1, '\\' :: '$' :: '{' :: r => (splitWith n r).map (.char '$' :: .char '{' :: ·)
  | n + 1, '\\' :: r => do let (c, t) ← escape r; let ps ← splitWith n t; pure (.char c :: ps)
  | n + 1, '$' :: '{' :: r => do let (h, t) ← takeHole 0 r; let ps ← splitWith n t; pure (.hole h :: ps)
  | n + 1, '{' :: r => do let (h, t) ← takeHole 0 r; let ps ← splitWith n t; pure (.hole h :: ps)
  | n + 1, c :: r => (splitWith n r).map (.char c :: ·)

def split (s : String) : Option (List Part) := splitWith s.length s.toList

/-- raw文字列の中身を、部分に分ける -/
def splitRawWith : Nat → List Char → Option (List Part)
  | _, [] => some []
  | 0, _ => none
  | n + 1, '\\' :: '`' :: r => (splitRawWith n r).map (.char '`' :: ·)
  | n + 1, '$' :: '{' :: r => do let (h, t) ← takeHole 0 r; let ps ← splitRawWith n t; pure (.hole h :: ps)
  | n + 1, c :: r => (splitRawWith n r).map (.char c :: ·)

/-- 行の先頭から、空白を多くて `n` 個取り除く -/
def dropIndent : Nat → List Char → List Char
  | n + 1, ' ' :: r => dropIndent n r
  | _, r => r

/-- 2行目より後の行から、`indent` の幅のインデントを取り除く -/
def dedent (indent : Nat) (s : String) : String :=
  match s.splitOn "\n" with
  | [] => ""
  | first :: rest => "\n".intercalate (first :: rest.map fun l => String.ofList (dropIndent indent l.toList))

def splitRaw (indent : Nat) (s : String) : Option (List Part) := let t := dedent indent s; splitRawWith t.length t.toList

/-- 部分の並びを、つないだ文字列（`env` は、プレースホルダの内側から、値の文字列を求める） -/
def join (env : String → Option String) (ps : List Part) : Option String := do
  let ts ← ps.mapM fun p => match p with
    | .char c => some c.toString
    | .hole h => env (String.ofList h)
  pure (String.join ts)

/-- 通常のリテラルの値 -/
def eval (env : List (String × String)) (s : String) : Option String := split s >>= join fun h => List.lookup h env

/-- raw文字列の値 -/
def evalRaw (indent : Nat) (env : List (String × String)) (s : String) : Option String := splitRaw indent s >>= join fun h => List.lookup h env

/-! ## エスケープして書いた文字列 -/

/-- 波括弧を重ねて書いた、文字の並び -/
def doubled : List Char → List Char
  | [] => []
  | '{' :: r => '{' :: '{' :: doubled r
  | '}' :: r => '}' :: '}' :: doubled r
  | c :: r => c :: doubled r

/-- 波括弧を重ねて書くと、元の文字の並びになる（`\` と `$` を含まない場合） -/
theorem split_doubled (s : List Char) (h : ∀ c ∈ s, c ≠ '\\' ∧ c ≠ '$') (n : Nat) (hn : s.length ≤ n) :
    splitWith n (doubled s) = some (s.map .char) := by
  induction s generalizing n with
  | nil => simp [doubled, splitWith]
  | cons c r ih =>
    obtain ⟨m, rfl⟩ : ∃ m, n = m + 1 := ⟨n - 1, by simp at hn; omega⟩
    have hr := ih (fun d hd => h d (List.mem_cons_of_mem _ hd)) m (by simp at hn; omega)
    have hc := h c List.mem_cons_self
    by_cases h1 : c = '{'
    · subst h1; simp [doubled, splitWith, hr]
    · by_cases h2 : c = '}'
      · subst h2; simp [doubled, splitWith, hr]
      · have hd : doubled (c :: r) = c :: doubled r := by rw [doubled] <;> simp_all
        rw [hd]
        unfold splitWith
        split <;> simp_all

witness split_doubled ['a'] (by decide) 1 (by decide)

end CmVerify.Spec.Interp
