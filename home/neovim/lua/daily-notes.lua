vim.g.vimwiki_list = { { path = '~/wiki/', syntax = 'markdown', ext = '.md' } }
vim.g.vimwiki_global_ext = 0

-- g:notes_wiki_dir / g:notes_data_dir override the paths (used for testing)
local wiki = vim.fn.expand(vim.g.notes_wiki_dir or "~/wiki")
local data_dir = vim.fn.expand(vim.g.notes_data_dir or "~/data")

-- ~/data/*.json from notes-sync (schemas in notes_sync.py), re-read only when changed
local cache = {}
local function data(name)
  local path = data_dir .. "/" .. name .. ".json"
  local stat = vim.uv.fs_stat(path)
  if not stat then return {} end
  local hit = cache[name]
  if hit and hit.mtime == stat.mtime.sec and hit.size == stat.size then return hit.value end
  local ok, value = pcall(vim.json.decode, table.concat(vim.fn.readfile(path), "\n"),
    { luanil = { object = true, array = true } })
  value = ok and type(value) == "table" and value or {}
  cache[name] = { mtime = stat.mtime.sec, size = stat.size, value = value }
  return value
end

-- Dates are "YYYY-MM-DD" strings; noon avoids DST edge cases
local function to_time(d)
  local y, m, dd = d:match("(%d+)-(%d+)-(%d+)")
  return os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(dd), hour = 12 })
end
local function shift(d, n) return os.date("%Y-%m-%d", to_time(d) + n * 86400) end
local function in_range(d, from, to) return d >= from and d <= to end
local function monday(d) return shift(d, -((tonumber(os.date("%w", to_time(d))) + 6) % 7)) end
local function today() return os.date("%Y-%m-%d") end

local function commas(n)
  local s = tostring(math.floor(n + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (s:gsub("^(-?),", "%1"))
end
local function hm(hours)
  local mins = math.floor(hours * 60 + 0.5)
  return string.format("%dh %02dm", math.floor(mins / 60), mins % 60)
end
local function f1(n) return string.format("%.1f", n) end
local function signed(n) return (n >= 0 and "+" or "−") .. f1(math.abs(n)) end
local function money(n) return (n < 0 and "−$" or "$") .. commas(math.abs(n)) end
local function avg(list)
  if #list == 0 then return nil end
  local sum = 0
  for _, v in ipairs(list) do sum = sum + v end
  return sum / #list
end
local function pretty(type_key) return ((type_key or "other"):gsub("_", " "):gsub("^%l", string.upper)) end
local function ranked(tbl, fmt, sep)
  local keys = vim.tbl_keys(tbl)
  table.sort(keys, function(a, b) return tbl[a] > tbl[b] end)
  local parts = {}
  for _, k in ipairs(keys) do table.insert(parts, k .. " " .. fmt(tbl[k])) end
  return #parts > 0 and table.concat(parts, sep or " · ") or nil
end
local function name_of(key, e) return e.name or e.title or key:match("[^/]+$") end

-- +next tasks in a taskwarrior context ("off" = personal, "work")
local function next_tasks(context)
  local cmd = { "task", "rc.verbose=nothing", "+next", "status:pending" }
  -- export ignores contexts, so apply the context's read filter directly
  local filter = vim.trim(vim.fn.system({ "task", "_get", "rc.context." .. context .. ".read" }))
  if filter ~= "" then vim.list_extend(cmd, { "(", unpack(vim.split(filter, "%s+")) }); table.insert(cmd, ")") end
  table.insert(cmd, "export")
  local ok, tasks = pcall(vim.json.decode, vim.fn.system(cmd))
  local out = {}
  for _, t in ipairs(ok and type(tasks) == "table" and tasks or {}) do table.insert(out, "  - " .. t.description) end
  return out
end

-- Render a template: {{key}} inline for strings; a line that is only {{key}} expands to a list
local function render_template(path, vars)
  if vim.fn.filereadable(path) == 0 then return nil end
  local out = {}
  for _, line in ipairs(vim.fn.readfile(path)) do
    local key = line:match("^{{(%w+)}}$")
    if key and type(vars[key]) == "table" then
      vim.list_extend(out, vars[key])
    else
      table.insert(out, (line:gsub("{{(%w+)}}", function(k) return type(vars[k]) == "string" and vars[k] or "" end)))
    end
  end
  return out
end

-- Everything the auto sections need for the dates from..to (inclusive)
local function summarize(from, to)
  local s = { weights = {}, sleep = {}, score = {}, tags = {}, hours = 0, types = {}, miles = {},
    acts = {}, sessions = 0, training = 0, done = 0, counts = {}, commits = 0, repos = {}, posts = 0 }
  local garmin = data("garmin_daily")
  local dates = vim.tbl_keys(garmin)
  table.sort(dates)
  for _, d in ipairs(dates) do
    if in_range(d, from, to) then
      local g = garmin[d]
      if g.weight_lb then table.insert(s.weights, g.weight_lb) end
      if g.sleep_hours then table.insert(s.sleep, g.sleep_hours) end
      if g.sleep_score then table.insert(s.score, g.sleep_score) end
    end
  end
  for _, a in ipairs(data("garmin_activities")) do
    if in_range(a.date, from, to) then
      local name = pretty(a.type)
      s.types[name] = (s.types[name] or 0) + 1
      s.sessions = s.sessions + 1
      s.training = s.training + (a.duration_min or 0) / 60
      if (a.distance_mi or 0) > 0 then s.miles[name] = (s.miles[name] or 0) + a.distance_mi end
      table.insert(s.acts, a)
    end
  end
  for d, tags in pairs(data("timew")) do
    if in_range(d, from, to) then
      for tag, h in pairs(tags) do
        s.tags[tag] = (s.tags[tag] or 0) + h
        s.hours = s.hours + h
      end
    end
  end
  for d, t in pairs(data("tasks")) do
    if in_range(d, from, to) then s.done = s.done + (t.done or 0) end
  end
  if next(data("anki")) then
    s.anki = { reviews = 0, new = 0, minutes = 0, days = 0 }
    for d, v in pairs(data("anki")) do
      if in_range(d, from, to) and v.reviews > 0 then
        s.anki.reviews, s.anki.new = s.anki.reviews + v.reviews, s.anki.new + (v.new or 0)
        s.anki.minutes, s.anki.days = s.anki.minutes + (v.minutes or 0), s.anki.days + 1
      end
    end
  end
  for name, days in pairs(data("counts")) do
    for d, n in pairs(days) do
      if in_range(d, from, to) then s.counts[name] = (s.counts[name] or 0) + n end
    end
  end
  for d, repos in pairs(data("git")) do
    if in_range(d, from, to) then
      for repo, n in pairs(repos) do
        s.repos[repo] = (s.repos[repo] or 0) + n
        s.commits = s.commits + n
      end
    end
  end
  for _, p in ipairs(data("posts")) do
    if in_range(p.date, from, to) then s.posts = s.posts + 1 end
  end
  -- a count from a source with no file at all is unknown, not zero
  if next(data("tasks")) == nil then s.done = nil end
  if next(data("posts")) == nil then s.posts = nil end

  -- money: whole months in the range; balances and net worth at the last month-end
  local ledger = data("hledger")
  local income, expenses = 0, 0
  for m, v in pairs(ledger.months or {}) do
    if in_range(m, from:sub(1, 7), to:sub(1, 7)) then
      income, expenses = income + (v.income or 0), expenses + (v.expenses or 0)
    end
  end
  if income > 0 then s.savings = (income - expenses) / income end
  s.week = (ledger.weeks or {})[from]
  local months = vim.tbl_keys(ledger.networth or {})
  table.sort(months)
  local before
  for _, m in ipairs(months) do
    if m < from:sub(1, 7) then before = ledger.networth[m] end
    if m <= to:sub(1, 7) then s.networth, s.balances = ledger.networth[m], (ledger.balances or {})[m] end
  end
  if before and s.networth then s.networth_delta = s.networth - before end
  return s
end

-- "cycle 1 week 2/12 · practice 3.0/6h · … · 3/7 met" for the week starting `mon`
local function scorecard(s, mon)
  local c = data("cycle")
  if not c.start then return nil end
  local week = math.floor((to_time(mon) - to_time(monday(c.start))) / (7 * 86400) + 0.5) + 1
  if week < 1 or week > (c.weeks or 12) then return nil end
  local rows = {}
  for goal, target in pairs(c.hours or {}) do table.insert(rows, { goal, f1(s.tags[goal] or 0) .. "h", s.tags[goal] or 0, target }) end
  for name, target in pairs(c.counts or {}) do table.insert(rows, { name, s.counts[name] or 0, s.counts[name] or 0, target }) end
  if c.days and c.days.anki then
    local n = s.anki and s.anki.days or 0
    table.insert(rows, { "anki days", n, n, c.days.anki })
  end
  for label, t in pairs(c.activities or {}) do
    local n = 0
    for _, a in ipairs(s.acts) do
      if (not t.types or vim.tbl_contains(t.types, a.type)) and not vim.tbl_contains(t.exclude or {}, a.type) then n = n + 1 end
    end
    table.insert(rows, { label, n, n, t.count or 0 })
  end
  table.sort(rows, function(a, b) return a[1] < b[1] end)
  local parts, met = {}, 0
  for _, r in ipairs(rows) do
    table.insert(parts, r[1] .. " " .. r[2] .. "/" .. r[4] .. (tostring(r[2]):match("h$") and "h" or ""))
    if r[3] >= r[4] then met = met + 1 end
  end
  if #rows == 0 then return nil end
  return string.format("cycle %s week %d/%d · %s · %d/%d met", c.number or "", week, c.weeks or 12,
    table.concat(parts, " · "), met, #rows)
end

-- Birthdays in the week from `date`, and people past their contact_every
local function people_due(date)
  local bdays, overdue = {}, {}
  for key, p in pairs(data("wiki").people or {}) do
    local md = type(p.birthday) == "string" and p.birthday:match("^%d+%-(%d%d%-%d%d)")
    for i = 0, 7 do
      if md and shift(date, i):sub(6) == md then
        table.insert(bdays, name_of(key, p) .. " " .. (i == 0 and "today" or os.date("%b %d", to_time(shift(date, i)))))
        break
      end
    end
    local every, last = tonumber(p.contact_every), p.met
    for _, d in ipairs(p.linked or {}) do
      if d <= date and (not last or d > last) then last = d end
    end
    if every and type(last) == "string" then
      local since = math.floor((to_time(date) - to_time(last)) / 86400 + 0.5)
      if since >= every then table.insert(overdue, name_of(key, p) .. " (" .. since .. "d)") end
    end
  end
  return #bdays > 0 and table.concat(bdays, " · ") or nil, #overdue > 0 and table.concat(overdue, " · ") or nil
end

-- Who and where you were, and what you finished, in from..to (only with notes for them)
local function entity_lines(add, from, to)
  local w = data("wiki")
  local function seen(group, fields)
    local counts = {}
    for key, e in pairs(w[group] or {}) do
      local days = {}
      for _, field in ipairs(fields) do
        for _, d in ipairs(e[field] or {}) do if in_range(d, from, to) then days[d] = true end end
      end
      if next(days) then counts[name_of(key, e)] = vim.tbl_count(days) end
    end
    local names = vim.tbl_keys(counts)
    table.sort(names, function(a, b) return counts[a] > counts[b] end)
    for i, n in ipairs(names) do names[i] = n .. (counts[n] > 1 and (" ×" .. counts[n]) or "") end
    return #names > 0 and table.concat(names, " · ") or nil
  end
  local finished = {}
  for key, m in pairs(w.media or {}) do
    if m.status == "done" and type(m.finished) == "string" and in_range(m.finished, from, to) then
      table.insert(finished, name_of(key, m) .. (tonumber(m.rating) and (" " .. ("★"):rep(tonumber(m.rating))) or ""))
    end
  end
  if next(w.people or {}) then add("People", seen("people", { "linked" })) end
  if next(w.places or {}) then add("Places", seen("places", { "linked", "visits" })) end
  if next(w.media or {}) then add("Media finished", #finished > 0 and table.concat(finished, " · ") or nil) end
end

local function auto_lines(kind, from, to)
  local lines = {}
  local function add(label, value) table.insert(lines, "- " .. label .. ": " .. (value or "—")) end
  local function list(label, items)
    if #items == 0 then return add(label, nil) end
    table.insert(lines, "- " .. label .. ":")
    vim.list_extend(lines, items)
  end

  if kind == "daily" then
    -- the daily note is about yesterday, plus today's picks, events and weigh-in
    local date, y = from, shift(from, -1)
    local s = summarize(y, y)
    list("Top 3", next_tasks("off"))
    list("Work", next_tasks("work"))
    local events = {}
    for _, e in ipairs(data("calendar")[date] or {}) do
      table.insert(events, (e.all_day and "all day" or e.start) .. " " .. e.title)
    end
    local synced = (data("last_sync").calendar or {}).ok
    add("Today", #events > 0 and table.concat(events, " · ") or synced and "nothing scheduled" or nil)
    local bdays, overdue = people_due(date)
    if bdays then add("Birthdays", bdays) end
    if overdue then add("Reach out", overdue) end
    local g, gy = data("garmin_daily")[date] or {}, data("garmin_daily")[y] or {}
    -- Garmin dates a night's sleep by the morning you wake up
    add("Sleep", g.sleep_hours and (hm(g.sleep_hours) .. (g.sleep_score and (" · score " .. g.sleep_score) or "")))
    add("Weight", (g.weight_lb and (f1(g.weight_lb) .. " lb")) or (gy.weight_lb and (f1(gy.weight_lb) .. " lb (yesterday)")))
    local acts = {}
    for _, a in ipairs(s.acts) do
      table.insert(acts, pretty(a.type) .. " " .. hm((a.duration_min or 0) / 60)
        .. ((a.distance_mi or 0) > 0 and (", " .. f1(a.distance_mi) .. " mi") or ""))
    end
    add("Activities", #acts > 0 and table.concat(acts, "; ") or nil)
    add("Time", ranked(s.tags, function(h) return f1(h) .. "h" end))
    add("Tasks done", s.done and tostring(s.done))
    add("Anki", s.anki and (s.anki.reviews > 0 and (s.anki.reviews .. " reviews · " .. hm(s.anki.minutes / 60)) or "no reviews"))
    return lines
  end

  local s = summarize(from, to)
  local w1, wn = s.weights[1], s.weights[#s.weights]
  if kind == "weekly" then
    local card = scorecard(s, from)
    if card then add("Scorecard", card) end
  end
  add(kind == "yearly" and "Hours" or "Time", s.hours > 0 and (ranked(s.tags, function(h) return f1(h) .. "h" end) .. " (total " .. f1(s.hours) .. "h)") or nil)
  add("Tasks done", s.done and tostring(s.done))
  add("Anki", s.anki and (s.anki.reviews > 0 and (commas(s.anki.reviews) .. " reviews on " .. s.anki.days .. " days · " .. hm(s.anki.minutes / 60)) or "no reviews"))
  if kind == "weekly" then
    local prev = {}
    for d, g in pairs(data("garmin_daily")) do
      if g.weight_lb and in_range(d, shift(from, -7), shift(from, -1)) then table.insert(prev, g.weight_lb) end
    end
    local now_avg, prev_avg = avg(s.weights), avg(prev)
    add("Weight", now_avg and ("avg " .. f1(now_avg) .. " lb" .. (prev_avg and (" (" .. signed(now_avg - prev_avg) .. " vs last week)") or "")))
  else
    add("Weight", w1 and (f1(w1) .. " → " .. f1(wn) .. " lb (" .. signed(wn - w1) .. ")"))
  end
  local sleep, score = avg(s.sleep), avg(s.score)
  add("Sleep", sleep and ("avg " .. hm(sleep) .. (score and (" · score " .. math.floor(score + 0.5)) or "")))
  local miles = 0
  for _, m in pairs(s.miles) do miles = miles + m end
  add("Training", s.sessions > 0 and (s.sessions .. " sessions · " .. hm(s.training)
    .. (miles > 0 and (" · " .. f1(miles) .. " mi") or "") .. " (" .. ranked(s.types, tostring) .. ")") or nil)
  add("Commits", s.commits > 0 and (commas(s.commits) .. " (" .. ranked(s.repos, tostring, ", ") .. ")") or nil)
  add("Posts", s.posts and tostring(s.posts))
  if kind == "weekly" and s.week then
    add("Saved", money(s.week.income - s.week.expenses) .. " (in " .. money(s.week.income) .. ", out " .. money(s.week.expenses) .. ")")
  end
  if kind ~= "weekly" then
    add("Savings rate", s.savings and (math.floor(s.savings * 100 + 0.5) .. "%"))
    if kind == "monthly" then add("Balances", s.balances and ranked(s.balances, money)) end
    add("Net worth", s.networth and (money(s.networth) .. (s.networth_delta and (" (" .. (s.networth_delta >= 0 and "+" or "") .. money(s.networth_delta) .. ")") or "")))
  end
  entity_lines(add, from, to)
  return lines
end

local KINDS = {
  daily = { fmt = "%Y-%m-%d", pattern = "^%d%d%d%d%-%d%d%-%d%d$", title = "Daily Notes" },
  weekly = { fmt = "%G-W%V", pattern = "^%d%d%d%d%-W%d%d$", title = "Weekly Notes" },
  monthly = { fmt = "%Y-%m", pattern = "^%d%d%d%d%-%d%d$", title = "Monthly Notes" },
  yearly = { fmt = "%Y", pattern = "^%d%d%d%d$", title = "Yearly Notes" },
}

-- First and last date a note covers
local function period(kind, name)
  if kind == "daily" then return name, name end
  if kind == "weekly" then
    local y, w = name:match("(%d+)%-W(%d+)")
    local from = shift(monday(y .. "-01-04"), (tonumber(w) - 1) * 7)
    return from, shift(from, 6)
  end
  if kind == "monthly" then
    local y, m = name:match("(%d+)-(%d+)")
    return name .. "-01", os.date("%Y-%m-%d", os.time({ year = tonumber(y), month = tonumber(m) + 1, day = 0, hour = 12 }))
  end
  return name .. "-01-01", name .. "-12-31"
end

-- A note's auto block updates until its period ends (+2 days for late data, so
-- weekly/monthly/yearly notes catch the last sync), then stays as the record
local function live(kind, name)
  local _, to = period(kind, name)
  return today() <= shift(to, kind == "daily" and 0 or 2)
end

local function note_of(path)
  local kind, name = path:match("/notes/(%a+)/([^/]+)%.md$")
  if kind and KINDS[kind] and name:match(KINDS[kind].pattern) then return kind, name end
end

-- Lines that replace the auto block (between the markers), or nil if unchanged
local function new_block(lines, kind, name)
  local first, last
  for i, l in ipairs(lines) do
    if not first and l:match("^<!%-%- auto:start") then first = i
    elseif first and l:match("^<!%-%- auto:end") then last = i break end
  end
  if not last then return nil end
  local from, to = period(kind, name)
  if kind == "yearly" and to >= today() then to = shift(today(), -1) end -- year to date
  local block = auto_lines(kind, from, to)
  if vim.deep_equal(block, vim.list_slice(lines, first + 1, last - 1)) then return nil end
  return first, last, block
end

-- Saves only if the buffer had no unsaved edits
local function refresh_buffer(buf, force)
  local kind, name = note_of(vim.api.nvim_buf_get_name(buf))
  if not kind or not (force or live(kind, name)) then return end
  local was_modified = vim.bo[buf].modified
  local first, last, block = new_block(vim.api.nvim_buf_get_lines(buf, 0, -1, false), kind, name)
  if not first then return end
  vim.api.nvim_buf_set_lines(buf, first, last - 1, false, block)
  if not was_modified then vim.api.nvim_buf_call(buf, function() vim.cmd("silent write") end) end
end

-- Refresh a live note on disk (or in its buffer) without opening it
local function refresh_file(kind, name)
  local path = wiki .. "/notes/" .. kind .. "/" .. name .. ".md"
  if vim.fn.filereadable(path) == 0 or not live(kind, name) then return end
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then return refresh_buffer(buf) end
  local lines = vim.fn.readfile(path)
  local first, last, block = new_block(lines, kind, name)
  if not first then return end
  vim.fn.writefile(vim.list_extend(vim.list_extend(vim.list_slice(lines, 1, first), block), vim.list_slice(lines, last)), path)
end

local function add_to_index(kind, name)
  local path = wiki .. "/notes/" .. kind .. "/index.md"
  local lines = vim.fn.filereadable(path) == 1 and vim.fn.readfile(path) or { "# " .. KINDS[kind].title, "" }
  local link = "[[" .. name .. "]]"
  for _, l in ipairs(lines) do if l:find(link, 1, true) then return end end
  local pos = #lines + 1
  for i, l in ipairs(lines) do if l:match("^%- %[%[") then pos = i break end end
  table.insert(lines, pos, "- " .. link)
  vim.fn.writefile(lines, path)
end

-- Writes notes/<kind>/<name>.md from its template if it doesn't exist yet
local function create_note(kind, name)
  local dir = wiki .. "/notes/" .. kind
  local path = dir .. "/" .. name .. ".md"
  if vim.fn.filereadable(path) == 1 then return path, false end
  vim.fn.mkdir(dir, "p")
  add_to_index(kind, name)
  local from, to = period(kind, name)
  local vars = {
    date = name, title = name,
    longdate = os.date("%A, %B %d, %Y", to_time(from)),
    period = os.date("%b %d", to_time(from)) .. " – " .. os.date("%b %d, %Y", to_time(to)),
    auto = {}, -- filled in by refresh_file below
  }
  local content = render_template(wiki .. "/templates/" .. kind .. ".md", vars)
    or { "# " .. name, "", "## Auto", "<!-- auto:start -->", "<!-- auto:end -->", "" }
  vim.fn.writefile(content, path)
  refresh_file(kind, name)
  return path, true
end

-- Opening today's note also refreshes this and last week/month/year while they're live
local function open_note(kind)
  local path = create_note(kind, os.date(KINDS[kind].fmt))
  vim.cmd("edit " .. vim.fn.fnameescape(path))
  refresh_buffer(0)
  if kind == "daily" then
    local t = os.time()
    for _, p in ipairs({ { "weekly", "%G-W%V", 0 }, { "weekly", "%G-W%V", 7 }, { "monthly", "%Y-%m", 0 },
      { "monthly", "%Y-%m", os.date("*t").day }, { "yearly", "%Y", 0 }, { "yearly", "%Y", os.date("*t").yday } }) do
      refresh_file(p[1], os.date(p[2], t - p[3] * 86400))
    end
  end
end

vim.api.nvim_create_user_command("NotesToday", function() open_note("daily") end, { desc = "Open today's daily note" })
vim.api.nvim_create_user_command("NotesRefreshAuto", function() refresh_buffer(0, true) end,
  { desc = "Refresh this note's auto section, even if its period is over" })
vim.api.nvim_create_autocmd("BufReadPost", {
  pattern = wiki .. "/notes/*/*.md",
  callback = function(ev) refresh_buffer(ev.buf) end,
})

---------------------------------------------------------------------------
-- Quick capture: link people, places and media into today's Log
---------------------------------------------------------------------------

local function slugify(text) return (text:lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")) end

-- Frontmatter as raw "key: value" strings; nested YAML is left alone
local function frontmatter(lines)
  local fm = {}
  if lines[1] ~= "---" then return fm, nil end
  for i = 2, #lines do
    if lines[i] == "---" then return fm, i end
    local k, v = lines[i]:match("^([%w_]+):%s*(.-)%s*$")
    if k then fm[k] = { value = v, line = i } end
  end
  return fm, nil
end

-- Sets frontmatter keys in place (adding missing ones); never touches the body
local function set_frontmatter(path, updates)
  local lines = vim.fn.readfile(path)
  local fm, last = frontmatter(lines)
  if not last then return end
  for k, v in pairs(updates) do
    if fm[k] then lines[fm[k].line] = k .. ": " .. v else table.insert(lines, last, k .. ": " .. v); last = last + 1 end
  end
  vim.fn.writefile(lines, path)
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) and not vim.bo[buf].modified then
    vim.api.nvim_buf_call(buf, function() vim.cmd("silent edit!") end)
  end
end

local function create_entity(dir, slug, template, vars)
  local path = wiki .. "/" .. dir .. "/" .. slug .. ".md"
  if vim.fn.filereadable(path) == 0 then
    vim.fn.mkdir(wiki .. "/" .. dir, "p")
    vim.fn.writefile(render_template(wiki .. "/templates/" .. template .. ".md", vars) or { "# " .. (vars.name or vars.title) }, path)
  end
  return path
end

-- Notes in a folder as {display, slug}, named by their frontmatter
local function entities(dir)
  local items = {}
  for _, path in ipairs(vim.fn.glob(wiki .. "/" .. dir .. "/*.md", false, true)) do
    local slug = vim.fn.fnamemodify(path, ":t:r")
    if slug ~= "index" then
      local fm = frontmatter(vim.fn.readfile(path, "", 20))
      local name = (fm.name or fm.title or {}).value
      table.insert(items, { display = (name and name ~= "") and name or slug, slug = slug })
    end
  end
  table.sort(items, function(a, b) return a.display:lower() < b.display:lower() end)
  return items
end

-- Fuzzy-pick an item, or type a name that isn't there; Telescope when available
local function pick(title, items, on_done)
  local ok, pickers = pcall(require, "telescope.pickers")
  if not ok then
    table.insert(items, { display = "+ new…" })
    return vim.ui.select(items, { prompt = title, format_item = function(i) return i.display end }, function(item)
      if not item then return end
      if item.slug then return on_done(item, nil) end
      vim.ui.input({ prompt = "Name: " }, function(name) if name and name ~= "" then on_done(nil, name) end end)
    end)
  end
  local finders, conf = require("telescope.finders"), require("telescope.config").values
  local actions, state = require("telescope.actions"), require("telescope.actions.state")
  pickers.new({}, {
    prompt_title = title .. " (Enter on no match creates it)",
    finder = finders.new_table({ results = items, entry_maker = function(i) return { value = i, display = i.display, ordinal = i.display } end }),
    sorter = conf.generic_sorter({}),
    attach_mappings = function(bufnr)
      actions.select_default:replace(function()
        local entry, typed = state.get_selected_entry(), state.get_current_line()
        actions.close(bufnr)
        if entry then on_done(entry.value, nil) elseif typed ~= "" then on_done(nil, typed) end
      end)
      return true
    end,
  }):find()
end

-- Appends a line to the end of today's daily note (creating it)
local function append_log(text)
  local path = create_note("daily", today())
  local entry = "- " .. os.date("%H:%M") .. " " .. text
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local n = #lines
    while n > 0 and lines[n] == "" do n = n - 1 end
    vim.api.nvim_buf_set_lines(buf, n, -1, false, { entry })
    if vim.api.nvim_get_current_buf() == buf then vim.api.nvim_win_set_cursor(0, { n + 1, #entry }) end
    return
  end
  local lines = vim.fn.readfile(path)
  while #lines > 0 and lines[#lines] == "" do table.remove(lines) end
  table.insert(lines, entry)
  vim.fn.writefile(lines, path)
end

-- <leader>np / <leader>nP: log a person or place, then keep typing what happened
local function log_entity(dir, template, noun)
  pick("Log " .. noun, entities(dir), function(item, typed)
    local slug = item and item.slug or slugify(typed)
    if not item then create_entity(dir, slug, template, { name = typed, date = today() }) end
    append_log("[[" .. dir .. "/" .. slug .. "]] ")
    if vim.api.nvim_buf_get_name(0):match("/notes/daily/") then vim.cmd("startinsert!") end
  end)
end

-- <leader>nl: log media; creates or updates its note and adds a Log line
local function log_media()
  vim.ui.select({ "book", "film", "show", "paper", "podcast", "course" }, { prompt = "Type" }, function(kind)
    if not kind then return end
    local dir = "media/" .. kind .. "s"
    pick("Log " .. kind, entities(dir), function(item, typed)
      local slug = item and item.slug or slugify(typed)
      vim.ui.select({ "done", "active", "queue", "dropped" }, { prompt = "Status" }, function(status)
        if not status then return end
        local function finish(rating)
          local path = create_entity(dir, slug, "media", { title = typed or item.display, type = kind, status = status })
          local updates = { status = status }
          if status == "active" then updates.started = today() end
          if status == "done" or status == "dropped" then updates.finished = today() end
          if tonumber(rating) then updates.rating = rating end
          set_frontmatter(path, updates)
          local verb = ({ done = "finished", active = "started", queue = "queued", dropped = "dropped" })[status]
          append_log(verb .. " [[" .. dir .. "/" .. slug .. "]]" .. (tonumber(rating) and (" " .. ("★"):rep(tonumber(rating))) or ""))
        end
        if status == "done" then vim.ui.input({ prompt = "Rating 1-5 (blank to skip): " }, finish) else finish(nil) end
      end)
    end)
  end)
end

vim.keymap.set('n', '<leader>nl', log_media, { desc = 'Log media' })
vim.keymap.set('n', '<leader>np', function() log_entity("people", "person", "person") end, { desc = 'Log person' })
vim.keymap.set('n', '<leader>nP', function() log_entity("places", "place", "place") end, { desc = 'Log place' })
for key, kind in pairs({ d = "daily", w = "weekly", m = "monthly", y = "yearly" }) do
  vim.keymap.set('n', '<leader>n' .. key, function() open_note(kind) end, { desc = 'Current ' .. kind .. ' note' })
  vim.keymap.set('n', '<leader>n' .. key:upper(), '<cmd>e ' .. vim.fn.fnameescape(wiki .. '/notes/' .. kind .. '/index.md') .. '<CR>',
    { desc = KINDS[kind].title .. ' index' })
end
vim.keymap.set('n', '<leader>ni', '<cmd>e ' .. vim.fn.fnameescape(wiki .. '/index.md') .. '<CR>', { desc = 'Wiki index' })
