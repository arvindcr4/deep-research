#!/bin/bash
# Fact-Check - Cross-reference claims in a research report
# https://github.com/Cranot/deep-research
#
# Takes a research report (markdown) and uses Claude agents to
# verify factual claims (numbers, dates, names, statistics).

set -e

# Defaults
MODEL="sonnet"
OUTPUT_FORMAT="terminal"
MAX_CONCURRENT="${MAX_CONCURRENT:-5}"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m' # No Color

show_help() {
    cat << 'EOF'
Fact-Check - Cross-reference claims in a research report

USAGE:
    ./fact-check.sh [options] <report-file>

OPTIONS:
    -m, --model MODEL   Model to use for verification: opus, sonnet (default), haiku
    -c, --concurrent N  Max concurrent agents (default: 5)
    --json              Output structured JSON instead of terminal colors
    -h, --help          Show this help

EXAMPLES:
    # Fact-check a research report
    ./fact-check.sh reports/2025-12-15-startup-factors/SYNTHESIS.md

    # Use a faster model for quick checks
    ./fact-check.sh -m haiku examples/software-architecture.md

    # JSON output for downstream processing
    ./fact-check.sh --json examples/money-misconceptions.md

    # Thorough check with Opus
    ./fact-check.sh -m opus --json reports/my-report.md

HOW IT WORKS:
    1. An extraction agent reads the report and identifies factual claims
       (numbers, dates, names, statistics, concrete assertions)
    2. For each claim, a verification agent searches for corroboration
    3. Results are classified: verified, unverified, or contradicted
    4. A color-coded report is printed (or JSON with --json)

REQUIREMENTS:
    - Claude CLI installed (claude command available)
    - API access configured

EOF
    exit 0
}

# Parse arguments
REPORT_FILE=""
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            ;;
        -m|--model)
            MODEL="$2"
            shift 2
            ;;
        -c|--concurrent)
            MAX_CONCURRENT="$2"
            shift 2
            ;;
        --json)
            OUTPUT_FORMAT="json"
            shift
            ;;
        *)
            REPORT_FILE="$1"
            shift
            ;;
    esac
done

if [ -z "$REPORT_FILE" ]; then
    echo "Error: No report file specified." >&2
    echo "" >&2
    show_help
fi

if [ ! -f "$REPORT_FILE" ]; then
    echo "Error: File not found: $REPORT_FILE" >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# ─────────────────────────────────────────────────────────
# Phase 1: Extract factual claims from the report
# ─────────────────────────────────────────────────────────

extract_claims() {
    local report_file="$1"
    local report_content
    report_content=$(cat "$report_file")

    claude -p "You are a fact-extraction agent. Read the following research report and extract ALL verifiable factual claims.

A factual claim is a concrete, checkable assertion such as:
- Specific numbers or statistics (e.g., \"60% of startups fail\")
- Named entities with attributed actions (e.g., \"Amazon uses two-pizza teams\")
- Dates or timelines (e.g., \"Twitter migrated to Scala in 2012\")
- Quantitative comparisons (e.g., \"ships 3x faster\")
- Cited facts about companies, people, or events
- Technical assertions that can be verified (e.g., \"Friendster lost to MySpace during a rewrite\")

Do NOT extract:
- Opinions or subjective assessments
- General principles or advice
- Definitions of well-known concepts (e.g., SOLID principles)
- Vague or unquantified statements

OUTPUT FORMAT (strict):
Return ONLY a numbered list of claims, one per line, with no other text:

1. [exact claim as stated or closely paraphrased]
2. [exact claim as stated or closely paraphrased]
...

If no verifiable factual claims are found, return: NO_CLAIMS_FOUND

REPORT:
$report_content" \
        --model "$MODEL" \
        --output-format text
}

# ─────────────────────────────────────────────────────────
# Phase 2: Verify a single claim
# ─────────────────────────────────────────────────────────

verify_claim() {
    local claim="$1"
    local claim_number="$2"
    local output_dir="$3"

    # Wait for a slot
    while [ "$(pgrep -cf 'claude -p')" -ge "$MAX_CONCURRENT" ]; do
        sleep 2
    done

    claude -p "You are a fact-verification agent. Your job is to verify the following claim using web search.

CLAIM: \"$claim\"

INSTRUCTIONS:
1. Search for information that confirms or contradicts this claim
2. Look for authoritative sources (official reports, reputable news, academic papers, company announcements)
3. Consider whether the claim may be approximately correct even if exact numbers differ slightly

OUTPUT FORMAT (strict, follow exactly):
STATUS: [VERIFIED|UNVERIFIED|CONTRADICTED]
CONFIDENCE: [HIGH|MEDIUM|LOW]
EXPLANATION: [1-2 sentence explanation of your finding]
SOURCES: [comma-separated list of source names or URLs, or NONE if no sources found]

Rules:
- VERIFIED = found corroborating evidence from reliable sources
- UNVERIFIED = could not find sufficient evidence to confirm or deny
- CONTRADICTED = found evidence that directly contradicts the claim
- Be honest: if you cannot verify, say UNVERIFIED rather than guessing" \
        --model "$MODEL" \
        --output-format text \
        --allowedTools "WebSearch,WebFetch" \
        > "$output_dir/claim_${claim_number}.txt" 2>/dev/null &
}

# ─────────────────────────────────────────────────────────
# Phase 3: Parse verification results and output report
# ─────────────────────────────────────────────────────────

parse_result() {
    local result_file="$1"
    local result_content
    result_content=$(cat "$result_file" 2>/dev/null || echo "")

    local status="UNVERIFIED"
    local confidence="LOW"
    local explanation="Verification agent did not return results."
    local sources="NONE"

    if echo "$result_content" | grep -qi "STATUS:.*VERIFIED" && ! echo "$result_content" | grep -qi "STATUS:.*UNVERIFIED" && ! echo "$result_content" | grep -qi "STATUS:.*CONTRADICTED"; then
        status="VERIFIED"
    elif echo "$result_content" | grep -qi "STATUS:.*CONTRADICTED"; then
        status="CONTRADICTED"
    else
        status="UNVERIFIED"
    fi

    confidence=$(echo "$result_content" | grep -i "CONFIDENCE:" | head -1 | sed 's/.*CONFIDENCE:[[:space:]]*//' | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')
    if [[ "$confidence" != "HIGH" && "$confidence" != "MEDIUM" && "$confidence" != "LOW" ]]; then
        confidence="LOW"
    fi

    explanation=$(echo "$result_content" | grep -i "EXPLANATION:" | head -1 | sed 's/.*EXPLANATION:[[:space:]]*//')
    if [ -z "$explanation" ]; then
        explanation="No explanation provided."
    fi

    sources=$(echo "$result_content" | grep -i "SOURCES:" | head -1 | sed 's/.*SOURCES:[[:space:]]*//')
    if [ -z "$sources" ]; then
        sources="NONE"
    fi

    echo "${status}|${confidence}|${explanation}|${sources}"
}

print_terminal_report() {
    local report_file="$1"
    local claims_file="$2"
    local results_dir="$3"

    echo ""
    echo -e "${BOLD}═══════════════════════════════════════════════════════════${NC}"
    echo -e "${BOLD}  FACT-CHECK REPORT${NC}"
    echo -e "${BOLD}═══════════════════════════════════════════════════════════${NC}"
    echo -e "${DIM}  Source: ${report_file}${NC}"
    echo -e "${DIM}  Model:  ${MODEL}${NC}"
    echo -e "${DIM}  Date:   $(date '+%Y-%m-%d %H:%M')${NC}"
    echo -e "${BOLD}───────────────────────────────────────────────────────────${NC}"
    echo ""

    local verified_count=0
    local unverified_count=0
    local contradicted_count=0
    local total=0

    local claim_number=1
    while IFS= read -r claim; do
        # Skip empty lines
        [ -z "$claim" ] && continue

        # Strip leading number and punctuation (e.g., "1. " or "1) ")
        claim=$(echo "$claim" | sed 's/^[[:space:]]*[0-9]*[.)][[:space:]]*//')
        [ -z "$claim" ] && continue

        local result_file="${results_dir}/claim_${claim_number}.txt"
        local parsed
        parsed=$(parse_result "$result_file")

        local status confidence explanation sources
        status=$(echo "$parsed" | cut -d'|' -f1)
        confidence=$(echo "$parsed" | cut -d'|' -f2)
        explanation=$(echo "$parsed" | cut -d'|' -f3)
        sources=$(echo "$parsed" | cut -d'|' -f4)

        total=$((total + 1))

        local status_color status_icon
        case "$status" in
            VERIFIED)
                status_color="$GREEN"
                status_icon="[VERIFIED]"
                verified_count=$((verified_count + 1))
                ;;
            CONTRADICTED)
                status_color="$RED"
                status_icon="[CONTRADICTED]"
                contradicted_count=$((contradicted_count + 1))
                ;;
            *)
                status_color="$YELLOW"
                status_icon="[UNVERIFIED]"
                unverified_count=$((unverified_count + 1))
                ;;
        esac

        echo -e "  ${BOLD}Claim ${claim_number}:${NC} ${claim}"
        echo -e "  ${status_color}${status_icon}${NC} ${DIM}(${confidence} confidence)${NC}"
        echo -e "  ${DIM}${explanation}${NC}"
        if [ "$sources" != "NONE" ]; then
            echo -e "  ${CYAN}Sources: ${sources}${NC}"
        fi
        echo ""

        claim_number=$((claim_number + 1))
    done < "$claims_file"

    echo -e "${BOLD}───────────────────────────────────────────────────────────${NC}"
    echo -e "  ${BOLD}SUMMARY${NC}"
    echo -e "  Total claims checked: ${total}"
    echo -e "  ${GREEN}Verified:     ${verified_count}${NC}"
    echo -e "  ${YELLOW}Unverified:   ${unverified_count}${NC}"
    echo -e "  ${RED}Contradicted: ${contradicted_count}${NC}"

    if [ "$total" -gt 0 ]; then
        local pct=$((verified_count * 100 / total))
        echo -e "  ${BOLD}Verification rate: ${pct}%${NC}"
    fi
    echo -e "${BOLD}═══════════════════════════════════════════════════════════${NC}"
    echo ""
}

print_json_report() {
    local report_file="$1"
    local claims_file="$2"
    local results_dir="$3"

    local verified_count=0
    local unverified_count=0
    local contradicted_count=0
    local total=0
    local json_claims=""

    local claim_number=1
    while IFS= read -r claim; do
        [ -z "$claim" ] && continue

        claim=$(echo "$claim" | sed 's/^[[:space:]]*[0-9]*[.)][[:space:]]*//')
        [ -z "$claim" ] && continue

        local result_file="${results_dir}/claim_${claim_number}.txt"
        local parsed
        parsed=$(parse_result "$result_file")

        local status confidence explanation sources
        status=$(echo "$parsed" | cut -d'|' -f1)
        confidence=$(echo "$parsed" | cut -d'|' -f2)
        explanation=$(echo "$parsed" | cut -d'|' -f3)
        sources=$(echo "$parsed" | cut -d'|' -f4)

        total=$((total + 1))
        case "$status" in
            VERIFIED)     verified_count=$((verified_count + 1)) ;;
            CONTRADICTED) contradicted_count=$((contradicted_count + 1)) ;;
            *)            unverified_count=$((unverified_count + 1)) ;;
        esac

        # Escape JSON special characters
        local escaped_claim escaped_explanation escaped_sources
        escaped_claim=$(echo "$claim" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g')
        escaped_explanation=$(echo "$explanation" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g')
        escaped_sources=$(echo "$sources" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g')

        local claim_json
        claim_json=$(cat <<JSONEOF
    {
      "number": ${claim_number},
      "claim": "${escaped_claim}",
      "status": "${status}",
      "confidence": "${confidence}",
      "explanation": "${escaped_explanation}",
      "sources": "${escaped_sources}"
    }
JSONEOF
)

        if [ -n "$json_claims" ]; then
            json_claims="${json_claims},
${claim_json}"
        else
            json_claims="${claim_json}"
        fi

        claim_number=$((claim_number + 1))
    done < "$claims_file"

    local escaped_report_file
    escaped_report_file=$(echo "$report_file" | sed 's/\\/\\\\/g; s/"/\\"/g')

    local pct=0
    if [ "$total" -gt 0 ]; then
        pct=$((verified_count * 100 / total))
    fi

    cat <<JSONEOF
{
  "fact_check_report": {
    "source_file": "${escaped_report_file}",
    "model": "${MODEL}",
    "timestamp": "$(date -u '+%Y-%m-%dT%H:%M:%SZ')",
    "summary": {
      "total_claims": ${total},
      "verified": ${verified_count},
      "unverified": ${unverified_count},
      "contradicted": ${contradicted_count},
      "verification_rate_pct": ${pct}
    },
    "claims": [
${json_claims}
    ]
  }
}
JSONEOF
}

# ─────────────────────────────────────────────────────────
# Main execution
# ─────────────────────────────────────────────────────────

echo "=== Fact-Check ===" >&2
echo "Report: $REPORT_FILE" >&2
echo "Model:  $MODEL" >&2
echo "Format: $OUTPUT_FORMAT" >&2
echo "Max concurrent: $MAX_CONCURRENT" >&2
echo "==================" >&2
echo "" >&2

# Create temp directory for verification results
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/fact-check.XXXXXX")
CLAIMS_FILE="${WORK_DIR}/claims.txt"

# Cleanup on exit
cleanup() {
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

# Phase 1: Extract claims
echo "Phase 1: Extracting factual claims..." >&2
CLAIMS_RAW=$(extract_claims "$REPORT_FILE")

if [ "$CLAIMS_RAW" = "NO_CLAIMS_FOUND" ] || [ -z "$CLAIMS_RAW" ]; then
    echo "No verifiable factual claims found in the report." >&2
    if [ "$OUTPUT_FORMAT" = "json" ]; then
        cat <<'JSONEOF'
{
  "fact_check_report": {
    "summary": {
      "total_claims": 0,
      "verified": 0,
      "unverified": 0,
      "contradicted": 0,
      "verification_rate_pct": 0
    },
    "claims": []
  }
}
JSONEOF
    fi
    exit 0
fi

# Write claims to file (one per line)
echo "$CLAIMS_RAW" > "$CLAIMS_FILE"

# Count claims
CLAIM_COUNT=$(grep -c '^[[:space:]]*[0-9]' "$CLAIMS_FILE" || echo "0")
echo "Found ${CLAIM_COUNT} factual claims to verify." >&2
echo "" >&2

# Phase 2: Verify each claim in parallel
echo "Phase 2: Verifying claims (up to ${MAX_CONCURRENT} in parallel)..." >&2

CLAIM_NUMBER=1
while IFS= read -r line; do
    [ -z "$line" ] && continue

    # Strip leading number
    claim=$(echo "$line" | sed 's/^[[:space:]]*[0-9]*[.)][[:space:]]*//')
    [ -z "$claim" ] && continue

    echo "  Checking claim ${CLAIM_NUMBER}: ${claim:0:70}..." >&2
    verify_claim "$claim" "$CLAIM_NUMBER" "$WORK_DIR"
    CLAIM_NUMBER=$((CLAIM_NUMBER + 1))
done < "$CLAIMS_FILE"

# Wait for all background verification jobs to complete
echo "" >&2
echo "Waiting for all verification agents to complete..." >&2
wait
echo "All verifications complete." >&2
echo "" >&2

# Phase 3: Output report
echo "Phase 3: Generating report..." >&2

if [ "$OUTPUT_FORMAT" = "json" ]; then
    print_json_report "$REPORT_FILE" "$CLAIMS_FILE" "$WORK_DIR"
else
    print_terminal_report "$REPORT_FILE" "$CLAIMS_FILE" "$WORK_DIR"
fi
