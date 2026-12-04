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

词表换了以后改 `--words` 指向新词表即可；`--out` 默认就是本目录的 `word_phonemes.json`。
