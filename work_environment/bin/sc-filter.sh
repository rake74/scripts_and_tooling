# shellcheck shell=bash
## Define shell function sc that wraps shellcheck to show only location, code, and error messages
## Handles both colored and non-colored output
## Preserves leading spaces for pointer hints, removes "Did you mean" sections
## Collects all SC codes and generates links for all at the end.
## Usage: sc [file list]

sc() {
  local output
  output=$(shellcheck --color=always "$@")

  # Filter the output (remove "Did you mean" sections, blank lines)
  echo "$output" | awk '
      BEGIN {
        in_issue = 0
        skip_suggestion = 0
        printing_links = 0
      }
      # Remove color codes for pattern matching (store original line)
      {
        original = $0
        decolored = $0
        gsub(/\x1b\[[0-9;]*m/, "", decolored)
      }
      # Start of issue block
      decolored ~ /^In .* line [0-9]+:/ {
        in_issue = 1
        print original
        next
      }
      # Lines that are part of the issue block (code + pointers)
      # These are lines with leading whitespace OR lines starting with SC codes
      in_issue && (decolored ~ /^[[:space:]]/ || decolored ~ /^\^-- SC[0-9]+/) {
        print original
        next
      }
      # The actual code line (comes right after "In ... line N:")
      # This is any non-empty line when in_issue is true and before we hit "Did you mean"
      in_issue && decolored !~ /^[[:space:]]*$/ && decolored !~ /^Did you mean:/ {
        print original
        next
      }
      # "Did you mean:" section
      decolored ~ /^Did you mean:/ {
        in_issue = 0
        skip_suggestion = 1
        next
      }
      # Skip suggestion content
      skip_suggestion && decolored ~ /^[[:space:]]/ && decolored !~ /https:/ {
        next
      }
      # Empty lines - just reset state, do not print
      decolored ~ /^[[:space:]]*$/ {
        in_issue = 0
        skip_suggestion = 0
        next
      }
      # Skip the original "For more information:" section entirely
      decolored ~ /^For more information:/ {
        skip_suggestion = 1
        next
      }
      # Skip original wiki links
      decolored ~ /https:\/\/www\.shellcheck\.net/ {
        next
      }
    '
  # Generate complete wiki links for ALL unique SC codes
  local codes
  codes=$(echo "$output" | grep -oP 'SC\d+' | sort -u)
  if [[ -n "$codes" ]]; then
    echo
    echo "For more information:"
    while IFS= read -r code; do
      echo "  https://www.shellcheck.net/wiki/$code"
    done <<< "$codes"
  fi
}
