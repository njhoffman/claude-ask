# BATS test helper for claude-ask tests
# shellcheck disable=SC2154 # the state variables are set by the sourced script

SCRIPT_DIR="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
SCRIPT_PATH="${SCRIPT_DIR}/bin/claude-ask"
FIXTURES_DIR="${BATS_TEST_DIRNAME}/fixtures"

STUB_DIR="${BATS_TEST_DIRNAME}/stubs"

# Isolate every test: no real claude, sessions, logs or runtime files outside
# TEST_TEMP_DIR. Test files that define their own setup() call this first.
common_setup() {
  TEST_TEMP_DIR="$(mktemp -d)"
  export TEST_TEMP_DIR
  export SESSION_DIR="$TEST_TEMP_DIR/sessions"
  export XDG_RUNTIME_DIR="$TEST_TEMP_DIR/run"
  export XDG_STATE_HOME="$TEST_TEMP_DIR/state"
  export XDG_CACHE_HOME="$TEST_TEMP_DIR/cache"
  export CLAUDE_CONFIG_DIR="$TEST_TEMP_DIR/claude"
  # A config file is there, or each test would write one; claude's own effort, which
  # most tests were written for
  export XDG_CONFIG_HOME="$TEST_TEMP_DIR/config"
  mkdir -p "$XDG_CONFIG_HOME/claude-ask"
  echo "effort_claude=default" > "$XDG_CONFIG_HOME/claude-ask/config"
  mkdir -p "$SESSION_DIR" "$XDG_RUNTIME_DIR"
  export CLAUDE_ASK_BIN="$STUB_DIR/claude"
  export CLAUDE_STUB_FIXTURE="$FIXTURES_DIR/full_session.jsonl"
  unset CLAUDE_STUB_STDERR CLAUDE_STUB_EXIT CLAUDE_STUB_ARGS CLAUDE_STUB_STDIN CLAUDE_STUB_DELAY
  unset CLAUDE_STUB_LOG CLAUDE_STUB_FAIL_CALL CLAUDE_STUB_UNKNOWN_MODEL CLAUDE_ASK_FORCE_INTERACTIVE
  # Tests use plain text unless they choose a pager
  export CLAUDE_ASK_PAGER="cat"
  export CLAUDE_ASK_DEMO_DELAY=0
  # A wide terminal, so no test depends on the width of the one running it
  export CLAUDE_ASK_COLUMNS=200
  # Each finished block through the pager at once, whatever the timing
  export CLAUDE_ASK_RENDER_EVERY=0
  # Tests capture stdout but look at the bar too; a real stdin could be a pipe
  # that never ends, which a question would wait on
  export CLAUDE_ASK_FORCE_TTY=1
  # VISUAL comes before the EDITOR a test sets, and would open the real editor
  unset NO_COLOR VISUAL CLAUDE_ASK_COLORS CLAUDE_ASK_ARGS
  unset CLAUDE_ASK_EFFORT CLAUDE_ASK_MODEL CLAUDE_ASK_FULL CLAUDE_ASK_PROVIDER
  # Never the real key: only test/stubs/curl may answer for Groq
  unset GROQ_API_KEY CURL_STUB_FIXTURE CURL_STUB_HTTP CURL_STUB_EXIT CURL_STUB_DELAY CURL_STUB_MODELS
  export COLORTERM=truecolor
  exec < /dev/null
  # Never the real tmux session the suite may run in, nor the clipboard
  unset TMUX TMUX_PANE CLAUDE_STUB_TMUX_LOG CLAUDE_STUB_TMUX_SIZE CLAUDE_STUB_TMUX_BUFFER
  unset CLAUDE_STUB_TMUX_QUESTION CLAUDE_STUB_TMUX_RUN CLAUDE_STUB_TMUX_EXIT
  export CLAUDE_ASK_CLIPBOARD="cat > '$TEST_TEMP_DIR/clipboard'"
}

setup() {
  common_setup
}

teardown() {
  if [[ -n "${TEST_TEMP_DIR:-}" && -d "$TEST_TEMP_DIR" ]]; then
    rm -rf "$TEST_TEMP_DIR"
  fi
}

# Source claude-ask functions without executing the main logic.
# Sets _CLAUDE_ASK_SOURCED=1 so the script returns after defining functions.
# Requires a dummy positional arg or THEME_DEMO=1 to pass arg validation.
source_claude_ask() {
  export _CLAUDE_ASK_SOURCED=1
  # Provide a dummy question to pass the positional check
  # shellcheck disable=SC1090,SC1091 # the path is only known at run time
  source "$SCRIPT_PATH" "dummy" 2>/dev/null
  unset _CLAUDE_ASK_SOURCED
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
  source_claude_ask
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
