# ai-ask

Ask Claude, or an open model on Groq, a question in the terminal. `ai-ask` runs
`claude -p --output-format stream-json` (or calls Groq's API) and streams the answer, word by word or
through a pager block by block, with a status bar (model and version, effort, tokens, cost, time)
drawn just below the
text as it arrives; the final bar stays under the answer.

```sh
ai-ask "Explain git rebase"          # ask once
ai-ask                               # chat: a "> " prompt after each answer
ai-ask -i "Explain git rebase"       # ask, then keep chatting
ai-ask -r "And with --onto?"         # follow up in the most recent session
ai-ask -r                            # continue the most recent session as a chat
ai-ask --resume=3                    # continue the third newest (or --resume=NAME)
git diff | ai-ask                    # piped input is the question
git diff | ai-ask "Review this"      # or follows the question
ai-ask "List 3 colors" > colors.txt  # just the answer in the file
ai-ask --theme powerline "..."       # minimal | bubbles | powerline
ai-ask -e high -m sonnet "..."       # effort level and model
ai-ask -p groq "..."                 # ask an open model on Groq
ai-ask -Y "..."                      # copy the answer's code blocks
ai-ask -y                            # copy the last saved answer
ai-ask --split "..."                 # answer in a new tmux pane
ai-ask --popup                       # chat in a tmux popup
ai-ask --history                     # saved sessions
ai-ask --session 1                   # replay the newest one
ai-ask --search rebase               # sessions mentioning it, in any case
ai-ask --prune 30d                   # delete old sessions, asking first
ai-ask --version                     # print the version
ai-ask --help                        # every option
```

For Linux. Needs bash 5, `jq` 1.6 or newer, and `claude` (Claude Code), or for Groq
`curl` 7.75 or newer and an API key; `--popup` needs
tmux 3.2. CI runs on Ubuntu 22.04 and 24.04. Answers are rendered with
`nvcat --pager less` (Neovim Markdown rendering, paged with `less` when
printed straight to the terminal); without `nvcat` they print as plain text.
`--pager CMD` (run with `bash -c`) or `AI_ASK_PAGER` picks another
renderer, `--no-pager` none. In a shell from `~/.shell`, `ask` is an alias
for `ai-ask`.
Sessions are saved to `${XDG_DATA_HOME:-~/.local/share}/ai-ask/sessions/`
(`SESSION_DIR` overrides; those in the old `~/.local/share/claude/cli-sessions`
move there on the first run); `AI_ASK_BIN` names a different `claude` command. When
`claude` fails, its error is printed and `ai-ask` exits non-zero.
`--debug-log` writes to `~/.local/state/ai-ask/debug.log`
(`--debug-log=FILE` for another file).

`-e` / `--effort` sets the effort (thinking) level, one of `low`, `medium`,
`high`, `xhigh`, `max`, and `-m` / `--model` the model (an alias such as
`opus` or a full name). The defaults are in the [config file](#config-file): `low`
effort, and `claude`'s own model. `AI_ASK_EFFORT` and `AI_ASK_MODEL` win over
it, for `claude` only, and `-e default` asks for no level. Both are passed on every turn. The status bar shows the
model with its version (`opus 5.5`) and, after it, the effort level; with
`default`, `claude` uses its own setting, which the bar shows once the first
answer is finished (it is read from the session file `claude` keeps). The level's
color goes from gray for `low` through yellow, orange and light red to red for
`max`. `-r` keeps the effort and model the session was
last asked with, unless `-e` or `-m` is given (`AI_ASK_MODEL` also wins over the
session's model, but `AI_ASK_EFFORT` not over its effort). When `claude` does not know
the model, the turn is not saved and `ai-ask` goes back to the last model
that answered (or the default); a model `-r` restored is then retried with
the default.

`claude` is started without your hooks and MCP servers, which can take longer to start
than the answer does. `--full` starts it with them, for a question that needs an MCP
server's tools, and `AI_ASK_FULL=1` always does. A saved session does not remember
it: give `--full` again with `-r`. A `--settings` of your own (`--claude-arg`) replaces the one
that turns the hooks off, so they run.

Options with a value also take `--option=VALUE`, and short flags can be bundled
(`-ir`, `-ie high`). While a tool or a background agent runs, a row under the
counts names it (`Bash: git status`, `agent: ...`); tools `claude` was not permitted to use are listed after
the answer. `\e` opens `$VISUAL` or `$EDITOR`, which can hold arguments
(`code --wait`).

In a terminal too narrow for the whole status bar, segments are left out
from the right (done, duration, cost, tokens); `AI_ASK_COLUMNS` sets the
width it is fitted to.

## Names

`claude-ask` is `ai-ask --provider=claude` and `groq-ask` is `ai-ask --provider=groq`:
links to `ai-ask`, which `just install` makes, so they work in scripts too. With `-r` each
goes on with its own provider's newest session. The project was called `claude-ask` until 0.23.0:
its files moved to `ai-ask` directories, and `CLAUDE_ASK_*` variables still count where the
`AI_ASK_*` one is not set.

## Config file

`${XDG_CONFIG_HOME:-~/.config}/ai-ask/config` holds the default settings. The first run
that asks something writes it, with every setting and its default, and a line on what each
takes; after that it is yours, and nothing changes it. It has `KEY=VALUE` lines:

```sh
provider=claude
model_claude=default
model_groq=openai/gpt-oss-120b
effort_claude=low
effort_groq=low
tools_groq=none
full=false
```

The others are `theme`, `pager` (`none` for plain text), `stream`, `save_raw`, `split`,
`popup_size`, `popup_pager`, `usage_limit`, `colors`, `clipboard`, `session_dir` and
`claude_args`. A switch wins over a resumed session, that over the environment variables
(but `AI_ASK_MODEL` and `AI_ASK_ARGS` win over a session's), and those over the
file. The file is read as text: nothing in it runs, though `pager`, `popup_pager` and
`clipboard` are commands `ai-ask` then uses. A wrong value stops the run and names its line;
a setting it does not know only warns. A setting left out has its default.

## Groq

`-p groq` (`--provider=groq`, or `provider=groq` in the config file) asks a model on
[Groq](https://console.groq.com/docs) instead of Claude. It needs an API key in
`GROQ_API_KEY`. The model is `openai/gpt-oss-120b` unless `model_groq` or `-m` names
another; `ai-ask -p groq --refresh` lists them with their prices.

- It does not see your files, `CLAUDE.md` or hooks.
- `--tools=search` lets the `gpt-oss` models search the web and open pages, `--tools=code` run
  Python, and `--tools=search,code` both, all on Groq's side. `tools_groq` in the config file
  sets the default (`none`), and `/tools` changes it in a chat. What a tool is doing shows under
  the answer, and the pages it cites are listed at its end.
- Groq does not say what tools cost. How often each was used shows under the answer and in
  `--usage`; the cost beside it is of the tokens alone. What the tools read counts as input
  tokens, so a search can reach the free plan's limit per minute.
- It keeps no conversation, so the answered turns are sent again with each question, and
  a long chat costs more per question. An interrupted answer is not part of what is sent.
- A session stays with its provider. `-r` goes on with the newest session, whoever has it;
  `-p groq -r` with the newest one on Groq. In a chat `/provider groq` starts a new conversation.
  A question refused for Groq's limit a minute is asked again after the wait Groq gives (Ctrl-C
  ends it).
- Which effort levels work depends on the model: `gpt-oss` takes `low`, `medium` and
  `high`. For one that takes none use `-e default`.
- Groq reports tokens but no cost. The cost shown is worked out from its list of prices, which
  is fetched when needed and again after a month; a model with no price there has no cost.
- `--save-raw` saves the stream after it is translated to the events `claude` sends.

## Switches

`ai-ask --help VALUE` (`--help high`, `--help powerline`) has a page for each value a
switch takes, and `man ai-ask` all of it in one.

<!-- help: just readme-help -->
```text
ai-ask - Ask Claude or Groq a question in the terminal, with a status bar

Usage:
  ai-ask [switches]
  ai-ask [switches] "QUESTION"
  COMMAND | ai-ask [switches] ["QUESTION"]

Description:
  With no question it opens a chat: each answer is followed by a "> " prompt for
  the next question in the same conversation. /help lists the commands of the
  prompt and Tab completes them; Ctrl-C stops an answer, and exit or Ctrl-D ends
  the chat.

  Piped input is the question, or goes after the one given. When stdout is not a
  terminal it gets only the answer.

  claude-ask and groq-ask are ai-ask with --provider=claude and --provider=groq.

  Short switches can be bundled (-ir), and --switch=VALUE can be written
  --switch VALUE where the value is not optional.

Arguments:
  QUESTION  What to ask, as one argument or several words
  ID | N    A saved session: its name, the start of one, or its number in
            --history

Switches:
  -i, --interactive        Keep the chat open after answering the question
  -r, --resume[=ID|N]      Continue the newest saved session, or the one named
  -e, --effort=LEVEL       Effort (thinking) level (low, medium, high, xhigh,
                           max, or default for the provider's own; default: low)
  -p, --provider=NAME      Who answers (claude, groq; default: claude)
  -m, --model=MODEL        Model alias or full name; with no value, lists them
                           (opus, sonnet, haiku, fable; default: claude's own)
      --tools=LIST         What gpt-oss may use on Groq (none search code
                           search,code; default: none)
      --refresh            Get the provider's list of models, for --model and
                           completion, and print it
  -y, --yank               Copy the answer, or with no question the last saved
                           one
  -Y, --yank-code[=N]      Copy the answer's code blocks, or only block N
      --split[=DIR]        Run in a new tmux pane (h, v, auto; default: auto)
      --popup              Run in a tmux popup
      --theme=THEME        Status bar theme (minimal, bubbles, powerline;
                           default: minimal)
      --pager=CMD          Pager for the answer, run with bash -c (default:
                           nvcat --pager less)
      --no-pager           Print the answer as plain text
      --full               Start claude with your hooks and MCP servers, which
                           is slower
      --no-stream          Show only the status bar until the answer is complete
      --save-raw           Also save the raw JSON stream, as NAME.jsonl
      --history[=N]        List saved sessions, or only the newest N
      --usage[=N]          List the newest N requests' model, effort, tokens,
                           time and cost, with totals (default: 20)
      --search=TEXT        List the sessions with TEXT in a question or an
                           answer
      --session[=ID|N]     View a saved session, or list them
      --delete=ID|N        Delete a saved session, asking first
      --prune=AGE          Delete sessions older than AGE, asking first (30d,
                           8w, 12h; a plain number is days)
      --force              Delete without asking; needed when there is no
                           terminal
      --claude-arg=WORD    One more word for claude's command line; repeat for
                           each
      --debug-log[=FILE]   Write debug messages to FILE (default:
                           ~/.local/state/ai-ask/debug.log)
      --demo-themes        Show example status bars for all themes and exit
      --demo-output        Simulate streamed answers and exit
      --completions=SHELL  Print a completion script and exit (bash, zsh, fish)
      --manpage            Print the man page and exit
      --version            Print the version and exit
  -h, --help[=TOPIC]       Show this help, or the page of a switch's value, e.g.
                           high

Environment:
  SESSION_DIR               Where sessions are saved
  VISUAL, EDITOR            The editor for \e, with any arguments (default: vi)
  NO_COLOR                  When set and not empty, no colors
  CLICOLOR_FORCE            When 1, this help is colored in a pipe too
  AI_ASK_BIN                The claude command to run (default: claude)
  AI_ASK_ARGS               Words for claude's command line, quoted as in a
                            shell
  GROQ_API_KEY              The key for --provider=groq
  AI_ASK_PROVIDER           The default provider
  AI_ASK_EFFORT             The default effort level for claude
  AI_ASK_MODEL              The default model for claude
  AI_ASK_FULL               When set and not 0, --full is the default
  AI_ASK_PAGER              The default pager command (default: nvcat --pager
                            less)
  AI_ASK_COLORS             Color depth (truecolor, 256, 16, none; default: from
                            COLORTERM and TERM)
  AI_ASK_COLUMNS            The width the status bar is fitted to (default: the
                            terminal's)
  AI_ASK_CLIPBOARD          Command that copies stdin, run with bash -c
                            (default: wl-copy, xclip, xsel or pbcopy)
  AI_ASK_POPUP_SIZE         Size of --popup, WIDTH or WIDTHxHEIGHT (default:
                            80%)
  AI_ASK_POPUP_PAGER        Pager for the answer in --popup (default: less -R
                            -+F)
  AI_ASK_RENDER_EVERY       Milliseconds between pager runs while streaming
                            (default: twice the last run's time)
  AI_ASK_DEMO_DELAY         Seconds between demo frames (default: 0.08 themes,
                            0.03 output)
  AI_ASK_FORCE_INTERACTIVE  Chat even when stdin is not a terminal, for tests
  AI_ASK_FORCE_TTY          Draw as if stdout were a terminal, for tests

Files:
  ~/.config/ai-ask/config            Default settings, written by the first run
                                     that asks something
  ~/.local/share/ai-ask/sessions/    Saved sessions, one JSON file each
  ~/.local/share/ai-ask/usage.jsonl  What each request used, one JSON line each
  ~/.cache/ai-ask/models.tsv         The models --refresh found (Groq's in
                                     models-groq.tsv)
  ~/.local/state/ai-ask/history      Questions, for the prompt's up arrow

Examples:
  ai-ask "Explain git rebase"
      Ask one question
  ai-ask -r "And with --onto?"
      Follow up in the newest session
  git diff | ai-ask -e high "Review this"
      Ask about piped input, with more thinking
  ai-ask -p groq "Explain git rebase"
      Ask an open model on Groq
  ai-ask -Y "A bash loop over lines of a file"
      Ask, and copy the code in the answer
```
<!-- /help -->

## Saved sessions

`--history=N` lists the newest N. `--search TEXT` lists those with TEXT in a
question or an answer, in any case and taken literally, with their `--history`
numbers, so `--session N` opens one. `--delete ID|N` and `--prune AGE` (`30d`,
`8w`, `12h`; a plain number is days, counted from the session's saved time) list
what they would remove and ask first. Deleted sessions cannot be recovered. With
no terminal to ask at they refuse unless given `--force`. `--save-raw` also keeps
`claude`'s JSON stream, as `NAME.jsonl` beside the session's `NAME.json`.

## Models

`ai-ask --refresh` gets the models `claude` offers your account, each with its name and
description, prints them and saves them in `~/.cache/ai-ask/models.tsv`. It takes a few
seconds and asks no model anything, so it costs nothing. From then on `ai-ask --model`
with no value lists them, and completion offers them after `--model` and `--model=`. Before
the first `--refresh` both know only the aliases. Run it again when there are new models.

## Usage

Every request adds a line to `${XDG_DATA_HOME:-~/.local/share}/ai-ask/usage.jsonl`
(`.usage.jsonl` in `SESSION_DIR` when that is set): when it began, `status` (`ok`, `error`
or `interrupted`), `model`, `effort`, `input_tokens`, `output_tokens`, `duration_ms` and
`cost_usd`, but nothing of the question or the answer. `--usage` lists the newest 20
(`--usage=N` the newest N), and under them the totals of all requests per model and effort.

- `input_tokens` is all of them; `uncached_input_tokens`, `cache_write_tokens` and
  `cache_read_tokens` are its parts.
- `duration_ms` is the whole wait, from starting `claude` until it ended; `claude_ms` is
  the time `claude` itself reports.
- An interrupted request has no cost, and its output tokens are too low: `claude` reports
  both only when a message ends, so the one cut off counts for next to nothing.
- The log starts with the turns of the sessions saved before it (`imported`), whose time
  is `claude`'s own. `--delete` and `--prune` leave it alone; to empty it, delete the
  file, and it starts again from the saved sessions.

## Passing options to claude

`--claude-arg WORD`, once per word, or `AI_ASK_ARGS` with shell-style quoting,
add to `claude`'s command line:

```sh
ai-ask --claude-arg --add-dir --claude-arg ../src "Compare them"
export AI_ASK_ARGS="--append-system-prompt 'Be brief.'"
```

They are saved with the session, and `-r` uses them again and says which, since
they can decide what tools may do; words given to that `-r` replace them. What
ai-ask sets itself (`-p`, `--output-format`, `--resume` and so on) is refused,
and `--effort` and `--model` have their own options.

## Streaming

With `--no-pager`, or when stdout is a file or pipe, text appears word by word.
With a pager, each finished block (a paragraph, a whole list, a whole code block) is
rendered as it completes, since `nvcat` prints nothing until its input ends, so a
long list or code block appears when it closes. Blocks that finish while the
renderer is still busy go through together, so text can come in bursts when it
arrives quickly (`AI_ASK_RENDER_EVERY`, in milliseconds, sets the time between
runs). `--no-stream` shows only the status bar until the answer is complete, then
renders it all at once.

`--demo-output` streams made-up answers and `--demo-themes` shows the status bar in
every theme; neither calls `claude`.

## Pipes and files

Piped input (or a file on stdin) goes after the question, with a blank line
between; with no question it is the question. It is read to its end, and after
2 seconds of waiting a note says so: `< /dev/null` skips it. With `-i` the chat
then continues on the terminal, and with no terminal `-i` is refused rather than
taking each line for a question.

When stdout is not a terminal it gets only the answer: no status bar, cursor
moves, colors or default pager (a `--pager` you give still runs). The status bar
goes to stderr if that is a terminal. `NO_COLOR` turns off colors everywhere.
Colors follow `COLORTERM` and `TERM` (24-bit, 256 or 16); `AI_ASK_COLORS` is
`truecolor`, `256`, `16` or `none`, for a terminal that says otherwise, as over
ssh, where `COLORTERM` is often not passed on.

Control characters in answers and questions, other than tab and newline, are
removed before they are shown or copied, so an escape sequence in something a
tool fetched cannot reach the terminal. An answer holds all the messages it was
shown with (a tool call can come between them), a blank line between each.
Session files are `0600`; a new or the default session directory is `0700`.

## Chat commands

The prompt shows the model and the effort level, e.g. `opus 5.5 · high > `:
the model that answered last, or the one `-m` or `/model` asks for until it
answers. A multi-line paste is asked as one question (its lines show at a
`. ` prompt); for that the chat turns bracketed paste off, on top of your
own readline settings (emacs or vi mode).

Tab completes the command names and the arguments of `/effort`, `/model`,
`/theme` and `/yank`, and lists the choices when there are several (`/`
then Tab lists every command). Anywhere else it inserts a tab, as it does
at every line of a paste after the first, so tabs in pasted code are kept.

In a chat, these commands work at the prompt:

| Command           | Does                                                     |
| ----------------- | -------------------------------------------------------- |
| `/help`           | list the commands                                        |
| `/effort [LEVEL]` | show or set the effort for the next questions; `default` clears it |
| `/model [NAME]`   | show or set the model; `default` clears it               |
| `/theme [NAME]`   | show or set the status bar theme                         |
| `/yank [code [N]]` | copy the last answer, its code blocks, or block N       |
| `/retry`          | ask a failed or interrupted question again               |
| `/status`         | the conversation, model, effort and theme                |
| `/new`            | start a new conversation (a new session file)            |
| `/editor`, `\e`   | compose the question in `$EDITOR`                        |
| `/exit`, `/quit`  | end the chat (so do `exit`, `quit` and Ctrl-D)           |

A line whose first word is some other `/word` is refused as an unknown
command; one like `/etc/hosts: what is this?` is asked as a question.
Ctrl-C stops the answer being streamed without leaving the chat; at the
prompt it clears the line, as a shell does. `/yank` then copies the answer as far
as it got, and says it is partial. `/retry` asks the question again, with the
`/effort` and `/model` set since, and `claude` sees it once: the interrupted or
failed turn is left out of its session (`--resume-session-at`, which `claude
--help` does not list; `just smoke` checks it). It does not ask again a question
that was answered: ask it yourself, and `claude` will see the answer it gave. Lines typed during an answer wait at
the next prompt, joined with `⏎`, until you press Enter. Questions are kept in
`~/.local/state/ai-ask/history` for the up arrow; a multi-line one comes back
on one line, with `⏎` for each line break. Each conversation is one session file with a `turns` list;
`--history` shows the turn count, fitted to the terminal, and `--session` replays
every turn, in one pager when there are several.

## Yanking

`-y` copies the answer, `-Y` its fenced code blocks (a blank line between
them) and `--yank-code=N` only block N. They go to the clipboard (wl-copy on
Wayland, xclip or xsel on X11, pbcopy on macOS; `AI_ASK_CLIPBOARD` is a
command run with `bash -c` that reads the text on stdin) and, inside tmux, to
a tmux buffer (`prefix ]` pastes it), which tmux also sends to the outer
terminal's clipboard. With no clipboard command and no tmux, as over ssh, the
terminal is asked with OSC 52: terminals do not answer, so check yours allows it.
WSL's `clip.exe` is used too. With a question they copy the new
answer; with no question they copy the newest session's last answer (or the
one `--session ID|N` names) and exit. `-i -y` copies every answer in a chat.

## tmux

`--split` starts ai-ask in a new pane: side by side when the current
pane is more than twice as wide as it is tall and each half keeps 80
columns, otherwise one above the other (`--split=h` or `--split=v` to
choose). With a question, the answer streams in the new pane, which stays
open as a chat, and you stay where you were; without one, the chat opens
there and so does the focus. `--popup` uses a tmux popup instead
(`AI_ASK_POPUP_SIZE`, e.g. `90%` or `120x40`): a question's answer
streams, then opens in a pager (`AI_ASK_POPUP_PAGER`, default
`less -R -+F`), and quitting the pager closes the popup; without a question
it is a chat until `/quit`. Both pass on the other options and everything
exported in your shell, which tmux would otherwise not see, in a private file
the new run reads and deletes, so API keys stay out of the process list.

## Install

```sh
just install    # symlinks bin/ai-ask into ~/.local/bin, writes the completions and man page
just uninstall  # removes them again (the symlink only if it is into this checkout)
```

`--completions bash`, `zsh` or `fish` prints a completion script for the options,
effort levels, models, themes and saved session names. It needs nothing but the
script itself:

```sh
eval "$(ai-ask --completions bash)"      # in ~/.bashrc
source <(ai-ask --completions zsh)       # in ~/.zshrc, after compinit
ai-ask --completions fish | source       # in config.fish
```

Or save it where your shell looks, which `just install` does: for zsh
`~/.local/share/zsh/site-functions/_ai-ask` (that directory must be in `fpath`;
run `rm ~/.zcompdump*; compinit` once if zsh had cached its list), for bash
`~/.local/share/bash-completion/completions/ai-ask`
(`BASH_COMPLETION_USER_DIR`), and for fish, if it is installed,
`~/.config/fish/completions/ai-ask.fish`. The man page (`--manpage` prints it) goes to
`~/.local/share/man/man1/`. Saved files do not change with the
script: run `just install` again after an update, or use the lines above.

## Development

`just test` runs the bats suite in `test/`; `just lint` runs shellcheck;
`just smoke` tries the real `claude` with four haiku requests, about a cent.
Each tag `vX.Y.Z` gets a GitHub release with its `CHANGELOG.md` section
(`scripts/release-notes X.Y.Z` prints it).
The tests never call the real `claude`: `test/stubs/claude` replays a
fixture from `test/fixtures/`.
`docs/ai-ask.example.json` is a recorded stream-json session for reference.
