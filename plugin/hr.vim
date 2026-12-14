" ============================================================
"                          hr.vim
" ============================================================
" A reading-list sidebar backed by the `hr` CLI.
" Works in both Vim 8+ and Neovim (pure Vimscript, no Lua).
"
" Configuration (set before the plugin loads, or any time):
"   g:hr_binary     CLI name/path            (default "hr")
"   g:hr_vault      vault dir; ""/unset      (default: as hr resolves)
"   g:hr_side       "left" | "right"         (default "left")
"   g:hr_width      sidebar columns          (default 60)
"   g:hr_show_read  1 = include read items   (default 1)
"   g:hr_filter     extra `hr list` flags    (default [])
"   g:hr_track_opens  1 = log opens for `hr recent` (default 1)
"   g:hr_resume     1 = open articles at their bookmark (default 1)
"   g:hr_bookmark_sign  sign on the bookmarked line, "" = none (default "B")
"
" Commands:
"   :Hr / :HrToggle   toggle the sidebar
"   :HrOpen :HrClose  open / close it
"   :HrStart          open panel only (entry point for the `hr` CLI)
"   :HrRefresh        re-fetch the list
"   :HrSync           sync feeds + refresh
"   :HrFilter         set/report the flags scoping the panel
"   :HrView {view}    switch view: recent, bookmarks or --fav
"
" :Hr, :HrToggle, :HrOpen and :HrStart take optional `hr list` flags that
" scope the panel, e.g. `:Hr --group books` or `:HrStart --feed matklad
" --unread`. hr owns the vocabulary; the plugin only forwards, so any flag
" `hr list` accepts works, and so does a date: `:Hr 3m..`. `:HrFilter clear`
" clears the scope. A leading `recent`
" switches the panel to `hr recent`, newest open first: `:Hr recent`.

if exists('g:loaded_hr')
  finish
endif
let g:loaded_hr = 1

let g:hr_binary       = get(g:, 'hr_binary', 'hr')
let g:hr_vault        = get(g:, 'hr_vault', '')
let g:hr_side         = get(g:, 'hr_side', 'left')
let g:hr_width        = get(g:, 'hr_width', 60)
let g:hr_show_read    = get(g:, 'hr_show_read', 1)
" Extra `hr list` flags scoping the panel: a list (['--group','books']) or a
" whitespace-separated string ('--group books').
let g:hr_filter       = get(g:, 'hr_filter', [])
" Corruption marking inside opened articles:
"   g:hr_corrupt_maps    1 = install buffer-local maps (default 1)
"   g:hr_corrupt_prefix  key prefix for those maps    (default "<leader>n")
let g:hr_corrupt_maps   = get(g:, 'hr_corrupt_maps', 1)
let g:hr_corrupt_prefix = get(g:, 'hr_corrupt_prefix', '<leader>n')
" Log each vault article loaded into a buffer, so `hr recent` lists it.
let g:hr_track_opens    = get(g:, 'hr_track_opens', 1)
" Put the cursor on an article's bookmark when it loads.
let g:hr_resume         = get(g:, 'hr_resume', 1)
" The gutter sign on the bookmarked line; "" places none. The priority
" outranks gitsigns' and vim-gitgutter's, so it sits left of them.
let g:hr_bookmark_sign  = get(g:, 'hr_bookmark_sign', 'B')
let g:hr_bookmark_sign_priority = get(g:, 'hr_bookmark_sign_priority', 20)

highlight default link HrBookmarkSign SignColumn
augroup hr_highlights
  autocmd!
  autocmd ColorScheme * highlight default link HrBookmarkSign SignColumn
augroup END

augroup hr_track_opens
  autocmd!
  autocmd BufReadPost *.md call hr#on_read(expand('<afile>:p'))
augroup END

" The four openers take optional `hr list` flags; passing none leaves the
" current filter alone, so <leader>Hr keeps toggling the view you set up.
command! -bar -nargs=* Hr        call hr#toggle(<q-args>)
command! -bar -nargs=* HrToggle  call hr#toggle(<q-args>)
command! -bar -nargs=* HrOpen    call hr#open(<q-args>)
command! -bar -nargs=0 HrClose   call hr#close()
command! -bar -nargs=* HrStart   call hr#start(<q-args>)
command! -bar -nargs=0 HrRefresh call hr#refresh()
command! -bar -nargs=0 HrSync    call hr#sync()
command! -bar -nargs=* HrFilter  call hr#filter(<q-args>)
" Switch the panel's view (recent, bookmarks, --fav) from anywhere.
command! -bar -nargs=1 -complete=customlist,hr#view_complete
      \ HrView call hr#toggle_view(<q-args>)

" Corruption marking — usable in any saved article buffer. :HrCorrupt is
" range-aware, so it works straight from a visual selection (:'<,'>HrCorrupt)
" and takes an optional note; :HrCorruptUndo drops the most recent mark.
command! -bar -range -nargs=? HrCorrupt     call hr#corrupt(<q-args>)
command! -bar          -nargs=0 HrCorruptUndo call hr#corrupt_undo()

" Jump from an opened article to its row in the feed panel.
command! -bar -nargs=0 HrLocate call hr#locate()

" Reading place: :HrBookmark saves the cursor (! clears), :HrResume
" opens the most recently bookmarked article there.
command! -bar -bang -nargs=0 HrBookmark call hr#bookmark(<bang>0)
command! -bar       -nargs=0 HrResume   call hr#resume()

" <Plug> targets so a config can bind its own keys (the buffer-local
" defaults installed on opened articles point at these).
xnoremap <silent> <Plug>(HrCorrupt)     :<C-u>call hr#corrupt('')<CR>
xnoremap <silent> <Plug>(HrCorruptNote) :<C-u>call hr#corrupt(input('corruption note: '))<CR>
nnoremap <silent> <Plug>(HrCorruptUndo) :<C-u>call hr#corrupt_undo()<CR>
nnoremap <silent> <Plug>(HrLocate)      :<C-u>call hr#locate()<CR>
nnoremap <silent> <Plug>(HrBookmark)    :<C-u>call hr#bookmark(0)<CR>
nnoremap <silent> <Plug>(HrResume)      :<C-u>call hr#resume()<CR>
