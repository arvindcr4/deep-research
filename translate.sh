#!/bin/bash
# Multi-Language Research Translator
# Translates deep-research reports while preserving markdown structure.
#
# Usage:
#   ./translate.sh <report-file> --lang <target>
#   ./translate.sh report.md --lang es
#   ./translate.sh report.md --lang ja --glossary terms.csv
#   ./translate.sh report.md --lang de --preserve-terms "API,GPU,LLM"
#   ./translate.sh report.md --lang fr --bilingual
#
# Supported languages: es, fr, de, ja, zh, hi, pt, ar, ko, ru

set -e

# ── Defaults ──────────────────────────────────────────────────────────────────
LANG_TARGET=""
GLOSSARY_FILE=""
PRESERVE_TERMS=""
BILINGUAL=false
REPORT_FILE=""
MODEL="sonnet"

# ── Language map (portable, no associative arrays) ───────────────────────────
SUPPORTED_LANGS="es, fr, de, ja, zh, hi, pt, ar, ko, ru"

lang_name() {
    case "$1" in
        es) echo "Spanish" ;;
        fr) echo "French" ;;
        de) echo "German" ;;
        ja) echo "Japanese" ;;
        zh) echo "Chinese (Simplified)" ;;
        hi) echo "Hindi" ;;
        pt) echo "Portuguese" ;;
        ar) echo "Arabic" ;;
        ko) echo "Korean" ;;
        ru) echo "Russian" ;;
        *)  echo "" ;;
    esac
}

# ── Help ──────────────────────────────────────────────────────────────────────
show_help() {
    cat << 'EOF'
Multi-Language Research Translator

Translates deep-research reports while preserving markdown structure,
code blocks, and technical formatting.

USAGE:
    ./translate.sh <report-file> --lang <target> [options]

OPTIONS:
    --lang <code>               Target language (required)
    --glossary <file>           CSV glossary for domain terms (english,translation)
    --preserve-terms "A,B,C"    Comma-separated terms to keep untranslated
    --bilingual                 Side-by-side original + translation output
    -m, --model MODEL           Claude model to use (default: sonnet)
    -h, --help                  Show this help

SUPPORTED LANGUAGES:
    es  Spanish          fr  French           de  German
    ja  Japanese         zh  Chinese (Simpl)  hi  Hindi
    pt  Portuguese       ar  Arabic           ko  Korean
    ru  Russian

GLOSSARY FORMAT (CSV):
    english,translation
    machine learning,aprendizaje automatico
    neural network,red neuronal

EXAMPLES:
    # Translate a report to Spanish
    ./translate.sh reports/2025-01-01-topic/SYNTHESIS.md --lang es

    # Translate with domain glossary
    ./translate.sh report.md --lang ja --glossary ml-terms.csv

    # Keep technical terms untranslated
    ./translate.sh report.md --lang de --preserve-terms "API,GPU,LLM,REST"

    # Bilingual side-by-side output
    ./translate.sh report.md --lang fr --bilingual

    # Combine options
    ./translate.sh report.md --lang zh --glossary terms.csv \
        --preserve-terms "API,GPU" --bilingual

REQUIREMENTS:
    - Claude CLI installed (claude command available)
    - API access configured

EOF
    exit 0
}

# ── Parse arguments ───────────────────────────────────────────────────────────
if [[ $# -eq 0 ]]; then
    show_help
fi

while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help)
            show_help
            ;;
        --lang)
            LANG_TARGET="$2"
            shift 2
            ;;
        --glossary)
            GLOSSARY_FILE="$2"
            shift 2
            ;;
        --preserve-terms)
            PRESERVE_TERMS="$2"
            shift 2
            ;;
        --bilingual)
            BILINGUAL=true
            shift
            ;;
        -m|--model)
            MODEL="$2"
            shift 2
            ;;
        *)
            if [[ -z "$REPORT_FILE" ]]; then
                REPORT_FILE="$1"
            else
                echo "Error: Unknown option '$1'" >&2
                echo "Run './translate.sh --help' for usage." >&2
                exit 1
            fi
            shift
            ;;
    esac
done

# ── Validation ────────────────────────────────────────────────────────────────
if [[ -z "$REPORT_FILE" ]]; then
    echo "Error: No report file specified." >&2
    echo "Run './translate.sh --help' for usage." >&2
    exit 1
fi

if [[ ! -f "$REPORT_FILE" ]]; then
    echo "Error: File not found: $REPORT_FILE" >&2
    exit 1
fi

if [[ -z "$LANG_TARGET" ]]; then
    echo "Error: --lang is required." >&2
    echo "Supported: $SUPPORTED_LANGS" >&2
    exit 1
fi

LANG_FULL=$(lang_name "$LANG_TARGET")
if [[ -z "$LANG_FULL" ]]; then
    echo "Error: Unsupported language '$LANG_TARGET'." >&2
    echo "Supported: $SUPPORTED_LANGS" >&2
    exit 1
fi

if [[ -n "$GLOSSARY_FILE" && ! -f "$GLOSSARY_FILE" ]]; then
    echo "Error: Glossary file not found: $GLOSSARY_FILE" >&2
    exit 1
fi

# ── Build glossary instructions ──────────────────────────────────────────────
GLOSSARY_INSTRUCTIONS=""
if [[ -n "$GLOSSARY_FILE" ]]; then
    # Read and validate CSV glossary (skip empty lines and comments)
    GLOSSARY_CONTENT=$(grep -v '^\s*$' "$GLOSSARY_FILE" | grep -v '^\s*#' || true)
    if [[ -z "$GLOSSARY_CONTENT" ]]; then
        echo "Warning: Glossary file is empty, ignoring." >&2
    else
        GLOSSARY_INSTRUCTIONS="
DOMAIN-SPECIFIC GLOSSARY:
Use these exact translations for the following terms (CSV format: english,${LANG_FULL} translation):
$GLOSSARY_CONTENT

Always use the glossary translation when you encounter these terms. This overrides any other translation you might choose."
    fi
fi

# ── Build preserve-terms instructions ────────────────────────────────────────
PRESERVE_INSTRUCTIONS=""
if [[ -n "$PRESERVE_TERMS" ]]; then
    PRESERVE_INSTRUCTIONS="
TERMS TO KEEP UNTRANSLATED:
The following terms must remain in English exactly as written. Do NOT translate them:
$(echo "$PRESERVE_TERMS" | tr ',' '\n' | sed 's/^/- /')

When these terms appear in the text, keep them in their original English form."
fi

# ── Build bilingual instructions ─────────────────────────────────────────────
BILINGUAL_INSTRUCTIONS=""
if [[ "$BILINGUAL" = true ]]; then
    BILINGUAL_INSTRUCTIONS="
BILINGUAL OUTPUT FORMAT:
Produce a side-by-side bilingual document. For each section of the original:
1. Print the original English paragraph/section
2. Immediately below it, print the ${LANG_FULL} translation
3. Separate the pair from the next pair with a horizontal rule (---)

Use this structure:

> **[English]**
> (original text)

> **[${LANG_FULL}]**
> (translated text)

---

Apply this pattern to every content block (paragraphs, list items, blockquotes).
Headings should appear once in both languages on the same line: English | ${LANG_FULL}."
fi

# ── Read source content ─────────────────────────────────────────────────────
SOURCE_CONTENT=$(cat "$REPORT_FILE")

# ── Compute output path ─────────────────────────────────────────────────────
REPORT_DIR=$(dirname "$REPORT_FILE")
REPORT_BASE=$(basename "$REPORT_FILE" .md)

if [[ "$BILINGUAL" = true ]]; then
    OUTPUT_FILE="${REPORT_DIR}/${REPORT_BASE}.${LANG_TARGET}-bilingual.md"
else
    OUTPUT_FILE="${REPORT_DIR}/${REPORT_BASE}.${LANG_TARGET}.md"
fi

# ── Build prompt ─────────────────────────────────────────────────────────────
PROMPT="You are an expert translator specializing in technical and research documents.
Translate the following markdown document from English to ${LANG_FULL} (${LANG_TARGET}).

CRITICAL RULES:
1. PRESERVE ALL MARKDOWN STRUCTURE exactly: headings (#, ##, ###), bold (**), italic (*),
   links [text](url), code blocks (\`\`\`), inline code (\`), tables, lists, blockquotes (>),
   horizontal rules (---), and images.
2. Do NOT translate content inside code blocks (\`\`\` ... \`\`\`), inline code (\`...\`),
   or URLs.
3. Do NOT translate the metadata line starting with '> Generated'.
4. Maintain the same paragraph breaks and spacing.
5. Translate naturally and fluently -- not word-for-word. Use the appropriate register
   for a technical/research document in ${LANG_FULL}.
6. Keep proper nouns (names of people, companies, products) in their original form
   unless there is a well-known localized form.
${GLOSSARY_INSTRUCTIONS}
${PRESERVE_INSTRUCTIONS}
${BILINGUAL_INSTRUCTIONS}

SOURCE DOCUMENT:
$SOURCE_CONTENT

OUTPUT ONLY the translated (or bilingual) markdown document. Do not add any commentary, explanation, or preamble."

# ── Status ───────────────────────────────────────────────────────────────────
echo "=== Research Translator ===" >&2
echo "Source:    $REPORT_FILE" >&2
echo "Target:    ${LANG_FULL} ($LANG_TARGET)" >&2
echo "Model:     $MODEL" >&2
if [[ -n "$GLOSSARY_FILE" ]]; then
    echo "Glossary:  $GLOSSARY_FILE" >&2
fi
if [[ -n "$PRESERVE_TERMS" ]]; then
    echo "Preserve:  $PRESERVE_TERMS" >&2
fi
if [[ "$BILINGUAL" = true ]]; then
    echo "Mode:      Bilingual (side-by-side)" >&2
fi
echo "Output:    $OUTPUT_FILE" >&2
echo "==========================" >&2
echo "" >&2

# ── Translate ────────────────────────────────────────────────────────────────
claude -p "$PROMPT" --model "$MODEL" --output-format text > "$OUTPUT_FILE"

echo "" >&2
echo "=== Translation saved to $OUTPUT_FILE ===" >&2
