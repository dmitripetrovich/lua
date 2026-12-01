print("testing json")

local json = require "json"
local msgpack = require "msgpack"

local function fails (f, ...)
  return not pcall(f, ...)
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

local function nest (n)
  return ("%s%s"):format(string.rep("[", n), string.rep("]", n))
end

local function check (v, expected, opts)
  local s = json.encode(v, opts)
  assert(s == expected, s)
end

local function errmsg (f, ...)
  local ok, msg = pcall(f, ...)
  assert(not ok)
  return msg
end


print("testing json round trips")

do
  local doc = { name = "x\n\"y\"\1", list = { 1, 2.5, -3, true, false }, nested = { deeper = { "z" } }, huge = string.rep("q", 1 << 20) }
  assert(deepeq(json.decode(json.encode(doc)), doc))
  assert(json.encode(2^40 | 0) == "1099511627776")
  assert(json.encode(math.mininteger) == tostring(math.mininteger))
  assert(json.decode("1099511627776") == 2^40 | 0)
  assert(json.encode("a\0b") == '"a\\u0000b"')
  assert(json.decode('"\\u00e9\\ud83d\\ude00"') == "\u{e9}\u{1f600}")
end


print("testing json keys")

assert(json.encode({ [1] = "a", [3] = "b", x = 1 }, { sort_keys = true }) == '{"1":"a","3":"b","x":1}')
assert(json.encode({ [1.5] = 7, x = 1 }, { sort_keys = true }) == '{"1.5":7,"x":1}')
assert(json.encode({ b = 1, a = 2, c = 3 }, { keyorder = { "c", "a" } }) == '{"c":3,"a":2,"b":1}')
assert(json.encode({ ["a\0b"] = 1, ["a\0a"] = 2 }, { sort_keys = true }) == '{"a\\u0000a":2,"a\\u0000b":1}')

do
  local victim = {}
  local function clear ()
    for k in pairs(victim) do victim[k] = nil end
    collectgarbage()
    collectgarbage()
    return "1"
  end
  for i = 1, 20 do victim[("%s%s"):format(string.rep("k", 60), i)] = setmetatable({}, { __tojson = clear }) end
  check(victim, ('{"%s1":1}'):format(string.rep("k", 60)), { sort_keys = true })
end


print("testing json numbers")

do
  local function replace () return "x" end
  assert(json.encode({ 1, 0/0 }, { nan = false, exception = replace }) == '[1,"x"]')
  assert(json.encode({ a = 0/0 }, { nan = false, exception = replace }) == '{"a":"x"}')
  assert(fails(json.encode, { 0/0 }, { nan = false }))
  assert(json.encode(0/0) == "NaN")
  assert(fails(json.encode, vec3(0/0, 1, 2), { nan = false }))
  assert(json.encode(vec2(1, 2), { vectorarray = true }) == "[1.0,2.0]")
  local z = json.decode("0e400")
  assert(z == 0 and math.type(z) == "float")
end


print("testing json.decode")

do
  local v, pos = json.decode("xx[1]", 3)
  assert(deepeq(v, { 1 }) and pos == 6)
  local doc = '{"a":1}\0junk'
  local nv, epos, emsg = json.decode(doc)
  assert(nv == nil and epos == 8 and emsg == "The document root must not be followed by other values. (8)")
  assert(doc:sub(epos, epos) == "\0")
  nv, epos = json.decode("xx[1, x]", 3)
  assert(nv == nil and epos == 7 and ("xx[1, x]"):sub(epos, epos) == "x")
end


print("testing json depth")

do
  local function chain (n)
    local t = {}
    for _ = 2, n do t = { t } end
    return t
  end
  assert(json.getoption("max_depth") == 32)
  check(chain(32), nest(32))
  assert(errmsg(json.encode, chain(33)) == "maximum table nesting depth exceeded")
  local cyc = {}
  cyc[1] = cyc
  assert(fails(json.encode, cyc))
  json.setoption("max_depth", 200)
  assert(fails(json.encode, cyc))
  local deep = {}
  local cur = deep
  for _ = 1, 150 do
    cur[1] = {}
    cur = cur[1]
  end
  assert(pcall(json.encode, deep))
  json.setoption("max_depth", 32)

  assert(json.getoption("decode_max_depth") == 1000)
  assert(json.decode(nest(1000)) ~= nil)
  local dv, doff, dmsg = json.decode(nest(1001))
  assert(dv == nil and type(doff) == "number" and dmsg:find("Nesting too deep", 1, true))
  assert(select(3, json.decode(nest(100000))):find("Nesting too deep", 1, true))
  json.setoption("decode_max_depth", 5)
  assert(json.decode(nest(5)) ~= nil and json.decode(nest(6)) == nil)
  assert(json.decode('{"a":{"b":{"c":{"d":{"e":1}}}}}') ~= nil)
  assert(json.decode('{"a":{"b":{"c":{"d":{"e":{}}}}}}') == nil)
  json.setoption("decode_max_depth", 15000)
  assert(json.decode(nest(15000)) ~= nil)
  local dmax = (T and 68000 or 1000000) // 4   -- LUAI_MAXSTACK / 4
  json.setoption("decode_max_depth", dmax)
  assert(json.getoption("decode_max_depth") == dmax)
  json.setoption("decode_max_depth", 1000)
  assert(fails(json.setoption, "decode_max_depth", 0))
  assert(fails(json.setoption, "decode_max_depth", dmax + 1))
  assert(json.encode({ 1 }, { decode_max_depth = 3 }) == "[1]")
end


print("testing json nesting")

do
  local deep, cur = {}, nil
  cur = deep
  for _ = 1, 40 do cur.n = {}; cur = cur.n end
  local cycle = {}
  cycle.self = cycle
  assert(fails(json.encode, deep))
  assert(json.getoption("nesting") == false)
  local text = json.encode(deep, { nesting = true })
  assert(text == ("%snull%s"):format(string.rep('{"n":', 32), string.rep("}", 32)))
  check(cycle, ("%snull%s"):format(string.rep('{"self":', 32), string.rep("}", 32)), { nesting = true })
  json.setoption("nesting", true)
  assert(json.getoption("nesting") == true)
  assert(json.encode(deep) == text)
  json.setoption("nesting", false)
  assert(fails(json.encode, cycle))
end


print("testing json options")

assert(errmsg(json.setoption, "indent_char", 10):find("(invalid indentation index)", 1, true))
assert(errmsg(json.setoption, "max_depth", 100000):find("(invalid encoder depth)", 1, true))
assert(errmsg(json.setoption, "decimal_count", 0):find("(invalid decimal count)", 1, true))
assert(json.getoption("decimal_count") == -1)
assert(json.getoption("indent_count") == 4)
json.setoption("indent_char", 1)
assert(json.getoption("indent_count") == 1)
assert(json.encode({ 1 }, { pretty = true }) == "[\n\t1\n]")
json.setoption("indent_char", 0)
assert(json.encode({ 1 }, { pretty = true, indent_char = 1 }) == "[\n\t1\n]")
assert(fails(json.encode, { 1 }, { [1] = true, pretty = false }))  -- option names are strings
assert(json.use_lpeg == nil and json.using_lpeg == nil)


print("testing json table types")

do
  local o = (json.decode("{}"))
  o[1] = 5
  assert(json.encode(o) == '{"1":5}')
  assert(json.encode((json.decode("[]"))) == "[]")
  assert(json.encode(json.array({})) == "[]" and json.encode(json.object({})) == "{}")
  assert(json.encode(json.array({ [1] = 1, [3] = 3 })) == "[1,null,3]")
  assert(json.encode(json.array({ [1e9 | 0] = 1 })) == '{"1000000000":1}')
  assert(json.isarray(json.array({})) and json.isobject(json.object({})))
  local retyped = json.array(json.decode("{}"))
  assert(json.isarray(retyped) and json.encode(retyped) == "[]")
  assert(json.isobject((json.decode("{}"))) and json.encode((json.decode("{}"))) == "{}")
  local own = setmetatable({}, {})
  assert(json.isarray(json.array(own)) and getmetatable(own).__jsontype == "array")
end


print("testing json.null")

do
  assert(json.null == msgpack.null and type(json.null) == "userdata")
  assert(json.encode(json.null) == "null" and json.encode({ json.null }) == "[null]")
  json.setoption("null", false)
  local withnull = json.decode("[1,null,2]")
  assert(withnull[2] == json.null)
  assert(json.encode(withnull) == "[1,null,2]")
  json.setoption("null", true)
  assert((json.decode("[1,null,2]"))[2] == nil)
end


print("testing json number round trips")

do  -- decoding is correctly rounded: any 17-digit float round-trips exactly
  math.randomseed(1234)
  for _ = 1, 5000 do
    local x = math.random() * 10.0 ^ math.random(-307, 307)
    local s = string.format("%.17g", x)
    assert(json.decode(s) == x, s)
  end
  assert(json.decode("9007199254740993.0") == 9007199254740992.0)
  assert(json.decode("1.7976931348623157e308") == 1.7976931348623157e308)
  assert(json.decode("4.9406564584124654e-324") == 4.9406564584124654e-324)
end

do  -- integers are written two digits at a time
  for _, v in ipairs({ 0, 1, -1, 9, 10, -10, 99, 100, 101, -100, 1000, 12345, 1234567890123, math.maxinteger, math.mininteger }) do
    local s = json.encode(v)
    assert(s == string.format("%d", v), s)
    local back = json.decode(s)
    assert(back == v and math.type(back) == "integer", s)
  end
  local keyed = json.decode(json.encode({ [100] = "a", [-5] = "b", [0] = "c", [math.mininteger] = "d" }))
  assert(keyed["100"] == "a" and keyed["-5"] == "b" and keyed["0"] == "c" and keyed[string.format("%d", math.mininteger)] == "d")
end



print("testing json array detection")

do
  assert(json.encode({ 1, 2, 3 }) == "[1,2,3]")
  assert(json.encode({ [1] = 1, [2] = 2 }) == "[1,2]")
  assert(json.encode({ [2] = 1 }) == "[null,1]")
  assert(json.encode({ [20] = 1 }) == '{"20":1}')
  local half, parts = { [2] = 1 }, { "null", "1" }
  for i = 3, 20 do
    if i >= 12 then half[i] = 1 end
    parts[i] = (i >= 12) and "1" or "null"
  end
  check(half, ("[%s]"):format(table.concat(parts, ",")))   -- 10 of 20 slots used
  half[12] = nil
  check(half, '{"2":1,"13":1,"14":1,"15":1,"16":1,"17":1,"18":1,"19":1,"20":1}', { sort_keys = true })
  check({ nil, nil, nil, nil, nil, nil, nil, nil, nil, 1 }, "[null,null,null,null,null,null,null,null,null,1]")
  check({ [11] = 1 }, '{"11":1}')
  assert(deepeq(json.decode(json.encode({ 1, x = 1 })), { ["1"] = 1, x = 1 }))
  assert(json.encode({ [0] = 1 }) == '{"0":1}')
  check({ 1, n = 1 }, '{"1":1,"n":1}', { sort_keys = true })
  assert(json.encode(json.array({ [20] = 1 })) == '{"20":1}')
  local obj = json.encode(json.object({ 1, 2 }))
  assert(obj:sub(1, 1) == "{" and deepeq(json.decode(obj), { ["1"] = 1, ["2"] = 2 }))
end


print("testing json errors and option names")

do
  local big = { string.rep("x", 100000), string.rep("y", 100000), print }
  assert(fails(json.encode, big))
  assert(json.encode({ 1, 2 }) == "[1,2]")
  assert(#json.encode({ string.rep("x", 100000) }) == 100004)
  local seen
  local function handler (reason)
    seen = reason
    return "nan"
  end
  assert(json.encode(vec3(0/0, 1, 2), { nan = false, exception = handler }) == '{"x":"nan","y":1.0,"z":2.0}')
  assert(seen == "error encoding number")
  assert(json.encode(vec2(1/0, 1), { nan = false, vectorarray = true, exception = handler }) == '["nan",1.0]')
  local ok, err = pcall(json.encode, vec3(0/0, 1, 2), { nan = false })
  assert(not ok and err:find("NaN or infinity", 1, true))
  ok, err = pcall(json.encode, { 0/0 }, { nan = false })
  assert(not ok and err:find("NaN or infinity", 1, true))
  assert(json.encode({ json.null, 1 }) == "[null,1]")
  assert(errmsg(json.encode, { 1 }, { [""] = true }) == "unknown json option ''")
  assert(json.encode({ 1 }, { pretty = false }) == "[1]")
  ok, err = pcall(json.array, 5)
  assert(not ok and err:find("optional table expected", 1, true))
end


print("testing json scalar encoding")

check(nil, "null")
check(true, "true")
check(false, "false")
check("", '""')
check("\b\f\n\r\t\"\\/", '"\\b\\f\\n\\r\\t\\"\\\\/"')
check("\1\31 \127\u{e9}", '"\\u0001\\u001F \127\u{e9}"')
check(1/0, "Infinity")
check(-1/0, "-Infinity")
assert(errmsg(json.encode, 1/0, { inf = false }) == "error encoding number: NaN or infinity")
assert(errmsg(json.encode, { -1/0 }, { nan = false }) == "error encoding number: NaN or infinity")
check(-1, "18446744073709551615", { unsigned = true })
check(math.mininteger, "9223372036854775808", { unsigned = true })
check(-1, "-1", { bit32 = true })
check(1 << 31, "-2147483648", { bit32 = true })
check((1 << 32) + 5, "5", { bit32 = true })
check(-1, "4294967295", { bit32 = true, unsigned = true })
check({ 1, -2 }, "[1,18446744073709551614]", { unsigned = true })

do
  local cases = {
    { 0.0, "0.0" }, { -0.0, "-0.0" }, { 1.0, "1.0" }, { -1.5, "-1.5" }, { 100.0, "100.0" },
    { 0.5, "0.5" }, { 0.1, "0.1" }, { 12.34, "12.34" }, { 123456.789, "123456.789" },
    { 1e20, "100000000000000000000.0" }, { 1.23e20, "123000000000000000000.0" },
    { 1e21, "1e21" }, { 1.5e21, "1.5e21" }, { -1.5e22, "-1.5e22" }, { 1e100, "1e100" },
    { 1.5e300, "1.5e300" }, { 1.7976931348623157e308, "1.7976931348623157e308" },
    { 1e-6, "0.000001" }, { 1.25e-6, "0.00000125" }, { 1e-7, "1e-7" }, { -1.5e-7, "-1.5e-7" },
    { 1.2345e-10, "1.2345e-10" }, { 1e-15, "1e-15" }, { 1.5e-15, "1.5e-15" }, { 1e-16, "1e-16" },
    { math.pi, "3.141592653589793" }, { 1/3, "0.3333333333333333" }, { 2/3, "0.6666666666666666" },
    { 0.1 + 0.2, "0.30000000000000004" }, { 1.0000000000000098, "1.0000000000000098" }, { 2^53, "9007199254740992.0" },
    { 5e-324, "5e-324" }, { 1e-300, "1e-300" },
  }
  for _, c in ipairs(cases) do
    check(c[1], c[2])
    local back = json.decode(c[2])
    assert(back == c[1] and math.type(back) == "float" and 1 / back == 1 / c[1], c[2])
  end
  local truncated = {
    { 0.123456789, 3, "0.123" }, { 123.456, 2, "123.45" }, { 123.001, 2, "123.0" },
    { 0.0001, 3, "0.0" }, { 0.00012, 4, "0.0001" }, { 1e-7, 5, "0.0" }, { 0.05, 1, "0.0" },
    { 1.5, 1, "1.5" }, { 2.5e-7, 1, "0.0" },
    { math.pi, 14, "3.14159265358979" }, { 2/3, 14, "0.66666666666666" }, { 1e-16, 14, "0.0" },
    { 0.1 + 0.2, 14, "0.3" }, { 1.0000000000000098, 14, "1.0" }, { 1/3, -1, "0.3333333333333333" },
    { math.pi, 324, "3.141592653589793" }, { 1/3, 324, "0.3333333333333333" },
    { 5e-324, 324, "5e-324" }, { -5e-324, 324, "-5e-324" }, { 2.2250738585072014e-308, 324, "2.2250738585072014e-308" },
    { 1e-300, 324, "1e-300" }, { 1.2345678901234567e-100, 324, "1.2345678901234567e-100" },
  }
  for _, c in ipairs(truncated) do check(c[1], c[3], { decimal_count = c[2] }) end
  json.setoption("decimal_count", 3)
  assert(json.getoption("decimal_count") == 3)
  check(0.123456789, "0.123")
  json.setoption("decimal_count", -1)
  check(0.123456789, "0.123456789")
  assert(json.getoption("decimal_count") == -1)
  assert(errmsg(json.setoption, "decimal_count", -2):find("invalid decimal count", 1, true))
  assert(errmsg(json.setoption, "decimal_count", 325):find("invalid decimal count", 1, true))

  check(1.0000000000000098, "1.00000000000001", { lua_round_float = true })
  check(0.1 + 0.2, "0.3", { lua_round_float = true })
  check(-1e300, "-1e300", { lua_round_float = true })
  check({ [1.0000000000000098] = 1 }, '{"1.0000000000000098":1}', { lua_round_float = true })
  check({ [1e-20] = 1, [1e-21] = 2 }, '{"1e-21":2,"1e-20":1}', { sort_keys = true })
  check({ [0.1234567890123456] = 1, [0.1234567890123457] = 2 }, '{"0.1234567890123456":1,"0.1234567890123457":2}', { sort_keys = true })

  local lf = { lua_format_float = true }
  check(0.1, "0.1", lf)
  check(2.0, "2.0", lf)
  check(-0.0, "-0.0", lf)
  check(1e100, "1e+100", lf)
  check(1/3, "0.33333333333333", lf)
  check(-2.5e-10, "-2.5e-10", lf)
  check(1/0, "Infinity", lf)
  check({ [1.5] = 1 }, '{"1.5":1}', lf)
  check({ [1e100] = 1 }, '{"1e+100":1}', lf)
  check({ [0.25] = 1, [-2.5] = 2 }, '{"-2.5":2,"0.25":1}', { lua_format_float = true, sort_keys = true })
  check({ [0.25] = 1 }, '{"0.25":1}')
  check({ [1/0] = 1 }, '{"Infinity":1}')
  check({ [-1/0] = 1 }, '{"-Infinity":1}')

  -- every finite double survives an encode at full precision
  math.randomseed(42)
  local function bits (b) return (string.unpack("<d", string.pack("<i8", b))) end
  for i = 1, 3000 do
    local x = bits(math.random(0, math.maxinteger) | ((i & 1) << 63))
    if x == x and x ~= 1/0 and x ~= -1/0 then
      local s = json.encode(x, { decimal_count = 324 })
      assert(tonumber(s) == x and json.decode(s) == x, s)
      assert(s:match("^%-?%d+%.%d+$") or s:match("^%-?%d+%.?%d*e%-?%d+$"), s)
      assert(#s:gsub("e.*", ""):gsub("[-.]", ""):gsub("^0+", ""):gsub("0+$", "") <= 17, s)
    end
  end
end

do
  check(vec4(1, 2, 3, 4), '{"x":1.0,"y":2.0,"z":3.0,"w":4.0}')
  check(vec4(1, 2, 3, 4), "[1.0,2.0,3.0,4.0]", { vectorarray = true })
  check(vec3(0.5, -0.25, 0), '{"x":0.5,"y":-0.25,"z":0.0}')
  local q = quat(1, 2, 3, 4)
  assert(q.w == 1 and q.x == 2 and q.y == 3 and q.z == 4)
  check(q, '{"x":2.0,"y":3.0,"z":4.0,"w":1.0}')
  check(q, "[2.0,3.0,4.0,1.0]", { vectorarray = true })
  check({ vec2(1, -1) }, '[{"x":1.0,"y":-1.0}]')
  assert(errmsg(json.encode, vec2(1, 0/0), { nan = false, exception = function () return nil, "bad component" end }) == "bad component")
  assert(errmsg(json.encode, vec2(1/0, 0), { nan = false, exception = function () return nil end }) == "error encoding number: NaN or infinity")
end


print("testing json exception handler")

do
  local seen = {}
  local function handler (reason, value)
    seen[#seen + 1] = reason
    return type(value) == "function" and "fn" or nil, ("rejected %s"):format(type(value))
  end
  check({ print, 1 }, '["fn",1]', { exception = handler })
  assert(seen[1] == "unsupported type")
  assert(errmsg(json.encode, { coroutine.create(print) }, { exception = handler }) == "rejected thread")
  assert(errmsg(json.encode, { 0/0 }, { nan = false, exception = handler }) == "rejected number")
  assert(errmsg(json.encode, { print }, { exception = function () return nil end }) == "type 'function' is not supported by JSON")
  check({ print }, '[{"f":true}]', { exception = function () return { f = true } end })
  assert(errmsg(json.encode, { print }, { exception = 5 }) == "type 'function' is not supported by JSON")
  local calls = 0
  local function echo (_, v)
    calls = calls + 1
    return v
  end
  assert(errmsg(json.encode, { print }, { exception = echo }) == "type 'function' is not supported by JSON")
  assert(calls == 200)

  local cyc = {}
  cyc[1] = cyc
  local got
  check(cyc, '[[["cycle"]]]', { max_depth = 3, exception = function (r, v) got = v; return r == "reference cycle" and "cycle" end })
  assert(got == cyc)
  assert(errmsg(json.encode, cyc, { exception = function () return nil, "stop" end }) == "stop")
  assert(errmsg(json.encode, cyc, { max_depth = 3 }) == "maximum table nesting depth exceeded")
  check(cyc, "[[null]]", { max_depth = 2, nesting = true })
  check({ { {} } }, "[[[]]]", { max_depth = 3 })
  assert(errmsg(json.encode, { { { {} } } }, { max_depth = 3 }) == "maximum table nesting depth exceeded")
end


print("testing json metafields")

do
  local raw = setmetatable({}, { __tojson = function (t) return ('{"raw":%s}'):format(#t) end })
  raw[1] = 0
  check({ raw, raw }, '[{"raw":1},{"raw":1}]')
  check({ k = raw }, '{"k":{"raw":1}}')
  assert(errmsg(json.encode, setmetatable({}, { __tojson = 5 })) == "Invalid __tojson function")
  assert(errmsg(json.encode, setmetatable({}, { __tojson = function () return 5 end })) == "Invalid __tojson result")

  local mt = getmetatable(io.stdout)
  local oldtojson = mt.__tojson
  mt.__tojson = nil
  assert(errmsg(json.encode, io.stdout) == "type 'userdata' is not supported by JSON")
  mt.__tojson = function (f) return f == io.stdout and '"stdout"' or '"?"' end
  check({ io.stdout }, '["stdout"]')
  mt.__tojson = oldtojson
  assert(errmsg(json.encode, coroutine.create(print)) == "type 'thread' is not supported by JSON")
  if T then
    check(T.pushuserdata(0), "null")
    assert(errmsg(json.encode, T.pushuserdata(1)) == "type 'userdata' is not supported by JSON")
  end

  local obj = setmetatable({ b = 1, a = 2, c = 3 }, { __jsonorder = { "c", "b", "a" } })
  check(obj, '{"c":3,"b":1,"a":2}')
  getmetatable(obj).__jsonorder = function (t) assert(t == obj) return { "a", "c", "b" } end
  check(obj, '{"a":2,"c":3,"b":1}')
  check(setmetatable({ a = 1, b = 2 }, { __jsonorder = { "zz", "b" } }), '{"b":2,"a":1}')
  check(setmetatable({ [5] = "five", [2.5] = "f", x = 1 }, { __jsonorder = { 2.5, true, 5, "x" } }), '{"2.5":"f","5":"five","x":1}')
  check(setmetatable({ 1, 2 }, { __jsonorder = { 2, 1 } }), "[1,2]")
  assert(errmsg(json.encode, setmetatable({ a = 1 }, { __jsonorder = 5 })) == "Invalid __jsonorder result")
  assert(errmsg(json.encode, setmetatable({ a = 1 }, { __jsonorder = function () end })) == "Invalid __jsonorder result")

  check(setmetatable({ a = 1 }, { __jsontype = "array" }), '{"a":1}')
  check(setmetatable({ 1, 2 }, { __jsontype = "object" }), '{"1":1,"2":2}')
  check(setmetatable({}, { __jsontype = "object" }), "{}")
  check(setmetatable({}, { __jsontype = 5 }), "[]")
  assert(json.isobject(setmetatable({}, { __jsontype = "object" })) and not json.isarray(setmetatable({}, { __jsontype = 5 })))
  assert(not json.isarray(5) and not json.isobject("x") and not json.isobject({}))
end


print("testing json keys and tables")

do
  check({ [10] = 1, [2] = 2, [-1] = 3, [0.5] = 4, b = 5, a = 6, B = 7, ab = 8, [""] = 9 },
    '{"-1":3,"0.5":4,"2":2,"10":1,"":9,"B":7,"a":6,"ab":8,"b":5}', { sort_keys = true })
  check({ a = 1 }, '{"a":1}', { sort_keys = true })
  check({ [true] = 1, a = 2 }, '{"a":2}', { sort_keys = true })
  check({ [true] = 1, a = 2 }, '{"a":2}')
  check({ [{}] = 1 }, "{}")
  check({ [-3] = "x" }, '{"-3":"x"}')
  check({ [1.5] = "x" }, '{"1.5":"x"}')
  local many, keys = {}, {}
  for i = 40, 1, -1 do
    local k = string.format("k%02d", (i * 7) % 41)
    many[k] = i
    keys[#keys + 1] = k
  end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = string.format('"%s":%d', k, many[k]) end
  check(many, ("{%s}"):format(table.concat(parts, ",")), { sort_keys = true })

  check({ [2] = "x", a = 1, [1.5] = 3 }, '{"2":"x","1.5":3,"a":1}', { keyorder = { 2, 1.5, true, "a" } })
  check({ a = 1 }, '{"a":1}', { keyorder = { "zz", "a" } })
  check({ b = { d = 1, c = 2 }, a = 0 }, '{"b":{"c":2,"d":1},"a":0}', { keyorder = { "c", "b", "d", "a" } })
  check({ d = 1, c = 2, b = 3, a = 4 }, '{"c":2,"a":4,"b":3,"d":1}', { keyorder = { "c" }, sort_keys = true })
  check({ a = 1 }, '{"a":1}', { keyorder = "a" })

  check({}, "[]")
  check({}, "{}", { empty_table_as_array = false })
  check(json.array(), "[]", { empty_table_as_array = false })
  check({ [2] = 1 }, '{"2":1}', { with_hole = false })
  check({ 1, 2 }, "[1,2]", { with_hole = false })
  check(json.array({ [2] = 1 }), "[null,1]", { with_hole = false })
  check({ [12] = 1 }, '{"12":1}')
  check({ [1] = 1, [12] = 2 }, '{"1":1,"12":2}', { sort_keys = true })
  json.setoption("with_hole", false)
  assert(json.getoption("with_hole") == false)
  check({ [2] = 1 }, '{"2":1}')
  json.setoption("with_hole", true)
  check({ [2] = 1 }, "[null,1]")

  assert(getmetatable(json.array()) == getmetatable(json.array()))
  assert(json.isobject(json.object()) and next(json.object()) == nil)
  local retyped = json.object(json.array({ 1 }))
  assert(json.isobject(retyped) and json.encode(retyped) == '{"1":1}')
  local own = setmetatable({ 1 }, { __index = {} })
  assert(json.object(own) == own and json.isobject(own) and getmetatable(own).__jsontype == "object")
end


print("testing json pretty printing")

do
  local p = { pretty = true }
  check({ 1, { 2, 3 }, {} }, "[\n    1,\n    [\n        2,\n        3\n    ],\n    []\n]", p)
  check({ a = { b = 1 }, c = {}, d = json.object() }, '{\n    "a": {\n        "b": 1\n    },\n    "c": [],\n    "d": {}\n}', { pretty = true, sort_keys = true })
  check({ a = { b = 1 } }, '{\n\t"a": {\n\t\t"b": 1\n\t}\n}', { pretty = true, indent_char = 1 })
  check({ 1 }, "[\n  1\n]", { pretty = true, indent_count = 2 })
  check({ 1 }, "[\n1\n]", { indent = true, indent_count = 0 })
  check({ 1 }, "[\n\n1\n]", { pretty = true, indent_char = 2 })
  check({ 1 }, "[\n\r1\n]", { pretty = true, indent_char = 3 })
  check({ 1 }, "[\n\r\r1\n]", { pretty = true, indent_char = 3, level = 2 })
  check(5, "5", p)
  local sl = { pretty = true, single_line = true }
  check({ 1, { 2, 3 }, {} }, "[1, [2, 3], []]", sl)
  check({ a = { 1, 2 } }, '{\n    "a": [1, 2]\n}', sl)
  check({ { a = 1 } }, '[{\n        "a": 1\n    }]', sl)
  check({ 1, 2 }, "[1,2]", { single_line = true })

  json.setoption("pretty", true)
  json.setoption("single_line", true)
  assert(json.getoption("indent") and json.getoption("single_line"))
  check({ 1, 2 }, "[1, 2]")
  json.setoption("single_line", false)
  check({ 1 }, "[\n    1\n]")
  check({ 1 }, "[1]", { pretty = false })
  json.setoption("pretty", false)
  check({ 1 }, "[1]")

  json.setoption("indent_char", 2)
  assert(json.getoption("indent_char") == 2)
  json.setoption("indent_char", 0)
  json.setoption("indent_count", 2)
  assert(json.getoption("indent_count") == 2 and json.getoption("level") == 2)
  check({ 1 }, "[\n  1\n]", p)
  json.setoption("level", 4)
  check({ 1 }, "[\n    1\n]", p)
  json.setoption("level", -1)
end


print("testing json option errors")

do
  assert(errmsg(json.encode, 1, { max_depth = 0 }) == "invalid encoder depth")
  assert(errmsg(json.encode, 1, { max_depth = 201 }) == "invalid encoder depth")
  check({ 1 }, "[1]", { max_depth = 200 })
  assert(errmsg(json.encode, 1, { decimal_count = 0 }) == "invalid decimal count")
  assert(errmsg(json.encode, 1, { decimal_count = -2 }) == "invalid decimal count")
  assert(errmsg(json.encode, 1, { decimal_count = 325 }) == "invalid decimal count")
  assert(errmsg(json.encode, 1, { indent_char = 4 }) == "invalid indentation index")
  assert(errmsg(json.encode, 1, { indent_char = -1 }) == "invalid indentation index")
  assert(errmsg(json.encode, 1, { indent_count = 256 }) == "invalid indentation amount")
  assert(errmsg(json.encode, 1, { level = -2 }) == "invalid indentation amount")
  assert(json.encode({ a = { 1 } }, { pretty = true, indent_count = -1 }) == json.encode({ a = { 1 } }, { pretty = true }))
  assert(errmsg(json.encode, 1, { indent_char = "x" }):find("json option 'indent_char' expects an integer", 1, true))
  assert(errmsg(json.encode, 1, { indent_count = true }):find("json option 'indent_count' expects an integer", 1, true))
  assert(errmsg(json.encode, 1, { decimal_count = 2.5 }):find("json option 'decimal_count' expects an integer", 1, true))
  assert(errmsg(json.encode, 1, { max_depth = {} }):find("json option 'max_depth' expects an integer", 1, true))
  check({ 1 }, ("[\n%s1\n]"):format(string.rep(" ", 255)), { pretty = true, indent_count = 255 })
  assert(errmsg(json.encode, 1, 5) == "Argument 2: table or nothing expected")
  check(1, "1", nil)
  assert(errmsg(json.encode, 1, { bogus = true }) == "unknown json option 'bogus'")
  assert(errmsg(json.encode, 1, { [1] = true }) == "json option names are strings")
  assert(errmsg(json.setoption, "max_depth", 0):find("(invalid encoder depth)", 1, true))
  assert(errmsg(json.setoption, "indent_char", 4):find("(invalid indentation index)", 1, true))
  assert(errmsg(json.setoption, "indent_count", 256):find("(invalid indentation amount)", 1, true))
  assert(errmsg(json.setoption, "decode_max_depth", 0):find("(invalid decoder depth)", 1, true))
  assert(errmsg(json.setoption, "pretty", 1):find("boolean expected", 1, true))
  assert(errmsg(json.setoption, "bogus", true):find("invalid option 'bogus'", 1, true))
  assert(errmsg(json.setoption, "decoder_preset", "bogus"):find("invalid option 'bogus'", 1, true))
  assert(errmsg(json.setoption, "keyorder", {}) == "json option 'keyorder' only applies to json.encode")
  assert(errmsg(json.getoption, "exception") == "json option 'exception' only applies to json.encode")

  local defaults = { pretty = false, indent = false, sort_keys = false, null = true, nesting = false,
    unsigned = false, nan = true, inf = true, bit32 = false, lua_format_float = false, lua_round_float = false,
    vectorarray = false, single_line = false, empty_table_as_array = true, with_hole = true,
    decoder_preset = "default", max_depth = 32, indent_char = 0, indent_count = 4, level = 4,
    decimal_count = -1, decode_max_depth = 1000 }
  for k, v in pairs(defaults) do assert(json.getoption(k) == v, k) end
  json.setoption("nan", false)
  assert(json.getoption("inf") == false)
  json.setoption("inf", true)
  assert(json.getoption("nan") == true)
end


print("testing json decoding of values")

do
  local function dec (s, expected, pos)
    local v, p = json.decode(s)
    assert(deepeq(v, expected) and p == (pos or #s + 1), s)
  end
  dec("true", true)
  dec("false", false)
  dec("null", nil)
  dec('""', "")
  dec(" \t\r\n[ 1 , { \"a\" : true } ] \n", { 1, { a = true } })
  dec("[1,]", { 1 })
  dec('{"a":1,}', { a = 1 })
  dec('[[],{},[[]]]', { {}, {}, { {} } })
  dec('"\\/\\b\\f\\n\\r\\t\\"\\\\"', "/\b\f\n\r\t\"\\")
  dec('"\\u0041\\u00e9\\u00E9\\u20AC\\uFFFF\\uD800\\uDC00\\udbff\\udfff"', "A\u{e9}\u{e9}\u{20ac}\u{ffff}\u{10000}\u{10ffff}")
  dec('"\\u007F\\u0080\\u07FF\\u0800"', "\u{7f}\u{80}\u{7ff}\u{800}")
  dec('{"a\\nb":1}', { ["a\nb"] = 1 })
  dec(('"%s"'):format(string.rep("a\\n", 300)), string.rep("a\n", 300))
  dec(('"%s\\t"'):format(string.rep("x", 300)), ("%s\t"):format(string.rep("x", 300)))
  dec('"\u{e9}\u{1f600}"', "\u{e9}\u{1f600}")

  local ints = { "0", "-1", "2147483647", "2147483648", "-2147483648", "-2147483649", "4294967295",
    "4294967296", "-4294967296", "9223372036854775807", "-9223372036854775808", "1234567890123456789" }
  for _, s in ipairs(ints) do
    local v = json.decode(s)
    assert(math.type(v) == "integer" and v == math.tointeger(s), s)
  end
  assert(json.decode("9223372036854775807") == math.maxinteger and json.decode("-9223372036854775808") == math.mininteger)
  local floats = { "9223372036854775808", "-9223372036854775809", "18446744073709551615", "18446744073709551616",
    "-18446744073709551616", "123456789012345678901234567890", "1E2", "1e+2", "1E-2", "0.1e1", "-0.5",
    "1e30", "1e-30", "123.456e-5", "9007199254740993.5", "4503599627370497.5", "-0.0" }
  for _, s in ipairs(floats) do
    local v = json.decode(s)
    assert(math.type(v) == "float" and v == tonumber(("%s%s"):format(s, s:find("[.eE]") and "" or ".0")), s)
  end
  assert(1 / json.decode("-0.0") == -1/0)
  assert(math.type(json.decode("-0")) == "float" and 1 / json.decode("-0") == -1/0)
  assert(math.type(json.decode("0")) == "integer" and json.decode("[-0]")[1] == 0 and 1 / json.decode("[-0]")[1] == -1/0)
  local nan = json.decode("NaN")
  assert(nan ~= nan and json.decode("-NaN") ~= json.decode("-NaN"))
  assert(json.decode("Infinity") == 1/0 and json.decode("-Infinity") == -1/0)
  assert(json.decode("Inf") == 1/0 and json.decode("-Inf") == -1/0)
  local arr = json.decode("[NaN,Infinity,-Inf]")
  assert(arr[1] ~= arr[1] and arr[2] == 1/0 and arr[3] == -1/0)
  assert(json.decode("0.0e-30") == 0 and 1 / json.decode("-0.0e-30") == -1/0)
  assert(json.decode("1e-400") == 0 and json.decode("1e-325") == 0)
  assert(json.decode("1.5e-99999999999999999999") == 0 and json.decode("0e99999999999999999999") == 0)
  assert(json.decode(("0.%s"):format(string.rep("3", 800))) == 1/3)
  assert(json.decode(("%se-100"):format(string.rep("9", 400))) == tonumber(("%se-100"):format(string.rep("9", 400))))
end

do
  local v, p = json.decode("[1,null,2]", 1, "N")
  assert(deepeq(v, { 1, "N", 2 }) and p == 11)
  assert(deepeq(json.decode('{"a":null}', 1, false), { a = false }))
  assert(json.decode("null", 1, 0) == 0)
  assert(json.decode("null", 1, json.null) == json.null)
  assert(deepeq(json.decode("[null,1]", 1, nil), { [2] = 1 }))
  local OM, AM = {}, {}
  v = json.decode('{"a":[1,{"b":[]}]}', 1, nil, OM, AM)
  assert(getmetatable(v) == OM and getmetatable(v.a) == AM and getmetatable(v.a[2]) == OM and getmetatable(v.a[2].b) == AM)
  v = json.decode('{"a":[]}', 1, nil, 5, false)
  assert(json.isobject(v) and json.isarray(v.a))
  v, p = json.decode("[1] [2]", 4)
  assert(deepeq(v, { 2 }) and p == 8)
  v, p = json.decode("xx 7 ", 3)
  assert(v == 7 and p == 6)
  assert(errmsg(json.decode, "[1]", 0) == "invalid position")
  assert(errmsg(json.decode, "[1]", 4) == "invalid position")
  assert(errmsg(json.decode, "[1]", -1):find("(invalid integer argument)", 1, true))
  assert(errmsg(json.decode, "[1]", 1.5):find("(integer expected)", 1, true))
  local nv, off, msg = json.decode(nil)
  assert(nv == nil and off == 1 and msg == "The document is empty. (1)")
  assert(json.decode(42) == 42)
end


print("testing json decoding errors")

do
  local function derr (s, off, msg, pos)
    local v, o, m = json.decode(s, pos)
    assert(v == nil and o == off and m == ("%s (%s)"):format(msg, off), s)
  end
  local empty, root = "The document is empty.", "The document root must not be followed by other values."
  local invalid, noname = "Invalid value.", "Missing a name for object member."
  derr("", 1, empty)
  derr("  ", 3, empty)
  derr("]", 1, empty)
  derr("1 2", 3, root)
  derr("[1]x", 4, root)
  derr("00", 2, root)
  derr("-01", 3, root)
  derr("NaNx", 4, root)
  derr("Infinityx", 9, root)
  derr("{1:2}", 2, noname)
  derr("{", 2, noname)
  derr('{"a":1,,}', 8, noname)
  derr('{"a" 1}', 6, "Missing a colon after a name of object member.")
  derr('{"a"', 5, "Missing a colon after a name of object member.")
  derr('{"a":1 "b"}', 8, "Missing a comma or '}' after an object member.")
  derr("[1 2]", 4, "Missing a comma or ']' after an array element.")
  derr("[1,,]", 4, invalid)
  derr("[,]", 2, invalid)
  derr("[", 2, invalid)
  derr('{"a":', 6, invalid)
  derr("nul", 4, invalid)
  derr("tru", 4, invalid)
  derr("fals", 5, invalid)
  derr("[trUe]", 4, invalid)
  derr("x", 1, invalid)
  derr("-", 2, invalid)
  derr("-x", 2, invalid)
  derr("Infinit", 8, invalid)
  derr("Na", 3, invalid)
  derr("In", 3, invalid)
  derr("/*c*/1", 1, invalid)
  derr('"\\uZZ00"', 2, "Incorrect hex digit after \\u escape in string.")
  derr('["\\u12"]', 3, "Incorrect hex digit after \\u escape in string.")
  derr('"\\uD800\\uDC0g"', 2, "Incorrect hex digit after \\u escape in string.")
  derr('"\\uD800"', 2, "The surrogate pair in string is invalid.")
  derr('"\\uD800\\u0041"', 2, "The surrogate pair in string is invalid.")
  derr('"\\uD800\\uDBFF"', 2, "The surrogate pair in string is invalid.")
  derr('"\\uDBFF\\uE000"', 2, "The surrogate pair in string is invalid.")
  derr('"\\uDFFF"', 2, "The surrogate pair in string is invalid.")
  derr('"\\uD800x"', 2, "The surrogate pair in string is invalid.")
  derr('"ab\\uDC00"', 4, "The surrogate pair in string is invalid.")
  derr('"\\q"', 2, "Invalid escape character in string.")
  derr('"\\', 2, "Invalid escape character in string.")
  derr('"abc', 5, "Missing a closing quotation mark in string.")
  derr('"a\\n', 5, "Missing a closing quotation mark in string.")
  derr('"a\1b"', 3, "Invalid encoding in string.")
  derr('"a\\nb\31"', 6, "Invalid encoding in string.")
  derr("1.", 3, "Miss fraction part in number.")
  derr("1.e5", 3, "Miss fraction part in number.")
  derr("1e", 3, "Miss exponent in number.")
  derr("1e+", 4, "Miss exponent in number.")
  derr("[1E-x]", 5, "Miss exponent in number.")
  derr("1e400", 1, "Number too big to be stored in double.")
  derr("[-1e400]", 2, "Number too big to be stored in double.")
  derr("10e308", 1, "Number too big to be stored in double.")
  derr("1.7976931348623159e308", 1, "Number too big to be stored in double.")
  derr("xx[1,", 6, invalid, 3)
  derr("[1] ]", 5, root, 1)
end


print("testing json comments")

do
  assert(json.getoption("decoder_preset") == "default")
  json.setoption("decoder_preset", "extended")
  assert(json.getoption("decoder_preset") == "extended")
  local function dec (s, expected)
    local v, p = json.decode(s)
    assert(deepeq(v, expected) and p == #s + 1, s)
  end
  dec("/*c*/1", 1)
  dec("// c\n1", 1)
  dec("1 // trailing", 1)
  dec("1 /* * */", 1)
  dec("1 /**/", 1)
  dec("[1, /* x ** y */ 2 // tail\n, 3]", { 1, 2, 3 })
  dec('/* a */ /* b */ { /*k*/ "a" /*c*/ : /*v*/ 1 /*e*/ }', { a = 1 })
  dec("[1 //\n]", { 1 })
  local function derr (s, off, msg)
    local v, o, m = json.decode(s)
    assert(v == nil and o == off and m == ("%s (%s)"):format(msg, off), s)
  end
  derr("1 /* unterminated", 18, "Unspecific syntax error.")
  derr("1 /x", 4, "Unspecific syntax error.")
  derr("/", 2, "Unspecific syntax error.")
  derr("//only", 7, "The document is empty.")
  derr("/* only */", 11, "The document is empty.")
  json.setoption("decoder_preset", "default")
  derr("1 // c", 3, "The document root must not be followed by other values.")
end


print("testing json number parsing against tonumber")

do
  math.randomseed(7)
  local function digits (n)
    local t = {}
    for i = 1, n do t[i] = string.char(48 + math.random(0, 9)) end
    return table.concat(t)
  end
  for i = 1, 4000 do
    local n = (i % 4 == 0) and math.random(18, 60) or math.random(1, 20)
    local d = digits(n):gsub("^0+(%d)", "%1")
    local split = math.random(1, #d)
    local s = (i % 3 == 0) and d or ("%s.%s0"):format(d:sub(1, split), d:sub(split + 1))
    s = ("%se%s"):format(s, math.random(-340, 300))
    if i % 5 == 0 then s = ("-%s"):format(s) end
    local ref = tonumber(s)
    if math.abs(ref) <= 1.7976931348623157e308 then
      local v = json.decode(s)
      assert(v == ref and (v ~= 0 or 1 / v == 1 / ref), s)
    end
  end

  -- exact halfway points between neighbouring doubles and their immediate neighbours
  local function fixadd (a, b)
    local ia, fa = a:match("^(%d+)%.(%d+)$")
    local ib, fb = b:match("^(%d+)%.(%d+)$")
    local x, y = ("%s%s"):format(ia, fa), ("%s%s"):format(ib, fb)
    local w = math.max(#x, #y)
    x, y = ("%s%s"):format(string.rep("0", w - #x), x), ("%s%s"):format(string.rep("0", w - #y), y)
    local out, carry = {}, 0
    for k = w, 1, -1 do
      local s = x:byte(k) + y:byte(k) - 96 + carry
      out[k], carry = s % 10, s >= 10 and 1 or 0
    end
    local r = ("%s%s"):format(carry > 0 and "1" or "", table.concat(out))
    return ("%s.%s"):format(r:sub(1, #r - #fa), r:sub(#r - #fa + 1))
  end
  local function nextup (x, k)
    return (string.unpack("<d", string.pack("<i8", string.unpack("<i8", string.pack("<d", x)) + k)))
  end
  for i = 1, 300 do
    local x = (math.random() + 1) * 2.0 ^ math.random(-40, 300)
    if i % 10 == 0 then x = 2.0 ^ math.random(-40, 300) end
    local half = (nextup(x, 1) - x) / 2
    local fx = string.format("%.99f", x)
    for _, h in ipairs({ half, nextup(half, -1), nextup(half, 1) }) do
      local s = fixadd(fx, string.format("%.99f", h)):gsub("0+$", ""):gsub("%.$", "")
      assert(json.decode(s) == tonumber(s), s)
      assert(json.decode(("%se0"):format(s)) == tonumber(("%se0"):format(s)), s)
    end
  end
end


print("testing json stack use, key order and limits")

do
  -- nested objects, __jsonorder and __tojson reserve the stack they use
  local deepobj = ("%s1%s"):format(string.rep('{"a":', 50), string.rep("}", 50))
  local v = json.decode(deepobj)
  for _ = 1, 50 do v = v.a end
  assert(v == 1)
  local t = 1
  for _ = 1, 20 do t = setmetatable({ a = t }, { __jsonorder = { "a" } }) end
  assert(json.encode(t) == ("%s1%s"):format(string.rep('{"a":', 20), string.rep("}", 20)))
  local u = setmetatable({}, { __tojson = function () return "7" end })
  for _ = 1, 20 do u = { a = u } end
  assert(json.encode(u) == ("%s7%s"):format(string.rep('{"a":', 20), string.rep("}", 20)))

  -- keyorder: each key once, and an integral float is the integer key
  assert(json.encode({ a = 1, b = 2 }, { keyorder = { "a", "a" } }) == '{"a":1,"b":2}')
  assert(json.encode(setmetatable({ a = 1, b = 2 }, { __jsonorder = { "b", "b", "a" } })) == '{"b":2,"a":1}')
  assert(json.encode({ [1] = 5, a = 1 }, { keyorder = { 1.0, "a" } }) == '{"1":5,"a":1}')

  -- an infinite key is an error without 'nan', as an infinite value is
  local ok, err = pcall(json.encode, { [1/0] = 1, a = 2 }, { nan = false })
  assert(not ok and err:find("error encoding key: NaN or infinity", 1, true))
  assert(json.encode({ [1/0] = 1 }) == '{"Infinity":1}')

  -- __jsonorder sorts the keys it doesn't list when sort_keys is on
  local o = setmetatable({ z = 1, y = 2, x = 3, w = 4 }, { __jsonorder = { "y" } })
  assert(json.encode(o, { sort_keys = true }) == '{"y":2,"w":4,"x":3,"z":1}')

  -- a replacement from 'exception' sits at the depth of what it replaces
  assert(json.encode({ print }, { max_depth = 2, exception = function () return {} end }) == "[[]]")

  -- indent_count -1 brings back the automatic amount
  json.setoption("indent_count", 2)
  json.setoption("indent_count", -1)
  json.setoption("indent_char", 1)
  assert(json.getoption("indent_count") == 1)
  json.setoption("indent_char", 0)
  assert(json.getoption("indent_count") == 4)
  assert(fails(json.setoption, "indent_count", -2))

  -- running out of Lua stack raises, and leaves the thread usable
  local deep = ("%s1%s"):format(string.rep('{"a":', 3000), string.rep("}", 3000))
  local count, target, res, msg = 0, math.huge, nil, nil
  local function rec (n)
    count = count + 1
    if n == target then res, msg = pcall(json.decode, deep) else rec(n + 1) end
  end
  pcall(rec, 0)
  json.setoption("decode_max_depth", 5000)
  target = count - 600
  rec(0)
  json.setoption("decode_max_depth", 1000)
  assert(not res and msg:find("too deeply nested for the Lua stack", 1, true), msg)
  assert(json.decode("[1]")[1] == 1 and json.decode(nest(100)) ~= nil)
end


print("testing json memory errors")

if T then
  local function nomem (f, ...)
    collectgarbage()
    collectgarbage("stop")
    T.totalmem(T.totalmem() + 20000)
    local ok, err = pcall(f, ...)
    T.totalmem(0)
    collectgarbage("restart")
    assert(not ok and err:find("not enough memory", 1, true), err)
  end
  nomem(json.encode, { string.rep("x", 100000) })
  nomem(json.decode, ("[%s{}]"):format(string.rep('{"a":1},', 5000)))
  nomem(json.decode, ('"%s"'):format(string.rep("\\n", 50000)))
  assert(json.encode({ 1 }) == "[1]" and #json.decode(nest(300)) == 1)
end

print("OK")
