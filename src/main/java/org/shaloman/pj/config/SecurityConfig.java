package org.shaloman.pj.config;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configuration.EnableWebSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.UsernamePasswordAuthenticationFilter;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.CorsConfigurationSource;
import org.springframework.web.cors.UrlBasedCorsConfigurationSource;

import java.util.List;

/**
 * Spring Security 설정.
 * - CSRF 비활성화 (REST API)
 * - 세션 무상태 (STATELESS)
 * - JWT 필터를 UsernamePasswordAuthenticationFilter 이전에 추가
 * - 공개 엔드포인트: 로그인, Swagger(dev만), 정적 리소스
 */
@Configuration
@EnableWebSecurity
public class SecurityConfig {

    private final JwtAuthenticationFilter jwtAuthenticationFilter;

    @Value("${spring.profiles.active:default}")
    private String activeProfile;

    /** 추가 허용 origin(콤마 구분). 도메인 추가 시 재빌드 없이 환경변수로 넣을 수 있다. */
    @Value("${app.cors.allowed-origin-patterns:}")
    private String extraOriginPatterns;

    public SecurityConfig(JwtAuthenticationFilter jwtAuthenticationFilter) {
        this.jwtAuthenticationFilter = jwtAuthenticationFilter;
    }

    @Bean
    public SecurityFilterChain securityFilterChain(HttpSecurity http) throws Exception {
        http
            .csrf(csrf -> csrf.disable())
            .cors(cors -> cors.configurationSource(corsConfigurationSource()))
            .sessionManagement(session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .authorizeHttpRequests(auth -> {
                // CORS 사전 요청(Preflight)은 인증 없이 통과
                auth.requestMatchers(HttpMethod.OPTIONS, "/**").permitAll();
                // 공개 엔드포인트
                auth.requestMatchers("/api/auth/login").permitAll();
                // 회원가입(POST /api/users)은 인증 필요 — 관리자만 사용자 등록 (취약점 #6)
                // Swagger UI 접근 허용 (운영 환경 포함)
                auth.requestMatchers("/swagger-ui/**").permitAll();
                auth.requestMatchers("/swagger-ui.html").permitAll();
                auth.requestMatchers("/v3/api-docs/**").permitAll();
                auth.requestMatchers("/uploads/**").permitAll();
                // PBS API — 공개 접근 허용 (Confluence 스타일 콘텐츠)
                auth.requestMatchers("/api/pbs/**").permitAll();
                // 나머지 /api/** 는 인증 필요
                auth.requestMatchers("/api/**").authenticated();
                // 그 외 모든 요청 허용
                auth.anyRequest().permitAll();
            })
            .addFilterBefore(jwtAuthenticationFilter, UsernamePasswordAuthenticationFilter.class)
            .addFilterAfter(new RoleAuthorizationFilter(), JwtAuthenticationFilter.class);

        return http.build();
    }

    @Bean
    public CorsConfigurationSource corsConfigurationSource() {
        CorsConfiguration config = new CorsConfiguration();
        // 취약점 #2: CORS 제한 — 특정 origin만 허용
        java.util.List<String> patterns = new java.util.ArrayList<>(List.of(
            // 웹 (Nginx / Vite)
            "http://localhost",
            "http://localhost:80",
            "http://localhost:38080",
            "http://127.0.0.1:38080",
            "http://61.77.22.117:38080",
            "http://123.143.232.180",
            "http://123.143.232.180:38080",
            "http://192.168.2.15",
            "http://192.168.2.15:38080",
            // 서비스 도메인
            "http://holylife.org",
            "http://holylife.org:38080",
            "http://www.holylife.org",
            "http://www.holylife.org:38080",
            "https://holylife.org",
            "https://holylife.org:38080",
            "https://www.holylife.org",
            "http://*.holylife.org",
            "https://*.holylife.org",
            // 모바일 앱 (Capacitor WebView)
            //  - Android: https://localhost (Capacitor 6+ 기본 androidScheme)
            //  - iOS: capacitor://localhost
            //  - 구버전/Ionic: ionic://localhost
            "https://localhost",
            "https://localhost:38080",
            "capacitor://localhost",
            "ionic://localhost"
        ));

        // 환경변수/프로퍼티로 추가 origin 주입 (예: APP_CORS_EXTRA=http://new.domain)
        if (extraOriginPatterns != null && !extraOriginPatterns.isBlank()) {
            for (String origin : extraOriginPatterns.split(",")) {
                String trimmed = origin.trim();
                if (!trimmed.isEmpty()) {
                    patterns.add(trimmed);
                }
            }
        }
        config.setAllowedOriginPatterns(patterns);
        config.setAllowedMethods(List.of("GET", "POST", "PUT", "DELETE", "PATCH", "OPTIONS"));
        config.setAllowedHeaders(List.of("*"));
        config.setExposedHeaders(List.of("Authorization", "Content-Disposition"));
        config.setAllowCredentials(true);
        config.setMaxAge(3600L);

        UrlBasedCorsConfigurationSource source = new UrlBasedCorsConfigurationSource();
        source.registerCorsConfiguration("/**", config);
        return source;
    }
}
