#!/bin/bash
# graph.sh - Generate a visual knowledge graph from a deep research run
#
# Parses SYNTHESIS.md and agent output files to extract the research question
# tree, then generates a Mermaid diagram (.mmd) and a standalone HTML viewer.
#
# Usage:
#   ./graph.sh <report-directory>
#   ./graph.sh reports/2025-12-15-what-makes-great-software-architecture
#
# Output:
#   <report-directory>/graph.mmd   - Mermaid diagram source
#   <report-directory>/graph.html  - Standalone HTML with Mermaid JS rendering

set -euo pipefail

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

show_help() {
    cat << 'EOF'
graph.sh - Generate a visual knowledge graph from a deep research run

USAGE:
    ./graph.sh [options] <report-directory>

OPTIONS:
    -h, --help      Show this help
    -o, --open      Open the HTML file after generation (macOS: open, Linux: xdg-open)

EXAMPLES:
    ./graph.sh reports/2025-12-15-what-makes-great-software-architecture
    ./graph.sh --open reports/2025-12-15-what-is-the-key-to-learning-fast

OUTPUT:
    <report-directory>/graph.mmd   Mermaid diagram source
    <report-directory>/graph.html  Standalone HTML viewer with Mermaid JS
EOF
    exit 0
}

# Sanitize text for Mermaid node labels: escape quotes, strip markdown, trim length
sanitize_label() {
    local text="$1"
    local max_len="${2:-60}"
    # Remove leading/trailing whitespace
    text="$(echo "$text" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    # Strip markdown bold/italic markers
    text="$(echo "$text" | sed 's/\*\*//g;s/\*//g;s/__//g;s/_//g;s/`//g')"
    # Remove trailing colons
    text="$(echo "$text" | sed 's/:[[:space:]]*$//')"
    # Escape double quotes for Mermaid
    text="$(echo "$text" | sed 's/"/\\"/g')"
    # Truncate if needed
    if [ "${#text}" -gt "$max_len" ]; then
        text="${text:0:$((max_len - 3))}..."
    fi
    echo "$text"
}

# Check if an H2 heading is a boilerplate section (not a research topic)
is_boilerplate_heading() {
    local heading="$1"
    local clean
    clean="$(echo "$heading" | sed 's/\*//g;s/^[0-9]*[.):]* *//')"
    case "$clean" in
        "The Synthesis"*|"Synthesis"*|"Practical Application"*|"Practical Wisdom"*|\
        "Sources"*|"Architecture Used"*|"Command"*|"Output"*|"The Meta"*|\
        "Related"*|"License"*|"Key Insights"*|"For AgentsKB"*|\
        "The Numbers"*|"The Actionable"*|"The Hard Truth"*|\
        "The Integrated Framework"*|"The Pattern Breaker"*|\
        "Across Wisdom Traditions"*|"The Deepest Insight"*|\
        "The Unified Framework"*|"The Core Insight"*)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# ---------------------------------------------------------------------------
# Parse arguments
# ---------------------------------------------------------------------------

OPEN_AFTER=false

while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            ;;
        -o|--open)
            OPEN_AFTER=true
            shift
            ;;
        *)
            REPORT_DIR="$1"
            shift
            ;;
    esac
done

if [ -z "${REPORT_DIR:-}" ]; then
    echo "Error: No report directory specified." >&2
    echo "Usage: ./graph.sh <report-directory>" >&2
    exit 1
fi

# Handle both directory and file paths
if [ -f "$REPORT_DIR" ] && [[ "$REPORT_DIR" == *.md ]]; then
    REPORT_FILE="$(cd "$(dirname "$REPORT_DIR")" && pwd)/$(basename "$REPORT_DIR")"
    REPORT_DIR="$(dirname "$REPORT_FILE")"
    MMD_FILE="${REPORT_FILE%.md}.mmd"
    HTML_FILE="${REPORT_FILE%.md}.html"
    AGENTS_DIR=""
else
    # Resolve to absolute path
    REPORT_DIR="$(cd "$REPORT_DIR" 2>/dev/null && pwd)" || {
        echo "Error: Directory not found: $REPORT_DIR" >&2
        exit 1
    }
    SYNTHESIS="${REPORT_DIR}/SYNTHESIS.md"
    AGENTS_DIR="${REPORT_DIR}/agents"
    MMD_FILE="${REPORT_DIR}/graph.mmd"
    HTML_FILE="${REPORT_DIR}/graph.html"

    if [ -f "$SYNTHESIS" ]; then
        REPORT_FILE="$SYNTHESIS"
    else
        echo "Error: No SYNTHESIS.md found in $REPORT_DIR" >&2
        echo "Pass a report directory containing SYNTHESIS.md, or a .md report file." >&2
        exit 1
    fi
fi

echo "=== Knowledge Graph Generator ===" >&2
echo "Report: $REPORT_FILE" >&2

# ---------------------------------------------------------------------------
# Extract the main question (first H1 heading)
# ---------------------------------------------------------------------------

MAIN_QUESTION="$(grep -m1 '^# ' "$REPORT_FILE" | sed 's/^# //')"
if [ -z "$MAIN_QUESTION" ]; then
    MAIN_QUESTION="Research"
fi

echo "Question: $MAIN_QUESTION" >&2

# ---------------------------------------------------------------------------
# Node/edge storage arrays
# ---------------------------------------------------------------------------

declare -a NODE_IDS=()
declare -a NODE_LABELS=()
declare -a NODE_DEPTHS=()
declare -a EDGES_FROM=()
declare -a EDGES_TO=()

NODE_COUNTER=0

# Add root node
ROOT_LABEL="$(sanitize_label "$MAIN_QUESTION")"
NODE_IDS+=("Q0")
NODE_LABELS+=("$ROOT_LABEL")
NODE_DEPTHS+=(0)
NODE_COUNTER=1

# ---------------------------------------------------------------------------
# Strategy 1: Parse agent files if agents/ directory exists
# ---------------------------------------------------------------------------

if [ -d "${AGENTS_DIR:-}" ] && [ -n "$(ls -A "$AGENTS_DIR" 2>/dev/null)" ]; then
    echo "Parsing agent files from $AGENTS_DIR ..." >&2

    while IFS= read -r agent_file; do
        filename="$(basename "$agent_file")"

        # Extract depth and sequence: d<depth>-<seq>-<model>.md
        if [[ "$filename" =~ ^d([0-9]+)-([0-9]+)-(.+)\.md$ ]]; then
            depth="${BASH_REMATCH[1]}"
        else
            depth=1
        fi

        # Extract the question from the agent file
        agent_question="$(grep -m1 '^# ' "$agent_file" 2>/dev/null | sed 's/^# //')"
        if [ -z "$agent_question" ]; then
            agent_question="$(grep -m1 'QUESTION:' "$agent_file" 2>/dev/null \
                | sed 's/.*QUESTION:[[:space:]]*//' \
                | sed "s/^[\"']//;s/[\"']$//")"
        fi
        if [ -z "$agent_question" ]; then
            agent_question="$(head -1 "$agent_file" | sed 's/^[#[:space:]]*//')"
        fi

        label="$(sanitize_label "$agent_question")"
        node_id="Q${NODE_COUNTER}"

        NODE_IDS+=("$node_id")
        NODE_LABELS+=("$label")
        NODE_DEPTHS+=("$depth")

        # Connect to parent
        if [ "$depth" -le 1 ]; then
            EDGES_FROM+=("Q0")
            EDGES_TO+=("$node_id")
        else
            parent_depth=$((depth - 1))
            parent_id="Q0"
            for ((i = NODE_COUNTER - 1; i >= 0; i--)); do
                if [ "${NODE_DEPTHS[$i]}" -eq "$parent_depth" ]; then
                    parent_id="${NODE_IDS[$i]}"
                    break
                fi
            done
            EDGES_FROM+=("$parent_id")
            EDGES_TO+=("$node_id")
        fi

        NODE_COUNTER=$((NODE_COUNTER + 1))
    done < <(ls -1 "$AGENTS_DIR"/*.md 2>/dev/null | sort)
fi

# ---------------------------------------------------------------------------
# Strategy 2: Extract structure from SYNTHESIS.md (H2 headings as branches)
# ---------------------------------------------------------------------------

if [ "$NODE_COUNTER" -le 1 ]; then
    echo "No agent files found. Extracting structure from SYNTHESIS.md ..." >&2

    while IFS= read -r line; do
        heading="$(echo "$line" | sed 's/^## //')"

        if is_boilerplate_heading "$heading"; then
            continue
        fi

        # Strip leading numbers like "1. " or "1: "
        heading="$(echo "$heading" | sed 's/^[0-9]*[.):]* *//')"
        label="$(sanitize_label "$heading")"

        if [ -n "$label" ]; then
            node_id="Q${NODE_COUNTER}"
            NODE_IDS+=("$node_id")
            NODE_LABELS+=("$label")
            NODE_DEPTHS+=(1)
            EDGES_FROM+=("Q0")
            EDGES_TO+=("$node_id")
            NODE_COUNTER=$((NODE_COUNTER + 1))
        fi
    done < <(grep '^## ' "$REPORT_FILE")
fi

# ---------------------------------------------------------------------------
# Strategy 3: Fall back to numbered bold items if no H2 structure found
# ---------------------------------------------------------------------------

if [ "$NODE_COUNTER" -le 1 ]; then
    echo "No H2 headings found. Extracting from numbered lists ..." >&2

    while IFS= read -r line; do
        if [[ "$line" =~ ^[0-9]+\.[[:space:]]+\*\*(.+)\*\* ]]; then
            topic="${BASH_REMATCH[1]}"
            topic="$(echo "$topic" | sed 's/[[:space:]]*[-:].*//')"
            label="$(sanitize_label "$topic")"

            node_id="Q${NODE_COUNTER}"
            NODE_IDS+=("$node_id")
            NODE_LABELS+=("$label")
            NODE_DEPTHS+=(1)
            EDGES_FROM+=("Q0")
            EDGES_TO+=("$node_id")
            NODE_COUNTER=$((NODE_COUNTER + 1))
        fi
    done < "$REPORT_FILE"
fi

# ---------------------------------------------------------------------------
# Extract sub-topics: H3 headings under each H2 branch
# ---------------------------------------------------------------------------

if [ "$NODE_COUNTER" -gt 1 ]; then
    current_parent_idx=-1

    while IFS= read -r line; do
        # Detect H2 headings (but not H3+)
        if [[ "$line" =~ ^##[[:space:]] ]] && ! [[ "$line" =~ ^###[[:space:]] ]]; then
            heading="$(echo "$line" | sed 's/^## //')"
            heading_clean="$(echo "$heading" | sed 's/^[0-9]*[.):]* *//' | sed 's/\*//g' | sed 's/`//g')"

            # Find the matching depth-1 node
            current_parent_idx=-1
            for ((i = 1; i < NODE_COUNTER; i++)); do
                if [ "${NODE_DEPTHS[$i]}" -ne 1 ]; then
                    continue
                fi
                node_label_clean="${NODE_LABELS[$i]}"
                prefix_len=15
                h2_prefix="$(echo "$heading_clean" | tr '[:upper:]' '[:lower:]' | head -c "$prefix_len")"
                node_prefix="$(echo "$node_label_clean" | tr '[:upper:]' '[:lower:]' | head -c "$prefix_len")"
                if [ "$h2_prefix" = "$node_prefix" ]; then
                    current_parent_idx=$i
                    break
                fi
            done

        # Detect H3 headings under a matched H2
        elif [[ "$line" =~ ^###[[:space:]] ]] && [ "$current_parent_idx" -ge 0 ]; then
            subheading="$(echo "$line" | sed 's/^### //')"
            subheading="$(echo "$subheading" | sed 's/\*//g;s/`//g')"

            # Skip meta / boilerplate H3 headings
            case "$subheading" in
                "Key Principles"*|"The Balance"*|"The Engineering"*|\
                "The Meta"*|"Two Pathways"*|"Why People"*|\
                "The Capacity"*|"Three triggers"*|"The purchase"*)
                    continue
                    ;;
            esac

            # Remove trailing colon
            subheading="$(echo "$subheading" | sed 's/:[[:space:]]*$//')"
            label="$(sanitize_label "$subheading" 50)"

            if [ -n "$label" ]; then
                node_id="Q${NODE_COUNTER}"
                NODE_IDS+=("$node_id")
                NODE_LABELS+=("$label")
                NODE_DEPTHS+=(2)
                EDGES_FROM+=("${NODE_IDS[$current_parent_idx]}")
                EDGES_TO+=("$node_id")
                NODE_COUNTER=$((NODE_COUNTER + 1))
            fi
        fi
    done < "$REPORT_FILE"
fi

echo "Nodes: $NODE_COUNTER | Edges: ${#EDGES_FROM[@]}" >&2

# ---------------------------------------------------------------------------
# Extract metadata from the report header
# ---------------------------------------------------------------------------

META_LINE="$(grep -m1 '^>' "$REPORT_FILE" 2>/dev/null || echo "")"
ORCHESTRATOR_MODEL=""
RESEARCHER_MODEL=""
GENERATED_DATE=""

if [ -n "$META_LINE" ]; then
    ORCHESTRATOR_MODEL="$(echo "$META_LINE" | grep -oE 'Orchestrator: [a-z]+' | sed 's/Orchestrator: //' || true)"
    RESEARCHER_MODEL="$(echo "$META_LINE" | grep -oE 'Researchers?: [a-z]+' | sed 's/Researchers\?: //' || true)"
    GENERATED_DATE="$(echo "$META_LINE" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' | head -1 || true)"
fi

# ---------------------------------------------------------------------------
# Generate Mermaid diagram (.mmd)
# ---------------------------------------------------------------------------

{
    echo '%%{ init: { "theme": "base", "themeVariables": { "primaryColor": "#4A90D9", "primaryTextColor": "#fff", "primaryBorderColor": "#2C6FB5", "lineColor": "#666", "secondaryColor": "#F5A623", "tertiaryColor": "#7ED321" } } }%%'
    echo "graph TD"
    echo ""

    # Emit node definitions with shapes based on depth
    for ((i = 0; i < NODE_COUNTER; i++)); do
        nid="${NODE_IDS[$i]}"
        label="${NODE_LABELS[$i]}"
        depth="${NODE_DEPTHS[$i]}"

        case $depth in
            0)
                # Root: stadium shape (rounded)
                echo "    ${nid}([\"${label}\"])"
                ;;
            1)
                # Sub-questions: rectangle
                echo "    ${nid}[\"${label}\"]"
                ;;
            *)
                # Deeper: rounded rectangle
                echo "    ${nid}(\"${label}\")"
                ;;
        esac
    done

    echo ""

    # Emit edges
    for ((i = 0; i < ${#EDGES_FROM[@]}; i++)); do
        echo "    ${EDGES_FROM[$i]} --> ${EDGES_TO[$i]}"
    done

    echo ""

    # Style classes
    echo "    classDef root fill:#2C6FB5,stroke:#1A4A7A,color:#fff,font-weight:bold,font-size:16px"
    echo "    classDef branch fill:#4A90D9,stroke:#2C6FB5,color:#fff,font-size:13px"
    echo "    classDef leaf fill:#7ED321,stroke:#5BA218,color:#fff,font-size:11px"

    # Collect node IDs by depth for class assignment
    root_nodes=""
    branch_nodes=""
    leaf_nodes=""
    for ((i = 0; i < NODE_COUNTER; i++)); do
        case ${NODE_DEPTHS[$i]} in
            0) root_nodes+="${NODE_IDS[$i]}," ;;
            1) branch_nodes+="${NODE_IDS[$i]}," ;;
            *) leaf_nodes+="${NODE_IDS[$i]}," ;;
        esac
    done

    [ -n "$root_nodes" ] && echo "    class ${root_nodes%,} root"
    [ -n "$branch_nodes" ] && echo "    class ${branch_nodes%,} branch"
    [ -n "$leaf_nodes" ] && echo "    class ${leaf_nodes%,} leaf"

} > "$MMD_FILE"

echo "Generated: $MMD_FILE" >&2

# ---------------------------------------------------------------------------
# Generate standalone HTML with Mermaid JS
# ---------------------------------------------------------------------------

# Build metadata HTML snippet
META_HTML=""
if [ -n "$GENERATED_DATE" ] || [ -n "$ORCHESTRATOR_MODEL" ]; then
    META_HTML="<div class=\"meta\">"
    [ -n "$GENERATED_DATE" ] && META_HTML+="<span>Date: ${GENERATED_DATE}</span>"
    [ -n "$ORCHESTRATOR_MODEL" ] && META_HTML+="<span>Orchestrator: ${ORCHESTRATOR_MODEL}</span>"
    [ -n "$RESEARCHER_MODEL" ] && META_HTML+="<span>Researchers: ${RESEARCHER_MODEL}</span>"
    META_HTML+="<span>Nodes: ${NODE_COUNTER}</span>"
    META_HTML+="</div>"
fi

# Use python3 to assemble HTML (reliable with multiline content and special chars)
python3 - "$MAIN_QUESTION" "$META_HTML" "$MMD_FILE" "$HTML_FILE" << 'PYEOF'
import html
import sys

title = sys.argv[1]
meta_html = sys.argv[2]
mmd_file = sys.argv[3]
html_file = sys.argv[4]

with open(mmd_file, "r") as f:
    mermaid_content = f.read()

escaped_title = html.escape(title)

html_content = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>{escaped_title} - Knowledge Graph</title>
<style>
    * {{ margin: 0; padding: 0; box-sizing: border-box; }}
    body {{
        font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
        background: #0d1117;
        color: #c9d1d9;
        min-height: 100vh;
        display: flex;
        flex-direction: column;
    }}
    header {{
        background: #161b22;
        border-bottom: 1px solid #30363d;
        padding: 1.5rem 2rem;
    }}
    header h1 {{
        font-size: 1.4rem;
        color: #f0f6fc;
        margin-bottom: 0.5rem;
    }}
    .meta {{
        display: flex;
        gap: 1.5rem;
        flex-wrap: wrap;
        font-size: 0.85rem;
        color: #8b949e;
    }}
    .meta span {{ display: inline-flex; align-items: center; gap: 0.3rem; }}
    .container {{
        flex: 1;
        display: flex;
        align-items: center;
        justify-content: center;
        padding: 2rem;
        overflow: auto;
    }}
    .mermaid {{
        background: #161b22;
        border: 1px solid #30363d;
        border-radius: 8px;
        padding: 2rem;
        max-width: 100%;
        overflow: auto;
    }}
    footer {{
        background: #161b22;
        border-top: 1px solid #30363d;
        padding: 0.8rem 2rem;
        text-align: center;
        font-size: 0.8rem;
        color: #484f58;
    }}
    footer a {{ color: #58a6ff; text-decoration: none; }}
    footer a:hover {{ text-decoration: underline; }}
</style>
</head>
<body>
<header>
    <h1>{escaped_title}</h1>
    {meta_html}
</header>
<div class="container">
    <div class="mermaid">
{mermaid_content}
    </div>
</div>
<footer>
    Generated by <a href="https://github.com/Cranot/deep-research">Deep Research</a> &mdash; graph.sh
</footer>
<script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"></script>
<script>
    mermaid.initialize({{
        startOnLoad: true,
        theme: 'dark',
        securityLevel: 'loose',
        flowchart: {{
            curve: 'basis',
            padding: 20,
            nodeSpacing: 40,
            rankSpacing: 60,
            useMaxWidth: true
        }}
    }});
</script>
</body>
</html>"""

with open(html_file, "w") as f:
    f.write(html_content)
PYEOF

echo "Generated: $HTML_FILE" >&2
echo "=== Done ===" >&2
echo "" >&2
echo "View the graph:" >&2
echo "  open $HTML_FILE" >&2
echo "" >&2
echo "Edit the Mermaid source:" >&2
echo "  $MMD_FILE" >&2

# Open if requested
if [ "$OPEN_AFTER" = true ]; then
    if command -v open &>/dev/null; then
        open "$HTML_FILE"
    elif command -v xdg-open &>/dev/null; then
        xdg-open "$HTML_FILE"
    else
        echo "Cannot auto-open: install 'open' or 'xdg-open'" >&2
    fi
fi
