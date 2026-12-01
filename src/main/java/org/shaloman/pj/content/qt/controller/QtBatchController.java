package org.shaloman.pj.content.qt.controller;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.batch.core.job.Job;
import org.springframework.batch.core.job.parameters.JobParameters;
import org.springframework.batch.core.job.parameters.JobParametersBuilder;
import org.springframework.batch.core.launch.JobLauncher;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.sql.Timestamp;
import java.util.List;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * QT 크롤링 배치 수동 실행 API (운영/관리용).
 * 스케줄러가 실패했거나 누락된 날짜를 보충할 때 사용한다.
 */
@Slf4j
@RestController
@RequestMapping("/api/qt")
@RequiredArgsConstructor
@Tag(name = "QT 배치", description = "QT 크롤링 배치 수동 실행 API")
public class QtBatchController {

    private final JobLauncher jobLauncher;
    private final Job qtCrawlJob;
    private final Job qtSumCrawlJob;
    private final JdbcTemplate jdbcTemplate;
    private final org.shaloman.pj.content.qt.mapper.QtDailyMapper qtDailyMapper;

    private static final ZoneId SEOUL = ZoneId.of("Asia/Seoul");

    public record DailySourceStatus(
            String source,
            String displayName,
            boolean saved,
            String title,
            String bibleRef,
            Integer bibleTextLength,
            LocalDateTime createdAt) {}

    public record BatchExecutionHistory(
            Long executionId,
            String jobName,
            String source,
            LocalDate jobDate,
            String status,
            String exitCode,
            String exitMessage,
            LocalDateTime createTime,
            LocalDateTime startTime,
            LocalDateTime endTime) {}

    public record BatchMonitorResponse(
            LocalDate date,
            String timeZone,
            List<DailySourceStatus> dailyResults,
            List<BatchExecutionHistory> executions) {}

    @GetMapping("/batch/monitor")
    @Operation(summary = "QT 배치 모니터링", description = "선택 날짜의 QT 저장 결과와 Spring Batch 실행 이력을 조회한다.")
    public ResponseEntity<BatchMonitorResponse> monitor(@RequestParam(required = false) LocalDate date) {
        LocalDate targetDate = date != null ? date : LocalDate.now(SEOUL);
        var duranno = qtDailyMapper.findByDateAndSource(targetDate, "duranno");
        var sum = qtDailyMapper.findByDateAndSource(targetDate, "sum");

        List<BatchExecutionHistory> executions = jdbcTemplate.query("""
                SELECT E.JOB_EXECUTION_ID AS execution_id,
                       I.JOB_NAME AS job_name,
                       (SELECT P.PARAMETER_VALUE FROM BATCH_JOB_EXECUTION_PARAMS P
                        WHERE P.JOB_EXECUTION_ID = E.JOB_EXECUTION_ID AND P.PARAMETER_NAME = 'job.type' LIMIT 1) AS job_type,
                       (SELECT P.PARAMETER_VALUE FROM BATCH_JOB_EXECUTION_PARAMS P
                        WHERE P.JOB_EXECUTION_ID = E.JOB_EXECUTION_ID AND P.PARAMETER_NAME = 'job.date' LIMIT 1) AS job_date,
                       E.STATUS AS status, E.EXIT_CODE AS exit_code,
                       LEFT(E.EXIT_MESSAGE, 1000) AS exit_message,
                       E.CREATE_TIME AS create_time, E.START_TIME AS start_time, E.END_TIME AS end_time
                FROM BATCH_JOB_EXECUTION E
                JOIN BATCH_JOB_INSTANCE I ON I.JOB_INSTANCE_ID = E.JOB_INSTANCE_ID
                WHERE I.JOB_NAME IN ('qtCrawlJob', 'qtSumCrawlJob')
                  AND EXISTS (
                      SELECT 1 FROM BATCH_JOB_EXECUTION_PARAMS D
                      WHERE D.JOB_EXECUTION_ID = E.JOB_EXECUTION_ID
                        AND D.PARAMETER_NAME = 'job.date' AND D.PARAMETER_VALUE = ?
                  )
                ORDER BY E.CREATE_TIME DESC
                LIMIT 100
                """, (rs, rowNum) -> new BatchExecutionHistory(
                rs.getLong("execution_id"),
                rs.getString("job_name"),
                rs.getString("job_type"),
                LocalDate.parse(rs.getString("job_date")),
                rs.getString("status"),
                rs.getString("exit_code"),
                rs.getString("exit_message"),
                toLocalDateTime(rs.getTimestamp("create_time")),
                toLocalDateTime(rs.getTimestamp("start_time")),
                toLocalDateTime(rs.getTimestamp("end_time"))), targetDate.toString());

        return ResponseEntity.ok(new BatchMonitorResponse(
                targetDate,
                SEOUL.getId(),
                List.of(toDailyStatus("duranno", "생명의 삶", duranno), toDailyStatus("sum", "매일성경", sum)),
                executions));
    }

    private DailySourceStatus toDailyStatus(String source, String displayName,
            org.shaloman.pj.content.qt.domain.QtDaily data) {
        boolean saved = data != null && data.getTitle() != null && !data.getTitle().isBlank()
                && data.getBibleRef() != null && !data.getBibleRef().isBlank()
                && data.getBibleText() != null && !data.getBibleText().isBlank();
        return new DailySourceStatus(source, displayName, saved,
                data != null ? data.getTitle() : null,
                data != null ? data.getBibleRef() : null,
                data != null && data.getBibleText() != null ? data.getBibleText().length() : 0,
                data != null ? data.getCreatedAt() : null);
    }

    private static LocalDateTime toLocalDateTime(Timestamp timestamp) {
        return timestamp != null ? timestamp.toLocalDateTime() : null;
    }

    /**
     * QT 크롤링 배치를 수동 실행한다.
     *
     * @param source duranno | sum | all (기본 all)
     * @param date   크롤링 날짜 (yyyy-MM-dd, 생략 시 오늘)
     */
    @PostMapping("/crawl")
    @Operation(summary = "QT 크롤링 수동 실행",
            description = "duranno/sum/all 소스를 지정해 크롤링 배치를 즉시 실행한다. date 생략 시 오늘 날짜.")
    public ResponseEntity<Map<String, Object>> crawl(
            @RequestParam(defaultValue = "all") String source,
            @RequestParam(required = false) String date) {
        return ResponseEntity.ok(run(source, date));
    }

    /** GET 방식도 지원 (브라우저/curl 테스트 편의) */
    @GetMapping("/crawl")
    @Operation(summary = "QT 크롤링 수동 실행 (GET)")
    public ResponseEntity<Map<String, Object>> crawlGet(
            @RequestParam(defaultValue = "all") String source,
            @RequestParam(required = false) String date) {
        return ResponseEntity.ok(run(source, date));
    }

    private Map<String, Object> run(String source, String date) {
        String normalizedSource = source == null ? "all" : source.toLowerCase();
        if (!List.of("duranno", "sum", "all").contains(normalizedSource)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "source는 duranno, sum, all 중 하나여야 합니다.");
        }
        LocalDate requestedDate;
        try {
            requestedDate = date == null || date.isBlank() ? LocalDate.now(SEOUL) : LocalDate.parse(date);
        } catch (java.time.DateTimeException e) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "date는 yyyy-MM-dd 형식이어야 합니다.");
        }
        if (("sum".equals(normalizedSource) || "all".equals(normalizedSource))
                && !requestedDate.equals(LocalDate.now(SEOUL))) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "매일성경 크롤러는 현재 오늘의 본문만 가져올 수 있습니다. 오늘 날짜를 선택해주세요.");
        }
        String targetDate = requestedDate.toString();
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("date", targetDate);
        result.put("source", normalizedSource);

        try {
            if ("duranno".equals(normalizedSource) || "all".equals(normalizedSource)) {
                JobParameters params = new JobParametersBuilder()
                        .addString("job.type", "duranno")
                        .addString("job.date", targetDate)
                        .addLong("run.id", System.currentTimeMillis())
                        .toJobParameters();
                var exec = jobLauncher.run(qtCrawlJob, params);
                result.put("duranno", exec.getStatus().name());
                result.put("durannoExecutionId", exec.getId());
            }
            if ("sum".equals(normalizedSource) || "all".equals(normalizedSource)) {
                JobParameters params = new JobParametersBuilder()
                        .addString("job.type", "sum")
                        .addString("job.date", targetDate)
                        .addLong("run.id", System.currentTimeMillis() + 1)
                        .toJobParameters();
                var exec = jobLauncher.run(qtSumCrawlJob, params);
                result.put("sum", exec.getStatus().name());
                result.put("sumExecutionId", exec.getId());
            }
            log.info("QT 수동 크롤링 실행: date={}, source={}, result={}", targetDate, normalizedSource, result);
        } catch (Exception e) {
            log.error("QT 수동 크롤링 실패: date={}, source={}", targetDate, normalizedSource, e);
            result.put("error", e.getMessage());
        }
        return result;
    }
}
