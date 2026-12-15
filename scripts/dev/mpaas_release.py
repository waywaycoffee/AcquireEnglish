"""Android release packaging. Cloud access only on explicit release builds."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit
import zipfile

from apk_policy import inspect_apk

ROOT = Path(__file__).resolve().parents[2]
ANDROID = ROOT / "apps/mobile/android"
TOOLS = Path(os.environ.get("AAPT", Path.home() / "Library/Android/sdk/build-tools/36.0.0/aapt")).parent
CERT = "2cbe5fabfe3c221835a557c2e741e9ae5f78f23ebef2a8c3be27a19ec44fabc6"
PACKAGE = "com.acquire.english"
MARKERS = {"assets/antisc.db", "lib/arm64-v8a/libantsc.so"}


class ReleaseError(Exception):
    pass


def require(ok, message):
    if not ok:
        raise ReleaseError(message)


def digest(path, algo="sha256"):
    with path.open("rb") as f:
        return hashlib.file_digest(f, algo).hexdigest()


def tool(name, *args, passwords=None):
    env = os.environ.copy()
    jdk = Path.home() / ".homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
    if jdk.is_dir():
        env.setdefault("JAVA_HOME", str(jdk))
    return subprocess.run([TOOLS / name, *args], env=env, input=passwords, text=True,
                          stdout=subprocess.PIPE, check=True).stdout


def verify(path):
    info = tool("apksigner", "verify", "--verbose", "--print-certs", path)
    require(re.findall(r"certificate SHA-256 digest: (\w+)", info) == [CERT]
            and all(re.search(f"Verified using v{v} scheme .*: true", info) for v in (2, 3)),
            "正式证书或签名方案不匹配")
    return re.search(r"certificate MD5 digest: (\w{32})", info)[1].upper()


def identity(path):
    line = tool("aapt", "dump", "badging", path).splitlines()[0]
    match = re.match(r"package: name='([^']+)' versionCode='(\d+)' versionName='([\d.]+)'", line)
    require(match and match[1] == PACKAGE, "包名或版本格式错误")
    return match[3], int(match[2])


def validate(original, protected, provider="mpaas"):
    require(identity(original) == identity(protected), "加固包版本错误")
    require(tool("aapt", "dump", "permissions", original) ==
            tool("aapt", "dump", "permissions", protected), "加固后权限发生变化")
    with zipfile.ZipFile(original) as src, zipfile.ZipFile(protected) as dst:
        names = set(dst.namelist())
        require(len(names) == len(dst.infolist()) and not MARKERS.intersection(src.namelist()),
                "重复文件或重复加固")
        if provider == "mpaas":
            require(MARKERS <= names, "缺少 mPaaS 标记")
        elif provider == "bangcle":
            require(not MARKERS.intersection(names) and src.read("classes.dex") != dst.read("classes.dex"),
                    "没有检测到新的 DEX 或厂商不匹配")
        else:
            raise ReleaseError("不支持的加固来源")
        require(dst.testzip() is None, "加固包损坏")
        for name in src.namelist():
            if name.startswith(("assets/flutter_assets/", "lib/")):
                require(name in names and src.read(name) == dst.read(name),
                        "Flutter 资源或原生库不匹配")


def trusted(url):
    p = urlsplit(url)
    require(p.scheme == "https" and (p.hostname or "").endswith(".aliyuncs.com")
            and not p.username and not p.password, "非阿里云 HTTPS 地址")
    return url


def client():
    required = ["MPAAS_ACCESS_KEY_ID", "MPAAS_ACCESS_KEY_SECRET"]
    require(all(os.getenv(k) for k in required), "未配置 mPaaS 专用凭据，停止正式发布")
    from alibabacloud_mpaas20201028.client import Client
    from alibabacloud_tea_openapi.models import Config
    return Client(Config(access_key_id=os.environ[required[0]],
                         access_key_secret=os.environ[required[1]],
                         security_token=os.getenv("MPAAS_SECURITY_TOKEN"),
                         endpoint="mpaas.aliyuncs.com", region_id="cn-hangzhou",
                         connect_timeout=15000, read_timeout=60000))


def poll(query, success, pending):
    for _ in range(120):
        data = query()
        if data.status == success:
            return data
        require(data.status in pending, "云端任务失败，请在 mPaaS 查看任务")
        time.sleep(6)
    raise ReleaseError("等待 mPaaS 超时，请检查控制台已有任务")


def cloud(src, dst, md5):
    import requests
    from alibabacloud_mpaas20201028 import models
    api = client()
    common = dict(app_id="ALIPUBC9DEB70151531", workspace_id="default", tenant_id="NWVQWFFE")

    def call(method, request, **args):
        result = method(request(**common, **args)).body.result_content
        require(result and result.success, "mPaaS 拒绝请求，请检查权限和服务有效期")
        return getattr(result, "data", None) or result.content

    token = call(api.get_file_token_for_upload_to_msa, models.GetFileTokenForUploadToMsaRequest,
                 onex_flag=True)
    host = trusted(token.host).rstrip("/")
    key = token.dir + "release.apk"
    fields = dict(key=key, OSSAccessKeyId=token.accessid, policy=token.policy,
                  Signature=token.signature, success_action_status="200")
    with src.open("rb") as f:
        r = requests.post(host, data=fields, files={"file": ("release.apk", f)},
                          timeout=(15, 300), allow_redirects=False)
        require(r.status_code in (200, 204), "OSS 上传失败")
    upload = call(api.upload_user_app_to_msa, models.UploadUserAppToMsaRequest,
                  file_url=host + "/" + key, file_name="release.apk", use_yshield=True)
    result = poll(lambda: call(api.get_user_app_upload_process_in_msa,
                               models.GetUserAppUploadProcessInMsaRequest, id=upload.id), 1, {0})
    task = result.enhance_task_id
    require(task, "没有加固任务 ID")
    print(f"mPaaS 任务 {task}", file=sys.stderr)
    call(api.start_user_app_async_enhance_in_msa, models.StartUserAppAsyncEnhanceInMsaRequest,
         id=task, use_yshield=True, new_shield_config=json.dumps({"antirepack": {"include": md5}}))
    done = poll(lambda: call(api.get_user_app_enhance_process_in_msa,
                             models.GetUserAppEnhanceProcessInMsaRequest, id=task), 3, {0, 1, 2})
    require(done.app_package == PACKAGE and done.before_md_5.lower() == digest(src, "md5"),
            "云端原包不匹配")
    # The official Python SDK spells Download as Donwload.
    link = call(api.get_user_app_donwload_url_in_msa,
                models.GetUserAppDonwloadUrlInMsaRequest, id=task)
    with requests.get(trusted(link.url), stream=True, timeout=(15, 180), allow_redirects=False) as r:
        require(r.status_code == 200, "加固包下载失败")
        with dst.open("wb") as f:
            for chunk in r.iter_content(1024 * 1024):
                f.write(chunk)
                require(f.tell() <= 1024**3, "返回文件过大")
    require(digest(dst, "md5") == done.after_md_5.lower(), "云端加固包校验失败")


def package(src, unsigned, out, provider="mpaas", expected_sha256=None):
    require(src.stat().st_size <= 1024**3, "APK 超过 1GB")
    inspect_apk(src)
    md5 = verify(src)
    version, code = identity(src)
    version_id = f"{version}+{code}"
    archive = Path.home() / ".acquireenglish-symbols/android" / version_id / "apk.sha256"
    require(digest(src) == archive.read_text().split()[0], "原包与构建记录不符")
    for name in ("mapping.txt", "app.android-arm64.symbols"):
        symbols = archive.parent / name
        require(symbols.is_file() and symbols.stat().st_size, "缺少 R8 或 Dart 还原文件")
    require(provider in {"local", "bangcle", "mpaas"}, "发布方式不支持")
    if provider == "local":
        require(not unsigned, "本地模式不接受第三方包")
    elif provider == "bangcle":
        require(unsigned and expected_sha256 and re.fullmatch("[0-9a-f]{64}", expected_sha256),
                "必须提供梆梆官方返回文件和已核对的 SHA-256")
    out.mkdir(parents=True, exist_ok=True)
    dest = out / version_id
    require(not dest.exists(), "该版本已有发布目录，禁止覆盖")
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        tmp = Path(tmp)
        stage = tmp / "verified"
        stage.mkdir()
        apk = stage / f"AcquireEnglish-android-{version_id}.apk"
        if provider == "local":
            shutil.copyfile(src, apk)
            require(digest(apk) == digest(src), "复制校验失败")
        else:
            raw = tmp / "unsigned.apk"
            if unsigned:
                shutil.copyfile(unsigned, raw)
            else:
                cloud(src, raw, md5)
            if provider == "bangcle":
                require(digest(raw) == expected_sha256, "下载文件摘要不一致")
            inspect_apk(raw)
            validate(src, raw, provider)
            aligned = tmp / "aligned.apk"
            tool("zipalign", "-P", "16", "4", raw, aligned)
            keys = dict(line.split("=", 1) for line in (ANDROID / "key.properties").read_text().splitlines()
                        if "=" in line and not line.startswith("#"))
            tool("apksigner", "sign", "--ks", ANDROID / "keystore/acquireenglish-upload.jks",
                 "--ks-key-alias", keys["keyAlias"], "--ks-pass", "stdin", "--key-pass", "stdin",
                 "--out", apk, "--v4-signing-enabled", "false", aligned,
                 passwords=keys["storePassword"] + "\n" + keys["keyPassword"] + "\n")
        verify(apk)
        tool("zipalign", "-c", "-P", "16", "4", apk)
        if provider != "local":
            validate(src, apk, provider)
        manifest = dict(protection=provider, version=version, version_code=code, apk_name=apk.name,
                        apk_url="https://acquireenglish.curlhairai.com/downloads/" + apk.name,
                        sha256=digest(apk), force=False)
        (stage / "android-latest.json").write_text(json.dumps(manifest, indent=2) + "\n")
        stage.rename(dest)
        return dest / apk.name


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("source", nargs="?", type=Path)
    parser.add_argument("--provider", choices=("local", "mpaas", "bangcle"), default="local")
    parser.add_argument("--sha256")
    parser.add_argument("--unsigned", type=Path, help="从本应用官方加固控制台直接下载的 APK")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    try:
        if args.check:
            client()
            import requests
        elif args.source:
            print(package(args.source, args.unsigned, Path.home() / "acquireenglish-builds" / args.provider, args.provider, args.sha256))
        else:
            parser.error("需要原始 APK")
    except Exception as exc:
        # SDK errors can contain signed URLs. Never print those to build logs.
        sys.exit(str(exc) if isinstance(exc, ReleaseError) else
                 f"加固失败 ({type(exc).__name__})，未生成发布包")
