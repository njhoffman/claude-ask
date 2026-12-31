#!/usr/bin/env bats
# --provider=groq, with test/stubs/curl in curl's place

bats_require_minimum_version 1.5.0

load test_helper

setup() {
  common_setup
  export PATH="$STUB_DIR:$PATH" GROQ_API_KEY=gsk_test123
  LOG="$TEST_TEMP_DIR/groq"
  export CLAUDE_STUB_LOG="$TEST_TEMP_DIR/calls"
}

ask() { run --separate-stderr "$SCRIPT_PATH" --no-pager "$@"; }
groq() { ask -p groq "$@"; }
chat() { AI_ASK_FORCE_INTERACTIVE=1 run "$SCRIPT_PATH" --no-pager "$@" < <(printf '%s\n' "${LINES_IN[@]}"); }

@test "an answer: the text, the bar, the request, and claude is not run" {
  groq "Is 7 prime?"
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  local shown
  shown=$(strip_ansi <<< "$output")
  [[ "$shown" == *"Yes, **prime**."* ]]
  [[ "$shown" == *"groq/gpt-oss-120b · low"*"in:79 out:21"* ]]
  jq -e '. == {model: "openai/gpt-oss-120b", stream: true, stream_options: {include_usage: true},
    reasoning_effort: "low", messages: [{role: "user", content: "Is 7 prime?"}]}' "$LOG/1.json"
  [ ! -e "$CLAUDE_STUB_LOG" ]
}

@test "the key goes in curl's config, never in its arguments" {
  groq "q"
  grep -qxF 'header = "Authorization: Bearer gsk_test123"' "$LOG/auth"
  ! grep -q gsk_ "$LOG/args"
}

@test "the session and the usage log have the provider, the cost and the cached tokens" {
  groq "q"
  # 15 new, 64 cached and 21 output tokens
  jq -e '.provider == "groq" and .model == "groq/openai/gpt-oss-120b" and .effort == "low"
    and .cost_usd == 0.00003074 and .thinking != null and .answer == "Yes, **prime**."
    and .turns[0].usage.input_tokens == 15 and .turns[0].usage.cache_read_input_tokens == 64' "$SESSION_DIR/q.json"
  jq -e '.status == "ok" and .model == "groq/openai/gpt-oss-120b" and .input_tokens == 79
    and .output_tokens == 21 and .cost_usd == 0.00003074' "$SESSION_DIR/.usage.jsonl"
  run "$SCRIPT_PATH" --usage
  [[ "$output" == *"groq/gpt-oss-120b  low"* ]]
  run "$SCRIPT_PATH" --history
  [[ "$output" == *"1L groq" ]]
  run "$SCRIPT_PATH" --no-pager --session q
  [[ "$(strip_ansi <<< "$output")" == *"groq/gpt-oss-120b · low"* ]]
}

@test "-r sends the answered turns again, and each turn has its own cost" {
  groq "one"
  ask -r "two"
  [ "$status" -eq 0 ]
  [ "$(jq -c '[.messages[] | [.role, .content]]' "$LOG/2.json")" = \
    '[["user","one"],["assistant","Yes, **prime**."],["user","two"]]' ]
  jq -e '.turn_count == 2 and .cost_usd == 0.00006148 and .turns[1].cost_usd == 0.00003074' "$SESSION_DIR/one.json"
}

@test "the list with the prices is fetched once" {
  groq "q"
  groq "q"
  [ "$(wc -l < "$LOG/lists")" -eq 1 ]
  touch -d '40 days ago' "$XDG_CACHE_HOME/ai-ask/models-groq.tsv"
  groq "q"
  [ "$(wc -l < "$LOG/lists")" -eq 2 ]
}

@test "with no price there is an answer and no cost" {
  export CURL_STUB_MODELS=/dev/null
  groq "q"
  [ "$status" -eq 0 ]
  jq -e '.cost_usd == null' "$SESSION_DIR/q.json"
}

@test "Groq's error is shown, exits 1 and saves no session" {
  printf '{"error":{"message":"Invalid API Key","code":"invalid_api_key"}}' > "$TEST_TEMP_DIR/reply"
  CURL_STUB_FIXTURE="$TEST_TEMP_DIR/reply" CURL_STUB_HTTP=401 groq "q"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"Groq: Invalid API Key"* ]]
  [ ! -e "$SESSION_DIR/q.json" ]
  jq -e '.status == "error"' "$SESSION_DIR/.usage.jsonl"
}

@test "a refusal that is not JSON, and no connection, are explained" {
  echo '<html>' > "$TEST_TEMP_DIR/reply"
  CURL_STUB_FIXTURE="$TEST_TEMP_DIR/reply" CURL_STUB_HTTP=502 groq "q"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"Groq: HTTP 502"* ]]
  CURL_STUB_FIXTURE=/dev/null CURL_STUB_HTTP=000 CURL_STUB_EXIT="6 Could not resolve host: api.groq.com" groq "q"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"Groq: Could not resolve host"* ]]
}

@test "an answer that breaks off keeps its text, as an error, and is not sent again" {
  grep -v '"finish_reason":"stop"\|DONE' "$FIXTURES_DIR/groq_answer.sse" | grep -v '"usage"' > "$TEST_TEMP_DIR/reply"
  CURL_STUB_FIXTURE="$TEST_TEMP_DIR/reply" CURL_STUB_EXIT="56 Recv failure" groq "one"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"Groq: Recv failure"* ]]
  jq -e '.is_error and .answer == "Yes, **prime**."' "$SESSION_DIR/one.json"
  ask -r "two"
  [ "$status" -eq 0 ]
  [ "$(jq -c '[.messages[].content]' "$LOG/2.json")" = '["two"]' ]
}

@test "an error in the middle of the stream" {
  { head -4 "$FIXTURES_DIR/groq_answer.sse"; echo 'data: {"error":{"message":"over capacity"}}'; } > "$TEST_TEMP_DIR/reply"
  CURL_STUB_FIXTURE="$TEST_TEMP_DIR/reply" groq "q"
  [ "$status" -eq 1 ]
  [ "$(grep -c "over capacity" <<< "$stderr")" -eq 1 ]
}

@test "an answer cut off at the model's limit says so" {
  sed 's/"finish_reason":"stop"/"finish_reason":"length"/' "$FIXTURES_DIR/groq_answer.sse" > "$TEST_TEMP_DIR/reply"
  CURL_STUB_FIXTURE="$TEST_TEMP_DIR/reply" groq "q"
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"cut off"* ]]
}

@test "an unknown model saves nothing" {
  printf '{"error":{"message":"The model `x` does not exist","code":"model_not_found"}}' > "$TEST_TEMP_DIR/reply"
  CURL_STUB_FIXTURE="$TEST_TEMP_DIR/reply" CURL_STUB_HTTP=404 groq -m x "q"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *'The model `x` does not exist'*"back to openai/gpt-oss-120b"* ]]
  [ ! -e "$SESSION_DIR/q.json" ]
}

@test "no key, a bad key or no curl: an error before anything is asked" {
  unset GROQ_API_KEY
  groq "q"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"needs an API key in GROQ_API_KEY"* ]]
  GROQ_API_KEY='a" b' groq "q"
  [ "$status" -eq 1 ]
  [ ! -e "$LOG" ]
}

@test "model and effort: the file's groq settings, never claude's variables" {
  printf '%s\n' provider=groq model_groq=openai/gpt-oss-20b effort_groq=high > "$XDG_CONFIG_HOME/ai-ask/config"
  AI_ASK_MODEL=opus AI_ASK_EFFORT=max ask "q"
  jq -e '.model == "openai/gpt-oss-20b" and .reasoning_effort == "high"' "$LOG/1.json"
  ask -m qwen/qwen3.8-27b -e default "q"
  jq -e '.model == "qwen/qwen3.8-27b" and .reasoning_format == "parsed" and (has("reasoning_effort") | not)' "$LOG/2.json"
  # And back
  ask -p claude "q"
  [ "$(wc -l < "$CLAUDE_STUB_LOG")" -eq 1 ]
}

@test "AI_ASK_PROVIDER is the default, and a bad provider is an error" {
  AI_ASK_PROVIDER=groq ask "q"
  [ -e "$LOG/1.json" ]
  AI_ASK_PROVIDER=nope ask "q"
  [ "$status" -eq 1 ]
  ask --provider=nope "q"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"must be one of: claude groq"* ]]
  groq --claude-arg --add-dir "q"
  [ "$status" -eq 1 ]
}

@test "a session stays with its provider; -p with a plain -r picks that one's newest" {
  groq "with groq"
  touch -d '1 minute ago' "$SESSION_DIR/with-groq.json"
  ask "with claude"
  groq -r "more"
  [ "$status" -eq 0 ]
  jq -e '.messages[0].content == "with groq"' "$LOG/2.json"
  ask -p claude --resume=with-groq "more"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"with-groq is with groq, not claude"* ]]
  rm "$SESSION_DIR/with-groq.json"
  groq -r "more"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"no saved session with groq"* ]]
}

@test "chat: /provider starts a new conversation with the other one's settings" {
  LINES_IN=("one" "/provider groq" "two" "three" "/status" "/provider nope" "/effort max" "/model default" "/provider claude" "four")
  chat
  [ "$status" -eq 0 ]
  [ "$(jq -c '[.messages[].content]' "$LOG/2.json")" = '["two","Yes, **prime**.","three"]' ]
  [ "$(wc -l < "$CLAUDE_STUB_LOG")" -eq 2 ]
  ! tail -1 "$CLAUDE_STUB_LOG" | grep -q -- --resume
  [[ "$output" == *"provider: groq, model: openai/gpt-oss-120b, effort: low; new conversation"* ]]
  [[ "$output" == *"provider must be one of: claude groq"* ]]
}

@test "chat: /provider without a key stays where it was" {
  unset GROQ_API_KEY
  LINES_IN=("/provider groq" "one")
  chat
  [[ "$output" == *"needs an API key"* ]]
  [ "$(wc -l < "$CLAUDE_STUB_LOG")" -eq 1 ]
}

@test "chat: /retry after a failure asks once more, without the failed turn" {
  LINES_IN=("one" "/retry")
  CURL_STUB_FIXTURE=/dev/null CURL_STUB_EXIT="7 refused" chat -p groq
  [ "$(jq -c '[.messages[].content]' "$LOG/2.json")" = '["one"]' ]
}

@test "stopping an answer stops curl" {
  CURL_STUB_DELAY=1 "$SCRIPT_PATH" --no-pager -p groq "q" > /dev/null 2>&1 &
  local pid=$! i
  for ((i = 0; i < 50; i++)); do [[ -e "$LOG/1.json" ]] && break; sleep 0.1; done
  kill -TERM "$pid"
  wait "$pid" || true
  sleep 0.5
  ! pgrep -f "^/bin/bash $STUB_DIR/curl .*$TEST_TEMP_DIR"
}

@test "--refresh saves the models that chat; --model lists them; completion offers them" {
  run --separate-stderr "$SCRIPT_PATH" -p groq --refresh
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  [[ "${lines[1]}" == "openai/gpt-oss-120b  GPT OSS 120B  131k context, \$0.33 in and \$0.71 out per million tokens" ]]
  [ ! -e "$XDG_CACHE_HOME/ai-ask/models.tsv" ]
  run "$SCRIPT_PATH" --help openai/gpt-oss-120b
  [[ "$output" == *"ai-ask -p groq -m openai/gpt-oss-120b"* ]]
  CURL_STUB_MODELS=/dev/null run "$SCRIPT_PATH" -p groq --refresh
  [ "$status" -eq 1 ]

  local form
  eval "$("$SCRIPT_PATH" --completions bash)"
  comp() { COMP_WORDS=(ai-ask "$@") COMP_CWORD=$#; COMPREPLY=(); _ai_ask; }
  comp -p groq -m ""
  [ "${COMPREPLY[*]}" = "allam-2-7b openai/gpt-oss-120b" ]
  comp --provider = groq --model = o
  [ "${COMPREPLY[*]}" = "openai/gpt-oss-120b" ]
  comp -m o
  [ "${COMPREPLY[*]}" = "opus" ]
  comp --provider = g
  [ "${COMPREPLY[*]}" = "groq" ]
}

@test "fish completes the models of the provider on the line" {
  command -v fish > /dev/null || skip "fish is not installed"
  "$SCRIPT_PATH" --completions fish > "$TEST_TEMP_DIR/c.fish"
  comp() { fish --no-config -c 'source $argv[1]; complete -C "ai-ask $argv[2]"' "$TEST_TEMP_DIR/c.fish" "$1"; }
  [[ "$(comp "-p groq -m ")" == *"openai/gpt-oss-20b"* ]]
  "$SCRIPT_PATH" -p groq --refresh > /dev/null
  [[ "$(comp "--provider=groq -m ")" == *$'openai/gpt-oss-120b\tGPT OSS 120B: 131k context'*'per million tokens' ]]
  [[ "$(comp "-m ")" == *"Claude Opus"* ]]
}

@test "zsh completes the models of the provider on the line" {
  command -v zsh > /dev/null || skip "zsh is not installed"
  "$SCRIPT_PATH" --completions zsh > "$TEST_TEMP_DIR/_ai-ask"
  "$SCRIPT_PATH" -p groq --refresh > /dev/null
  run zsh -f -c 'words=(ai-ask -p groq -m "") CURRENT=5; compdef() { }; _describe() { print -rl -- $values }
    source $1; _ai-ask_model; words=(ai-ask -m "") CURRENT=3; _ai-ask_model' zsh "$TEST_TEMP_DIR/_ai-ask"
  [[ "$output" == *"openai/gpt-oss-120b:GPT OSS 120B: 131k"*"opus:Claude Opus"* ]]
}

@test "--split passes on the provider, and only a model given with -m" {
  export TMUX="/tmp/fake,1,0" CLAUDE_STUB_TMUX_LOG="$TEST_TEMP_DIR/tmux"
  groq --split=h "q"
  [ "$status" -eq 0 ]
  grep -q -- "'--provider' 'groq'" "$TEST_TEMP_DIR/tmux"
  ! grep -q -- --model "$TEST_TEMP_DIR/tmux"
}

@test "an answer that cannot be read is not blamed on claude" {
  mkdir "$TEST_TEMP_DIR/bin"
  # Only the filter of the stream fails
  cat > "$TEST_TEMP_DIR/bin/jq" << EOF
#!/bin/bash
if [[ " \$* " == *" --argjson began "* ]]; then echo "jq: broken" >&2; exit 5; fi
exec $(command -v jq) "\$@"
EOF
  chmod +x "$TEST_TEMP_DIR/bin/jq"
  PATH="$TEST_TEMP_DIR/bin:$PATH" run "$SCRIPT_PATH" --no-pager -p groq "q"
  [ "$status" -eq 1 ]
  [[ "$output" == *"reading Groq's answer exited with status 5"*"jq: broken"* && "$output" != *claude* ]]
}

@test "-r --claude-arg is refused for a session on Groq" {
  run "$SCRIPT_PATH" --no-pager -p groq "first"
  run "$SCRIPT_PATH" --no-pager -r --claude-arg=--foo "second"
  [ "$status" -eq 1 ]
  [[ "$output" == *"--claude-arg is only for claude"* ]]
  [ "$(jq .turn_count "$SESSION_DIR/first.json")" -eq 1 ]
}

@test "-p groq -r finds its session behind others, one of them broken" {
  run "$SCRIPT_PATH" --no-pager -p groq "first"
  touch -d '-1 hour' "$SESSION_DIR/first.json"
  run "$SCRIPT_PATH" --no-pager -p claude "newer"
  run "$SCRIPT_PATH" --no-pager -p groq -r "second"
  [ "$(jq .turn_count "$SESSION_DIR/first.json")" -eq 2 ]
  touch -d '-1 hour' "$SESSION_DIR/first.json"
  echo '{broken' > "$SESSION_DIR/bad.json"
  run "$SCRIPT_PATH" --no-pager -p groq -r "third"
  [ "$(jq .turn_count "$SESSION_DIR/first.json")" -eq 3 ]
}

limited() { export CURL_STUB_LIMITED="Rate limit reached: Limit 8000, Used 7000. Please try again in $1. Need more tokens?"; }

@test "chat: refused for the limit a minute, it waits and asks once more" {
  limited 760ms
  LINES_IN=("one")
  chat -p groq
  [ "$status" -eq 0 ]
  [[ "$output" == *"Rate limit reached"*"asking again in 1s"* ]]
  [ "$(ls "$LOG" | grep -c json)" -eq 2 ]
  [ "$(jq -c '[.turn_count, .is_error]' "$SESSION_DIR/one.json")" = '[1,false]' ]
}

@test "a longer limit, or a question outside a chat, is not waited for" {
  limited 5h2m1s
  LINES_IN=("one")
  chat -p groq
  [ "$status" -eq 1 ]
  [[ "$output" != *"asking again"* ]]
  rm -r "$LOG"
  limited 1s
  ask -p groq "one"
  [ "$status" -eq 1 ]
  [[ "$output$stderr" != *"asking again"* ]]
  [ "$(ls "$LOG" | grep -c json)" -eq 1 ]
}

@test "chat: Ctrl-C ends the wait, and /retry asks" {
  limited 1m30s
  AI_ASK_FORCE_INTERACTIVE='' run python3 "$BATS_TEST_DIRNAME/helpers/pty_run.py" 'expect:> ' 'send:one\r' 'expect:asking again in 9' \
    'send:\x03' 'expect:not asked again' 'send:/retry\r' 'expect:chunks' 'expect:> ' 'send:exit\r' -- "$SCRIPT_PATH" --no-pager -p groq
  [ "$status" -eq 0 ]
  [ "$(ls "$LOG" | grep -c json)" -eq 2 ]
}

@test "limit_wait: every form of time Groq gives" {
  source_ai_ask
  local text want got
  while read -r text want; do
    limit_wait got "Please try again in $text. More."
    [ "$got" = "$want" ]
  done << EOF
7.66s 8
1m2.5s 63
2m 120
1h2m3s 3724
760ms 1
08s 9
soon 0
EOF
  limit_wait got "Rate limit reached"
  [ "$got" = 0 ]
}

@test "words that come at once are shown together, and all of them" {
  local i
  for i in $(seq 200); do printf 'data: {"id":"c1","choices":[{"index":0,"delta":{"content":"w%d "}}]}\n\n' "$i"; done > "$TEST_TEMP_DIR/fast"
  cp "$TEST_TEMP_DIR/fast" "$TEST_TEMP_DIR/broken"
  printf 'data: {"id":"c1","choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n' >> "$TEST_TEMP_DIR/fast"
  CURL_STUB_FIXTURE="$TEST_TEMP_DIR/fast" ask -p groq --save-raw "fast"
  [ "$status" -eq 0 ]
  [ "$(jq -r .answer "$SESSION_DIR/fast.json")" = "$(printf 'w%d ' $(seq 200))" ]
  [ "$(grep -c content_block_delta "$SESSION_DIR/fast.jsonl")" -lt 100 ]
  # One that breaks off keeps what was waiting
  CURL_STUB_FIXTURE="$TEST_TEMP_DIR/broken" ask -p groq "broken"
  [ "$(jq -r .answer "$SESSION_DIR/broken.json" | wc -w)" -eq 200 ]
}
