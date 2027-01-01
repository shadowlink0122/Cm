/-!
# 文字列の小さな補助関数

Leanの版によって `String` の関数の戻り値の型が変わるので、`List Char` を通して書く。
-/

namespace CmVerify.Str

/-- 前後の空白を除く -/
def trim (s : String) : String :=
  String.ofList ((s.toList.dropWhile Char.isWhitespace).reverse.dropWhile Char.isWhitespace).reverse

/-- 先頭の `n` 文字を除く -/
def dropFirst (s : String) (n : Nat) : String := String.ofList (s.toList.drop n)

/-- 末尾の `n` 文字を除く -/
def dropLast (s : String) (n : Nat) : String := String.ofList (s.toList.take (s.length - n))

/-- `sub` を含むかどうか -/
def hasSub (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- 区切りで分け、前後の空白を除き、空のものを捨てる -/
def splitTrim (s sep : String) : List String :=
  ((s.splitOn sep).map trim).filter (!·.isEmpty)

/-- `n` 桁になるまで左を `c` で埋める -/
def padLeft (s : String) (n : Nat) (c : Char := ' ') : String :=
  String.ofList (List.replicate (n - s.length) c) ++ s

/-- `n` 桁になるまで右を空白で埋める -/
def padRight (s : String) (n : Nat) : String :=
  s ++ String.ofList (List.replicate (n - s.length) ' ')

end CmVerify.Str
