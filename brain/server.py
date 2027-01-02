#!/usr/bin/env python3
# 主機側大腦服務：包 claude -p。為什麼跑主機：訂閱憑證在 macOS Keychain，
# 容器拿不到（SPEC §12）。隔離參數照 SPEC §11；每次呼叫記 calls.jsonl。
# /decide 的系統提示詞＝角色提示詞＋遊戲帶來的通則固定的那一份（物品以外各類的全文＋物品的名字，SPEC 附錄 G）。
# 跟著情況變的通則條目在快照（輸入）裡，不進系統提示詞：系統提示詞每一輪一字不變才吃得到快取。
#
# 入口：
#   POST /decide     一個角色的一次決定（感知快照 → 意圖）
#   POST /prepare    一族出發前的決定（十個人＋船貨），開局各問一次
#   GET  /status     還能不能叫模型（世界端暫停後用這個探）
#   GET  /dashboard  成本儀表板（給 Ken 用瀏覽器看）
#   GET  /stats      儀表板的資料
#   POST /config     改每日上限（儀表板上的表單）
#
# 回應碼（世界端靠這個分辨要不要暫停世界，SPEC §9）：
#   200 成功｜400 請求有問題（含禁用的模型；不能重試，世界停下來等人改設定）｜422 模型回的東西格式不對（那個人稍後再問）
#   429 今天的上限到了｜503 叫不到模型（限流、逾時、claude 指令失敗）
import datetime, json, os, re, subprocess, threading, time, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.abspath(__file__))
# 測試時把紀錄與設定指到別的資料夾、把 claude 換成假的指令（零 token）
DATA = os.environ.get('ISLAND_BRAIN_DIR', ROOT)
CLAUDE = os.environ.get('ISLAND_CLAUDE_BIN', 'claude')
PORT = int(os.environ.get('ISLAND_BRAIN_PORT', '17777'))
# 只聽本機：這台機器直接掛著公網 IP，聽全部介面等於把訂閱額度和上限開關放到網際網路上。
# 容器裡的遊戲伺服器走 host.docker.internal 一樣連得到本機位址（2027-01-01 實測）
BIND = os.environ.get('ISLAND_BRAIN_BIND', '127.0.0.1')
EMPTY = os.environ.get('ISLAND_EMPTY_DIR', '/tmp/island-empty')
LOG = os.path.join(DATA, 'calls.jsonl')
SESSIONS = os.path.join(DATA, 'sessions.json')  # 角色的鍵 → 對話代號與累計金額（SPEC D36、§11）
AUTOCOMPACT_TOKENS = 100000  # 對話多長時讓 claude 自己把前面換成摘要（token；它允許的最小值）
CONFIG = os.path.join(DATA, 'config.json')
os.makedirs(EMPTY, exist_ok=True)


def read(name):
    with open(os.path.join(ROOT, name), encoding='utf-8') as f:
        return f.read()


SCHEMA = {'decide': read('action_schema.json'), 'prepare': read('prepare_schema.json')}
SYSTEM = {'decide': read('character_system.txt'), 'prepare': read('prepare_system.txt')}
# 角色提示詞的第一段：坐船來的人、島上出生的人各一份（SPEC §11）
ORIGIN = {False: read('character_origin_ship.txt').strip(), True: read('character_origin_born.txt').strip()}
DASHBOARD = read('dashboard.html')

# 預設上限（SPEC §11，2027-01-01 Ken 調）：實際生效的是 config.json，這裡只是沒有設定檔時的值
DEFAULTS = {'daily_call_cap': 20000, 'daily_cost_cap_usd': 20.0}
# claude 自己會加給模型的東西，能關的都關（SPEC §11、附錄 F）
ISOLATION_ENV = {
    'CLAUDE_CODE_DISABLE_AUTO_MEMORY': '1',
    'CLAUDE_CODE_DISABLE_CLAUDE_MDS': '1',
    'CLAUDE_CODE_DISABLE_ADVISOR_TOOL': '1',  # 不關的話 --tools '' 之下還有一個能問別的模型的 advisor 工具
    'CLAUDE_CODE_DISABLE_ATTACHMENTS': '1',   # 剩餘 token 數的提示；快照裡的 @路徑 不當成檔案展開
}
# 認證優先序 ANTHROPIC_API_KEY > ANTHROPIC_AUTH_TOKEN > apiKeyHelper > 訂閱（附錄 F）：
# 前兩個只要有一個在環境裡，就不會走訂閱額度
SUBSCRIPTION_BLOCKERS = ('ANTHROPIC_API_KEY', 'ANTHROPIC_AUTH_TOKEN')
# D21：模擬角色絕不用這些系列的模型
FORBIDDEN_MODELS = ('fable', 'mythos')
DEFAULT_MODEL = 'claude-haiku-5-5'
CALL_TIMEOUT_S = 180
# 叫不到模型（限流、逾時、claude 指令失敗，回 503）之後，/status 要說「還不行」多久（秒）【假設】。
# 世界暫停後每 30 秒探一次 /status（SPEC §9）；/status 只看每日上限的話，被限流時它說沒事 →
# 世界接續 → 下一個人又撞到 → 又停，每 30 秒反覆一次
UNAVAILABLE_HOLD_S = 300
RECENT_KEEP = 40  # 儀表板上列最近幾筆

lock = threading.Lock()


class Refused(Exception):
    """帶著回應碼的拒絕。"""

    def __init__(self, code, kind, message):
        super().__init__(message)
        self.code, self.kind = code, kind


def load_config():
    cfg = dict(DEFAULTS)
    try:
        with open(CONFIG, encoding='utf-8') as f:
            for k, v in json.load(f).items():
                if k in DEFAULTS:
                    cfg[k] = v
    except FileNotFoundError:
        pass
    return cfg


def save_config(cfg):
    with open(CONFIG, 'w', encoding='utf-8') as f:
        json.dump(cfg, f, ensure_ascii=False, indent=2)


def midnight(now=None):
    d = datetime.datetime.fromtimestamp(now or time.time())
    return d.replace(hour=0, minute=0, second=0, microsecond=0).timestamp()


class Ledger:
    """今天的用量。以本機時間午夜為界；重開服務時從 calls.jsonl 把今天的撿回來。"""

    def __init__(self):
        self.day = midnight()
        self.calls = []   # 今天每一筆的精簡紀錄（不含輸入全文）
        self.errors = []  # 今天最近的錯誤
        try:
            with open(LOG, encoding='utf-8') as f:
                for line in f:
                    try:
                        r = json.loads(line)
                    except ValueError:
                        continue
                    if r.get('t', 0) >= self.day:
                        self.calls.append(slim(r))
        except FileNotFoundError:
            pass

    def roll(self):
        if midnight() != self.day:
            self.day, self.calls, self.errors = midnight(), [], []

    def totals(self):
        self.roll()
        return len(self.calls), sum(c['cost'] or 0 for c in self.calls)


# 動作欄位裡指到東西的幾欄：編號（[214]、做#23）只有在這幾欄出現，翻成名字也只翻這幾欄
GLOSS_FIELDS = ('target', 'to', 'with')
REF_TAG = re.compile(r'\[(\d+)\]|做#(\d+)')


def describe(text, names):
    """把字裡的「[214]」補成「[214] 貨箱」、「做#23」補成「做#23 搓繩」。names＝遊戲端送來的
    {'214': '貨箱', '做#23': '搓繩'}；查不到的號原樣留著。**只給人看**（儀表板、calls.jsonl、報告），
    永遠不進 call_model 送給模型的那一段（test_gloss.py 釘住）。"""
    def one(m):
        key = m.group(1) or '做#' + m.group(2)
        name = names.get(key) if isinstance(names, dict) else None
        return m.group(0) + ' ' + name if name else m.group(0)
    return REF_TAG.sub(one, str(text))


def gloss(intent, names):
    """這一次決定裡，有編號的欄位翻成名字；沒有可翻的就是空的（舊紀錄、沒送對照的都是這樣）。"""
    out = {}
    for f in GLOSS_FIELDS:
        v = (intent or {}).get(f)
        if isinstance(v, str) and v:
            d = describe(v, names)
            if d != v:
                out[f] = d
    return out


def slim(r):
    intent = r.get('intent') or {}
    return {'t': r.get('t'), 'name': r.get('name'), 'ship': r.get('ship'), 'kind': r.get('kind', 'decide'),
            'model': r.get('model'), 'dur_ms': r.get('dur_ms'), 'cost': r.get('cost') or 0,
            'action': intent.get('action'), 'target': intent.get('target'), 'reason': intent.get('reason'),
            'to': intent.get('to'), 'with': intent.get('with'), 'at': intent.get('at'),
            'count': intent.get('count'), 'gloss': r.get('gloss') or {}}


config = load_config()
ledger = Ledger()
# 已經放行、還在等 claude 回覆的呼叫數。次數上限要把它們算進去：只看「已經回來的」的話，
# 同時在想的好幾個人都會通過檢查，一起回來後就超過上限（SPEC §11：到了就拒絕新的呼叫）
inflight = 0
unavailable = None  # 最近一次叫不到模型：{'t': 時間, 'why': 原因}


def hold_reason():
    """剛剛叫不到模型、還在等它恢復的期間就回原因，不然 None。呼叫前要先拿 lock。"""
    if unavailable and time.time() - unavailable['t'] < UNAVAILABLE_HOLD_S:
        return '剛剛叫不到模型（%s），%d 秒後再試' % (
            unavailable['why'][:120], UNAVAILABLE_HOLD_S - (time.time() - unavailable['t']))
    return None


def cap_reason():
    """到上限了就回原因（字串），還沒就回 None。呼叫前要先拿 lock。"""
    n, cost = ledger.totals()
    if n + inflight >= config['daily_call_cap']:
        return '今天已經呼叫 %d 次（另有 %d 次還在等回覆），到每日上限 %d 次' % (n, inflight, config['daily_call_cap']) \
            if inflight else '今天已經呼叫 %d 次，到每日上限 %d 次' % (n, config['daily_call_cap'])
    if cost >= config['daily_cost_cap_usd']:
        return '今天等值 %.2f 美元，到每日上限 %.2f 美元' % (cost, config['daily_cost_cap_usd'])
    return None


def note_unavailable(why):
    """記下叫不到模型（why）或又叫得到了（None）。"""
    global unavailable
    with lock:
        unavailable = why and {'t': time.time(), 'why': why}


def note_error(kind, message, name):
    with lock:
        ledger.roll()
        ledger.errors.append({'t': time.time(), 'kind': kind, 'name': name, 'message': message[:300]})
        del ledger.errors[:-RECENT_KEEP]


def logged_totals():
    """紀錄裡每個對話最後一次回報的累計金額。舊版的紀錄沒有 cost_total，
    它的 cost 記的就是 claude 回報的累計值。"""
    totals = {}
    try:
        with open(LOG, encoding='utf-8') as f:
            for line in f:
                try:
                    r = json.loads(line)
                except ValueError:
                    continue
                if r.get('session'):
                    totals[r['session']] = r.get('cost_total', r.get('cost')) or 0
    except FileNotFoundError:
        pass
    return totals


def load_sessions():
    """鍵 → {'id': 對話代號, 'cost_total': claude 上一次回報的累計金額}。"""
    try:
        with open(SESSIONS, encoding='utf-8') as f:
            table = json.load(f)
    except (OSError, ValueError):
        return {}
    if any(isinstance(v, str) for v in table.values()):
        # 舊版的表只存對話代號：累計金額從紀錄撿回來，不然升級後第一輪會把整段對話再算一次
        old = logged_totals()
        table = {k: {'id': v, 'cost_total': old.get(v, 0)} if isinstance(v, str) else v
                 for k, v in table.items()}
    return table


def save_sessions():
    with open(SESSIONS, 'w', encoding='utf-8') as f:
        json.dump(sessions, f, ensure_ascii=False)


sessions = load_sessions()


def session_args(key, fresh=False):
    """這個角色的對話要怎麼接：表裡沒有（或指定重開）就開新的，有就接下去。"""
    if not key:
        return ['--no-session-persistence'], None
    with lock:
        entry = None if fresh else sessions.get(key)
        if entry:
            return ['--resume', entry['id'], '--autocompact', str(AUTOCOMPACT_TOKENS)], entry['id']
        sid = str(uuid.uuid4())
        sessions[key] = {'id': sid, 'cost_total': 0}
        save_sessions()
    return ['--session-id', sid, '--autocompact', str(AUTOCOMPACT_TOKENS)], sid


def turn_cost(key, sid, total):
    """這一輪的金額。延續的對話裡 claude 回報的是整段對話的累計（SPEC §11、附錄 F），
    要減掉上一次的；沒接對話的呼叫，回報的就是這一輪。呼叫前要先拿 lock。"""
    entry = sessions.get(key) if sid else None
    if not entry or entry['id'] != sid:
        return total
    before = entry['cost_total']
    entry['cost_total'] = total
    save_sessions()
    return total - before if total >= before else total


def call_model(kind, name, text, model, ship=None, system_extra=None, guide=None, session=None, born=False,
               names=None):
    global inflight
    if any(bad in model.lower() for bad in FORBIDDEN_MODELS):
        raise Refused(400, 'forbidden_model', '模擬角色不能用這個模型（D21）：' + model)
    # 檢查上限和佔一個名額要在同一次 lock 裡做完，不然兩個同時進來的都看得到最後一個空位
    with lock:
        why = cap_reason()
        if not why:
            inflight += 1
    if why:
        raise Refused(429, 'daily_cap', why)
    try:
        return run_model(kind, name, text, model, ship, system_extra, guide, session, born, names)
    finally:
        with lock:
            inflight -= 1


def run_model(kind, name, text, model, ship, system_extra, guide, session, born=False, names=None):
    env = dict(os.environ)
    # 走訂閱額度（SPEC §11、附錄 F）：這兩個任一個在，claude 就改用它認證、走 API 計費
    for k in SUBSCRIPTION_BLOCKERS:
        env.pop(k, None)
    env.update(ISOLATION_ENV)
    system = SYSTEM[kind].replace('{ORIGIN}', ORIGIN[bool(born)]).replace('{NAME}', name)
    if guide and kind == 'decide':
        # 通則固定的那一份（SPEC 附錄 G）：由遊戲從資料產生、每次帶過來，這裡不存第二份——
        # 服務重開不必等誰補送，遊戲資料改了也不會留著舊的。出發前的決定不帶通則
        system += '\n\n通則：\n\n' + guide
    if system_extra:  # 測試場景用的附加提示（正式局不帶）
        system += '\n\n' + system_extra
    t0 = time.time()

    def run(sess):
        try:
            return subprocess.run(
                [CLAUDE, '-p', '--model', model,
                 '--system-prompt', system,
                 '--tools', '', '--disallowedTools', 'mcp__*', '--strict-mcp-config',
                 '--setting-sources', '', '--disable-slash-commands'] + sess +
                ['--output-format', 'json', '--json-schema', SCHEMA[kind]],
                input=text.encode(), capture_output=True, cwd=EMPTY, env=env, timeout=CALL_TIMEOUT_S)
        except subprocess.TimeoutExpired:
            raise Refused(503, 'timeout', '模型 %d 秒沒有回覆' % CALL_TIMEOUT_S)
        except OSError as e:
            raise Refused(503, 'no_claude', '跑不了 claude 指令：%s' % e)

    sess, sid = session_args(session if kind == 'decide' else None)
    p = run(sess)
    if sid and b'No conversation found' in p.stdout + p.stderr:
        # 對話檔不見了（被清掉、換過機器）：當成新對話重開，世界不因此卡住
        sess, sid = session_args(session, fresh=True)
        p = run(sess)
    dur = int((time.time() - t0) * 1000)
    try:
        out = json.loads(p.stdout.decode() or '{}')
    except ValueError:
        out = {}
    if not out or out.get('is_error'):
        # 限流、額度用完、登入失效都落在這裡：世界要暫停，不能當成角色沒反應
        detail = str(out.get('result') or p.stderr.decode() or '沒有輸出')[:300]
        raise Refused(503, 'model_error', detail)
    res = out.get('structured_output')
    if res is None:
        res = out.get('result')
    try:
        result = json.loads(res) if isinstance(res, str) else res
    except ValueError:
        result = None
    usage = out.get('usage') or {}
    total = out.get('total_cost_usd') or 0
    with lock:
        cost = turn_cost(session, sid, total)
    rec = {'t': time.time(), 'kind': kind, 'name': name, 'ship': ship, 'model': model, 'dur_ms': dur,
           'cost': cost, 'cost_total': total,
           'tokens_in': usage.get('input_tokens'),
           'tokens_out': usage.get('output_tokens'),
           'cache_read': usage.get('cache_read_input_tokens'),
           'cache_write': usage.get('cache_creation_input_tokens'), 'session': sid,
           'intent' if kind == 'decide' else 'plan': result, 'input': text}
    if kind == 'decide' and isinstance(result, dict):
        g = gloss(result, names)  # 只進紀錄；上面送給模型的 text 與 system 不含它
        if g:
            rec['gloss'] = g
    with lock:
        ledger.roll()
        ledger.calls.append(slim(rec))
        with open(LOG, 'a', encoding='utf-8') as f:
            f.write(json.dumps(rec, ensure_ascii=False) + '\n')
    if not isinstance(result, dict):
        raise Refused(422, 'bad_output', '模型回的不是約定的格式：' + str(res)[:200])
    return result, dur, cost


def stats():
    with lock:
        n, cost = ledger.totals()
        calls = list(ledger.calls)
        errors = list(ledger.errors)
        why = cap_reason()
    by_model, by_ship, by_hour = {}, {}, [0] * 24
    for c in calls:
        for table, key in ((by_model, c['model'] or '？'), (by_ship, c['ship'] or '（未標）')):
            row = table.setdefault(key, {'calls': 0, 'cost': 0.0})
            row['calls'] += 1
            row['cost'] += c['cost']
        by_hour[datetime.datetime.fromtimestamp(c['t']).hour] += 1
    durs = [c['dur_ms'] for c in calls if c['dur_ms']]
    last_hour = sum(1 for c in calls if c['t'] >= time.time() - 3600)
    return {'now': time.time(), 'calls_today': n, 'cost_today': cost, 'config': config,
            'blocked': why, 'avg_ms': sum(durs) / len(durs) if durs else 0,
            'avg_cost': cost / n if n else 0, 'calls_last_hour': last_hour,
            'by_model': by_model, 'by_ship': by_ship, 'by_hour': by_hour,
            'recent': calls[-RECENT_KEEP:][::-1], 'errors': errors[::-1]}


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, code, body, ctype='application/json'):
        if not isinstance(body, bytes):
            body = json.dumps(body, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header('Content-Type', ctype + '; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split('?')[0]
        if path == '/status':
            with lock:
                why = cap_reason() or hold_reason()
                n, cost = ledger.totals()
            self.send(200, {'ok': why is None, 'reason': why, 'calls_today': n, 'cost_today': cost})
        elif path == '/stats':
            self.send(200, stats())
        elif path == '/dashboard':
            self.send(200, DASHBOARD.encode(), 'text/html')
        else:
            self.send(200, b'pong', 'text/plain')

    def do_POST(self):
        name = '？'
        try:
            n = int(self.headers.get('Content-Length', 0))
            req = json.loads(self.rfile.read(n) or b'{}')
            path = self.path.split('?')[0]
            if path == '/config':
                with lock:
                    for k in DEFAULTS:
                        if k in req:
                            v = float(req[k])
                            if v < 0:
                                raise Refused(400, 'bad_request', '上限不能是負的')
                            config[k] = int(v) if k == 'daily_call_cap' else v
                    save_config(config)
                return self.send(200, {'config': config})
            kind = {'/decide': 'decide', '/prepare': 'prepare'}.get(path)
            if not kind:
                raise Refused(400, 'bad_request', '沒有這個入口：' + path)
            name = req.get('name') or '？'
            result, dur, cost = call_model(kind, name, req['input'], req.get('model') or DEFAULT_MODEL,
                                           req.get('ship'), req.get('system_extra'),
                                           req.get('guide'), req.get('session'), req.get('born'),
                                           req.get('names'))
            key = 'intent' if kind == 'decide' else 'plan'
            note_unavailable(None)  # 叫得到了：之前的限流已經過去
            self.send(200, {key: result, 'duration_ms': dur, 'cost_usd': cost})
        except Refused as e:
            note_error(e.kind, str(e), name)
            if e.code == 503:
                note_unavailable(str(e))
            self.send(e.code, {'error': str(e), 'kind': e.kind})
        except Exception as e:  # 請求本身壞了（少欄位、不是 JSON）
            note_error('bad_request', repr(e), name)
            self.send(400, {'error': repr(e)[:400], 'kind': 'bad_request'})


if __name__ == '__main__':
    print('brain server on %s:%d（上限 %s）' % (BIND, PORT, config), flush=True)
    ThreadingHTTPServer((BIND, PORT), H).serve_forever()
