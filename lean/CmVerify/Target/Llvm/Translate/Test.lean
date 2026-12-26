import CmVerify.Str
import CmVerify.Target.Llvm.Parse
import CmVerify.Target.Llvm.Translate

/-!
# ポインタの値の変換の確認

ビルドのときに、短いIRで、読み込みと変換を確かめる。
値を決められない形（ポインタを通した読み書き、`alloca` の場所のアドレスなど）は、変換が失敗しなければならない。
変換が通ると、証明が誤った前提の上で通ってしまう。
-/

namespace CmVerify.Llvm.Translate.Test

open CmVerify CmVerify.Llvm

-- 添字は符号つきの整数として、ポインタの幅へ広げる
#guard gepAddr 1000#64 8 3#64 == 1024#64
#guard gepAddr 1000#64 8 0xff#8 == 992#64
#guard gepAddr 1000#64 1 200#64 == 1200#64
-- アドレスの計算は、2の補数で折り返す
#guard gepAddr 0#64 4 0xffffffffffffffff#64 == 0xfffffffffffffffc#64
#guard gepAddr 0xfffffffffffffffc#64 4 1#64 == 0#64
#guard gepAddr 1000#64 16 0x1000000000000001#64 == 1016#64

/-- IRのテキストの関数 `@f` を変換する（読めない関数があれば、その理由を返す） -/
def convert (lines : List String) : Except String Result :=
  let (m, bad) := Parse.parseModule ("\n".intercalate lines)
  match bad with
  | (_, why) :: _ => .error why
  | [] => translate m "f"

/-- 命令が1つのブロックだけの関数 `@f` -/
def func (ret params : String) (body : List String) : List String :=
  [s!"define internal {ret} @f({params}) \{", "entry:"] ++ body.map ("  " ++ ·) ++ ["}"]

/-- 変換でき、書き出した定義に文字列が全て含まれる -/
def gives (lines : List String) (has : List String) : Bool :=
  match convert lines with
  | .ok r => has.all (Str.hasSub r.defs ·)
  | .error _ => false

/-- 変換が失敗し、理由に文字列が含まれる -/
def refuses (lines : List String) (why : String) : Bool :=
  match convert lines with
  | .ok _ => false
  | .error e => Str.hasSub e why

/-- 仮引数の幅と、戻り値の幅 -/
def widths (lines : List String) : Option (List Nat × Nat) :=
  match convert lines with
  | .ok r => some (r.params.map (·.2), r.retW)
  | .error _ => none

/-- ポインタを `long` の要素の単位で進める関数（最適化の無い形） -/
def advance : List String :=
  func "ptr" "ptr %arg0, i8 %arg1" [
    "%slot = alloca ptr, align 8",
    "store ptr %arg0, ptr %slot, align 8",
    "%load = load ptr, ptr %slot, align 8",
    "%wide = zext i8 %arg1 to i64",
    "%scaled = mul i64 %wide, 8",
    "%moved = getelementptr i8, ptr %load, i64 %scaled",
    "ret ptr %moved"]

-- ポインタの仮引数と戻り値は、64ビットの値になる
#guard widths advance == some ([64, 8], 64)
#guard gives advance ["(a_arg0 : BitVec 64) (a_arg1 : BitVec 8)", "(Llvm.gepAddr "]

-- 添字1つ分の大きさは、書かれた型で決まる
#guard gives (func "ptr" "ptr %p, i64 %n" ["%q = getelementptr i64, ptr %p, i64 %n", "ret ptr %q"]) ["(Llvm.gepAddr a_p 8 a_n)"]
#guard gives (func "ptr" "ptr %p, i32 %n" ["%q = getelementptr i16, ptr %p, i32 %n", "ret ptr %q"]) ["(Llvm.gepAddr a_p 2 a_n)"]
#guard gives (func "ptr" "ptr %p, i64 %n" ["%q = getelementptr ptr, ptr %p, i64 %n", "ret ptr %q"]) ["(Llvm.gepAddr a_p 8 a_n)"]

-- 整数との変換は、ゼロ拡張か切り詰めになる
#guard gives (func "i64" "ptr %p" ["%n = ptrtoint ptr %p to i64", "ret i64 %n"]) ["(BitVec.setWidth 64 a_p)"]
#guard gives (func "i32" "ptr %p" ["%n = ptrtoint ptr %p to i32", "ret i32 %n"]) ["(BitVec.setWidth 32 a_p)"]
#guard gives (func "ptr" "i32 %n" ["%p = inttoptr i32 %n to ptr", "ret ptr %p"]) ["(BitVec.setWidth 64 a_n)"]

-- ポインタの比較は、アドレスを符号なしの整数として比べる
#guard gives (func "i1" "ptr %p" ["%c = icmp eq ptr %p, null", "ret i1 %c"]) ["(a_p == 0#64)"]
#guard gives (func "i1" "ptr %p, ptr %q" ["%c = icmp ult ptr %p, %q", "ret i1 %c"]) ["(BitVec.ult a_p a_q)"]

-- 書いていない場所から読んだポインタは poison になり、そのまま返すと `bad` が真になる
#guard gives (func "ptr" "" ["%slot = alloca ptr, align 8", "%p = load ptr, ptr %slot, align 8", "ret ptr %p"]) ["let p1 := true; p1"]

-- 併合された関数の呼び出しへ、ポインタを渡す
#guard gives
  (["define internal ptr @g(ptr readnone %p, i64 %n) {", "entry:", "  %q = getelementptr i8, ptr %p, i64 %n", "  ret ptr %q", "}"] ++
    func "ptr" "ptr readnone %0, i64 %1" ["%3 = tail call ptr @g(ptr readnone %0, i64 %1)", "ret ptr %3"])
  ["(Llvm.gepAddr a_0 1 a_1)"]

-- ポインタを通した読み書きは、メモリの中身を扱わないので、変換しない
#guard refuses (func "i64" "ptr %p" ["%v = load i64, ptr %p, align 8", "ret i64 %v"]) "alloca 以外からの load"
#guard refuses (func "i64" "ptr %p" ["store i64 1, ptr %p, align 8", "ret i64 0"]) "alloca 以外への store"

/-- `alloca` の場所を1つ取ってから続ける関数 -/
def withSlot (ret : String) (body : List String) : List String :=
  func ret "" (["%slot = alloca i64, align 8", "store i64 1, ptr %slot, align 8"] ++ body)

-- `alloca` の場所のアドレスは、値を決められない
#guard refuses (withSlot "ptr" ["ret ptr %slot"]) "関数の戻り値"
#guard refuses (withSlot "i64" ["%n = ptrtoint ptr %slot to i64", "ret i64 %n"]) "値として使う形"
#guard refuses (withSlot "ptr" ["%p = getelementptr i8, ptr %slot, i64 8", "ret ptr %p"]) "値として使う形"
#guard refuses (withSlot "i1" ["%c = icmp eq ptr %slot, null", "ret i1 %c"]) "値として使う形"
#guard refuses
  (withSlot "i64" ["%box = alloca ptr, align 8", "store ptr %slot, ptr %box, align 8", "%p = load ptr, ptr %box, align 8", "%v = load i64, ptr %p, align 8", "ret i64 %v"])
  "整数でない値の load"
-- 呼び出した関数が、渡した場所を書き換えることがある
#guard refuses
  (["define internal void @g(ptr %p) {", "entry:", "  store i64 2, ptr %p, align 8", "  ret void", "}"] ++
    withSlot "i64" ["call void @g(ptr %slot)", "%v = load i64, ptr %slot, align 8", "ret i64 %v"])
  "関数の実引数"

-- 領域の範囲が条件になる形と、大きさの分からない型の形
#guard refuses (func "ptr" "ptr %p, i64 %n" ["%q = getelementptr inbounds i8, ptr %p, i64 %n", "ret ptr %q"]) "inbounds の付いた getelementptr"
#guard refuses (func "ptr" "ptr %p, i64 %n" ["%q = getelementptr %Point, ptr %p, i64 %n", "ret ptr %q"]) "大きさが分からない"
#guard refuses (func "ptr" "ptr %p, i64 %n" ["%q = getelementptr [4 x i32], ptr %p, i64 0, i64 %n", "ret ptr %q"]) "対応していない命令"

-- 値の条件を付ける属性は、条件に合わない値を poison にする
#guard refuses (func "ptr" "ptr nonnull %p" ["ret ptr %p"]) "値の条件を付ける属性"
#guard refuses (func "nonnull ptr" "ptr %p" ["ret ptr %p"]) "値の条件を付ける属性"
#guard refuses
  (["define internal i64 @g(ptr %p) {", "entry:", "  ret i64 0", "}"] ++ func "i64" "ptr %p" ["%v = call i64 @g(ptr nonnull %p)", "ret i64 %v"])
  "対応していない命令"
#guard refuses
  (["define internal ptr @g(ptr %p) {", "entry:", "  ret ptr %p", "}"] ++ func "ptr" "ptr %p" ["%q = call nonnull ptr @g(ptr %p)", "ret ptr %q"])
  "対応していない命令"
#guard refuses
  (func "ptr" "ptr %p" ["%slot = alloca ptr, align 8", "store ptr %p, ptr %slot, align 8", "%q = load ptr, ptr %slot, align 8, !nonnull !0", "ret ptr %q"])
  "対応していない命令"
-- 定数のアドレスに付いた属性は、条件に合うことが分かっている
#guard gives
  (["@msg = private constant [3 x i8] c\"hi\\00\""] ++
    func "i64" "" ["%v = tail call i32 @puts(ptr nonnull dereferenceable(1) @msg)", "ret i64 0"])
  ["1#8"]

-- 条件に合わないと poison になる指定のうち、扱わないものは、読み飛ばさない
#guard refuses (func "i32" "i32 %a, i32 %b" ["%c = or disjoint i32 %a, %b", "ret i32 %c"]) "対応していない命令"
#guard refuses (func "i64" "i32 %a" ["%b = zext nneg i32 %a to i64", "ret i64 %b"]) "対応していない命令"
#guard refuses (func "i32" "i64 %a" ["%b = trunc nsw i64 %a to i32", "ret i32 %b"]) "対応していない命令"

end CmVerify.Llvm.Translate.Test
