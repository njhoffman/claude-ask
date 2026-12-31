#!/usr/bin/env bats
# Test the usage log (a line per request) and --usage

bats_require_minimum_version 1.5.0

load test_helper

setup() {
  common_setup
  LOG="$SESSION_DIR/.usage.jsonl"
}

# transcript LEVEL ID: the file claude keeps, with an answer at LEVEL
transcript() {
  mkdir -p "$CLAUDE_CONFIG_DIR/projects/-p"
  printf '{"type":"assistant","effort":"%s"}\n' "$1" > "$CLAUDE_CONFIG_DIR/projects/-p/$2.jsonl"
}

fixture_id() { jq -r 'select(.session_id) | .session_id' "$CLAUDE_STUB_FIXTURE" | head -1; }

# entry TIME MODEL EFFORT INPUT OUTPUT MS COST STATUS: a line for the log
entry() {
  jq -nc --arg t "$1" --arg m "$2" --arg e "$3" --argjson i "$4" --argjson o "$5" --argjson d "$6" \
    --argjson c "$7" --arg s "$8" '{time: $t, status: $s, model: $m, effort: $e, input_tokens: $i,
      output_tokens: $o, duration_ms: $d, cost_usd: $c}' >> "$LOG"
}

@test "an answer is logged: model, effort, all input tokens and their parts, output, time" {
  transcript medium "$(fixture_id)"
  CLAUDE_STUB_DELAY=0.05 run "$SCRIPT_PATH" --no-pager "a private question"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$LOG")" -eq 1 ]
  jq -e --arg id "$(fixture_id)" '.status == "ok" and (.model | startswith("claude-sonnet"))
    and .effort == "medium" and .input_tokens == 12500 and .uncached_input_tokens == 500
    and .cache_write_tokens == 8000 and .cache_read_tokens == 4000 and .output_tokens == 15
    and .cost_usd == 0.012345 and .claude_ms == 3200 and .session_id == $id
    and .duration_ms >= 100 and .duration_ms < 60000
    and (.time | fromdateiso8601 | . > now - 60 and . <= now)' "$LOG"
  # Nothing of the question, and only the user can read it
  ! grep -q private "$LOG"
  [ "$(stat -c %a "$LOG")" = 600 ]
}

@test "the status bar and --session count the cached input tokens too" {
  run "$SCRIPT_PATH" --no-pager "q"
  [[ "$(strip_ansi <<< "$output" | grep done | tail -1)" == *"in:12.5k out:15"* ]]
  run "$SCRIPT_PATH" --no-pager --session q
  [[ "$(strip_ansi <<< "$output")" == *"in:12.5k out:15"* ]]
}

@test "with no known effort it is null; -e is logged as given" {
  run "$SCRIPT_PATH" --no-pager "q"
  run "$SCRIPT_PATH" --no-pager -e high "q"
  [ "$(jq -c .effort "$LOG" | paste -sd ' ')" = 'null "high"' ]
}

@test "each turn of a chat gets its own line and its own numbers" {
  CLAUDE_ASK_FORCE_INTERACTIVE=1 run "$SCRIPT_PATH" --no-pager < <(printf 'one\n/effort max\ntwo\n')
  [ "$(jq -c .effort "$LOG" | paste -sd ' ')" = 'null "max"' ]
  # The stub reports the same running cost twice: the second added nothing
  [ "$(jq -c .cost_usd "$LOG" | paste -sd ' ')" = '0.012345 0' ]
}

@test "a claude that fails is logged as an error, without tokens" {
  export CLAUDE_STUB_LOG="$TEST_TEMP_DIR/calls" CLAUDE_STUB_FAIL_CALL=1
  run "$SCRIPT_PATH" --no-pager -m opus -e low "q"
  [ "$status" -eq 1 ]
  jq -e '.status == "error" and .model == "opus" and .effort == "low"
    and .input_tokens == null and .output_tokens == null and .cost_usd == null' "$LOG"
}

@test "an error result and an unknown model are logged once each" {
  CLAUDE_STUB_FIXTURE="$FIXTURES_DIR/result_error.jsonl" run "$SCRIPT_PATH" --no-pager "q"
  [ "$status" -eq 1 ]
  CLAUDE_STUB_UNKNOWN_MODEL=nope run "$SCRIPT_PATH" --no-pager -m nope "q"
  [ "$status" -eq 1 ]
  [ "$(jq -r .status "$LOG" | paste -sd ' ')" = "error error" ]
}

@test "a request stopped half way is logged with the tokens that came" {
  export CLAUDE_STUB_FIXTURE="$TEST_TEMP_DIR/f" sig
  {
    printf '%s\n' '{"type":"system","subtype":"init","session_id":"s","model":"claude-opus-5-5"}'
    printf '%s\n' '{"type":"stream_event","event":{"type":"message_start","message":{"id":"m1","usage":{"input_tokens":2,"cache_read_input_tokens":100,"output_tokens":1}}}}'
    printf '%s\n' '{"type":"assistant","message":{"id":"m1","content":[{"type":"text","text":"first"}],"usage":{"input_tokens":2,"cache_read_input_tokens":100,"output_tokens":1}}}'
    printf '%s\n' '{"type":"stream_event","event":{"type":"message_delta","usage":{"input_tokens":2,"cache_read_input_tokens":100,"output_tokens":40}}}'
    printf '%s\n' '{"type":"stream_event","event":{"type":"message_start","message":{"id":"m2","usage":{"input_tokens":3,"cache_creation_input_tokens":50,"output_tokens":1}}}}'
    printf '%s\n' '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"HALFWAY"}}}'
    for _ in {1..100}; do printf '%s\n' '{"type":"rate_limit_event"}'; done
  } > "$CLAUDE_STUB_FIXTURE"
  for sig in INT TERM; do
    rm -f "$LOG"
    CLAUDE_STUB_DELAY=0.1 env --default-signal=INT "$SCRIPT_PATH" --no-pager "q" > "$TEST_TEMP_DIR/out" 2>&1 &
    timeout 20 bash -c 'until grep -q HALFWAY "$0"; do sleep 0.05; done' "$TEST_TEMP_DIR/out"
    kill -"$sig" "$!"
    wait "$!" || true
    [ "$(wc -l < "$LOG")" -eq 1 ]
    jq -e '.status == "interrupted" and .model == "claude-opus-5-5" and .input_tokens == 155
      and .cache_read_tokens == 100 and .cache_write_tokens == 50 and .output_tokens == 41
      and .cost_usd == null and .duration_ms > 0' "$LOG"
  done
}

@test "a log that cannot be written is said, and the answer is fine" {
  mkdir "$LOG"
  run --separate-stderr "$SCRIPT_PATH" --no-pager "q"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Paris"* ]]
  [[ "$stderr" == *"could not record the usage in $LOG"* ]]
}

@test "the log starts with the saved sessions' turns, once" {
  printf '%s' '{"session_id":"a","model":"claude-opus-5-5","timestamp":"2026-12-02T00:00:00Z","turns":[
    {"question":"q","answer":"a","model":"claude-opus-5-5","effort":"high","cost_usd":0.5,"duration_ms":2000,
     "usage":{"input_tokens":1,"cache_read_input_tokens":9,"output_tokens":5},"totals":{"cost_usd":0.5},"timestamp":"2026-12-01T00:00:00Z"},
    {"question":"r","answer":"","is_error":true,"timestamp":"2026-12-02T00:00:00Z"}]}' > "$SESSION_DIR/a.json"
  # From before turns, and one that is not JSON
  printf '%s' '{"session_id":"b","model":"claude-haiku-5-5","question":"q","answer":"a","cost_usd":0.1,"timestamp":"2026-11-01T00:00:00Z"}' > "$SESSION_DIR/b.json"
  echo broken > "$SESSION_DIR/c.json"
  run "$SCRIPT_PATH" --usage
  [ "$status" -eq 0 ]
  run "$SCRIPT_PATH" --usage
  [ "$(jq -c '[.session_id, .status, .effort, .input_tokens, .duration_ms, .cost_usd, .imported]' "$LOG")" = \
'["b","ok",null,null,null,0.1,true]
["a","ok","high",10,2000,0.5,true]
["a","error",null,null,null,null,true]' ]
  [ -z "$(find "$SESSION_DIR" -name '*.tmp*')" ]
  # A new request is added after them, not imported again
  run "$SCRIPT_PATH" --no-pager "new"
  [ "$(wc -l < "$LOG")" -eq 4 ]
}

@test "--usage: newest first, and totals per model and effort" {
  entry 2026-12-01T10:00:00Z "claude-opus-5-6[1m]" high 1000 100 60000 0.5 ok
  entry 2026-12-01T11:00:00Z claude-opus-5-6 high 2000 200 5000 0.25 ok
  entry 2026-12-01T12:00:00Z claude-haiku-5-5-20260901 low 300 30 1500 0.01 interrupted
  echo "not json" >> "$LOG"
  TZ=UTC run "$SCRIPT_PATH" --usage
  [ "$status" -eq 0 ]
  [ "$output" = "\
Time              Model           Effort    Input   Output      Took       Cost
2026-12-01 12:00  haiku 5.5       low         300       30      1.5s    \$0.0100  interrupted
2026-12-01 11:00  opus 5.6        high       2.0k      200      5.0s    \$0.2500
2026-12-01 10:00  opus 5.6        high       1.0k      100      1m0s    \$0.5000

Requests          Model           Effort    Input   Output      Took       Cost
2                 opus 5.6        high       3.0k      300      1m5s    \$0.7500
1                 haiku 5.5       low         300       30      1.5s    \$0.0100
3                 all             -          3.3k      330      1m6s    \$0.7600" ]
}

@test "--usage=N lists N requests; the totals are still of all" {
  local i
  for i in {10..34}; do entry "2026-12-01T00:$i:00Z" claude-opus-5-6 high 1 1 1 0.1 ok; done
  run "$SCRIPT_PATH" --usage
  [ "$(grep -c '^2026' <<< "$output")" -eq 20 ]
  run "$SCRIPT_PATH" --usage=2
  [ "$(grep -c '^2026' <<< "$output")" -eq 2 ]
  [[ "${lines[-1]}" == "25 "* ]]
  for i in 0 x ""; do
    run "$SCRIPT_PATH" --usage="$i"
    [ "$status" -eq 1 ]
    [[ "$output" == *"--usage= takes a number"* ]]
  done
}

@test "--usage with nothing recorded says so" {
  run "$SCRIPT_PATH" --usage
  [ "$status" -eq 1 ]
  [ "$output" = "No usage recorded yet." ]
}

@test "the default log is beside the sessions directory" {
  export XDG_DATA_HOME="$TEST_TEMP_DIR/data"
  run env -u SESSION_DIR "$SCRIPT_PATH" --no-pager "q"
  [ "$status" -eq 0 ]
  [ -s "$XDG_DATA_HOME/claude-ask/usage.jsonl" ]
}
