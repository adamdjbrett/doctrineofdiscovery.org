#!/usr/bin/env bash
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
site=https://www.doctrineofdiscovery.org

# Cloudflare sometimes challenges Actions runners. Keep public redirect
# assertions mandatory. For challenged content, verify the TLS origin separately.
used_origin=false
check_url() {
  local url=$1 expected=$2 actual status
  if actual=$(curl -sS -D "$work/headers" --connect-timeout 5 --max-time 10 -o "$work/body" \
    -w '%{http_code} %{redirect_url}' "$url"); then
    if [[ "$actual" == '403 ' && "$url" == "$site/"* && "${GITHUB_ACTIONS:-}" == true ]] &&
       grep -iq '^cf-ray:' "$work/headers"; then
      used_origin=true
      echo "::warning::Cloudflare returned 403 for $url on this runner. Checking xmit directly. Verify public access separately."
      actual=$(curl -sS --connect-to "www.doctrineofdiscovery.org:443:296.xmit.co:443" \
        --connect-timeout 5 --max-time 10 -o "$work/body" -w '%{http_code} %{redirect_url}' "$url") || return 1
    fi
    if [[ "$actual" != "$expected" ]]; then
      echo "$url returned $actual (expected $expected)"
      return 1
    fi
  else
    status=$?
    case $status in
      35|60) echo "$url TLS failed (curl $status). Check the certificate for this hostname." ;;
      *) echo "$url could not be reached (curl $status)." ;;
    esac
    return 1
  fi
}

check_oai() {
  local code
  local fallback=false
  local url
  for url in "$site/oai?verb=Identify" 'https://doctrineofdiscovery.org/oai'; do
    local args=("--connect-timeout" "5")
    if [[ "$url" == */oai ]]; then args+=(--data 'verb=Identify'); fi
    code=$(curl -sS --max-time 20 -D "$work/headers" -o "$work/body" -w '%{http_code}' "${args[@]}" "$url") || return 1
    if [[ "$code" == 403 && "${GITHUB_ACTIONS:-}" == true ]] && grep -iq '^cf-ray:' "$work/headers"; then
      echo "::warning::Cloudflare returned 403 for $url on this runner. Public OAI routing needs an independent check."
      fallback=true
    elif [[ "$code" != 200 ]] || ! grep -Fq "<baseURL>$site/oai</baseURL>" "$work/body"; then
      echo "Unexpected OAI response from $url (HTTP $code)"
      return 1
    fi
  done
  if [[ "$fallback" == true ]]; then
    check_url "$site/oai/records.json" '200 ' || return 1
    node "$(dirname "$0")/check-oai.mjs" "$work/body" || return 1
  fi
}

verify() {
  check_url 'https://doctrineofdiscovery.org/about/?check=deploy' "301 $site/about/?check=deploy" || return 1
  check_url "$site/admin" '301 https://app.pagescms.org/github/adamdjbrett/doctrineofdiscovery.org/master' || return 1
  check_url "$site/admin/" '301 https://app.pagescms.org/github/adamdjbrett/doctrineofdiscovery.org/master' || return 1
  check_oai || return 1
  check_url "$site/" '200 ' || return 1
  grep -Fq "$site" "$work/body" || { echo "Production URL missing from homepage"; return 1; }
  check_url "$site/xmit-release.txt" '200 ' || return 1
  grep -Fxq "$GITHUB_SHA" "$work/body" || { echo "Live release differs from $GITHUB_SHA"; return 1; }
}

for attempt in {1..12}; do
  if verify; then
    echo "Deployment checks passed. Origin fallback used: $used_origin"
    exit 0
  fi
  if (( attempt < 12 )); then sleep 10; fi
done
echo '::error::Public checks failed. Inspect DNS and TLS, then rerun verification without uploading.'
exit 1
