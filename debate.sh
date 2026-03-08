#!/bin/bash
# Debate Strategy - Adversarial Research via Opposing Agents
# https://github.com/Cranot/deep-research
#
# Two agents argue opposing sides of a question,
# then a judge agent synthesizes a balanced analysis.

set -e

# Defaults
JUDGE_MODEL="opus"
DEBATER_MODEL="sonnet"
WEB_SEARCH=false

show_help() {
    cat << 'EOF'
Debate Strategy - Adversarial Research via Opposing Agents

USAGE:
    ./debate.sh [options] "Your question"

OPTIONS:
    -m, --model MODEL       Judge model: opus (default), sonnet, haiku
    -d, --debater MODEL     Debater model: opus, sonnet (default), haiku
    -w, --web               Enable web search for debaters
    -h, --help              Show this help

EXAMPLES:
    # Default: Opus judge + Sonnet debaters
    ./debate.sh "Is remote work better than in-office work?"

    # With web search for current evidence
    ./debate.sh --web "Should companies adopt AI coding assistants?"

    # Fast & cheap: Sonnet judge + Haiku debaters
    ./debate.sh -m sonnet -d haiku "Is TypeScript worth the overhead?"

    # All Opus (expensive but thorough)
    ./debate.sh -m opus -d opus --web "Will AGI arrive before 2030?"

HOW IT WORKS:
    1. Your question goes to two debater agents (pro & con) in parallel
    2. The "pro" agent builds the strongest case FOR the proposition
    3. The "con" agent builds the strongest case AGAINST the proposition
    4. A "judge" agent reads both cases and writes a balanced synthesis
    5. Final report saved to reports/ folder

REQUIREMENTS:
    - Claude CLI installed (claude command available)
    - API access configured

EOF
    exit 0
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            ;;
        -m|--model)
            JUDGE_MODEL="$2"
            shift 2
            ;;
        -d|--debater)
            DEBATER_MODEL="$2"
            shift 2
            ;;
        -w|--web)
            WEB_SEARCH=true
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

# Build allowed tools based on flags
if [ "$WEB_SEARCH" = true ]; then
    DEBATER_TOOLS="WebSearch,WebFetch"
    RESEARCH_METHOD="Use WebSearch to find evidence supporting your position."
else
    DEBATER_TOOLS=""
    RESEARCH_METHOD="Draw on your knowledge to build the strongest possible case."
fi

# Generate folder name from question
SLUG=$(echo "$QUESTION" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]/-/g' | sed 's/--*/-/g' | sed 's/^-//' | sed 's/-$//' | cut -c1-50)
DATE=$(date '+%Y-%m-%d')

# Create report folder
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPORT_DIR="${SCRIPT_DIR}/reports/${DATE}-debate-${SLUG}"
mkdir -p "$REPORT_DIR"

PRO_FILE="${REPORT_DIR}/PRO.md"
CON_FILE="${REPORT_DIR}/CON.md"
SYNTHESIS_FILE="${REPORT_DIR}/SYNTHESIS.md"

echo "=== Debate Strategy ===" >&2
echo "Question: $QUESTION" >&2
echo "Judge: $JUDGE_MODEL" >&2
echo "Debaters: $DEBATER_MODEL" >&2
echo "Web search: $WEB_SEARCH" >&2
echo "Output: $REPORT_DIR/" >&2
echo "=======================" >&2
echo "" >&2

# --- Phase 1: Spawn PRO and CON agents in parallel ---

echo "Phase 1: Spawning PRO and CON agents in parallel..." >&2

PRO_PROMPT="QUESTION: \"$QUESTION\"

You are the PRO debater. Your job is to build the STRONGEST possible case IN FAVOR of the proposition implied by this question.

$RESEARCH_METHOD

Structure your argument:
1. Opening statement - your core thesis
2. Key arguments (3-5 major points, each with evidence and reasoning)
3. Anticipate and preemptively counter the strongest objections
4. Closing statement - why this position is compelling

Be rigorous, cite evidence where possible, and make the most intellectually honest case you can.
Do NOT hedge or present both sides. Argue FOR the proposition with full conviction."

CON_PROMPT="QUESTION: \"$QUESTION\"

You are the CON debater. Your job is to build the STRONGEST possible case AGAINST the proposition implied by this question.

$RESEARCH_METHOD

Structure your argument:
1. Opening statement - your core thesis
2. Key arguments (3-5 major points, each with evidence and reasoning)
3. Anticipate and preemptively counter the strongest objections
4. Closing statement - why this position is compelling

Be rigorous, cite evidence where possible, and make the most intellectually honest case you can.
Do NOT hedge or present both sides. Argue AGAINST the proposition with full conviction."

# Run both debaters in parallel using background processes
if [ -n "$DEBATER_TOOLS" ]; then
    claude -p "$PRO_PROMPT" --model "$DEBATER_MODEL" --output-format text --allowedTools "$DEBATER_TOOLS" > "$PRO_FILE" &
    PRO_PID=$!

    claude -p "$CON_PROMPT" --model "$DEBATER_MODEL" --output-format text --allowedTools "$DEBATER_TOOLS" > "$CON_FILE" &
    CON_PID=$!
else
    claude -p "$PRO_PROMPT" --model "$DEBATER_MODEL" --output-format text > "$PRO_FILE" &
    PRO_PID=$!

    claude -p "$CON_PROMPT" --model "$DEBATER_MODEL" --output-format text > "$CON_FILE" &
    CON_PID=$!
fi

# Wait for both to finish
echo "  Waiting for PRO agent (PID $PRO_PID)..." >&2
echo "  Waiting for CON agent (PID $CON_PID)..." >&2

PRO_EXIT=0
CON_EXIT=0

wait "$PRO_PID" || PRO_EXIT=$?
wait "$CON_PID" || CON_EXIT=$?

if [ "$PRO_EXIT" -ne 0 ]; then
    echo "ERROR: PRO agent failed (exit code $PRO_EXIT)" >&2
    exit 1
fi

if [ "$CON_EXIT" -ne 0 ]; then
    echo "ERROR: CON agent failed (exit code $CON_EXIT)" >&2
    exit 1
fi

echo "  PRO agent complete ($(wc -l < "$PRO_FILE" | tr -d ' ') lines)" >&2
echo "  CON agent complete ($(wc -l < "$CON_FILE" | tr -d ' ') lines)" >&2
echo "" >&2

# --- Phase 2: Judge reads both cases and synthesizes ---

echo "Phase 2: Judge synthesizing..." >&2

PRO_CONTENT=$(cat "$PRO_FILE")
CON_CONTENT=$(cat "$CON_FILE")

JUDGE_PROMPT="QUESTION: \"$QUESTION\"

You are an impartial judge. Two debaters have argued opposing sides of this question.
Read both cases carefully, then write a balanced, nuanced synthesis.

=== PRO CASE (arguing FOR) ===
$PRO_CONTENT

=== CON CASE (arguing AGAINST) ===
$CON_CONTENT

=== YOUR TASK ===

Write a comprehensive synthesis that:

1. **Summary of the debate** - What was argued on each side (2-3 sentences each)
2. **Strongest pro arguments** - Which pro arguments were most compelling and why
3. **Strongest con arguments** - Which con arguments were most compelling and why
4. **Points of agreement** - Where both sides implicitly or explicitly agree
5. **Weaknesses in each case** - Where each side's argument falls short
6. **Balanced conclusion** - Your nuanced assessment that acknowledges complexity
7. **Key takeaway** - A single, quotable insight that captures the essential tension

Be fair to both sides. Identify where the truth likely lies and what factors
would tip the balance one way or the other. Avoid false equivalence - if one
side has a clearly stronger case, say so and explain why."

# Write synthesis header
{
    echo "# Debate: $QUESTION"
    echo ""
    echo "> Generated $(date '+%Y-%m-%d %H:%M') | Judge: $JUDGE_MODEL | Debaters: $DEBATER_MODEL | Web: $WEB_SEARCH"
    echo ""
    echo "---"
    echo ""
} > "$SYNTHESIS_FILE"

# Run judge and append output
claude -p "$JUDGE_PROMPT" --model "$JUDGE_MODEL" --output-format text | tee -a "$SYNTHESIS_FILE"

echo "" >&2
echo "=== Debate complete ===" >&2
echo "  PRO case:   $PRO_FILE" >&2
echo "  CON case:   $CON_FILE" >&2
echo "  Synthesis:  $SYNTHESIS_FILE" >&2
