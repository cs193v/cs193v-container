#!/usr/bin/env bash
# TIER: unit
#
# The test harness's own hygiene, one property at a time. No podman, no image, no network.
#
# WHY THIS EXISTS AS ITS OWN SUITE. Nothing else here measures what a run COSTS the machine it
# runs on, and #76 is what that blind spot bought. repo_copy carried the developer's projects/
# into every fixture copy — 58 MB where the course tree is 780 KB — and then leaked all of them,
# because the snapshot it memoises and the directories it registers for cleanup were both plain
# variable assignments inside the `$( )` that every one of its callers wraps it in. 2.9 GB of a
# 3.7 GB tmpfs, and $CS193V_RESULTS lives on that same filesystem: the run that filled it went
# on printing PASS for results it had already failed to record.
#
# So the two halves below are one bug. What a fixture copy contains, and what happens when the
# file the summary is counted from cannot be written.
#
# A FIXTURE $REPO, NOT THE CHECKOUT. What a copy of the real tree contains depends on what the
# developer has been working in, so an assertion about it would pass or fail for reasons that
# have nothing to do with this code — and on a clean checkout the leak is invisible. The fixture
# carries one of each thing the exclusion list names, plus a payload big enough that a size
# assertion cannot be a near miss.
#
# EVERY CHECK BELOW ANSWERS WITH A LISTING, NOT WITH AN ABSENCE. `assert_no_file` on a copy that
# was never made passes, and so does a size ceiling measured with `du` on a missing directory —
# both were green against the broken code the first time this suite ran. The listing form cannot
# be satisfied by nothing having happened.

set -u
. "$(dirname -- "$0")/lib/assert.sh"

REAL_REPO="$REPO"
WORK="$(new_tmpdir)"
trap 'chmod 755 "$WORK/readonly" 2>/dev/null; rm -rf "$WORK"' EXIT

# EVERYTHING BELOW LANDS IN $WORK, the helpers' own scratch included: half the assertions here
# are "it left nothing behind", and against the real TMPDIR they would be asking a question
# about whatever else on this machine happens to write there. Exported BEFORE podman-shim.sh is
# sourced, because that reads TMPDIR once, at source time, to pin SHIM_HOST_TMPDIR.
export TMPDIR="$WORK"
. "$(dirname -- "$0")/lib/podman-shim.sh"

# What is in the scratch dir, as one line, so an assertion can be an equality rather than a
# handful of absences — which is the form that cannot pass because nothing happened. Names only:
# the pid tags and the random suffixes are the callers' business.
scratch_dirs() {                      # scratch_dirs PREFIX... -> matching names, sorted, spaced
    local p d
    for p in "$@"; do
        for d in "$WORK/$p".*; do
            [ -d "$d" ] && printf '%s\n' "${d##*/}"
        done
    done | LC_ALL=C sort | do_tr '\n' ' ' | sed 's/ *$//'
}
count_dirs() {                        # count_dirs PREFIX -> how many $WORK/PREFIX.* exist
    local d n=0
    for d in "$WORK/$1".*; do [ -d "$d" ] && n=$((n + 1)); done
    printf '%s' "$n"
}

# ─── the fixture ───────────────────────────────────────────────────────────────
# A REAL GIT REPOSITORY, because export_tree is `git archive` now (#115) and there is
# nothing for it to archive otherwise. It carries its own .gitattributes and .gitignore,
# mirroring the shapes the real repo uses, so what this suite proves is that the COPY HONOURS
# THE REPOSITORY'S OWN RULES -- which is a stronger statement than the hand-written exclusion
# list it replaced, and it is checked against a tree whose rules this file controls.
#
# NO COMMIT. `git add -A` populates an index, and write-tree/archive work from an index with no
# HEAD at all -- verified. A commit would need a user.name and user.email this fixture has no
# business caring about.
#
# core.excludesFile=/dev/null ON BOTH CALLS. `git add -A` consults the developer's GLOBAL
# excludes, so without this the fixture's contents -- and therefore this suite's verdict --
# depend on whose machine is running it.
FIX="$WORK/course"
mkdir -p "$FIX/.config" "$FIX/.private/tests/lib" "$FIX/.private/files" "$FIX/projects/bulk"
cp "$REAL_REPO/cs193v" "$FIX/cs193v"
printf -- '--hostname=probe\n'                          > "$FIX/.config/container.args"
printf 'a fresh checkout has this and nothing else\n'   > "$FIX/projects/.gitkeep"
printf 'FROM debian\n'                                  > "$FIX/.private/Containerfile"
printf '# the shared presentation layer\n'               > "$FIX/.private/files/ui.sh"
: > "$FIX/.private/tests/lib/assert.sh"
# A PLANTED STAFF DOCUMENT. Nothing names it in the fixture's .gitattributes, so the allowlist
# below is the only reason it does not reach the copy -- which is the property that matters when
# somebody adds the next one.
printf 'staff only\n'                                   > "$FIX/.private/README.md"
# The fixture's own rules, in the same shapes .gitattributes uses. BOTH files LINES: with either
# one alone the archive holds no files/ at all, so this fixture would pass a copy that shipped a
# course directory whose launcher cannot start. See .gitattributes for the measurement.
cat > "$FIX/.gitattributes" <<'FIXATTR'
/CLAUDE.md      export-ignore
/.gitattributes export-ignore
/.gitignore     export-ignore
/.private/**              export-ignore
/.private/Containerfile  -export-ignore
/.private/messages.txt   -export-ignore
/.private/files          -export-ignore
/.private/files/**       -export-ignore
FIXATTR
cat > "$FIX/.gitignore" <<'FIXIGNORE'
.config/tunnel-*
projects/*
!projects/.gitkeep
FIXIGNORE
# 8 MB, standing in for the node_modules tree the live tier leaves in projects/. Big enough
# that "the copy is small" means something, and free in a tmpfs.
dd if=/dev/zero of="$FIX/projects/bulk/node_modules.bin" bs=1024 count=8192 2>/dev/null

# THE FIVE FILES A CHECKOUT ACQUIRES THE FIRST TIME IT IS LAUNCHED. A fresh checkout has none
# of them, GitHub's archive endpoint holds none of them (they are git-ignored), and until they
# were in this fixture the assertion below could not have noticed a copy carrying them: it was
# measuring a tree with nothing to leak. They are all key material -- cs193v:1415
# says a private key must be generated per machine and never shipped, and a copy that arrives
# with one means tunnel_keys()'s `[ -f ] ||` guard skips the keygen in every test that follows.
printf 'PRIVATE KEY\n'          > "$FIX/.config/tunnel-key"
printf 'ssh-ed25519 pub\n'       > "$FIX/.config/tunnel-key.pub"
printf 'PRIVATE HOST KEY\n'     > "$FIX/.config/tunnel-host-key"
printf 'ssh-ed25519 hostpub\n'   > "$FIX/.config/tunnel-host-key.pub"
printf 'cs193v-tunnel ssh-ed25519 hostpub\n' > "$FIX/.config/tunnel-known-hosts"

git -c core.excludesFile=/dev/null init -q "$FIX"
( cd "$FIX" && git -c core.excludesFile=/dev/null add -A ) >/dev/null 2>&1
# BOTH, because `git add` is silenced above and a repository with an empty index archives to
# nothing -- which would satisfy several of the absences below by having staged no files at all.
assert_ok "fixture:is-a-git-repository" git -C "$FIX" rev-parse --git-dir
assert_ne "fixture:the-index-was-populated" "" "$(git -C "$FIX" ls-files | head -1)"

REPO="$FIX"

# ─── what a fixture copy of the course tree contains ───────────────────────────
D="$WORK/copy"
assert_ok "copy:succeeds" export_tree "$D"

# ONE EQUALITY FOR THE WHOLE TREE. Every property #76 is about is in this line, and every
# property #115 is about too: the launcher and the args file are there, .private/Containerfile
# and the whole of .private/files survive, .private/tests and .private/README.md do not, .git is
# gone, and projects/ holds .gitkeep and NOT the payload — which is what a student unpacks. The
# launcher would create projects/ if it were missing (`[ -d "$WORKSPACE" ] || mkdir -p`) and so
# would the installer, but a fixture that differs from a download is a fixture that can lie.
want="./.config ./.config/container.args ./.private ./.private/Containerfile"
want="$want ./.private/files ./.private/files/ui.sh ./cs193v ./projects ./projects/.gitkeep"
# .config/container.args IS in that list and the five tunnel files are NOT, and neither is the
# 8 MB payload under projects/ — all three because the fixture's .gitignore says so and
# `git archive` cannot see an ignored, untracked file. Nothing here names them to exclude, which
# is the point: the sixth one added is handled the day it appears.
#
# .gitattributes and .gitignore are absent from the copy as well, which is worth noticing —
# they are export-ignored in the fixture exactly as they are in the real repo, so this line
# also proves a rule can hide the file that declares it.
tree_of() {                           # tree_of DIR -> its relative paths, sorted, on one line
    ( cd "$1" 2>/dev/null && find . -mindepth 1 | LC_ALL=C sort | do_tr '\n' ' ' | sed 's/ *$//' )
}
assert_eq "copy:is-a-fresh-checkout-and-nothing-more" "$want" "$(tree_of "$D")"

# ...AND THE SAME TREE FROM A CHECKOUT WHOSE PATH IS HOSTILE (#436). export_tree lends git the
# checkout's object store as an alternate, and handing it over in GIT_ALTERNATE_OBJECT_DIRECTORIES
# -- a colon-separated list -- split a path with a colon in it in two, so the archive came out empty
# and every repo_copy with it.
HFIX="$WORK/$HOSTILE_NAME/fix"
mkdir -p "${HFIX%/*}"
cp -R "$FIX" "$HFIX"
# BACK-DATED, THEN REFRESHED, or git calls every entry racily clean -- written in the second the
# index was -- and `git add -u` re-hashes each file into the scratch store, so the alternate this
# case is about is never consulted and it passes against the bug (measured). A checkout that was
# cloned a while ago is not racy, and that is the shape that failed. -name, not -path "$HFIX/.git":
# find matches -path as a glob, and the [*?] in HOSTILE_NAME means that one never prunes.
find "$HFIX" -name .git -prune -o -type f -exec touch -t 202001010000 {} +
git -C "$HFIX" update-index -q --refresh
hfix_export() { ( REPO="$HFIX"; export_tree "$1" ); }
assert_ok "copy:succeeds-from-a-hostile-checkout-path" hfix_export "$WORK/copy-hostile"
assert_eq "copy:a-hostile-checkout-path-ships-the-same-tree" "$want" \
          "$(tree_of "$WORK/copy-hostile")"

# THE SIZE, not just the names. The listing above is the leak we know about; this is the one that
# catches whatever lands in the course directory next. 8 MB of payload in the fixture against a
# 2 MB ceiling, so it cannot fail narrowly — and a zero is a failure, not a pass, because that is
# what `du` on a directory that was never created reports.
size_kb="$(du -sk "$D" 2>/dev/null | awk '{print $1}')"
if [ -n "${size_kb:-}" ] && [ "$size_kb" -gt 0 ] && [ "$size_kb" -lt 2048 ]; then
    pass "copy:is-small"
else
    fail "copy:is-small" "du reports ${size_kb:-nothing} KB for $D"
fi
record "copy:size-kb" "${size_kb:-nothing}"

# ─── repo_copy, called the way its callers call it ─────────────────────────────
# THE `$( )` IS THE POINT OF THESE. Every call site is `COPY="$(repo_copy)"`, which is a
# subshell, so anything repo_copy keeps in a variable is thrown away the moment it returns:
# the memo never fired and every call re-tarred the tree, and shim_cleanup was never told
# about a single directory. Called any other way, these would test something no suite does.
A="$(repo_copy)"
B="$(repo_copy)"
assert_ne   "repo-copy:hands-out-a-fresh-directory"   "$A"        "$B"
assert_file "repo-copy:the-copy-holds-a-launcher"     "$B/cs193v"
assert_file "repo-copy:the-copy-holds-the-args-file"  "$B/.config/container.args"
assert_eq   "repo-copy:snapshots-once-across-subshells" "1" "$(count_dirs cs193v-snap)"
assert_eq   "repo-copy:one-directory-per-call"          "2" "$(count_dirs cs193v-repo)"

# ─── and cleanup removes every one of them ─────────────────────────────────────
# A SHIM MADE INSIDE A COMMAND SUBSTITUTION COUNTS, and this shape is not hypothetical:
# 25-installer.sh's run_with_tarball calls shim_new and is itself called as
# `out="$(run_with_tarball ...)"`, three times. Registering a directory in a variable there
# reaches nothing — the same subshell that hid repo_copy's copies — and the sweep found exactly
# those three sitting in /tmp after a green run.
shim_new
sub="$(shim_new; printf '%s' "$SHIM")"
assert_ok "cleanup:the-subshell-shim-was-really-made" test -d "$sub"
shim_cleanup
assert_eq "cleanup:removes-everything-it-made" "" "$(scratch_dirs cs193v-snap cs193v-repo cs193v-shim)"
# shim_new redirects TMPDIR into the shim it just made, and shim_cleanup has now deleted it —
# so the runner fixture further down would mktemp into a directory that no longer exists.
export TMPDIR="$WORK"

# ─── the sweep that covers a KILLED run ────────────────────────────────────────
# BY PID, NOT BY AGE, and that is the whole design. The scratch directory is shared — one /tmp,
# and CS193V_INSTANCE does not namespace it — so a second checkout of this repo on the same
# machine can have a run of these very suites working in there. A blanket glob would delete one
# of its directories mid-assertion. Each name carries the pid of the suite that made it, and "is
# that suite still alive" is the test.
#
# An untagged name — one from before the tag existed — is left alone rather than guessed at:
# there is nothing in it to ask a question of, and a wrong guess deletes a running suite's
# scratch directory.
sleep 30 & DEAD=$!; kill "$DEAD" 2>/dev/null; wait "$DEAD" 2>/dev/null
mkdir -p "$WORK/cs193v-shim.$DEAD.aaaaaa" "$WORK/cs193v-repo.$$.bbbbbb" "$WORK/cs193v-shim.XXXXXX"
assert_eq "sweep:counts-what-it-removed" "1" "$(shim_sweep_stale)"
assert_eq "sweep:removes-the-dead-suites-directory-and-only-that" \
          "cs193v-repo.$$.bbbbbb cs193v-shim.XXXXXX" \
          "$(scratch_dirs cs193v-snap cs193v-repo cs193v-shim)"
rm -rf "$WORK/cs193v-shim.XXXXXX" "$WORK/cs193v-repo.$$.bbbbbb"

# ─── a results file that cannot be written is FATAL, not silent ────────────────
# THE FAILURE THIS PREVENTS IS A WRONG NUMBER, not a lost line. run-tests.sh counts the file,
# never the screen, so a printf that fails and is ignored drops a result while the terminal
# still says PASS — and it drops FAIL as readily, so a full disk gets reported as `0 fail` by a
# run that then exits 0.
#
# A READ-ONLY DIRECTORY rather than /dev/full, which macOS does not have, and this suite runs
# on the bash 3.2 a TA's Mac ships. Root ignores the mode, so under uid 0 there is nothing here
# to measure. The needle is OUR sentence, not bash's own "Permission denied" — that one is
# printed today, by the version of this that loses the result and carries on.
if [ "$(id -u)" = 0 ]; then
    skip "emit:aborts-when-the-results-file-cannot-be-written" "root ignores a read-only directory"
else
    RO="$WORK/readonly"
    mkdir -p "$RO"
    chmod 555 "$RO"
    cat > "$WORK/child.sh" <<'CHILD'
set -u
. "$1"
pass "child:first"
pass "child:second"
CHILD
    out="$(CS193V_RESULTS="$RO/results.tsv" CS193V_SUITE=child \
           bash "$WORK/child.sh" "$TESTS_DIR/lib/assert.sh" 2>&1; printf '[rc=%s]' "$?")"
    assert_contains "emit:says-the-results-are-being-lost" "results are being LOST" "$out"
    assert_contains "emit:names-the-file-it-could-not-write" "$RO/results.tsv" "$out"
    assert_contains "emit:exits-97"                          "[rc=97]"        "$out"
    # It stops AT the first assertion: a suite that carried on would produce a transcript full
    # of results none of which reached the file.
    assert_not_contains "emit:stops-at-the-first-assertion"   "child:second"   "$out"
    chmod 755 "$RO"
fi

# ─── a suite that DIES must fail the run ───────────────────────────────────────
# `run_suite` is `bash "$1" || true` and the verdict is the FAIL count in the file, so a suite
# that exits without finishing — which is what _emit now does on a full disk — costs the run its
# results and nothing else. Driven against a COPY of the runner with two fake suites beside it,
# because run-tests.sh discovers suites from its own directory and the real tree must not
# contain a suite that exits non-zero.
RUN="$WORK/runner"
mkdir -p "$RUN"
cp "$TESTS_DIR/run-tests.sh" "$RUN/run-tests.sh"
# run-tests.sh sources lib/portable.sh from its OWN directory -- above the option loop, because
# that loop uses do_tr -- so a copy of the script alone cannot start. Symlinked rather than
# copied: this fixture is about the runner's behaviour, not the libraries'.
ln -s "$TESTS_DIR/lib" "$RUN/lib"
cat > "$RUN/01-fine.sh" <<'EOF'
# TIER: static
printf 'PASS\t01-fine.sh\tfake:finished\n' >> "$CS193V_RESULTS"
EOF
cat > "$RUN/02-dies.sh" <<'EOF'
# TIER: static
printf 'PASS\t02-dies.sh\tfake:got-this-far\n' >> "$CS193V_RESULTS"
exit 3
EOF
# And the whole chain, end to end, which is what #76 is actually about: a suite whose results
# file cannot be written dies at its first assertion, the runner names it, and the run fails.
# Each half is asserted above; this is the two of them wired together, driven for real.
cat > "$RUN/03-cannot-record.sh" <<'EOF'
# TIER: static
export CS193V_RESULTS=/nonexistent-cs193v-dir/results.tsv
. "$ASSERT_LIB"
pass "fake:this-cannot-be-recorded"
EOF
out="$(cd "$RUN" && NO_COLOR=1 ASSERT_LIB="$TESTS_DIR/lib/assert.sh" \
       bash ./run-tests.sh --tier static 2>&1; printf '[rc=%s]' "$?")"
# The suite's NAME appears in the header of any run, so the needle is the name AND what became
# of it. Today the whole run reports `0 fail` and exits 0 with a suite that died in it.
assert_match    "runner:names-the-suite-that-died"  '02-dies\.sh +exited 3' "$out"
assert_contains "runner:a-dead-suite-fails-the-run" "[rc=1]"                "$out"
# And it still reports what DID run: the point is a trustworthy number, not a blank verdict.
assert_contains "runner:still-counts-what-ran"      "2 pass"                "$out"
assert_match    "runner:names-the-one-that-could-not-record" '03-cannot-record\.sh +exited 97' "$out"
assert_contains "runner:says-results-were-lost"    "results were LOST"     "$out"

# ─── the runner, from a checkout whose path is hostile (#436) ─────────────────
# run-tests.sh KEPT ITS SUITE LIST AS ONE SPACE-JOINED STRING and split it unquoted, so from a
# checkout with a space anywhere in its path every suite came apart into fragments: --list printed a
# bogus row beside each one and put every podman-tier suite in the cheap lane, and each suite exited
# 127. The fixture above runs from $WORK, which has no space in it, so it could never see that.
#
# EACH ARM COVERS ITS OWN EXPANSION, which is what lets a mutation land on one line: --tier makes the
# runner derive the declared tiers, the default run has two lanes (the cheap lane's argv and the
# podman lane's run_lane), --serial has one, and --list prints. The fakes say where they ran from,
# so a suite that started but was handed the wrong path cannot pass as one that ran. Resolved
# physically, because that is how the runner names its own directory.
RSP="$WORK/$HOSTILE_NAME/tests"
mkdir -p "$RSP"
RSP="$(cd -- "$RSP" && pwd -P)"
cp "$TESTS_DIR/run-tests.sh" "$RSP/run-tests.sh"
ln -s "$TESTS_DIR/lib" "$RSP/lib"
for rsp_f in 01-cheap.sh:static 50-pod.sh:container; do
    { printf '# TIER: %s\n' "${rsp_f#*:}"
      printf '%s\n' 'printf "RAN-AS=[%s]\n" "$0"'
      printf 'printf "PASS\\t%s\\tfake:ran\\n" >> "$CS193V_RESULTS"\n' "${rsp_f%%:*}"
    } > "$RSP/${rsp_f%%:*}"
done
rsp_run() { ( cd "$RSP" && NO_COLOR=1 bash ./run-tests.sh "$@" 2>&1; printf '[rc=%s]' "$?" ); }
out="$(rsp_run --tier static,container)"
assert_contains "runner-path:two-lanes-run-the-cheap-suite-whole"  "RAN-AS=[$RSP/01-cheap.sh]" "$out"
assert_contains "runner-path:two-lanes-run-the-podman-suite-whole" "RAN-AS=[$RSP/50-pod.sh]"   "$out"
assert_contains "runner-path:two-lanes-count-both"                 "2 pass"                    "$out"
assert_contains "runner-path:two-lanes-pass"                       "[rc=0]"                    "$out"
out="$(rsp_run --serial --tier static,container)"
assert_contains "runner-path:one-lane-runs-the-cheap-suite-whole"  "RAN-AS=[$RSP/01-cheap.sh]" "$out"
assert_contains "runner-path:one-lane-runs-the-podman-suite-whole" "RAN-AS=[$RSP/50-pod.sh]"   "$out"
assert_contains "runner-path:one-lane-counts-both"                 "2 pass"                    "$out"
assert_contains "runner-path:one-lane-passes"                      "[rc=0]"                    "$out"
out="$(rsp_run --list)"
assert_eq "runner-path:list-names-each-suite-once-in-its-lane" \
          "cheap   static     01-cheap.sh
podman  container  50-pod.sh" "$(printf '%s\n' "$out" | sed '1d; /^\[rc=/d')"

# ─── a suite run DIRECTLY exits non-zero when an assertion failed (#394) ───────
# The runner above counts FAILs from the results file, so a suite that fails an assertion and exits
# 0 is still red there. Run directly -- which lib/assert.sh supports, and which a bisect or a
# `suite.sh && ...` gates on -- a suite exited with its LAST command's status: measured, PASS FAIL
# PASS returned 0 while the standalone trap printed `1 fail`.
#
# NO CS193V_RESULTS, because that is what a direct run is: the child makes its own results file in
# a TMPDIR of its own, says where, and the trap must remove exactly that. The clean control matters
# as much as the case: a trap that exited 1 whatever it counted would pass the first half.
#
# NOT YET FOR TWENTY SUITES, which is #393: a suite that installs an EXIT trap of its own replaces
# assert.sh's, so a direct run of one prints no totals and takes no status from them.
SA="$WORK/standalone"
mkdir -p "$SA/tmp"
cat > "$SA/suite.sh" <<'CHILD'
set -u
. "$1"
printf 'RESULTS=%s\n' "$CS193V_RESULTS"
[ -f "$CS193V_RESULTS" ] && printf 'RESULTS-EXISTED\n'
case "$2" in
    one-fail)   pass "sa:first"; fail "sa:second"; pass "sa:the-last-command-succeeds" ;;
    clean)      pass "sa:first" ;;
    own-status) fail "sa:first"; exit 3 ;;
    # A signal sent to yourself is acted on before the next command, so `:` and not a sleep.
    signalled)  fail "sa:first"; kill -s TERM $$; : ;;
    lost)       fail "sa:first"; rm -f "$CS193V_RESULTS" ;;
esac
CHILD
standalone() {                        # standalone SHAPE -> the direct run's output, then [rc=N]
    # The subshell's own stderr too: it is what reports "Terminated" for the signalled child.
    ( unset CS193V_RESULTS CS193V_SUITE CS193V_STANDALONE
      TMPDIR="$SA/tmp" NO_COLOR=1 bash "$SA/suite.sh" "$TESTS_DIR/lib/assert.sh" "$1" ) 2>&1
    printf '[rc=%s]' "$?"
}
out="$(standalone one-fail)"
assert_contains "standalone:a-failed-assertion-fails-the-run" "[rc=1]"                 "$out"
assert_contains "standalone:still-prints-its-totals"          "2 pass, 1 fail, 0 skip" "$out"
# A listing and a path rather than an absence alone: an empty $SA/tmp is also what a results file
# written somewhere else entirely would leave.
sa_results="$(printf '%s\n' "$out" | sed -n 's/^RESULTS=//p')"
case "$sa_results" in
    "$SA/tmp/"?*) pass "standalone:makes-its-results-file-in-its-own-TMPDIR" ;;
    *) fail "standalone:makes-its-results-file-in-its-own-TMPDIR" "it said: ${sa_results:-nothing}" ;;
esac
assert_contains "standalone:which-existed-while-it-ran"       "RESULTS-EXISTED"        "$out"
assert_eq       "standalone:and-is-removed-at-exit"           "" "$(run_checker ls -A "$SA/tmp")"
out="$(standalone clean)"
assert_contains "standalone:a-clean-run-still-exits-0"        "[rc=0]"                 "$out"
# A status the suite chose for itself is the more specific one, so it is kept: a require_* refusal
# is 1 already, and _emit's 97 is what run-tests.sh reads as "results were lost".
out="$(standalone own-status)"
assert_contains "standalone:a-status-of-its-own-is-kept"      "[rc=3]"                 "$out"
# And a signal's, which reaches the trap as `$?` = 0 and survives because bash re-raises it. So no
# change inside _standalone_summary can turn this red; a trap that CATCHES the signal can, and is
# the shape a shared EXIT trap for #393 is most likely to take -- measured, adding TERM to the
# trap's signal list here gives rc 1.
out="$(standalone signalled)"
assert_contains "standalone:a-signal-death-is-kept"           "[rc=$((128 + $(kill -l TERM)))]" "$out"
# A RESULTS FILE THAT IS GONE IS NOT A CLEAN RUN: the FAIL it held must not read as "0 fail".
out="$(standalone lost)"
assert_contains "standalone:a-lost-results-file-is-not-a-pass" "[rc=97]"               "$out"
assert_contains "standalone:and-it-says-so"                    "is gone"               "$out"

# ─── the ports fixture HARD-FAILS, and hands its ports back in a variable ──────
# #164, and the third time the subshell boundary has eaten something load-bearing here (#76 was
# repo_copy's memo, #79 the checkers). dyn_ports is the fixture every port assertion in
# 60-container.sh rests on, and it is the ONE library function that both emits a result and
# exits -- so the shape of its call site is the whole of whether that exit means anything.
# Wrapped in a `$( )` the exit ended the subshell, the suite carried on, and it recorded `PASS
# ports:a-port-bound-inside-reaches-the-host` with nothing forwarded and `PASS
# ports:no-forward-is-lan-exposed` -- the security property -- with an empty pid to filter on.
#
# SO THE PORTS COME BACK IN $DYN_PORTS AND NOT ON STDOUT. That is the half of the fix a test can
# hold: a fixture with no value to substitute cannot be wrapped in a `$( )` that looks like it
# works, and 10-static.sh's harness:no-exiting-helper-runs-in-a-subshell covers the call sites.
# The `> file` is a redirect and not a substitution, deliberately -- it isolates what dyn_ports
# printed without putting the banned shape in this file.
#
# THE TUNNEL IS FAKED AT THE SEAM dyn_ports READS IT THROUGH, because this suite is the unit tier:
# no podman, no container, and the real version of this needs a broken one. The carrying case
# keeps the REAL wait_until, which returns on its first poll; the failing case stubs it, because
# the real one would spend its full 30-second budget per port to tell us what we already set up.
# The port stub counts the AVOID list it is handed rather than incrementing a counter, for the
# reason this whole section exists: dyn_ports calls it as `p="$(dyn_free_port $got)"`, so a
# variable it bumped would be bumped in the subshell and both ports would come back 20000.
cat > "$WORK/dyn-carries.sh" <<'CHILD'
set -u
. "$1"
fwd_init()         { FWD_READY=1; }
dyn_free_port()    { printf '%s' "$((20000 + $#))"; }
dyn_serve()        { :; }
dyn_is_forwarded() { return 0; }
dyn_ports 2 > "$2"
printf 'DYN_PORTS=[%s]\n' "$DYN_PORTS"
printf 'REACHED-THE-END\n'
CHILD
out="$(CS193V_RESULTS="$WORK/dyn-carries.tsv" CS193V_SUITE=child NO_COLOR=1 \
       bash "$WORK/dyn-carries.sh" "$TESTS_DIR/lib/assert.sh" "$WORK/dyn-stdout" 2>&1)"
assert_contains "dynports:the-ports-come-back-in-a-variable" "DYN_PORTS=[20000 20001]" "$out"
# The one that was red. Its ports on stdout are what made `DYN2="$(dyn_ports 2)"` the natural
# thing to write, and $DYN_PORTS dead: set in the subshell, lost with it.
assert_eq       "dynports:and-not-on-stdout" "" "$(run_checker cat "$WORK/dyn-stdout")"
assert_contains "dynports:a-carried-port-does-not-stop-the-suite" "REACHED-THE-END" "$out"

cat > "$WORK/dyn-carries-nothing.sh" <<'CHILD'
set -u
. "$1"
fwd_init()         { FWD_READY=1; }
dyn_free_port()    { printf '%s' "$((20000 + $#))"; }
dyn_serve()        { :; }
fwd_owned_ports()  { :; }
podman()           { return 1; }
wait_until()       { return 1; }
dyn_ports 2
printf 'REACHED-THE-END\n'
CHILD
out="$(CS193V_RESULTS="$WORK/dyn-nothing.tsv" CS193V_SUITE=child NO_COLOR=1 \
       bash "$WORK/dyn-carries-nothing.sh" "$TESTS_DIR/lib/assert.sh" 2>&1; printf '[rc=%s]' "$?")"
assert_contains "dynports:a-tunnel-carrying-nothing-fails"      "require:dynports" "$out"
assert_contains "dynports:it-ends-the-suite"                    "[rc=1]"           "$out"
assert_not_contains "dynports:nothing-downstream-of-it-runs"    "REACHED-THE-END"  "$out"
# The DIAGNOSTIC has to reach the developer, and this is the half the `$( )` also swallowed:
# fail's detail goes to stdout, so the two commands that fix a dead tunnel were captured into
# $DYN2 and flattened into a REC line instead of being printed.
assert_contains "dynports:it-says-how-to-fix-the-tunnel"        "cs193v --reset-tunnel" "$out"
# And the results file carries the FAIL and NOTHING ELSE: a vacuous PASS beside it is the whole
# harm, and it is what run-tests.sh would have counted.
assert_eq "dynports:it-records-one-fail-and-no-pass" "FAIL require:dynports" \
          "$(do_awk -F'\t' '{print $1, $3}' "$WORK/dyn-nothing.tsv" | do_tr '\n' '|' | sed 's/|$//')"

# ─── ...and a SECOND, LARGER request gets the count it asked for ───────────────
# #328. The memo was keyed on $DYN_PORTS being non-empty and nothing else, so `dyn_ports 2` then
# `dyn_ports 4` returned rc 0 with two ports, and #178's short-count guard could not see it: it
# sits in the branch the memo skipped. Measured against a live container before the fix: rc=0,
# DYN_PORTS=[20000 20001], two servers inside and two forwards held.
#
# THE SERVED LOG IS WHAT $DYN_PORTS CANNOT SHOW. A top-up that started again from nothing would
# bind 20000 a second time inside the container, and the smaller third request must bind nothing.
cat > "$WORK/dyn-tops-up.sh" <<'CHILD'
set -u
. "$1"
SERVED="$2"
fwd_init()         { FWD_READY=1; }
dyn_free_port()    { printf '%s' "$((20000 + $#))"; }
dyn_serve()        { printf '%s\n' "$1" >> "$SERVED"; }
dyn_is_forwarded() { return 0; }
dyn_ports 2
dyn_ports 4
printf 'SECOND=[%s]\n' "$DYN_PORTS"
dyn_ports 3
printf 'THIRD=[%s]\n' "$DYN_PORTS"
CHILD
: > "$WORK/dyn-served"
out="$(CS193V_RESULTS="$WORK/dyn-tops-up.tsv" CS193V_SUITE=child NO_COLOR=1 \
       bash "$WORK/dyn-tops-up.sh" "$TESTS_DIR/lib/assert.sh" "$WORK/dyn-served" 2>&1)"
assert_contains "dynports:a-larger-second-request-gets-its-count" \
                "SECOND=[20000 20001 20002 20003]" "$out"
assert_eq "dynports:a-top-up-binds-only-the-ports-it-adds" "20000 20001 20002 20003" \
          "$(do_tr '\n' ' ' < "$WORK/dyn-served" | sed 's/ $//')"
assert_contains "dynports:a-smaller-request-is-answered-from-the-memo" \
                "THIRD=[20000 20001 20002 20003]" "$out"

# AND THE TOP-UP IS VALIDATED LIKE A FIRST CALL. Both guards have to reach the second call, or a
# top-up that came back short or uncarried is #328 over again with more steps. `dropped` is the
# held port that stopped being carried between the calls: the whole set is checked, not only the
# port the top-up added. wait_until polls once: the real one would spend 30 s on a port this
# fixture has already decided is not carried.
cat > "$WORK/dyn-top-up-fails.sh" <<'CHILD'
set -u
. "$1"
fwd_init()         { FWD_READY=1; }
dyn_serve()        { :; }
fwd_owned_ports()  { printf '20000\n20001\n'; }
podman()           { return 1; }
wait_until()       { shift; "$@"; }
DROPPED=''
case "$2" in
    dry)       dyn_free_port() { [ "$#" -lt 2 ] || return 1; printf '%s' "$((20000 + $#))"; }
               dyn_is_forwarded() { return 0; } ;;
    uncarried) dyn_free_port() { printf '%s' "$((20000 + $#))"; }
               dyn_is_forwarded() { [ "$1" -lt 20002 ]; } ;;
    dropped)   dyn_free_port() { printf '%s' "$((20000 + $#))"; }
               dyn_is_forwarded() { [ "$1" != "$DROPPED" ]; } ;;
esac
dyn_ports 2
printf 'FIRST=[%s]\n' "$DYN_PORTS"
[ "$2" = dropped ] && DROPPED=20000
dyn_ports 3
printf 'REACHED-THE-END\n'
CHILD
for mode in dry uncarried dropped; do
    case "$mode" in
        dry)       why="asked for 3 free host ports and 2 came back" ;;
        uncarried) why="a server on 127.0.0.1:20002 and the tunnel" ;;
        dropped)   why="a server on 127.0.0.1:20000 and the tunnel" ;;
    esac
    out="$(CS193V_RESULTS="$WORK/dyn-top-up-$mode.tsv" CS193V_SUITE=child NO_COLOR=1 \
           bash "$WORK/dyn-top-up-fails.sh" "$TESTS_DIR/lib/assert.sh" "$mode" 2>&1
           printf '[rc=%s]' "$?")"
    # The control: two ports are available and carried, so the first call must still pass.
    assert_contains "dynports:$mode-top-up:the-first-call-passes" "FIRST=[20000 20001]" "$out"
    assert_contains "dynports:$mode-top-up:the-second-call-fails-and-says-why" "$why" "$out"
    assert_contains "dynports:$mode-top-up:it-ends-the-suite" "[rc=1]" "$out"
    assert_not_contains "dynports:$mode-top-up:nothing-downstream-runs" "REACHED-THE-END" "$out"
    assert_eq "dynports:$mode-top-up:it-records-one-fail-and-no-pass" "FAIL require:dynports" \
              "$(do_awk -F'\t' '{print $1, $3}' "$WORK/dyn-top-up-$mode.tsv" | do_tr '\n' '|' | sed 's/|$//')"
done

# ─── EVERY teardown drops the memo, and takes only the fixture's own servers (#415, #443) ──────
# #415 FIRST. dyn_serve_stop killed the servers and left $DYN_PORTS set, so the memo outlived what
# it described. A request no larger than the memo is answered from it unlooked-at, so the next
# `dyn_ports 2` handed back two dead ports with rc 0; a larger one re-validates (#328) and so waited
# 30 s per dead port and then blamed the TUNNEL for servers this suite had stopped itself. #443
# found the same in every other teardown, and a stop pattern that took a developer's own servers.
#
# THE CONTAINER IS FAKED AT podman ITSELF, one layer below the fakes above, so the command line
# dyn_serve really starts and the patterns the teardowns really use are the things under test. Its
# process table is a file of command lines; `pkill -f` and `pgrep -f` are `grep -E` over it, which
# is what procps does with -f -- an ERE against the whole argv, joined by spaces -- and a stop ends
# every process in it. A port is carried while something in the table serves it.
#
# release_container and hold_container wait through `sh -c "... podman inspect ..."`, which a
# function cannot reach. Those waits are answered at once: this podman's stop and start have
# already happened by the time anyone asks.
cat > "$WORK/dyn-teardown.sh" <<'CHILD'
set -u
. "$1"
PROCS="$2" STATE="$3" STARTED="$4"
podman() {
    case "$1" in
        inspect) cat "$STATE" ;;
        start)   printf 'running\n' > "$STATE" ;;
        stop)    : > "$PROCS"; printf 'exited\n' > "$STATE" ;;
        exec)    shift
                 if [ "$1" = -d ]; then
                     shift 2
                     printf '%s\n' "$*" >> "$PROCS"
                     printf '%s\n' "$*" >> "$STARTED"
                     return 0
                 fi
                 shift
                 case "$1 $2" in
                     'pkill -f')  grep -vE -- "$3" "$PROCS" > "$PROCS.left"
                                  mv "$PROCS.left" "$PROCS" ;;
                     'pgrep -f')  grep -qE -- "$3" "$PROCS" ;;
                     'pgrep -cf') grep -cE -- "$3" "$PROCS" ;;
                     *)           return 1 ;;
                 esac ;;
        *)       return 1 ;;
    esac
}
fwd_init()         { FWD_READY=1; }
fwd_owned_ports()  { :; }
dyn_free_port()    { printf '%s' "$((20000 + $#))"; }
dyn_is_forwarded() { grep -qE "http[.]server $1( |\$)" "$PROCS"; }
wait_until()       { shift; [ "$1" = sh ] && return 0; "$@"; }
serving() { sed -n 's/.*http[.]server \(200[0-9][0-9]\) .*/\1/p' "$PROCS" | do_tr '\n' ' ' | sed 's/ $//'; }
case "$5" in
    # A DEVELOPER'S OWN SERVERS in the same instance: the plain form, the loopback form this
    # course teaches, and the wildcard one. None of them is the suite's to count or to kill.
    pattern)
        developers() {
            printf '%s\n' 'python3 -m http.server 18080' \
                          'python3 -m http.server 18081 --bind 127.0.0.1' \
                          'python3 -m http.server 18082 --bind 0.0.0.0' > "$PROCS"
        }
        developers
        printf 'DEVELOPERS=[%s]\n' "$(do_tr '\n' '|' < "$PROCS")"
        dyn_ports 2
        printf 'COUNTED=[%s]\n' "$(count_vt_processes)"
        dyn_serve_stop
        printf 'AFTER-dyn_serve_stop=[%s]\n' "$(do_tr '\n' '|' < "$PROCS")"
        # A fresh table, so each teardown is judged on servers the other did not already take.
        developers
        dyn_ports 2
        clean_vt_processes
        printf 'AFTER-clean_vt_processes=[%s]\n' "$(do_tr '\n' '|' < "$PROCS")" ;;
    # THE MEMO, through each of the other teardowns. outside-stop is a stop no helper made --
    # the launcher's own, or a raw podman stop -- which the next hold_container is what notices.
    *)  dyn_ports 2
        case "$5" in
            outside-stop) podman stop -t 3 "$NAME"; hold_container ;;
            *)            "$5" ;;
        esac
        printf 'AFTER=[%s]\n' "$DYN_PORTS"
        hold_container
        dyn_ports 2
        printf 'SECOND=[%s] SERVING=[%s]\n' "$DYN_PORTS" "$(serving)" ;;
esac
printf 'REACHED-THE-END\n'
CHILD
dyn_teardown() {                      # dyn_teardown MODE -> the child's output
    rm -f "$WORK/dt-$1".*
    : > "$WORK/dt-$1.procs"; : > "$WORK/dt-$1.started"; printf 'running\n' > "$WORK/dt-$1.state"
    # The results file too: "it recorded nothing" is then an empty file, never a missing one.
    : > "$WORK/dt-$1.tsv"
    CS193V_RESULTS="$WORK/dt-$1.tsv" CS193V_SUITE=child NO_COLOR=1 \
        bash "$WORK/dyn-teardown.sh" "$TESTS_DIR/lib/assert.sh" "$WORK/dt-$1.procs" \
             "$WORK/dt-$1.state" "$WORK/dt-$1.started" "$1" 2>&1
}
for mode in dyn_serve_stop clean_vt_processes release_container outside-stop; do
    out="$(dyn_teardown "$mode")"
    assert_contains "dynports:$mode:drops-the-memo" "AFTER=[]" "$out"
    # Four starts, not two: the call after the teardown bound its ports again.
    assert_eq "dynports:$mode:the-next-call-serves-afresh" "4" \
              "$(do_awk 'END { printf "%d", NR }' "$WORK/dt-$mode.started")"
    assert_contains "dynports:$mode:and-hands-back-ports-that-are-being-served" \
                    "SECOND=[20000 20001] SERVING=[20000 20001]" "$out"
    assert_contains "dynports:$mode:the-suite-runs-on" "REACHED-THE-END" "$out"
    assert_eq "dynports:$mode:it-records-nothing" "" "$(run_checker cat "$WORK/dt-$mode.tsv")"
done
out="$(dyn_teardown pattern)"
# What the table held before the fixture started anything, read back rather than restated, so
# "only the developer's servers are left" is one list and not two copies of it.
DEV_LEFT="$(printf '%s\n' "$out" | sed -n 's/^DEVELOPERS=\[\(.*\)\]$/\1/p')"
assert_contains "dynserve:the-table-holds-the-developers-loopback-server" \
                "http.server 18081 --bind 127.0.0.1|" "$DEV_LEFT"
assert_contains "dynserve:a-developers-servers-are-not-counted-as-ours" "COUNTED=[2]" "$out"
assert_contains "dynserve:dyn_serve_stop-takes-only-the-fixtures-servers" \
                "AFTER-dyn_serve_stop=[$DEV_LEFT]" "$out"
assert_contains "dynserve:clean_vt_processes-takes-only-the-fixtures-servers" \
                "AFTER-clean_vt_processes=[$DEV_LEFT]" "$out"
# The control: each teardown had two fixture servers in the table to take, so the two above, which
# leave exactly the developer's three, cannot pass on a pattern that has stopped matching anything.
assert_eq "dynserve:each-teardown-had-the-fixtures-servers-to-take" "4" \
          "$(do_awk 'END { printf "%d", NR }' "$WORK/dt-pattern.started")"

# ─── a CHECKER that could not run must fail, not pass ──────────────────────────
# THE SAME DEFECT AS #76, one layer in. box_problems and render_pty both pipe their input
# through `python3 -c`, and both are read by assertions whose HAPPY answer is the empty string:
# `assert_eq NAME "" "$(... | box_problems)"` and `assert_not_contains NAME needle "$(...
# | render_pty)"`. So an interpreter that dies prints nothing, and nothing is the happy answer.
#
# MEASURED ON 740a14f, not imagined (#79): a fake python3 that printed a traceback and exited 1
# left 26 assertions in the cheap lane passing with no checker having run — nine box_problems
# sites and ten render_pty-fed negatives among them. `require_cmd python3` guarded three of
# those call sites and caught none of it: the sabotaged interpreter EXISTS, so `command -v`
# was satisfied.
#
# DRIVEN THROUGH A CHILD, for the reason the results-file fixture above is: the assertion under
# test has to really FAIL, and a failing assertion in this process would fail this suite. The
# child sources assert.sh with its own $CS193V_RESULTS and its own PATH.
#
# THIS IS THE DURABLE HALF OF AN AUDIT, and the other half is written down rather than automated:
# VERIFICATION.md §A.15 carries the differential-sabotage recipe that found the twenty-six, the
# before-and-after counts, and the argument for why it is a hand-run audit instead of a tier
# (`lane_of` would serialise a `sabotage` tier behind the container, and DEFAULT_TIERS would have
# to exclude it -- an unrun gate being the same defect over again). What lives HERE is the part
# that costs milliseconds and therefore runs on every single run.
FAKEBIN="$WORK/fake-dead"
mkdir -p "$FAKEBIN"
cat > "$FAKEBIN/python3" <<'FAKE'
#!/bin/sh
printf 'Traceback (most recent call last):\n  SyntheticError: sabotaged interpreter\n' >&2
exit 1
FAKE
chmod 755 "$FAKEBIN/python3"

# BOTH SHAPES, spelled exactly as the suites spell them. The box is a closed one and the
# transcript is clean, so with a working interpreter both of these PASS — which is what the
# control run below is for.
cat > "$WORK/checker.sh" <<'CHILD'
set -u
. "$1"
assert_eq "box:closed" "" "$(printf '┏━━┓\n┃ x┃\n┗━━┛\n' | box_problems)"
assert_not_contains "screen:no-escape-parameters" "1;32m" "$(printf 'hello\n' | render_pty)"
CHILD

# THE SENTINEL IS RENAMED ON THE WAY IN, and finding out why is worth the line: the child's
# report QUOTES $CHECKER_DIED in its failure detail, and the assertions below are the same
# assertions that now refuse any value carrying it -- so reading the child's output raw fails
# every one of them on the strength of the thing it is reporting. Renaming it leaves the rest of
# the detail, including which command died, exactly as the child wrote it.
out="$(PATH="$FAKEBIN:$PATH" CS193V_RESULTS="$WORK/checker.tsv" CS193V_SUITE=checker \
       bash "$WORK/checker.sh" "$TESTS_DIR/lib/assert.sh" 2>/dev/null \
       | sed "s/$CHECKER_DIED/A-CHECKER-DIED-HERE/g")"
assert_contains "checker:a-dead-box-checker-fails"  "FAIL  box:closed"                  "$out"
assert_contains "checker:a-dead-pty-replayer-fails" "FAIL  screen:no-escape-parameters" "$out"
# AND IT NAMES WHAT DIED, with the status. Without this the next person reads a bare
# "expected: / actual:" mismatch and goes hunting for a box that was never drawn.
assert_contains "checker:says-which-command-died"   "exit 1 from: python3"              "$out"

# THE CONTROL, and it is not optional: a fixture whose box art is broken or whose transcript
# is dirty would fail both assertions above for the wrong reason, and this pair of tests would
# then pass forever no matter what assert.sh did.
ctl="$(CS193V_RESULTS="$WORK/checker-ok.tsv" CS193V_SUITE=checker \
       bash "$WORK/checker.sh" "$TESTS_DIR/lib/assert.sh" 2>/dev/null)"
assert_not_contains "checker:the-fixture-is-green-with-a-real-interpreter" "FAIL" "$ctl"

# run_grep (#559): grep's exit 1 is a search that found nothing, which is not a death; 2 is. Read
# through a mapping for the reason saw_sentinel below gives -- the guard would answer for itself.
printf 'alpha\nbeta\n' > "$WORK/rg.txt"
rg_said() { case "$1" in *"$CHECKER_DIED"*) printf 'sentinel%s' "${1#*"$CHECKER_DIED"}" ;; *) printf '%s' "$1" ;; esac; }
assert_eq "run-grep:a-match-is-its-line"          "beta" "$(rg_said "$(run_grep beta "$WORK/rg.txt")")"
assert_eq "run-grep:no-match-is-empty-not-a-death" "" "$(rg_said "$(run_grep gamma "$WORK/rg.txt")")"
assert_eq "run-grep:an-unreadable-file-is-the-sentinel" "sentinel (exit 2 from: grep)" \
          "$(rg_said "$(run_grep beta "$WORK/absent" 2>/dev/null)")"
assert_eq "run-grep:a-refused-pattern-is-the-sentinel" "sentinel (exit 2 from: grep)" \
          "$(rg_said "$(run_grep -E '[' "$WORK/rg.txt" 2>/dev/null)")"
assert_eq "run-grep:returns-0-either-way" "0 0" \
          "$(run_grep gamma "$WORK/rg.txt"; a=$?; run_grep x "$WORK/absent" >/dev/null 2>&1; echo "$a $?")"

# ─── ...and a POISONED interpreter is caught at the door ───────────────────────
# The other half, and the one no sentinel can see: an interpreter that exits 0 and prints
# something else. run_checker cannot help — there is no failure to notice — so this is what
# require_python3 is for, and why require_cmd is not enough on its own.
POISONBIN="$WORK/fake-poison"
mkdir -p "$POISONBIN"
cat > "$POISONBIN/python3" <<'FAKE'
#!/bin/sh
echo SABOTAGEPOISON
exit 0
FAKE
chmod 755 "$POISONBIN/python3"

cat > "$WORK/poison.sh" <<'CHILD'
set -u
. "$1"
require_python3
pass "poison:got-past-the-guard"
CHILD
out="$(PATH="$POISONBIN:$PATH" CS193V_RESULTS="$WORK/poison.tsv" CS193V_SUITE=poison \
       bash "$WORK/poison.sh" "$TESTS_DIR/lib/assert.sh" 2>&1; printf '[rc=%s]' "$?")"
assert_contains     "python3:a-poisoned-interpreter-is-rejected" "FAIL  require:python3" "$out"
assert_contains     "python3:the-guard-aborts-the-suite"         "[rc=1]"                "$out"
assert_not_contains "python3:nothing-runs-after-the-guard"       "poison:got-past"       "$out"
# And it lets a REAL interpreter through, or every suite that calls it is dead on arrival.
out="$(CS193V_RESULTS="$WORK/python3-ok.tsv" CS193V_SUITE=poison \
       bash "$WORK/poison.sh" "$TESTS_DIR/lib/assert.sh" 2>&1)"
assert_contains "python3:a-real-interpreter-passes-the-guard" "PASS  poison:got-past-the-guard" "$out"

# ─── assert_fail must not accept "could not run" as a failure ─────────────────
# 125, 126 and 127 are not the command failing, they are the command never happening: podman
# refusing before it started a container, a file that is not executable, a binary that is not
# installed. Six `podman run --rm` sites in 50-image.sh are assert_fails, so a podman that
# cannot start the throwaway made every one of them green with no container created — and
# `srv_up` in 70-sighup.sh is a bare curl, which exits 127 if curl is missing.
cat > "$WORK/exits.sh" <<'CHILD'
set -u
. "$1"
assert_fail "rc1:is-a-real-failure"  sh -c 'exit 1'
assert_fail "rc125:cannot-be-run"    sh -c 'exit 125'
assert_fail "rc126:cannot-be-run"    sh -c 'exit 126'
assert_fail "rc127:cannot-be-run"    sh -c 'exit 127'
assert_fail "rc0:succeeded"          sh -c 'exit 0'
CHILD
out="$(CS193V_RESULTS="$WORK/exits.tsv" CS193V_SUITE=exits \
       bash "$WORK/exits.sh" "$TESTS_DIR/lib/assert.sh" 2>&1)"
assert_contains "assert-fail:an-ordinary-failure-still-passes" "PASS  rc1:is-a-real-failure" "$out"
assert_contains "assert-fail:rejects-125" "FAIL  rc125:cannot-be-run" "$out"
assert_contains "assert-fail:rejects-126" "FAIL  rc126:cannot-be-run" "$out"
assert_contains "assert-fail:rejects-127" "FAIL  rc127:cannot-be-run" "$out"
assert_contains "assert-fail:still-rejects-success" "FAIL  rc0:succeeded" "$out"

# ─── ...and a refusal that IS the assertion is read from the message (#149) ────
# WHY THIS IS A UNIT TEST, for the reason the ceiling block below gives: the thing under test
# decides which podman answers mean "the container refused", and the HOST decides which of them a
# real run can produce. A Mac only ever produces 125 and a native Linux only ever 255, so no
# behavioural case can exercise both arms. These fakes can.
#
# THE FOUR NEGATIVE ARMS ARE THE POINT. A message assertion is only worth having if it rejects the
# other things a 125 can mean, and on a remote client 125 is also an absent container and a podman
# that cannot be reached. The measured matrix is in assert_fail_saying's header.
cat > "$WORK/saying.sh" <<'CHILD'
set -u
. "$1"
P='can only create exec sessions on running containers'
M="Error: $P: container state improper"
assert_fail_saying "saying:the-refusal-remote-125" "$P" sh -c "echo \"$M\" >&2; exit 125"
assert_fail_saying "saying:the-refusal-local-255"  "$P" sh -c "echo \"$M\" >&2; exit 255"
assert_fail_saying "saying:an-unreachable-podman"  "$P" sh -c 'echo "Cannot connect to Podman. Error: unable to connect to Podman socket" >&2; exit 125'
assert_fail_saying "saying:an-absent-container"    "$P" sh -c 'echo "Error: no container with name or ID \"x\" found: no such container" >&2; exit 125'
assert_fail_saying "saying:a-podman-that-is-not-installed" "$P" sh -c 'echo "podman: command not found" >&2; exit 127'
assert_fail_saying "saying:a-container-that-was-running"   "$P" true
CHILD
out="$(CS193V_RESULTS="$WORK/saying.tsv" CS193V_SUITE=saying \
       bash "$WORK/saying.sh" "$TESTS_DIR/lib/assert.sh" 2>&1)"
assert_contains "assert-saying:accepts-the-remote-clients-125"  "PASS  saying:the-refusal-remote-125" "$out"
assert_contains "assert-saying:accepts-the-local-clients-255"   "PASS  saying:the-refusal-local-255"  "$out"
assert_contains "assert-saying:rejects-an-unreachable-podman"   "FAIL  saying:an-unreachable-podman"  "$out"
assert_contains "assert-saying:rejects-an-absent-container"     "FAIL  saying:an-absent-container"    "$out"
assert_contains "assert-saying:rejects-a-missing-podman"        "FAIL  saying:a-podman-that-is-not-installed" "$out"
assert_contains "assert-saying:rejects-a-container-that-ran-it" "FAIL  saying:a-container-that-was-running" "$out"

# ─── a record carries its VALUE into the results file ─────────────────────────
# WHY THIS IS THE HARNESS'S BUSINESS AND NOT COSMETIC. `record` is how every platform-dependent
# number reaches a human, and the line it wrote was `REC<TAB>suite<TAB>name` with the value
# dropped — so a diff of two runs' results could not see a record go from "46 of 46" to nothing.
# That is exactly how #34 and #46 lied: a number that looked measured and was not.
cat > "$WORK/rec.sh" <<'CHILD'
set -u
. "$1"
record "rec:a-number"    "46 of 46"
record "rec:two-lines"   "$(printf 'first\tsecond\nthird\n')"
record "rec:nothing"     ""
CHILD
CS193V_RESULTS="$WORK/rec.tsv" CS193V_SUITE=rec \
    bash "$WORK/rec.sh" "$TESTS_DIR/lib/assert.sh" >/dev/null 2>&1
assert_eq "record:the-value-is-the-fourth-field" "46 of 46" \
          "$(awk -F'\t' '$3 == "rec:a-number" { print $4 }' "$WORK/rec.tsv")"
# ONE LINE PER RESULT is the property the whole file rests on, so newlines and tabs in a value
# are flattened rather than carried through.
assert_eq "record:a-multiline-value-stays-one-line" "first second third" \
          "$(awk -F'\t' '$3 == "rec:two-lines" { print $4 }' "$WORK/rec.tsv")"
assert_eq "record:the-file-is-still-one-line-per-result" "3" "$(wc -l < "$WORK/rec.tsv" | do_tr -d ' ')"
# An EMPTY value is still four fields: "the value went away" has to be visible as an empty
# field, which is the whole point of putting it on the wire.
assert_eq "record:an-empty-value-is-still-a-field" "4" \
          "$(awk -F'\t' '$3 == "rec:nothing" { print NF }' "$WORK/rec.tsv")"

# ─── machine_flags, and the SELinux label it takes off a nested fixture (#119) ──
#
# WHY THIS IS A UNIT TEST AND NOT ONLY A BEHAVIOURAL ONE. The arm it covers is decided by whether
# the HOST has SELinux, so on the machines this suite is usually developed on the interesting
# branch is the one that never runs. A fixture case can only ever exercise the local answer;
# these four calls exercise both answers on any machine, which is the same argument
# 10-static.sh's `,z` rules make for reading the source instead of launching a container.
#
# THE DOOR IS FORCED, NOT OBSERVED. vt_selinux memoises into $VT_SELINUX and probes only when
# that name is UNSET, so pre-setting it here reaches the arm without touching lib/shared.sh's
# probe, this host's real posture, or -- since #163 made the podman half lazy -- podman itself.
#
# EXACT LISTS, NOT `does it contain`, and that is the whole design of this block. The obvious
# spelling -- assert the withheld case does NOT contain label=disable -- passes when machine_flags
# REFUSES the call, because it clears MACHINE_FLAGS before it validates and an absence assertion
# is satisfied by an empty array. That is lib/assert.sh's vacuous-green shape exactly, and it was
# green against a deliberately broken call while this block was being written. An equality says
# both halves at once: the flag went, and nothing else moved.
#
# ─── ...AND THE PLATFORM ARM, WHICH IS A UNIT TEST FOR THE SAME REASON (#152) ───
#
# The fixture's /proc/version is faked by a bind mount, and only the wsl arm had one -- so the
# linux arm read the HOST's, and the fixture's platform axis meant whatever the developer's own
# machine meant. That is decided by the host exactly the way the SELinux arm above is, so the
# behavioural half can only ever exercise one answer: on a WSL host the linux fixtures detect as
# wsl, and on every other host the defect is invisible. These calls exercise both arms anywhere.
#
# $SB_WORK IS SET HERE, and it has to be: the mount is built from it, and this subshell sources
# lib/sandbox.sh WITHOUT running sb_work_init. A literal keeps the expected lists readable and
# keeps them from depending on where new_tmpdir happened to put things.
mf() {                                # mf VT_SELINUX DROP BASE [PLATFORM] -> the flag list, or REFUSED-N
    ( set -u
      # shellcheck source=lib/sandbox.sh
      . "$TESTS_DIR/lib/sandbox.sh"
      # Read by vt_selinux, which lib/shared.sh defines and shellcheck cannot follow from
      # here -- the same blind spot lib/portable.sh and lib/setup-git-shim.sh get a
      # file-wide SC2034 exclusion for in 10-static.sh. Narrower than one of those.
      # shellcheck disable=SC2034
      VT_SELINUX="$1"
      # ON ITS OWN LINE, and that is not formatting. A `disable` directive attaches to the next
      # COMMAND, so written after `VT_SELINUX="$1";` on one line it covers that assignment and the
      # warning still fires on this one.
      # shellcheck disable=SC2034   # read by machine_flags in the sourced lib/sandbox.sh
      SB_WORK=/w
      machine_flags "$2" "${4:-linux}" no "$3" || { printf 'REFUSED-%s' "$?"; exit 0; }
      printf '%s ' ${MACHINE_FLAGS[@]+"${MACHINE_FLAGS[@]}"} | sed 's/ $//' )
}
MF_NEST='--cap-add=SYS_ADMIN --security-opt unmask=/proc/* --device /dev/fuse --device /dev/net/tun'
# INTERPOLATED, NOT HARDCODED: $VT_MOUNT_Z is `,z` on an SELinux host and empty everywhere else,
# and 10-static.sh requires the mount to carry it. A literal would make every expectation below
# wrong on exactly the hosts #119 was filed from.
MF_PROC="-v /w/proc-version.linux:/proc/version:ro$VT_MOUNT_Z"

assert_eq "flags:on-selinux-a-nested-base-runs-with-the-label-off" \
          "$MF_NEST --security-opt label=disable $MF_PROC" "$(mf yes '' machine)"
# THE OTHER HALF OF lib/shared.sh's RULE -- fix Fedora without changing anything else. Off
# SELinux this must be byte-identical to what every machine got before #119, which is what makes
# the comparison with $MF_NEST alone the assertion rather than a spot check.
assert_eq "flags:off-selinux-the-flag-set-is-unchanged" "$MF_NEST $MF_PROC" "$(mf '' '' machine)"
assert_eq "flags:the-drop-name-takes-only-the-label-away" "$MF_NEST $MF_PROC" "$(mf yes label machine)"
# TWO DROPS AT ONCE, because sandbox_run appends `label` to whatever a case already asked for and
# sb-noans really does ask for `sysadmin`. If the append clobbered instead of adding, this is
# where it shows.
assert_eq "flags:two-drops-compose" \
          "--security-opt unmask=/proc/* --device /dev/fuse --device /dev/net/tun $MF_PROC" \
          "$(mf yes sysadmin,label machine)"
# A BASE THAT DIES IN SURVEY GETS NONE OF THE NESTING SET, label included -- that arm is inside the
# nesting gate. IT STILL GETS ITS /proc/version, and that is not an inconsistency: the fake is not
# a privilege, it is what the fixture's platform axis IS, and the three bases that do not nest --
# debian, fedora, arch -- are exactly the cases #152 was reported from. So the mount sits OUTSIDE
# the gate, which is what this expectation says.
assert_eq "flags:a-base-that-does-not-nest-gets-nothing-at-all" "$MF_PROC" "$(mf yes '' debian)"
# ...and a typo is refused rather than silently granting the thing it meant to remove.
assert_eq "flags:an-unknown-drop-name-is-refused" "REFUSED-2" "$(mf yes labl machine)"

# ─── the platform arm itself (#152) ────────────────────────────────────────────
# THE DEFECT, IN ONE ASSERTION, and it is red on every host rather than only on a WSL one. Before
# this, `linux` produced no mount at all and the fixture read the host's /proc/version.
assert_eq "flags:the-linux-arm-fakes-proc-version-too" "$MF_NEST $MF_PROC" "$(mf '' '' machine linux)"
# ...and the arm that always worked still picks its OWN file, not the linux one. Written as an
# exact list for the reason the block above gives: an assertion that the wsl file is "in there"
# would be satisfied by a refusal, which clears MACHINE_FLAGS before it validates.
assert_eq "flags:the-wsl-arm-still-fakes-its-own" \
          "$MF_NEST -v /w/proc-version.wsl:/proc/version:ro$VT_MOUNT_Z" "$(mf '' '' machine wsl)"
# A PLATFORM THIS FUNCTION DOES NOT KNOW IS REFUSED, like an unknown drop name. It has to be: the
# arm builds a path out of the value, so an unvalidated typo would mount a file that does not
# exist and podman would fail with something about the harness's temp directory. sb_machine
# validates linux|wsl too; nest_probe and nest_build bypass it and reach this directly.
assert_eq "flags:an-unknown-platform-is-refused" "REFUSED-2" "$(mf yes '' machine wsel)"

# ─── AND THE RULE THAT KEEPS A FAKE AND A NESTED CONTAINER APART (#156) ────────
#
# THE KERNEL'S RULE, NOT THIS HARNESS'S. Mounting anything inside /proc leaves it partially
# covered, and mount_too_revealing() then refuses a fresh procfs in a nested user namespace --
# `crun: mount `proc` to `proc`: Operation not permitted`. So a faked /proc/version and an inner
# container cannot both be had, and `host` is how a call site says "read the real kernel string,
# I need nesting to work". The cost is #152's defect for those cases and nothing more: `wsl`
# differs from `linux` in one place, install-cs193v.sh's /etc/wsl.conf block.
#
# NOT INFERRED FROM THE BASE, and that is the trap worth naming. sb-wsl runs platform=wsl on
# `machine`, which IS in MACHINE_NESTED_BASES, and five sb_machine calls use that base with a real
# podman and never nest -- so neither the base nor fake-podman tells you whether an inner container
# has to start. Only the call site knows, so the call site declares it.
assert_eq "flags:the-host-arm-fakes-nothing" "$MF_NEST" "$(mf '' '' machine host)"
assert_eq "flags:the-host-arm-leaves-a-non-nesting-base-with-nothing" "" "$(mf '' '' debian host)"
# STATIC, because the behavioural half cannot prove this negative without an inner container --
# and on a host whose policy blocks nesting outright it would prove it vacuously. Reading the call
# sites answers it everywhere. EVERY nest_* HELPER, BY PATTERN RATHER THAN BY NAME: there are
# five of them, the four controls start an inner container too, and one added later would
# otherwise reintroduce this silently. Red against the first cut of #156, where all five asked
# for `linux` and the three nested builds were skipped for it.
mf_nest_platforms="$(awk '
    /^nest_[a-z_]*\(\)/ { inside = 1 }
    inside && /machine_flags/ { for (i = 1; i <= NF; i++) if ($i ~ /^(linux|wsl|host)$/) print $i }
    inside && /^}/ { inside = 0 }
' "$TESTS_DIR/lib/sandbox.sh" | LC_ALL=C sort -u | do_tr '\n' ' ' | sed 's/ $//')"
assert_eq "flags:every-nesting-entry-point-asks-for-host" "host" "$mf_nest_platforms"

# ─── ...and lib/shared.sh's one door answers both of its consumers ─────────────
#
# STUBBED, so both branches run on every machine. The door is `command -v selinuxenabled &&
# selinuxenabled`, so a directory at the front of PATH holding an executable of that name decides
# it either way -- and its ABSENCE from a PATH with nothing else on it decides the other.
sel_door() {                          # sel_door yes|no|absent -> "$(vt_selinux)|$VT_MOUNT_Z"
    ( set -u
      d="$WORK/seldoor"; rm -rf "$d"; mkdir -p "$d"
      case "$1" in
          absent) : ;;
          *)      printf '#!/bin/sh\n[ "%s" = yes ]\n' "$1" > "$d/selinuxenabled"
                  chmod +x "$d/selinuxenabled" ;;
      esac
      PATH="$d"; export PATH
      # shellcheck source=lib/shared.sh
      . "$TESTS_DIR/lib/shared.sh"
      printf '%s|%s' "$(vt_selinux)" "$VT_MOUNT_Z" )
}
assert_eq "door:an-selinux-host-relabels-and-drops-the-label" "yes|,z" "$(sel_door yes)"
# INSTALLED BUT DISABLED is its own case: the tool is there and says no, which must answer the
# same as no tool at all. Both were one expression before #119 and are now read by two consumers,
# so a disagreement between them is what this pair exists to catch.
assert_eq "door:selinux-installed-but-off-decides-neither" "|" "$(sel_door no)"
assert_eq "door:no-selinuxenabled-at-all-decides-neither" "|" "$(sel_door absent)"

# ─── ...and on a REMOTE podman it has to ask the other machine (#163) ──────────
# THE DOOR WAS ASKING THE WRONG MACHINE. On macOS and Windows podman is a client and the
# containers run in a Fedora VM, so `selinuxenabled` on the laptop answers a question about the
# laptop -- which has no SELinux and no containers on it. Measured on macOS 15 / podman 5:
# `command -v selinuxenabled` finds nothing while `podman info` reports SELinuxEnabled true and
# Fedora 44, which is #119's platform exactly. The nested fixture therefore ran as container_t on
# an enforcing host with `label=disable` withheld, and produced #119's two symptoms verbatim.
#
# STUBBED THROUGH PATH like sel_door above, and for the same reason: every input to this arm is
# an external command -- `uname`, `podman` -- so a directory at the front of PATH decides all of
# them and both answers run on every machine. That property is why the arm is written with
# `uname -s` rather than a bash `$OSTYPE`.
sel_door_remote() {                   # sel_door_remote UNAME PODMAN_SAYS -> the two answers
    ( set -u
      d="$WORK/seldoor-remote"; rm -rf "$d"; mkdir -p "$d"
      printf '#!/bin/sh\nprintf %%s %s\n' "$1" > "$d/uname"
      printf '#!/bin/sh\nprintf %%s %s\n' "$2" > "$d/podman"
      chmod +x "$d/uname" "$d/podman"
      PATH="$d"; export PATH
      # shellcheck source=lib/shared.sh
      . "$TESTS_DIR/lib/shared.sh"
      printf '%s|%s' "$(vt_selinux)" "$VT_MOUNT_Z" )
}
# THE TWO ANSWERS DIVERGE HERE, and that divergence is the whole of #163: the container host
# enforces, so the label comes off the fixture -- and the bind sources are macOS paths with no
# labels to set, so `,z` stays off. `yes|,z` would be the tell that the old coupling survived.
assert_eq "door:a-remote-podman-drops-the-label-and-relabels-nothing" \
          "yes|" "$(sel_door_remote Darwin true)"
assert_eq "door:a-remote-podman-on-a-plain-host-decides-neither" \
          "|" "$(sel_door_remote Darwin false)"
# A LOCAL LINUX PODMAN IS NOT ASKED, and both halves of that matter. Correctness: on native Linux
# the client and the container host are one machine, so `selinuxenabled` is already the
# authoritative answer -- and the paragraph above this probe argues a host that can be enforcing
# always has that tool. Cost: `podman info` measures 0.23 s, lib/assert.sh sources this file, and
# every suite sources lib/assert.sh -- so an unconditional probe would bill the whole cheap lane
# for an answer it already had. The stub says `true` and must still be ignored.
assert_eq "door:a-local-linux-podman-is-not-asked" "|" "$(sel_door_remote Linux true)"

# ─── a ceiling that fires says so, in the results file as well (#130) ──────────
#
# WHY THIS IS A UNIT TEST. The thing under test decides which of podman's exit statuses mean "a
# ceiling killed this run", and the host decides which of them a real run produces -- so a
# behavioural case can only ever exercise the one answer this machine happens to give. 26's
# ceiling case drives the real pipeline and sees 255; the two backstop arms are reachable there
# only by breaking podman on purpose. These four calls exercise all of them on any machine, which
# is the same argument the machine_flags block above makes.
#
# THE 137 ARM IS THE POINT. `timeout --kill-after` returns 137, not 124, whenever it has to
# escalate to SIGKILL -- `timeout --help` says so, and measured against a real attached podman
# that is what the outer backstop ALWAYS returns, because podman does not exit on TERM while it is
# attached. So sandbox_run's original 124 arm was dead in exactly the case its comment said it
# existed for, and the container it was supposed to force-remove was left running.
#
# ITS OWN RESULTS FILE, the same trick the assert_fail and record blocks above use: the call being
# tested is one whose whole job is to FAIL, so it has to fail somewhere this suite is not counting.
cat > "$WORK/ceil.sh" <<'CHILD'
set -u
. "$1"
# shellcheck source=lib/sandbox.sh
. "$2"
sb_ceiling_note ceil "$4" 900 1000 cs193v-fixture-ceiling "$3"
printf 'RETURNED=%s\n' "$?"
CHILD

# A PARTIAL TRANSCRIPT TO APPEND TO, not an empty file: the marker is added to a run that printed
# something before it was killed, and `>` instead of `>>` would throw away the very output the
# marker exists to explain. Asserted below rather than trusted.
ceil_run() {                          # ceil_run RC -> RETURNED=n, and fills $WORK/ceil.{txt,tsv,podman}
    rm -rf "$WORK/ceilbin"; mkdir -p "$WORK/ceilbin"
    # THE DOOR IS FORCED: sb_ceiling_note's 124|137 arm removes the container by name, and a unit
    # test must see that call without a podman anywhere near it. A stub first on PATH logs the
    # arguments; its own output is discarded by the caller, so the log is the only witness.
    printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s"\n' "$WORK/ceil.podman" > "$WORK/ceilbin/podman"
    chmod +x "$WORK/ceilbin/podman"
    printf 'STEP 3/25: RUN apt-get update\n' > "$WORK/ceil.txt"
    : > "$WORK/ceil.tsv"; : > "$WORK/ceil.podman"
    ( PATH="$WORK/ceilbin:$PATH"; export PATH
      CS193V_RESULTS="$WORK/ceil.tsv" CS193V_SUITE=ceil \
          bash "$WORK/ceil.sh" "$TESTS_DIR/lib/assert.sh" "$TESTS_DIR/lib/sandbox.sh" \
               "$WORK/ceil.txt" "$1" 2>/dev/null )
}
ceil_said() {                         # ceil_said -> the transcript, one line
    do_tr '\n' ' ' < "$WORK/ceil.txt" | sed 's/ *$//'
}
ceil_results() {                      # ceil_results -> "STATUS name" per result
    run_checker awk -F'\t' '{ print $1, $3 }' "$WORK/ceil.tsv" | do_tr '\n' ' ' | sed 's/ *$//'
}

# ─── rc 0: nothing happened, and nothing is said about it ──────────────────────
# THE ARM THAT MUST STAY SILENT. Every sandbox_run in the suite passes through here, so an
# announcement on a healthy run would put a result on every one of them -- and a `podman rm -f`
# would destroy the container `podman diff` is about to read.
assert_eq "ceiling:a-run-that-finished-returns-0"        "RETURNED=0" "$(ceil_run 0)"
assert_eq "ceiling:a-run-that-finished-says-nothing"     "STEP 3/25: RUN apt-get update" "$(ceil_said)"
assert_eq "ceiling:a-run-that-finished-records-nothing"  "" "$(ceil_results)"
assert_eq "ceiling:a-run-that-finished-touches-no-container" "" \
          "$(run_checker cat "$WORK/ceil.podman")"

# ─── rc 255: podman's own --timeout, which is the one a real hang produces ─────
assert_eq "ceiling:podmans-own-ceiling-returns-1" "RETURNED=1" "$(ceil_run 255)"
assert_says "ceiling:podmans-own-ceiling-names-itself" \
            "===SANDBOX-TIMEOUT=== podman killed the container at its 900s ceiling" "$(ceil_said)"
# APPENDED, not written over: the output the run managed before it died is the diagnosis.
assert_says "ceiling:podmans-own-ceiling-keeps-what-the-run-printed" \
            "STEP 3/25: RUN apt-get update" "$(ceil_said)"
# THE HALF A TRANSCRIPT MARKER CANNOT REACH (#130). _detail goes to stdout only, and half the
# assertions downstream read sb_section rather than the transcript -- so the results file is the
# only place a reader is guaranteed to see this.
assert_eq "ceiling:podmans-own-ceiling-is-a-named-result" \
          "FAIL ceil:the-run-stayed-inside-its-ceiling" "$(ceil_results)"
# NOT REMOVED HERE. sandbox_run is deliberately not --rm so `podman diff` can read the container;
# conmon has already stopped it, and sandbox_reap collects it.
assert_eq "ceiling:podmans-own-ceiling-leaves-the-container-for-diff" "" \
          "$(run_checker cat "$WORK/ceil.podman")"

# ─── rc 124: the outer backstop, where no container ever existed ───────────────
# Measured: a podman that hangs BEFORE the container exists -- a stalled pull, a storage lock --
# dies on the backstop's TERM and returns 124. There is nothing to remove, and asking costs
# nothing, so both backstop arms are spelt the same way.
assert_eq "ceiling:the-outer-backstop-returns-1" "RETURNED=1" "$(ceil_run 124)"
assert_says "ceiling:the-outer-backstop-names-itself-and-its-rc" \
            "===SANDBOX-TIMEOUT=== the OUTER backstop fired at 1000s (rc 124)" "$(ceil_said)"
assert_eq "ceiling:the-outer-backstop-is-a-named-result" \
          "FAIL ceil:the-run-stayed-inside-its-ceiling" "$(ceil_results)"
assert_eq "ceiling:the-outer-backstop-removes-the-container-by-name" \
          "rm -f cs193v-fixture-ceiling" "$(cat "$WORK/ceil.podman")"

# ─── rc 137: the SAME backstop, escalated to SIGKILL -- and what it really returns ──
# THIS IS THE ARM THAT WAS MISSING, from nest_build and from sandbox_run alike. Measured against a
# real attached podman: the backstop's TERM is forwarded to the container's process instead of
# ending podman, --kill-after then escalates, and `timeout` reports 137 (128+9) rather than 124.
# The container survives its dead podman -- conmon keeps it -- so this is the arm where the
# removal is not a formality but the whole reason the arm exists.
assert_eq "ceiling:a-SIGKILLed-backstop-returns-1" "RETURNED=1" "$(ceil_run 137)"
assert_says "ceiling:a-SIGKILLed-backstop-names-itself-and-its-rc" \
            "===SANDBOX-TIMEOUT=== the OUTER backstop fired at 1000s (rc 137)" "$(ceil_said)"
assert_eq "ceiling:a-SIGKILLed-backstop-is-a-named-result" \
          "FAIL ceil:the-run-stayed-inside-its-ceiling" "$(ceil_results)"
assert_eq "ceiling:a-SIGKILLed-backstop-removes-the-abandoned-container" \
          "rm -f cs193v-fixture-ceiling" "$(cat "$WORK/ceil.podman")"

# ─── lib/ptyrun.py delivers keystrokes to a real pty ──────────────────────────
# WHY THIS IS THE HARNESS'S BUSINESS. Eleven sites drive an interactive program by piping
# keystrokes into a pty, and every one of them exists ONLY to deliver those keystrokes: the
# arrow keys menu() reads, the consent digits, the `exit\n` that ends a shell, the leading bare
# ENTER 80-launcher-live.sh:336 calls load-bearing. If the bytes arrive shifted, or one is
# eaten, the program takes its EOF/safe-default path instead — which is LOUD for a positive
# assertion and SILENT for the ~125 assert_says_not / assert_not_contains ones behind these
# helpers. So the delivery itself has to be measured, not assumed.
#
# MEASURED, NOT IMAGINED. This replaced script(1), which cannot do the job on a Mac:
# BSD script writes a VEOF to the master before forwarding piped stdin, so
#   printf 'one\ntwo\n' | script -q /dev/null sh -c 'read a; read b; ...'
# yields a=[] b=[one] -- every read shifted by one and the last keystroke never consumed.
# Unchanged by -k and -F. It also hard-errors on a fifo stdin ("tcgetattr/ioctl: Operation not
# supported on socket"), which is exactly what launcher_pty_silent_start feeds it.
PTYRUN="$TESTS_DIR/lib/ptyrun.py"

cat > "$WORK/reader.sh" <<'CHILD'
read a
read b
printf 'A=[%s] B=[%s]\n' "$a" "$b"
CHILD

# THE ASSERTION THAT CAUGHT script(1). Two lines in, both out, in order, neither shifted.
pr_out="$(printf 'one\ntwo\n' | python3 "$PTYRUN" "sh $(sh_quote "$WORK/reader.sh")" 2>&1 | do_tr -d '\r')"
assert_says "ptyrun:both-lines-arrive-in-order" "A=[one] B=[two]" "$pr_out"
assert_says_not "ptyrun:no-eof-is-injected-first" "A=[]" "$pr_out"

# The child must be on a TERMINAL, or menu() takes its no-tty branch and reads nothing.
assert_says "ptyrun:the-child-sees-a-tty" "ISTTY" \
            "$(printf '\n' | python3 "$PTYRUN" 'test -t 0 && echo ISTTY' 2>&1 | do_tr -d '\r')"

# The child's status must survive. util-linux script needs -e for this and BSD script does it
# by default; a replacement that swallowed it would make every rc assertion behind these
# helpers meaningless.
# A FUNCTION, NOT AN `sh -c` STRING: $PTYRUN is a path into the checkout, and a `'` in it ended
# the single quotes this was written with (#436).
pr_exit7() { printf '\n' | python3 "$PTYRUN" 'exit 7' >/dev/null 2>&1; }
assert_exit "ptyrun:propagates-the-child-status" 7 pr_exit7

# IT MUST BE A FILE, NOT A SHELL FUNCTION, because do_script hands it to `timeout`, which
# execvp()s its argument and cannot see a function. rc 127 with output on stderr is
# indistinguishable from a program that printed an error, so this is asserted rather than
# assumed.
assert_says "ptyrun:composes-with-timeout" "COMPOSED" \
            "$(printf '\n' | timeout 20 python3 "$PTYRUN" 'echo COMPOSED' 2>&1 | do_tr -d '\r')"

# A FIFO STDIN MUST WORK. launcher_pty_silent_start is built entirely on mkfifo, because a fifo
# held open by a non-writing writer is the only way to distinguish "the launcher is waiting for
# input" from "the launcher read EOF and carried on" (lib/podman-shim.sh:120-127). BSD script
# refuses one outright -- `script: tcgetattr/ioctl: Operation not supported on socket`, rc 1,
# nothing run -- so the flagship backgrounded site could not work on it at all.
mkfifo "$WORK/pf"
( exec 3>"$WORK/pf"; sleep 5 ) & PR_HOLDER=$!
assert_says "ptyrun:accepts-a-fifo-stdin" "FIFO-OK" \
            "$(timeout 10 python3 "$PTYRUN" 'echo FIFO-OK' < "$WORK/pf" 2>&1 | do_tr -d '\r')"
kill "$PR_HOLDER" 2>/dev/null || true

# BACKGROUNDED, $! MUST BE THE PTY OWNER, AND A CALLER MUST BE ABLE TO LEARN THE PID OF THE
# COMMAND ITSELF. Six sites background this and read $! to kill the session; three then need the
# command's own pid -- 70-sighup.sh's force-quit group, to SIGKILL the launcher without the kernel
# HUPing it, and 60-container.sh's close_client, to kill the bottom of the reap chain so `wait` is
# synchronous (#32). close_client records what getting it wrong costs: "killing that leaves
# script, podman and the tmux client happily alive -- so the window was never really closed and
# every assertion after it measures nothing." A shell FUNCTION backgrounded would give the
# subshell's pid, which is why ptyrun is a file.
#
# THIS USED TO ASSERT WHAT /bin/sh DOES, AND THAT IS WHY #151 SHIPPED. The old assertion ran
# `sh -c 'sleep 30'` and expected the pty owner's direct child to be `sleep`, on the stated
# grounds that a simple command exec-optimises. Measured, that is true of bash-as-sh for exactly
# that shape and false the moment a redirection appears; true of Apple's dash-16 and false of
# Ubuntu's dash 0.5.12; and false of ksh always, which does not even produce a `sleep` process
# because ksh93 has it as a builtin. So the old check tested the ONE shape the development Mac
# optimises, which no real caller uses, and could not go red on the machine it was written on.
#
# THE SUBJECT IS NOW THE ANNOUNCE CHANNEL, which is ours to guarantee: lib/pty-announce prints the
# pid it is about to become and then execs, and `$$` and `exec` are POSIX-mandated where the
# optimisation is not. Asserted TWICE -- under the host's own /bin/sh, and under lib/sh-fake, a
# shell that always interposes -- because either arm alone can pass while measuring nothing.
pr_comm() { ps -o comm= -p "${1:-0}" 2>/dev/null | sed 's#.*/##' | do_tr -d ' '; }
# WAIT FOR THE EXEC, NOT FOR THE ANNOUNCE. lib/pty-announce publishes the pid BEFORE it execs, so
# for a moment it names the wrapper shell -- and the form this replaced sampled `comm` the instant
# `pgrep` succeeded, which could legitimately read `python3`. 12-run-timeout.sh states the same
# rule for the same reason: "until the exec has happened the decoy is still a `sh`".
pr_is_cmd() { [ "$(pr_comm "$1")" = sleep ]; }

# ARM 1: the host's own /bin/sh, whatever this machine has.
#
# PINNED, not left to the ambient knob. A whole-lane run with CS193V_PTY_SHELL set -- which is how
# the container tier gets driven in the interposing configuration on a Mac -- would otherwise make
# this arm a duplicate of arm 2, and make the `record` below claim the host's shell did something
# the fixture did. Two arms should mean what their names say in every run.
CS193V_PTY_SHELL=/bin/sh pty_start 'x\n' sleep 30 >/dev/null 2>&1
PR_OWNER="$PTY_OWNER"
PR_INNER="$(pty_inner_pid)" || true
wait_until 10 pr_is_cmd "$PR_INNER" || true
assert_eq "ptyrun:the-announced-pid-is-the-command" "sleep" "$(pr_comm "$PR_INNER")"
# $! MUST STILL BE THE OWNER, not the command: five sites kill the session by it, and killing the
# thing inside the session instead is the mistake close_client's comment was written about.
assert_eq "ptyrun:the-backgrounded-pid-is-the-owner-not-the-command" "owner-alive-and-distinct" \
          "$( { [ -n "$PR_OWNER" ] && [ "$PR_OWNER" != "$PR_INNER" ] && ! pid_is_gone "$PR_OWNER"; } \
              && echo owner-alive-and-distinct || echo "owner=$PR_OWNER inner=$PR_INNER")"
# RECORDED, NOT ASSERTED: what this host's shell did with a simple command. No fixed expectation
# survives it -- that is the finding of #151 -- but a human reading a results file wants it.
record "ptyrun:what-this-hosts-sh-did-with-a-simple-command" \
       "$(pr_comm "$(pgrep -P "$PR_OWNER" 2>/dev/null | head -1)")"
pty_stop "$PR_INNER"

# ARM 2: a shell that ALWAYS interposes -- what Ubuntu, and #151, actually have.
CS193V_PTY_SHELL="$PT_LIB/sh-fake" pty_start 'x\n' sleep 30 >/dev/null 2>&1
PR_OWNER2="$PTY_OWNER"
PR_INNER2="$(pty_inner_pid)" || true
wait_until 10 pr_is_cmd "$PR_INNER2" || true
assert_eq "ptyrun:the-announced-pid-is-the-command-under-an-interposing-shell" "sleep" \
          "$(pr_comm "$PR_INNER2")"
# THE CONTROL, AND IT IS NOT DECORATION. Mutation-tested: with lib/sh-fake reduced to a
# passthrough, BOTH announce assertions above still pass -- so this arm would sit here proving
# nothing, which is #34's and #46's failure mode exactly. This is the assertion that goes red if
# the fixture ever stops reproducing the condition it exists to reproduce.
assert_eq "ptyrun:the-interposing-fixture-really-interposed" "a-shell-sits-between" \
          "$([ "$(pr_comm "$(pgrep -P "$PR_OWNER2" 2>/dev/null | head -1)")" = sleep ] \
             && echo "nothing-interposed -- the fixture is not doing its job" || echo a-shell-sits-between)"
pty_stop "$PR_INNER2"
# AND THE FIXTURE MUST STILL HAND THE COMMAND A TERMINAL. Mutation-tested, and this is the
# assertion that was missing: with lib/sh-fake reduced to a bare `cmd &`, POSIX gives the
# asynchronous list's stdin /dev/null before any explicit redirection, so the command gets NO
# tty -- and every assertion in the tiers this fixture is meant to let us re-run would be
# measuring a launcher taking its no-terminal refusal, not the thing under test. 10-static.sh
# lints for the two lines that keep that true; this asserts the PROPERTY, which a correct
# rewrite of those lines would still satisfy and a broken one would not.
assert_says "ptyrun:the-interposing-fixture-still-gives-the-command-a-tty" "ISTTY" \
            "$(printf '\n' | CS193V_PTY_SHELL="$PT_LIB/sh-fake" timeout 20 python3 "$PTYRUN" \
                 'test -t 0 && echo ISTTY' 2>&1 | do_tr -d '\r')"

# AND IT MUST FAIL WHEN NOTHING ANNOUNCES, rather than falling back to a pid it can guess.
# close_client used to kill the pty owner when it found no child, which is how #151 stayed silent
# there: the wrong pid died, the three non-event assertions after it passed, and nothing said so.
pr_inner_refuses() { PTY_PIDFILE="$WORK/never-announced" PTY_INNER_WAIT=1 pty_inner_pid && return 1; return 0; }
rm -f "$WORK/never-announced"
assert_ok "ptyrun:an-unannounced-pid-is-an-error-not-a-fallback" pr_inner_refuses
assert_eq "ptyrun:an-unannounced-pid-yields-nothing-to-kill" "" \
          "$(PTY_PIDFILE="$WORK/never-announced" PTY_INNER_WAIT=1 pty_inner_pid || true)"

# ─── A SHAPE AND NOT A PID: CS193V_PTY_NOSHELL (#134, #151, #170) ─────────────
# WHAT THE TWO ARMS ABOVE CANNOT ANSWER. They ask WHICH pid the command is, which is what the five
# sites that have to signal it need. 70-sighup.sh's §1c needs something else: that the command IS
# the pty's SESSION LEADER -- the shape an OS-native launch shortcut makes (#134), and the only one
# in which #170's retained stdout buffer changes an outcome. Through `/bin/sh -c` that is a
# property of the HOST'S SHELL rather than of this harness: measured, dash 0.5.12-12ubuntu3 never
# exec-optimises, not even for a single simple command with no redirection, so the shell is the
# leader, the command is its child, and §1c quietly becomes a second copy of §1b.
#
# SO THE SHAPE IS CONSTRUCTED, the way job mode's is. CS193V_PTY_NOSHELL hands ptyrun an ARGV and
# has it exec that itself, with no shell anywhere in the pty -- the complement of CS193V_PTY_JOB,
# which exists to put a leader ABOVE the command.
#
# TWO ARMS AND A CONTROL, and arm 2 is the entire reason this is a ptyrun mode rather than a
# cleverer command string. MEASURED AND REJECTED FIRST: an `exec ` prefix on the string makes dash
# replace itself, and it turns this suite, 70-sighup, 60-container, 12-run-timeout and the static
# tier green -- but lib/sh-fake forks BEFORE any shell reads the string, so the one fixture that
# can PROVE the property cannot. Same objection to CS193V_PTY_SHELL=/bin/bash: also green, also the
# host's shell by another name. #151's rule is that the condition is injected, never borrowed.
#
# NO TTY ASSERTION HERE, DELIBERATELY. The obvious one -- that a shell-free pty still hands its
# command a terminal -- cannot fail: with the mode reduced to the string path the subject still
# prints ISTTY, so it would pass against the mutation it looks like it guards. pty.fork() puts the
# slave on 0/1/2 and execve preserves fds, so there is nothing here for a mode to lose; the
# fixture-tty assertion above is about POSIX giving an asynchronous list /dev/null, which is a
# property of lib/sh-fake's `&` and not of this path. An assertion that cannot go red is what
# ERRORS.md D1's family of issues is made of.
#
# EXPORT AND UNSET, NOT A PREFIX ON pty_start. :1695 records a bash that leaves an assignment
# prefixed to a FUNCTION call set after that function returns -- so the prefix form would move the
# shape of every pty BELOW this group, on a Mac and not here, which is the worst way for it to be
# wrong. 12-run-timeout.sh's rtp_pty is the form copied.
#
# AND BOTH KNOBS ARE PUT BACK RATHER THAN UNSET, for the reason ARM 1 pins its shell above: a
# whole-lane interposing run (run-tests.sh:437) is how #151's reported configuration is
# reproduced, and a group that quietly cleared either knob would change what every pty after it
# measures. Measured with CS193V_PTY_NOSHELL=1 set for a whole run -- which is not a supported
# configuration and is announced as unsupported -- an earlier draft of this helper cleared it on
# the way out, so the groups below it silently went back to being correct while the run as a whole
# was not: three failures where the honest answer is "this configuration voids lib/sh-fake".
NL_OWNER=''; NL_INNER=''; NL_IS=''
nl_start() {                          # nl_start [SHELL] -> sets NL_OWNER, NL_INNER, NL_IS
    local had=no saved='' hadn=no savedn=''
    [ -n "${CS193V_PTY_SHELL+set}" ]   && { had=yes;  saved="$CS193V_PTY_SHELL"; }
    [ -n "${CS193V_PTY_NOSHELL+set}" ] && { hadn=yes; savedn="$CS193V_PTY_NOSHELL"; }
    export CS193V_PTY_NOSHELL=1
    if [ -n "${1:-}" ]; then export CS193V_PTY_SHELL="$1"; else unset CS193V_PTY_SHELL; fi
    pty_start 'x\n' sleep 30 >/dev/null 2>&1
    if [ "$hadn" = yes ]; then export CS193V_PTY_NOSHELL="$savedn"; else unset CS193V_PTY_NOSHELL; fi
    if [ "$had" = yes ]; then export CS193V_PTY_SHELL="$saved"; else unset CS193V_PTY_SHELL; fi
    NL_OWNER="$PTY_OWNER"
    NL_INNER="$(pty_inner_pid)" || NL_INNER=''
    # THE EXEC, NOT THE ANNOUNCE, the rule pr_is_cmd's comment states above: lib/pty-announce
    # publishes its pid before it execs, so for a moment the pid names the wrapper.
    wait_until 10 pr_is_cmd "$NL_INNER" || true
    NL_IS="$(pid_leads_its_session "${NL_INNER:-}")"
}

# ARM 1: no shell is named, and none is used.
nl_start ''
assert_eq "ptyrun:a-shell-free-pty-makes-the-command-the-session-leader" "yes" "$NL_IS"
assert_eq "ptyrun:a-shell-free-pty-still-announces-the-commands-own-pid" "sleep" \
          "$(pr_comm "$NL_INNER")"
# $! STILL THE OWNER, the contract five kill sites depend on and the one thing a new launch path
# could break without any assertion above noticing.
assert_eq "ptyrun:a-shell-free-pty-still-backgrounds-as-the-owner" "owner-alive-and-distinct" \
          "$( { [ -n "$NL_OWNER" ] && [ "$NL_OWNER" != "$NL_INNER" ] && ! pid_is_gone "$NL_OWNER"; } \
              && echo owner-alive-and-distinct || echo "owner=$NL_OWNER inner=$NL_INNER")"
pty_stop "$NL_INNER"

# ARM 2: a shell that ALWAYS interposes is named, AND IGNORED. This is the assertable property --
# not "usually no shell" but "no shell even when one is handed to us" -- and it is what makes the
# shape this harness's to guarantee rather than the host's.
nl_start "$PT_LIB/sh-fake"
assert_eq "ptyrun:a-shell-free-pty-ignores-CS193V_PTY_SHELL" "yes" "$NL_IS"
assert_eq "ptyrun:and-still-announces-the-command-under-that-ignored-shell" "sleep" \
          "$(pr_comm "$NL_INNER")"
pty_stop "$NL_INNER"

# THE CONTROL, AND IT IS THE POINT OF THE GROUP. Same subject, same fixture, knob OFF: the command
# must NOT be the leader. Without it every assertion above passes against a probe stuck on `yes`,
# against a pty_start that took the argv branch unconditionally, and against a run that set
# CS193V_PTY_NOSHELL for the whole lane.
#
# UNDER lib/sh-fake AND NOT THE HOST'S /bin/sh, which is not a detail: on a Mac, bash-as-sh
# exec-optimises this exact command shape, so a host-shell control would answer `yes` for the
# HOST's reason and be red there against a ptyrun behaving perfectly. The fixture always
# interposes, so `no` here is platform-independent.
# NO OWNER VARIABLE HERE, unlike the arms above: pty_stop reads $PTY_OWNER itself, and the
# owner-is-distinct property is arm 1's assertion rather than this control's business.
#
# THE KNOB IS PINNED OFF, not assumed absent, which is ARM 1's rule applied to the thing under
# test: with CS193V_PTY_NOSHELL set for a whole run this control would otherwise take the argv
# path and report `yes` -- a control measuring the configuration instead of the mechanism. Empty
# rather than unset, and through export, because a prefix on pty_start is banned for the shape
# knobs (10-static.sh) and for the reason :1695 records.
export CS193V_PTY_NOSHELL=''
CS193V_PTY_SHELL="$PT_LIB/sh-fake" pty_start 'x\n' sleep 30 >/dev/null 2>&1
unset CS193V_PTY_NOSHELL
NL_C_INNER="$(pty_inner_pid)" || NL_C_INNER=''
wait_until 10 pr_is_cmd "$NL_C_INNER" || true
assert_eq "ptyrun:with-a-shell-the-command-is-not-the-session-leader" "no" \
          "$(pid_leads_its_session "${NL_C_INNER:-}")"
pty_stop "$NL_C_INNER"

# AND NOTHING RE-PARSED THE ARGV, which is the other half of "no shell is consulted" and the half
# a leader check cannot see. Four re-parsings at once: a space inside one argument, a `$`, a `;`
# and a `*`. Through a shell this line is four words, an expansion, a separator and a glob.
#
# A DIRECT CALL AND NO pty_start, because this needs no pid -- and a prefix on an EXTERNAL command
# is safe, the leak above being a property of function calls only. TIMED OUT because the failure
# this is red-first for is a mode that does not exist yet, and ptyrun holds its pty open.
nl_argv="$(printf '\n' | CS193V_PTY_NOSHELL=1 "$DO_TIMEOUT" 20 "$DO_PY" "$PTYRUN" \
             /bin/echo 'a b' '$HOME' ';' '*' 2>&1 | do_tr -d '\r')"
assert_contains "ptyrun:a-shell-free-pty-does-not-re-parse-its-argv" 'a b $HOME ; *' "$nl_argv"
# ...AND THE STRING FORM IS UNCHANGED, which keeps the line above from passing for the wrong
# reason and pins the dual path: there, argv[1] is the WHOLE command and argv[2:] is not a command
# at all. Both spellings have to keep meaning what they say, because eight callers use this one.
nl_str="$(printf '\n' | "$DO_TIMEOUT" 20 "$DO_PY" "$PTYRUN" \
            /bin/echo 'a b' '$HOME' ';' '*' 2>&1 | do_tr -d '\r')"
assert_not_contains "ptyrun:the-string-form-still-takes-one-whole-command" 'a b $HOME' "$nl_str"

# AND THE TWO SHAPES REFUSE EACH OTHER, LOUDLY AND BEFORE ANY PTY EXISTS. They are complements,
# not options: job mode puts a leader above the command, this puts the command in that place.
# MEASURED with the pair half-wired -- the prototype for this change -- and the failure is the
# silent kind: the command ran, NOTHING announced a pid, pty_inner_pid burned its ceiling, and the
# caller's guard reported the instrument instead of the shape. Refused before the fork so there is
# no pty and no master to clean up, and the message lands on the caller's stderr.
#
# TIMED OUT for the same reason as the argv probe: without the refusal this is job mode, whose
# leader holds the slave open on purpose, so an un-timed probe would hang the suite instead of
# failing it.
assert_fail_saying "ptyrun:the-two-pty-shapes-refuse-each-other" "CS193V_PTY_NOSHELL" \
    env CS193V_PTY_NOSHELL=1 CS193V_PTY_JOB=1 "$DO_TIMEOUT" 20 "$DO_PY" "$PTYRUN" /bin/echo hi
assert_exit "ptyrun:and-the-refusal-is-an-error-status" 2 \
    env CS193V_PTY_NOSHELL=1 CS193V_PTY_JOB=1 "$DO_TIMEOUT" 20 "$DO_PY" "$PTYRUN" /bin/echo hi

# ─── the two ways to close the window are not the same event (#169) ───────────
# WHY THIS IS HERE AND NOT IN 70-sighup.sh. That file needs a container and two minutes to ask
# whether the LAUNCHER survives a close; this asks whether ptyrun delivers the close it claims to,
# which needs neither. `syntax:python` in the static tier only COMPILES it, i.e. parse-only -- it
# cannot catch a SIGUSR1 handler that never fires (PEP 475 retries the select, so a handler that
# only sets a flag is invisible until the next byte of I/O, and for a sleeping child there is
# none), a killpg aimed at the wrong group, or a leader that hangs up the terminal on its way out.
#
# BOTH SHELLS, PINNED, for the reason #151 gives above: on this Mac /bin/sh optimises itself away
# for this command shape, so a single-arm version of this group is green here and red on Ubuntu --
# which is exactly how it shipped once already.
#
# THE SUBJECT REPORTS THROUGH A FILE, not stdout, because whether stdout still WORKS is the
# question. It writes a line to fd 1 inside its own HUP handler and records whether that succeeded.
#
# WITH /bin/echo AND NOT `echo`: `echo x > FILE` is a BUILTIN with an fd-1 redirection, and on
# bash 3.2 the bytes a failed write left in the stdout buffer drain into that file too. An earlier
# version of this control reported `Xwrite=fail` -- its own probe poisoned by the defect it was
# measuring (#170). An external command forks and execve's, so it inherits nothing.
#
# A FULL LINE, NOT ONE BYTE: stdout on a tty is line-buffered, so `printf X` with no newline may
# never reach write(2) and returns 0 either way -- a pass that measures nothing.
#
# AND THE HANDLER TAKES A SECOND BEFORE IT WRITES, which is the difference between a test and a
# decoration. MEASURED: with a handler that writes instantly, this group passes in the BROKEN
# shape too -- the launcher's real teardown is 4.6-4.9s, and the bug is only visible to a subject
# that is still working when the terminal is taken away. The sleep slices below are separate, and
# are there because a rude close signals only the session leader while `sleep` runs on untouched.
cat > "$WORK/politeclose.sh" <<'EOS'
#!/bin/sh
trap 'sleep 1; if printf "X\n" 2>/dev/null; then R=ok; else R=fail; fi; /bin/echo "write=$R" > "$1"; exit 42' HUP
/bin/echo up > "$1.up"
i=0
while [ "$i" -lt 120 ]; do sleep 0.5; i=$((i + 1)); done
EOS

# pc_close CLOSE SHELL -> runs the subject under SHELL, closes the window that way, and sets
# PC_REPORT and PC_INNER.
#
# IT SETS GLOBALS RATHER THAN PRINTING, and that is forced rather than stylistic: `$(pc_close ...)`
# would run it in a SUBSHELL, so the pid pty_start published would never reach the caller. That is
# the same trap lib/portable.sh's pty_start comment describes for a pipe, and 60-container.sh's
# close_client for `f &` -- and this function fell into it on the first attempt.
#
# NOTHING HERE ASSERTS ptyrun's EXIT STATUS: it propagates its DIRECT child's, and whether that is
# the command or an interposed shell is the thing #151 established is unknowable. Measured on this
# Mac: 42 under /bin/sh, 129 under lib/sh-fake, same code, same close.
PC_REPORT=''; PC_INNER=''
pc_close() {                          # pc_close usr1|kill9 SHELL -> sets PC_REPORT, PC_INNER
    rm -f "$WORK/pc.out" "$WORK/pc.out.up"
    # EXPORT AND UNSET FOR THE SHAPE KNOB, not a prefix: :1695's rule applies to pty_start as much
    # as to gate_run, and since ptyrun now refuses CS193V_PTY_JOB alongside CS193V_PTY_NOSHELL, a
    # leak out of here would be a refusal somewhere below rather than a quiet shape change.
    # CS193V_PTY_SHELL stays a prefix: it selects a fixture rather than a tree shape, and every
    # arm that cares about it pins it (:893).
    export CS193V_PTY_JOB=1
    CS193V_PTY_SHELL="$2" pty_start 'x\n' \
        sh "$WORK/politeclose.sh" "$WORK/pc.out" >"$WORK/pc.log" 2>&1
    unset CS193V_PTY_JOB
    PC_OWNER="$PTY_OWNER"
    PC_INNER="$(pty_inner_pid)" || PC_INNER=''
    wait_until 15 sh -c "[ -f '$WORK/pc.out.up' ]" || true
    if [ "$1" = usr1 ]; then kill -USR1 "$PC_OWNER" 2>/dev/null; else kill -9 "$PC_OWNER" 2>/dev/null; fi
    wait "$PC_OWNER" 2>/dev/null || true
    wait_until 15 sh -c "[ -s '$WORK/pc.out' ]" || true
    # SELF-DESCRIBING RATHER THAN EMPTY, and that distinction cost six hours once. A subject that
    # never wrote its report used to leave PC_REPORT as the empty string, so `write=ok` and
    # `write=fail` failed TOGETHER with `actual:` blank -- which reads as "the close went the
    # other way" when what happened is that the close did nothing at all. The only trace was the
    # shell's own "No such file or directory" on the suite's stderr, which the suite does not
    # count: four such lines in a transcript of four thousand. Say it in the value instead.
    if [ -s "$WORK/pc.out" ]; then
        PC_REPORT="$(do_tr -d ' \r\n' < "$WORK/pc.out")"
    else
        PC_REPORT='no-report(the-subject-never-wrote-one)'
    fi
}

for pc_arm in "/bin/sh:host-shell" "$PT_LIB/sh-fake:an-interposing-shell"; do
    # AT THE LAST COLON, not the first: the shell half is a path, and a path can hold one (#436).
    pc_sh="${pc_arm%:*}"; pc_name="${pc_arm##*:}"
    # THE POLITE CLOSE: the foreground group is signalled and the terminal survives, so the
    # subject's handler -- still running a second later -- can still write to it.
    pc_close usr1 "$pc_sh"
    assert_eq "ptyrun:a-polite-close-leaves-the-master-open-under-$pc_name" "write=ok" "$PC_REPORT"
    assert_ok "ptyrun:a-polite-close-really-ended-the-command-under-$pc_name" \
              pid_is_gone "${PC_INNER:-0}"
    pty_stop "${PC_INNER:-}"

    # THE CONTROL, and it is the point of the whole exercise: same subject, same shell, and the
    # write goes the other way -- because destroying the pty owner closes the master FIRST. A
    # terminal does not do that when a window is closed; a force quit does. Without this arm the
    # group above would pass just as well against a ptyrun that had no polite close at all.
    pc_close kill9 "$pc_sh"
    assert_eq "ptyrun:a-force-quit-does-not-under-$pc_name" "write=fail" "$PC_REPORT"
    pty_stop "${PC_INNER:-}"
done

# ─── AND NEITHER CLOSE MAY INHERIT THE HARNESS'S OWN SIGHUP ───────────────────
# WHAT THIS IS. `SIG_IGN` survives fork AND execve, and a shell CANNOT arm a trap for a signal
# that was already ignored when it started. So any ancestor of the suite that ignores SIGHUP hands
# that ignore all the way down -- through run-tests.sh, this suite, the backgrounded ptyrun, its
# pty child -- to the `/bin/sh` running politeclose.sh, whose `trap ... HUP` then does nothing at
# all. Measured, with the whole suite started under `nohup`: these six go red together, the
# subject survives BOTH closes, _close_politely burns its full CLOSE_WAIT before giving up, and
# 14-test-harness goes from 62s to 195s. It is not load and it is not a race; `nohup` is one
# instance of the class, and a bare `trap '' HUP` in a FOREGROUND shell reproduces it identically.
#
# WHY IT IS ARRANGED HERE RATHER THAN LEFT TO THE ENVIRONMENT. The group above is green on a
# normally-invoked run whether or not ptyrun defends itself, so it cannot see this. Arranging the
# ignore is the only way to make the defence observable -- and bash can clear an ignore it set
# ITSELF (measured: `trap '' HUP` then `trap - HUP` returns the disposition to default), which is
# what makes the arrangement scopable to these few lines.
#
# NOT THROUGH `timeout`, AND THAT IS LOAD-BEARING. Measured on this host: `timeout` RESETS every
# inherited ignore before exec, so a probe written as `timeout N python3 ptyrun.py ...` -- the
# idiom four other assertions in this file use -- would sanitise the very condition it is trying
# to arrange and pass while measuring nothing. pc_close goes through pty_start, which does not.
#
# NO GRACE ON THE pid_is_gone CHECKS, for the reason the bare form is used above: measured, a
# `wait_until 10 pid_is_gone` PASSES in the broken shape, because the subject does eventually die
# by another route. Promptness is the whole of what is being asserted, so the deadline IS the test.
pc_holders() {                        # how many processes still hold this arm's pty open
    pgrep -f "$WORK/politeclose.sh" 2>/dev/null | do_awk 'END {print NR}'
}
trap '' HUP                           # the arrangement: the suite now ignores SIGHUP
pc_close usr1 /bin/sh
assert_eq "ptyrun:a-polite-close-survives-an-ancestor-that-ignores-sighup" "write=ok" "$PC_REPORT"
assert_ok "ptyrun:and-that-polite-close-really-ended-the-command" pid_is_gone "${PC_INNER:-0}"
pty_stop "${PC_INNER:-}"
pc_close kill9 /bin/sh
assert_eq "ptyrun:a-force-quit-still-reports-a-dead-terminal-under-an-ignored-sighup" \
          "write=fail" "$PC_REPORT"
pty_stop "${PC_INNER:-}"
# THE INVARIANT ptyrun.py ALREADY CLAIMS AND NOTHING CHECKED. Its _be_the_leader docstring says
# "with SIGHUP ignored, a rude close leaks two processes holding the pty; without, none" -- and
# that was measured, written down, and left untested. It is what 35 orphaned pty leaders on this
# machine turned out to be. It is also what separates resetting SIGHUP for the whole pty child
# from resetting it only for the command: the second arms the subject's trap and still leaves the
# leader unkillable, so the assertion above would pass and this one would not.
assert_eq "ptyrun:a-force-quit-leaves-nothing-holding-the-pty" "0" "$(pc_holders)"
# AND THIS ARM REAPS ITS OWN STRAYS. A red run here leaves processes that pty_stop does not reach
# (it kills the owner and the announced pid; the leader's pid is never published) and that
# run-tests.sh does not sweep, so without this a failure here silently costs the next suite a pty.
for pc_stray in $(pgrep -f "$WORK/politeclose.sh" 2>/dev/null); do
    kill -9 "$pc_stray" 2>/dev/null
done
trap - HUP                            # and the arrangement is scoped to the group above

# ─── lib/fgjob.py hands its command a student's SIGINT, and says how it ended (#449) ──────────
# THE SAME CLASS AS THE GROUP ABOVE, ONE SIGNAL OVER. Everything started with `&` by a
# non-interactive shell inherits an ignored SIGINT, which is how every pty here is started -- and
# ptyrun resets SIGHUP alone, so a launcher under it cannot arm its INT trap and a test typing ^C
# at it measures nothing. fgjob is what 30-launcher-shim.sh's signal group runs the launcher
# through. ARRANGED HERE for the reason given above: whether the suite itself arrived with SIGINT
# ignored depends on which lane started it, and only the arrangement makes the defence observable
# from both. Not through `timeout`, which resets inherited ignores and would sanitise it.
fj_run() {                            # fj_run CMD... -> FJ_STATUS, FJ_PID
    rm -f "$WORK/fj.pid" "$WORK/fj.status"
    CS193V_FGJOB_PIDFILE="$WORK/fj.pid" CS193V_FGJOB_STATUS="$WORK/fj.status" \
        "$DO_PY" "$PT_LIB/fgjob.py" "$@" >/dev/null 2>&1
    FJ_STATUS="$(do_tr -d '\n' 2>/dev/null < "$WORK/fj.status")"
    FJ_PID="$(do_tr -d ' \n' 2>/dev/null < "$WORK/fj.pid")"
}
trap '' INT                           # the arrangement: the suite now ignores SIGINT
# A TRAP THE COMMAND ARMS FOR ITSELF, and the self-signal is what lets this run without a pty.
# Under the inherited ignore `trap ... INT` arms nothing and the kill reaches nothing, so the
# command falls through to its `exit 0`.
fj_run bash -c 'trap "exit 7" INT; kill -s INT $$; exit 0'
assert_eq "fgjob:a-command-can-trap-sigint-under-an-ignoring-ancestor" "exit 7" "$FJ_STATUS"
# THE TWO ENDINGS 128+N CANNOT TELL APART, and a parent shell does: it stops on the first and
# carries on past the second (#448, #450).
fj_run /bin/sh -c 'kill -s INT $$; exit 0'
assert_eq "fgjob:a-sigint-death-is-reported-as-a-signal" "signal 2" "$FJ_STATUS"
fj_run /bin/sh -c 'exit 130'
assert_eq "fgjob:an-exit-130-is-reported-as-an-exit" "exit 130" "$FJ_STATUS"
trap - INT                            # and the arrangement is scoped to the group above
# THE COMMAND'S OWN PID, which is what a test that signals the launcher alone has to have.
fj_run /bin/sh -c 'echo "$$" > "$1"' sh "$WORK/fj.self"
# NON-EMPTY FIRST: a pid never published and a command that never wrote one are equal, and empty.
assert_ne "fgjob:a-pid-was-published" "" "$FJ_PID"
assert_eq "fgjob:the-published-pid-is-the-commands-own" \
          "$(run_checker cat "$WORK/fj.self" | do_tr -d ' \n')" "$FJ_PID"

# ─── the shim's signal-test helpers refuse what would measure nothing (#449) ───
# Three things 30-launcher-shim.sh's signal groups lean on, each of which goes wrong in silence:
#   * launcher_pty_silent_wait takes ONE line and not a blank one, because grep -F reads each line
#     of a needle as a pattern of its own (#509): two lines return the wait on either.
#   * shim_ssh_unwedge kills only what is still a wedged call. Its pid file outlives the calls,
#     and a pid the wedge left behind can be a concurrent lane's by the time it runs.
#   * launcher_fg_status says nothing before an ending, not the shell's "No such file".
shim_new
printf 'the second line of a phrase\n' > "$SHIM/silent.out"
PTY_OUT="$SHIM/silent.out"
# shellcheck disable=SC2034   # read by launcher_pty_silent_wait, in the sourced lib
PTY_PID=$$
launcher_pty_silent_wait 1 "$(printf 'a first line\nthe second line of a phrase')" 2>/dev/null
assert_eq "silent-wait:refuses-a-phrase-of-two-lines" "2" "$?"
launcher_pty_silent_wait 1 "   " 2>/dev/null
assert_eq "silent-wait:refuses-a-blank-phrase" "2" "$?"
launcher_pty_silent_wait 1 "the second line of a phrase" 2>/dev/null
assert_eq "silent-wait:finds-a-phrase-of-one-line" "0" "$?"
# The wedge is what a wedged call becomes, `sleep 30`; the decoy is anything else holding a pid the
# file names. Children of this shell, which linger as zombies once killed -- pid_is_gone reads a
# zombie as gone.
sleep 30 >/dev/null 2>&1 & uw_wedge=$!
sleep 31 >/dev/null 2>&1 & uw_decoy=$!
printf '%s\n%s\n' "$uw_wedge" "$uw_decoy" > "$SHIM/ssh_wedge.pids"
shim_ssh_unwedge
if wait_until 10 pid_is_gone "$uw_wedge"; then pass "unwedge:ends-a-wedged-call"
else fail "unwedge:ends-a-wedged-call" "the wedged sleep $uw_wedge is still alive"; fi
# PROVING AN ABSENCE, so a fixed wait: a decoy that is left alone gives no sign of it, and a kill
# sent to it lands well inside this.
sleep 0.5
if pid_is_gone "$uw_decoy"; then fail "unwedge:leaves-any-other-pid-alone" "it killed $uw_decoy, a sleep 31"
else pass "unwedge:leaves-any-other-pid-alone"; fi
# IDENTIFIED BEFORE KILLED, the rule the helper under test now keeps.
kill_if_argv "$uw_wedge" "sleep 30"; kill_if_argv "$uw_decoy" "sleep 31"
# shellcheck disable=SC2034   # read by launcher_fg_status, in the sourced lib
FG_STATUS="$SHIM/no-status-yet"
assert_eq "fg-status:says-nothing-before-an-ending" "" "$(launcher_fg_status 2>&1)"
# launcher_fg_stop TAKES THE WHOLE JOB, a grandchild beneath a wrapper included -- and one that
# ignores the HUP a closing pty sends, as a launcher mid-teardown does, so that the close alone
# would not end it.
fg_start sh -c 'trap "" HUP; sleep 61 & printf "%s\n" "$!" > "$1"; wait' fg-stop "$SHIM/fg-grandchild.pid"
if wait_until 10 test -s "$SHIM/fg-grandchild.pid"; then
    fg_gc="$(cat "$SHIM/fg-grandchild.pid")"
    launcher_fg_stop
    if wait_until 10 pid_is_gone "$fg_gc"; then pass "fg-stop:takes-the-whole-job"
    else fail "fg-stop:takes-the-whole-job" "the wrapper's grandchild $fg_gc outlived it"; fi
    kill_if_argv "$fg_gc" "sleep 61" KILL
else
    fail "fg-stop:takes-the-whole-job" "the wrapper never published its grandchild"
    launcher_fg_stop
fi
# shim_kill_hung ENDS A CALL podman-fake HUNG, in any shim of this run, by its pid file and argv --
# and nothing else that a pid file names (#495 review). The hang is what the fake's *_hang_at
# knobs turn a call into, `sleep 3600`; the decoy is any other process a file could name.
sleep 3600 >/dev/null 2>&1 & kh_hung=$!
sleep 3601 >/dev/null 2>&1 & kh_decoy=$!
printf '%s\n' "$kh_hung" > "$SHIM/info_hung.pid"
printf '%s\n' "$kh_decoy" > "$SHIM/machine_inspect_hung.pid"
shim_kill_hung
if wait_until 10 pid_is_gone "$kh_hung"; then pass "kill-hung:ends-a-hung-call"
else fail "kill-hung:ends-a-hung-call" "the hung sleep $kh_hung is still alive"; fi
# PROVING AN ABSENCE, so a fixed wait: a decoy left alone gives no sign of it.
sleep 0.5
if pid_is_gone "$kh_decoy"; then fail "kill-hung:leaves-any-other-pid-alone" "it killed $kh_decoy, a sleep 3601"
else pass "kill-hung:leaves-any-other-pid-alone"; fi
kill_if_argv "$kh_hung" "sleep 3600" KILL; kill_if_argv "$kh_decoy" "sleep 3601" KILL
rm -f "$SHIM/info_hung.pid" "$SHIM/machine_inspect_hung.pid"
# pgid_empty REFUSES WHAT IT CANNOT MEASURE (#495 review), with 2 rather than either answer: a group
# that is not a number, and this suite's own -- never empty, and a caller might go on to signal it.
pgid_empty '' 2>/dev/null;    assert_eq "pgid-empty:refuses-an-empty-group" "2" "$?"
pgid_empty 'x1' 2>/dev/null;  assert_eq "pgid-empty:refuses-a-group-that-is-not-a-number" "2" "$?"
pgid_empty "$(pid_pgid $$)" 2>/dev/null; assert_eq "pgid-empty:refuses-this-suites-own-group" "2" "$?"
# A LIVE GROUP IS NOT EMPTY, and the same group is once its last member has gone: fg_start's job,
# whose one command sleeps until killed, and fgjob, which leaves as soon as it has reaped it.
fg_start sleep 62
pe_pid="$(launcher_fg_pid)"; pe_g="$(pid_pgid "$pe_pid")"
pgid_empty "$pe_g" 2>/dev/null; assert_eq "pgid-empty:a-live-group-is-not-empty" "1" "$?"
kill_if_argv "$pe_pid" "sleep 62" KILL
if wait_until 10 pgid_empty "$pe_g"; then pass "pgid-empty:a-group-whose-members-have-gone-is-empty"
else fail "pgid-empty:a-group-whose-members-have-gone-is-empty" "group [$pe_g] still has members"; fi
launcher_fg_stop
# msg_last_line ANSWERS A MISSING KEY WITH TEXT NOTHING PRINTS -- not msg()'s own placeholder, which
# the launcher prints for that key too, so a wait for it would succeed (#509).
assert_eq "msg-last-line:a-missing-key-is-not-msgs-placeholder" "(no line of no.such-key to match)" \
          "$(msg_last_line no.such-key)"
shim_cleanup
# shim_new redirected TMPDIR into the shim shim_cleanup has just deleted; see the cleanup section.
export TMPDIR="$WORK"


# ─── lib/ptydrive.py drives a pty from a described conversation (#206) ────────
# THE DIFFERENCE FROM ptyrun ABOVE, and why this is a second file rather than a flag. ptyrun
# forwards a STREAM: whatever is on its stdin reaches the child as fast as the child will take it,
# which is right for the eight callers that only want a pty and a few keystrokes. ptydrive answers
# a different question -- WHEN may the next keystroke go, and IS THE CHILD WHERE THE TEST THINKS IT
# IS -- so it needs the master fd, the accumulated output and the slave's termios in one loop.
# Keeping them apart is what leaves the twenty assertions above measuring what they always did.
#
# WHAT #206 WAS. lib/setup-git-shim.sh's sg_feed slept 0.3s between keystrokes with no knowledge of
# the child. Measured at that pacing: the first answer is echoed at byte offset 0 -- before the
# program's first byte -- 10 runs of 10, and the 93-character token lands in the transcript before
# `stty -echo` runs, on a margin of 256-260ms. In 90-setup-git-github.sh that is a REAL credential
# and :235 records the transcript to a file.
#
# EVERY FIXTURE HERE IS A `bash -c` SCRIPT, NOT setup-git. What is being measured is the driver's
# own rules -- the gate, the state test, the divergence report, the exit code -- and a fixture that
# can be read in six lines is worth more than one that needs the container.
PTYDRIVE="$TESTS_DIR/lib/ptydrive.py"

# A step on the wire is four tab-separated fields: KIND, NAME, NEEDLES (0x1f-separated), KEYS.
pd_step() {                           # pd_step KIND NAME NEEDLES KEYS
    printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4"
}
pd_run() {                            # pd_run REPORT FIXTURE  <steps on stdin  -> transcript
    CS193V_DRIVE_REPORT="$1" timeout 30 python3 "$PTYDRIVE" "bash $(sh_quote "$2")" 2>&1 | do_tr -d '\r'
}

# EVERY `line` FIXTURE SHOWS THE CURSOR, and that is a property of the driver worth stating here
# rather than a quirk of these scripts. Canonical+echo is the terminal's RESTING state -- true
# before the child has even started -- so unlike a keystroke read it is no evidence at all that a
# read is armed, and `read -r` produces no kernel transition of any kind (measured, both
# platforms). What setup-git's read_line does instead is show the cursor for exactly as long as it
# is waiting (files/setup-git:396, cs193v-ui.sh:73), which issue #53 put there so that "a prompt
# with no cursor cannot be told from a program that has stopped". ptydrive requires that marker,
# so a fixture standing in for setup-git must emit it too.
PD_SHOW='\033[?25h'

# THE HAPPY CASE: a line read and a keystroke read, each gated on its own screen.
cat > "$WORK/pd-two.sh" <<CHILD
printf 'FIRST SCREEN $PD_SHOW'
IFS= read -r a
printf '\nSECOND SCREEN '
IFS= read -rsn1 k
printf '\nA=[%s] K=[%s]\n' "\$a" "\$k"
CHILD
pd_out="$( { pd_step line one 'FIRST SCREEN' 'hello\n'
             pd_step menu two 'SECOND SCREEN' 'X'; } | pd_run "$WORK/pd-r1" "$WORK/pd-two.sh")"
assert_says "ptydrive:each-step-waits-for-its-own-screen" "A=[hello] K=[X]" "$pd_out"
assert_eq "ptydrive:a-clean-run-reports-no-failure" "0" \
          "$(grep -c '^FAIL' "$WORK/pd-r1" || true)"

# THE FOURTH KIND, WHICH IS SUDO'S SHAPE (#226). Canonical with echo off: neither the resting
# state nor either keystroke read, and reached by no cursor marker -- so for `password` the level
# is the arm. The fixture is `stty -echo` with a plain `read`, which is what sudo does; a `secret`
# step must NOT be satisfied by it, because that would mean a token could be typed into a
# terminal that is still canonical.
cat > "$WORK/pd-pw.sh" <<'CHILD'
printf 'PASSWORD SCREEN '
stty -echo
IFS= read -r pw
stty echo
printf '\nPW=[%s]\n' "$pw"
CHILD
pd_out="$(pd_step password pw 'PASSWORD SCREEN' 'hunter2\n' | pd_run "$WORK/pd-r-pw" "$WORK/pd-pw.sh")"
assert_says "ptydrive:answers-a-canonical-echo-off-read" "PW=[hunter2]" "$pd_out"
assert_eq "ptydrive:the-password-kind-reports-no-failure" "0" \
          "$(grep -c '^FAIL' "$WORK/pd-r-pw" || true)"
# AND IT WAS NOT ECHOED, which is the whole reason the kind checks the level: the driver writes
# only once the terminal says echo is off, so the secret is not in the transcript.
assert_not_contains "ptydrive:does-not-echo-the-password" "hunter2
" "$(printf '%s' "$pd_out" | sed 's/PW=\[hunter2\]//')"
# THE NEGATIVE THAT KEEPS THE TWO KINDS APART. A `secret` step wants BOTH off; this child leaves
# ICANON set, so it must refuse rather than type into it.
pd_out="$(pd_step secret pw 'PASSWORD SCREEN' 'github_pat_NOTTHIS\n' | pd_run "$WORK/pd-r-pw2" "$WORK/pd-pw.sh")"
assert_not_contains "ptydrive:a-secret-step-refuses-a-canonical-read" "github_pat_NOTTHIS" "$pd_out"
assert_contains "ptydrive:says-which-read-it-was-never-at" "never at a secret read" \
                "$(cat "$WORK/pd-r-pw2")"

# THE STATE TEST, and it is the one that makes a leaked credential unreachable rather than
# unlikely. This child reads a line with the terminal ECHOING; a `secret` step must refuse to type
# into it rather than pasting a credential somewhere it will be echoed back.
cat > "$WORK/pd-echo.sh" <<CHILD
printf 'TOKEN SCREEN $PD_SHOW'
IFS= read -r a
printf '\nGOT=[%s]\n' "\$a"
CHILD
pd_out="$(pd_step secret tok 'TOKEN SCREEN' 'github_pat_SECRETVALUE\n' \
          | pd_run "$WORK/pd-r2" "$WORK/pd-echo.sh")"
# THE GUARD, and it is not decoration: the assertion below is a NEGATIVE one, so it passes on an
# empty transcript and on a python traceback alike -- which is #79 exactly, and is what this very
# group looked like before ptydrive.py existed. Prove the child ran before believing the secret
# stayed out of its output.
assert_contains "ptydrive:the-echoing-child-really-ran" "TOKEN SCREEN" "$pd_out"
assert_not_contains "ptydrive:refuses-to-type-a-secret-into-an-echoing-terminal" \
                    "github_pat_SECRETVALUE" "$pd_out"
assert_contains "ptydrive:says-the-terminal-was-never-at-a-secret-read" \
                "never at a secret read" "$(cat "$WORK/pd-r2")"

# A SCREEN THAT IS NEVER DRAWN IS A DIVERGENCE, NAMED, AND NOT A HANG. This is the shape a reflow
# makes: the child is parked at a read that the step does not describe.
cat > "$WORK/pd-other.sh" <<CHILD
printf 'A DIFFERENT SCREEN $PD_SHOW'
IFS= read -r a
printf '\ndone\n'
CHILD
pd_out="$(pd_step line ghost 'THIS SCREEN DOES NOT EXIST' 'x\n' \
          | CS193V_DRIVE_SETTLE_SECS=0.5 CS193V_DRIVE_STEP_SECS=6 \
            pd_run "$WORK/pd-r3" "$WORK/pd-other.sh")"
assert_contains "ptydrive:names-the-step-that-diverged" "ghost" "$(cat "$WORK/pd-r3")"
assert_contains "ptydrive:shows-the-screen-the-child-is-parked-on" \
                "A DIFFERENT SCREEN" "$(cat "$WORK/pd-r3")"
# AND IT RAN AT THE TIMINGS IT ASKED FOR (#458). A prefix binds to the one simple command it
# precedes, so on the pipeline's first stage it set them for pd_step and ptydrive ran at its 2s/20s
# defaults -- green all the same, at four times the cost. The report states both timings it had,
# and the settle is the one this case spends: a divergence is called after it, never the deadline.
assert_contains "ptydrive:the-divergence-case-reaches-ptydrive-with-its-timings" \
                "(6s allowed, 0.5s to settle)" "$(cat "$WORK/pd-r3")"

# rc 90 IS THE CONVERSATION GOING WRONG, and it is deliberately not a child status and not 124.
# A caller reading only the exit code can still tell "the flow diverged" from "the program failed"
# from "the whole-run ceiling fired".
# A FUNCTION, for pr_exit7's reason: $PTYDRIVE is a path into the checkout (#436).
pd_diverge() {
    printf 'line\tghost\tNOPE\tx\\n\n' \
        | CS193V_DRIVE_SETTLE_SECS=0.5 CS193V_DRIVE_STEP_SECS=4 \
          python3 "$PTYDRIVE" "bash $(sh_quote "$WORK/pd-other.sh")" >/dev/null 2>&1
}
assert_exit "ptydrive:a-divergence-exits-90" 90 pd_diverge

# NOTHING THIS PROCESS SAYS MAY REACH stdout OR stderr. lib/setup-git-shim.sh's runner ends `2>&1`,
# so a diagnostic of ours would land IN the transcript under test -- read by every assertion in
# 35-setup-git-shim.sh, counted by its 80-column row lint, and searched for the token. A malformed
# script is the case that used to break this rule, by raising SystemExit.
pd_out="$(printf 'line\tonly-three-fields\tNEEDLE\n' \
          | pd_run "$WORK/pd-r4" "$WORK/pd-two.sh")"
assert_eq "ptydrive:a-malformed-script-says-nothing-on-the-transcript" "" "$pd_out"
assert_contains "ptydrive:a-malformed-script-is-reported-in-the-report-file" \
                "want 4" "$(cat "$WORK/pd-r4")"

# THE LOSS DETECTOR: bytes stranded in the input queue across a tty mode change (#206). Gating
# means nothing is written ahead of a prompt, but a keystroke is still briefly QUEUED between the
# write and the child's read, and a mode change inside that window destroys it -- silently, because
# the following read SUCCEEDS and returns the wrong answer. This fixture strands five bytes on
# purpose by over-sending: the child takes `X` with `read -rsn1`, restores canonical, and `\ntwo\n`
# does not survive it.
#
# THE SLEEP IS WHAT MAKES THE STRAND A FACT RATHER THAN A COINCIDENCE, and it has to outlast
# ptydrive's STRAND_SECS: the detector now gives a queue that long to drain before calling it
# stranded, so a fixture that reads again sooner would be reporting ordinary delivery. Fixed
# rather than a `wait_until`, and for the reason lib/assert.sh gives: what is being proved here is
# that NOTHING read those five bytes, and polling for an absence succeeds immediately.
cat > "$WORK/pd-loss.sh" <<CHILD
printf 'KEY SCREEN '
IFS= read -rsn1 k
sleep 2
printf '\nLINE SCREEN $PD_SHOW'
IFS= read -r b
printf '\nK=[%s] B=[%s]\n' "\$k" "\$b"
CHILD
{ pd_step menu oversend 'KEY SCREEN' 'X\ntwo\n'
  pd_step line later 'LINE SCREEN' 'z\n'; } | pd_run "$WORK/pd-r6" "$WORK/pd-loss.sh" >/dev/null
assert_contains "ptydrive:reports-bytes-stranded-by-a-tty-mode-change" \
                "LOST" "$(cat "$WORK/pd-r6")"
assert_contains "ptydrive:counts-the-bytes-that-were-stranded" \
                "5 byte(s) still unread" "$(cat "$WORK/pd-r6")"
# AND IT BLAMES THE STEP THAT SENT THEM (#465). The detector notices once the gate has moved on, so
# the step it is waiting on is `later`, which sent nothing; sg_conversation prints this name as
# "diverged at step:", and naming `later` sends whoever reads it to the wrong keystroke.
assert_eq "ptydrive:a-loss-names-the-step-that-sent-the-bytes" "oversend LOST" \
          "$(awk -F '\t' '$1 == "FAIL" { print $2, $3 }' "$WORK/pd-r6")"
# AND THE CONTROL FOR IT, which is the half that matters: the ordinary end of a `read -rsn1` IS a
# cbreak -> canonical transition, so a detector comparing a mode change against a stale queue count
# calls every clean run a loss. An earlier draft did exactly that. Same child, driven one step per
# read, nothing stranded, nothing reported.
{ pd_step menu k 'KEY SCREEN' 'X'
  pd_step line l 'LINE SCREEN' 'two\n'; } | pd_run "$WORK/pd-r7" "$WORK/pd-loss.sh" >/dev/null
assert_eq "ptydrive:a-clean-read-restore-is-not-a-loss" "0" \
          "$(grep -c 'LOST' "$WORK/pd-r7" || true)"

# AND THE CONTROL FOR THE OTHER ORDER, which is the one that bounced PR #249. A gated keystroke is
# QUEUED between our write and the child's read, and the child ARMING that read is itself a tty
# mode change — so at the instant it happens, ordinary delivery and a strand look identical.
# Measured in 35-setup-git-shim.sh's retoken case on a 2-core box under load: 3 runs in 8 crossed
# a mode change with a keystroke queued, all canonical -> cbreak, all consumed by the next read,
# all 8 conversations correct. Which of them went red was decided by where a 20ms poll landed.
#
# THE GAP IS WIDENED TO A THIRD OF A SECOND SO THE ASSERTION IS NOT ITSELF A RACE: `stty` arms the
# keystroke read, the byte waits, and only then does anything read it. In the real thing that gap
# is one preemption wide.
#
# THE KEYSTROKE IS AN ENTER, and that is forced rather than chosen: FIONREAD on a canonical queue
# answers `inq_canon`, which is 0 until a LINE is complete, so a queued `z` is invisible to the
# detector and would prove nothing. `\n` is a complete (empty) line, counts 1, and is exactly what
# every menu step in fixtures/setup-git-flows.txt sends.
#
# THE CHILD GETTING PAST ITS READ IS THE PROOF, since Enter reads back as the empty string either
# way: a byte that really had been lost leaves that `read` blocked until the ceiling. A SECOND STEP
# FOLLOWS IT for the same reason pd-loss has one — the detector is not asked anything once the
# script is exhausted, so a one-step fixture would pass against any driver at all.
#
# AND THE SECOND STEP WAITS OUT THE DETECTOR'S GRACE (#465), which is the half the first draft of
# this missed: its screen came 0.3s after the drain, the script was then exhausted, and a detector
# that never let go of a drained queue passed -- measured, with a mutant that never confirms a
# suspicion away. So the child sleeps past STRAND_SECS before drawing it, and STRAND_SECS is
# pinned on pd_run so an exported one cannot outlast the sleep. FIXED rather than a `wait_until`,
# for the reason lib/assert.sh gives: what this proves is that NO LOST came, and polling for an
# absence succeeds immediately. Whether a suspicion was armed at all is a 0.3s window on a real
# pty, so the replay below asserts that half, where no window is involved.
cat > "$WORK/pd-inflight.sh" <<CHILD
printf 'KEY SCREEN $PD_SHOW'
sleep 0.3
stty -icanon -echo
sleep 0.3
IFS= read -rsn1 k
stty icanon echo
sleep 2
printf '\nLINE SCREEN $PD_SHOW'
IFS= read -r b
printf '\nB=[%s]\n' "\$b"
CHILD
pd_out="$({ pd_step line inflight 'KEY SCREEN' '\n'
            pd_step line later 'LINE SCREEN' 'two\n'; } \
          | CS193V_DRIVE_STRAND_SECS=1 pd_run "$WORK/pd-r8" "$WORK/pd-inflight.sh")"
assert_says "ptydrive:a-keystroke-in-flight-still-reaches-the-read" "B=[two]" "$pd_out"
assert_eq "ptydrive:delivery-in-flight-is-not-a-loss" "0" \
          "$(grep -c 'LOST' "$WORK/pd-r8" || true)"

# THE CONTROL, without which every assertion above passes against a driver that merely sleeps:
# the child does not draw its screen for a full second, and the step must not have been sent
# before it did. `A=[]` is what an unsynchronised write produces here.
cat > "$WORK/pd-slow.sh" <<CHILD
sleep 1
printf 'LATE SCREEN $PD_SHOW'
IFS= read -r a
printf '\nA=[%s]\n' "\$a"
CHILD
assert_says "ptydrive:really-waits-rather-than-sleeping" "A=[typed]" \
            "$(pd_step line slow 'LATE SCREEN' 'typed\n' | pd_run "$WORK/pd-r5" "$WORK/pd-slow.sh")"

# ─── the same rules, replayed against a child that runs where we say (#253, #447) ───
# pd-loss ABOVE CANNOT GO RED ON DEMAND, and #253 is why that matters: it reported no LOST about
# one run in 115 under load, a race that instrumenting the loop hid (0/40 with probes in place).
# So the adversary is scripted. lib/ptydrive.py's converse() learns about the child only through a
# Terminal, and the fake one below is a scripted child released by the driver's own LOOKS -- its
# mode() and queued() calls. After drawing its screen it arms only after the Kth look, and after
# a keystroke arrives it answers only after the Jth look since. Every K below 8 and J below 5 is
# played, which lands the arm between every two adjacent looks of the first few ticks. Fake time,
# so the forty runs cost a fraction of a second.
#
# THE CHILD IS pd-loss.sh, op for op -- or pd-inflight.sh for the third verdict -- under the line
# discipline lib/ptydrive.py's header measured: a cbreak -> canonical restore with bytes queued
# makes the whole queue ONE line, and a canonical FIONREAD counts complete lines only. Three
# verdicts, each over all forty placements:
#
#     strand   the over-send is LOST, five bytes, across the edge that stranded them
#              (icanon False -> True), not on a suspicion armed early on the wrong edge, blaming
#              the step that sent them (#465) -- and with the NOTE every suspicion writes, which is
#              what makes clean's zero mean anything
#     clean    one step per read goes through with no NOTE, i.e. no suspicion ever armed: a menu
#              leaves raw only by reading, so `icanon True -> False with N queued` (#255's shape)
#              means a detector look older than the gate's. Also strand's control -- a detector
#              that called everything stranded would pass that one.
#     inflight a key written canonical and read raw IS suspected (a NOTE), and is then let go of
#              rather than called LOST, with the run outlasting the grace (#465): the real-pty
#              pd-inflight above can only show the second half, its suspicion being a 0.3s window
cat > "$WORK/pd-replay.py" <<'PY'
import io
import os
import sys

sys.dont_write_bytecode = True          # never a __pycache__ beside lib/ptydrive.py
sys.path.insert(0, os.path.dirname(os.path.abspath(sys.argv[1])))
import ptydrive as pd                   # noqa: E402

TICK = 0.02                             # ptydrive's select timeout


class Sink(object):
    """A Report that keeps what it is told."""
    def __init__(self):
        self.rows = []

    def line(self, *fields):
        self.rows.append("\t".join(str(f) for f in fields))

    def detail(self, text):
        self.rows.append("# " + str(text))


class Child(object):
    """Terminal's calls, answered by a scripted child and just enough line discipline. read() is
    one tick of fake time; mode() and queued() are the looks that release a held child."""

    def __init__(self, ops, arm_after, answer_after):
        self.ops, self.arm_after, self.answer_after = list(ops), arm_after, answer_after
        self.n, self.icanon = 0, True           # ticks so far; both reads set ICANON with ECHO
        self.queue, self.lines = "", 0          # unread input; what a canonical FIONREAD counts
        self.out, self.hold, self.wake = "", 0, None
        self.run()

    def clock(self):
        return self.n * TICK

    def read(self):
        self.n += 1
        if self.n > 3 * pd.STEP_SECS / TICK:
            return b""                          # a bound, so a broken rule cannot spin forever
        self.run()
        data, self.out = self.out.encode(), ""
        return data or (None if self.ops else b"")

    def mode(self):
        seen = (self.icanon, self.icanon)
        self.looked()
        return seen

    def queued(self):
        seen = self.lines if self.icanon else len(self.queue)
        self.looked()
        return seen

    def send(self, keys):
        self.queue += keys.decode()
        if self.icanon:
            self.lines = max(self.lines, self.queue.rfind("\n") + 1)
        self.hold = self.answer_after
        self.run()

    def record(self, data):
        pass                                    # the transcript: nobody reads this one

    def release(self):
        self.hold = 0                           # nobody is looking any more: run free

    def where(self):
        return []

    def looked(self):
        if self.hold:
            self.hold -= 1
            if not self.hold:
                self.run()

    def run(self):
        while self.ops and not self.hold:
            op, arg = self.ops[0][0], self.ops[0][1:]
            if op == "say":
                self.out += arg[0]
            elif op == "hold":                  # where the arm lands: the replay's choice
                self.hold = self.arm_after
            elif op == "raw":                   # `read -rsn1` arming
                self.icanon = False
            elif op == "cooked":                # ... and restoring: the queue becomes ONE line
                self.icanon, self.lines = True, len(self.queue)
            elif op in ("key", "line"):         # one byte raw; through the first newline cooked
                n = (1 if self.queue else 0) if op == "key" else \
                    self.queue.find("\n", 0, self.lines) + 1
                if not n:
                    return
                self.queue, self.lines = self.queue[n:], max(0, self.lines - n)
            elif op == "sleep":
                self.wake = self.clock() + arg[0] if self.wake is None else self.wake
                if self.clock() < self.wake:
                    return
                self.wake = None
            self.ops.pop(0)


def session(*rows):
    steps, error = pd.read_script(io.BytesIO("".join("\t".join(r) + "\n" for r in rows).encode()))
    if error:
        raise SystemExit("replay: " + error)
    return steps


def play(ops, steps, arm_after, answer_after):
    child, sink = Child(ops, arm_after, answer_after), Sink()
    failure, sent = pd.converse(steps, sink, child, child.clock)
    return failure, sent, sink.rows


def verdict(name, ops, steps, good):
    misses = []
    for arm_after in range(8):
        for answer_after in range(5):
            failure, sent, rows = play(ops, steps, arm_after, answer_after)
            notes = sum(1 for r in rows if r.startswith("NOTE"))
            if not good(failure, sent == len(steps), notes):
                misses.append("K=%d J=%d: %s, %d of %d sent, %d NOTE(s)"
                              % (arm_after, answer_after,
                                 failure and "%s %s" % (failure[0], failure[2]),
                                 sent, len(steps), notes))
    print("%s %d/40%s" % (name, 40 - len(misses), misses and "; first miss " + misses[0] or ""))


# pd-loss.sh: draw, take one key raw, restore, sleep past the detector's grace, draw, read a line.
LOSS = [("say", "KEY SCREEN "), ("hold",), ("raw",), ("key",), ("cooked",),
        ("sleep", 2 * pd.STRAND_SECS),
        ("say", "\nLINE SCREEN \x1b[?25h"), ("line",), ("say", "\ndone\n")]
STRANDED = "5 byte(s) still unread: icanon False -> True"
verdict("strand", LOSS, session(("menu", "oversend", "KEY SCREEN", "X\\ntwo\\n"),
                                ("line", "later", "LINE SCREEN", "z\\n")),
        lambda f, all_sent, notes: f is not None and f[0] == "LOST" and STRANDED in f[2]
                                   and f[1]["name"] == "oversend"
                                   and notes >= 1)
verdict("clean", LOSS, session(("menu", "k", "KEY SCREEN", "X"),
                               ("line", "l", "LINE SCREEN", "two\\n")),
        lambda f, all_sent, notes: f is None and all_sent and notes == 0)

# pd-inflight.sh: a line read's Enter arrives, then the child goes raw before reading it, reads it,
# restores, and outlives the grace before its next screen.
INFLIGHT = [("say", "KEY SCREEN \x1b[?25h"), ("sleep", 0.3), ("hold",), ("raw",), ("sleep", 0.3),
            ("key",), ("cooked",), ("sleep", 2 * pd.STRAND_SECS),
            ("say", "\nLINE SCREEN \x1b[?25h"), ("line",), ("say", "\ndone\n")]
verdict("inflight", INFLIGHT, session(("line", "inflight", "KEY SCREEN", "\\n"),
                                      ("line", "later", "LINE SCREEN", "two\\n")),
        lambda f, all_sent, notes: f is None and all_sent and notes >= 1)

# #447's report, reached two ways: a menu drawn and then never at its read, and one drawn half a
# tick after the deadline whose read arms a tick later. Printed whole, for the shell to read.
MENU = session(("menu", "pick", "MENU SCREEN", "\\n"))
for name, ops in (("never", [("say", "MENU SCREEN "), ("sleep", 10 * pd.STEP_SECS)]),
                  ("late", [("sleep", pd.STEP_SECS + TICK / 2), ("say", "MENU SCREEN "),
                            ("sleep", TICK), ("raw",), ("key",)])):
    for row in play(ops, MENU, 0, 0)[2]:
        print("%s| %s" % (name, row))
PY
# THE TIMINGS ARE PINNED, because the verdicts are written against them: a developer's exported
# CS193V_DRIVE_STEP_SECS=1 would otherwise shrink "never"'s thousand looks to fifty.
CS193V_DRIVE_STEP_SECS=20 CS193V_DRIVE_STRAND_SECS=1 CS193V_DRIVE_SETTLE_SECS=2 \
    run_checker python3 -B "$WORK/pd-replay.py" "$PTYDRIVE" > "$WORK/pd-replay.out" 2>&1
# `|| cat`: a replay that died has no verdict line, and then its traceback is the actual value.
pd_replay() { grep -- "$1" "$WORK/pd-replay.out" || cat "$WORK/pd-replay.out"; }
assert_eq "ptydrive:replay-a-strand-is-reported-wherever-the-child-arms" "strand 40/40" \
          "$(pd_replay '^strand ')"
assert_eq "ptydrive:replay-a-clean-keystroke-is-never-suspected-wherever-the-child-arms" \
          "clean 40/40" "$(pd_replay '^clean ')"
assert_eq "ptydrive:replay-delivery-in-flight-is-suspected-and-then-let-go" \
          "inflight 40/40" "$(pd_replay '^inflight ')"

# #447, WHICH THE SENTENCE ALONE CANNOT DIAGNOSE. A menu step that times out says "the screen
# arrived but the terminal was never at a menu read (icanon=True echo=True, cursor_show=False)",
# and the replay reaches those exact words from a child that NEVER armed and from a screen that
# simply came LATE. Those want different fixes, so the report now says what the driver saw during
# the step: here, a thousand looks after the screen against exactly one.
pd_447='the screen arrived but the terminal was never at a menu read (icanon=True echo=True, cursor_show=False)'
assert_contains "ptydrive:replay-a-child-that-never-arms-times-out-as-447-did" "$pd_447" \
                "$(pd_replay '^never| FAIL')"
assert_contains "ptydrive:replay-a-screen-at-the-deadline-times-out-as-447-did" "$pd_447" \
                "$(pd_replay '^late| FAIL')"
assert_match "ptydrive:a-timeout-says-the-child-had-every-look-and-never-armed" \
             'the screen matched at \+20ms, and the [0-9]{3,} look\(s\) from then on found: canonical\+echo x[0-9]{3,}$' \
             "$(pd_replay '^never| #')"
assert_match "ptydrive:a-timeout-says-a-late-screen-had-one-look" \
             'the screen matched at \+20020ms, and the 1 look\(s\) from then on found: canonical\+echo x1$' \
             "$(pd_replay '^late| #')"

# AND WHERE THE CHILD WAS, which only a real pty can show: a TIMEOUT lists the pty's processes
# with their state, so "never armed" comes with what it was doing instead. The child here draws a
# menu's screen and then sleeps in canonical mode, so the step times out -- after one second, not
# twenty, and the variable is on pd_run because that is the command it has to reach.
cat > "$WORK/pd-stuck.sh" <<'CHILD'
printf 'STUCK SCREEN '
sleep 20
CHILD
pd_step menu stuck 'STUCK SCREEN' 'x' \
    | CS193V_DRIVE_STEP_SECS=1 pd_run "$WORK/pd-r9" "$WORK/pd-stuck.sh" >/dev/null
assert_contains "ptydrive:a-stuck-menu-times-out" "never at a menu read" "$(cat "$WORK/pd-r9")"
assert_match "ptydrive:a-timeout-names-the-terminals-foreground-group" \
             "^#   the terminal's foreground process group: [0-9]+$" "$(cat "$WORK/pd-r9")"
assert_match "ptydrive:a-timeout-lists-what-the-child-was-doing" \
             '^#   pid [0-9]+ ppid [0-9]+ pgid [0-9]+  [^ ]+ [^ ]+  .*sleep$' "$(cat "$WORK/pd-r9")"

# ─── the installer's pty door survives a space in $PATH (#141) ────────────────
# installer_tty BUILDS A COMMAND STRING, for the reason its own comment gives, and that string is
# parsed a SECOND time before `env` ever sees it: do_script hands it to ptyrun.py, whose child
# execs `/bin/sh -c "$cmd"`. So an unquoted value containing a space word-splits there -- `env`
# takes the first fragment as its assignment and the NEXT one as the program to run:
#
#     env: 'Keith/bin:/mnt/c/Program': No such file or directory
#
# AND THAT IS NOT AN EXOTIC PATH. WSL's interop.appendWindowsPath defaults to true, so every WSL
# host with interop enabled carries the Windows PATH into $PATH -- and `/mnt/c/Program Files` is
# on every Windows machine. #141 was all seven pty cases in 25-installer.sh red on any WSL machine
# and green on every Linux and Mac one, which is why no run here had ever seen it.
#
# THE SPACE IS INJECTED, NOT BORROWED FROM THE AMBIENT $PATH. A Mac, a CI runner and a plain
# Linux box have no space to find, so a check that read the real PATH would pass on all three
# having measured nothing -- and those are the machines this suite normally runs on.
PATH_SP="$WORK/dir with spaces"
mkdir -p "$PATH_SP"
shim_new
# The probe echoes what ARRIVED, rather than only proving something ran: a "fix" that stripped the
# offending entry out of PATH, or dropped the shim off the front of it, would satisfy a bare "the
# installer started" and quietly break every other case in 25-installer.sh.
cat > "$SHIM/probe.sh" <<'PROBE'
printf 'PROBE-RAN home=[%s]\nPROBE-PATH=[%s]\n' "$HOME" "$PATH"
PROBE
door_out="$(PATH="$PATH_SP:$PATH" installer_tty '\n' "$SHIM/probe.sh" | strip_ansi)"
assert_says     "installer-door:tty-runs-with-a-space-in-PATH" "PROBE-RAN" "$door_out"
assert_says_not "installer-door:tty-does-not-word-split-PATH" "No such file or directory" "$door_out"
# The two properties 10-static.sh asserts of the door's TEXT, measured on the door's BEHAVIOUR.
assert_says "installer-door:tty-really-put-the-shim-first" "PROBE-PATH=[$SHIM:" "$door_out"
assert_says "installer-door:tty-kept-the-spaced-entry"     "$PATH_SP"          "$door_out"
assert_says "installer-door:tty-really-redirected-HOME"    "home=[$SHIM/home]" "$door_out"

# ─── ...and every door survives a hostile checkout path (#436) ─────────────────
# #141'S SINGLE QUOTES ARE ENOUGH FOR A SPACE AND NOT FOR A `'`, which ends the wrap early and hands
# /bin/sh a string it cannot parse. The launcher's doors did not quote at all: launcher_tty_repo
# pasted $REPO/cs193v in bare, so a checkout with a space in its path broke every pty launch in
# 70-sighup.sh and 80-launcher-live.sh. Every door now builds its string through sh_quote
# (lib/portable.sh), and each is driven here with a script or launcher that lives under
# $HOSTILE_NAME and an argument that IS it. The stubs report what ARRIVED, argument by argument.
HD="$WORK/$HOSTILE_NAME"
mkdir -p "$HD"
cat > "$HD/cs193v" <<'STUB'
#!/bin/sh
printf 'STUB-RAN argc=%s\n' "$#"
for a in "$@"; do printf 'STUB-ARG=[%s]\n' "$a"; done
IFS= read -r _ || :
STUB
chmod 755 "$HD/cs193v"
cat > "$HD/probe.sh" <<'PROBE'
printf 'PROBE-RAN extra=[%s]\n' "${HD_EXTRA-unset}"
PROBE
# sh_quote ITSELF, read back by the shell every door hands its string to: the worst name, a lone
# quote, two, nothing at all, and quotes between letters, as one call's five words.
hd_cmd="printf '[%s]' $(sh_quote "$HOSTILE_NAME" "'" "''" "" "a'b'c")"
assert_eq "hostile-door:sh-quote-reads-back-whole" "[$HOSTILE_NAME]['][''][][a'b'c]" \
          "$(/bin/sh -c "$hd_cmd" 2>&1)"
hd_out="$(LAUNCHER_DIR="$HD" launcher_tty '\n' --stop "$HOSTILE_NAME" | strip_ansi)"
assert_says "hostile-door:launcher-tty-hands-over-two-arguments" "STUB-RAN argc=2"           "$hd_out"
assert_says "hostile-door:launcher-tty-keeps-each-argument-whole" "STUB-ARG=[$HOSTILE_NAME]" "$hd_out"
hd_out="$(REPO="$HD"; launcher_tty_repo '\n' --stop "$HOSTILE_NAME" | strip_ansi)"
assert_says "hostile-door:launcher-tty-repo-hands-over-two-arguments" "STUB-RAN argc=2"           "$hd_out"
assert_says "hostile-door:launcher-tty-repo-keeps-each-argument-whole" "STUB-ARG=[$HOSTILE_NAME]" "$hd_out"
LAUNCHER_DIR="$HD" launcher_pty_silent_start --stop "$HOSTILE_NAME"
if launcher_pty_silent_wait 20 "STUB-ARG=[$HOSTILE_NAME]"; then
    pass "hostile-door:launcher-pty-silent-keeps-each-argument-whole"
else
    fail "hostile-door:launcher-pty-silent-keeps-each-argument-whole" "$(strip_ansi < "$PTY_OUT")"
fi
launcher_pty_silent_stop
pty_start '\n' "$HD/cs193v" --stop "$HOSTILE_NAME" > "$HD/pty.out" 2>&1
wait_until 20 grep -qF "STUB-ARG=[$HOSTILE_NAME]" "$HD/pty.out" || true
wait "$PTY_OWNER" 2>/dev/null
assert_says "hostile-door:pty-start-keeps-each-argument-whole" "STUB-ARG=[$HOSTILE_NAME]" \
            "$(strip_ansi < "$HD/pty.out")"
hd_out="$(installer_tty '\n' "$HD/probe.sh" "HD_EXTRA=$HOSTILE_NAME" | strip_ansi)"
assert_says "hostile-door:installer-tty-runs-a-script-and-keeps-a-value-whole" \
            "PROBE-RAN extra=[$HOSTILE_NAME]" "$hd_out"
hd_out="$(installer_pipe '\n' "$HD/probe.sh" "HD_EXTRA=$HOSTILE_NAME" | strip_ansi)"
assert_says "hostile-door:installer-pipe-runs-a-script-and-keeps-a-value-whole" \
            "PROBE-RAN extra=[$HOSTILE_NAME]" "$hd_out"
hd_out="$(installer_pipe_cut 4096 "$HD/probe.sh" "HD_EXTRA=$HOSTILE_NAME" | strip_ansi)"
assert_says "hostile-door:installer-pipe-cut-runs-a-script-and-keeps-a-value-whole" \
            "PROBE-RAN extra=[$HOSTILE_NAME]" "$hd_out"
shim_cleanup
# shim_new redirected TMPDIR into the shim shim_cleanup has just deleted, for the reason the
# cleanup section above gives where it does the same thing.
export TMPDIR="$WORK"

# THE FIFTH DOOR, setup-git's, which built its string from SG_ENV: one space-joined run of
# VAR=VALUE whose first entry was a path into the checkout. In a subshell with pass and fail
# printing rather than recording, the sgp idiom below, because sg_run emits its own verdict. No
# fakes and no flow, so this is a zero-step run through the real ptydrive and its `sh -c`.
hd_sg() {                             # hd_sg -> the transcripts and verdicts of two runs
    ( set -u
      # shellcheck source=lib/setup-git-shim.sh
      . "$TESTS_DIR/lib/setup-git-shim.sh"
      # Read by sg_flow in the sourced lib, which shellcheck cannot follow from here.
      # shellcheck disable=SC2034
      SGM="$PRIVATE/files/setup-git-messages.txt"
      pass() { printf 'PASS %s\n' "$1"; }
      fail() { printf 'FAIL %s: %s\n' "$1" "${2:-}"; }
      # The flow file read from under the hostile name gives the steps the checkout's copy does.
      hd_real="$(sg_flow happy)"
      cp "$SG_FLOWS" "$HD/flows.txt"
      SG_FLOWS="$HD/flows.txt"
      if [ -n "$hd_real" ] && [ "$(sg_flow happy)" = "$hd_real" ]; then printf 'FLOW-%s\n' SAME
      else printf 'FLOW-%s\n' DIFFERS; fi
      sg_new real
      printf '%s\n' "printf 'SG-RAN ui=[%s] extra=[%s]\\n' \"\${CS193V_UI-unset}\" \"\${HD_EXTRA-unset}\"" \
          > "$HD/setup-git"
      # Both read by sg_cmd in the sourced lib, which shellcheck cannot follow from here.
      # shellcheck disable=SC2034
      { SG_SETUP_GIT="$HD/setup-git"; SG_ENV=("CS193V_UI=$HD/ui file.sh"); }
      sg_run hostile "HD_EXTRA=$HOSTILE_NAME"
      printf '%s\n' "$SG_OUT"
      # shellcheck disable=SC2034   # read by sg_run, in the sourced lib
      SG_RUN="$(sg_cmd); printf 'AFTER-%s\n' RAN"
      sg_run hostile-run
      printf '%s\n' "$SG_OUT" )
}
# NEEDLES THE COMMAND'S OWN TEXT CANNOT SUPPLY. /bin/sh echoes a string it cannot parse into its
# error, so a literal `AFTER-RAN` in the command would be found in the complaint about it.
hd_out="$(hd_sg 2>&1 | strip_ansi)"
assert_says "hostile-door:sg-flow-reads-a-flow-file-at-a-hostile-path" "FLOW-SAME" "$hd_out"
assert_says "hostile-door:sg-run-keeps-every-value-whole" \
            "SG-RAN ui=[$HD/ui file.sh] extra=[$HOSTILE_NAME]" "$hd_out"
assert_says "hostile-door:sg-cmd-keeps-the-environment-whole" \
            "SG-RAN ui=[$HD/ui file.sh] extra=[unset]" "$hd_out"
assert_says "hostile-door:sg-cmd-composes-into-a-longer-command" "AFTER-RAN" "$hd_out"

# ─── lib/portable.sh: the wrappers, and the properties they exist for ─────────
# Each of these guards a MEASURED macOS failure, not a hypothetical one. The tools divide three
# ways and only the middle group is a mere flag: `timeout` and `ss` are ABSENT on a Mac, `script`
# and `stat` have DIFFERENT SIGNATURES, and `tr` is the same signature with a locale-dependent
# behaviour. So the wrappers are not one pattern applied five times.

# do_tr -- 88 of the 91 locale errors in an un-normalised macOS run were this. BSD tr aborts with
# "Illegal byte sequence" on a non-UTF-8 byte under a UTF-8 locale and TRUNCATES its output, so an
# assertion downstream compares against a short string and fails for a confusing reason.
# LC_ALL=C is the entire cure -- measured byte-identical to gtr on every form this tree uses -- and
# it must be per-invocation, because forcing it run-wide breaks 9 multibyte comparisons against
# messages.txt.
assert_eq "portable:do_tr-survives-an-invalid-utf8-byte" "X-Y" \
          "$(printf 'X\xe9Y' | do_tr '\350\351' '--')"
assert_eq "portable:do_tr-does-the-ordinary-thing-too" "a b" "$(printf 'a\tb' | do_tr '\t' ' ')"

# do_stat -- BSD stat has no -c at all; it spells the same question `-f %Lp`. Callers keep writing
# GNU -c and the wrapper resolves a binary that accepts it.
chmod 640 "$WORK/reader.sh"
assert_eq "portable:do_stat-reads-a-mode-with-gnu--c" "640" "$(do_stat -c %a "$WORK/reader.sh")"

# do_listeners -- THE SELF-CHECK THAT MAKES F15 IMPOSSIBLE TO REPEAT. macOS has no `ss`, and the
# twelve call sites all swallowed its absence with `2>/dev/null` and `|| true`, so a missing tool
# yielded EMPTY and every consumer reported a confident zero: fwd_owned_ports found nothing,
# no_forwards() was unconditionally true, and every "the forwards were released" assertion passed
# having measured nothing. netstat cannot fix it either -- macOS netstat has no pid option under
# any flag. So this asserts the one property every consumer needs: A PID, for a port we hold.
python3 -c '
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0)); s.listen(1)
open(sys.argv[1], "w").write(str(s.getsockname()[1]))
time.sleep(60)
' "$WORK/port" &
PL_PID=$!
wait_until 10 sh -c "[ -s '$WORK/port' ]" || true
PL_PORT="$(cat "$WORK/port" 2>/dev/null)"
PL_LINE="$(do_listeners 2>/dev/null | grep ":${PL_PORT}	" | head -1)"
assert_says "portable:do_listeners-reports-the-address" "127.0.0.1:$PL_PORT" "$PL_LINE"
assert_says "portable:do_listeners-reports-a-pid"       "pid=$PL_PID"        "$PL_LINE"
kill "$PL_PID" 2>/dev/null || true
wait "$PL_PID" 2>/dev/null || true

# ─── the ownership instrument, which must outlive the teardown it measures (#159) ──────────────
# THE SAME FAILURE AS F15 ABOVE, ONE LAYER UP, and the third time this count has answered without
# measuring. `count_forwards` asks WHOSE a listener is by reading the pid out of $FWD_PIDFILE --
# which is the launcher's own $TUNNEL_PID, and `tunnel_down`'s final statement is
# `rm -f "$TUNNEL_CTL" "$TUNNEL_PID"` (cs193v:2113). So every "the forwards were released"
# assertion runs AFTER the file its verdict depends on has been deleted, `tunnel_owner_pid` prints
# nothing, `fwd_owned_ports` returns before it ever calls do_listeners, and `no_forwards()` is
# unconditionally TRUE -- whatever master is still bound. Six assertions poll that predicate.
#
# NO PODMAN, NO LAUNCHER, NO TUNNEL. The stand-in below is a process that holds a 127.0.0.1
# listener AND carries our control socket on its command line, which is the whole of the identity
# test (cs193v:2079, copied at assert.sh:643) -- so this reproduces #159 in the cheap lane, in
# milliseconds, on a machine with no container. That matters twice: the container tier cannot
# produce this state without a fixture anyway (a healthy master answers `ssh -O exit` and the ports
# genuinely come back), and §A.15's sabotage audit only ever runs static|unit|shim, which is why a
# documented audit for exactly this class did not see it.
#
# AND THE SECOND HALF IS WHAT STOPS THE FIX FROM PASSING BY HAVING QUIETLY STOPPED COUNTING, the
# discipline live:a-neighbours-throwaway-is-not-counted established: it is not enough that a leaked
# master is seen, the count must still go back to zero when the master really dies, and must still
# refuse a colleague's (#46).
FWD_READY=1
FWD_CTL="$WORK/cs193v-selftest.ctl"
FWD_PIDFILE="$WORK/cs193v-selftest.pid"

# The stand-in, as a program in a variable and STARTED INLINE -- deliberately not wrapped in a
# `standin() { ...& printf %s "$!"; }` helper called as `P="$(standin)"`, which is how this was
# first written and does not work: a background job started inside a command substitution does not
# survive the subshell. Measured -- `f() { sleep 20 & printf "%s" "$!"; }; P="$(f)"` leaves nothing
# alive, while the same two lines outside a `$( )` do. It is the trap #76 hit with repo_copy's
# memoisation and the one assert.sh:57-59 declares an invariant against, arriving here as a dead
# fixture that reported a confident zero -- the very shape being tested for. Both launches below
# are therefore statements, and $! is read in this shell, which also makes `wait` below work.
MSTANDIN_PY='
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0)); s.listen(1)
open(sys.argv[2], "w").write(str(s.getsockname()[1]))
time.sleep(60)
'
# The ctl path is an ARGUMENT, so it lands in argv where `ps` shows it; python never opens it and
# no socket file is created.
python3 -c "$MSTANDIN_PY" "$FWD_CTL" "$WORK/mport" &
FM_PID=$!
wait_until 10 sh -c "[ -s '$WORK/mport' ]" || true
printf '%s\n' "$FM_PID" > "$FWD_PIDFILE"
record "harness:the-stand-in-master" "pid=$FM_PID port=$(cat "$WORK/mport" 2>/dev/null)"

# A. the state during a session: the pidfile names our master and it holds one loopback port.
assert_eq "harness:count_forwards-sees-our-master" "1" "$(count_forwards)"

# B. THE #159 CASE. Nothing about the master changed -- only the file the lookup reads through.
rm -f "$FWD_PIDFILE"
assert_eq "harness:count_forwards-still-sees-it-with-no-pidfile" "1" "$(count_forwards)"
# ...and the predicate those six assertions actually poll must say so.
assert_fail "harness:no_forwards-is-false-while-a-master-still-holds-one" no_forwards

# C. AND BACK TO ZERO WHEN THE MASTER REALLY DIES, which is the half a fix could cheat. `wait`
# rather than a kill -0 poll: the stand-in is this shell's child, so it is a zombie until reaped
# and kill -0 succeeds on a zombie (the trap 12-run-timeout.sh:135 records).
kill "$FM_PID" 2>/dev/null || true
wait "$FM_PID" 2>/dev/null || true
assert_eq "harness:count_forwards-goes-to-zero-when-the-master-dies" "0" "$(count_forwards)"

# D. A COLLEAGUE'S TUNNEL IS NOT OURS (#46). TUNNEL_ID hashes the course directory and the
# instance, so another checkout's master carries a different control socket. Without this the
# scan is "count every ssh on the machine", which is how `forwards-while-a-session-is-open` once
# recorded 46 of 46 for a run holding none.
python3 -c "$MSTANDIN_PY" "$WORK/cs193v-somebody-elses.ctl" "$WORK/coport" &
CO_PID=$!
wait_until 10 sh -c "[ -s '$WORK/coport' ]" || true
assert_eq "harness:count_forwards-ignores-another-checkouts-tunnel" "0" "$(count_forwards)"
kill "$CO_PID" 2>/dev/null || true
wait "$CO_PID" 2>/dev/null || true

# E. AN UNIDENTIFIABLE TUNNEL IS FATAL, NEVER EMPTY, and this one is a precondition of the scan
# rather than a nicety: an empty needle matches every process, and taken as the launcher's own
# `awk 'NR == 1'` would resolve to pid 1 -- which holds no loopback listener, so the count would
# read 0 and the assertion would pass. That is #159 reintroduced by its own fix, silently. Same
# discipline as do_listeners' missing backend: refuse rather than answer -- since #442 through
# fwd_refuse, which records the FAIL and stops the suite, where this used to be _pt_fatal's exit 96.
#
# IN A CHILD PROCESS, not a `( )`, because since #442 the refusal stops the SUITE from inside any
# subshell -- and in a `( )` here, the suite it stops is this one. fwdinit:lost-ctl-* below has
# the shapes that refusal is for.
ctl_unidentified() {
    CS193V_RESULTS="$WORK/ctl-unidentified.tsv" CS193V_SUITE=child NO_COLOR=1 \
        bash -c '. "$1"; FWD_READY=1; FWD_CTL=""; fwd_master_pids' _ "$TESTS_DIR/lib/assert.sh" \
        >/dev/null 2>&1
}
rm -f "$WORK/ctl-unidentified.tsv"
assert_fail "harness:an-unidentifiable-tunnel-is-fatal-rather-than-empty" ctl_unidentified
# ...and it is THAT refusal, not any death of the child: a source that failed, or an exit 96 from
# somewhere else, would satisfy the line above as well.
assert_eq "harness:and-the-refusal-is-the-one-recorded" "FAIL require:dev-tunnel" \
          "$(do_awk -F'\t' '{ print $1, $3 }' "$WORK/ctl-unidentified.tsv" 2>/dev/null)"
# PUT THE SEAM BACK, so nothing later in this file inherits a fixture path -- and FWD_READY with
# it, or a later fwd_init would short-circuit onto an empty FWD_CTL and fwd_require_ctl would
# (correctly) kill the suite.
# shellcheck disable=SC2034   # read by fwd_init in lib/assert.sh, which shellcheck cannot see
FWD_READY='' FWD_CTL='' FWD_PIDFILE=''

# ─── the tunnel's identity is read ONCE, and a seam that answers nothing STOPS the suite (#165) ─
# THE VACUOUS ZERO ABOVE, ONE LAYER FURTHER OUT. fwd_init set FWD_READY before it ran
# `cs193v --dev-tunnel` and threw the launcher's rc away, so one failed read cached empty paths
# for the whole suite process. Measured with a stand-in that exits 1: count_forwards 0 and
# no_forwards TRUE -- fwd_require_ctl's exit 96, as it was then, ended only fwd_owned_ports' `$( )`
# (#424, #442 below) -- while require_tunnel blamed "no working tunnel" for what was really "we could
# not ask".
#
# AND THE CACHE ONLY CACHED WHEN THE FIRST REACH WAS A STATEMENT. Every value helper is called
# inside a `$( )`, and a flag set in there is lost with the subshell: five reads forked the
# launcher five times, which a `wait_until 30 no_forwards` would make twenty a second. An `exit`
# from in there ends only the subshell, too (#164). So fwd_init refuses a first reach from a
# subshell before asking anything, and stops the suite by signalling it.
#
# STAND-IN LAUNCHERS, one per shape of answer, swapped in through $REPO, which fwd_init reads
# when it runs. Each logs its own invocation, so "asked once" is a count of lines rather than an
# inference. The GOOD answer is the real launcher's, through a counting wrapper, so a
# verb_dev_tunnel that stopped answering goes red here, in the unit tier.
FWDI="$WORK/fwd-init"
mkdir -p "$FWDI"
fwdi_launcher() {                     # fwdi_launcher NAME RC ANSWER -> $FWDI/NAME/cs193v
    mkdir -p "$FWDI/$1"
    printf '%s' "$3" > "$FWDI/$1/answer"
    printf '#!/bin/sh\necho asked >> "%s/asked"\ncat "%s/answer"\nexit %s\n' \
           "$FWDI/$1" "$FWDI/$1" "$2" > "$FWDI/$1/cs193v"
    chmod 755 "$FWDI/$1/cs193v"
}
# Spelled the way verb_dev_tunnel spells it, `log` included: fwd_init reads five of the six.
FWDI_ROWS="$(printf 'ctl\t%s\npid\t%s\nlog\t%s\nbuildlog\t%s\nsuppid\t%s\nsuplog\t%s' \
             "$FWDI/t.ctl" "$FWDI/t.pid" "$FWDI/t.log" "$FWDI/b.log" "$FWDI/t.sup.pid" \
             "$FWDI/t.sup.log")"
fwdi_launcher fails  1 ''
fwdi_launcher silent 0 ''
fwdi_launcher short  0 "$(printf 'ctl\t%s\npid\t%s' "$FWDI/t.ctl" "$FWDI/t.pid")"
fwdi_launcher lies   1 "$FWDI_ROWS"
mkdir -p "$FWDI/real"
# THE CHECKOUT'S LAUNCHER THROUGH sh_quote (#436): in "%s" a `$` or a backquote in its path ran.
printf '#!/bin/sh\necho asked >> "%s/asked"\nexec %s "$@"\n' \
       "$FWDI/real" "$(sh_quote "$REAL_REPO/cs193v")" > "$FWDI/real/cs193v"
chmod 755 "$FWDI/real/cs193v"

cat > "$FWDI/child.sh" <<'CHILD'
set -u
. "$1"
REPO="$2"
case "$3" in
    # The shape every suite here uses: the first reach is a statement in the suite's own shell.
    statement) fwd_init ;;
    # The first reach is a VALUE, which is how every one of the value helpers is called.
    subst)     trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               n="$(count_forwards)" ;;
    # ...under the trap 80-launcher-live.sh had until #425, which RETURNS from INT and TERM...
    subst-term-trapped)
               trap 'printf "EXIT-TRAP-RAN\n"' EXIT INT TERM
               n="$(count_forwards)" ;;
    # ...and with TERM ignored, the disposition `trap '' TERM` hands down to everything below it.
    subst-term-ignored)
               trap '' TERM
               trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               n="$(count_forwards)" ;;
    # One statement, then every reader: what got cached, and how often the launcher was asked.
    reads)     fwd_init
               o="$(tunnel_owner_pid)"; n="$(count_forwards)"; m="$(fwd_master_pids)"
               no_forwards; dyn_is_forwarded 1; sup_owner_alive
               printf 'ROW ctl\t%s\nROW pid\t%s\nROW buildlog\t%s\nROW suppid\t%s\nROW suplog\t%s\n' \
                      "$FWD_CTL" "$FWD_PIDFILE" "$FWD_BUILDLOG" "$FWD_SUPPID" "$FWD_SUPLOG" ;;
    # The one place a suite can reach the tunnel again after a refusal: its own EXIT trap.
    trapped)   trap 'fwd_init && printf "TRAP-FOUND-A-CACHE ctl=[%s]\n" "$FWD_CTL"
                     printf "TRAP-FINISHED\n"' EXIT
               fwd_init ;;
    # ...and the same trap asking about forwards, which is what release_tunnel's wait does.
    trapped-reads)
               trap 'no_forwards; printf "TRAP-FINISHED\n"' EXIT
               fwd_init ;;
    # A GOOD answer, then the control socket gone: the state a cache filled by hand reaches, and
    # the one #424 measured. Each forward reader gets its own child, because each one is a
    # separate way to be told "nothing is forwarded".
    lost-ctl-no)
               trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               fwd_init; FWD_CTL=''
               no_forwards && printf 'ANSWERED no_forwards TRUE\n' ;;
    lost-ctl-count)
               trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               fwd_init; FWD_CTL=''
               printf 'ANSWERED count_forwards [%s]\n' "$(count_forwards)" ;;
    lost-ctl-dyn)
               trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               fwd_init; FWD_CTL=''
               dyn_is_forwarded 1 || printf 'ANSWERED dyn_is_forwarded FALSE\n' ;;
    # ...and the scan's OTHER fatal, which a statement-level check of $FWD_CTL could not see.
    ps-empty)  trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               fwd_init
               ps() { :; }
               no_forwards && printf 'ANSWERED no_forwards TRUE\n' ;;
    # #442: THE SAME LOST SOCKET, through every OTHER capture of the two helpers that need it, each
    # spelled the way its suite spells it. 60-container.sh's mpid and 70-sighup.sh's FWD_OWNER:
    lost-ctl-owner)
               trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               fwd_init; FWD_CTL=''
               [ -n "$(tunnel_owner_pid)" ] || printf 'ANSWERED tunnel_owner_pid EMPTY\n' ;;
    # ...70-sighup.sh's sl_masters_gone, and its SL_MASTERS, whose pipe drops the status too...
    lost-ctl-gone)
               trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               fwd_init; FWD_CTL=''
               [ -z "$(fwd_master_pids)" ] && printf 'ANSWERED fwd_master_pids EMPTY\n' ;;
    lost-ctl-piped)
               trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               fwd_init; FWD_CTL=''
               printf 'ANSWERED fwd_master_pids [%s]\n' "$(fwd_master_pids | do_tr '\n' ' ')" ;;
    # ...and require_tunnel, which read the empty pid as "no tunnel", started the container and
    # reset the tunnel, and then blamed the tunnel. Both of those are faked, so this child cannot
    # touch a real one.
    lost-ctl-require)
               trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               hold_container() { printf 'ANSWERED by starting the container\n'; }
               do_timeout()     { printf 'ANSWERED by resetting the tunnel\n'; return 1; }
               fwd_init; FWD_CTL=''
               require_tunnel ;;
    # ...and the scan's own fatal through sl_masters_gone's shape.
    ps-empty-gone)
               trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               fwd_init
               ps() { :; }
               [ -z "$(fwd_master_pids)" ] && printf 'ANSWERED fwd_master_pids EMPTY\n' ;;
    # 80-launcher-live.sh's restore(): after a refusal its EXIT trap asks tunnel_pid, unconditionally.
    trapped-owner)
               trap 'o="$(tunnel_owner_pid)"; printf "TRAP-FINISHED owner=[%s]\n" "$o"' EXIT
               fwd_init ;;
    # ...and the scan, which a cleanup asking "are our masters gone" would reach the same way.
    trapped-masters)
               trap 'm="$(fwd_master_pids)"; printf "TRAP-FINISHED masters=[%s]\n" "$m"' EXIT
               fwd_init ;;
    # AND AFTER ONE OF THE NEW REFUSALS, where the cache is READY and fwd_init has nothing to say,
    # so it is the refusal itself that must not happen twice: restore()'s release_tunnel asks for
    # the owner and then waits on no_forwards, and each of those meets the same fault again.
    lost-ctl-trap-asks)
               trap 'o="$(tunnel_owner_pid)"; no_forwards; printf "TRAP-FINISHED\n"' EXIT
               fwd_init; FWD_CTL=''
               no_forwards && printf 'ANSWERED no_forwards TRUE\n' ;;
    ps-empty-trap-asks)
               trap 'no_forwards; printf "TRAP-FINISHED\n"' EXIT
               fwd_init
               ps() { :; }
               no_forwards && printf 'ANSWERED no_forwards TRUE\n' ;;
    # ...but only its OWN refusal counts as "on its way out": some other require: FAIL, recorded
    # in a `( )` that stopped nothing, must not silence the next one.
    prior-require)
               trap 'printf "EXIT-TRAP-RAN\n"' EXIT
               fwd_init
               ( fail "require:something-else" "recorded in a subshell that stops nothing" ) \
                   >/dev/null 2>&1
               FWD_CTL=''
               [ -n "$(tunnel_owner_pid)" ] || printf 'ANSWERED tunnel_owner_pid EMPTY\n' ;;
esac
printf 'REACHED-THE-END\n'
CHILD
fwdi() {                              # fwdi LAUNCHER SHAPE -> the child's output, then [rc=N]
    # THE RESULTS FILE AND THE ASK LOG ARE CREATED EMPTY, NOT REMOVED: a child that records nothing
    # never writes the one, a launcher nobody asked never appends to the other, and fwdi_recorded
    # and fwdi_asked have to tell "nothing" from a file they could not read (#586).
    : > "$FWDI/$1/asked"
    : > "$FWDI/$1-$2.tsv"
    CS193V_RESULTS="$FWDI/$1-$2.tsv" CS193V_SUITE=child NO_COLOR=1 \
        bash "$FWDI/child.sh" "$TESTS_DIR/lib/assert.sh" "$FWDI/$1" "$2" 2>&1
    printf '[rc=%s]' "$?"
}
fwdi_asked()    { run_checker do_awk 'END { printf "%d", NR }' "$FWDI/$1/asked"; }
fwdi_recorded() {
    run_checker do_awk -F'\t' '{ print $1, $3 }' "$FWDI/$1-$2.tsv" | do_tr '\n' '|' | sed 's/|$//'
}

# A. A LAUNCHER THAT FAILS, first reached as a statement.
out="$(fwdi fails statement)"
assert_contains     "fwdinit:a-failing-seam-is-a-require-failure" "FAIL  require:dev-tunnel" "$out"
assert_contains     "fwdinit:it-ends-the-suite"                   "[rc=1]"                   "$out"
assert_not_contains "fwdinit:nothing-downstream-of-it-runs"       "REACHED-THE-END"          "$out"
assert_contains     "fwdinit:it-names-the-command-to-run"         "./cs193v --dev-tunnel"   "$out"
assert_eq "fwdinit:it-records-one-fail-and-no-pass" "FAIL require:dev-tunnel" \
          "$(fwdi_recorded fails statement)"

# B. ONE THAT EXITS 0 HAVING SAID NOTHING, which no rc check can see.
out="$(fwdi silent statement)"
assert_contains     "fwdinit:a-silent-seam-is-a-require-failure"  "FAIL  require:dev-tunnel" "$out"
assert_not_contains "fwdinit:a-silent-seam-stops-the-suite"       "REACHED-THE-END"          "$out"

# C. ONE THAT ANSWERS ONLY PART. ctl and pid are all the issue's sketch checked, and
#    sup_owner_alive and the release gate read the other three.
out="$(fwdi short statement)"
assert_contains     "fwdinit:a-short-answer-is-a-require-failure" "FAIL  require:dev-tunnel" "$out"
assert_contains     "fwdinit:it-names-the-rows-that-are-missing"  "buildlog suppid suplog"   "$out"
assert_not_contains "fwdinit:a-short-answer-stops-the-suite"      "REACHED-THE-END"          "$out"

# D. ONE THAT ANSWERS IN FULL AND THEN EXITS 1, which only the rc can see.
out="$(fwdi lies statement)"
assert_contains     "fwdinit:a-failing-rc-is-a-require-failure"   "FAIL  require:dev-tunnel" "$out"
assert_contains     "fwdinit:it-says-what-the-launcher-exited"    "exited 1"                 "$out"
assert_not_contains "fwdinit:a-failing-rc-stops-the-suite"        "REACHED-THE-END"          "$out"

# E. FIRST REACHED INSIDE A `$( )`, which #164 found an `exit` cannot escape. The rc is SIGUSR2's,
#    whose number differs between macOS and Linux, and EXIT-TRAP-RAN is the suite's cleanup still
#    running on the way out.
FWDI_SIGRC=$((128 + $(kill -l USR2)))
out="$(fwdi fails subst)"
assert_contains     "fwdinit:a-first-reach-in-a-subshell-is-a-require-failure" \
                    "FAIL  require:dev-tunnel" "$out"
assert_contains     "fwdinit:it-stops-the-suite-from-in-there"    "[rc=$FWDI_SIGRC]"         "$out"
assert_not_contains "fwdinit:nothing-after-that-subshell-runs"    "REACHED-THE-END"          "$out"
assert_contains     "fwdinit:the-suite-still-cleans-up"           "EXIT-TRAP-RAN"            "$out"
assert_contains     "fwdinit:it-says-to-call-it-as-a-statement"   "as a statement"           "$out"
assert_eq "fwdinit:the-subshell-records-one-fail-and-no-pass" "FAIL require:dev-tunnel" \
          "$(fwdi_recorded fails subst)"
assert_eq "fwdinit:it-asks-nothing-from-a-subshell" "0" "$(fwdi_asked fails)"
# ...AND WITH A LAUNCHER THAT WORKS, because its answer would be thrown away with the subshell.
out="$(fwdi real subst)"
assert_contains     "fwdinit:a-working-seam-first-reached-in-a-subshell-is-refused-too" \
                    "FAIL  require:dev-tunnel" "$out"
assert_not_contains "fwdinit:and-that-stops-the-suite-too"        "REACHED-THE-END"          "$out"
assert_eq "fwdinit:a-working-seam-is-not-asked-from-a-subshell" "0" "$(fwdi_asked real)"
# ...AND WHERE SIGTERM WOULD NOT HAVE STOPPED IT, which is why the signal is USR2. Measured: a
#    TERM trap that returns, and a TERM ignored by whatever started the suite, each let it carry on
#    past the subshell with the empty value the refusal was meant to keep out.
out="$(fwdi fails subst-term-trapped)"
assert_not_contains "fwdinit:a-term-trap-that-returns-does-not-save-the-suite" \
                    "REACHED-THE-END" "$out"
assert_contains     "fwdinit:and-that-suite-still-cleans-up"      "EXIT-TRAP-RAN"            "$out"
out="$(fwdi fails subst-term-ignored)"
assert_not_contains "fwdinit:an-ignored-term-does-not-save-the-suite" "REACHED-THE-END"      "$out"

# F. A GOOD ANSWER IS READ ONCE AND KEPT, checked against what the launcher itself prints. Only the
#    five rows fwd_init reads, sorted, so a row the launcher adds or reorders breaks nothing here;
#    the shape match is what stops two empty answers from agreeing.
fwdi_rows() { do_awk -F'\t' '$1 ~ /^(ctl|pid|buildlog|suppid|suplog)$/' | LC_ALL=C sort; }
want="$("$REAL_REPO/cs193v" --dev-tunnel 2>/dev/null | fwdi_rows)"
out="$(fwdi real reads)"
got="$(printf '%s\n' "$out" | sed -n 's/^ROW //p' | fwdi_rows)"
assert_match "fwdinit:the-real-seam-names-a-control-socket" 'cs193v-[0-9a-f]+\.ctl$' \
             "$(printf '%s\n' "$got" | do_awk -F'\t' '$1 == "ctl" { print $2 }')"
assert_eq       "fwdinit:a-good-answer-populates-every-path"      "$want"                    "$got"
assert_contains "fwdinit:a-good-answer-lets-the-suite-run"        "REACHED-THE-END"          "$out"
assert_contains "fwdinit:a-good-answer-exits-0"                   "[rc=0]"                   "$out"
assert_eq       "fwdinit:a-good-answer-records-nothing"           ""  "$(fwdi_recorded real reads)"
assert_eq       "fwdinit:the-launcher-is-asked-once-not-per-read" "1" "$(fwdi_asked real)"

# G. A REFUSAL CACHES NOTHING, AND IS NOT REPEATED. The refusal exits, so the only place left to
#    meet a poisoned cache is the suite's own EXIT trap -- three of them reach the tunnel through
#    clean_vt_processes. It must find no cache; and it must not ask again, record a second FAIL, or
#    exit before the rest of its cleanup has run.
out="$(fwdi fails trapped)"
assert_not_contains "fwdinit:a-refusal-caches-nothing"            "TRAP-FOUND-A-CACHE"       "$out"
assert_contains     "fwdinit:the-trap-runs-to-its-end"            "TRAP-FINISHED"            "$out"
assert_eq "fwdinit:a-refusal-is-not-asked-again" "1" "$(fwdi_asked fails)"
assert_eq "fwdinit:or-recorded-twice" "FAIL require:dev-tunnel" "$(fwdi_recorded fails trapped)"

# H. A FORWARD READER THAT CANNOT SAY WHOSE A LISTENER IS STOPS THE SUITE, rather than counting
#    none (#424). fwd_owned_ports took `pids="$(fwd_master_pids)"`, and both of fwd_master_pids'
#    fatals -- no control socket, and a ps that listed nothing -- exit 96 inside that `$( )`,
#    so pids came back empty and read as "no master of ours": count_forwards 0, no_forwards
#    TRUE, dyn_is_forwarded FALSE. Measured against the real launcher before the fix: all three
#    answered, rc 0, nothing recorded. The rc is SIGUSR2's because every reader is itself
#    inside a `$( )` or a pipeline, which no `exit` escapes -- the same reason as E.
#
#    AND THROUGH EVERY OTHER CAPTURE (#442). #424 carried the status out of fwd_owned_ports'
#    capture alone, and the same exit was swallowed at each of the others: measured before this
#    fix, tunnel_owner_pid answered empty, sl_masters_gone TRUE and SL_MASTERS empty, each with
#    rc 0 and nothing recorded, and require_tunnel started the container and reset the tunnel
#    before blaming the tunnel. So the refusal itself now stops the suite, and says what it is:
#    _pt_fatal's "the preflight should have caught this" sent the reader to the wrong place.
for shape in lost-ctl-no lost-ctl-count lost-ctl-dyn ps-empty \
             lost-ctl-owner lost-ctl-gone lost-ctl-piped lost-ctl-require ps-empty-gone; do
    case "$shape" in
        ps-*) why="ps -A listed no processes" name="require:ps" ;;
        *)    why="no process can be identified as this instance's ssh master" \
              name="require:dev-tunnel" ;;
    esac
    out="$(fwdi real "$shape")"
    assert_not_contains "fwdinit:$shape:the-reader-gives-no-answer"  "ANSWERED"         "$out"
    assert_contains     "fwdinit:$shape:it-stops-the-suite"          "[rc=$FWDI_SIGRC]" "$out"
    assert_not_contains "fwdinit:$shape:nothing-downstream-runs"     "REACHED-THE-END"  "$out"
    assert_contains     "fwdinit:$shape:it-says-why"                 "$why"             "$out"
    assert_not_contains "fwdinit:$shape:it-does-not-blame-the-preflight" \
                        "preflight in run-tests.sh should have caught" "$out"
    assert_contains     "fwdinit:$shape:the-suite-still-cleans-up"   "EXIT-TRAP-RAN"    "$out"
    assert_eq "fwdinit:$shape:it-records-one-fail-and-no-pass" "FAIL $name" \
              "$(fwdi_recorded real "$shape")"
    [ "$shape" = lost-ctl-owner ] && owner_out="$out"
done
# The lost socket names the command that tells you why, which is the seam rather than the machine.
assert_contains "fwdinit:lost-ctl-owner:it-names-the-seam" "./cs193v --dev-tunnel" "$owner_out"

# I. ...EXCEPT AFTER A REFUSAL, where the suite is already in its EXIT trap with the FAIL recorded.
#    A reader there must neither add a second FAIL for the one fault nor signal the suite out of
#    the rest of its cleanup -- G's rule, which H's signal would otherwise break. GREEN BEFORE
#    #424's FIX TOO, because nothing signalled then: this guards the fix rather than the bug.
#    Dropping `|| return 1` after fwd_owned_ports' fwd_init turns both red.
out="$(fwdi fails trapped-reads)"
assert_contains "fwdinit:a-reader-in-the-trap-after-a-refusal-lets-it-finish" "TRAP-FINISHED" "$out"
assert_eq "fwdinit:and-records-nothing-more" "FAIL require:dev-tunnel" \
          "$(fwdi_recorded fails trapped-reads)"
# ...and the same for the pid restore() asks for. Green before #442 as well, but only by the exit
# being swallowed, so the trap printed _pt_fatal's line about a preflight on its way through.
for shape in trapped-owner trapped-masters; do
    out="$(fwdi fails "$shape")"
    assert_contains "fwdinit:$shape:asked-in-the-trap-after-a-refusal-it-lets-it-finish" \
                    "TRAP-FINISHED" "$out"
    assert_not_contains "fwdinit:$shape:and-blames-nothing-on-the-way" "FATAL" "$out"
    assert_eq "fwdinit:$shape:and-records-nothing-more" "FAIL require:dev-tunnel" \
              "$(fwdi_recorded fails "$shape")"
done
# ...and after a refusal of fwd_refuse's own, which nothing in the suite's shell can have
# remembered: it happened in a subshell. So the refusal reads the suite's results for a require:
# FAIL of its own before making another (#442).
for shape in lost-ctl-trap-asks ps-empty-trap-asks; do
    case "$shape" in ps-*) name="require:ps" ;; *) name="require:dev-tunnel" ;; esac
    out="$(fwdi real "$shape")"
    assert_contains "fwdinit:$shape:the-trap-that-asks-again-finishes" "TRAP-FINISHED" "$out"
    assert_contains "fwdinit:$shape:and-the-suite-still-stops" "[rc=$FWDI_SIGRC]" "$out"
    assert_eq "fwdinit:$shape:with-one-fail-for-the-one-fault" "FAIL $name" \
              "$(fwdi_recorded real "$shape")"
done
out="$(fwdi real prior-require)"
assert_not_contains "fwdinit:prior-require:another-require-fail-does-not-silence-the-refusal" \
                    "ANSWERED" "$out"
assert_contains "fwdinit:prior-require:the-suite-still-stops" "[rc=$FWDI_SIGRC]" "$out"
assert_eq "fwdinit:prior-require:and-records-both" \
          "FAIL require:something-else|FAIL require:dev-tunnel" "$(fwdi_recorded real prior-require)"

# ─── a wait's ceiling is SECONDS, not a count of polls (#401) ──────────────────
# wait_until SECS used to mean SECS x 20 polls, each the condition and then a 0.05 s sleep, so a
# condition that costs a `podman exec` stretched the ceiling by its own cost: a "15 s" wait gave
# up after 53.5 s, and an outer timeout sized from the stated ceilings could fire first. The tmux
# harness's five waits did the same through _hx_polls. Measured before the fix, a 1 s ceiling on a
# condition that takes 0.2 s and never holds: wait_until 5.3 s, the harness's five 5.6 to 5.9 s.
#
# BOTH ENDS OF THE BOUND, because a deadline on $SECONDS can be wrong in either direction: whole
# seconds tick early, so a loop that stopped AT its deadline could give up a moment after it
# began. More than the ceiling and within about a second of it is the contract; 3 s rather than 2
# leaves room for the one condition still running when the deadline passes, on a loaded machine,
# and the bug this is here for costs 5.
#
# EVERY TIMED WAIT STARTS 0.85 s INTO A SECOND, which is what makes the lower bounds deterministic
# rather than a matter of luck: how early a loop that stopped AT its deadline gives up depends on
# where in the current second it began. Started 0.85 s in, it gives up about 0.25 s later, and a
# correct one after more than a second. The tick is polled for and the 0.85 is an offset from it --
# a phase of the clock, not a wait for anything to happen. Whatever the phase, the correct loops
# pass; only how surely a broken one is caught depends on it.
#
# THE HARNESS'S FIVE RUN ON THE HOST, alongside wait_until so the ceilings are paid once.
# tmux-harness/lib.sh runs inside the container, but its waits are plain shell and the file
# sources under this bash 3.2 once HX_TMUX names something executable, so they are timed here
# against a stand-in tmux whose every capture takes 0.2 s and shows the same line. The directory
# is otherwise exempt from the bash 3.2 rule, so a construct that stops it parsing here gets a
# check of its own rather than nine failures that blame the waits.
mkdir -p "$WORK/hx"
printf '#!/bin/sh\nsleep 0.2\necho STILL HERE\n' > "$WORK/hx/tmux"
chmod 755 "$WORK/hx/tmux"
cat > "$WORK/hx/child.sh" <<'CHILD'
set -u
HX_TMUX="$1"
. "$2" && command -v _hx_deadline >/dev/null 2>&1 || { printf 'LIB-DID-NOT-SOURCE\n'; exit 1; }
printf 'LIB-SOURCED\n'
took() {                              # took NAME CMD... -> "NAME rc=N took=SECS"
    local n="$1" t rc; shift
    t="$( { TIMEFORMAT=%R; time "$@" >/dev/null 2>&1; } 2>&1 )"; rc=$?
    printf '%s rc=%s took=%s\n' "$n" "$rc" "$t"
}
phase() { local s0="$SECONDS"; while [ "$SECONDS" = "$s0" ]; do sleep 0.01; done; sleep 0.85; }
phase
took hx_wait     hx_wait s NEVER 1 &
took hx_gone     hx_gone s STILL 1 &
took hx_until    hx_until 'hx_cap s' NEVER 1 &
took hx_until_ne hx_until_ne 'hx_cap s' 'STILL HERE' 1 &
took hx_until_ok hx_until_ok 'hx_cap s | grep NEVER >/dev/null' 1 &
took hx_until-fractional-never hx_until 'hx_cap s' NEVER 0.5 &
wait
took hx_until-holds hx_until 'echo ok' ok 10
took hx_until-fractional hx_until 'echo ok' ok 0.5
CHILD
bash "$WORK/hx/child.sh" "$WORK/hx/tmux" "$TESTS_DIR/tmux-harness/lib.sh" > "$WORK/hx/out" 2>&1 &
wt_child=$!
wt_phase() { local s0="$SECONDS"; while [ "$SECONDS" = "$s0" ]; do sleep 0.01; done; sleep 0.85; }
wt_slow_false() { sleep 0.2; return 1; }
wt_phase
wt_t="$(elapsed wait_until 1 wt_slow_false)"; wt_rc=$?
wait "$wt_child"
record    "waits:wait_until-1-on-a-slow-false-took" "$wt_t"
assert_eq "waits:a-wait_until-that-never-holds-returns-1" "1" "$wt_rc"
assert_ok "waits:a-slow-condition-does-not-stretch-wait_until" faster_than 3 "$wt_t"
if faster_than 1 "$wt_t"; then fail "waits:wait_until-waits-at-least-its-ceiling" "gave up after $wt_t s"
else pass "waits:wait_until-waits-at-least-its-ceiling"; fi
# AND A PASSING WAIT STILL RETURNS THE MOMENT ITS CONDITION HOLDS, at the 20 Hz it always polled
# at: the third poll is two sleeps in, a tenth of a second against a ten-second ceiling.
wt_third() { WT_N=$((WT_N + 1)); [ "$WT_N" -ge 3 ]; }
WT_N=0
wt_t="$(elapsed wait_until 10 wt_third)"; wt_rc=$?
assert_eq "waits:a-wait_until-that-holds-returns-0" "0" "$wt_rc"
assert_ok "waits:and-returns-as-soon-as-it-holds" faster_than 1 "$wt_t"

wt_hx="$(cat "$WORK/hx/out")"
record "waits:the-harness-waits-took" "$(printf '%s' "$wt_hx" | do_tr '\n' ' ')"
assert_contains "waits:tmux-harness-lib-still-sources-under-this-bash" "LIB-SOURCED" "$wt_hx"
for wt_w in hx_wait hx_gone hx_until hx_until_ne hx_until_ok; do
    wt_line="$(printf '%s\n' "$wt_hx" | grep "^$wt_w rc=")"
    assert_contains "waits:$wt_w-that-never-holds-returns-1" "rc=1" "$wt_line"
    wt_t="${wt_line##*took=}"
    if [ -n "$wt_t" ] && faster_than 3 "$wt_t" && ! faster_than 1 "$wt_t"; then
        pass "waits:$wt_w-is-bounded-in-seconds"
    else fail "waits:$wt_w-is-bounded-in-seconds" "a 1 s ceiling on a 0.2 s probe: ${wt_line:-no line}"; fi
done
wt_line="$(printf '%s\n' "$wt_hx" | grep '^hx_until-holds rc=')"
assert_contains "waits:an-hx_until-that-holds-returns-0" "rc=0" "$wt_line"
wt_t="${wt_line##*took=}"
if [ -n "$wt_t" ] && faster_than 1 "$wt_t"; then pass "waits:and-an-hx-wait-returns-as-soon-as-it-holds"
else fail "waits:and-an-hx-wait-returns-as-soon-as-it-holds" "${wt_line:-no line}"; fi
# A FRACTIONAL CEILING STILL POLLS, AND IS ROUNDED UP. The old poll count took one through awk;
# $(( )) does not, and a deadline built from `SECONDS + 0.5` is an arithmetic error that leaves the
# wait polling nothing. Rounded DOWN, 0.5 would mean "until the clock next ticks", which from 0.85
# s into a second is about 0.25 s -- less than the ceiling it was given.
assert_contains "waits:a-fractional-ceiling-still-polls" "rc=0" \
                "$(printf '%s\n' "$wt_hx" | grep '^hx_until-fractional rc=')"
wt_line="$(printf '%s\n' "$wt_hx" | grep '^hx_until-fractional-never rc=')"
wt_t="${wt_line##*took=}"
if [ -n "$wt_t" ] && faster_than 3 "$wt_t" && ! faster_than 0.5 "$wt_t"; then
    pass "waits:a-fractional-ceiling-is-rounded-up"
else fail "waits:a-fractional-ceiling-is-rounded-up" "a 0.5 s ceiling on a 0.2 s probe: ${wt_line:-no line}"; fi
# pty_inner_pid's PTY_INNER_WAIT was the same poll count (#484). A pidfile holding no pid makes
# every poll read it and reject it through do_tr, slowed to 0.2 s here.
printf 'garbage\n' > "$WORK/garbage-pid"
pr_slow() ( do_tr() { sleep 0.2; LC_ALL=C tr "$@"; }; PTY_PIDFILE="$WORK/garbage-pid" PTY_INNER_WAIT=1 pty_inner_pid )
wt_phase
wt_t="$(elapsed pr_slow)"; wt_rc=$?
record    "waits:pty_inner_pid-1-on-a-slow-garbage-pidfile-took" "$wt_t"
assert_eq "waits:a-pty_inner_pid-that-never-reads-a-pid-returns-1" "1" "$wt_rc"
if faster_than 3 "$wt_t" && ! faster_than 1 "$wt_t"; then pass "waits:a-slow-poll-does-not-stretch-pty_inner_pid"
else fail "waits:a-slow-poll-does-not-stretch-pty_inner_pid" "a 1 s ceiling on a 0.2 s poll took $wt_t s"; fi

# do_timeout -- macOS ships NO timeout(1) at all, so this is absence, not divergence. rc 124 is
# the ceiling's number and sandbox.sh:846 branches on it to clean up an abandoned container.
# NOT via `sh -c`: a child shell does not inherit a function, so that would assert 127 and pass
# for the wrong reason -- the same trap that made `do_timeout 120 do_script` unrunnable.
assert_exit "portable:do_timeout-returns-124-on-a-timeout" 124 do_timeout 1 sleep 5
assert_eq "portable:do_timeout-passes-stdout-through" "THROUGH" "$(do_timeout 10 echo THROUGH)"

# do_script SECS CMD -- the timeout goes INSIDE, so each caller keeps its own value. An earlier
# draft wrote `do_timeout 120 do_script "$cmd"`, which cannot run: timeout execvp()s and cannot
# see a shell function (rc 127), and the literal 120 discarded ${SG_TIMEOUT:-120} and the 600 at
# 90-setup-git-github.sh:178 -- a silent 5x truncation.
assert_says "portable:do_script-drives-a-pty-with-its-own-timeout" "A=[one] B=[two]" \
            "$(printf 'one\ntwo\n' | do_script 20 "sh $(sh_quote "$WORK/reader.sh")" 2>&1 | do_tr -d '\r')"

# do_sha256 -- exposed as a VARIABLE too, because 25-installer.sh:595 calls it as
# `find ... -exec sha256sum {} +` and find needs a binary, not a function.
assert_eq "portable:do_sha256-hashes-stdin" \
          "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03" \
          "$(printf 'hello\n' | do_sha256 | cut -d' ' -f1)"
assert_ok "portable:DO_SHA256-is-a-usable-binary-path" sh -c '[ -x "$DO_SHA256" ]'

# ─── an interrupted live run STOPS, and tears down once (#425) ─────────────────
# 80-launcher-live.sh's trap, driven here because 80 needs a container to run at all. It was
# `trap restore EXIT INT TERM`, and restore() returns -- and an INT or TERM trap that returns
# RESUMES the script at the next command. Measured on bash 3.2: a Ctrl+C'd run tore down, then
# carried on creating containers and tunnels, exited 0, and tore down again at exit.
#
# 80's OWN restore() AND trap LINES, cut out of the file, with everything restore touches stubbed
# to a line in a log. So this goes red on 80, not on a copy of it, and "tore down once" is a count.
#
# THE INTERRUPTED COMMAND CATCHES SIGINT AND EXITS ON ITS OWN, because 80's commands do: the
# launcher traps INT around a rebuild and a shell and exits 130. That is also the shape that needs
# an INT arm at all. With only `trap restore EXIT`, bash carries on past a child that handled the
# Ctrl+C itself (measured), so a stand-in that simply died of it would pass that broken shape too.
#
# ITS OWN PROCESS GROUP, SIGNALLED WHOLE, because that is what a Ctrl+C is; signalling bash alone
# defers its trap until the stand-in finishes. AND INT AND TERM RESET TO DEFAULT, because `&`
# without job control starts the child with SIGINT ignored -- as run-tests.sh's cheap lane starts
# this whole suite -- and a shell cannot arm a trap for a signal ignored at entry. Without the
# reset the INT arm is never armed here and the INT cases measure the ignore instead. The python
# that does both stays out of the signal's way and reports HOW the child ended, because "exited
# 130" and "died of SIGINT" are both $? 130 and only the second stops a shell that ran it.
LT="$WORK/live-trap"
LT_SUITE="$TESTS_DIR/80-launcher-live.sh"
mkdir -p "$LT"
do_awk '/^restore\(\) \{$/, /^\}$/' "$LT_SUITE" > "$LT/restore.sh"
lt_traps="$(grep -E '^trap[[:space:]].*restore' "$LT_SUITE")"
printf '%s\n' "$lt_traps" >> "$LT/restore.sh"
assert_match "livetrap:80-still-defines-restore" '^restore\(\) \{$' "$(cat "$LT/restore.sh")"
# The signals each trap line names, with its action stripped: a match on the whole line would
# find EXIT in an INT arm's own `trap - EXIT`.
lt_sigs=" $(printf '%s\n' "$lt_traps" | sed -E "s/^trap[[:space:]]+('[^']*'|[^[:space:]]+)//" \
            | do_tr -s ' \t\n' '   ') "
lt_missing=''
for lt_s in EXIT INT TERM; do
    case "$lt_sigs" in *" $lt_s "*) ;; *) lt_missing="$lt_missing $lt_s" ;; esac
done
assert_eq "livetrap:80-traps-exit-int-and-term-into-restore" "" "$lt_missing"

# AND NOTHING restore() REACHES MAY BE DEFINED BELOW THE TRAP, which can fire on the next line.
# release_tunnel was, behind a `command -v` guard, so a real run interrupted before the tunnel
# group left its tunnel up (measured, #425). Followed through every function 80 defines, since
# release_tunnel itself calls tunnel_pid; the stubs below cannot see this, so it is read here.
lt_late="$(run_checker do_awk '
    function strip(s) { sub(/[[:space:]]#.*$/, "", s); return s }
    /^trap[[:space:]].*restore/ && !t { t = NR }
    /^[A-Za-z_][A-Za-z0-9_]*\(\)/ {
        cur = $0; sub(/\(.*/, "", cur)
        if (!(cur in def)) { def[cur] = NR; body[cur] = "" }
        body[cur] = body[cur] " " strip(substr($0, index($0, ")") + 1))
        if (strip($0) !~ /\{[[:space:]]*$/) cur = ""
        next
    }
    cur != "" && /^\}/ { cur = ""; next }
    cur != "" && !/^[[:space:]]*#/ { body[cur] = body[cur] " " strip($0) }
    END {
        q[1] = "restore"; seen["restore"] = 1; h = 1; n = 1
        while (h <= n) {
            f = q[h++]
            for (g in def)
                if (!(g in seen) && body[f] ~ ("(^|[^A-Za-z0-9_])" g "([^A-Za-z0-9_]|$)")) {
                    seen[g] = 1; q[++n] = g
                    if (def[g] > t) print g
                }
        }
    }' "$LT_SUITE" | LC_ALL=C sort | do_tr '\n' ' ' | sed 's/ *$//')"
assert_eq "livetrap:restore-reaches-nothing-defined-below-its-trap" "" "$lt_late"

cat > "$LT/child.sh" <<'CHILD'
set -u
DIR="$2" MODE="$3"
LOG="$DIR/log"
REPO="$DIR/repo" TMP="$DIR/tmp" NAME=cs193v-livetrap
mkdir -p "$REPO/.config" "$TMP"
printf 'the student flags\n' > "$REPO/.config/container.args"
cp "$REPO/.config/container.args" "$TMP/ca.orig"
DECOY_OURS=decoy
# The command the signal lands in. Its 30 seconds are a ceiling for a signal that never arrives,
# not a wait: the signal ends it. The busy file is written INSIDE the try, so a signal that lands
# the moment it appears is still caught rather than killing the stand-in outright.
busy() {
    "$DO_PY" -c 'import os, sys, time
try:
    open(sys.argv[1], "w").write(str(os.getpid()))
    time.sleep(30)
except KeyboardInterrupt:
    sys.exit(1)' "$DIR/busy"
}
podman()             { printf 'podman %s\n' "$*" >> "$LOG"; }
clean_vt_fixtures()  { printf 'clean_vt_fixtures\n' >> "$LOG"; }
# In `late` the signal lands HERE, partway through the EXIT arm's teardown.
clean_vt_processes() {
    printf 'clean_vt_processes\n' >> "$LOG"
    if [ "$MODE" = late ] && [ ! -e "$DIR/busy" ]; then busy; fi
    return 0
}
release_tunnel()     { printf 'release_tunnel\n' >> "$LOG"; }
release_container()  { printf 'release_container\n' >> "$LOG"; }
shim_cleanup()       { printf 'shim_cleanup\n' >> "$LOG"; }
. "$1"
printf 'drifted\n' > "$REPO/.config/container.args"     # what the drift group does to it
# What the race group leaves in the background: started with `&` and no job control, so it
# ignores SIGINT and only the teardown can end it. 30 seconds is the ceiling, not a wait.
sleep 30 &
RACE_PIDS=$!
printf '%s' "$RACE_PIDS" > "$DIR/race.pid"
case "$MODE" in INT|TERM) busy ;; esac
printf 'THE-REST-OF-THE-SUITE\n' >> "$LOG"
CHILD
lt_run() {                            # lt_run finish|INT|TERM|late -> $LT/$1/{log,status}
    local d="$LT/$1" sig="$1" pid
    [ "$1" = late ] && sig=INT
    rm -rf "$d"; mkdir -p "$d"; : > "$d/log"
    "$DO_PY" -c 'import os, signal, sys
os.setpgid(0, 0)
for s in (signal.SIGINT, signal.SIGTERM):
    signal.signal(s, signal.SIG_IGN)
pid = os.fork()
if pid == 0:
    for s in (signal.SIGINT, signal.SIGTERM):
        signal.signal(s, signal.SIG_DFL)
    os.execv(sys.argv[2], sys.argv[2:])
st = os.waitpid(pid, 0)[1]
if os.WIFSIGNALED(st):
    said, rc = "signal " + signal.Signals(os.WTERMSIG(st)).name, 128 + os.WTERMSIG(st)
else:
    said, rc = "exit %d" % os.WEXITSTATUS(st), os.WEXITSTATUS(st)
open(sys.argv[1], "w").write(said)
sys.exit(rc)' "$d/status" "$BASH" "$LT/child.sh" "$LT/restore.sh" "$d" "$1" > "$d/out" 2>&1 &
    pid=$!
    [ "$1" = finish ] || { wait_until 15 test -s "$d/busy" && kill -s "$sig" -- "-$pid"; }
    wait_until 60 pid_is_gone "$pid" || kill -s KILL -- "-$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
}
lt_log()       { run_checker cat "$LT/$1/log"; }
lt_status()    { cat "$LT/$1/status" 2>/dev/null; }
lt_teardowns() { grep -c '^release_tunnel$' "$LT/$1/log" 2>/dev/null || true; }
lt_args()      { cat "$LT/$1/repo/.config/container.args" 2>/dev/null; }

# THE CONTROL: nothing interrupts it, so the end of the suite is visible here -- which is what
# makes its absence below mean something.
lt_run finish
assert_eq       "livetrap:an-uninterrupted-run-exits-0"          "exit 0" "$(lt_status finish)"
assert_contains "livetrap:an-uninterrupted-run-reaches-the-end"  "THE-REST-OF-THE-SUITE" \
                "$(lt_log finish)"
assert_eq       "livetrap:an-uninterrupted-run-tears-down-once"  "1" "$(lt_teardowns finish)"
assert_eq       "livetrap:an-uninterrupted-run-restores-the-args" "the student flags" \
                "$(lt_args finish)"
# INT DIES OF THE SIGNAL rather than exiting 130, so a shell running the suite stops as well:
# measured, a bash loop with no INT trap carries on past a child that exits 130 on a Ctrl+C,
# the shape this case's stand-in has. Nothing waits cooperatively on TERM, so 143 is enough.
for lt_sig in INT TERM; do
    case "$lt_sig" in INT) lt_want='signal SIGINT' ;; TERM) lt_want='exit 143' ;; esac
    lt_run "$lt_sig"
    lt_name="$(printf '%s' "$lt_sig" | do_tr '[:upper:]' '[:lower:]')"
    assert_not_contains "livetrap:$lt_name-stops-the-suite"      "THE-REST-OF-THE-SUITE" \
                        "$(lt_log "$lt_sig")"
    assert_eq    "livetrap:$lt_name-ends-in-$(printf '%s' "$lt_want" | do_tr ' ' '-')" \
                 "$lt_want" "$(lt_status "$lt_sig")"
    assert_eq    "livetrap:$lt_name-tears-down-once"              "1" "$(lt_teardowns "$lt_sig")"
    assert_eq    "livetrap:$lt_name-restores-the-args"            "the student flags" \
                 "$(lt_args "$lt_sig")"
    # The suite's own last line stops the container hold_container raised; an interrupted run
    # never gets there, so the teardown has to.
    assert_match "livetrap:$lt_name-stops-the-container"          '^release_container$' \
                 "$(lt_log "$lt_sig")"
done
# ...and ends the race group's launchers, which a Ctrl+C cannot reach. INT only: a TERM sent to
# the whole group ends them by itself, so it cannot tell a teardown that does from one that does not.
# A missing pid file reads as this suite's own pid, which is alive, so it fails rather than passes.
assert_ok "livetrap:int-ends-what-the-race-group-left-running" \
          wait_until 5 pid_is_gone "$(cat "$LT/INT/race.pid" 2>/dev/null || echo "$$")"

# A CTRL+C DURING THE EXIT ARM'S OWN TEARDOWN, which is where a slow podman stop or tunnel release
# invites a second one. bash runs the INT arm inside the EXIT arm (measured), and that arm has to
# do the whole teardown -- a once-only guard set on the way in would find it under way and leave
# with the tunnel still up.
lt_run late
assert_contains "livetrap:a-late-ctrl-c-lands-after-the-suite-finished" "THE-REST-OF-THE-SUITE" \
                "$(lt_log late)"
assert_eq "livetrap:a-late-ctrl-c-still-releases-the-tunnel" "1" "$(lt_teardowns late)"
assert_eq "livetrap:a-late-ctrl-c-ends-in-signal-SIGINT" "signal SIGINT" "$(lt_status late)"

# ─── pt_distro_family: which package family a Linux is, from any machine (#195) ─
# A UNIT TEST FOR THE REASON mf() AND sel_door_remote() ARE, and it is the same reason twice: the
# answer is decided by the machine the suite runs on, so a behavioural test can only ever exercise
# the local arm. run-tests.sh:260 was `case "$(uname -s)" in Darwin) plat=mac ;; *) plat=deb ;;
# esac`, which sent every non-Darwin machine to the Debian column and offered a Fedora developer
# `sudo apt install -y iproute2` -- the wrong package manager, and then a spelling that distro does
# not have. On a Mac the fedora arm never runs; on a Fedora box the mac arm never does. These calls
# run every arm anywhere.
#
# THE FILE IS A PARAMETER, NOT A FAKE. 25-installer.sh:348-352 records why the installer's own
# family arm is unreachable from a Mac -- "$PATH can fake a command; it cannot fake a file" -- so
# this takes the path instead. That is run_probe's doctrine ("PLATFORM IS A PARAMETER rather than a
# faked uname, because that is the axis under test") applied to the axis one level down.
#
# AND IT ANSWERS ABOUT LINUX ONLY, which is what keeps every case below honest on a Mac: if the
# function consulted `uname` at all they would all answer `mac` here and `fedora` on a Fedora box,
# and the suite would be measuring the developer instead of the code. The macOS fork stays in
# run-tests.sh, exactly where install-cs193v.sh:527-539 keeps it -- platform() first, and the
# family only on the Linux arm.
osr() {                               # osr TAG LINE... -> path to a fabricated os-release
    local p="$WORK/os-release.$1"; shift
    printf '%s\n' "$@" > "$p"
    printf '%s' "$p"
}
assert_eq "portable:family-reads-fedora" fedora "$(pt_distro_family "$(osr fedora 'ID=fedora')")"
assert_eq "portable:family-reads-debian" debian "$(pt_distro_family "$(osr debian 'ID=debian')")"
assert_eq "portable:family-reads-ubuntu" debian "$(pt_distro_family "$(osr ubuntu 'ID=ubuntu')")"
# EACH WORD OF ID_LIKE, which is what makes the derivatives free rather than a list somebody has to
# keep up to date: Rocky and Alma say "rhel centos fedora", Pop!_OS says "ubuntu debian", Nobara
# says fedora. install-cs193v.sh:444-450 makes this argument for the table this one mirrors.
assert_eq "portable:family-reads-a-rebuild-through-ID_LIKE" fedora \
          "$(pt_distro_family "$(osr rocky 'ID=rocky' 'ID_LIKE="rhel centos fedora"')")"
assert_eq "portable:family-reads-a-derivative-through-ID_LIKE" debian \
          "$(pt_distro_family "$(osr mint 'ID=linuxmint' 'ID_LIKE=ubuntu')")"
# QUOTES COME OFF, and this is not decoration: os-release is shell syntax by specification, so a
# value MAY be quoted and Debian's ID_LIKE really is. An unstripped quote makes the case arm miss
# and drops that whole family into the fallback below, which is a wrong answer that looks like a
# right one.
assert_eq "portable:family-unquotes-a-value" fedora \
          "$(pt_distro_family "$(osr quoted 'ID="fedora"')")"
# AN UNRECOGNISED LINUX IS debian, AND THAT IS A DECISION -- lib/portable.sh states it, and it is
# asserted here because a decision nothing measures is one the next reader deletes. This is also
# where this function and the installer's distro_family() deliberately part company: that one has a
# third answer, `unsupported`, and say_unsupported_distro refuses the machine by name. This gate is
# advising a developer rather than installing anything, so it hands over the closest thing it knows.
assert_eq "portable:family-falls-back-to-debian" debian \
          "$(pt_distro_family "$(osr arch 'ID=arch' 'ID_LIKE=archlinux')")"
# A MACHINE WITH NO os-release AT ALL, which is every Mac. It has to be an ANSWER and not an error:
# run-tests.sh calls this under `set -u`, above its own traps and above the results file, so
# anything that exits non-zero there refuses a sound machine and leaves nothing behind to say why.
assert_eq "portable:family-with-no-os-release" debian \
          "$(pt_distro_family "$WORK/no-such-os-release")"

# ─── the preflight dependency gate (#124) ─────────────────────────────────────
# WHY A GATE AND NOT ASSERTIONS. A missing tool used to surface as ordinary failures scattered
# through the list -- 139 `timeout: command not found` in one macOS run -- so "your machine is
# wrong" was indistinguishable from "the code is wrong". 10-static.sh is even ORDERED around it
# (`:1602`: shellcheck checked last "because require_cmd aborts the suite"). These are not test
# cases: a missing dependency means the suite cannot ask its questions at all, so the gate
# refuses the run rather than recording a result.
#
# DRIVEN AGAINST A COPY of the runner, with a MINIMAL PATH built from symlinks. Absence cannot be
# faked by prepending something, so the fixture builds a PATH containing exactly the tools the
# gate wants and then removes one.
GATE="$WORK/gate"
mkdir -p "$GATE/bin"
cp "$TESTS_DIR/run-tests.sh" "$GATE/run-tests.sh"
# The copied runner sources lib/portable.sh from its own directory, so the libs have to be
# reachable. Symlinked rather than copied: this fixture is about the runner, not the libs.
ln -s "$TESTS_DIR/lib" "$GATE/lib"
cat > "$GATE/01-fine.sh" <<'EOF'
# TIER: static
printf 'PASS\t01-fine.sh\tfake:the-gate-let-me-run\n' >> "$CS193V_RESULTS"
EOF
# git, ssh AND ssh-keygen ARE ON THIS LIST BECAUSE PT_REGISTRY NAMES THEM (#115, #185): the
# fixture's PATH has to hold everything the gate demands, or the CONTROL below refuses a machine
# that is in fact sound and every assertion above it goes green against the wrong reason.
# Measured for #185: adding the two ssh rows without adding them here reds exactly the two
# CONTROL assertions and nothing else, which is this comment being right rather than lucky.
for _t in bash sh env python3 shellcheck podman curl git ssh ssh-keygen \
          sed awk tr mktemp pgrep grep cat printf \
          timeout gtimeout stat gstat sha256sum gsha256sum ss lsof cut sort head tail wc \
          basename dirname rm mkdir ln chmod date sleep id od paste tee expr; do
    _p="$(command -v "$_t" 2>/dev/null)" && ln -s "$_p" "$GATE/bin/$_t" 2>/dev/null
done
unset _t _p

# A FAKE uname, AND THE FIXTURE HAD NO uname AT ALL UNTIL THIS (#185). The copied runner reads
# `uname -s` to choose which COLUMN of a missing row to print, so without one it printed
# `uname: command not found` and picked the Debian column on every machine, a Mac included --
# which means preflight:offers-a-command-that-fixes-it below, whose comment claims it holds on
# both platforms, had in fact only ever asserted one of them, and no row's macOS column was
# asserted anywhere in this tree.
#
# FAKED RATHER THAN SYMLINKED TO THE REAL ONE, because a real uname trades that defect for its
# mirror image: the fixture would then read the mac column on a Mac and the Debian column on
# Linux, and NEITHER machine would check both -- "a fixture that behaved differently on the two
# platforms is how a case comes to pass for a reason nobody chose" (lib/podman-shim.sh's
# shim_toolfarm note). Pinned to Linux by default, which is byte-identical to what the missing
# uname produced, so no assertion above this line moves; the arms below drive both columns from
# whichever machine is running.
#
# ONLY -s, AND ANYTHING ELSE IS AN ERROR -- the doctrine shim_fake_sysctl states, for the reason
# it gives: a fake that answered an unknown question with an empty line would feed the empty
# string into the very composition this exists to exercise. `uname` appears exactly once in the
# runner and nowhere in lib/portable.sh, so -s is the whole surface.
cat > "$GATE/bin/uname" <<'GATEUNAME'
#!/bin/sh
[ "$1" = -s ] || { echo "uname: unsupported in this fake: $*" >&2; exit 1; }
printf '%s\n' "${GATE_UNAME_S:-Linux}"
GATEUNAME
chmod +x "$GATE/bin/uname"

# TWO FABRICATED os-release FILES, AND A DEFAULT THAT PINS THIS FIXTURE TO DEBIAN (#195). The
# runner now reads a FILE as well as `uname`: os-release names the package FAMILY, which is what
# tells `iproute2` from `iproute` and apt from dnf. A file is the one thing $PATH cannot fake
# (25-installer.sh:348-352), so PT_OS_RELEASE is the seam -- and it has vt_selinux's shape,
# consulted only when nothing has set it, so the product reads /etc/os-release while this fixture
# reads whichever arm is under test.
#
# DEBIAN BY DEFAULT, for the same reason the uname fake above is pinned to Linux: that pairing is
# byte-identical to what the old two-way split produced on EVERY machine, so no assertion written
# before #195 moves. Without the default these arms would read the DEVELOPER's own os-release --
# green on a Mac and on Ubuntu, red on a Fedora box, and green again for the wrong reason once
# somebody weakened them. That is the fixture behaving differently on different platforms, which
# lib/podman-shim.sh's shim_toolfarm note calls how a case comes to pass for a reason nobody chose.
printf 'ID=debian\n' > "$GATE/os-release.debian"
printf 'ID=fedora\n' > "$GATE/os-release.fedora"

gate_run() {                          # gate_run [REMOVE_TOOL...] -> output with [rc=N]
    local t
    mkdir -p "$GATE/bin.save"
    for t in "$@"; do mv "$GATE/bin/$t" "$GATE/bin.save/$t" 2>/dev/null || true; done
    ( cd "$GATE" && env -i PATH="$GATE/bin" HOME="$WORK" TMPDIR="$WORK" NO_COLOR=1 \
        GATE_UNAME_S="${GATE_UNAME_S:-Linux}" \
        PT_OS_RELEASE="${PT_OS_RELEASE:-$GATE/os-release.debian}" \
        bash ./run-tests.sh --tier static 2>&1; printf '[rc=%s]' "$?" )
    for t in "$@"; do mv "$GATE/bin.save/$t" "$GATE/bin/$t" 2>/dev/null || true; done
}

# A MISSING TOOL MUST BE NAMED, AND FIXABLE. The name alone is a diagnosis without a remedy; the
# whole point of the gate over a bare failure is that it says what to type. Matched loosely
# enough to hold on both platforms -- `brew install shellcheck` and `apt install -y shellcheck`
# both satisfy it -- so this does not silently become a macOS-only assertion.
out="$(gate_run shellcheck)"
assert_contains "preflight:names-the-missing-tool"        "shellcheck" "$out"
assert_match    "preflight:offers-a-command-that-fixes-it" 'install .*shellcheck' "$out"
# ITS OWN EXIT CODE, so CI can tell a broken machine from a broken commit. 78 is EX_CONFIG from
# sysexits.h; 0/1/2/97/130/143 are all taken already -- see the table in run-tests.sh's header.
assert_contains "preflight:has-its-own-exit-code"         "[rc=78]"    "$out"
# NOTHING RAN, and nothing was recorded. Both halves matter: a gate that let one suite through
# before refusing would leave a results file that the summary would then under-report from.
assert_not_contains "preflight:no-suite-ran"              "01-fine.sh" "$out"
assert_not_contains "preflight:records-no-result"         "PASS"       "$out"
assert_not_contains "preflight:prints-no-tally"           "0 fail"     "$out"
# AND NO RUN DIRECTORY, which is the cheapest possible proof that it refused ABOVE the setup at
# run-tests.sh:145 rather than tearing down afterwards.
assert_not_contains "preflight:makes-no-run-directory"    "log:"       "$out"

# EVERY FAULT IN ONE REPORT. A fresh Mac is missing several things at once, and a gate that makes
# you fix them one run at a time is worse than the disease.
out="$(gate_run shellcheck podman)"
assert_contains "preflight:names-every-fault-at-once-1"   "shellcheck" "$out"
assert_contains "preflight:names-every-fault-at-once-2"   "podman"     "$out"

# git BY NAME, because otherwise its PT_REGISTRY row is unasserted: deleting it would fail
# nothing, and the first person to run the suite without git would get five tiers of obscure
# breakage instead of a refusal that names the fix. Every fixture copy of the course tree is a
# `git archive` since #115, so this is now as load-bearing as podman.
out="$(gate_run git)"
# ON `is missing` RATHER THAN THE BARE NAME, matching the ssh arm below. Not vacuous as it stood
# -- measured, with the row and the binary both gone no "git" survives the report -- but it
# becomes vacuous the day any other row's WHY mentions git, and two adjacent arms on two idioms
# for no stated reason is the asymmetry the rest of this file exists to prevent.
assert_match    "preflight:refuses-without-git"           'git +is missing' "$out"
assert_contains "preflight:refuses-without-git-cleanly"   "[rc=78]"        "$out"

# ssh AND ssh-keygen BY NAME, for the reason git got its own arm above. Measured for #185: on a
# machine with neither, `--tier shim` alone recorded 215 failures across two suites -- 159 in
# 30-launcher-shim.sh and 56 in 25-installer.sh -- every one of them carrying the launcher's
# err.no-ssh STOP box as its actual value under an assertion name about something else entirely.
#
# ON `is missing` RATHER THAN THE BARE NAME, because "ssh" is a SUBSTRING of "ssh-keygen":
# measured, an assert_contains "ssh" still PASSES with the ssh row deleted, matching off the
# ssh-keygen row's own report line. So each needle is one only its own row can satisfy, and
# deleting either row reds exactly its own assertion.
out="$(gate_run ssh ssh-keygen)"
assert_match    "preflight:refuses-without-ssh"          'ssh +is missing'        "$out"
assert_match    "preflight:refuses-without-ssh-keygen"   'ssh-keygen +is missing' "$out"
assert_contains "preflight:refuses-without-ssh-cleanly"  "[rc=78]"                "$out"
# THE PACKAGE, not just the name: the Debian column is the whole actionable payload of these two
# rows on the platform where they can fire, and a typo in it would otherwise fail nothing.
# ANCHORED, and the anchor is the assertion -- unanchored, mutating the column to
# `openssh-clientt` still passed.
#
# ONE apt LINE FOR BOTH ROWS is the `all of them:` summary doing its job, and it is the ONLY
# de-duplication run-tests.sh does: the per-row `fix` lines are printed once each regardless, as
# the coreutils triple already shows. So two rows sharing one package is an established shape
# here rather than something these two introduce.
assert_match    "preflight:names-the-ssh-package"  'apt install -y openssh-client$' "$out"

# ...AND THE macOS COLUMN, from the same machine, which nothing asserted before the fake uname
# above existed. `(ships with macOS)` has to reach the report as a NOTE -- advice, no remedy --
# rather than as a package name inside a `brew install` line, and that is true of every
# `(`-prefixed column in the registry.
#
# SET INSIDE THE SUBSTITUTION, not as `GATE_UNAME_S=Darwin gate_run`: bash leaves an assignment
# that prefixes a FUNCTION call set after the function returns, so the prefix form would silently
# move the platform under every arm added below this one.
out="$( GATE_UNAME_S=Darwin; gate_run ssh ssh-keygen )"
assert_contains  "preflight:ssh-on-a-mac-is-a-note"      "(ships with macOS)"       "$out"
assert_not_match "preflight:ssh-on-a-mac-has-no-package" 'install .*openssh-client' "$out"
# AND THE POSITIVE ASSERTION ABOVE IS WHAT KEEPS THAT LAST ONE HONEST -- an assert_not_match for
# a spelling that appears nowhere passes forever. Same pairing 10-static.sh states for
# probe:it-does-not-prepend.

# AND THE brew VERB ITSELF, from a row whose macOS cell IS a package rather than a note. The two
# assertions above prove the NOTE fork; nothing proved the other one, so `brew install` was a
# spelling no assertion in this tree had ever read -- not here, and not on a Mac either, because
# before the fake uname above the fixture read the Debian column on every machine.
out="$( GATE_UNAME_S=Darwin; gate_run shellcheck )"
assert_match     "preflight:a-mac-is-offered-brew"        'brew install shellcheck$' "$out"
assert_not_match "preflight:a-mac-is-never-offered-apt"   'apt install'              "$out"

# ─── ...AND THE FEDORA COLUMN, WHICH IS A THIRD PACKAGE MANAGER (#195) ────────
# Every arm above this line picks one of two columns from `uname` alone, which is all
# run-tests.sh:260 ever was: `Darwin) plat=mac ;; *) plat=deb`. So a Fedora developer whose machine
# failed this gate was told `sudo apt install -y openssh-client` -- a package manager that distro
# does not have, and then a name it spells differently. install-cs193v.sh:487-504 has had the real
# two-family table since #94; the gate was the last place in the tree that guessed.
#
# WHAT EACH CELL IS AND WHY IS RECORDED IN lib/portable.sh's REGISTRY HEADER, beside the cells it
# justifies, rather than copied here: a measurement written down in two places is the drift this
# change exists to stop. The one fact the arms below lean on is that Fedora's two ssh rows share
# ONE package exactly as Debian's do -- /usr/bin/ssh-keygen belongs to `openssh`, which
# openssh-clients Requires by exact version -- so the `all of them:` line stays one word.
out="$( PT_OS_RELEASE="$GATE/os-release.fedora"; gate_run ssh ssh-keygen )"
assert_match "preflight:fedora-names-the-ssh-package" 'dnf install -y openssh-clients$' "$out"
# THE NEGATIVE IS THE WHOLE ISSUE IN ONE LINE, and the positive above is what keeps it honest --
# an assert_not_match for a spelling that appears nowhere passes forever.
assert_not_match "preflight:fedora-is-never-offered-apt" 'apt install' "$out"

# A ROW WHOSE TWO LINUX SPELLINGS ARE NOT ONE CHARACTER APART. The ssh rows would catch a fedora
# column that had simply copied the Debian one, but only by the `s` on the end; `iproute2` against
# `iproute` is the row where the copy is provably not the original, and it is also the row #195
# leads with.
out="$( PT_OS_RELEASE="$GATE/os-release.fedora"; gate_run ss lsof )"
assert_match     "preflight:fedora-spells-the-listeners-package" 'dnf install -y iproute$' "$out"
assert_not_match "preflight:fedora-does-not-say-iproute2"        'iproute2'                "$out"

# THE `all of them:` LINE IS A THIRD PLACE THE FAMILY HAS TO REACH, and it is asserted on BOTH
# families here rather than only the new one: run-tests.sh prints the verb once per row and then
# once more for the whole list, so an arm added to the first two and missed in the third leaves a
# report that names dnf twice and apt once. Nothing asserted this line before, on either family.
out="$( gate_run ssh ssh-keygen ss lsof )"
assert_match "preflight:debian-summarises-with-apt" \
             'all of them:  sudo apt install -y openssh-client iproute2$' "$out"
out="$( PT_OS_RELEASE="$GATE/os-release.fedora"; gate_run ssh ssh-keygen ss lsof )"
assert_match "preflight:fedora-summarises-with-dnf" \
             'all of them:  sudo dnf install -y openssh-clients iproute$' "$out"

# THE CONTROL, and it is not optional: without it every assertion above passes forever the day
# the gate is accidentally made unreachable.
out="$(gate_run)"
assert_contains     "preflight:a-sound-machine-runs"      "01-fine.sh" "$out"
assert_not_contains "preflight:a-sound-machine-is-not-refused" "CANNOT RUN" "$out"

# ─── --everything-but-github: one command, every tier but that one (#160) ──────
# THREE THINGS HAD TO BE RIGHT AT ONCE and each was a separate way to run less than you asked
# for, which is what #160 is about: the tier had to be opted into, the cost gates inside the
# tiers had to be exported by hand, and the image the podman tiers hard-fail without had to
# already exist. Getting any one wrong left a run that looked green and had not run.
#
# THE TIER LIST IS DERIVED, and the assertion that matters most below is the invented tier: a
# written-down list is exactly how `--all` came to omit `windows` entirely -- that tier is in
# neither DEFAULT_TIERS nor --all, and nothing went red when it was added. So the fixture
# carries a tier this suite made up, and it must run without anyone having edited the runner.
#
# A REPO-SHAPED FIXTURE, unlike the two runner fixtures above: the flag runs the launcher at
# $DIR/../.., so the copied runner has to sit two levels down from a directory holding a
# `cs193v` we can watch. The launcher is a fake that logs its arguments -- driving the real one
# would mean a 6 GB build inside a unit-tier suite.
EBG="$WORK/ebg"
EBG_TESTS="$EBG/.private/tests"
EBG_LOG="$WORK/ebg-launcher.log"
export EBG_LOG
mkdir -p "$EBG_TESTS"
cp "$TESTS_DIR/run-tests.sh" "$EBG_TESTS/run-tests.sh"
ln -s "$TESTS_DIR/lib" "$EBG_TESTS/lib"
cat > "$EBG/cs193v" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$EBG_LOG"
exit "${EBG_RC:-0}"
EOF
chmod 755 "$EBG/cs193v"

# EVERY SUITE ANSWERS WITH A LINE ON STDOUT, not with an absence. `assert_not_contains` on a run
# that never started passes, and so does every gate assertion below if the suites are silent --
# both were green against the unimplemented flag the first time this block ran. So each fake
# reports its own name, whether the build had already happened when it started, and what the five
# cost gates were set to; the assertions are then equalities and presences.
ebg_fake() {                          # ebg_fake FILE TIER
    { printf '# TIER: %s\n' "$2"
      printf 'printf "EBG-RAN %s build=%%s gates=%%s,%%s,%%s,%%s,%%s\\n" \\\n' "${1%.sh}"
      printf '  "$([ -s "$EBG_LOG" ] && echo yes || echo no)" \\\n'
      printf '  "${CS193V_INSTALL_NESTED:-unset}" "${CS193V_INSTALL_NESTED_BUILD:-unset}" \\\n'
      printf '  "${CS193V_MINPODMAN_BUILD:-unset}" "${CS193V_RELEASE_BUILD:-unset}" \\\n'
      printf '  "${CS193V_DESTRUCTIVE:-unset}"\n'
      printf 'printf "PASS\\t%s\\tfake:ran\\n" >> "$CS193V_RESULTS"\n' "$1"
    } > "$EBG_TESTS/$1"
}
ebg_fake 01-cheap.sh  static
ebg_fake 50-podman.sh container
ebg_fake 60-win.sh    windows
ebg_fake 70-rel.sh    release
ebg_fake 80-quux.sh   quux
ebg_fake 90-gh.sh     github

# THE FIVE GATES ARE UNSET INSIDE, and that is not tidiness. A developer running the real suite
# WITH this flag would otherwise hand them down to the fixture, and every gate assertion below
# would pass while measuring the parent's environment instead of the flag.
ebg_run() {                           # ebg_run [ARG...] -> output with [rc=N]
    : > "$EBG_LOG"
    ( cd "$EBG_TESTS" || exit 1
      unset CS193V_INSTALL_NESTED CS193V_INSTALL_NESTED_BUILD CS193V_MINPODMAN_BUILD
      unset CS193V_RELEASE_BUILD CS193V_DESTRUCTIVE
      NO_COLOR=1 bash ./run-tests.sh "$@" 2>&1; printf '[rc=%s]' "$?" )
}

# ─── the control: a bare run is exactly what it was ────────────────────────────
# NOT OPTIONAL. Without it every assertion below passes forever the day the flag is made
# unconditional, and the default invocation is what students and CI actually run.
out="$(ebg_run)"
assert_contains "ebg:a-bare-run-still-runs-the-default-tiers" \
                "EBG-RAN 01-cheap build=no gates=unset,unset,unset,unset,unset" "$out"
assert_not_contains "ebg:a-bare-run-does-not-build"          "--rebuild" "$(run_checker cat "$EBG_LOG")"
# The three tiers a bare run leaves out, one of which is the bug this flag exists to stop
# repeating -- `windows` is in neither DEFAULT_TIERS nor --all.
assert_not_contains "ebg:a-bare-run-skips-windows"           "EBG-RAN 60-win" "$out"
assert_not_contains "ebg:a-bare-run-skips-release"           "EBG-RAN 70-rel" "$out"
assert_not_contains "ebg:a-bare-run-skips-github"            "EBG-RAN 90-gh"  "$out"

# ─── the flag ──────────────────────────────────────────────────────────────────
# --serial deliberately: with two lanes the cheap one is buffered and flushed in a block, so
# every assertion here would depend on which lane finished first.
out="$(ebg_run --everything-but-github --serial)"
assert_contains "ebg:runs-the-windows-tier"  "EBG-RAN 60-win"   "$out"
assert_contains "ebg:runs-the-release-tier"  "EBG-RAN 70-rel"   "$out"
assert_contains "ebg:runs-the-default-tiers" "EBG-RAN 50-podman" "$out"
# THE ONE THAT KEEPS THE LIST HONEST. `quux` is a tier this fixture invented; nothing in the
# runner names it. If it runs, the list is derived from what the suites declare, and the next
# tier somebody adds is covered without an edit here.
assert_contains "ebg:a-new-tier-needs-no-edit-to-the-runner" "EBG-RAN 80-quux" "$out"
# And the one exclusion, which is the whole name of the flag.
assert_not_contains "ebg:does-not-run-the-github-tier" "EBG-RAN 90-gh" "$out"

# EVERY COST GATE, read back from inside a suite rather than from the runner's own banner: what
# matters is what the suites see, and the install-tier gates are nested inside one another
# (26-installer-sandbox.sh:558, :709, :843) so a partial set silently runs less than it says.
assert_contains "ebg:sets-every-cost-gate" "gates=1,1,1,yes,1" "$out"

# THE BUILD, AND THAT IT CAME FIRST. require_image and require_running HARD-FAIL rather than skip
# (lib/assert.sh:468, :807), so a flag that built afterwards would be a flag that changed nothing.
# `build=yes` on the FIRST suite of the run is the strongest available form of "before".
assert_contains "ebg:builds-before-the-first-suite" "EBG-RAN 01-cheap build=yes" "$out"
assert_eq       "ebg:builds-with-the-launchers-own-verb" "--rebuild" "$(cat "$EBG_LOG")"

# ─── a build that fails aborts, rather than being rediscovered six times ───────
# Without this the run continues into image/container/live and each one reports require:image --
# six failures whose cause is one line of output scrolled far off the top.
# `export` inside the substitution rather than an `EBG_RC=1 ebg_run` prefix: bash applies an
# assignment prefixed to a FUNCTION call to the shell itself and leaves it there, so the
# prefix form works by a quirk and reads like it should not.
out="$(export EBG_RC=1; ebg_run --everything-but-github --serial)"
assert_contains     "ebg:a-failed-build-fails-the-run"   "[rc=1]"          "$out"
assert_contains     "ebg:a-failed-build-names-the-command" "./cs193v --rebuild" "$out"
assert_not_contains "ebg:a-failed-build-runs-no-suite"   "EBG-RAN"         "$out"

# ─── nothing to test against means nothing to build ───────────────────────────
# A `-k` that lands entirely in the cheap lane must not pay a build, or `--everything-but-github
# -k static` becomes the slowest way to run milliseconds of assertions.
out="$(ebg_run --everything-but-github --serial -k 01-cheap)"
assert_contains "ebg:a-cheap-only-run-still-runs"        "EBG-RAN 01-cheap" "$out"
assert_eq       "ebg:a-cheap-only-run-does-not-build"    "" "$(run_checker cat "$EBG_LOG")"
# AND IT STILL SAYS WHAT IT IS, off the same run. It deletes the claude/codex/gh/vercel/cf/git
# volumes and runs three multi-GB builds. There is no prompt, because "one command and
# everything goes" is the request -- so this announcement is the only thing standing between
# the flag and somebody discovering it from a logged-out gh.
assert_contains "ebg:announces-that-it-logs-you-out"   "CS193V_DESTRUCTIVE" "$out"
assert_match    "ebg:announces-the-volumes-it-deletes" 'claude/codex/gh/vercel/cf/git' "$out"

# ─── it composes the way every other tier flag does ───────────────────────────
# AND COMPOSING NOW MEANS ADDING (#256). This block used to assert the opposite -- "tier flags are
# assignments and the last one wins" -- and that contract IS the bug: a repeated --tier threw the
# previous one away in silence, so a command naming three tiers measured one and printed a green
# count for it. This flag composing the same way as every other one is still the claim; what
# changed underneath it is what every other one does.
#
# --serial because the union spans both lanes, and the cheap one is buffered and flushed in a
# block -- the reason given above the first ebg_run in this fixture.
out="$(ebg_run --everything-but-github --tier windows --serial)"
assert_contains "ebg:a-tier-flag-still-runs-what-it-names"   "EBG-RAN 60-win" "$out"
assert_contains "ebg:a-tier-flag-does-not-narrow-the-flag"   "EBG-RAN 70-rel" "$out"

# THE UNION REALLY UNIONS, and the only tier that can prove it is the excluded one -- every other
# tier the fixture declares is in the derived list already, so naming it adds nothing and this
# assertion would hold against a parser that ignored --tier entirely.
#
# SO `--everything-but-github --tier github` RUNS THE GITHUB TIER, on purpose. The flag's promise
# is that it does not SUPPLY A CREDENTIAL -- CS193V_GH_TEST_TOKEN is deliberately not among the
# gates it sets, and the real 90-setup-git-github.sh skips itself without one. Naming the tier
# yourself is not the flag reaching for GitHub behind your back, and the alternative is a
# precedence rule: a flag that silently un-asks for something you typed is exactly the shape of
# #256. The fixture's fake has no token gate, so here it runs and says so.
out="$(ebg_run --everything-but-github --tier github --serial)"
assert_contains "ebg:an-explicitly-named-tier-is-added"   "EBG-RAN 90-gh"  "$out"
assert_contains "ebg:adding-one-tier-drops-no-other"      "EBG-RAN 70-rel" "$out"
# AND IN THE OTHER ORDER, which is the only order that can tell a union from a re-assignment.
# The flag used to blank TIERS as it was read, so everything typed BEFORE it was discarded -- and
# because it then adds every tier but github back, the loss is invisible for every tier except
# that one. So this is the same claim as the pair above with the words swapped, and it is the
# only arrangement of them that fails when the blanking comes back.
out="$(ebg_run --tier github --everything-but-github --serial)"
assert_contains "ebg:the-flag-does-not-un-ask-an-earlier-tier" "EBG-RAN 90-gh" "$out"

# ─── and it selects nothing the suites do not declare ─────────────────────────
# THE DEFAULT TIER LIST IS NOT PART OF THIS FLAG'S ANSWER, and keeping it out is a matter of
# WHERE the `|| TIERS="$DEFAULT_TIERS"` fill-in sits rather than of what this block does. It used
# to be safe above the flag only because the flag re-assigned TIERS from empty; once every arm
# merely ADDS, a fill-in that ran first would union the seven default tiers into every
# --everything-but-github run and advertise tiers that no suite declares and nothing can run.
#
# ASSERTED THROUGH THE SCOPE LINE, on the whole list at once: five fake suites declaring five
# tiers, and a sixth tier in that string means the fill-in leaked in. The fixture's tiers are in
# suite-file order, which is the order the derivation walks them.
out="$(ebg_run --everything-but-github --serial)"
assert_contains "ebg:selects-no-tier-the-suites-do-not-declare" \
                "over 5 suites, tiers: static container windows release quux" "$out"

# ─── and --help mentions it ───────────────────────────────────────────────────
# usage() prints the runner's own header, and it USED TO print a hardcoded line range -- so
# every line added to the usage block pushed the tier catalogue's tail off the end, and the
# github tier's description really was cut mid-sentence. The needle is the catalogue's LAST
# words, because that is the end a range gets wrong.
out="$(ebg_run --help)"
assert_contains "ebg:help-mentions-the-flag"    "--everything-but-github" "$out"
assert_contains "ebg:help-is-not-truncated"     "the whole class can see" "$out"
assert_contains "ebg:help-documents-every-tier" "windows"                 "$out"
# AND IT STILL STOPS. Reading to a sentinel trades one failure for another: delete the sentinel
# and `--help` prints the whole script. `set -u` is the first line of code below the header.
assert_not_contains "ebg:help-stops-at-the-sentinel" "set -u" "$out"

# ─── ARGV: EVERY LIST FLAG ADDS, AND NOTHING IT CANNOT HONOUR GOES UNSAID (#256) ──
# WHAT WENT WRONG WAS A SILENT NARROWING. `--tier` and `-k` ASSIGNED, so each occurrence threw the
# last one away without a word: `--tier static --tier unit --tier shim` ran one tier of three and
# printed a green count for it, and `-k a -k b -k c` re-checked one suite of three and was read as
# "did not reproduce". The comma form was documented and worked; the repeated form was not
# documented, not rejected and not warned about, and the two differ by two commas.
#
# DRIVEN THROUGH ebg_run, which is the general "run the copied runner with arbitrary argv" harness
# its own comment says it is, rather than through $RUN above: accumulating TIERS is not observable
# against a fixture whose every suite is static. Nothing here sets a gate or builds anything.
#
# THE CLAIM IS AN EQUIVALENCE, not a hand-written expectation. The comma form is the documented
# one and has always worked, so the repeated form is right exactly when it selects what the comma
# form selects -- and a wrong belief about which suites that is cannot hide inside a diff of the
# two. The per-suite needles either side of it are what stops the equivalence passing on two
# identically empty runs.
# ONE SORTED LINE, so a claim about which suites ran can be an EQUALITY against a literal rather
# than a handful of presences -- and assert_contains is structurally blind to a suite that was
# DROPPED, which is the whole of #256. SORTED because --serial fixes the order only within a
# lane, and no assertion here should depend on which lane finished first.
ebg_ran() {                           # ebg_ran OUTPUT -> the suites that ran, sorted, space-joined
    printf '%s\n' "$1" | sed -n 's/^EBG-RAN \([^ ]*\).*/\1/p' | LC_ALL=C sort \
        | do_tr '\n' ' ' | sed 's/ *$//'
}

repeated="$(ebg_run --serial --tier static --tier windows)"
comma="$(ebg_run --serial --tier static,windows)"
assert_contains "args:a-repeated-tier-keeps-the-first"  "EBG-RAN 01-cheap" "$repeated"
assert_contains "args:a-repeated-tier-keeps-the-second" "EBG-RAN 60-win"   "$repeated"
# AND NOTHING CAME WITH THEM. Two tiers asked for, two suites run -- and this is an EQUALITY on
# the whole set rather than one more absence, because the absence has to be of the right thing:
# written as `assert_not_contains EBG-RAN 70-rel` it was green against a union that also pulled
# in DEFAULT_TIERS, since `release` is not one of those. Pinning the set catches a suite arriving
# as readily as one going missing, which is the asymmetry #256 turned on.
assert_eq "args:a-repeated-tier-adds-nothing-else" "01-cheap 60-win" "$(ebg_ran "$repeated")"
assert_eq "args:a-repeated-tier-matches-the-comma-form" \
          "$(ebg_ran "$comma")" "$(ebg_ran "$repeated")"

# ─── and the same for -k, which had no way to name two suites at all ──────────
# FILTER WAS ONE PATTERN AND ONE ONLY, so three named suites meant three runs -- and the command
# that looks like it asks for three asked for the last. Accumulating ORs them, which is what
# `-k a -k b` reads as; -k stays a NARROWING of the tier set, so the tiers still have to be asked
# for and a suite outside them is still not run.
krepeat="$(ebg_run --serial --tier static,windows,release -k 01-cheap -k 60-win)"
kcomma="$(ebg_run --serial --tier static,windows,release -k 01-cheap,60-win)"
assert_contains "args:a-repeated-k-keeps-the-first"  "EBG-RAN 01-cheap" "$krepeat"
assert_contains "args:a-repeated-k-keeps-the-second" "EBG-RAN 60-win"   "$krepeat"
# 70-rel's TIER WAS ASKED FOR on that run and it still did not run, which is the half of -k that
# an OR could have destroyed. Not vacuous: the two needles above prove this run started.
assert_not_contains "args:k-still-narrows-inside-the-tiers" "EBG-RAN 70-rel" "$krepeat"
assert_eq "args:a-k-list-matches-the-comma-form" \
          "$(ebg_ran "$kcomma")" "$(ebg_ran "$krepeat")"

# ─── a tier nobody declares is a typo, and it used to go green ────────────────
# `--tier static,unti` ran the three static suites and exited 0: an unrecognised tier matched no
# suite, and the good tier beside it kept the count non-zero. The same failure wearing a smaller
# hat -- a subset reported as the whole.
#
# CHECKED AGAINST WHAT THE SUITES DECLARE, not a list written down in the runner, for the reason
# the derived tier list above gives. `quux` is a tier THIS FIXTURE INVENTED and the runner has
# never heard of, so its presence in the refusal is the proof the set was derived: a hand-written
# list could not contain it.
out="$(ebg_run --tier static,unti)"
assert_contains "args:an-unknown-tier-is-refused"           "unknown tier: unti" "$out"
assert_contains "args:an-unknown-tier-exits-2"              "[rc=2]"             "$out"
assert_contains "args:an-unknown-tier-names-the-known-ones" "quux"               "$out"
# AND THE GOOD HALF OF THE COMMAND RAN NOTHING. A warning that let the run carry on would print
# the same green-for-a-subset this section exists to stop. Anchored by the three needles above.
assert_not_contains "args:a-bad-tier-runs-no-suite" "EBG-RAN" "$out"
# A TIER NAME IS LOWERCASE LETTERS, which is all tier_of's sed can ever capture. Refused for its
# shape before any suite is read, so `--tier '*'` cannot become a glob against whatever directory
# you happened to run from.
# THE NEEDLE IS THE REFUSAL, not the exit code: `--tier '*'` ALREADY exits 2 today, because the
# glob expands against the working directory, matches no tier and lands on "no suites matched".
# An assertion on rc alone would have been green before this change and green after the shape
# check was deleted again -- which is the vacuous-test shape this whole section is about.
out="$(ebg_run --tier '*')"
assert_contains "args:a-tier-that-cannot-be-a-tier-name-is-refused" "not a tier name: *" "$out"

# ─── a flag with nothing after it asked for something, and got the defaults ────
# A TRAILING `--tier` fell through to `[ -n "$TIERS" ] || TIERS="$DEFAULT_TIERS"` and ran all seven
# default tiers -- the widest possible answer to the narrowest possible request. `-k` with nothing
# after it disabled filtering the same way.
out="$(ebg_run --tier)"
assert_contains     "args:a-tier-with-no-value-is-refused" "[rc=2]"  "$out"
assert_not_contains "args:a-tier-with-no-value-runs-nothing" "EBG-RAN" "$out"
out="$(ebg_run -k)"
assert_contains     "args:a-k-with-no-value-is-refused"    "[rc=2]"  "$out"
assert_not_contains "args:a-k-with-no-value-runs-nothing"  "EBG-RAN" "$out"
# A VALUE OF NOTHING BUT SEPARATORS IS THE SAME BUG WEARING A COMMA, and it is why the refusal
# asks "did this occurrence name a tier" rather than "was the string empty". `,` is not empty; it
# splits to a single space, a `for` over that iterates zero times, and it fell through to the
# default tiers exactly as a missing value did.
out="$(ebg_run --tier ,)"
assert_contains     "args:a-value-of-only-separators-is-refused" "[rc=2]"  "$out"
assert_not_contains "args:a-value-of-only-separators-runs-nothing" "EBG-RAN" "$out"
# AND A REPEAT IS NOT A VALUE THAT NAMED NOTHING. `--tier static --tier static` contributes a
# token the de-duplication declines to add, and refusing that would make the union's own
# idempotence an error -- which is what asking "was anything ADDED" instead would have done.
assert_eq "args:naming-one-tier-twice-is-not-an-error" "01-cheap" \
          "$(ebg_ran "$(ebg_run --serial --tier static --tier static)")"

# ─── the attached and = spellings are their own case arms ─────────────────────
# `--tier=` and `-kVALUE` are SEPARATE ARMS of the option loop from `--tier ` and `-k `, and
# neither had ever been asserted at all -- so a fix applied to one arm and missed on its twin
# would have shipped green. That is how #256 itself survived: the comma path worked and was the
# only one anybody tested.
assert_eq "args:the-equals-spelling-accumulates-too" "01-cheap 60-win" \
          "$(ebg_ran "$(ebg_run --serial --tier=static --tier=windows)")"
assert_eq "args:the-attached-k-spelling-accumulates-too" "01-cheap 60-win" \
          "$(ebg_ran "$(ebg_run --serial --tier static,windows -k01-cheap -k60-win)")"

# ─── -k '*' is a literal asterisk and has to stay one ─────────────────────────
# GREEN BEFORE THIS CHANGE AND GREEN AFTER, and it is here as a guard against the refactor
# itself: FILTERS is now read through an unquoted expansion, so an unguarded loop would expand
# `*` against the runner's own working directory -- which for this fixture is a directory whose
# every filename IS a substring of a suite basename, so `-k '*'` would silently start matching
# every suite instead of none. Mutation: drop the `set -f` from add_filters or matches_filter.
assert_eq "args:a-star-filter-is-a-substring-not-a-glob" "" \
          "$(ebg_ran "$(ebg_run --serial -k '*')")"

# ─── and the run says what it measured, at both ends ──────────────────────────
# THE COMPLAINT #256 CLOSES WITH. `2195 pass` and `919 pass` are both green-looking numbers from
# commands that differed by two commas, and nothing in either transcript said which one you had
# just run. The banner grew a suite count and the -k list; the summary grew the whole thing,
# because by then the banner is thousands of lines up and it is the summary that gets pasted
# into an issue. Asserted at BOTH ends with different needles, so deleting either one reds.
out="$(ebg_run --serial --tier static,release)"
assert_contains "args:the-banner-counts-the-suites"  "(2 suites, tiers:" "$out"
assert_contains "args:the-summary-repeats-the-scope" "over 2 suites, tiers:" "$out"
out="$(ebg_run --serial --tier static,release -k 01-cheap)"
assert_contains "args:the-scope-names-the-filter"    "-k: 01-cheap" "$out"
# AND IT COUNTS IN ENGLISH. One suite is the commonest narrow run there is.
assert_contains "args:one-suite-is-not-1-suites"     "over 1 suite, tiers:" "$out"

# ─── an interrupted run DIES OF THE SIGNAL, and only once its lanes are gone (#450) ─
# run-tests.sh trapped `cleanup; exit 130` on INT and TERM. A shell that runs it carries on past a
# child that exits 130 on a Ctrl+C and stops on one that dies of SIGINT (measured, #448), so a
# loop around the runner ran on into its next iteration, and TERM reported 130 rather than 143.
# And cleanup only SIGNALLED the background lane: measured, the runner had returned while that
# lane's suite was still alive and halfway through its own teardown.
#
# A COPY OF THE RUNNER WITH FOUR FAKE SUITES, for the reason the two runner fixtures above give.
# Two lanes, because the background one is the one cleanup has to take down. 01-cheap is static
# and runs in that lane, and its EXIT trap takes a second the way a real suite's teardown does.
# 50-pod is container tier and sits in the foreground while the signal lands; 51-podquick is too,
# and finishes at once, so the signal finds the runner in `wait` on the other lane instead -- the
# usual place to be when a run's podman half is the shorter one. 02-quick is for the runs that
# sweep up after.
#
# THE RUN'S OWN PROCESS GROUP, SIGNALLED WHOLE, with INT and TERM reset to default, for the reason
# the #425 cases give: `&` without job control hands this suite's children SIGINT ignored, and a
# shell cannot arm a trap for a signal ignored at entry. The python that does it stays out of the
# signal's way, and reports how its child ended and, AT THAT INSTANT, which fake suite or busy
# command is still running. Each case has its own TMPDIR, so no run sweeps another's directory.
RTS="$WORK/rt-signal"
mkdir -p "$RTS/tests"
cp "$TESTS_DIR/run-tests.sh" "$RTS/tests/run-tests.sh"
ln -s "$TESTS_DIR/lib" "$RTS/tests/lib"
# The busy command each suite sits in. Its 90 seconds are a ceiling for a signal that never
# arrives, not a wait: the signal or cleanup ends it. LONGER THAN THE RUNNER'S OWN 30-SECOND WAIT
# on purpose (#463): a runner that waited for the lane without stopping it -- one that signalled
# only the lane's leader, say -- would otherwise pass every case here, just slowly, once the busy
# commands ran out on their own. Measured: 24 of 24 green under that mutation, at 30 seconds.
cat > "$RTS/tests/50-pod.sh" <<'EOF'
# TIER: container
echo $$ > "$RTS_RUN/pod.pid"
sh -c 'echo $$ > "$1"; exec sleep 90' sh "$RTS_RUN/pod.busy"
EOF
cat > "$RTS/tests/51-podquick.sh" <<'EOF'
# TIER: container
echo $$ > "$RTS_RUN/podquick.pid"
EOF
cat > "$RTS/tests/01-cheap.sh" <<'EOF'
# TIER: static
trap '"$DO_PY" -c "import time; time.sleep(1)"; echo finished > "$RTS_RUN/cheap.teardown"' EXIT
echo $$ > "$RTS_RUN/cheap.pid"
ps -o pgid= -p $$ | tr -d ' ' > "$RTS_RUN/cheap.pgid"
sh -c 'echo $$ > "$1"; exec sleep 90' sh "$RTS_RUN/cheap.busy"
EOF
# A SUITE THAT IS FORKING WHEN THE SIGNAL LANDS: one background command after another, each a
# short foreground command apart. Walking the tree child by child takes a pgrep per child, and
# every command forked during that walk was never in the snapshot it signals. 150, not forever,
# so a runner that cannot stop it still leaves a bounded number behind.
#
# EACH LIVES 5 SECONDS. On this Mac a command forked in the very instant of the group kill can miss
# it -- measured, 3 times in 45 runs of this suite -- and the runner cannot tell it from one that had
# the TERM, so it waits it out (see lane_stragglers). 5 seconds keeps that wait short, and still
# outlives by far a runner that does not wait: main's walk left dozens of these running.
cat > "$RTS/tests/03-forker.sh" <<'EOF'
# TIER: static
echo $$ > "$RTS_RUN/forker.pid"
i=0
while [ "$i" -lt 150 ]; do
    sh -c 'echo $$ >> "$1"; exec sleep 5' sh "$RTS_RUN/forked.list" &
    sh -c :
    i=$((i + 1))
    [ "$i" -eq 5 ] && echo forking > "$RTS_RUN/forker.busy"
done
wait
EOF
# A SUITE THAT LEAVES SOMETHING BEHIND ON ITS WAY OUT: its TERM trap starts a command and exits.
# It starts it only once the runner has said it is waiting -- the thing itself, read off the
# runner's own output, which goes to $RTS_RUN/out -- so the command joins the lane's group well
# after the kill and cannot have had the TERM, and its parent is gone at once. The runner has to
# signal it rather than wait its 90 seconds out against a 30-second bound. 10 seconds is the
# ceiling on hearing the runner say so, not a wait.
cat > "$RTS/tests/05-leaver.sh" <<'EOF'
# TIER: static
trap 'i=0
      while ! grep -q "waiting for the no-podman lane" "$RTS_RUN/out" 2>/dev/null && [ "$i" -lt 200 ]; do
          sleep 0.05; i=$((i + 1))
      done
      sh -c "echo \$\$ > \"\$1\"; exec sleep 90" sh "$RTS_RUN/left.pid" & exit 143' TERM
echo $$ > "$RTS_RUN/leaver.pid"
sh -c 'echo $$ > "$1"; exec sleep 90' sh "$RTS_RUN/leaver.busy"
EOF
# A SUITE WHOSE BUSY COMMAND IS IN A SESSION OF ITS OWN, the way ptyrun's and ptydrive's pty children
# are: through lib/nosid.py, whose python stays in the lane's group and whose child does not.
cat > "$RTS/tests/06-outsider.sh" <<'EOF'
# TIER: static
echo $$ > "$RTS_RUN/outer.pid"
"$DO_PY" "$(dirname "$0")/lib/nosid.py" sh -c 'echo $$ > "$1"; exec sleep 90' sh "$RTS_RUN/outsider.pid"
EOF
# How a pipe into `head` ends, in each lane: 04 is in the background one, 52 the foreground.
cat > "$RTS/tests/04-pipe.sh" <<'EOF'
# TIER: static
yes | head -1 >/dev/null; echo "${PIPESTATUS[0]}" > "$RTS_RUN/pipe.cheap"
EOF
cat > "$RTS/tests/52-pipe.sh" <<'EOF'
# TIER: container
yes | head -1 >/dev/null; echo "${PIPESTATUS[0]}" > "$RTS_RUN/pipe.fg"
EOF
cat > "$RTS/tests/02-quick.sh" <<'EOF'
# TIER: static
printf 'PASS\t02-quick.sh\tfake:ran\n' >> "$CS193V_RESULTS"
EOF
# rts_run NAME group|runner SIG READY CMD [ALSO] -> $RTS/NAME/{status,out,log,tmp}
#   READY is the files that must exist before the signal goes, and they are also the processes
#   that must be gone when the runner is. ALSO is one more condition, run in $RTS/NAME.
rts_run() {
    local d="$RTS/$1" pid f ready
    rm -rf "$d"; mkdir -p "$d/tmp"; : > "$d/log"
    ready="cd '$d' && ${6:-:}"
    for f in $4 top.pid; do ready="$ready && [ -s '$f' ]"; done
    ( cd "$RTS/tests" || exit 1
      export RTS_RUN="$d" TMPDIR="$d/tmp" NO_COLOR=1 RTS_LOG="$d/log" RTS_WATCH="$4 ${RTS_LATER:-}"
      export RTS_SETTLE="${RTS_SETTLE:-0}" RTS_PIPE="${RTS_PIPE:-}"
      exec "$DO_PY" -c 'import os, signal, subprocess, sys
os.setpgid(0, 0)
for s in (signal.SIGINT, signal.SIGTERM):
    signal.signal(s, signal.SIG_IGN)
pid = os.fork()
if pid == 0:
    for s in (signal.SIGINT, signal.SIGTERM, signal.SIGPIPE, signal.SIGXFSZ):
        signal.signal(s, signal.SIG_DFL)
    if os.environ.get("RTS_PIPE") == "ignore":
        signal.signal(signal.SIGPIPE, signal.SIG_IGN)
    os.execv("/bin/bash", ["/bin/bash", "-c", sys.argv[2]])
open(os.path.join(os.environ["RTS_RUN"], "top.pid"), "w").write(str(pid))
st = os.waitpid(pid, 0)[1]
def gone(f):
    try:
        pids = open(os.path.join(os.environ["RTS_RUN"], f)).read().split()
    except OSError:
        return True
    return not any((lambda st: st and not st.startswith("Z"))(subprocess.run(
        ["ps", "-p", p, "-o", "state="], capture_output=True, text=True).stdout.strip()) for p in pids)
import time
end = time.time() + float(os.environ.get("RTS_SETTLE", "0"))
while time.time() < end and not all(gone(f) for f in os.environ["RTS_WATCH"].split()):
    time.sleep(0.05)
left, stray = [], []
for f in os.environ["RTS_WATCH"].split():
    try:
        pids = open(os.path.join(os.environ["RTS_RUN"], f)).read().split()
    except OSError:
        left.append(f + ":never-started"); continue
    alive = [p for p in pids if (lambda st: st and not st.startswith("Z"))(subprocess.run(
        ["ps", "-p", p, "-o", "state="], capture_output=True, text=True).stdout.strip())]
    stray += alive
    if alive:
        left.append(f.replace(".pid", "") + ":" + (alive[0] if len(pids) == 1 else "%d-of-%d" % (len(alive), len(pids))))
for p in stray:
    try:
        os.kill(int(p), signal.SIGKILL)
    except OSError:
        pass
torn = os.path.exists(os.path.join(os.environ["RTS_RUN"], "cheap.teardown"))
try:
    g = open(os.path.join(os.environ["RTS_RUN"], "cheap.pgid")).read().strip()
    group = "own" if g and int(g) != os.getpgid(0) else "the-runners"
except (OSError, ValueError):
    group = "unknown"
said = ("signal " + signal.Signals(os.WTERMSIG(st)).name) if os.WIFSIGNALED(st) else ("exit %d" % os.WEXITSTATUS(st))
open(sys.argv[1], "w").write("%s\nleft=%s\nteardown=%s\nlanegroup=%s\n" % (said, " ".join(left) or "none", "finished" if torn else "unfinished", group))' \
          "$d/status" "$5" ) > "$d/out" 2>&1 &
    pid=$!
    if wait_until 15 sh -c "$ready"; then
        case "$2" in
            none)   ;;
            group)  kill -s "$3" -- "-$pid" ;;
            # The runner itself, as `kill PID` reaches it, and then the command its foreground
            # suite is sitting in: bash defers a trap until the foreground child returns, so
            # without the second signal this would wait out that command's 30 seconds.
            runner) kill -s "$3" "$(cat "$d/top.pid")"; kill -s "$3" "$(cat "$d/pod.busy")" ;;
            # Everything in the runner's group bar the python watching it: what a KILL to that
            # group, `timeout -k` escalating, reaches.
            all)    kill -s "$3" "$(cat "$d/top.pid")" "$(cat "$d/pod.pid")" "$(cat "$d/pod.busy")" ;;
        esac
    fi
    wait_until 60 pid_is_gone "$pid" || kill -s KILL -- "-$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
}
rts_said() { sed -n "${2}p" "$RTS/$1/status" 2>/dev/null; }
# THE RUN DIRECTORY IS KEPT, and taken by the first later run whose `kill -0` finds its pid gone.
# Asserted per case: a runner that outlived its signal, or one that removed its own record, shows
# up here. Only for the cases where the runner IS the process the python started.
rts_rundir() { printf '%s/tmp/cs193v-runlog.%s' "$RTS/$1" "$(cat "$RTS/$1/top.pid" 2>/dev/null)"; }
rts_swept() {                         # rts_swept NAME -> asserts kept, then swept by the next run
    local dir; dir="$(rts_rundir "$1")"
    assert_ok "rtsig:$1-keeps-its-run-directory" test -d "$dir"
    ( cd "$RTS/tests" && TMPDIR="$RTS/$1/tmp" NO_COLOR=1 bash ./run-tests.sh -k 02-quick ) \
        > "$RTS/$1/sweep.out" 2>&1
    assert_fail "rtsig:$1-run-directory-is-swept-by-the-next-run" test -e "$dir"
}
RTS_BOTH='bash ./run-tests.sh -k 01-cheap -k 50-pod'
RTS_BOTH_READY='cheap.pid cheap.busy pod.pid pod.busy'

# A CTRL+C TO A SHELL RUNNING THE RUNNER and then something else, which is the whole of a loop.
rts_run loop group INT "$RTS_BOTH_READY" "$RTS_BOTH"'; echo "THE-CALLER-CARRIED-ON rc=$?" >> "$RTS_LOG"'
assert_eq       "rtsig:a-ctrl-c-stops-the-shell-that-ran-it-too" "" \
                "$(run_checker cat "$RTS/loop/log")"
assert_eq       "rtsig:that-shell-dies-of-sigint" "signal SIGINT" "$(rts_said loop 1)"
# ...because the runner itself does, which is the only thing a calling shell reads.
rts_run int group INT "$RTS_BOTH_READY" "exec $RTS_BOTH"
assert_eq       "rtsig:int-the-runner-dies-of-sigint" "signal SIGINT" "$(rts_said int 1)"
assert_eq       "rtsig:int-leaves-no-suite-running"   "left=none" "$(rts_said int 2)"
assert_eq       "rtsig:int-waits-for-the-lane-teardown" "teardown=finished" "$(rts_said int 3)"
rts_swept int
# ...and the same from `wait`, with the podman lane already done: its timing line is the runner's
# last word before it waits on the other lane.
rts_run wait group INT 'cheap.pid cheap.busy podquick.pid' \
        'exec bash ./run-tests.sh -k 01-cheap -k 51-podquick' "grep -q '^  [0-9.]*s\$' out"
assert_eq       "rtsig:int-in-wait-the-runner-dies-of-sigint" "signal SIGINT" "$(rts_said wait 1)"
assert_eq       "rtsig:int-in-wait-leaves-no-suite-running"   "left=none" "$(rts_said wait 2)"
assert_eq       "rtsig:int-in-wait-waits-for-the-lane-teardown" "teardown=finished" \
                "$(rts_said wait 3)"
rts_swept wait
# AND IT CLEANS UP BEFORE IT RE-RAISES, read off the arm because no case here can see the order.
# Measured on bash 3.2: after a `kill -s INT $$` inside its own INT trap, bash finishes the trap
# first when the trap was entered from a `$( )` or a `wait`, and dies on the spot when it was
# entered from a plain foreground command. Every moment the runner has a lane to take down it is
# in one of the first two, so the two orders behave alike today -- until a plain command lands
# there, or a bash acts on the signal at once, and then the lane is left running.
assert_match    "rtsig:the-int-arm-cleans-up-before-it-re-raises" '^cleanup;.*kill -s INT \$\$$' \
                "$(sed -n "s/^trap '\(.*\)' INT\$/\1/p" "$TESTS_DIR/run-tests.sh")"
rts_run term runner TERM "$RTS_BOTH_READY" "exec $RTS_BOTH"
assert_eq       "rtsig:term-the-runner-exits-143"     "exit 143" "$(rts_said term 1)"
assert_eq       "rtsig:term-leaves-no-suite-running"  "left=none" "$(rts_said term 2)"
assert_eq       "rtsig:term-waits-for-the-lane-teardown" "teardown=finished" "$(rts_said term 3)"
rts_swept term

# ─── ...and the lane is a process group of its own, signalled and waited on whole (#463) ─
# A TERM TO THE RUNNER'S WHOLE GROUP, which is what a CI timeout sends. With the lane in that group
# the TERM killed the lane's own shells as well, orphaning the suite they were running before
# cleanup could find it, and the runner exited 143 with that suite still in its EXIT trap --
# measured, 5 runs of 5. In a group of its own, the lane is left to cleanup.
rts_run groupterm group TERM "$RTS_BOTH_READY" "exec $RTS_BOTH"
assert_eq       "rtsig:a-group-term-the-runner-exits-143" "exit 143" "$(rts_said groupterm 1)"
assert_eq       "rtsig:a-group-term-leaves-no-suite-running" "left=none" "$(rts_said groupterm 2)"
assert_eq       "rtsig:a-group-term-waits-for-the-lane-teardown" "teardown=finished" \
                "$(rts_said groupterm 3)"
assert_eq       "rtsig:the-background-lane-is-a-group-of-its-own" "lanegroup=own" \
                "$(rts_said groupterm 4)"
# AND A SUITE THAT IS FORKING WHEN IT LANDS. One signal to the group reaches every member at once,
# where a walk of the tree signalled a snapshot and missed whatever was forked during it -- and
# the one fork a group kill can miss is still in the group, so the runner waits that one out.
rts_run forkrace group INT 'forker.pid forker.busy forked.list pod.pid pod.busy' \
        'exec bash ./run-tests.sh -k 03-forker -k 50-pod'
assert_eq       "rtsig:a-forking-suite-is-stopped-whole" "left=none" "$(rts_said forkrace 2)"
assert_eq       "rtsig:a-forking-suite-the-runner-dies-of-sigint" "signal SIGINT" \
                "$(rts_said forkrace 1)"
# A MEMBER THAT MISSED THE TERM AND WHOSE PARENT IS GONE, made on purpose by 05-leaver: the runner
# sends it the TERM rather than waiting out its 90 seconds, and returns with nothing left. RTS_LATER
# is the pid file that only exists once the signal has gone, watched but not waited for.
RTS_LATER=left.pid rts_run orphan group INT 'leaver.pid leaver.busy pod.pid pod.busy' \
        'exec bash ./run-tests.sh -k 05-leaver -k 50-pod'
assert_eq       "rtsig:what-a-suite-leaves-behind-is-signalled-too" "left=none" "$(rts_said orphan 2)"
assert_eq       "rtsig:and-that-runner-still-dies-of-sigint" "signal SIGINT" "$(rts_said orphan 1)"
# A RUNNER KILLED OUTRIGHT, with its foreground lane. In a session of its own the lane is out of
# reach of that KILL, where it used to die with everything else; it has to notice it is alone, and
# tear down rather than run on. Given 10 seconds to, against its watch's one-second tick and the
# second its suite's teardown takes -- a ceiling, not a wait.
RTS_SETTLE=10 rts_run killed all KILL "$RTS_BOTH_READY" "exec $RTS_BOTH"
assert_eq       "rtsig:a-killed-runner-leaves-no-suite-running" "left=none" "$(rts_said killed 2)"
assert_eq       "rtsig:a-killed-runner-still-gets-the-lane-torn-down" "teardown=finished" \
                "$(rts_said killed 3)"
# WHAT LEFT THE LANE'S GROUP IS STILL THE LANE'S. 06-outsider's busy command is in a session of its
# own, out of reach of the group's TERM, as a pty child is; the runner finds it as a descendant
# before the kill and signals and waits on it by pid, as the walk this replaced did for everything.
rts_run outsider group INT 'outer.pid outsider.pid pod.pid pod.busy' \
        'exec bash ./run-tests.sh -k 06-outsider -k 50-pod'
assert_eq       "rtsig:a-lane-command-in-its-own-session-is-stopped-too" "left=none" \
                "$(rts_said outsider 2)"
# AND THE LANE RUNS WITH A SHELL'S DISPOSITIONS, not python's: the helper that makes its session
# is CPython, which ignores SIGPIPE at startup, and an ignore survives exec. A pipe into `head`
# then ends in "Broken pipe" and 1 instead of SIGPIPE and 141 -- measured -- in every suite of the
# lane. Default whatever the runner had, the way ptyrun's child gets a default SIGHUP: so the
# runner is handed an IGNORED SIGPIPE here, which the foreground lane keeps -- the proof that the
# arrangement took -- and the background lane must not. A run to the end, so no lane may be
# recorded as having died either.
RTS_PIPE=ignore rts_run pipe none - 'podquick.pid' 'exec bash ./run-tests.sh -k 04-pipe -k 52-pipe -k 51-podquick'
assert_eq       "rtsig:the-runner-was-handed-an-ignored-sigpipe" "1" "$(cat "$RTS/pipe/pipe.fg" 2>/dev/null)"
assert_eq       "rtsig:the-background-lane-gets-a-shells-sigpipe-anyway" "141" \
                "$(cat "$RTS/pipe/pipe.cheap" 2>/dev/null)"
assert_eq       "rtsig:a-run-to-the-end-ends-0" "exit 0" "$(rts_said pipe 1)"
assert_not_contains "rtsig:and-records-no-lane-as-having-died" "SUITES THAT DIED" "$(run_checker cat "$RTS/pipe/out")"

# ─── telling this run's podman images from a colleague's (#199) ────────────────
# THE INSTRUMENT THE INSTALL TIER'S THREE HOST CANARIES ARE READ THROUGH. They used to cksum the
# whole of `podman images`, which is machine-global: a colleague's `./cs193v --rebuild` landing
# inside the 575 s fedora-e2e window added a line and reddened a case that behaved perfectly
# (#199 measured exactly that on main). CS193V_INSTANCE suffixes the container, the image tag and
# the volumes; it cannot suffix the LIST.
#
# So the filters below place each row, and a broken filter looks exactly like a clean run: it
# drops everything, before and after come back equally empty, and the canary passes forever. That
# is why this is checked here rather than trusted -- the same reasoning as
# live:a-neighbours-throwaway-is-not-counted (#74), and the same two arms. Dropping a neighbour's
# row is only half the property; the other half is that a leak-shaped row is still KEPT, which is
# the detection the canaries exist for.
#
# IN THE UNIT TIER, AGAINST SYNTHETIC ROWS, so it needs no podman, no second checkout and no
# second developer -- #199's failure was a race between two people and this turns it into a
# fixture. The rows are the real shapes, taken from a 66-row listing on a machine with nine
# instances on it.
#
# THE INSTANCE IS FORCED, NOT INHERITED, for the reason 16-args-parse.sh:328 gives about the
# rewrite it tests: with CS193V_INSTANCE unset -- a TA's machine -- an assertion written against
# whatever the environment happens to hold would hold while saying nothing at all.
IMGS_IN='localhost/cs193v:local 02e6aaaa
localhost/cs193v:local-dev3 e6ba6666
localhost/cs193v:local-other ffff1111
localhost/cs193v:local-htiek 1111aaaa
localhost/cs193v:local-htiek-dev3 2222bbbb
localhost/cs193v-fixture-machine:local-dev3 77b77777 cs193v-dev3
localhost/cs193v-fixture-fedora:local-other cccc2222 cs193v-other
localhost/cs193v-fixture-machine:local-newperson bbbb3333 cs193v-newperson
localhost/cs193v-fixture-fedora:local-dev3-nested 77779999
localhost/cs193v-installer-scratch:latest 11118888
registry.fedoraproject.org/fedora:<none> 76a1aaaa
docker.io/library/node:22 abcdbbbb
<none>:<none> dddd4444
<none>:<none> eeee5555 cs193v-other'

hi()  { printf '%s\n' "$IMGS_IN" | host_image_rows "$1" | LC_ALL=C sort; }
# -qxF: a row is a whole line, and the refs are full of regex metacharacters.
kept() { printf '%s\n' "$1" | grep -qxF "$2" && printf 'kept' || printf 'dropped'; }

img3="$(hi dev3)"

# THE WHOLE SET AT ONCE, which is the "and nothing else" half: a rule that started keeping a
# tenth row would pass every targeted assertion below and fail here.
assert_eq "imgfilt:keeps-exactly-the-rows-that-could-be-ours" \
"docker.io/library/node:22 abcdbbbb
localhost/cs193v-fixture-fedora:local-dev3-nested 77779999
localhost/cs193v-fixture-machine:local-dev3 77b77777 cs193v-dev3
localhost/cs193v-installer-scratch:latest 11118888
localhost/cs193v:local 02e6aaaa
localhost/cs193v:local-dev3 e6ba6666
registry.fedoraproject.org/fedora:<none> 76a1aaaa" "$img3"

# ─── the rows that are not this run's business ─────────────────────────────────
assert_eq "imgfilt:a-neighbours-dev-image-is-dropped" "dropped" \
          "$(kept "$img3" 'localhost/cs193v:local-other ffff1111')"
# BY LABEL, not by tag. fixture_build stamps cs193v.test=$NAME on every fixture image
# (lib/sandbox.sh:465), so this needs no guess about how a colleague spells their instance.
assert_eq "imgfilt:a-neighbours-fixture-image-is-dropped-by-label" "dropped" \
          "$(kept "$img3" 'localhost/cs193v-fixture-fedora:local-other cccc2222 cs193v-other')"
assert_eq "imgfilt:a-brand-new-colleagues-first-build-is-dropped" "dropped" \
          "$(kept "$img3" 'localhost/cs193v-fixture-machine:local-newperson bbbb3333 cs193v-newperson')"
# A layer with no repository AND no tag is the byproduct of any concurrent build and names
# nothing that could be attributed to anybody.
assert_eq "imgfilt:a-dangling-layer-is-dropped" "dropped" \
          "$(kept "$img3" '<none>:<none> dddd4444')"

# ─── and the rows a leak would arrive as, which have to survive ────────────────
# THE ONE THAT MATTERS MOST. The nested build tags localhost/cs193v:local, bare and unsuffixed
# (lib/sandbox.sh:669) -- the shared dev image. An escape overwrites it, so the row has to be
# kept AND has to carry its ID, or the overwrite is invisible.
assert_eq "imgfilt:the-shared-dev-image-IS-kept" "kept" \
          "$(kept "$img3" 'localhost/cs193v:local 02e6aaaa')"
assert_eq "imgfilt:our-own-dev-image-IS-kept" "kept" \
          "$(kept "$img3" 'localhost/cs193v:local-dev3 e6ba6666')"
assert_eq "imgfilt:an-unexpected-local-tag-IS-kept" "kept" \
          "$(kept "$img3" 'localhost/cs193v-installer-scratch:latest 11118888')"
# UNLABELLED, and fixture-SHAPED: without the label rule this reads as an instance called
# "dev3-nested" and is thrown away. It is the hole a tag-only filter cannot close.
assert_eq "imgfilt:a-stray-fixture-tag-of-ours-IS-kept" "kept" \
          "$(kept "$img3" 'localhost/cs193v-fixture-fedora:local-dev3-nested 77779999')"
# A digest-pinned FROM records no tag, so THIS is how a base image pulled onto the host would
# show up. Dropping every untagged row would take it with the dangling layers.
assert_eq "imgfilt:a-pinned-base-pull-IS-kept" "kept" \
          "$(kept "$img3" 'registry.fedoraproject.org/fedora:<none> 76a1aaaa')"
assert_eq "imgfilt:a-new-registry-image-IS-kept" "kept" \
          "$(kept "$img3" 'docker.io/library/node:22 abcdbbbb')"

# ─── an instance is a whole tag, not a prefix ──────────────────────────────────
# local-htiek is a prefix of local-htiek-dev3 and both are real instances on the machine this
# was measured on. A prefix test adopts a colleague's image as our own in one direction and
# discards our own in the other, and either way the canary stops meaning what it says.
imgh="$(hi htiek)"
assert_eq "imgfilt:our-own-exact-instance-IS-kept" "kept" \
          "$(kept "$imgh" 'localhost/cs193v:local-htiek 1111aaaa')"
assert_eq "imgfilt:a-longer-instance-is-not-a-prefix-match" "dropped" \
          "$(kept "$imgh" 'localhost/cs193v:local-htiek-dev3 2222bbbb')"

# ─── the same question for volumes, which cannot be labelled ───────────────────
# The launcher creates them implicitly with `-v name:path`, so there is no flag of ours to hang a
# label on -- 80-launcher-live.sh:959 records the same constraint. The names are known, so
# a name is placed by the instance sitting between the family prefix and one of them.
VOLS_IN='cs193v-claude
cs193v-claude-json
cs193v-git
cs193v-dev3-claude
cs193v-dev3-claude-json
cs193v-dev3-playwright
cs193v-other-claude
cs193v-other-claude-json
cs193v-other-cloudflare
cs193v-newperson-git
cs193v-htiek-claude
cs193v-htiek-dev3-claude
cs193v-weird
some-unrelated-project-cache'

hv() { printf '%s\n' "$VOLS_IN" | host_volume_rows "$1" | LC_ALL=C sort; }
vol3="$(hv dev3)"

assert_eq "volfilt:keeps-exactly-the-volumes-that-could-be-ours" \
"cs193v-claude
cs193v-claude-json
cs193v-dev3-claude
cs193v-dev3-claude-json
cs193v-dev3-playwright
cs193v-git
cs193v-weird
some-unrelated-project-cache" "$vol3"

assert_eq "volfilt:a-neighbours-volume-is-dropped"      "dropped" "$(kept "$vol3" 'cs193v-other-claude')"
assert_eq "volfilt:a-neighbours-two-word-volume-is-dropped" "dropped" "$(kept "$vol3" 'cs193v-other-claude-json')"
assert_eq "volfilt:a-brand-new-colleagues-volume-is-dropped" "dropped" "$(kept "$vol3" 'cs193v-newperson-git')"
# THE BARE FAMILY IS KEPT, and that is the leak target rather than an oversight: the launcher
# inside the fixture is running with no instance set, so an escape creates cs193v-claude.
assert_eq "volfilt:the-shared-bare-family-IS-kept"      "kept" "$(kept "$vol3" 'cs193v-claude')"
assert_eq "volfilt:a-bare-two-word-volume-IS-kept"      "kept" "$(kept "$vol3" 'cs193v-claude-json')"
assert_eq "volfilt:our-own-volume-IS-kept"              "kept" "$(kept "$vol3" 'cs193v-dev3-claude')"
# In the family but not one of the known names, so there is no instance to read out of it and nothing
# to attribute it to a colleague. A leak is exactly what that would be.
assert_eq "volfilt:an-unexpected-family-volume-IS-kept" "kept" "$(kept "$vol3" 'cs193v-weird')"
assert_eq "volfilt:a-volume-outside-the-family-IS-kept" "kept" "$(kept "$vol3" 'some-unrelated-project-cache')"

volh="$(hv htiek)"
assert_eq "volfilt:our-own-exact-instance-IS-kept"        "kept"    "$(kept "$volh" 'cs193v-htiek-claude')"
assert_eq "volfilt:a-longer-instance-is-not-a-prefix-match" "dropped" "$(kept "$volh" 'cs193v-htiek-dev3-claude')"

# ─── and with no instance set at all, which is what a TA's machine runs ────────
# The suffix is empty for everyone who has not exported CS193V_INSTANCE, and then OUR image is
# the bare localhost/cs193v:local that every suffixed row is a colleague's. Worth its own arm
# because it inverts the rule the arms above exercise: the row kept there by having our suffix
# is kept here by having NO suffix, and a filter that special-cased the empty string wrongly
# would pass everything above and drop this developer's only image.
img0="$(hi '')"
assert_eq "imgfilt:with-no-instance-keeps-exactly-the-bare-rows" \
"docker.io/library/node:22 abcdbbbb
localhost/cs193v-fixture-fedora:local-dev3-nested 77779999
localhost/cs193v-installer-scratch:latest 11118888
localhost/cs193v:local 02e6aaaa
registry.fedoraproject.org/fedora:<none> 76a1aaaa" "$img0"
assert_eq "imgfilt:with-no-instance-the-bare-dev-image-IS-ours" "kept" \
          "$(kept "$img0" 'localhost/cs193v:local 02e6aaaa')"
assert_eq "imgfilt:with-no-instance-every-suffixed-image-is-a-colleagues" "dropped" \
          "$(kept "$img0" 'localhost/cs193v:local-dev3 e6ba6666')"

vol0="$(hv '')"
assert_eq "volfilt:with-no-instance-keeps-exactly-the-bare-names" \
"cs193v-claude
cs193v-claude-json
cs193v-git
cs193v-weird
some-unrelated-project-cache" "$vol0"
assert_eq "volfilt:with-no-instance-the-bare-family-IS-ours" "kept" \
          "$(kept "$vol0" 'cs193v-claude')"
assert_eq "volfilt:with-no-instance-a-suffixed-volume-is-a-colleagues" "dropped" \
          "$(kept "$vol0" 'cs193v-dev3-claude')"

# ─── counting OCCURRENCES rather than ROWS (#207) ──────────────────────────────
# lib/setup-git-shim.sh's sg_times and its two assertion wrappers, one property at a time.
#
# WHY THE UNIT TESTS AND NOT JUST THE CALL SITES. Every assertion #207 converted was already
# GREEN -- the row count and the occurrence count agree on every transcript setup-git produces
# today, which is the whole reason the issue calls them latent rather than live. So converting
# them proves nothing on its own: the suite is exactly as green afterwards as before, and a
# helper that silently answered `grep -c` would ship green too. What the fix is worth is what it
# does to input the real script does not currently produce, and that is only assertable here.
#
# So each case below pins the DIFFERENCE rather than the answer, and every fixture is one of the
# edits #207 names as the thing that would break a call site quietly.
#
# A SUBSHELL WITH pass AND fail REPLACED, which is the one part that is not the mf() precedent
# above. `fail` writes to $CS193V_RESULTS, and run-tests.sh counts the summary from that file --
# so a `$( )` around an assertion that is SUPPOSED to fail still reddens the run proving it
# correct. Overriding both inside the subshell turns the verdict into a value instead.
sgp() {                               # sgp FN ARGS... -> the FN's value, or PASS / "FAIL: detail"
    ( set -u
      # shellcheck source=lib/setup-git-shim.sh
      . "$TESTS_DIR/lib/setup-git-shim.sh"
      # Read by sg_phrase in the sourced lib, which shellcheck cannot follow from here.
      # shellcheck disable=SC2034
      SGM="$PRIVATE/files/setup-git-messages.txt"
      pass() { printf 'PASS'; }
      fail() { printf 'FAIL: %s' "${2:-}"; }
      "$@" )
}

# 1. TWO GLYPHS ON ONE ROW, which is `:93` after somebody reformats the meter. The row count and
#    the occurrence count disagree here and nowhere in a real transcript, so this fixture is the
#    only place the conversion can be shown to have done anything.
sgt_rows="$(printf '  \342\234\223  git clone  \342\234\223  git pull\n  \342\234\223  git push\n')"
assert_eq "sgtimes:counts-two-glyphs-on-one-row-as-two" "3" "$(sgp sg_times '✓' "$sgt_rows")"
assert_eq "sgtimes:and-grep-c-would-have-said-two"      "2" \
          "$(printf '%s' "$sgt_rows" | LC_ALL=C grep -c '✓' || true)"

# 2. COLOUR WHERE THE ASTERISKS WERE. emph_stream injects it at every `*` boundary, so a needle
#    reaching one character past the emphasis matches nothing in the raw bytes. sg_plain is what
#    takes it back off, and doing that INSIDE the helper is what stops the next call site from
#    quoting a fragment chosen to dodge an escape sequence.
sgt_emph="$(printf 'ask: \033[36mWhat is your full name?\033[0m yes\nask: \033[36mWhat is your full name?\033[0m no\n')"
assert_eq "sgtimes:sees-through-the-emphasis-colour" "2" \
          "$(sgp sg_times 'ask: What is your full name? ' "$sgt_emph")"
assert_eq "sgtimes:and-the-raw-bytes-would-have-said-zero" "0" \
          "$(printf '%s' "$sgt_emph" | LC_ALL=C grep -c 'ask: What is your full name? ' || true)"

# 3. ONE NON-UTF-8 BYTE, and it does not have to be near the needle. `-oF` under `LC_ALL=C` reads
#    it as two bytes that are not the needle and counts around it; a bare `grep -c` does not, and
#    HOW it fails to is the one thing in this block that is not the same on both platforms:
#
#      BSD grep, ambient locale   0  -- the line will not decode, so the whole LINE is abandoned,
#                                       and sg_plain has already made the transcript exactly one
#                                       line, so a single stray byte anywhere zeroes the count.
#      GNU grep 3.12 / busybox    1  -- decodes past the bad byte and matches, then answers the
#                                       ROW count, which is #207's original complaint.
#
#    So the assertion is that the bare spelling does not answer 2, which is the portable half and
#    the half worth having: 0 and 1 are different bugs and neither is the occurrence count. The
#    number itself is RECORDED rather than asserted, for record()'s own reason -- it is a property
#    of the host's grep, not of this tree, and no fixed expectation survives both platforms. An
#    earlier draft asserted the 0, was verified on macOS only, and went red on Linux at #213.
sgt_bad="$(printf 'x\303\050y tick \342\234\223 zz \342\234\223 end\n')"
assert_eq "sgtimes:a-stray-byte-does-not-zero-the-count" "2" "$(sgp sg_times '✓' "$sgt_bad")"
sgt_ambient="$(printf '%s' "$sgt_bad" | grep -c '✓' || true)"
#    AND THAT IT ANSWERED A NUMBER AT ALL, because `|| true` on the line above turns a grep that
#    died into the empty string, and "" is not 2 either -- the vacuous pass this suite's own
#    header refuses to accept from any other check here.
assert_match "sgtimes:and-the-ambient-locale-did-answer-a-number" '^[0-9][0-9]*$' "$sgt_ambient"
assert_ne "sgtimes:and-the-ambient-locale-would-not-have-said-two" "2" "$sgt_ambient"
record    "sgtimes:ambient-locale-count" "$sgt_ambient"

# 4. -F AND NOT -E. `What is your SUNetID (e.g. htiek, szum)?` read as an ERE has its trailing `?`
#    make the parenthetical OPTIONAL, so the bare stem matches too and a decoy row scores. The
#    needle comes from the catalogue rather than being quoted, which is the point: nobody
#    choosing a key gets to audit it for regex metacharacters first.
#
#    AND THE DECOY TRANSCRIPT IS BUILT FROM THE CATALOGUE TOO, which it was not: the three rows
#    below used to carry a typed copy of prompt.sunetid, so rewording that prompt left the needle
#    and the haystack disagreeing and this case went red for a change that was not a regression.
#    Reworded, the ERE hazard travels with the prose, so the oracle at the bottom of this case is
#    what says whether this fixture is still exercising the bug, and it reads the same string.
#
#    THE EMPHASIS MARKUP COMES OFF, and that is not tidying. The catalogue writes this prompt as
#    `*What is your SUNetID (e.g. htiek, szum)?*`: emph_stream CONSUMES every `*` into a colour
#    sequence and sg_plain strips the colour back off, so a literal asterisk is a byte no student
#    can see and no transcript can carry -- a transcript-shaped decoy has no business holding one.
#    It is also not a valid ERE. A LEADING `*` is a repetition operator with nothing to repeat, so
#    grep REFUSED the pattern rather than over-matching, and the oracle below scored the refusal
#    as 0. That was #260. do_tr -d '*' is how sg_phrase strips it inside the shim and how
#    20-messages.sh strips it at a suite's top level.
# NAMED HERE, not borrowed from sgp's subshell: that copy is set INSIDE the subshell, where the
# shim's sg_phrase reads it, and is gone by the time this line runs.
sgt_prompt="$(msg_text prompt.sunetid "$PRIVATE/files/setup-git-messages.txt" | do_tr -d '*')"
sgt_decoy="$(printf 'a %s jdoe\nb %s jdoe\nc %s somewhere else\n' \
                    "$sgt_prompt" "$sgt_prompt" "${sgt_prompt%% (*}")"
assert_eq "sgtimes:the-needle-is-a-literal-not-a-pattern" "PASS" \
          "$(sgp sg_says_times probe 2 prompt.sunetid "$sgt_decoy")"
# THE NEGATIVE ARM, because "it passed" is also what a helper that never counted anything would
# report if the expectation happened to match. 3 is the answer the ERE spelling gives today, so
# this is the one wrong number worth naming.
assert_contains "sgtimes:and-scoring-it-three-would-have-failed" "actual:   2" \
          "$(sgp sg_says_times probe 3 prompt.sunetid "$sgt_decoy")"
#    AND THE ORACLE PINS THE DIFFERENCE RATHER THAN THE NUMBER, which is this block's own header
#    applied to its last case, and what #260 cost. Two decisions, both measured:
#
#      GREP'S STATUS IS ASKED FOR, BY NAME. `|| true` turns a grep that REFUSED THE PATTERN into
#      the empty string, which `grep -c .` then scores 0 -- so the `= 3` spelling this replaces
#      reddened with `actual: 0` and read as "the over-count stopped happening" when the truth
#      was "no search ran". Nothing about the COUNT can tell those two apart: measured over six
#      plausible rewordings, the two spellings disagree on the REFUSED pattern as well as on the
#      over-matching one. The rc can -- 2 is a pattern grep would not compile, 0 and 1 are both
#      a search that happened.
#
#      AND THE COUNT IS COMPARED WITH THE LITERAL ONE, not with 3. The prose is free text: a
#      reword that drops the trailing `?`, or appends a `+`, leaves this fixture still telling -F
#      from -E -- 0 against 2, measured -- and has broken nothing, yet `= 3` reddens it. That is
#      msg_text's "punishing the wrong change" one level down, and it is the same mistake as
#      quoting the prose, made about the prose's SHAPE instead of its words. WHICH wrong answer
#      -E gives is a property of the day's prose and of the host's grep rather than of this tree,
#      so it is RECORDED, for the reason case 3 above records its own count.
sgt_ere_rc=0
printf '%s' "$sgt_decoy" | LC_ALL=C grep -oE "$sgt_prompt" >/dev/null 2>&1 || sgt_ere_rc=$?
assert_ne "sgtimes:the-catalogue-prose-still-compiles-as-a-pattern" "2" "$sgt_ere_rc"
# BOTH SPELLINGS SIDE BY SIDE, and the literal one computed here rather than read off sg_times:
# an oracle that asked the helper under test would agree with it however that helper broke.
sgt_ere="$(printf '%s' "$sgt_decoy" | LC_ALL=C grep -oE "$sgt_prompt" 2>/dev/null \
           | LC_ALL=C grep -c . || true)"
sgt_lit="$(printf '%s' "$sgt_decoy" | LC_ALL=C grep -oF -- "$sgt_prompt" \
           | LC_ALL=C grep -c . || true)"
record    "sgtimes:ere-count" "$sgt_ere"
assert_ne "sgtimes:and-a-pattern-would-not-have-agreed" "$sgt_lit" "$sgt_ere"

# 5. NO PADDING ON THE NUMBER, which is why this is `grep -c .` and not `wc -l`. BSD wc pads to a
#    column, which is why the two call sites this replaced carried a `do_tr -d ' '`. TWO
#    DIGITS deliberately: the pad width changes with the count, so a one-digit fixture would pass
#    against a `wc` spelling that a twelve-row assertion still failed on.
sgt_twelve="$(printf '\342\234\223%.0s' 1 2 3 4 5 6 7 8 9 10 11 12)"
assert_eq "sgtimes:a-two-digit-count-carries-no-padding" "12" "$(sgp sg_times '✓' "$sgt_twelve")"

# 6. AN EMPTY NEEDLE ANSWERS THE SENTINEL, NOT ZERO. `grep -oF ''` against sg_plain's single line
#    emits one empty line, which `grep -c .` scores 0 -- so an assertion expecting 0 would pass
#    with no search having happened. That is #79's vacuous pass in a new place, so it gets #79's
#    answer: the failure travels in the value, and _checker_ok fails on it at the call site.
#
#    ASSERTED THROUGH A MAPPING RATHER THAN WITH assert_contains, and that is the mechanism
#    working rather than a way around it: _checker_ok scans the HAYSTACK as well as the needle, so
#    an assertion handed a sentinel-bearing value fails whatever it was asked. Naming the sentinel
#    is the only way to ask "did it answer that?" without being answered by the guard itself.
saw_sentinel() {                      # saw_sentinel VALUE -> sentinel, or VALUE unchanged
    case "$1" in *"$CHECKER_DIED"*) printf 'sentinel' ;; *) printf '%s' "$1" ;; esac
}
assert_eq "sgtimes:an-empty-needle-does-not-answer-zero" "sentinel" \
          "$(saw_sentinel "$(sgp sg_times '' "$sgt_rows")")"
assert_eq "sgtimes:and-the-assertion-refuses-it" "sentinel" \
          "$(saw_sentinel "$(sgp sg_has_times probe 0 '' "$sgt_rows")")"

# 7. AN UNKNOWN KEY FAILS LOUDLY, the guard sg_says already carries. A key that resolves to
#    nothing would otherwise count occurrences of nothing and answer 0.
#
#    IT IS sg_says' GUARD AND IT HAS sg_says' HOLE, which is worth knowing rather than widening
#    here: msg_text truncates a message at its first `{{`, so token.more-characters resolves to
#    `...` -- not empty, so the guard passes it. Harmless for a COUNTING helper in a way it is not
#    for sg_says: a `...` needle scores a large number and goes red, where a substring check would
#    have passed vacuously.
assert_contains "sgtimes:an-unknown-key-fails-loudly" "no literal prose" \
                "$(sgp sg_says_times probe 1 no.such.key "$sgt_decoy")"

# 8. AND NOT FOR A PROMPT THE SCRIPT REDRAWS, which is the trap this helper sets for whoever
#    reads its name next to sg_asks'. read_secret rewrites its tally with \r after every
#    keystroke, so sg_plain -- which strips \r and keeps every state it separated -- counts the
#    STATES. On a real transcript that is 94 where the answer is 1. sg_asks is the reader for
#    that shape, and this pins the difference so nobody deletes the warning as redundant.
sgt_redraw="$(printf 'Your token: \rYour token: \342\200\242\rYour token: \342\200\242\342\200\242\n')"
assert_eq "sgtimes:counts-states-on-a-redrawn-prompt" "3" \
          "$(sgp sg_times 'Your token:' "$sgt_redraw")"
assert_eq "sgtimes:sg_asks-is-the-reader-for-that-shape" "1" \
          "$(sgp sg_asks "$sgt_redraw" 'Your token:')"
