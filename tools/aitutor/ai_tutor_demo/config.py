"""配置：模型、数据路径、运行参数。全部可用环境变量覆盖。"""
import os

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DATA_DIR = os.path.join(BASE_DIR, "data")

# 文案包路径：优先环境变量，其次 data/copy.json
COPY_PATH = os.environ.get("AI_TUTOR_COPY_PATH", os.path.join(DATA_DIR, "copy.json"))

# 学情库（SQLite 单文件，便于先跑通；生产换 MySQL/Postgres）
DB_PATH = os.environ.get("AI_TUTOR_DB_PATH", os.path.join(DATA_DIR, "tutor.db"))

# DeepSeek（OpenAI 兼容接口）。没有 Key 时自动走 mock 模式，流程仍可完整跑通。
DEEPSEEK_API_KEY = os.environ.get("DEEPSEEK_API_KEY", "").strip()
DEEPSEEK_BASE_URL = os.environ.get("DEEPSEEK_BASE_URL", "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")
DEEPSEEK_MODEL = os.environ.get("DEEPSEEK_MODEL", "deepseek-chat")

MOCK_MODE = DEEPSEEK_API_KEY == ""

# 生成参数：教学对话不需要发散，温度压低
TEMPERATURE = float(os.environ.get("AI_TUTOR_TEMPERATURE", "0.5"))
MAX_TOKENS = int(os.environ.get("AI_TUTOR_MAX_TOKENS", "220"))

# 会话内最多保留多少轮历史（防止上下文膨胀；学情靠数据库，不靠对话记忆）
MAX_HISTORY_TURNS = int(os.environ.get("AI_TUTOR_MAX_HISTORY_TURNS", "8"))
