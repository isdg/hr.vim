function! Test_list_lines() abort
  call hr#open()
  call assert_equal([
        \ '[  B] 2024-03-01  matklad               Alpha',
        \ '[   ] 2024-02-01  lobsters              Beta, renamed',
        \ '[   ] 2024-01-01  a-very-long-feed-nam  Gamma',
        \ '[RF ] 2023-12-01  plato                 Delta',
        \ ], getline(1, '$'))
endfunction

function! Test_feed_column_fits_the_longest_shown() abort
  call hr#open('--feed lobsters,plato')
  call assert_equal([
        \ '[   ] 2024-02-01  lobsters  Beta, renamed',
        \ '[RF ] 2023-12-01  plato     Delta',
        \ ], getline(1, '$'))
endfunction

function! Test_unread_only() abort
  let g:hr_show_read = 0
  call hr#open()
  call assert_equal([
        \ '[  B] 2024-03-01  matklad               Alpha',
        \ '[   ] 2024-02-01  lobsters              Beta, renamed',
        \ '[   ] 2024-01-01  a-very-long-feed-nam  Gamma',
        \ ], getline(1, '$'))
endfunction

function! Test_recent_shows_open_time() abort
  call Hr('opened', Article('beta'))
  silent call hr#toggle_view('recent')
  call assert_match('^\[   \] \d\{4}-\d\d-\d\d \d\d:\d\d  lobsters'
        \ . '  Beta, renamed$', getline(1))
  call assert_equal(1, line('$'))
endfunction

function! Test_locate_lands_on_the_row() abort
  execute 'edit' fnameescape(Article('gamma'))
  call hr#locate()
  call assert_equal('hr://reading-list', bufname('%'))
  call assert_equal(3, line('.'))
endfunction

" The panel lists paths as hr spells them; an article opened by another
" spelling of the same file is still found.
function! Test_locate_through_a_symlinked_vault() abort
  let l:real = Article('gamma')
  let l:link = g:test_dir . '/link'
  call system('ln -s ' . shellescape(g:hr_vault) . ' '
        \ . shellescape(l:link))
  let g:hr_vault = l:link
  execute 'edit' fnameescape(l:real)
  call hr#locate()
  call assert_equal(3, line('.'))
  call assert_match('Gamma$', getline('.'))
endfunction
