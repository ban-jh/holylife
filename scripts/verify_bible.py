#!/usr/bin/env python3
"""성경 크롤링 결과를 bible_verse_ref 기준표와 대조한다.

사용법:
  python3 scripts/verify_bible.py            # 전체 버전
  python3 scripts/verify_bible.py 2 3 6      # 지정 버전
"""
import sys
import pymysql

DB = dict(host="127.0.0.1", user="shaloman", password="123321", database="holylife", charset="utf8mb4")


def main():
    ids = [int(x) for x in sys.argv[1:]] or None
    conn = pymysql.connect(**DB)
    with conn.cursor() as cur:
        cur.execute("SELECT version_id, version_name FROM bible_versions ORDER BY version_id")
        versions = [(v, n) for v, n in cur.fetchall() if ids is None or v in ids]
        cur.execute("SELECT SUM(verse_count) FROM bible_verse_ref")
        expected_total = cur.fetchone()[0]

        for vid, name in versions:
            cur.execute("SELECT COUNT(*) FROM bible_books WHERE version_id=%s", (vid,))
            total = cur.fetchone()[0]
            cur.execute("""
                SELECT COUNT(*) FROM (
                  SELECT r.book_code, r.chapter
                  FROM bible_verse_ref r
                  LEFT JOIN bible_books b
                    ON b.version_id=%s AND b.book_code=r.book_code AND b.chapter=r.chapter
                  GROUP BY r.book_code, r.chapter, r.verse_count
                  HAVING COUNT(b.verse) <> r.verse_count
                ) t
            """, (vid,))
            bad_chapters = cur.fetchone()[0]
            print(f"[{vid}] {name}: {total:,}절 / 기준 {expected_total:,} "
                  f"(차이 {total-expected_total:+,}) · 불일치 장 {bad_chapters}")

            if bad_chapters:
                cur.execute("""
                  SELECT r.book_name_kr, r.chapter, r.verse_count, COUNT(b.verse)
                  FROM bible_verse_ref r
                  LEFT JOIN bible_books b
                    ON b.version_id=%s AND b.book_code=r.book_code AND b.chapter=r.chapter
                  GROUP BY r.book_code, r.book_name_kr, r.chapter, r.verse_count
                  HAVING COUNT(b.verse) <> r.verse_count
                  ORDER BY r.book_order, r.chapter
                """, (vid,))
                for kr, ch, exp, act in cur.fetchall():
                    print(f"    - {kr} {ch}장: {act}/{exp}")
    conn.close()


if __name__ == "__main__":
    main()
