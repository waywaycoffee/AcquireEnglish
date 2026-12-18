"""Cambridge samples, processed on ECS. Each part has its own answer range and pages."""
import hashlib
import itertools
import json
from pathlib import Path
import subprocess
import sys

SOURCE = {
    'ket2':'08a30af425eb99d2 2288dfeb4842a0ad 029fe2257aed4e46 b32b1a6a93737b85',
    'ket3':'7b3386602da028f1 e4db0e8d3e3a45d4 f1fc4e3ec980b38e',
    'ket4':'5f421af3e0065737 25da8ca72550dd52 008c74c3125ba913',
    'ket5':'e1a5481099ab67fd 947873048e90e0e4 6316eac50cc957a1',
    'ket6':'42911d1006b07eb6 e6e81f06214baa01 5633d36c9ee1d4a7',
    'pet2':'a0650dd14e7c2c7a d09d68da6fc9ba99 ed337067fa119f87 cd7e250ba1f77128',
    'pet3':'1f2a0e8c9355afe9 14bf985a7a7b0d50',
    'pet4':'3d5ad726ff349a07 91c95964fc270a97',
    'pet5':'fb5da73a613df34e 1d5c837e58107ee0',
    'pet6':'517ad6eb50409f7d 12e269c29af1d71f',
    'fce2':'290afe6afd6b1827 bb8e37b605063f7a 26d3ec05815e451e',
    'fce3':'370d656bc0d6664e 32dca88839af46bc b0e41bc99a8077e4',
    'fce4':'17d159c0fc048388 961c274ba01b5b3e 3ba5ab67a05e0509',
    'ket': 'ea9a760874c18f9c 65ff08acd3aaa234 e793ea01e1d497a2 ef809eded91d7c39',
    'pet': 'cc6b517e373844bd ab2bf78e7fc58736 8f66b47313ee67a8 e99f03d9685e33ec',
    'fce': '8401cf39259bf14b e015428a41912b59 d3087f3534d344b9',
    'pet7': '05d704ad5c84e2a9 a2dc3d30c327b6cf',
}


def variants(*groups):
    return '/'.join(' '.join(v for v in combo if v)
                    for combo in itertools.product(*(g.split('/') for g in groups)))


def parts(level):
    if level == 'ket':
        return [
            [('23', 3, 'BCBABC'), ('45', 3, 'CBABCCA'), ('67', 3, 'BACBA'),
             ('8', 3, 'BBABCC'), ('9', 0, 'a/this in/during of go play/watch when/after'.split()),
             ('10', -1, ['Invite Toni to go swimming on Saturday. Include location and transport. 25+ words.']),
             ('11', -1, ['Write a coherent story of 35+ words based on three pictures. Check language and sequence only.'])],
            [('23', 3, 'ACCAA'), ('4', 0, 'August 19 drive 65 photograph'.split()),
             ('5', 3, 'BACBB'), ('6', 3, 'ABCBA'), ('7', 8, 'FCADH')],
            [('', -2, ['Tell me about your friends. What do you do together after school?']),
             ('5', -2, ['Which places in the pictures would you like to eat at? Explain and invite your partner to choose.'])]]
    if level == 'pet':
        return [
            [('23', 3, 'ACCBA'), ('45', 8, 'FGBCH'), ('67', 4, 'CCDAB'),
             ('89', 8, 'GEFBD'), ('10', 4, 'CABACD'), ('11', 0, 'every/each if to so of your'.split())],
            [('2', -1, ['Reply to Sandy about the visit, evening plans and climbing. Include a question. About 100 words.']),
             ('3', -1, ['Choose one: film article or island story starting with the given sentence. About 100 words.'])],
            [('23', 3, 'BBACBBC'), ('45', 3, 'ABCAAA'),
             ('6', 0, [variants('/a/an/the','/fantastic','waterfall/waterfalls/waterfal'),
                       variants('/a/an/the','shark/sharks'), variants('/a/an/the/her','horse'),
                       variants('/a/an/the','musical','/show/play'), 'sugar/suger',variants('/some','ring/rings')]),
             ('7', 3, 'CAB AAC'.replace(' ',''))],
            [('', -2, ['Where do you study best, and why?']),
             ('scene', -2, ['Describe this scene for one minute. Where are the people and what are they doing?']),
             ('', -2, ['A friend needs to relax after work. Discuss cycling, cooking and listening to music. Agree on a choice.']),
             ('', -2, ['How can schools help teenagers balance study and free time?'])]]
    return [
        [('23', 4, 'ABADADCA'), ('4', 0, 'which/that up or like so are fact what'.split()),
         ('5', 0, 'concentration success effectively solutions patience carefully punishment disadvantage'.split()),
         ('67', 0, [variants("have not/haven't",'seen','Dan/him/her','for/in'),
                    variants('even though it','is/was/had been')+'/'+variants('even','after/when','it','started/had started'),
                    variants('accused','Paul/him/her','of','taking/having taken/eating/having eaten'),
                    "didn't turn up/did not turn up",variants("wouldn't/would not",'have','gone/been'),'to pay in advance']),
         ('89', 4, 'CDBBAC'), ([10,11], 7, 'CGEDAF'), ([12,13], 4, 'BADACDCABC')],
        [('2', -1, ['Essay: is home schooling good or bad? Discuss parent as teacher, making friends and a third idea. 140–190 words.']),
         ('3', -1, ['Choose one: letter about a special place, clothes shop review, suitcase story with an address and surprise, or Macbeth character essay. 140–190 words.'])],
        [('23', 3, 'BACBCCBA'), ('4', 0, ['funny','feet','holes','cow/a cow',
              variants('hunger/being hungry','/rather than loneliness/not loneliness'),'stars/the stars',
              variants('/the','/dark','gardens','/with cats/with lurking cats'),
              'umbrella/upturned umbrella','museum/local museum',variants('/puffin','mouse mat/mouse-mat/mousemat')]),
         ('5', 8, 'ECHFA'), ('67', 3, 'CACACBB')],
        [('', -2, ['Which skill would you like to master, and what makes it challenging?']),
         ('3', -2, ['Compare the photographs. Why might winning be difficult for these people?']),
         ('6', -2, ['Discuss the benefits of these classes. Which two would best prepare students for work?']),
         ('', -2, ['Should all students have to take an after-school class? Give examples and consider another viewpoint.'])]]


def pages(spec):
    if isinstance(spec, list):
        return spec
    if spec == 'scene':
        return ['scene']
    return [int(spec)] if spec in ('10','11') else [int(n) for n in spec]


def sha(data):
    return hashlib.sha256(data).hexdigest()

def extra_keys(code):
    v = variants
    if code == 'ket2':
        return ['BCAABB','BCBACAC','BCACB','CBACBB','your/the is lot on they to'.split()], [
            'CACAA','fairford friday 7.30/7:30/07:30 train boots'.split(),'BACBA','BCBAB','EFGAB']
    if code == 'pet2':
        return ['CABAC','DAEHC','BADCB','DHACF','ACBADB','most if/when from what or was'.split()], [
            'ABCCCAC','BAC CBC'.replace(' ',''),'radio paper/papers/newspaper/newspapers jacket/jackets people business/busines/bussines/bussiness producer'.split(),'AACBCB']
    if code == 'fce2':
        return ['BCBDCADB','where so myself in which/that out/on/at from any'.split(),
                'producer illness/illnesses effective scientists addition pressure disadvantage spicy'.split(),
                ['a good idea to go',v('talented that','he/she'),v('if','he/she','knew','what/the'),
                 v('spent/took/was','a long time'),v('are/is','said to be')+'/'+v('it is said','are/is'),
                 'not call off/'+v('you/we',"did not/didn’t",'call off')],
                'CDCADC','DGFAEC','ADBDBACBCD'],[
                    'BBACCAAA',['name/great name','chest','northern','forests','winter/the winter',
                    v('/the/some','human/humans'),'berries','platform/a platform',v('/small/little','mice'),'diary/funny diary'],'GBAHF','CBCAAAB']
    if code == 'fce3':
        return ['DADCCADC','took rather off/out/sail in did came after on/for'.split(),
                'proved variety enjoyment safety unusual riders environmental suggestions'.split(),
                ['looking forward to hearing',v('see the point','in/of','buying')+'/'+v('see any point','/in','buying'),
                 v('was not','as/so','expensive'),v('wish','/that','I could come'),v('/completely','sold out of','/the'),
                 v("didn’t/did not",'mean to delete')],'CABDAA','EBGFDA','CDABECAEBD'],[
                   'CACBCBAC','internet history caravan party sunrise/sun-rise shoulders tracks plants airport January'.split(),'DHAGC','BBABCAC']
    if code == 'fce4':
        return ['CBADDBCA','have such as more the which it but'.split(),
                'collection impressive reliable truth argument helpful commercial unconventional'.split(),
                [v('took','/me','a long time/so long'),
                 v('may have/may have just/may just have','forgotten','/that')+'/'+v('may not have','remembered/recalled','/that'),
                 'disappointment of losing',v("did not/didn’t/would not/wouldn’t",'mind','starting/beginning/having/if she started/if she began/if she had'),
                 v('in spite of','catching/taking/having caught/having taken/having got/getting/getting on'),
                 v('was','no/little','point','using/in using/looking at')+'/'+v('would be','no/little','point using')+'/'+v("was not/wasn’t",'any point using')],
                'BCADCC','FCGEAD','DCACBADBAB'],[
                   'ABACBCAB',['law','complex','grapes','melting','snap/the snap','diary','bitterness','driving',
                              'cheese/cheese flavour/chocolate with cheese/chocolate flavoured with cheese','laboratory'],'CHDFA','CABCCAB']
    return school_keys(code)


def school_keys(code):
    if code.startswith('ket'):
        r,g,l,f={
            'ket3':('BACCBB ABACBCB ABCCB BACABB','the it/this there with/against ago/back if','ABACB BBACA BACCC HEGBC','kite|park|volleyball|3.75/three pounds seventy-five/three pounds seventy five|six thirty/18:30/6:30/6.30/18.30'),
            'ket4':('CABBBC CCABCAB BBBAC BBAABC','like/love with than the as what','AACCB BCACB CCBBB BGFHC','Sherby|tram|1.45/1:45/quarter to two|gloves|05568 129437/05568129437'),
            'ket5':('BCAABC BACAABC CBACC CAABCB','for you the are by if','BBAAC CAABB CCAAB HBADE','buildings|18th May/eighteenth of May/18 May|Fossley|photographer|skateboard'),
            'ket6':('ACCBAB BABCACB BCBBA CBACBC','to what/how a with can/will/could/would about','CBACA BCABC ACAAC GBCDH','bowls|dolphin|8.45/8:45/eight forty-five/eight forty five|notebook/notebooks/note-book/note-books/note book/note books|Stapely')
        }[code]
        a,b,c,d=l.split()
        return r.split()+[g.split()],[a,f.split('|'),b,c,d]
    bank = {
        'pet3': ('CBABA GCAFE CDADB CHFAE BDACCB','like be/become of who/that to far',
                 'CCACABB CAACAC BCBABC','Bridge House|7.80/£7.80/7.8|watch|blue|shoulder/shoulders|wesleigh'),
        'pet4': ('ABAAC FDGHB DBDAC EGBHD DBCCAB',"until/before/till/’til is can not take on",
                 'BBBCAAB ACBCAB BAACBA','8.30/8:30/08:30|water/some water|pen|chocolate|posters|waysbury'),
        'pet5': ('BCCAB GDHBF ACCDB CEHGB DCABBC','at than is of if/when sure',
                 'BCABCBA BBCBAA BABACA','12/12th|stone/stones|coins/gold coins|farm|quiz|haisworth'),
        'pet6': ('CACAC GHBDE CCADD DHAFB DACDBD','we of to the were part',
                 'AABBACA ABAABA CABBAC','8.15/8:15/08:15/quarter past eight|sea creatures/ocean creatures|drawing|lake|report|hawthorpe'),
    }
    r,g,l,f=bank[code]
    a,b,c=l.split()
    return r.split()+[g.split()],[a,b,f.split('|'),c]

NAMES={
 'ket':['标准版样卷','校园版样卷'], 'pet':['标准版样卷','校园版样卷'],
 'fce':['校园版样卷 1','标准版样卷 1','标准版样卷 2','校园版样卷 2']}
TOPICS={
 'ket':['swimming','shopping with Pat: time, meeting point, purchases','Jay: cinema invitation, film and reason',
        'Spencer: favourite mobile game, reason and frequency','Sam: invite to sports centre, time and activity','Morgan: favourite sport, why and where'],
 'pet':['visit','Mrs Lake: end of year party','Bailey: museum visit','Mr Allen: chess club','Mr Roberts: Healthy Living Day','Sam Taylor: writing competition'],
 'fce':['home schooling','essay, sample 1','essay, sample 2','can teenagers teach others?']}


def transcript_start(code, level):
    """First keys.pdf page treated as the listening transcript.

    Existing KET/PET sets keep their tuned page offsets; scanned pilot sets
    whose transcript starts earlier in the split keys file are listed here.
    """
    if code == "ket4":
        return 5
    if code == "pet7":
        return 2
    return 4 if level == "ket" else 8


def pet7_definition():
    """PET 校园版1 Test 1 (scanned set). Keys checked against the source
    answer key and Part 3 transcript; q19 spelling variants kept loose."""
    reading = [
        ('23', 3, 'CAABC'),
        ('45', 8, 'FBGAE'),
        ('67', 4, 'DBABC'),
        ('89', 8, 'EBHDG'),
        ('10', 4, 'BDABCC'),
        ('11', 0, ['where', 'If', 'in', 'not', 'was', 'of']),
    ]
    writing = [
        ('2', -1, ["Reply to Mrs Hallam's email about the school talent show using all the notes. About 100 words."]),
        ('3', -1, ['Choose one: write an article about sport and exercise, or the set story. About 100 words.']),
    ]
    listening = [
        ('23', 3, 'ACBBBCC'),
        ('45', 3, 'AABACC'),
        ('6', 0, ['Thursday', 'River', 'hall/school hall',
                  '11.30/11:30/half past eleven', '8.75', 'youthlit']),
        ('7', 3, 'CABABC'),
    ]
    speaking = [
        ([19,20], -2, ["Answer the examiner's personal questions, giving reasons and examples."]),
        ([21], -2, ['Describe your assigned photograph for about one minute.']),
        ([22], -2, ['Discuss what to take on a mountain walk and agree on the most useful item.']),
        ([22], -2, ['Answer follow-up questions about walking and outdoor activities.']),
    ]
    return 'pet', '校园版1 · Test 1', [reading, writing, listening, speaking]


def definition(code):
    if code == 'pet7':
        return pet7_definition()
    level=code[:3]
    number=int(code[3:] or 1)
    school=level!='fce' and number>=3
    papers=parts(level)
    if number>1:
        read,listen=extra_keys(code)
        for spec,answers in ((papers[0],read),(papers[-2],listen)):
            for i,keys in enumerate(answers):
                pg,mode,old=spec[i]
                if len(old)!=len(keys):
                    raise ValueError((code,i,keys))
                spec[i]=pg, max(mode, max(ord(k)-64 for k in keys)) if mode else 0, keys
        w=papers[0] if level=='ket' else papers[1]
        w[-2]=(w[-2][0],-1,[TOPICS[level][number-1]+'. '+{'ket':'Email, 25+ words.','pet':'Email, about 100 words.','fce':'Essay, 140–190 words.'}[level]])
        if level!='ket':
            w[-1]=(w[-1][0],-1,['Choose one task on the page. Assess organisation and language. '+('About 100 words.' if level=='pet' else '140–190 words.')])
        if level=='ket':
            papers[-1]=[('',-2,['What do you enjoy about '+['','your weekends','school','sports','music','travel'][number-1]+'? Give a reason and an example.']),
                         ('1' if school else '5',-2,['Talk about the pictures. Which would you choose? Ask for your partner’s view.'])]
        if level=='pet':
            topic=['','a school party','a souvenir','a gift for grandparents','an activity to do alone','a music competition prize'][number-1]
            papers[-1]=[('',-2,['Tell me about a time you helped someone.']),
                        ([19] if school else 'scene',-2,['Describe one picture for a minute. Explain who, where and what is happening.']),
                        ([20] if school else '',-2,['Discuss options with your partner and agree on '+topic+'.']),
                        ('',-2,['What makes a good choice of '+topic+'? Give examples.'])]
        if level=='fce':
            papers[-1]=[('',-2,['What do you like most about where you live?']),
                         ('3',-2,['Compare the two photographs and discuss the question above them.']),
                         ('5' if code=='fce3' else '6',-2,['Consider the options in the diagram together. Agree on two choices.']),
                         ('',-2,['How might different generations view this topic? Explain your reasoning.'])]
    name=NAMES[level][number-1] if not school else '校园版 3 · Test '+str(number-2)
    return level,name,papers


def _audio_seconds(path: Path) -> float:
    """Audio duration in seconds; ffprobe first, mutagen as offline fallback."""
    try:
        out = subprocess.check_output(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration",
             "-of", "csv=p=0", str(path)])
        return float(out.decode().strip())
    except (OSError, subprocess.SubprocessError, ValueError):
        from mutagen.mp3 import MP3
        return float(MP3(path).info.length)


def build(folder,code,save):
    import pymupdf as pdf
    level,name,papers=definition(code)
    school=level!='fce' and int(code[3:] or 1)>=3
    def source(role):
        return folder/f'{code}-{role}.pdf'
    def render(path,n):
        with pdf.open(path) as d:
            page=d[n-1]
            scale=1400/page.rect.width
            pix=page.get_pixmap(matrix=pdf.Matrix(scale,scale),alpha=False)
            return save(pix.tobytes('jpeg',jpg_quality=83),'jpg')
    check=['reading','listening','keys'] if level=='fce' or school else ['reading','listening','rk','lk']
    if code!=level:
        check=sorted(check)
    if school and level=='pet':
        check.remove('listening')
    for role,digest in zip(check, SOURCE[code].split(),strict=True):
        if not sha(source(role).read_bytes()).startswith(digest):
            raise ValueError(code+' unexpected file '+role)
    audio=sorted(folder.glob(code+'-*.mp3'))
    expected=11 if code=='fce' else 4 if code=='fce3' else len(papers[-2]) if school else 1
    if len(audio)!=expected:
        raise ValueError((code,len(audio),expected))
    result=[]
    roles=['reading','listening','speaking'] if level=='ket' else ['reading','writing','listening','speaking']
    times={'ket':[60,30,10],'pet':[45,45,30,12],'fce':[75,80,40,14]}[level]
    for role,spec,minutes in zip(roles,papers,times,strict=True):
        row=dict(minutes=minutes,audio=[],script=[],sections=[])
        if role=='listening':
            duration=0
            for path in audio:
                duration+=_audio_seconds(path)
                row['audio'].append(save(path.read_bytes(),'mp3'))
            if not 1100<duration<3400:
                raise ValueError((code,duration))
            row['minutes']=max(minutes,int(duration//60)+2)
            if school or source('script').exists():
                transcript=source('keys' if school else 'script')
                start=transcript_start(code, level) if school else 1
                with pdf.open(transcript) as doc:
                    row['script']=[render(transcript,n) for n in range(start,len(doc)+1)]
        for part_index,(pg,mode,keys) in enumerate(spec, 1):
            images=[]
            if code=='pet7' and role=='speaking' and part_index in (2,3):
                visual=source('visual')
                if sha(visual.read_bytes())!='e186da10dc3ad13286c6b33807a54a7631b2fba9c6b1a83c15f8f013d2349181':
                    raise ValueError('unexpected PET7 picture booklet')
                images.append(render(visual,part_index-1))
            for n in pages(pg):
                if n=='scene':
                    images.append(render(folder/'ket-speaking.pdf',5 if code=='pet' else 9))
                    continue
                path=source(role)
                if code=='fce4' and role!='speaking':
                    n-=1
                if school and level=='ket' and role!='speaking' and not (code=='ket5' and role=='reading'):
                    n-=1
                if school and level=='pet':
                    path=source('reading')
                    n+={'reading':-1,'writing':9,'listening':11,'speaking':0}[role]
                images.append(render(path,n))
            row['sections'].append(dict(pages=images,mode=mode,keys=list(keys)))
        result.append(row)
    return dict(id=code,name=name,papers=result)


def publish(folder):
    from app.services import oss_storage as storage
    if not storage.oss_configured():
        raise RuntimeError('missing OSS')
    prefix='exam/cambridge/papers/v1/'
    def save(data,ext):
        filename=sha(data)+'.'+ext
        path=prefix+filename
        if not storage.object_exists(path):
            storage.put_bytes(path,data)
        if storage.get_bytes(path)!=data:
            raise ValueError(path)
        return filename
    for level,count in [('fce',4),('ket',6),('pet',6)]:
        sets=[]
        for i in range(1,count+1):
            code=level+(str(i) if i>1 else '')
            sets.append(build(folder,code,save))
            print('verified',code,flush=True)
        body=json.dumps(dict(level=level,schema=1,sets=sets),ensure_ascii=False).encode()
        path=prefix+level+'.json'
        storage._bucket().put_object(storage.object_key_for_relative(path),body,
            headers={'Content-Type':'application/json','Cache-Control':'no-cache'})
        if storage.get_bytes(path)!=body:
            raise ValueError(path)
        print('published',level,sha(body),flush=True)


if __name__=='__main__':
    publish(Path(sys.argv[1]))
