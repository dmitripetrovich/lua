local runs = rawget(_G, "RUNS") or 3
local only = {}
for _, name in ipairs(arg or {}) do only[name] = true end

local function fib (n) if n < 2 then return n end return fib(n - 1) + fib(n - 2) end

local function shuffled (n, str)
  local t, x = {}, 1
  for i = 1, n do
    x = (x * 1103515245 + 12345) % 2147483648
    t[i] = str and ("k%s"):format(x) or x
  end
  return t
end

local benches = {}
local function bench (name, setup, run)
  benches[#benches + 1] = { name = name, setup = setup, run = run }
end

bench("fib", nil, function () assert(fib(30) == 832040) end)
bench("loop", nil, function () local s = 0 for i = 1, 3e7 do s = s + i % 7 end assert(s > 0) end)
bench("tables", nil, function ()
  local t = {}
  for i = 1, 2e6 do t[i] = { x = i, y = i * 2 } end
  local s = 0
  for i = 1, #t do s = s + t[i].x + t[i].y end
  assert(s == 3 * 2e6 * (2e6 + 1) / 2)
end)
bench("pairs", function () local t = {} for i = 1, 1e5 do t[("k%s"):format(i)] = i end return t end, function (t)
  local s = 0
  for _ = 1, 50 do for _, v in pairs(t) do s = s + v end end
  assert(s == 50 * 1e5 * (1e5 + 1) / 2)
end)
bench("ipairs", function () local t = {} for i = 1, 1e6 do t[i] = i end return t end, function (t)
  local s = 0
  for _ = 1, 20 do for _, v in ipairs(t) do s = s + v end end
  assert(s == 20 * 1e6 * (1e6 + 1) / 2)
end)
bench("strings", nil, function ()
  local n = 0
  for i = 1, 3e5 do n = n + #(("item%d"):format(i):upper():gsub("%d", "x")) end
  assert(n > 0)
end)
bench("concat", nil, function ()
  local p = {}
  for i = 1, 1e6 do p[i] = tostring(i) end
  assert(#table.concat(p, ",") > 1e6)
end)
bench("methods", nil, function ()
  local mt = {}
  mt.__index = mt
  function mt:inc (n) self.v = self.v + n end
  local o = setmetatable({ v = 0 }, mt)
  for _ = 1, 1e7 do o:inc(1) end
  assert(o.v == 1e7)
end)
bench("closures", nil, function ()
  local s = 0
  for i = 1, 3e6 do local f = function (x) return x + i end s = s + f(1) end
  assert(s > 0)
end)
bench("mathlib", nil, function ()
  local s = 0
  for i = 1, 1e7 do s = s + math.floor(i / 3) + math.abs(-i) end
  assert(s > 0)
end)
bench("sort", function () return shuffled(4e5) end, function (t)
  local c = table.move(t, 1, #t, 1, {})
  table.sort(c)
  assert(c[1] <= c[2])
end)
bench("sortcmp", function () return shuffled(4e5) end, function (t)
  local c = table.move(t, 1, #t, 1, {})
  table.sort(c, function (a, b) return a > b end)
  assert(c[1] >= c[2])
end)
bench("sortstr", function () return shuffled(4e5, true) end, function (t)
  local c = table.move(t, 1, #t, 1, {})
  table.sort(c)
  assert(c[1] <= c[2])
end)

if package.preload.json then
  local json = require "json"
  bench("json", function ()
    local t = {}
    for i = 1, 2e4 do t[i] = { id = i, name = ("item%s"):format(i), score = i / 7, tags = { "a", "b" }, ok = i % 2 == 0 } end
    return t
  end, function (t)
    for _ = 1, 5 do assert(#json.decode(json.encode(t)) == #t) end
  end)
end

if package.preload.msgpack then
  local msgpack = require "msgpack"
  bench("msgpack", function ()
    local t = {}
    for i = 1, 2e4 do t[i] = { id = i, name = ("item%s"):format(i), score = i / 7, tags = { "a", "b" }, ok = i % 2 == 0 } end
    return t
  end, function (t)
    for _ = 1, 10 do assert(#msgpack.unpack(msgpack.pack(t)) == #t) end
  end)
end

if rawget(_G, "vec3") then
  bench("vectors", nil, function ()
    local p, v = vec3(0, 0, 0), vec3(1, 2, 3)
    for _ = 1, 3e6 do p = p + v * 0.5 end
    assert(p.x > 0)
  end)
  bench("matrices", nil, function ()
    local m, r = mat4(), mat4()
    for i = 1, 3e5 do m = m * r end
    assert(m == mat4())
  end)
end

if string.buffer then
  bench("strbuf", nil, function ()
    local b = string.buffer()
    for i = 1, 1e6 do b:put(i, ",") end
    assert(#b > 1e6)
  end)
end

local known = {}
for _, b in ipairs(benches) do known[b.name] = true end
for name in pairs(only) do
  if not known[name] then error(("unknown benchmark '%s' (or its feature is not built)"):format(name), 0) end
end

print(("%s, best of %d runs"):format(_VERSION, runs))
for _, b in ipairs(benches) do
  if next(only) == nil or only[b.name] then
    local data = b.setup and b.setup()
    local best = math.huge
    for _ = 1, runs do
      collectgarbage()
      local t0 = os.clock()
      b.run(data)
      local dt = os.clock() - t0
      if dt < best then best = dt end
    end
    print(("%-10s %8.3f s"):format(b.name, best))
  end
end
