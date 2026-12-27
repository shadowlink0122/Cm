import CmVerify.Str
import CmVerify.Gen.Basic

/-!
# `NAT-LINK-02` で使う、リンカを呼ぶ行の読み取りと比較

`clang` のドライバが出す、リンカを呼ぶ行（`"/usr/bin/ld" -o … `）を、ランタイム、ライブラリ、そのほかの指定に分けて、2つの経路で比べる。

- プログラム自身のオブジェクトファイルと、出力先は、経路で違ってよいので除く
- 並びの順序は、ランタイムとライブラリでは比べない（どちらの経路も、同じ順序で足す）
- 分割の経路に、余分なランタイムがあってもよい（最適化で消えた呼び出しの分も選ぶ。動作は変わらない）
-/

namespace CmVerify.Items.Nat.Link02

/-- 行を語に分ける（`"` で囲まれた語の中の `\` は、次の文字をそのまま取る） -/
def words (line : String) : List String :=
  let rec go : List Char → Bool → Option (List Char) → List String → List String
    | [], _, cur, out => (match cur with | some w => out ++ [String.ofList w.reverse] | none => out)
    | '\\' :: c :: rest, true, cur, out => go rest true (some (c :: cur.getD [])) out
    | '"' :: rest, inside, cur, out => go rest (!inside) (some (cur.getD [])) out
    | c :: rest, inside, cur, out =>
      if c.isWhitespace && !inside then go rest false none (match cur with | some w => out ++ [String.ofList w.reverse] | none => out)
      else go rest inside (some (c :: cur.getD [])) out
  go line.toList false none []

#guard words " \"/usr/bin/ld\" -o a  \"/x y/b.o\" \"q\\\"r\"" == ["/usr/bin/ld", "-o", "a", "/x y/b.o", "q\"r"]
#guard words "" == []

/-- リンカに渡る指定 -/
structure Spec where
  /-- 標準ライブラリのランタイム（ファイルの名前。いつもある `cm_runtime.o` も入れる） -/
  runtimes : List String
  /-- `-l` で指定するライブラリ -/
  libs : List String
  /-- `-L` で指定する場所 -/
  folders : List String
  /-- そのほかの指定（並びの順） -/
  others : List String
  deriving Inhabited, BEq, Repr

/-- パスの、最後の部分 -/
def base (path : String) : String := (path.splitOn "/").getLastD ""

/-- 標準ライブラリのランタイムのファイルか -/
def isRuntime (w : String) : Bool :=
  let b := base w
  b.startsWith "cm_" && (b.endsWith "_runtime.o" || b.endsWith "_runtime.a" || b == "cm_runtime.o")

/-- プログラム自身のオブジェクトファイルか（通常の経路は `<出力先>.o`、分割の経路はキャッシュの中） -/
def isOwn (exe w : String) : Bool := w == exe ++ ".o" || (w.endsWith ".o" && Str.hasSub w "module-cache/")

/-- 出力先の指定（`-o` と、その次の語）を除く -/
def dropOutput : List String → List String
  | "-o" :: _ :: rest => dropOutput rest
  | w :: rest => w :: dropOutput rest
  | [] => []

/-- `clang` の出力から、リンカに渡る指定を読む -/
def specOf (exe output : String) : Option Spec :=
  (output.splitOn "\n").findSome? fun line =>
    if !line.startsWith " \"" || !Str.hasSub line "cm_runtime.o" then none
    else
      let ws := (dropOutput ((words line).drop 1)).filter (!isOwn exe ·)
      let libs := ws.filter (·.startsWith "-l")
      let folders := ws.filter (·.startsWith "-L")
      some { runtimes := Gen.dedup ((ws.filter isRuntime).map base), libs := Gen.dedup (libs.filter (· != "-lto_library")), folders := Gen.dedup folders
             others := ws.filter fun w => !isRuntime w && (!w.startsWith "-l" || w == "-lto_library") && !w.startsWith "-L" }

#guard specOf "/w/p" "ld: warning\n \"/x/ld\" -dynamic -lto_library /x/libLTO.dylib -o /w/p -L/usr/local/lib -dead_strip /w/p.o /r/cm_runtime.o /r/cm_sync_runtime.a -lc++ -lpthread -lc++ /x/rt.a\n"
  == some { runtimes := ["cm_runtime.o", "cm_sync_runtime.a"], libs := ["-lc++", "-lpthread"], folders := ["-L/usr/local/lib"], others := ["-dynamic", "-lto_library", "/x/libLTO.dylib", "-dead_strip", "/x/rt.a"] }
#guard specOf "/w/p" "clang: error: no input files\n" == none

/-- どのプログラムにも同じように付く、数学のライブラリ（別の1件で比べる） -/
def libm : String := "-lm"

/-- 2つの経路の指定を比べて、違いを返す（空なら同じ） -/
def differences (normal split : Spec) : List String :=
  let quote (xs : List String) : String := "、".intercalate (xs.map (s!"`{·}`"))
  let lacks (what : String) (a b : List String) : List String :=
    let d := a.filter (!b.contains ·)
    if d.isEmpty then [] else [s!"分割の経路に、{what} {quote d} が無い"]
  let extra := split.runtimes.any (!normal.runtimes.contains ·)
  let surplus := if extra then [] else
    let d := (split.libs.filter (!normal.libs.contains ·) ++ split.folders.filter (!normal.folders.contains ·)).filter (· != libm)
    if d.isEmpty then [] else [s!"分割の経路にだけ、{quote d} がある"]
  lacks "ランタイム" normal.runtimes split.runtimes ++ lacks "ライブラリ" (normal.libs.filter (· != libm)) split.libs
    ++ lacks "ライブラリの場所" normal.folders split.folders ++ surplus
    ++ (if normal.others == split.others then [] else [s!"そのほかの指定が違う（通常 {quote (normal.others.filter (!split.others.contains ·))}、分割 {quote (split.others.filter (!normal.others.contains ·))}）"])

def sample : Spec := { runtimes := ["cm_runtime.o", "cm_thread_runtime.o"], libs := ["-lpthread", "-lm"], folders := [], others := ["--gc-sections"] }

#guard differences sample sample == []
#guard (differences sample { sample with runtimes := ["cm_runtime.o"] }).length == 1
#guard (differences sample { sample with libs := ["-lm"] }).length == 1
#guard differences sample { sample with libs := ["-lpthread"] } == []
#guard (differences sample { sample with libs := ["-lpthread", "-lm", "-lssl"] }).length == 1
#guard differences sample { sample with runtimes := sample.runtimes ++ ["cm_http_runtime.o"], libs := sample.libs ++ ["-lssl"], folders := ["-L/ssl"] } == []
#guard (differences sample { sample with others := [] }).length == 1

end CmVerify.Items.Nat.Link02
