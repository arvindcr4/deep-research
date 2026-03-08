#!/bin/bash
# Timeline Extractor - Extract temporal events from research reports
# https://github.com/Cranot/deep-research
#
# Parses dates, periods, and temporal references from markdown reports
# and builds a chronological timeline with event descriptions.
#
# Usage: ./timeline.sh [options] <report-file>

set -e

# Defaults
FORMAT="md"
FILTER="all"  # all, past, future

# Current date for past/future filtering
CURRENT_DATE=$(date '+%Y-%m-%d')
CURRENT_YEAR=$(date '+%Y')

show_help() {
    cat << 'EOF'
Timeline Extractor - Extract temporal events from research reports

USAGE:
    ./timeline.sh [options] <report-file>

OPTIONS:
    --format FORMAT     Output format: md (default), ascii, json, html
    --past              Show only past events (before today)
    --future            Show only future events (from today onward)
    -h, --help          Show this help

FORMATS:
    md      Formatted markdown timeline with headers and bullet points
    ascii   ASCII art timeline with box-drawing characters
    json    Machine-readable JSON array of events
    html    Standalone HTML page with styled timeline

EXAMPLES:
    # Default markdown output
    ./timeline.sh reports/2025-12-15-ai-agents/SYNTHESIS.md

    # ASCII art timeline
    ./timeline.sh --format ascii reports/learning-fast.md

    # Only future events as JSON
    ./timeline.sh --format json --future reports/tech-trends.md

    # Past events as HTML
    ./timeline.sh --format html --past reports/history.md

SUPPORTED TEMPORAL PATTERNS:
    - ISO dates:        2024-03-15, 2025/01/20
    - Written dates:    March 2024, January 15 2025, Dec 2023
    - Decades:          1990s, 2020s, the 1980s
    - Year references:  in 2024, since 2019, by 2030
    - Relative:         early 2020s, mid-2025, late 1990s
    - Periods:          2020-2025, from 2018 to 2023
    - Qualitative:      recently, historically, in the future

EOF
    exit 0
}

# ─── Argument Parsing ───────────────────────────────────────────────────────

REPORT_FILE=""

while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            ;;
        --format)
            FORMAT="$2"
            shift 2
            ;;
        --past)
            FILTER="past"
            shift
            ;;
        --future)
            FILTER="future"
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
    echo "Usage: ./timeline.sh [options] <report-file>" >&2
    echo "Run './timeline.sh --help' for more information." >&2
    exit 1
fi

if [ ! -f "$REPORT_FILE" ]; then
    echo "Error: File not found: $REPORT_FILE" >&2
    exit 1
fi

case "$FORMAT" in
    md|ascii|json|html) ;;
    *)
        echo "Error: Invalid format '$FORMAT'. Use: md, ascii, json, html" >&2
        exit 1
        ;;
esac

# ─── Temporal Extraction Engine ─────────────────────────────────────────────

# We extract events into a temp file as TSV: sort_key\tdate_display\tdescription
EVENTS_FILE=$(mktemp)
trap 'rm -f "$EVENTS_FILE"' EXIT

# Read report content
CONTENT=$(cat "$REPORT_FILE")

# Extract the report title (first markdown heading)
REPORT_TITLE=$(echo "$CONTENT" | grep -m1 '^#[^#]' | sed 's/^#\s*//' || echo "Research Report")

# ─── Utility: Clean markdown from a line to produce a plain-text description ─

clean_context() {
    local lineno="$1"
    echo "$CONTENT" \
        | sed -n "${lineno}p" \
        | sed 's/^[[:space:]#>|*\-]*//' \
        | sed 's/\*\*//g' \
        | sed 's/\*//g' \
        | sed 's/^[[:space:]]*//' \
        | sed 's/[[:space:]]*$//' \
        | head -c 200
}

# ─── Pattern: ISO dates (2024-03-15, 2025/01/20) ────────────────────────────

extract_iso_dates() {
    echo "$CONTENT" | grep -noE '[0-9]{4}[/\-][0-9]{2}[/\-][0-9]{2}' | while IFS=: read -r lineno match; do
        # Normalize to YYYY-MM-DD
        local sort_key
        sort_key=$(echo "$match" | tr '/' '-')
        local display="$sort_key"

        # Get surrounding context for description
        local context
        context=$(clean_context "$lineno")

        if [ -n "$context" ]; then
            printf '%s\t%s\t%s\n' "$sort_key" "$display" "$context"
        fi
    done
}

# ─── Pattern: Written months with year (March 2024, Jan 15 2025) ─────────

extract_written_dates() {
    local months="January|February|March|April|May|June|July|August|September|October|November|December"
    local months_short="Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec"

    # Full month + year: "March 2024", "January 15, 2025"
    echo "$CONTENT" | grep -noEi "(${months}|${months_short})[[:space:]]+([0-9]{1,2},?[[:space:]]+)?[0-9]{4}" | while IFS=: read -r lineno match; do
        local year month_name month_num day sort_key display

        year=$(echo "$match" | grep -oE '[0-9]{4}')
        month_name=$(echo "$match" | grep -oEi "(${months}|${months_short})" | head -1)
        day=$(echo "$match" | grep -oE '[[:space:]][0-9]{1,2}[, ]' | tr -d ' ,' || echo "")

        # Convert month name to number
        month_num=$(month_to_num "$month_name")

        if [ -z "$day" ]; then
            day="01"
            display="${month_name} ${year}"
        else
            day=$(printf '%02d' "$day")
            display="${month_name} ${day}, ${year}"
        fi

        sort_key="${year}-${month_num}-${day}"

        local context
        context=$(clean_context "$lineno")

        if [ -n "$context" ]; then
            printf '%s\t%s\t%s\n' "$sort_key" "$display" "$context"
        fi
    done
}

# ─── Pattern: Year references (in 2024, since 2019, by 2030) ────────────

extract_year_references() {
    echo "$CONTENT" | grep -noEi '(in|since|by|from|around|circa|during|before|after|until|as of|est\.?)[[:space:]]+[0-9]{4}[^0-9/\-]' | while IFS=: read -r lineno match; do
        local year sort_key display

        year=$(echo "$match" | grep -oE '[0-9]{4}')

        # Skip years that are clearly not dates (very small or very large)
        if [ "$year" -lt 1800 ] || [ "$year" -gt 2100 ]; then
            continue
        fi

        sort_key="${year}-06-15"
        display="$year"

        local context
        context=$(clean_context "$lineno")

        if [ -n "$context" ]; then
            printf '%s\t%s\t%s\n' "$sort_key" "$display" "$context"
        fi
    done
}

# ─── Pattern: Decades (1990s, 2020s, the 1980s) ─────────────────────────

extract_decades() {
    echo "$CONTENT" | grep -noEi '(the[[:space:]]+|early[[:space:]]+|mid-?[[:space:]]*|late[[:space:]]+)?[0-9]{4}s' | while IFS=: read -r lineno match; do
        local decade prefix sort_key display

        decade=$(echo "$match" | grep -oE '[0-9]{4}')
        prefix=$(echo "$match" | grep -oEi '(early|mid|late)' || echo "")

        # Skip non-date numbers (too small/large)
        if [ "$decade" -lt 1800 ] || [ "$decade" -gt 2100 ]; then
            continue
        fi

        case "$prefix" in
            early|Early) sort_key="${decade%%0}2-06-15"; display="Early ${decade}s" ;;
            mid|Mid)     sort_key="${decade%%0}5-06-15"; display="Mid-${decade}s" ;;
            late|Late)   sort_key="${decade%%0}8-06-15"; display="Late ${decade}s" ;;
            *)           sort_key="${decade}-06-15"; display="${decade}s" ;;
        esac

        local context
        context=$(clean_context "$lineno")

        if [ -n "$context" ]; then
            printf '%s\t%s\t%s\n' "$sort_key" "$display" "$context"
        fi
    done
}

# ─── Pattern: Bare years in context (standalone 2024 near keywords) ──────

extract_bare_years() {
    echo "$CONTENT" | grep -noEi '[^0-9/\-][0-9]{4}[^0-9s/\-]' | while IFS=: read -r lineno match; do
        local year sort_key display

        year=$(echo "$match" | grep -oE '[0-9]{4}')

        # Skip years that are clearly not dates
        if [ "$year" -lt 1900 ] || [ "$year" -gt 2100 ]; then
            continue
        fi

        # Check if the line has temporal context (not just a random number)
        local line
        line=$(echo "$CONTENT" | sed -n "${lineno}p")

        # Only include if the line has temporal/event-like keywords
        if echo "$line" | grep -qEi '(founded|created|launched|started|released|published|introduced|discovered|invented|established|built|developed|emerged|appeared|began|happened|occurred|announced|became|grew|reached|achieved|rose|fell|declined|surged|peaked)'; then
            sort_key="${year}-06-15"
            display="$year"

            local context
            context=$(clean_context "$lineno")

            if [ -n "$context" ]; then
                printf '%s\t%s\t%s\n' "$sort_key" "$display" "$context"
            fi
        fi
    done
}

# ─── Pattern: Qualitative temporal references ───────────────────────────

extract_qualitative() {
    # "recently", "historically", "in the future", "currently", "today"
    echo "$CONTENT" | grep -noEi '\b(recently|historically|in the future|currently|today|nowadays|in recent years|going forward|looking ahead|in the coming years|in the past|previously|formerly|traditionally)\b' | while IFS=: read -r lineno match; do
        local keyword sort_key display

        keyword=$(echo "$match" | tr '[:upper:]' '[:lower:]' | sed 's/^[[:space:]]*//' | sed 's/[[:space:]]*$//')

        case "$keyword" in
            recently|"in recent years")
                sort_key="${CURRENT_YEAR}-01-01"
                display="Recent"
                ;;
            historically|"in the past"|previously|formerly|traditionally)
                sort_key="1900-01-01"
                display="Historical"
                ;;
            "in the future"|"going forward"|"looking ahead"|"in the coming years")
                sort_key="2099-01-01"
                display="Future"
                ;;
            currently|today|nowadays)
                sort_key="${CURRENT_DATE}"
                display="Present"
                ;;
            *)
                continue
                ;;
        esac

        local context
        context=$(clean_context "$lineno")

        if [ -n "$context" ]; then
            printf '%s\t%s\t%s\n' "$sort_key" "$display" "$context"
        fi
    done
}

# ─── Pattern: Date ranges (2020-2025, from 2018 to 2023) ────────────────

extract_ranges() {
    # "2020-2025" or "from 2018 to 2023"
    echo "$CONTENT" | grep -noEi '(from[[:space:]]+)?[0-9]{4}[[:space:]]*(to|\-)[[:space:]]*[0-9]{4}' | while IFS=: read -r lineno match; do
        local year_start year_end sort_key display

        year_start=$(echo "$match" | grep -oE '[0-9]{4}' | head -1)
        year_end=$(echo "$match" | grep -oE '[0-9]{4}' | tail -1)

        # Validate: these should look like years, not random number ranges
        if [ "$year_start" -lt 1800 ] || [ "$year_start" -gt 2100 ]; then
            continue
        fi
        if [ "$year_end" -lt 1800 ] || [ "$year_end" -gt 2100 ]; then
            continue
        fi
        # End should be after start
        if [ "$year_end" -le "$year_start" ]; then
            continue
        fi

        sort_key="${year_start}-06-15"
        display="${year_start}--${year_end}"

        local context
        context=$(clean_context "$lineno")

        if [ -n "$context" ]; then
            printf '%s\t%s\t%s\n' "$sort_key" "$display" "$context"
        fi
    done
}

# ─── Utility: Month name to zero-padded number ──────────────────────────

month_to_num() {
    local name
    name=$(echo "$1" | tr '[:upper:]' '[:lower:]' | head -c 3)
    case "$name" in
        jan) echo "01" ;; feb) echo "02" ;; mar) echo "03" ;;
        apr) echo "04" ;; may) echo "05" ;; jun) echo "06" ;;
        jul) echo "07" ;; aug) echo "08" ;; sep) echo "09" ;;
        oct) echo "10" ;; nov) echo "11" ;; dec) echo "12" ;;
        *) echo "06" ;;  # default to mid-year if unknown
    esac
}

# Export functions for subshells
export -f month_to_num
export -f clean_context

# ─── Run All Extractors ─────────────────────────────────────────────────

extract_iso_dates       >> "$EVENTS_FILE"
extract_written_dates   >> "$EVENTS_FILE"
extract_year_references >> "$EVENTS_FILE"
extract_decades         >> "$EVENTS_FILE"
extract_bare_years      >> "$EVENTS_FILE"
extract_qualitative     >> "$EVENTS_FILE"
extract_ranges          >> "$EVENTS_FILE"

# ─── Deduplicate and Sort ───────────────────────────────────────────────

# Deduplicate by description (keep first occurrence of each unique description)
SORTED_FILE=$(mktemp)
trap 'rm -f "$EVENTS_FILE" "$SORTED_FILE"' EXIT

sort -t$'\t' -k1,1 "$EVENTS_FILE" | awk -F'\t' '!seen[$3]++' > "$SORTED_FILE"

# ─── Apply Time Filter ──────────────────────────────────────────────────

FILTERED_FILE=$(mktemp)
trap 'rm -f "$EVENTS_FILE" "$SORTED_FILE" "$FILTERED_FILE"' EXIT

if [ "$FILTER" = "past" ]; then
    awk -F'\t' -v today="$CURRENT_DATE" '$1 < today' "$SORTED_FILE" > "$FILTERED_FILE"
elif [ "$FILTER" = "future" ]; then
    awk -F'\t' -v today="$CURRENT_DATE" '$1 >= today' "$SORTED_FILE" > "$FILTERED_FILE"
else
    cp "$SORTED_FILE" "$FILTERED_FILE"
fi

# ─── Count Events ───────────────────────────────────────────────────────

EVENT_COUNT=$(wc -l < "$FILTERED_FILE" | tr -d ' ')

if [ "$EVENT_COUNT" -eq 0 ]; then
    echo "No temporal events found in: $REPORT_FILE" >&2
    case "$FORMAT" in
        json) echo "[]" ;;
        *)    echo "No timeline events extracted." ;;
    esac
    exit 0
fi

# ─── Output: Markdown ───────────────────────────────────────────────────

output_md() {
    echo "# Timeline: ${REPORT_TITLE}"
    echo ""
    echo "> Extracted from \`$(basename "$REPORT_FILE")\` | ${EVENT_COUNT} events | Filter: ${FILTER}"
    echo ""
    echo "---"
    echo ""

    local prev_year=""

    while IFS=$'\t' read -r sort_key display description; do
        local year
        year=$(echo "$sort_key" | cut -d'-' -f1)

        # Group by year with headers
        if [ "$year" != "$prev_year" ]; then
            if [ -n "$prev_year" ]; then
                echo ""
            fi
            echo "## ${year}"
            echo ""
            prev_year="$year"
        fi

        echo "- **${display}**: ${description}"
    done < "$FILTERED_FILE"

    echo ""
    echo "---"
    echo "*Generated by timeline.sh on $(date '+%Y-%m-%d %H:%M')*"
}

# ─── Output: ASCII Art ──────────────────────────────────────────────────

output_ascii() {
    local width=72

    echo ""
    echo "  TIMELINE: ${REPORT_TITLE}"
    echo "  $(printf '%0.s=' $(seq 1 $width))"
    echo "  ${EVENT_COUNT} events | Filter: ${FILTER}"
    echo "  $(printf '%0.s-' $(seq 1 $width))"
    echo ""

    local prev_year=""
    local idx=0

    while IFS=$'\t' read -r sort_key display description; do
        local year
        year=$(echo "$sort_key" | cut -d'-' -f1)

        # Year marker
        if [ "$year" != "$prev_year" ]; then
            if [ -n "$prev_year" ]; then
                echo "  |"
            fi
            echo "  |"
            echo "  +===[ ${year} ]==="
            prev_year="$year"
        fi

        # Truncate description to fit
        local max_desc=$((width - 20))
        local short_desc
        short_desc=$(echo "$description" | head -c "$max_desc")
        if [ ${#description} -gt "$max_desc" ]; then
            short_desc="${short_desc}..."
        fi

        echo "  |"
        echo "  +-- [${display}]"
        echo "  |     ${short_desc}"

        idx=$((idx + 1))
    done < "$FILTERED_FILE"

    echo "  |"
    echo "  +===[ END ]==="
    echo ""
    echo "  Generated by timeline.sh on $(date '+%Y-%m-%d %H:%M')"
    echo ""
}

# ─── Output: JSON ───────────────────────────────────────────────────────

output_json() {
    echo "{"
    echo "  \"title\": \"Timeline: $(echo "$REPORT_TITLE" | sed 's/"/\\"/g')\","
    echo "  \"source\": \"$(basename "$REPORT_FILE" | sed 's/"/\\"/g')\","
    echo "  \"generated\": \"$(date '+%Y-%m-%dT%H:%M:%S')\","
    echo "  \"filter\": \"${FILTER}\","
    echo "  \"event_count\": ${EVENT_COUNT},"
    echo "  \"events\": ["

    local first=true

    while IFS=$'\t' read -r sort_key display description; do
        if [ "$first" = true ]; then
            first=false
        else
            echo ","
        fi

        # Escape JSON special characters in description
        local escaped_desc
        escaped_desc=$(echo "$description" | sed 's/\\/\\\\/g' | sed 's/"/\\"/g' | sed 's/\t/ /g' | tr '\n' ' ')

        printf '    {\n'
        printf '      "sort_key": "%s",\n' "$sort_key"
        printf '      "date_display": "%s",\n' "$display"
        printf '      "description": "%s"\n' "$escaped_desc"
        printf '    }'
    done < "$FILTERED_FILE"

    echo ""
    echo "  ]"
    echo "}"
}

# ─── Output: HTML ───────────────────────────────────────────────────────

output_html() {
    cat << HTMLHEAD
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Timeline: ${REPORT_TITLE}</title>
<style>
  * { margin: 0; padding: 0; box-sizing: border-box; }
  body {
    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
    background: #0d1117; color: #c9d1d9; padding: 2rem;
    max-width: 800px; margin: 0 auto;
  }
  h1 { color: #58a6ff; margin-bottom: 0.5rem; font-size: 1.5rem; }
  .meta { color: #8b949e; font-size: 0.85rem; margin-bottom: 2rem; }
  .timeline { position: relative; padding-left: 2rem; }
  .timeline::before {
    content: ''; position: absolute; left: 8px; top: 0; bottom: 0;
    width: 2px; background: #30363d;
  }
  .year-marker {
    position: relative; margin: 1.5rem 0 0.75rem 0;
    font-size: 1.2rem; font-weight: 700; color: #58a6ff;
  }
  .year-marker::before {
    content: ''; position: absolute; left: -1.65rem; top: 50%;
    transform: translateY(-50%); width: 12px; height: 12px;
    background: #58a6ff; border-radius: 50%;
  }
  .event {
    position: relative; margin: 0.75rem 0; padding: 0.75rem 1rem;
    background: #161b22; border: 1px solid #30363d; border-radius: 6px;
  }
  .event::before {
    content: ''; position: absolute; left: -1.35rem; top: 1rem;
    width: 6px; height: 6px; background: #8b949e; border-radius: 50%;
  }
  .event-date { color: #7ee787; font-weight: 600; font-size: 0.85rem; }
  .event-desc { margin-top: 0.25rem; line-height: 1.5; font-size: 0.9rem; }
  footer { margin-top: 2rem; color: #484f58; font-size: 0.8rem; text-align: center; }
</style>
</head>
<body>
<h1>Timeline: ${REPORT_TITLE}</h1>
<p class="meta">${EVENT_COUNT} events from $(basename "$REPORT_FILE") | Filter: ${FILTER}</p>
<div class="timeline">
HTMLHEAD

    local prev_year=""

    while IFS=$'\t' read -r sort_key display description; do
        local year
        year=$(echo "$sort_key" | cut -d'-' -f1)

        if [ "$year" != "$prev_year" ]; then
            echo "  <div class=\"year-marker\">${year}</div>"
            prev_year="$year"
        fi

        # Escape HTML
        local escaped_desc
        escaped_desc=$(echo "$description" | sed 's/&/\&amp;/g' | sed 's/</\&lt;/g' | sed 's/>/\&gt;/g')

        echo "  <div class=\"event\">"
        echo "    <div class=\"event-date\">${display}</div>"
        echo "    <div class=\"event-desc\">${escaped_desc}</div>"
        echo "  </div>"
    done < "$FILTERED_FILE"

    cat << HTMLFOOT
</div>
<footer>Generated by timeline.sh on $(date '+%Y-%m-%d %H:%M')</footer>
</body>
</html>
HTMLFOOT
}

# ─── Dispatch Output ────────────────────────────────────────────────────

case "$FORMAT" in
    md)   output_md   ;;
    ascii) output_ascii ;;
    json) output_json  ;;
    html) output_html  ;;
esac
