# live-wallpaper-mac

[English](README.md) · [简体中文](README.zh-CN.md) · Deutsch

Ich nutze ein lokales Video als macOS-Hintergrundbild. Ein Player spielt einen stummen Clip in Schleife auf einem Display ab. Das Video füllt den Bildschirm und wird an den Rändern beschnitten, wenn die Seitenverhältnisse nicht übereinstimmen. Das Fenster liegt hinter den Schreibtischsymbolen und lässt Klicks durch.

## Bauen und einen Clip abspielen

Ich führe diese Befehle auf oberster Ebene des Checkouts im Terminal auf macOS aus, mit installierten Command Line Tools oder Xcode.

```sh
/usr/bin/clang -fobjc-arc -O2 -Wall -Wextra -Werror live-wallpaper.m \
  -framework AppKit -framework AVFoundation -framework QuartzCore \
  -framework CoreGraphics -framework CoreMedia -o live-wallpaper
```

Ich verwende ein Video, das macOS abspielen kann. An der Eingabeaufforderung füge ich seinen Pfad in einer Zeile ein, mit allen Leerzeichen und ohne Shell-Anführungszeichen. Drücke ich bei leerer Zeile Return, wird der mitgelieferte Testclip abgespielt, ein einzelnes schwarzes Frame.

```sh
printf 'Video path (Return for test clip): '
IFS= read -r video && ./live-wallpaper "${video:-tests/fixtures/black.mp4}" 0
```

Die Bildschirmnummern beginnen bei null. Für das Hauptdisplay kann ich die Nummer weglassen, für das zweite Display nehme ich `1`. Ist dieses Display nicht angeschlossen, wartet der Player. Die Nummern folgen der Bildschirmliste von macOS und können sich ändern, wenn ich die Displays neu anordne. Mit Control-C stoppe ich den Player.

## Beim Login starten

Zuerst prüfe ich den Clip im Terminal und stoppe die Wiedergabe. Dann führe ich diesen Block im selben Verzeichnis aus. Er installiert den kompilierten Player und einen LaunchAgent, also einen Job, der in meiner grafischen Login-Sitzung läuft.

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

Für ein zweites Display wiederhole ich den Block mit `label=com.example.live-wallpaper2` und `screen=1` und gebe dann den Pfad des zweiten Clips ein. Das Startskript startet jeden konfigurierten Player oder startet ihn neu. Um eine bestehende Konfiguration zu ändern, führe ich zuerst `./stop-wallpaper.command` aus, damit der nächste Start die neuen Einstellungen lädt.

Mit `./stop-wallpaper.command` stoppe ich beide konfigurierten Player und schalte die Wiedergabe beim Login ab. Mit `./start-wallpaper.command` schalte ich sie wieder ein. Zum Deinstallieren stoppe ich die Jobs und entferne die nach jedem installierten Label benannte plist und Logdatei aus `~/Library/LaunchAgents` und `~/Library/Logs`, dazu den Player unter `~/.local/bin/live-wallpaper`.

## Wiedergabe und Logs

Die Wiedergabe pausiert, wenn macOS meldet, dass das Schreibtischfenster vollständig verdeckt ist, die Bildschirme in den Ruhezustand gehen oder meine Login-Sitzung inaktiv wird. Während die Wiedergabe läuft, prüft der Player alle 30 Sekunden seinen Fortschritt. Nach zwei aufeinanderfolgenden Hängern beendet er sich mit einem Fehler, damit der LaunchAgent ihn neu starten kann.

Findet der Login-Job beim Start einen fehlenden oder unbrauchbaren Clip, schreibt er den Grund in sein Log und versucht es nicht weiter. Nachdem ich die Datei wiederhergestellt habe, führe ich `./start-wallpaper.command` aus. Für einen neuen Pfad stoppe ich den Job und wiederhole den Installationsblock. Im Terminal liefern ungültige Argumente und unbrauchbare Dateien einen Exit-Status ungleich null.

## Offline-Prüfung

```sh
./tests/smoke.sh
```

Mit dieser Prüfung kompiliere ich den Player, teste die Eingabeverarbeitung und prüfe die Login-Skripte mit einem Ersatz für den Systemdienst. Sie läuft, ohne ein Schreibtischfenster zu öffnen oder einen Login-Job zu installieren.
