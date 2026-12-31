# BATS test helper for ai-ask tests
# shellcheck disable=SC2154 # the state variables are set by the sourced script

SCRIPT_DIR="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
SCRIPT_PATH="${SCRIPT_DIR}/bin/ai-ask"
FIXTURES_DIR="${BATS_TEST_DIRNAME}/fixtures"

STUB_DIR="${BATS_TEST_DIRNAME}/stubs"

# Isolate every test: no real claude, sessions, logs or runtime files outside
# TEST_TEMP_DIR. Test files that define their own setup() call this first.
common_setup() {
  local var
  TEST_TEMP_DIR="$(mktemp -d)"
  export TEST_TEMP_DIR
  export SESSION_DIR="$TEST_TEMP_DIR/sessions"
  export XDG_RUNTIME_DIR="$TEST_TEMP_DIR/run"
  export XDG_STATE_HOME="$TEST_TEMP_DIR/state"
  export XDG_CACHE_HOME="$TEST_TEMP_DIR/cache"
  # The script moves an old claude-ask directory it finds there
  export XDG_DATA_HOME="$TEST_TEMP_DIR/data"
  export CLAUDE_CONFIG_DIR="$TEST_TEMP_DIR/claude"
  # A config file is there, or each test would write one; claude's own effort, which
  # most tests were written for
  export XDG_CONFIG_HOME="$TEST_TEMP_DIR/config"
  mkdir -p "$XDG_CONFIG_HOME/ai-ask"
  echo "effort_claude=default" > "$XDG_CONFIG_HOME/ai-ask/config"
  mkdir -p "$SESSION_DIR" "$XDG_RUNTIME_DIR"
  export AI_ASK_BIN="$STUB_DIR/claude"
  export CLAUDE_STUB_FIXTURE="$FIXTURES_DIR/full_session.jsonl"
  unset CLAUDE_STUB_STDERR CLAUDE_STUB_EXIT CLAUDE_STUB_ARGS CLAUDE_STUB_STDIN CLAUDE_STUB_DELAY
  unset CLAUDE_STUB_LOG CLAUDE_STUB_FAIL_CALL CLAUDE_STUB_UNKNOWN_MODEL AI_ASK_FORCE_INTERACTIVE
  # Tests use plain text unless they choose a pager
  export AI_ASK_PAGER="cat"
  export AI_ASK_DEMO_DELAY=0
  # A wide terminal, so no test depends on the width of the one running it
  export AI_ASK_COLUMNS=200
  # Each finished block through the pager at once, whatever the timing
  export AI_ASK_RENDER_EVERY=0
  # Tests capture stdout but look at the bar too; a real stdin could be a pipe
  # that never ends, which a question would wait on
  export AI_ASK_FORCE_TTY=1
  # VISUAL comes before the EDITOR a test sets, and would open the real editor
  unset NO_COLOR VISUAL AI_ASK_COLORS AI_ASK_ARGS
  unset AI_ASK_EFFORT AI_ASK_MODEL AI_ASK_FULL AI_ASK_PROVIDER
  # Never the real key: only test/stubs/curl may answer for Groq
  unset GROQ_API_KEY CURL_STUB_FIXTURE CURL_STUB_HTTP CURL_STUB_EXIT CURL_STUB_DELAY CURL_STUB_MODELS CURL_STUB_LIMITED
  export COLORTERM=truecolor
  # The names from before 0.23.0, which would be taken over
  for var in "${!CLAUDE_ASK_@}"; do unset "$var"; done
  exec < /dev/null
  # Never the real tmux session the suite may run in, nor the clipboard
  unset TMUX TMUX_PANE CLAUDE_STUB_TMUX_LOG CLAUDE_STUB_TMUX_SIZE CLAUDE_STUB_TMUX_BUFFER
  unset CLAUDE_STUB_TMUX_QUESTION CLAUDE_STUB_TMUX_RUN CLAUDE_STUB_TMUX_EXIT
  export AI_ASK_CLIPBOARD="cat > '$TEST_TEMP_DIR/clipboard'"
}

setup() {
  common_setup
}

teardown() {
  if [[ -n "${TEST_TEMP_DIR:-}" && -d "$TEST_TEMP_DIR" ]]; then
    rm -rf "$TEST_TEMP_DIR"
  fi
}

# wait_until COMMAND...: until it succeeds, 30s at most (then it fails)
wait_until() {
  local end=$((SECONDS + 30))
  until "$@" 2> /dev/null; do
    if ((SECONDS >= end)); then return 1; fi
    sleep 0.05
  done
}

# Source ai-ask functions without executing the main logic.
# Sets _AI_ASK_SOURCED=1 so the script returns after defining functions.
# Requires a dummy positional arg or THEME_DEMO=1 to pass arg validation.
source_ai_ask() {
  export _AI_ASK_SOURCED=1
  # Provide a dummy question to pass the positional check
  # shellcheck disable=SC1090,SC1091 # the path is only known at run time
  source "$SCRIPT_PATH" "dummy" 2>/dev/null
  unset _AI_ASK_SOURCED
}

# Strip ANSI escape sequences from text for assertion matching.
strip_ansi() {
  sed 's/\x1b\[[0-9;]*[mK]//g; s/\x1b\[[0-9]*;[0-9]*[Hr]//g; s/\x1b\[\?25[hl]//g; s/\x1b\[[su]//g'
}

# Feed a stream-json file through the script's own process_stream_line, in
# the current shell, so the state variables can be checked directly.
# Takes a fixture name (in test/fixtures) or a path.
feed_stream() {
  local path="$1" line
  [[ "$path" == */* ]] || path="${FIXTURES_DIR}/${path}"
  reset_stream_state
  while IFS= read -r line; do
    process_stream_line "$line" || true
  done < "$path"
}

# Run a fixture through feed_stream and print the state as key=value lines.
# Usage: parsed=$(parse_fixture "full_session.jsonl")
# Then:  get_parsed model "$parsed"
parse_fixture() {
  source_ai_ask
  feed_stream "$1"
  echo "model=$model"
  echo "session_id=$session_id"
  echo "input_tokens=$input_tokens"
  echo "output_tokens=$output_tokens"
  echo "cost=$cost"
  echo "duration_ms=$duration_ms"
  echo "status=$status"
  echo "stream_error=$stream_error"
  echo "is_thinking=$is_thinking"
  echo "text_chunks=$text_chunks"
  echo "answer_text=$answer_text"
}

# Extract a variable from parse_fixture output
get_parsed() {
  local var="$1"
  local output="$2"
  echo "$output" | grep "^${var}=" | head -1 | cut -d= -f2-
}
