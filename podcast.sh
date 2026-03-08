#!/bin/bash
# Podcast Script Generator - Convert research reports to two-host dialogue
# https://github.com/Cranot/deep-research
#
# Transforms a deep-research report into an engaging podcast conversation
# between two hosts: Alex (explainer) and Sam (curious questioner).
#
# Usage: ./podcast.sh [options] <report-file>

set -e

# Defaults
DURATION=15
STYLE="casual"
INTRO=false
MODEL="sonnet"
OUTPUT_FILE=""

show_help() {
    cat << 'EOF'
Podcast Script Generator - Research Report to Dialogue

USAGE:
    ./podcast.sh [options] <report-file>

OPTIONS:
    -d, --duration <minutes>   Target duration in minutes (default: 15)
    -s, --style <style>        Conversation style: casual, formal, educational (default: casual)
    -i, --intro                Generate intro and outro segments
    -m, --model <model>        Claude model to use: opus, sonnet (default), haiku
    -o, --output <file>        Output file path (default: <report-dir>/<report-name>-podcast.md)
    -h, --help                 Show this help

EXAMPLES:
    # Basic conversion with defaults (15 min, casual)
    ./podcast.sh reports/2025-12-15-learning-fast/SYNTHESIS.md

    # 30-minute educational podcast with intro/outro
    ./podcast.sh --duration 30 --style educational --intro reports/SYNTHESIS.md

    # Formal 10-minute podcast, custom output
    ./podcast.sh -d 10 -s formal -o my-podcast.md report.md

    # Quick casual podcast using Haiku
    ./podcast.sh -m haiku -d 5 reports/SYNTHESIS.md

OUTPUT FORMAT:
    Timestamped dialogue with speaker labels:

    [00:00] ALEX: Welcome to the show...
    [00:15] SAM: So today we're diving into...
    [01:30] ALEX: Exactly. The key insight is...

HOSTS:
    ALEX - The explainer. Breaks down complex ideas with analogies.
    SAM  - The questioner. Asks what the audience is thinking.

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
        -d|--duration)
            DURATION="$2"
            if ! [[ "$DURATION" =~ ^[0-9]+$ ]] || [ "$DURATION" -lt 1 ] || [ "$DURATION" -gt 120 ]; then
                echo "Error: Duration must be a number between 1 and 120 minutes." >&2
                exit 1
            fi
            shift 2
            ;;
        -s|--style)
            STYLE="$2"
            case "$STYLE" in
                casual|formal|educational) ;;
                *)
                    echo "Error: Style must be one of: casual, formal, educational." >&2
                    exit 1
                    ;;
            esac
            shift 2
            ;;
        -i|--intro)
            INTRO=true
            shift
            ;;
        -m|--model)
            MODEL="$2"
            shift 2
            ;;
        -o|--output)
            OUTPUT_FILE="$2"
            shift 2
            ;;
        -*)
            echo "Error: Unknown option '$1'. Use --help for usage." >&2
            exit 1
            ;;
        *)
            REPORT_FILE="$1"
            shift
            ;;
    esac
done

# Validate report file
if [ -z "$REPORT_FILE" ]; then
    echo "Error: No report file specified." >&2
    echo "Usage: ./podcast.sh [options] <report-file>" >&2
    echo "Try './podcast.sh --help' for more information." >&2
    exit 1
fi

if [ ! -f "$REPORT_FILE" ]; then
    echo "Error: Report file not found: $REPORT_FILE" >&2
    exit 1
fi

# Determine output path
if [ -z "$OUTPUT_FILE" ]; then
    REPORT_DIR="$(dirname "$REPORT_FILE")"
    REPORT_BASE="$(basename "$REPORT_FILE" .md)"
    OUTPUT_FILE="${REPORT_DIR}/${REPORT_BASE}-podcast.md"
fi

# Estimate word count targets (~150 words per minute of spoken dialogue)
WORD_TARGET=$((DURATION * 150))

# Read the report content
REPORT_CONTENT="$(cat "$REPORT_FILE")"

# Build style instructions
case "$STYLE" in
    casual)
        STYLE_INSTRUCTIONS="Use a relaxed, conversational tone. Include humor, personal anecdotes, and informal language. Think popular tech podcasts like 'The Verge' or 'Reply All'. Use contractions, colloquialisms, and the occasional joke. Hosts can interrupt each other naturally and go on brief tangents."
        ;;
    formal)
        STYLE_INSTRUCTIONS="Use a professional, polished tone suitable for an academic or industry audience. Think NPR or BBC-style discussion. Hosts speak in complete sentences, use precise terminology, and maintain a measured pace. Still conversational, but with gravitas and authority."
        ;;
    educational)
        STYLE_INSTRUCTIONS="Use a teaching-oriented tone that builds understanding step by step. Think 'Radiolab' or 'Freakonomics'. Alex explains concepts using the Feynman technique (simple language, analogies, examples). Sam represents the learner, asking clarifying questions and requesting examples. Include 'let me make sure I understand' moments."
        ;;
esac

# Build intro/outro instructions
if [ "$INTRO" = true ]; then
    INTRO_INSTRUCTIONS="
INTRO SEGMENT (first 30-60 seconds):
- Start with a compelling hook or surprising fact from the research
- Alex and Sam greet the audience
- Brief teaser of what they'll cover (2-3 key points)
- Set the tone for the episode

OUTRO SEGMENT (last 30-60 seconds):
- Sam summarizes the top 3 takeaways
- Alex adds one 'if you remember nothing else, remember this' insight
- Both hosts thank the audience
- Tease a potential follow-up topic that emerged from this research
- Sign off with a call to action (think about X, try Y this week)"
else
    INTRO_INSTRUCTIONS="Start directly with the first topic. No intro or outro needed."
fi

echo "=== Podcast Script Generator ===" >&2
echo "Report: $REPORT_FILE" >&2
echo "Duration: ${DURATION} minutes (~${WORD_TARGET} words)" >&2
echo "Style: $STYLE" >&2
echo "Intro/Outro: $INTRO" >&2
echo "Model: $MODEL" >&2
echo "Output: $OUTPUT_FILE" >&2
echo "================================" >&2
echo "" >&2

# Build the prompt
PROMPT="You are an expert podcast script writer. Transform the following research report into an engaging two-host podcast dialogue script.

TARGET DURATION: ${DURATION} minutes (approximately ${WORD_TARGET} words of dialogue)

HOSTS:
- ALEX: The explainer. Deep knowledge of the subject. Uses vivid analogies, storytelling, and real-world examples to make complex ideas accessible. Anticipates confusion and proactively clarifies. Passionate but not lecturing.
- SAM: The curious questioner. Smart and engaged but encountering this topic fresh. Asks the questions the audience is thinking. Pushes back when something seems counterintuitive. Bridges between sections with natural transitions. Represents the listener.

STYLE: ${STYLE}
${STYLE_INSTRUCTIONS}

${INTRO_INSTRUCTIONS}

DIALOGUE RULES:
1. TIMESTAMPS: Every line must start with a timestamp in [MM:SS] format, progressing naturally through the episode
2. SPEAKER LABELS: Each line must be labeled ALEX: or SAM:
3. NATURAL CONVERSATION:
   - No host speaks for more than 30 seconds at a time (roughly 75 words) before the other responds
   - Include natural reactions: \"Right\", \"Hmm, interesting\", \"Wait, really?\", \"That's wild\"
   - Hosts build on each other's points, not just take turns monologuing
   - Include moments of genuine surprise, disagreement, or humor
4. ANALOGIES: Alex must use at least 3 concrete analogies to explain complex concepts
5. AUDIENCE HOOKS: Include at least 3 moments designed to make listeners think \"I need to tell someone about this\"
6. TRANSITIONS: Use natural bridges between topics:
   - \"That reminds me of...\"
   - \"So if that's the case, what about...\"
   - \"Here's where it gets really interesting...\"
   - \"OK so let me play devil's advocate here...\"
7. PACING: Alternate between:
   - High-energy \"wow\" moments (surprising facts, counterintuitive findings)
   - Slower explanatory passages (building understanding)
   - Quick back-and-forth exchanges (creating rhythm)

OUTPUT FORMAT:
\`\`\`
# Podcast Script: [Episode Title]
# Duration: ${DURATION} minutes | Style: ${STYLE}
# Generated from: $(basename "$REPORT_FILE")

---

[MM:SS] ALEX: <dialogue>

[MM:SS] SAM: <dialogue>

...
\`\`\`

IMPORTANT:
- Cover ALL major findings from the report, not just the first section
- The dialogue must feel like a real conversation, not a report read aloud
- Every key insight should be preceded by a question or setup that makes the audience want to hear the answer
- End segments with forward momentum (\"But here's the thing...\" or \"And that leads us to...\")
- The total word count should be close to ${WORD_TARGET} words

---

RESEARCH REPORT TO TRANSFORM:

${REPORT_CONTENT}"

# Write header to output
{
    echo "# Podcast Script"
    echo ""
    echo "> Generated $(date '+%Y-%m-%d %H:%M') from \`$(basename "$REPORT_FILE")\`"
    echo "> Duration: ${DURATION} min | Style: ${STYLE} | Intro: ${INTRO}"
    echo ""
    echo "---"
    echo ""
} > "$OUTPUT_FILE"

# Run Claude and capture output
echo "Generating podcast script..." >&2

claude -p "$PROMPT" \
    --model "$MODEL" \
    --output-format text | tee -a "$OUTPUT_FILE"

echo "" >&2
echo "=== Podcast script saved to $OUTPUT_FILE ===" >&2
