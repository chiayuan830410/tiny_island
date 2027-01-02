#!/usr/bin/env python3
# 「編號翻回名字」只給人看（D70 子任務 5）：世界送來的編號對照只進 calls.jsonl 與儀表板，
# 絕不進送給模型的內容。零 token（claude 換成假的指令）。跑法：tools/braintest.sh
import json, os, sys, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_server
from test_server import BrainServerTest

# 回的決定由測試指定（fake_intent 檔），其餘記錄跟 test_server 的假指令一樣
FAKE = test_server.FAKE.replace(
    "json.dumps({'action': 'rest', 'reason': '累了'}, ensure_ascii=False)",
    "open(os.path.join(d, 'fake_intent')).read()")

NAMES = {'301': '甲乙溪', '214': '丙丁箱', '260': '戊己箭', '做#18': '搓繩'}
SNAPSHOT = '{"看到":["[301] 一道流水（北偏西，幾步外）(-12, 5, 433)","[214] 一個貨箱（南就在旁邊）(1, 5, 440)"]}'


class GlossTest(unittest.TestCase):
    setUp, start, tearDown, mode, last, call, decide = (
        BrainServerTest.setUp, BrainServerTest.start, BrainServerTest.tearDown, BrainServerTest.mode,
        BrainServerTest.last, BrainServerTest.call, BrainServerTest.decide)

    def reply(self, intent, **kw):
        with open(os.path.join(self.dir, 'claude'), 'w') as f:
            f.write(FAKE)
        with open(os.path.join(self.dir, 'fake_intent'), 'w') as f:
            f.write(json.dumps(intent, ensure_ascii=False))
        return self.decide(input=SNAPSHOT, **kw)

    def record(self):
        return json.loads(open(os.path.join(self.dir, 'calls.jsonl')).read().strip().splitlines()[-1])

    def test_describe(self):
        d = self.srv_mod.describe
        self.assertEqual(d('[301]', NAMES), '[301] 甲乙溪')
        self.assertEqual(d('做#18', NAMES), '做#18 搓繩')
        self.assertEqual(d('[999] 與 [214]', NAMES), '[999] 與 [214] 丙丁箱', '查不到的號原樣留著')
        self.assertEqual(d('(-4, 6, 446)', NAMES), '(-4, 6, 446)', '座標不動')
        self.assertEqual(d('[301]', None), '[301]', '沒送對照（舊的遊戲端）照原樣')
        self.assertEqual(d('[301]', ['不是 dict']), '[301]')

    def test_names_reach_log_and_dashboard_not_model(self):
        code, resp = self.reply({'action': 'fill_waterskin', 'target': '[214]', 'with': '[301]', 'count': '2',
                                 'reason': '渴'}, names=NAMES)
        self.assertEqual(code, 200)
        # 送給模型的：輸入一字不差、系統提示與參數裡找不到任何一個名字
        seen = self.last()
        self.assertEqual(seen['stdin'], SNAPSHOT)
        blob = json.dumps(seen['argv'], ensure_ascii=False)
        for name in NAMES.values():
            self.assertNotIn(name, blob, '編號對照是給人看的，不能進 claude 的參數：' + name)
        self.assertNotIn('names', blob)
        # 回給遊戲的決定原樣
        self.assertEqual(resp['intent']['target'], '[214]')
        # 紀錄與儀表板：有名字
        rec = self.record()
        self.assertEqual(rec['gloss'], {'target': '[214] 丙丁箱', 'with': '[301] 甲乙溪'})
        self.assertEqual(rec['intent']['target'], '[214]', 'intent 本身不改')
        recent = self.call('/stats')[1]['recent'][0]
        self.assertEqual(recent['gloss']['with'], '[301] 甲乙溪')
        self.assertEqual((recent['with'], recent['count']), ('[301]', '2'))

    def test_method_and_missing_names(self):
        self.reply({'action': 'craft', 'target': '做#18', 'with': '[260] [999]', 'reason': 'x'}, names=NAMES)
        self.assertEqual(self.record()['gloss'], {'target': '做#18 搓繩', 'with': '[260] 戊己箭 [999]'})

    def test_old_client_without_names(self):
        code, _ = self.reply({'action': 'drink', 'target': '流水', 'reason': 'x'})
        self.assertEqual(code, 200)
        self.assertNotIn('gloss', self.record())
        self.assertEqual(self.call('/stats')[1]['recent'][0]['gloss'], {})
        self.assertEqual(self.last()['stdin'], SNAPSHOT)


if __name__ == '__main__':
    unittest.main(verbosity=2)
