# ai-ask task list

Open work on ai-ask. Every item carries a priority, `(p1)` high, `(p2)`
normal or `(p3)` low, and a category: `[bug]`, `[feature]`, `[refactor]`,
`[docs]`, `[test]`, `[chore]` or `[perf]`.

Reviewed: 2026-12-31

## 1. Open issues

- [x] **Ctrl-C and Ctrl-\ tests fail under `--jobs`** (p2) [test] (added 2026-11-27) (done 2026-12-31 04:30)
  With GNU parallel (`just test`'s default, one job per core), six tests fail every time: chat
  "Ctrl-C stops the answer", pty "Ctrl-C still stops an answer", "Ctrl-\ at the prompt ends the
  chat", the two `/yank after Ctrl-C` cases and `/retry after Ctrl-C`. They pass with plain
  `bats` or `TEST_JOBS=1` (checked 2026-11-27, with and without test-progress, which 0.16.2 routes
  `just test` through). parallel leaves SIGINT alone (its jobs only ignore SIGALRM), so look at
  how the interrupt reaches the chat under parallel: process groups, or which pty is the
  controlling terminal.
- [x] **`just lint` fails with shellcheck 0.11** (p2) [chore] (added 2026-12-31) (done 2026-12-31 04:30)
  Four SC2329 notes ("function is never invoked") in `bin/claude-ask`, near lines 3013, 3030,
  3722 and 3745. CI's older shellcheck does not have the check, so only local runs fail. Confirm
  each is called indirectly (`bind -x`, traps) and disable SC2329 there, or remove it if dead.
- [x] **A release is published without its tests passing** (p2) [chore] (added 2026-12-31) (done 2026-12-31 04:30)
  0.16.2 was released with `VERSION` and `CLAUDE_ASK_VERSION` apart while CI failed on that
  commit: `.github/workflows/release.yml` only compares the tag with `VERSION`. Compare
  `bin/claude-ask --version` there too, or run the suite before publishing.
- [x] **`--help` does not follow help-format v1, and there is no man page** (p2) [feature] (added 2026-12-31) (done 2026-12-31 04:39)
  It starts with a blank line, has the usage on the heading's line and `Options` for `Switches`,
  and examples without explanation lines; no `manpage` command exists. Bring it in line, with
  the help, man page and completions made from one list, which would also end the repeated
  lists in the completion heredocs.
- [x] **README leaves out some options** (p3) [docs] (added 2026-12-31) (done 2026-12-31 04:30)
  `--no-stream`, `--save-raw`, `--demo-themes` and `--demo-output` are only in `--help`.
- [x] **Dependabot's bats-action 4.1.0 PR is open since November** (p3) [chore] (added 2026-12-31) (done 2026-12-31 04:30)
  PR #1. Rebase it once 0.16.3 is pushed, since CI on main fails until then; then merge or close it.
- [x] **"blocks still show one at a time" fails on a busy machine** (p3) [test] (added 2026-12-31) (done 2026-12-31 11:20)
  `test/pipes_and_files.bats`, "with time between them": it counts on 0.3s between the stub's
  lines against `CLAUDE_ASK_RENDER_EVERY=100`, and failed once at a load of 37 on 8 cores (5 of
  5 passed alone). Since 0.17.0 a failure in CI also holds up the release. Give it more room, or
  have the stub wait for each pager run instead of a fixed time.
- [x] **Config file and a second provider, Groq** (p1) [feature] (added 2026-12-31) (done 2026-12-31 09:37)
  A settings file with every default, written by the first run, and `-p`/`--provider` (`claude`
  or `groq`) with its own model and effort settings. Groq's stream is translated to the events
  `claude` sends, so the parser, the bar and the session files are shared.
- [x] **A question over 128 KB is answered but not saved** (p2) [bug] (added 2026-12-31) (done 2026-12-31 09:37)
  `save_session` passes the question to `jq` with `--arg`, and Linux allows 128 KB for one
  argument (found by piping in 200 KB): no session file, so `-r` cannot continue it. Use a file.
- [x] **Rename the project to ai-ask** (p1) [feature] (added 2026-12-31) (done 2026-12-31 09:38)
  `ai-ask` is the command, `claude-ask` and `groq-ask` are it with `--provider` set. Move the
  saved sessions, usage log, config and history, and keep the `CLAUDE_ASK_*` variables working.
- [x] **Terminal and Ctrl-C tests can fail on a busy machine** (p3) [test] (added 2026-12-31) (done 2026-12-31 11:20)
  Also "Ctrl-C stops the answer", "a paste arriving in pieces" and "the width comes from", at a load of 28.
  `test/pipes_and_files.bats`: failed once in a full run at a load of 23 on 8 cores, passed on
  retry and 15 of 15 alone. The pty helper's output had no bar; perhaps it ends before reading all.
- [x] **Groq's web search and code execution** (p3) [feature] (added 2026-12-31) (done 2026-12-31 11:38)
  `gpt-oss` takes `tools: [{"type": "browser_search"}, {"type": "code_interpreter"}]`, run on
  Groq's side. Could be a `tools_groq` setting. Find out first how they are billed, since the cost
  shown is worked out from tokens alone.

## Sessions and saved files

- [x] **Runs at the same time lose each other's sessions** (p1) [bug] (added 2026-12-31) (done 2026-12-31 14:25)
  Six runs of one question at once left one session file, not six: `unique_session_name` picks a
  name that is only taken by the later `mv -f` in `save_session`. Four `--resume=ID` runs at once
  on a one-turn session gave 4 turns, not 5: each reads the file, adds its turn and overwrites.
  Claim a new name with `ln` or `noclobber`, and lock the session (or read it again) for a turn.
- [x] **An interrupted run leaves the piped input on disk** (p2) [bug] (added 2026-12-31) (done 2026-12-31 14:25)
  Ctrl-C or TERM while `read_piped_input` waits leaves `ai-ask-input.XXXXXX` in
  `$XDG_RUNTIME_DIR` (or `/tmp`) with what was piped so far: the cleanup trap is only set later.
  Set a trap before the file is made, or make `RUN_DIR` first and put it there.
- [x] **`groq-ask -r` is slow with many Claude sessions** (p2) [perf] (added 2026-12-31) (done 2026-12-31 14:25)
  `newest_session_of` starts a `jq` for each file until one matches: 6.9s with 1,000 newer Claude
  sessions, against 0.5s for all of `--history`. Read the providers with one `jq`, as
  `history_records` does, with its fallback for a file that is not JSON.
- [x] **`session_dir=~` makes a directory called `~`** (p3) [bug] (added 2026-12-31) (done 2026-12-31 14:25)
  The setting's pattern takes `~` and `~bob/x`, but only `~/` is expanded, so sessions go to
  `./~` in the current directory. Both are refused now.

## Groq

- [x] **An odd tool call from the model loses the whole answer** (p1) [bug] (added 2026-12-31) (done 2026-12-31 14:25)
  In `GROQ_STREAM_JQ`, `tool` trusts the types in `executed_tools`. A `browser.open` with
  `"cursor":"0"` (a string), `arguments` that is an object, or `search_results` that is a list
  stops `jq`, so the answer after it is not shown. The model writes the arguments, so check the
  types, and let a failed `tool` skip that tool only. Test each of the three.
- [x] **A failed Groq request blames `claude`** (p2) [bug] (added 2026-12-31) (done 2026-12-31 14:25)
  When `groq_stream` fails without a result, `ask_once` prints "claude exited with status 5",
  since it always names `CLAUDE_BIN`. Name the provider.
- [x] **`-r --claude-arg` says nothing with a Groq session** (p3) [bug] (added 2026-12-31) (done 2026-12-31 14:25)
  Without `-r` it is refused ("only for --provider=claude"); with `-r` the check is skipped and
  the argument ignored. Check again once `resume_session` knows the provider.
- [x] **Fast answers can show later than they arrive** (p3) [perf] (added 2026-12-31) (done 2026-12-31 14:42)
  Each piece of text costs about 2.6ms (4,000 took 10.3s with a stub that does not wait), so about
  400 a second is the most. Measure with a real Groq answer first; if it lags, join the pieces
  already waiting before parsing or drawing.
  Measured: a 4.7s answer took 11.7s. Most was `trim_blank_ends`, slow on long colored text.
- [x] **Offer to wait when Groq's rate limit is hit** (p3) [feature] (added 2026-12-31) (done 2026-12-31 14:42)
  A search used 7,300 of the free plan's 8,000 tokens a minute, so the next question often fails.
  Show how long to wait when the reply says so, or wait and ask again once in a chat.

## Options and settings

- [x] **`--prune 08d` fails, and `010d` means 8 days** (p2) [bug] (added 2026-12-31) (done 2026-12-31 14:25)
  Numbers with a leading zero are read as octal: `--prune 08d` stops with "value too great for
  base", and `--prune 010d` would delete sessions from 8 days on, not 10. `--session 08` and
  `AI_ASK_COLUMNS=080` print the same bash error. Use `10#` where a number comes from outside.
- [x] **A bad `AI_ASK_RENDER_EVERY` ends the run mid-answer** (p3) [bug] (added 2026-12-31) (done 2026-12-31 14:25)
  `abc` gives "unbound variable" after the first block, and the turn is not saved. Check it at the
  start, as `AI_ASK_COLORS` is.

## Install, docs and CI

- [x] **Uninstalling from one checkout removes another's completions** (p3) [bug] (added 2026-12-31) (done 2026-12-31 14:25)
  `scripts/install uninstall` leaves a command that points elsewhere alone, but still deletes the
  completions and man page. Skip those too in that case.
- [x] **CLAUDE.md's list of chat commands is out of date** (p3) [docs] (added 2026-12-31) (done 2026-12-31 14:25)
  The "Chat and resume" note lists the `/word` commands without `/provider` and `/tools`. Point at
  `CHAT_COMMANDS` instead of repeating it.
- [x] **Close Dependabot's PR #1** (p3) [chore] (added 2026-12-31) (done 2026-12-31 14:42)
  `main` already has bats-action 4.1.0, which is all it changes, but the PR is still open.
