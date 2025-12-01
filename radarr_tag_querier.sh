#!/usr/bin/env bash
set -euo pipefail

# ---- Colors ----
GREEN="\033[1;32m"
YELLOW="\033[1;33m"
RESET="\033[0m"

# ---- Clear screen at start ----
clear

# ---- Check prerequisites ----
for CMD in jq curl mktemp mv sed tr; do
  if ! command -v "$CMD" >/dev/null 2>&1; then
    echo "Error: $CMD is not installed."
    exit 1
  fi
done

# ---- Load .env ----
if [ ! -f ".env" ]; then
  echo "Error: .env file not found."
  exit 1
fi
source .env

PREFIX=""
OUTPUT_FILE=""
PATH_FILTER=false

show_help() {
  echo "Usage: $0 --prefix=<PREFIX> [--paths] [--output=<file>]"
  echo "Options:"
  echo "  --prefix, -p      Required. Tag prefix to filter."
  echo "  --output, -o      Optional. Output CSV path."
  echo "  --paths, -x       Optional. Filter movies to PATH_TO_INCLUDE from .env"
  echo "  --help, -h        Show this help message."
  exit 0
}

# ---- Parse arguments ----
while [ $# -gt 0 ]; do
  case "$1" in
    --prefix=*|-p=*) PREFIX="${1#*=}" ;;
    --output=*|-o=*) OUTPUT_FILE="${1#*=}" ;;
    --paths|-x) PATH_FILTER=true ;;
    --help|-h) show_help ;;
    *) echo "Unknown option: $1"; show_help ;;
  esac
  shift
done

if [ -z "$PREFIX" ]; then
  echo "Error: --prefix is required."
  show_help
fi

# ---- Select Radarr instance ----
INSTANCES=()
for var in $(compgen -v | grep -E '^RADARR_.*_URL$'); do
    INSTANCES+=("${var%_URL}")
done

echo "Select Radarr instance:"
for i in "${!INSTANCES[@]}"; do
    printf "%d) %s\n" $((i+1)) "${INSTANCES[i]}"
done

while true; do
    read -rp "Enter number (1-${#INSTANCES[@]}): " choice
    if [[ "$choice" =~ ^[1-9][0-9]*$ ]] && [ "$choice" -le "${#INSTANCES[@]}" ]; then
        SELECTED_INSTANCE="${INSTANCES[$((choice-1))]}"
        break
    else
        echo "Invalid choice, try again."
    fi
done

# ---- Clear screen after selection ----
clear

RADARR_URL_VAR="${SELECTED_INSTANCE}_URL"
API_KEY_VAR="${SELECTED_INSTANCE}_API_KEY"
PATH_TO_INCLUDE_VAR="${SELECTED_INSTANCE}_PATHS[@]"

RADARR_URL="${!RADARR_URL_VAR}"
API_KEY="${!API_KEY_VAR}"
PATH_TO_INCLUDE=("${!PATH_TO_INCLUDE_VAR}")

EXPORT_DIR="./query-export"
mkdir -p "$EXPORT_DIR"

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
if [ -z "$OUTPUT_FILE" ]; then
  OUTPUT_FILE="$EXPORT_DIR/untagged_${SELECTED_INSTANCE}_${PREFIX}_${TIMESTAMP}.csv"
fi

# ---- Fetch movies and tags ----
echo "Fetching movies..."
MOVIES_JSON=$(curl -s --fail "$RADARR_URL/api/v3/movie?apikey=$API_KEY") || {
  echo "Error: Could not fetch movies."
  exit 1
}

echo "Fetching tag definitions..."
TAGS_JSON=$(curl -s --fail "$RADARR_URL/api/v3/tag?apikey=$API_KEY") || {
  echo "Error: Could not fetch tags."
  exit 1
}

# ---- Prepare path filter if requested ----
PATHS_JQ="[]"
if $PATH_FILTER; then
  if [ -z "${PATH_TO_INCLUDE+x}" ] || [ "${#PATH_TO_INCLUDE[@]}" -eq 0 ]; then
    echo "Error: PATH_FILTER enabled but PATH_TO_INCLUDE not set in .env"
    exit 1
  fi
  PATHS_JQ=$(printf '%s\n' "${PATH_TO_INCLUDE[@]}" | jq -R . | jq -s .)
fi

# ---- Filter movies ----
RESULTS=$(
  jq --arg prefix "$PREFIX" \
     --argjson paths "$PATHS_JQ" \
     --argjson path_filter "$PATH_FILTER" \
     --argjson tagsDef "$TAGS_JSON" '
      ($tagsDef | map({key: (.id|tostring), value: .label}) | from_entries) as $tagMap |
      [
        .[] |
        . as $movie |
        {
          title: $movie.title,
          path: $movie.path,
          tagLabels: ($movie.tags // [] | map($tagMap[. | tostring]) | map(select(. != null)))
        } |
        select(
          ((.tagLabels | length == 0) or (all(.tagLabels[]?; startswith($prefix) | not)))
          and
          (
            ($path_filter | not) or ($paths | any(. as $p | $movie.path | startswith($p)))
          )
        )
      ] | sort_by(.title)
    ' <<< "$MOVIES_JSON"
)

COUNT=$(jq 'length' <<< "$RESULTS")

if [ "$COUNT" -eq 0 ]; then
  echo -e "${YELLOW}No movies found without tags starting with \"$PREFIX\".${RESET}"
  exit 0
fi

# ---- Determine max widths dynamically (with upper limits) ----
MAX_TITLE=50
MAX_TAGS=40
MAX_PATH=60

calc_max_width() {
  local field="$1"
  local max_limit="$2"
  jq -r --arg field "$field" '[.[] | '"$field"' | tostring | length] | max // 0' <<< "$RESULTS" | \
    awk -v max="$max_limit" '{print ($1>max ? max : $1)}'
}

WIDTH_TITLE=$(calc_max_width '.title' $MAX_TITLE)
WIDTH_TAGS=$(calc_max_width '.tagLabels | join(";")' $MAX_TAGS)
WIDTH_PATH=$(calc_max_width '.path' $MAX_PATH)

# ---- Print functions ----
print_line() {
  printf "+-%-${WIDTH_TITLE}s-+-%-${WIDTH_TAGS}s-+-%-${WIDTH_PATH}s-+\n" \
    "$(printf -- '-%.0s' $(seq 1 $WIDTH_TITLE))" \
    "$(printf -- '-%.0s' $(seq 1 $WIDTH_TAGS))" \
    "$(printf -- '-%.0s' $(seq 1 $WIDTH_PATH))"
}

print_row() {
  local title="$1"
  local tags="$2"
  local path="$3"
  printf "| %-*.*s | %-*.*s | %-*.*s |\n" \
    $WIDTH_TITLE $WIDTH_TITLE "$title" \
    $WIDTH_TAGS $WIDTH_TAGS "$tags" \
    $WIDTH_PATH $WIDTH_PATH "$path"
}

# ---- Print table ----
print_line  # top border
print_row "Title" "Tags" "Path"
print_line  # header separator

jq -c '.[]' <<< "$RESULTS" | while read -r movie; do
  title=$(jq -r '.title' <<< "$movie")
  tags=$(jq -r '.tagLabels | join(";")' <<< "$movie")
  path=$(jq -r '.path' <<< "$movie")
  print_row "$title" "$tags" "$path"
done

print_line  # bottom border

# ---- Print summary after table ----
echo -e "${GREEN}Found $COUNT movie(s) without tags starting with \"$PREFIX\".${RESET}"
echo ""

# ---- Export CSV ----
TMP=$(mktemp)
echo "Title,Tags,Path" > "$TMP"
jq -r '.[] | [.title, (.tagLabels | join(";")), .path] | @csv' <<< "$RESULTS" >> "$TMP"

if ! mv "$TMP" "$OUTPUT_FILE" 2>/dev/null; then
  echo "Error: Failed to move temp file to $OUTPUT_FILE"
  rm -f "$TMP" || true
  exit 1
fi

echo -e "${GREEN}CSV exported to $OUTPUT_FILE${RESET}"
