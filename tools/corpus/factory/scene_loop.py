"""Local-only handoff between Doubao Work and WorkBuddy."""
import argparse
from collections import Counter
import os
from pathlib import Path
import re
import json
import time

from . import doubao as d, engine as e, teaching
from .doubao_import import validate
from .audit_receipt import verified


def read(path):
    if path.is_symlink() or path.stat().st_size > 65536:
        raise ValueError("文件过大或为链接")
    data=json.loads(path.read_text(encoding="utf-8-sig"))
    if not isinstance(data,dict):
        raise ValueError("仅提交 JSON 对象")
    return data


def put(path, data):
    if path.is_symlink():
        raise ValueError('Unexpected link')
    if data is None:
        path.unlink(missing_ok=True)
    elif not path.exists() or path.read_text(encoding="utf-8")!=json.dumps(data,ensure_ascii=False,indent=2):
        d.write(path,data)


def verdict(report,key,version):
    if report.get("id")!=key or report.get("version")!=version:
        return None
    if report.get("checked")!=4 or report.get("examples")!=8:
        raise ValueError("须审核四环节和八例句")
    check=verified(report)
    if not isinstance(report.get('evidence'),str) or len(report['evidence'].strip())<10:
        raise ValueError("缺少具体教学依据")
    return check


def process(key,source):
    name=key+'.json'
    task,script,inbox,reply,repair,good,preview=[d.BASE/x/name for x in (
        '场景编写任务','场景交稿','场景审核任务','场景审核回执','场景退修','场景合格','场景待审')]
    def state(label,job=None,issues=None,approved=None):
        put(good,approved)
        put(repair,dict(id=key,issues=issues) if issues else None)
        put(inbox,job if label in ('待审核','审核异常','待原卡复核') else None)
        put(preview,dict(reviewOnly=True,skill=job['skill']) if job else None)
        return label

    correction=d.BASE/'例句修订'/name
    audit=d.PRIVATE/'独立审核'/name
    try:
        result=read(audit) if audit.exists() else {}
    except (ValueError,OSError):
        return state('原审异常')
    try:
        original=read(correction if correction.exists() else d.ROOT/'交稿'/name)
        if original.get('id')!=key:
            raise ValueError(key)
        card=validate(source,original)
        assignment=teaching.author_task(card)
        put(task,assignment)
    except (ValueError,KeyError,TypeError,AttributeError,OSError) as exc:
        return state('原卡异常',issues=['修正例句修订/'+name+' 的完整原卡格式',str(exc)])
    if result.get('status')=='exception':
        return state('安全隔离')
    if not correction.exists() and result.get('status')=='rewrite':
        return state('原卡待修',issues=[
            '请先读取豆包工作/交稿/'+name+'，按下列反馈修订原始例句，保持编号、义项及格式，完整卡另存到例句修订/'+name+'。不要覆盖原卡。等场景编写任务更新后再按新版本创作场景。',
            *result['check']['issues']])
    if not script.exists():
        return state('待生产')
    try:
        skill=teaching.bind(card,read(script))
    except (ValueError,TypeError,KeyError,AttributeError) as err:
        return state('待返工',issues=[str(err)])
    version=e.digest(e.enc(skill))
    job=dict(id=key,version=version,skill=skill,reviewOnly=True,
             definition=source['definition'],revised=correction.exists())
    if correction.exists():
        job['previousIssues']=result.get('check',{}).get('issues',[])
    # Preserve each distinct draft and its feedback on rework.
    history=d.PRIVATE/'场景版本'/key
    history.mkdir(parents=True,exist_ok=True)
    put(history/(version+'.json'),job)
    if not reply.exists():
        return state('待审核',job)
    try:
        report=read(reply)
        check=verdict(report,key,version)
    except (ValueError,TypeError,KeyError,AttributeError):
        return state('审核异常',job)
    if check is None:
        return state('待审核',job)
    put(history/(version+'.audit.json'),report)
    if not check['safe']:
        return state('安全隔离',job)
    if report.get('repairOriginal') is True and e.passed(check):
        return state('审核异常',job)
    if report.get('repairOriginal') is True and not e.passed(check):
        return state('原卡待修',job,['修正例句修订/'+name+'，保留完整原卡格式',*check['issues']])
    if not e.passed(check):
        return state('待返工',job,check['issues'])
    receipt=d.PRIVATE/'已收'/name
    if correction.exists():
        if not receipt.exists() or report.get('revisionVerified') is not True:
            return state('审核异常',job)
        if card==read(receipt)['card']:
            return state('原卡待修',issues=['原卡未改变，请修正例句修订文件',*result.get('check',{}).get('issues',[])])
        return state('修订稿复核通过',job,approved=job|dict(audit=report,localRevision=True))
    if not receipt.exists() or not audit.exists():
        if (receipt.exists() and read(receipt)['card']==card and
                report.get('originalVerified') is True):
            return state('合格',job,approved=job|dict(audit=report,localOnly=True))
        return state('待原卡复核',job)
    result=read(audit)
    if (read(receipt)['card']!=card or result.get('digest')!=e.digest(e.enc(card))
            or result.get('status')!='review' or not e.passed(result.get('check'))):
        return state('原卡待修',job,['核对已收件版本与原审核记录，勿直接修改原稿'])
    return state('合格',job,approved=job|dict(audit=report))


def lock_queue(lock):
    if os.name == 'nt':
        import msvcrt
        lock.seek(0)
        msvcrt.locking(lock.fileno(),msvcrt.LK_NBLCK,1)
    else:
        import fcntl
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)


def run(batch,watch,workspace=None):
    d.select_batch(batch)
    if workspace:
        d.BASE=workspace.resolve()/batch
        d.ROOT=d.BASE/'豆包工作'
        d.PRIVATE=workspace.resolve()/'control'/batch
    manifest=read_manifest(d.PRIVATE/'manifest.json')
    for name in ('例句修订','场景退修','场景审核任务','场景审核回执','场景合格','场景待审','场景交稿','场景编写任务'):
        (d.BASE/name).mkdir(exist_ok=True)
    cache={}
    statuses={}
    with (d.PRIVATE/'scene.lock').open('a') as lock:
        lock_queue(lock)
        while True:
            changes={}
            for folder in (d.BASE/'例句修订',d.ROOT/'交稿',d.BASE/'场景交稿',d.BASE/'场景审核回执',d.PRIVATE/'已收',d.PRIVATE/'独立审核'):
                for path in folder.glob('*.json'):
                    try:
                        stamp=path.stat().st_mtime_ns
                    except FileNotFoundError:
                        continue
                    changes.setdefault(path.stem,[]).append((folder.name,stamp))
            for key,source in manifest.items():
                if key in cache and cache[key]==changes.get(key):
                    continue
                try:
                    statuses[key]=process(key,source)
                    cache[key]=changes.get(key)
                except (ValueError,TypeError,OSError,KeyError) as err:
                    statuses[key]='异常'
                    print(key,err,flush=True)
            counts=Counter(statuses.values())
            put(d.BASE/'场景进度.json',dict(counts=counts,items=statuses))
            if not watch or counts['合格']+counts['修订稿复核通过']==len(manifest):
                return
            time.sleep(15)


def read_manifest(path):
    entries=json.loads(path.read_text(encoding='utf-8'))
    if not entries or not all(re.fullmatch('[0-9]{3,5}',key) for key in entries):
        raise ValueError("Invalid manifest")
    return entries


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--batch',required=True)
    parser.add_argument('--watch',action='store_true')
    parser.add_argument('--workspace',type=Path)
    args=parser.parse_args()
    run(args.batch,args.watch,args.workspace)
