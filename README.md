# hr.vim

A thin reading-list sidebar over the [`hr`](https://github.com/) CLI, for
**Vim 8.1+ and Neovim**. Lists articles, opens them in the main window, and
maps a handful of keys to mark read/unread, favorite, alias, sync, and refresh.

Pure Vimscript — no Lua, no dependencies beyond the `hr` binary, one recent
enough to print `hr list --panel`. The panel shows the rows `hr list` prints:

```
[ F  ] 2026-06-04  matklad   CSS: unavoidable bad parts
[R B ] 2021-04-26  mcyoung   Move constructors in Rust: is it possible?
```

## Install

**lazy.nvim**

```lua
{ "isdg/hr.vim", cmd = { "Hr", "HrToggle", "HrStart" },
  keys = { { "<leader>r", "<Cmd>HrToggle<CR>", desc = "hr reading list" } } }
```

Local checkout while developing:

```lua
{ dir = "~/hr.vim", cmd = { "Hr", "HrStart" } }
```

**vim-plug**

```vim
Plug 'isdg/hr.vim'
```

**Built-in package (no manager)** — Vim or Neovim:

```sh
git clone https://github.com/isdg/hr.vim \
  ~/.vim/pack/plugins/start/hr.vim          # Vim
git clone https://github.com/isdg/hr.vim \
  ~/.config/nvim/pack/plugins/start/hr.vim  # Neovim
```

Then `:helptags ALL` (or `:Helptags`) once to index the docs.

## Usage

| Command | Action |
| --- | --- |
| `:Hr` / `:HrToggle` | toggle the sidebar (on open, closes other windows — feed only) |
| `:HrOpen` / `:HrClose` | open / close (leaves other windows untouched) |
| `:HrStart` | panel only — entry point for the `hr` CLI |
| `:HrRefresh` | re-fetch the list |
| `:HrSync` | `hr sync` then refresh |
| `:HrFilter [flags]` | scope the panel; no args reports, `clear` clears |
| `:HrView {view}` | switch to `recent`, `bookmarks` or `--fav` (again: back to the list) |

`:Hr`, `:HrToggle`, `:HrOpen` and `:HrStart` also take optional `hr list`
flags, or a date as `hr list` reads one (plc's `DD MM YY`, `- MM`, `3m..`),
that scope the panel:

```vim
:Hr --group books                  " one shelf
:HrStart --feed matklad,danluu     " one or more authors
:HrFilter --group sites --unread   " flags compose
:Hr - 09 .. - 11 --unread          " September to November, unread
:Hr -n 500                         " the 500 newest
:HrFilter clear                    " drop the scope
```

A lone `-` is a date, this month, so `clear` is what drops the scope.

The plugin doesn't interpret them — it appends them to `hr list --panel`, so
the CLI stays the only authority on what a flag means and nothing here needs
changing when `hr` grows a new one. A scoped panel shows the filter in its
buffer name (`hr://reading-list --group books`) so a narrow view can't be
mistaken for an empty vault.

From the shell, the `hrv` function (in isg's dotfiles, `zsh/fzf.zsh`) is a
thin wrapper over this: `hrv --group books` validates the flags against the
CLI, then launches `nvim -c "HrStart --group books"`.

Keys inside the sidebar:

| Key | Action |
| --- | --- |
| `<CR>`, `o` | open article |
| `r` | toggle read / unread |
| `u` | mark unread |
| `f` | toggle favorite |
| `a` | set alias (rename label) |
| `D` | delete article (tombstoned; no prompt) |
| `R` | switch list ↔ recent (views replace each other) |
| `F` | toggle favorites only (`--fav`) |
| `B` | switch list ↔ bookmarks (newest bookmark first) |
| `gr` / `s` | refresh / sync + refresh |
| `q` | close |
| `?` | help |

### Recent

A leading `recent` lists what you opened instead, newest open first, via
`hr recent` (the other flags still apply; a date bounds when opened):

```vim
:Hr recent
:HrStart recent 2w..
```

Opens are logged by a `BufReadPost *.md` autocmd that runs `hr opened` in
the background for files under a vault's `feeds/`. When lazy-loading, add
that event to the plugin spec so opens before the first `:Hr` count too:

```lua
{ "isdg/hr.vim", event = "BufReadPost *.md", cmd = { "Hr", "HrStart" } }
```

### Bookmarks

`:HrBookmark` saves the cursor as the article's reading place (`!` drops
it). Opening a bookmarked article puts you there directly, and
`:HrResume` opens the one you bookmarked last, from anywhere: continue
reading. The CLI keeps them, one per article, in an append-only log at
`~/.hr/<vault>/bookmarks.jsonl`. The bookmarked line carries a `B` sign
in the gutter, left of git's; rows show a `B`, and `B` in the panel
switches to the bookmarks view, newest bookmark first. Bind `<Plug>(HrBookmark)` and
`<Plug>(HrResume)` to keys of your choice.

## Configuration

| Variable | Default | Meaning |
| --- | --- | --- |
| `g:hr_binary` | `"hr"` | CLI name or path |
| `g:hr_vault` | `""` | vault dir; empty → `:cd` into the one `hr vault` names |
| `g:hr_side` | `"left"` | sidebar side (`left`/`right`) |
| `g:hr_width` | `60` | sidebar width in columns |
| `g:hr_show_read` | `1` | `1` = include read items, `0` = unread only |
| `g:hr_filter` | `[]` | extra `hr list` flags scoping the panel |
| `g:hr_track_opens` | `1` | log opened articles for `hr recent` |
| `g:hr_resume` | `1` | open articles at their bookmark |
| `g:hr_bookmark_sign` | `"B"` | gutter sign on the bookmarked line; `""` = none |
| `g:hr_bookmark_sign_priority` | `20` | its sign priority, left of git signs |

```lua
-- Neovim
vim.g.hr_width = 50
```

```vim
" Vim
let g:hr_width = 50
```

See `:help hr` for full documentation.

## Tests

`make test` runs `test/test_*.vim` under Vim and Neovim, each test
against a throwaway vault built with the real `hr` (`$HR_BIN`, else the
one on `PATH`).
