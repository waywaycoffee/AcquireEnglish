"""Distil an eight-example sense into a reusable, unpublished family session."""
from . import engine as e

SCENES={
 "家庭":("家里做日常小事时","指向相关物品，先示范再把机会让给孩子"),
 "校园":("上学前或放学后","用书包或文具演一遍，交换师生角色"),
 "出行":("准备出门或到达目的地时","在安全处停下，用手势示意方向"),
 "运动":("热身或活动间隙","先慢动作示范，邀请孩子模仿"),
 "购物":("列购物清单时","用两件物品演顾客和店员"),
 "自然":("观察窗外或公园景物时","指向景物，等孩子循着方向看"),
 "兴趣":("孩子玩喜欢的游戏时","拿起道具，演示后交给孩子"),
 "饮食":("准备餐点时","指一指食材或餐具，让孩子选一个"),
 "社区":("路过熟悉的公共场所时","在安全处指一指地点或标志"),
 "友谊":("和同伴一起玩时","面对面招手，再交换角色"),
}
LEVELS=[
 ("听懂","先听一句，配合动作。点头、指认或中文回应都可以。"),
 ("跟读","家长慢说一遍，孩子愿意时跟读。先不纠音。"),
 ("替换","从两句里选一个情境，换人、物品或地点再说。"),
 ("对话","孩子先回应，再交换角色追问一次。"),
]
STEPS=["引入","示范","换个场景","回应与迁移"]


def distill(card):
    rows=[]
    for row in e.for_writer(card)["examples"]:
        x=e.exercise(card["phrase"],row["line"])
        scene=row["scene"]
        trigger,action=SCENES[scene]
        rows.append(dict(row,id=e.digest(e.enc([card["senseId"],x["english"]]))[:24],
                         trigger=trigger,action=action))
    if len(rows)!=8 or len({r['id'] for r in rows})!=8:
        raise ValueError("需要八条不同例句")
    # Prefer simpler input first, never discard a sentence.
    rows.sort(key=lambda r:r['level'])
    phases=[]
    for i,(goal,hint) in enumerate(LEVELS):
        a,b=rows[2*i:2*i+2]
        phases.append(dict(title=STEPS[i],goal=goal,hint=hint,
                           exampleIds=[a["id"],b["id"]]))
    return dict(schema=1,skillId=card["senseId"],target=card["phrase"],gloss=card["gloss"],
                pattern=card["pattern"],tip=card["tip"],question=card["question"],
                examples=rows,phases=phases)


def author_task(card):
    skill=distill(card)
    return dict(skill=skill, observationFields=['understood','repeated','uttered_words','notes'],
                output=dict(sourceHash=e.digest(e.enc(skill)),trigger="",core="",
        pronunciation="",parentTip="",slot="",variants=["",""], phases=[
            dict(exampleIds=p["exampleIds"],title="",say="",action="",responses=["",""],follow="")
            for p in skill["phases"]]),reviewOnly=True,instructions=(
        "只提交填好的 output，保留 sourceHash 和 exampleIds。按义项设计一段可在生活中实际完成的亲子互动。给出明确时机、核心邀请、"
        "可见动作、允许的非语言回应、口语短答、自然追问与示范答复。"
        "四个环节围绕同一个生活目标，逐环节写家长台词、动作、孩子可选回应和扩展语料，"
        "不能靠替换名词拼句。八个例句ID全部保留，跨场景句用于迁移。"
        "L0听懂即可，L1可跟读，L2有可替换槽与示例，L3有对话分支。"
        "注明读音、家长提示、观察项。不要填写任何真实儿童记录。"))


def bind(card, script=None):
    """Only attach a complete script to the exact version its author saw."""
    skill = distill(card)
    if script is None:
        return skill
    if script.get('sourceHash') != e.digest(e.enc(skill)):
        raise ValueError('义项已更新，请重新撰写')

    def field(value):
        if not isinstance(value, str) or not 0 < len(value.strip()) <= 300:
            raise ValueError('缺少教学内容或过长')
        return value.strip()

    def options(values):
        if not isinstance(values,list) or not 2 <= len(values) <= 8:
            raise ValueError('需要两到八个选项')
        result = list(map(field,values))
        if len(set(result)) != len(result):
            raise ValueError('重复选项')
        return result

    for name in ('trigger','core','pronunciation','parentTip','slot'):
        skill[name] = field(script.get(name))
    skill['variants'] = options(script.get('variants'))
    steps = script.get('phases')
    if not isinstance(steps,list) or len(steps)!=4:
        raise ValueError('需要四个环节')
    for phase, step in zip(skill['phases'],steps):
        if not isinstance(step,dict) or step.get('exampleIds')!=phase['exampleIds']:
            raise ValueError('迁移例句不匹配')
        for name in ('title','say','action','follow'):
            phase[name]=field(step.get(name))
        phase['responses']=options(step.get('responses'))
    if len({p['say'] for p in skill['phases']})!=4:
        raise ValueError('重复台词')
    return skill


def batch(name):
    from . import doubao as d
    from .doubao_import import validate
    import json
    d.select_batch(name)
    manifest=json.loads((d.PRIVATE/'manifest.json').read_text())
    out=d.BASE/'场景编写任务'
    out.mkdir(exist_ok=True)
    scripts=d.BASE/'场景交稿'
    previews=d.BASE/'场景待审'
    for folder in (scripts,previews):
        folder.mkdir(exist_ok=True)
    errors={}
    for key,source in manifest.items():
        path=d.ROOT/'交稿'/(key+'.json')
        dest=previews/path.name
        script=scripts/path.name
        if not path.is_file() or path.is_symlink():
            dest.unlink(missing_ok=True)
            (out/path.name).unlink(missing_ok=True)
            continue
        try:
            lesson=json.loads(path.read_text(encoding='utf-8-sig'))
            if lesson.get('id')!=key:
                raise ValueError(key)
            card=validate(source,lesson)
            task=author_task(card)
        except (ValueError,TypeError,KeyError,AttributeError) as exc:
            errors[key]=str(exc)
            dest.unlink(missing_ok=True)
            (out/path.name).unlink(missing_ok=True)
            continue
        d.write(out/path.name,task)
        if not script.is_file():
            dest.unlink(missing_ok=True)
            continue
        try:
            if script.is_symlink() or script.stat().st_size>65536:
                raise ValueError('交稿文件异常')
            skill=bind(card,json.loads(script.read_text(encoding='utf-8-sig')))
            d.write(dest,dict(reviewOnly=True,skill=skill))
        except (ValueError,TypeError,KeyError,AttributeError) as exc:
            dest.unlink(missing_ok=True)
            errors[key]=str(exc)
    d.write(d.BASE/'场景返工.json',errors)
    print(out)


if __name__=='__main__':
    import sys
    batch(sys.argv[1])
