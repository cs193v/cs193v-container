#!/usr/bin/env bash
# TIER: shim
#
# The launcher's state machine and every refusal path, driven against a fake podman.
#
# This covers VERIFICATION.md §1.4, §1.5, §1.7, §2.1, §2.2, §2.5, §2.6, §2.7 and the
# §A.10 launcher checks, with no container created and nothing installed. That matters for
# two reasons: these are the paths that decide whether a student gets a comprehensible
# error or a raw podman one, and they are unreachable from a working machine — you cannot
# test "podman is too old" on a machine with a current podman.
#
# §A.10's own version of the verb loop hangs, because `cs193v` with no verb ends in
# `exec podman exec -it` and it left stdin on the terminal. Everything here closes stdin.

set -u
. "$(dirname -- "$0")/lib/assert.sh"
. "$(dirname -- "$0")/lib/podman-shim.sh"

# NO require_cmd script: nothing here uses script(1) any more. lib/ptyrun.py replaced it because
# BSD script cannot deliver keystrokes and macOS has no GNU one to install -- so demanding it would
# refuse a machine over a tool the suite does not touch. ptyrun needs python3, which the preflight
# in run-tests.sh checks for every tier.
# THE SUPERVISOR IS REAPED BEFORE THE DIRECTORIES GO, and shim_cleanup cannot do it: it
# rm -rf's, it kills nothing, and the supervisor section below backgrounds a real
# `cs193v --dev-supervise` whose fake watcher would otherwise outlive this run. By recorded
# pid only -- a `pkill -f` here would be machine-wide, which lib/portable.sh has a scar about.
# WAITED FOR as well as killed, or bash prints a `Terminated: 15` job notice into the run log
# for each one (#430). The 2>/dev/null is on wait because bash 3.2 prints the notice from
# inside it; it also hides "not a child" for a supervisor that was already reaped.
SUP_PIDS=''
sup_reap() {
    local p
    for p in $SUP_PIDS; do kill "$p" 2>/dev/null || true; wait "$p" 2>/dev/null || true; done
    SUP_PIDS=''
    # ...and the fake watchers with them. A stalling one is asleep, not writing, so killing
    # the supervisor gives it no EPIPE to notice; removing the file that armed it does.
    rm -f "$SHIM_HOST_TMPDIR"/cs193v-shim."$$".*/watch_out 2>/dev/null || true
    # ...and the fake ssh masters, which end when their sentinel does (lib/ssh-master-fake.py).
    rm -f "$SHIM_HOST_TMPDIR"/cs193v-shim."$$".*/ssh_alive 2>/dev/null || true
}
trap 'sup_reap; shim_cleanup' EXIT
# ...and at START as well, because that trap cannot run if the suite is KILLED, which is
# ordinary here. See sweep_stale_tmpdirs in lib/assert.sh for the rest of the reasoning.
record "shim:leftover-dirs-from-an-earlier-run" "$(shim_sweep_stale)"

COPY="$(repo_copy)"
LAUNCHER_DIR="$COPY"

# ─── dispatch and usage ────────────────────────────────────────────────────────
shim_new
for v in --help -h help; do
    assert_eq "dispatch:$v-exits-0" "0" "$(launcher_rc "$v")"
done
out="$(launcher --help)"
# ONE ASSERTION, AND IT NAMES NO WORDING. Five stood here: usage:mentions-doctor,
# :mentions-rebuild, :mentions-stop, :says-closing-the-window-stops-things and
# :points-at-tabs-not-windows -- a phrase each out of help.usage. #41 put the window advice at
# the top of it and #219's rewording took both of those paragraphs out again, so two of the five
# had nothing left to point at and the other three were pinning the shape of a help screen
# nobody may now reword. WHAT THE HELP SAYS IS A QUESTION FOR THE CATALOGUE; what a suite can
# hold is that --help prints THAT message, entire, and that every verb still dispatches -- which
# is what dispatch:$v-exits-0 above and the verb cases below already assert directly.
assert_says_key "usage:prints-the-whole-help" help.usage "$out"

assert_eq "dispatch:unknown-verb-exits-2" "2" "$(launcher_rc bogusverb)"
assert_says_key "dispatch:unknown-verb-prints-usage" help.usage "$(launcher bogusverb)"
# A typo must not create anything.
assert_eq "dispatch:unknown-verb-creates-nothing" "0" "$(shim_count '^run ')"

# ─── --dev-print-command  (§1.7) ───────────────────────────────────────────────
# This is the first thing to ask a student for in a support thread, so it has to be
# trustworthy: every flag in the args files must appear, unmangled.
shim_new
assert_eq "print:exits-0" "0" "$(launcher_rc --dev-print-command)"
line="$(launcher --dev-print-command)"
# "$NAME", not the literal: under CS193V_INSTANCE the name is cs193v-<instance>, and
# "--name cs193v" is a SUBSTRING of that, so a literal here would keep passing while
# asserting nothing about the thing it names.
assert_contains "print:has-name"       "--name $NAME"  "$line"
assert_contains "print:has-detach"     "--detach"      "$line"
assert_contains "print:has-confighash" "cs193v.confighash=" "$line"
assert_contains "print:has-dir-label"  "cs193v.dir=$COPY"   "$line"
# CSV-QUOTED, the whole src= field, because podman reads the --mount word as one CSV record and
# a course folder may hold a comma or a quote (#531).
assert_contains "print:mounts-sibling-projects" "\"src=$COPY/projects\",dst=/home/student/projects,rw" "$line"
# AND THE SAME DIRECTORY IS PUBLISHED INSIDE (#257), so the agents can tell a student where their
# files are rather than handing back a container path. THE SAME $COPY AS THE MOUNT ABOVE is the
# assertion: these two are written by one `podman run` precisely so they cannot disagree, and a
# test that accepted any non-empty value would not notice them coming apart.
#
# RENDERED BY THE LAUNCHER'S OWN gui_projects_path, FROM $COPY (#291). This is the shim tier, so
# the platform is whatever the host is, and inside WSL what is published is the UNC form -- a
# literal $COPY/projects spelled one platform's answer and could never match there. Sharing the
# renderer is not the test agreeing with itself: 21-host-paths.sh owns every arm of it, and what
# this checks is the INPUT, that the launcher renders the directory it actually mounted for the
# platform it is actually on. In a subshell, so box(), die() and msg() stay out of this suite.
#
# GUARDED FIRST: an empty expectation would make the needle `CS193V_HOST_PROJECTS=`, which every
# run line contains whatever it publishes.
hp_want="$(. "$COPY/.private/files/cs193v-ui.sh"; gui_projects_path "$(platform)" "$COPY/projects" "${WSL_DISTRO_NAME:-}")"
assert_ne "print:the-host-projects-expectation-rendered-something" "" "$hp_want"
assert_contains "print:publishes-the-host-projects-dir" "CS193V_HOST_PROJECTS=$hp_want" "$line"
# AND THE DISTRO IS THE ONE IT RUNS IN, asked with a name no install uses, so a launcher that
# spelled out CS193V rather than reading $WSL_DISTRO_NAME goes red on the CS193V distro as well.
# Only a WSL host can tell the two apart; everywhere else the render ignores the distro, so the
# expectation IS hp_want and a PASS would repeat the check above while claiming this one (#503).
hp_plat="$(. "$COPY/.private/files/cs193v-ui.sh"; platform)"
if [ "$hp_plat" = wsl ]; then
    hp_probe="$(. "$COPY/.private/files/cs193v-ui.sh"; gui_projects_path "$hp_plat" "$COPY/projects" Probe-Distro)"
    assert_contains "print:publishes-the-distro-it-runs-in" "CS193V_HOST_PROJECTS=$hp_probe" \
                    "$(export WSL_DISTRO_NAME=Probe-Distro; launcher --dev-print-command)"
else
    skip "print:publishes-the-distro-it-runs-in" "needs WSL: the render ignores the distro everywhere else"
fi
assert_contains "print:publishes-the-host-os" "CS193V_HOST_OS=" "$line"

# ─── --dev-print-image  (#312) ────────────────────────────────────────────────
# WHY THE LAUNCHER OWNS THIS ANSWER. course-install.sh's smoke_test has to know whether the
# build produced an image, and it used to ask by spelling `localhost/cs193v:local` out --
# a second copy of a name the launcher already computes, and one that is wrong the moment
# CS193V_INSTANCE is set. Measured on a fresh Ubuntu VM: the install succeeded end to end,
# built localhost/cs193v:local-tryout, and then refused with "the course container was not
# built" because the constant named a tag nothing had created.
#
# NO PREFLIGHT AND NO ARGS FILES: this prints a variable. It is the cheapest verb here, and
# it must stay answerable on a machine whose podman is broken -- which is exactly the machine
# smoke_test is asking about.
assert_eq "printimg:exits-0" "0" "$(launcher_rc --dev-print-image)"
img="$(launcher --dev-print-image)"
assert_match "printimg:looks-like-the-course-image" '^localhost/cs193v:local' "$img"
# THE CROSS-CHECK, and it is the whole reason a verb beats a constant: --dev-print-command ends
# with the image the launcher will actually run, so the two answers must be the same string.
# Derived from the run line rather than rebuilt from CS193V_INSTANCE here, because a test that
# re-implements the suffix rule agrees with itself rather than with the launcher.
assert_eq "printimg:agrees-with-the-run-command" "${line##* }" "$img"

# One-directional on purpose: the launcher legitimately ADDS --name, --detach, --label and
# --mount, so a plain diff would fail spuriously. What must be empty is the set of flags
# present in the args files but missing from the run line.
missing="$(LC_ALL=C comm -13 \
    <(printf '%s\n' "$line" | do_tr ' ' '\n' | grep -E '^--?[a-z]' | LC_ALL=C sort -u) \
    <(sed 's/#.*//' "$COPY/.config/container.args" 2>/dev/null \
        | do_tr ' ' '\n' | grep -E '^--?[a-z]' | LC_ALL=C sort -u) | do_tr '\n' ' ')"
assert_eq "print:contains-every-args-file-flag" "" "$(printf '%s' "$missing" | sed 's/ *$//')"

# AN EDIT TO THE ARGS FILE HAS TO DO BOTH THINGS: reach the run line, and move the hash. The
# second is the one that is easy to lose, and losing it is silent -- `podman start` reuses a
# container's STORED config, so a flag added to container.args would never reach anyone who
# already has a container until something told them to recreate it.
#
# Mutating the COPY, which is what repo_copy exists for; put back afterwards so everything
# below still sees a fresh checkout's flags.
cp "$COPY/.config/container.args" "$COPY/.config/container.args.orig"
h_before="$(current_hash)"
printf -- '--hostname=drift-probe\n' >> "$COPY/.config/container.args"
line="$(launcher --dev-print-command)"
assert_contains "print:an-args-file-edit-reaches-the-run-line" "--hostname=drift-probe" "$line"
assert_ne "print:an-args-file-edit-changes-confighash" "$h_before" "$(current_hash)"
mv "$COPY/.config/container.args.orig" "$COPY/.config/container.args"

# A comment on the same line as a flag must not leak into the run line.
assert_not_contains "print:strips-trailing-comments" "#" "$(launcher --dev-print-command)"

# The launcher resolves its own location, so it mounts its own sibling projects/ no matter
# where it is invoked from — and through a symlink, which is how a student who adds it to
# their PATH will reach it.
( cd / && PATH="$SHIM:$PATH" "$COPY/cs193v" --dev-print-command 2>&1 ) > "$SHIM/fromroot"
assert_contains "print:works-from-any-cwd" "src=$COPY/projects" "$(cat "$SHIM/fromroot")"
ln -sf "$COPY/cs193v" "$SHIM/cs193v-link"
assert_contains "print:resolves-through-symlink" "src=$COPY/projects" \
    "$(PATH="$SHIM:$PATH" "$SHIM/cs193v-link" --dev-print-command 2>&1)"

# ─── --dev-args agrees with the run line  (issue #57) ──────────────────────────
# 16-args-parse.sh asserts everything about the args parse through `--dev-args`, so that verb
# has to be the SAME parse that reaches podman. Nothing else ties the two together: --dev-args
# prints ARGS and --dev-print-command prints RUN_ARGS, and load_args feeding both is an
# implementation detail a future edit could break while leaving the unit tier green — which
# would leave a whole suite asserting things about a verb nobody runs.
#
# The comparison is one-directional, like print:contains-every-args-file-flag above and for the
# same reason: build_run_args legitimately ADDS --name, --detach, the labels and the mounts, so
# every word of --dev-args must appear in the run line but not the reverse.
#
# JOINED WITH SPACES AND MATCHED AS ONE STRING, not word by word: that is what makes this
# sensitive to ORDER, which is the half a set comparison would throw away -- and order is what
# decides which of two conflicting flags podman honours.
dev_args_joined="$(launcher --dev-args | do_tr '\n' ' ' | sed 's/ *$//')"
assert_ne       "dev-args:prints-something"            ""                  "$dev_args_joined"
assert_contains "dev-args:every-word-reaches-run-line" "$dev_args_joined" \
                "$(launcher --dev-print-command)"
# One word per line is the contract 16-args-parse.sh relies on to see a word boundary at all.
# THROUGH run_checker (#586): a launcher that failed printed no lines, and none has a space in it.
dev_args="$(run_checker launcher --dev-args)"
assert_eq "dev-args:one-word-per-line" "0" \
    "$(died_in "$dev_args"; printf '%s\n' "$dev_args" | grep -c '[[:space:]]')"
# ─── refuses to run as root  (§1.5) ────────────────────────────────────────────
shim_new
shim_fake_id 0 root
out="$(launcher)"
assert_contains "root:refused"              "STOP"          "$out"
assert_says_key "root:message-mentions-sudo" err.running-as-root         "$out"
assert_eq       "root:exits-1"              "1"             "$(launcher_rc)"
assert_eq       "root:creates-nothing"      "0"             "$(shim_count '^run ')"
# It must refuse before even asking podman anything.
assert_eq       "root:asks-podman-nothing"  "0"             "$(shim_count '.')"

# ─── version floor  (§1.4) ─────────────────────────────────────────────────────
# version_lt compares numerically, field by field. A lexical compare would call 10.0.0
# older than the floor and refuse every future podman.
#
# THE PLATFORM IS FAKED, NOT INHERITED, and that is the fix for a hole this group had. min_podman
# (cs193v:874) picks 4.9.0 or 5.7.0 from `platform()`, which is nothing but `uname -s` — so this
# group used to test whichever floor the HOST happened to have, while its comments claimed to test
# the Linux one. On a Mac that silently became the 5.7.0 floor and four assertions went red
# (4.9.0/4.9.3/5.4.2-accepted, and the "needed" needle) against a launcher behaving correctly.
#
# `uname` IS A COMMAND, so $PATH reaches it -- unlike install-cs193v.sh, whose Linux arm reads
# /proc/version, /etc/os-release and /proc/meminfo and therefore cannot be faked this way. That
# asymmetry is why the installer's Linux-only cases need a container and these do not.
#
# The refusal TEXT is platform-independent (messages.txt err.podman-too-old names WSL, other Linux
# and macOS in one block), so only the floor moves -- which is why refusal-names-the-fix passed on
# a Mac while refusal-shows-needed did not.
#
# THE NUMBERS HERE ARE MIN_PODMAN_LINUX's NEIGHBOURS, not arbitrary. Every version below is one a
# real distro actually ships, which is what makes an off-by-one here mean something:
#
#   refused   4.8.3  Alpine 3.19        4.3.1  Debian 12 bookworm   3.4.4  Ubuntu 22.04 LTS
#   accepted  4.9.0  the floor itself   4.9.3  Ubuntu 24.04 LTS     5.4.2  Debian 13 trixie
#
# 4.9.3 IS THE ONE THAT MATTERS MOST. It is what Ubuntu 24.04 LTS ships, and Linux Mint 22.x and
# Pop!_OS 24.04 are built on it — so an off-by-one that refused it would refuse the three most
# common desktop Linuxes at once. It is accepted on measurement, not on faith:
# 26-installer-sandbox.sh builds the entire course image on a real 4.9.3.
for v in 4.8.3 4.3.1 3.4.4 0.1.0; do
    shim_new; shim_fake_uname Linux x86_64; shim_set version "podman version $v"
    assert_eq "version:$v-refused" "1" "$(launcher_rc)"
    assert_eq "version:$v-creates-nothing" "0" "$(shim_count '^run ')"
done
shim_new; shim_fake_uname Linux x86_64; shim_set version "podman version 4.3.1"
out="$(launcher)"
assert_contains "version:refusal-shows-found"  "4.3.1" "$out"
# OUT OF cs193v-ui.sh, not spelled out here. "4.9.0" is MIN_PODMAN_LINUX, and a test that keeps
# its own copy of a floor asserts that the floor has not moved rather than that the refusal
# reports it -- so raising the floor would redden this for the wrong reason. The sed is
# 25-installer.sh:137's idiom, reading the same constant for the same reason.
assert_contains "version:refusal-shows-needed" \
                "$(sed -n 's/^MIN_PODMAN_LINUX="\([^"]*\)".*/\1/p' "$PRIVATE/files/cs193v-ui.sh")" \
                "$out"
# THE REMEDY SITS PAST THE LAST PLACEHOLDER. err.podman-too-old opens with "you have: {{FOUND}} /
# we need: {{NEED}}", so msg_text stops before it and everything the message offers is in the
# tail.
#
# RENAMED FROM version:refusal-names-the-fix, which is what the message used to do: it named an
# upgrade command per platform, and the assertion quoted "apt install" -- green on a
# Debian-family host and silent about the other two arms. The wording now points at course staff
# instead, so the name claims what is actually checked: that the paragraph after the two version
# numbers arrives, whatever it recommends.
assert_says_key_tail "version:refusal-says-what-to-do-next" err.podman-too-old "$out"

# 4.9.0 is exactly MIN_PODMAN_LINUX, so "equal" must mean "acceptable" — an off-by-one here
# refuses a machine sitting precisely on the floor. 10.0.0 guards against a lexical compare, which
# would call it older than 4.9.0.
# ACCEPTANCE IS MEASURED AT `podman info`, NOT AT `podman run`, and the difference is the whole
# reason this group can fake its platform. `pm info` (cs193v:1122) is the FIRST call the launcher
# makes after the version gate, so its presence in the shim log says exactly one thing: the
# version was accepted. Waiting for `podman run` instead drags in every later gate -- and the
# very next one, cs193v:1130, reads /etc/subuid, a FILE. No $PATH shim can put that on a Mac, so
# an end-to-end check simply cannot run the Linux arm here. Measured: faking Linux and asserting
# on `^run ` failed all six, including the three that used to pass, with the launcher dying on
# err.no-subuid long after it had accepted the version.
#
# A COUNT THAT IS NOT A NUMBER IS NEITHER VERDICT (#586). This was `[ "$(shim_count ...)" -gt 0 ]`,
# and `[`, erroring on shim_count's marker, took the else arm -- so the three macOS refusals below
# passed on an argv.log nobody read. The marker is handed on instead, for assert_eq to name.
floor_verdict() {                     # floor_verdict SYSNAME MACHINE VERSION -> accepted|refused
    local n
    shim_new; shim_fake_uname "$1" "$2"; shim_set version "podman version $3"
    launcher >/dev/null 2>&1
    n="$(shim_count '^info')"
    case "$n" in
        0) printf refused ;;
        [1-9]*) printf accepted ;;
        *) printf '%s\n' "$n" ;;
    esac
}
for v in 4.9.0 4.9.3 5.4.2 5.7.0 6.0.2 10.0.0; do
    assert_eq "version:$v-accepted" "accepted" "$(floor_verdict Linux x86_64 "$v")"
done

# THE OTHER ARM OF min_podman, which nothing tested before: on macOS the floor is 5.7.0, so three
# versions a Linux machine is happily accepted on must be REFUSED here. Until the platform was
# faked, the `macos)` branch at cs193v:876 was reachable only by running the suite on a Mac --
# which is the accident that made this group red rather than anything anyone designed.
for v in 4.9.0 5.4.2 5.6.9; do
    assert_eq "version:macos-$v-refused" "refused" "$(floor_verdict Darwin arm64 "$v")"
done
for v in 5.7.0 6.0.2 10.0.0; do
    assert_eq "version:macos-$v-accepted" "accepted" "$(floor_verdict Darwin arm64 "$v")"
done

# ...and one END-TO-END launch on whatever platform the suite is actually running on, so that
# "accepted" is still tied to a real `podman run` somewhere. 10.0.0 clears both floors, so this
# case is valid on a Mac and on Linux alike.
shim_new; shim_set version "podman version 10.0.0"
launcher >/dev/null 2>&1
assert_eq "version:an-accepted-version-reaches-podman-run" "1" "$(shim_count '^run ')"

# ─── podman not responding  (§6.1) ─────────────────────────────────────────────
# After a Mac wakes from sleep, `podman info` hangs rather than failing
# (containers/podman#21675). Every probe is timeout-wrapped so the launcher says something
# instead of looking frozen. The point of this test is the elapsed time.
# ONE hanging launch, not two. The elapsed time IS the assertion here, so the wait itself is
# not negotiable — but it used to be paid twice, once for the clock and once again for the
# message, and a single run yields the elapsed time, the exit status and the output together.
# All three assertions below are unchanged; what is gone is the second eleven-second wait.
shim_new; shim_touch hang
T0="$(date +%s)"
out="$(launcher)"; rc=$?
T1="$(date +%s)"
ELAPSED=$((T1 - T0))
assert_eq "hang:exits-nonzero" "1" "$rc"
if [ "$ELAPSED" -lt 40 ]; then
    pass "hang:returns-in-seconds-not-minutes"
else
    fail "hang:returns-in-seconds-not-minutes" "took ${ELAPSED}s"
fi
record "hang:elapsed-seconds" "$ELAPSED"
assert_says_key "hang:message-says-not-responding" err.podman-hangs "$out"

# ─── rootless and reachability ─────────────────────────────────────────────────
# --userns=keep-id is a HARD ERROR on a rootful connection, not a no-op, so this must be
# caught with an explanation rather than surfaced as a raw podman error.
shim_new; shim_set rootless false
out="$(launcher)"
assert_says_key "rootful:refused"          err.rootful "$out"
assert_eq       "rootful:creates-nothing"  "0"       "$(shim_count '^run ')"

shim_new; shim_set info_rc 1
out="$(launcher)"
assert_says_key "unreachable:refused"         err.podman-unreachable "$out"
assert_eq       "unreachable:creates-nothing" "0"               "$(shim_count '^run ')"

# ─── image resolution ──────────────────────────────────────────────────────────
# No pin and nothing built: the only actionable answer is "build it", and it has to name
# the command. There is no registry to fall back to.
shim_new; shim_set image_exists no
out="$(launcher)"
# image:nothing-built-says-how WAS HERE, quoting "--rebuild" out of the same message. One key,
# one assertion: err.no-image interpolates nothing, so its body is a literal needle that
# contains the command as well as the diagnosis.
assert_says_key "image:nothing-built-refuses"      err.no-image "$out"
assert_eq   "image:refusal-creates-nothing" "0" "$(shim_count '^run ')"

# A locally built image is the NORMAL case now, not a staff-only escape hatch, so the
# launch must be silent about it. The old warn.dev-mode told any student who saw it to
# contact staff; left in place it would fire for every student on every launch, which is
# the fastest way to teach a class to ignore the launcher's warnings.
shim_new
out="$(launcher 2>&1)"
assert_says_not "image:local-image-does-not-warn"   "locally built" "$out"
# image:local-image-no-staff-scare WAS HERE, searching this output for "tell course staff". The
# phrase is in no launcher message and in no launcher code path -- the warning it guarded against
# was deleted with the registry, so the assertion could not fail whatever the launcher did. The
# line above still can: "locally built" is really in cs193v, in the warning this pair was written
# to hold down, so one of the two was load-bearing and the other was scenery.
assert_eq       "image:local-image-launches" "1" "$(shim_count '^run ')"

# ─── the launch says something before it does anything  (issue #57) ────────────
# A bare ./cs193v is SILENT on every path where it succeeds, and it is not quick: preflight's
# single `podman info` measures 536-1222 ms by itself (ERRORS.md D11) and the probes behind it
# take the rest of a second. A student typed a command and watched nothing happen for long
# enough to wonder whether they had typed it wrong.
#
# WHAT IS ASSERTED IS THE ORDER, not the presence of a sentence. A message printed after the
# probes would pass a `contains` check and fix nothing at all, so every case here pins the line
# to the FRONT of the output -- ahead of the first podman call, and ahead of the first way the
# launch can refuse.
#
# Piped throughout, deliberately: the announcement is a plain `info`, with no terminal branch
# and nothing animated, so a pty would test the harness rather than the launcher. That is the
# whole of what dropping the progress indicator bought.
shim_new
out="$(launcher)"
assert_says_key "entering:announced" status.entering "$out"
assert_eq "entering:is-the-first-line" "$(msg_text status.entering)" \
          "$(printf '%s\n' "$out" | head -1)"
# Once, not once per path through ensure_container -- a second call site added later would
# otherwise be invisible, since every other assertion here is satisfied by the first.
assert_eq "entering:said-once" "1" \
          "$(printf '%s\n' "$out" | grep -cF "$(msg_text status.entering)" || true)"

# Before the earliest refusal there is, which is the case the order matters most in: the box
# explains a launch the student can already see was attempted.
shim_new; shim_set version "podman version 5.6.0"
out="$(launcher)"
p_say="$(printf '%s\n' "$out" | grep -nF "$(msg_text status.entering)" | head -1 | cut -d: -f1)"
p_box="$(printf '%s\n' "$out" | grep -n 'STOP' | head -1 | cut -d: -f1)"
if [ -n "$p_say" ] && [ -n "$p_box" ] && [ "$p_say" -lt "$p_box" ]; then
    pass "entering:precedes-a-refusal"
else
    fail "entering:precedes-a-refusal" "sentence at line ${p_say:-none}, STOP box at ${p_box:-none}"
fi

# "Starting the course container..." is gone. It named an implementation detail at the one
# moment a student is already waiting, and the launch has announced itself in better words by
# the time this path is reached. The behaviour it used to describe must be untouched, which is
# the second assertion: the container is still STARTED rather than recreated.
shim_new
launcher >/dev/null 2>&1                       # create, so the config hash matches
shim_set state exited
shim_clear_log
out="$(launcher)"
assert_says_not "starting:message-is-gone"  "Starting the course container" "$out"
assert_eq       "starting:still-starts-it"  "1" "$(shim_count '^start ')"
assert_says_key "starting:still-announced"  status.entering "$out"

# No verb inherits it. Each of these prints its own first line already, and a second one saying
# a shell is being entered would be a lie in every case -- none of them opens one.
for v in doctor --rebuild --stop --dev-print-command; do
    shim_new
    assert_says_not_key "entering:verb-$v-says-nothing" status.entering "$(launcher $v)"
done

# ─── the state machine  (§2.1, §2.2) ───────────────────────────────────────────
shim_new
assert_eq "state:absent-creates-one" "1" "$(launcher_rc >/dev/null; shim_count '^run ')"

# §A.10 idempotency: twenty launches, still exactly one container. The fake flips to
# running and remembers the hash it was given, so the second launch takes the same path a
# real second launch would.
shim_new
i=0
while [ "$i" -lt 20 ]; do launcher >/dev/null 2>&1; i=$((i + 1)); done
assert_eq "state:20-launches-create-one-container" "1" "$(shim_count '^run ')"
assert_eq "state:20-launches-remove-nothing"       "0" "$(shim_count '^rm ')"

# Every launch after the first must open a shell rather than recreate. Driven through a pty,
# because open_shell now refuses without a terminal — so a piped launch never gets this far,
# which is exactly the behaviour the refusal is for.
shim_new
i=0
while [ "$i" -lt 3 ]; do launcher_pty >/dev/null 2>&1; i=$((i + 1)); done
assert_eq "state:pty-launches-create-one-container" "1" "$(shim_count '^run ')"
if [ "$(shim_count '^exec -it')" -ge 3 ]; then pass "state:every-pty-launch-opens-a-shell"
else fail "state:every-pty-launch-opens-a-shell" "only $(shim_count '^exec -it') exec sessions"; fi

# A stopped container is started, never recreated — recreating would silently discard
# anything the student installed inside it.
shim_new
launcher >/dev/null 2>&1                       # create, so the hash matches
shim_set state exited
shim_clear_log
launcher >/dev/null 2>&1
assert_eq "state:exited-is-started" "1" "$(shim_count '^start ')"
assert_eq "state:exited-is-not-recreated" "0" "$(shim_count '^run ')"

# ─── closing the terminal stops the container  (#41) ───────────────────────────
# The invariant every assertion in this group serves: A RUNNING CONTAINER IMPLIES AN OPEN
# TERMINAL. The shim is the cheap place to hold the state machine to that, because none of it
# needs a real container -- only that the launcher issues the right podman calls in the right
# order and refuses at the right times.
shim_state() { cat "$SHIM/state" 2>/dev/null; }

# A launch that finishes leaves nothing running. Driven through a pty, because a piped launch
# refuses at the tty check -- which stops the container too, but for a different reason, and
# asserting on that would prove the wrong thing.
shim_new
launcher_pty >/dev/null 2>&1
assert_eq "lifecycle:a-finished-session-leaves-nothing-running" "exited" "$(shim_state)"
if [ "$(shim_count '^stop ')" -ge 1 ]; then pass "lifecycle:the-launcher-stops-the-container"
else fail "lifecycle:the-launcher-stops-the-container" \
          "no podman stop was issued, so the container outlived its terminal"; fi
# -t bounds podman's OWN grace period, which defaults to 10 and would otherwise be spent
# waiting on a PID 1 that traps TERM and exits in milliseconds. -i so an already-removed
# container (a --rebuild from elsewhere) is not an error.
assert_says "lifecycle:the-stop-is-bounded-and-forgiving" "stop -t 3 -i" \
            "$(shim_log | do_tr '\n' ' ')"

# The refusal. Piped rather than through a pty on purpose: refuse_if_session_live runs BEFORE
# open_shell's tty check, so this is reachable without one -- and that ordering is what makes
# the message a student sees rather than a hang.
shim_new
launcher >/dev/null 2>&1
shim_set state running
shim_clear_log
out="$(launcher)"
assert_says_key "lifecycle:a-second-launch-refuses" err.session-in-use "$out"
# lifecycle:the-refusal-names-the-way-out AND lifecycle:the-refusal-admits-it-may-be-a-crash
# WERE HERE, quoting "cs193v --stop" and "crash" out of the message the line above now asserts
# whole. err.session-in-use interpolates nothing, so its body is one literal needle that
# contains both -- and both of those names could only ever have failed for a rewording.
# The crash caveat carries real weight: without it the message asserts something a student with
# no other window open knows to be false, and a message they have caught lying once is one they
# will not read again.
assert_eq "lifecycle:the-refusal-exits-nonzero" "1" "$(launcher_rc)"
assert_eq "lifecycle:the-refusal-creates-nothing" "0" "$(shim_count '^run ')"
assert_eq "lifecycle:the-refusal-removes-nothing" "0" "$(shim_count '^rm ')"
# ...and it must not stop the container it just refused to disturb. Getting this wrong would
# make a second launch a weapon: it would kill the session it was protecting.
assert_eq "lifecycle:the-refusal-stops-nothing" "0" "$(shim_count '^stop ')"

# Every maintenance verb refuses while a session is live, pointing at the same --stop, so there
# is ONE answer to "the container is busy" rather than one per verb.
#
# THE MODIFIERS ARE IN THIS LIST, not just the bare verb: --logout reaches remove_volumes and
# --no-cache reaches build_image, and the refusal has to come before either. A --logout that
# refused only AFTER deleting the login volumes would be the worst failure in this file.

# Name and argument list carried separately, so an assertion name stays a single word while the
# verb under test is two.
for spec in "rebuild:--rebuild" "rebuild-logout:--rebuild --logout" "rebuild-nocache:--rebuild --no-cache"; do
    name="${spec%%:*}"; v="${spec#*:}"
    shim_new
    launcher >/dev/null 2>&1
    shim_set state running
    shim_clear_log
    # shellcheck disable=SC2086   # deliberately word-split: $v is a launcher flag, or nothing
    assert_says_key "lifecycle:$name-refuses-while-a-session-is-live" \
                    err.session-in-use "$(launcher $v)"
    assert_eq "lifecycle:$name-does-not-remove-a-live-container" "0" "$(shim_count '^rm ')"
    assert_eq "lifecycle:$name-does-not-remove-a-live-containers-volumes" \
              "0" "$(shim_count '^volume rm ')"
done

# ...and it stops the container when it finishes, because it is not a session and nobody is
# attached when it is done. This is what keeps the invariant above exact: without it, "running"
# would mean either "somebody is working" or "a rebuild happened at some point", and doctor
# could not tell a student which.
for spec in "rebuild:--rebuild" "rebuild-logout:--rebuild --logout"; do
    name="${spec%%:*}"; v="${spec#*:}"
    shim_new
    shim_clear_log
    # shellcheck disable=SC2086   # deliberately word-split: $v is a launcher flag, or nothing
    launcher $v >/dev/null 2>&1
    assert_eq "lifecycle:$name-leaves-nothing-running" "exited" "$(shim_state)"
done

# ─── --stop ────────────────────────────────────────────────────────────────────
# The unified escape hatch, and the one command the refusal above names.
shim_new
launcher >/dev/null 2>&1
shim_set state running
shim_clear_log
# With no tty, menu() picks the SAFE default -- which for a verb that throws away a running
# session must be "cancel". A --stop that stopped things when driven from a script would be a
# footgun in exactly the place this project is most careful about.
out="$(launcher --stop)"
assert_eq "lifecycle:stop-defaults-to-cancel-without-a-tty" "running" "$(shim_state)"
assert_says_key "lifecycle:stop-warns-before-it-acts" prompt.stop "$out"

# Down-arrow then ENTER selects the non-default, exactly as the stale-recipe test does.
shim_new
launcher >/dev/null 2>&1
shim_set state running
shim_clear_log
# OUTPUT KEPT, and this is now the cheap lane's ONLY check that status.stopping is printed at
# all (#285). It used to be the interrupt test below, which went quiet with the rest of
# --rebuild; every other assertion on that line lives in the container tier. --stop is the
# right home for it, being the one remaining path where the student asked for a stop and has
# not already been told something. Through render_pty because menu() erases its own rows on a
# pty and the raw transcript still holds them.
stop_screen="$(launcher_tty '\033[B\n' --stop | render_pty)"
assert_eq "lifecycle:stop-accepted-stops-the-container" "exited" "$(shim_state)"
assert_says_key "lifecycle:stop-accepted-says-stopping" status.stopping "$stop_screen"
# AND THE ONE IT ENDS ON (#327). verb_stop prints status.stopped unconditionally after
# stop_container and nothing asserted it in any tier, while status.already-stopped had three
# sites -- so the two halves of one verb were covered unevenly and the last thing a student sees
# after asking for a stop could have gone missing unnoticed. Measured by deleting the call site:
# the whole shim tier stayed green and only keys:no-orphans noticed, which is a reconciliation of
# names and not an observation of the screen. Free here: $stop_screen is already the accepted
# path, so this needs no fixture of its own.
assert_says_key "lifecycle:stop-accepted-says-it-stopped" status.stopped "$stop_screen"

# Idempotent, because the student most likely to run it is the one who has already run it: the
# refusal named --stop, they ran it, and they are trying again.
shim_new
shim_set state exited
assert_says_key "lifecycle:stop-on-a-stopped-container-says-so" status.already-stopped "$(launcher --stop)"
assert_eq "lifecycle:stop-on-a-stopped-container-exits-0" "0" "$(launcher_rc --stop)"

# ─── losing the create race  (#41) ─────────────────────────────────────────────
# `podman run --name` IS the atomic test-and-set for absent -> running: name uniqueness is
# enforced under podman's own database lock, so of two simultaneous launches exactly one creates
# the container and the other gets this. Measured against podman 5.7.0 -- rc=125 and "the
# container name ... is already in use by <id>".
#
# What this pins is that the loser gets the REFUSAL and not err.create-failed with a wall of
# podman output, for something whose real meaning is "you already have a session open".
shim_new
shim_set run_rc 125
shim_set run_err 'Error: creating container storage: the container name "cs193v" is already in use by 15bb56cdbb36. You have to remove that container to be able to reuse that name: that name is already in use, or use --replace to instruct Podman to do so.'
out="$(launcher)"
assert_says_key "race:lost-create-is-reported-as-a-live-session" err.session-in-use "$out"
# BOTH negatives are flattened through _flatten, because these strings are inside the STOP box
# and a raw substring match would silently stop matching the moment the box re-wraps a line --
# an assert_not_contains that can no longer match is one that passes forever.
#
# The first spelling of this checked for "could not create", and err.create-failed actually says
# "could not BE created", so it was vacuous on the day it was written.
assert_not_contains "race:lost-create-is-not-reported-as-a-create-failure" \
                    "could not be created" "$(_flatten "$out")"
# The one that matters most: podman's own words must not reach the student here. err.create-failed
# interpolates {{OUT}}, so getting this wrong shows a novice "creating container storage: ...
# lchown ..." for something that means "you already have a window open".
assert_not_contains "race:lost-create-does-not-leak-podmans-output" \
                    "creating container storage" "$(_flatten "$out")"

# ─── interrupting the create window  (#41) ─────────────────────────────────────
# `podman run --detach` returns with a container UP, and verb_rebuild stops it on the next line.
# A Ctrl-C in between leaves one running with nobody in it -- and since #41 `state` = running IS
# the session test, so the cost is not just a stray container: the next `./cs193v` refuses to
# launch, naming a session that does not exist, and the student has to be told about --stop to
# get out of a hole the launcher dug.
#
# run_hold holds the window open until this test lets go, rather than racing a gap that is
# milliseconds wide against a poll. The signal goes to the launcher alone, not to a process group,
# so what is tested is the handler rather than podman's own response to Ctrl-C.
#
# SIGTERM, not the SIGINT a student actually sends, and the reason is a bash rule rather than a
# preference: a non-interactive shell sets SIGINT to SIG_IGN in every command it starts with `&`,
# and a signal ignored on entry cannot be trapped. So a backgrounded launcher CANNOT receive a
# Ctrl-C from this harness -- the first version of this test sent one and watched the launcher
# sit in run_timeout's 180s loop, having never run the handler. A student's Ctrl-C reaches a
# foreground job of an interactive shell, where SIGINT is not ignored. TERM and HUP are trapped
# by the same handler and are not special-cased by that rule, so this exercises the same path.
shim_new
shim_set state absent
shim_set run_hold 1
# OUTPUT KEPT rather than discarded, and now to assert on what it does NOT say (#285).
# --rebuild says nothing on the way out on this path either: a student who interrupted a
# rebuild never started a container, so there is nothing to announce the stopping of. The
# cheap lane's check that the line is printed at all moved to --stop above.
PATH="$SHIM:$PATH" "${LAUNCHER_DIR:-$REPO}/cs193v" --rebuild >"$SHIM/rb.out" 2>&1 &
rb=$!
container_is_up() { [ "$(cat "$SHIM/state" 2>/dev/null)" = running ]; }
if wait_until 30 container_is_up; then
    kill -TERM "$rb" 2>/dev/null
    # Waited for ONCE and the status kept: a second wait on a reaped pid reports 127, which would
    # look like the launcher exiting on a missing command.
    wait "$rb" 2>/dev/null; rb_rc=$?
    assert_eq "interrupt:stops-the-container-it-created" "1" "$(shim_count '^stop ')"
    # 128+15, and it has to survive the handler: a teardown that swallowed the signal and exited 0
    # would tell a script that the rebuild succeeded. Per-signal, so a caller can still tell a
    # Ctrl-C (130) from a closed window (129).
    assert_eq "interrupt:exits-128-plus-the-signal" "143" "$rb_rc"
    # NEITHER WORDING BELONGS HERE, and they are refused for two different reasons.
    # status.stopping is suppressed because this student never started a container (#285), the
    # same reason the ordinary --rebuild ending is silent; status.exiting would be a lie,
    # because nobody typed exit -- a signal is not a clean exit. THROUGH run_checker (#559): the
    # shell made rb.out before the launcher started, so a read that fails is a failure.
    rb_out="$(run_checker cat "$SHIM/rb.out")"
    assert_says_not_key "interrupt:the-signal-path-is-quiet-too" \
                        status.stopping "$rb_out"
    assert_says_not_key "interrupt:the-signal-path-does-not-claim-a-clean-exit" \
                        status.exiting  "$rb_out"
else
    kill "$rb" 2>/dev/null
    fail "interrupt:stops-the-container-it-created" "podman run never reported a container up"
    fail "interrupt:exits-128-plus-the-signal" "see above"
    fail "interrupt:the-signal-path-is-quiet-too" "see above"
    fail "interrupt:the-signal-path-does-not-claim-a-clean-exit" "see above"
fi
rm -f "$SHIM/run_hold"

# ...AND A Ctrl-C THERE STOPS A SHELL LOOPING OVER --rebuild (#510). rebuild_interrupted used to
# EXIT 130 for a Ctrl-C, and a parent bash stops only on a child that DIED of SIGINT (#448, #450),
# so a loop over `cs193v --rebuild` carried on past the student's Ctrl-C into the next rebuild.
# Measured: `ITER-1 rc=130`, then a second `podman run`. A real ^C this time, through fg_start, so
# the loop and the launcher both get SIGINT at its default; the status asserted is the LOOP's.
shim_new
shim_set state absent
shim_set run_hold 1
fg_start bash -c 'for i in 1 2; do "$1" --rebuild; done' rebuild-loop "${LAUNCHER_DIR:-$REPO}/cs193v"
if wait_until 60 container_is_up; then
    launcher_fg_keys '\003'
    launcher_fg_ended 20 || true
    assert_eq "interrupt:a-ctrl-c-stops-a-loop-around-rebuild" "signal 2" "$(launcher_fg_status)"
    assert_eq "interrupt:a-ctrl-c-in-a-loop-runs-one-rebuild" "1" "$(shim_count '^run ')"
else
    fail "interrupt:a-ctrl-c-stops-a-loop-around-rebuild" "podman run never reported a container up:
$(strip_ansi < "$FG_OUT")"
fi
rm -f "$SHIM/run_hold"
launcher_fg_stop

# ...AND A Ctrl-\ THERE STOPS IT TOO (#564). verb_rebuild armed INT, TERM and HUP only, and
# bash dies of an untrapped SIGQUIT without running anything, so the container it had just created
# stayed up -- the next ./cs193v refusing, as above. 128+3.
shim_new
shim_set state absent
shim_set run_hold 1
launcher_fg_start --rebuild
if wait_until 60 container_is_up; then
    launcher_fg_keys '\034'
    launcher_fg_ended 20 || true
    assert_eq "interrupt:a-ctrl-backslash-ends-the-rebuild" "exit 131" "$(launcher_fg_status)"
    assert_eq "interrupt:a-ctrl-backslash-stops-the-container-it-created" "1" "$(shim_count '^stop ')"
else
    fail "interrupt:a-ctrl-backslash-ends-the-rebuild" "podman run never reported a container up:
$(strip_ansi < "$FG_OUT")"
fi
rm -f "$SHIM/run_hold"
launcher_fg_stop

# ─── a signal once the session is ours ENDS the launcher  (#449) ──────────────
# open_shell's trap used to be `trap shell_teardown EXIT HUP INT TERM`, and a bash signal trap that
# RETURNS resumes the script. So a ^C at the warnings prompt stopped the container, went back to
# the prompt -- the interrupted `read` restarts -- and on ENTER ran `podman exec -it` against the
# container it had just stopped (real podman: rc 125, "container state improper"). A second ^C did
# nothing at all, the once-guard returning at once. Measured identically on bash 3.2 and 5.3.
#
# A REAL ^C, AND A REAL FOREGROUND JOB. The byte \003 through the pty's line discipline, under
# launcher_fg_start, so SIGINT reaches the launcher the way a terminal sends it and arrives at its
# default disposition -- the `interrupt:` group above has to use TERM for want of exactly this.
#
# AFTER THE BOUND, ENTER. A launcher that went back to the prompt is still alive when the wait
# expires, and asserting "no exec -it" at that moment would pass on the broken shape. Pressing
# ENTER is what lets it walk on into the exec, so the count measures something either way.
#
# THE FAKE TUNNEL FAILS, so every one of these launches warns and stops at the prompt -- see the
# `ack:` group below.
SIG_ACK="$(msg_last_line prompt.acknowledge-warnings)"
# ONE LINE OF THE PROMPT, never the whole message: it holds a blank line, and grep -F reads each
# line of a needle as a pattern of its own, so the empty one matches the first byte of output (#509).
# COUNTED AS WHOLE LINES OF THE MESSAGE: one of them is exactly one match. The whole message matches
# every line of itself, and msg_last_line's answer for a missing key matches none.
assert_eq "setup-signal:the-prompt-needle-is-a-line" "1" \
          "$(msg_of prompt.acknowledge-warnings | grep -cxF -- "$SIG_ACK")"
sig_at_prompt() {                     # sig_at_prompt -> 0 once a fresh launch waits at the prompt
    shim_new
    shim_set exec_out "SHELL-OPENED"
    launcher_fg_start
    launcher_fg_wait 30 "$SIG_ACK"
}
# The verdict for one case: how it ended before anybody pressed ENTER, then what it ran.
sig_verdict() {                       # sig_verdict NAME WANT_STATUS
    local st
    launcher_fg_ended 15 || true
    st="$(launcher_fg_status)"
    [ -n "$st" ] || { launcher_fg_keys '\n'; launcher_fg_ended 15 || true; }
    assert_eq "setup-signal:$1-ends-the-launcher" "$2" "${st:-still running}"
    assert_eq "setup-signal:$1-stops-the-container-once" "1" "$(shim_count '^stop ')"
    assert_eq "setup-signal:$1-never-opens-the-shell" "0" "$(shim_count '^exec -it')"
}
# The two keys these groups type, and what the line discipline echoes as it signals the group --
# the witness that a key was DELIVERED, not merely written.
key_for() {                           # key_for ctrl-c|ctrl-backslash -> RKEY (to type), RECHO
    case "$1" in
        ctrl-c)         RKEY='\003'; RECHO='^C' ;;
        ctrl-backslash) RKEY='\034'; RECHO='^\' ;;
    esac
}
key_echoed() {                        # key_echoed ECHO N -> 0 once the terminal has echoed it N times
    [ "$(grep -o -F -- "$1" "$FG_OUT" 2>/dev/null | wc -l | do_tr -d ' ')" -ge "$2" ]
}

# ^C AT THE PROMPT, and the CANARY the teardown cases below are gated on: a stop issued in
# answer to the ^C is what says SIGINT reached a launcher able to trap it. It holds before #449
# and after; what it guards against is the harness, not the launcher.
SIG_CANARY=''
if sig_at_prompt; then
    shim_clear_log
    launcher_fg_keys '\003'
    wait_until 15 grep -q '^stop ' "$SHIM/argv.log" && SIG_CANARY=1
    if [ -n "$SIG_CANARY" ]; then pass "setup-signal:a-ctrl-c-reaches-the-launcher"
    else fail "setup-signal:a-ctrl-c-reaches-the-launcher" \
              "no stop followed the ^C, so SIGINT never reached a launcher that could trap it"; fi
    sig_verdict ctrl-c-at-the-prompt "signal 2"
else
    fail "setup-signal:a-ctrl-c-reaches-the-launcher" "the launch never reached the prompt:
$(strip_ansi < "$FG_OUT")"
fi
launcher_fg_stop

# TERM, A CLOSED WINDOW AND CTRL-\, each with the status a caller reads it by: 128+15, 128+1, 128+3.
# The terminal sends ^\ to the foreground group as it sends ^C, and it had no arm: bash dies of an
# untrapped SIGQUIT WITHOUT running the EXIT trap, unlike HUP, so the launcher went with the
# container still up and nobody in it -- the #41 failure (#564).
for sig_case in "term-at-the-prompt:exit 143" "a-closed-window-at-the-prompt:exit 129" \
                "ctrl-backslash-at-the-prompt:exit 131"; do
    sig_name="${sig_case%%:*}"
    if sig_at_prompt && SIG_PID="$(launcher_fg_pid)"; then
        shim_clear_log
        case "$sig_name" in
            term-*)            kill -TERM "$SIG_PID" ;;
            a-closed-window-*) launcher_fg_close ;;
            ctrl-backslash-*)  launcher_fg_keys '\034' ;;
        esac
        sig_verdict "$sig_name" "${sig_case#*:}"
    else
        fail "setup-signal:$sig_name-ends-the-launcher" "never reached the prompt:
$(strip_ansi < "$FG_OUT")"
    fi
    launcher_fg_stop
done

# ^C INSIDE THE TUNNEL'S SETUP, the other half of what runs between the trap and the attach. The
# old trap stopped the container here and setup carried on regardless: it started the port
# supervisor against the stopped container and then ran the exec. Wedged on the first `-O check`,
# so the signal lands inside `tunnel_alive`.
#
# AND THE STUDENT IS TOLD (#511). tunnel_alive's call is redirected to /dev/null, and a handler runs
# with the redirections of whatever it interrupted, so status.stopping went there too: the ^C
# appeared to do nothing while the container stopped. The arms now write to the terminal copies
# open_shell keeps on fds 7 and 8, wherever the signal lands.
shim_new
shim_set exec_out "SHELL-OPENED"
shim_fake_ssh
shim_ssh_wedge 1 1
launcher_fg_start
if wait_until 30 grep -q WEDGED "$SHIM/ssh_wedge.log"; then
    shim_clear_log
    launcher_fg_keys '\003'
    sig_verdict ctrl-c-in-the-tunnel-setup "signal 2"
    # THE WATCHER'S OWN EXEC, `exec NAME cs193v-portwatch --watch 1`, anchored on the name before
    # it: the teardown's reap is `exec NAME pkill -f "cs193v-portwatch --watch"` and holds the
    # same words, so a looser needle counts the cleanup as the thing it cleans up.
    assert_eq "setup-signal:ctrl-c-in-the-tunnel-setup-starts-no-supervisor" "0" \
              "$(shim_count '^exec [^ ]+ cs193v-portwatch --watch')"
    assert_says_key "setup-signal:ctrl-c-in-the-tunnel-setup-says-it-is-stopping" status.stopping \
                    "$(strip_ansi < "$FG_OUT")"
    # AND NOTHING OF THE CALL IT INTERRUPTED IS LEFT RUNNING. The arm ends the process from inside
    # that call now, where it used to return and let run_timeout kill the command at its ceiling --
    # so the wedged `-O check` outlived the launcher by its whole 30s, and a hung podman would have
    # outlived it for good.
    wedge_pid="$(head -1 "$SHIM/ssh_wedge.pids" 2>/dev/null)"
    if [ -n "$wedge_pid" ] && wait_until 10 pid_is_gone "$wedge_pid"; then
        pass "setup-signal:ctrl-c-in-the-tunnel-setup-leaves-no-call-running"
    else
        fail "setup-signal:ctrl-c-in-the-tunnel-setup-leaves-no-call-running" \
             "the wedged call (${wedge_pid:-never published}) outlived the launcher"
    fi
else
    fail "setup-signal:ctrl-c-in-the-tunnel-setup-ends-the-launcher" "the tunnel never wedged:
$(strip_ansi < "$FG_OUT")"
fi
shim_ssh_unwedge
launcher_fg_stop

# ...AND IT LETS GO OF THE LAUNCHER'S OUTPUT. That call's fifo wrapper is a fork of the launcher that
# never execs, so it holds what the launcher held -- bash's saved copy of stdout for the call's
# `>/dev/null`, and the arms' copies on 7 and 8 -- and with `./cs193v 2>&1 | tee log` the reader saw
# no EOF until the wedge ended. The reader here ignores the ^C, as tee would not, so that what is
# timed is the pipe; 15s against the wedge's 30.
shim_new
shim_set exec_out "SHELL-OPENED"
shim_fake_ssh
shim_ssh_wedge 1 1
cat > "$SHIM/held" <<'EOF'
#!/bin/sh
# held LAUNCHER MARKER -- the launcher's output through a reader that outlives a ^C and marks its EOF
"$1" 2>&1 | sh -c 'trap "" INT QUIT; cat; : > "$0"' "$2"
EOF
chmod +x "$SHIM/held"
fg_start "$SHIM/held" "${LAUNCHER_DIR:-$REPO}/cs193v" "$SHIM/reader.eof"
if wait_until 30 grep -q WEDGED "$SHIM/ssh_wedge.log"; then
    launcher_fg_keys '\003'
    if wait_until 15 test -e "$SHIM/reader.eof"; then
        pass "setup-signal:ctrl-c-in-the-tunnel-setup-lets-go-of-the-output"
    else
        fail "setup-signal:ctrl-c-in-the-tunnel-setup-lets-go-of-the-output" \
             "no EOF reached the reader within 15s of the ^C: something the launcher left holds its output"
    fi
else
    fail "setup-signal:ctrl-c-in-the-tunnel-setup-lets-go-of-the-output" "the tunnel never wedged:
$(strip_ansi < "$FG_OUT")"
fi
shim_ssh_unwedge
launcher_fg_stop

# ^C WITH THE OUTPUT IN A PIPE WHOSE READER HAS GONE: `./cs193v 2>&1 | tee log`, where the same ^C
# kills tee. The teardown's first write raised SIGPIPE, which bash dies of after running the EXIT
# trap -- and that trap's teardown returned at the once-guard, the teardown it would have finished
# being the one SIGPIPE had just ended. No stop, the container left up (#565).
#
# THE READER IS KILLED FIRST rather than left to the ^C, which would race tee's death against that
# first write; this way the write always finds the pipe broken.
shim_new
shim_set exec_out "SHELL-OPENED"
cat > "$SHIM/piped" <<'EOF'
#!/bin/sh
# piped LAUNCHER PIDFILE -- the launcher's output through a reader that publishes its own pid
"$1" 2>&1 | sh -c 'printf "%s\n" "$$" > "$0"; exec cat' "$2"
EOF
chmod +x "$SHIM/piped"
fg_start "$SHIM/piped" "${LAUNCHER_DIR:-$REPO}/cs193v" "$SHIM/reader.pid"
if launcher_fg_wait 30 "$SIG_ACK" && wait_until 10 test -s "$SHIM/reader.pid"; then
    reader="$(cat "$SHIM/reader.pid")"
    kill "$reader"
    if wait_until 10 pid_is_gone "$reader"; then
        shim_clear_log
        launcher_fg_keys '\003'
        launcher_fg_ended 15 || true
        assert_eq "setup-signal:ctrl-c-into-a-broken-pipe-stops-the-container" "1" \
                  "$(shim_count '^stop ')"
        assert_eq "setup-signal:ctrl-c-into-a-broken-pipe-leaves-it-exited" "exited" "$(shim_state)"
    else
        fail "setup-signal:ctrl-c-into-a-broken-pipe-stops-the-container" "the reader never died"
    fi
else
    fail "setup-signal:ctrl-c-into-a-broken-pipe-stops-the-container" "never reached the prompt:
$(strip_ansi < "$FG_OUT")"
fi
launcher_fg_stop

# ─── ...and a signal DURING the teardown lets it finish  (#449) ────────────────
# The student has typed `exit` and is watching "Exiting the CS193V development environment...";
# they press ^C, or the launcher is HUPed. That teardown already owns TEARDOWN_DONE, so a signal
# arm that tears down and then ENDS THE PROCESS -- the obvious fix for the group above, and the
# one #449 proposed -- returns from the guard and exits in the middle of it, before `podman stop`.
# Measured that way on bash 3.2 and 5.3: no stop issued, the container left running. Green before
# #449 and after it; it is here so the fix for the group above cannot be that one.
#
# hold_after_attach stops the teardown's first podman call, so the signal lands with the stop
# still to come. HUP TO THE LAUNCHER ALONE, not a closed window: a window closing HUPs the
# teardown's own children too, which is a different failure with its own group (#512).
#
# CTRL-\ TOO, which had no arm and killed the teardown outright: an untrapped SIGQUIT does not run
# the EXIT trap, so the stop never came (#564).
for sig_how in ctrl-c ctrl-backslash hup; do
    # THE ^C CASE ONLY: a HUP sent with kill(2) does not depend on what the canary vouches for.
    if [ "$sig_how" = ctrl-c ] && [ -z "$SIG_CANARY" ]; then
        fail "teardown-signal:$sig_how-mid-teardown-still-stops-the-container" \
             "not measured: the ^C canary above says SIGINT never reached the launcher"
        continue
    fi
    if sig_at_prompt && SIG_PID="$(launcher_fg_pid)"; then
        shim_touch hold_after_attach
        launcher_fg_keys '\n'
        if wait_until 30 test -e "$SHIM/hold_reached"; then
            sig_sent=1
            case "$sig_how" in
                hup) kill -HUP "$SIG_PID" ;;
                *)   key_for "$sig_how"; launcher_fg_keys "$RKEY"
                     wait_until 10 key_echoed "$RECHO" 1 || sig_sent='' ;;
            esac
            [ -n "$sig_sent" ] || fail "teardown-signal:$sig_how-was-delivered" \
                                       "the terminal never echoed the key"
            # PROVING AN ABSENCE, so a fixed wait: the right shape gives no sign at all that it saw
            # the signal, so there is nothing to wait FOR -- only a moment for the handler to run
            # before the held call lets go. The wrong shape does its damage once that call returns:
            # measured, #449's own arms died there, between the held call and the `stop`.
            sleep 1
            rm -f "$SHIM/hold_after_attach"
            launcher_fg_ended 30 || true
            assert_eq "teardown-signal:$sig_how-mid-teardown-still-stops-the-container" \
                      "1" "$(shim_count '^stop ')"
            assert_eq "teardown-signal:$sig_how-mid-teardown-leaves-it-exited" "exited" "$(shim_state)"
            assert_eq "teardown-signal:$sig_how-mid-teardown-still-exits-0" "exit 0" \
                      "$(launcher_fg_status)"
        else
            fail "teardown-signal:$sig_how-mid-teardown-still-stops-the-container" \
                 "the teardown never reached the held call:
$(strip_ansi < "$FG_OUT")"
        fi
    else
        fail "teardown-signal:$sig_how-mid-teardown-still-stops-the-container" "never reached the prompt"
    fi
    rm -f "$SHIM/hold_after_attach"
    launcher_fg_stop
done

# ─── ...and CLOSING THE WINDOW during it does not kill its own stop  (#512) ────
# The same student, who closes the window instead of pressing ^C. A terminal closing HUPs its whole
# foreground process group, and that group holds more than the launcher: run_timeout starts every
# podman call with `&`, and a non-interactive shell leaves those in its own group with SIGHUP at its
# default. So the in-flight `podman stop` dies, the container stays up -- and the teardown prints
# " done." over it. A HUP sent to the launcher alone, as the group above sends it, cannot reach
# those children and so cannot fail this; the close has to be a real one.
#
# SINCE #566 THE STOP IS NOT IN THAT GROUP AT ALL: the teardown starts its podman calls in a process
# group of their own, which the close's HUP does not reach either. So this now holds the detachment
# as much as the ignore, and the ignore's HUP is held by 10-static.sh alone.
#
# stop_hold holds the stop itself, and stop_done is written only once it has FINISHED: a count of
# `stop` calls would pass here, because the stop is always asked for.
if sig_at_prompt; then
    shim_touch stop_hold
    launcher_fg_keys '\n'
    if wait_until 30 test -e "$SHIM/stop_reached"; then
        launcher_fg_close
        # PROVING AN ABSENCE, so a fixed wait: what is asserted is that the held stop is NOT
        # killed, and a stop that survives the close gives no sign of having done so.
        sleep 1
        rm -f "$SHIM/stop_hold"
        launcher_fg_ended 30 || true
        if [ -e "$SHIM/stop_done" ]; then pass "teardown-signal:a-closed-window-mid-stop-lets-it-finish"
        else fail "teardown-signal:a-closed-window-mid-stop-lets-it-finish" \
                  "the window closed during the teardown's podman stop and that stop never finished"
        fi
        assert_eq "teardown-signal:a-closed-window-mid-stop-leaves-it-exited" "exited" "$(shim_state)"
    else
        fail "teardown-signal:a-closed-window-mid-stop-lets-it-finish" \
             "the teardown never reached its stop:
$(strip_ansi < "$FG_OUT")"
    fi
else
    fail "teardown-signal:a-closed-window-mid-stop-lets-it-finish" "never reached the prompt"
fi
rm -f "$SHIM/stop_hold"
launcher_fg_stop

# ─── ...and a ^C or ^\ during it does not kill its podman stop  (#566) ─────────
# The ignore above protects the teardown's SHELL children. Linux podman is not one: the stop client
# puts INT, TERM and QUIT back for itself, and a terminal sends ^C and ^\ to its whole foreground
# process group -- which held every podman call run_timeout started. Measured in the podman VM: a
# ^C before the client sent its TERM left the container running, 10 tries of 10. The teardown now
# starts its podman calls in a process group of their own, which the terminal's keys cannot reach.
#
# stop_rearm makes the fake's held stop a process that re-arms those signals the way podman does,
# so it ends on a key that reaches it. THE CANARY FIRST: --stop is meant to be interruptible, sets
# nothing up, and so runs its stop in the foreground group -- where a TYPED key has to end the stop,
# positively, or the cases after it prove nothing. --stop's launcher is started with INT and QUIT
# ignored, so that it is the stop the key ends and not the launcher: a ^\ would kill a launcher with
# no arm for it, a death macOS files as a crash report on every run.
stop_pid_gone() { pid_is_gone "$(cat "$SHIM/stop_pid" 2>/dev/null)"; }
stop_pid_alive() { ! stop_pid_gone; }
REARM_OK=''
for rk in ctrl-c ctrl-backslash; do
    key_for "$rk"
    shim_new
    shim_set state running
    shim_touch stop_hold
    shim_touch stop_rearm
    fg_start bash -c 'trap "" INT QUIT; exec "$1" --stop' rearm-canary "${LAUNCHER_DIR:-$REPO}/cs193v"
    if launcher_fg_wait 30 "$(msg_of opt.stop-go)"; then
        launcher_fg_keys '\033[B\n'
        if wait_until 30 test -e "$SHIM/stop_reached"; then
            launcher_fg_keys "$RKEY"
            if [ -s "$SHIM/stop_pid" ] && wait_until 10 stop_pid_gone; then
                REARM_OK="$REARM_OK $rk"
                pass "rearm:a-$rk-ends-a-stop-in-the-foreground-group"
                # AND THE STOP IT ENDED NEVER FINISHES, which is the fake's `|| exit 1`: the fake is
                # sh with the signal ignored, and without it would go on to flip the state.
                # PROVING AN ABSENCE, so a fixed wait: the flip, if it came, is the next line it runs.
                sleep 0.5
                if [ -e "$SHIM/stop_done" ]; then
                    fail "rearm:a-$rk-leaves-the-stop-unfinished" "the fake flipped the state for a stop that was ended"
                else
                    pass "rearm:a-$rk-leaves-the-stop-unfinished"
                fi
            else
                fail "rearm:a-$rk-ends-a-stop-in-the-foreground-group" \
                     "the held stop outlived the key, so the cases below cannot fail"
            fi
        else
            fail "rearm:a-$rk-ends-a-stop-in-the-foreground-group" "--stop never reached its stop:
$(strip_ansi < "$FG_OUT")"
        fi
    else
        fail "rearm:a-$rk-ends-a-stop-in-the-foreground-group" "--stop never asked:
$(strip_ansi < "$FG_OUT")"
    fi
    rm -f "$SHIM/stop_hold"
    launcher_fg_stop
done
rearm_measured() { case " $REARM_OK " in *" $1 "*) return 0 ;; esac; return 1; }

# The student typed `exit`, and presses ^C or ^\ while "Exiting..." is on screen.
for rk in ctrl-c ctrl-backslash; do
    key_for "$rk"
    if ! rearm_measured "$rk"; then
        fail "teardown-signal:a-$rk-mid-stop-lets-it-finish" "not measured: see the rearm: canary"
        continue
    fi
    if sig_at_prompt; then
        shim_touch stop_hold
        shim_touch stop_rearm
        launcher_fg_keys '\n'
        if wait_until 30 test -e "$SHIM/stop_reached"; then
            launcher_fg_keys "$RKEY"
            wait_until 10 key_echoed "$RECHO" 1 \
                || fail "teardown-signal:a-$rk-mid-stop-was-delivered" "the terminal never echoed it"
            # PROVING AN ABSENCE, so a fixed wait: a stop the key never reached gives no sign of it,
            # and one it did reach is dead well inside this.
            sleep 1
            if stop_pid_alive; then pass "teardown-signal:a-$rk-mid-stop-does-not-reach-the-stop"
            else fail "teardown-signal:a-$rk-mid-stop-does-not-reach-the-stop" \
                      "the key killed the teardown's own podman stop"; fi
            rm -f "$SHIM/stop_hold"
            launcher_fg_ended 30 || true
            if [ -e "$SHIM/stop_done" ]; then pass "teardown-signal:a-$rk-mid-stop-lets-it-finish"
            else fail "teardown-signal:a-$rk-mid-stop-lets-it-finish" "the stop never finished"; fi
            assert_eq "teardown-signal:a-$rk-mid-stop-leaves-it-exited" "exited" "$(shim_state)"
            assert_eq "teardown-signal:a-$rk-mid-stop-still-exits-0" "exit 0" "$(launcher_fg_status)"
        else
            fail "teardown-signal:a-$rk-mid-stop-lets-it-finish" "the teardown never reached its stop:
$(strip_ansi < "$FG_OUT")"
        fi
    else
        fail "teardown-signal:a-$rk-mid-stop-lets-it-finish" "never reached the prompt"
    fi
    rm -f "$SHIM/stop_hold"
    launcher_fg_stop
done

# AND THE SAME IN --rebuild's HANDLER, which had no ignore at all: a second key during its stop
# re-entered it on bash 5.3, which issued a second stop, and on bash 3.2 was queued behind it and
# lost to exit_for_signal's `trap - INT`, which left the container up. (On macOS the remote client
# keeps INT ignored, measured; Go arms QUIT whatever it inherits, so a ^\ is expected to reach it,
# unmeasured.) The first ^C starts the handler; the second key lands in its stop.
for rk in ctrl-c ctrl-backslash; do
    key_for "$rk"
    if ! rearm_measured "$rk"; then
        fail "interrupt:a-second-$rk-mid-stop-lets-it-finish" "not measured: see the rearm: canary"
        continue
    fi
    shim_new
    shim_set state absent
    shim_set run_hold 1
    shim_touch stop_hold
    shim_touch stop_rearm
    launcher_fg_start --rebuild
    if wait_until 60 container_is_up; then
        launcher_fg_keys '\003'
        if wait_until 30 test -e "$SHIM/stop_reached"; then
            launcher_fg_keys "$RKEY"
            # The first ^C has been echoed already, so a second ^C is the second echo.
            n=1; [ "$rk" = ctrl-c ] && n=2
            wait_until 10 key_echoed "$RECHO" "$n" \
                || fail "interrupt:a-second-$rk-mid-stop-was-delivered" "the terminal never echoed it"
            # PROVING AN ABSENCE, as above.
            sleep 1
            rm -f "$SHIM/stop_hold" "$SHIM/run_hold"
            launcher_fg_ended 30 || true
            if [ -e "$SHIM/stop_done" ]; then pass "interrupt:a-second-$rk-mid-stop-lets-it-finish"
            else fail "interrupt:a-second-$rk-mid-stop-lets-it-finish" "the stop never finished"; fi
            assert_eq "interrupt:a-second-$rk-mid-stop-stops-once" "1" "$(shim_count '^stop ')"
        else
            fail "interrupt:a-second-$rk-mid-stop-lets-it-finish" "the handler never reached its stop:
$(strip_ansi < "$FG_OUT")"
        fi
    else
        fail "interrupt:a-second-$rk-mid-stop-lets-it-finish" "podman run never reported a container up"
    fi
    rm -f "$SHIM/stop_hold" "$SHIM/run_hold"
    launcher_fg_stop
done

# ─── a container from a different copy of the course directory  (§2.7) ─────────
# Without this a student who re-downloads after breaking something silently gets the old
# container with the old mount, and their edits appear to vanish.
shim_new
shim_set state running
shim_set label_dir /somewhere/else/cs193v
out="$(launcher)"
assert_says_key "foreign-dir:refused"        err.other-directory "$out"
assert_contains "foreign-dir:names-theirs"   "/somewhere/else/cs193v" "$out"
# COMPARED WITH THE BOX'S DECORATION AND WHITESPACE REMOVED, because box() WRAPS a long path
# rather than truncating it -- the student still sees all of it, across two rows. On macOS a shim
# repo path cannot fit one row at all: the `/private/var/folders/.../T/` prefix alone is 57 of the
# box's ~64 usable columns, so this assertion could never pass there while asking for the path as
# one contiguous string. Squeezing whitespace out of BOTH sides is safe for a needle that is a
# path, which contains none.
assert_contains "foreign-dir:names-yours" "$(unbox "$COPY")" "$(unbox "$out")"
assert_eq       "foreign-dir:creates-nothing" "0" "$(shim_count '^run ')"
assert_eq       "foreign-dir:opens-no-shell"  "0" "$(shim_count '^exec ')"

# ─── config drift  (§2.5) ──────────────────────────────────────────────────────
# `podman start` reuses the container's STORED config and ignores the image digest, the
# port list and keep-id alike. Without this check, every student's flags would be
# frozen at first run and edits to container.args would never reach anyone.
shim_new
launcher >/dev/null 2>&1                       # one container, hash recorded
shim_clear_log
echo '-p 127.0.0.1:9998:9998' >> "$COPY/.config/container.args"
out="$(launcher)"
# ONE ASSERTION, BY KEY. These were three phrases out of one message -- "settings have
# changed", "cannot apply new settings" and "Your files are safe" -- so #219's rewording
# reddened the third and left the first two green, which tells a reader nothing about what
# changed. The whole body subsumes all three and names none of them.
assert_says_key "drift:prompt-shown" prompt.config-changed "$out"
assert_eq "drift:declined-keeps-container" "0" "$(shim_count '^run ')"
assert_eq "drift:declined-removes-nothing" "0" "$(shim_count '^rm ')"
# The new flag must be visible in the run line even before the recreate.
assert_contains "drift:visible-in-print-command" "9998" "$(launcher --dev-print-command)"

# Accepting it, through a pty, must actually recreate with the new flag.
shim_clear_log
out="$(launcher_tty '\033[B\n' | strip_ansi)"
assert_says_key "drift:accepted-selects-apply" opt.recreate "$out"
assert_eq "drift:accepted-removes-old" "1" "$(shim_count '^rm ')"
assert_eq "drift:accepted-creates-new" "1" "$(shim_count '^run ')"
assert_contains "drift:new-container-has-the-flag" "9998" "$(shim_log | grep '^run ')"

# Restore, and confirm a matching config produces no prompt at all.
edit_remove "$COPY/.config/container.args" '9998'
shim_new
launcher >/dev/null 2>&1
shim_clear_log
out="$(launcher)"
assert_says_not_key "nodrift:no-prompt" prompt.config-changed "$out"
assert_eq "nodrift:no-recreate" "0" "$(shim_count '^run ')"

# ─── a stale recipe  (the replacement for the digest pin, §2.6) ────────────────
# How a mid-quarter fix reaches a student who never runs --rebuild. With no registry there
# is no digest to change, and podman mints a new image ID on every build including a
# no-op one — so the IMAGE ID cannot answer "is this out of date". The recipe can.
shim_new
launcher >/dev/null 2>&1
shim_set image_buildhash "0000deadbeefnotthecurrentrecipe"
shim_clear_log
out="$(launcher)"
assert_says_key "stale-recipe:prompt-shown" prompt.image-stale "$out"
assert_eq   "stale-recipe:declined-builds-nothing" "0" "$(shim_count '^build ')"
assert_eq   "stale-recipe:declined-keeps-container" "0" "$(shim_count '^run ')"

shim_clear_log
launcher_tty '\033[B\n' >/dev/null 2>&1
assert_eq "stale-recipe:accepted-rebuilds"  "1" "$(shim_count '^build ')"
assert_eq "stale-recipe:accepted-recreates" "1" "$(shim_count '^run ')"

# An image built before the label existed has none, and an UNKNOWN answer must not nag —
# the same rule the confighash check follows. Nagging on every launch with no way to
# silence it is how a class learns to click through prompts.
shim_new
launcher >/dev/null 2>&1
shim_clear_log
assert_says_not_key "stale-recipe:unlabelled-does-not-nag" prompt.image-stale "$(launcher)"
assert_eq       "stale-recipe:unlabelled-builds-nothing" "0" "$(shim_count '^build ')"

# ─── --rebuild, and its two modifiers  (§2.3, §2.4) ────────────────────────────
#
# THE HASH GATE IS WHAT THIS SECTION IS FOR. The recipe decides whether --rebuild builds, so the
# two assertions that matter most are that it does NOT build when the recipe matches and DOES
# when it moved. If the first ever counts 1, a 2s recovery command has become a multi-minute one.
#
# "The recipe matches" is arranged BY BUILDING, which is what podman-fake's `build` arm exists
# for -- it records the cs193v.buildhash it was handed, so the next invocation sees an image
# labelled with the launcher's own current hash. Computing that hash here a second time would be
# a test that agreed with itself rather than with the launcher.
shim_new
launcher --rebuild --no-cache >/dev/null 2>&1
assert_eq "rebuild:no-cache-builds-anyway" "1" "$(shim_count '^build ')"
assert_contains "rebuild:no-cache-reaches-podman" "--no-cache" "$(shim_log | grep '^build ')"
assert_contains "rebuild:labels-the-recipe" "cs193v.buildhash=" "$(shim_log | grep '^build ')"

shim_clear_log
launcher --rebuild >/dev/null 2>&1
assert_eq "rebuild:removes-container" "1" "$(shim_count '^rm ')"
assert_eq "rebuild:creates-container" "1" "$(shim_count '^run ')"
assert_eq "rebuild:current-recipe-builds-nothing" "0" "$(shim_count '^build ')"
# --rebuild must keep logins: none of the volumes is touched.
assert_eq "rebuild:keeps-volumes" "0" "$(shim_count '^volume rm')"
out="$(launcher --rebuild)"
assert_says_key "rebuild:says-logins-kept" status.rebuilding "$out"
# ...AND THE RECREATE IS THE ARM THAT HAS TO SAY SOMETHING. One verb both builds and merely
# recreates, and since #285 a run that BUILT ends on the meter's own "Ready." with nothing
# after it -- so $BUILT gates status.rebuilt rather than a success box. This is the recreate
# half of that gate; build:a-build-does-not-also-say-done is the other, and it takes both,
# because a gate asserted from one side can invert with nothing going red.
assert_says_key "rebuild:a-recreate-says-done" status.rebuilt "$out"

# ...AND THE EXPENSIVE PATH HAPPENS WITHOUT BEING ASKED FOR. A moved recipe makes the same
# command build, with no prompt: the student typed the verb whose job is to make the container
# match the recipe, so building is the answer to what they asked rather than an interruption of
# it. Contrast the bare launch in the section above, which asks -- same predicate, opposite
# default, deliberately.
shim_new
launcher >/dev/null 2>&1
shim_set image_buildhash "0000deadbeefnotthecurrentrecipe"
shim_clear_log
out="$(launcher --rebuild)"
assert_eq "rebuild:moved-recipe-builds" "1" "$(shim_count '^build ')"
assert_eq "rebuild:moved-recipe-recreates" "1" "$(shim_count '^run ')"
assert_says_not_key "rebuild:moved-recipe-does-not-ask" prompt.image-stale "$out"
# An unlabelled image is an UNKNOWN, not a stale one, and must not provoke a build here either
# -- the same rule the bare launch follows. This is the case a bare `podman build` produces.
shim_new
launcher >/dev/null 2>&1
shim_clear_log
launcher --rebuild >/dev/null 2>&1
assert_eq "rebuild:unlabelled-builds-nothing" "0" "$(shim_count '^build ')"

# --logout, which has NO PROMPT deliberately. That makes the non-tty behaviour the interesting
# case -- it ACTS rather than cancelling, so this would catch the modifier being wired to a menu.
shim_new
launcher >/dev/null 2>&1
shim_clear_log
out="$(launcher --rebuild --logout)"
assert_eq "logout:removes-container" "1" "$(shim_count '^rm ')"
# The git identity and the credential helper live in a volume of their own, and --logout takes
# them with the tokens. That container.args names the same ones is 10-static.sh's to check.
assert_eq "logout:removes-every-volume" "$(course_volumes)" \
          "$(sed -n 's/^volume rm //p' "$SHIM/argv.log" | LC_ALL=C sort)"
assert_says_key "logout:says-you-are-logged-out" status.full-rebuilt "$out"
# ...and it must NOT claim the thing it just deleted was kept: status.rebuilding says "logins are
# kept", which is the wrong announcement for this path.
assert_says_not_key "logout:does-not-promise-logins-kept" status.rebuilding "$out"

# A stray modifier is refused rather than ignored: with two modifiers that both matter, a typo
# that silently means "keep the volumes" is the failure worth being loud about.
assert_eq "rebuild:unknown-modifier-exits-2" "2" "$(launcher_rc --rebuild --lgout)"
shim_new
launcher >/dev/null 2>&1
shim_clear_log
launcher --rebuild --lgout >/dev/null 2>&1
assert_eq "rebuild:unknown-modifier-changes-nothing" "0" "$(shim_count '^rm ')"

# ...AND IT RAISES NO TUNNEL AT ALL. --rebuild stops the container it just created, so a tunnel
# raised for it is bound for a container nobody can be in and torn down having served nothing --
# while holding every forwarded host port meanwhile, which CS193V_INSTANCE does NOT namespace, so a
# recreate in one checkout could take them from a colleague's live session (CLAUDE.md).
#
# Asserted on the FILES rather than by watching `ss` during the run: an ssh that is never spawned
# cannot bind anything, which is the whole claim, and it needs no sampling to establish.
#
# THE LOG IS THE ONE THAT PROVES IT. Counting the control socket and pidfile is not enough and the
# first version of this made that mistake: tunnel_down rm -f's both, so a launcher that raised a
# tunnel and tore it down again leaves the same empty directory as one that never raised one, and
# the assertion passed against the very code it was written to catch. The log is created by the
# redirection on tunnel_start's `nohup ssh`, and NOTHING removes it except the next tunnel_start
# and --reset-tunnel -- so its absence means no ssh was ever spawned. $BUILD_LOG lives in the same
# directory and is not evidence of anything, hence the exclusion.
#
# shim_new gives the launcher a TMPDIR under $SHIM, so the answer is about THIS launch -- these
# files are named from a hash of the course directory, and the real /tmp holds this checkout's
# actual tunnel plus every other instance's. Deliberately NO shim_fake_ssh: a real ssh cannot
# reach fake podman's container, so an attempt would leave the log behind and warn, which is
# exactly what is being ruled out here.
shim_new
out="$(launcher --rebuild)"
# COUNTED WITH A GLOB, not `ls | grep` (SC2010): three globs, one exclusion, and the build log is
# the exclusion because --rebuild is supposed to leave exactly that and nothing else.
tunnel_litter=0
for e in "$SHIM"/tmp/cs193v-*.ctl "$SHIM"/tmp/cs193v-*.pid "$SHIM"/tmp/cs193v-*.log; do
    [ -e "$e" ] || continue
    case "$e" in *cs193v-build-*) continue ;; esac
    tunnel_litter=$((tunnel_litter + 1))
done
assert_eq "rebuild:raises-no-tunnel" "0" "$tunnel_litter"
# ...and says nothing about one either. By KEY, so rewording the message cannot break this.
assert_says_not_key "rebuild:says-nothing-about-the-tunnel" warn.tunnel-failed "$out"

# ─── doctor ────────────────────────────────────────────────────────────────────
shim_new
out="$(launcher doctor)"
assert_says_key "doctor:reports-platform"  doctor.row.platform     "$out"
assert_contains "doctor:reports-podman"    "5.7.0"        "$out"
assert_contains "doctor:reports-dir"       "$COPY"        "$out"
assert_says_key "doctor:reports-container" doctor.row.container    "$out"
assert_says_key "doctor:asks-for-a-paste"  doctor.paste "$out"
# doctor must never create or modify anything — it is what staff ask for first.
assert_eq "doctor:creates-nothing" "0" "$(shim_count '^run ')"
assert_eq "doctor:removes-nothing" "0" "$(shim_count '^rm ')"

# WHERE YOUR FILES ARE, AND HOW TO OPEN THEM (#498). The row is READ BACK OUT OF PODMAN rather than
# printed from $WORKSPACE -- verb_doctor's own comment forbids that simplification -- so the fake
# reports a mount deliberately unlike $COPY/projects, which only a read-back can print. Rendered
# for the platform by the launcher's gui_projects_path, worked out here with the same function in
# a subshell as print:publishes-the-host-projects-dir does, and under a made-up distro, so that on
# WSL a doctor spelling out CS193V rather than reading $WSL_DISTRO_NAME goes red as well.
#
# BOTH GUARDED FIRST. An empty render is a needle every output contains, and an empty open string
# makes assert_says pass on anything.
#
# AND LAUNCHED WITHOUT THE SUITE'S OWN OPEN STRINGS, which lib/assert.sh exports (#501): the
# launcher only overwrites them when it reads cs193v-strings.sh, so inherited copies would pass a
# launcher that never loaded it. `unset` in the subshell, because `launcher` is a function.
shim_new
shim_set state exited
shim_set mounts_out /probe/mounted/projects
dr_plat="$(. "$COPY/.private/files/cs193v-ui.sh"; platform)"
dr_want="$(. "$COPY/.private/files/cs193v-ui.sh"; gui_projects_path "$dr_plat" /probe/mounted/projects Probe-Distro)"
assert_ne "doctor:the-your-files-expectation-rendered-something" "" "$dr_want"
assert_eq "doctor:the-open-strings-were-readable" "mw" "${CS193V_OPEN_MACOS:+m}${CS193V_OPEN_WINDOWS:+w}"
out="$(unset CS193V_OPEN_MACOS CS193V_OPEN_WINDOWS; export WSL_DISTRO_NAME=Probe-Distro; launcher doctor)"
assert_contains "doctor:your-files-is-the-mount-read-back" "$dr_want" \
                "$(printf '%s\n' "$out" | grep -F "$(msg_of doctor.row.your-files)")"
# THE OPEN LINE IS PER PLATFORM, and only the arms this host can reach are asserted here: WSL gets
# File Explorer's route and Linux gets the path alone. A Mac is forced below, so that arm is
# reached from every host.
if [ "$dr_plat" = wsl ]; then
    assert_says "doctor:wsl-says-how-to-open-it" "${CS193V_OPEN_WINDOWS:-}" "$out"
else
    assert_says_not "doctor:only-wsl-gives-the-windows-route" "${CS193V_OPEN_WINDOWS:-}" "$out"
fi
if [ "$dr_plat" != macos ]; then
    assert_says_not "doctor:only-macos-gives-the-finder-route" "${CS193V_OPEN_MACOS:-}" "$out"
fi
# ...AND ON A MAC, where Finder opens the path as mounted and the route is Finder's alone. Under
# the made-up distro too (#504): the WSL arm returns the POSIX path when the distro is empty, so
# off WSL a doctor rendering through it would otherwise pass here.
shim_new
shim_fake_uname Darwin arm64
shim_set state exited
shim_set mounts_out /probe/mounted/projects
out="$(unset CS193V_OPEN_MACOS CS193V_OPEN_WINDOWS; export WSL_DISTRO_NAME=Probe-Distro; launcher doctor)"
assert_contains "doctor:macos-your-files-is-the-path-as-mounted" "/probe/mounted/projects" \
                "$(printf '%s\n' "$out" | grep -F "$(msg_of doctor.row.your-files)")"
assert_says     "doctor:macos-says-how-to-open-it"     "${CS193V_OPEN_MACOS:-}"   "$out"
assert_says_not "doctor:macos-gives-no-windows-route" "${CS193V_OPEN_WINDOWS:-}" "$out"
# AND NO MOUNT READS AS "?" (#500), not as the launcher's intent. A container with no bind at the
# projects destination -- made before the mount moved, or by a bare `podman run` -- is the one
# this row exists to report, and a row seeded from host_projects printed $WORKSPACE there as
# though it were mounted. Matched at the end of the row: "?" is the whole value, not a character
# somewhere in one.
shim_new
shim_set state exited
shim_set mounts_out ''
out="$(launcher doctor)"
assert_match "doctor:no-mount-reads-as-unknown" ' [?]$' \
             "$(printf '%s\n' "$out" | grep -F "$(msg_of doctor.row.your-files)")"

# The positive case, and the one that was broken. A container created from the current
# container.args must be reported as matching it. verb_doctor hashed IMAGE="" because it
# never resolved the image, while the launch path hashed the resolved dev image — so with an
# empty IMAGE=, which is how the repo shipped, doctor called EVERY container stale and sent
# people chasing a recreate prompt that never appears. The pin that made those two answers
# differ is gone and IMAGE is a constant now, so this asserts a property that has become
# structural — which is the right direction for it to move, not a reason to delete it.
shim_new
launcher >/dev/null 2>&1
out="$(launcher doctor)"
assert_says_key "doctor:reports-a-matching-config-as-matching" doctor.config.matches "$out"
# BY KEY, WHICH ALSO MAKES IT THE RIGHT ASSERTION. Quoted as "STALE" this matched the image
# recipe row as well, so a run whose recipe was stale and whose config matched would have failed
# here -- naming the config. doctor.config.stale is the row this case is about.
assert_says_not_key "doctor:does-not-cry-stale-when-config-matches" doctor.config.stale "$out"
# Whatever doctor says has to agree with what a real launch decides, or one of the two is
# lying to the student.
assert_says_not_key "doctor:agrees-with-the-launch-path" prompt.config-changed "$(launcher)"

# And drift must still be reported when it is real.
shim_new
launcher >/dev/null 2>&1
shim_set label_hash STALE
assert_says_key "doctor:reports-stale-config" doctor.config.stale "$(launcher doctor)"

# doctor is "the report to paste when asking for help", so it has to answer the first
# question staff will ask about behaviour they cannot reproduce. That question used to be
# "what digest are you on"; with the image built on the student's own machine the
# answerable form is which image, when it was built, and whether it still matches the
# course files. VERIFICATION.md §A.1 calls doctor untrustworthy if it lies here.
shim_new
launcher >/dev/null 2>&1
out="$(launcher doctor)"
# THE IMAGE TAG IS A VALUE, not prose -- and it carries $CS193V_INSTANCE's suffix, so it cannot
# be spelled out either. $TEST_IMAGE_DEFAULT is lib/assert.sh's mirror of what the launcher
# computes (assert.sh:24), which is the same reason $NAME exists beside it.
assert_says "doctor:names-the-image"      "$TEST_IMAGE_DEFAULT"    "$out"
# AND THE PROSE AROUND IT IS THE TAIL. doctor.image.built-here is "{{IMAGE}} (built here)", so
# msg_text stops before the first character of it and msg_text_tail is the whole of the rest.
assert_says_key_tail "doctor:says-it-was-built-here" doctor.image.built-here      "$out"
assert_says_key "doctor:dates-the-image"      doctor.row.image-built            "$out"
assert_says_key "doctor:reports-the-recipe"   doctor.row.image-recipe           "$out"

shim_new
launcher >/dev/null 2>&1
shim_set image_buildhash "0000deadbeefnotthecurrentrecipe"
# THE ROW IS SELECTED BY ITS OWN LABEL, read from the catalogue: `grep 'image recipe'` was a
# second copy of doctor.row.image-recipe, so rewording the label would have left this grepping
# for a row that no longer exists -- and an empty haystack with a `STALE` needle is a FAILURE
# that names the wrong cause. Both halves come out of messages.txt now.
assert_says_key "doctor:reports-a-stale-recipe" doctor.recipe.stale \
                "$(launcher doctor | grep -F "$(msg_of doctor.row.image-recipe)")"

# Nothing built yet: doctor must say so rather than printing a tag that does not exist,
# and must name the command that fixes it.
shim_new; shim_set image_exists no
out="$(launcher doctor)"
# doctor:says-how-to-build WAS HERE, quoting "--rebuild" out of this very message.
# doctor.image.not-built is "{{IMAGE}} — NOT BUILT; run ./cs193v --rebuild", so its tail carries
# both the diagnosis and the command and there is nothing left for a second assertion to add.
assert_says_key_tail "doctor:says-when-nothing-is-built" doctor.image.not-built "$out"

# ─── podman installed but not on PATH  (issue #121) ────────────────────────────
# The machine this describes is the ordinary state of the terminal window a macOS student
# ran the installer in: podman is installed, and PATH does not name it, because the .pkg
# announces /opt/podman/bin only in /etc/paths.d and nothing has read that in this shell.
#
# ITS OWN REPO COPY. $COPY is suite-wide and every case after this one uses it; these cases
# rewrite the launcher's PODMAN_PKG_ID, so mutating $COPY would hand a doctored launcher to
# the rest of the file.
#
# TMPDIR IS SPELLED OUT on every run below, because they bypass `launcher` and so do not get
# shim_new's redirection. Without it the tunnel's control socket and pidfile are named from
# the developer's REAL TMPDIR, and a --stop here reaches through the fake podman and takes
# down the developer's actual tunnel. See lib/podman-shim.sh's header.
PCOPY="$(repo_copy)"
# A package identifier that cannot possibly be installed on the machine running the suite. The
# shipped one is REAL on a maintainer's Mac, so a case that forgot to rewrite the launcher's copy
# would silently interrogate /opt/podman/bin and pass for the wrong reason.
PROBE_PKG_ID="com.example.cs193v-not-a-real-package"
# The needle for every refusal below, asserted before it is used: an empty one would make each
# of those assert_says vacuous forever -- a rewording of err.no-podman would then be a silent
# loss of coverage rather than a red test.
PROBE_REFUSAL="$(msg_of err.no-podman | sed -n '1p')"
if [ -n "$PROBE_REFUSAL" ]; then pass "probe:the-refusal-wording-was-readable"
else fail "probe:the-refusal-wording-was-readable" "msg_of err.no-podman came back empty"; fi
probe_launcher()    { PATH="$SHIM:$PFARM" TMPDIR="$SHIM/tmp" "$PCOPY/cs193v" "$@" 2>&1 </dev/null; }
probe_launcher_rc() { PATH="$SHIM:$PFARM" TMPDIR="$SHIM/tmp" "$PCOPY/cs193v" "$@" >/dev/null 2>&1 </dev/null; printf '%s' "$?"; }

# ── present, off PATH, and on a Mac: the launcher must find it ──
shim_new
shim_set version 5.7.0
shim_fake_uname Darwin arm64
POFF="$(shim_offpath_podman)"
PFARM="$(shim_toolfarm)"
shim_fake_pkgutil "$PROBE_PKG_ID" "$POFF"
edit_sub "$PCOPY/.private/files/cs193v-ui.sh" '^PODMAN_PKG_ID=.*' "PODMAN_PKG_ID=\"$PROBE_PKG_ID\""
# THE REWRITE IS ASSERTED, not assumed. edit_sub whose ERE matches nothing is a silent no-op
# (lib/sandbox.sh:721 records the same trap), and the consequence here is specific and nasty:
# on the maintainer's own Mac the shipped identifier is REAL, so a forgotten rewrite would
# quietly test /opt/podman/bin and pass for the wrong reason.
assert_eq "probe:the-launcher-copy-names-the-fake-package" "1" \
          "$(grep -c "^PODMAN_PKG_ID=\"$PROBE_PKG_ID\"\$" "$PCOPY/.private/files/cs193v-ui.sh")"
# AND IT IS STILL RUNNABLE. edit_sub rewrites through a temporary and used to drop the execute
# bit, which made every probe_launcher below exit 126 with "Permission denied" -- eighteen
# assertions failing for a reason that had nothing to do with what they test. lib/podman-shim.sh
# now seeds the temporary with `cp -p`; this is the tripwire for that.
assert_exec "probe:the-launcher-copy-is-still-executable" "$PCOPY/cs193v"
# BOTH HALVES OF THE FIXTURE, because either alone passes vacuously: a PATH with no podman is
# worthless if it also has no awk, and a PATH with a toolbox is worthless if podman is still on it.
assert_eq "probe:the-fixture-really-hides-podman" "" \
          "$(PATH="$SHIM:$PFARM" command -v podman)"
assert_ne "probe:the-fixture-still-has-a-toolbox" "" \
          "$(PATH="$SHIM:$PFARM" command -v awk)"

out="$(probe_launcher doctor)"
assert_contains "probe:doctor-finds-a-podman-that-is-not-on-PATH" "5.7.0"        "$out"
assert_contains "probe:doctor-names-the-podman-it-resolved"       "$POFF/podman" "$out"
# ONE ASSERTION, BY KEY. probe:doctor-explains-why quoted "/etc/paths.d" out of the second line
# of this same two-line message; doctor.podman.path-added is both lines, and drows gives each its
# own row, so the flattened needle covers the explanation as well as the diagnosis.
assert_says_key "probe:doctor-says-it-was-not-on-the-path" doctor.podman.path-added "$out"
assert_eq       "probe:doctor-still-exits-0" "0" "$(probe_launcher_rc doctor)"
# THE ANTI-VACUITY HALF. Everything above could be satisfied by a launcher that merely
# LOCATED podman; this asserts it EXECUTED it through the appended directory. --stop reaches
# `podman inspect` only after preflight has passed in full.
shim_clear_log
assert_says_not "probe:a-launch-does-not-die-with-no-podman" \
                "$PROBE_REFUSAL" "$(probe_launcher --stop)"
assert_ne "probe:the-repair-reaches-podmans-own-argv" "0" "$(shim_count '^inspect')"

# ── the same machine, but Linux: the launcher must NOT repair PATH ──
# The gate is the point. pkgutil on a Linux box is an unrelated tool, so a receipt-shaped
# answer from something of that name must not put a directory on a student's PATH. Note the
# fake pkgutil is left in place and WORKING -- what changes is only `uname`.
shim_new
shim_set version 5.7.0
shim_fake_uname Linux x86_64
POFF="$(shim_offpath_podman)"
PFARM="$(shim_toolfarm)"
shim_fake_pkgutil "$PROBE_PKG_ID" "$POFF"
assert_ne "probe:the-linux-fixture-still-answers-pkgutil" "" \
          "$(PATH="$SHIM:$PFARM" pkgutil --pkg-info "$PROBE_PKG_ID" 2>/dev/null)"
assert_says "probe:linux-does-not-repair-the-path" \
            "$PROBE_REFUSAL" "$(probe_launcher --stop)"
assert_eq   "probe:linux-refusal-exits-1" "1" "$(probe_launcher_rc --stop)"

# ── a normal PATH is left alone ──
# The control. It passes before the fix as well as after, and it is what proves the note above
# is reported because the repair FIRED rather than because doctor always prints it.
shim_new
shim_set version 5.7.0
shim_fake_uname Darwin arm64
PFARM="$(shim_toolfarm)"
out="$(probe_launcher doctor)"
assert_contains "probe:a-normal-PATH-still-reports-a-version" "5.7.0"         "$out"
assert_contains "probe:a-normal-PATH-names-the-shim-podman"   "$SHIM/podman"  "$out"
assert_says_not "probe:a-normal-PATH-is-left-alone" "NOT on your PATH" "$out"

# ── genuinely absent: the refusal must survive ──
# The second control. The receipt names a directory that exists and holds no podman, which is
# also the stale-receipt case: podman removed by hand leaves its receipt behind, and the
# probe's -f/-x tests are what refuse it.
shim_new
shim_set version 5.7.0
shim_fake_uname Darwin arm64
shim_offpath_podman >/dev/null
rm -f "$SHIM/offpath/podman"
PFARM="$(shim_toolfarm)"
shim_fake_pkgutil "$PROBE_PKG_ID" "$SHIM/offpath"
assert_eq "probe:the-absent-fixture-really-has-no-podman" "" \
          "$(PATH="$SHIM:$PFARM" command -v podman)"
assert_says "probe:an-absent-podman-still-refuses" \
            "$PROBE_REFUSAL" "$(probe_launcher --stop)"
assert_eq   "probe:that-refusal-exits-1" "1" "$(probe_launcher_rc --stop)"
assert_says_key "probe:doctor-says-podman-is-not-found" doctor.podman.not-found "$(probe_launcher doctor)"
assert_eq   "probe:doctor-with-no-podman-exits-1" "1" "$(probe_launcher_rc doctor)"
# AND THE --dev- VERBS STILL ANSWER. This is the behavioural half of the promise the dispatch
# comments make and 10-static.sh's assert_not_contains block states: these three read files and
# do string arithmetic, and must work on a machine with no podman anywhere.
for v in --dev-args --dev-tunnel --dev-print-command; do
    assert_eq "probe:$v-answers-with-no-podman-anywhere" "0" "$(probe_launcher_rc $v)"
done

# ─── terminal handling ─────────────────────────────────────────────────────────
# podman forces TERM=xterm and does not copy the client's value
# (containers/podman#25683), costing 256-colour support. But the image ships a limited
# terminfo set, so an exotic TERM cannot be forwarded verbatim or a full-screen editor
# fails to start. Whitelist, and fall back to a safe 256-colour entry.
# Driven through a pty: TERM is forwarded by open_shell, which now refuses without a
# terminal, so a piped launch never reaches the exec at all.
shim_new
TERM=xterm-256color launcher_pty >/dev/null 2>&1
assert_contains "term:known-term-forwarded" "TERM=xterm-256color" "$(shim_log)"
for exotic in kitty ghostty alacritty wezterm foot xterm-kitty; do
    shim_new
    TERM="$exotic" launcher_pty >/dev/null 2>&1
    assert_contains "term:$exotic-falls-back-to-256color" "TERM=xterm-256color" "$(shim_log)"
    assert_not_contains "term:$exotic-not-forwarded-verbatim" "TERM=$exotic" "$(shim_log)"
done
shim_new
TERM='' launcher_pty >/dev/null 2>&1
assert_contains "term:empty-term-gets-a-default" "TERM=xterm-256color" "$(shim_log)"

shim_new
out="$(NO_COLOR=1 launcher bogusverb)"
assert_not_match "no-color:emits-no-escapes" "$(printf '\033')" "$out"

# ─── opening a shell requires a terminal  (ERRORS.md B13) ──────────────────────
# `podman exec -it` allocates a pty, and a pty never delivers EOF the way a pipe does, so
# with a redirected stdin the container's `bash -l` used to wait forever and the launcher
# looked wedged with no output at all. It now refuses instead.
shim_new
out="$(launcher)"
# SIX ASSERTIONS BECOME ONE, and four of the six had nothing left to assert. They quoted
# "could not open a shell", "not being run from a terminal", "container is set up", "has been
# stopped again", "cs193v --rebuild" and "cs193v doctor" -- one phrase each out of one message
# -- and #219's rewording of err.needs-a-terminal removed the last four paragraphs outright.
# Whether the refusal should name the script-safe verbs is a question about the catalogue; what
# this suite can hold is that whatever the catalogue says is what a piped launch prints.
assert_says_key "noterm:refuses-without-a-terminal" err.needs-a-terminal "$out"
# AND NAMES NOTHING ELSE (#220). This used to end with `podman exec -it cs193v bash -lc
# 'your command here'`, asserted here as a third thing a script could use. Two objections
# retired it: the form was wrong for its own context -- `-it` asks for a tty inside advice
# about not having one -- and it was the last student-facing pointer at a raw shell, which is
# an environment the course neither documents nor supports. What is left is the two cs193v
# verbs above.
assert_says_not "noterm:points-at-no-raw-shell" "bash -l" "$out"
assert_eq   "noterm:exits-nonzero" "1" "$(launcher_rc)"
# It must refuse, not hang. A wall-clock check, since hanging was the original bug.
T0="$(date +%s)"; launcher >/dev/null 2>&1; T1="$(date +%s)"
if [ "$((T1 - T0))" -lt 30 ]; then pass "noterm:refuses-promptly-instead-of-hanging"
else fail "noterm:refuses-promptly-instead-of-hanging" "took $((T1 - T0))s"; fi
# The work done before the shell is still real and idempotent — the message promises this.
assert_eq "noterm:container-was-still-created" "1" "$(shim_count '^run ')"
# And no shell was attempted.
assert_eq "noterm:no-exec-attempted" "0" "$(shim_count '^exec -it')"
# With a terminal, the very same invocation must go on to open the shell.
#
# The landing point is cs193v-shell, not `bash -l`: it puts the student inside tmux and picks
# a session to attach to. The refusal message used to point scripts at `bash -l` as the path
# that does NOT go through tmux, and this comment used to say the two must not be conflated --
# #220 removed the pointer instead. A raw login shell has no title bar, no tab bar and none of
# the copy/paste work #122, #123 and #133 paid for, so it is not somewhere to send anybody; the
# message now names only `cs193v --rebuild` and `cs193v doctor`, and 10-static.sh asserts that
# no message names a raw shell at all.
shim_new
launcher_pty >/dev/null 2>&1
assert_contains "noterm:with-a-terminal-it-opens-a-shell" "cs193v-shell" "$(shim_log)"

# ─── the claim's terminal size is never degenerate  ────────────────────────────
# `tmux new-session -d` takes the size as -x/-y and the claim exec has no tty to read it from, so
# the launcher passes it in. A DIGITS-ONLY guard is not enough: a pty with nothing behind it --
# `script -q -c ... /dev/null`, which is exactly how this suite and 70-sighup.sh drive a launch --
# reports `0 0` from `stty size`. Both are numeric, so they pass a digit check, and tmux then
# refuses with "width too small": no session, cs193v-shell prints its fault box, the launch dies.
# Measured. Caught by the live tier, which costs five minutes; this costs none.
sz_bad=''
for kv in $(shim_log | do_tr ' ' '\n' | grep -E '^CS193V_(COLS|LINES)=' | sort -u); do
    sz_v="${kv#*=}"
    case "$sz_v" in ''|*[!0-9]*) sz_bad="$sz_bad $kv(non-numeric)" ; continue ;; esac
    case "${kv%%=*}" in
        CS193V_COLS)  [ "$sz_v" -ge 20 ] || sz_bad="$sz_bad $kv" ;;
        CS193V_LINES) [ "$sz_v" -ge 5 ]  || sz_bad="$sz_bad $kv" ;;
    esac
done
assert_eq "noterm:claim-never-passes-a-degenerate-size" "" "$sz_bad"

# The scriptable verbs must NOT be caught by the refusal — they are what the message tells
# people to use, so they have to work with a redirected stdin.
for v in --dev-print-command doctor --rebuild; do
    shim_new
    assert_says_not_key "noterm:verb-$v-still-works-piped" err.needs-a-terminal \
                    "$(launcher $v)"
done
shim_new
launcher --rebuild >/dev/null 2>&1
assert_eq "noterm:--rebuild-still-creates-a-container-piped" "1" "$(shim_count '^run ')"

# ─── warnings survive the shell being opened  (issue #19) ──────────────────────
# open_shell's last act is `exec podman exec -it ... cs193v-shell`, and cs193v-shell
# attaches tmux, which switches the terminal to its alternate screen — erasing everything
# printed before it. So every warning the launcher has was displayed and none of them was
# readable: the dev-image advisory, "the tunnel did not come up", "these ports are already
# in use". The launcher now stops for ENTER whenever it warned.
#
# The shim's launches warn with no arranging needed: the fake podman cannot serve an ssh
# tunnel, so the tunnel fails and warn.tunnel-failed is printed.
#
# This used to warn TWICE, the second being a dev-image advisory for an unpinned IMAGE.
# That warning is gone -- a locally built image is now the normal case, not a fault -- so
# the tunnel failure is the only warning left to hang this on. Any surviving warning would
# do; what is being tested is the ENTER gate, not which warning triggered it.
#
# exec_out makes the moment the container is opened visible in the transcript: it is what
# the fake prints for the final `podman exec -it`, and that is the only exec whose output
# is not captured or discarded by the launcher.
shim_new
shim_set exec_out "SHELL-OPENED"
out="$(launcher_tty '\nexit\n' | strip_ansi)"
assert_says_key "ack:a-warned-launch-asks-for-enter" prompt.acknowledge-warnings "$out"
# The warning itself has to still be on screen at that point — acknowledging a message you
# cannot see is no better than not being shown it.
assert_says_key "ack:the-warning-is-still-on-screen" warn.tunnel-failed "$out"
# ENTER goes on to open the shell rather than giving up.
assert_contains "ack:enter-then-opens-the-shell" "cs193v-shell" "$(shim_log)"
# And the prompt comes BEFORE the container is opened, not after it has already swallowed
# the screen. Line numbers from the transcript, so this asserts on order, not just presence.
# -F AND THE PROSE FROM THE CATALOGUE. grep -n needs a pattern and the prompt is prose, so a
# key-built needle has to go in as a fixed string -- prompt.acknowledge-warnings ends in a full
# stop today and the next rewording could put a bracket in it.
#
# ONE LINE OF IT (#509). The message holds a blank line, which grep -F reads as a pattern of its
# own that matches line 1 of anything, so this was always 1 and the order was never measured:
# with the shell opened BEFORE the prompt it still passed, p_ack=1 against a prompt on line 24.
p_ack="$(printf '%s\n' "$out" | grep -nF "$SIG_ACK" \
         | head -1 | cut -d: -f1)"
p_shell="$(printf '%s\n' "$out" | grep -n 'SHELL-OPENED' | head -1 | cut -d: -f1)"
if [ -n "$p_ack" ] && [ -n "$p_shell" ] && [ "$p_ack" -lt "$p_shell" ]; then
    pass "ack:prompt-comes-before-the-container-is-opened"
else
    fail "ack:prompt-comes-before-the-container-is-opened" \
         "prompt at line ${p_ack:-none}, shell opened at line ${p_shell:-none}:
$out"
fi

# It WAITS, rather than printing a prompt and carrying on regardless — which is the whole
# of the fix, and what an ordering check alone cannot tell apart. Driven with a terminal
# that stays open and says nothing, so nothing can be mistaken for an answer.
shim_new
shim_set exec_out "SHELL-OPENED"
launcher_pty_silent_start
# THE PROMPT, FROM THE CATALOGUE. launcher_pty_silent_wait greps the growing transcript for
# this, so it is the one needle here whose failure mode is a 30-second deadline rather than a red
# line -- which is the same hazard 20-messages.sh's sgflow:* block records for setup-git's pty
# gates, and the reason it must not be a quotation.
#
# ONE LINE OF IT, and then A WHILE (#509). The whole message used to go in, and its blank line
# matched the transcript's first byte, so the wait returned on "Entering..." and the count below
# ran before the launcher could have got anywhere: both passed with the prompt's `read` deleted.
# A matching line now proves the prompt was printed, and the fixed wait is what proves it is held.
if launcher_pty_silent_wait 30 "$SIG_ACK"; then
    pass "ack:prompt-reached-on-a-silent-terminal"
    # PROVING AN ABSENCE, so a fixed wait: a launcher that does not hold runs its exec at once.
    sleep 2
    assert_eq "ack:silence-does-not-open-the-shell" "0" "$(shim_count '^exec -it')"
else
    fail "ack:prompt-reached-on-a-silent-terminal" \
         "the launcher never asked, or exited without asking:
$(cat "$PTY_OUT" 2>/dev/null)"
    fail "ack:silence-does-not-open-the-shell" "no prompt was reached, so nothing was held"
fi
launcher_pty_silent_stop

# A launch with nothing to say must NOT stop for an acknowledgement. A pause on every
# single launch teaches a student to press ENTER without reading, which costs the fix its
# whole value — the prompt has to mean "there is something here".
#
# Two things are arranged so a shim launch has nothing to say: an ssh that succeeds, so the
# tunnel does not fail, and an image whose recipe label matches the files on disk, so the
# stale-recipe check has nothing to speak up about. A pinned IMAGE used to do that second job
# by skipping the check outright; there is no pin any more, so the image is BUILT, which is
# both how the label actually gets onto it and what a student's own machine does.
shim_new
shim_fake_ssh
shim_set exec_out "SHELL-OPENED"
launcher --rebuild --no-cache >/dev/null 2>&1
out="$(launcher_tty 'exit\n' | strip_ansi)"
# By KEY, and it had to change to keep meaning anything: this asserted on "NOTE:", the prefix of
# the dev-image advisory, which no longer exists anywhere in the launcher or messages.txt -- so it
# could not fail. The tunnel failure is the warning this arrangement actually suppresses.
assert_says_not_key "ack:a-quiet-launch-warns-about-nothing" warn.tunnel-failed "$out"
assert_says_not_key "ack:a-quiet-launch-does-not-stop" prompt.acknowledge-warnings "$out"
assert_contains "ack:a-quiet-launch-still-opens-the-shell" "SHELL-OPENED" "$out"

# Warning and prompting are separate: the verbs warn too, and they return to the student's
# own shell with their output intact, so stopping them would be a pause for nothing.
# Through a pty, or the acknowledgement would decline to prompt for want of a terminal and
# this would pass without asserting anything.
shim_new
out="$(launcher_tty '\n' --reset-tunnel | strip_ansi)"
assert_says_key "ack:a-verb-still-warns" warn.tunnel-reset-not-running "$out"
assert_says_not_key "ack:a-verb-does-not-stop-to-be-acknowledged" prompt.acknowledge-warnings "$out"

# ─── leaving says one thing, once (#220) ───────────────────────────────────────
# THE FAKE STANDS IN FOR tmux, and that is what makes this testable in the cheap lane at all.
# exec_out is what podman-fake prints for the final `podman exec -it ... --attach` -- the one
# exec whose output the launcher neither captures nor discards -- so setting it to `[exited]`
# reproduces, byte for byte, the only thing a real tmux client writes on its way out. The erase
# is a host-side row count and does not care who wrote the row, so a fake row is a fair test of
# it. 60-container.sh holds up the other half: that a real client really does write that line.
#
# ARRANGED QUIET, copying the recipe above -- a working ssh and a freshly built image -- so the
# ENTER gate does not eat the keystroke and no warning shares the screen with the line under test.
shim_new
shim_fake_ssh
shim_set exec_out '[exited]'
launcher --rebuild --no-cache >/dev/null 2>&1
raw="$(launcher_tty 'exit\n')"
screen="$(printf '%s' "$raw" | render_pty)"

# THE VACUITY GUARD, and every negative below leans on it. A shim launch that never reached the
# attach -- a refusal, a missing args file, a fake that stopped answering -- leaves a transcript
# with no `[exited]` anywhere in it, and would pass "the line is erased" while proving nothing
# whatsoever. So establish first that the line really was emitted.
assert_contains "exit:the-clients-line-was-really-emitted" "[exited]" "$raw"
# AND THAT IT IS GONE FROM THE SCREEN. Against render_pty, NEVER strip_ansi: strip_ansi deletes
# the cursor move and the carriage return while keeping the text, so `[exited]` survives it
# verbatim and this assertion would be red against a launcher doing exactly the right thing.
assert_not_contains "exit:the-clients-line-is-erased" "[exited]" "$screen"
# AND TOOK ONLY THAT ONE ROW, which the assertion above cannot tell you. The erase is
# `ESC[1A \r ESC[J`, and ESC[J clears to the end of the SCREEN -- so an erase aimed one row too
# HIGH still removes `[exited]` and quietly eats a row of real output instead. The negative
# above would stay green through that. status.entering is the row immediately above the client's
# line on a quiet launch, which makes its survival exactly a depth-of-one check.
#
# ESC[J is kept over ESC[K deliberately, and this is the assertion that pays for it: clearing to
# end of screen survives a `[exited]` that wrapped, where end-of-line would leave a fragment.
# The cost is that depth errors are invisible to the negative, so they are caught here instead.
assert_says_key "exit:the-erase-takes-only-that-one-row" status.entering "$screen"
# ONE LINE, and it is the last thing the student sees. Composed from both keys rather than
# asserted by either: `done.` on its own is four characters that will match a great deal of
# future prose, and the prefix on its own passes whether or not the row was ever finished.
assert_eq "exit:the-last-line-a-student-sees" \
          "$(msg_text status.exiting) $(msg_text status.exiting-done)" \
          "$(printf '%s\n' "$screen" | grep -vE '^[[:space:]]*$' | tail -1)"
# Said ONCE. Counted on the raw transcript, where a second print cannot hide underneath the
# first the way it can on a screen.
assert_eq "exit:the-exit-line-is-said-once" "1" \
          "$(printf '%s\n' "$raw" | grep -cF "$(msg_text status.exiting)")"
# And the older wording is gone from THIS path, which is what stop_container's --quiet is for.
# A closed window and a Ctrl-C in a session keep it (70-sighup.sh), and so does --stop, which
# lifecycle:stop-accepted-says-stopping covers; the rebuild paths no longer do (#285).
assert_says_not_key "exit:the-old-line-is-gone-on-the-clean-path" status.stopping "$screen"

# A TTY ON STDIN BUT NOT ON STDOUT, which is a shape a student reaches by running
# `./cs193v > log` from their terminal: open_shell's refusal reads stdin, so the attach happens,
# and the erase then must not write escapes into the file. Same guard and same failure as
# cursor:no-escape-sequences-when-piped -- a log sent to course staff full of ESC[1A.
#
# The redirect is inside the string ptyrun hands to `/bin/sh -c`, which is the only way to get
# these two fds pointing at different things through a pty. No shim_new: the quiet arrangement
# above is what this needs too.
printf 'exit\n' | PATH="$SHIM:$PATH" \
    do_script 120 "$(sh_quote "${LAUNCHER_DIR:-$REPO}/cs193v") > $(sh_quote "$SHIM/piped.out") 2>&1" \
    >/dev/null 2>&1
# THROUGH run_checker (#559): the pty's shell makes piped.out, so a missing one is a run that never
# happened, and the negative below would pass on it.
piped="$(run_checker cat "$SHIM/piped.out")"
assert_says     "exit:the-piped-run-still-exited"   "$(msg_text status.exiting)" "$piped"
assert_not_contains "exit:no-escapes-when-piped" "$(printf '\033')[1A" "$piped"

# ─── malformed args files ──────────────────────────────────────────────────────
shim_new
assert_says_key "args:missing-file-refused" err.no-args-file \
    "$(rm -f "$COPY/.config/container.args.bak"; mv "$COPY/.config/container.args" "$COPY/.config/container.args.bak"; \
       launcher; mv "$COPY/.config/container.args.bak" "$COPY/.config/container.args")"

# A container.args holding only comments leaves ARGS empty. Expanding an empty array under
# `set -u` is fatal on bash < 4.4 — every Mac — so this must produce our output, not a raw
# "ARGS[@]: unbound variable" from bash.
shim_new
cp "$COPY/.config/container.args" "$SHIM/ca.bak"
printf '# every line here is a comment\n# and nothing else\n' > "$COPY/.config/container.args"
out="$(launcher --dev-print-command)"
assert_not_contains "args:comment-only-no-unbound-variable" "unbound variable" "$out"
assert_not_contains "args:comment-only-no-bash-error"       "cs193v: line"     "$out"
assert_contains     "args:comment-only-still-prints-a-run-line" "podman run"   "$out"
out="$(launcher)"
assert_not_contains "args:comment-only-launch-no-bash-error" "unbound variable" "$out"
cp "$SHIM/ca.bak" "$COPY/.config/container.args"

# Blank lines, extra whitespace and inline comments must all be tolerated.
shim_new
cp "$COPY/.config/container.args" "$SHIM/ca.bak"
printf '\n   \n   --network=pasta   # trailing comment\n\n-e FOO=bar\n' \
    > "$COPY/.config/container.args"
line="$(launcher --dev-print-command)"
assert_contains "args:whitespace-tolerated" "--network=pasta" "$line"
assert_contains "args:second-flag-kept"     "-e FOO=bar"      "$line"
assert_not_contains "args:inline-comment-dropped" "trailing"  "$line"
cp "$SHIM/ca.bak" "$COPY/.config/container.args"

# ─── what a BUILD SHOWS a student  (issues #22, #23, #24) ──────────────────────
# The build is the longest thing this course asks a student's computer to do, and until
# now it reported itself entirely in podman's voice: every STEP line with the whole shell
# command in it, thousands of lines on a cold build, ending -- after `Setting up the course
# container...` -- with nothing at all. No indication it had worked.
#
# WHY NOTHING CAUGHT THIS. There was no coverage of the build's OUTPUT to miss it with. The
# shim tier asserted that the build verb calls `podman build` (shim_count '^build ') and the live
# tier asserted the image exists afterwards; both are about what the launcher DOES, and
# neither reads a line of what the student is shown. The fake podman helped hide it too --
# its `build` printed a single "Successfully tagged" line, so even a test that had looked at
# the output would have seen nothing resembling a real build. It emits real STEP lines now.
shim_new
shim_set state absent
COPY="$(repo_copy)"
LAUNCHER_DIR="$COPY"
out="$(launcher --rebuild --no-cache)"

# --- what it DOES, before what it shows ----------------------------------------
# These three moved here from the deleted --update tier, which is where they used to live.
# `--rebuild` is the only path to a new image now, so this is the only place they can live.
#
# The label is the load-bearing one: without it nothing downstream can tell a stale image from
# a current one — see ensure_container and doctor — and a bare `podman build` produces an
# image without it, which is exactly the hazard CLAUDE.md warns staff about.
assert_eq "build:builds"                  "1" "$(shim_count '^build ')"
assert_eq "build:creates-the-container"   "1" "$(shim_count '^run ')"
assert_contains "build:labels-the-recipe" "cs193v.buildhash=" "$(shim_log | grep '^build ')"

# --- #23: podman's own output must not be what the student reads ---------------
# The needle is the COMMAND TEXT, not the word STEP: it is the shell being echoed back --
# `RUN set -eux; apt-get install ...` -- that makes the real thing unreadable, and a
# progress line is entitled to say "step 12 of 23" in its own words.
assert_not_contains "build:no-raw-podman-commands" "apt-get install -y package-number" "$out"
assert_not_contains "build:no-raw-cache-lines"     "--> Using cache"                   "$out"
assert_says_not     "build:no-raw-commit-line"     "COMMIT localhost"                  "$out"

# ...but SOMETHING has to move, or this is just a four-minute silence with better manners.
# The last step must be reached: a progress display that stalls at 3/23 and then succeeds
# is worse than none, because it reads as a hang.
#
# Matched on the BAR, not on the bare count. "1/23" appears in podman's own `STEP 1/23:`
# line, so asserting that alone passes against the raw output this is meant to replace --
# which is exactly what it did when first written. The bracketed bar cannot.
assert_contains "build:draws-a-progress-bar"           "█"          "$out"
assert_match    "build:progress-starts-at-the-first-step" '\] +1/23'  "$out"
assert_match    "build:progress-reaches-the-last-step"    '\] +23/23' "$out"

# The prose that explains what is happening stays -- it is the only place a student is told
# this is normal and interruptible.
assert_says_key "build:still-explains-the-wait" status.building "$out"

# --- #22, then #285: it must say it worked, and say it in one row --------------
# THE SUCCESS BOX IS GONE (#285). It told the student to run ./cs193v, which contradicts the
# installer's own sign-off -- and since course-install.sh builds by calling --rebuild, both
# landed on the same screen, the wrong one first. What reports the outcome now is the meter's
# own closing row, pinned by build:finished-block-collapses-to-one-row and by
# build:creation-step-reports-done below.
#
# SO WHAT IS LEFT HERE IS THE REGRESSION GUARD, and it is about box ART rather than about prose:
# nothing the launcher draws on a successful build is boxed. A returning celebrate() reddens
# this whatever it is given to say, which a needle quoting the old message could not do.
assert_not_contains "build:nothing-is-boxed-after-a-successful-build" '┏' "$out"
# ...AND A RUN THAT BUILT DOES NOT ALSO SAY "Done." $BUILT gates status.rebuilt now, and
# rebuild:a-recreate-says-done is the other half. Both, because a gate asserted from one side
# can invert with nothing going red.
assert_says_not_key "build:a-build-does-not-also-say-done" status.rebuilt "$out"
# THE BARE require_python3 IS LOAD-BEARING, and #79 is why. box_problems answers with
# $CHECKER_DIED, which every assertion below refuses; `command -v python3` would not be enough,
# being satisfied by an interpreter that exists and cannot run a program -- measured, with a
# sabotaged python3 first on $PATH a guard written that way passed and the assertion went
# vacuous anyway. This runs one instead. It kept its place when the assertion it was written
# beside (build:success-box-is-closed) went with the box.
require_python3

# --- #24: the container-creation step must not go silent -----------------------
# `podman run` is given up to 180 seconds and, on a machine slow enough to need them, said
# nothing for all of them. The last line a student saw was "Setting up the course
# container..." -- which is exactly what an interrupted command looks like.
assert_says_key "build:creation-step-is-announced" status.creating "$out"
assert_says_key "build:creation-step-reports-done" status.created                           "$out"

# --- the staff path keeps the raw output ---------------------------------------
# CS193V_SETUP_RAW_LOG is the staff switch for podman's raw output. A progress bar is the wrong
# instrument for debugging a build that HANGS -- the one failure $BUILD_LOG cannot be read for
# afterwards -- and having the switch is what makes hiding the output from a student affordable.
#
# --no-cache, NOT `shim_set state absent`. An absent CONTAINER does not make the launcher build:
# podman-fake reports image_exists=yes and carries no buildhash, so the hash gate reads
# "unknown, do not nag" and --rebuild recreates without building. There would then be no raw
# output to find, and -- worse -- the negative assertion below would pass VACUOUSLY.
shim_new
shim_set state absent
out="$(CS193V_SETUP_RAW_LOG=1 launcher --rebuild --no-cache)"
assert_contains "build-raw:keeps-raw-podman-output" "apt-get install -y package-number" "$out"
# ...and the default does NOT, which is the half that protects the student. Asserted here
# rather than trusted, because an env var read at the wrong moment defaults the wrong way
# silently -- there is no error, just a wall of shell at a first-year student.
shim_new
shim_set state absent
out="$(launcher --rebuild --no-cache)"
# The anti-vacuity guard for the assertion below: status.building is printed by build_image on
# both output paths, so this proves a build really was attempted and the absence of podman's
# words is a choice rather than an absence of anything to hide.
assert_says_key "build-raw:default-still-built-something" status.building "$out"
assert_not_contains "build-raw:default-hides-raw-podman-output" \
                    "apt-get install -y package-number" "$out"

# --- a FAILED build must still be diagnosable ----------------------------------
# The consequence of #23 that is easy to miss. err.build-failed said "Podman's own output is
# on the screen above this box, ending at the step that failed" -- true only for as long as
# the raw output WAS on the screen. Hiding it without changing this makes the launcher lie
# to a student at the exact moment they are stuck, so the failing output has to come back
# INSIDE the box.
shim_new
shim_set state absent
shim_set build_rc 1
shim_set build_out 'STEP 6/23: RUN curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key
curl: (6) Could not resolve host: deb.nodesource.com
Error: building at STEP "RUN curl -fsSL https://deb.nodesource.com/...": exit status 6'
out="$(launcher --rebuild --no-cache 2>&1)"
assert_contains "build-failed:shows-the-failing-step"   "STEP 6/23"                     "$out"
assert_contains "build-failed:shows-podmans-diagnosis"  "Could not resolve host"        "$out"
# THE PARAGRAPH AFTER PODMAN'S OUTPUT, which is where err.build-failed puts what to do next.
# RENAMED from build-failed:says-it-is-safe-to-retry: that is what the paragraph used to say and
# #219's wording does not promise it, so the name now claims what the assertion checks -- that
# the remedy paragraph arrives, whatever it recommends.
assert_says_key_tail "build-failed:says-what-to-do-next" err.build-failed                "$out"
assert_says_not "build-failed:no-longer-claims-output-is-above" "on the screen above"   "$out"
assert_eq       "build-failed:exits-nonzero" "1" "$(launcher_rc --rebuild --no-cache)"

# --- the terminal case, which is the one a student is in ----------------------
# Everything above runs with stdout redirected, where both indicators deliberately fall
# back to plain lines. The redraw-in-place behaviour only exists on a pty, so it can only
# be seen from one -- and it is the whole point of #23 and #24.
shim_new
shim_set state absent
# A DELAY ON `run`, for the reason the block below spells out at length: the creation caption is
# drawn by the meter's animator at 10 Hz, and the fake podman's `run` returns in milliseconds.
# Until #38 the WAIT supplied that delay by accident -- the poll loop inside run_timeout noticed
# a finished child only on its next 100ms tick, so there was always a frame in which to draw the
# caption. With the wait exact, the label can now be written and cleared between two frames, and
# what was asserted here was the polling rather than the animation.
shim_set run_delay 0.3
raw="$(launcher_tty '' --rebuild --no-cache)"

# "One line that moves" means the bar is drawn AFTER a carriage return -- without that it
# would be 23 bars scrolling past, which is not obviously better than 23 STEP lines.
#
# Asserted as "some \r-delimited segment contains a bar" rather than by matching a literal
# "\r  [". The prefix is not the property: the meter now draws an animation frame between
# the margin and the bracket, so a literal needle pinned the layout rather than the
# behaviour and broke on a change that kept the behaviour intact.
redrawn() {                           # redrawn NEEDLE  <- transcript on stdin
    python3 -c '
import sys, re
raw = sys.stdin.buffer.read().decode("utf-8", "replace")
needle = sys.argv[1]
segs = [re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", s) for s in raw.split("\r")[1:]]
print("yes" if any(needle in s for s in segs) else "no")' "$1"
}
assert_eq "build:bar-redraws-in-place-on-a-terminal" "yes" \
          "$(printf '%s' "$raw" | redrawn '[█')"
# The creation step animates rather than sitting silent. One frame is enough to prove it is
# wired up -- against the fake podman `run` returns at once, and a real one is what makes it
# spin. The frame is drawn before the first poll for exactly this reason.
assert_eq "build:creation-step-animates-on-a-terminal" "yes" \
          "$(printf '%s' "$raw" | redrawn "$(msg_text status.creating)")"

# --- one line, and the setup step is part of it -------------------------------
# Asserted against the rendered SCREEN, not the byte stream. A \r-redrawn bar appears in the
# transcript once per step and on screen once, so counting occurrences in the raw bytes
# answers a different question from the one being asked here. See render_pty in lib.
#
# Both bugs below were shipped by the first version of the progress bar and neither was
# catchable by the assertions that came with it, because those all read the non-tty form --
# which has no \r, no overdrawing and therefore neither defect.
shim_new
shim_set state absent
# DELAYS ARE REQUIRED, not incidental. With every line available at once the download phase is
# over inside a millisecond, and creating the container returns instantly -- while the animator
# draws ten times a second. Both rows would then be asserted against a frame that may or may
# not have been drawn, which is a coin toss rather than a test.
shim_set build_delay 0.05
shim_set run_delay 0.3
# Real cold-build shape: podman pulls the base image before STEP 1 exists.
shim_set build_out 'Trying to pull docker.io/library/ubuntu:26.04...
Getting image source signatures
Copying blob sha256:aaaa
Copying blob sha256:bbbb
Copying config sha256:cccc
Writing manifest to image destination
STEP 1/3: FROM ubuntu:26.04
STEP 2/3: RUN apt-get install -y something
--> Using cache abcdef
STEP 3/3: LABEL x=y
COMMIT localhost/cs193v:local
Successfully tagged localhost/cs193v:local'
# Kept BOTH forms of one run: the rendered screen answers "what does the student end up
# looking at", the raw transcript answers "what was drawn in a single redraw". Neither
# question can be asked of the other's form.
raw="$(launcher_tty '' --rebuild --no-cache)"
screen="$(printf '%s' "$raw" | render_pty)"

# THE BLOCK IS TWO ROWS, and the step name has a row of its own directly under the bar. That
# reverses what this file used to assert, deliberately: once every step is named and a retry
# can be reported beside the bar, what the meter has to say no longer fits one line, and a
# line that wraps breaks \r redrawing outright -- the bar smears across two rows and never
# recovers, which is the failure the one-line form was always one long label away from.
#
# What must still hold is that the name belongs to the BLOCK: drawn in the same frame as the
# bar, on the row immediately below it, never stranded elsewhere on the screen.
#
# FRAMES ARE RECONSTRUCTED FROM THE TRANSCRIPT rather than read off the final screen, because
# a successful build collapses the block to its one finished line -- by the end there is no
# caption row left to look at.
# The caption is found by looking for the next segment that STARTS WITH A NEWLINE rather than
# by taking the one after the bar, and that is not fussiness: the pty is in cooked mode, so
# ONLCR turns the meter's \r\n into \r\r\n and leaves an empty segment between the two rows.
# Pinning the offset would make this assert something about the tty layer instead of about the
# launcher. The caption row is the one the line feed opens, whether or not it has any words in
# it -- an empty one is what "labels are switched off" looks like.
frame_pairs() {                       # transcript on stdin -> "BAR<TAB>CAPTION" per frame
    python3 -c '
import sys, re
raw = sys.stdin.buffer.read().decode("utf-8", "replace")
segs = [re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", s) for s in raw.split("\r")]
for i, s in enumerate(segs):
    if re.search(r"\]\s+\d+/\d+", s):
        cap = ""
        for t in segs[i + 1:i + 4]:
            if t.startswith("\n"):
                cap = t.strip(); break
        print(s.strip() + "\t" + cap)'
}
TAB="$(printf '\t')"
pairs="$(printf '%s' "$raw" | frame_pairs)"

# ISSUE 1. The download used to be a note printed with a trailing newline, which sent the
# bar's \r to the row below it and left the note stranded above a bar of its own. It is step 1
# of the meter now -- podman resolves FROM by pulling, and numbers that step 1 itself -- so it
# arrives with a bar and a name like every other step.
assert_match "build:download-is-step-one-with-a-bar" \
             "\] +1/[0-9]+$TAB""Downloading the base image" "$pairs"

bars="$(printf '%s\n' "$screen" | grep -c '\[█\|\[░' || true)"
assert_eq "build:exactly-one-progress-bar-on-screen" "1" "${bars:-0}"

# ISSUE 3. Creating the container is the slowest single step and was outside the meter, so
# the bar completed at 3/3 and the student then waited on an unmetered line. It counts as
# the n+1'th step now, and its name goes in the block like the rest.
assert_match "build:meter-counts-container-setup-as-a-step" '\] +4/4' "$screen"
# The count is not pinned here: the bar holds at the last step podman announced WHILE the
# container is being created and only completes when it returns, which is the honest reading of
# a step that is still running. What matters is that the name is in the block.
assert_match "build:setup-label-sits-in-the-meter-block" \
             "\] +[0-9]+/4$TAB""$(msg_text status.creating)" "$pairs"

# The finished block is ONE row: the caption is erased, the outcome takes the spinner's cell
# and the closing word moves up beside the bar. A student is not left looking at a spinner
# frame beside a build that has finished, which is what this did before.
assert_match "build:finished-block-collapses-to-one-row" \
             "✓ .*\] +4/4  $(msg_text status.created)" "$screen"
if printf '%s\n' "$screen" | grep -qxF "  $(msg_of status.creating)"; then
    fail "build:no-caption-row-survives-the-collapse" \
         "the caption row is still on the screen after the build finished:
$screen"
else
    pass "build:no-caption-row-survives-the-collapse"
fi


# --- ISSUE 2: something must move while a step is in progress ------------------
# The bar advances only when podman finishes a step, and the slow steps (Chromium,
# Playwright) hold one frame for minutes. A meter that sits perfectly still for that long
# reads as a hang, which is the thing the whole feature exists to prevent.
#
# NOT TESTABLE FROM THE NON-TTY FORM, and not testable from a build that finishes at once
# either -- with every line available immediately there is no interval during which a step
# is "in progress". build_delay makes podman dribble its output out so there is.
shim_new
shim_set state absent
shim_set build_delay 0.4
shim_set build_out 'STEP 1/2: FROM ubuntu:26.04
STEP 2/2: RUN something-slow
COMMIT localhost/cs193v:local
Successfully tagged localhost/cs193v:local'
raw="$(launcher_tty '' --rebuild --no-cache)"

# Braille, because the frames have to be distinguishable from each other at a glance and
# from the ASCII / - \ | spinner this replaced.
frames="$(printf '%s' "$raw" | python3 -c '
import sys
s = sys.stdin.buffer.read().decode("utf-8", "replace")
seen = []
for ch in s:
    if 0x2800 <= ord(ch) <= 0x28FF and ch not in seen:
        seen.append(ch)
print("".join(seen))')"
if [ -n "$frames" ]; then
    pass "build:animation-uses-braille-frames"
    record "build:frames-observed" "$frames"
else
    fail "build:animation-uses-braille-frames" "no U+2800-U+28FF glyph anywhere in the output"
fi

# The real assertion: it ADVANCES. One frame proves a character was printed; several
# distinct ones prove something is redrawing while podman is still working on a step.
nframes="$(printf '%s' "$frames" | python3 -c 'import sys; print(len(sys.stdin.read().strip()))')"
if [ "${nframes:-0}" -ge 3 ]; then
    pass "build:animation-advances-while-a-step-is-slow"
else
    fail "build:animation-advances-while-a-step-is-slow" \
         "only ${nframes:-0} distinct frame(s); a still meter is the failure being tested for"
fi

# And the ASCII spinner must be gone rather than merely unused -- a frame table left behind
# is what the next person copies.
assert_eq "build:no-ascii-spinner-frames-remain" "0" \
          "$(grep -c "ch='|'" "$REPO/cs193v" || true)"


# ─── the meter says what the build is DOING ────────────────────────────────────
# The side text used to be blank for the whole build: two labels existed, one for the download
# and one for creating the container, and between them a student watched a bar advance with no
# idea what it was working on. Every step is named now, from `####>` markers in the
# Containerfile, which the launcher parses because podman emits no comments and never re-runs
# a cached RUN.
#
# The fixture's STEP lines echo the REAL Containerfile's instructions, which is what makes the
# labels line up: the launcher checks each step's echoed text against what it parsed and
# switches labels off if they disagree. So this is also the test that the check does not
# misfire on a build that is telling the truth.
#
# ASSERTED ON THE PIPED FORM, deliberately, and this is the one place where that form is the
# better instrument. Piped output is one line per step, emitted BY the step -- so every step
# that podman announces is in it exactly once. The pty form is sampled by an animator running
# at a fixed rate, so which steps happen to be caught depends on how long each one took, and a
# label that is correct but held for 40ms would fail an assertion about a display that is
# working perfectly. Layout is what the pty form is for; content is what this is for.
shim_new
shim_set state absent
# podman's total is every parsed instruction plus the LABEL step it injects from our --label.
# DERIVED, not written down: 15-containerfile-parse.sh's literal is the canary for the count
# itself, and a copy here only meant a dozen lines to bump by hand for every new layer.
#
# A FUNCTION, because the hostile-folder block at the end stages the same build. It sets dev_steps
# and steps for the assertions after it, and parses from $COPY whatever LAUNCHER_DIR is: these are
# podman's lines for the recipe, which is the same in every copy.
stage_build_out() {
    dev_steps="$("$COPY/cs193v" --dev-steps)"
    steps=$(( $(printf '%s\n' "$dev_steps" | wc -l) + 1 ))
    { printf '%s\n' "$dev_steps" \
          | awk -F'\t' -v n="$steps" '{ printf "STEP %d/%d: %s\n", $1, n, $3 }'
      printf 'STEP %d/%d: LABEL "cs193v.buildhash"="deadbeef"\n' "$steps" "$steps"
      printf 'COMMIT localhost/cs193v:local\nSuccessfully tagged localhost/cs193v:local\n'
    } > "$SHIM/build_out"
}
stage_build_out
# --no-cache is what FORCES the build, and it is not decoration. --rebuild is the only verb that
# builds now, and it builds only when the recipe moved or the image is missing -- podman-fake
# reports image_exists=yes, so without this it would recreate the container and never call
# `podman build` at all, and every assertion below would pass vacuously against no output.
out="$(launcher --rebuild --no-cache)"

# Named steps, spread across the build rather than only at its ends. The count is podman's own
# here: the +1 for creating the container exists only where there is a meter to put it in.
assert_match "labels:names-the-node-step"      "\] +[0-9]+/$steps  Installing Node"           "$out"
assert_match "labels:names-the-chromium-step"  "\] +[0-9]+/$steps  Installing Chromium"       "$out"
assert_match "labels:names-the-vercel-step"    "\] +[0-9]+/$steps  Installing the Vercel CLI" "$out"
assert_match "labels:names-the-cloudflare-step" "\] +[0-9]+/$steps  Installing the Cloudflare CLI" "$out"
assert_match "labels:names-the-codex-step"     "\] +[0-9]+/$steps  Installing Codex"          "$out"
assert_match "labels:names-the-first-step"     "\] +1/$steps  Downloading the base image"     "$out"
# The tail of the file is ENV/USER/WORKDIR/ENTRYPOINT plus the LABEL podman synthesizes from
# our own --label flag. None of them has a marker of its own, and the last one has no line in
# the Containerfile at all, so all five inherit the closing marker rather than going blank.
assert_match "labels:tail-steps-inherit-the-closing-marker" "\] +$steps/$steps  Finishing up" "$out"
# EVERY step is named. The whole point is that the side text is never blank mid-build, so a
# step that reached the bar without a name is the regression to catch. A retry's marker may follow
# the count, and a frame with only that beside it is just as unnamed.
unnamed_frames() {                    # unnamed_frames OUT -> how many, out of $steps
    printf '%s\n' "$1" | grep -cE "\] +[0-9]+/$steps *(\(retrying: [0-9]+/[0-9]+\) *)?\$" || true
}
assert_eq "labels:no-step-is-left-unnamed" "0" "$(unnamed_frames "$out")"

# And on a terminal the same labels ride in the block, on the row under the bar. Layout only --
# see above for why the content assertions do not live here.
#
# One more than podman's total, for creating the container. The count the meter commits to comes
# from podman; the parse only supplies it before podman has spoken.
shim_set build_delay 0.05
raw="$(launcher_tty '' --rebuild --no-cache)"
pairs="$(printf '%s' "$raw" | frame_pairs)"
assert_match "labels:ride-in-the-block-on-a-terminal" \
             "\] +[0-9]+/$((steps + 1))$TAB""Installing " "$pairs"
assert_match "labels:total-counts-every-step" "\] +$((steps + 1))/$((steps + 1))" \
             "$(printf '%s' "$raw" | render_pty)"

# A step is never labelled with a guess. If podman echoes an instruction that is not the one
# the launcher parsed, its whole mapping is suspect -- so the labels stop rather than name the
# wrong step, and the build carries on. A missing label is unhelpful; a wrong one is a lie.
#
# The build log this asserts on is unambiguously the one THIS launch wrote, rather than whichever
# instance last built on this machine, because shim_new points the launcher's TMPDIR at $SHIM/tmp.
shim_new
shim_set state absent
shim_set build_out 'STEP 1/3: FROM something-the-containerfile-does-not-say
STEP 2/3: RUN neither-is-this
STEP 3/3: LABEL x=y
COMMIT localhost/cs193v:local
Successfully tagged localhost/cs193v:local'
raw="$(launcher_tty '' --rebuild --no-cache)"
screen="$(printf '%s' "$raw" | render_pty)"
pairs="$(printf '%s' "$raw" | frame_pairs)"
# BY KEY, against the meter's closing word rather than the success box #285 removed. Same claim:
# the mismatch switches the labels off and the build still finishes.
assert_says_key "mismatch:build-still-succeeds"  status.created     "$screen"
assert_match    "mismatch:bar-and-count-survive" '\] +4/4'          "$screen"
# No CONTAINERFILE label survives the mismatch. Two things deliberately still do, and naming
# them is the point of matching on the labels themselves rather than on "any caption":
#
#   * "Setting up the course container..." comes from messages.txt, not from the parse, so it
#     must keep working when the parsed labels are switched off;
#   * "Downloading the base image..." can appear BEFORE the first STEP line, because that is
#     the window in which podman has not said anything to contradict the parse yet. Showing a
#     name during the download at all requires trusting the parse until podman speaks, and it
#     stops the instant it does.
assert_not_match "mismatch:no-label-is-guessed" \
                 "$TAB""(Installing|Adding |Caching|Finishing|Creating the student)" "$pairs"
# ...and it is recorded where staff will find it, which is the log a stuck student is asked
# for. Not on the screen: on a terminal that belongs to the meter, and it is not something a
# student can act on.
notes="$(cat "$SHIM"/tmp/cs193v-build-*.log 2>/dev/null | grep -c 'not the instruction' || true)"
assert_ne "mismatch:recorded-in-the-build-log" "0" "${notes:-0}"
assert_says_not "mismatch:not-shown-to-the-student" "not the instruction" "$screen"


# ─── a retry is reported BESIDE the bar, not underneath it ─────────────────────
# What this replaces: three lines of yellow prose per attempt, printed under the meter, which
# scrolled the block up the screen and put a warning a student cannot act on in front of a
# build that then went on to succeed. STOP is the banner that means "stop"; a retry is not one.
#
# build_die_at fails the FIRST attempt only, after announcing the step that fails -- podman's
# own order, and the launcher depends on it: the step that failed is the last STEP line in the
# log, which is what it reads to hold the bar there.
#
# THE BUILD IS FORCED BY AN ABSENT IMAGE HERE, NOT BY --no-cache, and that is the one thing in
# this section that cannot be changed for tidiness. build_image sets tries=1 when it is handed
# --no-cache, because --no-cache throws away every cached layer and a retry would restart a
# twenty-minute build from zero -- so under --no-cache there is no second attempt, no retry, and
# `(retrying: 1/2)` can never be drawn. The assertions below would then fail for a reason that
# has nothing to do with the display they are about. An absent image forces the build and leaves
# tries=3 alone.
shim_new
shim_set state absent
shim_set image_exists no
shim_set build_steps 12
shim_set build_die_at 7
# THE DELAY IS WHAT MAKES THE MARKER CATCHABLE, and 0.15 was not enough. The marker is only in
# the state file from the start of the retry until the first step PAST the one that failed, and
# the cached steps ahead of it replay instantly -- so that window is one step's delay long, and
# at 0.15 it was a single frame out of twenty. That frame is missed whenever the machine is busy
# enough to stretch the animator's interval, which is exactly what running five suites at once
# does. Doubled, so the window spans three frames and the assertion is about the display rather
# than about the load average.
shim_set build_delay 0.3
raw="$(launcher_tty '' --rebuild)"
screen="$(printf '%s' "$raw" | render_pty)"
pairs="$(printf '%s' "$raw" | frame_pairs)"

assert_match "retry:marker-appears-beside-the-bar" '\(retrying: 1/2\)' "$pairs"
# RETRIES, not attempts: tries=3 means two of them, and a student who sees 2/2 has seen the
# last one rather than a budget with one still in hand.
assert_not_match "retry:marker-counts-retries-not-attempts" '\(retrying: [0-9]+/3\)' "$pairs"
assert_says_key "retry:build-still-succeeds" status.created "$screen"
# retry:no-yellow-prose-under-the-meter AND retry:no-retry-warning-text WERE HERE, searching
# the screen for "Trying again" and "did not finish". Neither string exists anywhere in this tree
# -- not in cs193v, not in any catalogue -- so neither assertion could fail on any input. What
# they were written to hold is that a retry is reported IN the meter rather than as prose beside
# it, and retry:marker-appears-beside-the-bar above asserts that directly, against the marker the
# meter really draws.

# THE BAR DOES NOT REWIND. A retried build re-runs from step 1 and replays every completed
# step from the layer cache in about a second; that work is done and on disk, so counting it
# again from zero would tell a student they had lost twenty minutes they had not lost.
steps="$(printf '%s' "$raw" | python3 -c '
import sys, re
raw = sys.stdin.buffer.read().decode("utf-8", "replace")
segs = [re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", s) for s in raw.split("\r")]
ns = [int(m.group(1)) for s in segs for m in [re.search(r"\]\s+(\d+)/", s)] if m]
print("monotonic" if all(b >= a for a, b in zip(ns, ns[1:])) else "rewound to %r" % (ns,))')"
assert_eq "retry:bar-never-goes-backwards" "monotonic" "$steps"

# And the marker goes once the step it describes has succeeded, so a build that recovered from
# one dropped connection does not carry the word "retrying" to its final frame.
assert_not_match "retry:marker-is-gone-by-the-end" 'retrying' "$screen"

# ─── the cursor does not strobe, and is always given back ──────────────────────
# The block redraws ten times a second and leaves the cursor wherever the last write ended --
# the bar row on one frame, the caption row on the next -- so a terminal that blinks its cursor
# flashes it between two positions. Invisible in a transcript, which is exactly why the first
# version of this shipped with it: every assertion in this file reads bytes, and the bytes were
# perfect. Found by someone running an install and looking at it.
#
# THE ASSERTION THAT MATTERS IS THE LAST ONE. Hiding the cursor is a nicety; failing to give it
# back leaves the student typing blind in that terminal afterwards, which is far worse than the
# strobe this fixes. So the test is not "does it hide" but "is the final cursor sequence in the
# whole transcript a SHOW", checked on success and on failure, since those exit by different
# routes -- meter_stop then a box, versus meter_stop then die.
cursor_last() {                       # transcript on stdin -> hidden | shown | none
    python3 -c '
import sys, re
raw = sys.stdin.buffer.read().decode("utf-8", "replace")
seq = re.findall(r"\x1b\[\?25([lh])", raw)
print("none" if not seq else ("hidden" if seq[-1] == "l" else "shown"))'
}

shim_new
shim_set state absent
shim_set build_steps 4
shim_set build_delay 0.1
raw="$(launcher_tty '' --rebuild --no-cache)"
assert_contains "cursor:hidden-while-the-meter-runs" "$(printf '\033')[?25l" "$raw"
assert_eq "cursor:restored-after-a-successful-build" "shown" "$(printf '%s' "$raw" | cursor_last)"

# Not a terminal -> nothing animates, so there is nothing to hide and no sequence to leak into
# a log file a student sends to staff.
out="$(launcher --rebuild --no-cache)"
assert_not_contains "cursor:no-escape-sequences-when-piped" "$(printf '\033')[?25" "$out"

shim_new
shim_set state absent
shim_set build_steps 6
shim_set build_rc 1
raw="$(launcher_tty '' --rebuild --no-cache)"
assert_eq "cursor:restored-when-the-build-fails" "shown" "$(printf '%s' "$raw" | cursor_last)"

# And the rendered screen must be free of them, or every other screen assertion in this file is
# reading cursor-control bytes as if they were something the student saw. render_pty strips
# private-mode sequences only because it was taught to; a class of [0-9;] alone does not.
screen="$(printf '%s' "$raw" | render_pty)"
assert_not_contains "cursor:sequences-do-not-reach-the-rendered-screen" "25l" "$screen"

# ─── a failed build stops where it stopped ─────────────────────────────────────
# The closing frame used to fill the bar to tot/tot regardless, so a student got a COMPLETED
# progress bar directly above the words "the course container could not be built".
shim_new
shim_set state absent
shim_set build_steps 6
shim_set build_rc 1
raw="$(launcher_tty '' --rebuild --no-cache)"
screen="$(printf '%s' "$raw" | render_pty)"
assert_match     "build-failed:marks-the-block-as-failed" '✗' "$screen"
assert_not_match "build-failed:bar-is-not-drawn-complete" '\] +7/7' "$screen"
assert_match     "build-failed:bar-stops-where-it-stopped" '✗ .*\] +6/7' "$screen"
assert_not_match "build-failed:no-spinner-frame-left-behind" '[⣾⣽⣻⢿⡿⣟⣯⣷] .*\] +6/7' "$screen"

# ─── the build's output box ────────────────────────────────────────────────────
# The block has a third element now: a dim box under the caption row holding the last eight lines
# podman printed. The meter was honest but SILENT -- a bar, a count and a step name, none of
# which change on a human timescale during the four minutes when apt, npm and Chromium are the
# ones doing the work.
#
# ASSERTED ON A MID-BUILD SCREEN, which needs its own helper: both endings take the box away, so
# the final screen -- the form every other screen assertion in this file reads -- cannot answer a
# single question about it. Frames end with ESC[J (see meter_draw), so the transcript can be cut
# at any frame boundary and replayed.
#
# WHICH FRAME, AND THIS PARAGRAPH USED TO ARGUE THE OTHER WAY. It said the frame to take was the
# one before the last ESC[J -- derived from the protocol "rather than by hunting for box art,
# which on the failure path would find the STOP box instead". The protocol does not in fact say
# how many frames follow the last boxed one (#56), and the objection it raised against searching
# for the box turned out to be answerable: the thing to search for is the TITLELESS lid, which no
# message box can produce. So the selection is content-derived now, and the reason the old
# argument gave for not doing that is what TAILBOX_LID is for.

# THE TITLELESS LID IS THIS BOX'S SIGNATURE, and it is what tells it apart from a message box on
# the same screen. box() draws a title straight after the corner -- "┏━━ STOP " on the failure
# path, and since #285 that is the only message box a build can leave; this one has no title, so
# a run of bars straight after the corner can only be this.
#
# DEFINED ABOVE render_pty_mid because that function now selects on it.
TAILBOX_LID='┏━━━━'

render_pty_mid() {                    # transcript on stdin -> the prefix through the last box frame
    run_checker python3 -c '
import sys
raw = sys.stdin.buffer.read()
mark = b"\x1b[J"
lid = sys.argv[1].encode("utf-8")
parts = raw.split(mark)
# THE LAST FRAME THAT ACTUALLY DREW THE BOX, found by looking for the lid rather than by counting
# back from the end. This was `parts[:-2]` -- "the frame before the last ESC[J" -- which is the
# boxed one only when EXACTLY ONE frame follows it, and how many follow is a matter of timing:
# meter_stop draws the closing frame, and anything that redraws between the last line of the build
# and that close adds another. So a shift of one in the trailing count changed WHICH box six
# assertions were reading, and the wrong answer is a correctly drawn box that is simply older --
# which is why nothing downstream can notice it. See the group below for what that group of tests
# does and does not claim about the flake #56 reports.
#
# parts[i] is the text between mark i-1 and mark i, so joining parts[:i+1] and re-adding the mark
# reproduces the transcript through the frame that ended at mark i. parts[-1] is left out of the
# search: it is whatever followed the final mark, and no mark terminates it.
boxed = [i for i, part in enumerate(parts[:-1]) if lid in part]
if boxed:
    keep = parts[:boxed[-1] + 1]
else:
    # NO FRAME DREW A BOX AT ALL, which is a real answer rather than a failure: three assertions
    # here run the launcher in a terminal too small for the box and need a mid-build screen to
    # show that it is absent. Fall back to the positional rule so those read what they always did.
    keep = parts[:-2] if len(parts) > 2 else parts[:1]
sys.stdout.buffer.write(mark.join(keep) + mark)' "$TAILBOX_LID"
}

# ─── render_pty_mid picks the frame by content, not by position (#56) ──────────
# The selector is the shared dependency of six assertions at three call sites, and it is worth
# testing directly because the thing it can get wrong is invisible in all six: it returns a
# perfectly drawn box that is simply an OLDER one, and every assertion then reads a screen that
# looks right and predates the line it was asked about.
#
# SYNTHETIC TRANSCRIPTS, not a launcher run. The bug is a function of how many frames follow the
# last boxed one, and that is exactly what a real run will not hold still -- #56 records ten
# iterations standalone, ten under four CPU burners and ten on main, all of which passed, against
# one failure inside a full suite run. So the count is supplied here instead of raced for.
#
# WHAT THIS DOES AND DOES NOT CLAIM. It settles the selector's contract: given a transcript, the
# frame it returns is the last one that drew a box, whatever follows it. It does NOT reproduce the
# observed flake, and should not be read as having done so -- #56 could not force that failure in
# thirty attempts, and its other candidate mechanism is a last boxed frame whose CONTENT lagged the
# log, which no choice of frame can repair. That half is what the `run_delay 0.3` at all three call
# sites is for. Two independent mitigations for one observation, because the observation is a
# single data point and only one of the two can be tested deterministically.
#
# Two rows per frame, redrawn in place the way meter_draw does it: up two, carriage return, write
# both rows again, then ESC[J. That is the smallest thing render_pty will model as a block being
# overdrawn, which is what makes "the newest frame wins on screen" true at all.
MID_J="$(printf '\033[J')"
mid_frame() {                         # mid_frame ROW2 -> one two-row frame, cursor back at the top
    printf '\033[2A\rbar\n%s\n' "$1"
}
# oldest first: the box exists for three frames but its CONTENT only changes on the third, which
# is the every-third-frame refresh that makes the off-by-one selectable in the first place.
mid_boxed="$(mid_frame "$TAILBOX_LID STALE-BOX")$MID_J$(mid_frame "$TAILBOX_LID STALE-BOX")$MID_J$(mid_frame "$TAILBOX_LID FRESH-BOX")"
mid_close="$(mid_frame 'CLOSED')"
mid_extra="$(mid_frame 'CREATING')"
# A TITLED box, standing for whatever message box follows the build -- STOP, since #285 took the
# success box away. Synthetic, so what matters about it is only that it is not TAILBOX_LID.
mid_tail='┏━━ STOP ━━┓'

mid_screen() { printf '%s' "$1" | render_pty_mid | render_pty; }

# ONE trailing frame -- the shape the positional rule assumed, and the one it got right. Kept as
# the control: a fix that broke this would be trading one off-by-one for another.
one="$(mid_screen "$mid_boxed$MID_J$mid_close$MID_J$mid_tail")"
assert_contains "mid:with-one-frame-after-the-box-the-fresh-box-is-picked" "FRESH-BOX" "$one"
assert_not_contains "mid:with-one-frame-after-the-box-no-stale-box-survives" "STALE-BOX" "$one"

# TWO trailing frames -- the shape that produced the observed failure. The extra frame is not
# hypothetical: #38 made container creation an unlabelled run_timeout call returning in ~10ms
# where the old poll loop took ~100ms, which removed about one animator frame of slack.
two="$(mid_screen "$mid_boxed$MID_J$mid_extra$MID_J$mid_close$MID_J$mid_tail")"
assert_contains "mid:with-two-frames-after-the-box-the-fresh-box-is-still-picked" "FRESH-BOX" "$two"
assert_not_contains "mid:the-selected-screen-is-not-a-later-frame" "CREATING" "$two"
assert_not_contains "mid:the-selected-screen-is-never-the-closing-frame" "CLOSED" "$two"
# THE SAME SCREEN EITHER WAY, which is the property that makes the six assertions downstream
# independent of timing rather than merely lucky.
assert_eq "mid:the-trailing-frame-count-does-not-change-the-answer" "$one" "$two"

# AND WHEN NOTHING DREW A BOX, the fallback still answers with a mid-build screen rather than
# with the last one: tailbox:absent-on-a-very-short-terminal and its two siblings assert that no
# box is there, and they can only mean it about a frame from DURING the build.
none="$(mid_screen "$(mid_frame 'EARLY')$MID_J$(mid_frame 'MIDDLE')$MID_J$mid_close$MID_J$mid_tail")"
assert_contains     "mid:with-no-box-anywhere-it-falls-back-to-a-mid-build-frame" "MIDDLE" "$none"
assert_not_contains "mid:the-fallback-does-not-reach-the-closing-frame" "CLOSED" "$none"
# A transcript with no ESC[J at all takes the len(parts) > 2 arm and must not crash or come back
# empty -- the piped launcher draws no meter, and that is the transcript it produces.
assert_contains "mid:a-transcript-with-no-frames-comes-back-whole" "NOFRAMES" \
                "$(printf 'NOFRAMES' | render_pty_mid)"

# A 300-column line, built without seq or printf tricks so it reads the same on a Mac.
tailbox_long='LONG:'
while [ "${#tailbox_long}" -lt 300 ]; do tailbox_long="${tailbox_long}0123456789"; done

# THE LAST LINE IS NEVER EMITTED: shim_set writes the value with no trailing newline and the fake
# podman reads it with `while read`, which drops a final unterminated line. "Successfully tagged"
# is the deliberate sacrifice, and it leaves COMMIT as the newest line on the screen.
#
# The eight rows the box should end up holding are, oldest first: the tab line, a BLANK row, the
# coloured line, the progress line, the unicode line, the long line, the marker and COMMIT.
#
# NO SYNTHETIC `cs193v:` LINE IN HERE, and that is the point rather than an omission. This fixture
# already provokes a REAL one -- its `STEP 1/3: FROM ubuntu:26.04` is not the instruction the
# launcher parsed, so the label check fires and build_note_fold appends the genuine note to the
# log while the meter is still running. That is the only way those lines ever occur: appended at
# the END, behind a blank line the note itself supplies. An inline one, which is what this had at
# first, cannot be told apart from a blank podman printed and so tested the wrong thing.
tailbox_out="$(printf '%s\n' \
    'STEP 1/3: FROM ubuntu:26.04' \
    'Trying to pull docker.io/library/ubuntu:26.04...' \
    'Copying blob sha256:aaaa' \
    'STEP 2/3: RUN apt-get install -y something' \
    'STEP 3/3: LABEL x=y' \
    "$(printf 'a\ttab\tseparated\tline')" \
    '' \
    "$(printf '\033[1;32m+ apt-get install -y nodejs\033[0m')" \
    "$(printf 'Downloading |###   | 30%% of 167.7 MiB\rDownloading |######| 100%% of 167.7 MiB')" \
    'unicode ✔ check and ─ dash' \
    "$tailbox_long" \
    'ZZTOPMARKER is the newest line of the build' \
    'COMMIT localhost/cs193v:local' \
    'Successfully tagged localhost/cs193v:local')"

shim_new
shim_set state absent
shim_set build_delay 0.05
shim_set run_delay 0.3
shim_set build_out "$tailbox_out"
raw="$(launcher_tty '' --rebuild --no-cache)"
mid="$(printf '%s' "$raw" | render_pty_mid | render_pty)"

assert_contains "tailbox:appears-during-the-build" "$TAILBOX_LID" "$mid"
assert_contains "tailbox:shows-the-newest-line" 'ZZTOPMARKER is the newest line' "$mid"
# A BLANK LINE GETS A ROW rather than being swallowed to save one, so that a row here and a line
# in $BUILD_LOG can still be counted against each other. The window is full in this fixture, so an
# all-spaces body row can only be the blank line rendered -- it cannot be padding.
blanks="$(printf '%s\n' "$mid" | grep -c '^  ┃ *┃$' || true)"
assert_eq "tailbox:blank-lines-get-a-row-of-their-own" "1" "${blanks:-0}"

# --- what the sanitiser has to survive ----------------------------------------
assert_contains     "tailbox:tabs-become-spaces" 'a tab separated line' "$mid"
assert_contains     "tailbox:colour-is-stripped-but-not-the-words" '+ apt-get install -y nodejs' "$mid"
# The half that catches getting the ORDER wrong: filter the non-ASCII first and the ESC goes
# while its parameters stay, leaving a literal "[1;32mdone" on the screen.
assert_not_contains "tailbox:no-escape-parameters-survive" '1;32m' "$mid"
assert_contains     "tailbox:progress-line-shows-its-last-segment" '100% of 167.7 MiB' "$mid"
assert_not_contains "tailbox:progress-line-drops-what-it-overwrote" '30% of 167.7 MiB' "$mid"
assert_contains     "tailbox:non-ascii-is-dropped-not-mangled" 'check and' "$mid"
assert_not_contains "tailbox:no-multibyte-reaches-the-box-body" '✔' "$mid"
# Cut rather than wrapped. A 300-column line that became two rows would push every row above it
# up the screen, once per refresh.
assert_contains     "tailbox:long-lines-are-cut" '…' "$mid"

# --- what must not be in it ---------------------------------------------------
# The REAL note this fixture provokes, not a stand-in for one. It is the launcher talking about
# its own parse, addressed to staff, and it reaches them through the log either way.
assert_not_contains "tailbox:staff-notes-are-not-shown" \
                    'is not the instruction the launcher parsed' "$mid"
assert_not_contains "tailbox:staff-notes-leave-no-cs193v-prefix" 'cs193v: ' "$mid"
# AND NOT THE BLANK LINE THE NOTE BRINGS WITH IT. That newline is deliberate -- podman does not
# always terminate its last line, so without it the note would be glued onto podman output in the
# log staff read -- but it belongs to our text. Left in, it is the NEWEST line by the time
# build_note_fold has run, so the box would end on a blank row and give up a row of real content on
# every build where the check fires. Pinned by the row count above being 1 rather than 2.

# --- podman's own words, hashes included --------------------------------------
# COMMIT IDS STAY, and this is pinned rather than left to chance. They are 22 of the 134 lines of
# a warm build and keeping them costs half the window -- eight rows reach back to STEP 22 instead
# of STEP 19 -- but the box is a window onto what podman said rather than an edited version of it,
# and a student reading a line out to staff has to be able to find it in the log.
#
# BOTH SHAPES, because podman prints them two ways: "--> <hash>" between steps, and the finished
# image id on a line of its own at the end. A filter that came back would most likely come back
# knowing only about the arrow, which is exactly how the first version of this went.
#
# Its own fixture: the window in the one above is eight rows and already has eight things to say.
shim_new
shim_set state absent
shim_set build_delay 0.05
# A DELAY ON `run`, so the box this reads is one drawn from the COMPLETE log. render_pty_mid
# takes the frame before the last ESC[J, which assumes exactly one trailing frame after the last
# boxed one -- and how many the creation step produces is a matter of timing. Seven lines 50ms
# apart is barely one box refresh (the box redraws every third frame), so an off-by-one there
# selects a box drawn before podman printed the image id. Holding `run` open for 0.3s guarantees
# several complete box frames instead of exactly one, whichever frame is picked. Until #38 the
# poll loop inside run_timeout supplied that slack by accident: with a meter running the creation
# step is an UNLABELLED run_timeout call, so it now returns in ~10ms rather than ~100ms.
shim_set run_delay 0.3
shim_set build_out "$(printf '%s\n' \
    'STEP 1/2: FROM ubuntu:26.04' \
    'STEP 2/2: LABEL x=y' \
    '--> Using cache abcdef123456' \
    '--> 67c2a5fbf5f5' \
    'COMMIT localhost/cs193v:local' \
    'c78dcba8632d226f7d460bd4a70a14f856f5889dd0f5a490fcb686ea4e53462b' \
    'Successfully tagged localhost/cs193v:local')"
hashes="$(printf '%s' "$(launcher_tty '' --rebuild --no-cache)" | render_pty_mid | render_pty)"
assert_contains "tailbox:shows-podmans-short-commit-ids" '--> 67c2a5fbf5f5' "$hashes"
assert_contains "tailbox:shows-podmans-image-id" 'c78dcba8632d226f7d460bd4' "$hashes"
# On a warm build and during a retry's cache replay these are ALL there is, and they are what
# explains the bar racing back up to the step that failed.
assert_contains "tailbox:shows-cache-lines" '--> Using cache abcdef123456' "$hashes"

# --- it is a box, and it is part of the block ---------------------------------
# Eight rows whatever the log held, which is what keeps the two rows above it still.
rows="$(printf '%s\n' "$mid" | grep -c '^  ┃' || true)"
assert_eq "tailbox:is-eight-rows" "8" "${rows:-0}"
# One box, not one per frame: the block is redrawn in place, and this is the assertion that
# render_pty's ESC[nA and ESC[J modelling exists to make meaningful.
lids="$(printf '%s\n' "$mid" | grep -c '┏' || true)"
assert_eq "tailbox:exactly-one-box-on-screen" "1" "${lids:-0}"
assert_eq "tailbox:rows-line-up" "" "$(printf '%s\n' "$mid" | box_problems)"
# Two rows under the bar, with the caption row between them -- one block, not a box that happens
# to be somewhere on the same screen.
gap="$(printf '%s\n' "$mid" | awk '/\] +[0-9]+\/[0-9]+/ { bar = NR } /┏/ { lid = NR } END { print (bar && lid) ? lid - bar : "nothing found" }')"
assert_eq "tailbox:lid-sits-two-rows-under-the-bar" "2" "$gap"

# --- both endings take it away ------------------------------------------------
screen="$(printf '%s' "$raw" | render_pty)"
assert_not_contains "tailbox:gone-after-a-successful-build" "$TAILBOX_LID" "$screen"
assert_not_contains "tailbox:no-build-output-survives-the-collapse" 'ZZTOPMARKER' "$screen"
# NO BOX IS LEFT AT ALL since #285, so what these two used to pin -- that the ESC[J which erased
# eight rows stopped at the right one -- is asserted against the row BELOW the erase instead of
# against the box that used to follow it. box_problems cannot do that half any more: it reports
# "no complete box found" as a problem, so on this screen it would fail rather than answer.
assert_not_contains "tailbox:nothing-boxed-survives-a-successful-build" '┏' "$screen"
assert_match "tailbox:the-erase-stops-at-the-finished-row" \
             "✓ .*\] +[0-9]+/[0-9]+  $(msg_text status.created)" "$screen"

shim_new
shim_set state absent
shim_set build_delay 0.05
shim_set build_out "$tailbox_out"
shim_set build_rc 1
raw="$(launcher_tty '' --rebuild --no-cache)"
screen="$(printf '%s' "$raw" | render_pty)"
assert_not_contains "tailbox:gone-when-the-build-fails" "$TAILBOX_LID" "$screen"
assert_eq "tailbox:stop-box-is-intact" "" "$(printf '%s\n' "$screen" | box_problems)"
# AND THE FAILING LINES ARE STILL REPORTED. Taking the live box away on the failure path is only
# affordable because err.build-failed carries the tail of the log inside the STOP box -- wrapped
# rather than cut, and with the rest of the log behind it. If that ever stopped being true, this
# change would have removed the diagnosis rather than a duplicate of it.
assert_contains "tailbox:failing-lines-are-still-reported-in-the-stop-box" \
                'ZZTOPMARKER' "$screen"

# --- not a terminal, no box ---------------------------------------------------
# The piped form is what staff ask a student to send. A \r-redrawn box in it would be unreadable,
# and podman's raw voice is what issue #23 took out of it in the first place.
#
# A FRESH SHIM, and that is not tidiness: reusing the one above leaves build_rc at 1, the build
# fails, and err.build-failed then carries the tail of the log -- podman output, legitimately, in
# the STOP box. The assertion below would fail against a launcher that was behaving perfectly.
shim_new
shim_set state absent
shim_set build_out "$tailbox_out"
out="$(launcher --rebuild --no-cache)"
assert_not_contains "tailbox:not-drawn-when-piped" "$TAILBOX_LID" "$out"
assert_not_contains "tailbox:no-build-output-when-piped" 'ZZTOPMARKER' "$out"

# --- terminals too small for it ------------------------------------------------
# THE SIZE COMES FROM meter_fit's FALLBACK CHAIN, driven by a tput that fails. script starts its
# pty with no window size at all -- `stty size` reports 0 0 -- so tput answers from terminfo and
# every other test here silently gets 80x24. Breaking tput moves the answer to $LINES/$COLUMNS,
# which is the documented fallback and the only lever that works the same way on a Mac.
tailbox_at() {                        # tailbox_at ROWS COLS -> the mid-build screen
    shim_new
    shim_set state absent
    shim_set build_delay 0.05
    # THE THIRD CALL SITE, and until #56 the only one of the three without this. The selector above
    # no longer counts frames from the end, so a shift in the trailing count cannot move which box
    # is read -- but a build shorter than one box refresh can still produce NO complete box frame
    # at all, and then there is nothing for a content-derived selector to find and the fallback
    # returns a boxless screen. shrinks-to-fit-a-short-terminal asserts a row COUNT, so that would
    # read as 0 rows rather than as the wrong box. Cheap, and it makes all three sites agree.
    shim_set run_delay 0.3
    shim_set build_out "$tailbox_out"
    printf '#!/bin/sh\nexit 1\n' > "$SHIM/tput"
    chmod +x "$SHIM/tput"
    export LINES="$1" COLUMNS="$2"
    # Declared and assigned separately (SC2155): `local t="$(...)"` makes the local's own status
    # the command's, so a launcher that died would read as a success with empty output.
    local t
    t="$(launcher_tty '' --rebuild --no-cache)"
    unset LINES COLUMNS
    printf '%s' "$t" | render_pty_mid | render_pty
}

# 14 rows leaves room for six, not eight: the block stays half the screen rather than all of it.
mid="$(tailbox_at 14 80)"
rows="$(printf '%s\n' "$mid" | grep -c '^  ┃' || true)"
assert_eq "tailbox:shrinks-to-fit-a-short-terminal" "6" "${rows:-0}"

# Below four rows it goes entirely, and what is left is exactly the two-row block that shipped
# before it existed -- not a broken box, and not a block that has eaten the whole screen.
mid="$(tailbox_at 10 80)"
assert_not_contains "tailbox:absent-on-a-very-short-terminal" "$TAILBOX_LID" "$mid"
assert_match        "tailbox:bar-survives-a-very-short-terminal" '\] +[0-9]+/[0-9]+' "$mid"

# Same at the other edge: under 44 columns there is no text field worth drawing walls around.
mid="$(tailbox_at 24 46)"
assert_not_contains "tailbox:absent-on-a-narrow-terminal" "$TAILBOX_LID" "$mid"
assert_match        "tailbox:bar-survives-a-narrow-terminal" '\] +[0-9]+/[0-9]+' "$mid"

# ─── a podman that WARNS and still succeeds  (#171) ────────────────────────────
# run_timeout merges the command's stderr into RT_OUT, so a podman that warns and exits 0 puts
# a warning line AHEAD of the answer every read is looking for. This is not exotic: one
# unrecognised key in storage.conf does it to every call, measured on podman 5.8.4, and
# `--log-level=error` does NOT suppress it -- the line comes from the storage-config loader.
#
# The worst manifestation is not one of the eleven sites the issue lists. preflight compares the
# rootless answer to the string `true`, so a warning ahead of it refuses the machine as
# "rootful" -- a message that says it is "not something to work around" and names no fix.
WARNLINE='time="2026-09-06T23:18:58-07:00" level=warning msg="Failed to decode the keys [\"storage.bogus\"] from \"/etc/containers/storage.conf\""'

shim_new
shim_set state exited
shim_set label_dir "$COPY"
shim_set info_stderr "$WARNLINE"
out="$(launcher --stop)"
assert_says_not_key "warned-podman:not-refused-as-rootful" err.rootful "$out"
assert_says_key     "warned-podman:gets-on-with-the-job"   status.already-stopped "$out"

# The whole way through a launch, with both reads noisy. It ends at err.needs-a-terminal because
# `launcher` has no tty -- and reaching THAT refusal is the assertion: it is the last thing
# open_shell does, so nothing on the way there refused first.
shim_new
launcher >/dev/null 2>&1                # let it create the container, so the labels are real
HASH="$(current_hash)"
shim_set state exited
shim_set label_dir "$COPY"
shim_set label_hash "$HASH"
shim_set info_stderr "$WARNLINE"
shim_set inspect_stderr "$WARNLINE"
shim_clear_log
out="$(launcher)"
assert_says_not_key "warned-podman:not-refused-as-rootful-on-a-launch" err.rootful "$out"
assert_says_not_key "warned-podman:not-a-foreign-directory" err.other-directory "$out"
assert_says_not_key "warned-podman:no-spurious-recreate-prompt" prompt.config-changed "$out"
assert_says_key     "warned-podman:reaches-the-shell"       err.needs-a-terminal "$out"
assert_eq           "warned-podman:recreates-nothing" "0" "$(shim_count '^rm ')"

# doctor is the report a student is told to paste, so a warning reaching it is a warning reaching
# staff -- in six fields at once, measured. And its config line read the same label as
# ensure_container and drew the OPPOSITE conclusion: "STALE -- accept the recreate prompt", for a
# prompt the launch path does not show. That is ERRORS.md B14 arriving a second way.
shim_new
launcher >/dev/null 2>&1
shim_set state exited
shim_set label_dir "$COPY"
shim_set label_hash "$(current_hash)"
shim_set info_stderr "$WARNLINE"
shim_set inspect_stderr "$WARNLINE"
out="$(launcher doctor)"
assert_not_contains "warned-podman:doctor-does-not-quote-the-warning" "level=warning" "$out"
assert_not_contains "warned-podman:doctor-does-not-cry-stale" "accept the recreate prompt" "$out"

# ─── a read that FAILED, told apart from an answer  (#171) ─────────────────────
# `podman inspect` exits 125 for BOTH "no such container" and "cannot reach podman", so a failed
# read used to mean `absent` -- and six sites gated an action on it. `podman container exists`
# breaks the tie in a status alone: 0 present, 1 absent, 125 podman itself.
#
# The container here IS running and the query fails, which is #140's macOS observation. Believing
# it absent, the launcher tries to create one, and podman's answer to that is the message a
# student reads as "you already have a session open in another window".
shim_new
launcher >/dev/null 2>&1
shim_set state running
shim_set label_dir "$COPY"
shim_set inspect_rc 125
shim_set run_rc 125
shim_set run_err 'Error: creating container storage: the container name "cs193v" is already in use by 15bb56cdbb36.'
shim_clear_log
out="$(launcher)"
assert_says_key     "query-failed:says-podman-could-not-be-reached" err.podman-unreachable "$out"
# AND WHAT TO DO ABOUT IT. err.podman-unreachable is a head since #495 split the instruction into
# its own key, and this site went on printing the head alone (#495 review).
assert_says_key     "query-failed:says-what-to-do"                  err.podman-unreachable.fix "$out"
assert_says_not_key "query-failed:not-reported-as-a-live-session"   err.session-in-use "$out"
assert_eq "query-failed:creates-nothing" "0" "$(shim_count '^run ')"
# THE ONE WITH TEETH. Believing the container absent, ensure_container's tail runs `podman start`,
# and on failure removes and recreates -- `podman rm -f` on a container that may be perfectly
# fine, and which somebody may be working in.
assert_eq "query-failed:removes-nothing" "0" "$(shim_count '^rm ')"

# THE SAME FAULT ONE READ LATER, in refuse_if_foreign_dir: the state answered, and the folder label
# did not. Same key and the same instruction, because it is the same fault -- and this read had no
# case at all until the head was found printed alone here too (#495 review).
shim_new
launcher >/dev/null 2>&1
shim_set state running
shim_set label_dir "$COPY"
shim_set dir_label_rc 125
shim_clear_log
out="$(launcher)"
assert_says_key "label-failed:says-podman-could-not-be-reached" err.podman-unreachable "$out"
assert_says_key "label-failed:says-what-to-do"                  err.podman-unreachable.fix "$out"
assert_eq       "label-failed:opens-no-shell"                   "0" "$(shim_count '^exec ')"

# --stop is the escape hatch the refusals name, and it must not answer "there is nothing to stop"
# when what it means is "I could not tell". This is the case a slept Mac produces, which is the
# case --stop exists for.
shim_new
launcher >/dev/null 2>&1
shim_set state running
shim_set inspect_rc 125
shim_clear_log
out="$(launcher --stop)"
assert_says_not_key "query-failed:stop-does-not-claim-there-is-nothing-to-stop" \
                    status.already-stopped "$out"
shim_new
launcher >/dev/null 2>&1
shim_set state running
shim_set inspect_rc 125
shim_clear_log
launcher_tty '\033[B\n' --stop >/dev/null 2>&1
assert_eq "query-failed:stop-accepted-still-stops" "exited" "$(shim_state)"

# --reset-tunnel has already torn the tunnel down by the time it reads the state, so bailing out
# leaves the student with no tunnel at all and a message about a container.
shim_new
launcher >/dev/null 2>&1
shim_set state running
shim_set inspect_rc 125
shim_clear_log
out="$(launcher --reset-tunnel)"
assert_says_not_key "query-failed:reset-tunnel-does-not-claim-no-container" \
                    warn.tunnel-reset-not-running "$out"

# doctor must report what it does not know rather than reporting health.
shim_new
launcher >/dev/null 2>&1
shim_set state running
shim_set label_dir "$COPY"
shim_set inspect_rc 125
out="$(launcher doctor)"
assert_says_not "query-failed:doctor-does-not-report-absent" \
                "$(msg_of doctor.row.container) absent" "$out"
assert_says_key  "query-failed:doctor-says-it-could-not-tell" doctor.container.unreadable "$out"

# --rebuild ACTS on an unreadable read rather than refusing, and that is deliberate. The state
# that makes `inspect` fail while the container is there is a damaged entry, and remove-and-
# recreate is its cure; refusing here would close the last exit, because --stop reports success
# either way and the bare launch refuses. A GUARD, green before this change and after it.
shim_new
launcher >/dev/null 2>&1
shim_set state running
shim_set inspect_rc 125
shim_clear_log
out="$(launcher --rebuild)"
assert_says_not_key "query-failed:rebuild-is-not-refused" err.session-in-use "$out"
if [ "$(shim_count '^rm ')" -ge 1 ]; then pass "query-failed:rebuild-still-recreates"
else fail "query-failed:rebuild-still-recreates" "no 'rm' in the log: $(shim_log | do_tr '\n' '|')"; fi

# ─── the rootless read is a THREE-WAY  (#171 review) ───────────────────────────
# `[ "$RT_OUT" != "true" ]` calls every answer that is not the literal `true` "rootful", and
# err.rootful is the one refusal in the catalogue that names no fix -- "not something to work
# around", contact staff. RT_BARE removed one way for that line to be wrong; it did not change
# what the line MEANS, so the failure was narrowed rather than closed. Read three ways it says
# only what it knows.
#
# THROUGH A LAUNCH, NOT THROUGH doctor: doctor deliberately does not call preflight, so
# err.rootful is unreachable that way whatever the read answers, and a guard asserting its
# absence there would pass with this whole block deleted.
shim_new
shim_set rootless true
assert_says_not_key "rootless:true-still-passes" err.rootful "$(launcher)"

shim_new
shim_set rootless false
assert_says_key "rootless:false-is-still-rootful" err.rootful "$(launcher)"

# NEITHER OF THE TWO, which is every answer the old line silently reported as rootful.
shim_new
shim_set rootless 'not-a-boolean'
out="$(launcher)"
assert_says_not_key "rootless:unreadable-is-not-called-rootful" err.rootful "$out"
assert_says_key     "rootless:unreadable-says-so" err.rootless-unreadable "$out"

# EMPTY GETS ITS OWN LINE, because it is the value likeliest to arrive by accident -- a template
# that resolved to nothing, a wrapper on PATH that answers nothing -- and the one the reviewer
# named. It must not read as "rootful" either.
shim_new
shim_set rootless ''
out="$(launcher)"
assert_says_not_key "rootless:empty-is-not-called-rootful" err.rootful "$out"
assert_says_key     "rootless:empty-says-so" err.rootless-unreadable "$out"

# ─── the refusal keeps the evidence  (#171 review) ─────────────────────────────
# RT_BARE's `2>/dev/null` discarded the one line that explains a residual refusal, and the
# trigger erases itself: the population case is the boot's first podman call, and the machine
# answers cleanly again minutes later. So the student gets a dead end and staff get nothing.
# err.create-failed's `OUT=` is the house precedent for quoting podman into a refusal.
shim_new
shim_set rootless 'not-a-boolean'
shim_set info_stderr "$WARNLINE"
out="$(launcher)"
assert_contains "rootless:unreadable-refusal-quotes-podman" "level=warning" "$out"

# THE SAME READ FAILING OUTRIGHT, which is the other half of it and the likelier half: a podman
# still doing its post-boot store fix-ups can exit non-zero, and the stderr saying why is the
# whole diagnosis.
shim_new
shim_set info_rc 125
shim_set info_stderr "$WARNLINE"
out="$(launcher)"
assert_says_key "rootless:unreachable-still-refuses"    err.podman-unreachable "$out"
assert_contains "rootless:unreachable-quotes-podman"    "level=warning" "$out"

# AND SAYS NOTHING EXTRA WHEN THERE IS NOTHING TO SAY. An empty stanza would appear in the
# refusal of every student whose podman is merely silent, which is a cost paid by everyone to
# help the few -- and it reads as a bug in the refusal rather than as an absence of evidence.
#
# ARRANGED WITH A SILENT podman, NOT A FAILING ONE, and getting that wrong is how this
# assertion was first written: a read that FAILS always explains itself on stderr -- podman-fake
# prints "cannot connect to podman" there and so does the real client -- so `info_rc` cannot
# pose this question at all. An odd ANSWER with no warning behind it can.
shim_new
shim_set rootless 'not-a-boolean'
out="$(launcher)"
assert_says_key     "rootless:refuses-without-evidence-too" err.rootless-unreadable "$out"
assert_says_not_key "rootless:quotes-nothing-when-podman-said-nothing" detail.podman-said "$out"

# ─── doctor reports rootless  (#171 review) ────────────────────────────────────
# err.rootful tells the student to include the output of `cs193v doctor`, and doctor asked podman
# for MemTotal, CPUs and RootlessNetworkCmd -- never Security.Rootless. So the one command the
# refusal names could neither confirm nor deny the refusal's claim. Before #171 the merge at
# least smeared the warning into `podman sees`; after it, noisy and clean output are identical by
# design, so the report was guaranteed not to show the cause either.
#
# doctor DELIBERATELY DOES NOT CALL PREFLIGHT -- its job is reporting on a machine preflight
# would refuse -- which is what makes all three of these reachable in one report.
shim_new
launcher >/dev/null 2>&1
shim_set state exited
shim_set label_dir "$COPY"
shim_set rootless true
out="$(launcher doctor)"
# THE ROW AND ITS VERDICT, both out of the catalogue. `'rootless +yes'` was an ERE built from
# the label and the value with the gutter between them; assert_says flattens runs of whitespace,
# so the two read as one phrase and the regex is not needed.
assert_says "doctor:reports-rootless" \
            "$(msg_of doctor.row.rootless) $(msg_of doctor.rootless.yes)" "$out"
# The host figures that call was already carrying are still in the report.
assert_contains "doctor:still-reports-what-podman-sees" "8589934592" "$out"

shim_new
shim_set rootless false
assert_says "doctor:names-rootful-as-the-problem" \
            "$(msg_of doctor.row.rootless) $(msg_of doctor.rootless.no)" "$(launcher doctor)"

shim_new
shim_set rootless 'not-a-boolean'
assert_says_key "doctor:reports-an-unreadable-rootless-answer" doctor.rootless.unknown \
                "$(launcher doctor)"

# FOLDED INTO A TEMPLATE THAT WAS ALREADY BEING SENT, so the new field costs no additional
# `podman info` -- ERRORS.md D11 measures one at 536-1222 ms, and doctor is what a stuck student
# is waiting on. A GUARD: green before this change and after it.
shim_new
shim_set rootless true
launcher doctor >/dev/null 2>&1
assert_eq "doctor:asks-podman-info-no-more-often-than-before" "2" "$(shim_count '^info ')"

# ─── the port supervisor's silence tolerance  (#244) ───────────────────────────
# THE ONE THING NOTHING HERE HAS EVER PRODUCED IS A GAP. podman-fake's watcher answers the
# handshake, sends one empty frame and closes, deliberately -- so sup_loop's read has never
# timed out in this suite, TUNNEL_SUP_SILENCE_MAX has never been reached, and a branch that
# could not execute on macOS at all survived every run. MANUAL.md §6.1 knew: it heads that
# paragraph "AND THE PORT SUPERVISOR, WHICH THIS IS THE ONLY PLACE TO TEST", and the place in
# question is a laptop asleep for an hour.
#
# DRIVEN AS `--dev-supervise`, NOT THROUGH A LAUNCH, which cs193v's own dispatch comment
# sanctions ("a verb rather than an inline subshell ... so `ps` shows something a human can
# recognise"). Three things follow that a launch cannot give: $! IS the supervisor, because
# verb_supervise reads `< <(...)` and never a pipeline, so the reap needs no walk of the
# process tree (10-static.sh bans pgrep -P); its stderr is a file we name rather than a log
# under a hashed TUNNEL_ID; and there is no nohup'd process left over per scenario.
#
# THE PORTS ARE CLASS v6lo ON PURPOSE, and still are now that the fake answers `-O forward`.
# tunnel_dyn_classify refuses that class before any ssh is run, so sup_tick runs end to end and
# reaches sup_publish -- which is the observable here -- with no master needed at all. What
# these cases are about is the GAP, and arranging a control socket to prove it would be one
# more thing that could go wrong. The section at the end of this file forwards for real.
#
# NO MASTER NOW READS AS A GONE ONE (#338), so these publishes say `state=master-unresponsive`
# beside their v6lo refusals. Nothing here reads that word, and the refusals are still what each
# case waits on; the only state these cases assert is `broken`, which the silence path sets.
sup_pidfile() { launcher --dev-tunnel | do_awk -F'\t' '$1 == "suppid" { print $2 }'; }
sup_up()      { [ -s "$SUP_PIDFILE" ]; }
sup_start() {                         # sup_start OUTFILE
    PATH="$SHIM:$PATH" "${LAUNCHER_DIR:-$REPO}/cs193v" --dev-supervise >"$1" 2>&1 </dev/null &
    SUP_PID=$!
    SUP_PIDS="$SUP_PIDS $SUP_PID"
}
# wait_until runs its command directly, so anything with a redirect wants a function
# (lib/assert.sh). -F and -- because the needles carry '=' and ':' and one day will carry a dash.
sup_published() { grep -qF -- "$1" "$SHIM/argv.log" 2>/dev/null; }
# How many seconds the fake spent saying nothing, one mark per second. Counting it rather than
# testing it for emptiness is what turns the LENGTH of the gap from an assumption about the
# fake into an assertion about what the fake actually did.
sup_heartbeat() { wc -c < "$SHIM/watch_alive" 2>/dev/null | do_tr -d ' '; }

# ─── a gap shorter than the tolerance must not end the loop ────────────────────
shim_new
SUP_PIDFILE="$(sup_pidfile)"
assert_ne "supervisor:the-pidfile-path-was-readable" "" "$SUP_PIDFILE"
# 7s: longer than TUNNEL_SUP_SILENCE (5) so a timeout is certain, far short of the 30 the
# tolerance allows. The second frame carries a port the first did not, so a supervisor that
# merely SURVIVED but stopped parsing cannot pass. THE WARN AFTER THE GAP is #340's: every timeout
# now resynchronises, and the watcher sends a WARN before the frame it describes, so this is the
# clean timeout that must lose neither the WARN nor the frame, and must report no skip.
#
# THAT FRAME IS A CAPPED ONE, as the watcher sends it after a WARN: exactly DYNPORTS_MAX records
# (#505), read from the gate rather than written here. v6lo, so each is refused without asking any
# master, and 8123 still leads the publish this waits for.
GAP_MAX="$(sed -n 's/^DYNPORTS_MAX=\([0-9][0-9]*\)$/\1/p' "$PRIVATE/files/cs193v-ui.sh")"
assert_ne "supervisor:the-cap-was-read-from-the-gate" "" "$GAP_MAX"
GAP_CAP=(); i=0
while [ "$i" -lt "${GAP_MAX:-0}" ]; do GAP_CAP+=("$(( 8123 + i )):v6lo"); i=$(( i + 1 )); done
shim_watch 'cs193v-portwatch 1' \
           'BEGIN 1' '21500:v6lo' 'END' \
           'STALL 7' \
           'WARN too-many-listeners 200' \
           "BEGIN ${GAP_MAX:-0}" ${GAP_CAP[@]+"${GAP_CAP[@]}"} 'END' \
           'STALL 20'
sup_start "$SHIM/sup-gap.out"
assert_ok "supervisor:the-loop-started" wait_until 10 sup_up

# THE CONTROL, AND IT COMES FIRST. Everything after it is an assertion a BROKEN INSTRUMENT
# PASSES: a fake that stopped matching the watcher arm, a handshake the gate refused, a
# supervisor that never reached sup_loop -- all three publish nothing after the gap either,
# and all three read exactly like the bug. See 70-sighup.sh for the same ordering.
if wait_until 15 sup_published 'refused=21500:v6lo'; then
    pass "supervisor:the-frame-before-the-gap-was-published"
else
    fail "supervisor:the-frame-before-the-gap-was-published" \
"the supervisor never published the pre-gap frame, so nothing below is about the gap.
argv.log:
$(cat "$SHIM/argv.log" 2>/dev/null)
its output:
$(cat "$SHIM/sup-gap.out" 2>/dev/null)"
fi

# THE POSITIVE EVENT, which is what lets this be a wait rather than a fixed sleep: a port that
# appears only AFTER the gap being published proves the loop read a frame on the far side of it.
# "the supervisor is still alive" would have been the non-event that keeps its sleep.
if wait_until 25 sup_published 'refused=8123:v6lo'; then
    pass "supervisor:a-frame-gap-does-not-end-the-loop"
else
    fail "supervisor:a-frame-gap-does-not-end-the-loop" \
"a 7s gap ended the supervisor, against a documented tolerance of 30s (#244).
its output:
$(cat "$SHIM/sup-gap.out" 2>/dev/null)"
fi
# THE INSTRUMENT'S OWN ALIBI. Silence and a closed stream are identical from the reading end,
# so a fake that quietly stopped stalling would make the assertion above pass for the wrong
# reason -- measured: neuter the stall and it passes. The heartbeat is the only thing that
# says the writer was running throughout, and the count is what says for HOW LONG: five marks
# is TUNNEL_SUP_SILENCE, below which there was no gap worth the name and nothing was proved.
GAP_HB="$(sup_heartbeat)"
record "supervisor:seconds-of-silence-tolerated" "$GAP_HB"
if [ "${GAP_HB:-0}" -ge 5 ]; then
    pass "supervisor:the-watcher-was-alive-across-the-whole-gap"
else
    fail "supervisor:the-watcher-was-alive-across-the-whole-gap" \
"the fake stalled for ${GAP_HB:-0}s, not the 5+ that TUNNEL_SUP_SILENCE needs -- so the
assertion above passed without a gap having happened at all."
fi
GAP_OUT="$(run_checker cat "$SHIM/sup-gap.out")"
assert_not_contains "supervisor:the-gap-is-not-read-as-end-of-stream" "stream ended" "$GAP_OUT"
assert_not_contains "supervisor:a-tolerated-gap-is-not-published-as-broken" \
                    "state=broken" "$(run_checker cat "$SHIM/argv.log")"
# GUARDS, green before #340 and after it. A gap that tore nothing resumes at the WARN that starts
# the next tick, so the WARN is logged and no resync is reported; skipping a WARN during the
# resync (the first design) lost it and logged "skipped 1 line(s)" for a clean timeout.
assert_contains "supervisor:a-WARN-after-a-gap-is-logged" "watcher warning: too-many-listeners" "$GAP_OUT"
assert_not_contains "supervisor:a-gap-that-tore-nothing-logs-no-resync" "skipped" "$GAP_OUT"
sup_reap

# ─── ...and a silence past the tolerance must ──────────────────────────────────
# The other half, and the reason it is worth its ~36s: without it, nothing distinguishes "the
# tolerance is generous" from "the tolerance is infinite", and TUNNEL_SUP_SILENCE_MAX would
# still never execute. 36 > TUNNEL_SUP_SILENCE x TUNNEL_SUP_SILENCE_MAX, with the writer alive
# throughout -- so this is silence, not a stream that ended.
#
# WITH ONE LINE IN IT THAT THE RESYNC SKIPS (#340). The first timeout puts the parser in resync, so
# 21599:v6lo arrives with no frame around it and is skipped -- and a skipped line is no sign of
# life, so five more timeouts still end the loop, at ~33s, inside the 36 the stream stays open.
# Counted as activity, the sixth would fall at ~38s, after EOF, and the loop would end "stream
# ended" with status 0. 8 AND NOT 6: the line must arrive after the first timeout, at 5 + x where x
# is the pre-silence frame's publish, so 8 leaves ~3s of margin and 6 left ~1s (measured).
shim_new
SUP_PIDFILE="$(sup_pidfile)"
shim_watch 'cs193v-portwatch 1' \
           'BEGIN 1' '21500:v6lo' 'END' \
           'STALL 8' '21599:v6lo' 'STALL 28'
sup_start "$SHIM/sup-silent.out"
assert_ok "supervisor:the-loop-started-again" wait_until 10 sup_up
if wait_until 15 sup_published 'refused=21500:v6lo'; then
    pass "supervisor:the-frame-before-the-silence-was-published"
else
    fail "supervisor:the-frame-before-the-silence-was-published" \
"the supervisor never published the pre-silence frame, so nothing below is about the silence."
fi
# BOUNDED BY THE STREAM, not by trust: the staged stalls are 36s and nothing follows them, so even
# a supervisor that had stopped honouring the threshold would reach EOF and exit a second later.
# A wait here cannot become the hang that a suite with no per-suite ceiling could not survive --
# and the status assertion below is what tells the two endings apart.
wait "$SUP_PID"; SUP_RC=$?
SILENT_OUT="$(run_checker cat "$SHIM/sup-silent.out")"
# ...AND FOR LONG ENOUGH TO BE THE SILENCE, not merely present. 20 of the 30 seconds is the
# floor rather than 30 exactly: the supervisor gives up on its sixth timeout and this is read
# after it has, so the last mark or two are a race with its exit and worth nothing.
SILENT_HB="$(sup_heartbeat)"
record "supervisor:seconds-of-silence-before-it-gave-up" "$SILENT_HB"
if [ "${SILENT_HB:-0}" -ge 20 ]; then
    pass "supervisor:the-watcher-was-still-running-when-it-gave-up"
else
    fail "supervisor:the-watcher-was-still-running-when-it-gave-up" \
"the fake stalled for ${SILENT_HB:-0}s, so what ended the supervisor was not 30s of silence."
fi
assert_eq  "supervisor:a-silence-past-the-tolerance-exits-nonzero" "1" "$SUP_RC"
# THE WORDING IS LOAD-BEARING, not decoration. The protocol-violation branch beside this one
# also sets broken, also publishes and also returns 1 -- so the status and the state word alone
# are satisfied by a completely different failure, which is exactly what a fake that stopped
# stalling produces. Only the message says WHICH ending this was.
assert_says "supervisor:it-names-the-silence-it-measured" "no frames for 30s" "$SILENT_OUT"
assert_says "supervisor:it-says-the-watcher-has-stopped" "the watcher has stopped" "$SILENT_OUT"
assert_ok  "supervisor:it-publishes-broken-on-the-way-out" sup_published 'state=broken'
# THE SKIPPED LINE, BY WORDING, NOT BY STATUS: before #340 it was a protocol violation, which also
# exits 1, so the status assertion above passes either way. The second is a guard: no mutation of
# the parser reaches it, only one of sup_loop that counts a skipped line as a sign of life.
assert_not_contains "supervisor:a-skipped-line-is-not-a-violation" "protocol violation" "$SILENT_OUT"
assert_not_contains "supervisor:a-skipped-line-is-not-a-sign-of-life" "stream ended" "$SILENT_OUT"
sup_reap

# ─── a read that times out part-way through a line  (#340) ─────────────────────
# WHAT A WSL RESUME DOES TO bash 5.2+, made by the bytes rather than by a clock. `PART X` writes X
# with no newline and the STALL after it outlasts TUNNEL_SUP_SILENCE, so the supervisor's read
# consumes X and its deadline passes: on every bash the rest of the line then arrives alone.
# Before #340 the first of these, `EGIN 1`, was a protocol violation and ended the supervisor --
# the very line the WSL sleep test logged -- and the second, `1503`, was a port nobody bound.
#
# THE MARGIN IS 8 - 5 - x, where x is how long after the fake wrote X the read began: the previous
# frame's sup_tick and publish for the torn BEGIN (measured 0.02-0.12s), next to nothing for the
# torn record. Run out of it and there is no tear -- which the two alibis at the end report as a
# red, rather than letting everything else pass.
shim_new
SUP_PIDFILE="$(sup_pidfile)"
shim_watch 'cs193v-portwatch 1' \
           'BEGIN 1' '21500:v6lo' 'END' \
           'PART B' 'STALL 8' 'EGIN 1' '21501:v6lo' 'END' \
           'BEGIN 1' '21502:v6lo' 'END' \
           'BEGIN 1' 'PART 2' 'STALL 8' '1503:v6lo' 'END' \
           'BEGIN 1' '21504:v6lo' 'END' \
           'STALL 20'
sup_start "$SHIM/sup-torn.out"
assert_ok "supervisor:torn:the-loop-started" wait_until 10 sup_up
if wait_until 15 sup_published 'refused=21500:v6lo'; then
    pass "supervisor:torn:the-frame-before-the-tear-was-published"
else
    fail "supervisor:torn:the-frame-before-the-tear-was-published" \
"the supervisor never published the frame before the tear, so nothing below is about the tear.
its output:
$(cat "$SHIM/sup-torn.out" 2>/dev/null)"
fi
if wait_until 25 sup_published 'refused=21502:v6lo'; then
    pass "supervisor:torn:a-torn-BEGIN-does-not-end-the-loop"
else
    fail "supervisor:torn:a-torn-BEGIN-does-not-end-the-loop" "$(cat "$SHIM/sup-torn.out" 2>/dev/null)"
fi
if wait_until 25 sup_published 'refused=21504:v6lo'; then
    pass "supervisor:torn:the-frame-after-a-torn-record-arrives"
else
    fail "supervisor:torn:the-frame-after-a-torn-record-arrives" "$(cat "$SHIM/sup-torn.out" 2>/dev/null)"
fi
# ONLY AFTER BOTH POSITIVE WAITS: a supervisor that died at the first tear publishes neither of
# these, and would pass them. The frame a tear landed in is dropped WHOLE -- 21501 never reaches a
# publish, though every line of it after the torn one arrived intact -- and a torn record's
# remainder never becomes a port. [=,] anchors 1503 to the start of a published entry.
TORN_OUT="$(run_checker cat "$SHIM/sup-torn.out")"
assert_eq "supervisor:torn:a-torn-record-is-never-published" "" "$(run_grep -E '[=,]1503:' "$SHIM/argv.log")"
assert_eq "supervisor:torn:a-torn-frame-is-dropped-whole" "" "$(run_grep -F '21501:' "$SHIM/argv.log")"
assert_not_contains "supervisor:torn:no-protocol-violation" "protocol violation" "$TORN_OUT"
assert_not_contains "supervisor:torn:never-published-broken" "state=broken" "$(run_checker cat "$SHIM/argv.log")"
# THE ALIBIS: both tears happened, and were resynchronised rather than merely survived. 3 is the
# torn BEGIN's remainder, its record and its END; 2 is the torn record's remainder and its END.
assert_contains "supervisor:torn:the-torn-BEGIN-was-resynchronised" "skipped 3 line(s)" "$TORN_OUT"
assert_contains "supervisor:torn:the-torn-record-was-resynchronised" "skipped 2 line(s)" "$TORN_OUT"
sup_reap

# ─── and a port that CAN be forwarded actually is  (#251) ──────────────────────
# WHAT THE SECTION ABOVE CANNOT DO, AND SAYS SO. Its ports are class v6lo, which
# tunnel_dyn_classify refuses before any ssh runs -- so no case here had ever reached
# tunnel_dyn_forward, and the fake answered neither `-O forward` nor `-O cancel`. A forward
# that tried fell through to the fake's master branch, bound a control socket that already
# existed, slept, and came back as run_timeout's rc 124 -> master-unresponsive, with sup_tick
# returning BEFORE sup_publish. Class `lo` is the one the supervisor forwards, so this is the
# first case in the tier that asks the master for a port at all.
#
# THE FORWARD IS THE OBSERVABLE, NOT THE PUBLISH. A forward is a message to a master: nothing
# binds, nothing listens, and argv.log only ever sees podman. ssh.log is the only place it can
# be seen, and the publish that follows says only what the supervisor CONCLUDED. Both are
# asserted, the ssh first.
sup_asked() { grep -qF -- "$1" "$SHIM/ssh.log" 2>/dev/null; }
# The `up=` side of every publish, in order. Read as a SEQUENCE rather than searched, because
# `up= refused=` on its own is published in the broken state too -- see below. THROUGH run_grep
# (#559): shim_new makes argv.log, and "no publish called it busy" passes on a log nobody read.
sup_publishes() { run_grep -F -- 'cs193v-portwatch --publish' "$SHIM/argv.log"; }

shim_new
shim_fake_ssh
# ONE --dev-tunnel, not one per field: it is a launcher fork and it prints both.
DEVT="$(launcher --dev-tunnel)"
SUP_PIDFILE="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "suppid" { print $2 }')"
CTL="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "ctl" { print $2 }')"
shim_ssh_master "$CTL"
# THE VACUITY GUARD FOR EVERYTHING BELOW, and it carries a detail because the path is 102 bytes
# on a stock Mac against an AF_UNIX cap of about 104, so a longer TMPDIR or instance name is a real
# way for this to go red. The fake now fails loudly when it cannot bind, but this case does not
# read its status, so `[ -S ]` is still what tells; saying which is the difference between "the
# path got too long" and "the fake is broken".
if [ -S "$CTL" ]; then
    pass "forward:a-master-left-a-control-socket"
else
    fail "forward:a-master-left-a-control-socket" \
"the fake ssh left no control socket, so tunnel_dyn_forward would return 2 without
running ssh at all and nothing below would have been tried.
  path:   $CTL
  length: ${#CTL} bytes (macOS refuses an AF_UNIX path over about 104)"
fi

# EIGHT EMPTY FRAMES, AND THE MARGIN IS THE POINT. TUNNEL_SUP_LINGER counts FRAMES, not
# seconds, and the fake writes its staged lines as fast as they are read -- so the whole
# scenario, cancel included, costs under a second of wall clock and needs no sleep. Measured:
# four empty frames leave the port up and five cancel it, five being TUNNEL_SUP_LINGER exactly.
# Staging five would make this a test of that constant's VALUE, so raising it would red the
# cancel case as a bare timeout; eight keeps the assertion on the behaviour. The trailing STALL
# holds the stream open, so a verdict below cannot be blamed on the watcher having closed it.
shim_watch 'cs193v-portwatch 1' \
           'BEGIN 1' '3000:lo' 'END' \
           'BEGIN 0' 'END' 'BEGIN 0' 'END' 'BEGIN 0' 'END' 'BEGIN 0' 'END' \
           'BEGIN 0' 'END' 'BEGIN 0' 'END' 'BEGIN 0' 'END' 'BEGIN 0' 'END' \
           'STALL 25'
sup_start "$SHIM/sup-fwd.out"
assert_ok "forward:the-loop-started" wait_until 10 sup_up

if wait_until 15 sup_asked '-O forward -L 127.0.0.1:3000:127.0.0.1:3000'; then
    pass "forward:the-master-was-asked-to-open-the-port"
else
    fail "forward:the-master-was-asked-to-open-the-port" \
"the supervisor never sent -O forward for a class-lo port (#251).
ssh.log:
$(shim_ssh_log)
its output:
$(cat "$SHIM/sup-fwd.out" 2>/dev/null)"
fi
assert_ok "forward:the-port-is-published-as-up" wait_until 15 sup_published 'up=3000:lo'

# ...AND THE PORT IS GIVEN BACK. `-O cancel` is the other verb the fake answers, and ssh.log is
# the ONLY place it can be seen: tunnel_dyn_cancel ends in `|| true` and drops the port from
# SUP_UP whatever ssh said, so the publish below is identical against a fake that answers the
# cancel and one that times out on it. This assertion is the whole of the cancel arm's cover.
if wait_until 15 sup_asked '-O cancel -L 127.0.0.1:3000:127.0.0.1:3000'; then
    pass "forward:a-vanished-port-is-cancelled-after-the-linger"
else
    fail "forward:a-vanished-port-is-cancelled-after-the-linger" \
"the port left the frames for longer than TUNNEL_SUP_LINGER and the master was never
asked to close it.
ssh.log:
$(shim_ssh_log)"
fi

# THE WITHDRAWAL, READ AS A SEQUENCE. `sup_published 'up= refused='` was the obvious spelling
# and it is VACUOUS: with the forward broken nothing ever enters SUP_UP, the empty frames reset
# the state to healthy, and the supervisor publishes `up= refused=` once anyway -- so the
# needle matches a port that was never forwarded. Measured: green against the bug. Publishing
# is on change, so the pair plus the count is what distinguishes the two.
# A GATE, DELIBERATELY NOT A CASE. It only lets the withdrawal land before the three
# assertions below read the log. Named as a case it would be one that PASSES against the bug --
# `up= refused=` is published there too, by a supervisor that never forwarded anything -- and a
# green case that cannot fail is worse than no case at all.
wait_until 15 sup_published 'up= refused=' || true
assert_eq "forward:exactly-two-publishes-a-forward-and-a-withdrawal" "2" \
          "$(sup_publishes | wc -l | do_tr -d ' ')"
assert_contains "forward:the-first-publish-carried-the-port" 'up=3000:lo refused=' \
                "$(sup_publishes | head -1)"
# CANNOT FAIL ON ITS OWN, and is kept for what it says rather than what it catches: it is the
# second half of the pair above, and the two together are what make the withdrawal readable.
assert_contains "forward:the-last-publish-carried-nothing" 'up= refused=' \
                "$(sup_publishes | tail -1)"

# LAST, AFTER EVERY WAIT, because it is an absence and nothing anchors it but the positives
# above. Run earlier it would be asking whether a forward that is still in flight has failed
# yet. This is the assertion that names the bug: an unanswered -O forward turns a healthy
# forward into run_timeout's ceiling, and rc 124 into master-unresponsive.
assert_not_contains "forward:a-healthy-forward-is-not-an-unresponsive-master" \
                    "master not answering" "$(run_checker cat "$SHIM/sup-fwd.out")"
sup_reap

# ─── ...and a master that has gone is published as gone  (#338) ───────────────
# A master that exits cleanly -- ServerAlive giving up, `-O exit`, a TERM -- deletes its
# control socket, and every forward it held goes with it. The supervisor used to recheck nothing
# it had already forwarded, so the state file kept `state healthy` and the old `up` rows, and
# `cs193v-portwatch --show` went on telling a student (and the agent-notes it teaches) that ports
# nobody was carrying were reachable.
#
# THE SOCKET IS REMOVED BY HAND, because that is all a clean exit does that the supervisor can
# see; the fake has no master process to exit. It comes back the same way --reset-tunnel brings
# it back, and with NO pidfile written, which is the shape tunnel_record_pid leaves when it
# cannot learn the pid: recovery must not depend on the pidfile changing.
#
# THE v6lo PORT IS THE ANCHOR. It is refused before any ssh runs, so its refusal has to survive
# a gone master -- the advice it carries is still true -- and its presence in the publish is what
# proves the frames after the removal were read at all.
#
# RECOVERY IS READ AS A SEQUENCE: the case's own first publish already says `state=healthy` and
# `up=3000:lo`, so only a healthy publish AFTER the gone one is evidence of anything.
sup_published_after_gone() {
    sup_publishes | do_awk '/state=master-unresponsive/ { g = 1; next }
                            g && /state=healthy/ && /up=3000:lo refused=21500:v6lo/ { f = 1 }
                            END { exit !f }'
}
shim_new
shim_fake_ssh
DEVT="$(launcher --dev-tunnel)"
SUP_PIDFILE="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "suppid" { print $2 }')"
CTL="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "ctl" { print $2 }')"
shim_ssh_master "$CTL"
shim_watch 'cs193v-portwatch 1' \
           'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
           'STALL 4' \
           'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
           'STALL 4' \
           'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
           'STALL 20'
sup_start "$SHIM/sup-gone.out"
assert_ok "forward:the-gone-master-loop-started" wait_until 10 sup_up
if wait_until 15 sup_published 'up=3000:lo refused=21500:v6lo'; then
    pass "forward:the-port-was-up-before-the-master-went"
else
    fail "forward:the-port-was-up-before-the-master-went" \
"3000 was never published as up, so nothing below is about a master going away.
ssh.log:
$(shim_ssh_log)"
fi
rm -f "$CTL"
if wait_until 15 sup_published 'state=master-unresponsive'; then
    pass "forward:a-gone-master-is-published"
else
    fail "forward:a-gone-master-is-published" \
"the control socket was removed and the next frame arrived, and nothing was published: the state
file still says healthy, with 3000 in it.
publishes:
$(sup_publishes)"
fi
assert_contains "forward:a-gone-master-is-published-with-nothing-up" 'up= refused=21500:v6lo' \
                "$(sup_publishes | grep -F 'state=master-unresponsive' | head -1)"
shim_ssh_master "$CTL"
if wait_until 15 sup_published_after_gone; then
    pass "forward:a-replaced-master-is-published-healthy-again"
else
    fail "forward:a-replaced-master-is-published-healthy-again" \
"a control socket came back and the next frame did not return the state to healthy with 3000 up.
publishes:
$(sup_publishes)"
fi
# THE ssh, NOT THE PUBLISH, because the publish only says what the supervisor concluded (#267):
# the forward died with the old master, so the new one has to be ASKED for it.
assert_eq "forward:a-replaced-master-is-asked-for-the-port-again" "2" \
          "$(grep -cF -- '-O forward -L 127.0.0.1:3000:127.0.0.1:3000' "$SHIM/ssh.log" 2>/dev/null)"
sup_reap

# ─── ...and a master that stops answering is published as stopped  (#266) ─────
# A master can keep its control socket and answer nothing: SIGSTOP does it, and so does anything
# that holds an -O forward past run_timeout's five seconds. tunnel_dyn_forward reads that as rc 3,
# and sup_tick used to RETURN on it, before the tick's only publish -- and the next tick that did
# publish had already reset the state to healthy, whether or not it had asked the master anything.
# So a wedged master never left the supervisor: --show, shortlink and doctor all called it healthy.
#
# THE WEDGE IS BY CALL NUMBER (shim_ssh_wedge), because podman-fake plays every frame below into
# the pipe at once and nothing on this side can land between two of them. Calls 2-4 hang:
#   F0  3000 is forwarded (call 1). Healthy: the control.
#   F1  4000 is new and its forward hangs (call 2). 21500 comes AFTER it in the frame, so its
#       refusal in the publish is what says the tick ran to the end rather than giving up.
#   F2  4000 is still pending. The master is asked first (call 3, hangs), so 4000 is not tried.
#   F3  4000 has gone and there is nothing new to forward -- the tick the old code published as
#       healthy without asking anybody. Asked again (call 4, hangs).
#   F4  asked again (call 5) and it answers, so 4000 is forwarded (call 6).
#   F5  F4 again. Nothing to do under the fix; on main it is the frame whose forward finally
#       lands, which is what lets the marker below arrive there too instead of timing out.
# 21501 and 21502 give F2 and F3 publishes of their own.
#
# THE CALL ORDER IS ASSERTED, NOT ONLY THE PUBLISHES. A supervisor that went on sending forwards
# to a master it had just seen hang publishes exactly this sequence too -- measured -- and only
# what it asked, in what order, tells the two apart.
sup_calls() {                         # the control calls as `ok forward 3000, WEDGED check, ...`
    shim_ssh_calls | do_awk '{ v = ""; p = ""
        for (i = 3; i <= NF; i++) {
            if ($i == "-O") v = $(i + 1)
            if ($i == "-L") { p = $(i + 1); sub(/^127\.0\.0\.1:/, "", p); sub(/:.*/, "", p) }
        }
        printf "%s%s %s%s", s, $2, v, (p == "" ? "" : " " p); s = ", " }'
}
sup_publish_with() { sup_publishes | grep -F -- "$1" | head -1; }
shim_new
shim_fake_ssh
DEVT="$(launcher --dev-tunnel)"
SUP_PIDFILE="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "suppid" { print $2 }')"
CTL="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "ctl" { print $2 }')"
shim_ssh_master "$CTL"
if [ -S "$CTL" ]; then
    pass "wedge:a-master-left-a-control-socket"
else
    fail "wedge:a-master-left-a-control-socket" \
"the fake ssh left no control socket at $CTL (${#CTL} bytes), so nothing below asks a master."
fi
shim_ssh_wedge 2 4
shim_watch 'cs193v-portwatch 1' \
           'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
           'BEGIN 3' '3000:lo' '4000:lo' '21500:v6lo' 'END' \
           'BEGIN 4' '3000:lo' '4000:lo' '21500:v6lo' '21501:v6lo' 'END' \
           'BEGIN 3' '3000:lo' '21500:v6lo' '21502:v6lo' 'END' \
           'BEGIN 3' '3000:lo' '4000:lo' '21500:v6lo' 'END' \
           'BEGIN 3' '3000:lo' '4000:lo' '21500:v6lo' 'END' \
           'STALL 45'
sup_start "$SHIM/sup-wedge.out"
assert_ok "wedge:the-loop-started" wait_until 10 sup_up
# THE MARKER, and a case rather than a gate, as #368's is: three hung calls are fifteen seconds,
# and without it a timeout would leave everything below reading half a log.
if wait_until 40 sup_published 'up=3000:lo,4000:lo refused=21500:v6lo'; then
    pass "wedge:every-staged-frame-was-read"
else
    fail "wedge:every-staged-frame-was-read" \
"4000 was never published as up, so the sequence below is not a whole run.
control calls: $(sup_calls)
publishes:
$(sup_publishes)
its output:
$(cat "$SHIM/sup-wedge.out" 2>/dev/null)"
fi
assert_contains "wedge:a-master-that-stops-answering-is-published" "state=master-unresponsive" \
                "$(sup_publishes)"
# Nothing up -- 3000 is still held by the master, but nobody can vouch for it -- and every refusal.
assert_match "wedge:it-is-published-with-nothing-up-and-every-refusal" \
             'state=master-unresponsive floor=[0-9]+ up= refused=21500:v6lo$' \
             "$(sup_publish_with 'state=master-unresponsive')"
assert_contains "wedge:it-stays-unresponsive-while-the-master-says-nothing" \
                "state=master-unresponsive" "$(sup_publish_with 'refused=21500:v6lo,21501:v6lo')"
assert_contains "wedge:it-stays-unresponsive-with-nothing-new-to-forward" \
                "state=master-unresponsive" "$(sup_publish_with 'refused=21500:v6lo,21502:v6lo')"
assert_contains "wedge:it-is-healthy-again-once-the-master-answers" \
                "state=healthy floor=1024 up=3000:lo,4000:lo refused=21500:v6lo" \
                "$(sup_publishes | tail -1)"
assert_eq "wedge:it-asks-the-master-before-it-asks-for-anything-more" \
          "ok forward 3000, WEDGED forward 4000, WEDGED check, WEDGED check, ok check, ok forward 4000" \
          "$(sup_calls)"
sup_reap

# ─── doctor's word for it  (#266) ──────────────────────────────────────────────
# doctor prints the state row only under "tunnel up", which a fully wedged master never reaches --
# its -O check hangs as well, so doctor says DOWN first. A slow master does reach it, and the row
# used to be `{{STATE}} — {{REASON}}` with REASON read from a key nothing writes: the paste a
# student sends for help ended in a dash. And with nothing published as up, the row after it
# would have said nothing was listening inside the container.
#
# A STAND-IN SUPERVISOR, not a real one. tunnel_sup_alive asks only that the pidfile's process
# is alive and has --dev-supervise in its argv; a real supervisor would publish over the state
# this case stages, and the file podman-fake serves is the staged one regardless.
doctor_standin() {                    # doctor_standin SECS -> a running container, its tunnel, and a stand-in alive SECS
    shim_new
    shim_fake_ssh
    shim_set state running
    shim_set label_dir "$COPY"
    DEVT="$(launcher --dev-tunnel)"
    CTL="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "ctl" { print $2 }')"
    shim_ssh_master "$CTL"
    python3 -c "import time; time.sleep($1)" --dev-supervise </dev/null >/dev/null 2>&1 &
    STANDIN=$!; SUP_PIDS="$SUP_PIDS $STANDIN"
    printf '%s\n' "$STANDIN" > "$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "suppid" { print $2 }')"
}
doctor_standin 60
shim_set ports_out "$(printf 'state\tmaster-unresponsive\nfloor\t1024\nrefused\t21500\tv6lo\n')"
out="$(launcher doctor)"
# THE CONTROL: the refusal row is printed from the same file, so this says doctor got that far.
assert_says_key "doctor:a-stalled-tunnel-still-explains-a-refusal" doctor.ports.why.v6lo "$out"
assert_says_sub "doctor:a-stalled-tunnel-says-what-to-do" doctor.ports.stalled "$out" \
                "$PRIVATE/messages.txt" HI= OFF=
assert_says_not_key "doctor:a-stalled-tunnel-is-not-nothing-listening" \
                    doctor.ports.nothing-listening "$out"
assert_not_match "doctor:no-row-ends-in-a-dangling-dash" '—[[:space:]]*$' "$out"
sup_reap

# ─── doctor reads the file through the watcher's reader  (#516, #418) ──────────
# doctor used to `cat` the file and pick rows out of it with awk, so a file --show called
# unreadable was reported row by row as if nothing were wrong (#516). It asks
# `cs193v-portwatch --state` now, which podman-fake answers from ports_out, state_rc and
# state_err, and it shows rows only from a file that call printed with status 0.
#
# THE ROWS ARE MATCHED WHOLE, as drow lays them out, from the catalogue: msg_text stops at the
# first placeholder, and every one of these messages but nothing-listening starts with one, so a
# key needle would be empty (helpers:no-negative-key-assertion-rests-on-a-short-needle). #418's
# {{STATE}} row is nothing but a placeholder. The issue asked for the `reason` that followed the
# state, which #266 removed along with the key nothing wrote.
doctor_standin 300
doctor_ports() {                      # doctor_ports STATE_RC STATE_ERR PORTS_OUT -> out
    rm -f "$SHIM/state_rc" "$SHIM/state_err" "$SHIM/ports_out"
    [ -z "$1" ] || shim_set state_rc "$1"
    [ -z "$2" ] || shim_set state_err "$2"
    [ -z "$3" ] || shim_set ports_out "$3"
    out="$(launcher doctor)"
}
# A KEY NOT IN THE CATALOGUE, or a placeholder left unfilled, is no row at all, and every "0"
# below would count it as a pass -- so it says so instead of counting, as assert_says_sub does.
ports_rows() {                        # ports_rows TEXT KEY [NAME=VALUE...] -> how many rows of TEXT are that message
    local text="$1" k="$2" row; shift 2
    row="$(msg_of_in "$PRIVATE/messages.txt" "$k" "$@")"
    case "$row" in ''|*'(missing message'*|*'{{'*) printf 'no row for %s: %s' "$k" "$row"; return 0 ;; esac
    printf '%s\n' "$text" | grep -cxF -e "$(printf '  %-16s %s' "$(msg_text doctor.row.ports)" "$row")" || true
}
doctor_ports '' '' "$(printf 'state\tbroken\nfloor\t1024\nrefused\t21500\tv6lo\n')"
# THE CONTROL, as in #266: the refusal row comes from the same file, so doctor read it.
assert_says_key "doctor:a-broken-tunnel-still-explains-a-refusal" doctor.ports.why.v6lo "$out"
assert_eq "doctor:a-broken-tunnel-says-so"         "1" "$(ports_rows "$out" doctor.ports.state STATE=broken)"
assert_eq "doctor:a-broken-tunnel-is-not-stalled"  "0" "$(ports_rows "$out" doctor.ports.stalled HI= OFF=)"
doctor_ports '' '' "$(printf 'state\thealthy\nfloor\t1024\nup\t3000\tlo\n')"
# THE CONTROL: without it, a doctor that never reached the port rows would pass both absences.
# It is also the forwarded row's first case on this tier; the live tier had the only other.
assert_eq "doctor:a-healthy-tunnel-says-what-is-forwarded" "1" \
          "$(ports_rows "$out" doctor.ports.forwarded N=1 PORTS=3000)"
assert_eq "doctor:a-healthy-tunnel-has-no-state-row" "0" "$(ports_rows "$out" doctor.ports.state STATE=healthy)"
assert_eq "doctor:a-healthy-tunnel-is-not-stalled"   "0" "$(ports_rows "$out" doctor.ports.stalled HI= OFF=)"

# A FILE THE READER REFUSED is one row saying so, and nothing from the file: ports_out here has
# an up row that a doctor reading a refusal's output would report as forwarded.
doctor_ports 5 'cs193v-portwatch: line 3 differs from what --publish writes' "$(printf 'state\thealthy\nfloor\t1024\nup\t3000\tlo\n')"
assert_eq "doctor:an-unreadable-state-file-says-why" "1" \
          "$(ports_rows "$out" doctor.ports.unreadable HI= OFF= "WHY=line 3 differs from what --publish writes")"
assert_eq "doctor:an-unreadable-state-file-shows-nothing-from-it" "0" \
          "$(ports_rows "$out" doctor.ports.forwarded N=1 PORTS=3000)"
assert_says_not_key "doctor:an-unreadable-state-file-is-not-nothing-listening" \
                    doctor.ports.nothing-listening "$out"
# A STATUS WITH NOTHING ON STDERR is still unreadable, and says which status.
doctor_ports 1 '' ''
assert_eq "doctor:a-silent-refusal-names-its-status" "1" \
          "$(ports_rows "$out" doctor.ports.unreadable HI= OFF= "WHY=exit 1")"
# NO FILE, AND PODMAN NOT ANSWERING, add nothing, as before: the first is a tunnel with nothing
# to say, and the second has already shown as empty answers in every probe above this one. Each
# with a control that doctor got as far as the read: the tunnel answered and the supervisor was
# alive, or it would have stopped at "not running" and never asked.
doctor_ports 4 '' ''
assert_says_key "doctor:no-state-file-still-finds-the-tunnel-up" doctor.tunnel.up "$out"
assert_eq       "doctor:no-state-file-still-finds-the-supervisor" "0" \
                "$(ports_rows "$out" doctor.ports.not-running HI= OFF=)"
assert_says_not_key_tail "doctor:no-state-file-is-not-unreadable" doctor.ports.unreadable "$out"
doctor_ports 125 'Error: no container with name or ID "cs193v" found' ''
assert_says_key "doctor:podman-failing-still-finds-the-tunnel-up" doctor.tunnel.up "$out"
assert_says_not_key_tail "doctor:podman-failing-is-not-unreadable" doctor.ports.unreadable "$out"
sup_reap

# ─── ...and a publish that fails is sent again  (#368) ─────────────────────────
# sup_publish used to record the signature BEFORE its exec and drop the exec's status. Every
# frame after a failed publish has the same signature, so it was never sent again, and the state
# file kept its old answer until something else changed -- a lost `master-unresponsive` among
# them, which is #338's lie told by a failed exec instead of a missed socket.
#
# v6lo AND NO MASTER, for the reason the gap cases give: tunnel_dyn_classify refuses the port
# before any ssh runs, so the signature moves only when the staged frame does.
#
# THE CODES ARE THE SCENARIO. A fails twice and lands on the third try; B fails once, lands on
# the second, and its third frame sends nothing; C times out (124 is run_timeout's word for its
# ceiling), and B coming back after it is SENT AGAIN although B is what last landed -- the timed-out
# C may have landed too; M lands first time. argv.log records the failures as well, so the
# publishes, by port, are exactly one per attempt.
sup_publish_ports() {
    sup_publishes | do_awk '{ sub(/.*refused=/, ""); sub(/:.*/, ""); printf "%s%s", s, $0; s = " " }'
}
# What each logged failure gave as its reason, in order.
sup_publish_reasons() {
    do_awk '/could not publish/ { sub(/.*\(/, ""); sub(/\)$/, ""); printf "%s%s", s, $0; s = ", " }' \
        "$SHIM/sup-retry.out" 2>/dev/null
}
# The fake TAKES a code per call, so a list it has touched is shorter. Not "empty": the bug makes
# fewer calls than the fix and leaves codes over, and a check that failed there would report a
# real failure as a broken fake.
PUBLISH_RCS='1 1 0 1 0 124'
sup_publish_codes_taken() {
    [ -f "$SHIM/publish_rcs" ] && [ "$(cat "$SHIM/publish_rcs")" != "$PUBLISH_RCS" ]
}
shim_new
SUP_PIDFILE="$(sup_pidfile)"
shim_set publish_rcs "$PUBLISH_RCS"
shim_watch 'cs193v-portwatch 1' \
           'BEGIN 1' '21500:v6lo' 'END' 'BEGIN 1' '21500:v6lo' 'END' 'BEGIN 1' '21500:v6lo' 'END' \
           'BEGIN 1' '21501:v6lo' 'END' 'BEGIN 1' '21501:v6lo' 'END' 'BEGIN 1' '21501:v6lo' 'END' \
           'BEGIN 1' '21502:v6lo' 'END' 'BEGIN 1' '21501:v6lo' 'END' \
           'BEGIN 1' '21503:v6lo' 'END' \
           'STALL 20'
sup_start "$SHIM/sup-retry.out"
assert_ok "publish:the-loop-started" wait_until 10 sup_up
# THE MARKER IS THE CLOCK. The loop takes one frame at a time and pmq waits for each exec, so once
# M's publish is in argv.log every frame before it has been dealt with -- including the third B,
# whose whole job is to send nothing. A case rather than a gate: without it, a timeout would leave
# the sequence below reading half a log and calling it the answer.
if wait_until 15 sup_published 'refused=21503:v6lo'; then
    pass "publish:every-staged-frame-was-read"
else
    fail "publish:every-staged-frame-was-read" \
"the marker frame was never published, so the sequence below is not a whole run.
publishes:
$(sup_publishes)
its output:
$(cat "$SHIM/sup-retry.out" 2>/dev/null)"
fi
if sup_publish_codes_taken; then
    pass "publish:the-fake-answered-from-the-staged-codes"
else
    fail "publish:the-fake-answered-from-the-staged-codes" \
"publish_rcs reads '$(cat "$SHIM/publish_rcs" 2>/dev/null)', so the fake never failed a publish
and nothing below is about a failure."
fi
assert_eq "publish:a-failed-publish-is-sent-again-until-it-lands" \
          "21500 21500 21500 21501 21501 21502 21501 21503" "$(sup_publish_ports)"
# ONCE PER EPISODE, not once per attempt: four failures, two of them in a row, and the successes
# between the episodes are what let B's and C's be said at all. The timeout is named as one.
assert_eq "publish:each-failing-episode-is-logged-once-with-its-reason" \
          "exit 1, exit 1, timed out after 20s" "$(sup_publish_reasons)"
sup_reap

# ─── a refused forward is busy, waits out its cooldown, then clears itself  (#267) ─
# EVERYTHING DOWNSTREAM OF tunnel_dyn_forward's "1" HAD NO COVER, because the fake could not refuse
# a forward: the SUP_BUSY cooldown had never been decremented in a test, the short-circuit that stops
# a busy port being asked every tick had never run, and the self-clearing CLAUDE.md promises for
# `busy` was a claim about code nothing executed. ssh_busy_ports is the refusal.
#
# ONE STREAM, IN THE ORDER IT HAPPENS. The first frame forwards 3000 and is refused 3001; a STALL
# lets the case lift the refusal, so a retry would now succeed; nothing inside the cooldown may
# retry it; the first frame after the cooldown must, and must get it.
#
# THE FRAME COUNTS COME FROM THE LAUNCHER, not from here. Staged as a literal 35, this would become
# a test of TUNNEL_SUP_COOLDOWN's value the day somebody raised it.
#
# THE ANCHOR IS 21500:v6lo, which first appears halfway through the cooldown and changes the
# publish. The "asked only once" count is read during the STALL that follows it, so it is an
# absence pinned to a frame that was demonstrably processed after every ask it is counting --
# and frames arrive as fast as they are read, so without the STALL the retry would race the count.
COOLDOWN="$(sed -n 's/^TUNNEL_SUP_COOLDOWN=\([0-9][0-9]*\)$/\1/p' "$LAUNCHER_DIR/cs193v")"
busy_stream() {                       # busy_stream COOLDOWN -> stages the stream described above
    local c="$1" i=2 half s
    half=$(( c / 2 ))
    s=('cs193v-portwatch 1' 'BEGIN 2' '3000:lo' '3001:lo' 'END' 'STALL 3')
    while [ "$i" -le $(( c + 3 )) ]; do
        if [ "$i" -lt "$half" ]; then
            s+=('BEGIN 2' '3000:lo' '3001:lo' 'END')
        else
            s+=('BEGIN 3' '3000:lo' '3001:lo' '21500:v6lo' 'END')
        fi
        [ "$i" -eq "$half" ] && s+=('STALL 3')
        i=$(( i + 1 ))
    done
    shim_watch ${s[@]+"${s[@]}"} 'STALL 20'
}
busy_asks() { grep -cF -- '-O forward -L 127.0.0.1:3001:127.0.0.1:3001' "$SHIM/ssh.log" 2>/dev/null; }
# THE FIRST PUBLISH, and one line carrying both halves. "Some publish says busy" is satisfied a
# tick late by the short-circuit below, which publishes the refusal too -- measured: with the
# refused arm's own publish deleted, a search of every publish stayed green. floor= is not in the
# needle: it is the HOST's unprivileged-port floor, 1024 here and not necessarily on Linux.
busy_first_publish() {
    sup_publishes | head -1 | grep -F -- 'state=healthy' | grep -qF -- 'up=3000:lo refused=3001:busy'
}

shim_new
shim_fake_ssh
DEVT="$(launcher --dev-tunnel)"
SUP_PIDFILE="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "suppid" { print $2 }')"
CTL="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "ctl" { print $2 }')"
shim_ssh_master "$CTL"
assert_ne "busy:the-cooldown-was-read-from-the-launcher" "" "$COOLDOWN"
shim_set ssh_busy_ports '3001'
busy_stream "${COOLDOWN:-30}"
sup_start "$SHIM/sup-busy.out"
assert_ok "busy:the-loop-started" wait_until 10 sup_up

# A GATE, not a case: it only lets the first publish land before it is read.
wait_until 15 sup_published 'cs193v-portwatch --publish' || true
if busy_first_publish; then
    pass "busy:a-refused-port-is-published-busy-beside-a-forwarded-one"
else
    fail "busy:a-refused-port-is-published-busy-beside-a-forwarded-one" \
"3001 was refused by the master and 3000 was not, and no publish said so.
publishes:
$(sup_publishes)
ssh.log:
$(shim_ssh_log)"
fi
# Lifted DURING the first STALL: from here on a retry would succeed, so anything below that sees
# 3001 up before the cooldown has run out is a retry that should not have happened.
shim_set ssh_busy_ports ''
# THE ASK, NOT ONLY THE CONCLUSION (#267): the publish says what the supervisor decided, and only
# ssh.log says the master was asked at all.
assert_eq "busy:the-refused-ask-is-in-the-log" "1" "$(busy_asks)"
# ...AND THE MASTER WAS ASKED WHETHER IT IS ALIVE before the port was called busy (#339): a dead
# master refuses a forward exactly as a taken port does, so without this check "busy" is a guess.
assert_eq "busy:the-master-was-asked-before-the-port-was-called-busy" "1" \
          "$(grep -cF -- '-O check ' "$SHIM/ssh.log" 2>/dev/null)"

if wait_until 15 sup_published 'refused=3001:busy,21500:v6lo'; then
    pass "busy:the-anchor-frame-inside-the-cooldown-was-read"
else
    fail "busy:the-anchor-frame-inside-the-cooldown-was-read" \
"the frame that adds 21500 was never published, so the count below would be read before the
frames it is about.
publishes:
$(sup_publishes)"
fi
assert_eq "busy:a-busy-port-is-not-asked-again-inside-its-cooldown" "1" "$(busy_asks)"

if wait_until 15 sup_published 'up=3000:lo,3001:lo refused=21500:v6lo'; then
    pass "busy:a-busy-port-is-forwarded-once-its-cooldown-ends"
else
    fail "busy:a-busy-port-is-forwarded-once-its-cooldown-ends" \
"the refusal was lifted and $COOLDOWN frames went by, and 3001 was never forwarded: busy did not
clear itself.
publishes:
$(sup_publishes)
ssh.log:
$(shim_ssh_log)"
fi
assert_eq "busy:it-was-asked-exactly-twice" "2" "$(busy_asks)"
sup_reap

# ─── a master killed with SIGKILL is gone, not busy  (#339) ──────────────────────
# A MASTER KILLED WITH SIGKILL CANNOT REMOVE ITS SOCKET. The supervisor's only witness was the
# socket, so after one -- the OOM killer, a stray `kill -9` -- it went on saying healthy with the
# dead forwards up, and every NEW port was refused by the dead master and published `busy`:
# "another program on your own computer is using that port". Measured live: exactly that.
#
# `kill -9` OF THE FAKE'S HOLDER IS THAT DEATH: the socket file stays and nothing answers on it,
# which is what OpenSSH 10.2 does (lib/ssh-master-fake.py). Its own two controls come first --
# the pid is gone, the socket is not -- because each is what makes this a SIGKILL rather than a
# clean exit, and the #338 case above already covers the clean one.
holder_gone() { ! kill -0 "$1" 2>/dev/null; }
# The same sequence reading as sup_published_after_gone, for whatever up/refused a case expects.
sup_healthy_after_gone() {            # sup_healthy_after_gone NEEDLE
    sup_publishes | do_awk -v n="$1" '/state=master-unresponsive/ { g = 1; next }
                                       g && /state=healthy/ && index($0, n) { f = 1 }
                                       END { exit !f }'
}
ssh_log_since() {                     # ssh_log_since LINE PATTERN -> how many asks after LINE
    tail -n +"$(( $1 + 1 ))" "$SHIM/ssh.log" 2>/dev/null | grep -cF -- "$2"
}

# ─── ...found by the forward that asks it, when there is no pidfile ──────────────
# NO PIDFILE, which is what tunnel_record_pid leaves when it cannot learn a pid, so the per-tick
# pid check is blind here and the only witness is a forward. The frame after the death adds THREE
# new ports: the first asks the dead master and is answered "gone"; the other two must not be
# asked at all. That is the whole cost of a dead socket -- one forward and one -O check a tick --
# and it is read during the STALL after that frame, before the next one could ask again.
shim_new
shim_fake_ssh
DEVT="$(launcher --dev-tunnel)"
SUP_PIDFILE="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "suppid" { print $2 }')"
CTL="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "ctl" { print $2 }')"
shim_ssh_master "$CTL"
H1="$(shim_ssh_master_pid "$CTL")"
assert_ne "dead:the-master-has-a-pid-to-kill" "" "$H1"
shim_watch 'cs193v-portwatch 1' \
           'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
           'STALL 4' \
           'BEGIN 5' '3000:lo' '3001:lo' '3002:lo' '3003:lo' '21500:v6lo' 'END' \
           'STALL 4' \
           'BEGIN 5' '3000:lo' '3001:lo' '3002:lo' '3003:lo' '21500:v6lo' 'END' \
           'STALL 20'
sup_start "$SHIM/sup-kill-nopid.out"
assert_ok "dead:the-no-pidfile-loop-started" wait_until 10 sup_up
if wait_until 15 sup_published 'up=3000:lo refused=21500:v6lo'; then
    pass "dead:the-port-was-up-before-the-master-was-killed"
else
    fail "dead:the-port-was-up-before-the-master-was-killed" \
"3000 was never published as up, so nothing below is about a master dying.
ssh.log:
$(shim_ssh_log)"
fi
BASE="$(wc -l < "$SHIM/ssh.log" | do_tr -d ' ')"
kill -9 "$H1" 2>/dev/null
assert_ok "dead:the-killed-master-is-gone" wait_until 5 holder_gone "$H1"
assert_ok "dead:a-killed-master-leaves-its-socket" test -S "$CTL"
if wait_until 15 sup_published 'state=master-unresponsive'; then
    pass "dead:a-killed-master-is-published-gone"
else
    fail "dead:a-killed-master-is-published-gone" \
"the master was killed with its socket left behind, three new ports were asked for, and nothing
was published as gone.
publishes:
$(sup_publishes)
its output:
$(cat "$SHIM/sup-kill-nopid.out" 2>/dev/null)"
fi
assert_contains "dead:a-killed-master-is-published-with-nothing-up" 'up= refused=21500:v6lo' \
                "$(sup_publishes | grep -F 'state=master-unresponsive' | head -1)"
assert_not_contains "dead:no-port-of-a-dead-master-is-called-busy" ':busy' "$(sup_publishes)"
assert_says "dead:the-supervisor-says-a-forward-found-it-gone" "a forward found nothing answering" \
            "$(cat "$SHIM/sup-kill-nopid.out" 2>/dev/null)"
assert_eq "dead:the-dead-master-is-asked-one-forward" "1" "$(ssh_log_since "$BASE" '-O forward ')"
assert_eq "dead:the-dead-master-is-asked-one-check" "1" "$(ssh_log_since "$BASE" '-O check ')"
# ...AND IT COMES BACK the way --reset-tunnel brings it back: a new socket, still no pidfile.
rm -f "$CTL"
shim_ssh_master "$CTL"
if wait_until 15 sup_healthy_after_gone 'up=3000:lo,3001:lo,3002:lo,3003:lo refused=21500:v6lo'; then
    pass "dead:a-replaced-master-carries-every-port-again"
else
    fail "dead:a-replaced-master-carries-every-port-again" \
"a new master came up after the dead one and the next frame did not forward all four ports.
publishes:
$(sup_publishes)"
fi
sup_reap

# ─── ...and found by its pid, with no new port to ask about ──────────────────────
# THE HALF THE FORWARD CANNOT SEE: the ports are all forwarded already, so no frame asks the
# master anything and the state file went on saying healthy with 3000 up. The pidfile is written
# BEFORE the supervisor starts, the way tunnel_start leaves one; written after, the pidfile change
# would reset the state and the re-forward of 3000 would find the death instead, through the path
# the case above covers, and this would pass with the pid check deleted.
#
# THE RESTART IS MADE TO FAIL (#343): a death proved by the pid is one the supervisor now puts
# back, and this case is about the state between -- what is published while there is no master.
# The section after this one lets the restart succeed.
shim_new
shim_fake_ssh
DEVT="$(launcher --dev-tunnel)"
SUP_PIDFILE="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "suppid" { print $2 }')"
CTL="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "ctl" { print $2 }')"
MPIDFILE="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "pid" { print $2 }')"
shim_ssh_master "$CTL"
H1="$(shim_ssh_master_pid "$CTL")"
printf '%s\n' "$H1" > "$MPIDFILE"
shim_touch ssh_start_fails
shim_watch 'cs193v-portwatch 1' \
           'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
           'STALL 4' \
           'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
           'STALL 4' \
           'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
           'STALL 20'
sup_start "$SHIM/sup-kill-pid.out"
assert_ok "dead:the-pidfile-loop-started" wait_until 10 sup_up
if wait_until 15 sup_published 'up=3000:lo refused=21500:v6lo'; then
    pass "dead:the-port-was-up-before-the-named-master-was-killed"
else
    fail "dead:the-port-was-up-before-the-named-master-was-killed" \
"3000 was never published as up, so nothing below is about a master dying.
ssh.log:
$(shim_ssh_log)"
fi
kill -9 "$H1" 2>/dev/null
assert_ok "dead:the-named-master-is-gone" wait_until 5 holder_gone "$H1"
if wait_until 15 sup_published 'state=master-unresponsive'; then
    pass "dead:a-killed-master-is-found-with-no-new-port"
else
    fail "dead:a-killed-master-is-found-with-no-new-port" \
"the pidfile's master was killed and the next frame published nothing: the state file still says
healthy, with 3000 up.
publishes:
$(sup_publishes)"
fi
assert_contains "dead:it-is-published-with-nothing-up" 'up= refused=21500:v6lo' \
                "$(sup_publishes | grep -F 'state=master-unresponsive' | head -1)"
assert_says "dead:the-supervisor-names-the-pid-that-died" "pid $H1 is no longer running" \
            "$(cat "$SHIM/sup-kill-pid.out" 2>/dev/null)"
# NOTHING WAS ASKED OF IT: found by the builtin, not by a forward.
assert_eq "dead:the-dead-master-is-not-asked-for-the-port" "1" \
          "$(grep -cF -- '-O forward -L 127.0.0.1:3000:127.0.0.1:3000' "$SHIM/ssh.log" 2>/dev/null)"
# ...AND IT COMES BACK the way --reset-tunnel leaves things: socket and pidfile both replaced.
rm -f "$CTL" "$MPIDFILE" "$SHIM/ssh_start_fails"
shim_ssh_master "$CTL"
shim_ssh_master_pid "$CTL" > "$MPIDFILE"
if wait_until 15 sup_healthy_after_gone 'up=3000:lo refused=21500:v6lo'; then
    pass "dead:a-replaced-named-master-is-published-healthy-again"
else
    fail "dead:a-replaced-named-master-is-published-healthy-again" \
"a new master and pidfile replaced the dead one and the next frame did not bring 3000 back.
publishes:
$(sup_publishes)"
fi
assert_eq "dead:the-replacement-is-asked-for-the-port" "2" \
          "$(grep -cF -- '-O forward -L 127.0.0.1:3000:127.0.0.1:3000' "$SHIM/ssh.log" 2>/dev/null)"
sup_reap

# ─── a master that dies is restarted by the supervisor  (#343) ─────────────────
# WHAT USED TO NEED --reset-tunnel. A master that died -- ServerAlive giving up, the OOM killer
# -- stayed dead until a student was told to run something, and most of them never are. The
# supervisor that notices the death now starts a new master itself, but only for a death PROVED by
# the pidfile's pid: a socket that has merely gone, or a forward that fails, can both happen with
# the master still alive, and starting another then would strand it holding host ports.
#
# ONE STREAM SHAPE FOR ALL FOUR CASES: a frame, a STALL in which the case does its damage, frames
# for the supervisor to react to, and an anchor frame adding 21501 that changes the publish, so
# "how many starts" is counted after a frame demonstrably processed after every start it is
# counting. The start is the master's own `-f` line in ssh.log, counted from a baseline taken
# after the case's own shim_ssh_master, which logs one too.
restart_stream() {
    shim_watch 'cs193v-portwatch 1' \
               'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
               'STALL 4' \
               'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
               'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
               'BEGIN 2' '3000:lo' '21500:v6lo' 'END' \
               'BEGIN 3' '3000:lo' '21500:v6lo' '21501:v6lo' 'END' \
               'STALL 20'
}
restart_setup() {                     # restart_setup NAME -> SHIM, CTL, MPIDFILE, H1, BASE; output in $SHIM/NAME
    shim_new
    shim_fake_ssh
    DEVT="$(launcher --dev-tunnel)"
    SUP_PIDFILE="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "suppid" { print $2 }')"
    CTL="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "ctl" { print $2 }')"
    MPIDFILE="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "pid" { print $2 }')"
    shim_ssh_master "$CTL"
    H1="$(shim_ssh_master_pid "$CTL")"
    printf '%s\n' "$H1" > "$MPIDFILE"
    BASE="$(wc -l < "$SHIM/ssh.log" | do_tr -d ' ')"
    restart_stream
    # A NAME, NOT A PATH: the caller's "$SHIM/..." would expand before the shim_new above, and the
    # supervisor's output would land in the previous case's shim.
    sup_start "$SHIM/$1"
    wait_until 10 sup_up
}
starts_since_base() { ssh_log_since "$BASE" '-f -N -M -S '; }
the_anchor() { sup_published 'refused=21500:v6lo,21501:v6lo'; }

# ─── ...one killed with SIGKILL ──────────────────────────────────────────────────
restart_setup sup-restart-kill.out
if wait_until 15 sup_published 'up=3000:lo refused=21500:v6lo'; then
    pass "restart:the-port-was-up-before-the-master-was-killed"
else
    fail "restart:the-port-was-up-before-the-master-was-killed" "3000 was never published as up.
ssh.log:
$(shim_ssh_log)"
fi
kill -9 "$H1" 2>/dev/null
assert_ok "restart:the-killed-master-is-gone" wait_until 5 holder_gone "$H1"
if wait_until 15 sup_healthy_after_gone 'up=3000:lo refused=21500:v6lo'; then
    pass "restart:a-killed-master-is-replaced-without-a-reset"
else
    fail "restart:a-killed-master-is-replaced-without-a-reset" \
"the master was killed and the supervisor never brought forwarding back: no healthy publish with
3000 up followed the gone one.
publishes:
$(sup_publishes)
its output:
$(cat "$SHIM/sup-restart-kill.out" 2>/dev/null)"
fi
H2="$(cat "$MPIDFILE" 2>/dev/null)"
assert_ne "restart:the-pidfile-names-a-new-master" "$H1" "${H2:-$H1}"
# THE PIDFILE'S MASTER IS THE ONE ON THE SOCKET, not merely a new number: a pidfile naming some
# other process would pass the line above and leave the next death unprovable.
assert_eq "restart:the-new-master-is-the-one-answering" "${H2:-none}" "$(shim_ssh_master_pid "$CTL")"
assert_eq "restart:the-new-master-is-asked-for-the-port" "2" \
          "$(grep -cF -- '-O forward -L 127.0.0.1:3000:127.0.0.1:3000' "$SHIM/ssh.log" 2>/dev/null)"
assert_says "restart:the-supervisor-says-it-restarted-the-master" "has been restarted" \
            "$(cat "$SHIM/sup-restart-kill.out" 2>/dev/null)"
sup_reap

# ─── ...one that exits cleanly, as ServerAlive makes it ───────────────────────
# TERM IS THE CLEAN EXIT a case can cause: the holder removes its socket and goes, as a master does
# when ServerAlive gives up -- or `-O exit`, or a plain TERM. The pid going is waited for inside
# the STALL, so the frames after it see a death proved rather than a socket that has merely gone.
restart_setup sup-restart-term.out
wait_until 15 sup_published 'up=3000:lo refused=21500:v6lo' || true
kill "$H1" 2>/dev/null
assert_ok "restart:the-exited-master-is-gone" wait_until 5 holder_gone "$H1"
assert_fail "restart:an-exited-master-takes-its-socket" test -S "$CTL"
if wait_until 15 sup_healthy_after_gone 'up=3000:lo refused=21500:v6lo'; then
    pass "restart:an-exited-master-is-replaced-without-a-reset"
else
    fail "restart:an-exited-master-is-replaced-without-a-reset" \
"the master exited cleanly and the supervisor never brought forwarding back.
publishes:
$(sup_publishes)
its output:
$(cat "$SHIM/sup-restart-term.out" 2>/dev/null)"
fi
sup_reap

# ─── ...and one that cannot be restarted is tried once, then left to the student ─
# ONE ATTEMPT PER DEATH, and the count is the assertion: a failed start leaves no pidfile, so no
# later frame can prove another death. A supervisor that retried on "gone" instead would start a
# master every frame for as long as the failure lasted -- an ssh and a podman exec a second.
restart_setup sup-restart-fails.out
wait_until 15 sup_published 'up=3000:lo refused=21500:v6lo' || true
shim_touch ssh_start_fails
kill -9 "$H1" 2>/dev/null
assert_ok "restart:the-unrestartable-master-is-gone" wait_until 5 holder_gone "$H1"
if wait_until 15 the_anchor; then
    pass "restart:the-frames-after-a-failed-restart-were-read"
else
    fail "restart:the-frames-after-a-failed-restart-were-read" \
"the anchor frame was never published, so the count below would be read too early.
publishes:
$(sup_publishes)"
fi
assert_eq "restart:a-master-that-will-not-start-is-tried-once" "1" "$(starts_since_base)"
assert_contains "restart:it-is-still-published-gone" 'state=master-unresponsive' \
                "$(sup_publishes | tail -1)"
assert_says "restart:the-supervisor-says-to-reset" "could not be restarted; run cs193v --reset-tunnel" \
            "$(cat "$SHIM/sup-restart-fails.out" 2>/dev/null)"
sup_reap

# ─── ...but a socket that has merely gone, under a master still alive, is not a death ─
# THE CASE THE RESTART MUST NOT FIRE ON. Something unlinked the socket -- a TMPDIR cleaner, a hand
# -- and the master is still running, holding its forwards. Starting another would remove nothing
# the old one holds and strand it, alive, under a socket nobody can reach; the new master's
# forwards would then find those host ports busy. So: published gone, and no start at all.
restart_setup sup-restart-unlinked.out
wait_until 15 sup_published 'up=3000:lo refused=21500:v6lo' || true
rm -f "$CTL"
if wait_until 15 the_anchor; then
    pass "restart:the-frames-after-an-unlinked-socket-were-read"
else
    fail "restart:the-frames-after-an-unlinked-socket-were-read" \
"the anchor frame was never published, so the count below would be read too early.
publishes:
$(sup_publishes)"
fi
assert_eq "restart:a-live-master-is-not-replaced" "0" "$(starts_since_base)"
assert_ok "restart:the-live-master-is-still-running" kill -0 "$H1"
sup_reap

# ─── ...and a pidfile naming the wrong process is repaired, not obeyed ──────────
# THE ONE WAY THE PROOF CAN BE WRONG: a pidfile naming something other than the master -- nothing
# has been seen to write one, but tunnel_record_pid has a ps fallback that could. kill -0 then
# says "dead" about a healthy master. The restart asks the master first, and when it answers, the
# pidfile is rewritten from that answer and nothing is started: a second master beside a live one
# would strand the first, holding host ports. The wrong pid here is a process this case started
# and killed, so it is certainly not running.
restart_setup sup-restart-wrongpid.out
wait_until 15 sup_published 'up=3000:lo refused=21500:v6lo' || true
sleep 60 >/dev/null 2>&1 &
WRONG=$!
kill -9 "$WRONG" 2>/dev/null; wait "$WRONG" 2>/dev/null
printf '%s\n' "$WRONG" > "$MPIDFILE"
if wait_until 15 the_anchor; then
    pass "restart:the-frames-after-a-wrong-pidfile-were-read"
else
    fail "restart:the-frames-after-a-wrong-pidfile-were-read" \
"the anchor frame was never published, so the count below would be read too early.
publishes:
$(sup_publishes)"
fi
assert_eq "restart:a-live-master-behind-a-wrong-pidfile-is-not-replaced" "0" "$(starts_since_base)"
assert_eq "restart:the-pidfile-is-rewritten-from-the-master-itself" "$H1" \
          "$(cat "$MPIDFILE" 2>/dev/null)"
assert_contains "restart:it-is-published-healthy-again" 'state=healthy' "$(sup_publishes | tail -1)"
sup_reap

# ─── --reset-tunnel stops the supervisor before it touches the master  (#343) ───
# ONE WRITER AT A TIME. The supervisor now starts masters, so --reset-tunnel -- which kills one and
# starts another -- has to stop it first, or the two race: each starts a master, and one is
# stranded under a socket the other deleted. Before #343 it left the supervisor running, and
# tunnel_sup_start returned early because one was alive.
#
# WHAT THIS CAN AND CANNOT SEE. It sees that the reset ends with the old supervisor stopped and a
# new one in its place -- red before #343, which left the old one running. It cannot see WHEN in the
# reset the stop happens: ensure_tunnel's own stop catches the supervisor too, once the reset has
# killed the master, and the race the early stop exists for -- a tick landing between the kill and
# the new start -- cannot be staged on demand. Measured: with the reset's own stop deleted, this
# stays green. The ORDER is 10-static.sh's supervisor:reset-tunnel-stops-the-supervisor-first.
#
# THE OLD SUPERVISOR IS KEPT ALIVE BY ITS STREAM, and the new one gets its own, swapped in with mv:
# the old watcher keeps reading the inode it opened, and the path still exists, so its STALL goes
# on. Removing watch_out instead ends that STALL, the old supervisor exits on end-of-stream within
# a second, and "it is gone afterwards" passes with nothing having stopped it. Hence the status
# too: a supervisor TERMinated by tunnel_sup_stop exits by signal, one whose stream ended exits 0.
shim_new
shim_fake_ssh
shim_set state running
DEVT="$(launcher --dev-tunnel)"
SUP_PIDFILE="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "suppid" { print $2 }')"
CTL="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "ctl" { print $2 }')"
MPIDFILE="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "pid" { print $2 }')"
SUPLOG="$(printf '%s\n' "$DEVT" | do_awk -F'\t' '$1 == "suplog" { print $2 }')"
shim_ssh_master "$CTL"
shim_ssh_master_pid "$CTL" > "$MPIDFILE"
# What a supervisor had written before the reset, which the reset must not destroy (#252).
printf 'the supervisor before the reset\n' > "$SUPLOG"
shim_watch 'cs193v-portwatch 1' 'BEGIN 1' '21500:v6lo' 'END' 'STALL 25'
sup_start "$SHIM/sup-reset-old.out"
OLD_SUP="$SUP_PID"
wait_until 10 sup_up || true
wait_until 15 sup_published 'refused=21500:v6lo' || true
assert_ok "reset:the-old-supervisor-runs-until-the-reset" kill -0 "$OLD_SUP"
printf '%s\n' 'cs193v-portwatch 1' 'BEGIN 1' '21501:v6lo' 'END' 'STALL 25' > "$SHIM/watch_out.next"
mv -f "$SHIM/watch_out.next" "$SHIM/watch_out"
reset_out="$(launcher --reset-tunnel)"
NEW_SUP="$(cat "$SUP_PIDFILE" 2>/dev/null)"
SUP_PIDS="$SUP_PIDS $NEW_SUP"
assert_says_key "reset:the-reset-says-it-finished" status.tunnel-reset "$reset_out"
wait "$OLD_SUP" 2>/dev/null; OLD_RC=$?
if [ "$OLD_RC" -gt 128 ]; then
    pass "reset:the-old-supervisor-was-stopped"
else
    fail "reset:the-old-supervisor-was-stopped" \
"the supervisor running before --reset-tunnel exited $OLD_RC rather than by a signal, so nothing
stopped it: it ran until its own stream ran out, alongside the reset's.
its output:
$(cat "$SHIM/sup-reset-old.out" 2>/dev/null)"
fi
assert_ne "reset:a-new-supervisor-replaced-it" "$OLD_SUP" "${NEW_SUP:-$OLD_SUP}"
# THE OLD LOG IS KEPT, one deep: the reset is the moment a student is sent to, and deleting the
# log there destroyed the only record of why forwarding had stopped (#252).
assert_contains "reset:the-last-supervisor-log-is-kept" 'the supervisor before the reset' \
                "$(cat "$SUPLOG.prev" 2>/dev/null)"
sup_reap

# ─── a course folder with hostile characters in its name (#530, #531, #532, #534) ───────────
# Everything above runs from a copy at a plain path, which is the one shape a course folder is not
# promised to have: the installer lets a student type any directory (MANUAL §134.9), and nothing
# stops them moving it. So this block runs the same verbs from a copy under HOSTILE_NAME, and at
# each place the launcher hands its own path to another program's parser -- awk's -v, podman's CSV
# readings of --mount and -f, buildah's overlay over the build context, ssh's option tokenizer --
# asserts what that program received rather than what the launcher meant to send.
HCOPY="$(repo_copy "$HOSTILE_NAME")"
LAUNCHER_DIR="$HCOPY"
# Guarded, or a repo_copy that ignored its argument would run every case below from a plain path
# and pass them all.
assert_eq "hostile:the-copy-is-under-the-hostile-name" "$HOSTILE_NAME" "${HCOPY##*/}"

# #530: THE PARSE FINDS THE SAME RECIPE FROM HERE. It opens the Containerfile by path, and awk's -v
# turned a backslash in that path into an escape -- so from this folder it found nothing, and a
# build named no step. A build now parses build_image's copy under TMPDIR (#532, below), which
# leaves --dev-steps the one caller still handed the course folder's own path.
assert_eq "hostile:dev-steps-parses-what-the-plain-copy-parses" \
          "$("$COPY/cs193v" --dev-steps)" "$("$HCOPY/cs193v" --dev-steps)"

# THE src= OF THE RECORDED --mount WHOSE dst= IS $1, read as one CSV record the way podman reads the
# word (encoding/csv, in podman 4.9 and 6 alike), each field split at its first `=`. Bytes in and
# bytes out, so the comparison is byte for byte whatever the locale. Prints nothing when no mount
# has that destination or the word is not one CSV record -- neither of which is the path.
#
# PYTHON'S csv IS LAXER THAN GO'S, so this is not podman's decoder exactly: it takes a `"` inside an
# unquoted field as a literal where Go refuses the record, and keeps a CR before LF where Go drops
# it. Neither lets a broken mount through here, because HOSTILE_NAME has a comma and no CR, and an
# unquoted src= splits at the comma whatever else it does. A name without a comma would need more.
mount_src() {                         # mount_src DST
    python3 -c '
import csv, glob, io, sys
for p in sorted(glob.glob(sys.argv[1] + "/mount.*")):
    text = open(p, "rb").read().decode("utf-8", "surrogateescape")
    try:
        rows = list(csv.reader(io.StringIO(text, newline=""), strict=True))
    except csv.Error:
        continue
    if len(rows) != 1:
        continue
    kv = dict(f.split("=", 1) for f in rows[0] if "=" in f)
    if kv.get("dst") == sys.argv[2]:
        sys.stdout.buffer.write(kv.get("src", "").encode("utf-8", "surrogateescape"))
        break
' "$SHIM" "$1"
}

# #531: ALL THREE BIND MOUNTS, not just the workspace. The two key mounts come out of the same
# course folder too, and each hands run_bind a path of its own -- one of them with `.pub` added.
shim_new
launcher --rebuild >/dev/null
assert_eq "hostile:rebuild-created-a-container" "1" "$(shim_count '^run ')"
assert_eq "hostile:workspace-mount-src-arrives-whole" "$HCOPY/projects" \
          "$(mount_src /home/student/projects)"
assert_eq "hostile:user-key-mount-src-arrives-whole" "$HCOPY/.config/tunnel-key.pub" \
          "$(mount_src /home/student/.ssh/authorized_keys)"
assert_eq "hostile:host-key-mount-src-arrives-whole" "$HCOPY/.config/tunnel-host-key" \
          "$(mount_src /etc/ssh/cs193v_host_ed25519_key)"

# #532: THE BUILD RUNS FROM A COPY UNDER TMPDIR, and leaves none behind. podman reads -f as a CSV
# list and podman 6 lays an overlay over the context whose mount options are comma-separated, so
# neither may name the course folder. The copy is only visible from inside the fake -- the
# launcher removes it again -- which is why the fake records where it was told to build from and
# whether Containerfile and files/ were there at the time.
#
# PASSES ONLY FOR A COPY UNDER THIS SHIM'S TMPDIR that has gone again. A build that ran from the
# course folder fails here too, rather than passing because the folder still exists.
ctx_gone() {                          # ctx_gone NAME
    local ctx
    ctx="$(cat "$SHIM/build_context" 2>/dev/null)"
    case "$ctx" in
        "$SHIM/tmp/"?*) assert_no_file "$1" "$ctx" ;;
        *)              fail "$1" "the build did not run from a copy under TMPDIR: ${ctx:-no build ran}" ;;
    esac
}
shim_new
shim_set image_exists no
launcher --rebuild >/dev/null
assert_eq "hostile:a-missing-image-is-built" "1" "$(shim_count '^build ')"
ctx="$(cat "$SHIM/build_context" 2>/dev/null)"
assert_eq "hostile:build-file-is-the-copied-containerfile" "$ctx/Containerfile" \
          "$(cat "$SHIM/build_file" 2>/dev/null)"
assert_eq "hostile:build-context-held-what-copy-reads" "yes" \
          "$(cat "$SHIM/build_context_complete" 2>/dev/null)"
ctx_gone "hostile:no-copy-is-left-after-a-build"
# ...AND IT WENT AS THE BUILD SUCCEEDED, not at exit. --rebuild exits a moment later either way, but
# the bare launch builds and then holds a session open; the fake looks when the container is made.
assert_eq "hostile:the-copy-is-gone-before-the-container-is-made" "gone" \
          "$(cat "$SHIM/build_context_at_run" 2>/dev/null)"
# THE LABEL STILL DESCRIBES THE RECIPE ON DISK. The hash is taken from the copy, and recipe_moved
# takes it from the course folder: if those two ever disagree, every launch offers a rebuild that
# changes nothing. The fake stamps the label the build was handed, so a second --rebuild with the
# image present must recreate without building.
shim_set image_exists yes
launcher --rebuild >/dev/null
assert_eq "hostile:the-built-label-matches-the-recipe" "1" "$(shim_count '^build ')"

# ...AND NONE AFTER A FAILED ONE, whose way out is die() and the EXIT trap rather than a return.
# A failed build is retried first, and THE METER READS THE COPY on every attempt: the fake empties
# the course folder's Containerfile during the first, as an edit saved mid-build would, so a retry
# that parsed the course folder rather than the copy would find no instructions and name no step.
shim_new
shim_set image_exists no
shim_set build_rc 1
shim_set build_clobber "$HCOPY/.private/Containerfile"
stage_build_out
out="$(launcher --rebuild)"
# Guarded, or a knob that did nothing would leave both copies alike and this would pass on either.
assert_eq "hostile:the-fake-emptied-the-course-recipe" "0" \
          "$(wc -c < "$HCOPY/.private/Containerfile" | do_tr -d ' ')"
cp "$COPY/.private/Containerfile" "$HCOPY/.private/Containerfile"
assert_says_key "hostile:the-failed-build-is-reported" err.build-failed "$out"
ctx_gone "hostile:no-copy-is-left-after-a-failed-build"
assert_eq "hostile:the-build-was-retried" "3" "$(shim_count '^build ')"
assert_match "hostile:the-retries-are-on-the-meter" "\] +[0-9]+/$steps .*\(retrying: 2/2\)" "$out"
assert_eq "hostile:no-step-is-left-unnamed-on-a-retry" "0" "$(unnamed_frames "$out")"

# ...NOR AFTER ONE INTERRUPTED THE WAY A STUDENT INTERRUPTS IT: SIGINT to the whole process group,
# so the fake build, the tee and the meter go too, as they do on a Ctrl-C. Started directly rather
# than through `launcher`, whose function body would put a subshell between $! and the launcher.
#
# THROUGH python, BECAUSE THIS SUITE MAY ALREADY BE IGNORING SIGINT. A two-lane run starts the
# cheap lane with `&` and no job control, so every suite in it inherits SIGINT ignored, and a shell
# can neither trap nor reset a signal that was ignored when it started. The first version of this
# used `set -m`, which only stops bash adding that ignore at its own `&`: measured, it passed under
# `-k 30-launcher-shim` and failed in a two-lane run, where the build ran to the end and the
# launcher exited 0. So python hands the launcher a student's SIGINT, and SIGPIPE and SIGXFSZ back
# too, which CPython ignores at startup and an exec keeps. setpgid gives it a group of its own in
# place -- an `&` child does not lead one, so $! is the group -- and leaves the suite's alone.
shim_new
shim_set image_exists no
shim_set build_delay 1
PATH="$SHIM:$PATH" python3 -c 'import os, signal, sys
for s in (signal.SIGINT, signal.SIGPIPE, signal.SIGXFSZ):
    signal.signal(s, signal.SIG_DFL)
os.setpgid(0, 0)
os.execv(sys.argv[1], sys.argv[1:])' "$HCOPY/cs193v" --rebuild </dev/null >"$SHIM/interrupted.out" 2>&1 &
ipid=$!
if wait_until 20 test -s "$SHIM/build_context"; then
    kill -INT -- "-$ipid" 2>/dev/null
    wait "$ipid" 2>/dev/null; irc=$?
    # 128+INT. Anything else and the signal missed the group, the build ran to the end, and the copy
    # went the way a successful build's does -- so the case below would pass without testing a thing.
    assert_eq "hostile:the-interrupt-reached-the-launcher" "130" "$irc"
    ctx_gone "hostile:no-copy-is-left-after-an-interrupted-build"
else
    kill -INT -- "-$ipid" 2>/dev/null; wait "$ipid" 2>/dev/null
    fail "hostile:the-interrupt-reached-the-launcher" "see below"
    fail "hostile:no-copy-is-left-after-an-interrupted-build" "no build started within 20s:
$(cat "$SHIM/interrupted.out")"
fi

# #534: SSH GETS AS FAR AS ITS PROXYCOMMAND. The tunnel's key and known-hosts file live in the
# course folder, and ssh tokenizes, %-expands and ${}-expands both: from this folder a quote or a
# % made it die parsing its own options, before it ever ran `podman exec ... sshd`. Real ssh,
# against fake podman, so the exec it asks for lands in argv.log and goes no further. (A space
# fails one step later, at the host key, which is the case after this one.)
shim_new
shim_set state running
launcher --reset-tunnel >/dev/null
assert_ne "hostile:ssh-reaches-its-proxycommand" "0" \
          "$(shim_count '^exec -i [^ ]+ /usr/sbin/sshd ')"

# ...AND THEN READS THE KNOWN-HOSTS FILE IT WAS MEANT TO. A space parses fine and fails here instead:
# ssh splits UserKnownHostsFile at whitespace, finds no key for cs193v-tunnel in either half, and
# refuses the host. Only a real key exchange can show that, so the fake hands this exec to a real
# sshd on this machine, serving the key pair the launcher generated -- copied to a plain path,
# because sshd_config reads paths with the same parser. That sshd runs as us and not as student,
# so the furthest a healthy connection gets is user authentication: "Permission denied" is the
# step just past the host key, which is the one being asserted. The fake finds sshd the same way.
SSHD_BIN="$(command -v sshd 2>/dev/null || printf '%s' /usr/sbin/sshd)"
if [ -x "$SSHD_BIN" ]; then
    shim_new
    launcher --rebuild >/dev/null     # the container's create is what generates the tunnel's keys
    shim_set state running
    mkdir "$SHIM/sshd"
    cp "$HCOPY/.config/tunnel-host-key" "$SHIM/sshd/host-key" && chmod 600 "$SHIM/sshd/host-key"
    cp "$HCOPY/.config/tunnel-key.pub" "$SHIM/sshd/authorized-keys"
    printf 'HostKey %s\nAuthorizedKeysFile %s\nUsePAM no\nStrictModes no\nPidFile none\nLogLevel DEBUG1\n' \
           "$SHIM/sshd/host-key" "$SHIM/sshd/authorized-keys" > "$SHIM/sshd/config"
    shim_set real_sshd "$SHIM/sshd/config"
    launcher --reset-tunnel >/dev/null
    tlog="$(launcher --dev-tunnel | do_awk -F'\t' '$1 == "log" { print $2 }')"
    assert_contains "hostile:ssh-gets-past-the-host-key" "Permission denied" "$(cat "$tlog" 2>/dev/null)"
    # ...OFFERING THE TUNNEL'S OWN KEY. "Permission denied" is where ssh ends with no key at all, too:
    # an -i it cannot open is a warning, not an error, so the check above passes without one. sshd at
    # DEBUG1 names the fingerprint of each key it is offered, even for a user it then refuses.
    fp="$(ssh-keygen -lf "$HCOPY/.config/tunnel-key.pub" | do_awk '{ print $2 }')"
    assert_contains "hostile:ssh-offers-the-tunnel-key" "pkblob ED25519 $fp" \
                    "$(cat "$SHIM/sshd.log" 2>/dev/null)"
else
    skip "hostile:ssh-gets-past-the-host-key" "no sshd on this machine to stand in for the container's"
    skip "hostile:ssh-offers-the-tunnel-key" "see above"
fi

LAUNCHER_DIR="$COPY"
