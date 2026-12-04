#define ltasklib_c
#define LUA_LIB

#include "lprefix.h"


#include <limits.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#if defined(__cplusplus) && __cplusplus >= 201103L
  #include <chrono>
  #include <thread>
  #define TASK_CLOCK_CHRONO
#elif defined(_WIN32)
  #define WIN32_LEAN_AND_MEAN
  #include <windows.h>
  #define TASK_CLOCK_WIN
#elif (defined(__unix__) || defined(__APPLE__)) && !defined(LUA_USE_C89)
  #include <unistd.h>
  #define TASK_CLOCK_POSIX
#endif

#include "lua.h"

#include "lauxlib.h"
#include "lualib.h"


#define TASK_SCHEDULER "task.scheduler"
#define TASK_FUTURE "task.future"

#define SCHED (lua_upvalueindex(1))

#define TASK_STALE_MIN 64

enum {
  UV_PENDING = 1,
  UV_WAKE,
  UV_WAITING,
  UV_BOUND,
  UV_RETHROWN,
  UV_HANDLER,
  UV_CLOCK,
  UV_QUEUE,
  UV_DRAIN,
  UV_COUNT = UV_DRAIN
};

enum {
  FUV_VALUES = 1,
  FUV_WAITERS,
  FUV_TRACE,
  FUV_THREAD,
  FUV_COUNT = FUV_THREAD
};

enum {
  KIND_RESUME,
  KIND_WAIT,
  KIND_TIMEOUT
};

enum { FUTURE_PENDING, FUTURE_RESOLVED, FUTURE_REJECTED };

enum { CO_RUNNING, CO_SUSPENDED, CO_NORMAL, CO_DEAD };

typedef struct Entry {
  double at;
  double start;
  lua_Integer seq;
  int kind;
} Entry;

typedef struct Scheduler {
  Entry *heap;
  size_t n;
  size_t cap;
  size_t live;
  lua_Integer seq;
  double now;
  double origin;
  int stepping;
  int settling;  /* a settle is waking waiters (further up the C stack) */
  lua_Integer qhead, qtail;  /* the wake queue (UV_QUEUE): pairs of waiters, future */
} Scheduler;

typedef struct Future {
  int state;
  int observed;
  int n;
} Future;

static const char TIMEOUT_MARK = 0;


static double systemms (void) {
#if defined(TASK_CLOCK_CHRONO)
  return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now().time_since_epoch()).count();
#elif defined(TASK_CLOCK_WIN)
  LARGE_INTEGER freq, now;
  QueryPerformanceFrequency(&freq);
  QueryPerformanceCounter(&now);
  return (double)now.QuadPart * 1000.0 / (double)freq.QuadPart;
#elif defined(TASK_CLOCK_POSIX) && defined(CLOCK_MONOTONIC)
  struct timespec spec;
  if (clock_gettime(CLOCK_MONOTONIC, &spec) != 0)
    return (double)clock() * 1000.0 / CLOCKS_PER_SEC;
  return (double)spec.tv_sec * 1000.0 + (double)spec.tv_nsec / 1e6;
#else
  return (double)clock() * 1000.0 / CLOCKS_PER_SEC;
#endif
}


static void sleepms (double ms) {
  if (!(ms > 0))
    return;
  if (ms > 1e9)
    ms = 1e9;
#if defined(TASK_CLOCK_CHRONO)
  std::this_thread::sleep_for(std::chrono::duration<double, std::milli>(ms));
#elif defined(TASK_CLOCK_WIN)
  Sleep((DWORD)ceil(ms));
#elif defined(TASK_CLOCK_POSIX)
  {
    struct timespec spec;
    spec.tv_sec = (time_t)(ms / 1000.0);
    spec.tv_nsec = (long)((ms - (double)spec.tv_sec * 1000.0) * 1e6);
    nanosleep(&spec, NULL);
  }
#endif
}


static Scheduler *sched (lua_State *L) {
  return (Scheduler *)lua_touserdata(L, SCHED);
}


static void getuv (lua_State *L, int uv) {
  lua_getiuservalue(L, SCHED, uv);
}


static void uvget (lua_State *L, int uv, int key) {
  key = lua_absindex(L, key);
  getuv(L, uv);
  lua_pushvalue(L, key);
  lua_rawget(L, -2);
  lua_remove(L, -2);
}


static void uvset (lua_State *L, int uv, int key) {
  key = lua_absindex(L, key);
  getuv(L, uv);
  lua_pushvalue(L, key);
  lua_pushvalue(L, -3);
  lua_rawset(L, -3);
  lua_pop(L, 2);
}


static void uvclear (lua_State *L, int uv, int key) {
  key = lua_absindex(L, key);
  lua_pushnil(L);
  uvset(L, uv, key);
}


static double clockvalue (lua_State *L) {
  getuv(L, UV_CLOCK);
  if (lua_isfunction(L, -1)) {
    double now;
    int isnum;
    lua_call(L, 0, 1);
    now = (double)lua_tonumberx(L, -1, &isnum);
    if (!isnum)
      luaL_error(L, "the task clock returned a %s value, not a number", luaL_typename(L, -1));
    lua_pop(L, 1);
    return now;
  }
  lua_pop(L, 1);
  return systemms() - sched(L)->origin;
}


static double base (lua_State *L) {
  Scheduler *s = sched(L);
  return s->stepping ? s->now : clockvalue(L);
}


static int costatus (lua_State *L, lua_State *co) {
  if (L == co)
    return CO_RUNNING;
  switch (lua_status(co)) {
    case LUA_YIELD:
      return CO_SUSPENDED;
    case LUA_OK: {
      lua_Debug ar;
      if (lua_getstack(co, 0, &ar))
        return CO_NORMAL;
      return lua_gettop(co) == 0 ? CO_DEAD : CO_SUSPENDED;
    }
    default:
      return CO_DEAD;
  }
}


static int pendingargs (lua_State *co) {
  return lua_gettop(co) - (lua_status(co) == LUA_OK ? 1 : 0);
}


static void checkco (lua_State *L, lua_State *co, int n) {
  if (!lua_checkstack(co, n))
    luaL_error(L, "task stack overflow");
}


static int before (const Entry *a, const Entry *b) {
  return a->at < b->at || (a->at == b->at && a->seq < b->seq);
}


static void siftup (Scheduler *s, size_t at) {
  Entry e = s->heap[at];
  while (at > 0) {
    size_t parent = (at - 1) / 2;
    if (!before(&e, &s->heap[parent]))
      break;
    s->heap[at] = s->heap[parent];
    at = parent;
  }
  s->heap[at] = e;
}


static void siftdown (Scheduler *s, size_t at) {
  Entry e = s->heap[at];
  for (;;) {
    size_t least = 2 * at + 1;
    if (least >= s->n)
      break;
    if (least + 1 < s->n && before(&s->heap[least + 1], &s->heap[least]))
      least++;
    if (!before(&s->heap[least], &e))
      break;
    s->heap[at] = s->heap[least];
    at = least;
  }
  s->heap[at] = e;
}


static void heappop (Scheduler *s) {
  s->heap[0] = s->heap[--s->n];
  if (s->n > 0)
    siftdown(s, 0);
}


static void heapgrow (lua_State *L, Scheduler *s) {
  void *ud;
  lua_Alloc alloc = lua_getallocf(L, &ud);
  size_t cap = s->cap ? s->cap * 2 : 16;
  Entry *heap;
  if (cap > (size_t)-1 / sizeof(Entry))
    luaL_error(L, "too many scheduled tasks");
  heap = (Entry *)alloc(ud, s->heap, s->cap * sizeof(Entry), cap * sizeof(Entry));
  if (heap == NULL)
    luaL_error(L, "not enough memory");
  s->heap = heap;
  s->cap = cap;
}


static void compact (lua_State *L) {
  Scheduler *s = sched(L);
  size_t i, kept = 0, stale = s->n - s->live;
  if (stale < TASK_STALE_MIN || stale * 2 <= s->n)
    return;
  getuv(L, UV_PENDING);
  for (i = 0; i < s->n; i++) {
    if (lua_rawgeti(L, -1, s->heap[i].seq) != LUA_TNIL)
      s->heap[kept++] = s->heap[i];
    lua_pop(L, 1);
  }
  lua_pop(L, 1);
  s->n = kept;
  for (i = kept / 2; i-- > 0;)
    siftdown(s, i);
}


static void unschedule (lua_State *L, int ti) {
  Scheduler *s = sched(L);
  ti = lua_absindex(L, ti);
  uvget(L, UV_WAKE, ti);
  if (lua_isinteger(L, -1)) {
    lua_Integer seq = lua_tointeger(L, -1);
    getuv(L, UV_PENDING);
    lua_pushnil(L);
    lua_rawseti(L, -2, seq);
    lua_pop(L, 1);
    uvclear(L, UV_WAKE, ti);
    s->live--;
    compact(L);
  }
  lua_pop(L, 1);
}


static void schedule (lua_State *L, int ti, double at, double start, int kind) {
  Scheduler *s = sched(L);
  Entry e;
  ti = lua_absindex(L, ti);
  unschedule(L, ti);
  if (s->n == s->cap)
    heapgrow(L, s);
  e.at = at;
  e.start = start;
  e.seq = ++s->seq;
  e.kind = kind;
  getuv(L, UV_PENDING);
  lua_pushvalue(L, ti);
  lua_rawseti(L, -2, e.seq);
  lua_pop(L, 1);
  lua_pushinteger(L, e.seq);
  uvset(L, UV_WAKE, ti);
  s->heap[s->n++] = e;
  siftup(s, s->n - 1);
  s->live++;
}


static const Entry *peek (lua_State *L) {
  Scheduler *s = sched(L);
  getuv(L, UV_PENDING);
  while (s->n > 0) {
    int live = lua_rawgeti(L, -1, s->heap[0].seq) != LUA_TNIL;
    lua_pop(L, 1);
    if (live) {
      lua_pop(L, 1);
      return &s->heap[0];
    }
    heappop(s);
  }
  lua_pop(L, 1);
  return NULL;
}


static double offset (lua_State *L, int arg) {
  double time = (double)luaL_checknumber(L, arg);
  return time > 0 ? time : 0;
}


static const char *message (lua_State *L, int err) {
  const char *msg = lua_tostring(L, err);
  if (msg == NULL) {
    if (luaL_callmeta(L, err, "__tostring") && lua_type(L, -1) == LUA_TSTRING)
      return lua_tostring(L, -1);
    msg = lua_pushfstring(L, "(error object is a %s value)", luaL_typename(L, err));
  }
  return msg;
}


static int msgh (lua_State *L) {
  luaL_traceback(L, L, message(L, 1), 1);
  return 1;
}


static int describe (lua_State *L) {
  lua_State *co = lua_tothread(L, 1);
  luaL_traceback(L, co, message(L, 2), 0);
  return 1;
}


static void reporterror (lua_State *L, int msg, int ti) {
  int top = lua_gettop(L);
  msg = lua_absindex(L, msg);
  if (ti)
    ti = lua_absindex(L, ti);
  getuv(L, UV_HANDLER);
  if (lua_isfunction(L, -1)) {
    lua_pushvalue(L, msg);
    if (ti)
      lua_pushvalue(L, ti);
    else
      lua_pushnil(L);
    if (lua_pcall(L, 2, 0, 0) == LUA_OK) {
      lua_settop(L, top);
      return;
    }
    fprintf(stderr, "task: the error handler failed: %s\n", lua_isstring(L, -1) ? lua_tostring(L, -1) : "?");
  }
  fprintf(stderr, "task: %s\n", lua_isstring(L, msg) ? lua_tostring(L, msg) : "?");
  fflush(stderr);
  lua_settop(L, top);
}


static Future *tofuture (lua_State *L, int idx) {
  return (Future *)luaL_checkudata(L, idx, TASK_FUTURE);
}


static int newfuture (lua_State *L) {
  Future *f = (Future *)lua_newuserdatauv(L, sizeof(Future), FUV_COUNT);
  f->state = FUTURE_PENDING;
  f->observed = 0;
  f->n = 0;
  luaL_setmetatable(L, TASK_FUTURE);
  return lua_gettop(L);
}


static int pushvalues (lua_State *L, int fi) {
  Future *f = (Future *)lua_touserdata(L, fi);
  int i;
  luaL_checkstack(L, f->n + 1, "too many values");
  lua_getiuservalue(L, fi, FUV_VALUES);
  for (i = 1; i <= f->n; i++)
    lua_rawgeti(L, -i, i);
  lua_remove(L, -(f->n + 1));
  return f->n;
}


static void addwaiter (lua_State *L, int fi, int wi) {
  wi = lua_absindex(L, wi);
  if (lua_getiuservalue(L, fi, FUV_WAITERS) != LUA_TTABLE) {
    lua_pop(L, 1);
    lua_newtable(L);
    lua_pushvalue(L, -1);
    lua_setiuservalue(L, fi, FUV_WAITERS);
  }
  lua_pushvalue(L, wi);
  lua_rawseti(L, -2, (lua_Integer)lua_rawlen(L, -2) + 1);
  lua_pop(L, 1);
}


static void removewaiter (lua_State *L, int fi, int wi) {
  wi = lua_absindex(L, wi);
  if (lua_getiuservalue(L, fi, FUV_WAITERS) == LUA_TTABLE) {
    lua_Integer i, n = (lua_Integer)lua_rawlen(L, -1);
    for (i = 1; i <= n; i++) {
      int found;
      lua_rawgeti(L, -1, i);
      found = lua_rawequal(L, -1, wi);
      lua_pop(L, 1);
      if (found) {
        for (; i < n; i++) {
          lua_rawgeti(L, -1, i + 1);
          lua_rawseti(L, -2, i);
        }
        lua_pushnil(L);
        lua_rawseti(L, -2, n);
        break;
      }
    }
  }
  lua_pop(L, 1);
}


static void stopwaiting (lua_State *L, int ti) {
  ti = lua_absindex(L, ti);
  uvget(L, UV_WAITING, ti);
  if (!lua_isnil(L, -1)) {
    removewaiter(L, lua_gettop(L), ti);
    uvclear(L, UV_WAITING, ti);
  }
  lua_pop(L, 1);
}


static void resumetask (lua_State *L, int ti, int nargs);


static void callsettled (lua_State *L, int fn, int fi) {
  Future *f = (Future *)lua_touserdata(L, fi);
  int top = lua_gettop(L), n;
  lua_pushcfunction(L, msgh);
  lua_pushvalue(L, fn);
  lua_pushboolean(L, f->state == FUTURE_RESOLVED);
  n = pushvalues(L, fi);
  if (lua_pcall(L, n + 1, 0, top + 1) != LUA_OK)
    reporterror(L, -1, 0);
  lua_settop(L, top);
}


/* wakes the waiters (in the table at 'wt') of the settled future at 'fi' */
static void wake (lua_State *L, int wt, int fi) {
  int top = lua_gettop(L);
  lua_Integer w, count = (lua_Integer)lua_rawlen(L, wt);
  for (w = 1; w <= count; w++) {
    int wi = top + 1;
    lua_rawgeti(L, wt, w);
    if (lua_isthread(L, wi)) {
      int waits;
      uvget(L, UV_WAITING, wi);
      waits = lua_rawequal(L, -1, fi);
      lua_pop(L, 1);
      if (waits) {
        uvclear(L, UV_WAITING, wi);
        unschedule(L, wi);
        if (costatus(L, lua_tothread(L, wi)) == CO_SUSPENDED)
          resumetask(L, wi, 0);
      }
    }
    else
      callsettled(L, wi, fi);
    lua_settop(L, top);
  }
}


/* wakes everything in the wake queue, oldest first (run protected by settle) */
static int drain (lua_State *L) {
  Scheduler *s = sched(L);
  lua_settop(L, 0);
  getuv(L, UV_QUEUE);
  while (s->qhead < s->qtail) {
    lua_Integer at = s->qhead;
    lua_rawgeti(L, 1, at + 1);
    lua_rawgeti(L, 1, at + 2);
    lua_pushnil(L);
    lua_rawseti(L, 1, at + 1);
    lua_pushnil(L);
    lua_rawseti(L, 1, at + 2);
    s->qhead = at + 2;
    wake(L, 2, 3);
    lua_settop(L, 1);
  }
  s->qhead = s->qtail = 0;
  return 0;
}


/*
** The waiters wake through a queue rather than straight from here: a woken
** task (or onsettled callback) that settles another future would otherwise
** nest a settle inside this one, and a long enough chain of futures would
** overflow the C stack, killing a task and stranding everything after it.
** Only the outermost settle drains the queue, so a settle inside a woken
** waiter queues its own waiters and returns; they all still wake before the
** outermost settle returns.
*/
static int settle (lua_State *L, int fi, int state, int first, int n, int trace) {
  Scheduler *s = sched(L);
  Future *f = (Future *)lua_touserdata(L, fi);
  int i, top = lua_gettop(L);
  if (f->state != FUTURE_PENDING)
    return 0;
  lua_createtable(L, n, 0);
  for (i = 0; i < n; i++) {
    lua_pushvalue(L, first + i);
    lua_rawseti(L, -2, i + 1);
  }
  lua_setiuservalue(L, fi, FUV_VALUES);
  if (trace) {
    lua_pushvalue(L, trace);
    lua_setiuservalue(L, fi, FUV_TRACE);
  }
  lua_pushnil(L);
  lua_setiuservalue(L, fi, FUV_THREAD);
  f->n = n;
  f->state = state;
  if (lua_getiuservalue(L, fi, FUV_WAITERS) != LUA_TTABLE) {
    lua_settop(L, top);
    return 1;
  }
  lua_pushnil(L);
  lua_setiuservalue(L, fi, FUV_WAITERS);
  getuv(L, UV_QUEUE);
  lua_pushvalue(L, top + 1);
  lua_rawseti(L, -2, s->qtail + 1);
  lua_pushvalue(L, fi);
  lua_rawseti(L, -2, s->qtail + 2);
  s->qtail += 2;
  if (!s->settling) {
    int status;
    s->settling = 1;
    getuv(L, UV_DRAIN);
    status = lua_pcall(L, 0, 0, 0);
    s->settling = 0;  /* what an error leaves in the queue wakes with the next settle */
    if (status != LUA_OK)
      lua_error(L);
  }
  lua_settop(L, top);
  return 1;
}


static void rejectwith (lua_State *L, int fi, int level) {
  int err = lua_gettop(L);
  luaL_traceback(L, L, message(L, err), level);
  settle(L, fi, FUTURE_REJECTED, err, 1, lua_gettop(L));
  lua_settop(L, err - 1);
}


static int results (lua_State *L, int fi) {
  Future *f = (Future *)lua_touserdata(L, fi);
  f->observed = 1;
  if (f->state == FUTURE_RESOLVED)
    return pushvalues(L, fi);
  lua_getiuservalue(L, fi, FUV_VALUES);
  lua_rawgeti(L, -1, 1);
  if (lua_pushthread(L) == 0) {
    lua_createtable(L, 2, 0);
    lua_pushvalue(L, -3);
    lua_rawseti(L, -2, 1);
    lua_getiuservalue(L, fi, FUV_TRACE);
    lua_rawseti(L, -2, 2);
    uvset(L, UV_RETHROWN, -2);
  }
  lua_pop(L, 1);
  return lua_error(L);
}


static void finish (lua_State *L, int ti, lua_State *co, int status, int nres) {
  int top = lua_gettop(L);
  int fi = top + 1;
  unschedule(L, ti);
  stopwaiting(L, ti);
  uvget(L, UV_BOUND, ti);
  if (status == LUA_OK) {
    if (lua_isnil(L, fi))
      lua_pop(co, nres);
    else {
      luaL_checkstack(L, nres + 4, "too many results");
      lua_xmove(co, L, nres);
      settle(L, fi, FUTURE_RESOLVED, fi + 1, nres, 0);
    }
  }
  else {
    int err = fi + 1, msg = fi + 2;
    checkco(L, co, 1);
    lua_pushvalue(co, -1);
    lua_xmove(co, L, 1);
    lua_pushcfunction(L, describe);
    lua_pushvalue(L, ti);
    lua_pushvalue(L, err);
    if (lua_pcall(L, 2, 1, 0) != LUA_OK || !lua_isstring(L, -1)) {
      lua_pop(L, 1);
      lua_pushliteral(L, "(error object has no message)");
    }
    uvget(L, UV_RETHROWN, ti);
    if (lua_istable(L, -1)) {
      lua_rawgeti(L, -1, 1);
      if (lua_rawequal(L, -1, err) && lua_rawgeti(L, -2, 2) == LUA_TSTRING) {
        lua_pushvalue(L, msg);
        lua_pushliteral(L, "\nwhich an awaited task raised:\n");
        lua_pushvalue(L, -3);
        lua_concat(L, 3);
        lua_replace(L, msg);
      }
    }
    lua_settop(L, msg);
    lua_closethread(co, L);
    lua_settop(co, 0);
    if (lua_isnil(L, fi))
      reporterror(L, msg, ti);
    else
      settle(L, fi, FUTURE_REJECTED, err, 1, msg);
  }
  uvclear(L, UV_BOUND, ti);
  uvclear(L, UV_RETHROWN, ti);
  lua_settop(L, top);
}


static void resumetask (lua_State *L, int ti, int nargs) {
  lua_State *co = lua_tothread(L, ti);
  int nres, status;
  ti = lua_absindex(L, ti);
  status = lua_resume(co, L, nargs, &nres);
  if (status == LUA_YIELD)
    lua_pop(co, nres);
  else
    finish(L, ti, co, status, nres);
}


static void resumeargs (lua_State *L, int ti) {
  resumetask(L, ti, pendingargs(lua_tothread(L, ti)));
}


static int newtask (lua_State *L, int fn, int nargs) {
  lua_State *co;
  int i;
  fn = lua_absindex(L, fn);
  luaL_checkstack(L, nargs + 2, "too many arguments");
  co = lua_newthread(L);
  checkco(L, co, nargs + 1);
  for (i = 0; i <= nargs; i++)
    lua_pushvalue(L, fn + i);
  lua_xmove(L, co, nargs + 1);
  return lua_gettop(L);
}


static int target (lua_State *L, int arg, int nargs) {
  lua_State *co;
  int ti, i;
  if (lua_isfunction(L, arg))
    return newtask(L, arg, nargs);
  co = lua_tothread(L, arg);
  luaL_argexpected(L, co != NULL, arg, "function or thread");
  if (costatus(L, co) != CO_SUSPENDED)
    luaL_argerror(L, arg, costatus(L, co) == CO_DEAD ? "dead thread" : "thread is running");
  lua_pushvalue(L, arg);
  ti = lua_gettop(L);
  unschedule(L, ti);
  stopwaiting(L, ti);
  lua_settop(co, lua_status(co) == LUA_OK ? 1 : 0);
  checkco(L, co, nargs);
  luaL_checkstack(L, nargs, "too many arguments");
  for (i = 1; i <= nargs; i++)
    lua_pushvalue(L, arg + i);
  lua_xmove(L, co, nargs);
  return ti;
}


static int task_spawn (lua_State *L) {
  int ti = target(L, 1, lua_gettop(L) - 1);
  resumeargs(L, ti);
  lua_pushvalue(L, ti);
  return 1;
}


static int task_later (lua_State *L) {
  int ti = target(L, 1, lua_gettop(L) - 1);
  double at = base(L);
  schedule(L, ti, at, at, KIND_RESUME);
  return 1;
}


static int task_delay (lua_State *L) {
  double time = offset(L, 1);
  int ti = target(L, 2, lua_gettop(L) - 2);
  double at = base(L);
  schedule(L, ti, at + time, at, KIND_RESUME);
  return 1;
}


static int wait_k (lua_State *L, int status, lua_KContext ctx) {
  int n = lua_gettop(L);
  (void)status; (void)ctx;
  lua_pushthread(L);
  unschedule(L, -1);
  lua_pop(L, 1);
  return n;
}


static int task_wait (lua_State *L) {
  double time = lua_isnoneornil(L, 1) ? 0 : offset(L, 1);
  double at;
  if (!lua_isyieldable(L))
    return luaL_error(L, "task.wait must be called in a task (task.spawn, task.later...)");
  at = base(L);
  lua_settop(L, 0);
  lua_pushthread(L);
  schedule(L, 1, at + time, at, KIND_WAIT);
  lua_settop(L, 0);
  return lua_yieldk(L, 0, 0, wait_k);
}


static int every_k (lua_State *L, int status, lua_KContext ctx);

static int every_wait (lua_State *L, int fixed) {
  double at = base(L), time = (double)lua_tonumber(L, 1);
  lua_settop(L, fixed);
  lua_pushthread(L);
  schedule(L, -1, at + (time > 0 ? time : 0), at, KIND_WAIT);
  lua_settop(L, fixed);
  return lua_yieldk(L, 0, (lua_KContext)fixed * 2, every_k);
}


static int every_k (lua_State *L, int status, lua_KContext ctx) {
  int fixed = (int)(ctx / 2), i;
  if ((ctx & 1) == 0) {
    lua_settop(L, fixed);
    lua_pushthread(L);
    unschedule(L, -1);
    lua_settop(L, fixed);
    lua_pushcfunction(L, msgh);
    for (i = 2; i <= fixed; i++)
      lua_pushvalue(L, i);
    status = lua_pcallk(L, fixed - 2, 0, fixed + 1, ctx | 1, every_k);
  }
  if (status != LUA_OK && status != LUA_YIELD) {
    lua_pushthread(L);
    reporterror(L, -2, lua_gettop(L));
  }
  return every_wait(L, fixed);
}


static int every_body (lua_State *L) {
  return every_wait(L, lua_gettop(L));
}


static int task_every (lua_State *L) {
  int nargs = lua_gettop(L), ti, i;
  lua_State *co;
  offset(L, 1);
  luaL_checktype(L, 2, LUA_TFUNCTION);
  luaL_checkstack(L, nargs + 2, "too many arguments");
  co = lua_newthread(L);
  ti = lua_gettop(L);
  checkco(L, co, nargs + 1);
  lua_pushvalue(L, SCHED);
  lua_pushcclosure(L, every_body, 1);
  lua_xmove(L, co, 1);
  for (i = 1; i <= nargs; i++)
    lua_pushvalue(L, i);
  lua_xmove(L, co, nargs);
  resumetask(L, ti, nargs);
  lua_pushvalue(L, ti);
  return 1;
}


static int cancelthread (lua_State *L, int ti) {
  lua_State *co = lua_tothread(L, ti);
  int top = lua_gettop(L), status;
  ti = lua_absindex(L, ti);
  switch (costatus(L, co)) {
    case CO_DEAD:
      return 0;
    case CO_SUSPENDED:
      break;
    default:
      return luaL_error(L, "cannot cancel a running task");
  }
  unschedule(L, ti);
  stopwaiting(L, ti);
  status = lua_closethread(co, L);
  if (status != LUA_OK) {
    lua_xmove(co, L, 1);
    lua_pushfstring(L, "closing a cancelled task: %s", message(L, lua_gettop(L)));
    reporterror(L, -1, ti);
  }
  lua_settop(co, 0);
  uvget(L, UV_BOUND, ti);
  if (!lua_isnil(L, -1)) {
    ((Future *)lua_touserdata(L, -1))->observed = 1;
    lua_pushliteral(L, "cancelled");
    rejectwith(L, lua_gettop(L) - 1, 1);
  }
  uvclear(L, UV_BOUND, ti);
  uvclear(L, UV_RETHROWN, ti);
  lua_settop(L, top);
  return 1;
}


static int task_cancel (lua_State *L) {
  if (lua_isthread(L, 1)) {
    lua_pushboolean(L, cancelthread(L, 1));
    return 1;
  }
  else {
    Future *f = tofuture(L, 1);
    if (lua_getiuservalue(L, 1, FUV_THREAD) == LUA_TTHREAD &&
        cancelthread(L, 2)) {
      lua_pushboolean(L, 1);
      return 1;
    }
    if (f->state != FUTURE_PENDING) {
      lua_pushboolean(L, 0);
      return 1;
    }
    f->observed = 1;
    lua_settop(L, 1);
    lua_pushliteral(L, "cancelled");
    rejectwith(L, 1, 1);
    lua_pushboolean(L, 1);
    return 1;
  }
}


static int task_async (lua_State *L) {
  int nargs = lua_gettop(L) - 1, fi, ti;
  luaL_checktype(L, 1, LUA_TFUNCTION);
  fi = newfuture(L);
  ti = newtask(L, 1, nargs);
  lua_pushvalue(L, fi);
  uvset(L, UV_BOUND, ti);
  lua_pushvalue(L, ti);
  lua_setiuservalue(L, fi, FUV_THREAD);
  resumeargs(L, ti);
  lua_pushvalue(L, fi);
  return 1;
}


static int task_future (lua_State *L) {
  newfuture(L);
  return 1;
}


static int await_k (lua_State *L, int status, lua_KContext ctx) {
  Future *f = (Future *)lua_touserdata(L, 1);
  int timedout = lua_gettop(L) >= 2 && lua_touserdata(L, -1) == (void *)&TIMEOUT_MARK;
  (void)status; (void)ctx;
  lua_settop(L, 1);
  lua_pushthread(L);
  unschedule(L, 2);
  stopwaiting(L, 2);
  lua_settop(L, 1);
  if (f->state != FUTURE_PENDING)
    return results(L, 1);
  luaL_where(L, 2);
  lua_pushstring(L, timedout ? "timed out" : "await was interrupted (something else resumed the task)");
  lua_concat(L, 2);
  return lua_error(L);
}


static int future_await (lua_State *L) {
  Future *f = tofuture(L, 1);
  int timed = !lua_isnoneornil(L, 2);
  double timeout = timed ? offset(L, 2) : 0;
  f->observed = 1;
  if (f->state != FUTURE_PENDING) {
    lua_settop(L, 1);
    return results(L, 1);
  }
  if (!lua_isyieldable(L))
    return luaL_error(L, "await must be called in a task (task.spawn, task.later...)");
  lua_settop(L, 1);
  lua_pushthread(L);
  stopwaiting(L, 2);
  addwaiter(L, 1, 2);
  lua_pushvalue(L, 1);
  uvset(L, UV_WAITING, 2);
  if (timed) {
    double at = base(L);
    schedule(L, 2, at + timeout, at, KIND_TIMEOUT);
  }
  else
    unschedule(L, 2);
  lua_settop(L, 1);
  return lua_yieldk(L, 0, 0, await_k);
}


static int future_resolve (lua_State *L) {
  tofuture(L, 1);
  lua_pushboolean(L, settle(L, 1, FUTURE_RESOLVED, 2, lua_gettop(L) - 1, 0));
  return 1;
}


static int future_reject (lua_State *L) {
  Future *f = tofuture(L, 1);
  int pending = f->state == FUTURE_PENDING;
  lua_settop(L, 2);
  if (pending)
    rejectwith(L, 1, 1);
  lua_pushboolean(L, pending);
  return 1;
}


static int future_status (lua_State *L) {
  static const char *const names[] = { "pending", "resolved", "rejected" };
  lua_pushstring(L, names[tofuture(L, 1)->state]);
  return 1;
}


static int future_result (lua_State *L) {
  Future *f = tofuture(L, 1);
  if (f->state == FUTURE_PENDING)
    return luaL_error(L, "the future is still pending");
  f->observed = 1;
  lua_pushboolean(L, f->state == FUTURE_RESOLVED);
  if (f->state == FUTURE_RESOLVED)
    return 1 + pushvalues(L, 1);
  lua_getiuservalue(L, 1, FUV_VALUES);
  lua_rawgeti(L, -1, 1);
  lua_remove(L, -2);
  return 2;
}


static int future_onsettled (lua_State *L) {
  Future *f = tofuture(L, 1);
  luaL_checktype(L, 2, LUA_TFUNCTION);
  lua_settop(L, 2);
  f->observed = 1;
  if (f->state != FUTURE_PENDING)
    callsettled(L, 2, 1);
  else
    addwaiter(L, 1, 2);
  return 0;
}


static int future_tostring (lua_State *L) {
  static const char *const names[] = { "pending", "resolved", "rejected" };
  Future *f = tofuture(L, 1);
  lua_pushfstring(L, "future (%s): %p", names[f->state], (void *)f);
  return 1;
}


static int future_gc (lua_State *L) {
  Future *f = (Future *)lua_touserdata(L, 1);
  if (f->state == FUTURE_REJECTED && !f->observed) {
    f->observed = 1;
    if (lua_getiuservalue(L, 1, FUV_TRACE) != LUA_TSTRING) {
      lua_getiuservalue(L, 1, FUV_VALUES);
      lua_rawgeti(L, -1, 1);
      message(L, lua_gettop(L));
    }
    lua_pushfstring(L, "a rejected future nobody awaited: %s", lua_tostring(L, -1));
    reporterror(L, -1, 0);
  }
  return 0;
}


static int task_await (lua_State *L) {
  return future_await(L);
}


static int all_settled (lua_State *L) {
  int target = lua_upvalueindex(2), state = lua_upvalueindex(3);
  lua_Integer remaining;
  if (((Future *)lua_touserdata(L, target))->state != FUTURE_PENDING)
    return 0;
  if (!lua_toboolean(L, 1)) {
    lua_settop(L, 2);
    rejectwith(L, target, 1);
    return 0;
  }
  lua_settop(L, 2);
  lua_rawseti(L, state, lua_tointeger(L, lua_upvalueindex(4)));
  lua_getfield(L, state, "remaining");
  remaining = lua_tointeger(L, -1) - 1;
  lua_pop(L, 1);
  lua_pushinteger(L, remaining);
  lua_setfield(L, state, "remaining");
  if (remaining == 0) {
    lua_Integer i, n;
    lua_getfield(L, state, "n");
    n = lua_tointeger(L, -1);
    lua_pop(L, 1);
    luaL_checkstack(L, (int)n, "too many futures");
    for (i = 1; i <= n; i++)
      lua_rawgeti(L, state, i);
    settle(L, target, FUTURE_RESOLVED, 2, (int)n, 0);
  }
  return 0;
}


static int race_settled (lua_State *L) {
  int target = lua_upvalueindex(2);
  if (((Future *)lua_touserdata(L, target))->state != FUTURE_PENDING)
    return 0;
  if (lua_toboolean(L, 1))
    settle(L, target, FUTURE_RESOLVED, 2, lua_gettop(L) - 1, 0);
  else {
    lua_settop(L, 2);
    rejectwith(L, target, 1);
  }
  return 0;
}


static int combine (lua_State *L, int all) {
  lua_Integer i, n;
  int fi;
  luaL_checktype(L, 1, LUA_TTABLE);
  lua_settop(L, 1);
  n = (lua_Integer)lua_rawlen(L, 1);
  if (n > INT_MAX / 2)
    return luaL_error(L, "too many futures");
  for (i = 1; i <= n; i++) {
    lua_rawgeti(L, 1, i);
    if (luaL_testudata(L, -1, TASK_FUTURE) == NULL)
      return luaL_error(L, "item %I of the list is a %s value, not a future", (LUAI_UACINT)i, luaL_typename(L, -1));
    lua_pop(L, 1);
  }
  if (!all && n == 0)
    return luaL_argerror(L, 1, "no futures to race");
  fi = newfuture(L);
  if (all) {
    lua_createtable(L, (int)n, 2);
    lua_pushinteger(L, n);
    lua_setfield(L, -2, "n");
    lua_pushinteger(L, n);
    lua_setfield(L, -2, "remaining");
    if (n == 0)
      settle(L, fi, FUTURE_RESOLVED, 1, 0, 0);
  }
  for (i = 1; i <= n && ((Future *)lua_touserdata(L, fi))->state == FUTURE_PENDING; i++) {
    int top = lua_gettop(L);
    lua_rawgeti(L, 1, i);
    lua_pushvalue(L, SCHED);
    lua_pushvalue(L, fi);
    if (all) {
      lua_pushvalue(L, fi + 1);
      lua_pushinteger(L, i);
      lua_pushcclosure(L, all_settled, 4);
    }
    else
      lua_pushcclosure(L, race_settled, 2);
    ((Future *)lua_touserdata(L, top + 1))->observed = 1;
    if (((Future *)lua_touserdata(L, top + 1))->state != FUTURE_PENDING)
      callsettled(L, top + 2, top + 1);
    else
      addwaiter(L, top + 1, top + 2);
    lua_settop(L, top);
  }
  lua_pushvalue(L, fi);
  return 1;
}


static int task_all (lua_State *L) {
  return combine(L, 1);
}


static int task_race (lua_State *L) {
  return combine(L, 0);
}


static int steploop (lua_State *L) {
  Scheduler *s = sched(L);
  double now = (double)lua_tonumber(L, 1);
  int more = !lua_isnil(L, 2), count = 0;
  lua_Integer startseq = lua_tointeger(L, 3), approved = 0;
  const Entry *next;
  lua_settop(L, 3);
  while (s->n > 0) {
    Entry e = s->heap[0];
    lua_State *co;
    int status;
    if (!(e.at <= now) || e.seq > startseq)
      break;
    getuv(L, UV_PENDING);
    if (lua_rawgeti(L, 4, e.seq) == LUA_TNIL) {
      heappop(s);
      lua_settop(L, 3);
      continue;
    }
    co = lua_tothread(L, 5);
    status = costatus(L, co);
    if (status == CO_SUSPENDED && more && e.seq != approved) {
      lua_pushvalue(L, 2);
      lua_call(L, 0, 1);
      if (!lua_toboolean(L, -1))
        break;
      approved = e.seq;
      lua_settop(L, 3);
      continue;
    }
    heappop(s);
    lua_pushnil(L);
    lua_rawseti(L, 4, e.seq);
    s->live--;
    uvclear(L, UV_WAKE, 5);
    if (status != CO_SUSPENDED) {
      if (status != CO_DEAD)
        schedule(L, 5, e.at, e.start, e.kind);
      lua_settop(L, 3);
      continue;
    }
    checkco(L, co, 1);
    switch (e.kind) {
      case KIND_WAIT:
        lua_pushnumber(co, (lua_Number)(now - e.start));
        resumetask(L, 5, 1);
        break;
      case KIND_TIMEOUT:
        lua_pushlightuserdata(co, (void *)&TIMEOUT_MARK);
        resumetask(L, 5, 1);
        break;
      default:
        resumeargs(L, 5);
        break;
    }
    count++;
    lua_settop(L, 3);
  }
  lua_settop(L, 3);
  lua_pushinteger(L, count);
  next = peek(L);
  if (next)
    lua_pushnumber(L, (lua_Number)next->at);
  else
    lua_pushnil(L);
  return 2;
}


static int task_step (lua_State *L) {
  Scheduler *s = sched(L);
  double now;
  int status;
  if (s->stepping)
    return luaL_error(L, "task.step is already running");
  now = lua_isnoneornil(L, 1) ? clockvalue(L) : (double)luaL_checknumber(L, 1);
  if (!lua_isnoneornil(L, 2))
    luaL_checktype(L, 2, LUA_TFUNCTION);
  lua_settop(L, 2);
  lua_pushvalue(L, SCHED);
  lua_pushcclosure(L, steploop, 1);
  lua_pushnumber(L, (lua_Number)now);
  lua_pushvalue(L, 2);
  lua_pushinteger(L, s->seq);
  s->now = now;
  s->stepping = 1;
  status = lua_pcall(L, 3, 2, 0);
  s->stepping = 0;
  if (status != LUA_OK)
    return lua_error(L);
  return 2;
}


static int task_run (lua_State *L) {
  Scheduler *s = sched(L);
  if (s->stepping)
    return luaL_error(L, "task.run cannot run inside task.step");
  if (!lua_isnoneornil(L, 1)) {
    int ti = target(L, 1, lua_gettop(L) - 1);
    resumeargs(L, ti);
  }
  lua_settop(L, 0);
  for (;;) {
    const Entry *next = peek(L);
    double at, now;
    if (next == NULL || !(next->at < HUGE_VAL))
      break;
    at = next->at;
    now = clockvalue(L);
    if (at > now)
      sleepms(at - now);
    lua_pushvalue(L, SCHED);
    lua_pushcclosure(L, task_step, 1);
    lua_call(L, 0, 0);
  }
  return 0;
}


static int task_clock (lua_State *L) {
  lua_pushnumber(L, (lua_Number)clockvalue(L));
  return 1;
}


static int sethook (lua_State *L, int uv) {
  if (!lua_isnoneornil(L, 1))
    luaL_checktype(L, 1, LUA_TFUNCTION);
  lua_settop(L, 1);
  lua_setiuservalue(L, SCHED, uv);
  return 0;
}


static int task_setclock (lua_State *L) {
  return sethook(L, UV_CLOCK);
}


static int task_onerror (lua_State *L) {
  return sethook(L, UV_HANDLER);
}


static int sched_gc (lua_State *L) {
  Scheduler *s = (Scheduler *)lua_touserdata(L, 1);
  void *ud;
  lua_Alloc alloc = lua_getallocf(L, &ud);
  if (s->heap)
    alloc(ud, s->heap, s->cap * sizeof(Entry), 0);
  s->heap = NULL;
  s->n = s->cap = s->live = 0;
  return 0;
}


static const luaL_Reg task_funcs[] = {
  {"spawn", task_spawn},
  {"later", task_later},
  {"delay", task_delay},
  {"every", task_every},
  {"wait", task_wait},
  {"cancel", task_cancel},
  {"future", task_future},
  {"async", task_async},
  {"all", task_all},
  {"race", task_race},
  {"await", task_await},
  {"step", task_step},
  {"run", task_run},
  {"clock", task_clock},
  {"setclock", task_setclock},
  {"onerror", task_onerror},
  {NULL, NULL}
};


static const luaL_Reg future_methods[] = {
  {"resolve", future_resolve},
  {"reject", future_reject},
  {"await", future_await},
  {"status", future_status},
  {"result", future_result},
  {"onsettled", future_onsettled},
  {NULL, NULL}
};


static const luaL_Reg future_meta[] = {
  {"__gc", future_gc},
  {"__tostring", future_tostring},
  {"__index", NULL},
  {NULL, NULL}
};


LUAMOD_API int luaopen_task (lua_State *L) {
  Scheduler *s;
  int i, si;
  s = (Scheduler *)lua_newuserdatauv(L, sizeof(Scheduler), UV_COUNT);
  memset(s, 0, sizeof(Scheduler));
  s->origin = systemms();
  si = lua_gettop(L);
  for (i = UV_PENDING; i <= UV_RETHROWN; i++) {
    lua_newtable(L);
    lua_setiuservalue(L, si, i);
  }
  lua_newtable(L);
  lua_setiuservalue(L, si, UV_QUEUE);
  lua_pushvalue(L, si);
  lua_pushcclosure(L, drain, 1);
  lua_setiuservalue(L, si, UV_DRAIN);
  luaL_newmetatable(L, TASK_SCHEDULER);
  lua_pushcfunction(L, sched_gc);
  lua_setfield(L, -2, "__gc");
  lua_setmetatable(L, si);
  luaL_newmetatable(L, TASK_FUTURE);
  lua_pushvalue(L, si);
  luaL_setfuncs(L, future_meta, 1);
  luaL_newlibtable(L, future_methods);
  lua_pushvalue(L, si);
  luaL_setfuncs(L, future_methods, 1);
  lua_setfield(L, -2, "__index");
  lua_pop(L, 1);
  luaL_newlibtable(L, task_funcs);
  lua_pushvalue(L, si);
  luaL_setfuncs(L, task_funcs, 1);
  return 1;
}
