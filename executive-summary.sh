#!/bin/bash
# Executive Summary Generator for Deep Research Reports
# Generates a concise executive brief from a research report.
#
# Usage:
#   ./executive-summary.sh [options] <report-file>
#
# Options:
#   --length   short|medium|long      Summary length (default: medium)
#   --audience technical|business|executive  Target audience (default: executive)
#   -h, --help                        Show this help
#
# Examples:
#   ./executive-summary.sh reports/2025-12-15-what-is-the-key-to-learning-fast/SYNTHESIS.md
#   ./executive-summary.sh --length short --audience business reports/my-report/SYNTHESIS.md
#   ./executive-summary.sh --length long --audience technical examples/software-architecture.md

set -euo pipefail

# -------------------------------------------------------------------
# Defaults
# -------------------------------------------------------------------
LENGTH="medium"
AUDIENCE="executive"
REPORT_FILE=""

# -------------------------------------------------------------------
# Help
# -------------------------------------------------------------------
show_help() {
    cat << 'EOF'
Executive Summary Generator — Deep Research

Generates a concise, decision-focused executive brief from a research report.

USAGE:
    ./executive-summary.sh [options] <report-file>

OPTIONS:
    --length LENGTH       Summary length: short | medium | long (default: medium)
    --audience AUDIENCE   Target audience: technical | business | executive (default: executive)
    -h, --help            Show this help

LENGTH GUIDE:
    short     ~200 words — TL;DR + 3 bullet key findings + top recommendation
    medium    ~500 words — TL;DR + 3-5 key findings + risks + recommendations + action items
    long      ~1000 words — Full executive brief with all sections expanded

AUDIENCE GUIDE:
    executive   C-suite: no jargon, decision-focused, ROI/impact emphasis
    business    Business stakeholders: market context, competitive implications
    technical   Technical leadership: architecture, implementation, tradeoffs

OUTPUT:
    Writes to stdout. Redirect to save:
        ./executive-summary.sh report.md > executive-brief.md

EXAMPLES:
    # Default: medium length, executive audience
    ./executive-summary.sh reports/2025-12-15-learning-fast/SYNTHESIS.md

    # Quick summary for CEO
    ./executive-summary.sh --length short --audience executive report.md

    # Detailed brief for CTO
    ./executive-summary.sh --length long --audience technical report.md

REQUIRES:
    - Claude CLI (claude command available)
    - API access configured

EOF
    exit 0
}

# -------------------------------------------------------------------
# Argument parsing
# -------------------------------------------------------------------
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            ;;
        --length)
            if [[ -z "${2:-}" ]]; then
                echo "Error: --length requires a value (short|medium|long)" >&2
                exit 1
            fi
            LENGTH="$2"
            shift 2
            ;;
        --audience)
            if [[ -z "${2:-}" ]]; then
                echo "Error: --audience requires a value (technical|business|executive)" >&2
                exit 1
            fi
            AUDIENCE="$2"
            shift 2
            ;;
        -*)
            echo "Error: Unknown option: $1" >&2
            echo "Run ./executive-summary.sh --help for usage." >&2
            exit 1
            ;;
        *)
            REPORT_FILE="$1"
            shift
            ;;
    esac
done

# -------------------------------------------------------------------
# Validation
# -------------------------------------------------------------------
if [[ -z "$REPORT_FILE" ]]; then
    echo "Error: No report file specified." >&2
    echo "Usage: ./executive-summary.sh [options] <report-file>" >&2
    echo "Run ./executive-summary.sh --help for usage." >&2
    exit 1
fi

if [[ ! -f "$REPORT_FILE" ]]; then
    echo "Error: File not found: $REPORT_FILE" >&2
    exit 1
fi

if [[ ! -s "$REPORT_FILE" ]]; then
    echo "Error: File is empty: $REPORT_FILE" >&2
    exit 1
fi

case "$LENGTH" in
    short|medium|long) ;;
    *)
        echo "Error: Invalid --length value: $LENGTH" >&2
        echo "Must be one of: short, medium, long" >&2
        exit 1
        ;;
esac

case "$AUDIENCE" in
    technical|business|executive) ;;
    *)
        echo "Error: Invalid --audience value: $AUDIENCE" >&2
        echo "Must be one of: technical, business, executive" >&2
        exit 1
        ;;
esac

if ! command -v claude &>/dev/null; then
    echo "Error: 'claude' CLI not found. Install it first." >&2
    exit 1
fi

# -------------------------------------------------------------------
# Length configuration
# -------------------------------------------------------------------
case "$LENGTH" in
    short)
        LENGTH_INSTRUCTION="Keep the summary to approximately 200 words. Include only the TL;DR paragraph, 3 bullet-point key findings, and a single top recommendation."
        ;;
    medium)
        LENGTH_INSTRUCTION="Keep the summary to approximately 500 words. Include the TL;DR paragraph, 3-5 key findings, risks, opportunities, recommendations, and action items."
        ;;
    long)
        LENGTH_INSTRUCTION="Write a thorough executive brief of approximately 1000 words. Expand each section with supporting detail drawn from the report."
        ;;
esac

# -------------------------------------------------------------------
# Audience configuration
# -------------------------------------------------------------------
case "$AUDIENCE" in
    executive)
        AUDIENCE_INSTRUCTION="Write for C-suite executives (CEO, COO, CFO). Avoid all technical jargon. Focus on business impact, ROI, strategic implications, and decisions that need to be made. Frame everything in terms of revenue, cost, risk, and competitive advantage."
        ;;
    business)
        AUDIENCE_INSTRUCTION="Write for business stakeholders (product managers, marketing leads, business development). Use accessible language with minimal jargon. Emphasize market context, competitive implications, customer impact, and go-to-market considerations."
        ;;
    technical)
        AUDIENCE_INSTRUCTION="Write for technical leadership (CTO, VP Engineering, principal engineers). Technical terminology is acceptable. Emphasize architectural decisions, implementation tradeoffs, scalability concerns, and technical debt implications."
        ;;
esac

# -------------------------------------------------------------------
# Read report content
# -------------------------------------------------------------------
REPORT_CONTENT=$(cat "$REPORT_FILE")
REPORT_BASENAME=$(basename "$REPORT_FILE")

echo "=== Executive Summary Generator ===" >&2
echo "Report: $REPORT_FILE" >&2
echo "Length: $LENGTH" >&2
echo "Audience: $AUDIENCE" >&2
echo "===================================" >&2
echo "" >&2

# -------------------------------------------------------------------
# Build the prompt
# -------------------------------------------------------------------
PROMPT=$(cat <<ENDOFPROMPT
You are an executive briefing specialist. Your job is to distill complex research reports into clear, actionable executive summaries.

SOURCE REPORT ($REPORT_BASENAME):
---
$REPORT_CONTENT
---

INSTRUCTIONS:

$AUDIENCE_INSTRUCTION

$LENGTH_INSTRUCTION

Generate an executive summary with the following structure. Use Markdown formatting.

## Structure

1. **TL;DR** — A single paragraph (3-5 sentences) that captures the essence of the entire report. A busy executive who reads ONLY this paragraph should walk away with the core insight and what it means for them.

2. **Key Findings** — 3-5 bullet points. Each finding should be one sentence stating the insight, followed by one sentence on why it matters. Lead with the most impactful finding.

3. **Risks** — Bullet points identifying the top risks, threats, or concerns surfaced by the research. For each risk, briefly note the potential impact.

4. **Opportunities** — Bullet points identifying strategic opportunities the research reveals. For each, note the potential upside.

5. **Recommendations** — Numbered list of specific, actionable recommendations. Each should clearly state WHAT to do and WHY. Prioritize by expected impact.

6. **Action Items** — A concrete checklist of next steps with suggested owners or responsible roles (e.g., "Engineering team", "Product lead", "CEO"). Use checkbox format: - [ ] Action item — Owner

RULES:
- Start the document with a top-level heading: "# Executive Summary"
- Add a subtitle line: "> Based on: $REPORT_BASENAME | Audience: $AUDIENCE | Length: $LENGTH"
- Do NOT invent data or statistics not present in the source report.
- If the report lacks information for a section (e.g., no clear risks), write "No significant [risks/opportunities] identified in the source material." rather than fabricating content.
- Use plain, direct language. Prefer short sentences.
- Every recommendation must be traceable to a finding in the report.
- Do not include a preamble or meta-commentary. Start directly with the heading.
ENDOFPROMPT
)

# -------------------------------------------------------------------
# Run Claude
# -------------------------------------------------------------------
claude -p "$PROMPT" --model sonnet --output-format text
