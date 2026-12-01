/*
** $Id: ltablib.c $
** Library for Table Manipulation
** See Copyright Notice in lua.h
*/

#define ltablib_c
#define LUA_LIB

#include "lprefix.h"


#include <limits.h>
#include <stddef.h>
#include <string.h>

#include "lua.h"

#include "lauxlib.h"
#include "lualib.h"
#include "llimits.h"
#include "lglmaux.h"


/*
** Operations that an object must define to mimic a table
** (some functions only need some of them)
*/
#define TAB_R	1			/* read */
#define TAB_W	2			/* write */
#define TAB_L	4			/* length */
#define TAB_RW	(TAB_R | TAB_W)		/* read/write */


#define aux_getn(L,n,w)	(checktab(L, n, (w) | TAB_L), luaL_len(L, n))


#if defined(GRIT_POWER_READONLY)
#define checkwritable(L,arg) \
  luaL_argcheck(L, !lua_isreadonly(L, arg), arg, "table is readonly")
#else
#define checkwritable(L,arg)	((void)0)
#endif


static int checkfield (lua_State *L, const char *key, int n) {
  lua_pushstring(L, key);
  return (lua_rawget(L, -n) != LUA_TNIL);
}


/*
** Check that 'arg' either is a table or can behave like one (that is,
** has a metatable with the required metamethods).
*/
static void checktab (lua_State *L, int arg, int what) {
  int tp = lua_rawtype(L, arg);
  if (what & TAB_W)
    checkwritable(L, arg);
  if (tp != LUA_TTABLE) {  /* is it not a table? */
    int n = 1;  /* number of elements to pop */
    if (lua_getmetatable(L, arg) &&  /* must have metatable */
        (!(what & TAB_R) || checkfield(L, "__index", ++n)) &&
        (!(what & TAB_W) || checkfield(L, "__newindex", ++n)) &&
        (!(what & TAB_L) ||  /* strings don't need '__len' to have a length */
             tp == LUA_TSTRING || checkfield(L, "__len", ++n))) {
      lua_pop(L, n);  /* pop metatable and tested metamethods */
    }
    else
      luaL_checktype(L, arg, LUA_TTABLE);  /* force an error */
  }
}


static int tcreate (lua_State *L) {
  lua_Unsigned sizeseq = (lua_Unsigned)luaL_checkinteger(L, 1);
  lua_Unsigned sizerest = (lua_Unsigned)luaL_optinteger(L, 2, 0);
  luaL_argcheck(L, sizeseq <= cast_uint(INT_MAX), 1, "out of range");
  luaL_argcheck(L, sizerest <= cast_uint(INT_MAX), 2, "out of range");
  lua_createtable(L, cast_int(sizeseq), cast_int(sizerest));
  luaL_checkhook(L, sizeseq + sizerest);
  return 1;
}


static int tinsert (lua_State *L) {
  lua_Integer pos;  /* where to insert new element */
  lua_Integer e = aux_getn(L, 1, TAB_RW);
  e = luaL_intop(+, e, 1);  /* first empty element */
  switch (lua_gettop(L)) {
    case 2: {  /* called with only 2 arguments */
      pos = e;  /* insert new element at the end */
      break;
    }
    case 3: {
      lua_Integer i;
      size_t steps = 0;
      pos = luaL_checkinteger(L, 2);  /* 2nd argument is the position */
      /* check whether 'pos' is in [1, e] */
      luaL_argcheck(L, (lua_Unsigned)pos - 1u < (lua_Unsigned)e, 2,
                       "position out of bounds");
      for (i = e; i > pos; i--) {  /* move up elements */
        luaL_hooksteps(L, &steps, 1);
        lua_geti(L, 1, i - 1);
        lua_seti(L, 1, i);  /* t[i] = t[i - 1] */
      }
      break;
    }
    default: {
      return luaL_error(L, "wrong number of arguments to 'insert'");
    }
  }
  lua_seti(L, 1, pos);  /* t[pos] = v */
  return 0;
}


static int tremove (lua_State *L) {
  lua_Integer size = aux_getn(L, 1, TAB_RW);
  lua_Integer pos = luaL_optinteger(L, 2, size);
  size_t steps = 0;
  if (pos != size)  /* validate 'pos' if given */
    /* check whether 'pos' is in [1, size + 1] */
    luaL_argcheck(L, (lua_Unsigned)pos - 1u <= (lua_Unsigned)size, 2,
                     "position out of bounds");
  lua_geti(L, 1, pos);  /* result = t[pos] */
  for ( ; pos < size; pos++) {
    luaL_hooksteps(L, &steps, 1);
    lua_geti(L, 1, pos + 1);
    lua_seti(L, 1, pos);  /* t[pos] = t[pos + 1] */
  }
  lua_pushnil(L);
  lua_seti(L, 1, pos);  /* remove entry t[pos] */
  return 1;
}


/*
** Copy elements (1[f], ..., 1[e]) into (tt[t], tt[t+1], ...). Whenever
** possible, copy in increasing order, which is better for rehashing.
** "possible" means destination after original range, or smaller
** than origin, or copying to another table.
*/
static int tmove (lua_State *L) {
  lua_Integer f = luaL_checkinteger(L, 2);
  lua_Integer e = luaL_checkinteger(L, 3);
  lua_Integer t = luaL_checkinteger(L, 4);
  int tt = !lua_isnoneornil(L, 5) ? 5 : 1;  /* destination table */
  checktab(L, 1, TAB_R);
  checktab(L, tt, TAB_W);
  if (e >= f) {  /* otherwise, nothing to move */
    lua_Integer n, i;
    size_t steps = 0;
    luaL_argcheck(L, f > 0 || e < LUA_MAXINTEGER + f, 3,
                  "too many elements to move");
    n = e - f + 1;  /* number of elements to move */
    luaL_argcheck(L, t <= LUA_MAXINTEGER - n + 1, 4,
                  "destination wrap around");
    if (t > e || t <= f || (tt != 1 && !lua_compare(L, 1, tt, LUA_OPEQ))) {
      for (i = 0; i < n; i++) {
        luaL_hooksteps(L, &steps, 1);
        lua_geti(L, 1, f + i);
        lua_seti(L, tt, t + i);
      }
    }
    else {
      for (i = n - 1; i >= 0; i--) {
        luaL_hooksteps(L, &steps, 1);
        lua_geti(L, 1, f + i);
        lua_seti(L, tt, t + i);
      }
    }
  }
  lua_pushvalue(L, tt);  /* return destination table */
  return 1;
}


static void addfield (lua_State *L, luaL_Buffer *b, lua_Integer i) {
  lua_geti(L, 1, i);
  if (l_unlikely(!lua_isstring(L, -1)))
    luaL_error(L, "invalid value (%s) at index %I in table for 'concat'",
                  luaL_typename(L, -1), (LUAI_UACINT)i);
  luaL_addvalue(b);
}


static int tconcat (lua_State *L) {
  luaL_Buffer b;
  lua_Integer last = aux_getn(L, 1, TAB_R);
  size_t lsep;
  const char *sep = luaL_optlstring(L, 2, "", &lsep);
  lua_Integer i = luaL_optinteger(L, 3, 1);
  size_t steps = 0;
  last = luaL_optinteger(L, 4, last);
  luaL_buffinit(L, &b);
  for (; i < last; i++) {
    luaL_hooksteps(L, &steps, 1);
    addfield(L, &b, i);
    luaL_addlstring(&b, sep, lsep);
  }
  if (i == last)  /* add last value (if interval was not empty) */
    addfield(L, &b, i);
  luaL_pushresult(&b);
  return 1;
}


/*
** {======================================================
** Pack/unpack
** =======================================================
*/

static int tpack (lua_State *L) {
  int i;
  int n = lua_gettop(L);  /* number of elements to pack */
  lua_createtable(L, n, 1);  /* create result table */
  lua_insert(L, 1);  /* put it at index 1 */
  for (i = n; i >= 1; i--)  /* assign elements */
    lua_seti(L, 1, i);
  lua_pushinteger(L, n);
  lua_setfield(L, 1, "n");  /* t.n = number of elements */
  luaL_checkhook(L, (lua_Unsigned)n);
  return 1;  /* return table */
}


static int tunpack (lua_State *L) {
  lua_Unsigned n;
  lua_Integer len, i, e;
  if (lua_rawtype(L, 1) == LUA_TVECTOR || lua_rawtype(L, 1) == LUA_TMATRIX)
    return luaglm_unpack(L, 1);

  len = aux_getn(L, 1, TAB_R);
  i = luaL_optinteger(L, 2, 1);
  e = luaL_opt(L, luaL_checkinteger, 3, len);
  if (i > e) return 0;  /* empty range */
  n = l_castS2U(e) - l_castS2U(i);  /* number of elements minus 1 */
  if (l_unlikely(n >= (unsigned int)INT_MAX  ||
                 !lua_checkstack(L, (int)(++n))))
    return luaL_error(L, "too many results to unpack");
  for (; i < e; i++) {  /* push arg[i..e - 1] (to avoid overflows) */
    lua_geti(L, 1, i);
  }
  lua_geti(L, 1, e);  /* push last element */
  luaL_checkhook(L, n);
  return (int)n;
}

/* }====================================================== */



/*
** {======================================================
** Quicksort
** (based on 'Algorithms in MODULA-3', Robert Sedgewick;
**  Addison-Wesley, 1993.)
** =======================================================
*/


/*
** Type for array indices. These indices are always limited by INT_MAX,
** so it is safe to cast them to lua_Integer even for Lua 32 bits.
*/
typedef unsigned int IdxT;


/* Versions of lua_seti/lua_geti specialized for IdxT */
#define geti(L,idt,idx)	lua_geti(L, idt, l_castU2S(idx))
#define seti(L,idt,idx)	lua_seti(L, idt, l_castU2S(idx))


/*
** Produce a "random" 'unsigned int' to randomize pivot choice. This
** macro is used only when 'sort' detects a big imbalance in the result
** of a partition. (If you don't want/need this "randomness", ~0 is a
** good choice.)
*/
#if !defined(l_randomizePivot)
#define l_randomizePivot(L)	luaL_makeseed(L)
#endif					/* } */


/* arrays larger than 'RANLIMIT' may use randomized pivots */
#define RANLIMIT	100u


static void set2 (lua_State *L, IdxT i, IdxT j) {
  seti(L, 1, i);
  seti(L, 1, j);
}


/*
** Return true iff value at stack index 'a' is less than the value at
** index 'b' (according to the order of the sort).
*/
static int sort_comp (lua_State *L, int a, int b) {
  if (lua_isnil(L, 2))  /* no function? */
    return lua_compare(L, a, b, LUA_OPLT);  /* a < b */
  else {  /* function */
    int res;
    lua_pushvalue(L, 2);    /* push function */
    lua_pushvalue(L, a-1);  /* -1 to compensate function */
    lua_pushvalue(L, b-2);  /* -2 to compensate function and 'a' */
    lua_call(L, 2, 1);      /* call function */
    res = lua_toboolean(L, -1);  /* get result */
    lua_pop(L, 1);          /* pop result */
    return res;
  }
}


/*
** Does the partition: Pivot P is at the top of the stack.
** precondition: a[lo] <= P == a[up-1] <= a[up],
** so it only needs to do the partition from lo + 1 to up - 2.
** Pos-condition: a[lo .. i - 1] <= a[i] == P <= a[i + 1 .. up]
** returns 'i'.
*/
static IdxT partition (lua_State *L, IdxT lo, IdxT up) {
  IdxT i = lo;  /* will be incremented before first use */
  IdxT j = up - 1;  /* will be decremented before first use */
  /* loop invariant: a[lo .. i] <= P <= a[j .. up] */
  for (;;) {
    /* next loop: repeat ++i while a[i] < P */
    while ((void)geti(L, 1, ++i), sort_comp(L, -1, -2)) {
      if (l_unlikely(i == up - 1))  /* a[up - 1] < P == a[up - 1] */
        luaL_error(L, "invalid order function for sorting");
      lua_pop(L, 1);  /* remove a[i] */
    }
    /* after the loop, a[i] >= P and a[lo .. i - 1] < P  (a) */
    /* next loop: repeat --j while P < a[j] */
    while ((void)geti(L, 1, --j), sort_comp(L, -3, -1)) {
      if (l_unlikely(j < i))  /* j <= i - 1 and a[j] > P, contradicts (a) */
        luaL_error(L, "invalid order function for sorting");
      lua_pop(L, 1);  /* remove a[j] */
    }
    /* after the loop, a[j] <= P and a[j + 1 .. up] >= P */
    if (j < i) {  /* no elements out of place? */
      /* a[lo .. i - 1] <= P <= a[j + 1 .. i .. up] */
      lua_pop(L, 1);  /* pop a[j] */
      /* swap pivot (a[up - 1]) with a[i] to satisfy pos-condition */
      set2(L, up - 1, i);
      return i;
    }
    /* otherwise, swap a[i] - a[j] to restore invariant and repeat */
    set2(L, i, j);
  }
}


/*
** Choose an element in the middle (2nd-3th quarters) of [lo,up]
** "randomized" by 'rnd'
*/
static IdxT choosePivot (IdxT lo, IdxT up, unsigned int rnd) {
  IdxT r4 = (up - lo) / 4;  /* range/4 */
  IdxT p = (rnd ^ lo ^ up) % (r4 * 2) + (lo + r4);
  lua_assert(lo + r4 <= p && p <= up - r4);
  return p;
}


/*
** Quicksort algorithm (recursive function)
*/
static void auxsort (lua_State *L, IdxT lo, IdxT up, unsigned rnd) {
  while (lo < up) {  /* loop for tail recursion */
    IdxT p;  /* Pivot index */
    IdxT n;  /* to be used later */
    lua_checkhook(L, (int)(up - lo) + 1);  /* the comparisons this pass makes */
    /* sort elements 'lo', 'p', and 'up' */
    geti(L, 1, lo);
    geti(L, 1, up);
    if (sort_comp(L, -1, -2))  /* a[up] < a[lo]? */
      set2(L, lo, up);  /* swap a[lo] - a[up] */
    else
      lua_pop(L, 2);  /* remove both values */
    if (up - lo == 1)  /* only 2 elements? */
      return;  /* already sorted */
    if (up - lo < RANLIMIT || rnd == 0)  /* small interval or no randomize? */
      p = (lo + up)/2;  /* middle element is a good pivot */
    else  /* for larger intervals, it is worth a random pivot */
      p = choosePivot(lo, up, rnd);
    geti(L, 1, p);
    geti(L, 1, lo);
    if (sort_comp(L, -2, -1))  /* a[p] < a[lo]? */
      set2(L, p, lo);  /* swap a[p] - a[lo] */
    else {
      lua_pop(L, 1);  /* remove a[lo] */
      geti(L, 1, up);
      if (sort_comp(L, -1, -2))  /* a[up] < a[p]? */
        set2(L, p, up);  /* swap a[up] - a[p] */
      else
        lua_pop(L, 2);
    }
    if (up - lo == 2)  /* only 3 elements? */
      return;  /* already sorted */
    geti(L, 1, p);  /* get middle element (Pivot) */
    lua_pushvalue(L, -1);  /* push Pivot */
    geti(L, 1, up - 1);  /* push a[up - 1] */
    set2(L, p, up - 1);  /* swap Pivot (a[p]) with a[up - 1] */
    p = partition(L, lo, up);
    /* a[lo .. p - 1] <= a[p] == P <= a[p + 1 .. up] */
    if (p - lo < up - p) {  /* lower interval is smaller? */
      auxsort(L, lo, p - 1, rnd);  /* call recursively for lower interval */
      n = p - lo;  /* size of smaller interval */
      lo = p + 1;  /* tail call for [p + 1 .. up] (upper interval) */
    }
    else {
      auxsort(L, p + 1, up, rnd);  /* call recursively for upper interval */
      n = up - p;  /* size of smaller interval */
      up = p - 1;  /* tail call for [lo .. p - 1]  (lower interval) */
    }
    if ((up - lo) / 128 > n) /* partition too imbalanced? */
      rnd = l_randomizePivot(L);  /* try a new randomization */
  }  /* tail call auxsort(L, lo, up, rnd) */
}


static int sort (lua_State *L) {
  lua_Integer n = aux_getn(L, 1, TAB_RW);
  if (n > 1) {  /* non-trivial interval? */
    luaL_argcheck(L, n < INT_MAX, 1, "array too big");
    if (!lua_isnoneornil(L, 2))  /* is there a 2nd argument? */
      luaL_checktype(L, 2, LUA_TFUNCTION);  /* must be a function */
    lua_settop(L, 2);  /* make sure there are two arguments */
    auxsort(L, 1, (IdxT)n, 0);
  }
  return 0;
}

#if defined(GRIT_POWER_WOW)
static int tab_type (lua_State *L) {
  if (lua_type(L, 1) == LUA_TTABLE) {
    switch (lua_tabletype(L, 1)) {
      case LUA_TTEMPTY: lua_pushstring(L, "empty"); break;
      case LUA_TTARRAY: lua_pushstring(L, "array"); break;
      case LUA_TTHASH: lua_pushstring(L, "hash"); break;
      case LUA_TTMIXED: lua_pushstring(L, "mixed"); break;
      default: luaL_pushfail(L); break;
    }
  }
  else {
    luaL_checkany(L, 1);
    luaL_pushfail(L);
  }
  return 1;
}

static int treset (lua_State *L) {
  luaL_checktype(L, 1, LUA_TTABLE);
  checkwritable(L, 1);
  luaL_checkhook(L, lua_wipetable(L, 1));
  lua_pushvalue(L, 1);
  return 1;
}

static int tfill (lua_State *L) {
  lua_Unsigned size = (lua_Unsigned)luaL_checkinteger(L, 1);
  luaL_argcheck(L, size <= cast_uint(INT_MAX), 1, "out of range");
  if (lua_isnoneornil(L, 2))
    lua_createtable(L, cast_int(size), 0);
  else
    lua_filltable(L, cast_int(size), 2);
  luaL_checkhook(L, size);
  return 1;
}

static int tcompact (lua_State *L) {
  luaL_checktype(L, 1, LUA_TTABLE);
  checkwritable(L, 1);
  luaL_checkhook(L, lua_compacttable(L, 1));
  lua_pushvalue(L, 1);
  return 1;
}

static int tclone (lua_State *L) {
  luaL_checktype(L, 1, LUA_TTABLE);
  if (lua_gettop(L) >= 2)  /* supplied sink */
    luaL_checktype(L, 2, LUA_TTABLE);
  else
    lua_newtable(L);
#if defined(GRIT_POWER_READONLY)
  if (!lua_rawequal(L, 1, 2))
    checkwritable(L, 2);
#endif

  luaL_checkhook(L, lua_clonetable(L, 1, 2));
  lua_pushvalue(L, 2);
  return 1;
}
#endif

#if defined(GRIT_POWER_FINDSPLIT)
static int tfind (lua_State *L) {
  lua_Integer i;
  lua_Integer first;
  luaL_checktype(L, 1, LUA_TTABLE);
  luaL_checkany(L, 2);
  i = luaL_optinteger(L, 3, 1);
  luaL_argcheck(L, i >= 1, 3, "index out of range");
  first = i;
  for (;; i++) {
    if (lua_rawgeti(L, 1, i) == LUA_TNIL)
      break;
    if (lua_rawequal(L, -1, 2)) {
      luaL_checkhook(L, l_castS2U(i - first + 1));
      lua_pushinteger(L, i);
      return 1;
    }
    lua_pop(L, 1);
  }
  luaL_checkhook(L, l_castS2U(i - first + 1));
  lua_pushnil(L);
  return 1;
}
#endif

#if defined(GRIT_POWER_READONLY)
static int tfreeze (lua_State *L) {
  luaL_checktype(L, 1, LUA_TTABLE);
  if (l_unlikely(luaL_getmetafield(L, 1, "__metatable") != LUA_TNIL))
    return luaL_error(L, "cannot change a protected metatable");
  lua_setreadonly(L, 1, 1);
  lua_pushvalue(L, 1);
  return 1;
}

static int tisfrozen (lua_State *L) {
  luaL_checktype(L, 1, LUA_TTABLE);
  lua_pushboolean(L, lua_isreadonly(L, 1));
  return 1;
}
#endif

/* }====================================================== */


#if defined(GRIT_POWER_TABLEX)
/*
** {======================================================
** Table helpers. They read and write raw; sequences run from 1 to the
** raw length; callbacks cannot yield (as with 'table.sort').
** =======================================================
*/

#define TABLEX_MAXDEPTH	200


static lua_Integer rawn (lua_State *L, int arg) {
  luaL_checktype(L, arg, LUA_TTABLE);
  return l_castU2S(lua_rawlen(L, arg));
}


static int sizehint (lua_Integer n) {
  return (n > 0 && n < INT_MAX) ? (int)n : 0;
}


/* a position relative to the end, as in 'string.sub' */
static lua_Integer posrelat (lua_Integer pos, lua_Integer n) {
  if (pos >= 0)
    return pos;
  else if (pos < -n)
    return 0;
  else
    return n + pos + 1;
}


/* pushes t[i] and then fn(t[i], i) */
static void callitem (lua_State *L, int fn, int t, lua_Integer i) {
  lua_rawgeti(L, t, i);
  lua_pushvalue(L, fn);
  lua_pushvalue(L, -2);
  lua_pushinteger(L, i);
  lua_call(L, 2, 1);
}


static int tkeys (lua_State *L) {
  lua_Integer n = 0;
  size_t steps = 0;
  luaL_checktype(L, 1, LUA_TTABLE);
  lua_settop(L, 1);
  lua_newtable(L);
  lua_pushnil(L);
  while (lua_next(L, 1)) {
    luaL_hooksteps(L, &steps, 1);
    lua_pop(L, 1);
    lua_pushvalue(L, -1);
    lua_rawseti(L, 2, ++n);
  }
  return 1;
}


static int tvalues (lua_State *L) {
  lua_Integer n = 0;
  size_t steps = 0;
  luaL_checktype(L, 1, LUA_TTABLE);
  lua_settop(L, 1);
  lua_newtable(L);
  lua_pushnil(L);
  while (lua_next(L, 1)) {
    luaL_hooksteps(L, &steps, 1);
    lua_rawseti(L, 2, ++n);
  }
  return 1;
}


static int tcount (lua_State *L) {
  lua_Integer n = 0;
  size_t steps = 0;
  luaL_checktype(L, 1, LUA_TTABLE);
  lua_settop(L, 1);
  lua_pushnil(L);
  while (lua_next(L, 1)) {
    luaL_hooksteps(L, &steps, 1);
    lua_pop(L, 1);
    n++;
  }
  lua_pushinteger(L, n);
  return 1;
}


static int tmap (lua_State *L) {
  lua_Integer i, n = rawn(L, 1);
  luaL_checktype(L, 2, LUA_TFUNCTION);
  lua_settop(L, 2);
  lua_createtable(L, sizehint(n), 0);
  for (i = 1; i <= n; i++) {
    callitem(L, 2, 1, i);
    lua_rawseti(L, 3, i);
    lua_pop(L, 1);
  }
  return 1;
}


static int tfilter (lua_State *L) {
  lua_Integer i, j = 0, n = rawn(L, 1);
  luaL_checktype(L, 2, LUA_TFUNCTION);
  lua_settop(L, 2);
  lua_newtable(L);
  for (i = 1; i <= n; i++) {
    callitem(L, 2, 1, i);
    if (lua_toboolean(L, -1)) {
      lua_pop(L, 1);
      lua_rawseti(L, 3, ++j);
    }
    else
      lua_pop(L, 2);
  }
  return 1;
}


static int treduce (lua_State *L) {
  lua_Integer i = 1, n = rawn(L, 1);
  luaL_checktype(L, 2, LUA_TFUNCTION);
  if (lua_gettop(L) < 3) {  /* no initial value: start from t[1] */
    luaL_argcheck(L, n > 0, 1, "empty table and no initial value");
    lua_settop(L, 2);
    lua_rawgeti(L, 1, 1);
    i = 2;
  }
  lua_settop(L, 3);  /* the accumulator */
  for (; i <= n; i++) {
    lua_pushvalue(L, 2);
    lua_pushvalue(L, 3);
    lua_rawgeti(L, 1, i);
    lua_pushinteger(L, i);
    lua_call(L, 3, 1);
    lua_replace(L, 3);
  }
  return 1;
}


/* 'table.any' (want = 1) and 'table.all' (want = 0) */
static int anyall (lua_State *L, int want) {
  lua_Integer i, n = rawn(L, 1);
  int hasfn = !lua_isnoneornil(L, 2);
  size_t steps = 0;
  if (hasfn)
    luaL_checktype(L, 2, LUA_TFUNCTION);
  lua_settop(L, 2);
  for (i = 1; i <= n; i++) {
    int truth;
    if (hasfn) {
      callitem(L, 2, 1, i);
      truth = lua_toboolean(L, -1);
      lua_pop(L, 2);
    }
    else {
      luaL_hooksteps(L, &steps, 1);
      lua_rawgeti(L, 1, i);
      truth = lua_toboolean(L, -1);
      lua_pop(L, 1);
    }
    if (truth == want) {
      lua_pushboolean(L, want);
      return 1;
    }
  }
  lua_pushboolean(L, !want);
  return 1;
}


static int tany (lua_State *L) {
  return anyall(L, 1);
}


static int tall (lua_State *L) {
  return anyall(L, 0);
}


static int tslice (lua_State *L) {
  lua_Integer n = rawn(L, 1);
  lua_Integer i = posrelat(luaL_optinteger(L, 2, 1), n);
  lua_Integer j = posrelat(luaL_optinteger(L, 3, -1), n);
  lua_Integer k;
  size_t steps = 0;
  if (i < 1)
    i = 1;
  if (j > n)
    j = n;
  lua_createtable(L, (i <= j) ? sizehint(j - i + 1) : 0, 0);
  for (k = i; k <= j; k++) {
    luaL_hooksteps(L, &steps, 1);
    lua_rawgeti(L, 1, k);
    lua_rawseti(L, -2, k - i + 1);
  }
  return 1;
}


static int treverse (lua_State *L) {
  lua_Integer n = rawn(L, 1);
  lua_Integer i = posrelat(luaL_optinteger(L, 2, 1), n);
  lua_Integer j = posrelat(luaL_optinteger(L, 3, -1), n);
  size_t steps = 0;
  checkwritable(L, 1);
  if (i < 1)
    i = 1;
  if (j > n)
    j = n;
  for (; i < j; i++, j--) {
    luaL_hooksteps(L, &steps, 1);
    lua_rawgeti(L, 1, i);
    lua_rawgeti(L, 1, j);
    lua_rawseti(L, 1, i);
    lua_rawseti(L, 1, j);
  }
  lua_settop(L, 1);
  return 1;
}


static int tmerge (lua_State *L) {
  int i, top = lua_gettop(L);
  size_t steps = 0;
  luaL_checktype(L, 1, LUA_TTABLE);
  checkwritable(L, 1);
  for (i = 2; i <= top; i++) {
    if (lua_isnil(L, i))
      continue;
    luaL_checktype(L, i, LUA_TTABLE);
    lua_pushnil(L);
    while (lua_next(L, i)) {
      luaL_hooksteps(L, &steps, 1);
      lua_pushvalue(L, -2);
      lua_insert(L, -2);
      lua_rawset(L, 1);
    }
  }
  lua_settop(L, 1);
  return 1;
}


/*
** Are the tables at 'a' and 'b' equal? 'seen' maps each table of 'a' to
** the set of tables of 'b' it is being compared with, so cycles end.
*/
static int auxequal (lua_State *L, int a, int b, int deep, int seen, int level, size_t *steps) {
  lua_Integer na = 0, nb = 0;
  int equal = 1;
  if (lua_rawequal(L, a, b))
    return 1;
  if (level >= TABLEX_MAXDEPTH)
    luaL_error(L, "tables too deeply nested");
  luaL_checkstack(L, 8, "tables too deeply nested");
  if (deep) {
    lua_pushvalue(L, a);
    if (lua_rawget(L, seen) != LUA_TTABLE) {
      lua_pop(L, 1);
      lua_newtable(L);
      lua_pushvalue(L, a);
      lua_pushvalue(L, -2);
      lua_rawset(L, seen);
    }
    lua_pushvalue(L, b);
    if (lua_rawget(L, -2) != LUA_TNIL) {  /* already being compared */
      lua_pop(L, 2);
      return 1;
    }
    lua_pushvalue(L, b);
    lua_pushboolean(L, 1);
    lua_rawset(L, -4);
    lua_pop(L, 2);
  }
  lua_pushnil(L);
  while (equal && lua_next(L, a)) {
    int v = lua_gettop(L);
    luaL_hooksteps(L, steps, 1);
    na++;
    lua_pushvalue(L, v - 1);
    lua_rawget(L, b);
    if (deep && lua_type(L, v) == LUA_TTABLE && lua_type(L, v + 1) == LUA_TTABLE)
      equal = auxequal(L, v, v + 1, deep, seen, level + 1, steps);
    else
      equal = lua_rawequal(L, v, v + 1);
    lua_pop(L, 2);
  }
  if (!equal) {
    lua_pop(L, 1);  /* the key 'lua_next' left */
    return 0;
  }
  lua_pushnil(L);
  while (lua_next(L, b)) {
    luaL_hooksteps(L, steps, 1);
    lua_pop(L, 1);
    if (++nb > na) {
      lua_pop(L, 1);
      return 0;
    }
  }
  return na == nb;
}


static int tequal (lua_State *L) {
  size_t steps = 0;
  int deep = lua_toboolean(L, 3);
  luaL_checktype(L, 1, LUA_TTABLE);
  luaL_checktype(L, 2, LUA_TTABLE);
  lua_settop(L, 2);
  lua_newtable(L);
  lua_pushboolean(L, auxequal(L, 1, 2, deep, 3, 0, &steps));
  return 1;
}


/* pushes a copy of the table at 'src'; 'copies' maps tables to theirs */
static void auxcopy (lua_State *L, int src, int copies, int level, size_t *steps) {
  int dst;
  src = lua_absindex(L, src);
  luaL_checkstack(L, 8, "table too deeply nested");
  lua_pushvalue(L, src);
  if (lua_rawget(L, copies) == LUA_TTABLE)
    return;
  lua_pop(L, 1);
  if (level >= TABLEX_MAXDEPTH)
    luaL_error(L, "table too deeply nested");
  lua_createtable(L, sizehint(l_castU2S(lua_rawlen(L, src))), 0);
  dst = lua_gettop(L);
  lua_pushvalue(L, src);
  lua_pushvalue(L, dst);
  lua_rawset(L, copies);
  lua_pushnil(L);
  while (lua_next(L, src)) {
    int k = lua_gettop(L) - 1;
    luaL_hooksteps(L, steps, 1);
    if (lua_type(L, k) == LUA_TTABLE)
      auxcopy(L, k, copies, level + 1, steps);
    else
      lua_pushvalue(L, k);
    if (lua_type(L, k + 1) == LUA_TTABLE)
      auxcopy(L, k + 1, copies, level + 1, steps);
    else
      lua_pushvalue(L, k + 1);
    lua_rawset(L, dst);
    lua_pop(L, 1);  /* the value; the key stays for 'lua_next' */
  }
  if (lua_getmetatable(L, src))
    lua_setmetatable(L, dst);
}


static int tdeepcopy (lua_State *L) {
  size_t steps = 0;
  luaL_checktype(L, 1, LUA_TTABLE);
  lua_settop(L, 1);
  lua_newtable(L);
  auxcopy(L, 1, 2, 0, &steps);
  return 1;
}

/* }====================================================== */
#endif


static const luaL_Reg tab_funcs[] = {
  {"concat", tconcat},
  {"create", tcreate},
  {"insert", tinsert},
  {"pack", tpack},
  {"unpack", tunpack},
  {"remove", tremove},
  {"move", tmove},
  {"sort", sort},
#if defined(GRIT_POWER_WOW)
  {"type", tab_type},
  {"new", tcreate},
  {"wipe", treset}, {"clear", treset},
  {"clone", tclone},
  {"fill", tfill},
  {"compact", tcompact},
#endif
#if defined(GRIT_POWER_READONLY)
  {"freeze", tfreeze},
  {"isfrozen", tisfrozen},
#endif
#if defined(GRIT_POWER_FINDSPLIT)
  {"find", tfind},
#endif
#if defined(GRIT_POWER_TABLEX)
  {"keys", tkeys},
  {"values", tvalues},
  {"count", tcount},
  {"map", tmap},
  {"filter", tfilter},
  {"reduce", treduce},
  {"any", tany},
  {"all", tall},
  {"slice", tslice},
  {"reverse", treverse},
  {"merge", tmerge},
  {"equal", tequal},
  {"deepcopy", tdeepcopy},
#endif
  {NULL, NULL}
};


LUAMOD_API int luaopen_table (lua_State *L) {
  luaL_newlib(L, tab_funcs);
  return 1;
}

