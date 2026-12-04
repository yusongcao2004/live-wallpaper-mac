#!/bin/bash
set -eu

root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"
work=$(mktemp -d "$root/.smoke.XXXXXX")
trap '/usr/bin/find "$work" -depth -delete' EXIT
trap 'exit 1' HUP INT TERM
export TMPDIR="$work"
export CLANG_MODULE_CACHE_PATH="$work/clang-cache"
export XDG_CACHE_HOME="$work/cache"

for script in start-wallpaper.command stop-wallpaper.command; do
    /bin/bash -n "$script"
done
plist=com.example.live-wallpaper.plist
/usr/bin/plutil -lint "$plist"
if [[ $(/usr/bin/plutil -extract Label raw -o - "$plist") != com.example.live-wallpaper ||
      $(/usr/bin/plutil -extract ProgramArguments.2 raw -o - "$plist") != 0 ]]; then
    echo "Expected the example agent label and screen index 0." >&2
    exit 1
fi

compile() {
    /usr/bin/clang -fobjc-arc -O2 -Wall -Wextra -Werror "$1" \
        -framework AppKit -framework AVFoundation -framework QuartzCore \
        -framework CoreGraphics -framework CoreMedia -o "$2"
}
compile live-wallpaper.m "$work/live-wallpaper"
compile tests/playback.m "$work/playback"

/bin/bash "$root/tests/cli.sh" "$work"
"$work/playback"
status=0
LIVE_WALLPAPER_LOGIN_JOB=1 "$work/playback" stall > "$work/stall.log" 2>&1 || status=$?
if [[ $status != 5 ]]; then
    echo "Expected two consecutive stalls to request a restart; got status $status." >&2
    exit 1
fi
"$root/tests/agents.sh" "$work"
echo "Smoke check passed."
