#!/usr/bin/env bash
#
# summarise.sh - Flatten a code repository into a single text file
#
# This script traverses a directory structure and concatenates all text files
# into a single output file, respecting various ignore patterns and redacting
# sensitive information.
#
# Usage: summarise.sh <dir> <out> [custom_ignore_file]
#        summarise.sh --test-list-files <dir> [custom_ignore_file]
#
# Environment Variables:
#   VERBOSE - Set to 1 to enable verbose logging (default: 0)
#

set -euo pipefail

# Configuration
VERBOSE=${VERBOSE:-0}
BIN_CHECK="grep -Iq ."
DEFAULT_EXTRA='.git/
*.log'

# Exit codes
readonly EXIT_SUCCESS=0
readonly EXIT_USAGE=1
readonly EXIT_DIR_NOT_FOUND=2
readonly EXIT_FILE_NOT_FOUND=3

# Logging and usage functions
log() {
    if (( VERBOSE )); then
        echo "LOG: $*" >&2
    fi
    return 0
}

error() {
    echo "ERROR: $*" >&2
}

usage() {
    echo "Usage: $0 <dir> <out> [custom_ignore_file]" >&2
    echo "" >&2
    echo "Arguments:" >&2
    echo "  dir                 - Input directory to summarise" >&2
    echo "  out                 - Output file path" >&2
    echo "  custom_ignore_file  - Optional custom ignore patterns file" >&2
    echo "" >&2
    echo "Environment Variables:" >&2
    echo "  VERBOSE=1           - Enable verbose logging" >&2
    exit "$EXIT_USAGE"
}

usage_test_list() {
    echo "Usage: $0 --test-list-files <dir> [custom_ignore_file]" >&2
    echo "" >&2
    echo "Arguments:" >&2
    echo "  dir                 - Input directory to list files from" >&2
    echo "  custom_ignore_file  - Optional custom ignore patterns file" >&2
    exit "$EXIT_USAGE"
}


# --- Pattern Processing ---
EXTRA_PATTERNS=()

#
# read_patterns - Read and parse ignore patterns from a file
#
# Arguments:
#   $1 - Source file path
#   $2 - Source name (for logging)
#
# Patterns are cleaned of comments, whitespace, and added to EXTRA_PATTERNS array
#
read_patterns() {
    local src="$1"
    local source_name="$2"

    if [[ ! -f "$src" ]]; then
        [[ -n "$source_name" ]] && log "Ignore source '$source_name' not found at '$src'"
        return 0
    fi

    log "Reading ignore patterns from $source_name at '$src'"

    while IFS= read -r line || [[ -n "$line" ]]; do
        # Strip inline comments
        line="${line%%#*}"

        # Skip if blank after comment removal
        [[ -z "${line//[[:space:]]/}" ]] && continue

        # Trim whitespace
        line="$(echo "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"

        # Remove trailing CR (for Windows line endings)
        line="${line%$'\r'}"

        if [[ -n "$line" ]]; then
            log "Adding pattern: [$line]"
            EXTRA_PATTERNS+=("$line")
        fi
    done < "$src"
}

#
# matches_extra_ignore - Check if a file path matches any ignore pattern
#
# Arguments:
#   $1 - Relative file path to check
#
# Returns:
#   0 - File matches an ignore pattern (should be skipped)
#   1 - File does not match any pattern (should be included)
#
# Pattern matching rules:
#   /pattern  - Anchored to root (exact path match)
#   pattern/  - Directory match (matches dir and its contents)
#   pattern   - Basename match (matches any file with this name)
#   path/to   - Path component match
#
matches_extra_ignore() {
    local rel_path="$1"
    local pattern
    local p_temp

    for pattern in "${EXTRA_PATTERNS[@]}"; do
        if [[ "$pattern" == /* ]]; then
            # Anchored pattern (starts with /)
            p_temp="${pattern#/}"
            if [[ "$p_temp" == */ ]]; then
                # Anchored directory pattern
                local dir_base="${p_temp%/}"
                if [[ "$rel_path" == "$dir_base" || "$rel_path" == "$p_temp"* ]]; then
                    log "Ignore match (anchored dir): '$rel_path' vs '$pattern'"
                    return 0
                fi
            else
                # Anchored file pattern
                if [[ "$rel_path" == $p_temp ]]; then
                    log "Ignore match (anchored file/glob): '$rel_path' vs '$pattern'"
                    return 0
                fi
            fi
        elif [[ "$pattern" == */ ]]; then
            # Directory pattern (ends with /)
            local dir_name="${pattern%/}"
            if [[ "$rel_path" == "$dir_name" || \
                  "$rel_path" == "$dir_name/"* || \
                  "$rel_path" == *"/${dir_name}/"* ]]; then
                log "Ignore match (unanchored dir): '$rel_path' vs '$pattern'"
                return 0
            fi
        elif [[ "$pattern" == *"/"* ]]; then
            # Path component pattern
            if [[ "$rel_path" == $pattern ]]; then
                log "Ignore match (unanchored path-spec): '$rel_path' vs '$pattern'"
                return 0
            fi
        else
            # Basename pattern
            if [[ "${rel_path##*/}" == $pattern ]]; then
                log "Ignore match (basename/glob): '$rel_path' vs '$pattern'"
                return 0
            fi
        fi
    done

    return 1  # No ignore patterns matched
}

#
# skip_file - Determine if a file should be skipped
#
# Arguments:
#   $1 - Absolute file path
#   $2 - Relative file path
#
# Returns:
#   0 - File should be skipped
#   1 - File should be included
#
# Skip criteria:
#   - .gitignore files
#   - Files matching ignore patterns
#   - Binary files
#   - Empty files
#
skip_file() {
    local f_abs_path="$1"
    local rel_path="$2"
    local filename="${rel_path##*/}"

    # Always skip .gitignore files
    if [[ "$filename" == ".gitignore" ]]; then
        log "skip hardcoded: $rel_path (.gitignore)"
        return 0
    fi

    # Check against ignore patterns
    if matches_extra_ignore "$rel_path"; then
        log "skip extra : $rel_path"
        return 0
    fi

    # Check for binary files (grep -I returns 0 for text, non-zero for binary)
    if ! $BIN_CHECK "$f_abs_path"; then
        log "skip binary: $rel_path"
        return 0
    fi

    # Skip empty files
    if [[ ! -s "$f_abs_path" ]]; then
        log "skip empty : $rel_path"
        return 0
    fi

    return 1  # Do not skip
}

#
# append_file_to_output - Append a file's content to the output with redaction
#
# Arguments:
#   $1 - Absolute file path to append
#   $2 - Relative file path (for header)
#   $3 - Output file path
#
# This function:
#   - Adds a file header with the relative path
#   - Strips null bytes from the content
#   - Redacts sensitive information (keys, passwords, tokens, secrets)
#
append_file_to_output() {
    local f_abs_path="$1"
    local rel_path="$2"
    local output_target_file="$3"

    {
        printf '\n\n=== FILE: %s ===\n\n' "$rel_path"
        tr -d '\000' < "$f_abs_path" \
            | sed -E \
                -e 's/("(key|password|token|secret)"[[:space:]]*:[[:space:]]*")[^"]+"/\1REDACTED"/gi' \
                -e 's/((key|password|token|secret)[[:space:]]*=[[:space:]]*)[^[:space:]]+/\1REDACTED/gi' \
                -e 's/((key|password|token|secret)[[:space:]]*:[[:space:]]*)[^[:space:]]+/\1REDACTED/gi'
    } >> "$output_target_file"
}

#
# process_repository_files - Main file processing logic
#
# Arguments:
#   $1 - Root directory to process
#   $2 - Output file path
#
# This function:
#   - Detects if the directory is a git repository
#   - Uses 'git ls-files' for git repos (respects .gitignore automatically)
#   - Falls back to 'find' for non-git directories
#   - Processes each file through skip_file and append_file_to_output
#
process_repository_files() {
    local root_dir="$1"
    local output_file_path="$2"

    if [[ -d "$root_dir/.git" ]] && command -v git >/dev/null 2>&1; then
        log "Git repo detected, using 'git ls-files' in '$root_dir'..."

        # Use git ls-files to respect .gitignore patterns
        if ! git -C "$root_dir" ls-files -co --exclude-standard -z 2>/dev/null | \
            while IFS= read -r -d '' rel; do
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
        then
            error "Failed to process git repository files"
            return 1
        fi
    else
        log "No .git directory or git command not found in '$root_dir' — using 'find'..."

        find "$root_dir" -type f -print0 2>/dev/null | \
            while IFS= read -r -d '' f_abs; do
                local rel="${f_abs#$root_dir/}"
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

#
# list_candidate_files_for_test - List files that would be included (for testing)
#
# Arguments:
#   $1 - Root directory to scan
#   $2 - Optional custom ignore file path
#
# This function is used by the test suite to verify which files would be
# included in a summarisation without actually creating the output file.
#
list_candidate_files_for_test() {
    local root_dir="$1"
    local custom_ignore_file="${2:-}"

    # Reset patterns for this specific run
    EXTRA_PATTERNS=()

    # Validate input directory
    if [[ ! -d "$root_dir" ]]; then
        error "(test-list-files): Directory '$root_dir' not found."
        exit "$EXIT_DIR_NOT_FOUND"
    fi

    # Normalize to absolute path
    root_dir="$(cd "$root_dir" && pwd -P)"

    log "TEST_LIST_FILES: Root dir: $root_dir"
    log "TEST_LIST_FILES: Custom ignore file: ${custom_ignore_file:-None}"

    # Load default patterns
    local tmp_default_ignores
    tmp_default_ignores=$(mktemp)
    printf '%s\n' "$DEFAULT_EXTRA" > "$tmp_default_ignores"
    read_patterns "$tmp_default_ignores" "Defaults (for test-list)"
    rm -f "$tmp_default_ignores"

    # Load custom patterns if provided
    if [[ -n "$custom_ignore_file" ]]; then
        if [[ -f "$custom_ignore_file" ]]; then
            read_patterns "$custom_ignore_file" "Custom file (for test-list)"
        else
            log "TEST_LIST_FILES: Custom ignore file '$custom_ignore_file' not found."
        fi
    fi

    log "TEST_LIST_FILES: Compiled ${#EXTRA_PATTERNS[@]} extra ignore patterns."

    # Process files
    if [[ -d "$root_dir/.git" ]] && command -v git >/dev/null 2>&1; then
        log "TEST_LIST_FILES: Using 'git ls-files' in '$root_dir'..."
        git -C "$root_dir" ls-files -co --exclude-standard -z 2>/dev/null | \
            while IFS= read -r -d '' rel; do
                local f_abs="$root_dir/$rel"
                if [[ -f "$f_abs" ]] && [[ -r "$f_abs" ]]; then
                    if ! skip_file "$f_abs" "$rel"; then
                        echo "$rel"
                    fi
                fi
            done
    else
        log "TEST_LIST_FILES: No .git directory or git command not found — using 'find' in '$root_dir'..."
        find "$root_dir" -type f -print0 2>/dev/null | \
            while IFS= read -r -d '' f_abs; do
                local rel="${f_abs#$root_dir/}"
                rel="${rel#./}"
                if [[ -r "$f_abs" ]]; then
                    if ! skip_file "$f_abs" "$rel"; then
                        echo "$rel"
                    fi
                fi
            done
    fi
}

#
# main_summarise - Main entry point for summarisation
#
# Arguments:
#   $1 - Root input directory
#   $2 - Output file path
#   $3 - Optional custom ignore file path
#
# This function orchestrates the complete summarisation process:
#   - Validates inputs
#   - Loads ignore patterns
#   - Processes all files
#   - Generates the output summary file
#
main_summarise() {
    # Validate argument count
    if (( $# < 2 )); then
        usage
    fi

    local root_input_dir="$1"
    local output_target_file="$2"
    local custom_ignore_file_path="${3:-}"

    # Validate input directory exists
    if [[ ! -d "$root_input_dir" ]]; then
        error "Input directory '$root_input_dir' not found."
        exit "$EXIT_DIR_NOT_FOUND"
    fi

    # Normalize input directory to absolute path
    root_input_dir="$(cd "$root_input_dir" && pwd -P)"

    # Normalize output file path to absolute
    if [[ "$output_target_file" != /* ]]; then
        output_target_file="$(pwd -P)/$output_target_file"
    else
        local output_dir
        output_dir="$(dirname "$output_target_file")"
        if [[ -d "$output_dir" ]]; then
            output_target_file="$(cd "$output_dir" && pwd -P)/$(basename "$output_target_file")"
        fi
    fi

    # Ensure output file's directory exists
    mkdir -p "$(dirname "$output_target_file")" || {
        error "Failed to create output directory: $(dirname "$output_target_file")"
        exit "$EXIT_FILE_NOT_FOUND"
    }

    # Initialize output file (empty it if it exists)
    > "$output_target_file" || {
        error "Failed to create/write to output file: $output_target_file"
        exit "$EXIT_FILE_NOT_FOUND"
    }

    # Reset patterns for this run
    EXTRA_PATTERNS=()

    # Load default ignore patterns
    local tmp_default_ignores
    tmp_default_ignores=$(mktemp)
    printf '%s\n' "$DEFAULT_EXTRA" > "$tmp_default_ignores"
    read_patterns "$tmp_default_ignores" "Defaults"
    rm -f "$tmp_default_ignores"

    # Load custom ignore patterns if provided
    if [[ -n "$custom_ignore_file_path" ]]; then
        if [[ -f "$custom_ignore_file_path" ]]; then
            read_patterns "$custom_ignore_file_path" "Custom file"
        else
            log "Custom ignore file '$custom_ignore_file_path' not found. Proceeding without it."
        fi
    fi

    log "Compiled ${#EXTRA_PATTERNS[@]} extra ignore patterns for summarisation."

    # Process all repository files
    process_repository_files "$root_input_dir" "$output_target_file"

    # Report completion
    local bytes_written
    bytes_written=$(wc -c <"$output_target_file")
    log "DONE → $bytes_written bytes written to '$output_target_file'."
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
