"""Interactive Mac launcher for the local operator."""
from . import gpu


def main():
    ip = input("7900 XTX 主机内网 IPv4（默认本机 127.0.0.1） > ").strip() or "127.0.0.1"
    names = [row["name"] for row in gpu.Ollama(ip, "probe").api("tags")["models"]
             if not row.get("remote_model") and not row.get("remote_host")
             and "cloud" not in row["name"].lower()]
    if not names:
        raise SystemExit("没有可用本地模型")
    for i,name in enumerate(names,1):
        print(i, name)
    index = int(input("模型序号 > "))
    if not 1 <= index <= len(names):
        raise SystemExit("序号无效")
    model = gpu.Ollama(ip, names[index-1])
    phrase = input("英文语块（回车仅测试推理和显存） > ").strip()
    if not phrase:
        print(f"模型显存占用 {model.check()/2**30:.2f} GiB")
        return
    rows = gpu.call("search", phrase=phrase)
    for i,row in enumerate(rows,1):
        print(i,row["phrase"],row["definition"],row["status"] or "新任务")
    if not rows:
        raise SystemExit("无匹配义项")
    choice = int(input("选择一个义项进行本地试产，最多 6 次写作及审核请求 > "))
    if not 1 <= choice <= len(rows):
        raise SystemExit("序号无效")
    print(gpu.produce(model,[rows[choice-1]["id"]],6))


if __name__ == "__main__":
    main()
