default:
    @just --list

# ~/.shell's test-progress shows the run live and keeps it (~/.local/state/test-progress);
# without it, the plain runner
tp := if path_exists(env_var("HOME") / ".shell/scripts/test-progress") == "true" { env_var("HOME") / ".shell/scripts/test-progress run --" } else { "" }

# run the bats test suite, one job per core when GNU parallel is installed
# (TEST_JOBS=1 runs it one test at a time)
test *ARGS:
    #!/usr/bin/env bash
    set -euo pipefail
    jobs="${TEST_JOBS:-}"
    if [[ -z "$jobs" ]] && command -v parallel > /dev/null 2>&1; then jobs=$(nproc); fi
    if [[ -n "$jobs" && "$jobs" != 1 ]]; then set -- --jobs "$jobs"; fi
    {{ tp }} bats "$@" {{ ARGS }} test

# shellcheck the script, the bash completion it prints, and the test helpers
lint:
    shellcheck bin/claude-ask
    bin/claude-ask --completions bash | shellcheck -s bash -
    shellcheck -s bash -x test/stubs/* test/test_helper.bash test/smoke.sh scripts/*

# put the current --help into README.md (a test checks it is there)
readme-help:
    scripts/readme-help

# try the real claude: four haiku requests, about a cent; not part of test or CI
smoke:
    test/smoke.sh

# symlink bin/claude-ask into ~/.local/bin (or $XDG_BIN_HOME), refusing to
# replace anything but a symlink, and write the shell completions where zsh
# (fpath), bash-completion and fish look, and the man page; run it again after
# an update for new options
install:
    scripts/install install

# remove what install made: the symlink (only one into this checkout) and the
# completion files and man page; saved sessions stay
uninstall:
    scripts/install uninstall
