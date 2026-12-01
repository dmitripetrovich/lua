namespace Msgpack

def be : Nat → Nat → List Nat
  | 0, _ => []
  | k + 1, n => be k (n / 256) ++ [n % 256]

def unbeAux : Nat → List Nat → Nat
  | a, [] => a
  | a, b :: bs => unbeAux (a * 256 + b) bs

def unbe (l : List Nat) : Nat := unbeAux 0 l

def field (k : Nat) (rest : List Nat) : Option Nat :=
  if k ≤ rest.length then some (unbe (rest.take k)) else none

def bytes (l : List Nat) : Prop := ∀ x ∈ l, x < 256

theorem length_be (k n : Nat) : (be k n).length = k := by
  induction k generalizing n with
  | zero => rfl
  | succ k ih => simp [be, ih]

theorem be_bytes (k n : Nat) : bytes (be k n) := by
  induction k generalizing n with
  | zero => intro x hx; simp [be] at hx
  | succ k ih =>
    intro x hx
    simp only [be, List.mem_append, List.mem_singleton] at hx
    rcases hx with hx | hx
    · exact ih _ x hx
    · omega

theorem unbeAux_append (a : Nat) (xs : List Nat) (b : Nat) : unbeAux a (xs ++ [b]) = unbeAux a xs * 256 + b := by
  induction xs generalizing a with
  | nil => rfl
  | cons x xs ih => exact ih _

theorem unbe_be (k n : Nat) : unbe (be k n) = n % 256 ^ k := by
  induction k generalizing n with
  | zero => simp [be, unbe, unbeAux, Nat.mod_one]
  | succ k ih =>
    simp only [be, unbe, unbeAux_append] at *
    rw [ih, Nat.pow_succ, Nat.mul_comm (256 ^ k) 256, Nat.mod_mul]
    omega

theorem unbeAux_lt (a : Nat) (l : List Nat) (h : bytes l) : unbeAux a l < (a + 1) * 256 ^ l.length := by
  induction l generalizing a with
  | nil => simp [unbeAux]
  | cons b bs ih =>
    have hb : b < 256 := h b (by simp)
    have ht : bytes bs := fun x hx => h x (by simp [hx])
    have step := ih (a * 256 + b) ht
    have le : (a * 256 + b + 1) * 256 ^ bs.length ≤ (a + 1) * 256 * 256 ^ bs.length := Nat.mul_le_mul_right _ (by omega)
    simp only [unbeAux, List.length_cons, Nat.pow_succ]
    rw [Nat.mul_comm (256 ^ bs.length) 256, ← Nat.mul_assoc]
    omega

theorem field_be (k x : Nat) (rest : List Nat) : field k (be k x ++ rest) = some (x % 256 ^ k) := by
  have hl := length_be k x
  have ht : (be k x ++ rest).take k = be k x := by rw [List.take_append_of_le_length (by omega), List.take_of_length_le (by omega)]
  simp only [field, List.length_append, ht, unbe_be]
  rw [ite_eq_left (by omega)]

theorem field_lt {k u : Nat} {rest : List Nat} (hr : bytes rest) (h : field k rest = some u) : u < 256 ^ k := by
  unfold field at h
  split at h
  · rename_i hk
    simp only [Option.some.injEq] at h
    subst h
    have hb : bytes (rest.take k) := fun x hx => hr x (List.mem_of_mem_take hx)
    have := unbeAux_lt 0 _ hb
    rw [List.length_take, Nat.min_eq_left hk] at this
    simpa [unbe] using this
  · simp at h

def signed (half : Nat) (u : Nat) : Int := if u < half then u else (u : Int) - 2 * half

def negative (v : Int) : List Nat :=
  if v < -0x80000000 then 0xd3 :: be 8 (v % 0x10000000000000000).toNat
  else if v < -0x8000 then 0xd2 :: be 4 (v % 0x100000000).toNat
  else if v < -0x80 then 0xd1 :: be 2 (v % 0x10000).toNat
  else 0xd0 :: be 1 (v % 0x100).toNat

def unsigned (v : Nat) : List Nat :=
  if v < 0x80 then [v]
  else if v < 0x100 then 0xcc :: be 1 v
  else if v < 0x10000 then 0xcd :: be 2 v
  else if v < 0x100000000 then 0xce :: be 4 v
  else 0xcf :: be 8 v

def encodeInt (v : Int) : List Nat :=
  if v < -32 then negative v
  else if v < 0x80 then [(v % 0x100).toNat]
  else unsigned v.toNat

def encodeSint (v : Int) : List Nat :=
  if v < -32 then negative v
  else if v < 0x80 then [(v % 0x100).toNat]
  else if v < 0x8000 then 0xd1 :: be 2 v.toNat
  else if v < 0x80000000 then 0xd2 :: be 4 v.toNat
  else 0xd3 :: be 8 v.toNat

def decode : List Nat → Option (Int × Nat)
  | [] => none
  | b :: rest =>
    if b < 0x80 then some (b, 1)
    else if 0xe0 ≤ b ∧ b < 0x100 then some ((b : Int) - 0x100, 1)
    else if b = 0xcc then (field 1 rest).map fun (u : Nat) => ((u : Int), 2)
    else if b = 0xcd then (field 2 rest).map fun (u : Nat) => ((u : Int), 3)
    else if b = 0xce then (field 4 rest).map fun (u : Nat) => ((u : Int), 5)
    else if b = 0xcf then (field 8 rest).map fun (u : Nat) => ((u : Int), 9)
    else if b = 0xd0 then (field 1 rest).map fun (u : Nat) => (signed 0x80 u, 2)
    else if b = 0xd1 then (field 2 rest).map fun (u : Nat) => (signed 0x8000 u, 3)
    else if b = 0xd2 then (field 4 rest).map fun (u : Nat) => (signed 0x80000000 u, 5)
    else if b = 0xd3 then (field 8 rest).map fun (u : Nat) => (signed 0x8000000000000000 u, 9)
    else none

def isInt64 (v : Int) : Prop := -0x8000000000000000 ≤ v ∧ v < 0x8000000000000000

def intLength (v : Int) : Nat :=
  if v < -0x80000000 then 9 else if v < -0x8000 then 5 else if v < -0x80 then 3 else if v < -32 then 2
  else if v < 0x80 then 1 else if v < 0x100 then 2 else if v < 0x10000 then 3 else if v < 0x100000000 then 5 else 9

def sintLength (v : Int) : Nat :=
  if v < -0x80000000 then 9 else if v < -0x8000 then 5 else if v < -0x80 then 3 else if v < -32 then 2
  else if v < 0x80 then 1 else if v < 0x8000 then 3 else if v < 0x80000000 then 5 else 9

theorem dec_cc (x : Nat) (rest : List Nat) : decode (0xcc :: (be 1 x ++ rest)) = some (((x % 0x100 : Nat) : Int), 2) := by simp [decode, field_be]
theorem dec_cd (x : Nat) (rest : List Nat) : decode (0xcd :: (be 2 x ++ rest)) = some (((x % 0x10000 : Nat) : Int), 3) := by simp [decode, field_be]
theorem dec_ce (x : Nat) (rest : List Nat) : decode (0xce :: (be 4 x ++ rest)) = some (((x % 0x100000000 : Nat) : Int), 5) := by simp [decode, field_be]
theorem dec_cf (x : Nat) (rest : List Nat) : decode (0xcf :: (be 8 x ++ rest)) = some (((x % 0x10000000000000000 : Nat) : Int), 9) := by simp [decode, field_be]
theorem dec_d0 (x : Nat) (rest : List Nat) : decode (0xd0 :: (be 1 x ++ rest)) = some (signed 0x80 (x % 0x100), 2) := by simp [decode, field_be]
theorem dec_d1 (x : Nat) (rest : List Nat) : decode (0xd1 :: (be 2 x ++ rest)) = some (signed 0x8000 (x % 0x10000), 3) := by simp [decode, field_be]
theorem dec_d2 (x : Nat) (rest : List Nat) : decode (0xd2 :: (be 4 x ++ rest)) = some (signed 0x80000000 (x % 0x100000000), 5) := by simp [decode, field_be]
theorem dec_d3 (x : Nat) (rest : List Nat) : decode (0xd3 :: (be 8 x ++ rest)) = some (signed 0x8000000000000000 (x % 0x10000000000000000), 9) := by simp [decode, field_be]

theorem dec_fix (v : Int) (h1 : -32 ≤ v) (h2 : v < 0x80) (rest : List Nat) : decode ([(v % 0x100).toNat] ++ rest) = some (v, 1) := by
  simp only [List.cons_append, List.nil_append, decode]
  by_cases a : (v % 0x100).toNat < 0x80
  · rw [ite_eq_left a]; congr 2; omega
  · rw [ite_eq_right a, ite_eq_left (by omega)]; congr 2; omega

theorem dec_negative (v : Int) (h : v < -32) (hv : isInt64 v) (rest : List Nat) : decode (negative v ++ rest) = some (v, intLength v) := by
  unfold isInt64 at hv
  unfold negative intLength
  by_cases a : v < -0x80000000
  · simp only [a, ite_true, List.cons_append, dec_d3, signed]; congr 2; split <;> omega
  by_cases b : v < -0x8000
  · simp only [a, b, ite_true, ite_false, List.cons_append, dec_d2, signed]; congr 2; split <;> omega
  by_cases c : v < -0x80
  · simp only [a, b, c, ite_true, ite_false, List.cons_append, dec_d1, signed]; congr 2; split <;> omega
  · simp only [a, b, c, h, ite_true, ite_false, List.cons_append, dec_d0, signed]; congr 2; split <;> omega

theorem decode_encodeInt (v : Int) (hv : isInt64 v) (rest : List Nat) : decode (encodeInt v ++ rest) = some (v, intLength v) := by
  by_cases a : v < -32
  · unfold encodeInt; rw [ite_eq_left a]; exact dec_negative v a hv rest
  unfold isInt64 at hv
  unfold encodeInt unsigned intLength
  simp only [a, ite_false, show ¬ v < -0x80000000 by omega, show ¬ v < -0x8000 by omega, show ¬ v < -0x80 by omega]
  by_cases b : v < 0x80
  · simp only [b, ite_true, dec_fix v (by omega) b]
  by_cases c : v < 0x100
  · simp only [b, c, ite_true, ite_false, show ¬ v.toNat < 0x80 by omega, show v.toNat < 0x100 by omega, List.cons_append, dec_cc]; congr 2; omega
  by_cases d : v < 0x10000
  · simp only [b, c, d, ite_true, ite_false, show ¬ v.toNat < 0x80 by omega, show ¬ v.toNat < 0x100 by omega, show v.toNat < 0x10000 by omega, List.cons_append, dec_cd]; congr 2; omega
  by_cases e : v < 0x100000000
  · simp only [b, c, d, e, ite_true, ite_false, show ¬ v.toNat < 0x80 by omega, show ¬ v.toNat < 0x100 by omega, show ¬ v.toNat < 0x10000 by omega, show v.toNat < 0x100000000 by omega, List.cons_append, dec_ce]; congr 2; omega
  · simp only [b, c, d, e, ite_false, show ¬ v.toNat < 0x80 by omega, show ¬ v.toNat < 0x100 by omega, show ¬ v.toNat < 0x10000 by omega, show ¬ v.toNat < 0x100000000 by omega, List.cons_append, dec_cf]; congr 2; omega

theorem decode_encodeSint (v : Int) (hv : isInt64 v) (rest : List Nat) : decode (encodeSint v ++ rest) = some (v, sintLength v) := by
  by_cases a : v < -32
  · unfold encodeSint; rw [ite_eq_left a, dec_negative v a hv rest]
    unfold intLength sintLength
    by_cases p : v < -0x80000000 <;> by_cases q : v < -0x8000 <;> by_cases r : v < -0x80 <;> simp [p, q, r, a]
  unfold isInt64 at hv
  unfold encodeSint sintLength
  simp only [a, ite_false, show ¬ v < -0x80000000 by omega, show ¬ v < -0x8000 by omega, show ¬ v < -0x80 by omega]
  by_cases b : v < 0x80
  · simp only [b, ite_true, dec_fix v (by omega) b]
  by_cases c : v < 0x8000
  · simp only [b, c, ite_true, ite_false, List.cons_append, dec_d1, signed]; congr 2; split <;> omega
  by_cases d : v < 0x80000000
  · simp only [b, c, d, ite_true, ite_false, List.cons_append, dec_d2, signed]; congr 2; split <;> omega
  · simp only [b, c, d, ite_false, List.cons_append, dec_d3, signed]; congr 2; split <;> omega

theorem map_some {α β : Type} {f : α → β} {o : Option α} {y : β} (h : o.map f = some y) : ∃ x, o = some x ∧ f x = y := by
  cases o <;> simp_all

theorem decode_bytes {b : Nat} {rest : List Nat} (h : bytes (b :: rest)) : b < 256 ∧ bytes rest :=
  ⟨h b (by simp), fun x hx => h x (by simp [hx])⟩

theorem intLength_bound (v : Int) : intLength v ≤ 9 ∧ (-0x80000000 ≤ v → v < 0x100000000 → intLength v ≤ 5) ∧ (-0x8000 ≤ v → v < 0x10000 → intLength v ≤ 3) ∧ (-0x80 ≤ v → v < 0x100 → intLength v ≤ 2) ∧ (-32 ≤ v → v < 0x80 → intLength v ≤ 1) := by
  refine ⟨?_, ?_, ?_, ?_, ?_⟩ <;> unfold intLength <;> (repeat' split) <;> omega

theorem sintLength_bound (v : Int) : sintLength v ≤ 9 ∧ (-0x80000000 ≤ v → v < 0x80000000 → sintLength v ≤ 5) ∧ (-0x8000 ≤ v → v < 0x8000 → sintLength v ≤ 3) ∧ (-0x80 ≤ v → v < 0x80 → sintLength v ≤ 2) ∧ (-32 ≤ v → v < 0x80 → sintLength v ≤ 1) := by
  refine ⟨?_, ?_, ?_, ?_, ?_⟩ <;> unfold sintLength <;> (repeat' split) <;> omega

theorem intLength_min (b : Nat) (rest : List Nat) (v : Int) (n : Nat) (hb : bytes (b :: rest)) (h : decode (b :: rest) = some (v, n)) : intLength v ≤ n := by
  obtain ⟨hb0, hr⟩ := decode_bytes hb
  have B := intLength_bound v
  simp only [decode] at h
  repeat' split at h
  all_goals first
    | (simp only [Option.some.injEq, Prod.mk.injEq] at h; omega)
    | (obtain ⟨u, hu, hv⟩ := map_some h; simp only [Prod.mk.injEq] at hv; have hl := field_lt hr hu; simp only [Nat.reducePow] at hl; (try unfold signed at hv); (try split at hv) <;> omega)
    | simp at h

theorem sintLength_min (b : Nat) (rest : List Nat) (v : Int) (n : Nat) (hb : bytes (b :: rest)) (hs : b < 0xcc ∨ 0xd0 ≤ b) (h : decode (b :: rest) = some (v, n)) : sintLength v ≤ n := by
  obtain ⟨hb0, hr⟩ := decode_bytes hb
  have B := sintLength_bound v
  simp only [decode] at h
  repeat' split at h
  all_goals first
    | omega
    | (simp only [Option.some.injEq, Prod.mk.injEq] at h; omega)
    | (obtain ⟨u, hu, hv⟩ := map_some h; simp only [Prod.mk.injEq] at hv; have hl := field_lt hr hu; simp only [Nat.reducePow] at hl; (try unfold signed at hv); (try split at hv) <;> omega)
    | simp at h

theorem encodeInt_bytes (v : Int) : bytes (encodeInt v) := by
  intro x hx
  unfold encodeInt negative unsigned at hx
  repeat' split at hx
  all_goals simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
  all_goals first | omega | (rcases hx with rfl | hx <;> first | omega | exact be_bytes _ _ x hx)

theorem encodeSint_bytes (v : Int) : bytes (encodeSint v) := by
  intro x hx
  unfold encodeSint negative at hx
  repeat' split at hx
  all_goals simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
  all_goals first | omega | (rcases hx with rfl | hx <;> first | omega | exact be_bytes _ _ x hx)

structure Fmt where
  fix : Nat
  fixmax : Nat
  tag8 : Nat
  tag16 : Nat
  tag32 : Nat

def Fmt.wf (f : Fmt) : Prop :=
  f.fix + f.fixmax ≤ 256 ∧ f.tag16 < 256 ∧ f.tag32 < 256 ∧ f.tag8 < 256 ∧ f.tag16 ≠ f.tag32 ∧ (f.tag8 ≠ 0 → f.tag8 ≠ f.tag16 ∧ f.tag8 ≠ f.tag32) ∧
  ∀ t, (t = f.tag8 ∧ f.tag8 ≠ 0) ∨ t = f.tag16 ∨ t = f.tag32 → ¬ (f.fix ≤ t ∧ t < f.fix + f.fixmax)

def array : Fmt := ⟨0x90, 16, 0, 0xdc, 0xdd⟩
def map : Fmt := ⟨0x80, 16, 0, 0xde, 0xdf⟩
def str : Fmt := ⟨0xa0, 32, 0xd9, 0xda, 0xdb⟩
def strCompat : Fmt := ⟨0xa0, 32, 0, 0xda, 0xdb⟩
def bin : Fmt := ⟨0, 0, 0xc4, 0xc5, 0xc6⟩

theorem array_wf : array.wf := by simp [Fmt.wf, array]
theorem map_wf : map.wf := by simp [Fmt.wf, map]
theorem str_wf : str.wf := by simp [Fmt.wf, str]
theorem strCompat_wf : strCompat.wf := by simp [Fmt.wf, strCompat]
theorem bin_wf : bin.wf := by simp [Fmt.wf, bin]

def header (f : Fmt) (n : Nat) : List Nat :=
  if n < f.fixmax then [f.fix + n]
  else if n < 0x100 ∧ f.tag8 ≠ 0 then f.tag8 :: be 1 n
  else if n < 0x10000 then f.tag16 :: be 2 n
  else f.tag32 :: be 4 n

def headerLength (f : Fmt) (n : Nat) : Nat :=
  if n < f.fixmax then 1 else if n < 0x100 ∧ f.tag8 ≠ 0 then 2 else if n < 0x10000 then 3 else 5

def decodeHeader (f : Fmt) : List Nat → Option (Nat × Nat)
  | [] => none
  | b :: rest =>
    if f.fix ≤ b ∧ b < f.fix + f.fixmax then some (b - f.fix, 1)
    else if f.tag8 ≠ 0 ∧ b = f.tag8 then (field 1 rest).map fun (u : Nat) => (u, 2)
    else if b = f.tag16 then (field 2 rest).map fun (u : Nat) => (u, 3)
    else if b = f.tag32 then (field 4 rest).map fun (u : Nat) => (u, 5)
    else none

theorem header_length (f : Fmt) (n : Nat) : (header f n).length = headerLength f n := by
  unfold header headerLength
  repeat' split
  all_goals simp [length_be]

theorem header_bytes (f : Fmt) (hf : f.wf) (n : Nat) : bytes (header f n) := by
  unfold Fmt.wf at hf
  intro x hx
  unfold header at hx
  repeat' split at hx
  all_goals simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
  all_goals first | omega | (rcases hx with rfl | hx <;> first | omega | exact be_bytes _ _ x hx)

theorem decode_header (f : Fmt) (hf : f.wf) (n : Nat) (hn : n < 0x100000000) (rest : List Nat) : decodeHeader f (header f n ++ rest) = some (n, headerLength f n) := by
  obtain ⟨h1, h2, h3, h4, h5, h6, h7⟩ := hf
  unfold header headerLength
  by_cases a : n < f.fixmax
  · simp only [a, ite_true, List.cons_append, List.nil_append, decodeHeader]
    rw [ite_eq_left (by omega)]; congr 2; omega
  by_cases b : n < 0x100 ∧ f.tag8 ≠ 0
  · have := h7 f.tag8 (Or.inl ⟨rfl, b.2⟩)
    simp only [a, b, ite_true, ite_false, List.cons_append, decodeHeader, field_be, Option.map_some, ne_eq, not_false_eq_true, and_self]
    rw [ite_eq_right this]; congr 2; omega
  by_cases c : n < 0x10000
  · have := h7 f.tag16 (Or.inr (Or.inl rfl))
    have t8 : ¬ (f.tag8 ≠ 0 ∧ f.tag16 = f.tag8) := fun ⟨p, q⟩ => (h6 p).1 q.symm
    simp only [a, b, c, ite_true, ite_false, List.cons_append, decodeHeader, field_be, Option.map_some]
    rw [ite_eq_right this, ite_eq_right t8]; simp only [Nat.reducePow, Option.some.injEq, Prod.mk.injEq, and_true]; omega
  · have := h7 f.tag32 (Or.inr (Or.inr rfl))
    have t8 : ¬ (f.tag8 ≠ 0 ∧ f.tag32 = f.tag8) := fun ⟨p, q⟩ => (h6 p).2 q.symm
    have t16 : f.tag32 ≠ f.tag16 := fun q => h5 q.symm
    simp only [a, b, c, ite_false, List.cons_append, decodeHeader, field_be, Option.map_some]
    rw [ite_eq_right this, ite_eq_right t8, ite_eq_right t16]; simp only [ite_true, Nat.reducePow, Option.some.injEq, Prod.mk.injEq, and_true]; omega

theorem headerLength_min (f : Fmt) (hf : f.wf) (b : Nat) (rest : List Nat) (n m : Nat) (hb : bytes (b :: rest)) (h : decodeHeader f (b :: rest) = some (n, m)) : headerLength f n ≤ m := by
  obtain ⟨hb0, hr⟩ := decode_bytes hb
  obtain ⟨h1, h2, h3, h4, h5, h6, h7⟩ := hf
  simp only [decodeHeader] at h
  unfold headerLength
  repeat' split at h
  all_goals first
    | (simp only [Option.some.injEq, Prod.mk.injEq] at h; obtain ⟨rfl, rfl⟩ := h; (repeat' split) <;> omega)
    | (obtain ⟨u, hu, hv⟩ := map_some h; simp only [Prod.mk.injEq] at hv; obtain ⟨rfl, rfl⟩ := hv; have hl := field_lt hr hu; simp only [Nat.reducePow] at hl; (repeat' split) <;> omega)
    | simp at h

mutual
inductive Doc where
  | leaf : Doc
  | arr : Docs → Doc
  | map : Pairs → Doc
inductive Docs where
  | nil : Docs
  | cons : Doc → Docs → Docs
inductive Pairs where
  | nil : Pairs
  | cons : Doc → Doc → Pairs → Pairs
end

inductive Tok where
  | leaf : Tok
  | arr : Nat → Tok
  | map : Nat → Tok

mutual
def Doc.depth : Doc → Nat
  | .leaf => 0
  | .arr cs => cs.depth + 1
  | .map ps => ps.depth + 1
def Docs.depth : Docs → Nat
  | .nil => 0
  | .cons c cs => max c.depth cs.depth
def Pairs.depth : Pairs → Nat
  | .nil => 0
  | .cons k v ps => max k.depth (max v.depth ps.depth)
end

def Docs.length : Docs → Nat
  | .nil => 0
  | .cons _ cs => cs.length + 1

def Pairs.length : Pairs → Nat
  | .nil => 0
  | .cons _ _ ps => ps.length + 1

mutual
def Doc.toks : Doc → List Tok
  | .leaf => [.leaf]
  | .arr cs => .arr cs.length :: cs.toks
  | .map ps => .map ps.length :: ps.toks
def Docs.toks : Docs → List Tok
  | .nil => []
  | .cons c cs => c.toks ++ cs.toks
def Pairs.toks : Pairs → List Tok
  | .nil => []
  | .cons k v ps => k.toks ++ (v.toks ++ ps.toks)
end

def Tok.container : Tok → Bool
  | .leaf => false
  | _ => true

def Tok.items : Tok → Nat
  | .leaf => 0
  | .arr n => n
  | .map n => 2 * n

def settle : List Nat → List Nat
  | [] => []
  | r :: rs => if r ≤ 1 then settle rs else (r - 1) :: rs

inductive Res where
  | ok : List Tok → Res
  | deep : Res
  | incomplete : Res

def scan (d : Nat) : List Nat → List Tok → Res
  | _, [] => .incomplete
  | rs, t :: ts =>
    if t.container ∧ d ≤ rs.length then .deep
    else if 0 < t.items then scan d (t.items :: rs) ts
    else if settle rs = [] then .ok ts
    else scan d (settle rs) ts

mutual
def Doc.packs (d l : Nat) : Doc → Bool
  | .leaf => true
  | .arr cs => decide (l < d) && cs.packs d (l + 1)
  | .map ps => decide (l < d) && ps.packs d (l + 1)
def Docs.packs (d l : Nat) : Docs → Bool
  | .nil => true
  | .cons c cs => c.packs d l && cs.packs d l
def Pairs.packs (d l : Nat) : Pairs → Bool
  | .nil => true
  | .cons k v ps => k.packs d l && (v.packs d l && ps.packs d l)
end

theorem scan_leaf (d : Nat) (rs : List Nat) (ts : List Tok) : scan d rs (.leaf :: ts) = if settle rs = [] then .ok ts else scan d (settle rs) ts := by
  simp [scan, Tok.container, Tok.items]

theorem scan_arr (d : Nat) (rs : List Nat) (n : Nat) (ts : List Tok) : scan d rs (.arr n :: ts) = if d ≤ rs.length then .deep else if 0 < n then scan d (n :: rs) ts else scan d rs (.leaf :: ts) := by
  conv => lhs; rw [scan]
  by_cases a : d ≤ rs.length <;> by_cases b : 0 < n <;> simp [Tok.container, Tok.items, a, b, scan_leaf]

theorem scan_map (d : Nat) (rs : List Nat) (n : Nat) (ts : List Tok) : scan d rs (.map n :: ts) = if d ≤ rs.length then .deep else if 0 < 2 * n then scan d (2 * n :: rs) ts else scan d rs (.leaf :: ts) := by
  conv => lhs; rw [scan]
  by_cases a : d ≤ rs.length <;> by_cases b : 0 < 2 * n <;> simp [Tok.container, Tok.items, a, b, scan_leaf]

theorem settle_big (r : Nat) (rs : List Nat) (h : 1 < r) : settle (r :: rs) = (r - 1) :: rs := by
  simp only [settle]; rw [ite_eq_right (by omega)]

theorem settle_one (rs : List Nat) : settle (1 :: rs) = settle rs := by
  simp [settle]

mutual
theorem doc_scan (d : Nat) : (x : Doc) → ∀ rs ts, rs.length ≤ d → scan d rs (x.toks ++ ts) = if rs.length + x.depth ≤ d then scan d rs (.leaf :: ts) else .deep
  | .leaf, rs, ts, hl => by simp [Doc.toks, Doc.depth, hl]
  | .arr cs, rs, ts, hl => by
    have D := docs_scan d cs rs ts
    have hd : (Doc.arr cs).depth = cs.depth + 1 := by simp [Doc.depth]
    rw [show (Doc.arr cs).toks ++ ts = .arr cs.length :: (cs.toks ++ ts) by simp [Doc.toks], scan_arr]
    by_cases a : d ≤ rs.length
    · rw [ite_eq_left a, ite_eq_right (by omega)]
    · rw [ite_eq_right a]
      cases cs with
      | nil =>
        have hz : rs.length + (Doc.arr .nil).depth ≤ d := by simp [Doc.depth, Docs.depth]; omega
        rw [ite_eq_right (by simp [Docs.length]), ite_eq_left hz, show Docs.nil.toks ++ ts = ts by simp [Docs.toks]]
      | cons c cs =>
        rw [ite_eq_left (by simp [Docs.length]), D (by simp [Docs.length]) (by omega)]
        (repeat' split) <;> first | rfl | omega
  | .map ps, rs, ts, hl => by
    have P := pairs_scan d ps rs ts
    have hd : (Doc.map ps).depth = ps.depth + 1 := by simp [Doc.depth]
    rw [show (Doc.map ps).toks ++ ts = .map ps.length :: (ps.toks ++ ts) by simp [Doc.toks], scan_map]
    by_cases a : d ≤ rs.length
    · rw [ite_eq_left a, ite_eq_right (by omega)]
    · rw [ite_eq_right a]
      cases ps with
      | nil =>
        have hz : rs.length + (Doc.map .nil).depth ≤ d := by simp [Doc.depth, Pairs.depth]; omega
        rw [ite_eq_right (by simp [Pairs.length]), ite_eq_left hz, show Pairs.nil.toks ++ ts = ts by simp [Pairs.toks]]
      | cons k v ps =>
        rw [ite_eq_left (by simp [Pairs.length]), P (by simp [Pairs.length]) (by omega)]
        (repeat' split) <;> first | rfl | omega
theorem docs_scan (d : Nat) : (cs : Docs) → ∀ rs ts, 0 < cs.length → rs.length + 1 ≤ d → scan d (cs.length :: rs) (cs.toks ++ ts) = if rs.length + 1 + cs.depth ≤ d then scan d rs (.leaf :: ts) else .deep
  | .nil, _, _, h, _ => by simp [Docs.length] at h
  | .cons c cs, rs, ts, _, hl => by
    have C := doc_scan d c ((cs.length + 1) :: rs) (cs.toks ++ ts) (by simp; omega)
    have D := docs_scan d cs rs ts
    have hd : (Docs.cons c cs).depth = max c.depth cs.depth := by simp [Docs.depth]
    rw [show (Docs.cons c cs).length = cs.length + 1 by simp [Docs.length], show (Docs.cons c cs).toks ++ ts = c.toks ++ (cs.toks ++ ts) by simp [Docs.toks], C, scan_leaf]
    simp only [List.length_cons]
    cases cs with
    | nil =>
      rw [show Docs.nil.length + 1 = 1 by simp [Docs.length], settle_one, show Docs.nil.toks ++ ts = ts by simp [Docs.toks], ← scan_leaf]
      have : Docs.nil.depth = 0 := by simp [Docs.depth]
      (repeat' split) <;> first | rfl | omega
    | cons c' cs =>
      rw [settle_big _ _ (by simp [Docs.length]), Nat.add_sub_cancel]
      simp only [reduceCtorEq, ite_false]
      rw [D (by simp [Docs.length]) (by omega)]
      (repeat' split) <;> first | rfl | omega
theorem pairs_scan (d : Nat) : (ps : Pairs) → ∀ rs ts, 0 < ps.length → rs.length + 1 ≤ d → scan d (2 * ps.length :: rs) (ps.toks ++ ts) = if rs.length + 1 + ps.depth ≤ d then scan d rs (.leaf :: ts) else .deep
  | .nil, _, _, h, _ => by simp [Pairs.length] at h
  | .cons k v ps, rs, ts, _, hl => by
    have K := doc_scan d k ((2 * ps.length + 2) :: rs) (v.toks ++ (ps.toks ++ ts)) (by simp; omega)
    have V := doc_scan d v ((2 * ps.length + 1) :: rs) (ps.toks ++ ts) (by simp; omega)
    have P := pairs_scan d ps rs ts
    have hd : (Pairs.cons k v ps).depth = max k.depth (max v.depth ps.depth) := by simp [Pairs.depth]
    rw [show 2 * (Pairs.cons k v ps).length = 2 * ps.length + 2 by simp [Pairs.length]; omega, show (Pairs.cons k v ps).toks ++ ts = k.toks ++ (v.toks ++ (ps.toks ++ ts)) by simp [Pairs.toks], K, scan_leaf, settle_big _ _ (by omega), show 2 * ps.length + 2 - 1 = 2 * ps.length + 1 by omega]
    simp only [reduceCtorEq, ite_false, List.length_cons]
    rw [V, scan_leaf]
    simp only [List.length_cons]
    cases ps with
    | nil =>
      rw [show 2 * Pairs.nil.length + 1 = 1 by simp [Pairs.length], settle_one, show Pairs.nil.toks ++ ts = ts by simp [Pairs.toks], ← scan_leaf]
      have : Pairs.nil.depth = 0 := by simp [Pairs.depth]
      (repeat' split) <;> first | rfl | omega
    | cons k' v' ps =>
      rw [settle_big _ _ (by simp [Pairs.length]), Nat.add_sub_cancel]
      simp only [reduceCtorEq, ite_false]
      rw [P (by simp [Pairs.length]) (by omega)]
      (repeat' split) <;> first | rfl | omega
end

theorem scan_doc (d : Nat) (x : Doc) (ts : List Tok) : scan d [] (x.toks ++ ts) = if x.depth ≤ d then .ok ts else .deep := by
  rw [doc_scan d x [] ts (Nat.zero_le _)]
  simp [scan_leaf, settle]

mutual
theorem doc_packs (d : Nat) : (x : Doc) → ∀ l, x.packs d l = true ↔ x.depth = 0 ∨ l + x.depth ≤ d
  | .leaf, l => by simp [Doc.packs, Doc.depth]
  | .arr cs, l => by
    have := docs_packs d cs (l + 1)
    simp only [Doc.packs, Doc.depth, Bool.and_eq_true, decide_eq_true_eq, this]
    omega
  | .map ps, l => by
    have := pairs_packs d ps (l + 1)
    simp only [Doc.packs, Doc.depth, Bool.and_eq_true, decide_eq_true_eq, this]
    omega
theorem docs_packs (d : Nat) : (cs : Docs) → ∀ l, cs.packs d l = true ↔ cs.depth = 0 ∨ l + cs.depth ≤ d
  | .nil, l => by simp [Docs.packs, Docs.depth]
  | .cons c cs, l => by
    have h1 := doc_packs d c l
    have h2 := docs_packs d cs l
    simp only [Docs.packs, Docs.depth, Bool.and_eq_true, h1, h2]
    omega
theorem pairs_packs (d : Nat) : (ps : Pairs) → ∀ l, ps.packs d l = true ↔ ps.depth = 0 ∨ l + ps.depth ≤ d
  | .nil, l => by simp [Pairs.packs, Pairs.depth]
  | .cons k v ps, l => by
    have h1 := doc_packs d k l
    have h2 := doc_packs d v l
    have h3 := pairs_packs d ps l
    simp only [Pairs.packs, Pairs.depth, Bool.and_eq_true, h1, h2, h3]
    omega
end

theorem pack_depth (d : Nat) (x : Doc) : x.packs d 0 = true ↔ x.depth ≤ d := by
  rw [doc_packs]; omega

theorem pack_scan (d : Nat) (x : Doc) : x.packs d 0 = true ↔ scan d [] x.toks = .ok [] := by
  have := scan_doc d x []
  rw [List.append_nil] at this
  rw [pack_depth, this]
  split <;> simp_all

def Tok.bytes : Tok → List Nat
  | .leaf => [0xc3]
  | .arr n => header Msgpack.array n
  | .map n => header Msgpack.map n

def Doc.bytes (x : Doc) : List Nat := x.toks.flatMap Tok.bytes

end Msgpack
