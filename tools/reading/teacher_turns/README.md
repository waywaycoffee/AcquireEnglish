# 每日精品私教课的教学样本

只处理已确认可用于训练、经人工脱敏和复核的文字。公开视频可见性不能替代训练授权。不要输入原始录音、孩子姓名、联系方式、学校、账户或可回溯身份的标识。脚本的简单正则检查无法代替人工审核。请将输入、模型和输出放在仓库之外。

每行一个 JSON 对象，lesson 是为每堂课随机生成的匿名十六进制编号，同一堂课始终共用一个编号。move 可选 recall、wait、hint、model、expand、follow、answer、recast、finish。rights 填 authorized 或 synthetic。下面是人工编写的示例。

    {"lesson":"f20ee8eb142ca315","move":"expand","context":"pets","child":"Cat.","teacher":"A cat! What color is it?","rights":"synthetic","reviewed":true}

在此目录运行 `python3 prepare.py ~/reviewed.jsonl ~/teacher-split`。至少需要两堂独立课程。输出目录必须尚不存在。按课程整体留出约五分之一供盲测，去重，拒绝冲突标签并报告缺失动作。工具不联网、不启动训练。用固定留出集对照现有提示词和候选模型，逐条检查是否接住孩子原意、是否抢答、是否重复追问、结课是否继续提问。抢答时序还需单独回放带时间标记的音频事件，单靠文本不能评测。
