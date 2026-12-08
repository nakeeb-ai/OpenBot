#!/usr/bin/env bash
#
# Minimal restart-on-crash supervisor for the OpenBot + Hermes Codespace.
# Services are declared in scripts/supervisor.conf as `name|command` lines and kept
# running across crashes, so nothing depends on a foreground terminal staying open.
#
# Usage:
#   scripts/supervisor.sh start [service ...]   start the supervisor (idempotent)
#   scripts/supervisor.sh stop  [service ...]   stop the supervisor and services
#   scripts/supervisor.sh status                show per-service state
#
# Runtime state lives in .logs/supervisor/ (gitignored): pidfiles and per-service logs.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_DIR="${SUPERVISOR_RUN_DIR:-$REPO_ROOT/.logs/supervisor}"
CONF="${SUPERVISOR_CONF:-$REPO_ROOT/scripts/supervisor.conf}"
POLL_INTERVAL="${SUPERVISOR_POLL_INTERVAL:-5}"
BACKOFF_THRESHOLD=30   # a service younger than this counts as crash-looping
BACKOFF_WAIT=60

export PATH="$HOME/.bun/bin:$HOME/.local/bin:$HOME/.hermes/bin:$HOME/bin:$PATH"
mkdir -p "$RUN_DIR"

say() { printf '%s [supervisor] %s\n' "$(date -u '+%H:%M:%S')" "$*"; }

services() {
  if [ "$#" -gt 0 ]; then
    printf '%s\n' "$@"
  else
    grep -vE '^\s*(#|$)' "$CONF" | sed 's/|.*//'
  fi
}

command_for() {
  grep -vE '^\s*(#|$)' "$CONF" | while IFS='|' read -r name cmd; do
    [ "$name" = "$1" ] && printf '%s' "$cmd" && break
  done
}

pidfile()  { printf '%s/%s.pid' "$RUN_DIR" "$1"; }
logfile()  { printf '%s/%s.log' "$RUN_DIR" "$1"; }
marker()   { printf '_SUPERVISOR_SERVICE=%s' "$1"; }

# Find the live pid of a service by its environment marker; a pidfile alone lies
# after pid reuse, so liveness always comes from the marker scan.
find_pid() {
  local p
  for p in /proc/[0-9]*; do
    [ -r "$p/environ" ] || continue
    tr '\0' '\n' < "$p/environ" 2>/dev/null | grep -qxF "$(marker "$1")" && { basename "$p"; return 0; }
  done
  return 1
}

is_running() {
  [ -n "$(find_pid "$1")" ]
}

start_one() {
  local name="$1" cmd
  cmd="$(command_for "$name")"
  if [ -z "$cmd" ]; then
    say "no command for service '$name' in $CONF"
    return 1
  fi
  if is_running "$name"; then
    say "$name already running (pid $(find_pid "$name"))"
    return 0
  fi
  rm -f "$(pidfile "$name")"
  date -u '+%Y-%m-%dT%H:%M:%SZ restart' >> "$(logfile "$name")"
  setsid env "$(marker "$name")" bash -c "exec $cmd" >> "$(logfile "$name")" 2>&1 < /dev/null &
  echo $! > "$(pidfile "$name")"
  say "$name started (pid $!, cmd: ${cmd:0:80})"
}

stop_one() {
  local name="$1" pid
  pid="$(find_pid "$name")"
  if [ -n "$pid" ]; then
    kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
    say "$name stopped (pid $pid)"
  fi
  rm -f "$(pidfile "$name")"
}

age_seconds() {
  local pf pid start now
  pf="$(pidfile "$1")"
  pid="$(cat "$pf" 2>/dev/null)" || { echo 999999; return; }
  start="$(stat -c %Y "$pf" 2>/dev/null || echo 0)"
  now="$(date +%s)"
  echo $(( now - start ))
}

supervise_loop() {
  say "supervisor loop started (conf: $CONF, poll: ${POLL_INTERVAL}s)"
  # Let `start`'s explicit start_one calls win the race for the first pass.
  sleep "$POLL_INTERVAL"
  while true; do
    while IFS='|' read -r name cmd; do
      [ -n "$name" ] || continue
      if ! is_running "$name"; then
        if [ "$(age_seconds "$name")" -lt "$BACKOFF_THRESHOLD" ]; then
          say "$name exited immediately; backing off ${BACKOFF_WAIT}s (check $(logfile "$name"))"
          sleep "$BACKOFF_WAIT"
        fi
        start_one "$name"
      fi
    done < <(grep -vE '^\s*(#|$)' "$CONF")
    sleep "$POLL_INTERVAL"
  done
}

cmd_start() {
  local spf="$RUN_DIR/supervisor.pid"
  if [ -f "$spf" ] && kill -0 "$(cat "$spf" 2>/dev/null)" 2>/dev/null; then
    say "supervisor already running (pid $(cat "$spf"))"
  else
    nohup bash "$0" __loop >> "$RUN_DIR/supervisor.log" 2>&1 < /dev/null &
    echo $! > "$spf"
    say "supervisor started (pid $!)"
  fi
  local name
  for name in "$@"; do
    [ -n "$(command_for "$name")" ] && start_one "$name"
  done
}

cmd_stop() {
  local spf="$RUN_DIR/supervisor.pid"
  if [ -f "$spf" ]; then
    local pid
    pid="$(cat "$spf" 2>/dev/null)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      kill -TERM "$pid" 2>/dev/null || true
      say "supervisor stopped (pid $pid)"
    fi
    rm -f "$spf"
  fi
  local name
  for name in $(services "$@"); do
    stop_one "$name"
  done
}

cmd_status() {
  local name rc=0
  if [ -f "$RUN_DIR/supervisor.pid" ] && kill -0 "$(cat "$RUN_DIR/supervisor.pid" 2>/dev/null)" 2>/dev/null; then
    echo "supervisor: running (pid $(cat "$RUN_DIR/supervisor.pid"))"
  else
    echo "supervisor: not running"
    rc=1
  fi
  for name in $(services); do
    if is_running "$name"; then
      echo "$name: running (pid $(cat "$(pidfile "$name")"))"
    else
      echo "$name: not running"
      rc=1
    fi
  done
  return "$rc"
}

case "${1:-status}" in
  start)  shift; cmd_start "$@" ;;
  stop)   shift; cmd_stop "$@" ;;
  status) cmd_status ;;
  __loop) supervise_loop ;;
  *) echo "usage: $0 {start|stop|status} [service ...]" >&2; exit 2 ;;
esac
