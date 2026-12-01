namespace Schedule

structure Entry where
  due : Int
  seq : Nat

def before (a b : Entry) : Prop := a.due < b.due ∨ (a.due = b.due ∧ a.seq < b.seq)

instance (a b : Entry) : Decidable (before a b) := by unfold before; infer_instance

theorem before_irrefl (a : Entry) : ¬ before a a := by
  unfold before; omega

theorem before_trans {a b c : Entry} (h1 : before a b) (h2 : before b c) : before a c := by
  unfold before at *; omega

theorem before_asymm {a b : Entry} (h : before a b) : ¬ before b a := by
  unfold before at *; omega

theorem before_total {a b : Entry} (h : a.seq ≠ b.seq) : before a b ∨ before b a := by
  unfold before; omega

theorem not_before_trans {a b c : Entry} (h1 : ¬ before a b) (h2 : ¬ before b c) : ¬ before a c := by
  unfold before at *; omega

theorem tie_fifo {a b : Entry} (h1 : a.due = b.due) (h2 : a.seq < b.seq) : before a b := by
  unfold before; omega

theorem earlier_first {a b : Entry} (h : a.due < b.due) : before a b := by
  unfold before; omega

def parent (i : Nat) : Nat := (i - 1) / 2

def isHeap (h : Nat → Entry) (n : Nat) : Prop := ∀ i, 0 < i → i < n → ¬ before (h i) (h (parent i))

theorem root_min (h : Nat → Entry) (n : Nat) (hh : isHeap h n) (i : Nat) (hi : i < n) : ¬ before (h i) (h 0) := by
  induction i using Nat.strongRecOn with
  | ind i ih =>
    by_cases z : i = 0
    · subst z; exact before_irrefl _
    · have hp : parent i < i := by unfold parent; omega
      exact not_before_trans (hh i (by omega) hi) (ih (parent i) hp (by omega))

theorem root_first (h : Nat → Entry) (n : Nat) (hh : isHeap h n) (hs : ∀ i j, i < n → j < n → i ≠ j → (h i).seq ≠ (h j).seq) (i : Nat) (hi : i < n) (h0 : 0 < i) : before (h 0) (h i) := by
  rcases before_total (hs 0 i (by omega) hi (by omega)) with b | b
  · exact b
  · exact absurd b (root_min h n hh i hi)

def set (h : Nat → Entry) (i : Nat) (x : Entry) : Nat → Entry := fun j => if j = i then x else h j

theorem set_eq (h : Nat → Entry) (i : Nat) (x : Entry) : set h i x i = x := by
  simp [set]

theorem set_ne (h : Nat → Entry) (i : Nat) (x : Entry) (j : Nat) (hj : j ≠ i) : set h i x j = h j := by
  simp [set, hj]

theorem set_self (h : Nat → Entry) (i : Nat) : set h i (h i) = h := by
  funext j; unfold set; split <;> simp_all

theorem set_set (h : Nat → Entry) (i : Nat) (x y : Entry) : set (set h i x) i y = set h i y := by
  funext j; unfold set; split <;> simp_all

def siftupLoop (h : Nat → Entry) (e : Entry) (k : Nat) : Nat → Entry :=
  if 0 < k ∧ before e (h (parent k)) then siftupLoop (set h k (h (parent k))) e (parent k) else set h k e
termination_by k
decreasing_by unfold parent; omega

def siftUp (h : Nat → Entry) (k : Nat) : Nat → Entry := siftupLoop h (h k) k

def least (h : Nat → Entry) (n k : Nat) : Nat := if 2 * k + 2 < n ∧ before (h (2 * k + 2)) (h (2 * k + 1)) then 2 * k + 2 else 2 * k + 1

theorem least_spec (h : Nat → Entry) (n k : Nat) : 2 * k + 1 ≤ least h n k ∧ least h n k ≤ 2 * k + 2 ∧ (2 * k + 1 < n → least h n k < n) := by
  unfold least; split <;> omega

def siftdownLoop (h : Nat → Entry) (n : Nat) (e : Entry) (k : Nat) : Nat → Entry :=
  if 2 * k + 1 < n then
    if before (h (least h n k)) e then siftdownLoop (set h k (h (least h n k))) n e (least h n k) else set h k e
  else set h k e
termination_by n - k
decreasing_by have := least_spec h n k; omega

def siftDown (h : Nat → Entry) (n k : Nat) : Nat → Entry := siftdownLoop h n (h k) k

def push (h : Nat → Entry) (n : Nat) (e : Entry) : Nat → Entry := siftUp (set h n e) n

def pop (h : Nat → Entry) (n : Nat) : Nat → Entry := if 0 < n then siftDown (set h 0 (h n)) n 0 else set h 0 (h n)

def buildFrom (h : Nat → Entry) (n : Nat) : Nat → Nat → Entry
  | 0 => h
  | i + 1 => buildFrom (siftDown h n i) n i

def build (h : Nat → Entry) (n : Nat) : Nat → Entry := buildFrom h n (n / 2)

def heapFrom (h : Nat → Entry) (n b : Nat) : Prop := ∀ c, 0 < c → c < n → b ≤ parent c → ¬ before (h c) (h (parent c))

theorem heapFrom_zero {h : Nat → Entry} {n : Nat} (hh : heapFrom h n 0) : isHeap h n := fun c c0 cn => hh c c0 cn (Nat.zero_le _)

theorem least_min (h : Nat → Entry) (n k c : Nat) (hc : c < n) (h0 : 0 < c) (hp : parent c = k) : ¬ before (h c) (h (least h n k)) := by
  unfold parent at hp
  unfold least
  split
  · rename_i hl
    by_cases e : c = 2 * k + 2
    · subst e; exact before_irrefl _
    · have : c = 2 * k + 1 := by omega
      subst this; exact before_asymm hl.2
  · rename_i hl
    by_cases e : c = 2 * k + 1
    · subst e; exact before_irrefl _
    · have : c = 2 * k + 2 := by omega
      subst this; exact fun b => hl ⟨hc, b⟩

theorem siftdown_heap (h : Nat → Entry) (n : Nat) (e : Entry) (k b : Nat) (hb : b ≤ k) (h1 : ∀ c, 0 < c → c < n → b ≤ parent c → parent c ≠ k → ¬ before (set h k e c) (set h k e (parent c))) (h2 : k ≠ b → ∀ c, 0 < c → c < n → parent c = k → ¬ before (set h k e c) (set h k e (parent k))) : heapFrom (siftdownLoop h n e k) n b := by
  have L := least_spec h n k
  unfold siftdownLoop
  split
  · rename_i hn
    split
    · rename_i hm
      have pm : parent (least h n k) = k := by unfold parent; omega
      apply siftdown_heap _ n e _ b (by omega)
      · intro c c0 cn cb cm
        have pc : parent c < c := by unfold parent; omega
        by_cases x : c = least h n k
        · subst x
          rw [set_eq, pm, set_ne _ _ _ _ (by omega), set_eq]
          exact before_asymm hm
        by_cases y : c = k
        · have pk : parent k < k := by unfold parent; omega
          rw [set_ne _ _ _ _ x, y, set_eq, set_ne _ _ _ _ (by omega), set_ne _ _ _ _ (by omega)]
          have := h2 (by omega) (least h n k) (by omega) (by omega) pm
          rwa [set_ne _ _ _ _ (by omega), set_ne _ _ _ _ (by omega)] at this
        by_cases z : parent c = k
        · rw [set_ne _ _ _ _ x, set_ne _ _ _ _ y, z, set_ne _ _ _ _ (by omega), set_eq]
          exact least_min h n k c cn c0 z
        · rw [set_ne _ _ _ _ x, set_ne _ _ _ _ y, set_ne _ _ _ _ cm, set_ne _ _ _ _ z]
          have := h1 c c0 cn cb z
          rwa [set_ne _ _ _ _ y, set_ne _ _ _ _ z] at this
      · intro _ c c0 cn cp
        have ck : c ≠ k := by unfold parent at cp; omega
        have cm : c ≠ least h n k := by unfold parent at cp; omega
        rw [set_ne _ _ _ _ cm, set_ne _ _ _ _ ck, pm, set_ne _ _ _ _ (by omega), set_eq]
        have := h1 c c0 cn (by omega) (by omega)
        rwa [set_ne _ _ _ _ ck, cp, set_ne _ _ _ _ (by omega)] at this
    · rename_i hm
      intro c c0 cn cb
      by_cases pk : parent c = k
      · have ck : c ≠ k := by unfold parent at pk; omega
        rw [set_ne _ _ _ _ ck, pk, set_eq]
        exact not_before_trans (least_min h n k c cn c0 pk) hm
      · exact h1 c c0 cn cb pk
  · rename_i hn
    intro c c0 cn cb
    exact h1 c c0 cn cb (by unfold parent; omega)
termination_by n - k
decreasing_by omega

theorem siftup_heap (h : Nat → Entry) (n : Nat) (e : Entry) (k : Nat) (hk : k < n) (h1 : ∀ c, 0 < c → c < n → c ≠ k → ¬ before (set h k e c) (set h k e (parent c))) (h2 : 0 < k → ∀ c, 0 < c → c < n → parent c = k → ¬ before (set h k e c) (set h k e (parent k))) : isHeap (siftupLoop h e k) n := by
  unfold siftupLoop
  split
  · rename_i hp
    have pk : parent k < k := by unfold parent; omega
    apply siftup_heap _ n e _ (by omega)
    · intro c c0 cn cp
      have pc : parent c < c := by unfold parent; omega
      by_cases x : c = k
      · rw [x, set_ne _ _ _ _ (by omega), set_eq, set_eq]
        exact before_asymm hp.2
      by_cases y : parent c = k
      · rw [set_ne _ _ _ _ cp, set_ne _ _ _ _ x, y, set_ne _ _ _ _ (by omega), set_eq]
        have := h2 hp.1 c c0 cn y
        rwa [set_ne _ _ _ _ x, set_ne _ _ _ _ (by omega)] at this
      by_cases z : parent c = parent k
      · rw [set_ne _ _ _ _ cp, set_ne _ _ _ _ x, z, set_eq]
        have := h1 c c0 cn x
        rw [set_ne _ _ _ _ x, z, set_ne _ _ _ _ (by omega)] at this
        exact fun b => this (before_trans b hp.2)
      · rw [set_ne _ _ _ _ cp, set_ne _ _ _ _ x, set_ne _ _ _ _ z, set_ne _ _ _ _ y]
        have := h1 c c0 cn x
        rwa [set_ne _ _ _ _ x, set_ne _ _ _ _ y] at this
    · intro p0 c c0 cn cp
      have pp : parent (parent k) < parent k := by have := p0; unfold parent at this ⊢; omega
      have pc : parent c < c := by unfold parent; omega
      have q := h1 (parent k) p0 (by omega) (by omega)
      rw [set_ne h k e (parent k) (by omega), set_ne h k e (parent (parent k)) (by omega)] at q
      rw [set_ne (set h k (h (parent k))) (parent k) e (parent (parent k)) (by omega), set_ne h k (h (parent k)) (parent (parent k)) (by omega)]
      by_cases x : c = k
      · rw [x, set_ne (set h k (h (parent k))) (parent k) e k (by omega), set_eq]
        exact q
      · rw [set_ne (set h k (h (parent k))) (parent k) e c (by omega), set_ne h k (h (parent k)) c x]
        have := h1 c c0 cn x
        rw [set_ne h k e c x, cp, set_ne h k e (parent k) (by omega)] at this
        exact not_before_trans this q
  · rename_i hp
    intro c c0 cn
    by_cases x : c = k
    · have pk : parent k ≠ k := by unfold parent; omega
      rw [x, set_eq, set_ne _ _ _ _ pk]
      exact fun b => hp ⟨by omega, b⟩
    · exact h1 c c0 cn x
termination_by k
decreasing_by unfold parent; omega

theorem push_heap (h : Nat → Entry) (n : Nat) (e : Entry) (hh : isHeap h n) : isHeap (push h n e) (n + 1) := by
  unfold push siftUp
  rw [set_eq]
  apply siftup_heap _ _ e n (by omega)
  · intro c c0 cn cx
    have pc : parent c < c := by unfold parent; omega
    rw [set_set, set_ne _ _ _ _ cx, set_ne _ _ _ _ (by omega)]
    exact hh c c0 (by omega)
  · intro n0 c c0 cn cp
    unfold parent at cp; omega

theorem pop_heap (h : Nat → Entry) (n : Nat) (hh : isHeap h (n + 1)) : isHeap (pop h n) n := by
  unfold pop
  split
  · unfold siftDown
    rw [set_eq]
    apply heapFrom_zero
    apply siftdown_heap _ _ _ 0 0 (Nat.le_refl _)
    · intro c c0 cn _ cp
      rw [set_set, set_ne _ _ _ _ (by omega), set_ne _ _ _ _ cp]
      exact hh c c0 (by omega)
    · intro x; exact absurd rfl x
  · intro c c0 cn; omega

theorem siftDown_from (h : Nat → Entry) (n i : Nat) (hh : heapFrom h n (i + 1)) : heapFrom (siftDown h n i) n i := by
  unfold siftDown
  apply siftdown_heap _ _ _ i i (Nat.le_refl _)
  · intro c c0 cn cb cp
    rw [set_self]
    exact hh c c0 cn (by omega)
  · intro x; exact absurd rfl x

theorem buildFrom_heap (n i : Nat) : ∀ h, heapFrom h n i → isHeap (buildFrom h n i) n := by
  induction i with
  | zero => intro h hh; exact heapFrom_zero hh
  | succ i ih => intro h hh; exact ih _ (siftDown_from h n i hh)

theorem build_heap (h : Nat → Entry) (n : Nat) : isHeap (build h n) n := by
  apply buildFrom_heap
  intro c c0 cn cb
  unfold parent at cb; omega

def perm (n : Nat) (r g : Nat → Entry) : Prop := ∃ σ : Nat → Nat, (∀ i, i < n → σ i < n) ∧ (∀ i j, i < n → j < n → σ i = σ j → i = j) ∧ ∀ i, i < n → r i = g (σ i)

theorem perm_refl (n : Nat) (g : Nat → Entry) : perm n g g := ⟨fun i => i, fun _ hi => hi, fun _ _ _ _ e => e, fun _ _ => rfl⟩

theorem perm_trans {n : Nat} {r g f : Nat → Entry} (a : perm n r g) (b : perm n g f) : perm n r f := by
  obtain ⟨σ, s1, s2, s3⟩ := a
  obtain ⟨τ, t1, t2, t3⟩ := b
  exact ⟨fun i => τ (σ i), fun i hi => t1 _ (s1 i hi), fun i j hi hj e => s2 i j hi hj (t2 _ _ (s1 i hi) (s1 j hj) e), fun i hi => by rw [s3 i hi, t3 _ (s1 i hi)]⟩

theorem perm_swap {n : Nat} {g' g : Nat → Entry} (k p : Nat) (hk : k < n) (hp : p < n) (hg : ∀ j, g' j = g (if j = k then p else if j = p then k else j)) : perm n g' g := by
  refine ⟨fun j => if j = k then p else if j = p then k else j, ?_, ?_, fun j _ => hg j⟩
  · intro i hi; dsimp only; (repeat' split) <;> omega
  · intro i j _ _; dsimp only; (repeat' split) <;> omega

theorem siftup_perm (h : Nat → Entry) (n : Nat) (e : Entry) (k : Nat) (hk : k < n) : perm n (siftupLoop h e k) (set h k e) := by
  unfold siftupLoop
  split
  · rename_i hp
    have pk : parent k < k := by unfold parent; omega
    refine perm_trans (siftup_perm _ n e _ (by omega)) (perm_swap (parent k) k (by omega) hk ?_)
    intro j
    unfold set
    (repeat' split) <;> first | rfl | omega
  · exact perm_refl _ _
termination_by k
decreasing_by unfold parent; omega

theorem siftdown_perm (h : Nat → Entry) (n : Nat) (e : Entry) (k : Nat) (hk : k < n) : perm n (siftdownLoop h n e k) (set h k e) := by
  have L := least_spec h n k
  unfold siftdownLoop
  split
  · split
    · refine perm_trans (siftdown_perm _ n e _ (by omega)) (perm_swap (least h n k) k (by omega) hk ?_)
      intro j
      unfold set
      (repeat' split) <;> first | rfl | omega
    · exact perm_refl _ _
  · exact perm_refl _ _
termination_by n - k
decreasing_by omega

theorem push_perm (h : Nat → Entry) (n : Nat) (e : Entry) : perm (n + 1) (push h n e) (set h n e) := by
  have := siftup_perm (set h n e) (n + 1) e n (by omega)
  unfold push siftUp
  rw [set_eq]
  rwa [set_set] at this

theorem pop_perm (h : Nat → Entry) (n : Nat) : perm n (pop h n) (set h 0 (h n)) := by
  unfold pop
  split
  · have := siftdown_perm (set h 0 (h n)) n (h n) 0 (by omega)
    rwa [set_set] at this
  · exact perm_refl _ _

theorem build_perm (h : Nat → Entry) (n : Nat) : perm n (build h n) h := by
  suffices ∀ i, i ≤ n → ∀ h, perm n (buildFrom h n i) h from this _ (Nat.div_le_self n 2) h
  intro i
  induction i with
  | zero => intro _ h; exact perm_refl _ _
  | succ i ih =>
    intro hi h
    have := siftdown_perm h n (h i) i (by omega)
    rw [set_self] at this
    exact perm_trans (ih (by omega) _) this

def keep (h : Nat → Entry) (n : Nat) (live : Nat → Bool) : List Entry := ((List.range n).map h).filter fun e => live e.seq

def ofList (l : List Entry) : Nat → Entry := fun i => l.getD i ⟨0, 0⟩

def compact (h : Nat → Entry) (n : Nat) (live : Nat → Bool) : (Nat → Entry) × Nat := (build (ofList (keep h n live)) (keep h n live).length, (keep h n live).length)

theorem compact_heap (h : Nat → Entry) (n : Nat) (live : Nat → Bool) : isHeap (compact h n live).1 (compact h n live).2 := build_heap _ _

theorem compact_perm (h : Nat → Entry) (n : Nat) (live : Nat → Bool) : perm (compact h n live).2 (compact h n live).1 (ofList (keep h n live)) := build_perm _ _

def ofArr (a : Array Entry) : Nat → Entry := fun i => a.getD i ⟨0, 0⟩

def tab (h : Nat → Entry) (n : Nat) : Array Entry := ((List.range n).map h).toArray

theorem ofArr_tab (h : Nat → Entry) (n j : Nat) (hj : j < n) : ofArr (tab h n) j = h j := by
  simp [ofArr, tab, hj]

theorem least_congr (h h' : Nat → Entry) (n k : Nat) (hk : 2 * k + 1 < n) (ha : ∀ j, j < n → h j = h' j) : least h n k = least h' n k := by
  unfold least
  by_cases c : 2 * k + 2 < n
  · rw [ha _ c, ha (2 * k + 1) hk]
  · simp [c]

theorem set_congr (h h' : Nat → Entry) (n k : Nat) (x : Entry) (ha : ∀ j, j < n → h j = h' j) : ∀ j, j < n → set h k x j = set h' k x j := by
  intro j hj; unfold set; split
  · rfl
  · exact ha j hj

theorem siftdown_congr (h h' : Nat → Entry) (n : Nat) (e : Entry) (k : Nat) (ha : ∀ j, j < n → h j = h' j) : ∀ j, j < n → siftdownLoop h n e k j = siftdownLoop h' n e k j := by
  have L := least_spec h n k
  unfold siftdownLoop
  split
  · rename_i hn
    rw [least_congr h h' n k hn ha, ha _ (by rw [← least_congr h h' n k hn ha]; omega)]
    split
    · exact siftdown_congr _ _ n e _ (set_congr h h' n k _ ha)
    · exact set_congr h h' n k e ha
  · exact set_congr h h' n k e ha
termination_by n - k
decreasing_by have := least_spec h' n k; omega

theorem buildFrom_congr (n i : Nat) (hi : i ≤ n) : ∀ h h' : Nat → Entry, (∀ j, j < n → h j = h' j) → ∀ j, j < n → buildFrom h n i j = buildFrom h' n i j := by
  induction i with
  | zero => intro h h' ha; exact ha
  | succ i ih =>
    intro h h' ha
    apply ih (by omega)
    unfold siftDown
    rw [ha i (by omega)]
    exact siftdown_congr h h' n _ i ha

def buildTab (h : Nat → Entry) (n : Nat) : Nat → Nat → Entry
  | 0 => h
  | i + 1 => buildTab (ofArr (tab (siftDown h n i) n)) n i

theorem buildTab_eq (n i : Nat) (hi : i ≤ n) : ∀ h : Nat → Entry, ∀ j, j < n → buildTab h n i j = buildFrom h n i j := by
  induction i with
  | zero => intro h j _; rfl
  | succ i ih =>
    intro h j hj
    simp only [buildTab, buildFrom]
    rw [ih (by omega) _ j hj]
    exact buildFrom_congr n i (by omega) _ _ (fun j hj => ofArr_tab _ n j hj) j hj

def compactTab (h : Nat → Entry) (n : Nat) (live : Nat → Bool) : Array Entry := tab (buildTab (ofList (keep h n live)) (keep h n live).length ((keep h n live).length / 2)) (keep h n live).length

theorem compactTab_eq (h : Nat → Entry) (n : Nat) (live : Nat → Bool) (j : Nat) (hj : j < (compact h n live).2) : ofArr (compactTab h n live) j = (compact h n live).1 j := by
  unfold compactTab compact build at *
  rw [ofArr_tab _ _ _ hj, buildTab_eq _ _ (Nat.div_le_self _ 2) _ _ hj]

structure Sched where
  heap : Array Entry
  n : Nat
  live : Nat
  pend : List Nat
  seq : Nat

def staleMin : Nat := 64

def Sched.get (s : Sched) : Nat → Entry := ofArr s.heap

def Sched.empty : Sched := ⟨#[], 0, 0, [], 0⟩

def Sched.delay (s : Sched) (due : Int) : Sched :=
  { heap := tab (push s.get s.n ⟨due, s.seq + 1⟩) (s.n + 1), n := s.n + 1, live := s.live + 1, pend := s.pend ++ [s.seq + 1], seq := s.seq + 1 }

def Sched.drop (s : Sched) : Sched := { s with heap := tab (pop s.get (s.n - 1)) (s.n - 1), n := s.n - 1 }

def Sched.cancel (s : Sched) (q : Nat) : Sched × Bool :=
  if s.pend.contains q then
    let t := { s with pend := s.pend.erase q, live := s.live - 1 }
    if staleMin ≤ t.n - t.live ∧ t.n < (t.n - t.live) * 2 then
      ({ t with heap := compactTab t.get t.n t.pend.contains, n := (compact t.get t.n t.pend.contains).2 }, true)
    else (t, true)
  else (s, false)

def Sched.run (now : Int) (top : Nat) : Nat → Sched → Sched × List Nat
  | 0, s => (s, [])
  | f + 1, s =>
    if s.n = 0 then (s, [])
    else if now < (s.get 0).due ∨ top < (s.get 0).seq then (s, [])
    else if s.pend.contains (s.get 0).seq then
      let t := s.drop
      let r := Sched.run now top f { t with pend := s.pend.erase (s.get 0).seq, live := s.live - 1 }
      (r.1, (s.get 0).seq :: r.2)
    else Sched.run now top f s.drop

def Sched.peek : Nat → Sched → Sched
  | 0, s => s
  | f + 1, s => if 0 < s.n ∧ ¬ s.pend.contains (s.get 0).seq then Sched.peek f s.drop else s

def Sched.step (s : Sched) (now : Int) : Sched × List Nat × Option Int :=
  let r := Sched.run now s.seq s.n s
  let t := Sched.peek r.1.n r.1
  (t, r.2, if 0 < t.n then some (t.get 0).due else none)

end Schedule
