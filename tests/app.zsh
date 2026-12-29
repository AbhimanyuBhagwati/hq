# The hq app: what a click or a key in its window would run. Nothing is opened: the window is drawn where nobody
# sees it, gets real mouse and key events, and writes down the command instead of running it (HQ_DRY).
here=${0:A:h}; repo=${here:h}
integer ok=0 bad=0
is() { if [[ $2 == $3 ]]; then (( ok++ )); else (( bad++ )); print -r -- "  FAIL $1: got [$2], expected [$3]"; fi }
W=$(mktemp -d); W=${W:A}; trap 'command rm -rf $W' EXIT
$repo/app/build.sh $W/built >$W/build.log 2>&1 || { cat $W/build.log; print "hq app: 0 checks passed, 1 failed (it does not build)"; exit 1 }
bin=$W/built/hq.app/Contents/MacOS/hq

# Three invented projects. Only the second one has a chat to carry on with.
command cat > $W/list.json <<'JSON'
[{"path": "/p/shop", "name": "shop", "parent": "", "chat": "Discount code", "about": "", "last": 1798000000000, "carry": false},
 {"path": "/p/web log", "name": "web log", "parent": "~/Projects", "chat": "", "about": "Notes on bread", "last": 1797000000000, "carry": true},
 {"path": "/p/breadShop", "name": "breadShop", "parent": "", "chat": "", "about": "", "last": 0, "carry": false}]
JSON

# what it is · what is done · the words `hq` should get ("" when nothing should be opened) · more settings
cases=(
  "a click on the first project"         "click:200,184"               "/p/shop"         ""
  "a click on the second"                "click:200,240"               "/p/web log"      ""
  "a click on the third"                 "click:200,296"               "/p/breadShop"    ""
  "its Open button"                      "click:570,184"               "/p/shop"         ""
  "Carry on"                             "down click:480,240"          "-c /p/web log"   ""
  "Return"                               "return"                      "/p/shop"         ""
  "down, down, up, Return"               "down down up return"         "/p/web log"      ""
  "Cmd+Return carries on"                "down cmd-return"             "-c /p/web log"   ""
  "Cmd+Return with no chat just opens"   "cmd-return"                  "/p/shop"         ""
  "typing finds by name first"           "type:bread return"           "/p/breadShop"    ""
  "typing finds by last chat"            "type:discount return"        "/p/shop"         ""
  "nothing found, nothing opened"        "type:zzz return"             ""                ""
  "Escape opens nothing"                 "esc"                         ""                ""
  "without Zed"                          "return"                      "-t /p/shop"      "-withoutZed YES"
)
integer i=0
for what act want more in "${(@)cases}"; do
  (( i++ )); HQ_DRY=$W/$i $bin --list $W/list.json --do $act ${=more:--withoutZed NO} >/dev/null 2>&1 &
done
wait
i=0
for what act want more in "${(@)cases}"; do
  (( i++ )); got=; [[ -r $W/$i ]] && { local -a w=("${(@ps:\t:)$(<$W/$i)}"); is "$what: your own shell runs it" "$w[1] $w[2] $w[3] $w[4]" '/bin/zsh -lic hq "$@" hq'; got="${(j: :)w[5,-1]}" }
  is $what $got $want
done
is "macOS would open it on a click" "$(vtool -show-build $bin 2>/dev/null | awk '/minos/ {print $2}')" 14.0
is "it is signed and whole" "$(codesign --verify --strict $W/built/hq.app 2>&1 && print yes)" yes
is "the list of projects is inside it" "$(cmp $repo/bin/hq-projects $W/built/hq.app/Contents/Resources/hq-projects && print yes)" yes
print "hq app: $ok checks passed, $bad failed"
(( bad == 0 ))
