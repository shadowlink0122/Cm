import CmVerify.Str
import CmVerify.Gen.Basic

/-!
# `NAT-SYM-01` で使う、シンボルの一覧の読み取り

`nm` の出力から、定義済みのシンボルの名前と、外から見えるかどうかを取り出す。
macOSの形（名前の先頭に `_` が1つ付く）と、Linuxの形の、両方を読む。
-/

namespace CmVerify.Items.Nat.Sym01

/-- 定義済みのシンボル -/
structure Symbol where
  name : String
  /-- 外から見えるか（偽のときは、そのファイルの中だけで見える） -/
  shown : Bool
  deriving Inhabited, BEq, Repr

/-- `nm` の出力の1行を読んだ結果 -/
inductive Entry where
  | defined (s : Symbol)
  /-- 定義の無い参照と、空の行 -/
  | nothing
  | unreadable (line : String)
  deriving Inhabited, BEq, Repr

/--
1行を読む。

- 種類の文字が大文字のものと、`u`（同じ名前を1つにまとめるシンボル）は、外から見える
- 小文字のものは、外から見えない
- 番地の無い行（`U`、`w`、`v`）は、定義の無い参照である
-/
def entryOf (mac : Bool) (line : String) : Entry :=
  let isAddress : String → Bool := fun s => s.length ≥ 8 && s.toList.all fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')
  match Str.splitTrim line " " with
  | [] => .nothing
  | address :: kind :: name :: rest =>
    match kind.toList with
    | [k] =>
      if !isAddress address || !(k.isAlpha || k == '?' || k == '-') then .unreadable line
      else
        let full := " ".intercalate (name :: rest)
        .defined { name := if mac then Str.dropFirst full 1 else full, shown := k.isUpper || k == 'u' }
    | _ => .unreadable line
  | [kind, _] => if ["U", "w", "v"].contains kind then .nothing else .unreadable line
  | _ => .unreadable line

#guard entryOf true "0000000100000644 T _main" == .defined { name := "main", shown := true }
#guard entryOf true "0000000100000620 t _zq_plain" == .defined { name := "zq_plain", shown := false }
#guard entryOf true "0000000100000620 T ___lambda_0" == .defined { name := "__lambda_0", shown := true }
#guard entryOf true "                 U _malloc" == .nothing
#guard entryOf false "0000000000001b60 T __lambda_0" == .defined { name := "__lambda_0", shown := true }
#guard entryOf false "0000000000004010 b zq_count_zq_calls" == .defined { name := "zq_count_zq_calls", shown := false }
#guard entryOf false "                 w __gmon_start__" == .nothing
#guard entryOf false "0000000000000000 V DW.ref.x" == .defined { name := "DW.ref.x", shown := true }
#guard entryOf false "" == .nothing
#guard entryOf false "nm: a: no symbols" matches .unreadable _

/-- 出力の全体を読む（定義済みのシンボルと、読めなかった行） -/
def symbolsOf (mac : Bool) (output : String) : List Symbol × List String :=
  let entries := (output.splitOn "\n").map (entryOf mac)
  (entries.filterMap fun e => match e with | .defined s => some s | _ => none,
   entries.filterMap fun e => match e with | .unreadable l => some l | _ => none)

#guard symbolsOf true "0000000100000644 T _main\nabc\n" == ([{ name := "main", shown := true }], ["abc"])

/-- 外から見える、定義済みの名前（ライブラリの中のファイルの名前を示す行は、読み飛ばす） -/
def shownNames (mac : Bool) (output : String) : List String :=
  Gen.dedup ((symbolsOf mac output).1.filterMap fun s => if s.shown then some s.name else none)

#guard shownNames false "\na.a(b.o):\n0000000000000010 T cm_buf_get\n0000000000000020 t helper\n                 U malloc\n" == ["cm_buf_get"]

end CmVerify.Items.Nat.Sym01
