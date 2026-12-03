#!/usr/bin/env python3
"""涓嬭浇閲嶇敓鎴愮殑琛ㄦ儏鏍硷紙甯﹂噸璇曚笌瀹屾暣鎬ф牎楠岋級銆?
鐢ㄦ硶锛?  python fetch_generated.py <urls.txt> <outdir>
urls.txt 姣忚 `<name>=<url>`锛屼笅杞戒负 <outdir>/<name>.png銆?澶辫触浼氶噸璇?5 娆★紙鎸囨暟閫€閬匡級锛屾渶鍚庢牎楠岃兘琚?PIL 鎵撳紑涓旇竟闀?>= 512銆?"""
import io
import sys
import time
import urllib.request

from PIL import Image


def fetch(url, tries=5):
    last = None
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
            with urllib.request.urlopen(req, timeout=60) as r:
                data = r.read()
            im = Image.open(io.BytesIO(data))
            im.load()
            if min(im.size) < 512:
                raise ValueError(f"too small {im.size}")
            return data
        except Exception as e:      # noqa: BLE001
            last = e
            time.sleep(1.5 * (i + 1))
    raise RuntimeError(f"{url} failed: {last}")


def main():
    src, outdir = sys.argv[1], sys.argv[2]
    ok = fail = 0
    for line in open(src, encoding="utf-8-sig"):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        name, url = line.split("=", 1)
        name, url = name.strip(), url.strip()
        try:
            data = fetch(url)
            with open(f"{outdir}/{name}.png", "wb") as f:
                f.write(data)
            ok += 1
        except Exception as e:      # noqa: BLE001
            print(f"FAIL {name}: {e}")
            fail += 1
    print(f"downloaded {ok}, failed {fail}")
    return 1 if fail else 0


if __name__ == "__main__":
    sys.exit(main())

