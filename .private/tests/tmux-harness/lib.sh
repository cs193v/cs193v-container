# shellcheck shell=bash
#
# Shared test driver for the CS193V tmux suite.
#
# THIS FILE RUNS INSIDE THE CONTAINER, NOT ON THE HOST. 65-tmux.sh copies this directory in
# with `podman cp` and runs suite.sh there, so what gets tested is the real installed
# /etc/cs193v/tmux.conf, the image's own tmux and terminfo, and the real /etc/bash.bashrc
# hook -- rather than a copy of the config exercised against whatever tmux the host has.
#
# Two consequences worth knowing:
#   * bash here is the container's bash 5, so the project's bash 3.2 rule does not apply to
#     this directory. It applies to 65-tmux.sh, which is the part that runs on a TA's Mac.
#     10-static.sh says so at the assertion that would otherwise catch this.
#   * `python3`, `pgrep`, `awk` and `od` are all present in the image, so nothing here needs
#     a fallback for a missing tool. If one goes missing the suite should fail loudly.
#
# Forked from the multiplexer prototype's harness/lib.sh; see suite.sh for the divergences.
#
# The trick that makes all of this testable: we run the multiplexer under test inside a
# *separate* tmux instance (on its own socket, its own config, status bar off). That outer
# tmux gives us three things a plain script cannot get:
#
#   1. a real PTY at a fixed, known size (so screen positions are deterministic)
#   2. `send-keys -H`, which writes exact raw bytes to the inner program's PTY -- letting us
#      emulate precisely what macOS Terminal.app vs Windows Terminal would send, including
#      mouse events
#   3. `capture-pane -p -e`, which screenshots the inner program's rendered output *with*
#      its SGR color sequences, so we can assert on both text and legibility
#
# The outer tmux is a measuring instrument only; it is never the thing under test.

HX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# FORK: the prototype prepended a rootless .local-prefix extraction to PATH and fell back to
# a tmux binary bundled inside it. Both are gone. In this container tmux is an apt package at
# a known path, and the whole point of running in here is to test THAT tmux -- a fallback
# that silently picked up a different binary would turn "the image is missing tmux", which is
# a total failure for every student, into a green run.
HX_TMUX="${HX_TMUX:-$(command -v tmux || true)}"
[ -x "$HX_TMUX" ] || { printf 'FAIL\ttmux:harness-found-no-tmux\tno tmux on PATH in the container\n'; exit 1; }

HX_SOCK="${HX_SOCK:-hx-$$}"
HX_W="${HX_W:-100}"
HX_H="${HX_H:-30}"

# FORK: ONE SCRATCH ROOT FOR EVERYTHING THIS HARNESS WRITES, so one rm owns the lot and one
# glob finds whatever a killed run left. There used to be no root and no rm at all: the fixture
# directory alone put 15 MB of copied python3 into the container's /tmp per run -- on the GREEN
# path, not only on a crash -- and /tmp in here is the writable layer
# (.config/container.args, its rejected "--tmpfs /tmp" entry), so nothing short of `--rebuild`
# ever took it back. 230 MB had accumulated across sixteen runs of this suite when #190 measured
# it.
#
# THE DRIVER PICKS THE PATH, not this file. 65-tmux.sh passes HX_TMPROOT because it is the thing
# that has to clean up after a harness it cannot signal (ERRORS.md D1a) and the only place where
# every inner server is provably dead. It also leaves ONE spelling of the path rather than one
# here and a second literal in the driver's own /proc filter -- those two used to agree only
# because the image happens to set no TMPDIR.
#
# DERIVED, NOT STORED, and the fallback for a hand-run in the container keeps that property.
# Suites call FAKEBIN="$(hx_fake_binary claude)" inside a command substitution, so a variable
# this file assigned would be lost to the caller; $$ and the environment are both identical in
# the parent and in any subshell, and a plain assignment is not.
hx_tmproot() { printf '%s' "${HX_TMPROOT:-${TMPDIR:-/tmp}/hx-run.$$}"; }

# A scratch file or directory under the root. Everything here goes through one of these two or
# names the root itself, and tmux:harness-scratch-stays-under-the-root in 10-static.sh is what
# keeps that true: a bare `mktemp` lands in /tmp/tmp.XXXXXX, where the driver's sweep cannot see
# it and the leak is invisible again. Three of #190's four leaks were exactly that.
hx_scratch()     { local d; d="$(hx_tmproot)"; mkdir -p "$d" && mktemp    "$d/s.XXXXXX"; }
hx_scratch_dir() { local d; d="$(hx_tmproot)"; mkdir -p "$d" && mktemp -d "$d/d.XXXXXX"; }

HX_PASS=0
HX_FAIL=0
HX_SKIP=0
declare -a HX_FAILURES=()

if [ -t 1 ]; then C_G=$'\033[32m'; C_R=$'\033[31m'; C_Y=$'\033[33m'; C_B=$'\033[1m'; C_0=$'\033[0m'
else C_G=""; C_R=""; C_Y=""; C_B=""; C_0=""; fi

# shellcheck source=keys.sh
. "$HX_DIR/keys.sh"

# --- assertions -------------------------------------------------------------

# FORK: every result is also written to $HX_TSV as one tab-separated line, so the host-side
# driver (65-tmux.sh) can replay each check through lib/assert.sh's pass/fail/skip. Without
# this the whole suite would collapse into a single pass-or-fail line in the project's
# report, and a failure would name nothing.
#
# The description doubles as the assertion name, slugified into the project's house style --
# "session starts and the tab bar is visible" becomes
# tmux:session-starts-and-the-tab-bar-is-visible. Details are squeezed onto one line,
# because a newline in the middle of a record would be read as the start of a new one.
hx_slug() {
  printf '%s' "$1" | tr 'A-Z' 'a-z' \
    | sed -e 's/[^a-z0-9]\{1,\}/-/g' -e 's/^-//' -e 's/-$//' -e 's/^/tmux:/'
}
hx_emit() { # status desc [detail]
  [ -n "${HX_TSV:-}" ] || return 0
  printf '%s\t%s\t%s\n' "$1" "$(hx_slug "$2")" \
    "$(printf '%s' "${3:-}" | tr '\t\n' '  ' | sed 's/  */ /g')" >> "$HX_TSV"
}

hx_pass() { HX_PASS=$((HX_PASS + 1)); hx_emit PASS "$1"; printf '  %sPASS%s %s\n' "$C_G" "$C_0" "$1"; }
hx_fail() {
  HX_FAIL=$((HX_FAIL + 1))
  HX_FAILURES+=("$1")
  hx_emit FAIL "$1" "${2:-}"
  printf '  %sFAIL%s %s\n' "$C_R" "$C_0" "$1"
  [ -n "${2:-}" ] && printf '       %s\n' "$2"
  return 0
}
hx_skip() { HX_SKIP=$((HX_SKIP + 1)); hx_emit SKIP "$1" "${2:-}"; printf '  %sSKIP%s %s\n' "$C_Y" "$C_0" "$1"; }
hx_note() { printf '       %s\n' "$1"; }

# A VALUE, NOT A VERDICT -- the project's own record() one level out, reachable from in here.
#
# hx_note is not this. A note goes to the suite's stdout, which 65-tmux.sh writes to a temp file
# and throws away, so a number worth reading later is not readable at all: #145 was diagnosed by
# instrumenting a copy of this harness, because the one note that would have explained it had
# already been deleted. A REC row survives into the project's results the way TIME rows do.
#
# NOT COUNTED AS A CHECK, and 65-tmux.sh's replay is where that is enforced -- same arm as TIME,
# for the same reason: "checks-replayed" must not depend on how many values a run recorded.
hx_record() { hx_emit REC "$1" "${2:-}"; printf '       %s = %s\n' "$1" "${2:-}"; }

# Section timing, silent unless HX_TIMING is set. This is the only visibility the project has
# into where its slowest suite spends its time -- the suite's own stdout is written to a temp
# file by 65-tmux.sh and thrown away, so a number printed here would never be read. The rows
# go into $HX_TSV instead, and 65-tmux.sh replays them as record() lines.
#
# $EPOCHREALTIME is a bash 5 variable and costs no subprocess. This file may use it freely: it
# runs in the container and never on a TA's Mac, which is the whole reason the directory is
# exempt from the bash 3.2 rule.
HX_SECT=''
HX_SECT_T0=''
_hx_section_end() {
  [ -n "${HX_TIMING:-}" ] || return 0
  [ -n "$HX_SECT" ] || return 0
  hx_emit TIME "section $HX_SECT" \
    "$(awk "BEGIN{printf \"%.1fs\", $EPOCHREALTIME - $HX_SECT_T0}")"
  HX_SECT=''
}
hx_section() {
  _hx_section_end
  HX_SECT="$1"; HX_SECT_T0="$EPOCHREALTIME"
  printf '\n%s== %s%s\n' "$C_B" "$1" "$C_0"
}

hx_expect_contains() { # desc haystack needle
  case "$2" in *"$3"*) hx_pass "$1" ;; *) hx_fail "$1" "expected to find: $3" ;; esac
}
hx_expect_absent() { # desc haystack needle
  case "$2" in *"$3"*) hx_fail "$1" "should NOT contain: $3" ;; *) hx_pass "$1" ;; esac
}
hx_expect_eq() { # desc actual expected
  if [ "$2" = "$3" ]; then hx_pass "$1"; else hx_fail "$1" "got '$2', want '$3'"; fi
}

hx_summary() { # label
  _hx_section_end                     # close the last section, which no hx_section follows
  printf '\n%s---- %s: %s%d passed%s, %s%d failed%s, %d skipped ----%s\n' \
    "$C_B" "${1:-results}" "$C_G" "$HX_PASS" "$C_0$C_B" \
    "$([ "$HX_FAIL" -gt 0 ] && echo "$C_R" || echo "$C_G")" "$HX_FAIL" "$C_0$C_B" "$HX_SKIP" "$C_0"
  if [ "$HX_FAIL" -gt 0 ]; then
    printf '%sFailures:%s\n' "$C_R" "$C_0"
    for f in "${HX_FAILURES[@]}"; do printf '  - %s\n' "$f"; done
    return 1
  fi
  return 0
}

# --- outer tmux control -----------------------------------------------------

hx_tmux() { "$HX_TMUX" -L "$HX_SOCK" -f "$HX_DIR/harness.tmux.conf" "$@"; }

hx_start() { # session command...
  local name="$1"; shift
  hx_tmux kill-session -t "$name" 2>/dev/null
  hx_tmux new-session -d -s "$name" -x "$HX_W" -y "$HX_H" "$@"
  hx_tmux set-option -t "$name" status off >/dev/null 2>&1
}

hx_stop() { hx_tmux kill-session -t "$1" 2>/dev/null; return 0; }

# FORK: kills the instrument, then removes the scratch root -- and the ORDER IS THE ASSERTION.
#
# While a pane is alive its fixture process is executing a binary inside the root, and both of
# the things that name it come apart the moment that binary is unlinked: `readlink -f
# /proc/PID/exe` returns nothing at all, so the process cannot be told from a real Claude Code;
# and the space is not reclaimed either, because the inode survives until the last reference
# closes. An rm before the kill would therefore leave a live fixture nobody can attribute AND a
# leak nobody can see. Killing first is what keeps both questions answerable.
#
# 65-tmux.sh asks the second one out loud rather than trusting this comment --
# tmux:no-fixture-process-outlived-the-harness -- because a comment cannot fail.
#
# BEST-EFFORT, NOT THE OWNER. kill-server returns as soon as the server is told, so a pane can
# still be on its way out; and none of this file runs at all when the run is killed outright.
# The driver cleans at both ends for that reason. What this covers is the ordinary exit, which
# is where #190 actually leaked, plus a harness run by hand in the container.
#
# GUARDED ON THE BASENAME, because HX_TMPROOT arrives from the environment and an `rm -rf` over
# an unchecked variable is not something to leave to a caller's good manners.
hx_teardown() {
  hx_tmux kill-server 2>/dev/null
  local d; d="$(hx_tmproot)"
  case "${d##*/}" in hx-run.*) rm -rf "$d" 2>/dev/null ;; esac
  return 0
}

hx_alive() { hx_tmux has-session -t "$1" 2>/dev/null; }

# Is the inner program still running, or has it exited (leaving the pane's shell)?
hx_pane_cmd() { hx_tmux display-message -p -t "$1" '#{pane_current_command}' 2>/dev/null; }

# --- input injection --------------------------------------------------------

# Send exact bytes, given as a space-separated hex string ("1b 74").
hx_hex() { # session hexbytes
  local name="$1"; shift
  # shellcheck disable=SC2086
  hx_tmux send-keys -t "$name" -H $*
}

# Send a literal string as exact bytes (handles ESC, control chars, anything).
hx_str() { # session string
  local name="$1" s="$2" hex
  hex="$(printf '%s' "$s" | od -An -tx1 | tr -s ' \n' ' ')"
  # shellcheck disable=SC2086
  hx_tmux send-keys -t "$name" -H $hex
}

hx_type() { hx_str "$1" "$2"; }
hx_enter() { hx_hex "$1" "$KEY_ENTER"; }
hx_cmd() { hx_str "$1" "$2"; hx_enter "$1"; }   # type a shell command and run it

# --- mouse injection (SGR 1006 protocol, what every modern emulator sends) ---
#
# Coordinates are 1-based, like the wire protocol: row 1 is the top line.
# A click is a PRESS and a RELEASE, and on the wire they are two separate events. Splitting
# them is not pedantry: tmux dispatches MouseDown1Pane the moment the button goes down, before
# it can know whether a drag follows, and a press with no release is precisely what issue #61
# was about. A helper that can only send whole clicks cannot express that test.
#
# The optional 4th argument is the SGR button code -- 0 is button 1, 2 is button 3 (right).
hx_press()   { hx_str "$1" "$(printf '\033[<%d;%d;%dM' "${4:-0}" "$3" "$2")"; }  # session row col [button]
hx_release() { hx_str "$1" "$(printf '\033[<%d;%d;%dm' "${4:-0}" "$3" "$2")"; }  # session row col [button]

hx_click() { # session row col [button]
  hx_press "$@"
  hx_release "$@"
}

# Drag from (row1,col1) to (row2,col2): press, one motion per column across row1 towards col2,
# one motion at the destination cell, release there. Motion with button 1 held is SGR code 32.
#
# THE EXPECTED STRINGS IN THE SCROLLBACK SELECTION TESTS WERE MEASURED AGAINST THIS EXACT
# SEQUENCE, including the one-cell end behaviour it produces -- a same-row drag from 18 to 27
# copies columns 18 to 26. That is a property of where the cursor ends up, not a defect to
# correct here, but it does mean that "tidying" the sequence silently rewrites what those tests
# assert. Re-measure them if you touch it.
#
# THE OPTIONAL 6TH ARGUMENT IS THE SGR MODIFIER BITS -- 4 is Shift, 8 Meta, 16 Control -- added
# to both the button code and the motion code. It exists for #123: macOS Terminal.app and VS Code
# have no bypass modifier, so they ENCODE Shift into the report and forward it here, and the only
# way to test what tmux does with that is to send the bytes those terminals really send. The
# default of 0 leaves every existing caller byte-identical, which matters because the scrollback
# selection expectations were measured against this exact sequence.
hx_drag() { # session row1 col1 row2 col2 [mods]
  local name="$1" r1="$2" c1="$3" r2="$4" c2="$5" mods="${6:-0}" c step
  hx_press "$name" "$r1" "$c1" "$(( 0 + mods ))"
  if [ "$c1" -le "$c2" ]; then step=1; else step=-1; fi
  for c in $(seq "$c1" "$step" "$c2"); do
    hx_str "$name" "$(printf '\033[<%d;%d;%dM' "$(( 32 + mods ))" "$c" "$r1")"
  done
  hx_str "$name" "$(printf '\033[<%d;%d;%dM' "$(( 32 + mods ))" "$c2" "$r2")"
  hx_release "$name" "$r2" "$c2" "$(( 0 + mods ))"
}

# n clicks in the same cell. THE GAP BETWEEN THEM IS REQUIRED, not padding: tmux promotes a
# press to SecondClick/DoubleClick/TripleClick off its own click timer, and pairs delivered
# with no gap at all are not reliably promoted -- the test then silently exercises n ordinary
# single clicks, which is a green run that proves nothing about double-clicking.
hx_multiclick() { # session row col n [mods]
  local name="$1" r="$2" c="$3" n="$4" mods="${5:-0}" i
  for i in $(seq "$n"); do
    hx_press "$name" "$r" "$c" "$(( 0 + mods ))"
    hx_release "$name" "$r" "$c" "$(( 0 + mods ))"
    sleep 0.06
  done
  sleep 0.4
}
hx_wheel_up() { # session row col [count]
  local n="${4:-3}"
  for _ in $(seq "$n"); do hx_str "$1" "$(printf '\033[<64;%d;%dM' "$3" "$2")"; done
}
hx_wheel_down() {
  local n="${4:-3}"
  for _ in $(seq "$n"); do hx_str "$1" "$(printf '\033[<65;%d;%dM' "$3" "$2")"; done
}

# Wheel up until something is on screen, rather than guessing a scroll depth. "40 notches" is
# really an assertion about how many lines a notch scrolls AND how much history happens to sit
# above the target -- both of which move the moment the fixture above them changes. This polls
# for the row the test actually wants.
#
# A notch is not always three lines: the FIRST wheel-up only ENTERS copy mode (that is tmux's
# own root binding), and only the ones after it scroll.
hx_scroll_to() { # session regex [max_notches]
  local name="$1" re="$2" max="${3:-60}" i=0
  while [ "$i" -lt "$max" ]; do
    hx_cap "$name" | grep -E "$re" >/dev/null && return 0
    hx_wheel_up "$name" "$((HX_H / 2))" "$((HX_W / 2))" 1
    i=$((i + 1))
    sleep 0.05
  done
  hx_cap "$name" | grep -E "$re" >/dev/null
}

# --- screen capture ---------------------------------------------------------

hx_cap() { hx_tmux capture-pane -p -t "$1" 2>/dev/null; }            # plain text
hx_cap_ansi() { hx_tmux capture-pane -p -e -t "$1" 2>/dev/null; }    # text + SGR colors

# --- waiting for something, rather than waiting a while ---------------------
#
# hx_settle pays its full duration whether the screen settled in 50 ms or not, so every one
# of them is a guess in two directions at once: too short and the suite flakes on a slower
# machine, too long and every run pays the difference. But wherever a keystroke has just been
# injected there IS a positive condition to wait for -- the window count went up, the label
# changed, the pane left copy mode -- and hx_wait already proves the shape works for the
# screen. The rest of these do the same for the structure probes.
#
# THE TIMEOUT IS NOT THE COST. It is only reached when the thing never happens, which is when
# the assertion that follows was going to fail anyway. So each ceiling at the call sites is
# set LARGER than the fixed sleep it replaces: the wait is strictly more patient than the old
# one on a slow machine and strictly faster on a fast one.
#
# And none of these replaces an assertion. Every call site still asserts afterwards against a
# freshly read probe, so a wait that times out reports exactly the failure it always did --
# just later. Nothing here can turn a red check green.
HX_POLL=0.05                          # 20 Hz. A tmux client round trip is ~5 ms.

# THE CEILING IS ELAPSED SECONDS, NOT A COUNT OF POLLS (#401). These ran timeout / HX_POLL
# iterations, each a probe and then a sleep, so a probe that costs anything stretched the ceiling
# by its own cost: a 1 s wait on a 0.2 s probe that never held gave up after 5.6 to 5.9 s, in all
# five. A deadline on $SECONDS cannot be stretched. Whole seconds are plenty for a failure bound, so
# a fractional ceiling rounds UP; and since $SECONDS can tick a moment after a wait begins, a wait
# gives up only once the clock is PAST the deadline -- a ceiling of N gives up after more than N
# seconds and at most N+1, plus one probe. The deadline is checked after the probe, so the last
# poll is always one taken after it passed. wait_until in lib/assert.sh is the same loop.
#
# 14-test-harness.sh TIMES THESE FIVE ON THE HOST, sourcing this file under the bash 3.2 there, so
# the file has to keep parsing under it; that suite says so by name if it stops.
_hx_deadline() { # timeout_seconds -> the last $SECONDS value a wait still polls at
  local t="$1"
  case "$t" in *.*) t=$(( ${t%%.*} + 1 )) ;; esac
  printf '%d' "$(( SECONDS + t ))"
}

# Wait until the screen matches an extended regex. Returns 1 on timeout.
hx_wait() { # session regex [timeout_seconds]
  local name="$1" re="$2" end
  end="$(_hx_deadline "${3:-8}")"
  while :; do
    if hx_cap "$name" | grep -E "$re" >/dev/null; then return 0; fi
    [ "$SECONDS" -le "$end" ] || return 1
    sleep "$HX_POLL"
  done
}

# ...or a FIXED string, for a needle full of regex metacharacters -- a path, a bracketed value.
# Taken as an argument, so it needs none of the quoting a string passed through hx_until_ok's eval would.
hx_wait_fixed() { # session needle [timeout_seconds]
  local name="$1" needle="$2" end
  end="$(_hx_deadline "${3:-8}")"
  while :; do
    if hx_cap "$name" | grep -F -- "$needle" >/dev/null; then return 0; fi
    [ "$SECONDS" -le "$end" ] || return 1
    sleep "$HX_POLL"
  done
}

# Wait until a probe reports an expected value. The probe is a command STRING, evaluated the
# same way hx_test_forbidden_keys evaluates its own probe argument.
hx_until() { # 'probe command' expected [timeout_seconds]
  local cmd="$1" want="$2" end
  end="$(_hx_deadline "${3:-8}")"
  while :; do
    [ "$(eval "$cmd" 2>/dev/null)" = "$want" ] && return 0
    [ "$SECONDS" -le "$end" ] || return 1
    sleep "$HX_POLL"
  done
}

# ...or until it reports anything other than what it reported before. NON-EMPTY and different,
# not merely different: a probe answers "" for the moment a window is being created or
# destroyed, and treating that as the change would return before the thing had happened.
hx_until_ne() { # 'probe command' baseline [timeout_seconds]
  local cmd="$1" base="$2" end out
  end="$(_hx_deadline "${3:-8}")"
  while :; do
    out="$(eval "$cmd" 2>/dev/null)"
    [ -n "$out" ] && [ "$out" != "$base" ] && return 0
    [ "$SECONDS" -le "$end" ] || return 1
    sleep "$HX_POLL"
  done
}

# The general case: wait until a command succeeds. For conditions that are not one probe's
# value -- "the clipboard contains COPYME", "the session is gone".
hx_until_ok() { # 'command' [timeout_seconds]
  local cmd="$1" end
  end="$(_hx_deadline "${2:-8}")"
  while :; do
    eval "$cmd" >/dev/null 2>&1 && return 0
    [ "$SECONDS" -le "$end" ] || return 1
    sleep "$HX_POLL"
  done
}

# The other half of hx_wait: something must go AWAY on its own. ONLY for things that expire by
# themselves -- the SCROLLED BACK and COPIED notices, which are `display-message -d 3000`.
# Never for "nothing happened": an absence that was never a presence is not evidence, and the
# checks that prove a forbidden key did nothing keep their fixed sleep for that reason.
hx_gone() { # session regex [timeout_seconds]
  local name="$1" re="$2" end
  end="$(_hx_deadline "${3:-8}")"
  while :; do
    hx_cap "$name" | grep -E "$re" >/dev/null || return 0
    [ "$SECONDS" -le "$end" ] || return 1
    sleep "$HX_POLL"
  done
}

hx_settle() { sleep "${1:-0.6}"; }

# --- measuring in screen columns ---------------------------------------------
#
# A captured row is a string, and an offset into it is not a column. awk's index() and length()
# count bytes under the image's mawk, where ┃ and ✓ are three bytes and one column each (#376);
# counting code points instead misses 🚫, one code point and two columns (#375); and East Asian
# Width tables call VS16 emoji such as ⚠️ narrow where this tmux draws them two columns wide.
#
# So tmux is asked. The ruler is a pane on this outer server, the same tmux that holds every
# screen captured here. hx_width writes a string into it and reads back where the cursor stopped.
# The marker is an OSC 2 title in the same byte stream, after the string, so once the title reads
# back the string has been laid out. It moves no cursor. Not tmux's own #{w:} format modifier:
# measured, that scores ⚠️ as one column while the grid draws it in two.
#
# One session per measurement, killed afterwards, so no ruler outlives the call that needed it.
# Wider than any screen this harness captures, so nothing measured can wrap. hx_width refuses
# rather than guesses if something ever does.
HX_RULER=hxruler
HX_RULER_W=1000

hx_width() { # text -> its width in screen columns
  local f mark yx='' pane="=$HX_RULER:"
  f="$(hx_scratch)" || return 1
  mark="${f##*/}"                       # unique per call, so a stale title cannot match
  printf '\033c%s\033]2;%s\033\\' "$1" "$mark" > "$f"
  hx_tmux kill-session -t "=$HX_RULER" 2>/dev/null
  hx_tmux new-session -d -s "$HX_RULER" -x "$HX_RULER_W" -y 2 "cat '$f'; exec sleep 86400" &&
    hx_until "hx_tmux display-message -p -t '$pane' '#{pane_title}'" "$mark" 5 &&
    yx="$(hx_tmux display-message -p -t "$pane" '#{cursor_y} #{cursor_x}')"
  hx_tmux kill-session -t "=$HX_RULER" 2>/dev/null
  rm -f "$f"
  case "$yx" in
    "0 "*) if [ "${yx#0 }" -lt "$HX_RULER_W" ]; then printf '%s' "${yx#0 }"; return 0; fi ;;
  esac
  # Into the results as well as onto stderr, which 65-tmux.sh discards: otherwise a broken ruler
  # reads only as the caller's own failure, "could not find [x]", blaming the screen under test.
  hx_emit REC "the column ruler did not measure" "[$1] cursor: ${yx:-unread}"
  printf 'hx_width: the ruler did not measure [%s] (cursor: %s)\n' "$1" "${yx:-unread}" >&2
  return 1
}

# Locate text on screen. Prints "row col" as 1-based wire coordinates: the first row holding the
# needle, and the column tmux drew its first character in.
hx_find() { # session needle
  local line row=0 w
  while IFS= read -r line || [ -n "$line" ]; do
    row=$((row + 1))
    case "$line" in *"$2"*) ;; *) continue ;; esac
    w="$(hx_width "${line%%"$2"*}" </dev/null)" || return 1   # stdin is the capture
    printf '%s %s\n' "$row" "$((w + 1))"
    return 0
  done < <(hx_cap "$1")
  return 1
}

# The width of every row of a box drawn with box()'s walls (files/cs193v-ui.sh), in screen
# columns from its left wall to its right wall inclusive. Space-separated, top to bottom. A row
# with no right wall reads `-`, and one the ruler would not measure reads `?`.
#
# Rows are found wherever they sit on the screen. A popup is centred, so a row starts with
# whatever is to the box's left; anchoring the match at the start of the row found nothing.
hx_box_widths() { # session
  local line l r body w out=()
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      *┏*) l='┏' r='┓' ;;
      *┗*) l='┗' r='┛' ;;
      *┃*) l='┃' r='┃' ;;
      *) continue ;;
    esac
    body="${line#*"$l"}"                # everything after the first left wall
    case "$body" in
      *"$r"*) w="$(hx_width "$l${body%"$r"*}$r" </dev/null)" || w='?' ;;   # ...to the last right wall
      *) w='-' ;;
    esac
    out+=("$w")
  done < <(hx_cap "$1")
  printf '%s\n' "${out[*]}"
}

# --- test fixtures ----------------------------------------------------------
#
# To test "tabs are labeled with the name of the running process" we need a long-lived
# process with a known name. Two traps make this harder than it looks:
#
#   * Ubuntu 26.04 ships uutils (Rust) coreutils, and `/usr/bin/sleep` is a multi-call
#     binary that dispatches on argv[0] -- so a copy of it named `claude` exits instantly
#     instead of sleeping.
#   * A shell script named `claude` is reported by /proc (and therefore by tmux's
#     automatic-rename) as `sh`/`bash`, not `claude`.
#
# So the fixture must be a real ELF binary whose filename is the name we want to see.
# A copy of the python3 interpreter fits: it is a plain executable, and `-c` makes it sit
# still for as long as we like.
# FORK: a subdirectory of the run's scratch root rather than a directory of its own, so the one
# rm in hx_teardown reaches it. See hx_tmproot for why the path is derived on every call instead
# of being stored -- the idiom FAKEBIN="$(hx_fake_binary claude)" is what makes that necessary.
# The variable this used to also export was read by nothing and contradicted that reasoning.
hx_fakebin_dir() { printf '%s/fakebin' "$(hx_tmproot)"; }

hx_fake_binary() { # name -> prints the dir to prepend to PATH
  local d; d="$(hx_fakebin_dir)"
  mkdir -p "$d"
  cp "$(readlink -f "$(command -v python3)")" "$d/$1"
  printf '%s' "$d"
}

# Return a command line that runs the fixture binary and sits still.
#
# ALWAYS ABSOLUTE, AND THIS MATTERS ENORMOUSLY. Invoking the fixture by bare name
# ("claude ...") depends on the inner shell's PATH containing the fixture directory. Inside a
# multiplexer the inner shell frequently re-derives PATH from /etc/profile or ~/.bashrc, so the
# bare name resolves to the student's REAL `claude` CLI instead. When that happened here it:
#   * launched a real Claude Code process (~490MB RSS each) -- with several test suites running
#     in parallel this exhausted system RAM and the OOM killer took out the whole run;
#   * passed the fixture's "-c 'import time; time.sleep(300)'" argument to Claude Code as a
#     PROMPT, which posted that text into the user's live session.
# Do not "simplify" this back to a bare command name.
hx_fake_run() { # name [secs]
  local d; d="$(hx_fakebin_dir)"
  if [ ! -x "$d/$1" ]; then
    printf 'echo "HARNESS ERROR: call hx_fake_binary %s before hx_fake_run %s"' "$1" "$1"
    return 1
  fi
  printf '%s/%s -c "import time; time.sleep(%s)"' "$d" "$1" "${2:-120}"
}

# Does this /proc/PID/exe name a real Claude Code install? A DENYLIST of install layouts, so it
# is only as good as its list, and a layout missing from it fails SILENTLY: the note below just
# never fires. That is #201 -- the list named only the native installer's layouts while this
# image installed with `npm install -g`. Since #611 the image ships the native layout; the npm one
# stays, for a student whose own install shadows it. suite.sh resolves the image's own claude and
# asks this, so the next repackaging is a red there rather than a note that quietly stops firing.
hx_real_claude_exe() { # exe-path -> 0 if it is a real install
  case "$1" in
    "$(hx_fakebin_dir)"/*) return 1 ;;      # our fixture, fine
    */node_modules/@anthropic-ai/claude-code/*) return 0 ;;
    */claude/versions/*|*/.local/share/claude/*) return 0 ;;
  esac
  return 1
}

# Belt and braces: assert a test never started the real Claude Code CLI. Call after any test
# that runs a "claude" fixture.
hx_assert_no_real_claude() { # desc
  local p exe bad=0
  for p in $(pgrep -x claude 2>/dev/null); do
    # `readlink -f` FIRST, plain `readlink` as the fallback, and the fallback is the whole
    # point: -f resolves through the link and so returns NOTHING once the fixture binary has
    # been unlinked, which maps "our fixture" and "unreadable" onto the same empty string.
    # Plain readlink still answers "<root>/fakebin/claude (deleted)", which
    # hx_real_claude_exe's fixture arm matches. See hx_teardown.
    exe="$(readlink -f "/proc/$p/exe" 2>/dev/null || readlink "/proc/$p/exe" 2>/dev/null)"
    hx_real_claude_exe "$exe" && bad=1
  done
  if [ "$bad" -eq 1 ]; then
    hx_note "NOTE: a real Claude Code process is running. If this test started it, the fixture"
    hx_note "      is resolving 'claude' from PATH instead of the fixture dir -- see hx_fake_run."
  fi
  return 0
}

# CRITICAL: putting the fixture dir on PATH in the multiplexer's environment is NOT enough.
# The pane's shell reads ~/.bashrc, which on a normal machine PREPENDS ~/.local/bin -- where a
# real `claude` lives. The fixture then loses the lookup and the test silently launches the
# REAL Claude Code instead, which looks like a pass (the tab really is named "claude") while
# testing nothing, burning API calls, and leaving a window that will not close.
#
# Always claim the name from inside the pane and assert you got the fixture.
hx_use_fixture() { # session fixture_dir name
  local name_sess="$1" dir="$2" name="$3" out
  # Both commands are sent without waiting between them: send-keys writes to the pty and the
  # line discipline queues the second line until the shell asks for it, so the ordering is the
  # kernel's problem rather than ours. What has to be waited for is the OUTPUT of the second
  # one, which is the thing the capture below reads.
  hx_cmd "$name_sess" "export PATH=$dir:\$PATH; hash -r"
  hx_cmd "$name_sess" "command -v $name"
  hx_until_ok "hx_cap $name_sess | grep -F '$dir/$name'" 6 || true
  out="$(hx_cap "$name_sess")"
  case "$out" in
    *"$dir/$name"*) hx_pass "fixture '$name' resolves to the test copy, not a real install" ;;
    *) hx_fail "fixture '$name' resolves to the test copy, not a real install" \
               "'command -v $name' did not report $dir/$name -- a real $name may shadow it" ;;
  esac
}

# --- legibility -------------------------------------------------------------

hx_check_colors() { # session label [extra screencheck args...]
  local name="$1" label="$2"; shift 2
  local out rc
  out="$(hx_cap_ansi "$name" | python3 "$HX_DIR/screencheck.py" --label "$label" "$@" 2>&1)"
  rc=$?
  printf '%s\n' "$out"
  if [ "$rc" -eq 0 ]; then hx_pass "legible: $label"; else hx_fail "legible: $label"; fi
}

# --- what a key binding can run (#377) --------------------------------------
#
# The commands no binding may reach, each by the full name list-keys prints. suite.sh's danger loop
# walks this list, selftest.sh's fixtures check the audit against it, and selftest.sh checks tmux
# has every one.
HX_DANGER='split-window detach-client command-prompt choose-tree kill-window
kill-pane kill-session kill-server display-menu display-popup rename-window rename-session
resize-pane swap-pane next-layout break-pane join-pane switch-client suspend-client source-file
run-shell new-session'

# list-keys for one table of a config, sourced into a scratch server of its own. The server still
# holds tmux's built-in bindings, which is why only TABLE is listed.
hx_keys_of() { # config table
  "$HX_TMUX" -L "hxkeys-$$-$RANDOM" -f /dev/null start-server \; source-file "$1" \; \
    list-keys -T "$2" \; kill-server 2>&1
}

# list-keys on stdin -> "TABLE KEY<TAB>COMMAND<TAB>DEPTH" for every command a binding can reach,
# from inside if-shell arms, run-shell -C, confirm-before and any braced block too, by its full
# name. COMMAND is `?` for anything that could not be read, with the reason in the third field.
# keyreach.py says how.
hx_reach() { python3 "$HX_DIR/keyreach.py" "$HX_TMUX"; }

# hx_reach's output on stdin -> the lines of it that name a command in HX_DANGER, or that could
# not be read.
hx_danger_hits() {
  awk -F'\t' -v deny="${HX_DANGER//$'\n'/ }" '
    BEGIN { n = split(deny, d, " "); for (i = 1; i <= n; i++) bad[d[i]] = 1 }
    $2 in bad || $2 == "?"'
}

# --- R1: prove no other keybinding does anything ----------------------------
#
# Takes a "structure probe" -- a command that prints a stable fingerprint of the session's
# structure (tab count, pane count, active tab, mode). We snapshot it, mash every key in
# the forbidden battery, and require the fingerprint to be identical afterwards. This
# catches a key that splits a pane, opens a menu, enters copy mode, detaches, or renames.
hx_test_forbidden_keys() { # session probe_command_string [screen_denylist_regex]
  local name="$1" probe="$2" deny="${3:-}"
  local before after screen_before screen_after k label hex bad=0
  before="$(eval "$probe")"
  screen_before="$(hx_cap "$name")"
  for k in "${FORBIDDEN_KEYS[@]}"; do
    label="${k%%:*}"
    hex="${k#*:}"
    hx_hex "$name" "$hex"
    sleep 0.12
    after="$(eval "$probe")"
    if [ "$after" != "$before" ]; then
      hx_fail "forbidden key changed session structure: $label" "before[$before] after[$after]"
      bad=1
      before="$after"   # re-baseline so one bad key doesn't cascade
    fi
    if [ -n "$deny" ]; then
      screen_after="$(hx_cap "$name")"
      if grep -qE "$deny" <<< "$screen_after"; then
        hx_fail "forbidden key revealed UI matching /$deny/: $label"
        bad=1
      fi
    fi
  done
  # Clear whatever junk landed on the command line so later tests start clean.
  hx_hex "$name" "15" 2>/dev/null || true   # Ctrl+U
  hx_settle 0.3
  [ "$bad" -eq 0 ] && hx_pass "no forbidden key (${#FORBIDDEN_KEYS[@]} tested) changed session structure"
  return 0
}

# --- host-terminal key encoding matrix -------------------------------------
#
# Runs one action under each encoding a real emulator might send, and reports which work.
# The output is the compatibility matrix for "will ALT+arrows work in Terminal.app".
hx_test_key_encodings() { # session action_label probe verify_fn "enc_label:hex" ...
  local name="$1" action="$2" probe="$3" verify="$4"; shift 4
  local spec label hex before after
  for spec in "$@"; do
    label="${spec%%:*}"; hex="${spec#*:}"
    before="$(eval "$probe")"
    hx_hex "$name" "$hex"
    hx_settle 0.5
    after="$(eval "$probe")"
    if "$verify" "$before" "$after"; then
      hx_pass "$action works with encoding: $label"
    else
      hx_fail "$action does NOT work with encoding: $label" "probe stayed [$before]"
    fi
  done
}
