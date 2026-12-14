#!/usr/bin/env bash
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
site=https://www.doctrineofdiscovery.org

check_url() {
  local url=$1 expected=$2 actual status
  if actual=$(curl -sS --connect-timeout 5 --max-time 10 -o "$work/body" \
    -w '%{http_code} %{redirect_url}' "$url"); then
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

verify() {
  check_url 'https://doctrineofdiscovery.org/about/?check=deploy' "301 $site/about/?check=deploy" || return 1
  check_url "$site/admin" '301 https://app.pagescms.org/github/adamdjbrett/doctrineofdiscovery.org/master' || return 1
  check_url "$site/admin/" '301 https://app.pagescms.org/github/adamdjbrett/doctrineofdiscovery.org/master' || return 1
  check_url "$site/oai?verb=Identify" '200 ' || return 1
  grep -Fq '<Identify>' "$work/body" || return 1
  curl -fsS --max-time 15 --data 'verb=Identify' https://doctrineofdiscovery.org/oai -o "$work/body" || return 1
  grep -Fq '<Identify>' "$work/body" || return 1
  check_url "$site/" '200 ' || return 1
  grep -Fq "$site" "$work/body" || { echo "Production URL missing from homepage"; return 1; }
  check_url "$site/xmit-release.txt" '200 ' || return 1
  grep -Fxq "$GITHUB_SHA" "$work/body" || { echo "Live release differs from $GITHUB_SHA"; return 1; }
}

for attempt in {1..12}; do
  if verify; then
    echo "Verified $site and public routing."
    exit 0
  fi
  if (( attempt < 12 )); then sleep 10; fi
done
echo '::error::Public checks failed. Inspect DNS and TLS, then rerun verification without uploading.'
exit 1
