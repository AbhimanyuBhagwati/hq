#!/usr/bin/python3 -I
# The list of projects, from a made-up home folder.
import json, os, shutil, subprocess, sys, tempfile, time
tool = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'bin', 'hq-projects')
passed = failed = 0
def check(what, got, want):
    global passed, failed
    if got == want: passed += 1
    else: failed += 1; print('  FAIL %s: got %r, expected %r' % (what, got, want))
home = os.path.realpath(tempfile.mkdtemp())
try:
    def put(path, text='', at=None):
        path = os.path.join(home, path); os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'w', encoding='utf-8') as f: f.write(text)
        if at: os.utime(path, (at, at))
    now = time.time(); row = lambda **d: json.dumps(d) + '\n'
    put('shop/README.md', '# shop\n\n![badge](x.png)\n\nA **small** [web shop](http://x)\n', now - 9000)
    put('Projects/blog/package.json', '{}', now - 5000)
    put('Projects/nothing/notes.txt', 'x')
    put('model/README.md', '# Model'); put('model/config.json', '{}'); put('model/w.safetensors')
    put('Library/thing/README.md', 'x'); put('Documents/secret/README.md', 'read me not')
    os.makedirs(home + '/quiet'); os.makedirs(home + '/shop/.worktrees/fix')
    chats = '.claude/projects/'
    put(chats + 'a/1.jsonl', row(type='user', cwd=home + '/shop') + row(type='ai-title', aiTitle='Old chat'), now - 8000)
    put(chats + 'a/2.jsonl', row(type='user', cwd=home + '/shop') + row(type='x', pad='x' * 400000) + row(type='ai-title', aiTitle='Discount\n code'), now - 100)
    put(chats + 'b/3.jsonl', row(type='user', cwd=home + '/quiet') + row(type='custom-title', customTitle='My name for it') + row(type='ai-title', aiTitle='Its name'), now - 200)
    put(chats + 'c/4.jsonl', row(type='user', cwd=home + '/gone'), now)
    put(chats + 'd/5.jsonl', row(type='user', cwd=home), now)
    put(chats + 'e/6.jsonl', row(type='user', cwd=home + '/shop/.worktrees/fix'), now)
    put(chats + 'f/7.jsonl', 'not json\n[1]\n', now)
    put(chats + 'g/8.jsonl', row(type='user', cwd=home + '/Documents/secret'), now - 300)
    env = {'HOME': home, 'PATH': '/usr/bin:/bin'}
    run = lambda *a: subprocess.run([sys.executable, '-I', tool, *a], env=env, capture_output=True, text=True)
    out = run('--json'); check('it ends well', (out.returncode, out.stderr), (0, ''))
    found = json.loads(out.stdout); by = {p['name']: p for p in found}
    check('the latest first; no model, no copy, nothing gone, not the home folder', [p['name'] for p in found], ['shop', 'quiet', 'secret', 'blog'])
    check('the title of the newest chat, from the end of a long file, on one line', by['shop']['chat'], 'Discount code')
    check('the name you gave a chat wins', by['quiet']['chat'], 'My name for it')
    check('a README line without its markup', by['shop']['about'], 'A small web shop')
    check('Documents is not looked into', by['secret']['about'], '')
    check('there is a chat to carry on with', [by['shop']['carry'], by['blog']['carry']], [True, False])
    check('where it is', [by['shop']['parent'], by['blog']['parent'], by['shop']['path']], ['', '~/Projects', home + '/shop'])
    check('what the app reads is all there', sorted(by['shop']), ['about', 'carry', 'chat', 'last', 'name', 'parent', 'path'])
    check('to read: one line each', len(run().stdout.splitlines()), 4)
    shutil.rmtree(home + '/.claude'); check('without Claude it still finds folders', sorted(p['name'] for p in json.loads(run('--json').stdout)), ['blog', 'shop'])
finally:
    shutil.rmtree(home)
print('hq-projects: %d checks passed, %d failed' % (passed, failed)); sys.exit(failed > 0)
