print("testing host APIs")

if T == nil then
  (Message or print)('\n >>> testC not active: skipping host API tests <<<\n')
  return
end

local function spin ()
  local i = 0
  while true do i = i + 1 end
end


if T.setbudget then
  print("testing the budget")

  -- a budget function that raises an error stops the script
  T.setbudget(1000, function () error("out of budget", 0) end)
  local ok, err = pcall(spin)
  local calls = T.setbudget()
  assert(not ok and err == "out of budget" and calls == 1)

  -- the error goes through the message handler, like any other
  T.setbudget(1000, function () error("stop", 0) end)
  local ok2, msg = xpcall(spin, function (m) return ("handled: %s"):format(m) end)
  T.setbudget()
  assert(not ok2 and msg == "handled: stop")

  -- loop iterations count
  T.setbudget(100)
  for _ = 1, 10000 do end
  local n = T.setbudget()
  assert(n >= 95 and n <= 105, n)

  -- calls count too
  T.setbudget(100)
  local function f () end
  for _ = 1, 1000 do f() end
  n = T.setbudget()
  assert(n >= 19 and n <= 21, n)
  -- calls of C functions too, through a fast call or not
  T.setbudget(100)
  for _ = 1, 1000 do rawlen("") end
  n = T.setbudget()
  assert(n >= 19 and n <= 21, n)
  T.setbudget(100)
  for i = 1, 1000 do math.abs(i) end
  n = T.setbudget()
  assert(n >= 19 and n <= 21, n)

  -- so do the loops of library functions (GRIT_POWER_CHECKHOOK)
  local t = {}
  for i = 1, 100000 do t[i] = i end
  T.setbudget(1000)
  assert(table.count(t) == 100000)
  n = T.setbudget()
  assert(n >= 90 and n <= 110, n)
  -- and the C library's own charges (lua_charge: msgpack encoding), which run the
  -- budget function with the state unlocked like any other
  T.setbudget(1000)
  assert(#require("msgpack").pack(t) > 100000)
  n = T.setbudget()
  assert(n >= 90, n)
  -- the utf8 functions charge as their loops go, not once at the end, so the
  -- budget can stop them partway through a huge string
  local text, conts = ("aé"):rep(50000), "\xC2" .. ("\x80"):rep(100000)
  local charged = {
    function () return utf8.len(text) end,
    function () return utf8.offset(text, 100000) end,
    function () return utf8.offset(conts, 0, #conts) end,
    utf8.len16 and function () return utf8.len16(text) end,
    utf8.strcmputf8i and function () return utf8.strcmputf8i(text, text) end,
    utf8.sub and function () return utf8.sub(text, 2, -2) end,
    utf8.reverse and function () return utf8.reverse(text) end,
    utf8.width and function () return utf8.width(text) end,
  }
  for i = 1, 8 do
    if charged[i] then
      T.setbudget(1000)
      charged[i]()
      n = T.setbudget()
      assert(n >= 90, ("utf8 case %d: %d budget calls"):format(i, n))
    end
  end
  T.setbudget(1000, function () error("out of budget", 0) end)
  local ok, err = pcall(utf8.len, text)
  assert(not ok and err == "out of budget" and T.setbudget() == 1)

  -- the budget function's own work doesn't call it again
  local depth, deepest = 0, 0
  T.setbudget(10, function ()
    depth = depth + 1
    deepest = math.max(deepest, depth)
    for _ = 1, 100 do end
    depth = depth - 1
  end)
  for _ = 1, 1000 do end
  n = T.setbudget()
  assert(deepest == 1 and n >= 10, n)

  -- inside a coroutine, the error ends the coroutine
  T.setbudget(1000, function () error("co budget", 0) end)
  local co = coroutine.create(spin)
  local okc, errc = coroutine.resume(co)
  T.setbudget()
  assert(not okc and errc == "co budget" and coroutine.status(co) == "dead")

  -- a budget of 0 removes it: nothing counts
  T.setbudget(10)
  T.setbudget(0)
  for _ = 1, 10000 do end
  assert(T.setbudget() == 0)
end


if T.gcpace then
  print("testing GC pacing")
  local wasrunning = collectgarbage("isrunning")
  collectgarbage("restart")
  local oldmode = collectgarbage("incremental")
  -- (a big pause: memory that isn't in objects can't make a cycle due)
  local oldpause = collectgarbage("param", "pause", 10000)
  -- (enough live objects that a cycle stopped after one step has work left)
  local keep = {}
  for i = 1, 20000 do keep[i] = {} end
  -- in the middle of a cycle, a 'done' that says yes at once stops it
  T.gcstate("propagate")
  local res, asked = T.gcpace(1)
  assert(res == 0 and asked == 1 and T.gcstate() ~= "pause")
  -- and one that never says yes finishes the cycle
  res = T.gcpace(1 << 30)
  assert(res == 1 and T.gcstate() == "pause")
  -- in the pause, it starts a cycle only when one is due
  res, asked = T.gcpace(1 << 30)
  assert(res == 0 and asked == 0 and T.gcstate() == "pause")
  collectgarbage("param", "pause", 0)
  collectgarbage()  -- now the next cycle is due at once
  res, asked = T.gcpace(1 << 30)
  assert(res == 1 and asked >= 1 and T.gcstate() == "pause")
  collectgarbage("param", "pause", 10000)
  collectgarbage()
  -- a step multiplier of 0 still makes progress
  local oldmul = collectgarbage("param", "stepmul", 0)
  T.gcstate("propagate")
  res, asked = T.gcpace(1)
  assert(res == 0 and asked == 1)
  assert(T.gcpace(1 << 30) == 1 and T.gcstate() == "pause")
  collectgarbage("param", "stepmul", oldmul)
  -- a stopped collector does nothing
  T.gcstate("propagate")
  collectgarbage("stop")
  res, asked = T.gcpace(1 << 30)
  assert(res == 0 and asked == 0 and T.gcstate() == "propagate")
  collectgarbage("restart")
  assert(T.gcpace(1 << 30) == 1)
  -- generational mode: a minor collection when one is due; 'done' is
  -- never asked
  local oldminor = collectgarbage("param", "minormul", 20)
  collectgarbage("generational")
  res, asked = T.gcpace(1 << 30)
  assert(res == 0 and asked == 0)
  collectgarbage("param", "minormul", 0)
  collectgarbage("step")  -- now the next minor collection is due at once
  res, asked = T.gcpace(1 << 30)
  assert(res == 1 and asked == 0)
  collectgarbage("param", "minormul", oldminor)
  keep = nil
  collectgarbage(oldmode)
  collectgarbage("param", "pause", oldpause)
  if not wasrunning then collectgarbage("stop") end
end


if T.setallowance then
  print("testing the allowance")
  local MB = 1 << 20
  local half = string.rep("y", 600 * 1024)
  local commas = string.rep("a,", 300000)
  local z = string.rep("z", 900 * 1024)
  local parts = {}
  for i = 1, 9 do parts[i] = string.rep("p", 100 * 1024) end
  local z6, z3 = string.rep("z", 600 * 1024), string.rep("z", 300 * 1024)
  T.setallowance(MB)
  assert(T.allows(1000) and not T.allows(2 * MB))
  local ok, err = pcall(string.rep, "x", 4 * MB)
  assert(not ok and err:find("resulting string too large"), err)
  T.setallowance(MB)
  ok, err = pcall(function () return half .. half end)
  assert(not ok and err:find("string length overflow"), err)
  T.setallowance(MB)
  ok, err = pcall(string.split, commas)
  assert(not ok and err:find("resulting table too large"), err)
  T.setallowance(MB)
  local b = string.buffer()
  ok, err = pcall(b.put, b, z, z)
  assert(not ok and err:find("string buffer too large"), err)
  -- what is already allocated counts: growing a buffer bit by bit can't
  -- get past the allowance
  T.setallowance(MB)
  ok, err = pcall(table.concat, {half, half})
  assert(not ok and err:find("resulting string too large"), err)
  T.setallowance(MB)
  ok, err = pcall(string.format, "%s%s", half, half)
  assert(not ok and err:find("resulting string too large"), err)
  -- a buffer that can't grow by half (or double) again still gets the
  -- exact room it needs
  T.setallowance(MB)
  assert(#table.concat(parts) == 900 * 1024)
  T.setallowance(MB)
  b = string.buffer()
  b:put(z6)
  b:put(z3)
  assert(#b == 900 * 1024)
  T.setallowance()
  assert(T.allows(1 << 40))
  assert(#string.rep("x", 4 * MB) == 4 * MB)
  half, commas, z, parts, z6, z3, b = nil
  collectgarbage()
end


if T.limitstate then
  print("testing states with a memory limit")
  local MB = 1 << 20
  local function run (limit, code)
    local ok, res, used, freed = T.limitstate(limit, code)
    assert(freed, "memory left after lua_close")
    assert(limit == 0 or used <= limit, used)
    return ok, res
  end
  local ok, res = run(0, "return 1 + 1")
  assert(ok and res == "2")
  ok, res = run(MB, "local t = {} for i = 1, 1e7 do t[i] = i end return #t")
  assert(not ok and res == "not enough memory", res)
  ok, res = run(MB, "local t = {} for i = 1, 1e7 do t[i] = {} end")
  assert(not ok and res == "not enough memory", res)
  -- a script that catches the error goes on running
  ok, res = run(MB, [[
    local ok, e = pcall(function () local t = {} for i = 1, 1e7 do t[i] = {} end end)
    collectgarbage()
    local s = {}
    for i = 1, 1000 do s[i] = i end
    return ("%s %s %s"):format(tostring(ok), e, #s)]])
  assert(ok and res == "false not enough memory 1000", res)
  -- big strings and tables are refused before they are built
  ok, res = run(MB, "return #string.rep('x', 4 * 2^20)")
  assert(not ok and res:find(T.setallowance and "resulting string too large" or "not enough memory"), res)
  ok, res = run(3 * MB, "local b = {} for i = 1, 300 do b[i] = string.rep('y', 8192) end return #table.concat(b)")
  assert(not ok and res:find(T.setallowance and "resulting string too large" or "not enough memory"), res)
  ok, res = run(3 * MB, "local b = {} for i = 1, 100 do b[i] = string.rep('y', 8192) end return #table.concat(b)")
  assert(ok and res == tostring(100 * 8192), res)
end


if T.sandboxstate then
  print("testing sandboxed states")
  local function run (code)
    local ok, res = T.sandboxstate(code)
    assert(ok, res)
    return res
  end
  -- the debug library keeps only what can't reach outside the script
  assert(run([[
    local have = {}
    for k in pairs(debug) do have[#have + 1] = k end
    table.sort(have)
    return table.concat(have, " ")
  ]]) == "getinfo getmetatable getupvalue setmetatable traceback")
  -- no binary chunks
  assert(run([[
    local f, e = load(string.dump(function () end))
    return ("%s %s"):format(tostring(f), e)
  ]]) == "nil attempting to load a binary chunk (disabled in a sandbox)")
  -- no addresses: an opaque id per object, the same everywhere
  assert(run([[
    local t, u = {}, {}
    local id = tostring(t):match("^table: (%x+)$")
    assert(#id == 16 and tostring(t) == ("table: %s"):format(id) and tostring(u) ~= tostring(t))
    assert(string.format("%p", t) == id and $"{t}" == tostring(t))
    assert(tostring(print):match("^builtin: %x+$") or tostring(print):match("^function: %x+$"))
    assert(not tostring(io.stdout):find("0x"))
    return "ok"
  ]]) == "ok")
  -- userdata metatables can't be swapped or have their __gc replaced
  assert(run([[
    assert(not pcall(debug.setmetatable, io.stdout, {}))
    local ok, e = pcall(function () getmetatable(io.stdout).__gc = print end)
    assert(not ok and e:find("metatable variable '__gc' is read-only", 1, true))
    assert(not pcall(debug.getupvalue, print, 1))
    return "ok"
  ]]) == "ok")
  -- sandboxing a running state: functions already loaded refuse to run
  assert(T.sandbox() == false)
  local debug = require "debug"
  local getregistry, sethook = debug.getregistry, debug.sethook
  T.sandbox(true)
  local ok, e = pcall(getregistry)
  assert(not ok and e:find("debug.getregistry is not available in a sandbox"))
  assert(not pcall(sethook, print, "l"))
  assert(not load(string.dump(function () end)))
  assert(tostring({}):match("^table: %x+$") and not tostring({}):find("0x"))
  assert(T.sandbox(false) == true)
  assert(type(getregistry()) == "table" and load(string.dump(function () return 1 end))() == 1)
end


if T.undumphook then
  print("testing the undump hook")
  local chunk = string.dump(function (a) return a + 1 end)
  T.undumphook("accept")
  local g = assert(load(chunk, "c", "b"))
  assert(g(1) == 2)
  local size, signed = T.undumphook("reject")
  assert(size == #chunk and signed)
  local f, err = load(chunk, "c", "b")
  assert(not f and err:find("forbidden"), err)
  -- text chunks never reach it
  size = T.undumphook("accept")
  assert(size == #chunk)  -- the rejected one
  assert(load("return 1")() == 1)
  size = T.undumphook("accept")
  assert(size == 0)
  -- a chunk read in small pieces is seen whole
  local big = string.dump(assert(load(("return '%s'"):format(string.rep("a", 5000)))))
  local pos = 1
  local function reader ()
    local piece = big:sub(pos, pos + 99)
    pos = pos + 100
    return piece ~= "" and piece or nil
  end
  local h = assert(load(reader, "big", "b"))
  assert(h() == string.rep("a", 5000))
  size, signed = T.undumphook()
  assert(size == #big and signed)
end


if T.cohook then
  print("testing coroutine hooks")
  local log = {}
  local co = coroutine.create(function () coroutine.yield(); error("x") end)
  T.cohook(co, log)
  assert(coroutine.resume(co))
  assert(not coroutine.resume(co))
  T.cohook(co)
  assert(table.concat(log, " ") == "enter exit enter exit")
  local co2 = coroutine.wrap(function () coroutine.yield(1) end)
  co2()
  assert(#log == 4)
  -- an error in a hook kills the coroutine; 'resume' reports it
  local frozen = table.freeze({})
  co = coroutine.create(function () coroutine.yield(1) end)
  T.cohook(co, frozen)
  local ok, msg = coroutine.resume(co)
  assert(not ok and msg:find("readonly") and coroutine.status(co) == "dead")
  -- ... even inside another coroutine, which can catch it
  co = coroutine.create(function () end)
  T.cohook(co, frozen)
  local outer = coroutine.create(function () return pcall(coroutine.resume, co) end)
  local r = table.pack(coroutine.resume(outer))
  assert(r[1] and r[2] and r[3] == false and r[4]:find("readonly"))
  -- an error in the exit hook too, after the body yielded
  log = {}
  co = coroutine.create(function () table.freeze(log); coroutine.yield(1) end)
  T.cohook(co, log)
  ok, msg = coroutine.resume(co)
  assert(not ok and msg:find("readonly") and coroutine.status(co) == "dead")
end


if T.toprotos then
  print("testing toprotos")
  local function outer ()
    local function a () return "a" end
    local function b () local function c () end end
  end
  local r = table.pack(T.toprotos(outer))
  assert(r[1] == 4 and r.n == 5)
  for i = 2, 5 do assert(type(r[i]) == "function") end
  assert(r[3]() == "a")
  -- closures get their upvalues (all nil), so calling them is safe
  local x = 10
  local _, f = T.toprotos(function () return x end)
  assert(f() == nil)
  _, f = T.toprotos(function () return math.pi end)
  assert(not pcall(f))
  assert(T.toprotos(print) == 0 and T.toprotos(42) == 0)
  assert(T.getvalue(42) and T.getvalue({}))
end


if T.testC then
  print("testing table access to vectors and matrices")
  assert(T.testC("pushnum 2; gettable 2; return 1", vec3(7, 8, 9)) == 8)
  assert(T.testC("pushstring y; gettable 2; return 1", vec3(7, 8, 9)) == 8)
  local m = mat2()
  assert(T.testC("pushnum 1; gettable 2; return 1", m) == m[1])
  T.testC("pushvec2 5 6; rawseti 2 1; return 0", m)
  assert(m[1] == vec2(5, 6))
end


if table.clone and T.gcstate then
  print("testing table.clone into a table the collector already marked")
  local wasrunning = collectgarbage("isrunning")
  collectgarbage("restart")
  local oldmode = collectgarbage("incremental")
  T.gcstate("pause")
  local src = { a = 1, b = 2, [1] = "x" }
  local dst = {}
  T.gcstate("sweepallgc")
  assert(T.gccolor(dst) == "black")
  table.clone(src, dst)
  collectgarbage()
  assert(dst.a == 1 and dst.b == 2 and dst[1] == "x")
  collectgarbage(oldmode)
  if not wasrunning then collectgarbage("stop") end
end


print("testing interpolation of a userdata without metatable")

do
  local ud = T.newuserdata(0)
  assert(($"{ud}"):find("^userdata"))
end

print("OK")
