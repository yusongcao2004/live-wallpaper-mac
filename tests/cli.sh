#!/bin/bash
set -eu

work=${1:?Pass the smoke test working directory}
player="$work/live-wallpaper"
unset LIVE_WALLPAPER_LOGIN_JOB
cd "$work"

expect_error() {
    local expected=$1 message=$2 result=0
    shift 2
    "$player" "$@" >cli.out 2>cli.err || result=$?
    if [[ $result != "$expected" ]] || ! grep -Fq -- "$message" cli.err; then
        printf 'Expected status %s and "%s", got %s.\n' "$expected" "$message" "$result" >&2
        cat cli.err >&2
        exit 1
    fi
}

usage='usage: live-wallpaper <video-file> [screen-index]'
expect_error 64 "$usage"
grep -Fxq -- "$usage" cli.err
expect_error 64 "$usage" missing.mp4 0 extra
for index in '' two '1x' '-1' '+1' ' 1' '1 ' '1.0' $'\xff' "$(printf '9%.0s' {1..30})"; do
    expect_error 64 'invalid screen index' missing.mp4 "$index"
done

expect_error 64 'nonempty UTF-8 video path' ''
expect_error 64 'nonempty UTF-8 video path' $'bad\xff.mp4'
missing='-片 段&$[1].mp4'
expect_error 66 "cannot read video: $missing:" "$missing"
for index in 0 1 002; do
    expect_error 66 "cannot read video: $missing:" "$missing" "$index"
done

mkdir 'clip folder'
mkfifo 'clip pipe'
expect_error 66 'expected a regular video file: clip folder' 'clip folder'
expect_error 66 'expected a regular video file: clip pipe' 'clip pipe'
: >'empty clip.mp4'
ln -s 'empty clip.mp4' clip-link
expect_error 65 'empty video file: clip-link' clip-link
printf x >unreadable.mp4
chmod 000 unreadable.mp4
if [[ ! -r unreadable.mp4 ]]; then
    expect_error 66 'cannot read video: unreadable.mp4:' unreadable.mp4
fi

printf 'invalid media' >broken.mp4
expect_error 65 'video has no positive duration: broken.mp4' broken.mp4

# A mono PCM wave with 80 silent 16-bit samples at 8 kHz.
{
    printf 'RIFF\xc4\0\0\0WAVEfmt \x10\0\0\0\1\0\1\0\x40\x1f\0\0\x80\x3e\0\0\2\0\x10\0'
    printf 'data\xa0\0\0\0'
    printf '\0%.0s' {1..160}
} >audio.wav
expect_error 65 'expected a playable video track: audio.wav' audio.wav

# The login job logs configuration errors and stays stopped until restarted.
export LIVE_WALLPAPER_LOGIN_JOB=1
expect_error 0 'invalid screen index' missing.mp4 two
expect_error 0 'cannot read video: missing.mp4:' missing.mp4
expect_error 0 'expected a playable video track: audio.wav' audio.wav
