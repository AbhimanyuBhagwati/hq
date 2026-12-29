# install.sh in a scratch home folder: the one line, twice, and away again.
here=${0:A:h}; W=$(mktemp -d); W=${W:A}; trap 'command rm -rf $W' EXIT
export HOME=$W/home; unset ZDOTDIR; command mkdir -p $HOME; rc=$HOME/.zshrc
integer ok=0 bad=0
is() { if [[ $2 == $3 ]]; then (( ok++ )); else (( bad++ )); print -r -- "  FAIL $1: got [$2], expected [$3]"; fi }
print -rn -- $'# mine\nalias a=b' > $rc; before=$(<$rc)          # no line end at the end, as editors sometimes leave it
$here/../install.sh --no-app >/dev/null; is "status" $? 0
is "your lines are still there, and one more" "$(sed -n 1,2p $rc) $(wc -l < $rc | tr -d ' ')" "$before 3"
is "a copy of the old file" "$(<$rc.before-hq)" "$before"
$here/../install.sh --no-app >/dev/null; is "a second time changes nothing" "$(wc -l < $rc | tr -d ' ')" 3
is "a new shell knows hq" "$(/bin/zsh -ic 'hq help' 2>/dev/null | wc -l | tr -d ' ')" 4
is "and its helper is found" "$(/bin/zsh -ic 'print -r -- $_hq_helper' 2>/dev/null)" "${here:h}/bin/hq-cmux"
mkdir -p $HOME/Applications/hq.app/Contents; print x > $HOME/Applications/hq.app/Contents/mine
$here/../install.sh --remove >/dev/null; is "removed: your lines as before" "$(<$rc)" "$before"
is "another app called hq is left alone" "$(<$HOME/Applications/hq.app/Contents/mine)" x
$here/../install.sh | /usr/bin/grep -q "another app called hq"; is "… and never written over" "$? $(<$HOME/Applications/hq.app/Contents/mine)" "0 x"
command rm -rf $rc $HOME/Applications; $here/../install.sh --no-app >/dev/null; is "no .zshrc yet: it makes one" "$(wc -l < $rc | tr -d ' ')" 1
print "install: $ok checks passed, $bad failed"
(( bad == 0 ))
