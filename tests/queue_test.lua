-- Run from the repository root: lua5.1 tests/queue_test.lua
package.path = "./?.lua;" .. package.path
local queue = require("lib.queue")

local tests, failed = {}, 0
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end
local function eq(got, want, what)
  if got ~= want then
    error(("%s: got %q, want %q"):format(what or "value", tostring(got), tostring(want)), 2)
  end
end

-- A fake server: tabs in order, each with one block named after it.
local function world(...)
  local w = { state = queue.new_state(), records = {}, windows = {}, writes = 0 }
  for _, label in ipairs({ ... }) do
    local n = #w.windows + 1
    local id = ("window:%08d"):format(n)
    w.windows[n] = {
      session_id = "s", window_id = id, viewed = false, blocks = { "b" .. n },
      label = label == "" and queue.default_label(id) or label,
    }
  end
  function w.report(n, state, id)
    local block = "b" .. n
    w.records[block] = w.records[block] or {}
    return queue.report(w.state, w.records[block], block, id or "", state)
  end
  function w.sync(seen)
    local renames = queue.plan(w.state, w.windows, seen or {}, function(_, block)
      return "title of " .. block
    end)
    for _, r in ipairs(renames) do
      for _, window in ipairs(w.windows) do
        if window.window_id == r.window_id then window.label = r.label end
      end
      w.state.tabs[r.window_id] = r.tab
      w.writes = w.writes + 1
    end
  end
  function w.open(n)
    for i, window in ipairs(w.windows) do window.viewed = i == n end
    w.sync()
  end
  function w.labels()
    local out = {}
    for i, window in ipairs(w.windows) do out[i] = window.label end
    return table.concat(out, "|")
  end
  return w
end

test("one waiting tab gets no number", function()
  local w = world("a", "b")
  w.report(1, "done"); w.sync()
  eq(w.labels(), "a|b"); eq(w.writes, 0)
end)

test("numbers follow arrival, not tab position", function()
  local w = world("a", "b", "c")
  w.report(3, "done"); w.report(1, "blocked"); w.report(2, "error"); w.sync()
  eq(w.labels(), "2️⃣ a|3️⃣ b|1️⃣ c")
end)

test("opening a tab moves the rest up, and the last number disappears", function()
  local w = world("a", "b", "c", "d")
  w.report(1, "done"); w.report(2, "done"); w.report(3, "done"); w.sync()
  w.open(1); eq(w.labels(), "a|1️⃣ b|2️⃣ c|d")
  w.open(2); eq(w.labels(), "a|b|c|d")
  eq(next(w.state.tabs), nil, "tabs left")
end)

test("the selected tab of a session that nobody is looking at is numbered", function()
  local w = world("a", "b", "c")
  w.windows[2].session_id, w.windows[3].session_id = "s2", "s3"
  w.open(1)
  w.report(3, "done"); w.report(2, "done"); w.sync()
  eq(w.labels(), "a|2️⃣ b|1️⃣ c")
end)

test("the first tab is the one that has waited longest", function()
  local w = world("a", "b", "c")
  eq(queue.first(w.state, w.windows), nil)
  w.windows[2].blocks = { "b4", "b2" }
  w.report(2, "done"); w.sync(); eq(w.labels(), "a|b|c")
  eq(queue.first(w.state, w.windows).block_id, "b2", "alone, so without a number")
  w.report(1, "done"); w.report(4, "done"); w.sync(); eq(w.labels(), "2️⃣ a|1️⃣ b|c")
  local first = queue.first(w.state, w.windows)
  eq(first.window_id, w.windows[2].window_id); eq(first.block_id, "b2")
  w.windows[2].viewed = true
  eq(queue.first(w.state, w.windows).block_id, "b1", "b is on screen")
end)

test("a tab opened and left between syncs is read", function()
  local w = world("a", "b", "c")
  for n = 1, 3 do w.report(n, "done") end
  w.sync({ [w.windows[2].window_id] = true })
  eq(w.labels(), "1️⃣ a|b|2️⃣ c")
end)

test("the tab you are on is never numbered", function()
  local w = world("a", "b", "c")
  w.open(1)
  for n = 1, 3 do w.report(n, "done") end
  w.sync(); eq(w.labels(), "a|1️⃣ b|2️⃣ c")
end)

test("working and idle clear a notification", function()
  local w = world("a", "b", "c")
  for n = 1, 3 do w.report(n, "blocked") end
  w.sync(); w.report(1, "working"); w.sync()
  eq(w.labels(), "a|1️⃣ b|2️⃣ c")
end)

test("repeating a status after it was read is not a new notification", function()
  local w = world("a", "b", "c")
  w.report(1, "done"); w.report(2, "done"); w.sync()
  w.open(1); w.open(3)
  eq(w.report(1, "done"), false); w.sync(); eq(w.labels(), "a|b|c")
  w.report(1, "working"); w.report(1, "done"); w.sync()
  eq(w.labels(), "2️⃣ a|1️⃣ b|c")
end)

test("a new status keeps the original place in line", function()
  local w = world("a", "b")
  w.report(1, "blocked"); w.report(2, "done"); w.report(1, "error"); w.sync()
  eq(w.labels(), "1️⃣ a|2️⃣ b")
end)

test("a block waits until all of its records settle", function()
  local w = world("a", "b")
  w.report(1, "done"); w.report(1, "blocked", "task"); w.report(2, "done")
  w.report(1, "working", "task"); w.sync(); eq(w.labels(), "1️⃣ a|2️⃣ b")
  w.report(1, "idle"); w.sync(); eq(w.labels(), "a|b")
end)

test("a tab with several waiting panes gets its earliest number", function()
  local w = world("a", "b")
  w.windows[1].blocks = { "b1", "b3" }
  w.report(3, "done"); w.report(2, "done"); w.report(1, "done"); w.sync()
  eq(w.labels(), "1️⃣ a|2️⃣ b")
end)

test("an unnamed tab shows its title and becomes unnamed again", function()
  local w = world("", "b", "c")
  w.report(1, "done"); w.report(2, "done"); w.sync()
  eq(w.labels(), "1️⃣ title of b1|2️⃣ b|c")
  w.open(2); eq(w.labels(), "Window 00000001|b|c")
end)

test("a rename while numbered is kept", function()
  local w = world("a", "", "c", "d")
  for n = 1, 3 do w.report(n, "done") end
  w.sync()
  w.windows[1].label = "new"; w.windows[2].label = "2️⃣ named"; w.sync()
  eq(w.labels(), "1️⃣ new|2️⃣ named|3️⃣ c|d")
  w.open(3); w.open(1); eq(w.labels(), "new|named|c|d")
end)

test("clearing the name while numbered makes the tab unnamed", function()
  for _, cleared in ipairs({ "Window 00000001", "1️⃣" }) do
    local w = world("a", "b", "c")
    w.report(1, "done"); w.report(2, "done"); w.sync()
    w.windows[1].label = cleared; w.sync(); eq(w.labels(), "1️⃣ title of b1|2️⃣ b|c")
    w.open(2); eq(w.labels(), "Window 00000001|b|c")
  end
end)

test("a crash between saving and renaming loses nothing", function()
  local w = world("a", "", "c")
  w.report(1, "done"); w.report(2, "done")
  for _, r in ipairs(queue.plan(w.state, w.windows, {}, function() return "t" end)) do
    w.state.tabs[r.window_id] = r.tab
  end
  w.sync(); eq(w.labels(), "1️⃣ a|2️⃣ t|c")
  w.open(1); eq(w.labels(), "a|Window 00000002|c")
end)

test("closed tabs and blocks are forgotten", function()
  local w = world("a", "b", "c")
  for n = 1, 3 do w.report(n, "done") end
  w.sync(); table.remove(w.windows, 1); w.sync()
  eq(w.labels(), "1️⃣ b|2️⃣ c"); eq(w.state.pending.b1, nil, "pending")
  eq(w.state.tabs["window:00000001"], nil, "tab")
end)

test("nothing is written when nothing changed", function()
  local w = world("a", "b")
  w.report(1, "done"); w.report(2, "done"); w.sync(); w.sync(); eq(w.writes, 2)
end)

test("a name that already starts with a number is left alone", function()
  local w = world("1️⃣ mine", "b", "c")
  w.report(2, "done"); w.report(1, "done"); w.sync()
  eq(w.labels(), "2️⃣ 1️⃣ mine|1️⃣ b|c")
  w.open(3); w.open(2); eq(w.labels(), "1️⃣ mine|b|c")
end)

test("long names are cut to the limit and restored in full", function()
  local long = ("é"):rep(128)
  local w = world(long, "b", "c")
  w.report(1, "done"); w.report(2, "done"); w.sync()
  eq(w.windows[1].label, "1️⃣ " .. ("é"):rep(124))
  w.open(2); eq(w.windows[1].label, long)
end)

test("titles lose control characters", function()
  local w = world("", "b")
  w.report(1, "done"); w.report(2, "done")
  for _, r in ipairs(queue.plan(w.state, w.windows, {}, function() return "\27a\tb\194\155 " end)) do
    if r.window_id == "window:00000001" then eq(r.label, "1️⃣ a b") end
  end
end)

test("ten and up use one keycap per digit, and strip cleanly", function()
  eq(queue.badge(9), "9️⃣"); eq(queue.badge(12), "1️⃣2️⃣")
  local names = {}
  for n = 1, 12 do names[n] = "t" .. n end
  names[13] = "last"
  local w = world(unpack(names))
  for n = 1, 12 do w.report(n, "done") end
  w.sync(); eq(w.windows[12].label, "1️⃣2️⃣ t12")
  w.windows[12].label = "1️⃣2️⃣ 7 dwarfs"; w.sync()
  eq(w.windows[12].label, "1️⃣2️⃣ 7 dwarfs")
  w.report(12, "working"); w.sync(); eq(w.windows[12].label, "7 dwarfs")
end)

for _, t in ipairs(tests) do
  local ok, err = pcall(t.fn)
  if not ok then failed = failed + 1 end
  print((ok and "ok    " or "FAIL  ") .. t.name .. (ok and "" or "\n      " .. tostring(err)))
end
print(("%d tests, %d failed"):format(#tests, failed))
os.exit(failed == 0 and 0 or 1)
