-- $Id: testes/memerr.lua $
-- See Copyright Notice in file lua.h


local function checkerr (msg, f, ...)
  local stat, err = pcall(f, ...)
  assert(not stat and string.find(err, msg))
end

if T==nil then
  (Message or print)
      ('\n >>> testC not active: skipping memory error tests <<<\n')
  return
end

print("testing memory-allocation errors")

local debug = require "debug"

local pack = table.pack

-- standard error message for memory errors
local MEMERRMSG = "not enough memory"


-- memory error in panic function
T.totalmem(T.totalmem()+10000)   -- set low memory limit (+10k)
assert(T.checkpanic("newuserdata 20000") == MEMERRMSG)
T.totalmem(0)          -- restore high limit


do  print("testing emergency collection when resizing weak table")
  collectgarbage('stop')

  local t = setmetatable(table.create(128), {__mode = 'v'})
  t[1], t[2], t[128] = true, true, {}

  -- Allow allocation of the new hash, but force the subsequent
  -- replacement-array allocation to fail and trigger emergency GC.
  local hashbytes = 2 * T.sizes().Node   -- size for the new hash
  T.totalmem(T.totalmem() + hashbytes)
  t[129] = true   -- rehash
  T.totalmem(0)

  assert(rawget(t, 128) == nil)    -- table at t[128] properly collected

  collectgarbage('restart')
  print('+')
end


-- {==================================================================
-- Testing memory limits
-- ===================================================================

checkerr("block too big", T.newuserdata, math.maxinteger)
collectgarbage()
local f = load"local a={}; for i=1,100000 do a[i]=i end"
T.alloccount(10)
checkerr(MEMERRMSG, f)
T.alloccount()          -- remove limit


-- preallocate stack space
local function deep (n) if n > 0 then deep(n - 1) end end


-- test memory errors; increase limit for maximum memory by steps,
-- so that we get memory errors in all allocations of a given
-- task, until there is enough memory to complete the task without
-- errors.
local function testbytes (s, f)
  collectgarbage()
  local M = T.totalmem()
  local oldM = M
  local a,b = nil
  while true do
    collectgarbage(); collectgarbage()
    deep(4)
    T.totalmem(M)
    a, b = T.testC("pcall 0 1 0; pushstatus; return 2", f)
    T.totalmem(0)  -- remove limit
    if a and b == "OK" then break end       -- stop when no more errors
    if b ~= "OK" and b ~= MEMERRMSG then    -- not a memory error?
      error(a, 0)   -- propagate it
    end
    M = M + 7   -- increase memory limit
  end
  print(string.format("minimum memory for %s: %d bytes", s, M - oldM))
  return a
end

-- test memory errors; increase limit for number of allocations one
-- by one, so that we get memory errors in all allocations of a given
-- task, until there is enough allocations to complete the task without
-- errors.

local function testalloc (s, f)
  collectgarbage()
  local M = 0
  local a,b = nil
  while true do
    collectgarbage(); collectgarbage()
    deep(4)
    T.alloccount(M)
    a, b = T.testC("pcall 0 1 0; pushstatus; return 2", f)
    T.alloccount()  -- remove limit
    if a and b == "OK" then break end       -- stop when no more errors
    if b ~= "OK" and b ~= MEMERRMSG then    -- not a memory error?
      error(a, 0)   -- propagate it
    end
    M = M + 1   -- increase allocation limit
  end
  print(string.format("minimum allocations for %s: %d allocations", s, M))
  return M
end


local function testamem (s, f)
  local aloc = testalloc(s, f)
  local res = testbytes(s, f)
  return {aloc = aloc, res = res}
end


local b = testamem("function call", function () return 10 end)
assert(b.res == 10 and b.aloc == 0)

testamem("state creation", function ()
  local st = T.newstate()
  if st then T.closestate(st) end   -- close new state
  return st
end)

testamem("empty-table creation", function ()
  return {}
end)

testamem("string creation", function ()
  return "XXX" .. "YYY"
end)

testamem("coroutine creation", function()
           return coroutine.create(print)
end)

do  -- vararg tables
  local function pack (...t) return t end
  local b = testamem("vararg table", function ()
    return pack(10, 20, 30, 40, "hello")
  end)
  assert(b.aloc == 3)   -- new table uses three memory blocks
  -- table optimized away
  local function sel (n, ...arg) return arg[n] + arg.n end
  local b = testamem("optimized vararg table",
        function () return sel(2.0, 20, 30) end)
  assert(b.res == 32 and b.aloc == 0)   -- no memory needed for this case
end

-- testing to-be-closed variables
testamem("to-be-closed variables", function()
  local flag
  do
    local x <close> =
              setmetatable({}, {__close = function () flag = true end})
    flag = false
    local x = {}
  end
  return flag
end)


-- testing threads

-- get main thread from registry
local mt = T.testC("rawgeti R !M; return 1")
assert(type(mt) == "thread" and coroutine.running() == mt)



local function expand (n,s)
  if n==0 then return "" end
  local e = string.rep("=", n)
  return string.format("T.doonnewstack([%s[ %s;\n collectgarbage(); %s]%s])\n",
                              e, s, expand(n-1,s), e)
end

G=0; collectgarbage()
load(expand(20,"G=G+1"))()
assert(G==20); collectgarbage()
G = nil

testamem("running code on new thread", function ()
  return T.doonnewstack("local x=1") == 0  -- try to create thread
end)


do   -- external strings
  local str = string.rep("a", 100)
  testamem("creating external strings", function ()
    return T.externstr(str)
  end)
end


-- testing memory x compiler

testamem("loadstring", function ()
  return load("x=1")  -- try to do load a string
end)


local testprog = [[
local function foo () return end
local t = {"x"}
AA = "aaa"
for i = 1, #t do AA = AA .. t[i] end
return true
]]

-- testing memory x dofile
_G.AA = nil
local t =os.tmpname()
local f = assert(io.open(t, "w"))
f:write(testprog)
f:close()
testamem("dofile", function ()
  local a = loadfile(t)
  return a and a()
end)
assert(os.remove(t))
assert(_G.AA == "aaax")


-- other generic tests

testamem("gsub", function ()
  local a, b = string.gsub("alo alo", "(a)", function (x) return x..'b' end)
  return (a == 'ablo ablo')
end)

testamem("dump/undump", function ()
  local a = load(testprog)
  local b = a and string.dump(a)
  a = b and load(b)
  return a and a()
end)

_G.AA = nil

local t = os.tmpname()
testamem("file creation", function ()
  local f = assert(io.open(t, 'w'))
  assert (not io.open"nomenaoexistente")
  io.close(f);
  return not loadfile'nomenaoexistente'
end)
assert(os.remove(t))

testamem("table creation", function ()
  local a, lim = {}, 10
  for i=1,lim do a[i] = i; a[i..'a'] = {} end
  return (type(a[lim..'a']) == 'table' and a[lim] == lim)
end)

testamem("constructors", function ()
  local a = {10, 20, 30, 40, 50; a=1, b=2, c=3, d=4, e=5}
  return (type(a) == 'table' and a.e == 5)
end)

local a = 1
local close = nil
testamem("closure creation", function ()
  function close (b)
   return function (x) return b + x end
  end
  return (close(2)(4) == 6)
end)

testamem("using coroutines", function ()
  local a = coroutine.wrap(function ()
              coroutine.yield(string.rep("a", 10))
              return {}
            end)
  assert(string.len(a()) == 10)
  return a()
end)

do   -- auxiliary buffer
  local lim = 100
  local a = {}; for i = 1, lim do a[i] = "01234567890123456789" end
  testamem("auxiliary buffer", function ()
    return (#table.concat(a, ",") == 20*lim + lim - 1)
  end)
end

testamem("growing stack", function ()
  local function foo (n)
    if n == 0 then return 1 else return 1 + foo(n - 1) end
  end
  return foo(100)
end)


-- fails the 1st, 2nd, ... allocation of 'f' until it completes; after
-- each failure 'check' sees the state the failed call left behind
local function failsteps (f, check)
  local M = 0
  while true do
    collectgarbage(); collectgarbage()
    deep(4)
    T.alloccount(M)
    local a, b = T.testC("pcall 0 1 0; pushstatus; return 2", f)
    T.alloccount()
    assert(b == "OK" or (b == MEMERRMSG and a == MEMERRMSG))
    collectgarbage()
    check(b == "OK")
    if b == "OK" then return M end
    M = M + 1
  end
end

-- failing each allocation of 'f' in turn, 'n' times over, leaves no memory behind
local function noleak (n, f)
  local function run ()
    local M = 0
    while true do
      deep(4)
      T.alloccount(M)
      local a, b = T.testC("pcall 0 1 0; pushstatus; return 2", f)
      T.alloccount()
      if b == "OK" then return M end
      assert(b == MEMERRMSG and a == MEMERRMSG)
      M = M + 1
    end
  end
  run()
  collectgarbage(); collectgarbage()
  local m = T.totalmem()
  for i = 1, n do assert(run() > 0) end
  collectgarbage(); collectgarbage()
  assert(T.totalmem() <= m + 100)
end


if string.blob then
  print("testing memory errors with blobs")
  noleak(20, function () return string.blob(1000) end)
  local b = testamem("blob creation", function ()
    local b = string.blob(100)
    return string.isblob(b) and #b == 100 and b:byte(100) == 0
  end)
  assert(b.res and b.aloc == 1)
  local src = string.rep("x", 100)
  b = testamem("blob from a string", function ()
    local b = string.blob(src)
    return string.isblob(b) and #b == 100 and not string.isblob(src)
  end)
  assert(b.res and b.aloc == 1)
  local small = string.blob("abcd")
  b = testamem("blob growth", function ()
    local g = string.blob_pack(small, 3, "<i4", 7)
    return #g == 6 and string.unpack("<i4", g, 3) == 7
  end)
  assert(b.res and #small == 4 and small == string.blob("abcd"))
  local big = string.rep("y", 500)
  noleak(20, function () return string.blob_pack(string.blob(1), "c500", big) end)
  testamem("blob growth through a buffer", function ()
    local g = string.blob_pack(string.blob(1), "c500", big)
    return #g == 500 and string.isblob(g)
  end)
  -- a failed pack never changes the blob it packs into
  local wide = string.blob(string.rep("z", 600))
  local orig = string.rep("z", 600)
  failsteps(function () return string.blob_pack(wide, 51, "c500", big) end,
    function (ok)
      assert(#wide == 600)
      if ok then
        assert(wide:sub(1, 50) == orig:sub(1, 50) and wide:sub(51, 550) == big)
        assert(wide:sub(551) == orig:sub(551))
      else
        assert(wide:sub(1) == orig)
      end
    end)
  failsteps(function () return string.blob_pack(small, 3, "c500", big) end,
    function () assert(small == string.blob("abcd")) end)
end


if vec3 then
  print("testing memory errors with vectors and matrices")
  noleak(20, function () return mat4(quat(1, 0, 0, 0)) end)
  local b = testamem("vector creation", function ()
    local v = vec3(1, 2, 3) + vec3(4, 5, 6)
    local q = quat(1, 0, 0, 0) * quat(1, 0, 0, 0)
    return v == vec3(5, 7, 9) and q == quat(1, 0, 0, 0) and vec4(v, 1).w == 1
  end)
  assert(b.res and b.aloc == 0)   -- vectors and quaternions are values
  b = testamem("matrix creation", function ()
    return mat4()
  end)
  assert(b.res == mat4() and b.aloc == 1)
  local m = mat4(vec4(1, 2, 3, 4), vec4(5, 6, 7, 8), vec4(9, 10, 11, 12),
                 vec4(13, 14, 15, 16))
  local m0 = mat4(m)
  noleak(20, function () return m * m end)
  b = testamem("matrix arithmetic", function ()
    local r = (m * m + m - m) * 2
    return -r, transpose(r), m * vec4(1, 0, 0, 0)
  end)
  assert(b.res == -((m * m) * 2) and m == m0)
  b = testamem("matrix functions", function ()
    local t = glm.translate(mat4(), vec3(1, 2, 3))
    return inverse(t) * t, mat4(quat(1, 0, 0, 0)), mat3(m)
  end)
  assert(b.res == mat4())
  b = testamem("matrix to string", function ()
    return tostring(mat2(vec2(1, 2), vec2(3, 4)))
  end)
  assert(string.find(b.res, "^mat2x2"))
  failsteps(function () local r = m * m; m[2] = vec4(0); return r end,
    function (ok)
      if ok then assert(m[2] == vec4(0)); m[2] = m0[2] end
      assert(m == m0)
    end)
end


if table.freeze then
  print("testing memory errors with read-only tables")
  local b = testamem("freezing a table", function ()
    local t = table.freeze({1, 2, x = 3})
    local ok = pcall(rawset, t, "y", 4)
    return not ok and table.isfrozen(t) and t.x == 3 and rawget(t, "y") == nil
  end)
  assert(b.res)
  local t = {10, 20}
  b = testamem("freezing an existing table", function ()
    return table.freeze(t)
  end)
  assert(b.res == t and b.aloc == 0 and table.isfrozen(t))
  -- a write under memory pressure fails as a read-only write or for memory
  local rowrite = false
  local function write () t[3] = 30; t.x = 1 end
  for M = 0, 10 do
    collectgarbage(); collectgarbage()
    deep(4)
    T.alloccount(M)
    local a, b = T.testC("pcall 0 1 0; pushstatus; return 2", write)
    T.alloccount()
    assert(b == MEMERRMSG or (b == "ERRRUN" and string.find(a, "readonly")))
    rowrite = rowrite or b == "ERRRUN"
    assert(t[3] == nil and t.x == nil and #t == 2 and table.isfrozen(t))
  end
  assert(rowrite)
end


if string.buffer then
  print("testing memory errors with string buffers")
  noleak(20, function () return string.buffer(1000) end)
  testamem("buffer creation", function ()
    return string.buffer(100)
  end)
  local b = testamem("buffer growth", function ()
    local b = string.buffer()
    for i = 1, 50 do b:put(i, ",") end
    b:putf("%d", 51)
    return b:tostring()
  end)
  local parts = {}
  for i = 1, 50 do parts[i] = i .. "," end
  assert(b.res == table.concat(parts) .. "51")
  -- a failed put keeps the buffer as it was
  local buf = string.buffer():put("abc")
  local big = string.rep("q", 1000)
  failsteps(function () return buf:put(big, buf, "!") end,
    function (ok)
      if ok then
        assert(#buf == 2007 and buf:tostring() == "abc" .. big .. "abc" .. big .. "!")
      else
        local s = buf:tostring()
        assert(#buf == #s and string.sub(s, 1, 3) == "abc")
        assert(s == "abc" or s == "abc" .. big or s == "abc" .. big .. "abc" .. big)
        buf:reset():put("abc")
      end
    end)
  assert(buf:reset():put("x"):tostring() == "x")
  noleak(20, function () return string.buffer():put(big, 1, big) end)
end


collectgarbage()
collectgarbage()
global io, T, setmetatable, collectgarbage, print

testamem("finalizers", function ()
  local X = false
  local obj = setmetatable({}, {__gc = function ()  X = true end})
  obj = nil
  T.resetCI()   -- remove extra CallInfos
  T.reallocstack(18)   -- remove extra stack slots
  collectgarbage()
  return X
end)

-- }==================================================================

global <const> assert, string, pcall

do   -- memory error while formating error message
  local fname = string.rep("a", 300)  -- long enough to need extra buffer
  local hist = "ff"    -- history of failures
  -- expected error message
  local exp = string.format("^cannot open file '%s'", fname)
  while true do
    T.allocfailhist(hist)
    local st, msg = pcall(io.input, fname)
    -- all errors must be either a memory error...
    if msg ~= "not enough memory" then
      T.allocfailhist("")
      -- ...or the expected error message
      assert(string.find(msg, exp))
      break
    end
    hist = "." .. hist   -- allow one more allocation before failure
  end
end


do
  -- Bug in 5.5.0: __name can be erased and then collected while
  -- the error message is being built.

  local a = {__name = string.rep("a", 300)}
  local t1 = setmetatable({}, a)

  -- when collected, it will erase __name from t1's metatable
  local t = setmetatable({}, {__gc = function () a.__name = nil end})

  local function foo(a, b) return a < b end

  -- stop-the-world collection
  local oldstm = collectgarbage("param", "stepmul", 0)
  local oldmode = collectgarbage("incremental")

  -- collect all garbage and finalize it
  collectgarbage(); collectgarbage()

  -- preallocate some stack frames
  deep(10)

  -- do not allocate anything after this point, until the point where
  -- Lua builds the error message.

  t = nil     -- allow it to be finalized

  -- This call will force a GC cycle on the next check, and then force
  -- an emergency collection when creating the error message, and that
  -- collection will collect __name before it is included in the message
  T.allocfailhist("gf.")

  -- raise an error to create error message that includes collected __name.
  local st, msg = pcall(foo, t1, 0)
  assert(string.find(msg, string.rep('a', 200)))

  -- restore original settings
  collectgarbage("param", "stepmul", oldstm)
  collectgarbage(oldmode)
end


print "Ok"


