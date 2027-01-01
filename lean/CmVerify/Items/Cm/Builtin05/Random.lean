import CmVerify.Items.Cm.Builtin05.Bytes
import CmVerify.Items.Cm.Builtin05.Order

/-!
# CM-BUILTIN-05 の、疑似乱数の検査

- `random_values_`: いろいろな型の値を、`print`、`println`、引数の無い `println()` へ、ばらばらの順に渡す
- `random_order_`: ループ、分岐、`defer`、関数の呼び出しを組み合わせた文を実行し、出力の順を確かめる
- `random_bytes_`: 制御文字、NUL、非ASCIIの文字を含む文字列を出力し、書かれた全てのバイトを確かめる
-/

namespace CmVerify.Items.Cm.Builtin05

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Print (Out)

/-- 乱数の並びから値を取り出す計算 -/
abbrev Roll := StateM Nat
def roll (n : Nat) : Roll Nat := modifyGet fun s => let s := lcgNext s; (s / 65536 % n, s)
def pick [Inhabited α] (xs : List α) : Roll α := do pure xs[(← roll xs.length)]!
def times (n : Nat) (r : Roll α) : Roll (List α) := (List.range n).mapM fun _ => r

/-! ## いろいろな型の値 -/

/-- 整数の型の値（桁数を散らす） -/
def rollInt : Roll (String × String × String) := do
  let ty ← pick Index.IndexTy.all
  let raw := (← roll 65536) * 2 ^ 48 + (← roll 65536) * 2 ^ 32 + (← roll 65536) * 2 ^ 16 + (← roll 65536)
  let v : Int := (raw % 2 ^ ty.width / 2 ^ (← roll ty.width) : Nat)
  let minus := ty.signed && (← roll 2) == 0
  let v := if v > ty.maxVal then v - (2 ^ ty.width : Nat) else if minus then -v else v
  pure (ty.name, intLit ty v, Format.int {} ty.width v)

/-- 浮動小数の型の値（10進の5桁までの数） -/
def rollFloat : Roll (String × String × String) := do
  let t ← pick (floatTys.filter (·.signed))
  let m ← roll 65536
  let k ← roll 5
  let neg := (← roll 3) == 0
  let ds := toString m
  let ds := String.ofList (List.replicate (k + 1 - ds.length) '0') ++ ds
  let text := (ds.take (ds.length - k)).toString ++ "." ++ (if k == 0 then "0" else (ds.drop (ds.length - k)).toString)
  let d : Dec := ⟨(if neg then "-" else "") ++ text, if neg then -(m : Int) else m, 10 ^ k⟩
  pure (t.name, s!"(({d.text}) as {t.name})", (Format.float {} t.format (t.bits d)).getD "?")

/-- 1つの値（型、値を作る式、出力される文字列） -/
def rollValue : Roll (String × String × String) := do
  match ← roll 8 with
  | 0 | 1 | 2 => rollInt
  | 3 | 4 => rollFloat
  | 5 => pick [("bool", "(1 > 2)", "false"), ("bool", "(2 > 1)", "true")]
  | 6 => let c := Char.ofNat (36 + (← roll 91)); pure ("char", s!"({c.toNat} as char)", c.toString)
  | _ => pick (stringKind.vals.map fun (e, v) => ("string", e, v))

/-- 値を変数に入れるか、式のまま渡して出力する文と、その出力 -/
def rollOut (i : Nat) : Roll (List String × Out) := do
  let (ty, e, v) ← rollValue
  let newline := (← roll 2) == 0
  let (setup, arg) := if (← roll 2) == 0 then ([s!"{ty} v{i} = {e};"], s!"v{i}") else ([], e)
  if (← roll 12) == 0 then pure (["println();"], .blank)
  else pure (setup ++ [if newline then s!"println({arg});" else s!"print({arg});"], if newline then .line v else .text v)

def randomValues (name : String) : Roll ExecCase := do
  let outs ← (List.range 24).mapM fun i => rollOut i
  pure (written name [] (["print(\">\");"] ++ outs.flatMap (·.1) ++ ["println(\"<\");"]) (Print.rows ([.text ">"] ++ outs.map (·.2) ++ [.line "<"])))

/-! ## 出力の順 -/

/-- 出力する文 -/
inductive Stmt where
  /-- 変数 `n` の値の前に文字列を付けて出力する -/
  | show (tag : String) (newline : Bool)
  /-- `n` を 0 から順に変えて繰り返す -/
  | loop (count : Nat) (body : List Stmt)
  /-- `n` が偶数かどうかで分ける -/
  | branch (yes no : List Stmt)
  /-- ブロックの終わりに実行する文を登録してから、本体を実行する -/
  | later (last body : List Stmt)
  deriving Inhabited

mutual
/-- 文のソース（`n` は、いちばん内側の変数の名前） -/
partial def Stmt.source (depth : Nat) (n : String) : Stmt → List String
  | .show tag newline => [s!"print(\"{tag}\");", if newline then s!"println({n});" else s!"print({n});"]
  | .loop count body => [s!"for (int i{depth} = 0; i{depth} < {count}; i{depth}++) \{"] ++ inside (depth + 1) s!"i{depth}" body ++ ["}"]
  | .branch yes no => [s!"if ({n} % 2 == 0) \{"] ++ inside (depth + 1) n yes ++ ["} else {"] ++ inside (depth + 1) n no ++ ["}"]
  | .later last body => ["{", "    defer {"] ++ (inside (depth + 1) n last).map ("    " ++ ·) ++ ["    }"] ++ inside (depth + 1) n body ++ ["}"]
partial def inside (depth : Nat) (n : String) (body : List Stmt) : List String := (body.zipIdx.flatMap fun (s, i) => s.source (depth * 10 + i) n).map ("    " ++ ·)
end

/-- 文の出力の並び -/
partial def Stmt.outs (n : Nat) : Stmt → List Out
  | .show tag newline => [.text tag, if newline then .line (toString n) else .text (toString n)]
  | .loop count body => (List.range count).flatMap fun i => body.flatMap (Stmt.outs i)
  | .branch yes no => (if n % 2 == 0 then yes else no).flatMap (Stmt.outs n)
  | .later last body => body.flatMap (Stmt.outs n) ++ last.flatMap (Stmt.outs n)

partial def rollStmt (fuel : Nat) : Roll Stmt := do
  let block := fun (k : Nat) => do let n ← roll 2; times (n + 1) (rollStmt k)
  if fuel == 0 then pure (.show (← pick ["a", "b", "c", " ", "-", "x="]) ((← roll 3) == 0))
  else match ← roll 5 with
    | 0 => let count ← roll 4; pure (.loop count (← block (fuel - 1)))
    | 1 => let yes ← block (fuel - 1); pure (.branch yes (← block (fuel - 1)))
    | 2 => let last ← block 0; pure (.later last (← block (fuel - 1)))
    | _ => pure (.show (← pick ["a", "b", "c", " ", "-", "x="]) ((← roll 3) == 0))

def randomOrder (name : String) : Roll ExecCase := do
  let body ← times 6 (rollStmt 3)
  pure (written name [s!"void {name}(int n) \{\n{"\n".intercalate (inside 1 "n" body)}\n}"] [s!"{name}(3);", "println(\"/\");", s!"{name}(8);", "println(\"/\");"]
    (Print.rows ([3, 8].flatMap fun n => body.flatMap (Stmt.outs n) ++ [.line "/"])))

/-! ## 書かれたバイト -/

/-- 文字列のリテラルと、その値 -/
def rollPiece : Roll (String × String) := do
  match ← roll 9 with
  | 0 => pure ("\\0", "\x00")
  | 1 => pure ("\\n", "\n")
  | 2 => pick [("\\t", "\t"), ("\\r", "\r"), ("\\x01", "\x01"), ("\\x1b", "\x1b"), ("\\x7f", "\x7f")]
  | 3 => pick [("é", "é"), ("日", "日"), ("😀", "😀")]
  | 4 => pick [("\\\\", "\\"), ("\\\"", "\""), ("%", "%"), ("{{", "{"), ("}}", "}"), (" ", " ")]
  | _ => let c := (Char.ofNat (97 + (← roll 26))).toString; pure (c, c)

def rollText : Roll (String × String) := do
  let n ← roll 14
  let ps ← times n rollPiece
  pure ("\"" ++ String.join (ps.map (·.1)) ++ "\"", String.join (ps.map (·.2)))

def randomBytes (name : String) : Roll ExecCase := do
  let steps ← (List.range 10).mapM fun i => do
    let (e, v) ← rollText
    let newline := (← roll 2) == 0
    let direct := (← roll 2) == 0
    let (setup, arg) := if Op12.hasNul v then ([built s!"s{i}" v], s!"s{i}") else if direct then ([], e) else ([quietly s!"string s{i} = {e};"], s!"s{i}")
    pure (setup ++ [if newline then printlns arg v else prints arg v])
  pure { bytesCase "x" steps.flatten [] [Op12.fromBytesImport] with name }

/-- `seed` から検査を作る（`salt` は、検査の種類ごとに変える） -/
def randomCases (seed count salt : Nat) (kind : String) (gen : String → Roll ExecCase) : List ExecCase :=
  (List.range count).map fun n => ((gen s!"random_{kind}_{n}").run (seed * 1000003 + n * 7919 + salt)).1

def randomBatches (level : Level) (seed : Nat) : List Batch :=
  let k := match level with | .quick => 1 | .full => 10
  [ { name := "random-values", cases := randomCases seed (16 * k) 11 "values" randomValues },
    { name := "random-order", cases := randomCases seed (16 * k) 501 "order" randomOrder },
    { name := "random-bytes", cases := randomCases seed (8 * k) 901 "bytes" randomBytes, cSources := [("capture.c", captureSource)] } ]

end CmVerify.Items.Cm.Builtin05
