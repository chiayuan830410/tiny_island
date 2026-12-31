#!/usr/bin/env python3
# 主機側大腦服務：包 claude -p。為什麼跑主機：訂閱憑證在 macOS Keychain，
# 容器拿不到（SPEC §12）。隔離參數照 SPEC §11；每次呼叫記 calls.jsonl。
import json, os, subprocess, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.abspath(__file__))
SCHEMA = open(os.path.join(ROOT, 'action_schema.json')).read()
SYSTEM_T = open(os.path.join(ROOT, 'character_system.txt')).read()
EMPTY = '/tmp/island-empty'
LOG = os.path.join(ROOT, 'calls.jsonl')
os.makedirs(EMPTY, exist_ok=True)

def decide(name, snapshot, model, system_extra=None):
    env = dict(os.environ)
    env.pop('ANTHROPIC_API_KEY', None)
    env['CLAUDE_CODE_DISABLE_AUTO_MEMORY'] = '1'
    env['CLAUDE_CODE_DISABLE_CLAUDE_MDS'] = '1'
    system = SYSTEM_T.replace('{NAME}', name)
    if system_extra:  # 測試場景用的附加提示（正式局不帶）
        system += '\n\n' + system_extra
    t0 = time.time()
    p = subprocess.run(
        ['claude', '-p', '--model', model,
         '--system-prompt', system,
         '--tools', '', '--disallowedTools', 'mcp__*', '--strict-mcp-config',
         '--setting-sources', '', '--disable-slash-commands',
         '--no-session-persistence',
         '--output-format', 'json', '--json-schema', SCHEMA],
        input=snapshot.encode(), capture_output=True, cwd=EMPTY, env=env, timeout=180)
    dur = int((time.time() - t0) * 1000)
    out = json.loads(p.stdout.decode() or '{}')
    if out.get('is_error'):
        raise RuntimeError(str(out.get('result'))[:300])
    res = out.get('result')
    intent = json.loads(res) if isinstance(res, str) else res
    usage = out.get('usage') or {}
    rec = {'t': time.time(), 'name': name, 'model': model, 'dur_ms': dur,
           'cost': out.get('total_cost_usd', 0),
           'tokens_in': usage.get('input_tokens'),
           'tokens_out': usage.get('output_tokens'),
           'cache_read': usage.get('cache_read_input_tokens'),
           'intent': intent, 'input': snapshot}
    with open(LOG, 'a') as f:
        f.write(json.dumps(rec, ensure_ascii=False) + '\n')
    return {'intent': intent, 'duration_ms': dur, 'cost_usd': out.get('total_cost_usd', 0)}

class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass
    def do_GET(self):
        self.send_response(200); self.end_headers(); self.wfile.write(b'pong')
    def do_POST(self):
        try:
            n = int(self.headers.get('Content-Length', 0))
            req = json.loads(self.rfile.read(n))
            resp = decide(req['name'], req['input'], req.get('model', 'claude-haiku-5-5'),
                          req.get('system_extra'))
            body = json.dumps(resp, ensure_ascii=False).encode()
            self.send_response(200)
        except Exception as e:
            body = json.dumps({'error': str(e)[:400]}, ensure_ascii=False).encode()
            self.send_response(500)
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        self.wfile.write(body)

print('brain server on :17777')
ThreadingHTTPServer(('0.0.0.0', 17777), H).serve_forever()
