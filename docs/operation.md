# HolyLife Docker 운영 배포 절차

## 1. 배포 정책과 경로

### 간략 설명

개발자는 각 Git 저장소의 `dev` 브랜치를 로컬 개발 환경에서 빌드하고 사용합니다. 운영 서버에서 `deploy.sh`를 실행하면 두 저장소의 `origin/dev`를 `main`에 병합·push하고, 바뀐 애플리케이션만 Docker 이미지로 빌드해 컨테이너에 반영합니다.

### 경로

| 구분 | 경로 | 설명 |
|---|---|---|
| 백엔드 Git 저장소 | `/home/holylife/backend` | dev/main 병합, Docker 빌드 입력 |
| 프론트엔드 Git 저장소 | `/home/holylife/frontend` | dev/main 병합, Docker 빌드 입력 |
| 백엔드 Docker 빌드 경로 | `/opt/holylife/backend` | 백엔드 소스 사본, Dockerfile, Compose 파일, run/stop 스크립트 |
| 프론트엔드 Docker 빌드 경로 | `/opt/holylife/frontend` | 프론트엔드 소스 사본과 Dockerfile |
| 운영 환경변수 | `/opt/holylife/config/.env` | DB 접속 정보와 JWT 키 |
| 영구 데이터 | `/opt/holylife/uploads`, `/opt/holylife/logs` | 컨테이너 교체 후에도 보존 |

Git 저장소는 `/home/holylife/backend`, `/home/holylife/frontend`에 두고 Docker 빌드는 `/opt/holylife/...`의 소스 사본으로 합니다. Docker Compose는 `/opt/holylife/backend/docker-compose.yml`에서 실행하며 프론트 빌드 컨텍스트는 `/opt/holylife/frontend`입니다.

### `~`가 가리키는 경로 확인

Linux 셸에서 `~`는 명령을 실행하는 현재 사용자의 홈 디렉터리로 확장됩니다. `holylife`로 전환한 상태에서 `~`는 `/home/holylife`를 뜻하므로 `~/backend`가 `/home/holylife/backend`입니다. `~/holylife/backend`라고 입력하면 실제로 `/home/holylife/holylife/backend`가 되어 존재하지 않는 경로를 찾게 됩니다.

```bash
whoami
printf 'HOME=%s\n' "$HOME"
printf '~ expands to: '
eval 'printf "%s\n" ~'
getent passwd holylife
```

`whoami` 결과가 `holylife`, `HOME=/home/holylife`인지 확인합니다. `getent` 출력에서 사용자 정보의 여섯 번째 필드가 홈 디렉터리입니다. 저장소 위치는 아래 명령으로 확인할 수 있습니다.

```bash
git -C /home/holylife/backend status
git -C /home/holylife/frontend status
```

### 자세한 설명

<details>
<summary>dev와 main 브랜치 역할</summary>

- `dev`: 개발자가 로컬 개발 환경에서 수정하고 확인하는 브랜치입니다.
- `main`: 운영 배포용 코드가 병합되는 브랜치입니다.
- 운영 서버의 `deploy.sh`가 원격 `origin/dev`를 로컬 `main`에 병합한 뒤 `origin/main`에 push합니다.
- 이 작업을 위해 서버의 Git 인증에는 두 저장소의 `main` push 권한과 커밋 작성자 정보가 필요합니다. GitHub 브랜치 보호 규칙이 직접 push를 허용하지 않으면 PR 방식으로 바꾸어야 합니다.
</details>

## 2. 로컬 개발

### 백엔드

```bash
cd /home/holylife/backend
git switch dev
git pull --ff-only origin dev
./mvnw clean package -DskipTests
git add 변경한_파일
git commit -m "변경 내용 요약"
git push origin dev
```

### 프론트엔드

```bash
cd /home/holylife/frontend
git switch dev
git pull --ff-only origin dev
npm ci
npm run build
git add 변경한_파일
git commit -m "변경 내용 요약"
git push origin dev
```

빌드가 성공하면 변경사항을 `dev`에 push합니다. 운영 서버 반영은 자동으로 되지 않으며, 아래 운영 배포 명령을 실행해야 합니다.

## 3. 운영 서버 준비

### 간략 설명

운영 서버에는 Git, Docker와 Compose 플러그인, `rsync`, `curl`이 필요합니다. Java와 Node.js는 Docker 이미지 빌드 안에서 사용하므로 서버 호스트에 설치할 필요가 없습니다. 배포는 외부 SSH 접속이 허용된 계정으로 로그인한 뒤 `holylife` 계정으로 전환하여 수행합니다.

### 명령어

```bash
sudo -iu holylife
whoami
git -C /home/holylife/backend status
git -C /home/holylife/frontend status
sudo docker compose version
rsync --version
curl --version
```

Git 병합 커밋에 사용할 작성자 정보를 한 번 설정합니다.

```bash
git config --global user.name "배포 계정 이름"
git config --global user.email "GitHub 계정 이메일"
```

### 자세한 설명

<details>
<summary>계정·권한·환경변수</summary>

- `holylife` 계정으로 외부 SSH 접속하지 않습니다. 기존 SSH 계정으로 접속한 뒤 `sudo -iu holylife`를 실행합니다.
- `holylife` 계정은 백엔드/프론트엔드 원격 저장소에서 fetch와 `main` push를 할 수 있어야 합니다. 토큰이나 비밀번호를 `deploy.sh`에 적지 않습니다.
- 배포 계정은 `sudo docker compose`, `sudo bash /opt/holylife/backend/stop.sh`, `sudo bash /opt/holylife/backend/run.sh`를 실행할 수 있어야 합니다.
- 운영 환경 파일 `/opt/holylife/config/.env`를 준비합니다. Compose가 참조하는 항목은 `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USERNAME`, `DB_PASSWORD`, `JWT_SECRET`입니다. 이 파일은 Git 저장소에 두지 않습니다.
- Docker Compose의 bind mount는 `/opt/holylife/backend` 기준 상대 경로를 사용합니다. 업로드/로그는 `/opt/holylife/uploads`, `/opt/holylife/logs`에 저장됩니다.
- MariaDB는 기존 외부 DB를 사용합니다. Docker 안에서 `127.0.0.1`은 백엔드 컨테이너 자신을 가리키므로, DB 호스트 주소는 컨테이너에서 접속 가능한 주소로 설정해야 합니다.
- 최초 1회 필요한 디렉터리는 관리자 계정으로 만듭니다.

  ```bash
  sudo mkdir -p /opt/holylife/backend /opt/holylife/frontend \
    /opt/holylife/config /opt/holylife/uploads /opt/holylife/logs
  sudo chown -R holylife:holylife /opt/holylife
  sudo chmod 600 /opt/holylife/config/.env
  ```
</details>

## 4. 기존 run.sh와 stop.sh 확인

### 간략 설명

`deploy.sh`는 이미지 빌드를 마친 뒤 기존 `stop.sh`로 컨테이너를 멈추고 `run.sh`로 새 이미지를 실행합니다. 따라서 두 스크립트는 Docker Compose를 사용해야 합니다.

### 동작 조건

`deploy.sh`는 아래처럼 기존 스크립트를 호출합니다. 기존 `run.sh`, `stop.sh`가 아직 JAR을 직접 실행하는 내용이라면, 운영 서버에서 다음 내용으로 바꿔야 Docker 배포가 됩니다.

```bash
# /opt/holylife/backend/stop.sh
#!/usr/bin/env bash
set -e
docker compose \
  --project-directory /opt/holylife/backend \
  --file /opt/holylife/backend/docker-compose.yml \
  --env-file /opt/holylife/config/.env \
  stop
```

```bash
# /opt/holylife/backend/run.sh
#!/usr/bin/env bash
set -e
docker compose \
  --project-directory /opt/holylife/backend \
  --file /opt/holylife/backend/docker-compose.yml \
  --env-file /opt/holylife/config/.env \
  up -d --no-build
```

스크립트 파일을 만든 뒤 실행 권한을 설정합니다.

```bash
sudo chmod 750 /opt/holylife/backend/run.sh /opt/holylife/backend/stop.sh
```

### 자세한 설명

<details>
<summary>run.sh가 기존 JAR을 실행하는 경우</summary>

`run.sh`는 `up -d --no-build`로 Compose 컨테이너를 시작합니다. 이미지는 앞 단계에서 `deploy.sh`가 빌드하므로 여기서 다시 빌드하지 않습니다. `stop.sh`는 같은 Compose 파일과 환경 파일을 지정해 기존 컨테이너를 정지합니다. 두 스크립트는 `deploy.sh`가 `sudo bash`로 실행하므로 별도 `sudo` 명령을 안에 넣지 않습니다.

두 스크립트가 다른 디렉터리에 있으면 `deploy.sh` 실행 시 `RUN_SCRIPT`와 `STOP_SCRIPT` 환경 변수로 경로를 지정할 수 있습니다.
</details>

## 5. deploy.sh 설치 및 운영 배포

### 간략 설명

`deploy.sh`는 두 Git 저장소의 `dev`를 `main`에 병합하고 원격 `main`에 push한 다음, 앱 파일이 변경된 서비스의 Docker 이미지를 빌드·재기동하는 자동화 스크립트입니다. Git 저장소는 `/home/holylife` 아래, Docker 빌드 입력 소스는 `/opt/holylife` 아래에 둡니다.

### 최초 실행 준비

운영 서버에 SSH 접속한 뒤 배포 계정으로 전환합니다. `whoami`가 `holylife`인지 확인하세요.

```bash
sudo -iu holylife
whoami
printf 'HOME=%s\n' "$HOME"
```

`deploy.sh`와 두 저장소를 최신 상태로 맞춥니다. 작업 디렉터리에 수정·미추적 파일이 없어야 합니다.

```bash
cd /home/holylife/backend
git -C /home/holylife/backend status --short
git -C /home/holylife/backend switch dev
git -C /home/holylife/backend pull --ff-only origin dev
git -C /home/holylife/frontend status --short
git -C /home/holylife/frontend switch dev
git -C /home/holylife/frontend pull --ff-only origin dev
```

`deploy.sh`가 아직 서버에 없다면 백엔드 저장소의 `dev` 브랜치에 스크립트를 commit/push한 뒤 위 `git pull`로 내려받습니다. 매 실행마다 스크립트 실행 권한은 필요 없으며 `bash deploy.sh`로 실행합니다.

### 배포 실행

```bash
cd /home/holylife/backend
bash deploy.sh
```

### 자세한 설명

<details>
<summary>스크립트가 내부에서 하는 일과 확인 방법</summary>

#### 1) 실행 전 사전 점검

`deploy.sh`는 먼저 `git`, `sudo`, `curl`, `rsync`, Docker Compose를 확인합니다. 이후 다음 경로가 있는지 확인합니다.

- Git 저장소: `$HOME/backend`, `$HOME/frontend` (`holylife` 계정에서는 `/home/holylife/backend`, `/home/holylife/frontend`)
- Docker Compose: `/opt/holylife/backend/docker-compose.yml`
- 운영 변수 파일: `/opt/holylife/config/.env`
- 시작/종료 스크립트: `/opt/holylife/backend/run.sh`, `/opt/holylife/backend/stop.sh`

각 Git 저장소에 커밋되지 않은 변경이 있으면 스크립트는 중단합니다. 먼저 `git status`로 내용을 확인하고 의도한 변경을 commit하거나 안전하게 별도 보관한 뒤 다시 실행합니다. 배포 사용자의 `git config user.name`과 `user.email`, 두 저장소 원격에 대한 읽기·`main` 쓰기 권한도 필요합니다.

#### 2) dev를 main으로 병합하고 원격에 반영

백엔드와 프론트엔드 저장소 각각에서 원격 `main`, `dev`를 가져옵니다. 로컬 `main`을 `origin/main`으로 fast-forward한 다음 `origin/dev`를 `--no-ff`로 병합합니다. 두 저장소의 병합이 끝나면 각 `main`을 `origin`에 push합니다.

이 단계에서 병합 또는 push가 실패하면 Docker 이미지 빌드와 서비스 중지 단계로 진행하지 않습니다. 다만 첫 번째 저장소 병합 후 두 번째 저장소에서 충돌이 나면 첫 번째 저장소의 로컬 `main` 병합은 남아 있을 수 있습니다. 첫 번째 push 이후 두 번째 push가 실패하면 백엔드 `main`만 원격에 반영된 상태일 수도 있습니다. 두 저장소의 `git status`와 `git log --oneline --decorate -5`를 확인하고 충돌·인증 문제를 해결한 뒤 다시 실행하세요.

#### 3) 어떤 서비스 이미지를 다시 빌드할지 판단

마지막 성공 배포 커밋 ID는 `~/.holylife-deploy-state/backend.commit`, `~/.holylife-deploy-state/frontend.commit`에 저장됩니다. 이 파일을 기준으로 `main`의 빌드 관련 경로가 변경됐는지 비교합니다.

| 서비스 | 빌드 판단에 사용하는 경로 |
|---|---|
| backend | `src`, `pom.xml`, `mvnw`, `.mvn`, `Dockerfile`, `docker-compose.yml` |
| frontend | `src`, `public`, `package.json`, `package-lock.json`, Vite/TypeScript 설정, `index.html`, `Dockerfile`, `docker/` |

첫 실행이거나 기록 파일이 없거나 기록된 커밋을 Git에서 찾을 수 없으면 두 이미지를 모두 빌드합니다. 표에 없는 파일만 바뀌면 병합·push만 진행하고 Docker 빌드와 재기동은 생략됩니다. 빌드에 영향을 주는 새 파일 경로를 추가하는 경우에는 `deploy.sh`의 `needs_build` 경로 목록도 함께 보완해야 합니다.

#### 4) Docker 빌드 경로에 소스 복사

변경된 저장소만 `rsync`로 `/opt/holylife/backend` 또는 `/opt/holylife/frontend`에 동기화합니다. `--delete` 옵션은 대상 디렉터리의 오래된 소스 파일을 지우고 Git 저장소의 현재 파일로 맞춥니다. 다음 항목은 복사/삭제 대상에서 제외됩니다.

- `.git`: 운영 빌드 폴더에 Git 메타데이터를 복사하지 않습니다.
- 백엔드 `target`, 프론트엔드 `node_modules`, `dist`: 이전 빌드 결과물을 복사하지 않습니다. Dockerfile이 이미지 안에서 빌드합니다.
- `.env*`: 비밀 환경변수를 저장소 소스 사본에 복사하지 않습니다. 운영 변수는 별도 `/opt/holylife/config/.env`에서 읽습니다.
- `run.sh`, `stop.sh`: 운영 서버에 설치된 제어 스크립트를 보존합니다.

#### 5) 설정 확인 및 이미지 빌드

Compose 파일을 `docker compose config --quiet`로 검사합니다. 필수 변수가 빠졌거나 YAML 설정이 잘못되면 이 단계에서 중단됩니다. 설정 전체를 출력하는 `docker compose config` 결과에는 비밀번호와 JWT 키가 포함될 수 있으니 공개 채널에 붙여넣지 마세요.

그 다음 변경된 서비스만 빌드합니다. 예를 들어 백엔드만 변경됐으면 `docker compose build backend`, 양쪽 모두 변경됐으면 둘 다 빌드합니다. 빌드가 실패하면 아직 `stop.sh`가 실행되지 않았으므로 기존 컨테이너는 계속 서비스 중입니다.

#### 6) 컨테이너 교체 및 배포 확인

이미지 빌드가 모두 성공한 뒤 `stop.sh`를 실행해 Compose 서비스를 정지하고, `run.sh`를 실행해 새 이미지로 컨테이너를 올립니다. `run.sh`는 `docker compose up -d --no-build`를 사용해야 합니다. 이어서 `holylife-backend`, `holylife-frontend` 컨테이너가 실행 중인지와 서버 내부 `http://127.0.0.1:38080/`가 응답하는지 확인합니다. 재시도는 최대 30회이며 요청이 지연되는 경우 약 3분 30초까지 걸릴 수 있습니다.

확인이 성공하면 Compose 컨테이너 상태를 출력하고 배포 기준 커밋 ID를 저장합니다. 확인에 실패하면 기준 ID는 갱신되지 않습니다. 컨테이너 상태와 로그를 확인한 뒤 원인을 해결하고 `bash deploy.sh`를 다시 실행하면 해당 변경을 다시 빌드할 수 있습니다.

#### 자주 쓰는 운영 명령

```bash
# 배포 실행 (holylife 계정)
cd /home/holylife/backend
bash deploy.sh

# 현재 컨테이너 상태
sudo docker compose --project-directory /opt/holylife/backend \
  --file /opt/holylife/backend/docker-compose.yml \
  --env-file /opt/holylife/config/.env ps

# 실패한 서비스 로그 확인
sudo docker compose --project-directory /opt/holylife/backend \
  --file /opt/holylife/backend/docker-compose.yml \
  --env-file /opt/holylife/config/.env logs --tail=100 backend frontend
```

#### 스크립트가 사용하는 경로 변경

기본값은 `holylife` 사용자 홈의 `backend`, `frontend`와 `/opt/holylife/...` 서비스 경로입니다. 다른 경로를 사용한다면 실행할 때 환경변수로 덮어쓸 수 있습니다.

```bash
BACKEND_REPO=/다른/백엔드 FRONTEND_REPO=/다른/프론트엔드 bash deploy.sh
```

환경변수는 해당 실행 한 번에만 적용됩니다. 운영 환경 파일·Compose·run/stop 스크립트 경로를 바꾸려면 `ENV_FILE`, `BACKEND_SERVICE_DIR`, `FRONTEND_SERVICE_DIR`, `RUN_SCRIPT`, `STOP_SCRIPT`도 지정할 수 있습니다. 단, Compose 파일은 백엔드 서비스 경로의 `docker-compose.yml`이어야 하며 그 Compose의 빌드 컨텍스트와 bind mount 경로도 실제 디렉터리 구조에 맞아야 합니다.
</details>

## 6. 배포 상태 및 로그 확인

### 컨테이너 상태

```bash
cd /opt/holylife/backend
sudo docker compose --project-directory /opt/holylife/backend \
  --file /opt/holylife/backend/docker-compose.yml \
  --env-file /opt/holylife/config/.env ps
```

### 로그 확인

```bash
sudo docker compose --project-directory /opt/holylife/backend \
  --file /opt/holylife/backend/docker-compose.yml \
  --env-file /opt/holylife/config/.env logs --tail=100 backend

sudo docker compose --project-directory /opt/holylife/backend \
  --file /opt/holylife/backend/docker-compose.yml \
  --env-file /opt/holylife/config/.env logs --tail=100 frontend
```

실시간 로그 조회는 `logs -f backend` 또는 `logs -f frontend`를 사용하고, 화면 출력을 끝낼 때는 `Ctrl+C`를 누릅니다. 컨테이너는 계속 실행됩니다.

## 7. 오류 해결

| 증상 | 조치 |
|---|---|
| Git 작업 트리가 깨끗하지 않아 중단 | 각 저장소에서 `git status`를 확인하고 변경을 commit하거나 별도 보관 |
| `main` 병합 충돌 | 충돌을 해결해 merge commit을 완료하거나 해당 저장소에서 `git merge --abort` 후 재실행 |
| Git push 인증 실패 | `holylife`의 SSH deploy key, 저장소 쓰기 권한, main 브랜치 보호 설정 확인 |
| Docker 설정 오류 | `.env` 경로와 필수 변수를 확인하고 `docker compose config`로 진단 |
| 이미지 빌드 실패 | 기존 컨테이너는 빌드 단계 전까지 실행 상태입니다. 빌드 로그를 확인하고 수정 후 재실행 |
| run.sh 이후 컨테이너가 안 뜸 | Docker Compose 로그, `run.sh`가 `up -d --no-build`를 호출하는지, 서비스 경로와 bind mount 확인 |
| 포트 38080 접속 실패 | `docker compose ps`, `ss -ltnp | grep 38080`, 방화벽/공유기 포트 전달 확인 |

Compose의 전체 설정 출력에는 환경변수가 포함될 수 있으므로 출력 전체나 `.env`를 외부에 공유하지 않습니다.

## 8. 데이터와 안전 주의

- Docker 이미지는 재생성해도 DB, 업로드 파일, 로그는 유지됩니다. 업로드/로그는 `/opt/holylife/uploads`, `/opt/holylife/logs`에 bind mount됩니다.
- DB 초기화나 마이그레이션 SQL은 `deploy.sh`에서 실행하지 않습니다. 운영 DB 변경은 별도 백업 후 적용합니다.
- 프론트엔드 Docker 이미지는 `dist` 결과를 컨테이너에 포함합니다. 호스트의 `/opt/holylife/frontend` 소스 사본은 다음 빌드 입력으로 사용됩니다.
- 외부에는 TCP `38080`만 공개하고 백엔드 `8081`과 DB `3306`은 Docker/내부 네트워크에 한정합니다.
