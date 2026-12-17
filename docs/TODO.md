# 해야 할 일

> 작성일: 2026-12-17
> 근거: 2026-12-14 서비스 점검, 2026-12-17 작업 PC 점검

## 1. 서비스

### 설교 저장 오류 (우선)

2026-12-13에 `POST /api/sermons`가 `Data too long for column 'content'`로 6건 실패했다.
컬럼은 늘리지 않고, 이미지를 파일로 저장한 뒤 본문에는 `/uploads/...` 주소만 남긴다.
실패한 설교의 이미지가 어떤 경로로 들어갔는지는 확인하지 못했다.

- [ ] (프론트) nginx의 `/uploads/` 규칙을 `location ^~ /uploads/`로 변경
- [ ] (프론트) nginx `client_max_body_size`를 백엔드 한도인 10MB에 맞춤
- [ ] (프론트) `RichTextEditor.vue`의 손글씨 저장을 base64 대신 파일 업로드로 변경
- [ ] (백엔드) 저장할 때 본문의 `data:image/...`를 파일로 저장하고 주소로 치환
- [ ] 이미지 업로드, 표시, 설교 저장 테스트
- [ ] 안드로이드 앱에서 `/uploads/...` 상대 주소 이미지가 보이는지 확인
- [ ] (선택) DB 백업 후 기존 base64 이미지를 파일로 이전

주의: 기존 글의 이미지가 사라질 수 있으므로 `allowBase64: true`는 당장 끄지 않는다.

### 운영

- [ ] `holylife.org` DNS가 운영 서버를 가리키는지 확인하고 수정
- [ ] DB 자동 백업이 있는지 확인하고, 없으면 구성 (`uploads` 폴더 포함)

## 2. 작업 PC (Claude Code)

Claude Code 자체는 정상 작동한다. 아래는 추가 설정이 필요한 항목이다.

- [ ] 원격 제어 다시 실행: `claude remote-control --no-create-session-in-dir` (기존 실행은 공백이 빠져 있었음)
- [ ] 텔레그램 플러그인용 `bun` 설치 후 Claude Code 재시작
- [ ] GitHub 플러그인용 `GITHUB_PERSONAL_ACCESS_TOKEN` 환경변수 설정 (토큰은 저장소에 커밋하지 않음)
- [ ] `gh` CLI 설치
- [ ] 백엔드 빌드·테스트용 Java와 Maven 설치 (Java 버전은 `pom.xml` 기준, Maven은 `mvnw`로 대체 가능)
