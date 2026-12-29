# ─────────────────────────────────────────────────────────────────────────────
#  hq — your whole coding place with one word
#  install.sh adds one line to ~/.zshrc that reads this file. Works in every terminal.
#  Without a terminal: the hq app (made by app/build.sh) lists your projects, and a click on one runs
#  `hq FOLDER` in a shell of its own.
#
#    hq [FOLDER]          open the place for a project (this folder when none is named)
#                           cmux   a row in its sidebar: Claude Code on the left, and on the right
#                                  tabs with Git, the files and a shell. The sidebar says what
#                                  every agent is doing and marks the ones that wait for you.
#                           Zed    the same folder in the editor, to read and change files
#                         Open already? Then it only goes there.
#    hq -c [FOLDER]       the same, and Claude carries on with the last chat of that folder
#    hq -t [FOLDER]       the terminal side only, no editor
#    hq agent [NAME] [TASK …]
#                         one more agent on this project, as another row in the sidebar. In a Git
#                         project it works in a copy of its own (a worktree) and asks at the end:
#                         merge, keep or delete.
#    hq help
#
#  Needs cmux, jq and Claude Code. Zed, lazygit and yazi are used when they are there.
#  Checks: tests/run
# ─────────────────────────────────────────────────────────────────────────────

typeset -g _hq_app=${HQ_APP:-/Applications/cmux.app}                          # (HQ_APP, HQ_CLI, HQ_ZED, HQ_CACHE, HQ_BEHIND, HQ_RUNNING, HQ_SOCK, HQ_WAIT: for the checks)
typeset -g _hq_cli=${HQ_CLI:-$_hq_app/Contents/Resources/bin/cmux}
typeset -g _hq_zed=${HQ_ZED:-/Applications/Zed.app/Contents/MacOS/cli}
typeset -g _hq_helper=${${(%):-%x}:A:h}/bin/hq-cmux
source ${${(%):-%x}:A:h}/agent.zsh

function _hq_inside { [[ -n $CMUX_SURFACE_ID && -S ${CMUX_SOCKET_PATH:-/nonexistent} ]] }

# Is the cmux app running?  (HQ_RUNNING=yes|no answers for the checks)
function _hq_running {
  [[ -n $HQ_RUNNING ]] && { [[ $HQ_RUNNING == yes ]]; return }
  command pgrep -qf "^${_hq_app}/Contents/MacOS/"
}

# Starts cmux by itself and waits until it is up: its control socket has been made anew (at most
# HQ_WAIT seconds, 10 unless set), and then a moment for the rows of last time to come back.
# Why not let the script below start it: started by being handed a script, cmux 0.65.2 comes up with
# that script's row alone, and the rows you had open last time are gone (seen 2026-12-23).
function _hq_start {
  emulate -L zsh
  local sock=${HQ_SOCK:-$HOME/.local/state/cmux/cmux.sock} was now
  local -i wait=${HQ_WAIT:-10} n
  zmodload -F zsh/stat b:zstat 2>/dev/null
  was="$(zstat +inode $sock 2>/dev/null):$(zstat +mtime $sock 2>/dev/null)"
  command open -g -a $_hq_app || return 1
  for (( n = wait * 5; n > 0; n-- )); do
    if [[ -S $sock ]]; then
      now="$(zstat +inode $sock 2>/dev/null):$(zstat +mtime $sock 2>/dev/null)"
      [[ $now != $was ]] && break
    fi
    command sleep 0.2
  done
  (( wait )) && command sleep 1
  return 0
}

# Has cmux do one thing (the words are hq-cmux's). Inside cmux that is a plain call. From any other
# terminal cmux is handed a script, which it runs in a row of its own, inside itself.
function _hq_cmux {
  emulate -L zsh
  if _hq_inside; then HQ_CLI=$_hq_cli command $_hq_helper "$@"; return; fi
  if ! _hq_running; then
    print -r -- "Starting cmux first, so that it brings back the rows of last time …"
    _hq_start || return 1
  fi
  local dir=${HQ_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/hq} file
  command mkdir -p $dir && command chmod 700 $dir || return 1
  file=$dir/open-$$-$RANDOM.command
  {
    print -r -- '#!/bin/zsh -f'
    print -r -- '# Written by hq for cmux to run once. hq-cmux removes it as its first step.'
    print -r -- "HQ_CLI=${(qq)_hq_cli} exec ${(qq)_hq_helper} --handover ${(qq)file} ${(j: :)${(@qq)@}}"
  } >| $file && command chmod 700 $file && command open ${HQ_BEHIND:+-g} -a $_hq_app $file      # HQ_BEHIND=1: without coming to the front
}

# cmux types the path of that script into a shell. Not worth a line in the history.
function _hq_no_history { [[ $1 != *'/hq/open-'*'.command'* ]] }
autoload -Uz add-zsh-hook && add-zsh-hook zshaddhistory _hq_no_history

# cmux's JSON for the place: the agent left, a pane with tabs right.
function _hq_layout {   # agent-command git(true|false) files-command(empty: no such tab)
  command jq -cn --arg agent $1 --argjson git $2 --arg files "$3" '
    def tab(name; run): {type: "terminal", name: name} + (if run == "" then {} else {command: run} end);
    {direction: "horizontal", split: 0.58, children: [
      {pane: {surfaces: [tab("agent"; $agent) + {focus: true}]}},
      {pane: {surfaces: ((if $git then [tab("git"; " lazygit")] else [] end)
                       + (if $files != "" then [tab("files"; $files)] else [] end)
                       + [tab("shell"; "")])}}]}'
}

function _hq_open {   # folder continue(0|1) editor(0|1)
  emulate -L zsh
  local dir=${1:A} name agent=' claude' git=false files=
  [[ -d $dir ]] || { print -r -- "hq: there is no folder $1"; return 1 }
  [[ -x $_hq_cli ]] || { print "hq: cmux is not in /Applications. Get it with  brew install --cask cmux  and try again."; return 1 }
  (( $+commands[jq] )) || { print "hq: needs jq (brew install jq)."; return 1 }
  name=${dir:t}; [[ $dir == $HOME ]] && name=home
  (( $2 )) && agent=' claude --continue || claude'
  (( $+commands[lazygit] )) && command git -C $dir rev-parse --is-inside-work-tree >/dev/null 2>&1 && git=true
  if (( $+functions[y] )); then files=' y'                 # yazi's own shell wrapper, if you have it
  elif (( $+commands[yazi] )); then files=' yazi'
  fi
  local -i editor=0
  if (( $3 )); then
    if [[ -x $_hq_zed ]]; then command $_hq_zed $dir && editor=1
    else print "hq: Zed is not in /Applications, so only the terminal side opens."
    fi
  fi
  _hq_cmux open $name $dir "$(_hq_layout $agent $git "$files")" || { print "hq: cmux did not take it."; return 1 }
  _hq_inside || print -r -- "Opening ${dir/#$HOME/~} in cmux$( (( editor )) && print ' and in Zed' )."
}

function _hq_agent {   # [name] [task …]
  emulate -L zsh
  setopt extended_glob
  [[ -x $_hq_cli ]] || { print "hq: cmux is not in /Applications. Get it with  brew install --cask cmux  and try again."; return 1 }
  local name=${1:-agent} id=hq-$$-$RANDOM dir=$PWD mode=copy
  (( $# )) && shift
  if [[ $name != [[:alnum:]][[:alnum:]._-]# ]]; then
    print -r -- "hq: the name becomes a Git branch, so only letters, digits, dot, dash and underscore: hq agent fix-login Fix the login"; return 1
  fi
  command git rev-parse --is-inside-work-tree >/dev/null 2>&1 || mode=here
  local tasks=${HQ_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/hq}/tasks
  command mkdir -p $tasks || return 1
  print -r -l -- $dir $mode $name "$*" >| $tasks/$id                        # a note for hq-agent-start, which runs inside cmux
  _hq_cmux agent "${dir:t} · $name" $dir " hq-agent-start $id" || { command rm -f $tasks/$id; print "hq: cmux did not take it."; return 1 }
  _hq_inside || print -r -- "Starting the agent $name for ${dir/#$HOME/~} in cmux$( [[ $mode == copy ]] && print ', in a copy of its own' )."
}

function hq {
  emulate -L zsh
  setopt extended_glob
  local -i again=0 editor=1
  case $1 in
    agent) shift; _hq_agent "$@"; return ;;
    help|-h|--help)
      print -r -- "hq [FOLDER]                open the place: cmux with an agent, a shell, Git and the files; Zed beside it"
      print -r -- "hq -c [FOLDER]             the same, and the agent carries on with the last chat of that folder"
      print -r -- "hq -t [FOLDER]             the terminal side only, no editor"
      print -r -- "hq agent [NAME] [TASK …]   one more agent on this project, in a copy of its own"
      return 0 ;;
  esac
  while [[ $1 == -[ct]## ]]; do
    [[ $1 == *c* ]] && again=1
    [[ $1 == *t* ]] && editor=0
    shift
  done
  if [[ $1 == -* ]] || (( $# > 1 )); then print "hq: one folder at most. hq help lists the rest."; return 1; fi
  _hq_open ${1:-$PWD} $again $editor
}
