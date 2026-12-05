let s:lines = [
      \ '[  B] 2024-03-01  matklad               Alpha',
      \ '[   ] 2024-02-01  lobsters              Beta, renamed',
      \ '[   ] 2024-01-01  a-very-long-feed-nam  Gamma',
      \ '[RF ] 2023-12-01  plato                 Delta',
      \ ]

" Point g:hr_binary at a shell script running a:body with the real hr as
" $HR, so a test can watch or bend what the plugin asks of hr.
function! s:wrap_hr(body) abort
  let l:script = g:test_dir . '/hr'
  call writefile(['#!/bin/sh', 'HR=' . shellescape(g:hr_binary)]
        \ + a:body, l:script)
  call setfperm(l:script, 'rwx------')
  let g:hr_binary = l:script
endfunction

function! s:restore_hr() abort
  let g:hr_binary = empty($HR_BIN) ? 'hr' : $HR_BIN
endfunction

" Open a:slug in the window beside the panel, which g:hr_side keeps on
" the left.
function! s:edit_beside(slug) abort
  execute winnr('$') . 'wincmd w'
  execute 'edit' fnameescape(Article(a:slug))
endfunction

function! Test_read_redraws_only_its_row() abort
  call hr#open()
  call cursor(2, 1)
  normal r
  call assert_equal([s:lines[0], '[R  ] 2024-02-01  lobsters'
        \ . '              Beta, renamed'] + s:lines[2:], getline(1, '$'))
  normal r
  call assert_equal(s:lines, getline(1, '$'))
  call assert_equal(2, line('.'))
  call s:assert_as_refreshed()
endfunction

" The point of the per-row refresh: an action asks hr about one article,
" never for the whole vault again.
function! Test_read_lists_only_that_article() abort
  let l:log = g:test_dir . '/calls'
  call s:wrap_hr(['echo "$*" >> ' . shellescape(l:log), 'exec "$HR" "$@"'])
  try
    call hr#open()
    call delete(l:log)
    call cursor(2, 1)
    normal r
    call assert_equal([
          \ printf('-C %s read %s', g:hr_vault, Article('beta')),
          \ printf('-C %s list --json %s', g:hr_vault, Article('beta')),
          \ ], readfile(l:log))
  finally
    call s:restore_hr()
  endtry
endfunction

" The panel after an action reads exactly as a full refresh would.
function! s:assert_as_refreshed() abort
  let l:lines = getline(1, '$')
  call hr#refresh()
  call assert_equal(getline(1, '$'), l:lines, 'differs from a refresh')
endfunction

" A row that stops matching the view goes, and the cursor lands on the
" article that took its place.
function! Test_read_under_unread_drops_the_row() abort
  let g:hr_show_read = 0
  call hr#open()
  normal r
  call assert_equal(s:lines[1:2], getline(1, '$'))
  call assert_equal(1, line('.'))
  call s:assert_as_refreshed()
  call cursor(2, 1)
  normal r
  call assert_equal(['[   ] 2024-02-01  lobsters  Beta, renamed'],
        \ getline(1, '$'))
  call assert_equal(1, line('.'))
  call s:assert_as_refreshed()
  normal r
  call assert_equal(['(no articles)'], getline(1, '$'))
  call s:assert_as_refreshed()
endfunction

function! Test_unfav_in_the_fav_view_drops_the_row() abort
  silent call hr#toggle_view('--fav')
  call assert_equal(['[RF ] 2023-12-01  plato  Delta'], getline(1, '$'))
  normal f
  call assert_equal(['(no articles)'], getline(1, '$'))
endfunction

" The row shows the alias as hr stored it, whitespace collapsed.
function! Test_alias_shows_what_hr_kept() abort
  call hr#open()
  call cursor(3, 1)
  call feedkeys("a\<C-u>  Gamma,   aliased \<CR>", 'tx')
  call assert_equal('[   ] 2024-01-01  a-very-long-feed-nam  Gamma, aliased',
        \ getline(3))
endfunction

function! Test_bookmark_from_the_article_marks_its_row() abort
  call hr#open()
  call s:edit_beside('gamma')
  call cursor(9, 1)
  silent call hr#bookmark(0)
  call assert_equal('[  B] 2024-01-01  a-very-long-feed-nam  Gamma',
        \ getbufline(s:panel(), 3)[0])
  silent call hr#bookmark(1)
  call assert_equal(s:lines, getbufline(s:panel(), 1, '$'))
endfunction

" Under --bookmarked, a new bookmark brings its article into the panel
" and clearing one takes it out.
function! Test_bookmark_adds_and_drops_under_bookmarked() abort
  call hr#open('--bookmarked')
  call s:edit_beside('gamma')
  call cursor(9, 1)
  silent call hr#bookmark(0)
  call assert_equal([s:lines[0], '[  B] 2024-01-01  a-very-long-feed-nam'
        \ . '  Gamma'], getbufline(s:panel(), 1, '$'))
  call s:edit_beside('alpha')
  silent call hr#bookmark(1)
  call assert_equal(['[  B] 2024-01-01  a-very-long-feed-nam  Gamma'],
        \ getbufline(s:panel(), 1, '$'))
endfunction

" The bookmarks view sorts by bookmark time, so a new bookmark moves its
" row to the top.
function! Test_bookmark_reorders_the_bookmarks_view() abort
  call s:edit_beside('gamma')
  silent call hr#toggle_view('bookmarks')
  call s:edit_beside('gamma')
  call cursor(9, 1)
  silent call hr#bookmark(0)
  call assert_match('Gamma$', getbufline(s:panel(), 1)[0])
  call s:edit_beside('alpha')
  call cursor(8, 1)
  silent call hr#bookmark(0)
  call assert_match('Alpha$', getbufline(s:panel(), 1)[0])
  call assert_match('Gamma$', getbufline(s:panel(), 2)[0])
endfunction

" An hr from before `hr list <path>` ignores the path and lists the whole
" vault; the panel notices and redraws in full.
function! Test_old_hr_redraws_in_full() abort
  call s:wrap_hr([
        \ 'for a; do',
        \ '  shift',
        \ '  case $a in list) listing=1;; *.md) [ "$listing" ] && continue;;',
        \ '  esac',
        \ '  set -- "$@" "$a"',
        \ 'done',
        \ 'exec "$HR" "$@"'])
  try
    call hr#open()
    call cursor(2, 1)
    normal r
    call assert_equal([s:lines[0], '[R  ] 2024-02-01  lobsters'
          \ . '              Beta, renamed'] + s:lines[2:], getline(1, '$'))
  finally
    call s:restore_hr()
  endtry
endfunction

function! Test_failed_action_leaves_the_panel() abort
  call hr#open()
  call delete(Article('beta'))
  call cursor(2, 1)
  silent! normal r
  call assert_equal(s:lines, getline(1, '$'))
endfunction

function! s:panel() abort
  return bufnr('hr://reading-list*')
endfunction
