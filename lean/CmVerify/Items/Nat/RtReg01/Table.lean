import CmVerify.Str

/-!
# NAT-RT-REG-01 の、ランタイムの関数の表と、道具の出力を読む関数

どの関数も、文字列を受け取って結果を返すだけで、ファイルや外部の道具を使わない。
macOSとLinuxの出力の違い（シンボルの先頭の `_` と、リンカの診断の形）は、ここで吸収する。
-/

namespace CmVerify.Items.Nat.RtReg01

/-! ## ランタイムの関数の表（`builtin_registry.hpp` の `kBuiltinSigs`） -/

/-- 表の1行（コンパイラの中の名前と、呼び出すシンボルの名前） -/
structure Entry where
  name : String
  symbol : String
  deriving BEq, Inhabited, Repr

/-- 表の始まりの印 -/
def tableMark : String := "kBuiltinSigs[] = {"

/-- 表の中身（始まりの印の後から、`};` の前まで） -/
def tableBody (text : String) : Except String String :=
  match text.splitOn tableMark with
  | [_, rest] => match rest.splitOn "};" with
    | body :: _ :: _ => .ok body
    | _ => .error "表の終わりが見つからない"
  | _ => .error s!"表の始まり（{tableMark}）が1つに決まらない"

/-- 空白と、行のコメントを読み飛ばす -/
partial def skipBlank : List Char → List Char
  | '/' :: '/' :: cs => skipBlank (cs.dropWhile (· != '\n'))
  | c :: cs => if c.isWhitespace then skipBlank cs else c :: cs
  | [] => []

/-- 二重引用符で囲んだ文字列を読む -/
def readText : List Char → Option (String × List Char)
  | '"' :: cs =>
    let body := cs.takeWhile (· != '"')
    match cs.drop body.length with
    | _ :: rest => some (String.ofList body, rest)
    | [] => none
  | _ => none

/-- 対応する閉じ括弧の後まで読み飛ばす（`depth` は、開いている括弧の数） -/
def skipRow : (depth : Nat) → List Char → Option (List Char)
  | _, [] => none
  | d, '{' :: cs => skipRow (d + 1) cs
  | d, '}' :: cs => if d ≤ 1 then some cs else skipRow (d - 1) cs
  | d, _ :: cs => skipRow d cs

/-- 1行（`{"名前", nullptr か "シンボル", …}`）を読む -/
def readRow (cs : List Char) : Option (Entry × List Char) := do
  let '{' :: cs := cs | none
  let (name, cs) ← readText (skipBlank cs)
  let ',' :: cs := skipBlank cs | none
  let cs := skipBlank cs
  if cs.take 7 == "nullptr".toList then
    return ({ name, symbol := name }, ← skipRow 1 (cs.drop 7))
  let (symbol, cs) ← readText cs
  return ({ name, symbol }, ← skipRow 1 cs)

/-- 表の全ての行を読む（読めない行があれば、その場所を返す） -/
partial def readRows (cs : List Char) (out : Array Entry := #[]) : Except String (List Entry) :=
  match skipBlank cs with
  | [] => .ok out.toList
  | ',' :: cs => readRows cs out
  | cs => match readRow cs with
    | some (e, rest) => readRows rest (out.push e)
    | none => .error s!"{out.size + 1} 個目の行を読めない: {String.ofList (cs.take 60)}"

def readTable (text : String) : Except String (List Entry) := do readRows (← tableBody text).toList

/-- 行の数を、別の方法で数える（どの行も、可変長かどうかの `true` か `false` で終わる） -/
def countRows (text : String) : Nat := match tableBody text with
  | .error _ => 0
  | .ok body => let tight := String.ofList (body.toList.filter (!·.isWhitespace)); (tight.splitOn ",true}").length + (tight.splitOn ",false}").length - 2

/-- 名前の昇順に並んでいない、または重なる、隣り合う2行（コンパイラは、表を二分探索で引く） -/
def disorder : List Entry → List (String × String)
  | a :: b :: rest => (if a.name < b.name then [] else [(a.name, b.name)]) ++ disorder (b :: rest)
  | _ => []

/-- 表の形の例 -/
def sample : String := "struct BuiltinSig { const char* name; };\ninline constexpr BuiltinSig kBuiltinSigs[] = {\n    {\"__println__\", \"printf\", TypeTag::I32, {TypeTag::Ptr}, 1, true},\n    // 注釈の \"行\"\n    {\"cm_a\",\n     nullptr,\n     TypeTag::Void,\n     {},\n     0,\n     false},\n    {\"cm_b\", nullptr, TypeTag::Ptr, {TypeTag::Ptr, TypeTag::I64}, 2, false},\n};\ninline constexpr int n = 1;\n"

#guard (readTable sample).toOption == some [⟨"__println__", "printf"⟩, ⟨"cm_a", "cm_a"⟩, ⟨"cm_b", "cm_b"⟩]
#guard countRows sample == 3
#guard (readTable (sample.replace "nullptr" "NULL")).toOption.isNone
#guard (readTable "int main() {}").toOption.isNone
#guard disorder [⟨"a", "a"⟩, ⟨"b", "b"⟩, ⟨"c", "c"⟩] == []
#guard disorder [⟨"a", "a"⟩, ⟨"c", "c"⟩, ⟨"b", "b"⟩, ⟨"b", "b"⟩] == [("c", "b"), ("b", "b")]

/-! ## リンカの診断 -/

/-- 名前を囲む引用符を除く -/
def unquote (s : String) : String := String.ofList (s.toList.filter fun c => !['"', '\'', '`', '‘', '’', ',', '.'].contains c)

/-- macOSのシンボルの先頭の `_` を1つ除く -/
def plainName (mac : Bool) (s : String) : String := if mac && s.startsWith "_" then Str.dropFirst s 1 else s

/--
リンカの診断から、定義の無いシンボルの名前を読む。

- macOSの `ld`: `"_名前", referenced from:`
- GNUの `ld`: ``undefined reference to `名前'``
- `lld`: `undefined symbol: 名前`
-/
def undefinedIn (mac : Bool) (output : String) : List String :=
  let names := (output.splitOn "\n").filterMap fun l =>
    if Str.hasSub l "\", referenced from:" then some (plainName mac (unquote (Str.trim (l.splitOn "\", referenced from:").head!)))
    else if Str.hasSub l "undefined reference to " then (l.splitOn "undefined reference to ").getLast?.map fun s => unquote (Str.trim s)
    else if Str.hasSub l "undefined symbol: " then (l.splitOn "undefined symbol: ").getLast?.map fun s => plainName mac (unquote (Str.trim s))
    else none
  names.foldl (fun out n => if out.contains n then out else out ++ [n]) []

#guard undefinedIn true "Undefined symbols for architecture arm64:\n  \"___builtin_array_every\", referenced from:\n      _refs in refs.o\n  \"_cm_b\", referenced from:\n      _refs in refs.o\nld: symbol(s) not found for architecture arm64\n" == ["__builtin_array_every", "cm_b"]
#guard undefinedIn false "/usr/bin/ld: refs.o:(.data.rel.ro+0x0): undefined reference to `__builtin_array_every'\n/usr/bin/ld: refs.o:(.data.rel.ro+0x8): undefined reference to ‘cm_b’\nclang: error: linker command failed with exit code 1\n" == ["__builtin_array_every", "cm_b"]
#guard undefinedIn false "ld.lld: error: undefined symbol: cm_b\n>>> referenced by refs.c\nld.lld: error: undefined symbol: cm_b\n" == ["cm_b"]
#guard undefinedIn true "warning: linker took 11s\n" == []

/-! ## シンボルの一覧（`nm` の出力） -/

/-- 定義のあるシンボルの名前（種類の文字が `U` でないもの） -/
def definedIn (mac : Bool) (output : String) : List String := (output.splitOn "\n").filterMap fun l =>
  match (l.splitOn " ").filter (!·.isEmpty) with
  | [_, kind, name] => if kind == "U" || kind.length != 1 then none else some (plainName mac name)
  | _ => none

#guard definedIn true "0000000100003f50 T _cm_a\n                 U _printf\n0000000100008000 s _refs\n" == ["cm_a", "refs"]
#guard definedIn false "0000000000001139 T cm_a\n                 U printf@GLIBC_2.2.5\n0000000000004010 D table\n" == ["cm_a", "table"]

/-! ## MIRとLLVM IRの中の呼び出し -/

/-- 名前に使う文字 -/
def isNameChar (c : Char) : Bool := c.isAlphanum || c == '_' || c == '.' || c == '$'

/-- 重なりを除く -/
def distinct (names : List String) : List String := (names.foldl (fun (seen : Array String) n => if n.isEmpty || seen.contains n then seen else seen.push n) #[]).toList

/-- MIRの中で呼び出す関数の名前（`fn:` の後） -/
def usedInMir (mir : String) : List String := distinct ((mir.splitOn "fn:").tail.map fun s => String.ofList (s.toList.takeWhile isNameChar))

#guard usedInMir "    _3 = call fn:cm_println_format(const \"{}\", const 1, copy(_1)) -> bb1;\n    call fn:__print__(copy(_2)) -> bb2;\n    call fn:__print__(copy(_4)) -> bb3;\n" == ["cm_println_format", "__print__"]

/-- LLVM IRの、宣言（`declare`）でない行に現れる、`@` の付いた名前（重なりを除く） -/
def usedIn (ir : String) : List String :=
  let lines := (ir.splitOn "\n").filter fun l => !(Str.trim l).startsWith "declare" && l.contains '@'
  distinct (lines.flatMap fun l => (l.splitOn "@").tail.map fun s => String.ofList (s.toList.takeWhile isNameChar))

#guard usedIn "declare i8 @__builtin_array_every(ptr, i64, ptr)\n  %1 = call i8 @__builtin_array_every_i32(ptr %a, i64 3, ptr @is_int)\n  tail call void @cm_println_int(i32 1)\n" == ["__builtin_array_every_i32", "is_int", "cm_println_int"]

end CmVerify.Items.Nat.RtReg01
