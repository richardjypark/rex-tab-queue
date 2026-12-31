-- Numbers the tabs that are waiting for you, oldest first, while two or more
-- are waiting.
--
--   rex do tab-order.lua --all                run until stopped
--   rex do tab-order.lua restore=true         put every tab's own name back
--   rex do tab-order.lua --all state=FILE     keep the state in FILE

local order = require("lib.order")

local SYNC_DELAY = 0.05 -- seconds, so that a burst of events is one update

local function state_path()
  if rex.args.state then return rex.args.state end
  local base = os.getenv("XDG_STATE_HOME")
  if not base or base == "" then base = rex.fs.home_dir() .. "/.local/state" end
  return base .. "/rex-tab-order/state.json"
end

local path = state_path()

local function load_state()
  local file = io.open(path, "r")
  if not file then return order.new_state() end
  local text = file:read("*a")
  file:close()
  local saved, err = rex.json.decode(text)
  if type(saved) ~= "table" or type(saved.seq) ~= "number" then
    rex.log("warn", "ignoring unreadable state in " .. path .. ": " .. tostring(err))
    return order.new_state()
  end
  return { seq = saved.seq, pending = saved.pending or {}, tabs = saved.tabs or {} }
end

-- Written to a new file and renamed, so that a crash never leaves half a file.
local function save_state(state)
  local file = assert(io.open(path .. ".new", "w"))
  assert(file:write(assert(rex.json.encode(state))))
  assert(file:close())
  assert(os.rename(path .. ".new", path))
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
        active = window.window_id == view.active_window_id,
        blocks = blocks,
      }
    end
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
  apply(order.plan(state, windows, opened, function(_, block_id)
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
    order.report(state, records_of(ctx.block_id), ctx.block_id, ev.id or "", ev.record.state)
  if changed then schedule() end
end)

rex.on("terminal.program_status_removed", function(ctx, ev)
  local block_records = records_of(ctx.block_id)
  for _, id in ipairs(ev.ids or {}) do block_records[id] = nil end
  if order.settle(state, block_records, ctx.block_id) then schedule() end
end)

rex.on("active_window_changed", function(_, ev)
  if not ev.window_id or not tracking() then return end
  seen[ev.window_id] = true
  schedule()
end)

rex.on("block_closed", function(_, ev) records[ev.block_id] = nil end)

-- Covers tabs that are renamed or closed, and panes that move between tabs.
rex.on("session_view_changed", function()
  if tracking() then schedule() end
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
  order.settle(state, records_of(block_id), block_id)
end
sync()
