#!/usr/bin/env bash
# deploy-site.sh — Upload a built (and cache-busted) Flutter web bundle to a
# shared web hosting over SFTP, then check the live site serves the new build.
#
# Usage:
#   deploy-site.sh <web_dir>
#
# Configuration (environment variables — nothing client-specific is hardcoded):
#   FTP_HOST         SFTP host, e.g. ftp.cluster121.hosting.ovh.net     (required)
#   FTP_USER         SFTP login                                          (required)
#   LFTP_PASSWORD    SFTP password — read by `lftp --env-password`, so it never
#                    appears in a command line or in the CI log         (required)
#   FTP_KNOWN_HOSTS  known_hosts file pinning the server's host keys     (required)
#   SITE_URL         public URL used for the post-deploy check          (required)
#   FTP_REMOTE_DIR   remote web root, relative to the login home (default: www)
#   FTP_DRY_RUN      anything but the exact string "false" = dry run: list the
#                    remote root and print what would be uploaded, send nothing.
#                    Fail-safe default: a missing variable never deploys.
#
# Safety rules:
#   - Never deletes a remote file (no --delete): unknown files on the server stay.
#   - Host key is pinned (StrictHostKeyChecking=yes): an unknown or changed key aborts.
#   - Entry files (service worker, bootstrap, index.html) are uploaded LAST, so a
#     visitor never gets an index.html pointing to a main.dart.js not yet uploaded.

set -euo pipefail

WEB_DIR="$(cd "${1:?usage: deploy-site.sh <web_dir>}" && pwd)"
: "${FTP_HOST:?FTP_HOST is required}"
: "${FTP_USER:?FTP_USER is required}"
: "${LFTP_PASSWORD:?LFTP_PASSWORD is required}"
: "${FTP_KNOWN_HOSTS:?FTP_KNOWN_HOSTS is required}"
: "${SITE_URL:?SITE_URL is required}"
REMOTE_DIR="${FTP_REMOTE_DIR:-www}"
DRY_RUN=true
[[ "${FTP_DRY_RUN:-}" == "false" ]] && DRY_RUN=false

# Entry files, in upload order: index.html must be the very last one.
ENTRY_FILES=(flutter_service_worker.js flutter_bootstrap.js index.html)

# --- 1. Input validation -----------------------------------------------------
# Security: host, user and remote dir are interpolated into an lftp script, so
# restrict them to a safe charset — a quote or ';' could inject lftp commands.
SAFE='^[A-Za-z0-9._-]+$'
[[ "$FTP_HOST" =~ $SAFE ]]   || { echo "ERROR: FTP_HOST has unexpected characters" >&2; exit 1; }
[[ "$FTP_USER" =~ $SAFE ]]   || { echo "ERROR: FTP_USER has unexpected characters" >&2; exit 1; }
[[ "$REMOTE_DIR" =~ ^[A-Za-z0-9._/-]+$ && "$REMOTE_DIR" != *..* ]] \
  || { echo "ERROR: FTP_REMOTE_DIR has unexpected characters" >&2; exit 1; }
[[ -s "$FTP_KNOWN_HOSTS" ]] || { echo "ERROR: known_hosts file missing or empty: $FTP_KNOWN_HOSTS" >&2; exit 1; }

# The bundle must be complete: without local.env the live app loses its Google
# Maps key and backend URLs; without the build id the post-deploy check is blind.
for f in "${ENTRY_FILES[@]}" main.dart.js assets/local.env .last_build_id; do
  [[ -s "$WEB_DIR/$f" ]] || { echo "ERROR: $WEB_DIR/$f missing or empty — incomplete build" >&2; exit 1; }
done
BUILD_ID="$(cut -c1-8 "$WEB_DIR/.last_build_id")"
grep -q "main.dart.js?v=$BUILD_ID" "$WEB_DIR/index.html" \
  || { echo "ERROR: index.html is not cache-busted with ?v=$BUILD_ID — run cache-bust.sh first" >&2; exit 1; }

echo "== Deploy $WEB_DIR → sftp://$FTP_HOST/$REMOTE_DIR (build $BUILD_ID, dry-run: $DRY_RUN)"

# --- 2. Build the lftp script --------------------------------------------------
# The password is NOT in this script: `open --env-password` reads LFTP_PASSWORD.
EXCLUDES=""
for f in "${ENTRY_FILES[@]}"; do
  EXCLUDES+=" --exclude '^${f//./\\.}\$'"
done

LFTP_SCRIPT="$(mktemp)"
CLEANUP_SCRIPT="$(mktemp)"
REMOTE_LIST="$(mktemp)"
trap 'rm -f "$LFTP_SCRIPT" "$CLEANUP_SCRIPT" "$REMOTE_LIST"' EXIT

# Connection header shared by every lftp script below. The password is not in
# it: `open --env-password` reads LFTP_PASSWORD.
lftp_header() {
  echo "set cmd:fail-exit yes"
  echo "set net:max-retries 3"
  echo "set net:timeout 30"
  echo "set sftp:auto-confirm no"
  # Upload each file under a temporary name (".in.<name>") and rename it when
  # complete, so the web server never serves a half-written main.dart.js.
  echo "set xfer:use-temp-file yes"
  echo "set sftp:connect-program \"ssh -a -x -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$FTP_KNOWN_HOSTS\""
  echo "open --env-password -u $FTP_USER sftp://$FTP_HOST"
  echo "cd $REMOTE_DIR"
}

# remove_stale_temp_files — delete the ".in.<name>" temporary files that an
# interrupted upload left on the server. OVH refuses to overwrite them, so one
# leftover blocks the upload of <name> on every later run.
# Safety: a remote file is deleted only if its name starts with ".in." AND the
# bundle being deployed has the matching <name> in the same folder, so nothing
# else on the server can be touched. Remote names are never printed (public log).
remove_stale_temp_files() {
  { lftp_header; echo "find ."; } > "$CLEANUP_SCRIPT"
  lftp -f "$CLEANUP_SCRIPT" > "$REMOTE_LIST" || { echo "   could not list the server for leftover temp files, skipping cleanup"; return 0; }

  local count=0 path dir base target
  { lftp_header
    while IFS= read -r path; do
      path="${path#./}"
      base="${path##*/}"
      [[ "$base" == .in.?* ]] || continue
      dir="${path%"$base"}"
      target="${dir}${base#.in.}"
      [[ -f "$WEB_DIR/$target" ]] || continue
      # Quote for lftp: the path comes from our own bundle's file names.
      echo "rm \"${path//\"/\\\"}\""
      count=$((count + 1))
    done < "$REMOTE_LIST"
  } > "$CLEANUP_SCRIPT"

  if (( count == 0 )); then
    return 0
  fi
  echo "   removing $count leftover temporary file(s) from an earlier interrupted upload"
  lftp -f "$CLEANUP_SCRIPT" || echo "   some leftover temp files could not be removed"
}

{
  lftp_header
  if $DRY_RUN; then
    # No remote listing here on purpose: CI logs of a public repo are public,
    # and the server may hold files whose names should not be exposed.
    echo "mirror --reverse --dry-run --no-perms$EXCLUDES \"$WEB_DIR\" ."
    for f in "${ENTRY_FILES[@]}"; do echo "echo \"would put (last): $f\""; done
  else
    # Pass 1: everything except entry files. Pass 2: entry files, in order.
    # --parallel=2: OVH shared hosting rejected a burst of uploads at 4 (2026-12-08).
    echo "mirror --reverse --no-perms --parallel=2 --verbose$EXCLUDES \"$WEB_DIR\" ."
    echo "lcd \"$WEB_DIR\""
    for f in "${ENTRY_FILES[@]}"; do echo "put $f"; done
  fi
} > "$LFTP_SCRIPT"

# --- 3. Run it -----------------------------------------------------------------
# The server can refuse a few uploads in a short burst (generic SFTP "Failure",
# not a network error, so lftp does not retry them itself). Re-running the whole
# script is safe: mirror only re-sends files that still differ, and the entry
# files are sent only after a mirror pass with no error.
MAX_ATTEMPTS=3
for attempt in $(seq 1 "$MAX_ATTEMPTS"); do
  # Before each real attempt: a refused upload from the previous attempt (or
  # run) may have left a temp file that would block the same file again.
  $DRY_RUN || remove_stale_temp_files
  if lftp -f "$LFTP_SCRIPT"; then
    break
  fi
  if (( attempt == MAX_ATTEMPTS )); then
    echo "ERROR: upload still failing after $MAX_ATTEMPTS attempts — entry files were NOT sent, the live site keeps its previous index.html." >&2
    exit 1
  fi
  echo "   upload had errors (attempt $attempt/$MAX_ATTEMPTS), retrying in 15 s"
  sleep 15
done

if $DRY_RUN; then
  echo "== Dry run only: nothing was uploaded. Set the repository variable FTP_DRY_RUN=false to deploy for real."
  # Visible annotation on the run page, so a green-but-not-deployed run is noticed.
  echo "::warning::Dry run — the live site was NOT updated (FTP_DRY_RUN is not 'false')."
  exit 0
fi

# --- 4. Post-deploy check -------------------------------------------------------
# a) the live index.html references this build; b) the live main.dart.js is
# byte-identical to the uploaded one. Retries absorb a short server-side delay.
echo "-- checking $SITE_URL serves build $BUILD_ID"
LOCAL_SUM="$(sha256sum "$WEB_DIR/main.dart.js" | cut -d' ' -f1)"
for attempt in 1 2 3 4 5; do
  # Download first, then grep: `curl | grep -q` under pipefail can report a
  # false failure when grep exits early and curl gets SIGPIPE.
  # `|| true`: a transient HTTP error must lead to a retry, not a silent set -e exit.
  LIVE_INDEX="$(curl -fsS --max-time 30 "$SITE_URL/index.html?check=$BUILD_ID-$attempt" || true)"
  if [[ "$LIVE_INDEX" == *"main.dart.js?v=$BUILD_ID"* ]]; then
    LIVE_JS_FILE="$(mktemp)"
    curl -fsS --max-time 120 -o "$LIVE_JS_FILE" "$SITE_URL/main.dart.js?v=$BUILD_ID" || true
    LIVE_SUM="$(sha256sum "$LIVE_JS_FILE" | cut -d' ' -f1)"
    rm -f "$LIVE_JS_FILE"
    if [[ "$LIVE_SUM" == "$LOCAL_SUM" ]]; then
      echo "== Live site OK: index.html and main.dart.js match build $BUILD_ID"
      exit 0
    fi
  fi
  echo "   not live yet (attempt $attempt/5), retrying in 10 s"
  sleep 10
done
echo "ERROR: $SITE_URL does not serve build $BUILD_ID after upload — check the server manually." >&2
exit 1
