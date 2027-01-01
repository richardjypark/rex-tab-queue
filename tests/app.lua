-- Plays the Rex app for live_test.sh. Like the app, it shows a session by asking
-- for the size of the terminals in its selected tab, and goes to another session
-- when it is asked to perform session.select.

local function call(method, args)
  local result, err = rex.call(method, args)
  if err ~= nil then error(method .. ": " .. tostring(err), 0) end
  return result
end

local function show(session_id, window_id)
  call("session.attach", { session_id = session_id })
  if window_id then
    call("session.focus_window", { session_id = session_id, window_id = window_id })
  end
  local view = call("session.view", { session_id = session_id })
  for _, window in ipairs(view.windows) do
    if window.window_id == view.active_window_id then
      for _, layer in ipairs(window.layers) do
        for _, block in ipairs(layer.blocks) do
          call("session.own_block", { session_id = session_id, block_ids = { block.block_id } })
          rex.block.call(block.creator_name, "resize",
            { session_id = session_id, block_id = block.block_id, columns = 100, rows = 30 })
        end
      end
      print("showing " .. view.label .. ": " .. window.label:gsub("^%d\239\184\143\226\131\163 ", ""))
      io.stdout:flush()
    end
  end
end

call("client.set_label", { label = "test-app" })
rex.on("client_perform_requested", function(_, ev)
  show(ev.args.session_id, ev.args.window_id)
  call("client.reply", { call_id = ev.call_id, result = true })
end)

for _, session in ipairs(call("session.list").sessions) do
  if session.label == rex.args.show then show(session.session_id) end
end
