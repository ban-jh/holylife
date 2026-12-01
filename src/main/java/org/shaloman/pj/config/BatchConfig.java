package org.shaloman.pj.config;

import lombok.extern.slf4j.Slf4j;
import org.shaloman.pj.content.qt.domain.QtDaily;
import org.shaloman.pj.content.qt.mapper.QtDailyMapper;
import org.shaloman.pj.content.qt.service.QtCrawlService;
import org.springframework.batch.core.job.Job;
import org.springframework.batch.core.step.Step;
import org.springframework.batch.core.job.builder.JobBuilder;
import org.springframework.batch.core.repository.JobRepository;
import org.springframework.batch.core.repository.support.JobRepositoryFactoryBean;
import org.springframework.batch.core.step.builder.StepBuilder;
import org.springframework.batch.core.step.tasklet.Tasklet;
import org.springframework.batch.infrastructure.repeat.RepeatStatus;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Primary;
import org.springframework.transaction.PlatformTransactionManager;

import javax.sql.DataSource;
import java.time.LocalDate;
import java.time.ZoneId;

/**
 * Spring Batch 설정 (Spring Batch 5.x/6.x API).
 * 큐티 크롤링 Job과 Step을 정의한다.
 */
@Slf4j
@Configuration
public class BatchConfig {

    private static final ZoneId SEOUL = ZoneId.of("Asia/Seoul");

    /**
     * JDBC 기반 JobRepository (배치 메타데이터를 DB에 영속화).
     * Spring Batch 6 기본값은 Resourceless(인메모리) 저장소라
     * 실행 이력이 남지 않고 JobInstance 판별도 부정확해진다.
     */
    @Bean
    @Primary
    public JobRepository jdbcJobRepository(DataSource dataSource,
                                           PlatformTransactionManager transactionManager) throws Exception {
        JobRepositoryFactoryBean factory = new JobRepositoryFactoryBean();
        factory.setDataSource(dataSource);
        factory.setTransactionManager(transactionManager);
        factory.setDatabaseType("MARIADB");
        factory.afterPropertiesSet();
        return factory.getObject();
    }

    @Bean
    public Job qtCrawlJob(JobRepository jobRepository, Step qtCrawlStep) {
        return new JobBuilder("qtCrawlJob", jobRepository)
                .start(qtCrawlStep)
                .build();
    }

    @Bean
    public Step qtCrawlStep(JobRepository jobRepository,
                            PlatformTransactionManager transactionManager,
                            Tasklet qtCrawlTasklet) {
        return new StepBuilder("qtCrawlStep", jobRepository)
                .tasklet(qtCrawlTasklet, transactionManager)
                .build();
    }

    @Bean
    public Tasklet qtCrawlTasklet(QtCrawlService qtCrawlService,
                                  QtDailyMapper qtDailyMapper) {
        return (contribution, chunkContext) -> {
            LocalDate today = jobDate(chunkContext);
            log.info("Batch tasklet 실행: 생명의 삶 QT 크롤링 날짜={}", today);

            QtDaily qt = qtCrawlService.crawlQt(today);
            if (isComplete(qt)) {
                int rows = qtDailyMapper.upsert(qt);
                log.info("Batch tasklet 완료: upsert {}행, date={}", rows, today);
            } else {
                throw new IllegalStateException("생명의 삶 QT 결과에 제목, 본문 참조 또는 성경 본문이 없습니다. date=" + today);
            }
            return RepeatStatus.FINISHED;
        };
    }

    // ==================== 매일성경 (SUM) 큐티 크롤링 ====================

    @Bean
    public Job qtSumCrawlJob(JobRepository jobRepository, Step qtSumCrawlStep) {
        return new JobBuilder("qtSumCrawlJob", jobRepository)
                .start(qtSumCrawlStep)
                .build();
    }

    @Bean
    public Step qtSumCrawlStep(JobRepository jobRepository,
                               PlatformTransactionManager transactionManager,
                               Tasklet qtSumCrawlTasklet) {
        return new StepBuilder("qtSumCrawlStep", jobRepository)
                .tasklet(qtSumCrawlTasklet, transactionManager)
                .build();
    }

    @Bean
    public Tasklet qtSumCrawlTasklet(QtCrawlService qtCrawlService,
                                     QtDailyMapper qtDailyMapper) {
        return (contribution, chunkContext) -> {
            LocalDate today = jobDate(chunkContext);
            log.info("Batch tasklet 실행: 매일성경 QT 크롤링 날짜={}", today);

            QtDaily qt = qtCrawlService.crawlSum(today);
            if (isComplete(qt)) {
                int rows = qtDailyMapper.upsert(qt);
                log.info("Batch tasklet 완료: 매일성경 upsert {}행, date={}", rows, today);
            } else {
                throw new IllegalStateException("매일성경 QT 결과에 제목, 본문 참조 또는 성경 본문이 없습니다. date=" + today);
            }
            return RepeatStatus.FINISHED;
        };
    }

    private LocalDate jobDate(org.springframework.batch.core.scope.context.ChunkContext chunkContext) {
        Object date = chunkContext.getStepContext().getJobParameters().get("job.date");
        return date != null ? LocalDate.parse(date.toString()) : LocalDate.now(SEOUL);
    }

    private boolean isComplete(QtDaily qt) {
        return qt != null
                && qt.getTitle() != null && !qt.getTitle().isBlank()
                && qt.getBibleRef() != null && !qt.getBibleRef().isBlank()
                && qt.getBibleText() != null && !qt.getBibleText().isBlank();
    }
}
