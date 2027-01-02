#!/usr/bin/env python3
# 一局跑得順不順（SPEC §12）：只讀 brain/calls.jsonl 與遊戲容器 log，算四項指標，出繁中 Markdown 報告＋JSON 資料檔。
# 對照表與門檻全在 rules.json；這裡只有比對與加總的邏輯。
# 跑法：tools/playreport.sh（包在 Docker 裡）；純邏輯的測試在 test_playreport.py（tools/braintest.sh 會一起跑）。
import argparse, datetime as dt, json, os, re, statistics, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def read_text(path):
    with open(path, encoding='utf-8', errors='replace') as f:
        return f.read()


def write_text(path, text):
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)


def load_rules(path=None):
    rules = json.loads(read_text(path or os.path.join(HERE, 'rules.json')))
    rules['_outcomes'] = [(re.compile(o['pattern']), o['category'], o.get('milestones', []))
                          for o in rules['outcomes']]
    rules['_cat'] = {c['id']: c for c in rules['categories']}
    groups = rules['action_groups']
    rules['_group'] = {a: g for g in ('walk', 'stand', 'sleep') for a in groups[g]}
    return rules


# ---------- 時間 ----------

def tz_from_offset(s):
    """'+0800' → 時區。主機時區由外層腳本用 date +%z 傳進來（容器裡沒有 tzdata）。"""
    m = re.fullmatch(r'([+-])(\d\d):?(\d\d)', s or '+0000')
    sign = -1 if m.group(1) == '-' else 1
    return dt.timezone(sign * dt.timedelta(hours=int(m.group(2)), minutes=int(m.group(3))))


def parse_local(s, tz):
    for fmt in ('%Y-%m-%d %H:%M:%S', '%Y-%m-%d %H:%M'):
        try:
            return dt.datetime.strptime(s, fmt).replace(tzinfo=tz).timestamp()
        except ValueError:
            pass
    raise SystemExit('時間格式要是 YYYY-MM-DD HH:MM[:SS]（主機時間）：' + s)


def fmt_clock(t, tz):
    return dt.datetime.fromtimestamp(t, tz).strftime('%H:%M:%S')


def fmt_full(t, tz):
    return dt.datetime.fromtimestamp(t, tz).strftime('%Y-%m-%d %H:%M:%S')


# ---------- 讀資料 ----------

def read_calls(lines):
    out = []
    for line in lines:
        line = line.strip()
        if line:
            try:
                out.append(json.loads(line))
            except ValueError:
                pass
    return out


LOG_LINE = re.compile(r'^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d): (\w+)\[[^\]]*\]: (.*)$')


def parse_log(lines):
    """遊戲容器 log（UTC）→ [(epoch 秒, 等級, 內文)]；沒有時間戳的行（引擎的字形橫幅）丟掉。"""
    out = []
    for line in lines:
        m = LOG_LINE.match(line.rstrip('\n'))
        if m:
            t = dt.datetime.strptime(m.group(1), '%Y-%m-%d %H:%M:%S').replace(tzinfo=dt.timezone.utc).timestamp()
            out.append((t, m.group(2), m.group(3)))
    return out


SHIP_LAND = re.compile(r'\[island_opening\] (.)船 上岸：(\d+) 人')
DEATH = re.compile(r'^\[actor:([^\]]+)\] 死了（(.*)）$')
INTENT = re.compile(r'^\[island_brain\] (\S+) 意圖 ')


def log_facts(log, rules, t_from, t_to):
    """從 log 撿出這一局用得到的事實：開局、各船上岸、死亡、停機與暫停區間、意圖行數。"""
    zh2ship = {v: k for k, v in rules['ships'].items()}
    facts = {'openings': [], 'landings': {}, 'deaths': [], 'excluded': [], 'intents': {}, 'bad_replies': 0,
             'respawns': 0}
    prev_t, pause_at = None, None
    boots, shut_at = 0, None
    for t, level, msg in log:
        if '[island_opening] 開局第一步' in msg:
            facts['openings'].append(t)
        if msg.startswith('Server: Shutting down'):
            shut_at = t
        if msg.startswith('Server for gameid'):
            boots += 1
            if boots > 1:
                # 重啟：從關機（沒有關機行就是當掉前最後一行）到開好機；讀檔放回角色的那行再往後延
                facts['excluded'].append([shut_at if shut_at is not None else prev_t, t, '遊戲伺服器重啟'])
            shut_at = None
        if '讀檔：' in msg and facts['excluded'] and facts['excluded'][-1][2] == '遊戲伺服器重啟' \
                and 0 <= t - facts['excluded'][-1][1] <= rules['thresholds']['restart_readback_s']:
            facts['excluded'][-1][1] = t
        if not (t_from <= t <= t_to):
            prev_t = t
            continue
        m = SHIP_LAND.search(msg)
        if m and m.group(1) in zh2ship:
            facts['landings'][zh2ship[m.group(1)]] = t
        m = DEATH.match(msg)
        if m:
            facts['deaths'].append({'t': t, 'name': m.group(1), 'cause': m.group(2)})
        m = INTENT.match(msg)
        if m:
            facts['intents'][m.group(1)] = facts['intents'].get(m.group(1), 0) + 1
        if '這次沒有可用的回覆' in msg:
            facts['bad_replies'] += 1
        if '實體不見了，已放回原地' in msg and '[island_actors]' in msg:
            facts['respawns'] += 1
        if '[island_speed] 暫停' in msg:
            pause_at = t
        if '[island_speed] 繼續' in msg and pause_at is not None:
            facts['excluded'].append((pause_at, t, '世界暫停'))
            pause_at = None
        prev_t = t
    if pause_at is not None:
        facts['excluded'].append((pause_at, t_to, '世界暫停'))
    facts['excluded'] = [(a, b, why) for a, b, why in facts['excluded'] if b > t_from and a < t_to]
    return facts


def default_start(calls, facts_all_openings, rules, t_to):
    """「最近一次開局」：log 裡最後一次開局第一步；沒有 log 就用最後一群出發前決定（prepare）的開始時間。"""
    opens = [t for t in facts_all_openings if t <= t_to]
    if opens:
        return opens[-1]
    gap = rules['thresholds']['prepare_group_gap_s']
    preps = sorted(c['t'] - (c.get('dur_ms') or 0) / 1000 for c in calls
                   if c.get('kind') == 'prepare' and c['t'] <= t_to)
    if not preps:
        raise SystemExit('找不到開局：log 沒有「開局第一步」，calls.jsonl 也沒有 prepare；請用 --from 指定')
    start = preps[-1]
    for t in reversed(preps[:-1]):
        if start - t > gap:
            break
        start = t
    return start


# ---------- 決定與結果 ----------

def clauses(just):
    if isinstance(just, list):
        just = '；'.join(str(x) for x in just)
    return [c.strip() for c in str(just or '').split('；') if c.strip()]


def classify_clause(text, rules):
    """一句結果 → (類別, 里程碑清單)；都沒對上回傳 (None, [])。"""
    for pat, cat, ms in rules['_outcomes']:
        if pat.search(text):
            return cat, ms
    return None, []


def body_list(snap):
    b = snap.get('身體', [])
    return b if isinstance(b, list) else [b]


def build_people(calls, t_from, t_to):
    """(船, 名字) → 依時間排好的決定。同名的人很多（四艘船各有一個陳阿福），鍵一定要帶船。"""
    people = {}
    for c in calls:
        if c.get('kind', 'decide') != 'decide' or not c.get('intent') or not (t_from <= c['t'] <= t_to):
            continue
        try:
            snap = json.loads(c.get('input') or '{}')
        except ValueError:
            snap = {}
        it = c['intent']
        # with／at／count 是 D70 之後才有的欄位，舊紀錄沒有就是空的；gloss＝遊戲端送來的編號對照
        # （[301]→[301] 流水，只進紀錄），舊紀錄也沒有，那就照原樣顯示
        people.setdefault((c.get('ship') or '?', c['name']), []).append({
            't_req': c['t'] - (c.get('dur_ms') or 0) / 1000, 't': c['t'],
            'action': it.get('action'), 'target': it.get('target') or '', 'to': it.get('to') or '',
            'with': it.get('with') or '', 'at': it.get('at') or '', 'count': it.get('count') or '',
            'gloss': c.get('gloss') or {},
            'just': snap.get('剛剛', ''), 'body': body_list(snap),
        })
    for ds in people.values():
        ds.sort(key=lambda d: d['t'])
        for i, d in enumerate(ds):
            # 第 i 個決定的結果＝同一人下一次快照的「剛剛」；最後一個決定還沒看到結果
            d['outcome'] = ds[i + 1]['just'] if i + 1 < len(ds) else None
    return people


INTENT_FIELDS = (('target', ' → '), ('to', '｜對 '), ('with', '｜用 '), ('at', '｜在 '), ('count', '｜數量 '))


def intent_text(d):
    """一個決定給人看的寫法：drink → [301] 流水。有編號對照就補名字，沒有（舊紀錄）照原樣。"""
    out = d['action'] or '?'
    for f, sep in INTENT_FIELDS:
        v = d.get('gloss', {}).get(f) or d.get(f)
        if v:
            out += sep + v
    return out


def judge(ds, rules):
    """替一個人的每個決定標上類別集合與里程碑。回傳沒歸類的結果句。"""
    th = rules['thresholds']
    unknown = []
    run_key, run_len = None, 0
    for d in ds:
        cats, ms = set(), []
        if d.get('lost') or d['outcome'] is None:
            # 沒執行的、或還沒看到結果的（每人最後一個）不評，也不算進分母
            d['cats'], d['milestones'], d['wasted'] = cats, ms, False
            continue
        for text in clauses(d['outcome']):
            cat, m = classify_clause(text, rules)
            if cat is None:
                unknown.append(text)
            else:
                cats.add(cat)
                ms.extend(m)
        # 編號固定，同一個對象同一個號；target 寫座標、at 不同時不是同一件事，所以鍵帶上 at
        key = (d['action'], d['target'] or d['to'], d.get('at', ''))
        run_len = run_len + 1 if key == run_key else 1
        run_key = key
        went_ok = bool(cats & {'ok', 'progress'})
        if (run_len >= th['repeat_min_count'] and d['action'] not in th['repeat_exempt_actions']
                and (not went_ok or d['action'] in th['repeat_even_if_ok_actions'])):
            cats.add('repeat')
            d['repeat_text'] = intent_text(d)
        if d['action'] == 'sleep' and any(w in b for b in d['body'] for w in th['severe_body']):
            cats.add('sleep_severe')
        d['cats'], d['milestones'] = cats, ms
        d['wasted'] = any(rules['_cat'][c]['wasted'] for c in cats)
    return unknown


# ---------- 時間分配 ----------

BUCKETS = ['walk', 'work', 'wait', 'stand', 'sleep']
BUCKET_ZH = {'walk': '走路', 'work': '做事', 'wait': '站著等模型回覆', 'stand': '站著（說話／觀察／休息／查通則）',
             'sleep': '睡', 'excluded': '停機或暫停（不計）'}


def overlap(a, b, c, d):
    return max(0.0, min(b, d) - max(a, c))


def time_split(ds, start, end, excluded, rules):
    """一個人從上岸到死亡（或報告迄時）的真實秒數，分到各狀態。
    等模型＝[送出快照, 收到回覆]；動作＝[收到回覆, 下一次送出快照]，照那次意圖的動作分類。"""
    segs = []
    if ds:
        segs.append((start, ds[0]['t_req'], 'stand'))  # 上岸到第一次開口問之前
    for i, d in enumerate(ds):
        segs.append((d['t_req'], d['t'], 'wait'))
        nxt = ds[i + 1]['t_req'] if i + 1 < len(ds) else end
        segs.append((d['t'], nxt, 'stand' if d.get('lost') else rules['_group'].get(d['action'], 'work')))
    out = dict.fromkeys(BUCKETS + ['excluded'], 0.0)
    for a, b, kind in segs:
        a, b = max(a, start), min(b, end)
        if b <= a:
            continue
        cut = sum(overlap(a, b, x, y) for x, y, _ in excluded)
        out['excluded'] += cut
        out[kind] += (b - a) - cut
    return out


# ---------- 死亡對人 ----------

def match_deaths(deaths, people, rules):
    """log 的死亡只有名字。同名時，挑「最後一次決定在死亡前、之後不再做決定」且最接近的那一位。"""
    slack = rules['thresholds']['death_match_slack_s']
    taken, result = set(), {}
    for dth in sorted(deaths, key=lambda x: x['t']):
        cands = []
        for key, ds in people.items():
            if key[1] != dth['name'] or key in taken or not ds:
                continue
            last = ds[-1]['t_req']
            if last <= dth['t'] and ds[-1]['t'] <= dth['t'] + slack:
                cands.append((dth['t'] - last, key))
        if not cands:
            continue
        cands.sort()
        key = cands[0][1]
        taken.add(key)
        result[key] = dict(dth, guessed=len(cands) > 1)
    return result


def mark_lost(people, deaths, excluded):
    """模型回覆了、遊戲卻沒收到的決定（回覆到的時候遊戲正在重啟，或人已經死了）：沒執行，不算決定。
    它的快照仍是上一個決定的結果，所以留在序列裡，只是自己沒有結果可看。"""
    down = [(a, b) for a, b, why in excluded if why == '遊戲伺服器重啟']
    n = 0
    for key, ds in people.items():
        dead = deaths.get(key)
        for i, d in enumerate(ds):
            if any(a <= d['t'] <= b for a, b in down) or (dead and d['t'] > dead['t']):
                d['lost'] = True
                d['outcome'] = None
                n += 1
    return n


# ---------- 組報告資料 ----------

def pct(a, b):
    return round(100.0 * a / b, 1) if b else None


def quantile(xs, q):
    if not xs:
        return None
    xs = sorted(xs)
    k = (len(xs) - 1) * q
    f = int(k)
    return xs[f] if f + 1 >= len(xs) else xs[f] + (xs[f + 1] - xs[f]) * (k - f)


def analyze(calls, log, rules, t_from, t_to):
    facts = log_facts(log, rules, t_from, t_to)
    people = build_people(calls, t_from, t_to)
    ships = rules['ships']
    label = {k: '%s（%s）' % (k[1], ships.get(k[0], k[0])) for k in people}
    deaths = match_deaths(facts['deaths'], people, rules)
    n_lost = mark_lost(people, deaths, facts['excluded'])
    unknown = {}
    for ds in people.values():
        for u in judge(ds, rules):
            unknown[u] = unknown.get(u, 0) + 1
    th = rules['thresholds']
    rep = {}
    for key, ds in people.items():
        for d in ds:
            if d.get('repeat_text'):
                e = rep.setdefault(d['repeat_text'], {'n': 0, 'who': set()})
                e['n'] += 1
                e['who'].add(label[key])
    repeats = [{'text': t, 'n': e['n'], 'who': sorted(e['who'])}
               for t, e in sorted(rep.items(), key=lambda x: (-x[1]['n'], x[0]))][:th['top_repeats']]

    persons = []
    for key in sorted(people, key=lambda k: (list(ships).index(k[0]) if k[0] in ships else 9, k[1])):
        ds = people[key]
        land = facts['landings'].get(key[0], ds[0]['t_req'])
        dead = deaths.get(key)
        end = dead['t'] if dead else t_to
        split = time_split(ds, land, end, facts['excluded'], rules)
        thirst = {}
        for lv in th['thirst_levels']:
            hit = next((d['t_req'] for d in ds if any(lv in b for b in d['body'])), None)
            thirst[lv] = hit
        ms = {}
        for d in ds:
            for m in d['milestones']:
                ms[m] = ms.get(m, 0) + 1
        persons.append({'key': list(key), 'label': label[key], 'land': land, 'end': end, 'dead': dead,
                        'split': split, 'thirst': thirst, 'milestones': ms, 'decisions': sum(not d.get('lost') for d in ds),
                        'wasted': sum(d['wasted'] for d in ds),
                        'judged': sum(d['outcome'] is not None and not d.get('lost') for d in ds),
                        'cats': {c: sum(c in d['cats'] for d in ds) for c in rules['_cat']},
                        'actions': {}})
        for d in ds:
            if d.get('lost'):
                continue
            persons[-1]['actions'][d['action']] = persons[-1]['actions'].get(d['action'], 0) + 1

    # 加總
    tot = dict.fromkeys(BUCKETS, 0.0)
    for p in persons:
        for b in BUCKETS:
            tot[b] += p['split'][b]
    total_s = sum(tot.values())
    n_dec = sum(p['decisions'] for p in persons)
    n_judged = sum(p['judged'] for p in persons)
    n_wasted = sum(p['wasted'] for p in persons)
    cat_tot = {c: sum(p['cats'][c] for p in persons) for c in rules['_cat']}
    actions = {}
    for p in persons:
        for a, n in p['actions'].items():
            actions[a] = actions.get(a, 0) + n
    in_range = [c for c in calls if t_from <= c['t'] <= t_to]
    dur = [c['dur_ms'] / 1000 for c in in_range if c.get('kind', 'decide') == 'decide' and c.get('dur_ms')]
    cost = sum(c.get('cost') or 0 for c in in_range)
    ms_tot = {m['id']: {'people': sum(1 for p in persons if p['milestones'].get(m['id'])),
                        'times': sum(p['milestones'].get(m['id'], 0) for p in persons)}
              for m in rules['milestones']}
    alive_end = sum(1 for p in persons if not p['dead'])

    summary = {
        '時間範圍（分鐘）': round((t_to - t_from) / 60, 1),
        '開局人數': len(persons),
        '迄時活著': alive_end,
        '死亡人數': len(persons) - alive_end,
        '身體在動（走路＋做事）%': pct(tot['walk'] + tot['work'], total_s),
        '　走路 %': pct(tot['walk'], total_s),
        '　做事 %': pct(tot['work'], total_s),
        '　站著等模型 %': pct(tot['wait'], total_s),
        '　站著說話／觀察／休息 %': pct(tot['stand'], total_s),
        '　睡 %': pct(tot['sleep'], total_s),
        '決定總數': n_dec,
        '白做的決定 %（有結果的決定中）': pct(n_wasted, n_judged),
    }
    for c in rules['categories']:
        if c['id'] in ('ok', 'start'):
            continue
        summary['　%s（次）' % c['label']] = cat_tot[c['id']]
    for m in rules['milestones']:
        summary['%s（人／次）' % m['label']] = '%d／%d' % (ms_tot[m['id']]['people'], ms_tot[m['id']]['times'])
    summary['模型延遲中位數（秒）'] = round(statistics.median(dur), 1) if dur else None
    summary['模型延遲 p90（秒）'] = round(quantile(dur, 0.9), 1) if dur else None
    summary['總花費（美元）'] = round(cost, 3)
    summary['沒歸類的結果句（種）'] = len(unknown)

    top = {}
    for c in rules['_cat']:
        ranked = sorted(((p['cats'][c], p['label']) for p in persons if p['cats'][c]), reverse=True)
        top[c] = ranked[:th['top_people']]

    return {'from': t_from, 'to': t_to, 'summary': summary, 'persons': persons, 'totals': tot,
            'categories': cat_tot, 'top': top, 'repeats': repeats, 'milestones': ms_tot, 'actions': actions,
            'unknown': unknown, 'n_decisions': n_dec, 'n_judged': n_judged, 'n_wasted': n_wasted,
            'latency': {'median': summary['模型延遲中位數（秒）'], 'p90': summary['模型延遲 p90（秒）'],
                        'n': len(dur)},
            'cost': cost, 'calls_in_range': len(in_range), 'lost': n_lost,
            'prepare_calls': sum(1 for c in in_range if c.get('kind') == 'prepare'),
            'facts': {'landings': facts['landings'], 'excluded': facts['excluded'],
                      'log_intents': facts['intents'], 'bad_replies': facts['bad_replies'],
                      'respawns': facts['respawns'], 'log_deaths': facts['deaths'],
                      'has_log': bool(log)}}


# ---------- Markdown ----------

def render(r, rules, tz, compare=None):
    L = []
    w = L.append
    fmt = lambda t: fmt_clock(t, tz) if t else '—'
    mins = lambda t, base: '%.0f' % ((t - base) / 60) if t else '—'
    w('# 一局報告：%s ～ %s（主機時間）' % (fmt_full(r['from'], tz), fmt_full(r['to'], tz)))
    w('')
    w('資料：`brain/calls.jsonl`（%d 筆呼叫，其中出發前決定 %d 筆）＋遊戲容器 log%s。工具：`tools/playreport.sh`。'
      % (r['calls_in_range'], r['prepare_calls'], '' if r['facts']['has_log'] else '（**沒讀到**，死亡與上岸時間缺）'))
    w('')
    w('## 總表')
    w('')
    if compare:
        w('| 指標 | 這一局 | 對照局 | 差 |')
        w('|---|---|---|---|')
        other = compare.get('summary', {})
        for k in list(r['summary']) + [k for k in other if k not in r['summary']]:
            a, b = r['summary'].get(k), other.get(k)
            diff = ''
            if isinstance(a, (int, float)) and isinstance(b, (int, float)):
                diff = '%+.1f' % (a - b) if isinstance(a, float) or isinstance(b, float) else '%+d' % (a - b)
            w('| %s | %s | %s | %s |' % (k, '—' if a is None else a, '—' if b is None else b, diff))
        w('')
        w('對照局：%s ～ %s' % (fmt_full(compare['from'], tz), fmt_full(compare['to'], tz)))
    else:
        w('| 指標 | 這一局 |')
        w('|---|---|')
        for k, v in r['summary'].items():
            w('| %s | %s |' % (k, '—' if v is None else v))
    w('')

    # 1
    w('## 1. 身體在動的時間')
    w('')
    w('| 人 | 計入（分） | 走路 % | 做事 % | 等模型 % | 說話／觀察／休息 % | 睡 % | 停機不計（分） |')
    w('|---|---|---|---|---|---|---|---|')
    for p in r['persons']:
        s = p['split']
        tot = sum(s[b] for b in BUCKETS)
        w('| %s | %.0f | %s | %s | %s | %s | %s | %.1f |' % (
            p['label'], tot / 60, *[pct(s[b], tot) for b in BUCKETS], s['excluded'] / 60))
    w('')
    w('**算法**：每個人的時間軸從他那艘船上岸（log「X船 上岸」）到死亡（或報告迄時）。'
      '大腦服務每次呼叫記的 `t` 是回覆回來的時間、`dur_ms` 是等了多久，所以'
      '「送出快照＝t−dur_ms」到「t」算**站著等模型回覆**（遊戲端這段讓人站著，SPEC D28）；'
      '從「t」到同一人下一次送出快照，算在這次意圖的動作上：walk＝走路，speak／observe／rest／consult＝站著，'
      'sleep＝睡，其餘（撿、砍、裝水、喝、生火、做東西…）＝做事。遊戲停機重啟與世界暫停的區間從每個人的時間裡扣掉。')
    w('')
    w('**誤差來源**（都是推估，沒有動作開始／結束的實測時間戳）：')
    w('- 遊戲每 0.5 秒才掃一次誰閒著（`island_brain` 的 ASK_EVERY），加上 HTTP 來回，每個決定最多約 0.5～1 秒的「站著」被算進上一個動作。')
    w('- speak 指名的人不在聽得到的地方時，遊戲會先走過去再開口——這段走路被算成「站著」。')
    w('- walk 被擋住時（「被樹木草叢擋著，繞了幾次」）身體在原地繞，仍算走路。')
    w('- 模型回的格式不對時遊戲讓人站 10 模擬秒再問，這段算進上一個動作；calls.jsonl 只記成功的呼叫。'
      '本局 log 有 %d 次「這次沒有可用的回覆」。' % r['facts']['bad_replies'])
    w('- 觀察者用 /speed 調倍速不會留 log；這裡量的是真實秒數，不是模擬秒數。')
    ex = r['facts']['excluded']
    if ex:
        w('- 扣掉的區間：' + '、'.join('%s %s～%s' % (why, fmt(a), fmt(b)) for a, b, why in ex) +
          '。重啟前正在做的動作被打斷，重啟後那段算在原本的動作上（幾秒內就會再問）。')
    w('')

    # 2
    w('## 2. 白做的決定')
    w('')
    w('有結果可看的決定 %d 個（每人最後一個決定還沒看到結果，不算），其中白做 %d 個＝**%s%%**。'
      '一個決定可以同時落在好幾類，所以各類加起來會大於白做的總數。'
      % (r['n_judged'], r['n_wasted'], pct(r['n_wasted'], r['n_judged'])))
    w('')
    w('| 類別 | 算白做 | 次數 | 佔有結果的決定 % | 前幾名的人 |')
    w('|---|---|---|---|---|')
    for c in rules['categories']:
        n = r['categories'][c['id']]
        who = '、'.join('%s %d' % (name, k) for k, name in r['top'][c['id']])
        w('| %s | %s | %d | %s | %s |' % (c['label'], '是' if c['wasted'] else '否', n,
                                        pct(n, r['n_judged']), who or '—'))
    w('')
    if r['repeats']:
        w('重複最多的決定（動作 → 對象，編號後面是當時的名字；舊紀錄沒有名字對照就只有編號）：')
        w('')
        for e in r['repeats']:
            w('- %s × %d（%s）' % (e['text'], e['n'], '、'.join(e['who'])))
        w('')
    w('| 人 | 決定數 | 白做 | 白做 % |')
    w('|---|---|---|---|')
    for p in r['persons']:
        w('| %s | %d | %d | %s |' % (p['label'], p['decisions'], p['wasted'], pct(p['wasted'], p['judged'])))
    w('')
    th = rules['thresholds']
    w('**算法**：第 n 個決定的結果＝同一人第 n+1 次快照的「剛剛」欄。「剛剛」用「；」切成句，'
      '每句照 `tools/playreport/rules.json` 的 outcomes 表（regex → 類別）歸類。另外兩類看前後文：'
      '**重複**＝同一人連續第 %d 次起做同一個動作＋同一個對象（編號相同才算同一個；`at` 不同算不同件事）（%s 不算；其他動作要那次結果不是「成了」或「走了一段」才算——一路往東走、每段都到了是在趕路——但 %s 就算成了也算）；'
      '**渴餓嚴重時去睡**＝選 sleep 時「身體」欄有 %s。'
      % (th['repeat_min_count'], '、'.join(th['repeat_exempt_actions']),
         '、'.join(th['repeat_even_if_ok_actions']), '／'.join(th['severe_body'])))
    w('')
    w('**編號三類**（D70，量模型多久學會寫編號、分辨搆不搆得到）：「沒寫編號」「伸手搆不到」「寫的號不是這個動作用的東西」對的是 '
      '`island_actors/refs.lua` 的回報句（R1–R13）；這是編號制之後才有的句型，舊紀錄這三類都是 0，不是模型做得好。')
    w('')

    # 3
    w('## 3. 有沒有活成')
    w('')
    w('開局 %d 人，到迄時活著 %d 人。' % (len(r['persons']), sum(1 for p in r['persons'] if not p['dead'])))
    w('')
    lv = th['thirst_levels']
    w('| 人 | 上岸 | 結果 | 死因 | 死亡時間 | 上岸後（分） | ' + ' | '.join('第一次%s（上岸後分）' % x for x in lv) + ' |')
    w('|---|---|---|---|---|---|' + '---|' * len(lv))
    for p in r['persons']:
        d = p['dead']
        w('| %s | %s | %s | %s | %s | %s | %s |' % (
            p['label'], fmt(p['land']), '死' if d else '活著',
            (d['cause'] + ('（同名，推定）' if d['guessed'] else '')) if d else '—',
            fmt(d['t']) if d else '—', mins(d['t'], p['land']) if d else '—',
            ' | '.join('%s（%s）' % (fmt(p['thirst'][x]), mins(p['thirst'][x], p['land'])) if p['thirst'][x] else '—'
                       for x in lv)))
    w('')
    w('**算法**：死亡取 log 的「[actor:名字] 死了（原因）」。log 只有名字，同名的人（例如四艘船各一個陳阿福）'
      '用「最後一次決定在死亡之前、之後 %d 秒內不再做決定、且最接近死亡時間」對到人，標「推定」。'
      '口渴時間取該人快照「身體」欄第一次出現那個字樣的送出時間（快照只在要做決定時才送，所以會晚最多一個動作的長度）。'
      % th['death_match_slack_s'])
    w('')

    # 4
    w('## 4. 生存里程碑')
    w('')
    w('| 里程碑 | 人數 | 次數 | 哪些人 |')
    w('|---|---|---|---|')
    for m in rules['milestones']:
        who = '、'.join('%s×%d' % (p['label'], p['milestones'][m['id']]) for p in r['persons']
                       if p['milestones'].get(m['id']))
        w('| %s | %d | %d | %s |' % (m['label'], r['milestones'][m['id']]['people'],
                                    r['milestones'][m['id']]['times'], who or '—'))
    w('')
    w('**算法**：只算「剛剛」裡的成功結果（例如「捧起溪水喝了」「水囊裝滿了」「做好了：…」），不看意圖。'
      '每人最後一個決定的結果看不到，會少算那一次。')
    w('')

    # 附
    w('## 附：決定、動作、延遲、花費')
    w('')
    w('- 決定總數 %d；模型延遲（decide）中位數 %s 秒、p90 %s 秒（%d 筆）；總花費 %.3f 美元（含出發前決定）。'
      % (r['n_decisions'], r['latency']['median'], r['latency']['p90'], r['latency']['n'], r['cost']))
    w('- 各動作次數：' + '、'.join('%s %d' % (a, n) for a, n in sorted(r['actions'].items(), key=lambda x: -x[1])))
    w('- 每人決定數：' + '、'.join('%s %d' % (p['label'], p['decisions']) for p in r['persons']))
    li = r['facts']['log_intents']
    if li:
        by_name = {}
        for p in r['persons']:
            by_name[p['key'][1]] = by_name.get(p['key'][1], 0) + p['decisions']
        diff = ['%s（calls %d／log %d）' % (n, by_name.get(n, 0), li.get(n, 0))
                for n in sorted(set(by_name) | set(li)) if by_name.get(n, 0) != li.get(n, 0)]
        w('- 對帳（同名合計）：calls.jsonl 的決定數與 log 的「意圖」行數' +
          ('不一致：' + '、'.join(diff) if diff else '一致') + '。')
    w('- 模型回覆了、遊戲沒收到（回覆到時遊戲正在重啟，或人已經死了）：%d 次，不算決定（花費照算）。' % r['lost'])
    w('- 實體不見、放回原地：%d 次。' % r['facts']['respawns'])
    w('')
    w('## 沒歸類的結果句')
    w('')
    if r['unknown']:
        w('以下「剛剛」句子不在 `rules.json` 的 outcomes 表裡，沒算進任何類別，請補表：')
        w('')
        for k, n in sorted(r['unknown'].items(), key=lambda x: -x[1]):
            w('- %d × %s' % (n, k))
    else:
        w('（沒有：每一句都有歸類）')
    w('')
    return '\n'.join(L)


def main(argv=None):
    ap = argparse.ArgumentParser(description='一局跑得順不順的報告')
    ap.add_argument('--calls', required=True)
    ap.add_argument('--log', default=None)
    ap.add_argument('--from', dest='t_from', default=None, help='主機時間 YYYY-MM-DD HH:MM[:SS]；預設最近一次開局')
    ap.add_argument('--to', dest='t_to', default=None, help='主機時間；預設現在')
    ap.add_argument('--out', default=None, help='報告 .md 路徑；同名 .json 是資料檔（給 --compare 用）')
    ap.add_argument('--compare', default=None, help='另一份報告的 .json')
    ap.add_argument('--tz', default=os.environ.get('HOST_TZ_OFFSET', '+0000'))
    ap.add_argument('--now', type=float, default=None)
    a = ap.parse_args(argv)
    tz = tz_from_offset(a.tz)
    rules = load_rules()
    calls = read_calls(read_text(a.calls).splitlines())
    log = parse_log(read_text(a.log).splitlines()) if a.log and os.path.exists(a.log) else []
    t_to = parse_local(a.t_to, tz) if a.t_to else (a.now or dt.datetime.now().timestamp())
    if a.t_from:
        t_from = parse_local(a.t_from, tz)
    else:
        t_from = default_start(calls, [t for t, _, m in log if '[island_opening] 開局第一步' in m], rules, t_to)
    r = analyze(calls, log, rules, t_from, t_to)
    compare = json.loads(read_text(a.compare)) if a.compare else None
    md = render(r, rules, tz, compare)
    if a.out:
        write_text(a.out, md)
        data = {k: r[k] for k in ('from', 'to', 'summary', 'totals', 'categories', 'milestones', 'actions',
                                  'unknown', 'latency', 'cost', 'persons', 'repeats')}
        write_text(re.sub(r'\.md$', '', a.out) + '.json', json.dumps(data, ensure_ascii=False, indent=1, default=list))
    else:
        sys.stdout.write(md)


if __name__ == '__main__':
    main()
