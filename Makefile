.PHONY: test test-vim test-nvim

# Each run builds throwaway vaults with the real hr: $HR_BIN, else hr.
test: test-vim test-nvim

test-vim:
	vim -Nu NONE -i NONE -es -S test/run.vim

test-nvim:
	nvim --headless -u NONE -i NONE -S test/run.vim
