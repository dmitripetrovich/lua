namespace Utf8

def MAXUTF : Nat := 0x7FFFFFFF

def isScalar (c : Nat) : Bool := c ≤ 0x10FFFF && !(0xD800 ≤ c && c ≤ 0xDFFF)

def encode (c : Nat) : List Nat :=
  if c < 0x80 then [c]
  else if c < 0x800 then [0xC0 + c / 64, 0x80 + c % 64]
  else if c < 0x10000 then [0xE0 + c / 4096, 0x80 + c / 64 % 64, 0x80 + c % 64]
  else if c < 0x200000 then [0xF0 + c / 262144, 0x80 + c / 4096 % 64, 0x80 + c / 64 % 64, 0x80 + c % 64]
  else if c < 0x4000000 then [0xF8 + c / 16777216, 0x80 + c / 262144 % 64, 0x80 + c / 4096 % 64, 0x80 + c / 64 % 64, 0x80 + c % 64]
  else [0xFC + c / 1073741824, 0x80 + c / 16777216 % 64, 0x80 + c / 262144 % 64, 0x80 + c / 4096 % 64, 0x80 + c / 64 % 64, 0x80 + c % 64]

def isCont (b : Nat) : Bool := 0x80 ≤ b && b < 0xC0

def accept (strict : Bool) (c min len : Nat) : Option (Nat × Nat) :=
  if c < min then none
  else if strict && !isScalar c then none
  else some (c, len)

def decode (strict : Bool) : List Nat → Option (Nat × Nat)
  | [] => none
  | b0 :: rest =>
    if b0 < 0x80 then some (b0, 1)
    else if b0 < 0xC0 then none
    else if b0 < 0xE0 then
      match rest with
      | b1 :: _ => if isCont b1 then accept strict ((b0 - 0xC0) * 64 + (b1 - 0x80)) 0x80 2 else none
      | _ => none
    else if b0 < 0xF0 then
      match rest with
      | b1 :: b2 :: _ =>
        if isCont b1 && isCont b2 then accept strict ((b0 - 0xE0) * 4096 + (b1 - 0x80) * 64 + (b2 - 0x80)) 0x800 3 else none
      | _ => none
    else if b0 < 0xF8 then
      match rest with
      | b1 :: b2 :: b3 :: _ =>
        if isCont b1 && isCont b2 && isCont b3 then accept strict ((b0 - 0xF0) * 262144 + (b1 - 0x80) * 4096 + (b2 - 0x80) * 64 + (b3 - 0x80)) 0x10000 4 else none
      | _ => none
    else if b0 < 0xFC then
      match rest with
      | b1 :: b2 :: b3 :: b4 :: _ =>
        if isCont b1 && isCont b2 && isCont b3 && isCont b4 then accept strict ((b0 - 0xF8) * 16777216 + (b1 - 0x80) * 262144 + (b2 - 0x80) * 4096 + (b3 - 0x80) * 64 + (b4 - 0x80)) 0x200000 5 else none
      | _ => none
    else if b0 < 0xFE then
      match rest with
      | b1 :: b2 :: b3 :: b4 :: b5 :: _ =>
        if isCont b1 && isCont b2 && isCont b3 && isCont b4 && isCont b5 then accept strict ((b0 - 0xFC) * 1073741824 + (b1 - 0x80) * 16777216 + (b2 - 0x80) * 262144 + (b3 - 0x80) * 4096 + (b4 - 0x80) * 64 + (b5 - 0x80)) 0x4000000 6 else none
      | _ => none
    else none

theorem enc1 {c : Nat} (h : c < 0x80) : encode c = [c] := by
  unfold encode; rw [ite_eq_left h]

theorem enc2 {c : Nat} (h1 : 0x80 ≤ c) (h2 : c < 0x800) : encode c = [0xC0 + c / 64, 0x80 + c % 64] := by
  unfold encode; rw [ite_eq_right (by omega), ite_eq_left h2]

theorem enc3 {c : Nat} (h1 : 0x800 ≤ c) (h2 : c < 0x10000) : encode c = [0xE0 + c / 4096, 0x80 + c / 64 % 64, 0x80 + c % 64] := by
  unfold encode; rw [ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_left h2]

theorem enc4 {c : Nat} (h1 : 0x10000 ≤ c) (h2 : c < 0x200000) : encode c = [0xF0 + c / 262144, 0x80 + c / 4096 % 64, 0x80 + c / 64 % 64, 0x80 + c % 64] := by
  unfold encode; rw [ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_left h2]

theorem enc5 {c : Nat} (h1 : 0x200000 ≤ c) (h2 : c < 0x4000000) : encode c = [0xF8 + c / 16777216, 0x80 + c / 262144 % 64, 0x80 + c / 4096 % 64, 0x80 + c / 64 % 64, 0x80 + c % 64] := by
  unfold encode; rw [ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_left h2]

theorem enc6 {c : Nat} (h1 : 0x4000000 ≤ c) : encode c = [0xFC + c / 1073741824, 0x80 + c / 16777216 % 64, 0x80 + c / 262144 % 64, 0x80 + c / 4096 % 64, 0x80 + c / 64 % 64, 0x80 + c % 64] := by
  unfold encode; rw [ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega)]

theorem cont_of {x : Nat} (h : x < 64) : isCont (0x80 + x) = true := by
  simp [isCont]; omega

theorem dec1 (s : Bool) {c : Nat} (h : c < 0x80) (rest : List Nat) : decode s (encode c ++ rest) = some (c, 1) := by
  rw [enc1 h]; simp [decode, h]

theorem dec2 (s : Bool) {c : Nat} (h1 : 0x80 ≤ c) (h2 : c < 0x800) (rest : List Nat) : decode s (encode c ++ rest) = accept s c 0x80 2 := by
  rw [enc2 h1 h2]
  have v : (0xC0 + c / 64 - 0xC0) * 64 + (0x80 + c % 64 - 0x80) = c := by omega
  simp only [List.cons_append, decode, ite_eq_right (show ¬ 0xC0 + c / 64 < 0x80 by omega), ite_eq_right (show ¬ 0xC0 + c / 64 < 0xC0 by omega), ite_eq_left (show 0xC0 + c / 64 < 0xE0 by omega), cont_of (Nat.mod_lt c (by decide : 64 > 0)), ite_true, v]

theorem dec3 (s : Bool) {c : Nat} (h1 : 0x800 ≤ c) (h2 : c < 0x10000) (rest : List Nat) : decode s (encode c ++ rest) = accept s c 0x800 3 := by
  rw [enc3 h1 h2]
  have v : (0xE0 + c / 4096 - 0xE0) * 4096 + (0x80 + c / 64 % 64 - 0x80) * 64 + (0x80 + c % 64 - 0x80) = c := by omega
  simp only [List.cons_append, decode, ite_eq_right (show ¬ 0xE0 + c / 4096 < 0x80 by omega), ite_eq_right (show ¬ 0xE0 + c / 4096 < 0xC0 by omega), ite_eq_right (show ¬ 0xE0 + c / 4096 < 0xE0 by omega), ite_eq_left (show 0xE0 + c / 4096 < 0xF0 by omega), cont_of (Nat.mod_lt (c / 64) (by decide : 64 > 0)), cont_of (Nat.mod_lt c (by decide : 64 > 0)), Bool.and_self, ite_true, v]

theorem dec4 (s : Bool) {c : Nat} (h1 : 0x10000 ≤ c) (h2 : c < 0x200000) (rest : List Nat) : decode s (encode c ++ rest) = accept s c 0x10000 4 := by
  rw [enc4 h1 h2]
  have v : (0xF0 + c / 262144 - 0xF0) * 262144 + (0x80 + c / 4096 % 64 - 0x80) * 4096 + (0x80 + c / 64 % 64 - 0x80) * 64 + (0x80 + c % 64 - 0x80) = c := by omega
  simp only [List.cons_append, decode, ite_eq_right (show ¬ 0xF0 + c / 262144 < 0x80 by omega), ite_eq_right (show ¬ 0xF0 + c / 262144 < 0xC0 by omega), ite_eq_right (show ¬ 0xF0 + c / 262144 < 0xE0 by omega), ite_eq_right (show ¬ 0xF0 + c / 262144 < 0xF0 by omega), ite_eq_left (show 0xF0 + c / 262144 < 0xF8 by omega), cont_of (Nat.mod_lt (c / 4096) (by decide : 64 > 0)), cont_of (Nat.mod_lt (c / 64) (by decide : 64 > 0)), cont_of (Nat.mod_lt c (by decide : 64 > 0)), Bool.and_self, ite_true, v]

theorem dec5 (s : Bool) {c : Nat} (h1 : 0x200000 ≤ c) (h2 : c < 0x4000000) (rest : List Nat) : decode s (encode c ++ rest) = accept s c 0x200000 5 := by
  rw [enc5 h1 h2]
  have v : (0xF8 + c / 16777216 - 0xF8) * 16777216 + (0x80 + c / 262144 % 64 - 0x80) * 262144 + (0x80 + c / 4096 % 64 - 0x80) * 4096 + (0x80 + c / 64 % 64 - 0x80) * 64 + (0x80 + c % 64 - 0x80) = c := by omega
  simp only [List.cons_append, decode, ite_eq_right (show ¬ 0xF8 + c / 16777216 < 0x80 by omega), ite_eq_right (show ¬ 0xF8 + c / 16777216 < 0xC0 by omega), ite_eq_right (show ¬ 0xF8 + c / 16777216 < 0xE0 by omega), ite_eq_right (show ¬ 0xF8 + c / 16777216 < 0xF0 by omega), ite_eq_right (show ¬ 0xF8 + c / 16777216 < 0xF8 by omega), ite_eq_left (show 0xF8 + c / 16777216 < 0xFC by omega), cont_of (Nat.mod_lt (c / 262144) (by decide : 64 > 0)), cont_of (Nat.mod_lt (c / 4096) (by decide : 64 > 0)), cont_of (Nat.mod_lt (c / 64) (by decide : 64 > 0)), cont_of (Nat.mod_lt c (by decide : 64 > 0)), Bool.and_self, ite_true, v]

theorem dec6 (s : Bool) {c : Nat} (h1 : 0x4000000 ≤ c) (h2 : c ≤ MAXUTF) (rest : List Nat) : decode s (encode c ++ rest) = accept s c 0x4000000 6 := by
  unfold MAXUTF at h2
  rw [enc6 h1]
  have v : (0xFC + c / 1073741824 - 0xFC) * 1073741824 + (0x80 + c / 16777216 % 64 - 0x80) * 16777216 + (0x80 + c / 262144 % 64 - 0x80) * 262144 + (0x80 + c / 4096 % 64 - 0x80) * 4096 + (0x80 + c / 64 % 64 - 0x80) * 64 + (0x80 + c % 64 - 0x80) = c := by omega
  simp only [List.cons_append, decode, ite_eq_right (show ¬ 0xFC + c / 1073741824 < 0x80 by omega), ite_eq_right (show ¬ 0xFC + c / 1073741824 < 0xC0 by omega), ite_eq_right (show ¬ 0xFC + c / 1073741824 < 0xE0 by omega), ite_eq_right (show ¬ 0xFC + c / 1073741824 < 0xF0 by omega), ite_eq_right (show ¬ 0xFC + c / 1073741824 < 0xF8 by omega), ite_eq_right (show ¬ 0xFC + c / 1073741824 < 0xFC by omega), ite_eq_left (show 0xFC + c / 1073741824 < 0xFE by omega), cont_of (Nat.mod_lt (c / 16777216) (by decide : 64 > 0)), cont_of (Nat.mod_lt (c / 262144) (by decide : 64 > 0)), cont_of (Nat.mod_lt (c / 4096) (by decide : 64 > 0)), cont_of (Nat.mod_lt (c / 64) (by decide : 64 > 0)), cont_of (Nat.mod_lt c (by decide : 64 > 0)), Bool.and_self, ite_true, v]

theorem accept_lax {c min len : Nat} (h : min ≤ c) : accept false c min len = some (c, len) := by
  unfold accept; rw [ite_eq_right (by omega)]; rfl

theorem accept_strict {c min len : Nat} (h : min ≤ c) : accept true c min len = if isScalar c then some (c, len) else none := by
  unfold accept; rw [ite_eq_right (by omega)]; cases isScalar c <;> rfl

theorem encode_length (c : Nat) (hc : c ≤ MAXUTF) : (encode c).length = if c < 0x80 then 1 else if c < 0x800 then 2 else if c < 0x10000 then 3 else if c < 0x200000 then 4 else if c < 0x4000000 then 5 else 6 := by
  unfold MAXUTF at hc
  by_cases a : c < 0x80; · rw [enc1 a]; simp [a]
  by_cases b : c < 0x800; · rw [enc2 (by omega) b]; simp [a, b]
  by_cases d : c < 0x10000; · rw [enc3 (by omega) d]; simp [a, b, d]
  by_cases e : c < 0x200000; · rw [enc4 (by omega) e]; simp [a, b, d, e]
  by_cases f : c < 0x4000000; · rw [enc5 (by omega) f]; simp [a, b, d, e, f]
  rw [enc6 (by omega)]; simp [a, b, d, e, f]

theorem decode_encode (c : Nat) (hc : c ≤ MAXUTF) (rest : List Nat) : decode false (encode c ++ rest) = some (c, (encode c).length) := by
  rw [encode_length c hc]
  unfold MAXUTF at hc
  by_cases a : c < 0x80; · rw [dec1 _ a]; simp [a]
  by_cases b : c < 0x800; · rw [dec2 _ (by omega) b, accept_lax (by omega)]; simp [a, b]
  by_cases d : c < 0x10000; · rw [dec3 _ (by omega) d, accept_lax (by omega)]; simp [a, b, d]
  by_cases e : c < 0x200000; · rw [dec4 _ (by omega) e, accept_lax (by omega)]; simp [a, b, d, e]
  by_cases f : c < 0x4000000; · rw [dec5 _ (by omega) f, accept_lax (by omega)]; simp [a, b, d, e, f]
  rw [dec6 _ (by omega) (by unfold MAXUTF; omega), accept_lax (by omega)]; simp [a, b, d, e, f]

theorem decode_encode_strict (c : Nat) (hc : c ≤ MAXUTF) (rest : List Nat) : decode true (encode c ++ rest) = if isScalar c then some (c, (encode c).length) else none := by
  rw [encode_length c hc]
  unfold MAXUTF at hc
  by_cases a : c < 0x80; · rw [dec1 _ a]; simp [a, isScalar]; omega
  by_cases b : c < 0x800; · rw [dec2 _ (by omega) b, accept_strict (by omega)]; simp [a, b]
  by_cases d : c < 0x10000; · rw [dec3 _ (by omega) d, accept_strict (by omega)]; simp [a, b, d]
  by_cases e : c < 0x200000; · rw [dec4 _ (by omega) e, accept_strict (by omega)]; simp [a, b, d, e]
  by_cases f : c < 0x4000000; · rw [dec5 _ (by omega) f, accept_strict (by omega)]; simp [a, b, d, e, f]
  rw [dec6 _ (by omega) (by unfold MAXUTF; omega), accept_strict (by omega)]; simp [a, b, d, e, f]

end Utf8
