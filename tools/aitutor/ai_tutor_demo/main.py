"""命令行演示：可直接跑通六状态流转，无需装任何第三方库。

用法：
    python3 main.py                # 交互对话
    python3 main.py --script       # 跑一段固定脚本，验证状态流转
设置 DEEPSEEK_API_KEY 后自动切到真模型，否则为 mock 模式。
"""
import sys

import config
from copy_loader import copy
from fsm import TutorSession

HELP = """可用命令：
  /state                查看当前环节
  /event <事件名>       触发跳转，如 /event all_read_done
  /word <词> <释义>     收集生词
  /review <词> <hard|mid|easy>   记录复习结果
  /level <A1..C2>       写入等级
  /quit                 退出"""


def banner(session: TutorSession) -> str:
    mode = "mock（未配置 API Key）" if config.MOCK_MODE else f"真模型 {config.DEEPSEEK_MODEL}"
    enter = copy.get(f"states.{session.state}.enter")
    return f"[模式] {mode}\n[环节] {session.state}\n[引导语] {enter}\n"


def run_interactive() -> None:
    session = TutorSession(user_id="demo_user")
    print(banner(session))
    print(HELP + "\n")
    while True:
        try:
            text = input("学生 > ").strip()
        except (EOFError, KeyboardInterrupt):
            print("\n结束。")
            break
        if not text:
            continue
        if text == "/quit":
            print("结束。")
            break
        if text == "/help":
            print(HELP)
            continue
        if text == "/state":
            print(f"当前环节：{session.state}")
            continue
        if text.startswith("/event "):
            res = session.event(text.split(" ", 1)[1].strip())
            if res["ok"]:
                print(f"[跳转] {res.get('prev_state','')} -> {res['state']}"
                      + (f"　{res['transition_copy']}" if res.get("transition_copy") else ""))
                enter = copy.get(f"states.{res['state']}.enter")
                if enter:
                    print(f"[引导语] {enter}")
            else:
                print(f"[拒绝] {res['error']}")
            continue
        if text.startswith("/word "):
            parts = text.split(" ", 2)
            word = parts[1]
            meaning = parts[2] if len(parts) > 2 else ""
            print("[生词]", session.add_word(word, meaning))
            continue
        if text.startswith("/review "):
            parts = text.split(" ")
            if len(parts) < 3:
                print("用法：/review <词> <hard|mid|easy>")
                continue
            print("[复习]", session.review_word(parts[1], parts[2]))
            continue
        if text.startswith("/level "):
            print("[等级]", session.set_level(text.split(" ")[1]))
            continue

        res = session.chat(text)
        print(f"私教 > {res['reply']}")
        if res["ui_hint"]:
            print(f"界面 > {res['ui_hint']}")
        if res["intent"]:
            print(f"（识别意图：{res['intent']}）")


def run_script() -> None:
    """固定脚本：验证 定级→阅读→跟读→对话→复盘→复习 全链路。"""
    session = TutorSession(user_id="script_user")
    steps = [
        ("chat", "我大概能读懂简单文章"),
        ("event", "test_done"),
        ("chat", "他有两个原因，一是安静，二是房租便宜"),
        ("event", "all_read_done"),
        ("chat", "I used to live in the city"),
        ("event", "shadow_done"),
        ("chat", "Because the city is too noisy"),
        ("event", "convo_end"),
        ("chat", "好"),
        ("event", "to_review"),
        ("chat", "commit 是承诺的意思"),
        ("event", "review_done"),
    ]
    for action, payload in steps:
        if action == "chat":
            res = session.chat(payload)
            print(f"[{session.state}] 学生: {payload}")
            print(f"          私教: {res['reply']}")
        else:
            res = session.event(payload)
            print(f"[事件] {payload} -> {res.get('state')} {res.get('transition_copy','')}")
    print("\n轨迹：")
    for item in session.log:
        print("  ", item)


def run_stream() -> None:
    """验证流式协议：句子切分、整句下发、以及中途打断。"""
    import streaming
    from fsm import TutorSession

    print("=== 场景A：正常播完 ===")
    s1 = TutorSession(user_id="stream_a")
    s1.event("test_done")
    s1.cancel_event = streaming.controller.begin("stream_a")
    for ev in streaming.stream_reply(s1, "我读完了这一段"):
        if ev["type"] == "meta":
            print(f"[meta] state={ev['state']} title={ev['ui_title']}")
        elif ev["type"] == "sentence":
            print(f"[sentence {ev['index']}] {ev['text']}")
        elif ev["type"] == "end":
            print(f"[end] cancelled={ev['cancelled']} 句子数={len(ev['sentences'])}")
    streaming.controller.finish("stream_a")

    print("\n=== 场景B：播到第二句被打断 ===")
    s2 = TutorSession(user_id="stream_b")
    s2.event("test_done")
    s2.cancel_event = streaming.controller.begin("stream_b")
    for ev in streaming.stream_reply(s2, "继续说"):
        if ev["type"] == "sentence":
            print(f"[sentence {ev['index']}] {ev['text']}")
            if ev["index"] >= 2:                       # 模拟用户开口
                ok = streaming.controller.cancel("stream_b")
                print(f"   >> 用户打断，取消标志={ok}")
        elif ev["type"] == "end":
            print(f"[end] cancelled={ev['cancelled']} 已播出句子={len(ev['sentences'])}")
    streaming.controller.finish("stream_b")
    print("\n[历史] 已说出的部分会以（此处被打断）标记入库，下一轮模型能接上")


if __name__ == "__main__":
    if "--script" in sys.argv:
        run_script()
    elif "--stream" in sys.argv:
        run_stream()
    else:
        run_interactive()
