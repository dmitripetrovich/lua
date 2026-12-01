print("testing the C code against the Lean vectors")

local path = _vectors or "../build/lean/vectors.lua"
local f = io.open(path, "r")
if not f then
  error(("Lean vectors not found at '%s': run 'make test', which builds them with Lean's lake"):format(path))
end
f:close()
local V = dofile(path)

local function same (a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end


print("testing utf8 encoding")

do
  for _, v in ipairs(V.utf8encode) do
    local c, bytes = v[1], v[2]
    assert(utf8.char(c) == bytes, c)
    assert(utf8.codepoint(bytes, 1, 1, true) == c, c)
    local scalar = c <= 0x10FFFF and not (c >= 0xD800 and c <= 0xDFFF)
    local ok, got = pcall(utf8.codepoint, bytes)
    assert(ok == scalar and (not ok or got == c), c)
  end
end


print("testing utf8 decoding")

do
  local function check (bytes, lax, c, n)
    local ok, got = pcall(utf8.codepoint, bytes, 1, 1, lax)
    if c == false then
      assert(not ok, bytes:byte(1, -1))
    else
      assert(ok and got == c, bytes:byte(1, -1))
      assert(utf8.len(bytes:sub(1, n), 1, -1, lax) == 1)
    end
  end
  for _, v in ipairs(V.utf8decode) do
    check(v[1], false, v[2], v[3])
    check(v[1], true, v[4], v[5])
  end
end


local msgpack = package.preload.msgpack and require "msgpack"

if not msgpack then
  print("\n >>> no msgpack library: skipping msgpack vectors <<<\n")
elseif math.maxinteger == 0x7fffffffffffffff then
  print("testing msgpack integers")
  local unsigned = msgpack.with({ unsigned = true })
  local signed = msgpack.with({ unsigned = false })
  for _, v in ipairs(V.ints) do
    local n, ib, sb = v[1], v[2], v[3]
    assert(unsigned.pack(n) == ib, n)
    assert(signed.pack(n) == sb, n)
    assert(math.type(msgpack.unpack(ib)) == "integer" and msgpack.unpack(ib) == n, n)
    assert(math.type(msgpack.unpack(sb)) == "integer" and msgpack.unpack(sb) == n, n)
  end
else
  print("\n >>> integers are not 64 bits: skipping msgpack integer vectors <<<\n")
end


if msgpack then
  print("testing msgpack headers")
  local compat = msgpack.with({ string_compat = true })
  local binary = msgpack.with({ string_binary = true })
  local function prefix (s, h) return s:sub(1, #h) == h end
  for _, v in ipairs(V.headers) do
    local n = v[1]
    local arr, map = {}, {}
    for i = 1, n do arr[i] = true; map[("k%s"):format(i)] = true end
    local s = string.rep("a", n)
    assert(prefix(msgpack.pack(arr), v[2]), n)
    assert(n == 0 or prefix(msgpack.pack(map), v[3]), n)
    assert(prefix(msgpack.pack(s), v[4]), n)
    assert(prefix(compat.pack(s), v[5]), n)
    assert(prefix(binary.pack(s), v[6]), n)
  end
end


if msgpack then
  print("testing msgpack nesting depth")
  for _, v in ipairs(V.depths) do
    local bytes, depth, tbl = v[1], v[2], v[3]
    for _, w in ipairs(v[4]) do
      local d, decodes, encodes = w[1], w[2], w[3]
      local ok, err = pcall(msgpack.with({ decode_max_depth = d }).unpack, bytes)
      assert(ok == decodes and (ok or string.find(err, "nests too deeply", 1, true)), ("decode depth %s limit %s"):format(depth, d))
      ok, err = pcall(msgpack.with({ max_depth = d }).pack, tbl)
      assert(ok == encodes and (ok or string.find(err, "nesting depth exceeded", 1, true)), ("encode depth %s limit %s"):format(depth, d))
    end
  end
end


print("testing slice positions")

do
  local alpha = {}
  for k = 1, 7 do alpha[k] = utf8.char(0x3B0 + k) end
  for _, v in ipairs(V.slices) do
    local i, j, n, s, e = v[1], v[2], v[3], v[4], v[5]
    local bytes, chars, list, want, wantc, wantl = {}, {}, {}, {}, {}, {}
    for k = 1, n do
      bytes[k] = string.char(96 + k)
      chars[k] = alpha[k]
      list[k] = k
    end
    for k = s, e do
      want[#want + 1] = bytes[k]
      wantc[#wantc + 1] = chars[k]
      wantl[#wantl + 1] = k
    end
    local str, ustr = table.concat(bytes), table.concat(chars)
    assert(string.sub(str, i, j) == table.concat(want), ("%s %s %s"):format(i, j, n))
    assert(utf8.sub(ustr, i, j) == table.concat(wantc), ("%s %s %s"):format(i, j, n))
    assert(same(table.slice(list, i, j), wantl), ("%s %s %s"):format(i, j, n))
    local r = table.reverse(table.slice(list), i, j)
    for k = 1, n do
      local expect = (k >= s and k <= e) and s + e - k or k
      assert(r[k] == expect, ("%s %s %s"):format(i, j, n))
    end
  end
end


if package.preload.task or package.loaded.task then
  print("testing task order")
  local task = require "task"
  local now = 0
  task.setclock(function () return now end)
  for _, v in ipairs(V.schedules) do
    local dues, order, got, last = v[1], v[2], {}, 0
    for idx, d in ipairs(dues) do
      task.delay(d, function () got[#got + 1] = idx end)
      if d > last then last = d end
    end
    now = now + last
    task.step()
    assert(same(got, order))
  end

  print("testing the task heap")
  for n, ops in ipairs(V.heaps) do
    local threads, got = {}, {}
    now = 0
    local count, nextat = task.step()
    assert(count == 0 and nextat == nil, "the task heap is not empty")
    for k, op in ipairs(ops) do
      if op[1] == "d" then
        local idx = #threads + 1
        threads[idx] = task.delay(op[2] - now, function () got[#got + 1] = idx end)
      elseif op[1] == "c" then
        assert(task.cancel(threads[op[2]]) == op[3], ("heap %s cancel at op %s"):format(n, k))
      else
        now = op[2]
        got = {}
        count, nextat = task.step()
        assert(same(got, op[3]) and count == #op[3], ("heap %s run order at op %s"):format(n, k))
        assert(nextat == (op[4] or nil), ("heap %s next due at op %s"):format(n, k))
      end
    end
  end
  task.setclock(nil)
end

print("OK")
