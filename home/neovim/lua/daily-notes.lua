vim.g.vimwiki_list = {
  {
    path = '~/wiki/',
    syntax = 'markdown',
    ext = '.md',
    template_path = '~/wiki/templates/',
    template_default = 'default',
    template_ext = '.md',
  }
}
vim.g.vimwiki_global_ext = 0

-- g:notes_wiki_dir / g:notes_data_dir override the paths (used for testing)
local wiki = vim.fn.expand(vim.g.notes_wiki_dir or "~/wiki")
local data_dir = vim.fn.expand(vim.g.notes_data_dir or "~/data")
local DASH = "—"

-- +next tasks as "- " lines, optionally within a taskwarrior context ("work", "off")
local function next_lines(context)
  local cmd = { "task", "rc.verbose=nothing", "+next", "status:pending" }
  if context then
    -- export ignores contexts, so apply the context's read filter directly
    local filter = vim.trim(vim.fn.system({ "task", "_get", "rc.context." .. context .. ".read" }))
    if filter ~= "" then
      table.insert(cmd, "(")
      vim.list_extend(cmd, vim.split(filter, "%s+"))
      table.insert(cmd, ")")
    end
  end
  table.insert(cmd, "export")
  local out = vim.fn.system(cmd)
  if vim.v.shell_error ~= 0 then return { "- " } end
  local ok, tasks = pcall(vim.json.decode, out)
  if not ok or type(tasks) ~= "table" or #tasks == 0 then return { "- " } end
  local lines = {}
  for _, t in ipairs(tasks) do
    table.insert(lines, "- " .. t.description)
  end
  return lines
end

-- Render a template: {{key}} inline for strings; a line that is only {{key}} expands to a
-- list; a line that is only {{next:<context>}} lists +next tasks in that context
local function render_template(path, vars)
  path = vim.fn.expand(path)
  if vim.fn.filereadable(path) == 0 then return nil end
  local out = {}
  for _, line in ipairs(vim.fn.readfile(path)) do
    local key = line:match("^{{(%w+)}}$")
    local context = line:match("^{{next:(%w+)}}$")
    if context then
      vim.list_extend(out, next_lines(context))
    elseif key and type(vars[key]) == "table" then
      vim.list_extend(out, vars[key])
    else
      line = line:gsub("{{(%w+)}}", function(k)
        local v = vars[k]
        return type(v) == "string" and v or ""
      end)
      table.insert(out, line)
    end
  end
  return out
end

-- All +next tasks, for templates that use {{top3}}
local function top3_lines() return next_lines(nil) end

-- ~/data/*.json is written by notes-sync (schemas in notes_sync.py); each file
-- is decoded once and re-read only when it changes on disk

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
local function signed_money(n) return (n >= 0 and "+" or "") .. money(n) end
local function avg(list)
  if #list == 0 then return nil end
  local sum = 0
  for _, v in ipairs(list) do sum = sum + v end
  return sum / #list
end
local function pretty(type_key)
  local s = (type_key or "other"):gsub("_", " ")
  return (s:gsub("^%l", string.upper))
end
local function ranked(tbl, fmt, sep)
  local keys = vim.tbl_keys(tbl)
  table.sort(keys, function(a, b) return tbl[a] > tbl[b] end)
  local parts = {}
  for _, k in ipairs(keys) do table.insert(parts, k .. " " .. fmt(tbl[k])) end
  return #parts > 0 and table.concat(parts, sep or " · ") or nil
end

local function summarize(from, to)
  local s = { weights = {}, sleep = {}, score = {}, rhr = {}, tags = {}, hours = 0,
    types = {}, miles = {}, acts = {}, training = 0,
    done = 0, highlight = {}, projects = {}, commits = 0, repos = {}, posts = 0 }

  local garmin = data("garmin_daily")
  local dates = vim.tbl_keys(garmin)
  table.sort(dates)
  for _, d in ipairs(dates) do
    if in_range(d, from, to) then
      local g = garmin[d]
      if g.weight_lb then table.insert(s.weights, g.weight_lb) end
      if g.sleep_hours then table.insert(s.sleep, g.sleep_hours) end
      if g.sleep_score then table.insert(s.score, g.sleep_score) end
      if g.resting_hr then table.insert(s.rhr, g.resting_hr) end
    end
  end

  for _, a in ipairs(data("garmin_activities")) do
    if in_range(a.date, from, to) then
      local name = pretty(a.type)
      s.types[name] = (s.types[name] or 0) + 1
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
    if in_range(d, from, to) then
      s.done = s.done + (t.done or 0)
      for project, n in pairs(t.highlight or {}) do
        s.highlight[project] = (s.highlight[project] or 0) + n
      end
      for project, n in pairs(t.projects or {}) do
        s.projects[project] = (s.projects[project] or 0) + n
      end
    end
  end

  local anki = data("anki")
  if next(anki) then
    s.anki = { reviews = 0, new = 0, minutes = 0, days = 0 }
    for d, v in pairs(anki) do
      if in_range(d, from, to) and v.reviews > 0 then
        s.anki.reviews = s.anki.reviews + v.reviews
        s.anki.new = s.anki.new + (v.new or 0)
        s.anki.minutes = s.anki.minutes + (v.minutes or 0)
        s.anki.days = s.anki.days + 1
      end
    end
  end

  s.counts = {}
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

  -- Stars: latest snapshot on or before `to` minus the one before `from`
  -- (or the first snapshot in the range when there is none before)
  local stars = data("gh_stars")
  local snaps = vim.tbl_keys(stars)
  table.sort(snaps)
  local before, last
  for _, d in ipairs(snaps) do
    if d < from then before = d end
    if d <= to then last = d end
    if not before and in_range(d, from, to) then before = d end
  end
  if before and last and before ~= last then
    s.stars = {}
    for repo, n in pairs(stars[last]) do
      s.stars[repo] = n - (stars[before][repo] or n)
    end
  end

  -- Money: whole months inside the range, balances from the last of them
  local ledger = data("hledger")
  local income, expenses, last_month = 0, 0, nil
  for m, v in pairs(ledger.months or {}) do
    if in_range(m, from:sub(1, 7), to:sub(1, 7)) then
      income = income + (v.income or 0)
      expenses = expenses + (v.expenses or 0)
    end
  end
  for m in pairs(ledger.balances or {}) do
    if m <= to:sub(1, 7) and (not last_month or m > last_month) then last_month = m end
  end
  -- a count from a source with no file at all is unknown, not zero
  if next(data("tasks")) == nil then s.done = nil end
  if next(data("posts")) == nil then s.posts = nil end
  if income > 0 then s.savings = (income - expenses) / income end
  s.balances = last_month and ledger.balances[last_month] or nil
  s.week = (ledger.weeks or {})[from] -- only a weekly note's `from` is a Monday

  -- net worth change is measured from the month-end before the range
  local nw, prev_nw = ledger.networth or {}, nil
  local months = vim.tbl_keys(nw)
  table.sort(months)
  for _, m in ipairs(months) do
    if m < from:sub(1, 7) then prev_nw = nw[m] end
    if m <= to:sub(1, 7) then s.networth = nw[m] end
  end
  if prev_nw and s.networth then s.networth_delta = s.networth - prev_nw end
  return s
end

local function with_highlight(counts)
  local r = ranked(counts or {}, tostring)
  return r and (" (" .. r .. ")") or ""
end

-- Scores the week starting `monday` against the targets in cycle.json
local function scorecard(s, monday)
  local c = data("cycle")
  if not c.start then return nil end
  local start_monday = shift(c.start, -((tonumber(os.date("%w", to_time(c.start))) + 6) % 7))
  local week = math.floor((to_time(monday) - to_time(start_monday)) / (7 * 86400) + 0.5) + 1
  if week < 1 or week > (c.weeks or 12) then return nil end
  local parts, met, total = {}, 0, 0
  local function score(label, actual, target, fmt)
    total = total + 1
    if actual >= target then met = met + 1 end
    table.insert(parts, label .. " " .. fmt(actual) .. "/" .. target)
  end
  local goals = vim.tbl_keys(c.hours or {})
  table.sort(goals)
  for _, goal in ipairs(goals) do
    score(goal, s.tags[goal] or 0, c.hours[goal], function(h) return f1(h) end)
    parts[#parts] = parts[#parts] .. "h"
  end
  local projects = vim.tbl_keys(c.tasks or {})
  table.sort(projects)
  for _, prefix in ipairs(projects) do
    local n = 0
    for project, count in pairs(s.projects) do
      if project == prefix or project:sub(1, #prefix + 1) == prefix .. "." then n = n + count end
    end
    score(prefix, n, c.tasks[prefix], tostring)
  end
  -- days in the week that have an entry in <name>.json, e.g. anki
  local day_targets = vim.tbl_keys(c.days or {})
  table.sort(day_targets)
  for _, name in ipairs(day_targets) do
    local n = 0
    for d in pairs(data(name)) do if in_range(d, monday, shift(monday, 6)) then n = n + 1 end end
    score(name .. " days", n, c.days[name], tostring)
  end
  local names = vim.tbl_keys(c.counts or {})
  table.sort(names)
  for _, name in ipairs(names) do
    score(name, s.counts[name] or 0, c.counts[name], tostring)
  end
  -- activity targets: { count = n, types = {...}, exclude = {...} }, both lists optional
  local acts = vim.tbl_keys(c.activities or {})
  table.sort(acts)
  for _, label in ipairs(acts) do
    local t, n = c.activities[label], 0
    for _, a in ipairs(s.acts) do
      if (not t.types or vim.tbl_contains(t.types, a.type))
        and not vim.tbl_contains(t.exclude or {}, a.type) then n = n + 1 end
    end
    score(label, n, t.count or 0, tostring)
  end
  if total == 0 then return nil end
  return string.format("cycle %s week %d/%d · %s · %d/%d met", c.number or "", week,
    c.weeks or 12, table.concat(parts, " · "), met, total)
end

local function anki_line(s)
  local a = s.anki
  if not a then return nil end
  if a.reviews == 0 then return "no reviews" end
  return commas(a.reviews) .. " reviews on " .. a.days .. (a.days == 1 and " day" or " days")
    .. " (" .. commas(a.new) .. " new) · " .. hm(a.minutes / 60)
end

local function line(label, value) return "- " .. label .. ": " .. (value or DASH) end

local function money_lines(s)
  return {
    line("Savings rate", s.savings and string.format("%d%%", math.floor(s.savings * 100 + 0.5))),
    line("Balances", s.balances and ranked(s.balances, money)),
    line("Net worth", s.networth and (money(s.networth)
      .. (s.networth_delta and (" (" .. signed_money(s.networth_delta) .. ")") or ""))),
  }
end

-- People, places and media come from wiki.json (notes-sync's wiki source)
local function ename(key, e) return e.name or e.title or key:match("[^/]+$") end
local function stars(r) return tonumber(r) and (" " .. string.rep("★", tonumber(r))) or "" end
local function count_in(dates, from, to)
  local n = 0
  for _, d in ipairs(dates or {}) do if in_range(d, from, to) then n = n + 1 end end
  return n
end

-- Birthdays in the week from `date`, and people past their contact_every
local function people_due(date)
  local w = data("wiki")
  if not w.people then return nil, nil end
  local bdays, overdue = {}, {}
  for key, p in pairs(w.people) do
    local md = type(p.birthday) == "string" and p.birthday:match("^%d+%-(%d%d%-%d%d)")
    for i = 0, 7 do
      local d = shift(date, i)
      if md and d:sub(6) == md then
        local when = i == 0 and "today" or i == 1 and "tomorrow" or os.date("%b %d", to_time(d)) .. " (in " .. i .. " days)"
        table.insert(bdays, { i, ename(key, p) .. " " .. when })
        break
      end
    end
    local every, last = tonumber(p.contact_every), p.met
    for _, d in ipairs(p.linked or {}) do
      if d <= date and (not last or d > last) then last = d end
    end
    if every and type(last) == "string" then
      local since = math.floor((to_time(date) - to_time(last)) / 86400 + 0.5)
      if since >= every then table.insert(overdue, { since / every, ename(key, p) .. " (" .. since .. "d, every " .. every .. ")" }) end
    end
  end
  local function join(list, max)
    table.sort(list, function(a, b) return a[1] < b[1] end)
    local out = {}
    for i, x in ipairs(list) do if i <= max then table.insert(out, x[2]) end end
    return #out > 0 and table.concat(out, " · ") or "none"
  end
  -- most overdue first
  for _, o in ipairs(overdue) do o[1] = -o[1] end
  return join(bdays, 10), join(overdue, 5)
end

-- People, places and media lines for a weekly, monthly or yearly note
local function entity_lines(kind, from, to)
  local w = data("wiki")
  if not w.people then return {} end
  local lines = {}
  local function add(label, value) table.insert(lines, line(label, value)) end
  local function ranked_names(group, field_sets, max)
    local counts, names = {}, {}
    for key, e in pairs(w[group] or {}) do
      local days = {}
      for _, field in ipairs(field_sets) do
        for _, d in ipairs(e[field] or {}) do if in_range(d, from, to) then days[d] = true end end
      end
      local n = vim.tbl_count(days)
      if n > 0 then counts[ename(key, e)] = n; table.insert(names, ename(key, e)) end
    end
    table.sort(names, function(a, b) return counts[a] > counts[b] or (counts[a] == counts[b] and a < b) end)
    local out = {}
    for i, n in ipairs(names) do if i <= max then table.insert(out, n .. (counts[n] > 1 and (" ×" .. counts[n]) or "")) end end
    return #names, #out > 0 and table.concat(out, " · ") or "none"
  end

  local seen, people = ranked_names("people", { "linked" }, kind == "yearly" and 8 or 6)
  add("People", kind == "yearly" and (seen .. " seen · " .. people) or people)
  local _, places = ranked_names("places", { "linked", "visits" }, 6)
  add("Places", places)

  local finished, sources, by_type = {}, {}, {}
  for key, m in pairs(w.media or {}) do
    if m.status == "done" and type(m.finished) == "string" and in_range(m.finished, from, to) then
      table.insert(finished, { m.finished, ename(key, m) .. stars(m.rating), m })
      sources[m.source or "?"] = (sources[m.source or "?"] or 0) + 1
      by_type[m.type or "?"] = (by_type[m.type or "?"] or 0) + 1
    end
  end
  table.sort(finished, function(a, b) return a[1] < b[1] end)
  local titles = {}
  for _, f in ipairs(finished) do table.insert(titles, f[2]) end
  if kind == "yearly" then
    add("Media finished", #finished > 0 and (#finished .. " · " .. ranked(by_type, tostring)) or "none")
    local top = {}
    for _, f in ipairs(finished) do if tonumber(f[3].rating) == 5 then table.insert(top, ename("", f[3])) end end
    add("Top rated", #top > 0 and table.concat(top, " · ") or "none")
    local trips = {}
    for key, p in pairs(w.places or {}) do
      if p.type == "trip" and type(p.start) == "string" and in_range(p.start, from, to) then table.insert(trips, ename(key, p)) end
    end
    table.sort(trips)
    add("Trips", #trips > 0 and table.concat(trips, " · ") or "none")
  else
    add("Media finished", #titles > 0 and table.concat(titles, " · ") or "none")
  end
  if #finished > 0 then
    local chosen = sources.chosen or 0
    add("Media source", ranked(sources, tostring) .. " (" .. math.floor(chosen / #finished * 100 + 0.5) .. "% chosen)")
  end

  if kind == "weekly" then
    local _, overdue = people_due(to < os.date("%Y-%m-%d") and to or os.date("%Y-%m-%d"))
    add("Reach out", overdue)
  end
  if kind == "monthly" then
    local new = {}
    for key, p in pairs(w.places or {}) do
      local first = p.first_visit
      for _, f in ipairs({ "linked", "visits" }) do
        if p[f] and p[f][1] and (not first or p[f][1] < first) then first = p[f][1] end
      end
      if type(first) == "string" and in_range(first, from, to) then table.insert(new, ename(key, p)) end
    end
    table.sort(new)
    add("New places", #new > 0 and table.concat(new, " · ") or "none")
  end
  return lines
end

-- Daily note dated `date` covers yesterday; weight prefers this morning's weigh-in
local function auto_daily(date)
  local y = shift(date, -1)
  local g, gy = data("garmin_daily")[date] or {}, data("garmin_daily")[y] or {}
  local weight = g.weight_lb and (f1(g.weight_lb) .. " lb")
    or gy.weight_lb and (f1(gy.weight_lb) .. " lb (yesterday)")
  local acts = {}
  for _, a in ipairs(data("garmin_activities")) do
    if a.date == y then
      local s = pretty(a.type) .. " " .. hm((a.duration_min or 0) / 60)
      if (a.distance_mi or 0) > 0 then
        s = s .. ", " .. f1(a.distance_mi) .. " mi, " .. commas(a.elevation_ft or 0) .. " ft"
      end
      table.insert(acts, s)
    end
  end
  local tags = data("timew")[y]
  local tasks = data("tasks")[y]
  local cal, events = data("calendar"), {}
  for _, e in ipairs(cal[date] or {}) do
    table.insert(events, (e.all_day and "all day" or e.start) .. " " .. e.title)
  end
  local bdays, overdue = people_due(date)
  return {
    line("Today", #events > 0 and table.concat(events, " · ")
      or next(cal) and "nothing scheduled" or nil),
    line("Birthdays", bdays),
    line("Reach out", overdue),
    line("Sleep", gy.sleep_hours and (hm(gy.sleep_hours)
      .. (gy.sleep_score and (" · score " .. gy.sleep_score) or ""))),
    line("Resting HR", gy.resting_hr and (gy.resting_hr .. " bpm"
      .. (gy.hrv_avg and (" · HRV " .. gy.hrv_avg .. " ms") or "")
      .. (gy.hrv_status and (" (" .. gy.hrv_status:lower() .. ")") or ""))),
    line("Weight", weight),
    line("Steps", gy.steps and (commas(gy.steps)
      .. (gy.body_battery_high and (" · body battery " .. gy.body_battery_low .. "–" .. gy.body_battery_high) or ""))),
    line("Activities", #acts > 0 and table.concat(acts, "; ") or nil),
    line("Time", tags and ranked(tags, function(h) return f1(h) .. "h" end)),
    line("Tasks done", tasks and (tasks.done .. with_highlight(tasks.highlight))),
    line("Anki", next(data("anki")) and (function()
      local a = data("anki")[y]
      if not a then return "no reviews" end
      return a.reviews .. " reviews" .. (a.new > 0 and (" (" .. a.new .. " new)") or "")
        .. " · " .. hm(a.minutes / 60)
    end)() or nil),
  }
end

local function auto_period(kind, from, to)
  local s = summarize(from, to)
  local lines = {}
  local function add(label, value) table.insert(lines, line(label, value)) end

  local time = ranked(s.tags, function(h) return f1(h) .. "h" end)
  local w1, wn = s.weights[1], s.weights[#s.weights]
  local commits = s.commits > 0 and (commas(s.commits)
    .. " (" .. ranked(s.repos, tostring, ", ") .. ")") or nil

  if kind == "yearly" then
    add("Weight", w1 and (f1(w1) .. " → " .. f1(wn) .. " lb (" .. signed(wn - w1) .. ")"))
    add("Sessions", ranked(s.types, tostring))
    add("Distance", ranked(s.miles, function(m) return commas(m) .. " mi" end))
    add("Training", s.training > 0 and (commas(s.training) .. "h") or nil)
    add("Hours", ranked(s.tags, function(h) return commas(h) .. "h" end))
    add("Anki", anki_line(s))
    add("Posts", s.posts and tostring(s.posts))
    add("Commits", commits)
    local money_ = money_lines(s)
    vim.list_extend(lines, { money_[1], money_[3] })
    vim.list_extend(lines, entity_lines(kind, from, to))
    return lines
  end

  local card = kind == "weekly" and scorecard(s, from)
  if card then add("Scorecard", card) end
  add("Time", time and (time .. " (total " .. f1(s.hours) .. "h)"))
  add("Tasks done", s.done and s.done .. with_highlight(s.highlight))
  add("Anki", anki_line(s))
  if kind == "weekly" then
    local prev = summarize(shift(from, -7), shift(from, -1))
    local this_avg, prev_avg = avg(s.weights), avg(prev.weights)
    add("Weight", this_avg and ("avg " .. f1(this_avg) .. " lb"
      .. (prev_avg and (" (" .. signed(this_avg - prev_avg) .. " vs last week)") or "")))
  else
    add("Weight", w1 and (f1(w1) .. " → " .. f1(wn) .. " lb (" .. signed(wn - w1) .. ")"))
  end
  local sleep, score, rhr = avg(s.sleep), avg(s.score), avg(s.rhr)
  add("Sleep", sleep and ("avg " .. hm(sleep) .. (score and (" · score " .. math.floor(score + 0.5)) or "")))
  add("Resting HR", rhr and ("avg " .. math.floor(rhr + 0.5) .. " bpm"))
  add("Sessions", ranked(s.types, tostring))
  add("Distance", ranked(s.miles, function(m) return f1(m) .. " mi" end))
  add("Training", s.training > 0 and hm(s.training) or nil)
  add("Commits", commits)
  add("Posts", s.posts and tostring(s.posts))
  add("Stars", s.stars and ranked(s.stars, function(n) return (n >= 0 and "+" or "") .. n end))
  if kind == "weekly" then
    add("Saved", s.week and (signed_money(s.week.income - s.week.expenses)
      .. " (in " .. money(s.week.income) .. ", out " .. money(s.week.expenses) .. ")"))
  end
  if kind == "monthly" then vim.list_extend(lines, money_lines(s)) end
  vim.list_extend(lines, entity_lines(kind, from, to))
  return lines
end

local KINDS = {
  daily = { fmt = "%Y-%m-%d", pattern = "^%d%d%d%d%-%d%d%-%d%d$", title = "Daily Notes" },
  weekly = { fmt = "%G-W%V", pattern = "^%d%d%d%d%-W%d%d$", title = "Weekly Notes" },
  monthly = { fmt = "%Y-%m", pattern = "^%d%d%d%d%-%d%d$", title = "Monthly Notes" },
  yearly = { fmt = "%Y", pattern = "^%d%d%d%d$", title = "Yearly Notes" },
}

-- First and last date a note covers; a yearly note stops at yesterday (YTD)
local function period(kind, name)
  if kind == "daily" then return name, name end
  if kind == "weekly" then
    local y, w = name:match("(%d+)%-W(%d+)")
    y, w = tonumber(y), tonumber(w)
    local jan4 = os.time({ year = y, month = 1, day = 4, hour = 12 })
    local monday = jan4 + ((w - 1) * 7 - (tonumber(os.date("%w", jan4)) + 6) % 7) * 86400
    local from = os.date("%Y-%m-%d", monday)
    return from, shift(from, 6)
  end
  if kind == "monthly" then
    local y, m = name:match("(%d+)-(%d+)")
    return name .. "-01", os.date("%Y-%m-%d", os.time({ year = tonumber(y), month = tonumber(m) + 1, day = 0, hour = 12 }))
  end
  local yesterday = shift(os.date("%Y-%m-%d"), -1)
  local last = name .. "-12-31"
  return name .. "-01-01", yesterday < last and yesterday or last
end

local function auto_lines(kind, name)
  if kind == "daily" then return auto_daily(name) end
  local from, to = period(kind, name)
  return auto_period(kind, from, to)
end

-- An auto block is live while its period runs. After the period ends and a
-- sync has run, the next refresh marks it `<!-- auto:end final -->` and it is
-- never regenerated: ~/data keeps ~400 days, so the note is the record.
-- Opening the daily note finalizes recently ended notes.

local function note_of(path)
  local kind, name = path:match("/notes/(%a+)/([^/]+)%.md$")
  if kind and KINDS[kind] and name:match(KINDS[kind].pattern) then return kind, name end
end

-- A period's data is complete once a sync has run on a later day
local function complete(kind, name)
  local last_day = kind == "yearly" and name .. "-12-31" or select(2, period(kind, name))
  local synced
  for _, s in pairs(data("last_sync")) do
    if type(s) == "table" and s.ok and s.at and (not synced or s.at > synced) then synced = s.at end
  end
  return synced ~= nil and synced:sub(1, 10) > last_day
end

local function auto_block(lines)
  local first
  for i, l in ipairs(lines) do
    if not first and l:match("^<!%-%- auto:start %-%->") then
      first = i
    elseif first and l:match("^<!%-%- auto:end") then
      return first, i, l:find("final", 1, true) ~= nil
    end
  end
end

-- The lines that replace everything after the start marker through the end
-- marker, or nil to leave the note alone. `force` regenerates a final block.
local function new_block(lines, kind, name, force)
  local first, last, final = auto_block(lines)
  if not first or (final and not force) then return nil end
  local block = auto_lines(kind, name)
  table.insert(block, (final or complete(kind, name)) and "<!-- auto:end final -->" or "<!-- auto:end -->")
  if vim.deep_equal(block, vim.list_slice(lines, first + 1, last)) then return nil end
  return first, last, block
end

-- Saves only if the buffer had no unsaved edits
local function refresh_buffer(buf, force)
  local kind, name = note_of(vim.api.nvim_buf_get_name(buf))
  if not kind then return end
  local was_modified = vim.bo[buf].modified
  local first, last, block = new_block(vim.api.nvim_buf_get_lines(buf, 0, -1, false), kind, name, force)
  if not first then return end
  vim.api.nvim_buf_set_lines(buf, first, last, false, block)
  if not was_modified then
    vim.api.nvim_buf_call(buf, function() vim.cmd("silent write") end)
  end
end

local function refresh_file(kind, name)
  local path = wiki .. "/notes/" .. kind .. "/" .. name .. ".md"
  if vim.fn.filereadable(path) == 0 then return end
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
    if not vim.bo[buf].modified then refresh_buffer(buf) end
    return
  end
  local lines = vim.fn.readfile(path)
  local first, last, block = new_block(lines, kind, name)
  if not first then return end
  local out = vim.list_slice(lines, 1, first)
  vim.list_extend(out, block)
  vim.list_extend(out, vim.list_slice(lines, last + 1))
  vim.fn.writefile(out, path)
end

local function finalize_recent()
  local today = os.date("%Y-%m-%d")
  local t = to_time(today)
  for i = 1, 7 do refresh_file("daily", shift(today, -i)) end
  for i = 1, 2 do refresh_file("weekly", os.date("%G-W%V", t - i * 7 * 86400)) end
  refresh_file("monthly", shift(today:sub(1, 8) .. "01", -1):sub(1, 7))
  refresh_file("yearly", tostring(tonumber(today:sub(1, 4)) - 1))
end

local function add_to_index(kind, name)
  local index_path = wiki .. "/notes/" .. kind .. "/index.md"
  local lines = vim.fn.filereadable(index_path) == 1
    and vim.fn.readfile(index_path)
    or { "# " .. KINDS[kind].title, "" }
  local link = "[[" .. name .. "]]"
  for _, l in ipairs(lines) do
    if l:find(link, 1, true) then return end
  end
  local insert_pos = #lines + 1
  for i, l in ipairs(lines) do
    if l:match("^%- %[%[") then
      insert_pos = i
      break
    end
  end
  table.insert(lines, insert_pos, "- " .. link)
  vim.fn.writefile(lines, index_path)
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
    date = name,
    title = name,
    longdate = os.date("%A, %B %d, %Y", to_time(from)),
    period = os.date("%b %d", to_time(from)) .. " – " .. os.date("%b %d, %Y", to_time(to)),
    top3 = kind == "daily" and top3_lines() or nil,
    auto = auto_lines(kind, name),
  }
  local content = render_template(wiki .. "/templates/" .. kind .. ".md", vars)
    or vim.list_extend({ "# " .. name, "", "## Auto", "<!-- auto:start -->" },
      vim.list_extend(vars.auto, { "<!-- auto:end -->", "" }))
  vim.fn.writefile(content, path)
  return path, true
end

local function open_note(kind)
  local path, created = create_note(kind, os.date(KINDS[kind].fmt))
  vim.cmd("edit " .. vim.fn.fnameescape(path))
  if kind == "daily" then finalize_recent() end
  if not created then refresh_buffer(0) end -- covers a buffer that was already loaded
end

vim.api.nvim_create_user_command("NotesToday", function() open_note("daily") end,
  { desc = "Open today's daily note" })

vim.api.nvim_create_user_command("NotesRefreshAuto", function(opts)
  if not note_of(vim.api.nvim_buf_get_name(0)) then
    vim.notify("Not a daily/weekly/monthly/yearly note", vim.log.levels.WARN)
    return
  end
  local first, _, final = auto_block(vim.api.nvim_buf_get_lines(0, 0, -1, false))
  if not first then
    vim.notify("No <!-- auto:start --> / <!-- auto:end --> markers in this note", vim.log.levels.WARN)
  elseif final and not opts.bang then
    vim.notify("This note is final; :NotesRefreshAuto! regenerates it anyway", vim.log.levels.INFO)
  else
    refresh_buffer(0, opts.bang)
  end
end, { bang = true, desc = "Refresh the auto section" })

vim.api.nvim_create_autocmd("BufReadPost", {
  pattern = wiki .. "/notes/*/*.md",
  callback = function(ev) refresh_buffer(ev.buf) end,
})

---------------------------------------------------------------------------
-- Quick capture: link people, places and media into today's Log. Entity notes
-- are people/<slug>.md, places/<slug>.md and media/<type>s/<slug>.md with YAML
-- frontmatter; templates live in ~/wiki/templates.
---------------------------------------------------------------------------

local function slugify(text)
  return (text:lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", ""))
end

-- Frontmatter as raw "key: value" strings; nested YAML is left alone
local function frontmatter(lines)
  local fm, last = {}, nil
  if lines[1] ~= "---" then return fm, nil end
  for i = 2, #lines do
    if lines[i] == "---" then last = i break end
    local k, v = lines[i]:match("^([%w_]+):%s*(.-)%s*$")
    if k then fm[k] = { value = v, line = i } end
  end
  return fm, last
end

-- Sets frontmatter keys in place (adding missing ones); never touches the body
local function set_frontmatter(path, updates)
  local lines = vim.fn.readfile(path)
  local fm, last = frontmatter(lines)
  if not last then return end
  for k, v in pairs(updates) do
    if fm[k] then
      lines[fm[k].line] = k .. ": " .. v
    else
      table.insert(lines, last, k .. ": " .. v)
      last = last + 1
    end
  end
  vim.fn.writefile(lines, path)
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) and not vim.bo[buf].modified then
    vim.api.nvim_buf_call(buf, function() vim.cmd("silent edit!") end)
  end
end

-- Creates <dir>/<slug>.md from a template unless it exists; returns its path
local function create_entity(dir, slug, template, vars)
  local path = wiki .. "/" .. dir .. "/" .. slug .. ".md"
  if vim.fn.filereadable(path) == 0 then
    vim.fn.mkdir(wiki .. "/" .. dir, "p")
    vim.fn.writefile(render_template(wiki .. "/templates/" .. template .. ".md", vars)
      or { "# " .. (vars.name or vars.title) }, path)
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
    return vim.ui.select(items, { prompt = title, format_item = function(i) return i.display end },
      function(item)
        if not item then return end
        if item.slug then return on_done(item, nil) end
        vim.ui.input({ prompt = "Name: " }, function(name)
          if name and name ~= "" then on_done(nil, name) end
        end)
      end)
  end
  local finders, conf = require("telescope.finders"), require("telescope.config").values
  local actions, state = require("telescope.actions"), require("telescope.actions.state")
  pickers.new({}, {
    prompt_title = title .. " (Enter on no match creates it)",
    finder = finders.new_table({ results = items, entry_maker = function(i)
      return { value = i, display = i.display, ordinal = i.display }
    end }),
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

-- Appends a line to today's daily note (creating it), at the end of the Log
local function append_log(text)
  local path = create_note("daily", os.date("%Y-%m-%d"))
  local entry = "- " .. os.date("%H:%M") .. " " .. text
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local n = #lines
    while n > 0 and lines[n] == "" do n = n - 1 end
    vim.api.nvim_buf_set_lines(buf, n, -1, false, { entry })
    if vim.api.nvim_get_current_buf() == buf then
      vim.api.nvim_win_set_cursor(0, { n + 1, #entry })
    end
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
    if not item then create_entity(dir, slug, template, { name = typed, date = os.date("%Y-%m-%d") }) end
    append_log("[[" .. dir .. "/" .. slug .. "]] ")
    if vim.api.nvim_buf_get_name(0):match("/notes/daily/") then vim.cmd("startinsert!") end
  end)
end

local MEDIA = { "book", "film", "show", "paper", "podcast", "course" }
local STATUS = { done = "finished", active = "started", queue = "queued", dropped = "dropped" }

-- <leader>nl: log media; creates or updates its note and adds a Log line
local function log_media()
  vim.ui.select(MEDIA, { prompt = "Type" }, function(kind)
    if not kind then return end
    local dir = "media/" .. kind .. "s"
    pick("Log " .. kind, entities(dir), function(item, typed)
      local slug = item and item.slug or slugify(typed)
      vim.ui.select({ "done", "active", "queue", "dropped" }, { prompt = "Status" }, function(status)
        if not status then return end
        local today = os.date("%Y-%m-%d")
        local function finish(rating, source)
          local path = create_entity(dir, slug, "media", {
            title = typed or item.display, type = kind, status = status, source = source,
          })
          local updates = { status = status }
          if status == "active" then updates.started = today end
          if status == "done" or status == "dropped" then updates.finished = today end
          if rating and rating ~= "" then updates.rating = rating end
          if source then updates.source = source end
          set_frontmatter(path, updates)
          local stars = rating and tonumber(rating) and (" " .. string.rep("★", tonumber(rating))) or ""
          append_log(STATUS[status] .. " [[" .. dir .. "/" .. slug .. "]]" .. stars)
        end
        local function ask_source(rating)
          if item then return finish(rating, nil) end -- keep the source it was added with
          vim.ui.select({ "chosen", "recommended", "algorithm" }, { prompt = "Source" },
            function(source) finish(rating, source) end)
        end
        if status == "done" then
          vim.ui.input({ prompt = "Rating 1-5 (blank to skip): " }, ask_source)
        else
          ask_source(nil)
        end
      end)
    end)
  end)
end

vim.keymap.set('n', '<leader>nl', log_media, { desc = 'Log media' })
vim.keymap.set('n', '<leader>np', function() log_entity("people", "person", "person") end, { desc = 'Log person' })
vim.keymap.set('n', '<leader>nP', function() log_entity("places", "place", "place") end, { desc = 'Log place' })

for key, kind in pairs({ d = "daily", w = "weekly", m = "monthly", y = "yearly" }) do
  vim.keymap.set('n', '<leader>n' .. key, function() open_note(kind) end, { desc = 'Current ' .. kind .. ' note' })
  vim.keymap.set('n', '<leader>n' .. key:upper(),
    '<cmd>e ' .. vim.fn.fnameescape(wiki .. '/notes/' .. kind .. '/index.md') .. '<CR>',
    { desc = KINDS[kind].title .. ' index' })
end
vim.keymap.set('n', '<leader>ni', '<cmd>e ~/wiki/index.md<CR>', { desc = 'Wiki index' })
