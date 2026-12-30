#!/usr/bin/env bash
#
# CS193V setup, the part that does the work — macOS, Ubuntu, and the WSL CS193V environment.
#
# NOT THE FILE A STUDENT DOWNLOADS. install-cs193v.sh is: it finds a download tool, fetches
# this tree from GitHub, checks the pieces arrived and execs this script with two arguments.
# So this file may source what it downloaded, and the copies of box(), die(), menu(),
# version_lt() and ensure_podman_path() it used to carry are gone (#221).
#
# It ships in the student tarball because it has to be downloaded before it can run; see
# .gitattributes, where it is one of the named exceptions to the .private/ deny rule.
#
# IT IS SAFE TO RUN THE INSTALLER AGAIN. Every step checks whether it is already done, so if
# your wifi drops or you run out of disk part-way through, fix the problem and re-run.
# "Re-run the installer" is also the standard answer when something is broken later.
#
# MUST STAY BASH 3.2 COMPATIBLE — macOS ships bash 3.2. No associative arrays, no
# mapfile, no ${var,,}, no fractional `read -t`.
#
# ─── Two rules this script follows, deliberately ───────────────────────────────
#
#  1. It freely sets up things it created itself. It NEVER changes something that was
#     already on your computer without asking first, explaining what it wants to change
#     and why.
#  2. Anything needing your password is announced before it happens, with the reason.
#
# All the consent questions are asked ONCE, up front, so you can walk away during the
# long build instead of babysitting prompts.
#
# ─── and where each of them is actually enforced  (#226) ───────────────────────
# Both used to be kept by whoever wrote the next line, which for rule 2 was not enough.
#
#   Rule 1 is survey() and ask_consent(): survey decides nothing and only records, every
#   item it appends to NEEDS[] is printed with its reason, and a `no` exits before anything
#   runs.
#
#   Rule 2 is ROOT_WANTS[] and ask_password(). The announcement is every need.*.why, which
#   20-messages.sh now checks one by one; the PROMPT is one `sudo -v` between ask_consent
#   and install_podman, so the password is asked at the announced moment and no later call
#   site prompts. Before that it was first demanded inside install_podman, after the consent
#   screen had told the student they could walk away -- true about what, silent about when.
#
#   And root is refused outright: survey()'s first act, above the step line.

set -u

# ═══════════════════════════════════════════════════════════════════════════════
#  THE SETTINGS COURSE STAFF EDIT
#
#  THE WORDS ARE NOT HERE ANY MORE. Every student-facing string this script prints is in
#  THE TEXT STUDENTS SEE at the foot of the file, reached by `msg <key>` -- one block of prose
#  with no shell syntax in it (issue #116). What is left here is the settings: which podman
#  version to install on a Mac, and how much of a Mac podman's virtual machine gets.
#
#  WHERE THE COURSE FILES COME FROM IS NOT HERE any more -- REPO_OWNER, REPO_NAME,
#  REPO_TAG and TARBALL live in install-cs193v.sh, which is the file that does the
#  downloading and the file staff publish. The podman floors moved too, into
#  files/cs193v-ui.sh, so that this script and the launcher read one pair rather than two.
# ═══════════════════════════════════════════════════════════════════════════════

# THE VERSION AND ITS DIGEST, AND THEY MOVE TOGETHER (#283). Bump one and the other is wrong,
# which is the point of them being adjacent: the .pkg is 71 MB fetched over HTTPS and handed
# straight to `sudo installer -pkg`, and `curl -f` catching a 404 or a cut-off transfer is not
# the same as knowing the bytes that arrived are the release that was asked for. A captive
# portal answering 200 with its own login page is a well-formed reply -- the same gap
# install-cs193v.sh names for the course tarball, and the reason install-cs193v-windows.cmd
# checks its own download against a SHA-256 before running it.
#
# A RELEASE ASSET IS HASHABLE WHERE A BRANCH TARBALL IS NOT, which is why this pin exists and
# why #232 argues against one for the course tree. This is an uploaded file, byte-stable for the
# life of the release, with its digest published upstream -- so a pinned version HAS a pinned
# digest and there is nothing to guess. GitHub promises nothing about the bytes of
# archive/refs/heads/*.tar.gz, and the 2023-01-30 compression change is what that cost everyone
# who had pinned one.
#
# WHERE TO GET THE NEW ONE. Both of these answer, and they agreed for 6.0.2 and 5.8.7. Take the
# line for the asset the pin is named after -- arm64 for one, amd64 for the other:
#
#   curl -fsSL https://github.com/containers/podman/releases/download/v6.0.2/shasums
#   gh api repos/containers/podman/releases/tags/v6.0.2 --jq '.assets[]|[.name,.digest]|@tsv'
#
# THE API FORM CARRIES A `sha256:` PREFIX AND THE shasums FORM DOES NOT. Paste the 64 hex
# characters only -- pkgsha:the-*-pin-is-64-lowercase-hex in 10-static.sh is what catches either
# shape of a hurried paste, since the shasums line is `<hex>  <filename>`.
#
# TWO PINS, BECAUSE TWO MAJORS (#350). Podman 6 removed Intel Mac support outright -- its release
# notes say so, and 6.x publishes no amd64 .pkg and no x86_64 VM image -- so an Intel Mac installs
# the 5.8 line instead, which podman supports as an LTS release until 2027-06-07. Each pin is named
# after podman's own asset token, and install_podman picks the pair by mac_cpu. They are bumped
# separately: nothing newer than 5.8 will ever run on an Intel Mac, so the AMD64 pair only moves
# within 5.8, and after that date there is no supported podman for Intel at all.
#
# BUMPING THE AMD64 PAIR NEEDS A MAC, not just a digest. 5.8.5 moved the bundled vfkit to a build
# whose Mach-O header claims macOS 26.0 (the link step stamps the build host); what decides whether
# it runs is what it imports, and 0.6.4 weak-links everything newer than macOS 12. A future build
# could get that wrong, and nothing here would see it -- so the recipe in tests/MANUAL.md has
# `vfkit --version` run on the oldest macOS the Intel floor below admits.
#
# AND NO SIGNATURE CHECK GOES BESIDE THIS, which is the tempting addition and the wrong one.
# `installer` evaluates TRUST, not identity: any Developer ID passes, no team identifier is
# pinned and notarization is not consulted, so bytes that match this digest necessarily carry
# the real signature while the converse does not hold. A trust evaluation is also a check
# against a clock -- certificates expire, and a refusal would then arrive mid-quarter on a
# pinned version whose bytes never changed. A digest cannot rot that way.
#
# NOR IS THE DIGEST FETCHED AT INSTALL TIME from the shasums asset above. It would travel the
# same connection from the same host to the same curl in the same second as the .pkg, so
# anything able to substitute one substitutes both and the pair is self-consistent. A digest is
# a pin only if it arrives by a different route than the thing it describes, and here that route
# is a person reading it once, by hand, and committing it.
PODMAN_MACOS_ARM64_VERSION="6.0.2"
PODMAN_MACOS_ARM64_SHA256="5a1d97f98f626cdb82dbd9932cf43102d1e9b6621627085fec2dcadf59743930"
PODMAN_MACOS_AMD64_VERSION="5.8.7"
PODMAN_MACOS_AMD64_SHA256="a05640de459ce1a7ecb8ece4af107f64523e5fa9ecda78f01df11d606394b1e2"
                                          # bump each PAIR together when you re-test -- and when
                                          # you do, check the .pkg still declares PODMAN_PKG_ID
                                          # (in files/cs193v-ui.sh) in its PackageInfo.

# WHICH INTEL MACS CAN BOOT THAT LINE'S VM (#350). Two floors, both facts about Apple's releases
# rather than choices, and survey refuses below them before it asks for anything:
#
#   INTEL_MACOS_MIN      vfkit boots the VM through Virtualization.framework's EFI loader, which
#                        is macOS 13. podman does not check this at `machine init` -- it fails at
#                        `machine start`, after the .pkg and a ~1 GB image have downloaded.
#   INTEL_PKU_MACOS_MIN  on an Intel CPU with PKU (reported on the 2020 MacBook Air, the four-port
#                        2020 13" MacBook Pro, the 2020 iMac and the 2019 Mac Pro; mac_has_pku asks
#                        the CPU rather than a model list), the 6.12+ guest kernel hangs at
#                        boot under Apple's hypervisor: podman#25121, lima#3334, reported on 15.0
#                        through 15.4 and on 14.6.1, fixed by Apple in 15.5. machine-os:5.8 carries
#                        no `nopku` workaround and nothing here has a timeout, so without this the
#                        install would hang forever. Every Mac with PKU can run 15.5 or later, so
#                        the refusal is always one Software Update away; Macs WITHOUT PKU -- the
#                        2017-19 ones, some stuck on 13 or 14 -- are not affected and not refused.
INTEL_MACOS_MIN="13.0"
INTEL_PKU_MACOS_MIN="15.5"

DEFAULT_DIR="$HOME/cs193v"
WSL_DISTRO="CS193V"

# How much RAM to hand the macOS virtual machine. podman's own default is 2048 MB, which is
# too small to build this image, so the size is chosen here rather than left to it.
#
# THE POLICY IS WSL2's, deliberately, because Windows answers the same question for the same
# kind of guest: half the host, capped at 8 GB. Borrowed rather than invented, so the number
# has a reference point outside this project rather than being one person's taste.
#
# WHY A CEILING AT ALL, since two tempting reasons are both false and were measured to be.
# It is NOT that a big VM costs the host that memory up front: on an 8 GB Mac with a 4 GiB
# machine running a container, krunkit's RSS was 0.89 GB, so libkrun demand-pages. And it is
# NOT that the figure is unrevisable: `podman machine set --memory` works on libkrun -- 4096 ->
# 4608 -> 4096, applied and reverted, on podman 6.0.2 -- whatever podman-machine-set(1) says
# about QEMU. BOTH MEASURED ON APPLE SILICON'S libkrun; an Intel Mac runs 5.8 on applehv (vfkit),
# where neither has been measured yet -- tests/MANUAL.md §5.3 asks (#350).
#
# It is that this workload does not benefit from more. The image is 2.48 GB (2.89 GB on
# arm64 with cf) and a cold build is 242 s; nothing here scales with a bigger VM, so the ceiling
# costs a student nothing they would have used, and a smaller ceiling leaves more of a laptop for
# the laptop. Raising it for a machine that really needs more is one `machine set --memory` away.
#
# The floor is ours: 4 GB is the smallest VM this build has been seen to work in (ERRORS.md's
# rig had 3.4 GB).
MAC_VM_SHARE_PCT=50
MAC_VM_MAX_GB=8
MAC_VM_MIN_GB=4

# And how much DISK to give it. Sized for a build rather than a download: a measured cold
# build peaks at 4.5 GB of disk to produce a 2.2 GB image (see ERRORS.md B5), and a quarter
# of student projects and node_modules goes on top of that. Set explicitly rather than left to
# podman's default, which is not something this script should silently depend on when the
# machine is now a build host and not just a run host.
#
# Costs nothing up front — the disk image is sparse, so this is a ceiling, not an
# allocation. `podman machine set --disk-size` can only GROW a disk, which is why the
# resize path below checks before asking.
MAC_VM_DISK_GB=64

say_welcome() {
    printf '\n'
    msg welcome
    printf '\n'
}

# Drawn by box() rather than typed out. Hand-drawn, this was the one STOP box in either
# script whose art had drifted — a column narrower than the one die() drew — and the
# missing right edge is why that was invisible for so long (issue #21).
#
# NOT EVERY INTEL MAC ANY MORE (#350): only one whose macOS cannot boot the VM, for one of the two
# reasons at INTEL_MACOS_MIN. Two keys rather than one with a placeholder for the reason, because
# the remedies differ -- a PKU Mac is one free update away, and a too-old one often cannot update at
# all -- and each key named literally, which is what lets 20-messages.sh find and measure them.
say_intel_mac() {                     # say_intel_mac too-old|needs-update MACOS_VERSION
    printf '\n'
    { printf '\n'
      case "$1" in
          too-old) msg err.intel-mac-too-old     "V=$2" "MIN=$INTEL_MACOS_MIN" ;;
          *)       msg err.intel-mac-update-macos "V=$2" "MIN=$INTEL_PKU_MACOS_MIN" ;;
      esac
      printf '\n'; } | box STOP "$C_RED" '  '
    printf '\n'
}

# The same shape as say_intel_mac above, and for the same reason: a machine this script cannot
# support is told so at the "Looking at your computer" step, before it has asked permission for
# anything. Asking to install things we have no way to install would be worse than refusing.
#
# NAMED FROM PRETTY_NAME rather than from a list of distros we know about. That is what keeps this
# to one branch: there is no `case` enumerating Arch, NixOS, openSUSE and Alpine, so nothing has to
# be added here when the next one turns up -- os-release supplies the name and the box reads
# correctly for any of them.
#
# WHY ARCH IS HERE and not in the install path: Arch is a rolling release, so pacman can only
# resolve a new package against its sync database, and if that database is ahead of what is
# installed -- which the ArchWiki notes happens whenever a `pacman -Syu` dies after its `-Sy` half
# succeeded -- installing one package upgrades some libraries and not others. That is the "partial
# upgrade" Arch does not support. It is guardable (refuse unless `pacman -Qu` is empty), but on a
# rolling system that usually means refusing anyway, and an Arch user is better served by a
# conversation than by a script guessing. .private/README.md records the full analysis.
say_unsupported_distro() {            # say_unsupported_distro PRETTY_NAME
    printf '\n'
    { printf '\n'
      msg err.unsupported-distro "PRETTY_NAME=${1:-a Linux we do not recognise}"
      printf '\n'; } | box STOP "$C_RED" '  '
    printf '\n'
}

# THE THIRD BOX OF THIS SHAPE, and the one that is not about the computer (#226). Same
# renderer and same reason as the two above -- stop before anything has been changed and say
# so -- but this one is `say_*` rather than `die` for a reason worth stating: die() signs off
# with die.trailer, "send all of the text above to course staff", and the remedy here is a
# command the student types themselves. Telling somebody to email us about their own `sudo` is
# how a refusal stops being read.
#
# WHY THE INSTALLER NEEDS ITS OWN. cs193v:801 refuses root as preflight's first act, so
# `sudo bash install-cs193v.sh` did eventually stop -- at build_image's `--rebuild`, 200 lines
# and one apt run later, with $HOME=/root and the subuid range granted to root. That refusal
# was the LAUNCHER's, which is why 25-installer.sh :: root:* asserts on this key rather than on
# the word "sudo": before this existed, every prose assertion passed against the wrong message.
say_as_root() {
    printf '\n'
    { printf '\n'; msg err.as-root; printf '\n'; } | box STOP "$C_RED" '  '
    printf '\n'
}

# AND A FOURTH, for the one setting this script would otherwise reverse. systemd=false in
# /etc/wsl.conf is not something Ubuntu writes and not something this course writes, so a student
# put it there -- and rule 1 at the top of this file is that we never change what was already on
# the computer without asking. Asking is worse than refusing here: "may I undo what you chose?" is
# not a question a setup script should be putting to anybody, and the fix is one word in a file
# they already know how to edit.
#
# NOT die(), for the reason none of the three above is die() either: die.trailer ends with "send
# all of the text above to course staff", and that is the wrong instruction for a line the student
# can read and correct themselves.
say_wsl_systemd_off() {               # say_wsl_systemd_off LINE
    printf '\n'
    { printf '\n'; msg err.wsl-systemd-off "LINE=$1"; printf '\n'; } | box STOP "$C_RED" '  '
    printf '\n'
}

# \\wsl.localhost\CS193V\home\student\cs193v\projects -- $DIR/projects named the way
# Windows Explorer needs it, and the reason the Windows sign-off cannot live in the .cmd
# (#218). The .cmd printed this path as a constant ending home\student\cs193v, which is
# right only until a student takes choose_dir's offer of a different directory -- and that
# menu runs on the Windows path exactly as it does everywhere else. $DIR is known here and
# nowhere else, which is what decides where this message is built.
win_projects_path() {
    printf '\\\\wsl.localhost\\%s%s' "$WSL_DISTRO" "$(printf '%s' "$DIR/projects" | tr / '\\')"
}

# ONE SIGN-OFF, AND WHICH ONE IS ALL CS193V_WINDOWS DECIDES (#218). A Windows install
# reaches here down the same road as a Mac one -- the .cmd runs this very script inside the
# WSL instance it has just made -- so without the branch a Windows student is told to cd and
# run ./cs193v with no mention of the `wsl -d` step that gets them back into the environment
# at all. The .cmd used to supply that afterwards in a block of its own, which is how an
# install came to end with two closing messages that disagreed about how to start.
#
# SET BY install-cs193v-windows.cmd AND BY NOTHING ELSE, like CS193V_PROVISION before it.
# The root pass does not get it: wsl-provision.sh prints no sign-off to choose between.
# FOUR ARMS NOW, AND THE SPLIT IS "DID THE ONE-CLICK ENTRY POINT GET MADE" rather than "which
# platform is this" (#134). #218 made this function the single sign-off; what it must not become
# is a single sign-off that is sometimes untrue. install_mac_app and install_win_shim are both
# advisory, so on the run where one of them warned, the message that follows it has to be the one
# that does not mention an application or a Start Menu entry -- which is exactly the text that
# was already here for the platform that has neither.
#
# WHICH IS WHY THERE ARE TWO NEW KEYS AND NOT FOUR. finished and finished.windows are unchanged
# and are now the FALLBACKS; finished.macos and finished.windows-shortcut are the arms that can
# promise a gesture. A Linux install reaches `finished` the way it always did, because
# MAC_APP_READY is empty everywhere the step does not run.
say_done() {
    printf '\n'
    if [ -n "${CS193V_WINDOWS:-}" ] && [ -n "$WIN_SHIM_READY" ]; then
        msg finished.windows-shortcut "DIR=$DIR" "DISTRO=$WSL_DISTRO" \
                                      "LABEL=$MAC_APP_LABEL" "UNC=$(win_projects_path)"
    elif [ -n "${CS193V_WINDOWS:-}" ]; then
        msg finished.windows "DIR=$DIR" "DISTRO=$WSL_DISTRO" \
                             "UNC=$(win_projects_path)"
    elif [ -n "$MAC_APP_READY" ]; then
        msg finished.macos "DIR=$DIR" "LABEL=$MAC_APP_LABEL"
    else
        msg finished "DIR=$DIR"
    fi
    printf '\n'
}

# ═══════════════════════════════════════════════════════════════════════════════
#  Logic below here
# ═══════════════════════════════════════════════════════════════════════════════

step()  { printf '  %s%s%s\n' "$C_CYAN" "$*" "$C_OFF"; }
ok()    { printf '    %s✓%s %s\n' "$C_GRN" "$C_OFF" "$*"; }
skip()  { printf '    %s· %s %s%s\n' "$C_DIM" "$*" "$(msg skip.suffix)" "$C_OFF"; }

# ─── the text catalogue ────────────────────────────────────────────────────────
# msg <key> [NAME=value ...] -- one entry out of THE TEXT STUDENTS SEE at the foot of this
# file. This is files/cs193v-ui.sh's msg() reading a heredoc instead of a file, and it is a
# fifth deliberate duplication alongside box(), version_lt, menu and ensure_podman_path, for
# the same reason all four exist: this script can source nothing.
#
# THE CATALOGUE IS A FUNCTION, NOT A VARIABLE, and that is not a style preference. The obvious
# `TEXT=$(cat <<'EOF' ... EOF\n)` does not parse: inside a command substitution bash lexes for
# the closing paren before the heredoc is recognised, so the first apostrophe in the prose --
# "the virtual machine's disk" -- opens a quote that never closes. Measured on this machine,
# and it fails at `bash -n`, so it could never have shipped; it is written down because the
# variable form is what anybody would reach for first.
#
# A `#` AT COLUMN 0 INSIDE THE CATALOGUE IS DROPPED, which msg() has no need to do and this
# does. Much of what makes those messages right is the note explaining why they say what they
# say -- see the Mac old-podman refusal -- and without this rule every one of those notes would
# have had to stay behind in the logic, next to a call site that no longer holds the words.

# note() prints exactly one line, so a multi-line advisory is one catalogue entry piped here
# rather than two or three consecutive note calls with the words split across them.
notes() { local l; while IFS= read -r l; do note "$l"; done; }

# ─── helpers ───────────────────────────────────────────────────────────────────
# WHICH DISTRO THIS IS, AND WHAT IT CALLS THINGS, IS NOT HERE ANY MORE (#217).
# os_release_field, distro_family, distro_packages and the PM_/PKG_ globals moved to
# install-utils.sh, sourced at the foot of this file, because wsl-provision.sh needs the same
# table: it installs the packages as root inside the CS193V WSL instance so that the student's
# account can keep a locked password. A second copy of the table is exactly the drift #195 and
# 10-static.sh's PT_REGISTRY gate exist to prevent.

host_ram_mb() {
    case "$(platform)" in
        macos) printf '%s' "$(( $(sysctl -n hw.memsize) / 1048576 ))" ;;
        *)     awk '/^MemTotal:/{printf "%d", $2/1024}' /proc/meminfo ;;
    esac
}

# ─── which Mac this is, and whether its macOS can boot the VM  (#350) ──────────
# THE HARDWARE, NOT THE PROCESS. `uname -m` answers for the shell that asks, and a Terminal running
# under Rosetta says x86_64 on an Apple Silicon Mac -- which the amd64 .pkg would then install onto
# without complaint, since it declares hostArchitectures="x86_64,arm64". hw.optional.arm64 is 1 on
# Apple Silicon whatever the process is, and does not exist on an Intel Mac. `uname -m` stays as a
# second yes, so a sysctl that fails in a NATIVE shell on Apple Silicon still reads arm64. The one
# case neither catches is a Rosetta shell with no sysctl at all -- and that shell fails earlier, at
# host_ram_mb, which needs the same sysctl.
mac_cpu() {                           # mac_cpu -> arm64 | x86_64
    if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] || [ "$(uname -m)" = arm64 ]; then
        printf 'arm64'
    else
        printf 'x86_64'
    fi
}

# PKU IS A WORD IN xnu's leaf7 LIST (osfmk/i386/cpuid.c), matched whole. AN ANSWER IT CANNOT READ
# IS A YES, because the two mistakes cost different amounts: calling a PKU Mac clean lets its VM
# hang with no timeout to end it, and calling a clean one PKU asks for a free macOS update.
mac_has_pku() {                       # mac_has_pku -> yes | no
    local f
    f="$(sysctl -n machdep.cpu.leaf7_features 2>/dev/null)"
    case " ${f:-PKU} " in
        *' PKU '*) printf 'yes' ;;
        *)         printf 'no' ;;
    esac
}

# The two floors at INTEL_MACOS_MIN, applied. THE PKU ONE FIRST: it is the higher of the two, and a
# PKU Mac below both would otherwise be sent to 13 and then, on the next run, to 15.5 -- one update
# too many, for a Mac that can reach 15.5 in one. version_lt PRINTS its answer and always exits 0,
# so it is compared and never tested -- the trap check_release's comment records.
intel_mac_verdict() {                 # intel_mac_verdict MACOS_VERSION yes|no -> too-old|needs-update|ok
    if [ "$2" = yes ] && [ "$(version_lt "$1" "$INTEL_PKU_MACOS_MIN")" = yes ]; then
        printf 'needs-update'
    elif [ "$(version_lt "$1" "$INTEL_MACOS_MIN")" = yes ]; then
        printf 'too-old'
    else
        printf 'ok'
    fi
}

# ─── consent survey ────────────────────────────────────────────────────────────
# Each entry that lands in NEEDS[] is something already on this computer that we would
# have to change, or something that needs the student's password. Nothing is done until
# they say yes.
NEEDS=()
NEEDS_WHY=()
need() { NEEDS[${#NEEDS[@]}]="$1"; NEEDS_WHY[${#NEEDS_WHY[@]}]="$2"; }

# ─── and which of them need root  (#226) ───────────────────────────────────────
# ONE LIST, NOT A SECOND COPY OF THE FLAG NAMES. The obvious `needs_root()` is a six-way `or`
# over the DO_* flags, and it would be a second place that has to learn about a seventh
# privileged step -- silently, because a flag missing from it reads exactly like a flag that
# needs no privilege. Appending here instead means the gate cannot fall behind the steps: a
# step that asks for root without registering is a step with no consent line either, which is
# the thing this script is loudest about.
#
# SEPARATE FROM NEEDS[] rather than a third column of it, for one machine that has neither
# shape: the WSL arm that CREATES /etc/wsl.conf records an ok() and no need(), because rule 1
# is about changing what was already here and that file was not. It still runs `sudo tee`. So
# "needs consent" and "needs root" are genuinely different sets, and this is the second one.
ROOT_WANTS=()
wants_root() { ROOT_WANTS[${#ROOT_WANTS[@]}]="$1"; }
need_root()  { need "$1" "$2"; wants_root "$1"; }
needs_root() { [ "${#ROOT_WANTS[@]}" -gt 0 ]; }
# The labels, as the consent screen would have listed them, for a refusal that has to say what
# it wanted the password FOR. Only ever called when the list is non-empty.
root_wants() { printf '  - %s\n' ${ROOT_WANTS[@]+"${ROOT_WANTS[@]}"}; }


survey() {
    # ABOVE THE STEP LINE, not under it, and that is the one thing about this gate worth
    # arguing. The two refusals below report a property of the COMPUTER, so they belong under
    # "Looking at your computer"; being root is a property of the INVOCATION, and printing a
    # heading about the machine before refusing the command would misfile it. It also makes
    # "it refuses before it looks at anything" something a test can assert -- see
    # 25-installer.sh :: root:refuses-before-it-looks.
    #
    # UNCONDITIONAL, AND #217 IS WHY IT GETS TO STAY THAT WAY. Its WSL provisioning pass runs
    # as root on purpose -- but it is a SEPARATE FILE with the mirror of this gate as its own
    # first act (`[ "$(id -u)" = 0 ] || die` in wsl-provision.sh), and install-cs193v.sh
    # chooses between the two before either runs. So course-install.sh is never the root pass,
    # this needs no exception, and none is written: an escape hatch here would be a hatch
    # nothing opens.
    if [ "$(id -u)" -eq 0 ]; then say_as_root; exit 1; fi

    step "$(msg step.survey)"

    # THE MAC'S CPU, NOT THE SHELL'S, on a Mac: a Rosetta Terminal on Apple Silicon reports arm64
    # here because that is what install_podman will act on (#350). See HOST_ARCH.
    ok "$(msg ok.platform "PLAT=$PLAT" "ARCH=$HOST_ARCH")"

    # AN INTEL MAC IS NO LONGER REFUSED FOR BEING ONE (#350) -- it installs Podman 5.8 from its own
    # pin -- but it is refused HERE, before consent, if its macOS cannot boot that line's VM. The
    # two reasons are at INTEL_MACOS_MIN. Both need the version, so a sw_vers that cannot answer is
    # a machine that is broken rather than old, and a staff problem rather than a student's.
    # SYSTEM_VERSION_COMPAT cleared because it makes sw_vers report Big Sur and later as 10.16.
    if [ "$PLAT" = macos ] && [ "$HOST_ARCH" = x86_64 ]; then
        local macv verdict
        macv="$(SYSTEM_VERSION_COMPAT=0 sw_vers -productVersion 2>/dev/null)"
        case "$macv" in
            ''|*[!0-9.]*) die "$(msg err.mac-version-unreadable)" ;;
        esac
        verdict="$(intel_mac_verdict "$macv" "$(mac_has_pku)")"
        case "$verdict" in
            too-old|needs-update) say_intel_mac "$verdict" "$macv"; exit 1 ;;
        esac
    fi

    # THE SECOND UNSUPPORTED-MACHINE REFUSAL, beside the Intel Mac one above and for the same
    # reason: stop at "Looking at your computer", before ask_consent has offered to change
    # anything. distro_family() returns `unsupported` for everything that is not Debian- or
    # Fedora-family, so Arch, NixOS, openSUSE and Alpine all arrive here without being named
    # anywhere in this script.
    if [ "$PLAT" != macos ] && [ "$DISTRO" = unsupported ]; then
        say_unsupported_distro "$(os_release_field PRETTY_NAME)"; exit 1
    fi

    # ISSUE #121, AND THE SECOND BUG IT CAUSED. Without this, a student re-running this script
    # in the window that ran it the first time is seen as having NO podman -- so it re-downloads
    # 75 MB, asks for the password again, and re-runs `sudo installer`, whose preinstall does
    # `rm -rf /opt/podman` and takes the virtual machine and every container in it. All to
    # reinstall what is already sitting there.
    #
    # IT ALSO CHANGES A REFUSAL, and the next reader will ask, so: a Mac carrying a podman OLDER
    # than MIN_PODMAN_MACOS in a directory PATH does not name is now refused below, where before
    # it was invisible and got silently replaced. That is not a regression. The same refusal
    # already fired for that student in any login shell; what this removes is a refusal that
    # depended on which KIND of shell they happened to type in, which is not a property anybody
    # can report or act on.
    ensure_podman_path
    if [ -n "$PODMAN_PATH_ADDED" ]; then
        msg note.podman-path "DIR=$PODMAN_PATH_ADDED" | notes
    fi
    if command -v podman >/dev/null 2>&1; then
        local v; v="$(podman --version 2>/dev/null | awk '{print $NF}')"
        if [ "$(version_lt "${v:-0}" "$MIN_PODMAN")" = yes ]; then
            # ─── platform-specific, because the right answer differs completely ────────
            #
            # ON LINUX the answer is upgrade: apt has a newer podman or it does not, and if it
            # does not the student is on a release older than the floor admits, which is a
            # conversation with staff rather than a command.
            #
            # ON A MAC the answer is UNINSTALL, and the old message got this wrong in a way worth
            # spelling out. It said "open Podman Desktop and let it update itself" -- but THIS
            # SCRIPT does not install Podman Desktop. It installs the .pkg from podman's GitHub
            # releases into /opt/podman (install_podman below). So a student who ran this script a
            # year ago and now has an old podman was being told to open an application they have
            # never had. Homebrew users likewise.
            #
            # AND UNINSTALL IS BETTER THAN UPGRADE HERE even when Podman Desktop IS present:
            # re-running this script installs the pinned version for this Mac's CPU, which is the
            # one the macOS path is tested against, rather than whatever Podman Desktop ships this
            # week.
            #
            # WHICH uninstall depends on how it got there, and `command -v podman` mostly says:
            # /opt/podman/bin is the .pkg (ours or Podman Desktop's) and /opt/homebrew/bin is
            # Apple Silicon's Homebrew. INTEL'S HOMEBREW IS /usr/local (#350), and so was an old
            # .pkg's link, so there the path cannot tell them apart and the link's target has to:
            # Homebrew links into its Cellar, as `../Cellar/podman/X/bin/podman`. This arm is live
            # on Intel -- Homebrew's podman formula is arm64-only on macOS since 6.0, so an Intel
            # Homebrew podman is an old one -- and the .pkg advice would have the student delete
            # Homebrew's link by hand.
            #
            # NOTHING IS DONE FOR THEM, deliberately. Removing somebody's podman can destroy a
            # `podman machine` VM and every container in it, and this script's whole contract is
            # that it changes nothing without asking (ask_consent). A destructive step the student
            # takes knowingly is right; one this script takes on their behalf, while reporting a
            # version problem, is not.
            if [ "$PLAT" = macos ]; then
                local where how
                where="$(command -v podman 2>/dev/null)"
                case "$where $(readlink "$where" 2>/dev/null)" in
                    /opt/homebrew/*|*/Cellar/*) how="$(msg err.podman-old-mac.how-homebrew)" ;;
                    *) how="$(msg err.podman-old-mac.how-pkg "WHERE=${where:-/opt/podman/bin/podman}")" ;;
                esac
                die "$(msg err.podman-old-mac "V=$v" "MIN=$MIN_PODMAN" "HOW=$how")"
            fi
            # THE COMMAND COMES FROM THE TABLE, so there is one source for it and a family added
            # later cannot be told to run apt. 25-installer.sh's podman-old:refused reads the same
            # table entry and renders this message with it -- on a Linux host; on a Mac it forks to
            # err.podman-old-mac above, which is what #261 was -- so a family whose command went
            # missing fails there rather than shipping a refusal with a blank remedy.
            die "$(msg err.podman-old-linux "V=$v" "MIN=$MIN_PODMAN" "UPGRADE=$PM_UPGRADE")"
        fi
        ok "$(msg ok.podman "V=$v")"
    else
        DO_PODMAN_INSTALL=yes
        case "$PLAT" in
            macos) need_root "$(msg need.podman-mac)" "$(msg need.podman-mac.why)" ;;
            *)     need_root "$(msg need.podman-linux \
                            "PKGS=$PKG_PODMAN${PKG_UIDMAP:+ $(msg need.podman-linux.and "PKG=$PKG_UIDMAP")}")" \
                        "$(msg need.podman-linux.why)" ;;
        esac
    fi

    # The ssh CLIENT, not a server. cs193v runs it on this computer to carry the course ports
    # into the container's own loopback; nothing listens for incoming ssh anywhere.
    if command -v ssh >/dev/null 2>&1 && command -v ssh-keygen >/dev/null 2>&1; then
        ok "$(msg ok.ssh)"
    elif [ "$PLAT" = macos ]; then
        # Every supported macOS ships openssh-client, so this means something unusual about
        # the machine, and guessing at a fix would be worse than saying so.
        die "$(msg err.ssh-missing-mac)"
    else
        DO_SSH_INSTALL=yes
        need_root "$(msg need.ssh "PKG=$PKG_SSH")" "$(msg need.ssh.why)"
    fi

    # THE DOWNLOAD TOOL, and the one thing this script assumed it could run and could not. curl
    # ships with macOS and is in the Ubuntu WSL image, but it is NOT in the Ubuntu DESKTOP image:
    # the 26.04 and 24.04 manifests both carry wget and libcurl4t64 and no curl. So fetch_files'
    # unguarded curl failed for an entire platform, and told the student "This is usually a
    # network problem" about a machine that had no curl -- after consent, apt and usermod had
    # already run.
    #
    # THE WINDOWS PATH ALREADY SOLVED ITS HALF, and this is the other half rather than a second
    # copy of it. install-cs193v-windows.cmd installs curl inside the CS193V environment before
    # this script exists, because it needs curl to DOWNLOAD it -- so on that path the probe below
    # finds curl and says so. Nothing does that for a student on an Ubuntu desktop, which is the
    # gap this closes.
    #
    # A PREREQUISITE, NOT A FALLBACK. A wget path would double the one pipeline whose
    # pipefail-and-sentinel reasoning is load-bearing, and it would never run on a Mac or on a
    # staff machine, which is the definition of a path that rots. Installing it costs the student
    # nothing extra either: podman and uidmap are absent from that same desktop image, so apt is
    # already running and the password has already been asked for.
    if command -v curl >/dev/null 2>&1; then
        ok "$(msg ok.curl)"
    elif [ "$PLAT" = macos ]; then
        # Every supported macOS ships /usr/bin/curl, so this is the ssh case again -- something
        # unusual about the machine, and guessing at a fix would be worse than saying so.
        die "$(msg err.curl-missing-mac)"
    else
        DO_CURL_INSTALL=yes
        need_root "$(msg need.curl "PKG=$PKG_CURL")" "$(msg need.curl.why)"
    fi
    # THIS ITEM IS REACHED BY A MACHINE THAT ALREADY DOWNLOADED SUCCESSFULLY, which is the part
    # worth stating: since #221 install-cs193v.sh needs curl OR wget before it can fetch anything,
    # so anyone arriving here has one of the two. A stock Ubuntu Desktop arrives with wget and no
    # curl, and this is where it is offered the curl it is still missing.
    #
    # SO THE REASON CHANGED WITHOUT THE CODE CHANGING. curl is no longer needed to fetch the
    # course files -- that already happened, possibly by wget -- but it is still needed for its
    # own sake: install_podman's macOS arm fetches the .pkg with it, and the launcher uses it
    # afterwards. need.curl.why says that rather than claiming this script does the downloading.
    # 26-installer-sandbox.sh's sb-wget is the case that comes through here.

    # THE SETUID HELPERS, PROBED SEPARATELY FROM PODMAN, which is the entire point. uidmap is
    # already in the package list, but only in the arm that installs podman (install_podman
    # below) -- and on Ubuntu uidmap is a RECOMMENDS of podman rather than a Depends, so the two
    # really do come apart: --no-install-recommends, a podman installed by hand, an image built
    # with recommends off. On a machine like that nothing installed them and nothing noticed.
    #
    # NOT THE SAME QUESTION AS THE SUBUID RANGE BELOW. That is /etc/subuid, the block of id
    # numbers; these are the setuid programs that consume it, and a machine can have either
    # without the other. Without them podman answers everything with `exec: "newuidmap":
    # executable file not found`, and this script stops later in check_podman -- with a message
    # suggesting `podman machine start`, which is a Mac command. Caught here so the diagnosis
    # names the missing package instead.
    if [ "$PLAT" != macos ]; then
        if command -v newuidmap >/dev/null 2>&1 && command -v newgidmap >/dev/null 2>&1; then
            ok "$(msg ok.uidmap)"
        else
            # AN IMPOSSIBLE STATE ON SOME FAMILIES, refused rather than half-handled. PKG_UIDMAP
            # is empty wherever the setuid helpers are not a separable package -- on Fedora they
            # come with shadow-utils, which also owns usermod, so a machine cannot have podman and
            # lack them. If it somehow does, there is no package to name: the consent line would
            # read "Install " and the install would ask for nothing. Same treatment as the missing
            # ssh on a Mac below -- say so and stop, rather than guess.
            if [ -z "$PKG_UIDMAP" ]; then
                die "$(msg err.uidmap-missing)"
            fi
            DO_UIDMAP_INSTALL=yes
            # ONE ITEM PER APT CALL. When podman is being installed, its own consent item already
            # says "(and uidmap)" and its package list already carries it, so a second item here
            # would describe one change twice.
            if [ "$DO_PODMAN_INSTALL" = no ]; then
                need_root "$(msg need.uidmap "PKG=$PKG_UIDMAP")" "$(msg need.uidmap.why)"
            fi
        fi
    fi

    if [ "$PLAT" = macos ]; then
        if podman machine list --format '{{.Name}}' 2>/dev/null | grep -q .; then
            local vm_mb; vm_mb="$(podman machine inspect --format '{{.Resources.Memory}}' 2>/dev/null | head -1)"
            local want_mb; want_mb="$(mac_vm_target_mb)"
            if [ -n "$vm_mb" ] && [ "$vm_mb" -lt "$(( want_mb * 80 / 100 ))" ]; then
                DO_MACHINE_RESIZE=yes
                need "$(msg need.vm-memory "HAVE=$vm_mb" "WANT=$want_mb")" \
                     "$(msg need.vm-memory.why)"
            else
                skip "$(msg skip.vm-size)"
            fi
        else
            DO_MACHINE_INIT=yes
            ok "$(msg ok.vm-will-be-created)"
        fi
    fi

    if [ "$PLAT" = wsl ]; then
        # SCOPED TO [boot], and the reader is install-utils.sh's -- the same one root_step_wslconf
        # checks its own write with, so the two cannot disagree about one file (#228).
        local wsl_line; wsl_line="$(wsl_boot_systemd /etc/wsl.conf)"
        if wsl_systemd_is_on "$wsl_line"; then
            skip "$(msg skip.wsl-systemd)"
        elif [ -n "$wsl_line" ]; then
            # THE [boot] SECTION SETS systemd, AND NOT TO true. Refused here rather than carried
            # into ask_consent, the way an unsupported distro is: a consent screen at this point
            # would be asking permission to undo a decision the student had already made, and
            # nothing after it is right whichever way they answer.
            say_wsl_systemd_off "$wsl_line"; exit 1
        elif [ -f /etc/wsl.conf ]; then
            DO_WSLCONF=yes
            need_root "$(msg need.wslconf)" "$(msg need.wslconf.why)"
        else
            DO_WSLCONF=yes
            # NO need(), AND STILL ROOT. Creating a file that was not here is rule 1's
            # "things it created itself", so nothing is owed a consent question -- but
            # `sudo tee` is what creates it, so rule 2 is owed the announcement. Before
            # #226 this was the one machine that got neither: a WSL box with no
            # /etc/wsl.conf and nothing else pending was told "Nothing on your computer
            # needs to change" and then asked for a password.
            wants_root "$(msg need.wslconf)"
            ok "$(msg ok.wsl-systemd-planned)"
        fi
    fi

    if [ "$PLAT" != macos ]; then
        if grep -q "^$(id -un):" /etc/subuid 2>/dev/null; then
            skip "$(msg skip.subuid)"
        else
            DO_SUBUID=yes
            need_root "$(msg need.subuid)" "$(msg need.subuid.why)"
        fi
    fi

    # ─── and the last question, which is about the password rather than the machine ───
    # RULE 2 SAYS the password is announced before it happens; it did not say the password
    # can be GOT. Before this, a machine with no sudo, or a sudo its owner is not allowed to
    # use, sailed through the consent screen -- which promises they can walk away -- and died
    # in install_podman with apt's own words, after the download.
    #
    # LAST, so every DO_* is settled and root_wants() can name the whole list. Still inside
    # survey, so it is ahead of choose_dir and ask_consent and nothing has been changed: the
    # only thing either arm does is ASK sudo a question.
    #
    # TWO ARMS AND NOT THREE. `sudo -n true` failing does not say WHY -- "needs a password",
    # "not in sudoers" and "no matching rule" are one exit status, and telling them apart
    # means parsing sudo's stderr, which is localised and differs between sudo and the sudo-rs
    # Ubuntu 26.04 ships. So the only failures refused here are the two that are certain from
    # the outside: there is no sudo to ask, or there is no terminal to answer it. Everything
    # else is left to ask_password, which asks and reports what sudo said.
    #
    # ONE CASE IN THAT RESIDUE DESERVES BETTER and is #240: an account permitted by sudoers
    # whose password is LOCKED fails this probe exactly as an ordinary one does, so we prompt
    # and nothing the student can type will work. `passwd -S` reads it, but no machine a
    # student owns arrives in that state today -- it comes with #217's automated account -- so
    # it is filed with the measurements rather than guessed at here.
    needs_root || return 0
    if ! command -v sudo >/dev/null 2>&1; then
        die "$(msg err.no-sudo "WANTS=$(root_wants)")"
    fi
    # `</dev/null` AND `2>/dev/null`, and the first one is load-bearing rather than tidy.
    # MEASURED: sudo defaults to use_pty on Ubuntu, so it takes a pty of its own and RELAYS this
    # terminal's input to the command -- and a keystroke already sitting in the terminal buffer
    # goes into that relay and is gone. The suite drives the consent menu by writing its
    # keystrokes ahead of time, so the `2` meant for ask_consent was eaten HERE and the menu
    # then waited for input that had already been consumed: 26-installer-sandbox.sh's sb-noans
    # sat to its 300 s ceiling. A probe has no business reading the terminal, so it does not get
    # one. The redirect is safe by definition: `-n` means sudo never prompts, so there is
    # nothing for it to read.
    #
    # `2>/dev/null` because a real sudo says "a password is required" on stderr here, and that
    # is this script's question rather than the student's news -- ask_password delivers it in
    # words a student can act on.
    if ! sudo -n true </dev/null 2>/dev/null && [ ! -t 0 ]; then
        die "$(msg err.sudo-no-terminal "WANTS=$(root_wants)")"
    fi
}

mac_vm_target_mb() {
    local host_gb share
    host_gb=$(( $(host_ram_mb) / 1024 ))
    share=$(( host_gb * MAC_VM_SHARE_PCT / 100 ))
    [ "$share" -gt "$MAC_VM_MAX_GB" ] && share="$MAC_VM_MAX_GB"
    [ "$share" -lt "$MAC_VM_MIN_GB" ] && share="$MAC_VM_MIN_GB"
    printf '%d' $(( share * 1024 ))
}

ask_consent() {
    if [ "${#NEEDS[@]}" -eq 0 ]; then
        step "$(msg step.nothing-to-change)"
        return 0
    fi
    printf '\n'
    step "$(msg step.consent "N=${#NEEDS[@]}")"
    printf '\n'
    local i=0
    while [ "$i" -lt "${#NEEDS[@]}" ]; do
        printf '    %d. %s\n' "$((i + 1))" "${NEEDS[$i]}"
        printf '%s\n' "${NEEDS_WHY[$i]}" | fold -s -w 66 | sed 's/^/       /'
        printf '\n'
        i=$((i + 1))
    done
    menu 0 "$(msg menu.consent.stop)" "$(msg menu.consent.go)"
    if [ "$MENU_CHOICE" -ne 1 ]; then
        printf '\n'
        msg consent.declined
        printf '\n'
        # NOT 0, because nothing was installed (#225). install-cs193v-windows.cmd reads 0 as a
        # finished install and goes on to make the Start Menu entry. 2 rather than 1 so a caller
        # can tell "the student said no" apart from a refusal, which is always 1.
        exit 2
    fi
}


# ─── is this the current release?  (#282) ──────────────────────────────────────
# WHAT THE PIN COST, AND THIS IS THE PAYMENT. Before #232 the bootstrap fetched refs/heads/main,
# so "re-run the installer" delivered current code even to a student who never heard a fix was
# published -- which install-cs193v.sh's own header advertises as the standard answer when
# something is broken later. Under a pinned tag, re-running a stale copy re-installs the identical
# broken tree, and the student's report is indistinguishable from a fresh install. Nothing local
# can see it: the recipe, the launcher and this script all arrived in one tarball and agree with
# each other perfectly. Only the network knows.
#
# EARLY, AND BEFORE choose_dir. Telling a student their installer is out of date AFTER installing
# the out-of-date thing is useless at the one moment it could be acted on -- and there is no point
# asking them to type an install directory for something you are about to call stale. After
# survey, though: an unsupported OS should get THAT refusal rather than this prompt.
#
# FAIL OPEN ON EVERYTHING. Offline, captive portal, non-200, a malformed or empty feed, no
# downloader, a version that does not parse -- every one of those returns 0 and installs. This is
# a nicety; refusing to install because we could not ask is strictly worse than installing
# something slightly old.
#
# AND IT PROMPTS ONLY ON A DEFINITE ANSWER, with continue as the default so that an off-tty run
# carries on: menu() picks the default index when stdin or stdout is not a terminal, and index 0
# is the option that proceeds. That matches every other menu in this file -- the safe default is
# the one that changes least -- except that here "changes least" is to keep going.
#
# THE MESSAGE NAMES NO FILE, and that is deliberate. On macOS and Linux the stale artefact is
# install-cs193v.sh; on Windows it is install-cs193v-windows.cmd; and both are published under
# names carrying a version, so a student's copy may be called install-cs193v-1.2.0.sh. Naming any
# of those would be wrong for somebody. "Download the current installer from the course website"
# is right for everyone, and needs no platform switch.
check_release() {
    [ -n "$TAGS_URL" ] || return 0
    # NOT ON A STAFF RUN, and this is what keeps the everyday suite offline. Under CS193V_TARBALL
    # the tree being installed is a working copy rather than a release, so "is the release I
    # fetched current" has no answer worth printing -- and the bootstrap has already said, in as
    # many words, that the course files are not being checked. Without this every case in the shim
    # and install tiers would reach for the network, and on a machine with none each would pay the
    # timeout.
    #
    # WHICH MEANS THE CHECK IS DRIVEN AS A FUNCTION, not through a whole install: 25-installer.sh
    # carves it out with carve_func and hands it a file:// feed. That is the same door the apt
    # progress block is tested through, and for the same reason -- the interesting behaviour is
    # reachable in milliseconds and the install around it is not the subject.
    [ -z "${CS193V_TARBALL:-}" ] || return 0
    local have want feed
    have="${REL_TAG#release-}"
    case "$have" in [0-9]*.[0-9]*.[0-9]*) ;; *) return 0 ;; esac
    # INSIDE $BOOT_TMP, so boot_cleanup takes it away on every path out of this script -- and
    # BESIDE the tree rather than inside it, because $BOOT_TREE is the directory the bootstrap
    # hashed and a file appearing in there afterwards would make a second run of the manifest
    # disagree with the first.
    feed="$BOOT_TMP/tags.atom"
    fetch_quietly "$TAGS_URL" "$feed" || return 0
    want="$(newest_release "$feed")"
    rm -f "$feed"
    [ -n "$want" ] || return 0
    # PRINTS, NOT RETURNS -- see newest_release's note on the same trap. As
    # `version_lt ... || return 0` this never returned early, because awk exits 0 either way, so
    # every run would have warned -- including a student already on the current release.
    [ "$(version_lt "$have" "$want")" = yes ] || return 0
    step "$(msg step.newer-release)"
    msg note.newer-release "HAVE=$have" "WANT=$want" | notes
    menu 0 "$(msg menu.newer-release.go "HAVE=$have")" "$(msg menu.newer-release.stop)"
    [ "$MENU_CHOICE" -eq 0 ] && return 0
    printf '\n'
    msg newer-release.stopped
    printf '\n'
    # 2, FOR ask_consent's REASON (#578): the student stopped, nothing was installed, and
    # install-cs193v-windows.cmd reads 0 as a finished install.
    exit 2
}

# ─── the password, once, where the consent screen said it would be  (#226, #223) ────
# THE HALF THAT MAKES RULE 2 TRUE rather than merely worded. Every need.*.why says "needs your
# password", and that announcement was honest about WHAT and silent about WHEN: the first
# prompt arrived inside install_podman, after the consent screen had told the student they
# could walk away. One `sudo -v` here means the password is asked at the announced moment and
# no later call site prompts at all -- which is what #223 asks for, without a notice bolted to
# each of the six.
#
# AFTER CONSENT, NOT BEFORE. A password demanded before the menu would be one the student had
# not yet agreed to give, and declining afterwards would leave them having typed it for
# nothing.
#
# SILENT WHEN NOTHING IS NEEDED, and that is a claim about wording as much as about noise: on a
# machine with passwordless sudo -- the WSL environment #217 builds, every fixture in
# 26-installer-sandbox.sh -- a step saying "you will be asked for your password" would be
# describing a prompt that never comes.
#
# ONE PRIME COVERS ALL SIX CALL SITES because of where they are: install_podman, setup_subuid
# and setup_wslconf all run within a couple of minutes of this line, well inside sudo's
# timestamp. A pathologically slow package manager can still outlast it and prompt again --
# that is a degradation of this fix, not a return to the bug, and it is the reason the prime is
# here rather than in survey.
ask_password() {
    needs_root || return 0
    # `</dev/null` for the reason survey's copy of this gives at length: a probe that reads the
    # terminal eats a keystroke the menus were promised. `sudo -v` below deliberately does NOT
    # get the redirect -- reading the password from the terminal is its whole job.
    sudo -n true </dev/null 2>/dev/null && return 0
    step "$(msg step.password)"
    msg note.password-why | notes
    sudo -v || die "$(msg err.sudo-refused "WANTS=$(root_wants)")"
}

# ─── steps ─────────────────────────────────────────────────────────────────────
choose_dir() {
    step "$(msg step.choose-dir)"
    if [ -n "${CS193V_DIR:-}" ]; then
        DIR="$CS193V_DIR"; ok "$(msg ok.dir-from-env "DIR=$DIR")"; return
    fi
    if [ ! -t 0 ]; then DIR="$DEFAULT_DIR"; ok "$DIR"; return; fi
    printf '\n'
    menu 0 "$(msg menu.dir.default "DEFAULT=$DEFAULT_DIR")" "$(msg menu.dir.other)"
    if [ "$MENU_CHOICE" -eq 0 ]; then
        DIR="$DEFAULT_DIR"
    else
        printf '    %s ' "$(msg prompt.path)"; IFS= read -r DIR
        case "$DIR" in
            '')  DIR="$DEFAULT_DIR" ;;
            # ${DIR#"~"/} WITH THE TILDE QUOTED. The pattern half of a #-expansion is
            # tilde-EXPANDED, so the unquoted form asked to strip a literal "/home/you/"
            # from a string beginning "~/" -- which matches nothing, strips nothing, and
            # built $HOME/~/whatever: the course installed into a directory named "~"
            # inside the student's home. The case pattern above was always right; only the
            # strip was wrong, which is why it looked correct.
            "~"/*) DIR="$HOME/${DIR#"~"/}" ;;
        esac
    fi
    ok "$DIR"
}

# Installs podman and, on apt platforms, whichever of the ssh client, curl and the uidmap
# helpers this machine turns out to be missing.
#
# openssh-client belongs here rather than in an error message the launcher prints: it is a
# machine prerequisite exactly like podman and uidmap, and this script is what provisions the
# machine. cs193v uses it to forward the course ports from the student's loopback into the
# container's, so without it the container works but nothing in it is reachable from a
# browser. Macs ship it, and it is not apt-installable there, so DO_SSH_INSTALL is only ever
# set on linux/wsl.
#
# curl is here for the same reason and on the same terms: this script cannot fetch the course
# files without it, the Ubuntu desktop image does not have it, and macOS and the WSL image both
# do -- so DO_CURL_INSTALL, like DO_SSH_INSTALL, is only ever set on linux/wsl.
#
# ALL FOUR ARE GATED INDEPENDENTLY, and each of the three extras exists because folding it into
# podman's flag skipped it on a machine that really needed it. A machine with podman and no ssh
# is a real case (a minimal WSL distro); a machine with podman and no curl is a real case (any
# Ubuntu desktop where podman was installed by hand); and a machine with podman and no
# newuidmap is a real case, because apt lists uidmap as a RECOMMENDS of podman rather than a
# Depends. uidmap is the one that has to be asked for twice over -- once as part of podman's own
# package list, once on its own -- which is why the two arms below look asymmetric.
install_podman() {
    if [ "$DO_PODMAN_INSTALL" = no ] && [ "$DO_SSH_INSTALL" = no ] \
       && [ "$DO_CURL_INSTALL" = no ] && [ "$DO_UIDMAP_INSTALL" = no ]; then
        skip "$(msg skip.prereqs)"; return
    fi
    # ${pkgs:+$pkgs } RATHER THAN "$pkgs name", so an empty list does not open with a space.
    # It never showed while the only way in was a machine missing podman as well: `Installing
    # podman uidmap openssh-client` reads the same either way. A machine missing nothing but
    # curl printed `Installing  curl`, with two spaces, the first time one existed.
    local pkgs=""
    [ "$DO_PODMAN_INSTALL" = yes ] && pkgs="$PKG_PODMAN${PKG_UIDMAP:+ $PKG_UIDMAP}"
    [ "$DO_SSH_INSTALL" = yes ]    && pkgs="${pkgs:+$pkgs }$PKG_SSH"
    # ca-certificates WITH IT, for the reason install-cs193v-windows.cmd gives where it installs
    # the same pair: without them curl exits 60, and an SSL failure reads as a network problem
    # just like a missing curl did. Present in every image we checked, so this is usually a no-op
    # -- but a machine minimal enough to lack curl is exactly the one that might lack these too.
    [ "$DO_CURL_INSTALL" = yes ]   && pkgs="${pkgs:+$pkgs }$PKG_CURL${PKG_CA:+ $PKG_CA}"
    # ONLY WHEN PODMAN IS NOT ALREADY BRINGING IT, or apt would be handed the same name twice.
    [ "$DO_PODMAN_INSTALL" = no ] && [ "$DO_UIDMAP_INSTALL" = yes ] && pkgs="${pkgs:+$pkgs }$PKG_UIDMAP"
    step "$(msg step.installing "PKGS=${pkgs:-podman}")"
    case "$PLAT" in
        linux|wsl)
            # THE PRIVILEGED PART IS NOT HERE ANY MORE (#217). The refresh, the install and the
            # two refusals that go with them are root_step_packages in install-utils.sh, and
            # wsl-provision.sh runs that same function as root inside a new CS193V WSL instance
            # before this script ever starts. What is left here is the handover: the list this
            # machine turned out to need, assembled above from the DO_* flags the consent screen
            # was worded from. An empty list is a no-op there, which is what makes the root pass
            # safe to run again.
            PKGS="$pkgs"
            root_step_packages
            ;;
        macos)
            local asset='' ver='' want='' pkg url got
            # THE PIN IS PICKED BY THE HARDWARE (#350), before anything is fetched, because the URL
            # needs its version. mac_cpu answers one of these two, and anything else leaves the URL
            # without a version -- a 404, err.podman-download -- and `want` empty, which the
            # comparison below refuses whatever `got` is.
            case "$HOST_ARCH" in
                arm64)  asset=arm64; ver="$PODMAN_MACOS_ARM64_VERSION"
                        want="$PODMAN_MACOS_ARM64_SHA256" ;;
                x86_64) asset=amd64; ver="$PODMAN_MACOS_AMD64_VERSION"
                        want="$PODMAN_MACOS_AMD64_SHA256" ;;
            esac
            pkg="$(mktemp "${TMPDIR:-/tmp}/podman.XXXXXX").pkg"
            url="https://github.com/containers/podman/releases/download/v${ver}/podman-installer-macos-${asset}.pkg"
            note "$(msg note.downloading "URL=$url")"
            # THE NOTE STAYS ABOVE THE BLOCK, and anything else that wants saying does too: the
            # block has to be the last thing printed until it is finished with, because every
            # frame addresses itself relative to where the cursor is and the animator overdraws
            # whatever else arrives within 100 ms.
            setup_meter_start 2 "$(msg meter.pkg-downloading)"
            # NOT -s ANY MORE, and that is what makes a box worth having here at all: silent curl
            # leaves eight blank rows for the length of a 71 MB download. MEASURED rather than
            # assumed -- curl writes its progress meter to stderr even when stderr is a pipe, so
            # 2>&1 puts a percentage, a rate and an ETA in the box, which is the best thing on
            # the screen during the one phase with nothing else in it. -f and -L are unchanged
            # and are the two that are load-bearing; -S only ever qualified the -s.
            if ! setup_run setup_drain curl -fL --retry 5 -o "$pkg" "$url"; then
                setup_meter_stop bad
                # REMOVED HERE TOO (#283). curl truncates its -o target before it knows the
                # transfer will fail, so this arm was leaving a partial .pkg in TMPDIR under a
                # name nothing would ever look at again. The digest refusal below removes its
                # file for a stronger reason; this one is just tidiness, and the two arms
                # leaving different messes behind was the thing worth not keeping.
                rm -f "$pkg"
                die "$(msg err.podman-download "OUT=$(setup_tail)" "LOG=$SETUP_LOG")"
            fi
            # ─── THE BYTES, BEFORE ROOT IS HANDED THEM  (#283) ───────────────────────────
            # ABOVE setup_phase 2, so the caption over the STOP box still reads "Downloading
            # podman..." -- which is what went wrong -- rather than "Installing podman...",
            # which never started. meter_stop keeps that row on the failure path for exactly
            # this reason. It also makes "before the sudo" structural rather than a
            # line-ordering accident that a later edit could undo quietly.
            #
            # AND NO PHASE OF ITS OWN, measured rather than assumed: on the 71 MB .pkg this is
            # 0.07s with sha256sum, 0.27s with shasum and 0.07s with openssl. The animator draws
            # at 10 Hz, so a phase here would live for one or two frames -- the flicker
            # setup_phase's forward-only guard exists to prevent -- and going from two phases to
            # three would hand a third of the bar to a tenth of a second of work, which makes
            # the one bar that exists to make this download legible less honest, not more.
            #
            # THE METER IS TORN DOWN BEFORE THE DIGESTS ARE WRITTEN. The animator tails
            # $SETUP_LOG into the block's output box and setup_meter_stop draws that box on the
            # failure path too, so appending first would put 128 hex characters on the screen in
            # the frame before the refusal.
            #
            # THE DIGESTS GO TO THE LOG AND THE BOX POINTS AT IT, the way its two neighbours do.
            # BOX_W is 71, so one digest is most of a row and two of them are the whole refusal
            # -- box() wraps rather than cuts, so they would arrive split mid-hex. The log
            # answers the other half of the question for free: curl's progress meter is teed
            # into it, so the byte total already there is what separates a 4 KB login page from
            # 71 MB of something else.
            got="$(pkg_sha256 "$pkg")"
            # AN EMPTY `got` NEVER MATCHES, whatever `want` is. Checked here rather than trusted to
            # the pin: an empty pin and a Mac with no hasher would otherwise compare equal and hand
            # root a package nobody checked.
            if [ -z "$got" ] || [ "$got" != "$want" ]; then
                setup_meter_stop bad
                # REMOVED, WHERE THE OTHER TWO REFUSALS LEAVE IT. They leave behind a file
                # nothing has been said against -- a cut-off download, or a good package whose
                # install failed. This leaves behind 71 MB specifically concluded not to be what
                # it claims, under an mktemp name no student can guess, and the evidence worth
                # keeping is the digest in the log rather than the file.
                rm -f "$pkg"
                # EMPTY MEANS NOTHING COULD HASH IT, which is a different refusal because it is
                # a different instruction. Telling a student their download is corrupt when the
                # truth is that this script could not look sends them round a re-download loop
                # that can never succeed. Two refusals, one comparison.
                if [ -z "$got" ]; then
                    die "$(msg err.podman-no-sha)"
                fi
                msg detail.pkg-digests "GOT=$got" "WANT=$want" >> "$SETUP_LOG"
                die "$(msg err.podman-pkg-digest "LOG=$SETUP_LOG")"
            fi
            setup_phase 2 "$(msg meter.pkg-installing)"
            # note.password WAS HERE, saying "macOS will now ask for your password" (#226).
            # It will not: ask_password primed sudo before this step ran, so this line is
            # inside the timestamp and prompts for nothing. A heads-up about a prompt that
            # does not arrive is worse than none.
            if ! setup_run setup_drain sudo installer -pkg "$pkg" -target /; then
                setup_meter_stop bad
                die "$(msg err.podman-installer "OUT=$(setup_tail)" "LOG=$SETUP_LOG")"
            fi
            setup_meter_stop ok
            rm -f "$pkg"
            # NOT `export PATH="/opt/podman/bin:/usr/local/bin:$PATH"`. Where the .pkg puts
            # things is now asked of the receipt it just wrote rather than assumed here, so this
            # script and the launcher cannot disagree about it -- which was #121's mechanism.
            #
            # THE ONE ORDERING ASSUMPTION IN THE CHANGE: `installer -pkg` must have registered
            # its receipt by the time it returns. It has on every Mac this was tried on, and it
            # is what pkgutil reads. No fixture can stand in for it, so it is a by-hand check in
            # tests/MANUAL.md rather than an assertion here.
            ensure_podman_path
            ;;
    esac
    # NOT "try opening a new terminal window" any more, which is what the other three below
    # still say. For podman on a Mac that advice is now known-insufficient: a non-login shell
    # never runs /etc/zprofile, so it never reads /etc/paths.d, so a new window fixes this for
    # some students and not others (issue #121). Reaching here means the receipt did not answer
    # either, which is a changed .pkg rather than anything the student can do.
    command -v podman >/dev/null 2>&1 || die "$(msg err.podman-unrunnable)"
    ok "$(msg ok.podman-version "V=$(podman --version | awk '{print $NF}')")"
    if [ "$DO_SSH_INSTALL" = yes ]; then
        command -v ssh >/dev/null 2>&1 || die "$(msg err.ssh-not-on-path)"
        ok "$(msg ok.ssh-installed)"
    fi
    # ASKED FOR AGAIN AFTER INSTALLING, per prerequisite, for the reason the podman check above
    # gives: apt can exit 0 having put something somewhere this shell's PATH does not look, and
    # the next step to notice would be a download that fails like a network problem.
    if [ "$DO_CURL_INSTALL" = yes ]; then
        command -v curl >/dev/null 2>&1 || die "$(msg err.curl-not-on-path)"
        ok "$(msg ok.curl-installed)"
    fi
    if [ "$DO_UIDMAP_INSTALL" = yes ]; then
        command -v newuidmap >/dev/null 2>&1 || die "$(msg err.uidmap-not-on-path)"
        ok "$(msg ok.uidmap-installed)"
    fi
}

setup_wslconf() {
    [ "$DO_WSLCONF" = yes ] || return 0
    step "$(msg step.wslconf)"
    root_step_wslconf
    ok "$(msg ok.wslconf)"
    msg note.wslconf-restart "DISTRO=$WSL_DISTRO" | notes
}

setup_subuid() {
    [ "$DO_SUBUID" = yes ] || return 0
    step "$(msg step.subuid)"
    TARGET_USER="$(id -un)"
    root_step_subuid
    ok "$(msg ok.subuid "USER=$TARGET_USER")"
}

# `podman machine init` fetches an image of a few hundred MB and then does local work on it,
# which is the split the first two captions name. The third, the start, is setup_machine's own:
# the init no longer starts the VM (#543), so nothing in the init's output marks it.
#
# TWO ANCHORS FOR THE SECOND PHASE, neither load-bearing alone: `Extracting compressed file` is
# where the download ends, and `Machine init complete` still fires if podman ever rewords the
# extraction line. Forward-only, so whichever arrives first wins and the other is a no-op.
machine_phases() {
    local line l_initializing
    l_initializing="$(msg meter.vm-initializing)"
    while IFS= read -r line; do
        case "$line" in
            Extracting\ compressed\ file*) setup_phase 2 "$l_initializing" ;;
            Machine\ init\ complete*)      setup_phase 2 "$l_initializing" ;;
        esac
    done
}

setup_machine() {
    [ "$PLAT" = macos ] || return 0
    local want; want="$(mac_vm_target_mb)"
    if [ "$DO_MACHINE_INIT" = yes ]; then
        step "$(msg step.machine-create "WANT=$want" "DISK=$MAC_VM_DISK_GB")"
        # THE INIT ARM ONLY, and the resize arm below deliberately keeps its raw output: it
        # interleaves a notes() block from grow_machine_disk, and the animator would overdraw it.
        setup_meter_start 3 "$(msg meter.vm-downloading)"
        if ! setup_run machine_phases podman machine init --memory "$want" \
                                             --disk-size "$MAC_VM_DISK_GB"; then
            setup_meter_stop bad
            die "$(msg err.machine-create "OUT=$(setup_tail)" "LOG=$SETUP_LOG")"
        fi
        # NOT `init --now`, AND NOT THROUGH setup_run (#543). `--now` starts the VM inside the
        # init, and podman puts krunkit and gvproxy in whatever process group ran it -- this
        # one, which holds the terminal through the first --rebuild, so a Ctrl-C or a closed
        # window there used to power-cut the VM it had just made. machine_start_detached gives
        # the start a group of its own (cs193v-ui.sh). It is handed the LOG FILE rather than
        # setup_run's pipe, as run_timeout hands it a file: that is the helper's contract, and a
        # file is the one stdout nothing left running afterwards can hold a reader hostage on. The
        # box tails the same file, so podman still shows there. Under CS193V_SETUP_RAW_LOG the
        # start's lines go to the log only.
        #
        # THE PHASE COUNTER IS THIS SHELL'S, and still reads 1: machine_phases moved it inside
        # setup_run's pipeline, in a subshell, which is why setup_phase can only move forward.
        setup_phase 3 "$(msg meter.vm-starting)"
        if ! machine_start_detached >>"$SETUP_LOG" 2>&1; then
            setup_meter_stop bad
            die "$(msg err.machine-start "OUT=$(setup_tail)" "LOG=$SETUP_LOG")"
        fi
        setup_meter_stop ok
        ok "$(msg ok.machine-created)"
    elif [ "$DO_MACHINE_RESIZE" = yes ]; then
        step "$(msg step.machine-resize "WANT=$want")"
        podman machine stop >/dev/null 2>&1
        podman machine set --memory "$want" || die "$(msg err.machine-resize)"
        grow_machine_disk
        # Detached for the init arm's reason, and into the log for the same reason too -- which
        # also keeps podman's start chatter off the screen, its `--rootful` advice included. The
        # log starts empty, as every block's does, so the tail a failure quotes is this start's.
        : > "$SETUP_LOG"
        machine_start_detached >>"$SETUP_LOG" 2>&1 \
            || die "$(msg err.machine-restart "OUT=$(setup_tail)" "LOG=$SETUP_LOG")"
        ok "$(msg ok.machine-resized)"
    else
        machine_start_detached >/dev/null 2>&1 || true
        skip "$(msg skip.machine)"
        grow_machine_disk_when_stopped
    fi
}

# A machine that predates this script — or one created before the container was something
# students build rather than download — can have a disk too small to build in. Growing it
# is safe and reversible in the only direction that matters: podman refuses to SHRINK a
# machine disk, so this only ever asks when the current size is smaller, and treats a
# refusal as non-fatal because a too-small disk fails later with a message that names it.
#
# `.Resources.DiskSize` is in GB while `.Resources.Memory` two functions up is in MB — an
# inconsistency in podman's own output, not a typo here. If that ever changed to bytes the
# comparison would simply always be satisfied and this would quietly stop growing anything,
# which is the harmless direction for it to fail in.
grow_machine_disk() {
    local have
    have="$(podman machine inspect --format '{{.Resources.DiskSize}}' 2>/dev/null | head -1)"
    case "$have" in ''|*[!0-9]*) return 0 ;; esac
    [ "$have" -ge "$MAC_VM_DISK_GB" ] && return 0
    msg note.growing-disk "HAVE=$have" "WANT=$MAC_VM_DISK_GB" | notes
    podman machine set --disk-size "$MAC_VM_DISK_GB" \
        || note "$(msg note.grow-failed)"
}

# The same, for the path where nothing else needed the machine stopped. `podman machine
# set` requires a stopped machine, so this stops it only if there is actually work to do.
grow_machine_disk_when_stopped() {
    local have
    have="$(podman machine inspect --format '{{.Resources.DiskSize}}' 2>/dev/null | head -1)"
    case "$have" in ''|*[!0-9]*) return 0 ;; esac
    [ "$have" -ge "$MAC_VM_DISK_GB" ] && return 0
    podman machine stop >/dev/null 2>&1
    grow_machine_disk
    machine_start_detached >/dev/null 2>&1 || true
}

# The course files are already downloaded -- the bootstrap fetched them before this script
# existed. What is left is putting them where the student asked for them, which is why this is
# `install_files` and not `fetch_files` any more (#221).
#
# tar AGAIN RATHER THAN A COPY, and the reason is the semantics rather than the cost: extracting
# over the top overwrites the course files and leaves projects/ alone, so this is also how
# updates arrive. A `mv` would refuse an existing $DIR and would take projects/ with it.
#
# STILL AFTER THE MACHINE WORK, deliberately. The student's tree is created only once podman is
# installed and working, so a run that fails earlier leaves no half-installed course directory
# -- which is what sb-fed:no-course-tree and sb-arch:no-course-tree assert.
#
# THE SENTINEL CHECK STAYS, and it is not redundant with the bootstrap's. That one proved the
# ARCHIVE arrived whole; this one proves the extraction landed, which is a different failure:
# tar can exit 0 having written only some entries, and $DIR can be out of space or unwritable.
# chmod below catches only the launcher.
install_files() {
    step "$(msg step.fetch)"
    mkdir -p "$DIR" || die "$(msg err.mkdir-failed "DIR=$DIR")"
    tar xzf "$BOOT_TARBALL" --strip-components=1 -C "$DIR" \
        || die "$(msg err.unpack-failed "DIR=$DIR")"
    for f in cs193v .config/container.args .private/messages.txt .private/Containerfile; do
        [ -s "$DIR/$f" ] || die "$(msg err.unpack-incomplete "FILE=$f")"
    done
    chmod +x "$DIR/cs193v" || die "$(msg err.chmod-failed "DIR=$DIR")"
    mkdir -p "$DIR/projects" "$DIR/.config"
    ok "$DIR"
}

# ─── the one-click way in on macOS  (#134) ─────────────────────────────────────
# WHY THIS EXISTS. A student who has not used a terminal has to open one, find the course folder
# and type ./cs193v before anything happens. An app in ~/Applications is reached by Finder, by
# Spotlight and by the Apps view that replaced Launchpad in Tahoe -- so the instruction becomes
# "open CS193V Development Environment", which is a thing a student can be checked on.
#
# THE APP IS NOT BUILT HERE. It is a prebuilt, ad-hoc signed AppleScript applet, committed under
# .private/macapp/ and built on a staff Mac by macapp/make-macapp.sh. Two measured reasons:
#
#   * A BUNDLE WHOSE EXECUTABLE IS A SHELL SCRIPT IS BROKEN IN TWO WAYS. Launch Services reads a
#     bundle's architecture from a Mach-O header, and a script has none, so Apple Silicon offers
#     to install Rosetta -- seen verbatim on a real Mac. And TCC attributes the Automation grant
#     to the INTERPRETER: after a real double-click, Privacy & Security -> Automation listed
#     `sh` and nothing for CS193V, which means every shell script the student ever runs gains
#     permission to control Terminal, and the usage string is never shown.
#   * A STUDENT'S MAC CANNOT BUILD ONE. `codesign` shells out to /usr/bin/codesign_allocate,
#     which is a Command Line Tools shim -- byte-identical to the /usr/bin/git stub -- so without
#     the CLT it can verify but not sign. A bundle compiled here could not be re-sealed after
#     its Info.plist was written, and a bundle that fails `codesign -v` has a damaged identity,
#     which is the one thing the applet exists to have.
#
# SO THIS FUNCTION COPIES, AND WRITES ONE FILE. Both portable, which is what keeps 25-installer.sh
# able to check it on Linux.
MAC_APP_LABEL="CS193V Development Environment"

# WHERE THE COURSE DIRECTORY IS RECORDED, and it is OUTSIDE the bundle on purpose. Writing
# anything inside would invalidate the ad-hoc seal. The applet reads this at launch, and says so
# when it is missing -- which is also the "student deleted the course folder" case.
MAC_APP_RECORD="Library/Application Support/CS193V/course-dir"

# AND THE FLAG say_done READS, INITIALISED HERE RATHER THAN ONLY IN THE STEP THAT SETS IT. This
# script runs under `set -u`, so a flag assigned only inside install_mac_app is UNBOUND on every
# platform where that function returns early -- and say_done is the LAST thing a good install
# does, so the crash landed after smoke_test had already told the student it works. Measured
# exactly that way in a WSL student pass; 25-installer.sh's sign-off arm now models it.
MAC_APP_READY=""

# ADVISORY, NOT FATAL. Everything above this point is a working install whatever happens here,
# and ~/Applications is somewhere an MDM profile or a full disk can genuinely refuse -- so a
# failure warns, repeats the commands that do still work, and carries on. check_disk makes the
# same call for the same reason.
install_mac_app() {
    [ "$PLAT" = macos ] || return 0
    step "$(msg step.mac-app)"

    local app src record
    src="$DIR/.private/macapp/CS193V.app"
    app="$HOME/Applications/$MAC_APP_LABEL.app"
    record="$HOME/$MAC_APP_RECORD"

    # THE ONLY `rm -rf` IN THIS SCRIPT, so it is guarded on the shape of its own argument rather
    # than trusted. $HOME is the developer's own on a test run, and MAC_APP_LABEL is the one part
    # of this path a future edit could empty -- which would make the target ~/Applications/.app,
    # or with a stray expansion ~/Applications itself.
    case "$app" in
        "$HOME/Applications/"?*.app) : ;;
        *) msg warn.mac-app-failed "DIR=$DIR" | notes; return 0 ;;
    esac

    # REPLACED RATHER THAN MERGED. A rerun is the normal case -- it is what a student is told to
    # do when something went wrong -- and copying over the top leaves any file an older layout
    # put inside the bundle still sitting there, where it would also break the seal.
    rm -rf "$app"
    if ! (
        set -e
        mkdir -p "$HOME/Applications" "$HOME/$(dirname "$MAC_APP_RECORD")"
        cp -R "$src" "$app"
        printf '%s\n' "$DIR" > "$record"
    ); then
        rm -rf "$app"
        msg warn.mac-app-failed "DIR=$DIR" | notes
        return 0
    fi

    MAC_APP_READY=yes
    ok "$(msg ok.mac-app "APP=$app")"
}

# ─── the one-click way in on Windows  (#134) ───────────────────────────────────
# TWO FIXED PATHS, AND THAT IS THE WHOLE INTERFACE. install-cs193v-windows.cmd creates the Start
# Menu entry, because authoring a .lnk needs a Windows process; this script writes what the entry
# points at, because $DIR is known here and nowhere else (win_projects_path, above, records the
# same split for {{UNC}} and why #218 needed it). So the .cmd hardcodes these two names and
# nothing student-specific has to cross the boundary.
#
# WHICH ALSO MEANS NONE OF THIS NEEDS WSL INTEROP. Calling powershell.exe from in here was the
# obvious alternative and it rests on three things that are not guaranteed: root_step_wslconf
# turns on `[boot] systemd=true`, and systemd-binfmt has a history of wiping the WSLInterop
# binfmt_misc registration (systemd#28126, ubuntu/WSL#334, fixed by a generator in WSL 2.5.7);
# WSL_INTEROP does not survive sudo (microsoft/WSL#4465); and the student pass arrives through
# `wsl -e`, which provision_linger already documents as a session with less in it than a login.
# A fixed path costs none of that. 25-installer.sh reads both names back out of these two lines.
WIN_SHIM_NAME=".cs193v-enter"
WIN_ICON_NAME=".cs193v-icon.ico"

# Initialised for the same reason MAC_APP_READY is, and it is the same bug one platform over:
# install_win_shim is advisory too, so a Windows run where it warned would reach say_done with
# this unbound.
WIN_SHIM_READY=""

# THE SHIM IS A JOB, NOT A SESSION LEADER, which is the same argument install_mac_app's header
# makes for `do script`. The .lnk runs `bash -ic <shim>`: bash is the session leader, job control
# is on, and the shim runs as a foreground job in its own process group with the launcher as its
# child -- so a window close signals the group the launcher is in, and nothing here is the
# session leader. `exec ./cs193v` would also be safe on that count and is still not used, because
# the shim has something to say first: see the cd refusal below.
#
# #170 IS NOT RELIED ON. It is being fixed in parallel and this branch does not merge until it
# is, but no shape here was chosen on the grounds that it will have been.
install_win_shim() {
    [ -n "${CS193V_WINDOWS:-}" ] || return 0
    step "$(msg step.win-shim)"

    local shim icon dir_esc
    shim="$HOME/$WIN_SHIM_NAME"
    icon="$HOME/$WIN_ICON_NAME"

    # Single-quote escaped for the `cd` below, the same job install_mac_app does for its own
    # generated script and for the same reason: choose_dir hands us student text.
    dir_esc="$(printf '%s' "$DIR" | sed "s/'/'\\\\''/g")"

    if ! (
        set -e
        cp "$DIR/.private/icons/cs193v.ico" "$icon"

        # `if !` RATHER THAN `|| { ... }`, AND NOT AS A STYLE CHOICE. carve_func, which is how
        # 25-installer.sh tests this function, is `sed -n '/^name()/,/^}$/p'` -- it ends the
        # carving at the first line that is exactly `}`. A brace group closing at column 0
        # anywhere in this body, including inside the heredoc below, truncates the carving
        # mid-function and every assertion downstream fails with a syntax error instead of a
        # verdict. Measured. An `if` has no such line.
        #
        # THE INNER HEREDOC IS QUOTED AND ITS DELIMITER IS UNINDENTED, both load-bearing. The
        # outer one expands, which is how $(msg ...) becomes prose here; the inner one must not,
        # or a reworded message containing a $ or a backtick would be evaluated on the student's
        # machine at click time. An indented delimiter would not terminate it at all.
        cat > "$shim" <<SHIM
#!/bin/sh
# Written by the CS193V installer. See install_win_shim in .private/course-install.sh.
#
# The Start Menu entry runs this through \`bash -ic\`, which makes it a foreground job and the
# launcher its child. Do not add an exec: the refusal below is the only thing a student sees if
# the course folder has moved, and exec would replace this script before it could print it.
if ! cd '$dir_esc'; then
cat >&2 <<'CS193V_MOVED'

$(msg win-shim.moved "DIR=$DIR")
CS193V_MOVED
    exit 1
fi
./cs193v
SHIM
        chmod +x "$shim"
    ); then
        rm -f "$shim" "$icon"
        msg warn.win-shim-failed "DIR=$DIR" "DISTRO=$WSL_DISTRO" | notes
        return 0
    fi
    WIN_SHIM_READY=yes
    ok "$(msg ok.win-shim "SHIM=$shim")"
}

# INSTALLED IS NOT THE SAME AS WORKING, and the difference is worth a step of its own.
# `podman --version` never touches the runtime, so it answers happily from a podman that
# cannot create a user namespace: a missing uidmap, a restrictive AppArmor profile, a nosuid
# mount, or a Mac whose virtual machine is not running. `podman info` is the cheapest question
# that needs the runtime, so all of those surface here, with a message that names the fix.
#
# BEFORE build_image, so the diagnosis arrives ahead of the long step rather than out of the
# launcher part-way through a build a student has already waited on.
#
# `{{.Host.Arch}}` rather than a field podman grew recently: a Go template naming a missing
# STRUCT field fails the whole call, so a field that has always existed keeps this a test of
# the runtime rather than of the podman version.
check_podman() {
    step "$(msg step.check-podman)"
    if ! podman info --format '{{.Host.Arch}}' >/dev/null 2>&1; then
        die "$(msg err.podman-mute)"
    fi
    ok "$(msg ok.podman-working)"
}

# Build the course container, rather than download one.
#
# There is no registry and no published image: the Containerfile that arrived with the
# course files IS the distribution, and every student assembles it here. Delegated to the
# launcher rather than calling `podman build` directly, so the command a student runs on
# day one is the same code path staff exercise daily -- including its retry, its
# out-of-disk message and the recipe label the launcher later checks for staleness.
#
# The launcher prints its own progress and draws its own STOP box on failure, so this
# adds neither.
build_image() {
    step "$(msg step.build)"
    # --rebuild, which reads oddly for a first install and is right anyway: it is the launcher's
    # only container-creating verb, and with no image on the machine yet its first act is to
    # build one. There is deliberately no separate --build to call -- one verb means the path a
    # student takes on day one cannot drift from the one staff run every day.
    #
    # Nothing here needs a terminal: --rebuild prompts for nothing, which is what lets this run
    # under the test suite and under a double-click alike. It used to say `curl | bash` here;
    # since #297 that path has a terminal like any other, so it is no longer the example of a
    # run with nothing to ask with.
    "$DIR/cs193v" --rebuild || exit 1
    ok "$(msg ok.built)"
}

# Enough room to BUILD, which is a different question from enough room to run, and the
# threshold is measured rather than guessed. Going from nothing to a running container on a
# clean machine: 224 s, 4.1 GB of transient peak, and 4.3 GB still gone at the end — for an
# image whose reported size is 2.2 GB.
#
# THOSE FIGURES PREDATE CODEX, which took the image to 2.48 GB (2,477,510,743 bytes, from
# 2,165,835,982) and a cold build to 242 s, both measured on the development machine. The peak and
# retained numbers are deliberately NOT adjusted: they were measured from nothing on a CLEAN graph
# root, a rebuild in place does not reproduce that, and scaling them by the image delta would be
# arithmetic dressed as measurement. The 8 GB floor below was chosen with roughly 3.7 GB of
# headroom over the 4.3 GB it cites, so ~312 MB more image does not exhaust it — but a genuine
# re-measurement needs a clean machine and is worth doing before the quarter.
#
# CODEX 0.163 ADDED MORE, in two places, measured on arm64. The image: 2,664,077,394 bytes with
# Claude Code 2.1.225, 114 MB over the same recipe at codex 0.148 on the same machine
# (2,550,167,091); 2,655,019,657 with Claude Code 2.1.303 (#569). And, once a student runs
# codex, its background server's copy of itself in the cs193v-codex volume: 368 MB at first, plus
# about as much again for every release it updates itself to, never pruned (757 MB after one).
# That second figure is not a build cost and does not move this floor, but it is disk the VM has
# to hold all quarter; the staff README's "Codex's background server" has it.
#
# cf ADDED 233 MB (#609): 2,888,443,278 bytes at cf 1.4.0, on the machine that measured the last of
# those. The floor has not been re-measured since any of them.
#
# TWO costs, and the second is the one that surprises. The build peaks above its own result
# because at each step's commit the same bytes exist in the layers already written, in the
# working container, and in the new layer being computed from it; the in-step cleanups that
# keep the final image small (`rm -rf /var/lib/apt/lists/*`, `npm cache clean --force`) add
# to the peak precisely because those bytes are fetched, unpacked and discarded without ever
# reaching a layer. Then CREATING the container costs roughly the image's size AGAIN:
# --userns=keep-id makes podman write an ID-mapped copy of every layer (ERRORS.md D-series).
# That second cost lands after the build, which is why retained (4.3 GB) exceeds peak (4.1).
#
# 8 GB rather than the 4.3 GB actually consumed, because a later REBUILD transiently holds
# the old image and its ID-mapped copy alongside the new ones — measured to fail with
# "no space left on device" at container-create time with 7.8 GB free.
#
# Do NOT size this from `podman system df` or from an image's reported size. Both are
# logical figures: they said 2.2 GB where the store on disk held 6.7 GB. Checked before the
# long step rather than after it, because the alternative is telling a student they are out
# of disk part-way through a build they have already waited out.
#
# Advisory: it warns and continues rather than refusing. podman's figures are for the
# graph root's own filesystem -- inside the virtual machine on macOS and WSL -- and a
# wrong guess must not block an install that would have worked.
check_disk() {
    local out alloc used free_gb
    out="$(podman info --format '{{.Store.GraphRootAllocated}} {{.Store.GraphRootUsed}}' 2>/dev/null)" || return 0
    alloc="${out%% *}"; used="${out##* }"
    case "$alloc" in ''|*[!0-9]*) return 0 ;; esac
    case "$used"  in ''|*[!0-9]*) return 0 ;; esac
    [ "$alloc" -gt 0 ] || return 0
    free_gb=$(( (alloc - used) / 1073741824 ))
    if [ "$free_gb" -lt 8 ]; then
        msg note.low-disk "FREE=$free_gb" | notes
    else
        ok "$(msg ok.disk-free "FREE=$free_gb")"
    fi
}

smoke_test() {
    step "$(msg step.smoke)"
    "$DIR/cs193v" --dev-print-command >/dev/null || die "$(msg err.launcher-config "DIR=$DIR")"
    ok "$(msg ok.launcher-config)"
    # That the IMAGE EXISTS, which nothing else here checks. Without this the script can
    # print "Setup finished" over an installation with no runnable container in it --
    # the same shape of failure as ERRORS.md A6, where a truncated download passed.
    #
    # THE LAUNCHER IS ASKED WHICH IMAGE, and the history of this line is the argument for that
    # (#312). It was once read out of container.args, because a pin there could name a registry
    # image; the pin went, and it became the literal `localhost/cs193v:local` with a comment
    # reasoning that CS193V_INSTANCE is a staff switch the installer never runs under. That
    # reasoning was falsified the first time anyone tested the installer under one: on a clean
    # Ubuntu VM the install succeeded end to end, built localhost/cs193v:local-tryout, and was
    # then refused HERE -- by a check naming a tag nothing had created, in the words "the course
    # container was not built", which was false. `doctor` run without the variable agreed with
    # it, so the transcript and the diagnosis pointed the same wrong way.
    #
    # The name is the launcher's to compute -- it is where the suffix is applied -- so it is the
    # launcher that is asked. There is no second copy left to drift, which is what
    # smoke:the-installer-does-not-spell-the-image-out holds.
    local img
    img="$("$DIR/cs193v" --dev-print-image)" || die "$(msg err.launcher-config "DIR=$DIR")"
    if ! podman image exists "$img"; then
        die "$(msg err.image-missing-after-build "DIR=$DIR" "IMAGE=$img")"
    fi
    ok "$(msg ok.container-present)"
    if "$DIR/cs193v" doctor >/dev/null 2>&1; then ok "$(msg ok.doctor-runs)"
    else note "$(msg note.doctor-problems "DIR=$DIR")"; fi
}

# ═══════════════════════════════════════════════════════════════════════════════
#  THE TEXT STUDENTS SEE
#
#  Every word this script prints, in one place so it can be re-tuned without reading a line of
#  logic. install-cs193v-windows.cmd has had this shape from the start -- its ten refusals are
#  echo-only blocks in one tail section, reached by name -- and issue #116 is this file catching
#  up with it.
#
#  EDIT FREELY. Nothing above depends on the phrasing, only on the keys. 20-messages.sh checks
#  that the keys and the calls still agree, so a renamed key fails and a reworded message does
#  not, which is the distinction worth having.
#
#  Each block starts with [[key]] on its own line and runs to the next [[key]].
#  {{PLACEHOLDER}} is filled in at runtime. A line starting with # at column 0 is a note to
#  staff and is never printed -- indent a line a student has to see.
#
#  THE ORDER IS THE ORDER A STUDENT MEETS THEM, which is how the .cmd's tail is arranged too.
#
#  WIDTHS MATTER IN TWO PLACES, and nowhere else. Anything reaching die() or one of the STOP
#  boxes is wrapped by box() at 67 columns, so hand-chosen line breaks survive as written and
#  an over-long line re-wraps rather than breaching the wall. Every need.*.why is folded to 66
#  columns by ask_consent, so those are written as one long line on purpose. The rest prints
#  exactly as it is written here.
#
#  House style, worth keeping: say what happened, say what to do, and never make a student
#  guess whether something is their mistake or ours.
# ═══════════════════════════════════════════════════════════════════════════════

# ═══════════════════════════════════════════════════════════════════════════════
#  THE HANDOVER FROM THE BOOTSTRAP  (#221)
#
#  install-cs193v.sh is the file a student downloads. It finds a download tool, fetches this
#  tree, checks the pieces arrived, and execs this script. Everything from here on can source
#  what it downloaded, which is why the copies of box(), die(), menu(), version_lt() and
#  ensure_podman_path() that used to live in this file are gone.
# ═══════════════════════════════════════════════════════════════════════════════

BOOT_TMP="${1:-}"
# THE RELEASE THE BOOTSTRAP FETCHED, and the feed that says whether a newer one exists (#282).
# BOTH ARRIVE AS ARGUMENTS because this file does not know where the course files come from --
# see the note at the top about REPO_OWNER and friends living in install-cs193v.sh.
#
# THE TAG, NOT .private/VERSION FROM THE TREE, and the two disagree by construction on a staff
# run: under CS193V_TARBALL the tree carries whatever version the working copy has while the
# bootstrap's constant names a release. The question being asked is "is the release I fetched
# current", so the bootstrap's answer is the right one.
REL_TAG="${2:-}"
TAGS_URL="${3:-}"
# THE TARBALL IS AT A FIXED NAME INSIDE IT, which is what keeps the handover to two arguments.
BOOT_TARBALL="$BOOT_TMP/course.tar.gz"
# AND THE UNPACKED TREE IS IN A SUBDIRECTORY BESIDE IT (#232). The bootstrap extracts into
# $BOOT_TMP/tree rather than over $BOOT_TMP, so that the manifest it hashes cannot include the
# .tar.gz sitting in the same directory -- see its own note. One name here, rather than `/tree`
# spelled into each of the three paths below.
BOOT_TREE="$BOOT_TMP/tree"
# AND THE PROSE, OUT OF THE SAME TREE. Every student-facing string this script prints comes from
# here, read by cs193v-ui.sh's msg() -- the same reader the launcher uses against its own
# catalogue, which is what let this file delete its near-identical copy of it.
#
# SET BEFORE ANYTHING CAN REFUSE. msg() with no readable file prints "(catalogue missing: ...)",
# and that would be what a student saw INSTEAD of every refusal below, including the
# unsupported-OS one -- so this assignment has to be above the resolved-state block rather than
# beside the other paths. 20-messages.sh's die:* cases render a real refusal end to end, which is
# what would catch it being moved back down.
#
# shellcheck disable=SC2034   # read by msg(), which lives in the sourced cs193v-ui.sh
MESSAGES="$BOOT_TREE/.private/course-install-messages.txt"

# TWO ARGUMENTS ARE REQUIRED AND THE THIRD IS NOT, which is deliberate rather than lax. The first
# two are what this script cannot run without; the third only feeds a check that fails open on
# everything anyway, so a missing one skips it silently. That also lets a test hand this script a
# file:// URL and drive both branches, which is the only way the staleness check is reachable
# offline -- and it is why wsl-provision.sh, which wants neither, is unaffected.
#
# THE PROTOCOL FLOOR THAT USED TO BE HERE IS GONE (#232). It compared a number the bootstrap
# passed against one this file wanted, so that a student running last quarter's download got a
# sentence rather than a mystery. Under a pinned tag both halves always ship together and the
# floor could never be exceeded, so it was a check that could not fire; the staleness check below
# answers the question it was really asking, and answers it about the release rather than about an
# argument count.
if [ -z "$BOOT_TMP" ] || [ -z "$REL_TAG" ]; then
    printf '\n  This is not meant to be run directly.\n\n' >&2
    printf '  Run install-cs193v.sh instead -- it fetches the course files that this\n' >&2
    printf '  script needs, then starts it.\n\n' >&2
    exit 1
fi

# ─── the installer's own shared half, and the temp tree it lets this script own ─
# TWO SHARED FILES NOW, AND THIS ONE COMES FIRST FOR A REASON (#217). install-utils.sh holds the
# package table and the three steps that need root -- shared with wsl-provision.sh, which runs
# those same steps as root inside a new CS193V WSL instance so that a student's account can keep
# a locked password. It also holds boot_cleanup, and that is what decides the order here: the
# exit trap cannot be armed until the function it names exists, so this file is read before
# anything else that can refuse.
#
# A MISSING ONE LEAVES THE TREE BEHIND, deliberately rather than by omission. The `rm -rf` that
# would remove it is guarded by boot_tmp_is_ours, because $BOOT_TMP arrives as an ARGUMENT -- and
# the guard is in the file that just turned out to be unreadable. The bootstrap's fixed
# `cs193v-install.` prefix is what lets a later sweep recognise the leftover; lib/assert.sh's
# sweep_stale_tmpdirs records the doctrine. A plain printf rather than a box, for the reason
# cs193v gives where it does the same: a script with no box() cannot draw the box that would
# report the problem.
UTILS="$BOOT_TREE/.private/install-utils.sh"
if [ ! -r "$UTILS" ]; then
    printf 'course-install: cannot read %s\n' "$UTILS" >&2
    printf 'The download is incomplete. Please run install-cs193v.sh again.\n' >&2
    exit 1
fi
# shellcheck source-path=SCRIPTDIR
# shellcheck source=install-utils.sh
. "$UTILS"

# ─── and this script now owns the temp tree ────────────────────────────────────
# THE BOOTSTRAP CANNOT REMOVE IT, and that is not an oversight in either file. It sets
# `trap ... EXIT` over the tree, which covers every way it can fail -- but the hand-over is
# `exec`, and exec REPLACES the process and discards its traps. Measured. So from this line on
# the tree is this script's, and without the trap below every install anyone ever ran would
# leave a full unpacked copy of the course repository in /tmp. That was live for one commit;
# install:the-bootstrap-temp-tree-is-removed and half-tree:leaves-no-temp-tree-behind are what
# keep it from coming back, one per side of the hand-over.
#
# ARMED AS EARLY AS IT CAN BE, which is the line after the guard arrives. Everything that can
# refuse from here down -- the unreadable UI below, every die() in the flow -- is covered by it.
#
# ONE EXIT TRAP, because cs193v-ui.sh forbids setting one and every consumer owns its own. #219
# adds the meter's state file to this same handler rather than a second trap.
trap boot_cleanup EXIT

# ─── the shared presentation layer ─────────────────────────────────────────────
# The same file the launcher sources, out of the tree the bootstrap just unpacked. A missing one
# gets a plain printf rather than a box, for the reason cs193v gives where it does the same: a
# script with no box() cannot draw the box that would report the problem.
UI="$BOOT_TREE/.private/files/cs193v-ui.sh"
if [ ! -r "$UI" ]; then
    printf 'course-install: cannot read %s\n' "$UI" >&2
    printf 'The download is incomplete. Please run install-cs193v.sh again.\n' >&2
    exit 1
fi
# shellcheck source-path=SCRIPTDIR
# shellcheck source=files/cs193v-ui.sh
. "$UI"

# ─── and the four knobs that make it draw the way this script draws ────────────
# Everything here prints inside an indented step list, so notes, menus and STOP boxes sit two
# columns deeper than the launcher's, and a refusal signs off by naming staff. Those were the
# three reasons this file used to carry its own note(), die() and menu().
NOTE_INDENT='    '
MENU_INDENT='    '
MENU_HINT="$(msg menu.hint)"
DIE_INDENT='  '
DIE_TRAILER="$(msg die.trailer)"

# platform() comes from the shared file and prints `other` for an OS it does not know, because
# the launcher wants to report one rather than refuse it. This script refuses, and the refusal
# has to happen where the words are.
#
# THE `|| exit 1` BELOW IS STILL LOAD-BEARING for the same reason it always was: the die() in
# here runs inside a command substitution, which is a subshell, so its exit ends the subshell
# and nothing else.
platform_or_die() {
    local p; p="$(platform)"
    [ "$p" = other ] && die "$(msg err.unsupported-os "OS=$(uname -s)")"
    printf '%s' "$p"
}

# ─── the state the whole flow reads, resolved once ─────────────────────────────
# BELOW THE HAND-OVER BLOCK, and the constraint is now harder than the one it replaces. It used
# to be "below the catalogue", because the catalogue was a function in this file and platform()'s
# refusal could not be worded before text_catalogue() was defined. Moving the prose into
# course-install-messages.txt dissolves that and puts something stricter in its place: MESSAGES
# must already POINT AT the catalogue when the line below runs, or msg() has no file to read and
# every refusal in this script -- the unsupported-OS one included -- degrades to
# "(catalogue missing: ...)". The hand-over block sets it, which is why that block is above this
# one and not merely earlier for tidiness.
#
# These lines run where the interpreter meets them; everything else in this script is a function
# definition, so this block is the only thing the ordering constrains.
#
# `|| exit 1`, and it is load-bearing. platform() ends in a die() for an OS this script does
# not support, and die() exits -- but a command substitution is a SUBSHELL, so that exit
# ended the subshell and nothing else: the STOP box was printed, PLAT was set to the empty
# string, and the script carried on to install as though this were Linux, having just told
# the student "Nothing further has been changed". Exit status propagates out of an
# assignment, so this is the whole fix.
PLAT="$(platform_or_die)" || exit 1
# RESOLVED HERE, not at the top, because it depends on PLAT -- and PLAT cannot be known until
# platform() has run and had its chance to refuse an unsupported OS. Everything downstream reads
# MIN_PODMAN and does not care which floor it came from.
if [ "$PLAT" = macos ]; then
    MIN_PODMAN="$MIN_PODMAN_MACOS"
    # AND THE ARCHITECTURE (#350), for the same reason: survey reports it and gates an Intel Mac's
    # macOS on it, and install_podman picks its pin by it. On a Mac it is the hardware's, from
    # mac_cpu, so a Rosetta shell is still Apple Silicon; elsewhere it is simply `uname -m`.
    HOST_ARCH="$(mac_cpu)"
else
    HOST_ARCH="$(uname -m)"
    MIN_PODMAN="$MIN_PODMAN_LINUX"
    # THE SAME SEAM, for the same reason: this depends on PLAT, and macOS has no /etc/os-release to
    # read. survey() is what refuses an unsupported family -- see say_unsupported_distro.
    DISTRO="$(distro_family)"
    distro_packages "$DISTRO"
fi
DIR=""
DO_PODMAN_INSTALL=no
DO_SSH_INSTALL=no
DO_CURL_INSTALL=no
DO_UIDMAP_INSTALL=no
DO_MACHINE_INIT=no
DO_MACHINE_RESIZE=no
DO_WSLCONF=no
DO_SUBUID=no

# ─── main ──────────────────────────────────────────────────────────────────────
say_welcome
survey
check_release
choose_dir
ask_consent
ask_password
install_podman
setup_subuid
setup_wslconf
setup_machine
install_files
check_podman
check_disk
build_image
smoke_test
# THE TWO ONE-CLICK ENTRY POINTS GO LAST, AFTER smoke_test HAS PASSED (#134). Anywhere earlier --
# next to install_files, where the icons they read have just been unpacked -- and a run whose
# build fails leaves a bundle in ~/Applications and an entry in the Start Menu pointing at an
# install that cannot start. #134 asks for a way in that also makes sure a student really is
# INSIDE the environment, so the gesture should not exist until there is something behind it.
#
# WHICH IS ALSO WHY say_done CAN TRUST THEIR FLAGS. MAC_APP_READY and WIN_SHIM_READY are set on
# the success path of steps that now run after everything that can still refuse, so the arm the
# sign-off picks is the arm that is true.
install_mac_app
install_win_shim
say_done

