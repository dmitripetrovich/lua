print("testing utf8 helpers")

local function fails (f, ...)
  local ok, err = pcall(f, ...)
  return not ok and err
end


print("testing utf8.sub")

do
  local s = "héllo, 世界!"
  assert(utf8.sub(s, 1) == s)
  assert(utf8.sub(s, 2, 4) == "éll")
  assert(utf8.sub(s, 8, 9) == "世界")
  assert(utf8.sub(s, -3) == "世界!")
  assert(utf8.sub(s, -3, -2) == "世界")
  assert(utf8.sub(s, 0, 1) == "h")
  assert(utf8.sub(s, -100, 2) == "hé")
  assert(utf8.sub(s, 5, 2) == "" and utf8.sub(s, 11) == "" and utf8.sub(s, 1, 0) == "")
  assert(utf8.sub(s, 10, 100) == "!")
  assert(utf8.sub(s, math.mininteger, math.maxinteger) == s)
  assert(utf8.sub("", 1) == "" and utf8.sub("", -1) == "")
  -- the same as string.sub on ASCII
  local a = "abcdef"
  for i = -8, 8 do
    for j = -8, 8 do
      assert(utf8.sub(a, i, j) == string.sub(a, i, j), ("%s %s"):format(i, j))
    end
  end
  -- every character of a mixed string, one at a time
  local n = 0
  for _, c in utf8.codes(s) do
    n = n + 1
    assert(utf8.sub(s, n, n) == utf8.char(c))
  end
  -- invalid UTF-8 anywhere in the string is an error
  assert(fails(utf8.sub, "ab\xffcd", 1, 1):find("invalid UTF%-8 code at byte 3"))
  assert(fails(utf8.sub, "\xed\xa0\x80", 1))  -- a surrogate
  assert(utf8.sub("\xed\xa0\x80x", 2, 2, true) == "x")  -- lax accepts it
  assert(fails(utf8.sub, s))
  assert(fails(utf8.sub, "a\xe4\xb8", 1):find("at byte 2"))  -- cut short
end


print("testing utf8.reverse")

do
  assert(utf8.reverse("abc") == "cba")
  assert(utf8.reverse("añb世") == "世bña")
  assert(utf8.reverse("") == "" and utf8.reverse("x") == "x")
  local s = "héllo, 世界! \u{1F44B}"
  assert(utf8.reverse(utf8.reverse(s)) == s)
  local chars = {}
  for _, c in utf8.codes(s) do table.insert(chars, 1, utf8.char(c)) end
  assert(utf8.reverse(s) == table.concat(chars))
  assert(fails(utf8.reverse, "a\x80"):find("invalid UTF%-8 code at byte 2"))
  assert(utf8.reverse("\xed\xa0\x80a", true) == "a\xed\xa0\x80")
end


print("testing utf8.width")

do
  assert(utf8.width("") == 0 and utf8.width("hello") == 5)
  assert(utf8.width("世界") == 4)
  assert(utf8.width("ｈｉ") == 4)                -- fullwidth forms
  assert(utf8.width("e\u{301}") == 1)            -- a combining accent takes no column
  assert(utf8.width("\u{1F44B}") == 2)           -- emoji are wide
  assert(utf8.width("a\u{200B}b") == 2)          -- zero width space
  assert(utf8.width("\u{AD}") == 1)              -- soft hyphen
  assert(utf8.width("\t\n\0") == 0)              -- controls take no column
  assert(utf8.width("\u{1100}\u{1161}\u{11A8}") == 2)  -- Hangul jamo join into one syllable
  assert(utf8.width("\u{302A}") == 0)            -- a wide combining mark is still zero
  assert(utf8.width("\u{20000}") == 2 and utf8.width("\u{2FFF0}") == 2)  -- CJK planes
  -- code points
  assert(utf8.width(0x41) == 1 and utf8.width(0x4E16) == 2 and utf8.width(0x301) == 0)
  assert(utf8.width(0x7FFFFFFF) == 1)            -- beyond Unicode: one column
  assert(fails(utf8.width, -1) and fails(utf8.width, 0x80000000))
  -- invalid UTF-8
  assert(fails(utf8.width, "ab\xff"):find("at byte 3"))
  assert(fails(utf8.width, "\xed\xa0\x80"))
  assert(utf8.width("\xed\xa0\x80", true) == 1)
  -- the edges of the ranges
  local edges = {
    [0x1F] = 0, [0x20] = 1, [0x7E] = 1, [0x7F] = 0, [0x9F] = 0, [0xA0] = 1,
    [0x2FF] = 1, [0x300] = 0, [0x36F] = 0, [0x370] = 1,
    [0x10FF] = 1, [0x1100] = 2, [0x115F] = 2, [0x1160] = 0, [0x11FF] = 0, [0x1200] = 1,
    [0x200A] = 1, [0x200B] = 0, [0x200F] = 0, [0x2010] = 1,
    [0x3000] = 2, [0xFE0F] = 0, [0xFF60] = 2, [0xFF61] = 1,  -- halfwidth forms are narrow
    [0xD7A3] = 2, [0xD7B0] = 0, [0xD7FF] = 0,
    [0x1F1E6] = 1,  -- regional indicators are neutral
    [0x3FFFD] = 2, [0x3FFFE] = 1, [0xE0100] = 0, [0xE01EF] = 0, [0xE01F0] = 1,
  }
  for cp, w in pairs(edges) do
    assert(utf8.width(cp) == w, string.format("U+%04X", cp))
  end
  -- strings and code points agree
  for _, cp in ipairs({ 0x20, 0x7E, 0xA0, 0x300, 0x1160, 0x3000, 0xFF01, 0x1F600, 0xE0001, 0x10FFFF }) do
    assert(utf8.width(cp) == utf8.width(utf8.char(cp)), cp)
  end
end

print("OK")
