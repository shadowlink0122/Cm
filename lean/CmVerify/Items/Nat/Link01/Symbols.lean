import CmVerify.Str
import CmVerify.Gen.Basic

/-!
# `NAT-LINK-01` で使う、道具の出力の読み取り

- `nm` の出力から、ランタイムが定義する関数の名前を取り出す
- リンカの診断から、見つからなかったシンボルと、機械に無いライブラリを取り出す

macOSのリンカと、Linuxのリンカ（GNU ldとlld）の、両方の形を読む。
-/

namespace CmVerify.Items.Nat.Link01

/-- Cmのプログラムで、外部関数として宣言できる名前（C++の修飾された名前と、処理系の補助の名前は、`_` で始まるので外れる） -/
def declarable (name : String) : Bool :=
  (name.toList.head?.map Char.isAlpha).getD false && name.toList.all fun c => c.isAlphanum || c == '_'

/-- `nm -g` の出力から、外から見える、定義済みの関数の名前を取り出す（macOSでは、名前の先頭に `_` が1つ付く） -/
def functionsOf (mac : Bool) (output : String) : List String :=
  Gen.dedup <| ((output.splitOn "\n").filterMap fun line =>
    match Str.splitTrim line " " with
    | [_, "T", name] => some (if mac then Str.dropFirst name 1 else name)
    | _ => none).filter declarable

#guard functionsOf true "a.a(b.o):\n0000000000000010 T _cm_buf_get\n                 U _malloc\n0000000000000020 t _helper\n0000000000000030 T __ZN3abcEv\n0000000000000040 S _table\n" == ["cm_buf_get"]
#guard functionsOf false "\nb.o:\n0000000000000010 T cm_buf_get\n                 U malloc\n0000000000000030 T _ZN3abcEv\n0000000000000000 V DW.ref.x\n" == ["cm_buf_get"]

/-- 引用符で囲まれた、最初の部分 -/
def quoted (line opening closing : String) : Option String :=
  match line.splitOn opening with
  | _ :: rest :: _ => match rest.splitOn closing with
    | name :: _ :: _ => some name
    | _ => none
  | _ => none

/--
リンカが見つけられなかったシンボルの名前。

- macOS: `  "_cm_buf_get", referenced from:`
- GNU ld: ``undefined reference to `cm_buf_get'``
- lld: `undefined symbol: cm_buf_get`
-/
def undefinedOf (output : String) : List String :=
  Gen.dedup <| (output.splitOn "\n").filterMap fun line =>
    if Str.hasSub line "referenced from:" then (quoted line "\"_" "\"")
    else if Str.hasSub line "undefined reference to" then quoted line "`" "'"
    else if Str.hasSub line "undefined symbol: " then some (Str.trim ((line.splitOn "undefined symbol: ").getLastD ""))
    else none

#guard undefinedOf "Undefined symbols for architecture arm64:\n  \"_cm_buf_get\", referenced from:\n      _main in p.o\nld: symbol(s) not found for architecture arm64\n" == ["cm_buf_get"]
#guard undefinedOf "/usr/bin/ld: p.o: in function `main':\np.cm:(.text+0x1c): undefined reference to `cm_buf_get'\nclang: error: linker command failed\n" == ["cm_buf_get"]
#guard undefinedOf "ld.lld: error: undefined symbol: cm_buf_get\n>>> referenced by p.cm\n" == ["cm_buf_get"]
#guard undefinedOf "error: Type mismatch\n" == []

/--
機械に無いライブラリの名前。

- macOS: `ld: library 'ssl' not found`、`ld: library not found for -lssl`
- GNU ld: `cannot find -lssl`、lld: `unable to find library -lssl`
-/
def absentLibraries (output : String) : List String :=
  Gen.dedup <| (output.splitOn "\n").filterMap fun line =>
    if Str.hasSub line "library '" && Str.hasSub line "not found" then quoted line "library '" "'"
    else (["library not found for -l", "cannot find -l", "unable to find library -l"].findSome? fun key =>
      match line.splitOn key with
      | _ :: rest :: _ => some (String.ofList (rest.toList.takeWhile fun c => c.isAlphanum || c == '_' || c == '-' || c == '.'))
      | _ => none)

#guard absentLibraries "ld: library 'ssl' not found\nclang++: error: linker command failed\n" == ["ssl"]
#guard absentLibraries "ld: library not found for -lssl\n" == ["ssl"]
#guard absentLibraries "/usr/bin/ld: cannot find -lssl: No such file or directory\n/usr/bin/ld: cannot find -lcrypto\n" == ["ssl", "crypto"]
#guard absentLibraries "Undefined symbols for architecture arm64:\n" == []

/-- 引数の数の違いの診断から、正しい引数の数を読む（コンパイラが、引数の数を知っているランタイムの関数に出る） -/
def takes (output : String) : Option Nat :=
  match output.splitOn "but the function takes " with
  | _ :: rest :: _ => (String.ofList (rest.toList.takeWhile Char.isDigit)).toNat?
  | _ => none

#guard takes "error: call to 'cm_buf_get' passes 0 argument(s), but the function takes 2 parameter(s); the callee" == some 2
#guard takes "error: Type mismatch\n" == none

/-- リンカを呼ぶ行から、ランタイムのライブラリの場所を読む（必ずリンクされる `cm_runtime.o` のあるフォルダ） -/
def runtimeFolder (output : String) : Option String :=
  match output.splitOn "/cm_runtime.o" with
  | front :: rest :: _ =>
    let stop : Char → Bool := if rest.startsWith "\"" then (· == '"') else Char.isWhitespace
    some (String.ofList (front.toList.reverse.takeWhile (!stop ·)).reverse)
  | _ => none

#guard runtimeFolder " \"/usr/bin/ld\" -o a a.o /x/build/lib/cm_runtime.o -lSystem\n" == some "/x/build/lib"
#guard runtimeFolder " \"/usr/bin/ld\" -o a a.o \"/x y/lib/cm_runtime.o\"\n" == some "/x y/lib"
#guard runtimeFolder "ld: warning\n" == none

end CmVerify.Items.Nat.Link01
