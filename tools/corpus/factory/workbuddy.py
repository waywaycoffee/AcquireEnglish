"""Collect independent WorkBuddy verdicts. No GPU, paid calls or publishing."""
import argparse
import json
import time
import subprocess
import fcntl

from . import doubao as d, engine as e
from .audit_receipt import verified
from .doubao_import import validate
from .independent import refresh
from .client import REMOTE


def request(key,source,lesson,receipt,report):
    if (report.get('id')!=key or lesson.get('id')!=key or
        report.get('phrase')!=source['phrase'] or report.get('checked')!=8 or
        validate(source,lesson)!=receipt['card']):
        raise ValueError('交稿版本、编号或审核数量不符')
    issues=report.get("issues")
    if not isinstance(issues,list):
        raise ValueError("缺少反馈")
    normalized=[]
    for item in issues:
        if isinstance(item,dict):
            number=item.get("sentence")
            reason=item.get("reason")
            if not isinstance(reason,str) or not reason.strip() or type(number) is not int or number not in range(9):
                raise ValueError("核对问题句序号及原因")
            item=f"第{number}句：{reason}" if number else f"整卡：{reason}"
        normalized.append(item)
    return dict(job=receipt['reply']['job'],digest=e.digest(e.enc(receipt['card'])),
                definition_hash=e.digest(source['definition']),model="WorkBuddy",
                check=verified(report|{"issues":normalized}))


def deliver(requests):
    p=subprocess.run(["ssh","-T","-oBatchMode=yes","-oConnectTimeout=35","-oServerAliveInterval=10","-oServerAliveCountMax=3","ecs-ts",
                      REMOTE.removesuffix("rpc.py")+"audit_receipt.py"],
                     input="".join(e.enc(r)+"\n" for r in requests),
                     text=True,capture_output=True,timeout=90,check=True)
    return [json.loads(line) for line in p.stdout.splitlines()]


def collect(manifest,send=deliver):
    folder=d.PRIVATE/"独立审核"
    folder.mkdir(exist_ok=True)
    inbox=d.ROOT/"WorkBuddy审核"
    problems={}
    pending=[]
    if inbox.is_symlink():
        raise ValueError("不可通过链接导入")
    for f in sorted(inbox.glob("*.json")):
        key=f.stem
        dest=folder/f.name
        original=d.ROOT/"交稿"/f.name
        receipt=d.PRIVATE/"已收"/f.name
        if key not in manifest or dest.exists() or not receipt.exists():
            continue
        try:
            if f.is_symlink() or original.is_symlink() or f.stat().st_size>32768 or original.stat().st_size>32768:
                raise ValueError('文件不可用')
            if f.stat().st_mtime_ns<original.stat().st_mtime_ns:
                raise ValueError('审核早于最新交稿')
            req=request(key,manifest[key],json.loads(original.read_text(encoding="utf-8-sig")),
                        json.loads(receipt.read_text()),json.loads(f.read_text(encoding="utf-8-sig")))
            pending.append((key,dest,req))
        except (ValueError,KeyError,TypeError,AttributeError) as err:
            problems[key]=str(err)
    d.write(d.BASE/"审核异常.json",problems)
    for start in range(0,len(pending),40):
        group=pending[start:start+40]
        replies=send([row[2] for row in group])
        for (key,dest,req),reply in zip(group,replies,strict=True):
            if 'error' in reply:
                problems[key]=reply['error']
                continue
            d.write(dest,dict(status=reply['status'],**req))
            print(key,reply['status'],flush=True)
    d.write(d.BASE/"审核异常.json",problems)
    return len(list(folder.glob('*.json')))


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument('--batch',required=True)
    parser.add_argument('--watch',action='store_true')
    args=parser.parse_args()
    d.select_batch(args.batch)
    lock=(d.PRIVATE/"独立审核"/"lock")
    lock.parent.mkdir(exist_ok=True)
    manifest=json.loads((d.PRIVATE/"manifest.json").read_text())
    with lock.open('a') as fp:
        fcntl.flock(fp,fcntl.LOCK_EX|fcntl.LOCK_NB)
        while True:
            try:
                total=collect(manifest)
                refresh(manifest)
                if total>=len(manifest):
                    break
            except (OSError,subprocess.SubprocessError) as err:
                print(type(err).__name__,flush=True)
            if not args.watch:
                break
            time.sleep(30)
