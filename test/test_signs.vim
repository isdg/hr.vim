" The bookmark's gutter sign in an opened article.

function! s:signs() abort
  return map(sign_getplaced(bufnr('%'), {'group': 'hr_bookmark'})[0].signs,
        \ '[v:val.name, v:val.lnum]')
endfunction

function! Test_sign_marks_the_bookmarked_line_on_load() abort
  execute 'edit' fnameescape(Article('alpha'))
  call assert_equal([['HrBookmark', 9]], s:signs())
endfunction

function! Test_no_sign_without_a_bookmark() abort
  execute 'edit' fnameescape(Article('beta'))
  call assert_equal([], s:signs())
endfunction

function! Test_sign_follows_bookmark_and_clear() abort
  execute 'edit' fnameescape(Article('beta'))
  call cursor(10, 1)
  silent call hr#bookmark(0)
  call assert_equal([['HrBookmark', 10]], s:signs())
  silent call hr#bookmark(1)
  call assert_equal([], s:signs())
endfunction

function! Test_empty_sign_text_places_none() abort
  let g:hr_bookmark_sign = ''
  try
    execute 'edit' fnameescape(Article('alpha'))
    call assert_equal([], s:signs())
  finally
    let g:hr_bookmark_sign = 'B'
  endtry
endfunction
