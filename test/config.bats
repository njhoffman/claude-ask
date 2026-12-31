#!/usr/bin/env bats
# The config file: written once, read as text, and what wins over it

bats_require_minimum_version 1.5.0

load test_helper

setup() {
  common_setup
  CONFIG="$XDG_CONFIG_HOME/ai-ask/config"
  export CLAUDE_STUB_ARGS="$TEST_TEMP_DIR/args"
}

config() { printf '%s\n' "$@" > "$CONFIG"; }
ask() { run --separate-stderr "$SCRIPT_PATH" --no-pager "$@"; }
# passed SWITCH: the word after SWITCH on claude's command line
passed() { grep -xA1 -- "$1" "$CLAUDE_STUB_ARGS" | tail -n +2; }

@test "the first question writes the file, with every setting, and it reads back clean" {
  rm -r "$XDG_CONFIG_HOME/ai-ask"
  ask "q"
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"wrote the default settings to $CONFIG"* ]]
  grep -qx 'provider=claude' "$CONFIG"
  grep -qx 'model_claude=default' "$CONFIG"
  grep -qx 'model_groq=openai/gpt-oss-120b' "$CONFIG"
  grep -qx 'effort_claude=low' "$CONFIG"
  grep -qx 'effort_groq=low' "$CONFIG"
  grep -qx 'full=false' "$CONFIG"
  [ "$(passed --effort)" = low ]
  ! grep -qx -- --model "$CLAUDE_STUB_ARGS"
  grep -q disableAllHooks "$CLAUDE_STUB_ARGS"
  cp "$CONFIG" "$TEST_TEMP_DIR/before"
  ask "q"
  [ -z "$stderr" ]
  cmp "$CONFIG" "$TEST_TEMP_DIR/before"
}

@test "without a file the settings are the same as with the one it writes" {
  source_ai_ask
  local key
  local -A before=()
  for key in "${!CONF[@]}"; do before[$key]="${CONF[$key]}"; done
  rm "$CONFIG"
  create_config 2> /dev/null
  CONFIG_ERRORS=() CONFIG_WARNINGS=()
  load_config
  [ "${#CONFIG_ERRORS[@]}${#CONFIG_WARNINGS[@]}" = 00 ]
  for key in "${!CONF[@]}"; do
    [ "$key" = effort_claude ] || [ "${CONF[$key]}" = "${before[$key]}" ]
  done
}

@test "what asks nothing writes no file" {
  rm -r "$XDG_CONFIG_HOME/ai-ask"
  local arg
  for arg in --help --version --manpage "--completions=bash" --history --usage; do
    run "$SCRIPT_PATH" "$arg"
    [ ! -e "$CONFIG" ]
  done
}

@test "a directory that cannot be written is no reason to stop" {
  rm -r "$XDG_CONFIG_HOME/ai-ask"
  echo file > "$XDG_CONFIG_HOME/ai-ask"
  ask "q"
  [ "$status" -eq 0 ]
}

@test "settings are used: quotes, spaces, comments and CRLF" {
  config '# a comment' '' '  model_claude = "sonnet"  ' "effort_claude='high'" $'theme=powerline\r' 'full=true'
  ask "q"
  [ "$status" -eq 0 ]
  [ "$(passed --model)" = sonnet ]
  [ "$(passed --effort)" = high ]
  ! grep -q disableAllHooks "$CLAUDE_STUB_ARGS"
  [[ "$output" == *$'\ue0b0'* ]]
}

@test "a switch wins over the environment, and that over the file" {
  config model_claude=sonnet effort_claude=high full=yes
  AI_ASK_MODEL=opus AI_ASK_EFFORT=max AI_ASK_FULL=0 ask "q"
  [ "$(passed --model) $(passed --effort)" = "opus max" ]
  grep -q disableAllHooks "$CLAUDE_STUB_ARGS"
  AI_ASK_MODEL=opus AI_ASK_EFFORT=max ask -m haiku -e low "q"
  [ "$(passed --model) $(passed --effort)" = "haiku low" ]
}

@test "-e default asks for no effort, whatever the file says" {
  config effort_claude=high
  ask -e default "q"
  [ "$status" -eq 0 ]
  ! grep -qx -- --effort "$CLAUDE_STUB_ARGS"
}

@test "a resumed session wins over the file" {
  ask -m sonnet -e high --claude-arg --add-dir "q"
  config model_claude=opus effort_claude=low "claude_args=--verbose-ish 'two words'"
  ask -r "again"
  [ "$(passed --model) $(passed --effort)" = "sonnet high" ]
  grep -qx -- --add-dir "$CLAUDE_STUB_ARGS"
  ! grep -qx "two words" "$CLAUDE_STUB_ARGS"
  ask "new"
  grep -qx "two words" "$CLAUDE_STUB_ARGS"
}

@test "nothing in the file is run" {
  config "model_claude=\$(touch$IFS$TEST_TEMP_DIR/ran)" 'theme=`id`'
  ask "q"
  [ "$status" -eq 1 ]
  [ ! -e "$TEST_TEMP_DIR/ran" ]
}

@test "a bad value or line stops with its place; an unknown setting only warns" {
  config 'provider=claude' 'theme=neon' 'nonsense'
  ask "q"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"$CONFIG:2: \"neon\" is not a value for theme"* ]]
  [[ "$stderr" == *"$CONFIG:3: not a KEY=VALUE line"* ]]
  [ ! -e "$CLAUDE_STUB_ARGS" ]
  # Help still works
  run --separate-stderr "$SCRIPT_PATH" --help
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  config 'colour=red'
  ask "q"
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"$CONFIG:1: unknown setting colour"* ]]
}

@test "pager=none, stream, usage_limit and session_dir" {
  config "session_dir=$TEST_TEMP_DIR/elsewhere" usage_limit=1 pager=none stream=no
  unset SESSION_DIR AI_ASK_PAGER
  ask "q"
  [ -e "$TEST_TEMP_DIR/elsewhere/q.json" ]
  "$SCRIPT_PATH" "q2" > /dev/null
  [ "$("$SCRIPT_PATH" --usage | sed '/^$/,$d' | wc -l)" -eq 2 ]
  # The completions look there too
  eval "$("$SCRIPT_PATH" --completions bash)"
  [ "$(_ai_ask_sessions | LC_ALL=C sort | paste -sd' ')" = "q q2" ]
}

@test "a question longer than one argument can be is saved" {
  head -c 200000 /dev/zero | tr '\0' x > "$TEST_TEMP_DIR/big"
  run "$SCRIPT_PATH" --no-pager < "$TEST_TEMP_DIR/big"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.question | length' "$SESSION_DIR"/*.json)" -eq 200000 ]
}

@test "session_dir: ~/ is the home directory, ~ and ~name are refused" {
  local dir
  for dir in '~' '~bob/x' relative; do
    echo "session_dir=$dir" > "$XDG_CONFIG_HOME/ai-ask/config"
    run "$SCRIPT_PATH" --history
    [ "$status" -eq 1 ]
    [[ "$output" == *"is not a value for session_dir"* ]]
  done
}
