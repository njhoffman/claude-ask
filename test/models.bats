#!/usr/bin/env bats
# Test --refresh, --model with no value, and completion of the models it found

bats_require_minimum_version 1.5.0

load test_helper

setup() {
  common_setup
  FILE="$XDG_CACHE_HOME/claude-ask/models.tsv"
  export CLAUDE_STUB_MODELS='[
    {"value":"default","displayName":"Default (recommended)","description":"Opus 9 · Best"},
    {"value":"opus","displayName":"Opus 9","description":"It'"'"'s for: hard work"},
    {"value":"claude-opus-8","displayName":"Opus 8"},
    {"value":"has space","displayName":"Bad"}, {"displayName":"No value"},
    {"value":"zeta[1m]","displayName":"Ze\u001b[31mta\n2","description":"Tab\there"}]'
}

refresh() { "$SCRIPT_PATH" --refresh > /dev/null; }

@test "--refresh saves the models and prints them, and asks nothing" {
  export CLAUDE_STUB_ARGS="$TEST_TEMP_DIR/args"
  run --separate-stderr "$SCRIPT_PATH" --refresh
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  [ "$output" = "\
default        Default (recommended)  Opus 9 · Best
opus           Opus 9                 It's for: hard work
claude-opus-8  Opus 8                 
zeta[1m]       Ze [31mta 2            Tab here" ]
  [ "$(cut -f1 "$FILE" | paste -sd' ')" = "default opus claude-opus-8 zeta[1m]" ]
  grep -qx -- --strict-mcp-config "$CLAUDE_STUB_ARGS"
  [ -z "$(ls -A "$SESSION_DIR")" ]
}

@test "--refresh that gets no list says so and keeps the old one" {
  refresh
  cp "$FILE" "$TEST_TEMP_DIR/before"
  unset CLAUDE_STUB_MODELS
  run --separate-stderr "$SCRIPT_PATH" --refresh
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"gave no list of models; the saved one is unchanged"* ]]
  cmp "$FILE" "$TEST_TEMP_DIR/before"
}

@test "--refresh that cannot save says so" {
  mkdir -p "$XDG_CACHE_HOME"
  echo file > "$XDG_CACHE_HOME/claude-ask"
  run "$SCRIPT_PATH" --refresh
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not save the models in $FILE"* ]]
}

@test "--model with no value lists the saved models, else the aliases" {
  local form
  run --separate-stderr "$SCRIPT_PATH" --model
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" == "opus "*"Claude Opus" ]]
  [ "${#lines[@]}" -eq 4 ]
  [[ "$stderr" == *"claude-ask --refresh gets all"* ]]
  refresh
  for form in --model --model= -m; do
    run --separate-stderr "$SCRIPT_PATH" "$form"
    [ "$status" -eq 0 ]
    [[ "${lines[1]}" == "opus "*"Opus 9 "*"It's for: hard work" ]]
    [ "${#lines[@]}" -eq 4 ]
  done
}

@test "--model with no value but a question is still an error" {
  export CLAUDE_STUB_LOG="$TEST_TEMP_DIR/calls"
  run "$SCRIPT_PATH" "q" --model
  [ "$status" -eq 1 ]
  [[ "$output" == *"--model requires an argument"* ]]
  run "$SCRIPT_PATH" -m "" "q"
  [ "$status" -eq 1 ]
  [ ! -s "$CLAUDE_STUB_LOG" ]
}

@test "--help has a page for each model found; the main help does not change" {
  local before
  before=$("$SCRIPT_PATH" --help; "$SCRIPT_PATH" --manpage; "$SCRIPT_PATH" --completions zsh)
  refresh
  [ "$("$SCRIPT_PATH" --help; "$SCRIPT_PATH" --manpage; "$SCRIPT_PATH" --completions zsh)" = "$before" ]
  run "$SCRIPT_PATH" --help claude-opus-8
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "claude-ask claude-opus-8 - Opus 8" ]
  [[ "$output" == *"--model=claude-opus-8"* ]]
  run "$SCRIPT_PATH" --help opus
  [ "${lines[0]}" = "claude-ask opus - Opus 9: It's for: hard work" ]
  # An alias claude no longer lists keeps its page
  run "$SCRIPT_PATH" --help haiku
  [ "$status" -eq 0 ]
}

@test "chat: Tab after /model offers the saved models" {
  refresh
  source_claude_ask
  chat_complete "/model " 7
  [ "${COMPLETE_LIST[*]}" = "default opus claude-opus-8 zeta[1m]" ]
}

@test "bash: --model and --model= complete the saved models, else the aliases" {
  local list
  eval "$("$SCRIPT_PATH" --completions bash)"
  comp() { COMP_WORDS=(claude-ask "$@") COMP_CWORD=$#; COMPREPLY=(); _claude_ask; list="${COMPREPLY[*]}"; }
  comp --model ""
  [ "$list" = "opus sonnet haiku fable" ]
  refresh
  comp --model ""
  [ "$list" = "default opus claude-opus-8 zeta[1m]" ]
  comp -m cl
  [ "$list" = "claude-opus-8" ]
  comp --model = o
  [ "$list" = "opus" ]
  comp --help claude
  [ "$list" = "claude claude-opus-8" ]
}

@test "zsh: --model and --model= complete the saved models, described" {
  command -v zsh > /dev/null || skip "zsh is not installed"
  "$SCRIPT_PATH" --completions zsh > "$TEST_TEMP_DIR/_claude-ask"
  cat > "$TEST_TEMP_DIR/comp.zsh" << 'ZSH'
zmodload zsh/zpty
zpty z "HISTFILE= SHELL_HISTORY=off TERM=dumb COLUMNS=200 zsh -f -i"
send() { zpty -w z "$1" }
send "PS1=; unset zle_bracketed_paste; stty cols 200 rows 60; autoload -Uz compinit; compinit -D -u; LISTMAX=1000"
send "zstyle ':completion:*' verbose yes; source $1; print READY"
zpty -r -m z x '*READY*READY*' 2>/dev/null
zpty -w -n z "claude-ask $2"$'\t\t'
repeat 30; do sleep 0.1; while zpty -r -t z x; do print -rn -- "$x"; done; done
zpty -d z
ZSH
  refresh
  local form
  for form in "--model " "--model="; do
    run timeout 20 zsh -f "$TEST_TEMP_DIR/comp.zsh" "$TEST_TEMP_DIR/_claude-ask" "$form"
    [[ "$output" == *"claude-opus-8"*"Opus 8"* ]]
    [[ "$output" == *"opus"*"Opus 9: It's for: hard work"* ]]
    [[ "$output" != *"Claude Haiku"* ]]
  done
}

@test "fish: --model and --model= complete the saved models, described" {
  command -v fish > /dev/null || skip "fish is not installed"
  "$SCRIPT_PATH" --completions fish > "$TEST_TEMP_DIR/c.fish"
  refresh
  local form
  for form in "--model " "--model="; do
    run fish --no-config -c 'source $argv[1]; complete -C "claude-ask $argv[2]"' "$TEST_TEMP_DIR/c.fish" "$form"
    [[ "$output" == *"claude-opus-8"$'\t'"Opus 8"* ]]
    [[ "$output" == *"opus"$'\t'"Opus 9: It's for: hard work"* ]]
    [[ "$output" != *"Claude Haiku"* ]]
  done
}
