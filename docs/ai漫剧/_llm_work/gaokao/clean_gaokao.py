# -*- coding: utf-8 -*-
"""高考核心词表清洗：屈折归并 / 人名地名剔除 / 语气词剔除 / 释义精简 / 题材归属"""
import json, re, csv, collections, math, os
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))))
SRC = os.path.join(ROOT, 'services/api/data/syllabus/gaokao_core.json')
OUT = os.path.dirname(os.path.abspath(__file__))
raw = json.load(open(SRC))['words']
W = {x['word']: x for x in raw}

INTERJ = {'ooh','aah','boo','ya','wow','hmm','aha','ouch','eh','ah','oh','ha','hey','yeah','yep','nope','huh','um','uh','shh','gosh','gee','la','ta','mm'}
NAME = re.compile(r'男子名|女子名|姓氏|人名|地名')

IRREG = {'forgotten':'forget','stolen':'steal','chosen':'choose','drew':'draw','torn':'tear','sworn':'swear','proven':'prove','hidden':'hide','understood':'understand','born':'bear','broke':'break','drunk':'drink','begun':'begin','began':'begin','bought':'buy','brought':'bring','caught':'catch','taught':'teach','fought':'fight','thought':'think','sought':'seek','sold':'sell','told':'tell','held':'hold','kept':'keep','left':'leave','meant':'mean','met':'meet','paid':'pay','sent':'send','spent':'spend','stood':'stand','wore':'wear','worn':'wear','wrote':'write','written':'write','spoke':'speak','spoken':'speak','rose':'rise','risen':'rise','fell':'fall','fallen':'fall','flew':'fly','flown':'fly','grew':'grow','grown':'grow','knew':'know','known':'know','threw':'throw','thrown':'throw','drove':'drive','driven':'drive','rode':'ride','ridden':'ride','ate':'eat','eaten':'eat','gave':'give','given':'give','took':'take','taken':'take','saw':'see','seen':'see','came':'come','ran':'run','sat':'sit','slept':'sleep','swam':'swim','swum':'swim','sang':'sing','sung':'sing','drank':'drink','dug':'dig','hung':'hang','stuck':'stick','struck':'strike','led':'lead','fed':'feed','fled':'flee','bled':'bleed','bred':'breed','built':'build','lent':'lend','bent':'bend','dealt':'deal','felt':'feel','swept':'sweep','wept':'weep','crept':'creep','leapt':'leap','shone':'shine','chose':'choose','froze':'freeze','frozen':'freeze','woke':'wake','woken':'wake','hid':'hide','bit':'bite','bitten':'bite','blew':'blow'}

def stem_of(v):
    if v in IRREG and IRREG[v] in W: return IRREG[v]
    for suf in ('ed','ing','s'):
        if v.endswith(suf):
            b = v[:-len(suf)]
            if b in W: return b
            if b + 'e' in W: return b + 'e'
    return None

def clean_gloss(g):
    g = re.sub(r'\[[^\]]*\]', '', g)
    g = re.sub(r'（[^）]*）', '', g)
    g = re.sub(r'\([^)]*\)', '', g)
    g = re.split(r'\bvt\.|\bvi\.|\bv\.|\ba\.|\bad\.|\badj\.|\bn\.|\badv\.|\bprep\.|\bconj\.|\bpron\.|\bnum\.|\binterj\.|\bart\.|\baux\.', g)[0]
    g = re.split(r'\s{2,}', g)[0]
    g = re.sub(r'的过去式和.*$', '', g)
    parts = [p.strip() for p in re.split(r'[,;，；、]', g) if p.strip()]
    return (parts[0] if parts else '')[:10]

GEN = {
 '修仙': r'山|林|草|树|石|风|雨|云|雾|谷|溪|河|鸟|兽|花|叶|霜|露|根|藤|荒|药|丹|剑|魂|井|木|坡|月|星|夜',
 '末世': r'海|船|舰|枪|弹|军|警|病|伤|血|尸|死|火|电|车|油|粮|铁|门|塔|逃|危|水|废',
 '穿越': r'古|朝|城|旅|途|路|渡|桥|驿|马|衣|布|铜|钱|官|府|书|卷|灯|轿',
 '都市': r'房|屋|街|楼|门|窗|店|账|工|班|话|机|单|票|路|车',
 '重生': r'年|日|时|岁|昨|今|明|记|忘|回|昔|旧|梦|醒|前|后',
 '豪门': r'婚|宴|礼|家|族|姓|血|财|产|权|继|承|仆|第',
 '校园逆袭': r'学|校|课|考|题|书|笔|纸|班|师|生|同|试|分|名',
 '职场商战': r'公|司|经|理|老|板|合|同|项|目|会|议|报|银|行|市|场|客|户|价|竞',
}
GEN = {k: re.compile(v) for k, v in GEN.items()}
TOPIC = {'nature':'修仙','health':'末世','tech':'末世','travel':'穿越','home':'都市',
         'emotion':'重生','opinion':'重生','social':'豪门','money':'豪门',
         'school':'校园逆袭','work':'职场商战','food':'穿越','time':'修仙','request':'校园逆袭','other':'都市'}

FORCE = {}
for d in ['monday','tuesday','wednesday','thursday','friday','saturday','sunday','noon','weekday','weekend','january','february','march','april','june','july','august','september','october','november','december']:
    FORCE[d] = '都市'
for d in ['atlantic','bay','coast','ocean','sea','shore','marine','admiral','ship','boat','fleet','port','dock','sail','anchor','beach','turtle','whale','wave','tide','island']:
    FORCE[d] = '末世'
DROP = {'franklin','cole','nelson','kyle','helen','carter','clarence','weber','frank','jackson','miller','brown','smith','davis','wilson','alex','sam','charlie','da','fbi','johnny','tom','bob','jim','pete','harry','jerry','benny','tony','ron','don','ray','gary','larry','terry','barry','sue','ann','anna','kate','katie','lisa','mary','nancy','sandy','cindy','judy','lucy','amy','emma','laura','sarah','jane','jessica','linda','susan','karen','betty','diana','julia','lily','holmes','watson','sherlock','james','john','peter','paul','mark','luke','adam','eve','noah','mozart','beethoven','einstein','newton','darwin','shakespeare','lincoln','washington','kennedy','clinton','obama','bush','nixon','reagan','carter','ford','truman','hoover','grant','lee','king','queen','homer','jesse','bobby','danny','eddie','fred','ted','max','mike','nick','pat','ricky','ronnie','tommy','willie','alice','barbara','carol','helen','irene','janet','joan','kelly','martha','rose','ruth'}
rows, st = [], collections.Counter()
for x in raw:
    w, g = x['word'], (x['gloss'] or '').strip()
    if w in DROP: st['剔·人名'] += 1; continue
    if w in INTERJ: st['剔·语气词'] += 1; continue
    if not g or g == '?': st['剔·无释义'] += 1; continue
    if NAME.search(g[:20]) and not re.match(r'^[a-zA-Z]', g): st['剔·人名地名'] += 1; continue
    if re.search(r'的过去|的分词|过去式|过去分词', g): st['剔·残留屈折'] += 1; continue
    if stem_of(w): st['并·屈折归原形'] += 1; continue
    cg = clean_gloss(g)
    FIX = {'sooner':'更早','outta':'离开','organ':'器官','entry':'进入','fan':'扇子','during':'在…期间','survive':'生存','fellow':'同伴','male':'男性的','eric':'','da':'','fed':'喂养'}
    if w in FIX: cg = FIX[w]
    if not cg: st['剔·释义修正剔除'] += 1; continue
    if not cg: st['剔·清洗后空'] += 1; continue
    sc = {k: len(v.findall(w + ' ' + cg)) for k, v in GEN.items()}
    best = FORCE.get(w) or (max(sc, key=lambda k: (sc[k], k == '都市')) if max(sc.values()) else TOPIC.get(x.get('topic'), '都市'))
    rows.append({'word': w, 'gloss': cg, 'topic': x.get('topic') or 'other', 'genre': best, 'score': max(sc.values())})

N = len(rows); BOOKS = 8; PER = math.ceil(N / BOOKS)
cnt = collections.Counter(r['genre'] for r in rows)
need = {g: PER - cnt[g] for g in GEN}
# 超额题材：把打分最低的词让给缺额题材
for g in list(GEN):
    while need.get(g, 0) < 0:
        dest = [k for k in GEN if need.get(k, 0) > 0]
        if not dest: break
        cand = sorted([r for r in rows if r['genre'] == g], key=lambda r: (r['score'], r['word']))
        if not cand: break
        dest.sort(key=lambda k: (need[k], k)); d = dest[-1]
        cand[0]['genre'] = d; need[g] += 1; need[d] -= 1

cnt = collections.Counter(r['genre'] for r in rows)
with open(os.path.join(OUT, 'gaokao_clean.csv'), 'w', newline='', encoding='utf-8') as f:
    wr = csv.DictWriter(f, fieldnames=['word','gloss','topic','genre']); wr.writeheader()
    wr.writerows([{k: r[k] for k in ['word','gloss','topic','genre']} for r in rows])
print('处理', dict(st)); print('净词', N, '每本', PER); print('分布', dict(cnt))
