#!/usr/bin/env bats
# Test --full and CLAUDE_ASK_FULL: whether claude starts with hooks and MCP servers

bats_require_minimum_version 1.5.0

load test_helper

setup() {
  common_setup
  export CLAUDE_STUB_ARGS="$TEST_TEMP_DIR/claude-args"
  export CLAUDE_STUB_LOG="$TEST_TEMP_DIR/calls"
}

# lean, full: how claude was started
lean() {
  grep -qx -- --strict-mcp-config "$CLAUDE_STUB_ARGS" \
    && grep -qxF '{"disableAllHooks":true}' "$CLAUDE_STUB_ARGS"
}
full() {
  ! grep -q 'strict-mcp-config\|disableAllHooks' "$CLAUDE_STUB_ARGS"
}

@test "claude starts without hooks and MCP servers" {
  run "$SCRIPT_PATH" --no-pager "question"
  [ "$status" -eq 0 ]
  lean
}

@test "--full starts it with them" {
  run "$SCRIPT_PATH" --no-pager --full "question"
  [ "$status" -eq 0 ]
  full
}

@test "CLAUDE_ASK_FULL makes --full the default, and 0 or empty does not" {
  CLAUDE_ASK_FULL=1 run "$SCRIPT_PATH" --no-pager "question"
  [ "$status" -eq 0 ]
  full
  CLAUDE_ASK_FULL=0 run "$SCRIPT_PATH" --no-pager "question"
  lean
  CLAUDE_ASK_FULL="" run "$SCRIPT_PATH" --no-pager "question"
  lean
}

@test "every question of a chat starts the same way" {
  CLAUDE_ASK_FORCE_INTERACTIVE=1 run "$SCRIPT_PATH" --no-pager < <(printf '%s\n' one two)
  [ "$(grep -c -- "--strict-mcp-config" "$CLAUDE_STUB_LOG")" -eq 2 ]
}

@test "a --settings passed on comes after claude-ask's own" {
  run "$SCRIPT_PATH" --no-pager --claude-arg --settings --claude-arg mine.json "question"
  [ "$status" -eq 0 ]
  [ "$(grep -x -A1 -- --settings "$CLAUDE_STUB_ARGS" | tail -n 1)" = mine.json ]
}

@test "--split passes --full on" {
  export TMUX=/tmp/x,1,0 CLAUDE_STUB_TMUX_LOG="$TEST_TEMP_DIR/tmux"
  export PATH="$STUB_DIR:$PATH"
  run "$SCRIPT_PATH" --split --full "q"
  grep -q -- "'--full'" "$CLAUDE_STUB_TMUX_LOG"
}
