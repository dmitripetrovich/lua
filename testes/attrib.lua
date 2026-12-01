-- $Id: testes/attrib.lua $
-- See Copyright Notice in file lua.h

print "testing require"

assert(require"string" == string)
assert(require"math" == math)
assert(require"table" == table)
assert(require"io" == io)
assert(require"os" == os)
assert(require"coroutine" == coroutine)

assert(type(package.path) == "string")
assert(type(package.cpath) == "string")
assert(type(package.loaded) == "table")
assert(type(package.preload) == "table")

assert(type(package.config) == "string")
print("package config: "..string.gsub(package.config, "\n", "|"))

do
  -- create a path with 'max' templates,
  -- each with 1-10 repetitions of '?'
  local max = _soft and 100 or 2000
  local t = {}
  for i = 1,max do t[i] = string.rep("?", i%10 + 1) end
  t[#t + 1] = ";"    -- empty template
  local path = table.concat(t, ";")
  -- use that path in a search
  local s, err = package.searchpath("xuxu", path)
  -- search fails; check that message has an occurrence of
  -- '??????????' with ? replaced by xuxu and at least 'max' lines
  assert(not s and
         string.find(err, string.rep("xuxu", 10)) and
         #string.gsub(err, "[^\n]", "") >= max)
  -- path with one very long template
  local path = string.rep("?", max)
  local s, err = package.searchpath("xuxu", path)
  assert(not s and string.find(err, string.rep('xuxu', max)))
end

do
  local oldpath = package.path
  package.path = {}
  local s, err = pcall(require, "no-such-file")
  assert(not s and string.find(err, "package.path"))
  package.path = oldpath
end


do  print"testing 'require' message"
  local oldpath = package.path
  local oldcpath = package.cpath

  package.path = "?.lua;?/?"
  package.cpath = "?.so;?/init"

  local st, msg = pcall(require, 'XXX')

  local expected = [[module 'XXX' not found:
	no field package.preload['XXX']
	no file 'XXX.lua'
	no file 'XXX/XXX'
	no file 'XXX.so'
	no file 'XXX/init']]

  assert(msg == expected)

  package.path = oldpath
  package.cpath = oldcpath
end

print('+')


-- The next tests for 'require' create some Lua files, named by a
-- temporary prefix. (This suite has no auxiliary directory nor C
-- modules, so there are no tests for C modules or for sub-packages
-- in directories.)

do --[

local dirsep = string.match(package.config, "^([^\n]+)\n")

-- prefix for the names of the auxiliary files
local DIR = os.tmpname()

-- prepend DIR to a name
local function D (x)
  return DIR .. x
end


local function createfiles (files, preextras, posextras)
  for n,c in pairs(files) do
    io.output(D(n))
    io.write(string.format(preextras, n))
    io.write(c)
    io.write(string.format(posextras, n))
    io.close(io.output())
  end
end

local function removefiles (files)
  for n in pairs(files) do
    os.remove(D(n))
  end
end

local files = {
  ["names.lua"] = "do return {...} end\n",
  ["err.lua"] = "B = 15; a = a + 1;",
  ["synerr.lua"] = "B =",
  ["A.lua"] = "",
  ["B.lua"] = "assert(...=='B');require 'A'",
  ["A.lc"] = "",
  ["A"] = "",
  ["L"] = "",
  ["XXxX"] = "",
  ["C.lua"] = "package.loaded[...] = 25; require'C'",
}

AA = nil
local extras = [[
NAME = '%s'
REQUIRED = ...
return AA]]

createfiles(files, "", extras)

-- testing explicit "dir" separator in 'searchpath'
assert(package.searchpath("C.lua", D"?", "", "") == D"C.lua")
assert(package.searchpath("C.lua", D"?", ".", ".") == D"C.lua")
assert(package.searchpath("--x-", D"?", "-", "X") == D"XXxX")
assert(package.searchpath("---xX", D"?", "---", "XX") == D"XXxX")
assert(package.searchpath(D"C.lua", "?", dirsep) == D"C.lua")
assert(package.searchpath("C\\lua", D"?", "\\", ".") == D"C.lua")

local oldpath = package.path

package.path = string.gsub("D/?.lua;D/?.lc;D/?;D/??x?;D/L", "D/", DIR)

local try = function (p, n, r, ext)
  NAME = nil
  local rr, x = require(p)
  assert(NAME == n)
  assert(REQUIRED == p)
  assert(rr == r)
  assert(ext == x)
end

local a = require"names"
assert(a[1] == "names" and a[2] == D"names.lua")

local st, msg = pcall(require, "err")
assert(not st and string.find(msg, "arithmetic") and B == 15)
st, msg = pcall(require, "synerr")
assert(not st and string.find(msg, "error loading module"))

assert(package.searchpath("C", package.path) == D"C.lua")
assert(require"C" == 25)
assert(require"C" == 25)
AA = nil
try('B', 'B.lua', true, D"B.lua")
assert(package.loaded.B)
assert(require"B" == true)
assert(package.loaded.A)
assert(require"C" == 25)
package.loaded.A = nil
try('B', nil, true, nil)   -- should not reload package
try('A', 'A.lua', true, D"A.lua")
package.loaded.A = nil
os.remove(D'A.lua')
AA = {}
try('A', 'A.lc', AA, D"A.lc")  -- now must find second option
assert(package.searchpath("A", package.path) == D"A.lc")
assert(require("A") == AA)
AA = false
try('K', 'L', false, D"L")     -- default option
try('K', 'L', false, D"L")     -- default option (should reload it)
assert(rawget(_G, "_REQUIREDNAME") == nil)

AA = "x"
try("X", "XXxX", AA, D"XXxX")


removefiles(files)
os.remove(DIR)
for _, n in ipairs{"names", "err", "synerr", "C", "A", "B", "K", "X"} do
  package.loaded[n] = nil
end
NAME, REQUIRED, AA, B = nil


package.path = ""
assert(not pcall(require, "file_does_not_exist"))
package.path = "??\0?"
assert(not pcall(require, "file_does_not_exist1"))

package.path = oldpath

print('+')

end  --]


-- check 'require' error message
do
  local fname = "file_does_not_exist2"
  local m, err = pcall(require, fname)
  for t in string.gmatch(package.path..";"..package.cpath, "[^;]+") do
    local t = string.gsub(t, "?", fname)
    assert(string.find(err, t, 1, true))
  end
end

do  -- testing 'package.searchers' not being a table
  local searchers = package.searchers
  package.searchers = 3
  local st, msg = pcall(require, 'a')
  assert(not st and string.find(msg, "must be a table"))
  package.searchers = searchers
end

-- testing preload
do
  local p = package
  package = {}
  p.preload.pl = function (...)
    local _ENV = {...}
    function xuxu (x) return x+20 end
    return _ENV
  end

  local pl, ext = require"pl"
  assert(require"pl" == pl)
  assert(pl.xuxu(10) == 30)
  assert(pl[1] == "pl" and pl[2] == ":preload:" and ext == ":preload:")

  package = p
  assert(type(package.path) == "string")
end

print('+')

print("testing C searchers and 'package.loadlib'")

do
  local searchers = package.searchers
  assert(#searchers == 4)
  for i = 1, 4 do assert(type(searchers[i]) == "function") end
  local oldpath, oldcpath = package.path, package.cpath
  package.path = "P/?.lua"
  package.cpath = "C/?.so;C/?/all.so"
  assert(searchers[1]("a.b") == "no field package.preload['a.b']")
  assert(searchers[2]("a.b") == "no file 'P/a/b.lua'")
  assert(searchers[3]("a.b") == "no file 'C/a/b.so'\n\tno file 'C/a/b/all.so'")
  assert(searchers[4]("a.b.c") == "no file 'C/a.so'\n\tno file 'C/a/all.so'")
  assert(select("#", searchers[4]("a")) == 0)   -- not a submodule
  local s, err = package.searchpath("a.b", package.cpath)
  assert(s == nil and err == "no file 'C/a/b.so'\n\tno file 'C/a/b/all.so'")
  s, err = package.searchpath("a.b", "C/?-?.so", ".", "_")
  assert(s == nil and err == "no file 'C/a_b-a_b.so'")
  local st, msg = pcall(require, "a.b")
  assert(not st and msg == [[module 'a.b' not found:
	no field package.preload['a.b']
	no file 'P/a/b.lua'
	no file 'C/a/b.so'
	no file 'C/a/b/all.so'
	no file 'C/a.so'
	no file 'C/a/all.so']])
  assert(package.loaded["a.b"] == nil)
  package.cpath = {}
  st, msg = pcall(require, "a.b")
  assert(not st and string.find(msg, "'package.cpath' must be a string"))
  package.cpath = oldcpath
  -- searchers run in order: the first loader wins
  local list = {}
  for i = 1, #searchers do list[i] = searchers[i] end
  table.insert(searchers, 1, function (name)
    if name == "xmod" then return function (n, extra) return {n, extra} end, "first" end
    return "\n\tnothing here"
  end)
  local m, extra = require("xmod")
  assert(m[1] == "xmod" and m[2] == "first" and extra == "first")
  package.loaded.xmod = nil
  package.preload.xmod = function () return "preload" end
  assert(require("xmod")[2] == "first")
  table.remove(searchers, 1)
  package.loaded.xmod = nil
  assert(require("xmod") == "preload")
  package.loaded.xmod = nil; package.preload.xmod = nil
  for i = 1, #list do assert(searchers[i] == list[i]) end
  assert(#searchers == #list)
  package.path, package.cpath = oldpath, oldcpath
end

do   -- 'loadlib' and C searchers over files that are not libraries
  local f, msg, kind = package.loadlib("/no/such/lib.so", "luaopen_x")
  assert(f == nil and type(msg) == "string" and kind == "open")
  f, msg, kind = package.loadlib("/no/such/lib.so", "*")
  assert(f == nil and kind == "open")
  assert(not pcall(package.loadlib, nil, "*"))
  assert(not pcall(package.loadlib, "x"))

  local junk = os.tmpname()
  local h = assert(io.open(junk, "wb"))
  h:write("this is not a dynamic library\0\1\2\3")
  h:close()
  f, msg, kind = package.loadlib(junk, "luaopen_x")
  assert(f == nil and type(msg) == "string" and kind == "open")
  f, msg, kind = package.loadlib(junk, "*")
  assert(f == nil and kind == "open")
  local oldcpath = package.cpath
  package.cpath = "/no/such/?.so;" .. junk
  local st, err = pcall(require, "junkmod")
  assert(not st and string.find(err, "error loading module 'junkmod' from file '"
                                .. junk .. "':\n\t", 1, true))
  st, err = pcall(require, "junkmod-v2")
  assert(not st and string.find(err, "error loading module 'junkmod-v2'", 1, true))
  st, err = pcall(require, "junkmod.sub")   -- the C searcher finds it first
  assert(not st and string.find(err, "error loading module 'junkmod.sub'", 1, true))
  local dir = string.match(junk, "^(.*[/\\])") or ""
  local name = string.sub(junk, #dir + 1)
  package.cpath = dir .. "?"
  st, err = pcall(require, name .. ".sub")   -- found by the all-in-one searcher
  assert(not st and string.find(err, "error loading module '" .. name ..
                                ".sub' from file '" .. junk .. "'", 1, true))
  assert(package.searchpath(name, package.cpath) == junk)
  package.cpath = oldcpath
  assert(package.loaded.junkmod == nil and package.loaded["junkmod.sub"] == nil)
  assert(os.remove(junk))
end

do   -- a system library without Lua functions
  local libdirs = "/usr/lib/lib?.so.6;/lib64/lib?.so.6;/usr/lib64/lib?.so.6;" ..
                  "/lib/x86_64-linux-gnu/lib?.so.6;/usr/lib/x86_64-linux-gnu/lib?.so.6;" ..
                  "/lib/aarch64-linux-gnu/lib?.so.6;/lib/lib?.so.6"
  local libm = package.searchpath("m", libdirs)
  if libm then
    assert(package.loadlib(libm, "*") == true)
    assert(package.loadlib(libm, "*") == true)   -- already loaded
    local f, msg, kind = package.loadlib(libm, "luaopen_nothing_here")
    assert(f == nil and string.find(msg, "luaopen_nothing_here", 1, true) and kind == "init")
    assert(type(package.loadlib(libm, "cos")) == "function")   -- (not called)
    local oldcpath = package.cpath
    package.cpath = libdirs
    local st, err = pcall(require, "m")
    assert(not st and string.find(err, "error loading module 'm' from file '"
                                  .. libm .. "':", 1, true))
    assert(string.find(err, "luaopen_m", 1, true))
    st, err = pcall(require, "m.sub")
    assert(not st and string.find(err, "module 'm.sub' not found:", 1, true))
    assert(string.find(err, "\n\tno module 'm.sub' in file '" .. libm .. "'", 1, true))
    st, err = pcall(require, "m-x")
    assert(not st and string.find(err, "module 'm-x' not found:", 1, true))
    package.cpath = oldcpath
    assert(package.loaded.m == nil and package.loaded["m.sub"] == nil)
  end
end

print('+')

print("testing assignments, logical operators, and constructors")

local res, res2 = 27

local a, b = 1, 2+3
assert(a==1 and b==5)
a={}
local function f() return 10, 11, 12 end
a.x, b, a[1] = 1, 2, f()
assert(a.x==1 and b==2 and a[1]==10)
a[f()], b, a[f()+3] = f(), a, 'x'
assert(a[10] == 10 and b == a and a[13] == 'x')

do
  local f = function (n) local x = {}; for i=1,n do x[i]=i end;
                         return table.unpack(x) end;
  local a,b,c
  a,b = 0, f(1)
  assert(a == 0 and b == 1)
  a,b = 0, f(1)
  assert(a == 0 and b == 1)
  a,b,c = 0,5,f(4)
  assert(a==0 and b==5 and c==1)
  a,b,c = 0,5,f(0)
  assert(a==0 and b==5 and c==nil)
end

local a, b, c, d = 1 and nil, 1 or nil, (1 and (nil or 1)), 6
assert(not a and b and c and d==6)

d = 20
a, b, c, d = f()
assert(a==10 and b==11 and c==12 and d==nil)
a,b = f(), 1, 2, 3, f()
assert(a==10 and b==1)

assert(a<b == false and a>b == true)
assert((10 and 2) == 2)
assert((10 or 2) == 10)
assert((10 or assert(nil)) == 10)
assert(not (nil and assert(nil)))
assert((nil or "alo") == "alo")
assert((nil and 10) == nil)
assert((false and 10) == false)
assert((true or 10) == true)
assert((false or 10) == 10)
assert(false ~= nil)
assert(nil ~= false)
assert(not nil == true)
assert(not not nil == false)
assert(not not 1 == true)
assert(not not a == true)
assert(not not (6 or nil) == true)
assert(not not (nil and 56) == false)
assert(not not (nil and true) == false)
assert(not 10 == false)
assert(not {} == false)
assert(not 0.5 == false)
assert(not "x" == false)

assert({} ~= {})
print('+')

a = {}
a[true] = 20
a[false] = 10
assert(a[1<2] == 20 and a[1>2] == 10)

function f(a) return a end

local a = {}
for i=3000,-3000,-1 do a[i + 0.0] = i; end
a[10e30] = "alo"; a[true] = 10; a[false] = 20
assert(a[10e30] == 'alo' and a[not 1] == 20 and a[10<20] == 10)
for i=3000,-3000,-1 do assert(a[i] == i); end
a[print] = assert
a[f] = print
a[a] = a
assert(a[a][a][a][a][print] == assert)
a[print](a[a[f]] == a[print])
assert(not pcall(function () local a = {}; a[nil] = 10 end))
assert(not pcall(function () local a = {[nil] = 10} end))
assert(a[nil] == undef)
a = nil

local a, b, c
a = {10,9,8,7,6,5,4,3,2; [-3]='a', [f]=print, a='a', b='ab'}
a, a.x, a.y = a, a[-3]
assert(a[1]==10 and a[-3]==a.a and a[f]==print and a.x=='a' and not a.y)
a[1], f(a)[2], b, c = {['alo']=assert}, 10, a[1], a[f], 6, 10, 23, f(a), 2
a[1].alo(a[2]==10 and b==10 and c==print)

a.aVeryLongName012345678901234567890123456789012345678901234567890123456789 = 10
local function foo ()
  return a.aVeryLongName012345678901234567890123456789012345678901234567890123456789
end
assert(foo() == 10 and
a.aVeryLongName012345678901234567890123456789012345678901234567890123456789 ==
10)


do
  -- _ENV constant
  local function foo ()
    local _ENV <const> = 11
    X = "hi"
  end
  local st, msg = pcall(foo)
  assert(not st and string.find(msg, "number"))
end


-- test of large float/integer indices

-- compute maximum integer where all bits fit in a float
local maxint = math.maxinteger

-- trim (if needed) to fit in a float
while maxint ~= (maxint + 0.0) or (maxint - 1) ~= (maxint - 1.0) do
  maxint = maxint // 2
end

local maxintF = maxint + 0.0   -- float version

assert(maxintF == maxint and math.type(maxintF) == "float" and
       maxintF >= 2.0^14)

-- floats and integers must index the same places
a[maxintF] = 10; a[maxintF - 1.0] = 11;
a[-maxintF] = 12; a[-maxintF + 1.0] = 13;

assert(a[maxint] == 10 and a[maxint - 1] == 11 and
       a[-maxint] == 12 and a[-maxint + 1] == 13)

a[maxint] = 20
a[-maxint] = 22

assert(a[maxintF] == 20 and a[maxintF - 1.0] == 11 and
       a[-maxintF] == 22 and a[-maxintF + 1.0] == 13)

a = nil


-- test conflicts in multiple assignment
do
  local a,i,j,b
  a = {'a', 'b'}; i=1; j=2; b=a
  i, a[i], a, j, a[j], a[i+j] = j, i, i, b, j, i
  assert(i == 2 and b[1] == 1 and a == 1 and j == b and b[2] == 2 and
         b[3] == 1)
  a = {}
  local function foo ()    -- assigining to upvalues
    b, a.x, a = a, 10, 20
  end
  foo()
  assert(a == 20 and b.x == 10)
end

-- repeat test with upvalues
do
  local a,i,j,b
  a = {'a', 'b'}; i=1; j=2; b=a
  local function foo ()
    i, a[i], a, j, a[j], a[i+j] = j, i, i, b, j, i
  end
  foo()
  assert(i == 2 and b[1] == 1 and a == 1 and j == b and b[2] == 2 and
         b[3] == 1)
  local t = {}
  (function (a) t[a], a = 10, 20  end)(1);
  assert(t[1] == 10)
end

-- bug in 5.2 beta
local function foo ()
  local a
  return function ()
    local b
    a, b = 3, 14    -- local and upvalue have same index
    return a, b
  end
end

local a, b = foo()()
assert(a == 3 and b == 14)

print('OK')

return res

