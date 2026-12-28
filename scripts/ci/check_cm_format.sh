#!/usr/bin/env bash
# Cmのソースのフォーマット検査（make format-check と同じ対象。違反があれば非0終了）
set -euo pipefail

find tests/common libs -type f -name '*.cm' -print0 | xargs -0 ./cm fmt --check -q
echo "✅ Cmフォーマット検査OK"
