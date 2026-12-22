#!/usr/bin/env bash
# cli.sh — argument parsing, the subcommand table, and what runs first
#
# Sourced by bin/handoff; defines functions only, runs nothing.

TASK_FILE=""
WORKER=""
WORKER_SET=0
MODEL=""
MODEL_SET=0
EFFORT=""
EFFORT_SET=0
ACCEPT_TIMEOUT=""
ACCEPT_TIMEOUT_SET=0
BRANCH=""
ACCEPT=""
CONVERSATION=""
TIMEOUT=""
TIMEOUT_SET=0
MAX_TURNS=""
MAX_TURNS_SET=0
MAX_PRICE=""
MAX_PRICE_SET=0
CONTINUE_ROUNDS=""
CONTINUE_ROUNDS_SET=0
CONTINUE_BUDGET=""
CONTINUE_BUDGET_SET=0
SANDBOX=0
NO_SANDBOX=0
DRY_RUN=0
DIRTY_OK=0
COMMIT=0
JSON_MODE=0
VERDICT_DONE=0
VERDICT_REASON="setup"
SUBCOMMAND=""

# Early failures should still be scriptable. The trap prints a verdict unless
# the main report already did; the detailed error stays on stderr. doctor and
# init print their own result, so they opt out of the run verdict.
usage() {
  cat <<'EOF'
Usage: handoff [tui]                 open the management interface (a terminal)
       handoff <task-file> [options]  run one brief
       handoff status [--json]
       handoff quota [--json] [--live] [--local] [--cached] [--refresh] [--worker NAME]
       handoff models [--worker NAME] [--json] [--refresh]
       handoff currency [CODE] [--json] [--refresh]
       handoff prices [--json] [--model NAME] [--tokens IN,OUT] [--cache-read N]
                      [--stale-days N] [--usd]
       handoff benchmark <task-file> [--workers a,b] [--models x,y] [--repeat N]
       handoff benchmark list [--json]
       handoff benchmark show [<id>] [--json]
       handoff benchmark suites [--json]
       handoff benchmark validate [<category|category/name|all>] [--json]
       handoff benchmark --suite <category|all> [--workers a,b] [--models x,y]
                      [--repeat N] [--difficulty easy,medium,hard,harder,deadly,impossible,deadliest,opus-killer] [--dry-run]
       handoff benchmark try <category/name> [--workers a,b] [--models x,y]
                      [--repeat N] [--difficulty easy,medium,hard,harder,deadly,impossible,deadliest,opus-killer] [--dry-run] [--json]
       handoff benchmark stop [<id>|<pid>]  stop a running suite sweep and its workers
       handoff briefs [--json]
       handoff digest
       handoff recommend [--category X] [--json]
       handoff mark <branch> clean|fixed|rejected [note]
       handoff mark --list [--json]
       handoff merge <branch> [--mark clean|fixed [note]] [--force]
       handoff wait [branch…] [--timeout S]
       handoff triage <log-file|-> [--worker w] [--dry-run]
       handoff config [<action>]      read or edit .handoff.json
       handoff report [--json] [--since DATE] [--fails] [--top N]
       handoff doctor [--json]
       handoff init [--force] [--json]
       handoff update                 fast-forward this install and refresh its links
       handoff uninstall [--purge] [--dry-run]
       handoff prune [--force]

The repo must have a .handoff.json at its root. It defines the forbidden
paths, the workers, their models and the timeouts. `handoff init` writes a
starter one; `handoff doctor` checks that a run can start at all.

Each run gets its own git worktree under .handoff/worktrees/, so your working
tree is never switched and two handoffs can run at once.

Subcommands:
  tui                   the management interface (also plain `handoff`). Run is
                        its one action: it shows this command's --dry-run plan
                        for a brief and runs it only if you confirm.
  status                one object describing this repo: config, workers, git,
                        worktrees, usage and diagnostics. The TUI reads it.
  quota                 how much of each worker's allowance is left, from what the
                        CLI itself reports: a bar, the percentage left, when the
                        window resets, and the pace - where this reading would
                        land at the reset if its rate held (linear, and only from
                        a reading far enough into its window to be a rate; when
                        there is no honest number the reason is printed instead).
                        It asks the provider by default
                        (--local reads only what is already on disk); --refresh
                        ignores a cached reading. A worker with no published
                        source says so rather than showing a number. The settings
                        are per machine, not per repo: see `handoff config --user`.
  currency              the rate prices are shown at. The code is yours; the
                        rate is read from the European Central Bank's daily
                        reference table (no key, no account), cached for a day,
                        and stamped with the day it was published. A rate you
                        typed wins over it: `handoff config --user set
                        currency.per_usd`. `--refresh` asks again, `--json` is
                        one object, and with no code it answers for this machine.
  models                what model ids each worker offers, or the way to find
                        them. Only `agy` and `opencode` can be asked: `agy models`
                        and `opencode models` print their catalogue, which is
                        cached for a day (--refresh asks again). The other CLIs
                        publish no list - `claude models` is a prompt that spends
                        a request, `codex models` wants a terminal, copilot has no
                        such subcommand - so their adapter prints what to do
                        instead. A provider that cannot be asked is an answer,
                        not an error: nothing here invents an id.
                          --worker NAME     one worker (default: every adapter)
                          --json            one object: id, label, source, cache
  prices                what a model costs per million tokens, typed by you and
                        stamped with the day you typed it (no vendor page is
                        fetched, and no catalogue is shipped, because nothing
                        here can verify one). Shown in your own currency: the code
                        is yours, and the rate is the one number that can be
                        checked, so it comes from the ECB's daily table (cached,
                        and `handoff currency --refresh` asks again); a rate you
                        type yourself wins, and with no rate at all the amounts
                        stay in USD. A model a configured worker asks for but
                        nobody priced is listed as "not priced" - that row is
                        what needs filling in.
                          --model NAME      one model (with --tokens, an estimate)
                          --tokens IN,OUT   price that many tokens on that model
                          --cache-read N    cache-read tokens, priced separately
                          --stale-days N    flag a price older than N days (90)
                          --usd             ignore the display currency
  report                use the run log (handoff-report): pass rate, tokens, cost.
  benchmark             run ONE brief across several workers and models and
                        compare them. Each combination is an ordinary run on its
                        own branch, so it keeps its worktree, its guards, its
                        acceptance command and its usage row; the engine only
                        adds .handoff/benchmarks/<id>/ and one table (pass rate,
                        median time, tokens, cost). Cost says n/a unless the
                        worker reported one, and every sample is cross-checked
                        against its usage.csv row. Include claude in --workers
                        and each row also says what it saved against claude on
                        the same brief: measured on both sides, and only where
                        both reported a cost and both passed. Exits 0 when every
                        sample passed, else the worst code a run can return.
                          --workers a,b     who runs (default: the config's
                                            default_worker)
                          --models x,y      one column per model, same list for
                                            every worker (default: each worker's
                                            configured model)
                          --repeat N        run each combination N times and
                                            take medians (default: 1)
                          --accept, --timeout, --accept-timeout  as for a run
                          --dry-run         the plan for every combination,
                                            spending nothing
                        list    stored benchmarks, newest first
                        show    one benchmark, or the newest: the same table the
                                sweep printed, plus its usage.csv cross-check
                        suites  the shipped fixtures in test/benchmarks/, by
                                category and difficulty
                        validate  run every fixture's own check.sh twice - once
                                on the fixture as it ships (it must fail) and
                                once with solution.patch applied (it must pass).
                                No worker is asked and nothing is spent, so this
                                is how a benchmark is proven honest. Takes a
                                category, a single `category/name`, or `all`.
                        try <category/name>
                                run ONE shipped fixture through the ordinary run
                                path, one sample unless --repeat says otherwise
  briefs                every brief that ships with this install: the benchmark
                        fixtures above plus the tool briefs, which answer with
                        findings rather than code (`handoff review` needs a
                        branch with a diff). --json is one object; the Run tab's
                        `default briefs` section reads the same list.
  doctor                check git, jq, the config, the worker CLI, the hooks
                        and the .gitignore rule in one pass, before spending
                        quota. Exits 1 if a required check fails.
  init                  set this machine and this repo up: the wizard asks about
                        the workers on PATH, each one's default model, the
                        default worker, the monthly allowance no CLI publishes,
                        and the paths a worker may never write. Every answer is
                        written through `handoff config` as you give it, so a
                        second run asks only what is still unanswered and an
                        interrupted one loses nothing. It never asks for a
                        credential: each worker keeps its own login.
                          --wizard     ask the questions even without a terminal
                                       (the answers come from stdin)
                          --yes        skip the questions: the one-shot starter
                                       .handoff.json and .gitignore line, which
                                       is what a pipe or a script gets anyway
                          --force      replace the config instead of keeping it
                          --json       the result as one object
                        On a terminal, `handoff` with no arguments runs this
                        first when this machine has never been set up.
                        Never overwrites an existing .handoff.json without
                        --force.
  prune                 remove the handoff worktrees whose work is committed.
                        A worktree with uncommitted changes is kept unless
                        --force says otherwise.
  wait                  block until the runs going in this repo end, then one
                        line per branch from its newest run: PASS, FAIL, QUOTA,
                        STOP <stop>, the steps and the tokens. No branch waits
                        for every run alive now; naming branches waits for those
                        (one that is not running is already done). --timeout S
                        (default 3600) gives up with exit 4. Exit 0 only when
                        every line is PASS, 2 otherwise.
  trust                 use this repo's .handoff.json as it is now. A config
                        from a repo whose origin is not yours (trust.owners in
                        the user config, else github.user, else your gh login)
                        is asked about on a terminal and refused elsewhere;
                        HANDOFF_REPO_CONFIG=trust|ignore decides one run.
  config                read or edit .handoff.json (the TUI's worker screen
                        calls this; nothing else writes the config):
                          handoff config                    show it
                          handoff config set <key> <value>   edit one key
                          handoff config --user [show]      the machine-wide file
                        Outside a git repo, config edits the machine defaults,
                        which handoff init copies into each new .handoff.json.
                          handoff config --user set quota.mode|quota.ttl <value>
                                       (quota belongs to the account, not to a
                                        repo; a repo may override it)
                          handoff config add-worker <name> [--default <id>]
                                     [--models a,b] [--command <cli>]
                                     [--provider <p>] [--effort <level>]
                                     [--disabled]   (--model is the old name)
                          handoff config remove-worker <name>
                          handoff config enable|disable <name>
                        Keys: default_worker, branch_prefix, timeouts.*,
                        continue.*, warnings.*, preflight.*,
                        quota.mode, quota.ttl, quota.colab_units
                        (preferably per machine, --user),
                        workers.<name>.models (the ids it may run),
                        workers.<name>.default (the model a run picks; .model is
                        the old spelling of this key and still accepted),
                        workers.<name>.{command,provider,effort,
                        max_turns,max_price,enabled}

Options:
  --worker <name>       which CLI does the work: agy, vibe, copilot, opencode
                        (default: .handoff.json)
  --model <id>          worker model (default: .handoff.json)
  --effort <level>      reasoning effort: low|medium|high|xhigh|max
  --max-turns <n>       vibe and opencode: stop after n assistant turns
  --max-price <usd>     vibe only: dollar ceiling for the run
  --branch <name>       branch to create or reuse (default: <prefix><slug>)
  --accept <cmd>        override the Acceptance: line in the brief
  --conversation <id>   resume a worker session (revision of the same branch)
  --timeout <seconds>   worker turn limit (default: .handoff.json)
  --accept-timeout <s>  acceptance command limit (default: .handoff.json)
  --continue-rounds <n> resume a capped worker up to n extra rounds (agy/vibe)
  --continue-budget <s> total worker seconds across rounds (default: --timeout)
  --commit              commit the work on the handoff branch after a passing
                        acceptance, so `git merge <branch>` works (default:
                        leave it uncommitted for review)
  --sandbox             require the bubblewrap sandbox: fail if it cannot run
                        (agy also gets its own --sandbox). Without either flag,
                        HANDOFF_SANDBOX=auto|on|off decides (default: auto,
                        sandboxed whenever bwrap works)
  --no-sandbox          run the worker and acceptance without the sandbox
  --dry-run             print the resolved plan and exit
  --json                print one JSON object instead of the prose report
  --dirty-ok            accepted and ignored: a run no longer needs a clean tree
  -h, --help            show this help

Cost: quota is spent by round trips, not by the brief. Batch several screens
into one brief, name every file it may read, and try --effort medium for
mechanical UI work; keep high for logic you would not want to debug twice.

Vibe's --max-price cannot brake a Mistral-hosted model: Vibe prices it at 0
(checked 2026-12-01), and a limit of 0.50 never fires on a free model. For
vibe, --max-turns and --timeout are the brakes that hold.
EOF
}
on_exit() {
  local rc=$?
  [[ -n "${CFG_MERGED:-}" ]] && rm -f "$CFG_MERGED"
  # A finished run leaves no state.json: a stale one would read as still going.
  [[ -n "${RUN_DIR:-}" ]] && rm -f "$RUN_DIR/state.json"
  if [[ -z "$SUBCOMMAND" && "$VERDICT_DONE" -eq 0 && "$rc" -ne 0 ]]; then
    if [[ "$JSON_MODE" -eq 1 ]] && command -v jq >/dev/null 2>&1; then
      jq -n --argjson exit_code "$rc" --arg reason "${VERDICT_REASON:-setup}" \
        '{verdict: "FAILED", exit_code: $exit_code, reason: $reason}'
    else
      printf 'HANDOFF: FAILED %s %s\n' "$rc" "${VERDICT_REASON:-setup}"
    fi
  fi
}
# The original file ran these three blocks top to bottom when it was
# loaded. They are functions now, so sourcing this file stays inert and
# `main` calls them in the same order.
dispatch_subcommand() {
if [[ $# -gt 0 ]]; then
  case "$1" in
  benchmark)
    SUBCOMMAND=benchmark
    shift
    cmd_benchmark "$@"
    exit $?
    ;;
  briefs)
    SUBCOMMAND=briefs
    shift
    cmd_briefs "$@"
    exit $?
    ;;
  digest)
    SUBCOMMAND=digest
    shift
    cmd_digest "$@"
    exit $?
    ;;
  recommend)
    SUBCOMMAND=recommend
    shift
    cmd_recommend "$@"
    exit $?
    ;;
  mark)
    SUBCOMMAND=mark
    shift
    cmd_mark "$@"
    exit $?
    ;;
  merge)
    SUBCOMMAND=merge
    shift
    cmd_merge "$@"
    exit $?
    ;;
  review)
    SUBCOMMAND=review
    shift
    cmd_review "$@"
    exit $?
    ;;
  wait)
    SUBCOMMAND=wait
    shift
    cmd_wait "$@"
    exit $?
    ;;
  triage)
    SUBCOMMAND=triage
    shift
    cmd_triage "$@"
    exit $?
    ;;
  prune)
    SUBCOMMAND=prune
    shift
    cmd_prune "$@"
    exit 0
    ;;
  config)
    SUBCOMMAND=config
    shift
    cmd_config "$@"
    exit $?
    ;;
  tui)
    SUBCOMMAND=tui
    shift
    if [[ ! -x "$BIN_DIR/handoff-tui" ]]; then
      echo "error: handoff-tui is missing or not executable next to handoff" >&2
      exit 3
    fi
    # A machine that has never been set up meets the wizard before the
    # interface (§5). A dump, a plan or --json is an interface answer, not a
    # setup moment, so anything with a flag goes straight through.
    if [[ $# -eq 0 ]]; then
      # On a first run this execs the interface itself, with the wizard as its
      # first screen; otherwise it returns and the line below opens the screen.
      first_run_setup
    fi
    exec "$BIN_DIR/handoff-tui" "$@"
    ;;
  status)
    SUBCOMMAND=status
    shift
    cmd_status "$@"
    exit $?
    ;;
  quota)
    SUBCOMMAND=quota
    shift
    cmd_quota "$@"
    exit $?
    ;;
  models)
    SUBCOMMAND=models
    shift
    cmd_models "$@"
    exit $?
    ;;
  currency)
    SUBCOMMAND=currency
    shift
    cmd_currency "$@"
    exit $?
    ;;
  prices)
    SUBCOMMAND=prices
    shift
    cmd_prices "$@"
    exit $?
    ;;
  report)
    SUBCOMMAND=report
    shift
    exec "$BIN_DIR/handoff-report" "$@"
    ;;
  doctor)
    SUBCOMMAND=doctor
    shift
    if cmd_doctor "$@"; then exit 0; else exit 1; fi
    ;;
  init)
    SUBCOMMAND=init
    shift
    # The wizard writes what it can and reports what a person stopped at, so its
    # exit code is a fact: 0 done or stopped, 3 a missing requirement.
    cmd_init "$@"
    exit $?
    ;;
  update)
    SUBCOMMAND=update
    shift
    cmd_update "$@"
    exit $?
    ;;
  uninstall)
    SUBCOMMAND=uninstall
    shift
    cmd_uninstall "$@"
    exit $?
    ;;
  trust)
    SUBCOMMAND=trust
    shift
    cmd_trust "$@"
    exit $?
    ;;
  help | --help | -h)
    usage
    exit 0
    ;;
  esac
fi
}

parse_options() {
while [[ $# -gt 0 ]]; do
  case "$1" in
  --worker)
    WORKER="${2:?--worker needs a value}"
    WORKER_SET=1
    shift 2
    ;;
  --accept-timeout)
    ACCEPT_TIMEOUT="${2:?--accept-timeout needs a value}"
    ACCEPT_TIMEOUT_SET=1
    shift 2
    ;;
  --model)
    MODEL="${2:?--model needs a value}"
    MODEL_SET=1
    shift 2
    ;;
  --effort)
    EFFORT="${2:?--effort needs a value}"
    EFFORT_SET=1
    shift 2
    ;;
  --max-turns)
    MAX_TURNS="${2:?--max-turns needs a value}"
    MAX_TURNS_SET=1
    shift 2
    ;;
  --max-price)
    MAX_PRICE="${2:?--max-price needs a value}"
    MAX_PRICE_SET=1
    shift 2
    ;;
  --branch)
    BRANCH="${2:?--branch needs a value}"
    shift 2
    ;;
  --accept)
    ACCEPT="${2:?--accept needs a value}"
    shift 2
    ;;
  --conversation)
    CONVERSATION="${2:?--conversation needs a value}"
    shift 2
    ;;
  --timeout)
    TIMEOUT="${2:?--timeout needs a value}"
    TIMEOUT_SET=1
    shift 2
    ;;
  --continue-rounds)
    CONTINUE_ROUNDS="${2:?--continue-rounds needs a value}"
    CONTINUE_ROUNDS_SET=1
    shift 2
    ;;
  --continue-budget)
    CONTINUE_BUDGET="${2:?--continue-budget needs a value}"
    CONTINUE_BUDGET_SET=1
    shift 2
    ;;
  --commit)
    COMMIT=1
    shift
    ;;
  --sandbox)
    SANDBOX=1
    shift
    ;;
  --no-sandbox)
    NO_SANDBOX=1
    shift
    ;;
  --dry-run)
    DRY_RUN=1
    shift
    ;;
  --json)
    JSON_MODE=1
    shift
    ;;
  --dirty-ok)
    DIRTY_OK=1
    shift
    ;;
  -h | --help)
    usage
    exit 0
    ;;
  -*)
    echo "error: unknown option: $1" >&2
    usage >&2
    exit 3
    ;;
  *)
    TASK_FILE="$1"
    shift
    ;;
  esac
done
}

startup() {
# `handoff` on a terminal is the TUI; anywhere else (a script, a pipe, no TTY) it
# stays a usage error, so automation never accidentally opens a curses app.
if [[ -z "$TASK_FILE" ]]; then
  if [[ -x "$BIN_DIR/handoff-tui" && -t 0 && -t 1 ]]; then
    # A first run hands the terminal to `handoff-tui --first-run`, which does
    # not come back; a set-up machine falls through to the plain interface.
    first_run_setup
    exec "$BIN_DIR/handoff-tui"
  fi
  usage >&2
  exit 3
fi
[[ -f "$TASK_FILE" ]] || {
  echo "error: task file not found: $TASK_FILE" >&2
  exit 3
}
command -v jq >/dev/null || {
  echo "error: jq is required" >&2
  exit 3
}

TASK_FILE="$(cd "$(dirname "$TASK_FILE")" && pwd)/$(basename "$TASK_FILE")"
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "error: not inside a git repository" >&2
  exit 3
}
cd "$REPO_ROOT"

CONFIG_FILE="$REPO_ROOT/.handoff.json"
[[ -f "$CONFIG_FILE" ]] || {
  echo "error: $CONFIG_FILE is missing; run handoff init" >&2
  exit 3
}
jq -e . "$CONFIG_FILE" >/dev/null 2>&1 || {
  echo "error: $CONFIG_FILE is not valid JSON" >&2
  exit 3
}

CONFIG_READ="$(cfg_merged "$CONFIG_FILE")"
}
