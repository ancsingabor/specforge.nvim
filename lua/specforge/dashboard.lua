-- Read-only scratch dashboard: rendering, keyboard actions and refresh
-- lifecycle. Observations live in memory for the editor session. While it
-- is open it also observes Herdr (Feature 004): a Herdr status line, agent
-- rows under each feature, a "Feature unknown" group, and the f key that
-- focuses an agent's pane. Agent state lives only while the buffer exists.
local observer = require('specforge.observer')
local registry = require('specforge.registry')
local reader = require('specforge.reader')
local herdr = require('specforge.herdr')
local agents = require('specforge.agents')

local M = {}

local HINTS = '[j/k] move  [Enter] expand/open  [f] focus agent  [a] add  [d] discover  [r] refresh  [x] remove  [v] vocabulary  [q] close'
local MAX_MESSAGES = 40

local S = {
  buf = nil,
  session = 0, -- bumped on open and close; late callbacks compare it
  members = {}, -- canonical path -> true
  order = {}, -- sorted member paths
  registry_errors = {},
  projects = {}, -- path -> { obs, error, refreshing, token }
  expanded = {}, -- row id -> true
  item_errors = {}, -- row id -> message (open failures)
  messages = {},
  rows = {}, -- line number -> row
  refreshes = 0, -- completed refresh requests (diagnostics/tests)
  herdr = nil, -- last herdr on_change state
  agents = nil, -- last agents.build result
  seen = {}, -- pane_id -> last agent view (ended tracking)
  build_token = 0,
  stale = true, -- agent rows not yet rebuilt from a snapshot confirmed while live
}
M._state = S

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function fmt_time(t)
  return t and os.date('%Y-%m-%d %H:%M:%S', t) or 'never'
end

local function name_of(path)
  return vim.fs.basename(path)
end

local function message(text)
  table.insert(S.messages, 1, os.date('%H:%M:%S ') .. text)
  while #S.messages > MAX_MESSAGES do
    table.remove(S.messages)
  end
end
M._message = message

local function project(path)
  local p = S.projects[path]
  if not p then
    p = { token = 0 }
    S.projects[path] = p
  end
  return p
end

local function set_members(entries)
  S.members, S.order = {}, {}
  for _, e in ipairs(entries) do
    S.members[e.path] = true
    S.order[#S.order + 1] = e.path
  end
end

local function add_member(path)
  if not S.members[path] then
    S.members[path] = true
    S.order[#S.order + 1] = path
    table.sort(S.order)
  end
end

local function drop_member(path)
  S.members[path] = nil
  for i, p in ipairs(S.order) do
    if p == path then
      table.remove(S.order, i)
      break
    end
  end
  S.projects[path] = nil
  for id in pairs(S.expanded) do
    local rest = id:sub(3)
    if rest == path or rest:sub(1, #path + 1) == path .. '\0' then
      S.expanded[id] = nil
    end
  end
end

local function is_open()
  return S.buf ~= nil and vim.api.nvim_buf_is_valid(S.buf)
end

local function expand_input(input)
  local p = vim.trim(input)
  if p == '~' or p:sub(1, 2) == '~/' then
    p = (vim.uv.os_homedir() or '') .. p:sub(2)
  end
  if p:sub(1, 1) ~= '/' then
    p = observer.join(vim.uv.cwd(), p)
  end
  return p
end
M._expand_input = expand_input

---------------------------------------------------------------------------
-- Rendering
---------------------------------------------------------------------------

local function state_text(art)
  local s = art.state
  local text = ({
    present = 'present',
    available = 'available',
    missing = 'missing',
    empty = 'empty (incomplete)',
    unreadable = 'unreadable',
    unsafe = 'unsafe — not opened',
  })[s] or tostring(s)
  if art.reason and s ~= 'present' and s ~= 'available' then
    text = text .. ' (' .. art.reason .. ')'
  end
  return text
end

local function project_status(p)
  if p.refreshing and not p.obs and not p.error then
    return 'refreshing…'
  end
  local parts = {}
  if p.obs then
    parts[#parts + 1] = 'observed ' .. fmt_time(p.obs.time)
  end
  if p.error then
    parts[#parts + 1] = (p.obs and 'OUTDATED — ' or 'UNAVAILABLE — ') .. p.error
  end
  if p.refreshing then
    parts[#parts + 1] = 'refreshing…'
  end
  return table.concat(parts, ' · ')
end

local function herdr_line()
  local h = S.herdr
  if not h or h.status == 'connecting' then
    return 'Herdr: connecting…'
  end
  local v = agents.sanitize(h.version or '?')
  if h.status == 'live' then
    local a = S.agents
    local line = string.format('Herdr %s · live · %d agent%s', v, a and a.total or 0, (a and a.total == 1) and '' or 's')
    if a and a.outside > 0 then
      line = line .. string.format(' · %d outside registered projects', a.outside)
    end
    return line
  elseif h.status == 'uncertain' then
    return string.format('Herdr %s · UNCERTAIN — %s', v, agents.sanitize(h.reason))
  end
  return string.format('Herdr: %s — %s', h.status, agents.sanitize(h.reason))
end

--- Agents placed under one feature, or nil when Herdr is not observed.
local function feature_agents(path, fid)
  local a = S.agents
  local t = a and a.by_feature[path]
  return t and t[fid] or {}
end

--- True while agent rows may show state Herdr has not confirmed: the
--- connection was not live, or is live again but the views are still
--- built from a snapshot read before that (FR-005).
local function rows_uncertain()
  local h = S.herdr
  return h and (h.status == 'uncertain' or (h.status == 'live' and S.stale))
end

local function uncertain_reason()
  if S.herdr.status == 'uncertain' then
    return agents.sanitize(S.herdr.reason)
  end
  return 're-reading after reconnecting'
end

local function agent_summary(path, fid)
  local h = S.herdr
  if not h or h.status == 'connecting' then
    return 'connecting…'
  elseif h.status == 'unavailable' then
    return 'Herdr unavailable'
  elseif h.status == 'incompatible' then
    return 'Herdr incompatible'
  elseif rows_uncertain() then
    return 'uncertain'
  end
  local list = feature_agents(path, fid)
  if #list == 0 then
    return 'none'
  end
  local counts = {}
  for _, v in ipairs(list) do
    counts[v.state] = (counts[v.state] or 0) + 1
  end
  local parts = {}
  for _, st in ipairs(agents.STATES) do
    if counts[st] then
      parts[#parts + 1] = counts[st] .. ' ' .. st
    end
  end
  return table.concat(parts, ', ')
end

local function agent_text(v, tail)
  local text = string.format('Agent %s (pane %s)  %s', agents.sanitize(v.name), agents.sanitize(v.pane_id), v.state)
  if v.status_text then
    text = text .. '  "' .. agents.sanitize(v.status_text) .. '" (agent-reported)'
  end
  if rows_uncertain() then
    text = text .. '  UNCERTAIN — ' .. uncertain_reason()
  end
  return text .. tail
end

local function agent_row(v)
  return { kind = 'agent', id = 'g:' .. v.pane_id, pane_id = v.pane_id }
end

local function herdr_observed()
  local h = S.herdr
  return h and (h.status == 'live' or h.status == 'uncertain')
end

local function build()
  local lines, rows = {}, {}
  local function add(text, row)
    lines[#lines + 1] = text
    if row then
      rows[#lines] = row
    end
  end
  add('SpecForge — Spec Kit projects (read-only)')
  add(HINTS)
  add(herdr_line())
  add('')
  if #S.order == 0 then
    add('No projects registered. Press a to add a checkout, or d to discover projects under a folder you approve.')
  end
  for _, path in ipairs(S.order) do
    local p = project(path)
    local pid = 'p:' .. path
    local open = S.expanded[pid]
    add(string.format('%s %s  %s  %s', open and '▾' or '▸', name_of(path), path, project_status(p)),
      { kind = 'project', id = pid, path = path })
    if open then
      local obs = p.obs
      if not obs then
        add('    ' .. (p.error and ('No observation available: ' .. p.error) or 'Not observed yet.'))
      else
        local c = obs.constitution
        local cid = 'c:' .. path
        add(string.format('    Constitution (project)  %s  %s%s', c.rel, state_text(c),
          S.item_errors[cid] and ('  ERROR: ' .. S.item_errors[cid]) or ''),
          { kind = 'artifact', id = cid, path = path, art = c })
        if obs.features_error then
          add('    Features: ' .. (obs.features_retained and 'OUTDATED — ' or 'unavailable — ') .. obs.features_error)
        end
        if #obs.features == 0 and not obs.features_error then
          add('    No features: no feature folders under specs/.')
        end
        for _, f in ipairs(obs.features) do
          local fid = 'f:' .. path .. '\0' .. f.id
          local fopen = S.expanded[fid]
          local head = string.format('    %s %s  ', fopen and '▾' or '▸', f.id)
          local status
          if f.ok then
            status = string.format('%s — %s · observed %s', f.phase,
              f.phase_known and 'evidence complete' or f.reason, fmt_time(f.time))
            if #f.missing > 0 then
              status = status .. ' · missing: ' .. table.concat(f.missing, ', ')
            end
          else
            status = 'UNAVAILABLE — ' .. f.error
          end
          if f.outdated then
            status = status .. ' · OUTDATED — ' .. f.outdated
          end
          add(head .. status .. ' · agents: ' .. agent_summary(path, f.id), { kind = 'feature', id = fid, path = path })
          if fopen then
            if #f.artifacts == 0 then
              add('        No artifacts could be listed.')
            end
            for _, art in ipairs(f.artifacts) do
              local aid = 'a:' .. path .. '\0' .. art.rel
              add(string.format('        %-28s %s%s', art.label .. (art.phase and ' (' .. art.rel:match('[^/]+$') .. ')' or ''),
                state_text(art), S.item_errors[aid] and ('  ERROR: ' .. S.item_errors[aid]) or ''),
                { kind = 'artifact', id = aid, path = path, art = art })
            end
            if not herdr_observed() then
              add('        Agents: not observed (' .. herdr_line() .. ')')
            else
              local list = feature_agents(path, f.id)
              if #list == 0 then
                add('        No agent is working on this feature.')
              end
              for _, v in ipairs(list) do
                add('        ' .. agent_text(v, '  [' .. v.source .. ']'), agent_row(v))
              end
            end
          end
        end
      end
      local unknown = herdr_observed() and S.agents and S.agents.unknown[path]
      if unknown and #unknown > 0 then
        add('    Feature unknown')
        for _, v in ipairs(unknown) do
          add('        ' .. agent_text(v, '  — ' .. agents.sanitize(v.reason)), agent_row(v))
        end
      end
    end
  end
  if #S.registry_errors > 0 then
    add('')
    add('Registry problems:')
    for _, e in ipairs(S.registry_errors) do
      add('  ' .. e.file .. ': ' .. e.error)
    end
  end
  if #S.messages > 0 then
    add('')
    add('Messages:')
    for _, m in ipairs(S.messages) do
      add('  ' .. m)
    end
  end
  return lines, rows
end

local function current_row()
  if not is_open() then
    return nil
  end
  local win = vim.fn.bufwinid(S.buf)
  if win == -1 then
    return nil
  end
  return S.rows[vim.api.nvim_win_get_cursor(win)[1]]
end

local function render()
  if not is_open() then
    return
  end
  local keep = current_row()
  local lines, rows = build()
  vim.bo[S.buf].modifiable = true
  vim.api.nvim_buf_set_lines(S.buf, 0, -1, false, lines)
  vim.bo[S.buf].modifiable = false
  vim.bo[S.buf].modified = false
  S.rows = rows
  local win = vim.fn.bufwinid(S.buf)
  if win ~= -1 then
    local target
    for lnum, row in pairs(rows) do
      if keep and row.id == keep.id then
        target = lnum
      end
    end
    if not target then
      local first
      for lnum in pairs(rows) do
        if not first or lnum < first then
          first = lnum
        end
      end
      local cur = math.min(vim.api.nvim_win_get_cursor(win)[1], #lines)
      for lnum = cur, 1, -1 do
        if rows[lnum] then
          target = lnum
          break
        end
      end
      target = target or first or cur
    end
    vim.api.nvim_win_set_cursor(win, { target, 0 })
  end
end
M._render = render

---------------------------------------------------------------------------
-- Herdr observation (Feature 004)
---------------------------------------------------------------------------

--- Place the agents of the last confirmed snapshot. No Herdr request.
local function rebuild_agents()
  local h = S.herdr
  if not is_open() or not h or not h.snapshot then
    return
  end
  S.build_token = S.build_token + 1
  local token, session = S.build_token, S.session
  local observations = {}
  for _, path in ipairs(S.order) do
    observations[path] = S.projects[path] and S.projects[path].obs or nil
  end
  agents.build(h.snapshot, vim.list_slice(S.order), observations, vim.env.HERDR_PANE_ID, S.seen, function(result)
    if S.session ~= session or S.build_token ~= token or not is_open() then
      return
    end
    S.agents, S.seen = result, result.seen
    if S.herdr and S.herdr.status == 'live' and S.herdr.snapshot == h.snapshot then
      S.stale = false
    end
    render()
  end)
end
M._rebuild_agents = rebuild_agents

local function on_herdr_change(session)
  return function(state)
    if S.session ~= session or not is_open() then
      return
    end
    S.herdr = state
    if state.status ~= 'live' then
      S.stale = true
    end
    if state.snapshot then
      rebuild_agents()
    else
      S.agents = nil
    end
    render()
  end
end

local function stop_herdr()
  herdr.stop()
  S.herdr, S.agents, S.seen, S.stale = nil, nil, {}, true
  S.build_token = S.build_token + 1
end

---------------------------------------------------------------------------
-- Refresh lifecycle (T015)
---------------------------------------------------------------------------

--- Merge a successful read with the prior observation, keeping successful
--- prior data for scopes that failed this time (marked outdated).
local function merge(prior, result)
  local prior_features = {}
  if prior then
    for _, f in ipairs(prior.features) do
      if f.ok then
        prior_features[f.id] = f
      end
    end
  end
  if result.features_error and prior then
    for _, f in ipairs(prior.features) do
      local copy = vim.deepcopy(f)
      copy.outdated = result.features_error
      result.features[#result.features + 1] = copy
    end
    result.features_retained = #prior.features > 0
  else
    for i, f in ipairs(result.features) do
      if not f.ok and prior_features[f.id] then
        local copy = vim.deepcopy(prior_features[f.id])
        copy.outdated = f.error
        result.features[i] = copy
      end
    end
  end
  return result
end

local function refresh_one(path, on_done)
  local p = project(path)
  p.token = p.token + 1
  p.refreshing = true
  local token, session = p.token, S.session
  observer.read_project(path, function(result)
    vim.schedule(function()
      local live = S.session == session and S.members[path] and S.projects[path] == p and p.token == token
      if live then
        p.refreshing = false
        if result.ok then
          p.obs = merge(p.obs, result)
          p.error = nil
        else
          p.error = result.error
        end
        render()
        rebuild_agents()
      end
      S.refreshes = S.refreshes + 1
      if on_done then
        on_done(live)
      end
    end)
  end)
end

--- Refresh every registered checkout. Discovery is never part of refresh.
function M.refresh(on_done)
  local pending = #S.order
  if pending == 0 then
    render()
    if on_done then
      on_done()
    end
    return
  end
  for _, path in ipairs(vim.list_slice(S.order)) do
    refresh_one(path, function()
      pending = pending - 1
      if pending == 0 and on_done then
        on_done()
      end
    end)
  end
  render()
end

local function reload_membership()
  local entries, errors = registry.list()
  set_members(entries)
  S.registry_errors = errors
  for path in pairs(S.projects) do
    if not S.members[path] then
      S.projects[path] = nil
    end
  end
end

---------------------------------------------------------------------------
-- Source opening (T012)
---------------------------------------------------------------------------

local function target_window(keep)
  local dash = S.buf and vim.fn.bufwinid(S.buf) or -1
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if win ~= dash and win ~= keep and vim.api.nvim_win_get_config(win).relative == '' and not vim.w[win].specforge_aux then
      return win
    end
  end
  return nil
end

--- Show a literal path read-only without autocommands, modelines or swap.
--- An already loaded buffer with unsaved edits is shown untouched; an
--- unmodified one is brought up to date with the file first.
--- opts: project (canonical) and rel attach the reader to a feature's spec
--- or plan, but only in this read-only view (never over a buffer open for
--- editing); line moves the cursor; from_win is a window to keep (for
--- opening from another view).
function M._show_readonly(path, opts)
  opts = opts or {}
  -- Save and restore *global* values only. vim.o would read the current
  -- (dashboard) buffer's local modeline and write it back as the global.
  local G = { scope = 'global' }
  local saved = {}
  for _, opt in ipairs({ 'eventignore', 'modeline', 'modelines' }) do
    saved[opt] = vim.api.nvim_get_option_value(opt, G)
  end
  vim.api.nvim_set_option_value('eventignore', 'all', G)
  vim.api.nvim_set_option_value('modeline', false, G)
  vim.api.nvim_set_option_value('modelines', 0, G)
  local ok, res = pcall(function()
    local buf = vim.fn.bufadd(path) -- literal name, never parsed as Ex
    if not vim.api.nvim_buf_is_loaded(buf) then
      vim.bo[buf].swapfile = false
      vim.bo[buf].modeline = false
      vim.fn.bufload(buf)
      vim.bo[buf].readonly = true
      vim.bo[buf].modifiable = false
    else
      reader.sync_buffer(buf, path)
    end
    vim.bo[buf].buflisted = true
    local keep = opts.from_win
    local win = target_window(keep)
    if win then
      vim.api.nvim_win_set_buf(win, buf)
    else
      local anchor = keep or (S.buf and vim.fn.bufwinid(S.buf)) or -1
      if anchor == -1 then
        anchor = vim.api.nvim_get_current_win()
      end
      win = vim.api.nvim_open_win(buf, false, { split = 'right', win = anchor })
    end
    vim.api.nvim_set_current_win(win)
    local reader_skipped
    if opts.project and reader.supported(opts.rel) then
      if vim.bo[buf].modifiable then
        reader_skipped = true
        message('Reader keys not added: ' .. path .. ' is open for editing in another buffer.')
      else
        reader.attach(buf, opts.project, opts.rel)
      end
    end
    if opts.line then
      local last = vim.api.nvim_buf_line_count(buf)
      vim.api.nvim_win_set_cursor(win, { math.max(1, math.min(opts.line, last)), 0 })
    end
    return { buf = buf, win = win, reader_skipped = reader_skipped }
  end)
  for opt, val in pairs(saved) do
    vim.api.nvim_set_option_value(opt, val, G)
  end
  if not ok then
    return nil, tostring(res)
  end
  return res
end

local function open_artifact(row, on_done)
  local art = row.art
  if art.state == 'missing' then
    S.item_errors[row.id] = 'cannot open: file is missing'
    render()
    if on_done then
      on_done(false)
    end
    return
  end
  local session = S.session
  observer.validate_source(row.path, art.rel, function(res)
    vim.schedule(function()
      if S.session ~= session then
        return
      end
      local shown, err
      if res.ok then
        shown, err = M._show_readonly(res.path, { project = row.path, rel = art.rel })
      else
        err = res.error
      end
      if shown then
        S.item_errors[row.id] = nil
      else
        S.item_errors[row.id] = err
        message('Open failed: ' .. err)
      end
      render()
      if on_done then
        on_done(shown ~= nil, shown, err)
      end
    end)
  end)
end

--- Revalidate and open project/rel read-only, keeping `from_win`. Used by
--- the vocabulary list. on_done(shown | nil, err, path).
function M.open_source(project, rel, opts, on_done)
  opts = opts or {}
  observer.validate_source(project, rel, function(res)
    vim.schedule(function()
      if not res.ok then
        on_done(nil, res.error)
        return
      end
      local line
      if opts.locate then
        local lok, lines = pcall(vim.fn.readfile, res.path)
        if not lok then
          on_done(nil, 'Cannot read ' .. res.path .. ': ' .. tostring(lines))
          return
        end
        local why
        line, why = opts.locate(lines)
        if not line then
          on_done(nil, why)
          return
        end
      end
      local shown, err = M._show_readonly(res.path, { project = project, rel = rel, line = line, from_win = opts.from_win })
      if shown and opts.locate and vim.bo[shown.buf].modified then
        -- A buffer with unsaved edits differs from the file: place the
        -- cursor by the text actually shown when it is still there.
        local bline = opts.locate(vim.api.nvim_buf_get_lines(shown.buf, 0, -1, false))
        if bline then
          vim.api.nvim_win_set_cursor(shown.win, { bline, 0 })
        end
      end
      on_done(shown, err, res.path)
    end)
  end)
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------

function M.activate(on_done)
  local row = current_row()
  if not row then
    return
  end
  if row.kind == 'project' or row.kind == 'feature' then
    S.expanded[row.id] = not S.expanded[row.id] or nil
    render()
    if on_done then
      on_done()
    end
  elseif row.kind == 'artifact' then
    open_artifact(row, on_done)
  end
end

--- Register one validated checkout and populate its row.
function M.register(input, on_done)
  local path = expand_input(input)
  local session = S.session
  observer.check_project(path, function(res)
    vim.schedule(function()
      if S.session ~= session then
        return
      end
      if not res.ok then
        message('Register failed: ' .. res.error)
        render()
        if on_done then
          on_done(false, res.error)
        end
        return
      end
      local ok, err = registry.add(res.path)
      if not ok then
        message('Register failed for ' .. res.path .. ': ' .. err)
        render()
        if on_done then
          on_done(false, err)
        end
        return
      end
      local was = S.members[res.path]
      add_member(res.path)
      message((was and 'Already registered: ' or 'Registered: ') .. res.path)
      refresh_one(res.path, function()
        if on_done then
          on_done(true, res.path)
        end
      end)
      render()
    end)
  end)
end

--- Discover and register projects under an already approved canonical root.
function M.discover_approved(root, on_done)
  local session = S.session
  message('Discovering under ' .. root .. ' …')
  render()
  observer.discover(root, function(res)
    vim.schedule(function()
      if S.session ~= session then
        return
      end
      local new, failed = {}, 0
      for _, path in ipairs(res.projects) do
        if not S.members[path] then
          local ok, err = registry.add(path)
          if ok then
            add_member(path)
            new[#new + 1] = path
          else
            failed = failed + 1
            message('Register failed for ' .. path .. ': ' .. err)
          end
        end
      end
      for _, e in ipairs(res.errors) do
        message('Discovery error at ' .. e.path .. ': ' .. e.error)
      end
      if #res.skipped > 0 then
        local outside = 0
        for _, e in ipairs(res.skipped) do
          if e.kind == 'escape' then
            outside = outside + 1
          end
        end
        message(string.format('Discovery skipped %d link(s): %d outside the approved folder, %d broken',
          #res.skipped, outside, #res.skipped - outside))
      end
      message(string.format('Discovery of %s: %d project(s), %d new, %d folder(s) traversed, %d error(s), %.0f ms',
        root, #res.projects, #new, res.dirs, #res.errors + failed, res.elapsed_ms))
      local pending = #new
      for _, path in ipairs(new) do
        refresh_one(path, function()
          pending = pending - 1
          if pending == 0 and on_done then
            on_done(res)
          end
        end)
      end
      render()
      if pending == 0 and on_done then
        on_done(res)
      end
    end)
  end)
end

function M.prompt_register()
  vim.ui.input({ prompt = 'Register checkout: ', completion = 'dir' }, function(input)
    if not input or vim.trim(input) == '' then
      message('Registration cancelled.')
      render()
      return
    end
    M.register(input)
  end)
end

function M.prompt_discover()
  vim.ui.input({ prompt = 'Discover projects under: ', completion = 'dir' }, function(input)
    if not input or vim.trim(input) == '' then
      message('Discovery cancelled.')
      render()
      return
    end
    local session = S.session
    observer.resolve_root(expand_input(input), function(res)
      vim.schedule(function()
        if S.session ~= session then
          return
        end
        if not res.ok then
          message('Discovery failed: ' .. res.error)
          render()
          return
        end
        vim.ui.select({ 'Discover here', 'Cancel' }, {
          prompt = 'Approve discovery root ' .. res.path .. ' ?',
        }, function(choice)
          if choice ~= 'Discover here' then
            message('Discovery cancelled.')
            render()
            return
          end
          M.discover_approved(res.path)
        end)
      end)
    end)
  end)
end

function M.remove_selected()
  local row = current_row()
  if not row or not row.path then
    message('Select a project to remove.')
    render()
    return
  end
  local path = row.path
  local ok, err = registry.remove(path)
  if not ok then
    message('Remove failed for ' .. path .. ': ' .. err)
    render()
    return
  end
  drop_member(path)
  message('Removed from registry (files untouched): ' .. path)
  render()
end

--- Focus the agent pane under the cursor in Herdr (FR-010).
function M.focus_selected(on_done)
  local row = current_row()
  if not row or row.kind ~= 'agent' then
    message('Put the cursor on an agent to focus it')
    render()
    if on_done then
      on_done(false)
    end
    return
  end
  local session = S.session
  herdr.focus(row.pane_id, function(err, _, kind)
    if S.session ~= session then
      return
    end
    if err and kind == 'transport' then
      message('Cannot focus agent pane ' .. agents.sanitize(row.pane_id) .. ': ' .. agents.sanitize(err))
      render()
    elseif err then
      message('Agent pane ' .. agents.sanitize(row.pane_id) .. ' is gone')
      herdr.resync()
      render()
    end
    if on_done then
      on_done(err == nil)
    end
  end)
end

local function move(delta)
  local win = vim.fn.bufwinid(S.buf)
  if win == -1 then
    return
  end
  local cur = vim.api.nvim_win_get_cursor(win)[1]
  local count = vim.v.count1
  local lnum = cur
  local last = vim.api.nvim_buf_line_count(S.buf)
  while count > 0 do
    local probe = lnum + delta
    while probe >= 1 and probe <= last and not S.rows[probe] do
      probe = probe + delta
    end
    if probe < 1 or probe > last then
      break
    end
    lnum = probe
    count = count - 1
  end
  vim.api.nvim_win_set_cursor(win, { lnum, 0 })
end
M._move = move

function M.close()
  if is_open() then
    vim.api.nvim_buf_delete(S.buf, { force = true })
  end
end

---------------------------------------------------------------------------
-- Opening (T004)
---------------------------------------------------------------------------

local function create_buffer()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = 'nofile'
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = 'specforge'
  vim.bo[buf].modifiable = false
  pcall(vim.api.nvim_buf_set_name, buf, 'specforge://dashboard')
  local function map(lhs, fn, desc)
    vim.keymap.set('n', lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end
  map('j', function() move(1) end, 'Next row')
  map('k', function() move(-1) end, 'Previous row')
  map('<CR>', function() M.activate() end, 'Expand or open')
  map('f', function() M.focus_selected() end, 'Focus agent pane in Herdr')
  map('a', M.prompt_register, 'Register checkout')
  map('d', M.prompt_discover, 'Discover projects')
  map('r', function() M.refresh() end, 'Refresh registered projects')
  map('x', M.remove_selected, 'Remove project from registry')
  map('v', function() require('specforge.vocabulary').open() end, 'Open vocabulary list')
  map('q', M.close, 'Close dashboard')
  vim.api.nvim_create_autocmd('BufWipeout', {
    buffer = buf,
    once = true,
    callback = function()
      S.session = S.session + 1 -- invalidate in-flight work
      stop_herdr()
      S.buf = nil
      S.rows = {}
      for _, p in pairs(S.projects) do
        p.refreshing = false
      end
    end,
  })
  return buf
end

--- Show the dashboard in the current window without line numbers or a sign
--- column. Window-local values (:setlocal) leave other buffers unaffected.
local function show_in_current_window()
  vim.api.nvim_win_set_buf(0, S.buf)
  for opt, val in pairs({ number = false, relativenumber = false, signcolumn = 'no', foldcolumn = '0', statuscolumn = '' }) do
    vim.api.nvim_set_option_value(opt, val, { scope = 'local', win = 0 })
  end
end

--- Open (or focus) the dashboard. A new opening reloads membership and
--- refreshes every registered project once; focusing does not refresh.
function M.open(on_done)
  if is_open() then
    local win = vim.fn.bufwinid(S.buf)
    if win ~= -1 then
      vim.api.nvim_set_current_win(win)
    else
      show_in_current_window()
    end
    if on_done then
      on_done(false)
    end
    return S.buf
  end
  S.session = S.session + 1
  S.buf = create_buffer()
  show_in_current_window()
  reload_membership()
  S.herdr, S.agents, S.seen, S.stale = nil, nil, {}, true
  herdr.start(on_herdr_change(S.session))
  M.refresh(function()
    if on_done then
      on_done(true)
    end
  end)
  return S.buf
end

--- Reset module state (tests only).
function M._reset()
  M.close()
  stop_herdr()
  S.session = S.session + 1
  S.members, S.order, S.registry_errors = {}, {}, {}
  S.projects, S.expanded, S.item_errors, S.messages, S.rows = {}, {}, {}, {}, {}
  S.refreshes = 0
end

M._current_row = current_row

return M
