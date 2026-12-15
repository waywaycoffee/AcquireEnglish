# 官网 Android 更新通道

App 进入首页时会请求：

`GET https://acquireenglish.curlhairai.com/downloads/android-latest.json`

若 `version_code` / `version` 高于本机，弹出更新对话框；用户确认后下载 APK 并拉起系统安装器。设置页「检查更新」走同一清单。

## Android 官网正式包

日常测试运行 `bash scripts/dev/apk_build_queue.sh`，只在本机构建和覆盖安装。官网发版须明确选择下列方式。原先不带厂商的 `--publish` 会停止，避免静默切换。两种队列模式都不修改线上站点。

### 本地免费保护

运行 `bash scripts/dev/apk_build_queue.sh --publish-local`。使用 Python 3.11+、JDK 17 和 Android SDK。检查 APK 内私有文件、常见密钥特征、发布签名、对齐和构建摘要，保留 Dart 混淆、R8 和分离符号。无需云端账号。结果在 `~/acquireenglish-builds/local/<版本名>+<构建号>/`。此流程不含第三方加固壳，扫描不能证明包内没有任何秘密。

### 梆梆标准版试验

仅在已核实免费商用资格和数据处理条件后，使用对应的正式原包在官方平台创建任务。不得上传私钥或符号。仅接受直接从该任务取得的未签名 APK，人工核实来源并记录 SHA-256。运行下列命令可检查并在本地重签。

```bash
python3 scripts/dev/mpaas_release.py "$SOURCE_APK" --provider bangcle --unsigned "$BANGCLE_UNSIGNED_APK" --sha256 "$BANGCLE_SHA256"
```

结果在 `~/acquireenglish-builds/bangcle/<版本名>+<构建号>/`。工具核对摘要、版本、权限、DEX 变化、原生库和 Flutter 资源。DEX 变化不能证明厂商身份或保护效果。未通过真机兼容性验证前不用于正式分发。

### 可选 mPaaS 专业版


```bash
# 在仓库根目录运行，首次准备 Python 3.11+ 环境
python3 -m venv "$HOME/.acquireenglish/mpaas"
"$HOME/.acquireenglish/mpaas/bin/python" -m pip install -r scripts/dev/requirements-mpaas.txt
bash scripts/dev/apk_build_queue.sh --publish-mpaas
```

由发布环境注入 `MPAAS_ACCESS_KEY_ID`、`MPAAS_ACCESS_KEY_SECRET`，使用临时凭据时同时注入 `MPAAS_SECURITY_TOKEN`。凭据仅供爱快英语的 mPaaS 加固任务使用，不用主账号密钥，不写入仓库或客户端。确认试用或已有服务仍有效，不自动购买或续费。参考[官方流程](https://help.aliyun.com/zh/document_detail/2642879.html)及[接口说明](https://help.aliyun.com/zh/document_detail/2642880.html)。

脚本把已验证的正式原包提交到爱快英语 default 空间，用 Android 专业版校验原证书防二次打包。仅发送公开证书指纹和 APK，签名私钥始终保存在本机。等待完成后校验云端摘要、包名、版本、权限、加固标记、Flutter 资源和原生库，再对齐并重签。失败时停止，不上传原包到官网。若任务已创建，先查控制台，避免重复提交。

已有队列原包可以单独执行以下命令。仅在手工取回本应用官方控制台加固结果时添加 `--unsigned`，严禁对来源不明的包签名。

```bash
"$HOME/.acquireenglish/mpaas/bin/python" scripts/dev/mpaas_release.py "$SOURCE_APK" --provider mpaas
"$HOME/.acquireenglish/mpaas/bin/python" scripts/dev/mpaas_release.py "$SOURCE_APK" --provider mpaas --unsigned "$MPAAS_UNSIGNED_APK"
```

## 上传官网

1. 仅使用 `~/acquireenglish-builds/<local、bangcle 或 mpaas>/<版本名>+<构建号>/` 内同一批 APK 和清单。核对更新说明和线上最低版本策略，勿回退线上版本。
2. 先用同签名真机覆盖安装并验证启动、登录、视频、阅读和语音。确认后将版本文件按原名放在 `/opt/acquireenglish/www/downloads/`，校验线上 SHA-256，再将 `AcquireEnglish-android-latest.apk` 软链接指向该文件。
3. 保留清单中的新 SHA-256 和版本化 URL，补齐 notes、min_version_code、published_at 等发布策略，更新 `apps/web/public/downloads/android-latest.json` 和线上同路径文件。
4. 更新 `apps/web/public/download.html` 版本文案。仓库外手动上传不受脚本控制。

## 清单字段

| 字段 | 说明 |
|------|------|
| `version` | 如 `0.2.260` |
| `version_code` | Android `versionCode`，优先比较 |
| `apk_url` | 建议指向 `…/AcquireEnglish-android-latest.apk` |
| `apk_name` | 本地下载文件名 |
| `sha256` | 可选；有则下载后校验 |
| `notes` | 弹窗说明 |
| `force` | `true` 时强制更新：无「稍后」、不可点遮罩关闭 |
| `min_version_code` | 本机 `versionCode` 低于该值时视为强制更新 |

## 行为说明

- 首页**每次进入都会检查**清单（不再「每天只查一次」，避免同日发版漏提示）。
- 普通更新：用户点「稍后」后，同一 `version` 本次安装周期内不再自动弹。
- 强制更新：忽略「稍后」记录；装完新包后按新 `version_code` 再比。
- APK 使用版本化文件地址下载；网络中断时保留 `.part` 并用 HTTP Range
  自动续传，最多自动重试 5 次，校验 SHA-256 后才交给系统安装器。

旧版若仍指向 GitHub Release，需先手动装一次本通道包后才会自动提示后续更新。当前已装的旧包若当天已做过静默检查，也不会弹出；请先官网下载一次带强制更新逻辑的包。
