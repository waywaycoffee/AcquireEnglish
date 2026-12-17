"""Create an offline handoff outside Git. No credentials or learner records."""
from pathlib import Path
import argparse
from zipfile import ZIP_DEFLATED, ZipFile
from . import doubao as d, engine as e
from .scene_loop import read_manifest, read
from .doubao_import import validate


def export(batch, destination):
    d.select_batch(batch)
    manifest=d.PRIVATE/'manifest.json'
    sources=read_manifest(manifest)
    if batch=='hf1000' and len(sources)!=1000:
        raise ValueError('Incomplete manifest')
    if destination.exists():
        raise FileExistsError(destination)
    temporary=destination.with_suffix('.partial')
    with ZipFile(temporary,'w',compression=ZIP_DEFLATED) as out:
        out.write(manifest,f'control/{batch}/manifest.json')
        for key,source in sources.items():
            name=key+'.json'
            card=read(d.PRIVATE/'已收'/name)['card']
            raw=dict(e.for_writer(card),id=key,phrase=source['phrase'])
            if validate(source,raw)!=card:
                raise ValueError(key)
            out.writestr(f'{batch}/豆包工作/交稿/{name}',e.enc(raw))
            for base,target,folders in [
                (d.BASE,batch,['场景交稿','场景审核回执','例句修订']),
                (d.PRIVATE,'control/'+batch,['已收','独立审核'])]:
                for folder in folders:
                    path=base/folder/name
                    if path.exists():
                        read(path)
                        out.write(path,f'{target}/{folder}/{name}')

    temporary.rename(destination)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('destination',type=Path)
    parser.add_argument('--batch',default='hf1000')
    args=parser.parse_args()
    export(args.batch,args.destination)
