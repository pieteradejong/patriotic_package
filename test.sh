#!/usr/bin/env bash
# Every check this repo has, in one place. Exit 0 = green = safe to commit.
# CI runs `./test.sh --offline` on every push and PR, the full `./test.sh` weekly
# (links.yml), and `./test.sh --live <url>` after each production deploy.
# `./run.sh test` runs this script.
#
#   ./test.sh                 everything, including that every link works
#   ./test.sh --offline       skip only the outbound link check (needs the network)
#   ./test.sh --quick         static checks and outbound links: no type-check, build or browser
#   ./test.sh --live <url>    only the deployed site at <url>
#   ./test.sh -v|--verbose    stream each step's full output as it runs (the default under CI)
#   ./test.sh -q|--quiet      a passing step shows only its last line of output
#   ./test.sh --list          print each step and what it proves; run nothing
#   ./test.sh <step>          run one step by name
#
# Offline steps: environment, dependencies against the lockfile, the
# scripts themselves (bash 3.2 syntax, shellcheck, --help), config (exact
# pins, Node versions, license, vercel.json, workflow SHAs), content (links,
# images, CREDITS.md), type-check, build, output, links inside the page
# (anchors, local paths, each card's link), meta, WCAG AA contrast, weight,
# repository hygiene, Playwright at 1280, 375 and 320px against `astro preview`,
# and every outbound link (product pages, image sources) answering. Every step
# runs even after an earlier one fails, except where it needs the build.
#
# Inside a step, a FAIL line fails the step. A WARN is a known gap that is
# reported but never fails the run. A SKIP could not be determined here, and says why.
#
# A run prints a preamble (project, branch @ commit, mode, tool versions, log dir, the plan), then
# for each step "[n/N] ▶ name  what it proves", the command, a heartbeat every HEARTBEAT seconds
# (default 10, 0 turns it off) and a result line with the time and the step's last lines of
# output. A failure shows its last 40 lines, the full log and the command that reruns it. A table
# of every step and the counts end the run.
# Colour on a terminal or under CI; NO_COLOR=1 turns it off, FORCE_COLOR=1 on.
# Emoji are on; NO_EMOJI=1 turns them off. They sit beside ✓ ✗ ▷ ▶, never instead of them.
# The runner is ~/dev/skills/test-sh/references/verbose-test.sh (dotfiles D111).
#
# bash 3.2 compatible.
set -uo pipefail
cd "$(dirname "$0")" || exit 1

PROJECT="patriotic_package"
TOOLS="bash git node npm npx shellcheck"

QUICK=0
NETWORK=1
LIVE_URL=""
LIST=0; ONLY=""; VERBOSE="${VERBOSE:-}"; TAIL=3; ARGS="$*"
USAGE="usage: ./test.sh [--offline] [--quick] [--live <url>] [-v|-q] [--list] [<step>] (--help for more)"
while [ $# -gt 0 ]; do
	case "$1" in
		-h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
		--offline) NETWORK=0; shift ;;
		--quick)   QUICK=1; shift ;;
		--network) NETWORK=1; shift ;;   # the default; kept so older commands still work
		--live)    [ -n "${2:-}" ] || { echo "$USAGE" >&2; exit 2; }
		           LIVE_URL="${2%/}"; shift 2 ;;
		--list)    LIST=1; shift ;;
		-v|--verbose) VERBOSE=1; shift ;;
		-q|--quiet) VERBOSE=0; TAIL=1; shift ;;
		-*)        echo "$USAGE" >&2; exit 2 ;;
		*)         ONLY="$1"; shift ;;
	esac
done
# A CI log is read after the run, by someone who was not watching: stream everything there.
if [ -z "$VERBOSE" ]; then
    if [ "${CI:-}" = true ] || [ "${GITHUB_ACTIONS:-}" = true ]; then VERBOSE=1; else VERBOSE=0; fi
fi

# Colour, decided once: off for NO_COLOR, on for FORCE_COLOR or GitHub Actions, else a terminal.
if [ -n "${NO_COLOR:-}" ]; then COLOR=0
elif [ "${FORCE_COLOR:-0}" != 0 ] || [ "${GITHUB_ACTIONS:-}" = true ]; then COLOR=1
elif [ -t 1 ] && [ "${TERM:-dumb}" != dumb ]; then COLOR=1
else COLOR=0; fi
if [ "$COLOR" -eq 1 ]; then
    BOLD=$'\033[1m'; DIM=$'\033[2m'; RED=$'\033[31m'; GREEN=$'\033[32m'
    YELLOW=$'\033[33m'; BLUE=$'\033[34m'; CYAN=$'\033[36m'; RESET=$'\033[0m'
else
    BOLD=''; DIM=''; RED=''; GREEN=''; YELLOW=''; BLUE=''; CYAN=''; RESET=''
fi
# Emoji, decided once: state only (claude/CLAUDE.md § Progress), next to the symbol, never alone.
if [ -n "${NO_EMOJI:-}" ]; then
    E_SUITE=''; E_RUN=''; E_WAIT=''; E_PASS=''; E_FAIL=''; E_SKIP=''; E_GREEN=''; E_RED=''; E_YELLOW=''
else
    E_SUITE='🧪 '; E_RUN='🔵 '; E_WAIT='⏳ '; E_PASS='✅ '; E_FAIL='❌ '; E_SKIP='⚠️  '
    E_GREEN='🟢 '; E_RED='🔴 '; E_YELLOW='🟡 '
fi
HEARTBEAT="${HEARTBEAT:-10}"
case "$HEARTBEAT" in ''|*[!0-9]*) HEARTBEAT=10 ;; esac

# Parallel indexed arrays (bash 3.2 has no associative arrays).
NAMES=(); RESULTS=(); SECONDS_TAKEN=()
record() { NAMES+=("$1"); RESULTS+=("$2"); SECONDS_TAKEN+=("$3"); }

# What each step proves, in one line: shown as the step starts and by --list.
step_what() {
    case "$1" in
        routes)       echo "--live: every route answers 200 on the deployed host; a missing route is 404" ;;
        page)         echo "--live: canonical URL, every item, every image and the analytics script are on the live page" ;;
        commit)       echo "--live: the live site is built from the expected commit" ;;
        live-browser) echo "--live: the Playwright suite passes against the deployed site" ;;
        env)          echo "Node is new enough for Astro 7 and npm is present; warns when Node differs from .nvmrc" ;;
        deps)         echo "node_modules is present and matches the lockfile" ;;
        scripts)      echo "init.sh, run.sh, test.sh: executable, bash 3.2 syntax, shebang, --help; shellcheck clean" ;;
        config)       echo "exact pins, Node versions, license, vercel.json and workflow SHAs are as they should be" ;;
        content)      echo "content items, their links, images and CREDITS.md are complete" ;;
        hygiene)      echo "no env file, build output, big file, media or non-WebP photo is tracked" ;;
        types)        echo "astro check finds no error" ;;
        build)        echo "astro build succeeds without schema errors" ;;
        output)       echo "dist has every page, every item, responsive lazy photos with dimensions" ;;
        links)        echo "anchors, local paths and each card's link inside the built page resolve" ;;
        meta)         echo "index.html has lang, canonical, description, Open Graph, viewport, build commit, analytics" ;;
        contrast)     echo "every text colour pair meets WCAG AA (4.5:1)" ;;
        weight)       echo "HTML+CSS+JS stay within the 100 KB budget" ;;
        browser)      echo "the Playwright suite passes at 1280, 375 and 320px against astro preview" ;;
        outbound)     echo "every outbound link (product pages, image sources) answers" ;;
        *)     echo "(no description: add one to step_what)" ;;
    esac
}

# suite() runs twice: PHASE=plan counts the steps for [n/N] and the preamble, then PHASE=run runs
# them (or PHASE=list prints them). wanted <name> <skip reason or "">: true when the step runs now.
PHASE=plan; TOTAL=0; STEP_N=0; PLANNED=""; PLAN_SKIPS=0
wanted() {
    [ -z "$ONLY" ] || [ "$ONLY" = "$1" ] || return 1
    case "$PHASE" in
        plan) TOTAL=$((TOTAL + 1)); PLANNED="$PLANNED $1"
              [ -z "$2" ] || PLAN_SKIPS=$((PLAN_SKIPS + 1)); return 1 ;;
        list) printf '%s%-13s%s %s%s\n' "$BOLD" "$1" "$RESET" "$(step_what "$1")" \
                  "${2:+  ${YELLOW}(skipped: $2)${RESET}}"; return 1 ;;
    esac
    STEP_N=$((STEP_N + 1))
}

info() { printf '   %s%-7s%s %s\n' "$DIM" "$1" "$RESET" "$2"; }

tool_version() {
    [ "$1" = bash ] && { echo "$BASH_VERSION"; return; }
    command -v "$1" > /dev/null 2>&1 || { echo "not installed"; return; }
    "$1" --version 2>&1 | grep -oE '[0-9]+(\.[0-9]+)+' | head -n 1
}

# What is about to be tested, and where: enough to tell two runs' logs apart.
preamble() {
    local here t tools="" branch sha dirty
    here="$(pwd -P)"
    # shellcheck disable=SC2088 # a literal ~ for display, not a path to expand
    case "$here" in "$HOME"/*) here="~/${here#"$HOME"/}" ;; esac
    printf '%s%s%s%s  test suite\n' "$BOLD" "$E_SUITE" "$PROJECT" "$RESET"
    if git rev-parse --is-inside-work-tree > /dev/null 2>&1; then
        branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
        sha="$(git rev-parse --short HEAD 2>/dev/null || echo 'no commits')"
        dirty="$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
        info repo "$here  ($branch @ $sha, $dirty uncommitted)"
    else
        info repo "$here  (not a git repo)"
    fi
    if [ "$VERBOSE" -eq 1 ]; then info mode "${ARGS:-default} · verbose: streaming every step"
    else info mode "${ARGS:-default} · pass -v to stream every step's output"; fi
    for t in $TOOLS; do tools="$tools${tools:+ · }$t $(tool_version "$t")"; done
    info tools "$tools"
    info logs "$LOG_DIR"
    if [ "$PLAN_SKIPS" -gt 0 ]; then info plan "$TOTAL step(s):$PLANNED  ($PLAN_SKIPS to be skipped)"
    else info plan "$TOTAL step(s):$PLANNED"; fi
}

# run_step <name> <command...>: announces the step, runs it with its output in a log (streamed with
# -v), keeps a heartbeat while it is quiet, and reports the result. Never aborts the script.
run_step() {
    local name="$1"; shift
    wanted "$name" "" || return 0
    local log="$LOG_DIR/$name.log" start rc took last size prev=-1 a cmd=""
    printf '\n%s%s[%s/%s] ▶ %s%s  %s\n' "$BOLD$CYAN" "$E_RUN" "$STEP_N" "$TOTAL" "$name" "$RESET" "$(step_what "$name")"
    if [ "$(type -t "$1")" = function ]; then
        printf '  %sƒ %s  (a function in test.sh)%s\n' "$DIM" "$1" "$RESET"
    else
        for a in "$@"; do case "$a" in *[[:space:]]*) cmd="$cmd '$a'" ;; *) cmd="$cmd $a" ;; esac; done
        printf '  %s$%s%s\n' "$DIM" "$cmd" "$RESET"
    fi
    start=$SECONDS
    : > "$log"
    if [ "$VERBOSE" -eq 1 ]; then
        ( ( "$@" ) 2>&1 | tee "$log" | sed "s/^/    ${DIM}│${RESET} /"; exit "${PIPESTATUS[0]}" ) &
    else
        ( "$@" ) > "$log" 2>&1 &
    fi
    local pid=$! next=$((SECONDS + HEARTBEAT))
    while kill -0 "$pid" 2>/dev/null; do
        sleep 0.2
        if [ "$HEARTBEAT" -gt 0 ] && [ "$SECONDS" -ge "$next" ] && kill -0 "$pid" 2>/dev/null; then
            size="$(wc -c < "$log" | tr -d ' ')"
            # Streamed lines are progress already; the heartbeat speaks when the step is quiet.
            if [ "$VERBOSE" -eq 0 ] || [ "$size" = "$prev" ]; then
                last="$(awk 'NF { l = $0 } END { print l }' "$log" | cut -c1-80)"
                printf '  %s%s… [%s/%s] still running %s (%ss)%s%s\n' "$BLUE" "$E_WAIT" "$STEP_N" "$TOTAL" \
                    "$name" "$((SECONDS - start))" "$RESET" "${last:+  ${DIM}· ${last}${RESET}}"
            fi
            prev="$size"; next=$((SECONDS + HEARTBEAT))
        fi
    done
    wait "$pid"; rc=$?
    took=$((SECONDS - start))
    if [ "$rc" -eq 0 ]; then
        record "$name" PASS "$took"
        printf '  %s%s✓ pass%s  %s%s in %ss%s\n' "$GREEN" "$E_PASS" "$RESET" "$DIM" "$name" "$took" "$RESET"
        # Not streamed: the step's last lines of output, which is what it concluded.
        if [ "$VERBOSE" -eq 0 ]; then
            if [ -s "$log" ]; then
                awk 'NF' "$log" | tail -n "$TAIL" | cut -c1-120 | sed "s/^/    ${DIM}│ /; s/\$/${RESET}/"
            else
                printf '    %s│ (no output)%s\n' "$DIM" "$RESET"
            fi
        fi
    else
        record "$name" FAIL "$took"
        KEEP_LOGS=1
        printf '  %s%s✗ FAIL%s  %s exited %s after %ss; last 40 lines:\n' "$BOLD$RED" "$E_FAIL" "$RESET" "$name" "$rc" "$took"
        tail -n 40 "$log" | sed "s/^/    ${RED}│${RESET} /"
        printf '    %sfull log: %s\n    rerun:    ./test.sh %s%s\n' "$DIM" "$log" "$name" "$RESET"
    fi
}

# skip_step <name> <reason>: the reason names the flag or the tool that would enable the step.
skip_step() {
    wanted "$1" "$2" || return 0
    printf '\n%s%s[%s/%s] ▷ %s%s  %s\n  %sskipped: %s%s\n' "$YELLOW" "$E_SKIP" "$STEP_N" "$TOTAL" "$1" "$RESET" \
        "$(step_what "$1")" "$DIM" "$2" "$RESET"
    record "$1" "SKIP: $2" 0
}

summary() {
    local i=0 failed=0 skipped=0 color mark total reruns=""
    printf '\n%s%-13s %-6s %s%s\n' "$BOLD" STEP TIME RESULT "$RESET"
    while [ "$i" -lt "${#NAMES[@]}" ]; do
        case "${RESULTS[$i]}" in
            PASS) color="$GREEN"; mark="$E_GREEN" ;;
            FAIL) color="$RED"; mark="$E_RED"; failed=$((failed + 1)); reruns="$reruns ./test.sh ${NAMES[$i]};" ;;
            *)    color="$YELLOW"; mark="$E_YELLOW"; skipped=$((skipped + 1)) ;;
        esac
        printf '%-13s %-6s %s%s%s%s\n' "${NAMES[$i]}" "${SECONDS_TAKEN[$i]}s" "$color" "$mark" "${RESULTS[$i]}" "$RESET"
        i=$((i + 1))
    done
    total=$((SECONDS - T0))
    if [ "$failed" -gt 0 ]; then
        printf '\n%s%s✗ %s of %s step(s) failed%s in %ss (%s passed, %s skipped). Logs kept in %s\n' \
            "$BOLD$RED" "$E_RED" "$failed" "${#NAMES[@]}" "$RESET" "$total" \
            "$((${#NAMES[@]} - failed - skipped))" "$skipped" "$LOG_DIR"
        printf '  %srerun:%s%s\n' "$DIM" "${reruns%;}" "$RESET"
        return 1
    fi
    if [ "$skipped" -gt 0 ]; then mark="$E_YELLOW"; else mark="$E_GREEN"; fi
    printf '\n%s%s✓ All checks passed%s  %s%s step(s), %s skipped, in %ss%s\n' \
        "$BOLD$GREEN" "$mark" "$RESET" "$DIM" "${#NAMES[@]}" "$skipped" "$total" "$RESET"
}

# --- step bodies ----------------------------------------------------------------------------------

# Counters, thresholds and the PASS/FAIL/WARN/SKIP reporters every step uses. A step is one of
# the old sections: it fails when any FAIL line was reported in it; WARN and SKIP never fail it.
# The reporters' colours come from the runner's; NC is their reset.
NC="$RESET"

PASS_COUNT=0
FAIL_COUNT=0
WARN_COUNT=0
SKIP_COUNT=0
FAILED_SECTIONS=""
CURRENT_SECTION=""

PREVIEW_PORT=4322
PREVIEW_URL="http://localhost:$PREVIEW_PORT"
WEIGHT_BUDGET_KB=100
CANONICAL="https://patriot-package.vercel.app/"
SCRIPTS="init.sh run.sh test.sh"

pass()    { PASS_COUNT=$((PASS_COUNT + 1)); echo -e "  ${GREEN}PASS${NC} $1"; }
fail()    {
	FAIL_COUNT=$((FAIL_COUNT + 1)); echo -e "  ${RED}FAIL${NC} $1"
	case " $FAILED_SECTIONS " in *" $CURRENT_SECTION "*) ;; *) FAILED_SECTIONS="$FAILED_SECTIONS $CURRENT_SECTION" ;; esac
}
warn()    { WARN_COUNT=$((WARN_COUNT + 1)); echo -e "  ${YELLOW}WARN${NC} $1"; }
skip()    { SKIP_COUNT=$((SKIP_COUNT + 1)); echo -e "  ${YELLOW}SKIP${NC} $1"; }
section() { CURRENT_SECTION=$(echo "$1" | cut -d' ' -f1); echo; echo -e "${BLUE}== $1 ==${NC}"; }

# report: read "VERDICT<TAB>message" lines on stdin (scripts/checks.mjs, the
# browser report) and count each one. Runs in this shell, not a subshell.
report() {
	local verdict msg any=0
	while IFS=$'\t' read -r verdict msg; do
		[ -z "$verdict" ] && continue
		any=1
		case "$verdict" in
			PASS) pass "$msg" ;;
			WARN) warn "$msg" ;;
			SKIP) skip "$msg" ;;
			*)    fail "$msg" ;;
		esac
	done
	[ "$any" = 1 ] || fail "no results"
}
checks() { report < <(node scripts/checks.mjs "$1" 2>&1); }

# Item ids, one per Markdown file in src/content/items (underscore files are drafts).
item_ids() {
	local f
	for f in src/content/items/*.md; do
		f=$(basename "$f" .md)
		case "$f" in _*) ;; *) echo "$f" ;; esac
	done
}

# run_browser_tests <base-url>: run the Playwright suite and report each test
# as one line.
run_browser_tests() {
	local base="$1" pw_json="$TMP_DIR/playwright.json"
	BASE_URL="$base" PLAYWRIGHT_JSON_OUTPUT_NAME="$pw_json" \
		npx playwright test --reporter=json >/dev/null 2>&1
	report < <(node -e "
		let r; try { r = JSON.parse(require('fs').readFileSync(process.argv[1], 'utf8')); } catch { console.log('FAIL\tno Playwright report (run: BASE_URL=$base npx playwright test)'); process.exit(); }
		if (r.errors?.length) console.log('FAIL\t' + r.errors[0].message.split('\n')[0]);
		const walk = (s) => {
			for (const sp of s.specs ?? []) for (const t of sp.tests) {
				if (t.status === 'skipped') { console.log('SKIP\t[' + t.projectName + '] ' + sp.title); continue; }
				const res = t.results.at(-1) ?? {};
				const ok = t.status === 'expected';
				const why = ok ? '' : (res.errors ?? [res.error]).filter(Boolean).map(e => (e.message ?? '').replace(/\x1b\[[0-9;]*m/g, '').split('\n').find(l => l.trim())).join(' | ');
				console.log((ok ? 'PASS' : 'FAIL') + '\t[' + t.projectName + '] ' + sp.title + (why ? ' — ' + why.trim() : ''));
			}
			for (const c of s.suites ?? []) walk(c);
		};
		(r.suites ?? []).forEach(walk);
	" "$pw_json")
}

# section_result: the step's last line, its counts, and its exit status (non-zero on any FAIL).
section_result() {
	echo "${PASS_COUNT} passed, ${FAIL_COUNT} failed, ${WARN_COUNT} warnings, ${SKIP_COUNT} skipped"
	[ "$FAIL_COUNT" -eq 0 ]
}

# built: whether the build step's output can be checked. Before the run (plan, list) assume so; in
# the run, the build step's result decides, or an existing dist/ when the step was not run.
built() {
	local i=0
	[ "$PHASE" = run ] || return 0
	while [ "$i" -lt "${#NAMES[@]}" ]; do
		[ "${NAMES[$i]}" = build ] && { [ "${RESULTS[$i]}" = PASS ]; return; }
		i=$((i + 1))
	done
	[ -f dist/index.html ]
}

# ---------------------------------------------------------------- live mode
live_routes() {
	echo "Checking the deployed site at $LIVE_URL"
	host=$(echo "$LIVE_URL" | sed -E 's#https?://([^/]+).*#\1#')
	for route in "/" "/404.html" "/sitemap-index.xml" "/robots.txt" "/favicon.svg"; do
		out=$(curl -s -o /dev/null -L --max-time 15 -w "%{http_code} %{url_effective}" "${LIVE_URL}${route}")
		code=${out%% *}
		final=$(echo "${out#* }" | sed -E 's#https?://([^/]+).*#\1#')
		if [ "$final" != "$host" ]; then
			fail "GET $route redirected off-site to $final (login wall or wrong host)"
		elif [ "$route" = "/404.html" ]; then
			case "$code" in 200|404) pass "GET $route -> $code" ;; *) fail "GET $route -> $code" ;; esac
		elif [ "$code" = "200" ]; then
			pass "GET $route -> 200"
		else
			fail "GET $route -> $code (expected 200)"
		fi
	done
	code=$(curl -s -o /dev/null --max-time 15 -w "%{http_code}" "$LIVE_URL/this-page-does-not-exist")
	[ "$code" = "404" ] && pass "missing route -> 404" || fail "missing route -> $code (expected 404)"
	section_result
}

live_page() {
	html=$(curl -s -L --max-time 15 "$LIVE_URL/")
	canon=$(echo "$html" | grep -o 'rel="canonical" href="[^"]*"' | sed -E 's/.*href="([^"]*)"/\1/')
	[ "$canon" = "$CANONICAL" ] && pass "canonical URL is $canon" || fail "canonical URL is '$canon' (expected $CANONICAL)"
	missing=""
	for id in $(item_ids); do
		grep -q "data-item=\"$id\"" <<<"$html" || missing="$missing $id"
	done
	[ -z "$missing" ] && pass "every content item is on the live page" || fail "items missing from the live page:$missing"
	bad_img=""; n_img=0
	for src in $(echo "$html" | grep -o '<img [^>]*src="[^"]*"' | sed -E 's/.*src="([^"]*)"/\1/' | sed 's/&amp;/\&/g' | sort -u); do
		n_img=$((n_img + 1))
		case "$src" in http*) url="$src" ;; *) url="${LIVE_URL}${src}" ;; esac
		code=$(curl -s -o /dev/null --max-time 15 -w "%{http_code}" "$url")
		[ "$code" = "200" ] || bad_img="$bad_img $src->$code"
	done
	if [ "$n_img" -eq 0 ]; then fail "no images on the live page"
	elif [ -z "$bad_img" ]; then pass "all $n_img images on the live page are served"
	else fail "images not served:$bad_img"; fi
	if grep -q '<vercel-analytics' <<<"$html"; then
		pass "analytics component present"
		code=$(curl -s -o /dev/null --max-time 15 -w "%{http_code}" "$LIVE_URL/_vercel/insights/script.js")
		[ "$code" = "200" ] && pass "analytics script served" \
			|| warn "analytics script -> $code (enable Web Analytics on the Vercel project)"
	else
		fail "analytics component missing from the live page"
	fi
	section_result
}

live_commit() {
	live_sha=$(echo "$html" | grep -o '<meta name="build-commit" content="[^"]*"' | sed -E 's/.*content="([^"]*)"/\1/')
	# CI passes the deployed commit; by hand, compare with what origin/main is now.
	want_sha="${EXPECTED_COMMIT:-$(git ls-remote origin refs/heads/main 2>/dev/null | cut -f1)}"
	if [ -z "$live_sha" ]; then
		fail "no build-commit meta tag on the live page"
	elif [ -z "$want_sha" ]; then
		skip "could not read origin/main to compare with $live_sha"
	elif [ "$live_sha" = "$want_sha" ]; then
		pass "live site is built from $live_sha"
	else
		fail "live site is built from $live_sha, expected $want_sha"
	fi
	section_result
}

live_browser() {
	run_browser_tests "$LIVE_URL"
	section_result
}

# ------------------------------------------------------------- offline mode
check_env() {
	if command -v node >/dev/null 2>&1; then
		node -e 'const [a,b]=process.versions.node.split(".").map(Number); process.exit(a>22||(a===22&&b>=12)?0:1)' \
			&& pass "Node $(node -v) (Astro 7 needs 22.12+)" || fail "Node $(node -v) is older than 22.12 (Astro 7's floor)"
		want_major=$(cut -d. -f1 < .nvmrc)
		have_major=$(node -p 'process.versions.node.split(".")[0]')
		[ "$have_major" = "$want_major" ] && pass "Node major matches .nvmrc ($want_major)" \
			|| warn "Node $have_major here, $want_major in .nvmrc, CI and Vercel ('nvm use' to match)"
	else
		fail "node not found (nvm install $(cat .nvmrc))"
	fi
	command -v npm >/dev/null 2>&1 && pass "npm $(npm -v)" || fail "npm not found"
	section_result
}

check_deps() {
	if [ -d node_modules ]; then
		pass "node_modules present"
		checks deps
	else
		fail "node_modules missing (run ./init.sh)"
	fi
	section_result
}

check_scripts() {
	for s in $SCRIPTS; do
		[ -x "$s" ] && pass "$s is executable" || fail "$s is not executable (chmod +x $s)"
		# macOS /bin/bash is 3.2, the oldest bash these scripts must run under.
		if [ -x /bin/bash ] && /bin/bash -n "$s" 2>"$TMP_DIR/syntax"; then
			pass "$s parses under $(/bin/bash -c 'echo bash $BASH_VERSION' | cut -d'(' -f1)"
		else
			fail "$s has a syntax error: $(head -1 "$TMP_DIR/syntax")"
		fi
		grep -qx '#!/usr/bin/env bash' < <(head -1 "$s") && pass "$s shebang is #!/usr/bin/env bash" || fail "$s shebang is not #!/usr/bin/env bash"
		out=$(./"$s" --help 2>&1) && [ -n "$out" ] && pass "$s --help prints its header" || fail "$s --help failed or printed nothing"
	done
	if command -v shellcheck >/dev/null 2>&1; then
		# No disable directives anywhere: fix findings instead.
		if shellcheck -S warning $SCRIPTS >"$TMP_DIR/shellcheck" 2>&1; then
			pass "shellcheck -S warning: clean ($SCRIPTS)"
		else
			fail "shellcheck -S warning: $(grep -c '^In ' "$TMP_DIR/shellcheck") finding(s)"
			sed 's/^/      /' "$TMP_DIR/shellcheck" | head -30
		fi
	else
		fail "shellcheck not installed (brew install shellcheck)"
	fi
	node --check scripts/checks.mjs 2>"$TMP_DIR/nodecheck" && pass "scripts/checks.mjs parses" \
		|| fail "scripts/checks.mjs: $(head -1 "$TMP_DIR/nodecheck")"
	section_result
}

check_config() {
	checks config
	section_result
}

check_content() {
	checks content
	section_result
}

check_hygiene() {
	if git rev-parse --git-dir >/dev/null 2>&1; then
		tracked=$(git ls-files | grep -E '(^|/)\.env($|\.)' | grep -Ev '\.env\.(example|template)$')
		[ -z "$tracked" ] && pass "no .env file tracked" || fail "tracked env files: $tracked"
		tracked=$(git ls-files | grep -E '^(node_modules|dist|\.astro|\.vercel|test-results|playwright-report)/' | head -1)
		[ -z "$tracked" ] && pass "no build output or dependencies tracked" || fail "tracked generated file: $tracked"
		big=$(git ls-files -z | xargs -0 du -k 2>/dev/null | awk '$1 > 1024 {print $2}' | grep -v '^package-lock.json$' | head -3)
		[ -z "$big" ] && pass "no tracked file over 1 MB" || fail "large tracked files: $big"
		media=$(git ls-files | grep -Ei '\.(mp4|mov|webm|mp3|wav|m4a|zip|tar|gz|psd|tiff?)$' | head -3)
		[ -z "$media" ] && pass "no video, audio, archives or raw images tracked" || fail "media in git: $media"
		raw=$(git ls-files 'src/assets' 'public' | grep -Ei '\.(jpe?g|png)$' | head -3)
		[ -z "$raw" ] && pass "committed photos are WebP only" || fail "unoptimized images committed: $raw"
	else
		skip "not a git checkout"
	fi
	section_result
}

check_types() {
	if npx astro check >"$TMP_DIR/check" 2>&1; then
		pass "astro check: $(grep -Eo '[0-9]+ errors?' "$TMP_DIR/check" | head -1), $(grep -Eo '[0-9]+ warnings?' "$TMP_DIR/check" | head -1), $(grep -Eo '[0-9]+ hints?' "$TMP_DIR/check" | head -1)"
		grep -Eq '^- [1-9][0-9]* (warnings?|hints?)' "$TMP_DIR/check" && warn "astro check has warnings or hints (npx astro check)"
	else
		fail "astro check found errors:"
		grep -E 'error|Error' "$TMP_DIR/check" | head -10 | sed 's/^/      /'
	fi
	section_result
}

check_build() {
	if npx astro build >"$TMP_DIR/build" 2>&1; then
		pass "astro build"
		grep -q '\[WARN\]' "$TMP_DIR/build" && warn "build printed warnings: $(grep -m1 '\[WARN\]' "$TMP_DIR/build")"
	else
		fail "astro build failed (schema errors show here):"
		tail -20 "$TMP_DIR/build" | sed 's/^/      /'
	fi
	section_result
}

check_output() {
	for f in index.html 404.html sitemap-index.xml robots.txt favicon.svg; do
		[ -f "dist/$f" ] && pass "dist/$f" || fail "dist/$f missing"
	done
	count=0; missing=""
	for id in $(item_ids); do
		count=$((count + 1))
		grep -q "data-item=\"$id\"" dist/index.html || missing="$missing $id"
	done
	[ -z "$missing" ] && pass "all $count items render on /" || fail "items not on /:$missing"
	n_src=$(grep -o 'srcset="[^"]*"' dist/index.html | grep -c '400w.*800w')
	n_photo=$(grep -o 'class="photo"' dist/index.html | wc -l | tr -d ' ')
	[ "$n_photo" -gt 0 ] && [ "$n_src" = "$n_photo" ] && pass "$n_photo photos, each with a 400w/800w srcset" \
		|| fail "$n_photo photos but $n_src with a 400w/800w srcset"
	lazy=$(grep -o '<img [^>]*class="photo"[^>]*>' dist/index.html | grep -vc 'loading="lazy"')
	[ "$lazy" = 0 ] && pass "card photos load lazily" || fail "$lazy card photos are not loading=lazy"
	nodims=$(grep -o '<img [^>]*>' dist/index.html | grep -v 'width=' | grep -vc 'height=')
	[ "$nodims" = 0 ] && pass "every img has width and height (no layout shift)" || fail "$nodims img tags lack width/height"
	section_result
}

check_links() {
	checks links
	section_result
}

check_meta() {
	for pat in '<html lang="en"' "rel=\"canonical\" href=\"$CANONICAL\"" \
		'<meta name="description"' 'property="og:title"' 'property="og:description"' \
		'name="viewport"' 'name="theme-color"' '<meta name="build-commit" content="[0-9a-f]\{40\}"' '<vercel-analytics'; do
		grep -q "$pat" dist/index.html && pass "index.html has $pat" || fail "index.html lacks $pat"
	done
	section_result
}

check_contrast() {
	report < <(node -e '
		const css = require("fs").readFileSync("src/styles/global.css", "utf8");
		const v = (n) => (css.match(new RegExp("--" + n + ":\\s*(#[0-9a-fA-F]{6})")) || [])[1];
		const lum = (h) => { const c = [1,3,5].map(i => parseInt(h.slice(i, i+2), 16) / 255).map(x => x <= 0.03928 ? x/12.92 : ((x+0.055)/1.055) ** 2.4); return 0.2126*c[0] + 0.7152*c[1] + 0.0722*c[2]; };
		const ratio = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };
		for (const [fg, bg] of [["ink","paper"],["ink","white"],["muted","paper"],["muted","white"],["blue","paper"],["blue","white"],["red","paper"],["red","white"]]) {
			const a = v(fg), b = v(bg);
			if (!a || !b) { console.log("FAIL\t--" + fg + " or --" + bg + " not found in global.css"); continue; }
			const r = ratio(a, b);
			console.log((r >= 4.5 ? "PASS" : "FAIL") + "\t--" + fg + " on --" + bg + ": " + r.toFixed(2) + ":1");
		}
	')
	section_result
}

check_weight() {
	kb=$(find dist -type f \( -name '*.html' -o -name '*.css' -o -name '*.js' \) -not -name '404.html' -exec cat {} + | wc -c | awk '{print int($1/1024)}')
	[ "$kb" -le "$WEIGHT_BUDGET_KB" ] && pass "HTML+CSS+JS ${kb} KB (budget ${WEIGHT_BUDGET_KB} KB)" \
		|| fail "HTML+CSS+JS ${kb} KB is over the ${WEIGHT_BUDGET_KB} KB budget"
	img_kb=$(find dist/_astro -type f -name '*.webp' -exec cat {} + 2>/dev/null | wc -c | awk '{print int($1/1024)}')
	pass "optimized images in dist: ${img_kb} KB across all sizes"
	section_result
}

# The preview server lives only as long as this step: stopped when the step's subshell exits.
check_browser() {
	PREVIEW_STARTED=0
	trap '[ "$PREVIEW_STARTED" = 1 ] && { npx astro preview stop >/dev/null 2>&1; kill "$PREVIEW_PID" 2>/dev/null; pkill -f "astro preview --port $PREVIEW_PORT" 2>/dev/null; }; true' EXIT
	if curl -s -o /dev/null --max-time 2 "$PREVIEW_URL/"; then
		warn "something is already listening on :$PREVIEW_PORT; testing it as is (./run.sh stop)"
	else
		npx astro preview --port "$PREVIEW_PORT" >/dev/null 2>&1 &
		PREVIEW_PID=$!; PREVIEW_STARTED=1
		for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
			curl -s -o /dev/null --max-time 2 "$PREVIEW_URL/" && break
			sleep 1
		done
	fi
	if curl -s -o /dev/null --max-time 2 "$PREVIEW_URL/"; then
		run_browser_tests "$PREVIEW_URL"
	else
		fail "preview server did not come up on :$PREVIEW_PORT"
	fi
	section_result
}

# check_outbound [dist]: every outbound link answers; from the built page when given.
check_outbound() {
	report < <(node scripts/checks.mjs network "${1:-}" 2>&1)
	section_result
}

# --- the suite ------------------------------------------------------------------------------------

suite() {
	local live_reason="pass --live <url>" offline_reason=""
	if [ -n "$LIVE_URL" ]; then
		live_reason=""; offline_reason="--live: only the deployed site is checked"
	fi
	local names="routes page commit live-browser" fns="live_routes live_page live_commit live_browser" n f
	set -- $fns
	for n in $names; do
		f="$1"; shift
		if [ -n "$live_reason" ]; then skip_step "$n" "$live_reason"; else run_step "$n" "$f"; fi
	done
	if [ -n "$offline_reason" ]; then
		for n in env deps scripts config content hygiene types build output links meta contrast weight browser outbound; do
			skip_step "$n" "$offline_reason"
		done
		return 0
	fi

	run_step env check_env
	if ! command -v node >/dev/null 2>&1; then
		for n in deps scripts config content hygiene types build output links meta contrast weight browser outbound; do
			skip_step "$n" "node not found"
		done
		return 0
	fi
	run_step deps check_deps
	if [ ! -d node_modules ]; then
		for n in scripts config content hygiene types build output links meta contrast weight browser outbound; do
			skip_step "$n" "node_modules missing (run ./init.sh)"
		done
		return 0
	fi
	run_step scripts check_scripts
	run_step config check_config
	run_step content check_content
	run_step hygiene check_hygiene

	if [ "$QUICK" = 1 ]; then
		for n in types build output links meta contrast weight browser; do
			skip_step "$n" "--quick: type-check, build, output and browser tests not run"
		done
		if [ "$NETWORK" = 1 ]; then run_step outbound check_outbound; else skip_step outbound "--offline"; fi
		return 0
	fi

	run_step types check_types
	run_step build check_build
	if built; then
		run_step output check_output
		run_step links check_links
		run_step meta check_meta
		run_step contrast check_contrast
		run_step weight check_weight
		run_step browser check_browser
	else
		for n in output links meta contrast weight browser; do
			skip_step "$n" "the build failed, so nothing built can be checked"
		done
	fi
	if [ "$NETWORK" = 1 ]; then
		if built; then run_step outbound check_outbound dist; else run_step outbound check_outbound; fi
	else
		skip_step outbound "--offline"
	fi
}

suite
[ "$TOTAL" -gt 0 ] || { echo "No step named '$ONLY' (see ./test.sh --list)"; exit 2; }
if [ "$LIST" -eq 1 ]; then PHASE=list; suite; exit 0; fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/$PROJECT-test.XXXXXX")"
TMP_DIR="$LOG_DIR/tmp"   # the steps' scratch files (Playwright report, tool output)
mkdir -p "$TMP_DIR"
KEEP_LOGS=0   # a failed step sets this: its full log is worth reading
trap '[ "$KEEP_LOGS" -eq 1 ] || rm -rf "$LOG_DIR"' EXIT
T0=$SECONDS
preamble
PHASE=run; suite
summary
