#!/usr/bin/env bash

set -euo pipefail

VERBOSE=${VERBOSE:-0} # Set VERBOSE to 0 if not already set, allows override
# Enhanced binary detection: check for text files using multiple methods
is_likely_text_file() {
  local file="$1"
  # Method 1: Use grep -I (processes text, skips binary)
  if grep -Iq . "$file" 2>/dev/null; then
    return 0
  fi
  # Method 2: Use file command if available for better detection
  if command -v file &>/dev/null; then
    local file_type
    file_type=$(file -b --mime-type "$file" 2>/dev/null)
    # Check if MIME type starts with text/
    if [[ "$file_type" =~ ^text/ ]]; then
      return 0
    fi
    # Also accept common text-based formats
    if [[ "$file_type" =~ ^application/(json|xml|javascript|x-sh|x-shellscript) ]]; then
      return 0
    fi
  fi
  return 1
}
DEFAULT_EXTRA='.git/
*.log'

# Redaction rules storage
declare -a REDACTION_PATTERNS
declare -a REDACTION_REPLACEMENTS

log(){ (( VERBOSE )) && echo "LOG: $*" >&2; }
usage(){
  echo "Usage: $0 <dir> <out> [custom_ignore_file|config.yaml]" >&2
  echo "" >&2
  echo "Arguments:" >&2
  echo "  <dir>                 Directory to summarise" >&2
  echo "  <out>                 Output file path" >&2
  echo "  [config]              Optional: custom ignore file (text) or YAML config" >&2
  echo "" >&2
  echo "YAML config format:" >&2
  echo "  ignore_patterns:" >&2
  echo "    - '*.log'" >&2
  echo "    - 'node_modules/'" >&2
  echo "  redaction_rules:" >&2
  echo "    - pattern: 'sensitive_data'" >&2
  echo "      replacement: 'REDACTED'" >&2
  exit 1
}
usage_test_list(){ echo "Usage: $0 --test-list-files <dir> [custom_ignore_file|config.yaml]" >&2; exit 1; }


# --- YAML Config Processing ---
parse_yaml_config() {
  local yaml_file="$1"
  log "Parsing YAML config: $yaml_file"

  # Check if Python is available
  if ! command -v python3 &>/dev/null; then
    echo "ERROR: YAML config requires Python 3, but it's not installed." >&2
    return 1
  fi

  # Use Python to parse YAML and output in a format we can process
  python3 - "$yaml_file" <<'PYTHON_EOF'
import sys
import os

try:
    import yaml
except ImportError:
    print("ERROR: PyYAML not installed. Install with: pip install pyyaml", file=sys.stderr)
    sys.exit(1)

yaml_file = sys.argv[1]
if not os.path.exists(yaml_file):
    print(f"ERROR: YAML file not found: {yaml_file}", file=sys.stderr)
    sys.exit(1)

with open(yaml_file, 'r') as f:
    try:
        config = yaml.safe_load(f)
    except yaml.YAMLError as e:
        print(f"ERROR: Failed to parse YAML: {e}", file=sys.stderr)
        sys.exit(1)

# Output ignore patterns
if config and 'ignore_patterns' in config:
    print("__IGNORE_PATTERNS_START__")
    for pattern in config['ignore_patterns']:
        print(pattern)
    print("__IGNORE_PATTERNS_END__")

# Output redaction rules
if config and 'redaction_rules' in config:
    print("__REDACTION_RULES_START__")
    for rule in config['redaction_rules']:
        if isinstance(rule, dict) and 'pattern' in rule and 'replacement' in rule:
            print(f"{rule['pattern']}|||{rule['replacement']}")
    print("__REDACTION_RULES_END__")
PYTHON_EOF
}

load_yaml_config() {
  local yaml_file="$1"
  local yaml_output
  yaml_output=$(parse_yaml_config "$yaml_file" 2>&1) || {
    echo "ERROR: Failed to parse YAML config." >&2
    return 1
  }

  local in_ignore_section=0
  local in_redaction_section=0

  while IFS= read -r line; do
    if [[ "$line" == "__IGNORE_PATTERNS_START__" ]]; then
      in_ignore_section=1
      in_redaction_section=0
      continue
    elif [[ "$line" == "__IGNORE_PATTERNS_END__" ]]; then
      in_ignore_section=0
      continue
    elif [[ "$line" == "__REDACTION_RULES_START__" ]]; then
      in_redaction_section=1
      in_ignore_section=0
      continue
    elif [[ "$line" == "__REDACTION_RULES_END__" ]]; then
      in_redaction_section=0
      continue
    fi

    if (( in_ignore_section )); then
      [[ -n "$line" ]] && {
        log "Adding YAML ignore pattern: [$line]"
        EXTRA_PATTERNS+=("$line")
      }
    elif (( in_redaction_section )); then
      # Split on ||| delimiter
      if [[ "$line" == *"|||"* ]]; then
        local pattern="${line%%|||*}"
        local replacement="${line#*|||}"
        log "Adding YAML redaction rule: pattern=[$pattern] replacement=[$replacement]"
        REDACTION_PATTERNS+=("$pattern")
        REDACTION_REPLACEMENTS+=("$replacement")
      fi
    fi
  done <<< "$yaml_output"
}

# --- Pattern Processing ---
EXTRA_PATTERNS=()
read_patterns() {
  local src="$1" source_name="$2"
  [[ ! -f "$src" ]] && { [[ -n "$source_name" ]] && log "Ignore source '$source_name' not found at '$src'"; return; }
  log "Reading ignore patterns from $source_name at '$src'"
  while IFS= read -r line; do
    line="${line%%#*}" # Strip inline comments
    [[ -z "${line//[[:space:]]/}" ]] && continue # Skip if blank after comment removal
    # Remove trailing spaces
    while [[ "$line" =~ [[:space:]]$ ]]; do line="${line%[[:space:]]}"; done
    line="${line%$'\r'}" # Remove trailing CR
    # Remove leading spaces
    while [[ "$line" =~ ^[[:space:]] ]]; do line="${line#[[:space:]]}"; done
    if [[ -n "$line" ]]; then
        log "Adding pattern: [$line]"
        EXTRA_PATTERNS+=("$line")
    fi
  done < "$src"
}

# --- Ignore Matching Logic ---
# Processed ignore patterns are stored in EXTRA_PATTERNS
# This function checks if 'rel_path' matches any of these patterns.
# Returns 0 if a match is found (should be ignored/skipped).
# Returns 1 if no match is found (should NOT be skipped).
matches_extra_ignore() {
  local rel_path="$1"
  local pattern
  local p_temp # temporary pattern for manipulation

  for pattern in "${EXTRA_PATTERNS[@]}"; do
    if [[ "$pattern" == /* ]]; then
      p_temp="${pattern#/}"
      if [[ "$p_temp" == */ ]]; then
        local dir_base="${p_temp%/}"
        if [[ "$rel_path" == "$dir_base" || "$rel_path" == "$p_temp"* ]]; then
          log "Ignore match (anchored dir): '$rel_path' vs '$pattern'"
          return 0
        fi
      else
        # shellcheck disable=SC2053
        if [[ "$rel_path" == $p_temp ]]; then
          log "Ignore match (anchored file/glob): '$rel_path' vs '$pattern'"
          return 0
        fi
      fi
    elif [[ "$pattern" == */ ]]; then
      local dir_name="${pattern%/}"
      if [[ "$rel_path" == "$dir_name" || \
            "$rel_path" == "$dir_name/"* || \
            "$rel_path" == *"/${dir_name}/"* ]]; then
        log "Ignore match (unanchored dir): '$rel_path' vs '$pattern'"
        return 0
      fi
    elif [[ "$pattern" == *"/"* ]]; then
      # shellcheck disable=SC2053
      if [[ "$rel_path" == $pattern ]]; then
        log "Ignore match (unanchored path-spec): '$rel_path' vs '$pattern'"
        return 0
      fi
    else
      # shellcheck disable=SC2053
      if [[ "${rel_path##*/}" == $pattern ]]; then
        log "Ignore match (basename/glob): '$rel_path' vs '$pattern'"
        return 0
      fi
    fi
  done
  return 1 # No ignore patterns matched
}

# --- File Skipping Decision ---
skip_file() {
  local f_abs_path="$1" rel_path="$2"
  local filename="${rel_path##*/}"

  if [[ "$filename" == ".gitignore" ]]; then
    log "skip hardcoded: $rel_path (.gitignore)"
    return 0
  fi
  matches_extra_ignore "$rel_path" && { log "skip extra : $rel_path"; return 0; }
  # Check for binary files using enhanced detection
  is_likely_text_file "$f_abs_path" || { log "skip binary: $rel_path"; return 0; }
  [[ -s "$f_abs_path" ]]            || { log "skip empty : $rel_path"; return 0; }
  return 1 # Do not skip
}

# --- File Appending and Redaction ---
append_file_to_output() {
  local f_abs_path="$1" rel_path="$2" output_target_file="$3"
  {
    printf '\n\n=== FILE: %s ===\n\n' "$rel_path"

    # Read file, remove null bytes
    local content
    content=$(tr -d '\000' < "$f_abs_path")

    # Apply default redactions
    content=$(echo "$content" | sed -E \
          -e 's/("(key|password|token|secret|api_key|apikey)"[[:space:]]*:[[:space:]]*")[^"]+"/\1REDACTED"/gi' \
          -e 's/((key|password|token|secret|api_key|apikey)[[:space:]]*=[[:space:]]*)[^[:space:]]+/\1REDACTED/gi' \
          -e 's/((key|password|token|secret|api_key|apikey)[[:space:]]*:[[:space:]]*)[^[:space:]]+/\1REDACTED/gi')

    # Apply custom redaction rules if any
    if [[ ${#REDACTION_PATTERNS[@]} -gt 0 ]]; then
      for i in "${!REDACTION_PATTERNS[@]}"; do
        local pattern="${REDACTION_PATTERNS[$i]}"
        local replacement="${REDACTION_REPLACEMENTS[$i]}"
        if [[ -n "$pattern" ]]; then
          log "Applying custom redaction: pattern=[$pattern]"
          content=$(echo "$content" | sed -E "s/${pattern}/${replacement}/g")
        fi
      done
    fi

    echo "$content"
  } >> "$output_target_file"
}

# --- Config File Loading ---
load_config_file() {
  local config_file="$1"

  [[ ! -f "$config_file" ]] && {
    log "Config file not found: $config_file"
    return 1
  }

  # Detect if YAML based on extension
  if [[ "$config_file" =~ \.(yaml|yml)$ ]]; then
    log "Detected YAML config file"
    load_yaml_config "$config_file"
  else
    log "Detected plain text ignore file"
    read_patterns "$config_file" "Config file"
  fi
}

# --- Core Logic Functions ---
process_repository_files() {
    local root_dir="$1" output_file_path="$2"

    # Ensure redaction arrays are initialized
    if [[ ! -v REDACTION_PATTERNS ]]; then
        REDACTION_PATTERNS=()
    fi
    if [[ ! -v REDACTION_REPLACEMENTS ]]; then
        REDACTION_REPLACEMENTS=()
    fi
    
    if [[ -d "$root_dir/.git" ]] && command -v git >/dev/null; then
      log "Git repo detected, using 'git ls-files' in '$root_dir'..."
      git -C "$root_dir" ls-files -co --exclude-standard -z \
        | while IFS= read -r -d '' rel; do
            local f_abs="$root_dir/$rel"
            if [[ -f "$f_abs" ]] && [[ -r "$f_abs" ]]; then
                if ! skip_file "$f_abs" "$rel"; then
                    log "add git: $rel"
                    append_file_to_output "$f_abs" "$rel" "$output_file_path"
                fi
            else
                 log "skip non-file/unreadable (git): $rel"
            fi
          done
    else
      log "No .git directory or git command not found in '$root_dir' — using 'find'..."
      find "$root_dir" -type f -print0 |
        while IFS= read -r -d '' f_abs; do
          local rel="${f_abs#"$root_dir"/}"
          # Ensure rel path doesn't start with / if root_dir was '.'
          rel="${rel#./}"
          if [[ -r "$f_abs" ]]; then
             if ! skip_file "$f_abs" "$rel"; then
                 log "add find: $rel"
                 append_file_to_output "$f_abs" "$rel" "$output_file_path"
             fi
          else
              log "skip unreadable (find): $rel"
          fi
        done
    fi
}

list_candidate_files_for_test() {
    local root_dir="$1"
    local custom_ignore_file="${2:-}" # Optional
    EXTRA_PATTERNS=() # Reset for this specific run

    [[ ! -d "$root_dir" ]] && { echo "ERROR (test-list-files): Directory '$root_dir' not found." >&2; exit 1; }
    root_dir="$(cd "$root_dir" && pwd -P)" # Ensure absolute path

    log "TEST_LIST_FILES: Root dir: $root_dir"
    log "TEST_LIST_FILES: Custom ignore file: ${custom_ignore_file:-None}"

    local tmp_default_ignores
    tmp_default_ignores=$(mktemp)
    printf '%s\n' "$DEFAULT_EXTRA" > "$tmp_default_ignores"
    read_patterns "$tmp_default_ignores" "Defaults (for test-list)"
    rm -f "$tmp_default_ignores"

    if [[ -n "$custom_ignore_file" ]]; then
        if [[ -f "$custom_ignore_file" ]]; then
            load_config_file "$custom_ignore_file"
        else
            log "TEST_LIST_FILES: Config file '$custom_ignore_file' not found."
        fi
    fi
    
    log "TEST_LIST_FILES: Compiled ${#EXTRA_PATTERNS[@]} extra ignore patterns."

    if [[ -d "$root_dir/.git" ]] && command -v git >/dev/null; then
      log "TEST_LIST_FILES: Using 'git ls-files' in '$root_dir'..."
      git -C "$root_dir" ls-files -co --exclude-standard -z \
        | while IFS= read -r -d '' rel; do
            local f_abs="$root_dir/$rel"
            if [[ -f "$f_abs" ]] && [[ -r "$f_abs" ]]; then
                if ! skip_file "$f_abs" "$rel"; then
                    echo "$rel" # Output relative path if not skipped
                fi
            fi
          done
    else
      log "TEST_LIST_FILES: No .git directory or git command not found — using 'find' in '$root_dir'..."
      find "$root_dir" -type f -print0 |
        while IFS= read -r -d '' f_abs; do
          local rel="${f_abs#"$root_dir"/}"
          rel="${rel#./}" # Ensure rel path doesn't start with / if root_dir was '.'
          if [[ -r "$f_abs" ]]; then
             if ! skip_file "$f_abs" "$rel"; then
                 echo "$rel" # Output relative path if not skipped
             fi
          fi
        done
    fi
}

# --- Main Execution Logic ---
main_summarise() {
    (( $# < 2 )) && usage
    local root_input_dir="$1"
    local output_target_file="$2"
    local custom_ignore_file_path="${3:-}"

    root_input_dir="$(cd "$root_input_dir" && pwd -P)"
    # Ensure output_target_file is absolute or correctly relative to PWD
    if [[ "$output_target_file" != /* ]]; then
        output_target_file="$(pwd -P)/$output_target_file"
    else
        output_target_file="$(cd "$(dirname "$output_target_file")" && pwd -P)/$(basename "$output_target_file")"
    fi
    
    [[ ! -d "$root_input_dir" ]] && { echo "ERROR: Input directory '$root_input_dir' not found." >&2; exit 1; }
    
    # Ensure output file's directory exists
    mkdir -p "$(dirname "$output_target_file")"
    # Ensure output file exists and is empty for appending
    : > "$output_target_file"
    
    EXTRA_PATTERNS=() # Clear/initialize for the run

    local tmp_default_ignores
    tmp_default_ignores=$(mktemp)
    printf '%s\n' "$DEFAULT_EXTRA" > "$tmp_default_ignores"
    read_patterns "$tmp_default_ignores" "Defaults"
    rm -f "$tmp_default_ignores"

    if [[ -n "$custom_ignore_file_path" ]]; then
        if [[ -f "$custom_ignore_file_path" ]]; then
            load_config_file "$custom_ignore_file_path"
        else
            log "Config file '$custom_ignore_file_path' not found. Proceeding without it."
        fi
    fi
    
    log "Compiled ${#EXTRA_PATTERNS[@]} extra ignore patterns for summarisation."

    process_repository_files "$root_input_dir" "$output_target_file"

    log "DONE → $(wc -c <"$output_target_file") bytes written to '$output_target_file'."
    # head -4 "$output_target_file" >&2 # Potentially noisy for tests, can be enabled if needed
}


# --- Script Entry Point ---
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ "${1:-}" == "--test-list-files" ]]; then
    shift # remove --test-list-files
    (( $# < 1 || $# > 2 )) && usage_test_list # Expects <dir> [custom_ignore_file]
    target_dir="$1"
    custom_ignores_for_test_list="${2:-}"
    list_candidate_files_for_test "$target_dir" "$custom_ignores_for_test_list"
  else
    main_summarise "$@"
  fi
fi
