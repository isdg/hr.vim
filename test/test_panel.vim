function! Test_list_lines() abort
  call hr#open()
  call assert_equal([
        \ '[  B ] 2024-03-01  matklad               Alpha',
        \ '[    ] 2024-02-01  lobsters              Beta, renamed',
        \ '[    ] 2024-01-01  a-very-long-feed-nam  Gamma',
        \ '[RF  ] 2023-12-01  plato                 Delta',
        \ ], getline(1, '$'))
endfunction

function! Test_feed_column_fits_the_longest_shown() abort
  call hr#open('--feed lobsters,plato')
  call assert_equal([
        \ '[    ] 2024-02-01  lobsters  Beta, renamed',
        \ '[RF  ] 2023-12-01  plato     Delta',
        \ ], getline(1, '$'))
endfunction

function! Test_unread_only() abort
  let g:hr_show_read = 0
  call hr#open()
  call assert_equal([
        \ '[  B ] 2024-03-01  matklad               Alpha',
        \ '[    ] 2024-02-01  lobsters              Beta, renamed',
        \ '[    ] 2024-01-01  a-very-long-feed-nam  Gamma',
        \ ], getline(1, '$'))
endfunction

function! Test_recent_shows_open_time() abort
  call Hr('opened', Article('beta'))
  silent call hr#toggle_view('recent')
  call assert_match('^\[    \] \d\{4}-\d\d-\d\d \d\d:\d\d  lobsters'
        \ . '  Beta, renamed$', getline(1))
  call assert_equal(1, line('$'))
endfunction

" An hr from before the panel format leaves the panel empty, saying why.
function! Test_an_old_hr_asks_for_an_update() abort
  call HrWithoutPanel()
  let l:said = execute('call hr#open()')
  call assert_equal(['(no articles)'], getline(1, '$'))
  call assert_match('hr: this hr predates `hr list --panel`; update it',
        \ l:said)
endfunction
