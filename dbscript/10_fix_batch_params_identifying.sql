-- Spring Batch 6 expects BATCH_JOB_EXECUTION_PARAMS.IDENTIFYING.
-- Run against the application database. This renames the legacy column in place,
-- preserving the existing parameter values.
SET @has_legacy_column = (
  SELECT COUNT(*)
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE()
    AND TABLE_NAME = 'BATCH_JOB_EXECUTION_PARAMS'
    AND COLUMN_NAME = 'IDENTIFYING_CHAR'
);
SET @has_expected_column = (
  SELECT COUNT(*)
  FROM information_schema.COLUMNS
  WHERE TABLE_SCHEMA = DATABASE()
    AND TABLE_NAME = 'BATCH_JOB_EXECUTION_PARAMS'
    AND COLUMN_NAME = 'IDENTIFYING'
);
SET @batch_ddl = IF(
  @has_legacy_column = 1 AND @has_expected_column = 0,
  'ALTER TABLE `BATCH_JOB_EXECUTION_PARAMS` CHANGE COLUMN `IDENTIFYING_CHAR` `IDENTIFYING` CHAR(1) NOT NULL',
  'SELECT 1'
);
PREPARE batch_stmt FROM @batch_ddl;
EXECUTE batch_stmt;
DEALLOCATE PREPARE batch_stmt;

-- Confirm the column expected by Spring Batch is present.
SHOW COLUMNS FROM `BATCH_JOB_EXECUTION_PARAMS` LIKE 'IDENTIFYING';
