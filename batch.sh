#!/usr/bin/env bash
# Batch Research - Process multiple questions from a file
# https://github.com/Cranot/deep-research
#
# Reads questions from a text file (one per line), runs deep-research.sh
# for each in parallel with configurable concurrency, generates an
# index.html linking to all reports, and supports resuming interrupted runs.
#
# Compatible with bash 3.2+ (macOS default) and bash 4+/5+ (Linux).

set -euo pipefail

# ── Defaults ──────────────────────────────────────────────────────────
CONCURRENCY=2
ORCHESTRATOR=""
RESEARCHER=""
WEB_SEARCH=""
MAX_CONCURRENT=""
QUESTIONS_FILE=""
BATCH_DIR=""
RESUME=false

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DEEP_RESEARCH="${SCRIPT_DIR}/deep-research.sh"

# ── Help ──────────────────────────────────────────────────────────────
show_help() {
    cat << 'EOF'
Batch Research - Process multiple questions from a file

USAGE:
    ./batch.sh [options] -f questions.txt

OPTIONS:
    -f, --file FILE         Questions file (one question per line, required)
    -j, --jobs N            Parallel questions to run (default: 2)
    -o, --output DIR        Batch output directory (default: reports/batch-YYYY-MM-DD-HHMMSS)
    -m, --model MODEL       Orchestrator model (passed to deep-research.sh)
    -r, --researcher MODEL  Researcher model (passed to deep-research.sh)
    -c, --concurrent N      Max concurrent agents per question (passed to deep-research.sh)
    -w, --web               Enable web search (passed to deep-research.sh)
    --resume                Resume an interrupted batch run (requires -o to point at existing batch dir)
    -h, --help              Show this help

EXAMPLES:
    # Run all questions from file, 2 at a time
    ./batch.sh -f questions.txt

    # Run 4 in parallel with Sonnet orchestrator
    ./batch.sh -f questions.txt -j 4 -m sonnet

    # Resume an interrupted run
    ./batch.sh -f questions.txt --resume -o reports/batch-2025-12-15-143022

QUESTIONS FILE FORMAT:
    One question per line. Empty lines and lines starting with # are skipped.

    Example questions.txt:
        # My research questions
        What makes startups successful?
        Why do smart people make bad decisions?
        How do multi-agent AI systems coordinate?

EOF
    exit 0
}

# ── Parse arguments ───────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            ;;
        -f|--file)
            QUESTIONS_FILE="$2"
            shift 2
            ;;
        -j|--jobs)
            CONCURRENCY="$2"
            shift 2
            ;;
        -o|--output)
            BATCH_DIR="$2"
            shift 2
            ;;
        -m|--model)
            ORCHESTRATOR="$2"
            shift 2
            ;;
        -r|--researcher)
            RESEARCHER="$2"
            shift 2
            ;;
        -c|--concurrent)
            MAX_CONCURRENT="$2"
            shift 2
            ;;
        -w|--web)
            WEB_SEARCH=true
            shift
            ;;
        --resume)
            RESUME=true
            shift
            ;;
        *)
            echo "Error: Unknown option '$1'" >&2
            echo "Run './batch.sh --help' for usage." >&2
            exit 1
            ;;
    esac
done

# ── Validate inputs ──────────────────────────────────────────────────
if [[ -z "$QUESTIONS_FILE" ]]; then
    echo "Error: Questions file is required (-f FILE)" >&2
    echo "Run './batch.sh --help' for usage." >&2
    exit 1
fi

if [[ ! -f "$QUESTIONS_FILE" ]]; then
    echo "Error: Questions file not found: $QUESTIONS_FILE" >&2
    exit 1
fi

if ! [[ "$CONCURRENCY" =~ ^[0-9]+$ ]] || [[ "$CONCURRENCY" -lt 1 ]]; then
    echo "Error: Jobs (-j) must be a positive integer, got: $CONCURRENCY" >&2
    exit 1
fi

if [[ ! -x "$DEEP_RESEARCH" ]]; then
    echo "Error: deep-research.sh not found or not executable at $DEEP_RESEARCH" >&2
    exit 1
fi

# ── Setup batch directory ────────────────────────────────────────────
if [[ -z "$BATCH_DIR" ]]; then
    BATCH_DIR="${SCRIPT_DIR}/reports/batch-$(date '+%Y-%m-%d-%H%M%S')"
fi

# Make path absolute if relative
if [[ "$BATCH_DIR" != /* ]]; then
    BATCH_DIR="${PWD}/${BATCH_DIR}"
fi

mkdir -p "$BATCH_DIR"

STATE_FILE="${BATCH_DIR}/batch-state.txt"
LOG_DIR="${BATCH_DIR}/logs"
mkdir -p "$LOG_DIR"

# ── Read questions ───────────────────────────────────────────────────
# Filter out empty lines and comments, trim whitespace
ALL_QUESTIONS=()
while IFS= read -r line; do
    ALL_QUESTIONS+=("$line")
done < <(
    sed 's/#.*//' "$QUESTIONS_FILE" \
    | sed 's/^[[:space:]]*//' \
    | sed 's/[[:space:]]*$//' \
    | grep -v '^$' || true
)

TOTAL=${#ALL_QUESTIONS[@]}

if [[ "$TOTAL" -eq 0 ]]; then
    echo "Error: No questions found in $QUESTIONS_FILE" >&2
    exit 1
fi

# ── Build completed set from state file (for resume) ─────────────────
# Uses a flat file lookup instead of associative arrays for bash 3.2 compat.
COMPLETED_FILE=""

if [[ "$RESUME" = true ]] && [[ -f "$STATE_FILE" ]]; then
    # Extract completed questions into a temp file for grep-based lookup
    COMPLETED_FILE=$(mktemp)
    grep '^DONE' "$STATE_FILE" | cut -f3 > "$COMPLETED_FILE" 2>/dev/null || true
    completed_count=$(wc -l < "$COMPLETED_FILE" | tr -d ' ')
    echo "Resuming batch: ${completed_count} of $TOTAL already completed." >&2
elif [[ "$RESUME" = false ]]; then
    # Fresh run: clear state
    : > "$STATE_FILE"
fi

# Check if a question was already completed
is_completed() {
    if [[ -z "$COMPLETED_FILE" ]] || [[ ! -f "$COMPLETED_FILE" ]]; then
        return 1
    fi
    grep -qFx "$1" "$COMPLETED_FILE"
}

# ── Slug helper ──────────────────────────────────────────────────────
make_slug() {
    echo "$1" \
        | tr '[:upper:]' '[:lower:]' \
        | sed 's/[^a-z0-9]/-/g' \
        | sed 's/--*/-/g' \
        | sed 's/^-//' \
        | sed 's/-$//' \
        | cut -c1-50
}

# ── Build deep-research.sh arguments ────────────────────────────────
DR_ARGS=""
if [[ -n "$ORCHESTRATOR" ]]; then
    DR_ARGS="$DR_ARGS -m $ORCHESTRATOR"
fi
if [[ -n "$RESEARCHER" ]]; then
    DR_ARGS="$DR_ARGS -r $RESEARCHER"
fi
if [[ -n "$MAX_CONCURRENT" ]]; then
    DR_ARGS="$DR_ARGS -c $MAX_CONCURRENT"
fi
if [[ "$WEB_SEARCH" = true ]]; then
    DR_ARGS="$DR_ARGS -w"
fi

# ── Run a single question ───────────────────────────────────────────
run_question() {
    local idx="$1"
    local question="$2"
    local slug
    slug=$(make_slug "$question")
    local log_file="${LOG_DIR}/${idx}-${slug}.log"

    echo "[${idx}/${TOTAL}] START: ${question}" >&2

    # Run deep-research.sh, capturing output
    # shellcheck disable=SC2086
    if "$DEEP_RESEARCH" $DR_ARGS "$question" > "$log_file" 2>&1; then
        printf 'DONE\t%s\t%s\n' "$slug" "$question" >> "$STATE_FILE"
        echo "[${idx}/${TOTAL}] DONE:  ${question}" >&2
    else
        local rc=$?
        printf 'FAIL\t%s\t%s\n' "$slug" "$question" >> "$STATE_FILE"
        echo "[${idx}/${TOTAL}] FAIL (exit ${rc}): ${question}" >&2
        echo "[${idx}/${TOTAL}] Log: ${log_file}" >&2
    fi
}

# ── Print batch header ──────────────────────────────────────────────
echo "=== Batch Research ===" >&2
echo "Questions file: $QUESTIONS_FILE" >&2
echo "Total questions: $TOTAL" >&2
echo "Parallel jobs:  $CONCURRENCY" >&2
echo "Output:         $BATCH_DIR" >&2
echo "Resume:         $RESUME" >&2
if [[ -n "$ORCHESTRATOR" ]]; then echo "Orchestrator:   $ORCHESTRATOR" >&2; fi
if [[ -n "$RESEARCHER" ]];   then echo "Researcher:     $RESEARCHER" >&2; fi
if [[ "$WEB_SEARCH" = true ]]; then echo "Web search:     enabled" >&2; fi
echo "======================" >&2
echo "" >&2

# ── Execute questions with concurrency control ───────────────────────
RUNNING=0
IDX=0

for question in "${ALL_QUESTIONS[@]}"; do
    IDX=$((IDX + 1))

    # Skip already-completed questions (resume mode)
    if is_completed "$question"; then
        echo "[${IDX}/${TOTAL}] SKIP (already completed): ${question}" >&2
        continue
    fi

    # Wait for a slot if at capacity
    while [[ "$RUNNING" -ge "$CONCURRENCY" ]]; do
        # wait -n is bash 4.3+; fall back to wait + recount for bash 3.2
        if wait -n 2>/dev/null; then
            :
        else
            wait
            RUNNING=0
            continue
        fi
        RUNNING=$((RUNNING - 1))
    done

    run_question "$IDX" "$question" &
    RUNNING=$((RUNNING + 1))
done

# Wait for remaining jobs
wait

# Clean up temp file
if [[ -n "$COMPLETED_FILE" ]] && [[ -f "$COMPLETED_FILE" ]]; then
    rm -f "$COMPLETED_FILE"
fi

echo "" >&2
echo "=== All questions processed ===" >&2

# ── Relative path helper (portable, no GNU realpath needed) ──────────
# Computes path to $2 relative from directory $1
relpath() {
    local from="$1"
    local to="$2"

    # Normalize: ensure both are absolute
    from=$(cd "$from" 2>/dev/null && pwd)
    to_dir=$(cd "$(dirname "$to")" 2>/dev/null && pwd)
    to_base=$(basename "$to")

    local common="$from"
    local result=""

    while [[ "${to_dir}/" != "${common}/"* ]]; do
        common=$(dirname "$common")
        result="../${result}"
    done

    local forward="${to_dir#"$common"}"
    forward="${forward#/}"

    if [[ -n "$forward" ]]; then
        echo "${result}${forward}/${to_base}"
    else
        echo "${result}${to_base}"
    fi
}

# ── Generate index.html ─────────────────────────────────────────────
generate_index() {
    local index_file="${BATCH_DIR}/index.html"
    local date_str
    date_str=$(date '+%Y-%m-%d %H:%M')

    local done_count=0
    local fail_count=0
    local rows=""
    local row_num=0

    while IFS=$'\t' read -r status slug question; do
        row_num=$((row_num + 1))
        case "$status" in
            DONE)
                done_count=$((done_count + 1))
                local report_path=""
                local report_link=""
                for dir in "${SCRIPT_DIR}/reports/"*"${slug}"*; do
                    if [[ -d "$dir" ]] && [[ -f "${dir}/SYNTHESIS.md" ]]; then
                        report_path="${dir}/SYNTHESIS.md"
                        report_link=$(relpath "$BATCH_DIR" "$report_path")
                        break
                    fi
                done

                if [[ -n "$report_path" ]]; then
                    rows="${rows}        <tr>"
                    rows="${rows}<td>${done_count}</td>"
                    rows="${rows}<td>${question}</td>"
                    rows="${rows}<td><span class=\"badge done\">Done</span></td>"
                    rows="${rows}<td><a href=\"${report_link}\">SYNTHESIS.md</a></td>"
                    rows="${rows}</tr>
"
                else
                    rows="${rows}        <tr>"
                    rows="${rows}<td>${done_count}</td>"
                    rows="${rows}<td>${question}</td>"
                    rows="${rows}<td><span class=\"badge done\">Done</span></td>"
                    rows="${rows}<td>(report not found)</td>"
                    rows="${rows}</tr>
"
                fi
                ;;
            FAIL)
                fail_count=$((fail_count + 1))
                rows="${rows}        <tr>"
                rows="${rows}<td>-</td>"
                rows="${rows}<td>${question}</td>"
                rows="${rows}<td><span class=\"badge fail\">Failed</span></td>"
                rows="${rows}<td><a href=\"logs/${row_num}-${slug}.log\">log</a></td>"
                rows="${rows}</tr>
"
                ;;
        esac
    done < "$STATE_FILE"

    cat > "$index_file" << HTMLEOF
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Batch Research Report</title>
    <style>
        * { margin: 0; padding: 0; box-sizing: border-box; }
        body {
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
            background: #0d1117;
            color: #c9d1d9;
            padding: 2rem;
            line-height: 1.6;
        }
        h1 {
            color: #f0f6fc;
            margin-bottom: 0.5rem;
            font-size: 1.8rem;
        }
        .meta {
            color: #8b949e;
            margin-bottom: 2rem;
            font-size: 0.9rem;
        }
        .summary {
            display: flex;
            gap: 1.5rem;
            margin-bottom: 2rem;
        }
        .stat {
            background: #161b22;
            border: 1px solid #30363d;
            border-radius: 8px;
            padding: 1rem 1.5rem;
            text-align: center;
        }
        .stat .number {
            font-size: 2rem;
            font-weight: bold;
            color: #f0f6fc;
        }
        .stat .label {
            color: #8b949e;
            font-size: 0.85rem;
        }
        table {
            width: 100%;
            border-collapse: collapse;
            background: #161b22;
            border: 1px solid #30363d;
            border-radius: 8px;
            overflow: hidden;
        }
        th {
            background: #1c2128;
            color: #f0f6fc;
            padding: 0.75rem 1rem;
            text-align: left;
            font-weight: 600;
            border-bottom: 1px solid #30363d;
        }
        td {
            padding: 0.75rem 1rem;
            border-bottom: 1px solid #21262d;
        }
        tr:last-child td { border-bottom: none; }
        a { color: #58a6ff; text-decoration: none; }
        a:hover { text-decoration: underline; }
        .badge {
            display: inline-block;
            padding: 0.15rem 0.6rem;
            border-radius: 12px;
            font-size: 0.8rem;
            font-weight: 600;
        }
        .badge.done { background: #0d4429; color: #3fb950; }
        .badge.fail { background: #490202; color: #f85149; }
        footer {
            margin-top: 2rem;
            color: #484f58;
            font-size: 0.8rem;
            text-align: center;
        }
    </style>
</head>
<body>
    <h1>Batch Research Report</h1>
    <p class="meta">Generated ${date_str} | Source: $(basename "$QUESTIONS_FILE")</p>

    <div class="summary">
        <div class="stat">
            <div class="number">${TOTAL}</div>
            <div class="label">Total</div>
        </div>
        <div class="stat">
            <div class="number">${done_count}</div>
            <div class="label">Completed</div>
        </div>
        <div class="stat">
            <div class="number">${fail_count}</div>
            <div class="label">Failed</div>
        </div>
    </div>

    <table>
        <thead>
            <tr>
                <th>#</th>
                <th>Question</th>
                <th>Status</th>
                <th>Report</th>
            </tr>
        </thead>
        <tbody>
${rows}        </tbody>
    </table>

    <footer>
        Deep Research - Batch Mode |
        <a href="https://github.com/Cranot/deep-research">GitHub</a>
    </footer>
</body>
</html>
HTMLEOF

    echo "$index_file"
}

INDEX_FILE=$(generate_index)
echo "Index: $INDEX_FILE" >&2
echo "" >&2

# ── Print summary ───────────────────────────────────────────────────
DONE_COUNT=$(grep -c '^DONE' "$STATE_FILE" 2>/dev/null || echo 0)
FAIL_COUNT=$(grep -c '^FAIL' "$STATE_FILE" 2>/dev/null || echo 0)

echo "=== Batch Summary ===" >&2
echo "Total:     $TOTAL" >&2
echo "Completed: $DONE_COUNT" >&2
echo "Failed:    $FAIL_COUNT" >&2
echo "Index:     $INDEX_FILE" >&2
echo "=====================" >&2
