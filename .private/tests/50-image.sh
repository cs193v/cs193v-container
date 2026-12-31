#!/usr/bin/env bash
# TIER: image
#
# VERIFICATION.md §A.2 and §A.3 — what is actually inside the built image.
#
# Everything here runs in throwaway containers, so it needs the image but never the live
# cs193v container. Build it first:
#
#     ./cs193v --rebuild
#
# Two of §A.3's checks are corrected rather than copied:
#   * nvm-not-group-writable was vacuous. /usr/local/share/nvm does not exist by design —
#     node comes from the official tarball into root-owned /usr/local precisely so there is
#     no group-writable nvm tree to trojan — so `stat` failed, the case fell through to the
#     catch-all, and it printed "ok" while asserting nothing. Here it asserts the absence.
#   * the multi-arch manifest assertion moved to the release tier: a locally built image is
#     single-arch by definition, so asserting two architectures here can only ever fail.
#
# §A.2's per-layer size ceiling is deliberately NOT here. See issue #7 in ERRORS.md B9: the
# requirement that no layer exceed 400 MB was withdrawn, not met. Layer ORDER is still
# load-bearing and still tested, in 10-static.sh.

set -u
. "$(dirname -- "$0")/lib/assert.sh"

require_image
cd "$REPO" || exit 1

# ─── §A.2 image metadata ───────────────────────────────────────────────────────
assert_eq "img:runs-as-student" "student" \
          "$(podman image inspect "$TEST_IMAGE" --format '{{.User}}')"
record    "img:size-bytes"  "$(podman image inspect "$TEST_IMAGE" --format '{{.Size}}')"
record    "img:layer-count" "$(podman image inspect "$TEST_IMAGE" --format '{{len .RootFS.Layers}}')"
record    "img:architecture" "$(podman image inspect "$TEST_IMAGE" --format '{{.Architecture}}')"

env_json="$(podman image inspect "$TEST_IMAGE" --format '{{json .Config.Env}}')"
for want in "EDITOR=nano" "VISUAL=nano" "PAGER=less" "LESS=FRX" \
            "BROWSER=/usr/local/bin/open-url" "LANG=en_US.UTF-8"; do
    assert_contains "img:env-has-$want" "$want" "$env_json"
done
# HOST and FLASK_RUN_HOST must stay GONE. They existed only to push servers onto 0.0.0.0,
# because podman's forwarder never reached the container's loopback; the ssh tunnel does, so
# they nudge nothing and would only be an unexplained environment variable that quietly
# changes what a student's server binds to. Asserted as an absence for the same reason
# GIT_EDITOR is: the tempting change is to add it back, so that has to break something.
#
# CLAUDE_CODE_DISABLE_MOUSE IS HERE FOR THE SAME REASON AND COVERS TWO VARIABLES (#307). The
# substring catches both ..._DISABLE_MOUSE and ..._DISABLE_MOUSE_CLICKS: the first selects mouse
# mode "off" and the second "scroll", and both make Claude Code drop left-button events -- "off"
# additionally takes the wheel, which is #77. Re-adding either is the tempting fix, so it has to
# break something. DO NOT tidy this into two entries; one of them would drift.
for forbidden in "HOST=" "FLASK_RUN_HOST=" "CLAUDE_CODE_DISABLE_MOUSE"; do
    assert_not_contains "img:no-$forbidden" "$forbidden" "$env_json"
done
# GIT_EDITOR must stay unset. With GIT_EDITOR, core.editor, VISUAL and EDITOR all unset,
# `git var GIT_EDITOR` returns vi and /usr/bin/vi is vim.tiny, which strands a first-year
# student in a modal editor on `git commit` with no visible way out. It is fixed via
# EDITOR/VISUAL rather than GIT_EDITOR so git itself stays stock.
assert_not_contains "img:no-GIT_EDITOR" "GIT_EDITOR" "$env_json"

assert_contains "img:entrypoint-is-the-keepalive" "cs193v-entrypoint" \
                "$(podman image inspect "$TEST_IMAGE" --format '{{json .Config.Entrypoint}}')"
assert_eq "img:workdir-is-the-projects-mount" "/home/student/projects" \
          "$(podman image inspect "$TEST_IMAGE" --format '{{.Config.WorkingDir}}')"

# ─── §A.3 identity and ownership ───────────────────────────────────────────────
assert_eq "uid-gid-name" "1000 1000 student" "$(R 'echo $(id -u) $(id -g) $(id -un)')"
record    "passwd-student" "$(R 'getent passwd student')"
assert_eq "home-is-student" "/home/student" "$(R 'echo $HOME')"

# The load-bearing one. podman auto-chowns an EMPTY named volume to the container user on
# first mount, then re-chowns it to match the image's directory at the mount target if that
# directory exists — so a root-owned target yields a root-owned volume AND permanently
# disables further auto-chown. Getting these right in the image is what lets the
# entrypoint run with no root phase and no `sudo chown -R`.
# And they must exist before any volume is mounted, or podman creates them root-owned: stat fails on
# one that does not. The targets are read from container.args, so a volume added there and not made
# in the image fails here.
vol_dirs="$("$REPO/cs193v" --dev-args | sed -n 's|^cs193v[^:]*:\(/.*\)|\1|p' | do_tr '\n' ' ')"
# shellcheck disable=SC2086  # one word per directory, on purpose
assert_eq "vol-targets-are-student-owned" "$(printf 'student %s\n' $vol_dirs)" \
          "$(R "stat -c '%U %n' $vol_dirs")"
assert_eq "projects-mount-is-student-owned" "student" "$(R 'stat -c %U /home/student/projects')"

# ─── tooling that must be present ──────────────────────────────────────────────
# stty is in that list because setup-git's token prompt turns echo off with it (issue #53). It comes
# from coreutils and cannot plausibly be missing — which is the argument for asserting it rather than
# assuming it, since a base image that dropped it would be discovered by a student pasting a
# credential onto a visible screen. sha256sum is there for the same reason and from the same package
# (issue #357): setup-git hashes the token to record its verdict, and without it every student's
# second run would say their token had never been checked. The shim tier cannot see this; it hands
# setup-git the host's tool under that name.
for cmd in node npm python3 git gh vercel cf claude codex nano less sudo tldr curl unzip ssh scp telnet host stty sha256sum shortlink cs193v-linkbox cs193v-platform-messages setsid; do
    assert_ok "have:$cmd" sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'command -v $cmd'"
done
record "versions" "$(R 'node -v; npm -v; python3 -V; gh --version | head -1; vercel --version; cf --version; claude --version; codex --version' | do_tr '\n' ' ')"

# ─── ssh, scp and telnet really work  (issue #2) ───────────────────────────────
# Not just "the binary is on PATH". The course reason for each of these is a round trip:
# logging into a remote machine, copying a file across, and typing an HTTP request at a web
# server by hand. So each one is exercised for real, against a server started inside the
# same throwaway container — --network=none throughout, so nothing here needs the internet
# and every connection is over the container's own loopback.
#
# apt-mark comes first, because it is the assertion that says this is DELIBERATE. `ssh` and
# `scp` were in the image long before anyone chose them: openssh-server Depends on
# openssh-client, so they arrived as a dependency while the Containerfile said they were
# absent. `showmanual` is exactly the difference between "we asked for this" and "something
# else happened to need it", and only the first is a promise.
manual="$(R 'apt-mark showmanual 2>/dev/null')"
assert_contains "net:openssh-client-is-installed-on-purpose" "openssh-client"   "$manual"
assert_contains "net:telnet-is-installed-on-purpose"         "inetutils-telnet" "$manual"
# Same argument for the two that answer "what is my server actually listening on?". The base
# image ships neither, and without them the only way to see a listening socket is to decode
# /proc/net/tcp by hand -- which is not something to ask a student, or an agent, to do.
assert_contains "net:iproute2-is-installed-on-purpose"       "iproute2"         "$manual"
assert_contains "net:lsof-is-installed-on-purpose"           "lsof"             "$manual"
# And the packages have to have produced the COMMANDS. `ss -ltn` names the bind address, which
# is the half that decides whether the tunnel can reach it; `lsof -i` names the process, which
# is the half that says what to stop. ss is run for real rather than merely located, because it
# is the one a student is told to type; lsof exits non-zero when it matches nothing, so asking
# it to list sockets in an idle container would fail for the wrong reason.
assert_ok "net:ss-lists-listeners" \
          sh -c "$VT_RUN --rm --network=none --entrypoint sh '$TEST_IMAGE' -c 'ss -ltn'"
assert_ok "net:lsof-is-on-PATH" \
          sh -c "$VT_RUN --rm --network=none --entrypoint sh '$TEST_IMAGE' -c 'command -v lsof'"

# sshd runs UNPRIVILEGED here, as student, which is what the tunnel's own sshd does too
# (see files/sshd_config). It is not a stylistic choice: started as root it refuses the
# student account outright, because useradd left that account with no password and a root
# sshd reads a locked password field as "no login allowed".
#
# The Subsystem line is not optional either. OpenSSH 9 and later carry scp over SFTP, so
# without it `ssh` succeeds and `scp` fails with a bare "Connection closed" — which looks
# like a broken scp rather than a missing subsystem.
# shellcheck disable=SC2086   # deliberately word-split: $VT_RUN is a command prefix (lib/assert.sh)
sshout="$(do_timeout 240 $VT_RUN --rm --network=none --entrypoint bash "$TEST_IMAGE" -c '
set -e
cd /tmp
ssh-keygen -q -t ed25519 -N "" -f hostkey && chmod 600 hostkey
ssh-keygen -q -t ed25519 -N "" -f userkey
mkdir -p ~/.ssh && chmod 700 ~/.ssh
cp userkey.pub ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys
{
  echo "Port 2222"
  echo "ListenAddress 127.0.0.1"
  echo "HostKey /tmp/hostkey"
  echo "AuthorizedKeysFile /home/student/.ssh/authorized_keys"
  echo "PasswordAuthentication no"
  echo "UsePAM no"
  echo "PidFile /tmp/sshd.pid"
  echo "AllowUsers student"
  echo "Subsystem sftp /usr/lib/openssh/sftp-server"
} > /tmp/sshd.conf
/usr/sbin/sshd -f /tmp/sshd.conf
sleep 1
OPT="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -i /tmp/userkey"
ssh -q $OPT -p 2222 student@127.0.0.1 "echo SSH-ROUND-TRIP-OK"
echo scp-payload > /tmp/src.txt
scp -q $OPT -P 2222 /tmp/src.txt student@127.0.0.1:/tmp/dst.txt
printf "SCP-GOT:%s\n" "$(cat /tmp/dst.txt)"
' 2>&1 || true)"
assert_contains "net:ssh-can-log-into-a-remote-machine" "SSH-ROUND-TRIP-OK"   "$sshout"
assert_contains "net:scp-can-copy-a-file-across"        "SCP-GOT:scp-payload" "$sshout"

# And telnet against a real web server, because seeing what an HTTP request looks like when
# you type it yourself is the whole reason it is installed.
#
# Two traps here, both of which cost this test a red run before it was right, and both of
# which a student scripting telnet will hit too:
#
#  * Send LF, NOT CRLF. telnet speaks NVT, where a bare CR must go out as CR NUL and only a
#    LF becomes CR LF on the wire. So `printf "GET / HTTP/1.0\r\n\r\n"` arrives at the
#    server as "GET / HTTP/1.0\x0d\x00" and is answered with 400 Bad request version.
#    Pressing Enter in an interactive telnet sends LF, which is why this works by hand and
#    fails in a pipe — write what the keyboard would send.
#
#  * Hold stdin open afterwards. telnet exits as soon as its input reaches EOF, and with a
#    plain `printf | telnet` that happens before the server's reply comes back, so the
#    output is the three connection lines and nothing else.
# shellcheck disable=SC2086   # deliberately word-split: $VT_RUN is a command prefix (lib/assert.sh)
telout="$(do_timeout 120 $VT_RUN --rm --network=none --entrypoint bash "$TEST_IMAGE" -c '
python3 -m http.server 8099 --bind 127.0.0.1 >/dev/null 2>&1 &
i=0
while [ "$i" -lt 20 ]; do
    curl -s -o /dev/null http://127.0.0.1:8099/ && break
    sleep 0.5
    i=$((i + 1))
done
{ printf "GET / HTTP/1.0\n\n"; sleep 3; } | telnet 127.0.0.1 8099 2>&1
' 2>&1 || true)"
assert_contains "net:telnet-reaches-a-web-server"  "Connected to 127.0.0.1" "$telout"
# The status line is the point of the exercise: it is what a student is meant to SEE coming
# back when they type a request by hand.
assert_contains "net:telnet-shows-the-http-response" "HTTP/1.0 200 OK" "$telout"
# ─── Python: the floor works, and it is only a floor  (issue #44) ──────────────
# This section replaced a single `numpy-imports` assertion. numpy is gone — nothing in the image
# imported it, and one apt-managed library beside a pip-installed set is the state that misleads
# — so what has to be tested now is not which libraries are here but that a student can get any
# library they want, without sudo and without a flag.
#
# ALL OF IT RUNS --network=none, deliberately. `pip install <real package>` would test the
# internet as much as the image, and the suite's tldr tests already establish that offline is
# the standard for this file. --no-index makes pip do everything except reach an index, so the
# only two outcomes are the two this distinguishes.
pipout="$($VT_RUN --rm --network=none --entrypoint sh "$TEST_IMAGE" \
          -c 'pip3 install --no-index tabulate 2>&1' || true)"
# THE ASSERTION #44 IS ABOUT. Without PIP_BREAK_SYSTEM_PACKAGES in the image's ENV, Ubuntu's
# PEP 668 marker makes this — and `pip3 install --user` too — fail with an 11-line
# externally-managed-environment error, and the only ways forward are a venv or a flag named
# --break-system-packages. A student meeting that on their first `pip3 install` is the whole
# problem the ENV solves.
assert_not_contains "python:pip-install-needs-no-flags" "externally-managed" "$pipout"
# And pip must have got as far as looking for the package, or the assertion above passes for the
# wrong reason — any early failure would also contain no such message.
assert_contains "python:pip-reached-the-resolver" "Could not find a version" "$pipout"
# The other half, and it is deliberate rather than an oversight: sudo's env_reset strips the
# variable, so root's pip still honours the marker and the apt-managed tree stays protected.
# This also fails if someone "simplifies" the ENV away by deleting the marker file instead —
# which looks identical until `apt reinstall libpython3.14-stdlib` puts the file back.
sudopip="$($VT_RUN --rm --network=none --entrypoint sh "$TEST_IMAGE" \
           -c 'sudo pip3 install --no-index tabulate 2>&1' || true)"
assert_contains "python:sudo-pip-still-refuses" "externally-managed" "$sudopip"
# numpy's absence is asserted, not merely un-asserted: re-adding it to the apt line would
# restore exactly the mixed provenance this removed.
assert_fail "python:no-apt-managed-numpy" \
            sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'python3 -c \"import numpy\"'"
# python3-dev, checked by the artifact that matters rather than by the package name: without
# Python.h a source build dies at `fatal error: Python.h: No such file or directory`, and
# build-essential on its own does not fix it.
assert_ok "python:c-extension-headers-present" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'ls /usr/include/python3*/Python.h'"
# python3-venv is named on the apt line rather than inherited from pipx, and a venv has to work
# offline: `python3 -m venv` bootstraps pip from python3-pip-whl, so it needs no index at all.
venvout="$($VT_RUN --rm --network=none --entrypoint sh "$TEST_IMAGE" \
           -c 'python3 -m venv /tmp/v >/dev/null 2>&1 && /tmp/v/bin/pip --version' || true)"
assert_contains "python:venv-works-offline" "pip " "$venvout"
# Where a student's own installs land, and that they can be written with no sudo. ~/.local is
# also the npm prefix, so this directory being student-owned is load-bearing twice.
assert_ok "python:user-site-is-writable" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -w /home/student/.local'"
record "python:user-site" "$(R 'python3 -c "import site;print(site.getusersitepackages())"')"
record "python:pip-version" "$(R 'pip3 --version')"
# The two additions to the apt line are DELIBERATE, not inherited — the same argument as
# net:openssh-client-is-installed-on-purpose a few lines up. python3-venv in particular has been
# in every image ever built, purely because pipx depends on it.
assert_contains "python:dev-is-installed-on-purpose"  "python3-dev"  "$manual"
assert_contains "python:venv-is-installed-on-purpose" "python3-venv" "$manual"

# Passwordless sudo is a deliberate course decision: CS193V trains students not to run
# commands on their host, so system changes must be possible from inside.
assert_ok "sudo-works-without-a-password" sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'sudo -n true'"

# git stays completely stock so students meet its real hints and errors.
assert_fail "no-etc-gitconfig" sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -e /etc/gitconfig'"
assert_eq "git-editor-is-nano" "nano" "$(R 'git var GIT_EDITOR')"

# nano is stock for the same reason (#334): with no ~/.nanorc, the keys a student learns here
# are the keys nano has everywhere else. EDITOR/VISUAL still point at it -- picking the editor
# is not configuring it.
assert_fail "no-nanorc" sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -e /home/student/.nanorc'"

# ─── where `git config --global` writes ────────────────────────────────────────
# THE ASSERTION THAT PINS THE WHOLE cs193v-git VOLUME. `git config --global` writes
# $XDG_CONFIG_HOME/git/config if that file EXISTS and ~/.gitconfig does not, and ~/.gitconfig
# otherwise. The Containerfile creates the first one empty for exactly that reason, so every
# --global write — setup-git's identity and `gh auth setup-git`'s credential helper — lands in the
# directory the volume mounts instead of in the writable layer that --rebuild throws away.
#
# Nothing about that is visible in either file, and getting it wrong fails NOWHERE: setup would
# work perfectly and a student would silently lose their identity the first time staff shipped a
# fix. So it is asserted by doing it and asking git where it went.
assert_ok "gitconfig:xdg-file-exists-empty" sh -c \
    "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -f /home/student/.config/git/config && ! test -s /home/student/.config/git/config'"
assert_fail "gitconfig:no-home-gitconfig" sh -c \
    "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -e /home/student/.gitconfig'"
assert_contains "gitconfig:global-writes-land-in-the-volume-path" \
    "/home/student/.config/git/config" \
    "$(R 'git config --global user.name Probe >/dev/null 2>&1; git config --global --show-origin user.name')"
assert_fail "gitconfig:global-write-does-not-make-a-home-gitconfig" sh -c \
    "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'git config --global user.name Probe >/dev/null 2>&1; test -e /home/student/.gitconfig'"

# ─── setup-git and the shared presentation layer ───────────────────────────────
# The container's copy of box(), menu() and msg(), plus the script and the prose that use them.
# Checked here rather than only statically because the install is where they can go missing: a
# forgotten line in the Containerfile is invisible in the checkout.
for f in /etc/cs193v/ui.sh /etc/cs193v/setup-git-messages.txt /usr/local/bin/setup-git; do
    assert_ok "setup-git:installed:$f" sh -c \
        "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -s $f'"
done
assert_ok "setup-git:is-executable" sh -c \
    "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -x /usr/local/bin/setup-git'"
assert_ok "setup-git:is-on-the-path" sh -c \
    "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'command -v setup-git >/dev/null'"
# The installed copies parse under the container's own bash, which is the one that will run them.
assert_ok "setup-git:installed-copy-parses" sh -c \
    "$VT_RUN --rm --entrypoint bash '$TEST_IMAGE' -n /usr/local/bin/setup-git"
assert_ok "setup-git:installed-ui-parses" sh -c \
    "$VT_RUN --rm --entrypoint bash '$TEST_IMAGE' -n /etc/cs193v/ui.sh"
# And it really reads the installed prose and the installed helper with no environment help,
# which is the one thing the host-side suites cannot check: they both override those paths.
# BY KEY, out of the catalogue the IMAGE installs. Quoted as "terminal" this was the weakest
# needle in the suite -- the word turns up in half a dozen messages and in plenty of prose that
# is not a message at all -- and the claim is precise: setup-git, with no environment help,
# found /etc/cs193v/messages.txt and rendered err.no-terminal out of it. Read on the host from
# .private/files/, which is the same file the image installs.
assert_says_key "setup-git:reads-the-installed-catalogue" err.no-terminal \
    "$(R 'setup-git </dev/null 2>&1 || true')" "$PRIVATE/files/setup-git-messages.txt"
assert_contains "setup-git:dev-seam-works-in-the-image" "target_name=cs193v-students" \
    "$(R 'setup-git --dev-print-token-url')"

# npm's global prefix points at the student's home so `npm install -g` works without sudo,
# while build-time globals stay in root-owned /usr/local.
assert_eq "npm-prefix-is-in-home" "/home/student/.local" "$(R 'npm config get prefix')"
assert_ok "npm-install-g-needs-no-sudo" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -w /home/student/.local/bin'"

# THE TUNNEL'S HALF OF THE STATE FILE, stood in for. Defined here rather than beside the shortlink
# cases below because open-url reaches shortlink too and needs it first.
#
# THE REAL WATCHER AND THE REAL WRITER, with a loop in place of the supervisor between them: on
# every frame whose `lo` listeners differ from the last one's, it publishes them all as up. So the
# port shortlink asks the kernel for -- which no test can predict -- is confirmed a tick after it
# is bound, by the same --publish the launcher uses, into a file the strict reader then reads. It
# used to be a file marking all 65,535 ports up, which the reader now refuses (#406): the host
# never publishes more than PW_MAX.
#
# ITS OWN `sh -c`, NOT A SUBSHELL. A subshell would carry the command line of the R shell that
# forked it, which names shortlink, and `pgrep -f "[s]hortlink"` below would find it instead of the
# daemon. The file is truncated first, as the watcher does, so the empty file shortlink sees until
# the first publish reads as a tunnel coming up rather than as no tunnel. Ends in a newline, so it
# goes in front of a command with nothing between them.
#
# ONLY THE `sh -c` IN THE BACKGROUND, in braces. A bare `&` at the end of the && list sent the
# whole list there, mkdir and truncation included, so the command after it could run before the
# file existed.
FAKE_TUNNEL='mkdir -p '"$PORTS_STATE_DIR"' && : > '"$PORTS_STATE"' && { sh -c '"'"'cs193v-portwatch --watch 1 | while read -r l; do case "$l" in "BEGIN "*) up="" ;; *:lo) up="${up:+$up,}$l" ;; END) [ "$up" = "${last-}" ] || { cs193v-portwatch --publish state=healthy floor=1024 "up=$up" refused= && last="$up"; } ;; esac; done'"'"' >/dev/null 2>&1 & }
'
# AND ITS OPPOSITE: a tunnel that is up and has confirmed nothing, so shortlink waits and is never
# told yes. Through the real --publish too.
# READ BACK, NOT ASSUMED (#551), through the reader shortlink uses: its exit status and the whole
# file on one line, which every caller matches against $FAKE_HEALTHY_SAID. With no file shortlink
# takes the no-tunnel path and degrades at once, so a publish that failed, a file that went missing
# or a different file would quietly turn a caller into another case.
FAKE_HEALTHY='cs193v-portwatch --publish state=healthy floor=1024 up= refused=; fh=$(cs193v-portwatch --state); fh_rc=$?; echo "fake-healthy=$fh_rc [$(printf "%s" "$fh" | tr "\t\n" " |")]"'
FAKE_HEALTHY_SAID='^fake-healthy=0 \[state healthy\|floor 1024\]$'

# wait_until FOR THE THROWAWAY'S OWN SHELL (#552), on lib/assert.sh's terms: SECS is a failure
# ceiling, not a delay a passing run pays. The host's cannot reach inside R, and the cases that use
# this wait on something only the container can see. `refused URL` is what two of them wait for:
# nothing listening there any more. Ends in a newline, like $FAKE_TUNNEL.
IN_WAIT_UNTIL='wait_until() { wu_end=$(( $(date +%s) + $1 )); shift; until "$@"; do [ "$(date +%s)" -le "$wu_end" ] || return 1; sleep 0.05; done; }
refused() { [ "$(curl -s -o /dev/null -w "%{http_code}" --max-time 1 "$1")" = 000 ]; }
'

# ─── the $BROWSER stub ─────────────────────────────────────────────────────────
# Without it, `gh auth login` and `claude /login` leave a student
# staring at a prompt that never returns.
out="$(R '/usr/local/bin/open-url https://example.com/verify?code=ABCD')"
assert_contains "helper:open-url-prints-the-url" "https://example.com/verify?code=ABCD" "$out"
assert_contains "helper:open-url-explains-why"   "no browser" "$out"
assert_fail "helper:open-url-needs-an-argument" \
            sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c '/usr/local/bin/open-url'"
# THE STUB'S TWO ASSERTIONS ABOVE RUN WITH NO STATE FILE, and that is load-bearing rather than
# incidental: $VT_RUN is a bare `podman run` with no tunnel behind it, so
# /tmp/cs193v-volatile/ports does not exist, shortlink has nothing to tell it a port is reachable,
# degrades to printing its argument, and open-url prints exactly what it always did. That is the
# contract every caller of shortlink leans on to need no conditional of its own.
# THE FAKE TUNNEL'S FILE IS THERE BEFORE THE NEXT COMMAND RUNS, or shortlink can look first, read
# "no tunnel" and print the long URL: a case that fails only under load. Asked in the container of
# the first case that leans on it.
out="$(R "$FAKE_TUNNEL"'test -e '"$PORTS_STATE"' && echo present || echo absent
/usr/local/bin/open-url https://example.com/verify?code=ABCD')"
assert_contains "harness:the-fake-tunnel-has-a-file-before-it-returns" "present" "$out"
assert_match "helper:open-url-shortens-when-a-port-is-forwarded" \
             "http://localhost:[0-9]+/magic-link" "$out"
assert_not_contains "helper:open-url-shortened-hides-the-long-url" \
                    "example.com/verify" "$out"
assert_contains "helper:open-url-shortened-says-it-expires" "15 minutes" "$out"

# ─── xdg-open, for the tools that never look at $BROWSER  (issue #609) ─────────
# `cf auth login` is one: it spawns xdg-open by name. A link has to get exactly what open-url gives
# it, and anything else has to be refused in words, because there is nothing in here to open it with.
#
# ONE CONTAINER for every case, like the gesture dump below, with the two variables the launcher
# publishes. Each answer is under its own `== NAME`, with the status on its last line. stdout is
# dropped rather than merged, so a message that moved there is gone.
xo_dump="$(R 'export CS193V_HOST_OS=macos CS193V_HOST_PROJECTS=/PUB/projects
xo() { echo "== $1"; shift; xdg-open "$@" 2>&1 >/dev/null; echo "rc=$?"; }
link="https://example.com/verify?code=ABCD"
echo "== open-url"; open-url "$link"
echo "== link";     xdg-open "$link"
mkdir -p lab1 ~/projects-old
touch "lab1/my page.html" notes:1.txt /tmp/report.html
ln -s /tmp/report.html link.html
xo file          "lab1/my page.html"
xo file-url      "file:///home/student/projects/lab1/my%20page.html#top"
xo folder        .
xo symlink       link.html
xo sibling       ~/projects-old
xo mailto        mailto:someone@example.com
xo missing       nope.html
xo missing-colon "my notes: draft.txt"
xo colon         notes:1.txt
xo none
echo "print(1)" > types.py
xo shadowed      "file:///home/student/projects/lab1/my%20page.html#top"')"
xo_said() { printf '%s\n' "$xo_dump" | awk -v want="== $1" '/^== / { f = ($0 == want); next } f'; }

xo_want="$(xo_said open-url)"
assert_contains "xdg-open:open-url-answered-the-control" "https://example.com/verify?code=ABCD" "$xo_want"
assert_eq "xdg-open:a-link-gets-what-open-url-gives-it" "$xo_want" "$(xo_said link)"

# A file in ~/projects is on the student's computer too, so the answer is where. The file's place
# in the folder and the folder itself are separate lines: joined, they would be no path on Windows.
out="$(xo_said file)"
assert_match    "xdg-open:a-project-file-is-named-within-the-folder" '^    lab1/my page\.html$' "$out"
assert_match    "xdg-open:and-the-folder-is-named-on-its-own"        '^    /PUB/projects$'       "$out"
assert_contains "xdg-open:and-says-how-to-get-there" "${CS193V_OPEN_MACOS:-NO-STRING}" "$out"
assert_match    "xdg-open:and-does-not-claim-to-have-opened-it" '^rc=4$' "$out"
# The same file as a file:// URL, escaped and with a fragment, is the same answer.
assert_eq "xdg-open:a-file-url-is-the-file-it-names" "$out" "$(xo_said file-url)"
# ...and still is beside a student's own types.py, which python3 -c would import as the real one.
assert_eq "xdg-open:a-students-module-is-not-run" "$out" "$(xo_said shadowed)"
# The folder itself has no place within the folder to name, so its sentence ends without a colon.
out="$(xo_said folder)"
assert_match "xdg-open:the-projects-folder-is-named" '^    /PUB/projects$' "$out"
assert_match "xdg-open:and-nothing-is-named-within-it" 'in your projects folder$' "$out"

# ONLY WHAT IS REALLY IN THE FOLDER IS PROMISED TO BE ON THEIR COMPUTER. The symlink is the case
# that looks as if it is and is not; projects-old is the one a bare prefix match would take.
out="$(xo_said symlink)"
assert_match        "xdg-open:a-file-elsewhere-is-named-where-it-really-is" '^    /tmp/report\.html$' "$out"
assert_says         "xdg-open:and-is-said-to-be-only-in-the-container" "exists only in the container" "$out"
assert_not_contains "xdg-open:and-is-not-promised-on-their-computer" "/PUB/projects" "$out"
assert_match        "xdg-open:and-is-not-opened" '^rc=4$' "$out"
assert_says "xdg-open:a-sibling-of-projects-is-not-projects" "exists only in the container" "$(xo_said sibling)"

# A missing file and a link nothing here opens are different mistakes. A colon does not make a link
# of a file that exists, nor of a missing name no scheme could have.
out="$(xo_said mailto)"
assert_contains "xdg-open:another-kind-of-link-is-printed-back" "mailto:someone@example.com" "$out"
assert_match    "xdg-open:and-fails" '^rc=4$' "$out"
assert_match "xdg-open:a-missing-file-is-2"            '^rc=2$' "$(xo_said missing)"
assert_match "xdg-open:a-missing-file-with-a-colon-is-2" '^rc=2$' "$(xo_said missing-colon)"
# By the folder, not the name: a link would be printed back on a line just like the name's.
assert_match "xdg-open:a-file-with-a-colon-is-a-file"  '^    /PUB/projects$' "$(xo_said colon)"
assert_match "xdg-open:no-argument-is-1"               '^rc=1$' "$(xo_said none)"

# ─── the watcher's fault modes, against the host's own gate ───────────────────
# WHY THIS EXISTS AT ALL. The project rule is that malformed data from the container is FATAL and
# never silently ignored, and `cs193v-portwatch --fault` was built so that rule could be asserted
# rather than asserted-about. Until this suite existed, nothing drove it: the gate had a fuzzer
# (17-portparse-fuzz.sh) and the watcher had a fault mode, and the two had never been introduced.
# A rule nothing exercises is a rule that quietly stops being true.
#
# ONE NARROWING, AND IT IS NOT SILENT (#340). After a read that timed out, the lines up to the next
# BEGIN, WARN or ERR are skipped unvalidated -- because those bytes may have been damaged by OUR
# read rather than sent malformed. The skip is bounded (one frame's worth of lines per timeout,
# and six timeouts with nothing accepted between them end the supervisor), it is logged when it
# resumes, and the line that ends it is validated as strictly as ever. None of these faults is
# sent after a timeout, so every verdict below is unchanged.
#
# THE REAL WATCHER AND THE REAL GATE, joined. The fuzzer feeds the gate strings this file's author
# made up; this feeds it bytes the SHIPPED binary actually emits, which is the half that catches
# the two of them drifting apart -- a fault renamed, a frame shape changed, an emit that stopped
# emitting. The gate is sourced the way the launcher sources it, so no behaviour is reimplemented.
# shellcheck source=.private/files/cs193v-ui.sh
. "$PRIVATE/files/cs193v-ui.sh"

# gate_verdict TEXT -> "fatal: REASON" | "accepted: PORTS" | "silent"
# "silent" is the outcome that must never happen: the stream ended with nothing accepted and
# nothing rejected, which is the failure mode the whole rule is against.
gate_verdict() {
    local line rc out="silent"
    dynports_reset
    while IFS= read -r line; do
        dynports_line "$line"; rc=$?
        [ "$rc" = 2 ] && { printf 'fatal: %s' "$DYNPORTS_FATAL"; return 0; }
        [ "$rc" = 1 ] && out="accepted: $DYNPORTS_FRAME"
    done <<EOF
$1
EOF
    printf '%s' "$out"
}
fault_out() { R "cs193v-portwatch --fault $1"; }

# ONE CASE PER FAULT, and each asserts the REASON rather than just that something failed. A fatal
# with the wrong diagnosis is how a TA spends an afternoon on the wrong subsystem -- the same
# argument quoted() was added for.
assert_eq "fault:a-wrong-protocol-version-is-fatal" \
          "fatal: bad handshake: cs193v-portwatch\\ 99" "$(gate_verdict "$(fault_out handshake)")"
assert_eq "fault:a-nested-BEGIN-is-fatal" \
          "fatal: BEGIN inside a frame" "$(gate_verdict "$(fault_out nested-begin)")"
assert_eq "fault:a-count-that-does-not-match-is-fatal" \
          "fatal: declared 3, saw 1" "$(gate_verdict "$(fault_out bad-count)")"
assert_eq "fault:an-unknown-address-class-is-fatal" \
          "fatal: unknown class: wat" "$(gate_verdict "$(fault_out bad-record)")"
# THE OCTAL ONE IS THE SECURITY CASE, not a formatting nicety: `03000` passes a digits-only test
# and `[ 03000 -ge 1024 ]` evaluates it as OCTAL 1536, while ssh would parse the string as decimal
# 3000 -- validate one port, forward another.
assert_eq "fault:a-non-canonical-port-is-fatal" \
          "fatal: non-canonical port: 03000" "$(gate_verdict "$(fault_out octal)")"
assert_eq "fault:a-record-outside-a-frame-is-fatal" \
          "fatal: line outside a frame: 3000:lo" "$(gate_verdict "$(fault_out stray)")"
assert_eq "fault:an-ERR-line-stops-the-supervisor" \
          "fatal: the watcher stopped: deliberate-fault" "$(gate_verdict "$(fault_out err)")"

# AND A GOOD FRAME IS STILL ACCEPTED, or every assertion above is satisfied by a gate that rejects
# everything -- the property a fault suite most easily forgets to state.
assert_eq "fault:a-well-formed-frame-is-still-accepted" "accepted: 3000:lo 5173:any" \
          "$(gate_verdict "$(printf '%s\n' 'cs193v-portwatch 1' 'BEGIN 2' '3000:lo' '5173:any' 'END')")"

# THE REAL WATCHER'S OWN OUTPUT IS ACCEPTED TOO. Everything above drives a deliberately broken
# emitter; this drives the one that ships, so a change to the frame shape fails here rather than
# on a student's machine.
#
# `--watch`, NOT `--once`, and the difference is the whole point of the assertion: --once prints
# the raw set for a human and for the Containerfile's build check, while --watch is the only mode
# that speaks the protocol. Written against --once first, this failed -- correctly -- because a
# bare `8099:lo` is not a frame. Three seconds is three frames; `timeout` then cuts the stream,
# possibly mid-frame, which is exactly the EOF-inside-a-frame case the gate must shrug off.
watch_out="$(R 'timeout 3 cs193v-portwatch --watch 1')"
record "fault:the-shipped-watcher-frame" "$(printf '%s' "$watch_out" | do_tr '\n' '|')"
assert_match "fault:the-shipped-watcher-emits-a-frame-the-gate-accepts" "^accepted:" \
             "$(gate_verdict "$watch_out")"

# ─── shortlink  (issue #67) ────────────────────────────────────────────────────
# ENTIRELY INSIDE ONE THROWAWAY CONTAINER, and that is not a shortcut: a fresh container has its
# own network namespace, so every port in it is free and the curl that proves the redirect can run
# beside the server that serves it. Nothing here needs the tunnel, which is what 60-container.sh
# is for -- the half only a real container and a real host can answer is whether the port is
# reachable from OUTSIDE, and it is the only shortlink assertion that lives there.
#
# `sl` runs a whole shell line with $FAKE_TUNNEL standing in for the tunnel's half of the state
# file. There is no tunnel in a throwaway container and no way to raise one, but shortlink does not
# need a tunnel -- it needs to be told a port is forwarded, and that is a file, written by the same
# watcher and the same --publish the real one uses. The case where a port is NOT confirmed is
# asserted separately below.
#
# THE ASSERTIONS THIS REPLACED WERE ABOUT A LIST -- highest-first, comma-separated, malformed
# chunk skipped. There is no list to parse any more, so they are gone rather than adapted; what
# took their place is the property they were standing in for, which is that the port shortlink
# prints is one it has been told is reachable.
sl() { R "$FAKE_TUNNEL$1"; }

assert_ok "shortlink:help-answers" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c '/usr/local/bin/shortlink --help > /dev/null'"

# THE PORT IT PRINTS IS ONE IT WAS TOLD IS REACHABLE. "Any free port" on its own would be a bug
# rather than a simplification: a server on a port the tunnel did not carry looks exactly like a
# broken link. So the port is the kernel's choice, but printing it is the state file's decision.
# Read through --state, so the file it confirms is also one the strict reader accepts.
# THE URL AND THE COUNT EACH HAVE A LABEL AND A LINE OF THEIR OWN (#535): through R, $out also
# holds whatever shortlink and --state print to stderr. Unlabelled, a 1 in the port or in the name
# cs193v passed the count, and a URL printed to the wrong stream passed the URL. The brackets make
# the URL the whole of stdout: a second line leaves the first one unclosed.
out="$(sl 'l=$(/usr/local/bin/shortlink https://example.com/a token); echo "url=[$l]"; p=${l##*:}; echo "confirmed=$(cs193v-portwatch --state | grep -c "^up	${p%%/*}	")"')"
assert_match "shortlink:prints-a-short-url" "^url=\[http://localhost:[0-9]+/token\]$" "$out"
assert_match "shortlink:the-port-it-printed-was-confirmed" "^confirmed=1$" "$out"

# AND IT WILL NOT PRINT ONE IT WAS NOT TOLD ABOUT. The mirror image, and the assertion that stops
# the group above passing for a shortlink that ignores the file entirely: with a state file that
# is present, healthy and simply never mentions the port, it must degrade rather than guess.
# AND IT WAITS FIRST (#551). The wait is the one thing that tells this path from no file at all,
# which also prints the input and exits 3, but at once. The 9 is a floor: CONFIRM_TIMEOUT is 10s,
# and load only adds to it. What it printed is read from stdout alone, in brackets, as
# prints-a-short-url reads it (#563).
out="$(R "$FAKE_HEALTHY"'; t0=$(date +%s); o=$(/usr/local/bin/shortlink https://example.com/unconfirmed); rc=$?; echo "rc=$rc out=[$o] took=$(( $(date +%s) - t0 ))"')"
assert_match "harness:fake-healthy-reads-back:unconfirmed" "$FAKE_HEALTHY_SAID" "$out"
assert_contains "shortlink:an-unconfirmed-port-degrades"  "out=[https://example.com/unconfirmed]" "$out"
assert_match "shortlink:an-unconfirmed-port-exits-3"   "^rc=3 " "$out"
assert_match "shortlink:an-unconfirmed-port-waits-out-the-timeout" "took=(9|[1-9][0-9]+)$" "$out"

# THE DEGRADATION, asserted in both of its shapes: no state file at all, and one that never
# confirms. Both print the input and exit 3, because a caller must be able to print the answer
# unconditionally. Stdout alone, in brackets (#563).
out="$(R 'o=$(/usr/local/bin/shortlink https://example.com/plain); rc=$?; echo "rc=$rc out=[$o]"')"
assert_contains "shortlink:no-ports-prints-the-input" "out=[https://example.com/plain]" "$out"
assert_match "shortlink:no-ports-exits-3" "^rc=3 " "$out"

# ─── --state, the installed binary  (#516) ─────────────────────────────────────
# The reader doctor and shortlink go through, against the real file in a real container: no file,
# an empty one, one --publish wrote (printed byte for byte -- the sentinel keeps the final newline
# that $( ) would strip), and one the reader refuses, with its reason. Then shortlink on that last
# file, in the same container.
out="$(R 'cs193v-portwatch --state; echo "none=$?"
          mkdir -p '"$PORTS_STATE_DIR"' && : > '"$PORTS_STATE"'
          cs193v-portwatch --state; echo "empty=$?"
          cs193v-portwatch --publish state=healthy floor=1024 up=3000:lo refused=8080:busy
          a=$(cs193v-portwatch --state; echo "rc=$?."); b=$(cat '"$PORTS_STATE"'; echo "rc=0.")
          [ "$a" = "$b" ] && echo "published=same" || echo "published=[$a] file=[$b]"
          printf "state\thealthy\n" > '"$PORTS_STATE"'
          cs193v-portwatch --state; echo "refused=$?"
          t0=$(date +%s)
          o=$(/usr/local/bin/shortlink https://example.com/refused token); rc=$?
          echo "rc=$rc out=[$o] took=$(( $(date +%s) - t0 ))"')"
assert_contains "statecmd:no-file-is-4"           "none=4"     "$out"
assert_contains "statecmd:an-empty-file-is-3"     "empty=3"    "$out"
assert_contains "statecmd:prints-what-was-published" "published=same" "$out"
assert_contains "statecmd:a-refused-file-is-5"    "refused=5"  "$out"
assert_contains "statecmd:a-refused-file-says-why" "cs193v-portwatch: line 2 differs from what --publish writes" "$out"
# A FILE THE READER REFUSES ENDS shortlink's WAIT AT ONCE (#516): that healthy file with no floor
# line, which shortlink once read and polled for its full CONFIRM_TIMEOUT. Every publish renames a
# complete file into place, so a bad one will not mend. The 5 is a failure ceiling: a shortlink
# that kept waiting takes the full 10s.
assert_contains "shortlink:a-refused-file-degrades"  "rc=3 out=[https://example.com/refused]" "$out"
assert_match    "shortlink:a-refused-file-ends-the-wait" "took=[0-4]$" "$out"

# ─── the redirect itself ───────────────────────────────────────────────────────
# ONE SHELL LINE PER CASE because the server has to still be running when curl asks. -D- keeps the
# headers, which is where everything worth asserting is.
out="$(sl 'l=$(/usr/local/bin/shortlink "https://github.com/settings/personal-access-tokens/new?name=CS193V&contents=write" token); curl -sD- -o /dev/null --max-time 5 "$l"')"
assert_match "shortlink:answers-302"   "^HTTP/1[.]. 302" "$out"
assert_contains "shortlink:sends-the-location" \
                "Location: https://github.com/settings/personal-access-tokens/new?name=CS193V&contents=write" "$out"
# 302 AND NOT 301, and no-store beside it. A permanent redirect is remembered per origin and path
# for months, and these ports get reused -- by the next shortlink and by the student's own
# projects. A 301 here would silently send a later project's route to GitHub with nothing anywhere
# to explain it.
assert_not_match "shortlink:never-301" "^HTTP/1[.]. 301" "$out"
assert_contains  "shortlink:forbids-caching" "Cache-Control: no-store" "$out"

# SERVES REPEATEDLY, which is the whole reason it is not a one-shot. A browser opening one URL
# preconnects speculatively and asks for /favicon.ico, and a student double-clicks and presses
# Back -- a server that closed after its first response would spend it on none of those.
out="$(sl 'l=$(/usr/local/bin/shortlink https://example.com/a token); for i in 1 2 3; do curl -s -o /dev/null -w "%{http_code} " --max-time 5 "$l"; done')"
assert_eq "shortlink:redirects-every-time" "302 302 302" "$(printf '%s' "$out" | do_tr -s ' ' | sed 's/ *$//')"

# THE SLUG IS NEVER EMPTY, and `/` is the path it must never serve: the browser keys its cache and
# any service worker on the ORIGIN, which outlives whatever used to listen there, so the one path a
# student's own project is likely to have served is the one we stay off. Nothing routes /magic-link.
# Stdout alone, in brackets (#563).
out="$(sl 'l=$(/usr/local/bin/shortlink https://example.com/a); echo "url=[$l]"; curl -s -o /dev/null -w " root=%{http_code}" --max-time 5 "${l%/*}/"; curl -s -o /dev/null -w " slug=%{http_code}" --max-time 5 "$l"')"
assert_match "shortlink:default-slug-is-magic-link" "^url=\[http://localhost:[0-9]+/magic-link\]$" "$out"
assert_contains "shortlink:bare-root-is-not-served"    "root=404" "$out"
assert_contains "shortlink:default-slug-redirects"     "slug=302" "$out"
out="$(sl 'l=$(/usr/local/bin/shortlink https://example.com/a token); curl -s -o /dev/null -w "%{http_code}" --max-time 5 "${l%/*}/nope"')"
assert_eq "shortlink:unknown-path-is-404" "404" "$out"

# LOOPBACK ONLY. The tunnel's far end is the container's IPv4 loopback, so that is all that is
# needed; the wildcard would additionally publish the redirect on the container's eth0.
# The port is the kernel's, so the listening line is found by asking which port shortlink took
# rather than by naming one.
out="$(sl 'l=$(/usr/local/bin/shortlink https://example.com/a token); p=${l##*:}; ss -ltn | grep ":${p%%/*} "')"
assert_match     "shortlink:binds-loopback"    "127[.]0[.]0[.]1:[0-9]+" "$out"
assert_not_match "shortlink:binds-no-wildcard" "(0[.]0[.]0[.]0|\[::\]):[0-9]+" "$out"

# ─── what a caller needs to be true ───────────────────────────────────────────
# THE ONE BUG THAT PASSES EVERY CHECK MADE BY HAND. `link=$(shortlink ...)` reads the pipe until
# EOF and only then waits for the child, and EOF arrives when the LAST descriptor on the write end
# closes -- so a server that inherited fd 1 hangs the caller forever, whatever its parent does.
# Run at a prompt, stdout is a tty, nobody reads to EOF, and it returns instantly. This is the
# only place that difference is visible, so `timeout` is the assertion.
out="$(sl 'timeout 10 sh -c "l=\$(/usr/local/bin/shortlink https://example.com/a token); echo returned=\$l"')"
assert_match "shortlink:command-substitution-returns" "returned=http://localhost:[0-9]+/token" "$out"

# ITS OWN SESSION, so a Ctrl-C in the caller's foreground process group does not take the link
# down at the moment the student is about to click it. Compared against the shell that started it
# rather than to a literal: what matters is that they differ.
# THE PID COMES FROM pgrep NOW, because --pidfile is gone -- and finding it takes more than the
# usual `[s]hortlink` bracket trick. That trick stops the PATTERN matching itself; it does nothing
# about the fact that sl() runs its argument through `sh -c`, so the shell's OWN command line
# contains the literal `/usr/local/bin/shortlink https://...` it is about to run. Measured: pgrep
# returns pid 1 (that shell) and pid 7 (the daemon), in that order, so `head -1` picked the shell
# and compared it against itself. Excluding $$ is what leaves the daemon.
# NO WAIT BEFORE pgrep (#552): detach() waits for the middle child, which exits only once it has
# forked the daemon, so the daemon is there before shortlink prints.
out="$(sl 'dpid=""; /usr/local/bin/shortlink https://example.com/a token > /dev/null; dpid=$(pgrep -f "[s]hortlink" | grep -vx "$$" | head -1); echo "dpid=${dpid:-none} daemon=$(ps -o sid= -p "${dpid:-1}" | tr -d " ") caller=$(ps -o sid= -p $$ | tr -d " ")"')"
record "shortlink:sessions" "$out"
# FOUND FIRST, or the comparison below is vacuous: with no pid, `daemon=` is empty, the "they are
# equal" pattern cannot match, and the assertion reports green having measured nothing. Issue #79.
assert_match "shortlink:the-daemon-is-findable" "dpid=[0-9]+" "$out"
# The two numbers have to DIFFER, so the assertion is that the "they are equal" pattern matched
# nothing. Comparing them any other way would need the values in the suite, and they only exist
# inside the container.
assert_eq "shortlink:runs-in-its-own-session" "" \
          "$(printf '%s' "$out" | sed -n 's/.*daemon=\([0-9]*\) caller=\1$/SAME/p')"

# A SIGNAL STOPS IT AND THE LINK STOPS ANSWERING. This used to be asserted through --pidfile;
# the flag is gone but the property is not, and it is the one the test suite's own cleanup leans
# on -- clean_vt_processes pkills shortlink between suites precisely so a detached server cannot
# hold a forwarded port into the next one. There is no signal handler behind this any more, and
# that is the point: the default disposition ends the process, the kernel closes the listener.
# KILLED BY PID, not by pattern, for the reason above: `pkill -f "[s]hortlink"` would also signal
# the shell running this, whose command line carries the same string. That happens to be harmless
# -- the kernel drops signals to a PID namespace's init unless it has installed a handler, and sh
# has not -- but depending on that is depending on something this test is not about.
# THE DEATH IS WAITED FOR, NOT SLEPT ON (#552), and the 10 is a ceiling: the case polls until
# nothing answers on the port, then asks once more for the record.
out="$(sl "$IN_WAIT_UNTIL"'l=$(/usr/local/bin/shortlink https://example.com/a token); kill "$(pgrep -f "[s]hortlink" | grep -vx "$$" | head -1)"; wait_until 10 refused "$l"; echo "gone=$(curl -s -o /dev/null -w "%{http_code}" --max-time 3 "$l")"')"
assert_contains "shortlink:a-signal-stops-it" "gone=000" "$out"

# AND IT LETS GO ON ITS OWN, so nothing depends on a caller remembering. --timeout 1 rather than
# waiting out the real 900s default. Waited for, with 10 as a ceiling (#552): serve() looks at its
# deadline only between one-second polls, so the 3 s this used to sleep was a guess.
out="$(sl "$IN_WAIT_UNTIL"'l=$(/usr/local/bin/shortlink https://example.com/a --timeout 1 token); wait_until 10 refused "$l"; curl -s -o /dev/null -w "%{http_code}" --max-time 3 "$l"')"
assert_eq "shortlink:timeout-releases-the-port" "000" "$out"

# ─── --served-file, the "they clicked it" signal  (issue #85) ──────────────────
# open-url puts a box on screen naming the link and needs to take it down again the moment the
# student actually follows it. The server is the only thing that knows: it is what serves the
# redirect. So it touches a file, and the box watches for it.
#
# WHY THE FLAG IS NAMED FOR WHAT SHORTLINK DOES rather than for what open-url wants it for:
# "touch PATH when the first redirect is served" is a fact about this server, and it keeps
# shortlink knowing nothing about popups. It reports; the caller decides what it means.
#
# THE FIRST ASSERTION IS THE ONE THAT MATTERS, and it is the negative. A file created when the
# server STARTS would satisfy "it exists after a click" every time while signalling nothing --
# the box would close the instant it opened, and the suite would be green. So: absent while the
# server is up and unvisited, present after exactly one request.
# THE SECOND BEFORE before= STAYS FIXED (#552): it proves an absence, room for a server that
# wrongly touched the file at start to have done it, and a poll for an absence passes at once.
# None after the curl: the file is made before the response is sent, so it is there when curl
# returns, and a server that made it later fails here instead of racing.
out="$(sl 'l=$(/usr/local/bin/shortlink https://example.com/a --served-file /tmp/hit token); sleep 1; test -e /tmp/hit && echo before=present || echo before=absent; curl -s -o /dev/null --max-time 5 "$l"; test -e /tmp/hit && echo after=present || echo after=absent')"
assert_contains "shortlink:served-file-absent-until-visited" "before=absent" "$out"
assert_contains "shortlink:served-file-appears-when-served"  "after=present" "$out"

# A request to a path that is NOT the slug is a 404 and must not count as a click. Otherwise a
# browser asking this origin for /favicon.ico takes the box down before the student has read it.
# The second after the 404 is an absence proved, so it stays fixed (#552).
out="$(sl 'l=$(/usr/local/bin/shortlink https://example.com/a --served-file /tmp/h2 token); curl -s -o /dev/null --max-time 5 "${l%/*}/favicon.ico"; sleep 1; test -e /tmp/h2 && echo present || echo absent')"
assert_eq "shortlink:a-404-is-not-a-click" "absent" "$out"

# The link keeps working afterwards. Collapsing "served once" into "server exits" would have
# saved this flag, but then a prefetch or a retry would kill the link before the student
# arrived -- see shortlink:redirects-every-time above, which this must not contradict.
# The second between the requests is an absence proved, room for a server that wrongly exits
# after its first response to have gone, so it stays fixed (#552).
out="$(sl 'l=$(/usr/local/bin/shortlink https://example.com/a --served-file /tmp/h3 token); curl -s -o /dev/null --max-time 5 "$l"; sleep 1; curl -s -o /dev/null -w "%{http_code}" --max-time 5 "$l"')"
assert_eq "shortlink:still-serves-after-the-first-hit" "302" "$out"

# CONCURRENT CALLS CANNOT COLLIDE, because binding IS the free-port test -- never check and then
# bind, which two racing callers would both pass. Each caller's stdout alone, in brackets (#563).
out="$(sl 'for s in one two three; do echo "url=[$(/usr/local/bin/shortlink https://example.com/$s $s)]"; done')"
assert_eq "shortlink:three-callers-get-three-ports" "3" \
          "$(printf '%s' "$out" | grep -cE '^url=\[http://localhost:[0-9]+/(one|two|three)\]$')"
assert_eq "shortlink:those-ports-are-distinct" "3" \
          "$(printf '%s' "$out" | sed -n 's|^url=\[http://localhost:\([0-9]*\)/[a-z]*]$|\1|p' | sort -u | grep -c .)"

# ─── what it refuses ──────────────────────────────────────────────────────────
# THIS IS AN OPEN REDIRECTOR BY DESIGN and its argument reaches a response header, so the two
# things that must not get through are a scheme a browser should not be sent to and a newline,
# which would end the Location header and let the rest of the argument write headers of its own.
for bad in 'file:///etc/passwd' 'javascript:alert(1)' 'notaurl'; do
    assert_eq "shortlink:refuses-$bad" "2" \
              "$(R "/usr/local/bin/shortlink '$bad' > /dev/null 2>&1; echo \$?")"
done
assert_eq "shortlink:refuses-a-newline-in-the-url" "2" \
          "$(R "/usr/local/bin/shortlink \"\$(printf 'https://x.example/a\\r\\nX-Evil: 1')\" > /dev/null 2>&1; echo \$?")"
assert_eq "shortlink:refuses-a-slug-with-a-slash" "2" \
          "$(R "/usr/local/bin/shortlink https://example.com/a 'has/slash' > /dev/null 2>&1; echo \$?")"

# ─── --cancel-file, the "never mind" signal ───────────────────────────────────
# WHY THIS EXISTS AT ALL. open-url raises its box BEFORE the link exists, so a student can
# dismiss it while shortlink is still waiting to be told the tunnel carried its port -- and at
# that moment the port is held by THIS process, pre-detach, with no daemon and no pid anywhere
# for anyone to kill. A file is the only handle there is, and shortlink is already polling.
#
# THE PORT COMING BACK IS THE ASSERTION, not the exit status. A cancel that returned 4 and left a
# listener behind would satisfy the obvious check and still hold a forwarded host port for the
# full fifteen minutes, which is the entire thing this is for.
out="$(sl 'touch /tmp/c1; /usr/local/bin/shortlink https://example.com/a --cancel-file /tmp/c1 token; echo "rc=$?"')"
record "shortlink:cancel-before" "$(printf '%s' "$out" | do_tr '\n' '|')"
assert_eq "shortlink:a-cancel-file-stops-it" "rc=4" "$out"

# A cancel that arrives DURING the wait, which is the shape a keypress really has. The state
# file says the tunnel is healthy but says nothing about any port, so await_verdict polls for its
# full CONFIRM_TIMEOUT -- and the cancel has to cut that short. Deliberately NOT $FAKE_TUNNEL:
# with the port confirmed a tick after it is bound there is barely a wait to interrupt.
# THE CANCEL GOES IN ONCE shortlink HOLDS ITS PORT, which it does only while it waits (#552). A
# fixed second stood in for that, and when shortlink was slow to start the cancel beat it there
# and this quietly became the cancel-before case above. held= says the port was taken first.
# THE LISTENERS ARE COUNTED ONLY ONCE ss HAS SUCCEEDED (#558): a failing ss fed `grep -c` nothing,
# and the 0 it printed is the passing answer. AND ALL OF THEM, not only 127.0.0.1: nothing else
# listens in a throwaway, so any listener left after the cancel is one too many.
out="$(R "$IN_WAIT_UNTIL$FAKE_HEALTHY"'
          held() { [ -n "$(ss -Hltn)" ]; }
          ( wait_until 10 held; echo "held=$(ss -Hltn | grep -c .)"; touch /tmp/c2 ) &
          t0=$(date +%s)
          o=$(/usr/local/bin/shortlink https://example.com/a --cancel-file /tmp/c2 token); rc=$?
          echo "rc=$rc took=$(( $(date +%s) - t0 ))s out=[$o]"
          n=$(ss -Hltn) && echo "listeners=$(printf "%s\n" "$n" | grep -c .)"')"
record "shortlink:cancel-during" "$(printf '%s' "$out" | do_tr '\n' '|')"
assert_match "harness:fake-healthy-reads-back:cancel-during" "$FAKE_HEALTHY_SAID" "$out"
assert_match "shortlink:a-cancel-file-lands-while-the-port-is-held" "^held=1$" "$out"
assert_contains "shortlink:a-cancel-file-interrupts-the-wait" "rc=4" "$out"
# NOTHING ON STDOUT is the difference between a cancel and a degradation, and it is what lets
# open-url stay silent rather than printing a URL the student closed the window on.
assert_contains "shortlink:a-cancel-file-prints-nothing"      "out=[]" "$out"
assert_contains "shortlink:a-cancel-file-hands-the-port-back" "listeners=0" "$out"

# ─── the per-terminal gesture strings  (#122, #123, #133) ─────────────────────
# WHAT THIS OWNS. cs193v-platform-messages is the whole per-terminal hint system on the container side: a
# token in, one line of student-facing prose out. The launcher chooses the token (13-term-class.sh
# owns that half), and everything here is about the lookup being total -- because the failure mode
# is not a wrong hint, it is a BLANK one. The linkbox draws its gesture line into a box whose
# height contract counts rows rather than content, so an empty answer ships a box with a hole in
# it and every existing frame assertion still passes.
#
# THE SIX TOKENS ARE apple-terminal, iterm2, vscode, windows-terminal, vte and unknown, and they
# are spelled once -- in the loop below, which is the only thing that reads them. They were also
# held in a GESTURE_TOKENS variable here, which nothing ever read; it was deleted rather than
# excused when #158 put this file under shellcheck.

# EVERY TOKEN x EVERY MODE IS ONE NON-EMPTY LINE, and the widths come back in the same pass.
# ONE CONTAINER, not one per combination: this is 18 lookups plus 6 width measurements, and at a
# throwaway container each that is half a minute of `podman run` to answer a question about a
# case statement. The loop runs INSIDE the image and prints `token mode columns text`, which is
# also the form the width assertion below needs.
#
# Columns, not bytes, measured the way box() measures -- strip UTF-8 continuation bytes and count
# what is left. See the note above dw() in cs193v-ui.sh.
g_dump="$(R 'for tok in apple-terminal iterm2 vscode windows-terminal vte unknown; do
              for mode in --copy --link --correct; do
                out="$(CS193V_TERM_CLASS=$tok CS193V_HOST_OS=macos cs193v-platform-messages $mode)"
                n="$(printf "%s\n" "$out" | grep -c .)"
                cols="$(printf "%s" "$out" | LC_ALL=C awk "{ t=\$0; gsub(/[\200-\277]/,\"\",t); print length(t) }")"
                printf "%s\t%s\t%s\t%s\t%s\n" "$tok" "$mode" "${n:-0}" "${cols:-0}" "$out"
              done
            done')"
record "gesture:dump" "$(printf '%s' "$g_dump" | do_tr '\n' '|')"

g_bad=''
g_wide=''
g_cwide=''
while IFS="$(printf '\t')" read -r gt gm gn gc gtext; do
    [ -n "$gt" ] || continue
    [ -n "$gtext" ]  || g_bad="$g_bad [$gt/$gm empty]"
    [ "$gn" = 1 ]    || g_bad="$g_bad [$gt/$gm is $gn lines]"
    # THE LINK LINE HAS TO FIT THE BOX. cs193v-linkbox prints it as `  %s` inside box()'s FIELD,
    # which is BOX_W - 4 = 67 columns, so the string itself gets 65. One column over and box()
    # wraps it, the frame grows a row, and the popup -- whose height open-url chose before any of
    # this was known -- shows a dead row or scrolls its title off the top.
    if [ "$gm" = --link ] && [ "${gc:-999}" -gt 65 ]; then g_wide="$g_wide [$gt=$gc]"; fi
    # AND THE COPY LINE HAS TO FIT setup-git's PARENTHETICAL, which is a second consumer with a
    # second geometry (#321). It was ungated until then, and #319 records why that was fine while
    # the only reader was a tmux status line -- that is the terminal's own width, so nothing
    # could be too wide for it. setup-git renders this line inside token.byhand, indented five
    # columns under step 1 and wrapped in brackets, against a catalogue hard-wrapped at 76: so
    # 76 less the indent and less the brackets is 69, and 20-messages.sh lints the line at
    # exactly that worst case. One column over and the line wraps on an 80-column terminal,
    # taking a row from a screen measured to have none spare.
    if [ "$gm" = --copy ] && [ "${gc:-999}" -gt 69 ]; then g_cwide="$g_cwide [$gt=$gc]"; fi
done <<GDUMP
$g_dump
GDUMP
assert_eq "gesture:every-token-and-mode-is-one-non-empty-line" "" "$g_bad"
assert_eq "gesture:every-link-line-fits-the-box" "" "$g_wide"
assert_eq "gesture:every-copy-line-fits-setup-gits-parenthetical" "" "$g_cwide"

# THE DEFAULT BRANCH IS THE OLD STRING, BYTE FOR BYTE. This is the assertion that makes the
# change provably a no-op for anyone the resolver cannot identify -- which, since SHIFT is the
# bypass modifier on every terminal deliberately left out of the token list, is the majority of
# terminals in existence. If this drifts, a student on kitty or Ghostty starts being told
# something new, and that was never the intent of #122 or #123.
assert_eq "gesture:unknown-is-the-historical-wording" \
    "TO COPY: hold SHIFT and drag, then CTRL+SHIFT+C (CMD+C on a Mac)." \
    "$(R 'CS193V_TERM_CLASS=unknown CS193V_HOST_OS=macos cs193v-platform-messages --copy')"

# AN UNRECOGNISED TOKEN MUST BEHAVE LIKE `unknown`, not like nothing. The launcher only ever
# emits the six, but the image and the launcher are versioned separately -- a student running an
# old image against a new launcher is exactly the case that produces a token this file has never
# heard of, and a blank hint is the one outcome that must not happen.
assert_eq "gesture:an-unknown-token-degrades-to-the-default" \
    "$(R 'CS193V_TERM_CLASS=unknown CS193V_HOST_OS=macos cs193v-platform-messages --copy')" \
    "$(R 'CS193V_TERM_CLASS=some-future-terminal CS193V_HOST_OS=macos cs193v-platform-messages --copy')"
assert_eq "gesture:an-empty-token-degrades-to-the-default" \
    "$(R 'CS193V_TERM_CLASS=unknown CS193V_HOST_OS=macos cs193v-platform-messages --copy')" \
    "$(R 'cs193v-platform-messages --copy')"

# ─── the rows where the generic answer is WRONG ────────────────────────────────
# These three are the entire reason the feature exists, so they are asserted by content and not
# just by shape. Terminal.app and macOS VS Code have NO bypass modifier -- SHIFT is encoded into
# the mouse report and forwarded to tmux, measured on Terminal.app 470.2 -- and iTerm2 uses
# Option, where SHIFT extends an existing selection instead of bypassing. Everywhere else SHIFT
# is right and `unknown` already says so.
assert_contains "gesture:apple-terminal-names-fn" "FN" \
    "$(R 'CS193V_TERM_CLASS=apple-terminal CS193V_HOST_OS=macos cs193v-platform-messages --copy')"
assert_not_contains "gesture:apple-terminal-does-not-name-shift" "SHIFT" \
    "$(R 'CS193V_TERM_CLASS=apple-terminal CS193V_HOST_OS=macos cs193v-platform-messages --copy')"
assert_contains "gesture:iterm2-names-option" "OPTION" \
    "$(R 'CS193V_TERM_CLASS=iterm2 CS193V_HOST_OS=macos cs193v-platform-messages --copy')"
assert_not_contains "gesture:iterm2-does-not-name-shift" "SHIFT" \
    "$(R 'CS193V_TERM_CLASS=iterm2 CS193V_HOST_OS=macos cs193v-platform-messages --copy')"

# VS CODE IS THE ONE TOKEN THAT SPLITS ON THE OS, which is why the host forwards the platform as
# well as the terminal. On macOS it has no bypass at all until the student changes a setting; on
# Windows and Linux xterm.js falls through to plain Shift. (VS Code's own documentation says Alt
# for Windows and Linux and is wrong -- the source returns event.shiftKey.)
assert_ne "gesture:vscode-differs-by-os" \
    "$(R 'CS193V_TERM_CLASS=vscode CS193V_HOST_OS=macos cs193v-platform-messages --copy')" \
    "$(R 'CS193V_TERM_CLASS=vscode CS193V_HOST_OS=linux cs193v-platform-messages --copy')"
assert_contains "gesture:vscode-on-linux-names-shift" "SHIFT" \
    "$(R 'CS193V_TERM_CLASS=vscode CS193V_HOST_OS=linux cs193v-platform-messages --copy')"
# AND `wsl` LANDS WHERE `linux` DOES, which is worth its own line because `wsl` is the value that
# actually OCCURS on the platform this arm exists for. platform() returns `wsl` and not `linux`
# on every Windows machine -- containers share the WSL kernel and /proc/version says microsoft --
# so a student on Windows never produces the string tested above. The arm is written `macos` vs
# `*`, so the two agree today; asserting it is what stops a future third arm from being added for
# `linux` alone and silently dropping every Windows student onto the macOS wording.
assert_eq "gesture:vscode-on-wsl-matches-linux" \
    "$(R 'CS193V_TERM_CLASS=vscode CS193V_HOST_OS=linux cs193v-platform-messages --copy')" \
    "$(R 'CS193V_TERM_CLASS=vscode CS193V_HOST_OS=wsl   cs193v-platform-messages --copy')"
# AND THE LINK ARM ON THE SAME OS, because the dump below runs macos only. `link` is one of the
# two arms that split on the platform, so the vscode/linux string is in no other assertion here
# and the set check cannot see it. VS Code may well open a link on CTRL+click -- xterm.js
# activates links from a listener the mouse-report path does not stop, the same shape of argument
# that Windows Terminal's row now rests on -- but VS CODE HAS STILL NOT BEEN RUN, and source
# alone has never been enough for a row that names a gesture on a terminal nobody has tried. So
# it stays gesture-free. See PR #146 and tests/MANUAL.md 8.2, which records what is left.
assert_not_contains "gesture:vscode-on-linux-link-names-no-click" "click" \
    "$(R 'CS193V_TERM_CLASS=vscode CS193V_HOST_OS=linux cs193v-platform-messages --link')"

# THE ROWS THAT NAME A CLICK, AND THE KINDS OF EVIDENCE UNDER THEM -- which are not all the same
# strength, and the file says which is which rather than letting one token hide the difference.
#
#   apple-terminal   HARDWARE. Apple documents plain CMD+double-click ("Hold down the Command key
#                    and double-click the URL"); under mouse reporting that is dead, and
#                    FN+CMD+double-click is what actually opened a link -- confirmed by a local
#                    HTTP server receiving the request, not by eye.
#   vte              HARDWARE on Ptyxis 50.1, SOURCE for GNOME Terminal. The weaker half is
#                    labelled as such in cs193v-platform-messages.
#   windows-terminal HARDWARE on Windows Terminal 1.24.11911, Windows 11 26200, measured
#                    2026-09-05 -- CTRL+click opened the browser with modes 1000 and 1006 both
#                    active, which is the condition that matters: if the hyperlink branch ran
#                    after the report was encoded, the bytes would have gone to the pane and no
#                    browser would have opened. SOURCE agrees and predicted it -- the ctrl+click
#                    hyperlink branch sits ahead of _canSendVTMouseInput ("GH#9396: we prioritize
#                    hyper-link over VT mouse events"). See PR #146 and tests/MANUAL.md 8.2.
#
# WHY A CLICK IS DERIVABLE ON THESE AND NOT ELSEWHERE. On all three the terminal's own URL handler
# runs BEFORE the mouse report is encoded -- Ptyxis takes the click in a capture-phase
# GtkGestureClick, GNOME Terminal in a button_press override that returns without chaining to VTE,
# Windows Terminal in a branch that precedes its VT-mouse test -- so this is not the
# bypass-modifier story at all, which is why these rows name ONE modifier and not SHIFT+CTRL.
# Nothing of the sort holds for the terminals still on the gesture-free arm: xterm, foot and
# conhost have no URL detection at all, and Alacritty's URL hint matches on NO modifier so
# holding Shift may suppress it.
assert_contains "gesture:apple-terminal-link-names-the-measured-gesture" "FN+COMMAND+double-click" \
    "$(R 'CS193V_TERM_CLASS=apple-terminal CS193V_HOST_OS=macos cs193v-platform-messages --link')"
assert_contains "gesture:vte-link-names-ctrl-click" "CTRL+click" \
    "$(R 'CS193V_TERM_CLASS=vte CS193V_HOST_OS=macos cs193v-platform-messages --link')"
assert_contains "gesture:windows-terminal-link-names-ctrl-click" "CTRL+click" \
    "$(R 'CS193V_TERM_CLASS=windows-terminal CS193V_HOST_OS=wsl cs193v-platform-messages --link')"
# AND THEY MUST NOT NAME SHIFT IN THE SAME BREATH. Both rows used to read "Hold SHIFT to select
# the link, then paste it in your browser", which is true but is the longer way round; naming
# both would put the harder route first in the one line a student reads.
assert_not_contains "gesture:vte-link-does-not-name-shift" "SHIFT" \
    "$(R 'CS193V_TERM_CLASS=vte CS193V_HOST_OS=macos cs193v-platform-messages --link')"
assert_not_contains "gesture:windows-terminal-link-does-not-name-shift" "SHIFT" \
    "$(R 'CS193V_TERM_CLASS=windows-terminal CS193V_HOST_OS=wsl cs193v-platform-messages --link')"
# ...AND THE COPY ROW STILL DOES, which is the pair worth asserting together: on Windows Terminal
# the link is a CTRL+click and the SELECTION is still a SHIFT+drag, because those are two
# different mechanisms -- an intercepted URL handler and a bypass modifier. Measured in the same
# sitting: SHIFT+drag under modes 1000/1006 printed nothing and highlighted text, so the bypass
# is real. A future reader tidying the two rows into one would break exactly this.
assert_contains "gesture:windows-terminal-copy-still-names-shift" "SHIFT" \
    "$(R 'CS193V_TERM_CLASS=windows-terminal CS193V_HOST_OS=wsl cs193v-platform-messages --copy')"

# NO OTHER TOKEN MAY INVENT A CLICK, which replaces a check that only ever read `unknown`. The
# SET and not the count -- and not a list of names in the ASSERTION NAME either, which goes stale
# exactly the way this file's "EXACTLY ONE TERMINAL" heading and this check's own former
# "only-apple-terminal-and-vte" name did. It also catches the opposite drift -- a row quietly
# LOSING its click -- which an assert_not_contains against one token never could. [Cc]lick
# because a re-worded row capitalising the word is the slip most likely to get through.
g_clicks=''
while IFS="$(printf '\t')" read -r gt gm gn gc gtext; do
    [ "$gm" = --link ] || continue
    case "$gtext" in *[Cc]lick*) g_clicks="$g_clicks $gt" ;; esac
done <<GDUMP
$g_dump
GDUMP
assert_eq "gesture:exactly-the-measured-rows-name-a-click" \
          " apple-terminal windows-terminal vte" "$g_clicks"

# The correction shown when a SHIFT+drag actually reaches tmux -- which only happens on a
# terminal that forwards Shift rather than intercepting it, i.e. exactly where "hold SHIFT" was
# the wrong advice. It must not itself tell the student to hold SHIFT.
g_corr_bad=''
while IFS="$(printf '\t')" read -r gt gm gn gc gtext; do
    [ "$gm" = --correct ] || continue
    case "$gtext" in *"hold SHIFT"*) g_corr_bad="$g_corr_bad [$gt]" ;; esac
done <<GDUMP
$g_dump
GDUMP
assert_eq "gesture:no-correction-tells-you-to-hold-shift-again" "" "$g_corr_bad"

# ─── --hostpath: where the student's own files are, and how they open them (#257) ─────────────
# THE FOURTH MODE, and the only one keyed on the platform alone -- there is no terminal in the
# question. The launcher renders the string (gui_projects_path in cs193v-ui.sh, driven by
# 21-host-paths.sh) and forwards it at create time; this is the half that turns it into something
# an agent can read out to a student.
#
# ONE CONTAINER for the whole matrix, like the gesture dump above and for the same reason.
# CS193V_HOST_PROJECTS is handed in per row rather than taken from the environment, so each
# platform is reachable without a container per platform.
hp_dump="$(R 'for os in macos linux wsl other ""; do
               out="$(CS193V_HOST_OS=$os CS193V_HOST_PROJECTS=/PUB/projects cs193v-platform-messages --hostpath)"
               printf "%s\t%s\n" "${os:-EMPTY}" "$(printf "%s" "$out" | tr "\n" "|")"
             done')"
record "hostpath:dump" "$(printf '%s' "$hp_dump" | do_tr '\n' ' ')"

# EVERY PLATFORM LEADS WITH THE PATH, on its own line. That is the part a student pastes, and on
# Windows it is full of backslashes that must not be wrapped into a sentence.
hp_bad=''
while IFS="$(printf '\t')" read -r ho htext; do
    [ -n "$ho" ] || continue
    case "$htext" in /PUB/projects*) ;; *) hp_bad="$hp_bad [$ho does not lead with the path]" ;; esac
done <<HPDUMP
$hp_dump
HPDUMP
assert_eq "hostpath:every-platform-leads-with-the-path" "" "$hp_bad"

# AND THE ROW COUNT IS THE POLICY. macOS and Windows get a route through a graphical file browser
# because those students are not assumed to know a terminal; Linux gets the path alone, because
# that student is, and naming one of the several Linux file managers would be wrong more often
# than it helped. An unknown platform falls through to Linux's silence rather than guessing.
# THE EXPECTED SENTENCES COME OUT OF files/cs193v-strings.sh, not out of a literal here, for the
# reason that file exists: they are printed by the launcher's `doctor` as well, so a reword has
# one place to happen and this stays green through it while a DELETION still fails. lib/assert.sh
# already sourced them on the HOST with no container in the picture, which is the property that
# file's header asks callers to keep.
#
# GUARDED FIRST, because an empty definition would make both assertions below compare
# "/PUB/projects|" against "/PUB/projects|" and pass having checked no sentence at all.
assert_ne "hostpath:the-shared-strings-were-readable" "" "${CS193V_OPEN_MACOS:-}${CS193V_OPEN_WINDOWS:-}"
assert_eq "hostpath:macos-explains-how-to-open-it" "/PUB/projects|$CS193V_OPEN_MACOS|" \
    "$(R 'CS193V_HOST_OS=macos CS193V_HOST_PROJECTS=/PUB/projects cs193v-platform-messages --hostpath | tr "\n" "|"')"
assert_eq "hostpath:windows-explains-how-to-open-it" "/PUB/projects|$CS193V_OPEN_WINDOWS|" \
    "$(R 'CS193V_HOST_OS=wsl CS193V_HOST_PROJECTS=/PUB/projects cs193v-platform-messages --hostpath | tr "\n" "|"')"
assert_eq "hostpath:linux-is-the-path-alone" "/PUB/projects|" \
    "$(R 'CS193V_HOST_OS=linux CS193V_HOST_PROJECTS=/PUB/projects cs193v-platform-messages --hostpath | tr "\n" "|"')"
assert_eq "hostpath:an-unknown-platform-is-the-path-alone" "/PUB/projects|" \
    "$(R 'CS193V_HOST_OS=some-future-os CS193V_HOST_PROJECTS=/PUB/projects cs193v-platform-messages --hostpath | tr "\n" "|"')"

# NO COMMAND IS EVER SUGGESTED TO A STUDENT, on any platform. `explorer.exe .` is what Microsoft
# documents for this and is shorter than the UNC path -- and it is a command, and it cannot run
# in here anyway, since this container has no Windows interop. A future tidy-up that "helpfully"
# adds one is what this catches.
hp_cmds=''
for hp_os in macos linux wsl other; do
    case "$(R "CS193V_HOST_OS=$hp_os CS193V_HOST_PROJECTS=/PUB/projects cs193v-platform-messages --hostpath")" in
        *explorer.exe*|*xdg-open*|*"open ."*) hp_cmds="$hp_cmds [$hp_os]" ;;
    esac
done
assert_eq "hostpath:no-platform-tells-a-student-to-run-a-command" "" "$hp_cmds"

# AND A CONTAINER THAT WAS NEVER TOLD ANSWERS ANYWAY. Unset is the real state of every container
# made before #257 and of any bare `podman run`, and an empty answer is what teaches an agent to
# stop asking and reason from its own guesses -- which is the failure this mode exists to
# prevent. It must name doctor, which is where the student can still get it.
hp_unset="$(R 'unset CS193V_HOST_PROJECTS; CS193V_HOST_OS=macos cs193v-platform-messages --hostpath')"
assert_ne "hostpath:an-unpublished-path-still-answers" "" "$hp_unset"
assert_contains "hostpath:and-sends-the-student-to-doctor" "cs193v doctor" "$hp_unset"
# ...and does NOT print a path it does not have, which is the way this arm would go wrong.
assert_not_contains "hostpath:and-invents-no-path" "/PUB/projects" "$hp_unset"

# ─── the link box's three frames  (the modal states) ──────────────────────────
# WHY THE FRAMES ARE ASSERTED HERE and not only in the tmux tier: the popup is created with a
# fixed height before any state is known, so the three frames agreeing is a property of the
# RENDERER, and --frame lets a throwaway container settle it without a terminal. The tmux tier
# still owns everything about the box being a box a student can see and click.
#
# Measured the way box() measures, because every other way is wrong somewhere we ship: strip the
# OSC 8 hyperlink and the colour, strip UTF-8 continuation bytes, count what is left. See the
# note above dw() in cs193v-ui.sh, which is where that rule is stated.
lb_widths() {                         # lb_widths TEXT -> the distinct display widths, sorted
    printf '%s\n' "$1" | LC_ALL=C awk '
        { t = $0
          gsub(/\033\]8;;[^\033]*\033\\/, "", t)
          gsub(/\033\[[0-9;?]*[A-Za-z]/, "", t)
          gsub(/[\200-\277]/, "", t)
          print length(t) }' | sort -un | do_tr '\n' ' '
}
lb_chip_row() { printf '%s\n' "$1" | grep -n -F -- '[x]' | head -1 | cut -d: -f1; }

LB_ROWS=''; LB_CHIPS=''
for lbf in initializing ready error; do
    lbtext="$(R "cs193v-linkbox --expires-in 900 --frame $lbf")"
    LB_ROWS="$LB_ROWS $(printf '%s\n' "$lbtext" | grep -c .)"
    LB_CHIPS="$LB_CHIPS $(lb_chip_row "$lbtext")"
    record "linkbox:$lbf-widths" "$(lb_widths "$lbtext")"
    # EVERY ROW EXACTLY 71 COLUMNS, in every state. A frame that breaches the wall by two is
    # what ${#s} produces for a row containing U+25C2 under LC_ALL=C, which this file's own
    # chip row did before cols() replaced it.
    assert_eq "linkbox:$lbf-is-71-columns-wide" "71 " "$(lb_widths "$lbtext")"
    # THE HYPERLINK BELONGS TO ONE FRAME. Applied by a sed with the URL spliced into it; with no
    # URL that expression becomes s||...| and an empty regex in sed REUSES THE PREVIOUS ONE,
    # which measured as the [x] chip being replaced by escape bytes and chip_geometry then
    # failing to find its own click target. This is the check that it never happens again.
    if [ "$lbf" = ready ]; then
        assert_contains "linkbox:ready-carries-the-hyperlink" ']8;;' "$lbtext"
    else
        assert_not_contains "linkbox:$lbf-carries-no-hyperlink" ']8;;' "$lbtext"
    fi
done
record "linkbox:frame-heights" "$LB_ROWS"
# TEN ROWS EACH, AND THE SAME TEN. open-url passes -h before it knows which frame will be drawn:
# one row taller shows a dead row under the bottom border, one row shorter scrolls the title off
# the top. Both seen while prototyping.
assert_eq "linkbox:all-three-frames-are-ten-rows" " 10 10 10" "$LB_ROWS"
# AND THE CHIP IS ON THE SAME ROW IN ALL THREE, because chip_geometry derives the mouse target
# from ONE rendered frame and the box then keeps that target for its whole life. Frames that
# disagreed would leave a live click target sitting where nothing is drawn.
record "linkbox:chip-rows" "$LB_CHIPS"
assert_eq "linkbox:the-chip-is-on-one-row-in-every-frame" " 9 9 9" "$LB_CHIPS"
# The height open-url actually asks for, which has to be that same number.
assert_eq "linkbox:--rows-agrees-with-the-frames" "10" "$(R 'cs193v-linkbox --expires-in 900 --rows')"

# AND THE HEIGHT SURVIVES EVERY TERMINAL TOKEN, which is the assertion #122 needs and the frame
# loop above cannot make: it renders with whatever token the throwaway container inherits, so it
# proves the box is ten rows for exactly one of the six gesture strings. The gesture line is the
# only per-terminal content in the box, and a string one column too long grows the frame by a row
# -- silently, because open-url picked the popup height before any of this was known. So the
# height contract is re-checked once per token, in one container.
LB_TOK="$(R 'for tok in apple-terminal iterm2 vscode windows-terminal vte unknown; do
               for f in initializing ready error; do
                 n="$(CS193V_TERM_CLASS=$tok CS193V_HOST_OS=macos \
                      cs193v-linkbox --expires-in 900 --frame $f | grep -c .)"
                 printf "%s/%s=%s " "$tok" "$f" "$n"
               done
             done')"
record "linkbox:frame-heights-per-token" "$LB_TOK"
assert_not_match "linkbox:ten-rows-for-every-terminal-token" '=(9|11|12|[0-8])( |$)' "$LB_TOK"

# ─── Playwright and its browser ────────────────────────────────────────────────
# The course's test harnesses are browser tests, so the browser is part of the image rather
# than something `npm test` installs on first use. These assert the three things that can
# each ship a broken image while the build still goes green.
PW_CACHE=/home/student/.cache/ms-playwright

record "playwright:cli-version" "$(R 'playwright --version 2>&1')"
assert_ok "playwright:cli-is-installed" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'playwright --version'"

# The FLOOR is asserted, not the exact pin. 1.61.0 is the first playwright whose platform
# table knows ubuntu26.04; older ones resolve this base image to ubuntu24.04 and install a
# browser for a distribution this is not. The exact version is recorded rather than asserted
# because CI is expected to pin versions with --build-arg, and a test that fails on a
# deliberate pin is a test people learn to ignore.
pw_floor="$(R 'playwright --version 2>&1' | do_tr -dc "0-9.\n" | awk -F. '
    {maj=$1+0; min=$2+0}
    END {print (maj > 1 || (maj == 1 && min >= 61)) ? "ok" : "TOO OLD for ubuntu26.04"}')"
assert_eq "playwright:version-is-at-least-1.61-for-ubuntu26.04" "ok" "$pw_floor"

assert_ok "playwright:headless-shell-is-baked-in" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'ls -d $PW_CACHE/chromium_headless_shell-*'"
# --only-shell must hold. The full Chrome for Testing build is a further 184 MB download on
# top of the shell, and unusable here anyway: there is no display, so nothing runs headed.
assert_eq "playwright:no-full-chromium-only-the-shell" "" \
          "$(R "ls -d $PW_CACHE/chromium-[0-9]* 2>/dev/null || true")"
# Student-owned for the same reason the tldr cache is, plus one more: podman copies this
# directory into the cs193v-playwright volume on first mount, so root-owned content here
# would produce a volume the student cannot write to.
assert_eq "playwright:cache-is-student-owned" "student" "$(R "stat -c %U $PW_CACHE")"

# The puppeteer#7740 failure mode, checked in the image rather than only at build time: a
# browser for the wrong CPU unpacks, installs and passes every test except running.
arch_ok="$(R 'bin="$(find /home/student/.cache/ms-playwright -type f \( -name chrome-headless-shell -o -name headless_shell \) -perm -u+x | head -1)"; case "$(uname -m)" in x86_64) want=3e00 ;; aarch64) want=b700 ;; *) want=unsupported-arch ;; esac; got="$(od -An -t x1 -j 18 -N 2 -- "$bin" | tr -d " \n")"; if [ "$got" = "$want" ]; then echo match; else echo "got=$got want=$want bin=$bin"; fi')"
assert_eq "playwright:browser-arch-matches-the-image" "match" "$arch_ok"

# The one that proves the other three mean something. A missing shared library shows up
# nowhere else: the binary exists, it is the right architecture, and it still cannot start.
# --network=none for the same reason tldr:works-offline uses it — the browser is supposed to
# be IN the image, so nothing here may quietly download it.
shot="$($VT_RUN --rm --network=none --entrypoint sh "$TEST_IMAGE" -c \
        'timeout 120 playwright screenshot -b chromium about:blank /tmp/probe.png >/dev/null 2>&1; wc -c < /tmp/probe.png 2>/dev/null || echo 0' \
        2>/dev/null | do_tr -d ' \n')"
record "playwright:offline-screenshot-bytes" "$shot"
if [ "${shot:-0}" -gt 1000 ]; then
    pass "playwright:drives-chromium-offline"
else
    fail "playwright:drives-chromium-offline" \
         "rendered $shot bytes with no network. The browser is baked into the image, so this
must work with --network=none. A missing system library looks exactly like this."
fi

# ─── things deliberately NOT installed ─────────────────────────────────────────
# Each was considered and rejected; re-adding one should break a test rather than slip in.
#
# chromium/chrome stay on this list even though a Chromium build now ships: what is asserted
# is that no browser is on $PATH. The headless shell lives in the Playwright cache and is
# launched by Playwright, never typed by a student, and `code` is still absent entirely.
#
# dig and nslookup are absent beside a present `host` (#358): bind9-host is the lecture's tool,
# and bind9-dnsutils, which brings the other two, was left out on purpose.
assert_eq "absent:no-extra-tools" "none" \
    "$(R 'for t in rg fzf delta bat fd chromium google-chrome chrome code dig nslookup; do command -v $t >/dev/null && echo $t; done; echo none')"
# man pages are stripped by the base image and deliberately not restored; tldr stands in.
manout="$(R 'man git 2>&1; echo "rc=$?"')"
record "absent:man-behaviour" "$(printf '%s' "$manout" | do_tr '\n' ' ')"
assert_not_contains "absent:no-real-man-page-for-git" "GIT(1)" "$manout"
assert_not_contains "absent:man-db-not-installed"     "GITHUB" "$manout"
assert_ok "absent:tldr-stands-in-for-man" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'tldr --version'"

# ─── what `man` says instead  (issue #8) ───────────────────────────────────────
# Ubuntu's minimized base leaves its OWN /usr/bin/man behind: a stub that exits 0 and
# prints "To restore this content, including manpages, you can run the 'unminimize'
# command". For a first-year student that is worse than "command not found", because it
# reads as an instruction — and following it downloads hundreds of megabytes into a
# container the next `cs193v --rebuild` throws away, so the manual pages it promised
# disappear again with nothing to explain why. It is replaced.
assert_not_contains "man:does-not-advertise-unminimize" "unminimize" "$manout"
assert_not_contains "man:does-not-say-the-system-was-minimized" "has been minimized" "$manout"
assert_says "man:says-man-pages-are-absent" "man pages are not installed" "$manout"
# Naming tldr is the whole point: "not installed" alone leaves a student with nowhere to go.
assert_says "man:points-at-the-tldr-page-for-what-was-asked-for" "tldr git" "$manout"
# It FAILS. `man git` genuinely did not produce a manual page, and `git commit --help` runs
# `man` underneath and has to be able to tell — exiting 0 is what made the base image's
# stub read as success.
assert_not_contains "man:exits-nonzero" "rc=0" "$manout"
# stderr, like man's own "No manual entry for": a pipeline must not collect our apology as
# though it were the page.
assert_eq "man:writes-nothing-to-stdout" "" "$(R 'man git 2>/dev/null')"

# A section argument must not become the suggestion — `man 3 printf` is `tldr printf`, not
# `tldr 3`. This is the one place the argument parsing can go quietly wrong.
sect="$(R 'man 3 printf 2>&1')"
assert_says "man:section-argument-suggests-the-page" "tldr printf" "$sect"
assert_says_not "man:section-argument-is-not-the-suggestion" "tldr 3" "$sect"
# No argument at all must still be useful rather than a bare error.
assert_says "man:no-argument-still-points-at-tldr" "tldr <command>" "$(R 'man 2>&1')"

# End to end, and the reason this is worth an image-tier test rather than a static one:
# `git commit --help` shells out to `man git-commit`, so what a student sees when they ask
# git for help is decided here — and the page it names has to be one tldr actually has,
# offline, from the cache baked into the image.
githelp="$(R 'git commit --help')"
assert_says "man:git-help-goes-through-the-stub" "tldr git-commit" "$githelp"
assert_contains "man:the-suggested-page-really-exists" "Commit files to the repository" \
    "$($VT_RUN --rm --network=none --user 1000:1000 --entrypoint sh "$TEST_IMAGE" \
       -c 'tldr git-commit 2>&1' || true)"

# tldr is the replacement for man, so its page cache has to be baked in. `tldr --update`
# does that at build time — but the Containerfile ends that line with `|| true`, so a
# network hiccup during CI would ship an image with no cache and nothing would say so.
# These assertions are what make that failure visible.
ncache="$(R 'find /home/student/.cache/tldr -type f 2>/dev/null | wc -l' | do_tr -d ' ')"
record "tldr:cached-page-count" "$ncache"
if [ "${ncache:-0}" -gt 1000 ]; then
    pass "tldr:cache-is-populated-at-build-time"
else
    fail "tldr:cache-is-populated-at-build-time" \
         "only ${ncache:-0} cached pages. $PRIVATE/Containerfile's `tldr --update` ends in '|| true',
so a failed fetch during the image build is silent and students meet an
empty tldr — with no man pages to fall back on."
fi
assert_eq "tldr:cache-is-student-owned" "student" \
          "$(R 'stat -c %U /home/student/.cache/tldr')"
# The whole point of pre-caching: it must work on first use with no network at all.
offline="$($VT_RUN --rm --network=none --entrypoint sh "$TEST_IMAGE" -c 'tldr tar 2>&1' || true)"
assert_contains "tldr:works-offline" "Archiving utility" "$offline"
assert_not_contains "tldr:offline-does-not-error" "Traceback" "$offline"
# NOT vacuous, unlike VERIFICATION.md §A.3's version: node comes from the official tarball
# into root-owned /usr/local specifically so there is no group-writable nvm tree, which is
# the quietest way to trojan a shared node/npm with no sudo at all.
assert_fail "absent:no-nvm-tree" sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -e /usr/local/share/nvm'"
assert_eq "absent:node-is-root-owned" "root" "$(R 'stat -c %U $(command -v node)')"
assert_eq "absent:node-not-group-writable" "ok" \
    "$(R 'case "$(stat -c %A "$(command -v node)")" in ?????w*) echo BAD;; *) echo ok;; esac')"
# The global module tree must be root-owned too, wherever apt put it.
assert_eq "absent:global-node-modules-root-owned" "root" \
    "$(R 'stat -c %U "$(dirname "$(dirname "$(readlink -f "$(command -v node)")")")/lib/node_modules" 2>/dev/null || echo root')"
# Node must be apt-managed, so a student can pick up security fixes from inside.
assert_ok "node:is-an-apt-package" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'dpkg -s nodejs >/dev/null'"
node_pkg="$(R 'dpkg-query -Wf "\${Version}" nodejs')"
record "node:apt-package-version" "$node_pkg"
# NodeSource's build of the pinned major, not the older nodejs Ubuntu carries under the same name.
assert_match "node:is-nodesource-s-pinned-major" "^$(recipe_arg NODE_MAJOR)\..*nodesource" "$node_pkg"
assert_eq "node:not-apt-mark-held" "" "$(R 'apt-mark showhold' | do_tr -d ' \n')"
assert_eq "absent:usr-local-lib-root-owned" "root" "$(R 'stat -c %U /usr/local/lib')"
# ─── the student's global npm prefix  (issue #13) ──────────────────────────────
# playwright, vercel, cf and codex are installed AS THE STUDENT, into the student's own npm prefix,
# so `npm ls -g` answers the question a student is actually asking. Claude Code used to be one of
# them and comes from Anthropic's installer since #611; its own block is further down.
#
# They used to be installed as root. Root's prefix is nodesource's /usr and the student's is
# ~/.local, and npm reads exactly one of them — so the three tools were invisible to
# `npm ls -g`, and `~/.local/lib` did not exist at all, which made the command CRASH with
# ENOENT and six lines of npm error rather than print an empty tree.
#
# The success check is not ceremony, and it comes FIRST on purpose: an assertion that
# matches on the output of a command nobody checked is worth nothing. This block used to
# read `npm ls -g --depth=0 2>/dev/null` — a command that errored, with its stderr
# discarded — and then match against the empty string it produced. Anything asserted that
# way passes for the wrong reason and keeps passing forever.
assert_ok "npm:ls-g-succeeds" \
          sh -c "$VT_RUN --rm --network=none --entrypoint sh '$TEST_IMAGE' -c 'npm ls -g --depth=0 >/dev/null'"
globals="$(R 'npm ls -g --depth=0')"
record "npm-globals" "$(printf '%s' "$globals" | do_tr '\n' ' ')"
# The whole name, up to its version: `cf` is short enough to turn up inside another package's.
for pkg in "@openai/codex" vercel cf playwright; do
    assert_contains "npm:ls-g-lists-$pkg" " $pkg@" "$globals"
done
# An npm copy as well as the native one would be a second `claude` with an updater of its own.
assert_not_contains "npm:ls-g-does-not-list-claude-code" "@anthropic-ai/" "$globals"

# Student-owned, so `npm update -g` works in place rather than writing a second copy somewhere
# else on PATH.
assert_eq "npm:globals-are-student-owned" "student student student student" \
    "$(R 'stat -c %U /home/student/.local/lib/node_modules/@openai/codex \
                     /home/student/.local/lib/node_modules/vercel \
                     /home/student/.local/lib/node_modules/cf \
                     /home/student/.local/lib/node_modules/playwright' | do_tr '\n' ' ' | sed 's/ *$//')"
# And the prefix must be writable with no sudo — that is what the whole arrangement buys.
assert_ok "npm:student-prefix-is-writable-without-sudo" \
          sh -c "$VT_RUN --rm --network=none --entrypoint sh '$TEST_IMAGE' -c 'test -w /home/student/.local/lib/node_modules && test -w /home/student/.local/bin'"
for cmd in codex vercel cf cloudflare playwright; do
    assert_eq "npm:$cmd-resolves-in-the-student-prefix" "/home/student/.local/bin/$cmd" \
              "$(R "command -v $cmd")"
done

# The `npm install -g` layers must not leave an npm cache in the image. It is pure dead
# weight in something students download over dorm wifi, and it inflates the layers that the
# resume-on-failure design cares about. The apt layer already cleans /var/lib/apt/lists;
# this is the same hygiene for npm.
#
# BOTH caches are measured. The installs run as the student now, so /home/student/.npm is
# the one that actually gets written — checking only /root/.npm would pass on an image
# carrying 150 MB of student cache.
for who in root student; do
    case "$who" in
        root) dir=/root/.npm ;;
        *)    dir=/home/student/.npm ;;
    esac
    cache_mb="$(R "sudo du -sm $dir 2>/dev/null | cut -f1" | do_tr -d ' \n')"
    record "img:$who-npm-cache-mb" "${cache_mb:-0}"
    if [ "${cache_mb:-0}" -lt 20 ]; then
        pass "img:npm-cache-not-baked-into-the-image:$who"
    else
        fail "img:npm-cache-not-baked-into-the-image:$who" \
             "$dir is ${cache_mb} MB. Add 'npm cache clean --force', as that user, to each npm layer."
    fi
done

# ─── fonts ─────────────────────────────────────────────────────────────────────
# The base image ships no fonts at all, and anything that rasterizes text (Pillow,
# matplotlib, librsvg) needs one. Noto because a large share of the web uses it, so
# rendered output looks unremarkable rather than unmistakably-Linux.
#
# Two separate things, which the original single check conflated: the font FILES being
# present, and them being DISCOVERABLE. fonts-noto-core only Recommends fontconfig, and the
# apt line uses --no-install-recommends, so the image currently has 271 Noto files and no
# way to enumerate them. See ERRORS.md B7.
nfonts="$(R 'find /usr/share/fonts -type f \( -name "*.ttf" -o -name "*.otf" \) 2>/dev/null | wc -l' | do_tr -d ' ')"
record "fonts:file-count" "$nfonts"
if [ "${nfonts:-0}" -gt 0 ]; then pass "fonts:files-are-installed"
else fail "fonts:files-are-installed" "no font files — anything rendering text yields boxes"; fi
assert_match "fonts:noto-is-the-family-installed" "[Nn]oto" \
             "$(R 'find /usr/share/fonts -type f -iname "*noto*" | head -1')"

if R 'command -v fc-match' >/dev/null 2>&1; then
    pass "fonts:fontconfig-is-installed"
    assert_match "fonts:sans-serif-resolves-to-noto" "Noto" "$(R 'fc-match sans-serif')"
else
    fail "fonts:fontconfig-is-installed" \
         "fc-list/fc-match are missing, so the 271 installed Noto files cannot be
discovered by anything that resolves fonts through fontconfig (librsvg, Pango,
GD, ImageMagick). fonts-noto-core only Recommends fontconfig and the apt line
uses --no-install-recommends. Either add fontconfig or drop the fonts; the
current state pays 60-odd MB for files nothing can enumerate. See ERRORS.md B7."
    skip "fonts:sans-serif-resolves-to-noto" "no fontconfig"
fi

# ─── locale ────────────────────────────────────────────────────────────────────
assert_eq "locale:generated" "en_US.UTF-8" "$(R 'echo $LANG')"
assert_match "locale:utf8-works" "UTF-8" "$(R 'locale charmap 2>/dev/null || echo none')"

# ─── shell ergonomics ──────────────────────────────────────────────────────────
# Ctrl-S is "save" in every GUI editor; on a terminal it freezes all output with no echo,
# which looks exactly like a crash, and the recovery (Ctrl-Q) is unknown to novices.
# Applied twice on purpose: profile.d for login shells, bash.bashrc for interactive
# non-login ones.
assert_ok "shell:profile.d-installed" sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -f /etc/profile.d/10-cs193v-shell.sh'"
assert_contains "shell:profile.d-disables-ixon" "stty -ixon" \
                "$(R 'cat /etc/profile.d/10-cs193v-shell.sh')"
assert_contains "shell:bashrc-also-disables-ixon" "stty -ixon" "$(R 'cat /etc/bash.bashrc')"

# ─── identity: hostname, banner, window title  (#3, #4) ────────────────────────
# NEITHER PROFILE.D HOOK NOR .bash_logout IS IN THE IMAGE ANY MORE (#220), and the absences are
# asserted here rather than left to the static tier: 10-static.sh can only see that the recipe
# stopped installing them, which is a different claim from the BUILT image not carrying them --
# a layer cached from before the change would satisfy the first and fail the second.
assert_ok "identity:no-welcome-banner-hook" \
          sh -c "! $VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -f /etc/profile.d/20-cs193v-welcome.sh'"
# .bash_logout IS DELETED, NOT MERELY NOT-INSTALLED, and the difference is the whole assertion.
# Ubuntu ships one in /etc/skel and copies it into every new home, so dropping our install line
# uncovered it rather than removing it -- and it is not inert: at SHLVL 1 it runs
# `/usr/bin/clear_console -q`, which this image has, so leaving a raw shell would wipe the
# terminal and its scrollback. Ours had been overwriting it by accident all along. The
# Containerfile now `rm -f`s both copies; this is the only tier that can see whether it worked.
assert_ok "identity:no-bash-logout" \
          sh -c "! $VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -f /home/student/.bash_logout'"
assert_ok "identity:no-skel-bash-logout" \
          sh -c "! $VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -f /etc/skel/.bash_logout'"
# THE REASON THE TWO ABOVE MATTER, asserted rather than asserted-about: if clear_console ever
# left this image, the uncovered skel file would be harmless and a future reader would be right
# to wonder what the fuss was. While it is here, they are load-bearing.
assert_ok "identity:clear_console-is-what-made-that-matter" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -x /usr/bin/clear_console'"

# The window title must name the course...
# $CS193V_TITLE, not the words. files/cs193v-strings.sh exists to be the one definition the
# copies in tmux.conf and rewrite-window-title.py are checked against -- see its header -- and
# 10-static.sh:1666 and 60-container.sh:461 already read it here. This was the last place the
# title was spelled out a second time.
assert_contains "identity:window-title-names-the-course" "$CS193V_TITLE" \
                "$(R 'grep "e\]0;" /home/student/.bashrc')"
# ...and Ubuntu's original title escape must be gone, or it would be re-emitted every
# prompt and overwrite ours.
assert_not_contains "identity:ubuntu-title-escape-removed" 'u@\h: \w\a' \
                    "$(R 'grep "e\]0;" /home/student/.bashrc')"
# But the VISIBLE prompt must be byte-identical to Ubuntu's. The whole point of the
# hostname change is that the default prompt already carries the signal, so there is no
# reason to touch what the student actually reads.
# Ubuntu ships two visible PS1 assignments (a colour one and a plain fallback), neither of
# which we touch. Counting them is robust where matching the exact string is a quoting trap.
assert_eq "identity:both-visible-PS1-assignments-intact" "2" \
    "$(R 'grep -c "^[[:space:]]*PS1=.\\\$.debian_chroot" /home/student/.bashrc' | do_tr -d ' ')"
assert_contains "identity:visible-prompt-still-shows-user-at-host" 'u@' \
    "$(R 'grep "^[[:space:]]*PS1=.\\\$.debian_chroot" /home/student/.bashrc | head -1')"

# The banner text cannot come from messages.txt -- the container cannot see it -- so it has
# to be in the image. Assert it really is. The text lives in /etc/cs193v/strings.sh and is
# printed by the cs193v-welcome COMMAND, which cs193v-shell passes as the first window's
# command. Nothing in /etc/profile.d calls it any more (#220).
assert_contains "identity:banner-text-is-in-the-image" "$CS193V_WELCOME" \
                "$(R 'cat /etc/cs193v/strings.sh')"

# ─── tmux: the landing point ───────────────────────────────────────────────────
# `./cs193v` runs cs193v-shell. Everything here is "is the image actually able to do that",
# as distinct from 65-tmux.sh, which drives a real session and asserts on what it looks like.
for cmd in cs193v-shell cs193v-welcome; do
    assert_ok "tmux:$cmd-installed" \
              sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -x /usr/local/bin/$cmd'"
    assert_eq "tmux:$cmd-mode" "755" "$(R "stat -c %a /usr/local/bin/$cmd")"
done

assert_ok "tmux:conf-installed" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -f /etc/cs193v/tmux.conf'"
assert_eq "tmux:conf-mode" "644" "$(R 'stat -c %a /etc/cs193v/tmux.conf')"
assert_eq "tmux:conf-is-root-owned" "root" "$(R 'stat -c %U /etc/cs193v/tmux.conf')"
assert_ok "tmux:tabname-installed" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -f /etc/cs193v/tabname.bash'"
assert_eq "tmux:tabname-mode" "644" "$(R 'stat -c %a /etc/cs193v/tabname.bash')"
# The new-tab hook (#493), on the same terms: sourced, never executed. No separate "installed"
# check: R carries stat's own error on a missing file, which is not 644 either.
assert_eq "tmux:newtab-mode" "644" "$(R 'stat -c %a /etc/cs193v/newtab.bash')"

# NOT at tmux's default paths. cs193v-shell names the file with -f, which suppresses both
# /etc/tmux.conf and ~/.tmux.conf -- and it is the second one that matters, since tmux lets
# a student's own file win and re-arm the prefix key the config exists to remove.
assert_ok "tmux:no-etc-tmux-conf" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c '! test -e /etc/tmux.conf'"
assert_ok "tmux:no-user-tmux-conf" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c '! test -e /home/student/.tmux.conf'"

# Every interactive bash, and therefore every tab, must pick up the label hook. A tmux
# default-command would reach tab one only.
bashrc="$(R 'cat /etc/bash.bashrc')"
assert_contains "tmux:bashrc-sources-the-tabname-hook" "/etc/cs193v/tabname.bash" "$bashrc"
# ...and the new-tab hook, but only in a shell a new-tab binding has marked (#493).
assert_contains "tmux:bashrc-sources-the-newtab-hook" \
                'if [ -n "${CS193V_NEW_TAB:-}" ]; then . /etc/cs193v/newtab.bash; fi' "$bashrc"

assert_ok "tmux:binary-present" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'command -v tmux >/dev/null'"
record    "tmux:version" "$(R 'tmux -V')"
# THE TERMINFO GATE. default-terminal is tmux-256color, whose entry ships in ncurses-term,
# which is only a Recommends -- and this image builds with --no-install-recommends. Without
# it tmux exits with "missing or unsuitable terminal" and NOBODY can open a shell.
assert_ok "tmux:tmux-256color-terminfo-present" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'infocmp tmux-256color >/dev/null'"

# ─── inotify-tools ─────────────────────────────────────────────────────────────
# inotifywait is what 60-container.sh watches a container-side write with, and that assertion is
# the ONLY check of the hot-reload claim CONTAINER-DESIGN.md makes to students. The package was
# missing from the image until #39, so the check guarded itself out of existence on every run and
# recorded a sentence instead. Asserted HERE as well as exercised there, so a package that drops
# out of layer 1 fails at the tier that can say why rather than as a watch that did not fire.
assert_ok "files:inotifywait-present" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'command -v inotifywait >/dev/null'"

# ─── the course notes: ONE file, two agents ───────────────────────────────────
# /etc/claude-code/CLAUDE.md is a SYMLINK to /etc/cs193v/agent-notes.md, and the entrypoint
# links ~/.codex/AGENTS.md at the same file, so Claude Code and Codex cannot be told different
# things. Both live in /etc rather than in either tool's home, because those homes are named
# volumes: a file seeded there on first mount is never refreshed by a later image.
#
# WHAT THIS CANNOT PROVE is that Claude Code follows the symlink in its managed slot -- only a
# real session does, which is MANUAL.md §A.11's prompt. What it proves is the half a machine can
# judge: one real file, both names reaching it, readable by the student.
#
# -e AND NOT -f, AND THE DIFFERENCE IS A TEST THAT COULD NOT FAIL IN THE ONE CASE IT IS FOR.
# `readlink -f` canonicalises all but the LAST component, so for a link whose target is absent it
# prints the path and exits 0. That is harmless when the link is repointed somewhere else -- the
# printed path then differs from the expected one and the row fails either way -- and it is the
# whole bug when the link is spelled correctly and the FILE was never installed, which is the
# state a render-the-notes-at-startup design would have produced. Measured in this image, with
# the link left alone and /etc/cs193v/agent-notes.md deleted:
#
#     readlink -f  ->  /etc/cs193v/agent-notes.md    (equals the expectation: PASSES)
#     readlink -e  ->  (nothing)                     (fails, which is the point)
#
# So the -f spelling asserted how the link was SPELLED rather than that the notes were reachable.
# -e requires every component to exist, which is the property this row claims. Only the
# readable-through-both-names row below could ever have caught it, and one of two names reaching
# the file is not the same assertion as both of them doing so.
assert_eq "notes:claude-managed-slot-is-a-link-to-the-one-file" "/etc/cs193v/agent-notes.md" \
    "$(R 'readlink -e /etc/claude-code/CLAUDE.md')"
assert_eq "notes:codex-global-slot-is-a-link-to-the-one-file" "/etc/cs193v/agent-notes.md" \
    "$(R 'cs193v-entrypoint true >/dev/null 2>&1; readlink -e /home/student/.codex/AGENTS.md')"
assert_eq "notes:readable-through-both-names" "ok" \
    "$(R 'cs193v-entrypoint true >/dev/null 2>&1
          test -r /etc/claude-code/CLAUDE.md && test -r /home/student/.codex/AGENTS.md && echo ok')"
# Not student-writable, or the course notes are advisory. Tested on the TARGET, since that is
# what a write would land on -- a writable symlink to a read-only file writes nothing.
assert_eq "notes:not-student-writable" "ok" \
    "$(R 'test ! -w /etc/cs193v/agent-notes.md && echo ok')"

# ─── Codex ─────────────────────────────────────────────────────────────────────
# AS THE STUDENT, which is the whole of what issue #71 asked for here: the wrapper installs into
# the student's own npm prefix, and this is the assertion that it is executable from the account
# that will run it rather than only from root. --network=none because a version check must not
# need the internet, and because a codex that phoned home on startup would be worth knowing about.
assert_ok "codex:runs-as-the-student-with-no-network" \
          sh -c "$VT_RUN --rm --network=none --entrypoint sh '$TEST_IMAGE' -c 'codex --version'"
codex_version="$(R 'codex --version 2>&1' | head -1)"
record    "codex:version" "$codex_version"
# WHAT IS INSTALLED IS WHAT THE BUILD LOOKED UP (#611). The version floats, so there is no pin to
# compare against; the release file the build fetched is still in the image, and that is what the
# install was told to use. A mismatch is a second copy winning on PATH, or a stale one.
#
# COMPARED WHOLE, AND A FILE THAT CANNOT BE READ IS A SENTINEL. As assert_contains this passed on
# an empty needle, and 0.14 passed on an installed 0.148.0 (#582).
codex_want="$(R 'node -p "require(\"/usr/local/share/cs193v/codex-release.json\").version"' \
              | grep -xE '[0-9]+\.[0-9]+\.[0-9]+')"
assert_eq "codex:installed-version-is-the-one-the-build-looked-up" "${codex_want:-NO-RELEASE-FILE-IN-IMAGE}" \
          "$(printf '%s\n' "$codex_version" | awk '{ print $NF }')"
# NOTHING THE BUILD RAN IS LEFT IN ~/.codex. It is the cs193v-codex volume's mount target, and
# podman copies an image's content into an EMPTY named volume on first mount -- so anything here
# is seeded into every student's volume once and never refreshed. Not hypothetical: layer 7's
# `codex --version` left ~/.codex/tmp/arg0/ behind at 0.148 and ~/.codex/tmp/arg0-linux/ at 0.163,
# both symlinks into that image's own copy of the binary.
assert_eq "img:codex-home-is-empty" "" "$(R 'find /home/student/.codex -mindepth 1')"

# ─── the Cloudflare CLI  (issue #609) ──────────────────────────────────────────
# ONE CONTAINER, offline, as for Claude Code below. What the build left is read FIRST, because
# `auth whoami` adds to it.
cf_dump="$($VT_RUN --rm --network=none --entrypoint sh "$TEST_IMAGE" -c 'd=/home/student/.config/cloudflare
echo "left: [$(find "$d" -mindepth 1 2>&1)]"
echo "version: $(cf --version 2>&1)"
echo "release: $(node -p "require(\"/usr/local/share/cs193v/cf-release.json\").latest" 2>&1)"
echo "workerd: $(/home/student/.local/lib/node_modules/cf/node_modules/workerd/bin/workerd --version 2>&1)"
cf auth whoami >/dev/null 2>&1
echo "state: $(ls "$d" 2>&1 | tr "\n" " ")"' 2>&1)"
cf_said() { printf '%s\n' "$cf_dump" | sed -n "s/^$1: //p"; }
# Whole and against what the build looked up, as for codex above.
cf_want="$(cf_said release | grep -xE '[0-9]+\.[0-9]+\.[0-9]+')"
assert_eq "cf:installed-version-is-the-one-the-build-looked-up" "${cf_want:-NO-RELEASE-FILE-IN-IMAGE}" \
          "$(cf_said version)"
# NOTHING THE BUILD RAN IS LEFT IN THE VOLUME'S MOUNT TARGET, for codex-home's reason above. Most cf
# commands write a random deviceId there for telemetry, which would make every student one device.
assert_eq "img:cloudflare-home-is-empty" "[]" "$(cf_said left)"
# ...and it is the directory cf really uses, or the volume, the deny rules and the notes all guard
# the wrong one. `auth whoami` is a command that writes that deviceId, and needs no network.
assert_contains "cf:keeps-its-state-in-the-volume" "state.json" "$(cf_said state)"
# workerd is the one native binary cf brings, picked by npm for the CPU, and `--local` runs on it.
assert_match "cf:workerd-runs-on-this-cpu" '^workerd [0-9]' "$(cf_said workerd)"

# System bubblewrap. NOT a sandbox assertion: Anthropic's own docs say bwrap cannot mount a fresh
# /proc in an unprivileged container, and #527 measured it failing on macOS hosts. This is here
# because without the package codex warns "Codex could not find bubblewrap on PATH. Install
# bubblewrap with your OS package manager." at start, and a student can act on that advice with
# sudo and lose it again at the next --rebuild.
assert_ok "codex:system-bwrap-is-present" \
          sh -c "$VT_RUN --rm --network=none --entrypoint sh '$TEST_IMAGE' -c 'bwrap --version'"

# ─── the managed policy, and proof that codex actually reads it ────────────────
assert_ok "codex:managed-policy-present" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -f /etc/codex/managed_config.toml'"
assert_ok "codex:managed-policy-parses-in-the-image" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'python3 -c \"import tomllib;tomllib.load(open(1 and \\\"/etc/codex/managed_config.toml\\\",\\\"rb\\\"))\"'"
# THE EXACT KEY SET, not a subset, and the values with it -- moved here from 10-static.sh because
# tomllib is python 3.11+ and macOS ships 3.9. Asserted against the INSTALLED file rather than the
# source, which is strictly more than the static version could see: it covers the Containerfile's
# install step too.
#
# Two reasons this is asserted rather than recorded. First, a typo is a policy that does nothing:
# codex skips a key it does not recognise. At 0.148 it did so in SILENCE; since 0.155 doctor warns
# about it, and codex:shipped-policy-has-no-ignored-keys below holds that line too. Second, the
# reference says not to combine sandbox_mode with `default_permissions` or
# `[sandbox_workspace_write]`, and an exact key set is what keeps either from arriving later
# without anyone noticing. On the PARSED keys rather than by grepping, because the file's own
# comments name both of those.
#
# SORTED IN THE SHELL, so the python stays a one-liner with one level of quoting inside R's.
CODEX_IMG_POLICY=/etc/codex/managed_config.toml
codex_keys="$(R "python3 -c 'import tomllib;[print(k) for k in tomllib.load(open(\"$CODEX_IMG_POLICY\",\"rb\"))]'" \
              | LC_ALL=C sort | do_tr '\n' ' ' | sed 's/ $//')"
assert_eq "codex:policy-has-exactly-the-three-keys" \
          "approval_policy approvals_reviewer sandbox_mode" "$codex_keys"

# approvals_reviewer = auto_review is a DECISION rather than a default (the staff README, #71 and
# #526). It is asserted here so the decision stays on the record rather than drifting by accident
# in either direction.
codex_values="$(R "python3 -c 'import tomllib;d=tomllib.load(open(\"$CODEX_IMG_POLICY\",\"rb\"));print(d[\"sandbox_mode\"],d[\"approval_policy\"],d[\"approvals_reviewer\"])'")"
assert_eq "codex:policy-is-workspace-write-on-request-auto-review" \
          "workspace-write on-request auto_review" "$codex_values"

# Readable by the student, since codex runs as the student; not writable, or the policy is
# advisory. (sudo can still change it -- inherent to the sudo decision, and documented as such.)
assert_eq "codex:managed-policy-is-readable-by-student" "ok" \
    "$(R 'test -r /etc/codex/managed_config.toml && echo ok')"
assert_eq "codex:managed-policy-not-student-writable" "ok" \
    "$(R 'test ! -w /etc/codex/managed_config.toml && echo ok')"

# `codex doctor` reports the EFFECTIVE policy, so this is a functional check rather than a file
# check -- and it needs a positive control, because the two values the course ships are also
# codex's own defaults. On their own these assertions would pass just as well against an image
# carrying no policy at all, which is the "passes for the wrong reason" trap this suite records
# elsewhere.
# NO QUOTED PATTERNS in what R() runs: it hands the string to `sh -c`, so an inner "approval
# policy" arrives as two arguments and grep reads the second as a filename. `-e` twice, and a dot
# for the space, keeps the pattern a single shell word.
record    "codex:doctor-sandbox-line" \
          "$(R 'codex doctor 2>&1 | grep -e approval.policy -e filesystem.sandbox | tr -s " "' | do_tr '\n' ' ')"
assert_contains "codex:doctor-reports-the-shipped-approval-policy" "OnRequest" \
                "$(R 'codex doctor 2>&1 | grep -e approval.policy')"

# THE CONTROL. A managed file that says something DIFFERENT must change what doctor reports; if it
# does not, /etc/codex is not being read and the assertion above means nothing. `never` and not
# `read-only` (#529's suggestion): doctor reports `filesystem sandbox restricted` for both sandbox
# modes, so that probe could not fail. It was `untrusted` -> UnlessTrusted until 0.149 retired the
# value, which now makes doctor report "config could not be loaded" instead (measured at 0.163).
codex_probe="$(new_tmpdir)"
printf 'approval_policy = "never"\n' > "$codex_probe/managed_config.toml"
assert_contains "codex:the-managed-policy-is-really-read" "Never" \
    "$($VT_RUN --rm --network=none -v "$codex_probe/managed_config.toml:/etc/codex/managed_config.toml:ro$VT_MOUNT_Z" \
       --entrypoint sh "$TEST_IMAGE" -c 'codex doctor 2>&1 | grep -E "approval policy"' 2>&1)"

# THE FILE IS A PIN, NOT A DEFAULT (#529). Codex ranks managed_config.toml ABOVE the student's own
# ~/.codex/config.toml and above -c flags, and re-reads its keys as requirements. So a student's
# config that loosens both keys must leave doctor where the course put it. Mounting the student's
# file read-only is enough: doctor only reads it.
printf 'approval_policy = "never"\nsandbox_mode = "danger-full-access"\n' > "$codex_probe/config.toml"
assert_eq "codex:student-config-cannot-loosen-the-policy" "OnRequest restricted" \
    "$($VT_RUN --rm --network=none -v "$codex_probe/config.toml:/home/student/.codex/config.toml:ro$VT_MOUNT_Z" \
       --entrypoint sh "$TEST_IMAGE" -c 'codex doctor 2>&1' 2>&1 \
       | awk '$1 == "approval" && $2 == "policy" { a = $3 } $1 == "filesystem" && $2 == "sandbox" { f = $3 }
              END { print a, f }')"

# NO KEY IN THE SHIPPED FILE IS IGNORED. Since 0.155 codex names an unrecognised key instead of
# skipping it in silence, so an upstream rename of one of the three now shows up here -- including
# approvals_reviewer, which nothing else can see. The control is what makes the absence mean
# something: the same three keys plus a bogus one must produce the warning.
codex_ignored="Codex is ignoring"
codex_doctor="$($VT_RUN --rm --network=none --entrypoint sh "$TEST_IMAGE" -c 'codex doctor 2>&1' 2>&1)"
assert_not_contains "codex:shipped-policy-has-no-ignored-keys" "$codex_ignored" "$codex_doctor"
{ cat "$PRIVATE/files/codex/managed_config.toml"; printf 'cs193v_bogus_key = true\n'; } \
    > "$codex_probe/managed_config.toml"
assert_contains "codex:a-bogus-policy-key-is-reported" "$codex_ignored" \
    "$($VT_RUN --rm --network=none -v "$codex_probe/managed_config.toml:/etc/codex/managed_config.toml:ro$VT_MOUNT_Z" \
       --entrypoint sh "$TEST_IMAGE" -c 'codex doctor 2>&1' 2>&1)"

# FULLSCREEN IS CODEX'S DEFAULT SINCE 0.157, AND THE COURSE TAKES IT RATHER THAN PINNING IT. Not in
# managed_config.toml, deliberately: that file outranks the student's own config (above), so a TUI
# key there would take `/tui` -> Scrollback away from them. So this asserts the UPSTREAM default,
# which can only move at a bump -- and this is what notices when it does. The control puts the
# other value in /etc/codex/config.toml, the system layer below the student's own config, which
# also proves that layer is read in case the course ever needs a real default.
assert_match "codex:fullscreen-tui-is-the-default" 'configured TUI mode +fullscreen' "$codex_doctor"
printf '[tui]\nfullscreen_transcript = false\n' > "$codex_probe/config.toml"
assert_match "codex:the-system-config-layer-is-read" 'configured TUI mode +scrollback' \
    "$($VT_RUN --rm --network=none -v "$codex_probe/config.toml:/etc/codex/config.toml:ro$VT_MOUNT_Z" \
       --entrypoint sh "$TEST_IMAGE" -c 'codex doctor 2>&1' 2>&1)"
rm -rf "$codex_probe"

# approvals_reviewer is NOT asserted here, and that is a limitation rather than an oversight:
# `codex doctor`, even with --all, never names the reviewer (re-checked at 0.163), so nothing in
# this suite can tell `user` from `auto_review`. Only a live escalation shows who answers it --
# MANUAL.md carries that check. codex:shipped-policy-has-no-ignored-keys does catch the key being
# renamed upstream; it cannot catch it being honoured differently.

# ─── Claude Code ───────────────────────────────────────────────────────────────
# ONE CONTAINER FOR THE SHIPPED IMAGE'S CLAUDE: its version line, then `claude doctor`'s report,
# which the policy checks further down read too. Offline, because neither may need the internet.
cc_shipped="$($VT_RUN --rm --network=none --entrypoint sh "$TEST_IMAGE" \
    -c 'claude --version 2>&1; timeout 60 claude doctor </dev/null 2>&1' 2>&1)"
# Same shape as codex's.
claude_want="$(R 'cat /usr/local/share/cs193v/claude-code-release' | grep -xE '[0-9]+\.[0-9]+\.[0-9]+')"
assert_eq "claude:installed-version-is-the-one-the-build-looked-up" "${claude_want:-NO-RELEASE-FILE-IN-IMAGE}" \
          "$(printf '%s\n' "$cc_shipped" | sed -n 1p | awk '{ print $1 }')"
# WHERE IT LIVES. Anthropic's installer keeps each version under ~/.local/share/claude/versions and
# points ~/.local/bin/claude at the current one; the updater writes the next beside it, so the
# student has to own that directory.
assert_eq "claude:command-is-the-native-install" \
          "/home/student/.local/bin/claude -> /home/student/.local/share/claude/versions/$claude_want" \
          "$(R 'c="$(command -v claude)"; echo "$c -> $(readlink -f "$c")"')"
assert_eq "claude:versions-dir-is-student-owned" "student" \
          "$(R 'stat -c %U /home/student/.local/share/claude/versions')"
# NOTHING THE INSTALLER WROTE IS LEFT IN THE HOME. It creates ~/.claude and ~/.claude.json, the
# second carrying a user id and a machine id. ~/.claude and ~/.claude-json are volumes' mount
# targets, so a file left in either would be seeded once and never refreshed, and the entrypoint
# makes ~/.claude.json a symlink into the second.
assert_eq "img:claude-home-is-empty" "" "$(R 'find /home/student/.claude /home/student/.claude-json -mindepth 1')"
assert_eq "img:no-claude-json-from-the-build" "absent" \
          "$(R 'test -e /home/student/.claude.json && echo PRESENT || echo absent')"

# ─── Claude Code policy, in /etc so a rebuild restores it ──────────────────────
# Deliberately NOT under ~/.claude, which is a named volume: an image-provided file there
# is seeded once on first mount and then never refreshed by a later image.
assert_ok "claude:managed-settings-present" sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -f /etc/claude-code/managed-settings.json'"
# -f, not -e: it is a symlink now, and -f follows it, so this fails if the target went missing.
assert_ok "claude:CLAUDE.md-present"        sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'test -f /etc/claude-code/CLAUDE.md'"
assert_ok "claude:managed-settings-parses-in-the-image" \
          sh -c "$VT_RUN --rm --entrypoint sh '$TEST_IMAGE' -c 'python3 -c \"import json;json.load(open(1 and \\\"/etc/claude-code/managed-settings.json\\\"))\"'"
# INDEXED, NOT `.get`, AND AN EMPTY LIST IS NOT "ok" -- the same two corrections 10-static.sh's
# sibling check needed, and they matter MORE here: that file has an UNREADABLE guard and a
# forbidden-key check beside it, and this tier has neither, so this is the only assertion the
# image's copy of the policy has to get past.
#
# MEASURED THROUGH THIS IMAGE, not inferred from the static tier (#79). The three mutants were
# bind-mounted over /etc/claude-code/managed-settings.json in a throwaway -- the technique
# codex:the-managed-policy-is-really-read already uses a few lines up -- and the old form printed
# `rules-ok` for all three: an empty deny list, a renamed `deny`, and a renamed `permissions`.
# An empty list means Claude Code may read every credential store in the image.
#
# R() folds stderr into its answer, so a missing key arrives as a traceback rather than as
# silence, and this assertion fails on it. That is the guard idiom, paid for by the runner.
assert_eq "claude:deny-rules-are-Read-or-Edit-only" "rules-ok" \
    "$(R 'python3 -c "
import json
rules = json.load(open(\"/etc/claude-code/managed-settings.json\"))[\"permissions\"][\"deny\"]
bad = [x for x in rules if not x.startswith((\"Read(\", \"Edit(\"))]
print(\"NO-DENY-RULES\" if not rules else (\"BAD:\" + str(bad) if bad else \"rules-ok\"))"')"
# World-readable, since Claude Code runs as the student and must be able to read it.
assert_eq "claude:policy-is-readable-by-student" "ok" \
    "$(R 'test -r /etc/claude-code/managed-settings.json && test -r /etc/claude-code/CLAUDE.md && echo ok')"
# ...and NOT writable by the student, or the policy is advisory only. (sudo can still
# change it — that is inherent to the sudo decision and documented as such.)
assert_eq "claude:policy-not-student-writable" "ok" \
    "$(R 'test ! -w /etc/claude-code/managed-settings.json && echo ok')"

# THE INSTALLED CLAUDE CODE ACCEPTS THE POLICY, which until #569 nothing here could say: every
# check above reads the file, and none asks the program that has to accept it. `claude doctor`
# does, headless, offline and without a login -- measured on 2.1.225 and 2.1.303. It lists
# each field it threw away under "Invalid settings", naming the file and the field, and the stakes
# are higher than the word suggests: on 2.1.225 one bad value under `permissions` dropped the
# WHOLE block, deny rules included.
#
# THE CONTROL FIRST, as with codex's doctor check: a policy with one field the schema rejects
# must be named, or "nothing listed" below could mean the section moved or was renamed. `tui` is
# the field broken because nothing else depends on it. The block is cut out by its heading and
# the blank line that ends it, so a doctor line elsewhere that mentions the path does not count,
# and a doctor that printed no report at all is CHECKER_DIED, which fails every assertion it meets.
cc_invalid_managed() {   # cc_invalid_managed DOCTOR-OUTPUT -> its managed-file lines, or a sentinel
    local bad
    case "$1" in
        *"Claude Code doctor"*) ;;
        *) printf '%s: claude doctor printed no report: %s\n' "$CHECKER_DIED" "$1"; return ;;
    esac
    bad="$(printf '%s\n' "$1" | awk '/^Invalid settings/ { f = 1; next } f && !NF { f = 0 } f && index($0, "/etc/claude-code/")')"
    printf '%s\n' "${bad:-NO-INVALID-MANAGED-ENTRIES}"
}
cc_probe="$(new_tmpdir)"
printf '{"tui": 42}\n' > "$cc_probe/managed-settings.json"
assert_contains "claude:doctor-names-the-field-it-dropped" "tui:" "$(cc_invalid_managed \
    "$($VT_RUN --rm --network=none \
       -v "$cc_probe/managed-settings.json:/etc/claude-code/managed-settings.json:ro$VT_MOUNT_Z" \
       --entrypoint sh "$TEST_IMAGE" -c 'timeout 60 claude doctor </dev/null 2>&1' 2>&1)")"
rm -rf "$cc_probe"
assert_eq "claude:doctor-finds-no-invalid-managed-fields" "NO-INVALID-MANAGED-ENTRIES" \
    "$(cc_invalid_managed "$cc_shipped")"
# The install method the auto-updater keys on (#13, #611): native is what makes it download the next
# version itself rather than run `npm install -g`, which under npm 12 leaves a `claude` that cannot
# start. Read from the same doctor, so a repackaging that changes it is a red here.
assert_contains "claude:doctor-sees-a-native-install" "Running: native" "$cc_shipped"
assert_contains "claude:auto-updates-are-on" "Auto-updates: enabled" "$cc_shipped"

# ─── the two halves of #77 ──────────────────────────────────────────────────────
# The renderer, read out of the file the image actually ships rather than out of the repo copy
# 10-static.sh reads. Same sentinel discipline: "ABSENT" rather than the empty string, because
# an empty answer is also what a crashed python3 leaves behind.
assert_eq "claude:image-pins-the-fullscreen-renderer" "fullscreen" \
    "$(R 'python3 -c "import json;print(json.load(open(\"/etc/claude-code/managed-settings.json\")).get(\"tui\",\"ABSENT\"))"')"
# ...AND NO VARIABLE THAT COUNTERMANDS IT (#307). CLAUDE_CODE_DISABLE_MOUSE_CLICKS=1 shipped
# here until #307 and was read as narrowing the tracking modes only; it also makes Claude Code
# discard every LEFT-button event, so nothing inside the agent could be clicked. The toast it
# suppressed is real and is handled in files/entrypoint.sh instead -- see the entrypoint block
# below, which asserts that end to end.
#
# ASKED OF A REAL PROCESS'S ENVIRONMENT rather than of the ENV line, which is the half worth
# keeping from the assertion this replaces: a variable reintroduced in a later layer, or by any
# route other than that one ENV, is caught here and not in the static tier.
#
# THE PREFIX, NOT THE NAME WE SHIPPED: CLAUDE_CODE_DISABLE_MOUSE is a second variable with the
# same trap and a worse blast radius (mouse mode "off" takes the WHEEL too, which is #77 back in
# full). One probe covers both, and a failure NAMES the offender instead of only going red.
#
# AND THE HAPPY ANSWER IS A WORD, NOT THE EMPTY STRING. R() folds stderr in, so a probe that
# failed to run at all must not read as "the variable is absent".
assert_eq "claude:no-mouse-mode-override-in-the-image" "mouse-overrides:none" \
    "$(R 'hits="$(env | grep -E "^CLAUDE_CODE_DISABLE_MOUSE" | tr "\n" " ")"
          printf "mouse-overrides:%s" "${hits:-none}"')"

# ─── the entrypoint's ~/.claude.json symlink ────────────────────────────────────
# ~/.claude.json must be a FILE, and a single file cannot be a volume target, so the volume
# is a directory and the entrypoint symlinks into it. Idempotent, so it is safe on every
# start — assert that by running it twice.
assert_eq "entrypoint:creates-the-claude-json-symlink" "ok" \
    "$(R 'cs193v-entrypoint true >/dev/null 2>&1
          test -L /home/student/.claude.json && echo ok')"
assert_eq "entrypoint:symlink-points-into-the-volume" "/home/student/.claude-json/.claude.json" \
    "$(R 'cs193v-entrypoint true >/dev/null 2>&1; readlink /home/student/.claude.json')"
assert_eq "entrypoint:is-idempotent" "ok" \
    "$(R 'cs193v-entrypoint true >/dev/null 2>&1
          cs193v-entrypoint true >/dev/null 2>&1
          test -L /home/student/.claude.json && echo ok')"
assert_eq "entrypoint:seeds-valid-json" "ok" \
    "$(R 'cs193v-entrypoint true >/dev/null 2>&1
          python3 -c "import json;json.load(open(\"/home/student/.claude.json\"))" && echo ok')"

# ─── copy-on-select, end to end through the real entrypoint (#307) ──────────────
#
# WHY THIS IS THE TIER FOR IT. R() is a throwaway with no volume, so
# /home/student/.claude-json is the image's own empty directory -- which makes a
# pre-populated store an exact model of a volume created weeks ago, and the merge's two
# arms separable without touching anybody's real config. 10-static.sh drives merge()
# itself; these assert that the entrypoint actually calls it and that a real start lands
# the key.
#
# EVERY ANSWER IS A WORD WITH A SENTINEL, per this file's rule: an empty reply is also what
# a crashed python3 leaves behind.
assert_eq "entrypoint:sets-copyOnSelect-false-on-a-fresh-store" "False" \
    "$(R 'cs193v-entrypoint true >/dev/null 2>&1
          python3 -c "import json;print(json.load(open(\"/home/student/.claude.json\")).get(\"copyOnSelect\",\"ABSENT\"))"')"

# THE ASSERTION THAT MATTERS, and the one the fix exists for. A volume that already holds a
# config gets the key too -- seeding only on first creation would test green here and reach
# nobody, because cs193v-claude-json survives every --rebuild and only --logout clears it.
# The trust flag rides along because ~/.claude.json also holds project trust and history, so
# "the key arrived" is not enough on its own.
assert_eq "entrypoint:reaches-a-store-that-already-has-a-file" "False True" \
    "$(R 'printf "%s" "{\"projects\":{\"/p\":{\"hasTrustDialogAccepted\":true}}}" \
            > /home/student/.claude-json/.claude.json
          cs193v-entrypoint true >/dev/null 2>&1
          python3 -c "
import json
d = json.load(open(\"/home/student/.claude.json\"))
print(d.get(\"copyOnSelect\", \"ABSENT\"), d[\"projects\"][\"/p\"][\"hasTrustDialogAccepted\"])"')"

# ONLY WHEN ABSENT: a student who turned it back on in /config keeps it. /config can write
# this key and nothing here can mark it as policy, so forcing it every start would make that
# toggle appear to work and then revert.
assert_eq "entrypoint:leaves-a-students-own-choice-alone" "True" \
    "$(R 'printf "%s" "{\"copyOnSelect\":true}" > /home/student/.claude-json/.claude.json
          cs193v-entrypoint true >/dev/null 2>&1
          python3 -c "import json;print(json.load(open(\"/home/student/.claude.json\")).get(\"copyOnSelect\",\"ABSENT\"))"')"

# A CONFIG IT CANNOT PARSE IS LEFT ALONE, byte for byte. This is the one that would cost a
# student their trust state and history, so it is asserted on the bytes rather than on a
# return value.
assert_eq "entrypoint:does-not-damage-an-unparseable-config" "same" \
    "$(R 'printf "%s" "{\"projects\":" > /home/student/.claude-json/.claude.json
          before="$(md5sum < /home/student/.claude-json/.claude.json)"
          cs193v-entrypoint true >/dev/null 2>&1
          after="$(md5sum < /home/student/.claude-json/.claude.json)"
          [ "$before" = "$after" ] && echo same || echo CHANGED')"

# TWICE IS A NO-OP ON THE BYTES, not merely idempotent in outcome: indent=2 matches what
# Claude Code itself writes, so a second start must not reformat the file under it.
assert_eq "entrypoint:the-merge-is-a-byte-identical-no-op-the-second-time" "same" \
    "$(R 'cs193v-entrypoint true >/dev/null 2>&1
          before="$(md5sum < /home/student/.claude-json/.claude.json)"
          cs193v-entrypoint true >/dev/null 2>&1
          after="$(md5sum < /home/student/.claude-json/.claude.json)"
          [ "$before" = "$after" ] && echo same || echo CHANGED')"

# NOTHING LEFT BESIDE IT. The merge renames a temp into place; a failure path that forgot to
# unlink would litter the student's volume, and the volume is the one place litter persists.
assert_eq "entrypoint:leaves-no-temp-file-in-the-store" ". .. .claude.json" \
    "$(R 'cs193v-entrypoint true >/dev/null 2>&1; ls -a /home/student/.claude-json | tr "\n" " " | sed "s/ $//"')"

assert_eq "claude:the-global-defaults-helper-is-installed" "644 root" \
    "$(R 'stat -c "%a %U" /etc/cs193v/claude-global-defaults.py')"

# NO LINUX CLIPBOARD TOOL, and that is what pins the transport rather than a preference.
# Claude Code picks "native" on linux as soon as it finds xclip/xsel/wl-copy -- and in a
# container with no DISPLAY that tool cannot work, so the toast would claim a copy that went
# nowhere. Without them the transport is deterministically the tmux buffer, which is the case
# files/entrypoint.sh's note reasons about.
assert_eq "claude:no-linux-clipboard-tool-pins-the-transport" "none" \
    "$(R 'found=""
          for t in xclip xsel wl-copy; do command -v "$t" >/dev/null 2>&1 && found="$found $t"; done
          printf "%s" "${found:-none}"')"
# Given a command it must exec it rather than entering the keep-alive loop, which is what
# lets `podman run IMAGE sh -c ...` work at all — including in these very tests.
assert_eq "entrypoint:execs-a-given-command" "handed-through" \
          "$($VT_RUN --rm "$TEST_IMAGE" sh -c 'echo handed-through' 2>&1)"
