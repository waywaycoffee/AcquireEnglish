"""Offline APK release checks. Never print matched secrets."""
from pathlib import Path
import re
import sys
import zipfile

PRIVATE = re.compile(
    r"(?:^|/)(?:\.env(?:\..*)?|key\.properties|local\.properties|mapping\.txt|"
    r"id_(?:rsa|ed25519)|[^/]+\.(?:jks|keystore|pem|p12|pfx|key|symbols|dart))$",
    re.I,
)
SECRET = re.compile(
    rb"-----BEGIN (?:RSA |EC |OPENSSH |ENCRYPTED )?PRIVATE KEY-----\s+[A-Za-z0-9+/]{24}|"
    rb"(?<![A-Za-z0-9])(?:LTAI[A-Za-z0-9]{16,28}|sk-[a-zA-Z0-9]{32,64})(?![A-Za-z0-9])"
)


def inspect_apk(path):
    with zipfile.ZipFile(path) as package:
        seen = set()
        for item in package.infolist():
            name = item.filename
            if name in seen or '..' in name.split('/') or name.startswith('/') or '\\' in name:
                raise ValueError("APK 存在重复或异常路径")
            seen.add(name)
            if PRIVATE.search(name):
                raise ValueError("APK 包含私有配置、源码或符号文件")
            if item.is_dir():
                continue
            with package.open(item) as f:
                tail = b''
                while chunk := f.read(1024 * 1024):
                    block = tail + chunk
                    if (b"sk-" in block or b"LTAI" in block or b"-----BEGIN" in block) and SECRET.search(block):
                        raise ValueError("APK 包含疑似密钥，停止发布")
                    tail = block[-128:]
        if not {"AndroidManifest.xml", "classes.dex", "lib/arm64-v8a/libapp.so"} <= seen:
            raise ValueError("不是完整的 arm64 Flutter APK")


if __name__ == "__main__":
    inspect_apk(Path(sys.argv[1]))
