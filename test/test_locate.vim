" Checking one article and listing the view once is all locate asks of
" hr; the article's window closes, leaving the panel.
function! Test_locate_opens_the_panel_on_the_row() abort
  call EditBeside('gamma')
  call LogHr()
  call hr#locate()
  call assert_equal(['list --panel -- ' . Article('gamma'), 'list --panel'],
        \ HrCalls())
  call assert_equal('hr://reading-list', bufname('%'))
  call assert_equal(3, line('.'))
  call assert_equal(1, winnr('$'))
endfunction

function! Test_locate_a_row_on_screen_asks_hr_nothing() abort
  call hr#open()
  call EditBeside('gamma')
  call LogHr()
  call hr#locate()
  call assert_equal([], HrCalls())
  call assert_equal(bufnr('%'), PanelBuf())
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

" A read article under an unread-only panel has no row until the panel
" shows read ones too.
function! Test_locate_shows_read_articles_to_reveal_one() abort
  let g:hr_show_read = 0
  call hr#open()
  call EditBeside('delta')
  call LogHr()
  call hr#locate()
  call assert_equal(['list --panel -- ' . Article('delta'), 'list --panel'],
        \ HrCalls())
  call assert_equal(1, g:hr_show_read)
  call assert_equal(4, line('.'))
  call assert_match('Delta$', getline('.'))
endfunction

function! Test_locate_drops_a_filter_hiding_the_article() abort
  call hr#open('--feed lobsters')
  call EditBeside('gamma')
  call LogHr()
  silent call hr#locate()
  call assert_equal(['list --panel -- ' . Article('gamma'),
        \ 'list --panel --feed lobsters -- ' . Article('gamma'),
        \ 'list --panel'], HrCalls())
  call assert_equal([], g:hr_filter)
  call assert_equal('hr://reading-list', bufname('%'))
  call assert_equal(3, line('.'))
endfunction

function! Test_locate_keeps_a_filter_showing_the_article() abort
  let g:hr_filter = ['--group', 'sites']
  call EditBeside('gamma')
  call hr#locate()
  call assert_equal(['--group', 'sites'], g:hr_filter)
  call assert_equal(2, line('.'))
  call assert_match('Gamma$', getline('.'))
endfunction

function! Test_locate_outside_the_feed_does_nothing() abort
  let l:elsewhere = g:test_dir . '/elsewhere.md'
  call writefile(['# not an article'], l:elsewhere)
  execute 'edit' fnameescape(l:elsewhere)
  silent call hr#locate()
  call assert_equal(-1, PanelBuf())
  call assert_equal(l:elsewhere, expand('%:p'))
endfunction

" Should hr answer for one article with every article, locate finds
" its article among them, and still sees the filter hides it.
function! Test_locate_when_hr_lists_every_article() abort
  call HrIgnoringPaths()
  call hr#open('--feed lobsters')
  call EditBeside('gamma')
  silent call hr#locate()
  call assert_equal([], g:hr_filter)
  call assert_equal(3, line('.'))
  call assert_match('Gamma$', getline('.'))
endfunction

" Within the filter but past its -n limit, an article has no row until
" the filter goes.
function! Test_locate_drops_a_limit_hiding_the_article() abort
  call hr#open('-n 2')
  call assert_equal(['[  B ] 2024-03-01  matklad   Alpha',
        \ '[    ] 2024-02-01  lobsters  Beta, renamed'], getline(1, '$'))
  call EditBeside('delta')
  silent call hr#locate()
  call assert_equal([], g:hr_filter)
  call assert_equal(4, line('.'))
  call assert_match('Delta$', getline('.'))
endfunction
