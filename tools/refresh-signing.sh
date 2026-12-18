#!/bin/bash
#
# Re-signs and reinstalls Notas on the iPhone before the free personal team's
# 7-day provisioning profile expires.
#
# The catch this script exists for: rebuilding alone does NOT extend anything.
# While the cached profile is still valid, Xcode reuses it and the expiry date
# never moves, so the app dies on day 7 regardless of how often you install.
# The only way to get a fresh window is to throw the cached profile away and
# let -allowProvisioningUpdates ask Apple for a new one.
#
# It decides on its own whether a refresh is due, so it can run every day and
# catch up after the Mac has been off. State lives in the derived data folder
# and records what is actually installed on the device, not what was built:
# a failed install must not look like a successful refresh.

set -uo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE_ID="dev.hilary.notas"
TEAM_ID="26FK2RH8F9"
DERIVED="${NOTAS_DERIVED:-$PROJECT_DIR/.build-device}"
LOG_DIR="$DERIVED/logs"
LOG="$LOG_DIR/refresh.log"
STATE="$DERIVED/refresh-state"
PREP_MARK="$DERIVED/notify-prep"
# The alert configuration is not cache: it holds the topic (a capability) and
# the phone number, and a clean must not take them away. It lives outside the
# project; the derived-data copy stays readable for older installs.
CONFIG_STABLE="$HOME/Library/Application Support/Notas/notify.conf"
CONFIG=""
CONFIGURATION="Release"
# Refresh this many days before the profile dies, so a Mac that stays off for a
# couple of days still leaves the app alive.
MARGIN_DAYS=2
# The LaunchAgent fires once a day at AGENT_HOUR. The early alert goes out on
# the last run whose *next* scheduled run already lands in the refresh window,
# so it arrives the day before the phone is actually needed.
AGENT_HOUR=10
LOOKAHEAD=86400
# Messages can stop answering AppleEvents (a stuck instance simply never
# replies). Without a bound, one bad day would freeze the whole refresh run.
OSA_TIMEOUT=10
IMESSAGE_TIMEOUT="${NOTAS_IMESSAGE_TIMEOUT:-20}"
NTFY_TIMEOUT=15
# The install is the only step that needs the human: the phone has to be
# unlocked and on this network, and the whole thing lasts a few seconds. So the
# first attempt is often refused and the answer is to wait, not to give up.
INSTALL_ATTEMPTS="${NOTAS_INSTALL_ATTEMPTS:-6}"
INSTALL_SPACING="${NOTAS_INSTALL_SPACING:-20}"

# Every effect on the machine goes through these, so the tests can point the
# script at a sandbox: no real build, no real install, no real profile deleted.
SECURITY="${NOTAS_SECURITY:-/usr/bin/security}"
OSASCRIPT="${NOTAS_OSASCRIPT:-/usr/bin/osascript}"
XCODEBUILD="${NOTAS_XCODEBUILD:-/usr/bin/xcodebuild}"
XCRUN="${NOTAS_XCRUN:-/usr/bin/xcrun}"
CURL="${NOTAS_CURL:-/usr/bin/curl}"
PROFILE_DIR="${NOTAS_PROFILE_DIR:-$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles}"
# Where the dropped profiles wait while the build asks Apple for a new one. A
# refresh is only worth its risk once a build proves Apple will answer: without
# the cache the project cannot be built at all, so the profiles are moved aside
# rather than deleted, and returned the moment a step fails.
PROFILE_BACKUP="$DERIVED/profiles-backup"
restored_profiles=0

# The repo's Xcode lives at /Applications/Xcode.app but `xcode-select` points at
# CommandLineTools, so xcodebuild and xcrun need this exported: launchd runs the
# script without a shell profile and the default would not find Xcode.
export DEVELOPER_DIR="${NOTAS_DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export LANG="${LANG:-en_US.UTF-8}"

mkdir -p "$LOG_DIR"

CONFIG="${NOTAS_NOTIFY_CONF:-}"
if [[ -z "$CONFIG" ]]; then
    if [[ -f "$CONFIG_STABLE" ]]; then
        CONFIG="$CONFIG_STABLE"
    elif [[ -f "$DERIVED/notify.conf" ]]; then
        CONFIG="$DERIVED/notify.conf"
    else
        CONFIG="$CONFIG_STABLE"
    fi
fi

# Where the phone alerts go. The file lives outside git (.build-device/ is
# ignored), so the number never reaches a commit.
conf_value() {
    [[ -f "$CONFIG" ]] || return 0
    /usr/bin/awk -F= -v key="$1" '
        $1 ~ "^[[:space:]]*" key "[[:space:]]*$" {
            sub(/^[^=]*=/, ""); gsub(/[[:space:]"\'\'']/, ""); print; exit
        }' "$CONFIG"
}

# ntfy is the reliable channel: one HTTP POST, no AppleEvents, no macOS
# permission, and the message waits in the topic until the phone picks it up.
# The topic is a capability (whoever knows it can read and publish), so it lives
# in the gitignored file and only a stub of it ever reaches the log.
ntfy_topic="${NOTAS_NTFY_TOPIC:-$(conf_value ntfy_topic)}"
ntfy_server="${NOTAS_NTFY_SERVER:-$(conf_value ntfy_server)}"
ntfy_server="${ntfy_server:-https://ntfy.sh}"
ntfy_server="${ntfy_server%/}"
# A bare host would make curl guess http://, sending the topic and the message
# in cleartext; the upgrade is explicit here so no guess is involved.
if [[ ! "$ntfy_server" =~ ^https?:// ]]; then
    ntfy_server="https://$ntfy_server"
fi
# iMessage stays as an optional second channel: nothing to install, and it does
# nothing at all while unset. ntfy outranks it when both are configured.
imessage_to="${NOTAS_IMESSAGE_TO:-$(conf_value imessage_to)}"

log() {
    printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" | tee -a "$LOG"
}

notify() {
    local message="$1" out status
    out="$(mktemp -t notas-notify)" || return 1

    # The macOS banner is best effort: a courtesy, never a reason to fail.
    osa_run "$OSA_TIMEOUT" "$out" -e "display notification \"$message\" with title \"Notas\"" || true

    if [[ -n "$ntfy_topic" ]]; then
        ntfy_send "$message" "$out"
        status=$?
    elif [[ -n "$imessage_to" ]]; then
        imessage_send "$message" "$out"
        status=$?
    else
        log "phone alert skipped: no ntfy_topic and no imessage_to (write one in $CONFIG)"
        status=0
    fi

    rm -f "$out" "$out.osa"
    return $status
}

# The topic is the credential: the log gets a stub that tells two destinations
# apart and is useless to anyone reading over a shoulder. It never shows more
# than a third of the topic, because six characters of a ten-character topic is
# most of the topic.
ntfy_label() {
    local keep=$(( ${#ntfy_topic} / 3 ))
    (( keep > 6 )) && keep=6
    if (( keep < 3 )); then printf '***'; return; fi
    printf '%s...' "${ntfy_topic:0:$keep}"
}

ntfy_send() {
    local message="$1" out="$2" status
    if [[ ! "$ntfy_topic" =~ ^[A-Za-z0-9_-]{1,64}$ ]]; then
        log "phone alert FAILED: ntfy_topic is not a valid topic name (letters, digits, - and _ only)"
        return 1
    fi
    "$CURL" -fsSL --max-time "$NTFY_TIMEOUT" \
        -H "Title: Notas" \
        -H "Tags: bell" \
        -H "Priority: high" \
        -H "Content-Type: text/plain; charset=utf-8" \
        --data-binary "$message" \
        "$ntfy_server/$ntfy_topic" > "$out" 2>&1
    status=$?
    if (( status == 0 )); then
        log "phone alert sent to ntfy topic $(ntfy_label)"
        return 0
    fi
    # ntfy echoes the topic back in its own error bodies, so the body never
    # becomes a log line: the status and the first line of curl are enough to
    # tell a refused topic from an unreachable server.
    log "phone alert FAILED for ntfy topic $(ntfy_label) (curl $status): $(head -1 "$out" | cut -c1-120)"
    return $status
}

# Messages can stop answering AppleEvents (a stuck instance never replies), so
# this channel runs under the same watchdog and reports a hang as a failure.
imessage_send() {
    local message="$1" out="$2" status
    /bin/cat > "$out.osa" <<'OSA'
on run argv
    set theTo to item 1 of argv
    set theText to item 2 of argv
    tell application "Messages"
        set targetService to first account whose service type = iMessage
        send theText to participant theTo of targetService
    end tell
end run
OSA
    osa_run "$IMESSAGE_TIMEOUT" "$out" "$out.osa" "$imessage_to" "$message"
    status=$?
    if (( status == 124 )); then
        log "phone alert FAILED for $imessage_to: no answer from Messages after ${IMESSAGE_TIMEOUT}s"
    elif (( status != 0 )); then
        log "phone alert FAILED for $imessage_to: $(head -c 200 "$out" | tr '\n' ' ')"
    else
        log "phone alert sent to $imessage_to"
    fi
    return $status
}

# Runs osascript under a watchdog. Returns 124 when it had to be killed, so a
# silent hang is reported as the failure it is instead of looking like a send.
osa_run() {
    local limit="$1" out="$2" pid watchdog status=0
    shift 2
    "$OSASCRIPT" "$@" > "$out" 2>&1 &
    pid=$!
    # The watchdog only kills a pid that is still osascript, so a leftover sleep
    # can never hit a recycled pid, and it marks the timeout before killing. A
    # zombie is not running any more: ps prints its name wrapped in parens and
    # killing it would report a send that already finished as a hang.
    ( /bin/sleep "$limit"
      if state="$(/bin/ps -p "$pid" -o state= 2>/dev/null)" \
          && [[ -n "$state" && "$state" != Z* ]] \
          && /bin/ps -p "$pid" -o command= 2>/dev/null | /usr/bin/grep -q 'osascript'; then
          : > "$out.hung"
          /bin/kill -9 "$pid" 2>/dev/null
      fi ) &
    watchdog=$!
    wait "$pid" 2>/dev/null
    status=$?
    # Reaped, not orphaned: an unreaped job makes bash print its own
    # "Killed: 9" note into the LaunchAgent's error log on every run.
    /bin/kill -9 "$watchdog" 2>/dev/null
    wait "$watchdog" 2>/dev/null
    if [[ -f "$out.hung" ]]; then
        rm -f "$out.hung"
        return 124
    fi
    return $status
}

die() {
    log "FAILED: $*"
    notify "No se pudo re-firmar: $*"
    exit 1
}

# Puts back whatever the drop moved aside and reports how many came home, so the
# caller can tell "the cache is back, try again with it" from "there was nothing
# to fall back on".
restore_cached_profiles() {
    local candidate restored=0
    restored_profiles=0
    [[ -d "$PROFILE_BACKUP" ]] || return 0
    for candidate in "$PROFILE_BACKUP"/*.mobileprovision; do
        [[ -e "$candidate" ]] || continue
        if cp -p "$candidate" "$PROFILE_DIR/" 2>/dev/null && rm -f "$candidate"; then
            restored=$(( restored + 1 ))
        fi
    done
    restored_profiles=$restored
    if (( restored > 0 )); then
        log "restored $restored cached profile(s): the app stays installable until they expire"
    fi
    return 0
}

# Any failure past the drop has to give the cache back before it gives up: a run
# that could not sign must never leave tomorrow with nothing to build with.
fail() {
    restore_cached_profiles
    die "$*"
}

# Not every build failure is a broken build. When the Xcode account is gone the
# rerun tomorrow and the rerun after that fail the same way, because nothing in
# this script can add the account back — only the human can. So the failures the
# human has to resolve by hand name themselves on the phone, instead of arriving
# as "the build failed", which reads like a compile error and invites waiting.
build_failure_reason() {
    local build_log="$1"
    if /usr/bin/grep -qF "No Accounts" "$build_log"; then
        printf 'Xcode has no Apple ID account: add it in Xcode > Settings > Accounts, then rerun this script (waiting will not fix it)'
        return 0
    fi
    if /usr/bin/grep -qF "No profiles for" "$build_log"; then
        printf 'Apple issued no profile: check the account and the team in Xcode > Settings > Accounts, then rerun this script'
        return 0
    fi
    printf 'the build failed (see %s)' "$build_log"
}

# One build attempt for the paired iPhone. Building against its real UDID is
# what makes -allowProvisioningUpdates issue a profile the device accepts; at
# most twice per run: once after the drop, and again with the restored profiles
# when that first one proves Apple will not answer.
attempt_build() {
    local target_log="$1"
    "$XCODEBUILD" \
        -project "$PROJECT_DIR/Notas.xcodeproj" \
        -scheme Notas \
        -configuration "$CONFIGURATION" \
        -destination "id=$udid" \
        -derivedDataPath "$DERIVED" \
        -allowProvisioningUpdates \
        build > "$target_log" 2>&1
}

# Epoch seconds of a provisioning profile's ExpirationDate. plistlib avoids the
# locale-dependent date parsing that `date -j -f` would need.
profile_expiry() {
    local profile="$1" decoded
    decoded="$(mktemp -t notas-profile)" || return 1
    "$SECURITY" cms -D -i "$profile" > "$decoded" 2>/dev/null || { rm -f "$decoded"; return 1; }
    /usr/bin/python3 - "$decoded" <<'PY'
import datetime, plistlib, sys
with open(sys.argv[1], "rb") as handle:
    profile = plistlib.load(handle)
expiry = profile.get("ExpirationDate")
if not isinstance(expiry, datetime.datetime):
    sys.exit(1)
if expiry.tzinfo is None:
    expiry = expiry.replace(tzinfo=datetime.timezone.utc)
print(int(expiry.timestamp()))
PY
    local status=$?
    rm -f "$decoded"
    return $status
}

human() {
    /bin/date -r "$1" '+%Y-%m-%d %H:%M'
}

# The early alert: said the day before the refresh is due, once per profile, so
# the phone is charged, unlocked and on the same network when the install runs.
prep_alert() {
    local expiry="$1" already
    already="$(/bin/cat "$PREP_MARK" 2>/dev/null || true)"
    if [[ "$already" == "$expiry" ]]; then
        log "early alert already sent for this profile"
        return 0
    fi
    log "next scheduled run lands inside the refresh window: sending the early alert"
    if notify "Notas: mañana a las $(printf '%02d:00' "$AGENT_HOUR") toca re-firmar (perfil vence $(human "$expiry")). Deja la Mac despierta y el iPhone desbloqueado en la misma red."; then
        printf '%s\n' "$expiry" > "$PREP_MARK"
        log "early alert sent"
    else
        log "early alert not delivered; the next run retries it"
    fi
}

find_device() {
    if [[ -n "${NOTAS_UDID:-}" ]]; then
        echo "$NOTAS_UDID"
        return 0
    fi
    "$XCRUN" devicectl list devices 2>/dev/null \
        | /usr/bin/awk '/iPhone/ && /\(UDID\)/ { print $3; exit }'
}

# A refused install is usually a locked phone, not a broken build: retry for a
# couple of minutes so the human has time to unlock it before the run gives up.
install_on_device() {
    local udid="$1" app="$2" attempt=1
    local install_log="$LOG_DIR/refresh-install.log"
    while :; do
        log "installing on $udid (attempt $attempt/$INSTALL_ATTEMPTS)"
        if "$XCRUN" devicectl device install app --device "$udid" "$app" > "$install_log" 2>&1; then
            return 0
        fi
        tail -3 "$install_log" >> "$LOG"
        if (( attempt >= INSTALL_ATTEMPTS )); then
            return 1
        fi
        log "the install was refused (locked phone? off Wi-Fi?); retrying in ${INSTALL_SPACING}s"
        /bin/sleep "$INSTALL_SPACING"
        attempt=$(( attempt + 1 ))
    done
}

force=0
[[ "${1:-}" == "--force" ]] && force=1

log "--- refresh run (force=$force) ---"

# --- Is a refresh due? ------------------------------------------------------
# The previous expiry is read even under --force: it is what tells the run
# whether the date actually moved, and a run that moved nothing is not a
# refresh however it was started.
now=$(date +%s)
installed_expiry=""
[[ -f "$STATE" ]] && installed_expiry=$(/usr/bin/awk '{print $1}' "$STATE")
due=1
if [[ $force -eq 0 && "$installed_expiry" =~ ^[0-9]+$ ]]; then
    refresh_at=$(( installed_expiry - MARGIN_DAYS * 86400 ))
    if (( now < refresh_at )); then
        log "profile on the device is good until $(human "$installed_expiry"); next refresh after $(human "$refresh_at"). Nothing to do."
        if (( refresh_at <= now + LOOKAHEAD )); then
            prep_alert "$installed_expiry"
        fi
        exit 0
    fi
    log "profile on the device expires $(human "$installed_expiry"): refresh due."
fi

# --- Find the paired iPhone -------------------------------------------------
# Before the build, not after: the build itself points at the device's UDID,
# and a run with no phone has nothing to build for.
udid=$(find_device)
if [[ -z "$udid" ]]; then
    fail "no iPhone paired with this Mac"
fi

# --- Tell the phone the window is open --------------------------------------
# Sent now, not earlier: any sooner and iOS locks the screen again before the
# install, any later and the install is already over. The retries below are what
# turn this alert into something a human can actually catch.
notify "Notas: empiezo a re-firmar. Instalo en unos segundos: desbloquea el iPhone y déjalo en la misma red."

# --- Throw the cached profile away so Apple issues a new window -------------
# Only this app's profiles: the folder also holds unrelated ones. Each one is
# copied into the backup folder before it leaves, because the build that
# follows is the very thing that cannot run without it.
dropped=0
mkdir -p "$PROFILE_BACKUP"
rm -f "$PROFILE_BACKUP"/*.mobileprovision 2>/dev/null
if [[ -d "$PROFILE_DIR" ]]; then
    for candidate in "$PROFILE_DIR"/*.mobileprovision; do
        [[ -e "$candidate" ]] || continue
        if "$SECURITY" cms -D -i "$candidate" 2>/dev/null | /usr/bin/grep -q "$BUNDLE_ID"; then
            cp -p "$candidate" "$PROFILE_BACKUP/" && rm -f "$candidate" && dropped=$(( dropped + 1 ))
        fi
    done
fi
log "dropped $dropped cached profile(s) for $BUNDLE_ID"

# --- Build a freshly signed app --------------------------------------------
build_log="$LOG_DIR/refresh-build.log"
log "building $CONFIGURATION for team $TEAM_ID against $udid"
if ! attempt_build "$build_log"; then
    tail -5 "$build_log" >> "$LOG"
    reason="$(build_failure_reason "$build_log")"
    # The drop is what made this build unbuildable: without a profile on disk
    # there is nothing to fall back on, so put them back and build again with
    # them. A week of new window can wait for a human; the app cannot.
    restore_cached_profiles
    if (( restored_profiles == 0 )); then
        die "$reason"
    fi
    log "building again with the cached profile: $reason"
    if ! attempt_build "$build_log"; then
        tail -5 "$build_log" >> "$LOG"
        second_reason="$(build_failure_reason "$build_log")"
        if [[ "$second_reason" != "$reason" ]]; then
            die "$second_reason (the first attempt failed with: $reason)"
        fi
        die "$reason"
    fi
fi

app="$DERIVED/Build/Products/$CONFIGURATION-iphoneos/Notas.app"
profile="$app/embedded.mobileprovision"
[[ -d "$app" ]] || fail "no app at $app"
[[ -f "$profile" ]] || fail "the built app carries no provisioning profile"

fresh_expiry=$(profile_expiry "$profile") || fail "could not read the expiry of the new profile"

if (( fresh_expiry <= now )); then
    fail "Apple returned a profile that is already expired ($(human "$fresh_expiry"))"
fi
log "the app is signed until $(human "$fresh_expiry")"

# Extending the window is the whole point of a refresh, so the run only claims
# one when the date actually moved. Apple hands back the profile it already
# issued when it cannot mint a new one, and installing that is still the best
# outcome of the day, but it is not a refresh and must not read like one.
gained=1
if [[ "$installed_expiry" =~ ^[0-9]+$ ]] && (( fresh_expiry <= installed_expiry )); then
    gained=0
    log "the profile did not move: it still expires $(human "$fresh_expiry"), the same date as before"
fi

# --- Install on the device --------------------------------------------------
if ! install_on_device "$udid" "$app"; then
    fail "the install failed after $INSTALL_ATTEMPTS attempts: is the iPhone unlocked and on this Wi-Fi?"
fi

# The state records what reached the phone, so a failed install retries tomorrow
# instead of pretending the app is safe.
printf '%s %s\n' "$fresh_expiry" "$udid" > "$STATE"

# --- Relaunch it so the new signature takes effect --------------------------
if "$XCRUN" devicectl device process launch --device "$udid" "$BUNDLE_ID" >> "$LOG_DIR/refresh-install.log" 2>&1; then
    log "relaunched $BUNDLE_ID"
else
    log "installed, but the relaunch was refused (the app opens by hand)"
fi

if (( gained )); then
    log "OK: Notas is signed until $(human "$fresh_expiry")"
    notify "Notas re-firmada hasta $(human "$fresh_expiry"): la app vive siete días más."
    exit 0
fi

# Installed, but the window did not move. The app keeps working until the date
# it already had, so the run fails on purpose: the next one has to try again
# instead of believing the week is settled.
log "NOT RENEWED: Notas is installed and signed until $(human "$fresh_expiry"), but Apple issued no new profile; the next run retries"
notify "Notas: sigue firmada hasta $(human "$fresh_expiry"), pero no pude renovar. Agregá la cuenta en Xcode > Settings > Accounts y corré tools/refresh-signing.sh --force."
exit 1
