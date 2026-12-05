# Qwen Audio 3.1 Plus 接入

阅读 API 与口语教练均支持 `qwen-audio-3.1-tts-plus`，沿用 ECS 的 DASHSCOPE_API_KEY，密钥不进入客户端。

支持的原生音色：longanfengyue_v3.1（女）、longanlingxin_v3.1（女）、longanhuan_v3.1（女）、xunanchuan_v3.1（男）。精确匹配优先于通用 _v3.1 Flash 路由，避免模型音色不兼容。

新阅读设置默认风悦/许南川，Mia/Leo 无显式音色时也使用该组合。用户显式选择的旧音色、已有管理员 voice_settings.json 与缓存仍保持原样；旧音色仍调用原模型，不消耗 Plus 免费额度。部署后管理员需在阅读音色设置中选择以上 Plus 音色才能切换已保存的旧默认。其他教练原有音色保留，可显式传入 Plus 音色。

不触发存量书籍或 RAZ 配音批量重生成。RAZ 原版内嵌音频优先策略不变。

免费额度、剩余量、有效期及用尽后的计费行为以百炼账户为准，本代码无法读取账户余额或强制免费。需要仅免费使用时，在百炼控制台开启免费额度用尽即停。现有口语教练异常时的 Edge 兜底保留；Plus 适配器不尝试其他收费模型。

上线需部署四个服务文件并重启 acquireenglish-api / acquireenglish-oral-coach，再使用 ECS 密钥做短句真实合成，检查请求模型与音色及返回非空音频；SSH 不通时不能宣称线上已切换。

官方文档：https://help.aliyun.com/zh/model-studio/qwen-audio-tts-voice-list
