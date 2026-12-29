# ─────────────────────────────────────────────────────────────────────────────
#  The inside of `hq agent`: a copy of the project, Claude Code in it, and what happens at the end.
#  Read by hq.zsh. Runs in the row that cmux opened for the agent.
# ─────────────────────────────────────────────────────────────────────────────

# Runs the task that `hq agent` left as a note, in this terminal.
# File format: folder / "here" or "copy" / short name / the task itself (rest of the file)
function hq-agent-start {
  local file=${HQ_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/hq}/tasks/$1
  [[ -n $1 && -r $file ]] || { print "This task was already started. hq agent NAME TASK starts another."; return 1 }
  local -a l=("${(@f)$(<$file)}")
  local dir=$l[1] mode=$l[2] name=$l[3] task="${(pj:\n:)l[4,-1]}"
  command rm -f -- $file
  builtin cd -- $dir || return 1

  local REPLY= origin=
  if [[ $mode == copy ]] && _hq_agent_copy $name; then origin=$REPLY; fi

  [[ $task == -* ]] && task=" $task"          # so it isn't read as an option
  if [[ -n $task ]]; then claude "$task"; else claude; fi

  [[ -n $origin ]] && _hq_agent_finish $origin "$task"
}

# Claude has exited in a separate copy: merge it, keep it or delete it?
function _hq_agent_finish {
  emulate -L zsh
  local root=$1 copy=$PWD branch=$(git branch --show-current 2>/dev/null) key
  local -a lines=("${(@f)2}"); local title=${lines[1][1,72]}
  local project=%B${${root:t}//\%/%%}%b
  [[ -n $branch ]] || return 0
  local -i dirty=$(git status --porcelain | wc -l)
  local -i files=$(git diff --name-only $(git merge-base HEAD $(git -C $root rev-parse HEAD)) | wc -l)
  (( files += $(git ls-files --others --exclude-standard | wc -l) ))

  local what="%B$files%b file$( (( files == 1 )) || print s) changed"; (( files )) || what="nothing was changed"
  print -P "\n  That was a separate copy of $project: $what.\n"
  (( files )) && print -P "    %F{green}m%f  merge it into ${root:t}"
  print -P "    %F{cyan}k%f  keep it for later"
  print -P "    %F{red}d%f  delete it\n"
  print -n "  Which one? "; read -k1 key; print

  case $key in
    m|M)
      (( files )) || return 0
      if (( dirty )); then git add -A && git commit -q -m "${title:-Work from $branch}" || return 1; fi
      if git -C $root rev-parse -q --verify MERGE_HEAD >/dev/null; then      # yours, half done: `merge --abort` below would throw it away
        print -P "\n  %F{yellow}Not merged:%f $project is in the middle of another merge. Finish that first, then: %F{cyan}git merge $branch%f"
        return 0
      fi
      if git -C $root merge -q --no-edit $branch >/dev/null 2>&1; then
        builtin cd -- $root
        git worktree remove $copy && git branch -q -d $branch
        print -P "\n  %F{green}Merged%f into $project. The copy is gone."
      else
        git -C $root merge --abort 2>/dev/null
        print -P "\n  %F{yellow}Not merged:%f $project has changes in the same places. Nothing was lost."
        print -P "  Start a task in $project: \"Merge the branch $branch and sort out the conflicts\"."
      fi ;;
    d|D)
      if (( files )); then
        print -n "  This throws away its $files changed file$( (( files == 1 )) || print s) for good. Delete? (y/N) "
        read -k1 key; print
        [[ $key == [yY] ]] || { print "  Kept."; return 0 }
      fi
      builtin cd -- $root
      git worktree remove --force $copy && git branch -q -D $branch && print "  Deleted." ;;
    *) print -P "  Kept in .worktrees. Later, in $project: %F{cyan}git merge $branch%f merges it, %F{cyan}git worktree list%f shows every copy." ;;
  esac
}

# Makes a separate copy (git worktree + branch) of the project and goes there.
# The copies are in .worktrees/ inside the project, which Git is told to leave out.
# On success REPLY is the original project. If it can't, says why and stays put.
function _hq_agent_copy {
  local name=$1 root dir n=1
  root=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) ||
    { print "Not a git project, so this agent works in the folder itself."; return 1 }
  root=${root:h}
  git -C $root rev-parse --verify -q HEAD >/dev/null ||
    { print "This project has no commits yet, so this agent works in the folder itself."; return 1 }

  while :; do
    dir=$root/.worktrees/$name
    [[ ! -e $dir ]] && ! git -C $root show-ref -q --verify "refs/heads/$name" && break
    name=$1-$(( ++n ))
  done

  # Keep the copies out of the project's own `git status` (local setting, not committed).
  if [[ $dir == $root/.worktrees/* ]] && ! git -C $root check-ignore -q .worktrees/x; then
    print '.worktrees/' >> $root/.git/info/exclude
  fi
  git -C $root worktree add -q -b "$name" "$dir" HEAD ||
    { print "Couldn't make a copy, so this agent works in the folder itself."; return 1 }

  local -i pending=$(git -C $root status --porcelain 2>/dev/null | wc -l)
  (( pending )) && print -P "%F{yellow}Note:%f ${root:t} has $pending unsaved (uncommitted) change$( (( pending > 1 )) && print s). This copy starts without them."
  builtin cd -- $dir
  REPLY=$root
}
