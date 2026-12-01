-- ================================================================
-- These tests are mostly adapted from Lua 5.4 tests for TBC variables
-- ('defer ... end' runs its block when the enclosing scope exits)

-- Test defer statement
do
    local y = 0
    local function x()
        defer y = y + 1 end
        defer y = y * 10 end
        assert(y == 0)
    end
    x()
    assert(y == 1)   -- last in, first out: (0 * 10) + 1
    print 'Test 1 OK'
end

-- Test defer statement
do
    local y = 0
    local function x()
        defer y = y + 1 end
        error('raise error', 0)
        defer y = y + 2 end -- will not be called
    end
    local ok, msg = pcall(x)
    assert(not ok and msg == 'raise error' and y == 1)
    print 'Test 2 OK'
end

-- Test defer statement
do
    local y = 0
    local function x()
        defer y = y + 1 end
        defer y = y + 2; error('err', 0) end
        defer y = y + 3 end
    end
    local ok, msg = pcall(x)
    assert(not ok and msg == 'err' and y == 6)
    print 'Test 3 OK'
end

-- Test defer statement in tailcalls
do
    local y = 0
    local function x (n)
        defer y = y + 1 end
        if n > 0 then return x(n - 1) end
        assert(y == 0)   -- no frame has exited yet: not a tail call
        return 'done'
    end
    assert(x(3) == 'done' and y == 4)
    print 'Test 4 OK'
end

-- Simulate a test of resource closure with defer
do
    local y = 0
    local z = { count = 0 }
    z.__index = z;
    function z:new()
        local object = {}
        setmetatable(object, z)
        return object
    end
    function z:open(arg)
        if (arg) then
            z.count = z.count + 1
            return
        end
        y = 1
        error('error opening')
    end
    function z.close()
        z.count = z.count - 1
    end
    local function x(arg)
        local f = z:new()
        f:open(arg)
        assert(z.count == 1)
        defer f:close() end
    end
    x('filename')
    assert(y == 0)
    assert(z.count == 0)
    assert(not pcall(x, false))
    assert(z.count == 0)
    assert(y == 1)
    print 'Test 5 OK'
end

--- Test stack reallocation in defer statement
do
    local function x(a) if a <= 0 then return else x(a-1) end end
    local y = 1000
    local function z(...)
        -- recursive call to make stack
        defer x(y) end
        return ...
    end
    do
        local a,b,c = z(1,2,3)
        assert(a == 1 and b == 2 and c == 3)
        a,b,c = z(3,2,1)
        assert(a == 3 and b == 2 and c == 1)
        local t = {}
        for i = 1, 200 do t[i] = i end
        local r = table.pack(z(table.unpack(t)))
        assert(r.n == 200)
        for i = 1, 200 do assert(r[i] == i) end
    end
    -- the stack of a new coroutine moves while a deferred block is pending
    local ran = 0
    local co = coroutine.wrap(function ()
        defer ran = ran + 1 end
        x(y)
        assert(ran == 0)
        return "done"
    end)
    assert(co() == "done" and ran == 1)
    print 'Test 6 OK'
end

-- Adapted from Lua 5.4
local function stack(n) n = ((n == 0) or stack(n - 1)) end

local function func2close (f, x, y)
    local obj = setmetatable({}, {__close = f})
    if x then
        return x, obj, y
    else
        return obj
    end
end

do
    local function t()
        local a = {}
        do
            local b = false   -- not to be closed
            -- x is <close>
            local x = setmetatable({"x"}, {__close = function (self)
                                                    a[#a + 1] = self[1] end})
            defer getmetatable(x).__close(x) end
            -- y is <close>
            local w, y, z = func2close(function (self, err)
                                    assert(err == nil); a[#a + 1] = "y"
                                end, 10, 20)
            defer getmetatable(y).__close(y) end
            local c = nil  -- not to be closed
            a[#a + 1] = "in"
            assert(w == 10 and z == 20)
        end
        a[#a + 1] = "out"
        assert(a[1] == "in" and a[2] == "y" and a[3] == "x" and a[4] == "out")
    end
    t()
    print 'Test 7 OK'
end

do
    local function t()
    local X = false

    local x, closescope = func2close(function () stack(10); X = true end, 100)
    assert(x == 100);  x = 101;   -- 'x' is not read-only

    -- closing functions do not corrupt returning values
    local function foo (x)
        local _ = closescope
        defer getmetatable(_).__close(_) end
        return x, X, 23
    end

    local a, b, c = foo(1.5)
    assert(a == 1.5 and b == false and c == 23 and X == true)

    X = false
    foo = function (x)
        local _ = closescope
        defer getmetatable(_).__close(_) end
        local y = 15
        return y
    end

    assert(foo() == 15 and X == true)

    X = false
    foo = function ()
        local x = closescope
        defer getmetatable(x).__close(x) end
        return x
    end

    assert(foo() == closescope and X == true)
    end
    t()
    print 'Test 8 OK'
end

do
    local function t()
        -- calls cannot be tail in the scope of to-be-closed variables
        local X, Y
        local function foo ()
            local _ = func2close(function () Y = 10 end)
            defer getmetatable(_).__close(_) end
            assert(X == true and Y == nil)    -- 'X' not closed yet
            return 1,2,3
        end

        local function bar ()
            local _ = func2close(function () X = false end)
            defer getmetatable(_).__close(_) end
            X = true
            do
                return foo()    -- not a tail call!
            end
        end

        local a, b, c, d = bar()
        assert(a == 1 and b == 2 and c == 3 and X == false and Y == 10 and d == nil)
    end
    t()
    print 'Test 9 OK'
end

do
    local function t()
        -- an error in a wrapped coroutine closes variables
        local x = false
        local y = false
        local co = coroutine.wrap(function ()
            local xv = func2close(function () x = true end)
            defer getmetatable(xv).__close(xv) end
            do
                local yv = func2close(function () y = true end)
                defer getmetatable(yv).__close(yv) end
                coroutine.yield(100)   -- yield doesn't close variable
            end
            coroutine.yield(200)   -- yield doesn't close variable
            error(23)              -- error does
        end)

        local b = co()
        assert(b == 100 and not x and not y)
        b = co()
        assert(b == 200 and not x and y)
        local a, b = pcall(co)
        assert(not a and b == 23 and x and y)
    end
    t()
    print 'Test 10 OK'
end

-- a suspended coroutine should not close its variables when collected
do
    local function t()
        local closed = false
        local gone = setmetatable({}, {__mode = "k"})
        local co
        co = coroutine.wrap(function()
            -- should not run
            local x = func2close(function () closed = true end)
            defer getmetatable(x).__close(x) end
            co = nil
            coroutine.yield()
        end)
        gone[co] = true
        co()                 -- start coroutine
        assert(co == nil)    -- eventually it will be collected
        return gone, function () return closed end
    end
    local gone, closed = t()
    collectgarbage()
    assert(next(gone) == nil and not closed())
    print 'Test 11 OK'
end

do
    local function t()
        -- error in a wrapped coroutine raising errors when closing a variable
        local x = 0
        local co = coroutine.wrap(function ()
            local xx = func2close(function () x = x + 1; error("@YYY") end)
            defer getmetatable(xx).__close(xx) end
            local xv = func2close(function () x = x + 1; error("@XXX") end)
            defer getmetatable(xv).__close(xv) end
            coroutine.yield(100)
            error(200)
        end)
        assert(co() == 100); assert(x == 0)
        local st, msg = pcall(co); assert(x == 2)
        assert(not st and string.find(msg, "@YYY"))   -- should get last error raised

        local x = 0
        local y = 0
        co = coroutine.wrap(function ()
            local xx = func2close(function () y = y + 1; error("YYY") end)
            defer getmetatable(xx).__close(xx) end
            local xv = func2close(function () x = x + 1; error("XXX") end)
            defer getmetatable(xv).__close(xv) end
            coroutine.yield(100)
            return 200
        end)
        assert(co() == 100); assert(x == 0)
        local st, msg = pcall(co)
        assert(x == 1 and y == 1)
        -- should get last error raised
        assert(not st and string.find(msg, "%w+%.%w+:%d+: YYY"))
    end
    t()
    print 'Test 12 OK'
end

-- blocks, loops, break and goto run the deferred code of the scope they leave
do
    local log = {}
    local function add (x) log[#log + 1] = x end
    for i = 1, 3 do
        defer add(("end%s"):format(i)) end
        add(i)
    end
    while true do
        defer add("w") end
        add("b")
        break
    end
    do
        defer add("g") end
        goto out
    end
    ::out::
    do
        defer add("outer") end
        do
            defer add("inner") end
            add("body")
        end
        add("between")
    end
    assert(table.concat(log, " ") ==
           "1 end1 2 end2 3 end3 b w g body inner between outer")
    print 'Test 13 OK'
end

-- deferred code sees the current values of the variables it uses, but
-- cannot change values already returned
do
    local function f ()
        local x = 1
        defer x = x * 100; assert(x == 200) end
        x = 2
        return x
    end
    assert(f() == 2)
    local n = 0
    local function g ()
        defer n = n + 1 end
        do return n end
    end
    assert(g() == 0 and n == 1)
    print 'Test 14 OK'
end

-- an error in deferred code replaces the error being raised; the other
-- deferred blocks still run
do
    local log = {}
    local ok, msg = pcall(function ()
        defer log[#log + 1] = "first" end
        defer error("second", 0) end
        defer log[#log + 1] = "third" end
        error("original", 0)
    end)
    assert(not ok and msg == "second" and table.concat(log, " ") == "third first")
    local e = {}
    ok, msg = pcall(function () defer error(e) end end)
    assert(not ok and msg == e)
    print 'Test 15 OK'
end

-- closing a suspended coroutine runs its pending deferred code once
do
    local n = 0
    local co = coroutine.create(function ()
        defer n = n + 1 end
        coroutine.yield()
        n = 100
    end)
    assert(coroutine.resume(co) and n == 0)
    assert(coroutine.close(co) and n == 1 and coroutine.status(co) == "dead")
    assert(coroutine.close(co) and n == 1)
    print 'Test 16 OK'
end

-- deferred code and to-be-closed variables share one scope order
do
    local log = {}
    do
        local a <close> = func2close(function () log[#log + 1] = "a" end)
        defer log[#log + 1] = "b" end
        local c <close> = func2close(function () log[#log + 1] = "c" end)
        defer
            defer log[#log + 1] = "e" end  -- nested: runs when its block ends
            log[#log + 1] = "d"
        end
    end
    assert(table.concat(log) == "decba")
    print 'Test 17 OK'
end

-- the built-in defer(fn) (func2close(fn) without DEFER_OLD) makes a
-- to-be-closed object that calls its function
do
    local f2c = rawget(_G, "defer") or rawget(_G, "func2close")
    assert(type(f2c) == "function")
    local got = {}
    do
        local x <close> = f2c(function (obj, err) got[1] = obj; got[2] = err end)
        defer got[3] = got[1] or "unset" end   -- runs before 'x' is closed
        got.x = x
    end
    assert(got[1] == got.x and got[2] == nil and got[3] == "unset")
    local ok, msg = pcall(function ()
        local y <close> = f2c(function (_, err) got[4] = err end)
        error("boom", 0)
    end)
    assert(not ok and msg == "boom" and got[4] == "boom")
    print 'Test 18 OK'
end

-- 'defer' starts a statement only where a name could not continue,
-- so it stays usable as a name; its block takes no varargs
do
    assert(load("local defer = 1; defer = defer + 1; return defer")() == 2)
    assert(load("local defer = {}; defer.x = 1; defer[2] = 2; return defer.x + defer[2]")() == 3)
    assert(load("local defer = function (s) return s end; return defer 'x', defer {}")() == "x")
    local f, msg = load("defer return ... end")
    assert(not f and string.find(msg, "'...'", 1, true))
    assert(load("defer end; defer ; end"))
    local box = {0}
    assert(load("local t = ...; defer t[1] = 1 end; return t[1]")(box) == 0 and box[1] == 1)
    print 'Test 19 OK'
end

-- deferred code may yield, in order with '<close>' variables
do
    local log = {}
    local co = coroutine.wrap(function ()
        do
            defer log[#log + 1] = "d1"; coroutine.yield("y1"); log[#log + 1] = "d1b" end
            defer log[#log + 1] = "d2"; coroutine.yield("y2") end
            local _ <close> = setmetatable({}, {__close = function () log[#log + 1] = "c"; coroutine.yield("yc") end})
        end
        return "done"
    end)
    assert(co() == "yc" and co() == "y2" and co() == "y1" and co() == "done")
    assert(table.concat(log, " ") == "c d2 d1 d1b")
    co = coroutine.wrap(function ()
        return pcall(function () defer coroutine.yield("unwinding") end error("E", 0) end)
    end)
    assert(co() == "unwinding")
    local ok, e = co()
    assert(not ok and e == "E")
    print 'Test 20 OK'
end

print 'OK'
