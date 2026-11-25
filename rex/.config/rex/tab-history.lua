-- Started by init.lua with `rex do --all`. Records each session's previous tab
-- in ~/.cache/rex-last-tabs.json for the last_tab_or_session action. A tab left
-- within half a second (such as cmd+l double-tapped) doesn't count as visited.
local path = os.getenv("HOME") .. "/.cache/rex-last-tabs.json"
local history = {}

local function now()
  local r = rex.exec({ "/usr/bin/perl", "-MTime::HiRes=time", "-e", "print time" })
  return r and tonumber(r.stdout) or 0
end

local function copy(list)
  local c = {}
  for i, v in ipairs(list) do c[i] = v end
  return c
end

local function remove(list, w)
  for i = #list, 1, -1 do
    if list[i] == w then table.remove(list, i) end
  end
end

local function save()
  local last = {}
  for s, h in pairs(history) do last[s] = h.windows[2] end
  local f = io.open(path, "w")
  if f then
    f:write(rex.json.encode(last))
    f:close()
  end
end

local sessions = rex.call("session.list")
for _, s in ipairs(sessions and sessions.sessions or {}) do
  local view = rex.call("session.view", { session_id = s.session_id })
  if view and view.active_window_id then
    history[s.session_id] = { since = 0, windows = { view.active_window_id } }
  end
end
save()

rex.on("active_window_changed", function(ctx, ev)
  local t = now()
  local h = history[ctx.session_id] or { since = 0, windows = {} }
  history[ctx.session_id] = h
  if h.windows[1] == ev.window_id then return end
  if h.before and t - h.since < 0.5 then h.windows = h.before end
  h.before = copy(h.windows)
  remove(h.windows, ev.window_id)
  table.insert(h.windows, 1, ev.window_id)
  h.since = t
  save()
end)

rex.on("window_closed", function(ctx, ev)
  local h = history[ctx.session_id]
  if h == nil then return end
  remove(h.windows, ev.window_id)
  h.before = nil
  save()
end)

rex.on("session_destroyed", function(ctx, ev)
  history[ev.session_id] = nil
  save()
end)
