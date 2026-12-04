#!/bin/bash
# Stop the wallpaper agents and disable them at login.
: "${HOME:?Set HOME to your home directory.}"
domain="gui/$EUID"
status=0
for label in com.example.live-wallpaper com.example.live-wallpaper2; do
    service="$domain/$label"
    loaded=0
    if launchctl print "$service" >/dev/null 2>&1; then
        loaded=1
    elif [[ $? != 113 ]]; then
        # Only a missing service can safely be treated as unloaded.
        echo "Could not check $label in $domain." >&2
        status=1
        continue
    elif [[ ! -f "$HOME/Library/LaunchAgents/$label.plist" ]]; then
        continue
    fi
    if ! launchctl disable "$service"; then
        echo "Could not disable $label at login." >&2
        status=1
    fi
    if [[ $loaded == 1 ]] && ! launchctl bootout "$service"; then
        echo "Could not unload $label." >&2
        status=1
    fi
done
if [[ $status == 0 ]]; then
    echo "Wallpaper agents are stopped. Run start-wallpaper.command to enable them again."
fi
exit "$status"
