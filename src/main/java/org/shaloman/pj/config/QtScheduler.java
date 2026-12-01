package org.shaloman.pj.config;

import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.batch.core.job.Job;
import org.springframework.batch.core.job.parameters.JobParameters;
import org.springframework.batch.core.job.parameters.JobParametersBuilder;
import org.springframework.batch.core.launch.JobLauncher;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import java.time.LocalDate;
import java.time.ZoneId;

/**
 * 큐티 크롤링 배치 잡 스케줄러.
 * 매일 새벽 4시에 qtCrawlJob을 실행한다.
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class QtScheduler {

    private static final ZoneId SEOUL = ZoneId.of("Asia/Seoul");

    private final JobLauncher jobLauncher;
    private final Job qtCrawlJob;
    private final Job qtSumCrawlJob;

    /**
     * 매일 04:00에 Duranno 큐티 크롤링 배치 실행.
     * cron: 초 분 시 일 월 요일
     */
    @Scheduled(cron = "0 0 4 * * ?", zone = "Asia/Seoul")
    public void runQtCrawlJob() {
        try {
            String today = LocalDate.now(SEOUL).toString();
            JobParameters params = new JobParametersBuilder()
                    .addString("job.type", "duranno")
                    .addString("job.date", today)
                    // 매일 새 JobInstance 생성 (동일 파라미터 재실행 충돌 방지)
                    .addLong("run.id", System.currentTimeMillis())
                    .toJobParameters();
            log.info("QT 크롤링 배치 잡 시작 (Duranno) date={}", today);
            var execution = jobLauncher.run(qtCrawlJob, params);
            log.info("QT 크롤링 배치 잡 종료 (생명의 삶) status={}, date={}", execution.getStatus(), today);
        } catch (Exception e) {
            log.error("QT 크롤링 배치 잡 실패 (Duranno): {}", e.getMessage(), e);
        }
    }

    /**
     * 매일 04:05에 생명의삶(SUM) 큐티 크롤링 배치 실행.
     * Duranno 크롤링 5분 후 실행.
     */
    @Scheduled(cron = "0 5 4 * * ?", zone = "Asia/Seoul")
    public void runQtSumCrawlJob() {
        try {
            String today = LocalDate.now(SEOUL).toString();
            JobParameters params = new JobParametersBuilder()
                    .addString("job.type", "sum")
                    .addString("job.date", today)
                    // 매일 새 JobInstance 생성 (동일 파라미터 재실행 충돌 방지)
                    .addLong("run.id", System.currentTimeMillis())
                    .toJobParameters();
            log.info("QT 크롤링 배치 잡 시작 (SUM) date={}", today);
            var execution = jobLauncher.run(qtSumCrawlJob, params);
            log.info("QT 크롤링 배치 잡 종료 (매일성경) status={}, date={}", execution.getStatus(), today);
        } catch (Exception e) {
            log.error("QT 크롤링 배치 잡 실패 (SUM): {}", e.getMessage(), e);
        }
    }
}
