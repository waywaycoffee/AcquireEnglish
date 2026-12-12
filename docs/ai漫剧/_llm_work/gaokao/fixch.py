import json,re,sys
n=int(sys.argv[1])
d=json.load(open("task_gaokao.json",encoding="utf-8"))["末世"]
words={w["word"].lower() for w in d["chapter_list"][n-1]["words"]}
p="drafts/末世.ch%02d.md"%n
s=open(p,encoding="utf-8").read()
seen=set(); removed=[]
def fix(m):
    tok=m.group(1); w=tok.split(" ")[0].lower()
    if w not in words or w in seen:
        removed.append(w); return ""
    seen.add(w); return m.group(0)
s=re.sub("【([a-zA-Z]+ ?[^】]*)】",fix,s)
s=re.sub("\n{3,}","\n\n",s)
open(p,"w",encoding="utf-8").write(s)
print("removed:",removed,"kept:",len(seen))
