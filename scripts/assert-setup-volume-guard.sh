#!/usr/bin/env bash
# Offline checks for setup.sh's foreign-volumes guard: a NEW install (no
# POSTGRES_PASSWORD in .env) refuses to start when volumes of its compose project
# already exist, before it generates anything; an install with its own
# COMPOSE_PROJECT_NAME, or with an existing .env, is not refused. A stub `docker`
# first on PATH answers `info` and `volume ls` and logs every call.
#
# Every allowed run is stopped right after the guard by the missing OPENAI_API_KEY
# (stdin is not a terminal), so nothing past it needs a network or sudo.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/assert-setup-volume-guard.XXXXXX")"
trap 'rm -rf "$work"' EXIT

mkdir -p "${work}/bin"
cat > "${work}/bin/docker" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${STUB_LOG}"
case "$1" in
  info) exit 0 ;;
  volume)
    # Volumes exist only for the project named in STUB_PROJECT_WITH_VOLUMES.
    for a in "$@"; do
      case "$a" in
        "label=com.docker.compose.project=${STUB_PROJECT_WITH_VOLUMES}")
          printf '%s_postgres-data\n%s_neo4j-data\n' "$STUB_PROJECT_WITH_VOLUMES" "$STUB_PROJECT_WITH_VOLUMES" ;;
      esac
    done
    exit 0 ;;
esac
exit 0
STUB
chmod +x "${work}/bin/docker"

fail=0

# expect <name> <refused: yes|no> <extra .env lines>
expect() {
  local name="$1" refused="$2" extra="$3"
  local dir="${work}/${name}"
  mkdir -p "$dir"
  cp -R "${ROOT}/scripts" "$dir/"
  cp "${ROOT}/docker-compose.yml" "${ROOT}/.env.example" "$dir/"
  if [ -n "$extra" ]; then
    cp "${ROOT}/.env.example" "$dir/.env"
    printf '%s\n' "$extra" >> "$dir/.env"
  fi
  : > "${dir}/docker.log"
  local out="${dir}/out" rc=0
  ( cd "$dir" && env -u OPENAI_API_KEY -u COMPOSE_PROJECT_NAME \
      STUB_LOG="${dir}/docker.log" STUB_PROJECT_WITH_VOLUMES=tetrix \
      PATH="${work}/bin:${PATH}" bash scripts/setup.sh --no-start </dev/null >"$out" 2>&1 ) || rc=$?
  local got=no
  grep -q "REFUSING TO START: Docker volumes for the compose project" "$out" && got=yes
  local ok=1
  [ "$got" = "$refused" ] || ok=0
  if [ "$refused" = yes ]; then
    [ "$rc" = 1 ] || ok=0
    # Refused before any password was generated.
    if grep -qE '^POSTGRES_PASSWORD=.+' "$dir/.env" 2>/dev/null; then ok=0; fi
  else
    # Allowed: the run went past the guard and stopped at the OpenAI key check.
    grep -q "OPENAI_API_KEY is not set" "$out" || ok=0
  fi
  if [ "$ok" = 1 ]; then
    echo "ok   ${name}"
  else
    echo "FAIL ${name}: refused=${got} (want ${refused}), exit ${rc}"
    sed 's/^/    /' "$out" | tail -25
    fail=1
  fi
}

expect new-install-beside-volumes  yes ""
expect own-project-name            no  "COMPOSE_PROJECT_NAME=tetrix2"
expect existing-env-upgrade        no  "POSTGRES_PASSWORD=already-set-by-an-earlier-setup"

# The guard asked about the project compose would use: `tetrix` from the file, or the .env name.
grep -q 'label=com.docker.compose.project=tetrix$' "${work}/new-install-beside-volumes/docker.log" \
  || { echo "FAIL new-install-beside-volumes: did not query project tetrix"; fail=1; }
grep -q 'label=com.docker.compose.project=tetrix2$' "${work}/own-project-name/docker.log" \
  || { echo "FAIL own-project-name: did not query project tetrix2"; fail=1; }

[ "$fail" = 0 ] && echo "setup.sh volume guard: all checks passed"
exit "$fail"
