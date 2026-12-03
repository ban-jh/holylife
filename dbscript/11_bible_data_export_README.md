# 11_bible_data_export.sql.gz — 성경 본문 이전용 덤프

holylife의 **성경 본문 3역본**을 다른 서버로 이전할 때 사용하는 TRUNCATE + INSERT 덤프입니다.

## 포함 테이블

| 테이블 | 건수 | 설명 |
|--------|------|------|
| `bible_versions` | 6 | 역본 마스터(개역한글·개역개정·표준새번역·현대인성경·KJV·NIV) |
| `bible_books` | **93,256** | 본문 (개역개정 31,088 · 표준새번역 31,082 · NIV 31,086) |
| `bible_verse_ref` | 1,189 | 장별 절수 기준표(66권 / 31,103절 기준) |

## 복원 절차

```bash
gunzip -c dbscript/11_bible_data_export.sql.gz \
  | mysql --default-character-set=utf8mb4 -u <user> -p holylife
```

기존 본문은 TRUNCATE 후 삽입됩니다. 스키마는 `dbscript/00_README.md` 의 실행 순서(02~09)로 먼저 생성되어 있어야 합니다.

## 확인

```sql
SELECT version_id, COUNT(*) FROM bible_books GROUP BY version_id;
-- 2: 31,088 / 3: 31,082 / 6: 31,086

SELECT COUNT(*) FROM bible_verse_ref;   -- 1,189
SELECT COUNT(*) FROM bible_versions;    -- 6
```

## 본문 정제 상태

- 각주 팝업/번호, 자음 각주(`ㄱ)`, `ㄴ)`), 상호참조(`호 11:1`, `1:1`) 제거
- NIV는 holybible.or.kr 에서 수집하며 **주석은 수집하지 않음**
- **마침표(.)·쉼표(,) 외 특수문자 제거**
- 품질 검사 위반 0건

## 기준표와의 차이

| 버전 | 절수 | 차이 | 원인 |
|------|------|------|------|
| 개역개정 | 31,088 | -15 | 합절 15개(예: 시편 92:1-3) |
| 표준새번역 | 31,082 | -21 | 합절 23개 + 분절 2개 |
| NIV | 31,086 | -17 | 사본학적 생략 16절 + 표기 차이 3건 |

상세: [`docs/성경크롤링.md`](../docs/성경크롤링.md)

## 파일 크기

평문 18.6MB → gzip **4.9MB**
