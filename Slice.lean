namespace Slice

def posrelat (pos n : Int) : Int := if pos ≥ 0 then pos else if pos < -n then 0 else n + pos + 1

def posrelatI (pos n : Int) : Int := if pos > 0 then pos else if pos = 0 then 1 else if pos < -n then 1 else n + pos + 1

def getendpos (pos n : Int) : Int := if pos > n then n else if pos ≥ 0 then pos else if pos < -n then 0 else n + pos + 1

def strRange (i j n : Int) : Int × Int := (posrelatI i n, getendpos j n)

def tableRange (i j n : Int) : Int × Int := (max (posrelat i n) 1, min (posrelat j n) n)

def utf8Range (i j n : Int) : Int × Int :=
  (if i < 0 then (if i < -n then 1 else n + i + 1) else if i = 0 then 1 else i,
   if j < 0 then (if j < -n then 0 else n + j + 1) else if j > n then n else j)

theorem table_eq_str (i j n : Int) (hn : 0 ≤ n) : tableRange i j n = strRange i j n := by
  simp only [tableRange, strRange, posrelat, posrelatI, getendpos, Int.max_def, Int.min_def, Prod.mk.injEq]
  constructor <;> (repeat' split) <;> omega

theorem utf8_eq_str (i j n : Int) (hn : 0 ≤ n) : utf8Range i j n = strRange i j n := by
  simp only [utf8Range, strRange, posrelatI, getendpos, Prod.mk.injEq]
  constructor <;> (repeat' split) <;> omega

theorem str_bounds (i j n : Int) (hn : 0 ≤ n) : 1 ≤ (strRange i j n).1 ∧ 0 ≤ (strRange i j n).2 ∧ (strRange i j n).2 ≤ n := by
  simp only [strRange, posrelatI, getendpos]
  refine ⟨?_, ?_, ?_⟩ <;> (repeat' split) <;> omega

def sub {α : Type} (l : List α) (i j : Int) : List α :=
  if (strRange i j l.length).1 ≤ (strRange i j l.length).2 then (l.drop ((strRange i j l.length).1 - 1).toNat).take ((strRange i j l.length).2 - (strRange i j l.length).1 + 1).toNat else []

theorem sub_length {α : Type} (l : List α) (i j : Int) : (sub l i j).length = ((strRange i j l.length).2 - (strRange i j l.length).1 + 1).toNat := by
  have := str_bounds i j l.length (by omega)
  unfold sub
  split
  · simp only [List.length_take, List.length_drop]; omega
  · simp only [List.length_nil]; omega

theorem str_all (n : Int) (hn : 0 ≤ n) : strRange 1 (-1) n = (1, n) := by
  simp only [strRange, posrelatI, getendpos, Prod.mk.injEq]
  constructor <;> (repeat' split) <;> omega

theorem sub_all {α : Type} (l : List α) : sub l 1 (-1) = l := by
  unfold sub
  rw [str_all _ (by omega)]
  split
  · have e : ((l.length : Int) - 1 + 1).toNat = l.length := by omega
    simp only [e, Int.sub_self, Int.toNat_zero, List.drop_zero, List.take_length]
  · exact (List.eq_nil_of_length_eq_zero (by omega)).symm

def swap {α : Type} (f : Int → α) (i j : Int) : Int → α := fun k => if k = i then f j else if k = j then f i else f k

def loop {α : Type} (f : Int → α) (i j : Int) : Int → α := if i < j then loop (swap f i j) (i + 1) (j - 1) else f
termination_by (j - i).toNat
decreasing_by omega

theorem loop_spec {α : Type} (f : Int → α) (i j k : Int) : loop f i j k = if i ≤ k ∧ k ≤ j then f (i + j - k) else f k := by
  unfold loop
  split
  · rw [loop_spec]
    unfold swap
    (repeat' split) <;> first | rfl | (congr 1; omega) | omega
  · split
    · congr 1; omega
    · rfl
termination_by (j - i).toNat
decreasing_by omega

theorem loop_twice {α : Type} (f : Int → α) (i j : Int) : loop (loop f i j) i j = f := by
  funext k
  rw [loop_spec, loop_spec, loop_spec]
  (repeat' split) <;> first | rfl | (congr 1; omega) | omega

def reverse {α : Type} (f : Int → α) (i j n : Int) : Int → α := loop f (tableRange i j n).1 (tableRange i j n).2

theorem reverse_spec {α : Type} (f : Int → α) (i j n k : Int) (hn : 0 ≤ n) : reverse f i j n k = if (strRange i j n).1 ≤ k ∧ k ≤ (strRange i j n).2 then f ((strRange i j n).1 + (strRange i j n).2 - k) else f k := by
  unfold reverse
  rw [table_eq_str i j n hn, loop_spec]

theorem reverse_outside {α : Type} (f : Int → α) (i j n k : Int) (hn : 0 ≤ n) (hk : k < 1 ∨ n < k) : reverse f i j n k = f k := by
  have := str_bounds i j n hn
  rw [reverse_spec f i j n k hn]
  split
  · omega
  · rfl

theorem reverse_twice {α : Type} (f : Int → α) (i j n : Int) : reverse (reverse f i j n) i j n = f := by
  unfold reverse
  exact loop_twice f _ _

end Slice
