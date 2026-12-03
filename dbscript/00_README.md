# holylife DB 스크립트

> 최종 갱신: 2026-12-03 · 대상 DB: `holylife` (MariaDB 10.11, utf8mb4)
> 운영 DB와 **테이블 32개 · 컬럼/인덱스 전체 일치** 검증 완료 (`information_schema` 대조)

## 실행 순서

| 순서 | 파일 | 내용 |
|:---:|------|------|
| 0 | [`00_README.md`](00_README.md) | 이 문서 |
| 1 | [`01_schema_drop.sql`](01_schema_drop.sql) | 기존 객체 삭제 (**신규 설치 시 선택**) |
| 2 | [`02_schema_system.sql`](02_schema_system.sql) | 시스템 7개 — users, roles, user_roles, menus, permissions, group_codes, common_codes |
| 3 | [`03_schema_content.sql`](03_schema_content.sql) | 콘텐츠 13개 — 설교/QT/독서/P.B.S/태그/참고자료 |
| 4 | [`04_schema_bible.sql`](04_schema_bible.sql) | 성경 2개 — bible_versions, bible_books |
| 5 | [`05_schema_batch.sql`](05_schema_batch.sql) | Spring Batch 6 메타 6개 + 네이티브 SEQUENCE 3개 |
| 6 | [`06_seed_data.sql`](06_seed_data.sql) | 초기 데이터 — 관리자, 역할, 권한, 메뉴, 공통코드, 성경 버전 |
| 7 | [`07_indexes.sql`](07_indexes.sql) | 추가 인덱스 (**선택**, 기본은 주석 상태) |
| 8 | [`08_batch_monitor.sql`](08_batch_monitor.sql) | 배치 모니터 메뉴 + SYS_ADMIN 권한 (기존 DB 1회) |
| 9 | [`09_bible_verse_ref.sql`](09_bible_verse_ref.sql) | 성경 기준표 `bible_verse_ref` (66권 1,189장 / 31,103절) |

```bash
mysql -u <user> -p -e "CREATE DATABASE IF NOT EXISTS holylife CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
for f in 02_schema_system.sql 03_schema_content.sql 04_schema_bible.sql 05_schema_batch.sql \
         06_seed_data.sql 07_indexes.sql 08_batch_monitor.sql 09_bible_verse_ref.sql; do
  mysql --default-character-set=utf8mb4 -u <user> -p holylife < "dbscript/$f"
done
```

> `01_schema_drop.sql` 은 기존 객체를 삭제하므로 **빈 DB에서만** 실행합니다.

## 데이터 이전 덤프

| 파일 | 내용 | 크기 |
|------|------|-----:|
| [`10_data_export.sql.gz`](10_data_export.sql.gz) (+[README](10_data_export_README.md)) | 업무 20개 테이블 — 계정·권한, 시스템, 설교, QT, 독서, P.B.S | 52KB |
| [`11_bible_data_export.sql.gz`](11_bible_data_export.sql.gz) (+[README](11_bible_data_export_README.md)) | 성경 3역본 93,256절 + 기준표 1,189장 | 4.7MB |

```bash
gunzip -c dbscript/10_data_export.sql.gz | mysql --default-character-set=utf8mb4 -u <user> -p holylife
gunzip -c dbscript/11_bible_data_export.sql.gz | mysql --default-character-set=utf8mb4 -u <user> -p holylife
```

복원은 `TRUNCATE` 후 `INSERT` 방식이며, Spring Batch 메타 9개 테이블은 덤프에서 제외됩니다(앱이 재생성).

## 마이그레이션 이력

[`migrations/`](migrations/) — 운영 DB에 **이미 적용된** 일회성 스크립트입니다. 신규 설치는 실행하지 않습니다.

| 파일 | 내용 |
|------|------|
| `2026-12-02_01_fix_batch_sequences.sql` | Spring Batch 6 시퀀스 재생성(기존 이력 유지) |
| `2026-12-02_02_fix_batch_params_identifying.sql` | `IDENTIFYING_CHAR` → `IDENTIFYING` 컬럼명 변경 |

## 검증 상태

| 항목 | 값 |
|------|-----|
| 테이블 | 32개 (비즈니스 23 + Batch 메타 6 + 시퀀스 3) |
| 컬럼·인덱스 | 운영 DB와 차이 0건 |
| 데이터 | users 6 · sermons 2 · qt_daily 42 · reading_notes 3 · pbs_page 8 · bible_books 93,256 · bible_verse_ref 1,189 |
| 복원 테스트 | 임시 DB(`hl_data_test`)에서 스키마 + 두 덤프 적재 후 전 항목 일치 |

## 참고

- Spring Batch 6는 테이블 기반 시퀀스(`BATCH_JOB_SEQ`)를 사용하지 않습니다. 반드시 `05_schema_batch.sql` 의 `CREATE SEQUENCE` 문을 사용하세요.
- 스키마를 변경하면 이 문서의 실행 순서·검증 상태와 [../docs/erd.md](../docs/erd.md)를 함께 갱신합니다.
