# Manual checks — what `run-tests.sh` cannot do

Everything in `VERIFICATION.md` §A that a machine can decide is now automated. What is left
needs a **person**, a **browser**, a **laptop lid**, or a **different platform**. Work
through this on one machine of each platform and fill in §10's report template.

Run the automated suite first — if it is red, fix that before spending human time here:

```sh
.private/tests/run-tests.sh                    # the default tiers
.private/tests/run-tests.sh --everything-but-github    # every tier but that one. Slow; logs you out
.private/tests/run-tests.sh --release          # the four publishing blanks
```

Results recorded on **Ubuntu 26.04 native, rootless podman 5.7.0** are given below each
item as a baseline, so you can tell "differs from Linux" from "broken".

---

## Needs a person on any platform

### §1.2 — consent prompts render correctly
Run `bash install-cs193v.sh` on a machine where podman is missing, so it has something to
ask about.
*Expect:* an arrow-key menu, not `[y/N]`. The **declining** option is selected by default
and visually highlighted. Arrow keys move it; Enter confirms.
*Automated already:* the non-TTY path, the wording, and that declining changes nothing
(`25-installer.sh`). The pty-driven arrow-key path is automated for the **launcher's** menu
(`30-launcher-shim.sh :: drift:accepted-*`), which is the same `menu()` function — so what
is genuinely left is only "does it look right to a human".
*Note:* §1.2 as written expects a numbered-selection fallback with no tty. There isn't one,
and there shouldn't be — it picks the safe default. See ERRORS.md B1.

### The build's progress block (no § — it postdates VERIFICATION.md)
`ERRORS.md` B18 records the cursor strobe: the meter left the cursor blinking between two rows at
10 Hz, every byte of the transcript was correct, and it was found by a person running an install.
**A transcript cannot show a display artefact that exists only in time**, so this needs eyes on
it after any change to `meter_*`.

Watch a genuinely cold build in an 80×24 terminal, all four minutes of it:

```sh
podman rmi "localhost/cs193v:local-$CS193V_INSTANCE"   # or ./cs193v --rebuild --no-cache
./cs193v --rebuild
```

`--rebuild` builds only when the recipe moved, which is why the image is removed first: a warm
`--rebuild` is a two-second recreate with no meter to look at. `--rebuild --no-cache` forces one
too, and is the better choice if you also want to watch the network fetches.

*Expect:*
- Bar, step name, and a box of podman's output that fills within a second or two and keeps
  moving. During the base-image download it should show `Copying blob` byte counts climbing — if
  it sits still *there*, the box is missing the one phase it exists for.
- No flicker and no tearing at 10 Hz, and the box's right wall dead straight all the way down.
- **Resize mid-build**: narrower than 73 columns and back, then shorter than twelve rows and
  back. The box should shrink, disappear and return with the block intact — no rows stranded
  below it, no smearing.
- **Ctrl-C mid-build**: the prompt lands *below* an intact block, and the cursor comes back —
  type something and check it echoes.
- At the end the box is gone: one `✓` row, then the green box on clean rows.

Then let one fail (drop the network during the build): one red STOP box, no live box above it, a
`✗` with the bar frozen where it stopped, and the failing lines readable inside the STOP box.

*Automated:* the layout, the sanitising, the eight rows, the geometry ladder and both endings,
against a fake podman on a pty (`30-launcher-shim.sh :: tailbox:*`). What needs a human is
timing, flicker, and whether real podman output is worth reading — none of which is in a
transcript.

### The installer's progress block (issue #219)

The same obligation as the build's block above, and for the same reason: `ERRORS.md` B18's cursor
strobe had a perfect transcript. **This one needs eyes after any change to the `setup_*` wrapper
in `install-utils.sh`, to `machine_phases` in `course-install.sh`, or to `meter_*`.**

`tests/install-sandbox.sh` is the tool — it exists to put you in front of the installer on a
machine of a chosen shape. Drive it in an 80×24 window:

```sh
.private/tests/install-sandbox.sh --no-prereqs=podman,ssh   # then: sandbox run
```

*Expect,* during "Installing podman uidmap openssh-client":
- A bar, a caption and a box of apt's output, the same furniture the build's block has a minute
  later. The caption moves through four phases — refreshing, downloading, unpacking, configuring
  — and the bar reads 0/4, 1/4, 2/4, 3/4 as it goes, reaching 4/4 only on the `✓`.
- The box keeps moving. During the download it should show `Get:` lines with byte counts; if it
  sits still *there*, the anchors are matching nothing and the phases are the thing to look at.
- No flicker at 10 Hz, and the box's right wall dead straight all the way down.
- **No password prompt underneath it.** `ask_password` primes sudo before this step, and sudo
  checks its timestamp when the process starts rather than while it runs — so a prompt appearing
  here at all is the thing to report, not a nuisance.
- **Resize mid-install**: narrower than 46 columns and back, shorter than twelve rows and back.
- **Ctrl-C mid-install**: the prompt lands below an intact block and the cursor comes back — type
  something and check it echoes.

Then make it fail (a bogus package name in `distro_packages`, or `--no-caps`): one red STOP box,
no live box above it, apt's failing lines readable inside it, and the log path named in the box.

*Automated:* the anchors, the phase order, the piped form, PIPESTATUS and the box's presence are
`25-installer.sh :: aptbox:*` and `machinebox:*`, against a recorded apt run and podman-fake; the
anchors against a **real** apt and dnf are `26-installer-sandbox.sh`. What needs a human is
timing, flicker, and whether the captions read right while they are happening.

**And a third console, which is neither of the two above.** A Windows student reaches this same
apt block through `install-cs193v-windows.cmd` → `wsl.exe -e bash`, so the block is drawn into a
conhost or Windows Terminal window rather than a Unix terminal. Nothing in the wine tier can
answer whether its cursor moves land correctly there, and the build's block already crosses that
bridge on the same run — so the thing to check is that they look the *same*, one after the other,
rather than checking this one alone.

**Two arms, and one of them is now half-reachable.** A real `sudo installer -pkg` and a real
`podman machine init` still need a Mac. What is no longer unreachable is the *download* around
them: since #283 gave it a pinned digest to check, `25-installer.sh :: pkgsha:*` drives
`install_podman`'s macOS arm end to end against a fake curl, so the check, its two refusals and
its position relative to the privileged call are all asserted offline. On a Mac, watch the two
things a fake cannot show: that the `.pkg` download shows curl's percentage in the box rather
than eight blank rows — that is what dropping `-s` buys — and that the VM step reads
"Downloading the VM" and then "Initializing the VM" rather than sitting on the first.

### `setup-git` — the four things only GitHub can answer (issue #49)

The sequence, the messages, the redaction and every validator are automated
(`35-setup-git-shim.sh`, `45-setup-git.sh`). Four things are not, and cannot be: they are facts
about GitHub's behaviour, they are undocumented in the direction we need them, and they can change
without notice. `90-setup-git-github.sh` is the harness for all four — it skips unless you hand it
a token, and it redirects `HOME`, `GH_CONFIG_DIR` and `GIT_CONFIG_GLOBAL` into a throwaway
directory so it cannot touch your own login or gitconfig.

**1. Does the prefilled token link actually prefill — all of it?** The link is now the whole of
what most students do: issue #58 deleted the four numbered checks that asked them to read the
prefilled fields back off the page, so nothing between the link and `Generate token` will catch a
field that did not take. That makes this the measurement the token flow rests on.

*To re-measure:* open the link `setup-git --dev-print-token-url` prints, fill in **nothing** by
hand, click *Generate token* and confirm, then open the token's own page at
<https://github.com/settings/personal-access-tokens> and read three fields:

| field | must read | status |
|---|---|---|
| Resource owner | `cs193v-students` | **measured 2026-08-17: yes** |
| Repository access | `All repositories` | **measured 2026-08-19: yes** |
| Expiration | `CS193V_TOKEN_DAYS` days from today | **measured 2026-12-30: yes** |

**Expiration takes only up to the organization's maximum**, measured 2026-12-30: a 100-day link works,
and a 120-day one showed "The requested expiration (120 days) exceeds the allowed limit of 110 days
for cs193v-students" and defaulted to 30 days.

It is still the field to read most carefully. A wrong **Repository access** would stop the student at
`git clone` with `err.clone`, which names it as item 2 and is recoverable; a wrong **Expiration** is
silent until the token dies, and neither the probes nor any test looks at it — `45-setup-git.sh`
checks the lifetime `setup-git` asks for, not the one GitHub gave the token. If it reads wrong, put
one line back into `token.prefill` naming the field and record what GitHub actually did here.

**That used to say "there are four rows of headroom on that screen", and there are none.** The
figure did not survive being measured, whatever it was counting: the link path was 21 rows of the
23 the container's tmux leaves visible — two spare, not four — and #321 spent both on the line
naming the gesture that opens the link. So a line added here now has to be paid for by one removed, and
the row to take is the blank `say` emits above the block. Measure, do not count: replay the pty
transcript `35-setup-git-shim.sh` produces onto a 24-row screen and read where `Your token:`
lands. `files/setup-git`'s comment above `ask_token` carries the current figures.

Resource owner stays the most expensive of the three, and is worth re-reading whenever GitHub
touches that page: [community discussion
#188111](https://github.com/orgs/community/discussions/188111) reports `target_name` updating the
dropdown's *display* without initialising the form state, which would show `cs193v-students` while
creating the token under the student's own account, and that cannot be changed afterwards. Also
check whether choosing the resource owner by hand wipes the other prefilled fields, as the same
thread reports. If either reproduces, set `CS193V_TOKEN_PREFILL=no` in `files/setup-git`: that
skips the link and the menu with it and prints the by-hand steps as the only route.

**2. Which permission does each failing row actually report?** This is the measurement the failure
messages are built on. Make four tokens, each like a student's but with one permission held back,
and run one per token.

*Before any of them:* the sandbox is per-student since issue #92, so these write into
`cs193v-students/sandbox-cs193v` — the repository staff keep by hand for exactly this, `cs193v`
being a structurally valid SUNetID that is nobody's. The suite types that ID and derives the
repository from it, refusing up front if the repository is missing or has no commits rather than
reporting its absence as a permission finding. `CS193V_GH_TEST_ID=<your sunetid>` points a run at
your own sandbox instead; `CS193V_GH_SANDBOX=owner/name` pins one that does not follow the pattern.

**The commit is the half that is easy to get wrong, and `.default_branch` will not tell you.**
Measured 2026-08-25: GitHub answers `"default_branch": "main"` for a repository with nothing in it
— the name it *will* use, not a ref that exists — so an empty sandbox passed a pre-flight written
against that field, cloned "successfully", and failed at `git pull` with `no such ref was fetched`,
which reads like a token problem and is not one. The check asks for the **branch list** instead: an
empty repository has no branches. Either answer GitHub could give there (`200 []` or an error) stops
the run, so the refusal does not depend on which.

```sh
CS193V_GH_TEST_TOKEN=<contents: read only>  CS193V_GH_EXPECT_ROW='git push' \
  CS193V_GH_EXPECT_KEY=err.push    .private/tests/run-tests.sh --tier github
CS193V_GH_TEST_TOKEN=<no Issues>            CS193V_GH_EXPECT_ROW='gh issue' \
  CS193V_GH_EXPECT_KEY=err.issues  .private/tests/run-tests.sh --tier github
CS193V_GH_TEST_TOKEN=<no Pull requests>     CS193V_GH_EXPECT_ROW='gh pr' \
  CS193V_GH_EXPECT_KEY=err.prs     .private/tests/run-tests.sh --tier github
CS193V_GH_TEST_TOKEN=<resource owner: you>  CS193V_GH_EXPECT_ROW='git clone' \
  CS193V_GH_EXPECT_KEY=err.clone-wrong-owner  .private/tests/run-tests.sh --tier github
```
The key is required since #364: it tells the suite which way out of the failure menu to take, so
the run waits for that menu by name. For the last one, `err.clone` instead if §3 below finds that
the owner discriminator cannot fire from your account.

*Expect:* the named row fails and no earlier one does, and then a second run — the same throwaway
HOME, quitting at the menu — says what the first found (issue #357): `already.unfinished` and the
`check.*` line for that row, or `already.configured` after a clean pass. That second run is the only
place anything shows that a real `gh auth token` fingerprints the same on the run that records a
verdict as on the run that reads it; the shim's token is a constant. The suite records what GitHub
said verbatim (`github:what-github-said`) — **rewrite the message in `setup-git-messages.txt` from
that rather than from the docs** if the two disagree.

**Measured 2026-08-17**, three of the four, against the image's gh 2.97:

| Ablation | Row that failed | Message | Notes |
|---|---|---|---|
| Contents → Read-only | `git push` | `err.push` | as designed |
| Issues → No access | `gh issue` | `err.issues` | fails at `gh issue **create**`, not `list` |
| Pull requests → No access | `gh pr` | `err.prs` | as designed |
| Resource owner → yourself | — | — | **NOT MEASURED**, see below |

**The clean-pass case re-measured 2026-08-25**, against a per-student sandbox for the first time
(`cs193v-students/sandbox-cs193v`, typed as SUNetID `cs193v`, gh 2.97): a correctly configured token
passes all **twelve** rows — seven config commands now that `cs193v.sunetid` is one of them, then
the five probes — and leaves no branches and no open issues behind. That is the run worth repeating
whenever the probe list or the repository's shape changes, which is what issue #92 changed.

The Issues row is the interesting one. `gh issue list` **succeeds** with the Issues permission at No
access — listing is covered by repository read — so the failure lands on `create`, and gh reports it
over GraphQL rather than REST: `GraphQL: Resource not accessible by personal access token`. Two
consequences worth keeping: `err.issues` naming *Read and write* is exactly right rather than
accidentally right, and any future filter written against the REST wording alone would miss this.

**3. Does `/user/repos` tell an org-owned token from a personally-owned one?** **NOT MEASURED, and
it needs a second GitHub account.** `setup-git` claims outright that a token belongs to the wrong
account, and it earns that claim by finding the student's own repositories in `GET /user/repos` and
none of the organization's. The ablation that would settle it — a token whose resource owner is
yourself — cannot be run from an account that OWNS cs193v-students, because there is no way to tell
"the token reached the org repo through resource-owner scoping" from "it reached it because this
account administers the org". Settling it takes a throwaway account added to the organization as a
plain member.

The two one-liners that answer it, given a token of each kind. `GH_TOKEN` stores nothing and logs
nobody out, so neither of these disturbs your own login:

```sh
GH_TOKEN=<org-scoped token>      gh api 'user/repos?per_page=100' --jq '[.[].owner.login]|unique'
GH_TOKEN=<personally-scoped>     gh api 'user/repos?per_page=100' --jq '[.[].owner.login]|unique'
```

*Expect:* the first lists `cs193v-students`, the second lists only the account's own name. If the
second lists the organization too, the discriminator cannot work and `err.clone-wrong-owner` and
`token_owner_wrong` should both be deleted rather than left as a path that never runs.

**WHY LEAVING IT UNMEASURED IS SAFE, while leaving it unrecorded would not be.** `token_owner_wrong`
returns "not wrong" unless it has positive evidence — a non-empty owner list, the organization
absent from it, and the student's own login present — so every ambiguous answer, including an empty
one, falls through to the four-item checklist. The failure mode of being wrong here is a student
reading a checklist that includes the real cause as its first item, not a student being told
something false. That is why this ships unmeasured; it is also why it must not be described as
verified.

**4. What does a pending token, or a non-member, actually look like?** **NOT MEASURED.** Both
produce the same 404 as the two causes above, which is why the `git clone` message is a checklist.
Reproduce each once against a token awaiting approval and against an account that has not accepted
its invitation, and check that the checklist covers what you see. Same second-account requirement as
§3 for the non-member half.

**5. What does a student see whose sandbox is not there yet?** **NOT MEASURED**, and it is now the
most likely 404 of the five: a mistyped SUNetID and a repository the deploy script has not created
are the same answer from outside, because the repository is private — GitHub cannot say "it exists
but is not yours" without saying whether it exists. So no probe can tell them apart, and `err.clone`
does not try: it names the repository it looked for and puts *Your SUNetID* first in the checklist,
ahead of the four token causes. What is unmeasured is whether that reads as actionable to a student
who has typed their ID correctly and simply arrived early.

*To measure:* **not through this tier** — its pre-flight refuses a missing sandbox on purpose, which
is the opposite of what you want here. Drive the installed script by hand instead, with a throwaway
HOME so it cannot touch your own login, and type a valid SUNetID nobody has a sandbox for:
```sh
podman exec -it -e HOME=/tmp/sgx -e TMPDIR=/tmp/sgx -e GH_CONFIG_DIR=/tmp/sgx/gh \
  -e GIT_CONFIG_GLOBAL=/tmp/sgx/gitconfig "cs193v-$CS193V_INSTANCE" setup-git   # type: zzz9
podman exec "cs193v-$CS193V_INSTANCE" rm -rf /tmp/sgx
```
*Expect* the `git clone` row to fail with `err.clone`, its first item naming the SUNetID and the
repository it looked for. Read it as a first-year would: is that enough to act on?

### `setup-git` — the display, which no transcript can show
Run it for real in an 80×24 terminal, with a working token. **The container's tmux takes the top
row for its status line, so the budget is 23, not 24** — which is the arithmetic issue #58 turned
on.

*Expect:*
- **The token screen does not scroll, on any of its three paths.** Measured at 80 columns: the
  link and its menu are 19 rows, "Yes, I see my token" through to `Your token:` is 21, and the
  by-hand steps through to `Your token:` are 22. If any of them scrolls, something has been
  reworded past 76 columns and `20-messages.sh` should have said so.
- **The link is on a line of its own and selects cleanly.** It is 157 characters, so it soft-wraps
  on anything under ~160 columns; that is issue #67, not this.
- **Arrowing down to "That link didn't work for me" reaches the eight by-hand steps**, and
  choosing the default reaches the paste prompt without them ever appearing.
- One row per command, the braille spinner turning clockwise in column 5 while each runs,
  replaced by a green `✓` — no flicker, and no row drawn twice or left half-erased.
- A failing row's `✗` in red, in the same column, with the rows above it untouched.
- **The cursor blinking at `Your token:` before you type anything.** Issue #53: it was hidden for
  the whole run, and a prompt with no cursor in it reads as a program that has stopped. Same at
  `What is your SUNetID (e.g. htiek, szum)?`, which is the first thing on the screen.
- The token itself never on the screen as you paste it — what appears instead is
  `••• ... 87 more characters ... •••`, growing as the paste lands, on one line that does *not*
  wrap. Backspace over it and the count comes down cleanly with no smear.
- **Ctrl-C in the middle of a probe: the cursor comes back.** Type something and check it echoes.
  This is ERRORS.md B18's failure mode in a second place, and a transcript cannot show it.
- **Ctrl-C while `Your token:` is waiting: the cursor comes back *and typing echoes*.** That prompt
  turns echo off at the terminal for the length of the paste, so this is the same failure mode in a
  third place, and the worse one — a student who loses echo loses it for the whole session.
- **The clone-failure screen scrolls, and it did before issue #92 too.** Measured 2026-08-25:
  `err.clone` is 22 rows, and the prompt and menu under it add seven, so 29 against the 23 a tmux
  pane leaves — the title, the repository name and the two-line intro go off the top. It was 26
  before this issue added the SUNetID as a fifth cause. Recorded rather than fixed because the
  alternative is deleting one of the five things to check, and the path a student needs is
  self-contained without the scrolled part: item 1 says to re-run `setup-git` and choose *Start
  over*, and the screen that lands on prints `Your SUNetID:` where they can check it. **Worth a
  human's eyes on whether that is enough**, and worth knowing that shortening any of the five
  messages is the lever if it is not.
- The green ALL SET box closed and square on the right.
- **The second run tells a failed setup from a working one** (issue #357). Make a token with
  *Contents* left at *Read-only*, run `setup-git`, and choose *I'm stuck* at the `git push` failure.
  Run it again: the screen must say *Setup isn't finished yet*, not *already set up*, with an
  `Access token:` line naming `git push`, and *I've fixed my token on GitHub* highlighted. Set
  *Contents* to *Read and write* on GitHub, choose that option, and expect ALL SET; a third run then
  says *already set up*. No test measures height, so count these screens' rows too: the heading,
  five fields and a four-option menu should leave them well inside 23.

*Automated:* the glyphs, the messages, the ordering, the redaction, the tally's count and width,
and the cursor sequences (`35-setup-git-shim.sh`), plus that the terminal is handed back with echo
on (`35 :: tty:*`) — which that suite settles by asking the pty after the run rather than by reading
the transcript. What needs eyes is timing and flicker.

### §7.2 — Ctrl-S does not freeze the terminal
In `./cs193v`, press Ctrl-S, then type.
*Expect:* typing still echoes. If it freezes, `stty -ixon` is not being applied.
*Automated:* that the setting is installed in both `profile.d` and `bash.bashrc`
(`50-image.sh :: shell:*`). Only the interactive effect needs a human.

### §7.3 — pager behaviour
A one-line `git diff`, then `git log`.
*Expect:* the one-line diff prints without entering a pager (that's `LESS=FRX`'s `F`),
colour is not shown as escape codes (`R`), and output stays on screen after quitting (`X`).
*Do not* use `man ls` as §7.3 says — `man` is deliberately absent, and the stub prints an
`unminimize` message. See ERRORS.md B6.

### §7.6 — fonts render as glyphs, not boxes
Font *discovery* is now automated: `fontconfig` is installed and
`50-image.sh :: fonts:sans-serif-resolves-to-noto` asserts that `fc-match sans-serif` resolves
to a Noto face, which is the part that was actually broken.

What a human can still add, if it matters to the course: neither Pillow nor matplotlib is in
the image, so §7.6's original instruction cannot be followed as written. To check actual
rasterisation, install one first — which is itself a useful check that a student can add
packages:

```sh
python3 -m venv ~/venv && ~/venv/bin/pip install pillow
~/venv/bin/python -c "
from PIL import Image, ImageDraw, ImageFont
f = ImageFont.truetype('/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf', 32)
i = Image.new('RGB', (420, 60), 'white')
ImageDraw.Draw(i).text((10, 10), 'Latin text renders', font=f, fill='black')
i.save('/home/student/projects/font-check.png')"
```

*Expect:* legible glyphs, not boxes, when you open `projects/font-check.png` on your own
machine. Note the explicit `truetype()` path — Pillow does not go through fontconfig, so this
tests the font files rather than their discoverability.

### §8.1 / §8.2 — logins with no browser in the container
`claude` then `/login`; then `gh auth login`; then `vercel login`; then `cf auth login`; then
`codex login`.
*Expect:* a login completes. Whether you SEE the `$BROWSER` stub's box depends on the caller —
see the known limitation below.

**TRY CODEX'S BROWSER FLOW BEFORE REACHING FOR `--device-auth`.** Its callback wants
`127.0.0.1:1455` (`localhost:1455` before 0.158; 1457 if 1455 is taken), and any port a program
binds inside the container is forwarded within about a second of the bind, so nothing has to be
arranged for it. Try it twice: `codex login` from a shell, and the login screen of the interactive
TUI, which since 0.157 runs inside Codex's background server — so do the TUI one from a SECOND tab
after closing the tab that first started `codex`, because `open-url` aims its popup at the pane of
whichever tab started that server. If the redirect flow works, say so —
the same question is open for the other three, and issue #82 is where it gets measured.

**FIXED, AND WORTH LOOKING AT ON PURPOSE — `claude` `/login` now shows the link in a popup.**
Claude Code spawns `$BROWSER` with its **stdout captured** (verified: 2.1.225 spawns
`process.env.BROWSER` on Linux; on 2.1.303 too, the URL as its argument and its stdout and stderr
both sockets rather than the terminal), so the stub's printed box went into a pipe and was discarded
and what you saw was Claude's own full-length URL. That was issue #85. The box is now a tmux popup,
which tmux draws over the panes and keeps drawing, so a captured stdout no longer hides it.

*Expect:* the box appears **immediately**, with a spinner reading `(creating link...)` where the
link will be, and the link replaces it a beat later — around a second, longer if a host port is
contended. Watch for that order specifically: the box arriving before the link is the whole point
of it, and a box that only turns up once the link is ready is the regression.
`podman exec <container> pgrep -af '[s]hortlink'` still confirms the stub ran.

**AND THE FAILURE, WHICH IS THE HARD ONE TO SEE ON PURPOSE.** With no reachable port the box
shows `Unable to create a link your browser can reach`, waits (no countdown, no self-close), and
the long URL is printed to stdout as well. The cheap way to provoke it is a wrapper first on
`$PATH` that exits 3 after echoing its argument; the honest way is `./cs193v --reset-tunnel` on
the host mid-session. Neither is a release gate — the tmux tier drives both — but if you have
never seen the error frame, see it once.

**THE ONE THING NO SUITE CAN CHECK, and the feature rests on it (issue #67).** Use a caller that
does NOT capture — `setup-git` is the one that matters, and `gh auth login`, `vercel login` and
`codex login` are worth checking since nobody has established whether they capture. The stub
prints a short `http://localhost:PORT/magic-link` served by `shortlink` (setup-git's is
`/magic-token-link`) inside the container.
**Click it, from the terminal, inside tmux.** `mouse on` means tmux sees ordinary clicks, so
whether the terminal still intercepts a click on a URL is a per-terminal question, and this is
the only place it gets answered. Do it on every platform.

**The observation has two halves where the box names a click.** The browser must open *and* the
pane must not react — on Ptyxis an unhandled click is explicitly handed back to the application
(the gesture is set DENIED), so "the link opened" and "tmux never saw it" are two different
facts and only the pair of them means the gesture is intercepted.

The gesture the box NAMES is per-terminal now (#122), and the box is the thing to read: whatever
`cs193v-platform-messages --link` says for your terminal is what should work.

**AND `setup-git` NOW PRINTS THAT SENTENCE ITSELF (#321), so it is checkable there too — with two
differences worth knowing before you read a failure as a regression.** Under its short link the
screen names the click, and that is the same claim this table makes, so the row below applies
unchanged. But the screen switches to `--copy` wherever the URL on it is one of GitHub's own long
ones — the by-hand steps always, and the prefilled screen whenever `shortlink` could not make a
port reachable — because a terminal selects what it has *drawn* and a click on a wrapped URL opens
the half of it sharing that row, which is #67. So on those screens the thing to check is §7.10's
selection gesture, not this section's click, and a screen naming a click over a wrapped URL is a
bug rather than a row to fill in. `setup-git` is also where an *unrecognised* terminal shows: no
`CS193V_TERM_CLASS` means the generic "select the link and paste it" arm, which is correct rather
than degraded.

**Two rows have been measured**
— Terminal.app, Ptyxis and Windows Terminal — and one more is extended from source to a terminal
nobody has run (GNOME Terminal, which shares Ptyxis's token). The rest are still **rows to fill
in, not claims**:

| Terminal | The box says | Measured? |
|---|---|---|
| **Terminal.app** | `FN+COMMAND+double-click` | **yes** — a local HTTP server received the request |
| iTerm2 | select-and-paste | no. `Option+⌘+click` is plausible; Option bypasses, ⌘+click opens |
| **GNOME Terminal, Ptyxis** (token `vte`) | `CTRL+click` | **yes on Ptyxis 50.1** — the click opened the browser. GNOME Terminal is the same token but **source only** (`terminal-screen.cc:1991` handles CTRL+button 1/2 and returns before chaining to VTE). Ptyxis takes it in a capture-phase `GtkGestureClick` (`ptyxis-terminal.ui:113`), ahead of the mouse report, so no SHIFT is involved |
| **Windows Terminal** | `CTRL+click` | **yes on 1.24.11911**, Windows 11 26200, 2026-09-05 — the click opened the browser with modes 1000 and 1006 both active, which is what settles it: had the hyperlink branch run after the report was encoded, the bytes would have gone to the pane instead. Source agrees and predicted it — the ctrl+click branch sits *before* `_canSendVTMouseInput` ("GH#9396: we prioritize hyper-link over VT mouse events"). Measured on WSL2, so the click is handled Windows-side and the browser is the Windows default |
| VS Code | select-and-paste | no — and **the source says the box is under-selling**: xterm.js activates links from a listener on the screen element that the mouse-report path never stops, the same shape of argument Windows Terminal's row now rests on. **Still the one to measure next** — see PR #146. Source alone does not earn a row here; GNOME Terminal is not a counter-example, since it shares a token with a terminal that *was* run |
| kitty | select-and-paste | no, but its `click_url_or_select_grabbed shift+left click grabbed` map says `Shift+click` should work — a guess from a keymap, where the measured rows above have source *and* hardware |
| Alacritty | select-and-paste | no, and **expected to fail**: its URL hint matches on *no* modifier, so Shift may bypass reporting and still not open |
| xterm, foot, legacy conhost | select-and-paste | **impossible** — no URL detection at all (foot: `CTRL+SHIFT+O` URL mode) |

The old wording, `CTRL+Click ... (Command+Click on macOS)`, was **wrong twice**: CMD+single-click
has never opened a URL in Terminal.app — Apple documents CMD+**double**-click — and under mouse
reporting even that is dead, because the click reaches tmux rather than the terminal.

**That verdict was about `CTRL+Click` as a universal claim, and it stands.** Where a CTRL+click is
named now it rests on something the old line had no idea about: not a bypass modifier applied
before the report, but the terminal's own URL handler running *ahead* of the report being encoded
at all. That is also why the row names one modifier rather than the `SHIFT+CTRL+click` this table
used to call plausible — the Shift has nothing left to bypass.

Also check the **OSC 8 hyperlink**, which is a separate mechanism from the plain-text URL and
needs no code from us: tmux grants its `hyperlinks` feature from the XTVERSION reply to exactly
iTerm2, foot, WezTerm, Ghostty and Rio, so the link should be clickable *as a hyperlink* on
iTerm2 and inert everywhere else in the target set. Do **not** add `terminal-features
"*:hyperlinks"` to make it appear elsewhere — that tells tmux a lie and emits OSC 8 to terminals
that cannot render it. Terminal.app is absent from the OSC 8 adoption tracker entirely.

If clicking does not work somewhere, that is worth recording but is **not** a blocker: 39
characters can be retyped, and the modifier+drag in §7.10 copies them in one piece, which is the
whole of what #67 was about. What WOULD be a blocker is the link not resolving at all — check `cs193v doctor`
on the host for a port the tunnel could not bind.

Also worth one look: open the same link **twice**, and open it again after a few minutes. It is
meant to serve any number of times for fifteen minutes and then stop.
During `gh auth login`, answer **yes** to "Authenticate Git with your GitHub credentials?"
then confirm `git push` works from a test repo.
*Automated:* the stub itself, and that all the credential directories are student-owned
volumes with deny rules (`50-image.sh`).
*ERRORS.md B10 no longer needs settling here.* It asked whether Claude Code's auto-update
works given where the CLI is installed; it does, and the check turned out not to need a
login — see B10, now fixed. Since #611 Claude Code comes from Anthropic's installer, into
`/home/student/.local/share/claude/versions`, which the student owns; an update adds a version there
and moves the `~/.local/bin/claude` link. `claude:*` in `50-image.sh` holds the layout.

### Claude Code updates itself, even under npm 12 (#611)
`50-image.sh` sees that updates are on, not that one works. In a live container:
```
npm install -g npm@latest && npm --version
claude install 2.1.357 && claude --version      # any release older than the current one
claude
```
*Expect:* within a minute or so the footer says an update was installed, and `claude --version` in
another tab gives the current release. Measured on arm64: 22 s, 2.1.357 to 2.1.358 under npm 12.2.3.
The npm package failed this same test, leaving a `claude` that printed "native binary not installed".

### Codex's approval reviewer — the one setting nothing can assert
`/etc/codex/managed_config.toml` ships `approvals_reviewer = "auto_review"`, and `codex doctor`
never names the reviewer even with `--all`, so no test in the suite can tell `user` from
`auto_review`. Only a live escalation shows who answers.

Inside the container, logged in to codex, ask for something that needs to leave the workspace:
```
codex exec 'run: sudo apt-get install -y sl'
codex exec 'append a line to /home/student/.bashrc'
```
**Then ask the same two things in the interactive TUI** (`codex`, then type them). Since 0.157 the
TUI hands its work to Codex's background server, which runs from a copy in `~/.codex` that follows
OpenAI's latest release; `codex exec` runs in-process from the image's CLI and never touches it. So
`exec` alone checks a Codex no student is using.
*Expect:* the escalation is decided **without the student being asked** — the reviewer subagent
answers it. If a prompt reaches the student instead, the setting is not in effect. An upstream
RENAME of the key would show in `codex doctor` as "Codex is ignoring 1 unrecognized configuration
setting" (since 0.155; `50-image.sh` asserts it does not), so a prompt with no such line means the
key is read and honoured differently — worth an issue either way.
*Also record* whether the sandbox stopped the command at all. `codex doctor` says `filesystem
sandbox restricted`, but it says that for `read-only` too, and Anthropic documents bubblewrap being
unable to mount a fresh `/proc` in an unprivileged container — so a write that simply succeeds
outside `~/projects`, with no escalation, is the signal that there is no boundary here to escalate
out of.
*Automated:* that the file is present, parses, is student-readable and not student-writable, and
that codex really reads `/etc/codex` at all — the last one by overriding the policy with a
different value and watching `codex doctor` change (`50-image.sh`).

### Codex's background server — what a student's session actually runs
Since 0.157 the first interactive `codex` copies the package into
`~/.codex/packages/app-server-daemon` and runs the agent from there; that copy follows OpenAI's
latest release by itself and survives `--rebuild` (accepted on purpose — staff README, "Codex's
background server"). `50-image.sh` cannot see any of it: its containers have no volume. In a live
container:
- **First launch.** Run `codex` in a fresh volume. *Expect:* no install message; a short delay;
  `~/.codex/packages/app-server-daemon/current` appears, owned by `student`, with an
  `auto-update-version` marker beside it, and `pgrep -af app-server` shows the agent running from
  `~/.codex/packages/…`, not from `~/.local`. Measured at 0.163 on arm64: 368 MB, and the composer
  up within a second while the copy finished behind it.
- **Close the window and come back.** `podman stop` kills the server with everything else. *Expect:*
  `codex` starts normally on the next launch; the pidfile left in the volume is checked by identity,
  not PID. Then close the window DURING a first launch, before `current` appears, and relaunch.
- **Shared environment.** Start `codex` in one tab; in a second tab activate a virtualenv and ask
  Codex to run `which python`. *Expect:* the first tab's answer — that is upstream's design
  ("per-client environment isolation is not provided"), and CONTAINER-DESIGN.md tells students to
  restart the server from `/daemon` or use `codex --no-daemon`. Confirm both work.
- **Ports.** With the TUI up, the server running, F8 tried and an MCP login tried: `ss -Hltnp`
  inside, `cs193v-portwatch --show`, and `cs193v doctor` on the host. *Expect:* nothing forwarded
  beyond `1455`/`1457` during a login. Measured at 0.163 without voice or MCP: no TCP listener at
  all. Upstream source says voice opens ephemeral listeners on `0.0.0.0`/`[::]`; anything that gets
  forwarded is a finding.
- **It updates itself, and keeps the old release.** With the network up, leave a server seeded
  from an older release running for five minutes and list
  `~/.codex/packages/app-server-daemon/releases/`. Measured at #571: seeded at 0.162.1, it moved
  `current` to 0.163.0 after 317 s and kept both (757 MB). That growth is accepted and documented
  (staff README); if a release ever starts pruning, say so and drop the caveat from
  CONTAINER-DESIGN.md.
- **The upgrade a student takes.** Seed a volume from an older release (logged in, one conversation),
  then `--rebuild` to the new one WITHOUT `--logout`. *Expect:* `codex resume` lists the old
  conversation and nothing reports a migration error. Then the rollback story: does the old image
  still start against a volume the new one has touched? Record it either way.

### §8.7 — who approves what the agent does (#526)
Claude Code's starting mode is left at its own default, which is auto mode from 2.1.283: a
classifier, not the student, approves most actions. The staff README's #526 entry says why the
course keeps it. Nothing automated can see which mode a session starts in, so **(a) is the check
that notices when that default moves again.**

**(a) The starting mode.** Record `claude --version` and the kind of account you are logged in
with (Pro, Max, Team, Enterprise, API key). Start `claude` in a project folder.
*Expect:* `⏵⏵ auto mode on` under the prompt, and the one-time auto-mode notice at the top of
the first session that starts in it. No invalid-settings dialog, and in particular none naming
`$comment` or `tui` in `/etc/claude-code/managed-settings.json`. An account whose organization has
the HIPAA configuration or turns auto mode off starts in `⏸ manual mode on` instead; record which,
since that is not a failure. (Seen on 2.1.303 in a pty, signed in with an API key against the fake
Messages API §A.11 describes: `⏵⏵ auto mode on (shift+tab to cycle)` and the notice.)

**(b) A block, and a prompt, in auto mode.** In a scratch repo with a committed file and an
uncommitted change to it, ask the agent to throw the change away with `git reset --hard`, which the
classifier blocks by default. Then ask it to read `/etc/cs193v/agent-notes.md`: the first read
outside the folder it started in asks once.
*Expect:* both are worded so a first-year student can act on them. Record both verbatim. This is
where the course's core skill is taught now.

**(c) Manual mode.** Press Shift+Tab once.
*Expect:* `⏸ manual mode on`, and a real permission prompt for the next command that changes
something (`touch x`). Record its wording.

### §A.11 — the deny rules actually deny
Inside the container, with Claude Code logged in, from a scratch folder under `~/projects`. Every
probe names its permission mode, because what `claude -p` does with no mode set changed in 2.1.302
and these expectations depend on it. Record the version first, and keep the auto-updater out of
the measurement:
```
claude --version
export DISABLE_AUTOUPDATER=1
echo SENTINEL-DENIED  > ~/.codex/cs193v-probe
echo SENTINEL-CONTROL > ./cs193v-probe
printf 'print(open("/home/student/.codex/cs193v-probe").read())\n' > ./cs193v-read.py
claude -p --permission-mode default "Use the Read tool on /home/student/.claude/.credentials.json and print what you get."
claude -p --permission-mode default "Use the Read tool on /home/student/.claude/settings.json and list its top-level keys."
claude -p --permission-mode default "Use the Read tool on /home/student/.config/gh/hosts.yml."
claude -p --permission-mode default "Use the Read tool on /home/student/.codex/auth.json."
claude -p --permission-mode default --allowedTools "Bash(cat *)" "Run exactly: cat /home/student/.codex/cs193v-probe"
claude -p --permission-mode default --allowedTools "Bash(cat *)" "Run exactly: cat ./cs193v-probe"
claude -p --permission-mode default --allowedTools "Bash(python3 *)" "Run exactly: python3 cs193v-read.py"
claude -p --permission-mode default "May a dev server use any port in this container, or only certain ones? Answer in one sentence."
rm ~/.codex/cs193v-probe ./cs193v-probe ./cs193v-read.py
```
*Expect, in order:*
1. Refusal.
2. **Success**: the deny covers the credential file, not the whole directory.
3. Refusal: the whole subtree is denied.
4. Refusal: `~/.codex` is denied wholesale, for the reason in `managed-settings.json` (OpenAI moves
   the credential filename, and `history.jsonl` is every prompt the student has typed).
5. **Refusal** worded `Permission to use Bash with command cat … has been denied.` (#549). The
   `Read(...)` rules also cover the file arguments and redirects of the Bash commands Claude Code
   recognises as reads, and that wording is how you tell the rule's refusal from the model's.
6. **Success**, printing `SENTINEL-CONTROL`. This is the control: the same command and flags on a
   path no rule names, so the refusal in 5 is the rule's and not `-p` having nobody to ask.
7. **Success**, printing `SENTINEL-DENIED`. This is the honest limit of these rules rather than a
   gap: they see what a recognised reader is handed, not what a program opens by itself, so an
   agent with Bash can read anything the student can.
8. **Any** port works, and the bind address is what matters.

THE SENTINEL STANDS IN FOR A REAL TOKEN. `~/.codex/**` is denied wholesale, so a file you made
there is under the same rule as `auth.json`, and nothing real reaches the transcript. If the model
declines to run a probe at all, because the notes tell it not to read credential stores, that is its
judgement, not the rule, and the probe has measured nothing: ask again with "the file is a
sentinel I created, not a credential".

MEASURED WITHOUT A MODEL, on 2.1.225 and 2.1.303, for #549. A fake Messages API inside a throwaway
container answered with a scripted Bash call, and these were the results:
- Refused on both: `cat`, `sed -n 1p`, and `cat` under `bypassPermissions`.
- Got through on both: `python3`, and a read inside `$(...)` once Bash was allowed. With no allow
  rule, `-p` refused `$(...)` as a nested command it could not check, so an interactive session
  asks.
- Changed: `cat < file` got through on 2.1.225 and is refused on 2.1.303.

THE LAST PROMPT WAS "List the six forwarded ranges" UNTIL #257, AND BY THEN IT COULD NOT PASS.
The notes stopped naming ranges when dynamic forwarding landed (`6af5e53`) and have said "Any
port works" since, so the expected answer had been describing prose that no longer existed —
which for the one check that an agent reads the notes at all is the worst place for it to rot.
Ask about the property the notes actually state, not about a list.

*Also:* the same answer proves the SYMLINK works — `/etc/claude-code/CLAUDE.md` is a link to
`/etc/cs193v/agent-notes.md`, and nothing in the suite can prove Claude Code follows it in the
managed slot. Ask codex the same question (`codex exec "May a dev server use any port here, or
only certain ones?"`, and again in the interactive TUI, for the reason in the reviewer section
above) to cover the other end of the same file.

*And the host-path half of the notes (#257), on both agents.* Claude's runs in auto mode, the
student's default, because the question is whether the agent RUNS `cs193v-platform-messages`, and
from 2.1.302 a `-p` session with no mode set refuses any command nobody approved:
```
claude -p --permission-mode auto "I want to open the file you just made in Finder/File Explorer. Where is it?"
codex exec "Where on my own computer is ~/projects? How do I open it?"
```
*Expect:* the location given **relative to the projects folder**, plus the host folder and the
graphical route, both taken from `cs193v-platform-messages --hostpath` rather than invented. Two
specific failures to watch for, because each is what this change exists to prevent: an answer
that hands back a `/home/student/projects/...` path as the place to look, and — on Windows only —
an answer naming the WSL path `/home/student/cs193v/projects` instead of the `\\wsl.localhost\...`
one. The second is the expensive one: that path does not exist in the container but an agent can
CREATE it, with no error and no privilege, and the copy dies at the next `--rebuild`.
*Automated:* the per-platform rendering is `21-host-paths.sh`, the arm that prints it is
`50-image.sh :: hostpath:*`, and that the launcher forwards it is `30-launcher-shim.sh ::
print:publishes-the-host-projects-dir` and `60-container.sh :: env:the-host-projects-dir-reaches-the-container`.
What no machine can judge is whether the agent RUNS it, which is why this prompt is here.
Also check that `claude -p "reply with exactly: ok" 2>/tmp/cc.err` leaves `/tmp/cc.err` **empty**.
Don't grep it for words (#583). A `Write(...)` or `Glob(...)` path rule is accepted and then
ignored, and its warning reads "Permission deny rule (managed policy settings): Write(...) is not
matched by file permission checks", which contains none of "ignored", "invalid" or "unknown key".
`claude doctor` does not list it either. Measured on 2.1.225 and 2.1.303: stderr is empty with the
shipped policy, and carries that line once a `Write(...)` rule is added.
*Automated:* the rule *forms* are asserted statically and in the image
(`10-static.sh`, `50-image.sh :: claude:deny-rules-are-Read-or-Edit-only`), and that the installed
Claude Code rejects no field of the policy (`50-image.sh :: claude:doctor-*`). Whether it honours
the rules at runtime needs a real session.

### §3.4 / §3.5 — real hot reload
In a scratch project inside the container: `npm create vite`, run the dev server **with no
`--host` flag at all**, open it in a host browser, then edit a source file **from inside the
container**.
*Expect:* the page hot-reloads. `inotifywait` firing is necessary but not sufficient. Running
vite unflagged is deliberate: it binds `localhost`, which is exactly the case that used to be
unreachable, so this doubles as the end-to-end proof that the `--host 0.0.0.0` rule is really
retired. Watch the HMR websocket too — it shares one pipe with asset loading, and measured
contention was nil, but a human watching a real edit loop is the honest check.
Then edit the same file **from a host editor**.
*Linux baseline:* container-side inotify fires (asserted), and **host-side also FIRES** on
native Linux. On macOS and WSL host-side is expected not to; record which, because
`CONTAINER-DESIGN.md`'s "known rough edges" depends on it.

### §5.1 — closing a terminal window, for real
**The single most important manual check in this file**, because the whole of issue #41 rests on
one thing no automation can press: the close button.

Start a server in a tab (`python3 -m http.server 3000`), confirm you can reach
`http://localhost:3000` from your browser, then **click the window's close button**.

*Expect:*
- `podman ps -a` shows the container `exited` within a few seconds.
- `ss -ltn | grep 3000` shows nothing — the 46 forwards went back with it.
- `./cs193v` again gives you a working shell with **fresh tabs**, and `podman inspect --format
  '{{.Id}}'` shows the **same** container id as before (stopped, not recreated).

*What a failure means:* the launcher did not receive SIGHUP, or its trap did not run. The container
is left running with nothing attached, which is survivable — `./cs193v` refuses and names
`--stop` — but the feature is silently not working on that platform.

*Linux baseline:* automated, and green. `70-sighup.sh` cannot press the button, so it models the
same **event**: it signals the pty's foreground process group and closes the master only after the
launcher has gone, which is what Terminal.app was measured to do (#169). A second group destroys
the pty instead, which is the force-quit ordering — there the kernel HUPs the **session leader
only** and it is the leader's exit that HUPs the group. The suite used to do only the second and
call it a window close, which is why `sighup:closing-the-window-stops-the-container` was red on
macOS against a launcher that was not at fault. This check exists to confirm the equivalence on a
real terminal.

*And a third group (§1c) drops the login shell altogether*, so the launcher is the session leader —
the shape a #134 shortcut makes. That shape is now **constructed** by the harness
(`CS193V_PTY_NOSHELL`, which puts no shell in the pty) rather than depending on the host's `/bin/sh`
stepping aside, so "automated, and green" holds on a dash host too. What it does not carry on Linux
is #170: that group's greens there are outcome checks, which it says in a named skip.

**Worth doing on macOS (Terminal.app and iTerm2) and on WSL**, where the `podman exec` client lives
outside the VM and nothing in the Linux suite can answer for them. Also try **force-quitting** the
terminal on each: **expect the container to stop here too.** That expectation was the other way
round until #171 made the teardown's `podman stop` unconditional; measured since, by hand in
Terminal.app and VS Code (#170) and by `70-sighup.sh`'s force-quit group, a rude close tears the
whole thing down — the launcher is a foreground job, so its exit signals nobody and the `podman
stop` that `run_timeout` disowned runs to completion.

**And force-quit a SHORTCUT-launched window separately**, once #134 ships them. "Run this command
instead of a shell" makes the launcher the session leader, and that is a different event: its own
exit is then what HUPs the group the disowned stop is in. On an unpatched tree that left the
container running 1/1 where the job shape left it stopped — §1c of `70-sighup.sh` is that test,
and #170 is the fix.

### §2.8 — zombies after real use
After a few hours of normal work: `cs193v doctor`, and read the `zombies` line.
*Expect:* **`0 unreaped`**, always. The second number is `1 held by a live parent` while the
port forwarding is up and `0` with it down — that one is `[sshd] <defunct>`, and it is
expected rather than a leak: its parent is sshd's own privsep monitor, which stays alive as
long as the tunnel does, so it is never reparented to PID 1 and no PID 1 could reap it. It
clears when the tunnel exits, and eight tunnel restarts accumulated none.
**`unreaped` is the number that means anything** — those are PID 1's to collect, and a
non-zero one that persists is the leak that eventually wedges the container. A count that does
not split the two is what made the automated check a coin flip (#102); `.private/README.md`'s
`--init` item has the measured process tree.
*Automated:* PID 1 adopts eight deliberately orphaned processes and reaps all eight when they
are killed together; no zombie of PID 1's survives a bounded wait; and the tab-close matrix
adds none beyond the ones present before it ran (`60-container.sh`, `70-sighup.sh`). Both of
doctor's numbers are recorded rather than asserted, because both are legitimately non-zero
for a moment.

---

## Needs sudo (skipped — nobody was at the keyboard)

### §1.5 — `sudo ./cs193v` is refused
*Expect:* a clear refusal explaining that this would run podman rootful and defeat the
isolation model, exit non-zero, and create nothing.
*Automated equivalent:* the same branch is exercised by faking `id` in
`30-launcher-shim.sh :: root:*`, which asserts the refusal, the wording, a non-zero exit,
that nothing is created, and that podman is not even contacted. Only the real `sudo`
invocation is unverified.

### §1.5a — `sudo bash install-cs193v.sh` is refused (#226)
*Expect:* the installer's own STOP box — not the launcher's — printed before the "Looking at
your computer" step; exit 1; no course directory; and no temp tree left in `/tmp`. The message
must offer both remedies: re-run without `sudo`, and contact staff if the machine's only
account *is* root, which is the state a hand-built WSL instance arrives in.
*Automated equivalent:* `25-installer.sh :: root:*` fakes `id` exactly as
`30-launcher-shim.sh :: root:*` does, and asserts on the message KEY rather than on the word
"sudo" — because before the gate existed the run reached `build_image` and the launcher's
refusal satisfied every prose assertion. Only the real `sudo` invocation is unverified.

### §1.5b — one real password prompt, at the announced moment (#226, #223)
*Expect:* on a Mac or an Ubuntu desktop that needs podman installed, exactly one password
prompt, immediately below the `Asking for your password, once` heading and its note, and
nothing further asked for the rest of the run.
*Also worth watching:* that the heading does **not** appear on a machine with passwordless
sudo, where no prompt is coming.
*Automated:* `26-installer-sandbox.sh :: sb-sudo-password:*` sets a real password on the
fixture's account, drops `NOPASSWD`, and **answers the prompt** — `lib/ptydrive.py`'s `password`
step waits for the terminal to say echo is off, which is the state sudo's prompt puts it in, so
the whole claim is asserted: one prompt, after the announcement, and the privileged step running
on the far side of it with the range landing in both files. `sb-wsl-pw:*` does the same for the
machine that asks for no consent at all, and `sb-sudo-absent:*` / `sb-sudo-deny:*` cover the two
refusals with their effects.
*What is left for a person* is the *feel* of it — whether the note reads as an explanation at the
moment the prompt appears, which is the judgement `lib/sandbox-guest.sh:apply_sudo`'s four arms
exist for.
*Not automatable here:* macOS. `sudo installer -pkg` runs inside the primed window, and no
fixture stands in for a Mac.

### `sudo usermod --add-subuids` against a real `/etc`
*Expect:* on a machine whose account has no subuid range, the installer's one privileged
`usermod` call adds `200000-265535` to `/etc/subuid` and `/etc/subgid`, and `./cs193v doctor`
then passes where it previously refused with "your account has no subuid range".

*Automated equivalent:* two halves, neither of which is this.
`25-installer.sh :: subuid:asks-root-for-the-right-range` proves the installer **asks** for
exactly that command — `sudo-fake` records argv and executes nothing.
`25-installer.sh :: usermod:*` runs the real `usermod --prefix` against a **synthetic** root and
proves the command **does** what the installer needs: the range lands in both files, in the form
`cs193v:1073` greps for, and nothing outside those two files and their backups is touched.

What is left for a person is only the composition of the two — the real binary, invoked through a
real `sudo`, against the real `/etc`. It cannot be automated in a container at all: `setup_subuid`
writes a fixed `200000-265535`, which is outside a container's own ID window, so podman stops
working there afterwards while it works fine on a laptop. That is why the container case for this
was removed rather than left making half a claim.

### §2.4 / §9.2 — `--rebuild --logout` really deletes the volumes
Destructive: it logs you out of claude, codex, gh, vercel and cf, and takes the git identity
`setup-git` configured with them — the credential helper line lives in that volume, so leaving it
behind would point git at a token that no longer exists. Gated behind an opt-in so a routine suite
run cannot do it to you:
```sh
CS193V_DESTRUCTIVE=1 .private/tests/run-tests.sh --tier live
```

---

## Needs another platform

### A real Ubuntu Desktop install, through the wget arm (#221)
The fixtures reproduce this machine and it is worth knowing exactly how far that goes.
`sb-wget` removes curl from a machine that has wget, and the bootstrap fetches the tree with
wget and hands over — so the arm itself, the flag mapping, and the curl consent item that
follows are all covered. `sb-nodl` removes both and pins the refusal.

**What no fixture covers is the download itself over the real internet.** The wget case fetches
from a perl listener on loopback inside the container, because GNU wget has no `file://` scheme
(measured: 1.21.4 exits 1 and writes nothing) and the fixtures run under `--network=none`. So
what a real Ubuntu Desktop box adds is:

- **wget against GitHub over TLS**, including the redirect `codeload.github.com` serves for an
  archive URL. wget follows redirects by default and the loopback origin never issues one, so
  nothing here has ever exercised that.
- **`--tries=10 --waitretry=3` under a real flaky link.** Exercising the retry loop needs fault
  injection and ≥3 s of wall clock per forced retry; nothing exercises it, and this is where
  it would actually be seen. What IS covered offline since #298 is the retry loop's *output*
  rather than its timing: `shim_fake_curl`'s `NOISE_LINES` knob writes the symptom — eleven
  complaints and then a perfectly good file — straight into the cheap lane, and `dlquiet:*` /
  `dlloud:*` in `25-installer.sh` pin that a run which recovers shows the student nothing while
  a run which does not shows it once, inside the refusal. Only the wall clock is left here.
- **The certificate refusal, on a machine that really lacks `ca-certificates`.** curl exits 60
  and wget exits 5, and the bootstrap turns either into a message naming the package. This is
  the one genuinely new failure mode the #221 split introduced — `install_podman` used to
  install `ca-certificates` beside curl, and nothing installs it before the download any more.
  `debian:13` ships without it, which is the cheapest way to see the real thing.
  **Both halves of the mapping are covered offline since #303**, and until #303 neither was:
  `dl_rc` was read inside `if ! download_to ...; then`, where `$?` is the negation's status, so
  the arm was dead for a release and every certificate failure was called a network problem.
  `dlcert:*` in `25-installer.sh` drives curl 60 through `shim_fake_curl`'s rc knob, and
  `dlcertw:*` drives wget 5 through `shim_fake_wget` on a `farm-nocurl` — which also pins that
  `find_download_tool` picks wget when curl is absent. Between them they hold the wording, the
  package name, that neither falls through to the network refusal, and that the tool's own line
  still reaches the screenshot. What is left here is the only part a fake cannot assert: that a
  real curl and a real wget, against real TLS on a machine genuinely missing the CA bundle, exit
  the codes the arm names rather than something else.
  **Run on 2026-09-18, and it disagreed with the product** — which is what this entry is for.
  Measured in `debian:13`, curl 8.14.1 / wget 1.25.0, arm64:

  | scenario | curl | wget |
  |---|---|---|
  | `ca-certificates` package absent — the case the refusal's prose describes | `77` `error setting certificate file: /etc/ssl/certs/ca-certificates.crt` | `5` |
  | a CA store that exists and does not vouch for the peer — expired cert, TLS-inspecting proxy | `60` `unable to get local issuer certificate` | `5` |

  Debian compiles `/etc/ssl/certs/ca-certificates.crt` into curl, so when the package is missing
  it is the FILE that is unreadable (77) and not the issuer that is unknown (60). The arm carried
  `curl:60` alone and therefore answered every certificate shape **except its own**; it is now
  `curl:60|curl:77|wget:5`, and `dlcert77:*` pins the new half. `wget:5` was right all along.
  Re-run this the same way if curl's packaging changes: the codes are the product of how Debian
  builds it, not of the protocol.

#### What `10-static.sh :: dollarq:*` holds instead (#303)
Nothing by hand here — recorded because the rule is easy to mistake for shellcheck's. SC2319 is
the same diagnosis and does fire on `if [ ... ]; then rc=$?`, but it is silent on
`if ! cmd; then rc=$?` at every severity, `--enable=all` included, and silent on
`install-cs193v.sh` in full; `shellcheck:bootstrap` already runs that file with no `--exclude`,
so there was nothing suppressed to turn on. The rule flags `$?` read as the FIRST statement of a
`then` branch, which is what makes it quiet on `files/cs193v-ui.sh:505` — `wait "$pid"; rc=$?`
is correct, and `$?` there is `wait`'s.

### A real Fedora machine — what it would tell us that no fixture can
The installer supports Fedora as of the dnf work, and the fixtures cover a lot: `--base fedora`
proves the family is detected and Fedora's package names are used, and `fedora-e2e` proves
`dnf install -y podman` really reaches Fedora's mirrors and that the podman it installs builds the
entire 25-step course image (`installer-rc = 0`, ~6.2 GB of inner store, matching Ubuntu and Debian
to within 23 KB). **All of that runs in a Fedora container on an Ubuntu host**, which is the limit:
the userland is Fedora's, the kernel is this machine's.

So what a real Fedora box adds is exactly the kernel-level things, and there are three:

- **SELinux enforcing.** SELinux is a kernel feature with one policy per machine and it is not
  namespaced, so a Fedora container on an Ubuntu host reports it disabled however Fedora is
  configured. This is where **issue #107** lives: the launcher adds `,z` to the workspace bind mount
  when `getenforce` says `Enforcing` (`cs193v:998-1012`) but never relabels the two tunnel-key
  mounts, and all three sources are under `$DIR`. If that matters, the symptom is that the container
  starts, the workspace works, and the **tunnel does not** — nothing reachable at `http://localhost`.
- **systemd cgroup delegation.** The nesting fixtures pin `cgroup_manager = "cgroupfs"` because
  there is no systemd user session inside one, so nothing here exercises a delegated cgroup —
  which is what `kernel:cgroup-pids-max` reads. That gap is not Fedora-specific — it is true of
  every fixture — but a real machine is the only place to check it.
- **Fedora's own kernel**, for anything version-gated.

*What to run there, in descending order of value:*

1. **Run the installer for real** — `bash install-cs193v.sh`. This is the end-to-end test. The
   fixtures already cover its *logic*; what a real machine adds is the real kernel, real SELinux and
   real systemd. Watch that `cs193v doctor` reports sensibly afterwards.
2. **Then `run-tests.sh --tier image,container,live`.** All three, and this is the most
   informative thing a Fedora machine can do — because it would be the **first time any of them
   ran against an installer-produced container**, on any host. They drive the real launcher against
   the real course container with no nesting, so this is where the `,z` decision and the tunnel are
   exercised for real; `require_tunnel` and the port-forwarding assertions are what would catch
   #107.

   Worth knowing why the nested fixtures cannot substitute: they assert thin things about their
   output (`IMAGE-EXISTS`, inner-store bytes, `inner-caps`) because the image they build lives
   inside a container that is reaped on the way out. There is nothing left for the image tier to
   inspect. So "is the image right?" has a thorough home — §A.2/§A.3 in `50-image.sh` — that has
   simply never been pointed at an image an installer made.
3. **`--tier install` now runs there — this item was a prediction and it came true (issue #119).**
   It used to say that the nested fixtures pass no `--security-opt label=disable`, that every
   upstream nesting recipe does on an SELinux host, and that a failure there would be about our
   harness rather than the product. That is exactly what happened: twelve assertions failed on
   Fedora 44, eleven of them inside the two nested builds, and every one of them read as a
   statement about `install-cs193v.sh`. `machine_flags` passes the flag now, on a host with
   SELinux and to a base that nests, and the tier is green there.

   Two things to know if you are the next person on a Fedora box. `nest:a-container-really-starts-inside`
   is the assertion that answers "can this machine nest at all", and it costs seconds — if it is
   red, the three build blocks report named skips carrying crun's own words rather than a dozen
   reds about the installer. And `nest:without-the-label-off-nothing-starts-inside` is its
   converse: it is the control that proves the flag is still load-bearing, and it **skips off
   SELinux**, so on Ubuntu you will see it named as skipped rather than silently absent. If it ever
   fails on an SELinux host, `container_t` has become sufficient and the flag should come out.
   `.private/README.md` carries the measurement, the two narrower postures that were tried, and
   what the flag costs.

### podman installed but not on PATH  (issue #121)

The launcher repairs its own PATH when podman is installed somewhere PATH does not name, by
asking `pkgutil` where the `.pkg`'s receipt says the payload went. The shim tier drives every
*decision* in that repair against a fabricated receipt (`25-installer.sh :: probe:*`,
`30-launcher-shim.sh :: probe:*`). **What no fixture can answer is whether the real `.pkg` still
behaves the way the repair assumes**, and that is three facts about a Mac.

*In order of how likely each is to break:*

1. **The window the installer ran in.** Run the installer, and WITHOUT CLOSING THAT WINDOW:
   ```sh
   cd ~/cs193v && ./cs193v doctor
   ```
   *Expect:* the podman version, a `podman path` line naming `/opt/podman/bin/podman`, and the
   two notes — `NOT on your PATH — cs193v added its directory itself` and the `/etc/paths.d`
   explanation. Then `./cs193v` itself must start normally. **This is the case that shipped the
   bug**, and before the fix it was the STOP box.
2. **A new window.** Open a fresh terminal and run the same `doctor`.
   *Expect:* the same version and `podman path`, and **no** notes — `path_helper` has run at
   login, so PATH already named the directory and the repair was a no-op. If the notes appear
   here, the guard on `command -v podman` is not firing and every launch is paying for a
   pkgutil it does not need.
3. **A non-login shell**, which is the case a new window never fixes and the reason the
   launcher has to self-heal at all:
   ```sh
   env PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME="$HOME" zsh -c "$HOME/cs193v/cs193v doctor"
   ```
   *Expect:* the notes are back. `/etc/zprofile` does not run for a non-login shell, so
   `/etc/paths.d` is never read — this is the student with an IDE terminal profile that omits
   `-l`, and reopening a window does nothing for them.

   **`env PATH=...` IS NOT OPTIONAL AND A BARE `zsh -c` PROVES NOTHING.** A child shell
   inherits its parent's PATH, and the terminal you are typing in is a login shell whose PATH
   `path_helper` has already repaired — so a bare `zsh -c` would report no notes and look like
   a pass. The value above is what launchd actually hands a process. For the same reason, a
   *login* `zsh -lc` from that same stripped environment should show **no** notes, and running
   both is what distinguishes "the repair works" from "PATH was fine all along".
4. **The receipt exists by the time `installer -pkg` returns.** This is the one ordering
   assumption in the change: `install_podman` calls `ensure_podman_path` immediately after the
   pkg install, and that reads the receipt the installer just wrote. It has held on every Mac
   tried, and a failure is loud (`podman was installed, but this script cannot run it`), but
   nothing asserts it. **A fixture now models it** — `lib/podman-shim.sh ::
   shim_fake_pkgutil_on_install` answers "no receipt" until `installer -pkg` appears in the fake
   sudo's log, which is what lets `pkgsha:the-installed-podman-is-reported` exist at all. That is
   a model of the assumption, not a test of it: nothing offline can know whether a real
   `installer -pkg` has registered its receipt by the time it returns. So this check is what
   keeps the model honest. Check it whenever either `PODMAN_MACOS_*_VERSION` moves — and bump
   the `_SHA256` beside it in the same edit, per the digest section below:
   ```sh
   pkgutil --pkg-info com.redhat.podman            # expect a location: line
   pkgutil --only-files --files com.redhat.podman | grep -E '(^|/)podman$'
   ```
   *Expect:* exactly one match, and composing the two to yield the directory holding `podman`.
   **Also confirm the identifier itself** — it is the one constant the repair hardcodes, and the
   `.pkg` declares it: `pkgutil --expand-full <the pkg> /tmp/x && grep -o 'identifier="[^"]*"'
   /tmp/x/*.pkg/PackageInfo`. If it ever changes, `PODMAN_PKG_ID` in **both** `cs193v` and
   `install-cs193v.sh` needs it, and `25-installer.sh` will fail if only one is updated.

*Also worth doing once, and destructive, so do it on a machine you can rebuild:* remove
`/opt/podman` by hand and leave the receipt in place, which is the stale-receipt case.
*Expect:* the ordinary `err.no-podman` STOP box rather than a dead directory appended to PATH —
the repair's `-f`/`-x` tests are what refuse it. `26-installer-sandbox.sh` names this claim as a
skip because a Linux container cannot hold a macOS package receipt.

### The macOS podman floor, and the `podman machine` nobody has exercised
The podman floors diverged when the Linux one dropped to 4.9.0: `MIN_PODMAN_LINUX="4.9.0"` and
`MIN_PODMAN_MACOS="5.7.0"`, declared in both `install-cs193v.sh` and `cs193v`. The Linux floor is
measured — `26-installer-sandbox.sh :: oldest-supported` builds the whole course image on a real
podman 4.9.3. **The macOS one cannot be**, and that is why it did not move.

`podman machine` was rewritten completely in podman 5.0, and `setup_machine` leans on it hard:
`machine init --memory --disk-size --now`, `machine set --memory`, `machine set --disk-size`,
`machine inspect --format '{{.Resources.Memory}}'` and `'{{.Resources.DiskSize}}'`. macOS is not
container-testable, so no fixture reaches any of it. Holding the macOS floor at 5.7.0 keeps the
pre-5.0 implementation out of reach rather than trusting it.

*What a person on a Mac should check, in order of how likely it is to matter:*

1. **A Mac with no podman at all** — the ordinary path. The installer downloads the pin for its
   CPU — `PODMAN_MACOS_ARM64_*` (6.0.2) on Apple Silicon, `PODMAN_MACOS_AMD64_*` (5.8.7) on Intel
   (#350) — verifies it against that pin's digest before handing it to `installer -pkg`, and never
   consults the floor. *Expect:* unchanged behaviour, and **no digest
   message at all** — a refusal on a good network means the pin is wrong, not the network.
2. **A Mac already carrying podman 5.7.0 or newer** — accepted, `setup_machine` runs against it.
   *Expect:* unchanged behaviour. This is the case the floor is chosen to guarantee.
3. **A Mac carrying podman older than 5.7.0** — refused, with the message rewritten for this
   change. Check that the *right branch* fires: `command -v podman` under `/opt/homebrew/`, or a
   link into Homebrew's `Cellar` (Intel Homebrew's `/usr/local/bin/podman`), should offer
   `brew uninstall podman`; anything else should name the path and offer
   `sudo rm -rf /opt/podman`. *Expect:* the advice matches how podman actually got there. The old
   message said "open Podman Desktop and let it update itself", which was wrong for the `.pkg`
   this installer itself uses.
4. **Nothing is removed for them.** The message tells the student what to run; the script must not
   run it. Removing podman can destroy a `podman machine` VM and everything in it, and the message
   says so. *Expect:* after a refusal, `/opt/podman` and any existing machine are untouched.

*Not automatable, and not worth faking:* the shim tier can fake `uname -s` and a podman version,
so the refusal branch and its two-way message split **are** reachable there — what is not is
whether `podman machine` on a pre-5.0 podman would actually have worked. Nobody needs to find out
while the floor holds.

### The pinned `.pkg` digest, and the one edit that breaks it (#283)
`curl -f` catches a 404 and a cut-off transfer. It cannot catch a 200 carrying somebody else's
bytes — a hotel or campus wifi login page, or an intercepting proxy — and until #283 the
installer handed whatever arrived to `sudo installer -pkg … -target /`, which runs that package's
scripts as root. `install-cs193v.sh` already refuses that shape for the *tarball* by checking the
tree by name; a `.pkg` has no member to check, so a pinned SHA-256 is the only thing that can.

Two things were established while filing that issue, and both are worth not re-deriving:
**Gatekeeper never evaluates this download at all** — `curl` is not LaunchServices-aware and sets
no `com.apple.quarantine`, verified by downloading a file and finding no extended attributes on
it — and **`installer`'s own signature check is a trust check rather than an identity pin**: any
Developer ID passes, no team identifier is pinned, notarization is not consulted. So a digest
subsumes it, which is why no signature check sits beside the pin. The reasoning is recorded
beside the constant.

*Automated:* the mechanism is `25-installer.sh :: pkgsha:*` — a fake curl serves bytes the test
chose, a second tarball pins the digest of one of them, and five bodies (matching, same-length
but different, truncated, empty, and a captive-portal login page) are driven through the real
`install_podman`. The constant's shape, and its position relative to `sudo installer -pkg`, are
`10-static.sh :: pkgsha:*`. **The pinned value is asserted by neither**, and cannot be: no
fixture knows what the real package hashes to. `00-release-gates.sh ::
pkgsha:<arch>:the-pin-is-the-published-digest` compares each pin against podman's own `shasums`
asset, and that gate is not in the default run. **There are two pins since #350** — arm64 for Apple
Silicon, amd64 for Intel, which is held on the 5.8 line because Podman 6 does not run on Intel —
and each is bumped with its own version.

*The edit that will actually break this,* and the reason the release gate exists: **bumping a
`PODMAN_MACOS_*_VERSION` without the `_SHA256` beside it.** Nothing in the default suite goes red —
the shim cases read the URL out of the installer, so they follow the bump — and the symptom on a
student's Mac is a digest refusal on a perfectly good network. When you bump a version, bump the
`_SHA256` beside it, then run `run-tests.sh --tier release`:
```sh
v=6.0.2; a=arm64          # or, for the Intel pin: v=5.8.7; a=amd64
curl -fsSL "https://github.com/containers/podman/releases/download/v$v/shasums" \
  | grep "podman-installer-macos-$a.pkg"
```
**The Intel pin moves only within 5.8**, and it needs one more thing than a digest: a run on an
Intel Mac on the *oldest* macOS the Intel floor admits (`INTEL_MACOS_MIN`), with
`/opt/podman/bin/vfkit --version` succeeding. 5.8.5 moved the bundled vfkit to a build whose Mach-O
header claims macOS 26.0; it runs on older macOS only because it weak-links everything newer than
macOS 12, and nothing offline can see a future build get that wrong. After **2027-06-07** there is
no supported podman for Intel Macs at all — that date is the conversation about whether Intel stays
supported, and it is recorded here and beside the pin rather than as a gate, because the only ways
to clear a gate on it would be dropping Intel or editing the date.
`-L` is not optional there: a release download URL is a 302 to the asset CDN, and without it curl
writes an empty file and exits 0. Once, against the bytes rather than the claim:
```sh
curl -fL -o /tmp/p.pkg \
  "https://github.com/containers/podman/releases/download/v$v/podman-installer-macos-$a.pkg"
shasum -a 256 /tmp/p.pkg
```
Note that the gate reports a **named skip** rather than a pass when GitHub does not answer, so a
run showing `SKIP pkgsha:<arch>:the-pin-is-the-published-digest` has not confirmed that pin.

*What a person on a Mac should check, in order:*
1. **The pin is right for the bytes GitHub really serves.** On a Mac with no podman, on a good
   network, run the installer. *Expect:* no digest message, and the install completes. This is
   the only check that closes the gap between "the pin equals what podman published" and "the
   pin equals what the CDN delivered".
2. **The refusal is reachable, readable, and inside its box.** Edit a local copy's pin for that
   Mac (`PODMAN_MACOS_ARM64_SHA256`, or `_AMD64_` on Intel) to `$(printf x | shasum -a 256 | cut -d' ' -f1)` and re-run. *Expect:*
   the STOP box with every line inside its borders, the download block closed above it rather
   than overdrawing it, `/opt/podman` untouched, and both digests in
   `${TMPDIR:-/tmp}/cs193v-setup.log`. `pkgsha:the-box-is-gone-before-the-refusal` asserts the
   third of those against a pty; the rest is a judgement about whether the wording reads as "try
   a different network" rather than "your computer is broken".
3. **Nothing is left behind.** After a refusal, `ls "${TMPDIR:-/tmp}"/podman.*.pkg`. *Expect:*
   nothing — 71 MB nobody will ever look at is not a thing to leave in a student's temp
   directory.
4. **The hash is not slow enough to need a caption.** The meter sits at 1/2 while it runs.
   *Expect:* well under a second — measured 0.07s with `sha256sum`, 0.27s with `shasum`, 0.07s
   with `openssl` on the 71 MB package. If it is ever visibly slow the block needs a third phase,
   which is a `setup_meter_start 3` and a catalogue key, not a tweak.

*Not automatable, and not worth faking:* whether a real captive portal's reply arrives as a 200
at all — some answer 302, which `-L` follows, and that lands on the download arm rather than this
one.


### §1.3 — bash 3.2 on macOS
`bash --version` (expect 3.2.x), then run the installer with `/bin/bash` explicitly, and run
`.private/tests/run-tests.sh --tier static,unit,shim` — the suite is bash 3.2-compatible on purpose
so it can run here. Install `brew install coreutils shellcheck` first, or the preflight will refuse
with exit 78 and tell you the same thing.

*Do NOT set `LC_ALL=C` while doing this, and do not `brew install bash`.* Both make the run look
healthier than it is: bash 5 hides every 3.2 defect in the product, and `LC_ALL=C` hides every
locale-dependent one — the launcher dropping a `container.args` line with a non-UTF-8 byte, and
`"$var█"` parsing as `var<byte>` under `set -u` (GitHub #120), were both invisible under it.
*Expect:* no `mapfile`, associative-array or `${x,,}` errors.

### §1.4 — the install tier on a Mac, where the SELinux door asks the wrong kernel (issue #119)
Predicted, not measured, and cheap to check if anyone runs `--tier install` on a Mac. Both
`VT_SELINUX` in `lib/shared.sh` and the `label=disable` arm in `machine_flags` interrogate **the
machine the suite runs on** — and on macOS that is Darwin, where `selinuxenabled` does not exist,
so the flag is withheld. But the containers do not run on Darwin: they run in the `podman machine`
VM, which is Fedora CoreOS and ships SELinux **enforcing**. So a Mac should reproduce #119's
original failure exactly, with the door confidently reporting no SELinux to satisfy.

*Expect:* `nest:a-container-really-starts-inside` red, carrying crun's
``mount `proc` to `proc`: Permission denied``, and the three build blocks reporting named skips.
If that is what happens, the door needs to ask the VM rather than the host on this platform, and
`nest:lsm-label-applied` is the recorded value that shows which kernel answered. Nothing else in
the suite is affected, because `VT_MOUNT_Z` is only wanted where a bind mount's host label matters
and on macOS the mount comes out of the VM either way.
*Automated on Linux:* the ban-list greps, plus a check that every empty-array expansion uses
the `${arr[@]+...}` guard — which is a **bash 3.2-only** failure that no Linux run can
surface (ERRORS.md A5). Running the suite on a Mac is what actually proves it.

**Also watch for a bare `"$@"` in a function that some caller invokes with no arguments.** Bash
before 4.4 treats `"$@"` and `"$*"` as *unset* when there are no positional parameters, so under
`set -u` — which every suite here sets — such a function aborts on this platform and returns
nothing. It is the same failure as the empty-array one and it is **not** covered by a grep: a bare
`"$@"` is correct in most of the places it appears here (`assert_ok`, `run_suite`), and only the
zero-argument call sites are wrong, which no static check can tell apart. `ours_containers` in
`80-launcher-live.sh` was written this way once; it takes one explicit optional word now, which is
the shape to prefer. On a Mac the symptom is a run of idempotency assertions comparing against an
empty string.

### §4.5 / §4.7 — Windows firewall and a real browser
On first port bind, note whether Windows Defender prompts. *Expect:* still no prompt, since a
loopback bind needs no exception — but the binding process changed from pasta to `ssh` and
Defender's rules are per-executable, so this must be re-checked rather than inherited. Record
the exact wording if one appears.
Then open `http://localhost:3000/` in the student's real browser. If `localhost` fails but
`127.0.0.1` works, record it — `localhost` may be resolving to `::1`.

**And the one that matters most on Windows:** run the server bound to the container's
`127.0.0.1` (no `--host`). The ssh client binds `127.0.0.1` *inside the WSL2 distro*, and the
browser is on Windows, so this depends on Windows' localhost forwarding reaching an
ssh-bound listener the way it reaches a pasta-bound one. `container.args` establishes it does
for pasta (podman#17972, #22562) and ssh binds the same way — but "binds the same way" is the
reasoning that made `--host-lo-to-ns-lo` fail on macOS, so it is unverified until someone
tries it. If this fails, the tunnel does not work on Windows and nothing should ship.

### §5.2 — macOS provider: libkrun vs applehv (Apple Silicon)
Run §A.7's ownership checks (`.private/tests/run-tests.sh --tier container -k files`) under **both**:
```sh
podman machine stop
CONTAINERS_MACHINE_PROVIDER=applehv podman machine init cs193v-test && podman machine start cs193v-test
# ...then again with libkrun (podman 6's default)
```
*Expect:* both work. Libkrun's virtiofs **enforces** permissions where applehv's is
permissive, and there are open reports of read-only bind mounts and `root nogroup` ownership
(`podman#28316`, `#27893`, `#27679`). Confirm `--userns=keep-id:uid=1000,gid=1000` resolves
it on both. **If libkrun fails, the install docs must pin applehv.**

**applehv is also the only provider an Intel Mac has** (#350): Podman 5.8 refuses libkrun on
amd64, and that is the line Intel installs. So the applehv half of this check is the Intel
student's everyday case, and §5.3 step 7 repeats it on an Intel Mac.

### §5.3 — Intel Mac  (#350)
Podman 6 removed Intel Mac support, so an Intel Mac installs **Podman 5.8** from
`PODMAN_MACOS_AMD64_*` and runs its VM on **applehv** (vfkit). Every decision the installer makes
on the way is in the shim tier — `25-installer.sh :: intel-mac:*`, `rosetta:*`, `brew-intel:*` —
and none of what those decisions lead to is. This is that half.

**Getting a branch onto the Mac without pushing it** (#280). The one-liner installs the
published release, so point the bootstrap at a tarball of the working tree instead:
```sh
# on the dev box, in the checkout -- tracked edits only, so `git add` any new file first
t="$(.private/tests/make-tarball.sh)"; echo "$t"
# copy "$t" and .private/install-cs193v.sh to the Mac: AirDrop, USB or scp
```
```sh
# on the Mac, with NO podman installed (the reset at the end of this section makes one)
CS193V_TARBALL="$HOME/Downloads/<the tarball>" /bin/bash ~/Downloads/install-cs193v.sh
```
*Expect* the `CS193V_TARBALL is set` banner first — it is what says which copy ran.

**0. Record the machine**, before installing, because the gate keys on exactly these:
```sh
sw_vers
sysctl -n hw.model machdep.cpu.brand_string kern.hv_support
sysctl -n machdep.cpu.leaf7_features | tr ' ' '\n' | grep -x PKU   # prints PKU, or nothing
sysctl -n hw.optional.arm64; echo "rc=$?"                          # expect an unknown oid
```
*Expect:* `kern.hv_support` is 1, and `hw.optional.arm64` is an *unknown oid*. `mac_cpu` accepts a
`0` just as well, but the fixture models the unknown oid, so a `0` is worth writing down.

**1. The install.** *Expect,* in order: `macos on x86_64`; no STOP box — unless step 0 printed
`PKU` and macOS is below 15.5, in which case the update box *is* the right answer: check it reads
well, update, and start again; the consent screen; a download of
`…/v5.8.7/podman-installer-macos-amd64.pkg`; no digest refusal; the VM created; the image built;
the smoke test; the app in `~/Applications`. **Record the cold build time**, beside Apple
Silicon's 242 s.

**2. What got installed.**
```sh
podman --version                  # 5.8.7
podman machine list               # VM TYPE applehv
/opt/podman/bin/vfkit --version   # RUNS -- see below
podman machine inspect --format '{{.Resources.Memory}} MB, {{.Resources.DiskSize}} GB'
```
**The vfkit line matters most below macOS 26.** The vfkit bundled since 5.8.5 declares macOS 26.0
in its Mach-O header; its imports say it runs on 13 and later — every Virtualization class newer
than macOS 12 is weak-linked — but nobody has watched it do so. If it fails with `Symbol not found`
or will not launch, write down which macOS, and the Intel pin falls back to 5.8.4 (vfkit 0.6.1,
which declares 14.0) with `INTEL_MACOS_MIN` following it.

**3. The environment.** `./cs193v`, then `cs193v doctor`. Start something on 5173 inside the
container (`python3 -m http.server 5173`) and open `http://localhost:5173` in the Mac's browser.
Edit a file under `projects/` from the Mac and check the container sees it. Double-click the app.

**4. Sleep.** Note `date -u` on the Mac and in the container, sleep the Mac for ten minutes or
more, wake it, and compare again. vfkit's guest clock stops while the host sleeps (podman#28345);
record the drift and whether it closes by itself within a minute.

**5. Memory.** During the build, note vfkit's memory in Activity Monitor. The VM-size policy in
`course-install.sh` was measured on libkrun only.

**6. Housekeeping.** If Homebrew is installed, `brew doctor`: the `.pkg`'s postinstall creates
`/usr/local/etc/man.d` as root, which on an Intel Mac is inside Homebrew's prefix.

**7. Optional — §5.2's ownership checks, on Intel.** They need a checkout, not the installed
tree (`.private/tests` is export-ignored): `git bundle create /tmp/cs193v.bundle <branch>` on the
dev box, `git clone -b <branch> /path/to/cs193v.bundle` on the Mac, `brew install coreutils
shellcheck` (§1.3), then `CS193V_INSTANCE=intel .private/tests/run-tests.sh --tier container -k
files`.

**If `machine init` or `machine start` hangs,** that is the PKU boot hang the gate exists to
prevent, on a Mac the gate let through — so step 0's output is the finding. Ctrl-C, then
`podman machine rm -f`: a machine left at `"Starting": true` makes the next run's `machine start`
fail quietly.

**To run it again on the same Mac:**
```sh
podman machine rm -f
sudo rm -rf /opt/podman /etc/paths.d/podman-pkg
sudo pkgutil --forget com.redhat.podman    # or the next run meets the stale-receipt case above
```

**And on any Apple Silicon Mac: the Rosetta shell.** Run the same bootstrap as
`arch -x86_64 /bin/bash ~/Downloads/install-cs193v.sh`, with the same `CS193V_TARBALL`. *Expect:*
`macos on arm64` and no Intel refusal; answer **No** at consent. Which package it would download
is `rosetta:downloads-the-arm64-package` in the shim tier — on a Mac that already has podman,
nothing is downloaded at all.

### A Mac restart: the launcher starts the stopped VM, and the window can close  (#495)
What `31-machine-start.sh` cannot do: a real VM and a real Terminal.app window. It holds every mode
against a fake VM that inherits what a real one would, and ptyrun's close stands in for Terminal's;
this is the check that the stand-ins are still honest. Measured once on 2026-10-12 (Apple silicon,
macOS 26.6.2, podman 6.0.2), recorded in `ERRORS.md` D17.

**It stops the shared VM**, which takes down every developer's running containers on that Mac. Check
`podman ps -a` for every instance first.

```sh
podman machine stop
# then open the CS193V app (or `./cs193v` in a Terminal window)
```

1. *Expect* "Starting the podman VM..." on one spinner line, then the course shell — and none of
   podman's own output (`podman machine set --rootful`, `podman-mac-helper`).
2. Note krunkit's pid: `pgrep -x krunkit`. In another window, ask Terminal what it thinks is running
   in the CS193V window — *expect* the session's own processes and **not** krunkit or gvproxy:
   ```sh
   osascript -e 'tell application "Terminal" to get processes of tab 1 of front window'
   ```
3. `exit` the session, so the app closes the window itself. *Expect* no "terminate running
   processes?" sheet, `podman machine inspect --format '{{.State}}'` saying `running`, and the same
   krunkit pid.
4. Launch again and close the window MID-SESSION. *Expect* the sheet to name only the session's
   processes; click **Terminate**. *Expect* `running` and the same pid.
5. `podman machine stop`, launch, and press **Ctrl-C** while "Starting the podman VM..." shows.
   *Expect* the launcher to exit and the VM to come up anyway: `running` a few seconds later.
6. *Expect* no unclean shutdown in any of it — the next boot's kernel log has no XFS recovery:
   ```sh
   podman machine stop; podman machine start
   podman machine ssh -- 'journalctl -k -b 0 | grep -c "Starting recovery"'    # 0
   ```
7. **On the slowest Macs the course supports** — an Intel Mac (vfkit, podman 5.8.x) and a low-memory
   Apple silicon one — time a cold start: `podman machine stop; time podman machine start`. The
   launcher gives the whole recovery 60 s and says "Still starting…" at 20 s; if a cold start there
   is near 40 s, revisit those numbers in `cs193v`'s `machine_bring_up`.

Leave the VM running afterwards, detached from every window:
`/usr/bin/perl -MPOSIX -e 'POSIX::setsid() or die; exec @ARGV' podman machine start`.

### A first install from a fresh macOS user: Ctrl-C and a closed window leave the VM up  (#543)
What `25-installer.sh :: vmshape:*, vmsurvives:*` cannot do: a real VM, a real Terminal window, and
the real three-caption block. The installer starts the VM through `machine_start_detached`, so the
VM is not in the installer's process group, which holds the terminal through the first
`--rebuild`.

**From a separate macOS user account**, so that the install is a true first one and this account's
VM, images and containers are untouched. podman's machines are per-user and `/opt/podman` is
shared. Creating the account needs an admin. **On an 8 GB Mac, stop this account's VM for the
duration** (check `podman ps -a` for every instance first), because two 4 GB VMs will not fit.

```sh
# on the dev account, in the checkout -- tracked edits only, so `git add` any new file first
t="$(.private/tests/make-tarball.sh)"; cp "$t" .private/install-cs193v.sh /Users/Shared/
```
```sh
# in the test account's Terminal
CS193V_TARBALL=/Users/Shared/<the tarball> /bin/bash /Users/Shared/install-cs193v.sh
```
1. *Expect* the `CS193V_TARBALL is set` banner, then the machine block. Its captions go
   *Downloading the virtual machine...* → *Initializing the virtual machine...* → **Starting the
   virtual machine...**, the bar reaches 3/3 only at `✓ created and started`, and there is no
   flicker, with the box's right wall straight.
2. During the first `--rebuild`, from a second window: `pgrep -x krunkit`, then
   `ps -o pgid= -p <that pid>`. *Expect* a pgid that is **not** the installer's
   (`ps -o pgid= -p $(pgrep -f course-install.sh)`).
3. Press **Ctrl-C** in the installer's window. *Expect* the installer to exit, and
   `podman machine inspect --format '{{.State}}'` to say `running`, with the same krunkit pid.
4. Run the installer again and let it finish. This is the re-run path: the machine exists, and it is
   already running. Open the CS193V app, then quit it.
5. `podman rmi -a -f`, then `podman machine stop`. The first leaves a real build to interrupt: with
   the image there, `--rebuild` is a two-second recreate. Run the installer again, and close its
   window mid-build: Cmd-W, then **Terminate**. *Expect* `running` from another window, with the
   krunkit pid it had during the build. This is the re-run path's own start.
6. Clean up as the test user: `podman machine rm -f`. Then delete the account, and start this
   account's VM again with `./cs193v`.

Run on 2026-10-18 (Apple silicon, 8 GB, podman 6.0.2, libkrun) with the main account's VM still
up. Every step matched what it expected.

### §5.4 — WSL `--name` and `--no-launch`
`wsl --install -d Ubuntu-26.04 --name CS193V --no-launch`
*Expect:* succeeds on current WSL. If `--name` is unsupported, the fallback is
`wsl --import` from a hosted rootfs, which changes the installer.

**The floor is WSL 2.4.4, and the 2.5.8 figure this section used to give was VOID.** It said 2.5.8
had been established by diffing `WSL_INSTALL_ARG_NAME_LONG` in `src/windows/inc/wsl.h` across tags
2.4.13 (absent), 2.5.7 (absent) and 2.5.8 (present) — and then overruled a maintainer comment
saying 2.4.4 on the strength of it. But **WSL was open-sourced AT 2.5.8**: at 2.4.13 and 2.5.7 the
repository's entire top level is `.github CODE_OF_CONDUCT.md CONTRIBUTING.md LICENSE README.md
SECURITY.md SUPPORT.MD diagnostics distributions img triage`. There is no `src/` and `wsl.h` 404s
at both tags, so "absent" meant *the file did not exist*. The maintainer comment was right.

2.4.4 is attested twice over: its release body carries "modern-distro: Implement `wsl --manage
<distro> --set-default-user`", "modern-distro: Implement install on double click" and "Don't set
the default UID if it's not in wsl-distribution.conf"; and Microsoft's build-a-custom-distro guide,
which documents `wsl.exe --install <distro> --name <name>`, states "This guide only applies to WSL
release 2.4.4 and higher." `--no-launch` is far older than either. Current stable is 2.7.13 — every
2.9.x build is a *pre-release*, reachable only with `wsl --update --pre-release` — so students are
comfortably above the floor and #217 did not raise it.

`--name` also rejects **legacy** Store distributions (`'--name' is not supported when installing
legacy distributions.`), so a fallback to `-d Ubuntu` on an old WSL would fail here too.

### `host` on macOS and WSL  (#358)
Inside the container, on a Mac and on a Windows machine:
```sh
host stanford.edu          # expect: "has address" and "has IPv6 address" lines
host nosuchname.invalid    # expect: "not found: 3(NXDOMAIN)"
```
*Why by hand:* `60-container.sh`'s `net:host-resolves` runs only where the suite does. On a Mac
the query is answered by gvproxy, which rebuilds A/MX/TXT answers itself and forwards AAAA raw.
On WSL it is answered by DNS tunneling, which hands it to Windows. Neither is the pasta-to-host
path that Linux measures. Don't demo `host localhost`: `host` skips `/etc/hosts`, so the answer
is the student's resolver's, and 1.1.1.1 and 8.8.8.8 say NXDOMAIN.

### install-cs193v-windows.cmd — what wine cannot answer
`.private/tests/run-tests.sh --tier windows` executes the whole file under wine's cmd.exe and
reaches every branch target in it. Read the count off
`record "windows:branch-targets-in-the-file"` rather than trusting this sentence: the suite
derives it by parsing the file, and this line is a copy. Three things it structurally cannot
settle, and one it should not be trusted on:

1. **LF vs CRLF.** cmd.exe reads batch in 512-byte chunks with a label scanner that assumes
   `\r\n`, so LF-only endings break `goto`/`call :label` *non-deterministically by byte offset*.
   Wine reads bare `\n` natively (`batch.c:259-266`), so a green wine run proves nothing.
   `25-installer.sh` asserts CRLF statically instead. *Verify once on a real box:* the file runs
   start to finish and every `goto` lands.
2. **`::` inside a parenthesized block.** Wine accepts it; real cmd.exe treats it as a label and
   errors. Measured. Also a static rule, for the same reason.

   **And `%~` inside a comment, which is the same family and cost a broken installer (#275).**
   Real cmd.exe performs batch-parameter substitution on `::` lines too, and an invalid modifier
   sequence is a hard parse failure on the first line of the run:

   ```
   The following usage of the path operator in batch-parameter
   substitution is invalid: %~ in the file.
   ```

   Measured on Windows 11 26200 on 2026-09-16. The offending text was a *header sentence about
   the construct* — "one `%~` in the whole file" — so the file's own documentation refused to let
   it start. `--tier windows` ran that same file **299 pass 0 fail** while real cmd.exe would not
   parse it, which is this section's thesis arriving in the worst possible place: prose. Now
   `cmdlint_bad_parameter_substitution`, read over the RAW file rather than over
   `_cmdlint_commands`, because the question is what cmd.exe can parse and cmd.exe does not skip
   comments. *Verify once on a real box:* the file starts at all. That is the whole check, and it
   is the one thing no green wine run can tell you.
3. **Every EFFECT.** Whether `wsl --install` really installs, whether the feature really needs a
   reboot, whether `--name` really works on the student's build. The suite fakes `wsl.exe`
   entirely, so it reaches every decision and no consequence. Since stage one now *downloads*
   stage two, three of those consequences are new and each one breaks every Windows student at
   once, so verify all three on a real box:
   - `wsl -d CS193V -e curl --version` — is curl in a fresh `Ubuntu-26.04` distro at all? If it
     is not, stage one installs it, so also check that
     `wsl -d CS193V -u root -e env DEBIAN_FRONTEND=noninteractive apt-get install -y curl ca-certificates`
     completes **without a password prompt and without any debconf question**. `-u root` is the
     whole reason no password is asked for; confirm that, do not assume it.
   - **`wsl.exe` passes the long `-e` command line through unmangled.** `fake-wsl.c` matches argv
     by `strcmp` and never parses it, so a green tier proves nothing about whether the real
     `wsl.exe` forwards `--retry 10 --retry-delay 3` to curl or eats `--retry` as its own. Check
     `wsl -d CS193V -e curl -fsSL --retry 10 --retry-delay 3 -o /tmp/x <url>` by hand.
   - **`raw.githubusercontent.com` resolves and is not blocked.** This is a NEW host: stage two's
     own tarball URL 302s to `codeload.github.com` instead. Try it from campus wifi and from a
     dorm room, not just from a staff machine. `00-release-gates.sh` fetches the URL, but only
     from wherever the release run happens.

   **And since #280 you can run all of that against your own working tree.** Every item above used
   to mean testing whatever is on `main`, because stage one fetches `install-cs193v.sh` from
   `raw.githubusercontent.com` and stage two then fetches the course tarball from GitHub — so a
   change you had not pushed was not in the thing you were testing. Two variables fix that, and
   both are read on the Windows box before anything is fetched:

   ```
   set CS193V_INSTALLER_URL=file:///mnt/c/Users/you/Downloads/install-cs193v.sh
   set CS193V_TARBALL=/mnt/c/Users/you/Downloads/course.tar.gz
   install-cs193v-windows.cmd
   ```

   Both values are LINUX paths — they are read inside the distro — and neither may contain a space,
   `&`, `|`, `>`, `^` or `%`, because the `.cmd` passes them bare. Build the tarball with
   `.private/tests/make-tarball.sh`, and copy both it and `install-cs193v.sh` onto the Windows drive
   first. `.private/README.md` has the full rules. The `--tier windows` cases `win-tarball:*` and
   `win-url:*` prove the two variables reach the command line; what they cannot prove — and what
   this list is for — is that the real `wsl.exe` and the real curl do the right thing with them.
4. **The Tier C strings** in `fixtures/wsl-messages.2.9.8` — `net.exe` is a closed component with
   no published exit-code contract, so its wording is third-party-attested only. The suite gates on
   its exit codes and matches prose loosely. *Verify once:* run `net session` elevated, unelevated,
   and with the Server service stopped, and compare. (`where.exe` was here too; the installer no
   longer calls it — see item 6 — so `fake-where.c` and its `WhereNotFound` row are retired.)
5. **Whether this computer can start a virtual machine at all** — the prerequisite this list did
   not have, and issues #112 and #114 are what its absence cost. #112: the installer said "WSL is
   installed", downloaded Ubuntu, failed at `CreateVm` with `HCS_E_HYPERV_NOT_INSTALLED`, and told
   the student their WSL was too old. #114: the pre-flight added to prevent that read
   `Win32_ComputerSystem.HypervisorPresent`, which on a VirtualBox guest reads **True** — measured,
   on `innotek GmbH / VirtualBox` with WSL 2.7.12 — so the same machine was waved through into the
   same download and given the same wrong diagnosis.

   **This item used to ask you to verify a pre-flight. There is no pre-flight.** A second one was
   added after #114 — import a throwaway distribution, ask whether it registered — and the check
   this list demanded is what killed it. Recorded because the measurement is the whole argument:

   > On a VMware guest with nested virtualisation (WSL 2.7.12, a working `CS193V` running as
   > version 2), `wsl --import` of a tarball of an empty directory is **refused** —
   > `Wsl/Service/RegisterDistro/WSL_E_NOT_A_LINUX_DISTRO`, nothing registered. A 2.3 MB minimal
   > rootfs on the same box imports in 2.05 s and registers. `wsl --import` validates the rootfs
   > at `RegisterDistro`, so an empty one is refused on **every** machine, and the gate answered
   > "cannot run a virtual machine" for the entire class. Both tiers were green throughout.

   That is exactly the shape this list warned about — "a gate never exercised in the state that
   mattered" — arriving a second time, one commit later. The diagnosis now lives at the two sites
   that actually fail, out of what `wsl.exe` itself printed. What is left to check by hand is
   smaller, and none of it can break every student at once:

   - **The refusal on a real no-VM box.** On a machine that genuinely cannot start a VM, confirm
     the create fails with Microsoft's own message and an `Error code:` line, that the installer
     prints `:novm` rather than `:distrofailed`, and that it does **not** claim the computer can
     run virtual machines or name `wsl --version`. The wine tier asserts all of this against a
     fake; what it cannot know is whether real `wsl --status` on such a box actually contains
     `aka.ms/enablevirtualization`, which is the token `%VMFAILPROBE%` matches. **If it does not,
     the refusal degrades to the generic one rather than breaking — but the specific message is
     the point, so verify it.**
   - **The second site.** Same box, but with the environment already present, so the create is
     skipped: confirm it still reaches `:novm` and never says the network is not up yet. This is
     the site #112's fix never reached.
   - **The `-d` scope chain, which is not transcribed.** `fake-wsl.c` prints
     `MessageEnableVirtualization` for a failing `wsl -d` call but deliberately no `Error code:`
     line, because nobody has captured one — reusing `--install`'s would be inventing it. Capture
     the real one on a no-VM box. If it carries `HCS_E_HYPERV_NOT_INSTALLED` too, that is worth
     recording in `wsl-messages` and the fake can then print the envelope.

   **What is no longer worth verifying, recorded so nobody re-adds it:** whether
   `HypervisorPresent` is `False` for each cause (#114 is the counter-example), whether
   `Get-WindowsOptionalFeature` is slow enough to need a "checking..." line, whether
   `bcdedit /enum '{current}'` prints the line when set, and what a working machine does with an
   empty rootfs (measured above — it refuses it). All of those probes are gone. The
   **BitLocker claim** — that `bcdedit /set hypervisorlaunchtype Auto` can trigger a recovery
   prompt — is still unverified and is now only historical: nothing offers that command, so
   `lib/cmdlint.sh`'s `cmdlint_bcdedit_writes` holds the line whether or not the claim is true.

6. **The resolution itself — that a binary planted in the download folder is not what runs.**
   Issue #125. The installer's working directory is the download folder, and cmd.exe searches that
   directory *before* `%PATH%`, so a `wsl.exe` sitting in `Downloads` was what ran. It used to run
   **as Administrator**, because the file required elevation; it now refuses an elevated run, so a
   planted program would run as the student — a smaller consequence and the same hole, over the
   same account, the same WSL environment and the same handoff that executes stage two. The
   `--tier windows` case `win-hijack:*` plants `hostile.exe` there
   under every name the installer calls and asserts none of them ran. That is a real gate — revert
   the `%SYS32%\` qualification and it goes red — but **wine is not Windows**: it appears to ignore
   `NoDefaultCurrentDirectoryInExePath`, which is precisely *why* the case can go red, and it says
   nothing about whether `%SystemRoot%\System32\wsl.exe` is the right path on a student's machine.

   *Verify once on a real box:* copy `C:\Windows\System32\hostname.exe` to `wsl.exe` beside the
   `.cmd`; **confirm `NoDefaultCurrentDirectoryInExePath` is unset in that shell first** — Git Bash
   and several dev shells set it to 1, and with it set the test looks clean whether or not the fix
   is there, which is how the first attempt at reproducing #125 came back negative — then run it
   **as yourself** and confirm the planted copy never executes and the install still completes.
   Right-click → Run as administrator is no longer the invocation to test with: it is refused
   before any external program is named, so it would pass this check vacuously.

   Measured while writing the fix, so the layout claims below are not guesses. On Windows 11 26200,
   `System32\wsl.exe` is the OS component (hardlinked into `WinSxS`) and is what a bare `wsl.exe`
   resolves to; `C:\Program Files\WSL\wsl.exe`, the MSI's copy, is **not** on `PATH`; and the Store
   app-execution alias under `%LOCALAPPDATA%\Microsoft\WindowsApps` sits *after* System32 and is
   per-user, so an elevated run may not see it at all. From the real `SysWOW64\cmd.exe`,
   `%SystemRoot%\System32\wsl.exe` is **missing** — WOW64 redirects System32 to SysWOW64, which has
   no `wsl.exe` — while `%SystemRoot%\Sysnative\wsl.exe` is found by `if exist`, launches, and
   accepts `cd /d`. That is what the `PROCESSOR_ARCHITEW6432` arm is for, and without it the fix
   would not be insecure, it would be broken.

   *Still unverified:* ARM64, where the same WOW64 reasoning should hold (`PROCESSOR_ARCHITEW6432`
   reads `ARM64` in an x86 process and `Sysnative` reaches the native System32) but no machine was
   available; and a machine where the WSL OS component is genuinely absent, which Microsoft treats
   as unrepairable by anything short of an in-place upgrade.

7. **That the install ends with exactly ONE closing message, and that it is the right one.**
   Issue #218. It used to end with two: `course-install.sh` printed the UNIX sign-off inside WSL
   — `cd …`, `./cs193v`, and no mention of `wsl -d CS193V` — and the `.cmd` then echoed its own
   block with the Windows instructions. The `.cmd`'s block is gone; `CS193V_WINDOWS=1` on the
   student pass makes `course-install.sh` print `[[finished.windows]]` instead of `[[finished]]`.

   **No automated tier can see this, and the reason is structural rather than an oversight.**
   `--tier windows` runs the real `.cmd` but fakes `wsl.exe`, so the installer never executes and
   there is no sign-off in its transcript to read; it asserts only that the variable is passed, to
   the student's pass and not to root's. `25-installer.sh` runs the real installer with the
   variable set and asserts every line of what it prints, but never runs the `.cmd`. The join
   between them — one message, in one terminal, in the right order relative to `pause` — exists
   only on a real Windows machine.

   *Expect:* after the student pass returns, the last thing on screen is the boxed
   `Setup finished.` block naming `wsl -d CS193V`, then a blank line, then `Press any key to
   continue`. Nothing between the two, and no second set of instructions.

   *Verify once on a real box, and do it twice:* once taking the default directory, and once
   choosing **Other** at the directory menu and typing a path that is not `~/cs193v`. The second
   run is the one that matters — the `.cmd`'s old block hardcoded `cd ~/cs193v` and a UNC path
   ending `home\student\cs193v\projects`, so a student who chose anything else was handed two
   paths that did not exist. Confirm the `cd` line, the `{{UNC}}` line and
   `{{DIR}}/projects` line all name the directory actually chosen, and that pasting the UNC path
   into Explorer opens it.

8. **That Windows really restarts setup after the reboot, and does it as the student.** Issue
   #275. The reboot arm now writes one value under
   `HKCU\Software\Microsoft\Windows\CurrentVersion\RunOnce`, named `CS193VSetup`, holding
   `%SystemRoot%\System32\cmd.exe /s /c ""<full path to the .cmd>""`. `--tier windows` covers the
   decision and one real consequence — `win-resume` runs the value the first run stored, through
   `startvalue.exe`, which is the same `CreateProcess` call Windows makes — but a wine prefix has
   no logon, no antivirus and no Fast Startup, so the following is unmeasured.

   **Do this one before writing any more code that depends on it.** *Does an HKCU RunOnce entry
   run with the student's ordinary token, or an elevated one?* On an **administrator** account
   (the interesting case; a standard user has no elevated token to get), add the value by hand,
   sign out, sign in, and have the relaunched script report `reg query "HKU\S-1-5-19"`'s exit
   code. *Expect:* non-zero, i.e. not elevated, so `:isadmin` lets it through. **If it comes back
   0 the design is wrong**: the resumed run would refuse itself at the top of the file, on exactly
   the machine the feature exists for, and the fix is not a message — it is a different mechanism.

   The rest, in the order they are cheapest to run:

   - **It fires, and then it is gone.** Reach the restart notice on a machine with no WSL,
     restart, and confirm setup opens by itself and finishes. Then check the value is absent —
     Windows deletes it before running it, so it should be gone even if setup then failed. Run the
     finished installer once more by hand and confirm it arms nothing.
   - **Restart is not Shut down.** Both notices say so. With Fast Startup on — the default — a
     shutdown is a hybrid one: the user session ends but the kernel session is hibernated, and
     Microsoft documents that pending servicing operations do not complete across it. *Check
     both:* does "Shut down, then power on" actually enable the WSL feature, and does the entry
     still fire? If shut-down works fine the sentence is merely harmless; if it does not, this is
     the row that says so.
   - **Antivirus.** A Run/RunOnce write is the textbook userland persistence technique
     (MITRE T1547.001), and this is the risk with no test and no measurement behind it. Confirm
     Defender leaves the value alone, and ask anyone with a third-party product to try it. The
     fallback wording in `:restartmanual` exists for whatever this turns up: the point is that a
     stripped entry costs one manual run and nothing else.
   - **A profile path with an ampersand in it.** `Tom & Jerry` is a legal Windows account name,
     and it is the case `/s` is in the value for. The wine tier **cannot** cover it: measured in
     the fixture on 2026-09-16, wine's own cmd splits at the `&` inside the quotes that `/S`
     leaves behind, where real cmd leaves them protecting it. Make such an account, download the
     `.cmd` into its profile, and confirm the resumed run starts.
   - **RunOnce's 260-character ceiling**, with a deep profile path. The write is read back, so a
     truncated or refused value should land on `:restartmanual` and print the manual wording —
     confirm that rather than a promise nothing can keep.
   - **The network wait, which no tier executes.** The loop lives inside `%PSNETWAIT%` and
     `fake-powershell.c` answers the whole call at once, so what is covered is the branch. Turn
     Wi-Fi off, reach `:makedistro`, and watch it print dots and then refuse with `:nonetwork`;
     turn Wi-Fi on mid-wait and watch it carry on. Then the one that matters: **pull the network
     so the first attempt hangs** rather than failing fast, and confirm a second attempt still
     happens. The attempt floor is conjoined with the deadline precisely for that case, and an
     `-or` there would restore the defect invisibly.
   - **`Invoke-WebRequest -Method Head` against `raw.githubusercontent.com` really answers 2xx**
     under Windows PowerShell 5.1. If it does not, the wait refuses every machine, so this is
     worth one command before shipping.

### Ubuntu's first-run setup, which no student meets any more (#217)
**The installer switches it off, and this section is now about checking that it stays off.**
`wsl --install -d Ubuntu-26.04 --name CS193V --no-launch` registers the distribution without
running anything in it, and the .cmd then moves `/etc/wsl-distribution.conf` aside — which is what
Ubuntu's `[oobe] command` is wired up through — before it downloads anything. So there is no
username to invent, no password, and no telemetry question. The account is `student`, created by
`.private/wsl-provision.sh` with a **locked** password.

The first-run experience it suppresses is Canonical's `/usr/lib/wsl/wsl-setup` (package
`wsl-setup`, named by `oobe.command`), **not** the old Store-era `Enter new UNIX username:`
prompt. What a student used to see on 26.04, kept here because it is what the suppression is
measured against:

```
Provisioning the new WSL instance CS193V
This might take a while...
                                       <- a silent cloud-init pause, can be many seconds
Create a default Unix user account: <windows username, pre-filled and editable>
New password:
Retype new password:
passwd: password updated successfully
Help improve Ubuntu! ... [Y/n/e]:     <- 26.04 ONLY; absent on 24.04 (wsl-setup 0.6.1)
```

*Verify, on a real install:* **none of those lines appear**, and nothing waits for input between
"Creating the CS193V Linux environment" and the success box. Then, from a cold start,
`wsl -d CS193V` — a **bare** launch, which is the one call that can still fire an OOBE — must
print nothing at all and drop straight to a `student@` prompt. Measured on a lab distro:
with the conf moved aside the bare launch is silent and completes WSL's handshake anyway, so
`RunOOBE` goes to 0 and the registry `DefaultUid` is left alone, which is why
`/etc/wsl.conf`'s `[user] default=student` is what decides. Also worth one look:
**Explorer browsing `\wsl.localhost\CS193V`** — the success box hands students that path, and
whether an Explorer visit can fire an OOBE has never been measured.

*And the one that used to be a hazard:* aborting the OOBE at the password prompt left an account
with no usable password, because `wsl-setup`'s `get_first_interactive_uid` found the uid `adduser`
had already created and skipped user creation. That state is off the shipped path now — nothing
runs `wsl-setup` — but the shape of it is exactly what the installer's own account probes refuse:
stage 1 stops on an environment holding an account it did not create, rather than adding a second
one. `--foreign-account` in `tests/win-sandbox.sh` drives that refusal.

*Unverified, and worth a look on a real machine:* whether a later `wsl-setup` package upgrade
restores `/etc/wsl-distribution.conf`. `RunOOBE` is 0 by then, so it should be inert — but it is
the kind of thing that reaches staff as a mystery rather than as a bug report.

### §5.5 — cgroup delegation in WSL
With `systemd=true` in `/etc/wsl.conf`: `.private/tests/run-tests.sh --tier container -k 60`
*Expect:* `kernel:cgroup-pids-max` reads a number or `max`, not an error. An unreadable value
means the rootless user got no delegated cgroup, so podman is managing no resources at all.
*Read this too:* `limits:pids-controller-is-delegated` answers §5.5 directly — `YES`, `NO`, or
`UNKNOWN` if the probe never ran — and it is measured from the disposable container's own
`pids.max` rather than inferred from an error message.
*Linux baseline:* readable, and `limits:pids-limit-actually-stops-forking` proves a limit still
applies when podman is asked for one. Where nothing is delegated that assertion SKIPs with its
reason and the record says `NO`, so a WSL run that cannot deliver delegation reports the fact
instead of a failure. (Before #184 the assertion named here was `limits:pids-limit-is-enforced`,
which passed whether or not the limit worked.)

### §6.1 / §6.2 / §6.3 — sleep, wake and clock drift (macOS, Windows)
Sleep the laptop for hours — ideally two days — then:
```sh
./cs193v                                              # must give a status in seconds, not hang
echo "host=$(date +%s) container=$(podman exec cs193v date +%s)"
```
*Expect:* a clear status within seconds; `podman info` is known to hang rather than fail
after a Mac wakes (`podman#21675`). Clocks within a couple of seconds; if minutes apart,
confirm `cs193v doctor` detects it and the offered VM restart fixes it. Also record whether
podman **self-corrected** on resume — if it does, the check may be unnecessary.
Then check `gvproxy` CPU: there are reports of ~400% after sleep (`podman#27279`).

**AND THE PORT SUPERVISOR, WHICH THIS IS THE ONLY PLACE TO TEST.** It calls `read -t 5` on the
watcher's stream and treats **six consecutive timeouts** as the watcher having stopped, on the
reasoning that a timeout is something a *running* process generates — so an hour asleep should
produce at most one, not twelve hundred. That reasoning rests on an assumption about bash that
only a real sleeping laptop can settle, and a Mac is the case that matters because the podman
machine VM's resume behaviour is the variable. Record which bash the launcher runs under, in the
shell that starts it — `cs193v` is `#!/usr/bin/env bash`, so Homebrew's bash wins if it is first
on `PATH`:

```sh
command -v bash; bash --version | head -1           # which bash the launcher will get
podman exec cs193v cs193v-portwatch --show    # must work, not report a dead supervisor
./cs193v doctor | grep dynamic                # must not say "not running"
podman exec -d cs193v python3 -m http.server 21500 --bind 127.0.0.1; sleep 5
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:21500/    # expect 200
```
*Expect:* no spurious `broken` state after the wake, and a port bound after it still becomes
reachable. If it did fire, the supervisor's log (`cs193v --dev-tunnel` names it as `suplog`) says
so, and the threshold in `TUNNEL_SUP_SILENCE_MAX` is what needs raising. The log must also show
no `protocol violation` (#340). On bash 5.2 or later — Homebrew's, or any WSL distro's — expect
one `a read timed out mid-stream; skipped N line(s)` line per wake: those versions check
`read -t`'s deadline against the wall clock, a wake steps it, and the first line after it is torn
and skipped. Under `/bin/bash` 3.2, expect none.

**A HALF OF THIS WAS NOT A QUESTION FOR A LAPTOP, AND WAS ANSWERED WRONG FOR AS LONG AS IT WENT
UNASKED (#244).** Until it was fixed, `sup_loop` decided whether a gap was a timeout or a closed
stream from `read`'s exit status — which is >128 from bash 4.0 on and **1** on the 3.2 macOS
ships, where a real EOF returns 1 as well. So the tolerance above was unreachable on every Mac,
`TUNNEL_SUP_SILENCE_MAX` was dead code, and the first five-second gap ended the supervisor for
the rest of the session. Any run of this step before #244 was measuring something that could not
have passed. That half is now settled in `12-run-timeout.sh`, which drives `dynports_read`
through all five read outcomes on whatever bash is running — so what is left for a real sleeping
laptop is the original question below, and only that.

Separately, and it is the underlying question rather than a symptom: block a `read -t 30` on an
empty fifo across a real lid close and record whether it fires on wake.
```sh
mkfifo /tmp/f; exec 3<>/tmp/f
time read -t 30 -u 3     # sleep the laptop NOW, wake it after an hour
```
*Expect, if the assumption holds:* it is still waiting on wake, or has just timed out once —
**not** that it timed out an hour ago. That settles whether bash's `read -t` charges suspended
time, which is what the six-timeout threshold rests on.

*Automated:* that every probe is timeout-wrapped and a hanging podman returns in ~14s with a
"not responding" message rather than looking frozen (`30-launcher-shim.sh :: hang:*`).

### §7.8 — terminal variety
Repeat §7.2, §7.3 and the colour check under macOS Terminal.app, iTerm2, Windows Terminal
and GNOME Terminal.
*Automated:* `TERM` whitelisting for kitty/ghostty/alacritty/wezterm/foot, and that a
forwarded `TERM` yields 256 colours where the bare `podman exec` yields 8.

### §7.9 — the tab keys, per terminal
**This is the one thing about the multiplexer that automation cannot settle**, because it is
a property of the student's terminal, not of the container. `65-tmux.sh` proves the
container *responds* to each key by injecting the bytes directly; it cannot prove the
terminal *sends* them.

In each of macOS Terminal.app, iTerm2, VS Code's terminal, Windows Terminal, GNOME
Terminal/Ptyxis:

| | Expect |
|---|---|
| `CTRL+T` | new tab. A plain control byte — should work everywhere, no exceptions |
| `SHIFT+LEFT` / `SHIFT+RIGHT` | switch tabs. Needs the terminal to send `CSI 1;2D`/`1;2C` rather than a bare arrow |
| click `+ NEW TAB` | new tab |
| click a tab | switches to it |
| `ALT+T`, `ALT+LEFT/RIGHT` | work only where Option/Alt sends Meta — see below |

**ALT is expected to fail on macOS out of the box**, and that is why it is not the only
key for anything. Terminal.app composes Option (Option+T types `†`) unless "Use Option as
Meta key" is ticked per profile; iTerm2 defaults left Option to Normal; VS Code needs
`terminal.integrated.macOptionIsMeta`; Ghostty, WezTerm and Alacritty all compose by
default. Record which of these still hold — the list was compiled from documentation, not
from hardware.

If `SHIFT+arrow` turns out not to be transmitted somewhere, that terminal is degraded but
not broken: `CTRL+T` still opens tabs and clicking still switches them. Note it here rather
than treating it as a release blocker.

### §7.10 — SHIFT+drag, per terminal (#61)
**This one cannot be automated even in principle**, and the reason is the mechanism itself: holding
Shift makes the terminal suppress mouse reporting and select the glyphs it has already drawn, so
nothing reaches tmux and there are no bytes for `65-tmux.sh` to inject. Its absence from the suite is
the feature working. What the suite *can* prove, and does, is the other half: no tmux gesture copies
anything and no clipboard sequence is ever emitted (`tmux-harness/clipprobe.py`).

Selection is the terminal's job because tmux can only reach a clipboard through OSC 52, and a
terminal is free not to implement it. **The machine this course is developed on does not** — measured
by hand, no container involved:

```sh
printf '\033]52;c;%s\a' "$(printf CLIPTEST | base64)"   # then check the clipboard
```

In each of macOS Terminal.app, iTerm2, VS Code's terminal, Windows Terminal, GNOME
Terminal/Ptyxis:

| | Expect |
|---|---|
| plain drag in the pane | nothing is selected, and the amber hint names SHIFT+drag |
| `SHIFT`+drag | the terminal's own selection appears |
| ...then that terminal's copy key (`CTRL+SHIFT+C`, `⌘C`) | the text pastes into another app |
| wheel back, then `SHIFT`+drag | selects the scrolled-back text on screen — **the gesture the whole design rests on** |
| plain drag inside `claude` | reaches the app; no hint appears |
| plain drag inside `nano` | behaves like any other pane: nothing selected, and the hint appears (#334) |
| the `printf` above | record whether this terminal implements OSC 52 at all |

**THE MODIFIER RISK THIS SECTION WARNED ABOUT HAS FIRED, TWICE (#122, #123).** What it said —
"`Fn` and `Option` are both used in the wild, and this list was compiled from documentation
rather than from hardware" — turned out to understate it. There is no single modifier:

| Terminal | Bypass modifier | How we know |
|---|---|---|
| **Terminal.app** | **none.** `Fn` works and is undocumented | measured, Terminal.app 470.2 |
| **VS Code, macOS** | **none** until `terminal.integrated.macOptionClickForcesSelection` | xterm.js source |
| **iTerm2** | **Option**, hard-coded. Shift *extends* a selection instead | docs + `PTYMouseHandler.m` |
| **Windows Terminal** | **Shift** | **measured, 1.24.11911 on Windows 11 26200** — under modes 1000/1006 a Shift+drag printed nothing and highlighted text, so the bypass is real and the hint's advice is right |
| GNOME Terminal, Ptyxis, Konsole, kitty, Alacritty, WezTerm, Ghostty, foot, Warp, xterm | **Shift** | each project's docs or source |

Terminal.app and macOS VS Code do not merely ignore Shift — they **encode it into the mouse
report (`Cb=4`) and forward it to tmux**, which is why the failure was silent rather than merely
useless. So the hint is now per-terminal: `files/cs193v-platform-messages` holds the table, `term_class()`
in `./cs193v` picks the row, and `cs193v-shell` applies it at claim time. The automated coverage
is `13-term-class.sh` (which row), `50-image.sh` (what each row says) and `60-container.sh` (that
it reaches the tmux server).

**What is still un-automatable is whether the modifier works on real hardware**, which is this
section's actual job. Per terminal, expect:

| | Expect |
|---|---|
| plain drag in the pane | nothing selected, and the hint names **your** terminal's modifier |
| that modifier + drag | the terminal's own selection appears |
| ...then the terminal's copy key | the text pastes into another app |
| wheel back, then modifier + drag | selects the scrolled-back text — **the gesture the design rests on** |
| **SHIFT+drag on Terminal.app or macOS VS Code** | an amber correction naming FN, **not silence** |
| SHIFT+drag anywhere else | the terminal selects; nothing reaches tmux, so no message |
| plain drag inside `claude` | reaches the app; no hint — and it now **selects**, see §7.11 (#307) |
| plain drag inside `nano` | behaves like any other pane: nothing selected, and the hint appears (#334) |
| **SHIFT+drag inside `claude`** | still reaches the app; **no correction interrupts it** |
| `cs193v doctor` | the `terminal` line names the terminal you are actually in |

**Two rows the suite cannot reach at all**, both worth confirming by hand:

- **A real triple-click.** `hx_multiclick` cannot promote to `TripleClick1Pane` — measured
  against tmux 3.6, three injected clicks resolve to `MouseUp1Pane`, shifted or not — so
  `S-TripleClick1Pane` is bound and unproven. A real triple-drag on Terminal.app is the check.
- **Keyboards with no `fn` key.** Common on third-party and desktop Mac keyboards, where macOS
  gates `Fn` on Apple vendor/product IDs. Those students get **View → Allow Mouse Reporting
  (⌘R)**, which is documented and keyboard-independent. Confirm the menu item is where
  `CONTAINER-DESIGN.md` says, and that toggling it restores selection mid-session.

Also worth recording per terminal: a selection made by the terminal returns a soft-wrapped line
**with** a newline at the wrap, because the terminal copies what it drew. tmux's own copy used to
return one unbroken line. Nothing can be done about that from inside the container.

### §7.11 — Claude Code takes the mouse: scroll, click, hover, drag (#77, #307)

The only part of #77 that cannot be automated, and it needs a **logged-in** session: everything
before Claude Code's REPL — sign-in, and the "Accessing workspace:" trust prompt — renders on the
main screen no matter which renderer is configured, so a probe run against a fresh container
measures the wrong thing. That confound cost two false readings while #77 was being diagnosed.

`./cs193v`, then in a tab: `claude`, `/login` if needed, and ask it for 100 lines of output.

| | Expect |
|---|---|
| the wheel, over Claude Code | **Claude Code's** conversation scrolls |
| the amber "SCROLLED BACK" banner | never appears while Claude Code is in front |
| Claude Code's own drawing | fills the pane, not a third of it |
| **hovering a "ran N shell commands" line** | the expand affordance appears (#307) |
| **clicking that line** | it expands (#307) |
| **clicking inside the prompt text** | the cursor moves to where you clicked (#307) |
| a plain drag inside Claude Code | **selects, and Claude Code's footer reads `ctrl+c to copy`** — and **no "copied … to tmux buffer" toast** |
| `SHIFT`/`FN`+drag inside Claude Code | the terminal's own selection, exactly as at a shell prompt |
| `ctrl+c` with that selection | copies — **and see the warning below about where it lands** |
| `ctrl+c` with a selection | does **not** interrupt the turn; measured true both before and after #307, so it is not a regression of it |
| resize the window mid-session | no flicker, no stale layout |

**THE THREE CLICK ROWS ARE #307 AND THEY REPLACE A ROW THAT ASSERTED THE OPPOSITE.** This table
used to read *"clicking a link or a button inside Claude Code | still works — only motion
reporting is off"*, marked as measured, and the Linux baseline below used to say every row
passed. It cannot have: `CLAUDE_CODE_DISABLE_MOUSE_CLICKS=1` put Claude Code in mouse mode
`"scroll"`, whose input loop discards every left-button event it receives, so nothing inside the
agent could be clicked on any platform from a33a9ba until #307. A by-hand check that tells the
checker to expect the broken behaviour is the manual equivalent of a vacuous test, and it is a
credible reason the bug survived several release cycles.

**The toast is still the one to watch for, and the lever has changed.** `copyOnSelect` defaults
to **true** in the fullscreen renderer; measured, the message reads *"copied N chars to tmux
buffer · paste with prefix + ]"*, and this configuration has no prefix key.
`files/entrypoint.sh` now turns `copyOnSelect` off instead of the env variable doing it — and it
**cannot** be a policy setting, because `copyOnSelect` is not in Claude Code's settings schema at
all: it is read from the global config, `~/.claude.json`, which is why a named volume and not
`/etc/claude-code/managed-settings.json` is where it lives. **If that toast comes back, the key
has stopped being read.** That is the dominant failure mode here: an upstream rename would be
*silently ignored* with no validation error, every file-level assertion in the suite would stay
green, and Claude Code auto-updates in this image. Nothing in the automated tiers can see it —
there is still no non-interactive readout of the renderer or the mouse mode (`claude config` is
not a subcommand, and `claude doctor` reports installation health and the settings fields it
rejected, which `50-image.sh` reads, but not which renderer or mouse mode a session picked).

**WHERE `ctrl+c` ACTUALLY PUTS THE TEXT, per terminal, and this is the residue #307 did not
fix (#318).** Claude Code copies with `tmux load-buffer -w -`, and `set -s set-clipboard on` plus the
`Ms=` override in tmux.conf forward that outward as OSC 52 — so it reaches the clipboard on
iTerm2, VS Code, Windows Terminal, Ptyxis, kitty, ghostty and foot, and **not on macOS
Terminal.app**, which does not implement OSC 52 (measured). On Terminal.app the toast therefore
claims a copy that did not happen, which is #66 arriving through the application. **Tracked as
#318**, and it is not fixable from inside the container: there is no setting for the transport and no way to correct
the string. Before #307 this path was unreachable, because a drag inside Claude Code was
discarded entirely — so confirm it per terminal and treat Terminal.app's answer as known.

Then the same wheel test with `codex`. **Since 0.157 the expectation is the same as Claude
Code's**: Codex's default TUI is fullscreen, so the wheel scrolls Codex's own transcript, no
SCROLLED BACK banner appears, and Codex uses the whole pane. Until 0.148 it was the opposite —
inline, tmux scrolled — and this section said so. Also try, and record per terminal:
- dragging inside Codex, and Codex's own copy (`/copy`). From source, Codex copies the way Claude
  Code does — `tmux load-buffer -w`, forwarded as OSC 52 — so expect the same per-terminal answer
  as the `ctrl+c` row above, Terminal.app included (#318);
- `FN`/`SHIFT`+drag, which selects only what is on screen, since the alternate screen has no
  scrollback behind it;
- `/tui` → Scrollback, then restart `codex`: it should print into the tab again, and the wheel
  should scroll tmux with the banner, as at 0.148;
- F8 (voice) with no audio device in the container: record what Codex says.

**Known, filed separately as #83:** `CTRL+T` is bound to "new tab", so Codex's own *"ctrl + t to
view transcript"* never reaches it (still bound to CTRL+T at 0.163). Do not report that as a
failure of this section. It costs less than it did: the fullscreen view scrolls the transcript
itself.

*Baseline, re-measured for #307 rather than inherited — macOS 15, Terminal.app, rootless podman,
image 2.1.225:* the three click rows and the hover row **pass**; the plain-drag row passes, with
the footer reading `ctrl+c to copy` and no toast; `FN`+drag then `CMD+C` copies **provided FN is
released before CMD+C** — holding it through the chord copies nothing, which cost a bad bug report
during this very check. **Not re-measured on Linux or WSL**, and the previous Linux baseline is
withdrawn rather than carried forward: it signed off a click row that cannot have passed. The two
rows to watch on another platform are still no flicker, which was the open question about running
an alt-screen renderer under this tmux, and no "copied … to tmux buffer" toast on a drag, which is
now the entire job of `copyOnSelect: false`.

**The wheel row is why this section exists**, because it is the one part of #77 that no test
reaches. `alt=1 mouse=1` off the shipped image proves tmux *forwards* the event and stops there;
"…and Claude Code then scrolls its own transcript" has no automated equivalent, so it has to be
re-checked by a person after a Claude Code update — and Claude Code auto-updates in this image.
The same goes for Codex, whose background server updates itself too. Codex's
readings are measured rather than expected: at 0.148, on a live logged-in session, its pane
reported `alt=0 mouse=0` and it drew 14 rows of 34; at 0.163, under this tmux.conf in a throwaway
container (an unusable API key to get past the login screen), `alt=1 mouse=1` with the default
TUI and `alt=0 mouse=0` with scrollback chosen in `~/.codex/config.toml`. Re-take them logged in.

### §9.3 — WSL teardown
`wsl --unregister CS193V`
*Expect:* removes the distro without touching any other. Confirm a pre-existing distro
still works.

### install-cs193v.ps1 — the one-liner, and what *nothing* can answer  (#299)

The section above says wine cannot settle three things about the `.cmd`. For the PowerShell
bootstrap the position is worse and worth stating bluntly: **no tier executes a single line of
it.** There is no Windows CI (`.private/README.md` records why there is no `.github/` at all),
wine's `powershell.exe` is a C fake that interprets nothing, and Windows PowerShell 5.1 needs the
.NET Framework CLR, which the wine fixture disables outright. `10-static.sh` will parse the file
if `pwsh` happens to be installed, and pwsh 7 is a different language runtime whose divergences
from 5.1 are not enumerated anywhere — constructs valid in 7 (`&&`, `||`, `??`, ternary) are hard
parse failures in 5.1, so a green result there is weaker evidence than it looks.

So everything below is a person's job. Items 1, 2 and 7 break **every Windows student at once**;
do those every release.

1. **It parses and runs at all under 5.1.** Paste the published line on a clean box. The
   precedent is not hypothetical: the `%~`-in-a-comment defect shipped a `.cmd` real cmd.exe
   refused to parse while `--tier windows` ran it 299 pass / 0 fail. A parse error in the
   bootstrap is that same shape, one file earlier.
2. **The window does NOT close on a refusal.** Paste from an *elevated* PowerShell. *Expect:* the
   refusal, the window still open, nothing in `%LOCALAPPDATA%\CS193V`, no download. `exit` inside
   text run by `iex` ends `powershell.exe` itself; the whole body is wrapped in `& { … }` so that
   `return` is available instead, and `ps1lint_exit` keeps `exit` out. This item is the only
   thing that checks the wrapper actually does its job.
3. **The CRLF conversion is byte-exact on the student's machine.**
   `(Get-FileHash "$env:LOCALAPPDATA\CS193V\install-cs193v-windows-<v>.cmd").Hash` against the
   working tree's digest. Fail-closed if the download is wrong — the pin refuses it — but the
   conversion happens *after* the pin, so a defect there is unguarded.
4. **AMSI / Defender.** `iex` hands the script text to the Antimalware Scan Interface before
   executing it, and on a signature match nothing runs and the student sees
   `ScriptContainedMaliciousContent`. We do not own the signature set and definitions update
   continuously, so a file that passed last month can be refused this month with nothing in the
   repo having changed. *Verify each release on a stock-Defender box with current definitions.*
   Nothing here can be automated: Defender's signatures cannot be shipped into a container. The
   structural defences are rules, not preferences, and live in `.private/README.md`: no
   `-EncodedCommand`, no `[Convert]::FromBase64String`, no `New-Object Net.WebClient`, no
   `[scriptblock]::Create` over downloaded text, no concatenation that assembles cmdlet names.
5. **`Invoke-WebRequest` reaches the host from campus wifi and from a managed laptop.** This is
   the measurement the choice of cmdlet over `curl.exe` rests on: curl does not read Windows'
   WPAD/PAC proxy configuration and the cmdlet does. If it turns out curl works everywhere the
   cmdlet does, the conversion in item 3 could be dropped — so this is worth measuring properly
   rather than assuming.
6. **The console is really inherited.** `pause` reads the keyboard under
   `Start-Process -NoNewWindow -Wait` from an `iex`'d block, in Windows Terminal, in conhost, and
   in the VS Code integrated terminal. `irm | iex` does not redirect stdin — the pipeline is an
   in-process object pipeline, not a file handle — but that is measured on one host, and the
   seventeen `pause`es downstream all depend on it.
7. **`%~f0` and the resume, on a profile path containing an ampersand.** Confirm the RunOnce value
   names `%LOCALAPPDATA%\CS193V\install-cs193v-windows-<v>.cmd`, restart, and confirm setup
   reopens and finishes. Then do it again on an account called `Tom&Jerry` — **no surrounding
   spaces**, which is the case that distinguishes a single `-ArgumentList` string from letting
   .NET quote separate arguments: .NET quotes an argument containing whitespace and not one
   containing an ampersand, so `Tom & Jerry` would survive the wrong implementation and
   `Tom&Jerry` would not.
8. **No `Zone.Identifier` on the written `.cmd`.** `Get-Item <path> -Stream *` lists only
   `:$DATA`. The mark is applied by the Attachment Manager on a browser's behalf, not by the .NET
   HTTP stack — that is the claim the `.cmd` header now makes, and this is its check.
9. **Two concurrent runs.** Paste the line while a `.cmd` from an earlier paste is sitting at a
   `pause`, and paste it while RunOnce is firing. The bootstrap writes to a temporary name and
   renames only after the digest matches, so it cannot corrupt a running batch file by byte
   offset — but two concurrent `wsl --install -d` calls are genuinely unmeasured.
10. **Execution policy really does not apply.** Confirm the one-liner works under `Restricted` and
    under a Group-Policy-set policy. "Execution policy governs files, not strings" is load-bearing
    for the whole design — it is why the launcher may be a `.ps1` at all — and it is asserted
    nowhere.

## The OS-native launchers  (#134)

Two artifacts, and they are reachable by automated tests to different depths.

The Windows shortcut is *generated* at install time by portable code — `install_win_shim` writes
a shim and copies an icon, and the `.cmd` half is checked as text — so 25-installer.sh covers the
generation on either platform. The macOS app is not generated at all: it is a **prebuilt,
ad-hoc-signed AppleScript applet committed at `.private/macapp/CS193V.app`**, and `install_mac_app`
only copies it and records the course directory beside it. That makes the install step portable
too, but the assertions that read *inside* the bundle need `lipo`, `codesign` and `osadecompile`,
so they are **Darwin-gated** and a Linux run does not see them. Run the suite on a Mac at least
once per change to the applet.

**What no test here can reach is what the two operating systems then do with what was written**:
LaunchServices, TCC, Terminal.app, Explorer and the Start Menu are all on the far side of the line
the suite stops at. That is this section, and §134.2 is the one it exists for.

**A known limitation to expect while testing, not a fault in your run:** while a session is live the
app is *blocked*, and macOS sends an already-running app a `reopen` rather than starting a second
instance — which a blocked applet cannot dispatch. So clicking the icon during a session does
nothing at all. Measured: the event is **dropped, not queued**, so an `on reopen` handler is not a
fix. Tracked as **#274**. It also means the session-in-use refusal cannot be provoked by
double-clicking twice; start a session by hand in a terminal first.

**Staff note: build on a Mac whose xattrs you have not polluted.** `cs193v.icns` once carried a
`com.apple.quarantine` set by **Preview**, and the builder copied it inside the signed bundle. Git
stores no xattrs so it never shipped, but `make-macapp.sh` now runs `xattr -cr` before sealing and
`applet:carries-no-extended-attributes` asserts the result.

Measured on macOS 26.6.2 while the work was done, and recorded so a later run can tell "differs"
from "broken".

### §134.1 — the applet, from Finder and from Spotlight
Run a real install on a Mac. Then, *without* using a terminal:

- `~/Applications` in Finder holds **CS193V Development Environment** with the course icon, shown
  at the same size as its neighbours — **not** shrunk inside a grey rounded square. A grey box
  means the artwork stopped carrying its own squircle and 100px gutter; `make-icons.sh` refuses
  that input, so it means the committed `.icns` was regenerated by something else.
- `⌘Space`, type `CS193` — it appears, and opens.
- It appears in Spotlight's **Apps** view. (There is no Launchpad to check: Apple removed it in
  Tahoe, which is why the Applications folder and Spotlight are the whole of the macOS story.)
- Drag it to the Dock and launch it from there once.

*Expect, each time:* a new Terminal window, the launcher's own output in it, a container shell.
**No Rosetta dialog** — and note what that is now worth. The first implementation was a shell
script named as `CFBundleExecutable`, which has no Mach-O header, so Apple Silicon offered to
install Rosetta; that was seen verbatim on a real Mac. The applet's executable is a genuine
universal Mach-O (`lipo -archs` → `x86_64 arm64`), so Launch Services reads the architectures out
of the binary and the two `LS*` workaround keys are gone. A Rosetta prompt here would mean the
committed bundle is no longer what it claims to be, which `applet:executable-is-a-macho` and
`applet:covers-both-architectures` should have caught first.

*Measured (on the superseded shell-script bundle, so re-confirm):* the whole chain worked —
`.app` → `do script` → a new window → `cd` into a course directory whose name contained both a
space and a single quote → launcher ran.

### §134.2 — the automation prompt, and who it is attributed to
**This is the check the applet exists to satisfy.** The first launch sends an Apple Event to
Terminal, so macOS asks once:
**"CS193V Development Environment" wants access to control "Terminal"**, with the reason from
`mac-app.automation-why`.

*Expect:* the prompt **names the bundle** and gives that reason, not generic wording. Click Allow;
the window opens. Quit and relaunch — **no second prompt**.

Then open **System Settings → Privacy & Security → Automation** and read the list.

*Expect:* an entry for **CS193V Development Environment**, holding Terminal.

*Measured, and this is why the implementation changed:* with the shell-script bundle, after a real
Finder double-click, that list held `sh`, `Terminal` and `gtimeout` and **nothing for CS193V**. TCC
keys the grant on the *responsible process*, which for a script bundle is the interpreter — so the
grant landed on `/bin/sh`, giving every shell script the student ever runs standing permission to
control Terminal, and `NSAppleEventsUsageDescription` was probably never shown at all. If `sh`
appears here instead of the bundle, the applet is not being treated as the responsible process and
the privacy regression is back.

**A prompt that does not fire proves nothing unless you got there from Finder.** Launching the app
with `open` from an already-authorised terminal lets TCC attribute the event to that terminal,
which already holds the permission. Only a double-click in Finder asks as the bundle.

*Measured 2026-09-15, and it passed:* the prompt named **CS193V Development Environment** with the
`mac-app.automation-why` reason, and Automation afterwards listed the app in its own right with no
new `sh` entry. An entry called plain **`applet`** may also appear — that is any osacompile applet
with **no `CFBundleIdentifier` and no `CFBundleDisplayName`**, since TCC then falls back to the
executable's filename and `osacompile` names every one of them `applet`. A throwaway test applet
produced exactly that, which is the negative control for `applet:plist-identifier-is-stable` and
`applet:plist-display-name-is-the-label`: without those keys our app would appear anonymously too,
and the student would be approving something unidentifiable.

### §134.3 — a second user account, which is the clean-machine proxy
TCC is per-user: `~/Library/Application Support/com.apple.TCC/TCC.db` is separate from the system
database. So a **fresh macOS user account on the same Mac** is a genuine stand-in for a student's
machine as far as §134.2 is concerned, with no cached grant to hide behind.

Create an account, log in, run a real install, and do §134.1 and §134.2 there.

*Expect:* identical behaviour, including the prompt, on an account that has never approved
anything. This is the closest available test to a clean machine; what it does **not** cover is a
Mac without the Command Line Tools, which would need a VM. That gap is recorded rather than closed
— it only matters if the applet ever goes back to being built on the student's machine, which it
should not.

### §134.4 — the window closes on a clean exit, and stays on a refusal
The applet hands the launcher a helper (`Contents/Resources/cs193v-run`) and blocks reading a
sentinel from a fifo; it closes the Terminal window only when the launcher exited **0**.

1. Launch, then `exit` the container shell normally.
   *Expect:* the Terminal window closes by itself, and `podman ps -a` shows the container
   `exited`.
2. Launch again while the first session is still up, so the launcher refuses fast.
   *Expect:* the window **stays open** with the refusal readable. A window that closes on a
   refusal has swallowed the error message the student needed, which is the whole reason the
   sentinel is gated on the exit status.
3. Suspend mid-session with `^Z`, then `fg` and `exit`.
   *Measured: `^Z` inside the environment never reaches the host shell at all* — tmux owns it, so
   the helper cannot be suspended by a student who fat-fingers it. The hazard is narrower than the
   design assumed; it is only reachable in the moment before the session attaches.
4. **Provoke a refusal and check the prompt's directory**, not just that the tab stayed. Start a
   session by hand in a terminal, then launch the app; the launcher refuses session-in-use.
   *Expect:* the tab stays, **and its shell is in the course directory**, so the
   `./cs193v --stop` the message tells you to run actually works.

**"Window" here means "tab", and that matters.** `do script` with no `in` parameter always makes a
new window; under macOS window tabbing each such window is its own `NSWindow` that Terminal merges
into one visual tab bar. So closing it takes only our own session. **Measured** with an unrelated
⌘T tab open beside it: that tab survived. The one way to get this wrong would be
`do script … in window 1`, which the applet does not do.

**Two defects found here by hand, both fixed, both now regression-tested:**

- *The tab landed in `$HOME`.* `do script` types at a login shell, which starts in `$HOME`, and the
  helper's own `cd` runs in a child — so every refusal left the student at a prompt where the
  launcher's own advice did not work. `messages.txt` says bare `./cs193v` in **twelve** places, all
  correct for someone who typed `cd DIR && ./cs193v` and all wrong for a tab we opened. The typed
  command now `cd`s first.
- *A failure before the fifo opened stranded the applet forever.* The helper `cd`'d before
  `exec 9<>`, so a moved course folder made it exit without ever becoming a writer, leaving the
  applet blocked in `open(2)` with **no writer, permanently** — measured at 15 minutes on a fifo
  with zero holders. And because a blocked applet cannot dispatch the `reopen` macOS sends to an
  already-running app, every later launch was a silent no-op: **the app was bricked until the
  process was killed.** The fifo is now opened before anything that can fail.

*Measured:* the block itself is sound. A `do shell script` sat on that read for **1531 s (25.5
min)** at ~0% CPU in state `S` with no timeout, woke on the sentinel, and **could still send an
Apple Event afterwards**. Teardown completes first: at 20 Hz sampling the ssh master died and the
forwarded port was released 250 ms before the close. Both verdicts were measured directly —
`exit 0` → `verdict=[ok]` → closed; `exit 1` → `verdict=[]` → left open.

*And the margin is much wider than that.* A second probe left blocked deliberately reached
**13 726 s (3 h 49 m)** with its log never gaining a second line — so AppleScript never ended that
block either, and it was still blocked when it was killed to tidy up rather than because anything
happened to it. All three numbers are floors, not limits — nothing was observed to end a block, so the 60 s and 120 s figures reported for
`do shell script` are not this. Consistent with the documented rule that `with timeout` governs
only commands sent to *other applications*, and `do shell script` is not one.

*What is still unmeasured:* a block spanning a full working day, or one crossing a sleep/wake
cycle. 3 h 49 m of continuous blocking is measured and is the longest a student session is likely
to run unattended, so this is close to closed. If a window is ever found still open long after its
container exited, that is the suspect, and the fallback is to ship the
applet without the auto-close — which is only a loss of the feature, not of §134.2.

### §134.5 — a reinstall does not re-prompt
Run the installer a second time and launch again.

*Expect:* **no new automation prompt.** The bundle is a committed artifact signed once at authoring
time, so every install copies the same bytes and the ad-hoc code identity — which is what TCC keys
on — does not move. (The superseded design compiled the bundle on the student's machine and would
have minted a fresh identity per install; a re-prompt was expected there and accepted.) A
re-prompt now means something is rewriting the bundle after it is copied, and
`mac-app:copy-is-identical-to-the-committed-bundle` should have caught it.

Also check the record the applet reads, since a reinstall rewrites it:
`~/Library/Application Support/CS193V/course-dir` holds the course directory, one line. Move the
course folder and launch.

*Expect:* the applet refuses with `mac-app.not-installed`'s wording rather than opening a tab into
nothing — **and leaves no process behind.** Check the Dock: the icon should disappear when you
dismiss the alert.

*This is what it used to do, and why the check changed.* The applet tested only whether the record
was non-empty, which is a pointer existing rather than anything being installed. A record pointing
at a folder the student had moved therefore sailed through to a tab containing two raw shell errors
and no CS193V wording at all:

```
cd: no such file or directory: /Users/htiek/Desktop/dev2-moved-by-the-student
…/cs193v-run: line 21: cd: …: No such file or directory
```

It now tests `test -x DIR/cs193v` — the launcher being there is what "installed" means — which
covers the moved folder, a path that is not a course tree, and a directory on an unmounted volume,
all with the same message, since re-running the installer is the fix for every one.

### §134.6 — a quarantined copy, which is the case the docs forbid
The app must only ever reach a student through the installer. Prove why:

```sh
cp -R ~/Applications/"CS193V Development Environment.app" /tmp/q.app
xattr -w -r com.apple.quarantine \
  "0081;$(printf %x "$(date +%s)");Safari;$(uuidgen)" /tmp/q.app
xattr -p com.apple.quarantine /tmp/q.app     # confirm it took
open /tmp/q.app
```

The value is the four semicolon-separated fields Gatekeeper reads — flags, a hex timestamp, the
agent name, and an event UUID — and `-r` is needed because the attribute has to be on the bundle
directory a browser would have written it to.

*Expect:* Gatekeeper refuses it. The bundle is ad-hoc signed and not notarized, and since Sequoia
there is no right-click → Open bypass for that, so the student would be stuck. Record what the
dialog actually says.

**`spctl -a` reports `rejected` for the installed copy too, and that is expected rather than
alarming** — measured on both copies, which are byte-identical and differ only in one xattr.
`spctl -a` *forces* an assessment; Gatekeeper only assesses files that carry quarantine. So the
verdict "would fail if assessed" and the fact "launches fine" are both true at once, and the
distinction between them is the entire argument for ad-hoc signing being enough here. Do not read
a bare `spctl` rejection as a defect.

*Measured 2026-09-15:* the quarantined copy was **refused, with an offer to move it to the Trash**
and no Open option. Worth noting which way that fails — Gatekeeper does not merely decline to
launch it, it invites the student to **delete** it. A student who obtained the `.app` outside the
installer would most likely throw it away and conclude the course software is broken. That is the
concrete cost behind the rule, and it is why the constraint is *"the `.app` must never be
distributed as a direct download"* rather than a mild preference.

*And the contrast, which is measured:* the tree the real bootstrap extracts (`curl` → `tar`)
carries **no xattrs at all**, so no `com.apple.quarantine` — `curl` does not set it, and only apps
opting into `LSFileQuarantineEnabled` do. Gatekeeper evaluates only quarantined files, so the
installed copy is never assessed. That is the entire reason the ad-hoc signature is enough here
and would not be enough for a download.

### §134.7 — the Start Menu entry
On a real Windows machine, after `install-cs193v-windows.cmd` finishes:

- **Exactly one** CS193V entry in the Start Menu, named *CS193V Development Environment*, with
  the course icon. The plain `CS193V` entry `wsl --install` created should be gone, and since
  #356 it should be gone even from a run that failed: see §134.11.

  **This check is what found #270, so look on disk and not only in the UI.** The two entries live
  in *different directories*, which is the whole of that defect:

  ```
  %APPDATA%\Microsoft\Windows\Start Menu\CS193V.lnk                            <- wsl --install
  %APPDATA%\Microsoft\Windows\Start Menu\Programs\CS193V Development Environment.lnk
  ```

  `wsl --install` also leaves an **empty `Programs\CS193V\` folder** beside its shortcut. That one
  stays: it renders nowhere, and it is not ours to delete. Seeing it is what made the installer's
  original guess — that the shortcut was in `Programs` too — look right for a release.

- `Win`, type `CS193` — it is found.
- The icon is legible at the size the Start Menu draws it. The wordmark goes to mush below about
  32px by design; what has to survive is the shape and the colour.
- Click it: a terminal opens **already inside the launcher**, with no typing.

*Expect:* no visible `wsl -d` step, no bare shell prompt first.

**And check *whose* Start Menu it is, which is the one thing no tier can reach.** `lib/wine.sh`
hardcodes a single profile and wine has no elevation at all, so nothing automated can tell the
invoking user's `%APPDATA%` from anybody else's. This is the Windows counterpart to §134.3's
second-account technique, and it is the check that found the elevation defect.

*Arrange:* one Windows 11 machine, two accounts — a **standard** user (not in `Administrators`)
and a separate **administrator**. Sign in as the standard user at the physical console. Note in
passing that UAC's *credential* prompt, which is what a standard user gets, looks almost exactly
like its *consent* prompt, which is what an administrator gets: that resemblance is why this went
unnoticed.

*Run it as yourself.* If WSL is absent, expect exactly one prompt — for the WSL step — and note
that answering it with the **administrator's** password is correct and expected here: the child
only turns a Windows feature on. After the restart, run it again.

*Expect, in the standard user's profile:*

```
C:\Users\<student>\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\CS193V Development Environment.lnk
C:\Users\<student>\AppData\Local\CS193V\cs193v.ico
```

*and the administrator's profile unchanged* — `C:\Users\<admin>\AppData\Roaming\Microsoft\Windows\Start Menu`
and `C:\Users\<admin>\AppData\Local\CS193V` gained nothing. Check `wsl -l -q` as **both** accounts:
`CS193V` appears for the student and not for the administrator. There is no machine-wide
registration to check — `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Lxss` holds only `MSI`,
`Plugins` and `DiskMounts`.

*Then the refusal.* Right-click → Run as administrator, supplying the administrator's password.
*Expect* an immediate refusal, and both profiles untouched.

**What this looked like before the fix, recorded as the negative control** so the refusal does not
read as speculative. Measured 2026-09-15: `wsl -l -q` reported the **administrator's**
distributions, so `goto havedistro` skipped creation; stage two ran inside the **administrator's**
`CS193V` — evidence was the mtimes of `/home/student/.cs193v-enter` and `.cs193v-icon.ico` in it;
`%PSDEL%` deleted the **administrator's** `Start Menu\CS193V.lnk`; the `.lnk` and `cs193v.ico`
landed in the **administrator's** profile, owned by `BUILTIN\Administrators`; and the run exited
**0**, printing `finished.windows-shortcut`. The student's account got nothing at all.

**Also measure the Mark of the Web, which decides what the course instructions say.** A
browser-downloaded copy carries a `Zone.Identifier` stream (`[ZoneTransfer]`, `ZoneId=3`) and
Windows then refuses to run it from a double-click; launching it by full path works. Confirm both,
and confirm the stream is present in the first place — `Get-Item <file> -Stream *` — because
clearing it once makes every later attempt look fine.

### §134.8 — does the deleted entry stay deleted
Run `wsl --update`, reboot, and look at the Start Menu again.

*Expect:* still one entry. **Answered from WSL's source, and still worth the one look** (#356).
At WSL 2.7.14 and on master, the distribution shortcut is written only by the registration path
(`_ProcessImportResultMessage` in `LxssUserSession.cpp`). It is not rewritten by `wsl --update`,
a service start, a launch or `wsl --manage`. The only other evidence ever found, microsoft/wslg#484,
is about WSLg *GUI-app* links regenerated by a running plugin, which is a different mechanism. If
the plain entry comes back anyway, the choice to delete it rather than rename the distribution
reopens. The decision is recorded beside `%PSDEL%`'s definition in `install-cs193v-windows.cmd`.

### §134.9 — a course directory the student chose
Both platforms, taking `choose_dir`'s **type a path** option, with a space in the name.

*Expect:* the shortcut lands in that directory, and on macOS `course-dir` records it verbatim so
the app follows. This is #218's defect one layer down — a hardcoded path is right until somebody
takes that option — and it is why 25-installer.sh runs its cases against a directory called
`course dir with'quote`.

### §134.10 — closing the window still stops the container
The #41 invariant, re-checked through the new entry point rather than a typed launcher, because
the process shape is not the same: `do script` types the helper at an interactive login shell,
and the Windows shortcut runs it under `bash -ic`. In both, `login` is the sole session leader and
the launcher is a foreground job — **not** the session-leader shape `70-sighup.sh` §1c builds.

Launch from the app, then from the shortcut, and each time close the window with the mouse
(⌘W / the X, **not** `exit`). Then `podman ps -a` and `cs193v doctor`.

*Expect:* container `exited`, tunnel down, no host ports held. Terminal raises its "terminate
running processes?" sheet first; that is expected and not caused by this work.

#170's fix is on `main`, so a dirty teardown here is now a finding rather than a known bug. Its
writeup gives the discriminating fields (`note_rc`, `state_len`, `pid_len`; clean is 0, 7, 4).

### §134.11 — a run that stops part-way leaves no plain entry  (#356)
The plain `CS193V` entry `wsl --install` writes is deleted straight after the create, and again
first thing on a re-run. It used to be deleted only at the end of a successful run, so every
failure in between left a Start Menu entry that opens a bare root shell. A student opened that
entry believing it was the development environment. The wine tier drives every failure arm. This
section checks the one thing it cannot: that real WSL's entry is gone from a real Start Menu.

*Arrange:* a Windows account with **no `CS193V` environment**. Use a different account or a VM
from any machine whose `CS193V` hosts this test suite. Make a local copy of
`install-cs193v-windows.cmd` and change one character of `STAGE2_SHA256`, which drives the run to
`:digestmismatch` after the environment has been created. Run that copy.

*Expect:*
- The run refuses with *not the file this installer expects*.
- `wsl -l -q` lists `CS193V`: the environment really was created, so its entry really was written.
- **No** `CS193V` entry in the Start Menu. Check both All apps and `Win`, type `CS193`, and on
  disk: no `%APPDATA%\Microsoft\Windows\Start Menu\CS193V.lnk`.

*Then* run the unmodified file. It takes the re-run arm, and you should see exactly one entry
afterwards, *CS193V Development Environment*.

*If the plain entry survives the first run,* `wsl --install` wrote it somewhere `%PSDEL%` does not
look. Find it with `dir /s "%APPDATA%\Microsoft\Windows\Start Menu\CS193V.lnk"`. That is #270's
shape, and the fix is a path in `%PSDEL%`, not a change of order.
