local home = os.getenv("HOME")
local recent_sessions_file = home .. "/.cache/rex-recent-sessions"

local function find_session(match)
  local r, err = rex.call("session.list")
  if r == nil then error(err, 0) end
  for _, s in ipairs(r.sessions or {}) do
    if s.label == match or s.session_id == match then return s.session_id end
  end
end

-- Session IDs, most recently used first
local function recent_sessions()
  local ids = {}
  local f = io.open(recent_sessions_file, "r")
  if f == nil then return ids end
  for id in f:lines() do table.insert(ids, id) end
  f:close()
  return ids
end

local function remember_session(session_id)
  local ids = { session_id }
  for _, id in ipairs(recent_sessions()) do
    if id ~= session_id and #ids < 50 then table.insert(ids, id) end
  end
  local f = io.open(recent_sessions_file, "w")
  if f then
    f:write(table.concat(ids, "\n"), "\n")
    f:close()
  end
end

-- When each session was last looked at, so a finished program it already
-- showed doesn't count as needing attention. Rex's own session switching
-- (cmd+1..9, shift+cmd+k) doesn't run this config, so it isn't recorded.
local seen_file = home .. "/.cache/rex-session-seen.json"

local function seen_times()
  local f = io.open(seen_file, "r")
  if f == nil then return {} end
  local seen = rex.json.decode(f:read("*a") or "")
  f:close()
  return type(seen) == "table" and seen or {}
end

local function mark_seen(ids)
  local seen = seen_times()
  for _, id in pairs(ids) do seen[id] = os.time() end
  local f = io.open(seen_file, "w")
  if f then
    f:write(rex.json.encode(seen))
    f:close()
  end
  return seen
end

-- program_status timestamps are in local time, like os.time
local function parse_time(s)
  local y, mo, d, h, mi, sec = (s or ""):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
  if y == nil then return 0 end
  return os.time{ year = y, month = mo, day = d, hour = h, min = mi, sec = sec }
end

local alerting = { blocked = true, done = true, error = true }

-- A program in the session started waiting on the user, finished or failed
-- since the session was last seen
local function needs_attention(session_id, seen_at)
  rex.call("session.attach", { session_id = session_id })
  local list = rex.call("session.list_blocks", { session_id = session_id })
  for _, b in ipairs(list and list.blocks or {}) do
    local st = rex.call("block.method", { session_id = session_id, block_id = b.block_id, method = "program_status" })
    for _, rec in ipairs(st and st.records or {}) do
      if alerting[rec.state] and parse_time(rec.updated_at) > seen_at then return true end
    end
  end
  return false
end

local function switch_session(ctx, session_id, window_id)
  if session_id == ctx.session_id then return end
  if ctx.session_id then remember_session(ctx.session_id) end
  remember_session(session_id)
  mark_seen({ ctx.session_id, session_id })
  rex.client.queue("session.select", { session_id = session_id, window_id = window_id })
end

local function shell_tab(label, cwd, input)
  return {
    window_label = label,
    layout = rex.layout.block{
      flavor  = "com.superlogical.terminal.shell",
      options = { cwd = cwd, initial_input = input },
    },
  }
end

local function last_session(ctx)
  for _, id in ipairs(recent_sessions()) do
    if id ~= ctx.session_id and find_session(id) then return switch_session(ctx, id) end
  end
end

rex.action{
  name  = "last_session",
  title = "Go to Last Session",
  run   = function(ctx, args) last_session(ctx) end,
}

-- Lua 5.1 has no sub-second clock
local function now()
  local r = rex.exec({ "/usr/bin/perl", "-MTime::HiRes=time", "-e", "print time" })
  return r and tonumber(r.stdout) or 0
end

-- Rex's own tab and session history actions refuse to run in this build,
-- and config files get no events, so tab-history.lua records each session's
-- previous tab. Replace the copy the last load started.
local rex_bin = home .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
local history_script = home .. "/.config/rex/tab-history.lua"
local history_pid_file = home .. "/.cache/rex-tab-history.pid"
local last_tabs_file = home .. "/.cache/rex-last-tabs.json"

local pid_f = io.open(history_pid_file, "r")
if pid_f then
  local pid = pid_f:read("*l") or ""
  pid_f:close()
  local ps = rex.exec({ "/bin/ps", "-p", pid, "-o", "command=" })
  if ps and ps.stdout:find(history_script, 1, true) then rex.exec({ "/bin/kill", pid }) end
end
local history = rex.exec.start({ rex_bin, "do", "--all", history_script },
  { detach = true, stdout = false, stderr = false })
pid_f = history and io.open(history_pid_file, "w")
if pid_f then
  pid_f:write(history.pid)
  pid_f:close()
end

local function last_tab(session_id)
  local f = io.open(last_tabs_file, "r")
  if f == nil then return end
  local tabs = rex.json.decode(f:read("*a") or "")
  f:close()
  return tabs and tabs[session_id]
end

local last_press = { t = 0 }

local function has_window(view, window_id)
  for _, w in ipairs(view.windows or {}) do
    if w.window_id == window_id then return true end
  end
end

rex.action{
  name  = "last_tab_or_session",
  title = "Go to Last Tab (Twice: Last Session)",
  run   = function(ctx, args)
    local t = now()
    local s = ctx.session_id
    if last_press.session == s and t - last_press.t < 0.4 then
      rex.client.queue("session.select", { session_id = s, window_id = last_press.window })
      last_press = { t = 0 }
      return last_session(ctx)
    end

    if last_press.session ~= nil and last_press.session ~= s then
      remember_session(last_press.session)
      remember_session(s)
      mark_seen({ last_press.session, s })
    end

    local view = rex.call("session.view", { session_id = s })
    if view == nil then return end
    local current, target = view.active_window_id, last_tab(s)
    last_press = { t = t, session = s, window = current }
    if target ~= nil and target ~= current and has_window(view, target) then
      rex.client.queue("session.select", { session_id = s, window_id = target })
    else
      rex.client.queue("client.tab.previous")
    end
  end,
}

rex.action{
  name  = "repo_session",
  title = "Open Repo Session…",
  args  = { repo = "string?" },
  run   = function(ctx, args)
    local repos = home .. "/Repos"
    local choice = args.repo
    if choice == nil then
      local r, err = rex.exec({ "/opt/homebrew/bin/fd", "--type", "d", "--max-depth", "1", ".", repos })
      if r == nil then error(err, 0) end
      if not r.ok then error(r.stderr, 0) end

      local items = {}
      for path in r.stdout:gmatch("[^\n]+") do
        local name = path:gsub("/+$", ""):match("[^/]+$")
        table.insert(items, { id = name, icon = "folder" })
      end
      table.sort(items, function(a, b) return a.id < b.id end)

      choice = rex.ui.pick{ title = "Open repo", placeholder = "Filter repos", items = items, allow_other = true }
      if choice == nil then return end
    end

    local name = type(choice) == "table" and choice.text or choice
    if name == "" then return end

    local session_id, window_id = find_session(name), nil
    if session_id == nil then
      local windows = { shell_tab("Shell", repos) }
      if type(choice) == "string" then
        local cwd = repos .. "/" .. name
        windows = {
          shell_tab("Code", cwd, "nvim\r"),
          shell_tab("Shell", cwd),
          shell_tab("Claude", cwd, "claude --dangerously-skip-permissions\r"),
        }
      end
      local created, cerr = rex.call("session.create", { label = name, initial_windows = windows })
      if created == nil then error(cerr, 0) end
      session_id, window_id = created.session_id, created.initial_windows[1].window_id
    end
    switch_session(ctx, session_id, window_id)
  end,
}

rex.action{
  name  = "pick_session",
  title = "Pick Open Session…",
  run   = function(ctx, args)
    local r, err = rex.call("session.list")
    if r == nil then error(err, 0) end
    -- Sessions needing attention first, then most recently used, then
    -- never-used sessions, then this one
    local rank = {}
    for i, id in ipairs(recent_sessions()) do rank[id] = i end
    local seen = mark_seen({ ctx.session_id })
    local items = {}
    for i, s in ipairs(r.sessions or {}) do
      local order = rank[s.session_id] or (1000 + i)
      local item = { id = s.session_id, title = s.label, icon = "terminal" }
      if s.session_id == ctx.session_id then
        order = math.huge
      elseif needs_attention(s.session_id, seen[s.session_id] or 0) then
        item.detail = "●"
        order = order - 10000
      end
      item.order = order
      table.insert(items, item)
    end
    table.sort(items, function(a, b) return a.order < b.order end)
    for _, item in ipairs(items) do item.order = nil end
    local session_id = rex.ui.pick{ title = "Switch session", placeholder = "Filter sessions", items = items }
    if session_id == nil then return end
    switch_session(ctx, session_id)
  end,
}

rex.action{
  name  = "lazygit_popup",
  title = "Lazygit Popup",
  run   = function(ctx, args)
    local p = rex.block.call("com.superlogical.terminal", "process", { block_id = ctx.block_id })
    local _, err = rex.session.new_layer{
      bounds = { 0.1, 0.1, 0.8, 0.8 },
      focus  = true,
      layout = rex.layout.block{
        flavor  = "com.superlogical.terminal.shell",
        options = { cwd = p and p.foreground and p.foreground.cwd, command = { "lazygit" } },
      },
    }
    if err ~= nil then error(err, 0) end
  end,
}

-- prefix cmd+a
rex.bind("cmd+a>shift+\\", "pane.split", { direction = "right" })
rex.bind("cmd+a>-", "pane.split", { direction = "down" })
rex.bind("cmd+a>shift+-", "pane.split", { direction = "down" })
rex.bind("cmd+a>c", "client.tab.new")
rex.bind("cmd+a>shift+k", "session.close")
rex.bind("cmd+a>n", "repo_session")
rex.bind("cmd+a>s", "pick_session")
rex.bind("cmd+a>shift+l", "last_session")

rex.bind("cmd+t", "client.tab.new")
rex.bind("cmd+p", "pick_session")
rex.bind("cmd+n", "repo_session")
rex.bind("cmd+g", "lazygit_popup")

-- Ghostty (~/.config/ghostty/config): cmd+key sends a control key
rex.bind("cmd+b", "pane.send_key", { key = "ctrl+b" })
rex.bind("cmd+c", "pane.send_key", { key = "ctrl+c" })
rex.bind("cmd+d", "pane.send_key", { key = "ctrl+d" })
rex.bind("cmd+e", "pane.send_key", { key = "ctrl+e" })
rex.bind("cmd+f", "pane.send_key", { key = "ctrl+f" })
rex.bind("cmd+i", "pane.send_key", { key = "tab" })
rex.bind("cmd+j", "pane.send_key", { key = "ctrl+j" })
rex.bind("cmd+o", "pane.send_key", { key = "ctrl+o" })
rex.bind("cmd+r", "pane.send_key", { key = "ctrl+r" })
rex.bind("cmd+s", "pane.send_key", { key = "ctrl+s" })
rex.bind("cmd+u", "pane.send_key", { key = "ctrl+u" })
rex.bind("cmd+w", "pane.send_key", { key = "ctrl+w" })
rex.bind("cmd+x", "pane.send_key", { key = "ctrl+x" })
rex.bind("cmd+y", "pane.send_key", { key = "ctrl+y" })
rex.bind("cmd+z", "pane.send_key", { key = "ctrl+z" })
rex.bind("cmd+left", "pane.send_key", { key = "home" })

-- Karabiner turns ctrl+arrow into cmd+alt+arrow for browser tabs; turn it back
rex.bind("cmd+alt+left", "pane.send_key", { key = "ctrl+left" })
rex.bind("cmd+alt+right", "pane.send_key", { key = "ctrl+right" })

-- cmd+k clears the terminal; the session picker moves to shift+cmd+k
rex.bind("cmd+k", "com.superlogical.terminal.clear")
rex.bind("shift+cmd+k", "session.switch")

-- cmd+l goes to the last tab; cmd+l twice quickly goes to the last session
rex.bind("cmd+l", "last_tab_or_session")
