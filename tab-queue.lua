-- Numbers the tabs that are waiting for you, oldest first, while two or more
-- are waiting.
--
--   rex do tab-queue.lua --all                run until stopped
--   rex do tab-queue.lua restore=true         put every tab's own name back
--   rex do tab-queue.lua --all state=FILE     keep the state in FILE

local queue = require("lib.queue")

local SYNC_DELAY = 0.05 -- seconds, so that a burst of events is one update

local function state_path()
  if rex.args.state then return rex.args.state end
  local base = os.getenv("XDG_STATE_HOME")
  if not base or base == "" then base = rex.fs.home_dir() .. "/.local/state" end
  return base .. "/rex-tab-queue/state.json"
end

local path = state_path()

local function load_state()
  local file = io.open(path, "r")
  if not file then return queue.new_state() end
  local text = file:read("*a")
  file:close()
  local saved, err = rex.json.decode(text)
  if type(saved) ~= "table" or type(saved.seq) ~= "number" then
    rex.log("warn", "ignoring unreadable state in " .. path .. ": " .. tostring(err))
    return queue.new_state()
  end
  return { seq = saved.seq, pending = saved.pending or {}, tabs = saved.tabs or {} }
end

local saved_text

-- Written to a new file and renamed, so that a crash never leaves half a file.
local function save_state(state)
  local text = assert(rex.json.encode(state))
  if text == saved_text then return end
  local file = assert(io.open(path .. ".new", "w"))
  assert(file:write(text))
  assert(file:close())
  assert(os.rename(path .. ".new", path))
  saved_text = text
end

local function call(method, args)
  local result, err = rex.call(method, args)
  if err ~= nil then error(method .. ": " .. tostring(err), 0) end
  return result
end

local function block_call(block, method)
  return rex.block.call(block.creator_name, method, {
    session_id = block.session_id,
    block_id = block.block_id,
  })
end

local TERMINAL = "com.superlogical.terminal"

-- Returns session ID -> true for the sessions that are on someone's screen. An
-- app asks for a terminal's size each time it shows the terminal, so the newest
-- request of each connected client tells which session it shows.
local function sessions_on_screen(terminals)
  local newest = {}
  for _, client in ipairs(call("client.list").clients or {}) do
    if client.connection_state ~= "lost" then newest[client.client_id] = { at = "" } end
  end
  for _, block in pairs(terminals) do
    local size = block_call(block, "size")
    for _, request in ipairs(size and size.desired or {}) do
      local last = newest[request.client_id]
      if last and request.updated_at > last.at then
        last.at, last.session_id = request.updated_at, block.session_id
      end
    end
  end
  local on_screen = {}
  for _, last in pairs(newest) do
    if last.session_id then on_screen[last.session_id] = true end
  end
  return on_screen
end

-- Raises an error if any session can't be read, because a plan made from part
-- of the server would forget the tabs it can't see.
local function read_windows()
  local windows, terminals = {}, {}
  for _, session in ipairs(call("session.list").sessions or {}) do
    local view = call("session.view", { session_id = session.session_id })
    for _, window in ipairs(view.windows or {}) do
      local blocks = {}
      for _, layer in ipairs(window.layers or {}) do
        for _, block in ipairs(layer.blocks or {}) do
          blocks[#blocks + 1] = block.block_id
          if block.creator_name == TERMINAL then
            terminals[block.block_id] = {
              session_id = session.session_id,
              block_id = block.block_id,
              creator_name = block.creator_name,
            }
          end
        end
      end
      windows[#windows + 1] = {
        session_id = session.session_id,
        window_id = window.window_id,
        label = window.label or "",
        viewed = window.window_id == view.active_window_id,
        blocks = blocks,
      }
    end
  end
  local on_screen = sessions_on_screen(terminals)
  for _, window in ipairs(windows) do
    window.viewed = window.viewed and on_screen[window.session_id] == true
  end
  return windows, terminals
end

local state = load_state()

local function apply(renames)
  for _, rename in ipairs(renames) do
    -- Saved before the rename, so the tab's own name survives a crash.
    if rename.tab then
      state.tabs[rename.window_id] = rename.tab
      save_state(state)
    end
    call("session.set_window_label", {
      session_id = rename.session_id,
      window_id = rename.window_id,
      label = rename.label,
    })
    if not rename.tab then state.tabs[rename.window_id] = nil end
  end
  save_state(state)
end

local seen = {}

local function sync()
  local windows, terminals = read_windows()
  local opened = seen
  seen = {}
  apply(queue.plan(state, windows, opened, function(_, block_id)
    local result = terminals[block_id] and block_call(terminals[block_id], "title")
    return result and result.title
  end))
end

assert(rex.fs.mkdir((path:gsub("/[^/]*$", ""))))

-- Without this, calls that name a session fail until the script is listening.
call("session.attach_all", { event_scope = "all" })

if rex.args.restore then
  local pending = state.pending
  state.pending = {}
  sync()
  state.pending = pending
  save_state(state)
  return
end

local records = {} -- block ID -> record ID -> state

local function records_of(block_id)
  records[block_id] = records[block_id] or {}
  return records[block_id]
end

local sync_timer
local function schedule()
  if sync_timer and sync_timer:active() then return end
  sync_timer = rex.after(SYNC_DELAY, sync)
end

local function tracking()
  return next(state.pending) ~= nil or next(state.tabs) ~= nil
end

rex.on("terminal.program_status_changed", function(ctx, ev)
  local changed =
    queue.report(state, records_of(ctx.block_id), ctx.block_id, ev.id or "", ev.record.state)
  if changed then schedule() end
end)

rex.on("terminal.program_status_removed", function(ctx, ev)
  local block_records = records_of(ctx.block_id)
  for _, id in ipairs(ev.ids or {}) do block_records[id] = nil end
  if queue.settle(state, block_records, ctx.block_id) then schedule() end
end)

rex.on("active_window_changed", function(_, ev)
  if not ev.window_id or not tracking() then return end
  seen[ev.window_id] = true
  schedule()
end)

rex.on("block_closed", function(_, ev) records[ev.block_id] = nil end)

-- These cover tabs that are renamed or closed, panes that move between tabs, and
-- an app that shows another session or is back after a lost connection.
for _, event in ipairs({
  "session_view_changed", "terminal.size_changed", "client_connection_changed",
}) do
  rex.on(event, function()
    if tracking() then schedule() end
  end)
end

-- Answers init.lua, which runs in another Rex server when the app is on another
-- machine, and finds this script by its label.
call("client.set_label", { label = "rex-tab-queue" })
rex.on("client_perform_requested", function(_, ev)
  local answer = { call_id = ev.call_id }
  if ev.action == "next" then
    local first = queue.first(state, (read_windows()))
    if first then
      call("session.focus_block", { session_id = first.session_id, block_id = first.block_id })
    end
    answer.result = first or false
  else
    answer.error = { code = "not_supported", message = "the only action is next" }
  end
  call("client.reply", answer)
end)

-- Statuses reported before this script started are known but not numbered,
-- because there is no telling whether you have read them.
local _, terminals = read_windows()
for block_id, block in pairs(terminals) do
  local result = block_call(block, "program_status")
  for _, record in ipairs(result and result.records or {}) do
    records_of(block_id)[record.id or ""] = record.state
  end
end
for block_id in pairs(state.pending) do
  queue.settle(state, records_of(block_id), block_id)
end
sync()
