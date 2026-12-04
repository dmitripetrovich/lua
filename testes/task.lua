print("testing task")

local task = require "task"

local now = 0
task.setclock(function () return now end)

local errors = {}
task.onerror(function (msg, thread)
  errors[#errors + 1] = { msg = msg, thread = thread }
end)

local function step (to)
  if to then now = to end
  return task.step()
end

local function noerrors ()
  if #errors > 0 then error(("unexpected task error: %s"):format(errors[1].msg), 2) end
end

local function takeerror ()
  assert(#errors == 1, ("expected one task error, got %s"):format(#errors))
  return table.remove(errors, 1)
end


print("testing spawn, later and delay")

do
  local log = {}
  local th = task.spawn(function (a, b)
    log[#log + 1] = ("spawn %s%s"):format(a, b)
  end, "x", "y")
  assert(type(th) == "thread" and coroutine.status(th) == "dead")
  assert(log[1] == "spawn xy")

  task.later(function (a) log[#log + 1] = ("defer %s"):format(a) end, 1)
  assert(#log == 1)
  local count, nextat = step()
  assert(count == 1 and nextat == nil and log[2] == "defer 1")

  task.delay(100, function () log[#log + 1] = "delay" end)
  count, nextat = step()
  assert(count == 0 and nextat == now + 100)
  step(now + 99)
  assert(#log == 2)
  step(now + 1)
  assert(log[3] == "delay")

  -- the same due time keeps the order things were scheduled in
  local order = {}
  for i = 1, 5 do task.delay(10, function () order[#order + 1] = i end) end
  step(now + 10)
  assert(table.concat(order) == "12345")

  -- negative and NaN delays are 0: they don't jump the queue
  order = {}
  task.later(function () order[#order + 1] = "a" end)
  task.delay(-5, function () order[#order + 1] = "b" end)
  task.delay(0/0, function () order[#order + 1] = "c" end)
  step()
  assert(table.concat(order) == "abc")

  -- due times, not scheduling order, decide; ties keep scheduling order
  order = {}
  local due = {}
  for i = 1, 200 do
    due[i] = (i * 37) % 50
    task.delay(due[i], function () order[#order + 1] = i end)
  end
  table.sort(due)
  count = step(now + 49)
  assert(count == 200 and #order == 200)
  for k = 1, 200 do
    local i = order[k]
    assert((i * 37) % 50 == due[k])
    assert(k == 1 or due[k] > due[k - 1] or order[k - 1] < i)
  end

  -- scheduling a thread again moves it: it runs once, at the new time
  local runs = 0
  local co = coroutine.create(function ()
    while true do runs = runs + 1; coroutine.yield() end
  end)
  task.delay(10, co)
  task.delay(20, co)
  step(now + 10); assert(runs == 0)
  step(now + 10); assert(runs == 1)
  step(now + 100); assert(runs == 1)
  noerrors()
end


print("testing wait")

do
  now = 1000
  local log = {}
  task.spawn(function ()
    log[#log + 1] = "a"
    local elapsed = task.wait(50)
    log[#log + 1] = elapsed
    elapsed = task.wait()
    log[#log + 1] = elapsed
  end)
  assert(log[1] == "a" and #log == 1)
  step(1049)
  assert(#log == 1)
  step(1060)
  assert(log[2] == 60)
  step(1060)  -- task.wait() is the next step
  assert(log[3] == 0)

  -- a task that waits during a step runs at the next one, not this one
  local runs = 0
  local looping = task.spawn(function ()
    while true do runs = runs + 1; task.wait() end
  end)
  assert(runs == 1)
  step(); assert(runs == 2)
  step(); assert(runs == 3)
  task.cancel(looping)

  -- wait outside of a task
  local ok, msg = pcall(task.wait, 1)
  assert(not ok and msg:find("must be called in a task"))
  noerrors()
end


print("testing every and cancel")

do
  now = 0
  local ticks, args = 0, nil
  local th = task.every(10, function (a, b) ticks = ticks + 1; args = ("%s%s"):format(a, b) end, "p", "q")
  step(5); assert(ticks == 0)
  step(10); assert(ticks == 1 and args == "pq")
  step(20); assert(ticks == 2)
  step(25); assert(ticks == 2)
  -- a late step runs it once, and the next run is a period after that step
  step(47); assert(ticks == 3)
  step(56); assert(ticks == 3)
  step(57); assert(ticks == 4)
  assert(task.cancel(th) == true)
  step(100); assert(ticks == 4)
  assert(task.cancel(th) == false)  -- dead already

  -- a period of 0 (or less) runs once a step
  th = task.every(-1, function () ticks = ticks + 1 end)
  assert(ticks == 4)
  step(); assert(ticks == 5)
  step(); assert(ticks == 6)
  task.cancel(th)

  -- errors are reported, the timer keeps going
  local n = 0
  th = task.every(1, function ()
    n = n + 1
    if n == 1 then error("boom") end
  end)
  step(now + 1)
  local e = takeerror()
  assert(e.msg:find("boom") and e.msg:find("stack traceback") and e.thread == th)
  step(now + 1)
  assert(n == 2)
  task.cancel(th)
  noerrors()

  -- the function may wait itself
  local seen = {}
  th = task.every(10, function ()
    seen[#seen + 1] = now
    task.wait(3)
    seen[#seen + 1] = now
  end)
  step(now + 10); step(now + 3); step(now + 10)
  assert(#seen == 3 and seen[2] - seen[1] == 3 and seen[3] - seen[2] == 10)
  task.cancel(th)

  -- cancelling a waiting task closes its to-be-closed variables
  local closed = false
  th = task.spawn(function ()
    local _ <close> = setmetatable({}, { __close = function () closed = true end })
    task.wait(1000)
  end)
  assert(not closed)
  assert(task.cancel(th))
  assert(closed and coroutine.status(th) == "dead")
  step(now + 2000)

  -- a task can't cancel itself while running
  local msg
  task.spawn(function ()
    local ok
    ok, msg = pcall(task.cancel, coroutine.running())
    assert(not ok)
  end)
  assert(msg:find("running"))
  noerrors()
end


print("testing spawn of threads")

do
  -- a suspended thread is resumed with the arguments given
  local got
  local th = coroutine.create(function (...)
    got = table.pack(...)
    got = table.pack(coroutine.yield())
  end)
  task.spawn(th, 1, 2)
  assert(got.n == 2 and got[1] == 1 and got[2] == 2)
  task.later(th, "x")
  step()
  assert(got.n == 1 and got[1] == "x")

  -- resuming a waiting task stops its wait
  local resumed = 0
  th = task.spawn(function ()
    local v = task.wait(100)
    resumed = resumed + 1
    assert(v == "early")
    task.wait(1e9)
  end)
  task.spawn(th, "early")
  assert(resumed == 1)
  step(now + 200)
  assert(resumed == 1)
  task.cancel(th)

  -- so does any other resume: the old wait doesn't wake it again later
  local log = {}
  local function waiter ()
    log[#log + 1] = task.wait(100)
    coroutine.yield()
    log[#log + 1] = "again"
  end
  local a = task.spawn(waiter)
  task.spawn(a, "spawned")
  local b = task.spawn(waiter)
  coroutine.resume(b, "resumed")
  assert(log[1] == "spawned" and log[2] == "resumed")
  step(now + 200)
  assert(#log == 2)

  -- spawning a thread that was scheduled runs it now, and only now
  local c = coroutine.create(function ()
    log[#log + 1] = "now"
    coroutine.yield()
    log[#log + 1] = "later"
  end)
  task.later(c)
  task.spawn(c)
  assert(log[3] == "now")
  step(now + 1)
  assert(#log == 3)

  assert(not pcall(task.spawn, 42))
  assert(pcall(task.spawn, coroutine.create(function () end)))
  local dead = coroutine.create(function () end)
  coroutine.resume(dead)
  local ok, msg = pcall(task.spawn, dead)
  assert(not ok and msg:find("dead"))
  noerrors()
end


print("testing errors")

do
  local th = task.spawn(function () error("first") end)
  local e = takeerror()
  assert(e.msg:find("first") and e.msg:find("stack traceback") and e.thread == th)

  task.spawn(function () error(setmetatable({}, { __tostring = function () return "custom" end })) end)
  assert(takeerror().msg:find("custom"))

  task.spawn(function () error({}) end)
  assert(takeerror().msg:find("error object is a table value"))

  -- a failing handler falls back on stderr, and nothing breaks
  print("(two lines about 'handler broke' and 'lost' on stderr are expected)")
  task.onerror(function () error("handler broke") end)
  task.spawn(function () error("lost") end)
  task.onerror(function (msg, thread) errors[#errors + 1] = { msg = msg, thread = thread } end)
  noerrors()
end


print("testing futures")

do
  local f = task.future()
  assert(f:status() == "pending" and tostring(f):find("^future %(pending%)"))
  assert(not pcall(f.result, f))
  local got
  task.spawn(function () got = table.pack(f:await()) end)
  assert(got == nil)
  assert(f:resolve(1, nil, 3) == true)
  assert(got.n == 3 and got[1] == 1 and got[2] == nil and got[3] == 3)
  assert(f:resolve(9) == false and f:reject("x") == false)
  assert(f:status() == "resolved")
  local r = table.pack(f:result())
  assert(r.n == 4 and r[1] == true and r[2] == 1 and r[4] == 3)

  -- await of a settled future doesn't need a task
  assert(select("#", f:await()) == 3)
  assert(task.await(f) == 1)

  -- many waiters, in order
  local g, order = task.future(), {}
  for i = 1, 4 do task.spawn(function () g:await(); order[#order + 1] = i end) end
  g:resolve()
  assert(table.concat(order) == "1234")

  -- rejection is raised again with the same error value
  local h = task.future()
  local caught
  task.spawn(function ()
    local ok, err = pcall(h.await, h)
    caught = { ok, err }
  end)
  local errobj = {}
  h:reject(errobj)
  assert(caught[1] == false and caught[2] == errobj)
  local ok, err = h:result()
  assert(ok == false and err == errobj)

  -- await outside a task
  local p = task.future()
  local ok2, msg = pcall(p.await, p)
  assert(not ok2 and msg:find("must be called in a task"))

  -- onsettled
  local calls = {}
  local q = task.future()
  q:onsettled(function (...) calls[#calls + 1] = table.pack(...) end)
  q:reject("no")
  q:onsettled(function (...) calls[#calls + 1] = table.pack(...) end)
  assert(#calls == 2 and calls[1][1] == false and calls[1][2] == "no" and calls[2][2] == "no")
  local s = task.future()
  s:onsettled(function () error("callback failed") end)
  s:resolve()
  assert(takeerror().msg:find("callback failed"))
  noerrors()
end


print("testing timeouts")

do
  now = 0
  local f = task.future()
  local result, after
  task.spawn(function ()
    result = table.pack(pcall(f.await, f, 50))
    after = task.wait(100)
  end)
  step(49); assert(result == nil)
  step(50)
  assert(result[1] == false and result[2]:find("timed out"))
  -- the timed out task no longer waits on it: resolving it later doesn't
  -- wake the task up
  f:resolve("late")
  assert(after == nil)
  step(150)
  assert(after == 100)

  -- settling first cancels the timeout
  local g = task.future()
  task.spawn(function ()
    result = g:await(50)
    coroutine.yield()
    result = "woken"
  end)
  g:resolve("in time")
  assert(result == "in time")
  local count, nextat = step(now + 1000)
  assert(result == "in time" and count == 0 and nextat == nil)

  -- a zero timeout fires at the next step
  local h = task.future()
  result = nil
  task.spawn(function () result = select(2, pcall(h.await, h, 0)) end)
  step()
  assert(result:find("timed out"))

  -- something else resuming an awaiting task interrupts the await
  local k = task.future()
  local th = task.spawn(function () result = select(2, pcall(k.await, k)) end)
  coroutine.resume(th)
  assert(result:find("interrupted"))
  k:resolve()  -- nothing waits now
  noerrors()
end


print("testing async")

do
  local f = task.async(function (a, b) task.wait(10); return a + b, "done" end, 2, 3)
  assert(f:status() == "pending")
  local r
  task.spawn(function () r = table.pack(f:await()) end)
  step(now + 10)
  assert(r[1] == 5 and r[2] == "done")

  -- an async that finishes at once
  local g = task.async(function () return "now" end)
  assert(g:status() == "resolved" and g:await() == "now")

  -- an error rejects its future, and isn't reported if awaited
  local h = task.async(function () task.wait(1); error("async failed") end)
  local msg
  task.spawn(function () msg = select(2, pcall(h.await, h)) end)
  step(now + 1)
  assert(msg:find("async failed"))
  noerrors()

  -- a task failing on an error it awaited reports both tracebacks
  local inner = task.async(function () task.wait(1); error("deep problem") end)
  task.spawn(function () inner:await() end)
  step(now + 1)
  local e = takeerror()
  assert(e.msg:find("deep problem") and e.msg:find("which an awaited task raised"))
  local _, n = e.msg:gsub("stack traceback", "")
  assert(n == 2)

  -- cancelling an async rejects its future with "cancelled"
  local c = task.async(function () task.wait(1e9) end)
  assert(task.cancel(c) == true)
  assert(c:status() == "rejected" and select(2, c:result()) == "cancelled")
  assert(task.cancel(c) == false)
  -- cancelling a plain future rejects it
  local p = task.future()
  assert(task.cancel(p) == true and select(2, p:result()) == "cancelled")
  noerrors()
end


print("testing all and race")

do
  local a, b, c = task.future(), task.future(), task.future()
  local all = task.all({ a, b, c })
  local got
  task.spawn(function () got = table.pack(all:await()) end)
  b:resolve("B", "extra")
  c:resolve(nil)
  assert(got == nil)
  a:resolve("A")
  assert(got.n == 3 and got[1] == "A" and got[2] == "B" and got[3] == nil)

  -- the first rejection rejects it
  local x, y = task.future(), task.future()
  local both = task.all({ x, y })
  y:reject("y failed")
  assert(both:status() == "rejected" and select(2, both:result()) == "y failed")
  x:resolve()  -- too late, nothing breaks

  -- already settled, and empty
  local done = task.future(); done:resolve(1)
  local d = table.pack(task.all({ done, done }):await())
  assert(d.n == 2 and d[1] == 1 and d[2] == 1)
  local empty = task.all({})
  assert(empty:status() == "resolved" and select("#", empty:await()) == 0)

  -- race
  local r1, r2 = task.future(), task.future()
  local race = task.race({ r1, r2 })
  r2:resolve("second", 2)
  r1:resolve("first")
  local v, n = race:await()
  assert(v == "second" and n == 2)
  local r3 = task.future()
  local lost = task.race({ r3, task.future() })
  r3:reject("lost")
  assert(select(2, lost:result()) == "lost")

  assert(not pcall(task.race, {}))
  local ok, msg = pcall(task.all, { a, 42 })
  assert(not ok and msg:find("item 2"))

  -- combining asyncs
  local function after (time, value)
    return task.async(function () task.wait(time); return value end)
  end
  local got2
  task.spawn(function ()
    got2 = table.pack(task.all({ after(30, 1), after(10, 2) }):await())
  end)
  step(now + 10); assert(got2 == nil)
  step(now + 20); assert(got2.n == 2 and got2[1] == 1 and got2[2] == 2)
  noerrors()
end


print("testing unobserved rejections")

do
  do task.future():reject("nobody listens") end
  collectgarbage(); collectgarbage()
  local e = takeerror()
  assert(e.msg:find("nobody awaited") and e.msg:find("nobody listens"))

  -- an observed one isn't reported
  do
    local f = task.future()
    f:reject("seen")
    f:result()
  end
  -- nor a cancelled one
  do task.cancel(task.async(function () task.wait(1e9) end)) end
  do task.cancel(task.future()) end
  collectgarbage(); collectgarbage()
  noerrors()
end


print("testing step budget")

do
  now = 0
  local ran = 0
  for _ = 1, 10 do task.later(function () ran = ran + 1 end) end
  local allowed = 3
  local count = task.step(now, function ()
    allowed = allowed - 1
    return allowed >= 0
  end)
  assert(count == 3 and ran == 3)
  local count2 = task.step(now)
  assert(count2 == 7 and ran == 10)

  -- an error in 'more' leaves things as they were
  task.later(function () ran = ran + 1 end)
  assert(not pcall(task.step, now, function () error("budget broke") end))
  assert(task.step(now) == 1 and ran == 11)

  -- a task can't step the scheduler
  local msg
  task.later(function () msg = select(2, pcall(task.step)) end)
  step()
  assert(msg:find("already running"))
  noerrors()
end


print("testing many cancelled timers")

-- weak references made in a function: no register of the caller keeps them
local function collectable (...)
  local weak = setmetatable({}, { __mode = "v" })
  local makers = table.pack(...)
  local function fill () for i = 1, makers.n do weak[i] = makers[i]() end end
  fill()
  return weak
end

do
  local weak = collectable(function ()
    local threads = {}
    for i = 1, 2000 do threads[i] = task.delay(1e6, function () end) end
    for i = 1, 2000 do task.cancel(threads[i]) end
    return threads[1]
  end)
  local _, nextat = task.step()
  assert(nextat == nil)
  collectgarbage(); collectgarbage()
  assert(weak[1] == nil)

  -- the timers left after cancelling most of them still run in order
  local threads, order = {}, {}
  for i = 1, 300 do
    threads[i] = task.delay(300 - i, function () order[#order + 1] = i end)
  end
  for i = 1, 300 do
    if i % 3 ~= 0 then assert(task.cancel(threads[i])) end
  end
  local count
  count, nextat = step(now + 300)
  assert(count == 100 and #order == 100 and nextat == nil)
  for k = 1, 100 do assert(order[k] == 303 - 3 * k) end
  noerrors()
end


print("testing finished tasks are collected")

do
  local weak = collectable(
    function () return task.spawn(function () task.wait(1) end) end,
    function () return task.async(function () task.wait(1); return 1 end) end)
  step(now + 1)
  collectgarbage(); collectgarbage()
  assert(weak[1] == nil and weak[2] == nil)
  noerrors()
end


print("testing edge cases")

do
  -- a coroutine that resumed another one is "normal": it can't be spawned
  local outer
  outer = coroutine.create(function ()
    local inner = coroutine.create(function () return select(2, pcall(task.spawn, outer)) end)
    return select(2, coroutine.resume(inner))
  end)
  local _, msg = coroutine.resume(outer)
  assert(msg:find("thread is running"))

  -- a coroutine that died of an error is dead
  local broken = coroutine.create(function () error("x") end)
  coroutine.resume(broken)
  local ok, err = pcall(task.spawn, broken)
  assert(not ok and err:find("dead thread"))

  -- several tasks waiting on one future, the first one timing out
  now = 0
  local f = task.future()
  local r1, r2
  task.spawn(function () r1 = select(2, pcall(f.await, f, 10)) end)
  task.spawn(function () r2 = f:await(100) end)
  step(10)
  assert(r1:find("timed out") and r2 == nil)
  f:resolve("v")
  assert(r2 == "v")

  -- an error object whose __tostring fails
  task.spawn(function ()
    error(setmetatable({}, { __tostring = function () error("no") end }))
  end)
  assert(takeerror().msg == "(error object has no message)")

  -- a failing __close while cancelling is reported
  local th = task.spawn(function ()
    local _ <close> = setmetatable({}, { __close = function () error("close failed", 0) end })
    task.wait(1e9)
  end)
  assert(task.cancel(th) == true)
  assert(takeerror().msg:find("closing a cancelled task: close failed"))

  -- a scheduled thread that something else runs: rescheduled while it
  -- runs, dropped once it is dead
  local stepped
  local A = coroutine.create(function ()
    coroutine.yield()
    stepped = task.step()
  end)
  coroutine.resume(A)
  task.later(A)
  coroutine.resume(A)
  assert(stepped == 0 and coroutine.status(A) == "dead")
  local count, nextat = task.step()
  assert(count == 0 and nextat == nil)

  -- task.run inside a step
  local msg2
  task.later(function () msg2 = select(2, pcall(task.run)) end)
  step()
  assert(msg2:find("task.run cannot run inside task.step"))
  noerrors()
end


print("testing long chains of futures")

do
  -- each task wakes on one future and resolves the next: the whole chain runs
  -- inside the first resolve, without nesting a C call per link
  local n = 10000
  local fs = {}
  for i = 1, n do fs[i] = task.future() end
  for i = 1, n - 1 do
    task.spawn(function () fs[i + 1]:resolve(fs[i]:await() + 1) end)
  end
  local last
  task.spawn(function () last = fs[n]:await() end)
  assert(fs[1]:resolve(1))
  assert(last == n)

  -- the same through onsettled callbacks
  for i = 1, n do fs[i] = task.future() end
  for i = 1, n - 1 do
    fs[i]:onsettled(function (_, v) fs[i + 1]:resolve(v + 1) end)
  end
  fs[n]:onsettled(function (_, v) last = v end)
  fs[1]:resolve(1)
  assert(last == n)
  noerrors()

  -- a future settled by a waiter wakes its own waiters after the rest of the
  -- outer future's waiters, and all before the outer resolve returns
  local order = {}
  local f1, f2 = task.future(), task.future()
  task.spawn(function () f1:await(); f2:resolve(); order[#order + 1] = "a" end)
  task.spawn(function () f2:await(); order[#order + 1] = "c" end)
  f1:onsettled(function () order[#order + 1] = "b" end)
  f1:resolve()
  assert(table.concat(order) == "abc")

  -- a queued waiter cancelled before its turn stays asleep
  local g1, g2 = task.future(), task.future()
  local woke = false
  local sleeper = task.spawn(function () g2:await(); woke = true end)
  task.spawn(function () g1:await(); g2:resolve(); task.cancel(sleeper) end)
  g1:resolve()
  assert(not woke and coroutine.status(sleeper) == "dead")
  noerrors()
end


print("testing the built-in clock and run")

do
  task.setclock(nil)
  local t0 = task.clock()
  assert(type(t0) == "number" and t0 >= 0)
  local order = {}
  task.run(function ()
    task.delay(20, function () order[#order + 1] = "b" end)
    task.wait(5)
    order[#order + 1] = "a"
    local f = task.async(function () task.wait(30); return "c" end)
    local c = f:await()
    order[#order + 1] = c
  end)
  assert(table.concat(order) == "abc")
  assert(task.clock() - t0 >= 35)
  -- nothing scheduled: run returns at once
  task.run()
  noerrors()
end


print("testing the clock must return a number")

do
  task.setclock(function () return "soon" end)
  assert(not pcall(task.clock))
  task.setclock(nil)
  assert(not pcall(task.setclock, 1))
  assert(not pcall(task.onerror, 1))
end

task.onerror(nil)

print("OK")
