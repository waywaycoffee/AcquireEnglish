#!/bin/bash
# 一键收尾：统一标注 → 清多余词 → 校验 → 组装 → 全量验收
set -e
cd "$(dirname "$0")/../.."
echo "==== 0. 统一标注形态 ===="
python docs/ai漫剧/fix_marks_agent.py | tail -3
echo "==== 1. 清理多余词标注 ===="
python docs/ai漫剧/trim_excess.py | tail -3
echo "==== 2. 校验草稿 ===="
python docs/ai漫剧/check_drafts.py | tail -5
echo "==== 3. 组装成稿 ===="
python docs/ai漫剧/agent_assemble.py --all | tail -5
echo "==== 4. 全量验收 ===="
python docs/ai漫剧/verify.py 2>&1 | tail -5
