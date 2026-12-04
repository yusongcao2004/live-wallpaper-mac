#!/bin/bash
set -eu

root=$(cd "$(dirname "$0")/.." && pwd -P)
work=${1:?Pass the smoke test working directory}
bin="$work/mock-bin"
test_home="$work/test home"
export MOCK_CALLS="$work/launchctl.calls" MOCK_LOADED="" MOCK_FAIL=""
agents="$test_home/Library/LaunchAgents"
mkdir -p "$bin" "$agents"
cat > "$bin/launchctl" <<'MOCK'
#!/bin/bash
echo "$*" >> "$MOCK_CALLS"
[[ $1 != "$MOCK_FAIL" ]] || exit 1
case "$1" in
    print) [[ $2 == "$MOCK_LOADED" ]] || exit 113 ;;
    bootstrap) [[ $# == 3 && -f $3 ]] ;;
    enable|disable|kickstart|bootout) exit 0 ;;
    *) exit 2 ;;
esac
MOCK
chmod +x "$bin/launchctl"

run_agent() {
    : > "$MOCK_CALLS"
    HOME="${2-$test_home}" PATH="$bin" /bin/bash "$root/$1-wallpaper.command"
}
expect_call() {
    grep -Fxq "$1" "$MOCK_CALLS" || { echo "Missing mock call: $1" >&2; exit 1; }
}

domain="gui/$(id -u)"
first=com.example.live-wallpaper
second=com.example.live-wallpaper2
run_agent stop
if grep -Eq '^(disable|bootout) ' "$MOCK_CALLS"; then
    echo "Stop tried to change an absent, unconfigured service." >&2
    exit 1
fi
for action in start stop; do
    if run_agent "$action" "" > "$work/empty-home" 2>&1 || [[ -s "$MOCK_CALLS" ]]; then
        echo "Expected $action to reject an empty home before calling launchctl." >&2
        exit 1
    fi
done
touch "$agents/$first.plist"
run_agent start
expect_call "enable $domain/$first"
expect_call "bootstrap $domain $agents/$first.plist"
if grep -Fq "$second" "$MOCK_CALLS"; then
    echo "Start tried to use an unconfigured second agent." >&2
    exit 1
fi

touch "$agents/$second.plist"
MOCK_LOADED="$domain/$first"
run_agent start
expect_call "kickstart -k $domain/$first"
expect_call "bootstrap $domain $agents/$second.plist"
for action in start stop; do
    if MOCK_FAIL=print run_agent "$action" > "$work/failed-query" 2>&1; then
        echo "$action reported success after a status query failed." >&2
        exit 1
    fi
    if grep -Eq '^(enable|disable|bootstrap|bootout|kickstart) ' "$MOCK_CALLS"; then
        echo "$action acted on an unknown service state." >&2
        exit 1
    fi
done
run_agent stop
expect_call "disable $domain/$first"
expect_call "bootout $domain/$first"
expect_call "disable $domain/$second"

if MOCK_FAIL=bootstrap run_agent start > "$work/failed-start" 2>&1; then
    echo "Start reported success after bootstrap failed." >&2
    exit 1
fi
expect_call "bootstrap $domain $agents/$second.plist"

# Exercise the installer exactly as printed, including shell and XML quoting.
cd "$work"
cp "$root/com.example.live-wallpaper.plist" "$root/start-wallpaper.command" .
awk '/^```sh$/{inside=1; next} /^```$/{inside=install=0} inside && /^\($/{install=1} install' \
    "$root/README.md" > install-example.sh
test -s install-example.sh
install_example() {
    HOME="$test_home" PATH="$bin:/usr/bin:/bin" /bin/sh install-example.sh <<< "$1"
}
test_home="$work/install home"
agents="$test_home/Library/LaunchAgents"
clip="$work/clip & <1> '片段'.mp4"
cp "$root/tests/fixtures/black.mp4" "$clip"
: > "$work/empty video"
for invalid in "${clip##*/}" "$work" "$work/missing clip" "$work/empty video"; do
    if install_example "$invalid" > "$work/invalid-install" 2>&1; then
        echo "Installer accepted an unusable video path." >&2
        exit 1
    fi
done
[[ ! -e "$agents/$first.plist" ]]
: > "$MOCK_CALLS"
MOCK_LOADED=""
install_example "$clip"
expect_call "bootstrap $domain $agents/$first.plist"
installed="$test_home/.local/bin/live-wallpaper"
test -x "$installed"
cmp "$work/live-wallpaper" "$installed"
plist_value() {
    /usr/bin/plutil -extract "$1" raw -o - "$agents/$first.plist"
}
[[ $(plist_value Label) == "$first" ]]
[[ $(plist_value ProgramArguments.0) == "$installed" ]]
[[ $(plist_value ProgramArguments.1) == "$clip" ]]
[[ $(plist_value ProgramArguments.2) == 0 ]]
[[ $(plist_value EnvironmentVariables.LIVE_WALLPAPER_LOGIN_JOB) == 1 ]]
[[ $(plist_value KeepAlive.SuccessfulExit) == false ]]
[[ $(plist_value RunAtLoad) == true ]]
for key in StandardOutPath StandardErrorPath; do
    [[ $(plist_value "$key") == "$test_home/Library/Logs/$first.log" ]]
done
