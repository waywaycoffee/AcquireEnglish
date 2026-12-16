"""Explicitly replace a selected pending Doubao draft, preserving history on both ends."""
import json
import sys
from . import doubao as d, engine as e
from .doubao_import import validate


def revise(key,send=d.upload):
    manifest=json.loads((d.PRIVATE/"manifest.json").read_text())
    source=manifest[key]
    name=key+".json"
    receipt=d.PRIVATE/"已收"/name
    old=json.loads(receipt.read_text())
    path=d.ROOT/"交稿"/name
    if path.is_symlink() or path.stat().st_size>32768:
        raise ValueError("文件不可用")
    lesson=json.loads(path.read_text(encoding="utf-8-sig"))
    if lesson["id"]!=key:
        raise ValueError("编号不符")
    card=validate(source,lesson)
    if card==old["card"]:
        raise ValueError("未修改")
    version=e.digest(e.enc(old["card"]))
    item=dict(sense=source["id"],fingerprint=e.digest(source["definition"]),
              lesson=dict(e.for_writer(card),phrase=source["phrase"]),replace=version)
    result,=send([item])
    if result.get("status")!="audit":
        raise ValueError(result.get("error","审核状态已变化"))
    archive=d.PRIVATE/"历史"
    archive.mkdir(exist_ok=True)
    d.write(archive/f"{key}-{version}.json",old)
    d.write(receipt,dict(reply=result,card=card))
    (d.ROOT/"返工"/name).unlink(missing_ok=True)


if __name__=="__main__":
    for key in sys.argv[1:]:
        revise(key)
        print(key,"修订稿待复核")
