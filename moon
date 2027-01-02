#!/usr/bin/env bash
# Sets up and starts "M.O.O.N." (2007) by Scott Cawthon with Wine.
# https://github.com/KaleniG/moon
#
# The game itself is not changed. The README explains how this works.
set -euo pipefail

# ── where things are (all can be set from outside) ──────────────────────────
data="${MOON_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/moon}"
case "$data" in /*) ;; *) data="$PWD/$data" ;; esac
here="$(cd "$(dirname "$0")" && pwd)"
name="moon"
title="M.O.O.N."
me="$0"
if [ -n "${MOON_PACKAGED:-}" ]; then me="$name"; fi

archive="M.O.O.N.7z"
# The files of the original download: SHA-256 and name
files=(
  "6a234384d9bc3fe7207f9fe9578082474e00b0407154114b0e955f5c90daa362 M.O.O.N..exe"
  "4448cb76a65999e8122fbd1a430c1ee77d9949985be95bc37e11b26752951921 cncs232.dll"
)
program="M.O.O.N..exe"
game="$data/game"

export WINEPREFIX="${MOON_PREFIX:-$data/wine}"
export WINEDEBUG="${WINEDEBUG:--all}"
# No questions about Mono and Gecko, and no menu entries made by Wine
export WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
WINE="${WINE:-wine}"
WINESERVER="${WINESERVER:-wineserver}"
export WINE WINESERVER

bars="${MOON_BARS:-$data/bars}" # a small program, see clean_bars

soundfont="${MOON_SOUNDFONT:-}" # the sounds for start_music; empty: look for one of the system

cover="${MOON_COVER:-$data/cover}" # keeps the screen black while the game starts, see cover.c

usage() {
  cat <<'USAGE'
Usage: moon [command]

  play               start the game (default)
  install [FILE]     set everything up; FILE is "M.O.O.N.7z",
                     or a folder with the files that are in it
  menu               add the game to your app menu (not needed on NixOS)
  status             show what is installed where

Without FILE, the game is looked for in the folder Game, next to this script, in the
current folder and in your Downloads.
USAGE
}

say() { printf '\033[1m%s\033[0m\n' "$*"; }

die() {
  echo "$name: $*" >&2
  # Started from the app menu, nobody would see that.
  if [ ! -t 2 ] && command -v notify-send >/dev/null; then
    notify-send --app-name="$title" --icon="$name" "$title" "$*" 2>/dev/null || true
  fi
  exit 1
}

need() {
  local missing=() tool
  for tool in "$@"; do command -v "$tool" >/dev/null || missing+=("$tool"); done
  [ "${#missing[@]}" -eq 0 ] || die "please install: ${missing[*]}"
}

# ── installing ──────────────────────────────────────────────────────────────
unpack() { # ARCHIVE FOLDER
  case "$1" in *.exe) mkdir -p "$2"; cp "$1" "$2/"; return ;; esac
  if command -v 7z >/dev/null; then 7z x -bso0 -bsp0 -y -o"$2" "$1"
  elif command -v 7zz >/dev/null; then 7zz x -bso0 -bsp0 -y -o"$2" "$1"
  else need bsdtar; mkdir -p "$2"; bsdtar -xf "$1" -C "$2"; fi
}

first="${files[0]#* }" # the most important one; it tells whether a folder is the right one

find_files() { # [PATH GIVEN BY THE USER]
  local dir
  if [ -n "${1:-}" ]; then
    [ -e "$1" ] || die "no such file: $1"
    if [ -d "$1" ] && [ ! -f "$1/$first" ]; then
      [ -f "$1/Game/$first" ] || die "$first is not in $1"
      printf '%s\n' "$1/Game"
    else
      printf '%s\n' "$1"
    fi
    return
  fi
  for dir in "$here/Game" "$here" "$PWD/Game" "$PWD" "$HOME/Downloads"; do
    if [ -f "$dir/$first" ]; then printf '%s\n' "$dir"; return; fi
    if [ -f "$dir/$archive" ]; then printf '%s\n' "$dir/$archive"; return; fi
  done
  die "the game was not found. Run: $me install \"/path/to/$archive\""
}

check_files() { # FOLDER
  local line file
  for line in "${files[@]}"; do
    file="${line#* }"
    [ -f "$1/$file" ] || die "$file is missing"
    [ "$(sha256sum < "$1/$file" | cut -d' ' -f1)" = "${line%% *}" ] ||
      echo "Note: $file is not the one this was made for; trying it anyway." >&2
  done
}

make_prefix() {
  [ ! -f "$WINEPREFIX/system.reg" ] || return 0
  local link
  say "Creating a Wine folder"
  mkdir -p "$WINEPREFIX"
  "$WINE" wineboot --init >/dev/null 2>&1 || true
  "$WINESERVER" -w
  [ -f "$WINEPREFIX/system.reg" ] || die "Wine could not create its folder. Is a Wine with 32-bit support installed?"
  # Wine links the user's Documents, Desktop, ... into its folder; keep them apart.
  for link in "$WINEPREFIX"/drive_c/users/*/*; do
    if [ -L "$link" ]; then rm "$link"; mkdir "$link"; fi
  done
}

wine_settings() {
  local file="$data/settings.reg" wanted
  # With EmulateModeset, Wine enlarges the picture of games that want a small screen, instead
  # of changing the resolution of the real one (Wine 10 and newer).
  wanted='REGEDIT4

[HKEY_CURRENT_USER\Software\Wine\X11 Driver]
"EmulateModeset"="Y"

[HKEY_CURRENT_USER\Software\Wine\WineDbg]
"ShowCrashDialog"=dword:00000000'
  if [ "$(cat "$file" 2>/dev/null)" != "$wanted" ]; then
    printf '%s\n' "$wanted" > "$file"
    "$WINE" regedit /S "$file" >/dev/null 2>&1 9>&- || true
    "$WINESERVER" -k 9>&- || true
  fi
}

cmd_install() {
  local from line
  need "$WINE" "$WINESERVER" sha256sum
  from="$(realpath "$(find_files "${1:-}")")"
  mkdir -p "$data"
  work="$data/new"
  rm -rf "$work"
  mkdir "$work"
  trap 'rm -rf "$work"' EXIT
  if [ -f "$from" ]; then
    say "Unpacking"
    unpack "$from" "$work/files" || die "could not unpack $from"
    from="$work/files"
    if [ ! -f "$from/$first" ] && [ -f "$from/Game/$first" ]; then from="$from/Game"; fi
  fi
  check_files "$from"
  make_prefix
  if [ ! -x "$bars" ] && command -v gcc >/dev/null; then
    gcc -O2 -o "$bars" "$here/bars.c" -lX11 2>/dev/null || echo "Note: bars.c could not be compiled, so white pieces can stay beside the picture." >&2
  fi
  if [ ! -x "$cover" ] && command -v gcc >/dev/null; then
    gcc -O2 -o "$cover" "$here/cover.c" -lX11 -lXrandr 2>/dev/null || echo "Note: cover.c could not be compiled, so the screen flickers while the game starts." >&2
  fi
  # Over what is there, so that progress saved next to the game stays
  mkdir -p "$game"
  for line in "${files[@]}"; do
    mkdir -p "$(dirname "$game/${line#* }")"
    install -m 644 "$from/${line#* }" "$game/${line#* }"
  done
  [ -f "$game/$program" ] || die "the game was not installed completely; run $me install again"
  wine_settings
  say "Done. Start it with: $me"
  if [ -z "${MOON_PACKAGED:-}" ]; then echo "To add it to your app menu: $me menu"; fi
}

# ── starting ────────────────────────────────────────────────────────────────
# Beside the picture, white pieces of the game's window can stay, because nobody paints there.
# bars.c paints them black, a few times while the game starts. Only for looks: without xdotool or
# that program, it is left out.
clean_bars() {
  local pause window
  command -v xdotool >/dev/null && [ -x "$bars" ] || return 0
  for pause in 0.5 0.5 0.5 0.5 1 1 1 2 2 3 3 5 5 10; do
    sleep "$pause"
    for window in $(xdotool search --onlyvisible --class "$wmclass" 2>/dev/null); do
      timeout 5 "$bars" "$window" 4 3 2>/dev/null || true
    done
  done
}

wmclass="m.o.o.n..exe"

# The music of the game is MIDI: only notes, no sound. Windows has a synthesizer that plays them, Wine
# doesn't. So FluidSynth does that while the game runs; Wine finds it by itself.
start_music() { # sets music_pid
  local file
  music_pid=""
  for file in "$soundfont" /usr/share/sounds/sf2/{default-GM,FluidR3_GM,TimGM6mb}.sf2 /usr/share/soundfonts/{default,FluidR3_GM}.sf2; do
    if [ -f "$file" ]; then break; fi
  done
  if [ ! -f "$file" ] || ! command -v fluidsynth >/dev/null; then
    echo "Note: without fluidsynth and a sound font, the game has no music." >&2
    return
  fi
  # It ends when there is nothing more to read, so it gets a pipe where nothing ever comes.
  rm -f "$data/music"
  mkfifo "$data/music"
  exec 6<> "$data/music"
  rm "$data/music"
  fluidsynth -q -g 0.5 -a pulseaudio -m alsa_seq -o midi.portname="$name" "$file" <&6 6>&- 9>&- >/dev/null 2>&1 &
  music_pid=$!
  exec 6>&-
  for _ in {1..30}; do
    if grep -qs "\"$name\"" /proc/asound/seq/clients || ! kill -0 "$music_pid" 2>/dev/null; then break; fi
    sleep 0.1
  done
}

cmd_play() { # alone | online
  local helpers=() helper file
  need "$WINE" "$WINESERVER" flock
  [ -f "$game/$program" ] || die "The game is not installed yet. In a terminal, run: $me install"
  exec 9> "$data/lock"
  flock -n 9 || die "the game is already open"
  # Nothing of Wine may keep that lock, some of it stays for a while: 9>&-
  wine_settings
  clean_bars 9>&- &
  helpers+=($!)
  if [ -x "$cover" ] && [ -x "$bars" ]; then
    "$cover" "$wmclass" "$bars" 4 3 >/dev/null 2>&1 9>&- &
    helpers+=($!)
  fi
  local music_pid
  start_music
  if [ -n "$music_pid" ]; then helpers+=("$music_pid"); fi
  cd "$game/$(dirname "$program")"
  file="${program##*/}"
  "$WINE" "$file" >"$data/wine.log" 2>&1 9>&- || true
  for helper in "${helpers[@]}"; do kill "$helper" 2>/dev/null || true; done
}

cmd_menu() {
  [ -z "${MOON_PACKAGED:-}" ] || die "the package already added it to the app menu"
  local share="${XDG_DATA_HOME:-$HOME/.local/share}"
  [ -f "$here/icon.png" ] || die "icon.png should be next to this script"
  mkdir -p "$share/applications" "$share/icons/hicolor/256x256/apps" "$data"
  # A copy, so that the menu entry keeps working when the download is deleted.
  if [ "$here" != "$(cd "$data" && pwd)" ]; then cp -r "$here/$name" "$here/icon.png" "$here/bars.c" "$here/cover.c" "$data/"; fi
  cp "$here/icon.png" "$share/icons/hicolor/256x256/apps/$name.png"
  cat > "$share/applications/$name.desktop" <<ENTRY
[Desktop Entry]
Type=Application
Name=$title
Comment=A robot explores the moon
Exec="$data/$name"
Icon=$name
Categories=Game;
StartupWMClass=m.o.o.n..exe
ENTRY
  if command -v update-desktop-database >/dev/null; then update-desktop-database -q "$share/applications" || true; fi
  say "Added to your app menu."
}

cmd_status() {
  echo "Game : $(if [ -f "$game/$program" ]; then echo "$game"; else echo 'not installed'; fi)"
  echo "Wine : $("$WINE" --version 2>/dev/null || echo 'not installed')"
}

case "${1:-play}" in
  play) cmd_play alone ;;
  install) cmd_install "${2:-}" ;;
  menu) cmd_menu ;;
  status) cmd_status ;;
  -h | --help | help) usage ;;
  *) usage >&2; exit 2 ;;
esac
