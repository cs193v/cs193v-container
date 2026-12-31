# CS193V container — staff README

Scaffolding for the CS193V course container. Students never read this file;
`CONTAINER-DESIGN.md` is the student-facing one.

This repo **is** the `~/cs193v` layout — students unpack it there, so the launcher and
its `projects/` directory are siblings.

A student's course directory shows them **two things**, and everything else is hidden. That
is deliberate (issue #16): a first-year student opening `~/cs193v` should see the command they
run and the folder their work goes in, not the machinery.

```
cs193v                         the launcher (bash 3.2 compatible, one script, all platforms)
projects/                      the student's work; the only directory shared with the container

.config/                       flag files the launcher reads
  container.args               every podman flag, heavily commented

.private/                      everything needed to BUILD or MAINTAIN the image
  Containerfile                the image
  files/                       everything the image installs
    entrypoint.sh              PID 1 — keep-alive + reaps orphans
    cs193v-shell               THE LANDING POINT — picks a tmux session and attaches
    cs193v-welcome             the entry banner, tab one only — the launcher says the
                               farewell now, from messages.txt (issue #220)
    cs193v-ui.sh               THE SHARED PRESENTATION LAYER — sourced by the launcher AND,
                               as /etc/cs193v/ui.sh, by everything in the image that draws
    setup-git                  guides a student through git and GitHub (issue #49). Every URL it
                               shows carries a line saying how to reach it on the student's own
                               terminal, from cs193v-platform-messages (#321)
    setup-git-messages.txt     all of setup-git's prose, messages.txt's format,
                               hard-wrapped at 76 columns (issue #58 — see below)
    tmux/tmux.conf             the beginner-locked tmux configuration
    tmux/tabname.bash          tab labels for wrapper commands ("sudo apt", "claude")
    open-url                   the $BROWSER stub
    xdg-open                   links to open-url; refuses files, saying where they are
    shortlink                  a local redirect server, so a URL a student must click
                               fits on one line (issue #67). python3, not shell: it has
                               to LISTEN, and /dev/tcp cannot
    rewrite-window-title.py    points the terminal's title at the course
    profile.d/                 stty -ixon
    cs193v-platform-messages   EVERY STRING THAT DEPENDS ON THE STUDENT'S OWN MACHINE rather
                               than on the container: --copy/--link/--correct are the per-terminal
                               gestures (issues #122, #123, #133), --hostpath is where their copy
                               of ~/projects is and how they reach it (#257). Fed CS193V_TERM_CLASS
                               and CS193V_HOST_OS by the launcher, because nothing in here can
                               work either out. Read by cs193v-shell, cs193v-linkbox, setup-git
                               (#321) and the course notes
    agent-notes.md             THE COURSE NOTES BOTH AGENTS READ — installed once as
                               /etc/cs193v/agent-notes.md; /etc/claude-code/CLAUDE.md is a
                               symlink to it and the entrypoint links ~/.codex/AGENTS.md at it
    claude-code/               managed-settings.json (the notes moved out — see above)
  messages.txt                 all student-facing launcher strings (script config, not reading)
  install-cs193v.sh            THE BOOTSTRAP a student downloads: finds curl or wget, fetches
                               the course tree, checks it arrived and execs one of the two below
  course-install.sh            the installer proper — macOS / Ubuntu / WSL (#221)
  course-install-messages.txt  every student-facing string the installer prints
  install-utils.sh             what the two installer scripts share (#217): the package table,
                               the three steps that need root in ONE list, and the progress
                               block that goes round the slow ones (#219)
  wsl-provision.sh             the ROOT pass (#217): prepares a new CS193V WSL instance -- first-
                               run questions off, the student's account created with no password
                               -- so the pass a student watches never needs one
  install-cs193v-windows.cmd   Windows stage one: installs WSL, creates the environment, then
                               DOWNLOADS the bootstrap into it and runs it TWICE (issue #93, #217)
                               from GitHub and runs it (issue #93)
  CONTAINER-DESIGN.md          threat model, ports and the tunnel, rough edges
  VERIFICATION.md              release gates — hand to a Claude Code instance per platform
  ERRORS.md                    what the first verification pass found, and what is still open
  tests/                       the regression suite
    tmux-harness/              the screen-scraping tmux suite, run inside the container
```

There is no `.github/` directory, and that is the design rather than an omission — see
"How the image reaches a student" below.

**Most of the above never reaches a student.** Eight things ship: the launcher,
`.config/container.args`, `.private/messages.txt`, `.private/Containerfile`,
`.private/course-install.sh` and its catalogue, `.private/install-utils.sh`,
`.private/wsl-provision.sh`, everything under `.private/files/`, and `projects/.gitkeep`.
Everything else is `export-ignore`d, so GitHub's branch tarball — which is what the bootstrap
downloads — holds a few dozen files rather than 108 (issue #115): no test suite, no bootstrap and
no Windows batch file (those two are downloaded from the website, not from the archive), and no
documentation except `files/agent-notes.md`, which ships because the image installs it as
`/etc/cs193v/agent-notes.md`.

`.private/tests/11-export.sh` asserts that file set on every run of the suite, and
`00-release-gates.sh` checks it against the real GitHub endpoint. Note the rule for `.private/`
is an **allowlist**: anything added there is excluded by default, so a new file a student *does*
need has to be named in `.gitattributes` to ship at all.

## How the image reaches a student

**It doesn't. They build it.** `.private/Containerfile` is the distribution: the installer
runs `./cs193v --rebuild`, and the image is assembled on the student's own machine. There is
no registry, no published artifact, and no CI.

That is a deliberate reversal of the original plan, and the reasoning is worth keeping,
because "just publish it to ghcr" is the obvious first suggestion anyone will make:

* **The pull path was never exercised and the build path always was.** Building locally has
  been the staff loop since the beginning and every test tier runs against the locally
  built image. Shipping the tested path is the smaller risk, not the larger one.
* **Multi-arch was the expensive part.** A published image needs a manifest list covering
  amd64 and arm64, and two build steps make emulated cross-building genuinely nasty rather
  than merely slow: layer 5 launches Chromium and takes a screenshot, and layer 8 starts a
  tmux server and interrogates its key table. Building locally is always native.
* **A registry is a same-day-for-everyone failure.** A package set private, an account
  rotated, or an anonymous pull quota hit by one lab section behind one campus NAT breaks
  every student at once, with no local workaround.
* **`--rebuild` does not touch the image unless the recipe moved**, so the recovery loop staff
  suggest freely still costs two seconds and no network. The build is genuinely one-time.

What it costs, so nobody rediscovers it the hard way:

* **Whether an input is pinned now decides what a student gets.** A floating `ARG` used to mean
  CI drifted between runs while one artifact still reached everybody; now it means two
  students can get different software. Codex, Claude Code, cf and Node's release within its major
  float anyway, on purpose — see "What floats and what is pinned" below. `00-release-gates.sh`
  §3 holds the pins.
* **The build's hard assertions now fail on students, not on CI.** Nine steps fail the
  build rather than ship a degraded image — the `tldr --update` page-count floor is the
  sharpest. They are kept (a student with no `tldr` and no `man` has no help at all and
  would never know), and `build_image` retries three times instead, which is cheap because
  podman keeps every completed layer.
* **Upstream rot lands on students.** Nothing runs this build on a schedule, so a bad Codex,
  Claude Code or cf release is met first by whoever installs that day. Accepted (#611).
* **The pull path is gone rather than dormant.** `IMAGE=` in `container.args`, the
  `--update` verb and its pull branch, `CS193V_IMAGE` and `OVERRIDE_IMAGE` were all removed
  outright. Keeping an untested override cost more than it saved: the stale-recipe check only
  ran when the resolved image equalled the locally built tag, so any value in any of them
  silently switched rebuild prompts off while `doctor` went on reporting `STALE` — and with
  `CS193V_INSTANCE` set, "the locally built tag" is suffixed, so even naming the obvious
  image did it. Publishing later now means writing that path and its messages again. That is
  a decision to make once rather than a line to fill in, which is the whole of what this
  section's first bullet is claiming.
* **Disk, measured.** Nothing to a running container costs **224 s, 4.1 GB of transient
  peak, and 4.3 GB retained** for an image reported as 2.2 GB. Creating the container is a
  second cost roughly equal to the image again, because `--userns=keep-id` writes an
  ID-mapped copy of every layer — which is why retained exceeds peak. Do not size a disk
  from `podman system df`: it reported 2.2 GB where the store held 6.7 GB.

## Before this works

Two things need real values:

1. **`install-cs193v.sh`** — set `REPO_OWNER` (and `REPO_NAME` if you rename it). This is
   the only remaining blank that is engineering rather than website work. Set the same three
   values in `install-cs193v-windows.cmd`, which composes the URL it downloads stage two from
   out of its own copy of them; `25-installer.sh` fails if the two files disagree.
2. **The course website** — host `install-cs193v.sh` and `install-cs193v-windows.cmd`
   with their SHA-256 published next to the links, and `install-cs193v.ps1` at a stable
   address students can paste.

   **A Windows student needs only the `.cmd` now** (issue #93). Stage one used to require the
   `.sh` downloaded into the same folder and refused without it; it fetches it from
   `raw.githubusercontent.com` instead, so the Windows instructions are one file, not two.
   Keep hosting the `.sh` for macOS and Linux. Since #297 the published instruction there is
   one line:

   ```sh
   curl -fsSL https://<the published .sh> | bash
   ```

   **`-f` is part of the instruction.** Without `--fail` curl writes the body of a 404 into
   `bash` and exits 0, so a mistyped or moved link becomes a shell script made of an error page.

   **What the one-liner gives up, and what it does not.** It drops the hand-checked SHA-256 of
   the bootstrap, so what a student trusts is the course website and TLS — which is what a
   student who skipped the check was always trusting, now as the common case rather than the
   careless one. It does **not** touch the course files: `PAYLOAD_SHA256` travels in the
   bootstrap and is verified on the student's own machine on every path, so the unverified
   surface is the ~31 KB bootstrap alone. Keep publishing its digest beside the link anyway —
   `release.sh` writes it for free and it is what staff diff when an install looks wrong — and
   keep the download/verify/run sequence documented under the one-liner for anyone who wants it.

   **The case neither `-f` nor the digest-in-the-file can catch** is a captive portal answering
   200 with an HTML login page: it reaches `bash` and its lines run as commands. A student-side
   digest is the only defence and it is the one this instruction chooses not to require. Staff
   side it is covered — `00-release-gates.sh`'s `installer:stage2-url-serves-a-shell-script`
   fetches the published URL and runs `bash -n` over it, measured to reject exactly that page.

   **A truncated transfer is handled in the file rather than in the instruction.** A piped
   script executes statement by statement as it arrives, so the bootstrap's whole executable
   body sits inside one brace group: bash must parse it all before running any of it, and a cut
   stream is a syntax error that does nothing. `bootstrap:the-body-is-guarded` holds the shape
   and `pipe:a-cut-transfer-*` holds the behaviour.

   **And since #299 a Windows student normally downloads nothing at all.** They paste

   ```
   irm <wherever install-cs193v.ps1 lives> | iex
   ```

   which fetches the `.cmd` from `raw.githubusercontent.com` at the pinned tag, checks it
   against a digest compiled into the `.ps1`, converts git's LF endings back to the CRLF
   cmd.exe needs, writes it to `%LOCALAPPDATA%\CS193V`, and starts it.

   **This repository deliberately does not know the course website's address.** The `.ps1` is
   the only file hosted there and the only one that needs to be found, and it composes the URL
   it fetches out of `$RepoOwner`/`$RepoName`/`$RepoTag` — the same three constants the `.cmd`
   and the `.sh` already carry. So the address lives in the course instructions and nowhere in
   the source tree, and changing where it is hosted changes no file here.

   **The `.ps1` is overwritten in place, which reverses the naming rule below on purpose.** Its
   two siblings carry the release in their filenames so that a stale copy in `Downloads` is
   visibly stale. A file that is never on disk cannot go stale, and a student cannot be asked to
   type a version. What that trades is a new and quiet failure: forget the upload and every new
   Windows student silently installs the *previous* release — not a broken install, just an old
   one, so nothing complains. `release.sh` prints the step and `00-release-gates.sh` §1c checks
   the digest chain, but neither can see an address it is not told.

   **The consequence to watch: the `.sh` now has TWO publication points** — the website copy
   students verify by hand, and the raw URL the `.cmd` fetches unattended. Update one and not
   the other and the platforms silently diverge.

   **Pointing the website's macOS/Linux link at the raw URL is NOT the fix, and #232 is why.**
   Both files are published under names carrying the release — `install-cs193v-1.2.0.sh` and
   `install-cs193v-windows-1.2.0.cmd` — so that a copy sitting in a student's `Downloads` from
   last month is visibly last month's. A raw URL serves the file under its repository name, with
   no version in it, which is the one property the naming scheme exists to provide. Upload both,
   every release, with their digests beside them.

   **#297 weakened half of that argument and left the other half standing.** Nothing lands in
   `Downloads` under a one-liner, so "a stale copy is visibly stale" now describes the download
   path only. The versioned name still earns its keep for staff: it is what makes a student's
   transcript say which release they ran.

   **#221 made that hazard much smaller, and this is the practical payoff of the split.** The
   `.sh` used to be the whole installer — 1700 lines that changed whenever any message, package
   name or refusal changed, so the hand-published copy went stale constantly. It is now a
   bootstrap: the repository coordinates, a downloader, a tarball, a content check and an `exec`.
   Everything a student is asked, every package installed and every word read after the first few
   lines comes from `course-install.sh`, which travels in the archive and needs no re-upload.

   **Since #232 it is re-published at every release rather than rarely**, because it carries the
   tag and the payload digest — and `.private/release.sh` writes both, so this is a step in a
   checklist rather than something to remember. It grew with that change too: the hasher and the
   manifest walk are worth their lines, and the file's remit is still "readable in one sitting"
   rather than a line count.

#### What the published SHA-256 actually covers

Worth stating plainly rather than leaving implied, because it is easy to read the checksum as
covering more than it does.

**It covers the bootstrap, and since #232 the bootstrap covers everything else.** That is a
change of kind, not of degree, so the old wording — "the checksum covers the coordinates and the
download, and deliberately not the payload" — is gone rather than softened.

The chain now runs: a student checks the published digest of the file they downloaded (or does
not, and trusts the course website over TLS); that file carries `REPO_TAG` and `PAYLOAD_SHA256`;
it fetches `archive/<tag>.tar.gz`, builds a **content manifest** of what it unpacked, and refuses
loudly unless that manifest hashes to the constant compiled into it. On Windows there is one more
link: the `.cmd` carries `STAGE2_SHA256` and refuses a stage two whose bytes do not match.

**The one-liner adds a fourth link and removes the first, and that is a weakening rather than a
rearrangement** (#299). Say it plainly, because the chain still looks complete from the inside.
`install-cs193v.ps1` carries `CmdSha256` and refuses a `.cmd` whose bytes do not match, so
everything below it is pinned exactly as before — but nothing checks the `.ps1` itself. There is
no file for a student to hash, and the step the published digest exists for is simply gone for
anyone who pastes the line.

What partly replaces it:

- **The payload is still pinned.** The 92 KB `.cmd` and everything downstream of it are verified
  on the student's machine, which is the part a tampered mirror would have to get past.
- **A truncated fetch runs nothing.** The whole body of the `.ps1` is inside one `& { … }` whose
  closing brace is the last byte, so any cut leaves it unbalanced and `iex` refuses the text
  before executing any of it. Measured at every byte offset, LF and CRLF alike: none ran
  anything. `curl | bash` has no equivalent — it runs every complete line of a short download.
- **A captive portal fails loudly**, as a PowerShell parse error rather than as a plausible
  install.

What is genuinely gone: nobody checks the bootstrap's bytes, and the trust root for that file is
the course website and TLS alone. The mitigation is that it is short enough to read at its own
address before pasting it — which is a property maintained by convention, not by a test.

**The digests are two different kinds, and the difference is the `.cmd`'s line endings.**
`STAGE2_SHA256` and `CmdSha256` are both digests of the **git blob**, because
`raw.githubusercontent.com` serves the stored object and honours no `.gitattributes`. For the
`.sh` that is the same bytes as a checkout; for the `.cmd` it is not, because `text eol=crlf`
means git stores LF and every working tree has CRLF. `release.sh` therefore hashes both with
`git cat-file blob` rather than reading the files, which is what makes the numbers independent of
the platform the release was cut on — and it is why the bootstrap converts LF to CRLF *after* it
verifies rather than before.

**So the trust root is the course website and TLS, not codeload.** Nothing is taken on faith
between the file a student downloaded and the tree it installs — which is a stronger claim than a
pin alone can make, because a pin only says *which* tree to fetch and says nothing about what
arrives. What remains outside it: whoever can push to `main` decides what the next release
contains, and whoever cuts the release decides what gets tagged. Those are addressed by repo-side
controls — branch protection, required review, no force-push, passkeys, no broad-scope PATs — and
by reading the release commit. A digest cannot help with either.

**Why a manifest and not the archive's bytes.** GitHub promises nothing about the bytes of an
auto-generated `archive/*.tar.gz` — the 2023-01-30 compression change demonstrated that to
everyone who had pinned one — and `git archive` stamps member mtimes from the commit date.
Measured: the same tree served under two refs differs in bytes, 555,816 against 555,476, because
the embedded directory name differs. A hash over extracted *content* depends on none of that.

**The third download is pinned, and the difference between it and the other two is the whole
argument** (#283). `course-install.sh` fetches podman's macOS `.pkg` and hands it to
`sudo installer -pkg … -target /`, and each `PODMAN_MACOS_*_SHA256` now sits beside the version
it belongs to — two of them since #350, one per architecture. A `.pkg` is hashable where the
course tarball is not: a release asset is an *uploaded* file, byte-stable for the life of the
release, with its digest published upstream — so a pinned version has a pinned digest and there
is nothing to guess. GitHub promises nothing about the bytes of an auto-generated
`archive/refs/heads/*.tar.gz`, which is what the 2023-01-30 compression change demonstrated to
everyone who had pinned one. So the `.pkg` gets the digest of an uploaded file and the tarball
gets the digest of a manifest over what it unpacks to (#232); both are checked on the student's
machine, and neither method would have worked for the other.

#### Intel Macs get Podman 5.8, not 6  (#350)

**Podman 6 does not run on an Intel Mac,** and that is upstream's decision rather than a gap:
v6.0.0's release notes say "Support for running on Intel Macs has been removed", 6.x publishes no
amd64 `.pkg` and no x86_64 VM image, and it no longer compiles for darwin/amd64. **Podman 5.8 still
does** — an LTS line, supported until **2027-06-07**, publishing `podman-installer-macos-amd64.pkg`
and an x86_64 applehv image. Podman Desktop made the same split. So the installer carries two pins,
`PODMAN_MACOS_ARM64_*` (6.x) and `PODMAN_MACOS_AMD64_*` (5.8.x), and `install_podman` picks by
`mac_cpu`. The launcher needed nothing: its macOS floor is 5.7.0 and it never looks at the CPU or
the provider. The image already builds natively on x86_64.

**The CPU comes from `hw.optional.arm64`, not `uname -m`.** A Terminal running under Rosetta says
x86_64 on Apple Silicon, and the amd64 `.pkg` declares `hostArchitectures="x86_64,arm64"`, so macOS
would install it there without complaint. `uname -m` is kept as a second yes, so a failed sysctl in
a native shell still reads arm64; the one case neither catches, a Rosetta shell with no sysctl at
all, fails earlier at `host_ram_mb`, which needs the same sysctl.

**An Intel Mac is refused only for a macOS that cannot boot 5.8's VM,** and both floors are facts
about Apple's releases:
- **below 13.0** vfkit has no EFI boot loader. podman does not check at `machine init`; it fails at
  `machine start`, after a ~1 GB download, so the installer asks first.
- **below 15.5 on a CPU with PKU** — read from `machdep.cpu.leaf7_features` — the 6.12+ guest
  kernel hangs at boot under Apple's hypervisor (podman#25121, lima#3334; reported on 15.0–15.4
  and on 14.6.1). `machine-os:5.8` has no `nopku` workaround and nothing in the install has a
  timeout, so the alternative is a student watching a meter forever. A *version-only* rule was the
  first draft and is wrong both ways: it misses the Sonoma report, and it would refuse 2017–19 Macs
  without PKU that are stuck below 15 and boot fine. Every Mac with PKU can reach 15.5, so this
  refusal is always one Software Update away — which is also why it is checked before the 13.0
  floor, so a PKU Mac below 13 is sent to 15.5 in one step rather than two. An unreadable CPU
  list counts as PKU, so the message still ends at course staff for a Mac that cannot update.

**What was checked rather than assumed.** 5.8.7 and 6.0.2 share the pkg identifier, the
postinstall, the `machine init` output `machine_phases` keys on, and the units of
`.Resources.Memory` and `.Resources.DiskSize`. The vfkit in 5.8.5 and later declares macOS 26.0 in
its Mach-O header, which looked fatal; its imports say otherwise — every Virtualization class
newer than macOS 12 is weak-linked, nothing from 26 is referenced at all, and dyld does not refuse a
launch on the header alone. That is why the bump recipe in `tests/MANUAL.md` wants the Intel pin run
on the oldest macOS the floor admits.

**No end-of-life gate, deliberately.** A release gate on 2027-06-07 was proposed and dropped: the
only ways to clear it would be dropping Intel support or editing the date, which is a red people
learn to edit. The date sits beside the pin and in the bump recipe instead, and
`00-release-gates.sh` checks the two things that *can* change under us — that each pin is still
the published digest, and that `machine-os:5.8` still carries an x86_64 applehv disk.

#### What the bootstrap may do, and what it may not

It is the one file students read, so keep it readable in one sitting:

- **It sources nothing and `eval`s nothing.** `10-static.sh` asserts both. The tempting way to
  share one more helper with the installer proper is to source the file that has it; that would
  end the property the split exists to create.
- **It has no message catalogue.** Everything it can refuse happens before the course files
  exist, so there is nothing to read prose out of and nothing to draw a box with. Its refusals
  are plain `printf`, and `text116:*` deliberately does not lint them.
- **It must not learn what distro it is on.** `distro_family`/`distro_packages` live in the
  installer proper and are emphatic that there is one copy; the bootstrap's one refusal that
  would want them names both package managers and lets the student pick.
- **It reads four environment variables and one argument.** `TMPDIR`, `CS193V_PROVISION`,
  `CS193V_TARBALL` and `CS193V_PAYLOAD_SHA256`, plus the `--dev-manifest-hash` verb, and
  `10-static.sh` asserts *both* lists — `bootstrap:reads-only-these-env-vars` and
  `bootstrap:parses-only-these-arguments` — so a fifth variable or a second verb is a deliberate
  edit in two places. Nothing froze the environment before #280, and the cost showed the first
  time anybody wrote the surface down: the plan for that issue recorded it as `CS193V_DIR` and
  `CS193V_WINDOWS`, neither of which this file has ever read. The argument surface was frozen with
  #232, when the file stopped being able to say it parsed none.
- **The one argument dispatches before anything can refuse or create anything**, and every arm of
  it exits. That is what makes `--dev-manifest-hash` safe to exempt from
  `installer-door:no-other-way-to-start-it`, and three assertions hold it:
  `bootstrap:the-verb-dispatches-before-anything-else`, `bootstrap:every-verb-arm-exits` and
  `bootstrap:an-unknown-argument-exits`.
- **`TARBALL=`, `REPO_TAG=` and `PAYLOAD_SHA256=` stay literal one-line assignments.** `TARBALL`
  used to be load-bearing because seven places in the test suite repointed the download by
  rewriting `^TARBALL=.*`; `CS193V_TARBALL` replaced all seven in #280. The reason is now
  `.private/release.sh`, which rewrites the other two with `sed` anchored at `^REPO_TAG=` and
  `^PAYLOAD_SHA256=` — and a composed value would leave those matching nothing, silently, which is
  the same failure in a new spelling.
- **It grew with #232, and that is allowed.** The hasher and the manifest walk are worth their
  lines: the alternative to a copy of `pkg_sha256`'s three probed arms is no check at all, since
  this file may source nothing. "Readable in one sitting" is the constraint, not a line count —
  there is no test asserting one and there should not be.

#### What the Windows bootstrap may do, and what it may not  (#299)

`install-cs193v.ps1` is the sibling of the rules above, and the constraint is sharper: it is the
one published file **nothing downstream hashes**, so being short enough to read is the only thing
standing behind it. The `winboot:*` block in `25-installer.sh` holds each of these.

- **No `exit`, anywhere.** Measured on 5.1.26100.9444: `exit` inside text run by `iex` ends
  `powershell.exe` itself, so a refusal would print and the student's window would close before
  it could be read. Every refusal arm is a `return` inside the file's one script block.
  `ps1lint_exit` keeps it that way, and it is the rule nobody remembers.
- **The whole body is inside one `& { … }` whose closing brace is the last byte.** That is what
  makes a truncated download fail closed, and it is load-bearing twice — the same construct is
  what makes `return` available instead of `exit`.
- **It installs nothing and never names `wsl.exe`.** This is the boundary that lets the launcher
  be PowerShell while the installer stays a `.cmd`, and it is the direct successor to the
  deleted `windows:is-cmd-not-ps1`. If installer logic ever appears here, the split has stopped
  being real and the `.cmd` header's reasoning needs revisiting rather than patching.
- **7-bit ASCII, no byte-order mark.** A BOM makes `iex` fail to parse; `Invoke-RestMethod`
  decodes a charset-less response as ISO-8859-1. ASCII is the one encoding under which the
  course website's server configuration cannot matter. `release.sh` refuses both before it
  writes anything.
- **No line-ending rule, deliberately**, which is the one place it differs from its two
  siblings. `iex` parses LF and CRLF identically and nothing hashes the file, so a rule would
  pin a property nobody can observe. The obvious move is to add one for symmetry; don't.
- **Four literal one-line constants** — `$RepoOwner`, `$RepoName`, `$RepoTag`, `$CmdSha256` —
  for the same reason the `.sh`'s three are literal: `release.sh` rewrites the last two with
  anchored `sed`, and a composed value would leave the rewrite matching nothing, silently.
  Everything else is derived from them, so the version and the filename have no second home.
- **One external program, named in full.** `cmd.exe`, through `$env:SystemRoot`. Issue #125's
  rule kept rather than inherited: PowerShell does not resolve bare names against the current
  directory, but Windows still need not be installed on `C:`.
- **`Invoke-WebRequest`, not `curl.exe`.** curl has shipped in System32 since Windows 10 1803
  and would save the CRLF conversion, but it does not read Windows' WPAD/PAC proxy
  configuration and `Invoke-WebRequest` does — so on a managed laptop the cmdlet can reach a
  host curl cannot, and it is the same stack that already delivered the bootstrap.
- **No `param()` block.** Measured: a `param()` in text run by `iex` parses but binds nothing,
  and `$args` is empty. The record is here so nobody adds one and wonders why it never fires.
- **Two staff overrides and no more:** `CS193V_CMD_URL` and `CS193V_CMD_SHA256`, the same pair
  the `.cmd` carries one level up. They exist because there is otherwise no way to exercise the
  file against anything but a tag that has already shipped. Neither is a privilege boundary.
- **Structural AMSI hygiene, as rules rather than preferences.** `iex` hands the text to
  Defender before running it, and we do not own the signature set: no `-EncodedCommand`, no
  `[Convert]::FromBase64String`, no `New-Object Net.WebClient`, no `[scriptblock]::Create` over
  downloaded text, no concatenation that assembles cmdlet names. The file avoids all of them
  today by construction; the point is that a future edit must too.

#### Installing from a local copy, for testing  (#280)

Two variables, because a Windows install fetches twice — the `.cmd` fetches `install-cs193v.sh`,
and `install-cs193v.sh` fetches the course tarball.

- **`CS193V_TARBALL`** — read by `install-cs193v.sh`. **With `://` in it** it is used verbatim as
  the download URL; **without**, it is treated as a local path and *copied*. Prefer the bare path:
  wget has no `file://` scheme (measured — GNU wget 1.21.4 given `file:///tmp/x.txt` exits 1 and
  writes nothing), so a `file://` value works on a Mac and fails on the Ubuntu desktop image,
  which ships wget and no curl. The bootstrap prints an unmissable banner naming the source
  whenever this is set.
- **`CS193V_INSTALLER_URL`** — read by `install-cs193v-windows.cmd`, replacing the whole stage-two
  URL. curl inside the distro takes `file:///mnt/c/…`, so the real download path still runs. It
  needs no banner: the `.cmd` already echoes `%INSTALLER_URL%` to the student while it downloads.

Build something to point at with **`.private/tests/make-tarball.sh`**, which prints the path of a
tarball shaped the way GitHub's archive endpoint shapes it:

```sh
CS193V_TARBALL="$(.private/tests/make-tarball.sh)" bash .private/install-cs193v.sh
```

It stages **tracked** edits only (`git archive` over `git add -u`), so a file you have created but
not `git add`ed is silently absent. The directory it leaves in `$TMPDIR` is yours to delete.

**On a cmd.exe line neither value may contain a space, `&`, `|`, `>`, `^` or `%`.** The `.cmd`
passes them bare — `!` is safe, because that file refuses `EnableDelayedExpansion`. This is a
staff path, so the restriction is documented rather than enforced.

**Neither is a privilege boundary, and neither should be argued as one.** Anyone who can set a
variable in a student's shell can also edit the script they are about to run. What #232's pin
defends against is a compromised *repository*; these do not weaken that. The banner exists so a
puzzling screenshot is diagnosable, not to stop anybody.

Driving it under wine, for the Windows half: `tests/win-sandbox.sh --tarball PATH` and
`--stage2-url URL`. Inside the sandbox tiers `tests/install-sandbox.sh` sets `CS193V_TARBALL`
itself, so a hand-driven run installs the tree you just built rather than the published one.

   **And the one thing no test can see:** both files on the website are hand-uploaded copies, so
   they are the only artefacts that can drift out of step with the repo. **Re-upload both at every
   release** — the `.cmd` carries `STAGE2_SHA256`, the digest of the `install-cs193v.sh` blob that
   `raw.githubusercontent.com` serves at the pinned tag, so a stale `.cmd` expecting a digest the
   published `.sh` no longer hashes to refuses the download for every Windows student at once.
   Inside the repo the pair cannot disagree, because `release.sh` writes both in one step and both
   travel in the same commit; `run-tests.sh --release` checks that the URL's bytes really do hash
   to the `.cmd`'s pin, and
   deliberately does not compare it against your working tree — a check that goes red until you
   push is one nobody can develop against.

There is no third blank. `.config/container.args` used to carry an empty `IMAGE=` line that
looked like one; it is gone, along with the rest of the pull path — see "How the image
reaches a student" above.

#### The installer's two rules, and where each is enforced

`course-install.sh:20-28` opens with two promises to the student, and it is worth knowing which
part of the code keeps each, because for a long time one of them was kept only by the wording.

**Rule 1 — never change what was already here without asking.** Kept by `survey`, which decides
nothing and only records: every item it appends to `NEEDS[]` is printed with its reason by
`ask_consent`, and a `no` there exits before anything runs. The refusals of a machine this
script cannot set up all happen inside `survey` too, so a computer that will be refused is
refused before it is asked for permission for anything.

**Rule 2 — anything needing your password is announced before it happens.** Kept in two places
since #226, and the split is the point:

- **The announcement** is in the catalogue. Every `need.*.why` for a root-requiring step says so
  in its own words, and `20-messages.sh` asserts that each of them does — that assertion exists
  because `need.wslconf.why` did not, while driving `sudo sed -i /etc/wsl.conf`.
- **The prompt itself** is `ask_password`, one `sudo -v` between `ask_consent` and
  `install_podman`. Before it, the first prompt arrived inside `install_podman`, after the
  consent screen had told the student they could walk away — so the promise was true about
  *what* and silent about *when*. One prime covers all six privileged call sites, because all
  six run within sudo's timestamp of it.

Two things fall out of that which are easy to get wrong later:

- **`ROOT_WANTS[]` is not `NEEDS[]`.** The WSL arm that *creates* `/etc/wsl.conf` records an
  `ok()` and no `need()`, because rule 1 is about changing what was already there and that file
  was not — and it still runs `sudo tee`. So "needs consent" and "needs root" are genuinely
  different sets, and a machine in exactly that state used to be told "Nothing on your computer
  needs to change" and then asked for a password. `wants_root` is what the gate counts.
- **The gate is a list, not a disjunction of the `DO_*` flags.** A six-way `or` would be a
  second place that has to learn about a seventh privileged step, and a flag missing from it
  reads exactly like a flag that needs no privilege. Appending to one list means a step that
  asks for root without registering is also a step with no consent line, which is the thing
  this script is loudest about.

**How the password prompt is tested at all.** `26-installer-sandbox.sh` asks for a machine whose
account really has a password (`sb_machine sudo=password:...`, one of `apply_sudo`'s four arms,
which existed for the hand-driven sandbox long before the suite could reach them) and then
*answers* the prompt. That needs `lib/ptydrive.py`, and two measurements decide where it runs:

- **sudo discards the input queue at its own password read.** A password piped in ahead of the
  container is echoed at offset 0 and then sudo says "timed out reading password"; the same
  password written after the prompt authenticates. So the keystroke door cannot answer one,
  however the keys are ordered. This is *not* the defect `ptyrun.py` and `ptydrive.py` record —
  that was `script(1)` injecting a VEOF, and #206 was right to retire it.
- **`podman run -it` hides the container's line discipline.** The outer terminal is raw for the
  whole run, before and after an inner `stty -echo -icanon`, identically. So ptydrive's two
  properties — the KIND check against the slave's termios, and the arm signal — are blind from
  the host, and driving from there would degrade to prose plus a timeout, which is the clock #206
  deleted.

Hence the driver runs **inside** the container, around the installer, where the states are the
installer's own. It needed one new step kind: sudo clears `ECHO` and leaves `ICANON` set, a
combination neither the resting terminal nor either keystroke read is ever in, so for `password`
the level is the arm and no cursor marker is needed — which matters because sudo emits none.

**And the root refusal.** `survey`'s first act, above the step line, because being root is a
property of the invocation rather than of the computer — and *unconditional*, which #217 is what
makes possible. Its provisioning pass does run as root on purpose, but it is a separate file
(`wsl-provision.sh`) whose own first act is the mirror of this gate, and `install-cs193v.sh`
chooses between the two before either runs. So `course-install.sh` is never the root pass and
needs no exception; an escape hatch here would be one nothing opens.

**What keeps that true as the split moves.** #217 put the three privileged steps in
`install-utils.sh` so the root pass could be a complete substitute for the student's sudo, and
guarded it by counting the `sudo` calls left in `course-install.sh` — which #226 then had to
narrow, because a `sudo -n true` probe and a `sudo -v` prime are questions rather than calls
(the needle also counted the message key `err.no-sudo`). Two assertions replace what the count
was standing in for: the prime sits behind `needs_root`, so it cannot fire on a machine the root
pass already provisioned; and the registration gate now treats *calling a `root_step_*`* as
reaching root, because otherwise it narrowed to one function the moment those steps moved out —
measured, and a gate that quietly stops watching two of the three things it guards is worse than
none.

### And four things on GitHub, before `setup-git` works for anybody

`setup-git` (issue #49) configures git and then proves the student's fine-grained access token can
do everything the course will ask of it. All four are settings on GitHub rather than code, and
each one breaks *every* student at once if it is wrong.

1. **`cs193v-students` → Settings → Personal access tokens → "Do not require administrator
   approval".** Requiring approval is GitHub's **default**, and it applies to fine-grained tokens
   *only* — the docs are explicit that "Only fine-grained personal access tokens, not personal
   access tokens (classic), are subject to approval". A token awaiting approval "will only be able
   to read public resources", so a private sandbox answers 404 and every student stops at the
   `git clone` row until an owner clicks approve.
2. **Students must be organization MEMBERS, not outside collaborators.** This is not a preference:
   "Fine-grained personal access tokens do not currently support being used to contribute to
   repositories where the user is an outside or repository collaborator." An outside collaborator
   cannot even *name* the organization as a token's resource owner. Worth knowing because GitHub
   Classroom's default for individual assignments adds students as outside collaborators, which
   would break the whole design silently.
3. **One sandbox per student, `cs193v-students/sandbox-<sunetid>`** — released by the homework
   deploy script at the start of the quarter (issue #92), private, each with a default branch and
   **at least one commit, which is not optional**. An empty repository has no default branch, so
   `git clone` "succeeds" with `warning: You appear to have cloned an empty repository` and
   `git pull` then fails for a reason that has nothing to do with permissions. That used to be one
   repository's problem, findable once; it is now a per-student one, invisible until that student
   runs `setup-git`. Leave **"Allow merge commits"** on, which is the default: the probes merge one
   pull request — into a branch of their own rather than the default one — and a repository
   configured to permit only squashing would fail that row for every student.

   `setup-git` derives the name from the SUNetID it asks for —
   `$CS193V_GH_ORG/$CS193V_GH_SANDBOX_PREFIX<sunetid>` — and `run-tests.sh --release` records the
   pattern it is compiled with. **It also refuses a pinned `CS193V_GH_SANDBOX`.** That variable is
   the override a staff dry run and the tests use; a value left in `files/setup-git` would send the
   whole class at one repository, which is precisely the arrangement this replaced.

   **What did not have to change, and why it still reads right.** The probes still stay off the
   default branch, and still name their branches with 64 random hex characters. Neither is needed
   for concurrency any more — one student, one repository — but the default branch now holds that
   student's own work, which is a better reason than the old one, and the `cs193v-setup/` prefix is
   still what lets staff see what the churn in a sandbox is. Branch protection is no longer worth
   setting up: it would be one rule per student repository, buying what a probe list that never
   touches the ref already buys.

   **And one repository staff keep by hand: `cs193v-students/sandbox-cs193v`.** `cs193v` is a
   structurally valid SUNetID that is nobody's, so this is what the `github` tier and the token
   ablations in `tests/MANUAL.md` write into instead of a real student's sandbox. Private, one
   commit, everybody's write access, same settings as the rest.
4. **The organization's maximum token lifetime must be at least `CS193V_TOKEN_DAYS`** in
   `files/setup-git`. It is 110 days (seen 2026-12-30; GitHub's own default is 366). A link that asks
   for more gets a warning on GitHub's page and a 30-day token, so lowering the maximum means lowering
   the lifetime first, and `45-setup-git.sh` holds the lifetime to 110.

   **The lifetime does not have to be moved each quarter.** Until #613 this was an end date, and a
   quarter that started without moving it left students with 30-day tokens. The cost of a lifetime is
   that a token can outlive the quarter by months. Removing students from the organization is what
   ends their access: GitHub says a token "will become inactive if the user loses access to the
   resource".

A sandbox accumulates closed issues, and that is expected rather than a fault: deleting an issue
needs admin permission on the repository, which a student does not have on their own sandbox
either, so `setup-git` closes them.
Branches it creates are deleted, on the failure path as well as the success one.

### The second run reads a verdict, not just a config (issue #357)

`setup-git` saves the token before it tests it, and has to: the probes go through the credential
helper `gh auth setup-git` installs, which is the path homework takes. So a failed run left what a
passing one leaves, and the second run called both "already set up". It listed four fields that were
right and left out the token, which was the one thing wrong. Students who read that correctly chose
*Just check* and failed the same probe again.

So `verify` now writes `cs193v.tokencheck = <sha256> <word>` beside `cs193v.sunetid`. The hash is
of the token **and** the sandbox, so a verdict cannot outlive either. The word is `passed` or the
permission that failed: `sandbox`, `owner`, `contents`, `issues` or `prs`. The second run picks one
of three headings from it:

- `already.configured`: this token passed.
- `already.unfinished`: it failed, with an `Access token:` line saying where.
- `already.unchecked`: there is no verdict for this token and this sandbox. That covers a token
  swapped in by hand, and every config written before this change. It is deliberately not
  "unfinished", which would be false for anyone who passed before the verdict existed.

Whatever fixes the problem is the first option. For a wrong resource owner that is re-entering the
token, because owner cannot be changed; for every other failure it is checking again, because the
fix is made on GitHub to the token already pasted. The in-run failure menu follows the same rule for
the wrong owner (#362).

The verdict is written silently rather than as a row, and only when it changes. It is never
`--unset`: a new token or a new sandbox simply hashes differently.

### The prose is hard-wrapped at 76 columns, and that is load-bearing

`files/setup-git-messages.txt` is wrapped at 76 rather than at whatever looks right in the editor,
because `render()` indents every line by two and a line that reaches the right edge **soft-wraps**
— costing a second row, invisibly, to anyone reading in a wide window. The container's tmux takes
one row for its status line, so an 80×24 terminal leaves 23.

Issue #58 is what that arithmetic cost. The token screen printed the prefilled link *and* the
by-hand steps to everybody, in a file wrapped at 94, and came to **53 rows**: a student who
followed the link reached `Your token:` with the link scrolled off the top. The fix was both
halves — the by-hand steps moved behind a menu, and the file rewrapped — and the screens are now
19, 21 and 22 rows. `20-messages.sh :: sgkeys:every-line-fits-an-80-column-terminal` holds the
width, substituting `{{ORG}}` from `setup-git`'s own default, `{{EXPIRY}}` at the ten columns every
date takes, and `{{ID}}`, `{{EMAIL}}` and `{{SANDBOX}}` at the widest an eight-character SUNetID
makes them, since issue #92 put a derived repository name in `err.clone`. It used to exempt the one line carrying the prefilled
link — 157 characters of GitHub's making — and issue #67 closed that by not printing GitHub's URL
at all: `shortlink` serves a redirect and the line is now about 28
characters. The lint substitutes the widest short URL that could appear rather than a real one,
because the port is chosen at runtime; the assertion that the URL a *run* produces fits is
`35-setup-git-shim.sh :: prefill:the-link-fits-an-80-column-terminal`, which measures the rows that
reached the pty. Before the fix the widest was 163 columns.

Rewrapping is also when emphasis gets split across a line break, and `emph_stream` closes an
unpaired asterisk at end of line — so `titled *New` / `fine-grained token*.` renders the first
half plain and the second half's full stop in cyan. Every assertion in the suite strips the markup
before comparing and so cannot see it; `sgkeys:emphasis-is-paired-on-every-line` can.

And one thing that is GitHub's to change rather than ours. `setup-git` checks the *shape* of a token
before it tries it: 93 characters, `github_pat_` then 22 alphanumerics, an underscore and 59 more —
measured against a live token on 2026-08-18, for issue #53. That is what turns a truncated paste into
"copy the whole thing" rather than a 401 three screens later, and it is also a hostage to a format
whose own announcement says token lengths may grow. If that ever happens, every student stops at the
token prompt being told their token looks incorrect. The pattern is in `token_kind` in
`files/setup-git` and nowhere else, and `45-setup-git.sh :: token:a-real-token-is-fine` checks it
against `$CS193V_GH_TEST_TOKEN` whenever one is to hand — which is the cheap way to find out before a
lab section does.

### `shortlink`, and the one failure it can produce that looks like nothing

`files/shortlink` asks the kernel for a free port, waits for the tunnel to confirm it carried that
exact port, serves a 302 to the real URL, and
prints `http://localhost:PORT/magic-link` — or `/magic-token-link` when `setup-git` asks. Both
that and the `$BROWSER` stub go through it.
Two things about it are worth knowing before a student's report makes no sense.

It no longer has a `--pidfile`. It had one so a caller could end the server early, and
`setup-git` did — on the grounds that "a student who finished in two minutes should not hold a
forwarded port for the other thirteen; that is a port their own dev server wants." That sentence
described the *declared port list*: forty-six shared ports, one of which `shortlink` took. There
is no list. It asks the kernel for an **ephemeral** port that no dev server ever asks for, against
a host ceiling of 128 concurrent forwards, so the cost the early kill bought off went to roughly
nothing. The flag went, `setup-git`'s cleanup branch went, the box's "the server went away" signal
went (it only ever fired on the clean expiry, which lands when the countdown does), and so did
`serve()`'s SIGTERM handler, whose only job had been making that flag's cleanup run.

**The link is shown in a tmux popup, and stdout is now the fallback rather than the plan.**
`open-url` used to print its box to stdout, which was fine while every caller inherited stdio.
Claude Code (measured on 2.1.225, and again on 2.1.303) consults `$BROWSER` correctly, runs the
stub, and *captures its stdout* — so the box went to a pipe nobody read and the student saw Claude's
own long URL instead. That was issue #85, and the lesson is worth keeping: a `$BROWSER` handler's
contract is *open a browser*, so its stdout is legitimately noise to whoever called it, and this
stub cannot rely on being read.

Writing to `/dev/tty` does escape the pipe — verified — and was still no good, because the box
lands inside a full-screen TUI that repaints over it. What survives is a tmux popup: tmux draws
one *over* the panes and keeps drawing it, and does not update panes while one is present. Both
measured. So `files/cs193v-linkbox` draws the box, `open-url` raises it with `display-popup`, and
stdout is printed whenever a popup is impossible — no tmux at all (`podman exec`, a plain ssh, a
bare `podman run`) — and *also* alongside the box when shortening failed, because the two reach
different people: a caller that shows stdout leaves a usable long URL in the scrollback, and it is
the only report left if `display-popup` itself declined a window narrower than the box. The long
URL never goes *in* the box: `box()` breaks an unbreakable token rather than breaching its own
wall, so a real OAuth URL splits across four rows inside it — issue #67 reappearing inside the
thing built to cure it.

**The box is raised before there is a link to put in it, and that is why it has three states.**
`shortlink` cannot answer straight away — it binds an ephemeral port and then waits to be *told*
the tunnel carried that exact port, ~0.75–1.5 s normally and up to ten if the supervisor has gone
quiet. Raising the box afterwards meant a student who had just asked to log in saw nothing for all
of it, and whatever their tool printed in the meantime got to the screen first. So the popup goes
up immediately with a spinner, and the link arrives into a box that is already there:
`initializing`, `ready` (today's box, unchanged), and `error`.

Everything the box learns is a file in one `mktemp -d`, and the whole protocol is four names:
`url` and `error` written by `open-url`, `served` by `shortlink`, and `cancel` written by *the
box* — the only one pointing inward.

Five details that will not be obvious from the code, each of which cost a debugging round:

- **`display-popup` blocks its caller.** So `open-url` detaches with `setsid`, the same shape as
  `shortlink`'s own `detach()`. A foreground call would hold `$BROWSER` open for the full fifteen
  minutes, and Claude Code would not reach its "paste the code" prompt until the student
  dismissed a box telling them to go and fetch that code.
- **The box closes when the link is actually clicked**, because `shortlink --served-file` touches
  a path once it has served the redirect and the box polls for it. Only past the 404 branch: a
  browser opening one URL also asks for `/favicon.ico`, and counting that would take the box down
  before the student had read it.
- **Ctrl+C is not handled anywhere, and that is the implementation.** tmux forwards it into the
  popup as a real SIGINT, the default disposition kills the renderer, and `-E` closes the popup on
  a non-zero exit — so the box goes and the student's *second* Ctrl+C reaches their program as it
  always would. Adding a `trap ... INT` would break that; the tmux harness asserts it.
- **A dismissed spinner has to reach `shortlink`, and a file is the only handle that exists.** At
  the moment a student can dismiss a spinner, the port is held by a `shortlink` that has not
  detached yet — no daemon, no pid, nothing to kill. So the box writes `cancel`, `shortlink`
  watches for it inside the poll it is already doing, and the port comes back within a tick of the
  keypress. It is checked once more just before detaching, which closes the case where the verdict
  and the keypress land together. Deliberately *not* watched once the server is up: dismissing a
  box that is **showing** a link must not kill it, because the student may have already followed
  it and an OAuth round trip comes back to that origin.
- **Every failure is a frame, never a silent close.** A box that vanishes is indistinguishable
  from a box that never came, which is the failure the popup exists to fix — so shortening failing
  shows the `error` frame, and so does the `initializing` cap, which is the backstop for an
  `open-url` that was SIGKILLed with no trap left to run. The error frame has no clock and no
  timeout: it waits for the student.

**`$BROWSER` does not reach every tool, so there is an `xdg-open` too (#609).** `cf auth login`
runs it by name, for one. `files/xdg-open` hands links to `open-url` and refuses everything else;
its header says why. The cost: a program that only notices a *missing* `xdg-open` now believes it
worked, so one that would have printed its link at that point no longer does. `cf` prints its link
and code first.

Whether `gh` and `vercel` capture stdout too is still not established, and no longer matters
much: in tmux they all get the popup regardless.

**It can hand out a link the browser cannot reach, and it cannot tell.** The port has to be free
*inside* the container and forwarded *on the host*, and only the second is invisible from in there:
if another program on the student's machine held that port when the tunnel came up, `ssh` never
bound it and never retries. The student clicks and gets a connection refused. `cs193v doctor` on the
host names those ports, and the launcher already warns about them at startup — that warning is the
thing to ask the student to scroll back for.

**The nastier one: a stale origin.** The browser keys its HTTP cache *and any service worker* on the
origin `http://localhost:PORT`, which outlives whatever used to listen there. A student who once ran
a PWA tutorial on that port has a service worker registered against it, and Workbox's default
`navigateFallback` serves the app shell for any navigation in scope — so they click the link and get
**their own project** instead of GitHub, with no error, nothing in any log, and `ss -ltn` showing our
server sitting there having received zero requests. Three things make it unlikely rather than
impossible: the slugs are `magic-link` and `magic-token-link`, which nothing routes (`/token`,
which setup-git used at first, is exactly the kind of name that does), so there is usually no cache entry to
hit; ports are taken from the high end, which is where real apps are least likely to have lived; and
the response is a 302 with `Cache-Control: no-store`, so we never poison the origin for anything
that comes later. If it does happen, a hard reload or unregistering the worker in devtools fixes it —
and in `setup-git` the student already has the right escape hatch in front of them, the *"That link
didn't work for me"* menu entry, whose by-hand URL is short enough not to need any of this.

## Your development loop

```
./cs193v --rebuild                         # recreate; builds first IF the recipe moved
./cs193v --rebuild --no-cache              # force a cold build — prove the network fetches work
CS193V_SETUP_RAW_LOG=1 ./cs193v --rebuild  # podman's raw output instead of the progress bar
./cs193v --rebuild --logout                # test the cold-start path a student sees
./cs193v --dev-print-command               # see the exact podman run line
./cs193v --dev-args                        # the args-file parse, one word per line
./cs193v --dev-tunnel                      # the forwarded ports, and this instance's tunnel files
./cs193v --stop                            # stop it by hand — see below, you will need this
```

**There is one verb here where there were four.** `--build`, `--full-rebuild` and `--dev-build`
are gone; `--rebuild` is all of them, and what decides whether it builds is the recipe hash
rather than which flag you picked. So the everyday loop is `./cs193v --rebuild && ./cs193v`:
the first is a two-second recreate when your Containerfile has not moved and a real build when
it has, and the second drops you into a shell. That second step is what `--dev-build` used to
save you, and it was not worth a verb.

**Read this before the first time a verb refuses you.** Since issue #41 the container only runs
while a terminal window is open on it, and every verb above **leaves it stopped when it
finishes**. Two things follow that will otherwise waste your afternoon:

- Each of these verbs **refuses while a session is live**, naming `--stop`. So you cannot
  `--rebuild` from a second terminal while your first one is sitting in a shell. Leave the shell,
  or run `--stop`.
- `--rebuild` no longer leaves you a running container to `podman exec` into. If you want one
  without a shell — which is what the test suite wants — start it yourself with
  `podman start cs193v-$CS193V_INSTANCE`. There is deliberately no launcher verb for it: "running
  with nobody attached" is the state #41 abolished, and adding a verb for it would put a hole in
  the invariant to serve the tests. `hold_container` in `tests/lib/assert.sh` is that one line, and
  says so.

You and a student now run the *same command*, not merely the same `build_image` — which
matters more than the old arrangement did: the path you exercise every day is the path a
student takes on day one, including its retry, its out-of-disk message, and the
`cs193v.buildhash` label. There is no second implementation to drift, and no second verb
either.

What you do get that a student does not is `CS193V_SETUP_RAW_LOG=1`, which shows you **the raw
output instead of the progress bar** (issue #23). Debugging a build needs podman's words as they
arrive; a student needs to know it is moving. It replaced `--dev-build`, which had become a whole
verb for choosing an output format. Leave it unset when you are changing anything about how the
build *reports itself*, and remember that piping the default (`| tee`, CI) deliberately switches
the bar to one plain line per step.

**One switch, two blocks, which is why it is not called `CS193V_BUILD_RAW` any more** (issue
#219). `course-install.sh` draws the same block around the host package manager and reads the
same variable, so setting it gets you apt's words *and* podman's. Two switches would mean
picking the wrong one and losing the output you were trying to read — and staff debugging an
install want both streams anyway. Each script keeps a local name that says what it gates there:
`BUILD_RAW` in the launcher, `SETUP_RAW` in the installer.

A failed build no longer leaves podman's output on the screen, so `err.build-failed` now
carries the last lines of `$BUILD_LOG` inside the STOP box. That log is still the thing to
ask a student for; it is not deleted on exit.

`--no-cache` retries once only, deliberately — the retry exists because podman keeps
completed layers, which is exactly what `--no-cache` throws away.

#### The bar is two rows, and it names the step it is on

What a student watching `--rebuild` build something sees is one block. Bar, count and — during a
retry — a right-aligned `(retrying: 1/2)` on the first row; the name of the current step on the
second; and under those a box holding the last eight lines podman printed (next section). It ends
on a green `✓` with the caption row erased, or a red `✗` with the bar frozen where it stopped and
the failed step still named beneath it.

The cursor is hidden for the duration (`ESC[?25l`) and restored in `meter_stop` and again from
`transient_cleanup`. Without that it strobes between the two rows at 10 Hz on any terminal with
a blinking cursor — and `transient_cleanup` rather than the EXIT trap body is deliberate: it is
what `shell_teardown` and `rebuild_interrupted` call, so a Ctrl-C mid-build gives the cursor
back by the same route a clean exit does. If you ever add a path that leaves the meter running,
restore it there too: exiting with the cursor hidden leaves a student typing blind.

**The step names come from `####>` lines in the Containerfile**, each naming its own
instruction and every one after it until the next marker. The launcher parses them itself
(`CF_PARSE_AWK`), because there is no way to get them out of the build: podman emits no
comments, and it never re-runs a cached `RUN`, so an `echo` would go silent on exactly the
warm builds and retries where a student is most likely to be watching. Consequences worth
knowing before you touch either file:

- **Rewording a marker changes `cs193v.buildhash`** and so prompts every student to rebuild.
  Mostly cached, but a prompt all the same — batch a reword with a change that earns one.
- **`--dev-steps` prints the parse** (index, label, instruction). It is the seam the tests
  drive; `15-containerfile-parse.sh` pins the parsing rules against fixtures in under a
  second, and `00-release-gates.sh` diffs the parse against real podman's own `STEP` lines,
  which is the only check that can prove the two agree.
- **The labels are verified per step, not trusted.** podman echoes the instruction on each
  `STEP` line, so the launcher compares it with what it parsed and, on any disagreement,
  switches the labels off for the rest of the build and records why in `$BUILD_LOG`. A
  missing label is unhelpful; a wrong one is a lie. It never fails the build — the meter must
  not be able to stop an install — which is why the same disagreement is a hard failure in
  the release gate instead.
- **No heredocs and no `# escape=` in the Containerfile**, and no `\` followed by whitespace.
  The parse is line-based, so any of them would shift every label after it. `10-static.sh`
  forbids all three.

The download is step 1 rather than a preamble: podman resolves `FROM` by pulling and numbers
that step 1 itself. To have a bar during it — before podman has announced any total — the
launcher uses its own instruction count as a provisional denominator, and podman's number
overrides it at `STEP 1`.

A retry no longer prints anything. It used to print three lines of yellow prose per attempt,
which scrolled the meter up the screen and put a warning a student cannot act on in front of
a build that then succeeded. The marker says it in place, and the bar **holds at the step
that failed** while podman replays the cached steps ahead of it — that work is done and on
disk, so counting it again from zero would tell a student they had lost time they had not.

#### And under it, the last eight lines podman printed

The bar is honest and it is calm, and it is also **silent**: a bar, a count and a step name,
none of which change on a human timescale during the four minutes when apt, npm, Playwright and
Chromium are the ones doing the work. So the block ends in a dim, untitled box — eight rows of
whatever podman last said, refreshed three times a second. It is there for reassurance and for
interest. It is not the diagnosis: that is still `$BUILD_LOG` and the `tail -n 12` the STOP box
carries on failure.

**The animator tails the log; the reader does not feed it.** `tee` writes `$BUILD_LOG` before
`build_progress` reads the same stream, so `meter_tail_box` just runs `tail` on that file. The
alternative — a ring buffer inside `build_progress`'s awk — has to rewrite a state file on
*every* input line, because awk has no portable clock to throttle with (`systime()` is absent
from BSD awk) and going stale during a 90-second step is exactly the failure to avoid. It would
also need a sentinel against torn reads, and it could never learn a new width on `WINCH`.
Tailing the log costs two `exec`s per refresh and buys all three.

It also means **the box shows the base-image download chatter that the meter deliberately
hides**. `build_progress` collapses `Copying blob …` to a single note because podman emits a line
per layer per percentage; in the box those byte counts are the best thing on the screen, because
the download is the longest phase and the one with nothing else to look at.

Things worth knowing before changing any of it:

- **One process draws the block.** The animator owns the terminal at 10 Hz and overdraws anything
  else within 100 ms — the reason staff text goes to `$BUILD_NOTE` rather than to stdout. A
  second writer for the box would be that bug with a new name.
- **The body is printable ASCII only.** With no multibyte characters in it, awk's `length()` *is*
  the display width and `substr()` cannot slice a character in half, so none of `box()`'s
  `dw()`/`dsub()` arithmetic is needed in a renderer that runs three times a second. It costs a
  stray `✔` out of npm and it buys a box that seven third-party tools cannot break.
- **`box()` was not extended, deliberately.** It wraps rather than cuts and is as tall as its
  content; the live box cuts, is a height set by the terminal, and is redrawn in place. (`box()`
  used to be duplicated verbatim into `install-cs193v.sh`, with `20-messages.sh` asserting the
  copies matched. Since #221 there is one copy, drawn twice at two indents.)
  Both still emit every glyph from a `printf`, which is what `box:*-draws-the-box-in-one-place`
  checks — box art typed into a string anywhere else is the issue #21 bug growing back.
- **`box()` sanitises now too**, and that was a live bug rather than a tidy-up: it interpolates
  raw podman output through `err.build-failed`, and a colour sequence or a `\r` in those lines
  broke the right wall on every failure late enough to have one. ERRORS.md B19 has the detail.
  Both boxes strip the same two things for the same reason; only the live one is ASCII-only.
- **Exactly one kind of line is dropped**, and it is not podman's: anything starting `cs193v:`.
  `build_note_fold` appends those to the same log while the meter is still running, and they are
  addressed to staff — they report that the launcher's own parse of the Containerfile has drifted,
  which is neither something a student can act on nor something podman said. Blank lines get a row
  like anything else, so a row here and a line in `$BUILD_LOG` can still be counted against each
  other; the cost is that a line which was *only* a colour sequence now spends a row too.
- **Commit ids are deliberately NOT dropped.** They are 22 of the 134 lines of a warm build and
  keeping them costs half the window — eight rows reach back to `STEP 22` rather than `STEP 19`.
  That price was considered and paid: the box is a window onto what podman said, not an edited
  version of it, and a student reading a line out to staff has to be able to find that line in
  the log. `30-launcher-shim.sh :: tailbox:shows-podmans-*` pins both shapes podman prints them
  in, because a filter that came back would come back knowing only about the `--> ` one.
- **`build_image` clears `$BUILD_LOG` before starting the meter.** The log deliberately outlives
  the run that wrote it, so without that a student re-running `--build` after a failure would
  spend the first moment of the new build reading the end of the old one.
- **It shrinks before it goes.** `min(8, LINES - 8)` body rows, `min(BOX_W, COLS - 3)` wide, and
  no box at all below four rows or 44 columns — which is exactly the two-row block that shipped
  before it existed. The three-column margin rather than two is not arithmetic sloppiness: a box
  drawn to the last cell of a row leaves some terminals holding a pending wrap, and then the next
  frame's cursor move lands a row low and smears the block permanently.
- **Both endings erase it**, with the `ESC[J` that every frame already ends with. On success the
  block collapses past it to one line; on failure the same lines are about to appear inside the
  STOP box, wrapped rather than cut and with the rest of the log behind them. Two boxes saying
  nearly the same thing is worse than one.
- **It freezes for the last step.** Creating the container takes 10–60 s after `podman build` has
  returned, so the box sits on `COMMIT` / `Successfully tagged` while the caption says "Setting up
  the course container...". That reads as a build that is done, which it is, and it costs no
  ten-row collapse in the middle of the block.

The frame protocol changed to carry it, and the changes are the interesting part:

- **`METER_ROW` says where the cursor is**, and every frame steps up `METER_ROW - 1` rows to
  reach row 1. Still relative moves only: the block scrolls when it sits at the bottom of the
  screen, and absolute coordinates would keep pointing at where it used to be.
- **Every frame ends with `ESC[J`.** That is what makes the region self-healing — a resize that
  shrinks the box, or the box going away, would otherwise leave its old rows stranded below.
- **`meter_stop` waits for the animator instead of killing it.** The animator leaves the cursor
  on row 1 on its way out, which is the precondition for redrawing the closing frame. Killing it
  left the cursor wherever that frame had reached, and the `ESC[1A` that used to be there assumed
  the end of row 2 — a one-row error when it was wrong, survivable at two rows tall and an
  eleven-row one now.
- **A Ctrl-C parks the cursor below the block.** The EXIT trap kills the animator and then waits
  for it, so its `TERM` handler gets to run; without the wait the shell prompt wins the race and
  lands through the middle of the block.
- **`render_pty` had to learn `ESC[J`** or every new screen assertion would have passed
  vacuously, which is the same hazard `assert.sh` already records for `ESC[nA`. A replayer that
  drops it keeps every row the launcher just erased.

### One place that draws: `files/cs193v-ui.sh`

Colours, `box()`, `die()`, `celebrate()`, the arrow-key `menu()`, `msg()`, `run_timeout()`,
`meter_glyph()`, `run_step()` and `version_lt()` live in **one file**, and it is under `files/` so
that it is installed into the image as `/etc/cs193v/ui.sh`. The launcher sources it out of the
checkout; `setup-git` and any future `setup-*` source the installed copy, the way `cs193v-welcome`
already sources `/etc/cs193v/strings.sh`.

That arrangement arrived with `setup-git`, which needed a menu and a box inside the container and
would otherwise have been a third copy of both. What it replaced was one copy per script.

**Since #221 there is exactly one copy, and the installer is the third consumer.**
`install-cs193v.sh` is now a ~210-line bootstrap that finds `curl` or `wget`, fetches the course
tree, checks the pieces arrived and `exec`s one of two scripts inside it — and both of them source
this same file out of the tree they were handed. So `box()`, `menu()`, `die()`, `note()`,
`version_lt()`, `platform()`, `ensure_podman_path()`, the podman floors and the meter renderer
exist once. The checks that diffed the copies are retired, and what replaced them tests more: the
one renderer is drawn twice, at the launcher's indent and at the installer's, through the four
knobs described below.

**And there is a SECOND shared file, which is not this one: `install-utils.sh` (#217).** It holds
what the two installer halves share rather than what the course draws with — the package table,
and the three steps that need root. It is deliberately NOT under `files/`: everything there is
COPYied into the image and hashed into `cs193v.buildhash`, so a package name living there would
prompt every student to rebuild a container that has no reader for it. The split matters because
the Windows installer runs the bootstrap twice inside the CS193V WSL instance — `wsl-provision.sh`
as root, then `course-install.sh` as a student whose password is locked — and if the two could
disagree about what needs root, the second pass would meet a `sudo` prompt nobody can answer.
`10-static.sh`'s `rootsteps:*` gate is what keeps them from disagreeing.

**The bootstrap still sources nothing, and that is the point rather than a leftover.** It is the
file a student downloads and checks a SHA-256 against, so `10-static.sh` asserts it sources and
`eval`s nothing — the property that makes it readable in one sitting.

Four things to know before touching it:

- **`menu()` is NOT byte-identical in the installer, deliberately**, so it has a *behavioural*
  drift check rather than a diff: the installer's copy prints two columns deeper and shortens its
  hint, because it lives inside an indented step list. What must not drift is which keys work, so
  `25-installer.sh` compares the `case` block alone. A diff of the whole function would fail
  forever on presentation, and the only way to make it pass would be to change how the installer
  looks.
- **The launcher is no longer self-contained**, so it carries a guard: an unreadable `ui.sh` gets a
  plain `printf` refusal, because a launcher with no `box()` cannot draw the box that would report
  it. This is less of a change than it sounds — `MESSAGES` has always pointed into `.private/`, so
  the launcher could never print a word without that directory.
- **`cs193v.buildhash` covers it**, since it sits under `files/`. A purely host-side tweak to
  `box()` therefore prompts every student to rebuild. Mostly cached, but a prompt — batch it with a
  change that earns one, the same rule the `####>` markers follow.
- **`run_timeout` has two spinner modes now.** `RT_SPIN` covers a wait and clears its line on the
  way out; `RT_ROW` leaves the row on the screen with a `✓` or `✗` where the spinner was, which is
  what `run_step` is and what `setup-git`'s two lists of commands are made of. Same loop, same
  glyphs, different ending — rather than a second animator with its own frame rate to drift.
- **And two ways of waiting, which is #38.** A call with nothing to draw — every probe, so nearly
  every call — blocks in `read -t` on a pipe the command's wrapper holds open, and so returns the
  moment the status lands instead of on the next tick of a 10 Hz poll. A call with a label keeps
  that poll loop, because a spinner needs a frame clock and bash 3.2 cannot `read -t 0.1`; the
  branch doubles as the fallback if `mkfifo` ever fails, so the exact path is never load-bearing.
  Two things there are load-bearing and easy to undo by tidying: the wrapper closes the pipe for
  the command itself (`9>&-`), or a conmon that outlives podman holds it open and an EOF becomes a
  hang; and the wrapper publishes the command's *own* pid, because `$!` there names a subshell
  rather than the command, so the ceiling would otherwise disown a hung `podman info` instead of
  killing it. `12-run-timeout.sh` pins all of it, including a twenty-probe latency guard — the
  regression #38 fixed was invisible to every other assertion in the suite.

The build's two-row bar is **not** part of this and was deliberately not unified with `run_step`:
it has a progress fraction over a stream of step events, a background animator (its reader is
blocked in `awk` and cannot animate), a state file, a `WINCH` refit and an eight-row log tail.
Teaching it a "list of independent rows" mode is the trade already rejected for `box()` versus the
tail box — the requirements are the opposite ones.

#### The same block around the installer's slow steps (issue #219)

`meter_*` has a second consumer now. The installer raises the same block around the host package
manager, the podman `.pkg` on a Mac and `podman machine init` — the three steps that take minutes
and used to spend them filling the terminal with apt's `Get:` lines and podman's blob digests,
un-indented, in the middle of an otherwise two-space-indented step list.

**Nothing in `cs193v-ui.sh` had to change to carry it**, which is the useful thing to know before
adding a third consumer. `meter_draw` already draws spinner-only when the total is zero, a
non-empty `METER_LOG` is already the whole "is there a box?" switch, and the block's two-column
indent already matches the installer's `step()`. What the installer adds is a *reader*, beside
its callers, exactly as `build_progress` lives beside the launcher's.

**Which file that is, is decided by `root_step_packages` and not by this feature.** The wrapper
and the two package-manager readers are in `install-utils.sh`, because since #217 the privileged
steps live there so that the student pass and the WSL root pass cannot run different ones — and
the block goes round the package manager, which is one of them. So the Windows root pass gets
the same block for free. `machine_phases` stays in `course-install.sh` beside `setup_machine`,
which only a Mac reaches. Not `files/cs193v-ui.sh` for either: everything under `files/` is
hashed into `cs193v.buildhash`, so a host-side tweak there would prompt every student to rebuild
a container that has no reader for any of it.

Four things worth knowing before touching it:

- **It is a second reader, not a second writer.** The state file the animator reads still has one
  shell writer — `meter_label` — and `setup_phase` goes through it rather than reproducing
  `build_progress`'s awk `state()`. A reader that only has to notice one line shape per phase
  does not need awk: it sees a few hundred lines rather than a build's thousands, and verifies
  nothing against them. So the anchors are greppable `case` patterns, and the four-field record
  gained no author. That record still has no validation, which is filed rather than fixed.
- **The phases are a fixed list per call site, not a count discovered from the output.** apt names
  every package three times (`Get:`, `Unpacking `, `Setting up `), so a package-count bar either
  fills three times or stalls through two passes of three; and dnf's `n/N` grammar differs between
  dnf4 and dnf5, which would make it a per-Fedora-version parse whose failure mode is a *wrong
  number*. Four phases on Debian, two on Fedora — rpm exposes no unpack/configure split — and two
  each for the `.pkg` and the VM. **The bar counts phases COMPLETED**, so it is empty during the
  first and full only at the end, rather than reading 4/4 through the longest pass.
- **A dead anchor leaves the caption stale, never wrong**, and it has to stay that way round: a
  caption is side text, and the one thing it must not be able to do is stop an install. The
  everyday version is a warm apt cache, which prints no `Get:` line at all, so the bar steps twice
  at once.
- **Every refusal inside a block carries the log's tail**, because hiding the output is exactly
  what made `err.build-failed` a lie in ERRORS.md B17. `$SETUP_LOG` outlives the run and is named
  in the message, the way `$BUILD_LOG` is the artefact to ask a student for.

Two deliberate omissions. **`setup_machine`'s resize arm keeps its raw output**: `grow_machine_disk`
prints a `notes()` block in the middle of it, and the animator overdraws anything else within
100 ms. And **`curl` lost its `-s` for the `.pkg` download** rather than gaining a box with nothing
in it — measured, curl writes its progress meter to stderr even through a pipe, so `2>&1` puts a
percentage, a rate and an ETA in the one phase that has nothing else to look at.

#### The installer's own text catalogue

**There are three catalogues, one per consumer.** `messages.txt` is the launcher's,
`files/setup-git-messages.txt` is `setup-git`'s, and `course-install-messages.txt` is the
installer's. All three are the same `[[key]]`/`{{PLACEHOLDER}}` format read by the same `msg()`
out of `cs193v-ui.sh`, with `MESSAGES` naming which file. `10-static.sh` asserts no key is
defined in more than one of them: each script reads its own file, so a shared name is not wrong
at runtime, but it is wrong for anyone reading either one — and it made a test assert the wrong
prose once already.

**It is a real file now (#221), and that is new.** It could not be one for as long as the
installer was downloaded on its own, because `messages.txt` does not exist until the download
succeeds, which is well after most of those messages can print. Downloading FIRST removes that:
`course-install.sh` runs out of the tree it was fetched with, so its prose can sit beside it in
`course-install-messages.txt` and be read by the launcher's `msg()`. The near-copy of `msg()`
that used to be called `txt()` is gone with the heredoc.

Three things to know before re-tuning any of that text:

- **`MESSAGES` must be set before anything can refuse.** `course-install.sh` points it at the
  catalogue in its hand-over block, above the resolved-state block, because `msg()` with no
  readable file prints `(catalogue missing: …)` — and that would be what a student saw *instead
  of* every refusal in the script, the unsupported-OS one included.
- **A `#` at column 0 inside a catalogue is a note to staff and is never printed.** All three
  catalogues follow that rule. Much of what makes these messages right is the note explaining
  why they say what they say, and without the rule every note would have had to stay behind in
  the logic beside a call site that no longer holds the words. `20-messages.sh` skips those
  lines when it measures widths and when it collects placeholders, for the same reason.
- **`10-static.sh` keeps the arrangement honest**, and it needs to: this file's own banner
  claimed "the wording lives here, gathered in one place" for a long time while ~110 call sites
  disagreed with it. `text116:*` fails on a literal handed to `step`/`ok`/`skip`/`note`/`die`/
  `need`/`menu`, and on a `printf` carrying a sentence.

### Two people on one computer: `CS193V_INSTANCE`

By default every checkout on a machine shares the same container (`cs193v`), the same dev
image (`localhost/cs193v:local`) and the same volumes. Two people developing at once
therefore collide, and not cleanly: whoever ran `--rebuild` last owns the container the
other is about to shell into, and either one's `--rebuild --logout` deletes the other's logins.

Set `CS193V_INSTANCE` to give yourself an independent set of all of them:

```
export CS193V_INSTANCE=yourname
./cs193v --rebuild                # builds localhost/cs193v:local-yourname
./cs193v doctor                   # reports container cs193v-yourname
```

It suffixes the container name, the dev image tag and every volume name together —
partial suffixing would be worse than none, since `--rebuild --logout` would still cross
instances. `MOUNT_DST`, the workspace path and the `cs193v.dir` label are deliberately not
suffixed: those are already per-directory.

**Host ports are not namespaced by it, and no longer need to be.** Two instances used to compete
for the same 46 host ports whether or not anything was listening on them — overlap was total by
construction, and the documented workaround was to give each checkout its own band of them.
There is no band and no list: a host port is taken only when something inside that
instance's container is actually serving on it, so two instances collide only if they are both
running the same software on its default port at the same moment. The loser gets
`refused <port> busy`, reported per-port by `cs193v doctor` and by `cs193v-portwatch --show`.

**The test suite gets the same property for free**, and it is worth being precise about why,
because this was the sharper half of the problem. `free_unforwarded_ports()` needed a port that
was "not ours", and under a fixed list what *another* instance forwarded was uncomputable — it
depended on a config file this checkout could not see, so a port a colleague was carrying
answered from the host and came back 200 with nothing wrong here. Now a port another instance is
using is a port something is **listening** on, so one `ss` check covers it exactly. Test ports are
picked from what is free at that moment (`dyn_free_port`), and two suites running side by side
step over each other with nothing told to either.

`cs193v --dev-tunnel` is still how the suite tells *its own* tunnel from a colleague's — it prints
the control socket, pidfile, log and supervisor paths, all keyed by a hash of the course directory
and the instance. `count_forwards()` used to count any listener on the default ports, so with a
second checkout holding all 46 the container tier greenlit itself on somebody else's ssh process
and `70-sighup.sh` recorded "46 of 46" for a run that held none — the same shape as #34. It now
scans the process table for every live pid carrying our control socket on its command line
(`tunnel_record_pid`'s own recipe, `tunnel_kill_pid`'s own identity test) and counts only the
loopback sockets those pids hold.

**The process table and not the pidfile, which is the second half of that story** (issue #159).
Reading ownership out of `$FWD_PIDFILE` was the obvious thing and was wrong for one reason:
`tunnel_down`'s last statement is `rm -f "$TUNNEL_CTL" "$TUNNEL_PID"`, so *every* "the forwards
were released" assertion runs after the file its verdict depends on has been deleted. The lookup
then returned nothing, `fwd_owned_ports` returned before it ever called `do_listeners`, and
`no_forwards()` was unconditionally true — whatever master was still bound. Measured against a live
master holding `127.0.0.1:49954`: pidfile present → 1 forward, pidfile removed → 0 and
`wait_until 30 no_forwards` passing in 0 s with the port still in `do_listeners`. It answered the
same 0 for an empty pidfile, a dead pid and a reused pid: four ways to say "released" without
looking. Six assertions polled that predicate, and the one it was most read through —
`sighup:closing-the-window-releases-the-forwarded-ports` — was being used as the discriminator
between #140 and #150 while it was incapable of failing.

Two things follow that are easy to undo by accident:

- **`ps` needs `-ww` wherever an argv is matched, in the launcher as much as here.** procps
  truncates a *piped* `ps -o args=` to `$COLUMNS`, 80 by default, so a `TMPDIR` long enough to push
  the control socket past that column makes every master look like a stranger — 0 hits at
  `COLUMNS=80` against 3 with `-ww`, procps-ng 4.0.6. macOS BSD `ps` does not truncate at any
  width, which is why this is invisible from a Mac; and the launcher gets it wrong in the direction
  that matters, declining to kill a wedged master it can no longer identify.
- **`tunnel_owner_pid` still reads the pidfile, on purpose.** "Which master does the launcher think
  it owns" is the right question for anything that *signals* one — you may not kill a pid you only
  inferred — and the wrong question for a measurement taken after a teardown. The two are separate
  functions rather than one clever one.

**And its own containers from a colleague's** (issue #74). The live tier counts containers to
decide whether the launcher was idempotent and whether anything leaked, and it used to count
every container on the machine that was not named `cs193v-something`. A throwaway is exactly
that: `R()` and `50-image.sh` run `podman run --rm` with no `--name`, so podman picks one, and
a neighbour's throwaway was indistinguishable from ours. Seven assertions went red — and
intermittently, since a throwaway lives for seconds. Every `podman run` in the podman tiers now
carries `--label cs193v.test=$NAME` (`VT_RUN` in `tests/lib/assert.sh`), the counts ask podman
for that label, and `10-static.sh` fails if a future one is written without it. Volumes cannot
be labelled the same way — the launcher creates them implicitly with `-v name:path` — so the
stray-volume check compares against a snapshot taken when the suite started instead of sweeping
the whole machine.

**And its own images from a colleague's** (issue #199). The install tier's three host canaries
assert that a nested build left no image on the host, and they used to `cksum` the whole of
`podman images` — 66 rows across nine instances, on the machine this was measured on. A
colleague's `./cs193v --rebuild` landing inside the 575-second `fedora-e2e` window added one line
and reddened a case that behaved perfectly; the other two carry identical exposure and passed on
that run by timing alone, which is why all three moved rather than the one that was red. Images
have the attribution containers have and volumes do not: `fixture_build` already stamps
`cs193v.test=$NAME` on every fixture image, so a colleague's is placed by **label** rather than by
guessing how they spell their instance — and that is the half a tag test cannot do, because a
stray tag of *ours* that merely looks like `local-dev3-nested` carries no such label and stays.
Dev images carry `cs193v.buildhash` and no test label, so they are placed by exact tag and not by
prefix: `local-htiek` and `local-htiek-dev3` are both real instances here. `host_image_rows` and
`host_volume_rows` in `tests/lib/assert.sh` do the placing, `assert_host_state` in
`tests/lib/sandbox.sh` does the comparing, and it compares with `comm` rather than a cksum so the
failure names the image. Reading `expected: 342996219 3208` off #199 meant reconstructing the byte
count from candidate lines one at a time.

Because every rule in those filters *drops* rows, one that dropped them all would leave both
snapshots empty and the canaries passing forever — so the filters are unit-tested against
synthetic rows in `14-test-harness.sh`, both arms, in the tier that needs no podman and no second
developer. That turns #199 from a race between two people into a fixture, the same move the
container half made. Three limits are deliberate and worth not re-deriving. An untagged row that
*vanished* is not reported, since that is precisely what `podman image prune` removes and anyone
on this machine can run it; one that vanished under a tag still is, and an overwrite fails either
way because the ID is part of the row and a new one arrives as an addition. A colleague *editing*
a `FROM` pin mid-window still reddens it: a digest-pinned pull records no tag, so keeping
`repo:<none>` rows is what catches a base image pulled onto the host, and the price is that a
recipe edit next door looks the same. And `nest:host-subuid-untouched` now skips where
`/etc/subuid` does not exist — on macOS it read nothing, compared two empty strings, and reported
PASS on every run.

The instrument is checked before anything is read through it: `live:a-neighbours-throwaway-is-not-
counted` starts decoy containers with a *colleague's* label and an unrelated one, asserts the count
ignores both, and then starts one with *our* label and asserts it is counted. That turns #74 into a
fixture rather than a race between two developers — nothing in this file needs a second checkout to
be present to go red — and the second half is what stops the fix from passing by having quietly
stopped counting, which would throw away the leak detection the check exists for.

**And three more of the same shape, found while auditing for it.** The rule they all break is one
rule: *an assertion's verdict may not depend on another checkout's activity.*

- The §2.7 two-copies group copied the repo to a literal `/tmp/vt-copy`, and `restore()` deleted
  the same path. Two live tiers destroyed each other's copy both ways round: a colleague's `rm -rf`
  between our `cp` and our launcher call makes `live:second-copy-is-refused` answer 127, and their
  copy still being there makes `cp -a` **nest** ours inside it, so the launcher we then run is
  theirs. It goes under `$TMP` now, this run's own `mktemp -d`. Note what the assertion does *not*
  do: checking "we did not delete a foreign `/tmp/vt-copy`" needs a fixture at that shared path, and
  then our verdict depends on whether a colleague is mid-group — the rule again, one layer out. So
  it asserts where the copy lives instead.
- `12-run-timeout.sh` proved the timeout kills its command by hunting `pgrep -f '^sleep 30$'` and
  then `pkill -9`-ing it. Machine-wide, and `sleep 30` is what *every* run of that file spawns — so
  it reported a survivor that was never ours and then killed a colleague's live command, failing two
  assertions in *their* run. It does not even need a second developer: `60-container.sh` backgrounds
  ~63 of them inside a container to reach `--pids-limit`, a rootless container's processes are
  ordinary host processes, and that suite runs in the other lane of the same run. `exec -a vt-nap-$$`
  renames argv[0] without adding a process, so what the ceiling has to kill is unchanged.
- `00-release-gates.sh` found the build log with `ls -t "$TMPDIR"/cs193v-build-*.log | head -1` —
  newest on the *machine*. The launcher keys that name on `TUNNEL_ID` precisely so two instances do
  not overwrite each other's, and the glob threw it away, so a colleague's `--rebuild` finishing last
  handed the gate their build to diff against our Containerfile. `--dev-tunnel` prints a `buildlog`
  row now and `fwd_init` reads it, for the reason the port list is derived rather than written out.

One thing this suite now hands back that it used to keep: the off-box proxy check asks our own ssh
master for `-L 127.0.0.1:$OFFBOX_PORT:...`, which binds locally the moment it is asked. Without a
`-O cancel` that held a port chosen precisely *because* nobody had reserved it, until the tunnel
came down.

Audited and deliberately left alone, so it is not re-derived: `free_unforwarded_ports` starts every
instance at the same pool head, but its `ss -ltn` filter already skips anything bound, the container
tier's uses bind *inside* the container, and the one real host bind was the `-O cancel` above — what
is left is a seconds-wide TOCTOU with nothing measured behind it. `65-tmux.sh`'s
`/tmp/cs193v-tmux-tests`, `70-sighup.sh`'s `/tmp/s.log` and `90-setup-git-github.sh`'s throwaway
`HOME` are all *inside* `$NAME` and so already namespaced. The shim tier binds no host ports: its
real `ssh` has a `podman exec` ProxyCommand against fake podman and never connects, and `shim_new`
gives the launcher a `TMPDIR` under `$SHIM`.

One gotcha after `PLAYWRIGHT_VERSION` is bumped: the browser lives in the `cs193v-playwright`
volume, and podman seeds a volume from the image only while the volume is EMPTY. So a
rebuilt image does not refresh a volume you already have. Drop it first:

```
podman volume rm cs193v-$CS193V_INSTANCE-playwright
```

Nothing is lost — the image re-seeds it on the next create. A new student never hits this,
because their first container is also their first volume. Anyone who had one before the bump
does, and `playwright install chromium` or `--rebuild --logout` is their way out, which is why
the bump belongs between quarters.

The `cs193v-codex` volume has the opposite problem: it holds Codex's background server, which
follows OpenAI's latest release on its own and survives `--rebuild` (see "Codex's background
server" below). To test the Codex in the image rather than whatever that server updated itself to,
clear it first — `rm -rf ~/.codex/packages` inside the container, or drop the
volume, which also logs Codex out.

The test suite honours `CS193V_INSTANCE` too, so `run-tests.sh` exercises your instance
rather than a colleague's. With the variable unset, every name is byte-identical to what it
was before — a student never sets it.

## Cutting a release

Everything a student downloads is pinned to a tag and checked against a digest (#232, #299), so
the four numbers that describe a release — the version, the payload manifest, the stage-two digest
and the Windows installer's own digest — have to agree with each other and with what GitHub will
serve. `.private/release.sh` computes all four. Do not do it by hand; the first release was seeded
that way and it is the kind of task that works four times and then ships something nobody can
install.

They form a chain, and `release.sh` writes them in dependency order:

```
VERSION -> payload manifest -> .sh -> staged .sh blob -> .cmd -> staged .cmd blob -> .ps1
```

It stays acyclic only because none of the three published files is inside the tree the manifest
describes — `.gitattributes` export-ignores all of `.private` — so writing a digest into one of
them cannot change `PAYLOAD_SHA256` behind the script's back. `11-export.sh :: export:no-bootstrap`
is the test of that, and it had to be widened by hand when the `.ps1` arrived: its pattern matched
`.sh` and `.cmd` only, so the new file slipped through it silently.

```sh
.private/release.sh --patch          # or --minor, or --major
```

It refuses a dirty tree, an untracked or malformed `.private/VERSION`, a version that disagrees
with `REPO_TAG`, a tag that already exists, a carriage return in the bootstrap, a symlink or a
newline in what would ship, an implausibly small export set, and a machine with no working
hasher. **Every one of those runs before it writes anything**, which is why it has no `--dry-run`.
Then it writes `.private/VERSION`, the tag and payload digest into `install-cs193v.sh`, the tag
and stage-two digest into `install-cs193v-windows.cmd`, and the tag and the `.cmd`'s own digest
into `install-cs193v.ps1`, and stops. It also refuses a byte-order mark or a non-ASCII byte in
the `.ps1`, and a missing one — that last because without it the run would die at the final
rewrite, *after* three files had already been changed, which is the half-cut release
`assert_unwritten` exists to catch.

It prints the rest as commands, and the order matters:

1. `git commit -a` and `git tag release-X.Y.Z`.
2. `git push origin main <tag>` — **straight to `main`.** This repository rebase-merges pull
   requests, so a tag created on a branch names a commit that never appears on `main`; the release
   commit is the one place that is worth avoiding.
3. `.private/tests/run-tests.sh --release`. **Not optional.** It is the only thing that checks the
   two digests against what GitHub actually serves: it fetches the archive at the tag, runs the
   bootstrap's own `--dev-manifest-hash` over it, and compares. Run it *after* the push — before,
   every gate that depends on publication takes a named skip telling you to push the tag first.
4. Upload the `.sh` and the `.cmd` to the course website under their versioned names, with the
   digests `release.sh` printed beside them — **and overwrite `install-cs193v.ps1` at the stable
   address students paste.** That last one has no version in its name and no digest beside it,
   so nothing anywhere will tell you it is stale: forget it and every new Windows student
   silently installs the previous release, which is not a broken install, just an old one.

**The tension worth knowing about:** #232's own issue recommends branch protection with required
review on `main`, and step 2 pushes there directly. Today one person pushes, so it does not bite.
When a second person can, the answer is either an exemption for whoever cuts releases or a
`release` branch — `git branch release <tag>` costs nothing later, and unwinding a branch that has
accumulated divergence is painful.

## Shipping a fix mid-quarter

1. Edit the `Containerfile` (or anything under `files/`); commit and push to `main`. Then **cut a
   release** — see "Cutting a release" below — and tell students to re-run the installer.
2. Students run `./cs193v --rebuild`, which sees the moved recipe and builds. Anyone who
   doesn't gets prompted on their next launch.

**Step 1 grew a release with #232, and step 2 did not change at all.** Before the pin, pushing to
`main` was the whole of shipping: the bootstrap fetched `refs/heads/main`, so the next student to
re-run the installer got the fix whether or not anyone told them. Under a pinned tag a push
reaches nobody — a student's tree only moves when they re-run the installer, and re-running a
stale copy re-installs the same frozen tree. That is why the release step is not optional and why
`check_release` exists: it is the only thing that tells a student their copy is behind, and it
tells them over the network or not at all.

Once a student has re-run, step 2 works exactly as documented: the tree moved, so `build_hash`
differs, so the rebuild prompt appears.

**What makes step 2 work is `cs193v.buildhash`.** The launcher hashes the Containerfile
plus every file under `files/` and bakes it into the image as a label at build time; on
each launch it compares that label against the files on disk and offers a rebuild when
they differ. This is the replacement for the digest pin, and it is not merely an
equivalent — the image ID could not do this job. podman mints a new image ID on every
build, including a rebuild of byte-identical input, so an image ID says "rebuilt", not
"out of date". The recipe only moves when staff move it.

Two properties worth knowing:

* **A new version is cheap for students — but only because of where the `ARG` sits.**
  Measured when Claude Code came from npm: a new one cost **89 s and 95 MB**, with podman's cache
  holding through the vercel layer and only the last ten steps re-running. Since #611 it is 18 s and
  142 MB on an arm64 Mac, and most rebuilds pay it, because Claude Code releases several times a
  week. A new Codex re-runs both, and a new cf all three.

  That is a fix, not a property that came for free. With the version `ARG`s declared in a
  block at the top of the Containerfile — the obvious, tidy arrangement — the same bump
  cost **250 s and 726 MB, re-running 18 of 23 steps**, i.e. nothing at all was saved.
  buildah folds every in-scope build arg into each step's cache key, so a top-level `ARG`
  invalidates everything after it and the layer ordering never gets a chance to help. Each
  version `ARG` is therefore declared immediately above the layer that uses it. **Moving one
  back to the top would silently cost every student a full rebuild for a one-line bump**,
  and no test would fail.
* **An unlabelled image never nags.** An image built before the label existed has none,
  and the check treats unknown as "don't prompt" — the same rule the confighash check
  follows. It self-corrects on the first rebuild.

Rollback is `git revert` on the Containerfile. There is no dated-tag safety net any more:
`git` is the only history, so a bad pin is recoverable only by reverting the commit. A bad Codex,
Claude Code or cf release has no rollback here: the image takes the latest, and upstream's next one fixes it.

## Before students arrive

**Before each quarter** (#611). Codex, Claude Code, cf and Node move without anybody bumping them, so
nothing else prompts these:

1. Bump `PLAYWRIGHT_VERSION`, and drop your own browser volume (the gotcha above).
2. `./cs193v --rebuild --no-cache`. A plain `--rebuild` of an unmoved recipe keeps the old versions.
3. `run-tests.sh --tier image -k 50-image`. Its `codex doctor` and `claude doctor` checks are what
   notice a setting that upstream renamed or retired.
4. By hand, from `tests/MANUAL.md`: "Claude Code updates itself", "Codex's approval reviewer",
   "Codex's background server", §8.1's `codex login`, §A.11's question for codex, and §7.11's wheel
   and copy rows. Ask in the interactive `codex` too, because `codex exec` never touches the
   background server.

**§A is now a test suite.** Run it rather than pasting shell:

```
.private/tests/run-tests.sh                  # the default tiers: not release, github or windows
.private/tests/run-tests.sh --tier static    # no podman or image needed — milliseconds
.private/tests/run-tests.sh --release        # the publishing checks; green as of 2026-09-03
CS193V_GH_TEST_TOKEN=github_pat_... \
  .private/tests/run-tests.sh --tier github  # setup-git against the real GitHub; skips without
.private/tests/run-tests.sh --list           # what exists, and in which tier
```

`--tier` and `-k` both take a comma-separated list, and **repeating either adds to it** rather
than replacing it (#256): `--tier static --tier unit` is `--tier static,unit`, and `-k a -k b`
runs the suites matching either. Every tier flag adds; narrowing is `-k`'s job. A tier no suite
declares is refused, and so is a flag with nothing after it — until #256 all three of those
cases silently ran something other than what was asked for, and reported it as green. Both the
banner and the summary print how many suites ran and in which tiers, because the thing that
goes wrong here is never a wrong answer, it is **a narrower measurement wearing a wide
command's clothes**.

**The suite runs from a checkout whose path holds any printable character** (#436): a space, a
`'`, brackets, a colon, `é`. Newline and tab are not supported. Until #436 a single space made
`run-tests.sh` run nothing and a third of `10-static.sh` fail. Three things keep it true: fixtures
that stand in for a checkout live under `HOSTILE_NAME` (`lib/assert.sh`), every path in a command
string handed to a pty is quoted with `sh_quote` (`lib/portable.sh`), and `10-static.sh` runs an
SC2086 pass that fails on an unquoted expansion. **The launcher is held to the same standard**
(#530, #531, #532, #534): it never hands its own path to a parser that would reinterpret it. awk
reads the Containerfile's path from `ENVIRON`, each `--mount` quotes its `src=` for podman's CSV
reader, the build runs from a copy under `TMPDIR`, and the tunnel's ssh is started inside `.config`
and given bare file names. `30-launcher-shim.sh` drives all four from a copy under `HOSTILE_NAME`.
The one name it still cannot take is a course folder whose own name ends in a newline.

**Bringing the container up on a new platform is one command** (#160):

```
.private/tests/run-tests.sh --everything-but-github
```

Every tier the suites declare except `github`, which is the only one that writes to somebody's
GitHub account. It runs `./cs193v --rebuild` first, because the image, container and live tiers
hard-fail without one, and it sets the five cost gates those tiers otherwise skip —
`CS193V_INSTALL_NESTED`, `CS193V_INSTALL_NESTED_BUILD`, `CS193V_MINPODMAN_BUILD`,
`CS193V_RELEASE_BUILD` and `CS193V_DESTRUCTIVE`. **Budget about 15 GB and a long wall clock,
and expect to be logged out of claude, codex, gh, vercel and cf**: the last of those
gates is what unskips the `--rebuild --logout` test, which deletes the volumes those logins live
in. It says all of this on screen before it starts. Set `CS193V_INSTANCE` first or it is the
*shared* volumes it deletes.

**`--tier` no longer narrows it.** Every tier flag adds (#256), so
`--everything-but-github --tier static` is the whole destructive run and not a cheap corner of
it — and `--everything-but-github --tier github` runs the github tier too, since the flag can
decline to *add* that tier but cannot *remove* one you named yourself. `CS193V_GH_TEST_TOKEN`
is still deliberately not among the gates it sets, so the real github suite skips itself. To
run one suite with these gates, use `-k`: it still narrows, and a selection that lands entirely
in the cheap lane still pays no build.

**On a Mac, install the dependencies once first:**

```
brew install coreutils shellcheck
```

`coreutils` is not optional there: macOS ships no `timeout(1)` at all, and its `stat` has no GNU
`-c`. The suite refuses to run rather than failing obscurely if anything is missing — the
preflight names what is absent and the command that fixes it, and exits **78** (#124).

**The full list lives in `PT_REGISTRY` (`tests/lib/portable.sh`) and is not repeated here.** This
sentence used to enumerate it, and was wrong at every one of its edits — it still said "podman,
python3 and shellcheck" two rows after `curl` and `git` had joined, in the very commit that added
one of them. The registry is the list, the preflight prints it with a fix per row, and everything
above is only what a Mac has to `brew install` to satisfy it.

The suite is bash 3.2-compatible so it runs on a Mac. Note `python3` needs no particular version:
macOS's own 3.9 is fine, and installing a newer one would shadow the interpreter the *product*
under test uses.

Two tiers cannot run on Apple Silicon and skip themselves rather than failing: `--tier windows`
(wine cannot execute on aarch64) and the Arch fixture inside the install tier (Arch publishes no
arm64 image). Both are covered on any x86_64 host. Then work through **`.private/tests/MANUAL.md`** (what genuinely needs a human or another
platform) and read **`.private/ERRORS.md`** (what the first pass found, and what is still open).

`VERIFICATION.md` keeps the prose, because the reasoning per check is worth having — but ten
of its checks did not work as written and are corrected there and in the suite.

The reason this matters more than usual: **podman was never executed while this was
designed** (it wasn't installed in the authoring environment). Every runtime claim was
derived from source and issue trackers — and the very first runtime step turned out to be
broken, so the image had never built at all. See `ERRORS.md` A1.

§5 lists the questions research could not settle. **Answered on native Linux** (details and
measurements in `ERRORS.md` §D):

- does closing a terminal window kill a foreground server? — **It does now, because issue #41
  made it.** The measurement was **No**: all five shapes survived and stayed reachable, exactly
  as conmon's source suggested. That answer stands as a fact about podman and is still recorded
  (`ERRORS.md` D1, `sighup:tab-matrix-*`), but it is no longer the behaviour a student sees. #41
  judged "closing the window provably does nothing" to be the wrong default, so the launcher
  traps SIGHUP and stops the container. The measurement is now the *reason the host has to do
  it*: nothing inside the container can detect a closed window, since the client never dies.
- does `systemd=true` in WSL deliver cgroup delegation? — **still open**, but on native
  Linux the controllers really do reach uid 1000: `limits:pids-limit-actually-stops-forking`
  shows podman applying `--pids-limit 64` to a disposable container *and the kernel enforcing
  it*, and `limits:pids-controller-is-delegated` records `YES`. On a host that delegates no
  `pids` controller — GitHub-hosted runners are the case that matters, since they run no
  `systemd --user` — that record says `NO` and the assertion skips rather than reddening: a red
  you can only clear by reconfiguring the machine is not a test of this code. Until #184 the
  assertion cited here was `limits:pids-limit-is-enforced`, which passed either way.
- does host-side `inotify` fire? — **Yes on Linux**, as predicted. Expect not on macOS/WSL.
- is a loopback-bound server reachable from the host? — **Yes now, and that is the point.**
  It used to be No, which was the course's central ports lesson and the reason for
  `--host 0.0.0.0`. The launcher forwards into the container's own loopback over ssh, so a
  `127.0.0.1`-bound server is reached and a `0.0.0.0`-bound one still works. A port nothing is
  listening on inside is still refused. `::1`-only, other `127.x` addresses and eth0-only are
  the addresses left out.
- how much does the tunnel cost? — **latency, nothing** (12.1 ms per connection vs 12.6 ms
  for a published port), **throughput, about 8×** (322 MB/s vs pasta's 2.53 GB/s, so a 5 MB
  bundle costs ~15 ms). One ssh process carries every forward, however many there are, which is
  why a new connection costs a channel rather than a 158 ms `podman exec`.
- does `podman start` really ignore new flags? — **Yes**, so the `cs193v.confighash`
  machinery is load-bearing rather than defensive.
- how much of a launch was the launcher waiting for itself? — **about a third of it**, and #38
  took it back. Two poll loops, both waiting for something that could have told us: `run_timeout`
  asked `kill -0` every 100 ms about **its own child**, and `tunnel_start` slept a flat 0.5 s
  between `ssh -O check` probes. Measured, before → after: a bare launch against the fake podman
  **3.55 s → 2.16 s** (14 podman calls, so ~100 ms of nothing each); `doctor` against real podman
  **4.04 s → 3.10 s**; tunnel bring-up against a real container **0.55 s → 0.086 s**.
  **`ssh -f` was rejected here and that decision is reversed.** The reason recorded against it was
  real — `-f` forks, so `$!` is a process that has already exited, and a pidfile holding a dead
  number would make `--reset-tunnel` silently decline to kill a wedged master while `doctor`
  reported it up. What it missed is that the pid need not come from `$!`: `ssh -O check` prints
  `Master running (pid=N)`, and the launcher already runs one on the next line. `-f` is also the
  more honest test — it returns after authentication *and* after forwarding is set up, whereas
  `-O check` answering proves only that the mux socket is listening, so the busy-ports report used
  to run while the 46 binds might still be in flight. This is the one wait in the launcher that
  could not simply be polled faster: the probe is a whole `ssh` process, not a builtin.

Still needing other hardware: libkrun vs applehv on Apple Silicon, Podman 5.8 end to end on a
physical Intel Mac (podman 6 cannot run there at all — see "Intel Macs get Podman 5.8, not 6"),
and WSL's `--name` support.

### The launcher repairs its own PATH, and four ways of doing it that were rejected (issue #121)

A macOS student's installer finished, said so, told them to run `./cs193v` in that window, and
that command reported podman was not installed. The mechanism is in `ERRORS.md` B20; the short
form is that the `.pkg` announces `/opt/podman/bin` only in `/etc/paths.d`, which nothing reads
but `path_helper`, which runs from `/etc/zprofile` — at **login**. So the window that ran the
installer never sees it, and neither does any non-login shell, which is why "open a new terminal"
helps some students and not others.

`ensure_podman_path` is the fix. It lives in `files/cs193v-ui.sh`, which both `cs193v` and
`course-install.sh` source — it was duplicated verbatim into the installer until #221, and
`10-static.sh` asserted the installer had a copy of its own so a launcher-only fix could not
pass. That assertion is retired: there is nothing left to have two of.

The four obvious alternatives, each rejected for a reason worth keeping:

- *Have the installer fix the shell it was run from.* *Impossible*, not merely awkward: a child
  process cannot write into its parent's environment. `install_podman` already exported the
  directory for itself — which is why every step after it passed, up to and including
  `smoke_test` running `cs193v doctor` — and that export dies with the script. This is the whole
  reason the repair has to live in the launcher.
- *Write to the student's `~/.zprofile`.* This is what podman's own postinstall used to do, for
  bash, zsh and fish, and containers/podman#15831 is the bug it caused: it checked whether each
  file existed first, so on a fresh Mac it did nothing at all. PR #15854 deleted it in favour of
  `/etc/paths.d`. Adopting a design upstream removed, in a project whose contract is that it
  changes nothing without asking, to fix a window it *still* would not fix, is three bad trades.
- *Resolve podman into a `$PODMAN` variable instead of exporting PATH.* Rejected on call sites,
  not on taste. `ensure_tunnel` builds `-o ProxyCommand=podman exec -i $NAME ...`, a string ssh
  hands to its own `/bin/sh` child; `podman build`, `podman exec` and the supervisor's
  `podman exec` are bare calls in four more places. A variable would have to be threaded into a
  string ssh parses and into processes we do not start. An exported PATH reaches all of them by
  inheritance and leaves nothing to remember at the next call site added.
- *Hardcode a candidate directory list* — `/opt/podman/bin`, `/opt/homebrew/bin`,
  `/usr/local/bin`. This was the first design and it is the one to argue against hardest,
  because it looks simpler than what replaced it. It guesses; it needs re-checking whenever
  `PODMAN_MACOS_*_VERSION` moves; and it puts a maintenance obligation in a file nobody edits for
  years. Asking `pkgutil` where the receipt says the payload went is the same three forks and
  needs no list, so a future `.pkg` that relocates is still found. What survived from that
  design is the *identifier* — one constant, which the `.pkg` declares in its own `PackageInfo`.

Two smaller decisions, both asserted rather than commented:

- **The macOS gate is inside the function, not at the call sites.** One guarantee rather than two
  chances to get it wrong, and it can be spelled identically in both copies: the two scripts'
  `platform()` differ in the unsupported-OS arm (the installer dies, the launcher prints
  `other`) but agree on Darwin, which is what keeps the byte-identical diff possible.
- **Two callers, and `10-static.sh` counts them.** #121 *was* one prober with no repair; the
  shape that brings it back is a third prober added later by someone who did not know to repair
  first. `probe:exactly-two-callers` is the tripwire.

### A stopped VM is started, not refused — and why that is harder than it looks (issue #495)

Every Mac restart leaves podman's VM stopped, and nothing starts it again, so the first launch after
one used to end in `err.podman-unreachable`. Students read that as "broken, ask staff", not least
because the last thing on screen was podman's own advice, `podman machine init` included. Now
`preflight` starts the VM itself — "Starting the podman VM..." on one spinner line — and refuses only
when there is something the student has to do. The measurements are `ERRORS.md` D17.

**The difficulty is the process group, not the command.** podman launches krunkit and gvproxy without
detaching them, so a `podman machine start` run by the launcher leaves the VM in the launcher's group —
the one that owns the terminal for the whole session. Closing the window, which is how a session ends,
and Ctrl-C both kill it there, and krunkit has no handlers, so each is a power cut with XFS log recovery
on the next boot. `machine_start_detached` in `files/cs193v-ui.sh` is the answer: `set -m` gives the
start a process group of its own, `nohup` leaves the VM ignoring SIGHUP, `</dev/null` keeps podman 6
from asking a question, every fd above 2 is closed because Go passes inherited fds straight through to
a process that lives for days — all of them, read off `/dev/fd`, because bash 3.2's saved copies of
the fds a function call's redirections touch sit at numbers no script names — and it starts from `/`
because the VM keeps the directory it started in, and a drive holding one will not eject (#573). The
fork runs with bash's own stderr on `/dev/null`, as main's `RT_DETACH` bracket does, so bash 3.2's
occasional `child setpgid` complaint never reaches the installer's on-screen log. Each piece was
measured alone first; its comment says what each one did.

**The recovery's shape** (`machine_recover` in `cs193v`), decided with Keith:

- One 60 s deadline for the whole of it, every step clipped to what is left; a 20 s update line. A
  start measured 10–13 s; a launch queued behind another window's start needs about twice that. The
  deadline is time, not spinner ticks: counted in ticks it ran to 66 s on a loaded machine.
- A Ctrl-C during the wait ends the wait too. Its loop is run_timeout's command, a `&` subshell that a
  shell without job control hands SIGINT ignored, so the launcher's exit kills what preflight still
  has in flight (`launcher_exit`, #449's `rt_kill_inflight`), and the loop itself stops once the
  launcher has gone — the one cover for a Ctrl-\ or a force-quit, which run no EXIT trap.
- A refusal after our start or a wait quotes what podman said last, not the `info` that failed
  before the start.
- A start that somebody else is making — another window, Podman Desktop — is waited for under its own
  line, "Waiting for the podman VM to finish starting...", because "Starting" would be false.
- A hang (rc 124) is the slept Mac and goes straight to `err.podman-hangs`; nothing is asked of the
  machine on top of a 20 s hang.
- `--stop` and `--reset-tunnel` never start a VM: a stopped one holds no running container, so both are
  no-ops that say so. One that says `running` and does not answer gets the stop-then-start refusal at
  once, without the launch's wait.
- `err.podman-unreachable` now reaches only Linux, WSL, a podman pointed elsewhere and a Mac with no
  usable machine, so its instruction no longer gives Mac advice: podman's own words, then contact staff.
- `CONTAINER_HOST` / `CONTAINER_CONNECTION` set means podman is pointed somewhere else, while `podman
  machine` still means the default VM — so the machine is not touched.

**Considered and rejected, each for a measured reason:**

- *A plain `podman machine start`.* Dies with the window and with Ctrl-C, 3/3 each.
- *`nohup` alone.* Survives the close, dies on Ctrl-C, 3/3: it is still the launcher's group.
- *Running it under `run_timeout` as it stands.* An async list in a shell without job control is the
  launcher's group too; it died on Ctrl-C 3/3.
- *`perl -MPOSIX -e 'POSIX::setsid()…'`.* Works — a new session, no controlling terminal — and was the
  fallback had real Terminal.app counted the VM among a window's processes. It does not (D17), and
  `/usr/bin/perl` is a runtime Apple has called deprecated since Catalina. Kept in reserve for a
  terminal that hangs up more than its foreground group, which none measured does.
- *`python3 -c 'os.setsid()'`.* `/usr/bin/python3` is a Command Line Tools shim that pops an install
  dialog on a Mac without them. macOS has no `setsid(1)`.
- *`launchctl submit`.* A legacy subcommand that keeps its job alive, so it would re-run a `podman machine
  start` every time one exits. A LaunchAgent that starts the VM at login is a real option for later, but
  it is an installer change and shows students a "Background Items Added" notice.
- *Restarting a VM that says `running` and does not answer.* At the deadline the launcher cannot tell a
  stuck VM from another window's start that is still finishing, and stopping that would wreck it. So it
  refuses with the two commands and the student, who knows what else is open, runs them.

**How it is tested without a VM.** `31-machine-start.sh` drives the real launcher against
`lib/podman-fake`, whose `machine start` launches `lib/vm-fake.pl` under Go's exec rule — so the fake VM
inherits exactly the process group, dispositions and fds a real one would — through every mode: no VM,
somebody else's start, a running VM that does not answer, a VM that is not ours, a start that fails or
overruns, a slept Mac, and the verbs that must not start anything. Its I-section closes the window and
types Ctrl-C at the launcher in a pty, and runs the same shapes against a copy whose helper is the naive
start, which must die there — the positive controls. A real Terminal.app window and a real VM are checked
by hand, once (`tests/MANUAL.md`).

**The installer starts it the same way (#543).** Its first install used `podman machine init --now`,
which starts the VM inside the init, in the installer's own group, and the installer then holds the
terminal through the whole first `--rebuild`. It now inits, then calls the helper under a third caption,
"Starting the virtual machine...", and every other start in `course-install.sh` goes through the helper
too. `10-static.sh`'s `machine:no-bare-podman-machine-start` allows only the helper itself, and a
`--now` in `setup_machine` is red. `25-installer.sh`'s `vmsurvives:*` types Ctrl-C and closes the
window during the first build, with naive-start positive controls whose VM dies.

### doctor reports; it does not restart the VM (issue #494)

`cs193v doctor` is the report a student pastes to staff, and its clock row was the one place it acted:
on a skew it offered to restart the VM. That restart left the VM stopped whenever doctor's session
leader exited, because a bare `podman machine start` puts krunkit in the terminal's foreground group
and the leader's exit hangs that group up (`ERRORS.md` D18); and it ended any open session from inside
the report. So `check_clock` now prints the skew and `doctor.clock.fix` — `podman machine stop`, then
`./cs193v`, whose own start is detached — and asks nothing. Moving the restart onto
`machine_start_detached` was measured to fix the VM's death too, and was not chosen: it would keep a
repair inside a report, and the restart also stops the container, so the tunnel doctor then tried to
bring back always failed with a false "The container started" warning. `31-machine-start.sh`'s G8
runs doctor as the session leader against a skewed clock and counts zero `machine stop` and
`machine start` calls.


## Deliberately not here

So it isn't re-proposed: changing the terminal's background colour (Ptyxis, the Ubuntu 26.04
default, accepts `OSC 11`, reports success on query, and renders nothing — and macOS
Terminal.app ignores it, so it would be invisible on two of three platforms' default terminals
and undetectable on one); `--cap-drop` / `no-new-privileges`
(mutually exclusive with the sudo decision, and they would buy nothing since root owns
the tamper targets); a `serve` wrapper; ripgrep/fzf/bat/fd/delta; man pages;
terminal image viewers; egress filtering; `/etc/gitconfig`; a `cs193v install` verb;
`podman diff` tamper detection; `dig`/`nslookup` (bind9-dnsutils — `host` is what the
networking lecture uses, #358); ImageMagick (below).

**ImageMagick, and why not (#359).** Measured on 26.04, three things decided it:

- **It is in universe, and it is not being patched.** As of 2026-10-01 the archive carries only
  the release build, 7.1.2-18, while the main-archive image libraries it pulls in (libheif, libraw,
  libopenjp2, libtiff) have all had post-release updates. Upstream fixes decoder memory bugs at a
  steady clip, so every student's build would carry them for the quarter, and rebuilding fetches
  the same version.
- **Ubuntu's stock policy leaves the dangerous coders on.** It blocks URL fetches, `@file`
  indirection and oversized images, but not `text:` or `msl:`. With
  `libmagickcore-7.q16-10-extra` installed (without it, SVG does not load at all), an SVG whose
  `<image>` points at `text:/path` renders that file into the output, and one pointing at `msl:`
  runs an ImageMagick script that writes files. Both were demonstrated against a stand-in token.
  `<policy domain="coder" rights="none" pattern="{MSL,TEXT}" />` closes both and leaves ordinary
  SVG working. Denying `MVG` as well breaks SVG, because that is how ImageMagick renders it. But
  it is a denylist over ~200 coders, of which these are only the well-known two.
- **The Python half was never missing.** #359 assumed Pillow was installed, and it is not, by the
  rule that keeps every library out of the image. `pip3 install pillow` takes 2.4 s and 21 MB, and
  its wheel reads JPEG, WebP and AVIF.

What would reopen it: Ubuntu moving it to main or patching it in -updates, or a course need for
command-line image work that Pillow cannot meet. If it comes back, it comes with the `{MSL,TEXT}`
policy and a test that a crafted SVG cannot read a file.

**No longer on this list: a browser.** "puppeteer and Chrome" was rejected and that decision
is now reversed — the course's test harnesses are browser tests, so `npm test` needs one. It
is Playwright with a Chromium *headless shell*, not puppeteer with Chrome, and the difference
was not cosmetic: Chrome for Testing published no linux-arm64 build at the time, so the puppeteer
route downloaded an x86-64 binary onto an Apple Silicon machine and installed it happily
(puppeteer#7740), where Playwright shipped its own arm64 build. (It has used Chrome for Testing on
both since 1.63.) The image checks the ELF
`e_machine` of what it got and takes a screenshot at build time, so a wrong-architecture or
unlaunchable browser fails the build instead of the student.

`--shm-size` stays rejected, but the reason in `container.args` had to be rewritten: it used
to be "Chrome is not installed", and now the honest reason is that Playwright puts
`--disable-dev-shm-usage` in its own default chromium arguments.

**`--tmpfs` stays rejected for `/tmp`, and one directory under it is a tmpfs on purpose (#370).**
The port state the launcher publishes into the container lived on the writable layer, so a
container stopped and started again served the previous boot's answer: `cs193v-portwatch --show`
called ports reachable that nothing was carrying, and shortlink waited ten seconds on every
`$BROWSER` call for a port that would never appear. Only a starting watcher cleared it, and a launch
whose tunnel failed never started one. The directory is now `/tmp/cs193v-volatile`, mounted
`--tmpfs ...:mode=1777,size=1m`, so it begins every boot empty and nothing has to delete anything.

- **`mode=1777` is not optional.** Without it the directory is 1777 on the first boot and root-owned
  1755 from the second — podman copies the leftover mountpoint's mode into the new tmpfs. Measured
  identically on podman 4.9.3 (crun 1.14.1), 5.8.4 and 6.0.2 (crun 1.28). `--rebuild` boots the
  container once and stops it, so a student's first session is already the second boot, and the
  watcher's tick fifo lives in that directory: no port would be forwarded at all. `notmpcopyup`
  or a directory pre-created in the image also work, and buy nothing over the mode.
- **Deleting the file at boot was rejected twice.** In the entrypoint it races the launch: `podman
  start` returns once PID 1 is launched, not once it has run any particular line, so an `rm` there
  can land after the new watcher's first publish. In `cs193v-shell --claim`'s winning branch it is
  ordered, but covers launcher sessions only and is still a delete. A tmpfs has no step to order.
- **Renamed from `/tmp/cs193v`, and not to `/run/cs193v`.** The name is the only warning the next
  person to add a file gets that it will not survive a restart; its neighbours under `/tmp` do. And
  `/run` is on the writable layer in this container (only `/run/.containerenv` and `/run/secrets`
  are tmpfs), so the "`/run` is per-boot" convention would be half-true here.

`10-static.sh` allows exactly that one `--tmpfs` line and checks that shortlink and `doctor` name
no path under it at all — they read the file through the watcher, below; `80-launcher-live.sh`
restarts the container and checks that the previous boot's file is gone and the directory is still
writable.

**The port state file has one reader, and it accepts only what the writer writes (#406, #411,
#516).** `pw_state_parse` checks every value with the writer's own rules, plus the host's: a floor
always present, every `up` entry on `lo`, no port twice within a list, at most `PW_MAX` of each.
Each word is matched whole against its vocabulary; a substring match once took `busy v6lo` for one
reason. Then it renders the file again from what it read, with the writer's own `pw_state_text`, and
refuses it unless the two are byte for byte the same. That one comparison covers the shape: extra
fields, runs of tabs, blank lines, order, a missing, repeated or unknown line, the final newline. So
a shape has no message of its own, only the number of the first line that differs. It replaced a
check per defect, which is how the reader came to accept all of those while every case in its table
was green.

- **doctor and shortlink go through `cs193v-portwatch --state`**, which prints the file only if that
  reader accepts it: exit 0 and the file, 3 for an empty one (a tunnel coming up), 4 for none, 5
  and a reason on stderr for anything else. doctor shows one "unreadable" row for a 5 and nothing
  from the file. A reason that names a value quotes it as the host's gate does, `REASON: VALUE`
  through `printf %q`, cut to `PW_VALUE_MAX` bytes first: an escape in the file reaches that row as
  `\E`, and a CRLF file says `\r`. shortlink stops waiting at once, since a file the writer renamed into place will
  not mend. Neither validates the file itself any more, though each still reads the rows it needs
  out of what `--state` printed.
- **`18-portwatch-fuzz.sh` generates its near misses, and its publishes.** Files the real writer
  wrote are perturbed at every line by a fixed list of edits, and then by seeded random ones: bytes,
  and the format's own tokens (separators, vocabulary words joined on by a space or a comma, edge
  numbers). The reader is judged against an awk grammar that shares no code with it. Random
  publishes are judged against a second awk grammar, of the arguments the host sends, and whatever
  the writer takes must be a file the reader takes. Inputs of 65,535 entries are timed. The
  hand-written table it had could only confirm checks that already existed. `CS193V_FUZZ_SEED` and
  `CS193V_FUZZ_CASES` run other seeds, or more cases, by hand. The largest legal files, every port
  five digits and every reason the longest, are written whole and must be accepted too.

**The frame gate takes exactly what the watcher writes, too (#505).** `dynports_line` once capped a
record at 10 characters. `65535:loalt` is 11, so the first server on another 127.x address with a
five-digit port ended forwarding for the session. Its fuzzer generated such records in 101 of 800
cases and stayed green, because every property it had was a "must not", and a refusal broke none of
them. The per-field caps are gone. One rule, a line under `DYNPORTS_LINE_MAX`, which is also the
read's `-n`, replaces them, so a line the read could not take whole is refused before its tail is
parsed as a line of its own. A NUL byte is the exception: bash 3.2 cuts the read short at one, so
what follows it can come back as a line of its own. The comment above the wire format says why
that is still safe. The other rules are the watcher's own: records strictly ascending, and
`WARN too-many-listeners N` only between frames, with N over the cap and `BEGIN DYNPORTS_MAX` next.
That last rule makes the cap part of the protocol, because the launcher and the image can be
different versions, so `10-static.sh` pins the cap and the handshake's version as a pair.
`17-portparse-fuzz.sh` now drives every case, hand-built and generated, through `dynports_read`
and `dynports_line` as `sup_loop` does, and the gate counts bytes in any locale, as its grammar
does. Each generated case's outcome (the frames applied, the warnings, the line it died on) must match an
independent awk grammar of the watcher's output, and for a case built legal, what its generator
built. The real `pw_watch`, fed more listeners than its cap, must get its capped frame through.

**Every remediation the Windows installer used to offer, now rejected (issues #112 and #114).**
The original argument was about one command. `hypervisorlaunchtype Off` is the likeliest *fixable*
reason a Windows machine cannot start WSL2 — "disable VBS to gain FPS" guides leave it that way, as
do some third-party hypervisor installers — and one elevated command fixes it on the restart
`install-cs193v-windows.cmd` already asks for. It was rejected anyway, because a boot-configuration
change **can trigger a BitLocker recovery prompt at the next restart** (the TPM measures boot
configuration, and device encryption is on by default on a lot of Windows 11 hardware). A student
without their recovery key written down would be locked out of their own laptop by a course
installer, which is not a failure mode this project gets to have. So `:hypervisoroff` printed the
command and explained why it would not run it.

**The two Windows *features* were then enabled freely**, on the argument that `wsl --install -d`
runs the same `dism /enable-feature` for itself, so calling `wsl --install --no-distribution` first
took no authority the installer did not already have.

**Issue #114 retired all of it, and the reason is worth keeping.** Both decisions depended on
knowing *which* cause stopped a VM from starting, and the probe that decided read
`Win32_ComputerSystem.HypervisorPresent`. On a VirtualBox guest that reads **True** — VirtualBox
sets the hypervisor-present CPUID bit, so a hypervisor genuinely is present, just not one WSL2 can
build a VM with. The machine was waved through into 600 MB and then told its WSL was too old. Any
replacement property is another proxy with another blind spot, so `:enablevmp`, `:hypervisoroff`
and `:nohypervisor` collapsed into one refusal that hands over no commands.

**Then the replacement pre-flight was retired too, and that is the part to read before adding a
third.** #114's fix stopped asking Windows anything and *observed* instead: `wsl --import` a 1.5 KB
tarball of an empty directory, then ask whether it registered. On the #114 box that reached
`HCS_E_HYPERV_NOT_INSTALLED` in 209 ms, which looked like exactly the cheap pre-flight the problem
called for. **It was measured on a machine that could start a VM only after it shipped**, and it
answered *no* there too: `wsl --import` validates the rootfs at `RegisterDistro`, so an empty
directory is refused as `WSL_E_NOT_A_LINUX_DISTRO` on **every** machine on earth. Measured on a
VMware guest with nested virtualisation, WSL 2.7.12: the empty tarball is refused, a 2.3 MB
minimal rootfs imports in 2.05 s and registers. The gate reported "this computer cannot run a
virtual machine" to the entire class, and **both test tiers were green while it did** — 228 static
assertions and 188 under wine — because `fake-wsl.c`'s `--import` arm accepted any payload handed
to it. The reasoning in the code was inverted as well: it argued registration was a *weaker* claim
than extraction, when extraction is a precondition of registration.

**Two further repairs were considered and rejected**, both worth naming because they are the
obvious next moves:

- *Classify the import's error chain* — refuse on `CreateVm`/`HCS_E_HYPERV_NOT_INSTALLED`, proceed
  otherwise. Rejected because the negative arm keys on text no working machine can produce, so the
  only branch that matters would be verified against a string in our own fixture — #114's mistake
  exactly. It also inverts the burden: "proceed unless the failure is recognised" sends an
  *unrecognised* failure into the 600 MB download, which is #112.
- *Give the gate a payload WSL accepts* — synthesise a rootfs skeleton, or fetch Alpine's ~3 MB
  minirootfs (`wsl --list --online` has nothing smaller than ~270 MB, so the catalogue is no help).
  Rejected as a lot of machinery, plus a network fetch and a third-party CDN ahead of the gate, to
  answer a question reality answers for free thirty seconds later.

**So there is no pre-flight, and the diagnosis moved to the two sites that fail.** `wsl --install
-d` is not redirected, so a machine that cannot start a VM already has Microsoft's own message and
its `Wsl/InstallDistro/.../HCS_E_HYPERV_NOT_INSTALLED` chain on screen — naming the firmware and
the optional component, handing over `wsl.exe --install --no-distribution`, and linking
`aka.ms/enablevirtualization`. **#112 was never a missing observation; it was `:distrofailed`
printing a different cause over the top of a correct one**, opening with "this computer can run
virtual machines" on the authority of a pre-flight that was wrong. That sentence is gone. Both
`:distrofailed` and `:curlfailed` now ask `%VMFAILPROBE%` — does `wsl --status` say virtualisation
is unavailable? — and route to a shared `:novm` that explains nothing and points at the error
above it. Reading a message is safe there and would not be as a gate: both callers have already
failed, so a wrong answer costs a less specific refusal rather than a dead end. The remediation
comes back for free as WSL's own advice, which is what `:enablevmp` was for, with no probe to keep
in step.

Guardrails, since three of these decisions are now absences: `lib/cmdlint.sh`'s
`cmdlint_bcdedit_writes` holds the boot-configuration line;
`windows:hands-over-no-boot-configuration-command` holds the wider one;
`windows:asks-nothing-about-virtualisation-in-advance` bans the constructs both pre-flights used;
and `windows:diagnoses-virtualisation-only-after-the-create` pins the ordering that makes reading
wsl.exe's message sound. All four are in `25-installer.sh`, and the last two go red against
`2f14c85`. The BitLocker claim is still a MANUAL.md item and still unverified; it is no longer
load-bearing, since nothing offers the command either way.

**An unqualified program name, run out of `Downloads` (issue #125).** Double-clicking the
installer makes the download folder its working directory — and `cmd.exe` resolves an unqualified
program name against the current directory **before `%PATH%`**. Every external program it named was
unqualified: `reg`, `where`, `powershell` ×4, and `wsl.exe` ×12, the last including the handoff to
stage two. So a file called `wsl.exe` sitting in `Downloads` was what ran, and `Downloads` is the
likeliest place on the machine for an untrusted file to already be.

This paragraph used to say **"run as Administrator"**, because the installer's instructions were
"right-click and Run as administrator" and a planted program therefore ran elevated. It now refuses
an elevated run outright (see *Elevation identity*, below), so a planted program would run as the
student instead. That is a smaller consequence and an identical hole — the student's whole account,
their WSL environment, and the fetch that executes stage two — and an elevated path still exists,
since `:installwsl` asks for permission and starts a `cmd /c` with two program names in it. The
three layers below are what carry the property, and none of them was weakened.

Three layers now, and which one is the fix matters, because a reader who finds the second must not
conclude the first is redundant:

| Layer | What it closes | What it does not |
| --- | --- | --- |
| `%SYS32%\<name>` at every call site — **the fix** | current-directory and `%PATH%` planting, visibly, at each site | nothing else on its own |
| `set "NoDefaultCurrentDirectoryInExePath=1"` | what no linter can see: a name arriving through a variable, or a call site added before the suite next runs | `where.exe`'s own answer, DLL search, and anything ABOVE the line |
| `cd /d "%SystemRoot%"` | DLL planting — the only layer that does | executable resolution, which the first two already own |

Measured, because two of these behave differently than they look. On Windows 11 26200 a copy of
`csc.exe` in the working directory ran in preference to the one `%PATH%` names — but only with
`NoDefaultCurrentDirectoryInExePath` **unset**, and Git Bash and several dev shells set it to 1, so
the first attempt to reproduce the bug came back clean for that reason alone. And in a real `.cmd`,
cmd re-reads that variable **per command**: a call above the `set` is still exposed and one below
is not, so ordering is the whole contract. That is *not* true of `cmd /c "a & b"`, where the search
path is fixed once for the line — a measurement taken that way makes the line look inert, which is
how it first read here.

`Sysnative` is not optional. From the real `C:\Windows\SysWOW64\cmd.exe`,
`%SystemRoot%\System32\wsl.exe` is **missing** — WOW64 redirects System32 to SysWOW64, which has no
`wsl.exe` — while `%SystemRoot%\Sysnative\wsl.exe` is found, launches, and takes `cd /d`. Without
the `PROCESSOR_ARCHITEW6432` arm the fix would not be insecure, it would be broken on a 32-bit
host, which is a worse failure and a harder one to attribute. Qualification is otherwise
behaviour-preserving: on a current machine `System32\wsl.exe` is the OS component and is already
what a bare `wsl.exe` resolves to, while the MSI's `C:\Program Files\WSL\wsl.exe` is not on `PATH`
and the Store alias under `%LOCALAPPDATA%` sorts after System32 and is per-user.

Guardrails: `cmdlint_unqualified_programs` checks both the first word of every command and any
`*.exe` named inside the PowerShell strings `set` builds — where the first word is `set`, so
looking at first words is structurally blind;
`windows:the-system-directory-comes-from-the-system` stops `set "SYS32=."` satisfying it;
`windows:the-guard-precedes-every-external-call` holds the ordering; and the rule's redness is
demonstrated over all three routes rather than trusted. `27-installer-windows.sh`'s `win-hijack:*`
is the only case in the suite that asserts a security property by *executing*: it plants
`hostile.exe` in the download folder under every name the installer calls and asserts none of them
ran, paired with positive assertions because a count of zero is an absence and a harness that died
on line one produces the same zero.

**And the harness depended on the defect.** `lib/wine.sh` copied the fakes in beside the `.cmd` and
relied on being found first, its comment calling that "not optional" — so qualifying the calls
would have left `--tier windows` reporting green while executing none of the installer's decisions.
The fakes are baked into the prefix's own `system32` now, with the `WindowsPowerShell\v1.0`
directory wine does not provide. Being on disk there was still not enough: **wine prefers its
builtin `reg` and `net` over a real PE**, so the qualified `reg.exe` call ran wine's, answered
`Invalid system key`, and the tier read as "not Administrator" — 97 failures whose cause was
entirely in the fixture. `WINEDLLOVERRIDES` pins those names to native, and a build step reads
`argv.log` back so the next regression fails where the cause is legible. `fake-where.c` and its
`WhereNotFound` row are retired with the `where` call site: `where` searched the current directory
itself, so its *answer* stayed plantable even after the calls were qualified, and it was answering
a question about `%PATH%` that the installer no longer asks.

**Elevation identity: requiring Administrator installed the course into somebody else's account.**
The Windows installer's instructions were "right-click and Run as administrator", and its first act
was to refuse any run that was not elevated. A standard user **cannot be elevated as themselves**:
UAC asks for a different administrator's credentials, and the whole file then runs as *that*
account. `%APPDATA%`, `%LOCALAPPDATA%` and `HKCU` all follow the token, and WSL registers
distributions **per-user** — measured on Windows 11 26200, `HKLM`'s `Lxss` key holds only `MSI`,
`Plugins` and `DiskMounts`, while every distribution is an `HKCU` subkey with its VHD under that
user's `%LOCALAPPDATA%\wsl`.

Measured end to end on 2026-09-15 from a standard account authorised with a separate admin's
password: `%PROBE%` found the *admin's* `CS193V` and skipped creation, stage two provisioned the
*admin's* environment, the shortcut and icon landed in the *admin's* profile, `%PSDEL%` deleted the
*admin's* `wsl --install` entry, and the run **exited 0** telling the student to open an entry their
Start Menu did not have. `:shortcutfailed` cannot fire for it: nothing failed, the writes landed
somewhere else. The chain of custody — a fresh interactive logon for the admin at 20:22:38, writes
inside the admin's distro at 20:23:16 and 20:23:28, both files owned by `BUILTIN\Administrators` —
is in `25-installer.sh`'s elevation block.

**The fix is to refuse elevation outright, and two narrower shapes were rejected first:**

| Shape | Why not |
| --- | --- |
| Compare identities and continue when they match — token SID against the owner of the Explorer in its session | Works, and is strictly more machinery for a state that should not exist. Adds a WMI dependency, an RDP false-positive class, and a fail-open path, to permit a run that is never correct |
| Refuse an un-elevated run and tell the student to come back elevated | Three runs, two wasted, to reach a prompt the installer can raise itself — and for a standard user "come back elevated" *means* borrowing another account, which is the defect |

There is no run for which starting elevated is right: if WSL is installed the rest is per-user, and
if it is not, `:installwsl` asks for permission at the moment it needs it. So the identity of an
elevated run never has to be established. `:isadmin` refuses the class, `%PSELEV%` raises **one**
UAC prompt for a single child running `wsl --update & wsl --install --no-distribution`, and
`-Wait -PassThru` brings back the only thing that can cross an elevation boundary — an exit code.
`-Verb RunAs` lives in `Start-Process`'s `UseShellExecute` parameter set, which has no
`-NoNewWindow` and no `-RedirectStandard*`: the elevated process is created by the AppInfo service
rather than by the caller, so no console, handle or pipe is inherited and the child's *words* can
never come back. The parent re-probes instead.

Measured un-elevated before committing to any of it: `wsl --install -d Ubuntu-26.04 --name … --no-launch`
exits 0, writes one `HKCU` subkey and one `%LOCALAPPDATA%\wsl` directory, and leaves `HKLM`
byte-identical; `wsl --update` exits 0 in about a second with "already installed" and raises no
prompt. Had either needed elevation the whole shape would have been void.

Guardrails: `windows:an-elevated-run-is-refused` and
`windows:the-refusal-is-not-conditional` pin the branch and the absence of a second one;
`windows:the-elevated-arm-touches-nothing-per-user` parses the `:installwsl` span rather than
reading a list; `windows:the-child-updates-wsl` and its siblings pin that the single child carries
*both* commands joined by `&` and not `&&` — added after a by-hand mutation showed that deleting
`--update` from it reddened nothing. `27-installer-windows.sh`'s `win-isadmin:*` is the executing
half, and `fake-reg.c`'s default flipped to **not-elevated**, because the old default made all 184
executing assertions describe the one invocation students are now told not to use.

**What no tier can reach** is whether the *identity* is right on a real machine, since wine has no
elevation and no second profile. `MANUAL.md` §134.7 carries the two-account reproduction.

**WSL's own Start Menu entry is deleted, not prevented, and the distro keeps its name (#356).**
`wsl --install` writes a plain `CS193V` entry that opens a bare shell. The installer used to delete
it only at the end of a successful run, so a run that stopped part-way left it behind, and a
student opened it believing it was the environment. It is now deleted straight after the create
and again first thing on a re-run. Two other fixes were weighed and rejected:

- **Prevent it.** WSL's source (2.7.14 and master) has no flag and no `.wslconfig` or `wsl.conf`
  key for this. The only switch is `[shortcut] enabled = false` inside the image's
  `/etc/wsl-distribution.conf`. That file is Canonical's, inside a download WSL checks against a
  SHA-256, and WSL reads it once while registering, before `--install` returns. So preventing the
  entry means supplying our own image through `wsl --install --from-file`. The installer would
  then own a 600 MB download and its digest check, plus a Windows-side `tar.exe` rewrite of a Linux
  rootfs, which is untested for owners, capabilities and hard links. All of that to save an entry
  that now exists for about a second.
- **Rename the distro** (e.g. `cs193v-linux`), so the leftover looks less inviting. Every release
  so far used `CS193V`, and `%PROBE%` matches the name exactly. A student with an install would
  therefore get a second 600 MB environment, with their Start Menu entry pointed at the empty one.
  Any `cs193v-*` name also still sorts directly under *CS193V Development Environment* and still
  matches the "type CS193" search the sign-off suggests.

What would reopen it: the entry surviving the early delete on a real machine (`MANUAL.md`
§134.11). A WSL release that rewrites the shortcut after registration would reopen it too
(§134.8). The Windows Terminal profile `wsl --install` also writes was left alone on purpose.

**No longer on this list: the Windows installer knowing where it is (issue #275).** `%~dp0` was
banned outright, and the ban is now narrowed rather than kept. What it was protecting is worth
restating, because the narrowing is only safe while that stays true: `%HERE%` existed to find a
**sibling `install-cs193v.sh`** next to the `.cmd`, which meant stage two had two routes, and the
one that failed silently was a copy left over from an earlier quarter — an install that looks
finished and is not. #93 deleted that route; the ban outlived it as a keeper.

Relaunching *the same file* after a restart is not that route. So the `.cmd` reads `%~f0` once,
into `%SELF%`, and puts it in one registry value. `25-installer.sh` now pins the narrowness
instead of the ban — exactly one `%~` in the file, it is `%~f0` and not `%~dp0`, it is read before
the `cd /d "%SystemRoot%"` in the prologue, and the value it produces never appears in a command
that names `wsl.exe`. That last rule is the one doing the real work; the others make it hard to
get there by accident.

**Three relaunch mechanisms were weighed and two rejected.** The requirement is that a failed
resume costs a student one manual run and nothing more, because the installer already worked
without one:

- **A shortcut in the Startup folder** would have been free to test — `%PSLNK%`'s `CreateShortcut`
  arm and `wine_lnk_has` already exist, so it needed no new fake and no fixture rebuild, against
  the 3.46 GB one the registry arm cost. It was rejected anyway: the Startup folder fires at
  *every* logon until something removes it, and the removal would be ours to get right. A student
  who abandons the install, or deletes the download, gets a console window at every sign-in for
  the life of the machine.
- **A scheduled task** (`schtasks /sc ONLOGON /delay`) is the only one that can express "wait a
  minute first", which would have addressed the logon network race directly instead of with a
  retry loop. It carries the Startup folder's self-deletion burden *and* the registry arm's fake
  cost, adds `schtasks.exe` as a new external program, and its `/tr` quoting is the worst of the
  three.
- **`HKCU\...\RunOnce`, which is what shipped.** Windows deletes the value *before* running it, so
  the one-shot property comes from the OS rather than from our code: a malformed entry, or one
  naming a file that is gone, fires once and disappears. It must be HKCU — `HKLM`'s RunOnce runs
  only for members of the Administrators group and runs **elevated**, straight into `:isadmin`.

**#299 made this arrangement more robust without touching any of it.** The value names the `.cmd`
by absolute path, and under the hand gesture that path is in `Downloads`. The bootstrap writes it
to `%LOCALAPPDATA%\CS193V` instead — the folder setup already owns — and the resume mechanism is
unchanged: `%~f0` still reads a real absolute path and `%RESUMECMD%` is byte-for-byte what it was.

**Be precise about how much that is worth, because the tempting version of this claim is wrong.**
Measured on Windows 11 26200: `StorageSense\Parameters\StoragePolicy` has `01=1` (Storage Sense
on) and `04=1` (temp files), and **no value** for the Downloads cleanup, which defaults to Never.
So Storage Sense empties `%TEMP%` out of the box and does **not** empty `Downloads`. What is left
is a weaker but real hazard — an administrator can turn that cleanup on, and Downloads is a
folder students tidy by hand between a restart they were told to perform and the sign-in that
resumes setup. `%LOCALAPPDATA%` is somewhere neither happens.

**Six things were tried and rejected while building the one-liner (#299), each with a
measurement on Windows 11 26200 / PowerShell 5.1.26100.9444.**

- **Piping the `.cmd` into `cmd.exe`** — the direct translation of `curl | bash`, and it is a
  dead end rather than an awkward one. Measured with both `type f.cmd | cmd` and `cmd < f.cmd`:
  `@echo off` is ignored, the banner and prompt print, every line is echoed, **`goto` is
  silently ignored** (the line it should have skipped ran), and `call :label` fails outright
  with *Invalid attempt to call batch label outside of batch script*. This installer is 25
  labels and ~40 forward `goto`s with no other control flow, so piped it does not fail, it runs
  **wrong**. Nothing recovers this; the one-liner has to go through PowerShell.
- **A `param()` block in the bootstrap** — parses under `iex` and binds nothing; `$args` is
  empty and every parameter keeps its default. The working form is
  `& ([scriptblock]::Create((irm URL))) -Arg`, which is not used here because nothing needs an
  argument and because `[scriptblock]::Create` over downloaded text is an AMSI signature.
- **`exit` in the bootstrap** — ends `powershell.exe` itself, closing the student's window and
  taking the refusal with it. `return` inside the script block is the equivalent of `curl |
  bash`'s `exit`, which ends the *subprocess* and not the terminal.
- **`Test-Path 'Registry::HKEY_USERS\S-1-5-19'` as the elevation probe** — the obvious
  translation of `:isadmin`'s `reg query`, and wrong: it returns **True** from an ordinary
  session. Seeing the key needs nothing; *reading* it is what needs the token, so
  `Get-ChildItem` is the correct mirror.
- **`curl.exe`** — in System32 since Windows 10 1803, and it would make the LF-to-CRLF
  conversion unnecessary by never involving .NET at all. Rejected because it does not read
  Windows' WPAD/PAC proxy configuration and `Invoke-WebRequest` does, so on a managed or campus
  laptop the cmdlet can reach a host curl cannot — and the cmdlet has already proved the network
  works, since it is how the bootstrap itself arrived.
- **A line-ending rule on the `.ps1`** — rejected for symmetry's own sake. `iex` parses LF and
  CRLF identically, inside the script block and outside it, and nothing hashes the file.

**And #276, "rewrite the Windows installer in PowerShell", is deferred rather than done or
closed.** It was costed while #299 was being planned and came to 4–8 weeks to arrive at
*strictly less* coverage than today: it retires `27-installer-windows.sh`, `lib/wine.sh`,
`lib/cmdlint.sh` and 34 wine case families, and the ~12 that cannot be recovered on a
pwsh-on-Linux harness are exactly the ones that reach an **effect** rather than a decision
(`IsInRole`, `Start-Process -Verb`, the registry provider and COM are all Windows-only) — the
families that caught #270. Three of its stated benefits also do not survive contact: UTF-16
`wsl.exe` output still needs `$env:WSL_UTF8=1` because 5.1 decodes native stdout via
`[Console]::OutputEncoding`; `$ErrorActionPreference` does not apply to native executables until
7.3, so every `& wsl` still needs an explicit `$LASTEXITCODE` test and forgetting one is still
silent; and ASCII-only survives anyway. What genuinely shrinks is real — #125's three-layer
defence collapses entirely, and the three tri-state exit-code contracts die with it.

The blocker, which postdates the `.cmd` header's reasoning: **a `.ps1` installer cannot be
relaunched from RunOnce without teaching the machine to bypass execution policy.**
`cmd.exe /s /c "file.cmd"` is ungoverned; `powershell.exe -File script.ps1` is governed, and
`Restricted` is the stock client default. The three options are writing `-ExecutionPolicy Bypass`
into the student's registry, writing `iex (gc file -raw)` into it, or keeping a `.cmd` wrapper
and admitting the rewrite is partial. The first is the exact gesture the header refuses to teach.

Revisit it when **any** of these becomes true: #129 lands a `windows-latest` job (a real 5.1, a
real registry, real COM — the only path to *more* coverage than today); or the `.cmd` needs a
13th PowerShell shell-out, since each one crosses a quoting boundary where `"` cannot appear and
`%PSDEL%` is already a single-line `foreach` over an array; or a shipped defect is traced to a
batch pathology `cmdlint` cannot express.

**And the pre-flight ban does not cover the network wait, which is a different shape.** Two
virtualisation pre-flights were removed from this file and the rule that replaced them is above:
nothing may ask the machine a question whose answer reality supplies for free a moment later. The
wait added for #275 looks like one and is not, on two counts. It waits for a **transient** rather
than classifying the machine, so a wrong answer corrects itself on the next tick; and the cost of
being wrong at the deadline is **one more run**, which `:nonetwork` says in as many words, where
#112 and #114 each refused a working machine with a confident wrong diagnosis. It is still a probe
with a blind spot — it reaches GitHub, and `wsl --install -d` pulls from Microsoft's CDN — and the
comment at `%PSNETWAIT%` says so rather than implying otherwise.


**Four ways of doing Python, all rejected (issue #44).** The image ships an interpreter, `pip`,
headers and `venv`, and no libraries — see the Containerfile's apt line for the rule and the open
item below for the set that was deferred. These are the branches that were measured and dropped, so
none is re-proposed:

| Rejected | The measurement that killed it |
| --- | --- |
| A student-owned venv first on `PATH` | Two pythons. `sudo python3` (via `secure_path`) and any `#!/usr/bin/python3` shebang silently miss the libraries. Installing into the student's **user site** instead gets the same "no sudo, no flags" ergonomics with one interpreter — verified: `/usr/bin/python3`, `#!/usr/bin/python3` and `#!/usr/bin/env python3` all see it. |
| apt libraries (`python3-pandas`, `python3-matplotlib`, …) | 209 MB for older versions than pip's (pandas 2.3.3 against 3.0.5), and 71 MB of that is `python3-sympy` + `unicode-data`, hard `Depends` of Debian's `python3-fonttools` and usable by nothing a student touches. |
| `rm /usr/lib/python3.14/EXTERNALLY-MANAGED` to disable PEP 668 | Identical to `PIP_BREAK_SYSTEM_PACKAGES=1` for pip, but **it does not survive**: the marker is a plain file (not a conffile) in `libpython3.14-stdlib`, and `apt reinstall libpython3.14-stdlib` restores it. A stdlib security update mid-quarter would silently re-break `pip`. |
| Moving `tldr` out of the root-owned `/usr/local/pipx` for uniformity | It would put tldr's dependency tree into the student's import set, where an ordinary `pip install -U` could break the only command help in an image with no `man`. Worse, the tldr gates test the *image*, not a student's later state, so that breakage would be invisible to the suite. |
| `python3-setuptools` on the apt line | PEP 517 build isolation downloads its own backend — a forced `psutil` source build worked with no system setuptools. Debian also de-vendors it into 11 packages. What that costs is small and exact: `pip install --no-build-isolation` fails with `BackendUnavailable`, and `import pkg_resources` / `setuptools` / `distutils` are all `ModuleNotFoundError` (in a fresh venv too — Python 3.12 bundles none of them). `pip3 install setuptools` fixes it in two seconds with no sudo. |

**The floor is free, measured.** `python3-dev` costs 39.2 MB of packages (mostly
`libpython3.14-dev`, plus the `libpython3.14` shared library this image did not previously have),
and removing `python3-numpy` freed 39.2 MB — 27 MB of numpy and 11.7 MB of the `libblas3`,
`liblapack3` and `libgfortran5` that Debian's numpy links against and nothing else here wanted.
Installed size moved by −20 KB, and the image came out **14.3 MB smaller** (2,165,775,565 against
2,180,064,389 bytes). Do not repeat the estimate this replaced: apt's "38 MB additional disk" for
`python3-dev` was measured on a container that lacked dependencies `build-essential` already
provides here.

`python3-numpy` was **removed** rather than kept: nothing in the image imported it
(`rewrite-window-title.py` imports `sys` alone), `apt remove` takes only it and
`python3-numpy-dev`, and one apt-managed library beside a pip-installed set is the state that
misleads — `pip list` reports a version pip cannot upgrade in place, and `pip install -U numpy`
leaves apt's copy shadowed but on disk. `50-image.sh` asserts its absence, so re-adding it fails a
test.

**No longer on this list: tmux, and the persistent frame it makes possible.** Both were
rejected, and both decisions were reversed deliberately. The frame was rejected because the
only portable escape-sequence route to one, a `DECSTBM` scroll region, was measured against
real VTE and **discards scrollback** — 40 lines in, 10 retained. tmux was rejected in the
same breath and "for the same class of cost", on the grounds that it breaks the terminal's
own scrollback and needs Shift to select text.

That second rejection was half right, and it took issue #61 and three rounds of measurement
to establish which half. tmux does not *break* scrollback, it *replaces* it: 50,000 lines
per tab, kept by tmux instead of by the terminal, where the DECSTBM route genuinely
discarded lines. So the frame is now what the container actually has: a title bar and a tab
bar, always on screen, which is what issue #4 asked for and could not previously be built.

**But "needs Shift to select text" was correct, and this file said otherwise for a while.**
It claimed Shift+drag was merely an alternative — "plain drag copies through OSC 52 and
reaches the same system clipboard". That is true only on a terminal that implements OSC 52,
and a terminal is free not to. **The machine this container is developed on does not**:
`printf '\033]52;c;'"$(printf CLIPTEST | base64)"'\a'` typed straight into it, with no
container anywhere, leaves the clipboard empty. Two rounds of #61 fixed a tmux-side
selection that held the view still and copied exactly the right characters, and it made no
difference to anyone on such a terminal — the copy had nowhere to go, while the message said
`COPIED to the clipboard`.

So mouse selection is gone from tmux entirely (see Part 3 of `files/tmux/tmux.conf`): a drag
selects nothing and displays the gesture that does work. What is kept is the half that was
never in doubt: an application's own OSC 52 still passes through, so a program that copies to
the clipboard still can — on a terminal that implements it.

**And this file then said "Shift+drag is not the escape hatch, it is the route" — which needed
correcting a second time.** Issues #122 and #123. The claim was still one sentence too
confident: Shift is the route only on a terminal that implements a *Shift bypass*, and a
terminal is as free not to do that as it is free not to implement OSC 52. Three separate things
were being run together, and only the first two are ours:

1. `mouse on` puts the terminal into reporting mode for the whole attach, and a terminal in that
   mode has by definition given up its own click-drag selection. tmux has no per-gesture release.
2. tmux declining to implement a selection path is a *separate* decision, and it stands.
3. Getting selection back needs a **bypass modifier** — a terminal-side courtesy, in no
   standard, with no capability and no query, so tmux cannot discover it.

xterm chose Shift and VTE, kitty, Alacritty, WezTerm, Ghostty, foot, Warp, Konsole and Windows
Terminal followed, which is why "everywhere" survived as long as it did. But **iTerm2 uses
Option**, and **macOS Terminal.app and VS Code on macOS have no bypass at all**: they encode
Shift into the mouse report (`Cb=4`) and forward it to tmux, where before #123 it landed on an
unbound key and was dropped. The student was told to hold SHIFT, did so, and got nothing —
not even the hint back, because the shifted release is a different key from the unshifted one.
`tests/MANUAL.md` §7.10 called this risk when the hint was written; it fired twice.

**So the per-terminal branch this project twice refused is now the design.** `files/cs193v-platform-messages`
holds the table, `term_class()` in `./cs193v` resolves which row applies, and the token rides in
on the claim exec. Two things about that are worth knowing before touching it:

- **It has to be resolved on the host.** tmux overwrites `TERM_PROGRAM` with `tmux` for every
  pane it spawns — `environ.c`, unconditionally, since 3.2 — so nothing inside the container can
  see the terminal that is really attached.
- **It has to be applied per launch, not at config-parse time.** A tmux server keeps the
  environment of whichever process started it and never refreshes it on re-attach, and
  `tmux.conf` is read only at server start. An `if-shell` chain in the config would answer for
  the *first* launch's terminal forever, and issue #140 is exactly the case where a server
  outlives the window that made it. `cs193v-shell`'s `set_terminal_facts` is why.

The shipped table names five terminals, and the reason it is five rather than fifteen is that
**paring it cost nothing**: every terminal left out bypasses with Shift, which is exactly what
the default arm says. Specialisation is spent only where the generic answer is *wrong*.

What did *not* get overruled is the rest of that prototype's cost, and it is worth knowing
what was paid. The configuration runs to several hundred lines because all four key tables are
emptied and rebuilt: turning `mouse on` after `unbind -a -T root` leaves a session where the wheel
enters a modal copy mode with a dead keyboard and no key that exits, which is the worst
failure available to a beginner. `.private/files/tmux/tmux.conf` documents each trap where
it sits.

**No longer on this list: a VS Code-style port relay.** It was rejected, and that decision was
reversed deliberately — see the ports chapter of `CONTAINER-DESIGN.md`. Two of the three original
objections were addressed rather than overruled, and the first of them needs restating now that
the forward list is gone, because the sentence that used to justify it is void.

The objection was that the container would be telling your computer what to open. It still does
not. The container **reports** what it is listening on; the host classifies every entry against
facts only it has — its own unprivileged-port floor, whether the port is already taken — and
decides alone. The container can never name a host port, an address, a direction or a far end;
the only container-derived value that reaches an ssh argument is the port number, and it lands in
a fixed `-L 127.0.0.1:%d:127.0.0.1:%d` template after being validated as a canonical decimal in
1–65535. What changed is that the container's listening set became an *input* to that decision
instead of the decision being frozen at create time.

The second objection was answered the same way it always was: the relay is one ssh process rather
than a supervised fleet. The third — that it hides the bind-address distinction — was accepted as
true and judged worth the cost, and it is less true now than it was: `cs193v-portwatch --show`
names the bind address as the reason a port is unreachable.

**No longer on this list: stopping the container when the terminal closes.** The original design
deliberately did the opposite, and issue #41 reversed it. Four alternatives were considered and
rejected on the way, and each is worth recording because each looks better than it is:

- **Reference-counting live terminals**, so several windows could share one container and the last
  one out stopped it. Rejected on failure modes, not on effort. It needs the same "is anyone still
  there?" question answered, and it answers it from host-side state that can go stale — and the two
  wrong answers are not symmetric. A refcount that wrongly says "someone is still there" **leaks**
  a running container, which the next launch and `--stop` both recover from. A refusal that wrongly
  says it **locks a student out of their own container** with a message they know to be false. Given
  a choice about which way to be wrong, the leak wins. So multiple windows went away entirely, and
  a single `podman ps` check replaced ~40 lines of bookkeeping.
- **`podman run -it --rm`**, letting the container's life be the terminal's by construction, with no
  trap to get right. Rejected on three counts: `--rm` throws away the writable layer, so things
  installed with `sudo` would no longer survive until a rebuild; a second launch cannot `run` the
  same name, so the `exec` path is needed anyway and there would be two paths instead of one; and
  the tunnel's `ProxyCommand` needs the container already up, which a foreground `run` does not give.
- **`podman rm` instead of `stop`** on teardown. Cleaner in the abstract and it would make prompt
  injection unable to persist at all, but it silently redefines `--rebuild` as a no-op and breaks the
  documented promise that packages you install stay installed. `stop` keeps the writable layer, and
  the `exited → podman start` path was already written and tested.
- **A grace period** before stopping, so an accidental close could be undone. Rejected because it
  reintroduces precisely the confusion #41 removes: "closing the window stops things, except
  sometimes, for a while" is harder to hold in your head than either rule alone.
- **`discard_output` and a HUP/EXIT trap split**, the larger half of the abandoned
  `fix/140-hangup-stdout-buffer` branch, for the retained-stdout defect that is now #170. Both are
  correct and both were measured to change no reachable outcome, at the cost of silence on the HUP
  path, an `exec >/dev/null 2>&1` inside a trap handler, and a standing "no errexit" constraint on
  two files. What landed instead is two `printf '\n' >/dev/null` drains in `run_timeout` and one
  fork-free `pidfile_read` — measured to fix every arm either of them fixed. **Do not re-propose
  the bigger version without a measurement that separates them**; D16 in `ERRORS.md` has the
  matrix, including the two rigs (`bash -c`, and a builtin write between the poison and the
  probe) that each produced a wrong reading first.

The cost that was accepted rather than solved: an accidental window close is **unrecoverable**. Every
tab, its scrollback and any `claude` session mid-task go with it, where the old design would have
handed them all back. That is stated plainly in `CONTAINER-DESIGN.md` rather than hidden. Also
accepted: a force-quit of the *launcher itself* runs no trap, so it leaves a container up with
nothing attached — tolerated because it degrades to exactly the old behaviour, and both the refusal
and `--stop` recover from it. Force-quitting the **terminal** is a different event and does now tear
down, in both the job shape and the session-leader shape a #134 shortcut makes; `70-sighup.sh` §1b
records the first and §1c asserts the second. §1c **builds** that shape with ptyrun's shell-free
path rather than waiting for the host's `/bin/sh` to exec-optimise itself away — dash never does,
which is why that group was red on Ubuntu and skipping its own assertions — and on a platform that
discards a failed write it says in a named skip that its greens are outcome checks rather than
evidence about #170.

One thing NOT done, and available if the lost-work cost turns out to bite: `podman stop` sends
SIGTERM to PID 1 only, and every other process in the container is killed by the cgroup teardown.
So no student process gets a clean shutdown, and `nano`'s emergency-save on TERM never fires.
TERMing the container's own processes before the stop would fix that; it is a separate change.

Each rejection is documented where it would otherwise be tempting — the invariants block
in `.config/container.args`, and the comments in the `Containerfile`.

### Distros deliberately not in the install tier

**Two families install: Debian/Ubuntu and Fedora.** Everything else is detected and refused by
name, at the "Looking at your computer" step, before consent is asked — `say_unsupported_distro`,
which is `say_intel_mac`'s sibling. There is no list of unsupported distros anywhere in the
installer: `distro_family()` returns `unsupported` for anything that is not Debian- or
Fedora-family, and the refusal box names the machine from os-release's `PRETTY_NAME`. So NixOS,
openSUSE, Alpine and Gentoo all get a correct message with their own name in it and nothing has to
be added for them. `--base arch` in the install tier is that whole class, tested once.

**Arch was going to be the third installing family, and is deliberately not.** Recorded here
because the analysis cost real work and a future revisit should start from it rather than repeat it.

Arch is a rolling release, so there is no within-release ABI guarantee. pacman can only resolve a
new package against its *sync database* — so if that database is ahead of what is installed,
installing one package pulls in whatever library versions the database names, upgrading some
libraries and not others. That is the "partial upgrade" the ArchWiki says is unsupported, and its
own sentence describes the damage: "upgrading only one package might also upgrade the library (as a
dependency), which might then break the other package which depends on an older version".

The subtlety that killed it: *System maintenance § Partial upgrades are unsupported* condemns
`pacman -Sy package` **and** "`pacman -Sy` followed by `pacman -S package`" — two separate commands,
with no requirement that they be adjacent in time. A student whose database was refreshed days ago
(by a `-Sy`, or by the `-Sy` half of a `-Syu` that then died, which the wiki notes succeeds first)
is already inside that condemned pattern, and a plain `pacman -S podman` from us supplies its second
half. Plain `-S` is safe *only* when the database matches what is installed — which is exactly why
`checkupdates -d` downloads "without synchronizing the database, thus avoiding partial upgrade
issues when later attempting to use `pacman -S package`".

It *was* guardable: refuse unless `pacman -Qu` is empty, since that is a direct test of
database-ahead-of-system. But rolling systems usually have pending updates, so the guard sends most
Arch machines to an instruction anyway — and an instruction is something a conversation gives
better than a script. An Arch user is by construction someone who manages their own updates.

(Two measurements preserved so a revisit starts further on: `man pacman` on `--needed` is "Do not
reinstall the targets that are already up-to-date", so it is idempotent; and `pacman -Qu` exits **1**
with empty output when nothing is pending, so any guard must test output rather than status.)

What else is left out, and why:

- **openSUSE Tumbleweed (zypper).** Cheap once two families exist, and skipped for that reason
  rather than despite it: it is a fourth `case` arm over machinery that is already proven, on a
  small population, and Tumbleweed's podman 6.0.2 clears the floor comfortably. It is the base
  least likely to teach us anything the other three did not. Leap is a different matter — 15.6
  ships podman 4.9.5, which the 4.9.0 floor now admits.
- **NixOS, and the atomic distros** — Silverblue, Kinoite, Bazzite, SteamOS, MicroOS. These need
  *detect-and-refuse*, not an install path. `rpm-ostree` and `transactional-update` stage a package
  layer that needs a **reboot**, which no installer can perform and no container can model; NixOS
  has no imperative install at all, only an edit to `configuration.nix`. A clear refusal naming the
  distro beats an install arm that can only ever half-work and would rot unread.
- **ChromeOS / Crostini.** Worth naming separately because it looks supported and may not be: it is
  Debian underneath, so apt is already correct, but it is *already a VM containing a container*,
  and whether rootless podman nests a third level inside Crostini is unmeasured. Not refused, not
  claimed.
- **Alpine and musl generally.** A plausible fixture and an implausible student laptop. It also
  cannot run the installer at all: there is no `bash` in a stock Alpine, and the installer is bash
  (`menu()` needs `read -rsn1`, and `lib/assert.sh` explains why the suite is bash 3.2-compatible
  rather than POSIX).

**And one thing that is not a distro difference, though it was planned as one.** The Arch fixture
was built believing Arch leaves `/etc/subuid` empty, which would have made it the one case in the
tier that reaches `setup_subuid`. Measured: `archlinux:base` ships no such file, but `useradd`
creates one — the fixture's own student came out with `student:100000:65536` unasked. An empty
range is a property of an account that **predates** the file, not of any distro; upstream shadow
has populated it for useradd-created users since 4.11.1-3. `--no-prereqs=subuid` is the knob for
that state on any base, and `lib/sandbox-guest.sh` records why it stays hand-driven.

### SELinux, and why the nested fixtures run with their label off (issue #119)

On a host with SELinux enforcing, `machine_flags` passes `--security-opt label=disable` to the
bases that run a podman inside themselves. Nowhere else — not Tier A, not the course container.
This is the decision behind that, because it is the sort of line a reader deletes on sight.

**It fixes both of the things #119 reports as independent limits, and they were one cause.** On
Fedora 44 / podman 5.8.4 / crun 1.28, without it: both nested builds die at STEP 3/25 with
``mount `proc` to `proc`: Permission denied``, and `/dev/net/tun` is passed but cannot be
`stat()`ed. Twelve assertions failed, eleven of them inside the builds, and every one read as a
statement about `install-cs193v.sh`. The cause is the host's policy adjudicating what the **outer**
fixture may do; the base image is irrelevant, which is why the Ubuntu and Fedora bases failed
identically. `--security-opt unmask=ALL` does not help, so this is not the kernel's
`mount_too_revealing()` refusing a procfs whose parent has hidden submounts.

**#119's prerequisite is retired.** It concluded the device needed `setsebool -P
container_use_devices 1`, a root and machine-wide change. It does not: that boolean gates
`container_t`, and this changes the type. The boolean is still `off` on the machine where the tier
is green, and `nest:and-dev-net-tun-is-what-the-label-was-hiding` is the assertion that keeps that
true.

**Two narrower postures were measured and neither works.** `label=type:container_engine_t` is the
type container-selinux ships *for* a container engine inside a container, and it is the obvious
answer: it gets past `mount proc` and is then refused every masked sysfs path in turn — `mount
tmpfs to sys/firmware`, and with that unmasked, `sys/fs/selinux` next. Nothing on our side sets the
**inner** engine's masked paths: `containers.conf(5)` has no key for them and those runs are
buildah's, inside the launcher's own `podman build`. `label=type:container_runtime_t` does work,
because it transitions to `spc_t` — and it keeps the MCS categories, which reads like least
privilege and is not. Measured: a container carrying `spc_t:s0:c103,c851` read a file labelled
`container_file_t:s0:c1,c2` that a properly-labelled `container_t` container was denied. The
categories are decorative on `spc_t`, so that spelling is `label=disable` under a name that
suggests otherwise, which is worse than saying it plainly. `--security-opt label=nested` changes
nothing here.

**What it costs, and why that is acceptable.** `lib/sandbox.sh`'s header lists what makes these
fixtures safe — no host state inside, no podman socket, no writable mount, `--network=none` — and
SELinux is not on that list. The outer container is a clean room for system-wide changes, not the
host boundary: that is the user namespace (the fixture is uid 2, which lands on a subuid), DAC, and
there being nothing mounted worth reading. Upstream's own podman-in-podman recipe passes the same
flag. The course container is a different question with a different answer, and both
`10-static.sh`'s `container.args` invariants and `60-container.sh` still forbid the flag there.

**And it costs no fidelity, which is the claim worth checking.** The inner engine already sees
SELinux as *disabled* — `/sys/fs/selinux` is visible but empty inside a container, which
`podman-run(1)` states as the effect of not passing `label=nested` — so the course container it
builds carries no label either way. What these fixtures cannot say about the course container's own
labelling, they could not say before this flag; `tests/MANUAL.md` keeps that as a real-machine item.

**How it is defended.** Deleting the flag is invisible on a machine without SELinux, because there
the flag is not passed and its absence changes nothing — so a behavioural test cannot guard it.
`10-static.sh`'s `fixture-flags:only-one-place-disables-the-label` and the two `tier-a` rules do,
by reading the source on every platform, which is the same argument the launcher's `,z` rules
make. `nest_probe_nolabel` is the behavioural half where it can run: it is the control that proves
the flag is still necessary, and if it ever *passes* on an SELinux host then `container_t` has
become sufficient and the flag should come out. That is the signal
`MACHINE_SYSADMIN_BASES` did not have the last time a fixture privilege was narrowed.

**Still open:** the exact denied permission behind the `container_engine_t` gap. `seinfo` and
`sesearch` are not installed here and `ausearch` needs root, so nothing was read from the audit
log; `sudo ausearch -m avc -ts recent` while the unflagged control runs would name it and make it
reportable upstream.

## Open items

### ~~Enforcing the bind rule~~ — resolved by the tunnel

**Closed.** This was the open item: enforcing bind-`0.0.0.0` was impossible to do properly,
because **vite reads no `HOST` environment variable at all** (verified against vite 8.1.5 —
`server.host` defaults to `localhost` and is settable only by config or `--host`) and
**Next.js reads `HOSTNAME`, not `HOST`**. So `ENV HOST=0.0.0.0` covered `react-scripts` and
little else, while vite owned two of the six ranges.

The ssh tunnel removes the requirement rather than enforcing it: its far end is the
container's own loopback, so `localhost`, `127.0.0.1` and `0.0.0.0` all work and there is
nothing left to enforce. Vite's default of `localhost` — the exact case that could not be
fixed — is now correct as it comes.

`HOST=0.0.0.0` and `FLASK_RUN_HOST=0.0.0.0` are **gone from the image** rather than left in
place as harmless leftovers. They only ever existed to push servers onto `0.0.0.0`, and with
nothing left to push they would be an unexplained environment variable silently changing what
a student's server binds to — the kind of thing that survives for years and then puzzles
whoever finds it. `50-image.sh` now asserts their absence, so re-adding one breaks a test.

### A dead transport is invisible for ~45 s — known, bounded, and not ours to fix here

A master whose transport has died still answers `ssh -O forward` **successfully**, because `-L`
binds the host port locally and never contacts the container. So for a window after the transport
dies, ports report as forwarded and silently are not, until `ServerAliveInterval=15
ServerAliveCountMax=3` fires and the master exits, taking `$TUNNEL_CTL` with it. Bounded at about
45 seconds, self-healing, and detectable from outside only by noticing the tunnel has gone.

**Since #338 the supervisor does notice that last step.** Once the control socket has gone, the next
frame publishes `master-unresponsive` with nothing up, so `cs193v-portwatch --show` stops calling
those ports reachable and says to run `cs193v --reset-tunnel`. That is one builtin test of one file
per frame, not the cross-check rejected below. **Since #266 it notices a master that is alive but
wedged**, though only when a forward to it times out: that publishes the same state, and only an
`ssh -O check` that the master answers ends it, so a tick with nothing new to forward cannot
quietly call the tunnel healthy again. **A master killed with SIGKILL leaves its socket behind**
(#339), so the same frame also asks `kill -0` about the pidfile's pid — another builtin — and a
forward that fails is called `busy` only once `ssh -O check` has shown the master alive. A dead
master refuses a forward with the same exit status as a taken port, and every new port used to be
reported as "another program on your own computer"; `-O check` against it is refused at once, where
a wedged one's times out, and that difference is what tells gone from mute.

**Since #343 it also puts the master back.** A death proved by the pidfile's pid — TERM, `-O exit`
and ServerAlive remove the socket and exit, SIGKILL exits and leaves it — makes the supervisor start
a new master itself and re-forward everything, so the window above now ends with the ports coming
back rather than with advice to reset. It deliberately does not restart on a socket that has merely
gone, or on a forward that fails: the master can be alive through both, and a second one would
strand it under a deleted socket holding host ports. Nor does it retry a start that fails — that
leaves no pidfile, so nothing proves another death — which leaves `--show`'s advice to run
`cs193v --reset-tunnel` standing exactly when it is true. **One writer at a time, not a lock:** every
other path that starts or stops a master — teardown, `--reset-tunnel`, a launch that finds none to
reuse — stops the supervisor first, so only one thing can start a master
while it runs. The window that leaves is a writer stopping the supervisor mid-restart, whose
in-flight `ssh -f` can finish after the writer's `rm` and leave a master holding no ports.

**Sleep is not what kills a master, though it was the reason #343 was first given.** Measured
overnight, lid closed, on battery: on Apple Silicon (libkrun, podman 6.0.2) the same master and
supervisor ran 23 hours across 135 sleeps — all but two ended by a dark wake, the longest 18 minutes
— with the supervisor's log empty and a forwarded probe answering on 1195 of 1197 one-second ticks
(the other two were requests sent in the second before the lid closed and answered after it opened).
An Intel Mac (applehv, podman 5.8.7) saw the same overnight. ServerAlive does not fire across a
sleep that leaves the transport intact: ssh's keepalive timer goes off once on waking, the container
answers at once, and the count resets. So the restart earns its place on the deaths above — a
SIGKILL, a master that exits on its own — and not on a lid.

This is a **pre-existing property of the tunnel**, identical for the 46 static forwards it used to
carry, so dynamic forwarding neither created nor widened it. It is recorded here because it is the
one acknowledged exception to "a failure must be loud", and because both obvious fixes are worse:

- **Tightening ServerAlive** trades a silent failure for a noisy false positive on a loaded
  laptop, which is the more common condition of the two.
- **Cross-checking the watcher's stream against the master's health** couples two channels that
  are deliberately independent — a merely-slow watcher would then read as a dead transport.

`cs193v --reset-tunnel` fixes it immediately if a student happens to ask before the timeout does.

### A read that times out may tear the next line — resynchronised, not fatal (#340)

A `read -t` whose deadline lands part-way through a line has already eaten its front, and the rest
arrives as a line of its own. On bash 5.2 and later that is routine: they check the deadline against
the wall clock after every byte, and a WSL resume steps that clock forward, so the first line after
a wake was torn every time — measured on WSL's first lid close, where `EGIN 1` ended the supervisor
for the session. A torn record is worse: `8343:lo` from `28343:lo` is a wrong port.

**So every timeout past the handshake resynchronises.** The parser drops the frame in progress and
skips to the next line that starts a tick (`BEGIN`, `WARN`) or an `ERR`, which it parses as strictly
as any other. At most one frame's worth of lines per timeout, logged when it resumes, and a skipped
line is no sign of life, so six timeouts with nothing accepted between them still end it. Frames are
full snapshots, so a dropped one costs a second of staleness and nothing else. Host-only: the
watcher, the protocol and the image are unchanged. A *protocol violation* — a malformed line the
watcher really sent — still ends the supervisor.

**This reverses an earlier decision.** The review that filed #340 considered resynchronising and
rejected it, and no reason was recorded; it was then believed the tear needed a ~17 µs race per
timeout. It proposed a split read instead — the first byte on the silence timer, the rest of the
line on a fresh one. Measured against the wake, that survives on bash 5.3 but **not on 5.2**, where
the one-byte read times out too; and on 3.2, whose SIGALRM can still land just after the first byte
is taken, it leaves a sub-microsecond window (by analysis, not measured) that loses that byte
silently and can forward a wrong port. Resync absorbs every case, on every shell, in one path.

### Python's library set — deferred, not refused (issue #44)

The image installs no Python library. On demand costs **11 s and 56 MB** for pandas, matplotlib,
requests and openpyxl, with no sudo and no flags, so the floor is genuinely sufficient for a student
who has network and does not rebuild. What preinstalling would buy is exactly three things, and each
is a real cost of not having it:

- **It survives `--rebuild`.** The design doc tells students to rebuild first when anything seems
  wrong, and staff say the same — and that throws away the writable layer, so it deletes their
  packages *and* pip's cache at the moment they are already confused.
- **It works offline.** Measured on a bare floor with `--network=none`: name-resolution failure and
  `No matching distribution found for pandas`. Everything else here is deliberately offline-capable
  — tldr's page cache is baked for this reason, Chromium is in the image, the npm globals are baked.
- **It pins one version for everybody.** The Containerfile pins what does not update itself, so that
  two students in one lab section have the same thing. An unpinned `pip install pandas` in week 6
  walks straight into it, and a student's bug report stops being reproducible.

**Revisit when Python analysis becomes graded work**, which is the case where uniformity stops being
a nicety. The menu, measured in the student's user site so it is re-decidable without re-measuring:

| Set (cumulative) | User site | Install |
| --- | --- | --- |
| numpy + pandas + requests + openpyxl | 152 MB | 6 s |
| + matplotlib | 247 MB | 11 s |
| + scipy + scikit-learn + seaborn | 445 MB | 20 s |
| + ipython + jupyterlab/notebook | 652 MB | 38 s |

scipy is +139 MB of that third row on its own (it bundles its own OpenBLAS, as numpy does), seaborn
is +2 MB once matplotlib is there. Jupyter's default port 8888 needs nothing done to it: any port
a notebook binds is forwarded as soon as it is listening.

**Where the layer goes if it comes back:** between the Vercel layer and the Claude Code layer,
installed as `su student -s /bin/sh -c "pip3 install --user --no-cache-dir ..."` with `==` pins. That
is the only slot that gets both halves of the cache contract — a library bump does not re-run
Playwright and Chromium (224 s), and a new Claude Code, the thing that moves most often, does
not re-run the libraries. `--no-cache-dir` matters: pip's cache is 56 MB and would otherwise ship in
the layer, the same reason `npm cache clean --force` runs in-layer two steps up.

### ~~What floats and what is pinned~~ — decided (issue #611)

**Codex, Claude Code and cf install at their latest release; Node at the latest 26.x; Playwright, the
Vercel CLI and the base image stay pinned.** Every version used to be exact. For the two agents that
bought little: Claude Code and Codex's background server update themselves soon after a student
first runs them, so each bump saved nobody anything and the first session was a stale one. `cf` is
weeks old and released five times in its first three, so a pin would be out of date at once.

How it works, and what was turned down:

- **`latest` in a `RUN` is not enough.** podman caches it by its text. `gh` has no pin, and an image
  built while 2.108.0 was current still had 2.102.0. Each of the three therefore has an `ADD` of
  upstream's version file first, which podman keys on the bytes and the date it is sent (the
  Containerfile's layer 6c has the trap in that). Measured: a rebuild
  with nothing new upstream is all cache, 2 s. Node, `gh` and `tldr` have no such `ADD`: they sit
  high enough that a new Node would re-run nearly everything, and a first build is always cold.
- **Holding a release back: rejected.** An exact version in the recipe decides only what the image
  starts with. Claude Code went from 2.1.357 to 2.1.358 by itself in 22 s, and its installer fetches
  the latest release and runs it even when asked for an older one. If a release is too broken to
  install, builds fail until upstream fixes it or the recipe works around it.
- **`--rebuild` with an unmoved recipe still does not look for new versions.** It recreates from the
  image it has, in two seconds and with no network, and that is worth more.
- **Claude Code from npm: rejected.** npm 12 does not run a dependency's install scripts, and the
  npm package needs its own to put the binary in place. In this image, `npm install -g npm@latest`
  followed by opening `claude` left it unable to start 26 s later, once its updater had run. Every
  version tried did it (2.1.303 to 2.1.357). Anthropic's installer does not involve npm, and the
  same test passes.
- **`allow-scripts` in `~/.npmrc`: rejected.** It fixes the above, and on npm 11.21.3 makes
  `npm install` fail with `EALLOWSCRIPTS` when pnpm or Yarn 1 runs a script that calls it.
- **`npm@latest`: rejected.** It would cross majors unannounced, and it would be a second copy in
  `~/.local` that wins on `PATH` while `apt upgrade` updates the one in `/usr`.
- **Vercel stays pinned, and not only from habit.** It does not update itself by default, so its pin
  holds. It also keeps changing how it offers its agent plugin (#528, still open: 58.8.0 has the
  prompt too).
- **Playwright stays pinned** because a project's `@playwright/test` has to match it.

### ~~Claude Code's starting permission mode~~ — decided (issue #526)

**Kept at Claude Code's own default, which is now auto mode.** From 2.1.283, an interactive session
that no setting steers starts in auto mode on every plan: a classifier model reviews each action
that is not a read or an edit in the working directory, and blocks what it judges risky instead of
asking the student. `managed-settings.json` left `defaultMode` unset on the grounds that permission
prompts are how a student learns what the agent wants to do; the premise moved under the file, not
the file itself.

Both fixes #526 proposed were declined:

- **`"defaultMode": "default"`** would bring the prompts back, but a managed `defaultMode` outranks
  the student's own settings, so it would also take away the one way a student has to make their
  own choice stick.
- **`"disableAutoMode": "disable"`** removes auto mode altogether. Measured on 2.1.225: it works,
  and `--permission-mode auto` then falls back to Manual and makes no classifier calls.

What leaving it unset buys: a student who wants Manual presses Shift+Tab, or puts
`"permissions": {"defaultMode": "default"}` in `~/.claude/settings.json`, which is in the
`cs193v-claude` volume and survives `--rebuild` (only `--rebuild --logout` clears it). What it
costs: the starting mode floats with Claude Code, and floating is how #526 happened.
`10-static.sh` pins the policy's exact key set, so adding either is a visible decision, but nothing
automated can see which mode a session starts in. `MANUAL.md` §8.7(a) is the detector.

Deny rules resolve before the classifier in every mode, so the credential-store rules bind in auto
mode as before. Auto mode is not universal: an organization with the HIPAA configuration, an
organization that turns it off, or a model that does not support it starts the session in Manual.

### ~~Codex's sandbox posture~~ — decided (issue #71)

**Resolved after staff used the tool.** `/etc/codex/managed_config.toml` now ships three keys, and
`files/codex/managed_config.toml` carries the per-key reasoning:

```toml
sandbox_mode       = "workspace-write"
approval_policy    = "on-request"
approvals_reviewer = "auto_review"
```

The first two are codex's own defaults, written down rather than left implicit so an upstream
default cannot move under the course. **The third was recorded as a deliberate divergence from the
Claude Code policy beside it**, which kept Claude Code's prompts in front of the student because
answering them was the course's core skill. Course staff chose the reviewer subagent anyway, with
the documented behaviour in hand. It no longer diverges: Claude Code now starts in auto mode and the
course keeps that (the entry above, #526), so both agents put most decisions to a reviewer model by
default. They still differ in reach: codex asks its reviewer only when it wants out of its sandbox,
while Claude Code's classifier sees anything beyond reads and working-directory edits.

Three things learned against the real binary, all of which shape what the suite can and cannot
promise:

- **`/etc/codex/managed_config.toml` really is read.** Proved by control rather than assumed: an
  override saying `approval_policy = "never"` makes `codex doctor` report `Never` instead of
  `OnRequest`. `50-image.sh` runs exactly that probe, because the two values the course ships are
  also codex's defaults — so without the control, those assertions would pass against an image
  carrying no policy at all. The probe used `untrusted` -> `UnlessTrusted` until codex 0.149
  retired the value; at 0.163 it makes doctor report "config could not be loaded". `read-only`,
  #529's suggestion, would not do: doctor says `restricted` for both sandbox modes.
- **An unrecognised key does nothing.** At 0.148 codex skipped it in silence, leaving `codex
  doctor` at "config loaded" with no warning. Since 0.155 doctor names it ("Codex is ignoring 1
  unrecognized configuration setting … `key` is ignored"), so `50-image.sh` asserts the shipped
  file produces no such line, with a bogus-key control proving the line exists. It still pins the
  exact key SET and the values, not a subset.
- **Nothing can assert `approvals_reviewer` being honoured.** `codex doctor`, even with `--all`,
  never names the reviewer (re-checked at 0.163), so no test can tell `user` from `auto_review`.
  Only a live escalation shows who answers, and `MANUAL.md` carries that check. The ignored-key
  check above now catches the key being renamed upstream; nothing catches it being honoured
  differently.

What is still NOT shipped, and why:

- **No `requirements.toml`, because the file is already enforced (#529, settled).** This used to
  say the three keys were managed DEFAULTS a student could move from `~/.codex/config.toml`, and
  asked for the precedence to be measured. It was measured, and the file is a pin: codex ranks
  `managed_config.toml` above the student's own config and above `-c` flags, and re-reads each of
  its keys as a requirement (`config/src/loader/mod.rs`, the same at 0.148 and 0.163). The one give
  is `approvals_reviewer`, where `auto_review` also allows `user`. `50-image.sh`'s
  `codex:student-config-cannot-loosen-the-policy` holds it: a student config saying `never` and
  `danger-full-access` leaves doctor at `OnRequest` and `restricted`. What the file does NOT stop
  is a student loosening a key it does not name — #550 is one. So any key added to it is a pin;
  a default a student can change goes in `/etc/codex/config.toml`, codex's lowest layer, and
  nothing is shipped there.
- **Nested bubblewrap is still not proven to work here.** Anthropic documents the same tool failing
  in an unprivileged container ("bubblewrap cannot mount a fresh `/proc`"), and the container flags
  that would fix it are on the invariants list. `codex doctor` reports `filesystem sandbox
  restricted` in this image, but it reports that for `read-only` too, so the label does not
  distinguish a working `workspace-write` boundary from a coarser one. What a student would notice
  is whether an escalation happens at all — which is now the reviewer subagent's business, not
  theirs. On macOS hosts it is settled the bad way: bwrap is refused the mounts it needs (#527).

### ~~Codex's background server~~ — decided (issue #571)

**Left on, as any npm user gets it, and it follows OpenAI's latest release.** Since 0.157 the first
interactive `codex` starts a background app-server that every later one attaches to. Staff chose to
keep it with its updater, on the same reasoning as Claude Code's auto-update in
`managed-settings.json`: students running the newest Codex is not a harm. What that costs, measured
at 0.163 on arm64 unless it says otherwise:

- **The agent runs from a copy in the volume.** The first launch copies the whole package into
  `~/.codex/packages/app-server-daemon` (368 MB; the x86_64 package is 430 MB) and runs
  `…/releases/0.163.0-aarch64-unknown-linux-musl/bin/codex app-server --listen unix://
  --analytics-default-enabled --managed-daemon`. The TUI is a client of it. `codex exec` and
  `codex doctor` never use it.
- **That copy updates itself.** It is written with an `auto-update-version` marker, so its updater
  runs `https://chatgpt.com/codex/install.sh` with `CODEX_RELEASE=latest` five minutes after it
  starts and hourly after that (`app-server-daemon/src/update_loop.rs`). The version in the image
  therefore governs the CLI and the TUI, not the code that runs a student's commands.
- **`--rebuild` does not reset it.** It is in the `cs193v-codex` volume, so it is the one exception
  to "`--rebuild` restores exactly the image" — CONTAINER-DESIGN.md says so — and the second to the
  no-package-caches rule in `container.args`. `--rebuild --logout` clears it with the logins.
  Claude Code's updates, by contrast, land in the writable layer, which every `--rebuild` discards.
- **Every tab shares it, and its environment** is the environment of the tab that started it.
- **Closing the window kills it.** `podman stop` makes the keep-alive PID 1 exit, so a turn in
  flight is lost rather than drained. The pidfile left in the volume is checked by identity, not
  PID, on the next start (`pid_identity.rs`).
- **Analytics default to on** for daemon-launched servers (#49426). A student's own
  `analytics.enabled = false` turns them off.
- **No TCP port.** The server listens on a Unix socket, and with the TUI up nothing is forwarded.
  Voice (F8) opens ephemeral TCP listeners per upstream source; not measured here.
- **Disk, and it grows.** Each release the updater installs is unpacked beside the last and never
  removed — neither the daemon nor the `install.sh` it runs prunes. Measured: a server seeded at
  0.162.1 updated itself to 0.163.0 after 317 s and kept both, 390 + 368 MB = 757 MB. Upstream
  shipped 30 stable releases in the 58 days between 0.148 and 0.163, so a student who uses Codex
  all quarter can accumulate gigabytes in the podman VM. Known upstream and unanswered: openai/codex#52067 (a
  releases folder at 2.8 GB), and #48195 asks for the whole feature to be opt-in. **Accepted and
  documented rather than pruned** (staff decision, #571); nixpkgs went the other way and disables
  it by default (NixOS/nixpkgs#567051). The way out is `--rebuild --logout`, or deleting every
  directory under `~/.codex/packages/app-server-daemon/releases/` except the one `current`
  points to, with Codex closed.
- **If it cannot start**, `codex` exits and says to rerun with `--no-daemon`, which is also the
  way round it for one invocation.
- **Upgrade and rollback across the volume**, measured with an unusable API key rather than a
  login, so treat it as a smoke test: 0.163 opens a volume 0.148 wrote with no doctor errors (it
  adds `[tui] screen_reader_detection_done = true` to the student's `config.toml`), and 0.148
  opens one 0.163 wrote but showed its sign-in screen where it had accepted the same key before.
  Re-check with a real login before relying on a rollback.

None of this is assertable in `50-image.sh`, whose containers have no volume. `MANUAL.md` carries
the checks.

### Revisit PID 1: is rejecting `--init` still the right call?

`container.args` rejects `--init` because it bind-mounts the **host's** catatonit, which
Ubuntu's podman package only *Recommends* — so a host missing it cannot start the container
at all, which is a hard failure from a package we do not control. PID 1 is therefore a bash
keep-alive loop in `files/entrypoint.sh`, chosen because a shell's `SIGCHLD` handler reaps
any dead child it learns about.

That reasoning is worth re-examining, and the tunnel work turned up a concrete data point.
Measured while an ssh tunnel is up: the container holds **exactly one** `[sshd] <defunct>`,
steady-state, for the tunnel's whole lifetime, dropping to zero when the tunnel exits. Eight
tunnel cycles accumulated nothing, so there is no `pids.max` risk and nothing is broken.

One persistent zombie is a smell, so the process tree was measured against a live tunnel
rather than reasoned about. `COMM` is in the listing because it is the column that settles
which process this is — `ps` renders a zombie's `COMMAND` as `[comm] <defunct>`, so the
process title sshd sets on the living ones is not available here:

```
  PID  PPID STAT  COMM             COMMAND
    1     0 Ss    cs193v-entrypoi  /bin/bash /usr/local/bin/cs193v-entrypoint
  266     0 Ss    sshd-session     sshd-session: student [priv]
  267   266 Z     sshd             [sshd] <defunct>          <-- the zombie
  269   266 S     sshd-session     sshd-session: student
```

**This entry used to say the zombie was "the original `sshd -i` that re-exec'd into
`sshd-session`". That is backwards, and re-measuring on OpenSSH 10.2p1 is what caught it.**
A re-exec keeps the same pid, so the process that re-exec'd cannot be a *child* of anything;
and pid 266 has `ppid 0`, which makes it the `podman exec` payload itself — the process the
launcher started as `/usr/sbin/sshd -i`, now carrying `comm sshd-session`. So **pid 266 is the
one that re-exec'd**, and it is alive. The zombie, pid 267, still carries `comm sshd`: it
never ran the `sshd-session` image at all, so it is a child pid 266 forked during connection
setup while it was still `sshd`, and never waited for.

What has always been right is the conclusion, and it is the part that matters: **its parent is
alive**. A process is only reparented to PID 1 when its parent *dies*, so while pid 266 lives
nothing PID 1 does can reap pid 267. Bash and catatonit would be equally powerless, and the
zombie clears the moment the tunnel exits and pid 266 goes with it — which is exactly the
1-while-up / 0-while-down measurement.

So this zombie is **not** evidence for or against `--init` in either direction; it is sshd's
internal business. The `--init` question stands on its own merits, and the more interesting
version of it is whether the rejection was aimed at the wrong target: the objection is
specifically to bind-mounting the *host's* catatonit, which shipping our own init binary in
the image would sidestep entirely while still giving PID 1 a real init.

**The ppid is the rule, and nothing keys on the name any more.** `doctor` splits its count —
`zombies  0 unreaped, 1 held by a live parent` — so a healthy container reads as healthy with
no footnote for a TA to remember. The suites ask by parentage instead of by name:
`60-container.sh` counts only `ppid == 1`, and `70-sighup.sh`, where nothing is ever reparented
onto PID 1, takes a pid baseline first and asks what is here that was not. That name-exclusion
was what made `pid1:no-zombies-right-now` a coin flip (#102): it named the one unreapable
process anybody had met, and every *other* process in the container is a zombie for the interval
between `_exit()` and its parent's `wait()` too. `zombie_inventory` in `tests/lib/assert.sh` is
where the three classes are written down.
