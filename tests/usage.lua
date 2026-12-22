-- Headless acceptance runner for Feature 013, SpecForge's internal token
-- counter (specs/013-specforge-internal-token-counter/quickstart.md, V1–V5,
-- V8–V15).
--   nvim --headless --clean -l tests/usage.lua
-- Uses isolated editor state (XDG_STATE_HOME) and only the scripted
-- provider tests/fixtures/fake_provider.sh. The real provider never runs.
-- Exits nonzero on any failed assertion.
local uv = vim.uv

local script = debug.getinfo(1, 'S').source:sub(2)
local ROOT = uv.fs_realpath(vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(script, ':p')))))
local TMP = uv.fs_realpath(vim.fn.tempname():match('^(.*)/[^/]*$')) .. '/specforge-usage-test-' .. uv.os_getpid()
vim.fn.mkdir(TMP, 'p')
TMP = uv.fs_realpath(TMP)
-- Never reach a real Herdr or herdr-core (constitution V).
vim.env.HERDR_SOCKET_PATH = TMP .. '/no-herdr.sock'
vim.env.HERDR_PANE_ID = nil
vim.env.HC_SOCKET, vim.env.HC_SESSION, vim.env.XDG_RUNTIME_DIR = nil, nil, nil
local STATE = TMP .. '/state'
local LOG = TMP .. '/fake.log'
local FAKE = ROOT .. '/tests/fixtures/fake_provider.sh'
vim.env.XDG_STATE_HOME = STATE
vim.env.SPECFORGE_FAKE_LOG = LOG
vim.opt.runtimepath:prepend(ROOT)
vim.cmd('runtime plugin/specforge.lua')
vim.o.swapfile = false
vim.o.shortmess = vim.o.shortmess .. 'A'
vim.o.columns, vim.o.lines = 200, 60

local provider = require('specforge.provider')
local usage = require('specforge.usage')

local function default_config()
  vim.g.specforge = { provider = { 'sh', FAKE }, provider_timeout_ms = 5000 }
end

---------------------------------------------------------------------------
-- Runner
---------------------------------------------------------------------------

local results = { passed = 0, failed = 0, failures = {} }
local function print(s) -- a split window makes the built-in print drop newlines
  io.stdout:write(tostring(s) .. '\n')
end

local function check(cond, msg)
  if not cond then
    error({ assertion = msg or 'assertion failed' }, 2)
  end
end

local function eq(actual, expected, msg)
  if not vim.deep_equal(actual, expected) then
    error({ assertion = string.format('%s\n      expected: %s\n      actual:   %s', msg or 'values differ',
      vim.inspect(expected), vim.inspect(actual)) }, 2)
  end
end

local FAKE_ENV = { 'SPECFORGE_FAKE_MODE', 'SPECFORGE_FAKE_REPLY', 'SPECFORGE_FAKE_BRIEF_MODE',
  'SPECFORGE_FAKE_BRIEF_REPLY', 'SPECFORGE_FAKE_EXPLAIN_MODE', 'SPECFORGE_FAKE_EXPLAIN_REPLY', 'SPECFORGE_FAKE_SLEEP',
  'SPECFORGE_FAKE_USAGE' }

local notifications = {}
vim.notify = function(msg, level)
  notifications[#notifications + 1] = { msg = msg, level = level }
end

local function wipe_usage()
  os.remove(usage.path())
  usage.reset_cache()
end

local function test(name, fn)
  default_config()
  for _, k in ipairs(FAKE_ENV) do
    vim.env[k] = nil
  end
  wipe_usage()
  notifications = {}
  local ok, err = xpcall(fn, function(e)
    if type(e) == 'table' and e.assertion then
      return e.assertion
    end
    return debug.traceback(tostring(e), 2)
  end)
  usage.close_view()
  if ok then
    results.passed = results.passed + 1
    print('PASS  ' .. name)
  else
    results.failed = results.failed + 1
    results.failures[#results.failures + 1] = name
    print('FAIL  ' .. name .. '\n      ' .. tostring(err))
  end
end

local function write(path, content)
  vim.fn.mkdir(vim.fs.dirname(path), 'p')
  local f = assert(io.open(path, 'wb'))
  f:write(content)
  f:close()
end

local function slurp(path)
  local f = io.open(path, 'rb')
  if not f then
    return nil
  end
  local s = f:read('*a')
  f:close()
  return s
end

--- The usage file's lines, decoded.
local function file_records()
  local s = slurp(usage.path())
  local out = {}
  for line in (s or ''):gmatch('[^\n]+') do
    out[#out + 1] = vim.json.decode(line)
  end
  return out
end

local REPLIES = {
  brief = '{"what_it_is":"A file.","decisions":[{"text":"A decision.","refs":["FR-001"]}],"open_items":[],'
    .. '"unbriefable":null}',
  explanation = '{"meaning":"a meaning","equivalent":"eq","undetermined":false}',
  passage = '{"meaning":"a meaning","notes":[],"undetermined":false}',
  judge = '{"waiting":false,"question":null,"rule":null,"reason":"no question","kind":null}',
}

--- The fake provider picks BRIEF when the prompt holds "brief of one".
local function prompt_for(kind, extra)
  return (kind == 'brief' and 'Write a brief of one file. ' or 'Explain. ') .. (extra or '')
end

--- Run one provider request through the fake provider; returns res, err
--- and the records written by it.
local function call(kind, mode, opts)
  opts = opts or {}
  local reply = TMP .. '/reply-' .. kind .. '.json'
  write(reply, opts.reply or REPLIES[kind])
  vim.env.SPECFORGE_FAKE_MODE = mode
  vim.env.SPECFORGE_FAKE_REPLY = reply
  vim.env.SPECFORGE_FAKE_USAGE = opts.usage
  local before = #file_records()
  local done, res, err = false, nil, nil
  local h = provider.run(kind, prompt_for(kind, opts.prompt), function(r, e)
    done, res, err = true, r, e
  end, opts.meta)
  if opts.cancel then
    vim.wait(100)
    h:cancel(opts.cancel ~= true and opts.cancel or nil)
    vim.wait(2000, function()
      return #file_records() > before
    end, 10)
  else
    check(vim.wait(8000, function()
      return done
    end, 10), 'the call ended: ' .. kind .. ' ' .. mode)
  end
  local recs = file_records()
  return res, err, vim.list_slice(recs, before + 1, #recs)
end

local FULL = '{"input_tokens":3120,"output_tokens":412,"cache_read_input_tokens":0,"cache_creation_input_tokens":2048,'
  .. '"iterations":[{"input_tokens":1}],"cache_creation":{"ephemeral_1h_input_tokens":2048}}'

---------------------------------------------------------------------------
-- Phase 2: parsing and the data layer (V9, V13, V14)
---------------------------------------------------------------------------

test('V9: usage_of keeps whole numbers, anything else is unknown, never 0', function()
  local function u(json)
    return provider.usage_of(vim.json.decode(json, { luanil = { object = true, array = true } }))
  end
  eq(u('{"usage":' .. FULL .. '}'), { ['in'] = 3120, out = 412, cr = 0, cw = 2048 }, 'all four counts')
  eq(u('{"usage":{"input_tokens":5,"output_tokens":6}}'), { ['in'] = 5, out = 6 }, 'partial: the rest unknown')
  eq(u('{"usage":{"input_tokens":-1,"output_tokens":"12","cache_read_input_tokens":1.5,'
    .. '"cache_creation_input_tokens":null}}'), {}, '-1, "12", 1.5 and null are unknown')
  eq(u('{"usage":{"input_tokens":1e16}}'), {}, 'above 2^53 is unknown')
  eq(u('{"usage":{"input_tokens":9007199254740992}}'), { ['in'] = 2 ^ 53 }, '2^53 itself is kept')
  eq(u('{"usage":[]}'), {}, 'usage = [] gives unknown')
  eq(u('{"usage":"lots"}'), {}, 'a non-table usage gives unknown')
  eq(u('{"meaning":"x"}'), {}, 'absent usage')
  eq(provider.usage_of(nil), {}, 'no object')
  -- A malformed usage never changes the result (V9, FR-007).
  local res, err = provider.parse('explanation',
    '{"meaning":"m","equivalent":"e","undetermined":false,"usage":{"input_tokens":-1}}')
  eq({ res and res.meaning, err }, { 'm', nil }, 'a bare result with malformed usage still validates')
  res, err = provider.parse('judge', '{"waiting":false,"question":null,"rule":null,"reason":"r","kind":null,'
    .. '"usage":{"input_tokens":3}}')
  eq({ res and res.reason, err }, { 'r', nil }, "the judge's closed schema never sees usage")
  res, err = provider.parse('judge', '{"waiting":false,"question":null,"rule":null,"reason":"r","kind":null,'
    .. '"extra":1}')
  check(res == nil and err ~= nil, 'other extra fields are still rejected')
end)

test('Round trip: append then read; unknown counts stay absent', function()
  eq(usage.read().records, {}, 'no file: no records')
  check(usage.append({ t = 100, project = '/p/a', kind = 'brief', outcome = 'succeeded', ['in'] = 1, out = 2,
    cr = 0, cw = 4 }), 'appended')
  check(usage.append({ t = 101, kind = 'judge', outcome = 'timed out' }), 'appended without counts')
  local ok, err = usage.append({ t = 102, kind = 'bogus', outcome = 'succeeded' })
  eq({ ok, err }, { false, 'invalid usage record' }, 'an unknown kind is refused')
  local lines = vim.split(vim.trim(slurp(usage.path())), '\n')
  eq(lines, {
    '{"v":1,"t":100,"project":"/p/a","kind":"brief","outcome":"succeeded","in":1,"out":2,"cr":0,"cw":4}',
    '{"v":1,"t":101,"project":null,"kind":"judge","outcome":"timed out"}',
  }, 'the exact lines')
  local c = usage.read()
  eq(c.records, {
    { t = 100, project = '/p/a', kind = 'brief', outcome = 'succeeded', ['in'] = 1, out = 2, cr = 0, cw = 4 },
    { t = 101, kind = 'judge', outcome = 'timed out' },
  }, 'read back')
  eq(c.unreadable, 0, 'none unreadable')
  local st = assert(uv.fs_stat(usage.path()))
  eq(bit.band(st.mode, 511), 384, 'file mode 0600')
  st = assert(uv.fs_stat(vim.fs.dirname(usage.path())))
  eq(bit.band(st.mode, 511), 448, 'folder mode 0700')
end)

test('V14: a truncated line and a non-JSON line are unreadable; the rest is unchanged', function()
  usage.append({ t = 100, kind = 'word', outcome = 'succeeded', ['in'] = 7 })
  local f = assert(io.open(usage.path(), 'ab'))
  f:write('{"v":1,"t":5,"kind":"wo\n', 'not json at all\n', '{"v":2,"t":5,"kind":"word","outcome":"failed"}\n',
    '{"v":1,"t":5.5,"project":null,"kind":"word","outcome":"failed"}\n',
    '{"v":1,"t":5,"project":3,"kind":"word","outcome":"failed"}\n',
    '{"v":1,"t":5,"project":null,"kind":"word","outcome":"exploded"}\n', '[1,2]\n')
  f:close()
  usage.append({ t = 101, kind = 'word', outcome = 'failed', ['in'] = -3, out = 2 })
  local f2 = assert(io.open(usage.path(), 'ab'))
  f2:write('{"v":1,"t":102,"project":null,"kind":"word","outcome":"failed","in":"12","out":1.5,"cr":-1}\n')
  f2:close()
  local c = usage.read()
  eq(c.unreadable, 7, 'seven unreadable lines')
  eq(c.records, {
    { t = 100, kind = 'word', outcome = 'succeeded', ['in'] = 7 },
    { t = 101, kind = 'word', outcome = 'failed', out = 2 },
    { t = 102, kind = 'word', outcome = 'failed' },
  }, 'the readable records; invalid counts read as unknown')
  local lines = usage.lines(200)
  eq(lines[#lines], '7 records could not be read and are not counted.', 'the view says so')
end)

test('Incremental read: a second read decodes only the new lines', function()
  usage.append({ t = 100, kind = 'brief', outcome = 'succeeded' })
  local c = usage.read()
  local first, offset = c.records[1], c.offset
  check(offset > 0, 'offset advanced')
  -- An incomplete last line waits for its newline.
  local f = assert(io.open(usage.path(), 'ab'))
  f:write('{"v":1,"t":101,"project":null,"kind":"word",')
  f:close()
  c = usage.read()
  eq({ #c.records, c.offset, c.unreadable }, { 1, offset, 0 }, 'a partial line is not read yet')
  f = assert(io.open(usage.path(), 'ab'))
  f:write('"outcome":"failed"}\n')
  f:close()
  c = usage.read()
  eq(#c.records, 2, 'the completed line is read')
  check(rawequal(c.records[1], first), 'the first record was not decoded again')
  -- A cleared file (shorter than the offset) resets the cache.
  write(usage.path(), '')
  eq(#usage.read().records, 0, 'reset after the file shrank')
end)

test('U1: an unreadable file sets error, never raises, and keeps the last records', function()
  usage.append({ t = 100, kind = 'brief', outcome = 'succeeded' })
  eq(#usage.read().records, 1, 'one record')
  usage.append({ t = 101, kind = 'brief', outcome = 'succeeded' })
  uv.fs_chmod(usage.path(), 0)
  local ok, c = pcall(usage.read)
  local reason = ok and c.error or nil
  local records = ok and #c.records or nil
  local lines = usage.lines(200)
  local header = usage.header_line(200)
  uv.fs_chmod(usage.path(), 384)
  check(ok, 'read never raises')
  check(type(reason) == 'string' and reason ~= '', 'error set: ' .. tostring(reason))
  eq(records, 1, 'the last good records are kept')
  check(vim.tbl_contains(lines, 'Usage records could not be read: ' .. reason), 'the view shows the reason')
  eq(header, 'SpecForge model calls today: unavailable', 'the header says unavailable')
  c = usage.read()
  eq({ c.error, #c.records }, { nil, 2 }, 'restored: error cleared, new record read')
end)

test('V13: two Neovim processes append 500 records each at once; none lost or corrupt', function()
  local child = TMP .. '/append.lua'
  write(child, table.concat({
    'vim.opt.runtimepath:prepend(' .. vim.inspect(ROOT) .. ')',
    "local u = require('specforge.usage')",
    'for i = 1, 500 do',
    "  assert(u.append({ t = 1000 + i, project = '/p/' .. _G.arg[1], kind = 'word', outcome = 'succeeded',",
    "    ['in'] = i, out = i, cr = i, cw = i }))",
    'end',
  }, '\n'))
  local env = { XDG_STATE_HOME = STATE }
  local a = vim.system({ 'nvim', '--headless', '--clean', '-l', child, 'a' }, { env = env })
  local b = vim.system({ 'nvim', '--headless', '--clean', '-l', child, 'b' }, { env = env })
  local ra, rb = a:wait(30000), b:wait(30000)
  eq({ ra.code, rb.code }, { 0, 0 }, 'both children succeeded: ' .. (ra.stderr or '') .. (rb.stderr or ''))
  local c = usage.read()
  eq({ #c.records, c.unreadable }, { 1000, 0 }, '1,000 readable records, none unreadable')
  local per = {}
  for _, r in ipairs(c.records) do
    per[r.project] = (per[r.project] or 0) + 1
  end
  eq(per, { ['/p/a'] = 500, ['/p/b'] = 500 }, '500 from each')
end)

---------------------------------------------------------------------------
-- US1: recording (V1–V5, V8, V10)
---------------------------------------------------------------------------

test('V1: a wrapped reply with all four counts records brief, succeeded, project and counts', function()
  local t0 = os.time()
  local res, err, recs = call('brief', 'wrapped', { usage = FULL, meta = { project = '/w/specforge' } })
  check(res ~= nil and err == nil, 'the brief validates: ' .. tostring(err))
  eq(#recs, 1, 'one record')
  local r = recs[1]
  check(r.t >= t0 and r.t <= os.time(), 'start time')
  r.t = nil
  eq(r, { v = 1, project = '/w/specforge', kind = 'brief', outcome = 'succeeded', ['in'] = 3120, out = 412, cr = 0,
    cw = 2048 }, 'the record')
end)

test('V2: a bare reply with input and output only validates; cache counts absent', function()
  local res, err, recs = call('explanation', 'reply', { usage = '{"input_tokens":120,"output_tokens":40}' })
  eq({ res and res.meaning, err }, { 'a meaning', nil }, 'the explanation as before')
  check(res.usage == nil, 'usage is not part of the result')
  eq(#recs, 1, 'one record')
  eq({ recs[1].kind, recs[1].outcome, recs[1]['in'], recs[1].out, recs[1].cr, recs[1].cw, recs[1].project },
    { 'word', 'succeeded', 120, 40, nil, nil, vim.NIL }, 'word record without cache counts or project')
end)

test('V3: a reply without usage is succeeded with no counts; shown as unknown, never 0', function()
  local _, err, recs = call('passage', 'reply')
  eq(err, nil, 'no error')
  eq(#recs, 1, 'one record')
  recs[1].t = nil
  eq(recs[1], { v = 1, project = vim.NIL, kind = 'passage', outcome = 'succeeded' }, 'no counts')
  local lines = table.concat(usage.lines(), '\n')
  check(lines:find('tokens  in — · out — · cache read — · cache write — · unknown: 1 call', 1, true),
    'the view shows unknown and no zero:\n' .. lines)
end)

test('V4: a call past provider_timeout_ms is timed out, with no counts', function()
  vim.g.specforge = { provider = { 'sh', FAKE }, provider_timeout_ms = 300 }
  vim.env.SPECFORGE_FAKE_SLEEP = '5'
  local res, err, recs = call('explanation', 'sleep', { usage = FULL })
  check(res == nil and err:find('timed out', 1, true), 'timed out: ' .. tostring(err))
  eq(#recs, 1, 'one record')
  eq({ recs[1].outcome, recs[1]['in'] }, { 'timed out', nil }, 'timed out, unknown tokens')
end)

test('V5: wrapped_error keeps counts; fail and garbage record failed without counts', function()
  local res, err, recs = call('brief', 'wrapped_error', { usage = '{"input_tokens":9,"output_tokens":1}' })
  check(res == nil and err ~= nil, 'the call failed as before')
  eq(#recs, 1, 'one record')
  eq({ recs[1].outcome, recs[1]['in'], recs[1].out, recs[1].cr }, { 'failed', 9, 1, nil }, 'failed with counts')
  _, err, recs = call('explanation', 'fail')
  check(err and err:find('provider exploded', 1, true), 'the error message as before: ' .. tostring(err))
  eq({ #recs, recs[1].outcome, recs[1]['in'] }, { 1, 'failed', nil }, 'fail: failed, no counts')
  _, err, recs = call('explanation', 'garbage')
  check(err and err:find('not JSON', 1, true), 'garbage error as before: ' .. tostring(err))
  eq({ #recs, recs[1].outcome, recs[1]['in'] }, { 1, 'failed', nil }, 'garbage: failed, no counts')
end)

test('Cancel: cancel() records cancelled, cancel("timed out") records timed out; cb is not called', function()
  vim.env.SPECFORGE_FAKE_SLEEP = '5'
  local _, _, recs = call('explanation', 'sleep', { cancel = true })
  eq({ #recs, recs[1] and recs[1].outcome, recs[1] and recs[1].kind }, { 1, 'cancelled', 'word' }, 'cancelled')
  _, _, recs = call('judge', 'sleep', { cancel = 'timed out' })
  eq({ #recs, recs[1] and recs[1].outcome, recs[1] and recs[1].kind }, { 1, 'timed out', 'judge' }, 'timed out')
  eq(provider.running_count(), 0, 'nothing left running')
end)

test('V8: a provider that cannot start writes no record; the error is unchanged', function()
  vim.g.specforge = { provider = { '/nonexistent' }, provider_timeout_ms = 5000 }
  local res, err, recs = call('brief', 'reply')
  check(res == nil and err == 'provider not found: /nonexistent', 'the error as before: ' .. tostring(err))
  eq(#recs, 0, 'no record')
  eq(uv.fs_stat(usage.path()), nil, 'no usage file')
  vim.g.specforge = { provider = 'nothing-like-this' }
  _, err, recs = call('brief', 'reply')
  check(err and err:find('Provider unavailable', 1, true), 'unconfigured: ' .. tostring(err))
  eq(#recs, 0, 'no record')
end)

test('Judge kind: a bare judge reply with usage validates and is recorded as judge', function()
  local res, err, recs = call('judge', 'reply', { usage = '{"input_tokens":50,"output_tokens":5}',
    meta = { project = '/w/x' } })
  eq({ res and res.reason, err }, { 'no question', nil }, 'validates')
  eq({ #recs, recs[1].kind, recs[1].project, recs[1]['in'] }, { 1, 'judge', '/w/x', 50 }, 'judge record')
end)

test('FR-007: a failure to record never changes the result', function()
  local real = usage.append
  usage.append = function()
    error('disk on fire')
  end
  local res, err = call('explanation', 'reply')
  usage.append = function()
    return false, 'no space'
  end
  local res2, err2 = call('explanation', 'fail')
  usage.append = real
  eq({ res and res.meaning, err }, { 'a meaning', nil }, 'the result as without the counter')
  check(res2 == nil and err2:find('provider exploded', 1, true), 'the error as without the counter')
end)

test('V10 (SC-002): no prompt, artifact path, output or error text is ever stored', function()
  local planted = { 'PLANTPROMPT7731', 'PLANTPATH5521', 'PLANTREPLY9902', 'provider exploded', 'model refused',
    'PLANTSTDOUT4410' }
  local prompt = 'PLANTPROMPT7731 about /tmp/PLANTPATH5521/specs/001-x/spec.md'
  local replies = {
    brief = '{"what_it_is":"PLANTREPLY9902","decisions":[{"text":"PLANTREPLY9902","refs":["FR-001"]}],'
      .. '"open_items":[],"unbriefable":null}',
    explanation = '{"meaning":"PLANTREPLY9902","equivalent":"PLANTREPLY9902","undetermined":false}',
    passage = '{"meaning":"PLANTREPLY9902","notes":[],"undetermined":false}',
    judge = '{"waiting":true,"question":"PLANTREPLY9902?","rule":null,"reason":"PLANTREPLY9902","kind":null}',
  }
  for _, kind in ipairs({ 'brief', 'explanation', 'passage', 'judge' }) do
    for _, mode in ipairs({ 'reply', 'wrapped', 'wrapped_error', 'fail', 'garbage' }) do
      call(kind, mode, { prompt = prompt, reply = replies[kind], usage = '{"input_tokens":1,"note":"PLANTSTDOUT4410"}',
        meta = { project = '/w/proj' } })
    end
  end
  eq(#file_records(), 20, 'every call recorded')
  local dir = vim.fs.dirname(usage.path())
  local n = 0
  for name, type_ in vim.fs.dir(dir) do
    if type_ == 'file' then
      n = n + 1
      local s = slurp(dir .. '/' .. name)
      for _, p in ipairs(planted) do
        check(not s:find(p, 1, true), 'planted text in ' .. name .. ': ' .. p)
      end
    end
  end
  check(n >= 1, 'the usage folder was searched')
end)

---------------------------------------------------------------------------
-- US2: the view (V11, V12)
---------------------------------------------------------------------------

local NOW = os.time({ year = 2026, month = 12, day = 14, hour = 15, min = 0, sec = 0 })
local function at(days_back, h, m, s)
  return os.time({ year = 2026, month = 12, day = 14 - days_back, hour = h or 10, min = m or 0, sec = s or 0 })
end
local PA, PB, PC = '/w/a/specforge', '/w/b/specforge', '/w/c/other'

local SEED = {
  { t = at(0), project = PA, kind = 'brief', outcome = 'succeeded', ['in'] = 100, out = 10, cr = 1000, cw = 50 },
  { t = at(0, 9), project = PA, kind = 'word', outcome = 'succeeded', ['in'] = 20, out = 5 },
  { t = at(0, 8), kind = 'judge', outcome = 'timed out' },
  -- 23:59:59 the day before: last 7 days and all time, not today (G1).
  { t = at(1, 23, 59, 59), project = PB, kind = 'passage', outcome = 'failed', ['in'] = 30, out = 0, cr = 0, cw = 0 },
  { t = at(3), project = PC, kind = 'judge', outcome = 'cancelled' },
  -- 00:00:00 six days before: the first second of the last 7 days.
  { t = at(6, 0), project = PB, kind = 'brief', outcome = 'succeeded', ['in'] = 200, out = 20, cr = 0, cw = 100 },
  -- 23:59:59 seven days before: all time only.
  { t = at(7, 23, 59, 59), project = PC, kind = 'word', outcome = 'succeeded', ['in'] = 5, out = 1, cr = 2, cw = 3 },
  { t = at(10), project = PA, kind = 'passage', outcome = 'failed', ['in'] = 7 },
}

--- The plain figures of a group.
local function figures(g)
  return { g.calls, g.by_outcome.succeeded, g.by_outcome['timed out'], g.by_outcome.failed, g.by_outcome.cancelled,
    g['in'], g.n_in, g.out, g.n_out, g.cr, g.n_cr, g.cw, g.n_cw, g.unknown }
end

test('V11 (SC-004): totals and the view match a hand count over seeded records', function()
  local t = usage.totals(SEED, NOW)
  --          calls ok to fail canc  in   n   out n  cr   n  cw  n  unknown
  eq(figures(t.today), { 3, 2, 1, 0, 0, 120, 2, 15, 2, 1000, 1, 50, 1, 2 }, 'today')
  eq(figures(t.week), { 6, 3, 1, 1, 1, 350, 4, 35, 4, 1000, 3, 150, 3, 3 }, 'last 7 days')
  eq(figures(t.all), { 8, 4, 1, 2, 1, 362, 6, 36, 5, 1002, 4, 153, 4, 4 }, 'all time')
  eq(vim.tbl_keys(t.today.by_kind), vim.tbl_keys({ brief = 1, word = 1, judge = 1 }), 'today kinds')
  eq(figures(t.today.by_kind.judge), { 1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 }, 'today judge: nothing reported')
  eq(figures(t.today.by_project[PA]), { 2, 2, 0, 0, 0, 120, 2, 15, 2, 1000, 1, 50, 1, 1 }, 'today PA')
  eq(figures(t.today.by_project[usage.NO_PROJECT]), { 1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 }, 'today none')
  eq(figures(t.week.by_project[PB]), { 2, 1, 0, 1, 0, 230, 2, 20, 2, 0, 2, 100, 2, 0 }, 'week PB')
  eq(figures(t.week.by_kind.brief), { 2, 2, 0, 0, 0, 300, 2, 30, 2, 1000, 2, 150, 2, 0 }, 'week brief')
  eq(figures(t.all.by_project[PC]), { 2, 1, 0, 0, 1, 5, 1, 1, 1, 2, 1, 3, 1, 1 }, 'all PC')
  eq(figures(t.all.by_kind.passage), { 2, 0, 0, 2, 0, 37, 2, 0, 1, 0, 1, 0, 1, 1 }, 'all passage')
  eq(t.today.by_project[PB], nil, 'G1: 23:59:59 yesterday is not today')
  eq(t.week.by_project[PC].calls, 1, 'the 7-days-ago record is outside the last 7 days')

  -- The rendered view, from the same records in the file.
  for _, r in ipairs(SEED) do
    check(usage.append(r), 'seeded')
  end
  local lines = usage.lines(NOW)
  local all = table.concat(lines, '\n')
  eq(lines[1], "SpecForge model calls: SpecForge's own calls only (brief, explanations, judge), not coding agents",
    'FR-014 first line')
  eq(lines[2], '[r] refresh  [C] clear  [q] close', 'the keys') -- 019: ui.keys
  local function has(s)
    check(all:find(s, 1, true), 'view lacks: ' .. s .. '\n' .. all)
  end
  -- 019 (FR-001): each period is a part under its own separator.
  has('──── Today  (2026-12-14) ─')
  has('──── Last 7 days  (2026-12-08 – 2026-12-14) ─')
  has('──── All time  (since ' .. os.date('%Y-%m-%d', at(10)) .. ') ─')
  has('─\n\n  calls 3 (2 succeeded, 1 timed out, 0 failed, 0 cancelled)\n'
    .. '  tokens  in 120 · out 15 · cache read 1,000 · cache write 50 · unknown: 2 calls')
  has('─\n\n  calls 6 (3 succeeded, 1 timed out, 1 failed, 1 cancelled)\n'
    .. '  tokens  in 350 · out 35 · cache read 1,000 · cache write 150 · unknown: 3 calls')
  has('─\n\n  calls 8 (4 succeeded, 1 timed out, 2 failed, '
    .. '1 cancelled)\n  tokens  in 362 · out 36 · cache read 1,002 · cache write 153 · unknown: 4 calls')
  -- Today's table rows.
  local today = {}
  for i = 1, #lines do
    if lines[i]:match('^──── Last 7 days') then
      break
    end
    today[#today + 1] = lines[i]
  end
  local function row(rows, pat, msg)
    for _, l in ipairs(rows) do
      if l:match(pat) then
        return l
      end
    end
    error({ assertion = msg .. ': no row ' .. pat .. '\n' .. table.concat(rows, '\n') })
  end
  row(today, '^    judge%s+1%s+—%s+—%s+—%s+—%s+1$', 'C1: an unreported judge shows —, not 0')
  row(today, '^    brief%s+1%s+100%s+10%s+1,000%s+50%s+0$', 'today brief')
  row(today, '^    word%s+1%s+20%s+5%s+—%s+—%s+1$', 'today word: unreported cache is —')
  row(today, '^    specforge%s+2%s+120%s+15%s+1,000%s+50%s+1$', 'one specforge today: its folder name')
  row(today, '^    no project%s+1%s+—', 'no project')
  for _, l in ipairs(today) do
    check(not l:match('^    passage'), 'a kind with no calls today is left out')
  end
  -- Same-named projects show their full paths (last 7 days and all time).
  has('    ' .. PA)
  has('    ' .. PB)
  has('    other ')
  -- The header equals Today.
  eq(usage.header_line(NOW), 'SpecForge model calls today: 3 · in 120 · out 15 · 2 with unknown tokens', 'header')
  -- A period with no calls.
  local later = os.time({ year = 2027, month = 1, day = 30, hour = 12 })
  local l2 = table.concat(usage.lines(later), '\n')
  check(l2:find('──── Today  (2027-01-30) ', 1, true) and l2:find('─\n\n  no calls', 1, true),
    'a period without calls says so')
  eq(usage.header_line(later), 'SpecForge model calls today: none', 'header with none today')
  -- The empty store.
  wipe_usage()
  eq(usage.lines(NOW), { usage.HEADER, usage.KEYS_LINE, '', 'No SpecForge model calls have been recorded yet.' },
    'empty store')
end)

test('Header: two calls today without usage read — and never 0 (C1)', function()
  usage.append({ t = NOW - 60, kind = 'word', outcome = 'succeeded' })
  usage.append({ t = NOW - 30, kind = 'brief', outcome = 'failed' })
  eq(usage.header_line(NOW), 'SpecForge model calls today: 2 · in — · out — · 2 with unknown tokens', 'header')
end)

test('V12 (SC-005): a year at 200 calls a day opens in under 1 s', function()
  vim.fn.mkdir(vim.fs.dirname(usage.file()), 'p')
  local parts, kinds, outcomes = {}, usage.KINDS, usage.OUTCOMES
  local base = os.time() - 365 * 86400
  for i = 1, 73000 do
    parts[i] = usage.encode({ t = base + i * 432, project = '/w/p' .. (i % 5), kind = kinds[i % 4 + 1],
      outcome = outcomes[i % 4 + 1], ['in'] = i, out = i % 997, cr = (i % 3 == 0) and i or nil, cw = 12 })
  end
  write(usage.path(), table.concat(parts, '\n') .. '\n')
  usage.reset_cache()
  local t0 = uv.hrtime()
  local buf = usage.open()
  local ms = (uv.hrtime() - t0) / 1e6
  check(vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == usage.HEADER, 'the view opened')
  eq(#usage.read().records, 73000, 'every record read')
  print(string.format('      V12: %.0f ms', ms))
  check(ms < 1000, string.format('opened in %.0f ms', ms))
end)

test('View: :SpecForgeUsage opens specforge://usage; r re-reads; q closes', function()
  vim.cmd('SpecForgeUsage')
  local buf = vim.api.nvim_get_current_buf()
  check(vim.api.nvim_buf_get_name(buf):find('specforge://usage', 1, true), 'the buffer name')
  eq(vim.bo[buf].modifiable, false, 'read-only')
  eq(vim.api.nvim_buf_get_lines(buf, 3, 4, false)[1], usage.EMPTY, 'empty at first')
  usage.append({ t = os.time(), project = '/w/z', kind = 'brief', outcome = 'succeeded', ['in'] = 5, out = 1 })
  vim.api.nvim_feedkeys('r', 'x', false)
  local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n')
  check(text:find('calls 1 (1 succeeded', 1, true), 'r re-read:\n' .. text)
  vim.api.nvim_feedkeys('q', 'x', false)
  check(not vim.api.nvim_buf_is_valid(buf), 'q closed the view')
end)

---------------------------------------------------------------------------
-- US4: clearing (V15)
---------------------------------------------------------------------------

test('V15: C clears only after the typed word; anything else keeps every byte', function()
  local real_input = vim.ui.input
  local answer, asked
  vim.ui.input = function(opts, cb)
    asked = opts.prompt
    cb(answer)
  end
  for i = 1, 3 do
    usage.append({ t = os.time() - i, kind = 'word', outcome = 'succeeded', ['in'] = i })
  end
  local buf = usage.open()
  local before = slurp(usage.path())
  local changes = 0
  usage.on_change = function()
    changes = changes + 1
  end
  for _, a in ipairs({ 'nope', vim.NIL, 'Clear', 'clear ' }) do
    answer = a ~= vim.NIL and a or nil
    local res
    usage.clear(function(r)
      res = r
    end)
    eq(res, false, 'kept for ' .. vim.inspect(answer))
    eq(slurp(usage.path()), before, 'byte-identical after ' .. vim.inspect(answer))
    eq(notifications[#notifications].msg, 'SpecForge: Usage records kept.', 'the message')
  end
  eq(asked, 'Delete all 3 usage records? This cannot be undone. Type clear: ', 'the prompt')
  answer = 'clear'
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_feedkeys('C', 'x', false)
  eq(uv.fs_stat(usage.path()), nil, 'the file is gone')
  eq(vim.api.nvim_buf_get_lines(buf, 3, 4, false)[1], usage.EMPTY, 'the view shows the empty message')
  vim.wait(200, function()
    return changes > 0
  end, 10)
  check(changes > 0, 'on_change ran (the header redraws)')
  usage.on_change = nil
  vim.ui.input = real_input
  -- A new call after clearing creates a fresh file with one record.
  local _, _, recs = call('explanation', 'reply')
  eq(#recs, 1, 'one new record')
  eq(#file_records(), 1, 'a fresh file')
end)

test('Review 1 L1: a folder created by another Neovim at the same moment still gets the record', function()
  local dir = vim.fs.dirname(usage.path())
  vim.fn.delete(dir, 'rf')
  local real_mkdir = vim.fn.mkdir
  vim.fn.mkdir = function(...)
    real_mkdir(...) -- the other process wins the race ...
    error('Vim:E739: Cannot create directory ' .. dir .. ': file already exists') -- ... and this one fails
  end
  local ok, err = usage.append({ t = os.time(), project = '/w/a', kind = 'word', outcome = 'succeeded', ['in'] = 1, out = 2 })
  vim.fn.mkdir = real_mkdir
  eq(ok, true, 'append succeeds: ' .. tostring(err))
  eq(#file_records(), 1, 'the record was written')
end)

test('Review 1 L2: a judge call falls back to the agent folder when the main checkout is unknown', function()
  local policy = require('specforge.policy')
  local input = policy.build_input({ kind = 'claude', project = '/w/not-git' }, { 'L1' }, { waiting = false }, {})
  eq(input.project, '/w/not-git', 'project without main')
  input = policy.build_input({ kind = 'claude', project = '/w/b-wt', main = '/w/b' }, { 'L1' }, { waiting = false }, {})
  eq(input.project, '/w/b', 'main checkout preferred')
end)

---------------------------------------------------------------------------

vim.fn.delete(TMP, 'rf')
print(string.format('\n%d passed, %d failed', results.passed, results.failed))
if results.failed > 0 then
  for _, f in ipairs(results.failures) do
    print('  failed: ' .. f)
  end
  os.exit(1)
end
os.exit(0)
