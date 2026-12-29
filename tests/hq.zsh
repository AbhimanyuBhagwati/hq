# hq: what it asks of cmux and Zed, from inside cmux and from any other terminal.
# Nothing real is opened: cmux, Zed and macOS's `open` are stand-ins (hq-bin) that write down how
# they were called, and the home folder is a scratch one, so no file of yours is read or written.
here=${0:A:h}; path=($here/hq-bin $path)
W=$(mktemp -d); W=${W:A}; trap 'command rm -rf $W' EXIT
real_home=$HOME; real_cache_before=$(command ls -R $real_home/.cache/hq 2>/dev/null | tr '\n' ' ')
unset XDG_CACHE_HOME HQ_CACHE HQ_BEHIND; command mkdir $W/bin; ln -s ${commands[jq]:?jq is needed: brew install jq} $W/bin/jq
path=($here/hq-bin $W/bin /usr/bin /bin /usr/sbin)          # so it does not matter what else is installed on this Mac
export HOME=$W/home; command mkdir -p $HOME $W/cmux.app $W/proj/sub $W/plain "$W/odd name's"
command git init -q $W/proj
export HQ_APP=$W/cmux.app HQ_CLI=$here/hq-bin/cmux HQ_ZED=$here/hq-bin/zed
export HQ_RUNNING=yes HQ_WAIT=0                      # cmux counts as open, except in part 10
export FAKE_CMUX_LOG=$W/cmux.log FAKE_OPEN_LOG=$W/open.log FAKE_ZED_LOG=$W/zed.log FAKE_CMUX_ROWS=$W/rows.json
for stub in open lazygit; do [[ ${commands[$stub]} == $here/hq-bin/$stub ]] || { print "ABORT: the test would use the real $stub"; exit 1 }; done
function y { : }
source ${here:h}/hq.zsh
[[ $_hq_cli == $here/hq-bin/cmux && $_hq_zed == $here/hq-bin/zed ]] || { print "ABORT: the test would use the real cmux or Zed"; exit 1 }

integer ok=0 bad=0
is() { if [[ $2 == $3 ]]; then (( ok++ )); else (( bad++ )); print -r -- "  FAIL $1: got [$2], expected [$3]"; fi }
has() { if [[ $2 == *"$3"* ]]; then (( ok++ )); else (( bad++ )); print -r -- "  FAIL $1: [$3] is not in: [${2[1,400]}]"; fi }
hasnt() { if [[ $2 != *"$3"* ]]; then (( ok++ )); else (( bad++ )); print -r -- "  FAIL $1: [$3] should not be in: [${2[1,400]}]"; fi }
fresh() { command rm -rf $W/cmux.log $W/open.log $W/zed.log $W/rows.json $HOME/.cache; unset CMUX_SURFACE_ID CMUX_SOCKET_PATH CMUX_WORKSPACE_ID FAKE_CMUX_STATUS }
calls() { [[ -r $W/cmux.log ]] && <$W/cmux.log }             # how cmux was called, one call a line, words apart by tabs
handed() { local -a f=($HOME/.cache/hq/open-*.command(N)); print -r -- $f[1] }
layout() { calls | /usr/bin/grep "^new-workspace" | tail -1 | cut -f7 }      # new-workspace --name N --cwd D --layout JSON …
rows() { print -r -- "{\"workspaces\": [$1]}" >| $W/rows.json }
tab=$'\t'

print "── 1. from another terminal: cmux is handed a script"
fresh; out=$(cd $W/proj && hq -t 2>&1); st=$?
is "status" $st 0; has "says what it does" "$out" "Opening"; hasnt "no editor with -t" "$out" "Zed"
f=$(handed); is "one script was written" "$([[ -n $f && -f $f ]] && print yes || print no)" yes
is "the script is yours alone" "$(stat -f %Lp $f)" 700; is "its folder too" "$(stat -f %Lp $f:h)" 700
is "cmux is handed it" "$(<$W/open.log)" "-a${tab}$W/cmux.app${tab}$f"
is "cmux itself was not called yet" "$(calls)" ""
is "Zed was not called" "$([[ -e $W/zed.log ]] && print called || print no)" no
has "the script calls hq-cmux" "$(<$f)" "exec '${here:h}/bin/hq-cmux' --handover '$f' 'open' 'proj' '$W/proj'"

print "── 2. cmux runs that script, inside itself"
CMUX_WORKSPACE_ID=ROW-OF-THE-SCRIPT $f; st=$?
is "status" $st 0; is "the script removed itself" "$([[ -e $f ]] && print there || print gone)" gone
local -a c=("${(@f)$(calls)}")
is "three calls" $#c 3
is "first it looks what is open" "$c[1]" "--json${tab}list-workspaces"
has "then makes the place" "$c[2]" "new-workspace${tab}--name${tab}proj${tab}--cwd${tab}$W/proj${tab}--layout${tab}"
has "… and goes to it" "$c[2]" "${tab}--focus${tab}true"
is "then closes the row the script ran in" "$c[3]" "close-workspace${tab}--workspace${tab}ROW-OF-THE-SCRIPT${tab}--force"

print "── 3. the layout"
l=$(layout)
is "it is JSON" "$(print -r -- $l | jq -r type 2>/dev/null)" object
is "two panes side by side" "$(print -r -- $l | jq -r '.direction + " " + (.children | length | tostring)')" "horizontal 2"
is "left: the agent" "$(print -r -- $l | jq -c '.children[0].pane.surfaces')" '[{"type":"terminal","name":"agent","command":" claude","focus":true}]'
is "right: Git, files, and a shell on top" "$(print -r -- $l | jq -r '[.children[1].pane.surfaces[] | .name + "=" + (.command // "")] | join(",")')" "git= lazygit,files= y,shell="
fresh; (cd $W/plain && hq -t >/dev/null 2>&1); $(handed)
is "not a Git project: no Git tab" "$(layout | jq -r '[.children[1].pane.surfaces[].name] | join(",")')" "files,shell"
fresh; unfunction y; (cd $W/proj && hq -t >/dev/null 2>&1); $(handed)
is "no file browser: no files tab" "$(layout | jq -r '[.children[1].pane.surfaces[].name] | join(",")')" "git,shell"
print "#!/bin/sh" > $W/bin/yazi; chmod +x $W/bin/yazi; rehash
fresh; (cd $W/proj && hq -t >/dev/null 2>&1); $(handed)
is "plain yazi, without its wrapper: a files tab with that" "$(layout | jq -r '.children[1].pane.surfaces[1].command')" " yazi"
command rm $W/bin/yazi; rehash; function y { : }
fresh; (cd $W/proj && hq -c -t >/dev/null 2>&1); $(handed)
is "-c: the agent carries on, or starts if there is nothing to carry on" "$(layout | jq -r '.children[0].pane.surfaces[0].command')" " claude --continue || claude"
fresh; (cd $W/proj && hq -ct >/dev/null 2>&1); $(handed)
is "-ct in one word" "$(layout | jq -r '.children[0].pane.surfaces[0].command')$([[ -e $W/zed.log ]] && print ' zed')" " claude --continue || claude"

print "── 4. with the editor"
fresh; out=$(cd $W/proj && hq 2>&1)
is "Zed gets the folder" "$(<$W/zed.log)" "$W/proj"; has "and it says so" "$out" "in cmux and in Zed"
fresh; out=$(hq $W/proj/sub 2>&1); $(handed)
is "a folder can be named" "$(<$W/zed.log)" "$W/proj/sub"; has "the place is called after it" "$(calls)" "--name${tab}sub${tab}--cwd${tab}$W/proj/sub"
fresh; out=$(cd "$W/odd name's" && hq 2>&1); $(handed)
has "a folder with a space and a quote arrives whole" "$(calls)" "--name${tab}odd name's${tab}--cwd${tab}$W/odd name's${tab}"
fresh; out=$(HQ_ZED=/nonexistent/zed; _hq_zed=/nonexistent/zed; cd $W/proj && hq 2>&1)
has "without Zed it says so" "$out" "Zed is not in /Applications"; is "… and still opens the terminal side" "$([[ -n $(handed) ]] && print yes)" yes

print "── 5. open already: it goes there"
fresh; rows "{\"custom_title\": \"other\", \"current_directory\": \"$W/proj\", \"ref\": \"workspace:1\"}, {\"custom_title\": \"proj\", \"current_directory\": \"$W/proj\", \"ref\": \"workspace:2\"}"
(cd $W/proj && hq -t >/dev/null 2>&1); CMUX_WORKSPACE_ID=TEMP $(handed)
has "the open one is chosen" "$(calls)" "select-workspace${tab}--workspace${tab}workspace:2"; hasnt "no second one is made" "$(calls)" "new-workspace"
has "the script's row is closed all the same" "$(calls)" "close-workspace${tab}--workspace${tab}TEMP${tab}--force"
fresh; rows "{\"custom_title\": \"proj\", \"current_directory\": \"$W/proj/sub\", \"ref\": \"workspace:3\"}"
(cd $W/proj && hq -t >/dev/null 2>&1); $(handed)
has "its terminal went into a folder below: still the same place" "$(calls)" "select-workspace${tab}--workspace${tab}workspace:3"
fresh; rows "{\"custom_title\": \"proj\", \"current_directory\": \"$W/project-two\", \"ref\": \"workspace:4\"}, {\"custom_title\": \"proj\", \"current_directory\": null, \"ref\": \"workspace:5\"}"
(cd $W/proj && hq -t >/dev/null 2>&1); $(handed)
has "the same name in another folder is another place" "$(calls)" "new-workspace"; hasnt "… nothing is chosen" "$(calls)" "select-workspace"
fresh; print -r -- "this is not JSON" >| $W/rows.json
(cd $W/proj && hq -t >/dev/null 2>&1); $(handed)
has "an answer it cannot read: it makes the place" "$(calls)" "new-workspace"

print "── 6. typed inside cmux: no script, a plain call"
fresh; /usr/bin/python3 -I -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' $W/sock
export CMUX_SURFACE_ID=S1 CMUX_SOCKET_PATH=$W/sock CMUX_WORKSPACE_ID=MY-ROW
out=$(cd $W/proj && hq 2>&1); st=$?
is "status" $st 0; is "nothing is said" "$out" ""; is "no script" "$(handed)" ""; is "macOS's open is not used" "$([[ -e $W/open.log ]] && print used || print no)" no
has "the place is made" "$(calls)" "new-workspace${tab}--name${tab}proj"; hasnt "and my own row stays" "$(calls)" "close-workspace"
is "Zed gets the folder" "$(<$W/zed.log)" "$W/proj"
fresh

print "── 7. hq agent"
out=$(cd $W/proj && hq agent fix-login Fix the login, please 2>&1); st=$?
is "status" $st 0; has "says what it does" "$out" "Starting the agent fix-login"; has "… in a copy" "$out" "in a copy of its own"
local -a notes=($HOME/.cache/hq/tasks/hq-*(N)); is "one note for hq-agent-start" $#notes 1
is "the note: folder, copy, name, task" "$(<$notes[1])" "$W/proj"$'\n'"copy"$'\n'"fix-login"$'\n'"Fix the login, please"
$(handed)
has "a row of its own, named after project and agent" "$(calls)" "new-workspace${tab}--name${tab}proj · fix-login${tab}--cwd${tab}$W/proj${tab}--command${tab} hq-agent-start ${notes[1]:t}${tab}--focus${tab}true"
fresh; out=$(cd $W/plain && hq agent 2>&1)
local -a notes=($HOME/.cache/hq/tasks/hq-*(N))
is "no Git project: it works in the folder itself, no name needed" "$(<$notes[1])" "$W/plain"$'\n'"here"$'\n'"agent"; hasnt "… and no copy is promised" "$out" "copy"
fresh; out=$(cd $W/proj && hq agent "two words" 2>&1); st=$?
is "a name that cannot be a branch is refused" $st 1; has "… with an example" "$out" "hq agent fix-login"; is "… and nothing is started" "$(handed)$(calls)" ""
fresh; out=$(cd $W/proj && hq agent -rf 2>&1); is "a name that starts with a dash is refused" $? 1
fresh; export FAKE_CMUX_STATUS=1 CMUX_SURFACE_ID=S1 CMUX_SOCKET_PATH=$W/sock
out=$(cd $W/proj && hq agent late 2>&1); st=$?
is "cmux refuses: status" $st 1; has "… it says so" "$out" "cmux did not take it"
local -a notes=($HOME/.cache/hq/tasks/hq-*(N)); is "… and the note is taken back" $#notes 0
fresh

print "── 8. what cannot work says why"
out=$(hq $W/nowhere 2>&1); is "no such folder: status" $? 1; has "no such folder" "$out" "there is no folder"
out=$(hq a b 2>&1); is "two folders: status" $? 1; has "two folders" "$out" "one folder at most"
out=$(hq -x 2>&1); is "an unknown option: status" $? 1
out=$(_hq_cli=/nonexistent/cmux; hq $W/proj 2>&1); is "no cmux: status" $? 1; has "no cmux" "$out" "cmux is not in /Applications"
is "… and nothing was opened" "$([[ -e $W/open.log || -e $W/zed.log ]] && print opened || print no)" no
out=$(hq help); is "help: four lines" "$(print -r -- $out | wc -l | tr -d ' ')" 4

print "── 9. the script's path is not kept in the history"
_hq_no_history "'/Users/someone/.cache/hq/open-123-456.command'"; is "that line" $? 1
_hq_no_history "git status"; is "any other line" $? 0

print "── 10. cmux is closed: it is started by itself first, so the rows of last time come back"
fresh; out=$(cd $W/proj && HQ_RUNNING=no hq -t 2>&1); st=$?
is "status" $st 0; has "it says so" "$out" "Starting cmux first"; has "and then opens the place" "$out" "Opening"
local -a o=("${(@f)$(<$W/open.log)}")
is "open is called twice" $#o 2
is "first cmux alone, without coming to the front" "$o[1]" "-g${tab}-a${tab}$W/cmux.app"
is "then it is handed the script" "$o[2]" "-a${tab}$W/cmux.app${tab}$(handed)"
fresh; out=$(cd $W/proj && HQ_RUNNING=no hq agent try-it 2>&1)
has "hq agent starts it first too" "$(sed -n 1p $W/open.log)" "-g${tab}-a${tab}$W/cmux.app"
fresh; out=$(cd $W/proj && hq -t 2>&1)
hasnt "cmux open already: no starting" "$out" "Starting cmux"; is "… and open is called once" "$(wc -l < $W/open.log | tr -d ' ')" 1
fresh; CMUX_SURFACE_ID=S CMUX_SOCKET_PATH=$W/in.sock; zmodload zsh/net/socket; zsocket -l $W/in.sock; infd=$REPLY
out=$(cd $W/proj && HQ_RUNNING=no hq -t 2>&1); exec {infd}>&-
hasnt "typed inside cmux: never started" "$out" "Starting cmux"; is "… and open is not called" "$([[ -e $W/open.log ]] && print called || print no)" no
# the wait: over as soon as cmux has made its socket anew, and never longer than HQ_WAIT
zmodload zsh/datetime; fresh; sock=$W/c.sock
( sleep 0.6; zsocket -l $sock; sleep 4 ) &!
float t0=$EPOCHREALTIME; HQ_SOCK=$sock HQ_WAIT=6 _hq_start; float took=$(( EPOCHREALTIME - t0 ))
is "it waits for the socket (0.6 s) and a moment more (1 s), not the whole 6 s" "$(( took > 1.5 && took < 5.0 ))" 1
is "it started cmux behind" "$(<$W/open.log)" "-g${tab}-a${tab}$W/cmux.app"
fresh; t0=$EPOCHREALTIME; HQ_SOCK=$sock HQ_WAIT=1 _hq_start; took=$(( EPOCHREALTIME - t0 ))
is "a socket left over from last time does not count: it waits the full time" "$(( took > 1.8 && took < 5.0 ))" 1

print "── 11. nothing of yours was touched"
is "your own cache folder" "$(command ls -R $real_home/.cache/hq 2>/dev/null | tr '\n' ' ')" "$real_cache_before"
print "hq: $ok checks passed, $bad failed"
(( bad == 0 ))
