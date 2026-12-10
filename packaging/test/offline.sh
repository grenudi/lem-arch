#!/usr/bin/env bash
# Proves Lem's first start without a network: on a system where lem is installed (CI runs this in such
# an image with --network none), a new user's lem-ncurses shows a file and quits on C-x C-c - its
# Quicklisp, which upstream sets up from the network at a first start, is left for a later one. Every
# step has a time limit, and any failure stops the proof.
#
# usage: offline.sh
set -euo pipefail
fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "  ok  $*"; }

! timeout 10 getent hosts github.com >/dev/null || fail "this system reaches the network: no proof of an offline start"
useradd -m v
printf '(defun markeroffline ())\n' > /home/v/a.lisp
chown v: /home/v/a.lisp
mkfifo -m 666 /tmp/keys; : > /tmp/screen.txt; chmod 666 /tmp/screen.txt
su v -c "cd ~ && TERM=xterm-256color timeout 180 script -qfec 'lem-ncurses a.lisp' /dev/null < /tmp/keys > /tmp/screen.txt 2>&1" &
pid=$!
exec 3>/tmp/keys
seen=no
for _ in $(seq 1 150); do
  if grep -qF markeroffline /tmp/screen.txt; then seen=yes; break; fi
  kill -0 "$pid" 2>/dev/null || break
  sleep 1
done
[ "$seen" = yes ] || { exec 3>&-; kill "$pid" 2>/dev/null || true; tr -cd '[:print:]\n' < /tmp/screen.txt | tail -20 >&2; fail "offline, lem-ncurses never showed the file"; }
sleep 1
printf '\030\003' >&3
exec 3>&-
rc=0
wait "$pid" || rc=$?
! grep -qE 'debugger invoked|Backtrace for' /tmp/screen.txt || { tr -cd '[:print:]\n' < /tmp/screen.txt | tail -20 >&2; fail "offline, lem-ncurses: a backtrace"; }
[ "$rc" -eq 0 ] || fail "offline, lem-ncurses did not quit on C-x C-c (exit $rc)"
ok "without a network, a first start of lem-ncurses shows the file and quits on C-x C-c"
