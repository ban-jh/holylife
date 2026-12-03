# 10_data_export.sql.gz — holylife 업무 데이터 이전용 덤프

holylife(Faith Pathway)의 **현재 운영 데이터를 다른 서버로 이전**할 때 사용하는 TRUNCATE + INSERT 덤프입니다.

## 포함 테이블 (업무 20개)

| 구분 | 테이블 |
|------|--------|
| 계정·권한 | `users`, `roles`, `user_roles`, `permissions` |
| 시스템 | `menus`, `group_codes`, `common_codes` |
| 설교 | `sermons`, `sermon_tags` |
| QT·독서 | `qts`, `qt_daily`, `qt_tags`, `reading_notes` |
| P.B.S | `pbs_folder`, `pbs_page`, `pbs_page_section`, `pbs_reference`, `pbs_tag_map` |
| 태그·자료 | `tags`, `reference_resources` |

**제외**
- 성경 3역본(`bible_versions`, `bible_books`, `bible_verse_ref`) → [`11_bible_data_export.sql.gz`](11_bible_data_export.sql.gz)
- Spring Batch 메타 9개(`BATCH_*`) → `05_schema_batch.sql` 로 재생성

## 복원 절차

1) 스키마 생성 (대상 DB가 비어 있는 경우)

```bash
mysql -u <user> -p -e "CREATE DATABASE IF NOT EXISTS holylife CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
for f in 02_schema_system.sql 03_schema_content.sql 04_schema_bible.sql 05_schema_batch.sql \
         06_seed_data.sql 07_indexes.sql 08_batch_monitor.sql 09_bible_verse_ref.sql; do
  mysql --default-character-set=utf8mb4 -u <user> -p holylife < "dbscript/$f"
done
```

> `01_schema_drop.sql` 은 기존 객체를 삭제하므로 **빈 DB에서만** 실행하세요.

2) 데이터 적재 (기존 데이터는 TRUNCATE 후 삽입)

```bash
gunzip -c dbscript/10_data_export.sql.gz \
  | mysql --default-character-set=utf8mb4 -u <user> -p holylife
```

3) 확인

```sql
SELECT COUNT(*) FROM users;         -- 6
SELECT COUNT(*) FROM sermons;       -- 2
SELECT COUNT(*) FROM qt_daily;      -- 42
SELECT COUNT(*) FROM reading_notes; -- 3
SELECT COUNT(*) FROM pbs_page;      -- 8
```

## 덤프 시점

- 생성: 2026-12-03 (Asia/Seoul)
- `--single-transaction` 으로 일관된 스냅샷
- users 6 · sermons 2 · qt_daily 42 · reading_notes 3 · pbs_page 8
- 임시 DB(`hl_data_test`)에 스키마 + 두 덤프를 적재해 전 항목 일치 확인
- 관리자 계정: `admin@holylife.local` (비밀번호 해시 포함 — 이전 후 변경 권장)

## 파일 크기

평문 172KB → gzip **52KB**
