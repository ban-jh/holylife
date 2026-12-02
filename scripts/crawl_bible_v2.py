#!/usr/bin/env python3
"""
성경 본문 크롤러 v2 — 개역개정 / 표준새번역 / NIV

특징
 1) bible_verse_ref(장별 절 수 기준표)와 대조해 누락 장/절을 자동 재수집한다.
 2) 본문 정제 규칙
    - HTML 태그/각주 팝업(div id=D_*) 제거
    - 자음 각주 표기(ㄱ), ㄴ), ㄷ) …)와 단독 자음 제거
    - 상호참조(예: "호 11:1", "(창 1:1)", "1:1") 제거
    - 마침표(.)와 쉼표(,)를 제외한 특수문자 제거
 3) 장 단위로 기존 행을 지우고 다시 넣는다(멱등). 진행 상태는 JSON 으로 남겨 재개 가능.

사용법
  python3 scripts/crawl_bible_v2.py --version GAE --version-id 2
  python3 scripts/crawl_bible_v2.py --version SAE --version-id 3
  python3 scripts/crawl_bible_v2.py --version NIV --version-id 6
  옵션: --sleep 1.0  --book Gen  --retry 3  --fresh
"""
import argparse
import html
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request
from datetime import datetime

import pymysql

DB = dict(host="127.0.0.1", user="shaloman", password="123321", db="holylife", charset="utf8mb4")

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROGRESS_DIR = os.path.join(ROOT, "logs")
os.makedirs(PROGRESS_DIR, exist_ok=True)

UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")

# book_code -> (bskorea code, english name for biblegateway)
BOOK_META = {
    "Gen": ("gen", "Genesis"), "Ex": ("exo", "Exodus"), "Lev": ("lev", "Leviticus"),
    "Num": ("num", "Numbers"), "Deut": ("deu", "Deuteronomy"), "Josh": ("jos", "Joshua"),
    "Judg": ("jdg", "Judges"), "Ruth": ("rut", "Ruth"), "1Sam": ("1sa", "1 Samuel"),
    "2Sam": ("2sa", "2 Samuel"), "1Kgs": ("1ki", "1 Kings"), "2Kgs": ("2ki", "2 Kings"),
    "1Chr": ("1ch", "1 Chronicles"), "2Chr": ("2ch", "2 Chronicles"), "Ezra": ("ezr", "Ezra"),
    "Neh": ("neh", "Nehemiah"), "Esth": ("est", "Esther"), "Job": ("job", "Job"),
    "Ps": ("psa", "Psalms"), "Prov": ("pro", "Proverbs"), "Eccl": ("ecc", "Ecclesiastes"),
    "Song": ("sng", "Song of Solomon"), "Isa": ("isa", "Isaiah"), "Jer": ("jer", "Jeremiah"),
    "Lam": ("lam", "Lamentations"), "Ezek": ("ezk", "Ezekiel"), "Dan": ("dan", "Daniel"),
    "Hos": ("hos", "Hosea"), "Joel": ("jol", "Joel"), "Amos": ("amo", "Amos"),
    "Obad": ("oba", "Obadiah"), "Jonah": ("jnh", "Jonah"), "Mic": ("mic", "Micah"),
    "Nah": ("nam", "Nahum"), "Hab": ("hab", "Habakkuk"), "Zeph": ("zep", "Zephaniah"),
    "Hag": ("hag", "Haggai"), "Zech": ("zec", "Zechariah"), "Mal": ("mal", "Malachi"),
    "Matt": ("mat", "Matthew"), "Mark": ("mrk", "Mark"), "Luke": ("luk", "Luke"),
    "John": ("jhn", "John"), "Acts": ("act", "Acts"), "Rom": ("rom", "Romans"),
    "1Cor": ("1co", "1 Corinthians"), "2Cor": ("2co", "2 Corinthians"), "Gal": ("gal", "Galatians"),
    "Eph": ("eph", "Ephesians"), "Phil": ("php", "Philippians"), "Col": ("col", "Colossians"),
    "1Thess": ("1th", "1 Thessalonians"), "2Thess": ("2th", "2 Thessalonians"),
    "1Tim": ("1ti", "1 Timothy"), "2Tim": ("2ti", "2 Timothy"), "Titus": ("tit", "Titus"),
    "Phlm": ("phm", "Philemon"), "Heb": ("heb", "Hebrews"), "Jas": ("jas", "James"),
    "1Pet": ("1pe", "1 Peter"), "2Pet": ("2pe", "2 Peter"), "1John": ("1jn", "1 John"),
    "2John": ("2jn", "2 John"), "3John": ("3jn", "3 John"), "Jude": ("jud", "Jude"),
    "Rev": ("rev", "Revelation"),
}

CONSONANTS = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ"
# 자음 각주: "ㄱ)", "ㄴ)", 또는 단독 "ㄱ"
RE_CONSONANT_NOTE = re.compile(rf"[{CONSONANTS}]\s*\)")
RE_CONSONANT_ALONE = re.compile(rf"(?<![가-힣])[{CONSONANTS}](?![가-힣])")
# 상호참조: "호 11:1", "창 1:1", "(마 2:3)", "1:1"
RE_CROSSREF_KO = re.compile(r"[가-힣]{1,4}\s*\(?\s*\d+\s*:\s*\d+\s*\)?")
RE_CROSSREF_NUM = re.compile(r"\(?\s*\d+\s*:\s*\d+\s*\)?")
RE_FOOTNOTE_NUM = re.compile(r"\d+\s*\)")


def clean_text(raw: str) -> str:
    """본문 정제 — 태그/각주/자음표기/특수문자 제거."""
    t = raw
    # 숨은 각주 팝업 div 제거
    t = re.sub(r"<div id='D_[^']*'.*?</div>", " ", t, flags=re.S | re.I)
    t = re.sub(r'<div id="D_[^"]*".*?</div>', " ", t, flags=re.S | re.I)
    # 각주 링크/주석 span 제거
    t = re.sub(r"<a[^>]*class=['\"]?comment['\"]?[^>]*>.*?</a>", " ", t, flags=re.S | re.I)
    t = re.sub(r"<sup[^>]*>.*?</sup>", " ", t, flags=re.S | re.I)
    # 줄바꿈 태그는 공백, 나머지 인라인 태그는 붙여서 제거(단어가 끊기지 않게)
    t = re.sub(r"<br\s*/?>", " ", t, flags=re.I)
    t = re.sub(r"<[^>]+>", "", t)
    t = html.unescape(t)
    t = t.replace("&nbsp;", " ")

    # 자음 각주와 상호참조 제거 (특수문자 제거보다 먼저)
    t = RE_CONSONANT_NOTE.sub(" ", t)
    t = RE_CROSSREF_KO.sub(" ", t)
    t = RE_CROSSREF_NUM.sub(" ", t)
    t = RE_CONSONANT_ALONE.sub(" ", t)
    t = RE_FOOTNOTE_NUM.sub(" ", t)

    # 허용: 한글/영문/숫자/공백/마침표/쉼표
    t = re.sub(r"[^가-힣A-Za-z0-9\s.,]", " ", t)
    t = re.sub(r"\s+", " ", t).strip()
    # 문장부호 앞뒤 공백 정리
    t = re.sub(r"\s+([.,])", r"\1", t)
    return t


def http_get(url: str) -> str:
    req = urllib.request.Request(url, headers={
        "User-Agent": UA,
        "Accept": "text/html,application/xhtml+xml",
        "Accept-Language": "ko-KR,ko;q=0.9,en;q=0.8",
        "Referer": "https://www.bskorea.or.kr/" if "bskorea" in url else "https://www.biblegateway.com/",
    })
    with urllib.request.urlopen(req, timeout=40) as r:
        return r.read().decode("utf-8", errors="ignore")


def fetch_bskorea(book_code: str, chapter: int, version: str):
    code = BOOK_META[book_code][0]
    url = (f"https://www.bskorea.or.kr/bible/korbibReadpage.php"
           f"?book={code}&chap={chapter}&version={version}")
    page = http_get(url)
    # 절 번호 span 으로 분할 (마지막 절도 잡히도록 split 사용)
    # 절 번호는 "18-19" 처럼 범위로 표기되기도 한다(개역개정 합절).
    parts = re.split(r'<span class="number">(\d+)(?:-(\d+))?&nbsp;&nbsp;&nbsp;</span>', page)
    verses = []
    for i in range(1, len(parts), 3):
        num = int(parts[i])
        num_end = int(parts[i + 1]) if parts[i + 1] else num
        chunk = parts[i + 2]
        # 다음 절 span 이전까지만
        chunk = re.split(r'<span class="number">\d+', chunk)[0]
        # 본문 뒤에 붙는 페이지 UI(버튼/검색영역) 잘라내기
        chunk = re.split(r'<div|</td>|<script', chunk, maxsplit=1)[0]
        text = clean_text(chunk)
        if text:
            verses.append((num, text))
            if num_end > num:
                print(f"    · 합절 {num}-{num_end} → {num}절에 통합 저장", flush=True)
    return verses


def fetch_niv(book_code: str, chapter: int):
    """biblegateway NIV — 절별 text span 을 모아 가장 긴 본문을 채택한다.

    같은 절 번호 span 이 두 번 나오는 경우가 있다(소제목 h3 + 실제 본문).
    절 번호별로 가장 긴 텍스트를 쓰면 소제목이 자연히 걸러진다.
    """
    eng = BOOK_META[book_code][1]
    q = urllib.parse.quote(f"{eng} {chapter}")
    url = f"https://www.biblegateway.com/passage/?search={q}&version=NIV"
    page = http_get(url)
    body = page.split("passage-text", 1)[-1]

    marks = [(m.start(), int(m.group(1)))
             for m in re.finditer(r'class="text [A-Za-z0-9]+-\d+-(\d+)"', body)]
    best = {}
    for idx, (pos, num) in enumerate(marks):
        end = marks[idx + 1][0] if idx + 1 < len(marks) else len(body)
        chunk = body[pos:end]
        chunk = re.sub(r'^[^>]*>', '', chunk, count=1)
        chunk = re.split(r'<span id="en-NIV-\d+"', chunk)[0]
        chunk = re.sub(r"<h3.*?</h3>", " ", chunk, flags=re.S | re.I)
        chunk = re.sub(r"<sup class='crossreference'.*?</sup>", " ", chunk, flags=re.S | re.I)
        chunk = re.sub(r"<sup[^>]*>.*?</sup>", " ", chunk, flags=re.S | re.I)
        text = clean_text(chunk)
        text = re.sub(rf"^{num}\s+", "", text)
        text = re.sub(r"^\d+\s+", "", text)          # 장 번호(예: 5 ) 제거
        text = re.sub(r"\s+span\b.*$", "", text)     # 잔여 마크업 텍스트 제거
        if text and len(text) > len(best.get(num, "")):
            best[num] = text
    return sorted(best.items())


def load_ref(conn):
    with conn.cursor() as cur:
        cur.execute("SELECT book_order, book_code, book_name_kr, testament, chapter, verse_count "
                    "FROM bible_verse_ref ORDER BY book_order, chapter")
        return cur.fetchall()


def save_chapter(conn, version_id, book_code, book_name_kr, testament, chapter, verses):
    with conn.cursor() as cur:
        cur.execute("DELETE FROM bible_books WHERE version_id=%s AND book_code=%s AND chapter=%s",
                    (version_id, book_code, chapter))
        if verses:
            cur.executemany(
                "INSERT INTO bible_books (version_id, book_code, book_name_kr, book_name_en, testament, chapter, verse, content) "
                "VALUES (%s,%s,%s,%s,%s,%s,%s,%s)",
                [(version_id, book_code, book_name_kr, BOOK_META[book_code][1], testament,
                  chapter, v, t) for v, t in verses])
    conn.commit()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", required=True, choices=["GAE", "SAE", "NIV"])
    ap.add_argument("--version-id", type=int, required=True)
    ap.add_argument("--sleep", type=float, default=1.0)
    ap.add_argument("--book", default=None, help="특정 권만 (예: Gen)")
    ap.add_argument("--chapter", type=int, default=None, help="특정 장만 (재수집용)")
    ap.add_argument("--retry", type=int, default=3)
    ap.add_argument("--fresh", action="store_true", help="진행 상태 무시하고 처음부터")
    args = ap.parse_args()

    progress_path = os.path.join(PROGRESS_DIR, f"bible_crawl_{args.version}.json")
    done = set()
    if not args.fresh and os.path.exists(progress_path):
        with open(progress_path, encoding="utf-8") as f:
            done = set(json.load(f).get("done", []))

    # 특정 권/장만 재수집할 때는 진행 상태를 무시한다.
    if args.book or args.chapter:
        done = set()

    conn = pymysql.connect(**DB)
    ref = load_ref(conn)
    if args.book:
        ref = [r for r in ref if r[1] == args.book]
    if args.chapter:
        ref = [r for r in ref if r[4] == args.chapter]

    total = len(ref)
    filled = matched = 0
    mismatches = []

    def log(msg):
        print(f"[{datetime.now():%H:%M:%S}] {msg}", flush=True)

    log(f"start version={args.version} id={args.version_id} chapters={total} done={len(done)}")
    for order, code, name_kr, testament, chapter, expected in ref:
        key = f"{code}:{chapter}"
        if key in done:
            continue
        verses = []
        for attempt in range(1, args.retry + 1):
            try:
                verses = (fetch_niv(code, chapter) if args.version == "NIV"
                          else fetch_bskorea(code, chapter, args.version))
            except Exception as e:
                log(f"  ! {name_kr} {chapter}장 오류({attempt}): {e}")
                time.sleep(2 * attempt)
                continue
            if len(verses) >= expected:
                break
            time.sleep(1.2 * attempt)

        save_chapter(conn, args.version_id, code, name_kr, testament, chapter, verses)
        filled += len(verses)
        if len(verses) == expected:
            matched += 1
        else:
            mismatches.append((code, chapter, expected, len(verses)))
            log(f"  ~ {name_kr} {chapter}장: {len(verses)}/{expected}")
        done.add(key)
        if len(done) % 20 == 0:
            with open(progress_path, "w", encoding="utf-8") as f:
                json.dump({"done": sorted(done)}, f)
            log(f"progress {len(done)}/{total} verses={filled}")
        time.sleep(args.sleep)

    with open(progress_path, "w", encoding="utf-8") as f:
        json.dump({"done": sorted(done)}, f)

    log(f"done version={args.version} chapters={len(done)} matched={matched} mismatched={len(mismatches)} verses={filled}")
    if mismatches:
        log("mismatch sample: " + str(mismatches[:10]))
    conn.close()


if __name__ == "__main__":
    main()
