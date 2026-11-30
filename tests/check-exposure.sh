#!/usr/bin/env bash
# Exposure check for docker-compose.yml, run by CI and by `make check`.
# Proves, on the rendered compose config (no container is started):
#   (a) the stack refuses to render without GRAFANA_ADMIN_PASSWORD,
#   (b) ... or with it empty,
#   (c) by default every published port of every service is bound to 127.0.0.1,
#   (d) BIND_ADDRESS=0.0.0.0 opens them deliberately.
# Hermetic: an empty environment (env -i), a temporary env file and project directory, so a local .env or an
# exported variable cannot mask a case.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=0

# .env.example without the two variables under test; each case appends its own values.
grep -v -E '^(GRAFANA_ADMIN_PASSWORD|BIND_ADDRESS)=' "$root/.env.example" > "$tmp/base.env"

render() { # $1 = env file; prints the config as JSON on stdout, errors on stderr
  env -i HOME="$HOME" PATH="$PATH" docker compose --project-directory "$tmp" -f "$root/docker-compose.yml" \
    --env-file "$1" config --format json
}

refuses() { # $1 = case label, $2 = env file
  if render "$2" > "$tmp/out.json" 2> "$tmp/err.txt"; then
    echo "FAIL ($1): the config rendered without a Grafana admin password"; failures=$((failures + 1))
  elif ! grep -q 'GRAFANA_ADMIN_PASSWORD' "$tmp/err.txt"; then
    echo "FAIL ($1): the config failed, but not on GRAFANA_ADMIN_PASSWORD: $(head -c 300 "$tmp/err.txt")"; failures=$((failures + 1))
  else
    echo "ok   ($1): refused: $(head -c 160 "$tmp/err.txt")"
  fi
}

binds() { # $1 = case label, $2 = env file, $3 = expected host IP
  if ! render "$2" > "$tmp/out.json" 2> "$tmp/err.txt"; then
    echo "FAIL ($1): the config did not render: $(head -c 300 "$tmp/err.txt")"; failures=$((failures + 1)); return
  fi
  if python3 -I - "$tmp/out.json" "$3" <<'PY'
import json, sys
config, want = json.load(open(sys.argv[1])), sys.argv[2]
ports = [(name, p) for name, svc in config["services"].items() for p in svc.get("ports", [])]
bad = [f"{name}:{p.get('published')} on {p.get('host_ip') or 'all interfaces'}" for name, p in ports if p.get("host_ip") != want]
if len(ports) < 8:  # 8 published ports today; fewer means a service lost its ports and this check got weaker
    print(f"  only {len(ports)} published ports found, expected at least 8"); sys.exit(1)
if bad:
    print("  " + "; ".join(bad)); sys.exit(1)
print(f"  {len(ports)} published ports, all on {want}")
PY
  then echo "ok   ($1)"; else echo "FAIL ($1): not every published port is on $3"; failures=$((failures + 1)); fi
}

cp "$tmp/base.env" "$tmp/a.env"
refuses "a: password unset" "$tmp/a.env"

{ cat "$tmp/base.env"; echo 'GRAFANA_ADMIN_PASSWORD='; } > "$tmp/b.env"
refuses "b: password empty" "$tmp/b.env"

{ cat "$tmp/base.env"; echo 'GRAFANA_ADMIN_PASSWORD=check-exposure-only'; } > "$tmp/c.env"
binds "c: default bind" "$tmp/c.env" 127.0.0.1

{ cat "$tmp/c.env"; echo 'BIND_ADDRESS=0.0.0.0'; } > "$tmp/d.env"
binds "d: BIND_ADDRESS=0.0.0.0" "$tmp/d.env" 0.0.0.0

if [ "$failures" -ne 0 ]; then echo "CHECK-EXPOSURE: $failures failure(s)"; exit 1; fi
echo "CHECK-EXPOSURE: 0 failure(s)"
