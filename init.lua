-- Optional. Adds the action "Go to First Waiting Tab" to Rex. Load it from Rex's
-- own init.lua, on the machine where the Rex app runs:
--
--   require("plugins.rex-tab-queue").setup({ key = "cmd+shift+j" })
--
-- tab-queue.lua keeps the queue, so it has to be running on the server.

local M = {}

-- Asks tab-queue.lua for the tab, which also focuses the pane that waits there.
-- Returns false if no tab is waiting.
local function first_waiting_tab()
  local listed, err = rex.call("client.list")
  if not listed then error("client.list: " .. tostring(err), 0) end
  err = "rex-tab-queue isn't running on this server"
  for _, client in ipairs(listed.clients or {}) do
    if client.info and client.info.label == "rex-tab-queue" then
      local answer
      answer, err = rex.call("client.perform", {
        client_id = client.client_id,
        action = "next",
        timeout_ms = 3000,
      })
      if answer then return answer.result end
    end
  end
  error(tostring(err), 0)
end

-- key is optional, because the command palette lists the action too.
function M.setup(opts)
  rex.action({
    name = "tab_queue_next",
    title = "Go to First Waiting Tab",
    description = "Opens the tab that has waited for you the longest, in any session.",
    keywords = "queue attention agent unread next",
    run = function()
      local tab = first_waiting_tab()
      if not tab then return nil end
      -- The app ignores session.select while it still has the old focus.
      rex.exec({ "sleep", "0.15" })
      rex.client.queue("session.select", {
        session_id = tab.session_id,
        window_id = tab.window_id,
      })
      return tab
    end,
  })
  if opts and opts.key then rex.bind(opts.key, "tab_queue_next") end
end

return M
