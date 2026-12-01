# HolyLife 운영 배포 절차

## 1. 배포 정책과 서버 경로

### 간략 설명

개발자는 로컬 개발 환경에서 각 저장소의 `dev` 브랜치를 빌드하고 사용합니다. 운영 서버에서는 `deploy.sh`가 백엔드와 프론트엔드 각각의 `dev`를 `main`에 병합하고, 변경된 애플리케이션만 빌드해 서비스 경로에 반영합니다.

### 경로

| 구분 | 경로 | 용도 |
|---|---|---|
| 백엔드 Git 저장소 | `~/holylife/backend` | 개발/운영 브랜치 병합, Maven 빌드 |
| 프론트엔드 Git 저장소 | `~/holylife/frontend` | 개발/운영 브랜치 병합, npm 빌드 |
| 백엔드 서비스 | `/opt/holylife/backend` | 운영 JAR와 `run.sh`, `stop.sh` |
| 프론트엔드 서비스 | `/opt/holylife/frontend` | 빌드된 정적 파일을 서비스하는 경로 |
| 배포 이력 | `~/.holylife-deploy-state` | 마지막으로 배포한 각 저장소의 커밋 ID |

Git 저장소와 `/opt` 서비스 경로는 별도입니다. 빌드는 `~/holylife/backend`, `~/holylife/frontend`에서 수행하고 결과물만 `/opt/holylife/backend`, `/opt/holylife/frontend`에 복사합니다.

### 자세한 설명

<details>
<summary>dev와 main의 역할</summary>

- `dev`: 개발자가 로컬 개발 환경에서 변경하고 빌드해 확인하는 브랜치입니다.
- `main`: 운영 서버에 적용할 코드가 병합되는 브랜치입니다.
- `deploy.sh`: 서버에서 원격 `origin/dev`를 `main`에 병합·푸시한 뒤, 코드 변경 여부에 따라 빌드와 서비스 반영을 수행합니다.
- 배포 스크립트가 `main`에 푸시하므로 서버 Git 인증은 두 저장소의 `main`에 push 권한이 있어야 합니다. 브랜치 보호 규칙이 직접 push를 막는 경우에는 해당 규칙을 따르는 PR 병합 방식으로 바꾸어야 합니다.
</details>

## 2. 로컬 개발과 dev 반영

### 간략 설명

개발은 두 저장소의 `dev` 브랜치에서 합니다. 로컬 빌드와 확인을 마친 변경만 각 저장소의 원격 `dev`에 push합니다.

### 명령어

백엔드 예시:

```bash
cd ~/holylife/backend
git switch dev
git pull --ff-only origin dev
./mvnw clean package -DskipTests
git add 변경한_파일
git commit -m "변경 내용 요약"
git push origin dev
```

배포 스크립트와 이 문서를 처음 추가하거나 수정한 경우에도 백엔드 `dev`에 commit/push한 뒤 서버에서 `deploy.sh`를 갱신합니다.

프론트엔드 예시:

```bash
cd ~/holylife/frontend
git switch dev
git pull --ff-only origin dev
npm ci
npm run build
git add 변경한_파일
git commit -m "변경 내용 요약"
git push origin dev
```

### 자세한 설명

<details>
<summary>개발 빌드와 운영 배포의 차이</summary>

위 빌드는 개발 환경에서 오류를 먼저 확인하기 위한 절차입니다. 로컬 `dev` 빌드가 성공했다고 운영 서버가 자동으로 바뀌지는 않습니다. 운영 반영은 두 저장소의 변경을 원격 `dev`에 올린 뒤, 서버에서 `deploy.sh`를 실행해야 합니다.
</details>

## 3. 운영 서버 사전 조건

### 간략 설명

운영 서버에는 Git 저장소 두 개와 빌드 도구가 있어야 하며, 실행 계정은 Git pull/push 및 `/opt/holylife` 서비스 파일 교체 권한을 가져야 합니다.

### 확인 명령어

SSH가 허용된 관리자 계정으로 접속하고, 배포 전용 계정으로 전환합니다.

```bash
sudo -iu holylife
whoami
git -C ~/holylife/backend status
git -C ~/holylife/frontend status
java -version
npm --version
rsync --version
```

### 자세한 설명

<details>
<summary>필요한 권한과 실행 파일</summary>

- 외부 SSH 접속은 기존 관리자 계정으로 합니다. `holylife` 계정으로 직접 SSH 로그인하지 않습니다.
- `holylife` 계정은 두 Git 저장소에서 `origin/main`을 push할 수 있는 인증을 가져야 합니다. 비밀번호나 토큰을 스크립트 안에 직접 쓰지 말고 SSH deploy key 등 서버의 Git 인증 수단을 설정합니다.
- Git 병합 커밋에 사용할 작성자 이름과 이메일이 설정되어야 합니다. GitHub에 연결된 배포 계정 정보를 사용합니다.

  ```bash
  git config --global user.name "배포 계정 이름"
  git config --global user.email "GitHub 계정 이메일"
  ```

- 백엔드는 Java 17 이상과 저장소의 Maven Wrapper(`mvnw`)를 사용합니다.
- 프론트엔드는 Node.js/npm과 `rsync`가 필요합니다. Ubuntu에서 `rsync`가 없으면 관리자 계정으로 `sudo apt install rsync`를 실행합니다.
- 배포 계정은 `sudo bash /opt/holylife/backend/stop.sh`, `sudo bash /opt/holylife/backend/run.sh`를 실행할 수 있어야 합니다.
- 기본 설정에서 `run.sh`는 `/opt/holylife/backend/holylife.jar`를 실행해야 합니다. 기존 `run.sh`가 다른 JAR 위치를 사용한다면 `deploy.sh`의 `BACKEND_JAR_PATH` 기본 경로를 해당 위치에 맞춥니다.
- 기존 `run.sh`, `stop.sh`가 다른 디렉터리에 있다면 기본 경로 대신 아래처럼 경로를 지정해 배포합니다.

  ```bash
  RUN_SCRIPT=/기존경로/run.sh STOP_SCRIPT=/기존경로/stop.sh BACKEND_JAR_PATH=/opt/holylife/backend/실제앱.jar bash ~/holylife/backend/deploy.sh
  ```

- `/opt/holylife/frontend`는 빌드 산출물 전용 경로로 사용합니다. 스크립트는 새 프론트엔드 파일을 동기화할 때 기존 정적 파일을 삭제합니다.
</details>

## 4. 배포 스크립트 설치와 실행

### 간략 설명

`deploy.sh`는 백엔드 Git 저장소 `~/holylife/backend`의 루트에 둡니다. 두 저장소에 커밋되지 않은 변경이 없는지 확인한 후 실행합니다. 스크립트 자체도 백엔드 `dev`에 커밋·push되어 있어야 서버에서 내려받아 사용할 수 있습니다.

### 최초 실행 준비

서버의 배포 계정에서 두 저장소의 `dev` 브랜치와 배포 스크립트를 최신 상태로 가져옵니다.

```bash
sudo -iu holylife
git -C ~/holylife/backend status --short
git -C ~/holylife/backend switch dev
git -C ~/holylife/backend pull --ff-only origin dev
git -C ~/holylife/frontend status --short
git -C ~/holylife/frontend switch dev
git -C ~/holylife/frontend pull --ff-only origin dev
```

### 운영 배포 실행

```bash
cd ~/holylife/backend
bash deploy.sh
```

### 자세한 설명

<details>
<summary>스크립트가 수행하는 작업</summary>

1. 두 저장소가 존재하고 작업 트리가 깨끗한지 확인합니다. 수정된 파일이나 추적되지 않는 파일이 있으면 데이터 손실 방지를 위해 중단합니다.
2. 각 저장소에서 원격 `main`, `dev`를 fetch합니다.
3. `main`으로 전환하고 원격 `main`을 fast-forward pull합니다.
4. `origin/dev`를 `main`에 `--no-ff` 방식으로 병합합니다.
5. 두 저장소의 병합이 모두 성공하면 각각 원격 `main`에 push합니다.
6. 마지막 배포 커밋 이후 앱 소스가 달라진 저장소만 빌드합니다.
   - 백엔드: `src`, `pom.xml`, Maven Wrapper, `Dockerfile` 변경 여부를 확인하고 `./mvnw clean package -DskipTests` 실행
   - 프론트엔드: `src`, `public`, 패키지 설정, Vite/Nginx 설정 변경 여부를 확인하고 `npm ci && npm run build` 실행
7. 빌드가 모두 성공하면 `stop.sh`로 기존 서비스를 종료합니다.
8. 변경된 백엔드 JAR 및/또는 프론트엔드 `dist` 파일을 서비스 경로에 반영합니다.
9. `run.sh`로 서비스를 다시 시작하고, 마지막 배포 커밋 ID를 저장합니다.

첫 배포처럼 배포 커밋 ID가 없는 경우에는 백엔드와 프론트엔드를 모두 빌드합니다. 문서 파일만 바뀌고 앱 소스가 바뀌지 않으면 병합·push만 하고 서비스는 중지하거나 재시작하지 않습니다.
</details>

## 5. 실행 중 확인과 오류 처리

### 간략 설명

병합이나 빌드가 실패하면 스크립트는 서비스 파일을 교체하기 전에 가능한 한 중단합니다. 실행 결과와 저장소 상태를 확인한 뒤 오류를 해결하고 다시 실행합니다.

### 확인 명령어

```bash
git -C ~/holylife/backend status
git -C ~/holylife/backend log --oneline --decorate -5
git -C ~/holylife/frontend status
git -C ~/holylife/frontend log --oneline --decorate -5
```

### 오류별 조치

| 메시지/증상 | 확인 및 조치 |
|---|---|
| 커밋되지 않은 변경이 있어 중단 | 해당 저장소에서 `git status` 확인. 의도한 변경은 commit하거나 별도로 보관한 후 재실행 |
| `main` 병합 충돌 | 충돌 파일을 수정하고 `git add` 후 `git commit`으로 병합 완료. 병합을 취소하려면 해당 저장소에서 `git merge --abort` 실행 |
| `git push` 인증 또는 권한 오류 | `holylife` 계정의 SSH deploy key와 저장소 쓰기 권한, main 브랜치 보호 규칙 확인 |
| Maven 또는 npm 빌드 실패 | 실패한 빌드 로그를 확인. 빌드가 끝나기 전에는 `stop.sh`를 실행하지 않으므로 기존 서비스는 유지됨 |
| 새 코드가 적용됐지만 서비스가 시작되지 않음 | `run.sh`가 기대하는 JAR 경로와 설정을 확인. 마지막 배포 커밋 표시는 갱신되지 않으므로 원인을 고친 뒤 `bash ~/holylife/backend/deploy.sh` 재실행 가능 |
| 변경이 없다고 나옴 | 코드 변경이 배포 대상 경로에 포함되는지, `~/.holylife-deploy-state/*.commit`의 마지막 배포 커밋을 확인 |

### 자세한 설명

<details>
<summary>병합 중단과 재실행</summary>

병합 충돌이 나면 자동으로 충돌을 해결하지 않습니다. 백엔드 저장소와 프론트엔드 저장소는 각각 독립적으로 병합되므로 두 저장소의 `git status`를 확인하세요. 병합이 미완료 상태라면 충돌을 해결해 병합 commit을 완료하거나 `git merge --abort`로 취소한 후 스크립트를 다시 실행합니다.

빌드 실패는 운영 서비스 중지 전에 발생합니다. `run.sh` 실패는 파일 반영과 서비스 중지 이후 발생할 수 있으므로, 기존 `run.sh`가 올바른 설정·JAR 위치를 사용하는지 사전에 확인하세요.
</details>

## 6. 데이터와 백업

### 간략 설명

배포 스크립트는 DB 스키마나 데이터를 변경하지 않습니다. `/opt/holylife/backend`의 JAR와 `/opt/holylife/frontend`의 정적 파일만 교체합니다. DB, 업로드, 로그 디렉터리는 별도 백업 정책을 유지합니다.

### 자세한 설명

<details>
<summary>배포 전에 알아둘 사항</summary>

- 배포 스크립트는 DB 마이그레이션 SQL을 자동 실행하지 않습니다. 필요한 스키마 변경은 백업과 검토를 거쳐 별도 적용합니다.
- 사용자 업로드 파일과 로그는 배포 대상 경로 바깥에 보관합니다.
- 프론트엔드 동기화는 `/opt/holylife/frontend` 내부 기존 파일을 삭제하고 새 `dist`로 교체합니다. 이 경로에 설정 파일이나 업로드 파일을 두지 마세요.
- DB 백업/복구 절차는 서버의 기존 MariaDB 운영 절차를 사용합니다.
</details>
