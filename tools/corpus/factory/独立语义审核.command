#!/bin/zsh
cd "${0:A:h}/../程序" || exit 1
export PATH="/Users/way/.homebrew/bin:$PATH"
python3 -m factory.independent --batch hf1000 --watch "$@"
