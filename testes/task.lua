print("testing task")

local task = require "task"

local T = 0
task.setclock(function () return T end)

local errors = {}
task.onerror(function (msg, thread)
  errors[#errors + 1] = { msg = msg, thread = thread }
end)

local function step (to)
  if to then T = to end
  return task.step()
end

local function noerrors ()
  if #errors > 0 then error("unexpected task error: " .. errors[1].msg, 2) end
end

local function takeerror ()
  assert(#errors == 1, "expected one task error, got " .. #errors)
  return table.remove(errors, 1)
end

local function settle ()  -- run everything due now, and what that defers
  for _ = 1, 10 do task.step() end
end


print("testing spawn, later and delay")

do
  local log = {}
  local th = task.spawn(function (a, b)
    log[#log + 1] = "spawn " .. a .. b
  end, "x", "y")
  assert(type(th) == "thread" and coroutine.status(th) == "dead")
  assert(log[1] == "spawn xy")

  task.later(function (a) log[#log + 1] = "defer " .. a end, 1)
  assert(#log == 1)
  local count, nextat = step()
  assert(count == 1 and nextat == nil and log[2] == "defer 1")

  task.delay(100, function () log[#log + 1] = "delay" end)
  count, nextat = step()
  assert(count == 0 and nextat == T + 100)
  step(T + 99)
  assert(#log == 2)
  step(T + 1)
  assert(log[3] == "delay")

  -- the same due time keeps the order things were scheduled in
  local order = {}
  for i = 1, 5 do task.delay(10, function () order[#order + 1] = i end) end
  step(T + 10)
  assert(table.concat(order) == "12345")

  -- negative and NaN delays are 0
  local ran = 0
  task.delay(-5, function () ran = ran + 1 end)
  task.delay(0/0, function () ran = ran + 1 end)
  step()
  assert(ran == 2)
  noerrors()
end


print("testing wait")

do
  T = 1000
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
  T = 0
  local ticks, args = 0, nil
  local th = task.every(10, function (a, b) ticks = ticks + 1; args = a .. b end, "p", "q")
  step(5); assert(ticks == 0)
  step(10); assert(ticks == 1 and args == "pq")
  step(20); assert(ticks == 2)
  step(25); assert(ticks == 2)
  assert(task.cancel(th) == true)
  step(100); assert(ticks == 2)
  assert(task.cancel(th) == false)  -- dead already

  -- errors are reported, the timer keeps going
  local n = 0
  th = task.every(1, function ()
    n = n + 1
    if n == 1 then error("boom") end
  end)
  step(T + 1)
  local e = takeerror()
  assert(e.msg:find("boom") and e.msg:find("stack traceback") and e.thread == th)
  step(T + 1)
  assert(n == 2)
  task.cancel(th)
  noerrors()

  -- the function may wait itself
  local seen = {}
  th = task.every(10, function ()
    seen[#seen + 1] = T
    task.wait(3)
    seen[#seen + 1] = T
  end)
  step(T + 10); step(T + 3); step(T + 10)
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
  step(T + 2000)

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
  step(T + 200)
  assert(resumed == 1)
  task.cancel(th)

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
  T = 0
  local f = task.future()
  local result
  task.spawn(function ()
    result = table.pack(pcall(f.await, f, 50))
  end)
  step(49); assert(result == nil)
  step(50)
  assert(result[1] == false and result[2]:find("timed out"))
  -- the timed out task no longer waits: resolving later doesn't touch it
  f:resolve("late")

  -- settling first cancels the timeout
  local g = task.future()
  task.spawn(function () result = g:await(50) end)
  g:resolve("in time")
  assert(result == "in time")
  step(1000)
  assert(result == "in time")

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
  step(T + 10)
  assert(r[1] == 5 and r[2] == "done")

  -- an async that finishes at once
  local g = task.async(function () return "now" end)
  assert(g:status() == "resolved" and g:await() == "now")

  -- an error rejects its future, and isn't reported if awaited
  local h = task.async(function () task.wait(1); error("async failed") end)
  local msg
  task.spawn(function () msg = select(2, pcall(h.await, h)) end)
  step(T + 1)
  assert(msg:find("async failed"))
  noerrors()

  -- a task failing on an error it awaited reports both tracebacks
  local inner = task.async(function () task.wait(1); error("deep problem") end)
  task.spawn(function () inner:await() end)
  step(T + 1)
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
  assert(task.all({ done, done }):await() == 1)
  assert(task.all({}):status() == "resolved")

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
  local sum
  task.spawn(function ()
    local p, q = task.all({ after(30, 1), after(10, 2) }):await()
    sum = p + q
  end)
  step(T + 10); assert(sum == nil)
  step(T + 20); assert(sum == 3)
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
  collectgarbage(); collectgarbage()
  noerrors()
end


print("testing step budget")

do
  T = 0
  local ran = 0
  for _ = 1, 10 do task.later(function () ran = ran + 1 end) end
  local allowed = 3
  local count = task.step(T, function ()
    allowed = allowed - 1
    return allowed >= 0
  end)
  assert(count == 3 and ran == 3)
  local count2 = task.step(T)
  assert(count2 == 7 and ran == 10)

  -- an error in 'more' leaves things as they were
  task.later(function () ran = ran + 1 end)
  assert(not pcall(task.step, T, function () error("budget broke") end))
  assert(task.step(T) == 1 and ran == 11)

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
  noerrors()
end


print("testing finished tasks are collected")

do
  local weak = collectable(
    function () return task.spawn(function () task.wait(1) end) end,
    function () return task.async(function () task.wait(1); return 1 end) end)
  step(T + 1)
  collectgarbage(); collectgarbage()
  assert(weak[1] == nil and weak[2] == nil)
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
