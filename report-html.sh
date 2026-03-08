#!/bin/bash
# report-html.sh - Convert SYNTHESIS.md to a standalone HTML file
# Usage: ./report-html.sh [input.md] [output.html]
#
# Converts markdown reports into beautiful, dark-themed, standalone HTML
# with table of contents, syntax highlighting, and print-friendly CSS.
# No external dependencies required.

set -e

# --- Argument Parsing ---
INPUT="${1:-}"
OUTPUT="${2:-}"

if [ -z "$INPUT" ]; then
    # Try to find the most recent SYNTHESIS.md
    INPUT=$(find reports -name "SYNTHESIS.md" -type f 2>/dev/null | sort -r | head -1)
    if [ -z "$INPUT" ]; then
        echo "Usage: ./report-html.sh [input.md] [output.html]" >&2
        echo "  No input file specified and no SYNTHESIS.md found in reports/" >&2
        exit 1
    fi
    echo "Auto-detected: $INPUT" >&2
fi

if [ ! -f "$INPUT" ]; then
    echo "Error: File not found: $INPUT" >&2
    exit 1
fi

if [ -z "$OUTPUT" ]; then
    OUTPUT="${INPUT%.md}.html"
fi

# --- Markdown to HTML Conversion via awk ---
awk '
BEGIN {
    in_code = 0
    code_lang = ""
    in_table = 0
    in_list = 0
    list_type = ""
    in_blockquote = 0
    toc_count = 0
    body_count = 0

    # Print HTML header with embedded CSS
    print "<!DOCTYPE html>"
    print "<html lang=\"en\">"
    print "<head>"
    print "<meta charset=\"UTF-8\">"
    print "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\">"
    print "<title>Research Report</title>"
    print "<style>"
    print ":root {"
    print "  --bg-primary: #0d1117;"
    print "  --bg-secondary: #161b22;"
    print "  --bg-tertiary: #21262d;"
    print "  --text-primary: #e6edf3;"
    print "  --text-secondary: #8b949e;"
    print "  --text-link: #58a6ff;"
    print "  --border-color: #30363d;"
    print "  --accent: #58a6ff;"
    print "  --accent-emphasis: #1f6feb;"
    print "  --success: #3fb950;"
    print "  --warning: #d29922;"
    print "  --danger: #f85149;"
    print "  --code-bg: #161b22;"
    print "  --code-border: #30363d;"
    print "  --blockquote-border: #3fb950;"
    print "  --table-border: #30363d;"
    print "  --table-row-alt: #161b22;"
    print "  --toc-bg: #161b22;"
    print "  --shadow: 0 2px 8px rgba(0, 0, 0, 0.3);"
    print "}"
    print ""
    print "*, *::before, *::after { box-sizing: border-box; }"
    print ""
    print "html {"
    print "  scroll-behavior: smooth;"
    print "  font-size: 16px;"
    print "}"
    print ""
    print "body {"
    print "  font-family: -apple-system, BlinkMacSystemFont, \"Segoe UI\", \"Noto Sans\", Helvetica, Arial, sans-serif;"
    print "  line-height: 1.7;"
    print "  color: var(--text-primary);"
    print "  background: var(--bg-primary);"
    print "  margin: 0;"
    print "  padding: 0;"
    print "}"
    print ""
    print ".container {"
    print "  max-width: 52rem;"
    print "  margin: 0 auto;"
    print "  padding: 2rem 1.5rem 4rem;"
    print "}"
    print ""
    print "/* --- Typography --- */"
    print "h1, h2, h3, h4, h5, h6 {"
    print "  color: var(--text-primary);"
    print "  font-weight: 600;"
    print "  line-height: 1.3;"
    print "  margin-top: 2rem;"
    print "  margin-bottom: 1rem;"
    print "  padding-bottom: 0.3rem;"
    print "}"
    print ""
    print "h1 {"
    print "  font-size: 2rem;"
    print "  border-bottom: 2px solid var(--accent);"
    print "  padding-bottom: 0.5rem;"
    print "  margin-top: 0;"
    print "}"
    print ""
    print "h2 {"
    print "  font-size: 1.5rem;"
    print "  border-bottom: 1px solid var(--border-color);"
    print "}"
    print ""
    print "h3 { font-size: 1.25rem; }"
    print "h4 { font-size: 1.1rem; color: var(--text-secondary); }"
    print ""
    print "p { margin: 0.5rem 0 1rem; }"
    print ""
    print "a {"
    print "  color: var(--text-link);"
    print "  text-decoration: none;"
    print "}"
    print "a:hover { text-decoration: underline; }"
    print ""
    print "strong { color: var(--text-primary); font-weight: 600; }"
    print ""
    print "hr {"
    print "  border: none;"
    print "  border-top: 1px solid var(--border-color);"
    print "  margin: 2rem 0;"
    print "}"
    print ""
    print "/* --- Table of Contents --- */"
    print ".toc {"
    print "  background: var(--toc-bg);"
    print "  border: 1px solid var(--border-color);"
    print "  border-radius: 8px;"
    print "  padding: 1.25rem 1.5rem;"
    print "  margin: 1.5rem 0 2rem;"
    print "  box-shadow: var(--shadow);"
    print "}"
    print ".toc h2 {"
    print "  font-size: 1rem;"
    print "  text-transform: uppercase;"
    print "  letter-spacing: 0.05em;"
    print "  color: var(--text-secondary);"
    print "  border-bottom: none;"
    print "  margin-top: 0;"
    print "  margin-bottom: 0.75rem;"
    print "  padding-bottom: 0;"
    print "}"
    print ".toc ul {"
    print "  list-style: none;"
    print "  padding: 0;"
    print "  margin: 0;"
    print "}"
    print ".toc li {"
    print "  padding: 0.15rem 0;"
    print "}"
    print ".toc li.toc-h2 { padding-left: 0; }"
    print ".toc li.toc-h3 { padding-left: 1.25rem; font-size: 0.92em; }"
    print ".toc li.toc-h4 { padding-left: 2.5rem; font-size: 0.85em; }"
    print ".toc a {"
    print "  color: var(--text-secondary);"
    print "  transition: color 0.15s;"
    print "}"
    print ".toc a:hover {"
    print "  color: var(--accent);"
    print "  text-decoration: none;"
    print "}"
    print ""
    print "/* --- Code Blocks --- */"
    print "pre {"
    print "  background: var(--code-bg);"
    print "  border: 1px solid var(--code-border);"
    print "  border-radius: 6px;"
    print "  padding: 1rem 1.25rem;"
    print "  overflow-x: auto;"
    print "  font-size: 0.875rem;"
    print "  line-height: 1.5;"
    print "  margin: 1rem 0;"
    print "}"
    print ""
    print "code {"
    print "  font-family: \"SF Mono\", \"Fira Code\", \"Fira Mono\", Menlo, Consolas, monospace;"
    print "  font-size: 0.875em;"
    print "}"
    print ""
    print "p code, li code, td code {"
    print "  background: var(--bg-tertiary);"
    print "  border: 1px solid var(--code-border);"
    print "  border-radius: 4px;"
    print "  padding: 0.15em 0.4em;"
    print "  font-size: 0.85em;"
    print "}"
    print ""
    print "pre code {"
    print "  background: none;"
    print "  border: none;"
    print "  padding: 0;"
    print "  font-size: inherit;"
    print "}"
    print ""
    print "/* Syntax highlighting (lightweight) */"
    print ".kw { color: #ff7b72; }         /* keywords */"
    print ".str { color: #a5d6ff; }        /* strings */"
    print ".cm { color: #8b949e; font-style: italic; } /* comments */"
    print ".fn { color: #d2a8ff; }         /* functions */"
    print ".num { color: #79c0ff; }        /* numbers */"
    print ".op { color: #ff7b72; }         /* operators */"
    print ""
    print "/* --- Blockquotes --- */"
    print "blockquote {"
    print "  border-left: 3px solid var(--blockquote-border);"
    print "  margin: 1rem 0;"
    print "  padding: 0.5rem 1rem;"
    print "  color: var(--text-secondary);"
    print "  background: rgba(63, 185, 80, 0.05);"
    print "  border-radius: 0 6px 6px 0;"
    print "}"
    print "blockquote p { margin: 0.25rem 0; }"
    print ""
    print "/* --- Lists --- */"
    print "ul, ol {"
    print "  padding-left: 1.75rem;"
    print "  margin: 0.5rem 0 1rem;"
    print "}"
    print "li {"
    print "  margin: 0.25rem 0;"
    print "}"
    print "li > ul, li > ol {"
    print "  margin: 0.15rem 0 0.15rem;"
    print "}"
    print ""
    print "/* --- Tables --- */"
    print "table {"
    print "  width: 100%;"
    print "  border-collapse: collapse;"
    print "  margin: 1rem 0;"
    print "  font-size: 0.92rem;"
    print "}"
    print "th, td {"
    print "  border: 1px solid var(--table-border);"
    print "  padding: 0.6rem 0.8rem;"
    print "  text-align: left;"
    print "}"
    print "th {"
    print "  background: var(--bg-tertiary);"
    print "  font-weight: 600;"
    print "  color: var(--text-primary);"
    print "}"
    print "tr:nth-child(even) { background: var(--table-row-alt); }"
    print ""
    print "/* --- Responsive --- */"
    print "@media (max-width: 768px) {"
    print "  .container { padding: 1rem; }"
    print "  h1 { font-size: 1.5rem; }"
    print "  h2 { font-size: 1.25rem; }"
    print "  pre { font-size: 0.8rem; padding: 0.75rem; }"
    print "  table { font-size: 0.82rem; }"
    print "  th, td { padding: 0.4rem 0.5rem; }"
    print "}"
    print ""
    print "@media (max-width: 480px) {"
    print "  .container { padding: 0.75rem; }"
    print "  .toc { padding: 1rem; }"
    print "  pre { border-radius: 0; margin-left: -0.75rem; margin-right: -0.75rem; }"
    print "}"
    print ""
    print "/* --- Print --- */"
    print "@media print {"
    print "  :root {"
    print "    --bg-primary: #fff;"
    print "    --bg-secondary: #f6f8fa;"
    print "    --bg-tertiary: #f0f2f5;"
    print "    --text-primary: #1f2328;"
    print "    --text-secondary: #656d76;"
    print "    --text-link: #0969da;"
    print "    --border-color: #d0d7de;"
    print "    --code-bg: #f6f8fa;"
    print "    --code-border: #d0d7de;"
    print "    --blockquote-border: #1a7f37;"
    print "    --table-border: #d0d7de;"
    print "    --table-row-alt: #f6f8fa;"
    print "    --toc-bg: #f6f8fa;"
    print "    --accent: #0969da;"
    print "    --shadow: none;"
    print "  }"
    print "  body {"
    print "    font-size: 11pt;"
    print "    line-height: 1.5;"
    print "  }"
    print "  .container {"
    print "    max-width: 100%;"
    print "    padding: 0;"
    print "  }"
    print "  pre {"
    print "    white-space: pre-wrap;"
    print "    word-wrap: break-word;"
    print "  }"
    print "  h1, h2, h3, h4 { break-after: avoid; }"
    print "  table, pre, blockquote { break-inside: avoid; }"
    print "  .toc { break-inside: avoid; }"
    print "  a[href]::after { content: none; }"
    print "}"
    print ""
    print "/* --- Back to top --- */"
    print ".back-to-top {"
    print "  position: fixed;"
    print "  bottom: 2rem;"
    print "  right: 2rem;"
    print "  background: var(--accent-emphasis);"
    print "  color: #fff;"
    print "  border: none;"
    print "  border-radius: 50%;"
    print "  width: 2.5rem;"
    print "  height: 2.5rem;"
    print "  font-size: 1.2rem;"
    print "  cursor: pointer;"
    print "  opacity: 0;"
    print "  transition: opacity 0.3s;"
    print "  display: flex;"
    print "  align-items: center;"
    print "  justify-content: center;"
    print "  text-decoration: none;"
    print "}"
    print ".back-to-top.visible { opacity: 0.8; }"
    print ".back-to-top:hover { opacity: 1; text-decoration: none; }"
    print "@media print { .back-to-top { display: none; } }"
    print ""
    print "/* --- Metadata banner --- */"
    print ".meta-banner {"
    print "  background: var(--bg-secondary);"
    print "  border: 1px solid var(--border-color);"
    print "  border-radius: 6px;"
    print "  padding: 0.6rem 1rem;"
    print "  color: var(--text-secondary);"
    print "  font-size: 0.875rem;"
    print "  margin-bottom: 1.5rem;"
    print "}"
    print "</style>"
    print "</head>"
    print "<body>"
    print "<div class=\"container\" id=\"top\">"
}

# --- Helper: generate slug from heading text ---
function make_slug(text) {
    slug = tolower(text)
    gsub(/[^a-z0-9 -]/, "", slug)
    gsub(/  +/, " ", slug)
    gsub(/ /, "-", slug)
    gsub(/--+/, "-", slug)
    gsub(/^-|-$/, "", slug)
    return slug
}

# --- Helper: inline markdown formatting ---
function inline_format(line) {
    # Escape HTML entities (but not already-converted tags)
    # We do bold/italic/code/links after
    gsub(/&/, "\\&amp;", line)
    gsub(/</, "\\&lt;", line)
    gsub(/>/, "\\&gt;", line)

    # Inline code (must come before bold/italic to avoid conflicts)
    while (match(line, /`([^`]+)`/)) {
        before = substr(line, 1, RSTART - 1)
        code_text = substr(line, RSTART + 1, RLENGTH - 2)
        after = substr(line, RSTART + RLENGTH)
        line = before "<code>" code_text "</code>" after
    }

    # Bold + italic (***text***)
    while (match(line, /\*\*\*([^*]+)\*\*\*/)) {
        before = substr(line, 1, RSTART - 1)
        inner = substr(line, RSTART + 3, RLENGTH - 6)
        after = substr(line, RSTART + RLENGTH)
        line = before "<strong><em>" inner "</em></strong>" after
    }

    # Bold (**text**)
    while (match(line, /\*\*([^*]+)\*\*/)) {
        before = substr(line, 1, RSTART - 1)
        inner = substr(line, RSTART + 2, RLENGTH - 4)
        after = substr(line, RSTART + RLENGTH)
        line = before "<strong>" inner "</strong>" after
    }

    # Italic (*text*)
    while (match(line, /\*([^*]+)\*/)) {
        before = substr(line, 1, RSTART - 1)
        inner = substr(line, RSTART + 1, RLENGTH - 2)
        after = substr(line, RSTART + RLENGTH)
        line = before "<em>" inner "</em>" after
    }

    # Links [text](url)
    while (match(line, /\[([^\]]+)\]\(([^)]+)\)/)) {
        before = substr(line, 1, RSTART - 1)
        rest = substr(line, RSTART)
        match(rest, /\[([^\]]+)\]/)
        link_text = substr(rest, RSTART + 1, RLENGTH - 2)
        rest2 = substr(rest, RSTART + RLENGTH)
        match(rest2, /\(([^)]+)\)/)
        link_url = substr(rest2, RSTART + 1, RLENGTH - 2)
        after = substr(rest2, RSTART + RLENGTH)
        line = before "<a href=\"" link_url "\">" link_text "</a>" after
    }

    return line
}

# --- Pass 1 collects TOC; Pass 2 emits body ---
# We use two arrays: toc_lines[] and body_lines[]

function close_list() {
    if (in_list) {
        if (list_type == "ul") body_lines[body_count++] = "</ul>"
        else body_lines[body_count++] = "</ol>"
        in_list = 0
        list_type = ""
    }
}

function close_blockquote() {
    if (in_blockquote) {
        body_lines[body_count++] = "</blockquote>"
        in_blockquote = 0
    }
}

function close_table() {
    if (in_table) {
        body_lines[body_count++] = "</tbody></table>"
        in_table = 0
    }
}

# --- Fenced code block start ---
/^```/ && !in_code {
    close_list()
    close_blockquote()
    close_table()
    in_code = 1
    code_lang = ""
    sub(/^```/, "", $0)
    code_lang = $0
    gsub(/[[:space:]]/, "", code_lang)
    if (code_lang != "")
        body_lines[body_count++] = "<pre><code class=\"language-" code_lang "\">"
    else
        body_lines[body_count++] = "<pre><code>"
    next
}

# --- Fenced code block end ---
/^```/ && in_code {
    body_lines[body_count++] = "</code></pre>"
    in_code = 0
    code_lang = ""
    next
}

# --- Inside code block: escape and pass through ---
in_code {
    line = $0
    gsub(/&/, "\\&amp;", line)
    gsub(/</, "\\&lt;", line)
    gsub(/>/, "\\&gt;", line)
    body_lines[body_count++] = line
    next
}

# --- Horizontal rule ---
/^---+[[:space:]]*$/ || /^\*\*\*+[[:space:]]*$/ || /^___+[[:space:]]*$/ {
    close_list()
    close_blockquote()
    close_table()
    body_lines[body_count++] = "<hr>"
    next
}

# --- Headings ---
/^#{1,6} / {
    close_list()
    close_blockquote()
    close_table()
    level = 0
    tmp = $0
    while (substr(tmp, 1, 1) == "#") {
        level++
        tmp = substr(tmp, 2)
    }
    sub(/^#+[[:space:]]*/, "", $0)
    # Remove trailing # and colons
    sub(/[[:space:]]*#+[[:space:]]*$/, "", $0)
    sub(/:$/, "", $0)
    heading_text = $0
    slug = make_slug(heading_text)
    formatted_heading = inline_format(heading_text)

    body_lines[body_count++] = "<h" level " id=\"" slug "\">" formatted_heading "</h" level ">"

    # Collect TOC for h2, h3, h4
    if (level >= 2 && level <= 4) {
        toc_slugs[toc_count] = slug
        toc_texts[toc_count] = heading_text
        toc_levels[toc_count] = level
        toc_count++
    }

    # Set page title from first h1
    if (level == 1 && page_title == "") {
        page_title = heading_text
    }
    next
}

# --- Table rows ---
/^\|/ {
    close_list()
    close_blockquote()

    # Check if this is a separator row (|---|---|)
    test = $0
    gsub(/[\| :-]/, "", test)
    if (test == "") next  # skip separator

    if (!in_table) {
        in_table = 1
        is_header = 1
        body_lines[body_count++] = "<table><thead><tr>"
    } else {
        if (is_header) {
            is_header = 0
            body_lines[body_count++] = "</tr></thead><tbody>"
        }
        body_lines[body_count++] = "<tr>"
    }

    # Split cells
    n = split($0, cells, "|")
    for (i = 1; i <= n; i++) {
        cell = cells[i]
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", cell)
        if (cell == "") continue
        cell = inline_format(cell)
        if (is_header)
            body_lines[body_count++] = "<th>" cell "</th>"
        else
            body_lines[body_count++] = "<td>" cell "</td>"
    }

    if (is_header) {
        # dont close yet, wait for separator
    } else {
        body_lines[body_count++] = "</tr>"
    }
    next
}

# --- Blockquote ---
/^>[[:space:]]?/ {
    close_list()
    close_table()
    sub(/^>[[:space:]]?/, "", $0)
    if (!in_blockquote) {
        in_blockquote = 1
        body_lines[body_count++] = "<blockquote>"
    }
    line = inline_format($0)
    body_lines[body_count++] = "<p>" line "</p>"
    next
}

# Close blockquote if we hit a non-blockquote line
in_blockquote && !/^>/ {
    close_blockquote()
}

# --- Unordered list ---
/^[[:space:]]*[-*+][[:space:]]/ {
    close_blockquote()
    close_table()
    if (!in_list || list_type != "ul") {
        close_list()
        in_list = 1
        list_type = "ul"
        body_lines[body_count++] = "<ul>"
    }
    sub(/^[[:space:]]*[-*+][[:space:]]/, "", $0)
    line = inline_format($0)
    body_lines[body_count++] = "<li>" line "</li>"
    next
}

# --- Ordered list ---
/^[[:space:]]*[0-9]+\.[[:space:]]/ {
    close_blockquote()
    close_table()
    if (!in_list || list_type != "ol") {
        close_list()
        in_list = 1
        list_type = "ol"
        body_lines[body_count++] = "<ol>"
    }
    sub(/^[[:space:]]*[0-9]+\.[[:space:]]/, "", $0)
    line = inline_format($0)
    body_lines[body_count++] = "<li>" line "</li>"
    next
}

# Close list on non-list line
in_list && !/^[[:space:]]*[-*+][[:space:]]/ && !/^[[:space:]]*[0-9]+\.[[:space:]]/ && !/^$/ {
    close_list()
}

# --- Blank line ---
/^[[:space:]]*$/ {
    # Blank lines close blockquotes but not lists (allows spacing in lists)
    close_blockquote()
    close_table()
    next
}

# --- Regular paragraph text ---
{
    close_table()
    line = inline_format($0)
    body_lines[body_count++] = "<p>" line "</p>"
}

END {
    close_list()
    close_blockquote()
    close_table()
    if (in_code) body_lines[body_count++] = "</code></pre>"

    # --- Update title ---
    if (page_title != "")
        print "<script>document.title = \"" page_title "\";</script>"

    # --- Emit TOC ---
    if (toc_count > 0) {
        print "<nav class=\"toc\">"
        print "<h2>Table of Contents</h2>"
        print "<ul>"
        for (i = 0; i < toc_count; i++) {
            lvl = toc_levels[i]
            cls = "toc-h" lvl
            print "<li class=\"" cls "\"><a href=\"#" toc_slugs[i] "\">" toc_texts[i] "</a></li>"
        }
        print "</ul>"
        print "</nav>"
    }

    # --- Emit body ---
    for (i = 0; i < body_count; i++) {
        print body_lines[i]
    }

    # --- Footer ---
    print ""
    print "<hr>"
    print "<footer style=\"text-align: center; color: var(--text-secondary); font-size: 0.85rem; padding: 1rem 0;\">"
    print "Generated by <a href=\"https://github.com/Cranot/deep-research\">Deep Research</a>"
    print "</footer>"
    print "</div>"

    # --- Back to top button ---
    print "<a href=\"#top\" class=\"back-to-top\" id=\"backToTop\" aria-label=\"Back to top\">&uarr;</a>"
    print "<script>"
    print "(function() {"
    print "  var btn = document.getElementById(\"backToTop\");"
    print "  window.addEventListener(\"scroll\", function() {"
    print "    if (window.scrollY > 300) btn.classList.add(\"visible\");"
    print "    else btn.classList.remove(\"visible\");"
    print "  });"
    print "})();"
    print "</script>"
    print "</body>"
    print "</html>"
}
' "$INPUT" > "$OUTPUT"

echo "Generated: $OUTPUT" >&2
echo "Open in browser: file://$(cd "$(dirname "$OUTPUT")" && pwd)/$(basename "$OUTPUT")" >&2
