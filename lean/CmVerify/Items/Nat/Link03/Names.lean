/-!
# `NAT-LINK-03` で使う、パスに入れる文字

シェルが解釈する文字は、解釈されても害の無い形（`echo` で目印を出すだけ）にする。
-/

namespace CmVerify.Items.Nat.Link03

/-- シェルが名前の一部をコマンドとして実行したときに、コンパイラの出力に現れる目印 -/
def mark : String := "CMVMARK"

/-- パスに入れる名前（検査の名前と、文字） -/
abbrev Name := String × String

def names : List Name := [
  ("plain", "prog1"), ("usual", "a-b_c.d"),
  ("space", "a b"), ("spaces", "a  b"), ("lead", " a"), ("trail", "a "), ("tab", "a\tb"), ("newline", "a\nb"),
  ("quote", "a'b"), ("quotes", "a\"b"), ("backslash", "a\\b"),
  ("japanese", "日本語"), ("accent", "é_ü"), ("emoji", "😀"),
  ("semicolon", s!"a;echo {mark}"), ("background", s!"a&echo {mark}"), ("pipe", s!"a|echo {mark}"),
  ("substitute", s!"a$(echo {mark})"), ("backtick", s!"a`echo {mark}`"), ("dollar", "a$CMVNONE"),
  ("paren", "a(b)"), ("brace", "a{b,c}"), ("bracket", "a[b]"), ("star", "a*b"), ("question", "a?b"),
  ("hash", "a#b"), ("percent", "a%d%s"), ("tilde", "~a"), ("bang", "a!b"), ("equal", "a=b"), ("comma", "a,b"),
  ("at", "@a"), ("colon", "a:b"), ("plus", "+a"), ("caret", "a^b"), ("dash", "-a")]

/-- 1件の検査（パスは、作業のフォルダからの相対パスで書く） -/
structure Job where
  name : String
  /-- `cm` を動かすフォルダ（空なら作業のフォルダ） -/
  cwd : String := ""
  /-- ソースのフォルダ（`cwd` からの相対パス。空なら `cwd`）と、ファイルの名前 -/
  folder : String := ""
  source : String := "main.cm"
  /-- `-o` に渡すパス（`none` なら `-o` を書かない） -/
  out : Option String
  /-- `-o` に、絶対パスを渡すか -/
  whole : Bool := false
  /-- モジュールごとに分けてコンパイルする経路を通すか -/
  split : Bool := false
  /-- はじめに作っておくフォルダとファイル -/
  folders : List String := []
  files : List (String × String) := []
  /-- できるはずの実行ファイル（`none` なら、コンパイルできないはず） -/
  want : Option String

/-- 名前の種類のうち、`tags` にあるもの -/
def pick (tags : List String) : List Name := names.filter fun n => tags.contains n.1

/-- `-o` のパスに文字を入れる検査（`-o` の書き方、フォルダの名前、絶対パス、分割の経路） -/
def outputs : List Job :=
  names.map (fun (t, x) => { name := s!"name_{t}", out := some x, want := some x })
  ++ (pick ["plain", "space", "quote", "semicolon", "japanese", "hash", "percent", "star"]).map (fun (t, x) => { name := s!"folder_{t}", out := some s!"{x}/prog", folders := [x], want := some s!"{x}/prog" })
  ++ (pick ["plain", "space", "quote", "semicolon", "japanese", "hash"]).map (fun (t, x) => { name := s!"whole_{t}", out := some x, whole := true, want := some x })
  ++ (pick ["plain", "space", "quote", "semicolon", "japanese"]).map (fun (t, x) => { name := s!"split_{t}", out := some x, split := true, want := some x })

/-- ソースとカレントディレクトリの名前に、文字を入れる検査（`-` で始まる引数は、指定として読まれるので、ソースのパスには使わない） -/
def inputs (ns : List Name) : List Job :=
  let paths := ns.filter fun n => !n.2.startsWith "-"
  paths.map (fun (t, x) => { name := s!"source_{t}", source := x ++ ".cm", out := some "prog", want := some "prog" })
  ++ paths.map (fun (t, x) => { name := s!"from_{t}", folder := x, out := some "prog", folders := [x], want := some "prog" })
  ++ ns.map (fun (t, x) => { name := s!"here_{t}", cwd := x, out := some "prog", folders := [x], want := some s!"{x}/prog" })

/-- 少ない量のときに、`inputs` で使う名前 -/
def few : List Name := pick ["plain", "space", "quote", "quotes", "backslash", "semicolon", "substitute", "dollar", "brace", "star", "japanese", "percent"]

/-- パスの書き方と、出力先のまわりの検査 -/
def forms : List Job := [
  { name := "form_default", out := none, want := some "a.out" },
  { name := "form_dot", out := some "./prog", want := some "prog" },
  { name := "form_parent", out := some "dir/../prog", folders := ["dir"], want := some "prog" },
  { name := "form_hidden", out := some ".prog", want := some ".prog" },
  { name := "form_dots", out := some "prog.v1.2", want := some "prog.v1.2" },
  { name := "form_object", out := some "prog.o", want := some "prog.o" },
  { name := "form_long", out := some (String.join (List.replicate 20 "abcdefghij")), want := some (String.join (List.replicate 20 "abcdefghij")) },
  { name := "keep_replace", out := some "prog", files := [("prog", "old"), ("prog.txt", "mine")], want := some "prog" },
  { name := "keep_object", out := some "prog", files := [("prog.o", "mine")], want := some "prog" },
  { name := "refuse_missing", out := some "none/prog", want := none },
  { name := "refuse_folder", out := some "dir", folders := ["dir"], want := none },
  { name := "refuse_under_file", out := some "main.cm/prog", want := none }]

end CmVerify.Items.Nat.Link03
