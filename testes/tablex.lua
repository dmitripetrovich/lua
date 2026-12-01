print("testing table helpers")

local function fails (f, ...)
  return not pcall(f, ...)
end

local function sorted (t)
  table.sort(t, function (a, b) return tostring(a) < tostring(b) end)
  return t
end

local function same (a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end


print("testing keys, values and count")

do
  local t = { 10, 20, x = "a", y = "b" }
  assert(same(sorted(table.keys(t)), { 1, 2, "x", "y" }))
  assert(same(sorted(table.values(t)), { 10, 20, "a", "b" }))
  assert(table.count(t) == 4)
  assert(#table.keys({}) == 0 and #table.values({}) == 0 and table.count({}) == 0)
  -- keys and values come in the same order
  local ks, vs = table.keys(t), table.values(t)
  for i = 1, #ks do assert(t[ks[i]] == vs[i]) end
  -- raw: metamethods are not used
  local proxy = setmetatable({}, { __index = { hidden = 1 }, __pairs = function () error("no") end })
  assert(table.count(proxy) == 0 and #table.keys(proxy) == 0)
  assert(fails(table.keys, "str") and fails(table.count))
end


print("testing map, filter and reduce")

do
  local t = { 1, 2, 3, 4 }
  local doubled = table.map(t, function (v) return v * 2 end)
  assert(same(doubled, { 2, 4, 6, 8 }) and doubled ~= t)
  local seen = {}
  table.map({ "a", "b" }, function (v, i) seen[#seen + 1] = ("%s%s"):format(v, i) end)
  assert(same(seen, { "a1", "b2" }))
  -- a nil result leaves a hole
  local holes = table.map({ 1, 2, 3 }, function (v) if v ~= 2 then return v end end)
  assert(holes[1] == 1 and holes[2] == nil and holes[3] == 3)

  assert(same(table.filter(t, function (v) return v % 2 == 0 end), { 2, 4 }))
  assert(same(table.filter(t, function (_, i) return i > 2 end), { 3, 4 }))
  assert(#table.filter({}, error) == 0)

  assert(table.reduce(t, function (acc, v) return ("%s%s"):format(acc, v) end) == "1234")
  assert(table.reduce(t, function (acc, v) return ("%s%s"):format(acc, v) end, "0") == "01234")
  assert(table.reduce({}, function () error("not called") end, "init") == "init")
  assert(table.reduce({ 5 }, function () error("not called") end) == 5)
  local idx = {}
  table.reduce({ "a", "b", "c" }, function (acc, v, i) idx[#idx + 1] = i; return acc end, 0)
  assert(same(idx, { 1, 2, 3 }))
  assert(table.reduce({ 1, 2 }, function () return nil end, 0) == nil)
  local ok, err = pcall(table.reduce, {}, function () end)
  assert(not ok and err:find("empty table and no initial value"))

  -- the sequence stops at the raw length
  local mt = setmetatable({ 1, 2 }, { __len = function () return 10 end, __index = function () return 99 end })
  assert(#table.map(mt, function (v) return v end) == 2)

  assert(fails(table.map, t) and fails(table.filter, t, 1) and fails(table.reduce, t))
  -- errors in callbacks propagate
  assert(select(2, pcall(table.map, t, function () error("cb", 0) end)) == "cb")
end


print("testing any and all")

do
  assert(table.any({ false, false }) == false)
  assert(table.any({ false, 0 }) == true)
  assert(table.any({}) == false and table.all({}) == true)
  assert(table.all({ 1, true, "x" }) == true and table.all({ 1, false }) == false)
  assert(table.any({ 1, 2, 3 }, function (v) return v > 2 end) == true)
  assert(table.all({ 1, 2, 3 }, function (v) return v > 0 end) == true)
  assert(table.all({ 1, 2, 3 }, function (v, i) return i < 3 end) == false)
  -- they stop at the first answer
  local calls = 0
  table.any({ 1, 2, 3 }, function (v) calls = calls + 1; return v == 1 end)
  assert(calls == 1)
  calls = 0
  table.all({ 1, 2, 3 }, function (v) calls = calls + 1; return v ~= 2 end)
  assert(calls == 2)
end


print("testing slice and reverse")

do
  local t = { 1, 2, 3, 4, 5 }
  assert(same(table.slice(t), t) and table.slice(t) ~= t)
  assert(same(table.slice(t, 2), { 2, 3, 4, 5 }))
  assert(same(table.slice(t, 2, 3), { 2, 3 }))
  assert(same(table.slice(t, -2), { 4, 5 }))
  assert(same(table.slice(t, 1, -2), { 1, 2, 3, 4 }))
  assert(same(table.slice(t, -100, 2), { 1, 2 }))
  assert(#table.slice(t, 4, 2) == 0 and #table.slice(t, 10) == 0 and #table.slice({}) == 0)
  assert(same(table.slice(t, 0, 2), { 1, 2 }))
  -- -n is the first item, below that is before it
  assert(same(table.slice(t, -5), t) and same(table.slice(t, -6), t))
  assert(same(table.slice(t, 1, -5), { 1 }) and #table.slice(t, 1, -6) == 0)
  assert(same(table.slice(t, math.mininteger, math.maxinteger), t))

  local r = { 1, 2, 3, 4, 5 }
  assert(table.reverse(r) == r and same(r, { 5, 4, 3, 2, 1 }))
  r = { 1, 2, 3, 4 }
  table.reverse(r)
  assert(same(r, { 4, 3, 2, 1 }))
  r = { 1, 2, 3, 4, 5 }
  table.reverse(r, 2, 4)
  assert(same(r, { 1, 4, 3, 2, 5 }))
  r = { 1, 2, 3, 4, 5 }
  table.reverse(r, -2)
  assert(same(r, { 1, 2, 3, 5, 4 }))
  assert(#table.reverse({}) == 0)
  if table.freeze then
    local ok, err = pcall(table.reverse, table.freeze({ 1, 2 }))
    assert(not ok and err:find("readonly"))
  end
end


print("testing merge")

do
  local dst = { a = 1, b = 2 }
  assert(table.merge(dst, { b = 20, c = 30 }, nil, { c = 300, [1] = "x" }) == dst)
  assert(dst.a == 1 and dst.b == 20 and dst.c == 300 and dst[1] == "x")
  local empty = {}
  assert(table.merge(empty) == empty and next(empty) == nil)
  -- raw: no metamethods of the sources or the destination
  local log = {}
  local guarded = setmetatable({}, { __newindex = function () log[#log + 1] = "set" end })
  local src = setmetatable({ k = 1 }, { __index = { hidden = 2 }, __pairs = function () error("no") end })
  table.merge(guarded, src)
  assert(rawget(guarded, "k") == 1 and rawget(guarded, "hidden") == nil and #log == 0)
  local self = { 1, 2 }
  table.merge(self, self)
  assert(same(self, { 1, 2 }))
  assert(fails(table.merge, {}, 1) and fails(table.merge, nil))
  if table.freeze then
    assert(fails(table.merge, table.freeze({}), { 1 }))
  end
end


print("testing equal")

do
  assert(table.equal({}, {}))
  assert(table.equal({ 1, 2, x = 3 }, { 1, 2, x = 3 }))
  assert(not table.equal({ 1, 2 }, { 1, 2, 3 }) and not table.equal({ 1, 2, 3 }, { 1, 2 }))
  assert(not table.equal({ x = 1 }, { y = 1 }))
  local inner = {}
  assert(table.equal({ inner }, { inner }))
  -- nested tables need 'deep'
  assert(not table.equal({ {} }, { {} }))
  assert(table.equal({ { 1, { 2 } } }, { { 1, { 2 } } }, true))
  assert(not table.equal({ { 1, { 2 } } }, { { 1, { 3 } } }, true))
  assert(not table.equal({ a = {} }, { a = 1 }, true))
  -- a table met twice is compared with each of its partners
  local s = { 1 }
  assert(not table.equal({ s, s }, { { 1 }, { 2 } }, true))
  assert(table.equal({ s, s }, { { 1 }, { 1 } }, true))
  -- keys are compared by identity, values deeply
  local k1, k2 = {}, {}
  assert(not table.equal({ [k1] = 1 }, { [k2] = 1 }, true))
  -- cycles
  local a, b = { 1 }, { 1 }
  a.self, b.self = a, b
  assert(table.equal(a, b, true))
  b[1] = 2
  assert(not table.equal(a, b, true))
  -- metatables are ignored
  assert(table.equal(setmetatable({}, { __eq = function () return false end }), {}))
  assert(table.equal({ 0/0 }, { 0/0 }) == false)  -- raw comparison
  assert(fails(table.equal, {}, 1))
end


print("testing deepcopy")

do
  local mt = { __index = { inherited = true } }
  local shared = { "s" }
  local src = setmetatable({ 1, { 2, { 3 } }, a = shared, b = shared, [shared] = "key" }, mt)
  src.self = src
  local copy = table.deepcopy(src)
  assert(copy ~= src and getmetatable(copy) == mt and copy.inherited)
  assert(copy[2] ~= src[2] and copy[2][2][1] == 3)
  assert(copy.self == copy)                       -- cycles point to the copy
  assert(copy.a == copy.b and copy.a ~= shared)   -- shared tables stay shared
  assert(copy[copy.a] == "key" and copy[shared] == nil)  -- table keys are copied too
  assert(table.equal(copy[2], src[2], true))
  copy[2][1] = 99
  assert(src[2][1] == 2)
  if table.freeze then
    local frozen = table.freeze({ { 1 } })
    local c = table.deepcopy(frozen)
    assert(not table.isfrozen(c))
    c[1][1] = 2
  end
  assert(fails(table.deepcopy, 1))
end


print("testing deep nesting")

do
  local function nest (n)
    local t = {}
    local cur = t
    for _ = 1, n do cur.n = {}; cur = cur.n end
    return t
  end
  local d = nest(100)
  local c = table.deepcopy(d)
  assert(c ~= d and table.equal(c, d, true) and table.equal(c, nest(100), true))
  assert(not table.equal(c, nest(99), true))
  -- too deep: an error, not a C stack overflow
  local t = nest(300)
  local ok, err = pcall(table.deepcopy, t)
  assert(not ok and err:find("too deeply nested"))
  ok, err = pcall(table.equal, t, nest(300), true)
  assert(not ok and err:find("too deeply nested"))
  -- a difference found early ends the comparison first
  assert(table.equal(t, { n = {} }, true) == false)
end


print("testing big tables")

do
  local big = {}
  for i = 1, 100000 do big[i] = i end
  assert(#table.map(big, function (v) return v end) == 100000)
  assert(table.count(big) == 100000)
  assert(#table.slice(big, 2) == 99999)
  local h = {}
  for i = 1, 50000 do h[("k%s"):format(i)] = { i } end
  assert(table.equal(h, table.deepcopy(h), true))
end

print("testing positions and identity")

do
  local r = { 1, 2, 3 }
  assert(table.reverse(r, 0, 100) == r and r[1] == 3 and r[3] == 1)
  local t = { {} }
  assert(table.equal(t, t) and table.equal(t, t, true))
end

print("OK")
