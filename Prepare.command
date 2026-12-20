#!/bin/zsh
# SPDX-License-Identifier: MIT
set -eu
cd "${0:A:h}"
print '任意门 · AnywhereXR    /    3.0'
print '检查本地素材。需要时从 GitHub Release 下载本版资源，赛车美术仅限非商业使用。'
if ! command -v python3 >/dev/null 2>&1; then
    print -u2 '请先安装 Xcode 和 Python 3，再运行此脚本。'
    exit 1
fi
if ! python3 tools/assets.py "$@"; then
    print -u2 '没有打开工程。请按上方信息检查网络、工作目录或本地修改。'
    exit 1
fi
if (( $# == 0 )); then
    open app/Anywhere.xcodeproj
fi
