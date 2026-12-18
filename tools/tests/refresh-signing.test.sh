#!/bin/bash
#
# Tests for tools/refresh-signing.sh.
#
# The script touches the machine in ways a test must never repeat for real: it
# deletes cached provisioning profiles, runs xcodebuild and installs on a paired
# iPhone. Every one of those goes through a NOTAS_* override, so each test runs
# in a sandbox, outside the repository, with stub binaries and a fake profile
# folder.
#
# Safety: the run refuses to execute at all if the script has stopped honouring
# NOTAS_DERIVED, because then the sandbox would not isolate the real state.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/tools/refresh-signing.sh"

if ! /usr/bin/grep -q 'NOTAS_DERIVED' "$SCRIPT"; then
    echo "refusing to run: $SCRIPT does not honour NOTAS_DERIVED, so the sandbox is not safe" >&2
    exit 2
fi

pass=0
failed=0
current=""

ok()   { pass=$(( pass + 1 )); }
bad()  { failed=$(( failed + 1 )); printf '  FAIL  %s\n        %s\n' "$current" "$1"; }

assert_eq() {
    if [[ "$1" == "$2" ]]; then ok; else bad "want [$2], got [$1]"; fi
}

assert_status() {
    if [[ "$1" == "$2" ]]; then ok; else bad "want exit $2, got $1"; fi
}

# assert_has <file> <substring> <label>
assert_has() {
    if /usr/bin/grep -qF -- "$2" "$1"; then ok; else bad "$3: '$2' not in $(basename "$1")"; fi
}

assert_lacks() {
    if /usr/bin/grep -qF -- "$2" "$1"; then bad "$3: '$2' unexpectedly in $(basename "$1")"; else ok; fi
}

assert_count() {
    local got
    got="$(/usr/bin/grep -c '^CALL$' "$1" 2>/dev/null || true)"
    if [[ "$got" == "$2" ]]; then ok; else bad "want $2 notification call(s), got $got"; fi
}

# assert_before <file> <first> <second> <label>
assert_before() {
    local a b
    a="$(/usr/bin/grep -nF -- "$2" "$1" | /usr/bin/head -1 | /usr/bin/cut -d: -f1)"
    b="$(/usr/bin/grep -nF -- "$3" "$1" | /usr/bin/head -1 | /usr/bin/cut -d: -f1)"
    if [[ -n "$a" && -n "$b" && "$a" -lt "$b" ]]; then ok; else bad "$4: '$2' (line ${a:-none}) should come before '$3' (line ${b:-none})"; fi
}

assert_empty() {
    if [[ ! -s "$1" ]]; then ok; else bad "$(basename "$1") should be empty, holds: $(/usr/bin/head -3 "$1" | tr '\n' '|')"; fi
}

# --- sandbox ---------------------------------------------------------------

setup() {
    current="$1"
    SANDBOX="$(mktemp -d -t notas-refresh)" || exit 1
    BIN="$SANDBOX/bin"
    DERIVED="$SANDBOX/derived"
    CAPTURE="$SANDBOX/osascript.calls"
    PROFILES="$SANDBOX/profiles"
    mkdir -p "$BIN" "$DERIVED" "$PROFILES"
    : > "$CAPTURE"

    cat > "$BIN/osascript" <<'STUB'
#!/bin/bash
{
    printf 'CALL\n'
    for a in "$@"; do printf 'ARG:%s\n' "$a"; done
    if [[ "${1:-}" == *.osa ]]; then
        printf 'SCRIPT:%s\n' "$(/bin/cat "$1")"
        if [[ "${TEST_OSA_HANG:-0}" == "1" ]]; then /bin/sleep 30; fi
        [[ "${TEST_OSA_FAIL_PHONE:-0}" == "1" ]] && exit 1
    fi
} >> "${TEST_CAPTURE:?}"
exit 0
STUB

    cat > "$BIN/xcodebuild" <<'STUB'
#!/bin/bash
dd=""
while [[ $# -gt 0 ]]; do
    if [[ "$1" == "-derivedDataPath" ]]; then dd="$2"; shift 2; continue; fi
    shift
done
app="$dd/Build/Products/Release-iphoneos/Notas.app"
mkdir -p "$app"
printf 'fake profile\n' > "$app/embedded.mobileprovision"
# Some builds fail for a reason no rerun can fix (a vanished Xcode account), so
# the stub reproduces the exact error text the script has to classify.
if [[ -n "${TEST_BUILD_FAIL_TEXT:-}" ]]; then
    printf '%s\n' "$TEST_BUILD_FAIL_TEXT" >&2
    exit 65
fi
# The account cannot issue a profile without a cached one to fall back on, which
# is exactly the live failure: the build works while a profile is on disk and
# stops working the moment the script throws it away.
if [[ -n "${TEST_BUILD_FAIL_WITHOUT:-}" && ! -e "${TEST_BUILD_FAIL_WITHOUT}" ]]; then
    printf '%s\n' "${TEST_BUILD_FAIL_TEXT:-error: No Accounts: Add a new account in Accounts settings.}" >&2
    exit 65
fi
printf 'BUILD\n' >> "${TEST_CAPTURE:?}"
exit 0
STUB

    cat > "$BIN/security" <<'STUB'
#!/bin/bash
# Stands in for `security cms -D -i <profile>`: prints a plist whose expiry the
# test chose, and carries the bundle id only for this app's own profiles.
target="${!#}"
epoch="${TEST_NEW_EXPIRY:?}"
iso="$(/bin/date -u -r "$epoch" '+%Y-%m-%dT%H:%M:%SZ')"
extra=""
case "${target##*/}" in
    notas.mobileprovision) extra="<key>Name</key><string>dev.hilary.notas</string>" ;;
esac
cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>ExpirationDate</key><date>$iso</date>$extra</dict></plist>
PLIST
STUB

    cat > "$BIN/curl" <<'STUB'
#!/bin/bash
{
    printf 'CALL\n'
    for a in "$@"; do printf 'ARG:%s\n' "$a"; done
} >> "${TEST_CAPTURE:?}"
if [[ "${TEST_CURL_FAIL:-0}" == "1" ]]; then
    echo "curl: (22) The requested URL returned error: 400"
    printf '{"code":40001,"error":"invalid request","topic":"%s"}\n' \
        "${TEST_CURL_FAIL_TOPIC:-notas-secreto}"
    exit 22
fi
exit 0
STUB

    cat > "$BIN/xcrun" <<'STUB'
#!/bin/bash
if [[ "${2:-}" == "device" && "${3:-}" == "install" ]]; then
    counter="${TEST_CAPTURE:?}.installs"
    n=$(( $(/bin/cat "$counter" 2>/dev/null || echo 0) + 1 ))
    printf '%s' "$n" > "$counter"
    if [[ "${TEST_INSTALL_FAIL:-0}" == "1" || "$n" -le "${TEST_INSTALL_FAIL_TIMES:-0}" ]]; then
        echo "devicectl: the device refused the install"
        exit 1
    fi
fi
exit 0
STUB

    chmod +x "$BIN"/*
    printf 'unrelated\n' > "$PROFILES/other.mobileprovision"
    printf 'this app\n' > "$PROFILES/notas.mobileprovision"
}

teardown() { rm -rf "$SANDBOX"; }

run() {
    local -a e=(
        "TEST_CAPTURE=$CAPTURE"
        "NOTAS_DERIVED=$DERIVED"
        "NOTAS_OSASCRIPT=$BIN/osascript"
        "NOTAS_CURL=$BIN/curl"
        "NOTAS_XCODEBUILD=$BIN/xcodebuild"
        "NOTAS_XCRUN=$BIN/xcrun"
        "NOTAS_SECURITY=$BIN/security"
        "NOTAS_PROFILE_DIR=$PROFILES"
        "NOTAS_UDID=00008140-TESTUDID"
        "TEST_NEW_EXPIRY=${TEST_NEW_EXPIRY:-}"
    )
    [[ -n "${NOTAS_IMESSAGE_TO:-}" ]] && e+=("NOTAS_IMESSAGE_TO=$NOTAS_IMESSAGE_TO")
    [[ -n "${TEST_NEW_EXPIRY:-}" ]] && e+=("TEST_NEW_EXPIRY=$TEST_NEW_EXPIRY")
    [[ -n "${TEST_INSTALL_FAIL:-}" ]] && e+=("TEST_INSTALL_FAIL=$TEST_INSTALL_FAIL")
    [[ -n "${TEST_OSA_FAIL_PHONE:-}" ]] && e+=("TEST_OSA_FAIL_PHONE=$TEST_OSA_FAIL_PHONE")
    [[ -n "${TEST_OSA_HANG:-}" ]] && e+=("TEST_OSA_HANG=$TEST_OSA_HANG")
    [[ -n "${TEST_BUILD_FAIL_TEXT:-}" ]] && e+=("TEST_BUILD_FAIL_TEXT=$TEST_BUILD_FAIL_TEXT")
    [[ -n "${TEST_BUILD_FAIL_WITHOUT:-}" ]] && e+=("TEST_BUILD_FAIL_WITHOUT=$TEST_BUILD_FAIL_WITHOUT")
    [[ -n "${NOTAS_IMESSAGE_TIMEOUT:-}" ]] && e+=("NOTAS_IMESSAGE_TIMEOUT=$NOTAS_IMESSAGE_TIMEOUT")
    [[ -n "${NOTAS_NTFY_TOPIC:-}" ]] && e+=("NOTAS_NTFY_TOPIC=$NOTAS_NTFY_TOPIC")
    [[ -n "${NOTAS_NTFY_SERVER:-}" ]] && e+=("NOTAS_NTFY_SERVER=$NOTAS_NTFY_SERVER")
    [[ -n "${TEST_CURL_FAIL:-}" ]] && e+=("TEST_CURL_FAIL=$TEST_CURL_FAIL")
    [[ -n "${TEST_INSTALL_FAIL_TIMES:-}" ]] && e+=("TEST_INSTALL_FAIL_TIMES=$TEST_INSTALL_FAIL_TIMES")
    e+=("NOTAS_XCODEBUILD=${TEST_XCODEBUILD:-$BIN/xcodebuild}")
    [[ -n "${NOTAS_INSTALL_ATTEMPTS:-}" ]] && e+=("NOTAS_INSTALL_ATTEMPTS=$NOTAS_INSTALL_ATTEMPTS")
    e+=("NOTAS_INSTALL_SPACING=${NOTAS_INSTALL_SPACING:-0}")
    [[ -z "${TEST_REAL_CONF_LOOKUP:-}" ]] && e+=("NOTAS_NOTIFY_CONF=$DERIVED/notify.conf")
    [[ -n "${TEST_HOME:-}" ]] && e+=("HOME=$TEST_HOME")
    env "${e[@]}" "$SCRIPT" "$@" > "$SANDBOX/out" 2>&1
    status=$?
}

seed_state() { printf '%s %s\n' "$1" "00008140-TESTUDID" > "$DERIVED/refresh-state"; }

reset_env() {
    unset NOTAS_IMESSAGE_TO TEST_NEW_EXPIRY TEST_INSTALL_FAIL TEST_OSA_FAIL_PHONE \
        TEST_OSA_HANG NOTAS_IMESSAGE_TIMEOUT NOTAS_NTFY_TOPIC NOTAS_NTFY_SERVER \
        TEST_CURL_FAIL TEST_INSTALL_FAIL_TIMES NOTAS_INSTALL_ATTEMPTS NOTAS_INSTALL_SPACING \
        TEST_REAL_CONF_LOOKUP TEST_HOME TEST_CURL_FAIL_TOPIC TEST_BUILD_FAIL_TEXT \
        TEST_BUILD_FAIL_WITHOUT TEST_XCODEBUILD
}

now=$(date +%s)
day=86400

# The early alert promises an hour; read it from the script instead of freezing
# a literal here, so changing the schedule does not mean editing the suite.
agent_hour="$(/usr/bin/awk -F= '/^AGENT_HOUR=/ { print $2; exit }' "$SCRIPT")"

# --- T1: nothing to do, far from the window: silence ------------------------
setup "T1 far from the window sends nothing"
seed_state $(( now + 6 * day ))
TEST_NEW_EXPIRY=$(( now + 13 * day ))
run
assert_status "$status" 0
assert_has "$DERIVED/logs/refresh.log" "Nothing to do." "T1"
assert_empty "$CAPTURE"
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 6 * day )) 00008140-TESTUDID"
assert_eq "$([[ -f "$DERIVED/notify-prep" ]] && echo yes || echo no)" "no"
teardown; reset_env

# --- T2: early alert, once per profile, on the last run before the window ---
setup "T2 early alert fires once and is deduplicated"
seed_state $(( now + 2 * day + 6 * 3600 ))   # refresh_at = now + 6h, inside the lookahead
TEST_NEW_EXPIRY=$(( now + 9 * day ))
printf 'imessage_to=+5215512345678\n' > "$DERIVED/notify.conf"
run
assert_status "$status" 0
assert_has "$DERIVED/logs/refresh.log" "early alert sent" "T2 first run"
assert_count "$CAPTURE" 2                                   # banner + iMessage
assert_has "$CAPTURE" "mañana a las $(printf '%02d:00' "$agent_hour")" "T2 text"
assert_has "$CAPTURE" "+5215512345678" "T2 destination came from notify.conf"
assert_eq "$(/bin/cat "$DERIVED/notify-prep")" "$(( now + 2 * day + 6 * 3600 ))"
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 2 * day + 6 * 3600 )) 00008140-TESTUDID"
run
assert_status "$status" 0
assert_has "$DERIVED/logs/refresh.log" "early alert already sent" "T2 second run"
assert_count "$CAPTURE" 2                                   # nothing new
teardown; reset_env

# --- T3: due, refresh succeeds: state moves, phone learns the new date ------
setup "T3 success updates state and alerts the phone"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
NOTAS_IMESSAGE_TO="+5215512345678"
run
assert_status "$status" 0
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 8 * day )) 00008140-TESTUDID"
assert_has "$DERIVED/logs/refresh.log" "OK: Notas is signed until" "T3"
assert_has "$DERIVED/logs/refresh.log" "relaunched dev.hilary.notas" "T3"
assert_has "$CAPTURE" "re-firmada hasta" "T3 phone text"
assert_has "$DERIVED/logs/refresh.log" "phone alert sent to" "T3"
assert_eq "$([[ -f "$PROFILES/other.mobileprovision" ]] && echo kept || echo gone)" "kept"
assert_eq "$([[ -f "$PROFILES/notas.mobileprovision" ]] && echo kept || echo gone)" "gone"
assert_eq "$([[ -f "$DERIVED/profiles-backup/notas.mobileprovision" ]] && echo kept || echo gone)" "kept"
teardown; reset_env

# --- T4: due, install fails: state holds, phone gets the reason -------------
setup "T4 failed install leaves state alone and alerts the phone"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
TEST_INSTALL_FAIL=1
NOTAS_INSTALL_ATTEMPTS=3
NOTAS_IMESSAGE_TO="+5215512345678"
run
assert_status "$status" 1
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 1 * day )) 00008140-TESTUDID"
assert_has "$DERIVED/logs/refresh.log" "FAILED: the install failed" "T4"
assert_has "$DERIVED/logs/refresh.log" "after 3 attempts" "T4 attempt count"
assert_count "$CAPTURE" 4          # 2 alerts x (macOS banner + phone)
assert_has "$CAPTURE" "No se pudo re-firmar" "T4 phone text"
teardown; reset_env

# --- T5: no destination configured: banner only, said out loud in the log ---
setup "T5 without a destination only the banner is used"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
NOTAS_INSTALL_ATTEMPTS=3
run
assert_status "$status" 0
assert_count "$CAPTURE" 2          # starting alert + outcome, banner only
assert_has "$DERIVED/logs/refresh.log" "phone alert skipped: no ntfy_topic and no imessage_to" "T5"
assert_has "$DERIVED/logs/refresh.log" "OK: Notas is signed until" "T5"
teardown; reset_env

# --- T6: --force keeps beating the schedule (pre-existing behaviour) -------
setup "T6 --force refreshes even when nothing is due"
seed_state $(( now + 6 * day ))
TEST_NEW_EXPIRY=$(( now + 13 * day ))
run --force
assert_status "$status" 0
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 13 * day )) 00008140-TESTUDID"
assert_lacks "$DERIVED/logs/refresh.log" "Nothing to do." "T6"
teardown; reset_env

# --- T7: a broken phone channel never blocks the refresh -------------------
setup "T7 a failing phone channel does not stop the refresh"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
NOTAS_IMESSAGE_TO="+5215512345678"
TEST_OSA_FAIL_PHONE=1
run
assert_status "$status" 0
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 8 * day )) 00008140-TESTUDID"
assert_has "$DERIVED/logs/refresh.log" "phone alert FAILED for +5215512345678" "T7"
assert_has "$DERIVED/logs/refresh.log" "OK: Notas is signed until" "T7"
teardown; reset_env

# --- T8: a hung Messages never freezes the run ----------------------------
setup "T8 a hung Messages does not freeze the refresh"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
NOTAS_IMESSAGE_TO="+5215512345678"
TEST_OSA_HANG=1
NOTAS_IMESSAGE_TIMEOUT=2
started=$SECONDS
run
elapsed=$(( SECONDS - started ))
assert_status "$status" 0
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 8 * day )) 00008140-TESTUDID"
assert_has "$DERIVED/logs/refresh.log" "no answer from Messages after 2s" "T8"
assert_has "$DERIVED/logs/refresh.log" "OK: Notas is signed until" "T8"
assert_eq "$([[ "$elapsed" -lt 15 ]] && echo fast || echo slow)" "fast"
teardown; reset_env

# --- T9: ntfy is the phone channel, addressed by topic -------------------
setup "T9 ntfy publishes to the configured topic"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
printf 'ntfy_topic=notas-abc123\n' > "$DERIVED/notify.conf"
run
assert_status "$status" 0
assert_has "$CAPTURE" "ARG:https://ntfy.sh/notas-abc123" "T9 url"
assert_has "$CAPTURE" "ARG:Title: Notas" "T9 title header"
assert_has "$DERIVED/logs/refresh.log" "phone alert sent to ntfy topic nota..." "T9 masked in the log"
assert_lacks "$DERIVED/logs/refresh.log" "notas-abc123" "T9 the full topic is never logged"
assert_has "$CAPTURE" "re-firmada hasta" "T9 message body"
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 8 * day )) 00008140-TESTUDID"
teardown; reset_env

# --- T10: a refused publish changes nothing about the refresh ------------
setup "T10 a failing ntfy publish does not block the refresh"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
NOTAS_NTFY_TOPIC="notas-abc123"
TEST_CURL_FAIL=1
run
assert_status "$status" 0
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 8 * day )) 00008140-TESTUDID"
assert_has "$DERIVED/logs/refresh.log" "phone alert FAILED for ntfy topic nota... (curl 22)" "T10"
assert_has "$DERIVED/logs/refresh.log" "OK: Notas is signed until" "T10"
teardown; reset_env

# --- T11: ntfy outranks a stale iMessage destination --------------------
setup "T11 ntfy wins over iMessage when both are configured"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
NOTAS_NTFY_TOPIC="notas-abc123"
NOTAS_IMESSAGE_TO="+5215512345678"
run
assert_status "$status" 0
assert_has "$CAPTURE" "ARG:https://ntfy.sh/notas-abc123" "T11"
assert_lacks "$CAPTURE" ".osa" "T11 no iMessage attempt"
teardown; reset_env

# --- T12: a custom server is honoured -----------------------------------
setup "T12 a custom ntfy server is honoured"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
NOTAS_NTFY_TOPIC="notas-abc123"
NOTAS_NTFY_SERVER="https://ntfy.example.com"
run
assert_status "$status" 0
assert_has "$CAPTURE" "ARG:https://ntfy.example.com/notas-abc123" "T12"
teardown; reset_env

# --- T13: a topic that is not a topic name is refused, never sent -------
setup "T13 a bogus topic is refused before it reaches the network"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 9 * day ))
printf 'ntfy_topic=../../etc/passwd\n' > "$DERIVED/notify.conf"
run
assert_status "$status" 0
assert_lacks "$CAPTURE" "ARG:https://ntfy.sh/" "T13 nothing posted"
assert_has "$DERIVED/logs/refresh.log" "ntfy_topic is not a valid topic name" "T13"
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 9 * day )) 00008140-TESTUDID"
teardown; reset_env

# --- T14: the starting alert leaves before the build begins -------------
setup "T14 the starting alert is published before the build"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
printf 'ntfy_topic=notas-abc123\n' > "$DERIVED/notify.conf"
run
assert_status "$status" 0
assert_has "$CAPTURE" "empiezo a re-firmar" "T14 text"
assert_has "$CAPTURE" "desbloque" "T14 asks for the unlock"
assert_before "$CAPTURE" "empiezo a re-firmar" "BUILD" "T14 order"
assert_has "$DERIVED/logs/refresh.log" "phone alert sent to ntfy topic nota..." "T14 delivered"
teardown; reset_env

# --- T15: the install retries, and a late unlock still saves the run -----
setup "T15 a refused install is retried until it lands"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
TEST_INSTALL_FAIL_TIMES=2
NOTAS_INSTALL_ATTEMPTS=3
run
assert_status "$status" 0
assert_has "$DERIVED/logs/refresh.log" "(attempt 1/3)" "T15 first"
assert_has "$DERIVED/logs/refresh.log" "(attempt 2/3)" "T15 second"
assert_has "$DERIVED/logs/refresh.log" "(attempt 3/3)" "T15 third"
assert_has "$DERIVED/logs/refresh.log" "retrying in 0s" "T15 wait announced"
assert_lacks "$DERIVED/logs/refresh.log" "FAILED:" "T15 no failure"
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 8 * day )) 00008140-TESTUDID"
teardown; reset_env

# --- T16: a first-try install is not retried ----------------------------
setup "T16 a good install happens exactly once"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
NOTAS_INSTALL_ATTEMPTS=3
run
assert_status "$status" 0
assert_has "$DERIVED/logs/refresh.log" "(attempt 1/3)" "T16"
assert_lacks "$DERIVED/logs/refresh.log" "(attempt 2/3)" "T16 no second attempt"
assert_lacks "$DERIVED/logs/refresh.log" "retrying in" "T16 no wait"
teardown; reset_env

# --- T17: the promised hour is the hour the agent actually fires -------
setup "T17 the alert hour matches the LaunchAgent schedule"
plist_hour="$(/usr/bin/awk '/<key>Hour<\/key>/ { getline; gsub(/[^0-9]/, ""); print; exit }' \
    "$ROOT/tools/com.hilary.notas.refresh.plist")"
assert_eq "$plist_hour" "$agent_hour"
teardown; reset_env

# --- T18: the stable config outranks the derived-data copy --------------
setup "T18 the config outside the cache wins, and the old one is a fallback"
mkdir -p "$SANDBOX/home/Library/Application Support/Notas"
printf 'ntfy_topic=topic-estable\n' > "$SANDBOX/home/Library/Application Support/Notas/notify.conf"
printf 'ntfy_topic=topic-cache\n' > "$DERIVED/notify.conf"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
TEST_REAL_CONF_LOOKUP=1
TEST_HOME="$SANDBOX/home"
run
assert_status "$status" 0
assert_has "$CAPTURE" "ARG:https://ntfy.sh/topic-estable" "T18 stable wins"
assert_lacks "$CAPTURE" "topic-cache" "T18 cache copy ignored"
/bin/rm -f "$SANDBOX/home/Library/Application Support/Notas/notify.conf"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 9 * day ))
: > "$CAPTURE"
run
assert_status "$status" 0
assert_has "$CAPTURE" "ARG:https://ntfy.sh/topic-cache" "T18 legacy fallback"
teardown; reset_env

# --- T19: the log stub never reveals more than a third of the topic -----
setup "T19 a short topic stays out of the log"
seed_state $(( now + 1 * day )); TEST_NEW_EXPIRY=$(( now + 8 * day ))
for t in abc zz9 corto; do
    NOTAS_NTFY_TOPIC="$t"
    run
    assert_status "$status" 0
    assert_lacks "$DERIVED/logs/refresh.log" "$t" "T19 short topic '$t' reached the log"
done
seed_state $(( now + 1 * day )); TEST_NEW_EXPIRY=$(( now + 10 * day ))
NOTAS_NTFY_TOPIC="notas-topic-para-el-telefono"
run
assert_status "$status" 0
assert_has "$DERIVED/logs/refresh.log" "ntfy topic notas-..." "T19 long topic keeps its stub"
assert_lacks "$DERIVED/logs/refresh.log" "notas-topic-para-el-telefono" "T19 long topic stays out of the log"
teardown; reset_env

# --- T20: a refused send never copies the response body into the log -----
setup "T20 the response body is not a log line"
seed_state $(( now + 1 * day )); TEST_NEW_EXPIRY=$(( now + 8 * day ))
NOTAS_NTFY_TOPIC="notas-topic-para-el-telefono"
TEST_CURL_FAIL=1
TEST_CURL_FAIL_TOPIC="notas-topic-para-el-telefono"
run
assert_status "$status" 0
assert_has "$DERIVED/logs/refresh.log" "phone alert FAILED for ntfy topic" "T20 failure is reported"
assert_lacks "$DERIVED/logs/refresh.log" "notas-topic-para-el-telefono" "T20 body echoed the topic"
assert_lacks "$DERIVED/logs/refresh.log" "invalid request" "T20 body copied into the log"
teardown; reset_env

# --- T21: the server is always an explicit https URL unless it says otherwise
setup "T21 a bare host is upgraded to https"
seed_state $(( now + 1 * day )); TEST_NEW_EXPIRY=$(( now + 8 * day ))
NOTAS_NTFY_TOPIC="notas-topic-para-el-telefono"
NOTAS_NTFY_SERVER="ntfy.midominio.mx"
run
assert_status "$status" 0
assert_has "$CAPTURE" "ARG:https://ntfy.midominio.mx/notas-topic-para-el-telefono" "T21 scheme added"
assert_lacks "$CAPTURE" "ARG:http://ntfy.midominio.mx" "T21 cleartext guess"
: > "$CAPTURE"
seed_state $(( now + 1 * day )); TEST_NEW_EXPIRY=$(( now + 9 * day ))
NOTAS_NTFY_SERVER="http://127.0.0.1:2586/"
run
assert_status "$status" 0
assert_has "$CAPTURE" "ARG:http://127.0.0.1:2586/notas-topic-para-el-telefono" "T21 self-hosted keeps its scheme"
teardown; reset_env

# --- T28: a vanished Xcode account is named, not called a build error --------
# The live incident: the account disappeared, so -allowProvisioningUpdates could
# not mint the 7-day profile. "The build failed" invites waiting for a rerun that
# can never work, so the alert has to carry the one fix that does.
setup "T28 a missing Apple ID account is called out on the phone"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
TEST_BUILD_FAIL_TEXT='error: No Accounts: Add a new account in Accounts settings. (in target Notas)'
NOTAS_IMESSAGE_TO="+5215512345678"
run
assert_status "$status" 1
assert_has "$DERIVED/logs/refresh.log" "no Apple ID account" "T28 names the cause"
assert_has "$CAPTURE" "Settings > Accounts" "T28 phone carries the fix"
assert_eq "$([[ -f "$PROFILES/notas.mobileprovision" ]] && echo kept || echo gone)" "kept"
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 1 * day )) 00008140-TESTUDID"
teardown; reset_env

# --- T30: a run that cannot sign puts back what it dropped and still deploys ---
# The live incident: with no account, the drop left nothing to build with, so a
# cache that still had days of life could not even be reinstalled. The profile
# is now moved aside instead of thrown away, and returned the moment a build
# proves Apple will not answer, so the day still ends with the app on the phone.
setup "T30 a build that cannot get a new profile restores it and installs what works"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 1 * day ))        # the cached profile, not a new one
TEST_BUILD_FAIL_WITHOUT="$PROFILES/notas.mobileprovision"
NOTAS_IMESSAGE_TO="+5215512345678"
run
assert_status "$status" 1                   # installed, but nothing was renewed
assert_eq "$([[ -f "$PROFILES/notas.mobileprovision" ]] && echo kept || echo gone)" "kept"
assert_has "$DERIVED/logs/refresh.log" "restored 1 cached profile" "T30 the cache comes back"
assert_has "$DERIVED/logs/refresh.log" "building again with the cached profile" "T30 it retries"
assert_has "$DERIVED/logs/refresh.log" "(attempt 1/6)" "T30 the app still reaches the phone"
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 1 * day )) 00008140-TESTUDID"
assert_lacks "$DERIVED/logs/refresh.log" "OK: Notas is signed until" "T30 no refresh claimed"
assert_has "$DERIVED/logs/refresh.log" "NOT RENEWED" "T30 says the window did not move"
assert_has "$CAPTURE" "Settings > Accounts" "T30 the phone carries the fix"
teardown; reset_env

# --- T29: a real compile error keeps the wording it had before ---------------
# The classifier must not swallow ordinary failures: a broken build still reads
# as a broken build, with the log path, and invents no account problem.
setup "T29 an ordinary build failure keeps its own message"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
TEST_BUILD_FAIL_TEXT='error: cannot find foo in scope'
NOTAS_IMESSAGE_TO="+5215512345678"
run
assert_status "$status" 1
assert_has "$DERIVED/logs/refresh.log" "FAILED: the build failed (see $DERIVED/logs/refresh-build.log)" "T29 unchanged"
assert_lacks "$DERIVED/logs/refresh.log" "Apple ID account" "T29 no invented cause"
assert_eq "$(/bin/cat "$DERIVED/refresh-state")" "$(( now + 1 * day )) 00008140-TESTUDID"
teardown; reset_env

# --- T31: the build points at the paired iPhone, not at a generic target -----
# Building with -destination "id=<UDID>" is what makes -allowProvisioningUpdates
# issue a profile the device accepts, so the UDID has to reach xcodebuild.
setup "T31 the build destination carries the device UDID"
seed_state $(( now + 1 * day ))
TEST_NEW_EXPIRY=$(( now + 8 * day ))
run
assert_status "$status" 0
assert_has "$DERIVED/logs/refresh.log" "building Release for team 26FK2RH8F9 against 00008140-TESTUDID" "T31 names the device"
cat > "$SANDBOX/bin/xcodebuild.dest" <<'STUB'
#!/bin/bash
dest=""
while [[ $# -gt 0 ]]; do
    if [[ "$1" == "-destination" ]]; then dest="$2"; shift 2; continue; fi
    shift
done
printf 'DEST:%s\n' "$dest" >> "${TEST_CAPTURE:?}"
exit 0
STUB
chmod +x "$SANDBOX/bin/xcodebuild.dest"
TEST_XCODEBUILD="$SANDBOX/bin/xcodebuild.dest"
seed_state $(( now + 1 * day ))
run
assert_has "$CAPTURE" "DEST:id=00008140-TESTUDID" "T31 destination is the UDID"
teardown; reset_env

printf '\n%s passed, %s failed\n' "$pass" "$failed"
[[ "$failed" -eq 0 ]] || exit 1
