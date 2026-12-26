import CmVerify.Item
import CmVerify.Items.Cm.Op12.Values
import CmVerify.Spec.StringOps.Test
import CmVerify.Str

/-!
# CM-BUILTIN-03 の、文字列とメソッドの組

文字列の値の表と、メソッドの組を掛け合わせて、検査を作る。
1つの組は、次の2つの経路で確かめる。

- `run`: 文字列、位置、探す文字列を、関数の仮引数で受け取り、ループの中で呼ぶ
- `lit`: 文字列のリテラルをレシーバにし、位置もリテラルで書く（埋め込みのNULを含む値は、リテラルに書かず、`from_bytes` の戻り値をレシーバにする）

結果の文字列は、`len()` と、`byte_at(i)` で読んだ全てのバイトの値で確かめる。
そのまま出力できる値は、値の表記も出力する。
-/

namespace CmVerify.Items.Cm.Builtin03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Items.Cm.Op12 (cp hasNul printable)

/-- 式 `e` を出力する文 -/
def out (e : String) : String := "println(\"{" ++ e ++ "}\");"

/-- 式の並びを、1行に出力する文 -/
def outAll (es : List String) : String := "println(\"" ++ " ".intercalate (es.map fun e => "{" ++ e ++ "}") ++ "\");"

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

/-- 名前、宣言、文、行から作る検査（`from_bytes` を使う検査には、そのimportを足す） -/
def written (name : String) (decls body expect : List String) (imports : List String := []) : ExecCase :=
  { name, imports := imports ++ (if (decls ++ body).any (Str.hasSub · "from_bytes(") then [Op12.fromBytesImport] else []), decls, body, expect := exacts expect }

/-! ## 文字列の値 -/

/-- 検査に使う文字列（名前と値） -/
structure Sample where
  tag : String
  text : String
  deriving Inhabited

/-- 文字列の表（符号化のバイト数の違う文字、6種類の空白、埋め込みのNUL、補間と書式に使う記号、バイト数の境目の文字を含む） -/
def samples : List Sample := [
  ⟨"empty", ""⟩, ⟨"one", "a"⟩, ⟨"hello", "Hello, World!"⟩, ⟨"two", "é"⟩, ⟨"three", "あ"⟩, ⟨"four", "😀"⟩,
  ⟨"mixed", "aé😀"⟩, ⟨"head", "あbc"⟩, ⟨"tail", "abあ"⟩, ⟨"space", " \t\x0b\x0c hi \r\n"⟩, ⟨"nbsp", "\u00a0x"⟩, ⟨"wide", "\u3000x\u3000"⟩,
  ⟨"nul", "A\x00B"⟩, ⟨"nuls", "\x00é\x00"⟩, ⟨"same", "aaa"⟩, ⟨"twice", "abcabc"⟩, ⟨"japan", "日本語テキスト"⟩, ⟨"zigzag", "x😀y😀z"⟩,
  ⟨"blank", "  "⟩, ⟨"csv", "a,b,,c"⟩, ⟨"cased", "MiXeD éÉ ß[z]{A}@`"⟩, ⟨"marks", "{}%d\\$\"'"⟩,
  ⟨"edges", "\x7f\u0080\u07ff\u0800\uffff" ++ cp 0x10000 ++ cp 0x10FFFF⟩ ]

/-- リテラルの経路で使う文字列 -/
def literals : List Sample := samples.filter fun s => ["empty", "one", "hello", "mixed", "tail", "space", "nul", "twice", "japan", "zigzag", "marks", "edges"].contains s.tag

#guard literals.length == 12

/-- 値を作る式の前に置く文と、値を作る式（埋め込みのNULを含む値は、バイトの並びから作る） -/
def source (s : String) : List String × String := let b := Op12.build "raw" [s]; (b.prelude, b.exprs.head!)

/-! ## 結果の文字列の出力 -/

/-- 長さと、全てのバイトの値の表記 -/
def bytesOf (s : String) : String := s!"{Text.len s}:" ++ String.join ((Text.utf8 s).map fun b => s!" {b}")

/-- 結果の文字列を出力する関数（`plain` は、値の表記も出力するか） -/
def showDecls : List String := [
  "string bytes_of(string s) {\n    string r = \"{s.len()}:\";\n    for (int i = 0; i < s.byte_len() as int; i++) { r = r + \" {s.byte_at(i)}\"; }\n    return r;\n}",
  "void show(string what, string s, bool plain) {\n    if (plain) { println(\"{what} [{s}] {bytes_of(s)}\"); } else { println(\"{what} {bytes_of(s)}\"); }\n}" ]

/-- `show` が出力する行 -/
def shown (what v : String) (plain : Bool) : String := if plain then s!"{what} [{v}] {bytesOf v}" else s!"{what} {bytesOf v}"

/-- 名前と値の並びを出力する文と、その行（そのまま出力できない値が1つでもあれば、バイトの値だけを出力する） -/
def showAll (vs : List (String × String × String)) : List String × List String :=
  let plain := vs.all fun (_, _, v) => printable v
  (vs.map fun (what, e, _) => s!"show(\"{what}\", {e}, {plain});", vs.map fun (what, _, v) => shown what v plain)

/-! ## メソッドの組 -/

/-- 整数の並びの、`int` のリテラル -/
def intText (v : Int) : String := if v < 0 then s!"({v})" else toString v

/-- 長さ `n` の文字列の、部分文字列の終端（範囲の中と外） -/
def stops (n : Nat) : List Int := dedup ([(0 : Int), 1, (n / 2 : Nat), (n : Int) - 1, n, (n : Int) + 2].filter (· ≥ 0))
/-- 長さ `n` の文字列の、部分文字列の開始（終端と同じ位置と、負の位置） -/
def starts (n : Nat) : List Int := dedup (stops n ++ [-1, -(n : Int), -(n : Int) - 2])

/-- 探す文字列（その文字列の一部と、全体と、全体より長いものと、ほかの文字列） -/
def needles (s : String) : List String :=
  let n := Text.len s
  let own := [StringOps.substring s 0 1, StringOps.drop s (-1), StringOps.substring s (n / 2 : Nat) ((n / 2 : Nat) + 2), StringOps.drop s 1, s, s ++ "x"]
  (dedup (own ++ ["a", "bc", "é", "😀", " ", ",", "\x00", "あb", "日本", "ß", "}"])).filter (· != "")

/-- 置き換える文字列と、置き換えた後の文字列（出現が2つ以上になる組は、値を定めないので除く） -/
def swaps (s : String) : List (String × String) :=
  let n := Text.len s
  let olds := dedup [StringOps.substring s 0 1, StringOps.drop s (-1), StringOps.substring s (n / 2 : Nat) ((n / 2 : Nat) + 2), s, "zz", "B"]
  (olds.flatMap fun a => ["", "-", "é\"b"].map fun b => (a, b)).filter fun (a, b) => (StringOps.replace s a b).isSome

/-- 1つの組の、2つの経路の文と、出力する行 -/
structure Group where
  tag : String
  /-- `run` の経路で、メソッドを呼ぶ関数 -/
  decl : String
  /-- `run` の経路で、その関数を呼ぶ文（文字列の変数の名前から作る） -/
  call : Sample → String → List String
  /-- `run` の経路で出力する行 -/
  lines : Sample → List String
  /-- `lit` の経路の文（レシーバの式から作る）と、出力する行 -/
  literal : Sample → String → List String × List String

/-- リテラルのレシーバで、整数か真偽の値になる式を、変数に入れてから1行に出力する文 -/
def bind (types : List (String × String)) : List String :=
  types.zipIdx.map (fun ((ty, e), i) => s!"{ty} r{i} = {e};") ++ [outAll ((List.range types.length).map fun i => s!"r{i}")]

/-- `search` が出力する行（2つ目は `contains`、3つ目は `includes` の値） -/
def searchLine (s t : String) : String :=
  s!"{(StringOps.indexOf s t).getD (-2)} {(StringOps.contains s t).getD false} {(StringOps.contains s t).getD false} {(StringOps.startsWith s t).getD false} {(StringOps.endsWith s t).getD false}"

/-- そのまま出力できる値だけの並びか -/
def plainOf (vs : List String) : Bool := vs.all printable

def sizeGroup : Group where
  tag := "size"
  decl := "void sizes(string s) { println(\"{s.len()} {s.size()} {s.length()} {s.byte_len()}\"); }"
  call := fun _ s => [s!"sizes({s});"]
  lines := fun s => let n := Text.len s.text; [s!"{n} {n} {n} {Text.byteLen s.text}"]
  literal := fun s l => let n := Text.len s.text
    (bind [("uint", s!"{l}.len()"), ("uint", s!"{l}.size()"), ("uint", s!"{l}.length()"), ("uint", s!"{l}.byte_len()")], [s!"{n} {n} {n} {Text.byteLen s.text}"])

/-- 位置ごとの、4つの書き方の値 -/
def atLine (s : String) (i : Int) : String := let c := StringOps.charAt s i; s!"{StringOps.codepointAt s i} {c} {c} {c}"

def atGroup : Group where
  tag := "at"
  decl := "void at_all(string s, int lo, int hi) {\n    for (int i = lo; i <= hi; i++) { println(\"{i}: {s.codepoint_at(i)} {s.charAt(i) as int} {s.at(i) as int} {s[i] as int}\"); }\n}"
  call := fun s x => let n := Text.len s.text; [s!"at_all({x}, {intText (-(n : Int) - 1)}, {n + 1});", s!"at_all({x}, 2147483646, 2147483646);", s!"at_all({x}, (-2147483647), (-2147483647));"]
  lines := fun s =>
    let n := Text.len s.text
    ((List.range (2 * n + 3)).map fun (k : Nat) => (k : Int) - n - 1) ++ [2147483646, -2147483647] |>.map fun i => s!"{i}: {atLine s.text i}"
  literal := fun s l =>
    let n := Text.len s.text
    let ps := dedup [0, n / 2, n - 1, n]
    (bind (ps.flatMap fun p => [("uint", s!"{l}.codepoint_at({p})"), ("int", s!"{l}.charAt({p}) as int"), ("int", s!"{l}.at({p}) as int"), ("int", s!"{l}[{p}] as int")]),
      [" ".intercalate (ps.map fun (p : Nat) => atLine s.text p)])

def byteGroup : Group where
  tag := "byte"
  decl := "void byte_all(string s, int lo, int hi) {\n    for (int i = lo; i <= hi; i++) { println(\"{i}: {s.byte_at(i)}\"); }\n    int n = 0;\n    string r = \"\";\n    for (char c in s) { n++; r = r + \" {c as int}\"; }\n    println(\"{n}:{r}\");\n}"
  call := fun s x => let n := Text.byteLen s.text; [s!"byte_all({x}, (-2), {n + 1});"]
  lines := fun s =>
    let n := Text.byteLen s.text
    ((List.range (n + 4)).map fun (k : Nat) => let i := (k : Int) - 2; s!"{i}: {StringOps.byteAt s.text i}") ++ [s!"{n}:" ++ String.join ((Text.utf8 s.text).map fun b => s!" {b}")]
  literal := fun s l =>
    let n := Text.byteLen s.text
    let ps := dedup [0, n / 2, n - 1, n]
    (bind (ps.map fun p => ("int", s!"{l}.byte_at({p})")) ++ ["int sum = 0;", "for (char c in " ++ l ++ ") { sum = sum * 3 % 1000003 + (c as int); }", out "sum"],
      [" ".intercalate (ps.map fun (p : Nat) => toString (StringOps.byteAt s.text p)), toString ((Text.utf8 s.text).foldl (fun acc b => acc * 3 % 1000003 + b) 0)])

def endsGroup : Group where
  tag := "ends"
  decl := "void ends(string s) { println(\"{s.first() as int} {s.last() as int}\"); }"
  call := fun _ s => [s!"ends({s});"]
  lines := fun s => [s!"{StringOps.first s.text} {StringOps.last s.text}"]
  literal := fun s l => (bind [("int", s!"{l}.first() as int"), ("int", s!"{l}.last() as int")], [s!"{StringOps.first s.text} {StringOps.last s.text}"])

/-- コードポイントの並びの表記 -/
def pointsText (s : String) : String := s!"{Text.len s}:" ++ String.join ((Text.codepoints s).map fun c => s!" {c}")

def charsGroup : Group where
  tag := "chars"
  decl := "void chars_all(string s) {\n    uint[] cs = s.chars();\n    string r = \"\";\n    for (c in cs) { r = r + \" {c}\"; }\n    println(\"{cs.len()}:{r}\");\n    int n = 0;\n    string q = \"\";\n    for (point in s.chars()) { n++; q = q + \" {point}\"; }\n    println(\"{n}:{q}\");\n    for (int i = 0; i < cs.len() as int; i++) { cs[i] = 1; }\n    println(\"{bytes_of(s)}\");\n}"
  call := fun _ s => [s!"chars_all({s});"]
  lines := fun s => [pointsText s.text, pointsText s.text, bytesOf s.text]
  literal := fun s l => ([s!"uint[] cs = {l}.chars();", "string r = \"\";", "for (int i = 0; i < cs.len() as int; i++) { r = r + \" {cs[i]}\"; }", "println(\"{cs.len()}:{r}\");"], [pointsText s.text])

/-- 部分文字列の、`run` の経路で出力する、名前と値 -/
def partRows (s : String) : List (String × String) :=
  let n := Text.len s
  (starts n).flatMap (fun a => (s!"{a}:", StringOps.drop s a) :: (stops n).map fun b => (s!"{a} {b} true true", StringOps.substring s a b)) ++
    (stops n).map (fun b => (s!":{b}", StringOps.substring s 0 b)) ++ [(":", s)]

def partGroup : Group where
  tag := "part"
  decl := "void parts(string s, int[] lows, int[] highs, bool plain) {\n    for (int i = 0; i < lows.len() as int; i++) {\n        int a = lows[i];\n        show(\"{a}:\", s[a:], plain);\n        for (int j = 0; j < highs.len() as int; j++) {\n            int b = highs[j];\n            string r = s.substring(a, b);\n            string t = s.slice(a, b);\n            string u = s[a:b];\n            show(\"{a} {b} {t == r} {u == r}\", r, plain);\n        }\n    }\n    for (int j = 0; j < highs.len() as int; j++) { int b = highs[j]; show(\":{b}\", s[:b], plain); }\n    show(\":\", s[:], plain);\n}"
  call := fun s x =>
    let n := Text.len s.text
    let arr := fun (vs : List Int) => "[" ++ ", ".intercalate (vs.map toString) ++ "]"
    [s!"int[] lows = {arr (starts n)};", s!"int[] highs = {arr (stops n)};", s!"parts({x}, lows, highs, {plainOf ((partRows s.text).map (·.2))});"]
  lines := fun s => let rows := partRows s.text; let plain := plainOf (rows.map (·.2)); rows.map fun (w, v) => shown w v plain
  literal := fun s l =>
    let n := Text.len s.text
    let pair := fun (form : String) (a b : Int) => (s!"{a} {b}", (if form == "[]" then s!"{l}[{a}:{b}]" else s!"{l}.{form}({a}, {b})"), StringOps.substring s.text a b)
    showAll [pair "substring" 0 (n - 1 : Nat), pair "slice" 1 n, pair "[]" (n / 2 : Nat) (n + 3 : Nat), pair "substring" (-2) n, pair "slice" (-(n : Int) - 1) 1, pair "[]" 2 1, pair "substring" (n + 1 : Nat) (n + 2 : Nat),
      ("a:", s!"{l}[1:]", StringOps.drop s.text 1), (":b", s!"{l}[:2]", StringOps.substring s.text 0 2), ("-a:", s!"{l}[-1:]", StringOps.drop s.text (-1)), (":", s!"{l}[:]", s.text)]

/-- 値が `s` の文字列の変数 `x` から、変換した文字列を出力する組 -/
def convertGroup (tag decl : String) (call : String → Bool → List String) (rows : String → String → List (String × String × String)) : Group where
  tag := tag
  decl := decl
  call := fun s x => call x (plainOf ((rows s.text x).map (·.2.2)))
  lines := fun s => let rs := rows s.text ""; let plain := plainOf (rs.map (·.2.2)); rs.map fun (w, _, v) => shown w v plain
  literal := fun s l => showAll (rows s.text l)

def caseGroup : Group := convertGroup "case" "void cases(string s, bool plain) {\n    show(\"upper\", s.toUpperCase(), plain);\n    show(\"lower\", s.toLowerCase(), plain);\n    show(\"same\", s, plain);\n}"
  (fun x plain => [s!"cases({x}, {plain});"]) fun s x => [("upper", s!"{x}.toUpperCase()", StringOps.upper s), ("lower", s!"{x}.toLowerCase()", StringOps.lower s), ("same", x, s)]

def trimGroup : Group := convertGroup "trim" "void trims(string s, bool plain) {\n    show(\"trim\", s.trim(), plain);\n    show(\"same\", s, plain);\n}"
  (fun x plain => [s!"trims({x}, {plain});"]) fun s x => [("trim", s!"{x}.trim()", StringOps.trim s), ("same", x, s)]

def repeatGroup : Group := convertGroup "repeat" "void repeats(string s, int most, bool plain) {\n    for (int n = 0; n <= most; n++) { show(\"{n}\", s.repeat(n), plain); }\n}"
  (fun x plain => [s!"repeats({x}, 3, {plain});"]) fun s x => (List.range 4).map fun (n : Nat) => (toString n, s!"{x}.repeat({n})", (StringOps.repeated s n).getD "")

def searchGroup : Group where
  tag := "search"
  decl := "void search(string s, string t) { println(\"{s.indexOf(t)} {s.contains(t)} {s.includes(t)} {s.startsWith(t)} {s.endsWith(t)}\"); }"
  call := fun s x => let b := Op12.build "key" (needles s.text); b.prelude ++ b.exprs.map fun t => s!"search({x}, {t});"
  lines := fun s => (needles s.text).map (searchLine s.text)
  literal := fun s l =>
    let ts := ((needles s.text).filter (!hasNul ·)).take 5
    ((ts.map Op12.lit).zipIdx.flatMap fun (t, i) =>
        [s!"int p{i} = {l}.indexOf({t});", s!"bool c{i} = {l}.contains({t});", s!"bool k{i} = {l}.includes({t});", s!"bool h{i} = {l}.startsWith({t});", s!"bool e{i} = {l}.endsWith({t});",
          outAll [s!"p{i}", s!"c{i}", s!"k{i}", s!"h{i}", s!"e{i}"]],
      ts.map (searchLine s.text))

def swapGroup : Group where
  tag := "swap"
  decl := "void swap(string s, string a, string b, bool plain) { show(\"swap\", s.replace(a, b), plain); }"
  call := fun s x =>
    let ps := swaps s.text
    let b := Op12.build "key" (ps.flatMap fun (a, b) => [a, b])
    let plain := plainOf (ps.map fun (a, b) => (StringOps.replace s.text a b).getD "")
    b.prelude ++ (List.range ps.length).map fun k => s!"swap({x}, {b.exprs[2 * k]!}, {b.exprs[2 * k + 1]!}, {plain});"
  lines := fun s =>
    let vs := (swaps s.text).map fun (a, b) => (StringOps.replace s.text a b).getD ""
    vs.map fun v => shown "swap" v (plainOf vs)
  literal := fun s l => showAll ((((swaps s.text).filter fun (a, b) => !hasNul a && !hasNul b).take 4).map fun (a, b) =>
    ("swap", s!"{l}.replace({Op12.lit a}, {Op12.lit b})", (StringOps.replace s.text a b).getD ""))

def groups : List Group := [sizeGroup, atGroup, byteGroup, endsGroup, charsGroup, partGroup, caseGroup, trimGroup, repeatGroup, searchGroup, swapGroup]

/-- `run` の経路の検査 -/
def runCase (g : Group) (s : Sample) : ExecCase :=
  let (pre, e) := source s.text
  written s!"{g.tag}_run_{s.tag}" (showDecls ++ [g.decl]) (pre ++ [s!"string s = {e};"] ++ g.call s "s") (g.lines s)

/-- `lit` の経路の検査 -/
def litCase (g : Group) (s : Sample) : ExecCase :=
  let (pre, e) := source s.text
  let (body, lines) := g.literal s e
  written s!"{g.tag}_lit_{s.tag}" showDecls (pre ++ body) lines

/-- 組ごとのまとまり -/
def groupBatches : List Batch := groups.flatMap fun g => [
  { name := s!"{g.tag}-run", cases := samples.map (runCase g) },
  { name := s!"{g.tag}-lit", cases := literals.map (litCase g) }]

-- 文字列の名前と値は重ならない
#guard (dedup (samples.map (·.tag))).length == samples.length && (dedup (samples.map (·.text))).length == samples.length
-- 値を定めていない組は、検査に入れない
#guard samples.all fun s => (needles s.text).all fun t => (StringOps.indexOf s.text t).isSome
#guard samples.all fun s => (swaps s.text).length ≥ 3

end CmVerify.Items.Cm.Builtin03
