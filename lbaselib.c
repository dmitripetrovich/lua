/*
** $Id: lbaselib.c $
** Basic library
** See Copyright Notice in lua.h
*/

#define lbaselib_c
#define LUA_LIB

#include "lprefix.h"


#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lua.h"

#include "lauxlib.h"
#include "lualib.h"
#include "llimits.h"
#include "lglmaux.h"


#if defined(GRIT_POWER_READONLY)
#define luaB_checkwritable(L,arg) \
  luaL_argcheck(L, !lua_isreadonly(L, arg), arg, "table is readonly")
#else
#define luaB_checkwritable(L,arg)	((void)0)
#endif


static int luaB_print (lua_State *L) {
  int n = lua_gettop(L);  /* number of arguments */
  int i;
  for (i = 1; i <= n; i++) {  /* for each argument */
    size_t l;
    const char *s = luaL_tolstring(L, i, &l);  /* convert it to string */
    if (i > 1)  /* not the first element? */
      lua_writestring("\t", 1);  /* add a tab before it */
    lua_writestring(s, l);  /* print it */
    lua_pop(L, 1);  /* pop result */
  }
  lua_writeline();
  return 0;
}


/*
** Creates a warning with all given arguments.
** Check first for errors; otherwise an error may interrupt
** the composition of a warning, leaving it unfinished.
*/
static int luaB_warn (lua_State *L) {
  int n = lua_gettop(L);  /* number of arguments */
  int i;
  luaL_checkstring(L, 1);  /* at least one argument */
  for (i = 2; i <= n; i++)
    luaL_checkstring(L, i);  /* make sure all arguments are strings */
  for (i = 1; i < n; i++)  /* compose warning */
    lua_warning(L, lua_tostring(L, i), 1);
  lua_warning(L, lua_tostring(L, n), 0);  /* close warning */
  return 0;
}


#define SPACECHARS	" \f\n\r\t\v"

static const char *b_str2int (const char *s, unsigned base, lua_Integer *pn) {
  lua_Unsigned n = 0;
  int neg = 0;
  s += strspn(s, SPACECHARS);  /* skip initial spaces */
  if (*s == '-') { s++; neg = 1; }  /* handle sign */
  else if (*s == '+') s++;
  if (!isalnum(cast_uchar(*s)))  /* no digit? */
    return NULL;
  do {
    unsigned digit = cast_uint(isdigit(cast_uchar(*s))
                               ? *s - '0'
                               : (toupper(cast_uchar(*s)) - 'A') + 10);
    if (digit >= base) return NULL;  /* invalid numeral */
    n = n * base + digit;
    s++;
  } while (isalnum(cast_uchar(*s)));
  s += strspn(s, SPACECHARS);  /* skip trailing spaces */
  *pn = (lua_Integer)((neg) ? (0u - n) : n);
  return s;
}


static int luaB_tonumber (lua_State *L) {
  if (lua_isnoneornil(L, 2)) {  /* standard conversion? */
    if (lua_type(L, 1) == LUA_TNUMBER) {  /* already a number? */
      lua_settop(L, 1);  /* yes; return it */
      return 1;
    }
    else {
      size_t l;
      const char *s = lua_tolstring(L, 1, &l);
      if (s != NULL && lua_stringtonumber(L, s) == l + 1)
        return 1;  /* successful conversion to number */
      /* else not a number */
      luaL_checkany(L, 1);  /* (but there must be some parameter) */
    }
  }
  else {
    size_t l;
    const char *s;
    lua_Integer n = 0;  /* to avoid warnings */
    lua_Integer base = luaL_checkinteger(L, 2);
    luaL_checktype(L, 1, LUA_TSTRING);  /* no numbers as strings */
    s = lua_tolstring(L, 1, &l);
    luaL_argcheck(L, 2 <= base && base <= 36, 2, "base out of range");
    if (b_str2int(s, cast_uint(base), &n) == s + l) {
      lua_pushinteger(L, n);
      return 1;
    }  /* else not a number */
  }  /* else not a number */
  luaL_pushfail(L);  /* not a number */
  return 1;
}


static int luaB_error (lua_State *L) {
  int level = (int)luaL_optinteger(L, 2, 1);
  lua_settop(L, 1);
  if (lua_type(L, 1) == LUA_TSTRING && level > 0) {
    luaL_where(L, level);   /* add extra information */
    lua_pushvalue(L, 1);
    lua_concat(L, 2);
  }
  return lua_error(L);
}


static int luaB_getmetatable (lua_State *L) {
  luaL_checkany(L, 1);
  if (!lua_getmetatable(L, 1)) {
    lua_pushnil(L);
    return 1;  /* no metatable */
  }
  luaL_getmetafield(L, 1, "__metatable");
  return 1;  /* returns either __metatable field (if present) or metatable */
}


static int luaB_setmetatable (lua_State *L) {
  int t = lua_rawtype(L, 2);
  luaL_checktype(L, 1, LUA_TTABLE);
  luaL_argexpected(L, t == LUA_TNIL || t == LUA_TTABLE, 2, "nil or table");
  luaB_checkwritable(L, 1);
  if (l_unlikely(luaL_getmetafield(L, 1, "__metatable") != LUA_TNIL))
    return luaL_error(L, "cannot change a protected metatable");
  lua_settop(L, 2);
  lua_setmetatable(L, 1);
  return 1;
}


static int luaB_rawequal (lua_State *L) {
  luaL_checkany(L, 1);
  luaL_checkany(L, 2);
  lua_pushboolean(L, lua_rawequal(L, 1, 2));
  return 1;
}


#define luaB_haslen(t) ((t) == LUA_TTABLE || (t) == LUA_TSTRING || (t) == LUA_TVECTOR || (t) == LUA_TMATRIX)
static int luaB_rawlen (lua_State *L) {
  int t = lua_rawtype(L, 1);
  luaL_argexpected(L, luaB_haslen(t), 1, "table or string");
  lua_pushinteger(L, l_castU2S(lua_rawlen(L, 1)));
  return 1;
}


#define luaB_hasget(t) ((t) == LUA_TTABLE || (t) == LUA_TVECTOR || (t) == LUA_TMATRIX)
static int luaB_rawget (lua_State *L) {
  int t = lua_rawtype(L, 1);
  if (!luaB_hasget(t))
    return luaL_typeerror(L, 1, lua_typename(L, LUA_TTABLE));
  luaL_checkany(L, 2);
  lua_settop(L, 2);
  lua_rawget(L, 1);
  return 1;
}

#define luaB_hasset(t) ((t) == LUA_TTABLE || (t) == LUA_TMATRIX)
static int luaB_rawset (lua_State *L) {
  int t = lua_rawtype(L, 1);
  if (!luaB_hasset(t))
    return luaL_typeerror(L, 1, lua_typename(L, LUA_TTABLE));
  luaL_checkany(L, 2);
  luaL_checkany(L, 3);
  luaB_checkwritable(L, 1);
  lua_settop(L, 3);
  lua_rawset(L, 1);
  return 1;
}


static int pushmode (lua_State *L, int oldmode) {
  if (oldmode == -1)
    luaL_pushfail(L);  /* invalid call to 'lua_gc' */
  else
    lua_pushstring(L, (oldmode == LUA_GCINC) ? "incremental"
                                             : "generational");
  return 1;
}


/*
** check whether call to 'lua_gc' was valid (not inside a finalizer)
*/
#define checkvalres(res) { if (res == -1) break; }

static int luaB_collectgarbage (lua_State *L) {
  static const char *const opts[] = {"stop", "restart", "collect",
    "count", "step", "isrunning", "generational", "incremental",
    "param", NULL};
  static const char optsnum[] = {LUA_GCSTOP, LUA_GCRESTART, LUA_GCCOLLECT,
    LUA_GCCOUNT, LUA_GCSTEP, LUA_GCISRUNNING, LUA_GCGEN, LUA_GCINC,
    LUA_GCPARAM};
  int o = optsnum[luaL_checkoption(L, 1, "collect", opts)];
  switch (o) {
    case LUA_GCCOUNT: {
      int k = lua_gc(L, o);
      int b = lua_gc(L, LUA_GCCOUNTB);
      checkvalres(k);
      lua_pushnumber(L, (lua_Number)k + ((lua_Number)b/1024));
      return 1;
    }
    case LUA_GCSTEP: {
      lua_Integer n = luaL_optinteger(L, 2, 0);
      int res = lua_gc(L, o, cast_sizet(n));
      checkvalres(res);
      lua_pushboolean(L, res);
      return 1;
    }
    case LUA_GCISRUNNING: {
      int res = lua_gc(L, o);
      checkvalres(res);
      lua_pushboolean(L, res);
      return 1;
    }
    case LUA_GCGEN: {
      return pushmode(L, lua_gc(L, o));
    }
    case LUA_GCINC: {
      return pushmode(L, lua_gc(L, o));
    }
    case LUA_GCPARAM: {
      static const char *const params[] = {
        "minormul", "majorminor", "minormajor",
        "pause", "stepmul", "stepsize", NULL};
      static const char pnum[] = {
        LUA_GCPMINORMUL, LUA_GCPMAJORMINOR, LUA_GCPMINORMAJOR,
        LUA_GCPPAUSE, LUA_GCPSTEPMUL, LUA_GCPSTEPSIZE};
      int p = pnum[luaL_checkoption(L, 2, NULL, params)];
      lua_Integer value = luaL_optinteger(L, 3, -1);
      lua_pushinteger(L, lua_gc(L, o, p, (int)value));
      return 1;
    }
    default: {
      int res = lua_gc(L, o);
      checkvalres(res);
      lua_pushinteger(L, res);
      return 1;
    }
  }
  luaL_pushfail(L);  /* invalid call (inside a finalizer) */
  return 1;
}


#define luaB_glmtype(t) ((t) == LUA_TVECTOR || (t) == LUA_TMATRIX)
static int luaB_type (lua_State *L) {
  int t = lua_rawtype(L, 1);
  luaL_argcheck(L, t != LUA_TNONE, 1, "value expected");
  if (luaB_glmtype(t))
    lua_pushstring(L, luaglm_typename(L, 1));
  else
    lua_pushstring(L, lua_typename(L, t));
  return 1;
}


#define luaB_hasnext(t) ((t) == LUA_TTABLE || (t) == LUA_TVECTOR || (t) == LUA_TMATRIX)

/* the iteration functions an optimized 'for' loop recognizes (lvm.c) */
#if defined(LUA_EXT_ITERATION)
#define LUAB_ITERFUNC	LUAI_FUNC
#if !defined(lvm_h)  /* else 'lvm.h' (as in 'lbundle.c') declared them */
LUAB_ITERFUNC int luaB_next (lua_State *L);
LUAB_ITERFUNC int luaB_ipairsaux (lua_State *L);
#if defined(GRIT_COMPAT_IPAIRS)
LUAB_ITERFUNC int luaB_ipairsaux_raw (lua_State *L);
#endif
#endif
#else
#define LUAB_ITERFUNC	static
#endif

LUAB_ITERFUNC int luaB_next (lua_State *L) {
  int t = lua_rawtype(L, 1);
  if (!luaB_hasnext(t))
    return luaL_typeerror(L, 1, lua_typename(L, LUA_TTABLE));
  lua_settop(L, 2);  /* create a 2nd argument if there isn't one */
  if (lua_next(L, 1))
    return 2;
  else {
    lua_pushnil(L);
    return 1;
  }
}


static int pairscont (lua_State *L, int status, lua_KContext k) {
  (void)L; (void)status; (void)k;  /* unused */
  return 4;  /* __pairs did all the work, just return its results */
}

static int luaB_pairs (lua_State *L) {
  luaL_checkany(L, 1);
  if (luaL_getmetafield(L, 1, "__pairs") == LUA_TNIL) {  /* no metamethod? */
    lua_pushcfunction(L, luaB_next);  /* will return generator and */
    lua_pushvalue(L, 1);  /* state */
    lua_pushnil(L);  /* initial value */
    lua_pushnil(L);  /* to-be-closed object */
  }
  else {
    lua_pushvalue(L, 1);  /* argument 'self' to metamethod */
    lua_callk(L, 1, 4, 0, pairscont);  /* get 4 values from metamethod */
  }
  return 4;
}


#if defined(GRIT_POWER_EACH)
static int eachcont (lua_State *L, int status, lua_KContext k) {
  (void)L; (void)status; (void)k;  /* unused */
  return 4;
}

static int luaB_each (lua_State *L) {
  luaL_checkany(L, 1);
  if (luaL_getmetafield(L, 1, "__iter") == LUA_TNIL) {  /* no metamethod? */
    if (luaL_getmetafield(L, 1, "__pairs") == LUA_TNIL) {  /* use __pairs as fallback */
      lua_pushcfunction(L, luaB_next);  /* will return generator, */
      lua_pushvalue(L, 1);  /* state, */
      lua_pushnil(L);  /* and initial value */
      return 3;
    }
  }

  lua_pushvalue(L, 1);  /* argument 'self' to metamethod */
  lua_callk(L, 1, 4, 0, eachcont);  /* get 4 values from metamethod */
  return 4;
}
#endif


/*
** Traversal function for 'ipairs'
*/
LUAB_ITERFUNC int luaB_ipairsaux (lua_State *L) {
  lua_Integer i = luaL_checkinteger(L, 2);
  i = luaL_intop(+, i, 1);
  lua_pushinteger(L, i);
  return (lua_geti(L, 1, i) == LUA_TNIL) ? 1 : 2;
}

#if defined(GRIT_COMPAT_IPAIRS)
/*
** Traversal function for 'ipairs' for raw tables
*/
LUAB_ITERFUNC int luaB_ipairsaux_raw (lua_State *L) {
  int t = lua_rawtype(L, 1);
  lua_Integer i = luaL_intop(+, luaL_checkinteger(L, 2), 1);
  if (!luaB_hasnext(t))
    luaL_typeerror(L, 1, lua_typename(L, LUA_TTABLE));
  lua_pushinteger(L, i);
  return (lua_rawgeti(L, 1, i) == LUA_TNIL) ? 1 : 2;
}


/*
** This function will use either 'luaB_ipairsaux' or 'luaB_ipairsaux_raw' to
** traverse a table, depending on whether the table has metamethods
** that can affect the traversal.
*/
static int luaB_ipairs (lua_State *L) {
  lua_CFunction iter = luaB_ipairsaux_raw;
  luaL_checkany(L, 1);
  if (luaL_getmetafield(L, 1, "__index") != LUA_TNIL) {
    lua_pop(L, 1);  /* remove '__index' */
    iter = luaB_ipairsaux;
  }
  if (luaL_getmetafield(L, 1, "__ipairs") == LUA_TNIL) {  /* no metamethod? */
    lua_pushcfunction(L, iter);  /* iteration function */
    lua_pushvalue(L, 1);  /* state */
    lua_pushinteger(L, 0);  /* initial value */
  }
  else {
    lua_pushvalue(L, 1);  /* argument 'self' to metamethod */
    lua_call(L, 1, 3);  /* get 3 values from metamethod */
  }
  return 3;
}
#else
/*
** 'ipairs' function. Returns 'luaB_ipairsaux', given "table", 0.
** (The given "table" may not be a table.)
*/
static int luaB_ipairs (lua_State *L) {
  luaL_checkany(L, 1);
  lua_pushcfunction(L, luaB_ipairsaux);  /* iteration function */
  lua_pushvalue(L, 1);  /* state */
  lua_pushinteger(L, 0);  /* initial value */
  return 3;
}
#endif


static int load_aux (lua_State *L, int status, int envidx) {
  if (l_likely(status == LUA_OK)) {
    if (envidx != 0) {  /* 'env' parameter? */
      lua_pushvalue(L, envidx);  /* environment for loaded function */
      if (!lua_setupvalue(L, -2, 1))  /* set it as 1st upvalue */
        lua_pop(L, 1);  /* remove 'env' if not used by previous call */
    }
    return 1;
  }
  else {  /* error (message is on top of the stack) */
    luaL_pushfail(L);
    lua_insert(L, -2);  /* put before error message */
    return 2;  /* return fail plus error message */
  }
}


static const char *getMode (lua_State *L, int idx) {
  const char *mode = luaL_optstring(L, idx, NULL);
  if (mode != NULL && strchr(mode, 'B') != NULL) {
    /* Lua code cannot use fixed buffers */
    luaL_argerror(L, idx, "invalid mode");
  }
  return mode;
}


static int luaB_loadfile (lua_State *L) {
  const char *fname = luaL_optstring(L, 1, NULL);
  const char *mode = getMode(L, 2);
  int env = (!lua_isnone(L, 3) ? 3 : 0);  /* 'env' index or 0 if no 'env' */
  int status = luaL_loadfilex(L, fname, mode);
  return load_aux(L, status, env);
}


/*
** {======================================================
** Generic Read function
** =======================================================
*/


/*
** Reader for generic 'load' function.
*/
static const char *generic_reader (lua_State *L, void *ud, size_t *size) {
  int *firstcall = cast(int *, ud);
  luaL_checkstack(L, 2, "too many nested functions");
  if (*firstcall)
    *firstcall = 0;
  else
    lua_pop(L, 1);  /* remove previous result */
  lua_pushvalue(L, 1);  /* get function */
  lua_call(L, 0, 1);  /* call it */
  if (lua_isnil(L, -1)) {
    *size = 0;
    return NULL;
  }
  else if (l_unlikely(!lua_isstring(L, -1)))
    luaL_error(L, "reader function must return a string");
  return lua_tolstring(L, -1, size);
}


static int luaB_load (lua_State *L) {
  int status;
  size_t l;
  const char *s = lua_tolstring(L, 1, &l);
  const char *mode = getMode(L, 3);
  int env = (!lua_isnone(L, 4) ? 4 : 0);  /* 'env' index or 0 if no 'env' */
  if (s != NULL) {  /* loading a string? */
    const char *chunkname = luaL_optstring(L, 2, s);
    status = luaL_loadbufferx(L, s, l, chunkname, mode);
  }
  else {  /* loading from a reader function */
    int firstcall = 1;  /* userdata for generic_reader */
    const char *chunkname = luaL_optstring(L, 2, "=(load)");
    luaL_checktype(L, 1, LUA_TFUNCTION);
    status = lua_load(L, generic_reader, &firstcall, chunkname, mode);
  }
  return load_aux(L, status, env);
}

/* }====================================================== */


static int dofilecont (lua_State *L, int d1, lua_KContext d2) {
  (void)d1;  (void)d2;  /* only to match 'lua_Kfunction' prototype */
  return lua_gettop(L) - 1;
}


static int luaB_dofile (lua_State *L) {
  const char *fname = luaL_optstring(L, 1, NULL);
  lua_settop(L, 1);
  if (l_unlikely(luaL_loadfilex(L, fname, "bt") != LUA_OK))
    return lua_error(L);
  lua_callk(L, 0, LUA_MULTRET, 0, dofilecont);
  return dofilecont(L, 0, 0);
}


static int luaB_assert (lua_State *L) {
  if (l_likely(lua_toboolean(L, 1)))  /* condition is true? */
    return lua_gettop(L);  /* return all arguments */
  else {  /* error */
    luaL_checkany(L, 1);  /* there must be a condition */
    lua_remove(L, 1);  /* remove it */
    lua_pushliteral(L, "assertion failed!");  /* default message */
    lua_settop(L, 1);  /* leave only message (default if no other one) */
    return luaB_error(L);  /* call 'error' */
  }
}


static int luaB_select (lua_State *L) {
  int n = lua_gettop(L);
  if (lua_type(L, 1) == LUA_TSTRING && *lua_tostring(L, 1) == '#') {
    lua_pushinteger(L, n-1);
    return 1;
  }
  else {
    lua_Integer i = luaL_checkinteger(L, 1);
    if (i < 0) i = n + i;
    else if (i > n) i = n;
    luaL_argcheck(L, 1 <= i, 1, "index out of range");
    return n - (int)i;
  }
}


/*
** Continuation function for 'pcall' and 'xpcall'. Both functions
** already pushed a 'true' before doing the call, so in case of success
** 'finishpcall' only has to return everything in the stack minus
** 'extra' values (where 'extra' is exactly the number of items to be
** ignored).
*/
static int finishpcall (lua_State *L, int status, lua_KContext extra) {
  if (l_unlikely(status != LUA_OK && status != LUA_YIELD)) {  /* error? */
    lua_pushboolean(L, 0);  /* first result (false) */
    lua_pushvalue(L, -2);  /* error message */
    return 2;  /* return false, msg */
  }
  else
    return lua_gettop(L) - (int)extra;  /* return all results */
}


static int luaB_pcall (lua_State *L) {
  int status;
  luaL_checkany(L, 1);
  lua_pushboolean(L, 1);  /* first result if no errors */
  lua_insert(L, 1);  /* put it in place */
  status = lua_pcallk(L, lua_gettop(L) - 2, LUA_MULTRET, 0, 0, finishpcall);
  return finishpcall(L, status, 0);
}


/*
** Do a protected call with error handling. After 'lua_rotate', the
** stack will have <f, err, true, f, [args...]>; so, the function passes
** 2 to 'finishpcall' to skip the 2 first values when returning results.
*/
static int luaB_xpcall (lua_State *L) {
  int status;
  int n = lua_gettop(L);
  luaL_checktype(L, 2, LUA_TFUNCTION);  /* check error function */
  lua_pushboolean(L, 1);  /* first result */
  lua_pushvalue(L, 1);  /* function */
  lua_rotate(L, 3, 2);  /* move them below function's arguments */
  status = lua_pcallk(L, n - 2, LUA_MULTRET, 2, 2, finishpcall);
  return finishpcall(L, status, 2);
}


static int luaB_tostring (lua_State *L) {
  luaL_checkany(L, 1);
  luaL_tolstring(L, 1, NULL);
  return 1;
}


#if defined(GRIT_POWER_DEFER) || defined(GRIT_POWER_DEFER_OLD)
/* func2close */
static int deferclosek (lua_State *L, int status, lua_KContext ctx) {
  UNUSED(L);
  UNUSED(status);
  UNUSED(ctx);
  return 0;
}


/* __close of a deferred object: call its function with (obj, err) */
static int deferclose (lua_State *L) {
  lua_rawgeti(L, 1, 1);
  lua_insert(L, 1);
  lua_callk(L, lua_gettop(L) - 1, 0, 0, deferclosek);  /* (may yield) */
  return 0;
}


static const char deferkey = 0;  /* registry key of the shared metatable */

static int luaB_defer (lua_State *L) {
  luaL_checktype(L, 1, LUA_TFUNCTION);  /* check defer function */
  lua_createtable(L, 1, 0);  /* to-be-closed object, holding the function */
  lua_pushvalue(L, 1);
  lua_rawseti(L, -2, 1);
  if (lua_rawgetp(L, LUA_REGISTRYINDEX, &deferkey) == LUA_TNIL) {
    lua_pop(L, 1);
    lua_createtable(L, 0, 1);
    lua_pushcfunction(L, deferclose);
    lua_setfield(L, -2, "__close");
    lua_pushvalue(L, -1);
    lua_rawsetp(L, LUA_REGISTRYINDEX, &deferkey);
  }
  lua_setmetatable(L, -2);
  return 1;
}
#endif


#if defined(GRIT_POWER_JOAAT)
static int luaB_joaat (lua_State *L) {
  /* Handling numbers/booleans is an undocumented hand-holding feature */
  const int type = lua_type(L, 1);
  lua_Integer hash;
  if (type != LUA_TNUMBER && type != LUA_TBOOLEAN && type != LUA_TSTRING)
    return luaL_typeerror(L, 1, lua_typename(L, LUA_TSTRING));

  hash = luaglm_tohash(L, 1, lua_toboolean(L, 2));
  lua_pushinteger(L, lua_toboolean(L, 3) ? (lua_Integer)((lua_Unsigned)hash & 0xFFFFFFFFu) : hash);
  return 1;
}
#endif


#if defined(GRIT_POWER_INSPECT)
static int luaB_inspect (lua_State *L) {
  luaL_checkany(L, 1);
  if (lua_isnoneornil(L, 2))
    luaL_inspect(L, 1, 0);
  else {
    luaL_checktype(L, 2, LUA_TTABLE);
    luaL_inspect(L, 1, 2);
  }
  return 1;
}
#endif


#if defined(GRIT_POWER_STRICT)
/*
** {======================================================
** strict: errors for undefined globals
** =======================================================
*/

/* key, in a strict metatable, of the metatable it replaced (or false) */
static const char strictkey = 0;

#define STRICT_NAMEMAX	64


static int strict_lower (char c) {
  return (c >= 'A' && c <= 'Z') ? c - 'A' + 'a' : (unsigned char)c;
}


/*
** Edit distance between 'a' and 'b', ignoring ASCII case, where a swap
** of two neighbours costs one edit (optimal string alignment).
*/
static size_t strict_distance (const char *a, size_t la, const char *b, size_t lb) {
  size_t r0[STRICT_NAMEMAX + 1], r1[STRICT_NAMEMAX + 1], r2[STRICT_NAMEMAX + 1];
  size_t i, j;
  for (j = 0; j <= lb; j++)
    r1[j] = j;
  for (i = 1; i <= la; i++) {
    r2[0] = i;
    for (j = 1; j <= lb; j++) {
      int ca = strict_lower(a[i - 1]), cb = strict_lower(b[j - 1]);
      size_t v = r1[j - 1] + (ca != cb);
      if (r1[j] + 1 < v)
        v = r1[j] + 1;
      if (r2[j - 1] + 1 < v)
        v = r2[j - 1] + 1;
      if (i > 1 && j > 1 && ca == strict_lower(b[j - 2]) &&
          strict_lower(a[i - 2]) == cb && r0[j - 2] + 1 < v)
        v = r0[j - 2] + 1;
      r2[j] = v;
    }
    memcpy(r0, r1, sizeof(r1));
    memcpy(r1, r2, sizeof(r2));
  }
  return r1[lb];
}


/*
** Looks among the string keys of the table at 't' for the name closest
** to 'name', keeping the best so far (and its distance) at 'best'.
*/
static void strict_consider (lua_State *L, int t, const char *name, size_t len, int best, size_t *bestd) {
  size_t steps = 0;
  size_t most = (len <= 2) ? 0 : (len / 3 < 1) ? 1 : (len / 3 > 3) ? 3 : len / 3;
  if (!lua_istable(L, t))
    return;
  lua_pushnil(L);
  while (lua_next(L, t)) {
    luaL_hooksteps(L, &steps, 1);
    lua_pop(L, 1);
    if (lua_type(L, -1) == LUA_TSTRING) {
      size_t kl;
      const char *k = lua_tolstring(L, -1, &kl);
      size_t diff = (kl > len) ? kl - len : len - kl;
      if (kl <= STRICT_NAMEMAX && diff <= most && strlen(k) == kl &&
          !(kl == len && memcmp(k, name, len) == 0)) {
        size_t d = strict_distance(name, len, k, kl);
        if (d <= most && (d < *bestd || (d == *bestd &&
            strcmp(k, lua_tostring(L, best)) < 0))) {
          *bestd = d;
          lua_pushvalue(L, -1);
          lua_replace(L, best);
        }
      }
    }
  }
}


/*
** Raises "<what> '<name>'", with the closest name of 'env', the declared
** names and the replaced '__index' table as a suggestion.
*/
static int strict_error (lua_State *L, const char *what, int env, int declared, int oldindex) {
  const char *name = lua_tostring(L, 2);
  size_t len = lua_rawlen(L, 2), bestd = (size_t)-1;
  int best;
  luaL_checkstack(L, 8, "strict");
  lua_pushliteral(L, "");
  best = lua_gettop(L);
  if (len <= STRICT_NAMEMAX && strlen(name) == len) {
    strict_consider(L, env, name, len, best, &bestd);
    strict_consider(L, declared, name, len, best, &bestd);
    strict_consider(L, oldindex, name, len, best, &bestd);
  }
  luaL_where(L, 1);
  if (bestd != (size_t)-1)
    lua_pushfstring(L, "%s '%s' (did you mean '%s'?)", what, name, lua_tostring(L, best));
  else
    lua_pushfstring(L, "%s '%s'", what, name);
  lua_concat(L, 2);
  return lua_error(L);
}


/* __index (t, k); upvalues: the declared names, the replaced __index */
static int strict_index (lua_State *L) {
  lua_settop(L, 2);
  if (!lua_isnil(L, lua_upvalueindex(2))) {
    if (lua_isfunction(L, lua_upvalueindex(2))) {
      lua_pushvalue(L, lua_upvalueindex(2));
      lua_pushvalue(L, 1);
      lua_pushvalue(L, 2);
      lua_call(L, 2, 1);
    }
    else {
      lua_pushvalue(L, 2);
      lua_gettable(L, lua_upvalueindex(2));
    }
    if (!lua_isnil(L, -1))
      return 1;
    lua_pop(L, 1);
  }
  if (lua_type(L, 2) != LUA_TSTRING) {
    lua_pushnil(L);
    return 1;
  }
  lua_pushvalue(L, 2);
  if (lua_rawget(L, lua_upvalueindex(1)) != LUA_TNIL) {  /* declared */
    lua_pushnil(L);
    return 1;
  }
  lua_pop(L, 1);
  return strict_error(L, "undefined global", 1, lua_upvalueindex(1), lua_upvalueindex(2));
}


/*
** __newindex (t, k, v); upvalues: the declared names, the replaced
** __newindex and __index. A new name is declared when it is assigned
** in a main chunk or from C; elsewhere that is an error.
*/
static int strict_newindex (lua_State *L) {
  lua_settop(L, 3);
  if (lua_type(L, 2) == LUA_TSTRING) {
    lua_pushvalue(L, 2);
    if (lua_rawget(L, lua_upvalueindex(1)) == LUA_TNIL) {
      lua_Debug ar;
      if (lua_getstack(L, 1, &ar) && lua_getinfo(L, "S", &ar) &&
          strcmp(ar.what, "main") != 0 && strcmp(ar.what, "C") != 0)
        return strict_error(L, "assignment to undeclared global", 1, lua_upvalueindex(1), lua_upvalueindex(3));
      lua_pushvalue(L, 2);
      lua_pushboolean(L, 1);
      lua_rawset(L, lua_upvalueindex(1));
    }
    lua_pop(L, 1);
  }
  if (lua_isfunction(L, lua_upvalueindex(2))) {
    lua_pushvalue(L, lua_upvalueindex(2));
    lua_insert(L, 1);
    lua_call(L, 3, 0);
  }
  else if (!lua_isnil(L, lua_upvalueindex(2)))
    lua_settable(L, lua_upvalueindex(2));
  else
    lua_rawset(L, 1);
  return 0;
}


static int luaB_strict (lua_State *L) {
  int on = lua_isnone(L, 2) || lua_toboolean(L, 2);
  int strict;
  if (lua_isnoneornil(L, 1)) {
    lua_settop(L, 1);
    lua_pushglobaltable(L);
    lua_replace(L, 1);
  }
  luaL_checktype(L, 1, LUA_TTABLE);
  lua_settop(L, 1);
  if (!lua_getmetatable(L, 1))
    lua_pushnil(L);  /* 2: the current metatable */
  strict = lua_istable(L, 2) && lua_rawgetp(L, 2, &strictkey) != LUA_TNIL;
  if (!strict)
    lua_settop(L, 2);
  if (on == strict) {  /* nothing to do */
    lua_settop(L, 1);
    return 1;
  }
  if (!on) {  /* put back the metatable strict replaced */
    if (!lua_istable(L, 3))
      lua_pushnil(L);
    lua_setmetatable(L, 1);
    lua_settop(L, 1);
    return 1;
  }
  lua_newtable(L);  /* 3: the strict metatable */
  if (lua_istable(L, 2)) {  /* keeps the other fields of the old one */
    lua_pushnil(L);
    while (lua_next(L, 2)) {
      if (lua_type(L, -2) == LUA_TSTRING &&
          (strcmp(lua_tostring(L, -2), "__index") == 0 ||
           strcmp(lua_tostring(L, -2), "__newindex") == 0)) {
        lua_pop(L, 1);
        continue;
      }
      lua_pushvalue(L, -2);
      lua_insert(L, -2);
      lua_rawset(L, 3);
    }
  }
  lua_newtable(L);  /* 4: the declared names */
  lua_pushvalue(L, 4);
  if (lua_istable(L, 2))
    lua_getfield(L, 2, "__index");
  else
    lua_pushnil(L);
  lua_pushcclosure(L, strict_index, 2);
  lua_setfield(L, 3, "__index");
  lua_pushvalue(L, 4);
  if (lua_istable(L, 2)) {
    lua_getfield(L, 2, "__newindex");
    lua_getfield(L, 2, "__index");
  }
  else {
    lua_pushnil(L);
    lua_pushnil(L);
  }
  lua_pushcclosure(L, strict_newindex, 3);
  lua_setfield(L, 3, "__newindex");
  if (lua_istable(L, 2))
    lua_pushvalue(L, 2);
  else
    lua_pushboolean(L, 0);
  lua_rawsetp(L, 3, &strictkey);
  lua_pushvalue(L, 3);
  lua_setmetatable(L, 1);
  lua_settop(L, 1);
  return 1;
}

/* }====================================================== */
#endif


#if defined(GRIT_POWER_WOW)
static int luaB_scrub (lua_State *L) {
  int i;
  const int top = lua_gettop(L);
  for (i = 1; i <= top; i++) {
    const int type = lua_type(L, i);
    if ((type >= LUA_TTABLE && type != LUA_TVECTOR) || type == LUA_TLIGHTUSERDATA) {
      lua_pushnil(L);
      lua_replace(L, i);
    }
  }
  return top;
}
#endif


static const luaL_Reg base_funcs[] = {
  {"assert", luaB_assert},
  {"collectgarbage", luaB_collectgarbage},
  {"dofile", luaB_dofile},
  {"error", luaB_error},
  {"getmetatable", luaB_getmetatable},
  {"ipairs", luaB_ipairs},
  {"loadfile", luaB_loadfile},
  {"load", luaB_load},
  {"next", luaB_next},
  {"pairs", luaB_pairs},
#if defined(GRIT_POWER_EACH)
  {"each", luaB_each},
#endif
#if defined(GRIT_POWER_INSPECT)
  {"inspect", luaB_inspect},
#endif
#if defined(GRIT_POWER_STRICT)
  {"strict", luaB_strict},
#endif
  {"pcall", luaB_pcall},
  {"print", luaB_print},
  {"warn", luaB_warn},
  {"rawequal", luaB_rawequal},
  {"rawlen", luaB_rawlen},
  {"rawget", luaB_rawget},
  {"rawset", luaB_rawset},
  {"select", luaB_select},
  {"setmetatable", luaB_setmetatable},
  {"tonumber", luaB_tonumber},
  {"tostring", luaB_tostring},
  {"type", luaB_type},
  {"xpcall", luaB_xpcall},
#if defined(GRIT_POWER_DEFER_OLD)
  {"defer", luaB_defer},
#elif defined(GRIT_POWER_DEFER)
  {"func2close", luaB_defer},
#endif
#if defined(GRIT_POWER_JOAAT)
  {"joaat", luaB_joaat},
#endif
#if defined(GRIT_POWER_WOW)
  {"scrub", luaB_scrub},
#endif
  /* placeholders */
  {LUA_GNAME, NULL},
  {"_VERSION", NULL},
  {NULL, NULL}
};


/* GLSL Functions */
static const luaL_Reg glsl_funcs[] = {
  {"vec", luaglm_vec},
  {"vec2", luaglm_vec2},
  {"vec3", luaglm_vec3},
  {"vec4", luaglm_vec4},
  {"ivec", luaglm_ivec},
  {"ivec2", luaglm_ivec2},
  {"ivec3", luaglm_ivec3},
  {"ivec4", luaglm_ivec4},
  {"bvec", luaglm_bvec},
  {"bvec2", luaglm_bvec2},
  {"bvec3", luaglm_bvec3},
  {"bvec4", luaglm_bvec4},
  {"mat", luaglm_mat},
  {"mat2", luaglm_mat2x2}, {"mat2x2", luaglm_mat2x2},
  {"mat3", luaglm_mat3x3}, {"mat3x3", luaglm_mat3x3},
  {"mat4", luaglm_mat4x4}, {"mat4x4", luaglm_mat4x4},
  {"quat", luaglm_quat},
  /* 8.1. Angle and Trigonometry Functions */
  {"radians", luaglm_rad},
  {"degrees", luaglm_deg},
  {"sin", luaglm_sin},
  {"cos", luaglm_cos},
  {"tan", luaglm_tan},
  {"asin", luaglm_asin},
  {"acos", luaglm_acos},
  {"atan", luaglm_atan},
  {"sinh", luaglm_sinh},
  {"cosh", luaglm_cosh},
  {"tanh", luaglm_tanh},
  {"asinh", luaglm_asinh},
  {"acosh", luaglm_acosh},
  {"atanh", luaglm_atanh},
  /* 8.2. Exponential Functions */
  {"pow", luaglm_pow},
  {"exp", luaglm_exp},
  {"log", luaglm_log},
  {"exp2", luaglm_exp2},
  {"log2", luaglm_log2},
  {"sqrt", luaglm_sqrt},
  {"inversesqrt", luaglm_invsqrt},
  /* 8.3. Common Functions */
  {"abs", luaglm_abs},
  {"sign", luaglm_sign},
  {"floor", luaglm_floor},
  {"trunc", luaglm_trunc},
  {"round", luaglm_round},
  {"roundEven", luaglm_roundEven},
  {"ceil", luaglm_ceil},
  {"fract", luaglm_fract},
  {"mod", luaglm_mod},
  {"modf", luaglm_modf},
  {"min", luaglm_min},
  {"max", luaglm_max},
  {"clamp", luaglm_clamp},
  {"mix", luaglm_mix},
  {"step", luaglm_step},
  {"smoothstep", luaglm_smoothstep},
  {"isnan", luaglm_isnan},
  {"isinf", luaglm_isinf},
  {"fma", luaglm_fma},
  {"frexp", luaglm_frexp},
  {"ldexp", luaglm_ldexp},
  /* 8.5. Geometric Functions */
  {"length", luaglm_length},
  {"distance", luaglm_distance},
  {"dot", luaglm_dot},
  {"cross", luaglm_cross},
  {"normalize", luaglm_normalize},
  {"faceforward", luaglm_faceforward},
  {"reflect", luaglm_reflect},
  {"refract", luaglm_refract},
  /* 8.6 Matrix Functions */
  {"matrixCompMult", luaglm_matrixcompmult},
  {"outerProduct", luaglm_outerproduct},
  {"transpose", luaglm_transpose},
  {"determinant", luaglm_det},
  {"inverse", luaglm_inverse},
  /* 8.7. Vector Relational Functions */
  {"lessThan", luaglm_lessThan},
  {"lessThanEqual", luaglm_lessThanEqual},
  {"greaterThan", luaglm_greaterThan},
  {"greaterThanEqual", luaglm_greaterThanEqual},
  {"equal", luaglm_equal},
  {"notEqual", luaglm_notEqual},
  {"any", luaglm_any},
  {"all", luaglm_all},
  {"not_", luaglm_not},
  /* 8.8. Integer Functions */
  {"bitfieldExtract", luaglm_bitfieldExtract},
  {"bitfieldInsert", luaglm_bitfieldInsert},
  {"bitfieldReverse", luaglm_bitfieldReverse},
  {"bitCount", luaglm_bitCount},
  {"findLSB", luaglm_findLSB},
  {"findMSB", luaglm_findMSB},
  {NULL, NULL}
};


/* 8.X. Extensions */
static const luaL_Reg glsl_ext[] = {
  {"approx", luaglm_approx},
  {"angle", luaglm_angle},
  {"axis", luaglm_quat_axis},
  {"quat_for", luaglm_quat_for},
  {"slerp", luaglm_slerp},
  {"perlin", luaglm_perlin},
  {"translate", luaglm_translate},
  {"scale", luaglm_scale},
  {"rotate", luaglm_rotate},
  {"frustum", luaglm_frustum},
  {"ortho", luaglm_ortho},
  {"perspective", luaglm_perspective},
  {"project", luaglm_project},
  {"unproject", luaglm_unproject},
  {"lookat", luaglm_lookat},
  {"billboard", luaglm_billboard},
  {"compose", luaglm_compose},
  {"decompose", luaglm_decompose},
  {"from_euler", luaglm_from_euler},
  {"to_euler", luaglm_to_euler},
  /* Compatibility Functions */
  {"lerp", luaglm_mix},
  {"inv", luaglm_inverse},
  {"norm", luaglm_normalize},
  /* 8.Z. Constants */
  {"epsilon", NULL},
  {NULL, NULL}
};


#if defined(LUAGLM_COMPAT_GLM_CPP)
/* grit-lua Compatibility functions */
static const luaL_Reg glsl_compat[] = {
  {"vector", luaglm_vec},
  {"vector2", luaglm_vec2},
  {"vector3", luaglm_vec3},
  {"vector4", luaglm_vec4},
  {"qua", luaglm_quat},
  {"inv", luaglm_inverse},
  {"norm", luaglm_normalize},
  {"slerp", luaglm_slerp},
  {NULL, NULL}
};
#endif


LUAMOD_API int luaopen_glm (lua_State *L) {
  luaL_newlib(L, glsl_ext);
  lua_pushnumber(L, cast_num(FLT_EPSILON));
  lua_setfield(L, -2, "epsilon");
  return 1;
}


LUAMOD_API int luaopen_base (lua_State *L) {
  /* open lib into global table */
  lua_pushglobaltable(L);
  luaL_setfuncs(L, base_funcs, 0);
  luaL_setfuncs(L, glsl_funcs, 0);
#if defined(LUAGLM_COMPAT_GLM_CPP)
  luaL_setfuncs(L, glsl_compat, 0);
#endif
  /* open the GLSL extensions into the global 'glm' */
  luaL_requiref(L, LUA_GLMLIBNAME, luaopen_glm, 1);
  lua_pop(L, 1);
  /* set global _G */
  lua_pushvalue(L, -1);
  lua_setfield(L, -2, LUA_GNAME);
  /* set global _VERSION */
  lua_pushliteral(L, LUA_VERSION);
  lua_setfield(L, -2, "_VERSION");
#if defined(GRIT_POWER_FASTCALL)
  lua_setfastcall(L, LUA_FASTTYPE, luaB_type);
  lua_setfastcall(L, LUA_FASTRAWEQUAL, luaB_rawequal);
  lua_setfastcall(L, LUA_FASTRAWGET, luaB_rawget);
  lua_setfastcall(L, LUA_FASTVEC2, luaglm_vec2);
  lua_setfastcall(L, LUA_FASTVEC3, luaglm_vec3);
  lua_setfastcall(L, LUA_FASTVEC4, luaglm_vec4);
  lua_setfastcall(L, LUA_FASTLENGTH, luaglm_length);
  lua_setfastcall(L, LUA_FASTDISTANCE, luaglm_distance);
  lua_setfastcall(L, LUA_FASTDOT, luaglm_dot);
#endif
  return 1;
}

