# Literary rewrite queue status

Updated: 2026-12-04 06:58

## Current process

- **In flight:** PID see `runner_remaining.pid.txt` → `local_llm_runner.py --batch 3 --batch-end 72`
- Model: `qwen3.5:27b-q4_K_M` via Ollama **native** `/api/chat` with `think=false`
- Logs: `runner_remaining.log` / `runner_remaining.err.log`
- Resume point: **038 《逆袭·重来的答案》ch02**（上一轮 8080 服务在 ch04 中断）

## Hardware / 护卡（不要满载）

7900 XTX 长时间 `-ngl 99` + 大 batch 容易掉驱动。**一律用温和模式**：

```powershell
# 管理员启用显卡后：
powershell -File docs/ai漫剧/_llm_work/_start_llama_gentle.ps1
# 默认：ngl=36（约半层） ctx=8192 batch=256 ubatch=128 flash-attn=off 进程低优先级
# 可用环境变量调：AE_NGL / AE_CTX / AE_BATCH / AE_UBATCH

# 生成端冷却（章 20s / 书 60s，max_tokens 2800）
$env:AE_LLM_BASE="http://127.0.0.1:8080/v1"
$env:AE_LLM_MODEL="Qwen3.6-27B-Q4_K_M.gguf"
$env:AE_PAUSE_SEC="20"
$env:AE_PAUSE_BOOK_SEC="60"
$env:AE_MAX_TOKENS="2800"
python docs/ai漫剧/_llm_work/_keep_running.py
```

仍掉驱动时：把 `AE_NGL` 再降到 `24`，`AE_PAUSE_SEC` 提到 `40`，并在 Adrenalin 里把功耗上限调到约 70–80%。

启用 GPU（需管理员）：

```powershell
Enable-PnpDevice -InstanceId 'PCI\VEN_1002&DEV_744C&SUBSYS_79011EAE&REV_C8\6&1A279EC3&0&00000030' -Confirm:$false
# 或运行：docs/ai漫剧/_llm_work/_gpu_enable_elev.ps1（会自动接 gentle server）
```

## How to resume

```powershell
$env:AE_WAIT_PID="0"
$env:AE_LLM_BASE="http://127.0.0.1:11434/v1"
$env:AE_LLM_MODEL="qwen3.5:27b-q4_K_M"
$env:AE_LLM_KEY="ollama"
$env:AE_BATCH_START="3"
$env:AE_BATCH_END="72"
python docs/ai漫剧/_llm_work/_run_remaining.py
```
