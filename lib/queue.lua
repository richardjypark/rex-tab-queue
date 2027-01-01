-- Numbering rules for waiting tabs. This module never calls Rex, so it can be
-- tested with any Lua 5.1.
--
-- state.seq      counts notifications, so that a lower number arrived earlier
-- state.pending  block ID -> the seq of its unread notification
-- state.tabs     window ID -> { base, auto, shown } for each tab we renamed:
--                its own name, whether that name was automatic, our label

local M = {}

local ATTENTION = { done = true, blocked = true, error = true }
local MAX_LABEL = 128 -- session.set_window_label rejects more characters
local UTF8_CHAR = "[%z\1-\127\194-\244][\128-\191]*"

function M.new_state()
  return { seq = 0, pending = {}, tabs = {} }
end

function M.is_attention(record_state)
  return ATTENTION[record_state] == true
end

-- A keycap emoji is a digit, U+FE0F, and U+20E3. 12 is two of them.
local KEYCAP = "\239\184\143\226\131\163"

function M.badge(n)
  return (tostring(n):gsub("%d", "%0" .. KEYCAP))
end

local function strip_badge(label)
  local rest, found = label, 0
  repeat
    rest, found = rest:gsub("^%d" .. KEYCAP, "")
  until found == 0
  return rest == label and label or (rest:gsub("^%s+", ""))
end

-- Rex gives a tab without a name this label.
function M.default_label(window_id)
  return "Window " .. window_id:sub(-8)
end

local function clean(title)
  local text = (title or ""):gsub("[%z\1-\31\127]", " "):gsub("\194[\128-\159]", " ")
  text = text:gsub("^%s+", ""):gsub("%s+$", "")
  return text ~= "" and text or "Terminal"
end

local function with_badge(n, base)
  local badge = M.badge(n)
  local room = MAX_LABEL - #badge:gsub(UTF8_CHAR, "x") - 1
  local kept = {}
  for char in base:gmatch(UTF8_CHAR) do
    if #kept == room then break end
    kept[#kept + 1] = char
  end
  return badge .. " " .. table.concat(kept)
end

-- Applies one status report. records is the block's record ID -> state table.
-- Only a change of state counts, so a program that repeats "done" after you
-- read it doesn't bring the number back. Returns true if pending changed.
function M.report(state, records, block_id, record_id, record_state)
  local previous = records[record_id]
  records[record_id] = record_state
  if M.is_attention(record_state) then
    if previous == record_state or state.pending[block_id] then return false end
    state.seq = state.seq + 1
    state.pending[block_id] = state.seq
    return true
  end
  return M.settle(state, records, block_id)
end

-- Drops the block's notification once none of its records wants attention.
function M.settle(state, records, block_id)
  if not state.pending[block_id] then return false end
  for _, record_state in pairs(records) do
    if M.is_attention(record_state) then return false end
  end
  state.pending[block_id] = nil
  return true
end

-- Finds the tab's own name, following any rename made while it had a number.
local function own_name(tab, window)
  if window.label == M.default_label(window.window_id) then
    return { auto = true, base = tab and tab.auto and tab.base or nil }
  end
  if not tab then return { auto = false, base = window.label } end
  if window.label == tab.shown then return { auto = tab.auto, base = tab.base } end
  local base = strip_badge(window.label)
  if base == "" then return { auto = true } end
  return { auto = tab.auto and base == tab.base, base = base }
end

-- Finds the tab that has waited longest, even when it is the only one and has no
-- number. Returns { session_id, window_id, block_id }, or nil if none waits.
function M.first(state, windows)
  local first, first_seq
  for _, window in ipairs(windows) do
    for _, block_id in ipairs(window.blocks) do
      local seq = state.pending[block_id]
      if seq and not window.viewed and (not first or seq < first_seq) then
        first_seq = seq
        first = { session_id = window.session_id, window_id = window.window_id, block_id = block_id }
      end
    end
  end
  return first
end

-- Works out every label that has to change.
--
-- windows  every window on the server: { session_id, window_id, label, viewed,
--          blocks = { block IDs } }. viewed means that it is on a screen now.
-- seen     window ID -> true for tabs opened since the last call
-- title_of function(window, block_id) giving a terminal's title
--
-- Returns a list of { session_id, window_id, label, tab }. tab is what to keep
-- in state.tabs before the rename, or nil to forget the tab after it.
function M.plan(state, windows, seen, title_of)
  local placed, exists, waiting = {}, {}, {}
  for _, window in ipairs(windows) do
    exists[window.window_id] = true
    local first, first_block
    for _, block_id in ipairs(window.blocks) do
      placed[block_id] = true
      if window.viewed or seen[window.window_id] then state.pending[block_id] = nil end
      local seq = state.pending[block_id]
      if seq and (not first or seq < first) then first, first_block = seq, block_id end
    end
    if first then
      waiting[#waiting + 1] = { seq = first, window_id = window.window_id, block_id = first_block }
    end
  end
  for block_id in pairs(state.pending) do
    if not placed[block_id] then state.pending[block_id] = nil end
  end
  for window_id in pairs(state.tabs) do
    if not exists[window_id] then state.tabs[window_id] = nil end
  end

  local rank = {}
  if #waiting >= 2 then
    table.sort(waiting, function(a, b) return a.seq < b.seq end)
    for n, entry in ipairs(waiting) do
      rank[entry.window_id] = { n = n, block_id = entry.block_id }
    end
  end

  local renames = {}
  for _, window in ipairs(windows) do
    local id, tab = window.window_id, state.tabs[window.window_id]
    local place = rank[id]
    if place or tab then
      local name = own_name(tab, window)
      local label, keep
      if place then
        name.base = name.base or clean(title_of(window, place.block_id))
        label = with_badge(place.n, name.base)
        keep = { base = name.base, auto = name.auto, shown = label }
      else
        label = name.auto and M.default_label(id) or name.base
      end
      if label == window.label then
        state.tabs[id] = keep
      else
        renames[#renames + 1] =
          { session_id = window.session_id, window_id = id, label = label, tab = keep }
      end
    end
  end
  return renames
end

return M
