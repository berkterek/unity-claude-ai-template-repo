# module-metrics.py — per-module speed, cost and quality of /orchestrate runs, reproducible.
#
# Usage: python3 -I .claude/scripts/module-metrics.py <transcripts dir> <repo root> [module-substring ...]
#   transcripts dir = ~/.claude/projects/<project-dir>   repo root = the downstream Unity repo
#
# Sources (each number traceable):
#   - runs:   transcripts, one run = one `/orchestrate <plan>` command until the next command / session end
#   - tasks:  ids passed to task-done.sh in that run's Bash calls (EVENTS.jsonl timestamps are written by the
#             agent and are not reliable — never used for time)
#   - time:   active = wall clock - human wait (assistant turn end -> next real user message)
#   - cost:   units = cacheRead*0.1 + cacheWrite*1.25 + input + output*5 (same as pipeline-breakdown.py),
#             main session + every subagent started inside the run window
#   - size:   git commits whose subject ends with "— <module slug>": files touched, lines added outside docs/,
#             [Test]/[UnityTest] attributes added
#   - quality: EVENTS.jsonl lines between this module's first ORCHESTRATION_STARTED and the next module's
import json, glob, os, re, sys, subprocess, collections, datetime

TDIR, REPO = sys.argv[1], sys.argv[2]
FILTER = sys.argv[3:]

def U(u): return u.get('cache_read_input_tokens', 0)*.1 + u.get('cache_creation_input_tokens', 0)*1.25 + u.get('input_tokens', 0) + u.get('output_tokens', 0)*5
def T(s): return datetime.datetime.fromisoformat(s.replace('Z', '+00:00'))
def txt(c):
    if isinstance(c, str): return c
    return '\n'.join(x.get('text', '') for x in c or [] if isinstance(x, dict) and x.get('type') == 'text')

def subagents(sess):
    out = []
    for m in glob.glob(sess[:-6] + '/subagents/*.meta.json'):
        p = m[:-10] + '.jsonl'
        if not os.path.exists(p): continue
        meta = json.load(open(m)); seen = set(); u = 0.0; first = None
        for line in open(p, errors='ignore'):
            try: o = json.loads(line)
            except Exception: continue
            first = first or o.get('timestamp')
            mm = o.get('message') or {}
            if o.get('type') == 'assistant' and mm.get('id') and mm['id'] not in seen and 'usage' in mm:
                seen.add(mm['id']); u += U(mm['usage'])
        if first: out.append((T(first), meta.get('agentType') or '?', u))
    return out

MODDIRS = sorted(os.listdir(os.path.join(REPO, 'docs/modules'))) if os.path.isdir(os.path.join(REPO, 'docs/modules')) else []
def module_of(arg):
    """`/orchestrate` args are a path (docs/modules/04-x/plan.md) or a bare module number (04)."""
    m = re.search(r'modules/([^/\s]+)', arg)
    if m: return m.group(1)
    n = re.search(r'\b(\d+)\b', arg)
    if n:
        for d in MODDIRS:
            if re.match(r'0*%d-' % int(n.group(1)), d): return d
    return '?'

TASK_RE = re.compile(r'task-done\.sh\s+\S+\s+(T[0-9A-Za-z]+(?:,T[0-9A-Za-z]+)*)')
runs = []
for sess in glob.glob(TDIR + '/*.jsonl'):
    cur = None; seen = set(); last_asst = None; pending = {}
    def close():
        if cur: runs.append(cur)
    for line in open(sess, errors='ignore'):
        try: o = json.loads(line)
        except Exception: continue
        t = o.get('timestamp'); mm = o.get('message') or {}; c = mm.get('content')
        if o.get('type') == 'user':
            s = c if isinstance(c, str) else txt(c)
            cmd = re.search(r'<command-name>/?([\w:-]+)</command-name>', s or '')
            if cmd and cmd.group(1) not in ('model', 'context', 'cost', 'status', 'compact', 'clear'):
                close(); cur = None
                if cmd.group(1) == 'orchestrate':
                    a = re.search(r'<command-args>(.*?)</command-args>', s, re.S)
                    plan = (a.group(1).strip() if a else '')
                    cur = dict(sess=sess, plan=plan, module=module_of(plan), start=T(t), end=T(t),
                               human=0.0, main=0.0, turns=0, tasks=set())
                last_asst = None; continue
            if cur and isinstance(c, list):
                for x in c:
                    if isinstance(x, dict) and x.get('type') == 'tool_result' and x.get('tool_use_id') in pending:
                        ids = pending.pop(x['tool_use_id'])
                        if not x.get('is_error'): cur['tasks'].update(ids)
            is_tool = isinstance(c, list) and any(isinstance(x, dict) and x.get('type') == 'tool_result' for x in c)
            real = s and not s.startswith('<task-notification') and not s.lstrip().startswith('<system-reminder') \
                and 'Another Claude session sent a message' not in s[:80]
            if cur and not is_tool and real and last_asst and t:
                cur['human'] += (T(t) - last_asst).total_seconds()/60
        if not cur: continue
        if t: cur['end'] = T(t)
        if o.get('type') == 'assistant':
            if t: last_asst = T(t)
            if mm.get('id') and mm['id'] not in seen and 'usage' in mm:
                seen.add(mm['id']); cur['main'] += U(mm['usage']); cur['turns'] += 1
            for x in c if isinstance(c, list) else []:
                if isinstance(x, dict) and x.get('type') == 'tool_use' and x.get('name') == 'Bash':
                    for g in TASK_RE.findall(x.get('input', {}).get('command', '')):
                        pending.setdefault(x['id'], []).extend(g.split(','))
    close()

subs = {}
for r in runs:
    if r['sess'] not in subs: subs[r['sess']] = subagents(r['sess'])
    inwin = [s for s in subs[r['sess']] if r['start'] <= s[0] <= r['end']]
    r['sub'] = sum(s[2] for s in inwin); r['spawns'] = collections.Counter(s[1] for s in inwin)
    r['wall'] = (r['end'] - r['start']).total_seconds()/60
    r['active'] = max(r['wall'] - r['human'], 0)

# git size per module slug (folder name minus the leading number)
def git_size(slug):
    out = subprocess.run(['git', '-C', REPO, 'log', '--format=@@%H %s', '--numstat'], capture_output=True, text=True).stdout
    files = set(); added = 0; commits = 0; tests = 0; take = False; hashes = []
    for line in out.splitlines():
        if line.startswith('@@'):
            take = line.rstrip().endswith('— ' + slug)
            if take: commits += 1; hashes.append(line[2:42])
            continue
        if take and line.strip():
            p = line.split('\t')
            if len(p) == 3 and not p[2].startswith('docs/') and not p[2].endswith('.meta'):
                files.add(p[2]); added += int(p[0]) if p[0].isdigit() else 0
    for h in hashes:
        d = subprocess.run(['git', '-C', REPO, 'show', '--format=', '-U0', h, '--', '*Tests.cs'], capture_output=True, text=True).stdout
        tests += len(re.findall(r'^\+\s*\[(?:Test|UnityTest)\b', d, re.M))
    return commits, len(files), added, tests

# quality signals from EVENTS, segmented by module
ev = []
for l in open(os.path.join(REPO, 'docs/EVENTS.jsonl'), errors='ignore'):
    try: ev.append(json.loads(l))
    except Exception: pass
q = collections.defaultdict(collections.Counter); curmod = None
for e in ev:
    if e.get('event') == 'ORCHESTRATION_STARTED':
        m = re.search(r'modules/([^/]+)/', e.get('plan', '')); curmod = m.group(1) if m else curmod
    if not curmod: continue
    k = e.get('event')
    if k == 'VERIFIER_RESULT': q[curmod]['verifier_runs'] += 1; q[curmod]['verifier_fixed'] += e.get('result') == 'fixed'
    elif k in ('TASK_BLOCKED', 'FOLLOWUP', 'REVIEW_FINDING_REJECTED', 'RALPH_FIX', 'FIX_COMPLETED', 'REVIEW_OVERRIDE',
               'REVIEW_GAP_DISMISSED', 'PLAN_AMENDED'): q[curmod][k] += 1

mods = collections.OrderedDict()
for r in sorted(runs, key=lambda r: r['start']):
    if FILTER and not any(f in r['module'] for f in FILTER): continue
    mods.setdefault(r['module'], []).append(r)

print('## Runs')
print('| module | start (UTC) | plan | tasks | wall min | human min | active min | main M | sub M | spawns |')
print('|---|---|---|---|---|---|---|---|---|---|')
for m, rs in mods.items():
    for r in rs:
        print(f"| {m[:22]} | {r['start']:%m-%d %H:%M} | {os.path.basename(r['plan'])} | {len(r['tasks'])} | {r['wall']:.0f} | "
              f"{r['human']:.0f} | {r['active']:.0f} | {r['main']/1e6:.2f} | {r['sub']/1e6:.2f} | {sum(r['spawns'].values())} |")

print('\n## Modules')
print('| module | tasks | active min | min/task | M/task | spawns/task | main share | commits | files | +lines (code) | tests added | lines/task | min/100 lines |')
print('|---|---|---|---|---|---|---|---|---|---|---|---|---|')
for m, rs in mods.items():
    tasks = set().union(*[r['tasks'] for r in rs]); n = len(tasks) or 1
    act = sum(r['active'] for r in rs); main = sum(r['main'] for r in rs); sub = sum(r['sub'] for r in rs)
    sp = sum(sum(r['spawns'].values()) for r in rs)
    slug = re.sub(r'^\d+-', '', m)
    c, f, a, te = git_size(slug)
    print(f"| {m} | {len(tasks)} | {act:.0f} | {act/n:.2f} | {(main+sub)/n/1e6:.3f} | {sp/n:.2f} | {main/max(main+sub,1):.0%} | "
          f"{c} | {f} | {a} | {te} | {a/n:.0f} | {act/max(a,1)*100:.2f} |")

print('\n## Quality signals (EVENTS.jsonl)')
keys = ['verifier_runs', 'verifier_fixed', 'TASK_BLOCKED', 'FOLLOWUP', 'REVIEW_FINDING_REJECTED', 'REVIEW_OVERRIDE',
        'REVIEW_GAP_DISMISSED', 'RALPH_FIX', 'FIX_COMPLETED', 'PLAN_AMENDED']
print('| module | ' + ' | '.join(keys) + ' |'); print('|---' * (len(keys)+1) + '|')
for m in mods:
    print(f'| {m} | ' + ' | '.join(str(q[m][k]) for k in keys) + ' |')

print('\n## Spawns by agent type')
for m, rs in mods.items():
    tot = collections.Counter()
    for r in rs: tot.update(r['spawns'])
    print(f"- {m}: " + ', '.join(f'{k} {v}' for k, v in tot.most_common()))
