import Proofs

def lstr (bs : List Nat) : String := "\"" ++ String.join (bs.map fun b => "\\" ++ toString b) ++ "\""

def lint (v : Int) : String := if v = -0x8000000000000000 then "math.mininteger" else toString v

def row (xs : List String) : String := "{" ++ ", ".intercalate xs ++ "}"

def rows (name : String) (rs : List String) : String := name ++ " = {\n" ++ String.join (rs.map fun r => "  " ++ r ++ ",\n") ++ "},\n"

def lcg (n seed : Nat) : List Nat := (List.range n).foldl (fun (acc : List Nat × Nat) _ => let s := (acc.2 * 6364136223846793005 + 1442695040888963407) % 0x10000000000000000; (acc.1 ++ [s / 0x100000000], s)) ([], seed) |>.1

def utf8Points : List Nat :=
  [0, 1, 0x7f, 0x80, 0x7ff, 0x800, 0xfff, 0xd7ff, 0xd800, 0xdbff, 0xdc00, 0xdfff, 0xe000, 0xfffd, 0xffff, 0x10000, 0x10ffff, 0x110000, 0x1fffff, 0x200000, 0x3ffffff, 0x4000000, 0x7fffffff] ++ (lcg 200 1).map (· % 0x80000000) ++ (lcg 200 2).map (· % 0x110000)

def utf8Encode : List String := utf8Points.map fun c => row [toString c, lstr (Utf8.encode c)]

def tails : List (List Nat) :=
  (List.range 6).flatMap fun k => [List.replicate (k + 1) 0x80, List.replicate (k + 1) 0xbf, 0x7f :: List.replicate k 0x80, 0xc0 :: List.replicate k 0x80, List.replicate k 0x80 ++ [0], List.replicate k 0x81 ++ [0xbf]]

def result (r : Option (Nat × Nat)) : List String := match r with
  | some (c, n) => [toString c, toString n]
  | none => ["false", "0"]

def encodeAs (k c : Nat) : List Nat :=
  let lead := [0, 0, 0xC0, 0xE0, 0xF0, 0xF8, 0xFC].getD k 0
  (lead + c / 64 ^ (k - 1)) :: (List.range (k - 1)).reverse.map fun i => 0x80 + c / 64 ^ i % 64

def overlongs : List (List Nat) :=
  [(2, 0x80), (3, 0x800), (4, 0x10000), (5, 0x200000), (6, 0x4000000)].flatMap fun (k, m) => [encodeAs k (m - 1), encodeAs k m, encodeAs k 0, encodeAs k (m / 2)]

def utf8Decode : List String :=
  let inputs := (List.range 256).flatMap (fun b => [b] :: tails.map (b :: ·)) ++ utf8Points.map Utf8.encode ++ overlongs
  inputs.map fun bs => row ([lstr bs] ++ result (Utf8.decode true bs) ++ result (Utf8.decode false bs))

def intPoints : List Int :=
  let base : List Int := [0, 1, 31, 32, 33, 127, 128, 129, 255, 256, 257, 32767, 32768, 65535, 65536, 0x7fffffff, 0x80000000, 0xffffffff, 0x100000000, 0x7fffffffffffffff]
  base ++ base.map (fun v => -v) ++ [-0x8000000000000000, -0x7fffffffffffffff] ++ (lcg 100 3).map (fun (r : Nat) => (r : Int) - 0x80000000) ++ (lcg 100 4).map (fun (r : Nat) => ((r : Int) * 0x100000000 + r) % 0x10000000000000000 - 0x8000000000000000)

def ints : List String := intPoints.map fun v => row [lint v, lstr (Msgpack.encodeInt v), lstr (Msgpack.encodeSint v)]

def headerPoints : List Nat := [0, 1, 15, 16, 17, 31, 32, 33, 255, 256, 65535, 65536, 70000]

def headers : List String := headerPoints.map fun n => row [toString n, lstr (Msgpack.header Msgpack.array n), lstr (Msgpack.header Msgpack.map n), lstr (Msgpack.header Msgpack.str n), lstr (Msgpack.header Msgpack.strCompat n), lstr (Msgpack.header Msgpack.bin n)]

def slicePoints : List Int := (List.range 17).map (fun (k : Nat) => (k : Int) - 8) ++ [-0x8000000000000000, 0x7fffffffffffffff]

def slices : List String :=
  [0, 1, 2, 5, 7].flatMap fun (n : Int) => slicePoints.flatMap fun i => slicePoints.map fun j =>
    let r := Slice.strRange i j n
    row [lint i, lint j, toString n, lint r.1, lint r.2]

def insertBy (e : Schedule.Entry) : List Schedule.Entry → List Schedule.Entry
  | [] => [e]
  | x :: xs => if Schedule.before e x then e :: x :: xs else x :: insertBy e xs

def order (dues : List Nat) : List Nat :=
  let es := (List.range dues.length).zip dues |>.map fun (i, d) => ({ due := d, seq := i + 1 } : Schedule.Entry)
  (es.foldl (fun acc e => insertBy e acc) []).map (·.seq)

def schedules : List String :=
  (List.range 12).map fun k =>
    let dues := (lcg (5 + 9 * k) (10 + k)).map (· % (2 + k))
    row [row (dues.map toString), row ((order dues).map toString)]

def heapCmds (k : Nat) : List (Nat × Nat) :=
  let p := 10 + 37 * k
  let w := [1, 3, 9, 40, 1000].getD (k % 5) 1
  let r := (lcg (12 * p + 8) (200 + k)).toArray
  let ri := fun i => r.getD i 0
  let round := fun (j : Nat) => (let b := 4 * p * j; (List.range p).map (fun i => (0, ri (b + i) % (w + 1))) ++ (List.range p).map (fun i => (1, j * (p + p / 4) + ri (b + p + i) % p + 1)) ++ (List.range (p / 4)).map (fun i => (0, ri (b + 2 * p + i) % (w + 1))) ++ [(2, ri (b + 3 * p) % (w + 1))] : List (Nat × Nat))
  round 0 ++ round 1 ++ round 2 ++ [(2, w / 2), (2, w + 1)]

def mixCmds (k : Nat) : List (Nat × Nat) :=
  let r := (lcg 1600 (300 + k)).toArray
  let w := [2, 50].getD (k % 2) 2
  let step := fun (acc : List (Nat × Nat) × Nat) (i : Nat) =>
    let a := r.getD (2 * i) 0
    let b := r.getD (2 * i + 1) 0
    if a % 20 < 9 ∨ acc.2 = 0 then ((0, b % (w + 1)) :: acc.1, acc.2 + 1)
    else if a % 20 < 19 then ((1, b % acc.2 + 1) :: acc.1, acc.2)
    else ((2, b % 3) :: acc.1, acc.2)
  (((List.range 800).foldl step ([], 0)).1.reverse) ++ [(2, w + 1)]

def replay (cmds : List (Nat × Nat)) : String :=
  let go := fun (acc : Schedule.Sched × Int × List String) (c : Nat × Nat) =>
    let (s, now, out) := acc
    if c.1 = 0 then (s.delay (now + c.2), now, row ["\"d\"", lint (now + c.2)] :: out)
    else if c.1 = 1 then
      let r := s.cancel c.2
      (r.1, now, row ["\"c\"", toString c.2, toString r.2] :: out)
    else
      let t := now + c.2
      let r := s.step t
      (r.1, t, row ["\"s\"", lint t, row (r.2.1.map toString), match r.2.2 with | some d => lint d | none => "false"] :: out)
  row (cmds.foldl go (Schedule.Sched.empty, 0, [])).2.2.reverse

def heaps : List String := (List.range 8).map (fun k => replay (heapCmds k)) ++ (List.range 4).map (fun k => replay (mixCmds k))

def rnd (s : Nat) : Nat := (s * 6364136223846793005 + 1442695040888963407) % 0x10000000000000000

def toDocs : List Msgpack.Doc → Msgpack.Docs
  | [] => .nil
  | c :: cs => .cons c (toDocs cs)

def toPairs : List Msgpack.Doc → Msgpack.Pairs
  | k :: v :: ps => .cons k v (toPairs ps)
  | _ => .nil

def gdoc : Nat → Nat → Msgpack.Doc
  | 0, _ => .leaf
  | f + 1, s =>
    let r := rnd s
    let c := r / 0x100000000 % 6
    if c < 2 then .leaf
    else if c < 4 then .arr (toDocs ((List.range (r / 0x1000000000 % 4)).map fun i => gdoc f (rnd (r + i))))
    else .map (toPairs ((List.range (2 * (r / 0x1000000000 % 3))).map fun i => gdoc f (rnd (r + i))))

def nestA : Nat → Msgpack.Doc
  | 0 => .leaf
  | n + 1 => .arr (.cons (nestA n) .nil)

def emptyA : Nat → Msgpack.Doc
  | 0 => .leaf
  | 1 => .arr .nil
  | n + 1 => .arr (.cons .leaf (.cons (emptyA n) .nil))

def emptyM : Nat → Msgpack.Doc
  | 0 => .leaf
  | 1 => .map .nil
  | n + 1 => .map (.cons .leaf (emptyM n) .nil)

def keyM : Nat → Msgpack.Doc
  | 0 => .leaf
  | 1 => .map .nil
  | n + 1 => .map (.cons (keyM n) .leaf (.cons .leaf .leaf .nil))

def mixed : Nat → Msgpack.Doc
  | 0 => .arr .nil
  | n + 1 => if n % 2 = 0 then .arr (.cons .leaf (.cons (mixed n) (.cons (.map .nil) .nil))) else .map (.cons .leaf (.arr .nil) (.cons .leaf (mixed n) .nil))

mutual
def luaDoc : Msgpack.Doc → String
  | .leaf => "true"
  | .arr cs => "{" ++ ", ".intercalate (luaDocs cs) ++ "}"
  | .map ps => "{" ++ ", ".intercalate (luaPairs 1 ps) ++ "}"
def luaDocs : Msgpack.Docs → List String
  | .nil => []
  | .cons c cs => luaDoc c :: luaDocs cs
def luaPairs (i : Nat) : Msgpack.Pairs → List String
  | .nil => []
  | .cons k v ps => ((match k with | .leaf => "k" ++ toString i | k => "[" ++ luaDoc k ++ "]") ++ " = " ++ luaDoc v) :: luaPairs (i + 1) ps
end

def docPoints : List Msgpack.Doc :=
  [.leaf, .arr .nil, .map .nil] ++ (List.range 7).flatMap (fun n => [nestA (n + 1), emptyA (n + 1), emptyM (n + 1), keyM (n + 1), mixed n]) ++ [nestA 31, nestA 32, nestA 33, emptyA 32, emptyA 33, emptyM 33, keyM 33, mixed 32, nestA 90] ++ (List.range 60).map (fun i => gdoc 7 (500 + i))

def depthLimits (x : Msgpack.Doc) : List Nat :=
  if x.depth ≤ 8 then (List.range (x.depth + 2)).map (· + 1) else [1, 2, x.depth - 1, x.depth, x.depth + 1, 32]

def depths : List String := docPoints.map fun x =>
  row [lstr x.bytes, toString x.depth, luaDoc x, row ((depthLimits x).map fun d => row [toString d, toString (match Msgpack.scan d [] x.toks with | .ok [] => true | _ => false), toString (x.packs d 0)])]

def main (args : List String) : IO Unit := do
  let path := args.headD "build/lean/vectors.lua"
  IO.FS.writeFile path ("return {\n" ++ rows "utf8encode" utf8Encode ++ rows "utf8decode" utf8Decode ++ rows "ints" ints ++ rows "headers" headers ++ rows "slices" slices ++ rows "schedules" schedules ++ rows "heaps" heaps ++ rows "depths" depths ++ "}\n")
