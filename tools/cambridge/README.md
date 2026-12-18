# 剑桥分级词包

在仓库根目录构建并运行发布测试。

```powershell
python -X utf8 tools/cambridge/vocabulary.py .tmp/cambridge/v1 --build E:/cambridge_exams/app_database_v2
python -B -m unittest tools.cambridge.test_vocabulary
```

输入为三个独立级别的词表。FCE 原始中文 OCR 损坏，仅保留长度至少为 5 且匹配 ECDICT 的完整词头，选用词典首行释义。包内附 ECDICT 的 MIT 许可。自动筛选不能代替教学审核。试卷索引、混入范文的写作题、数据库和媒体文件均不在此批次内。

将审核后的 ket.json、pet.json、fce.json 和 vocabulary.py 传到 ECS 的同一个独立暂存目录。在 ECS 上从 API 服务目录运行，使用已有 OSS 配置。将 PACK_DIR 指向该暂存目录。

```bash
cd /opt/acquireenglish/services/api
PYTHONPATH=. .venv/bin/python "${PACK_DIR:?}/vocabulary.py" "$PACK_DIR" --publish
```

每个词包按内容 SHA-256 命名。三个对象全部上传并逐字节回读成功后才写入 `exam/cambridge/v1/index.json`。如需回滚，重新发布上一版审核好的三个文件。发布后通过 `/api/content/media/oss/exam/cambridge/v1/index.json` 取各级别摘要，并用同一路径下的 `<level>-<sha256>.json` 核对下载内容。发布前不要探测不存在的对象，服务端会缓存缺失状态。

手机首次未联网时每级有 6 个入门词。下载校验通过后缓存完整词包，后续更新失败时沿用缓存。练习进度按设备、级别和词头存储。
