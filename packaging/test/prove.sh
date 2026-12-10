#!/usr/bin/env bash
# Proves the built packages on a clean Arch system: installed by pacman with their dependencies, then
# used as a person would - lem-ncurses in a terminal shows a file of each kind and quits on C-x C-c;
# lem's SDL2 window opens on a display (Xvfb), draws the file, closes on C-x C-c and the process ends;
# the external Lisp of M-x slime loads micros from where the image points; qlot initialises a project.
# Every step has a time limit, and any failure stops the proof.
#
# usage: prove.sh DIR   (DIR holds the built lem-*.pkg.tar.zst and qlot-*.pkg.tar.zst)
# env:   SHOT  where to keep the SDL2 window's picture (default /tmp/lem-sdl2.png)
set -euo pipefail
dir="$1"
shot="${SHOT:-/tmp/lem-sdl2.png}"
fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "  ok  $*"; }
# quietly, but a failure shows what it said
run() { "$@" > /tmp/step.log 2>&1 || { tail -30 /tmp/step.log >&2; fail "$*"; }; }

run timeout 600 pacman -Syu --noconfirm
run timeout 600 pacman -S --noconfirm --needed xorg-server-xvfb xorg-xwininfo xdotool imagemagick
run timeout 600 pacman -U --noconfirm "$dir"/qlot-*.pkg.tar.zst "$dir"/lem-*.pkg.tar.zst
want="$(pacman -Q lem | cut -d' ' -f2)"; want="${want%-*}"
ok "installed: $(pacman -Q lem qlot | tr '\n' ' ')"

for bin in lem lem-ncurses; do
  out="$(timeout 60 "$bin" -v </dev/null 2>&1)" || fail "$bin -v: $out"
  grep -qF "$want" <<<"$out" || fail "$bin -v says '$out', not $want"
  ok "$bin -v: $out"
done

useradd -m u
cd /home/u
# qlot as a user uses it: a project initialised (its first run compiles qlot into the user's cache)
su - u -c "mkdir -p q && cd q && timeout 600 qlot init" > /tmp/qlot.txt 2>&1 || { tail -20 /tmp/qlot.txt >&2; fail "qlot init"; }
[ -f /home/u/q/qlfile ] || fail "qlot init wrote no qlfile"
ok "qlot init makes a project's qlfile"

printf '(defun markerlisp (x) (* x 2))\n' > a.lisp
printf '{"markerjson": [1, 2]}\n' > b.json
printf '# markermd\n\nx\n' > c.md
printf 'markeryaml: 1\n' > d.yaml
chown u: a.lisp b.json c.md d.yaml

# ncurses FILE MARKER: lem-ncurses in a terminal (script), shown FILE until MARKER is on the
# screen, then C-x C-c typed; it must quit by itself, without the debugger
ncurses() {
  rm -f /tmp/keys /tmp/screen.txt; mkfifo -m 666 /tmp/keys; : > /tmp/screen.txt; chmod 666 /tmp/screen.txt
  su u -c "cd ~ && TERM=xterm-256color timeout 180 script -qfec 'lem-ncurses $1' /dev/null < /tmp/keys > /tmp/screen.txt 2>&1" &
  local pid=$! rc=0 seen=no
  exec 3>/tmp/keys
  for _ in $(seq 1 150); do
    if grep -qF "$2" /tmp/screen.txt; then seen=yes; break; fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  [ "$seen" = yes ] || { exec 3>&-; kill "$pid" 2>/dev/null || true; tr -cd '[:print:]\n' < /tmp/screen.txt | tail -20 >&2; fail "lem-ncurses $1 never showed $2"; }
  sleep 1
  printf '\030\003' >&3
  exec 3>&-
  wait "$pid" || rc=$?
  ! grep -q 'debugger invoked' /tmp/screen.txt || { tr -cd '[:print:]\n' < /tmp/screen.txt | tail -20 >&2; fail "lem-ncurses $1: the debugger"; }
  [ "$rc" -eq 0 ] || fail "lem-ncurses $1 did not quit on C-x C-c (exit $rc)"
}
ncurses a.lisp markerlisp; ok "lem-ncurses shows a.lisp and quits on C-x C-c"
ncurses b.json markerjson; ok "lem-ncurses shows b.json and quits on C-x C-c"
ncurses c.md markermd; ok "lem-ncurses shows c.md and quits on C-x C-c"
ncurses d.yaml markeryaml; ok "lem-ncurses shows d.yaml and quits on C-x C-c"

# M-x slime starts an external SBCL that loads micros from (asdf:system-source-file :micros): the image
# names the installed copy, and a plain SBCL loads it from there
rm -f /home/u/micros-file
mkdir -p /home/u/.lem
printf '(with-open-file (s "/home/u/micros-file" :direction :output) (princ (asdf:system-source-file (asdf:find-system :micros)) s))\n' > /home/u/.lem/init.lisp
chown -R u: /home/u/.lem
ncurses a.lisp markerlisp
rm /home/u/.lem/init.lisp
[ "$(cat /home/u/micros-file 2>/dev/null)" = /usr/share/lem/micros/micros.asd ] || fail "the image points micros at '$(cat /home/u/micros-file 2>/dev/null)'"
su u -c "cd ~ && timeout 300 sbcl --non-interactive --eval '(require :asdf)' --eval '(asdf:load-asd #p\"/usr/share/lem/micros/micros.asd\")' --eval '(asdf:load-system :micros)' --eval '(uiop:quit (if (find-package :micros) 0 1))'" > /tmp/micros.txt 2>&1 ||
  { tail -20 /tmp/micros.txt >&2; fail "an external SBCL cannot load micros from /usr/share/lem/micros"; }
ok "M-x slime's micros: the image points at /usr/share/lem/micros, and an external SBCL loads it"

# the SDL2 frontend: its window on a virtual display, drawn, then C-x C-c to it; the process must end
Xvfb :9 -screen 0 1280x900x24 >/dev/null 2>&1 &
xvfb=$!
trap 'kill "$xvfb" 2>/dev/null || true' EXIT
for _ in $(seq 1 20); do DISPLAY=:9 xwininfo -root >/dev/null 2>&1 && break; sleep 0.5; done
su u -c "cd ~ && DISPLAY=:9 timeout 120 lem a.lisp" > /tmp/sdl2.txt 2>&1 &
lem=$!
win=""
for _ in $(seq 1 60); do
  win="$(DISPLAY=:9 xdotool search --name '^Lem' 2>/dev/null | head -1 || true)"
  [ -n "$win" ] && break
  kill -0 "$lem" 2>/dev/null || break
  sleep 1
done
[ -n "$win" ] || { tail -20 /tmp/sdl2.txt >&2; fail "lem opened no window"; }
sleep 8
kill -0 "$lem" 2>/dev/null || { tail -30 /tmp/sdl2.txt >&2; fail "lem ended by itself after opening its window"; }
DISPLAY=:9 timeout 20 import -window root "$shot" || fail "no picture of the display"
colours="$(timeout 20 magick identify -format %k "$shot")"
[ "$colours" -gt 8 ] || fail "the window drew nothing ($colours colours on the display)"
ok "lem opens its SDL2 window and draws the file ($colours colours; the picture: $shot)"
# no window manager here: the window is given the keyboard directly, then the keys typed
DISPLAY=:9 timeout 10 xdotool windowfocus --sync "$win" || fail "the window cannot take the keyboard"
DISPLAY=:9 timeout 10 xdotool key --delay 200 ctrl+x ctrl+c || fail "xdotool could not type C-x C-c"
rc=0
timeout 30 tail --pid="$lem" -f /dev/null || rc=$?
[ "$rc" -eq 0 ] || { kill "$lem" 2>/dev/null || true; fail "lem did not end after C-x C-c"; }
! grep -q 'debugger invoked' /tmp/sdl2.txt || { tail -20 /tmp/sdl2.txt >&2; fail "lem (SDL2): the debugger"; }
ok "lem closes on C-x C-c and ends"
echo "PASS: lem and qlot, installed and used"
