#!/bin/sh
# Link the files of this repository into the home directory. Safe to run again.
#   usage: sh create_symlink.sh
# "mise run setup" runs it, between the Homebrew packages and the mise tools.
repo=$(cd "$(dirname "$0")" && pwd)

# link FILE PATH: make PATH a link to FILE of this repository. A file or a link
# that is there is replaced; a directory that is no link is left alone.
link() {
  if [ -d "$2" ] && [ ! -L "$2" ]; then
    echo "skipped $2: a directory is there" >&2
    return
  fi
  mkdir -p "$(dirname "$2")"
  ln -sfn "$repo/$1" "$2"
}

link .gitconfig ~/.gitconfig
link .gitignore_global ~/.gitignore_global
link .tmux.conf ~/.tmux.conf
link .vimrc ~/.vimrc
link .zprofile ~/.zprofile
link .zshrc ~/.zshrc
link .ghci ~/.ghci
link init.vim ~/.config/nvim/init.vim
link mise/config.toml ~/.config/mise/config.toml
link bin/tmux-snapshot ~/.local/bin/tmux-snapshot
link bin/tmux-restore ~/.local/bin/tmux-restore
link zsh/tmux-pane-command.zsh ~/.config/zsh/tmux-pane-command.zsh
link zsh/git-prompt.zsh ~/.config/zsh/git-prompt.zsh
link claude/hooks/tmux-claude-state.sh ~/.claude/hooks/tmux-claude-state.sh

# GnuPG: only its configuration is linked. The keys and the state stay in
# ~/.gnupg, a directory of its own, out of this repository.
if [ -L ~/.gnupg ]; then
  echo "skipped ~/.gnupg: it is a link; make it a directory that holds what the link points to" >&2
else
  mkdir -p ~/.gnupg && chmod 700 ~/.gnupg
  link .gnupg/gpg-agent.conf ~/.gnupg/gpg-agent.conf
fi

# GNU sed as "sed" (gnu-sed of the Brewfile). /usr/local/bin may need sudo.
if [ ! -e /usr/local/bin/sed ] && command -v gsed > /dev/null; then
  ln -s "$(command -v gsed)" /usr/local/bin/sed ||
    echo "not linked: /usr/local/bin/sed (run this script again with sudo)" >&2
fi
