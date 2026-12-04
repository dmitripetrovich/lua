/*
** $Id: lutf8lib.c $
** Standard library for UTF-8 manipulation
** See Copyright Notice in lua.h
*/

#define lutf8lib_c
#define LUA_LIB

#include "lprefix.h"


#include <limits.h>
#include <stdlib.h>
#include <string.h>

#include "lua.h"

#include "lauxlib.h"
#include "lualib.h"
#include "llimits.h"


#define MAXUNICODE	0x10FFFFu

#define MAXUTF		0x7FFFFFFFu


#define MSGInvalid	"invalid UTF-8 code"


#define iscont(c)	(((c) & 0xC0) == 0x80)
#define iscontp(p)	iscont(*(p))


/* from strlib */
/* translate a relative string position: negative means back from end */
static lua_Integer u_posrelat (lua_Integer pos, size_t len) {
  if (pos >= 0) return pos;
  else if (0u - (size_t)pos > len) return 0;
  else return (lua_Integer)len + pos + 1;
}


/*
** Decode one UTF-8 sequence, returning NULL if byte sequence is
** invalid.  The array 'limits' stores the minimum value for each
** sequence length, to check for overlong representations. Its first
** entry forces an error for non-ASCII bytes with no continuation
** bytes (count == 0).
*/
static const char *utf8_decode (const char *s, l_uint32 *val, int strict) {
  static const l_uint32 limits[] = {~(l_uint32)0, 0x80, 0x800, 0x10000u, 0x200000u, 0x4000000u};
  unsigned int c = (unsigned char)s[0];
  l_uint32 res = 0;  /* final result */
  if (c < 0x80)  /* ASCII? */
    res = c;
  else if (c >= 0xfe)  /* c >= 1111 1110b ? */
    return NULL;  /* would need six or more continuation bytes */
  else {
    int count = 0;  /* to count number of continuation bytes */
    for (; c & 0x40; c <<= 1) {  /* while it needs continuation bytes... */
      unsigned int cc = (unsigned char)s[++count];  /* read next byte */
      if (!iscont(cc))  /* not a continuation byte? */
        return NULL;  /* invalid byte sequence */
      res = (res << 6) | (cc & 0x3F);  /* add lower 6 bits from cont. byte */
    }
    lua_assert(count <= 5);
    res |= ((l_uint32)(c & 0x7F) << (count * 5));  /* add first byte */
    if (res > MAXUTF || res < limits[count])
      return NULL;  /* invalid byte sequence */
    s += count;  /* skip continuation bytes read */
  }
  if (strict) {
    /* check for invalid code points; too large or surrogates */
    if (res > MAXUNICODE || (0xD800u <= res && res <= 0xDFFFu))
      return NULL;
  }
  if (val) *val = res;
  return s + 1;  /* +1 to include first byte */
}


/*
** utf8len(s [, i [, j [, lax]]]) --> number of characters that
** start in the range [i,j], or nil + current position if 's' is not
** well formed in that interval
*/
static int utflen (lua_State *L) {
  lua_Integer n = 0;  /* counter for the number of characters */
  size_t len;  /* string length in bytes */
  const char *s = luaL_checklstring(L, 1, &len);
  lua_Integer posi = u_posrelat(luaL_optinteger(L, 2, 1), len);
  lua_Integer posj = u_posrelat(luaL_optinteger(L, 3, -1), len);
  int lax = lua_toboolean(L, 4);
  size_t steps = 0;  /* charged as the loop goes, so a huge string can't outrun the budget */
  luaL_argcheck(L, 1 <= posi && --posi <= (lua_Integer)len, 2, "initial position out of bounds");
  luaL_argcheck(L, --posj < (lua_Integer)len, 3, "final position out of bounds");
  while (posi <= posj) {
    const char *s1 = utf8_decode(s + posi, NULL, !lax);
    if (s1 == NULL) {  /* conversion error? */
      luaL_pushfail(L);  /* return fail ... */
      lua_pushinteger(L, posi + 1);  /* ... and current position */
      return 2;
    }
    posi = ct_diff2S(s1 - s);
    n++;
    luaL_hooksteps(L, &steps, 1);
  }
  luaL_checkhook(L, steps);
  lua_pushinteger(L, n);
  return 1;
}


/*
** codepoint(s, [i, [j [, lax]]]) -> returns codepoints for all
** characters that start in the range [i,j]
*/
static int codepoint (lua_State *L) {
  size_t len;
  const char *s = luaL_checklstring(L, 1, &len);
  lua_Integer posi = u_posrelat(luaL_optinteger(L, 2, 1), len);
  lua_Integer pose = u_posrelat(luaL_optinteger(L, 3, posi), len);
  int lax = lua_toboolean(L, 4);
  int n;
  const char *se;
  luaL_argcheck(L, posi >= 1, 2, "out of bounds");
  luaL_argcheck(L, pose <= (lua_Integer)len, 3, "out of bounds");
  if (posi > pose) return 0;  /* empty interval; return no values */
  if (pose - posi >= INT_MAX)  /* (lua_Integer -> int) overflow? */
    return luaL_error(L, "string slice too long");
  n = (int)(pose -  posi) + 1;  /* upper bound for number of returns */
  luaL_checkstack(L, n, "string slice too long");
  n = 0;  /* count the number of returns */
  se = s + pose;  /* string end */
  for (s += posi - 1; s < se;) {
    l_uint32 code;
    s = utf8_decode(s, &code, !lax);
    if (s == NULL)
      return luaL_error(L, MSGInvalid);
    lua_pushinteger(L, l_castU2S(code));
    n++;
  }
  luaL_checkhook(L, (lua_Unsigned)n);
  return n;
}


static void pushutfchar (lua_State *L, int arg) {
  lua_Unsigned code = (lua_Unsigned)luaL_checkinteger(L, arg);
  luaL_argcheck(L, code <= MAXUTF, arg, "value out of range");
  lua_pushfstring(L, "%U", cast(unsigned long, code));
}


/*
** utfchar(n1, n2, ...)  -> char(n1)..char(n2)...
*/
static int utfchar (lua_State *L) {
  int n = lua_gettop(L);  /* number of arguments */
  if (n == 1)  /* optimize common case of single char */
    pushutfchar(L, 1);
  else {
    int i;
    luaL_Buffer b;
    luaL_buffinit(L, &b);
    for (i = 1; i <= n; i++) {
      pushutfchar(L, i);
      luaL_addvalue(&b);
    }
    luaL_checkhook(L, luaL_bufflen(&b));
    luaL_pushresult(&b);
  }
  return 1;
}


/*
** offset(s, n, [i])  -> indices where n-th character counting from
**   position 'i' starts and ends; 0 means character at 'i'.
*/
static int byteoffset (lua_State *L) {
  size_t len;
  const char *s = luaL_checklstring(L, 1, &len);
  lua_Integer n  = luaL_checkinteger(L, 2);
  lua_Integer posi = (n >= 0) ? 1 : cast_st2S(len) + 1;
  size_t steps = 0;
  posi = u_posrelat(luaL_optinteger(L, 3, posi), len);
  luaL_argcheck(L, 1 <= posi && --posi <= (lua_Integer)len, 3,
                   "position out of bounds");
  if (n == 0) {
    /* find beginning of current byte sequence */
    while (posi > 0 && iscontp(s + posi)) {
      posi--;
      luaL_hooksteps(L, &steps, 1);
    }
  }
  else {
    if (iscontp(s + posi))
      return luaL_error(L, "initial position is a continuation byte");
    if (n < 0) {
      while (n < 0 && posi > 0) {  /* move back */
        do {  /* find beginning of previous character */
          posi--;
        } while (posi > 0 && iscontp(s + posi));
        n++;
        luaL_hooksteps(L, &steps, 1);
      }
    }
    else {
      n--;  /* do not move for 1st character */
      while (n > 0 && posi < (lua_Integer)len) {
        do {  /* find beginning of next character */
          posi++;
        } while (iscontp(s + posi));  /* (cannot pass final '\0') */
        n--;
        luaL_hooksteps(L, &steps, 1);
      }
    }
  }
  luaL_checkhook(L, steps);
  if (n != 0) {  /* did not find given character? */
    luaL_pushfail(L);
    return 1;
  }
  lua_pushinteger(L, posi + 1);  /* initial position */
  if ((s[posi] & 0x80) != 0) {  /* multi-byte character? */
    if (iscont(s[posi]))
      return luaL_error(L, "initial position is a continuation byte");
    while (iscontp(s + posi + 1))
      posi++;  /* skip to last continuation byte */
  }
  /* else one-byte character: final position is the initial one */
  lua_pushinteger(L, posi + 1);  /* 'posi' now is the final position */
  return 2;
}


#if defined(GRIT_POWER_WOW)
/*
** Number of UTF-16 code units needed for 's[0 .. len-1]', or -1 if it is
** not well-formed UTF-8 (code points beyond the BMP take a surrogate pair)
*/
static lua_Integer utf8_to_utf16_length(lua_State *L, const char *s, size_t len) {
  const char *end = s + len;
  lua_Integer n = 0;
  size_t steps = 0;
  while (s < end) {
    l_uint32 code;
    const char *next = utf8_decode(s, &code, 1);
    if (next == NULL || next > end)
      return -1;
    n += (code > 0xFFFF) ? 2 : 1;
    s = next;
    luaL_hooksteps(L, &steps, 1);
  }
  luaL_checkhook(L, steps);
  return n;
}

/* Simple case folding: ASCII, Latin-1, basic Greek and Cyrillic capitals */
static l_uint32 utf8_fold(l_uint32 c) {
  if ((c >= 'A' && c <= 'Z') || (c >= 0xC0 && c <= 0xDE && c != 0xD7) || (c >= 0x391 && c <= 0x3AB && c != 0x3A2) || (c >= 0x410 && c <= 0x42F))
    return c + 0x20;
  if (c >= 0x400 && c <= 0x40F)
    return c + 0x50;
  return c;
}

/* Decode the code point at 's'; an invalid sequence counts as one byte */
static size_t utf8_foldnext(const char *s, l_uint32 *c) {
  const char *e = utf8_decode(s, c, 0);
  if (e == NULL) {
    *c = (unsigned char)*s;
    return 1;
  }
  *c = utf8_fold(*c);
  return (size_t)(e - s);
}

static int strcmputf8i(lua_State *L) {
  size_t l1 = 0, l2 = 0;
  const char *s1 = luaL_checklstring(L, 1, &l1);
  const char *s2 = luaL_checklstring(L, 2, &l2);
  size_t n1 = 0, n2 = 0;
  size_t steps = 0;
  while (n1 < l1 && n2 < l2) {
    l_uint32 c1, c2;
    n1 += utf8_foldnext(s1 + n1, &c1);
    n2 += utf8_foldnext(s2 + n2, &c2);
    luaL_hooksteps(L, &steps, 1);
    if (c1 != c2) {
      luaL_checkhook(L, steps);
      lua_pushinteger(L, c1 < c2 ? -1 : 1);
      return 1;
    }
  }
  luaL_checkhook(L, steps);
  lua_pushinteger(L, (n1 < l1) ? 1 : ((n2 < l2) ? -1 : 0));
  return 1;
}

/*
** utf16len(s [, i [, j]]) --> number of UTF-16 code units for the
** characters in the range [i,j], or -1 if 's' is not well formed there
*/
static int utf16len (lua_State *L) {
  size_t len;  /* string length in bytes */
  const char *s = luaL_checklstring(L, 1, &len);
  lua_Integer posi = u_posrelat(luaL_optinteger(L, 2, 1), len);
  lua_Integer posj = u_posrelat(luaL_optinteger(L, 3, -1), len);
  luaL_argcheck(L, 1 <= posi && --posi <= (lua_Integer)len, 2, "initial position out of bounds");
  luaL_argcheck(L, --posj < (lua_Integer)len, 3, "final position out of bounds");

  len = (posi <= posj) ? (size_t)(posj - posi + 1) : 0;  /* empty if j < i */
  lua_pushinteger(L, utf8_to_utf16_length(L, s + posi, len));
  return 1;
}
#endif


#if defined(GRIT_POWER_UTF8X)
#include "lutf8width.h"

/* end of the character at 'p', or an error for an invalid sequence */
static const char *utf8_step (lua_State *L, const char *s, const char *p, const char *end, int lax) {
  const char *next = utf8_decode(p, NULL, !lax);
  if (next == NULL || next > end)
    luaL_error(L, "%s at byte %I", MSGInvalid, (LUAI_UACINT)(p - s + 1));
  return next;
}


/*
** utf8.sub(s, i [, j [, lax]]) --> the characters from i to j, counted
** as 'string.sub' counts bytes (negative positions count from the end)
*/
static int utf8sub (lua_State *L) {
  size_t len;
  const char *s = luaL_checklstring(L, 1, &len);
  lua_Integer i = luaL_checkinteger(L, 2);
  lua_Integer j = luaL_optinteger(L, 3, -1);
  int lax = lua_toboolean(L, 4);
  const char *end = s + len, *p, *start;
  lua_Integer n = 0, k;
  size_t steps = 0;
  for (p = s; p < end; p = utf8_step(L, s, p, end, lax)) {
    n++;
    luaL_hooksteps(L, &steps, 1);
  }
  if (i < 0)
    i = (i < -n) ? 1 : n + i + 1;
  else if (i == 0)
    i = 1;
  if (j < 0)
    j = (j < -n) ? 0 : n + j + 1;
  else if (j > n)
    j = n;
  if (i > j) {
    luaL_checkhook(L, steps);
    lua_pushliteral(L, "");
    return 1;
  }
  for (p = s, k = 1; k < i; k++) {
    p = utf8_step(L, s, p, end, lax);
    luaL_hooksteps(L, &steps, 1);
  }
  for (start = p; k <= j; k++) {
    p = utf8_step(L, s, p, end, lax);
    luaL_hooksteps(L, &steps, 1);
  }
  luaL_checkhook(L, steps);
  lua_pushlstring(L, start, (size_t)(p - start));
  return 1;
}


/* utf8.reverse(s [, lax]) --> the characters of 's' in reverse order */
static int utf8reverse (lua_State *L) {
  size_t len;
  const char *s = luaL_checklstring(L, 1, &len);
  int lax = lua_toboolean(L, 2);
  const char *end = s + len, *p = s;
  size_t steps = 0;
  luaL_Buffer b;
  char *out = luaL_buffinitsize(L, &b, len);
  while (p < end) {
    const char *q = utf8_step(L, s, p, end, lax);
    memcpy(out + (len - (size_t)(q - s)), p, (size_t)(q - p));
    p = q;
    luaL_hooksteps(L, &steps, 1);
  }
  luaL_checkhook(L, steps);
  luaL_pushresultsize(&b, len);
  return 1;
}


static int utf8_inranges (const Utf8Range *r, size_t n, l_uint32 c) {
  size_t lo = 0, hi = n;
  while (lo < hi) {
    size_t mid = lo + (hi - lo) / 2;
    if (c < r[mid].first)
      hi = mid;
    else if (c > r[mid].last)
      lo = mid + 1;
    else
      return 1;
  }
  return 0;
}


/* columns a terminal gives code point 'c' */
static int utf8_cpwidth (l_uint32 c) {
  if (c >= 0x20 && c < 0x7F)
    return 1;
  if (utf8_inranges(utf8_zero, sizeof(utf8_zero) / sizeof(utf8_zero[0]), c))
    return 0;
  if (utf8_inranges(utf8_wide, sizeof(utf8_wide) / sizeof(utf8_wide[0]), c))
    return 2;
  return 1;
}


/*
** utf8.width(s [, lax]) or utf8.width(codepoint) --> the columns the
** text takes in a terminal: 2 for wide characters (CJK, emoji), 0 for
** controls, combining marks and other zero-width characters, else 1
*/
static int utf8width (lua_State *L) {
  if (lua_type(L, 1) == LUA_TNUMBER) {
    lua_Unsigned code = (lua_Unsigned)luaL_checkinteger(L, 1);
    luaL_argcheck(L, code <= MAXUTF, 1, "value out of range");
    lua_pushinteger(L, utf8_cpwidth((l_uint32)code));
  }
  else {
    size_t len;
    const char *s = luaL_checklstring(L, 1, &len);
    int lax = lua_toboolean(L, 2);
    const char *end = s + len, *p = s;
    lua_Integer w = 0;
    size_t steps = 0;
    while (p < end) {
      l_uint32 code;
      const char *q = utf8_decode(p, &code, !lax);
      if (q == NULL || q > end)
        return luaL_error(L, "%s at byte %I", MSGInvalid, (LUAI_UACINT)(p - s + 1));
      w += utf8_cpwidth(code);
      p = q;
      luaL_hooksteps(L, &steps, 1);
    }
    luaL_checkhook(L, steps);
    lua_pushinteger(L, w);
  }
  return 1;
}
#endif


static int iter_aux (lua_State *L, int strict) {
  size_t len;
  const char *s = luaL_checklstring(L, 1, &len);
  lua_Unsigned n = (lua_Unsigned)lua_tointeger(L, 2);
  if (n < len) {
    while (iscontp(s + n)) n++;  /* go to next character */
  }
  if (n >= len)  /* (also handles original 'n' being negative) */
    return 0;  /* no more codepoints */
  else {
    l_uint32 code;
    const char *next = utf8_decode(s + n, &code, strict);
    if (next == NULL || iscontp(next))
      return luaL_error(L, MSGInvalid);
    lua_pushinteger(L, l_castU2S(n + 1));
    lua_pushinteger(L, l_castU2S(code));
    return 2;
  }
}


static int iter_auxstrict (lua_State *L) {
  return iter_aux(L, 1);
}

static int iter_auxlax (lua_State *L) {
  return iter_aux(L, 0);
}


static int iter_codes (lua_State *L) {
  int lax = lua_toboolean(L, 2);
  const char *s = luaL_checkstring(L, 1);
  luaL_argcheck(L, !iscontp(s), 1, MSGInvalid);
  lua_pushcfunction(L, lax ? iter_auxlax : iter_auxstrict);
  lua_pushvalue(L, 1);
  lua_pushinteger(L, 0);
  return 3;
}


/* pattern to match a single UTF-8 character */
#define UTF8PATT	"[\0-\x7F\xC2-\xFD][\x80-\xBF]*"


static const luaL_Reg funcs[] = {
  {"offset", byteoffset},
  {"codepoint", codepoint},
  {"char", utfchar},
  {"len", utflen},
#if defined(GRIT_POWER_WOW)
  {"strlenutf8", utflen},
  {"strcmputf8i", strcmputf8i},
  {"len16", utf16len},
#endif
#if defined(GRIT_POWER_UTF8X)
  {"sub", utf8sub},
  {"reverse", utf8reverse},
  {"width", utf8width},
#endif
  {"codes", iter_codes},
  /* placeholders */
  {"charpattern", NULL},
  {NULL, NULL}
};


LUAMOD_API int luaopen_utf8 (lua_State *L) {
  luaL_newlib(L, funcs);
  lua_pushlstring(L, UTF8PATT, sizeof(UTF8PATT)/sizeof(char) - 1);
  lua_setfield(L, -2, "charpattern");
  return 1;
}

