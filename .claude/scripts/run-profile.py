# run-profile.py — where the wall-clock time of /orchestrate runs goes.
#
# Usage: python3 -I .claude/scripts/run-profile.py <transcripts dir> <module-substring> [more ...]
#
# Every transcript (main session and each subagent) is walked line by line:
#   - model time  = from a tool_result / user line to the next assistant line (the model generating)
#   - tool time   = from a tool_use to its tool_result, bucketed by tool (Unity MCP, Codex, git, tests ...)
# Main session gaps that end in a real user message are human wait; gaps that end in a
# <task-notification> are "waiting for background agents" (already covered by subagent time).
# Subagent time is summed per agent type (agents running in parallel add up, so subagent minutes can
# exceed wall minutes — the "wall" column is the honest clock).
import json, glob, os, re, sys, collections, datetime

TDIR = sys.argv[1]; WANT = sys.argv[2:]
def T(s): return datetime.datetime.fromisoformat(s.replace('Z', '+00:00'))

def bucket(name, inp):
    if name.startswith('mcp__UnityMCP__') or name.startswith('mcp__unity'):
        tool = name.split('__')[-1]
        if 'test' in tool: return 'unity:run_tests'
        if tool in ('refresh_unity', 'read_console'): return 'unity:compile/console'
        return 'unity:other'
    if name == 'Bash':
        c = inp.get('command', '')
        if 'codex' in c: return 'bash:codex'
        if re.search(r'\bgit\b', c): return 'bash:git'
        if 'run-tests' in c or 'runTests' in c or 'test' in c.split()[0:1]: return 'bash:tests'
        if 'validate-' in c: return 'bash:validators'
        return 'bash:other'
    if name in ('Agent', 'Task'): return 'agent(fg wait)'
    if name == 'SendMessage': return 'sendmessage'
    if name in ('Read', 'Grep', 'Glob'): return 'read/search'
    if name in ('Edit', 'Write'): return 'edit/write'
    return 'tool:' + name

def spread(spans, out):
    # Parallel tool calls (several tool_use blocks in one turn) overlap in time. Summing each call's own
    # duration counted the shared seconds once per call (word-soda subagents: 249 min extra, 2026-12-08).
    # Sweep instead: every second counts once, split equally between the calls running in it.
    ev = sorted([(s, 1, b) for s, e, b in spans] + [(e, -1, b) for s, e, b in spans], key=lambda x: (x[0], x[1]))
    live = collections.Counter(); n = 0; prev = None
    for t, d, b in ev:
        if prev is not None and n:
            share = (t - prev).total_seconds() / n
            for k, c in live.items():
                if c: out[k] += share * c
        live[b] += d; n += d; prev = t

def profile(path, t0=None, t1=None, main=False):
    out = collections.Counter(); pend = {}; prev = None; spans = []; last_asst = None
    for line in open(path, errors='ignore'):
        try: o = json.loads(line)
        except Exception: continue
        ts = o.get('timestamp')
        if not ts: continue
        t = T(ts)
        if t0 and (t < t0 or t > t1): prev = None; continue
        m = o.get('message') or {}; c = m.get('content')
        if o.get('type') == 'assistant':
            if prev and prev[1] in ('user', 'result', 'assistant'): out['model'] += (t - prev[0]).total_seconds()
            for x in c if isinstance(c, list) else []:
                if isinstance(x, dict) and x.get('type') == 'tool_use':
                    pend[x['id']] = (t, bucket(x.get('name', ''), x.get('input') or {}))
            prev = (t, 'assistant'); last_asst = t
        elif o.get('type') == 'user':
            done = False
            for x in c if isinstance(c, list) else []:
                if isinstance(x, dict) and x.get('type') == 'tool_result' and x.get('tool_use_id') in pend:
                    # A tool runs once its message has finished streaming: start at the last assistant line,
                    # not at its own tool_use line — the lines after it are already counted as model time.
                    st, b = pend.pop(x['tool_use_id'])
                    if prev and prev[1] == 'assistant': st = max(st, prev[0])
                    elif last_asst: st = max(st, last_asst)
                    spans.append((st, t, b)); done = True
            if done: prev = (t, 'result'); continue
            s = c if isinstance(c, str) else ' '.join(x.get('text', '') for x in c or [] if isinstance(x, dict))
            if main and prev and prev[1] == 'assistant':
                gap = (t - prev[0]).total_seconds()
                if s.startswith('<task-notification') or 'Another Claude session' in s[:80]: out['wait bg agents'] += gap
                elif not s.lstrip().startswith('<system-reminder'): out['human'] += gap
            prev = (t, 'user')
    spread(spans, out)
    return out

# runs = /orchestrate command until next command
runs = []
for sess in glob.glob(TDIR + '/*.jsonl'):
    cur = None
    for line in open(sess, errors='ignore'):
        try: o = json.loads(line)
        except Exception: continue
        if o.get('type') != 'user': continue
        c = (o.get('message') or {}).get('content'); s = c if isinstance(c, str) else json.dumps(c)
        cmd = re.search(r'<command-name>/?([\w:-]+)</command-name>', s or '')
        if cmd and cmd.group(1) not in ('model', 'context', 'cost', 'status', 'compact', 'clear'):
            if cur: runs.append(cur)
            a = re.search(r'<command-args>(.*?)</command-args>', s, re.S)
            cur = [sess, cmd.group(1), (a.group(1) if a else ''), T(o['timestamp']), None] if cmd.group(1) == 'orchestrate' else None
        if cur: cur[4] = T(o['timestamp'])
    if cur: runs.append(cur)
# a run ends at the session's last line inside it, not its last user line
for r in runs:
    last = r[4]
    for line in open(r[0], errors='ignore'):
        try: ts = json.loads(line).get('timestamp')
        except Exception: continue
        if ts and r[3] <= T(ts): last = max(last, T(ts))
        if ts and T(ts) > r[4] and any(True for _ in []): break
    r[4] = r[4] if r[4] > r[3] else last

tot = collections.defaultdict(collections.Counter)
for sess, _, args, t0, t1 in sorted(runs, key=lambda r: r[3]):
    key = next((w for w in WANT if w in args), None)
    if not key: continue
    mp = profile(sess, t0, t1, main=True)
    tot[key]['wall'] += (t1 - t0).total_seconds()
    for k, v in mp.items(): tot[key]['main ' + k] += v
    for meta in glob.glob(sess[:-6] + '/subagents/*.meta.json'):
        p = meta[:-10] + '.jsonl'
        if not os.path.exists(p): continue
        first = None
        for line in open(p, errors='ignore'):
            try: first = json.loads(line).get('timestamp')
            except Exception: continue
            if first: break
        if not first or not (t0 <= T(first) <= t1): continue
        at = json.load(open(meta)).get('agentType') or '?'
        sp = profile(p)
        tot[key]['spawns ' + at] += 1
        for k, v in sp.items(): tot[key][f'{at} | {k}'] += v; tot[key]['ALL SUB ' + k] += v

for key, c in tot.items():
    wall = c['wall']; human = c['main human']
    print(f"\n## {key}: wall {wall/60:.0f} min, human wait {human/60:.0f} min, active {(wall-human)/60:.0f} min")
    # Main-session rows are wall clock, so they divide by active time. Subagent rows are summed across agents
    # running in parallel, so they divide by the subagent total — never compare a subagent row to a main row.
    print('| bucket | minutes | % | of |'); print('|---|---|---|---|')
    act = max(wall - human, 1)
    sub = max(sum(v for k, v in c.items() if k.startswith('ALL SUB ')), 1)
    rows = [(k, v) for k, v in c.items() if k not in ('wall', 'main human') and not k.startswith('spawns ')]
    for k, v in sorted(rows, key=lambda kv: -kv[1]):
        if v / 60 < 0.5: continue
        main_row = k.startswith('main ')
        print(f"| {k} | {v/60:.1f} | {v/(act if main_row else sub):.0%} | {'active' if main_row else 'subagent total'} |")
    print('spawns: ' + ', '.join(f"{k[7:]} {v}" for k, v in c.items() if k.startswith('spawns ')))
