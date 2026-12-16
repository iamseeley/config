-- Notes in ~/wiki with obsidian.nvim: daily and weekly notes from ~/wiki/templates,
-- [[folder/slug]] links, backlinks and search.
local wiki = vim.fn.expand(vim.g.notes_wiki_dir or "~/wiki")
if vim.fn.isdirectory(wiki) == 0 then return end

require("obsidian").setup({
  legacy_commands = false,
  workspaces = { { name = "wiki", path = wiki } },
  frontmatter = { enabled = false }, -- notes keep the frontmatter their templates give them
  ui = { enable = false },           -- render-markdown draws the notes
  link = { format = "absolute" },    -- [[people/slug]]
  note_id_func = require("obsidian.builtin").title_id,
  daily_notes = { folder = "notes/daily", template = "daily.md", default_tags = {}, workdays_only = false },
  templates = {
    folder = "templates",
    substitutions = {
      longdate = function(ctx)
        local y, m, d = ctx.partial_note.id:match("^(%d+)-(%d+)-(%d+)$")
        return y and os.date("%A, %B %d, %Y", os.time({ year = y, month = m, day = d, hour = 12 }))
      end,
    },
  },
  -- a new note from a link starts from its folder's template: people/ -> person.md
  callbacks = {
    create_note = function(note)
      local rel = tostring(note.path or ""):match("^" .. vim.pesc(wiki) .. "/(.*)") or ""
      local template = rel:match("^people/") and "person" or rel:match("^places/") and "place"
        or rel:match("^media/") and "media" or rel:match("^notes/topics/") and "topic"
      if template and not note.template then note.template = template .. ".md" end
    end,
  },
})

-- This week's note, notes/weekly/<YYYY-Www>.md, from templates/weekly.md
local function this_week()
  local name = os.date("%G-W%V")
  local path = wiki .. "/notes/weekly/" .. name .. ".md"
  if vim.fn.filereadable(path) == 0 then
    require("obsidian.note").create({ id = name, verbatim = true, dir = vim.fs.dirname(path), template = "weekly.md" })
      :write({})
  end
  vim.cmd.edit(vim.fn.fnameescape(path))
end

vim.keymap.set("n", "<leader>nd", "<cmd>Obsidian today<CR>", { desc = "Today's note" })
vim.keymap.set("n", "<leader>nw", this_week, { desc = "This week's note" })
vim.keymap.set("n", "<leader>nf", "<cmd>Obsidian quick_switch<CR>", { desc = "Find a note" })
vim.keymap.set("n", "<leader>ng", "<cmd>Obsidian search<CR>", { desc = "Search notes" })
vim.keymap.set("n", "<leader>nb", "<cmd>Obsidian backlinks<CR>", { desc = "Links to this note" })
vim.keymap.set("n", "<leader>nn", "<cmd>Obsidian new_from_template<CR>", { desc = "New note from a template" })
