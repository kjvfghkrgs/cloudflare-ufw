#!/usr/bin/env bash
#
# cloudflare-ufw — Sync UFW rules so only Cloudflare IP ranges may connect.
#
# Design goals:
#   * Idempotent  — each run replaces the rules it previously created, so it
#                   is safe to schedule via cron without piling up stale rules.
#   * Fail-closed — if the IP lists cannot be fetched, existing rules are left
#                   untouched instead of being wiped (no accidental lockout /
#                   no firewall left wide open).
#   * Validated   — every entry is checked as a CIDR before it reaches ufw.
#
# Configuration (override via environment):
#   CF_COMMENT   Tag used to mark managed rules   (default: cloudflare-ufw)
#   CF_PORTS     Restrict to ports, e.g. "80,443" (default: all ports)
#   CF_PROTO     Protocol                          (default: tcp)
#   CF_IPV4_URL  Source for IPv4 ranges
#   CF_IPV6_URL  Source for IPv6 ranges
#
# Usage:
#   sudo ./cloudflare-ufw.sh                 # allow Cloudflare on all ports
#   sudo CF_PORTS=80,443 ./cloudflare-ufw.sh # restrict to HTTP/HTTPS

set -euo pipefail

# --- Configuration -----------------------------------------------------------
CF_COMMENT="${CF_COMMENT:-cloudflare-ufw}"
CF_PORTS="${CF_PORTS:-}"
CF_PROTO="${CF_PROTO:-tcp}"
CF_IPV4_URL="${CF_IPV4_URL:-https://www.cloudflare.com/ips-v4}"
CF_IPV6_URL="${CF_IPV6_URL:-https://www.cloudflare.com/ips-v6}"

# --- Helpers -----------------------------------------------------------------
log() { printf '[cloudflare-ufw] %s\n' "$*" >&2; }
die() { printf '[cloudflare-ufw] error: %s\n' "$*" >&2; exit 1; }

require_root() {
  [ "$(id -u)" -eq 0 ] || die "must run as root (try: sudo $0)"
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing dependency: $1"
}

fetch() {
  curl -fsS --retry 3 --retry-delay 2 --max-time 30 "$1"
}

# Accept only well-formed IPv4/IPv6 CIDR notation.
is_cidr() {
  case "$1" in
    *:*) printf '%s' "$1" | grep -Eq '^[0-9A-Fa-f:]+/[0-9]{1,3}$' ;;
    *)   printf '%s' "$1" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$' ;;
  esac
}

# Delete every rule tagged with CF_COMMENT, highest index first so the
# remaining rule numbers stay valid as we go.
remove_managed_rules() {
  local nums
  nums="$(ufw status numbered 2>/dev/null \
    | grep -F "# $CF_COMMENT" \
    | sed -E 's/^\[[[:space:]]*([0-9]+)\].*/\1/' \
    | sort -rn)" || true
  [ -n "$nums" ] || return 0
  local n
  for n in $nums; do
    yes | ufw delete "$n" >/dev/null 2>&1 || true
  done
  log "removed previous managed rules"
}

# --- Main --------------------------------------------------------------------
main() {
  case "${1:-}" in
    -h|--help) sed -n '3,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  esac

  require_root
  require_cmd curl
  require_cmd ufw

  log "fetching Cloudflare IP ranges"
  local v4 v6
  v4="$(fetch "$CF_IPV4_URL")" || die "failed to fetch IPv4 ranges; rules left unchanged"
  v6="$(fetch "$CF_IPV6_URL")" || die "failed to fetch IPv6 ranges; rules left unchanged"

  # Validate before touching the firewall.
  local ips=() ip
  while IFS= read -r ip; do
    [ -n "$ip" ] || continue
    if is_cidr "$ip"; then
      ips+=("$ip")
    else
      log "skipping malformed entry: $ip"
    fi
  done <<< "$v4
$v6"

  [ "${#ips[@]}" -gt 0 ] || die "no valid IP ranges fetched; aborting"
  log "validated ${#ips[@]} ranges"

  remove_managed_rules

  local port_spec=()
  [ -n "$CF_PORTS" ] && port_spec=(to any port "$CF_PORTS")
  for ip in "${ips[@]}"; do
    ufw allow proto "$CF_PROTO" from "$ip" "${port_spec[@]+"${port_spec[@]}"}" \
      comment "$CF_COMMENT" >/dev/null
  done
  log "installed ${#ips[@]} rules${CF_PORTS:+ (ports: $CF_PORTS)}"

  ufw reload >/dev/null
  log "done"
}

main "$@"
