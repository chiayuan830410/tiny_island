#!/usr/bin/env python3
# tools/playreport 純邏輯的測試（小的假資料，零 token）。跑法：tools/braintest.sh
import json, os, sys, tempfile, unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import playreport as P

R = P.load_rules()
UTC8 = P.tz_from_offset('+0800')


def call(t, name, action, just='到了', ship='south', dur=2.0, body=('不渴',), target='', to='', kind='decide', cost=0.01,
         with_='', at='', count='', gloss=None):
    snap = {'剛剛': just, '身體': list(body)}
    intent = {'action': action, 'reason': 'x'}
    if target:
        intent['target'] = target
    if to:
        intent['to'] = to
    for k, v in (('with', with_), ('at', at), ('count', count)):
        if v:
            intent[k] = v
    rec = {'t': t, 'kind': kind, 'ship': ship, 'name': name, 'dur_ms': int(dur * 1000), 'cost': cost,
           'intent': intent, 'input': json.dumps(snap, ensure_ascii=False)}
    if gloss:
        rec['gloss'] = gloss
    return rec


def logline(epoch, text, level='ACTION'):
    import datetime as dt
    stamp = dt.datetime.fromtimestamp(epoch, dt.timezone.utc).strftime('%Y-%m-%d %H:%M:%S')
    return '%s: %s[Server]: %s\n' % (stamp, level, text)


class Rules(unittest.TestCase):
    def test_table_is_consistent(self):
        cats = {c['id'] for c in R['categories']}
        mss = {m['id'] for m in R['milestones']}
        for o in R['outcomes']:
            self.assertIn(o['category'], cats, o['pattern'])
            for m in o.get('milestones', []):
                self.assertIn(m, mss, o['pattern'])
        for need in ('blocked', 'not_found', 'unheard', 'repeat', 'sleep_severe', 'other_fail'):
            self.assertIn(need, cats)

    def test_numbered_outcomes(self):
        # D70 回報句型 R1–R13（refs.lua 的 say）＋新動作：分成「沒寫編號」「搆不到」「號不對」三類
        cases = {
            '沒寫要喝哪一樣，沒喝': 'no_number',
            '沒寫要給誰，東西沒給出去': 'no_number',
            '沒寫要拴在哪裡，沒拴': 'no_number',
            '沒寫要穿戴哪一件，沒穿上': 'no_number',  # 舊句型也有，穿脫現在是編號：算沒寫
            '對象寫的是「溪水」，沒有編號，沒喝': 'no_number',
            '對象寫的是「繩子」，沒有做法編號，什麼也沒做': 'no_number',
            '這一次的輸入裡沒有 [88]，沒拿': 'no_number',
            '對象寫了 2 個編號（[10]、[12]），沒寫清楚是哪一個，沒喝': 'no_number',
            'with 沒寫箭': 'no_number',  # R9 的句子中間有「；」，會被切成兩句
            '身上的箭有 [260] 竹箭、[261] 鐵鏃箭，沒動手': 'no_number',
            '[215] 米（一斤裝）有 497 個，沒寫幾個，沒拿': 'no_number',
            'count 寫的是「很多」，不是數字，沒拿': 'no_number',
            'at 寫的是「北邊」，不是位置，沒擺': 'no_number',
            '通則裡沒有「做#999」這個做法，什麼也沒做': 'no_number',
            '[301] 流水在北偏西 14 公尺外 (-12, 5, 433)，伸手搆不到，沒喝': 'out_of_reach',
            '[411] 竹頂在上面，太高了，搆不到，沒拿': 'out_of_reach',
            '(-4, 6, 446) 離這裡 7 公尺，伸手搆不到，沒擺': 'out_of_reach',
            '[531] 枝柴已經不在 (-1, 6, 440) 了，沒拿': 'wrong_thing',
            '[502] 月桃在西 12 公尺外 (-15, 6, 442)，可是它不是水或裝著水的容器，沒喝': 'wrong_thing',
            '[215] 米（一斤裝）在貨箱裡，不在身上，東西沒給出去': 'wrong_thing',
            '(-4, 6, 446) 那一格有一叢月桃，火要生在空的格子裡，沒生火': 'wrong_thing',
            '(-4, 6, 446) 那一格有人躺著，沒生火': 'wrong_thing',
            '(445, 2, 0) 那一格是實心的草地，火要生在空的格子裡，它正上方 (445, 3, 0) 是空的，沒生火': 'wrong_thing',
            '(484, 2, 10) 那一格底下 (484, 1, 10) 是空的，前後左右也沒有搭起來的構件，沒有支撐，擺不住，往下第一個實心的是 (484, 0, 10) 的沙，沒生火': 'wrong_thing',
            '(2, 6, 445) 那一格是空的，它正上方 (2, 7, 445) 是實心的竹頂，上面的空間不夠，立不起來，沒擺': 'wrong_thing',
            '[215] 米只有 3 個，count 寫的是 5，沒拿': 'wrong_thing',
            'with 寫的 [502] 月桃不是這個動作用得上的東西，沒生火': 'wrong_thing',
            # tether／release／yoke／unyoke
            '手上已經牽著 [470] 水牛了，沒牽': 'other_fail',
            '[470] 水牛走開了，沒碰到牠': 'other_fail',
            '[470] 水牛身上沒有繩子，沒放開': 'other_fail',
            '[471] 山羊拉不了車，沒套車': 'other_fail',
            '[470] 水牛還沒長成，拉不動車，沒套車': 'other_fail',
            '[480] 牛車沒有套牛，沒卸車': 'other_fail',
            '把水牛拴在 [612] 木樁上了': 'ok',
            '把水牛套上了牛車，牽在手上': 'ok',
            '把水牛身上的繩子解下來，放開了': 'ok',
            # 成功的拿、放、給帶編號（Ken 2027-01-02 定）
            '撿起了 [531] 枝柴 3 個': 'ok',
            '從貨箱拿了 [215] 米（一斤裝） 20 個': 'ok',
            '放下了 [230] 米（一斤裝） 2 個，在 (3, 6, 9)': 'ok',
            '把 [230] 米（一斤裝）放進了 [410] 竹籃，只放得下 3 個': 'ok',
            '把 [230] 米（一斤裝） 3 個給了 [12] 阿福': 'ok',
            '把 [240] 陶鍋坯（濕） 1 個擺在地上晾，在 (3, 6, 9)，是 [512]': 'ok',
            '從窯裡拿了 [615] 陶鍋 1 個': 'ok',
            '把 [88] 山羌的屍體扛起來了': 'ok',
            '沒寫沒燒過的坯要擺在哪一格晾，沒放下': 'no_number',
            '[530] 營火已經熄了，柴沒添進去': 'wrong_thing',
            # 對聽不到的人照說（Q10）：仍是「對沒人的地方說話」
            '[12] 黃阿生在北 40 公尺外 (-4, 6, 402)，不在聽得到的地方': 'unheard',
        }
        for text, want in cases.items():
            for clause in P.clauses(text):
                self.assertEqual(P.classify_clause(clause, R)[0], want, clause)

    def test_old_sentences_unchanged_by_numbered_rules(self):
        # 舊句型（沒有編號）不能被新規則搶走
        self.assertEqual(P.classify_clause('沒寫要查通則的哪一條，什麼也沒查', R)[0], 'other_fail')
        self.assertEqual(P.classify_clause('走到了，可是貨箱在上面，太高了，還搆不到', R)[0], 'blocked')
        self.assertEqual(P.classify_clause('手上已經牽著水牛了', R)[0], 'other_fail')

    def test_consult_outcomes(self):
        # 查通則（consult，SPEC 附錄 G）的每一種回報都對得上一類；查通則算站著
        self.assertIn('consult', R['action_groups']['stand'])
        cases = {
            '查了通則的「竹牆片」': 'ok',
            '通則裡沒有「飛機」這一條': 'not_found',
            '通則裡沒有「鹿」這一條，名字裡有「鹿」的是：梅花鹿、鹿角（一支）': 'not_found',
            '通則裡叫「燒開水」的有 2 條：鐵鍋、陶鍋，沒寫是哪一條，什麼也沒查': 'not_found',
            '沒寫要查通則的哪一條，什麼也沒查': 'other_fail',
        }
        for text, want in cases.items():
            self.assertEqual(P.classify_clause(text, R)[0], want, text)

    def test_clauses(self):
        self.assertEqual(P.clauses('話說完了；附近沒有人聽到'), ['話說完了', '附近沒有人聽到'])
        self.assertEqual(P.clauses(['到了', '剛才那句話附近沒有人聽到']), ['到了', '剛才那句話附近沒有人聽到'])
        self.assertEqual(P.clauses(''), [])

    def test_classify(self):
        cases = {
            '被樹木草叢擋著，繞了幾次都擠不過去': ('blocked', []),
            '往陳小安那邊是深水，沒有往前走': ('blocked', []),
            '看不到那個地方，不知道往哪邊走，沒有動': ('not_found', []),
            '走到最後看到陳阿福的地方，沒看到他，話沒說出口': ('not_found', []),
            '附近沒有人聽到': ('unheard', []),
            '林阿秀不在聽得到的地方': ('unheard', []),
            '剛才那句話附近沒有人聽到': ('side_unheard', []),
            '已經在貨箱旁邊了': ('already_there', []),
            '材料不夠，缺纖維': ('other_fail', []),
            '捧起溪水喝了，口不渴了': ('ok', ['drank']),
            '水囊裝滿了': ('ok', ['filled']),
            '做好了：竹牆片': ('ok', ['crafted']),
            '山羌倒下了，東西散落在地上': ('ok', ['hunted']),
            '用刀打了山羌 3 下，打中身上、腿，牠倒下了，東西散落在地上': ('ok', ['hunted']),
            '徒手打了陳石 1 下，打中手臂，他還站著': ('ok', []),
            '用斧頭打了陳石 2 下，打中頭，他倒在地上不動了': ('ok', []),
            '徒手打了梅花鹿 1 下，打中腿，被林阿水用刀砍中身上': ('interrupted', []),
            '被一個陌生人徒手打中頭': ('interrupted', []),
            '睡到一半被打醒了，手臂很痛': ('interrupted', []),
            '沒寫要打誰、打什麼，沒動手': ('no_number', []),
            '按著自己的傷口按了一陣子，血止住了': ('ok', ['bandaged']),
            '用布把林阿水的傷口包起來了，血流得少了，還沒全止住': ('ok', ['bandaged']),
            '按著林阿水的傷口按了一陣子，血還是一直湧出來，止不住': ('other_fail', []),
            '陳石用布把我的傷口包起來了，血止住了': ('interrupted', []),
            '身上沒有在流血的傷口，沒做什麼': ('other_fail', []),
            '月桃不是能拿來包傷口的東西，沒包': ('other_fail', []),
            '看不出要打幾下，沒動手': ('other_fail', []),
            '梅花鹿跑遠了，追丟了': ('other_fail', []),
            '山羌倒下了，屍體留在原地': ('ok', ['hunted']),
            # 動物倒了還沒死、打死了是兩句（SPEC §4.3 攻擊）：只有打死才算獵到
            '徒手打了雞 2 下，打中頭、身上，牠倒在地上不動了': ('ok', []),
            '用石劍打了水牛 7 下，打中頭、腿，牠倒下了，屍體留在原地': ('ok', ['hunted']),
            '把山羌的屍體解體完了，得到小張獸皮×1、生山羌肉×9': ('ok', ['butchered']),
            '解體了一陣山豬的屍體，得到中張獸皮×1、生豬肉×15': ('ok', ['butchered']),
            '還沒解體完': ('ok', []),
            '手上沒有割得開皮肉的利器，山豬的屍體解不開': ('other_fail', []),
            '附近沒看到梅花鹿的屍體': ('not_found', []),
            '山羌的屍體已經腐爛，割不出能用的肉和皮': ('other_fail', []),
            '山羌的骨骸上沒有肉和皮可取': ('other_fail', []),
            '梅花鹿的屍體太重，扛不動': ('other_fail', []),
            '把雞的屍體扛起來了': ('ok', []),
            '把雞的屍體放下了': ('ok', []),
            '吃了一塊發臭的生山羌肉，又酸又臭': ('ok', ['ate']),
            '樹倒了，東西散落在地上': ('ok', ['chopped']),
            '把竹牆安好了': ('ok', ['built']),
            '走了一段，看到了一隻雞，停下來了': ('progress', []),
            '睡飽了，醒來，現在是深夜': ('ok', []),
            # 舊規則跟著程式的字改過（作物名插在中間、容器不只水囊、貨箱之外的收納）
            '田裡的甘藷還沒熟，收不得': ('other_fail', []),
            '竹筒裝滿了': ('ok', ['filled']),
            '2 個竹筒都空了': ('ok', []),
            '從竹架上拿了肉乾 2 個': ('ok', []),
            '從貨箱拿出來了': ('ok', []),
            '竹籃裡沒有那樣東西了': ('not_found', []),
            '把竹牆拆了下來，得回竹竿×3': ('ok', []),
            '把曬好的肉乾收了下來，得回肉乾×4': ('ok', []),
            '石灰堆沒點著：鑽了好一陣，木頭冒了煙，沒有鑽出火': ('other_fail', []),
            '走不到銅礦露頭旁邊，沒有挖': ('blocked', []),
            '往溪邊是深水，沒有往前走': ('blocked', []),
            # 新動作的回報
            '打起井水喝了，口不渴了': ('ok', ['drank']),
            '喝了鍋裡 0.5 公升燒開過的水，還是渴': ('ok', ['drank']),
            '喝了一筒羊奶': ('ok', ['ate']),
            '身上的枝柴不夠添一次（一次要 2 個）': ('other_fail', []),
            '柴堆的火生起來了': ('ok', ['fire']),
            '木頭堆進炭坑、點著了火，蓋上了土': ('ok', ['fire']),
            '扒開了炭坑，得到木炭×20': ('ok', []),
            '身邊沒有挖好的炭坑': ('not_found', []),
            '往下挖了一陣，還沒見到水': ('progress', []),
            '在木牌上刻了「往東是溪」': ('ok', []),
            '木牌已經被人刻了字': ('other_fail', []),
            '刀不在手上了，字沒刻成': ('other_fail', []),
            '擠了山羊的奶，裝滿了 2 個竹筒': ('ok', ['gathered']),
            '撕了林投的葉子，得到纖維 3 束': ('ok', ['gathered']),
            '用繩子繫住了山羊，牽在手上': ('ok', []),
            '把黃牛套上了牛車，牽在手上': ('ok', []),
            '把黃牛從車上卸下來了，牛車停在這裡': ('ok', []),
            '黃牛還牽在手上': ('ok', []),
            '這段上坡太陡，車上載著東西，牛拉不上去': ('blocked', []),
            '山羊在東不遠處，可是牠不是養著的牲口，沒牽': ('wrong_thing', []),
            '椰子樹在東不遠處，上面現在沒有採得到的東西': ('not_found', []),
            '把山羌的屍體解體完了，還沒取下東西': ('ok', []),
            '挖了褐鐵礦露頭，得到鐵礦石 1': ('ok', []),
            '身上的鎬敲不動它': ('other_fail', []),
            '窯還燙著，東西放不進去': ('other_fail', []),
            '把陶鍋坯×2放進窯裡了': ('ok', []),
            '跟林阿秀同房了': ('ok', []),
            '林阿秀睡著了，沒有表示': ('other_fail', []),
            '有人向我表示想同房': ('interrupted', []),
            '把阿明抱了起來': ('ok', []),
            '林阿秀走開了，孩子還在自己身上': ('other_fail', []),
            '被野狗撲上來抓咬，腿受了傷、在流血': ('interrupted', []),
            '走了好長一段路，還是沒走到貨箱': ('blocked', []),
            '林阿水已經死了': ('unheard', []),
            '林阿水已經死了，沒動手': ('other_fail', []),
            # 跟在失敗句後面講「它在哪」的那一句
            '竹竿在西遠處': ('other_fail', []),
            '米在貨箱裡': ('other_fail', []),
            # 穿上、脫下（put_on／take_off；木盾是舉起、收起）
            '穿上了皮甲': ('ok', []),
            '戴上了鐵盔': ('ok', []),
            '舉起了木盾': ('ok', []),
            '脫下了皮甲': ('ok', []),
            '收起了木盾': ('ok', []),
            '沒寫要穿戴哪一件，沒穿上': ('no_number', []),
            '沒寫要脫下哪一件，沒脫下': ('no_number', []),
            '水囊不是穿戴在身上的東西，沒穿上': ('other_fail', []),
            '竹竿就在旁邊的地上，可是它不是穿戴在身上的東西，沒穿上': ('wrong_thing', []),
            '已經穿著皮甲了': ('other_fail', []),
            '身上已經戴著皮帽，鐵盔沒戴上': ('other_fail', []),
            '木盾帶在身上，沒有舉著': ('other_fail', []),
            '皮甲已經不在身上了，沒脫下': ('other_fail', []),
            '皮甲穿著，沒有脫下，沒放下': ('other_fail', []),
            '皮帽戴著，沒有脫下，沒放進去': ('other_fail', []),
            '木盾舉著，沒有收起，東西沒給出去': ('other_fail', []),
            # 射、擲（弓、弩、鏢槍）：放出去了就算做了，中不中都一樣；打死才算獵到
            '用竹弓射了山羌 3 箭，射中身上、腿，牠倒下了，屍體留在原地': ('ok', ['hunted']),
            '用竹弓射了山羌 2 箭，都沒射中，牠還站著': ('ok', []),
            '用弩射了陳石 1 箭，沒射中，他還站著': ('ok', []),
            '用鏢槍擲了陳石 1 支，擲中手臂，他還站著': ('ok', []),
            '用鏢槍擲了山豬 2 支，都沒擲中，牠還站著': ('ok', []),
            # 放過幾發之後才停手的三種收尾同一類（跟「打了幾下，手上沒有刀了，停手了」一樣算做了）
            '用竹弓射了山羌 2 箭，射中腿，山羌離得太遠，射不到了，停手了': ('ok', []),
            '用竹弓射了山羌 2 箭，都沒射中，看不到山羌了，停手了': ('ok', []),
            '用竹弓射了山羌 2 箭，射中腿，身上沒有竹箭了，停手了': ('ok', []),
            # 一發都還沒放就停手、或根本沒放
            '山羌離得太遠，射不到了，停手了': ('other_fail', []),
            '看不到山羌了，停手了': ('other_fail', []),
            '身上沒有竹箭了，停手了': ('other_fail', []),
            '山羌離得太遠，射不到，沒放箭': ('other_fail', []),
            '陳石離得太遠，擲不到，沒擲': ('other_fail', []),
            '舉著木盾，空不出兩手，沒放箭': ('other_fail', []),
            '身上沒有箭，沒放箭': ('other_fail', []),
            '看不到陳石，沒放箭': ('other_fail', []),
            # 射出去的箭後來怎樣是接在後面的另一句：不能被「它在哪」那一條當成失敗
            '射出去的竹箭折了 1 支、有 2 支落在牠那邊的地上': ('ok', []),
            '射出去的骨鏃箭折了 2 支': ('ok', []),
            '擲出去的鏢槍有 1 支落在他那邊的地上': ('ok', []),
            # 被射、看到別人射
            '被陳石用竹弓射中腿': ('interrupted', []),
            '被看不到的人射中腳': ('interrupted', []),
            '火繩沒點著，停手了': ('other_fail', []),
            '淋著雨，火繩點不著，停手了': ('other_fail', []),
            '乙某離得太遠，放不到，沒放': ('other_fail', []),
            '乙某離得太遠，放不到了，停手了': ('other_fail', []),
            '看到甲某用火繩槍放乙某': ('interrupted', []),
            '看到甲某用火繩槍放水牛': ('interrupted', []),
            '看到甲某用石英鳥槍放乙某': ('interrupted', []),
            '看到甲某用石英鳥槍放水牛': ('interrupted', []),
            '被甲某用火藥炸中腿': ('interrupted', []),
            '被看不到的人炸中腿': ('interrupted', []),
            '身上沒有彈丸了，停手了': ('other_fail', []),
            '看到甲某點了爆竹': ('interrupted', []),
            '看到甲某點了火藥包': (None, []),
            '被一個陌生人用鏢槍擲中身上': ('interrupted', []),
            '陳石用竹弓朝我射了一箭，沒射中': ('interrupted', []),
            '一個陌生人用鏢槍朝我擲了一支，沒擲中': ('interrupted', []),
            '看到陳石用竹弓射林阿水': ('interrupted', []),
            '看到一個陌生人用鏢槍擲陳石': ('interrupted', []),
            # 弓、劍、護甲用壞了
            '竹弓的弓身裂了，不能用了': ('interrupted', []),
            '皮甲被打得裂開了，不能用了': ('interrupted', []),
            '木盾被打得裂成兩半，不能用了': ('interrupted', []),
            '鎖子甲的鐵環斷了一大片，不能用了，剩下廢鐵×144': ('interrupted', []),
            # 吃不再替他喝水、燒炭先看坑、牽牲口指名、就在旁邊不用走
            '身上沒有能直接吃的東西': ('other_fail', []),
            '身邊的炭坑已經蓋上土在悶燒了': ('other_fail', []),
            '這裡做不了——身邊要有海水': ('other_fail', []),
            '附近沒看到養著的牲口': ('not_found', []),
            '手上已經牽著水牛了': ('other_fail', []),
            '已經在貨箱了': ('already_there', []),
            '那樣東西就在旁邊': ('already_there', []),
            '一句從沒見過的結果': (None, []),
        }
        for text, want in cases.items():
            self.assertEqual(P.classify_clause(text, R), want, text)


class Judge(unittest.TestCase):
    def people(self, calls):
        return P.build_people(calls, 0, 1e12)

    def test_outcome_is_next_snapshot(self):
        ds = self.people([call(10, '甲', 'walk', just='船靠了岸'), call(20, '甲', 'walk', just='被樹木草叢擋著'),
                          call(30, '甲', 'observe', just='到了')])[('south', '甲')]
        self.assertEqual([d['outcome'] for d in ds], ['被樹木草叢擋著', '到了', None])
        P.judge(ds, R)
        self.assertEqual([d['wasted'] for d in ds], [True, False, False])

    def test_same_name_other_ship_is_another_person(self):
        pp = self.people([call(10, '陳阿福', 'walk', ship='east'), call(11, '陳阿福', 'walk', ship='west')])
        self.assertEqual(set(pp), {('east', '陳阿福'), ('west', '陳阿福')})

    def test_repeat_needs_three_failed_in_a_row(self):
        n = R['thresholds']['repeat_min_count']
        fail = [call(10 * i, '甲', 'walk', target='貨箱', just='被樹木草叢擋著') for i in range(n + 2)]
        ds = self.people(fail)[('south', '甲')]
        P.judge(ds, R)
        self.assertEqual(sum('repeat' in d['cats'] for d in ds), 2)  # 第 n、n+1 個（最後一個沒結果、不算）
        self.assertNotIn('repeat', ds[n - 2]['cats'])

    def test_repeat_key_has_at_and_text_has_names(self):
        g = {'target': '[301] 流水'}
        same = [call(10 * i, '甲', 'drink', target='[301]', just='[301] 流水在北 14 公尺外 (1, 2, 3)，伸手搆不到，沒喝',
                     gloss=g) for i in range(5)]
        ds = self.people(same)[('south', '甲')]
        P.judge(ds, R)
        self.assertEqual(sum('repeat' in d['cats'] for d in ds), 2)
        self.assertTrue(all('out_of_reach' in d['cats'] for d in ds[:-1]))
        self.assertEqual(ds[-2]['repeat_text'], 'drink → [301] 流水')
        # 同樣的動作、同一個座標目的地，at 不同＝不同的事，不算重複
        moving = [call(10 * i, '甲', 'place', target='[5]', at='(%d, 5, 0)' % i, just='[5] 竹牆片在西 9 公尺外 (0, 0, 0)，伸手搆不到，沒擺')
                  for i in range(6)]
        ds = self.people(moving)[('south', '甲')]
        P.judge(ds, R)
        self.assertFalse(any('repeat' in d['cats'] for d in ds))

    def test_old_records_without_new_fields(self):
        # D70 之前的紀錄沒有 with／at／count／gloss：照樣出得了決定、報告
        ds = self.people([call(10 * i, '甲', 'walk', target='貨箱', just='被樹木草叢擋著') for i in range(5)])[('south', '甲')]
        self.assertEqual((ds[0]['with'], ds[0]['at'], ds[0]['count'], ds[0]['gloss']), ('', '', '', {}))
        P.judge(ds, R)
        self.assertEqual(ds[-2]['repeat_text'], 'walk → 貨箱')

    def test_intent_text(self):
        d = {'action': 'craft', 'target': '做#18', 'to': '', 'with': '[5] [6]', 'at': '(1, 5, 2)', 'count': '2',
             'gloss': {'target': '做#18 搓繩', 'with': '[5] 斧頭 [6] 繩子'}}
        self.assertEqual(P.intent_text(d), 'craft → 做#18 搓繩｜用 [5] 斧頭 [6] 繩子｜在 (1, 5, 2)｜數量 2')
        self.assertEqual(P.intent_text({'action': 'observe'}), 'observe')

    def test_repeat_successful_travel_is_not_repeat(self):
        ds = self.people([call(10 * i, '甲', 'walk', target='東邊', just='到了') for i in range(6)])[('south', '甲')]
        P.judge(ds, R)
        self.assertFalse(any('repeat' in d['cats'] for d in ds))

    def test_repeat_observe_counts_even_if_ok(self):
        ds = self.people([call(10 * i, '甲', 'observe', just='四周看了一圈') for i in range(5)])[('south', '甲')]
        P.judge(ds, R)
        self.assertEqual(sum('repeat' in d['cats'] for d in ds), 2)

    def test_repeat_exempt_speak(self):
        ds = self.people([call(10 * i, '甲', 'speak', to='乙', just='話說完了；附近沒有人聽到')
                          for i in range(5)])[('south', '甲')]
        P.judge(ds, R)
        self.assertFalse(any('repeat' in d['cats'] for d in ds))
        self.assertTrue(all('unheard' in d['cats'] for d in ds[:-1]))

    def test_sleep_when_severely_thirsty(self):
        ds = self.people([call(10, '甲', 'sleep', body=['渴得頭昏']), call(20, '甲', 'sleep', body=['有點渴']),
                          call(30, '甲', 'walk')])[('south', '甲')]
        P.judge(ds, R)
        self.assertEqual(['sleep_severe' in d['cats'] for d in ds], [True, False, False])

    def test_side_unheard_is_not_wasted(self):
        ds = self.people([call(10, '甲', 'observe'), call(20, '甲', 'walk', just='四周看了一圈；剛才那句話附近沒有人聽到')])[
            ('south', '甲')]
        unknown = P.judge(ds, R)
        self.assertEqual(unknown, [])
        self.assertIn('side_unheard', ds[0]['cats'])
        self.assertFalse(ds[0]['wasted'])

    def test_unknown_clause_is_reported(self):
        ds = self.people([call(10, '甲', 'walk'), call(20, '甲', 'walk', just='到了；天上掉下一塊石頭')])[('south', '甲')]
        self.assertEqual(P.judge(ds, R), ['天上掉下一塊石頭'])


class TimeSplit(unittest.TestCase):
    def test_wait_then_action(self):
        # 0–5 等模型、5–15 走路、15–20 等、20–30 observe（站著）
        ds = P.build_people([call(5, '甲', 'walk', dur=5), call(20, '甲', 'observe', dur=5)], 0, 1e9)[('south', '甲')]
        s = P.time_split(ds, 0, 30, [], R)
        self.assertEqual((s['wait'], s['walk'], s['stand'], s['work'], s['sleep']), (10, 10, 10, 0, 0))

    def test_excluded_is_cut_out(self):
        ds = P.build_people([call(5, '甲', 'chop_tree', dur=5)], 0, 1e9)[('south', '甲')]
        s = P.time_split(ds, 0, 30, [(10, 14, '遊戲伺服器重啟')], R)
        self.assertEqual((s['wait'], s['work'], s['excluded']), (5, 21, 4))

    def test_before_first_call_is_standing(self):
        ds = P.build_people([call(15, '甲', 'sleep', dur=5)], 0, 1e9)[('south', '甲')]
        s = P.time_split(ds, 0, 20, [], R)
        self.assertEqual((s['stand'], s['wait'], s['sleep']), (10, 5, 5))


class LogFacts(unittest.TestCase):
    def facts(self, lines, t_from=0, t_to=1e12):
        return P.log_facts(P.parse_log(lines), R, t_from, t_to)

    def test_landing_death_restart(self):
        base = 1798772900
        lines = [
            'banner line without time\n',
            logline(base - 100, 'Server for gameid="island_1700" listening on 0.0.0.0:30000.'),
            logline(base, '[island_opening] 開局第一步：生成全島'),
            logline(base + 30, '[island_opening] 南船 上岸：3 人、船貨 2161 公斤／31.02 兩'),
            logline(base + 500, 'Server: Shutting down'),
            logline(base + 501, 'Server for gameid="island_1700" listening on 0.0.0.0:30000.'),
            logline(base + 507, '[island_actors] 讀檔：12 人放回原地'),
            logline(base + 900, '[actor:陳阿福] 死了（脫水）'),
            logline(base + 950, '[island_speed] 暫停：連不上大腦服務'),
            logline(base + 990, '[island_speed] 繼續'),
        ]
        f = self.facts(lines)
        self.assertEqual(f['openings'], [base])
        self.assertEqual(f['landings'], {'south': base + 30})
        self.assertEqual(f['deaths'], [{'t': base + 900, 'name': '陳阿福', 'cause': '脫水'}])
        self.assertEqual([tuple(x) for x in f['excluded']],
                         [(base + 500, base + 507, '遊戲伺服器重啟'), (base + 950, base + 990, '世界暫停')])

    def test_first_boot_is_not_a_restart(self):
        f = self.facts([logline(100, '[island_core] 載入'), logline(101, 'Server for gameid="x" listening'),
                        logline(5000, '[island_actors] 讀檔：3 人放回原地')])
        self.assertEqual(f['excluded'], [])

    def test_default_start(self):
        self.assertEqual(P.default_start([], [100, 900], R, 1000), 900)
        self.assertEqual(P.default_start([], [100, 900], R, 500), 100)
        preps = [call(10, 'a', 'x', kind='prepare', dur=2), call(5000, 'a', 'x', kind='prepare', dur=2),
                 call(5010, 'b', 'x', kind='prepare', dur=3)]
        self.assertEqual(P.default_start(preps, [], R, 9999), 4998)


class Deaths(unittest.TestCase):
    def test_same_name_goes_to_the_one_who_stopped(self):
        pp = P.build_people([call(100, '陳阿福', 'walk', ship='east'), call(200, '陳阿福', 'walk', ship='east'),
                             call(100, '陳阿福', 'walk', ship='west'), call(900, '陳阿福', 'walk', ship='west')],
                            0, 1e9)
        got = P.match_deaths([{'t': 210, 'name': '陳阿福', 'cause': '脫水'}], pp, R)
        self.assertEqual(list(got), [('east', '陳阿福')])
        self.assertFalse(got[('east', '陳阿福')]['guessed'])

    def test_reply_after_death_or_during_restart_is_lost(self):
        pp = P.build_people([call(100, '甲', 'walk'), call(300, '甲', 'walk', dur=3), call(50, '乙', 'walk'),
                             call(505, '乙', 'walk')], 0, 1e9)
        deaths = {('south', '甲'): {'t': 299, 'name': '甲', 'cause': '脫水'}}
        self.assertEqual(P.mark_lost(pp, deaths, [(500, 507, '遊戲伺服器重啟')]), 2)
        self.assertTrue(pp[('south', '甲')][1]['lost'])
        self.assertTrue(pp[('south', '乙')][1]['lost'])


class EndToEnd(unittest.TestCase):
    def test_report_and_compare(self):
        base = 1798772900
        calls = [call(base - 10, 'south', 'x', kind='prepare', cost=0.02),
                 call(base + 40, '甲', 'walk', target='流水', just='船靠了岸', body=['不渴']),
                 call(base + 60, '甲', 'fill_waterskin', just='到了', body=['有點渴']),
                 call(base + 80, '甲', 'drink', just='水囊裝滿了', body=['很渴']),
                 call(base + 100, '甲', 'sleep', just='喝光了水囊裡的水，口不渴了；水囊空了', body=['不渴'])]
        log = [logline(base - 20, '[island_opening] 開局第一步：生成全島'),
               logline(base + 30, '[island_opening] 南船 上岸：3 人、船貨 1 公斤／1 兩')]
        with tempfile.TemporaryDirectory() as d:
            cp, lp, out = os.path.join(d, 'calls.jsonl'), os.path.join(d, 'l.log'), os.path.join(d, 'a.md')
            P.write_text(cp, '\n'.join(json.dumps(c, ensure_ascii=False) for c in calls))
            P.write_text(lp, ''.join(log))
            P.main(['--calls', cp, '--log', lp, '--out', out, '--tz', '+0800', '--now', str(base + 200)])
            data = json.loads(P.read_text(out[:-3] + '.json'))
            s = data['summary']
            self.assertEqual((s['開局人數'], s['迄時活著'], s['決定總數']), (1, 1, 4))
            self.assertEqual(s['喝到水（人／次）'], '1／1')
            self.assertEqual(s['裝了水囊（人／次）'], '1／1')
            self.assertEqual(s['總花費（美元）'], 0.06)
            md = P.read_text(out)
            self.assertIn('## 總表', md)
            self.assertIn('（沒有：每一句都有歸類）', md)
            p = data['persons'][0]
            self.assertEqual(p['thirst']['有點渴'], base + 58)
            out2 = os.path.join(d, 'b.md')
            P.main(['--calls', cp, '--log', lp, '--out', out2, '--compare', out[:-3] + '.json', '--tz', '+0800',
                    '--now', str(base + 200)])
            self.assertIn('| 指標 | 這一局 | 對照局 | 差 |', P.read_text(out2))


if __name__ == '__main__':
    unittest.main(verbosity=1)
