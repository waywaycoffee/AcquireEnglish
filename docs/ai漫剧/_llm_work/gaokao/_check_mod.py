import json
d = json.load(open('task_gaokao.json'))
MODW = set('''pizza picnic shower makeup pool pale mason camera mobile phone coffee email internet computer tv
school hospital police company bank taxi bus train plane airport hotel restaurant movie film football
basketball gym credit passport interview boss manager client advert website software keyboard mouse
print battery charger delivery hamburger sandwich chocolate cake juice beer cigarette insurance tax
stock rent apartment dormitory elevator sunglasses jeans suit tie uniform salary wage contract
meeting office fridge aircon tv television fridge wallet umbrella'''.split())
for g in ['修仙', '穿越']:
    ws = d[g]['words']
    hit = sorted({w['word'] + ' ' + w['gloss'] for w in ws if w['word'] in MODW})
    print(g, len(ws), '现代词', len(hit))
    print(hit)
