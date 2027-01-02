#!/usr/bin/env python3
# 大腦服務的自動測試：把 claude 換成假的指令，零 token。
# 跑法（不動主機）：tools/braintest.sh
import importlib, json, os, re, stat, sys, tempfile, threading, unittest, urllib.error, urllib.request
from http.server import ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))

FAKE = r'''#!/usr/bin/env python3
import json, os, sys
d = os.environ['ISLAND_BRAIN_DIR']
json.dump({'argv': sys.argv[1:], 'cwd': os.getcwd(), 'has_key': 'ANTHROPIC_API_KEY' in os.environ,
           'has_token': 'ANTHROPIC_AUTH_TOKEN' in os.environ,
           'no_memory': os.environ.get('CLAUDE_CODE_DISABLE_AUTO_MEMORY'),
           'no_claude_mds': os.environ.get('CLAUDE_CODE_DISABLE_CLAUDE_MDS'),
           'no_advisor': os.environ.get('CLAUDE_CODE_DISABLE_ADVISOR_TOOL'),
           'no_attachments': os.environ.get('CLAUDE_CODE_DISABLE_ATTACHMENTS'),
           'stdin': sys.stdin.read()}, open(os.path.join(d, 'last_call.json'), 'w'), ensure_ascii=False)
mode = open(os.path.join(d, 'fake_mode')).read().strip()
if mode == 'slow':
    import time
    time.sleep(1.5)  # 好幾個人同時在想：回覆還沒回來時，別的呼叫已經進來了
if mode == 'lost' and '--resume' in sys.argv:
    print('No conversation found with session ID: x')
elif mode == 'error':
    print(json.dumps({'is_error': True, 'result': 'rate limit reached'}))
elif mode == 'garbage':
    print(json.dumps({'result': '這不是 JSON', 'total_cost_usd': 0.001}))
elif mode == 'plan':
    print(json.dumps({'result': json.dumps({'people': [], 'cargo': []}), 'total_cost_usd': 0.02}))
else:
    cost = 0.001
    if mode in ('cumulative', 'lost'):
        # 真的 claude：延續的對話回報整段對話累計的金額（每一輪 0.01）
        sid = sys.argv[sys.argv.index('--resume' if '--resume' in sys.argv else '--session-id') + 1]
        path = os.path.join(d, 'fake_total_' + sid)
        cost = (float(open(path).read()) if os.path.exists(path) else 0) + 0.01
        open(path, 'w').write(repr(cost))
    print(json.dumps({'result': json.dumps({'action': 'rest', 'reason': '累了'}, ensure_ascii=False),
                      'total_cost_usd': cost, 'usage': {'input_tokens': 3, 'output_tokens': 9}}))
'''


class BrainServerTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        fake = os.path.join(self.dir, 'claude')
        with open(fake, 'w') as f:
            f.write(FAKE)
        os.chmod(fake, os.stat(fake).st_mode | stat.S_IEXEC)
        os.environ.update(ISLAND_BRAIN_DIR=self.dir, ISLAND_CLAUDE_BIN=fake,
                          ISLAND_EMPTY_DIR=os.path.join(self.dir, 'empty'), ANTHROPIC_API_KEY='should-be-removed',
                          ANTHROPIC_AUTH_TOKEN='should-be-removed-too')
        self.mode('ok')
        self.start()

    def start(self):
        sys.path.insert(0, HERE)
        self.srv_mod = importlib.reload(importlib.import_module('server'))
        self.httpd = ThreadingHTTPServer(('127.0.0.1', 0), self.srv_mod.H)
        self.base = 'http://127.0.0.1:%d' % self.httpd.server_address[1]
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def tearDown(self):
        self.httpd.shutdown()

    def mode(self, m):
        with open(os.path.join(self.dir, 'fake_mode'), 'w') as f:
            f.write(m)

    def last(self):
        return json.load(open(os.path.join(self.dir, 'last_call.json')))

    def call(self, path, body=None):
        req = urllib.request.Request(self.base + path,
                                     data=None if body is None else json.dumps(body).encode(),
                                     headers={'Content-Type': 'application/json'})
        try:
            with urllib.request.urlopen(req) as r:
                raw = r.read()
                return r.status, json.loads(raw) if r.headers['Content-Type'].startswith('application/json') else raw
        except urllib.error.HTTPError as e:
            return e.code, json.loads(e.read())

    def decide(self, **kw):
        body = {'name': '林阿水', 'ship': 'east', 'input': '{"看到":["（無）"]}', 'model': 'claude-haiku-5-5'}
        body.update(kw)
        return self.call('/decide', body)

    def test_decide_is_isolated_and_logged(self):
        code, resp = self.decide()
        self.assertEqual(code, 200)
        self.assertEqual(resp['intent']['action'], 'rest')
        seen = self.last()
        argv = seen['argv']
        self.assertFalse(seen['has_key'], '訂閱額度：ANTHROPIC_API_KEY 必須拿掉')
        self.assertFalse(seen['has_token'], '訂閱額度：ANTHROPIC_AUTH_TOKEN 的優先序也在訂閱之前，一樣要拿掉')
        self.assertEqual(seen['no_memory'], '1')
        self.assertEqual(seen['no_claude_mds'], '1', '任何 CLAUDE.md 都不載入（含使用者全域那一份）')
        self.assertEqual(seen['no_advisor'], '1', '顧問工具要關掉：工具只能有 StructuredOutput')
        self.assertEqual(seen['no_attachments'], '1', '剩餘 token 提示與 @檔案展開要關掉')
        self.assertEqual(argv[argv.index('--setting-sources') + 1], '', '使用者、專案、本機設定都不載入')
        self.assertIn('--disable-slash-commands', argv)
        self.assertEqual(os.listdir(seen['cwd']), [], '執行資料夾是空的')
        self.assertEqual(os.path.realpath(seen['cwd']), os.path.realpath(os.path.join(self.dir, 'empty')))
        self.assertEqual(argv[argv.index('--tools') + 1], '', '所有工具都要關掉')
        self.assertIn('--strict-mcp-config', argv)
        self.assertIn('--no-session-persistence', argv)
        self.assertIn('林阿水', argv[argv.index('--system-prompt') + 1])
        self.assertIn('"action"', argv[argv.index('--json-schema') + 1])
        rec = json.loads(open(os.path.join(self.dir, 'calls.jsonl')).read().strip())
        self.assertEqual((rec['name'], rec['ship'], rec['kind']), ('林阿水', 'east', 'decide'))
        self.assertEqual(self.call('/status')[1]['calls_today'], 1)

    def test_session_continues_and_restarts_when_lost(self):
        # 帶了鍵：第一輪開新對話，第二輪接同一個；不同的鍵是不同的對話
        self.assertEqual(self.decide(session='w1:7')[0], 200)
        argv = self.last()['argv']
        sid = argv[argv.index('--session-id') + 1]
        self.assertNotIn('--no-session-persistence', argv)
        self.assertEqual(argv[argv.index('--autocompact') + 1], '100000')
        self.decide(session='w1:7')
        argv = self.last()['argv']
        self.assertEqual(argv[argv.index('--resume') + 1], sid)
        self.decide(session='w1:8')
        argv = self.last()['argv']
        self.assertNotEqual(argv[argv.index('--session-id') + 1], sid)
        # 重開服務還接得上
        self.httpd.shutdown()
        self.start()
        self.decide(session='w1:7')
        argv = self.last()['argv']
        self.assertEqual(argv[argv.index('--resume') + 1], sid)
        # 對話檔不見了：重開一個新的，這一輪照樣有回覆
        self.mode('lost')
        code, resp = self.decide(session='w1:7')
        self.assertEqual((code, resp['intent']['action']), (200, 'rest'))
        argv = self.last()['argv']
        new_sid = argv[argv.index('--session-id') + 1]
        self.assertNotEqual(new_sid, sid)
        self.mode('ok')
        self.decide(session='w1:7')
        argv = self.last()['argv']
        self.assertEqual(argv[argv.index('--resume') + 1], new_sid)
        # 出發前的決定不接對話
        self.mode('plan')
        self.call('/prepare', {'name': 'east', 'ship': 'east', 'input': '{}', 'model': 'claude-haiku-5-5',
                               'session': 'w1:7'})
        self.assertIn('--no-session-persistence', self.last()['argv'])

    def test_guide_fixed_part_is_in_decide_prompt_only(self):
        # 通則固定的那一份（物品以外各類的全文＋物品的名字）由遊戲帶來，接在角色提示詞最後；大腦服務不另存一份
        guide = '## 作物\n\n### 地瓜\n\n- 種子是地瓜，約 150 天熟\n\n## 物品\n\n這一類在這裡只列名字。\n\n刀｜斧頭\n'
        self.assertEqual(self.decide(guide=guide, system_extra='（測試附加）')[0], 200)
        seen = self.last()
        argv = seen['argv']
        system = argv[argv.index('--system-prompt') + 1]
        self.assertTrue(system.startswith('你是林阿水'))
        self.assertIn('物品的條目不在那裡', system)
        self.assertNotIn('通則的全文就在這份說明的最後', system)
        self.assertTrue(system.endswith('通則：\n\n' + guide + '\n\n（測試附加）'), system[-80:])
        self.assertNotIn('通則目錄', system)
        # 隔離照舊：全文是放在系統提示詞裡，不是靠 claude 自己去載入什麼檔案
        self.assertEqual(seen['no_claude_mds'], '1')
        self.assertEqual(seen['no_memory'], '1')
        self.assertEqual(argv[argv.index('--setting-sources') + 1], '')
        self.assertEqual(argv[argv.index('--tools') + 1], '')
        self.assertEqual(os.listdir(seen['cwd']), [])
        # 同一個角色下一輪帶同一份通則、不一樣的快照（「通則」欄附的條目每一輪不同），
        # 系統提示詞一個字都不變：跟著情況變的東西只在輸入裡，不進系統提示詞（延續對話才吃得到快取）
        turn2 = '{"通則":["竹竿：砍倒竹子得到"],"查到的通則":["【斧頭】砍樹用"]}'
        self.decide(guide=guide, system_extra='（測試附加）', input=turn2)
        seen2 = self.last()
        argv = seen2['argv']
        self.assertEqual(argv[argv.index('--system-prompt') + 1], system)
        self.assertNotIn('砍倒竹子得到', system)
        # 沒帶通則（自動測試）照樣能問，只是提示詞後面沒有那一段
        self.decide()
        argv = self.last()['argv']
        self.assertNotIn('通則：\n', argv[argv.index('--system-prompt') + 1])
        # 出發前的決定不帶通則：就算請求裡有也不接，隔離一樣
        self.mode('plan')
        code, _ = self.call('/prepare', {'name': 'east', 'ship': 'east', 'input': '{}',
                                         'model': 'claude-haiku-5-5', 'guide': guide})
        self.assertEqual(code, 200)
        seen = self.last()
        argv = seen['argv']
        self.assertEqual(argv[argv.index('--system-prompt') + 1],
                         self.srv_mod.SYSTEM['prepare'].replace('{NAME}', 'east'))
        self.assertNotIn('地瓜', argv[argv.index('--system-prompt') + 1])
        self.assertEqual((seen['no_claude_mds'], seen['no_advisor'], seen['no_attachments']), ('1', '1', '1'))
        self.assertEqual(argv[argv.index('--setting-sources') + 1], '')

    def records(self):
        return [json.loads(l) for l in open(os.path.join(self.dir, 'calls.jsonl'), encoding='utf-8')]

    def test_session_cost_is_per_turn_not_cumulative(self):
        self.mode('cumulative')
        for _ in range(3):
            code, resp = self.decide(session='w1:7')
            self.assertEqual(code, 200)
            self.assertAlmostEqual(resp['cost_usd'], 0.01)
        self.assertEqual([round(r['cost'], 6) for r in self.records()], [0.01, 0.01, 0.01])
        self.assertEqual([round(r['cost_total'], 6) for r in self.records()], [0.01, 0.02, 0.03])
        self.assertAlmostEqual(self.call('/status')[1]['cost_today'], 0.03)
        # 另一個角色是另一個對話，各算各的
        self.assertAlmostEqual(self.decide(session='w1:8')[1]['cost_usd'], 0.01)
        # 重開服務：接得上同一個對話，前面的不會再算一次
        self.httpd.shutdown()
        self.start()
        self.assertAlmostEqual(self.decide(session='w1:7')[1]['cost_usd'], 0.01)
        self.assertAlmostEqual(self.call('/status')[1]['cost_today'], 0.05)
        # 對話檔不見了、重開新對話：新對話從 0 算起
        self.mode('lost')
        self.decide(session='w1:7')
        self.mode('cumulative')
        self.assertAlmostEqual(self.decide(session='w1:7')[1]['cost_usd'], 0.01)
        self.assertAlmostEqual(self.records()[-1]['cost_total'], 0.02)
        # 沒接對話的呼叫（出發前的決定、自動測試）回報的就是這一輪
        self.mode('ok')
        self.assertAlmostEqual(self.decide()[1]['cost_usd'], 0.001)

    def test_old_session_table_picks_up_totals_from_log(self):
        # 舊版的表只存對話代號、紀錄的 cost 是累計值：升級後第一輪不能把整段對話再算一次
        self.httpd.shutdown()
        with open(os.path.join(self.dir, 'sessions.json'), 'w') as f:
            json.dump({'w1:7': 'old-sid'}, f)
        with open(os.path.join(self.dir, 'calls.jsonl'), 'w') as f:
            f.write(json.dumps({'t': 1, 'session': 'old-sid', 'cost': 0.02}) + '\n')
            f.write(json.dumps({'t': 2, 'session': 'old-sid', 'cost': 0.05}) + '\n')
        with open(os.path.join(self.dir, 'fake_total_old-sid'), 'w') as f:
            f.write('0.05')
        self.mode('cumulative')
        self.start()
        code, resp = self.decide(session='w1:7')
        self.assertEqual(code, 200)
        self.assertEqual(self.last()['argv'][self.last()['argv'].index('--resume') + 1], 'old-sid')
        self.assertAlmostEqual(resp['cost_usd'], 0.01)
        self.assertAlmostEqual(self.call('/status')[1]['cost_today'], 0.01)

    def test_fable_models_are_refused_without_calling(self):
        for model in ('claude-fable-5-2', 'claude-mythos-5-2', 'Claude-FABLE-9'):
            code, resp = self.decide(model=model)
            self.assertEqual((code, resp['kind']), (400, 'forbidden_model'))
        self.assertFalse(os.path.exists(os.path.join(self.dir, 'last_call.json')), '被拒絕的模型不該真的呼叫')

    def test_daily_call_cap_blocks_then_resumes(self):
        self.assertEqual(self.call('/config', {'daily_call_cap': 2})[0], 200)
        self.assertEqual(self.decide()[0], 200)
        self.assertEqual(self.decide()[0], 200)
        code, resp = self.decide()
        self.assertEqual((code, resp['kind']), (429, 'daily_cap'))
        status = self.call('/status')[1]
        self.assertFalse(status['ok'])
        self.assertIn('2', status['reason'])
        self.call('/config', {'daily_call_cap': 5})
        self.assertTrue(self.call('/status')[1]['ok'])
        self.assertEqual(self.decide()[0], 200)
        self.assertEqual(json.load(open(os.path.join(self.dir, 'config.json')))['daily_call_cap'], 5)

    def test_daily_call_cap_counts_calls_still_waiting(self):
        # 上限 2、四個人同時問：檢查時前兩個都還沒回來，只看「已經回來的」的話四個全會放行
        self.call('/config', {'daily_call_cap': 2})
        self.mode('slow')
        codes = []
        threads = [threading.Thread(target=lambda: codes.append(self.decide()[0])) for _ in range(4)]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        self.assertEqual(sorted(codes), [200, 200, 429, 429])
        self.assertEqual(self.call('/status')[1]['calls_today'], 2, '一次都沒超出上限')

    def test_call_that_fails_gives_its_slot_back(self):
        self.call('/config', {'daily_call_cap': 1})
        self.mode('error')
        self.assertEqual(self.decide()[0], 503)
        self.mode('ok')
        self.assertEqual(self.decide()[0], 200, '叫不到模型的那次不佔名額')
        self.assertEqual(self.decide()[0], 429)

    def test_status_holds_after_model_unavailable(self):
        # 被限流之後 /status 不能馬上說沒事：世界每 30 秒探一次，說沒事就接續、又撞、又停（SPEC §9）
        self.assertTrue(self.call('/status')[1]['ok'])
        self.mode('error')
        self.assertEqual(self.decide()[0], 503)
        status = self.call('/status')[1]
        self.assertFalse(status['ok'], '剛被限流：還不行')
        self.assertIn('rate limit', status['reason'])
        # 等的時間過了就說可以（不真的等：把那次的時間往前撥）
        self.srv_mod.unavailable['t'] -= self.srv_mod.UNAVAILABLE_HOLD_S + 1
        self.assertTrue(self.call('/status')[1]['ok'])
        # 又撞到一次、接著叫得到了：馬上說可以
        self.assertEqual(self.decide()[0], 503)
        self.mode('ok')
        self.assertEqual(self.decide()[0], 200)
        self.assertTrue(self.call('/status')[1]['ok'])

    def test_default_caps_without_config_file(self):
        self.assertFalse(os.path.exists(os.path.join(self.dir, 'config.json')))
        cfg = self.call('/stats')[1]['config']
        self.assertEqual((cfg['daily_call_cap'], cfg['daily_cost_cap_usd']), (20000, 20.0), 'SPEC §11 的預設值')

    def test_daily_cost_cap_blocks(self):
        self.call('/config', {'daily_cost_cap_usd': 0.0015})
        self.assertEqual(self.decide()[0], 200)
        self.assertEqual(self.decide()[0], 200)  # 0.001 還沒到、0.002 到了
        self.assertEqual(self.decide()[0], 429)

    def test_model_error_is_503_and_not_counted(self):
        self.mode('error')
        code, resp = self.decide()
        self.assertEqual((code, resp['kind']), (503, 'model_error'))
        self.assertIn('rate limit', resp['error'])
        self.assertEqual(self.call('/status')[1]['calls_today'], 0)
        self.assertEqual(self.call('/stats')[1]['errors'][0]['kind'], 'model_error')

    def test_bad_output_is_422_but_counted(self):
        self.mode('garbage')
        code, resp = self.decide()
        self.assertEqual((code, resp['kind']), (422, 'bad_output'))
        self.assertEqual(self.call('/status')[1]['calls_today'], 1, '花掉的用量要算')

    def test_born_on_island_gets_its_own_opening(self):
        # 島上出生的人（SPEC §4.7、§11）：第一段不能說他是坐船來的；其餘提示詞相同
        self.assertEqual(self.decide()[0], 200)
        argv = self.last()['argv']
        ship = argv[argv.index('--system-prompt') + 1]
        self.assertIn('坐船渡海', ship)
        self.assertEqual(self.decide(born=True, name='一個還沒有名字的孩子')[0], 200)
        argv = self.last()['argv']
        born = argv[argv.index('--system-prompt') + 1]
        self.assertTrue(born.startswith('你是一個還沒有名字的孩子，在一座海島上出生'), born[:60])
        for word in ('坐船', '唐山', '出發之前', '{ORIGIN}', '{NAME}'):
            self.assertNotIn(word, born.split('\n')[0])
        self.assertEqual(born.split('\n', 1)[1], ship.split('\n', 1)[1])

    def test_family_actions_are_listed_without_telling_anyone_to_use_them(self):
        # 同房、取名只是清單上的一個動作與一個欄位；提示詞不能叫人去生孩子（第一原則）
        schema = json.load(open(os.path.join(HERE, 'action_schema.json'), encoding='utf-8'))
        self.assertIn('lie_with', schema['properties']['action']['enum'])
        self.assertIn('name_child', schema['properties'])
        text = open(os.path.join(HERE, 'character_system.txt'), encoding='utf-8').read()
        for word in ('生孩子', '生小孩', '繁衍', '後代', '傳宗', '懷孕', '應該', '最好'):
            self.assertNotIn(word, text)

    def test_consult_is_listed_as_a_fact_not_a_suggestion(self):
        # 查通則的動作（SPEC 附錄 G，Ken 2027-01-01 裁示）：清單上有、提示詞講得出查到的在哪一欄；
        # 只講有這個動作、結果在哪，不叫人去查（第一原則）。出發前的決定沒有通則，也就沒有這個動作
        enum = json.load(open(os.path.join(HERE, 'action_schema.json'), encoding='utf-8'))['properties']['action']['enum']
        self.assertIn('consult', enum)
        text = open(os.path.join(HERE, 'character_system.txt'), encoding='utf-8').read()
        line = [l for l in text.split('\n') if l.startswith('- consult：')]
        self.assertEqual(len(line), 1)
        self.assertIn('查到的通則', line[0])
        self.assertIn('查到的通則', text.split('欄位有：', 1)[1].split('。', 1)[0], '輸入的欄位清單要列出這一欄')
        guide_part = [l for l in text.split('\n') if '通則' in l]
        for l in guide_part:
            for word in ('應該', '最好', '記得先', '不妨', '建議', '先查', '要先'):
                self.assertNotIn(word, l)
        # 提示詞不寫死數字（一次附幾條、留幾條）：那些數字在遊戲帶來的通則裡，從同一份設定印
        self.assertNotRegex(line[0], r'[0-9三]\s*條')
        prep = open(os.path.join(HERE, 'prepare_system.txt'), encoding='utf-8').read()
        for word in ('consult', '查到的通則'):
            self.assertNotIn(word, prep)

    def test_prompt_and_schema_name_the_same_actions_and_fields(self):
        # 提示詞和 schema 是同一組動作、同一組欄位：schema 有的動作提示詞都有一行說明，
        # 提示詞裡出現的每個英文名（動作、欄位）schema 裡都有——拿掉的動作不會殘留，新加的不會漏寫
        schema = json.load(open(os.path.join(HERE, 'action_schema.json'), encoding='utf-8'))
        enum, fields = schema['properties']['action']['enum'], set(schema['properties'])
        self.assertEqual(len(enum), len(set(enum)), '動作清單有重複')
        # 【待「對象一律寫編號」（D70）的提示詞子任務拿掉】schema 先開放了新欄位與新動作（世界已經認得），
        # 提示詞還沒改寫：這幾個暫時只在 schema 裡。提示詞一寫進去，下面兩行就要刪——留著會讓「漏寫」測不出來
        pending_fields = {'count', 'at', 'text'}
        pending_actions = {'tether', 'release', 'yoke', 'unyoke'}
        self.assertTrue(pending_fields <= fields and pending_actions <= set(enum), 'schema 要有新欄位與新動作')
        fields, enum = fields - pending_fields, [a for a in enum if a not in pending_actions]
        text = open(os.path.join(HERE, 'character_system.txt'), encoding='utf-8').read()
        field_part, action_part = text.split('每次回覆只能是一個 JSON', 1)[1].split('\n動作。', 1)
        listed = re.findall(r'^- ([a-z_]+)', field_part, re.M)
        self.assertEqual(sorted(listed), sorted(fields), '提示詞列的欄位和 schema 不是同一組')
        described = []
        for head in re.findall(r'^- ([a-z_／]+)：', action_part, re.M):
            described += head.split('／')
        self.assertEqual(sorted(described), sorted(enum), '提示詞有說明的動作和 schema 的清單不是同一組')
        mentioned = set(re.findall(r'[a-z_]+', text)) - fields
        self.assertEqual(mentioned - set(enum), set(), '提示詞提到了 schema 裡沒有的動作名')

    def test_missing_claude_is_503(self):
        self.srv_mod.CLAUDE = os.path.join(self.dir, 'no-such-binary')
        self.assertEqual(self.decide()[0], 503)

    def test_prepare_uses_its_own_prompt_and_schema(self):
        self.mode('plan')
        code, resp = self.call('/prepare', {'name': '東船', 'ship': 'east', 'input': '{}', 'model': 'claude-haiku-5-5'})
        self.assertEqual(code, 200)
        self.assertEqual(resp['plan'], {'people': [], 'cargo': []})
        argv = self.last()['argv']
        self.assertIn('"people"', argv[argv.index('--json-schema') + 1])
        self.assertIn('不知道這座島上有沒有人', argv[argv.index('--system-prompt') + 1])

    def test_stats_dashboard_and_reload(self):
        self.decide()
        self.decide(name='陳石', ship='west')
        stats = self.call('/stats')[1]
        self.assertEqual(stats['calls_today'], 2)
        self.assertEqual(stats['by_ship']['east']['calls'], 1)
        self.assertEqual(stats['by_ship']['west']['calls'], 1)
        self.assertEqual(stats['recent'][0]['name'], '陳石')
        self.assertAlmostEqual(stats['cost_today'], 0.002)
        code, html = self.call('/dashboard')
        self.assertEqual(code, 200)
        self.assertIn('模型用量'.encode(), html)
        # 重開服務：今天的用量要從紀錄檔撿回來，上限不能因為重開就歸零
        self.httpd.shutdown()
        self.start()
        self.assertEqual(self.call('/status')[1]['calls_today'], 2)

    def test_unknown_path_and_bad_body(self):
        self.assertEqual(self.call('/nope', {})[0], 400)
        self.assertEqual(self.call('/decide', {'name': 'x'})[0], 400)
        self.assertEqual(self.call('/config', {'daily_call_cap': -1})[0], 400)


if __name__ == '__main__':
    unittest.main(verbosity=2)
