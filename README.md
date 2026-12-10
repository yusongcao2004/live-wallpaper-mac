# live-wallpaper-mac

English · [简体中文](README.zh-CN.md) · [Deutsch](README.de.md)

I use a local video as my macOS wallpaper. One player loops one muted clip on one display. The video fills the screen and crops at the edges when the aspect ratios differ. The window sits behind the desktop icons and lets clicks through.

## Build and play a clip

I run these commands from the top of the checkout in Terminal on macOS, with the Command Line Tools or Xcode installed.

```sh
/usr/bin/clang -fobjc-arc -O2 -Wall -Wextra -Werror live-wallpaper.m \
  -framework AppKit -framework AVFoundation -framework QuartzCore \
  -framework CoreGraphics -framework CoreMedia -o live-wallpaper
```

I use a video that macOS can play. At the prompt I paste its path on one line, including any spaces, without shell quotes. Pressing Return on an empty line plays the bundled test clip, a single black frame.

```sh
printf 'Video path (Return for test clip): '
IFS= read -r video && ./live-wallpaper "${video:-tests/fixtures/black.mp4}" 0
```

Screen numbers start at zero. I can omit the number for the primary display or use `1` for the second display. The player waits if that display is disconnected. The numbers follow the macOS screen list and can change when I rearrange displays. I press Control-C to stop the player.

## Start at login

I first check the clip in Terminal and stop playback. Then I run this block from the same directory. It installs the compiled player and a LaunchAgent, a job that runs in my graphical login session.

```sh
(
  set -eu
  : "${HOME:?Set HOME to your home directory.}"
  label=com.example.live-wallpaper
  screen=0
  printf 'Absolute video path: '
  IFS= read -r video
  case "$video" in
    /*) ;;
    *) echo "Enter an absolute video path." >&2; exit 1 ;;
  esac
  if ! [ -f "$video" ] || ! [ -r "$video" ] || ! [ -s "$video" ]; then
    echo "Choose a readable, nonempty video file." >&2
    exit 1
  fi

  bin="$HOME/.local/bin/live-wallpaper"
  logs="$HOME/Library/Logs"
  agents="$HOME/Library/LaunchAgents"
  mkdir -p "$HOME/.local/bin" "$logs" "$agents"
  install -m 755 live-wallpaper "$bin"
  config=$(mktemp "$agents/$label.XXXXXX")
  trap 'rm -f -- "$config"' EXIT
  cp com.example.live-wallpaper.plist "$config"
  plutil -replace Label -string "$label" "$config"
  plutil -replace ProgramArguments.0 -string "$bin" "$config"
  plutil -replace ProgramArguments.1 -string "$video" "$config"
  plutil -replace ProgramArguments.2 -string "$screen" "$config"
  plutil -replace StandardOutPath -string "$logs/$label.log" "$config"
  plutil -replace StandardErrorPath -string "$logs/$label.log" "$config"
  plutil -lint "$config"
  chmod 644 "$config"
  mv -f "$config" "$agents/$label.plist"
  ./start-wallpaper.command
)
```

For a second display I repeat the block with `label=com.example.live-wallpaper2` and `screen=1`, then enter the second clip's path. The start script starts or restarts each configured player. To change an existing configuration, I run `./stop-wallpaper.command` first so the next start loads the new settings.

I run `./stop-wallpaper.command` to stop both configured players and disable login playback. I run `./start-wallpaper.command` to enable it again. To uninstall, I stop the jobs and remove the plist and log named for each installed label from `~/Library/LaunchAgents` and `~/Library/Logs`, plus the player at `~/.local/bin/live-wallpaper`.

## Playback and logs

Playback pauses when macOS reports that the desktop window is fully covered, the screens sleep, or my login session becomes inactive. While playback is active, the player checks its progress every 30 seconds. After two consecutive stalls it exits with an error so the LaunchAgent can restart it.

If the login job finds a missing or unusable clip at startup, it writes the reason to its log and stops retrying. After restoring the file I run `./start-wallpaper.command`. For a new path I stop the job and repeat the install block. In Terminal, invalid arguments and unusable files return a nonzero exit status.

## Offline check

```sh
./tests/smoke.sh
```

I use this check to compile the player, test input handling and check the login scripts with a stand-in for the system service. It runs without opening a desktop window or installing a login job.
