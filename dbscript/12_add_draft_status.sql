-- =============================================================
-- 12. 임시저장(DRAFT) 상태 컬럼 추가
--   - qts, reading_notes 에 status 컬럼 추가 (기존 데이터는 PUBLISHED)
--   - sermons 는 이미 status 컬럼을 가지고 있다 (기본값 없음 → 코드에서 설정)
-- 이미 적용된 DB에서는 재실행해도 안전하도록 information_schema 로 존재 여부를 확인한다.
-- =============================================================

SET @has_qts_status = (
  SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'qts' AND COLUMN_NAME = 'status'
);
SET @ddl = IF(@has_qts_status = 0,
  'ALTER TABLE `qts` ADD COLUMN `status` VARCHAR(20) NOT NULL DEFAULT ''PUBLISHED'' COMMENT ''문서 상태 (DRAFT/PUBLISHED)'' AFTER `visibility`',
  'SELECT 1');
PREPARE stmt FROM @ddl; EXECUTE stmt; DEALLOCATE PREPARE stmt;

SET @has_reading_status = (
  SELECT COUNT(*) FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'reading_notes' AND COLUMN_NAME = 'status'
);
SET @ddl = IF(@has_reading_status = 0,
  'ALTER TABLE `reading_notes` ADD COLUMN `status` VARCHAR(20) NOT NULL DEFAULT ''PUBLISHED'' COMMENT ''문서 상태 (DRAFT/PUBLISHED)'' AFTER `impression`',
  'SELECT 1');
PREPARE stmt FROM @ddl; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- 기존 행 보정
UPDATE `qts` SET `status` = 'PUBLISHED' WHERE `status` IS NULL OR `status` = '';
UPDATE `reading_notes` SET `status` = 'PUBLISHED' WHERE `status` IS NULL OR `status` = '';
