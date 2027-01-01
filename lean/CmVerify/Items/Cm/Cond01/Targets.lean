import CmVerify.Items.Cm.Cond01.Places

/-!
# CM-COND-01 の `#[target(…)]` の条件

属性を付けたデストラクタの実装が残るかどうかを、デストラクタが出力する行で確かめる（取り除かれても、コンパイルエラーにならない）。

- `target_name_<名前>`: 名前の一覧（`docs/tutorials/ja/compiler/common/preprocessor.md`）の全ての名前と、その否定
- `target_or_`: 1つの属性に書いた2つの引数（どちらかが成り立てばよい）
- `target_and_`: 2つの属性（両方が成り立つときだけ残る）
- `target_mixed_`: 2つの引数を持つ属性と、もう1つの属性
-/

namespace CmVerify.Items.Cm.Cond01

open CmVerify.Spec.Conditional

/-- nativeのビルドで一致する名前 -/
def nativeNames : List String := ["native", "jit", "active"]

/-- `#[target(…)]` に書ける名前 -/
def targetNames : List String := ["native", "jit", "wasm", "js", "ts", "web", "sv", "verilog", "systemverilog", "uefi", "baremetal", "bm", "baremetal-arm", "baremetal-x86", "bm-x86"]

/-- 引数の書き方（ハイフンを含む名前は、文字列で書く） -/
def argText (a : Arg) : String :=
  let quoted := a.name.toList.contains '-'
  if quoted then s!"\"{if a.neg then "!" else ""}{a.name}\"" else s!"{if a.neg then "!" else ""}{a.name}"

def attrText (args : List Arg) : String := s!"#[target({", ".intercalate (args.map argText)})]"

/-- 属性の並び `attrs` を付けたデストラクタが残るかどうかの検査 -/
def targetCase (name : String) (attrs : List (List Arg)) (split : Bool := true) : ExecCase :=
  let ty := String.join ((name.splitOn "_").map String.capitalize)
  { name, decls := [s!"struct {ty} \{ int x; }", (if split then "\n" else " ").intercalate (attrs.map attrText ++ [s!"impl {ty} \{ ~self() \{ println(\"kept \{self.x}\"); } }"])]
    body := ["{", s!"    {ty} v = {ty}\{x: 5};", "    " ++ show' "{v.x}", "}"]
    expect := .exact "5" "属性を付けていない宣言" :: if selected nativeNames attrs then [.exact "kept 5" s!"`{" ".intercalate (attrs.map attrText)}` を付けた実装が残る"] else [] }

def word (n : String) : String := String.join (n.splitOn "-")

/-- 2つの引数と2つの属性の組に使う引数 -/
def sampleArgs : List (String × Arg) := [("native", ⟨false, "native"⟩), ("notnative", ⟨true, "native"⟩), ("js", ⟨false, "js"⟩), ("notjs", ⟨true, "js"⟩), ("active", ⟨false, "active"⟩), ("bmx", ⟨false, "bm-x86"⟩)]

def targetCases : List ExecCase :=
  (targetNames.flatMap fun n => [targetCase s!"target_name_{word n}" [[⟨false, n⟩]], targetCase s!"target_name_not_{word n}" [[⟨true, n⟩]]]) ++
  [targetCase "target_name_active" [[⟨false, "active"⟩]], targetCase "target_name_same_line" [[⟨false, "js"⟩]] false, targetCase "target_name_same_line_kept" [[⟨false, "native"⟩]] false] ++
  (sampleArgs.flatMap fun (n, a) => sampleArgs.map fun (m, b) => targetCase s!"target_or_{n}_{m}" [[a, b]]) ++
  (sampleArgs.flatMap fun (n, a) => sampleArgs.map fun (m, b) => targetCase s!"target_and_{n}_{m}" [[a], [b]]) ++
  ((sampleArgs.take 4).flatMap fun (n, a) => (sampleArgs.take 4).flatMap fun (m, b) => (sampleArgs.take 4).map fun (k, c) => targetCase s!"target_mixed_{n}_{m}_{k}" [[a, b], [c]])

#guard (targetCases.map (·.name)).eraseDups.length == targetCases.length

/-- 属性の別の書き方と、ほかの属性と並べた形 -/
def targetFormCases : List ExecCase := [
  { name := "target_form_at", decls := ["@[target(native)]\nint chosen_at() { return 1; }", "@[target(js)]\nint chosen_at() { return 2; }"], body := [show' "{chosen_at()}"], expect := [.exact "1" "`@[target(…)]` は、`#[target(…)]` と同じ意味である"] },
  { name := "target_form_many", decls := ["#[target(js, wasm, sv, native)]\nint chosen_many() { return 1; }", "#[target(js, wasm, sv, uefi, web)]\nint chosen_many() { return 2; }"], body := [show' "{chosen_many()}"], expect := [.exact "1" "4つと5つの引数"] },
  { name := "target_form_three", decls := ["#[target(!js)]\n#[target(!wasm)]\n#[target(!sv)]\nint chosen_three() { return 1; }", "#[target(!js)]\n#[target(!native)]\n#[target(!sv)]\nint chosen_three() { return 2; }"], body := [show' "{chosen_three()}"], expect := [.exact "1" "3つの属性"] },
  { name := "target_form_other", decls := ["#[deprecated(\"old\")]\n#[target(js)]\nint chosen_other() { return 2; }", "#[target(native)]\n#[inline]\nint chosen_other() { return 1; }"], body := [show' "{chosen_other()}"], expect := [.exact "1" "ほかの属性と並べた `#[target(…)]`"] },
  { name := "target_form_comment", decls := ["#[target(js)]\n// 版の説明\n\nint chosen_comment() { return 2; }", "#[target(native)]\n/* 版の説明 */\nint chosen_comment() { return 1; }"], body := [show' "{chosen_comment()}"], expect := [.exact "1" "属性と宣言の間の、空行とコメント"] },
  { name := "target_form_spaces", decls := ["#[ target( js , wasm ) ]\nint chosen_spaces() { return 2; }", "#[ target( ! js , native ) ]\nint chosen_spaces() { return 1; }"], body := [show' "{chosen_spaces()}"], expect := [.exact "1" "空白を入れた属性"] } ]

end CmVerify.Items.Cm.Cond01
