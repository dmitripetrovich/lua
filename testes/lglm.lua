-- $Id: testes/lglm.lua $
-- See Copyright Notice in file all.lua

print("testing vectors, quaternions and matrices")

local debug = require "debug"

local COMPAT = rawget(_G, "vector3") ~= nil

local function check (msg, f, ...)
  local ok, err = pcall(f, ...)
  assert(not ok, "operation did not fail")
  assert(string.find(err, msg, 1, true), err)
end

local function approx (a, b)
  return all(glm.approx(a, b, 1e-5))
end

local function same (a, b)  -- the same matrix object ('==' compares values)
  return string.format("%p", a) == string.format("%p", b)
end

-- plain-Lua references: values flatten to number lists (quats as w, x, y, z;
-- matrices column by column), matrices are tables of columns
local function ismat (x)  -- "matrix" or "matNxN"
  return type(x):sub(1, 3) == "mat"
end

local function flat (x, out)
  out = out or {}
  if math.type(x) then out[#out + 1] = x
  elseif type(x) == "table" then
    for i = 1, #x do flat(x[i], out) end
  elseif type(x) == "quat" then
    for _, c in ipairs({table.unpack(x)}) do out[#out + 1] = c end
  elseif ismat(x) then
    for j = 1, #x do flat(x[j], out) end
  else
    for i = 1, rawlen(x) do out[#out + 1] = x[i] end
  end
  return out
end

local function close (a, b, eps)
  eps = eps or 1e-5
  local fa, fb = flat(a), flat(b)
  if #fa ~= #fb then return false end
  for i = 1, #fa do
    local x, y = fa[i], fb[i]
    if not (x == y or math.abs(x - y) <= eps * math.max(1, math.abs(y))) then
      return false
    end
  end
  return true
end

local function cols (m)
  local t = {}
  for j = 1, #m do t[j] = flat(m[j]) end
  return t
end

local function mmul (a, b)
  local n, r = #a, {}
  for j = 1, n do
    r[j] = {}
    for i = 1, n do
      local s = 0
      for k = 1, n do s = s + a[k][i] * b[j][k] end
      r[j][i] = s
    end
  end
  return r
end

local function mvmul (a, v)  -- a * v
  local r = {}
  for i = 1, #a do
    local s = 0
    for k = 1, #a do s = s + a[k][i] * v[k] end
    r[i] = s
  end
  return r
end

local function vmmul (v, a)  -- v * a
  local r = {}
  for j = 1, #a do
    local s = 0
    for k = 1, #a do s = s + v[k] * a[j][k] end
    r[j] = s
  end
  return r
end

local function mtrans (a)
  local r = {}
  for j = 1, #a do
    r[j] = {}
    for i = 1, #a do r[j][i] = a[i][j] end
  end
  return r
end

local function minv (a)  -- Gauss-Jordan
  local n, w = #a, {}
  for i = 1, n do
    w[i] = {}
    for j = 1, n do w[i][j] = a[j][i]; w[i][n + j] = (i == j) and 1 or 0 end
  end
  for c = 1, n do
    local p = c
    for r = c + 1, n do
      if math.abs(w[r][c]) > math.abs(w[p][c]) then p = r end
    end
    w[c], w[p] = w[p], w[c]
    local d = w[c][c]
    for j = 1, 2 * n do w[c][j] = w[c][j] / d end
    for r = 1, n do
      if r ~= c then
        local f = w[r][c]
        for j = 1, 2 * n do w[r][j] = w[r][j] - f * w[c][j] end
      end
    end
  end
  local r = {}
  for j = 1, n do
    r[j] = {}
    for i = 1, n do r[j][i] = w[i][n + j] end
  end
  return r
end

local function mdet (a)  -- expansion along the first column
  local n = #a
  if n == 1 then return a[1][1] end
  local d = 0
  for i = 1, n do
    local sub = {}
    for j = 2, n do
      local c = {}
      for k = 1, n do
        if k ~= i then c[#c + 1] = a[j][k] end
      end
      sub[#sub + 1] = c
    end
    d = d + (-1) ^ (i + 1) * a[1][i] * mdet(sub)
  end
  return d
end

local function qmul (a, b)  -- {w, x, y, z}
  return {a[1]*b[1] - a[2]*b[2] - a[3]*b[3] - a[4]*b[4],
          a[1]*b[2] + a[2]*b[1] + a[3]*b[4] - a[4]*b[3],
          a[1]*b[3] - a[2]*b[4] + a[3]*b[1] + a[4]*b[2],
          a[1]*b[4] + a[2]*b[3] - a[3]*b[2] + a[4]*b[1]}
end

local function qaxis (angle, x, y, z)  -- radians; the axis need not be unit
  local n = math.sqrt(x * x + y * y + z * z)
  local s = math.sin(angle / 2) / n
  return {math.cos(angle / 2), s * x, s * y, s * z}
end

local function qconj (q) return {q[1], -q[2], -q[3], -q[4]} end

local function qrot (q, v)
  local r = qmul(qmul(q, {0, v[1], v[2], v[3]}), qconj(q))
  return {r[2], r[3], r[4]}
end

local function qmat (q)  -- rotation matrix of a unit quaternion
  local c = {}
  for j, e in ipairs{{1, 0, 0}, {0, 1, 0}, {0, 0, 1}} do c[j] = qrot(q, e) end
  return c
end

local function vcross (a, b)
  return {a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1]}
end

local function vdot (a, b)
  local s = 0
  for i = 1, #a do s = s + a[i] * b[i] end
  return s
end

local function vnorm (a)
  local n = math.sqrt(vdot(a, a))
  local r = {}
  for i = 1, #a do r[i] = a[i] / n end
  return r
end

local function hom (m3)  -- 3x3 columns to an affine 4x4
  return {{m3[1][1], m3[1][2], m3[1][3], 0}, {m3[2][1], m3[2][2], m3[2][3], 0},
          {m3[3][1], m3[3][2], m3[3][3], 0}, {0, 0, 0, 1}}
end

-- constructors and types
do
  assert(vec2(1, 2) == vec(1, 2))
  assert(vec3(1, 2, 3) == vec(1, 2, 3))
  assert(vec4(1, 2, 3, 4) == vec(1, 2, 3, 4))
  assert(vec3() == vec3(0, 0, 0))
  assert(vec3(7) == vec3(7, 7, 7))
  assert(vec3(vec2(1, 2), 3) == vec3(1, 2, 3))
  assert(vec4(1, vec3(2, 3, 4)) == vec4(1, 2, 3, 4))
  assert(vec({1, 2, 3}) == vec3(1, 2, 3))
  assert(vec3(true, false, nil) == vec3(1, 0, 0))
  assert(ivec3(1.7, -1.7, 2.2) == vec3(1, -1, 2))
  -- int vectors hold no NaN or infinity: NaN gives 0, the infinities +-2^31
  assert(ivec3(0/0, math.huge, -math.huge) == vec3(0, 2^31, -2^31))
  assert(ivec2(-0/0, -1e-3) == vec2(0, 0) and ivec4(2.9) == vec4(2))
  assert(bvec3(0, 2, -1) == vec3(0, 1, 1))
  check("unexpected", vec3, 1, 2)
  assert(vec(1) == vec3(1, 1, 1))
  check("unexpected", vec3, {}, {}, print)

  assert(quat() == quat(1, 0, 0, 0))
  assert(quat(vec3(1, 2, 3), 4) == quat(4, 1, 2, 3))
  assert(quat(vec4(1, 2, 3, 4)) == quat(4, 1, 2, 3))
  assert(math.type(vec3(1, 2, 3).x) == "float")

  local t2 = COMPAT and "vector2" or "vec2"
  local t3 = COMPAT and "vector3" or "vec3"
  local t4 = COMPAT and "vector4" or "vec4"
  assert(type(vec2()) == t2 and type(vec3()) == t3 and type(vec4()) == t4)
  assert(type(quat()) == "quat")
  assert(type(mat2()) == (COMPAT and "matrix" or "mat2x2"))
  assert(type(mat3()) == (COMPAT and "matrix" or "mat3x3"))
  assert(type(mat4()) == (COMPAT and "matrix" or "mat4x4"))
  assert(math.type(vec3()) == nil)
end

-- string conversion
do
  assert(tostring(vec2(1, 2.5)) == "vec2(1.000000, 2.500000)")
  assert(tostring(vec3(1, 2.5, -3)) == "vec3(1.000000, 2.500000, -3.000000)")
  assert(tostring(vec4(1, 2, 3, 4)) == "vec4(1.000000, 2.000000, 3.000000, 4.000000)")
  assert(tostring(quat(1, 0, 0, 0)) == "quat(1.000000, {0.000000, 0.000000, 0.000000})")
  assert(tostring(mat2()) == "mat2x2((1.000000, 0.000000), (0.000000, 1.000000))")
  local huge = vec4(-3.4e38)
  local s = tostring(mat4(huge, huge, huge, huge))
  assert(#s > 768 and s:sub(1, 8) == "mat4x4((" and s:sub(-2) == "))")
  assert(select(2, s:gsub("%-33999", "")) == 16)
  assert(string.format("%s", vec2(1, 2)) == "vec2(1.000000, 2.000000)")
  if COMPAT then  -- grit-lua: vectors coerce to strings
    assert("v=" .. vec2(1, 2) == "v=vec2(1.000000, 2.000000)")
  else  -- concatenation appends components
    assert(vec2(1, 2) .. 3 == vec3(1, 2, 3))
    assert(vec2(1, 2) .. vec2(3, 4) == vec4(1, 2, 3, 4))
  end
end

-- field access
do
  local v = vec4(1, 2, 3, 4)
  assert(v.x == 1 and v.y == 2 and v.z == 3 and v.w == 4)
  assert(v.r == 1 and v.g == 2 and v.b == 3 and v.a == 4)
  assert(v.X == 1 and v.W == 4)
  assert(v[1] == 1 and v[4] == 4 and v[5] == nil and v[0] == nil)
  assert(v.n == 4 and vec2().n == 2)
  assert(v.zyx == vec3(3, 2, 1) and v.xy == vec2(1, 2))
  assert(v.wzyx == vec4(4, 3, 2, 1))
  assert(vec3(1, 2, 3).w == nil and v.foo == nil)
  local k = "x"
  assert(v[k] == 1 and v["yx"] == vec2(2, 1))
  assert(rawget(v, 2) == 2 and rawget(v, "z") == 3 and rawget(v, "zz") == nil)
  assert(#vec2(3, 4) == 5.0 and rawlen(vec2(3, 4)) == 2 and rawlen(quat()) == 4)
  local q = quat(4, 1, 2, 3)
  assert(q.x == 1 and q.y == 2 and q.z == 3 and q.w == 4 and q[4] == 4)
  check("modify", function () v.x = 5 end)
  check("modify", function () v[1] = 5 end)
end

-- iteration and unpacking
do
  local v = vec3(1, 2, 3)
  local s = ""
  for k, x in pairs(v) do s = ("%s%s=%s "):format(s, k, x) end
  assert(s == "1=1.0 2=2.0 3=3.0 ")
  s = ""
  for k, x in ipairs(v) do s = ("%s%s=%s "):format(s, k, x) end
  assert(s == "1=1.0 2=2.0 3=3.0 ")
  assert(next(v) == 1 and next(v, 3) == nil)
  assert(select("#", table.unpack(v)) == 3)
  local a, b, c = table.unpack(vec3(4, 5, 6))
  assert(a == 4 and b == 5 and c == 6)
  local w, x, y, z = table.unpack(quat(4, 1, 2, 3))
  assert(w == 4 and x == 1 and y == 2 and z == 3)
  if COMPAT then
    a, b, c = vec3(7, 8, 9)()
    assert(a == 7 and b == 8 and c == 9)
  end
end

-- arithmetic
do
  local v = vec3(1, 2, 3)
  assert(v + 1 == vec3(2, 3, 4) and 1 + v == vec3(2, 3, 4))
  assert(v - 1 == vec3(0, 1, 2) and 1 - v == vec3(0, -1, -2))
  assert(v * 2 == vec3(2, 4, 6) and 2 * v == vec3(2, 4, 6))
  assert(v * v == vec3(1, 4, 9) and v / v == vec3(1, 1, 1))
  assert(v / 2 == vec3(0.5, 1, 1.5) and 6 / v == vec3(6, 3, 2))
  assert(vec3(1.5, 2.5, -3.5) // 1 == vec3(1, 2, -4))
  assert(vec3(5, 6, 7) % 4 == vec3(1, 2, 3))
  -- '%' is floored like numbers, mod truncates like math.fmod
  assert(vec3(-5, 5, -5) % vec3(3, -3, -3) == vec3(-5 % 3, 5 % -3, -5 % -3))
  assert(vec2(-5.5, 5.5) % 2 == vec2(-5.5 % 2, 5.5 % 2))
  assert(mod(vec3(-5, 5, -5), vec3(3, -3, -3)) == vec3(math.fmod(-5, 3), math.fmod(5, -3), math.fmod(-5, -3)))
  assert(v ^ 2 == vec3(1, 4, 9))
  assert(-v == vec3(-1, -2, -3))
  assert(vec3(5, 6, 7) & 3 == vec3(1, 2, 3))
  assert(vec3(5, 6, 7) | 8 == vec3(13, 14, 15))
  assert(vec3(5, 6, 7) ~ 1 == vec3(4, 7, 6))
  assert(~vec3(1, 2, 3) == vec3(-2, -3, -4))
  assert(vec3(1, 2, 4) << 1 == vec3(2, 4, 8))
  assert(vec3(8, 8, 8) >> 2 == vec3(2, 2, 2))
  local three = 3
  assert(three & vec3(5, 6, 7) == vec3(1, 2, 3))
  assert(1 << vec3(1, 2, 3) == vec3(2, 4, 8))
  -- shifts follow integer semantics: negative counts reverse, 32 or more give 0
  assert(vec3(1, 2, 4) << 32 == vec3(0) and vec3(8) >> 40 == vec3(0) and vec3(8) << 1e10 == vec3(0))
  assert(vec3(8, 8, 8) << -2 == vec3(2) and vec3(1, 2, 4) >> -1 == vec3(2, 4, 8))
  local sh = 33
  assert(vec2(1, 1) << sh == vec2(0) and vec2(4, 4) >> -sh == vec2(0) and vec2(4, 4) << -(sh - 31) == vec2(1))
  assert(vec3(1, 2, 4) << vec3(32, -1, 1) == vec3(0, 1, 8) and 1 << vec3(40, -1, 0) == vec3(0, 0, 1))
  assert(mat2(2) * 2 == mat2(4) and 2 * mat2(2) == mat2(4) and -mat2(1) == mat2(-1))
  assert(tostring(v / 0) == "vec3(inf, inf, inf)")
  check("attempt to add a", function () return vec3() + vec4() end)
  check("attempt to compare", function () return vec3() < vec3() end)
  local x = vec2(1, 1)
  x += vec2(1, 2)
  assert(x == vec2(2, 3))
end

-- equality and table keys
do
  assert(vec3(1, 2, 3) == vec3(1, 2, 3) and vec3(1, 2, 3) ~= vec3(1, 2, 4))
  assert(vec3(1, 2, 3) ~= vec4(1, 2, 3, 0) and vec4(1, 2, 3, 4) ~= quat(4, 1, 2, 3))
  for n = 2, 4 do  -- every component takes part
    for i = 1, n do
      local b = {1, 2, 3, 4}
      b[i] = 0
      assert(vec(table.unpack(b, 1, n)) ~= vec(table.unpack({1, 2, 3, 4}, 1, n)), i)
      assert(quat(table.unpack(b)) ~= quat(1, 2, 3, 4), i)
    end
    local one = vec(table.unpack({1, 1, 1, 1}, 1, n))
    for j = 1, n do
      for i = 1, n do
        local m, c = mat(one), flat(one)
        c[i] = (i == j) and 2 or 1
        m[j] = vec(table.unpack(c))
        assert(m ~= mat(one), ("%s%s"):format(i, j))
      end
    end
  end
  -- raw equality compares vector values, but matrix identities (matrices
  -- are mutable, so table keys can't go by their values)
  assert(rawequal(vec3(1, 2, 3), vec3(1, 2, 3)) and not rawequal(vec3(1, 2, 3), vec3(1, 2, 4)))
  assert(rawequal(quat(), quat()) and not rawequal(vec4(0, 0, 0, 1), quat()))
  local m1, m2 = mat2(), mat2()
  assert(m1 == m2 and not rawequal(m1, m2) and rawequal(m1, m1))
  local mt = {[m1] = "m"}
  assert(mt[m1] == "m" and mt[m2] == nil)
  m1[1] = vec2(5, 6)
  assert(mt[m1] == "m")
  local t = {}
  t[vec3(1, 2, 3)] = "a"
  t[vec2(1, 2)] = "b"
  assert(t[vec3(1, 2, 3)] == "a" and t[vec2(1, 2)] == "b" and t[vec3(1, 2, 0)] == nil)
  check("NaN", function () t[vec2(0/0, 1)] = 1 end)
end

-- quaternions
do
  local deg = COMPAT and 1 or math.pi / 180
  local q = quat(90 * deg, vec3(0, 0, 1))
  assert(approx(q * vec3(1, 0, 0), vec3(0, 1, 0)))
  assert(approx(vec3(0, 1, 0) / q, vec3(1, 0, 0)))
  assert(approx(q * quat(-90 * deg, vec3(0, 0, 1)), quat()))
  assert(approx(quat(vec3(1, 0, 0), vec3(0, 1, 0)), q))
  assert(approx(inverse(q) * (q * vec3(1, 2, 3)), vec3(1, 2, 3)))
  assert(math.abs(glm.angle(q) - math.pi / 2) < 1e-5)
  assert(approx(glm.axis(q), vec3(0, 0, 1)))
  assert(approx(glm.slerp(quat(), q, 0.5), quat(45 * deg, vec3(0, 0, 1))))
  assert(approx(glm.slerp(quat(), q, 0.25), quat(22.5 * deg, vec3(0, 0, 1))))
  -- -q is the same rotation: slerp takes the shorter arc
  local h = math.sqrt(0.5)
  assert(approx(glm.slerp(quat(), -q, 0.5) * vec3(1, 0, 0), vec3(h, h, 0)))
end

-- matrices
do
  local m = mat3()
  assert(#m == 3 and rawlen(m) == 3 and m[1] == vec3(1, 0, 0) and m[4] == nil)
  m[2] = vec3(4, 5, 6)
  assert(m[2] == vec3(4, 5, 6))
  check("modify", function () m[2] = vec2(1, 2) end)
  check("modify", function () m[4] = vec3() end)
  check("invalid matrix rawset", rawset, m, 1, vec2())
  rawset(m, 2, vec3(0, 1, 0))
  assert(m == mat3())
  local r = mat(vec3(1, 0, 0), vec3(0, 0, 1), vec3(0, -1, 0))
  assert(r * vec3(0, 1, 0) == vec3(0, 0, 1))
  assert(r * mat3() == r and transpose(r) * r == mat3())
  assert(determinant(r) == 1 and inverse(r) == transpose(r))
  assert(mat2(2) == mat(vec2(2, 0), vec2(0, 2)))
  assert(type(mat()) == type(mat4()) and mat() == mat4())
  local s = mat3(); local c = mat(s)
  c[1] = vec3(9)
  assert(s == mat3() and c ~= s)
  local sink = mat3()
  assert(same(mat3x3(sink, r), sink) and sink == r)
  local d = mat3(vec3(1, 2, 3))
  local copy = mat3(d)
  assert(copy == d and not same(copy, d) and d == mat3(vec3(1, 2, 3)))
  copy[1] = vec3(9)
  assert(d[1] == vec3(1, 0, 0))
  assert(mat3(mat4(2)) == mat3(2) and mat2(mat3(2)) == mat2(2))
  -- widening keeps the identity on the new diagonal
  assert(mat4(mat3()) == mat4() and mat4(mat2()) == mat4() and determinant(mat4(mat3())) == 1)
  assert(mat3(mat2(3)) == mat3(vec3(3, 0, 0), vec3(0, 3, 0), vec3(0, 0, 1)))
  assert(mat4(mat2(vec2(1, 2), vec2(3, 4))) == mat4(vec4(1, 2, 0, 0), vec4(3, 4, 0, 0), vec4(0, 0, 1, 0), vec4(0, 0, 0, 1)))
  local p = mat3()
  for _ = 1, 4 do p = p * r end  -- a quarter turn, four times
  assert(p == mat3() and r * r == mat(vec3(1, 0, 0), vec3(0, -1, 0), vec3(0, 0, -1)))
  local n = 0
  for k, col in pairs(r) do n = n + 1; assert(col == r[k]) end
  assert(n == 3)
  local a, b, cc = table.unpack(r)
  assert(a == r[1] and b == r[2] and cc == r[3])
  assert(mat2(vec2(1, 2)) == mat2(vec2(1, 0), vec2(0, 2)))
  -- a shorter vector leaves the rest of the diagonal zero
  assert(mat3(vec2(1, 2)) == mat3(vec3(1, 0, 0), vec3(0, 2, 0), vec3(0, 0, 0)))
  local t = glm.translate(mat4(), vec3(1, 2, 3))
  assert(t * vec4(0, 0, 0, 1) == vec4(1, 2, 3, 1))
  local tr, rot, sc = glm.decompose(glm.compose(vec3(1, 2, 3), quat(), vec3(2, 2, 2)))
  assert(approx(tr, vec3(1, 2, 3)) and approx(rot, quat()) and approx(sc, vec3(2, 2, 2)))
end

-- GLSL built-ins
do
  assert(dot(vec3(1, 2, 3), vec3(4, 5, 6)) == 32)
  assert(cross(vec3(1, 0, 0), vec3(0, 1, 0)) == vec3(0, 0, 1))
  assert(approx(normalize(vec3(3, 4, 0)), vec3(0.6, 0.8, 0)))
  assert(length(vec2(3, 4)) == 5 and distance(vec2(0, 0), vec2(3, 4)) == 5)
  -- numbers: length is |x| and distance |a - b|, as integers when they fit;
  -- direct calls take the fast path, pcall calls the library function
  local mini, maxi = math.mininteger, math.maxinteger
  assert(length(5) == 5 and length(-5) == 5 and math.type(length(-5)) == "integer")
  assert(length(-2.5) == 2.5 and length(0) == 0)
  assert(distance(3, 10) == 7 and math.type(distance(10, 3)) == "integer" and distance(1.5, -1) == 2.5)
  assert(length(mini) == 2.0^63 and math.type(length(mini)) == "float")
  assert(distance(-1, maxi) == 2.0^63 and distance(mini, maxi) == 2.0^64 - 1)
  assert(distance(0, maxi) == maxi and math.type(distance(maxi, 0)) == "integer" and length(-maxi) == maxi)
  local function call (f, ...) return select(2, pcall(f, ...)) end
  assert(call(length, 5) == 5 and call(length, -5) == 5 and math.type(call(length, -5)) == "integer")
  assert(call(length, -2.5) == 2.5 and call(length, 0) == 0)
  assert(call(distance, 3, 10) == 7 and math.type(call(distance, 10, 3)) == "integer" and call(distance, 1.5, -1) == 2.5)
  assert(call(length, mini) == 2.0^63 and math.type(call(length, mini)) == "float")
  assert(call(distance, -1, maxi) == 2.0^63 and call(distance, mini, maxi) == 2.0^64 - 1)
  assert(clamp(vec3(-1, 0.5, 2), 0, 1) == vec3(0, 0.5, 1))
  assert(clamp(5, 0, 3) == 3 and math.type(clamp(5, 0, 3)) == "integer")
  assert(mix(vec3(0), vec3(10), 0.25) == vec3(2.5))
  assert(min(vec2(1, 5), vec2(3, 2)) == vec2(1, 2) and max(1, 2) == 2)
  assert(abs(vec2(-1, 2)) == vec2(1, 2) and floor(vec2(1.5, -1.5)) == vec2(1, -2))
  assert(math.type(floor(1.5)) == "integer")
  assert(fract(vec2(1.25, 2.5)) == vec2(0.25, 0.5))
  assert(step(1, vec3(0, 1, 2)) == vec3(0, 1, 1))
  assert(lessThan(vec3(1, 2, 3), vec3(2, 2, 2)) == vec3(1, 0, 0))
  assert(equal(vec2(1, 2), vec2(1, 3)) == vec2(1, 0))
  assert(any(vec3(0, 0, 1)) and not all(vec3(0, 0, 1)))
  assert(not_(vec2(0, 1)) == vec2(1, 0))
  assert(radians(180) == math.pi and degrees(math.pi) == 180)
  assert(bitCount(7) == 3 and findLSB(8) == 3 and findMSB(8) == 3)
  assert(bitfieldExtract(0xF0, 4, 4) == 0xF)
  assert(glm.approx(1.0, 1.0 + 1e-9) == true)
  assert(glm.lerp == mix and glm.norm == normalize and glm.inv == inverse)
  check("unexpected", dot, vec2(), vec3())
end

-- library layout
do
  assert(type(glm) == "table" and package.loaded.glm == glm)
  assert(glm.epsilon == 2^-23)  -- FLT_EPSILON
  assert(glm.vec3 == nil and glm.dot == nil)
  for _, name in ipairs{"approx", "angle", "axis", "quat_for", "translate", "scale",
                        "rotate", "frustum", "ortho", "perspective", "project",
                        "unproject", "lookat", "billboard", "compose",
                        "decompose", "from_euler", "to_euler", "lerp", "epsilon"} do
    assert(glm[name] ~= nil and rawget(_G, name) == nil, name)
  end
  for _, name in ipairs{"inv", "norm", "slerp"} do
    assert(glm[name] ~= nil and (rawget(_G, name) ~= nil) == COMPAT, name)
  end
  if COMPAT then
    assert(vector3(1, 2, 3) == vec3(1, 2, 3) and vector(1, 2) == vec2(1, 2))
    assert(math.clamp(5, 0, 3) == 3.0 and math.type(math.clamp(5, 0, 3)) == "float")
  end
end

-- per-type metatables
do
  local old = debug.getmetatable(vec3())
  debug.setmetatable(vec3(), {__index = function (v, k) return k end, __call = function (v, a) return a end})
  assert(vec3().zz == vec2(0, 0) and vec3().foo == "foo" and vec2().foo == "foo")
  assert(vec3()(42) == 42)
  debug.setmetatable(vec3(), old)
  assert(vec3().foo == nil)
end

-- hashing
if joaat then
  assert(joaat("hello") == -922937317 and `hello` == -922937317)
  -- a true third argument gives the unsigned 32-bit value
  assert(joaat("hello", false, true) == 3372029979 and joaat("hello", true, true) == 3372029979)
  assert(joaat("a", false, true) == joaat("a") & 0xFFFFFFFF and joaat(5, false, true) == 5)
  assert(joaat("hello", false, false) == -922937317 and joaat("hello", false, nil) == -922937317)
  -- a true second argument hashes case-sensitively
  assert(`hello` == `HELLO` and joaat("Hello", false) == joaat("hello"))
  assert(joaat("Hello", true) == 1901914092 and joaat("hello", true) == joaat("hello"))
  -- only ASCII folds; other bytes hash as signed chars on every platform
  assert(joaat("ÄB") == -2071170799 and joaat("Äb") == joaat("ÄB") and `ÄB` == -2071170799)
end

-- C API
if T then
  local a, b, c, d = T.testC("isvec2 2; isvec3 2; isvec4 2; isquat 2; return 4", vec3())
  assert(a == false and b == true and c == false and d == false)
  assert(T.testC("isvector 2; return 1", vec4()) == 4)
  assert(T.testC("isvector 2; return 1", 1.5) == 1)
  assert(T.testC("isvector 2; return 1", quat()) == 0)
  assert(T.testC("ismatrix 2; return 1", mat3()) == 3)
  assert(T.testC("pushvec2 1 2; return 1") == vec2(1, 2))
  assert(T.testC("pushvec3 1 2 3; return 1") == vec3(1, 2, 3))
  assert(T.testC("pushvec4 1 2 3 4; return 1") == vec4(1, 2, 3, 4))
  assert(T.testC("pushquat 4 1 2 3; return 1") == quat(4, 1, 2, 3))
  assert(T.testC("pushvector 1 2 3 4 3; return 1") == vec3(1, 2, 3))
  a, b, c = T.testC("checkvec3 2; return 3", vec3(5, 6, 7))
  assert(a == 5 and b == 6 and c == 7)
  local w, x, y, z = T.testC("checkquat 2; return 4", quat(4, 1, 2, 3))
  assert(w == 4 and x == 1 and y == 2 and z == 3)
  a, b = T.testC("tovector 2; return 2", vec2(1, 2))
  assert(a == 1 and b == 2)
  check("vec3 expected", T.testC, "checkvec3 2; return 0", 1)
  a, b = T.testC("checkvec2 2; return 2", vec2(5, 6))
  assert(a == 5 and b == 6)
  a, b, c, d = T.testC("checkvec4 2; return 4", vec4(5, 6, 7, 8))
  assert(a == 5 and b == 6 and c == 7 and d == 8)
  check("vec2 expected", T.testC, "checkvec2 2; return 0", 1)
  check("vec4 expected", T.testC, "checkvec4 2; return 0", vec3())
  check("quat expected", T.testC, "checkquat 2; return 0", vec4())
  assert(T.testC("tovector 2; gettop; return 1", 5) == 2)
  local t = vec3(1, 2, 3)
  assert(T.testC("gettable 2; return 1", t, 2) == 2)
  assert(T.testC("gettable 2; return 1", t, "zyx") == vec3(3, 2, 1))
  assert(T.testC("getfield 2 y; return 1", t) == 2)
  assert(T.testC("getfield 2 zyx; return 1", t) == vec3(3, 2, 1))
  assert(T.testC("rawgeti 2 1; return 1", t) == 1)
  assert(T.testC("objsize 2; return 1", t) == 3)
  local m = mat2()
  T.testC("pushnum 1; pushvalue 3; settable 2; return 0", m, vec2(5, 6))
  assert(m[1] == vec2(5, 6))
  T.testC("pushvalue 3; seti 2 2; return 0", m, vec2(7, 8))
  assert(m[2] == vec2(7, 8))
end

do  -- length, distance and dot: the fast path (global call) and a plain call agree
  local g = { length = length, distance = distance, dot = dot }
  local function both (name, ...)
    local fast = load(("local a, b = ... return %s(a, b)"):format(name))
    local ok1, r1 = pcall(fast, ...)
    local ok2, r2 = pcall(g[name], ...)
    assert(ok1 == ok2, name)
    if ok1 then
      assert(r1 == r2 and math.type(r1) == math.type(r2), name)
    end
    return ok1, r1
  end
  assert(select(2, both("length", vec3(3, 4, 0))) == 5)
  assert(select(2, both("length", -3)) == 3 and math.type(select(2, both("length", -3))) == "integer")
  assert(select(2, both("length", -2.5)) == 2.5)
  assert(length("abc") == 3 and length({ 1, 2 }) == 2)
  assert(select(2, both("distance", vec2(0, 0), vec2(3, 4))) == 5)
  assert(select(2, both("distance", 7, -3)) == 10)
  assert(select(2, both("distance", math.mininteger, math.maxinteger)) == 2.0^64 - 1)
  assert(select(2, both("distance", 1.5, -1)) == 2.5)
  assert(select(2, both("dot", vec2(1, 2), vec2(3, 4))) == 11)
  assert(select(2, both("dot", 2, 3)) == 6 and math.type(select(2, both("dot", 2, 3))) == "integer")
  assert(select(2, both("dot", 0.5, 4)) == 2.0)
  assert(not both("dot", {}, {}) and not both("distance", "x", 1) and not both("dot", vec2(1), vec3(1)))
end

local deg = COMPAT and 1 or math.pi / 180  -- unit of quat(angle, axis)
local S2 = math.sqrt(0.5)

-- more constructors
do
  assert(vec3({1, 2}, 3) == vec3(1, 2, 3) and vec4({1, 2, 3, 4, 5}) == vec4(1, 2, 3, 4))
  assert(vec3({true, false, 3}) == vec3(1, 0, 3))
  assert(vec2({}, 1, 2) == vec2(1, 2))
  check("unexpected table value", vec3, {1, "x", 3})
  check("unexpected argument", vec, 1, print)
  assert(vec(quat(4, 1, 2, 3)) == vec4(1, 2, 3, 4) and vec3(quat(4, 1, 2, 3)) == vec3(1, 2, 3))
  assert(vec2(1, vec3(2, 3, 4)) == vec2(1, 2))
  assert(ivec(1.5, -2.5) == vec2(1, -2) and ivec(-0.5, 7.9, 3) == vec3(0, 7, 3))
  assert(bvec(0, 3) == vec2(0, 1) and bvec2(vec2(0, -2)) == vec2(0, 1))
  assert(bvec4(vec4(0, 1, -0.0, 0/0)) == vec4(0, 1, 0, 1))

  assert(mat2(1.5) == mat(vec2(1.5, 0), vec2(0, 1.5)))
  assert(mat(vec2(1, 2)) == mat2(vec2(1, 0), vec2(0, 2)))
  assert(mat(vec3(1, 2, 3)) == mat3(vec3(1, 0, 0), vec3(0, 2, 0), vec3(0, 0, 3)))
  assert(mat(vec4(1, 2, 3, 4)) == mat4(vec4(1, 0, 0, 0), vec4(0, 2, 0, 0), vec4(0, 0, 3, 0), vec4(0, 0, 0, 4)))
  local m2 = mat2(vec2(1, 2), vec2(3, 4))
  local c2 = mat2(m2)
  assert(c2 == m2 and not same(c2, m2) and not same(mat(m2), m2))
  c2[1] = vec2(9, 9)
  assert(m2[1] == vec2(1, 2) and c2[1] == vec2(9, 9))
  local sink = mat3()  -- a sink of another size is left alone
  local m7 = mat(sink, mat2(7))
  assert(m7 == mat2(7) and not same(m7, sink) and sink == mat3())
  local rz = {{0, 1, 0}, {-1, 0, 0}, {0, 0, 1}}
  local q = quat(90 * deg, vec3(0, 0, 1))
  assert(close(mat3(q), rz) and close(mat(q), hom(rz)) and close(mat4(q), hom(rz)))
  check("unexpected arguments", mat, 1, 2, 3, 4, 5)
  check("bad argument #2", mat2, vec2(), "x")
  check("bad argument #1", mat3, vec2(1, 2), vec2(), vec2())
  check("bad argument #1", mat2, "x")
  check("bad argument #1", mat, vec3(), vec3(), vec3(), vec3())

  local m3 = mat3(vec3(0, 1, 0), vec3(-1, 0, 0), vec3(0, 0, 1))
  assert(close(quat(vec3(0, 1, 0), vec3(-1, 0, 0), vec3(0, 0, 1)), {S2, 0, 0, S2}))
  assert(close(quat(m3), {S2, 0, 0, S2}) and close(quat(mat4(q)), {S2, 0, 0, S2}))
  assert(quat(quat(4, 1, 2, 3)) == quat(4, 1, 2, 3))
  assert(close(quat(vec3(2, 0, 0), vec3(0, 3, 0)), {S2, 0, 0, S2}))
  local flip = quat(vec3(1, 0, 0), vec3(-1, 0, 0))
  assert(close(flip * vec3(1, 0, 0), {-1, 0, 0}) and close(#flip, 1))
  check("mat3x3 or mat4x4", quat, mat2())
  check("unexpected", quat, "x")
  check("{w, x, y, z} or {angle, axis}", quat, 1, "x")
  check("basis expected", quat, vec3(), "x")
  check("number expected", quat, 1, 2)
end

-- more object access
do
  assert(tostring(mat3()) == "mat3x3((1.000000, 0.000000, 0.000000), (0.000000, 1.000000, 0.000000), (0.000000, 0.000000, 1.000000))")
  assert(#vec4(1, 1, 1, 1) == 2 and #quat(0, 3, 4, 0) == 5 and #vec3(2, 3, 6) == 7)
  local t = {[vec4(1, 2, 3, 4)] = 1, [quat(4, 1, 2, 3)] = 2}
  assert(t[vec4(1, 2, 3, 4)] == 1 and t[quat(4, 1, 2, 3)] == 2)
  assert(t[vec4(1, 2, 3, 5)] == nil and t[quat(4, 1, 2, 4)] == nil)
  local m = mat4()
  m[3] = vec4(1, 2, 3, 4)
  assert(m[3] == vec4(1, 2, 3, 4) and m[4] == vec4(0, 0, 0, 1) and m[5] == nil and m[0] == nil)
  assert(rawget(m, 3) == vec4(1, 2, 3, 4) and rawget(m, 3.0) == m[3])
  assert(rawget(m, 5) == nil and rawget(m, "x") == nil and m[2.5] == nil)
  check("modify", function () m[1] = vec3() end)
  local v = vec2(1, 2)
  assert(v[1.0] == 1 and v[1.5] == nil and v[true] == nil and v.xyzw == nil)
  if not COMPAT then  -- concatenation appends booleans and truncates at 4
    assert(vec2(1, 2) .. true == vec3(1, 2, 1) and vec3(1, 2, 3) .. vec2(4, 5) == vec4(1, 2, 3, 4))
    assert(vec2(1, 2) .. 2.5 == vec3(1, 2, 2.5))
  end
  check("concatenate", function () return vec2(1, 2) .. {} end)
  if joaat then
    assert(joaat(true) == 1 and joaat(false) == 0 and joaat(5) == 5 and joaat(5.0) == 5 and joaat(5.5) == 0)
  end
  if T then
    assert(T.testC("len 2; return 1", vec3(3, 4, 0)) == 3 and T.testC("len 2; return 1", quat()) == 4)
    assert(T.testC("gettable 2; return 1", v, "y") == 2 and T.testC("gettable 2; return 1", v, "n") == 2)
    assert(T.testC("gettable 2; return 1", v, "q") == nil)
    local m3 = mat3(2)
    assert(T.testC("rawgeti 2 3; return 1", m3) == vec3(0, 0, 2))
    assert(T.testC("rawgeti 2 4; return 1", m3) == nil)
  end
end

-- angle, trigonometry and exponential functions
do
  local E = math.exp
  local function sinh_ (x) return (E(x) - E(-x)) / 2 end
  local function cosh_ (x) return (E(x) + E(-x)) / 2 end
  local mid = {0.1, 0.5, -0.7, 0.9}
  local pos = {0.25, 1, 2.5, 7}
  local big = {1.5, 2, 3, 10}
  local cases = {
    {radians, function (x) return x * math.pi / 180 end, {30, 45, -90, 180}},
    {degrees, function (x) return x * 180 / math.pi end, mid},
    {sin, math.sin, mid}, {cos, math.cos, mid}, {tan, math.tan, mid},
    {asin, math.asin, mid}, {acos, math.acos, mid}, {atan, math.atan, mid},
    {sinh, sinh_, mid}, {cosh, cosh_, mid},
    {tanh, function (x) return sinh_(x) / cosh_(x) end, mid},
    {asinh, function (x) return math.log(x + math.sqrt(x * x + 1)) end, mid},
    {acosh, function (x) return math.log(x + math.sqrt(x * x - 1)) end, big},
    {atanh, function (x) return 0.5 * math.log((1 + x) / (1 - x)) end, mid},
    {exp, math.exp, mid}, {log, math.log, pos},
    {exp2, function (x) return 2 ^ x end, mid}, {log2, function (x) return math.log(x, 2) end, pos},
    {sqrt, math.sqrt, pos}, {inversesqrt, function (x) return 1 / math.sqrt(x) end, pos},
  }
  for i, c in ipairs(cases) do
    local f, ref, a = c[1], c[2], c[3]
    for _, x in ipairs(a) do
      local r = f(x)
      assert(math.type(r) == "float" and close(r, ref(x)), i)
    end
    local v2, v3, v4 = f(vec2(a[1], a[2])), f(vec3(a[1], a[2], a[3])), f(vec4(a[1], a[2], a[3], a[4]))
    assert(type(v2) == type(vec2()) and type(v3) == type(vec3()) and type(v4) == type(vec4()), i)
    assert(close(v4, {ref(a[1]), ref(a[2]), ref(a[3]), ref(a[4])}), i)
    assert(close(v3, {ref(a[1]), ref(a[2]), ref(a[3])}) and close(v2, {ref(a[1]), ref(a[2])}), i)
    check("unexpected", f, "x")
  end
  assert(close(atan(1, -1), math.atan(1, -1)))
  assert(close(atan(vec2(1, -1), vec2(-1, -1)), {math.atan(1, -1), math.atan(-1, -1)}))
  assert(close(atan(vec3(1, 2, -3), 2), {math.atan(1, 2), math.atan(2, 2), math.atan(-3, 2)}))
  check("unexpected", atan, 1, "x")
  assert(log(8, 2) == 3 and close(log(1000, 10), 3) and close(log(81, 3), 4))
  assert(close(log(vec3(8, 1000, 81), vec3(2, 10, 3)), {3, 3, 4}) and close(log(vec2(9, 27), 3), {2, 3}))
  check("unexpected", log, vec2(), vec3())
  assert(pow(2, 10) == 1024 and pow(vec2(2, 3), 2) == vec2(4, 9) and close(pow(vec2(2, 9), vec2(3, 0.5)), {8, 3}))
  check("unexpected", pow, "x", 1)
  -- vectors reduce larger angles to the first quadrant
  local wide = {2.5, -3, 4, 10}
  for _, c in ipairs{{sin, math.sin}, {cos, math.cos}, {tan, math.tan}} do
    local r = c[1](vec4(table.unpack(wide)))
    assert(close(r, {c[2](wide[1]), c[2](wide[2]), c[2](wide[3]), c[2](wide[4])}))
  end
  -- asin and acos clamp their argument to [-1, 1]
  assert(asin(2) == math.pi / 2 and acos(-2) == math.pi)
  assert(close(asin(vec2(2, -2)), {math.pi / 2, -math.pi / 2}) and close(acos(vec2(2, -2)), {0, math.pi}))

  -- quaternions: exp(q) = e^w (cos|v|, sin|v| v/|v|), log is its inverse
  local function qexp (q)
    local n = math.sqrt(q[2]^2 + q[3]^2 + q[4]^2)
    local e = math.exp(q[1])
    local s = e * math.sin(n) / n
    return {e * math.cos(n), q[2] * s, q[3] * s, q[4] * s}
  end
  local function qlog (q)
    local n = math.sqrt(q[2]^2 + q[3]^2 + q[4]^2)
    local s = math.atan(n, q[1]) / n
    return {math.log(math.sqrt(q[1]^2 + n^2)), q[2] * s, q[3] * s, q[4] * s}
  end
  local qa, ta = quat(0.5, 0.1, -0.3, 0.2), {0.5, 0.1, -0.3, 0.2}
  assert(type(exp(qa)) == "quat" and close(exp(qa), qexp(ta)) and close(log(qa), qlog(ta)))
  assert(exp(quat(0, 0, 0, 0)) == quat() and close(log(quat(2, 0, 0, 0)), {math.log(2), 0, 0, 0}))
  -- a real quaternion keeps its real part through exp and pow
  assert(close(exp(quat(2, 0, 0, 0)), {math.exp(2), 0, 0, 0}) and close(quat(2, 0, 0, 0) ^ 2, {4, 0, 0, 0}))
  assert(close(pow(quat(4, 0, 0, 0), 0.5), {2, 0, 0, 0}) and close(exp(log(quat(3, 0, 0, 0))), {3, 0, 0, 0}))
  assert(close(qexp(flat(log(quat(-2, 0, 0, 0)))), {-2, 0, 0, 0}))
  local r = sqrt(qa)
  assert(close(qmul(flat(r), flat(r)), ta) and close(sqrt(quat(4, 0, 0, 0)), {2, 0, 0, 0}))
  assert(close(qmul(flat(inversesqrt(qa)), flat(r)), {1, 0, 0, 0}))
  local q90 = quat(90 * deg, vec3(0, 0, 1))
  local t90 = qaxis(math.pi / 2, 0, 0, 1)
  assert(close(pow(q90, 2), qmul(t90, t90)) and pow(q90, 0) == quat())
  -- on the negative real axis any unit axis gives a root; zero is its own root
  local h = flat(pow(quat(-1, 0, 0, 0), 0.5))
  assert(close(qmul(h, h), {-1, 0, 0, 0}))
  for _, w in ipairs{-1, -4} do
    local s = flat(sqrt(quat(w, 0, 0, 0)))
    assert(close(qmul(s, s), {w, 0, 0, 0}), w)
  end
  assert(sqrt(quat(0, 0, 0, 0)) == quat(0, 0, 0, 0) and pow(quat(0, 0, 0, 0), 0.5) == quat(0, 0, 0, 0))
end

-- common functions
do
  assert(abs(-3) == 3 and math.type(abs(-3)) == "integer" and abs(math.mininteger) == math.abs(math.mininteger))
  assert(abs(-2.5) == 2.5 and abs(vec3(-1, 0, 2)) == vec3(1, 0, 2))
  assert(sign(-3) == -1 and sign(0) == 0 and math.type(sign(7)) == "integer")
  assert(sign(2.5) == 1.0 and math.type(sign(2.5)) == "float" and sign(-0.5) == -1)
  assert(sign(vec4(-2, 0, 3, -0.5)) == vec4(-1, 0, 1, -1))
  check("unexpected", sign, "x")
  assert(floor(-1.5) == -2 and floor(7) == 7 and math.type(floor(7)) == "integer")
  assert(floor(1e100) == 1e100 and math.type(floor(1e100)) == "float")
  assert(ceil(1.2) == 2 and math.type(ceil(1.2)) == "integer" and ceil(-3) == -3)
  assert(ceil(vec2(1.2, -1.2)) == vec2(2, -1))
  assert(trunc(-1.7) == -1 and trunc(vec3(-1.7, 1.7, 2)) == vec3(-1, 1, 2) and trunc(4) == 4)
  -- round: halves away from zero, as math.round; roundEven: halves to even
  assert(round(2.5) == 3 and round(3.5) == 4 and round(-2.5) == -3 and round(0.5) == 1 and round(-0.5) == -1)
  assert(round(2.4) == 2 and round(-2.6) == -3 and round(5) == 5 and round(0.49999999999999994) == 0)
  for _, x in ipairs{0.5, 1.5, 2.5, -0.5, -1.5, 2.4, 2.6, -2.6, 1e15 + 0.5} do assert(round(x) == math.round(x), x) end
  assert(round(vec4(0.5, 1.5, 2.5, -0.5)) == vec4(1, 2, 3, -1))
  assert(roundEven(2.5) == 2 and roundEven(3.5) == 4 and roundEven(-2.5) == -2 and roundEven(2.4) == 2 and roundEven(5) == 5)
  assert(roundEven(vec4(0.5, 1.5, 2.5, -0.5)) == vec4(0, 2, 2, 0))
  assert(math.type(round(2.5)) == "integer" and math.type(roundEven(2.5)) == "integer")
  assert(fract(-1.25) == 0.75 and fract(vec3(1.25, -1.25, 2)) == vec3(0.25, 0.75, 0))
  assert(fract(3) == 0 and math.type(fract(-2)) == "integer" and fract(-2) == 0)
  assert(isnan(0/0) and not isnan(1.5) and not isnan(1))
  assert(isinf(-1/0) and not isinf(1.5) and not isinf(5))
  assert(isnan(vec3(1/0, 0/0, 1)) == vec3(0, 1, 0) and isinf(vec3(1/0, 0/0, -1/0)) == vec3(1, 0, 1))
  assert(min(3, 5) == 3 and math.type(min(3, 5)) == "integer" and max(2.5, 1) == 2.5 and min(1, 2.5) == 1.0)
  assert(min(vec3(1, 5, 3), 2) == vec3(1, 2, 2) and max(vec2(1, 5), vec2(3, 2)) == vec2(3, 5))
  assert(max(vec4(-1, 0, 1, 2), 0.5) == vec4(0.5, 0.5, 1, 2))
  check("unexpected", max, "a", 1)
  check("unexpected", min, vec2(), vec3())
  assert(mod(7, 3) == 1 and mod(-7, 3) == math.fmod(-7, 3) and mod(7, -3) == math.fmod(7, -3))
  assert(mod(7, -1) == 0 and mod(math.mininteger, -1) == 0 and math.type(mod(7, 3)) == "integer")
  check("zero", mod, 1, 0)
  assert(mod(7.5, 2) == 1.5 and mod(-7.5, 2) == -1.5 and mod(vec2(7.5, -7.5), 2) == vec2(1.5, -1.5))
  for _, x in ipairs{3.75, -3.75, 5, -5, 0.5, 1/0, -1/0, 2^60} do
    local a, b = modf(x)
    local c, d = math.modf(x)
    assert(a == c and b == d and math.type(a) == math.type(c) and math.type(b) == math.type(d))
  end
  local i, f = modf(vec2(3.5, -2.25))
  assert(i == vec2(3, -2) and f == vec2(0.5, -0.25))
  check("number expected", modf, "x")
  assert(clamp(1.5) == 1.0 and clamp(-2) == 0 and math.type(clamp(-2)) == "integer" and clamp(0.25) == 0.25)
  assert(clamp(vec2(-1, 0.5)) == vec2(0, 0.5) and clamp(2.5, 1, 2) == 2.0 and clamp(1, 0, 2.5) == 1.0)
  assert(clamp(vec3(1, 5, 2.5), vec3(2, 2, 2), vec3(3, 3, 3)) == vec3(2, 3, 2.5))
  check("unexpected", clamp, "x", 0, 1)
  check("unexpected", clamp, 1, "a", 2)
  assert(mix(1, 3, 0.5) == 2 and mix(1, 3, 0.25) == 1.5 and mix(-2, 6, 1.5) == 10 and mix(vec2(0, 0), vec2(10, 20), vec2(0.5, 0.25)) == vec2(5, 5))
  assert(mix("a", "b", true) == "b" and mix("a", "b", false) == "a")
  check("unexpected", mix, "a", "b", "c")
  assert(step(1, 2) == 1.0 and step(2, 1) == 0.0 and step(vec2(1, 2), vec2(2, 1)) == vec2(1, 0))
  assert(step(2, 2) == 1.0 and step(vec2(2, 3), vec2(2, 2.5)) == vec2(1, 0))
  check("unexpected", step, "a", 1)
  local function sstep (e0, e1, x)
    local t = math.min(math.max((x - e0) / (e1 - e0), 0), 1)
    return t * t * (3 - 2 * t)
  end
  assert(smoothstep(0, 1, 0.5) == 0.5 and close(smoothstep(1, 3, 1.5), sstep(1, 3, 1.5)))
  assert(smoothstep(0, 1, 2) == 1 and smoothstep(0, 1, -1) == 0 and smoothstep(1, 3, 3) == 1)
  assert(close(smoothstep(0, 1, vec3(0.25, 2, -1)), {sstep(0, 1, 0.25), 1, 0}))
  assert(close(smoothstep(vec2(0, 0), vec2(1, 4), vec2(0.5, 1)), {0.5, sstep(0, 4, 1)}))
  check("unexpected", smoothstep, 0, 1, "x")
  assert(fma(2, 3, 4) == 10 and math.type(fma(2, 3, 4)) == "integer" and fma(math.maxinteger, 2, 2) == 0)
  assert(fma(2.5, 2, 1) == 6.0 and fma(vec2(1, 2), vec2(3, 4), vec2(5, 6)) == vec2(8, 14))
  check("unexpected", fma, vec2(), 1, 2)
  local m, e = frexp(8)
  assert(m == 0.5 and e == 4 and math.type(e) == "integer")
  m, e = frexp(vec2(8, 0.375))
  assert(m == vec2(0.5, 0.75) and e == vec2(4, -1))
  check("unexpected", frexp, "x")
  assert(ldexp(0.5, 4) == 8 and ldexp(1, 2.0) == 4 and ldexp(vec2(0.5, 1), 3) == vec2(4, 8))
  assert(ldexp(vec2(1, 1), vec2(2, -1)) == vec2(4, 0.5))
  check("unexpected", ldexp, 1, 0.5)
  check("unexpected", ldexp, "x", 1)
end

-- geometric functions
do
  local a3, b3 = {1, -2, 0.5}, {3, 0.25, -1}
  local a4, b4 = {1, 2, 3, 4}, {-1, 0.5, 2, -3}
  local va3, vb3 = vec3(table.unpack(a3)), vec3(table.unpack(b3))
  local va4, vb4 = vec4(table.unpack(a4)), vec4(table.unpack(b4))
  local function dist (a, b)
    local d = {}
    for i = 1, #a do d[i] = a[i] - b[i] end
    return math.sqrt(vdot(d, d))
  end
  assert(close(distance(va3, vb3), dist(a3, b3)) and close(distance(va4, vb4), dist(a4, b4)))
  local d1 = distance(va4, vb4)
  local d2 = select(2, pcall(distance, va4, vb4))
  assert(d1 == d2 and close(length(va4), math.sqrt(30)) and length(quat(0, 3, 4, 0)) == 5)
  local p1 = dot(va4, vb4)
  local p2 = select(2, pcall(dot, va4, vb4))
  assert(p1 == p2 and p1 == vdot(a4, b4) and dot(quat(4, 1, 2, 3), quat(1, 1, 1, 1)) == 10)
  check("unexpected", distance, vec2(), vec3())

  assert(cross(vec2(1, 2), vec2(3, 4)) == -2 and close(cross(va3, vb3), vcross(a3, b3)))
  local tq = qaxis(1.2, 1, 2, 2)
  local q = quat(table.unpack(tq))
  assert(close(cross(q, va3), qrot(tq, a3)) and close(cross(va3, q), qrot(qconj(tq), a3)))
  assert(close(cross(q, quat(0.5, 1, 0, 0)), qmul(tq, {0.5, 1, 0, 0})))
  check("unexpected", cross, vec3(), vec2())

  assert(normalize(5) == 1 and math.type(normalize(5)) == "integer" and normalize(2.5) == 1.0)
  assert(normalize(-3) == -1 and normalize(-0.5) == -1.0 and normalize(0) == 0)
  assert(close(normalize(vec2(3, -4)), {0.6, -0.8}) and close(normalize(va4), vnorm(a4)))
  assert(normalize(quat(2, 0, 0, 0)) == quat() and close(normalize(quat(0, 3, 4, 0)), {0, 0.6, 0.8, 0}))
  check("unexpected", normalize, "x")

  -- faceforward(N, I, Nref) is N if dot(Nref, I) < 0 else -N
  assert(faceforward(vec3(1, 2, 3), vec3(0, 0, 1), vec3(0, 0, 1)) == vec3(-1, -2, -3))
  assert(faceforward(vec3(1, 2, 3), vec3(0, 0, -1), vec3(0, 0, 1)) == vec3(1, 2, 3))
  assert(faceforward(vec2(1, 0), vec2(-1, 0), vec2(1, 0)) == vec2(1, 0))
  assert(faceforward(vec4(1, 2, 3, 4), vec4(1, 0, 0, 0), vec4(1, 0, 0, 0)) == vec4(-1, -2, -3, -4))
  assert(faceforward(1, 2, 3) == -1 and faceforward(1, -2, 3) == 1)
  -- a zero dot product is not negative
  assert(faceforward(1, 0, 3) == -1 and faceforward(vec2(1, 2), vec2(0, 1), vec2(1, 0)) == vec2(-1, -2))
  check("unexpected", faceforward, vec2(), vec2(), vec3())

  -- reflect(I, N) = I - 2 dot(N, I) N; refract by Snell's law
  local function reflect_ (i, n)
    local d, r = vdot(n, i), {}
    for k = 1, #i do r[k] = i[k] - 2 * d * n[k] end
    return r
  end
  local function refract_ (i, n, eta)
    local d = vdot(n, i)
    local k = 1 - eta * eta * (1 - d * d)
    local r = {}
    for c = 1, #i do r[c] = (k < 0) and 0 or (eta * i[c] - (eta * d + math.sqrt(k)) * n[c]) end
    return r
  end
  local n3 = vnorm({0, 1, 0.5})
  local i3 = vnorm({1, -1, 0})
  local i2, n2, i4, n4 = {0.6, -0.8}, {0, 1}, {0.5, -0.5, 0.5, -0.5}, {0, 1, 0, 0}
  assert(close(reflect(vec3(table.unpack(i3)), vec3(table.unpack(n3))), reflect_(i3, n3)))
  assert(close(reflect(vec4(table.unpack(i4)), vec4(table.unpack(n4))), reflect_(i4, n4)))
  assert(close(reflect(vec2(1, -1), vec2(0, 1)), {1, 1}))
  assert(reflect(3, 1) == -3 and reflect(0.5, -1) == -0.5)
  check("unexpected", reflect, vec2(), 1)
  for _, eta in ipairs{0.5, 1, 1.5, 3} do
    assert(close(refract(vec3(table.unpack(i3)), vec3(table.unpack(n3)), eta), refract_(i3, n3, eta)))
    assert(close(refract(vec2(table.unpack(i2)), vec2(table.unpack(n2)), eta), refract_(i2, n2, eta)))
    assert(close(refract(vec4(table.unpack(i4)), vec4(table.unpack(n4)), eta), refract_(i4, n4, eta)))
    assert(close(refract(0.5, 1, eta), refract_({0.5}, {1}, eta)[1]))
  end
  assert(refract(vec2(1, 0), vec2(0, 1), 2) == vec2(0, 0) and refract(0.5, 1, 3) == 0)
  check("unexpected", refract, vec2(), vec2(), "x")
end

-- matrix functions
do
  local t2 = {{1, 2}, {3, 4}}
  local t3 = {{2, -1, 0}, {1, 3, 2}, {0, 1, 4}}
  local t4 = {{1, 0, 2, -1}, {3, 0, 0, 5}, {2, 1, 4, -3}, {1, 0, 5, 0}}
  local m2 = mat2(vec2(table.unpack(t2[1])), vec2(table.unpack(t2[2])))
  local m3 = mat3(vec3(table.unpack(t3[1])), vec3(table.unpack(t3[2])), vec3(table.unpack(t3[3])))
  local m4 = mat4(vec4(table.unpack(t4[1])), vec4(table.unpack(t4[2])),
                 vec4(table.unpack(t4[3])), vec4(table.unpack(t4[4])))
  assert(close(cols(m4), t4) and close(m3, t3))
  for _, c in ipairs{{m2, t2}, {m3, t3}, {m4, t4}} do
    local m, t = c[1], c[2]
    assert(close(transpose(m), mtrans(t)) and type(transpose(m)) == type(m))
    assert(close(determinant(m), mdet(t)))
    assert(close(inverse(m), minv(t)))
    local cm, e = matrixCompMult(m, transpose(m)), {}
    local tt = mtrans(t)
    for j = 1, #t do
      e[j] = {}
      for i = 1, #t do e[j][i] = t[j][i] * tt[j][i] end
    end
    assert(close(cm, e))
    local sink = mat(m)
    local r = transpose(m, sink)
    assert(same(r, sink) and close(sink, mtrans(t)))
    r = inverse(m, sink)
    assert(same(r, sink) and close(sink, minv(t)))
    r = matrixCompMult(m, m, sink)
    assert(same(r, sink) and sink == matrixCompMult(m, m))
  end
  check("unexpected", matrixCompMult, mat2(), mat3())
  check("unexpected", transpose, vec2())
  check("unexpected", determinant, vec2())
  check("unexpected", inverse, "x")
  assert(inverse(vec2(2, 4)) == vec2(0.5, 0.25) and inverse(4) == 0.25 and inverse(0.5) == 2)
  local q = quat(0.5, 0.1, -0.3, 0.2)
  local nq = 0.25 + 0.01 + 0.09 + 0.04
  assert(close(inverse(q), {0.5 / nq, -0.1 / nq, 0.3 / nq, -0.2 / nq}))

  -- outerProduct(c, r) = c * transpose(r)
  for _, n in ipairs{2, 3, 4} do
    local c, r = {1, 2, 3, 4}, {-1, 0.5, 2, 3}
    local vc, vr = vec(table.unpack(c, 1, n)), vec(table.unpack(r, 1, n))
    local e = {}
    for j = 1, n do
      e[j] = {}
      for i = 1, n do e[j][i] = c[i] * r[j] end
    end
    local op = outerProduct(vc, vr)
    assert(#op == n and close(op, e))
    local sink = mat(vec(table.unpack({1, 1, 1, 1}, 1, n)))
    assert(same(outerProduct(vc, vr, sink), sink) and close(sink, e))
  end
  check("unexpected", outerProduct, vec2(), vec3())
end

-- relational functions
do
  assert(lessThan(1, 2) == true and lessThan(2, 1) == false and lessThan(1.5, 2) and not lessThan(2, 1.5))
  assert(lessThan(1, 1) == false and lessThan(1.5, 1.5) == false)
  assert(lessThanEqual(2, 2) == true and lessThanEqual(3, 2) == false and lessThanEqual(1.5, 2) and lessThanEqual(1.5, 1.5))
  assert(greaterThan(3, 2) == true and greaterThan(2, 2) == false and greaterThan(2.5, 2) and not greaterThan(2, 2.0))
  assert(greaterThanEqual(2, 2) == true and greaterThanEqual(1, 2) == false and greaterThanEqual(2.0, 2))
  local v = vec3(1, 2, 3)
  assert(lessThan(v, 2) == vec3(1, 0, 0) and lessThanEqual(v, 2) == vec3(1, 1, 0))
  assert(greaterThan(v, 2) == vec3(0, 0, 1) and greaterThanEqual(v, 2) == vec3(0, 1, 1))
  assert(lessThanEqual(vec2(1, 2), vec2(1, 1)) == vec2(1, 0) and greaterThan(vec2(1, 2), vec2(1, 1)) == vec2(0, 1))
  assert(greaterThanEqual(vec4(1, 2, 3, 4), vec4(2, 2, 2, 2)) == vec4(0, 1, 1, 1))
  check("unexpected", lessThan, "a", 1)
  check("unexpected", greaterThanEqual, vec2(), vec3())

  assert(equal(quat(), quat()) == vec4(1, 1, 1, 1) and equal(quat(), quat(1, 0, 0, 1)) == vec4(1, 1, 0, 1))
  assert(notEqual(quat(), quat(0, 1, 0, 0)) == vec4(1, 0, 0, 1) and notEqual(vec2(1, 2), vec2(1, 3)) == vec2(0, 1))
  local a2 = mat2(vec2(1, 2), vec2(3, 4))
  local b2 = mat2(vec2(1, 2), vec2(3, 5))
  assert(equal(a2, b2) == vec2(1, 0) and notEqual(a2, b2) == vec2(0, 1))
  assert(equal(mat3(), mat3(vec3(1, 0, 0), vec3(0, 2, 0), vec3(0, 0, 1))) == vec3(1, 0, 1))
  assert(notEqual(mat3(), mat3(vec3(1, 0, 0), vec3(0, 2, 0), vec3(0, 0, 1))) == vec3(0, 1, 0))
  local b4 = mat4()
  b4[4] = vec4(1, 0, 0, 1)
  assert(equal(mat4(), b4) == vec4(1, 1, 1, 0) and notEqual(mat4(), b4) == vec4(0, 0, 0, 1))
  assert(equal(1, 1.0) and not equal(1, 2) and equal("a", "a") and not equal("a", "b") and not equal(vec2(), vec3()))
  assert(notEqual(1, 2) and not notEqual(2, 2.0) and notEqual("a", "b") and notEqual(vec2(), vec3()))

  assert(not_(true) == false and not_(false) == true and not_(nil) == true)
  assert(not_(0) == true and not_(3) == false and not_(0.0) == true and not_(2.5) == false)
  assert(not_(vec3(0, 1, 0)) == vec3(1, 0, 1) and not_(vec4(0, 0, 2, -1)) == vec4(1, 1, 0, 0))
  check("unexpected", not_, "x")
  for _, c in ipairs{
      {false, false, false}, {true, true, true}, {0, false, false}, {3, true, true},
      {0.0, false, false}, {0.5, true, true}, {vec2(0, 0), false, false}, {vec2(0, 1), true, false},
      {vec3(1, 1, 1), true, true}, {vec3(0, 0, 1), true, false}, {vec4(0, 0, 0, 0), false, false},
      {vec4(1, 1, 1, 0), true, false}, {vec4(1, 2, 3, 4), true, true},
      {quat(0, 0, 0, 0), false, false}, {quat(1, 0, 0, 0), true, false}, {quat(1, 1, 1, 1), true, true},
      {"x", true, true}, {{}, true, true}, {nil, false, false}} do
    assert(any(c[1]) == c[2] and all(c[1]) == c[3])
  end
  assert(any() == false and all() == false)
end

-- integer functions
do
  local function rev (x)  -- reverse the 64 bits of x
    local r = 0
    for i = 0, 63 do
      if (x >> i) & 1 ~= 0 then r = r | (1 << (63 - i)) end
    end
    return r
  end
  local function pop (x)
    local n = 0
    for i = 0, 63 do n = n + ((x >> i) & 1) end
    return n
  end
  for _, x in ipairs{0, 1, 2, 7, 0x0F, 0x5555, 0xABCDEF, -1, math.mininteger, math.maxinteger, -12345} do
    assert(bitfieldReverse(x) == rev(x) and bitCount(x) == pop(x))
  end
  assert(bitfieldExtract(0xABCD, 4, 8) == 0xBC and bitfieldExtract(-1, 0, 64) == -1)
  assert(bitfieldExtract(-1, 60, 8) == 0xF and bitfieldExtract(0xFF, 64, 4) == 0)
  assert(bitfieldInsert(0xFFFF, 0, 4, 8) == 0xF00F and bitfieldInsert(0, 0xF, 60, 8) == 0xF << 60)
  assert(bitfieldInsert(5, 1, 64, 1) == 5 and bitfieldInsert(0, -1, 0, 64) == -1)
  assert(bitfieldInsert(0, 0x1FF, 8, 4) == 0xF00)
  assert(findLSB(0) == -1 and findLSB(12) == 2 and findLSB(1) == 0 and findLSB(math.mininteger) == 63)
  assert(findMSB(0) == -1 and findMSB(1) == 0 and findMSB(0x80) == 7 and findMSB(math.maxinteger) == 62)
  check("number expected", bitCount, "x")
  check("number has no integer representation", bitfieldExtract, 1.5, 0, 1)
end

-- glm extensions
do
  assert(glm.approx(mat2(1), mat2(vec2(1, 0), vec2(0, 1.5)), 0.1) == vec2(1, 0))
  assert(glm.approx(mat3(), mat3(2), 0.5) == vec3(0, 0, 0) and glm.approx(mat3(), mat3(1.25), 0.5) == vec3(1, 1, 1))
  assert(glm.approx(mat4(), mat4(1.00001), 1e-3) == vec4(1, 1, 1, 1))
  assert(glm.approx(quat(), quat(1, 0, 0, 0.5), 0.1) == vec4(1, 1, 0, 1))
  assert(glm.approx(1, 3, 2) and not glm.approx(1, 4, 2) and glm.approx(1.0, 1.5, 0.6) and not glm.approx(1, 2))
  check("unexpected", glm.approx, "a", "b")
  assert(close(glm.angle(vec3(1, 0, 0), vec3(0, 2, 0)), math.pi / 2))
  assert(close(glm.angle(vec2(1, 0), vec2(1, 1)), math.pi / 4))
  assert(close(glm.angle(vec2(2, 0), vec2(-1, 1)), 3 * math.pi / 4))
  assert(close(glm.angle(vec3(0, 3, 0), vec3(1, 1, 0)), math.pi / 4))
  assert(close(glm.angle(vec3(1, 0, 0), vec3(-3, 0, 0)), math.pi))
  check("unexpected", glm.angle, 1)
  check("unexpected", glm.axis, vec3())
  for _, c in ipairs{{vec3(1, 0, 0), vec3(0, 1, 0)}, {vec3(0, 0, 1), vec3(0, 1, 0)},
                     {vec3(0, -1, 0), vec3(1, 0, 0)}} do
    local q = glm.quat_for(c[1], c[2])
    assert(close(q * vec3(0, 0, -1), c[1]) and close(q * vec3(0, 1, 0), c[2]) and close(#q, 1))
  end
  check("unexpected", glm.quat_for, vec3(), 1)
  assert(close(glm.slerp(vec3(1, 0, 0), vec3(0, 1, 0), 0.5), {S2, S2, 0}))
  assert(close(glm.slerp(vec3(1, 0, 0), vec3(0, 0, 1), 1 / 3), {math.cos(math.pi / 6), 0, math.sin(math.pi / 6)}))
  assert(close(glm.slerp(vec3(1, 0, 0), vec3(1, 0, 0), 0.5), {1, 0, 0}))
  check("unexpected", glm.slerp, 1, 2, 3)

  local base4 = {{1, 2, 0, 0}, {0, 1, 0, 0}, {0, 0, 2, 0}, {3, 0, 1, 1}}
  local b4 = mat4(vec4(1, 2, 0, 0), vec4(0, 1, 0, 0), vec4(0, 0, 2, 0), vec4(3, 0, 1, 1))
  local base3 = {{1, 2, 0}, {0, 1, 0}, {3, 0, 1}}
  local b3 = mat3(vec3(1, 2, 0), vec3(0, 1, 0), vec3(3, 0, 1))
  local T4 = {{1, 0, 0, 0}, {0, 1, 0, 0}, {0, 0, 1, 0}, {1, 2, 3, 1}}
  assert(close(glm.translate(b4, vec3(1, 2, 3)), mmul(base4, T4)))
  assert(close(glm.translate(b3, vec2(2, 3)), mmul(base3, {{1, 0, 0}, {0, 1, 0}, {2, 3, 1}})))
  local S4 = {{1, 0, 0, 0}, {0, 2, 0, 0}, {0, 0, 3, 0}, {0, 0, 0, 1}}
  assert(close(glm.scale(b4, vec3(1, 2, 3)), mmul(base4, S4)))
  assert(close(glm.scale(b3, vec2(2, 3)), mmul(base3, {{2, 0, 0}, {0, 3, 0}, {0, 0, 1}})))
  local sink = mat4(5)
  assert(same(glm.translate(mat4(), vec3(1, 2, 3), sink), sink) and close(sink, T4))
  check("unexpected", glm.translate, mat2(), vec2())
  check("unexpected", glm.scale, mat4(), vec2())
  local ang = 0.7
  local tq = qaxis(ang, 1, 2, 2)
  assert(close(glm.rotate(b4, ang, vec3(1, 2, 2)), mmul(base4, hom(qmat(tq)))))
  assert(close(glm.rotate(quat(0.5, 0.5, 0.5, 0.5), ang, vec3(1, 2, 2)), qmul({0.5, 0.5, 0.5, 0.5}, tq)))
  local c, s = math.cos(ang), math.sin(ang)
  assert(close(glm.rotate(b3, ang), mmul(base3, {{c, s, 0}, {-s, c, 0}, {0, 0, 1}})))
  local rm = mat3()  -- the sink may be the source
  assert(same(glm.rotate(rm, ang, rm), rm) and close(rm, {{c, s, 0}, {-s, c, 0}, {0, 0, 1}}))
  assert(close(glm.rotate(vec2(2, 1), ang), {2 * c - s, 2 * s + c}))
  check("unexpected", glm.rotate, 1)

  local l, r, b, t, n, f = -1, 2, -0.5, 1.5, 0.5, 10
  assert(close(glm.frustum(l, r, b, t, n, f), {{2 * n / (r - l), 0, 0, 0}, {0, 2 * n / (t - b), 0, 0},
                {(r + l) / (r - l), (t + b) / (t - b), -(f + n) / (f - n), -1}, {0, 0, -2 * f * n / (f - n), 0}}))
  assert(close(glm.ortho(l, r, b, t, n, f), {{2 / (r - l), 0, 0, 0}, {0, 2 / (t - b), 0, 0},
                {0, 0, -2 / (f - n), 0}, {-(r + l) / (r - l), -(t + b) / (t - b), -(f + n) / (f - n), 1}}))
  local fovy, aspect = 1.2, 1.5
  local ct = 1 / math.tan(fovy / 2)
  local P = {{ct / aspect, 0, 0, 0}, {0, ct, 0, 0},
             {0, 0, -(f + n) / (f - n), -1}, {0, 0, -2 * f * n / (f - n), 0}}
  assert(close(glm.perspective(fovy, aspect, n, f), P))
  sink = mat4()
  assert(same(glm.perspective(fovy, aspect, n, f, sink), sink) and close(sink, P))
  check("invalid plane", glm.frustum, -1, 1, -1, 1, 1, 1)
  check("invalid plane", glm.ortho, -1, 1, -1, 1, 1, 1)
  check("invalid plane", glm.perspective, 1, 1, 1, 1)
  check("number expected", glm.perspective, 1, 1, 1)

  local vp = {10, 20, 640, 480}
  local obj = {0.5, -0.25, -3}
  local clip = mvmul(P, {obj[1], obj[2], obj[3], 1})
  local win = {vp[1] + vp[3] * (clip[1] / clip[4] + 1) / 2, vp[2] + vp[4] * (clip[2] / clip[4] + 1) / 2,
               (clip[3] / clip[4] + 1) / 2}
  local pm = glm.perspective(fovy, aspect, n, f)
  local w = glm.project(vec3(table.unpack(obj)), pm, vec4(table.unpack(vp)))
  assert(close(w, win, 1e-4) and close(glm.unproject(w, pm, vec4(table.unpack(vp))), obj, 1e-4))
  assert(close(glm.project(vec3(2, 3, 4), vec3(0, 2, 0)), {0, 3, 0}))
  assert(close(glm.project(vec3(1, 1, 0), vec3(1, 1, 1)), {2 / 3, 2 / 3, 2 / 3}))
  check("unexpected", glm.project, 1)
  check("unexpected", glm.unproject, vec3(), mat4())

  -- lookat: rows s, u, -f with f = normalize(center - eye), s = normalize(f x up), u = s x f
  local eye, center, up = {1, 2, 3}, {-2, 0.5, 1}, {0, 1, 0}
  local fw = vnorm({center[1] - eye[1], center[2] - eye[2], center[3] - eye[3]})
  local sd = vnorm(vcross(fw, up))
  local u = vcross(sd, fw)
  local V = {{sd[1], u[1], -fw[1], 0}, {sd[2], u[2], -fw[2], 0}, {sd[3], u[3], -fw[3], 0},
             {-vdot(sd, eye), -vdot(u, eye), vdot(fw, eye), 1}}
  local ve = vec3(table.unpack(eye))
  assert(close(glm.lookat(ve, vec3(table.unpack(center)), vec3(table.unpack(up))), V))
  local o = quat(0.5, 0.5, 0.5, 0.5)
  local R = qmat({0.5, 0.5, 0.5, 0.5})
  local Q = mtrans(hom(R))
  Q[4] = {-vdot(R[1], eye), -vdot(R[2], eye), -vdot(R[3], eye), 1}
  assert(close(glm.lookat(ve, o), Q))
  assert(close(glm.lookat(ve, o), glm.lookat(ve, ve + o * vec3(0, 0, -1), o * vec3(0, 1, 0))))
  check("unexpected", glm.lookat, vec3(), 1)

  -- billboard: columns s, u, f, pos with f = normalize(pos - eye), s = normalize(up x f), u = f x s
  local pos, cam = {1, 0, -2}, {4, 1, 2}
  local bf = vnorm({pos[1] - cam[1], pos[2] - cam[2], pos[3] - cam[3]})
  local bs = vnorm(vcross(up, bf))
  local bu = vcross(bf, bs)
  local B = {{bs[1], bs[2], bs[3], 0}, {bu[1], bu[2], bu[3], 0}, {bf[1], bf[2], bf[3], 0},
             {pos[1], pos[2], pos[3], 1}}
  local vpos = vec3(table.unpack(pos))
  assert(close(glm.billboard(vpos, vec3(table.unpack(cam)), vec3(0, 1, 0), vec3(0, 0, 1)), B))
  local bb = glm.billboard(vpos, vpos, vec3(0, 1, 0), vec3(0, 0, 1))
  assert(close(bb, {{-1, 0, 0, 0}, {0, 1, 0, 0}, {0, 0, -1, 0}, {pos[1], pos[2], pos[3], 1}}))
  check("unexpected", glm.billboard, vec3(), vec3(), vec3())

  local tr, sc = {1, -2, 3}, {2, 0.5, 3}
  local C = hom(qmat(tq))
  for j = 1, 3 do
    for i = 1, 3 do C[j][i] = C[j][i] * sc[j] end
  end
  C[4] = {tr[1], tr[2], tr[3], 1}
  local cq = quat(table.unpack(tq))
  local cm = glm.compose(vec3(table.unpack(tr)), cq, vec3(table.unpack(sc)))
  assert(close(cm, C))
  local dt, dr, ds = glm.decompose(cm)
  assert(close(dt, tr) and close(ds, sc) and close(dr * vec3(1, 2, 3), qrot(tq, {1, 2, 3})))
  check("unexpected", glm.compose, vec3(), vec3(), vec3())
  check("unexpected", glm.decompose, mat3())

  -- euler angles: intrinsic "abc" is qa * qb * qc, extrinsic the reverse
  local e = {0.3, -0.5, 0.7}
  local axes = {x = {1, 0, 0}, y = {0, 1, 0}, z = {0, 0, 1}}
  for _, order in ipairs{"xyz", "xzy", "yxz", "yzx", "zxy", "zyx"} do
    local qs = {}
    for i = 1, 3 do
      local a = order:sub(i, i)
      qs[i] = qaxis(e[(a == "x") and 1 or (a == "y") and 2 or 3], table.unpack(axes[a]))
    end
    local intr = qmul(qmul(qs[1], qs[2]), qs[3])
    local extr = qmul(qmul(qs[3], qs[2]), qs[1])
    local qi = glm.from_euler(vec3(table.unpack(e)), order)
    local qe = glm.from_euler(vec3(table.unpack(e)), order, true)
    assert(close(qi, intr) and close(qe, extr), order)
    assert(close(glm.to_euler(qi, order), e) and close(glm.to_euler(qe, order, true), e), order)
    assert(close(glm.to_euler(mat4(qi), order), e) and close(glm.to_euler(mat3(qi), order), e), order)
  end
  check("invalid axis order", glm.from_euler, vec3(), "xy")
  check("invalid axis order", glm.to_euler, quat(), 1)
  check("unexpected", glm.to_euler, vec3(), "xyz")
end

-- operators on vectors, quaternions and matrices
do
  local t2 = {{1, 2}, {3, 4}}
  local t3 = {{2, -1, 0}, {1, 3, 2}, {0, 1, 4}}
  local t4 = {{1, 0, 2, -1}, {3, 0, 0, 5}, {2, 1, 4, -3}, {1, 0, 5, 0}}
  local ms = {mat2(vec2(1, 2), vec2(3, 4)),
              mat3(vec3(2, -1, 0), vec3(1, 3, 2), vec3(0, 1, 4)),
              mat4(vec4(1, 0, 2, -1), vec4(3, 0, 0, 5), vec4(2, 1, 4, -3), vec4(1, 0, 5, 0))}
  local ts = {t2, t3, t4}
  local vs = {{0.5, -2}, {0.5, -2, 3}, {0.5, -2, 3, 1.5}}
  local function map (t, f)  -- apply f to every element of the columns of t
    local r = {}
    for j = 1, #t do
      r[j] = {}
      for i = 1, #t[j] do r[j][i] = f(t[j][i], i, j) end
    end
    return r
  end
  for k = 1, 3 do
    local n, m, t, tv = k + 1, ms[k], ts[k], vs[k]
    local v = vec(table.unpack(tv))
    local m2 = m * 2
    local function add (a) return map(t, function (x, i) return x + a[i] end) end
    local function sub (a) return map(t, function (x, i) return x - a[i] end) end
    local function vsub (a) return map(t, function (x, i) return a[i] - x end) end
    local h, c15 = 1.5, {}
    for i = 1, n do c15[i] = 1.5 end
    assert(close(m + 1.5, add(c15)) and close(h + m, add(c15)))
    assert(close(m - 1.5, sub(c15)) and close(h - m, vsub(c15)))
    assert(close(m + 1, map(t, function (x) return x + 1 end)) and close(m - 1, map(t, function (x) return x - 1 end)))
    assert(close(m + v, add(tv)) and close(v + m, add(tv)) and close(m - v, sub(tv)) and close(v - m, vsub(tv)))
    assert(close(m + m2, map(t, function (x) return 3 * x end)) and close(m2 - m, t))
    assert(close(-m, map(t, function (x) return -x end)) and close(m * 2, map(t, function (x) return 2 * x end)))
    local half = map(t, function (x) return x / 2 end)
    assert(close(m * 0.5, half) and close(m / 2, half))
    assert(close(h / m, map(t, function (x) return h / x end)) and close(h * m, map(t, function (x) return h * x end)))
    assert(close(m * v, mvmul(t, tv)) and close(v * m, vmmul(tv, t)))
    local mt = transpose(m)  -- (m and mt do not commute)
    assert(close(m * mt, mmul(t, mtrans(t))) and close(mt / m, mmul(mtrans(t), minv(t))))
    assert(close(m / v, mvmul(minv(t), tv)) and close(v / m, vmmul(tv, minv(t))))
    local other = (k == 1) and mat3() or mat2()
    local ov = (k == 1) and vec3() or vec2()
    check("attempt to add", function () return m + other end)
    check("attempt to sub", function () return m - ov end)
    check("attempt to sub", function () return ov - m end)
    check("attempt to mul", function () return m * ov end)
    check("attempt to mul", function () return ov * m end)
    check("attempt to div", function () return m / ov end)
    check("attempt to div", function () return ov / m end)
    check("attempt to div", function () return m / other end)
    check("attempt to idiv", function () return m // 2 end)
    check("attempt to mod", function () return m % 2 end)
    check("attempt to pow", function () return m ^ 2 end)
  end
  local m4 = ms[3]
  assert(close(m4 * vec3(1, 2, 3), {14, 3, 19}))
  assert(close(ms[1] / 0, {{1/0, 1/0}, {1/0, 1/0}}))
  local tq = qaxis(1.1, 1, -1, 2)
  local q = quat(table.unpack(tq))
  assert(close(m4 * q, mmul(t4, hom(qmat(tq)))) and close(m4 / q, mmul(t4, hom(qmat(qconj(tq))))))
  check("attempt to mul", function () return m4 * vec2() end)

  local a3, a4 = {1, -2, 0.5}, {1, -2, 0.5, 7}
  local v3, v4 = vec3(table.unpack(a3)), vec4(table.unpack(a4))
  local function w (r, last) r[4] = last; return r end
  assert(close(q * v3, qrot(tq, a3)) and close(q * v4, w(qrot(tq, a3), 7)))
  assert(close(v3 * q, qrot(qconj(tq), a3)) and close(v4 * q, w(qrot(qconj(tq), a3), 7)))
  assert(close(v3 / q, qrot(qconj(tq), a3)) and close(v4 / q, w(qrot(qconj(tq), a3), 7)))
  local p = quat(0.5, 1, -1, 2)
  local tp = {0.5, 1, -1, 2}
  local np = vdot(tp, tp)
  assert(close(q * p, qmul(tq, tp)) and close(p / q, qmul(tp, qconj(tq))))
  assert(close(q / p, qmul(tq, {tp[1] / np, -tp[2] / np, -tp[3] / np, -tp[4] / np})))
  assert(q * 2 == quat(2 * tq[1], 2 * tq[2], 2 * tq[3], 2 * tq[4]) and close(p * 0.5, {0.25, 0.5, -0.5, 1}))
  assert(close(p / 2, {0.25, 0.5, -0.5, 1}) and p / 0 == quat())
  assert(close(q ^ 3, qmul(qmul(tq, tq), tq)) and q ^ 0 == quat())
  check("attempt to mul", function () return q * vec2() end)
  check("attempt to div", function () return q / vec3() end)
  check("attempt to div", function () return vec2() / q end)
  check("attempt to pow", function () return q ^ q end)
  check("attempt to pow", function () return 2 ^ q end)

  assert(vec3(7, 8, 9) // vec3(2, 3, 4) == vec3(3, 2, 2) and vec2(-7, 7) // 2 == vec2(-4, 3))
  assert(vec2(2, 3) ^ vec2(3, 2) == vec2(8, 9) and 2 ^ vec3(1, 2, 3) == vec3(2, 4, 8))
  assert(close(vec3(2, 3, 4) ^ 0.5, {math.sqrt(2), math.sqrt(3), 2}))
  assert(vec3(1, 2, 3) - 0.5 == vec3(0.5, 1.5, 2.5) and vec3(1, 2, 3) * 1.5 == vec3(1.5, 3, 4.5))
  assert(vec3(5, 6, 7) % 2.5 == vec3(0, 1, 2) and vec3(5, 6, 7) // 2.5 == vec3(2, 2, 2))
  assert(close(vec3(5, 6, 7) / 2.5, {2, 2.4, 2.8}) and 2.5 / vec2(1, 2) == vec2(2.5, 1.25))
  assert(vec2(1, 2) * vec2(3, 4) == vec2(3, 8) and vec2(3, 8) / vec2(3, 4) == vec2(1, 2))
  local h, a, b = 1.5, vec3(1, 2, 3), vec3(0.5, 4, -1)
  assert(a - b == vec3(0.5, -2, 4) and h + a == vec3(2.5, 3.5, 4.5) and h - a == vec3(0.5, -0.5, -1.5))
  assert(h * a == vec3(1.5, 3, 4.5) and a + h == vec3(2.5, 3.5, 4.5) and a * h == h * a)
  check("attempt to idiv", function () return vec2() // "x" end)
  check("attempt to idiv", function () return vec2() // vec3() end)
  check("attempt to mod", function () return vec2() % {} end)
  check("attempt to pow", function () return vec2() ^ {} end)
  check("attempt to sub", function () return vec2() - {} end)
  check("attempt to mul", function () return vec2() * {} end)
  check("attempt to add", function () return {} + vec2() end)
  check("attempt to sub", function () return {} - vec2() end)
  check("attempt to mul", function () return {} * vec2() end)
  check("attempt to div", function () return {} / vec2() end)
  check("attempt to add", function () return vec2() + mat3() end)
  check("attempt to bnot", function () return ~mat2() end)
  local q4 = quat(1, 2, 3, 4)  -- bitwise operators reject quaternions
  check("attempt to bnot", function () return ~q4 end)
  check("attempt to band a quat and number", function () return q4 & 1 end)
  check("attempt to bor a quat and number", function () return q4 | 1 end)
  check("attempt to bxor a quat and number", function () return q4 ~ 1 end)
  check("attempt to shl a quat and number", function () return q4 << 1 end)
  check("attempt to shr a quat and number", function () return q4 >> 1 end)
  check("attempt to shl a number and quat", function () return 1 << q4 end)
  check("attempt to shr", function () return mat2() >> 1 end)
  check("attempt to shl", function () return mat2() << 1 end)
  check("attempt to band", function () return vec2() & {} end)
  check("attempt to band", function () return vec2() & 2^40 end)
  check("attempt to bor", function () return vec2() | 1.5 end)
  check("attempt to bxor", function () return {} ~ vec2() end)
  local n = 6
  assert(vec3(5, 6, 7) & n == vec3(4, 6, 6) and vec3(5, 6, 7) | vec3(8, 1, 0) == vec3(13, 7, 7))
  assert(vec3(5, 6, 7) ~ vec3(1, 1, 1) == vec3(4, 7, 6) and n ~ vec2(3, 5) == vec2(5, 3))
  assert(vec3(5, 6, 7) & 2.0 == vec3(0, 2, 2) and ~vec2(-1, 0) == vec2(0, -1))

  if T then  -- lua_arith reaches the same operations
    local function arith (op, a, b) return T.testC(("arith %s; return 1"):format(op), a, b) end
    local v, m = vec3(1, 2, 3), mat2(vec2(1, 2), vec2(3, 4))
    assert(arith("+", v, 1) == vec3(2, 3, 4) and arith("-", v, 1) == vec3(0, 1, 2))
    assert(arith("*", v, 2) == vec3(2, 4, 6) and arith("/", v, 2) == vec3(0.5, 1, 1.5))
    assert(arith("\\", v, 2) == vec3(0, 1, 1) and arith("%", v, 2) == vec3(1, 0, 1) and arith("^", v, 2) == vec3(1, 4, 9))
    assert(arith("&", v, 6) == vec3(0, 2, 2) and arith("|", v, 4) == vec3(5, 6, 7) and arith("~", v, 1) == vec3(0, 3, 2))
    assert(arith("<", v, 1) == vec3(2, 4, 6) and arith(">", v, 1) == vec3(0, 1, 1))
    assert(T.testC("arith _; return 1", v) == -v and T.testC("arith _; return 1", m) == -m)
    assert(T.testC("arith !; return 1", vec2(0, 5)) == vec2(-1, -6) and arith("-", m, m) == mat2(0))
  end
end

print("OK")
