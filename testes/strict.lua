print("testing strict")

local function run (src, env)
  return pcall(assert(load(src, "=chunk", "t", env)))
end

local function newenv ()
  return strict(setmetatable({}, { __index = _G }))
end


print("testing undefined globals")

do
  local env = newenv()
  local ok, err = run("return pirnt", env)
  assert(not ok and err == "chunk:1: undefined global 'pirnt' (did you mean 'print'?)", err)
  ok, err = run("local x = 1\nreturn tabel.insert", env)
  assert(err == "chunk:2: undefined global 'tabel' (did you mean 'table'?)", err)
  ok, err = run("return Print", env)  -- case differences are suggested first
  assert(err:find("did you mean 'print'"), err)
  ok, err = run("return zzzzzzzz", env)  -- nothing close: no suggestion
  assert(err == "chunk:1: undefined global 'zzzzzzzz'", err)
  ok, err = run("return ab", env)  -- short names get no guesses
  assert(err == "chunk:1: undefined global 'ab'", err)
  -- existing globals, through the old __index, read as usual
  assert(run("return print", env) == true and select(2, run("return print", env)) == print)
  assert(select(2, run("return math.floor(2.5)", env)) == 2)
  -- rawget is the way to test for a global
  assert(select(2, run("return rawget(_ENV, 'nothere')", env)) == nil)
  -- only names are checked
  assert(env[1] == nil and env[true] == nil)
end


print("testing declarations")

do
  local env = newenv()
  -- a main chunk declares the globals it assigns
  assert(run("counter = 0\nfunction bump () counter = counter + 1 end", env))
  assert(run("bump(); bump(); return counter", env))
  assert(env.counter == 2)
  -- a declared global set to nil reads as nil, and is suggested
  assert(run("maybe = nil", env))
  assert(select(2, run("local function f () return maybe end return f()", env)) == nil)
  local ok, err = run("return mabye", env)
  assert(not ok and err:find("did you mean 'maybe'"), err)
  -- functions can't create globals
  ok, err = run("local function f () newname = 1 end f()", env)
  assert(not ok and err == "chunk:1: assignment to undeclared global 'newname'", err)
  ok, err = run("local function f () countr = 1 end f()", env)
  assert(err:find("did you mean 'counter'"), err)
  ok, err = run("local function f () pirnt = 1 end f()", env)  -- __index names too
  assert(err:find("did you mean 'print'"), err)
  -- nor can coroutines
  ok, err = run("coroutine.wrap(function () fromco = 1 end)()", env)
  assert(not ok and err:find("undeclared global 'fromco'"), err)
  -- but they can update declared ones, and rawset declares nothing but works
  assert(run("local function f () counter = 10 end f()", env) and env.counter == 10)
  assert(run("local function f () rawset(_ENV, 'viaraw', 1) end f()", env) and env.viaraw == 1)
  rawset(env, "viaraw", nil)
  assert(not run("return viaraw", env))
end


print("testing an environment's own metamethods")

do
  local log = {}
  local backing = { known = 1 }
  local env = strict(setmetatable({}, {
    __index = function (_, k) return backing[k] end,
    __newindex = function (_, k, v) log[#log + 1] = k; backing[k] = v end,
    __name = "sandbox",
  }))
  assert(select(2, run("return known", env)) == 1)
  assert(run("fresh = 5", env) and backing.fresh == 5 and log[1] == "fresh" and rawget(env, "fresh") == nil)
  assert(select(2, run("return fresh", env)) == 5)
  assert(not run("return unknown", env))
  -- other fields of the old metatable are kept
  assert(getmetatable(env).__name == "sandbox")
  -- an __index table that is itself missing a name falls through to the error
  local env2 = strict(setmetatable({}, { __index = { a = 1 } }))
  assert(select(2, run("return a", env2)) == 1 and not run("return b", env2))
end


print("testing on and off")

do
  local mt = { __index = _G }
  local env = setmetatable({}, mt)
  assert(strict(env) == env and getmetatable(env) ~= mt)
  assert(strict(env) == env)  -- already strict: unchanged
  local smt = getmetatable(env)
  strict(env)
  assert(getmetatable(env) == smt)
  assert(strict(env, false) == env and getmetatable(env) == mt)
  assert(strict(env, false) == env and getmetatable(env) == mt)
  assert(select(2, run("return nothere", env)) == nil)
  -- a table without a metatable gets none back
  local plain = {}
  strict(plain)
  assert(getmetatable(plain) ~= nil)
  strict(plain, false)
  assert(getmetatable(plain) == nil)
  assert(not pcall(strict, 1))
  if table.freeze then
    assert(not pcall(strict, table.freeze({})))
  end
end


print("testing the global table")

do
  local oldmt = getmetatable(_G)
  local gcwasrunning = collectgarbage("isrunning")
  collectgarbage("stop")  -- no finalizer of another test runs while it is on
  local ok, res = pcall(function ()
    assert(strict() == _G)
    local ok1, err1 = pcall(load("return undefinedglobal123"))
    local ok2 = pcall(load("local function f () newglobal456 = 1 end f()"))
    strict(nil, false)
    return not ok1 and err1:find("undefined global 'undefinedglobal123'") and not ok2
  end)
  strict(nil, false)
  if gcwasrunning then collectgarbage("restart") end
  assert(ok and res, res)
  assert(getmetatable(_G) == oldmt)
  assert(rawget(_G, "newglobal456") == nil)
  assert(undefinedglobal123 == nil)  -- off again
end


print("testing how close a suggestion must be")

do
  local env = strict({ alpha = 1, alphabet = 2, alphabetical = 3, xy = 4 })
  local function guess (name)
    local ok, err = run(("return %s"):format(name), env)
    assert(not ok)
    return err:match("did you mean '(.-)'")
  end
  -- names of 1 or 2 characters: only case differences
  assert(guess("xz") == nil and guess("XY") == "xy")
  -- 3 to 5: one edit
  assert(guess("alpa") == "alpha" and guess("alxha") == "alpha")
  assert(guess("axxha") == nil)
  -- 6 to 8: two
  assert(guess("alphaxxt") == "alphabet" and guess("alpxxxet") == nil)
  -- 9 or more: three at most
  assert(guess("alphabetixxx") == "alphabetical")
  assert(guess("alphabetxxxx") == nil)
  -- ties go to the first name in byte order
  local env2 = strict({ abcd = 1, abce = 2, ABCF = 3 })
  local _, err = run("return abcx", env2)
  assert(err:find("did you mean 'ABCF'"), err)
end


print("testing many names")

do
  local env = {}
  for i = 1, 5000 do env[("name%s"):format(i)] = i end
  strict(env)
  local ok, err = run("return name50001", env)
  assert(not ok and err:find("did you mean 'name5000'"), err)
  local long = string.rep("x", 200)
  ok, err = run(("return %s"):format(long), env)  -- too long to compare: no suggestion
  assert(not ok and not err:find("did you mean"))
end

print("testing a table __newindex")

do
  local store = {}
  local env = strict(setmetatable({}, { __index = store, __newindex = store }))
  assert(run("v = 1", env) and store.v == 1 and rawget(env, "v") == nil)
  assert(select(2, run("return v", env)) == 1)
end

print("OK")
