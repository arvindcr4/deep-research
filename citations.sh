#!/bin/bash
# citations.sh - Post-process a deep-research report to extract and categorize references
#
# Extracts all URLs and references from a SYNTHESIS.md report, categorizes them
# (academic, news, blog, official), and generates a formatted bibliography.
#
# Usage:
#   ./citations.sh <report-path> [--append]
#
# Arguments:
#   report-path   Path to SYNTHESIS.md or any markdown report file
#   --append      Append bibliography to the report instead of saving as CITATIONS.md
#
# Examples:
#   ./citations.sh reports/2025-12-15-what-makes-great-software-architecture/SYNTHESIS.md
#   ./citations.sh reports/2025-12-15-what-makes-great-software-architecture/SYNTHESIS.md --append
#   ./citations.sh examples/software-architecture.md

set -euo pipefail

# --- Configuration -----------------------------------------------------------

# Domain patterns for categorization
readonly ACADEMIC_DOMAINS="arxiv.org|scholar.google|doi.org|pubmed|ncbi.nlm.nih.gov|jstor.org|ssrn.com|semanticscholar.org|acm.org|ieee.org|nature.com|science.org|sciencedirect.com|springer.com|wiley.com|researchgate.net|biorxiv.org|medrxiv.org|plos.org|frontiersin.org|nih.gov|pnas.org|cell.com|oup.com|cambridge.org|tandfonline.com|elsevier.com|huggingface.co/papers"

readonly NEWS_DOMAINS="nytimes.com|washingtonpost.com|theguardian.com|bbc.com|bbc.co.uk|reuters.com|apnews.com|cnbc.com|bloomberg.com|wsj.com|ft.com|economist.com|arstechnica.com|techcrunch.com|theverge.com|wired.com|cnn.com|nbcnews.com|abcnews.go.com|news.ycombinator.com|venturebeat.com|zdnet.com|engadget.com|mashable.com"

readonly OFFICIAL_DOMAINS="github.com|docs\.|documentation\.|developer\.|developers\.|cloud.google.com|aws.amazon.com|azure.microsoft.com|learn.microsoft.com|developer.apple.com|wikipedia.org|w3.org|ietf.org|rfc-editor.org|python.org|nodejs.org|rust-lang.org|golang.org|go.dev|kotlinlang.org|typescriptlang.org|react.dev|vuejs.org|angular.dev|openai.com|anthropic.com|deepmind.com|huggingface.co|pytorch.org|tensorflow.org"

readonly BLOG_DOMAINS="medium.com|dev.to|hashnode.com|substack.com|wordpress.com|blogger.com|ghost.io|blog\.|/blog/|martinfowler.com|paulgraham.com|joelonsoftware.com|simonwillison.net|danluu.com|overreacted.io|kentcdodds.com|jvns.ca|rachelbythebay.com|brandur.org|tonsky.me"

# --- Functions ----------------------------------------------------------------

show_help() {
    cat << 'EOF'
citations.sh - Extract and categorize references from deep-research reports

USAGE:
    ./citations.sh <report-path> [--append]

ARGUMENTS:
    report-path   Path to SYNTHESIS.md or any markdown report file
    --append      Append bibliography to the report instead of saving as CITATIONS.md

EXAMPLES:
    # Generate CITATIONS.md alongside the report
    ./citations.sh reports/2025-12-15-my-research/SYNTHESIS.md

    # Append references section directly to the report
    ./citations.sh reports/2025-12-15-my-research/SYNTHESIS.md --append

    # Process an example report
    ./citations.sh examples/software-architecture.md

OUTPUT:
    Without --append: Creates CITATIONS.md in the same directory as the report
    With --append:    Appends a References section to the report file

EOF
    exit 0
}

# Extract all URLs from a markdown file.
# Handles: inline links [text](url), bare URLs, angle-bracket URLs, and
# reference-style links [text]: url
extract_urls() {
    local file="$1"
    {
        # Inline markdown links: [text](url)
        grep -oE '\[([^]]*)\]\((https?://[^)]+)\)' "$file" 2>/dev/null | \
            sed -E 's/\[([^]]*)\]\((https?:\/\/[^)]+)\)/\2/' || true

        # Reference-style links: [text]: url
        grep -oE '^\[([^]]*)\]:\s*(https?://\S+)' "$file" 2>/dev/null | \
            sed -E 's/^\[([^]]*)\]:\s*//' || true

        # Bare URLs (not inside parentheses or angle brackets)
        grep -oE '(^|[[:space:]])https?://[^[:space:])<>"]+' "$file" 2>/dev/null | \
            sed -E 's/^[[:space:]]+//' || true

        # Angle-bracket URLs: <url>
        grep -oE '<(https?://[^>]+)>' "$file" 2>/dev/null | \
            sed -E 's/^<|>$//g' || true
    } | sort -u
}

# Extract markdown link texts paired with their URLs: "text|url"
extract_link_texts() {
    local file="$1"
    grep -oE '\[([^]]*)\]\((https?://[^)]+)\)' "$file" 2>/dev/null | \
        sed -E 's/\[([^]]*)\]\((https?:\/\/[^)]+)\)/\1|\2/' || true
}

# Extract textual references that are not hyperlinked.
# Looks for patterns like "According to X", "X et al.", "X (YYYY)", book titles, etc.
extract_textual_references() {
    local file="$1"
    {
        # Author et al. patterns: "Smith et al. (2023)" or "Smith et al., 2023"
        grep -oE '[A-Z][a-z]+(\s+(and|&)\s+[A-Z][a-z]+)?\s+et\s+al\.?\s*[,(]?\s*[0-9]{4}[)]?' "$file" 2>/dev/null || true

        # Parenthetical year citations: "(Author, 2023)" or "(Author 2023)"
        grep -oE '\([A-Z][a-z]+([,]?\s+[0-9]{4})\)' "$file" 2>/dev/null | \
            sed 's/^(//;s/)$//' || true

        # "According to X" patterns
        grep -oE 'according to [A-Z][A-Za-z ]+(\([0-9]{4}\))?' "$file" 2>/dev/null | \
            sed 's/^according to //' || true

        # Book/paper titles in quotes that look like citations (must contain
        # words typical of publications, not just quoted example text)
        grep -oE '"[A-Z][^"]{10,80}"' "$file" 2>/dev/null | \
            grep -iE '(study|research|theory|analysis|review|journal|paper|book|report|survey|framework|introduction|principles|handbook|guide to|foundations)' || true
    } | sort -u
}

# Categorize a URL into: academic, news, blog, official, or other.
categorize_url() {
    local url="$1"
    local domain
    domain=$(echo "$url" | sed -E 's|https?://([^/]+).*|\1|' | sed 's/^www\.//')

    if echo "$url" | grep -qiE "$ACADEMIC_DOMAINS"; then
        echo "academic"
    elif echo "$url" | grep -qiE "$NEWS_DOMAINS"; then
        echo "news"
    elif echo "$url" | grep -qiE "$OFFICIAL_DOMAINS"; then
        echo "official"
    elif echo "$url" | grep -qiE "$BLOG_DOMAINS"; then
        echo "blog"
    else
        # Heuristic: check path segments for blog-like patterns
        if echo "$url" | grep -qiE '/blog/|/posts?/|/articles?/'; then
            echo "blog"
        elif echo "$url" | grep -qiE '/docs?/|/reference/|/api/|/guide/'; then
            echo "official"
        elif echo "$url" | grep -qiE '/paper/|/abs/|/pdf/|10\.[0-9]+/'; then
            echo "academic"
        elif echo "$url" | grep -qiE '/news/|/press/|/announce'; then
            echo "news"
        else
            echo "other"
        fi
    fi
}

# Get a display title for a URL.
# Uses the markdown link text if available, otherwise derives from the URL path.
get_url_title() {
    local url="$1"
    local link_texts="$2"
    local title

    # Check if we have a link text for this URL
    title=$(echo "$link_texts" | grep "|${url}$" | head -1 | cut -d'|' -f1)
    if [ -n "$title" ]; then
        echo "$title"
        return
    fi

    # Derive title from URL path
    local path domain_name
    path=$(echo "$url" | sed -E 's|https?://[^/]+||' | sed 's|/$||')
    domain_name=$(echo "$url" | sed -E 's|https?://([^/]+).*|\1|' | sed 's/^www\.//')

    if [ -z "$path" ] || [ "$path" = "/" ]; then
        # Use domain as title
        echo "$domain_name"
    else
        # Special handling for known academic URL patterns
        if echo "$domain_name" | grep -q "arxiv.org"; then
            local arxiv_id
            arxiv_id=$(echo "$path" | grep -oE '[0-9]+\.[0-9]+' | tail -1)
            echo "arXiv:${arxiv_id:-paper}"
            return
        fi
        if echo "$domain_name" | grep -q "doi.org"; then
            echo "DOI: $(echo "$path" | sed 's|^/||')"
            return
        fi
        if echo "$url" | grep -q "huggingface.co/papers"; then
            local hf_id
            hf_id=$(echo "$path" | grep -oE '[0-9]+\.[0-9]+' | tail -1)
            echo "HuggingFace Paper: ${hf_id:-paper}"
            return
        fi
        # Use last meaningful path segment, convert to title case
        echo "$path" | sed 's|.*/||' | sed 's/[-_]/ /g' | sed 's/\.[^.]*$//' | \
            awk '{for(i=1;i<=NF;i++) $i=toupper(substr($i,1,1)) tolower(substr($i,2)); print}'
    fi
}

# Format a single citation entry.
format_citation() {
    local index="$1"
    local url="$2"
    local title="$3"
    local category="$4"

    local category_label
    case "$category" in
        academic)  category_label="Academic" ;;
        news)      category_label="News" ;;
        blog)      category_label="Blog" ;;
        official)  category_label="Official/Documentation" ;;
        *)         category_label="General" ;;
    esac

    local domain
    domain=$(echo "$url" | sed -E 's|https?://([^/]+).*|\1|' | sed 's/^www\.//')

    printf "[%d] %s. *%s*. <%s>\n" "$index" "$title" "$domain" "$url"
}

# Generate the complete bibliography output.
generate_bibliography() {
    local report_file="$1"

    local urls link_texts textual_refs
    urls=$(extract_urls "$report_file")
    link_texts=$(extract_link_texts "$report_file")
    textual_refs=$(extract_textual_references "$report_file")

    # Count URLs by category
    local academic_urls="" news_urls="" blog_urls="" official_urls="" other_urls=""
    local academic_count=0 news_count=0 blog_count=0 official_count=0 other_count=0

    if [ -n "$urls" ]; then
        while IFS= read -r url; do
            [ -z "$url" ] && continue
            local category
            category=$(categorize_url "$url")
            case "$category" in
                academic)
                    academic_urls="${academic_urls}${url}"$'\n'
                    academic_count=$((academic_count + 1))
                    ;;
                news)
                    news_urls="${news_urls}${url}"$'\n'
                    news_count=$((news_count + 1))
                    ;;
                blog)
                    blog_urls="${blog_urls}${url}"$'\n'
                    blog_count=$((blog_count + 1))
                    ;;
                official)
                    official_urls="${official_urls}${url}"$'\n'
                    official_count=$((official_count + 1))
                    ;;
                *)
                    other_urls="${other_urls}${url}"$'\n'
                    other_count=$((other_count + 1))
                    ;;
            esac
        done <<< "$urls"
    fi

    local total_urls=$((academic_count + news_count + blog_count + official_count + other_count))
    local textual_count=0
    if [ -n "$textual_refs" ]; then
        textual_count=$(echo "$textual_refs" | wc -l | tr -d ' ')
    fi

    # --- Output ---------------------------------------------------------------

    echo "# References & Citations"
    echo ""
    echo "> Extracted from: \`$(basename "$report_file")\`"
    echo "> Generated: $(date '+%Y-%m-%d %H:%M')"
    echo ""
    echo "---"
    echo ""

    # Summary
    echo "## Summary"
    echo ""
    echo "| Category | Count |"
    echo "|----------|------:|"
    echo "| Academic / Research | $academic_count |"
    echo "| News / Media | $news_count |"
    echo "| Blog / Opinion | $blog_count |"
    echo "| Official / Documentation | $official_count |"
    echo "| Other | $other_count |"
    echo "| **Total URLs** | **$total_urls** |"
    echo "| Textual References (non-linked) | $textual_count |"
    echo ""
    echo "---"
    echo ""

    local index=1

    # Academic
    if [ "$academic_count" -gt 0 ]; then
        echo "## Academic & Research Sources"
        echo ""
        while IFS= read -r url; do
            [ -z "$url" ] && continue
            local title
            title=$(get_url_title "$url" "$link_texts")
            format_citation "$index" "$url" "$title" "academic"
            echo ""
            index=$((index + 1))
        done <<< "$academic_urls"
        echo "---"
        echo ""
    fi

    # News
    if [ "$news_count" -gt 0 ]; then
        echo "## News & Media Sources"
        echo ""
        while IFS= read -r url; do
            [ -z "$url" ] && continue
            local title
            title=$(get_url_title "$url" "$link_texts")
            format_citation "$index" "$url" "$title" "news"
            echo ""
            index=$((index + 1))
        done <<< "$news_urls"
        echo "---"
        echo ""
    fi

    # Official
    if [ "$official_count" -gt 0 ]; then
        echo "## Official & Documentation Sources"
        echo ""
        while IFS= read -r url; do
            [ -z "$url" ] && continue
            local title
            title=$(get_url_title "$url" "$link_texts")
            format_citation "$index" "$url" "$title" "official"
            echo ""
            index=$((index + 1))
        done <<< "$official_urls"
        echo "---"
        echo ""
    fi

    # Blog
    if [ "$blog_count" -gt 0 ]; then
        echo "## Blog & Opinion Sources"
        echo ""
        while IFS= read -r url; do
            [ -z "$url" ] && continue
            local title
            title=$(get_url_title "$url" "$link_texts")
            format_citation "$index" "$url" "$title" "blog"
            echo ""
            index=$((index + 1))
        done <<< "$blog_urls"
        echo "---"
        echo ""
    fi

    # Other
    if [ "$other_count" -gt 0 ]; then
        echo "## Other Sources"
        echo ""
        while IFS= read -r url; do
            [ -z "$url" ] && continue
            local title
            title=$(get_url_title "$url" "$link_texts")
            format_citation "$index" "$url" "$title" "other"
            echo ""
            index=$((index + 1))
        done <<< "$other_urls"
        echo "---"
        echo ""
    fi

    # Textual references
    if [ "$textual_count" -gt 0 ]; then
        echo "## Textual References (Non-linked)"
        echo ""
        echo "The following references were mentioned in the text but not linked:"
        echo ""
        while IFS= read -r ref; do
            [ -z "$ref" ] && continue
            echo "- $ref"
        done <<< "$textual_refs"
        echo ""
        echo "---"
        echo ""
    fi

    # No references found
    if [ "$total_urls" -eq 0 ] && [ "$textual_count" -eq 0 ]; then
        echo "## No References Found"
        echo ""
        echo "No URLs or textual citations were detected in this report."
        echo "This may indicate the report was generated without web search enabled."
        echo ""
    fi
}

# --- Main ---------------------------------------------------------------------

REPORT_FILE=""
APPEND_MODE=false

while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            ;;
        --append)
            APPEND_MODE=true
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
    echo "Usage: ./citations.sh <report-path> [--append]" >&2
    echo "Run ./citations.sh --help for details." >&2
    exit 1
fi

if [ ! -f "$REPORT_FILE" ]; then
    echo "Error: File not found: $REPORT_FILE" >&2
    exit 1
fi

REPORT_DIR=$(dirname "$REPORT_FILE")

if [ "$APPEND_MODE" = true ]; then
    echo "Extracting citations from: $REPORT_FILE" >&2
    echo "" >> "$REPORT_FILE"
    echo "---" >> "$REPORT_FILE"
    echo "" >> "$REPORT_FILE"
    generate_bibliography "$REPORT_FILE" >> "$REPORT_FILE"
    echo "=== References appended to $REPORT_FILE ===" >&2
else
    OUTPUT_FILE="${REPORT_DIR}/CITATIONS.md"
    echo "Extracting citations from: $REPORT_FILE" >&2
    generate_bibliography "$REPORT_FILE" > "$OUTPUT_FILE"
    echo "=== Citations saved to $OUTPUT_FILE ===" >&2
fi
