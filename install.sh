#!/bin/zsh -f
# ─────────────────────────────────────────────────────────────────────────────
#  Sets hq up for you, and takes it away again.
#
#    ./install.sh             says what is missing, builds the hq app into ~/Applications,
#                             and adds one line to ~/.zshrc (a copy of it is kept as .zshrc.before-hq)
#    ./install.sh --no-app    the command only
#    ./install.sh --remove    takes the line and the app away
#
#  It installs nothing else and asks for no password. This folder has to stay where it is.
# ─────────────────────────────────────────────────────────────────────────────
emulate -R zsh
here=${0:A:h}; rc=${ZDOTDIR:-$HOME}/.zshrc; app=$HOME/Applications/hq.app; mark='# hq (added by its install.sh)'
[[ $OSTYPE == darwin* ]] || { print "hq needs a Mac: cmux is a Mac app."; exit 1 }
[[ $# == 0 || $1 == --no-app || $1 == --remove ]] || { print "./install.sh [--no-app | --remove]"; exit 1 }
function ours { [[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' $app/Contents/Info.plist 2>/dev/null) == app.hq.place ]] }
function without { [[ -r $rc ]] && /usr/bin/grep -vF -- $mark $rc; return 0 }      # .zshrc without our line

if [[ $1 == --remove ]]; then
  if [[ -r $rc ]] && /usr/bin/grep -qF -- $mark $rc; then rest="$(without; print x)"; print -rn -- "${rest%x}" >| $rc && print "The line is out of $rc."; fi
  ours && command rm -rf $app && print "The app is gone."
  print "hq is removed. This folder is still here: $here"
  exit 0
fi

path+=(/opt/homebrew/bin /usr/local/bin $HOME/.local/bin $HOME/.claude/local)
need=() nice=()
[[ -d /Applications/cmux.app ]] || need+=("brew install --cask cmux")
(( $+commands[jq] )) || need+=("brew install jq")
(( $+commands[claude] )) || need+=("Claude Code: https://code.claude.com")
[[ -d /Applications/Zed.app ]] || nice+=("brew install --cask zed      the editor beside it")
(( $+commands[lazygit] )) || nice+=("brew install lazygit         the git tab")
(( $+commands[yazi] )) || nice+=("brew install yazi            the files tab")
(( $#need )) && print -l "hq needs these first:" "  "$^need ""
(( $#nice )) && print -l "It works without these, and is better with them:" "  "$^nice ""

if [[ $1 != --no-app ]]; then
  if [[ -e $app ]] && ! ours; then print "There is another app called hq in ~/Applications. It stays, and this one is not built."
  elif ! xcode-select -p >/dev/null 2>&1; then print "The app needs Apple's command line tools: xcode-select --install, then ./install.sh again."
  else print "Building the app …"; $here/app/build.sh >/dev/null && print "The app is in ~/Applications: click hq." || print "The app did not build. The command works without it."
  fi
fi

line="source ${(qq)here}/hq.zsh   $mark"
if [[ -r $rc ]] && /usr/bin/grep -qxF -- $line $rc; then print "$rc has the line already."
else
  if [[ -e $rc ]]; then [[ -e $rc.before-hq ]] || command cp -p $rc $rc.before-hq || exit 1; fi
  rest="$(without; print x)"; rest=${rest%x}
  [[ -z $rest || $rest == *$'\n' ]] || rest+=$'\n'
  print -r -- "$rest$line" >| $rc || exit 1
  print "Added one line to $rc."
fi
print "Open a new terminal and type hq in a project folder."
