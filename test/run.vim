" Runs every Test_* function in test/test_*.vim, each against a fresh
" vault, and exits non-zero when any assertion failed. Needs `hr` on
" PATH, or $HR_BIN. Usage: vim -Nu NONE -es -S test/run.vim (or nvim).

let s:root = fnamemodify(expand('<sfile>:p'), ':h:h')
execute 'set rtp^=' . fnameescape(s:root)
set nomore noswapfile
let s:hr_binary = empty($HR_BIN) ? 'hr' : $HR_BIN
let g:hr_binary = s:hr_binary
let g:hr_track_opens = 0
runtime plugin/hr.vim

" A vault of four articles: Alpha bookmarked, Beta aliased, Gamma in a
" feed named past the panel's 20-column cap, Delta read and favorite.
let g:test_articles = [
      \ ['humans/matklad', 'alpha', 'Alpha', '2024-03-01'],
      \ ['sites/lobsters', 'beta', 'Beta', '2024-02-01'],
      \ ['sites/a-very-long-feed-name-indeed', 'gamma', 'Gamma',
      \  '2024-01-01'],
      \ ['books/plato', 'delta', 'Delta', '2023-12-01'],
      \ ]

" The panel's lines for the whole fixture vault.
let g:test_lines = [
      \ '[  B ] 2024-03-01  matklad               Alpha',
      \ '[    ] 2024-02-01  lobsters              Beta, renamed',
      \ '[    ] 2024-01-01  a-very-long-feed-nam  Gamma',
      \ '[RF  ] 2023-12-01  plato                 Delta',
      \ ]

function! Hr(...) abort
  let l:cmd = join(map([g:hr_binary, '-C', g:hr_vault] + copy(a:000),
        \ 'shellescape(v:val)'))
  let l:out = system(l:cmd)
  call assert_equal(0, v:shell_error, l:cmd . ': ' . l:out)
  return l:out
endfunction

" The path of the fixture article whose slug is a:slug.
function! Article(slug) abort
  for [l:rel, l:slug, l:_, l:date] in g:test_articles
    if l:slug ==# a:slug
      return printf('%s/feeds/%s/%s-%s-aaaaaaaa.md', g:hr_vault, l:rel,
            \ l:date, l:slug)
    endif
  endfor
  throw 'no fixture ' . a:slug
endfunction

" Point g:hr_binary at a shell script running a:body with the real hr as
" $HR, so a test can watch or bend what the plugin asks of hr.
function! WrapHr(body) abort
  let l:script = g:test_dir . '/hr'
  call writefile(['#!/bin/sh', 'HR=' . shellescape(s:hr_binary)]
        \ + a:body, l:script)
  call setfperm(l:script, 'rwx------')
  let g:hr_binary = l:script
endfunction

" Log every call to hr, for HrCalls.
function! LogHr() abort
  call WrapHr(['echo "$*" >> ' . shellescape(g:test_dir . '/calls'),
        \ 'exec "$HR" "$@"'])
endfunction

" The hr calls logged since the last HrCalls, without the -C <vault> they
" all start with.
function! HrCalls() abort
  let l:log = g:test_dir . '/calls'
  let l:calls = filereadable(l:log) ? readfile(l:log) : []
  call delete(l:log)
  return map(l:calls, 'substitute(v:val, "^-C \\S\\+ ", "", "")')
endfunction

" An hr whose listings ignore article paths, answering with every article.
function! HrIgnoringPaths() abort
  call WrapHr([
        \ 'for a; do',
        \ '  shift',
        \ '  case $a in list) listing=1;; *.md) [ "$listing" ] && continue;;',
        \ '  esac',
        \ '  set -- "$@" "$a"',
        \ 'done',
        \ 'exec "$HR" "$@"'])
endfunction

" An hr from before `hr list --panel`.
function! HrWithoutPanel() abort
  call WrapHr(['case "$*" in *--panel*)',
        \ '  echo "Error: unknown flag: --panel" >&2; exit 1;;',
        \ 'esac',
        \ 'exec "$HR" "$@"'])
endfunction

function! PanelBuf() abort
  return bufnr('hr://reading-list*')
endfunction

" Open a:slug in the last window, beside the panel g:hr_side keeps on the
" left, or in the only one.
function! EditBeside(slug) abort
  execute winnr('$') . 'wincmd w'
  execute 'edit' fnameescape(Article(a:slug))
endfunction

function! s:setup() abort
  let g:test_dir = resolve(tempname())
  let $HR_HOME = g:test_dir . '/home'
  let g:hr_vault = g:test_dir . '/vault'
  call system(join(map([g:hr_binary, 'init', 'test', g:hr_vault],
        \ 'shellescape(v:val)')))
  for [l:rel, l:slug, l:title, l:date] in g:test_articles
    let l:path = Article(l:slug)
    call mkdir(fnamemodify(l:path, ':h'), 'p')
    call writefile(['---', 'title: "' . l:title . '"',
          \ 'url: "http://x.test/' . l:slug . '"',
          \ 'published: "' . l:date . 'T00:00:00Z"',
          \ 'feed: "' . fnamemodify(l:rel, ':t') . '"', '---', '',
          \ 'one', 'two', 'three'], l:path)
  endfor
  call Hr('bookmark', Article('alpha'), '9:1')
  call Hr('alias', Article('beta'), 'Beta, renamed')
  call Hr('read', Article('delta'))
  call Hr('fav', Article('delta'))
endfunction

function! s:teardown() abort
  " hr#close cannot close the last window, which the panel may be.
  new
  call hr#close()
  silent! %bwipeout!
  execute 'cd' fnameescape(s:root)
  let g:hr_filter = []
  let g:hr_show_read = 1
  let g:hr_binary = s:hr_binary
  call delete(g:test_dir, 'rf')
endfunction

for s:file in glob(s:root . '/test/test_*.vim', 0, 1)
  execute 'source' fnameescape(s:file)
endfor
let s:tests = sort(map(split(execute('function /^Test_'), "\n"),
      \ {_, l -> matchstr(l, '^function \zs\w\+')}))

let s:failed = []
for s:test in s:tests
  let s:before = len(v:errors)
  try
    call s:setup()
    call call(s:test, [])
  catch
    call add(v:errors, s:test . ': ' . v:exception . ' at ' . v:throwpoint)
  endtry
  try
    call s:teardown()
  catch
    call add(v:errors, s:test . ' teardown: ' . v:exception)
  endtry
  if len(v:errors) > s:before
    call add(s:failed, s:test)
  endif
endfor

let s:summary = printf('%s: %d tests, %d failed %s',
      \ has('nvim') ? 'nvim' : 'vim', len(s:tests), len(s:failed),
      \ join(s:failed))
call writefile(v:errors + [s:summary], '/dev/stderr', 'a')
execute empty(v:errors) ? 'qall!' : 'cquit!'
