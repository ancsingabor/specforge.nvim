-- specforge.open: show the project's single SpecForge tab (contracts/
-- tui-plugin.md in specs/014-specforge-as-tui-plugin, with the changes in
-- specs/015-specforge-pane-revinements). Run by bin/open as
-- `nvim --clean --headless -l`. Keeps a lock folder and panes.json (D4).
-- Everything Herdr returns is untrusted: only IDs, paths and labels are used.
-- Review 1 N5: vim.uv and vim.system need Neovim 0.10; say so on older ones.
if vim.fn.has('nvim-0.10') == 0 then
  local bin, msg = os.getenv('HERDR_BIN_PATH') or 'herdr', 'SpecForge needs Neovim 0.10 or newer'
  vim.fn.system({ bin, 'notification', 'show', 'SpecForge', '--body', msg })
  vim.fn.system({ bin, 'plugin', 'pane', 'open', '--plugin', 'specforge', '--entrypoint', 'message', '--env',
    'SPECFORGE_MESSAGE=' .. msg })
  os.exit(0)
end
local uv = vim.uv

local BIN = os.getenv('HERDR_BIN_PATH') or 'herdr'
local STATE_DIR = os.getenv('HERDR_PLUGIN_STATE_DIR')
local LABEL = 'SpecForge'
local LOCK_STALE_S = 10

--- One line per decision, kept by Herdr: `herdr plugin log list --plugin specforge`.
local function log(...)
  io.stdout:write(table.concat(vim.tbl_map(tostring, { ... }), ' ') .. '\n')
end

--- Stop the action with a message (nil: silently).
local function stop(msg)
  error({ stop = true, msg = msg }, 0)
end

--- Run a Herdr command. Returns result or nil, error code. Herdr writes a
--- result to stdout and an error to stderr.
local function herdr(args)
  local cmd = { BIN }
  vim.list_extend(cmd, args)
  local r = vim.system(cmd, { text = true }):wait()
  local out = r.code == 0 and r.stdout or r.stderr
  local ok, obj = pcall(vim.json.decode, out or '')
  if not ok or type(obj) ~= 'table' then
    return nil, 'herdr ' .. args[1] .. ' failed (exit ' .. tostring(r.code) .. ')'
  end
  if type(obj.error) == 'table' then
    return nil, tostring(obj.error.code or 'error')
  end
  if r.code ~= 0 or type(obj.result) ~= 'table' then
    return nil, 'herdr ' .. args[1] .. ' failed (exit ' .. tostring(r.code) .. ')'
  end
  return obj.result
end

--- Show a stop's message: Herdr's notification, which Herdr shows only with
--- [ui.toast] delivery set (015 research R3), then the message popup (R4).
local function show(body)
  local res, code = herdr({ 'notification', 'show', 'SpecForge', '--body', body })
  if res and res.shown == false then
    log('notification not shown:', tostring(res.reason))
  elseif not res then
    log('notification failed:', code)
  end
  local _, pcode = herdr({ 'plugin', 'pane', 'open', '--plugin', 'specforge', '--entrypoint', 'message',
    '--env', 'SPECFORGE_MESSAGE=' .. body })
  log(pcode and ('popup failed: ' .. pcode) or 'popup ok')
end

--- Like herdr(), but stops the action with the error code.
local function must(args)
  local res, code = herdr(args)
  if not res then
    stop('Herdr refused "' .. args[1] .. ' ' .. (args[2] or '') .. '": ' .. code)
  end
  return res
end

local function real(path)
  if type(path) ~= 'string' or path == '' then
    return nil
  end
  return uv.fs_realpath(path)
end

local function git(cwd, ...)
  local cmd = { 'git', '-C', cwd, 'rev-parse', '--path-format=absolute', ... }
  local r = vim.system(cmd, { text = true }):wait()
  if r.code ~= 0 then
    return nil
  end
  return vim.split(vim.trim(r.stdout), '\n', { plain = true })
end

--- Root of the repository whose main checkout holds cwd's common Git dir.
local function root_from_git(cwd)
  local out = git(cwd, '--git-common-dir')
  return out and real(vim.fs.dirname(out[1]))
end

--- Is this workspace the main checkout of root? Uses Herdr's worktree
--- provenance; without it, asks Git in the workspace's first pane's folder.
local function is_main(ws, panes, root)
  local wt = ws.worktree
  if type(wt) == 'table' and type(wt.checkout_path) == 'string' then
    return wt.is_linked_worktree == false and real(wt.checkout_path) == root
  end
  for _, p in ipairs(panes) do
    if p.workspace_id == ws.workspace_id then
      -- Review 1 L3: Git runs only in folders inside the project.
      local cwd = real(p.cwd)
      if not cwd or (cwd ~= root and cwd:sub(1, #root + 1) ~= root .. '/') then
        return false
      end
      local out = git(cwd, '--show-toplevel', '--git-common-dir')
      return out ~= nil and real(out[1]) == root and real(vim.fs.dirname(out[2] or '')) == root
    end
  end
  return false
end

--- SpecForge's registry, read-only (lua/specforge/registry.lua, M.has).
local function registered(root)
  local file = vim.fn.stdpath('state') .. '/specforge/projects/' .. vim.fn.sha256(root) .. '.json'
  local fd = uv.fs_open(file, 'r', 0)
  if not fd then
    return false
  end
  local st = uv.fs_fstat(fd)
  local data = uv.fs_read(fd, st and st.size or 0, 0)
  uv.fs_close(fd)
  local ok, rec = pcall(vim.json.decode, data or '')
  return ok and type(rec) == 'table' and rec.schema_version == 1 and rec.path == root
end

--- The panes this plugin opened: pane_id -> terminal_id, kept in
--- $HERDR_PLUGIN_STATE_DIR/panes.json (dogfooding finding D4). Herdr forgets
--- a pane's plugin ownership after an unlink and relink, or a reinstall, but
--- the live pane keeps its terminal_id. A pane restored after a restart gets
--- a new one. So only a recorded pane whose terminal_id changed is a leftover.
local PANES_FILE = (STATE_DIR or '') .. '/panes.json'

local function read_panes()
  local fd = uv.fs_open(PANES_FILE, 'r', 0)
  if not fd then
    return {}
  end
  local st = uv.fs_fstat(fd)
  local data = uv.fs_read(fd, st and st.size or 0, 0)
  uv.fs_close(fd)
  local ok, t = pcall(vim.json.decode, data or '')
  return ok and type(t) == 'table' and t or {}
end

--- Keep the records of panes still in the snapshot, plus `add`.
local function write_panes(known, panes, add)
  local out = {}
  for _, p in ipairs(panes) do
    if type(known[p.pane_id]) == 'string' then
      out[p.pane_id] = known[p.pane_id]
    end
  end
  for k, v in pairs(add or {}) do
    out[k] = v
  end
  local tmp = PANES_FILE .. '.tmp'
  local fd = uv.fs_open(tmp, 'w', tonumber('600', 8))
  if fd then
    uv.fs_write(fd, vim.json.encode(vim.tbl_isempty(out) and vim.empty_dict() or out), 0)
    uv.fs_close(fd)
    uv.fs_rename(tmp, PANES_FILE)
  end
end

--- The project root (015 contracts/tui-plugin.md, step 3): the first of
--- four folders that gives one. The workspace's come first, so a workspace
--- in Git decides as in 014 (FR-002). The pane's foreground folder follows
--- `cd` where the recorded one can be a stale OSC 7 report (research R2).
--- Returns root, source, folder; or nil, tried ({ source, folder, reason }).
local function find_root(ctx, workspaces, panes)
  local wt = type(ctx.worktree) == 'table' and ctx.worktree or nil
  for _, w in ipairs(workspaces) do
    if not wt and type(w) == 'table' and w.workspace_id == ctx.workspace_id and type(w.worktree) == 'table' then
      wt = w.worktree
    end
  end
  if wt and type(wt.repo_root) == 'string' then
    local root = real(wt.repo_root)
    if not root then
      stop('The main checkout ' .. wt.repo_root .. ' is missing')
    end
    -- Review 1 L1: an unregistered repository's tab starts in the
    -- workspace's folder, as in 014.
    return root, 'workspace', real(ctx.workspace_cwd) or root
  end
  local fg
  for _, p in ipairs(panes) do
    if type(p) == 'table' and type(ctx.focused_pane_id) == 'string' and p.pane_id == ctx.focused_pane_id then
      fg = p.foreground_cwd
    end
  end
  local candidates = {
    { 'workspace', ctx.workspace_cwd },
    { 'pane', fg },
    { 'pane', ctx.focused_pane_cwd },
  }
  local tried, seen = {}, {}
  for _, c in ipairs(candidates) do
    local source, raw = c[1], c[2]
    local folder = real(raw)
    if not folder then
      -- A field Herdr did not give is logged as '-'.
      tried[#tried + 1] = { source, type(raw) == 'string' and raw ~= '' and raw or '-', 'missing' }
    elseif not seen[folder] then
      seen[folder] = true
      local root = root_from_git(folder)
      if root then
        return root, source, folder
      end
      tried[#tried + 1] = { source, folder, 'not in Git' }
    end
  end
  return nil, tried
end

local function snapshot()
  local res = must({ 'api', 'snapshot' })
  local s = type(res.snapshot) == 'table' and res.snapshot or res
  return s.workspaces or {}, s.panes or {}, s.tabs or {}
end

local function run()
  local ok, ctx = pcall(vim.json.decode, os.getenv('HERDR_PLUGIN_CONTEXT_JSON') or '')
  if not ok or type(ctx) ~= 'table' then
    ctx = {}
  end
  local focused_ws = ctx.workspace_id
  if type(focused_ws) ~= 'string' then
    stop('Open SpecForge from a Herdr workspace')
  end
  local workspaces, panes, tabs = snapshot()

  local root, source, folder = find_root(ctx, workspaces, panes)
  if not root then
    local parts = {}
    for _, t in ipairs(source) do
      -- Review 1 N3: folders come from Herdr; no control characters in the log.
      parts[#parts + 1] = t[1] .. ' ' .. t[2]:gsub('%c', '?') .. ' (' .. t[3] .. ')'
    end
    log('no root: ' .. (#parts > 0 and table.concat(parts, ', ') or '-'))
    stop('Open SpecForge from a folder inside a Git repository')
  end

  -- The target workspace: the main checkout's for a registered project,
  -- the focused one otherwise (FR-009, Constitution V). An unregistered
  -- repository's tab starts in the folder that gave the root (015 FR-004).
  local target, cwd = focused_ws, folder
  -- The workspace the TUI shows: workspace create --focus switches it.
  local current_ws = focused_ws
  local is_registered = registered(root)
  log('focused', focused_ws, 'root', root, 'source', source, 'registered', is_registered)
  local known = read_panes()
  if is_registered then
    target, cwd = nil, root
    for _, w in ipairs(workspaces) do
      if type(w.worktree) == 'table' and is_main(w, panes, root) then
        target = w.workspace_id
        break
      end
    end
    for _, w in ipairs(workspaces) do
      if not target and type(w.worktree) ~= 'table' and is_main(w, panes, root) then
        target = w.workspace_id
      end
    end
    -- 015 dogfooding D2: when no workspace's first pane is in root any more,
    -- the workspace that holds our live SpecForge pane for root is the
    -- project's. Live and ours: recorded with the same terminal_id. Last,
    -- so a tab opened before the project was registered (FR-004) does not
    -- win over the project's own workspace (Review 1 B1).
    if not target then
      local no_record = {}
      for _, w in ipairs(workspaces) do
        if type(w.worktree) ~= 'table' then
          no_record[w.workspace_id] = true
        end
      end
      for _, p in ipairs(panes) do
        if p.label == LABEL and no_record[p.workspace_id] and type(known[p.pane_id]) == 'string'
          and known[p.pane_id] == p.terminal_id and real(p.cwd) == root then
          target = p.workspace_id
          log('main workspace from our pane', p.pane_id)
          break
        end
      end
    end
    if not target then
      local res = must({ 'workspace', 'create', '--cwd', root, '--label', vim.fs.basename(root), '--focus' })
      target = type(res.workspace) == 'table' and res.workspace.workspace_id
      if type(target) ~= 'string' then
        stop('Herdr created no workspace for ' .. root)
      end
      current_ws = target
      workspaces, panes, tabs = snapshot()
    end
  end

  log('target', target)
  local function show_tab(p)
    -- The TUI's view does not follow plugin pane focus (D1), and focusing
    -- the workspace already focused moved the view away (D2).
    if target ~= current_ws then
      must({ 'workspace', 'focus', target })
    end
    must({ 'tab', 'focus', p.tab_id })
  end
  -- Focus the project's SpecForge pane, closing leftovers of a restart (R3, R12).
  local tab_by_id = {}
  for _, t in ipairs(tabs) do
    tab_by_id[t.tab_id] = t
  end
  for _, p in ipairs(panes) do
    if p.workspace_id == target and p.label == LABEL and p.pane_id == ctx.focused_pane_id then
      log('already shown', p.pane_id)
      return
    end
  end
  for _, p in ipairs(panes) do
    if p.workspace_id == target and p.label == LABEL then
      local res, code = herdr({ 'plugin', 'pane', 'focus', p.pane_id })
      local pp = res and res.plugin_pane
      log('focus', p.pane_id, code or (type(pp) == 'table' and (tostring(pp.plugin_id) .. '/' .. tostring(pp.entrypoint)))
        or 'no plugin_pane')
      local mine = type(pp) == 'table' and pp.plugin_id == 'specforge' and pp.entrypoint == 'dashboard'
      local recorded = known[p.pane_id]
      if mine or (code == 'plugin_pane_not_found' and recorded and recorded == p.terminal_id) then
        if not mine then
          log('live, ownership forgotten by Herdr', p.pane_id)
        end
        write_panes(known, panes, { [p.pane_id] = p.terminal_id })
        show_tab(p)
        return
      end
      local tab = tab_by_id[p.tab_id]
      if code == 'plugin_pane_not_found' and recorded and recorded ~= p.terminal_id
        and tab and tab.label == LABEL and tab.pane_count == 1 then
        log('close leftover', p.tab_id)
        must({ 'tab', 'close', p.tab_id })
      elseif code then
        log('left alone (not known as ours)', p.pane_id)
      end
    end
  end

  -- Otherwise a new tab (R2).
  local res = must({ 'plugin', 'pane', 'open', '--plugin', 'specforge', '--entrypoint', 'dashboard',
    '--placement', 'tab', '--workspace', target, '--cwd', cwd, '--focus' })
  local pane = type(res.plugin_pane) == 'table' and res.plugin_pane.pane
  log('opened', type(pane) == 'table' and pane.pane_id)
  if type(pane) == 'table' and type(pane.pane_id) == 'string' and type(pane.terminal_id) == 'string' then
    write_panes(known, panes, { [pane.pane_id] = pane.terminal_id })
  end
  if type(pane) == 'table' and type(pane.tab_id) == 'string' then
    must({ 'tab', 'rename', pane.tab_id, LABEL })
    -- 015 dogfooding D1: the --focus above does not move the TUI's view
    -- either, so a new tab is shown like an existing one.
    show_tab(pane)
  end
end

-- The lock against double presses (R3).
if not STATE_DIR or STATE_DIR == '' then
  show('SpecForge: HERDR_PLUGIN_STATE_DIR is not set')
  os.exit(0)
end
vim.fn.mkdir(STATE_DIR, 'p')
local lock = STATE_DIR .. '/open.lock'
local function take_lock()
  if uv.fs_mkdir(lock, tonumber('700', 8)) then
    return true
  end
  local st = uv.fs_stat(lock)
  if st and os.time() - st.mtime.sec < LOCK_STALE_S then
    return false
  end
  uv.fs_rmdir(lock)
  return uv.fs_mkdir(lock, tonumber('700', 8)) and true or false
end
if not take_lock() then
  log('busy: another press is running')
  os.exit(0)
end
local okr, err = pcall(run)
uv.fs_rmdir(lock)
if not okr then
  log('stopped:', type(err) == 'table' and err.msg or err)
  if type(err) == 'table' and err.stop then
    if err.msg then
      show(err.msg)
    end
  else
    show('SpecForge: ' .. tostring(err))
  end
end
os.exit(0)
