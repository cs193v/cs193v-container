#!/usr/bin/env bash
# TIER: static
#
# VERIFICATION.md §A.1, plus the invariants the repo documents in prose but nothing
# enforces. No podman, no image, no network.
#
# Three §A.1 checks are corrected here rather than copied:
#   * the .gitignore greps need -F. `grep -x 'projects/*'` treats * as a BRE quantifier,
#     so it matches "projects", "projects/", "projects//" — never the literal line, and
#     the check silently never fired.
#   * the messages cross-reference needs LC_ALL=C. Under en_US.UTF-8, sort and comm
#     disagree about punctuation and comm aborts with "file 1 is not in sorted order".
#   * the ban-list greps must strip comments first, or the scripts' own documentation of
#     the ban matches itself.

set -u
. "$(dirname -- "$0")/lib/assert.sh"

cd "$REPO" || exit 1

# ABOVE THE FIRST CHECK THAT USES IT, which is syntax:shortlink in the section after next. Twelve
# checks in this file derive an answer from python3, and two of them -- syntax:shortlink and
# claude:managed-settings-is-valid-json -- are assert_oks, so their whole verdict IS the
# interpreter's exit status. Measured (#79): an interpreter that prints something else and exits 0
# passes both while compiling and parsing nothing. The other ten answer with a sentinel and fail
# on it, which is why the file cannot go green either way -- but a pass that measured nothing is
# still a pass that measured nothing.
require_python3

# ─── every shell file the host runs, derived once ──────────────────────────────
# FOUR RULES SHARE THIS LIST, and that is the point of #158. Each of them used to NAME its files,
# and each named a different subset of the same tree: shellcheck reached 28 of the 45, `bash -n`
# reached 5, the bash-4 ban missed all seven extensionless fakes, and exec: named two of them.
# A file left out of any one of those is silently exempt from the rule it is meant to obey --
# which is what lib/shared.sh:21-28 records, what #115 and #125 each paid for once, and what
# happened twice more while #158 sat open: #164 needed 60-container.sh linted and answered the
# way #115 and #125 had, by adding one more name, while 13-term-class.sh arrived carrying none.
# Seventeen unlinted before, seventeen after -- a different seventeen.
#
# EXEMPT BY NAME, NOT BY THE GLOB'S REACH. That is the whole difference from the expression this
# started as, and every clause is a hole that was measured in it:
#   * tmux-harness/       vendored from the multiplexer prototype and meant to stay diffable
#                         against it, so local style fixes would cost more than they buy. Its
#                         host-side driver, 65-tmux.sh, is ours and is IN.
#   * fixtures/           data: .c fakes, Containerfiles, expected-output files. It was already
#                         outside a top-level glob -- but by accident rather than by decision.
#   * *.py                syntax:python above. shellcheck asked to read python reports a syntax
#                         error on the first line it does not understand.
#   * *.pyc, __pycache__  not source. Kept even though syntax:python no longer creates any, so
#                         this list does not depend on that fix staying made.
#   * *.pl                syntax:perl below, for the same reason as *.py. lib/vm-fake.pl is perl
#                         because a shell cannot see a signal disposition it inherited (#495).
#   * *.md                not shell.
#
# A GLOB PLUS A SHEBANG TEST WAS THE FIRST TRY AND IT LEAKED FOUR WAYS, all measured: a future
# tests/lib/shim/ was SILENTLY invisible (awk handed a directory exits 0 saying nothing, so its
# contents would simply not appear), `#!/bin/bash -e` did not match a `sh$` test, a top-level
# extensionless command was in neither arm, and fixtures/ was exempt only because the glob did
# not reach it. Inclusive-by-default with named exemptions inverts all four: a new file of any
# name, extension, shebang or depth is IN unless this list says otherwise.
#
# WHICH MEANS A NEW DATA FILE DROPPED IN HERE GOES RED rather than being quietly linted as shell.
# That is the intended trade -- data belongs in fixtures/ -- and the answer is to name it above.
# AN ARRAY, ONE PATH PER ELEMENT (#436). This was a space-joined string, so a checkout whose path
# held a space handed shellcheck, the exec check and the waits rule two halves of every path, and a
# tripwire here counted words to catch a FILE name with a space -- which an array holds too.
testfiles=()
while IFS= read -r f; do
    [ -n "$f" ] && testfiles+=("$f")
done <<TESTFILES
$(find -L "$PRIVATE/tests" -type f \
       ! -path '*/tmux-harness/*' ! -path '*/fixtures/*' \
       ! -name '*.md' ! -name '*.py' ! -name '*.pyc' ! -path '*/__pycache__/*' \
       ! -name '*.pl' \
  | LC_ALL=C sort)
TESTFILES
record "tests:shell-files-found" "${#testfiles[@]}"

# ASSERTED BEFORE ANY RULE READS IT, by the rule the socket cross-check states at :316: a set
# that came back empty makes every check below it pass having measured nothing.
#
# AND NOT BY COUNTING, which is the part worth being careful about here. "Not empty" is satisfied
# by 38 of the 45, and a number to compare against is a number to bump. These three are the three
# SHAPES the four old lists reached separately -- a top-level .sh, a lib with no shebang at all,
# and an extensionless command -- so one of them dropping out is precisely the failure a narrowed
# find produces, and a probe cannot go stale the way a count does.
for probe in 10-static.sh lib/assert.sh lib/podman-fake; do
    if printf '%s\n' ${testfiles[@]+"${testfiles[@]}"} | grep -qxF -- "$PRIVATE/tests/$probe"; then
        pass "tests:the-file-list-reaches-$probe"
    else
        fail "tests:the-file-list-reaches-$probe" \
             "$probe is not in the derived list -- the find above has stopped reaching it"
    fi
done

# ─── syntax ────────────────────────────────────────────────────────────────────
assert_ok  "syntax:cs193v"            bash -n cs193v
assert_ok  "syntax:bootstrap"         bash -n "$PRIVATE/install-cs193v.sh"
assert_ok  "syntax:course-install"    bash -n "$PRIVATE/course-install.sh"
# TWO MORE SINCE #217, and both ship in the tarball: install-utils.sh is the half the two
# installer scripts share, and wsl-provision.sh is the root pass the Windows installer runs
# inside the CS193V WSL instance it creates. Named here rather than globbed for the reason the
# whole block is: .private/ holds staff files too, and a glob would lint whatever lands there
# next.
assert_ok  "syntax:install-utils"     bash -n "$PRIVATE/install-utils.sh"
assert_ok  "syntax:wsl-provision"     bash -n "$PRIVATE/wsl-provision.sh"
# THE RELEASE SCRIPT (#232). Nothing sources it and nothing else runs it, so a parse error in it
# is discovered by the next person cutting a release -- which is the worst possible moment, and the
# reason this gate is NOT vacuous where the module's below would be.
assert_ok  "syntax:release"           bash -n "$PRIVATE/release.sh"
# AND IT IS EXECUTABLE, because .private/README.md's checklist tells a TA to run it by path. The
# module beside it is sourced and correctly has no bit.
assert_exec "exec:release"            "$PRIVATE/release.sh"

# THERE IS DELIBERATELY NO syntax:export-tree, AND THAT IS THE ONE PLACE A PARSE GATE WOULD BE
# VACUOUS (#232). .private/lib/export-tree.sh is SOURCED by assert.sh, so a parse error in it
# fires assert.sh's `|| exit 1` before any suite reaches its first assertion -- measured: the run
# reports `SUITES THAT DIED / 10-static.sh exited 1 without finishing`, naming the file and the
# line. An assertion here could never fail, and the harness already says more than it would.
# release.sh gets one below for the opposite reason: nothing sources it, so nothing else notices.
assert_ok  "syntax:entrypoint"        bash -n "$PRIVATE/files/entrypoint.sh"
assert_ok  "syntax:profile.d"         bash -n "$PRIVATE/files/profile.d/10-cs193v-shell.sh"
assert_ok  "syntax:open-url"          sh -n "$PRIVATE/files/open-url"
assert_ok  "syntax:xdg-open"          sh -n "$PRIVATE/files/xdg-open"
# bash, not sh, and deliberately: the link box needs $SECONDS for a countdown that a
# keystroke cannot stall, and `read -rsn1 -t` to poll for one. Neither is POSIX.
assert_ok  "syntax:linkbox"           bash -n "$PRIVATE/files/cs193v-linkbox"
# /bin/sh, unlike the box it feeds: it is a case statement over two variables with no output but
# one line, and it is called from a tmux command substitution at session-claim time.
assert_ok  "syntax:platform-messages" sh -n "$PRIVATE/files/cs193v-platform-messages"
# THE ONE PYTHON PROGRAM THIS IMAGE INSTALLS UNDER A BARE NAME, and `compile()` rather than
# py_compile for the reason the Containerfile records: py_compile would drop a .pyc beside it.
# It is named rather than globbed because it has no extension to glob on -- which is exactly what
# shortlink:is-python-not-shell below asserts, so the two halves of that decision cannot drift.
assert_ok  "syntax:shortlink"         python3 -c \
           "import sys; p = sys.argv[1]; compile(open(p).read(), p, 'exec')" \
           "$PRIVATE/files/shortlink"
# EVERY OTHER .py IN THE TREE, DERIVED rather than named -- the same move, and for the same
# reason, as the shell file list in the section above. This was `syntax:ptyrun`, a list of ONE,
# and it had already been wrong for longer than lib/ptyrun.py has existed:
# files/rewrite-window-title.py is SHIPPED, runs at Containerfile:801, and had no parse gate
# anywhere in this repo. Two named globs would have reached it; a find reaches whatever is added
# next, in either tree, at any depth.
#
# tmux-harness/ IS **NOT** EXEMPT HERE, unlike everywhere else, and the distinction is the point:
# that directory is exempt from LINTING because it is vendored and meant to stay diffable against
# the prototype, so a style fix would cost more than it buys. "Does it compile" is not style. A
# vendored file that does not parse is broken for us too, and the fix for one is not a local
# divergence. Measured: both files compile today, so this costs nothing and closes a real gap.
#
# AND compile() RATHER THAN py_compile, which is what the line this replaces used. py_compile
# writes lib/__pycache__/ptyrun.cpython-*.pyc into the checkout on every static run --
# .gitignore:22-25 exists to sweep up after exactly that line, and :103-104 and
# Containerfile:609 both already record the reason not to. It also matters to the shell file list above, which is
# inclusive by default: a .pyc dropped beside a source is a binary handed to shellcheck next run.
pyfiles=()
while IFS= read -r f; do
    [ -n "$f" ] && pyfiles+=("$f")
done <<PYFILES
$(find -L "$PRIVATE/files" "$PRIVATE/tests" -type f -name '*.py' | LC_ALL=C sort)
PYFILES
record "tests:python-files-found" "${#pyfiles[@]}"
# NON-EMPTY FIRST, and here that guard is load-bearing rather than ceremonial: `for p in
# sys.argv[1:]` over NO arguments compiles nothing and exits 0. The form this replaces was a
# literal glob, which python failed to OPEN when it matched nothing -- loud by accident. A
# derived list that came back empty would pass in silence, which is issue #79's whole family.
if [ "${#pyfiles[@]}" -gt 0 ]; then pass "syntax:python-files-were-found"
else fail "syntax:python-files-were-found" \
          'no .py under files/ or tests/ -- has the find above stopped reaching them?'; fi
assert_ok  "syntax:python"            python3 -c \
           "import sys
for p in sys.argv[1:]: compile(open(p).read(), p, 'exec')" ${pyfiles[@]+"${pyfiles[@]}"}
# AND EVERY .pl, the same move for the same reason: the shell file list above exempts them, so
# without this nothing would parse them at all. Derived, and non-empty first, because a `perl -c`
# loop over no files passes having checked nothing (#79's family again). Only tests/ holds perl.
# An array, one path per element, for #436's reason above.
plfiles=()
while IFS= read -r f; do
    [ -n "$f" ] && plfiles+=("$f")
done <<PLFILES
$(find -L "$PRIVATE/tests" -type f -name '*.pl' | LC_ALL=C sort)
PLFILES
record "tests:perl-files-found" "${#plfiles[@]}"
if [ "${#plfiles[@]}" -gt 0 ]; then pass "syntax:perl-files-were-found"
else fail "syntax:perl-files-were-found" \
          'no .pl under tests/ -- has the find above stopped reaching lib/vm-fake.pl?'; fi
unparsed_pl=''
for f in ${plfiles[@]+"${plfiles[@]}"}; do
    err="$(perl -c "$f" 2>&1)" || unparsed_pl="$unparsed_pl [${f#"$PRIVATE"/tests/}: $err]"
done
assert_eq  "syntax:perl"              "" "$unparsed_pl"
assert_ok  "syntax:man"               sh -n "$PRIVATE/files/man"
assert_ok  "syntax:ui"                bash -n "$PRIVATE/files/cs193v-ui.sh"
assert_ok  "syntax:setup-git"         bash -n "$PRIVATE/files/setup-git"

# ─── every test file, parsed by the shell that will run it ────────────────────
# THIS REPLACES FIVE NAMED ASSERTIONS -- podman-fake, pty-announce, sh-fake, run-tests and
# portable -- which between them reached 5 of the 44 files in the list above. The other
# thirty-nine were parsed by nothing but shellcheck's own grammar, and that is a weaker guarantee
# than it sounds: shellcheck parses what it thinks bash means, and this suite has to run on the
# bash the TAs actually have. MEASURED, and it is why this is a loop rather than a sixth name:
#
#     x="$(case a in a) echo ok;; esac)"
#
# on bash 3.2 does not abort. It writes a syntax error to stderr and hands back the STRING
# " echo ok;; esac)" -- a wrong value, silently, in the one place a Mac-only breakage is most
# expensive. `bash -n` on that file returns 0, because it does not descend into `$( )`; the
# linter says nothing about it either; and the bash-4 ban below is a grep for tokens rather than
# a parse. So the only thing in this tree that can ever catch that class is a real parse by a
# real shell, and until now it ran over five files.
#
# ("the linter" rather than its name, because a comment that OPENS with that name and then a word
# is read as a DIRECTIVE rather than as prose -- SC1072, twice while this change was written. The
# gate below is what caught both, in this very file.)
#
# THE DIALECT COMES FROM THE FILE, in the order below and not alphabetically: `bash` first, so
# `#!/usr/bin/env bash` is not taken by the `sh` arm; then `sh`, which also catches
# `#!/bin/sh -eu` and `#!/usr/bin/env sh`; then bash for anything with no shebang at all, which
# is the sourced libraries -- and their `# shellcheck shell=bash` first line already answers the
# same question for the linter, so one declaration serves both.
#
# `-guest.sh` IS EXEMPT, on the same suffix and for the same reason as the bash-4 ban below:
# those two files run inside a container on its bash 5, and parsing them with a TA's bash 3.2
# would hold them to a platform they never see. ONE LIST, b32files, read by this gate and by the
# ban, one path per element (#437), so the two cannot disagree about which files are exempt.
b32files=()
for f in ${testfiles[@]+"${testfiles[@]}"}; do
    case "$f" in *-guest.sh) ;; *) b32files+=("$f") ;; esac
done
unparsed='' parsed=0
for f in ${b32files[@]+"${b32files[@]}"}; do
    parsed=$((parsed + 1))
    case "$(head -1 "$f")" in
        *bash*) err="$(bash -n "$f" 2>&1)" || unparsed="$unparsed [${f#"$PRIVATE"/tests/}: $err]" ;;
        *sh*)   err="$(sh -n "$f" 2>&1)"   || unparsed="$unparsed [${f#"$PRIVATE"/tests/}: $err]" ;;
        *)      err="$(bash -n "$f" 2>&1)" || unparsed="$unparsed [${f#"$PRIVATE"/tests/}: $err]" ;;
    esac
done
# NONE PARSED IS NOT NONE BROKEN (#437): a find that reached nothing left this green.
[ "$parsed" -gt 0 ] || unparsed="$CHECKER_DIED (no test file was parsed)"
assert_eq  "syntax:every-test-file-parses" "" "$unparsed"

# ─── and the ones run as commands are executable ──────────────────────────────
# DERIVED FROM THE SAME LIST BY THE SAME CONVENTION: a file in it with no `.sh` extension is one
# the suites run as a COMMAND -- podman-fake, sudo-fake and shortlink-fake off the shim PATH,
# gh-fake and git-fake off setup-git's, pty-announce and sh-fake as ptyrun.py's child and as
# ptyrun.py itself. None of them can be a shell function, none may assume bash, and one that
# loses its exec bit fails a whole tier at a distance. This named two of the seven.
#
# THE .sh FILES ARE DELIBERATELY NOT ASSERTED, because +x is not how they run: run-tests.sh:380
# invokes every suite as `bash "$1"`, and 19 of them are not executable at all. A rule that said
# otherwise would be asserting something this tree does not believe.
notexec=''
for f in ${testfiles[@]+"${testfiles[@]}"}; do
    case "$f" in *.sh) continue ;; esac
    [ -x "$f" ] || notexec="$notexec ${f#"$PRIVATE"/tests/}"
done
assert_eq  "exec:every-test-command-is-executable" "" "$notexec"

assert_exec "exec:cs193v"             "$REPO/cs193v"
assert_exec "exec:bootstrap"          "$PRIVATE/install-cs193v.sh"

# ─── the bootstrap sources nothing and evals nothing  (#221) ───────────────────
# THE PROPERTY THE WHOLE SPLIT RESTS ON. install-cs193v.sh is the file a student downloads,
# reads and checks a SHA-256 against, and the only thing that makes reading it worth anything is
# that it pulls in no behaviour from anywhere else: it finds a download tool, fetches the tree,
# checks the pieces arrived, and execs course-install.sh. Everything it can refuse happens
# before there is anything to source.
#
# It was true and unguarded before the split too. Asserted now because the split is exactly the
# change that makes it tempting to break -- the obvious way to share one more helper with the
# installer proper is to source the file that has it.
#
# `exec bash` IS NOT SOURCING and is the point of the file, so the needle is anchored: a leading
# `.` or `source` as the first word of a line, comments stripped first.
boot_code="$(run_checker sed 's/^[[:space:]]*#.*//' "$PRIVATE/install-cs193v.sh")"
assert_eq "bootstrap:sources-nothing" "" \
          "$(died_in "$boot_code"; printf '%s\n' "$boot_code" \
             | grep -nE '^[[:space:]]*(\.|source)[[:space:]]')"
assert_eq "bootstrap:evals-nothing" "" \
          "$(died_in "$boot_code"; printf '%s\n' "$boot_code" \
             | grep -nE '(^|[^[:alnum:]_])eval[[:space:]]')"

# ─── and the environment it reads, named so that a fourth variable is a decision  (#280) ───────
# THE SURFACE, FROZEN. Nothing used to freeze it, and the cost of that showed up the first time
# anyone had to describe it: a plan for #280 recorded the bootstrap's switches as CS193V_DIR and
# CS193V_WINDOWS, neither of which this file has ever read -- both are course-install.sh's. This
# is the file a student checks a SHA-256 against, so what it consults is part of what reading it
# tells you, and an input that arrives without anybody noticing is what this refuses.
#
# DEFAULTED READS ARE THE WHOLE POPULATION, and that is a property of the file rather than a
# convenience: `set -u` is on at :40, so a variable the bootstrap does not itself set has to be
# written `${NAME:-...}` or the script dies on the machine that lacks it. Anything the file
# assigns before reading is not an input and correctly does not appear here.
boot_env="$(printf '%s\n' "$boot_code" | grep -oE '\$\{[A-Za-z_][A-Za-z0-9_]*:-' \
            | sed 's/^\${//; s/:-$//' | LC_ALL=C sort -u | do_tr '\n' ' ')"
assert_eq "bootstrap:reads-only-these-env-vars" \
          "CS193V_PAYLOAD_SHA256 CS193V_PROVISION CS193V_TARBALL TMPDIR " "$boot_env"

# ─── and the arguments, named so that a second verb is a decision too  (#232) ──
# THE TWIN OF THE RULE ABOVE, and it exists because this file's header used to be able to say
# "NOT AN ARGUMENT, because this file has never parsed any". --dev-manifest-hash ended that, and
# an argument surface that grows unremarked is the same defect as an input that does: this is the
# file a student checks a SHA-256 against, so what it will do when handed something is part of
# what reading it tells you.
#
# DERIVED FROM THE DISPATCH ITSELF, not from a list kept beside it. The case labels ARE the
# surface, so a verb added without touching this assertion cannot exist.
boot_verbs="$(printf '%s\n' "$boot_code" \
              | sed -n '/^case "${1:-}" in$/,/^esac$/p' \
              | sed -n 's/^[[:space:]]*\(--[a-z][a-z-]*\)).*/\1/p' \
              | LC_ALL=C sort -u | do_tr '\n' ' ')"
# THE DISPATCH WAS REALLY FOUND, first: a sed whose addresses stop matching yields an empty
# surface, and an assertion that the surface is empty would then pass forever on a file that
# parses anything it likes.
assert_ne "bootstrap:the-argument-dispatch-was-found" "" "$boot_verbs"
assert_eq "bootstrap:parses-only-these-arguments" "--dev-manifest-hash " "$boot_verbs"
# AND IT DISPATCHES BEFORE ANYTHING CAN REFUSE OR CREATE ANYTHING, which is what makes the narrow
# door exemption below honest. BY LINE NUMBER INSIDE THE FILE, the shape
# pkgsha:checked-after-the-download-and-before-the-install uses and for its reason: "both lines
# are present" proves nothing about which came first. Two positions matter -- the TOOL= line exits
# on a machine with neither curl nor wget, and hashing a directory needs neither, so a verb after
# it would refuse for a reason that has nothing to do with what it was asked; and the mktemp line
# is the first thing that creates state, so a verb after it would leave a directory behind on a
# path that installs nothing.
boot_disp="$(printf '%s\n' "$boot_code" | grep -n 'case "${1:-}" in' | head -1 | cut -d: -f1)"
boot_tool="$(printf '%s\n' "$boot_code" | grep -n '^TOOL='          | head -1 | cut -d: -f1)"
boot_mk="$(  printf '%s\n' "$boot_code" | grep -n 'mktemp -d'       | head -1 | cut -d: -f1)"
assert_eq "bootstrap:the-verb-dispatches-before-anything-else" "yes" \
          "$([ -n "$boot_disp" ] && [ -n "$boot_tool" ] && [ -n "$boot_mk" ] \
             && [ "$boot_disp" -lt "$boot_tool" ] && [ "$boot_disp" -lt "$boot_mk" ] \
             && printf yes || printf "dispatch=$boot_disp tool=$boot_tool mktemp=$boot_mk")"

# ─── and the whole executable body is inside one brace group  (#297) ──────────
# WHAT THIS BUYS, since a brace around a script reads like decoration. bash executes a PIPED
# script statement by statement as it arrives off the pipe, and `curl -fsSL URL | bash` is the
# published instruction -- so a transfer that stops half way would run everything it had and
# exit 0. Inside a compound command it cannot: bash has to parse the group in full before any
# of it runs, so a short stream is a syntax error and nothing happens. The behavioural half is
# pipe:a-cut-transfer-* in 25-installer.sh, at a cut point measured to have run things before.
#
# BY POSITION, NOT BY PRESENCE, and that is the whole assertion. A `{` that drifted below the
# mktemp -- or below the dispatch -- would look exactly like this one, satisfy any grep for a
# brace, and protect nothing: the statements above it would execute off the pipe as before. So
# it reuses the three line numbers the dispatch gate just established.
#
# AND IT CLOSES ON THE LAST LINE, because a group that closed early would leave the hand-over
# outside it -- the one statement whose partial execution matters most.
boot_open="$(printf '%s\n' "$boot_code" | grep -n '^{$' | head -1 | cut -d: -f1)"
boot_lastln="$(printf '%s\n' "$boot_code" | grep -n '.' | tail -1 | cut -d: -f1)"
boot_lasttxt="$(printf '%s\n' "$boot_code" | grep '.' | tail -1)"
assert_eq "bootstrap:there-is-exactly-one-group" "1" \
          "$(printf '%s\n' "$boot_code" | grep -c '^{$')"
assert_eq "bootstrap:the-body-is-guarded" "yes" \
          "$([ -n "$boot_open" ] && [ -n "$boot_disp" ] && [ -n "$boot_tool" ] && [ -n "$boot_mk" ] \
             && [ "$boot_open" -lt "$boot_disp" ] && [ "$boot_open" -lt "$boot_tool" ] \
             && [ "$boot_open" -lt "$boot_mk" ] \
             && printf yes \
             || printf "open=$boot_open dispatch=$boot_disp tool=$boot_tool mktemp=$boot_mk")"
assert_eq "bootstrap:the-group-closes-on-the-last-line" "}" "$boot_lasttxt"
record    "bootstrap:the-group" "opens $boot_open closes $boot_lastln"

# ─── and stdin is only ever reattached ON the hand-over  (#297) ───────────────
# THE HAZARD A BEHAVIOURAL TEST CANNOT REACH, because reaching it is hanging. A bare
# `exec </dev/tty` in a script arriving on a pipe makes bash read the REST OF ITS OWN SCRIPT
# from the terminal it just attached: measured, the run prints its last completed line and then
# sits there forever. No assertion survives that -- the suite would time out with nothing to
# say -- so the shape is pinned statically instead.
#
# THE REDIRECT BELONGS TO THE CALL, `hand_over </dev/tty`, where it applies to the body and the
# exec inside inherits it. Anything of the form `exec <` or `exec 0<` in command position is the
# spelling that hangs, and there is deliberately no exemption: the bootstrap has one hand-over.
#
# `^[[:space:]]*` AND NOT `^`, which is SUDO_CMD's shape above and is here for the same reason it
# is there. Written without it this assertion passed against the mutation it exists for: the
# hang lives inside an `if`, so the line it is written on is INDENTED, and an anchor that
# demands `exec` in column 1 never sees it. Found by mutation, not by reading.
assert_eq "bootstrap:reattaches-only-at-the-hand-over" "" \
          "$(died_in "$boot_code"; printf '%s\n' "$boot_code" \
             | grep -nE '(^[[:space:]]*|[;&|{][[:space:]]*)exec[[:space:]]+0?<')"
# AND IT REALLY REATTACHES, which is the non-vacuous half: the assertion above is satisfied just
# as well by a file that gave up on the pipe entirely, which is the state #297 filed.
assert_match "bootstrap:the-hand-over-can-take-the-terminal" 'hand_over[[:space:]]*</dev/tty' \
             "$boot_code"
# AND EVERY VERB ARM LEAVES ON ITS LAST LINE. A verb that fell through would carry on into the
# install carrying an argument nobody downstream reads, which is the shape the unexpected-argument
# arm exists to stop.
#
# THE LAST LINE OF THE ARM, NOT "THE ARM MENTIONS exit", and that is the whole assertion rather
# than a detail. The looser form was written first and mutation testing found it vacuous in one
# try: deleting the `exit 0` from --dev-manifest-hash left the arm still holding the `exit 2` of
# its own missing-argument guard, so a grep for `exit` over the whole arm passed on an arm that
# now falls through into the download.
#
# THE `'')` ARM IS DELIBERATELY NOT COVERED: that one is the ordinary install and MUST fall
# through, which is why this reads only the `--` labels.
# ONE LINE OF EACH ARM IS THE SUBJECT -- THE ONE CARRYING `;;` -- AND awk READS IT, NOT sed. A
# `sed -n '/start/,/;;/p'` looks for its END pattern on lines AFTER the start, so on a one-line arm
# like the catch-all it never terminates and prints to the end of the file. Measured: the check
# below then read `esac` and reported that the arm does not exit. awk tracks the arm itself and
# stops at the first `;;`, which is right for a one-line arm and for a multi-line one.
boot_arm_tail() {                     # boot_arm_tail LABEL_RE -> the arm's last line
    printf '%s\n' "$boot_code" | sed -n '/^case "${1:-}" in$/,/^esac$/p' \
        | awk -v re="$1" '$0 ~ re { f = 1 } f { last = $0 } f && /;;[ \t]*$/ { print last; exit }'
}
# AND SO DOES THE CATCH-ALL, which is the half that makes "handing this file ANY argument cannot
# start an install" true -- and that property is what the door exemption below leans on. Before
# #232 an unknown argument was silently ignored and the install proceeded.
# `[*]` AND NOT `\*`, because this string reaches awk through `-v`, which processes escape
# sequences BEFORE the regex is compiled: `\*` arrives as a plain `*`, the pattern becomes
# `^[[:space:]]**)`, and it matches nothing. Measured on macOS awk 20200816 -- boot_arm_tail
# returned empty, so this assertion was RED against a catch-all arm that does exit. A bracket
# expression carries no backslash and so cannot be eaten on the way in. The `)` survives only
# by luck (an unmatched `)` is literal here), which is why it is left alone rather than
# "fixed" to match.
assert_says "bootstrap:an-unknown-argument-exits" "exit " "$(boot_arm_tail '^[[:space:]]*[*])')"
assert_eq "bootstrap:every-verb-arm-exits" "" \
          "$(died_in "$boot_code"; printf '%s\n' "$boot_code" \
             | sed -n '/^case "${1:-}" in$/,/^esac$/p' \
             | sed -n 's/^[[:space:]]*\(--[a-z][a-z-]*\)).*/\1/p' \
             | while IFS= read -r v; do
                 boot_arm_tail "^[[:space:]]*$v\\)" | grep -q 'exit ' || printf '%s ' "$v"
               done | sed 's/ *$//')"

# ─── the temp tree's name is a contract between the two files  (#221) ──────────
# ONE FILE MAKES THE DIRECTORY AND THE OTHER RUNS `rm -rf` ON IT. The bootstrap creates it with
# `mktemp -d "${TMPDIR:-/tmp}/cs193v-install.XXXXXX"`; course-install.sh will only remove a path
# whose basename matches `cs193v-install.??????`, because a path that arrives as an argument to a
# script that also runs sudo has to earn an `rm -rf`. Six X's, six question marks.
#
# WHICH MEANS A CHANGE TO THE TEMPLATE FAILS SILENTLY AND IN THE WORSE DIRECTION: the guard stops
# matching, boot_cleanup declines, and every install leaks a full copy of the repo into /tmp with
# no error anywhere. Nothing about that is visible in either file on its own, so it is asserted
# here rather than trusted -- and asserted as the two halves AGREEING, not as either literal, so
# renaming the prefix on purpose means changing both and this stays true.
# THROUGH run_checker, BOTH HALVES (#559): two reads that failed agreed as "" == "". The counts put
# died_in first, or a sentinel on its own would count as the one template.
boot_tpl="$(run_checker sed -n 's/.*mktemp -d "\${TMPDIR:-\/tmp}\/\([^"]*\)".*/\1/p' \
                 "$PRIVATE/install-cs193v.sh")"
assert_eq "tmptree:the-bootstrap-declares-one-template" 1 \
          "$(died_in "$boot_tpl"; printf '%s\n' "$boot_tpl" | grep -c .)"
boot_guard="$(run_checker sed -n 's/.*case "\${BOOT_TMP##\*\/}" in \([^)]*\)).*/\1/p' \
                   "$PRIVATE/install-utils.sh")"
assert_eq "tmptree:the-installer-declares-one-guard" 1 \
          "$(died_in "$boot_guard"; printf '%s\n' "$boot_guard" | grep -c .)"
# The template's X's become the guard's ?'s; everything before them must be identical.
assert_eq "tmptree:the-guard-matches-the-template" \
          "$(printf '%s' "$boot_tpl"   | tr 'X' '?')" "$boot_guard"

# ─── root is refused above every privileged call there is  (#226) ──────────────
# STRUCTURAL, because the behavioural half cannot see this. 25-installer.sh :: root:* proves the
# refusal fires and that podman is never contacted, which is a claim about ONE run on ONE
# platform; this is the claim that holds for all of them, including the macOS and WSL arms no
# tier executes. A gate that ended up below `sudo installer -pkg` would leave that arm running
# as root with nothing red anywhere.
#
# WHAT COUNTS AS A PRIVILEGED CALL, and both halves of this were wrong on the first try, in
# opposite directions:
#   * IN COMMAND POSITION ONLY, AND NOT INSIDE A STRING. `PM_UPGRADE="sudo apt update && sudo
#     apt install ..."` is a string this script PRINTS for a student to type. A plain grep for
#     the word found it first and reported the gate as coming 60 lines too late; requiring
#     command position was not enough either, because the `&&` INSIDE that string puts its
#     second `sudo` in command position as far as any regex can tell. So double-quoted spans
#     are emptied first -- per line, which keeps the line numbers comparable.
#   * NOT `sudo -n` AND NOT `sudo -v`. Those two are questions rather than commands -- one asks
#     whether root is available without prompting, the other asks for the password and runs
#     nothing. Counting them makes survey and ask_password "privileged functions", which is
#     how the registration assertion below first failed against the very gate it checks.
# Comments are stripped first, or the prose explaining the gate would count as a call site.
inst_nc="$(run_checker sed 's/^[[:space:]]*#.*//' "$PRIVATE/course-install.sh")"
inst_cmd="$(printf '%s\n' "$inst_nc" | sed 's/"[^"]*"//g')"
# AND `setup_run READER sudo ...` IS COMMAND POSITION TOO (#219). setup_run execs "$@", so
# the sudo in it is the command however it looks -- and the progress block that wraps the
# package manager and the Mac .pkg puts every remaining privileged call behind that word.
# Without this the gate counted ZERO privileged calls in course-install.sh and said so as
# `expected 1, actual 0`, which reads like the .pkg had gone rather than like the pattern
# had. THE READER IS OPTIONAL because inst_cmd strips double-quoted strings first, so
# `setup_run "$PM_READER" sudo` arrives here as `setup_run  sudo`.
SUDO_CMD='(^[[:space:]]*|[;&|!{][[:space:]]*)(setup_run[[:space:]]+([^[:space:]]+[[:space:]]+)?)?sudo[[:space:]]+[^-]'
root_gate="$(printf '%s\n' "$inst_nc" | grep -nE '\[ "\$\(id -u\)" -eq 0 \]' | head -1 | cut -d: -f1)"
first_sudo="$(printf '%s\n' "$inst_cmd" | grep -nE "$SUDO_CMD" | head -1 | cut -d: -f1)"
assert_ne "root:the-gate-is-there-at-all"               "" "$root_gate"
assert_ne "root:there-is-a-privileged-call-to-be-above" "" "$first_sudo"
assert_eq "root:the-gate-precedes-every-sudo" "yes" \
          "$([ -n "$root_gate" ] && [ -n "$first_sudo" ] && [ "$root_gate" -lt "$first_sudo" ] \
             && printf yes || printf "gate=$root_gate first-sudo=$first_sudo")"

# ─── and every privileged step registers with the gate that guards it  (#226) ──
# THE ASYMMETRY THIS CATCHES. needs_root() is a list appended to by wants_root, and the whole
# reason it is a list rather than a disjunction over the DO_* flags is that a flag missing from
# a disjunction reads exactly like a flag that needs no privilege. That still leaves one way to
# get it wrong: add a privileged step and forget to register it -- and the consequence is
# precisely #226's bug back again, a password demanded by a step nothing announced.
#
# BY FUNCTION, not by flag, because the mapping runs that way in the source: the function names
# the flag it returns early on, and the survey names the flag it sets. A function is registered
# if survey puts a wants_root or need_root within four lines of setting a flag that function
# reads -- four, because registration is per-branch and the assignment and the call sit in the
# same arm.
#
# A CALL TO A root_step_* COUNTS AS REACHING ROOT (#217, #226), and without this the gate
# silently narrowed to nothing the moment #217 landed: the three privileged steps moved into
# install-utils.sh, so setup_subuid and setup_wslconf stopped containing the word `sudo` while
# still doing every bit of what they did before. A gate that quietly stops looking at two of
# the three things it guards is worse than no gate, so what it looks for is "reaches root",
# by either route. Measured: with `sudo` alone the recorded list was `install_podman` and
# nothing else.
sudo_fns="$(printf '%s\n' "$inst_cmd" | awk -v pat="$SUDO_CMD" '
    /^[a-z_]+\(\) \{/ { fn = $1; sub(/\(\).*/, "", fn) }
    $0 ~ pat || /(^|[^_[:alnum:]])root_step_[a-z]/ { if (fn != "") print fn }
' | LC_ALL=C sort -u)"
assert_ne "sudo-gate:there-are-privileged-functions" "" "$sudo_fns"
# THE SET, RECORDED, so that a step leaving this list -- or joining it -- is visible in the log
# rather than only in a pass. #217 moves some of these into a root pass.
record "sudo-gate:the-privileged-functions" "$(printf '%s' "$sudo_fns" | tr '\n' ' ')"
ungated=''
for fn in $sudo_fns; do
    body="$(printf '%s\n' "$inst_nc" | sed -n "/^$fn() {/,/^}/p")"
    flags="$(printf '%s\n' "$body" | grep -oE 'DO_[A-Z_]+' | LC_ALL=C sort -u)"
    [ -n "$flags" ] || { ungated="$ungated $fn(reads-no-flag)"; continue; }
    seen=no
    for f in $flags; do
        if printf '%s\n' "$inst_nc" | grep -A4 -E "^[[:space:]]*$f=yes" \
             | grep -qE '(wants_root|need_root)'; then seen=yes; fi
    done
    [ "$seen" = yes ] || ungated="$ungated $fn"
done
assert_eq "sudo-gate:every-privileged-function-is-registered" "" "$ungated"

# ─── a lint that cannot read its files fails, rather than finding nothing (#437) ─
# THE EMPTY-MEANS-PASS LINTS BELOW READ THEIR FILES THROUGH HERE. They used to hand grep or sed a
# space-separated list, or an unquoted $PRIVATE path, under `|| true`, so a reader that could not
# open a file printed nothing and the lint compared "" with "" and passed. A checkout whose path
# holds a space splits every path, and #432 measured fixed-tmp green that way with a /tmp write
# planted; #437 found about forty sites of the same shape. A reader whose only good status is 0
# goes through run_checker instead. Either way a failed read puts $CHECKER_DIED in the value.
#
# lint_grep IS grep, file by file, in the three shapes these lints use: plain; --skip-comments,
# which drops a hit on a comment line; and --strip-comments, which strips from the first # before
# matching, as the old `sed 's/#.*//' FILES | grep` did. Long names because grep's own -c and -s
# mean something else. Exit 1 is "no match"; 2 and above is the marker, and so is no files at
# all. BOTH FILTERS RUN ON grep's OWN N:LINE, before the name goes on, so a colon in the checkout
# path cannot move the line number out of the second field -- the false red the old
# `^[^:]*:[0-9]+:` filter gave -- and the name is the path from $REPO, so no filter downstream can
# match the checkout's own path either. GREP-ARG must include the pattern.
#
# ONE `grep -l` OVER EVERY FILE FIRST, and the per-file loop only over the files it names: most
# files have no hit, and one grep each for a dozen lints over forty files was most of a second.
# Exit 1 is "no hit anywhere"; 2 and above means some file could not be read, and the loop then
# takes every file so it can name which. Not under --strip-comments, where the stripped text can
# match a line the raw file does not.
#
#   lint_grep [--skip-comments|--strip-comments] GREP-ARG... -- FILE...  -> NAME:N:LINE per hit
lint_grep() {
    local mode='' f rc out ga
    ga=()
    case "${1:-}" in --skip-comments|--strip-comments) mode="$1"; shift ;; esac
    while [ "$#" -gt 0 ] && [ "$1" != -- ]; do ga+=("$1"); shift; done
    [ "$#" -gt 0 ] && shift
    if [ "$#" -eq 0 ]; then printf '%s (lint_grep was handed no files)\n' "$CHECKER_DIED"; return 0; fi
    if [ "$mode" != --strip-comments ]; then
        out="$(grep -ls ${ga[@]+"${ga[@]}"} -- "$@" </dev/null)"; rc=$?
        [ "$rc" -eq 1 ] && return 0
        if [ "$rc" -eq 0 ]; then
            set --
            while IFS= read -r f; do set -- "$@" "$f"; done <<LG_HITS
$out
LG_HITS
        fi
    fi
    for f in "$@"; do
        if [ "$mode" = --strip-comments ]; then
            out="$(sed 's/#.*//' "$f" </dev/null)"; rc=$?
            if [ "$rc" -ne 0 ]; then
                printf '%s (exit %s from: sed %s)\n' "$CHECKER_DIED" "$rc" "${f#"$REPO"/}"; continue
            fi
            out="$(printf '%s\n' "$out" | grep -n ${ga[@]+"${ga[@]}"})"; rc=$?
        else
            out="$(grep -n ${ga[@]+"${ga[@]}"} -- "$f" </dev/null)"; rc=$?
        fi
        if [ "$rc" -gt 1 ]; then
            printf '%s (exit %s from: grep %s)\n' "$CHECKER_DIED" "$rc" "${f#"$REPO"/}"; continue
        fi
        # A file with no hit stops here. The name goes in through ENVIRON, which unlike awk -v
        # leaves a backslash in it alone.
        [ -n "$out" ] || continue
        printf '%s\n' "$out" | LG_NAME="${f#"$REPO"/}" LG_MODE="$mode" awk '
            ENVIRON["LG_MODE"] == "--skip-comments" && /^[0-9]+:[[:space:]]*#/ { next }
            { print ENVIRON["LG_NAME"] ":" $0 }'
    done
}
lr_has_died() { case "$1" in *"$CHECKER_DIED"*) printf died ;; *) printf '%s' "$1" ;; esac; }
lr_tmp="$(new_tmpdir)"
assert_eq "lint-read:a-missing-file-fails-the-scan" died \
          "$(lr_has_died "$(lint_grep -e x -- "$lr_tmp/absent" 2>/dev/null)")"
assert_eq "lint-read:a-missing-file-fails-the-scan-skipping-comments" died \
          "$(lr_has_died "$(lint_grep --skip-comments -e x -- "$lr_tmp/absent" 2>/dev/null)")"
assert_eq "lint-read:a-missing-file-fails-the-scan-stripping-comments" died \
          "$(lr_has_died "$(lint_grep --strip-comments -e x -- "$lr_tmp/absent" 2>/dev/null)")"
assert_eq "lint-read:no-files-fails-the-scan" died "$(lr_has_died "$(lint_grep -e x --)")"
# A HOSTILE PATH, read whole, and each shape keeping the lines it claims.
lr_sp="$lr_tmp/$HOSTILE_NAME/specimen.sh"
mkdir -p "${lr_sp%/*}"
printf 'hit\n# hit\ncode # hit\n' > "$lr_sp"
assert_eq "lint-read:plain-keeps-every-hit" "$lr_sp:1:hit
$lr_sp:2:# hit
$lr_sp:3:code # hit" "$(lint_grep -e hit -- "$lr_sp")"
assert_eq "lint-read:skip-comments-drops-a-comment-line" "$lr_sp:1:hit
$lr_sp:3:code # hit" "$(lint_grep --skip-comments -e hit -- "$lr_sp")"
assert_eq "lint-read:strip-comments-matches-only-the-code" "$lr_sp:1:hit" \
          "$(lint_grep --strip-comments -e hit -- "$lr_sp")"
assert_eq "lint-read:a-pattern-grep-rejects-fails-the-scan" died \
          "$(lr_has_died "$(lint_grep --strip-comments -e '\(' -- "$lr_sp" 2>/dev/null)")"
assert_eq "lint-read:a-file-in-the-repo-is-named-from-the-repo" \
          ".private/tests/10-static.sh:2:# TIER: static" \
          "$(lint_grep -e '^# TIER: static$' -- "$PRIVATE/tests/10-static.sh")"
rm -rf "$lr_tmp"

# ─── the tunnel may only ever bind loopback ────────────────────────────────────
# EVERY -L IN THE LAUNCHER MUST BIND 127.0.0.1, and this is the cheapest possible guard on the
# security property the whole design rests on: the host side of the tunnel is loopback-only
# because the ssh client binds it that way, not because of a flag anyone remembers. There is one
# -L left -- the template in tunnel_dyn_forward, whose port comes from the container -- and the
# address either side of it is a literal. A `-L $something:` or a `-L *:` reaching this file would
# expose a student's dev server to the dorm network, and no runtime test would necessarily catch
# the case that mattered.
#
# 60-container.sh asserts the same property from the other end, against a running tunnel; this one
# fails at edit time, before anything is built.
# `[ -L` FILTERED FIRST, and it is not a nicety: -L is also test(1)'s "is a symlink", which the
# launcher uses to resolve $SELF. And the address is QUOTED at the call site, so the allowed
# pattern has to admit the quote -- without that this matched the two correct lines and reported
# them as violations.
# TWO OTHER MEANINGS OF -L ARE FILTERED FIRST, and both were false positives on the real file:
# test(1)'s "is a symlink", which the launcher uses to resolve $SELF, and `tmux -L`, which names a
# socket. And the address is QUOTED at the call site, so the allowed pattern has to admit the
# quote -- without that this matched the two correct lines and called them violations.
# THE SPACE AFTER -L IS OPTIONAL, and leaving it mandatory was a hole rather than a nit.
# `ssh -L0.0.0.0:3000:127.0.0.1:3000` is the attached-argument form and OpenSSH accepts it --
# verified, not assumed: it reaches the control-socket error, where a malformed spec instead
# gives "Bad local forwarding specification". The old pattern required `-L ` with a space, so
# the attached form did not match at all and the whole static tier stayed green on it. Found by
# mutation during the #155 audit: the spaced literal and the spaced variable were both caught,
# the attached one was not.
#
# AND cs193v-ui.sh IS SCANNED TOO, because the launcher SOURCES it -- so a forward added there
# reaches ssh by exactly the same route as one added here. Same omission, and the same fix, as
# the bash-3.2 scan two blocks down already had to make for this file.
hits="$(lint_grep --strip-comments -E -e '(^|[^[:alnum:]_])-L[[:space:]]*[^[:space:]]' \
             -- cs193v "$PRIVATE/files/cs193v-ui.sh" \
        | grep -vE '\[ *!? *-L ' | grep -vE 'tmux[^|]*-L ' \
        | grep -vE '[-]L[[:space:]]*"?127[.]0[.]0[.]1:')"
assert_eq "ports:every-forward-binds-loopback" "" "$hits"

# ─── bash 3.2 compatibility ────────────────────────────────────────────────────
# macOS ships bash 3.2 and the launcher is the same script on every platform, so a bash 4
# construct is a Mac-only breakage that no Linux test run would ever surface.
# `coproc` joined the list while the supervisor was being written: it is bash 4, it is exactly
# what someone reaches for when wiring a long-lived reader to a long-lived writer, and the
# supervisor is that shape -- so this is the one place a Mac-only breakage would have been most
# tempting to introduce. verb_supervise uses `< <(...)` instead.
#
# AND files/cs193v-ui.sh IS SCANNED TOO, because the launcher SOURCES it -- so a bash 4
# construct in there is a Mac-only breakage by exactly the same route as one in the launcher
# itself. It was missing from this list for a while, and the file had already noticed: the note
# above run_timeout's poll branch explains that it ticks with `sleep 0.1` rather than
# `read -t 0.1` because "bash 3.2 cannot read -t 0.1 -- fractional timeouts are bash 4, and a
# static test forbids them, which makes that ban load-bearing rather than hygienic." The ban was
# real; the test was not reading the file obeying it. Now it is.
#
# AND files/cs193v-portwatch, since #337 gave it its first array. It runs on the image's bash 5,
# but 18-portwatch-fuzz.sh SOURCES it on the TAs' Macs, so a bash 4 construct in it fails the unit
# tier on exactly the machines this section is for. Until now that sourcing was the only thing
# holding it to 3.2, and a sourced file only fails on the lines a case happens to reach.
#
# AND .private/lib/export-tree.sh AND .private/release.sh, WHICH SHIP TO NOBODY (#232). They are
# on these lists anyway, because the constraint is not "does it ship" but "does it run on a TA's
# Mac": a release is cut there, and a TA settling VERIFICATION.md's by-hand sections runs
# make-tarball.sh there too. Nothing else would scan either -- the derived list below reaches only
# $PRIVATE/tests.
BASH4='declare -A|mapfile|readarray|coproc |\$\{[A-Za-z_]+,,\}|\$\{[A-Za-z_]+\^\^\}|[[:space:]]\|&[[:space:]]|&>>'
b4files=(cs193v "$PRIVATE/install-cs193v.sh" "$PRIVATE/course-install.sh" "$PRIVATE/install-utils.sh"
         "$PRIVATE/wsl-provision.sh" "$PRIVATE/files/cs193v-ui.sh" "$PRIVATE/files/cs193v-portwatch"
         "$PRIVATE/lib/export-tree.sh" "$PRIVATE/release.sh")
hits="$(lint_grep --strip-comments -E -e "$BASH4" -- ${b4files[@]+"${b4files[@]}"})"
assert_eq  "bash32:no-bash4-constructs" "" "$hits"

hits="$(lint_grep --strip-comments -E -e 'read[^|]*-t *0?\.[0-9]' -- ${b4files[@]+"${b4files[@]}"})"
assert_eq  "bash32:no-fractional-read-t" "" "$hits"

# The test suite itself has to run on bash 3.2, since the TAs use it on Macs to settle
# VERIFICATION.md §5.2/§5.3. The BASH4= assignment below is excluded, or the ban list
# matches its own definition.
#
# THE LIST IT SCANS IS THE DERIVED ONE, minus one suffix, and that is the whole convention.
# It used to be `tests/*.sh` plus `tests/lib/*.sh` -- top level only, .sh only -- which is a glob
# minus a convention and was already the right shape, but it still missed something: all seven
# extensionless command fakes under lib/. That is not a technicality on a Mac, where /bin/sh IS
# bash 3.2, so a bash 4 construct in a `#!/bin/sh` fake is a Mac-only breakage by exactly the
# route this rule exists to close. Measured when they were added: they trip nothing today.
# tests/tmux-harness/ stays exempt, now by the exemption list at the top of this file rather than
# by the glob's depth: that directory is copied into the container and run there, by the
# container's own bash 5 -- it never executes on the host, so bash 3.2 is not a constraint on it,
# and holding it to one would mean rewriting vendored code for a platform it will never see. Its
# host-side driver, 65-tmux.sh, is ours and is scanned.
#
# THE `-guest.sh` SUFFIX IS LOAD-BEARING, and it is the one thing still filtered by name here.
# lib/sandbox-guest.sh and lib/wine-guest.sh execute INSIDE a container, on its bash 5, and
# holding them to 3.2 would be holding them to a platform they never see -- the same argument as
# tmux-harness/ above. Anything new that runs in-container must carry that suffix or it will be
# scanned and will trip on legitimate bash 5. The list is b32files, built once beside the parse
# gate above and read by both, so the two rules cannot disagree about what runs where.
hits="$(lint_grep --strip-comments -E -e "$BASH4" -- ${b32files[@]+"${b32files[@]}"} | grep -v 'BASH4=')"
assert_eq  "bash32:tests-are-bash32-safe" "" "$hits"

# ─── the harness's scratch stays where the driver can see it ───────────────────
# EVERY SCRATCH PATH tmux-harness/ CREATES MUST BE UNDER $(hx_tmproot), because that root is
# what 65-tmux.sh cleans at both ends and what tmux:harness-left-no-scratch-in-the-container
# asserts on. A bare `mktemp` lands in /tmp/tmp.XXXXXX instead, which no hx-* glob ever sees --
# so it leaks into the container's writable layer and the runtime assertion stays green with it.
#
# MEASURED, and it is why this is a rule rather than a comment (#190): hx_teardown removed
# nothing at all, and three of the four leaks were exactly this shape -- suite.sh's GATED,
# FAKESUDO and LBTMP, 15 MB of fixture beside them, 230 MB accumulated across sixteen runs.
# The directory is deliberately not shellchecked (it is exempt from the file list at the top of
# this file, and shellcheck:tests says why) so review is the only other thing that would catch a
# fourth, and review did not catch the first three.
#
# NOT A BAN ON mktemp -- a line that names the root is fine, helper or not. What is forbidden
# is scratch the driver cannot find.
hits="$(lint_grep --skip-comments -e 'mktemp' \
             -- "$PRIVATE/tests/tmux-harness/suite.sh" "$PRIVATE/tests/tmux-harness/selftest.sh" \
        | grep -v 'hx_tmproot')"
assert_eq  "tmux:harness-scratch-stays-under-the-root" "" "$hits"

# ─── every inner tmux server is reachable from the harness's trap ──────────────
# suite.sh's cleanup() walks $INNER_SOCKS. A server started without being appended to that list
# is one nothing kills on a crash -- which is the state #190 found the file in: cleanup() killed
# the FIRST inner server and three more were started twelve hundred lines further down, shut
# down inline on the happy path only. A crash in one of those sections therefore left a live
# fixture process at the moment the scratch root was being removed.
#
# THE RUNTIME ASSERTIONS CANNOT CATCH THIS and that is why it is a rule. A fifth server added
# without registering it only leaks on a CRASH, so tmux:harness-left-no-scratch-in-the-container
# and tmux:no-fixture-process-outlived-the-harness are both green on every ordinary run with the
# hole wide open. The failure it produces is a survivor in someone else's suite, arriving as a
# flake -- the shape #34 describes at length.
#
# SET EQUALITY, NOT A SUBSTRING TEST, and deliberately: `case $registered in *"$SOCK"*)` is
# satisfied by "$SOCK2", so a check written that way would pass with the FIRST socket
# unregistered. Comparing both sides as sorted sets also catches the other direction, a name
# left on the list after its server was removed.
# ONE CHECKED READ FOR BOTH SIDES (#559), so the two sets cannot agree by both being empty.
sock_src="$(run_checker cat "$PRIVATE/tests/tmux-harness/suite.sh")"
sock_vars="$(died_in "$sock_src"; printf '%s\n' "$sock_src" \
             | grep -oE '^[A-Za-z_][A-Za-z0-9_]*="cs193v[^"]*\$\$"' \
             | sed 's/=.*//' | sort -u | do_tr '\n' ' ' | sed 's/ *$//')"
# Extraction asserted first, by the same rule as the installer doors below: an empty set
# would make the equality below true forever and mean nothing.
record "tmux:inner-sockets-found" "$sock_vars"
if [ -n "$sock_vars" ] && [ -z "$(died_in "$sock_vars")" ]; then
    pass "tmux:inner-sockets-were-found"
else fail "tmux:inner-sockets-were-found" \
          'no cs193v...$$ socket assignment in suite.sh -- did they move, or change shape?'; fi
registered="$(died_in "$sock_src"; printf '%s\n' "$sock_src" | grep 'INNER_SOCKS=' \
              | grep -oE '\$[A-Za-z_][A-Za-z0-9_]*' | sed 's/^\$//' \
              | grep -v '^INNER_SOCKS$' | sort -u | do_tr '\n' ' ' | sed 's/ *$//')"
assert_eq  "tmux:every-inner-socket-is-registered-for-cleanup" "$sock_vars" "$registered"
# ...and the list has to still be the thing cleanup() walks, or registering into it proves
# nothing. Cheap, and it is the half a rename would otherwise slip past.
assert_contains "tmux:cleanup-walks-the-socket-list" 'in $INNER_SOCKS' \
                "$(cat "$PRIVATE/tests/tmux-harness/suite.sh")"

# ─── the harness's event checks wait for the event, not for a while (#186) ─────
# Each of these eleven asserts that something HAPPENED -- a message appeared, a flag flipped, an
# app saw a mouse report -- and each used to be a fixed hx_settle followed by a one-shot
# hx_expect_*. A settle that turned out too short then failed the check instead of waiting for
# the screen. They poll now, and this keeps them polling: walking back from each check, the
# first wait or gesture found must be an hx_until / hx_until_ok / hx_until_ne / hx_wait. An
# hx_settle there is the bug coming back; a gesture there means nothing waits at all.
#
# NAMED, NOT DISCOVERED, because what separates an event check from a non-event one is meaning
# rather than syntax. Measured on the first assertion after each settle in the tree #186 was fixed
# on: "a non-absent hx_expect_* with a non-empty expectation" also flags the seven "stays in / does
# not move the view" checks (cmode "1", a state that must NOT change), and narrowing it to
# hx_expect_contains still flags three persistence checks ("leaves the box up", "outlives one
# spinner tick", "does not close itself"), where the duration IS the claim. Both would be false
# positives. So an event check after a settle -- first after it or further down -- is still
# review's to catch, and these eleven cannot quietly go back. The last three are #428's: hint
# checks that sit behind "copies NOTHING" checks, whose settle stays and is right for them.
settle_event_checks='a SHIFTED drag at a live prompt is answered rather than dropped
a SHIFTED double-click is answered too
a mouse-reporting app is detected as one
a drag inside a mouse-aware app still reaches the app
a SHIFTED drag inside a mouse-aware app still reaches the app
the mouse goes back to tmux when the app stops asking for it
a full-screen app is detected as one
the wheel goes back to tmux when the app leaves the alternate screen
a drag in the scrollback explains SHIFT+drag instead
double-clicking explains SHIFT+drag too
a drag at a live prompt explains SHIFT+drag'
hits="$(printf '%s\n' "$settle_event_checks" | awk '
    NR == FNR { want[++nw] = "\"" $0 "\""; next }
    { line[++nl] = $0 }
    END {
        for (k = 1; k <= nw; k++) {
            at = 0
            for (i = 1; i <= nl; i++)
                if (line[i] ~ /^[[:space:]]*hx_expect_/ && index(line[i], want[k])) { at = i; break }
            if (!at) { print "not found: " want[k]; continue }
            got = "nothing waits before it"
            for (j = at - 1; j > 0; j--) {
                t = line[j]
                if (t ~ /^[[:space:]]*#/) continue
                sub(/[[:space:]]#[[:space:]].*$/, "", t)
                if (t ~ /(^|[;[:space:]])hx_settle([;[:space:]]|$)/) { got = "hx_settle at line " j; break }
                if (t ~ /^[[:space:]]*hx_(until|until_ok|until_ne|wait)([[:space:]]|$)/) { got = ""; break }
                if (t ~ /^[[:space:]]*(cback|hx_(drag|multiclick|cmd|hex|str|type|enter|click|press|release|wheel_up|wheel_down|scroll_to))([[:space:]]|$)/) break
            }
            if (got != "") print "line " at " " want[k] ": " got
        }
    }' - "$PRIVATE/tests/tmux-harness/suite.sh")"
assert_eq  "tmux:event-checks-poll-rather-than-settle" "" "$hits"

# ─── no `| grep -q` where pipefail is on  (#402) ───────────────────────────────
# `grep -q` exits at its first match, and bash's printf writes a multi-line string one line per
# write(), because bash line-buffers its stdout. A writer descheduled after grep has gone dies of
# SIGPIPE on its next write, and pipefail makes the pipeline 141: false, although grep matched.
# Measured on suite.sh with strace delaying printf's writes from the 17th on: all six copy-mode
# checks failed with PIPESTATUS=141 0, and the danger loop passed a planted split-window binding.
# Feed grep a here-string, or drop -q and send its output to /dev/null so it reads to the end.
#
# THE SCOPE IS DERIVED. A `set ... pipefail` on an unindented line puts its whole file in scope,
# guarded or not. One that opens a subshell, `( set -o pipefail` or a `set` straight under a `(`,
# holds while the lines below stay indented at least as far as the `set`, which is how every such
# subshell here is written. Anywhere else, a function body or an `if` branch, it outlives its block,
# and the rule refuses rather than guess how far.
#
# WHAT A SCOPE SOURCES IS IN IT TOO, since a sourced function runs under its caller's options: that
# is how tmux-harness/lib.sh held six sites without saying pipefail anywhere. A relative path is
# followed only behind a variable or `$(...)` built from `dirname` of $0 or BASH_SOURCE, and an
# absolute one is an installed file, traced back through the Containerfile's install line. A source
# the rule cannot trace fails. A function that a subshell region calls is not followed.
#
# A STRING IS SCANNED AS CODE, because hx_until_ok evals one, and so is a trailing comment: telling
# one from a ` # ` inside a string would take a quote parser, and a false alarm is loud where a miss
# is silent. A whole-line comment is skipped.
pf_strip='function strip(s) { if (s ~ /^[ \t]*#/) return ""; sub(/[ \t]#([ \t].*)?$/, "", s); return s }'
pf_regions() {                        # pf_regions FILE -> "whole", "part START END", or "? LINE"
    awk "$pf_strip"'
    function lead(s) { match(s, /^[ \t]*/); return RLENGTH }
    { code = strip($0) }
    code !~ /[^ \t]/ { next }
    open && lead(code) < col { print "part", start, NR - 1; open = 0 }
    !open && !whole && code ~ /-[A-Za-z]*o[ \t]+pipefail/ {
        L = lead(code); up = ""
        for (k in last) if (k + 0 < L && (up == "" || k + 0 > up + 0)) up = k
        if (!match(" " code, /[^A-Za-z0-9_]set[ \t]([^;&|]*[ \t])?-[A-Za-z]*o[ \t]+pipefail/)) print "?", NR
        else if (substr(code, 1, RSTART - 1) ~ /\([ \t]*$/ ||
                 substr(code, 1, RSTART - 1) ~ /^[ \t]*$/ && up != "" && last[up] ~ /\([ \t]*$/) {
            open = 1; start = NR; col = RSTART - 1
        }
        else if (L == 0) whole = 1
        else print "?", NR
    }
    { L = lead(code); for (k in last) if (k + 0 > L) delete last[k]; last[L] = code }
    END { if (whole) print "whole"; else if (open) print "part", start, NR }' "$1"
}
pf_sources() {                        # pf_sources FILE [START END] -> "abs PATH", "rel PATH" or "? TEXT"
    awk -v a="${2:-1}" -v b="${3:-2147483647}" "$pf_strip"'
    { code = strip($0) }
    match(code, /^[ \t]*((local|readonly|export)[ \t]+)?[A-Za-z_][A-Za-z0-9_]*=/) &&
    code ~ /dirname[^|;]*(\$0|BASH_SOURCE)/ {
        v = substr(code, 1, RLENGTH - 1); sub(/^[ \t]*((local|readonly|export)[ \t]+)?/, "", v); own[v] = 1
    }
    NR < a || NR > b { next }
    match(";" code, /((;|&&|\|\||\{|\(|!)[ \t]*|[^A-Za-z0-9_](if|elif|then|do|else|while|until)[ \t]+)(\.|source)[ \t]+[^ \t]/) {
        o = substr(";" code, RSTART + 1); sub(/^[;&|{(! \t]*/, "", o)
        w = substr(";" code, RSTART + RLENGTH - 1); gsub(/["\047]/, "", w); k = "rel"
        if (w ~ /^\//) k = "abs"
        else if (substr(w, 1, 2) == "$(") {
            d = 0
            for (i = 1; i <= length(w); i++) {
                c = substr(w, i, 1)
                if (c == "(") d++; else if (c == ")" && --d == 0) break
            }
            if (substr(w, 1, i) !~ /dirname[^|;]*(\$0|BASH_SOURCE)/) k = "?"
            w = substr(w, i + 1)
        } else if (match(w, /^\$(\{[A-Za-z_][A-Za-z0-9_]*\}|[A-Za-z_][A-Za-z0-9_]*)/)) {
            v = substr(w, 2, RLENGTH - 1); gsub(/[{}]/, "", v)
            if (!(v in own)) k = "?"
            w = substr(w, RLENGTH + 1)
        }
        sub(/[ \t;].*$/, "", w)
        if (k == "?" || k == "rel" && sub(/^\//, "", w) == 0 || w == "" || w ~ /\$/) print "?", o
        else print k, w
    }' "$1"
}
pf_installed() {                      # pf_installed PATH -> the files/ entry the Containerfile installs there
    awk -v p="$1;" '{ for (i = 1; i < NF; i++) if ($(i + 1) == p && $i ~ /^\/tmp\/cs193v-files\//) {
        sub(/^\/tmp\/cs193v-files\//, "", $i); print $i; exit } }' "$PRIVATE/Containerfile"
}
pf_queue() {                          # pf_queue FILE [START END] -> adds what FILE sources there to pf_todo
    local k a r
    while read -r k a; do
        case "$k" in
            abs) r="$(pf_installed "$a")"; r="${r:+$PRIVATE/files/$r}" ;;
            rel) r="$(dirname -- "$1")/$a" ;;
            '?') r='' ;;
            *)   continue ;;
        esac
        if [ -n "$r" ] && [ -f "$r" ]; then pf_todo+=("$r")
        else printf '?\t%s sources %s, which this rule cannot trace to a file\n' "$1" "$a"; fi
    done <<EOF
$(pf_sources "$@")
EOF
}
# TAB-DELIMITED RECORDS AND AN ARRAY FOR THE QUEUE (#436). Both were spaces, so a file under a
# directory with a space in its name came apart in each: `read -r f a b` took half its path as f.
pf_scope() {                          # pf_scope FILE... -> "FILE\tSTART\tEND" per region, "?\tWHY" per gap
    local f k a b i=0 seen="$A_TAB"
    pf_todo=()
    for f in "$@"; do
        while read -r k a b; do
            case "$k" in
                whole) pf_todo+=("$f") ;;
                part)  printf '%s\t%s\t%s\n' "$f" "$a" "$b"; pf_queue "$f" "$a" "$b" ;;
                '?')   printf '?\t%s:%s turns pipefail on where this rule cannot tell how far it reaches\n' "$f" "$a" ;;
            esac
        done <<EOF
$(pf_regions "$f")
EOF
    done
    while [ "$i" -lt "${#pf_todo[@]}" ]; do
        f="${pf_todo[$i]}"; i=$((i + 1))
        case "$seen" in *"$A_TAB$f$A_TAB"*) continue ;; esac
        seen="$seen$f$A_TAB"
        printf '%s\t1\t%s\n' "$f" "$(awk 'END { print NR }' "$f")"
        pf_queue "$f"
    done
}
pf_scan() {                           # pf_scan FILE START END -> "FILE:LINE: TEXT" per piped grep -q
    PF_NAME="${1#"$REPO"/}" awk -v a="$2" -v b="$3" '
    BEGIN { f = ENVIRON["PF_NAME"] }
    NR < a || NR > b || /^[ \t]*#/ { next }
    { code = carry $0; carry = "" }
    code ~ /\\$/ { sub(/\\$/, "", code); carry = code " "; next }
    (" " code) ~ /[^|]\|[ \t]*$/ { carry = code " "; next }
    (" " code) ~ /[^|]\|&?[ \t]*([A-Za-z_][A-Za-z0-9_]*=[^ \t]*[ \t]+)*((command|env|sudo)[ \t]+)*\\?[ef]?grep[ \t]([^|;&)]*[ \t])?(-[A-Za-z]*q[A-Za-z]*|--quiet|--silent)([^A-Za-z0-9-]|$)/ {
        t = $0; sub(/^[ \t]+/, "", t); print f ":" NR ": " t
    }' "$1"
}
pf_violations() {                     # pf_violations FILE... -> one line per piped grep -q in scope
    local f a b
    while IFS="$A_TAB" read -r f a b; do
        case "$f" in
            '')  ;;
            '?') printf '%s\n' "${a#"$REPO"/}" ;;
            *)   pf_scan "$f" "$a" "$b" ;;
        esac
    done <<EOF
$(pf_scope "$@")
EOF
}
# Every file that so much as mentions pipefail; pf_regions decides which of them turn it on.
pf_files=()
while IFS= read -r f; do
    [ -n "$f" ] && pf_files+=("$f")
done <<PFFILES
$(find -L "$REPO/cs193v" "$PRIVATE" -type f ! -name '*.md' -exec grep -l pipefail {} + | LC_ALL=C sort)
PFFILES
pf_scope_txt="$(pf_scope ${pf_files[@]+"${pf_files[@]}"})"
# THE CHECKOUT'S PATH TAKEN OFF AS A STRING, not as a sed pattern, which every `.`, `[` and `|` in
# it would change the meaning of (#436). record() turns the tabs into spaces.
record "pipefail:scope" "$(printf '%s\n' "$pf_scope_txt" | PF_REPO="$REPO/" awk '
    { r = ENVIRON["PF_REPO"]; out = ""
      while ((i = index($0, r)) > 0) { out = out substr($0, 1, i - 1); $0 = substr($0, i + length(r)) }
      print out $0 }' | do_tr '\n' ';')"
# THE FIVE SHAPES THE DERIVATION HAS TO REACH, probed rather than counted, as the shell file list at
# the top of this file is: a file that sets it unindented, a library it sources by a relative path,
# one sourced by its installed path, a `( set -o pipefail` and a `set` straight under a `(`.
pf_reach() {                          # pf_reach PATH whole|part -> 0 if the scope holds PATH that way
    local f a b
    while IFS="$A_TAB" read -r f a b; do
        [ "$f" = "$PRIVATE/$1" ] || continue
        case "$2:$a" in whole:1) return 0 ;; part:1) ;; part:*) return 0 ;; esac
    done <<EOF
$pf_scope_txt
EOF
    return 1
}
for pf_probe in tests/tmux-harness/suite.sh:whole tests/tmux-harness/lib.sh:whole \
                files/cs193v-ui.sh:whole tests/00-release-gates.sh:part lib/export-tree.sh:part; do
    if pf_reach "${pf_probe%:*}" "${pf_probe#*:}"; then pass "pipefail:the-scope-reaches-$pf_probe"
    else fail "pipefail:the-scope-reaches-$pf_probe" \
              "${pf_probe%:*} is not in the derived scope as $pf_probe -- has the derivation stopped reaching it?"; fi
done
assert_eq "pipefail:no-piped-grep-q-where-pipefail-is-on" "" \
          "$(pf_violations ${pf_files[@]+"${pf_files[@]}"})"

# AND THE RULE GOES RED WHERE IT SHOULD, and only there. The pipefail line is assembled, so this
# file does not put its own specimens in scope.
pf_tmp="$(new_tmpdir)"
pf_on="set -uo pipe""fail"
{ printf '#!/bin/bash\n%s\n' "$pf_on"
  printf '%s\n' 'HERE="$(cd "$(dirname "$0")" && pwd)"' '. "$HERE/lib.sh"' \
         "# printf '%s\n' \"\$x\" | grep -q y" "printf '%s\n' \"\$x\" | grep -q y" \
         'grep -q y <<< "$x"' 'foo | grep y >/dev/null' 'foo || grep -q y f' 'foo | grep -c y' \
         'foo |' '  grep -qE y' 'hx_until_ok "hx_cap $S | grep -qF x" 6' 'foo | grep -E -q y' \
         'foo | LC_ALL=C grep --quiet y' "echo '#{x}' | grep -Fxq y" 'echo ok   # foo | grep -q y' \
         'foo | \' '  grep -q y' 'foo | command grep -q y' 'x=" # y"; foo | grep -q z'
} > "$pf_tmp/top.sh"
printf 'foo | grep -q y\n' > "$pf_tmp/lib.sh"
printf 'foo | grep -q y\n' > "$pf_tmp/sub.sh"
printf 'foo | grep -q y\n' > "$pf_tmp/lib2.sh"
printf 'foo | grep -q y\n' > "$pf_tmp/none.sh"
{ printf '%s\n' 'HERE="$(dirname "$0")"' 'foo | grep -q y'; printf 'if ( %s\n' "$pf_on"
  printf '%s\n' '     . "$HERE/sub.sh"' '     foo | grep -q y ); then' '    :' 'fi' 'foo | grep -q y'
} > "$pf_tmp/part.sh"
printf '[ -n "$x" ] && %s\nfoo | grep -q y\n' "$pf_on" > "$pf_tmp/cond.sh"
{ printf '%s\n' "$pf_on"
  printf '%s\n' 'D="$(dirname "${BASH_SOURCE[0]}")"' 'if source "$D/lib2.sh"; then :; fi'
} > "$pf_tmp/src.sh"
pf_lines() { (cd "$pf_tmp" && pf_violations "$@") | cut -d: -f1,2 | LC_ALL=C sort -t: -k1,1 -k2,2n \
             | do_tr '\n' ' ' | sed 's/ *$//'; }
assert_eq "pipefail:the-rule-flags-each-piped-grep-q-in-scope-and-nothing-else" \
          "./lib.sh:1 ./lib2.sh:1 ./sub.sh:1 cond.sh:2 part.sh:5 top.sh:6 top.sh:12 top.sh:13 top.sh:14 top.sh:15 top.sh:16 top.sh:17 top.sh:19 top.sh:20 top.sh:21" \
          "$(pf_lines top.sh part.sh none.sh cond.sh src.sh)"
# ...AND REFUSES WHAT IT CANNOT PLACE: a `set` in a function body, a source through a variable it
# cannot see, through one that is not the file's own directory, and through the working directory.
printf 'f() {\n    %s\n}\n' "$pf_on" > "$pf_tmp/fn.sh"
printf '%s\n. "$UI"\n' "$pf_on" > "$pf_tmp/lost.sh"
printf '%s\n. "$OTHER/lib.sh"\n' "$pf_on" > "$pf_tmp/other.sh"
printf '%s\n. ./lib.sh\n' "$pf_on" > "$pf_tmp/cwd.sh"
pf_gaps="$(cd "$pf_tmp" && pf_violations fn.sh lost.sh other.sh cwd.sh)"
assert_eq "pipefail:what-the-rule-cannot-place-fails-rather-than-shrinking-the-scope" \
          "fn.sh:2 lost.sh other.sh cwd.sh" "$(printf '%s\n' "$pf_gaps" | cut -d' ' -f1 | do_tr '\n' ' ' | sed 's/ *$//')"
assert_contains "pipefail:a-refusal-names-the-source-it-could-not-trace" '. "$OTHER/lib.sh"' "$pf_gaps"
# ...AND FROM A HOSTILE PATH (#436), named whole. The cases above run inside $pf_tmp with relative
# names, which is exactly what hid a queue split on spaces, records read back on spaces, and an
# awk -v that rewrote the backslash in a file's name.
pf_sp="$pf_tmp/$HOSTILE_NAME"
mkdir -p "$pf_sp"
{ printf '#!/bin/bash\n%s\n' "$pf_on"
  printf '%s\n' 'HERE="$(cd "$(dirname "$0")" && pwd)"' '. "$HERE/lib.sh"' 'foo | grep -q y'
} > "$pf_sp/top.sh"
printf 'foo | grep -q y\n' > "$pf_sp/lib.sh"
pf_sp_out="$(pf_violations "$pf_sp/top.sh")"
assert_contains "pipefail:a-hostile-path-is-scanned-whole"         "$pf_sp/top.sh:5:" "$pf_sp_out"
assert_contains "pipefail:a-hostile-path-is-followed-into-its-lib" "$pf_sp/lib.sh:1:" "$pf_sp_out"
rm -rf "$pf_tmp"

# ─── every throwaway container the suite starts is labelled as ours ────────────
# The live tier tells its own containers from a colleague's by a label, because a `podman run --rm`
# with no --name gets a name podman chose and there is nothing else to go on (#74, and VT_LABEL in
# lib/assert.sh). One `podman run` written without it reopens the hole INVISIBLY: the container
# lives for seconds, it reddens somebody else's run rather than the run that wrote it, and it
# arrives as a flake. So the rule is checked here rather than trusted to review.
#
# ONLY THE SUITES THAT DRIVE REAL PODMAN, which is what the tier line names. 30-launcher-shim.sh
# is excluded on purpose and by construction: it runs against a fake podman on PATH, creates
# nothing, and legitimately says "podman run" as an assertion needle.
#
# `--label` rather than `$VT_RUN` is the thing looked for, so that the one line which spells the
# label out passes on its own terms and a future second runner can too.
# lib/sandbox.sh IS ON THIS LIST, and it has to be: the install tier's `podman run` lives in
# the library rather than in the suite, so a list built only from suite files checked nothing
# at all for that tier. `install` joins the case arm for the same reason -- a new tier is
# silently exempt from this rule otherwise, which is how the hole reopens without anyone
# editing the rule.
real_podman=("$PRIVATE/tests/lib/assert.sh" "$PRIVATE/tests/lib/sandbox.sh")
for f in "$PRIVATE"/tests/[0-9][0-9]-*.sh; do
    case "$(sed -n 's/^#[[:space:]]*TIER:[[:space:]]*\([a-z]*\).*/\1/p' "$f" | head -1)" in
        image|container|live|install) real_podman+=("$f") ;;
    esac
done
bare="$(lint_grep --skip-comments -e 'podman run' -- ${real_podman[@]+"${real_podman[@]}"} | grep -v -- '--label')"
assert_eq "throwaways:every-podman-run-is-labelled-as-ours" "" "$bare"

# ─── no cheap-lane suite writes a fixed path in /tmp  (#379) ───────────────────
# /tmp is one directory for everybody on the machine, and CS193V_INSTANCE does not namespace it.
# So a suite that writes /tmp/NAME on the host shares NAME with every concurrent run of itself,
# and its verdict depends on another checkout's activity -- the rule the label check above
# enforces for containers. 18-portwatch-fuzz.sh wrote /tmp/pwstate.txt and /tmp/pw.err. Measured:
# two parallel runs went red 4 times in 40, on the round trip and --show, having read the other
# run's state file or none. A leftover it could not write made it red every time -- or, for
# pw.err, green without the scan ever running. Host scratch belongs under new_tmpdir.
#
# THE CHEAP LANE -- static, unit and shim -- ASKED OF `run-tests.sh --list`, which is the one place
# a TIER line becomes a lane, rather than a third copy of its sed: that copy would also miss its
# default, which runs a suite with no TIER line as static. The cheap lane runs on the host with no
# container; the podman lane writes /tmp/... inside one, whose /tmp is its own. Suites only:
# lib/ is shared with the podman lane (sandbox.sh, wine.sh), and no host-side helper writes /tmp.
#
# TWO SHAPES, both of which the bug had. A redirection: every operator that opens a file for
# writing (> >> >| &> >& N> <>), with or without a space or a quote before the path. And /tmp/NAME
# assigned at the start of a statement, which is how PW_STATE=/tmp/pwstate.txt reached
# `> "$PW_STATE"`. A /tmp that is neither is not this rule's business: 16-args-parse.sh's
# TMPDIR=/tmp/ is the input under test, 13-term-class.sh's TMUX=/tmp/x,1,0 is an argument, and
# `${TMPDIR:-/tmp}` never matches, because /tmp/ has to follow the operator or the `=`.
# ONE PATH PER LINE, THEN ONE ARRAY ELEMENT PER PATH (#432). This was a space-separated string
# handed to grep unquoted, under `|| true`. Measured from a checkout whose path holds a space:
# every path split into pieces that did not exist, grep exited 2, and the rule compared "" with ""
# and passed -- with a literal /tmp/ write planted in 12-run-timeout.sh.
# THE DIRECTORY GOES IN THROUGH ENVIRON, NOT -v (#437): awk -v rewrites backslash escapes in the
# value, so a checkout under `a\tb` printed a TAB there and the list named nothing that existed.
fixed_tmp_list="$(NO_COLOR=1 "$PRIVATE/tests/run-tests.sh" --list 2>/dev/null \
                  | FT_DIR="$PRIVATE/tests" awk '$1 == "cheap" { print ENVIRON["FT_DIR"] "/" $3 }')"
# One suite per tier, so a list that came back empty -- or lost a tier -- cannot pass the rule
# below having read nothing.
for probe in 10-static.sh 18-portwatch-fuzz.sh 30-launcher-shim.sh; do
    if printf '%s\n' "$fixed_tmp_list" | grep -qxF -- "$PRIVATE/tests/$probe"; then
        pass "fixed-tmp:the-cheap-lane-reaches-$probe"
    else
        fail "fixed-tmp:the-cheap-lane-reaches-$probe" \
             "run-tests.sh --list does not put $probe in the cheap lane -- has its TIER line moved?"
    fi
done
# Read through lint_grep --skip-comments, so a file grep cannot open fails the verdict.
ft_tmp="$(new_tmpdir)"
# A SPECIMEN THAT MUST BE FOUND, on the same list as the suites, so a green verdict is one grep
# reached. It is #379's own two lines, under HOSTILE_NAME, which is what a list that word-splits
# cannot hand over whole. ASSEMBLED, because this file is on that list too.
ft_specimen="$ft_tmp/$HOSTILE_NAME/planted.sh"
mkdir -p "${ft_specimen%/*}"
ft_root='/tmp'
{ printf '    pw_scan_text "$1" "$2" 2>%s/pw.err || true\n' "$ft_root"
  printf 'PW_STATE_WAS="$PW_STATE"; PW_STATE=%s/pwstate.txt\n' "$ft_root"
} > "$ft_specimen"
fixed_tmp_files=()
while IFS= read -r f; do
    [ -z "$f" ] || fixed_tmp_files+=("$f")
done <<FIXEDTMP
$fixed_tmp_list
$ft_specimen
FIXEDTMP
ft_raw="$(lint_grep --skip-comments -E -e "(<>|>>?[|&]?)[[:space:]]*[\"']?/tmp/" \
           -e "(^|[;&|(]|[[:space:]](then|do|else))[[:space:]]*((local|export|readonly)[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=[\"']?/tmp/[^[:space:]\"']" \
           -- ${fixed_tmp_files[@]+"${fixed_tmp_files[@]}"})"
case "$ft_raw" in
    *"$ft_specimen:1:"*"$ft_specimen:2:"*) pass "fixed-tmp:the-scan-finds-a-planted-write" ;;
    *) fail "fixed-tmp:the-scan-finds-a-planted-write" \
            "the scan did not report both lines of $ft_specimen" ;;
esac
hits="$(printf '%s\n' "$ft_raw" | grep -vF -- "$ft_specimen:")"
assert_eq "fixed-tmp:no-cheap-lane-suite-writes-a-literal-tmp-path" "" "$hits"
rm -rf "$ft_tmp"

# ─── one door for running the installer on the host ────────────────────────────
# install-cs193v.sh is the one script in this repo that changes a machine, and the suite
# runs it FOR REAL -- against a fake podman, but with real mkdir, real tar and real chmod.
# Those three need no privilege, so the only thing standing between a case and the
# developer's own home directory is where $DIR comes from.
#
# CS193V_DIR IS NOT ENOUGH, and that is why this rule exists rather than a comment.
# choose_dir returns immediately when CS193V_DIR is set, so any case that wants to reach
# its MENU -- the typed path, the empty-input fallback, the ~/ expansion -- has to leave it
# unset, and DEFAULT_DIR is then $HOME/cs193v. Until installer_host existed, the only
# reason no case had ever written there was that all four of them happened to spell
# CS193V_DIR out by hand: a habit, one new call site away from being broken.
#
# So: only the named doors in lib/podman-shim.sh may start the installer -- installer_host,
# installer_tty, installer_pipe and installer_job -- and each sets HOME as well. `bash -n` is
# excluded because it parses without executing, which is a syntax check and not a run.
# THE NEEDLE IS ASSEMBLED TAIL-FIRST, and that is not style: written out in one piece it
# would match this very line and the rule would fail on its own definition forever. With
# the two halves in this order the line contains "install" BEFORE "bash ", which the
# pattern -- bash first -- cannot match. The bash 3.2 ban list above has the same problem
# and solves it by naming its files rather than globbing them.
door_tail='install'; door_head='bash '
# A CALL THAT PASSES AN ARGUMENT IS EXCLUDED (#232), and what makes that safe is a property of the
# file rather than a hope about the call site: the bootstrap dispatches `case "${1:-}"` above the
# TOOL= line and above the mktemp, and EVERY arm of it exits -- the verb, and the catch-all for
# anything unknown. So an invocation carrying an argument reads a directory or prints a refusal and
# stops: it cannot reach $HOME, cannot download and cannot install. Three assertions hold that
# together: bootstrap:the-verb-dispatches-before-anything-else,
# bootstrap:every-verb-arm-exits and bootstrap:an-unknown-argument-exits.
#
# THE NEEDLE STILL REQUIRES THE ARGUMENT, not merely the filename. `bash "$PRIVATE/install-...sh"`
# with nothing after it is the invocation that installs, and it is exactly what this rule exists to
# catch -- excluding on the FILENAME alone would have excused it.
#
# `wine_argv_count` is excluded for the same reason as `bash -n`: it is not a way to start
# anything. It greps the argv log the Windows fakes wrote, and since issue #93 the handoff line
# in that log IS `wsl.exe -d CS193V -e bash /tmp/install-cs193v.sh` -- so any assertion pinning
# that call contains "bash " before "install" and matches this needle exactly. Narrowing the
# needle instead would weaken the rule for the case it exists for; a case that really did start
# the installer would not be doing it inside a count of logged arguments.
bare="$(lint_grep --skip-comments -e "$door_head.*$door_tail" -- "$PRIVATE"/tests/[0-9][0-9]-*.sh \
        | grep -v 'bash -n' | grep -v 'wine_argv_count' \
        | grep -v -- 'install-cs193v.sh" -' \
        | grep -vE 'installer_host|installer_tty|installer_pipe|installer_job')"
assert_eq "installer-door:no-other-way-to-start-it" "" "$bare"

# And the door has to do the thing it exists for. Extraction asserted first: an empty
# function body would satisfy every grep below it forever.
door="$(sed -n '/^installer_host()/,/^}$/p' "$PRIVATE/tests/lib/podman-shim.sh")"
if [ "$(printf '%s' "$door" | grep -c '.')" -ge 4 ]; then pass "installer-door:extractable"
else fail "installer-door:extractable" "could not find installer_host in lib/podman-shim.sh"; fi
assert_contains "installer-door:redirects-HOME"        'HOME=' "$door"
assert_contains "installer-door:puts-the-shim-first"   'PATH="$SHIM' "$door"

# The pty door is a second copy of the same rule, for the reason its own comment gives, so
# the agreement is asserted rather than assumed.
ttydoor="$(sed -n '/^installer_tty()/,/^}$/p' "$PRIVATE/tests/lib/podman-shim.sh")"
if [ "$(printf '%s' "$ttydoor" | grep -c '.')" -ge 4 ]; then pass "installer-door:tty-extractable"
else fail "installer-door:tty-extractable" "could not find installer_tty"; fi
assert_contains "installer-door:tty-redirects-HOME"      'HOME=' "$ttydoor"
# QUOTED, and the needle says so (#141): this string is re-parsed by `sh -c` inside ptyrun.py,
# so an unquoted $PATH word-splits on any host whose PATH has a space in it -- and through
# sh_quote, since a bare '...' ends at a `'` (#436). The behavioural half of this lives in
# 14-test-harness.sh, which injects both and drives the door through them.
assert_contains "installer-door:tty-puts-the-shim-first" 'sh_quote "HOME=$SHIM/home" "PATH=$SHIM:' "$ttydoor"

# And the third, which carries the script on stdin the way `curl | bash` does (#297). Same two
# properties, asserted the same way and for the same reasons; the extraction guard first, because
# an empty body satisfies every grep under it forever.
pipedoor="$(sed -n '/^installer_pipe()/,/^}$/p' "$PRIVATE/tests/lib/podman-shim.sh")"
if [ "$(printf '%s' "$pipedoor" | grep -c '.')" -ge 4 ]; then pass "installer-door:pipe-extractable"
else fail "installer-door:pipe-extractable" "could not find installer_pipe"; fi
assert_contains "installer-door:pipe-redirects-HOME"      'HOME=' "$pipedoor"
assert_contains "installer-door:pipe-puts-the-shim-first" 'sh_quote "HOME=$SHIM/home" "PATH=$SHIM:' "$pipedoor"
# AND IT REALLY PIPES. A door that quietly became `bash '$script'` would still satisfy everything
# above while testing the case that already had two doors -- and every piped assertion under it
# would go green against a seekable script, which is the one thing they are not about.
assert_contains "installer-door:pipe-feeds-the-script-on-stdin" 'cat $(sh_quote "$script") |' "$pipedoor"

# And the fourth, the installer as a job on a pty, typed at when a case decides (#543): a thin
# installer_job around fg_start. Same two properties, the same way -- each as an argument of its own
# to env, which no shell parses again (#436).
jobdoor="$(sed -n '/^installer_job()/,/^}$/p' "$PRIVATE/tests/lib/podman-shim.sh")"
if [ "$(printf '%s' "$jobdoor" | grep -c '.')" -ge 4 ]; then pass "installer-door:job-extractable"
else fail "installer-door:job-extractable" "could not find installer_job"; fi
assert_contains "installer-door:job-redirects-HOME"      '"HOME=$SHIM/home"' "$jobdoor"
assert_contains "installer-door:job-puts-the-shim-first" '"PATH=$SHIM:$PATH"' "$jobdoor"

# ─── nothing may infer a pty child's pid from the process tree again (#151) ────
# THE PREMISE THAT MADE THIS NECESSARY. lib/ptyrun.py used to claim that `sh -c 'simple command'`
# exec-optimises, so `pgrep -P` on the pty owner names the command. It is not a property any
# shell specifies: bash-as-sh drops it on any redirection, Ubuntu's dash 0.5.12 never had it,
# Apple's dash-16 does, and ksh93 turns `sleep 30` into a builtin with no process at all. Three
# sites walked the tree on that basis; one went red on Ubuntu and one went SILENTLY GREEN.
#
# So the rule is now structural: a line that backgrounds ptyrun.py may not be followed by a
# `pgrep -P` on the pid it captured. The pid comes from lib/pty-announce, through
# lib/portable.sh's pty_inner_pid. The behavioural half is in 14-test-harness.sh, which asserts
# the announce channel under the host's own shell AND under lib/sh-fake.
# ONE EXEMPTION, NAMED RATHER THAN GLOBBED AWAY. 14-test-harness.sh is where the tree's shape is
# the SUBJECT: it reads the owner's direct child on purpose, to record what this host's shell did
# and to prove lib/sh-fake really interposed. Excluding the file that tests the rule is the point,
# not a loophole. run-tests.sh was the other, for a kill_tree that walked parentage to reap its
# background lane. It signals that lane's process group now (#463), and walks parentage only to
# find what of the lane has left the group -- recursively, in awk over one `ps` table, which is the
# reaping this rule always let pass and not a `pgrep -P` it would see. A `pgrep -P` back in it is.
#
# COMMENTS ARE SKIPPED BY lint_grep, ON grep's OWN N:LINE (#436). This was `grep -rn` over the
# absolute tree piped through `grep -vE ':[[:space:]]*#'`, which a checkout path holding `:#`
# matches on every line -- so it dropped every hit, and a grep that could not read passed as well.
# And THIS FILE IS EXCLUDED FROM ITS OWN SEARCH, because the pattern is in the search's own source
# line -- the same self-match lib/assert.sh warns about for `pgrep -f` through E(), where a check
# "reports the thing it is looking for as present because it is looking for it" (#34).
#
# SHELL FILES ONLY. Only shell code can capture `$(pgrep -P ...)` into a pid; the other two hits
# are prose in lib/ptyrun.py's docstring, describing the premise this change deleted. That ptyrun
# itself cannot grow a tree walk is asserted separately, below.
tests_sh=()
while IFS= read -r f; do
    [ -n "$f" ] && tests_sh+=("$f")
done <<TESTS_SH
$(find "$PRIVATE/tests" -type f -name '*.sh' | LC_ALL=C sort)
TESTS_SH
pty_pgrep="$(lint_grep --skip-comments -e 'pgrep -P' -- ${tests_sh[@]+"${tests_sh[@]}"} \
             | grep -vE '^\.private/tests/(10-static|14-test-harness)\.sh:')"
assert_eq "ptyrun-pid:nothing-walks-the-tree-for-a-pty-child" "" "$pty_pgrep"
# AND ptyrun ITSELF STAYS OUT OF THE PROCESS TABLE. It knows the pid it forked and has no business
# inferring any other; a tree reader in here would need a per-platform backend (/proc on Linux,
# `ps` or libproc on macOS) and would have to decide WHEN to look, which is the unanswerable half
# of #151 -- between fork and exec, "a shell with no children" means either "about to exec" or
# "about to fork", and telling them apart is waiting for a non-event.
# THE DOCSTRING IS STRIPPED FIRST, because it names `pgrep` and `/proc` on purpose -- it is where
# the premise this change deleted is written down, and a rule that could not survive its own
# explanation would just get the explanation deleted instead.
ptyrun_src="$(run_checker sed '1,/^"""$/d' "$PRIVATE/tests/lib/ptyrun.py")"
assert_not_match "ptyrun-pid:ptyrun-does-not-read-the-process-table" \
                 '(import subprocess|/proc/|pgrep|Popen)' "$ptyrun_src"

# ─── AND EVERY PTY THIS SUITE BUILDS HANDS ITS COMMAND A DEFAULT SIGHUP ───────
# BOTH FILES, AND STATICALLY, because only one of them can be caught behaving badly.
# `SIG_IGN` survives fork AND execve and a shell cannot arm a trap for a signal already ignored
# when it started, so an ancestor that ignores SIGHUP -- `nohup` is the obvious way in -- reaches
# the command inside the pty and silently un-arms its `trap ... HUP`. That is not hypothetical:
# with the suite run under `nohup`, 14-test-harness.sh's polite close reported nothing (251 pass
# 6 fail against 257/0) and 70-sighup.sh's launcher never tore anything down (20 pass 5 fail
# against 25/0), both for the whole of a working day, and it was read as load three times.
#
# 14-test-harness.sh arranges the ignore and asserts the BEHAVIOUR for ptyrun.py, which is the
# stronger test and the one that would catch a reset that ran in the wrong place. ptydrive.py
# cannot have that: every caller reaches it through `timeout`, which resets inherited ignores
# before exec, or across the container boundary, which starts a clean disposition table -- both
# measured -- so the line there is unreachable by any behavioural test and this is the only thing
# that can notice it leaving. Which is exactly the shape a silent regression takes.
for pty_sig_file in ptyrun.py ptydrive.py; do
    assert_match "pty-sighup:${pty_sig_file%.py}-hands-its-child-a-default-sighup" \
                 'signal\.signal\(signal\.SIGHUP, signal\.SIG_DFL\)' \
                 "$(cat "$PRIVATE/tests/lib/$pty_sig_file")"
done

# AND ptydrive.py STAYS OFF stdout AND stderr. lib/setup-git-shim.sh's sg_run ends `2>&1`, so that
# process's stderr IS the transcript under test: one line of ours in it would be read by every
# assertion in 35-setup-git-shim.sh, counted by its 80-column row lint, and searched for the
# token. Everything it has to say goes to $CS193V_DRIVE_REPORT. The two `usage:`/`cannot exec`
# writes are the deliberate exceptions ptyrun.py records -- a transcript that is silent about an
# unreachable shell is the shape that makes ~125 negative assertions pass vacuously.
ptydrive_says="$(run_grep -nE '(sys\.(stdout|stderr)\.write|print\()' \
                 "$PRIVATE/tests/lib/ptydrive.py" | grep -v 'usage: ptydrive')"
assert_eq "ptydrive:says-nothing-on-the-transcript" "" "$ptydrive_says"

# AND THE FIXTURE'S TWO LOAD-BEARING LINES STAY. lib/sh-fake exists to interpose a shell, and two
# details make it a faithful one rather than a misleading one: POSIX gives an asynchronous list's
# stdin /dev/null BEFORE explicit redirections, so without the `<&3` the command gets NO TERMINAL
# and every tty-dependent assertion behind the fixture measures a launcher refusing for want of
# one; and fd 3 left open leaks into the command, where lib/shared.sh's convention has 3 and 4
# held by run-tests.sh. Asserted for the same reason lib/sudo-fake's missing exec branch is: a
# plausible simplification would leave the assertions that use this file green and empty.
shfake="$(run_checker cat "$PRIVATE/tests/lib/sh-fake")"
assert_contains "sh-fake:saves-stdin"        'exec 3<&0' "$shfake"
assert_contains "sh-fake:restores-stdin"     '<&3' "$shfake"
assert_contains "sh-fake:closes-fd3-in-the-child" '3<&-' "$shfake"
assert_contains "sh-fake:really-forks"       '& kid=$!' "$shfake"
# AND IT MUST NOT EXEC, which is the one edit that would silently turn it into a passthrough --
# mutation-tested: with it reduced to `exec /bin/sh -c "$2"` both announce assertions in
# 14-test-harness.sh still PASS, and only the interposition control there goes red.
assert_not_match "sh-fake:has-no-exec-of-the-command" '(^|[[:space:]])exec[[:space:]]+/bin/sh' "$shfake"

# pty_start BUILDS A STRING FOR ptyrun, so it is a third copy of the #141 rule: every argument it
# interpolates is single-quoted, because ptyrun's own `/bin/sh -c` parses that string again.
# Measured: unquoted, a $REPO containing a space dies with `/bin/sh: /.../Keith: No such file or
# directory` -- and WSL's interop.appendWindowsPath plus a spacey $HOME make that ordinary.
ptystart="$(sed -n "/^pty_start()/,/^}$/p" "$PRIVATE/tests/lib/portable.sh")"
if [ "$(printf '%s' "$ptystart" | grep -c '.')" -ge 4 ]; then pass "pty-start:extractable"
else fail "pty-start:extractable" "could not find pty_start in lib/portable.sh"; fi
assert_contains "pty-start:single-quotes-what-it-interpolates" 'sh_quote "$PT_LIB/pty-announce" "$@"' "$ptystart"
assert_contains "pty-start:hands-the-pidfile-through-the-environment" 'CS193V_PTY_PIDFILE=' "$ptystart"
# AND IT PREPENDS THE WRAPPER ITSELF. This was a caller's job for one revision and two of the
# three callers forgot it; the point of the fix is a pid channel guaranteed by the interface
# rather than remembered at each site.
assert_contains "pty-start:runs-the-command-through-pty-announce" 'pty-announce' "$ptystart"

# ─── ...AND THE SECOND SHAPE IT CAN BUILD, WHICH IS A SHAPE AND NOT A PID (#134) ───
# WHY THERE ARE TWO PATHS AT ALL. The pid channel above says WHICH pid the command is. 70-sighup's
# §1c needs the command to BE the pty's session leader -- the shape an OS-native shortcut makes --
# and through `sh -c` that is the host shell's decision: dash 0.5.12 never exec-optimises, so the
# shell is the leader and §1c degrades into a second copy of §1b. CS193V_PTY_NOSHELL passes ARGV
# and has ptyrun exec it, so no shell is consulted and the shape is ours. The BEHAVIOUR is
# asserted in 14-test-harness.sh, under the host's shell and under lib/sh-fake; these are the
# structural halves no behavioural test can see.
#
# COMMENTS STRIPPED FIRST, the reason the run_timeout drain gates give below: the comments in this
# function quote the needles counted here AND the spellings that do not work, so an unstripped
# body counts prose and passes with either branch deleted. sed BLANKS rather than deletes, so the
# order check keeps its line numbers.
ptystart_code="$(printf '%s\n' "$ptystart" | sed 's/^[[:space:]]*#.*//')"
assert_contains "pty-start:has-a-shell-free-branch" 'CS193V_PTY_NOSHELL' "$ptystart_code"
# BOTH SHAPES THROUGH THE WRAPPER, and the COUNT is what says so: #151's fix is a pid channel
# guaranteed by the INTERFACE, not remembered once per branch. Drop it from the argv branch and
# §1c reports the instrument instead of the shape.
assert_eq "pty-start:both-shapes-run-through-pty-announce" "2" \
          "$(printf '%s\n' "$ptystart_code" | grep -cF 'pty-announce' || true)"
# ...AND ONLY THE SHELL BRANCH QUOTES. #141 is INAPPLICABLE to an argv rather than relaxed:
# nothing re-parses it, so a quote added for symmetry becomes a literal byte of argv[0] and the
# exec answers ENOENT -- in the container tier only, which is where it would be found.
assert_eq "pty-start:only-the-shell-branch-quotes-what-it-interpolates" "1" \
          "$(printf '%s\n' "$ptystart_code" | grep -cF 'sh_quote' || true)"
# ONE BACKGROUNDED INVOCATION FOR BOTH, so the pidfile, the keystroke feed and $! cannot drift
# between the shapes -- three properties the assertions above and in 14-test-harness.sh assume.
assert_eq "pty-start:one-backgrounded-invocation-for-both-shapes" "1" \
          "$(printf '%s\n' "$ptystart_code" | grep -cF '"$PT_LIB/ptyrun.py"' || true)"

# ─── ptyrun KEEPS ITS SHELL PATH: DUAL, NOT A REPLACEMENT ─────────────────────
# 14-test-harness.sh drives `test -t 0 && echo ISTTY` through it, which no argv can express, and
# lib/sh-fake is reachable only through CS193V_PTY_SHELL. A "simplification" to one path would
# leave most of this looking fine -- the ISTTY drive fails loudly, but the ~125 negative
# assertions behind these helpers all pass on an empty transcript.
assert_contains "ptyrun:still-hands-a-string-to-a-shell" '[shell, "-c", cmd]' "$ptyrun_src"
assert_contains "ptyrun:has-a-shell-free-path"           'CS193V_PTY_NOSHELL' "$ptyrun_src"
# AND THE TWO SHAPES REFUSE EACH OTHER BEFORE THE FORK. They are complements -- job mode puts a
# leader ABOVE the command, this puts the command in that place -- and after the fork a refusal
# would already have built a session leader and a master for somebody else to clean up. The
# behaviour is asserted in 14-test-harness.sh; the PLACEMENT is what only this can see.
# THE WHOLE STATEMENT AS THE NEEDLE, not `pty.fork()`, and this is not fussiness: $ptyrun_src is
# stripped of the MODULE docstring and of `#` comments, but python's per-function docstrings are
# neither -- and _close_politely's says "pty.fork() makes the child a session leader", forty lines
# above the call. Measured: the loose needle put the fork at line 87 and reported this gate red
# against correct code, which is a check accusing the wrong thing rather than failing to check.
ptyrun_code="$(printf '%s\n' "$ptyrun_src" | sed 's/^[[:space:]]*#.*//')"
pn_at() { printf '%s\n' "$ptyrun_code" | grep -nF -- "$1" | head -1 | cut -d: -f1; }
pn_ref="$(pn_at 'if noshell and job:')"; pn_fork="$(pn_at 'pid, master = pty.fork()')"
if [ -n "$pn_ref" ] && [ -n "$pn_fork" ] && [ "$pn_ref" -lt "$pn_fork" ]; then
    pass "ptyrun:the-two-shapes-refuse-each-other-before-the-fork"
else
    fail "ptyrun:the-two-shapes-refuse-each-other-before-the-fork" \
"want the refusal above the pty.fork() it must precede.
Got, as line numbers within ptyrun.py's code: refusal=${pn_ref:-none} pty.fork=${pn_fork:-none}"
fi

# ─── NO SHAPE KNOB IS DELIVERED AS A PREFIX ON pty_start ──────────────────────
# pty_start IS A FUNCTION, and whether bash leaves an assignment prefixed to a function call set
# after that call returns is VERSION-DEPENDENT: measured, bash 5.3.9 drops it, and the bash
# 14-test-harness.sh:1695 was measured on keeps it. So the prefix form silently moves the shape of
# every LATER pty in the same shell on some machines and not others -- 70-sighup.sh launches six
# times -- and the machine where it bites is the Mac. export/unset instead, the form
# 12-run-timeout.sh's rtp_pty already uses.
#
# THE TWO SHAPE KNOBS ONLY. CS193V_PTY_SHELL is pinned at each arm that cares (14-test-harness.sh
# :893 says why), and it selects a fixture rather than a tree shape -- a leaked one changes which
# shell interposes, which every consumer either pins or does not care about. A leaked JOB or
# NOSHELL changes what the pty IS.
#
# THIS FILE IS EXCLUDED FROM ITS OWN SEARCH, the self-match rule the pgrep -P ban above states:
# the pattern is in this very line. Prefixing an EXTERNAL command is fine and is not matched.
# Through lint_grep for the reason the pgrep -P ban gives.
knob_prefix="$(lint_grep --skip-comments \
                 -E -e '(CS193V_PTY_JOB|CS193V_PTY_NOSHELL)=[^ ]* +(CS193V_PTY_[A-Z]+=[^ ]* +)*pty_start' \
                 -- ${tests_sh[@]+"${tests_sh[@]}"} | grep -v '^\.private/tests/10-static\.sh:')"
assert_eq "pty-knobs:no-shape-knob-is-prefixed-onto-pty_start" "" "$knob_prefix"
# AND THE POSITIVE HALF, which is what stops that ban going vacuous the day a knob is renamed:
# a file that turns a shape knob ON also turns it off somewhere. DERIVED rather than listed, so a
# third consumer is covered the day it arrives.
#
# NOT A COUNT OF export AGAINST unset, which is what this was first written as and what it cannot
# be. The leak-proof idiom SAVES the knob and puts it back (14-test-harness.sh's nl_start, because
# a whole-lane run may have set it), so one launch legitimately spells three exports and two
# unsets -- measured, and it reported `expected 3 actual 2` against code that is exactly right. A
# count would therefore have to be maintained per site, which is a gate that says nothing and
# breaks on every edit.
#
# SO THIS IS THE WEAK HALF ON PURPOSE, and what carries the invariant is elsewhere: ptyrun now
# REFUSES the two shape knobs together, so a leak is a message and an rc 2 rather than a silent
# shape change, and 70-sighup.sh's §1c guard asks the kernel what it actually got. This catches
# the one thing a grep can honestly catch -- a knob turned on and never turned off at all.
#
# `export .*KNOB=1` AND NOT `export KNOB`, because the knob is not always the first name on the
# line: 12-run-timeout.sh's rtp_pty exports it alongside four RTP_ variables, and a needle
# anchored on `export KNOB` would list neither that file nor any future one -- a ban covering none
# of the sites it is written for, which is #165's whole shape.
#
# READ RATHER THAN WORD-SPLIT: a path with a space in it is ordinary (#141), and splitting the
# file list on whitespace is how that becomes two paths that do not exist. The loop runs in a
# pipeline's SUBSHELL, which is safe here and only here because run-tests.sh counts
# $CS193V_RESULTS rather than any shell state -- _emit's comment says so. Do not add a `local`
# tally to it.
for knob in CS193V_PTY_JOB CS193V_PTY_NOSHELL; do
    knob_on="$(grep -rlE "export .*$knob=1" "$PRIVATE/tests" --include='*.sh' \
               | grep -v '/10-static\.sh$' | LC_ALL=C sort)"
    # A FOUND-GUARD, because a rename would otherwise empty the list and assert nothing at all --
    # the shape the neighbouring drain gates carry one of for the same reason.
    if [ -n "$knob_on" ]; then pass "pty-knobs:$knob-has-a-caller-that-turns-it-on"
    else fail "pty-knobs:$knob-has-a-caller-that-turns-it-on" \
              "nothing under tests/ exports $knob=1, so every check below it measures nothing"; fi
    printf '%s\n' "$knob_on" | while IFS= read -r kf; do
        [ -n "$kf" ] || continue
        assert_match "pty-knobs:$(basename "$kf" .sh)-turns-$knob-off-again" \
                     "unset .*$knob" "$(cat "$kf")"
    done
done

# ─── every bind mount carries the SELinux label ────────────────────────────────
# THE SAME SHAPE AS THE --label RULE BELOW, and for the same reason. On an SELinux host a mount
# written without `$VT_MOUNT_Z` hands the container content it may neither read nor exec, and the
# failure does not look like a permission problem: 66 assertions in 26-installer-sandbox.sh
# blamed the installer, and 50-image.sh's codex probe reported that /etc/codex was not being read
# when the file simply could not be opened. It also cannot fail on a Debian-family machine at all,
# so review is not going to catch it. See VT_MOUNT_Z in lib/shared.sh.
#
# A COLON IS WHAT MAKES IT A MOUNT. `-v "$1"` is `command -v`, which appears all over the suite and
# is not a mount; every real bind mount is HOST:CONTAINER and so contains one. That is the whole
# discriminator, which is why it is spelled out rather than being a list of files to keep updated.
mounts_missing_z="$(lint_grep -o -E -e '-v "[^"]*:[^"]*"' \
                    -- "$PRIVATE"/tests/*.sh "$PRIVATE"/tests/lib/*.sh | grep -v 'VT_MOUNT_Z')"
assert_eq "selinux:every-bind-mount-carries-the-label" "" "$mounts_missing_z"

# ─── and so does every bind mount the LAUNCHER makes  (#107) ───────────────────
# THE STUDENT-FACING HALF OF THE SAME BUG, and much the worse of the two. build_run_args works
# out `$relabel` from getenforce and then put it on the workspace mount only, so on Fedora sshd
# could not read the two files the tunnel is built out of:
#
#     cat: /home/student/.ssh/authorized_keys: Permission denied
#     cat: /etc/ssh/cs193v_host_ed25519_key: Permission denied
#
# What a student saw was not a permission error but the tunnel simply never coming up -- "your
# browser will not be able to reach servers running inside it" -- with `Connection closed by
# UNKNOWN port 65535` in the log, sshd giving up because it could not load a host key. Measured
# on a checkout carrying the ordinary user_home_t, which is what a fresh clone has.
#
# STATIC RATHER THAN BEHAVIOURAL, deliberately. The obvious test is to launch and look at the
# tunnel, but that can only fail on an SELinux host -- on Debian and macOS $relabel is empty and
# every mount is correct by default, so a behavioural test would be green on the machines this is
# usually developed on. Reading the source asserts the RULE on every platform.
#
# WHY IT CANNOT BE CAUGHT BY EYE ON THIS MACHINE EITHER: relabelling with `,z` is recursive and
# permanent, so any past `podman run -v <the checkout>:...:z` leaves the whole tree
# container_file_t and the tunnel then works whether or not this is fixed. That is exactly how it
# hid here. `restorecon -F -R .` puts a checkout back.
launcher_binds="$(lint_grep --skip-comments -e 'type=bind' -- "$REPO/cs193v")"
record "selinux:launcher-bind-mount-count" "$(printf '%s\n' "$launcher_binds" | grep -c . )"
# Non-empty first: a renamed variable or a reshaped RUN_ARGS would make the check below vacuous.
# A failed read is not a find, though it is not empty either.
if [ -n "$launcher_binds" ] && [ -z "$(died_in "$launcher_binds")" ]; then
    pass "selinux:the-launcher-mounts-were-found"
else fail "selinux:the-launcher-mounts-were-found" "no type=bind in cs193v -- did build_run_args change?"; fi
assert_eq "selinux:launcher-bind-mounts-carry-the-relabel" "" \
          "$(printf '%s\n' "$launcher_binds" | grep -v 'relabel' || true)"

# ─── the two-pass split: one list of the steps that need root  (#217) ──────────
# WHY THIS IS THE GATE THE SPLIT NEEDS. On Windows the installer runs twice inside the CS193V WSL
# instance: wsl-provision.sh as root, which does everything privileged, and course-install.sh as
# a student whose password is LOCKED. If the two could disagree about what needs root, the second
# pass would reach a sudo prompt no student can answer -- at the longest, latest step. So the list
# lives once, in install-utils.sh, and the root pass ITERATES it rather than naming steps.
#
# STRUCTURAL, NOT A DIFF BETWEEN FILES. Nothing here compares two texts: it reads the registry,
# then asks each file the question that would have to be true of it.
UTILS="$PRIVATE/install-utils.sh"
PROV="$PRIVATE/wsl-provision.sh"
rs_names="$(sed -n 's/^ROOT_STEPS="\([a-z ]*\)".*/\1/p' "$UTILS" | head -1)"
assert_match "rootsteps:the-registry-was-readable" '^[a-z]+( [a-z]+)*$' "$rs_names"

# EVERY NAME HAS A FUNCTION, and every function is named -- both directions, because a step
# added to install-utils.sh without a registry entry is exactly the step the root pass would skip.
rs_defined="$(sed -n 's/^root_step_\([a-z]*\)() {.*/\1/p' "$UTILS" | LC_ALL=C sort | do_tr '\n' ' ')"
# shellcheck disable=SC2086   # deliberately word-split: it is a list of step names
assert_eq "rootsteps:the-registry-and-the-functions-agree" \
          "$(printf '%s\n' $rs_names | LC_ALL=C sort | do_tr '\n' ' ')" "$rs_defined"

# THE ROOT PASS NAMES NONE OF THEM. It calls "root_step_$s" through the registry, so this greps
# for the one thing that would break that: a step called by name, which is how the two lists
# start to drift.
assert_contains "rootsteps:the-root-pass-iterates-the-registry" 'for s in $ROOT_STEPS' \
                "$(sed 's/^[[:space:]]*#.*//' "$PROV")"
assert_eq "rootsteps:the-root-pass-names-no-single-step" "" \
          "$(lint_grep --skip-comments -E -e '(^|[^_[:alnum:]])root_step_[a-z]' -- "$PROV" \
             | grep -v 'root_step_\$s')"

# AND THE STUDENT'S PASS CALLS EACH ONE EXACTLY ONCE, gated by its own DO_* flag. A step it
# stopped calling would be one the root pass still runs -- fine on Windows, silently missing on
# a Mac or a Linux box, which is the direction nothing else here would notice.
for s in $rs_names; do
    assert_eq "rootsteps:course-install-calls-$s-once" "1" \
              "$(sed 's/^[[:space:]]*#.*//' "$PRIVATE/course-install.sh" \
                 | grep -cE "(^|[^_[:alnum:]])root_step_$s([^_[:alnum:]]|\$)")"
done

# EVERY STEP IS A NO-OP WHEN ITS WORK IS DONE, asserted as "there is a `return 0` before the
# first privileged command in the body". The root pass has no consent screen to gate these with
# and runs again on every re-run of the Windows installer, so a step that acted unconditionally
# would append a second `systemd=true` to /etc/wsl.conf and a second id range to /etc/subuid --
# both measured, both silent. The packages step gates on an empty list, which is the same shape.
for s in $rs_names; do
    body="$(sed -n "/^root_step_$s() {/,/^}$/p" "$UTILS" | sed 's/^[[:space:]]*#.*//')"
    guard="$(printf '%s\n' "$body" | grep -nE 'return 0' | head -1 | cut -d: -f1)"
    priv="$(printf '%s\n' "$body" | grep -nE '(^|[^[:alnum:]_])sudo[[:space:]]' | head -1 | cut -d: -f1)"
    if [ -n "$guard" ] && [ -n "$priv" ] && [ "$guard" -lt "$priv" ]; then
        pass "rootsteps:$s-checks-before-it-acts"
    else
        fail "rootsteps:$s-checks-before-it-acts" \
             "no early return before the first sudo (guard=${guard:-none} sudo=${priv:-none})"
    fi
done


# AND THE ROOT PASS RESOLVES THE TABLE BEFORE IT READS IT. install-utils.sh declares PKG_PODMAN
# and its siblings empty and fills them in distro_packages, so a pass that reads one without
# having called that leaves the package list empty -- which SKIPS the install and then fails its
# own re-probe, on the one machine this code ever runs on and nowhere else. Found by reading, and
# it is the kind of thing no fixture with podman already installed can catch, so it is asserted
# here as an ORDER: the call comes before the first read.
prov_call="$(sed 's/^[[:space:]]*#.*//' "$PROV" | grep -n 'distro_packages ' | head -1 | cut -d: -f1)"
prov_read="$(sed 's/^[[:space:]]*#.*//' "$PROV" | grep -nE '\$\{?PKG_[A-Z]+' | head -1 | cut -d: -f1)"
assert_ne "rootsteps:the-root-pass-resolves-the-package-table" "" "$prov_call"
assert_ne "rootsteps:the-root-pass-reads-the-package-table" "" "$prov_read"
if [ -n "$prov_call" ] && [ -n "$prov_read" ] && [ "$prov_call" -lt "$prov_read" ]; then
    pass "rootsteps:the-root-pass-resolves-before-it-reads"
else
    fail "rootsteps:the-root-pass-resolves-before-it-reads" \
         "distro_packages at line ${prov_call:-none}, first PKG_ read at ${prov_read:-none}"
fi
# ONE PRIVILEGED CALL LEFT IN course-install.sh, AND IT IS THE MAC .pkg. Everything the Linux and
# WSL paths do as root is a root_step_* now, which is what lets the root pass be a complete
# substitute for the student's sudo. The macOS installer is not: it never runs in a WSL instance,
# so it is named here as the one exception rather than left to be re-argued.
#
# A CALL, AND NOT THE WORD (#226). The needle was `sudo` followed by whitespace, which is three
# things at once: a privileged call, a QUESTION about whether root can be had, and -- measured --
# the message key `err.no-sudo "`. Only the first is what the prose above claims to count, and
# the difference started to matter when #226 put a `sudo -n true` probe and a `sudo -v` prime in
# survey and ask_password: neither runs a command as root, and counting them made this gate red
# for four lines that cannot undermine the two-pass split. So it asks for command position, and
# excludes the two flags that make sudo answer rather than act. lib/sudo-fake's header keeps the
# same distinction, and so does SUDO_CMD below.
# THROUGH $SUDO_CMD, not a second copy of it. This used to carry its own near-identical pattern,
# and #219 had to widen both by hand -- one pattern for one rule is the arrangement the rest of
# this file keeps.
ci_sudo="$(sed 's/^[[:space:]]*#.*//' "$PRIVATE/course-install.sh" \
           | grep -nE "$SUDO_CMD" || true)"
assert_eq "rootsteps:the-installer-has-one-privileged-call" "1" \
          "$(printf '%s\n' "$ci_sudo" | grep -c .)"
assert_contains "rootsteps:and-it-is-the-mac-package" 'installer -pkg' "$ci_sudo"

# AND THE PROPERTY THE COUNT WAS STANDING IN FOR, asserted directly rather than inferred from an
# absence (#226). What would actually break the split is the student's pass reaching for root on
# a machine where the root pass already did the work -- so the prime has to sit behind the same
# gate that decides whether anything needs root at all. On a provisioned WSL instance nothing
# does, `needs_root` is false, and ask_password returns before it ever calls sudo.
ap_body="$(sed 's/^[[:space:]]*#.*//' "$PRIVATE/course-install.sh" | sed -n '/^ask_password() {/,/^}/p')"
assert_ne "rootsteps:ask_password-was-found" "" "$ap_body"
# BY LINE NUMBER, both halves. An earlier form of the second one used `sed -n '1,/needs_root/p'`
# to carve out "everything before the gate", which does not do that: when line 1 already matches,
# the end address is searched from line 2, so the range runs to EOF and the check read the whole
# function. Comparing positions cannot go wrong that way.
ap_gate="$(printf '%s\n' "$ap_body" | grep -nE 'needs_root \|\| return 0' | head -1 | cut -d: -f1)"
ap_sudo="$(printf '%s\n' "$ap_body" \
           | grep -nE '(^|[;&|!{][[:space:]]*)[[:space:]]*sudo[[:space:]]' | head -1 | cut -d: -f1)"
assert_ne "rootsteps:the-prime-is-gated-on-needs_root" "" "$ap_gate"
assert_ne "rootsteps:the-prime-really-reaches-for-sudo" "" "$ap_sudo"
assert_eq "rootsteps:the-prime-asks-nothing-before-the-gate" "yes" \
          "$([ -n "$ap_gate" ] && [ -n "$ap_sudo" ] && [ "$ap_gate" -lt "$ap_sudo" ] \
             && printf yes || printf "gate=$ap_gate first-sudo=$ap_sudo")"

# ─── the macOS .pkg is pinned by digest, and checked before root sees it (#283) ─
#
# BESIDE rootsteps:*, because this is a rule about the same privileged call the two assertions
# above just finished naming. The one thing course-install.sh still hands to root is a 56 MB file
# it downloaded over the network, and `curl -f` catching a 404 or a cut-off transfer is not the
# same as knowing the bytes that arrived are the release that was asked for -- a captive portal
# answering 200 with its own login page is a well-formed reply, which is the gap
# install-cs193v.sh:180-186 already names for the course tarball. The pin is what closes it here.
#
# THE VALUE IS NOT ASSERTED HERE AND CANNOT BE. No static check knows what podman's .pkg really
# hashes to; 00-release-gates.sh :: pkgsha:the-pin-is-the-published-digest reads podman's own
# shasums asset for that. What is here is the pin's SHAPE and its POSITION, which is the half no
# tier can execute -- 25-installer.sh's cases drive the refusals, but a reorder that moved the
# check below `sudo installer -pkg` would leave every one of them green.
# TWO PINS SINCE #350, one per architecture, named for podman's own asset token -- so every rule
# below is asked of each, and one more is asked of the pair. Apple Silicon installs the current
# line; Intel installs the 5.8 LTS line, because Podman 6 no longer runs on an Intel Mac. Read
# through setting_of, which refuses a constant declared other than exactly once -- the rule
# min-podman:* keeps for the floors, since a second declaration later in the file shadows the
# first and every assertion here would read the wrong one.
pkg_empty="$(printf '' | do_sha256 | awk '{print $1}')"
for pin in ARM64 AMD64; do
    pkgsha="$(setting_of "PODMAN_MACOS_${pin}_SHA256")"
    record "pkgsha:the-pinned-$pin-digest" "$pkgsha"
    # AND ITS VERSION, which the URL is built from. Counted, because a version is free text and has
    # no shape to check.
    assert_eq "pkgsha:the-$pin-version-is-declared-once" "1" \
              "$(grep -c "^PODMAN_MACOS_${pin}_VERSION=" "$PRIVATE/course-install.sh")"
    # 64 LOWERCASE HEX, ANCHORED AT BOTH ENDS, AND THE ANCHORS ARE THE ASSERTION. `shasum -a 256`
    # prints the digest, two spaces and a FILENAME, and GitHub's REST API answers `sha256:<hex>`
    # -- so the two shapes a hurried bump produces are a whole line and a prefix, and both match
    # an unanchored pattern. Lowercase because that is what all three hashers print; an uppercase
    # digest, which is what Finder and several vendor pages show, would refuse every download.
    assert_match "pkgsha:the-$pin-pin-is-64-lowercase-hex" '^[0-9a-f]{64}$' "$pkgsha"
    # NOT THE DIGEST OF AN EMPTY FILE, which is the one wrong value that is both easy to arrive at
    # and impossible to notice: it is what a pin filled in from a failed download carries, and it
    # is what pkg_sha256 would return for an unreadable file if it ever printed a digest instead
    # of nothing -- so against it the comparison would pass and wave every .pkg through. DERIVED
    # rather than spelled, so this cannot drift from what do_sha256 says.
    assert_ne "pkgsha:the-$pin-pin-is-not-the-empty-file-digest" "$pkg_empty" "$pkgsha"
done
# THE TWO ARE TWO. A bump that pasted one digest into both lines passes every rule above, and
# then one architecture refuses a perfectly good download forever.
assert_ne "pkgsha:the-two-pins-differ" \
          "$(setting_of PODMAN_MACOS_ARM64_SHA256)" "$(setting_of PODMAN_MACOS_AMD64_SHA256)"
# AND THE INTEL PIN IS A PODMAN THAT RUNS ON INTEL. Podman 6 publishes no amd64 .pkg at all, so a
# bump that moved both pins to the same major would fail only at 00-release-gates.sh -- as a SKIP,
# because the shasums file simply has no line for the asset.
assert_match "pkgsha:the-intel-pin-is-below-podman-6" '^[0-5]\.' \
             "$(setting_of PODMAN_MACOS_AMD64_VERSION)"
# AND NOBODY ELSE CARRIES ONE. The launcher never downloads the .pkg, so a pin appearing there is
# a second number to forget -- the half that catches a copy coming back, which is the rule
# probe:* keeps for the receipt id. Any architecture's, and the unsuffixed single-pin names from
# before #350, which are the copy most likely to come back from an old branch.
assert_eq "pkgsha:nobody-else-declares-a-pin" "" \
          "$(run_grep -lE '^PODMAN_MACOS_([A-Z0-9]+_)?(SHA256|VERSION)=' cs193v \
             "$PRIVATE/files/cs193v-ui.sh" "$PRIVATE/install-cs193v.sh" \
             "$PRIVATE/install-utils.sh" | do_tr '\n' ' ' | sed 's/ *$//')"

# THE ORDER, BY LINE NUMBER INSIDE THE ONE FUNCTION, which is the shape
# rootsteps:the-prime-asks-nothing-before-the-gate uses just above and for its reason: "both
# lines are present" proves nothing about which ran first. The pin is chosen before the download
# (the URL needs its version), compared after it, and only then installed.
#
# THE PROPERTY THIS STANDS IN FOR IS MEASURED IN 25-installer.sh, not here: the fake sudo hashes
# the file it is handed, and pkgsha:root-is-handed-the-checked-bytes compares that with the body
# the pin names -- as pkgsha:an-empty-pin-and-no-hasher-is-refused drives the one pair of values,
# "" and "", that would otherwise compare equal. This is the cheap early warning, in milliseconds,
# for the shape a refactor breaks.
ip_body="$(sed 's/^[[:space:]]*#.*//' "$PRIVATE/course-install.sh" \
           | sed -n '/^install_podman() {/,/^}/p')"
assert_ne "pkgsha:install_podman-was-found" "" "$ip_body"
ip_line() { printf '%s\n' "$ip_body" | grep -nF -- "$1" | head -1 | cut -d: -f1; }
ip_want="$(ip_line 'want="$PODMAN_MACOS_')"
ip_curl="$(ip_line 'curl -fL')"
ip_cmp="$( ip_line '"$got" != "$want"')"
ip_inst="$(ip_line 'installer -pkg')"
assert_ne "pkgsha:install_podman-chooses-a-pin"         "" "$ip_want"
assert_ne "pkgsha:the-download-is-in-install_podman"    "" "$ip_curl"
assert_ne "pkgsha:the-check-is-in-install_podman"       "" "$ip_cmp"
assert_ne "pkgsha:the-pkg-install-is-in-install_podman" "" "$ip_inst"
assert_eq "pkgsha:checked-after-the-download-and-before-the-install" "yes" \
          "$([ -n "$ip_want" ] && [ -n "$ip_curl" ] && [ -n "$ip_cmp" ] && [ -n "$ip_inst" ] \
             && [ "$ip_want" -lt "$ip_curl" ] && [ "$ip_curl" -lt "$ip_cmp" ] \
             && [ "$ip_cmp" -lt "$ip_inst" ] && printf yes \
             || printf "want=$ip_want curl=$ip_curl compare=$ip_cmp installer=$ip_inst")"

# THE HASHER PROBES EVERY TOOL IT USES, including the last, and there is no `else`. A fallthrough
# would run the final tool on a machine that does not have it, and what reaches the caller is
# then an empty string with a `command not found` on stderr -- the same value a real refusal
# produces, arrived at by accident. It is also what keeps 25-installer.sh's no-hasher case
# honest: that case derives its removal list from these very `command -v` occurrences, so a tool
# reached by fallthrough never appears in the derivation, the fixture leaves it on PATH, the hash
# succeeds, and the case passes having tested nothing.
ps_body="$(run_checker sed -n -e 's/^[[:space:]]*#.*//' -e '/^pkg_sha256() {/,/^}/p' \
                         "$PRIVATE/install-utils.sh")"
assert_ne "pkgsha:pkg_sha256-was-found" "" "$ps_body"
assert_eq "pkgsha:every-hasher-is-probed" \
          "$(died_in "$ps_body"; printf '%s\n' "$ps_body" | grep -c 'command -v ')" \
          "$(died_in "$ps_body"; printf '%s\n' "$ps_body" \
             | grep -cE '^[[:space:]]+(sha256sum|shasum|openssl)')"
assert_eq "pkgsha:the-hasher-has-no-fallthrough" "0" \
          "$(died_in "$ps_body"; printf '%s\n' "$ps_body" \
             | grep -cE '^[[:space:]]*else[[:space:]]*$')"
# AND IT CANNOT REFUSE ON ITS OWN BEHALF. It is called inside a command substitution, and a die()
# there prints the STOP box into the captured string and lets the script carry on -- the hazard
# harness:no-exiting-helper-runs-in-a-subshell exists for. So the refusals live at the call site
# and this function's contract is the string it prints, not its exit status.
assert_eq "pkgsha:the-hasher-does-not-refuse-for-itself" "0" \
          "$(died_in "$ps_body"; printf '%s\n' "$ps_body" | grep -cE '(die|exit)[[:space:]]')"

# ─── the payload is pinned to a tag, and the tag agrees with VERSION  (#232) ───
#
# BESIDE pkgsha:*, AND MODELLED ON IT. Same shape of problem -- a constant in a shipped file that
# names something published elsewhere -- so the same split: SHAPE here, where it is always true
# and needs no network, and the comparison against what is really on GitHub in
# 00-release-gates.sh. A default-tier check that compared REPO_TAG against origin would be red for
# everyone between releases, which §1 of that file calls "a red you can only clear by publishing".
#
# WHY A SHAPE CHECK EARNS ITS KEEP HERE. The tag is what the bootstrap's whole URL is built from,
# so a typo in it is a 404 for every student at once and nothing else in the default tiers looks
# at it: the shim and install tiers all run with CS193V_TARBALL set, so they never compose the
# published URL at all. A TA testing a branch does NOT edit this -- that is what CS193V_TARBALL is
# for (#280) -- so holding it to the release shape costs nobody anything.
pin_tag="$(sed -n 's/^REPO_TAG="\([^"]*\)".*/\1/p' "$PRIVATE/install-cs193v.sh")"
# COUNTED RATHER THAN FOUND, the rule pkgsha:* and min-podman:* both keep: a second declaration
# later in the file shadows the first, and every assertion here would read the wrong one.
assert_eq "pin:the-tag-is-declared-once" "1" \
          "$(grep -c '^REPO_TAG=' "$PRIVATE/install-cs193v.sh")"
record    "pin:the-pinned-tag" "$pin_tag"
# ANCHORED AT BOTH ENDS. Unanchored, `release-1.2.3` is matched by `release-1.2.3-rc1` and by a
# whole line of prose containing it, and the release tier's tag-shape gate would then let a name
# through that tags.atom's numeric comparison cannot order.
assert_match "pin:the-tag-matches-the-release-shape" '^release-[0-9]+\.[0-9]+\.[0-9]+$' "$pin_tag"
# AND THE TWO SOURCES OF TRUTH AGREE. .private/VERSION ships so that `cs193v doctor` can answer
# "what release is this?" out of a local file (#282), which makes the version a second place the
# number is written down -- exactly the "second number to forget" that
# pkgsha:nobody-else-declares-a-pin exists to prevent. It cannot be prevented here, because the
# two files serve different readers, so it is asserted instead. release.sh writes both.
pin_version="$(cat "$PRIVATE/VERSION" 2>/dev/null)"
record    "pin:the-shipped-version" "$pin_version"
assert_match "pin:the-version-is-three-numbers" '^[0-9]+\.[0-9]+\.[0-9]+$' "$pin_version"
assert_eq "pin:the-tag-agrees-with-the-version" "release-$pin_version" "$pin_tag"
# AND NOBODY ELSE DECLARES A TAG. The .cmd carries its own copy on purpose and 25-installer.sh
# asserts the two agree; what must not appear is a THIRD, in a file that has no business knowing
# where the course files come from. course-install.sh's handover header records that in prose -- the
# coordinates live in the bootstrap -- and this is what holds it.
assert_eq "pin:nobody-else-declares-a-tag" "" \
          "$(run_grep -l '^REPO_TAG=' cs193v "$PRIVATE/course-install.sh" "$PRIVATE/install-utils.sh" \
             "$PRIVATE/wsl-provision.sh" "$PRIVATE/files/cs193v-ui.sh" \
             | do_tr '\n' ' ' | sed 's/ *$//')"

# ─── and the payload digest beside it ──────────────────────────────────────────
# SHAPE ONLY, AND THE COMPARISON IS IN THE RELEASE TIER, which is pkgsha:*'s split and for its
# reason. The constant names the digest of a tree AS PUBLISHED AT THE PINNED TAG, so comparing it
# against the working tree here would be red for everyone from the first commit after a release
# until the next one -- including the commit that introduced it. 00-release-gates.sh fetches the
# published archive and runs this file's own --dev-manifest-hash over it, which is the comparison
# that can be made honestly.
pin_payload="$(run_checker sed -n 's/^PAYLOAD_SHA256="\([^"]*\)".*/\1/p' "$PRIVATE/install-cs193v.sh")"
assert_eq "pin:the-payload-digest-is-declared-once" "1" \
          "$(grep -c '^PAYLOAD_SHA256=' "$PRIVATE/install-cs193v.sh")"
record    "pin:the-payload-digest" "$pin_payload"
# ANCHORED AT BOTH ENDS, the rule pkgsha:the-pin-is-64-lowercase-hex records: unanchored, the
# pattern matches a whole `shasum` output line and a `sha256:`-prefixed value as well, so a
# constant that had accidentally kept its filename or its prefix would pass.
assert_match "pin:the-payload-digest-is-64-lowercase-hex" '^[0-9a-f]{64}$' "$pin_payload"
# NOT THE DIGEST OF NOTHING, which is the one wrong value that is both easy to arrive at and
# impossible to notice: it is what a pin filled in from an empty manifest carries. The bootstrap
# refuses an empty manifest for the same reason, so the two guards meet in the middle. DERIVED
# rather than spelled, so this cannot drift from what do_sha256 says.
assert_ne "pin:the-payload-digest-is-not-the-empty-digest" \
          "$(printf '' | do_sha256 | awk '{print $1}')" "$pin_payload"
assert_eq "pin:nobody-else-declares-a-payload-digest" "" \
          "$(run_grep -l '^PAYLOAD_SHA256=' cs193v "$PRIVATE/course-install.sh" \
             "$PRIVATE/install-utils.sh" "$PRIVATE/wsl-provision.sh" \
             "$PRIVATE/files/cs193v-ui.sh" | do_tr '\n' ' ' | sed 's/ *$//')"

# ─── and no two paths in the tree differ only in case  (#302) ──────────────────
# THE DIGEST ABOVE IS ONLY MEANINGFUL IF EVERY MACHINE SEES THE SAME TREE, and that is not a
# property of the archive -- it is a property of the filesystem it lands on. macOS ships APFS
# case-INSENSITIVE by default, so `Readme.md` and `README.md` extract to ONE file there and to
# two on Linux and WSL. manifest_hash walks what it finds, so the student's digest would differ
# from the pin for a reason no message in the bootstrap can name: it refuses with "the course
# files that arrived are not the ones this installer expects", which sends a student looking at
# their wifi.
#
# AND IT CUTS BOTH WAYS, which is the half that makes this a release gate rather than a student
# one. release.sh:220 computes the pin by running --dev-manifest-hash on whoever's machine is
# cutting the release. A release cut on a Mac over a colliding tree pins the COLLAPSED digest,
# and then Linux and WSL are the platforms that mismatch.
#
# SO IT IS HELD HERE, WHERE IT IS FREE. No path collides today, and the cost of keeping it that
# way is one sort. The runtime alternative -- teaching manifest_hash to detect this -- adds code
# to the file whose remit is "readable in one sitting" and tells a student something they cannot
# act on anyway.
#
# `git ls-files` AND NOT A WALK, because the tarball is built from what git tracks, so that is
# the population the pin is computed over. do_tr rather than tr for the macOS locale reason the
# rest of this file uses it.
case_dupes="$(git ls-files | do_tr 'A-Z' 'a-z' | LC_ALL=C sort | uniq -d | do_tr '\n' ' ' | sed 's/ *$//')"
assert_eq "manifest:no-case-colliding-paths" "" "$case_dupes"

# ─── and the installer never spells the image tag out for itself  (#312) ──────
# ONE PLACE KNOWS THE IMAGE NAME, and it is the launcher, which computes it and then appends
# CS193V_INSTANCE. smoke_test used to carry a second copy as a literal, with a comment saying
# the installer never runs under an instance -- and the first staff run that did exactly that
# succeeded end to end, built localhost/cs193v:local-tryout, and was then refused by a check
# looking for localhost/cs193v:local. The refusal said "the course container was not built",
# which was false, and `doctor` run without the variable agreed with it.
#
# THE ANSWER IS ASKED FOR NOW, via --dev-print-image, so there is no second copy to drift.
# This holds that: any reappearance of the literal in the installer is the defect returning.
# course-install.sh ONLY -- the launcher is where the constant belongs, and install-utils.sh
# and the bootstrap never knew it.
# ON $inst_nc, WHICH IS THIS FILE'S COMMENT-STRIPPED COPY (:430), because the reasoning above
# is written INTO course-install.sh and names the tag it stopped using. Grepping the raw file
# made this assertion red against the very fix it is checking for -- the prose is the record of
# why the constant went, and a gate that forbids mentioning it forbids explaining it.
assert_eq "smoke:the-installer-does-not-spell-the-image-out" "" \
          "$(died_in "$inst_nc"; printf '%s\n' "$inst_nc" | grep -n 'localhost/cs193v:')"
# AND THE VERB IT ASKS WITH EXISTS, because the assertion above is also satisfied by an
# installer that stopped checking the image at all -- which is the failure smoke_test was
# written for (ERRORS.md A6: a build that produced nothing, reported as success).
assert_says "smoke:the-installer-asks-the-launcher-instead" '--dev-print-image' \
            "$(sed -n '/^smoke_test() {/,/^}$/p' "$PRIVATE/course-install.sh")"
assert_says "smoke:and-still-checks-the-image-exists" 'podman image exists' \
            "$(sed -n '/^smoke_test() {/,/^}$/p' "$PRIVATE/course-install.sh")"
# AND THE LAUNCHER ANSWERS IT. A verb the installer calls and the launcher does not implement
# is an installer that dies at its own smoke test on every machine.
assert_says "smoke:the-launcher-implements-that-verb" '--dev-print-image' "$(cat cs193v)"
# AND THE REFUSAL NAMES THE IMAGE IT LOOKED FOR. Asserted on the CATALOGUE rather than on a
# transcript: the tag also appears in the build's own output two lines above, so a needle for it
# in the run's text passes on a message that never mentions it -- measured, that assertion was
# green before the placeholder existed. Without the name this refusal asserts a negative about a
# thing it does not identify, which is what made the VM run a round trip instead of a glance.
assert_says "smoke:the-refusal-names-the-image" '{{IMAGE}}' \
            "$(sed -n '/^\[\[err.image-missing-after-build\]\]$/,/^\[\[/p' \
               "$PRIVATE/course-install-messages.txt")"

# ─── the fake sudo cannot execute anything ─────────────────────────────────────
# EVERY privileged call in the installer goes through one name -- `sudo`, in install-utils.sh's
# root_step_* functions and wsl-provision.sh's own three -- so a sudo that never execs makes the
# whole shim tier structurally unable to change this machine. That is worth more than any
# assertion about what a case happened to do, and it is one negated test away from being false if
# an exec branch is ever added, so the absence is checked here.
#
# #217 KEPT `sudo` IN THE ROOT PASS FOR THIS REASON, where it is a no-op indirection: measured in
# a real CS193V instance, root's `sudo -n true` exits 0 and /etc/sudoers carries Ubuntu's stock
# `root ALL=(ALL:ALL) ALL`. An `as_root` that ran commands directly when euid was 0 would have
# been tidier and would have put a hole right here.
sudofake="$PRIVATE/tests/lib/sudo-fake"
assert_ok "sudo-fake:exists" test -x "$sudofake"
bare="$(run_grep -nE '(^|[^-[:alnum:]_])(exec|eval)([^[:alnum:]_]|$)' "$sudofake" \
        | grep -vE '^[0-9]+:[[:space:]]*#')"
assert_eq "sudo-fake:never-executes-anything" "" "$bare"
# ...and it is on PATH for EVERY shim run, not only the cases that assert on it, so a case
# written later cannot reach the real sudo by forgetting to ask for the fake.
assert_contains "sudo-fake:installed-by-shim_new" 'lib/sudo-fake' \
                "$(sed -n '/^shim_new()/,/^}$/p' "$PRIVATE/tests/lib/podman-shim.sh")"

# EVERY CONTROL VERB THE LAUNCHER SENDS MUST BE ANSWERED BY THE FAKE ssh (#251). One that is
# not falls through shim_fake_ssh's case to the master branch, which binds a control socket
# that already exists and then sleeps -- so the caller pays run_timeout's whole ceiling and
# reads the timeout as a broken master. Nothing else notices: this tier has no listener to
# check, and argv.log only ever sees podman. `-O forward` cost five seconds a port and
# published nothing for as long as it went unanswered.
#
# DERIVED FROM THE LAUNCHER, NOT A LIST. Reading the verbs out of the source is the whole
# point: a fifth one cannot be added without this going red.
#
# ...AND cs193v-ui.sh IS READ TOO, for the reason ports:every-forward-binds-loopback and the
# bash32 rule above both give -- the launcher SOURCES it, so an ssh added there reaches ssh by
# exactly the same route. It has none today, which is why including it costs nothing.
#
# THE COUNT IS THE VACUITY GUARD, and "is it non-empty" would not have been one: it passes on
# three verbs out of four, which is precisely the failure mode -- a verb moved onto a
# continuation line, or spelled `-Oforward`, is invisible to this grep AND to the fake's glob,
# so the check would go green over a fake that cannot answer it. A fifth verb makes a human
# look, which is what is wanted.
sshverbs="$(sed 's/^[[:space:]]*#.*//' "$REPO/cs193v" "$PRIVATE/files/cs193v-ui.sh" \
            | grep -E '(^|[^-[:alnum:]_])ssh[[:space:]]' \
            | grep -oE '(^|[[:space:]])-O [a-z]+' | do_awk '{ print $NF }' | sort -u)"
# shellcheck disable=SC2086   # deliberately word-split: it is a list of verbs
assert_eq  "fake-ssh:four-control-verbs-were-found" "4" \
           "$(printf '%s\n' $sshverbs | grep -c .)"
fakessh="$(sed -n '/^shim_fake_ssh()/,/^}$/p' "$PRIVATE/tests/lib/podman-shim.sh")"
unanswered=''
for v in $sshverbs; do
    case "$fakessh" in *"-O $v "*) ;; *) unanswered="$unanswered $v" ;; esac
done
assert_eq  "fake-ssh:answers-every-control-verb-the-launcher-sends" "" "$unanswered"

# EVERY ssh THE LAUNCHER RUNS IGNORES THE STUDENT'S ~/.ssh/config (#397). tunnel_start's master
# always passed -F none; the control calls after it did not, and ssh reads its config before it
# touches the control socket. Measured on OpenSSH 10.3p1: a `Match exec` there is added to every
# forward, and `CanonicalizeHostname yes` with `CanonicalizeFallbackLocal no` makes every one exit
# 255, which tunnel_dyn_forward reads as "busy". STATIC BECAUSE NOTHING DYNAMIC CAN SEE IT: ssh
# finds ~/.ssh through the password database rather than $HOME, so no test can hand it a config.
#
# -F none ON THE ssh LINE, so this stays a grep rather than a parse. The count is the vacuity
# guard and, as with the verbs above, it makes a new call get looked at.
ssh_src="$(run_checker sed 's/^[[:space:]]*#.*//' "$REPO/cs193v" "$PRIVATE/files/cs193v-ui.sh")"
sshcalls="$(died_in "$ssh_src"; printf '%s\n' "$ssh_src" \
            | grep -E '(^|[[:space:]])ssh[[:space:]]+-')"
assert_eq "ssh:seven-ssh-calls-were-found" "7" "$(printf '%s\n' "$sshcalls" | grep -c .)"
assert_eq "ssh:every-call-ignores-the-students-config" "" \
          "$(printf '%s\n' "$sshcalls" | grep -vF -- '-F none' || true)"

# EVERY STATE THE PORT FILE ACCEPTS IS ONE THE SUPERVISOR SETS, AND THE OTHER WAY ROUND (#266).
# A word with no setter names a condition nothing can express, so a check written against it
# passes whatever happens: `no-frames` sat in PW_STATES with nothing to set it, and MANUAL.md's
# "no spurious no-frames state after the wake" could not fail. The other direction costs a
# student: pw_publish_parse refuses a word it does not know, so that state never reaches the file.
# BOTH SIDES THROUGH A CHECKER (#559), with died_in ahead of the stages that keep only some lines.
sup_src="$(run_checker sed 's/^[[:space:]]*#.*//' "$REPO/cs193v")"
sup_states="$(died_in "$sup_src"; printf '%s\n' "$sup_src" | grep -oE 'SUP_STATE=[a-z-]+' \
              | sed 's/^SUP_STATE=//' | LC_ALL=C sort -u | tr '\n' ' ')"
pw_src="$(run_checker sed -n "s/^PW_STATES='\([^']*\)'.*/\1/p" "$PRIVATE/files/cs193v-portwatch")"
pw_states="$(died_in "$pw_src"; printf '%s\n' "$pw_src" \
             | tr ' ' '\n' | grep . | LC_ALL=C sort -u | tr '\n' ' ')"
assert_ne "states:the-supervisor-sets-some" "" "$sup_states"
assert_ne "states:the-port-file-accepts-some" "" "$pw_states"
assert_eq "states:the-supervisor-sets-exactly-what-the-port-file-accepts" "$pw_states" "$sup_states"

# ...and every run in the cheap lane has to repoint the download. As shipped, the bootstrap's
# TARBALL is the real GitHub URL, and that is how the shim tier came to make a live network
# request on every run -- in a tier whose own header says "no podman, no image, no network" --
# with `|| true` hiding what came back.
#
# THE RULE USED TO BE A PROXY AND IS NOW THE THING ITSELF (#280). It used to read "the pristine
# file is never handed to the door", which decided "unedited" from the FILENAME on the call line
# and never looked at what ran. That was wrong in both directions once CS193V_TARBALL existed:
# the natural call names the real file and is perfectly safe, while the copies it used to insist
# on were, with their sed dropped, byte-identical to the original -- so the rule would have gone
# GREEN for a call that really did reach GitHub. What it was always after is that the download is
# repointed, and that is now visible on the call line, so that is what this asserts.
#
# installer_tty IS INCLUDED, AND WAS NOT BEFORE. The sibling rule above whitelists both doors by
# name; this one named only installer_host, so a case written as `installer_tty ...
# install-cs193v.sh` sailed past it. installer_host_rc needs no separate mention -- installer_host
# is a prefix of it.
#
# Assembled second-literal-first for the same reason as the needle above: written in one piece
# this line would match itself. net_arg FIRST is what does it -- the needle is function-then-file,
# so a line carrying the filename ahead of the function name cannot match.
net_arg='install-cs193v.sh'; net_fn='installer_(host|tty)'; net_env='CS193V_TARBALL='
bare="$(lint_grep --skip-comments -E -e "$net_fn.*$net_arg" -- "$PRIVATE"/tests/[0-9][0-9]-*.sh \
        | grep -v "$net_env")"
assert_eq "installer-door:every-run-repoints-the-download" "" "$bare"

# ...AND THE SCRIPT IT RUNS IS SPELT OUT ON THE CALL LINE, which is what the rule above needs in
# order to be about anything. A door called as `installer_tty KEYS "$1"` from a wrapper names no
# file, so neither rule can see what ran or whether it was repointed -- and both then pass, on a
# call that may be starting the shipped bootstrap straight at GitHub.
#
# NOT HYPOTHETICAL, AND THE COST IS THE ARGUMENT FOR THIS BEING STATIC. 25-installer.sh's
# pkgsha_run was written that way and took a doctored copy of the installer from each caller.
# When #280 deleted the copies, every rule here stayed green and the suite reported it as two
# failed assertions in the shim tier, minutes into a run, reading "no such file" -- while the
# four negatives beside them passed on a run that had not happened.
#
# ANY .sh ON THE LINE SATISFIES IT, deliberately: 14-test-harness.sh drives its own probe script
# through the door, which is a legitimate thing to hand it and nothing to do with the download.
# What is refused is a call line that names no script at all. installer_host_rc is spelled out
# rather than left to the prefix, because this needle ends in a space.
#
# THE FILENAME PREFIX IS SKIPPED, not searched: lint_grep puts `.private/tests/10-static.sh:` in
# front of every line, so a bare `.sh` test would find one on all of them and this rule would never fire.
door_call="$net_fn"'(_rc)?[[:space:]]'
nameless="$(lint_grep --skip-comments -E -e "$door_call" -- "$PRIVATE"/tests/[0-9][0-9]-*.sh \
            | grep -vE '^[^:]*:[0-9]+:.*\.sh')"
assert_eq "installer-door:every-call-names-the-script-it-runs" "" "$nameless"

# ─── one place decides what a fixture machine needs ────────────────────────────
# The install tier and the hand-driven sandbox both run the same fixture images, and each used
# to decide a machine's podman flags for itself -- install-sandbox.sh had the nested caps and
# the wsl bind mount, sandbox_run grew a no-podman case, nest_build hardcoded its own. They
# disagreed, and the failure was not subtle: the no-podman fixture installs a real podman, the
# installer asked it a question, and it died with "cannot set up namespace using
# /usr/bin/newuidmap" because only the nested path had SYS_ADMIN. The suite called that case
# green, because it only ever asked `podman --version`, which never touches the runtime.
#
# So the requirements live in machine_flags and this asserts nothing else names them. A rule,
# not a convention: the next person to add a machine cannot reintroduce the split by forgetting
# a convention they never read.
# NOT this file: 10-static.sh names --cap-add=SYS_ADMIN in its own container.args invariant
# list, which is a different job entirely. The rule is about the files that DECIDE what a
# fixture machine gets.
#
# AN ARRAY, AND READ THROUGH lint_grep (#436). It was a space-joined string with a glob in it,
# split unquoted, and each hit was filtered for comments with `^[^:]*:[0-9]+:` -- which a colon in
# the checkout's path pushes off the line number, so comments stopped being skipped.
flagfiles=("$PRIVATE/tests/lib/sandbox.sh" "$PRIVATE/tests/install-sandbox.sh" "$PRIVATE"/tests/2[0-9]-*.sh)
# ASSEMBLED TAIL-FIRST, or this line matches itself and the rule fails on its own definition --
# the third time that has happened in this file, hence the shared idiom.
sa_tail='SYS_ADMIN'; sa_head='--cap-add='
naming="$(lint_grep --skip-comments -e "$sa_head$sa_tail" -- ${flagfiles[@]+"${flagfiles[@]}"})"
assert_eq "fixture-flags:only-one-place-names-SYS_ADMIN" "1" \
          "$(printf '%s\n' "$naming" | grep -c . )"
assert_says "fixture-flags:and-that-place-is-machine_flags" 'lib/sandbox.sh' "$naming"
# The same for the unmask, which is the other departure and the one container.args forbids in
# its wider form -- so a second copy appearing anywhere is worth failing over.
um_tail='=/proc'; um_head='unmask'
naming2="$(lint_grep --skip-comments -e "$um_head$um_tail" -- ${flagfiles[@]+"${flagfiles[@]}"})"
assert_eq "fixture-flags:only-one-place-names-the-unmask" "1" \
          "$(printf '%s\n' "$naming2" | grep -c . )"
# ...and the two devices, which are the other half of what a machine gets. They were demoted from
# the --no-caps flag surface to unconditional constants precisely BECAUSE denying them models
# nothing a student has -- so the risk is no longer that a case disagrees about them, it is that
# a second place starts naming them and the demotion silently becomes a per-case choice again.
dv_tail='/dev/fuse'; dv_head='--device '
naming3="$(lint_grep --skip-comments -e "$dv_head$dv_tail" -- ${flagfiles[@]+"${flagfiles[@]}"})"
assert_eq "fixture-flags:only-one-place-names-dev-fuse" "1" \
          "$(printf '%s\n' "$naming3" | grep -c . )"

# ─── and one place turns the SELinux label off, on the hosts that have one (#119) ──
#
# WHY THIS FLAG NEEDS A RULE MORE THAN THE OTHER THREE DO, and it is not because it is more
# dangerous. It is because DELETING it is invisible on the machines this suite is usually
# developed on. Take away SYS_ADMIN and every host fails the nested tier; take away
# `label=disable` and only an SELinux host notices, because off SELinux the flag is not passed at
# all and its absence changes nothing. So a behavioural test cannot defend it here, and
# `selinux:launcher-bind-mounts-carry-the-relabel` above makes the identical argument for the
# launcher's `,z`: reading the source asserts the rule on every platform.
#
# TWO DIRECTIONS, because both are silent failures. A SECOND copy is the drift these one-place
# rules exist to stop. ZERO copies is the fix being reverted -- and on a Fedora host that reopens
# #119's twelve red assertions, while on Ubuntu it reopens nothing and reddens nothing.
# ASSEMBLED TAIL-FIRST like its neighbours. $flagfiles cannot reach this file today (its glob is
# 2[0-9]-*.sh), so this cannot match its own definition -- but the neighbours' comment records
# three occasions when a rule here did, and the day the list widens is not the day to find out.
ld_tail='=disable'; ld_head='label'
naming6="$(lint_grep --skip-comments -e "$ld_head$ld_tail" -- ${flagfiles[@]+"${flagfiles[@]}"})"
assert_eq "fixture-flags:only-one-place-disables-the-label" "1" \
          "$(printf '%s\n' "$naming6" | grep -c . )"
assert_says "fixture-flags:and-that-place-is-machine_flags-too" 'lib/sandbox.sh' "$naming6"
# ...and no OTHER file may name a --security-opt at all, which is the wider half: the unmask and
# this flag are both spelled that way, and the next fixture privilege probably will be too. A
# count would have to be bumped every time machine_flags legitimately grows one; this does not.
so_tail='-opt'; so_head='--security'
naming7="$(lint_grep --skip-comments -e "$so_head$so_tail" -- ${flagfiles[@]+"${flagfiles[@]}"})"
if [ -n "$naming7" ]; then pass "fixture-flags:the-security-opts-were-found"
else fail "fixture-flags:the-security-opts-were-found" "no --security-opt in ${flagfiles[*]} -- did machine_flags change?"; fi
assert_eq "fixture-flags:no-other-file-names-a-security-opt" "" \
          "$(printf '%s\n' "$naming7" | grep -v 'lib/sandbox.sh' || true)"

# ─── ...and Tier A is denied it, because nothing starts inside Tier A (#119) ────
#
# THE SCOPING THAT IS EASY TO GET WRONG, AND WAS. SB_BASE defaults to `machine`, which IS a nested
# base, and five of 26-installer-sandbox.sh's sb_machine calls name no base at all -- so eight
# Tier A cases run on a nested base and receive the whole nesting flag set. They start no container
# inside (the installer dead-ends at check_podman, or has no network), so they have no use for
# the label being off, and one of them carries an exact-set `podman diff` audit that has no
# business changing because of a flag it does not need.
#
# So sandbox_run appends the drop name, and this is the assertion that it still does. Stated as
# the OLD spelling being gone AND the new one being present, because a half-applied edit -- the
# drop name deleted, the four-argument call restored -- is exactly what this must catch, and only
# the second half would notice.
sr_deny='"${SB_NO_CAPS:+$SB_NO_CAPS,}label"'
sr_bare='"$SB_NO_CAPS" "$SB_PLATFORM"'
assert_eq "fixture-flags:tier-a-asks-for-the-label-to-be-dropped" "1" \
          "$(grep -c -F -- "$sr_deny" "$PRIVATE/tests/lib/sandbox.sh" || true)"
assert_eq "fixture-flags:and-no-longer-passes-the-bare-drop-list" "0" \
          "$(grep -c -F -- "$sr_bare" "$PRIVATE/tests/lib/sandbox.sh" || true)"

# ─── one place removes software from a fixture ─────────────────────────────────
# The OTHER axis, and the more destructive one. --no-prereqs subtracts packages at boot, and the
# suite's run.sh, the nested case's own script and the hand-driven tool all need it -- so all
# three call `sandbox arrange` and the removal itself is written once, in lib/sandbox-guest.sh.
# This is the same rule as above for the same reason: the wsl.conf arrangement WAS duplicated
# between run.sh and that file, and the copies disagreed for long enough that --wslconf silently
# did nothing in one of them.
rm_tail='remove -y'; rm_head='apt-get '
naming4="$(lint_grep --skip-comments -e "$rm_head$rm_tail" -- "$PRIVATE"/tests/lib/*.sh "$PRIVATE"/tests/*.sh)"
assert_eq "fixture-prereqs:only-one-place-removes-a-package" "1" \
          "$(printf '%s\n' "$naming4" | grep -c . )"
assert_says "fixture-prereqs:and-that-place-is-sandbox-guest" 'lib/sandbox-guest.sh' "$naming4"
# AND THE SAME FOR dnf, which joined the harness when the installer learned Fedora. A rule that
# only knew about apt would let the very split it exists to prevent reappear through a second
# package manager -- which is exactly how this would go wrong, since the natural place to put a
# dnf removal is next to the case that needs it rather than in the one table.
rmd_tail='remove -y'; rmd_head='dnf '
naming5="$(lint_grep --skip-comments -e "$rmd_head$rmd_tail" -- "$PRIVATE"/tests/lib/*.sh "$PRIVATE"/tests/*.sh)"
assert_eq "fixture-prereqs:only-one-place-removes-with-dnf" "1" \
          "$(printf '%s\n' "$naming5" | grep -c . )"
assert_says "fixture-prereqs:and-that-place-is-sandbox-guest-too" 'lib/sandbox-guest.sh' "$naming5"

# ─── nothing that can EXIT is called from a command substitution ───────────────
# lib/assert.sh:57-58 states the invariant this rule enforces -- "`exit` really does end the
# suite: no assertion in this suite is called from a subshell" -- and #164 is what it cost when
# one call site stopped obeying it. `DYN2="$(dyn_ports 2)"` put the fixture every port assertion
# rests on inside a `$( )`, so its `exit 1` ended the subshell, 60-container.sh carried on, and
# the run recorded `PASS ports:no-forward-is-lan-exposed` -- one of the three security properties
# -- against an empty pid filter that matched nothing.
#
# EVERY ASSERTION IS ON THE LIST, not just the four require_* and dyn_ports: pass, fail, record
# and skip all reach _emit, whose `exit 97` is the full-disk guard #76 bought, and it would be
# swallowed exactly the same way. Third time the subshell boundary has eaten something
# load-bearing here, so it is a rule rather than a fix.
#
# NO VALUE HELPER IS ON IT, and since #442 none needs to be: the tunnel helpers' refusals stop the
# suite from inside any `$( )` (fwd_refuse in lib/assert.sh), so capturing fwd_master_pids or
# tunnel_owner_pid cannot swallow one -- which a grep could never have policed, because every
# caller has to capture them. fwd_init and fwd_require_ctl stay listed as statements: neither
# prints anything, so a `$( )` around either is a mistake whatever it does on failure.
#
# THE SINGLE-LINE `$( )` FORM ONLY, which is worth being honest about: a substitution spanning
# lines, or an assertion on the right of a pipe, is invisible to a grep. Both were measured at
# zero across the suites when this landed, and every guard in them is the statement form
# `... || { fail ...; exit 1; }`.
exitful='dyn_ports|fwd_init|fwd_require_ctl|require_cmd|require_image|require_running|require_tunnel'
exitful="$exitful|pass|fail|skip|record|assert_[a-z_]+"
subshelled="$(lint_grep --skip-comments -E -e '\$\([[:space:]]*('"$exitful"')([[:space:]]|\))' \
              -- "$PRIVATE"/tests/[0-9][0-9]-*.sh "$PRIVATE"/tests/lib/*.sh)"
assert_eq "harness:no-exiting-helper-runs-in-a-subshell" "" "$subshelled"

# ...AND NOTHING THAT DROPS dyn_ports' MEMO, the same boundary eating state rather than an exit
# (#443). Every teardown of dyn_serve's servers clears $DYN_PORTS through dyn_servers_gone, and one
# run inside a `$( )` clears the subshell's copy and leaves the suite's naming ports that nothing
# serves. Same single-line limit as the rule above, and a wider boundary after the name: a `;`, a
# `&&` or a redirect ends the call just as a space does, and drops the reset just the same.
#
# THE LIBRARY'S HELPERS ONLY. 80-launcher-live.sh captures its release_container wrappers, LV and
# LB, at three sites, and listing them meant copying their bodies there to guard nothing: that suite
# never calls dyn_ports, so its memo is never set.
#
# AND IT PROVES IT READ ITS FILES, which the rule above does not (#432's lesson, 94e17a7's shape):
# the list is an array, so a checkout path with a space cannot split it; grep's exit 2 travels as
# $CHECKER_DIED, so "could not read" cannot pass as "found nothing"; and a specimen under a hostile
# path must be found, one line per boundary, with its commented-out capture skipped. ASSEMBLED, because this file is on the list.
memoful='dyn_serve_stop|dyn_servers_gone|clean_vt_processes|release_container|hold_container'
# THROUGH lint_grep, WHICH SKIPS COMMENTS ITSELF (#436). The skip used to be a `^[^:]*:[0-9]+:`
# filter on grep -Hn's output, and a colon in the checkout's path moved the line number out of it.
memo_scan() {                         # memo_scan FILE... -> the hits, or $CHECKER_DIED
    lint_grep --skip-comments -E -e '\$\([[:space:]]*('"$memoful"')([[:space:]]|[);&|<>])' -- "$@"
}
memo_tmp="$(new_tmpdir)"
case "$(memo_scan "$memo_tmp/absent" 2>/dev/null)" in
    *"$CHECKER_DIED"*) pass "harness:memo-scan-fails-on-a-file-it-cannot-read" ;;
    *) fail "harness:memo-scan-fails-on-a-file-it-cannot-read" \
            "grep was handed a file that does not exist and the scan reported nothing" ;;
esac
memo_specimen="$memo_tmp/$HOSTILE_NAME/planted.sh"
mkdir -p "${memo_specimen%/*}"
{ printf 'out="$(%s)"\n' release_container
  printf 'out="$(%s; L --rebuild)"\n' hold_container
  printf '# out="$(%s)"\n' release_container
} > "$memo_specimen"
memo_files=("$PRIVATE"/tests/[0-9][0-9]-*.sh "$PRIVATE"/tests/lib/*.sh "$memo_specimen")
memo_raw="$(memo_scan ${memo_files[@]+"${memo_files[@]}"})"
case "$memo_raw" in
    *"$memo_specimen:1:"*"$memo_specimen:2:"*) pass "harness:memo-scan-finds-a-planted-capture" ;;
    *) fail "harness:memo-scan-finds-a-planted-capture" \
            "the scan did not report both captures planted in $memo_specimen" ;;
esac
assert_not_contains "harness:memo-scan-skips-a-comment-under-a-hostile-path" "$memo_specimen:3:" "$memo_raw"
memosub="$(printf '%s\n' "$memo_raw" | grep -vF -- "$memo_specimen:" || true)"
assert_eq "harness:no-memo-dropping-helper-runs-in-a-subshell" "" "$memosub"
rm -rf "$memo_tmp"

# AN ABSENCE CHECK MUST TELL "ABSENT" FROM "COULD NOT READ" (#559, #586). Every negative assertion,
# assert_eq NAME "", assert_eq NAME "0" over a count, and assert_ne against anything but "" passes
# on a failed read: `cat` of a missing file prints nothing, nothing contains no needle, and a count
# of nothing is 0. So does an assert_eq whose two sides can fail alike, and an assert_ne whose
# refused side can. lib/readerscan.py names each one whose value comes from a bare reader --
# directly, through a one-statement helper that reads or counts, through a `< FILE` redirect, or
# through a variable last filled that way -- or from a checked read piped into a stage that can drop
# the sentinel. run_checker, run_grep, lint_grep and died_in are the ways through; a fallback that
# prints a message answers only assert_eq NAME "". WHAT IT CANNOT SEE is listed so nobody reads
# green as more than it is: helpers of more than one statement, taint carried from one variable into
# another, readers missing from its READERS list (podman, git, comm and diff among them), and
# hand-written emptiness tests. It is a tokenizer for assertion arguments, not a shell, and it
# prints $CHECKER_DIED for a file it cannot read or a statement it cannot parse.
#
# THE SPECIMEN IS WRITTEN WITH A LEADING @, AND ITS ONE `; assert` AS `;%`, because this file is
# on the list.
rs_scan() { python3 "$PRIVATE/tests/lib/readerscan.py" "$CHECKER_DIED" "$@"; }   # rs_scan FILE...
rs_tmp="$(new_tmpdir)"
case "$(rs_scan "$rs_tmp/absent")" in
    *"$CHECKER_DIED"*) pass "readers:the-scan-fails-on-a-file-it-cannot-read" ;;
    *) fail "readers:the-scan-fails-on-a-file-it-cannot-read" \
            "readerscan.py was handed a file that does not exist and reported nothing" ;;
esac
rs_specimen="$rs_tmp/$HOSTILE_NAME/planted.sh"
mkdir -p "${rs_specimen%/*}"
sed -e 's/^@//' -e 's/;%/; /' > "$rs_specimen" <<'SPECIMEN'
@assert_eq "bare" "" "$(cat "$F")"
@assert_not_contains "filtered" "x" "$(run_checker sed -n 1p "$F" | grep y)"
@v="$(run_checker cat "$F")"
@assert_eq "var-filtered" "" "$(printf '%s\n' "$v" | grep y)"
@w="$(sed 1p "$F")"
@assert_says_not "var-bare" "x" \
@                "$w"
@# before #559: f;%assert_eq "commented" "" "$(cat "$F")"
@assert_eq "checked" "" "$(run_checker cat "$F")"
@assert_eq "died-in" "" "$(died_in "$v"; printf '%s\n' "$v" | grep y)"
@assert_eq "nested-quotes" "" "$(f "O'Brien" | grep -v "a b")"
@assert_eq "pattern-file" "" "$(printf '%s\n' "$v" | grep -vxF -f "$F")"
@assert_eq "pattern-file-checked" "" "$(printf '%s\n' "$v" | run_grep -vxF -f "$F")"
@rd() { cat "$F"; }
@assert_says_not "helper" "x" "$(rd)"
@assert_ne "ne-literal" "efbbbf" "$(head -c 3 "$F" | od -An -tx1)"
@assert_ne "ne-empty" "" "$(cat "$F")"
@assert_eq "count" "" "$(grep x "$F" | wc -l)"
@assert_eq "answers" "" "$(python3 x.py "$F" || printf 'failed\n')"
@u="$(sed 1p "$F")"
@assert_eq "printf-of-bare" "" "$(printf '%s\n' "$u" | grep y)"
@assert_eq "python-filter" "" "$(run_checker cat "$F" | python3 -c pass)"
@assert_eq "count-of-a-read" "0" "$(cat "$F" | wc -l)"
@assert_eq "count-of-a-checked-read" "0" "$(printf '%s\n' "$v" | grep -c y)"
@c="$(printf 'a b')"
@assert_eq "count-of-a-computed-value" "0" "$(printf '%s' "$c" | grep -c y)"
@assert_eq "count-behind-died-in" "0" "$(died_in "$v"; printf '%s\n' "$v" | grep -c y)"
@cnt() { cat "$F" | wc -l; }
@assert_eq "count-helper" "0" "$(cnt)"
@assert_eq "zero-fallback" "0" "$(awk 'END { print NR }' "$F" || printf 0)"
@assert_ne "redirect" "x" "$(base64 < "$F")"
@assert_eq "both-sides" "$(cat "$F")" "$(cat "$G")"
@assert_eq "one-side" "abc" "$(cat "$F")"
@assert_ne "refused-side" "$(cat "$F")" "lit"
@assert_not_contains "fallback-negative" "x" "$(cat "$F" || printf 'failed\n')"
SPECIMEN
rs_raw="$(rs_scan "$PRIVATE"/tests/[0-9][0-9]-*.sh "$PRIVATE"/tests/lib/*.sh "$rs_specimen")"
rs_mine="$(printf '%s\n' "$rs_raw" | grep -F -- "$rs_specimen:")"
for rs_shape in 1:bare:bare 2:filtered:filtered 4:var-filtered:var-filtered 6:var-bare:var-bare \
                12:bare:pattern-file 15:bare:helper 16:bare:ne-literal 21:var-bare:printf-of-bare \
                22:filtered:python-filter 23:count:count-of-a-read \
                24:count:count-of-a-checked-read 29:count:count-helper 30:count:zero-fallback \
                31:bare:redirect 32:both-sides:both-sides 34:refused-side:refused-side \
                35:bare:fallback-negative; do               # LINE:SHAPE:LABEL
    rs_n="${rs_shape%%:*}"; rs_label="${rs_shape##*:}"
    rs_why="${rs_shape#*:}"; rs_why="${rs_why%%:*}"
    rs_line="$(printf '%s\n' "$rs_mine" | grep -F -- "$rs_specimen:$rs_n: ")"
    case "$rs_line" in
        *": $rs_why: "*) pass "readers:the-scan-finds-a-planted-$rs_label" ;;
        *) fail "readers:the-scan-finds-a-planted-$rs_label" \
                "line $rs_n of $rs_specimen was not reported as $rs_why:
$rs_mine" ;;
    esac
done
assert_eq "readers:the-scan-passes-comments-and-checked-reads" "17" \
          "$(printf '%s\n' "$rs_mine" | grep -c .)"
assert_eq "readers:no-absence-check-reads-through-a-bare-reader" "" \
          "$(died_in "$rs_raw"; printf '%s\n' "$rs_raw" | grep -vF -- "$rs_specimen:")"
rm -rf "$rs_tmp"

# Expanding an empty array under `set -u` is fatal on bash < 4.4. Every such expansion
# must be guarded with the ${arr[@]+"${arr[@]}"} idiom.
#
# WIDENED TWICE OVER, because the narrow form could not have caught the bug it exists for. It
# scanned two files for five hardcoded names, and F2 was `MACHINE_FLAGS` in lib/sandbox.sh: wrong
# file, wrong name. It is now ANY array name, over the same glob-minus-convention as the rule
# above, so a sixth array in a seventh file is covered without anyone remembering to add it.
#
# KEEP -vE. Written as `grep -v '+"\$\{'` the filter is a BRE with an unescaped `+`, which BSD
# grep rejects outright -- "braces not balanced", rc 2, no output -- and inside the house
# `$(... || true)` idiom the whole rule would then go silently green on the one platform it
# exists for.
# The bash-4 ban's product files and the test suite's: the same two lists.
eafiles=(${b4files[@]+"${b4files[@]}"} ${b32files[@]+"${b32files[@]}"})
# COMMENTS EXEMPT, the same way the only-one-place rules above do it: explaining the hazard means
# quoting it, and lib/sandbox.sh's note on why it uses `+=` does exactly that. The first version
# of this widening failed on that comment.
bare="$(lint_grep --skip-comments -E -e '"\$\{[A-Za-z_][A-Za-z0-9_]*\[@\]\}"' -- ${eafiles[@]+"${eafiles[@]}"} \
        | grep -vE '\+"\$\{')"
assert_eq  "bash32:empty-array-expansions-guarded" "" "$bare"

# ─── `$?` may not be the first thing a `then` branch reads  (#303) ─────────────
# IN ONE SENTENCE: inside `if ! cmd; then`, `$?` is the status of the NEGATION and not of cmd --
# 0, in bash, dash and sh alike -- so a branch that OPENS by capturing it captures nothing. #303
# is that bug: install-cs193v.sh read `dl_rc=$?` there, the value was always 0, and the
# `curl:60|wget:5` certificate refusal under it was unreachable for a release. The same hazard
# reads `$?` first after a bracket condition, where it is the test's status rather than a
# command's.
#
# SHELLCHECK CANNOT DO THIS ONE, which is why there is a rule here instead of a directive
# somewhere. SC2319 is exactly this diagnosis and it DOES fire on the bracket form; measured on
# 0.11.0 it is SILENT on `if ! f; then rc=$?` at every severity including --enable=all, and
# silent on install-cs193v.sh in full. shellcheck:bootstrap already runs that file with no
# --exclude at all, so there was never anything suppressed to switch back on.
#
# THE FIRST STATEMENT ONLY, AND THAT IS THE WHOLE DISCRIMINATOR. files/cs193v-ui.sh:505 is
# `if ! kill -0 "$pid" 2>/dev/null; then wait "$pid"; rc=$?; break; fi`, which is CORRECT -- the
# `$?` there is wait's. Truncating the branch at its first `;` leaves `wait "$pid"`, so that line
# stays green, while a branch whose first statement IS the capture does not. Measured over every
# file in the list below: one hit, the bug, and nothing else.
#
# KEYED ON `then` RATHER THAN ON `if !`, deliberately broader. It needs no condition parsing, so
# `elif`, a multi-line condition and a `then` on its own line all come free, and it subsumes the
# bracket form shellcheck already covers.
dq_then_first() {                     # dq_then_first FILE... -> one line per violation
    do_awk '
        function first_stmt(s,  n) {
            sub(/^[ \t]+/, "", s); n = index(s, ";")
            if (n > 0) s = substr(s, 1, n - 1)
            return s
        }
        FNR == 1 { pend = 0 }
        /^[ \t]*#/ { next }
        pend == 1 {
            s = first_stmt($0)
            if (s == "") next
            if (s ~ /[$][?]/) printf "%s:%d:%s\n", FILENAME, FNR, $0
            pend = 0; next
        }
        /(;[ \t]*|^[ \t]*)then([ \t]|$)/ {
            rest = $0; sub(/.*then/, "", rest)
            if (first_stmt(rest) == "") { pend = 1; next }
            if (first_stmt(rest) ~ /[$][?]/) printf "%s:%d:%s\n", FILENAME, FNR, $0
        }
    ' "$@"
}
# SIX FILES BEYOND $eafiles, ALL PRODUCT SCRIPTS THAT READ `$?` AND WERE IN NO LIST. Measured
# when they were added: they trip nothing today, which is the argument the bash32 rule's own
# comment makes for its widening. A SEPARATE list rather than widening $eafiles, so a bug fix
# does not quietly move an unrelated rule's coverage as a side effect.
dqfiles=(${eafiles[@]+"${eafiles[@]}"} "$PRIVATE/files/setup-git" "$PRIVATE/files/open-url"
         "$PRIVATE/files/cs193v-shell" "$PRIVATE/files/cs193v-portwatch" "$PRIVATE/files/entrypoint.sh"
         "$PRIVATE/macapp/cs193v-run")
# THROUGH run_checker, so an awk that could not open a file is $CHECKER_DIED rather than silence.
assert_eq "dollarq:not-the-first-read-in-a-then-branch" "" \
          "$(run_checker dq_then_first ${dqfiles[@]+"${dqfiles[@]}"})"

dq_tmp="$(mktemp -d "${TMPDIR:-/tmp}/cs193v-dollarq.XXXXXX")"
# AND THE RULE GOES RED ON THE TEXT THAT ACTUALLY BROKE, rather than on an invented specimen --
# d45b40b's shape and its reason: a rule demonstrated against something written to satisfy it has
# only proved that the something matches. These are install-cs193v.sh:395-399 as they stood.
#
# ASSEMBLED RATHER THAN QUOTED, because $dqfiles above covers the test suite and therefore covers
# THIS file: a heredoc holding those lines verbatim would be a real violation sitting in the
# scanner, and the rule would flag itself. Same self-match hazard the door needle at the bottom of
# this file is assembled tail-first to dodge; the pieces below are inert on every line.
dq_then='then'
dq_status='$?'
{ printf 'if ! download_to "$BOOT_TMP/course.tar.gz" "$(tarball_url)" 2>"$DL_LOG"; %s\n' "$dq_then"
  printf '    # AND dl_rc IS ALWAYS 0 HERE, SO THE ARM BELOW IS DEAD.\n'
  printf '    dl_rc=%s\n' "$dq_status"
  printf '    case "$TOOL:$dl_rc" in\n        curl:60|wget:5) refuse "cert" ;;\n    esac\nfi\n'
} > "$dq_tmp/bad.sh"
assert_ne "dollarq:the-rule-catches-the-bug-it-exists-for" "" "$(dq_then_first "$dq_tmp/bad.sh")"
# AND IT STAYS QUIET ON EVERY FORM THAT IS LEGITIMATELY VALID, so the rule cannot be satisfied by
# banning `$?` outright. The first two lines are files/cs193v-ui.sh:505 and :567 verbatim -- the
# near-misses a matcher keyed on `if !` alone, or on `$?` anywhere in the branch, would fail.
#
# THESE ARE SAFE TO QUOTE where the bad ones were not: each is green BY CONSTRUCTION, so a copy
# sitting in this file is not a violation, and the rule reading it here changes nothing.
cat > "$dq_tmp/good.sh" <<'DQGOOD'
if ! kill -0 "$pid" 2>/dev/null; then wait "$pid"; rc=$?; break; fi
kill -0 "$pid" 2>/dev/null || { wait "$pid" 2>/dev/null; rc=$?; }
if ! f; then
    g
    rc=$?
fi
f
rc=$?
DQGOOD
assert_eq "dollarq:the-rule-passes-the-correct-forms" "" "$(dq_then_first "$dq_tmp/good.sh")"
rm -rf "$dq_tmp"

# ─── a wait re-reads its condition on every poll, or it is a sleep  (#378) ─────
# `wait_until SECS ... sh -c "..."` and the tmux harness's hx_until family take their condition
# as a STRING and run it again on every poll. A `$(` or a backtick that the caller's shell expands
# runs once, while the arguments are being built, so every poll tests the same frozen answer. #378
# was that: 60-container.sh's wait for a v6lo reason handed `sh -c` the text `[ -n "" ]`, false
# forever, and paid its full ceiling on every run (rc 1 after 18.3 s, against rc 0 in 0.52 s
# written as a function). In hx_test_forbidden_keys, which evals its probe before and after each
# key, the same mistake is worse than slow: before and after are always equal, and the check that
# nothing changed passes by construction.
#
# `wait_until SECS [ ... ]` and `wait_until SECS test ...` are held to it too: they re-run a
# comparison whose every operand was fixed before the first poll.
#
# NOT A BAN ON SUBSTITUTION NEAR A WAIT. lib/frozen-waits.py reads the condition as shell words
# and flags only what the CALLER expands: escaped `\$(`, single quotes and arithmetic `$((` are
# all fine, and so is any other argument -- hx_until's expected value, or a function's operand, is
# meant to be computed once. A call in a comment or a string is not a call, as far as the text
# before it on its own line can tell. Its docstring has the rest.
frozen_waits() {                      # frozen_waits [--count] FILE... -> one line per violation
    python3 "$PRIVATE/tests/lib/frozen-waits.py" "$@" 2>&1 || printf 'frozen-waits-scan-failed\n'
}
# The derived list plus tmux-harness/, which that list exempts from shellcheck and style but which
# is where every hx_until lives.
#
# BOTH HALVES MUST BE REACHED before the verdict means anything: a list or a pattern that stopped
# reaching one of them would leave that half green forever. Counted WITHOUT this file, whose own
# specimens below would otherwise satisfy both halves on their own.
ws_files=() ws_reach=()
for f in ${testfiles[@]+"${testfiles[@]}"} "$PRIVATE"/tests/tmux-harness/*.sh; do
    ws_files+=("$f")
    case "$f" in */10-static.sh) ;; *) ws_reach+=("$f") ;; esac
done
ws_sites="$(frozen_waits --count ${ws_reach[@]+"${ws_reach[@]}"})"
record "waits:condition-words-examined" "$ws_sites"
case "$ws_sites" in
    "wait="[1-9]*" hx="[1-9]*) pass "waits:the-scan-reaches-both-kinds-of-wait" ;;
    *) fail "waits:the-scan-reaches-both-kinds-of-wait" "got '$ws_sites' -- one kind of wait has no
call site the pattern recognises any more. Did they move, or change shape?" ;;
esac
assert_eq "waits:no-condition-is-expanded-by-the-caller" "" \
          "$(frozen_waits ${ws_files[@]+"${ws_files[@]}"})"

# AND THE RULE GOES RED ON THE LINE THAT BROKE, and on every shape it claims. ASSEMBLED, for the
# reason the dollarq specimens above are: this file is in $ws_files, so the bad lines written out
# here would be violations in the scanner's own input. Scanned from inside $ws_tmp, so a colon in
# $TMPDIR cannot move the line number out of the second field.
ws_tmp="$(new_tmpdir)"
ws_cs='$(' ws_bq='`' ws_wu=wait_until ws_hx=hx_until ws_ok=hx_until_ok ws_ne=hx_until_ne
ws_fk=hx_test_forbidden_keys ws_ke=hx_test_key_encodings
ws_lines() { (cd "$ws_tmp" && frozen_waits "$1") | cut -d: -f2 | do_tr '\n' ' ' | sed 's/ *$//'; }
printf '%s 15 sh -c "[ -n \\"%sdyn_reason "$PV")\\" ]" >/dev/null 2>&1 || true\n' \
       "$ws_wu" "$ws_cs" > "$ws_tmp/bad-378.sh"
assert_eq "waits:the-rule-catches-the-bug-it-exists-for" "1" "$(ws_lines bad-378.sh)"
# A word that goes on past its closing quote; a shell later in CMD; a continuation, `-ec` and
# `/bin/sh`; a backtick; `\\` before `$(`, which escapes the backslash and not the `$`; a call
# inside a substitution, which is still a call; `-e -c` and `-c --`; a `$(` inside arithmetic; and
# the two ways of writing the #378 line with no `sh -c` at all.
{ printf '%s 15 sh -c "[ -n "%sx)" ]"\n'                       "$ws_wu" "$ws_cs"
  printf '%s 15 podman exec "$NAME" sh -c "test -s %sx)"\n'    "$ws_wu" "$ws_cs"
  printf '%s 15 \\\n    sh -ec "[ -n \\"%sx)\\" ]"\n'          "$ws_wu" "$ws_cs"
  printf '%s 15 /bin/sh -c "test -n %sx%s"\n'                  "$ws_wu" "$ws_bq" "$ws_bq"
  printf '%s 15 bash -c "test -s \\\\%sx)/f"\n'                "$ws_wu" "$ws_cs"
  printf 'ok="%s%s 15 sh -c "test -s %sx)" && echo up)"\n'     "$ws_cs" "$ws_wu" "$ws_cs"
  printf '%s 15 sh -e -c "[ -n \\"%sx)\\" ]"\n'                "$ws_wu" "$ws_cs"
  printf '%s 15 sh -c -- "test -n %sx)"\n'                     "$ws_wu" "$ws_cs"
  printf '%s 15 sh -c "[ %s( %scat f) + 1 )) -gt 0 ]"\n'       "$ws_wu" "$ws_cs" "$ws_cs"
  printf '%s 15 [ -n "%sx)" ]\n'                               "$ws_wu" "$ws_cs"
  printf '%s 15 test -n "%sx)"\n'                              "$ws_wu" "$ws_cs"
} > "$ws_tmp/bad-wait.sh"
assert_eq "waits:the-rule-catches-every-wait_until-shape" "1 2 3 5 6 7 8 9 10 11 12" \
          "$(ws_lines bad-wait.sh)"
# Every name in the family, each at the argument it evals; unquoted; and a continuation.
{ printf '%s "hx_cap $S | grep -qF %spwd)" 6\n'      "$ws_ok" "$ws_cs"
  printf '%s %sprobe_name) bash 8\n'                  "$ws_hx" "$ws_cs"
  printf '%s "%sprobe_win)" "$before" 6\n'            "$ws_ne" "$ws_cs"
  printf '%s \\\n  "test -n %scat f%s" 6\n'           "$ws_ok" "$ws_bq" "$ws_bq"
  printf '%s "$S" "%sprobe_struct)"\n'                "$ws_fk" "$ws_cs"
  printf '%s "$S" alt-left "%sprobe_win)" moved\n'    "$ws_ke" "$ws_cs"
} > "$ws_tmp/bad-hx.sh"
assert_eq "waits:the-rule-catches-every-hx-shape" "1 2 3 4 6 7" "$(ws_lines bad-hx.sh)"
# AND STAYS QUIET ON THE FORMS THAT ARE RIGHT. The first three are lib/assert.sh's hold_container,
# tmux-harness/suite.sh's click check and its forbidden-keys call, verbatim: the escaped `\$(`, the
# arithmetic `$((` and a probe passed by name are the near-misses a matcher keyed on `$(` alone
# would fail. The last three are not calls at all, or not that call: one in a trailing comment,
# one in a string, and a wait whose comment mentions `sh -c`.
cat > "$ws_tmp/good.sh" <<'WSGOOD'
wait_until 15 sh -c "[ \"\$(podman inspect $NAME --format '{{.State.Status}}' 2>/dev/null)\" = running ]"
hx_until_ok "hx_cap $S | grep -qF '[<0;20;$((click_row - 3))m'" 6
hx_test_forbidden_keys "$S" probe_struct \
  'Kill|Respawn|New Window|Horizontal|Vertical|Swap|Rename|\(detached\)|choose|--INSERT--|SCROLLED BACK'
wait_until 15 has_reason "$PV" || true
wait_until 15 has_reason "$(dyn_free_port)" || true
wait_until 15 sh -c 'test -n "$(cat "$1")"' sh "$f"
wait_until 15 [ -s "$f" ] || true
hx_until 'hx_cap "$S" | sed -n 2p | tr -d " "' '+NEWTAB' 6
hx_until probe_name "$(cat "$want")" 8
# wait_until 15 sh -c "[ -n \"$(dyn_reason "$PV")\" ]"
echo ok   # wait_until 15 sh -c "[ -n \"$(dyn_reason "$PV")\" ]"
echo 'wait_until 15 sh -c "[ -n \"$(dyn_reason "$PV")\" ]"'
wait_until 15 container_up   # unlike sh -c "$(x)"
WSGOOD
assert_eq "waits:the-rule-passes-the-correct-forms" "" "$(frozen_waits "$ws_tmp/good.sh")"
rm -rf "$ws_tmp"

# ─── the dependency registry: one row shape, one package name per family (#195) ─
# TWO GATES OVER lib/portable.sh's PT_REGISTRY, and #195 bought both.
#
# THE ROW SHAPE FIRST, because the wire between the registry and the report is POSITIONAL and
# truncates IN SILENCE. pt_missing reads a row with `IFS='|' read -r kind name why mac deb fed`
# and the preflight reads pt_missing's output the same way -- and `read` puts everything left
# over into its LAST variable. So a row that grows a column while one of those two readers does
# not produces `sudo apt install -y iproute2|iproute`: a fix line nobody can type, out of a run
# that reported no error at all. Nothing checked the shape before, because the only gates on
# that file are shellcheck and `bash -n` and both are blind to a table.
ptreg="$(sed -n "/^PT_REGISTRY='/,/'\$/p" "$PRIVATE/tests/lib/portable.sh")"
ptreg="${ptreg#PT_REGISTRY=\'}"
ptreg="${ptreg%\'}"
# THE EXTRACTION IS ASSERTED FIRST, for the reason carve_func's own comment gives: an empty
# carving sourced is a test that asserts nothing and passes, and an empty $ptreg would make the
# field count below hold over no rows at all.
assert_match "preflight:the-registry-was-readable" '^cmd\|shellcheck\|' "$ptreg"
misshapen="$(printf '%s\n' "$ptreg" | do_awk -F'|' 'NF != 6 { printf "%d fields: %s\n", NF, $0 }')"
assert_eq "preflight:every-registry-row-has-six-fields" "" "$misshapen"

# AND THE PACKAGE NAMES, AGAINST THE INSTALLER'S OWN TABLE. install-cs193v.sh:470-473 states the
# invariant this enforces -- "THE POINT IS THAT THERE IS ONE COPY ... a fix for one family that
# missed the other would have shown a student `Install openssh-client` and then installed
# something else" -- and #195 is that sentence coming true one level up: the gate had two COLUMNS
# where the installer has two FAMILIES, so every non-Darwin machine read the Debian one.
#
# THE REGISTRY CANNOT BE THAT TABLE, which is why this detects drift instead of preventing it:
# coreutils, python3 and the linter are the test suite's dependencies and no business of the
# installer's, and PKG_CA and PM_UPGRADE are no business of the gate's. Only the cells that
# appear in both are compared. fixtures/Containerfile.runner:22-23 records the same choice for
# its own duplicated tool list -- "self-detecting rather than a maintenance risk".
#
# THE INSTALL VERB IS DELIBERATELY NOT COMPARED. The installer runs `apt-get install -y` because
# it is a script; the gate prints `sudo apt install -y` because a human is about to type it.
# Both are right, and an equality here could only be satisfied by making one of them wrong.
# 14-test-harness.sh asserts the verbs behaviourally instead, one arm per family.
pt_col() {                            # pt_col ROW_NAME COLUMN -> that cell of PT_REGISTRY
    printf '%s\n' "$ptreg" | do_awk -F'|' -v n="$1" -v c="$2" '$2 == n { print $c }'
}
reg_tmp="$(mktemp -d "${TMPDIR:-/tmp}/cs193v-ptreg.XXXXXX")"
if carve_func "$PRIVATE/install-utils.sh" distro_packages "$reg_tmp/dp.sh"; then
    pass "preflight:the-installer-s-table-was-carvable"
    # THE PM_/PKG_ GLOBALS ARE PRE-BLANKED because distro_packages leaves them untouched for a
    # family it does not know and this suite runs under `set -u` -- 25-installer.sh:467 makes the
    # same arrangement for the same reason. In full, not only the four cells compared below:
    # distro_packages sets all eight, and a subset would make the next comparison added here
    # depend on whether its cell happened to be one of the four.
    #
    # The directive is for the ${!2} read, which shellcheck cannot see, and it sits above the
    # whole function because one above the assignments covers only the first command on the line.
    # shellcheck disable=SC2034
    dp_cell() {                       # dp_cell FAMILY VAR -> the installer's value for that cell
        ( . "$reg_tmp/dp.sh"
          PM_REFRESH=''; PM_INSTALL=''; PM_UPGRADE=''
          PKG_PODMAN=''; PKG_UIDMAP=''; PKG_SSH=''; PKG_CURL=''; PKG_CA=''
          distro_packages "$1"
          printf '%s' "${!2}" )
    }
    # ssh IS THE CELL THE INSTALLER'S HEADER WARNS ABOUT BY NAME, and it is the row #195 lists
    # third. `openssh-client` and `openssh-clients` differ by one character across two families.
    assert_eq "preflight:ssh-agrees-with-the-installer-on-debian" \
              "$(dp_cell debian PKG_SSH)" "$(pt_col ssh 5)"
    assert_eq "preflight:ssh-agrees-with-the-installer-on-fedora" \
              "$(dp_cell fedora PKG_SSH)" "$(pt_col ssh 6)"
    # THE TWO ssh ROWS SHARE ONE PACKAGE, which is why the `all of them:` line carries one word
    # for both of them. Asserted rather than assumed: on Fedora the FILE /usr/bin/ssh-keygen
    # belongs to `openssh` rather than to `openssh-clients`, and it is only openssh-clients'
    # Requires on that exact version that makes the shared cell true there.
    assert_eq "preflight:ssh-keygen-shares-the-ssh-package-on-debian" \
              "$(pt_col ssh 5)" "$(pt_col ssh-keygen 5)"
    assert_eq "preflight:ssh-keygen-shares-the-ssh-package-on-fedora" \
              "$(pt_col ssh 6)" "$(pt_col ssh-keygen 6)"
    assert_eq "preflight:curl-agrees-with-the-installer-on-debian" \
              "$(dp_cell debian PKG_CURL)" "$(pt_col curl 5)"
    assert_eq "preflight:curl-agrees-with-the-installer-on-fedora" \
              "$(dp_cell fedora PKG_CURL)" "$(pt_col curl 6)"
    # THE uidmap CELL, WHICH IS THE ROW #195 LEADS WITH. install-cs193v.sh:501 sets PKG_UIDMAP=""
    # on the fedora arm precisely because the setuid helpers live in shadow-utils there -- which
    # also owns usermod and cannot be absent -- so a fedora column that had copied the Debian
    # one would be asking dnf for a package that does not exist on the distro.
    assert_eq "preflight:the-installer-still-says-fedora-needs-no-uidmap" \
              "" "$(dp_cell fedora PKG_UIDMAP)"
    assert_eq "preflight:fedora-podman-is-the-installer-s-podman" \
              "$(dp_cell fedora PKG_PODMAN)" "$(pt_col podman 6)"
    assert_not_match "preflight:fedora-podman-does-not-name-uidmap" 'uidmap' "$(pt_col podman 6)"
else
    fail "preflight:the-installer-s-table-was-carvable" \
         "could not carve distro_packages out of course-install.sh"
fi
rm -rf "$reg_tmp"

# ─── Containerfile ─────────────────────────────────────────────────────────────
# A `#` line inside a line-continued RUN is stripped by the parser today, but if that ever
# changed the comment would swallow the command after it and silently produce a broken
# image. The Containerfile documents this rule; this enforces it.
bad="$(run_checker awk '/\\$/{cont=1; next} cont && /^[[:space:]]*#/{print FILENAME":"NR": "$0} {cont=0}' "$PRIVATE/Containerfile")"
assert_eq  "containerfile:no-comments-in-continuations" "" "$bad"

# ─── what the progress meter's labels depend on ────────────────────────────────
# The launcher parses this file line by line to learn what each step is called (`####>`
# markers) and to check, against the instruction podman echoes, that it is looking at the step
# it thinks it is. Everything below is a construct that would silently shift that numbering.
# None of it is used here, and forbidding it is cheaper than teaching the parser Dockerfile
# syntax this file has no reason to contain.

# HEREDOCS ARE THE DANGEROUS ONE. podman supports `RUN <<EOF`, and a line-based parse counts
# every line of the body as another instruction -- so one heredoc would misname every step
# after it, and the mismatch check would switch the labels off for the rest of the build.
bad="$(lint_grep -E -e '^[[:space:]]*(RUN|COPY|ADD)[[:space:]].*<<-?[A-Za-z_"'"'"']' -- "$PRIVATE/Containerfile")"
assert_eq  "containerfile:no-heredocs" "" "$bad"

# `# escape=` changes the line-continuation character out from under the parser, which decides
# where one instruction ends and the next begins.
bad="$(lint_grep -E -e '^[[:space:]]*#[[:space:]]*escape[[:space:]]*=' -- "$PRIVATE/Containerfile")"
assert_eq  "containerfile:no-escape-directive" "" "$bad"

# A backslash followed by trailing whitespace continues nothing -- docker does not treat it as
# a continuation -- but it reads exactly like one, so the parser and the human would disagree
# about how many instructions the file has.
bad="$(lint_grep -E -e '\\[[:space:]]+$' -- "$PRIVATE/Containerfile")"
assert_eq  "containerfile:no-space-after-a-continuation" "" "$bad"

# A blank line inside a continuation is the one case where podman's own behaviour is not worth
# depending on, so it is forbidden rather than handled.
bad="$(run_checker awk '/\\$/{cont=1; next} cont && /^[[:space:]]*$/{print FILENAME":"NR": blank line inside a continuation"} {cont=0}' \
       "$PRIVATE/Containerfile")"
assert_eq  "containerfile:no-blank-lines-in-continuations" "" "$bad"

# A marker must sit above a top-level instruction. Inside a continuation it is only a comment,
# so podman ignores it and the step it was meant to name goes unnamed.
bad="$(run_checker awk '/\\$/{cont=1; next} cont && /^[[:space:]]*####>/{print FILENAME":"NR": "$0} {cont=0}' \
       "$PRIVATE/Containerfile")"
assert_eq  "containerfile:no-markers-in-continuations" "" "$bad"

# THE FIRST MARKER MUST PRECEDE FROM, or step 1 -- the base-image download, the longest part of
# a cold install -- is the one step with no name beside its bar.
first_marker="$(grep -nE '^[[:space:]]*####>' "$PRIVATE/Containerfile" | head -1 | cut -d: -f1)"
first_instr="$(grep -nE '^[[:space:]]*FROM[[:space:]]' "$PRIVATE/Containerfile" | head -1 | cut -d: -f1)"
if [ -n "$first_marker" ] && [ -n "$first_instr" ] && [ "$first_marker" -lt "$first_instr" ]; then
    pass "containerfile:a-marker-precedes-FROM"
else
    fail "containerfile:a-marker-precedes-FROM" \
         "first ####> is at line ${first_marker:-none}, FROM is at line ${first_instr:-none}"
fi

# EVERY STEP IS NAMED, checked through the launcher's own parser rather than by counting
# markers here -- a second implementation of the counting rule is exactly how the two would
# come to disagree. Markers are sticky, so this fails only when a section is added ahead of
# the first marker, which cannot happen, or when the closing marker is removed. The parse is
# taken once, and the three label checks below all read that one copy.
dev_steps="$("$REPO/cs193v" --dev-steps)"
unnamed="$(printf '%s\n' "$dev_steps" | awk -F'\t' '$2 == "" { print $1": "$3 }')"
assert_eq  "containerfile:every-step-has-a-label" "" "$unnamed"

# AND NO RUN BORROWS THE PREVIOUS RUN'S LABEL. Because markers are sticky, a RUN added without
# one is not unnamed -- it silently wears the step above's, and the student reads "Installing the
# Vercel CLI..." while apt runs. The check above cannot see that. This catches a RUN added
# straight after another RUN; it cannot also compare a RUN with the COPY before it, because
# layer 9's COPY and RUN share "Adding the course files..." on purpose.
borrowed="$(printf '%s\n' "$dev_steps" \
    | awk -F'\t' '$3 ~ /^RUN / { if ($2 == prev) print $1": "$2; prev = $2 }')"
assert_eq  "containerfile:no-run-borrows-the-previous-label" "" "$borrowed"

# The tail of the file -- ENV, USER, WORKDIR, ENTRYPOINT and the LABEL podman synthesizes from
# the launcher's --label flag -- has no marker of its own and inherits the last one. That is
# only correct if the last marker is a closing one rather than the name of a specific job, so
# a student is not told the build is "Caching the tldr pages..." while it sets WORKDIR.
last_label="$(printf '%s\n' "$dev_steps" | tail -1 | cut -f2)"
assert_eq  "containerfile:closing-marker-covers-the-tail" "Finishing up..." "$last_label"

# Whole-line comments blanked, line NUMBERS preserved, so an ordering check cannot match the
# Containerfile's own prose about the thing it is checking. Layer 2's comment contains the
# words "every `npm install -g` in this file depends on them", which is exactly that trap —
# the same one the ban-list greps at the top of this file have to dodge.
cf_code="$(run_checker sed 's/^[[:space:]]*#.*//' "$PRIVATE/Containerfile")"
cf_grep() { printf '%s\n' "$cf_code" | grep -nE "$1" | head -1 | cut -d: -f1; }

# Layer order is load-bearing: podman cannot resume a partial layer download but does keep
# completed ones, so the most volatile software must come last. If claude-code moved
# earlier, every version bump would re-download node, gh and vercel too.
#
# Quote-agnostic: the install lines are wrapped in `su student -s /bin/sh -c "..."` now, so
# the package name is single-quoted inside a double-quoted string. Claude Code does not come from
# npm (#611), so its line is the one that fetches Anthropic's installer.
ln_node="$(cf_grep 'deb\.nodesource\.com')"
ln_gh="$(cf_grep 'cli\.github\.com/packages')"
ln_vercel="$(cf_grep "npm install -g [\"']vercel")"
ln_cloudflare="$(cf_grep "npm install -g [\"']cf@")"
ln_codex="$(cf_grep "npm install -g [\"']@openai/codex")"
ln_claude="$(cf_grep 'https://claude\.ai/install\.sh')"
# CODEX SITS BEFORE CLAUDE CODE, which is a cache-cost decision rather than a preference: the
# Containerfile's layer 7 note has the numbers.
#
# CLOUDFLARE'S cf SITS BETWEEN VERCEL AND CODEX (#609): its bump must not re-run Vercel's install.
if [ -n "$ln_claude" ] && [ -n "$ln_codex" ] && [ -n "$ln_cloudflare" ] && [ -n "$ln_vercel" ] \
   && [ -n "$ln_gh" ] && [ -n "$ln_node" ] \
   && [ "$ln_claude" -gt "$ln_codex" ] && [ "$ln_codex" -gt "$ln_cloudflare" ] \
   && [ "$ln_cloudflare" -gt "$ln_vercel" ] \
   && [ "$ln_vercel" -gt "$ln_gh" ] && [ "$ln_gh" -gt "$ln_node" ]; then
    pass "containerfile:claude-code-is-last-software-layer"
else
    fail "containerfile:claude-code-is-last-software-layer" \
         "want node < gh < vercel < cf < codex < claude-code; got node=$ln_node gh=$ln_gh vercel=$ln_vercel cf=$ln_cloudflare codex=$ln_codex claude=$ln_claude"
fi

# NOTHING FROM THE FIRST FLOAT DOWN RUNS APT. cf, Codex and Claude Code float (#611), and a new
# release of any of them re-runs every step below its ADD, so an apt step down there would refetch
# Ubuntu's package lists (26.5 MB) on nearly every build. Ubuntu packages added after release go in
# layer 6b, above them (#349, #358). Anchored on the first ADD of a URL because that is where the
# cache breaks. Matched as `apt` or `apt-get` standing as a word, so layer 9's `capture_output` does
# not trip it, plus `install-deps`, which is how Playwright runs apt.
ln_float="$(cf_grep '^ADD .*https://')"
if [ -z "$ln_float" ]; then
    fail "containerfile:no-apt-from-the-first-float-down" "could not locate an ADD of a URL"
else
    assert_eq "containerfile:no-apt-from-the-first-float-down" "" \
        "$(died_in "$cf_code"; printf '%s\n' "$cf_code" | awk -v from="$ln_float" \
            'NR >= from && /(^|[^a-z_])apt(-get)?[[:space:]]|install-deps/ { print NR ": " $0 }')"
fi

# EACH VERSION ARG MUST SIT NEXT TO THE LAYER THAT USES IT, never in a tidy block at the
# top of the file. This is a performance contract, and it is invisible: buildah folds every
# in-scope build arg into each step's cache key, so an ARG declared above the RUN steps
# invalidates the cache for all of them. Measured — bumping CLAUDE_CODE_VERSION with the
# ARGs at the top cost 250 s and 726 MB (18 of 23 steps re-ran); with each declared at its
# point of use, 89 s and 95 MB. Nothing breaks if someone tidies them back into a block, so
# nothing would catch it. This does. See ERRORS.md B5.
cf_lines="$(sed 's/#.*//' "$PRIVATE/Containerfile")"
for pair in NODE_MAJOR:nodesource PLAYWRIGHT_VERSION:playwright@ VERCEL_VERSION:vercel@; do
    var="${pair%%:*}"; use="${pair#*:}"
    ln_arg="$(printf '%s\n' "$cf_lines" | grep -n "^ARG $var=" | head -1 | cut -d: -f1)"
    ln_use="$(printf '%s\n' "$cf_lines" | grep -nF "$use" | head -1 | cut -d: -f1)"
    if [ -z "$ln_arg" ] || [ -z "$ln_use" ]; then
        fail "containerfile:$var-declared-near-its-use" "could not locate ARG ($ln_arg) or use ($ln_use)"
    elif [ "$ln_arg" -lt "$ln_use" ] && [ $(( ln_use - ln_arg )) -le 12 ]; then
        pass "containerfile:$var-declared-near-its-use"
    else
        fail "containerfile:$var-declared-near-its-use" \
             "ARG $var is at line $ln_arg but is first used at line $ln_use ($(( ln_use - ln_arg )) lines later).
An ARG invalidates podman's build cache for every step below it, so declaring this one far
from its layer makes a one-line version bump cost every student a full rebuild. Move it to
sit directly above the RUN that uses it."
    fi
done

# `latest` NEEDS AN ADD, OR IT DOES NOT FLOAT (#611); the top of the Containerfile says why. Checked:
# an ADD asks upstream which version of the tool is latest, and the RUN that installs it names the
# file that ADD fetched.
for float in "cf $ln_cloudflare" "codex $ln_codex" "claude-code $ln_claude"; do
    tool="${float% *}"
    assert_eq "containerfile:$tool-floats-through-the-file-an-ADD-fetched" "ok" \
        "$(died_in "$cf_code"; printf '%s\n' "$cf_code" | awk -v tool="$tool" -v install="${float##* }" '
            NR > install + 0              { exit }
            /^ADD .*https:.*\/(latest|dist-tags) / && index($0, tool) { file = $NF; next }
            file != "" && index($0, file) { print "ok"; exit }')"
done
# AND THE ANSWER MUST NOT CARRY A DATE THAT MOVES BY ITSELF. podman's key for an ADD includes the
# Last-Modified it was sent. For an unscoped package, npm serves /NAME/latest from a CDN that stamps
# it with the time it last refreshed, every five minutes, so nearly every rebuild would reinstall that
# tool and all those below it. Measured: a new date on the same bytes re-ran the RUN after it.
assert_not_match "containerfile:no-ADD-of-an-unscoped-npm-latest" \
                 '^ADD .*registry\.npmjs\.org/[a-z0-9][^/ ]*/latest' "$cf_code"

# Node is apt-managed, so `apt upgrade` inside the container can pick up security fixes —
# a tarball in /usr/local cannot be patched by anything a student runs. Authenticity comes
# from the signed repository rather than a hand-checked SHASUMS file.
assert_ok  "containerfile:node-from-signed-apt-repo" \
           grep -q 'signed-by=/etc/apt/keyrings/nodesource.asc' "$PRIVATE/Containerfile"
# THE MAJOR IS PINNED AND THE RELEASE IS NOT (#611). The major is asserted at build time because
# Ubuntu carries an older nodejs under the same name, and apt installs that one without complaint if
# NodeSource's index did not arrive.
assert_not_contains "containerfile:node-release-is-not-pinned" "nodejs=" "$cf_code"
assert_ok  "containerfile:node-major-asserted-at-build-time" \
           grep -qF 'case "$(node --version)" in v"${NODE_MAJOR}".*) ;;' "$PRIVATE/Containerfile"
# The three that float compare their whole version line (#569), so 2.1.30 cannot pass on 2.1.303.
assert_contains "containerfile:claude-code-version-asserted-at-build-time" '= "$v (Claude Code)"' \
                "$(printf '%s\n' "$cf_code" | grep -F '.local/bin/claude --version')"
assert_contains "containerfile:cf-version-asserted-at-build-time" ')" = "$v"' \
                "$(printf '%s\n' "$cf_code" | grep -F '.local/bin/cf --version')"
assert_contains "containerfile:codex-version-asserted-at-build-time" 'grep -qxF "codex-cli $v"' \
                "$(printf '%s\n' "$cf_code" | grep -F '.local/bin/codex --version')"
# Holding the package would re-create exactly the problem that moving off the tarball fixed.
assert_not_contains "containerfile:node-not-apt-mark-held" "apt-mark hold nodejs" \
                    "$(run_checker cat "$PRIVATE/Containerfile")"
# No tarball left behind.
assert_not_contains "containerfile:no-node-tarball-download" "nodejs.org/dist" \
                    "$(run_checker cat "$PRIVATE/Containerfile")"

# ─── the globals go in the STUDENT's npm prefix  (issue #13) ───────────────────
# Every `npm install -g` in the build must run as `student`. Installed as root they land in
# nodesource's /usr prefix while the student's is ~/.local — npm reads one prefix, so the
# tools become invisible to `npm ls -g` and updates write a second copy elsewhere on PATH.
#
# Asserted here, in milliseconds, rather than only in the image tier: reverting this costs a
# ~2 GB rebuild to discover otherwise.
#
# Claude Code is the exception to npm and not to the rule (#611): Anthropic's installer, run as root,
# would install into /root.
for row in "playwright|npm install -g [\"']playwright" "vercel|npm install -g [\"']vercel" \
           "cf|npm install -g [\"']cf@" \
           "@openai/codex|npm install -g [\"']@openai/codex" 'claude-code|bash /tmp/'; do
    pkg="${row%%|*}"
    line="$(printf '%s\n' "$cf_code" | grep -nE -- "${row#*|}" | head -1)"
    case "$line" in
        *"su student"*) pass "containerfile:$pkg-installed-as-student" ;;
        '') fail "containerfile:$pkg-installed-as-student" "no line matches: ${row#*|}" ;;
        *)  fail "containerfile:$pkg-installed-as-student" \
                 "installed as root — it must run under 'su student':
$line" ;;
    esac
done
# AND NOT FROM NPM AS WELL. The updater rewrites whichever copy it was started from, and under
# npm 12 the npm copy's update leaves a `claude` that cannot start (#611).
assert_not_contains "containerfile:claude-code-is-not-an-npm-package" "@anthropic-ai/claude-code" "$cf_code"
# The prefix has to be configured BEFORE the first install, or that install silently uses
# root's and the ordering above buys nothing. Comment-stripped, or layer 2's own prose about
# `npm install -g` matches ahead of any actual install line.
ln_prefix="$(cf_grep 'npm config set prefix /home/student/\.local')"
ln_firstglobal="$(cf_grep 'npm install -g')"
if [ -n "$ln_prefix" ] && [ -n "$ln_firstglobal" ] && [ "$ln_prefix" -lt "$ln_firstglobal" ]; then
    pass "containerfile:npm-prefix-set-before-first-global-install"
else
    fail "containerfile:npm-prefix-set-before-first-global-install" \
         "want prefix < first install; got prefix=${ln_prefix:-none} first-install=${ln_firstglobal:-none}"
fi
# ~/.local/lib/node_modules must be pre-created, or `npm ls -g` on an untouched prefix exits
# 254 with ENOENT instead of printing an empty tree.
assert_ok "containerfile:student-node-modules-precreated" \
          grep -qE 'install -d -o student -g student .*/home/student/\.local/lib/node_modules' \
          "$PRIVATE/Containerfile"

args_live_early="$(sed 's/#.*//' "$REPO/.config/container.args")"
# ─── identity: hostname, banner, title, goodbye  (issues #3 and #4) ────────────
# The hostname is the cheapest possible "you are somewhere else" signal: it lands in the
# default prompt on every line, survives nano, and costs nothing. Without it the prompt
# reads student@<random hex>, which tells a student nothing.
assert_contains "args:hostname-is-cs193v-development" "--hostname cs193v-development" \
                "$args_live_early"

# NEITHER HOOK IS INSTALLED ANY MORE (#220). Both existed for one path -- a login shell opened
# outside tmux, `podman exec -it cs193v bash -l` -- and that path is no longer one a student is
# ever sent down: the fault box used to name it and does not, and no message in the catalogue
# does either. What is left of it is staff running a raw shell to look at a container, and staff
# do not need to be greeted or seen off. Asserted as absences so the install lines cannot come
# back without the prose that justified them.
#
# EXIT 1 AND NOTHING ELSE (#519). These were `sh -c "! grep ..."`, and `!` turns grep's 2 -- a
# Containerfile it could not open -- into the same 0 as an absence, so all three passed having
# read nothing. Only grep's own "no match" is an absence.
assert_exit "containerfile:installs-no-welcome-hook" 1 \
            grep -q '20-cs193v-welcome.sh /etc/profile.d/' "$PRIVATE/Containerfile"
assert_exit "containerfile:installs-no-bash-logout" 1 \
            grep -qE 'bash_logout .*/home/student/.bash_logout' "$PRIVATE/Containerfile"
assert_exit "containerfile:installs-no-goodbye" 1 \
            grep -qE 'cs193v-goodbye +/usr/local/bin' "$PRIVATE/Containerfile"

# ~/.bashrc sets the window title THROUGH PS1 and re-emits it every prompt, so a title set
# once at login is immediately overwritten. The image rewrites that one escape.
assert_ok  "containerfile:rewrites-the-bashrc-window-title" \
           grep -q 'CS193V Development Environment' "$PRIVATE/Containerfile"

# The banner runs INSIDE the container, which cannot reach messages.txt — only projects/ is
# mounted. So this text has to live in the image, and must not be "tidied" into messages.txt
# later, which would silently blank the banner.
#
# The TEXT lives in files/cs193v-welcome, and the only thing that runs it is cs193v-shell,
# which passes it as the first window's command. It was once ALSO run from
# files/profile.d/20-cs193v-welcome.sh, whose whole job was the one path that is not tmux --
# `podman exec -it cs193v bash -l`. That hook is gone with the path (#220), so the per-tab
# problem it was split off to solve cannot arise: tmux runs a login shell in every tab, but
# nothing in profile.d greets any more.
# ─── the shared strings ────────────────────────────────────────────────────────
# The text the container prints is defined once, in files/cs193v-strings.sh, and read by
# the scripts that print it AND by this suite (lib/assert.sh sources it). So these check the
# DEFINITIONS are present and non-empty; the checks further down then use the values rather
# than repeating them, and rewording a string no longer reddens tests in three tiers.
assert_ok  "strings:file-exists" test -f "$PRIVATE/files/cs193v-strings.sh"
assert_ok  "strings:syntax"      sh -n "$PRIVATE/files/cs193v-strings.sh"
assert_ne  "strings:title-is-defined"   "" "${CS193V_TITLE:-}"
assert_ne  "strings:welcome-is-defined" "" "${CS193V_WELCOME:-}"
# AND THE GOODBYE IS NOT AMONG THEM (#220). The host says the farewell now, from
# messages.txt, where it can be reworded without a rebuild -- so a container-side copy would be
# a second definition of one message, which is the drift this file exists to catch. Asserted
# against the FILE rather than against the sourced value: lib/assert.sh no longer exports it, so
# `${CS193V_GOODBYE:-}` would be empty here whether the definition survived or not.
assert_not_contains "strings:goodbye-is-gone" 'CS193V_GOODBYE' \
                    "$(run_checker cat "$PRIVATE/files/cs193v-strings.sh")"
assert_ok  "containerfile:installs-the-strings" \
           grep -q 'cs193v-strings.sh  */etc/cs193v/strings.sh' "$PRIVATE/Containerfile"

# ─── the two strings BOTH sides print (#257) ──────────────────────────────────
# CS193V_OPEN_MACOS and CS193V_OPEN_WINDOWS are the one exception to "host prose in messages.txt,
# container prose in the image", because doctor and cs193v-platform-messages --hostpath answer
# the same question for the same student. Neither home can hold it: the container cannot read
# messages.txt, and an image-only copy the launcher could not read would drift the moment either
# was reworded -- which is exactly what the first draft of #257 did, wording the same instruction
# two ways. So both consumers must SOURCE this file, and neither may carry its own copy.
assert_ne  "strings:open-macos-is-defined"   "" "${CS193V_OPEN_MACOS:-}"
assert_ne  "strings:open-windows-is-defined" "" "${CS193V_OPEN_WINDOWS:-}"
assert_contains "launcher:reads-the-shared-strings" 'files/cs193v-strings.sh' "$(cat cs193v)"
assert_contains "platform-messages:reads-the-shared-strings" '/etc/cs193v/strings.sh' \
                "$(cat "$PRIVATE/files/cs193v-platform-messages")"
# AND NEITHER SPELLS THE SENTENCE OUT. A literal in either consumer is the drift this whole
# arrangement exists to prevent, and it would pass every other check in this file.
open_copies="$(lint_grep -F -e "$CS193V_OPEN_MACOS" -- "$REPO/cs193v" "$PRIVATE/messages.txt" \
                  "$PRIVATE/files/cs193v-platform-messages")"
assert_eq "strings:no-consumer-carries-its-own-copy" "" "$open_copies"

assert_ok  "welcome:script-exists" test -f "$PRIVATE/files/cs193v-welcome"
# The script must SOURCE the shared definitions rather than carry its own copy, or the two
# drift and the tests go on passing against text nobody sees.
assert_contains "welcome:reads-the-shared-strings" '/etc/cs193v/strings.sh' \
                "$(cat "$PRIVATE/files/cs193v-welcome")"
assert_contains "welcome:has-the-welcome-line" 'CS193V_WELCOME' \
                "$(cat "$PRIVATE/files/cs193v-welcome")"
assert_not_contains "welcome:text-is-NOT-in-messages.txt" "$CS193V_WELCOME" \
                    "$(run_checker cat "$PRIVATE/messages.txt")"

# THE SAME RULE, for setup-git's prose. It runs in the container too, so its catalogue is a
# separate file installed into the image — and the tidy-looking mistake is to fold those keys into
# messages.txt, where the container cannot read them and every screen would render
# "(missing message: ...)". Checked in both directions: no key of one file is defined in the other.
# ALL THREE CATALOGUES, PAIRWISE, since #221 gave the installer one of its own. It used to be
# this file against setup-git's; course-install-messages.txt is a third file read by the same
# msg() with a different MESSAGES, so it can collide with either. Derived from a list rather
# than written out twice, so a fourth catalogue is one line here.
#
# A CATALOGUE THAT CANNOT BE READ IS NAMED, NOT SKIPPED (#522). It contributes no keys, so it
# overlaps nothing and holds no short needle, and both rules below passed beside it -- the
# has-keys check here went red, but each verdict has to mean what its own name says.
cat_keys() { catalogue_keys "$1" | LC_ALL=C sort -u; }
CATS=("$PRIVATE/messages.txt" "$PRIVATE/course-install-messages.txt" "$PRIVATE/files/setup-git-messages.txt")
cats_unread=''
for c in ${CATS[@]+"${CATS[@]}"}; do
    c_keys="$(cat_keys "$c")"
    assert_ne "setup-git:catalogue-has-keys-$(basename "$c")" "" "$c_keys"
    case "$c_keys" in *"$CHECKER_DIED"*) cats_unread="$cats_unread $(basename "$c")" ;; esac
done
both=''
for a in ${CATS[@]+"${CATS[@]}"}; do
    for b in ${CATS[@]+"${CATS[@]}"}; do
        [ "$a" = "$b" ] && continue
        # ONE DIRECTION ONLY per pair, or every collision is reported twice.
        [ "$a" \< "$b" ] || continue
        dup="$(cat_keys "$a" | grep -xF -f <(cat_keys "$b") | do_tr '\n' ' ')"
        [ -n "$dup" ] && both="$both$(basename "$a")/$(basename "$b"): $dup"
    done
done
if [ -n "$cats_unread" ]; then
    fail "setup-git:catalogues-do-not-overlap" "could not read:$cats_unread"
elif [ -z "$both" ]; then
    pass "setup-git:catalogues-do-not-overlap"
else
    fail "setup-git:catalogues-do-not-overlap" "defined in BOTH catalogues: $both
A key name means two different things then, which is not wrong at runtime -- each script reads
its own file -- but it is wrong for anyone reading either one, and it is wrong for the tests:
assert_says_key defaulted to the launcher's catalogue and asserted the wrong prose until
msg_text learned to take a file. Rename one of them."
fi
# And setup-git must not reach for the launcher's file, which would work on the host and be empty
# in the image -- the exact shape of bug the welcome banner's rule exists to prevent.
assert_not_contains "setup-git:does-not-read-messages.txt" "private/messages.txt" \
                    "$(run_checker cat "$PRIVATE/files/setup-git")"
# [3J clears the SCROLLBACK too, which is what "prior commands are no longer visible" means.
assert_contains "welcome:clears-scrollback-not-just-screen" '[3J' \
                "$(cat "$PRIVATE/files/cs193v-welcome")"
assert_ok  "welcome:syntax" sh -n "$PRIVATE/files/cs193v-welcome"

# ─── every assertion a suite calls is one lib/assert.sh defines ────────────────
# A MISSPELLED ASSERTION IS A MISSING TEST, AND IT IS SILENT. `assert_says_not_sub` was called
# once in 26-installer-sandbox.sh before it existed: bash printed "command not found" on stderr,
# the line did nothing, and sb-fed:does-not-ask-for-uidmap was simply ABSENT from a run that
# reported 3458 passes and had no failure to say so. That is #79's vacuous pass with the pass
# taken away as well -- there is no red, and nothing counts what should have been there.
#
# THE STDERR IS NOT THE GUARD. run-tests.sh interleaves suite stderr into the transcript, so the
# line IS on the screen; it is one line among four thousand, above a green summary, and it was
# missed. A check is what makes it a failure.
#
# DERIVED IN BOTH DIRECTIONS FROM THE TREE, so a new helper needs no edit here: what must be
# empty is the difference between the names called and the names defined.
#
# DEFINED ANYWHERE IN THE TREE, not just in lib/assert.sh. Six suites wrap their own -- 60's
# assert_probe and assert_pids_floor, 26's assert_survey_platform, 80's assert_carried,
# sandbox.sh's assert_system_diff and assert_host_state -- and each belongs where it is, beside
# the fixture it reads. What this rule is about is the name being real, not where it lives.
#
# AND CALLED IN A COMMAND POSITION, which is the half that makes the used side honest: `grep -o
# assert_[a-z_]*` over whole lines also finds the word in prose -- lib/assert.sh's own comments
# say "Six `podman run --rm` sites in 50-image.sh are assert_fails", and assert_fails is not a
# function. The anchor set is 20-messages.sh's, which reads msg keys out of scripts the same way.
assert_ne "helpers:the-assertion-list-was-readable" "" \
          "$(grep -chE '^assert_[a-z0-9_]+\(\)' "$PRIVATE/tests/lib/assert.sh")"
assert_eq "helpers:every-assertion-used-is-defined" "" \
          "$(LC_ALL=C comm -13 \
               <(grep -ohE '^assert_[a-z0-9_]+\(\)' "$PRIVATE"/tests/*.sh "$PRIVATE"/tests/lib/*.sh \
                   | sed 's/()$//' | LC_ALL=C sort -u) \
               <(grep -ohE '(^|[;&|(]|\$\()[[:space:]]*assert_[a-z0-9_]+' \
                     "$PRIVATE"/tests/*.sh "$PRIVATE"/tests/lib/*.sh \
                   | grep -oE 'assert_[a-z0-9_]+' | LC_ALL=C sort -u) \
             | do_tr '\n' ' ' | sed 's/ *$//')"

# ─── a negative assertion by key needs a needle worth searching for ───────────
# msg_text TRUNCATES AT THE FIRST {{PLACEHOLDER}}, which is right for the needle it builds and
# wrong for a message that LEADS with one: err.podman-old-linux is "Podman {{V}} is installed",
# so its needle is the single word "Podman". As a positive assertion that is merely weak. As a
# NEGATIVE it is a false failure waiting for an unrelated message to use the word -- measured:
# sb-deb:not-refused-any-more went red because err.podman-mute says "Podman is installed but is
# not answering" further down the same transcript, on a run that was behaving perfectly.
#
# TEN CHARACTERS is the floor, and it comes from the shortest needle in the tree that is
# genuinely distinctive rather than from a theory: note.low-disk resolves to "Only about", which
# no other message says. THE FIX WHEN THIS FIRES IS assert_says_not_key_tail, whose needle is the
# prose AFTER the last placeholder -- not a quotation pasted into the suite, which is the thing
# every other rule in this section exists to keep out.
#
# 20-messages.sh's sgflow:* block makes this argument for setup-git's pty gates, where a short
# needle deadlocks a step instead of reddening a line. This is the same hazard on the other side.
#
# AND THE NEEDLES ARE READ, NOT ASSUMED (#522): a grep that could not open tests/*.sh found no
# negative assertion, and so no short needle.
nk_found="$(run_checker grep -ohE 'assert_says_not_key +"[^"]*" +[a-z0-9._-]+' "$PRIVATE"/tests/*.sh)"
assert_ne "helpers:the-negative-key-assertions-were-found" "" "$nk_found"
nk_weak=''
for nk_k in $(printf '%s\n' "$nk_found" | grep -vF -- "$CHECKER_DIED" | awk '{print $NF}' | LC_ALL=C sort -u); do
    for nk_c in ${CATS[@]+"${CATS[@]}"}; do
        grep -q "^\[\[$nk_k\]\]\$" "$nk_c" || continue
        nk_n="$(printf '%s' "$(msg_text "$nk_k" "$nk_c")" | wc -c | do_tr -d ' ')"
        [ "$nk_n" -ge 10 ] || nk_weak="$nk_weak $(basename "$nk_c"):$nk_k($nk_n)"
    done
done
assert_eq "helpers:no-negative-key-assertion-rests-on-a-short-needle" "" \
          "$(printf '%s' "$nk_weak${cats_unread:+ could not read:$cats_unread}" | sed 's/^ *//')"

# ─── a release gate that does not run still names what it did not run  (#331) ──
# 00-release-gates.sh §1 STATED THE RULE AND BROKE IT. Its fetched arm emitted seven names and its
# two failure arms skipped three: #297 and #232 each added two inside that arm and neither extended
# the skip lists, so an offline --release, or one run before the tag was pushed, dropped four names
# from the results file with nothing to say so. #313 has three more queued for the same arm.
#
# STATIC AND IN THE DEFAULT RUN, rather than a comparison of two --release runs' name sets. The
# hole opens in the commit that adds a name, and this goes red on that commit for everybody. A
# run-level comparison needs the release tier twice, once reaching the URL and once not, which
# nothing does by default -- it would report the hole only to someone who already suspected it.
#
# THE ARMS ARE THE TOP-LEVEL if/elif/else OF THE CHAIN WITH AN ARM THAT CURLS "$URLVAR", and a name
# is the first argument of a pass/fail/skip/assert_* call that opens its line -- or opens the next
# one, after a bare `assert_eq \`. A line calling a function defined at column 0 -- stage2_skip_body
# -- names what that function's body names. BOTH DIRECTIONS: a failure arm missing a name is #331,
# and one naming something the fetched arm never emits is §9's "a name nobody can diff two runs on".
#
# AN ARM'S CONDITION RUNS TO ITS `then`, NOT TO THE END OF ITS FIRST LINE (#409). §10 fetched inside
# `( set -o pipefail` with the curl on the line after until #440, and §1b''s fetch still runs over
# three lines, so a head read as one line never curls and the rule found nothing to compare.
# Messages still quote the first line, which is what a reader can find.
#
# A THIRD ARGUMENT REPORTS THE CHAINS INSTEAD OF THEIR GAPS (#440). `list` names each by its fetching
# arm's first name -- a chain the rule cannot see reports no gaps either, so that is how a check
# knows §9 is read at all -- and `chains` gives each one's first and last line, so that the fake-curl
# drive below runs exactly the chains this rule reads. URLVAR `*` is any curl at all.
#
# AND A REGISTRY ASKED BY PODMAN IS A FETCH TOO (#457). §2 asks `podman manifest inspect` about
# "$from_digest", and its failure arm dropped two names for a third. So a named URLVAR matches an arm
# that curls it or inspects it. `*` stays curl only: it feeds the fake-curl drive, which would
# otherwise run the real podman in the static tier.
arm_name_gaps() {                     # arm_name_gaps FILE URLVAR [list|chains] -> one line per gap, or nothing
    do_awk -v url="\"\$$2\"" -v anyurl="$([ "$2" = '*' ] && printf 1)" -v list="${3:-}" '
        function then_ends(s) {
            return s ~ /(^|[ \t;])then([ \t]+#.*)?[ \t]*$/
        }
        function called(s) {
            if (wrapped) {
                wrapped = 0
                if (!match(s, /^[ \t]*"[^"]+"/)) return ""
            } else if (s ~ /^[ \t]*(pass|fail|skip|assert_[a-z0-9_]+)[ \t]*\\$/) {
                wrapped = 1; return ""
            } else if (!match(s, /^[ \t]*(pass|fail|skip|assert_[a-z0-9_]+)[ \t]+"[^"]+"/)) return ""
            s = substr(s, RSTART, RLENGTH); sub(/^[^"]*"/, "", s); sub(/"$/, "", s)
            return s
        }
        /^[ \t]*#/ { next }
        fn != "" {
            if ($0 ~ /^}/) fn = ""
            else if ((n = called($0)) != "") body[fn] = body[fn] " " n
            next
        }
        /^[A-Za-z_][A-Za-z0-9_]*\(\)/ {
            o = $0; sub(/[ \t]+#.*$/, "", o)
            if (o !~ /}[ \t]*$/) { fn = $0; sub(/\(.*/, "", fn) }
            next
        }
        inhead { head[c, a] = head[c, a] " " $0; inhead = !then_ends($0); next }
        /^if[ \t]/ && /;[ \t]*fi[ \t]*$/ { next }
        /^if[ \t]/ {
            c++; a = 0; head[c, 0] = label[c, 0] = $0; arms[c] = 1; inchain = 1; first_nr[c] = NR
            inhead = !then_ends($0); next
        }
        inchain && /^elif[ \t]/ {
            a = arms[c]++; head[c, a] = label[c, a] = $0; inhead = !then_ends($0); next
        }
        inchain && /^else([ \t]|$)/ {
            a = arms[c]++; head[c, a] = label[c, a] = "else"; has_else[c] = 1; next
        }
        inchain && /^fi([ \t;]|$)/   { inchain = 0; last_nr[c] = NR; next }
        inchain {
            if ((n = called($0)) != "") names[c, a] = names[c, a] " " n
            w = $0; sub(/^[ \t]+/, "", w); sub(/[ \t].*/, "", w)
            if (w in body) names[c, a] = names[c, a] " " body[w]
        }
        function compare(fc, fa,    n, wl, k, want, j, got, m, g, x) {
            n = split(names[fc, fa], wl, " ")
            if (n == 0) { print "THE-FETCHING-ARM-NAMES-NOTHING"; return }
            for (k = 1; k <= n; k++) want[wl[k]] = 1
            if (!has_else[fc]) print "NO-ELSE-ARM: a failed fetch would name nothing at all"
            for (j = 0; j < arms[fc]; j++) {
                if (j == fa) continue
                split("", got); m = split(names[fc, j], g, " ")
                for (k = 1; k <= m; k++) got[g[k]] = 1
                for (x in want) if (!(x in got)) print "never named by `" label[fc, j] "`: " x
                for (x in got) if (!(x in want)) print "named only by `" label[fc, j] "`: " x
            }
        }
        # EVERY CHAIN THAT CURLS IT, not the last: §9 and §10 both fetch "$rel_tarball", and keeping
        # one would leave the other unchecked behind a green line.
        END {
            for (i = 1; i <= c; i++) {
                fa = -1
                for (j = 0; j < arms[i]; j++)
                    if (anyurl ? head[i, j] ~ /curl/ \
                               : head[i, j] ~ /curl|podman manifest inspect/ && index(head[i, j], url)) fa = j
                if (fa < 0) continue
                found = 1
                if (list == "chains") printf "%06d %06d\n", first_nr[i], last_nr[i]
                else if (list) { split(names[i, fa], first, " "); print first[1] }
                else compare(i, fa)
            }
            if (!found) print "NO-ARM-FETCHES-" url
        }
    ' "$1" | LC_ALL=C sort
}
assert_eq "release-gates:every-stage2-failure-arm-names-what-the-fetch-arm-does" "" \
          "$(arm_name_gaps "$PRIVATE/tests/00-release-gates.sh" stage2_url)"
# §1c AND §10 HAD THE SAME HOLE (#409): each named one assertion only where its URL was fetched.
assert_eq "release-gates:every-winboot-failure-arm-names-what-the-fetch-arm-does" "" \
          "$(arm_name_gaps "$PRIVATE/tests/00-release-gates.sh" cmd_url)"
assert_eq "release-gates:every-tarball-failure-arm-names-what-the-fetch-arm-does" "" \
          "$(arm_name_gaps "$PRIVATE/tests/00-release-gates.sh" rel_tarball)"
# AND §9 IS ONE OF THEM (#440). Its fetch sat inside an `else`, where the rule could not see it, so
# the line above read §10 alone and stayed green when §9's failure arm dropped a name.
assert_eq "release-gates:the-tarball-rule-reads-sections-9-and-10" \
          "$(printf '%s\n' export:tarball-is-fetchable payload:the-published-archive-unpacks)" \
          "$(arm_name_gaps "$PRIVATE/tests/00-release-gates.sh" rel_tarball list)"
# §2 TOO (#457). A failed `podman manifest inspect` named build:base-digest-resolves, which the
# arm that worked never did, and dropped both platform names -- 50 names instead of 51, measured
# with a FROM digest that does not exist.
assert_eq "release-gates:every-base-image-arm-names-what-the-inspect-arm-does" "" \
          "$(arm_name_gaps "$PRIVATE/tests/00-release-gates.sh" from_digest)"

rg_tmp="$(mktemp -d "${TMPDIR:-/tmp}/cs193v-relgate.XXXXXX")"
# AND THE RULE GOES RED ON THE SHAPE THAT BROKE, so an awk that dies or a comparison that stops
# comparing cannot leave the line above green having read nothing. One arm covers a gap through a
# helper, both miss a name wrapped onto its own line, and one names a name the fetched arm never
# does. The commented one-liner above them must not be read as the start of a function body.
cat > "$rg_tmp/broke.sh" <<'RGBROKE'
cget() { echo x; }   # a one-liner, with a comment after it
skip_rest() {                         # skip_rest WHY
    skip "installer:stage2-url-works-when-piped" "$1"
}
if [ -n "$why" ]; then
    skip "installer:stage2-url-is-fetchable" "$why"
    skip_rest "$why"
elif curl -fsSL -o "$t" "$stage2_url"; then
    pass "installer:stage2-url-is-fetchable"
    assert_eq "installer:stage2-url-works-when-piped" "$a" "$b"
    assert_eq \
        "installer:a-wrapped-name" "$a" "$b"
else
    fail "installer:stage2-url-is-fetchable" "that failed"
    skip "installer:nothing-else-emits-this" "x"
fi
RGBROKE
assert_eq "release-gates:the-arm-rule-catches-the-gap-it-exists-for" \
          "$(printf '%s\n' 'named only by `else`: installer:nothing-else-emits-this' \
                           'never named by `else`: installer:a-wrapped-name' \
                           'never named by `else`: installer:stage2-url-works-when-piped' \
                           'never named by `if [ -n "$why" ]; then`: installer:a-wrapped-name')" \
          "$(arm_name_gaps "$rg_tmp/broke.sh" stage2_url)"

# AND ON §10's SHAPE, where the curl is the second line of a `( set -o pipefail` condition. Read a
# line at a time, no arm curls at all and this answers NO-ARM-FETCHES rather than the gap. The pin
# arm's condition runs over two lines as well, and is quoted by its first.
cat > "$rg_tmp/piped.sh" <<'RGPIPED'
unpack_rest() {                       # unpack_rest WHY
    skip "payload:the-published-tree-matches-the-pin" "$1"
}
if [ -n "$why" ]; then
    unpack_rest "$why"
elif ! pin_ok "$pin" \
       || pin_odd "$pin"; then
    fail "payload:the-published-tree-matches-the-pin" "not a digest"
elif ( set -o pipefail
       curl -fsSL "$rel_tarball" \
         | tar xzf - -C "$t" ); then
    pass "payload:the-published-archive-unpacks"
    assert_eq "payload:the-published-tree-matches-the-pin" "$a" "$b"
else
    fail "payload:the-published-archive-unpacks" "that failed"
    unpack_rest "that failed"
fi
RGPIPED
assert_eq "release-gates:the-arm-rule-reads-a-condition-over-several-lines" \
          "$(printf '%s\n' 'never named by `elif ! pin_ok "$pin" \`: payload:the-published-archive-unpacks' \
                           'never named by `if [ -n "$why" ]; then`: payload:the-published-archive-unpacks')" \
          "$(arm_name_gaps "$rg_tmp/piped.sh" rel_tarball)"

# AND ON EVERY CHAIN THAT CURLS THE URL. The gap is in the first of two; reading only the last, as
# the rule once did, would report nothing. The quoted ` #` is not a comment, so the head still ends
# at its `then` rather than swallowing the file.
cat > "$rg_tmp/two.sh" <<'RGTWO'
if [ -n "$why" ]; then
    skip "export:tarball-is-fetchable" "$why"
elif curl -fsSL "$rel_tarball" | grep -v ' #' > "$t"; then
    pass "export:tarball-is-fetchable"
    assert_eq "export:github-ships-nothing-extra" "" "$x"
else
    fail "export:tarball-is-fetchable" "that failed"
    skip "export:github-ships-nothing-extra" "that failed"
fi
if [ -n "$why" ]; then
    skip "payload:the-published-archive-unpacks" "$why"
elif curl -fsSL "$rel_tarball" | tar xzf - -C "$t"; then
    pass "payload:the-published-archive-unpacks"
else
    fail "payload:the-published-archive-unpacks" "that failed"
fi
RGTWO
assert_eq "release-gates:the-arm-rule-reads-every-chain-that-fetches" \
          'never named by `if [ -n "$why" ]; then`: export:github-ships-nothing-extra' \
          "$(arm_name_gaps "$rg_tmp/two.sh" rel_tarball)"

# AND ON §2's SHAPE, where the fetch is `podman manifest inspect` and no arm curls (#457). Read as
# curl only, this answers NO-ARM-FETCHES. The one-line `if` above it is not a chain, and `*` -- what
# the fake-curl drive enumerates -- must not pick the real one up, or the static tier would run the
# real podman.
cat > "$rg_tmp/inspect.sh" <<'RGINSPECT'
if podman manifest inspect "$from_digest" >/dev/null 2>&1; then skip "build:nothing" "x"; fi
if ! command -v podman >/dev/null 2>&1; then
    skip "build:base-digest-resolves" "podman not installed"
    skip "build:base-has-amd64"       "podman not installed"
    skip "build:base-has-arm64"       "podman not installed"
elif podman manifest inspect "$from_digest" >/dev/null 2>&1; then
    pass "build:base-digest-resolves"
    assert_contains "build:base-has-amd64" "linux/amd64" "$plats"
    assert_contains "build:base-has-arm64" "linux/arm64" "$plats"
else
    fail "build:base-digest-resolves" "it did not resolve"
    skip "build:base-has-amd64"       "it did not resolve"
fi
RGINSPECT
assert_eq "release-gates:the-arm-rule-reads-a-podman-inspect" \
          'never named by `else`: build:base-has-arm64' \
          "$(arm_name_gaps "$rg_tmp/inspect.sh" from_digest)"
assert_eq "release-gates:the-fake-curl-drive-never-reads-a-podman-chain" \
          'NO-ARM-FETCHES-"$*"' "$(arm_name_gaps "$rg_tmp/inspect.sh" '*' chains)"

# AND EVERY PROBE GOES THROUGH tag_skip_why (#409). The carve below proves the function right and
# cannot prove anybody calls it: §1c and §9 kept probes of their own that read the output, and went
# on telling an offline run to push a pushed tag after #331 fixed §1's. An ls-remote that mentions
# a variable outside its body is one of those: asking after one tag needs its name, and §10's
# listing of them all and its reachability check do not.
raw_tag_probes() {                    # raw_tag_probes FILE -> one line per probe of its own, or nothing
    run_checker do_awk '
        /^tag_skip_why\(\)/ { inprobe = 1 }
        inprobe { if ($0 ~ /^}/) inprobe = 0; next }
        /^[ \t]*#/ { next }
        /ls-remote.*\$/ { s = $0; sub(/^[ \t]+/, "", s); print FNR ": " s }
    ' "$1"
}
assert_eq "release-gates:every-tag-probe-goes-through-tag_skip_why" "" \
          "$(raw_tag_probes "$PRIVATE/tests/00-release-gates.sh")"
cat > "$rg_tmp/raw.sh" <<'RGRAW'
tag_skip_why() {
    out="$(git ls-remote --tags origin "refs/tags/$1" 2>/dev/null)"
}
# x="$(git ls-remote --tags origin "refs/tags/$x")" in a comment is not a probe
rel_tags="$(git ls-remote --tags origin 'refs/tags/release-*' 2>/dev/null \
            | sed 's|\^{}$||')"
if ! git ls-remote --tags origin >/dev/null 2>&1; then :; fi
    ps1_pushed="$(git ls-remote --tags origin "refs/tags/$ps1_tag" 2>/dev/null)"
rel_pushed="$(git ls-remote --tags origin "$rel_tag")"
RGRAW
assert_eq "release-gates:the-probe-rule-catches-a-probe-of-its-own" \
          "$(printf '%s\n' '8: ps1_pushed="$(git ls-remote --tags origin "refs/tags/$ps1_tag" 2>/dev/null)"' \
                           '9: rel_pushed="$(git ls-remote --tags origin "$rel_tag")"')" \
          "$(raw_tag_probes "$rg_tmp/raw.sh")"

# AND OFFLINE IS NOT "PUSH THE TAG". §1's probe read `git ls-remote`'s OUTPUT, so an unreachable
# origin -- which prints nothing -- was reported as an unpublished tag, for a tag that was pushed.
# §10 records the same lesson: THE EXIT STATUS, NOT THE OUTPUT. Driven here against a fake git, so
# all three answers are checked without a network: fails, answers empty, answers the tag.
if carve_func "$PRIVATE/tests/00-release-gates.sh" tag_skip_why "$rg_tmp/probe.sh"; then
    pass "release-gates:the-tag-probe-was-carvable"
    rg_probe() {                      # rg_probe unreachable|absent|present -> tag_skip_why's answer
        ( rg_state="$1"
          git() {
              case "$rg_state" in
                  unreachable) printf 'fatal: unable to access origin\n' >&2; return 128 ;;
                  absent)      return 0 ;;
                  present)     printf '0123456789abcdef0123456789abcdef01234567\trefs/tags/release-9.9.9\n' ;;
              esac
          }
          . "$rg_tmp/probe.sh"
          tag_skip_why release-9.9.9 )
    }
    assert_contains     "release-gates:an-unreachable-origin-says-so" \
                        "could not reach origin" "$(rg_probe unreachable)"
    assert_not_contains "release-gates:an-unreachable-origin-is-not-told-to-push" \
                        "push the tag" "$(rg_probe unreachable)"
    assert_contains     "release-gates:a-tag-origin-lacks-is-told-to-push" \
                        "push the tag" "$(rg_probe absent)"
    assert_eq           "release-gates:a-tag-origin-has-skips-nothing" "" "$(rg_probe present)"
    # AND AN EMPTY TAG IS NOT ASKED ABOUT (#440): origin answers refs/tags/ with nothing and exit 0,
    # which read as "push the tag" for a constant that never parsed -- in §1 and §1c as much as §10.
    rg_empty="$( git() { : > "$rg_tmp/asked-for-nothing"; return 0; }
                 . "$rg_tmp/probe.sh"; tag_skip_why "" )"
    assert_contains     "release-gates:an-empty-tag-says-it-was-not-read" \
                        "nothing to ask origin about" "$rg_empty"
    assert_ok           "release-gates:an-empty-tag-never-reaches-origin" \
                        test ! -e "$rg_tmp/asked-for-nothing"
else
    fail "release-gates:the-tag-probe-was-carvable" \
         "could not carve tag_skip_why() out of 00-release-gates.sh"
    for rg_n in an-unreachable-origin-says-so an-unreachable-origin-is-not-told-to-push \
                a-tag-origin-lacks-is-told-to-push a-tag-origin-has-skips-nothing \
                an-empty-tag-says-it-was-not-read an-empty-tag-never-reaches-origin; do
        skip "release-gates:$rg_n" "the probe could not be carved"
    done
fi

# AND OFFLINE IS NOT "THE RELEASE HAS NO SHASUMS" (#409). §1b failed on any curl error, so a run with
# no network was red the same way a podman release really lacking the asset is. curl tells them
# apart by exit status: 5, 6 and 7 never reached a server, and nor did 28 (#440). A 404 is 22, or 56
# from curl 8.7.1 over HTTP/2 -- measured -- and both must still fail. §1b's OWN LOOP, run against a
# fake curl, so what is checked is the verdict where §1b gives it and not only the function it asks.
# ENDING AT ITS `done`, or a renamed one would carry the carve to the end of the file and run every
# gate after it, network and all, in the static tier.
sed -n '/^for pkg_row in/,/^done$/p' "$PRIVATE/tests/00-release-gates.sh" > "$rg_tmp/pkgsha.sh"
if carve_func "$PRIVATE/tests/00-release-gates.sh" curl_skip_why "$rg_tmp/curlwhy.sh" \
   && grep -q 'the-release-publishes-a-shasums-file' "$rg_tmp/pkgsha.sh" \
   && [ "$(sed -n '$p' "$rg_tmp/pkgsha.sh")" = "done" ]; then
    pass "release-gates:the-shasums-gate-was-carvable"
    rg_pkgsha_run() {                 # rg_pkgsha_run RC -> "VERDICT NAME|WHY" per name §1b gives
        ( rg_rc="$1"
          curl()       { return "$rg_rc"; }
          setting_of() { printf '9.9.9\n'; }
          new_tmpdir() { mktemp -d "$rg_tmp/pkg.XXXXXX"; }
          pass() { printf 'PASS %s|\n' "$1"; }
          fail() { printf 'FAIL %s|\n' "$1"; }
          skip() { printf 'SKIP %s|%s\n' "$1" "$2"; }
          record() { :; }; assert_ne() { :; }; assert_eq() { :; }
          . "$rg_tmp/curlwhy.sh"; . "$rg_tmp/pkgsha.sh" )
    }
    rg_pkgsha() {                     # rg_pkgsha RC -> §1b's verdict on each pin when curl exits RC
        rg_pkgsha_run "$1" \
        | sed -n 's/^\([A-Z]*\) pkgsha:\([a-z0-9]*\):the-release-publishes-a-shasums-file|.*$/\2=\1/p' \
        | do_tr '\n' ' ' | sed 's/ $//'
    }
    rg_verdicts() {                   # rg_verdicts RC... -> "RC: arch=VERDICT ..." for each
        for rg_rc in "$@"; do printf '%s: %s | ' "$rg_rc" "$(rg_pkgsha "$rg_rc")"; done | sed 's/ | $//'
    }
    assert_eq "release-gates:an-unreachable-network-skips" \
              "5: arm64=SKIP amd64=SKIP | 6: arm64=SKIP amd64=SKIP | 7: arm64=SKIP amd64=SKIP | 28: arm64=SKIP amd64=SKIP" \
              "$(rg_verdicts 5 6 7 28)"
    assert_eq "release-gates:an-http-error-still-fails" \
              "22: arm64=FAIL amd64=FAIL | 56: arm64=FAIL amd64=FAIL" "$(rg_verdicts 22 56)"
    # AND THE DIGEST IT COULD NOT COMPARE SAYS WHY (#440). After a refused fetch it blamed "asset
    # renamed, or the file changed shape" for a file that never arrived -- seen with podman v6.0.99.
    assert_contains "release-gates:a-refused-shasums-fetch-is-the-digest-skips-reason" \
                    "fetch failed (curl exit 56)" \
                    "$(rg_pkgsha_run 56 | sed -n 's/^SKIP pkgsha:arm64:the-pin-is-the-published-digest|//p')"
else
    fail "release-gates:the-shasums-gate-was-carvable" \
         "could not carve curl_skip_why() and §1b's loop out of 00-release-gates.sh"
    for rg_n in an-unreachable-network-skips an-http-error-still-fails \
                a-refused-shasums-fetch-is-the-digest-skips-reason; do
        skip "release-gates:$rg_n" "the shasums gate could not be carved"
    done
fi

# ─── one rule for a fetch that reached no server  (#440) ──────────────────────
# §1b SKIPPED ON curl 5/6/7 AND §1, §1c, §9 AND §10 FAILED ON THEM, once origin had answered. That
# answer is git's, from github.com, and says nothing about the hosts curl goes on to ask -- measured:
# a curlrc proxy leaves git reaching origin and every curl failing 7. So every fetch chain is driven
# here against a fake curl, from the file's own text: 7 and 28 never reached a server and skip; 22
# and 56 are a server refusing and fail. The helpers come from the file too, so a chain whose `else`
# stops asking curl_skip_why goes red here.
#
# THE CHAINS ARE THE ARM RULE'S, every one whose arm curls anything, rather than a list written out
# here: a new fetch gate is driven the commit it lands, and the two checks cannot drift apart
# about which chains there are.
do_awk '/^[a-z0-9_]+_skip_(body|why)\(\)/ { f = 1 } f { print } f && /^}/ { f = 0 }' \
       "$PRIVATE/tests/00-release-gates.sh" > "$rg_tmp/skips.sh"
mkdir -p "$rg_tmp/fetch"
rg_fetch() {                          # rg_fetch RC -> NAME=VERDICT of the first word chain.sh says
    # shellcheck disable=SC2034  # read by the chain sourced below
    ( rg_rc="$1"
      curl() { return "$rg_rc"; }
      pass() { printf 'PASS %s\n' "$1"; }; fail() { printf 'FAIL %s\n' "$1"; }
      skip() { printf 'SKIP %s\n' "$1"; }; record() { :; }; assert_eq() { :; }
      stage2_why=''; ps1_why=''; rel_why=''; rel_here=x; rel_tag=release-9.9.9; mos_tag=5.8
      rel_owner=o; rel_name=n; stage2_url=u; cmd_url=u; rel_tarball=u
      pay_pin=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
      rel_tmp="$rg_tmp/fetch"; ps1_tmp="$rg_tmp/fetch"; exp_tmp="$rg_tmp/fetch"
      pay_tmp="$rg_tmp/fetch"; mos_tmp="$rg_tmp/fetch"
      . "$rg_tmp/skips.sh"; . "$rg_tmp/chain.sh" ) 2>/dev/null \
    | sed -n '1s/^\([A-Z]*\) \(.*\)$/\2=\1/p'
}
rg_fetches() {                        # rg_fetches RC... -> "RC: NAME=VERDICT ..." over every fetch chain
    for rg_rc in "$@"; do
        printf '%s:' "$rg_rc"
        arm_name_gaps "$PRIVATE/tests/00-release-gates.sh" '*' chains \
        | while read -r rg_a rg_b; do
              sed -n "${rg_a},${rg_b}p" "$PRIVATE/tests/00-release-gates.sh" > "$rg_tmp/chain.sh"
              printf ' %s' "$(rg_fetch "$rg_rc")"
          done
        printf ' | '
    done | sed 's/ | $//'
}
rg_every() {                          # rg_every VERDICT -> " NAME=VERDICT" for every fetch gate, in file order
    for rg_n in installer:stage2-url-is-fetchable winboot:the-cmd-url-is-fetchable \
                machine-os:the-intel-tag-still-has-an-x86_64-applehv-disk \
                export:tarball-is-fetchable payload:the-published-archive-unpacks; do
        printf ' %s=%s' "$rg_n" "$1"
    done
}
assert_eq "release-gates:a-fetch-that-reached-no-server-skips" \
          "7:$(rg_every SKIP) | 28:$(rg_every SKIP)" "$(rg_fetches 7 28)"
assert_eq "release-gates:a-fetch-a-server-refused-fails" \
          "22:$(rg_every FAIL) | 56:$(rg_every FAIL)" "$(rg_fetches 22 56)"

# ─── an unparsed tag never reaches the probe  (#440) ──────────────────────────
# §9 FAILED THE PARSE AND §10 PROBED ANYWAY: tag_skip_why "" asks origin for refs/tags/, which
# answers empty with exit 0 (measured), so §10 told the run " is not on origin -- push the tag".
# Driven from rel_owner= to the tag record, the stretch that turns the installer's three constants
# into rel_why, with an installer that declares no REPO_TAG. ENDING AT THAT RECORD, for §1b's
# reason above: a renamed one would run §9 and §10 for real from here.
sed -n '/^rel_owner=/,/^record "export:the-pinned-tag-is-published"/p' \
    "$PRIVATE/tests/00-release-gates.sh" > "$rg_tmp/relwhy.sh"
if grep -q 'rel_why=' "$rg_tmp/relwhy.sh" \
   && sed -n '$p' "$rg_tmp/relwhy.sh" | grep -q '^record "export:the-pinned-tag-is-published"' \
   && carve_func "$PRIVATE/tests/00-release-gates.sh" tag_skip_why "$rg_tmp/probe.sh"; then
    pass "release-gates:the-tag-parse-was-carvable"
    rg_relwhy="$( iget() { [ "$1" = REPO_TAG ] || printf 'x\n'; }
                  git() { [ "$1" = ls-remote ] && : > "$rg_tmp/asked-origin"; return 0; }
                  pass() { :; }; fail() { :; }; record() { :; }
                  . "$rg_tmp/probe.sh"; . "$rg_tmp/relwhy.sh"; printf '%s' "$rel_why" )"
    assert_contains "release-gates:an-unparsed-tag-skips-for-that-reason" "could not be parsed" "$rg_relwhy"
    assert_ok "release-gates:an-unparsed-tag-never-reaches-the-probe" test ! -e "$rg_tmp/asked-origin"
else
    fail "release-gates:the-tag-parse-was-carvable" \
         "could not carve the rel_owner=...rel_why stretch and tag_skip_why() out of 00-release-gates.sh"
    for rg_n in an-unparsed-tag-skips-for-that-reason an-unparsed-tag-never-reaches-the-probe; do
        skip "release-gates:$rg_n" "the tag parse could not be carved"
    done
fi
rm -rf "$rg_tmp"

# ─── the raw-shell path is retired, files and all  (#220) ─────────────────────
# THREE FILES GONE, and the absences are asserted rather than assumed. A deleted file that
# something still installs is a broken build; a deleted file that nothing installs but which is
# still SITTING in files/ is worse, because the next person reads it as live and wires it back
# up. So the tree is checked as well as the recipe.
assert_ok "logout:no-goodbye-script"      test ! -f "$PRIVATE/files/cs193v-goodbye"
assert_ok "logout:no-bash-logout-hook"    test ! -f "$PRIVATE/files/bash_logout"
assert_ok "welcome:no-profile-d-hook"     test ! -f "$PRIVATE/files/profile.d/20-cs193v-welcome.sh"

# AND NOTHING SENDS A STUDENT TO A RAW SHELL. This is the reason the three files above could go,
# so it is the assertion that has to hold for them to stay gone. `podman exec -it cs193v bash -l`
# is a staff instrument: it has no tmux around it, so no title bar, no tab bar and none of the
# copy/paste work #122, #123 and #133 paid for -- an environment the course does not document
# and cannot support. A student whose container will not start needs course staff, not a shell.
#
# SCOPED TO THE FAULT BOX, which is the only student-facing prose in cs193v-shell -- and
# scoping it is not caution, it is correctness: `exec bash -l` is what do_claim gives tmux as
# the first window's command, so a file-wide ban on that string forbids the shell the whole
# image exists to provide. Measured: the first version of this assertion was red for exactly
# that line.
#
# `podman exec` IS THE NEEDLE, not `bash -l`. What was removed is a raw podman command handed to
# a student mid-failure, and the objection is to the handing over rather than to the shell at the
# end of it -- any other podman incantation in this box would be the same mistake.
#
# Extracted inline rather than with fn_body, which is defined further down this file than this
# block reads. An empty extraction would make the negative pass vacuously, so it is checked.
fault_box="$(run_checker sed -n '/^fail() {/,/^}/p' "$PRIVATE/files/cs193v-shell" | sed 's/^[[:space:]]*#.*//')"
assert_ne "shell:the-fault-box-is-extractable" "" "$(printf '%s' "$fault_box" | do_tr -d ' \n')"
assert_not_contains "shell:the-fault-box-does-not-send-a-student-to-a-raw-shell" \
                    'podman exec' "$fault_box"
# The catalogue is checked whole and by the plainer needle: nothing in it is a shell command a
# student should ever have been given, so there is no legitimate occurrence to scope around.
assert_not_contains "messages:no-message-sends-a-student-to-a-raw-shell" \
                    'bash -l' "$(run_checker sed 's/^#.*//' "$PRIVATE/messages.txt")"
# THE BOX STILL NAMES A WAY FORWARD, which is the half that deleting a line could lose: a fault
# box saying only "this is not your fault" leaves a student with nowhere to go. Both survivors
# are asserted, because either alone is a dead end -- a report with nobody to send it to, or
# staff with nothing to send them.
assert_contains "shell:the-fault-box-still-names-the-report" './cs193v doctor' "$fault_box"
assert_contains "shell:the-fault-box-still-names-the-staff" 'course staff'    "$fault_box"

# AND THE PLUMBING BEHIND THE DELETED LINE IS GONE TOO. CS193V_CONTAINER existed for one
# purpose: the fault box had to name the container in that `podman exec` line, and nothing
# inside the container can work the name out -- CS193V_INSTANCE may have suffixed it and the
# hostname is cs193v-development either way. With the line gone the variable feeds nothing, and
# a variable the launcher still passes to a container that never reads it is the kind of dead
# wiring somebody later mistakes for a contract.
# THE WHOLE SCRIPT for this one, not just the box: a variable can be referenced anywhere, and
# what is being asserted is that nothing reads it at all. Comments stripped, so the paragraph
# above -- which names it in order to explain why it went -- does not answer its own question.
shell_code="$(run_checker sed 's/^[[:space:]]*#.*//' "$PRIVATE/files/cs193v-shell")"
assert_not_contains "shell:no-dead-container-name" 'CS193V_CONTAINER' "$shell_code"
assert_not_contains "launcher:passes-no-dead-container-name" 'CS193V_CONTAINER' \
                    "$(run_checker sed 's/^[[:space:]]*#.*//' "$REPO/cs193v")"

# ─── man  (issue #8) ───────────────────────────────────────────────────────────
# Manual pages are deliberately absent and tldr stands in, but Ubuntu's minimized base
# leaves a /usr/bin/man of its own that exits 0 and says to run `unminimize` — which a
# first-year student reads as an instruction, and which downloads hundreds of megabytes
# into a container the next --rebuild discards. Our stub replaces it.
#
# /usr/bin, not /usr/local/bin: shadowing would leave the original reachable by full path
# and to anything with a fixed PATH. If this assertion is ever "fixed" by moving the
# install to /usr/local/bin, the unminimize advice comes straight back.
assert_ok  "man:script-exists" test -f "$PRIVATE/files/man"
assert_ok  "man:containerfile-replaces-usr-bin-man" \
           grep -qE 'files/man +/usr/bin/man' "$PRIVATE/Containerfile"
# grep, not assert_not_contains: its needle is matched literally, so a `*` in it would
# assert nothing at all rather than acting as a wildcard.
# EXIT 1 EXACTLY, not any failure: grep's 2 is a file it could not read, and assert_fail took that
# for "not shadowed" (#437).
assert_exit "man:not-shadowed-from-usr-local" 1 \
            grep -qE 'files/man +/usr/local/bin' "$PRIVATE/Containerfile"
man_stub="$(cat "$PRIVATE/files/man")"
assert_contains "man:points-at-tldr"      'tldr'   "$man_stub"
assert_contains "man:stub-exits-nonzero"  'exit 1' "$man_stub"
# The one word that must never reach a student from this container.
assert_not_contains "man:never-says-unminimize" "unminimize" \
                    "$(run_checker sed 's/#.*//' "$PRIVATE/files/man")"
# And the build refuses an image whose `man git` still carries the base image's advice, so
# a base-image change that reinstates it fails CI rather than a student.
assert_ok  "man:build-checks-the-stub-took" \
           grep -q 'man git 2>&1 | grep -F unminimize' "$PRIVATE/Containerfile"

# ─── ssh, scp and telnet  (issue #2) ───────────────────────────────────────────
# These are course tools: logging into a remote machine, copying a file across, and typing
# an HTTP request at a web server by hand. They are named on the apt line rather than
# arriving as a dependency of something else — `ssh` and `scp` were in the image for a year
# only because openssh-server Depends on openssh-client, which is not a promise. If the
# tunnel ever stopped needing sshd, they would vanish and the only symptom would be a lab
# exercise that no longer works.
#
# EVERY `apt-get install` IN THE FILE, not just layer 1's: packages added after release go on
# layer 6b's line, and bans that read only layer 1 would guard the line that no longer grows.
# Read from cf_code, so prose that mentions apt-get cannot open a range. awk rather than a sed
# range, because sed looks for a range's end only from the NEXT line: a one-line
# `apt-get install ... && rm -rf /var/lib/apt/lists/*` would leave it open to the end of the file.
apt_line="$(printf '%s\n' "$cf_code" \
    | awk '/apt-get install/ { on = 1 } on { print } on && /rm -rf \/var\/lib\/apt\/lists/ { on = 0 }')"
assert_contains "net:openssh-client-named-explicitly" "openssh-client" "$apt_line"
assert_contains "net:telnet-installed"                "inetutils-telnet" "$apt_line"
# `telnet` on Ubuntu 26.04 is a transitional dummy whose whole content is a dependency on
# inetutils-telnet, and transitional packages get removed. Naming it would work today and
# break on some future release for a reason nobody would connect to this line.
assert_not_match "net:not-the-transitional-telnet-package" \
                 '(^|[[:space:]])telnet([[:space:]]|\\|$)' "$apt_line"
# The same rule for `host` (#358): on 26.04 it is only a virtual package that bind9-host
# Provides, so the real name goes on the line.
assert_contains "net:bind9-host-installed"            "bind9-host" "$apt_line"
assert_not_match "net:not-the-virtual-host-package" \
                 '(^|[[:space:]])host([[:space:]]|\\|$)' "$apt_line"
# Nothing breaks without this one: Anthropic's installer falls back, silently, to a download more
# than twice the size (#611).
assert_match "containerfile:zstd-is-there-for-the-claude-code-download" \
             '(^|[[:space:]])zstd([[:space:];]|\\|$)' "$apt_line"

# ─── Python: the floor, and nothing above it  (issue #44) ──────────────────────
# The image ships an interpreter and the means to install libraries, not the libraries. These
# four assertions pin that shape, because every one of them would fail silently: a student
# would still get a working `python3` and only find out later, mid-assignment.
#
# python3-dev is the half of the compiler story pip cannot download. build-essential is already
# on this line; without the headers a source build dies at `fatal error: Python.h: No such file
# or directory` — verified against psutil, which compiles once they are there.
assert_contains "python:dev-headers-named-explicitly" "python3-dev" "$apt_line"
# python3-venv, for the reason openssh-client is named just above: it is in the image
# today only because pipx Depends on it, and a dependency is not a promise. `python3 -m venv` is
# what pip's own externally-managed error tells a student to reach for.
assert_contains "python:venv-named-explicitly"        "python3-venv" "$apt_line"
# numpy was REMOVED, and re-adding it has to be a test failure rather than a quiet return to the
# mixed state: one apt-managed library beside a pip-installed set means `pip list` reports a
# version pip cannot upgrade in place, and `pip install -U numpy` leaves apt's copy shadowed but
# still on disk. If a library set is ever wanted, it belongs in a pip layer, not on this line.
assert_not_contains "python:no-apt-managed-libraries" "python3-numpy" "$apt_line"
# setuptools is absent on purpose — PEP 517 build isolation downloads its own backend, and
# Debian de-vendors setuptools into 11 packages. Named here so the absence is a decision.
assert_not_contains "python:no-apt-setuptools"        "python3-setuptools" "$apt_line"

# ─── tmux: the landing point ───────────────────────────────────────────────────
# `./cs193v` runs cs193v-shell, which puts the student inside tmux. These assertions cover
# the properties that are load-bearing and would fail SILENTLY: a student would still get a
# terminal, just not the locked-down one the course documents.
#
# Nothing here re-tests what the config DOES -- 65-tmux.sh drives a real tmux inside the
# container and asserts on rendered screens for that. This is the cheap tier: the files
# exist, the image installs them, and the handful of settings that no screen makes obvious
# are set.
tmux_conf="$(run_checker cat "$PRIVATE/files/tmux/tmux.conf")"

assert_ok  "tmux:conf-exists"    test -f "$PRIVATE/files/tmux/tmux.conf"
# The two shell hooks: tab labels, and where a new tab opens (#493).
for hook in tabname newtab; do
    assert_ok "tmux:$hook-exists" test -f "$PRIVATE/files/tmux/$hook.bash"
    assert_ok "tmux:$hook-syntax" bash -n "$PRIVATE/files/tmux/$hook.bash"
done
# Every course tool must be ON the label list, and this is a grep rather than a behavioural test
# on purpose: the MECHANISM is already proven behaviourally in the tmux harness ("claude is
# labeled 'claude', not 'node'", "setup-git is labeled 'setup-git', not 'bash'"), so what is
# left to catch is a tool quietly dropping off the list.
#
# WHICH ENTRIES ARE LOAD-BEARING, measured in the image rather than assumed: `codex`, `vercel`
# and `cf` (installed under the name `cloudflare` too) are `#!/usr/bin/env node` scripts and
# `setup-git` is a bash script, so /proc reports the INTERPRETER for all of them, and without
# their entries those tabs would read `node` and `bash`. `claude` and `gh` are native
# ELFs and stay listed anyway; tabname.bash says why.
tabname_list="$(sed -n '/^_CS193V_SHOW_ARG=/,/"$/p' "$PRIVATE/files/tmux/tabname.bash")"
for tool in claude codex gh vercel cf cloudflare setup-git; do
    assert_match "tmux:tabname-lists-$tool" "(^|[[:space:]])$tool([[:space:]]|\"|$)" "$tabname_list"
done
assert_ok  "tmux:shell-exists"   test -f "$PRIVATE/files/cs193v-shell"
assert_ok  "tmux:shell-syntax"   bash -n "$PRIVATE/files/cs193v-shell"

assert_ok  "tmux:package-installed" \
           grep -qE '^ +tmux ncurses-term' "$PRIVATE/Containerfile"
# ncurses-term carries the tmux-256color terminfo entry and is only a Recommends, so
# --no-install-recommends drops it. Without it tmux does not start AT ALL, which with tmux
# as the landing point means nobody can open a shell.
assert_contains "tmux:ncurses-term-installed" "ncurses-term" "$(cat "$PRIVATE/Containerfile")"

assert_ok  "tmux:containerfile-installs-conf" \
           grep -q 'tmux/tmux.conf     /etc/cs193v/tmux.conf' "$PRIVATE/Containerfile"
for hook in tabname newtab; do
    assert_ok "tmux:containerfile-installs-$hook" \
              grep -qE "tmux/$hook\\.bash +/etc/cs193v/$hook\\.bash" "$PRIVATE/Containerfile"
done
for cmd in cs193v-shell cs193v-welcome; do
    assert_ok "tmux:containerfile-installs-$cmd" \
              grep -qE "$cmd +/usr/local/bin/$cmd" "$PRIVATE/Containerfile"
done
# The hooks must reach every tab, which /etc/bash.bashrc does and a tmux default-command
# does not -- that reaches tab one only, which is a silent half-working state.
for hook in tabname newtab; do
    assert_ok "tmux:containerfile-wires-the-$hook-hook" \
              grep -q "etc/cs193v/$hook.bash; fi" "$PRIVATE/Containerfile"
done
# A bad config is now a container nobody can get into, so it must fail the BUILD.
assert_ok  "tmux:containerfile-validates-the-config" \
           grep -q 'tmux -L cs193vbuild' "$PRIVATE/Containerfile"

# The disarm. Emptying all four tables is the whole basis of "only these actions exist";
# `unbind -a` without -T clears the prefix table alone, so each one is named.
assert_contains "tmux:no-prefix-key" "set -g prefix None" "$tmux_conf"
for tbl in prefix root copy-mode copy-mode-vi; do
    assert_contains "tmux:unbinds-$tbl" "unbind -a -T $tbl" "$tmux_conf"
done

# Six root bindings, because each of the three actions has an ALT key and a key that works
# without Meta. macOS terminals compose Option by default, so an ALT-only keymap would be
# unreachable for most of the class.
n="$(grep -cE '^bind -N ".*" +-n +(M-t|C-t|M-Left|S-Left|M-Right|S-Right) ' \
     "$PRIVATE/files/tmux/tmux.conf" || true)"
assert_eq  "tmux:six-root-tab-bindings" "6" "$n"
# ...and the same six inside copy mode, or the tab bar goes dead the moment the wheel is
# brushed, which is exactly when a confused student reaches for it.
n="$(grep -cE '^bind -T copy-mode (M-t|C-t|M-Left|S-Left|M-Right|S-Right) ' \
     "$PRIVATE/files/tmux/tmux.conf" || true)"
assert_eq  "tmux:six-copy-mode-tab-bindings" "6" "$n"
# Every binding that opens a tab opens it in the current tab's shell directory (#493): the two
# keys and the chip, in both tables, each the same new-window. The tmux harness proves what that
# does; this is the millisecond check that none of the six was left behind.
new_tab_binds="$(grep -E '^bind .*new-window' <<< "$tmux_conf" || true)"
assert_eq  "tmux:six-new-tab-bindings" "6" "$(grep -c . <<< "$new_tab_binds" || true)"
assert_eq  "tmux:every-new-tab-binding-follows-the-shell" "6" \
           "$(grep -cF 'new-window -e CS193V_NEW_TAB=1 -c "/proc/#{pane_pid}/cwd"' <<< "$new_tab_binds" || true)"
# The escape hatch out of copy mode. Without it a stray scroll leaves a dead keyboard.
#
# GUARDED, and the guard is the whole assertion. tmux's `Any` matches MOUSE events as well as
# keystrokes, so unguarded it fired on the button press that begins every selection gesture and
# scrolled the student to the bottom before they could select anything (#61). The equality form
# is asserted literally because the obvious alternative is wrong: mouse_x is 0-based, so a click
# in column 1 reports "0", which a truthiness test reads as FALSE and treats as a keystroke.
assert_contains "tmux:copy-mode-any-key-escapes" \
                'bind -T copy-mode Any if -F "#{==:#{mouse_x},}" { copy-mode -q }' "$tmux_conf"
# The + NEW TAB chip must keep working while scrolled back, for the same reason the six tab keys
# above are repeated in that table -- and it is the only route to a new tab that needs no keyboard
# at all, so it is the one that matters most. Its click resolves to the pane the mouse is over,
# which while scrolled back is a pane in copy mode; the tab LABELS need no such line, because a
# click on one resolves to that tab's own pane, which is not in a mode.
assert_contains "tmux:copy-mode-new-tab-chip" \
                "bind -T copy-mode MouseDown1StatusRight" "$tmux_conf"
# Copying while scrolled back must NOT cancel the mode. Cancelling returns the pane to the live
# screen, so the student got the right text on the clipboard and was still thrown to the bottom the
# moment they released the button -- the second half of #61, reported from a real terminal after the
# `Any` guard above had fixed the press. The no-clear form is what holds the view still.
# NO MOUSE-DRIVEN COPY PATH AT ALL, and this is the invariant that replaced two rounds of trying to
# make one work. tmux can only reach a student's clipboard through OSC 52, and a terminal is free not
# to implement that escape -- the one this course is taught from does not, measured by hand outside
# any container. So selection is the terminal's job (SHIFT+drag, which never reaches tmux) and these
# two assertions state that tmux does not attempt it: no copy commands, and no selection to copy.
# Asserted over the CODE, not the file: the config deliberately names both removed commands in prose,
# in a "what used to be here, so nobody rebuilds it by accident" note, and a whole-file grep would
# fail on the documentation of the very invariant it is checking.
conf_code="$(lint_grep -v -e '^[[:space:]]*#' -- "$PRIVATE/files/tmux/tmux.conf")"
assert_not_contains "tmux:no-mouse-copy-path" "copy-pipe" "$conf_code"
assert_not_contains "tmux:no-mouse-selection" "begin-selection" "$conf_code"
# ...and the gesture that used to copy has to say what does work instead. One user option, because
# six bindings display it and a student-facing string repeated six times drifts.
#
# STILL PINNED TO SHIFT, AND THAT IS NOT STALE. Since #122/#123 the live value is set per launch
# by cs193v-shell's set_terminal_facts from files/cs193v-platform-messages, because the terminal a student
# is using cannot be known when this file is parsed. What stays here is the FALLBACK, and its job
# is to be right on every terminal that bypasses with Shift -- which is every terminal except
# Terminal.app, macOS VS Code and iTerm2. So this assertion is about the default staying the
# conservative one, and 50-image.sh asserts cs193v-platform-messages's own default arm matches it byte for
# byte, which is what keeps the two definitions from drifting apart.
assert_contains "tmux:copy-hint-names-shift" 'set -g @copy-hint "TO COPY: hold SHIFT' "$tmux_conf"
# The correction a SHIFT+drag displays. It can only be reached on a terminal that FORWARDS Shift
# rather than intercepting it -- i.e. one where the line above has just failed the student -- so
# the thing worth asserting is that it exists at all and does not repeat the advice.
assert_contains "tmux:has-a-shift-correction" 'set -g @select-correction' "$tmux_conf"
assert_not_contains "tmux:the-correction-does-not-repeat-shift-drag" \
                    'set -g @select-correction "TO COPY: hold SHIFT' "$tmux_conf"
# THE SHIFTED GESTURES ARE BOUND, in both tables. Their absence is #123 as reported: the student
# holds SHIFT, the terminal forwards it, tmux finds no binding and drops it, and nothing at all
# happens -- not even the hint, because the shifted release is a different key.
assert_contains "tmux:binds-the-shifted-drag"         'S-MouseDragEnd1Pane' "$conf_code"
assert_contains "tmux:binds-the-shifted-double-click" 'S-DoubleClick1Pane'  "$conf_code"
assert_contains "tmux:binds-the-shifted-triple-click" 'S-TripleClick1Pane'  "$conf_code"
# AND THE ROOT-TABLE ONE KEEPS THE APP GUARD. Measured: tmux forwards mouse keys it has no
# binding for to a pane that asked for mouse reporting, so an UNGUARDED binding here steals the
# event from claude and nano -- it delivered the press and swallowed the release, leaving the app
# with a button held down forever. Asserted as a count of guarded forms rather than by reading
# the block, because the guard is the whole difference between the two versions.
assert_eq "tmux:the-shifted-root-bindings-are-guarded" "3" \
    "$(printf '%s\n' "$conf_code" | grep -c 'S-\(MouseDragEnd1Pane\|DoubleClick1Pane\|TripleClick1Pane\) *\\$')"
# The clipboard override stays, and it is worth being clear about what it is FOR now that tmux copies
# nothing: an APPLICATION in a tab writing its own OSC 52 (claude, vim, a student's program). tmux's
# unaided write carries an EMPTY target, which xterm's ctlseqs defines as `s0` -- PRIMARY plus cut
# buffer 0 -- so those writes went somewhere Ctrl+V never reads. With this override the app's own
# target composes with the literal `c`: an app naming PRIMARY comes out as `\033]52;cp;...`, both
# selections. Measured with a pane writing `\033]52;p;...`.
#
# KEEP %p1 IN THE STRING. The form circulated everywhere drops it, and tmux then emits no clipboard
# write whatsoever rather than a wrong one -- silently. Measured both ways on a pty; see the note in
# the config and tmux-harness/clipprobe.py, the only instrument here that can see the difference.
assert_contains "tmux:osc52-names-the-clipboard" 'Ms=\\E]52;c%p1%s;%p2%s\\007' "$tmux_conf"

# destroy-unattached MUST be off. `on` (which is what the upstream prototype sets) destroys
# a session the moment its last client goes, which kills every pane and therefore every
# server a student left running -- reversing the property measured in ERRORS.md D1 and
# asserted in 70-sighup.sh.
assert_contains "tmux:destroy-unattached-is-off" "set -g destroy-unattached off" "$tmux_conf"
# Stated rather than inherited: the prototype relied on `off` being the 3.6 default, so its
# regression test passed while the config had no opinion. Scrollbars on make nano flicker.
assert_contains "tmux:scrollbars-explicitly-off" "set -g pane-scrollbars off" "$tmux_conf"
# allow-rename off swallows the shell's OSC 0, so without set-titles the window title
# silently stops naming the course.
assert_contains "tmux:sets-the-window-title" "set -g set-titles on" "$tmux_conf"
assert_contains "tmux:title-bar-says-CS193V" "$CS193V_TITLE" "$tmux_conf"
# The prototype's title bar dropped the V. Everything else in this project has it.
assert_not_contains "tmux:title-bar-not-missing-the-V" "CS193 Development" "$tmux_conf"

# -f suppresses BOTH /etc/tmux.conf and ~/.tmux.conf. Installing to /etc/tmux.conf instead
# would let a student's own ~/.tmux.conf win and re-arm a prefix key.
assert_contains "tmux:shell-names-the-config-explicitly" '-f "$CONF"' \
                "$(cat "$PRIVATE/files/cs193v-shell")"
assert_contains "tmux:shell-uses-a-dedicated-socket" '-L "$SOCKET"' \
                "$(cat "$PRIVATE/files/cs193v-shell")"
assert_contains "launcher:lands-on-cs193v-shell" '"$NAME" cs193v-shell' "$(cat "$REPO/cs193v")"

# ─── the lifecycle: closing the terminal stops the container  (#41) ─────────────
# Four assertions used to live here, and they pinned the OPPOSITE design: reattach to an
# unattached session, prune stale clients, stamp the owning pid. All three mechanisms are gone,
# so the assertions went with them. What follows pins the shape that replaced them AND the
# deletions themselves, because the failure mode of a half-applied change here is a student's
# container left running forever with nothing attached to it.
#
# FUNCTION BODIES, not the whole file, for the exec check below. The check has to name
# open_shell specifically: what must never exec is the SESSION, because a launcher replaced by
# podman cannot run its teardown trap. A file-wide grep for `exec podman` would be answered by
# prose as readily as by code -- the warn() comment near the top of the launcher contains the
# string -- so it would pass or fail for reasons that have nothing to do with the invariant.
fn_body() {                           # fn_body NAME FILE -> that function's source
    sed -n "/^$1() {/,/^}/p" "$2"
}
# The same with its comment lines blanked, which is what nearly every check on CODE reads: prose
# beside a line routinely quotes the line, so a match on the raw body can be answered by a comment.
fn_code() { fn_body "$1" "$2" | sed 's/^[[:space:]]*#.*//'; }   # fn_code NAME FILE
# A comes before B in CODE, each found as fixed text and by its first line. Absent either, it fails.
assert_before() {                     # assert_before NAME CODE A B
    local a b
    a="$(printf '%s\n' "$2" | grep -nF -- "$3" | head -1 | cut -d: -f1)"
    b="$(printf '%s\n' "$2" | grep -nF -- "$4" | head -1 | cut -d: -f1)"
    if [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; then pass "$1"
    else fail "$1" "want '$3' before '$4'; got lines ${a:-none} and ${b:-none}"; fi
}
launcher_src="$(run_checker cat "$REPO/cs193v")"
shell_src="$(run_checker cat "$PRIVATE/files/cs193v-shell")"
open_shell_body="$(run_checker fn_body open_shell "$REPO/cs193v")"
# stop_container, not shell_teardown: the latter is only the once-guarded wrapper the trap uses,
# and the ordering that matters lives in the former, which --stop and the maintenance verbs
# also call. Asserting the order against the wrapper would pass while the real stop had it
# backwards.
teardown_body="$(fn_body stop_container "$REPO/cs193v")"
guard_body="$(fn_body shell_teardown "$REPO/cs193v")"

# ─── the teardown stops the animator before it does anything else ─────────────
# ORDER, NOT PRESENCE, and presence is the easy half. transient_cleanup calls meter_cleanup and
# rt_cleanup, and the animator redraws ten times a second -- so anything printing while it is
# alive gets overdrawn, which is what rebuild_interrupted's comment means by "the animator goes
# FIRST". Before #221 that was true by accident: the body's opening `rm -f` took $METER_STATE
# with it. Moving the meter's half into cs193v-ui.sh made it the LAST thing instead, and nothing
# went red, because rt_cleanup happens to be silent. A later cleanup step that prints would have
# found it the hard way, at a moment nobody watches.
td_body="$(fn_body transient_cleanup "$REPO/cs193v")"
assert_ne "teardown:the-body-is-extractable" "" "$td_body"
# COMMENTS STRIPPED FIRST, and that is not fussiness: the body explains this very ordering and
# names rt_cleanup while doing so, so a grep over the raw text reads the prose as the first call
# and fails whichever order the code is in. Caught by mutation -- it failed identically with the
# calls swapped, which is the tell that an assertion is measuring itself.
assert_eq "teardown:the-animator-is-stopped-first" "meter_cleanup" \
          "$(printf '%s\n' "$td_body" | sed 's/#.*//' \
             | grep -oE 'meter_cleanup|rt_cleanup' | head -1)"


# THE load-bearing line. `exec` replaces the launcher with podman, so no process survives the
# shell to stop anything -- which is precisely why the old design could not have implemented
# #41 without this changing, and why it is asserted ahead of everything else here.
assert_not_contains "launcher:does-not-exec-the-shell" "exec podman" "$open_shell_body"
# open_shell WITH ITS COMMENTS STRIPPED, which every check on its code below reads -- see
# "COMMENTS STRIPPED FIRST" under the session-claim check for what the raw body cost.
open_shell_code="$(printf '%s\n' "$open_shell_body" | sed 's/^[[:space:]]*#.*//')"
# ONE ARM PER SIGNAL, AND EACH PASSES ITS SIGNAL'S STATUS (#449). EXIT alone is not enough, though not
# for the reason this comment used to give -- bash 3.2 and 5.3 both run the EXIT trap on an untrapped
# HUP, measured. It is that a signal with no arm kills bash halfway through the EXIT trap's teardown,
# and that an arm which passes no status cannot end the process with that signal's: it returns,
# and the script resumes wherever the signal found it.
#
# AGAINST THE CODE WITH ITS COMMENTS STRIPPED, which the pin this replaces was not: the prose above
# the trap discusses every one of these signals, so a match on the raw body could be satisfied by a
# comment with no arm present at all.
#
# AND EVERY ARM WRITES TO THE TERMINAL COPIES (#511): a handler runs with the redirections of
# whatever it interrupted, so without `>&7 2>&8` a ^C inside a redirected call sent the teardown's
# own output to /dev/null.
#
# EXACTLY THESE FIVE, COMPARED WHOLE, QUIT among them (#564). A check for each line's presence would
# still find them all under a later `trap shell_teardown EXIT INT`, which silently replaces the INT
# arm with one that returns.
assert_eq "launcher:teardown-traps-are-exactly-the-five-arms" \
"trap 'shell_teardown 129 >&7 2>&8' HUP
trap 'shell_teardown 130 >&7 2>&8' INT
trap 'shell_teardown 131 >&7 2>&8' QUIT
trap 'shell_teardown 143 >&7 2>&8' TERM
trap 'shell_teardown >&7 2>&8' EXIT" \
          "$(printf '%s\n' "$open_shell_code" | grep -E '^[[:space:]]*trap .*shell_teardown' \
             | sed 's/^[[:space:]]*//' | LC_ALL=C sort)"

# ─── nothing shared is touched before the session is WON ───────────────────────
# open_shell claims the tmux session, THEN installs the trap, THEN raises the tunnel. That order
# has no runtime symptom, which is why it is asserted here: a launch that will lose the race still
# gets a shell either way, so moving ensure_tunnel back above the claim would leave every test
# green while a losing launch bound host ports it then abandoned. `podman start` is idempotent and
# the launcher's own state check is a check-then-act, so the claim is the only thing that decides
# ownership -- see files/cs193v-shell and 80-launcher-live.sh's four-way race.
# COMMENTS STRIPPED FIRST, and that is not tidiness: the prose here mentions ensure_tunnel by
# name several times, so searching the raw body finds a comment and reports the wrong line. The
# first version of this check passed with the regression in place for exactly that reason.
line_of() { printf '%s\n' "$open_shell_code" | grep -n -- "$1" | head -1 | cut -d: -f1; }
claim_at="$(line_of 'cs193v-shell --claim')"
trap_at="$(line_of "trap 'shell_teardown")"
tun_at="$(line_of 'ensure_tunnel')"
att_at="$(line_of 'cs193v-shell --attach')"
if [ -n "$claim_at" ] && [ -n "$trap_at" ] && [ -n "$tun_at" ] && [ -n "$att_at" ] \
   && [ "$claim_at" -lt "$trap_at" ] && [ "$trap_at" -lt "$tun_at" ] && [ "$tun_at" -lt "$att_at" ]; then
    pass "launcher:no-setup-work-before-the-session-claim"
else
    fail "launcher:no-setup-work-before-the-session-claim" \
"open_shell must run: claim -> trap -> ensure_tunnel -> attach.
Got line numbers within the function: claim=$claim_at trap=$trap_at tunnel=$tun_at attach=$att_at
A launch that loses the claim race must not have bound host ports first."
fi
# The launcher raises the tunnel INSIDE open_shell now, not on the dispatch arm, for the same
# reason. Asserting its absence there stops it drifting back.
assert_not_contains "launcher:dispatch-does-not-raise-the-tunnel" \
                    "ensure_tunnel || true
                         open_shell" "$launcher_src"

# ─── the handlers' copies of the terminal  (#511) ──────────────────────────────
# TAKEN BEFORE THE FIRST ARM, in both places arms are installed: a redirection that fails does not
# run the command it is attached to, so an arm that could fire before fd 7 exists could skip its
# teardown altogether -- the one outcome worse than the message going missing.
assert_before "launcher:the-terminal-copies-come-before-the-arms" "$open_shell_code" \
              keep_terminal_fds "trap 'shell_teardown"
rb_code="$(fn_code verb_rebuild "$REPO/cs193v")"
assert_eq "rebuild:the-interrupt-arms-write-to-the-terminal-copies" \
"trap 'rebuild_interrupted 129 >&7 2>&8' HUP
trap 'rebuild_interrupted 130 >&7 2>&8' INT
trap 'rebuild_interrupted 131 >&7 2>&8' QUIT
trap 'rebuild_interrupted 143 >&7 2>&8' TERM" \
          "$(printf '%s\n' "$rb_code" | grep -E "^[[:space:]]*trap 'rebuild_interrupted" \
             | sed 's/^[[:space:]]*//' | LC_ALL=C sort)"
assert_before "rebuild:the-terminal-copies-come-before-the-arms" "$rb_code" \
              keep_terminal_fds "trap 'rebuild_interrupted"
# AND NOTHING THAT OUTLIVES THE LAUNCHER TAKES THEM ALONG. Every run_timeout spawn, which is how the
# tunnel's `ssh -f` master starts, the supervisor's, and the attach's. COUNTED FIRST, because a grep that stopped
# finding the spawns would find none missing the close.
rt_code="$(fn_code run_timeout "$PRIVATE/files/cs193v-ui.sh")"
assert_eq "run-timeout:has-the-four-spawns-counted-here" "4" \
          "$(printf '%s\n' "$rt_code" | grep -cF '"$@" >"$tmp"')"
# The poll branch's two close them on the command; the fifo branch's two inside a wrapper whose own
# 7>&- 8>&- covers them, which the bracket check below holds in its exact shape.
assert_eq "run-timeout:no-spawn-takes-the-terminal-copies" "" \
          "$(printf '%s\n' "$rt_code" | grep -F '"$@" >"$tmp"' | grep -F ') & pid=$!' | grep -vF '7>&- 8>&-')"
# AND A TEARDOWN'S CALLS START OUTSIDE THE TERMINAL'S PROCESS GROUP (#566). The terminal sends ^C
# and ^\ to that whole group, and Linux podman re-arms INT, TERM and QUIT for itself, so the
# teardown's ignore never covered its own `podman stop`. RT_DETACH brackets each branch's spawn
# with `set -m` / `set +m` and NOTHING ELSE: bash 3.2 reports a job reaped while job control is on
# as `[1]+ Exit N`, and a foreground command run under it is handed the terminal. The fifo's
# bracket closes before its rendezvous. Every spawn reads /dev/null, which under job control is
# what keeps a background job from stopping on SIGTTIN at the terminal.
assert_eq "run-timeout:declares-rt-detach" "1" \
          "$(grep -c "^RT_DETACH=''$" "$PRIVATE/files/cs193v-ui.sh")"
rt_flat="$(printf '%s\n' "$rt_code" | grep -vE '^[[:space:]]*$' | sed 's/^[[:space:]]*//')"
assert_eq "run-timeout:detaches-both-branches" "2 2" \
          "$(printf '%s\n' "$rt_flat" | grep -cxF '[ -n "$RT_DETACH" ] && set -m') $(printf '%s\n' "$rt_flat" | grep -cxF '[ -n "$RT_DETACH" ] && set +m')"
# EVERY LINE INSIDE EACH BRACKET, not only its two ends: an `if`, an `else`, a `fi`, or one of the four
# spawns in exactly its own shape. Anything else there -- a probe slipped in before the else's spawn --
# would run in the foreground under job control and be handed the terminal. AND THE `fi` CARRIES
# `2>/dev/null`: under job control the forked bash sets its own process group before the command's
# redirections exist, and bash 3.2 now and then reports that it could not -- `child setpgid (N to N):
# Operation not permitted`, on the student's terminal, for a child its parent had already moved.
# Measured: 4 such lines in 700 detached calls, every child in a group of its own regardless.
assert_eq "run-timeout:the-detach-bracket-holds-only-the-spawn" "" \
          "$(printf '%s\n' "$rt_flat" | awk '
                $0 == "[ -n \"$RT_DETACH\" ] && set -m" { inside = 1; next }
                $0 == "[ -n \"$RT_DETACH\" ] && set +m" { inside = 0; next }
                !inside { next }
                /^if \[ -n "\$RT_BARE" \]; then$/ || /^else$/ || /^fi 2>\/dev\/null$/ { next }
                /^(if \[ -n "\$RT_BARE" \]; then|else) +\( "\$@" >"\$tmp" [^;]*\) & pid=\$!$/ { next }
                /^\( "\$@" >"\$tmp" [^;]* & c=\$!; printf .* >&9$/ && !/7>&- 8>&-/ { next }
                /^wait "\$c"; printf .* >&9 \) 9>"\$fifo" 7>&- 8>&- & pid=\$!$/ { next }
                { print "inside the bracket: " $0 }')"
rd_close="$(printf '%s\n' "$rt_flat" | grep -nxF '[ -n "$RT_DETACH" ] && set +m' | tail -1 | cut -d: -f1)"
rd_meet="$(printf '%s\n' "$rt_flat" | grep -nF 'exec 9<"$fifo"' | head -1 | cut -d: -f1)"
if [ -n "$rd_close" ] && [ -n "$rd_meet" ] && [ "$rd_close" -lt "$rd_meet" ]; then
    pass "run-timeout:the-detach-bracket-closes-before-the-rendezvous"
else
    fail "run-timeout:the-detach-bracket-closes-before-the-rendezvous" "set +m=$rd_close exec 9<=$rd_meet"
fi
assert_eq "run-timeout:no-spawn-reads-the-terminal" "" \
          "$(printf '%s\n' "$rt_code" | grep -F '"$@" >"$tmp"' | grep -vF '</dev/null')"
# AND WHAT IS IN FLIGHT IS WRITTEN DOWN, for the arm that ends the process from inside a call (#449):
# run_timeout records each call's pids beside its scratch file -- both branches' $pid, and the fifo
# branch's command -- and rt_kill_inflight kills them, where a returning arm once left the call's
# own ceiling to. (The fifo's wrappers closing the terminal copies is the bracket check's: a wrapper
# is a fork that never execs, and until it is killed it holds whatever the caller had open.)
assert_eq "run-timeout:records-what-is-in-flight" "2 1" \
          "$(printf '%s\n' "$rt_flat" | grep -cxF "printf '%s\\n' \"\$pid\" > \"\$tmp.pids\"") $(printf '%s\n' "$rt_flat" | grep -cF "printf '%s\\n' \"\$cpid\" >> \"\$tmp.pids\"")"
assert_match "tunnel:the-supervisor-does-not-take-the-terminal-copies" 'dev-supervise .*7>&- 8>&- &' \
             "$(fn_code tunnel_sup_start "$REPO/cs193v")"
# THE ATTACH TOO, though it does not outlive the launcher: on Linux it hands them on to the exec
# session's conmon, which does.
assert_contains "launcher:the-attach-does-not-take-the-terminal-copies" \
                'cs193v-shell --attach 7>&- 8>&-' "$open_shell_code"

# THE SUPERVISOR'S PID MUST BE THE LOOP'S PID, and that is a claim about one shell metacharacter.
# `podman exec ... | sup_loop` puts the loop in a SUBSHELL, so the $$ written to the pidfile names
# the PARENT -- killing it leaves the loop and the exec running. Measured before this assertion
# existed: one supervisor survived every single stop. `sup_loop < <(podman exec ...)` makes the loop
# this very process, so the tracked pid is the one whose death cascades.
# Comments stripped first: verb_supervise's own comment QUOTES the pipeline it warns against, so
# an unstripped grep matches the warning and passes with the bug in place. That exact trap already
# cost this suite one vacuous assertion.
# NOTHING IN THE SUPERVISOR'S PARSE PATH MAY EVALUATE WHAT THE CONTAINER SENT. Measured on bash
# 5.3.9 with `a[$(cmd)]` injected: $(( )), (( )), [[ -eq ]], ${v:x:y} and ${a[x]} ALL execute it.
# `case` evaluates nothing, which is why the gate is case-first -- but the gate lives in
# cs193v-ui.sh and the functions that CONSUME its output live in the launcher, so this checks the
# consumers. It has to sit down here rather than beside the other port lints: fn_body is defined
# further up this file, and placed earlier the whole block errored out with "fn_body: command not
# found" while assert_eq compared two empty strings and passed. Measured -- it did.
sup_parse="$(for f in tunnel_dyn_read_floor tunnel_dyn_forward tunnel_dyn_check tunnel_dyn_cancel \
                      tunnel_dyn_classify sup_log sup_publish sup_gone sup_master_died \
                      sup_tick sup_loop; do
                 fn_body "$f" "$REPO/cs193v"
             done | sed 's/^[[:space:]]*#.*//')"
if [ -z "$sup_parse" ]; then
    fail "supervisor:the-parse-path-was-found" "fn_body returned nothing for the supervisor's
functions, so the two assertions below would compare empty strings and pass."
else
    pass "supervisor:the-parse-path-was-found"
fi
assert_not_contains "supervisor:no-double-bracket-in-the-parse-path" "[[" "$sup_parse"
assert_eq "supervisor:no-array-subscripts-in-the-parse-path" "" \
          "$(printf '%s\n' "$sup_parse" | grep -nE '\$\{[A-Za-z_][A-Za-z_0-9]*\[' || true)"

# AND THE GATE ITSELF, which the block above does not reach. dynports_line and dynports_port
# live in cs193v-ui.sh, and they are the functions that actually touch the container's bytes;
# the list above covers only the launcher-side CONSUMERS of their output.
#
# A blanket ban on arithmetic is impossible here -- converting an already-digit-checked string
# with `$(( 10#$1 ))` is the whole design -- so what is pinned is the SET of arithmetic
# expressions, which is four: two conversions of digit-checked strings, and two counters of our
# own (records seen, and lines a resync skipped -- #340). Adding `$(( p ))` anywhere in the gate
# changes the set.
#
# THIS IS THE STATIC HALF of 17-portparse-fuzz.sh :: fuzz:nothing-is-executed, and the #155
# audit needed both halves. The dynamic canary could not see an injection at all, because its
# payloads were twelve times the parser's own length cap; and the ban list above named `[[` and
# `${a[x]}` but not `$(( ))` -- the first construct its own comment lists. So a mutation that
# evaluated the raw port arithmetically passed the entire static+unit tier, 912 assertions, with
# only an unrelated counter noticing.
gate="$(for f in dynports_read dynports_reset dynports_lost dynports_fatal dynports_port dynports_line; do
            fn_body "$f" "$PRIVATE/files/cs193v-ui.sh"
        done | sed 's/^[[:space:]]*#.*//')"
if [ -z "$gate" ]; then
    fail "gate:the-parse-gate-was-found" "fn_body returned nothing for the dynports_* functions,
so every assertion below would compare empty strings and pass."
else
    pass "gate:the-parse-gate-was-found"
fi
assert_eq "gate:arithmetic-is-only-the-four-safe-forms" \
          '$(( 10#$1 )) $(( 10#$cnt )) $(( DYNPORTS_SEEN + 1 )) $(( DYNPORTS_SKIP + 1 ))' \
          "$(printf '%s\n' "$gate" | grep -oE '[$]\(\([^)]*\)\)' \
             | LC_ALL=C sort -u | do_tr '\n' ' ' | sed 's/ $//')"
assert_not_contains "gate:no-double-bracket" "[[" "$gate"
assert_not_contains "gate:no-eval" "eval " "$gate"
assert_eq "gate:no-array-subscripts" "" \
          "$(printf '%s\n' "$gate" | grep -nE '[$]\{[A-Za-z_][A-Za-z_0-9]*\[' || true)"
assert_eq "gate:no-substring-expansion" "" \
          "$(printf '%s\n' "$gate" | grep -nE '[$]\{[A-Za-z_][A-Za-z_0-9]*:[0-9$]' || true)"

# ─── ...AND THE READ THAT FEEDS IT, WHICH IS PINNED BY SHAPE  (#244) ──────────
# THE ONE THING A GREP CAN HONESTLY CATCH HERE. `read -t`'s status means two different things:
# >128 on a timeout from bash 4.0 on, and 1 on the 3.2 macOS ships -- where a closed stream
# also returns 1. dynports_read therefore asks the status FIRST, which settles it on bash 4+,
# and falls back to whether `read` ASSIGNED ANYTHING, which is what separates the two on 3.2.
#
# BANNING `-gt 128` OUTRIGHT WAS THE FIRST IDEA AND IS WRONG: that arm is correct and still
# there. What can go missing is the OTHER half, and losing it is invisible on Linux -- every
# test stays green while every Mac loses its port supervisor at the first five-second gap.
# That is #244 exactly, so the two lines that cannot go missing are named here.
#
# THE ASSERTION THAT SETTLES THE BEHAVIOUR IS NOT THIS ONE. 12-run-timeout.sh drives the real
# function through all five outcomes on whatever bash is running; this only stops the shape
# being simplified back. Both are wanted: one proves the claim, the other guards the code.
gate_read="$(fn_body dynports_read "$PRIVATE/files/cs193v-ui.sh")"
if [ -z "$gate_read" ]; then
    fail "gate:the-read-was-found" "fn_body returned nothing for dynports_read,
so both assertions below would search an empty string and pass."
else
    pass "gate:the-read-was-found"
fi
assert_contains "gate:the-read-clears-the-line-first" \
                "unset DYNPORTS_LINE" "$gate_read"
assert_contains "gate:the-read-does-not-trust-the-status-alone" \
                '[ -z "${DYNPORTS_LINE+set}" ]' "$gate_read"

# ─── ...AND THE WATCHER'S HALF OF THE RESYNC'S PREMISE  (#340) ─────────────────
# After a timed-out read the host skips to the first line beginning `BEGIN `, `WARN ` or `ERR `.
# That is sound only because a tear loses bytes from the FRONT of a line, no line the watcher
# emits carries one of those words past its start -- so no remainder can begin with one -- and a
# WARN is only ever sent between frames, so ending a resync at one leaves the parser outside a
# frame. Those two facts live in cs193v-portwatch, and nothing in the parser can check them. The
# template set is a literal, so a new or changed pw_emit is made to come and look here.
#
# WHAT THIS CANNOT SEE: it reads only double-quoted `pw_emit "..."` literals. The variable parts
# are held elsewhere -- $PW_PROTO is parsed only in the handshake, where no resync applies; $e is
# port:class from closed vocabularies (18-portwatch-fuzz.sh); $n is a count.
pw_emits="$(run_grep -oE 'pw_emit "[^"]*"' "$PRIVATE/files/cs193v-portwatch" | LC_ALL=C sort -u)"
assert_eq "watcher:the-emitted-lines-are-the-known-set" \
          'pw_emit "$PW_PROTO"|pw_emit "$e"|pw_emit "03000:lo"|pw_emit "3000:lo"|pw_emit "3000:wat"|pw_emit "BEGIN $n"|pw_emit "BEGIN 1"|pw_emit "BEGIN 3"|pw_emit "END"|pw_emit "ERR cannot-create-tick-fifo"|pw_emit "ERR cannot-open-tick-fifo"|pw_emit "ERR deliberate-fault"|pw_emit "WARN too-many-listeners $n"|pw_emit "cs193v-portwatch 99"' \
          "$(printf '%s\n' "$pw_emits" | do_tr '\n' '|' | sed 's/|$//')"
assert_eq "watcher:no-line-carries-a-resync-marker-past-its-start" "" \
          "$(died_in "$pw_emits"; printf '%s\n' "$pw_emits" | grep -E '^pw_emit ".+(BEGIN |WARN |ERR )')"
assert_eq "watcher:a-WARN-comes-before-the-frame-it-describes" \
          'pw_emit "WARN too-many-listeners $n"|pw_emit "BEGIN $n"|pw_emit "END"|' \
          "$(fn_body pw_watch "$PRIVATE/files/cs193v-portwatch" | grep -oE 'pw_emit "(WARN|BEGIN|END)[^"]*"' | do_tr '\n' '|')"

# ─── ...AND run_timeout's TWO DRAINS, PINNED FOR THE SAME REASON  (#170) ──────
# THE SAME ARGUMENT AS THE BLOCK ABOVE, on a different mechanism. On macOS a write to fd 1 that
# FAILS leaves its bytes in bash 3.2's stdout buffer -- BSD stdio keeps the unwritten tail, 3.2
# has no fpurge -- and a fork inherits a COPY, so every child flushes it wherever ITS fd 1
# points. glibc discards the tail instead. So deleting either drain is INVISIBLE ON LINUX: the
# whole suite stays green while on every Mac `run_timeout 5 sh -c 'exit 3'` returns 124 and the
# teardown kills the podman stop it believes timed out. 12-run-timeout.sh settles the behaviour,
# and it can only do so where the platform reproduces -- it SKIPS everywhere else. This is what
# is left there, and it is the whole reason these two gates exist.
#
# TWO DRAINS, AND THE SECOND IS NOT REDUNDANT. The first empties the buffer before the mktemp,
# which is the function's first fork, so nothing a child inherits can reach the status fifo ahead
# of the pid. The label and the ending row are then written to the same dead terminal AFTER it,
# which re-poisons -- so the second sits before the last read, and the function leaves the buffer
# as it found it. Measured with the two mutations separately: losing the first returns 124 again;
# losing the second leaves a screenful of spinner frames for the caller's next `$(state)`.
#
# THE LITERAL, NOT A SHAPE, because the spelling is the fix. Measured on bash 3.2.57:
# `printf '' >/dev/null` drains nothing -- no bytes, no flush -- and `exec 1>/dev/null` drains
# nothing either, because it writes nothing. `grep -F` and not a pattern: in BRE `\n` is not an
# escape, so a pattern here would happily match `printf 'n' >/dev/null`.
#
# COMMENTS STRIPPED FIRST, for the reason the teardown-ordering check gives: the comments beside
# both drains quote the literal being counted AND the two spellings that do not work, so an
# unstripped body counts prose and passes with either drain deleted.
# rt_code is the body as computed for the spawn checks above, comments already stripped.
if [ -z "$rt_code" ]; then
    fail "gate:run_timeout-was-found" "fn_body returned nothing for run_timeout,
so both assertions below would search an empty string and pass."
else
    pass "gate:run_timeout-was-found"
fi
RT_DRAIN="printf '\n' >/dev/null"
assert_eq "gate:run_timeout-drains-the-buffer-twice" "2" \
          "$(printf '%s\n' "$rt_code" | grep -cF "$RT_DRAIN" || true)"
# ORDER, NOT MERELY PRESENCE, and presence is the easy half: two drains in the wrong places are
# two no-ops. Each has to come before the fork it protects, and the mktemp BETWEEN them is what
# proves they are two distinct drains rather than one line counted twice.
rt_at() { printf '%s\n' "$rt_code" | grep -nF -- "$1" | cut -d: -f1; }
rt_d1="$(rt_at "$RT_DRAIN" | head -1)"; rt_d2="$(rt_at "$RT_DRAIN" | tail -1)"
rt_mk="$(rt_at 'tmp="$(mktemp' | head -1)"; rt_out="$(rt_at 'RT_OUT="$(cat' | head -1)"
if [ -n "$rt_d1" ] && [ -n "$rt_d2" ] && [ -n "$rt_mk" ] && [ -n "$rt_out" ] \
   && [ "$rt_d1" -lt "$rt_mk" ] && [ "$rt_mk" -lt "$rt_d2" ] && [ "$rt_d2" -lt "$rt_out" ]; then
    pass "gate:each-drain-comes-before-the-fork-it-protects"
else
    fail "gate:each-drain-comes-before-the-fork-it-protects" \
"want a drain before the mktemp and another before the RT_OUT read, in that order.
Got, as line numbers within run_timeout: drains=$rt_d1,$rt_d2 mktemp=$rt_mk RT_OUT=$rt_out"
fi

# ─── AND NO PIDFILE IS READ THROUGH A FORK  (#170) ────────────────────────────
# THE OTHER HALF OF THE SAME BUG, invisible on Linux for the same reason. `$(cat "$PIDFILE")`
# forks, the fork copies the poisoned buffer, and the child flushes it into the substitution's
# pipe -- so a file holding `4242` reads back as `4242\nPOISONPOISON`, the numeric guard rejects
# it, and tunnel_kill_pid returns without killing the master whose host ports are still bound.
# `read` is a builtin; pidfile_read in cs193v-ui.sh is the one copy of it.
#
# THE POSITIVES ARE WHAT KEEP THE BAN FROM GOING VACUOUS. An `assert_eq ""` for a pattern that
# can no longer match anything passes forever: rename pidfile_read and these four fail loudly
# instead, and rename either pidfile variable and the count below catches that -- which is the
# other way this ban could quietly stop matching. assert_contains needs no found-guard, unlike
# the assert_eq gates above: an empty body does not contain the needle, so an unextractable
# function fails rather than passes.
assert_eq "gate:both-pidfile-paths-are-declared-once" "2" \
          "$(grep -cE '^TUNNEL_PID=|^TUNNEL_SUP_PIDFILE=' "$REPO/cs193v" || true)"
for f in tunnel_sup_alive tunnel_sup_stop tunnel_kill_pid tunnel_doctor; do
    assert_contains "gate:$f-reads-its-pidfile-without-forking" "pidfile_read" \
                    "$(fn_body $f "$REPO/cs193v" | sed 's/^[[:space:]]*#.*//')"
done
# ANY substitution naming either path, not just `$(cat`. `$(head -1 ...)`, `$(awk ...)` and
# bash's own `$(< ...)` all fork, and the FORK is the bug rather than the command it runs.
# BRACKET CLASSES rather than backslash escapes, for the reason the KEEP -vE note records above:
# `\{` and `\$` are ERE extensions BSD and GNU grep read differently, and a pattern one of them
# rejects goes silently green inside the house `$( ... || true )` idiom on exactly one platform.
pf_hits="$(lint_grep --strip-comments -E -e '[$][(][^)]*[$][{]?(TUNNEL_PID|TUNNEL_SUP_PIDFILE)' -- "$REPO/cs193v")"
assert_eq "gate:no-pidfile-is-read-through-a-fork" "" "$pf_hits"

# ONE WRITER AT A TIME (#343). The supervisor restarts a master that dies, so every other path that
# starts or stops one must stop the supervisor FIRST, or the two race and one master is stranded
# under a socket the other deleted. Line ORDER within each function, comments stripped, and each
# needle found at all -- a missing one would otherwise compare an empty line number and pass.
first_line() { printf '%s\n' "$2" | grep -nF -- "$1" | head -1 | cut -d: -f1; }
for spec in 'reset-tunnel-stops-the-supervisor-first|tunnel_force_down|tunnel_sup_stop|tunnel_kill_pid' \
            'ensure-tunnel-stops-the-supervisor-first|ensure_tunnel|tunnel_sup_stop|tunnel_start' \
            'tunnel-down-stops-the-supervisor-first|tunnel_down|tunnel_sup_stop|-O exit'; do
    name="${spec%%|*}"; rest="${spec#*|}"
    fn="${rest%%|*}"; rest="${rest#*|}"; a="${rest%%|*}"; b="${rest#*|}"
    body="$(run_checker fn_body "$fn" "$REPO/cs193v" | sed 's/^[[:space:]]*#.*//')"
    la="$(first_line "$a" "$body")"; lb="$(first_line "$b" "$body")"
    if [ -n "$la" ] && [ -n "$lb" ] && [ "$la" -lt "$lb" ]; then
        pass "supervisor:$name"
    else
        fail "supervisor:$name" "in $fn, '$a' is at line ${la:-<missing>} and '$b' at
${lb:-<missing>}: the supervisor would still be running when the master is touched."
    fi
done

sup_body="$(run_checker fn_body verb_supervise "$REPO/cs193v" | sed 's/^[[:space:]]*#.*//')"
assert_not_contains "supervisor:the-loop-is-not-behind-a-pipe" "| sup_loop" "$sup_body"
assert_contains "supervisor:the-loop-reads-a-substitution" "sup_loop < <(" "$sup_body"

# AND THE WATCHER IS REAPED ON BOTH SIDES OF THE LIFECYCLE. The cascade the comment above describes
# stops at the host: the container-side watcher's writes land in a pipe buffer conmon holds open, so
# the EPIPE that should end it may never arrive. Teardown handles this by stopping the container --
# but --reset-tunnel never calls tunnel_down, so without an explicit reap each reset would strand one
# watcher and start another beside it. Measured: four accumulated across one testing session.
for f in tunnel_sup_start tunnel_sup_stop; do
    assert_contains "supervisor:$f-reaps-the-watcher" \
                    'pkill -f "cs193v-portwatch --watch"' "$(fn_body $f "$REPO/cs193v")"
done

# The tunnel goes down BEFORE the container, always. remove_container documents why in full:
# an ssh client outliving its container holds every forwarded host port against a dead pipe, so the
# next tunnel can bind none of them. Asserted as an ORDER, because both lines being present
# in the wrong sequence is the bug.
assert_contains "launcher:teardown-drops-the-tunnel" "tunnel_down" "$teardown_body"
assert_contains "launcher:teardown-stops-the-container" "stop -t" "$teardown_body"
td_grep() { printf '%s\n' "$teardown_body" | grep -nE "$1" | head -1 | cut -d: -f1; }
ln_tun="$(td_grep 'tunnel_down')"; ln_stop="$(td_grep 'stop -t')"
if [ -n "$ln_tun" ] && [ -n "$ln_stop" ] && [ "$ln_tun" -lt "$ln_stop" ]; then
    pass "launcher:teardown-drops-the-tunnel-before-the-container"
else
    fail "launcher:teardown-drops-the-tunnel-before-the-container" \
         "want tunnel_down before the stop; got tunnel_down=$ln_tun stop=$ln_stop"
fi
# Reuse pm/pmq rather than a fourth hand-rolled timeout, and bound podman's OWN grace period:
# entrypoint.sh traps TERM and exits immediately, so `stop`'s default -t 10 spends seven
# seconds of headroom on a process that exits in milliseconds. -i keeps --stop idempotent.
assert_match "launcher:teardown-bounds-podmans-own-grace" 'stop -t [0-9]' "$teardown_body"
# HUP runs the handler and EXIT then runs it again, so without a guard the student gets two
# "stopping" lines for one stop.
assert_contains "launcher:teardown-runs-once" "TEARDOWN_DONE" "$guard_body"

# ─── the clean exit says one thing, once (#220) ────────────────────────────────
# Leaving used to print five rows from three writers: tmux's own [exited], cs193v-goodbye's
# padded farewell from inside the container, and this launcher's "stopping" line. The student
# watched them arrive one at a time. Now the clean-exit path erases tmux's line and prints one
# line that gains " done." when the teardown finishes; every OTHER path keeps the old wording.
#
# COMMENTS STRIPPED, for the reason the ensure_tunnel check above states: the prose in this
# region names both SESSION_LEFT and stop_container, so a search of the raw body finds a comment
# and reports the wrong answer.
guard_code="$(printf '%s\n' "$guard_body" | sed 's/^[[:space:]]*#.*//')"

# DECLARED AT TOP LEVEL, and this is not a style rule. `set -u` is on, and shell_teardown reads
# this flag on paths that never ran open_shell's assignment -- the no-tty refusal and the lost
# claim both call it directly, before the trap exists. An unbound read there is fatal BEFORE
# stop_container, which leaves a container up with nothing attached: the one thing #41 exists to
# prevent. Counted rather than merely found, the way the podman floor is (#221), so a second
# declaration cannot drift away from the first.
assert_eq "teardown:the-clean-exit-flag-is-declared-once" "1" \
          "$(grep -c '^SESSION_LEFT=' "$REPO/cs193v")"

# ONE STOP, NOT ONE PER ARM. The clean exit and the signal paths print different things, which
# invites an `if` with a stop in each branch -- and that shape is one edit away from an arm that
# prints and leaves the container running. Counted, so the invitation stays declined.
assert_eq "teardown:the-container-is-stopped-exactly-once" "1" \
          "$(printf '%s\n' "$guard_code" | grep -c 'stop_container')"
# A FLAG, NOT A MESSAGE KEY, and 20-messages.sh is why: it reconciles this file against
# `grep 'msg +KEY'`, so a key reached through a variable makes status.stopping an orphan and
# reddens keys:no-orphans for a line still printed on four paths. Measured: it did.
assert_contains "teardown:the-clean-exit-suppresses-the-old-line" "--quiet" "$guard_code"
# THE LAST STATEMENT, not "a return 0 appears somewhere". The once-guard's own
# `[ -n "$TEARDOWN_DONE" ] && return 0` is the first line of this body, so a search of the whole
# function passes no matter how it ends -- which is a test that cannot fail. What matters is the
# TAIL: the new last command is a test that comes out false on every signal path, and this
# function is both a signal handler and the EXIT trap, where bash can read a non-zero status back
# as the script's own. The body used to end in stop_container, which returns 0 unconditionally.
assert_eq "teardown:the-handler-returns-success" "return 0" \
          "$(printf '%s\n' "$guard_code" | grep -vE '^[[:space:]]*$' | grep -v '^}' \
             | tail -1 | sed 's/^[[:space:]]*//')"
# ...BUT A SIGNAL'S CALL NEVER REACHES IT (#449). The arm that starts the teardown ends the process
# with its signal's status; one that returned resumed the script, which ran `podman exec -it` into
# the container it had just stopped. Both handlers end through the one helper.
ri_code="$(fn_code rebuild_interrupted "$REPO/cs193v" | grep -vE '^[[:space:]]*$')"
assert_contains "teardown:ends-with-the-signals-status" '[ -n "${1:-}" ] && exit_for_signal "$1"' "$guard_code"
assert_contains "rebuild:ends-with-the-signals-status" 'exit_for_signal "${1:-130}"' "$ri_code"
# AND THE HELPER RE-RAISES A Ctrl-C AND THEN EXITS, its whole body compared: with the kill as its last
# command, or followed only by a `return`, bash 3.2 sits on the self-sent SIGINT until whatever it
# interrupted -- the warnings prompt's `read` -- returns. Measured, and only bash 3.2 shows it, so the
# shim tier's ^C case cannot hold this on a Linux run; this line can.
fn_lines() { fn_code "$1" "$REPO/cs193v" | grep -vE "^[[:space:]]*\$|^$1\\(\\) \\{|^\\}\$" | sed 's/^[[:space:]]*//'; }
assert_eq "exit:re-raises-a-ctrl-c-and-then-exits" '[ "$1" = 130 ] && { trap - EXIT INT; kill -s INT $$; }
exit "$1"' "$(fn_lines exit_for_signal)"
# AND NOTHING CAN KILL ONE HALFWAY (#512, #566): the shield ignores every signal with an arm, and PIPE
# (#565), and detaches what is started after it. A window closing HUPs the whole foreground group,
# which held every podman call run_timeout started; Linux podman re-arms the keys' signals for itself.
assert_eq "shield:ignores-every-armed-signal-and-detaches" "trap '' INT TERM HUP QUIT PIPE
RT_DETACH=1" "$(fn_lines shield_from_signals)"
# ...AS THE FIRST THING EACH HANDLER DOES, before anything that starts a child: a child takes its
# disposition from the moment it is started. shell_teardown's first statement past its once-guard;
# rebuild_interrupted's first of all.
assert_eq "teardown:shields-before-any-work" "shield_from_signals" \
          "$(printf '%s\n' "$guard_code" | grep -vE '^[[:space:]]*$' \
             | awk 'f { sub(/^[[:space:]]+/, ""); print; exit }
                    /\[ -n "\$TEARDOWN_DONE" \] && return 0/ { f = 1 }')"
assert_eq "rebuild:shields-before-any-work" "shield_from_signals" \
          "$(printf '%s\n' "$ri_code" | sed -n '2p' | sed 's/^[[:space:]]*//')"
# AND IT KILLS THE CALL IT INTERRUPTED BEFORE ANYTHING ELSE (#449): the arm ends the process from
# inside that call, so nothing else would. Before transient_cleanup, whose rt_cleanup removes the
# record of what to kill.
assert_before "teardown:kills-the-interrupted-call-first" "$guard_code" rt_kill_inflight transient_cleanup

# AND THE LAUNCHER'S OWN EXIT DOES THE SAME FOR PREFLIGHT (#495 review): a Ctrl-C during the VM wait
# or a probe ends the launcher before any arm exists, inside a run_timeout. Gated on a flag that only
# preflight holds -- preflight is a wrapper that sets it, runs preflight_checks and clears it --
# because this trap ends every other path before the arms too, and those were never measured. Pinned
# in each part, since each is a one-line edit away from a kill that is never armed or never disarmed.
le_code="$(fn_code launcher_exit "$REPO/cs193v")"
assert_before "teardown:the-launchers-exit-kills-before-it-cleans" "$le_code" \
              '[ -n "$KILL_INFLIGHT_AT_EXIT" ] && rt_kill_inflight' transient_cleanup
assert_eq "teardown:the-launchers-exit-is-the-top-level-trap" "1" \
          "$(grep -cx 'trap launcher_exit EXIT' "$REPO/cs193v")"
# THE WHOLE OF preflight IS THE WRAPPER, so no early return inside the checks can leave it armed.
assert_eq "teardown:preflight-is-only-the-armed-checks" "KILL_INFLIGHT_AT_EXIT=1
preflight_checks \"\$@\"
KILL_INFLIGHT_AT_EXIT=''" \
          "$(fn_code preflight "$REPO/cs193v" | grep -v '^[[:space:]]*$' | sed '1d;$d' | sed 's/^[[:space:]]*//')"

# THE ERASE COMES AFTER THE ATTACH, because it erases something the attach produced. Ordered
# rather than merely present: both lines in the wrong sequence would wipe a row of the student's
# own terminal before tmux had drawn anything on it.
erase_at="$(line_of 'line_erase_above')"
if [ -n "$att_at" ] && [ -n "$erase_at" ] && [ "$att_at" -lt "$erase_at" ]; then
    pass "exit:the-erase-comes-after-the-attach"
else
    fail "exit:the-erase-comes-after-the-attach" \
         "want the attach before the erase; got attach=$att_at erase=$erase_at"
fi

# AND NOTHING PRINTS BETWEEN tmux's LAST LINE AND PODMAN'S EXIT. This is what makes the erase's
# hard-coded depth of one row legitimate: [exited] is the last thing on the pty, so one row up is
# the row to wipe. Re-add anything here -- the goodbye that used to live at the end of do_attach,
# a stray echo -- and the launcher erases that instead, leaving tmux's line on screen.
#
# `fail` is deliberately NOT in this list. It exits 1, so the launcher never erases behind a
# fault box, and the box's own printfs are inside that function rather than here.
attach_src="$(run_checker fn_body do_attach "$PRIVATE/files/cs193v-shell")"
attach_tail="$(died_in "$attach_src"; printf '%s\n' "$attach_src" | sed 's/^[[:space:]]*#.*//' \
               | sed -n '/tm attach-session/,$p' | sed 1d)"
assert_ne "exit:the-attach-tail-was-really-found" "" "$attach_tail"
assert_eq "exit:the-attach-says-nothing-after-tmux" "" \
          "$(died_in "$attach_tail"; printf '%s\n' "$attach_tail" \
             | grep -nE 'printf|echo|cs193v-goodbye')"
# AND IT STATES ITS EXIT STATUS, which the assertion above quietly made necessary. With nothing
# printing at the end of do_attach, its last command became `rm -f "$errfile"` -- and $errfile is
# /dev/null whenever mktemp failed, which a full or unwritable TMPDIR really does (#76). `rm -f
# /dev/null` as student cannot succeed, so a flawless session would exit 1, the launcher would
# read a failed attach, and the student would get the fault box and the old wording. THE LAST
# STATEMENT, not "a return 0 somewhere", for the same reason as shell_teardown's.
assert_eq "exit:the-attach-states-its-exit-status" "return 0" \
          "$(printf '%s\n' "$attach_tail" | grep -vE '^[[:space:]]*$' | grep -v '^}' \
             | tail -1 | sed 's/^[[:space:]]*//')"

# One session at a time. The refusal is the whole student-facing contract of #41, and its
# message has to name the way out or a force-quit strands somebody.
assert_contains "launcher:refuses-a-second-session" "err.session-in-use" "$launcher_src"
assert_contains "messages:refusal-exists" "[[err.session-in-use]]" "$(cat "$PRIVATE/messages.txt")"
# messages:refusal-names-the-way-out AND messages:refusal-admits-it-may-be-a-crash WERE HERE,
# reading err.session-in-use out of the catalogue and requiring it to contain "--stop" and
# "crash". They are the purest form of the thing this sweep removes: an assertion that dictates
# the wording of a student-facing message, so that improving the message is what breaks the
# build. What survives is the pair above -- the launcher reaches for the key, and the key exists
# -- which is the part that is about the code.
assert_contains "launcher:has-a-stop-verb" "--stop)" "$launcher_src"

# Every verb that would disturb a live session refuses first, pointing at the same --stop, so
# there is ONE way to deal with "the container is busy" rather than one per verb.
#
# ONE VERB TO CHECK, so this is unrolled rather than a loop (shellcheck SC2043). IF A SECOND
# CONTAINER-CREATING VERB IS EVER ADDED it needs its own line here: the assert_not_contains
# below is only meaningful while at least one positive assertion names this helper.
assert_contains "launcher:verb_rebuild-refuses-while-a-session-is-live" \
                "refuse_if_session_live" "$(fn_body verb_rebuild "$REPO/cs193v")"
# THE WHOLE ARM, not one line of it. The bare launch's statements are spread over several lines --
# it announces itself before the first probe (issue #57) and reflowing that was enough to make a
# line-scoped match fail while the invariant it exists for was untouched. Extracted from `'')` to
# its `;;`, so an empty extraction fails this rather than passing it vacuously.
bare_arm="$(sed -n "/^    '')/,/;;/p" "$REPO/cs193v")"
assert_contains "launcher:bare-launch-refuses-while-a-session-is-live" \
                "refuse_if_session_live" "$bare_arm"
# And it says so BEFORE any of them. 30-launcher-shim.sh pins the order in the output; this pins
# that the arm is where the announcement lives, so no verb inherits it and none of the checks
# above it can run first.
assert_contains "launcher:bare-launch-announces-itself" "status.entering" "$bare_arm"

# --reset-tunnel MUST NOT refuse. Its entire purpose is fixing the tunnel WHILE a session is
# live, and require_tunnel in lib/assert.sh calls it for exactly that reason, so wiring the
# refusal into it would break the one verb students are told to reach for.
#
# THE POSITIVES ABOVE ARE WHAT KEEP THIS FROM GOING VACUOUS, and that is not a hypothetical
# worry: an assert_not_contains for a name that exists nowhere passes forever and tests
# nothing, which is exactly how #34's self-matching pgrep made this suite green whatever
# happened. Rename the helper and the loop above fails loudly rather than this quietly.
assert_not_contains "launcher:reset-tunnel-is-exempt-from-the-refusal" \
                    "refuse_if_session_live" "$(run_checker fn_body verb_reset_tunnel "$REPO/cs193v")"

# ─── podman that is installed but not on PATH: issue #121 ──────────────────────
#
# The launcher repairs its own PATH when podman is installed somewhere PATH does not name,
# which on macOS is the ordinary state of the terminal the installer ran in -- the .pkg
# announces /opt/podman/bin only in /etc/paths.d, and nothing reads that but path_helper,
# from /etc/zprofile, at login. These lints pin the four properties of that repair that a
# behavioural test cannot see, and the two that it would only see on a Mac.
probe_body="$(run_checker fn_body ensure_podman_path "$PRIVATE/files/cs193v-ui.sh")"
# THE GUARD FOR EVERYTHING BELOW. fn_body anchors on /^name() {/, so a rename or a reflow
# yields an EMPTY body -- and every assert_contains against an empty string fails while every
# assert_not_contains passes, which is half a suite going quietly vacuous.
assert_ne "probe:the-probe-is-extractable" "" "$probe_body"

assert_eq "probe:ui-declares-the-package-id-once" "1" \
          "$(grep -c '^PODMAN_PKG_ID=' "$PRIVATE/files/cs193v-ui.sh")"
assert_eq "probe:ui-declares-the-marker-once" "1" \
          "$(grep -c '^PODMAN_PATH_ADDED=' "$PRIVATE/files/cs193v-ui.sh")"

# A NO-OP ON A HEALTHY MACHINE, and this is the line that makes it one: without it every
# launch on every platform pays three forks and a pkgutil to rediscover what PATH already
# knew. It is also what makes "append" safe -- see below.
assert_contains "probe:it-only-fires-when-podman-is-missing" \
                'command -v podman >/dev/null 2>&1 && return 0' "$probe_body"
# MACOS ONLY, IN THE BODY. pkgutil on a Linux box is an unrelated tool, and the launcher is
# cross-platform; gating inside the function is one guarantee where gating at each of the two
# call sites would be two chances to get it wrong. 30-launcher-shim.sh drives the Linux case.
assert_contains "probe:it-is-macos-only" \
                '[ "$(platform)" = macos ] || return 1' "$probe_body"
# APPENDED, NOT PREPENDED. The guard above means podman is absent from PATH entirely, so
# prepending could not shadow a podman -- but it WOULD put a directory ahead of the student's
# own PATH for every other name the launcher runs. Appended, the only lookup whose answer
# changes is `podman`.
assert_contains "probe:it-appends-rather-than-prepends" \
                'export PATH="$PATH:$d"' "$probe_body"
# AND THE ASSERTION ABOVE IS WHAT KEEPS THIS ONE HONEST -- an assert_not_contains for a
# spelling that appears nowhere passes forever. See reset-tunnel-is-exempt above.
assert_not_contains "probe:it-does-not-prepend" '$d:$PATH' "$probe_body"

# BOTH PROBERS REPAIR, and neither inherits the other's repair: verb_doctor deliberately does
# not call preflight, because its job is reporting on a machine preflight would refuse.
preflight_body="$(fn_body preflight_checks "$REPO/cs193v")"
doctor_body="$(fn_body verb_doctor "$REPO/cs193v")"
assert_ne "probe:preflight-is-extractable" "" "$preflight_body"
assert_ne "probe:doctor-is-extractable"    "" "$doctor_body"
assert_contains "probe:preflight-repairs-the-path" "ensure_podman_path" "$preflight_body"
assert_contains "probe:doctor-repairs-the-path"    "ensure_podman_path" "$doctor_body"
# BEFORE IT REFUSES, not after. Asserted as an ordering rather than a presence, because a
# repair that ran after the die is a repair that never runs.
assert_eq "probe:preflight-repairs-before-it-refuses" "yes" \
          "$(printf '%s\n' "$preflight_body" \
             | awk '/ensure_podman_path/{p=NR} /err\.no-podman/{d=NR}
                    END{print (p && d && p < d) ? "yes" : "no"}')"

# EXACTLY TWO CALLERS, AND THIS IS THE TRIPWIRE. The whole of issue #121 was one prober with
# no repair; the shape that brings it back is a THIRD prober added later whose author did not
# know to repair first. Comments blanked, so the reasoning above -- which names the function
# repeatedly -- does not count as a call.
probe_code="$(sed 's/^[[:space:]]*#.*//' "$REPO/cs193v")"
# AND THE DECIDING SITES NOW SPAN TWO FILES, since ensure_podman_path moved into the shared
# presentation layer. The invariant is the TOTAL, not either file's share: a fifth place that
# decides podman is absent is issue #121 again wherever it is written, so the count covers both.
probe_code_all="$(sed 's/^[[:space:]]*#.*//' "$REPO/cs193v" "$PRIVATE/files/cs193v-ui.sh")"
assert_eq "probe:exactly-two-callers" "2" \
          "$(printf '%s\n' "$probe_code" | grep -c '^ *ensure_podman_path$')"
# And exactly four places TEST for podman: the probe's own guard, preflight, and doctor's two
# branches. A fifth is a new place that decides podman is absent, and every such place has to
# sit after a repair or it is #121 again.
#
# `>/dev/null` IS THE DISCRIMINATOR, and it is doing real work rather than tightening a grep:
# doctor also uses `$(command -v podman)` twice to REPORT which podman it resolved, and those
# are values rather than decisions. A bare count of `command -v podman` conflates the two and
# would have to be bumped every time the report gains a line.
assert_eq "probe:podman-is-tested-in-exactly-four-places" "4" \
          "$(printf '%s\n' "$probe_code_all" | grep -c 'command -v podman >/dev/null')"

# NOT AT DISPATCH, and not in any --dev- verb. The repair exports PATH, and a pre-dispatch
# call would export it into every child of every verb including the long-lived
# --dev-supervise. The four below are the verbs the unit tier drives on a machine with no
# podman at all; keeping the repair out of them keeps that promise literally true.
dispatch_arm="$(run_checker sed -n '/^case "${1:-}" in/,/^esac/p' "$REPO/cs193v")"
assert_ne "probe:the-dispatch-case-is-extractable" "" "$dispatch_arm"
assert_not_contains "probe:dispatch-does-not-repair" "ensure_podman_path" "$dispatch_arm"
for v in verb_dev_args verb_dev_tunnel verb_dev_steps verb_print_command; do
    assert_ne           "probe:$v-is-extractable" "" "$(fn_body $v "$REPO/cs193v")"
    assert_not_contains "probe:$v-does-not-repair" \
                        "ensure_podman_path" "$(run_checker fn_body $v "$REPO/cs193v")"
done

# RETIRED WITH #221, not weakened. These insisted the installer carried its OWN copy of
# PODMAN_PKG_ID and of the probe, so a launcher-only fix could not pass. There is one copy now,
# in files/cs193v-ui.sh, which course-install.sh and cs193v both source -- so "both have one"
# is not a claim that can be made or broken any more. What replaced them is above:
# probe:ui-declares-the-package-id-once and probe:the-probe-is-extractable read the shared file,
# and probe:podman-is-tested-in-exactly-four-places counts across both consumers.

# ─── the installer's student-facing text lives in one place ────────────────────
# ISSUE #116. Every word course-install.sh prints comes from THE TEXT STUDENTS SEE at the foot
# of the file, reached by `txt <key>`, so the wording can be re-tuned without reading a line of
# logic -- the arrangement install-cs193v-windows.cmd already has, where its ten refusals are
# echo-only blocks in one tail section. These are the lints that keep it true.
#
# WHY IT NEEDS A LINT AT ALL: the file's own banner has claimed "the wording lives here,
# gathered in one place" since long before it was true, and ~110 call sites quietly disagreed
# with it. A banner is a promise; this is the part that keeps it.
#
# THE CATALOGUE IS A FILE NOW, so two of these lints are gone rather than adjusted.
# text116:the-catalogue-is-declared-once counted `text_catalogue() {` in this script, and
# the-catalogue-body-is-readable / holds-no-shell read the heredoc between its delimiters. There
# is no heredoc: the prose is course-install-messages.txt, the `$`/backtick/backslash rule they
# enforced is moot in a file no shell ever parses, and what replaces them is the reconciliation
# 20-messages.sh does against that file in both directions.
#
# AND THE REGION IS NOW STATED RATHER THAN INHERITED, because the old one was accidentally right.
# The rule was `sed -n '1,/^text_catalogue() {$/p'` -- everything ABOVE the catalogue -- and with
# that address deleted both GNU and BSD sed print to EOF, so the region would have silently become
# the whole file and the assert_ne guarding it could never fail again.
#
# THE WHOLE FILE EXCEPT THE HAND-OVER BLOCK, and that exception is the real rule: this lint says
# "no printf carries a sentence", which is only fair WHERE msg() IS AVAILABLE. The hand-over block
# runs before it is -- it validates the two arguments, points MESSAGES at the catalogue and sources
# cs193v-ui.sh -- so its three refusals (not meant to be run directly, your installer is too old,
# the UI file is unreadable) have no msg() to call and no box() to draw with. Plain printf by
# necessity, exactly as the bootstrap's refusals are.
#
# THOSE THREE WERE UNLINTED UNTIL NOW, which is why this is a new exception and not an old one
# restated: the hand-over block sits BELOW where the catalogue used to be, so the old region never
# reached it. Widening the region is what surfaced them.
#
# THE STRIP IS ASSERTED, because a `sed //d` whose addresses stop matching is a silent no-op --
# it would put those three lines back in the region and redden this lint against correct code.
# BOTH HALVES OF THE INSTALLER, not just the one a student watches (#219). install-utils.sh has
# been able to word its own refusals since #217 -- its header says so -- and it grew the progress
# block's call sites when root_step_packages did, so a caption typed straight into one of those
# would have been prose out of the catalogue's reach in the place a student stares at longest.
# Measured before it was widened: install-utils.sh already satisfied the rule, so this adds
# coverage and no work.
#
# THE START ADDRESS MOVED WITH #232, AND IT IS A LANDMARK RATHER THAN A REFERENCE. It used to be
# `^BOOTSTRAP_PROTOCOL_WANTED=`, which was deleted with the protocol -- and a grep for that name
# would have found this line, but nothing would have told you that the CLOSING address
# `^\. "\$UI"$` is an equally literal dependency on the same block's shape. The good news is that
# this failed loudly rather than silently, because the check below compares LINE COUNTS: a
# `sed //d` whose addresses stop matching is a silent no-op, and that is exactly what it would
# otherwise have become.
#
# `^BOOT_TMP=` IS THE NEW FIRST LINE OF THE BLOCK, and it is unique in the file.
#
# ONE FEWER REFUSAL IN THE REGION NOW. The comment above names three -- not meant to be run
# directly, your installer is too old, the UI file is unreadable -- and the middle one was the
# protocol floor, which #232 deleted.
#
# THE EXCLUSION IS MEASURED ON ITS OWN FILE, THEN THE TWO ARE JOINED. The hand-over block is
# course-install.sh's alone, and the check that the sed really cut it is a LINE COUNT -- so
# appending a second file before that comparison makes the region longer than the file it came
# from and reddens a check about something else entirely. Measured, by doing it.
inst_all="$(sed 's/^[[:space:]]*#.*//' "$PRIVATE/course-install.sh")"
inst_ci="$(printf '%s\n' "$inst_all" | sed '/^BOOT_TMP=/,/^\. "\$UI"$/d')"
assert_ne "text116:the-logic-region-is-readable" "" "$inst_ci"
if [ "$(printf '%s\n' "$inst_all" | grep -c .)" -gt "$(printf '%s\n' "$inst_ci" | grep -c .)" ]
then pass "text116:the-handover-block-was-really-excluded"
else fail "text116:the-handover-block-was-really-excluded" \
          "the sed addresses matched nothing, so the exception is not being applied"; fi
inst_logic="$inst_ci
$(sed 's/^[[:space:]]*#.*//' "$PRIVATE/install-utils.sh")"
# AND THE SECOND HALF REALLY ARRIVED, or widening the rule would be a no-op that reads like
# coverage. Keyed on a name only install-utils.sh has.
assert_contains "text116:the-shared-half-is-in-the-region" "root_step_packages" "$inst_logic"

# THE THREE setup_* NAMES ARE #219's, and they belong here for the reason the other seven do:
# they put a sentence on the screen. A phase caption goes to meter_label, which writes it into a
# state file an animator redraws at 10 Hz -- so a literal there is prose out of the catalogue's
# reach in the one place a student stares at for a minute. Every call site already passes
# "$(msg ...)", which strips to nothing; this is what keeps the next one honest.
#
# THE RULE IS "no letters left once the expansions come out", NOT "the argument starts with $".
# `ok "$PLAT on $(uname -m)"` starts with an expansion and still carried the word "on", and
# `die "$PM_REFRESH failed."` the word "failed" -- a first-character test called both clean.
# Expansions are removed innermost-first so a nested `$(txt ... "$(txt ...)")` collapses whole.
text_hits="$(printf '%s\n' "$inst_logic" | awk '
    function strip(s,   prev) {
        do { prev = s; gsub(/\$\([^()]*\)/, "", s) } while (s != prev)
        do { prev = s; gsub(/\$\{[^{}]*\}/, "", s) } while (s != prev)
        gsub(/\$[A-Za-z_][A-Za-z0-9_]*/, "", s)
        gsub(/\$[0-9*@#?]/, "", s)
        return s
    }
    {
        line = strip($0)
        while (match(line, /(^|[^[:alnum:]_.$-])(step|ok|skip|note|die|need|menu|setup_meter_start|setup_phase|setup_say_phase)[[:space:]]+/)) {
            line = substr(line, RSTART + RLENGTH)
            # Every double-quoted run left on the line after the helper. A clean call site has
            # collapsed to "" by now; a literal still has its words.
            rest = line
            while (match(rest, /"[^"]*"/)) {
                arg = substr(rest, RSTART + 1, RLENGTH - 2)
                if (arg ~ /[A-Za-z]/) { printf "%d: %s\n", NR, $0; break }
                rest = substr(rest, RSTART + RLENGTH)
            }
        }
    }
')"
assert_eq "text116:no-message-helper-is-handed-a-literal" "" "$text_hits"

# THE SAME FOR RAW printf, which is how the consent refusal, the menu hint and die()'s trailer
# used to reach a student.
#
# ONLY THE QUOTED ARGUMENTS ARE READ, not the line, and the test is for A SENTENCE rather than
# for letters. Both narrowings are load-bearing, and the broader forms were tried first:
#   * reading the whole line matched the word `printf` itself, so `printf '\n'` was a hit;
#   * "any five letters" matched `printf 'macos'` and `printf 'unsupported'` -- platform() and
#     distro_family() RETURN VALUES on stdout, which are not prose and must not move.
# Two consecutive words of three or more letters is what actually separates a sentence from a
# format string, a machine token, a terminal escape and the `[boot]\nsystemd=true` this script
# writes into /etc/wsl.conf.
#
# txt() ITSELF IS EXEMPT, and has to be: the one message that cannot come out of the catalogue
# is the one reporting that the catalogue has no such key.
printf_hits="$(printf '%s\n' "$inst_logic" \
    | sed '/^txt() {$/,/^}$/d' \
    | awk '
    function strip(s,   prev) {
        do { prev = s; gsub(/\$\(\([^()]*\)\)/, "", s) } while (s != prev)
        do { prev = s; gsub(/\$\([^()]*\)/, "", s) } while (s != prev)
        do { prev = s; gsub(/\$\{[^{}]*\}/, "", s) } while (s != prev)
        gsub(/\$[A-Za-z_][A-Za-z0-9_]*/, "", s)
        gsub(/%[-0-9.]*[a-zA-Z]/, "", s)
        gsub(/\\./, "", s)
        return s
    }
    /(^|[^[:alnum:]_])printf[[:space:]]/ {
        # STRIPPED WHOLE-LINE FIRST, THEN the quoted runs are read out -- the same order the
        # helper check above uses, and for a reason it hit: `"$(txt k "NAME=$v")"` contains a
        # quote INSIDE its expansion, so a per-argument matcher run first stops at that inner
        # quote and hands `$(txt k ` to the sentence test, which reads as two words.
        rest = strip($0)
        sub(/^.*printf[[:space:]]+/, "", rest)
        while (match(rest, /'"'"'[^'"'"']*'"'"'|"[^"]*"/)) {
            arg = substr(rest, RSTART + 1, RLENGTH - 2)
            if (arg ~ /[A-Za-z][A-Za-z][A-Za-z]+[[:space:]]+[A-Za-z][A-Za-z][A-Za-z]/) {
                printf "%d: %s\n", NR, $0; break
            }
            rest = substr(rest, RSTART + RLENGTH)
        }
    }
')"
assert_eq "text116:no-printf-carries-a-sentence" "" "$printf_hits"

# THE "no shell in the catalogue" RULE RETIRES WITH THE HEREDOC. It existed because the prose
# lived inside `cat <<'CS193V_TEXT'` in a shell script: a `$`, a backtick or a backslash was
# inert only because the delimiter was quoted, and a trap for whoever unquoted it or copied a
# block somewhere that did expand. course-install-messages.txt is never parsed by a shell, so
# there is nothing left to be inert -- and msg() substitutes {{NAME}} and nothing else, which
# 20-messages.sh's placeholder reconciliation is what actually holds.

# The deletions. Each of these strings is the whole of a mechanism that #41 removes, so its
# survival means the old design is still half-wired underneath the new one.
#
# WHOLE-LINE COMMENTS BLANKED FIRST, exactly as the Containerfile ordering checks above do it,
# and for the same reason: both scripts document what they removed, and that prose would match
# these greps and fail forever. NOT `sed 's/#.*//'` -- that also eats inline `#` inside code,
# and every tmux format string here is of the form '#{session_name}', so the broader strip would
# hide a genuinely surviving `#{@cs193v_host_pid}` instead of catching it.
launcher_code="$(run_checker sed 's/^[[:space:]]*#.*//' "$REPO/cs193v")"
shell_code="$(run_checker sed 's/^[[:space:]]*#.*//' "$PRIVATE/files/cs193v-shell")"
assert_not_contains "launcher:no-stale-client-pruning-left" \
                    "prune_stale_tmux_clients" "$launcher_code"
assert_not_contains "launcher:no-client-pid-plumbing-left" "CS193V_CLIENT_PID" "$launcher_code"
assert_not_contains "launcher:no-host-client-liveness-check-left" \
                    "host_client_alive" "$launcher_code"
assert_not_contains "tmux:shell-no-longer-stamps-an-owner" "@cs193v_host_pid" "$shell_code"
assert_not_contains "tmux:shell-no-longer-hunts-for-a-free-session" \
                    "session_attached" "$shell_code"
# Only one client can exist now, so a warning about having six of them can never fire.
assert_not_contains "launcher:no-many-shells-warning-left" "warn.many-shells" "$launcher_code"
assert_not_contains "messages:no-many-shells-string-left" \
                    "[[warn.many-shells]]" "$(run_checker cat "$PRIVATE/messages.txt")"

# The race the state check cannot win on its own. `podman start` is idempotent and reports
# nothing (measured against podman 5.7.0), so two launches that both see `exited` both reach
# cs193v-shell -- and the tmux session name is what breaks the tie, atomically, inside the
# container where it cannot go stale across a stop. Measured: rc=1, "duplicate session: NAME".
assert_contains "tmux:shell-claims-one-fixed-session" "duplicate session" "$shell_src"
# The lost-race exit status is a CONTRACT BETWEEN TWO FILES: cs193v-shell returns it, and the
# launcher turns it into the refusal. Nothing else would notice them drifting apart, and the
# symptom would be a lost race printing cs193v-shell's "this is a fault in the container image,
# not something you did" box -- both wrong and alarming for something a student caused by
# opening a second window.
assert_contains "tmux:shell-defines-the-lost-race-status" "RACE_LOST_STATUS=3" "$shell_src"
assert_contains "launcher:agrees-on-the-lost-race-status" "RACE_LOST_STATUS=3" "$launcher_src"
# The tab-label hook arms itself once per prompt so that only the command the student typed
# can relabel. On Ubuntu 26.04 systemd's own PROMPT_COMMAND entry runs after ours and used
# to spend that arming flag, which disabled EVERY label silently -- the fallback looks
# exactly like having no hook at all. See ERRORS.md D0.
assert_contains "tmux:tabname-ignores-other-prompt-command-entries" 'PROMPT_COMMAND[@]' \
                "$(cat "$PRIVATE/files/tmux/tabname.bash")"

# Since 23.04 the Ubuntu base image ships its own `ubuntu` user at uid AND gid 1000, so a
# bare `groupadd -g 1000` exits 4 with "GID '1000' already exists" and aborts the build.
# That is what stopped this image from ever building. The layer must clear 1000 first.
assert_ok  "containerfile:handles-base-image-uid-1000" \
           grep -q 'getent passwd 1000' "$PRIVATE/Containerfile"
assert_ok  "containerfile:handles-base-image-gid-1000" \
           grep -q 'getent group 1000' "$PRIVATE/Containerfile"
assert_ok  "containerfile:asserts-student-ids-at-build-time" \
           grep -q 'id -u student' "$PRIVATE/Containerfile"

# GIT_EDITOR must stay unset: git resolves GIT_EDITOR -> core.editor -> VISUAL -> EDITOR
# -> vi, and /usr/bin/vi is vim.tiny, which strands a novice on `git commit` with no -m.
env_block="$(sed -n '/^ENV /,/^$/p' "$PRIVATE/Containerfile")"
for v in LANG EDITOR VISUAL PAGER LESS BROWSER; do
    assert_contains "containerfile:env-has-$v" "$v=" "$env_block"
done
assert_not_contains "containerfile:no-GIT_EDITOR" "GIT_EDITOR" \
                    "$(run_checker sed 's/#.*//' "$PRIVATE/Containerfile")"
# HOST and FLASK_RUN_HOST are gone with the bind-0.0.0.0 rule, and must stay gone: with the
# tunnel reaching the container's loopback there is nothing for them to nudge, so all they
# could do is silently change what a student's server binds to for a reason that no longer
# exists. Comments are stripped first, or the Containerfile's own explanation of the removal
# matches itself and this passes while the ENV line is back. ONE sed, through run_checker (#476):
# a second stage keeping only the ENV block would drop both the failed read and its marker.
env_live="$(run_checker sed -n -e 's/#.*//' -e '/^ENV /,/^$/p' "$PRIVATE/Containerfile")"
for v in HOST FLASK_RUN_HOST; do
    assert_not_contains "containerfile:no-$v-env" "$v=" "$env_live"
done

# PIPX_HOME/PIPX_BIN_DIR must be inline on the RUN, never ENV: as ENV they persist into
# the runtime and point a student's own `pipx install` at root-owned /usr/local.
assert_not_match "containerfile:pipx-vars-not-ENV" '^ENV.*PIPX' "$(run_checker cat "$PRIVATE/Containerfile")"

# PIP_BREAK_SYSTEM_PACKAGES is the exact mirror of that rule, and the reason is the same one read
# the other way round: the pipx variables must not reach the student's shell, and this one is
# useless unless it does. Without it in the ENV, `pip3 install X` and even `pip3 install --user X`
# fail with externally-managed-environment, and #44's whole complaint comes back. Comments are
# stripped first, or the Containerfile's own explanation of the variable satisfies this while the
# ENV entry itself is gone.
assert_contains "containerfile:pip-guard-is-ENV" "PIP_BREAK_SYSTEM_PACKAGES=" "$env_live"
# And it must NOT have been done by deleting Ubuntu's marker file instead: that is the same thing
# to pip, but `apt reinstall libpython3.14-stdlib` restores the file, so a stdlib security update
# mid-quarter would silently re-break pip. Verified, not assumed.
assert_not_contains "containerfile:pep668-marker-not-deleted" "EXTERNALLY-MANAGED" \
                    "$(run_checker sed 's/#.*//' "$PRIVATE/Containerfile")"

assert_ok  "containerfile:runs-as-student" grep -qx 'USER student' "$PRIVATE/Containerfile"

# The bind mount lands at ~/projects, INSIDE $HOME alongside the credential volumes.
# The target must be pre-created student-owned in the image: podman auto-chowns an empty
# named volume, but a bind mount onto a missing directory gets created root-owned, and then
# nothing the student runs can write to their own work.
assert_ok  "containerfile:precreates-the-projects-mount-student-owned" \
           grep -qE 'install -d -o student -g student .*/home/student/projects' "$PRIVATE/Containerfile"
assert_ok  "containerfile:workdir-is-the-projects-mount" \
           grep -qx 'WORKDIR /home/student/projects' "$PRIVATE/Containerfile"
# The old path must be gone, not merely shadowed — two directories would be worse than one
# wrong one, because the docs would be right about a directory nobody is standing in.
assert_not_contains "containerfile:no-stale-workspaces-path" "/workspaces" \
                    "$(run_checker cat "$PRIVATE/Containerfile")"

# WORKDIR, the launcher's -w and the mount destination must all name the same directory, or
# the student's shell opens somewhere other than their files.
# BOTH SIDES THROUGH A CHECKER (#559): two renamed declarations agreed as "" == "", unguarded.
wd="$(run_checker sed -n 's/^WORKDIR //p' "$PRIVATE/Containerfile")"
wd="$(died_in "$wd"; printf '%s\n' "$wd" | head -1)"
mount_dst="$(run_checker sed -n 's/^MOUNT_DST="\(.*\)"/\1/p' cs193v)"
mount_dst="$(died_in "$mount_dst"; printf '%s\n' "$mount_dst" | head -1)"
assert_eq "launcher:mount-destination-matches-WORKDIR" "$wd" "$mount_dst"
# And where a new tab lands when the tab it came from cannot be followed (#493). A missing line
# reads as a sentence rather than as empty, so two failed extractions cannot agree with each other.
fallback="$(sed -n 's/^_cs193v_fallback=//p' "$PRIVATE/files/tmux/newtab.bash" 2>/dev/null | head -1)"
assert_eq "newtab:fallback-matches-MOUNT_DST" "$mount_dst" \
          "${fallback:-<no _cs193v_fallback= line in newtab.bash>}"
# And the directory xdg-open tells a student is on their own computer too (#609).
assert_eq "xdg-open:projects-matches-MOUNT_DST" "$mount_dst" \
          "$(setting_of PROJECTS "$PRIVATE/files/xdg-open")"
assert_ok "xdg-open:containerfile-installs-it" \
          grep -qE 'files/xdg-open +/usr/local/bin/xdg-open' "$PRIVATE/Containerfile"

# config_hash decides whether an existing container is stale. It must cover the mount
# DESTINATION, not just the source: when this moved from /workspaces to ~/projects, every
# container already on a student machine would otherwise have kept the old mount silently,
# because the destination was a constant baked into build_run_args and never hashed.
assert_contains "launcher:confighash-covers-the-mount-destination" "MOUNT_DST" \
                "$(sed -n '/^config_hash()/,/^}/p' cs193v)"


# ─── container.args invariants ──────────────────────────────────────────────────
# The block at the top of container.args lists these as "never add any of these". Host
# isolation comes from the user namespace, and each of these punches through it.
# THROUGH run_checker (#476): nearly every check below is a negative, so a read that failed and
# left this empty passed them all. A grep below that keeps only some lines passes the marker on
# with died_in.
args_live="$(run_checker sed 's/#.*//' "$REPO/.config/container.args")"
for bad_flag in --privileged --cap-add=SYS_ADMIN --cap-add=SYS_PTRACE --network=host \
                --pid=host --ipc=host --userns=host seccomp=unconfined unmask=ALL \
                label=disable docker.sock podman.sock; do
    assert_not_contains "invariant:no-$bad_flag" "$bad_flag" "$args_live"
done

# Each of these was considered and rejected for a documented reason; re-adding one should
# be a deliberate act that breaks a test, not a quiet edit.
for rejected in --init --pids-limit --cpus --shm-size \
                host-lo-to-ns-lo '-t,auto'; do
    assert_not_contains "rejected:no-$rejected" "$rejected" "$args_live"
done

# --tmpfs IS STILL REJECTED FOR /tmp, AND ALLOWED FOR EXACTLY ONE DIRECTORY (#370): the per-boot
# state directory, with its mode -- container.args "Per-boot state" says why both. A closed set
# rather than a ban, so /tmp itself, a second directory, or this one without mode=1777 is a
# deliberate act that breaks this. $PORTS_STATE_DIR is the directory the watcher writes, asked of
# cs193v-portwatch by lib/assert.sh, so this also proves the mount is where the file goes.
assert_eq "args:the-only-tmpfs-is-the-state-dir" "--tmpfs $PORTS_STATE_DIR:mode=1777,size=1m" \
          "$(printf '%s\n' "$args_live" | grep -e '--tmpfs' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
# The other spelling of the same mount, which the closed set above cannot see.
assert_not_contains "rejected:no-type=tmpfs" "type=tmpfs" "$args_live"

# THE READERS MUST LOOK WHERE THE WATCHER WRITES (#370). If shortlink or doctor drifted, the
# file would be read from somewhere the mount does not cover -- everything keeps working until a
# restart, and the stale-file bug is back. Each haystack is the one line that names the path, and
# never a comment, so a comment cannot stand in for the code.
#
# SHORTLINK NO LONGER NAMES THE PATH AT ALL (#516). It asks the installed watcher, whose --state
# prints the file only if the watcher's own reader accepts it, so the path lives in one place and
# shortlink cannot drift from it. Its code, comments stripped, must name no path under the state
# directory. That the watcher is installed before the build checks shortlink is the build's own
# check: it asks --state and requires its 4.
assert_contains "volatile:shortlink-asks-the-watchers-reader" \
                'PORTWATCH = ("/usr/local/bin/cs193v-portwatch", "--state")' \
                "$(grep -e '^PORTWATCH = ' "$PRIVATE/files/shortlink")"
assert_eq "volatile:shortlink-names-no-state-path" "" \
          "$(lint_grep --strip-comments -F -e "$PORTS_STATE_DIR" -- "$PRIVATE/files/shortlink")"
# DOCTOR TOO (#516): through the watcher's --state, and never by `cat`ing the path, which is how it
# came to report a file --show called unreadable.
assert_contains "volatile:doctor-asks-the-watchers-reader" 'pmv exec "$NAME" cs193v-portwatch --state' \
                "$(printf '%s\n' "$launcher_code" | grep -F -e 'cs193v-portwatch --state')"
assert_eq "volatile:doctor-names-no-state-path" "" \
          "$(died_in "$launcher_code"; printf '%s\n' "$launcher_code" | grep -F -e "$PORTS_STATE_DIR")"
# AND THE NAME SAYS WHAT IT IS. Everything else under /tmp survives a restart; this name is the
# only warning the next person to add a file there gets. The one literal spelling in the suite.
assert_eq "volatile:the-state-dir-is-named-for-what-it-is" "/tmp/cs193v-volatile" "$PORTS_STATE_DIR"

# :Z relabels recursively and can break unrelated host services; the launcher adds :z
# narrowly and only where SELinux is enforcing.
assert_not_match "invariant:no-Z-relabel" ',Z' "$args_live"

assert_contains "args:userns-explicit-uid-gid" "--userns=keep-id:uid=1000,gid=1000" "$args_live"

# NO HOST PATH MAY BE MOUNTED FROM THIS FILE. The three binds the design has are added by the
# LAUNCHER (build_run_args), where they are visible next to the code that computes them; a bind
# added here would be the one place a host path could appear without anybody reading cs193v.
#
# The legitimate lines are `-v NAME:/container/path`, where NAME is a podman VOLUME name --
# so the test is whether the left-hand side looks like a path. Anything starting with /, ~ or .
# is one. `--mount type=bind` is the other spelling and is rejected outright.
#
# 60-container.sh :: mount:binds-are-exactly-the-three-expected asserts the same property from
# the other end, against a live container. This one fails at edit time, before anything is built.
hostmounts="$(died_in "$args_live"; printf '%s\n' "$args_live" \
              | grep -nE '(^|[[:space:]])(-v|--volume)[[:space:]]+[/~.]' || true)"
assert_eq "invariant:no-host-path-is-mounted" "" "$hostmounts"
assert_not_contains "invariant:no-bind-mount-syntax" "type=bind" "$args_live"

# Every volume container.args CREATES must be one `--rebuild --logout` REMOVES. Two lists in two
# files -- the `-v cs193v-NAME:` lines here, and the `for v in ...` inside remove_volumes --
# and a name in one but not the other leaks a volume --logout silently keeps.
#
# This is a grep, which this file otherwise avoids when a behavioural test proves the same
# thing. Nothing here duplicates one. 30-launcher-shim.sh reads the `volume rm` calls
# `--rebuild --logout` makes, which proves the launcher removes the volumes IT KNOWS ABOUT — it
# compares remove_volumes against the suites' own list, never against container.args,
# so a volume added to container.args alone passes it. MANUAL.md §2.4 is the only end-to-end
# check and it is deliberately human, because the honest automated version would delete a
# developer's real logins. That gap is what this grep covers.
args_vols="$(printf '%s\n' "$args_live" \
    | sed -n 's/.*-v cs193v-\([A-Za-z0-9_-]*\):.*/\1/p' | LC_ALL=C sort | do_tr '\n' ' ')"
launcher_vols="$(sed -n 's/^[[:space:]]*for v in \(.*\); do$/\1/p' cs193v \
    | do_tr ' ' '\n' | sed '/^$/d' | LC_ALL=C sort | do_tr '\n' ' ')"
assert_eq "volumes:launcher-removes-every-volume-args-creates" "$args_vols" "$launcher_vols"
assert_contains "args:network-pasta"           "--network=pasta"                    "$args_live"

# ─── load_args pays for content, not for lines  (issue #57) ────────────────────
# container.args is 239 lines of which 228 are a comment or blank, and load_args used to trim
# each one with a `sed` in a command substitution BEFORE testing whether the line held anything:
# 239 forks, ~700ms of the launcher's ~1.8s startup. The order is the whole fix, so it is the
# thing to assert.
#
# 16-args-parse.sh proves the COST behaviourally, by counting sed calls through a shim, which is
# the stronger test. This grep is here for the case that one cannot see: a rewrite that keeps the
# fork count right for today's file while putting the guard somewhere it no longer dominates. The
# order is the invariant; the count is a consequence of it.
#
# Read out of the FUNCTION BODY, not the file, so line numbers cannot drift with edits elsewhere,
# and the patterns are specific enough that the function's own comments — which discuss both the
# guard and the retired `[ -z ]` test — cannot match them.
la_body="$(run_checker awk '/^load_args\(\) \{/ { f = 1 } f { print } f && /^}/ { exit }' cs193v)"
la_guard="$(printf '%s\n' "$la_body" | grep -n 'case "\$line" in \*\[!\[:space:\]\]\*)' | head -1 | cut -d: -f1)"
la_trim="$( printf '%s\n' "$la_body" | grep -n "sed -e 's/\^\[\[:space:\]\]\*//'"      | head -1 | cut -d: -f1)"
assert_ne "load_args:body-was-found"    ""  "$la_body"
assert_ne "load_args:has-content-guard" ""  "$la_guard"
assert_ne "load_args:has-a-trim"        ""  "$la_trim"
if [ -n "$la_guard" ] && [ -n "$la_trim" ]; then
    assert_eq "load_args:guard-precedes-the-trim" "yes" \
        "$([ "$la_guard" -lt "$la_trim" ] && printf yes || printf no)"
fi
# A whitespace test, not an emptiness test: `[ -z "$line" ]` here would skip only the lines that
# are already empty, so indenting that comment block — a reflow, not a semantic edit — would put
# all 239 forks back. 16-args-parse.sh has the case that catches it.
assert_not_match "load_args:guard-is-not-an-emptiness-test" \
    '\[ -z "\$line" \] && continue' "$(printf '%s\n' "$la_body" | sed 's/#.*//')"

# ─── forwarded ports ───────────────────────────────────────────────────────────
# A -p line does not merely duplicate the tunnel, it BREAKS it. Both bind host
# 127.0.0.1:<port>, so whichever loses the race gets EADDRINUSE — and podman wins, because
# the container is created before the tunnel starts, which means re-adding a -p line here
# silently costs the student that port entirely. This is the strongest of the port
# invariants and it replaced the old "every -p must be loopback-prefixed" check: with no -p
# lines at all, the host side is loopback by construction, because the ssh client binds
# 127.0.0.1 itself.
published="$(died_in "$args_live"; printf '%s\n' "$args_live" | grep -E '^\s*-p( |$)' || true)"
assert_eq  "ports:no-p-lines-they-would-break-the-tunnel" "" "$published"

# THE ARGS FILE DECLARES NO PORTS AT ALL, and that is now the invariant rather than a property of
# whatever it declared. There is no list to count, no privileged entry to reject and no AirPlay
# collision to avoid, because nothing here chooses ports: the launcher's supervisor forwards what
# the container turns out to be listening on. ports:count-is-47, its no-privileged-no-airplay
# sibling and ports:codex-login-callback-is-forwarded all went with the list they were about.
#
# WHAT REPLACES THEM IS THE ABSENCE, asserted, because a -e CS193V_PORTS line coming back would
# not fail anything on its own -- nothing reads it -- and would quietly reintroduce the second
# source of truth this change exists to remove. Someone re-adding one is made to come here.
assert_eq "ports:no-port-list-is-declared" "" \
          "$(died_in "$args_live"; printf '%s\n' "$args_live" | grep -E 'CS193V_PORTS' || true)"

# ports:CS193V_PORTS-matches--p-lines is DELETED, not rewritten. It guarded the agreement
# between CS193V_PORTS and a parallel set of -p lines; deriving the forwards from
# CS193V_PORTS makes that disagreement structurally impossible, so there is nothing left to
# assert. Enforcing an invariant by construction beats enforcing it by test.

# ports:CLAUDE.md-matches-CS193V_PORTS is DELETED, and nothing replaces it.
#
# By decision, NOTHING asserts on the CONTENT of the managed CLAUDE.md. Two attempts were made
# and both removed: an equality check against the port list, and a subset check over whatever
# ranges the prose still named. Both punish ordinary rewording — a correct edit that happens
# not to match the pattern fails the suite — and a test that fires on correct changes trains
# people to delete it rather than heed it, which is worse than not having it.
#
# What guards that file instead: it is short enough to read in full, and a human reads it. The
# suite still checks that it EXISTS and is readable in the image (50-image.sh), which is the
# part a machine can judge.

# ─── the tunnel's invariants ───────────────────────────────────────────────────
# Only the ones with NO behavioural equivalent are checked here. Six greps that used to live in
# this section were removed because a real test already proved the same thing, and a grep whose
# only job is to restate what a behavioural test proves is pure brittleness -- it breaks on
# refactors and buys nothing:
#
#   -R / RemoteForward in the launcher, and AllowTcpForwarding local in the config
#       -> 80-launcher-live.sh :: tunnel:remote-forward-is-refused actually attempts a remote
#          forward and asserts it is refused with zero listeners created.
#   PermitOpen 127.0.0.1:*
#       -> tunnel:cannot-proxy-off-box actually forwards to an off-box address and asserts the
#          connection fails. THAT COVER IS CONDITIONAL, and #194 is why it is worth saying so
#          here rather than only there: the curl reads 000 from a port nothing bound exactly as
#          it does from one bound and refused, so it tests PermitOpen only while
#          tunnel:the-off-box-forward-is-bound establishes the bind first. Weaken that assertion
#          and this grep has to come back.
#   ClearAllForwardings
#       -> ports:every-forward-is-on-the-host would find 0 forwards if they had been cleared.
#   remove_container calling tunnel_down
#       -> tunnel:releases-its-ports-when-the-container-dies and tunnel:comes-back-after-a-
#          rebuild cover the consequence, which is what actually matters.
#
# What is left below either has no runtime symptom to test, or is a build-time structural fact.
launcher_live="$(run_checker sed 's/#.*//' "$REPO/cs193v")"
assert_not_contains "tunnel:no-agent-forwarding" "ForwardAgent=yes" "$launcher_live"
# -F none, or the student's own ~/.ssh/config could redirect or decorate the connection. No
# runtime symptom: it only shows up on a machine whose ssh config happens to interfere.
assert_contains "tunnel:ignores-the-users-ssh-config" "-F none" "$launcher_live"
# setsid(1) does not exist on macOS, so backgrounding must go through nohup. The symptom would
# only appear on a Mac, which this suite cannot reach.
assert_contains "tunnel:uses-nohup-not-setsid" "nohup ssh" "$launcher_live"
assert_not_match "tunnel:no-setsid" '(^|[[:space:]])setsid[[:space:]]' "$launcher_live"

sshd_conf="$(run_checker sed 's/^#.*//' "$PRIVATE/files/sshd_config")"
assert_contains "sshd:no-agent-forwarding"        "AllowAgentForwarding no"  "$sshd_conf"
assert_contains "sshd:no-x11"                     "X11Forwarding no"         "$sshd_conf"
assert_contains "sshd:no-passwords"               "PasswordAuthentication no" "$sshd_conf"
assert_contains "sshd:no-root-login"              "PermitRootLogin no"       "$sshd_conf"
# ONE authorized_keys path, not OpenSSH's default pair. A writable authorized_keys2 would let
# the container grant inbound access to itself.
assert_not_contains "sshd:no-second-authorized-keys-file" "authorized_keys2" "$sshd_conf"

# The image must carry the server, pre-create ~/.ssh student-owned, and validate the config at
# build time. ~/.ssh is load-bearing and was measured, not guessed: without it podman creates
# the bind mount's parent as ROOT (verified root:root 0755), which would lock a student out of
# writing their own keys there.
cf="$(cat "$PRIVATE/Containerfile")"
assert_contains "sshd:image-installs-openssh-server" "openssh-server" "$cf"
assert_contains "sshd:image-precreates-dot-ssh" \
                "install -d -o student -g student -m 0700 /home/student/.ssh" "$cf"
assert_contains "sshd:config-is-validated-at-build-time" "sshd -t -f /etc/ssh/cs193v_sshd_config" "$cf"
# A host key baked into the image would be one private key shipped to every student.
assert_match "sshd:build-time-host-key-is-deleted" \
             'rm -f /etc/ssh/cs193v_host_ed25519_key' "$cf"

# ─── the tldr cache must not be able to fail silently  (#9) ────────────────────
# `man` is deliberately absent, so tldr IS the command-line help. The build step that
# populates its cache ended in `|| true`, which means a network hiccup during a CI build
# would ship an image with NO help at all and nothing would report it. The build must fail
# loudly instead.
tldr_layer="$(run_checker sed -n '/tldr --update/p' "$PRIVATE/Containerfile")"
assert_not_contains "tldr:build-does-not-swallow-failure" "|| true" "$tldr_layer"
assert_contains "tldr:build-asserts-the-cache-is-populated" "cache/tldr" \
                "$(sed -n '/tldr --update/,+3p' "$PRIVATE/Containerfile")"

# ─── documented claims must be true  (#11, #12, #14) ───────────────────────────
# A comment that promises behaviour which does not exist is worse than no comment: the next
# person to edit this section will rely on it. container.args claimed `cs193v doctor` warns when
# the port list and the -p lines disagree. verb_doctor never compared them, and there is no list
# to disagree with now -- but the section is still the natural place for someone to write a claim
# about what doctor does, so the guard stays and is retargeted at the section as it now stands.
assert_not_contains "claims:no-phantom-doctor-ports-warning" "doctor" \
                    "$(run_checker sed -n '/─── Environment/,/^# ═══/p' "$REPO/.config/container.args")"

# CONTAINER-DESIGN.md said "macOS and Windows are case-insensitive". On Windows this design
# puts projects/ inside the WSL distro's ext4 home, which IS case-sensitive -- and the doc
# gives that very path a few lines later.
assert_not_contains "claims:windows-not-called-case-insensitive" \
                    "macOS and Windows are case-insensitive" "$(run_checker cat "$PRIVATE/CONTAINER-DESIGN.md")"

# INVERTED BY #41. This used to require the doc to state the Linux measurement that closing a
# window does NOT stop a server. That is no longer the behaviour, so the old promise must be gone
# and the new one present.
#
# Both halves are asserted, and the negative is the one that matters: a doc which added the new
# claim while leaving the old paragraph somewhere else would be actively worse than one that had
# not been updated at all, and nothing else would catch it.
#
# Checked for the DIRECTION of the claim rather than for the topic being mentioned. The old check in
# 70-sighup.sh looked only for the phrase "terminal window" and stayed green through a complete
# reversal of what the doc said about it, which is how a documentation test survives the thing it
# exists to catch.
design_md="$(run_checker cat "$PRIVATE/CONTAINER-DESIGN.md")"
assert_not_contains "claims:no-stale-promise-that-work-survives-a-closed-window" \
                    "does not stop a server" "$design_md"
assert_not_contains "claims:no-stale-promise-of-tabs-coming-back" \
                    "back in the same tabs" "$design_md"
assert_contains "claims:closing-the-window-is-documented-as-stopping-things" \
                "Closing your terminal window stops the container" "$design_md"
# The COST has to be stated, not glossed. An accidental close is unrecoverable where the old design
# handed everything back, and a doc that says only "it stops" undersells what a student loses.
assert_match "claims:the-lost-work-cost-is-stated" 'unsaved' "$design_md"
# ...and the way out of a refusal, since that is the one message a student is guaranteed to hit.
assert_contains "claims:the-stop-verb-is-documented" "cs193v --stop" "$design_md"

# ─── .gitignore ────────────────────────────────────────────────────────────────
# -F, not -x alone: `projects/*` as a BRE is "project" + "s" + zero-or-more "/".
assert_ok  "gitignore:projects-contents" grep -qxF 'projects/*' .gitignore
assert_ok  "gitignore:keeps-gitkeep"     grep -qxF '!projects/.gitkeep' .gitignore
assert_file "gitignore:gitkeep-exists"   "$REPO/projects/.gitkeep"
# The bind-mount target must exist in a fresh clone or the mount creates a root-owned dir.
assert_ok  "gitignore:gitkeep-is-tracked" git -C "$REPO" ls-files --error-unmatch projects/.gitkeep

# The tunnel's PRIVATE KEYS. These are generated per machine precisely so that no keypair is
# shared, and committing one would hand it to every student and every reader of the repo --
# undoing the entire reason the host key is not baked into the image. Asserted by asking git
# itself rather than by grepping .gitignore, so any spelling that actually works passes and
# any that silently does not fails.
#
# NOT TRACKED IS EXIT 1, and only 1 (#520). This was `sh -c "! git ..."`, which turned 128 -- not a
# work tree -- and 127 -- no git -- into a pass, and single-quoted $REPO into a string that a `'`
# in the checkout's path ends.
for f in tunnel-key tunnel-key.pub tunnel-host-key tunnel-host-key.pub tunnel-known-hosts; do
    assert_ok "gitignore:$f-is-ignored" \
              git -C "$REPO" check-ignore -q ".config/$f"
    assert_exit "gitignore:$f-not-tracked" 1 \
                git -C "$REPO" ls-files --error-unmatch ".config/$f"
done

# ─── the icon assets  (#134) ───────────────────────────────────────────────────
# TWO MASTERS AND NOT ONE SCALED, because the platforms do not ask for the same picture. Anything
# before Tahoe renders .icns artwork literally -- no mask -- so the master has to carry the
# squircle and its 100px gutter itself; Tahoe then clips to the squircle and demotes artwork that
# does not already fit it into a grey rounded box. Windows neither masks nor insets, so that same
# gutter would leave a ~13px glyph in a 16px Start Menu row.
#
# NOT UNDER files/, and that is a decision rather than tidiness: build_hash fingerprints the
# Containerfile plus everything `COPY files/` reaches, NAMES INCLUDED, so an icon there would
# offer every student and developer a rebuild each time it changed, and bake host GUI assets into
# a Linux image.
#
# THE GUTTER ITSELF IS CHECKED BY THE GENERATOR AND NOT HERE. Proving it needs a full PNG decode
# -- zlib plus per-line unfiltering over a megapixel -- which is a second or two of real money in
# a tier whose whole point is milliseconds. What is cheap and portable is the IHDR, and a swapped
# or re-exported master changes that first. make-icons.sh refuses bad input at authoring time.
ICONS="$PRIVATE/icons"
assert_file "icons:master-1024"  "$ICONS/src/cs193v-1024.png"
assert_file "icons:master-824"   "$ICONS/src/cs193v-824.png"
assert_file "icons:generator"    "$ICONS/make-icons.sh"
assert_file "icons:icns"         "$ICONS/cs193v.icns"
assert_file "icons:ico"          "$ICONS/cs193v.ico"

# EVERY PARSER BELOW ANSWERS WITH A SENTINEL RATHER THAN THE EMPTY STRING. An unreadable file, a
# truncated header and a python that dies all produce "" otherwise, and "" is the happy answer for
# none of these -- #79's family. assert_eq against a fixed expectation then fails on the sentinel.
png_size() {                          # png_size FILE -> "WxH" | sentinel
    python3 - "$1" <<'PY' 2>/dev/null || printf 'png-read-failed'
import struct, sys
d = open(sys.argv[1], 'rb').read(24)
print('%dx%d' % struct.unpack('>II', d[16:24])
      if d[:8] == b'\x89PNG\r\n\x1a\n' else 'not-a-png')
PY
}
assert_eq "icons:master-1024-is-the-full-canvas"  "1024x1024" "$(png_size "$ICONS/src/cs193v-1024.png")"
assert_eq "icons:master-824-is-the-bare-artwork"  "824x824"   "$(png_size "$ICONS/src/cs193v-824.png")"

# THE SIZES INSIDE THE CONTAINERS, PARSED RATHER THAN TRUSTED. A one-entry .ico holding only a 256
# and a one-entry .icns holding only a 1024 both satisfy "the file is there", and both render
# wrong in the one place they are actually looked at -- a 16px Start Menu row, a Finder list.
ico_sizes="$(python3 - "$ICONS/cs193v.ico" <<'PY' 2>/dev/null || printf 'ico-parse-failed'
import struct, sys
d = open(sys.argv[1], 'rb').read()
res, typ, n = struct.unpack('<HHH', d[:6])
if (res, typ) != (0, 1) or n == 0:
    print('bad-ico'); raise SystemExit
print(' '.join(str(s) for s in sorted({d[6 + i * 16] or 256 for i in range(n)})))
PY
)"
record "icons:ico-sizes" "$ico_sizes"
assert_eq "icons:ico-carries-the-sizes-windows-asks-for" "16 20 24 32 48 64 256" "$ico_sizes"

# ASSERTED AS PIXEL SIZES, NOT AS TYPE CODES. `ic11` and `icp5` are both 32 and iconutil's choice
# between them is its own business; what this file has to guarantee is that every rung macOS asks
# for is present. Mask and table chunks carry no image and are skipped by not being in the map.
icns_sizes="$(python3 - "$ICONS/cs193v.icns" <<'PY' 2>/dev/null || printf 'icns-parse-failed'
import struct, sys
SIZE = {'icp4': 16, 'icp5': 32, 'icp6': 64, 'ic04': 16, 'ic05': 32,
        'ic07': 128, 'ic08': 256, 'ic09': 512, 'ic10': 1024,
        'ic11': 32, 'ic12': 64, 'ic13': 256, 'ic14': 512,
        'is32': 16, 'il32': 32, 'ih32': 48, 'it32': 128}
d = open(sys.argv[1], 'rb').read()
if d[:4] != b'icns':
    print('bad-icns'); raise SystemExit
p, out = 8, set()
while p + 8 <= len(d):
    t = d[p:p + 4].decode('ascii', 'replace')
    ln = struct.unpack('>I', d[p + 4:p + 8])[0]
    if ln < 8:
        break
    if t in SIZE:
        out.add(SIZE[t])
    p += ln
print(' '.join(str(s) for s in sorted(out)) if out else 'no-image-chunks')
PY
)"
record "icons:icns-sizes" "$icns_sizes"
assert_eq "icons:icns-carries-the-sizes-macos-asks-for" "16 32 64 128 256 512 1024" "$icns_sizes"

# MARKED BINARY, which nothing else in this repo has ever needed. Every other tracked file is
# text, so no rule covered these three -- and an unmarked .png is one git may rewrite on checkout
# on a machine with a different core.autocrlf, which corrupts it silently and only where it was
# checked out. Asserted through `git check-attr` rather than by grepping .gitattributes, so any
# spelling that actually works passes and any that silently does not fails.
for iconf in icons/src/cs193v-1024.png icons/src/cs193v-824.png \
             icons/cs193v.icns icons/cs193v.ico; do
    assert_eq "icons:${iconf##*/}-is-marked-binary" "unset" \
              "$(git -C "$REPO" check-attr text -- ".private/$iconf" | sed 's/.*: //')"
done

# ─── Claude Code policy ────────────────────────────────────────────────────────
# ONE SPELLING OF THE PATH, which every check below is handed. Three of them used to build a
# command substitution around `files/claude-code/managed-settings.json` RELATIVE to the repo
# root; #16 moved files/ under .private/ and updated one of the four copies. The suite does not
# run from .private/, so the other three raised FileNotFoundError on every run since c723f6b,
# the substitution yielded the empty string, and each assertion then measured nothing:
# `assert_eq "" ""` passes, and so does `assert_not_contains <needle> ""` -- the vacuous-pass
# trap lib/assert.sh documents for the negative form. Verified with #73's three mutants (a
# Write() deny rule, and each forbidden key added at top level): all three survived.
#
# A FOURTH COPY OF THAT PATH IS WHAT MADE A FOURTH COPY OF THE BUG CHEAP, so there is one.
managed="$PRIVATE/files/claude-code/managed-settings.json"
# The notes are the other file this section reaches for, and they get the same treatment:
# one spelling, handed to whatever needs it.
NOTES="$PRIVATE/files/agent-notes.md"
assert_ok  "claude:managed-settings-is-valid-json" \
           python3 -c 'import json,sys;json.load(open(sys.argv[1]))' "$managed"

# EVERY DERIVED CHECK ANSWERS WITH A SENTINEL WHEN IT IS HAPPY, never with the empty string,
# because the empty string is also what a crashed python3 leaves behind and no assertion can
# tell those two apart. `rules-ok` here is the spelling 50-image.sh's sibling check already
# uses on the same file inside the image; the two now agree rather than nearly agreeing.
#
# THE PATH ARRIVES AS argv, not interpolated into the program text: $PRIVATE is a real
# directory path and a course folder is allowed an apostrophe in it, which would end the
# quoting and turn a policy check into a syntax error.
#
# Write(...) and Glob(...) path rules are accepted and then silently ignored with a
# startup warning. A security control that does nothing is worse than none.
#
# INDEXED, NOT `.get`, AND AN EMPTY LIST IS NOT "ok" -- both halves measured (#79). This read
# `d.get("permissions", {}).get("deny", [])`, so "every rule in the list is well formed" was
# satisfied by there being no list: with `"deny": []` injected -- Claude Code granted unrestricted
# read of every credential store in the image -- this printed `rules-ok` and passed, and so did
# it with `permissions` or `deny` renamed. Indexing turns a missing key into a traceback, which
# the guard idiom on this statement reports; emptiness has to be asked about separately, because
# an empty list is perfectly well formed and means the opposite of what this assertion claims.
bad_rules="$(python3 -c '
import json, sys
rules = json.load(open(sys.argv[1]))["permissions"]["deny"]
bad = [x for x in rules if not x.startswith(("Read(", "Edit("))]
if not rules:
    print("NO-DENY-RULES: the deny list is empty, so this document denies nothing")
else:
    print("BAD:" + ",".join(bad) if bad else "rules-ok")
' "$managed" 2>&1)" || bad_rules="the check itself failed: $bad_rules"
assert_eq  "claude:deny-rules-are-Read-or-Edit-only" "rules-ok" "$bad_rules"

# requiredMinimumVersion/requiredMaximumVersion cause a hard startup exit, which combined
# with a pinned image can manufacture a container that refuses to start at all.
#
# ASKED OF THE DOCUMENT'S KEYS -- not of the permissions subtree, and not of the file's text.
# Both are TOP-LEVEL settings, as the file's own $comment says, so ["permissions"] was the wrong
# subtree even once the path was right: with the key added at top level the check still could not
# see the thing it forbids. And the text cannot be searched instead, because that same $comment
# names both keys in its "NEVER add these" prose -- a grep over the document would fail on the
# very comment that documents the rule. A setting IS a key, so keys are what this reads, walked
# recursively so a nested section cannot hide one, and matched as a whole key rather than as a
# substring.
#
# AND IT SAYS "absent" RATHER THAN SAYING NOTHING. This is the shape the whole group had wrong:
# an assertion whose happy answer is the empty string is an assertion that a crash also
# satisfies, so assert_not_contains is the wrong verb here no matter how good the path is. A
# document with no `permissions` key is reported as not understood rather than as clean, which
# is the one reading under which "I could not find it" can never mean "it is not there".
for forbidden in requiredMinimumVersion requiredMaximumVersion; do
    assert_eq "claude:no-$forbidden" "absent" "$(python3 -c '
import json, sys
def walk(node):
    if isinstance(node, dict):
        for k, v in node.items():
            yield k
            for x in walk(v): yield x
    elif isinstance(node, list):
        for v in node:
            for x in walk(v): yield x
keys = list(walk(json.load(open(sys.argv[1]))))
if "permissions" not in keys:
    print("UNREADABLE: no permissions key, so this document was not understood")
else:
    print("PRESENT as a setting key" if sys.argv[2] in keys else "absent")
' "$managed" "$forbidden")"
done

# THE EXACT KEY SET, at the top and under `permissions`, as codex's policy is pinned (#526). The
# file's $comment keeps a "deliberately ABSENT" list, and a key added later -- an allow rule,
# autoUpdatesChannel -- is the kind of quiet change that list exists to prevent. Two of them would
# be a reversal of #526 in particular: defaultMode outranks the student's ~/.claude/settings.json,
# their one way to make Manual stick, and disableAutoMode takes auto mode away; disableAutoMode is
# documented at either level, which is why both are pinned.
assert_eq "claude:policy-has-exactly-these-keys" "\$comment permissions tui | deny" "$(python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
print(" ".join(sorted(d)), "|", " ".join(sorted(d.get("permissions", {}))))
' "$managed" 2>&1)"

# THE FULLSCREEN RENDERER (#77), and the one env var that makes it safe here.
#
# Claude Code ships two renderers. The classic one draws on the MAIN screen and never asks for
# mouse reporting, so all three terms of tmux's wheel guard -- alternate_on, pane_in_mode,
# mouse_any_flag (the WheelUpPane binding in files/tmux/tmux.conf) -- are false, and the wheel
# scrolls TMUX instead of the agent. Measured in the container against a logged-in session:
# classic gives `alt=0 mouse=0`, `tui: fullscreen` gives `alt=1 mouse=1`.
#
# READ AS A KEY rather than grepped, for exactly the reason the two forbidden keys above are:
# this file's own $comment prose names the value, so a text search would pass on the comment
# that documents the setting.
assert_eq "claude:tui-is-fullscreen" "fullscreen" "$(python3 -c '
import json, sys
print(json.load(open(sys.argv[1])).get("tui", "ABSENT"))
' "$managed")"

# ...AND NO VARIABLE THAT COUNTERMANDS IT (#307). CLAUDE_CODE_DISABLE_MOUSE_CLICKS=1 shipped in
# the ENV block from #77 until #307, on a reading of the escape sequences alone. It does narrow
# the tracking modes -- that half was right -- and it ALSO makes Claude Code's input loop discard
# every LEFT-button event it still receives, so clicking anything inside the agent did nothing at
# all. The comment that used to sit here asserted the opposite, in prose, as measured.
#
# THE BAN IS ON THE FAMILY, NOT ON THE VALUE WE SHIPPED. CLAUDE_CODE_DISABLE_MOUSE is a second
# variable with the same trap and a worse blast radius -- it selects mouse mode "off", which
# takes the WHEEL with it and is #77 back in full -- so a check naming only the one this image
# set would pass while the worse one was in. One substring covers both; do not tidy it into two.
#
# COMMENTS STRIPPED, AND THE ENV BLOCK ONLY, for the reason containerfile:no-HOST-env gives above
# -- read the other way round. The Containerfile's own note now EXPLAINS the removal and names
# the variable, so an un-stripped whole-file grep would match the explanation and report the bug
# as still present.
claude_env_live="$(run_checker sed -n -e 's/#.*//' -e '/^ENV /,/^$/p' "$PRIVATE/Containerfile")"
# THE POSITIVE CONTROL, and it is load-bearing rather than ceremonial: an absence measured
# through a sed that returned nothing is not an absence, it is a silent pass. LANG= is the one
# entry in that block that cannot go away.
assert_contains "claude:the-env-block-is-readable" "LANG=" "$claude_env_live"
assert_not_contains "claude:no-mouse-mode-override-in-the-recipe" \
                    "CLAUDE_CODE_DISABLE_MOUSE" "$claude_env_live"

# COPY-ON-SELECT IS SUPPRESSED SOMEWHERE ELSE, and naming where is what keeps the absence above
# from being a bare absence. The toast the variable used to suppress is real; what changed is the
# lever. `copyOnSelect` is not in Claude Code's settings schema at all -- it is read from the
# GLOBAL CONFIG, ~/.claude.json -- so managed-settings.json cannot carry it and neither can an
# ENV line. files/entrypoint.sh merges it into the volume's copy instead; 50-image.sh drives that
# end to end, and the matrix below drives the helper itself.
assert_ok "claude:the-global-defaults-helper-exists" \
          test -r "$PRIVATE/files/claude-code/global-config-defaults.py"
# COMMENTS STRIPPED HERE TOO, and this one was caught vacuous by hand mutation rather than
# reasoned about: entrypoint.sh's own note names the helper, so pointing the INVOCATION at a
# different file left this green. Same self-match as the Containerfile check above.
entrypoint_live="$(sed 's/#.*//' "$PRIVATE/files/entrypoint.sh")"
assert_contains "entrypoint:merges-the-claude-global-defaults" \
                "python3 /etc/cs193v/claude-global-defaults.py" "$entrypoint_live"
# CONTINUATIONS JOINED FIRST: the install is written across two lines, so a per-line grep
# cannot see the source and the destination together -- and matching the destination alone
# would also be satisfied by the smoke-test lines that merely run the helper.
claude_cf_joined="$(sed -e :a -e '/\\$/N; s/\\\n//; ta' "$PRIVATE/Containerfile")"
assert_contains "containerfile:installs-the-claude-global-defaults" \
                "global-config-defaults.py /etc/cs193v/claude-global-defaults.py" \
                "$(printf '%s' "$claude_cf_joined" | tr -s ' ')"
# READ AS A VALUE, not grepped: the helper's docstring names the key in prose, so a text search
# would pass on the documentation rather than on the default.
assert_eq "claude:global-defaults-are-copyOnSelect-false" '{"copyOnSelect": false}' \
    "$(python3 -c '
import importlib.util, json, sys
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("gcd", sys.argv[1])
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
print(json.dumps(m.DEFAULTS, sort_keys=True))
' "$PRIVATE/files/claude-code/global-config-defaults.py")"

# ─── the global-config merge, driven on the host (#307) ────────────────────────
#
# THE WHOLE MATRIX LIVES HERE rather than in the image tier, and that is a testability
# decision: `merge()` is pure enough to drive from the host in milliseconds, which is what
# makes red-first and hand mutation cheap enough to actually do. 50-image.sh asserts the
# end-to-end wiring; this asserts the behaviour.
#
# WHAT EACH CASE IS FOR, because two of them look like paraphrases and are not:
#   * "a students own choice is left alone" is the ONLY-WHEN-ABSENT invariant. Deleting the
#     filter in the helper -- i.e. forcing the value on every start -- reddens this and
#     nothing else.
#   * "a symlink argument reaches the real file" is the trap the helper's realpath() exists
#     for. ~/.claude.json IS a symlink into a named volume, and rename(2) does not follow a
#     symlink on its destination, so a merge without realpath() REPLACES THE SYMLINK with a
#     regular file in the writable layer: the volume's copy goes stale and the replacement
#     dies at the next --rebuild.
#   * "the original survives a failed write" is the ATOMICITY case, and it has to force the
#     failure MID-WRITE. A read-only directory does not test this -- mkstemp fails there
#     before writing a byte, while a naive open(path,"w") on a writable file in a read-only
#     directory SUCCEEDS. Measured: with the failure injected inside the dump, the helper
#     leaves the file byte-identical and a truncating implementation leaves it as
#     `{\n  "partial": 1,\n  "and then"` -- an unparseable config, which costs the student
#     the project trust state and history that file also holds.
gcd_out="$(python3 "$(dirname -- "$0")/lib/gcd-matrix.py" \
                   "$PRIVATE/files/claude-code/global-config-defaults.py" 2>&1)"
# NON-EMPTY FIRST, same family as syntax:python-files-were-found above: a matrix whose python
# died before its first case prints nothing, and every assert_contains below would then be
# looking for "ok NAME" in an empty string -- which fails loudly, but for the wrong reason and
# with no hint. This names the real one.
if [ -n "$gcd_out" ]; then pass "claude:global-defaults-matrix-ran"
else fail "claude:global-defaults-matrix-ran" 'the merge matrix printed nothing at all'; fi
for gcd_case in absent-key-is-added added-value-is-false \
                a-students-own-choice-is-left-alone a-students-own-choice-is-still-true \
                everything-else-survives the-trust-state-survives \
                an-unparseable-config-is-declined an-unparseable-config-is-byte-identical \
                a-json-array-is-declined \
                the-file-mode-survives-0644 the-file-mode-survives-0600 \
                a-symlink-argument-reaches-the-real-file and-leaves-the-symlink-a-symlink \
                and-the-real-file-got-the-key \
                a-second-run-is-a-byte-identical-no-op \
                a-failure-mid-write-is-declined-not-raised \
                and-the-original-survives-a-failed-write \
                no-temp-file-is-left-behind; do
    assert_contains "claude:merge-$gcd_case" "ok $gcd_case" "$gcd_out"
done

# ONE FILE, TWO TOOLS. The notes are the only real copy: /etc/claude-code/CLAUDE.md is a
# symlink to them, and the entrypoint links ~/.codex/AGENTS.md at them on every start, because
# codex reads a global AGENTS.md only from $CODEX_HOME and that directory is a volume -- a file
# baked inside it would be seeded once on first mount and never refreshed.
assert_file "notes:the-one-real-file-exists" "$NOTES"
assert_ok  "notes:containerfile-links-the-claude-managed-slot" \
           grep -q 'ln -sfn /etc/cs193v/agent-notes.md /etc/claude-code/CLAUDE.md' "$PRIVATE/Containerfile"
assert_ok  "notes:entrypoint-links-the-codex-global-slot" \
           grep -qE 'ln -sfn /etc/cs193v/agent-notes\.md .*\.codex/AGENTS\.md' "$PRIVATE/files/entrypoint.sh"

# An `@word` outside backticks is an IMPORT to Claude Code -- it expands the file at that path
# into context -- and ordinary prose to codex. The notes already say "add `@playwright/test` at
# exactly that version", which is safe only because it is backticked. This is the one thing in a
# shared file that breaks differently for each reader, so it is checked rather than remembered.
at_imports="$(python3 -c "
import re, sys
t = open(sys.argv[1]).read()
t = re.sub(r'\`\`\`.*?\`\`\`', '', t, flags=re.S)
t = re.sub(r'\`[^\`]*\`', '', t)
print(' '.join(re.findall(r'(?:^|\s)(@[A-Za-z0-9._/-]+)', t, flags=re.M)))
" "$NOTES" 2>&1)" || at_imports="the check itself failed: $at_imports"
assert_eq  "notes:no-unbackticked-at-import" "" "$at_imports"

lines="$(wc -l < "$NOTES" | do_tr -d ' ')"
if [ "$lines" -lt 200 ]; then pass "notes:under-200-lines"
else fail "notes:under-200-lines" "$lines lines"; fi

# ─── the notes may not carry a host path, and must name a command that exists (#257) ─────────
# BOTH OF THESE ARE PATH-AND-NAME CHECKS, not prose checks, which is what keeps them on the right
# side of the decision recorded below: every sentence around them can be rewritten freely.
#
# NO HOST PATH LITERAL. Where a student's files are is per-machine -- they choose the course
# folder at install time and may move it afterwards -- so any literal here is wrong for most
# readers, and wrong in the way that costs work: on Windows the WSL path sits one segment from
# the mount with the same /home/student prefix, so an agent that believed it would create a
# directory inside the container, succeed, and lose the copy at the next --rebuild. The answer
# comes from cs193v-platform-messages --hostpath at runtime instead. Anything under /home/student,
# /etc, /tmp or ~ is a CONTAINER path and allowed; an absolute path outside them, or the literal
# \\wsl, is a host path that has been written down.
#
# THE LOOKBEHIND EXCLUDES ~ AND . AS WELL AS \\w AND /, and it did not on the first draft: without
# them `~/projects/lab1` and `./cs193v` matched on their TAILS as `/projects/lab1` and `/cs193v`,
# so the check failed on three container-relative paths it was never meant to see. An absolute
# path is one that starts a word, not one that follows a tilde.
host_paths="$(python3 -c "
import re, sys
t = open(sys.argv[1]).read()
bad = [m for m in re.findall(r'(?<![\\w/~.])/[A-Za-z][A-Za-z0-9._/-]*', t)
       if not m.startswith(('/home/student', '/etc', '/tmp', '/usr', '/proc', '/dev'))]
if '\\\\\\\\wsl' in t or r'\\\\wsl' in t:
    bad.append('a literal UNC path')
print(' '.join(sorted(set(bad))))
" "$NOTES" 2>&1)" || host_paths="the check itself failed: $host_paths"
assert_eq "notes:no-host-path-literals" "" "$host_paths"

# AND EVERY cs193v-* COMMAND THE NOTES NAME IS ONE THE IMAGE INSTALLS. The notes tell the agent to
# run two of these now -- cs193v-portwatch --show for ports and cs193v-platform-messages
# --hostpath for the host folder -- and until #257 nothing checked that either existed. A renamed
# helper would have left the notes sending the agent after a command that is not there, which
# fails silently: the agent reads "command not found" and answers from its own guesses instead.
# THE INSTALL LINE IS THE SOURCE, so this cannot pass by both sides being wrong together.
notes_cmds="$(grep -oE 'cs193v-[a-z-]+' "$NOTES" | LC_ALL=C sort -u)"
notes_missing=''
for nc in $notes_cmds; do
    grep -q "install -m 0755 /tmp/cs193v-files/$nc /usr/local/bin/$nc" "$PRIVATE/Containerfile" \
        || notes_missing="$notes_missing $nc"
done
# NAMED SOMETHING, or the loop above is a loop over nothing and the assertion is vacuous.
assert_ne "notes:name-at-least-one-command" "" "$notes_cmds"
assert_eq "notes:names-an-installed-command" "" "$notes_missing"

# ─── CS193V_HOST_OS is forwarded twice, and both copies must come from platform() (#257) ──────
# The claim exec has carried it since #122 because the TERMINAL can change between launches of a
# container that already exists, and #140 means a tmux server holding the old value can outlive
# the session. build_run_args now carries it too, at create time, because that is the only place
# a value can be written by the same `podman run` as the mount it describes.
#
# TWO INJECTION POINTS FOR ONE FACT IS A DRIFT RISK, and this is what makes it not one: both read
# platform(), so they agree by construction rather than by anyone remembering. Hardcode either
# and a student on one platform gets the other one's instructions, which no other check would
# notice -- the value is a plausible token whichever way it is wrong.
host_os_sites="$(grep -c 'CS193V_HOST_OS=\$(platform)' cs193v || true)"
assert_eq "launcher:both-host-os-sites-read-platform" "2" "$host_os_sites"
# AND NOTHING SPELLS IT ANY OTHER WAY, so the count above cannot be satisfied by two of three.
assert_eq "launcher:no-host-os-is-spelled-any-other-way" "" \
          "$(run_grep -n 'CS193V_HOST_OS=' cs193v | grep -v 'CS193V_HOST_OS=\$(platform)')"

# NOTHING asserts on the PROSE of the notes, or of CONTAINER-DESIGN.md, by decision.
# Assertions forbidding the old bind-0.0.0.0 imperatives lived in both places briefly and were
# removed: a test that matches on what prose SAYS fails whenever the prose is reworded, including
# when it is reworded correctly, and a test that fires on correct changes teaches people to
# delete it rather than heed it.
#
# THE CREDENTIAL PATHS ARE THE ONE EXCEPTION, and the distinction is what keeps that decision
# intact rather than quietly abandoning it. A path is not prose: it is a third copy of a list the
# volume set and the deny rules already hold, and the cross-check below matches the paths alone,
# so every sentence around them can be rewritten freely without touching a test. The port ranges
# stay unasserted for exactly the reason above -- that check existed, twice, and was deleted both
# times.
#
# What replaces them is behaviour. The claim "a loopback-bound server is reachable" is asserted
# against a real server and a real tunnel in 60-container.sh and 80-launcher-live.sh, which
# cannot pass while the docs' advice is wrong in a way that matters.

# ─── Codex managed policy ─────────────────────────────────────────────────────
# /etc/codex/managed_config.toml, the analogue of managed-settings.json next door, and in /etc for
# the same two reasons: ~/.codex is a named volume, so a file placed there by the image is seeded
# once and never refreshed, and the student can edit it.
CODEX_POLICY="$PRIVATE/files/codex/managed_config.toml"
assert_file "codex:managed-config-exists" "$CODEX_POLICY"
# THE PARSE AND THE KEY SET MOVED INTO THE IMAGE TIER, and the move made them stronger rather
# than weaker. They needed `tomllib`, which is python 3.11+, and macOS ships 3.9 -- so on a Mac
# they died with a raw ModuleNotFoundError. The obvious fix, `brew install python@3.13`, is the
# wrong one: it links /opt/homebrew/bin/python3 ahead of /usr/bin, so from then on the PRODUCT
# under test runs a python no student has, which is the same objection that keeps coreutils'
# gnubin off PATH.
#
# 50-image.sh already parsed this file inside the container, where python is modern by
# construction, so the key-set and value assertions joined it there. They now read
# /etc/codex/managed_config.toml -- the INSTALLED copy -- so they cover the Containerfile's
# install step as well as the source. See `codex:policy-*` in 50-image.sh.

assert_ok "codex:containerfile-installs-the-managed-policy" \
          grep -q 'install -m 0644 /tmp/cs193v-files/codex/managed_config.toml /etc/codex/managed_config.toml' \
          "$PRIVATE/Containerfile"

# ─── the credential stores: ONE list, three files ─────────────────────────────
# Every credential store that gets a volume must also get a deny rule, or a login token lands in
# an agent transcript the first time an agent globs the home directory.
#
# THIS LINE IS THE SOURCE for both checks below, so adding a store means editing one line. The
# second check is why that matters: the notes NAME these paths, because "never read credential
# files" gives codex no way to know that ~/.config/gh holds a token rather than ordinary config
# it might legitimately open while helping with `gh`. Naming them makes the notes a THIRD place
# the same paths are written, and this is what stops the three drifting apart.
#
# Codex is denied WHOLESALE, with gh and vercel, rather than at its credential file alone. Its
# location is something OpenAI moves -- `cli_auth_credentials_store` already exists -- so a rule
# naming auth.json would keep passing while protecting nothing; and ~/.codex/history.jsonl is
# every prompt the student has typed to codex. ~/.claude stays file-level because it doubles as
# Claude Code's own config and transcript home, which it legitimately reads.
CRED_STORES=".claude/.credentials.json .config/gh .codex .local/share/com.vercel.cli .config/cloudflare"

# THE RULES, NOT THE DOCUMENT'S TEXT, and this is the hazard the comment above
# claude:no-requiredMinimumVersion warns about, one screen up, unfixed until #79. This was
# `assert_contains "claude:denies-$store" "$store" "$(cat "$managed")"` -- a text search over the
# whole file, and the file's own $comment prose names three of these four paths. Measured: with
# `"deny": []` injected, three of the four passed on the strength of the comment that documents
# the rules, and only com.vercel.cli failed, because the prose happens to say "the Vercel
# directory" rather than the path. Parsed and joined, there is nothing but rules to match against.
deny_rules="$(python3 -c '
import json, sys
print("\n".join(json.load(open(sys.argv[1]))["permissions"]["deny"]))
' "$managed" 2>&1)" || deny_rules="the check itself failed: $deny_rules"

# THE SECTION, NOT THE FILE (#326), for the reason the reverse check below gives: the notes name
# paths elsewhere -- ~/projects, and ~/.codex in the staff comment at the top -- so a search of the
# whole file passed for a store moved out of the section, or left named only in that comment.
# Measured: with ~/.config/gh/ moved to Miscellaneous, or ~/.codex/auth.json deleted from the
# section, 10-static.sh stayed green. ONE PATTERN serves both halves, so they cannot disagree about
# where the section ends, and a missing section says so rather than calling every store unnamed.
#
# THE HEADING AS A WHOLE LINE, ENDING AT ITS OWN LEVEL (#474). `^#+ *Credentials\b` also took
# `## Credentials-free tips` or `#Credentials`, and stopping at any `#` cut the section off at its
# first `###`, hiding every path below it from both halves. Still blind to fenced code: a fenced
# `## Credentials` line is taken for the heading, and a fenced `# comment` ends the section.
CRED_SECTION_RE='^## +Credentials *$(.*?)(?=^#{1,2} |\Z)'
# AND ONE PATTERN FOR A PATH, for the same reason (#474). This was a substring search of the
# section, so `.config/gh` was named by ~/.config/ghostty/ and `.codex` by prose. Both halves now
# see only these tokens; here each is normalised and given a trailing `/`, so a store is named by
# itself or by a path under it and by nothing that merely starts with the same letters.
CRED_PATH_RE='(?:~|/home/student)/[A-Za-z0-9._/-]+'
cred_paths="$(python3 -c '
import re, sys
sec = re.search(sys.argv[2], open(sys.argv[1]).read(), flags=re.S | re.M)
if not sec:
    print("NO-CREDENTIALS-SECTION")
for named in re.findall(sys.argv[3], sec.group(1) if sec else ""):
    print(" " + re.sub(r"^~/", "/home/student/", named).rstrip("/") + "/", end="")
' "$NOTES" "$CRED_SECTION_RE" "$CRED_PATH_RE" 2>&1)" || cred_paths="the check itself failed: $cred_paths"

# EACH RULE AS A WHOLE ENTRY, BOTH TOOLS (#560). This was a substring search for the store over
# every rule joined together, so either rule alone satisfied it -- measured: with the Read rule
# deleted, the one that keeps the token out of Claude's context, this stayed green -- and so would
# a rule for a path that merely contains the store's name (.config/gh in .config/ghostty/**).
# A store is a file or a directory, and the file is the one spelled with an extension: the
# directories are denied wholesale, for the reasons above.
for store in $CRED_STORES; do
    case "$store" in
        *.json) want="//home/student/$store" ;;
        *)      want="//home/student/$store/**" ;;
    esac
    for tool in Read Edit; do
        assert_eq "claude:denies-$tool-of-$store" "$tool($want)" \
            "$(printf '%s\n' "$deny_rules" | grep -xF -- "$tool($want)" || printf 'MISSING from: %s' "$deny_rules")"
    done
    case "$cred_paths" in
        NO-CREDENTIALS-SECTION)
            fail "notes:names-$store" "$NOTES has no Credentials heading to name it under" ;;
        *)  assert_contains "notes:names-$store" " /home/student/$store/" "$cred_paths" ;;
    esac
done

# And the other direction, which is the one a reword cannot break: every path the notes name
# must be COVERED by a deny rule, so the notes cannot promise a protection the rules do not
# implement. A wholesale rule ends in `/**`, so "covered" is a prefix test rather than equality:
# ~/.codex/auth.json is covered by Read(//home/student/.codex/**).
#
# Only the Credentials section is scanned. The notes name ~/projects elsewhere and that is not a
# thing to deny, so scanning every ~/ path in the file would demand a rule for it.
#
# THE THREE FILES SPELL THE SAME PATH THREE WAYS -- `~/...` in the notes, `//home/student/...` in
# the rules, `/home/student/...` in container.args -- so everything is normalised to a leading
# /home/student before it is compared.
#
# AND THE SCAN TAKES TWO OF THOSE SPELLINGS, not one, because the normalisation above happens
# AFTER the regex has already chosen what to look at (#263). Written `~/` only, rewording the
# section to absolute paths -- same paths, same meaning, same protection claimed -- emptied the
# loop and left this passing having compared nothing. Measured: with an UNCOVERED
# /home/student/.ssh/id_ed25519 named in the section, the whole static tier stayed green.
#
# SO THE EMPTY LOOP ANSWERS WITH A SENTINEL, which is the half that stops this recurring: there
# was a guard for the section going missing and none for it being present and holding no paths,
# and any future narrowing of the pattern would go quiet the same way. Same shape as
# NO-DENY-RULES above, and this file's rule at claude:deny-rules-are-Read-or-Edit-only.
uncovered="$(python3 -c "
import json, re, sys
rules = []
for r in json.load(open(sys.argv[1]))['permissions']['deny']:
    m = re.match(r'(?:Read|Edit)\((.*)\)\$', r)
    if m:
        rules.append(re.sub(r'^/+', '/', m.group(1)))
text = open(sys.argv[2]).read()
sec = re.search(sys.argv[3], text, flags=re.S | re.M)
found = re.findall(sys.argv[4], sec.group(1) if sec else '')
bad = []
for named in found:
    path = '/home/student/' + named[2:] if named.startswith('~/') else named
    covered = False
    for r in rules:
        stem = r[:-3] if r.endswith('/**') else None
        if stem is not None:
            if path == stem or path.startswith(stem + '/'):
                covered = True
        elif path == r:
            covered = True
    if not covered:
        bad.append(named)
print('' if sec else 'NO-CREDENTIALS-SECTION')
print('' if found else 'NO-CREDENTIAL-PATHS-FOUND')
print(' '.join(sorted(set(bad))))
" "$managed" "$NOTES" "$CRED_SECTION_RE" "$CRED_PATH_RE" 2>&1)" || uncovered="the check itself failed: $uncovered"
assert_eq "notes:every-credential-path-named-is-denied" "" "$(printf '%s' "$uncovered" | sed '/^$/d')"

# ─── the macOS VM is started one way, and only one (#495) ─────────────────────
# A `podman machine start` run in the caller's own process group leaves the VM in that group, and
# measured on a real Mac a closed window or a Ctrl-C then power-cuts it, 3/3 each. So the tree
# starts the VM through machine_start_detached in cs193v-ui.sh, and 31-machine-start.sh holds
# what that helper does. These two checks hold that nothing goes AROUND it.
#
# THE HELPER IS THE ONLY SITE. The installer's (setup_machine, grow_machine_disk_when_stopped)
# moved over in #543 -- its first `--rebuild` is minutes of terminal in which a Ctrl-C used to take
# the VM with it -- and doctor's clock fix went the other way: it no longer restarts the VM at all
# (#494). A new bare start anywhere goes red. Comment lines are skipped, so prose that NAMES the
# command is not a call site.
#
# ANY SPELLING, IN ANY SHIPPED SCRIPT (#495 review). The first cut grepped three named files for the
# words `podman machine start`, so the launcher's own idiom -- `pmq machine start`, which is how
# every other podman call in cs193v is spelled -- went straight past it, and so would a start added
# to install-utils.sh or wsl-provision.sh. Now it is `machine start` after anything at all, in every
# tracked shell script outside the tests; they are out because they start the fake on purpose. And
# a function ends at its closing brace: the first cut credited every top-level line after one to
# it, so a bare start just below the helper read as the helper's own.
ms_tmp="$(mktemp -d "${TMPDIR:-/tmp}/cs193v-ms.XXXXXX")"
git -C "$REPO" ls-files | grep -v '^\.private/tests/' | while IFS= read -r f; do
    [ -f "$REPO/$f" ] || continue
    case "$f" in
        *.sh) printf '%s\n' "$f" ;;
        *)    head -n 1 "$REPO/$f" 2>/dev/null | grep -qE '^#!.*(/|env[[:space:]]+)(ba|da|z)?sh([[:space:]]|$)' \
                  && printf '%s\n' "$f" ;;
    esac
done > "$ms_tmp/files"
record "machine:shell-scripts-scanned-for-a-start" "$(grep -c . "$ms_tmp/files")"
# THE LIST MUST REACH EVERY SCRIPT THAT TALKS TO A STUDENT'S PODMAN, or a derivation that quietly
# stopped reaching one would pass for it.
for ms_must in cs193v .private/files/cs193v-ui.sh .private/course-install.sh .private/install-cs193v.sh \
               .private/install-utils.sh .private/wsl-provision.sh; do
    if grep -qxF "$ms_must" "$ms_tmp/files"; then pass "machine:the-scan-reaches-$ms_must"
    else fail "machine:the-scan-reaches-$ms_must" "not among the shell scripts git tracks -- has the derivation moved?"; fi
done
while IFS= read -r f; do
    awk -v F="$f" '
        /^[A-Za-z_][A-Za-z0-9_]*\(\)[[:space:]]*[({]/ {
            fn = $0; sub(/\(\).*/, "", fn); one = ($0 ~ /[})][[:space:]]*$/)
        }
        /^[[:space:]]*#/ { next }
        /(^|[^A-Za-z0-9_-])machine[[:space:]]+start([^A-Za-z0-9_-]|$)/ { print F ":" fn }
        one { fn = ""; one = 0 }
        /^[})]/ { fn = "" }
    ' "$REPO/$f"
done < "$ms_tmp/files" > "$ms_tmp/sites"
ms_allowed=' .private/files/cs193v-ui.sh:machine_start_detached '
ms_bare=''
while IFS= read -r ms_site; do
    case "$(printf '%s' "$ms_allowed" | do_tr '\n' ' ')" in
        *" $ms_site "*) : ;;
        *) ms_bare="$ms_bare $ms_site" ;;
    esac
done < "$ms_tmp/sites"
assert_eq "machine:no-bare-podman-machine-start" "" "$ms_bare"
# THE SCAN MUST HAVE SEEN THE HELPER, or it read nothing and the line above passed in silence.
if grep -qx '.private/files/cs193v-ui.sh:machine_start_detached' "$ms_tmp/sites"; then
    pass "machine:the-scan-reaches-the-helper"
else
    fail "machine:the-scan-reaches-the-helper" \
         "no call found in machine_start_detached -- has the scan, or the helper, moved?"
fi
# AND THE HELPER KEEPS EVERY PIECE, each of which was measured alone (see its comment). Tokens, not
# behaviour -- 31-machine-start.sh is the behaviour -- but a token going missing is how one of
# them would be dropped in a tidy-up, and this says which.
if carve_func "$PRIVATE/files/cs193v-ui.sh" machine_start_detached "$ms_tmp/helper.sh"; then
    ms_h="$(grep -v '^[[:space:]]*#' "$ms_tmp/helper.sh")"
    assert_contains "machine:helper-gives-the-start-its-own-process-group" 'set -m' "$ms_h"
    assert_contains "machine:helper-restores-the-callers-job-control"      'set +m' "$ms_h"
    assert_contains "machine:helper-has-the-vm-ignore-sighup"  'exec nohup podman machine start' "$ms_h"
    assert_contains "machine:helper-gives-podman-no-terminal-on-stdin"      '</dev/null' "$ms_h"
    assert_contains "machine:helper-leaves-the-callers-directory"           'cd /' "$ms_h"
    # EVERY FD ABOVE 2, read off /dev/fd: closing 3..9 by name let bash's saved copies of the
    # launcher's 7 and 8 through to the VM as 12 and 13 (#495 review, 31's i8).
    assert_contains "machine:helper-closes-every-fd-above-2" 'for f in /dev/fd/*; do' "$ms_h"
    assert_contains "machine:helper-closes-each-one-it-finds" \
                    'case "$f" in *[!0-9]*|0|1|2) ;; *) eval "exec $f>&-" ;; esac' "$ms_h"
    # BASH'S OWN FORK-TIME COMPLAINT GOES NOWHERE (5e2dcb8's rule for run_timeout's bracket): the
    # fork happens with stderr on /dev/null and the caller's carried in on 9, and putting it back is
    # the job's first act -- anything said before that would be lost.
    assert_contains "machine:the-start-forks-with-bashs-stderr-on-dev-null" ') & p=$!; } 9>&2 2>/dev/null' "$ms_h"
    assert_eq "machine:the-job-puts-the-callers-stderr-back-first" 'exec 2>&9' \
              "$(printf '%s\n' "$ms_h" | grep -v '^[[:space:]]*$' \
                 | grep -A1 -xF '    { (' | sed -n '2p' | sed 's/^[[:space:]]*//')"
else
    fail "machine:helper-gives-the-start-its-own-process-group" \
         "machine_start_detached not found as a brace-bodied function in cs193v-ui.sh"
fi
# AND NO START HIDDEN INSIDE AN INIT. `podman machine init --now` starts the VM too, in the same
# group as whoever ran the init, and the scan above cannot see it -- the words are not there. The
# installer's first install used to start the VM exactly that way (#543); it now inits, then calls
# the helper. Carved from setup_machine, comments stripped, because the init's flags span lines.
if carve_func "$PRIVATE/course-install.sh" setup_machine "$ms_tmp/setup_machine.sh"; then
    assert_not_contains "machine:the-installer-does-not-init-with-now" '--now' \
                        "$(run_grep -v '^[[:space:]]*#' "$ms_tmp/setup_machine.sh")"
else
    fail "machine:the-installer-does-not-init-with-now" "setup_machine not found in course-install.sh"
fi
rm -rf "$ms_tmp"

# ─── shellcheck ────────────────────────────────────────────────────────────────
# Last, because require_cmd aborts the suite: a missing shellcheck should not hide the
# result of every check above it.
require_cmd shellcheck "Run: sudo apt install -y shellcheck"
# -x so shellcheck FOLLOWS the `. "$UI"` into cs193v-ui.sh. Without it, every variable the
# launcher sets for the helper to read — MESSAGES, RT_SPIN — is reported unused (SC2034), and
# the alternative to following the source is excluding the check that would catch a genuinely
# dead variable. The `source-path=SCRIPTDIR` directive in cs193v is what makes this work from
# any working directory rather than only from the repo root.
assert_ok  "shellcheck:cs193v"  shellcheck -x --severity=warning cs193v
assert_ok  "shellcheck:bootstrap" shellcheck --severity=warning "$PRIVATE/install-cs193v.sh"
# -x, AND REQUIRED RATHER THAN TIDIER (#221): course-install.sh sources cs193v-ui.sh, and without
# -x every knob it sets for that file reads as unused at WARNING severity. Its runtime path comes
# from the handover directory, which does not matter -- source= resolves at LINT time against the
# checked file's own location, the trick cs193v:151-153 already uses and explains.
assert_ok  "shellcheck:course-install" \
           shellcheck -x --severity=warning "$PRIVATE/course-install.sh"
# THE TWO HALVES THE INSTALLER GAINED WITH #217, and both need -x for the same reason
# course-install.sh does: they source each other and cs193v-ui.sh out of the downloaded tree, and
# without -x shellcheck reports every function that arrives that way as undefined.
#
# SC2034 EXCLUDED ON install-utils.sh, and for the reason the presentation layer below has it:
# every variable in a library looks unused from inside it. PM_UPGRADE is read by a message
# course-install.sh renders, SUBUID_RANGE by a test, PKG_CA by install_podman.
assert_ok  "shellcheck:install-utils" \
           shellcheck -x --severity=warning --exclude=SC2034 "$PRIVATE/install-utils.sh"
assert_ok  "shellcheck:wsl-provision" \
           shellcheck -x --severity=warning "$PRIVATE/wsl-provision.sh"
# THE STAFF-SIDE MODULE (#232). No -x: it sources nothing. SC2034 is not excluded -- it defines
# one variable, _ET_REPO, and reads it in the same file, so nothing here looks unused from inside.
assert_ok  "shellcheck:export-tree" \
           shellcheck --severity=warning "$PRIVATE/lib/export-tree.sh"

# THE RELEASE SCRIPT. -x, because it sources lib/export-tree.sh and without it export_tree reads
# as undefined.
assert_ok  "shellcheck:release" \
           shellcheck -x --severity=warning "$PRIVATE/release.sh"

# ─── the Windows bootstrap, if this machine happens to be able to parse it (#299) ───
# THIS GATE SKIPS ALMOST EVERYWHERE AND IS STILL WORTH ITS LINES. There is no shellcheck for
# PowerShell here and no way to run Windows PowerShell 5.1 on this machine or in the test image:
# 5.1 needs the .NET Framework CLR, which the wine fixture disables outright, and wine's
# powershell.exe is a C fake that interprets nothing. So install-cs193v.ps1 is the one published
# file whose SYNTAX no tier can check, and the failure that costs is not hypothetical -- the
# `%~`-in-a-comment defect shipped a .cmd real cmd.exe refused to parse while the wine tier ran
# it 299/0 (see cmdlint_bad_parameter_substitution). A parse error in the bootstrap is that same
# shape and lands on every Windows student at once.
#
# pwsh 7 IS NOT 5.1, AND THE GAP RUNS THE WRONG WAY. Constructs valid in 7 -- `&&`, `||`, `??`,
# ternary -- are hard parse failures in 5.1, so a green result here is weaker evidence than it
# looks: this catches what BOTH reject and is blind to what only 5.1 rejects. It is a smoke test
# against typos, not a conformance check, and MANUAL.md carries the real one (paste the published
# line on a clean box, once per release).
#
# NAMED RATHER THAN ABSENT, per VERIFICATION.md §A.15: a check that quietly disappears on the
# machines that cannot run it is indistinguishable from one that was never written.
if command -v pwsh >/dev/null 2>&1; then
    # THE PATH TRAVELS IN THE ENVIRONMENT (#436). Spliced into the script it sat inside PowerShell's
    # own single quotes, which a `'` in the checkout's path ends.
    CS193V_PS1="$PRIVATE/install-cs193v.ps1" assert_ok "syntax:windows-bootstrap" pwsh -NoProfile -Command \
        '$e = $null; $null = [System.Management.Automation.Language.Parser]::ParseFile($env:CS193V_PS1, [ref]$null, [ref]$e); if ($e.Count) { $e | ForEach-Object { $_.Message }; exit 1 }'
else
    skip "syntax:windows-bootstrap" \
         "pwsh is not installed; PowerShell 7 parses close enough to 5.1 for a typo gate, and nothing here can run 5.1 at all"
fi
# THE ICON GENERATOR (#134). It ships to nobody -- .gitattributes keeps it out of the branch
# tarball -- but it is the only thing that can rebuild the two artifacts that DO ship, so a
# quoting bug in it is discovered the next time a master changes and not before. No -x: it
# sources nothing.
assert_ok  "shellcheck:make-icons" \
           shellcheck --severity=warning "$PRIVATE/icons/make-icons.sh"
# THE APPLET BUILDER AND THE HELPER IT BUNDLES (#134). The builder ships to nobody, but it is
# the only thing that can rebuild the applet that DOES ship. The helper is different: it is
# copied INTO the bundle and runs on every student's Mac, inside the Terminal window, so a
# quoting bug in it is a session nobody can start. No -x on either: neither sources anything.
assert_ok  "shellcheck:make-macapp" \
           shellcheck --severity=warning "$PRIVATE/macapp/make-macapp.sh"
assert_ok  "shellcheck:macapp-helper" \
           shellcheck --severity=warning "$PRIVATE/macapp/cs193v-run"
# The shared presentation layer, checked ALONE as well as through the launcher: the container
# sources it with no launcher in the picture, so it has to stand up by itself.
#
# SC2034 excluded, and only here. Every variable in a library looks unused from inside it —
# C_YEL is read by the launcher's warn(), RT_OUT by half its callers — so the check cannot say
# anything true about this file. It stays on for both scripts that consume it.
assert_ok  "shellcheck:ui" shellcheck --severity=warning --exclude=SC2034 \
                           "$PRIVATE/files/cs193v-ui.sh"
# setup-git and any future setup-*: they source the helper, so -x here too.
assert_ok  "shellcheck:setup-git" shellcheck -x --severity=warning "$PRIVATE/files/setup-git"
# The landing point and its two helpers. cs193v-shell is the only way a student gets a
# shell, so a quoting bug in it is a container nobody can enter.
assert_ok  "shellcheck:landing-point" shellcheck --severity=warning \
                                      "$PRIVATE/files/cs193v-shell" \
                                      "$PRIVATE/files/cs193v-welcome"
# The small /bin/sh helpers. `man` is here rather than left to the image tier because it
# runs as root-owned /usr/bin/man for every student: a quoting bug in it would turn every
# `man something` into a shell error on top of the missing manual page.
assert_ok  "shellcheck:helpers" shellcheck --severity=warning \
                                "$PRIVATE/files/open-url" \
                                "$PRIVATE/files/xdg-open" \
                                "$PRIVATE/files/cs193v-platform-messages" \
                                "$PRIVATE/files/man"
# cs193v-portwatch, which was in NO list at all until the #155 audit -- 455 lines of bash that
# classifies /proc/net/tcp, emits the frames the host parses, and parses the host's replies.
# It is the container half of the only trust boundary in the design, and its only build-time
# gate is `bash -n` plus a behavioural probe (Containerfile:786). Issue #158 records the same
# name-a-file mechanism leaving 17 test files unlinted; this was the product-side instance of it,
# which #158 does not cover.
#
# NO EXCLUSIONS. --exclude=SC2034 used to cover PWS_FLOOR, which pw_state_parse stored and nothing
# read; the reader now re-renders the file from every PWS_* it parsed and compares (#406), so the
# floor is read like the rest.
assert_ok  "shellcheck:portwatch" shellcheck --severity=warning \
                                "$PRIVATE/files/cs193v-portwatch"
# THE STATE FILE'S CAP IS THE HOST'S. The host forwards at most DYNPORTS_MAX ports and its gate
# refuses a frame of more records, so no list it publishes is longer; portwatch refuses a longer
# one at both ends with PW_MAX. A value in one file enforced by another is a value that drifts, so
# both are asserted to BE numbers first and then to agree.
pw_max="$(run_checker sed -n 's/^PW_MAX=\([0-9][0-9]*\)$/\1/p' "$PRIVATE/files/cs193v-portwatch")"
dyn_max="$(run_checker sed -n 's/^DYNPORTS_MAX=\([0-9][0-9]*\)$/\1/p' \
                              "$PRIVATE/files/cs193v-ui.sh")"
assert_match "portwatch:declares-its-cap"   "^[0-9]+$" "$pw_max"
assert_match "portwatch:the-gate-declares-its-cap" "^[0-9]+$" "$dyn_max"
assert_eq    "portwatch:its-cap-is-the-hosts" "$dyn_max" "$pw_max"
# AND THE CAP IS PART OF THE PROTOCOL. Equal within one checkout is not enough: the launcher runs the
# gate from the student's checkout and the watcher runs from their image, so the two can be different
# versions. Since #505 the gate takes the frame after a WARN only at exactly its own cap, so a cap
# that moved under an unchanged handshake would work until a container had more listeners than the
# smaller cap, and then end forwarding for the session. Moved with a new version instead, a mismatched
# pair is refused at the handshake, on the first line. Pinned as a pair, so moving either says so.
pw_proto="$(run_checker sed -n "s/^PW_PROTO='\(.*\)'$/\1/p" "$PRIVATE/files/cs193v-portwatch")"
dyn_proto="$(run_checker sed -n "s/^DYNPORTS_PROTO='\(.*\)'$/\1/p" "$PRIVATE/files/cs193v-ui.sh")"
assert_eq    "portwatch:its-handshake-is-the-hosts" "$dyn_proto" "$pw_proto"
if [ "$pw_proto/$pw_max" = "cs193v-portwatch 1/128" ]; then
    pass "portwatch:the-cap-moves-only-with-the-version"
else
    fail "portwatch:the-cap-moves-only-with-the-version" \
"the handshake and the cap are '$pw_proto' and $pw_max; this pins 'cs193v-portwatch 1' and 128.
A launcher and an image of different versions must not disagree about the cap under the same
handshake. If the cap moved, bump the version in PW_PROTO and DYNPORTS_PROTO with it, then update
this pin."
fi
# -x, like setup-git above: it sources /etc/cs193v/ui.sh for box(), a path that exists only
# inside the image. shellcheck reports the unresolvable source at info level, which
# --severity=warning drops, so this stays quiet without hiding a real finding.
assert_ok  "shellcheck:linkbox" shellcheck -x --severity=warning \
                                "$PRIVATE/files/cs193v-linkbox"
# files/shortlink is deliberately NOT in that list: it is python3, and shellcheck asked to read it
# reports a syntax error on the first line it does not understand. Its check is the compile() above.
assert_match "shortlink:is-python-not-shell" "^#!/usr/bin/env python3$" \
             "$(head -1 "$PRIVATE/files/shortlink")"

# THE BOX COUNTS DOWN TO THE MOMENT THE SERVER GIVES UP, so the two numbers have to be the
# same one. open-url passes --timeout explicitly instead of letting shortlink default,
# because the renderer has to draw that countdown and therefore needs the value too --
# and a value in one file displayed by another is a value that drifts. This is the check
# that notices. Both are plain literals, so it is a grep.
sl_timeout="$(run_checker sed -n 's/^DEFAULT_TIMEOUT = \([0-9][0-9]*\)$/\1/p' \
                                 "$PRIVATE/files/shortlink")"
ou_timeout="$(run_checker sed -n 's/^LINK_TIMEOUT=\([0-9][0-9]*\)$/\1/p' "$PRIVATE/files/open-url")"
# Asserted to BE a number first. Without this the comparison below passes vacuously the
# moment either declaration is renamed -- the empty string equals the empty string, and the
# check reports green having measured nothing. Same family as issue #79.
assert_match "linkbox:shortlink-declares-a-timeout" "^[0-9]+$" "$sl_timeout"
assert_match "linkbox:open-url-declares-a-timeout"  "^[0-9]+$" "$ou_timeout"
assert_eq    "linkbox:the-two-timeouts-agree" "$sl_timeout" "$ou_timeout"

# AND THE SPINNER CANNOT GIVE UP BEFORE THE SERVER DOES. The box now opens BEFORE the link
# exists, so it needs its own ceiling on the "creating link..." state -- and that ceiling has
# to outlast the longest wait shortlink can legitimately impose, or a box would go to its
# error frame while the thing it is waiting for was still coming. shortlink's own bound is
# CONFIRM_TIMEOUT per attempt times BUSY_RETRIES attempts; anything less than that product is
# a box that gives up on a working link. Three literals in two files, so it is a grep.
sl_confirm="$(sed -n 's/^CONFIRM_TIMEOUT = \([0-9][0-9]*\)\.0$/\1/p' "$PRIVATE/files/shortlink")"
sl_retries="$(sed -n 's/^BUSY_RETRIES = \([0-9][0-9]*\)$/\1/p' "$PRIVATE/files/shortlink")"
lb_cap="$(sed -n 's/^INIT_TIMEOUT=\([0-9][0-9]*\)$/\1/p' "$PRIVATE/files/cs193v-linkbox")"
# Each asserted to BE a number before anything is computed from it, for the reason above: a
# renamed declaration would otherwise make the comparison compare nothing and report green.
assert_match "linkbox:shortlink-declares-a-confirm-timeout" "^[0-9]+$" "$sl_confirm"
assert_match "linkbox:shortlink-declares-its-retries"       "^[0-9]+$" "$sl_retries"
assert_match "linkbox:linkbox-declares-an-init-cap"         "^[0-9]+$" "$lb_cap"
if [ -n "$sl_confirm" ] && [ -n "$sl_retries" ] && [ -n "$lb_cap" ]; then
    if [ "$lb_cap" -ge "$(( sl_confirm * sl_retries ))" ]; then
        pass "linkbox:the-initializing-cap-covers-shortlink"
    else
        fail "linkbox:the-initializing-cap-covers-shortlink" \
"cs193v-linkbox gives up on the link after ${lb_cap}s, but shortlink can spend
${sl_confirm} x ${sl_retries} = $(( sl_confirm * sl_retries ))s before it gives up itself.
The box would show its error frame while a working link was still on its way."
    fi
fi

# ─── the test suite's own shellcheck, over the list derived at the top ─────────
# NINE LISTS BECAME THIS ONE CALL, and the property that buys is the one #158 asked for: a file
# added to this tree tomorrow is linted without anyone editing anything -- at `warning`, which is
# NOT the strictest setting: SC2086 is info-level, and has its own pass below.
# What is left to write down is an EXCLUSION -- and an exclusion now lives in the file it excuses,
# as a `# shellcheck disable=`, where it shows up in the diff that needs it. lib/shared.sh:215-222
# already made that argument for one line of one file; this is the same move for the whole tree.
#
# NO --exclude AT ALL, which three measurements make affordable rather than brave:
#   * SC1091 is INFO severity, so --severity=warning has been dropping it in every group that
#     named it. It was never doing anything.
#   * SC1090 fires exactly ONCE in these 44 files -- 25-installer.sh:71, where a carving's path
#     is built from an argument -- and that file already carried the answer for it at :187: a
#     `source=/dev/null` directive. It now carries a second one, at :70.
#   * SC2034 is what the three old groups really wanted, and blanket-excluding it for a group is
#     what lib/shared.sh:219-220 objects to: it "would stop catching genuinely dead variables".
#     Measured, it was right to worry -- covering the seventeen unlinted files turned up a
#     genuinely dead variable, 50-image.sh's GESTURE_TOKENS, which was deleted rather than
#     excused, exactly as dyn_free_port's was in #115 and as 60-container.sh's DYN1 and DYN2ND
#     were in #164, by hand, once a name for that file had been added to the list this replaces.
#
# tmux-harness/ IS STILL NOT SHELLCHECKED, and now for a reason rather than by omission: it is
# named in the exemption list at the top of this file. It is vendored from the multiplexer
# prototype and is meant to stay diffable against it, so local style fixes would cost more than
# they buy. Its host-side driver, 65-tmux.sh, is ours, is in the list, and is checked.
#
# THE /bin/sh FAKES ARE IN THIS CALL TOO, and shellcheck picks their dialect off the shebang
# rather than being told -- which is how lib/podman-fake's two `echo -n` findings surfaced. They
# had been outside every list since the day they were written. That dialect is not a detail:
# `echo -n` in a shell whose echo has no -n prints `-n` into a protocol the launcher parses.
#
# BELOW THE PRODUCT-SIDE GROUPS, so it inherits their require_cmd rather than repeating it -- and
# last in the file for the reason that line gives.
assert_ok  "shellcheck:tests" shellcheck --severity=warning ${testfiles[@]+"${testfiles[@]}"}

# ─── ...and nothing here word-splits a path it did not mean to (#436) ─────────
# THE CHECKOUT'S PATH IS IN NEARLY EVERY COMMAND HERE, through $PRIVATE and $REPO, so an unquoted
# one splits on any space in it and globs on any bracket. About two hundred were, and a checkout
# under a directory with a space in its name ran nothing. shellcheck names that SC2086, and it is
# an INFO-level code, which is why the warning-level pass above never once said so.
#
# -S info IS LOAD-BEARING. `--include=SC2086` under -S warning prints nothing and exits 0,
# measured: the include list narrows what the severity lets through, it cannot widen it. SC2231
# rides along, the same mistake in a `for` over a glob.
#
# IT PROVES IT RAN on a file planted under HOSTILE_NAME holding exactly one such expansion. That
# finding makes exit 1 the only good status -- 0 means the plant was not read, 2 a file that could
# not be, 3 and 4 a bad option -- and it proves the severity, the include list, and a hostile path
# arriving whole, at once.
#
# AND THE TWO STAFF SCRIPTS THE SUITE RUNS FROM THE CHECKOUT, which $testfiles does not reach:
# lib/export-tree.sh, which lib/assert.sh sources and where #436's colon split lived, and
# release.sh, which 23-release.sh drives.
#
# WHAT IT CANNOT SEE, which 14-test-harness.sh's hostile fixtures and the specimens above cover
# instead: a `for` over a space-joined list, a command string re-parsed by `sh -c`, a path inside a
# sed or awk program, and a file it cannot parse, which shellcheck:tests reports.
sc86_tmp="$(new_tmpdir)"
sc86_plant="$sc86_tmp/$HOSTILE_NAME/planted.sh"
mkdir -p "${sc86_plant%/*}"
printf '%s\n' '#!/bin/bash' 'cat $PRIVATE/planted' > "$sc86_plant"
sc86_raw="$(shellcheck -S info --include=SC2086,SC2231 -f gcc \
            ${testfiles[@]+"${testfiles[@]}"} "$PRIVATE/lib/export-tree.sh" "$PRIVATE/release.sh" \
            "$sc86_plant" 2>&1)"
sc86_rc=$?
[ "$sc86_rc" -eq 1 ] || sc86_raw="$sc86_raw
$CHECKER_DIED (exit $sc86_rc from: shellcheck)"
case "$sc86_raw" in
    *"$sc86_plant:2:"*) pass "shellcheck:the-split-lint-finds-a-planted-split" ;;
    *) fail "shellcheck:the-split-lint-finds-a-planted-split" "nothing reported for $sc86_plant
$sc86_raw" ;;
esac
assert_eq "shellcheck:no-test-file-word-splits-an-expansion" "" \
          "$(printf '%s\n' "$sc86_raw" | grep -vF -- "$sc86_plant:")"
rm -rf "$sc86_tmp"
