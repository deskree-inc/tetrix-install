#!/usr/bin/env bash
# Compose edge checks: the Traefik image pin, the TLS policy and the HSTS switch.
#
#   scripts/assert-compose-edge.sh              static checks, then the runtime check
#   scripts/assert-compose-edge.sh --static     static checks only (no Docker)
#   scripts/assert-compose-edge.sh --runtime    runtime check only (needs Docker)
#   scripts/assert-compose-edge.sh --self-test  prove each check fails on a bad input
#
# STATIC (PyYAML, no Docker): the traefik service image is an exact v3.x.y tag with a
# sha256 digest; both TLS modes render a TLS 1.2 floor and no curvePreferences key
# (an explicit curve list would drop the default post-quantum group; cipherSuites only
# selects TLS 1.2 suites and cannot, so it is allowed);
# HSTS is absent by default, present only for a 1-9 digit max age, and refused otherwise.
#
# RUNTIME (Docker, network for the first pull): the pinned Traefik runs with the REAL
# rendered config and the real collectors route templates, in front of stub backends,
# on a throwaway network with a throwaway certificate. It then checks that plain HTTP
# redirects to HTTPS, that TLS 1.1 is refused and TLS 1.2 works, that an OpenSSL 3.5
# client negotiates X25519MLKEM768, that literal and %2e%2e dot-segments are resolved
# before routing (the stub must log exactly the internal-deny rewrite), and that
# Strict-Transport-Security appears only when asked for. Encoded slashes (..%2f) are NOT
# covered: they still reach the backend through /hooks, which the gateway verifier owns.
# EDGE_IMAGE=<ref> runs the runtime part against another Traefik image (negative controls).
# Every container and the network this script starts are named assert-compose-edge-<pid>-<random>-<role>
# and removed by exact name on exit.
# Nothing here contacts an install: every request goes to the local container.
# shellcheck disable=SC2015,SC2016  # ok() always succeeds; envsubst takes a literal variable list
set -uo pipefail

ROOT="${EDGE_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

# Digest-pinned helpers for the runtime check. The Traefik image under test is read
# from docker-compose.yml, never from here.
STUB_IMAGE="traefik/whoami:v1.11.0@sha256:200689790a0a0ea48ca45992e0450bc26ccab5307375b41c84dfc4f2475937ab"
CLIENT_IMAGE="alpine:3.23@sha256:469c9ea410b9215eaee7976ba6c0639039b444be8e5d638f7abbada189971eb2"
HOST_NAME="tetrix.test"

fail=0
ok()  { printf '  OK: %s\n' "$1"; }
bad() { printf '  FAIL: %s\n' "$1"; fail=$((fail + 1)); }

# ── Static checks ─────────────────────────────────────────────────────────────

# static_checks <root>: prints OK/FAIL lines, returns non-zero on any FAIL.
static_checks() {
  local root="$1"
  python3 - "$root" <<'PY'
import os, re, shutil, subprocess, sys, tempfile
import yaml

root = sys.argv[1]
failures = 0

def ok(m):
    print(f"  OK: {m}")

def bad(m):
    global failures
    failures += 1
    print(f"  FAIL: {m}")

compose = yaml.safe_load(open(os.path.join(root, "docker-compose.yml")))
image = ((compose.get("services") or {}).get("traefik") or {}).get("image", "")
if re.fullmatch(r"traefik:v3\.[0-9]+\.[0-9]+@sha256:[0-9a-f]{64}", str(image)):
    ok(f"traefik image is an exact v3 tag pinned by digest: {image}")
else:
    bad(f"traefik image must match traefik:v3.X.Y@sha256:<64 hex>, got {image!r}")

render = os.path.join(root, "scripts", "render-traefik-tls.sh")

# One scratch root for this run, removed on exit; every render goes under it.
scratch = tempfile.mkdtemp(prefix="edge-render.")

def run(mode, hsts, host, deploy):
    out = tempfile.mkdtemp(dir=scratch)
    env = dict(os.environ, TETRIX_TLS_MODE=mode, TETRIX_HOST=host,
               TETRIX_DEPLOYMENT_MODE=deploy, TETRIX_TRAEFIK_DIR=out,
               TETRIX_HSTS_MAX_AGE=hsts)
    p = subprocess.run(["bash", render], env=env, capture_output=True, text=True)
    return p, out

def load(out):
    # The header comment is YAML-safe; parse both rendered files.
    static = yaml.safe_load(open(os.path.join(out, "traefik.yml")))
    tls = yaml.safe_load(open(os.path.join(out, "dynamic", "tls.yml")))
    text = open(os.path.join(out, "traefik.yml")).read() + open(os.path.join(out, "dynamic", "tls.yml")).read()
    return static, tls, text

modes = {
    "self_signed": ("self_signed", "tetrix.test", "dev"),
    "acme": ("acme", "edge.tetrix.deskree.com", "cloud"),
}
for name, (mode, host, deploy) in modes.items():
    for hsts in ("", "31536000"):
        label = f"{name}, HSTS {'on' if hsts else 'off'}"
        p, out = run(mode, hsts, host, deploy)
        if p.returncode != 0:
            bad(f"{label}: renderer failed: {p.stderr.strip()}")
            continue
        try:
            static, tls, text = load(out)
        except Exception as e:  # noqa: BLE001
            bad(f"{label}: rendered config does not parse: {e}")
            continue
        floor = (((tls.get("tls") or {}).get("options") or {}).get("default") or {}).get("minVersion")
        if floor == "VersionTLS12":
            ok(f"{label}: tls.options.default.minVersion is VersionTLS12")
        else:
            bad(f"{label}: tls.options.default.minVersion is {floor!r}, want VersionTLS12")
        if "curvePreferences" in text:
            bad(f"{label}: curvePreferences is rendered (an explicit curve list would drop the default post-quantum group)")
        else:
            ok(f"{label}: no curvePreferences key")
        wsec = (static.get("entryPoints") or {}).get("websecure") or {}
        mw = ((wsec.get("http") or {}).get("middlewares")) or []
        sts = ((((tls.get("http") or {}).get("middlewares") or {}).get("security-headers") or {}).get("headers") or {}).get("stsSeconds")
        if hsts:
            if mw == ["security-headers@file"] and sts == int(hsts):
                ok(f"{label}: websecure carries security-headers, stsSeconds={sts}")
            else:
                bad(f"{label}: expected websecure middlewares ['security-headers@file'] and stsSeconds={hsts}, got {mw!r} / {sts!r}")
            extra = ((((tls.get("http") or {}).get("middlewares") or {}).get("security-headers") or {}).get("headers") or {})
            if set(extra) != {"stsSeconds"}:
                bad(f"{label}: HSTS must set only stsSeconds (no subdomains, no preload), got {sorted(extra)}")
        else:
            if mw or sts is not None or "security-headers" in text:
                bad(f"{label}: HSTS is off but security-headers is rendered")
            else:
                ok(f"{label}: no HSTS rendered")
        if mode == "acme":
            cr = ((wsec.get("http") or {}).get("tls") or {}).get("certResolver")
            if cr != "letsencrypt":
                bad(f"{label}: websecure lost its certResolver (got {cr!r})")
            else:
                ok(f"{label}: websecure keeps the letsencrypt certResolver")

for value in ("abc", "1000000000", "-1", "10;rm", "1.5", " 5"):
    p, _ = run("self_signed", value, "tetrix.test", "dev")
    if p.returncode == 2:
        ok(f"TETRIX_HSTS_MAX_AGE={value!r} is refused")
    else:
        bad(f"TETRIX_HSTS_MAX_AGE={value!r} was not refused (exit {p.returncode})")

shutil.rmtree(scratch, ignore_errors=True)
sys.exit(1 if failures else 0)
PY
}

# ── Runtime check ─────────────────────────────────────────────────────────────

# Pure verdicts over captured output, so --self-test can feed them bad input.
verdict_redirect()   { printf '%s' "$1" | tr -d '\r' | awk 'NR==1{c=$2} tolower($1)=="location:"{l=$2} END{exit !(c ~ /^30[1278]$/ && l ~ /^https:\/\//)}'; }
verdict_tls11_refused() { printf '%s' "$1" | grep -qi 'alert protocol version'; }
verdict_tls12_ok()   { printf '%s' "$1" | grep -q 'Protocol version: TLSv1.2'; }
verdict_pq_group()   { printf '%s' "$1" | grep -q 'Negotiated TLS1.3 group: X25519MLKEM768'; }
# Positive: the stub must have logged exactly the internal-deny rewrite. A 301, an
# empty response or a curl failure all fail this, as does the raw path reaching the stub.
verdict_path_denied() { printf '%s' "$1" | grep -q '^GET /__tetrix/not-routed '; }
verdict_status_200() { printf '%s' "$1" | tr -d '\r' | grep -qE '^HTTP/[0-9.]+ 200'; }
verdict_has_hsts()   { printf '%s' "$1" | tr -d '\r' | grep -qi '^strict-transport-security: max-age=31536000$'; }

runtime_checks() {
  command -v docker >/dev/null 2>&1 || { bad "docker is not available, the runtime check cannot run"; return; }
  local image
  image="${EDGE_IMAGE:-}"
  [ -n "$image" ] || image="$(python3 -c 'import sys,yaml;print(yaml.safe_load(open(sys.argv[1]))["services"]["traefik"]["image"])' "${ROOT}/docker-compose.yml")" \
    || { bad "cannot read the traefik image from docker-compose.yml"; return; }

  names=()
  work="$(mktemp -d "${TMPDIR:-/tmp}/assert-compose-edge.XXXXXX")"
  # One unique prefix per run, so cleanup can only ever name what this run created.
  run_id="$$-$(LC_ALL=C tr -dc 'a-z0-9' </dev/urandom | head -c 8)"
  prefix="assert-compose-edge-${run_id}"
  net="${prefix}-net"
  net_created=no
  # Removes exactly what this run created: the containers in names[] (exact names),
  # its own network and its own temp directory. No pattern, no prune.
  cleanup() {
    for n in "${names[@]:-}"; do [ -n "$n" ] && docker rm -f "$n" >/dev/null 2>&1; done
    [ "$net_created" = yes ] && docker network rm "$net" >/dev/null 2>&1
    rm -rf "${work:?}"
  }
  trap cleanup EXIT

  # Pull with a bounded retry so a registry blip is not a red check.
  pull_retry() {
    local ref="$1" a
    for a in 1 2 3; do
      docker image inspect "$ref" >/dev/null 2>&1 && return 0
      docker pull -q "$ref" >/dev/null 2>&1 && return 0
      sleep $((a * 3))
    done
    bad "could not pull ${ref}"; return 1
  }
  pull_retry "$image" || return
  pull_retry "$STUB_IMAGE" || return
  pull_retry "$CLIENT_IMAGE" || return

  mkdir -p "${work}/certs" "${work}/traefik"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 1 \
    -subj "/CN=${HOST_NAME}" -keyout "${work}/certs/key.pem" -out "${work}/certs/cert.pem" >/dev/null 2>&1 \
    || { bad "could not generate the throwaway certificate"; return; }
  chmod 0644 "${work}/certs/key.pem"

  # The real route templates, with the stub backends' hostnames on the network.
  local d="${work}/traefik/dynamic" tpl="${ROOT}/traefik/dynamic"
  mkdir -p "$d"
  for t in routes routes-collectors; do
    TETRIX_HOST="$HOST_NAME" FRONTEND_UPSTREAM="http://frontend:3000" \
      envsubst '${TETRIX_HOST} ${FRONTEND_UPSTREAM}' < "${tpl}/${t}.yml.tpl" > "${d}/${t}.yml" \
      || { bad "could not render ${t}.yml.tpl"; return; }
  done

  docker network create "$net" >/dev/null 2>&1 || { bad "could not create a docker network"; return; }
  net_created=yes

  start_stub() { # <alias> <port>
    local n="${prefix}-$1"
    docker run -d --name "$n" --network "$net" --network-alias "$1" -e "WHOAMI_PORT_NUMBER=$2" "$STUB_IMAGE" >/dev/null 2>&1 \
      || { bad "could not start the $1 stub"; return 1; }
    names+=("$n")
  }
  start_stub gateway 4181 || return
  start_stub collectors-api 8080 || return

  # edge <label> <hsts-max-age>: render and start Traefik, echo its container name.
  start_edge() {
    local label="$1" hsts="$2" out="${work}/traefik-${1}"
    rm -rf "$out"; mkdir -p "${out}/dynamic"
    cp "${d}/routes.yml" "${d}/routes-collectors.yml" "${out}/dynamic/"
    TETRIX_TLS_MODE=self_signed TETRIX_HOST="$HOST_NAME" TETRIX_TRAEFIK_DIR="$out" \
      TETRIX_DEPLOYMENT_MODE=dev TETRIX_HSTS_MAX_AGE="$hsts" bash "${ROOT}/scripts/render-traefik-tls.sh" >/dev/null \
      || { bad "renderer failed for ${label}"; return 1; }
    local n="${prefix}-traefik-${label}"
    docker run -d --name "$n" --network "$net" --network-alias edge-"$label" -p 127.0.0.1::80 \
      -v "${out}/traefik.yml:/etc/traefik/traefik.yml:ro" -v "${out}/dynamic:/etc/traefik/dynamic:ro" \
      -v "${work}/certs:/certs:ro" "$image" >/dev/null 2>&1 \
      || { bad "could not start ${image}"; return 1; }
    names+=("$n")
    for _ in $(seq 1 40); do
      docker exec "$n" traefik healthcheck --ping >/dev/null 2>&1 && return 0
      sleep 0.5
    done
    bad "Traefik (${label}) did not become healthy: $(docker logs --tail 5 "$n" 2>&1 | tr '\n' ' ')"
    return 1
  }

  # One long-lived OpenSSL 3.5 client on the network; packages are installed once.
  client="${prefix}-client"
  docker run -d --name "$client" --network "$net" "$CLIENT_IMAGE" sleep 900 >/dev/null 2>&1 \
    || { bad "could not start the client container"; return 1; }
  names+=("$client")
  local a installed=no
  for a in 1 2 3; do
    if docker exec "$client" sh -c 'timeout 90 apk add -q --no-cache openssl curl' >/dev/null 2>&1; then installed=yes; break; fi
    sleep $((a * 3))
  done
  [ "$installed" = yes ] || { bad "could not install openssl and curl in the client"; return 1; }
  # in_client <script>: run a command in that client.
  in_client() { docker exec "$client" timeout 60 sh -c "$1" 2>&1; }
  EDGE="edge-off"
  start_edge off "" || return
  local nport
  nport="$(docker port "${prefix}-traefik-off" 80/tcp | head -1 | sed 's/.*://')"

  # Redirect, from the host side (cleartext only ever goes to the local container).
  local r
  r="$(curl -sI --max-time 10 -H "Host: ${HOST_NAME}" "http://127.0.0.1:${nport}/")"
  verdict_redirect "$r" && ok "http:// redirects to https://" || bad "http:// did not redirect to https:// (got: $(printf '%s' "$r" | head -2 | tr '\r\n' '  '))"

  local c
  c="$(in_client "echo | openssl s_client -connect ${EDGE}:443 -servername ${HOST_NAME} -tls1_2 -brief 2>&1")"
  printf '%s' "$c" | grep -q 'Protocol version: TLSv1.2' && ok "TLS 1.2 is accepted" || bad "TLS 1.2 handshake failed: $(printf '%s' "$c" | head -3 | tr '\n' ' ')"

  c="$(in_client "echo | openssl s_client -connect ${EDGE}:443 -servername ${HOST_NAME} -tls1_1 -cipher 'DEFAULT:@SECLEVEL=0' 2>&1")"
  verdict_tls11_refused "$c" && ok "TLS 1.1 is refused by the server (protocol version alert)" || bad "TLS 1.1 was not refused with a protocol version alert: $(printf '%s' "$c" | head -3 | tr '\n' ' ')"

  c="$(in_client "openssl version; echo | openssl s_client -connect ${EDGE}:443 -servername ${HOST_NAME} -brief 2>&1")"
  verdict_pq_group "$c" && ok "an OpenSSL 3.5 client negotiates X25519MLKEM768 by default" || bad "X25519MLKEM768 was not negotiated: $(printf '%s' "$c" | head -4 | tr '\n' ' ')"

  # Path handling, with the real router rules. The control proves the stub sees
  # what it should; the dot-segment request must not reach it as the internal path.
  c="$(in_client "curl -sk --max-time 10 --path-as-is --resolve ${HOST_NAME}:443:\$(getent hosts ${EDGE} | cut -d' ' -f1) https://${HOST_NAME}/hooks/probe")"
  printf '%s' "$c" | grep -q '^GET /hooks/probe' && ok "control: /hooks/probe reaches the collectors stub" || bad "control request did not reach the stub: $(printf '%s' "$c" | head -2 | tr '\n' ' ')"
  local p
  for p in '/hooks/../api/v1/internal/x' '/hooks/%2e%2e/api/v1/internal/x'; do
    c="$(in_client "curl -sk --max-time 10 --path-as-is --resolve ${HOST_NAME}:443:\$(getent hosts ${EDGE} | cut -d' ' -f1) 'https://${HOST_NAME}${p}'")"
    if verdict_path_denied "$c"; then ok "${p} is resolved before routing and lands on the internal-deny router"
    else bad "${p} did not land on the internal-deny router: $(printf '%s' "$c" | grep -m1 -E '^GET|^HTTP' || echo 'no response')"; fi
  done

  # HSTS off by default, on when asked.
  c="$(in_client "curl -skI --max-time 10 --resolve ${HOST_NAME}:443:\$(getent hosts ${EDGE} | cut -d' ' -f1) https://${HOST_NAME}/hooks/probe")"
  if ! verdict_status_200 "$c"; then bad "HSTS-off check got no HTTP 200 response: $(printf '%s' "$c" | head -2 | tr '\r\n' '  ')"
  elif verdict_has_hsts "$c"; then bad "Strict-Transport-Security is present although HSTS is off"
  else ok "a real 200 response carries no Strict-Transport-Security when TETRIX_HSTS_MAX_AGE is empty"; fi

  EDGE="edge-on"
  start_edge on 31536000 || return
  c="$(in_client "curl -skI --max-time 10 --resolve ${HOST_NAME}:443:\$(getent hosts ${EDGE} | cut -d' ' -f1) https://${HOST_NAME}/hooks/probe")"
  verdict_has_hsts "$c" && ok "Strict-Transport-Security: max-age=31536000 when TETRIX_HSTS_MAX_AGE=31536000" || bad "Strict-Transport-Security is missing with HSTS on: $(printf '%s' "$c" | head -4 | tr '\r\n' '  ')"
}

# ── Self-test ─────────────────────────────────────────────────────────────────

self_test() {
  local pass=0 st_fail=0
  must_fail() { # <name> <command...>: the command must exit non-zero
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then printf '  SELF-TEST FAIL: %s was not caught\n' "$name"; st_fail=$((st_fail + 1))
    else printf '  self-test ok: %s is caught\n' "$name"; pass=$((pass + 1)); fi
  }
  must_pass() {
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then printf '  self-test ok: %s\n' "$name"; pass=$((pass + 1))
    else printf '  SELF-TEST FAIL: %s\n' "$name"; st_fail=$((st_fail + 1)); fi
  }

  local w; w="$(mktemp -d "${TMPDIR:-/tmp}/assert-compose-edge-st.XXXXXX")"
  trap 'rm -rf "$w"' RETURN
  mkdir_copy() { rm -rf "${w:?}/$1"; mkdir -p "${w}/$1/scripts"; cp -R "${ROOT}/traefik" "${w}/$1/traefik"; cp "${ROOT}/docker-compose.yml" "${w}/$1/"; cp "${ROOT}/scripts/render-traefik-tls.sh" "${w}/$1/scripts/"; }

  mkdir_copy good
  must_pass "the unmodified tree passes the static checks" static_checks "${w}/good"

  mkdir_copy floating
  sed -i.bak -E 's#(image: traefik:v3\.[0-9]+\.[0-9]+)@sha256:[0-9a-f]{64}#\1#' "${w}/floating/docker-compose.yml"
  must_fail "a tag without a digest" static_checks "${w}/floating"

  mkdir_copy minor
  sed -i.bak -E 's#image: traefik:v3\.[0-9]+\.[0-9]+@#image: traefik:v3.8@#' "${w}/minor/docker-compose.yml"
  must_fail "a floating minor tag" static_checks "${w}/minor"

  mkdir_copy curves
  sed -i.bak 's#"      minVersion: VersionTLS12",#"      minVersion: VersionTLS12", "      curvePreferences: [CurveP256]",#' "${w}/curves/scripts/render-traefik-tls.sh"
  must_fail "an explicit curvePreferences" static_checks "${w}/curves"

  mkdir_copy ciphers
  sed -i.bak 's#"      minVersion: VersionTLS12",#"      minVersion: VersionTLS12", "      cipherSuites: [TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256]",#' "${w}/ciphers/scripts/render-traefik-tls.sh"
  must_pass "a TLS 1.2 cipherSuites allow-list is allowed" static_checks "${w}/ciphers"

  mkdir_copy nofloor
  sed -i.bak 's#"      minVersion: VersionTLS12",#"      minVersion: VersionTLS10",#' "${w}/nofloor/scripts/render-traefik-tls.sh"
  must_fail "a TLS floor below 1.2" static_checks "${w}/nofloor"

  mkdir_copy alwayshsts
  sed -i.bak 's#^hsts = .*#hsts = 31536000#' "${w}/alwayshsts/scripts/render-traefik-tls.sh"
  must_fail "HSTS rendered when off" static_checks "${w}/alwayshsts"

  mkdir_copy noval
  sed -i.bak 's#grep -Eq .\^\[0-9\]{1,9}\$.#true#' "${w}/noval/scripts/render-traefik-tls.sh"
  must_fail "an unvalidated HSTS value" static_checks "${w}/noval"

  must_pass "a 301 to https passes the redirect verdict" verdict_redirect $'HTTP/1.1 301 Moved Permanently\r\nLocation: https://tetrix.test/\r\n'
  must_fail "a 200 is not a redirect" verdict_redirect $'HTTP/1.1 200 OK\r\n'
  must_fail "a redirect to http is not enough" verdict_redirect $'HTTP/1.1 301 Moved\r\nLocation: http://tetrix.test/\r\n'
  must_pass "a protocol version alert passes the TLS 1.1 verdict" verdict_tls11_refused "tlsv1 alert protocol version"
  must_fail "a local 'no protocols available' is not a server refusal" verdict_tls11_refused "no protocols available"
  must_fail "a completed TLS 1.1 handshake" verdict_tls11_refused "Protocol version: TLSv1.1"
  must_fail "a handshake that is not TLS 1.2" verdict_tls12_ok "Protocol version: TLSv1.3"
  must_fail "a classical-only group" verdict_pq_group "Negotiated TLS1.3 group: X25519"
  must_pass "the hybrid group" verdict_pq_group "Negotiated TLS1.3 group: X25519MLKEM768"
  must_pass "the internal-deny rewrite passes the path verdict" verdict_path_denied $'Hostname: x\nGET /__tetrix/not-routed HTTP/1.1'
  must_fail "a 301 instead of the rewrite" verdict_path_denied $'HTTP/1.1 301 Moved Permanently\n'
  must_fail "an empty response (curl failed)" verdict_path_denied ""
  must_fail "the internal path reaching the backend" verdict_path_denied $'GET /api/v1/internal/x HTTP/1.1'
  must_fail "a raw encoded dot-segment reaching the backend" verdict_path_denied $'GET /hooks/%2e%2e/api/v1/internal/x HTTP/1.1'
  must_pass "a 200 status line is recognised" verdict_status_200 $'HTTP/2 200\r\nserver: x\r\n'
  must_fail "an empty response is not a 200" verdict_status_200 ""
  must_fail "a 502 is not a 200" verdict_status_200 $'HTTP/2 502\r\n'
  must_pass "an HSTS header is recognised" verdict_has_hsts $'HTTP/2 200\r\nstrict-transport-security: max-age=31536000\r\n'
  must_fail "a missing HSTS header" verdict_has_hsts $'HTTP/2 200\r\n'

  echo "self-test: ${pass} passed, ${st_fail} failed"
  [ "$st_fail" -eq 0 ]
}

# ── Main ──────────────────────────────────────────────────────────────────────

case "${1:-all}" in
  --self-test) self_test; exit $? ;;
  --static)    static_checks "$ROOT" || fail=$((fail + 1)) ;;
  --runtime)   runtime_checks ;;
  all)         static_checks "$ROOT" || fail=$((fail + 1)); runtime_checks ;;
  *) echo "usage: ${SCRIPT##*/} [--static | --runtime | --self-test]" >&2; exit 64 ;;
esac

if [ "$fail" -ne 0 ]; then echo "assert-compose-edge: ${fail} check(s) failed" >&2; exit 1; fi
echo "assert-compose-edge: all checks passed"
