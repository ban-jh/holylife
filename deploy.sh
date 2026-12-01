#!/usr/bin/env bash
set -Eeuo pipefail

# Git repositories live under the deploy user's home; runnable artifacts live in /opt.
readonly BACKEND_REPO="${BACKEND_REPO:-$HOME/holylife/backend}"
readonly FRONTEND_REPO="${FRONTEND_REPO:-$HOME/holylife/frontend}"
readonly BACKEND_SERVICE_DIR="${BACKEND_SERVICE_DIR:-/opt/holylife/backend}"
readonly FRONTEND_SERVICE_DIR="${FRONTEND_SERVICE_DIR:-/opt/holylife/frontend}"
readonly BACKEND_JAR_PATH="${BACKEND_JAR_PATH:-$BACKEND_SERVICE_DIR/holylife.jar}"
readonly STOP_SCRIPT="${STOP_SCRIPT:-$BACKEND_SERVICE_DIR/stop.sh}"
readonly RUN_SCRIPT="${RUN_SCRIPT:-$BACKEND_SERVICE_DIR/run.sh}"
readonly STATE_DIR="${STATE_DIR:-$HOME/.holylife-deploy-state}"
readonly BRANCH="main"

fail() {
  printf '배포 중단: %s\n' "$*" >&2
  exit 1
}

check_repo() {
  local repo="$1"
  local label="$2"
  [[ -d "$repo/.git" || -f "$repo/.git" ]] || fail "$label Git 저장소를 찾을 수 없습니다: $repo"
  [[ -z "$(git -C "$repo" status --porcelain)" ]] \
    || fail "$label 저장소에 커밋되지 않은 변경이 있습니다. git status로 확인하세요: $repo"
  git -C "$repo" var GIT_AUTHOR_IDENT >/dev/null 2>&1 \
    || fail "$label 병합 커밋을 위해 git config user.name과 user.email을 설정하세요."
}

merge_dev_to_main() {
  local repo="$1"
  local label="$2"

  printf '\n[%s] origin/dev를 main에 병합합니다.\n' "$label"
  git -C "$repo" fetch origin main dev
  if git -C "$repo" show-ref --verify --quiet refs/heads/main; then
    git -C "$repo" switch main
  else
    git -C "$repo" switch --track -c main origin/main
  fi
  git -C "$repo" pull --ff-only origin main

  if ! git -C "$repo" merge --no-ff --no-edit origin/dev; then
    fail "$label 병합 충돌입니다. 충돌을 해결하거나 git merge --abort 후 다시 실행하세요."
  fi
}

push_main() {
  local repo="$1"
  git -C "$repo" push origin main
}

needs_build() {
  local repo="$1"
  local marker="$2"
  shift 2
  local deployed_commit

  [[ -f "$marker" ]] || return 0
  deployed_commit="$(<"$marker")"
  git -C "$repo" cat-file -e "${deployed_commit}^{commit}" 2>/dev/null || return 0

  if git -C "$repo" diff --quiet "$deployed_commit" HEAD -- "$@"; then
    return 1
  fi
  return 0
}

write_marker() {
  local repo="$1"
  local marker="$2"
  git -C "$repo" rev-parse HEAD > "${marker}.tmp"
  mv "${marker}.tmp" "$marker"
}

printf 'HolyLife 운영 배포를 시작합니다.\n'

command -v git >/dev/null 2>&1 || fail 'git이 설치되어 있지 않습니다.'
command -v sudo >/dev/null 2>&1 || fail 'sudo 명령을 찾을 수 없습니다.'

check_repo "$BACKEND_REPO" '백엔드'
check_repo "$FRONTEND_REPO" '프론트엔드'
[[ -d "$BACKEND_SERVICE_DIR" ]] || fail "백엔드 서비스 경로가 없습니다: $BACKEND_SERVICE_DIR"
[[ -d "$FRONTEND_SERVICE_DIR" ]] || fail "프론트엔드 서비스 경로가 없습니다: $FRONTEND_SERVICE_DIR"
[[ -f "$STOP_SCRIPT" ]] || fail "종료 스크립트가 없습니다: $STOP_SCRIPT"
[[ -f "$RUN_SCRIPT" ]] || fail "시작 스크립트가 없습니다: $RUN_SCRIPT"

mkdir -p "$STATE_DIR"
readonly BACKEND_MARKER="$STATE_DIR/backend.commit"
readonly FRONTEND_MARKER="$STATE_DIR/frontend.commit"

# Promote both repositories before building or stopping the running services.
merge_dev_to_main "$BACKEND_REPO" 'backend'
merge_dev_to_main "$FRONTEND_REPO" 'frontend'

printf '\n[main 반영] 두 저장소의 main 브랜치를 원격에 push합니다.\n'
push_main "$BACKEND_REPO"
push_main "$FRONTEND_REPO"

backend_changed=0
frontend_changed=0
if needs_build "$BACKEND_REPO" "$BACKEND_MARKER" src pom.xml mvnw .mvn Dockerfile; then
  backend_changed=1
fi
if needs_build "$FRONTEND_REPO" "$FRONTEND_MARKER" src public package.json package-lock.json vite.config.js vite.config.ts index.html Dockerfile docker; then
  frontend_changed=1
fi

if [[ "$backend_changed" -eq 0 && "$frontend_changed" -eq 0 ]]; then
  printf '\n애플리케이션 소스 변경이 없어 빌드와 서비스 재시작을 건너뜁니다.\n'
  write_marker "$BACKEND_REPO" "$BACKEND_MARKER"
  write_marker "$FRONTEND_REPO" "$FRONTEND_MARKER"
  exit 0
fi

if [[ "$backend_changed" -eq 1 ]]; then
  printf '\n[빌드] backend Maven 패키지를 생성합니다.\n'
  [[ -x "$BACKEND_REPO/mvnw" ]] || fail "Maven Wrapper를 찾을 수 없거나 실행할 수 없습니다: $BACKEND_REPO/mvnw"
  (cd "$BACKEND_REPO" && ./mvnw clean package -DskipTests)
  [[ -f "$BACKEND_REPO/target/holylife-0.0.1-SNAPSHOT.jar" ]] \
    || fail '빌드 결과 target/holylife-0.0.1-SNAPSHOT.jar가 없습니다.'
fi

if [[ "$frontend_changed" -eq 1 ]]; then
  command -v npm >/dev/null 2>&1 || fail '프론트엔드 빌드에 npm이 필요합니다.'
  command -v rsync >/dev/null 2>&1 || fail '프론트엔드 적용에 rsync가 필요합니다. sudo apt install rsync로 설치하세요.'
  printf '\n[빌드] frontend 의존성을 설치하고 production 빌드를 생성합니다.\n'
  (cd "$FRONTEND_REPO" && npm ci && npm run build)
  [[ -d "$FRONTEND_REPO/dist" ]] || fail '프론트엔드 빌드 결과 dist 디렉터리가 없습니다.'
fi

printf '\n[중지] 기존 서비스를 stop.sh로 종료합니다.\n'
sudo bash "$STOP_SCRIPT"

if [[ "$backend_changed" -eq 1 ]]; then
  printf '\n[적용] 새 JAR을 서비스 경로에 교체합니다: %s\n' "$BACKEND_JAR_PATH"
  sudo install -D -m 0644 "$BACKEND_REPO/target/holylife-0.0.1-SNAPSHOT.jar" "${BACKEND_JAR_PATH}.new"
  sudo mv -f "${BACKEND_JAR_PATH}.new" "$BACKEND_JAR_PATH"
fi

if [[ "$frontend_changed" -eq 1 ]]; then
  printf '\n[적용] 프론트엔드 정적 파일을 서비스 경로에 반영합니다: %s\n' "$FRONTEND_SERVICE_DIR"
  sudo rsync -a --delete "$FRONTEND_REPO/dist/" "$FRONTEND_SERVICE_DIR/"
fi

printf '\n[시작] 새 코드를 run.sh로 기동합니다.\n'
sudo bash "$RUN_SCRIPT"

# Advance deployment markers only after the existing run script succeeds.
write_marker "$BACKEND_REPO" "$BACKEND_MARKER"
write_marker "$FRONTEND_REPO" "$FRONTEND_MARKER"

printf '\n배포가 완료되었습니다.\n'
printf 'backend: %s\nfrontend: %s\n' "$BACKEND_REPO" "$FRONTEND_REPO"
