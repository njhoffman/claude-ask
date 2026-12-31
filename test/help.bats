#!/usr/bin/env bats
# --help (help-format v1), the page of each value (--help TOPIC), --manpage and
# the README's copy of the help

bats_require_minimum_version 1.5.0

load test_helper

setup() {
  common_setup
  unset FZF_PREVIEW_COLUMNS CLICOLOR_FORCE
  export COLUMNS=80 TERM=xterm-256color
}

plain() { sed 's/\x1b\[[0-9;]*m//g' | tr -d '\r'; }

# help_section NAME: the body of a section of --help on stdin
help_section() { awk -v h="$1:" '$0 == h { on = 1; next } /^[^ ]/ { on = 0 } on && NF'; }

# topics: every value that has a page
topics() {
  (
    source_claude_ask
    show() { printf '%s\n' "$2"; }
    help_topics show
  )
}

@test "--help: line 1, then the sections in order, one blank line between" {
  run --separate-stderr "$SCRIPT_PATH" --help
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  [[ "${lines[0]}" =~ ^claude-ask\ -\ (.*[^.])$ ]]
  [ "${#BASH_REMATCH[1]}" -le 70 ]
  [ "$(grep -E '^[^ ]' <<< "$output" | tail -n +2 | paste -sd' ')" = \
    "Usage: Description: Arguments: Switches: Environment: Files: Examples:" ]
  [ "$("$SCRIPT_PATH" --help | grep -c '^$')" -eq 9 ] # 7 sections, 2 between paragraphs
  ! "$SCRIPT_PATH" --help | grep -q ' $'
  [ "$(help_section Examples <<< "$output" | grep -cE '^  [^ ]')" -le 5 ]
  [ "$(help_section Examples <<< "$output" | grep -cE '^      [^ ]')" -eq "$(help_section Examples <<< "$output" | grep -cE '^  [^ ]')" ]
}

@test "-h, --help and --help= print the same; it needs no jq, claude or writable home" {
  local whole
  whole=$("$SCRIPT_PATH" --help)
  [ "$("$SCRIPT_PATH" -h)" = "$whole" ]
  [ "$(env -u SESSION_DIR HOME=/nonexistent XDG_STATE_HOME=/nonexistent CLAUDE_ASK_ARGS='"' CLAUDE_ASK_EFFORT=bad "$SCRIPT_PATH" --help)" = "$whole" ]
  mkdir "$TEST_TEMP_DIR/bin"
  ln -s "$(command -v bash)" "$(command -v env)" "$TEST_TEMP_DIR/bin/"
  [ "$(PATH="$TEST_TEMP_DIR/bin" "$SCRIPT_PATH" --help)" = "$whole" ]
}

@test "--help: every switch the script takes is listed, and the other way round" {
  local listed taken
  listed=$("$SCRIPT_PATH" --help | help_section Switches | grep -E '^ +-' |
    grep -oE '^ +-[^ ]*(, --[^ ]*)?' | grep -oE -- '--?[a-zA-Z][a-z-]*' | sort -u)
  taken=$(sed -n '/^while \[\[ \$# -gt 0/,/^done/p' "$SCRIPT_PATH" | grep -E '^    -.*\)$' |
    tr -d ' )' | tr '|' '\n' | grep -oE -- '^--?[a-zA-Z][a-z-]*' | grep -vx -- '-' | sort -u)
  diff <(echo "$listed") <(echo "$taken")
}

@test "--help wraps to the width, each description in its column" {
  local width
  for width in 60 80 100; do
    COLUMNS=$width run "$SCRIPT_PATH" --help
    sed '1d; /^Usage:/,/^$/d; /^Examples:/,$d' <<< "$output" | awk -v w=$width 'length($0) > w { print; bad = 1 } END { exit bad }'
    help_section Switches <<< "$output" | python3 -c '
import re, sys
lines = sys.stdin.read().splitlines()
col = re.search(r"\S  +(\S)", lines[0]).start(1)
for l in lines:
    m = re.match(r"  (?:-|    --).*?\S  +(\S)", l)
    if not m and re.match(r"  (?:-|    --)", l) or l.startswith(" " * 8 + "Write debug"):
        continue
    if not m and l.startswith(" " * 8) and l[8] != " ":
        continue
    assert (m.start(1) if m else len(l) - len(l.lstrip())) == col, l'
  done
}

@test "--help: the width comes from FZF_PREVIEW_COLUMNS, COLUMNS, the terminal; 100 at most" {
  local at60
  at60=$(COLUMNS=60 "$SCRIPT_PATH" --help)
  [ "$(FZF_PREVIEW_COLUMNS=60 COLUMNS=90 "$SCRIPT_PATH" --help)" = "$at60" ]
  [ "$(COLUMNS=300 "$SCRIPT_PATH" --help)" = "$(COLUMNS=100 "$SCRIPT_PATH" --help)" ]
  [ "$(env -u COLUMNS "$SCRIPT_PATH" --help)" = "$("$SCRIPT_PATH" --help)" ]
  [ "$(COLUMNS=junk "$SCRIPT_PATH" --help)" = "$("$SCRIPT_PATH" --help)" ]
  PTY_SIZE=60x50 run env -u COLUMNS python3 "$BATS_TEST_DIRNAME/helpers/pty_run.py" -- "$SCRIPT_PATH" --help
  [ "$(plain <<< "$output")" = "$at60" ]
}

@test "--help in a very narrow terminal puts descriptions under the names" {
  COLUMNS=40 run "$SCRIPT_PATH" --help
  [[ "$output" == *$'\n  -i, --interactive\n        Keep the chat open'* ]]
}

@test "--help: color at a terminal or with CLICOLOR_FORCE, the same text either way" {
  local whole
  whole=$("$SCRIPT_PATH" --help)
  [[ "$whole" != *$'\e'* ]]
  run python3 "$BATS_TEST_DIRNAME/helpers/pty_run.py" -- "$SCRIPT_PATH" --help
  [[ "$output" == *$'\e[1mSwitches:\e[0m'* ]]
  [ "$(plain <<< "$output")" = "$whole" ]
  CLICOLOR_FORCE=1 TERM=dumb run "$SCRIPT_PATH" --help
  [[ "$output" == *$'\e[36m-e, --effort\e[0m\e[4m=LEVEL\e[0m'* ]]
  [[ "$output" == *$'\e[2m(minimal, '* ]]
  [ "$(plain <<< "$output")" = "$whole" ]
  # No color runs on into the next line
  while IFS= read -r line; do
    [[ "$line" != *$'\e['* || "$line" == *$'\e[0m'* ]]
  done <<< "$output"
}

@test "--help: no color with NO_COLOR, CLAUDE_ASK_COLORS=none or a dumb terminal" {
  [[ "$(NO_COLOR=1 CLICOLOR_FORCE=1 "$SCRIPT_PATH" --help)" != *$'\e'* ]]
  [[ "$(CLAUDE_ASK_COLORS=none CLICOLOR_FORCE=1 "$SCRIPT_PATH" --help)" != *$'\e'* ]]
  TERM=dumb run python3 "$BATS_TEST_DIRNAME/helpers/pty_run.py" -- "$SCRIPT_PATH" --help
  [[ "$output" != *$'\e['* ]]
}

@test "--help TOPIC: every value a switch takes has a page" {
  source_claude_ask
  local value known
  known=" $(topics | paste -sd' ') "
  for value in "${PROVIDERS[@]}" ${EFFORT_LEVELS//,/} "${MODEL_ALIASES[@]}" "${THEMES[@]}" h v auto bash zsh fish; do
    [[ "$known" == *" $value "* ]]
  done
  while read -r value; do
    run --separate-stderr "$SCRIPT_PATH" --help "$value"
    [ "$status" -eq 0 ]
    [ -z "$stderr" ]
    [[ "${lines[0]}" == "claude-ask $value - "?* ]]
    [ "$(grep -E '^[^ ]' <<< "$output" | tail -n +2 | paste -sd' ')" = "Usage: Description: Examples:" ]
    help_section Examples <<< "$output" | grep -qE '^      [^ ]'
  done < <(topics)
  # No value means two things
  [ -z "$(topics | sort | uniq -d)" ]
}

@test "--help TOPIC: = and -h work too, and an unknown one is an error" {
  [ "$("$SCRIPT_PATH" --help=high)" = "$("$SCRIPT_PATH" -h high)" ]
  run --separate-stderr "$SCRIPT_PATH" --help nonsense
  [ "$status" -eq 1 ]
  [ -z "$output" ]
  [[ "$stderr" == *'no help page for "nonsense"'* ]]
}

@test "a question starting with help is still asked" {
  export CLAUDE_STUB_LOG="$TEST_TEMP_DIR/calls"
  run "$SCRIPT_PATH" --no-pager help me with git
  [ "$status" -eq 0 ]
  grep -qF '| help me with git' "$CLAUDE_STUB_LOG"
}

@test "help is fast enough for a preview" {
  local start ms arg
  for arg in "" high; do
    start=${EPOCHREALTIME/[.,]/}
    "$SCRIPT_PATH" --help $arg > /dev/null
    ms=$(((${EPOCHREALTIME/[.,]/} - start) / 1000))
    if ((ms > 300)); then echo "# warning: --help $arg took $ms ms" >&3; fi
    ((ms < 2000))
  done
}

@test "--manpage: every switch, value and variable, and man reads it cleanly" {
  "$SCRIPT_PATH" --manpage > "$TEST_TEMP_DIR/claude-ask.1"
  head -1 "$TEST_TEMP_DIR/claude-ask.1" | grep -qF "$(cat "$SCRIPT_DIR/VERSION")"
  local name
  while read -r name; do
    grep -qF -- "${name//-/\\-}" "$TEST_TEMP_DIR/claude-ask.1"
  done < <("$SCRIPT_PATH" --help | grep -oE -- '--[a-z-]+|CLAUDE_ASK_[A-Z_]+' | sort -u; topics)
  command -v groff > /dev/null || skip "groff is not installed"
  run groff -man -Tutf8 -ww -z "$TEST_TEMP_DIR/claude-ask.1"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "the README has the current --help (just readme-help updates it)" {
  diff <("$SCRIPT_DIR/scripts/readme-help" --print) "$SCRIPT_DIR/README.md"
}
