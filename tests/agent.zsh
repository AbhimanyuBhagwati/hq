# hq agent, the inside: the copy of the project, and merge, keep or delete at the end. In scratch Git projects, with a
# stand-in for Claude that writes one file. The questions are answered through a terminal of the check's own (zpty).
here=${0:A:h}; W=$(mktemp -d); W=${W:A}; trap 'command rm -rf $W' EXIT
export HOME=$W/home HQ_CACHE=$W/cache GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=T GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=T GIT_COMMITTER_EMAIL=t@example.com
unset XDG_CONFIG_HOME GIT_DIR GIT_WORK_TREE; command mkdir -p $HOME $W/cache/tasks $W/bin
zmodload zsh/zpty zsh/datetime; setopt extended_glob
integer ok=0 bad=0
is() { if [[ $2 == $3 ]]; then (( ok++ )); else (( bad++ )); print -r -- "  FAIL $1: got [$2], expected [$3]"; fi }
has() { if [[ $2 == *"$3"* ]]; then (( ok++ )); else (( bad++ )); print -r -- "  FAIL $1: [$3] is not in: [${2[1,600]}]"; fi }
print -r -- '#!/bin/sh
printf "%s" "$1" > "$CLAUDE_SAW"
[ -z "$CLAUDE_WRITES" ] || echo "from the agent" > "$CLAUDE_WRITES"' > $W/bin/claude; chmod +x $W/bin/claude
project() { command rm -rf $W/$1; command git init -q -b main $W/$1; print one > $W/$1/a.txt; git -C $W/$1 add -A; git -C $W/$1 commit -q -m first }
# hear [PATTERN]: adds what the terminal says to $said, until PATTERN comes, the program ends, or 15 seconds are over
hear() {
  local chunk; float end=$(( EPOCHREALTIME + 15 ))
  while (( EPOCHREALTIME < end )); do
    if zpty -r -t job chunk; then said+=$chunk; [[ -n $1 && $said == *$~1 ]] && return 0
    elif ! zpty -t job; then [[ -z $1 ]]; return
    else sleep 0.02; fi
  done
  print -r -- "  (waited 15 s for: ${1:-the end})"; return 1
}
# Starts zsh commands in that terminal. (exec: or this script's own clean-up would run in there as well)
start() { said=; zpty job "exec env PATH=$W/bin:/usr/bin:/bin CLAUDE_SAW=$W/saw CLAUDE_WRITES=$writes TERM=xterm /bin/zsh -f -c 'source ${here:h}/agent.zsh; $1'" }
# answer KEYS: one key for each question, then listens to the end
answer() { local key; for key in ${(s::)1}; do hear '(Which one\? |\(y/N\) )' && zpty -w -n job $key; done; hear; zpty -d job }
# agent PROJECT NAME TASK KEYS: runs the task as cmux would; what was said is in $said
agent() { print -r -l -- $W/$1 ${mode:-copy} $2 "$3" > $W/cache/tasks/t1; start 'hq-agent-start t1'; answer "$4" }

print "── merge"
project p1; writes=new.txt agent p1 fix-login "Fix the login" m
is "Claude gets the task" "$(<$W/saw)" "Fix the login"
has "it says what changed" $said "1"; has "it says merged" $said "Merged"
is "the file is in the project" "$(cat $W/p1/new.txt 2>&1)" "from the agent"
is "the commit has the task as its name" "$(git -C $W/p1 log -1 --format=%s)" "Fix the login"
is "the copy is gone" "$([[ -e $W/p1/.worktrees/fix-login ]] && print there || print gone)" gone
is "so is its branch" "$(git -C $W/p1 branch --list fix-login)" ""
is "the note is gone" "$(ls $W/cache/tasks)" ""
is "the project is clean, no .worktrees in it" "$(git -C $W/p1 status --porcelain)" ""

print "── keep"
project p2; writes=new.txt agent p2 idea "Try it" k
has "it says how to go on" $said "git merge idea"
is "the copy stays" "$(cat $W/p2/.worktrees/idea/new.txt 2>&1)" "from the agent"
is "the project is as it was" "$(ls $W/p2)" "a.txt"
is "the copies do not show in git status" "$(git -C $W/p2 status --porcelain)" ""
writes=new.txt agent p2 idea "Again" k
is "the same name again gets a number" "$([[ -d $W/p2/.worktrees/idea-2 ]] && print yes)" yes

print "── delete"
project p3; writes=new.txt agent p3 bad "Bad idea" dn
has "it asks once more" $said "for good"; is "n: everything stays" "$(cat $W/p3/.worktrees/bad/new.txt 2>&1)" "from the agent"
writes=new.txt agent p3 worse "Worse idea" dy
has "y: deleted" $said "Deleted"; is "the copy is gone" "$([[ -e $W/p3/.worktrees/worse ]] && print there || print gone)" gone
is "the project is as it was" "$(ls $W/p3)" "a.txt"

print "── when a merge cannot be made"
project p4; writes=a.txt agent p4 clash "Change a" k
print other > $W/p4/a.txt; git -C $W/p4 commit -qam "changed here too"; (cd $W/p4/.worktrees/clash && git commit -qam "changed there")
print third > $W/p4/.worktrees/clash/b.txt
writes= start "cd $W/p4/.worktrees/clash; _hq_agent_finish $W/p4 clash"; answer m
has "the same places changed: it says so" $said "Not merged"
is "the project is as it was" "$(<$W/p4/a.txt) $(git -C $W/p4 status --porcelain)" "other "
is "the agent's work is still there" "$(git -C $W/p4 show clash:a.txt)" "from the agent"
# Your own merge, half done, with one conflict already sorted out by hand
git -C $W/p4 merge clash >/dev/null 2>&1 || true; print "sorted out by hand" > $W/p4/a.txt
writes=new.txt agent p4 more "More" m
has "your own merge is in the way: it says so" $said "middle of another merge"
is "… and it is not touched" "$(<$W/p4/a.txt)" "sorted out by hand"
is "… it is still going on" "$(git -C $W/p4 rev-parse -q --verify MERGE_HEAD >/dev/null && print yes)" yes

print "── no copy possible"
command mkdir $W/plain; mode=here writes=new.txt agent plain agent "" ""
is "no Git project: it works in the folder itself" "$(cat $W/plain/new.txt 2>&1)" "from the agent"
command git init -q $W/empty; writes=new.txt agent empty first "" ""
has "no commits yet: it says so" $said "no commits yet"; is "… and works in the folder itself" "$(cat $W/empty/new.txt 2>&1)" "from the agent"
project p5; writes= agent p5 look "-v is what I mean" k
is "a task that starts with a dash is not read as an option" "$(<$W/saw)" " -v is what I mean"; has "nothing changed: it says so" $said "nothing was changed"
print "hq agent: $ok checks passed, $bad failed"
(( bad == 0 ))
