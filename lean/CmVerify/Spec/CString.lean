import CmVerify.Spec.Text
import CmVerify.Witness

/-!
# Cの関数との間で受け渡す文字列の内容

根拠にした文書は、`docs/architecture/strings/representation.md` の「落とし穴とケア」である。

- Cの関数との境界では、長さの情報は伝わらず、NULで終わるという約束だけがある
- 埋め込みのNULを含む文字列をCの関数へ渡すと、Cの側からは、最初のNULまでしか見えない

したがって、Cの側から見える内容と、Cの関数が作った文字列の内容は、どちらも、最初のNULの手前までである。
-/

namespace CmVerify.Spec.CString

/-- 最初のNULの手前までの内容 -/
def content (s : String) : String := String.ofList (s.toList.takeWhile (·.toNat != 0))

/-- NULを含まない -/
def Plain (s : String) : Prop := ∀ c ∈ s.toList, (c.toNat != 0) = true

/-- NULを含まない文字列は、そのまま見える -/
theorem content_plain (s : String) (h : Plain s) : content s = s := by
  unfold content
  have e : s.toList.takeWhile (·.toNat != 0) = s.toList := by simpa using List.takeWhile_append_of_pos (l₂ := []) h
  rw [e, String.ofList_toList]

witness content_plain "ab" (by simp [Plain])

/-- 最初のNULの後ろに何があっても、見える内容は変わらない -/
theorem content_cut (a b : String) (h : Plain a) : content (a ++ "\x00" ++ b) = a := by
  unfold content
  have e : (a ++ "\x00" ++ b).toList = a.toList ++ ('\x00' :: b.toList) := by simp [String.toList_append]
  rw [e, List.takeWhile_append_of_pos h, List.takeWhile_cons]
  simp [String.ofList_toList]

witness content_cut "ab" "cd" (by simp [Plain])

/-- 見える内容は、NULを含まない -/
theorem plain_content (s : String) : Plain (content s) := by
  intro c hc
  unfold content at hc
  rw [String.toList_ofList] at hc
  exact List.all_eq_true.1 List.all_takeWhile c hc

witness plain_content "ab" 'a' (by simp [content])

/-- 見える内容を、もう一度渡しても変わらない -/
theorem content_content (s : String) : content (content s) = content s := content_plain _ (plain_content s)

end CmVerify.Spec.CString
