#!/bin/bash
# Start the installed wallpaper agents, or restart their players.
: "${HOME:?Set HOME to your home directory.}"
domain="gui/$EUID"

start_agent() {
    local label=$1 plist=$2 loaded=0
    if launchctl print "$domain/$label" >/dev/null 2>&1; then
        loaded=1
    elif [[ $? != 113 ]]; then
        # launchctl print returns 113 for an absent service.
        echo "Could not check $label in $domain." >&2
        return 1
    fi
    launchctl enable "$domain/$label" || return 1
    if [[ $loaded == 1 ]]; then
        launchctl kickstart -k "$domain/$label"
    else
        # RunAtLoad starts the player when launchd loads the plist.
        launchctl bootstrap "$domain" "$plist"
    fi
}

found=0
status=0
for label in com.example.live-wallpaper com.example.live-wallpaper2; do
    plist="$HOME/Library/LaunchAgents/$label.plist"
    [[ -f "$plist" ]] || continue
    found=1
    if start_agent "$label" "$plist"; then
        echo "Start requested for $label."
    else
        echo "Could not start $label." >&2
        status=1
    fi
done
if [[ $found == 0 ]]; then
    echo "Install the example LaunchAgent as described in README.md first." >&2
    exit 1
fi
exit "$status"
