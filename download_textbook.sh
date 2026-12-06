cat > ~/Desktop/download_textbook.sh <<'EOF'
#!/bin/zsh
set -euo pipefail

REPO_URL="https://github.com/TapXWorld/ChinaTextbook.git"
DIR_NAME="ChinaTextbook-YuShuYing"

# 要拉取的目录（语数英）
PATHS=(
"小学/语文/"
"小学/数学/"
"小学/英语/"
"初中/语文/"
"初中/数学/"
"初中/英语/"
"高中/语文/"
"高中/数学/"
"高中/英语/"
)

echo "===== 开始稀疏克隆 ChinaTextbook【语数英】 ====="
rm -rf "$DIR_NAME"
mkdir "$DIR_NAME"
cd "$DIR_NAME"

git init
git remote add origin "$REPO_URL"
git config core.sparseCheckout true

# 写入稀疏检出清单
> .git/info/sparse-checkout
for p in "${PATHS[@]}"; do
    echo "$p" >> .git/info/sparse-checkout
done

echo "稀疏清单配置完成，开始拉取..."
git pull --depth=1 origin master

echo ""
echo "✅ 下载完成！"
echo "⚠️ 注意：大于50MB的PDF是分片（xxx.pdf.1 xxx.pdf.2），需要 mergePDFs-darwin-amd64 合并"
echo "👉 合并命令示例：把 mergePDFs-darwin-amd64 放到这个目录，终端执行："
echo "./mergePDFs-darwin-amd64"
EOF
