# 운영 매뉴얼

> 최종 갱신: 2026-11-30
> 대상: 운영 서버 관리자
> 서버 배포 방식: Git `main` 갱신 후 Docker Compose 빌드·배포

---

## 1. 운영 구성

운영 서버에는 Git 저장소 두 개와 Docker Compose가 있습니다. 브라우저 요청은 프론트엔드 Nginx 컨테이너가 받고, `/api` 요청은 Docker 내부 네트워크를 통해 백엔드 컨테이너로 전달합니다. MariaDB는 기존 운영 DB를 사용하며 Docker로 새로 만들지 않습니다.

| 구분 | 값 |
|---|---|
| 서버 OS | Ubuntu 24.04 LTS |
| 서버 작업 계정 | `holylife` (외부 SSH 직접 로그인 금지) |
| 백엔드 저장소 | `/opt/holylife/backend` |
| 프론트엔드 저장소 | `/opt/holylife/frontend` |
| 운영 환경 변수 | `/opt/holylife/config/.env` |
| 업로드 보관 | `/opt/holylife/uploads` |
| 백엔드 로그 보관 | `/opt/holylife/logs` |
| Compose 파일 | `/opt/holylife/backend/docker-compose.yml` |
| 외부 공개 포트 | TCP `38080` |
| 프론트엔드 컨테이너 포트 | `8080` |
| 백엔드 컨테이너 포트 | `8081` (Docker 내부 전용) |
| 데이터베이스 | 별도 MariaDB, DB명 `holylife` |

서버에는 기존 SSH 허용 계정으로 접속한 다음 `sudo -iu holylife`로 전환합니다. 배포 스크립트는 Compose 명령에 `sudo`를 사용합니다.

---

## 2. 브랜치와 배포 흐름

개발은 두 저장소의 `dev` 브랜치에서 진행합니다. 운영 서버에는 `main` 브랜치만 배포합니다.

1. 개발 완료 코드를 원격 `dev`에 푸시합니다.
2. 검토 후 `dev`를 `main`에 병합하고 원격 `main`에 푸시합니다.
3. 서버에서 배포 스크립트를 실행합니다.
4. 스크립트가 두 저장소의 `main`을 fast-forward 방식으로 갱신하고 Docker 이미지를 빌드해 컨테이너를 교체합니다.

Git에 푸시하는 것만으로 서버가 자동 갱신되지는 않습니다. 서버에서 배포 스크립트를 실행해야 운영에 반영됩니다.

---

## 3. 최초 설치 후 준비

최초 1회만 진행합니다. 이미 저장소와 설정이 준비되어 있으면 이 절은 건너뛰고 4절의 배포를 실행합니다.

`holylife` 계정으로 전환한 셸에서 저장소와 데이터 디렉터리를 준비합니다.

```bash
sudo mkdir -p /opt/holylife
sudo chown holylife:holylife /opt/holylife
cd /opt/holylife
git clone -b main https://github.com/ban-jh/holylife.git backend
git clone -b main https://github.com/ban-jh/holylifeView.git frontend
mkdir -p /opt/holylife/config /opt/holylife/uploads /opt/holylife/logs
```

`/opt/holylife/config/.env`에 DB 접속 정보와 JWT 키를 설정합니다. 이 파일은 Git에 넣지 않습니다.

```dotenv
DB_HOST=호스트에서_접근할_DB주소
DB_PORT=3306
DB_NAME=holylife
DB_USERNAME=DB계정
DB_PASSWORD=DB비밀번호
JWT_SECRET=충분히_긴_임의의_문자열
```

```bash
chmod 600 /opt/holylife/config/.env
```

DB 호스트가 서버 자체에서 실행되는 MariaDB라면 컨테이너에서 연결할 수 있는 주소를 설정해야 합니다. `127.0.0.1`은 컨테이너 자신을 가리키므로 호스트의 MariaDB 접속 주소로 사용할 수 없습니다.

Docker와 Compose가 준비되어 있지 않은 서버는 [설치 및 최초 구성 안내서](./operation.md)를 먼저 따릅니다.

---

## 4. 운영 배포

### 명령어

서버의 허용된 SSH 계정으로 접속한 다음 `holylife` 계정으로 전환합니다.

```bash
sudo -iu holylife
cd /opt/holylife/backend
bash deploy.sh
```

성공하면 마지막에 컨테이너 상태와 접속 주소가 출력됩니다.

### 스크립트가 하는 일

`deploy.sh`는 다음을 순서대로 수행합니다.

1. 백엔드/프론트엔드 저장소와 `/opt/holylife/config/.env`가 있는지 확인합니다.
2. 두 저장소가 `main` 브랜치인지 확인합니다.
3. 저장소에 커밋되지 않은 변경이나 추적되지 않는 파일이 있으면 배포를 중단합니다.
4. 백엔드와 프론트엔드에서 각각 `git pull --ff-only origin main`을 실행합니다.
5. Compose 설정을 검증하고 두 Docker 이미지를 빌드한 뒤 컨테이너를 기동합니다.
6. 두 컨테이너가 실행 중이고 서버 내부에서 `http://127.0.0.1:38080/` 응답이 오는지 확인합니다.

스크립트가 저장소를 자동으로 초기화하거나 로컬 변경사항을 삭제하지 않습니다. 중단 메시지가 나오면 해당 저장소의 상태를 먼저 확인하고 원인을 해결한 다음 다시 실행합니다. 배포 중 컨테이너가 교체되므로 짧은 연결 중단이 발생할 수 있습니다.

---

## 5. 배포 상태와 로그 확인

### 컨테이너 상태

```bash
cd /opt/holylife/backend
sudo docker compose --env-file /opt/holylife/config/.env ps
```

`holylife-backend`와 `holylife-frontend`가 `Up` 상태인지 확인합니다.

### 웹 응답 확인

```bash
curl -I http://127.0.0.1:38080/
```

`HTTP/1.1 200 OK` 응답이 오면 서버 내부에서 웹 페이지에 접근할 수 있습니다. 외부 접속은 `http://서버공인IP:38080/`로 확인합니다.

### 로그 확인

```bash
cd /opt/holylife/backend
sudo docker compose --env-file /opt/holylife/config/.env logs --tail=100 backend
sudo docker compose --env-file /opt/holylife/config/.env logs --tail=100 frontend
```

백엔드 로그를 계속 보려면 다음 명령을 실행하고, 로그 보기만 끝내려면 `Ctrl+C`를 누릅니다. 컨테이너는 계속 실행됩니다.

```bash
sudo docker compose --env-file /opt/holylife/config/.env logs -f backend
```

---

## 6. 재시작과 중지

모든 명령은 `/opt/holylife/backend`에서 실행합니다.

```bash
cd /opt/holylife/backend

# 컨테이너 재시작
sudo docker compose --env-file /opt/holylife/config/.env restart

# 중지
sudo docker compose --env-file /opt/holylife/config/.env stop

# 다시 시작
sudo docker compose --env-file /opt/holylife/config/.env start
```

코드 변경이 없는 재시작에는 `restart`를 사용합니다. 코드 갱신과 이미지 재빌드가 필요하면 4절의 `bash deploy.sh`를 실행합니다.

---

## 7. QT 배치 확인

| Job | 대상 | 스케줄 |
|---|---|---|
| `qtCrawlJob` | 생명의삶 (duranno) | 매일 04:00 |
| `qtSumCrawlJob` | 매일성경 (SUM) | 매일 04:05 |

두 배치는 `Asia/Seoul` 시간대를 사용합니다. 배치 모니터링 메뉴와 SYS_ADMIN 권한을 기존 DB에 최초 한 번 등록하려면 다음 SQL을 실행합니다.

```bash
cd /opt/holylife/backend
mariadb -u DB계정 -p holylife < dbscript/08_qt_batch_monitor.sql
```

관리자 계정에서 로그아웃한 뒤 다시 로그인하면 **시스템 관리 > 배치 모니터링** 메뉴를 확인할 수 있습니다. 화면에서는 배치 실행 상태를 조회하고 수동 실행할 수 있습니다. 매일성경은 현재 오늘의 본문만 가져올 수 있습니다.

실행 이력 확인 SQL:

```sql
SELECT JOB_INSTANCE_ID, JOB_NAME, JOB_KEY FROM BATCH_JOB_INSTANCE;
SELECT JOB_EXECUTION_ID, STATUS, EXIT_CODE, CREATE_TIME, END_TIME
FROM BATCH_JOB_EXECUTION ORDER BY JOB_EXECUTION_ID DESC;
SELECT STEP_NAME, STATUS, READ_COUNT, WRITE_COUNT
FROM BATCH_STEP_EXECUTION ORDER BY STEP_EXECUTION_ID DESC;
```

실행 오류가 발생하면 백엔드 로그와 `BATCH_JOB_EXECUTION.EXIT_MESSAGE`를 확인합니다.

---

## 8. 데이터베이스 운영

애플리케이션 컨테이너를 재생성해도 별도 MariaDB 데이터는 유지됩니다. DB 백업은 Docker 배포와 별도로 정기 수행합니다.

### 접속

```bash
mariadb -u DB계정 -p holylife
```

### 백업

```bash
mkdir -p /home/holylife/backup
mariadb-dump -u DB계정 -p --default-character-set=utf8mb4 \
  --single-transaction --routines holylife \
  | gzip > /home/holylife/backup/holylife_$(date +%Y%m%d_%H%M).sql.gz
```

### 복구

```bash
gunzip -c /home/holylife/backup/holylife_YYYYMMDD_HHMM.sql.gz \
  | mariadb -u DB계정 -p holylife
```

DB 복구는 기존 데이터를 덮어쓸 수 있으므로 대상 DB와 백업 파일을 먼저 확인합니다.

---

## 9. 장애 대응

| 증상 | 우선 확인할 내용 |
|---|---|
| `main`이 아니라고 배포 중단 | 두 저장소에서 `git -C /opt/holylife/backend branch --show-current`와 frontend 경로를 확인 |
| 로컬 변경사항 때문에 중단 | 각 저장소에서 `git status`; 변경 내용을 확인하고 커밋/백업 후 다시 실행 |
| `git pull` 인증 실패 | 서버의 `origin` 접근 권한과 SSH deploy key 또는 HTTPS 자격증명 확인 |
| Docker 빌드/기동 실패 | Compose 상태와 backend/frontend 로그 확인 |
| `.env` 변수 누락 | `/opt/holylife/config/.env`의 `DB_HOST`, `DB_NAME`, `DB_USERNAME`, `DB_PASSWORD`, `JWT_SECRET` 확인 |
| 외부에서 접속 거부 | 공유기/방화벽에서 TCP `38080` 포워딩 및 허용 여부, 프론트 컨테이너 상태 확인 |
| 웹은 열리지만 API 실패 | 프론트 Nginx의 `backend:8081` 프록시 설정과 backend 로그 확인 |
| DB 접속 오류 | DB 주소/계정, 컨테이너에서 DB 서버까지의 네트워크/방화벽 확인 |
| 이미지 업로드 후 파일이 사라짐 | Compose 볼륨 `../uploads:/opt/holylife/uploads`와 호스트 디렉터리 확인 |
| 배치 실패 | 모니터 화면의 실행 이력과 백엔드 로그 확인 |

Compose의 전체 설정 출력에는 환경 값이 표시될 수 있습니다. `docker compose config` 결과나 `.env` 파일을 외부에 그대로 공유하지 마세요.

---

## 10. 정기 점검

| 주기 | 점검 항목 |
|---|---|
| 매일 | `docker compose ps`, 배치 모니터의 실행 결과, 애플리케이션 오류 로그 |
| 매주 | 디스크 사용량, Docker 이미지/컨테이너 사용량, 업로드 및 로그 용량 |
| 매월 | DB 백업 파일과 복구 절차, Git 원격 접근 키, 사용자/권한, Ubuntu 보안 업데이트 |

```bash
df -h
sudo docker system df
du -sh /opt/holylife/uploads /opt/holylife/logs
```

Docker 공간이 부족하다고 해서 운영 중인 이미지나 볼륨을 무조건 삭제하지 마세요. 먼저 사용량을 확인하고, DB/업로드 백업 여부를 확인한 뒤 정리합니다.
