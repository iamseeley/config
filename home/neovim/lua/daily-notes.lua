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

-- Render a template: {{key}} inline for strings; a line that is only {{key}} expands to a list
local function render_template(path, vars)
  path = vim.fn.expand(path)
  if vim.fn.filereadable(path) == 0 then return nil end
  local out = {}
  for _, line in ipairs(vim.fn.readfile(path)) do
    local key = line:match("^{{(%w+)}}$")
    if key and type(vars[key]) == "table" then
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

-- Pull today's +top3 tasks from taskwarrior
local function top3_lines()
  local out = vim.fn.system({ "task", "rc.verbose=nothing", "+top3", "status:pending", "export" })
  if vim.v.shell_error ~= 0 then return { "- " } end
  local ok, tasks = pcall(vim.json.decode, out)
  if not ok or type(tasks) ~= "table" or #tasks == 0 then return { "- " } end
  local lines = {}
  for _, t in ipairs(tasks) do
    table.insert(lines, "- " .. t.description)
  end
  return lines
end

local function open_daily_note()
  local date = os.date("%Y-%m-%d")
  local dir = vim.fn.expand("~/wiki/notes/daily")
  local daily_path = dir .. "/" .. date .. ".md"
  local index_path = dir .. "/index.md"

  vim.fn.mkdir(dir, "p")
  local file_exists = vim.fn.filereadable(daily_path) == 1

  if not file_exists then
    local lines = vim.fn.filereadable(index_path) == 1
      and vim.fn.readfile(index_path)
      or { "# Daily Notes", "" }

    local insert_pos = #lines + 1
    for i, line in ipairs(lines) do
      if line:match("^%- %[%[") then
        insert_pos = i
        break
      end
    end

    table.insert(lines, insert_pos, "- [[" .. date .. "]]")
    vim.fn.writefile(lines, index_path)
  end

  vim.cmd("edit " .. vim.fn.fnameescape(daily_path))

  if not file_exists then
    local vars = {
      date = date,
      longdate = os.date("%A, %B %d, %Y"),
      top3 = top3_lines(),
    }
    local content = render_template("~/wiki/templates/daily.md", vars)
      or { "# " .. date, "", "## Top 3", "- ", "", "## Notes", "", "", "## Log", "", "" }
    vim.api.nvim_buf_set_lines(0, 0, -1, false, content)
  end
end

vim.keymap.set('n', '<leader>nd', open_daily_note, { desc = 'Today daily note' })
vim.keymap.set('n', '<leader>nD', '<cmd>e ~/wiki/notes/daily/index.md<CR>', { desc = 'Daily notes index' })
vim.keymap.set('n', '<leader>nw', '<cmd>e ~/wiki/notes/weekly/index.md<CR>', { desc = 'Weekly notes' })
vim.keymap.set('n', '<leader>nm', '<cmd>e ~/wiki/notes/monthly/index.md<CR>', { desc = 'Monthly notes' })
vim.keymap.set('n', '<leader>ny', '<cmd>e ~/wiki/notes/yearly/index.md<CR>', { desc = 'Yearly notes' })
vim.keymap.set('n', '<leader>ni', '<cmd>e ~/wiki/index.md<CR>', { desc = 'Wiki index' })
