-- =============================================================
-- 13. 본문 컬럼 MEDIUMTEXT 확장
--   손글씨/이미지를 base64 로 본문에 넣던 기존 데이터와
--   긴 본문도 저장할 수 있도록 TEXT(64KB) → MEDIUMTEXT(16MB) 로 확장한다.
--   (신규 이미지는 uploads/{category}/yyyy/MM/dd 에 저장하고 URL 만 본문에 기록)
-- =============================================================
ALTER TABLE `sermons`        MODIFY COLUMN `content`   MEDIUMTEXT DEFAULT NULL COMMENT '설교 내용 (이미지는 URL로 저장)';
ALTER TABLE `qts`            MODIFY COLUMN `content`   MEDIUMTEXT DEFAULT NULL COMMENT 'QT 묵상 내용 (이미지는 URL로 저장)';
ALTER TABLE `reading_notes`  MODIFY COLUMN `summary`   MEDIUMTEXT DEFAULT NULL COMMENT '책 요약';
ALTER TABLE `reading_notes`  MODIFY COLUMN `impression` MEDIUMTEXT DEFAULT NULL COMMENT '감상/소감';
