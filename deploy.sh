#!/usr/bin/env bash
set -Eeuo pipefail

# Git repositories live under the deploy user's home; Docker build contexts live in /opt.
readonly BACKEND_REPO="${BACKEND_REPO:-$HOME/backend}"
readonly FRONTEND_REPO="${FRONTEND_REPO:-$HOME/frontend}"
readonly BACKEND_SERVICE_DIR="${BACKEND_SERVICE_DIR:-/opt/holylife/backend}"
readonly FRONTEND_SERVICE_DIR="${FRONTEND_SERVICE_DIR:-/opt/holylife/frontend}"
readonly ENV_FILE="${ENV_FILE:-/opt/holylife/config/.env}"
readonly STOP_SCRIPT="${STOP_SCRIPT:-$BACKEND_SERVICE_DIR/stop.sh}"
readonly RUN_SCRIPT="${RUN_SCRIPT:-$BACKEND_SERVICE_DIR/run.sh}"
readonly COMPOSE_FILE="$BACKEND_SERVICE_DIR/docker-compose.yml"
readonly STATE_DIR="${STATE_DIR:-$HOME/.holylife-deploy-state}"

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
  git -C "$1" push origin main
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

compose() {
  sudo docker compose \
    --project-directory "$BACKEND_SERVICE_DIR" \
    --file "$COMPOSE_FILE" \
    --env-file "$ENV_FILE" \
    "$@"
}

sync_backend_source() {
  sudo rsync -a --delete \
    --exclude='/.git/' \
    --exclude='/target/' \
    --exclude='/.env*' \
    --exclude='/run.sh' \
    --exclude='/stop.sh' \
    "$BACKEND_REPO/" "$BACKEND_SERVICE_DIR/"
}

sync_frontend_source() {
  sudo rsync -a --delete \
    --exclude='/.git/' \
    --exclude='/node_modules/' \
    --exclude='/dist/' \
    --exclude='/.env' \
    --exclude='/.env.*' \
    --exclude='/run.sh' \
    --exclude='/stop.sh' \
    "$FRONTEND_REPO/" "$FRONTEND_SERVICE_DIR/"
}

printf 'HolyLife Docker 운영 배포를 시작합니다.\n'

command -v git >/dev/null 2>&1 || fail 'git이 설치되어 있지 않습니다.'
command -v sudo >/dev/null 2>&1 || fail 'sudo 명령을 찾을 수 없습니다.'
command -v curl >/dev/null 2>&1 || fail 'curl이 설치되어 있지 않습니다.'
command -v rsync >/dev/null 2>&1 || fail 'rsync가 설치되어 있지 않습니다. sudo apt install rsync로 설치하세요.'
sudo docker compose version >/dev/null 2>&1 || fail 'Docker Compose 플러그인이 설치되어 있거나 실행 권한이 필요합니다.'

check_repo "$BACKEND_REPO" '백엔드'
check_repo "$FRONTEND_REPO" '프론트엔드'
[[ -d "$BACKEND_SERVICE_DIR" ]] || fail "백엔드 서비스 경로가 없습니다: $BACKEND_SERVICE_DIR"
[[ -d "$FRONTEND_SERVICE_DIR" ]] || fail "프론트엔드 서비스 경로가 없습니다: $FRONTEND_SERVICE_DIR"
[[ -f "$ENV_FILE" ]] || fail "운영 환경 파일이 없습니다: $ENV_FILE"
[[ -f "$STOP_SCRIPT" ]] || fail "종료 스크립트가 없습니다: $STOP_SCRIPT"
[[ -f "$RUN_SCRIPT" ]] || fail "시작 스크립트가 없습니다: $RUN_SCRIPT"

mkdir -p "$STATE_DIR"
readonly BACKEND_MARKER="$STATE_DIR/backend.commit"
readonly FRONTEND_MARKER="$STATE_DIR/frontend.commit"

merge_dev_to_main "$BACKEND_REPO" 'backend'
merge_dev_to_main "$FRONTEND_REPO" 'frontend'

printf '\n[main 반영] 두 저장소의 main 브랜치를 원격에 push합니다.\n'
push_main "$BACKEND_REPO"
push_main "$FRONTEND_REPO"

backend_changed=0
frontend_changed=0
if needs_build "$BACKEND_REPO" "$BACKEND_MARKER" src pom.xml mvnw .mvn Dockerfile docker-compose.yml; then
  backend_changed=1
fi
if needs_build "$FRONTEND_REPO" "$FRONTEND_MARKER" src public package.json package-lock.json vite.config.js vite.config.ts tsconfig.json tsconfig.app.json tsconfig.node.json index.html Dockerfile docker; then
  frontend_changed=1
fi

if [[ "$backend_changed" -eq 0 && "$frontend_changed" -eq 0 ]]; then
  printf '\n애플리케이션 변경이 없어 이미지 빌드와 컨테이너 재기동을 건너뜁니다.\n'
  write_marker "$BACKEND_REPO" "$BACKEND_MARKER"
  write_marker "$FRONTEND_REPO" "$FRONTEND_MARKER"
  exit 0
fi

if [[ "$backend_changed" -eq 1 ]]; then
  printf '\n[동기화] 백엔드 소스를 Docker 빌드 경로에 반영합니다.\n'
  sync_backend_source
fi
if [[ "$frontend_changed" -eq 1 ]]; then
  printf '\n[동기화] 프론트엔드 소스를 Docker 빌드 경로에 반영합니다.\n'
  sync_frontend_source
fi

[[ -f "$COMPOSE_FILE" ]] || fail "Docker Compose 파일이 서비스 경로에 없습니다: $COMPOSE_FILE"
compose config --quiet

build_targets=()
[[ "$backend_changed" -eq 0 ]] || build_targets+=(backend)
[[ "$frontend_changed" -eq 0 ]] || build_targets+=(frontend)
printf '\n[빌드] 변경된 Docker 이미지: %s\n' "${build_targets[*]}"
compose build "${build_targets[@]}"

printf '\n[중지] 기존 컨테이너를 stop.sh로 종료합니다.\n'
sudo bash "$STOP_SCRIPT"

printf '\n[기동] 새 이미지로 run.sh를 실행합니다.\n'
sudo bash "$RUN_SCRIPT"

for attempt in $(seq 1 30); do
  backend_running="$(sudo docker inspect --format='{{.State.Running}}' holylife-backend 2>/dev/null || true)"
  frontend_running="$(sudo docker inspect --format='{{.State.Running}}' holylife-frontend 2>/dev/null || true)"
  if [[ "$backend_running" == 'true' && "$frontend_running" == 'true' ]] \
    && curl --fail --silent --show-error --max-time 5 --output /dev/null http://127.0.0.1:38080/; then
    break
  fi
  if [[ "$attempt" -eq 30 ]]; then
    compose ps
    fail 'Docker 컨테이너 기동 또는 38080 포트 웹 응답 확인에 실패했습니다. Docker 로그를 확인하세요.'
  fi
  sleep 2
done

compose ps
write_marker "$BACKEND_REPO" "$BACKEND_MARKER"
write_marker "$FRONTEND_REPO" "$FRONTEND_MARKER"

printf '\nDocker 배포가 완료되었습니다. http://서버공인IP:38080/\n'
