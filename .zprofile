# A login shell that is interactive reads .zshrc by itself, after this file.
# One that is not (zsh -l -c ...) does not, and gets it here.
if [[ ! -o interactive && -f ~/.zshrc ]]; then
  . ~/.zshrc
fi

# color
export TERM=xterm-256color

# edit
export WORDCHARS="*?_-.[]~=&!#$%^(){}<>"

# go
export GOPATH=$HOME
export PATH=$PATH:$GOPATH/bin

# Set PATH, MANPATH, etc., for Homebrew.
eval "$(/opt/homebrew/bin/brew shellenv)"

# GNU sed as "sed" (gnu-sed of the Brewfile)
export PATH="/opt/homebrew/opt/gnu-sed/libexec/gnubin:$PATH"

# mise: the languages and tools of mise/config.toml, in front of those of
# Homebrew. By shims here, which also work in a shell that shows no prompt;
# .zshrc switches an interactive shell to the real paths.
eval "$("$HOME/.local/bin/mise" activate zsh --shims)"

# commands of this user (mise, tmux-snapshot, tmux-restore)
export PATH=$PATH:$HOME/.local/bin

# clojure
export PATH=$PATH:~/.local/share/nvim/plugged/vim-iced/bin
