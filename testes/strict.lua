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
  -- a declared global set to nil reads as nil
  assert(run("maybe = nil", env))
  assert(select(2, run("local function f () return maybe end return f()", env)) == nil)
  -- functions can't create globals
  local ok, err = run("local function f () newname = 1 end f()", env)
  assert(not ok and err == "chunk:1: assignment to undeclared global 'newname'", err)
  ok, err = run("local function f () countr = 1 end f()", env)
  assert(err:find("did you mean 'counter'"), err)
  -- but they can update declared ones, and rawset declares nothing but works
  assert(run("local function f () counter = 10 end f()", env) and env.counter == 10)
  assert(run("local function f () rawset(_ENV, 'viaraw', 1) end f()", env) and env.viaraw == 1)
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
  local ok, err = pcall(function ()
    strict()
    local ok1, err1 = pcall(load("return undefinedglobal123"))
    local ok2 = pcall(load("local function f () newglobal456 = 1 end f()"))
    strict(nil, false)
    return not ok1 and err1:find("undefined global 'undefinedglobal123'") and not ok2
  end)
  strict(nil, false)
  assert(ok and err, err)
  assert(rawget(_G, "newglobal456") == nil)
  assert(undefinedglobal123 == nil)  -- off again
end


print("testing many names")

do
  local env = {}
  for i = 1, 5000 do env["name" .. i] = i end
  strict(env)
  local ok, err = run("return name50001", env)
  assert(not ok and err:find("did you mean 'name5000'"), err)
  local long = string.rep("x", 200)
  ok, err = run("return " .. long, env)  -- too long to compare: no suggestion
  assert(not ok and not err:find("did you mean"))
end

print("OK")
