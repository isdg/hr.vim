" The panel after an action reads exactly as a full refresh would.
function! s:assert_as_refreshed() abort
  let l:lines = getline(1, '$')
  call hr#refresh()
  call assert_equal(getline(1, '$'), l:lines, 'differs from a refresh')
endfunction

function! Test_read_redraws_only_its_row() abort
  call hr#open()
  call cursor(2, 1)
  normal r
  call assert_equal([g:test_lines[0], '[R   ] 2024-02-01  lobsters'
        \ . '              Beta, renamed'] + g:test_lines[2:],
        \ getline(1, '$'))
  normal r
  call assert_equal(g:test_lines, getline(1, '$'))
  call assert_equal(2, line('.'))
  call s:assert_as_refreshed()
endfunction

" The point of the per-row refresh: an action asks hr about one article,
" never for the whole vault again.
function! Test_read_lists_only_that_article() abort
  call LogHr()
  call hr#open()
  call HrCalls()
  call cursor(2, 1)
  normal r
  call assert_equal(['read ' . Article('beta'),
        \ 'list --panel --feed-width 20 -- ' . Article('beta')], HrCalls())
endfunction

" A row that stops matching the view goes, and the cursor lands on the
" article that took its place.
function! Test_read_under_unread_drops_the_row() abort
  let g:hr_show_read = 0
  call hr#open()
  normal r
  call assert_equal(g:test_lines[1:2], getline(1, '$'))
  call assert_equal(1, line('.'))
  call s:assert_as_refreshed()
  call cursor(2, 1)
  normal r
  call assert_equal(['[    ] 2024-02-01  lobsters  Beta, renamed'],
        \ getline(1, '$'))
  call assert_equal(1, line('.'))
  call s:assert_as_refreshed()
  normal r
  call assert_equal(['(no articles)'], getline(1, '$'))
  call s:assert_as_refreshed()
endfunction

function! Test_unfav_in_the_fav_view_drops_the_row() abort
  silent call hr#toggle_view('--fav')
  call assert_equal(['[RF  ] 2023-12-01  plato  Delta'], getline(1, '$'))
  normal f
  call assert_equal(['(no articles)'], getline(1, '$'))
endfunction

" The row shows the alias as hr stored it, whitespace collapsed.
function! Test_alias_shows_what_hr_kept() abort
  call hr#open()
  call cursor(3, 1)
  call feedkeys("a\<C-u>  Gamma,   aliased \<CR>", 'tx')
  call assert_equal('[    ] 2024-01-01  a-very-long-feed-nam  Gamma, aliased',
        \ getline(3))
endfunction

function! Test_bookmark_from_the_article_marks_its_row() abort
  call hr#open()
  call EditBeside('gamma')
  call cursor(9, 1)
  silent call hr#bookmark(0)
  call assert_equal('[  B ] 2024-01-01  a-very-long-feed-nam  Gamma',
        \ getbufline(PanelBuf(), 3)[0])
  silent call hr#bookmark(1)
  call assert_equal(g:test_lines, getbufline(PanelBuf(), 1, '$'))
endfunction

" Under --bookmarked, a new bookmark brings its article into the panel
" and clearing one takes it out.
function! Test_bookmark_adds_and_drops_under_bookmarked() abort
  call hr#open('--bookmarked')
  call EditBeside('gamma')
  call cursor(9, 1)
  silent call hr#bookmark(0)
  call assert_equal([g:test_lines[0], '[  B ] 2024-01-01  a-very-long-feed-nam'
        \ . '  Gamma'], getbufline(PanelBuf(), 1, '$'))
  call EditBeside('alpha')
  silent call hr#bookmark(1)
  call assert_equal(['[  B ] 2024-01-01  a-very-long-feed-nam  Gamma'],
        \ getbufline(PanelBuf(), 1, '$'))
endfunction

" The bookmarks view sorts by bookmark time, so a new bookmark moves its
" row to the top.
function! Test_bookmark_reorders_the_bookmarks_view() abort
  call EditBeside('gamma')
  silent call hr#toggle_view('bookmarks')
  call EditBeside('gamma')
  call cursor(9, 1)
  silent call hr#bookmark(0)
  call assert_match('Gamma$', getbufline(PanelBuf(), 1)[0])
  call EditBeside('alpha')
  call cursor(8, 1)
  silent call hr#bookmark(0)
  call assert_match('Alpha$', getbufline(PanelBuf(), 1)[0])
  call assert_match('Gamma$', getbufline(PanelBuf(), 2)[0])
endfunction

" Should hr answer for one article with every article, the panel
" notices and redraws in full.
function! Test_an_answer_of_every_article_redraws() abort
  call HrIgnoringPaths()
  call hr#open()
  call cursor(2, 1)
  normal r
  call assert_equal([g:test_lines[0], '[R   ] 2024-02-01  lobsters'
        \ . '              Beta, renamed'] + g:test_lines[2:],
        \ getline(1, '$'))
endfunction

function! Test_failed_action_leaves_the_panel() abort
  call hr#open()
  call delete(Article('beta'))
  call cursor(2, 1)
  silent! normal r
  call assert_equal(g:test_lines, getline(1, '$'))
endfunction

" D deletes with a tombstone and drops the row without asking hr to list.
function! Test_delete_drops_the_row() abort
  call LogHr()
  call hr#open()
  call HrCalls()
  call cursor(2, 1)
  normal D
  call assert_equal(['delete ' . Article('beta')], HrCalls())
  call assert_false(filereadable(Article('beta')))
  call assert_notequal([], glob(fnamemodify(Article('beta'), ':h')
        \ . '/*.deleted', 0, 1))
  call assert_equal([g:test_lines[0]] + g:test_lines[2:], getline(1, '$'))
  call assert_equal(2, line('.'))
  call s:assert_as_refreshed()
endfunction

" A deleted article's buffer goes with it, leaving the panel.
function! Test_delete_wipes_the_open_article() abort
  call hr#open()
  call EditBeside('beta')
  let l:buf = bufnr('%')
  call win_gotoid(win_getid(bufwinnr(PanelBuf())))
  call cursor(2, 1)
  normal D
  call assert_false(bufexists(l:buf))
  call assert_equal(1, winnr('$'))
endfunction

function! Test_delete_the_last_row() abort
  call hr#open()
  for l:_ in range(len(g:test_lines))
    normal D
  endfor
  call assert_equal(['(no articles)'], getline(1, '$'))
  call s:assert_as_refreshed()
endfunction

function! Test_failed_delete_leaves_the_panel() abort
  call hr#open()
  call delete(Article('beta'))
  call cursor(2, 1)
  silent! normal D
  call assert_equal(g:test_lines, getline(1, '$'))
endfunction
