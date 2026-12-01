print("testing msgpack")

local json = require "json"
local msgpack = require "msgpack"
local debug = require "debug"

local function fails (f, ...)
  return not pcall(f, ...)
end

local function errmsg (msg, f, ...)
  local ok, err = pcall(f, ...)
  assert(not ok and string.find(err, msg, 1, true), err)
end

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


print("testing msgpack round trips")

for _, v in ipairs({ 0, 1, -1, 127, 128, -32, -33, 2^40 | 0, -(2^40 | 0), math.maxinteger, math.mininteger, 1.5, -0.25, 1e300, "", "abc", string.rep("z", 70000), true, false }) do
  assert(deepeq(msgpack.unpack(msgpack.pack(v)), v))
end

do
  local nested = { a = { 1, 2, { b = "c" } }, [10] = false, list = { 1.5, "x", {} } }
  assert(deepeq(msgpack.unpack(msgpack.pack(nested)), nested))
  local big = {}
  for i = 1, 1000 do big[("k%s"):format(i)] = i end
  assert(deepeq(msgpack.unpack(msgpack.pack(big)), big))
  local a, b, c = msgpack.unpack(msgpack.pack(1, "two", { 3 }))
  assert(a == 1 and b == "two" and deepeq(c, { 3 }))
end


print("testing msgpack packers")

do
  local p = msgpack.new()
  p:array({ 1, 2 }, { 3 })
  local a1, a2 = msgpack.unpack(tostring(p))
  assert(deepeq(a1, { 1, 2 }) and deepeq(a2, { 3 }))
  p = msgpack.new()
  p:integer(2^40 | 0)
  assert(msgpack.unpack(tostring(p)) == 2^40 | 0)
  assert(type(msgpack.packers.int) == "function")
  assert(fails(p.uint8, p, "x"))
  assert(fails(p.uint8, p, 1.5))
  assert(fails(p.binary, p, {}))
  assert(fails(p.float, p, "y"))
  p = msgpack.new()
  p:string(12)
  assert(msgpack.unpack(tostring(p)) == "12")
  p = msgpack.new()
  p:integer(7)
  local before = #p
  assert(fails(function () return p({ 1, function () end }) end))
  assert(fails(p.array, p, { 2, function () end }))
  assert(#p == before and msgpack.unpack(tostring(p)) == 7)
  p:integer(8)
  local x, y = msgpack.unpack(tostring(p))
  assert(x == 7 and y == 8)
end


print("testing msgpack options")

msgpack.setoption("integer", true)
assert(msgpack.unpack(msgpack.pack(1.5)) == 1.5)
assert(math.type(msgpack.unpack(msgpack.pack(3.0))) == "integer")
msgpack.setoption("double", true)
assert(math.type(msgpack.unpack(msgpack.pack(3.0))) == "float")

msgpack.setoption("with_hole", true)
do
  assert(msgpack.pack({ n = 1e12 | 0 }) == "\x81\xa1n\xcf\x00\x00\x00\xe8\xd4\xa5\x10\x00")
  assert(msgpack.pack({ n = 3 }) == "\x93\xc0\xc0\xc0")
  assert(msgpack.pack({ n = 16 }) == ("\xdc\x00\x10%s"):format(string.rep("\xc0", 16)))
  assert(msgpack.pack({ n = 17 }) == "\x81\xa1n\x11")
  assert(msgpack.pack({ 1, 2, n = 2 }) == "\x92\x01\x02")
end
msgpack.setoption("without_hole", true)
assert(msgpack.pack({ n = 3 }) == "\x81\xa1n\x03")

errmsg("msgpack option 'full64bits' can only be read", msgpack.setoption, "full64bits", true)
errmsg("boolean expected", msgpack.setoption, "with_hole", 1)


print("testing msgpack.with")

do
  local mp = msgpack.with({ with_hole = true, sentinel = true })
  assert(mp.pack({ 1, nil, 3 }) == "\x93\x01\xc0\x03")
  assert(msgpack.pack({ 1, nil, 3 }) == "\x82\x01\x01\x03\x03")
  assert(mp.unpack("\x91\xc0")[1] == msgpack.null and msgpack.unpack("\x91\xc0")[1] == nil)
  msgpack.setoption("always_as_map", true)
  assert(mp.pack({ 1, 2 }) == "\x92\x01\x02")
  msgpack.setoption("without_hole", true)
  assert(mp.pack_args(1, nil) == "\x92\x01\xc0")
  assert(select(2, mp.next(mp.pack(5))) == 5)
  local bound = mp.new()
  bound({ 1, nil, 3 })
  assert(tostring(bound) == "\x93\x01\xc0\x03")
  assert(mp.null == msgpack.null)
  assert(msgpack.with({}).pack({ 1, nil, 3 }) == "\x82\x01\x01\x03\x03")
  msgpack.setoption("string_binary", true)
  msgpack.setoption("max_depth", 3)
  local fresh = msgpack.with({})   -- default flags, but the global depth limits
  assert(fresh.pack("ab") == "\xa2ab" and msgpack.pack("ab") == "\xc4\x02ab")
  assert(fails(fresh.pack, { { { {} } } }))
  msgpack.setoption("string_binary", false)
  msgpack.setoption("max_depth", 32)
end


print("testing msgpack decoding")

do
  assert(deepeq(msgpack.unpack("\x82\xcb\x7f\xf8\x00\x00\x00\x00\x00\x00\x01\xa1a\x02"), { a = 2 }))
  local v = msgpack.unpack(("%s\x90"):format(string.rep("\x91", 32)))
  for _ = 1, 32 do v = v[1] end
  assert(deepeq(v, {}))
  assert(deepeq({ msgpack.next(msgpack.pack(1, 2), 1, 2^40 | 0) }, { 0, 1, 2 }))
  errmsg("bad argument #3 to 'msgpack.next' (invalid limit)", msgpack.next, msgpack.pack(1), 1, -1)
end


print("testing msgpack extension round trips")

do
  local Point = {}
  Point.__index = Point
  msgpack.extend({
    __ext = 5,
    __pack = function (v) return string.pack("<ii", v.x, v.y) end,
    __unpack = function (s)
      local x, y = string.unpack("<ii", s)
      return setmetatable({ x = x, y = y }, Point)
    end,
  })
  Point.__ext = 5
  local pt = msgpack.unpack(msgpack.pack(setmetatable({ x = 3, y = -4 }, Point)))
  assert(getmetatable(pt) == Point and pt.x == 3 and pt.y == -4)
  errmsg("bad argument #2 to 'msgpack.extend_clear' (Reserved extension-type identifier)", msgpack.extend_clear, 5, 20)
  assert(msgpack.extend_get(5) == nil)
  assert(deepeq(msgpack.unpack(msgpack.pack(vec3(1, 2, 3))), vec3(1, 2, 3)))
end


print("testing msgpack.null")

do
  assert(msgpack.null == json.null and msgpack.null == msgpack.sentinel)
  assert(msgpack.pack(json.null) == msgpack.pack(nil))
  json.setoption("null", false)
  local withnull = json.decode("[1,null,2]")
  assert(msgpack.pack(withnull) == "\x93\x01\xc0\x02")
  json.setoption("null", true)
  msgpack.setoption("sentinel", true)
  local back = msgpack.unpack("\x93\x01\xc0\x02")
  assert(back[2] == json.null and json.encode(back) == "[1,null,2]")
  msgpack.setoption("sentinel", false)
end


print("testing msgpack scanning, integers and array detection")

do
  local k31 = string.rep("k", 31)
  local t = msgpack.unpack(("\x82\xa1a\x01\xbf%s\xa0"):format(k31))
  assert(t.a == 1 and t[k31] == "")
  for _, k in ipairs({ "", "a", k31, ("%sk"):format(k31) }) do
    assert(deepeq(msgpack.unpack(msgpack.pack({ [k] = k })), { [k] = k }))
  end
  for _, s in ipairs({ "\x81\xa3ab", "\x81\xa1a", "\xa5abc", "\x92\xa1a", "\xdd\xff\xff\xff\xff",
                       "\xdf\xff\xff\xff\xff\xa1a\x01", "\x91\xd9\x05ab" }) do
    errmsg("msgpack format data is incomplete", msgpack.unpack, s)
  end

  for _, v in ipairs({ 0, -1, -32, -33, 127, 128, 255, 256, 65535, 65536, -(1 << 31), (1 << 32) - 1, 1 << 32, math.maxinteger, math.mininteger }) do
    local back = msgpack.unpack(msgpack.pack(v))
    assert(back == v and math.type(back) == "integer")
  end
  assert(msgpack.unpack("\xcf\xff\xff\xff\xff\xff\xff\xff\xff") == -1)
  assert(msgpack.unpack("\xcf\x80\x00\x00\x00\x00\x00\x00\x00") == math.mininteger)
  assert(math.type(msgpack.unpack("\xcf\x80\x00\x00\x00\x00\x00\x00\x01")) == "integer")
  assert(math.ult(math.maxinteger, msgpack.unpack("\xcf\x80\x00\x00\x00\x00\x00\x00\x01")))
  local up = msgpack.new()
  up:unsigned(msgpack.unpack("\xcf\xff\xff\xff\xff\xff\xff\xff\xfe"))
  assert(tostring(up) == "\xcf\xff\xff\xff\xff\xff\xff\xff\xfe")
  assert(msgpack.unpack("\xd3\x80\x00\x00\x00\x00\x00\x00\x00") == math.mininteger)

  assert(msgpack.pack({}) == "\x90")
  assert(msgpack.pack({ 1, 2, 3 }) == "\x93\x01\x02\x03")
  assert(msgpack.pack({ [2] = 1 }):byte() == 0x81)
  assert(msgpack.pack({ 1, x = 1 }):byte() == 0x82)
  assert(msgpack.pack({ [0] = 1 }):byte() == 0x81)
  assert(msgpack.pack({ [1.5] = 1 }):byte() == 0x81)
  assert(msgpack.pack({ 1, 2, n = 2 }) == "\x92\x01\x02")
  assert(msgpack.pack({ 1, n = 3 }):byte() == 0x82)
  assert(msgpack.pack({ 1, n = 100 }):byte() == 0x82)
  assert(msgpack.pack({ 1, n = 0 }):byte() == 0x82)
  assert(msgpack.pack({ 1, n = "2" }):byte() == 0x82)
  msgpack.setoption("with_hole", true)
  assert(msgpack.pack({ 1, nil, 3 }) == "\x93\x01\xc0\x03")
  assert(msgpack.pack({ [20] = 1 }) == "\x81\x14\x01")
  assert(msgpack.pack({ [17] = 1 }) == "\x81\x11\x01")
  assert(msgpack.pack({ [16] = 1 }) == ("\xdc\x00\x10%s\x01"):format(string.rep("\xc0", 15)))
  local half = { [2] = 1 }
  for i = 22, 40 do half[i] = 1 end   -- 20 of 40 slots used
  local s = msgpack.pack(half)
  assert(s == ("\xdc\x00\x28\xc0\x01%s%s"):format(string.rep("\xc0", 19), string.rep("\x01", 19)))
  half[22] = nil
  assert(msgpack.pack(half):byte() == 0xde)
  msgpack.setoption("without_hole", true)
end


print("testing msgpack depth limits, empty input and packer buffers")

do
  local function chain (n)
    local t = {}
    local cur = t
    for _ = 2, n do
      cur[1] = {}
      cur = cur[1]
    end
    return t
  end
  local function deep (n)
    return ("%s\xc0"):format(string.rep("\x91", n))
  end
  assert(msgpack.getoption("max_depth") == 32)
  assert(msgpack.pack(chain(32)) == ("%s\x90"):format(string.rep("\x91", 31)))
  local ok, err = pcall(msgpack.pack, chain(33))
  assert(not ok and err:find("maximum table nesting depth exceeded", 1, true))
  local cyc = {}
  cyc[1] = cyc
  assert(fails(msgpack.pack, cyc))
  msgpack.setoption("max_depth", 50)
  assert(msgpack.getoption("max_depth") == 50)
  assert(pcall(msgpack.pack, chain(50)) and fails(msgpack.pack, chain(51)))
  msgpack.setoption("max_depth", 32)
  local mp = msgpack.with({ max_depth = 3 })
  assert(pcall(mp.pack, chain(3)) and fails(mp.pack, chain(4)))
  assert(fails(mp.new(), chain(4)))
  assert(fails(msgpack.setoption, "max_depth", 0))
  assert(fails(msgpack.setoption, "max_depth", 201))
  assert(fails(msgpack.setoption, "max_depth", true))
  assert(fails(msgpack.with, { max_depth = 1.5 }))

  assert(msgpack.getoption("decode_max_depth") == 1000)
  assert(pcall(msgpack.unpack, deep(1000)))
  ok, err = pcall(msgpack.unpack, deep(1001))
  assert(not ok and err:find("nests too deeply", 1, true))
  assert(deepeq(msgpack.unpack(("\x81\xc0%s"):format(deep(40))), {}))
  msgpack.setoption("decode_max_depth", 32)
  assert(pcall(msgpack.unpack, deep(32)) and fails(msgpack.unpack, deep(33)))
  -- empty containers count, as when encoding
  local one = msgpack.with({ decode_max_depth = 1, max_depth = 1 })
  assert(pcall(one.unpack, "\x90") and fails(one.unpack, "\x91\x90") and fails(one.unpack, "\x81\xa1k\x80"))
  assert(pcall(one.pack, {}) and fails(one.pack, { {} }))
  msgpack.setoption("decode_max_depth", 1000)
  assert(fails(msgpack.setoption, "decode_max_depth", 0))
  assert(fails(msgpack.setoption, "decode_max_depth", 1001))
  assert(fails(msgpack.with({ decode_max_depth = 2 }).unpack, deep(3)))

  ok, err = pcall(msgpack.unpack, "")
  assert(not ok and err:find("incomplete", 1, true))
  local pos, val = msgpack.next("")
  assert(pos == -1 and val == nil)
  pos, val = msgpack.next(msgpack.pack(1), 0)
  assert(pos == 0 and val == nil)

  local p = msgpack.new()
  for i = 1, 1000 do
    p:integer(i)
  end
  local all = { msgpack.unpack(tostring(p)) }
  assert(#all == 1000 and all[1000] == 1000)
  p:string(string.rep("z", 100000))
  assert(#p > 100000)
  assert(fails(p, { 1, print }))
  p:integer(1001)
  all = { msgpack.unpack(tostring(p)) }
  assert(#all == 1002 and all[1001] == string.rep("z", 100000) and all[1002] == 1001)
  do
    local q <close> = msgpack.new()
    q:string(string.rep("q", 5000))
  end
  assert(fails(p.array, p, "not a table"))
  assert(fails(p.table, p, 5))
  assert(fails(p._table, p, 5))
end

local function check (v, enc, mp)
  mp = mp or msgpack
  local s = mp.pack(v)
  assert(s == enc)
  assert(deepeq(mp.unpack(s), v))
end

local defaults = {
  unsigned = true, integer = false, float = false, double = true,
  string_compat = false, string_binary = false,
  empty_table_as_array = true, without_hole = true, with_hole = false, always_as_map = false,
  small_lua = false, full64bits = true, long_double = false, sentinel = false, ignore_invalid = false,
  max_depth = 32, decode_max_depth = 1000,
}

local function checkdefaults ()
  for k, v in pairs(defaults) do assert(msgpack.getoption(k) == v, k) end
end


print("testing msgpack option defaults and groups")

do
  checkdefaults()
  assert(msgpack.safe() == false)
  errmsg("bad argument #1 to 'msgpack.getoption' (invalid option 'bogus')", msgpack.getoption, "bogus")
  errmsg("msgpack option 'small_lua' can only be read", msgpack.setoption, "small_lua", true)
  errmsg("msgpack option 'long_double' can only be read", msgpack.setoption, "long_double", false)
  errmsg("bad argument #1 to 'msgpack.setoption' (invalid option 'bogus')", msgpack.setoption, "bogus", true)
  errmsg("boolean expected", msgpack.setoption, "sentinel", 1)
  errmsg("msgpack option 'max_depth' takes an integer", msgpack.setoption, "max_depth", 2.5)
  errmsg("invalid encoder depth", msgpack.setoption, "max_depth", 201)
  errmsg("invalid decoder depth", msgpack.setoption, "decode_max_depth", 0)

  msgpack.setoption("float", true)
  assert(msgpack.getoption("float") and not msgpack.getoption("double") and not msgpack.getoption("integer"))
  msgpack.setoption("float", false)
  assert(msgpack.getoption("double") and not msgpack.getoption("float"))
  msgpack.setoption("integer", true)
  assert(msgpack.getoption("integer") and not msgpack.getoption("double"))
  msgpack.setoption("double", true)

  msgpack.setoption("string_binary", true)
  assert(msgpack.getoption("string_binary") and not msgpack.getoption("string_compat"))
  msgpack.setoption("string_compat", true)
  assert(msgpack.getoption("string_compat") and not msgpack.getoption("string_binary"))
  msgpack.setoption("string_compat", false)
  assert(not msgpack.getoption("string_compat") and not msgpack.getoption("string_binary"))

  msgpack.setoption("with_hole", true)
  assert(msgpack.getoption("with_hole") and not msgpack.getoption("without_hole"))
  msgpack.setoption("always_as_map", true)
  assert(msgpack.getoption("always_as_map") and not msgpack.getoption("with_hole"))
  msgpack.setoption("always_as_map", false)
  assert(msgpack.getoption("without_hole") and not msgpack.getoption("always_as_map"))

  for _, name in ipairs({ "unsigned", "empty_table_as_array", "sentinel", "ignore_invalid" }) do
    local old = msgpack.getoption(name)
    msgpack.setoption(name, not old)
    assert(msgpack.getoption(name) == not old)
    msgpack.setoption(name, old)
  end

  msgpack.set_string("string_binary")
  assert(msgpack.getoption("string_binary") and msgpack.pack("ab") == "\xc4\x02ab")
  msgpack.set_string("string_compat")
  assert(msgpack.getoption("string_compat") and msgpack.pack(string.rep("x", 40)):sub(1, 3) == "\xda\x00\x28")
  msgpack.set_string("string")
  assert(msgpack.pack(string.rep("x", 40)):sub(1, 2) == "\xd9\x28")
  msgpack.set_integer("signed")
  assert(not msgpack.getoption("unsigned") and msgpack.pack(200) == "\xd1\x00\xc8")
  msgpack.set_integer("unsigned")
  assert(msgpack.pack(200) == "\xcc\xc8")
  msgpack.set_number("float")
  assert(msgpack.getoption("float") and msgpack.pack(1.5) == "\xca\x3f\xc0\x00\x00")
  msgpack.set_number("double")
  assert(msgpack.pack(1.5) == "\xcb\x3f\xf8\x00\x00\x00\x00\x00\x00")
  msgpack.set_array("with_hole")
  assert(msgpack.getoption("with_hole") and msgpack.pack({ 1, nil, 3 }) == "\x93\x01\xc0\x03")
  msgpack.set_array("always_as_map")
  assert(msgpack.getoption("always_as_map") and msgpack.pack({ 7 }) == "\x81\x01\x07")
  msgpack.set_array("without_hole")
  msgpack.setoption("empty_table_as_array", true)
  errmsg("bad argument #1 to 'msgpack.set_number' (invalid option 'integer')", msgpack.set_number, "integer")
  errmsg("invalid option", msgpack.set_string, "bin")
  errmsg("invalid option", msgpack.set_array, "holes")
  errmsg("invalid option", msgpack.set_integer, 1)

  msgpack.setoption("empty_table_as_array", false)
  assert(msgpack.pack({}) == "\x80" and msgpack.pack({ 1 }) == "\x91\x01")
  msgpack.setoption("empty_table_as_array", true)
  assert(msgpack.pack({}) == "\x90")
  checkdefaults()
end


print("testing msgpack nil, booleans and integer formats")

do
  assert(msgpack.pack(nil) == "\xc0" and msgpack.pack(false) == "\xc2" and msgpack.pack(true) == "\xc3")
  assert(msgpack.pack(nil, true, false) == "\xc0\xc3\xc2")
  local a, b, c = msgpack.unpack("\xc0\xc3\xc2")
  assert(a == nil and b == true and c == false and select("#", msgpack.unpack("\xc0\xc0")) == 2)

  local unsigned = {
    { 0, "\x00" }, { 1, "\x01" }, { 127, "\x7f" },
    { 128, "\xcc\x80" }, { 255, "\xcc\xff" },
    { 256, "\xcd\x01\x00" }, { 65535, "\xcd\xff\xff" },
    { 65536, "\xce\x00\x01\x00\x00" }, { 0xffffffff, "\xce\xff\xff\xff\xff" },
    { 1 << 32, "\xcf\x00\x00\x00\x01\x00\x00\x00\x00" },
    { math.maxinteger, "\xcf\x7f\xff\xff\xff\xff\xff\xff\xff" },
    { -1, "\xff" }, { -32, "\xe0" },
    { -33, "\xd0\xdf" }, { -128, "\xd0\x80" },
    { -129, "\xd1\xff\x7f" }, { -32768, "\xd1\x80\x00" },
    { -32769, "\xd2\xff\xff\x7f\xff" }, { -(1 << 31), "\xd2\x80\x00\x00\x00" },
    { -(1 << 31) - 1, "\xd3\xff\xff\xff\xff\x7f\xff\xff\xff" },
    { math.mininteger, "\xd3\x80\x00\x00\x00\x00\x00\x00\x00" },
  }
  for _, c in ipairs(unsigned) do check(c[1], c[2]) end

  local signed = {
    { 0, "\x00" }, { 127, "\x7f" }, { -32, "\xe0" }, { -33, "\xd0\xdf" },
    { 128, "\xd1\x00\x80" }, { 32767, "\xd1\x7f\xff" },
    { 32768, "\xd2\x00\x00\x80\x00" }, { 0x7fffffff, "\xd2\x7f\xff\xff\xff" },
    { 1 << 31, "\xd3\x00\x00\x00\x00\x80\x00\x00\x00" },
    { math.maxinteger, "\xd3\x7f\xff\xff\xff\xff\xff\xff\xff" },
    { -32769, "\xd2\xff\xff\x7f\xff" }, { math.mininteger, "\xd3\x80\x00\x00\x00\x00\x00\x00\x00" },
  }
  msgpack.setoption("unsigned", false)
  for _, c in ipairs(signed) do check(c[1], c[2]) end
  msgpack.setoption("unsigned", true)
  local sp = msgpack.with({ unsigned = false })
  for _, c in ipairs(signed) do check(c[1], c[2], sp) end

  local decoded = {
    { "\xcc\x00", 0 }, { "\xcd\x00\x7f", 127 }, { "\xce\x00\x00\x00\x01", 1 },
    { "\xcf\x00\x00\x00\x00\x00\x00\x00\x01", 1 },
    { "\xd0\x05", 5 }, { "\xd0\xff", -1 }, { "\xd0\x80", -128 },
    { "\xd1\x00\x05", 5 }, { "\xd1\xff\xff", -1 }, { "\xd1\x80\x00", -32768 },
    { "\xd2\x00\x00\x00\x05", 5 }, { "\xd2\xff\xff\xff\xff", -1 },
    { "\xd3\x00\x00\x00\x00\x00\x00\x00\x05", 5 }, { "\xd3\xff\xff\xff\xff\xff\xff\xff\xff", -1 },
    { "\xe0", -32 }, { "\xf0", -16 }, { "\x7f", 127 },
  }
  for _, c in ipairs(decoded) do
    local v = msgpack.unpack(c[1])
    assert(v == c[2] and math.type(v) == "integer")
  end
  local big = msgpack.unpack("\xcf\x80\x00\x00\x00\x00\x00\x00\x00")
  assert(big == math.mininteger and math.type(big) == "integer")
end


print("testing msgpack float formats")

do
  check(1.5, "\xcb\x3f\xf8\x00\x00\x00\x00\x00\x00")
  check(-0.25, "\xcb\xbf\xd0\x00\x00\x00\x00\x00\x00")
  check(3.0, "\xcb\x40\x08\x00\x00\x00\x00\x00\x00")
  check(0.0, "\xcb\x00\x00\x00\x00\x00\x00\x00\x00")
  check(math.huge, "\xcb\x7f\xf0\x00\x00\x00\x00\x00\x00")
  check(-math.huge, "\xcb\xff\xf0\x00\x00\x00\x00\x00\x00")
  check(0.1, string.pack(">Bd", 0xcb, 0.1))
  assert(msgpack.pack(-0.0) == "\xcb\x80\x00\x00\x00\x00\x00\x00\x00")
  assert(1 / msgpack.unpack(msgpack.pack(-0.0)) == -math.huge)
  local nan = msgpack.pack(0 / 0)
  assert(#nan == 9 and nan:byte() == 0xcb)
  local back = msgpack.unpack(nan)
  assert(back ~= back)

  msgpack.setoption("float", true)
  check(1.5, "\xca\x3f\xc0\x00\x00")
  check(3.0, "\xca\x40\x40\x00\x00")
  check(math.huge, "\xca\x7f\x80\x00\x00")
  assert(msgpack.pack(7) == "\x07" and msgpack.pack(-0.0) == "\xca\x80\x00\x00\x00")
  local f = msgpack.unpack(msgpack.pack(0.1))
  assert(f ~= 0.1 and f == string.unpack("f", string.pack("f", 0.1)) and math.type(f) == "float")
  msgpack.setoption("double", true)

  msgpack.setoption("integer", true)
  assert(msgpack.pack(3.0) == "\x03" and msgpack.pack(-40.0) == "\xd0\xd8")
  assert(msgpack.pack(2.0 ^ 53) == "\xcf\x00\x20\x00\x00\x00\x00\x00\x00")
  assert(msgpack.pack(1.5) == "\xcb\x3f\xf8\x00\x00\x00\x00\x00\x00")
  assert(msgpack.pack(2.0 ^ 63):byte() == 0xcb)
  msgpack.setoption("double", true)

  for _, c in ipairs({
    { "\xca\x3f\xc0\x00\x00", 1.5 }, { "\xca\xc0\x00\x00\x00", -2.0 }, { "\xca\xff\x80\x00\x00", -math.huge },
    { "\xca\x3d\xcc\xcc\xcd", string.unpack(">f", "\x3d\xcc\xcc\xcd") },
    { "\xcb\x3f\xf8\x00\x00\x00\x00\x00\x00", 1.5 }, { "\xcb\x40\x00\x00\x00\x00\x00\x00\x00", 2.0 },
  }) do
    local v = msgpack.unpack(c[1])
    assert(v == c[2] and math.type(v) == "float")
  end
  back = msgpack.unpack("\xca\x7f\xc0\x00\x00")
  assert(back ~= back)
  checkdefaults()
end


print("testing msgpack string and binary formats")

do
  local str = {
    { 0, "\xa0" }, { 1, "\xa1" }, { 31, "\xbf" },
    { 32, "\xd9\x20" }, { 255, "\xd9\xff" },
    { 256, "\xda\x01\x00" }, { 65535, "\xda\xff\xff" },
    { 65536, "\xdb\x00\x01\x00\x00" },
  }
  for _, c in ipairs(str) do
    local s = string.rep("s", c[1])
    check(s, ("%s%s"):format(c[2], s))
  end
  check("a\0b", "\xa3a\0b")

  msgpack.setoption("string_compat", true)
  for _, c in ipairs({
    { 0, "\xa0" }, { 31, "\xbf" }, { 32, "\xda\x00\x20" }, { 255, "\xda\x00\xff" },
    { 65535, "\xda\xff\xff" }, { 65536, "\xdb\x00\x01\x00\x00" },
  }) do
    local s = string.rep("c", c[1])
    check(s, ("%s%s"):format(c[2], s))
  end

  msgpack.setoption("string_binary", true)
  local bin = {
    { 0, "\xc4\x00" }, { 1, "\xc4\x01" }, { 255, "\xc4\xff" },
    { 256, "\xc5\x01\x00" }, { 65535, "\xc5\xff\xff" },
    { 65536, "\xc6\x00\x01\x00\x00" },
  }
  for _, c in ipairs(bin) do
    local s = string.rep("b", c[1])
    check(s, ("%s%s"):format(c[2], s))
  end
  assert(msgpack.pack({ k = "v" }) == "\x81\xc4\x01k\xc4\x01v")
  msgpack.setoption("string_binary", false)
  checkdefaults()

  local bp = msgpack.with({ string_binary = true })
  for _, c in ipairs(bin) do
    local s = string.rep("w", c[1])
    check(s, ("%s%s"):format(c[2], s), bp)
  end
  assert(msgpack.pack("ab") == "\xa2ab")

  for _, s in ipairs({
    "\xd9\x03abc", "\xda\x00\x03abc", "\xdb\x00\x00\x00\x03abc",
    "\xc4\x03abc", "\xc5\x00\x03abc", "\xc6\x00\x00\x00\x03abc",
  }) do
    assert(msgpack.unpack(s) == "abc")
  end
  assert(msgpack.unpack("\xd9\x00") == "" and msgpack.unpack("\xc4\x00") == "")
end


print("testing msgpack array and map formats")

do
  local function ones (n)
    local t = {}
    for i = 1, n do t[i] = 1 end
    return t
  end
  for _, c in ipairs({
    { 0, "\x90" }, { 1, "\x91" }, { 15, "\x9f" },
    { 16, "\xdc\x00\x10" }, { 65535, "\xdc\xff\xff" },
    { 65536, "\xdd\x00\x01\x00\x00" },
  }) do
    check(ones(c[1]), ("%s%s"):format(c[2], string.rep("\x01", c[1])))
  end

  check({ a = 1 }, "\x81\xa1a\x01")
  check({ [true] = false }, "\x81\xc3\xc2")
  check({ [-1] = { 2 } }, "\x81\xff\x91\x02")
  for _, c in ipairs({
    { 15, "\x8f" }, { 16, "\xde\x00\x10" }, { 65535, "\xde\xff\xff" },
    { 65536, "\xdf\x00\x01\x00\x00" },
  }) do
    local t = {}
    for i = 1, c[1] do t[-i] = true end
    local s = msgpack.pack(t)
    assert(s:sub(1, #c[2]) == c[2] and deepeq(msgpack.unpack(s), t))
  end

  msgpack.setoption("always_as_map", true)
  assert(msgpack.pack({}) == "\x80")
  assert(msgpack.pack({ 5, 6 }) == "\x82\x01\x05\x02\x06")
  msgpack.setoption("without_hole", true)

  for _, c in ipairs({
    { "\xdc\x00\x02\x01\x02", { 1, 2 } }, { "\xdd\x00\x00\x00\x02\x01\x02", { 1, 2 } },
    { "\xdc\x00\x00", {} }, { "\xdd\x00\x00\x00\x00", {} }, { "\x80", {} },
    { "\xde\x00\x01\xa1a\x01", { a = 1 } }, { "\xdf\x00\x00\x00\x01\xa1a\x01", { a = 1 } },
    { "\x82\x01\xa1x\x03\xc3", { "x", nil, true } },
    { "\x82\xc0\x01\xa1b\x02", { b = 2 } },
    { "\x82\xc0\x92\x91\x01\x02\xa1b\x02", { b = 2 } },
    { "\x82\xca\x7f\xc0\x00\x00\x81\xa1z\x01\xa1b\x02", { b = 2 } },
    { "\x92\x90\x80", { {}, {} } },
  }) do
    assert(deepeq(msgpack.unpack(c[1]), c[2]))
  end
  local sm = msgpack.with({ sentinel = true })
  local t = sm.unpack("\x81\xc0\x01")
  assert(t[msgpack.null] == 1)
  assert(sm.unpack("\x92\xc0\xc0")[2] == msgpack.null)
end


print("testing msgpack decoding errors and positions")

do
  for _, s in ipairs({
    "\xc4", "\xc4\x02a", "\xc5\x00", "\xc5\x00\x02a", "\xc6\x00\x00\x00", "\xc6\x00\x00\x00\x02a",
    "\xc7", "\xc7\x01", "\xc7\x01\x05", "\xc8\x00", "\xc8\x00\x01\x05", "\xc9\x00\x00\x00", "\xc9\x00\x00\x00\x01\x05",
    "\xca\x00\x00\x00", "\xcb\x00", "\xcc", "\xcd\x00", "\xce\x00\x00\x00", "\xcf\x00\x00\x00\x00\x00\x00\x00",
    "\xd0", "\xd1\x00", "\xd2\x00\x00\x00", "\xd3\x00\x00\x00\x00\x00\x00\x00",
    "\xd4", "\xd4\x05", "\xd5\x05\x00", "\xd6\x05\x00\x00\x00", "\xd7\x05", "\xd8\x05\x00",
    "\xd9", "\xd9\x02a", "\xda\x00", "\xda\x00\x02a", "\xdb\x00\x00\x00", "\xdb\x00\x00\x00\x02a",
    "\xdc\x00", "\xdc\x00\x01", "\xdd\x00\x00\x00", "\xde\x00", "\xde\x00\x01\x01", "\xdf\x00\x00\x00",
    "\xa1", "\x91", "\x81\x01", "\x92\x01", "",
  }) do
    errmsg("msgpack format data is incomplete", msgpack.unpack, s)
    local pos, v = msgpack.next(s)
    assert(pos < 0 and v == nil)
  end
  for _, s in ipairs({ "\xc1", "\x91\xc1", "\x81\xc1\x01", "\x01\xc1" }) do
    errmsg("msgpack format data is invalid", msgpack.unpack, s)
    errmsg("msgpack format data is invalid", msgpack.next, s, 1, 0)
  end
  errmsg("msgpack data nests too deeply", msgpack.unpack, ("%s\xc0"):format(string.rep("\x81\xc3", 1001)))
  assert(pcall(msgpack.unpack, ("%s\xc0"):format(string.rep("\x81\xc3", 1000))))
  assert(msgpack.next("\x01", 2) == -2)
  assert(msgpack.next("\x92\x01") == -3 and msgpack.next("\xc4\x02a") == -3)

  local s = "\x01\x02\x03"
  assert(select("#", msgpack.unpack(s)) == 3)
  local a, b, c = msgpack.unpack(s, 2)
  assert(a == 2 and b == 3 and c == nil and select("#", msgpack.unpack(s, 2)) == 2)
  a, b = msgpack.unpack(s, 1, 2)
  assert(a == 1 and b == 2 and select("#", msgpack.unpack(s, 1, 2)) == 2)
  assert(select("#", msgpack.unpack(s, 1, 2 ^ 40 | 0)) == 3)
  assert(msgpack.unpack(s, 1, 0, 1) == 1 and select("#", msgpack.unpack(s, 1, 0, 1)) == 1)
  assert(msgpack.unpack(s, 2, 0, 2) == 2 and select("#", msgpack.unpack(s, 2, 0, 2)) == 1)
  assert(select("#", msgpack.unpack(s, 1, 0, 0)) == 3)
  assert(select("#", msgpack.unpack(s, 1, 0, 3)) == 3)
  errmsg("msgpack format data is incomplete", msgpack.unpack, "\x92\x01\x02", 1, 0, 2)
  errmsg("start offset greater than input length", msgpack.unpack, s, 5)
  errmsg("msgpack format data is incomplete", msgpack.unpack, s, 4)
  errmsg("end position less than offset", msgpack.unpack, s, 3, 0, 1)
  errmsg("ending offset greater than input ending position", msgpack.unpack, s, 1, 0, 4)
  errmsg("bad argument #2 to 'msgpack.unpack' (integer expected)", msgpack.unpack, s, 1.5)
  errmsg("bad argument #2 to 'msgpack.unpack' (invalid integer argument)", msgpack.unpack, s, -1)
  errmsg("bad argument #3 to 'msgpack.unpack' (invalid limit)", msgpack.unpack, s, 1, -1)
  errmsg("bad argument #4 to 'msgpack.unpack' (integer expected)", msgpack.unpack, s, 1, 0, "x")
  errmsg("bad argument #1 to 'msgpack.unpack' (string expected, got no value)", msgpack.unpack)

  local pos, v = msgpack.next(s)
  assert(pos == 2 and v == 1)
  pos, v = msgpack.next(s, pos)
  assert(pos == 3 and v == 2)
  pos, v = msgpack.next(s, pos)
  assert(pos == 0 and v == 3)
  local all = { msgpack.next(s, 1, 0) }
  assert(deepeq(all, { 0, 1, 2, 3 }))
  all = { msgpack.next(s, 1, 2) }
  assert(deepeq(all, { 3, 1, 2 }))
  all = { msgpack.next(s, 1, 1, 2) }
  assert(deepeq(all, { 2, 1 }))
  all = { msgpack.next(s, 2, 1, 2) }
  assert(deepeq(all, { 0, 2 }))
  all = { msgpack.next("\x92\x01\x02\xa1z") }
  assert(deepeq(all, { 4, { 1, 2 } }))
  errmsg("start offset greater than input length", msgpack.next, s, 5)
end


print("testing msgpack extensions")

do
  local E = msgpack.extend({
    __ext = 9,
    __pack = function (v, id)
      assert(id == 9)
      return v.data, v.raw
    end,
    __unpack = function (s, id) return { data = s, id = id } end,
  })
  assert(msgpack.extend_get(9) == E and msgpack.extend_get(10) == nil)
  local mt = { __ext = 9 }
  local function obj (s, raw) return setmetatable({ data = s, raw = raw }, mt) end

  for _, c in ipairs({
    { 0, "\xc7\x00\x09" }, { 1, "\xd4\x09" }, { 2, "\xd5\x09" }, { 3, "\xc7\x03\x09" },
    { 4, "\xd6\x09" }, { 5, "\xc7\x05\x09" }, { 8, "\xd7\x09" }, { 16, "\xd8\x09" },
    { 17, "\xc7\x11\x09" }, { 255, "\xc7\xff\x09" },
    { 256, "\xc8\x01\x00\x09" }, { 65535, "\xc8\xff\xff\x09" },
    { 65536, "\xc9\x00\x01\x00\x00\x09" },
  }) do
    local data = string.rep("e", c[1])
    local s = msgpack.pack(obj(data))
    assert(s == ("%s%s"):format(c[2], data))
    local back = msgpack.unpack(s)
    assert(back.data == data and back.id == 9)
  end
  for _, s in ipairs({
    "\xd5\x09ab", "\xc7\x02\x09ab", "\xc8\x00\x02\x09ab", "\xc9\x00\x00\x00\x02\x09ab",
  }) do
    assert(deepeq(msgpack.unpack(s), { data = "ab", id = 9 }))
  end
  assert(deepeq(msgpack.unpack("\xd6\x09abcd"), { data = "abcd", id = 9 }))
  assert(deepeq(msgpack.unpack(("\xd7\x09%s"):format(("x"):rep(8))), { data = ("x"):rep(8), id = 9 }))
  assert(deepeq(msgpack.unpack(("\xd8\x09%s"):format(("y"):rep(16))), { data = ("y"):rep(16), id = 9 }))

  assert(msgpack.pack(obj("\x01\x02", true)) == "\x01\x02")
  assert(msgpack.pack({ obj("x") }) == "\x91\xd4\x09x")
  errmsg("invalid encoder result from encoder <9>", msgpack.pack, obj(nil))
  E.__pack = nil
  errmsg("msgpack extension type: invalid encoder", msgpack.pack, obj("x"))
  E.__pack = function (v) return v.data end
  E.__unpack = 1
  errmsg("msgpack extension type: invalid decoder!", msgpack.unpack, "\xd4\x09x")
  E.__unpack = function (s, id) return { data = s, id = id } end

  local own = { __ext = 9, __pack = function (v, id) return ("own%s"):format(id) end }
  assert(msgpack.pack(setmetatable({}, own)) == "\xd6\x09own9")
  own.__pack = function () return "\xc3", true end
  assert(msgpack.pack(setmetatable({}, own)) == "\xc3")
  own.__pack = function () return {} end
  errmsg("invalid encoder result from encoder <9>", msgpack.pack, setmetatable({}, own))

  local raw = { __pack = function (v, id)
    assert(id == 0)
    return v.s, v.raw
  end }
  assert(msgpack.pack(setmetatable({ s = "\x92\x01\x02", raw = true }, raw)) == "\x92\x01\x02")
  errmsg("unregistered extension identifier must return <encoding, true>", msgpack.pack, setmetatable({ s = "x" }, raw))
  errmsg("invalid encoder result from encoder <0>", msgpack.pack, setmetatable({ raw = true }, raw))
  assert(msgpack.pack(setmetatable({ 1 }, { __pack = true })) == "\x91\x01")
  assert(msgpack.pack(setmetatable({ 1 }, { __ext = 300 })) == "\x91\x01")
  assert(msgpack.pack(setmetatable({ 1 }, { __ext = 9.5 })) == "\x91\x01")
  errmsg("msgpack extension type: not registered!", msgpack.pack, setmetatable({}, { __ext = 10 }))

  local Time = { __ext = -1 }
  Time.__pack = function (v) return string.pack(">I4", v.sec) end
  Time.__unpack = function (s, id) return setmetatable({ sec = string.unpack(">I4", s), id = id }, Time) end
  assert(msgpack.extend(Time) == Time and msgpack.extend_get(-1) == Time)
  assert(msgpack.pack(setmetatable({ sec = 42 }, Time)) == "\xd6\xff\x00\x00\x00\x2a")
  local ts = msgpack.unpack("\xd6\xff\x00\x00\x01\x00")
  assert(getmetatable(ts) == Time and ts.sec == 256 and ts.id == -1)

  msgpack.extend_clear(9, -1)
  assert(msgpack.extend_get(9) == nil and msgpack.extend_get(-1) == nil)
  local function isext (v, t, d) return getmetatable(v) == getmetatable(msgpack.ext(0, "")) and v.type == t and v.data == d end
  assert(isext(msgpack.unpack("\xd4\x09z"), 9, "z") and isext(msgpack.unpack("\xc7\x00\x0b"), 11, ""))
  assert(isext(msgpack.unpack("\xd6\xff\x00\x00\x00\x2a"), -1, "\x00\x00\x00\x2a"))
  for _, s in ipairs({ "\xd4\x09z", "\xc7\x00\x0b", "\xd6\xff\x00\x00\x00\x2a", "\xc7\x03\x80abc",
                       ("\xc8\x01\x00\x7f%s"):format(string.rep("q", 256)), "\x92\xd4\x01a\x81\xa1k\xd5\x02bc" }) do
    assert(msgpack.pack(msgpack.unpack(s)) == s)
  end
  local e = msgpack.ext(-128, "\0")
  assert(e.type == -128 and e.data == "\0" and msgpack.pack(e) == "\xd4\x80\0")
  assert(not pcall(msgpack.ext, 128, "x") and not pcall(msgpack.ext, -129, "x") and not pcall(msgpack.ext, 1, {}))
  e.type = 1000
  assert(select(2, pcall(msgpack.pack, e)):find("invalid msgpack.ext object", 1, true))
  errmsg("msgpack extension type: not registered!", msgpack.pack, obj("x"))

  local okf = function () return "" end
  errmsg("bad argument #1 to 'msgpack.extend' (Invalid extension-type identifier)", msgpack.extend, { __ext = 128, __pack = okf, __unpack = okf })
  errmsg("bad argument #1 to 'msgpack.extend' (Invalid extension-type identifier)", msgpack.extend, { __ext = -129, __pack = okf, __unpack = okf })
  errmsg("bad argument #1 to 'msgpack.extend' (invalid extension-type identifier)", msgpack.extend, { __ext = "x", __pack = okf, __unpack = okf })
  errmsg("bad argument #1 to 'msgpack.extend' (missing pack/unpack metamethods.)", msgpack.extend, { __ext = 1, __pack = okf })
  errmsg("bad argument #1 to 'msgpack.extend' (missing pack/unpack metamethods.)", msgpack.extend, { __ext = 1, __unpack = okf })
  errmsg("bad argument #1 to 'msgpack.extend' (table expected, got number)", msgpack.extend, 1)
  for id = 20, 23 do
    errmsg("bad argument #1 to 'msgpack.extend' (Reserved extension-type identifier)", msgpack.extend, { __ext = id, __pack = okf, __unpack = okf })
    errmsg("bad argument #1 to 'msgpack.extend_clear' (Reserved extension-type identifier)", msgpack.extend_clear, id)
  end
  errmsg("bad argument #1 to 'msgpack.extend_get' (Invalid extension-type identifier)", msgpack.extend_get, 128)
  errmsg("bad argument #2 to 'msgpack.extend_clear' (Invalid extension-type identifier)", msgpack.extend_clear, 1, -200)
  errmsg("bad argument #1 to 'msgpack.extend_clear' (number expected, got string)", msgpack.extend_clear, "x")
  assert(msgpack.extend_get(127) == nil and msgpack.extend_get(-128) == nil)
end


print("testing msgpack type extensions")

do
  local F = msgpack.extend({
    __ext = 12,
    __pack = function (v) return type(v) end,
    __unpack = function (s) return ("decoded %s"):format(s) end,
  })
  assert(msgpack.gettype("function") == nil)
  errmsg("type <function> cannot be msgpack'd", msgpack.pack, print)
  assert(msgpack.settype("function", 12) == 12 and msgpack.gettype("function") == F)
  assert(msgpack.pack(print) == "\xd7\x0cfunction")
  assert(msgpack.unpack(msgpack.pack({ print }))[1] == "decoded function")
  msgpack.settype("thread", 12)
  assert(msgpack.pack(coroutine.create(print)) == "\xc7\x06\x0cthread")
  msgpack.settype("userdata", 12)
  assert(msgpack.pack(io.stdout) == "\xd7\x0cuserdata")
  assert(msgpack.settype("thread", nil) == nil and msgpack.gettype("thread") == nil)
  msgpack.settype("userdata", nil)
  errmsg("type <thread> cannot be msgpack'd", msgpack.pack, coroutine.create(print))
  errmsg("type <userdata> cannot be msgpack'd", msgpack.pack, io.stdout)

  local T13 = { __ext = 13, __pack = function (t) return tostring(#t) end, __unpack = function (s) return tonumber(s) end }
  assert(msgpack.settype("table", T13) == T13)
  assert(msgpack.gettype("table") == T13 and msgpack.extend_get(13) == T13)
  assert(msgpack.pack({ 1, 2, 3 }) == "\xd4\x0d3" and msgpack.unpack(msgpack.pack({ 1, 2 })) == 2)
  assert(msgpack.pack(setmetatable({}, { __pack = function () return "\xc2", true end })) == "\xc2")
  assert(tostring(msgpack.new():_table({ 1 }):table({ 1 })) == "\x91\x01\xd4\x0d1")
  msgpack.extend_clear(13)
  assert(msgpack.pack({ 1 }) == "\x91\x01")
  msgpack.settype("table", nil)
  assert(msgpack.gettype("table") == nil)

  msgpack.extend_clear(12)
  errmsg("type <function> cannot be msgpack'd", msgpack.pack, print)
  msgpack.extend(F)
  assert(msgpack.pack(print) == "\xd7\x0cfunction")
  msgpack.settype("function", nil)
  errmsg("type <function> cannot be msgpack'd", msgpack.pack, print)

  local f = function () end
  local oldmt = debug.getmetatable(f)
  debug.setmetatable(f, { __ext = 12 })
  assert(msgpack.pack(f) == "\xd7\x0cfunction")
  debug.setmetatable(f, { __ext = 14 })
  errmsg("msgpack extension type: not registered!", msgpack.pack, f)
  assert(msgpack.with({ ignore_invalid = true }).pack(f) == "\xc0")
  debug.setmetatable(f, { __pack = function (v, id) return ("\xa2%s%s"):format(type(v):sub(1, 2), id), true end })
  assert(msgpack.pack(f) == "\xa2fu0")
  debug.setmetatable(f, oldmt)
  msgpack.extend_clear(12)

  errmsg("bad argument #1 to 'msgpack.settype' (Lua type)", msgpack.settype, "bogus", 1)
  errmsg("bad argument #1 to 'msgpack.settype' (Lua type)", msgpack.settype, nil, 1)
  errmsg("bad argument #1 to 'msgpack.settype' (Lua type)", msgpack.settype, "vector", 1)
  errmsg("bad argument #1 to 'msgpack.gettype' (Lua type)", msgpack.gettype, {})
  errmsg("bad argument #1 to 'msgpack.gettype' (Lua type)", msgpack.gettype, "matrix")
  errmsg("bad argument #2 to 'msgpack.settype' (Invalid extension-type identifier)", msgpack.settype, "table", 300)
  errmsg("attempting to associate to nil msgpack extension", msgpack.settype, "table", 14)
  errmsg("attempting to associate to nil msgpack extension", msgpack.settype, "table", 21)
  errmsg("bad argument #2 to 'msgpack.settype' (extension identifier or extension table)", msgpack.settype, "table", true)
  errmsg("bad argument #2 to 'msgpack.settype' (Reserved extension-type identifier)", msgpack.settype, "table",
         { __ext = 22, __pack = print, __unpack = print })
  assert(msgpack.gettype("lightuserdata") == nil and msgpack.gettype("table") == nil)

  if T then
    local lud = T.pushuserdata(1)
    errmsg("type <userdata> cannot be msgpack'd", msgpack.pack, lud)
    assert(msgpack.with({ ignore_invalid = true }).pack(lud) == "\xc0")
    local L = msgpack.extend({ __ext = 15, __pack = function () return "L" end, __unpack = function () return "lud" end })
    msgpack.settype("lightuserdata", 15)
    assert(msgpack.gettype("lightuserdata") == L and msgpack.gettype("userdata") == nil)
    assert(msgpack.pack(lud, msgpack.null) == "\xd4\x0fL\xc0" and msgpack.unpack("\xd4\x0fL") == "lud")
    msgpack.settype("lightuserdata", nil)
    msgpack.extend_clear(15)
  end
end


print("testing msgpack vectors, matrices and invalid values")

do
  check(vec2(1, 2), ("\xd7\x14%s"):format(string.pack("<ff", 1, 2)))
  check(vec3(1, 2, 3), ("\xc7\x0c\x15%s"):format(string.pack("<fff", 1, 2, 3)))
  check(vec4(1, 2, 3, 4), ("\xd8\x16%s"):format(string.pack("<ffff", 1, 2, 3, 4)))
  check(quat(1, 2, 3, 4), ("\xd8\x17%s"):format(string.pack("<ffff", 2, 3, 4, 1)))
  check({ vec2(-0.5, 0.25) }, ("\x91\xd7\x14%s"):format(string.pack("<ff", -0.5, 0.25)))
  assert(deepeq(msgpack.unpack(msgpack.pack({ v = vec3(0, 1e30, -1e-30) })), { v = vec3(0, 1e30, -1e-30) }))
  local v = msgpack.unpack(msgpack.pack(vec3(0.1, 0.2, 0.3)))
  assert(v == vec3(0.1, 0.2, 0.3))
  errmsg("msgpack vector: expected <8> actual <4>", msgpack.unpack, "\xd6\x14\x00\x00\x00\x00")
  errmsg("msgpack vector: expected <12> actual <8>", msgpack.unpack, ("\xd7\x15%s"):format(string.rep("\0", 8)))
  errmsg("msgpack vector: expected <16> actual <12>", msgpack.unpack, ("\xc7\x0c\x16%s"):format(string.rep("\0", 12)))
  errmsg("msgpack vector: expected <16> actual <0>", msgpack.unpack, "\xc7\x00\x17")
  errmsg("msgpack vector: expected <8> actual <16>", msgpack.unpack, ("\xd8\x14%s"):format(string.rep("\0", 16)))

  errmsg("type <matrix> cannot be msgpack'd", msgpack.pack, mat4())
  errmsg("type <matrix> cannot be msgpack'd", msgpack.pack, { m = mat2() })
  errmsg("type <function> cannot be msgpack'd", msgpack.pack, { print })
  errmsg("type <thread> cannot be msgpack'd", msgpack.pack, coroutine.create(print))
  errmsg("type <userdata> cannot be msgpack'd", msgpack.pack, io.stdout)

  local ig = msgpack.with({ ignore_invalid = true })
  assert(ig.pack(print) == "\xc0" and ig.pack({ f = print }) == "\x81\xa1f\xc0")
  assert(ig.pack(coroutine.create(print), io.stdout, mat4(), 1) == "\xc0\xc0\xc0\x01")
  msgpack.setoption("ignore_invalid", true)
  assert(msgpack.pack({ print, 2 }) == "\x92\xc0\x02")
  msgpack.setoption("ignore_invalid", false)
  checkdefaults()
end


print("testing msgpack packer methods")

do
  local function packed (name, ...)
    local p = msgpack.new()
    assert(p[name](p, ...) == p)
    return tostring(p)
  end
  local ff = string.rep("\xff", 8)
  local z7 = string.rep("\0", 7)
  for _, c in ipairs({
    { "\xc0", "nil" }, { "\xc0", "null" },
    { "\xc3", "true" }, { "\xc3", "t" }, { "\xc2", "false" }, { "\xc2", "f" },
    { "\xc3\xc2\xc3", "boolean", 1, false, 0 },
    { "\xcc\x01", "fix_uint8", 1 }, { "\xcc\xff", "fix_uint8", 255 },
    { "\xcd\x00\x01", "fix_uint16", 1 }, { "\xce\x00\x00\x00\x01", "fix_uint32", 1 },
    { ("\xcf%s\x01"):format(z7), "fix_uint64", 1 }, { ("\xcf%s"):format(ff), "fix_uint64", -1 },
    { "\xd0\x01", "fix_int8", 1 }, { "\xd0\xff", "fix_int8", -1 },
    { "\xd1\xff\xfe", "fix_int16", -2 }, { "\xd2\x00\x00\x00\x01", "fix_int32", 1 },
    { "\xd2\x80\x00\x00\x00", "fix_int32", -(1 << 31) }, { ("\xd3%s"):format(ff), "fix_int64", -1 },
    { "\xcc\x80", "fix_uint8", 384 }, { "\xd0\x80", "fix_int8", 128 },
    { "\x05", "uint8", 5 }, { "\xcc\xff", "uint8", 255 }, { "\x2c", "uint8", 300 },
    { "\xcd\xff\xff", "uint16", 65535 }, { "\x00", "uint16", 65536 },
    { "\xce\xff\xff\xff\xff", "uint32", 0xffffffff }, { "\x00", "uint32", 1 << 32 },
    { ("\xcf%s"):format(ff), "uint64", -1 },
    { "\xd0\x80", "int8", -128 }, { "\xd0\x80", "int8", 128 }, { "\x7f", "int8", 127 },
    { "\xd1\x80\x00", "int16", -32768 }, { "\xcd\x7f\xff", "int16", -32769 },
    { "\xd2\x80\x00\x00\x00", "int32", -(1 << 31) }, { "\xce\x7f\xff\xff\xff", "int32", -(1 << 31) - 1 },
    { ("\xd3\x80%s"):format(z7), "int64", math.mininteger }, { "\xcc\xc8", "int64", 200 },
    { "\x41", "char", 65 }, { "\xff", "signed_char", -1 }, { "\xd0\xc8", "signed_char", 200 },
    { "\xcc\xff", "unsigned_char", -1 },
    { "\xd1\xff\x7f", "short", -129 }, { "\xd1\x80\x00", "short", 32768 },
    { "\xcd\xff\xff", "unsigned_short", -1 }, { "\x02", "unsigned_short", 65538 },
    { "\xd2\x80\x00\x00\x00", "int", 1 << 31 }, { "\xce\xff\xff\xff\xff", "unsigned_int", -1 },
    { "\xd1\xff\x38", "long", -200 }, { "\xcc\xff", "unsigned_long", 255 },
    { ("\xd3\x80%s"):format(z7), "long_long", math.mininteger }, { ("\xcf%s"):format(ff), "unsigned_long_long", -1 },
    { ("\xcf\x80%s"):format(z7), "unsigned", math.mininteger }, { "\xd0\x80", "signed", -128 },
    { "\x05", "signed_int16", 5 }, { "\xd1\x00\xc8", "signed_int16", 200 },
    { "\xd1\xff\x38", "signed_int16", -200 }, { "\xd1\x9c\x40", "signed_int16", 40000 },
    { "\xd2\x00\x00\x9c\x40", "signed_int32", 40000 }, { "\xd1\x00\xc8", "signed_int32", 200 },
    { "\xd3\x00\x00\x00\x00\x80\x00\x00\x00", "signed_int64", 1 << 31 },
    { "\xd2\x7f\xff\xff\xff", "signed_int64", 0x7fffffff },
    { "\x01\x02\xff", "integer", 1, 2, -1 }, { "\xcc\x80", "integer", 128.0 },
    { "\xca\x3f\xc0\x00\x00", "float", 1.5 }, { "\xca\x40\x40\x00\x00", "float", 3 },
    { "\xcb\x3f\xf8\x00\x00\x00\x00\x00\x00", "double", 1.5 },
    { "\xcb\x40\x08\x00\x00\x00\x00\x00\x00", "double", 3 },
    { "\x03\xcb\x3f\xf8\x00\x00\x00\x00\x00\x00", "number", 3, 1.5 },
    { "\xa3abc\xa212", "string", "abc", 12 },
    { ("\xd9\x20%s"):format(string.rep("s", 32)), "_string", string.rep("s", 32) },
    { ("\xda\x00\x20%s"):format(string.rep("c", 32)), "string_compat", string.rep("c", 32) },
    { ("\xbf%s"):format(string.rep("c", 31)), "string_compat", string.rep("c", 31) },
    { "\xc4\x02ab", "binary", "ab" }, { ("\xc5\x01\x00%s"):format(string.rep("b", 256)), "binary", string.rep("b", 256) },
    { "\x81\xa1a\x01", "map", { a = 1 } }, { "\x82\x01\x05\x02\x06", "map", { 5, 6 } }, { "\x80", "map", {} },
    { "\x92\x01\x02", "array", { 1, 2 } }, { "\x90", "array", { a = 1 } }, { "\x91\x91\x01", "array", { { 1 } } },
    { "\x91\x01", "table", { 1 } }, { "\x81\xa1a\x01", "_table", { a = 1 } },
    { "\x05\x91\x01\xc3", "any", 5, { 1 }, true },
    { ("\xd7\x14%s"):format(string.pack("<ff", 1, 2)), "vector", vec2(1, 2) },
  }) do
    assert(packed(c[2], table.unpack(c, 3)) == c[1])
  end
  assert(packed("boolean", true, nil) == "\xc3\xc2" and packed("any", nil) == "\xc0")
  for k, f in pairs(msgpack.packers) do
    assert(msgpack.new()[k] == f)
  end

  local p = msgpack.new()
  assert(p:integer(1):string("a"):array({ 2 }) == p)
  assert(msgpack.packers.uint8(p, 3) == p)
  assert(tostring(p) == "\x01\xa1a\x91\x02\x03" and #p == 6)
  errmsg("MessagePack pack needs input", p.integer, p)
  errmsg("number has no integer representation", p.integer, p, 1.5)
  errmsg("number has no integer representation", p.fix_int8, p, 1.5)
  errmsg("number expected, got string", p.number, p, "x")
  errmsg("number expected, got table", p.double, p, {})
  errmsg("string expected, got table", p._string, p, {})
  errmsg("string expected, got table", p.string_compat, p, {})
  errmsg("table expected, got number", p.map, p, 1)
  errmsg("invalid vector type", p.vector, p, 5)
  errmsg("type <function> cannot be msgpack'd", p.any, p, print)
  errmsg("LUA_MSGPACK expected, got number", msgpack.packers.integer, 5, 1)
  errmsg("LUA_MSGPACK expected, got no value", msgpack.packers["nil"])
  assert(tostring(p) == "\x01\xa1a\x91\x02\x03" and #p == 6)

  local tag = setmetatable({}, { __ext = 16 })
  msgpack.extend({ __ext = 16, __pack = function () return "T" end, __unpack = function (s) return s end })
  p = msgpack.new()
  p:table(tag)
  p:_table(tag)
  p:any(tag)
  assert(tostring(p) == "\xd4\x10T\x90\xd4\x10T")
  msgpack.extend_clear(16)

  p = msgpack.new()
  p(1, "a")
  local _ = p + { 2 }
  _ = p << true
  _ = p .. "\xc0"
  _ = p .. "\x01" .. "\x02"
  assert(tostring(p) == "\x01\xa1a\x91\x02\xc3\xc0\x01\x02" and #p == 9)
  errmsg("string expected, got table", function () return p .. {} end)
  errmsg("LUA_MSGPACK expected", function () return "\xc0" .. p end)
  assert(#msgpack.new() == 0 and tostring(msgpack.new()) == "")

  msgpack.setoption("string_binary", true)
  msgpack.setoption("unsigned", false)
  msgpack.setoption("float", true)
  local pb = msgpack.new()
  msgpack.setoption("string_binary", false)
  msgpack.setoption("unsigned", true)
  msgpack.setoption("double", true)
  pb:string("ab")
  pb("ab", 128, 1.5)
  pb:_string("ab")
  pb:number(1.5)
  assert(tostring(pb) == "\xc4\x02ab\xc4\x02ab\xd1\x00\x80\xca\x3f\xc0\x00\x00\xa2ab\xca\x3f\xc0\x00\x00")
  checkdefaults()

  local closed
  do
    local q <close> = msgpack.new()
    q:integer(1)
    closed = q
  end
  assert(getmetatable(closed) == nil)
  errmsg("LUA_MSGPACK expected", msgpack.packers.integer, closed, 1)
  do
    local g = msgpack.new()
    g:string(string.rep("g", 1000))
  end
  collectgarbage()
end


print("testing msgpack.with and pack arguments")

do
  local w = msgpack.with({
    unsigned = false, float = true, string_compat = true, always_as_map = true,
    max_depth = 4, decode_max_depth = 5,
  })
  local keys = {}
  for k in pairs(w) do keys[#keys + 1] = k end
  table.sort(keys)
  assert(table.concat(keys, " ") == "new next null pack pack_args unpack")
  assert(w.pack(128) == "\xd1\x00\x80" and w.pack(1.5) == "\xca\x3f\xc0\x00\x00")
  assert(w.pack(string.rep("x", 32)):sub(1, 3) == "\xda\x00\x20" and w.pack({ 1 }) == "\x81\x01\x01")
  assert(w.pack_args(128, { 1 }) == "\x92\xd1\x00\x80\x81\x01\x01")
  local wp = w.new()
  wp(128, { 1 })
  assert(tostring(wp) == "\xd1\x00\x80\x81\x01\x01")
  local deep4 = { { { {} } } }
  assert(pcall(w.pack, deep4))
  errmsg("maximum table nesting depth exceeded", w.pack, { deep4 })
  errmsg("maximum table nesting depth exceeded", w.pack_args, deep4)
  errmsg("maximum table nesting depth exceeded", wp, { deep4 })
  assert(pcall(w.unpack, ("%s\xc0"):format(string.rep("\x91", 5))))
  errmsg("msgpack data nests too deeply", w.unpack, ("%s\xc0"):format(string.rep("\x91", 6)))
  assert(deepeq({ w.next("\x01\x02") }, { 2, 1 }))
  assert(msgpack.pack(128) == "\xcc\x80" and msgpack.pack({ 1 }) == "\x91\x01")
  checkdefaults()

  errmsg("unknown msgpack option 'bogus'", msgpack.with, { bogus = true })
  errmsg("msgpack option 'with_hole' takes a boolean", msgpack.with, { with_hole = 1 })
  errmsg("msgpack option names are strings", msgpack.with, { true })
  errmsg("msgpack option 'max_depth' takes an integer", msgpack.with, { max_depth = 1.5 })
  errmsg("msgpack option 'decode_max_depth' takes an integer", msgpack.with, { decode_max_depth = "1" })
  errmsg("invalid encoder depth", msgpack.with, { max_depth = 0 })
  errmsg("invalid decoder depth", msgpack.with, { decode_max_depth = 1001 })
  errmsg("msgpack option 'full64bits' can only be read", msgpack.with, { full64bits = true })
  errmsg("table expected, got no value", msgpack.with)

  errmsg("MessagePack pack needs input", msgpack.pack)
  assert(msgpack.pack_args() == "\x90" and msgpack.pack_args(nil) == "\x91\xc0")
  assert(msgpack.pack_args(1, nil, "a") == "\x93\x01\xc0\xa1a")
  local args = {}
  for i = 1, 16 do args[i] = i end
  assert(msgpack.pack_args(table.unpack(args)) == ("\xdc\x00\x10%s"):format(msgpack.pack(table.unpack(args))))

  local n = T and 40000 or 600000
  local big = {}
  for i = 1, n do big[i] = 0 end
  errmsg("too many arguments for MessagePack pack", function () return msgpack.pack(table.unpack(big)) end)

  local t = {}
  local mt = { __pack = function ()
    for k in pairs(t) do t[k] = nil end
    return "\xc0", true
  end }
  t.a, t.b, t.c = setmetatable({}, mt), setmetatable({}, mt), setmetatable({}, mt)
  errmsg("table changed while being msgpack'd", msgpack.pack, t)
end

checkdefaults()

print("testing msgpack sentinel maps, packer depth and operators")

do
  -- with 'sentinel', nil values in maps become null, as in arrays
  local s = msgpack.with({ sentinel = true })
  local m = s.unpack("\x82\xa1a\xc0\xa1b\x01")
  assert(m.a == msgpack.null and m.b == 1)
  assert(s.unpack("\x92\xc0\x01")[1] == msgpack.null)
  assert(msgpack.unpack("\x82\xa1a\xc0\xa1b\x01").a == nil)

  -- packer methods count nesting as pack does
  local w = msgpack.with({ max_depth = 1 })
  local p = w.new()
  p:any({}); p:array({}); p:map({}); p:table({})
  assert(tostring(p) == "\x90\x90\x80\x90")
  assert(fails(p.any, p, { {} }) and fails(w.pack, { {} }))
  assert(fails(p.array, p, { {} }))

  -- the operators return the packer, so they chain
  local q = msgpack.new()
  assert((q + 1) == q and (q << 2 << 3) == q and (q .. "x") == q and q(4) == q)
  assert(tostring(q) == "\x01\x02\x03x\x04")

  -- always_as_map leaves empty_table_as_array alone
  msgpack.set_array("always_as_map")
  assert(msgpack.getoption("empty_table_as_array") == true)
  assert(msgpack.pack({}) == "\x80" and msgpack.pack({ 1 }) == "\x81\x01\x01")
  msgpack.set_array("without_hole")
  assert(msgpack.pack({}) == "\x90")

  -- ignore_invalid covers tables with an unregistered __ext too
  local ig = msgpack.with({ ignore_invalid = true })
  assert(ig.pack(setmetatable({}, { __ext = 10 })) == "\xc0")
  assert(ig.pack(function () end) == "\xc0")
  assert(fails(msgpack.pack, setmetatable({}, { __ext = 10 })))
  checkdefaults()
end

print("OK")
