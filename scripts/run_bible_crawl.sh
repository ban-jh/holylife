#!/bin/bash
# 성경 3역본 순차 크롤링 — 개역개정 → 표준새번역 → NIV
# 로그: logs/bible_crawl_all.log
set -u
cd "$(dirname "$0")/.." || exit 1
mkdir -p logs

echo "===== START $(date '+%F %T') ====="

python3 scripts/crawl_bible_v2.py --version GAE --version-id 2 --sleep 0.8
echo "===== GAE done $(date '+%F %T') ====="

python3 scripts/crawl_bible_v2.py --version SAE --version-id 3 --sleep 0.8
echo "===== SAE done $(date '+%F %T') ====="

python3 scripts/crawl_bible_v2.py --version NIV --version-id 6 --sleep 1.2
echo "===== NIV done $(date '+%F %T') ====="
echo "===== ALL DONE $(date '+%F %T') ====="
