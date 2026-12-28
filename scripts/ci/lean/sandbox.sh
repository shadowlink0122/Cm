#!/usr/bin/env bash
# lake check と lake comparator が使う隔離の仕組み（bwrap）を、GitHubのランナー（Ubuntu）で使えるようにする
#
# - bwrap が無ければ入れる
# - Ubuntu 24.04 は、特権の無い名前空間をAppArmorで制限しているので、その制限を外す（ランナーはジョブごとに作り直されるので、他へは残らない）
#
# 検証: 名前空間を作れなければ失敗する。
set -euo pipefail

if ! command -v bwrap > /dev/null 2>&1; then
    sudo apt-get update -qq
    sudo apt-get install -y -qq bubblewrap > /dev/null
fi
bwrap --version

if [ "$(sysctl -n kernel.apparmor_restrict_unprivileged_userns 2> /dev/null || echo 0)" = 1 ]; then
    sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0
fi

if ! bwrap --ro-bind / / --unshare-all true; then
    echo "::error::bwrap で名前空間を作れません"
    exit 1
fi
echo "✅ bwrap で名前空間を作れる"
