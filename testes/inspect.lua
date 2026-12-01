print("testing inspect")

local debug = require "debug"

local function deepeq (a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then
    if a ~= a and b ~= b then return true end
    return a == b and math.type(a) == math.type(b)
  end
  for k, v in pairs(a) do if not deepeq(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function roundtrip (v, opts)
  local text = inspect(v, opts)
  local f = assert(load(("return %s"):format(text)), text)
  local back = f()
  assert(deepeq(v, back), text)
  return text
end


print("testing scalars")

do
  assert(inspect(nil) == "nil")
  assert(inspect(true) == "true" and inspect(false) == "false")
  assert(inspect(1) == "1" and inspect(-7) == "-7")
  assert(inspect(1.5) == "1.5" and inspect(2.0) == "2.0")
  assert(inspect(math.huge) == "math.huge" and inspect(-math.huge) == "-math.huge")
  assert(inspect(0/0) == "0/0")
  assert(inspect(math.mininteger) == tostring(math.mininteger))
  assert(inspect("abc") == '"abc"')
  assert(inspect('say "hi"') == [['say "hi"']])
  assert(inspect([[both ' and "]]) == [["both ' and \""]])
  assert(inspect("a\nb\tc\\d\0e\127") == [["a\nb\tc\\d\000e\127"]])
  assert(inspect("é") == '"é"')  -- UTF-8 stays readable
  assert(not pcall(inspect))
end


print("testing string round trips")

do
  local all = {}
  for i = 0, 255 do all[#all + 1] = string.char(i) end
  all = table.concat(all)
  roundtrip(all)
  roundtrip(all:rep(3))
  roundtrip("\0001")  -- an escape followed by a digit
  roundtrip("")
end


print("testing tables")

do
  assert(inspect({}) == "{}")
  assert(inspect({ 1, 2, 3 }) == "{ 1, 2, 3 }")
  assert(inspect({ x = 1 }) == "{ x = 1 }")
  local t = inspect({ ["end"] = 1, ["a b"] = 2, ["1x"] = 3, _ok = 4, ["continue"] = 5, ["switch"] = 6 }, { indent = false })
  assert(t == '{ ["1x"] = 3, _ok = 4, ["a b"] = 2, ["continue"] = 5, ["end"] = 1, ["switch"] = 6 }', t)
  t = inspect({ ["goto"] = 1, ["case"] = 2, ["é"] = 3, gotoX = 4 }, { indent = false })
  assert(t == '{ ["case"] = 2, ["goto"] = 1, gotoX = 4, ["é"] = 3 }', t)

  -- strings sort by their bytes, a prefix first
  t = inspect({ ["a\0b"] = 1, a = 2, ab = 3, B = 4, [""] = 5 }, { indent = false })
  assert(t == '{ [""] = 5, B = 4, a = 2, ["a\\000b"] = 1, ab = 3 }', t)

  -- array part, then other keys: numbers, strings, booleans
  t = inspect({ 10, 20, [5] = 50, [-1] = 0, [1.5] = 1, b = 2, a = 1, [true] = 3, [false] = 4 }, { indent = false })
  assert(t == '{ 10, 20, [-1] = 0, [1.5] = 1, [5] = 50, a = 1, b = 2, [false] = 4, [true] = 3 }', t)

  -- nested and round trips
  roundtrip({ 1, { 2, { 3, { 4 } } }, x = { y = { z = "deep" } } })
  roundtrip({ [1.5] = "f", [-3] = "neg", [true] = false, ["a\0b"] = 1, [""] = 2 })
  local big = {}
  for i = 1, 300 do big[i] = { id = i, name = ("item%s"):format(i), tags = { "a", "b" } } end
  roundtrip(big)
  local keys = {}
  for i = 1, 500 do keys[("k%s"):format(i)] = i; keys[i * 7] = i end
  roundtrip(keys)
end


print("testing layout")

do
  -- short tables stay on one line, long ones take lines
  local long = {}
  for i = 1, 40 do long[i] = i end
  local text = inspect(long)
  assert(text:find("\n") and text:sub(1, 3) == "{\n ")
  assert(not inspect(long, { width = 1000 }):find("\n"))
  assert(not inspect(long, { indent = false }):find("\n"))
  assert(inspect({ 1 }, { width = 0 }) == "{\n  1\n}")

  -- nested indentation
  text = inspect({ a = { b = { c = string.rep("x", 100) } } })
  assert(text == ('{\n  a = {\n    b = {\n      c = "%s"\n    }\n  }\n}'):format(string.rep("x", 100)), text)
  text = inspect({ a = { 1, 2 } }, { width = 0, indent = "\t" })
  assert(text == "{\n\ta = {\n\t\t1,\n\t\t2\n\t}\n}", text)

  -- a table stays on one line while that line fits in 'width' (80)
  assert(inspect({ string.rep("x", 74) }) == ('{ "%s" }'):format(string.rep("x", 74)))
  assert(inspect({ string.rep("x", 75) }) == ('{\n  "%s"\n}'):format(string.rep("x", 75)))
  -- ... counting its indentation
  text = inspect({ { string.rep("x", 72) } })
  assert(text == ('{\n  { "%s" }\n}'):format(string.rep("x", 72)), text)
  text = inspect({ { string.rep("x", 73) } })
  assert(text == ('{\n  {\n    "%s"\n  }\n}'):format(string.rep("x", 73)), text)
  -- ... and the 'key = ' in front of it
  text = inspect({ key = { string.rep("x", 66) } })
  assert(text == ('{\n  key = { "%s" }\n}'):format(string.rep("x", 66)), text)
  text = inspect({ key = { string.rep("x", 67) } })
  assert(text == ('{\n  key = {\n    "%s"\n  }\n}'):format(string.rep("x", 67)), text)
  for line in inspect({ k1 = { string.rep("x", 60) }, ["a b"] = { string.rep("y", 60) } }):gmatch("[^\n]+") do
    assert(#line <= 80, line)
  end

  -- indent = "" still breaks lines
  assert(inspect({ 1, 2 }, { width = 0, indent = "" }) == "{\n1,\n2\n}")
end


print("testing options")

do
  local t = { a = { b = { c = { d = 1 } } } }
  assert(inspect(t, { depth = 0 }) == "{...}")
  assert(inspect(t, { depth = 1 }) == "{ a = {...} }")
  assert(inspect(t, { depth = 3 }) == "{ a = { b = { c = {...} } } }")
  assert(inspect(t, { depth = math.huge }) == "{ a = { b = { c = { d = 1 } } } }")

  assert(inspect({ 1, 2, 3, 4, x = 1 }, { items = 2 }) == "{ 1, 2, ... (3 more) }")
  assert(inspect({ 1, 2 }, { items = 0 }) == "{ ... (2 more) }")

  -- sort = false keeps the table's own order: compare with next
  local u = { b = 1, a = 2, c = 3 }
  local order = {}
  for k in next, u do order[#order + 1] = ("%s = %s"):format(k, u[k]) end
  assert(inspect(u, { sort = false }) == ("{ %s }"):format(table.concat(order, ", ")))

  -- metatables
  local mt = { __index = { x = 1 } }
  local obj = setmetatable({ y = 2 }, mt)
  assert(inspect(obj) == "{ y = 2 }")
  assert(inspect(obj, { metatables = true }) == "{ y = 2, <metatable> = { __index = { x = 1 } } }")

  assert(not pcall(inspect, 1, { depth = "deep" }))
  assert(not pcall(inspect, 1, { indent = 4 }))
  assert(not pcall(inspect, 1, 4))
  assert(inspect(1, { indent = false }) == "1")
end


print("testing cycles and shared tables")

do
  local t = { name = "root" }
  t.self = t
  assert(inspect(t) == '<1>{ name = "root", self = <table 1> }')

  local shared = { 1 }
  assert(inspect({ shared, shared, { shared } }) == "{ <1>{ 1 }, <table 1>, { <table 1> } }")

  local a, b = {}, {}
  a.b, b.a = b, a
  assert(inspect({ a, b }) == "{ <1>{ b = <2>{ a = <table 1> } }, <table 2> }")

  -- a table used as a key
  local k = { "key" }
  assert(inspect({ [k] = k }) == '{ [<1>{ "key" }] = <table 1> }')

  -- a metatable shared by many objects
  local mt = {}
  local text = inspect({ setmetatable({}, mt), setmetatable({}, mt) }, { metatables = true })
  assert(text == "{ { <metatable> = <1>{} }, { <metatable> = <table 1> } }", text)
end


print("testing other values")

do
  local function f () end
  local line = debug.getinfo(f, "S").linedefined
  assert(inspect(f) == ("<function %s:%s>"):format(debug.getinfo(f, "S").short_src, line))
  assert(inspect(print):find("^<function: "))
  assert(inspect(coroutine.create(f)):find("^<thread: "))
  assert(inspect(io.stdout):find("^<file %("))
  assert(inspect({ f = print }):find("^{ f = <function: "))

  -- userdata use __tostring and __name
  local ud = io.tmpfile()
  assert(inspect(ud):find("^<file %("))
  ud:close()
  assert(inspect(ud) == "<file (closed)>")

  -- a failing __tostring raises
  local bad = setmetatable({}, { __tostring = function () error("no text") end })
  assert(inspect(bad) == "{}")  -- tables show their contents, not __tostring
  local u = io.tmpfile()
  debug.setmetatable(u, { __tostring = function () error("no text") end })
  local ok, err = pcall(inspect, u)
  assert(not ok and err:find("no text"))
  debug.setmetatable(u, getmetatable(io.stdout))
  u:close()

  if vec3 then
    assert(inspect(vec3(1, 2, 3)) == tostring(vec3(1, 2, 3)))
    assert(inspect({ v = vec2(1, 2) }) == ("{ v = %s }"):format(tostring(vec2(1, 2))))
  end
end


print("testing deep nesting")

do
  local t = {}
  local cur = t
  for _ = 1, 500 do cur.next = {}; cur = cur.next end
  local text = inspect(t, { indent = false })
  local _, opened = text:gsub("{ next", "")
  assert(opened == 100 and text:find("{...}"))
end


print("testing many entries")

do
  local t = {}
  for i = 1, 100000 do t[("key%s"):format(i)] = i end
  local text = inspect(t, { indent = false })
  -- sorted: key1, key10, key100...
  local keys = {}
  for i = 1, 100000 do keys[i] = ("key%s"):format(i) end
  table.sort(keys)
  for i = 1, #keys do keys[i] = ("%s = %s"):format(keys[i], t[keys[i]]) end
  assert(text == ("{ %s }"):format(table.concat(keys, ", ")))
end

print("testing other keys and options")

do
  local k1, k2 = {}, print
  local text = inspect({ [k1] = 1, [k2] = 2, [true] = 3, x = 4 }, { indent = false })
  assert(text:find("^{ x = 4, %[true%] = 3, "), text)
  assert(text:find("%[{}%] = 1") and text:find("%[<function: [^>]+>%] = 2"), text)
  assert(inspect({ 1 }, { depth = -1 }) == "{...}")
  assert(inspect({ 1, 2 }, { items = -3 }) == "{ ... (2 more) }")
end

print("OK")
