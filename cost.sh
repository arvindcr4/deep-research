#!/bin/bash
# Cost Estimator for Deep Research
# Estimates token usage and cost before running a research session.
#
# Usage: ./cost.sh [options] "Your question"
# Accepts the same flags as deep-research.sh.

set -e

# ── Defaults (mirrors deep-research.sh) ──────────────────────────────────────
ORCHESTRATOR="opus"
RESEARCHER="sonnet"
WEB_SEARCH=false
MAX_CONCURRENT=10

# ── Pricing per 1M tokens (USD, as of 2025-06) ─────────────────────────────
# Lookup functions (bash 3 compatible — no associative arrays)
get_input_price() {
    case "$1" in
        opus)   echo "15.00" ;;
        sonnet) echo "3.00" ;;
        haiku)  echo "0.25" ;;
        *)      echo "" ;;
    esac
}

get_output_price() {
    case "$1" in
        opus)   echo "75.00" ;;
        sonnet) echo "15.00" ;;
        haiku)  echo "1.25" ;;
        *)      echo "" ;;
    esac
}

# ── Complexity heuristics ─────────────────────────────────────────────────────
# Average tokens per agent interaction
ORCHESTRATOR_INPUT_TOKENS=4000    # prompt + context
ORCHESTRATOR_OUTPUT_TOKENS=3000   # reasoning + tool calls + synthesis
RESEARCHER_INPUT_TOKENS=2500      # sub-question + prompt
RESEARCHER_OUTPUT_TOKENS=2000     # answer or further decomposition

# ── Help ──────────────────────────────────────────────────────────────────────
show_help() {
    cat << 'EOF'
Cost Estimator for Deep Research

USAGE:
    ./cost.sh [options] "Your question"

OPTIONS:
    -m, --model MODEL       Orchestrator model: opus (default), sonnet, haiku
    -r, --researcher MODEL  Sub-agent model: opus, sonnet (default), haiku
    -c, --concurrent N      Max concurrent agents (default: 10)
    -w, --web               Enable web search for agents
    -v, --verbose           Show detailed per-agent breakdown
    -h, --help              Show this help

EXAMPLES:
    ./cost.sh "What makes people buy vs just admire?"
    ./cost.sh -m sonnet -r haiku "Why do startups fail?"
    ./cost.sh -v -m opus -r opus "Deep analysis of quantum computing"

HOW IT ESTIMATES:
    1. Analyzes question complexity (word count, clause count, domain signals)
    2. Predicts how many research angles the orchestrator will spawn
    3. Estimates recursive depth (each sub-agent may spawn its own sub-agents)
    4. Calculates total token usage and cost per model tier

NOTE:
    Estimates are approximate. Actual cost depends on how agents choose to
    decompose questions. The estimate covers a likely range (low-high).

EOF
    exit 0
}

# ── Parse arguments ───────────────────────────────────────────────────────────
VERBOSE=false

while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            ;;
        -m|--model)
            ORCHESTRATOR="$2"
            shift 2
            ;;
        -r|--researcher)
            RESEARCHER="$2"
            shift 2
            ;;
        -w|--web)
            WEB_SEARCH=true
            shift
            ;;
        -c|--concurrent)
            MAX_CONCURRENT="$2"
            shift 2
            ;;
        -v|--verbose)
            VERBOSE=true
            shift
            ;;
        *)
            QUESTION="$1"
            shift
            ;;
    esac
done

if [ -z "$QUESTION" ]; then
    show_help
fi

# ── Validate models ──────────────────────────────────────────────────────────
validate_model() {
    local model="$1"
    local label="$2"
    local price
    price=$(get_input_price "$model")
    if [ -z "$price" ]; then
        echo "Error: Unknown $label model '$model'. Supported: opus, sonnet, haiku" >&2
        exit 1
    fi
}

validate_model "$ORCHESTRATOR" "orchestrator"
validate_model "$RESEARCHER" "researcher"

# ── Estimate question complexity ──────────────────────────────────────────────
estimate_complexity() {
    local question="$1"

    local word_count
    word_count=$(echo "$question" | wc -w | tr -d ' ')

    # Count complexity signals
    local complexity_score=0

    # Multi-part questions (and, or, vs, comma-separated clauses)
    local conjunctions
    conjunctions=$(echo "$question" | grep -oi '\band\b\|,\|\bvs\b\|\bversus\b\|\bor\b\|\bcompare\b\|\bcontrast\b' | wc -l | tr -d ' ')
    complexity_score=$((complexity_score + conjunctions))

    # "Why" and "How" questions tend to need deeper exploration
    if echo "$question" | grep -qiE '\bwhy\b|\bhow\b'; then
        complexity_score=$((complexity_score + 1))
    fi

    # Abstract / broad topics increase branching
    if echo "$question" | grep -qiE '\bsociety\b|\bculture\b|\bphilosophy\b|\bhistory\b|\bfuture\b|\bimpact\b|\beffect\b|\brelationship\b|\bsystem\b|\barchitecture\b'; then
        complexity_score=$((complexity_score + 1))
    fi

    # Longer questions tend to be more complex
    if [ "$word_count" -gt 15 ]; then
        complexity_score=$((complexity_score + 1))
    fi
    if [ "$word_count" -gt 30 ]; then
        complexity_score=$((complexity_score + 1))
    fi

    # Web search adds overhead per agent
    if [ "$WEB_SEARCH" = true ]; then
        complexity_score=$((complexity_score + 1))
    fi

    # Map score to complexity tier
    if [ "$complexity_score" -le 1 ]; then
        echo "low"
    elif [ "$complexity_score" -le 3 ]; then
        echo "medium"
    else
        echo "high"
    fi
}

# ── Estimate agent counts ────────────────────────────────────────────────────
# Returns: top_level_agents  avg_sub_agents_per_top  depth
estimate_agents() {
    local complexity="$1"

    case "$complexity" in
        low)
            echo "3 1 1"   # 3 top-level, ~1 sub each, depth 1
            ;;
        medium)
            echo "5 2 2"   # 5 top-level, ~2 subs each, depth 2
            ;;
        high)
            echo "7 3 2"   # 7 top-level, ~3 subs each, depth 2
            ;;
    esac
}

# ── Calculate cost ────────────────────────────────────────────────────────────
# bc helper: divide with 6 decimal places
calc() {
    echo "scale=6; $1" | bc
}

# Format USD to 2 decimal places
fmt_usd() {
    printf '%.2f' "$1"
}

fmt_tokens() {
    # Add thousands separators
    printf "%'d" "$1" 2>/dev/null || printf "%d" "$1"
}

# ── Main ──────────────────────────────────────────────────────────────────────
COMPLEXITY=$(estimate_complexity "$QUESTION")
read -r TOP_AGENTS SUBS_PER_TOP DEPTH <<< "$(estimate_agents "$COMPLEXITY")"

# Total researcher agents = top-level + (top-level * subs_per_top)
TOTAL_RESEARCHERS=$((TOP_AGENTS + TOP_AGENTS * SUBS_PER_TOP))

# Look up pricing for selected models
ORCH_INPUT_PRICE=$(get_input_price "$ORCHESTRATOR")
ORCH_OUTPUT_PRICE=$(get_output_price "$ORCHESTRATOR")
RES_INPUT_PRICE=$(get_input_price "$RESEARCHER")
RES_OUTPUT_PRICE=$(get_output_price "$RESEARCHER")

# Orchestrator: 1 agent
ORCH_IN=$ORCHESTRATOR_INPUT_TOKENS
ORCH_OUT=$ORCHESTRATOR_OUTPUT_TOKENS

# Researchers: TOTAL_RESEARCHERS agents
RESEARCH_IN=$((TOTAL_RESEARCHERS * RESEARCHER_INPUT_TOKENS))
RESEARCH_OUT=$((TOTAL_RESEARCHERS * RESEARCHER_OUTPUT_TOKENS))

# Total tokens
TOTAL_IN=$((ORCH_IN + RESEARCH_IN))
TOTAL_OUT=$((ORCH_OUT + RESEARCH_OUT))

# Cost calculation (price per 1M tokens)
ORCH_IN_COST=$(calc "$ORCH_INPUT_PRICE * $ORCH_IN / 1000000")
ORCH_OUT_COST=$(calc "$ORCH_OUTPUT_PRICE * $ORCH_OUT / 1000000")
ORCH_TOTAL_COST=$(calc "$ORCH_IN_COST + $ORCH_OUT_COST")

RESEARCH_IN_COST=$(calc "$RES_INPUT_PRICE * $RESEARCH_IN / 1000000")
RESEARCH_OUT_COST=$(calc "$RES_OUTPUT_PRICE * $RESEARCH_OUT / 1000000")
RESEARCH_TOTAL_COST=$(calc "$RESEARCH_IN_COST + $RESEARCH_OUT_COST")

TOTAL_COST=$(calc "$ORCH_TOTAL_COST + $RESEARCH_TOTAL_COST")

# Compute a range: low = 60% of estimate, high = 180% of estimate
LOW_COST=$(calc "$TOTAL_COST * 0.6")
HIGH_COST=$(calc "$TOTAL_COST * 1.8")

# ── Display ───────────────────────────────────────────────────────────────────
echo ""
echo "=== Deep Research Cost Estimate ==="
echo ""
echo "Question:     $QUESTION"
echo "Complexity:   $COMPLEXITY"
echo "Orchestrator: $ORCHESTRATOR"
echo "Researcher:   $RESEARCHER"
echo "Web search:   $WEB_SEARCH"
echo ""
echo "--- Agent Estimate ---"
echo "Orchestrator agents:   1"
echo "Researcher agents:     ~$TOTAL_RESEARCHERS (${TOP_AGENTS} top-level x ~$((1 + SUBS_PER_TOP)) each)"
echo "Estimated depth:       $DEPTH"
echo "Total agents:          ~$((1 + TOTAL_RESEARCHERS))"
echo ""
echo "--- Token Estimate ---"
printf "Orchestrator (%s):     %s in / %s out\n" \
    "$ORCHESTRATOR" "$(fmt_tokens $ORCH_IN)" "$(fmt_tokens $ORCH_OUT)"
printf "Researchers  (%s):     %s in / %s out\n" \
    "$RESEARCHER" "$(fmt_tokens $RESEARCH_IN)" "$(fmt_tokens $RESEARCH_OUT)"
printf "Total:                 %s in / %s out\n" \
    "$(fmt_tokens $TOTAL_IN)" "$(fmt_tokens $TOTAL_OUT)"
echo ""
echo "--- Cost Estimate ---"
printf "Orchestrator (%s):     \$%s\n" "$ORCHESTRATOR" "$(fmt_usd "$ORCH_TOTAL_COST")"
printf "Researchers  (%s):     \$%s\n" "$RESEARCHER" "$(fmt_usd "$RESEARCH_TOTAL_COST")"
echo "                       ---------"
printf "Estimated total:       \$%s\n" "$(fmt_usd "$TOTAL_COST")"
printf "Likely range:          \$%s - \$%s\n" "$(fmt_usd "$LOW_COST")" "$(fmt_usd "$HIGH_COST")"
echo ""

if [ "$VERBOSE" = true ]; then
    echo "--- Detailed Breakdown ---"
    echo ""
    echo "Pricing (per 1M tokens):"
    printf "  %-8s  input: \$%-8s  output: \$%-8s\n" "$ORCHESTRATOR" "$ORCH_INPUT_PRICE" "$ORCH_OUTPUT_PRICE"
    printf "  %-8s  input: \$%-8s  output: \$%-8s\n" "$RESEARCHER" "$RES_INPUT_PRICE" "$RES_OUTPUT_PRICE"
    echo ""
    echo "Per-agent token assumptions:"
    echo "  Orchestrator:  ${ORCHESTRATOR_INPUT_TOKENS} input + ${ORCHESTRATOR_OUTPUT_TOKENS} output"
    echo "  Researcher:    ${RESEARCHER_INPUT_TOKENS} input + ${RESEARCHER_OUTPUT_TOKENS} output"
    echo ""
    echo "Agent tree:"
    echo "  Depth 0 (orchestrator): 1 x $ORCHESTRATOR"
    echo "  Depth 1 (top-level):    $TOP_AGENTS x $RESEARCHER"
    if [ "$SUBS_PER_TOP" -gt 0 ]; then
        echo "  Depth 2 (sub-agents):   ~$((TOP_AGENTS * SUBS_PER_TOP)) x $RESEARCHER"
    fi
    echo ""
fi

echo "To run this research:"
echo "  ./deep-research.sh -m $ORCHESTRATOR -r $RESEARCHER$([ "$WEB_SEARCH" = true ] && echo ' --web') \"$QUESTION\""
echo ""
