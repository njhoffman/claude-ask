#!/usr/bin/env bats
# Test what --completions prints: the bash script by calling its function, the
# zsh one for syntax, with _arguments stubbed, the fish one with fish itself, and
# all three against the options --help lists

bats_require_minimum_version 1.5.0

load test_helper

setup() {
  common_setup
  BASH_COMP="$TEST_TEMP_DIR/ai-ask.bash"
  ZSH_COMP="$TEST_TEMP_DIR/_ai-ask"
  FISH_COMP="$TEST_TEMP_DIR/ai-ask.fish"
  "$SCRIPT_PATH" --completions bash > "$BASH_COMP"
  "$SCRIPT_PATH" --completions zsh > "$ZSH_COMP"
  "$SCRIPT_PATH" --completions=fish > "$FISH_COMP"
  # shellcheck disable=SC1090 # generated above
  source "$BASH_COMP"
}

# comp WORD...: complete the last WORD of "ai-ask WORD...", as bash
# splits it (an = is a word of its own)
comp() {
  COMP_WORDS=(ai-ask "$@")
  COMP_CWORD=$((${#COMP_WORDS[@]} - 1))
  COMPREPLY=()
  _ai_ask
}

# session NAME AGE: a saved session file AGE minutes old
session() {
  printf '{}\n' > "$SESSION_DIR/$1.json"
  touch -d "-$2 minutes" "$SESSION_DIR/$1.json"
}

# Every form of every switch, from the list they are all made from
help_options() {
  (
    source_ai_ask
    show() { printf '%s\n' "$1" "$2"; }
    help_switches show
  ) | grep -vx -- - | sort -u
}

@test "bash: options complete from -" {
  comp --th
  [ "${COMPREPLY[*]}" = "--theme --theme=" ]
  comp --no-
  [ "${COMPREPLY[*]}" = "--no-pager --no-stream" ]
}

@test "bash: effort levels, models and themes" {
  comp -e h
  [ "${COMPREPLY[*]}" = "high" ]
  comp --effort ""
  [ "${COMPREPLY[*]}" = "low medium high xhigh max" ]
  comp -m s
  [ "${COMPREPLY[*]}" = "sonnet" ]
  comp --theme ""
  [ "${COMPREPLY[*]}" = "minimal bubbles powerline" ]
}

@test "bash: --session completes saved session names" {
  session git-rebase 5
  session git-bisect 1
  session docker-volumes 3
  comp --session git
  [ "${#COMPREPLY[@]}" -eq 2 ]
  [[ " ${COMPREPLY[*]} " == *" git-rebase "* ]]
  [[ " ${COMPREPLY[*]} " == *" git-bisect "* ]]
  # An option after --session (it takes an optional argument)
  comp --session --hi
  [ "${COMPREPLY[*]}" = "--history --history=" ]
}

@test "bash: --resume= completes session names after the =" {
  session git-rebase 5
  session docker-volumes 3
  comp --resume = d
  [ "${COMPREPLY[*]}" = "docker-volumes" ]
  comp --resume =
  [ "${#COMPREPLY[@]}" -eq 2 ]
  # Without = in COMP_WORDBREAKS the word is not split
  comp --resume=gi
  [ "${COMPREPLY[*]}" = "git-rebase" ]
}

@test "bash: no sessions, no names" {
  comp --session ""
  [ "${#COMPREPLY[@]}" -eq 0 ]
  export SESSION_DIR="$TEST_TEMP_DIR/missing"
  comp --resume = ""
  [ "${#COMPREPLY[@]}" -eq 0 ]
}

@test "bash: --split= directions and --debug-log= files" {
  comp --split = ""
  [ "${COMPREPLY[*]}" = "h v auto" ]
  touch "$TEST_TEMP_DIR/ask.log"
  comp --debug-log = "$TEST_TEMP_DIR/ask"
  [ "${COMPREPLY[*]}" = "$TEST_TEMP_DIR/ask.log" ]
}

@test "bash: values after = for every option that takes them" {
  comp --effort = h
  [ "${COMPREPLY[*]}" = "high" ]
  comp --model = s
  [ "${COMPREPLY[*]}" = "sonnet" ]
  comp --theme = p
  [ "${COMPREPLY[*]}" = "powerline" ]
  session git-rebase 5
  comp --session = g
  [ "${COMPREPLY[*]}" = "git-rebase" ]
}

@test "bash: options ending in = are offered" {
  comp --resume
  [[ " ${COMPREPLY[*]} " == *" --resume= "* ]]
  comp --yank
  [ "${COMPREPLY[*]}" = "--yank --yank-code --yank-code=" ]
  # As one word, --yank-code= is at its value, a number: nothing to offer
  comp --yank-code=
  [ "${#COMPREPLY[@]}" -eq 0 ]
}

@test "bash: the question gets nothing" {
  comp "what is"
  [ "${#COMPREPLY[@]}" -eq 0 ]
  comp -e high ""
  [ "${#COMPREPLY[@]}" -eq 0 ]
}

@test "bash: it is registered for ai-ask" {
  run complete -p ai-ask
  [ "$status" -eq 0 ]
  [[ "$output" == *"-F _ai_ask ai-ask"* ]]
}

@test "all three cover every switch" {
  local opt missing=()
  while IFS= read -r opt; do
    [[ " $(echo $_ai_ask_options) " == *" $opt "* ]] || missing+=("bash:$opt")
    grep -qF -e ")$opt[" -e ")$opt=[" -e ")$opt=-[" -e "*$opt=[" "$ZSH_COMP" || missing+=("zsh:$opt")
    case "$opt" in
      --*) grep -qE -- "-l ${opt#--}( |\$)" "$FISH_COMP" || missing+=("fish:$opt") ;;
      *) grep -qE -- "-s ${opt#-}( |\$)" "$FISH_COMP" || missing+=("fish:$opt") ;;
    esac
  done < <(help_options)
  [ "$(help_options | wc -l)" -gt 20 ]
  if ((${#missing[@]})); then
    printf 'missing: %s\n' "${missing[@]}"
    false
  fi
}

@test "bash and zsh: every kind of value is offered, in the script's order" {
  source_ai_ask
  local kind
  for kind in "${HELP_KINDS[@]}"; do
    values_of "$kind"
    [ "${#VALUES_OF[@]}" -ge 2 ]
    if [[ "$kind" == model ]]; then
      grep -qF -- "_ai_ask_models ${VALUES_OF[*]})" "$BASH_COMP"
    else
      grep -qF -- "$kind) _ai_ask_reply \"\$2\" ${VALUES_OF[*]} ;;" "$BASH_COMP"
    fi
    grep -qF -- "'${VALUES_OF[0]}:${VALUES_TEXT[0]}'" "$ZSH_COMP"
  done
  values_of effort
  [ "${VALUES_OF[*]}" = "${EFFORT_LEVELS//,/}" ]
  values_of model
  [ "${VALUES_OF[*]}" = "${MODEL_ALIASES[*]}" ]
  values_of provider
  [ "${VALUES_OF[*]}" = "${PROVIDERS[*]}" ]
  values_of theme
  [ "${VALUES_OF[*]}" = "${THEMES[*]}" ]
}

@test "bash: ages for --prune, and the pages of --help" {
  comp --prune ""
  [ "${COMPREPLY[*]}" = "30d 8w 12h" ]
  comp --help xh
  [ "${COMPREPLY[*]}" = "xhigh" ]
  comp --help = bub
  [ "${COMPREPLY[*]}" = "bubbles" ]
}

@test "bash: shellcheck is clean" {
  command -v shellcheck > /dev/null || skip "shellcheck is not installed"
  run shellcheck -s bash "$BASH_COMP"
  [ "$status" -eq 0 ]
}

@test "zsh: the file parses" {
  command -v zsh > /dev/null || skip "zsh is not installed"
  run zsh -n "$ZSH_COMP"
  [ "$status" -eq 0 ]
}

@test "zsh: sessions are offered newest first" {
  command -v zsh > /dev/null || skip "zsh is not installed"
  session old-one 30
  session newest 1
  session middle 10
  # _arguments and _describe stubbed: print what they are given
  run zsh -fc '
    _arguments() { print -rl -- "$@" }
    _describe() { print -rl -- "${(@P)${@[-1]}}" }
    compdef() { }
    source "$1"
    _ai-ask_sessions' zsh "$ZSH_COMP"
  [ "$status" -eq 0 ]
  [ "$output" = $'newest\nmiddle\nold-one' ]
}

@test "zsh: _arguments gets every spec, with the value lists filled in" {
  command -v zsh > /dev/null || skip "zsh is not installed"
  run zsh -fc '
    _arguments() { print -rl -- "$@" }
    compdef() { }
    source "$1"
    _ai-ask' zsh "$ZSH_COMP"
  [ "$status" -eq 0 ]
  [[ "$output" == *"--effort=[Effort (thinking) level]:LEVEL:_ai-ask_effort"* ]]
  [[ "$output" == *"--theme=[Status bar theme]:THEME:_ai-ask_theme"* ]]
  [[ "$output" == *"--resume=-["*"::ID|N:_ai-ask_sessions"* ]]
  [[ "$output" == *"[Copy the answer's code blocks"* ]]
}

@test "zsh: real completion offers switches and values, described" {
  command -v zsh > /dev/null || skip "zsh is not installed"
  cat > "$TEST_TEMP_DIR/comp.zsh" << 'ZSH'
zmodload zsh/zpty
zpty z "HISTFILE= SHELL_HISTORY=off TERM=dumb COLUMNS=200 zsh -f -i"
send() { zpty -w z "$1" }
send "PS1=; unset zle_bracketed_paste; stty cols 200 rows 60; autoload -Uz compinit; compinit -D -u; LISTMAX=1000"
send "zstyle ':completion:*' verbose yes; source $1; print READY"
zpty -r -m z x '*READY*READY*' 2>/dev/null
zpty -w -n z "ai-ask $2"$'\t\t'
repeat 30; do sleep 0.1; while zpty -r -t z x; do print -rn -- "$x"; done; done
zpty -d z
ZSH
  run timeout 20 zsh -f "$TEST_TEMP_DIR/comp.zsh" "$ZSH_COMP" "--effort="
  [[ "$output" == *xhigh*"Still more thinking than high"* ]]
  run timeout 20 zsh -f "$TEST_TEMP_DIR/comp.zsh" "$ZSH_COMP" "--"
  [[ "$output" == *"--manpage"*"Print the man page and exit"* ]]
}

@test "zsh: sourced it registers itself, autoloaded it completes" {
  command -v zsh > /dev/null || skip "zsh is not installed"
  run zsh -fc 'compdef() { print -r -- "compdef $*" }; source "$1"' zsh "$ZSH_COMP"
  [ "$output" = "compdef _ai-ask ai-ask claude-ask groq-ask" ]
  head -1 "$ZSH_COMP" | grep -qx '#compdef ai-ask claude-ask groq-ask'
}

@test "--completions: each shell, and anything else is refused" {
  for shell in bash zsh fish; do
    run "$SCRIPT_PATH" --completions "$shell"
    [ "$status" -eq 0 ]
    [[ "$output" == *"ai-ask"* ]]
  done
  run "$SCRIPT_PATH" --completions powershell
  [ "$status" -eq 1 ]
  [[ "$output" == *"takes bash, zsh or fish"* ]]
  run "$SCRIPT_PATH" --completions
  [ "$status" -eq 1 ]
}

@test "--completions needs nothing else: a copy of the script alone, no jq" {
  mkdir "$TEST_TEMP_DIR/alone"
  cp "$SCRIPT_PATH" "$TEST_TEMP_DIR/alone/ai-ask"
  run env PATH="/usr/bin:/bin" "$TEST_TEMP_DIR/alone/ai-ask" --completions fish
  [ "$status" -eq 0 ]
  [[ "$output" == *"complete -c ai-ask"* ]]
  mkdir "$TEST_TEMP_DIR/nojq"
  ln -s "$(command -v bash)" "$TEST_TEMP_DIR/nojq/bash"
  ln -s "$(command -v cat)" "$TEST_TEMP_DIR/nojq/cat"
  ln -s "$(command -v env)" "$TEST_TEMP_DIR/nojq/env"
  run env PATH="$TEST_TEMP_DIR/nojq" "$TEST_TEMP_DIR/alone/ai-ask" --completions bash
  [ "$status" -eq 0 ]
  [[ "$output" == *"complete -F _ai_ask ai-ask"* ]]
}

@test "bash: eval of what it prints works, and completes the shell names" {
  run bash -c 'eval "$("$1" --completions bash)"; complete -p ai-ask' bash "$SCRIPT_PATH"
  [[ "$output" == *"-F _ai_ask ai-ask"* ]]
  comp --completions ""
  [ "${COMPREPLY[*]}" = "bash zsh fish" ]
  comp --completions = z
  [ "${COMPREPLY[*]}" = "zsh" ]
}

# fish_complete LINE: what real fish offers for LINE, one candidate a line
fish_complete() {
  run fish --no-config -c 'source $argv[1]; complete -C"$argv[2]"' "$FISH_COMP" "$1"
}

@test "fish: the script parses" {
  command -v fish > /dev/null || skip "fish is not installed"
  run fish --no-config --no-execute "$FISH_COMP"
  [ "$status" -eq 0 ]
}

@test "fish: options and their values complete" {
  command -v fish > /dev/null || skip "fish is not installed"
  fish_complete "ai-ask --the"
  [[ "$output" == --theme* ]]
  fish_complete "ai-ask --theme "
  [[ "$output" == *minimal* && "$output" == *powerline* ]]
  fish_complete "ai-ask --theme=b"
  [[ "$output" == *"--theme=bubbles"* ]]
  fish_complete "ai-ask -e "
  [[ "$output" == *xhigh$'\t'"Still more thinking than high"* ]]
  fish_complete "ai-ask --split="
  [[ "$output" == *"--split=auto"* ]]
  fish_complete "ai-ask --help pow"
  [[ "$output" == powerline* ]]
  fish_complete "ai-ask --completions "
  [[ "$output" == *bash* && "$output" == *fish* ]]
}

@test "fish: the models are the config file's provider's, and nothing is printed on stderr" {
  command -v fish > /dev/null || skip "fish is not installed"
  mkdir -p "$XDG_CONFIG_HOME/ai-ask"
  local setting
  for setting in 'provider=groq' ' provider = "groq"  '; do
    echo "$setting" > "$XDG_CONFIG_HOME/ai-ask/config"
    run --separate-stderr fish --no-config -c 'source $argv[1]; complete -C"$argv[2]"' "$FISH_COMP" "ai-ask -m "
    [[ "$output" == *openai/gpt-oss-120b* && "$output" != *opus* ]]
    [ -z "$stderr" ]
  done
}

@test "fish: session names newest first, and the question gets no file names" {
  command -v fish > /dev/null || skip "fish is not installed"
  session old-one 30
  session newest 1
  fish_complete "ai-ask --session "
  [ "${lines[0]%%$'\t'*}" = "newest" ]
  [ "${lines[1]%%$'\t'*}" = "old-one" ]
  fish_complete "ai-ask --delete new"
  [[ "$output" == newest* ]]
  : > "$TEST_TEMP_DIR/some-file"
  cd "$TEST_TEMP_DIR"
  fish_complete "ai-ask some"
  [ -z "$output" ]
  # --debug-log does take files
  fish_complete "ai-ask --debug-log=some"
  [[ "$output" == *"some-file"* ]]
}

@test "fish: no session directory gives no names and no errors" {
  command -v fish > /dev/null || skip "fish is not installed"
  export SESSION_DIR="$TEST_TEMP_DIR/missing"
  fish_complete "ai-ask --session "
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
