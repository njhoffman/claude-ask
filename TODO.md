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
