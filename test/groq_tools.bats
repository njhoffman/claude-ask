#!/usr/bin/env bats
# --tools: Groq's web search and Python, with test/stubs/curl in curl's place.
# groq_search.sse and groq_code.sse are recorded, with the ids replaced and the long
# tool outputs cut.

bats_require_minimum_version 1.5.0

load test_helper

setup() {
  common_setup
  export PATH="$STUB_DIR:$PATH" GROQ_API_KEY=gsk_test123
  LOG="$TEST_TEMP_DIR/groq"
  SEARCH="$FIXTURES_DIR/groq_search.sse"
  CODE="$FIXTURES_DIR/groq_code.sse"
}

groq() { run --separate-stderr "$SCRIPT_PATH" --no-pager -p groq "$@"; }
chat() { AI_ASK_FORCE_INTERACTIVE=1 run "$SCRIPT_PATH" --no-pager "$@" < <(printf '%s\n' "${LINES_IN[@]}"); }
requested() { jq -c '[.tools[]?.type]' "$LOG/$1.json"; }

# reply DELTA...: a stream of these deltas (JSON), as a file for the stub
reply() {
  local delta
  for delta in "$@"; do
    printf 'data: {"id":"c1","choices":[{"index":0,"delta":%s}]}\n\n' "$delta"
  done > "$TEST_TEMP_DIR/reply"
  printf 'data: {"id":"c1","choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n' >> "$TEST_TEMP_DIR/reply"
  export CURL_STUB_FIXTURE="$TEST_TEMP_DIR/reply"
}
opened() { # INDEX URL
  printf '{"executed_tools":[{"name":"browser.open","index":%d,"arguments":"{}","output":"L0: \\nL1: URL: %s\\nL2: x"}]}' "$1" "$2"
}

@test "tools: none unless asked for, then the ones asked for" {
  groq "q"
  [ "$(requested 1)" = '[]' ]
  jq -e 'has("tools") | not' "$LOG/1.json"
  groq --tools=search "q"
  [ "$(requested 2)" = '["browser_search"]' ]
  groq --tools code "q"
  [ "$(requested 3)" = '["code_interpreter"]' ]
  groq --tools=search,code "q"
  [ "$(requested 4)" = '["browser_search","code_interpreter"]' ]
}

@test "tools: the setting is the default, --tools=none wins, claude is left alone" {
  echo tools_groq=search >> "$XDG_CONFIG_HOME/ai-ask/config"
  groq "q"
  [ "$(requested 1)" = '["browser_search"]' ]
  groq --tools=none "q"
  [ "$(requested 2)" = '[]' ]
  # Another model has none: it is asked without, since they were not asked for
  groq -m qwen/qwen3.8-27b "q"
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  [ "$(requested 3)" = '[]' ]
  run "$SCRIPT_PATH" --no-pager -p claude "q"
  [ "$status" -eq 0 ]
}

@test "tools: a bad list, claude, or a model without them is an error before asking" {
  groq --tools=web "q"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"must be one of: none search code search,code"* ]]
  groq --tools "search code" "q"
  [ "$status" -eq 1 ]
  groq --tools=search -m qwen/qwen3.8-27b "q"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"qwen/qwen3.8-27b has no tools on Groq"* ]]
  run "$SCRIPT_PATH" -p claude --tools=search "q"
  [ "$status" -eq 1 ]
  [[ "$output" == *"claude has its own"* ]]
  [ ! -e "$LOG" ]
}

@test "a search: the mark becomes a link, and the uses are counted and saved" {
  CURL_STUB_FIXTURE="$SEARCH" groq --tools=search "q"
  [ "$status" -eq 0 ]
  local answer=$'The latest stable release of tmux is version\u202f3.8 [1].\n\nSources:\n\n- [1] Releases · tmux/tmux · GitHub: https://github.com/tmux/tmux/releases/'
  [ "$(jq -r .answer "$SESSION_DIR/q.json")" = "$answer" ]
  jq -e '.turns[0] | .tools == "search" and .tool_calls == {searches: 1, pages: 1}' "$SESSION_DIR/q.json"
  local shown
  shown=$(strip_ansi <<< "$output")
  # The bar is drawn between the pieces of the text
  [[ "$shown" == *" [1]"*"- [1] Releases"*"https://github.com/tmux/tmux/releases/"* ]]
  [[ "$shown" == *"| 1 search, 1 page"* ]]
  jq -e '.tool_calls == {searches: 1, pages: 1}' "$SESSION_DIR/.usage.jsonl"
  run "$SCRIPT_PATH" --usage
  [[ "$output" == *"  1 search, 1 page"* ]]
}

@test "stdout not a terminal: the answer and its links, no bar" {
  CURL_STUB_FIXTURE="$SEARCH" run env -u AI_ASK_FORCE_TTY "$SCRIPT_PATH" -p groq --tools=search "q" 2> /dev/null
  [[ "${lines[0]}" == "The latest"*"3.8 [1]." ]]
  [[ "${lines[-1]}" == "- [1] "*"https://github.com/tmux/tmux/releases/" ]]
}

@test "Python: the code shows while it runs, and the runs are counted" {
  CURL_STUB_FIXTURE="$CODE" CURL_STUB_DELAY=0.02 groq --tools=code "q"
  [ "$status" -eq 0 ]
  local shown
  shown=$(strip_ansi <<< "$output")
  [[ "$shown" == *"Python: import sympy as sp; primes = "* ]]
  [[ "$shown" == *"| 3 runs"* ]]
  [ "$(jq -r .answer "$SESSION_DIR/q.json")" = "2827005" ]
}

@test "the search and the page show while they run" {
  CURL_STUB_FIXTURE="$SEARCH" CURL_STUB_DELAY=0.02 groq --tools=search "q"
  local shown
  shown=$(strip_ansi <<< "$output")
  [[ "$shown" == *"Search: latest stable release of tmux"* ]]
  [[ "$shown" == *"Page: https://github.com/tmux/tmux/releases/"* ]]
}

@test "marks: numbered by page, once in a row, unknown pages left out, other brackets kept" {
  reply "$(opened 0 https://a.example/)" "$(opened 1 https://b.example/)" \
    '{"content":"B【1†L1"}' '{"content":"-L2】【1†L9】 A 【0†L3】, none【7†L1】, 【note】 b【"}' '{"content":"1】 end【"}'
  groq --tools=search "q"
  [ "$(jq -r .answer "$SESSION_DIR/q.json")" = \
    $'B [1] A [2], none, 【note】 b【1】 end【\n\nSources:\n\n- [1] https://b.example/\n- [2] https://a.example/' ]
}

@test "marks are left as they are when no page was opened" {
  reply '{"content":"x【1†L1】"}'
  groq "q"
  [ "$(jq -r .answer "$SESSION_DIR/q.json")" = "x【1†L1】" ]
}

@test "text on both sides of a tool has a blank line between" {
  reply '{"content":"Looking."}' "$(opened 0 https://a.example/)" '{"content":"Found."}'
  groq --tools=search "q"
  [ "$(jq -r .answer "$SESSION_DIR/q.json")" = $'Looking.\n\nFound.' ]
}

@test "control characters in a page's title do not reach the terminal" {
  reply '{"executed_tools":[{"name":"browser.search","index":0,"arguments":"{\"query\":\"a\\u001b]0;bad\\u0007\"}","output":"URL: https://exa.ai/s","search_results":{"results":[{"title":"T\u001b]0;bad\u0007\nx","url":"https://a.example/"}]}}]}' \
    "$(opened 1 https://a.example/)" '{"content":"y【1†L1】"}'
  groq --tools=search "q"
  [[ "$output" != *$'\e]0;'* ]]
  [[ "$output" == *"https://a.example/"* ]]
}

@test "a rate limit with tools on says what to do" {
  printf '{"error":{"message":"Rate limit reached","code":"rate_limit_exceeded"}}' > "$TEST_TEMP_DIR/reply"
  export CURL_STUB_FIXTURE="$TEST_TEMP_DIR/reply" CURL_STUB_HTTP=429
  groq --tools=search "q"
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"Rate limit reached (what the tools read counts: wait a moment"* ]]
  groq "q"
  [[ "$stderr" != *"tools"* ]]
}

@test "-r keeps the session's tools, over the setting; --tools wins" {
  groq --tools=code "one"
  echo tools_groq=search >> "$XDG_CONFIG_HOME/ai-ask/config"
  groq -r "two"
  [ "$(requested 2)" = '["code_interpreter"]' ]
  groq -r --tools=none "three"
  [ "$(requested 3)" = '[]' ]
  groq -r "four"
  [ "$(requested 4)" = '[]' ]
}

@test "chat: /tools shows and sets them, and refuses what cannot be" {
  LINES_IN=("/tools" "/tools search" "one" "/tools web" "/model qwen/qwen3.8-27b" "/tools code" "two" "/status" "/provider claude" "/tools search")
  chat -p groq
  [ "$status" -eq 0 ]
  [ "$(requested 1)" = '["browser_search"]' ]
  [ "$(requested 2)" = '[]' ]
  [[ "$output" == *"tools: none"*"tools: search"*"tools must be one of"*"has no tools on Groq"* ]]
  [[ "$output" == *"asking without tools, which qwen/qwen3.8-27b does not have"* ]]
  [[ "$output" == *"tools:   search"*"claude has its own"* ]]
}

@test "chat: Tab completes /tools and its lists" {
  source_ai_ask
  chat_complete "/to" 3
  [ "$COMPLETE_LINE" = "/tools " ]
  chat_complete "/tools search," 14
  [ "$COMPLETE_LINE" = "/tools search,code " ]
}

@test "--split passes the tools on" {
  export TMUX="/tmp/fake,1,0" CLAUDE_STUB_TMUX_LOG="$TEST_TEMP_DIR/tmux"
  groq --tools=search,code --split=h "q"
  [ "$status" -eq 0 ]
  grep -q -- "'--tools' 'search,code'" "$TEST_TEMP_DIR/tmux"
}

@test "tool calls of an odd shape: the answer still comes" {
  local call
  for call in '{"name":"browser.open","index":0,"arguments":"{\\"id\\":1,\\"cursor\\":\\"0\\"}"}' \
    '{"name":"python","index":0,"arguments":{"code":"print(1)"},"output":{"a":1}}' \
    '{"name":"browser.search","index":0,"arguments":"{}","output":"L1: URL: https://a.b/c","search_results":[]}' \
    '{"name":["x"],"index":{"a":1},"arguments":"[1]","output":5}' \
    '{"name":"browser.open","index":0,"arguments":"{\\"id\\":{\\"a\\":1},\\"cursor\\":[]}"}' '7'; do
    reply "{\"executed_tools\":[$call]}" '{"content":"still here"}'
    groq --tools=search "q"
    [ "$status" -eq 0 ]
    [[ "$output" == *"still here"* ]]
  done
  reply '{"executed_tools":[{"name":"python","index":0,"arguments":{"code":"print(1)"}}]}' '{"content":"x"}'
  groq --tools=code --save-raw "raw one"
  grep -q '"command":"print(1)"' "$SESSION_DIR/raw-one.jsonl"
}

@test "a link number and its page can be strings" {
  reply '{"executed_tools":[{"name":"browser.search","index":0,"arguments":"{}","output":"L1: URL: https://s.x/","search_results":{"results":[{"url":"https://a.b/0"},{"url":"https://a.b/1"}]}}]}' \
    '{"executed_tools":[{"name":"browser.open","index":1,"arguments":"{\"id\":\"1\",\"cursor\":\"0\"}"}]}' '{"content":"x"}'
  groq --tools=search --save-raw "linked"
  grep -q '"url":"https://a.b/1"' "$SESSION_DIR/linked.jsonl"
}
