#!/usr/bin/env bats
# claude-ask became ai-ask in 0.23.0: its files, variables and name still work

bats_require_minimum_version 1.5.0

load test_helper

setup() {
  common_setup
  export HOME="$TEST_TEMP_DIR/home" CLAUDE_STUB_ARGS="$TEST_TEMP_DIR/args"
  export XDG_DATA_HOME="$HOME/.local/share" XDG_CONFIG_HOME="$HOME/.config"
  unset SESSION_DIR
  mkdir -p "$XDG_CONFIG_HOME/claude-ask" "$XDG_DATA_HOME/claude-ask/sessions" "$XDG_STATE_HOME/claude-ask"
  echo "effort_claude=high" > "$XDG_CONFIG_HOME/claude-ask/config"
  echo '{"session_id":"s","question":"old","answer":"a"}' > "$XDG_DATA_HOME/claude-ask/sessions/old.json"
  echo "a question" > "$XDG_STATE_HOME/claude-ask/history"
}

@test "the config, sessions and history move once, and the config counts in that run" {
  run --separate-stderr "$SCRIPT_PATH" --no-pager "q"
  [ "$status" -eq 0 ]
  [ "$(grep -xA1 -- --effort "$CLAUDE_STUB_ARGS" | tail -1)" = high ]
  [ -f "$XDG_CONFIG_HOME/ai-ask/config" ]
  [ -f "$XDG_DATA_HOME/ai-ask/sessions/old.json" ]
  [ -f "$XDG_DATA_HOME/ai-ask/sessions/q.json" ]
  [ -f "$XDG_STATE_HOME/ai-ask/history" ]
  # A chat still open on the old place can go on saving
  [ -f "$XDG_DATA_HOME/claude-ask/sessions/q.json" ]
  run --separate-stderr "$SCRIPT_PATH" --no-pager "q2"
  [ -z "$stderr" ]
}

@test "--help moves nothing, and nothing goes over a new directory" {
  "$SCRIPT_PATH" --help > /dev/null
  [ ! -e "$XDG_DATA_HOME/ai-ask" ]
  mkdir -p "$XDG_DATA_HOME/ai-ask/sessions"
  "$SCRIPT_PATH" --no-pager "q" > /dev/null 2>&1
  [ -f "$XDG_DATA_HOME/claude-ask/sessions/old.json" ]
  [ ! -L "$XDG_DATA_HOME/claude-ask" ]
}

@test "CLAUDE_ASK_* variables still count, and AI_ASK_* win over them" {
  CLAUDE_ASK_EFFORT=max run "$SCRIPT_PATH" --no-pager "q"
  [ "$(grep -xA1 -- --effort "$CLAUDE_STUB_ARGS" | tail -1)" = max ]
  CLAUDE_ASK_EFFORT=max AI_ASK_EFFORT=low run "$SCRIPT_PATH" --no-pager "q"
  [ "$(grep -xA1 -- --effort "$CLAUDE_STUB_ARGS" | tail -1)" = low ]
}

@test "claude-ask and groq-ask choose the provider, whatever the default" {
  export PATH="$STUB_DIR:$PATH" GROQ_API_KEY=gsk_x
  mkdir "$TEST_TEMP_DIR/bin"
  ln -s "$SCRIPT_PATH" "$TEST_TEMP_DIR/bin/claude-ask"
  ln -s claude-ask "$TEST_TEMP_DIR/bin/groq-ask"
  AI_ASK_PROVIDER=claude run "$TEST_TEMP_DIR/bin/groq-ask" --no-pager "to groq"
  [ "$status" -eq 0 ]
  [ -f "$TEST_TEMP_DIR/groq/1.json" ]
  [ ! -e "$CLAUDE_STUB_ARGS" ]
  AI_ASK_PROVIDER=groq run "$TEST_TEMP_DIR/bin/claude-ask" --no-pager "to claude"
  [ -e "$CLAUDE_STUB_ARGS" ]
  # Each goes on with its own newest session
  run "$TEST_TEMP_DIR/bin/groq-ask" --no-pager -r "more"
  [ "$(jq -r '.messages[0].content' "$TEST_TEMP_DIR/groq/2.json")" = "to groq" ]
}

@test "bash completion knows the provider from the command's name" {
  eval "$("$SCRIPT_PATH" --completions bash)"
  COMP_WORDS=(groq-ask -m "") COMP_CWORD=2
  _ai_ask
  [ "${COMPREPLY[*]}" = "openai/gpt-oss-120b openai/gpt-oss-20b" ]
}
