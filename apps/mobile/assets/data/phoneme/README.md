# 单词音素表

`word_phonemes.json` 由 `tools/gen_word_phonemes.py` 从 CMUdict 生成，内容为：

```json
{"thought":["/θ/"],"father":["/ð/","/f/"]}
```

键是小写单词，值是该词最值得示范的 1~2 个音，音全部落在数字人已有的 12 个音资产里
（`/θ/ /ð/ /ʃ/ /tʃ/ /f/ /v/ /r/ /l/ /æ/ /iː/ /uː/ /w/`）。

## 数据来源与许可

音标来自 **CMU Pronouncing Dictionary**（cmudict 0.7b）：

- 项目主页：https://github.com/cmusphinx/cmudict
- 许可：BSD 2-Clause

> Copyright (c) 2015, Carnegie Mellon University
> All rights reserved.
>
> Redistribution and use in source and binary forms, with or without
> modification, are permitted provided that the following conditions are met:
>
> * Redistributions of source code must retain the above copyright notice, this
>   list of conditions and the following disclaimer.
> * Redistributions in binary form must reproduce the above copyright notice,
>   this list of conditions and the following disclaimer in the documentation
>   and/or other materials provided with the distribution.
>
> THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
> AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
> IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
> DISCLAIMED.

本仓库只收录从 CMUdict 派生出的"示范音提示"结果，未收录原始词典全文。

## 重新生成

```bash
curl -sL -o /tmp/cmudict.dict https://raw.githubusercontent.com/cmusphinx/cmudict/master/cmudict.dict
python3 tools/gen_word_phonemes.py --dict /tmp/cmudict.dict
```

`--words` 支持两种词表：

- JSON 数组（元素是字符串或 `{"word": "..."}`）
- 纯文本，每行一个词

新增语料词表时用 `--merge`，避免覆盖已有词：

```bash
# 正式课程词表（json 或 txt 都行）
python3 tools/gen_word_phonemes.py --dict /tmp/cmudict.dict \
    --words path/to/official_words.txt --merge
```

不带 `--merge` 是整表重建，只适合换掉全部词表的情况。

## 词表覆盖范围

现在表里只有 `assets/data/vocab_test/real_words_seed.json` 的 2795 词（2217 条有提示）。
正式课程语料若用别的词表，不在表内的词会回落到 `phonemesForWord()` 的拼写规则，
那部分精确率是 0.72% 错判、覆盖率 39.2%。把正式词表跑一遍上面的命令即可补齐。
