# live-wallpaper-mac

[English](README.md) · 简体中文 · [Deutsch](README.de.md)

我用一段本地视频作为 macOS 壁纸。一个播放器在一块显示器上循环播放一段静音片段。视频铺满屏幕，宽高比不一致时会裁掉边缘。窗口位于桌面图标后面，点击会穿透它。

## 编译并播放片段

我在 macOS 的终端里、在检出目录的顶层运行这些命令，需要已安装 Command Line Tools 或 Xcode。

```sh
/usr/bin/clang -fobjc-arc -O2 -Wall -Wextra -Werror live-wallpaper.m \
  -framework AppKit -framework AVFoundation -framework QuartzCore \
  -framework CoreGraphics -framework CoreMedia -o live-wallpaper
```

我用一个 macOS 能播放的视频。在提示符处，我把它的路径粘贴在一行里，包括其中的空格，不加 shell 引号。在空行上按 Return 会播放自带的测试片段，它只有一帧黑画面。

```sh
printf 'Video path (Return for test clip): '
IFS= read -r video && ./live-wallpaper "${video:-tests/fixtures/black.mp4}" 0
```

屏幕编号从零开始。主显示器可以省略编号，第二块显示器用 `1`。如果那块显示器没有连接，播放器会等待。编号跟随 macOS 的屏幕列表，重新排列显示器后可能会变。我按 Control-C 停止播放器。

## 登录时启动

我先在终端里检查片段，然后停止播放。接着在同一个目录下运行下面这段代码。它会安装编译好的播放器和一个 LaunchAgent，也就是在我的图形登录会话中运行的任务。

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

对第二块显示器，我用 `label=com.example.live-wallpaper2` 和 `screen=1` 重复这段代码，然后输入第二个片段的路径。启动脚本会启动或重启每个已配置的播放器。要修改已有的配置，我先运行 `./stop-wallpaper.command`，这样下次启动时会加载新设置。

我运行 `./stop-wallpaper.command` 来停止两个已配置的播放器，并关闭登录时播放。运行 `./start-wallpaper.command` 可以重新开启。卸载时，我先停止这些任务，再从 `~/Library/LaunchAgents` 和 `~/Library/Logs` 中删除以每个已安装 label 命名的 plist 和日志，并删除位于 `~/.local/bin/live-wallpaper` 的播放器。

## 播放和日志

当 macOS 报告桌面窗口被完全遮挡、屏幕休眠，或者我的登录会话变为非活动状态时，播放会暂停。播放进行时，播放器每 30 秒检查一次进度。连续卡住两次后，它会带错误退出，让 LaunchAgent 能重启它。

如果登录任务在启动时发现片段缺失或无法使用，它会把原因写进日志，并停止重试。恢复文件后，我运行 `./start-wallpaper.command`。如果换了新路径，我会停止任务并重新运行安装代码。在终端里，无效参数和无法使用的文件会返回非零退出状态。

## 离线检查

```sh
./tests/smoke.sh
```

我用这个检查来编译播放器、测试输入处理，并用一个替代系统服务的桩来检查登录脚本。它运行时不会打开桌面窗口，也不会安装登录任务。
