" ============================================================
"                          hr.vim — autoload
" ============================================================
" Implementation of the reading-list sidebar. Portable Vimscript:
" relies only on functions present in both Vim 8.1+ and Neovim
" (win_getid, win_id2win, getwininfo, json_decode, setbufline, ...).
"
" Buffer-local keys (active only in the sidebar):
"   <CR>/o open   r read   u unread   f fav   a alias
"   R list/recent   F favorites only   B bookmarks
"   gr refresh   s sync   q close   ? help

" A panel as `hr list --panel` prints it: the rows the buffer shows, and
" beside each, at the same index, its path, feed, sort time and read state.
let s:columns = ['rows', 'paths', 'feeds', 'times', 'read']
let s:no_panel = {'feed_width': 4, 'rows': [], 'paths': [], 'feeds': [],
      \ 'times': [], 'read': []}

let s:state = {'winid': -1, 'bufnr': -1, 'prev_winid': -1,
      \ 'panel': deepcopy(s:no_panel)}

" ── helpers ────────────────────────────────────────────────

function! s:is_open() abort
  return s:state.winid > 0 && win_id2win(s:state.winid) != 0
endfunction

function! s:truthy(v) abort
  " json_decode yields v:true/v:false; treat both those and 1/0 uniformly.
  return type(a:v) == v:t_bool ? a:v is v:true : (!empty(a:v) && a:v != 0)
endfunction

" The vault hr would use from here, asked of the CLI so the panel follows
" the current directory, $HR_VAULT and hr's .hrrc exactly as hr does.
function! s:resolve_vault() abort
  if !empty(g:hr_vault)
    return g:hr_vault
  endif
  let l:out = systemlist(shellescape(g:hr_binary) . ' vault')
  return v:shell_error == 0 && !empty(l:out) ? l:out[0] : ''
endfunction

" Only pass -C when the vault is configured explicitly; otherwise we cd into
" it instead (see hr#open), so the CLI finds it itself.
function! s:base_cmd() abort
  let l:cmd = [g:hr_binary]
  if !empty(g:hr_vault)
    call extend(l:cmd, ['-C', g:hr_vault])
  endif
  return l:cmd
endfunction

" Returns [ok, output], the output being the error on non-zero exit.
" When a:input is given (non-empty string), it is fed to the CLI on stdin.
function! s:capture(args, ...) abort
  let l:cmd = join(map(s:base_cmd() + a:args, 'shellescape(v:val)'), ' ')
  let l:out = (a:0 >= 1) ? system(l:cmd, a:1) : system(l:cmd)
  return [v:shell_error == 0, l:out]
endfunction

" s:capture that shows an error and returns [0, ''] on non-zero exit.
function! s:run(args, ...) abort
  let [l:ok, l:out] = call('s:capture', [a:args] + a:000)
  if !l:ok
    echohl ErrorMsg
    echomsg 'hr: ' . substitute(l:out, '\n', ' ', 'g')
    echohl NONE
    return [0, '']
  endif
  return [1, l:out]
endfunction

" ── filter ─────────────────────────────────────────────────
" g:hr_filter holds extra `hr list` flags scoping the panel, e.g.
" ['--group', 'books'] or the string '--group books'. Set it directly, or
" pass flags to :Hr / :HrOpen / :HrStart / :HrFilter. hr owns the flag
" vocabulary — the plugin just forwards, so anything `hr list` accepts
" (--group, --feed, --tag, --since, --corrupted, ...) works here with no
" change on this side.

" The filter as a list of arguments, accepting either a list or a
" whitespace-separated string in g:hr_filter.
function! s:filter_args() abort
  let l:f = get(g:, 'hr_filter', [])
  if type(l:f) == v:t_string
    return empty(l:f) ? [] : split(l:f)
  endif
  return type(l:f) == v:t_list ? copy(l:f) : []
endfunction

function! s:filter_label() abort
  return join(s:filter_args(), ' ')
endfunction

" Normalize a command's <q-args> into a filter. Returns [changed, args]:
" no arguments means "leave the current filter alone", so a bare :Hr keeps
" toggling whatever view you set up, while a lone 'clear' empties it. A
" lone '-' is a date, this month, as hr reads it.
function! s:filter_from_args(args) abort
  let l:parts = (type(a:args) == v:t_list) ? copy(a:args) : split(a:args)
  if empty(l:parts)
    return [0, []]
  endif
  if l:parts ==# ['clear']
    return [1, []]
  endif
  return [1, l:parts]
endfunction

" The hr arguments listing the panel's view. With a:all truthy, ignore
" g:hr_show_read *and* the filter, listing every article — used by locate,
" so an item hidden by an unread-only or scoped view is findable.
function! s:list_args(all) abort
  let l:filter = a:all ? [] : s:filter_args()
  if index(s:subcommands, get(l:filter, 0, '')) >= 0
    " What you opened or bookmarked, read or not, so g:hr_show_read does
    " not apply.
    return [l:filter[0], '--panel'] + l:filter[1:]
  endif
  let l:args = ['list', '--panel']
  if !a:all && !s:truthy(g:hr_show_read)
    call add(l:args, '--unread')
  endif
  return l:args + l:filter
endfunction

" The panel hr printed in a:out, or v:null when a:out holds none.
function! s:decode(out) abort
  try
    let l:panel = json_decode(a:out)
  catch
    return v:null
  endtry
  if type(l:panel) != v:t_dict || type(get(l:panel, 'rows')) != v:t_list
    return v:null
  endif
  for l:col in s:columns[1:]
    if type(get(l:panel, l:col)) != v:t_list
          \ || len(l:panel[l:col]) != len(l:panel.rows)
      return v:null
    endif
  endfor
  return l:panel
endfunction

" The panel's view from hr, or an empty one, with the reason, when hr has
" none to give.
function! s:fetch() abort
  let [l:ok, l:out] = s:capture(s:list_args(0))
  let l:panel = l:ok ? s:decode(l:out) : v:null
  if type(l:panel) == v:t_dict
    return l:panel
  endif
  echohl ErrorMsg
  if l:out =~# 'unknown flag: --panel'
    echomsg 'hr: this hr predates `hr list --panel`; update it'
  else
    echomsg 'hr: ' . (l:ok ? 'no panel in what hr printed'
          \ : substitute(l:out, '\n', ' ', 'g'))
  endif
  echohl NONE
  return deepcopy(s:no_panel)
endfunction

" The panel's buffer name carries the active filter, so a scoped view is
" visible wherever the buffer name is (statusline, :ls) instead of looking
" like a vault that lost most of its articles. It can't go in the buffer
" itself: each line('.') indexes the panel's columns, so a header line would
" shift every row off its article.
function! s:name_panel() abort
  let l:label = s:filter_label()
  let l:name = 'hr://reading-list'
  if !empty(l:label)
    let l:name .= ' ' . l:label
  endif
  if bufname('%') !=# l:name
    execute 'silent! keepalt file ' . fnameescape(l:name)
  endif
endfunction

function! s:redraw() abort
  if !s:is_open()
    return
  endif
  " Rebuilding the buffer (delete-all + re-add) snaps the cursor back to
  " line 1, which reads as the item you just acted on jumping to the top
  " of the feed. Preserve the panel's view across the rewrite.
  let l:onpanel = win_getid() == s:state.winid
  let l:view = l:onpanel ? winsaveview() : {}

  let s:state.panel = s:fetch()
  let l:rows = s:state.panel.rows
  call setbufvar(s:state.bufnr, '&modifiable', 1)
  silent call deletebufline(s:state.bufnr, 1, '$')
  call setbufline(s:state.bufnr, 1, empty(l:rows) ? ['(no articles)'] : l:rows)
  call setbufvar(s:state.bufnr, '&modifiable', 0)

  if l:onpanel
    call winrestview(l:view)
  endif
endfunction

" The panel hr lists for the article at a:path under the panel's view, at
" its feed width: no row when the article no longer matches, v:null when
" hr fails.
function! s:query(path) abort
  let [l:ok, l:out] = s:run(s:list_args(0)
        \ + ['--feed-width', s:state.panel.feed_width, '--', a:path])
  return l:ok ? s:decode(l:out) : v:null
endfunction

" Redraw panel row a:row after an action on its article, asking hr for
" that article alone: the row changes in place, or goes once it no longer
" matches. A row whose sort time changed may move, so the whole list is
" redrawn, as it is when hr gives more than that one row.
function! s:refresh_row(row) abort
  let l:panel = s:state.panel
  let l:i = a:row - 1
  let l:found = s:query(l:panel.paths[l:i])
  if type(l:found) != v:t_dict || len(l:found.rows) > 1
        \ || !empty(l:found.rows) && (l:found.paths[0] !=# l:panel.paths[l:i]
        \   || l:found.times[0] !=# l:panel.times[l:i])
    call s:redraw()
    return
  endif
  if empty(l:found.rows)
    call s:drop_row(a:row)
  else
    for l:col in s:columns
      let l:panel[l:col][l:i] = l:found[l:col][0]
    endfor
    call s:set_lines(a:row, l:found.rows)
  endif
endfunction

" Take panel row a:row out of the panel.
function! s:drop_row(row) abort
  let l:panel = s:state.panel
  let l:feed = l:panel.feeds[a:row - 1]
  for l:col in s:columns
    call remove(l:panel[l:col], a:row - 1)
  endfor
  call s:set_lines(a:row, [])
  " hr fits the feed column to the longest feed listed, so dropping the
  " article that set it narrows the column for every row.
  if strchars(l:feed) >= l:panel.feed_width && !empty(l:panel.feeds)
        \ && max(map(copy(l:panel.feeds), 'strchars(v:val)'))
        \   < l:panel.feed_width
    call s:redraw()
  endif
endfunction

" Replace panel line a:row with a:lines, deleting it when there are none.
function! s:set_lines(row, lines) abort
  call setbufvar(s:state.bufnr, '&modifiable', 1)
  if empty(a:lines)
    silent call deletebufline(s:state.bufnr, a:row)
    if empty(s:state.panel.rows)
      call setbufline(s:state.bufnr, 1, '(no articles)')
    endif
  else
    call setbufline(s:state.bufnr, a:row, a:lines)
  endif
  call setbufvar(s:state.bufnr, '&modifiable', 0)
endfunction

" s:refresh_row for the article at a:path, acted on outside the panel. An
" article the panel does not list may match now, which takes a redraw.
function! s:refresh_path(path) abort
  if !s:is_open()
    return
  endif
  let l:target = resolve(fnamemodify(a:path, ':p'))
  let l:row = s:row_of(s:state.panel.paths, l:target)
  if l:row > 0
    call s:refresh_row(l:row)
  else
    let l:found = s:query(a:path)
    if type(l:found) == v:t_dict && !empty(l:found.rows)
      call s:redraw()
    endif
  endif
endfunction

" The panel row under the cursor, or 0 off the panel or its rows. Mappings
" run with the panel as the current window, so line('.') is the row.
function! s:current_row() abort
  if !s:is_open()
    return 0
  endif
  let l:row = line('.')
  return l:row >= 1 && l:row <= len(s:state.panel.rows) ? l:row : 0
endfunction

" The path of the article on the cursor's panel row, or ''.
function! s:current_path() abort
  let l:row = s:current_row()
  return l:row > 0 ? s:state.panel.paths[l:row - 1] : ''
endfunction

" ── actions (script-local; invoked from buffer mappings) ────

function! s:open_current() abort
  let l:path = s:current_path()
  if !empty(l:path)
    call s:open_article(l:path)
  endif
endfunction

" Open a:path for reading. From the panel, that is the window it last
" opened into, or a new split beside it; anywhere else, the current window.
function! s:open_article(path) abort
  let l:from_panel = s:is_open() && win_getid() == s:state.winid
  if l:from_panel
    let l:target = s:state.prev_winid
    if !(l:target > 0 && win_id2win(l:target) != 0
          \ && l:target != s:state.winid)
      let l:target = 0
    endif
    if l:target
      call win_gotoid(l:target)
    else
      wincmd l
      if win_getid() == s:state.winid
        rightbelow vsplit
      endif
    endif
  endif

  execute 'edit ' . fnameescape(a:path)
  if l:from_panel
    " A split spawned from the panel inherits its window-local options
    " (signcolumn=no, winfixwidth, cursorline); restore normal-file
    " defaults so the git gutter shows and the window can be resized.
    setlocal signcolumn=yes nowinfixwidth nocursorline
  endif
  call s:setup_article_keymaps()
  let s:state.prev_winid = win_getid()
endfunction

" Run `hr a:cmd <path> a:000` on the article under the cursor, then
" refresh its row.
function! s:act(cmd, ...) abort
  let l:row = s:current_row()
  if l:row == 0
    return
  endif
  let l:path = s:state.panel.paths[l:row - 1]
  let [l:ok, l:_] = s:run([a:cmd, l:path] + a:000)
  if l:ok
    call s:refresh_row(l:row)
  endif
endfunction

" Flip the read state of the article under the cursor (read if unread,
" and vice versa), driven by the state the panel already holds.
function! s:toggle_read() abort
  let l:row = s:current_row()
  if l:row > 0
    call s:act(s:truthy(s:state.panel.read[l:row - 1]) ? 'unread' : 'read')
  endif
endfunction

" Delete the article under the cursor, tombstoned so sync skips it, and
" wipe any buffer holding it: the vault's git history is the undo.
function! s:delete_current() abort
  let l:row = s:current_row()
  if l:row == 0
    return
  endif
  let l:path = s:state.panel.paths[l:row - 1]
  let [l:ok, l:_] = s:run(['delete', l:path])
  if !l:ok
    return
  endif
  let l:target = resolve(fnamemodify(l:path, ':p'))
  for l:buf in getbufinfo()
    if !empty(l:buf.name)
          \ && resolve(fnamemodify(l:buf.name, ':p')) ==# l:target
      execute 'silent! bwipeout! ' . l:buf.bufnr
    endif
  endfor
  call s:drop_row(l:row)
endfunction

" The label hr shows for the article at a:path: its alias, else its title.
function! s:label_of(path) abort
  let [l:ok, l:out] = s:capture(['list', '--json', '--', a:path])
  try
    let l:it = l:ok ? json_decode(l:out)[0] : {}
  catch
    let l:it = {}
  endtry
  let l:alias = get(l:it, 'alias', '')
  return type(l:alias) == v:t_string && l:alias !=# ''
        \ ? l:alias : get(l:it, 'title', '')
endfunction

function! s:rename_current() abort
  let l:path = s:current_path()
  if empty(l:path)
    return
  endif
  let l:new = input('Alias (empty to clear): ', s:label_of(l:path))
  call s:act('alias', l:new)
  redraw
endfunction

function! s:sync_then_redraw() abort
  call s:run(['sync'])
  call s:redraw()
endfunction

function! s:show_help() abort
  echo join([
        \ 'hr keys:',
        \ '  <CR>/o  open article',
        \ '  r       toggle read',
        \ '  u       mark unread',
        \ '  f       toggle favorite',
        \ '  a       set alias (rename label)',
        \ '  D       delete article (sync skips it)',
        \ '  R       flip list / recent (newest opened)',
        \ '  F       toggle favorites only',
        \ '  B       flip list / bookmarks (newest bookmarked)',
        \ '  gr      refresh',
        \ '  s       sync + refresh',
        \ '  q       close panel',
        \ '  ?       this help',
        \ ], "\n")
endfunction

function! s:setup_keymaps() abort
  nnoremap <buffer><silent><nowait> <CR> :call <SID>open_current()<CR>
  nnoremap <buffer><silent><nowait> o    :call <SID>open_current()<CR>
  nnoremap <buffer><silent><nowait> r    :call <SID>toggle_read()<CR>
  nnoremap <buffer><silent><nowait> u    :call <SID>act('unread')<CR>
  nnoremap <buffer><silent><nowait> f    :call <SID>act('fav')<CR>
  nnoremap <buffer><silent><nowait> a    :call <SID>rename_current()<CR>
  nnoremap <buffer><silent><nowait> D    :call <SID>delete_current()<CR>
  nnoremap <buffer><silent><nowait> R    :call hr#toggle_view('recent')<CR>
  nnoremap <buffer><silent><nowait> F    :call hr#toggle_view('--fav')<CR>
  nnoremap <buffer><silent><nowait> B
        \ :call hr#toggle_view('bookmarks')<CR>
  nnoremap <buffer><silent><nowait> gr   :call <SID>redraw()<CR>
  nnoremap <buffer><silent><nowait> s    :call <SID>sync_then_redraw()<CR>
  nnoremap <buffer><silent><nowait> q    :call hr#close()<CR>
  nnoremap <buffer><silent><nowait> ?    :call <SID>show_help()<CR>
endfunction

" ── corruption marking (used inside an opened article) ──────
"
" These operate on the article in the *current* window, not the panel:
" the user selects the garbled text and marks it, so an LLM can repair it
" later via `hr corrupt list --all --json` / `hr corrupt restore`.

" The exclusive 0-based end byte column for a selection ending at the
" 1-based byte column a:col on line a:lnum. With the default inclusive
" 'selection', '> points at the last selected char, so we step past it
" (rune-aware); 'exclusive' already points one past, so col-1 is the end.
function! s:excl_endcol(lnum, col) abort
  if &selection ==# 'exclusive'
    return a:col - 1
  endif
  let l:line = getline(a:lnum)
  if a:col - 1 >= strlen(l:line)
    return strlen(l:line)
  endif
  let l:ch = matchstr(l:line, '.', a:col - 1)
  return (a:col - 1) + max([1, strlen(l:ch)])
endfunction

" The text of the last visual selection, leaving registers and cursor
" untouched. This is the source of truth the binary cross-checks the
" --range against (mismatched ranges are rejected, not silently stored).
function! s:visual_text() abort
  let l:save_reg  = getreg('"')
  let l:save_type = getregtype('"')
  let l:save_pos  = getcurpos()
  silent normal! gvy
  let l:text = getreg('"')
  call setreg('"', l:save_reg, l:save_type)
  call setpos('.', l:save_pos)
  return l:text
endfunction

function! s:article_path() abort
  if &buftype !=# '' || empty(expand('%'))
    echohl WarningMsg
    echomsg 'hr: not a saved article buffer'
    echohl NONE
    return ''
  endif
  return expand('%:p')
endfunction

" Mark the current visual selection corrupted. Optional argument is a note.
function! hr#corrupt(...) abort
  let l:path = s:article_path()
  if empty(l:path)
    return
  endif

  let [l:_b1, l:l1, l:c1, l:_o1] = getpos("'<")
  let [l:_b2, l:l2, l:c2, l:_o2] = getpos("'>")
  if l:l1 == 0 || l:l2 == 0
    echohl WarningMsg | echomsg 'hr: no visual selection' | echohl NONE
    return
  endif

  " 1-based lines, 0-based byte columns, end exclusive — the hr contract.
  let l:range = printf('%d:%d-%d:%d',
        \ l:l1, l:c1 - 1, l:l2, s:excl_endcol(l:l2, l:c2))

  let l:args = ['corrupt', l:path, '--range', l:range]
  let l:note = (a:0 >= 1) ? a:1 : ''
  if !empty(l:note)
    call extend(l:args, ['--note', l:note])
  endif

  let [l:ok, l:out] = s:run(l:args, s:visual_text())
  if l:ok
    echo substitute(l:out, '\n\+$', '', '')
  endif
endfunction

" Undo the most recent corruption mark on the current article.
function! hr#corrupt_undo() abort
  let l:path = s:article_path()
  if empty(l:path)
    return
  endif
  let [l:ok, l:out] = s:run(['corrupt', 'undo', l:path])
  if l:ok
    echo substitute(l:out, '\n\+$', '', '')
  endif
endfunction

" 1-based row of the path in a:paths matching a:target (a canonical absolute
" path), or 0 when none does. Paths are compared canonically so symlinks and
" relative CLI paths still match a buffer's absolute path.
function! s:row_of(paths, target) abort
  " An exact match first: resolve() on every path takes 0.3 s at 50k.
  let l:row = index(a:paths, a:target) + 1
  if l:row > 0
    return l:row
  endif
  let l:i = 0
  for l:path in a:paths
    let l:i += 1
    if resolve(fnamemodify(l:path, ':p')) ==# a:target
      return l:i
    endif
  endfor
  return 0
endfunction

" The article at a:path, canonically a:target, as hr lists it under the
" panel's view, or among all articles with a:all: {'read': ...}, or {}
" when hr lists no such article.
function! s:lookup(all, path, target) abort
  let [l:ok, l:out] = s:capture(s:list_args(a:all) + ['--', a:path])
  let l:panel = l:ok ? s:decode(l:out) : v:null
  let l:row = type(l:panel) == v:t_dict ? s:row_of(l:panel.paths, a:target)
        \ : 0
  return l:row > 0 ? {'read': l:panel.read[l:row - 1]} : {}
endfunction

" Open or redraw the panel on a view listing the article at a:path, and
" return its row; 0 when the vault has no such article.
function! s:reveal(path, target) abort
  " Membership is checked before touching windows (so a non-feed file never
  " spawns a panel) and among *all* articles, so a read article is found
  " even under an unread-only view.
  let l:it = s:lookup(1, a:path, a:target)
  if empty(l:it)
    echohl WarningMsg
    echomsg 'hr: article not in the feed'
    echohl NONE
    return 0
  endif

  " The cursor can only land on a rendered row, so if this article is read
  " and the panel is unread-only, switch to showing read items — otherwise
  " its row would not exist. This changes g:hr_show_read for the session.
  if !s:truthy(g:hr_show_read) && s:truthy(get(l:it, 'read', 0))
    let g:hr_show_read = 1
  endif

  " In the vault but not in the scoped view, it has no row to land on. Drop
  " the filter for the session — the same trade the g:hr_show_read flip
  " makes, and it keeps hr itself the only thing that decides what a filter
  " matches.
  let l:dropped = ''
  if !empty(s:filter_args()) && empty(s:lookup(0, a:path, a:target))
    let l:dropped = s:filter_label()
    let g:hr_filter = []
  endif

  if s:is_open()
    call s:apply_filter()
  else
    call hr#open()
  endif
  if !s:is_open()
    return 0
  endif
  let l:row = s:row_of(s:state.panel.paths, a:target)
  " Matching on its own, it may still fall past an -n limit, which only
  " the whole listing shows: drop the filter after all.
  if l:row == 0 && empty(l:dropped) && !empty(s:filter_args())
    let l:dropped = s:filter_label()
    let g:hr_filter = []
    call s:apply_filter()
    let l:row = s:row_of(s:state.panel.paths, a:target)
  endif
  if l:row > 0 && !empty(l:dropped)
    echohl WarningMsg
    echomsg 'hr: cleared filter ' . l:dropped . ' to reveal this article'
    echohl NONE
  endif
  return l:row
endfunction

" Locate the current article in the feed. Run from any saved article buffer:
" if the file belongs to the feed, close the article window, open the panel
" (when closed) and put the cursor on its row so you can manage it there; if
" it does not, do nothing. A row already on screen costs no call to hr.
function! hr#locate() abort
  let l:src = win_getid()
  let l:path = s:article_path()
  if empty(l:path)
    return
  endif
  let l:target = resolve(fnamemodify(l:path, ':p'))
  let l:row = s:is_open() ? s:row_of(s:state.panel.paths, l:target) : 0
  if l:row == 0
    let l:row = s:reveal(l:path, l:target)
  endif
  if l:row == 0
    return
  endif
  call win_gotoid(s:state.winid)
  call cursor(l:row, 1)

  " Close the window the article was in, leaving the feed. Skip it when that
  " window is the panel itself or has already gone (e.g. hr#open reused it).
  if l:src != s:state.winid && win_id2win(l:src) != 0 && winnr('$') > 1
    call win_gotoid(l:src)
    close
    call win_gotoid(s:state.winid)
  endif
endfunction

" Install the buffer-local corruption mappings on an article opened from
" the panel (no-op when the user has turned defaults off). The <Plug>
" targets exist regardless, so a custom config can map them anywhere.
function! s:setup_article_keymaps() abort
  if !get(g:, 'hr_corrupt_maps', 1)
    return
  endif
  let l:p = get(g:, 'hr_corrupt_prefix', '<leader>c')
  execute 'xnoremap <buffer><silent> ' . l:p . 'c <Plug>(HrCorrupt)'
  execute 'xnoremap <buffer><silent> ' . l:p . 'n <Plug>(HrCorruptNote)'
  execute 'nnoremap <buffer><silent> ' . l:p . 'u <Plug>(HrCorruptUndo)'
endfunction

" ── bookmarks (used inside an opened article) ──────────────
"
" One reading place per article, kept by `hr bookmark` in the vault's
" state log. Positions cross as LINE:COL, 1-based line and 0-based byte
" column, so col('.') - 1 out and col + 1 back in.

" [line, col] of the article's bookmark, or [] when it has none. Quiet:
" this runs on every article load.
function! s:bookmark_of(path) abort
  let [l:ok, l:out] = s:capture(['bookmark', a:path])
  return l:ok ? s:parse_pos(l:out) : []
endfunction

function! s:parse_pos(out) abort
  let l:m = matchlist(a:out, '^\(\d\+\):\(\d\+\)')
  return empty(l:m) ? [] : [str2nr(l:m[1]), str2nr(l:m[2])]
endfunction

" Put the bookmark sign on a:pos's line in buffer a:buf, or take it away
" when a:pos is [] or g:hr_bookmark_sign is empty. Defined on each call so
" a changed g:hr_bookmark_sign shows on the next one.
function! s:sign_bookmark(buf, pos) abort
  call sign_unplace('hr_bookmark', {'buffer': a:buf})
  if empty(a:pos) || empty(g:hr_bookmark_sign)
    return
  endif
  call sign_define('HrBookmark',
        \ {'text': g:hr_bookmark_sign, 'texthl': 'HrBookmarkSign'})
  call sign_place(0, 'hr_bookmark', 'HrBookmark', a:buf,
        \ {'lnum': a:pos[0], 'priority': g:hr_bookmark_sign_priority})
endfunction

function! s:goto(pos) abort
  normal! m'
  call cursor(a:pos[0], a:pos[1] + 1)
  normal! zvzz
endfunction

" Save the cursor as the article's reading place; with a:clear, drop it.
function! hr#bookmark(clear) abort
  let l:path = s:article_path()
  if empty(l:path)
    return
  endif
  if a:clear
    let [l:ok, l:_] = s:run(['bookmark', '--clear', l:path])
    let l:msg = 'hr: bookmark cleared'
  else
    let l:at = printf('%d:%d', line('.'), col('.') - 1)
    let [l:ok, l:_] = s:run(['bookmark', l:path, l:at])
    let l:msg = 'hr: bookmarked line ' . line('.')
  endif
  if l:ok
    call s:sign_bookmark(bufnr('%'),
          \ a:clear ? [] : [line('.'), col('.') - 1])
    call s:refresh_path(l:path)
    echo l:msg
  endif
endfunction

" Open the most recently bookmarked article at its reading place, from the
" panel or anywhere, leaving a jumplist entry behind.
function! hr#resume() abort
  let [l:ok, l:out] = s:run(['bookmark', '--last'])
  if !l:ok
    return
  endif
  let l:parts = split(substitute(l:out, '\n\+$', '', ''), "\t")
  let l:pos = len(l:parts) == 2 ? s:parse_pos(l:parts[1]) : []
  if empty(l:pos)
    echohl WarningMsg | echomsg 'hr: no bookmarks' | echohl NONE
    return
  endif
  call s:open_article(l:parts[0])
  call s:goto(l:pos)
endfunction

" Run a command in the background, discarding its output.
function! s:spawn(cmd) abort
  if exists('*jobstart')
    call jobstart(a:cmd)
  elseif exists('*job_start')
    call job_start(a:cmd,
          \ {'in_io': 'null', 'out_io': 'null', 'err_io': 'null'})
  endif
endfunction

" ── public API ─────────────────────────────────────────────

" Whether a:path lies under a vault's feeds/: cheap enough to run on
" every *.md load, so hr is only spawned for articles.
function! s:in_vault(path) abort
  if a:path !~# '/feeds/'
    return 0
  endif
  let l:dir = escape(fnamemodify(a:path, ':h'), ' ,;\')
  return !empty(findfile('hr.toml', l:dir . ';'))
endfunction

" Record that the article at a:path was opened, for `hr recent`. hr finds
" the vault from the path itself, whatever the cwd.
function! hr#track_open(path) abort
  if !s:truthy(get(g:, 'hr_track_opens', 1)) || !s:in_vault(a:path)
    return
  endif
  call s:spawn([g:hr_binary, 'opened', a:path])
endfunction

" Called on every *.md load: log the open and return to the reading place.
function! hr#on_read(path) abort
  if !s:in_vault(a:path)
    return
  endif
  call hr#track_open(a:path)
  let l:resume = s:truthy(get(g:, 'hr_resume', 1))
  if !l:resume && empty(g:hr_bookmark_sign)
    return
  endif
  let l:pos = s:bookmark_of(a:path)
  call s:sign_bookmark(bufnr('%'), l:pos)
  " Once per buffer, so :edit! does not yank you back mid-article.
  if l:resume && !get(b:, 'hr_resumed', 0)
    let b:hr_resumed = 1
    if !empty(l:pos)
      call s:goto(l:pos)
    endif
  endif
endfunction


" a:1, when given, is a filter spec (see s:filter_from_args).
function! hr#open(...) abort
  let [l:changed, l:parts] = s:filter_from_args(a:0 >= 1 ? a:1 : '')
  if l:changed
    let g:hr_filter = l:parts
  endif
  if s:is_open()
    if l:changed
      call s:apply_filter()
    endif
    call win_gotoid(s:state.winid)
    return
  endif

  let l:vault = s:resolve_vault()
  if !empty(l:vault)
    execute 'silent! cd ' . fnameescape(l:vault)
  endif
  let s:state.prev_winid = win_getid()

  let l:prefix = (g:hr_side ==# 'left') ? 'topleft' : 'botright'
  execute l:prefix . ' ' . g:hr_width . 'vnew'
  let s:state.winid = win_getid()
  let s:state.bufnr = bufnr('%')

  setlocal buftype=nofile bufhidden=wipe noswapfile
  setlocal filetype=hr
  call s:name_panel()
  setlocal number norelativenumber nowrap signcolumn=no cursorline winfixwidth

  call s:setup_keymaps()
  call s:redraw()
endfunction

function! hr#close() abort
  if s:is_open()
    let l:cur = win_getid()
    call win_gotoid(s:state.winid)
    close!
    if l:cur != s:state.winid && win_id2win(l:cur) != 0
      call win_gotoid(l:cur)
    endif
  endif
  let s:state.winid = -1
  let s:state.bufnr = -1
  let s:state.panel = deepcopy(s:no_panel)
endfunction

function! hr#toggle(...) abort
  let l:spec = a:0 >= 1 ? a:1 : ''
  let [l:changed, l:parts] = s:filter_from_args(l:spec)
  " Given flags, retarget an open panel instead of closing it: `:Hr --group
  " books` should show books, not toggle the sidebar away.
  if l:changed && s:is_open()
    let g:hr_filter = l:parts
    call s:apply_filter()
    call win_gotoid(s:state.winid)
    return
  endif
  if s:is_open()
    call hr#close()
  else
    call hr#open(l:spec)
    " Close every other window, leaving the feed as the only one. The bang
    " hides modified buffers instead of refusing (no buffer content is lost).
    if s:is_open()
      call win_gotoid(s:state.winid)
      silent! only!
      " Now the sole window, the panel no longer has a sibling to open
      " articles into; clear the stale target so s:open_current() makes one.
      let s:state.prev_winid = -1
    endif
  endif
endfunction

function! hr#refresh() abort
  call s:redraw()
endfunction

" Set (or with no arguments report) the flags scoping the panel. A lone
" 'clear' empties the filter. Applies immediately when the panel is open;
" otherwise the next open picks it up.
function! hr#filter(args) abort
  let [l:changed, l:parts] = s:filter_from_args(a:args)
  if !l:changed
    let l:label = s:filter_label()
    echomsg empty(l:label) ? 'hr: no filter' : 'hr: filter ' . l:label
    return
  endif
  let g:hr_filter = l:parts
  call s:apply_filter()
endfunction

" Re-render the open panel under the current filter, renaming it so the
" scope stays visible. The rename needs the panel to be the current buffer.
function! s:apply_filter() abort
  if !s:is_open()
    return
  endif
  let l:cur = win_getid()
  call win_gotoid(s:state.winid)
  call s:name_panel()
  call s:redraw()
  if l:cur != s:state.winid && win_id2win(l:cur) != 0
    call win_gotoid(l:cur)
  endif
endfunction

" The panel's views are exclusive: at most one of these is in the filter.
" Views that are hr subcommands rather than `hr list` flags.
let s:subcommands = ['recent', 'bookmarks']
let s:views = s:subcommands + ['--fav']

" Split the filter into [view, scope]: the view in effect ('' for the plain
" list) and every other flag. A subcommand only counts leading; a second
" view (an older filter) is dropped.
function! s:split_view(args) abort
  let l:view = ''
  let l:scope = copy(a:args)
  if index(s:subcommands, get(l:scope, 0, '')) >= 0
    let l:view = remove(l:scope, 0)
  endif
  for l:flag in s:views[len(s:subcommands):]
    if index(l:scope, l:flag) >= 0
      let l:view = empty(l:view) ? l:flag : l:view
      call filter(l:scope, 'v:val !=# l:flag')
    endif
  endfor
  return [l:view, l:scope]
endfunction

" Switch the panel to a:view (|hr-views|), or back to the plain list when
" it is already showing it, keeping the scope flags, and show the panel.
" The cursor stays on the article it was on, the panel row or the one
" being read, when the new view lists it.
function! hr#toggle_view(view) abort
  if index(s:views, a:view) < 0
    echohl ErrorMsg
    echomsg 'hr: no view ' . a:view . ', want one of ' . join(s:views, ' ')
    echohl NONE
    return
  endif
  if s:is_open() && win_getid() == s:state.winid
    let l:anchor = s:current_path()
  else
    let l:anchor = &buftype ==# '' ? expand('%:p') : ''
  endif
  let [l:view, l:args] = s:split_view(s:filter_args())
  if l:view ==# a:view && s:filter_args() ==# s:join_view(l:view, l:args)
    let l:view = ''
  else
    let l:view = a:view
  endif
  let g:hr_filter = s:join_view(l:view, l:args)
  if s:is_open()
    call s:apply_filter()
    call win_gotoid(s:state.winid)
  else
    call hr#open()
  endif
  if !s:is_open()
    return
  endif

  let l:row = empty(l:anchor) ? 0
        \ : s:row_of(s:state.panel.paths,
        \   resolve(fnamemodify(l:anchor, ':p')))
  call cursor(max([l:row, 1]), 1)
  let l:label = s:filter_label()
  echo empty(l:label) ? 'hr: all articles' : 'hr: ' . l:label
endfunction

function! s:join_view(view, scope) abort
  if empty(a:view)
    return copy(a:scope)
  endif
  return index(s:subcommands, a:view) >= 0
        \ ? [a:view] + a:scope : a:scope + [a:view]
endfunction

function! hr#view_complete(lead, line, pos) abort
  return filter(copy(s:views), 'stridx(v:val, a:lead) == 0')
endfunction

function! hr#sync() abort
  call s:sync_then_redraw()
endfunction

" Open the panel only, closing the initial empty [No Name] window if there
" is one. Entry point for the `hr` CLI: panel, no placeholder, no auto-open.
function! hr#start(...) abort
  call hr#open(a:0 >= 1 ? a:1 : '')

  let l:prev = s:state.prev_winid
  if !(l:prev > 0 && l:prev != s:state.winid && win_id2win(l:prev) != 0)
    return
  endif

  let l:info = getwininfo(l:prev)
  if empty(l:info)
    return
  endif
  let l:buf = l:info[0].bufnr
  if bufname(l:buf) ==# '' && !getbufvar(l:buf, '&modified')
        \ && len(getbufline(l:buf, 1, '$')) <= 1 && winnr('$') > 1
    let l:cur = win_getid()
    call win_gotoid(l:prev)
    close
    if win_id2win(l:cur) != 0
      call win_gotoid(l:cur)
    endif
  endif
endfunction
