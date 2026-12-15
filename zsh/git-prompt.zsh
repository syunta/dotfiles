# The state of the git repository of the current directory, for the prompt:
# set in the variable git_prompt before every prompt, empty outside a
# repository. Use it in PROMPT as ${git_prompt} (needs "setopt prompt_subst").
#
#   (main↓2↑1|+3✖1*2…)   (main|✔)   (:1a2b3c4|✔)
#
#   main   the branch, or ":" and the commit when HEAD is detached
#   ↓2 ↑1  commits behind and ahead of the upstream branch
#   +3     files with staged changes
#   ✖1     files with conflicts
#   *2     files with changes that are not staged
#   …      there are untracked files
#   ✔      none of the four above: the working tree is clean
#
# The same display as zsh-git-prompt (github.com/olivierverdier/zsh-git-prompt)
# with its default settings, from one "git status" a prompt.
autoload -Uz add-zsh-hook colors
colors

_git_prompt_update() {
  emulate -L zsh
  git_prompt=
  local out line branch
  local -i ahead=0 behind=0 staged=0 conflicts=0 changed=0 untracked=0
  # GIT_OPTIONAL_LOCKS=0: do not get in the way of a git command that is running
  out=$(GIT_OPTIONAL_LOCKS=0 command git status --porcelain=v2 --branch 2>/dev/null) || return 0
  for line in "${(@f)out}"; do
    case $line in
      '# branch.head '*) branch=${line#'# branch.head '} ;;
      '# branch.ab '*) ahead=${${line#'# branch.ab +'}%% *} behind=${line##* -} ;;
      '? '*) untracked+=1 ;;
      'u '*) conflicts+=1 ;;
      # "1 XY ..." and "2 XY ..." (renamed): X is the staged change, Y the other
      [12]' '*)
        [[ $line[3] != . ]] && staged+=1
        [[ $line[4] != . ]] && changed+=1 ;;
    esac
  done
  [[ $branch == '(detached)' ]] && branch=:$(command git rev-parse --short HEAD 2>/dev/null)

  local reset="%{${reset_color}%}" green="%{$fg[green]%}" red="%{$fg[red]%}"
  # %{X%G%}: a character outside ASCII, one column wide
  git_prompt="(${green}${branch//\%/%%}${reset}"
  (( behind )) && git_prompt+="%{↓%G%}${behind}${reset}"
  (( ahead )) && git_prompt+="%{↑%G%}${ahead}${reset}"
  git_prompt+="|"
  (( staged )) && git_prompt+="${green}%{+%G%}${staged}${reset}"
  (( conflicts )) && git_prompt+="${red}%{✖%G%}${conflicts}${reset}"
  (( changed )) && git_prompt+="${green}%{*%G%}${changed}${reset}"
  (( untracked )) && git_prompt+="%{…%G%}${reset}"
  (( staged + conflicts + changed + untracked )) || git_prompt+="${green}%{✔%G%}"
  git_prompt+="${reset})"
}
add-zsh-hook precmd _git_prompt_update
