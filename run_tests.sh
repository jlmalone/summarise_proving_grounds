#!/usr/bin/env bash
#
# run_tests.sh - Bash-based test runner for summarise.sh
#
# This script provides a simple test runner that doesn't require Gradle/Java.
# Useful for CI environments or quick local testing.
#

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Test counters
TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUMMARISE_SCRIPT="$SCRIPT_DIR/summarise.sh"
TEST_FIXTURES_DIR="$SCRIPT_DIR/src/test/resources/test_fixtures"
TMP_OUTPUT_DIR="/tmp/summarise_tests_$$"

# Cleanup on exit
cleanup() {
    rm -rf "$TMP_OUTPUT_DIR"
}
trap cleanup EXIT

# Ensure tmp directory exists
mkdir -p "$TMP_OUTPUT_DIR"

# Helper functions
pass() {
    echo -e "${GREEN}✓ PASS${NC}: $1"
    ((TESTS_PASSED++))
    ((TESTS_RUN++))
}

fail() {
    echo -e "${RED}✗ FAIL${NC}: $1"
    echo -e "  ${YELLOW}Reason${NC}: $2"
    ((TESTS_FAILED++))
    ((TESTS_RUN++))
}

test_header() {
    echo ""
    echo "═══════════════════════════════════════════════════════════"
    echo "  $1"
    echo "═══════════════════════════════════════════════════════════"
}

# Test: Basic file inclusion/exclusion
test_custom_exclude() {
    test_header "Test: Custom Exclude Fixture"

    local fixture="$TEST_FIXTURES_DIR/custom_exclude"
    local output="$TMP_OUTPUT_DIR/custom_exclude_output.txt"

    # Run summarise.sh
    "$SUMMARISE_SCRIPT" \
        "$fixture/project_files" \
        "$output" \
        "$fixture/custom_ignores.txt" 2>/dev/null

    if [[ -f "$output" && -s "$output" ]]; then

        # Check if expected files are included
        if grep -q "=== FILE: file_to_include.txt ===" "$output" && \
           grep -q "=== FILE: subdir/another_to_include.md ===" "$output"; then

            # Check if excluded file is NOT included
            if ! grep -q "=== FILE: file_to_exclude.log ===" "$output"; then
                pass "custom_exclude: Files included/excluded correctly"
            else
                fail "custom_exclude" "Excluded file was included"
            fi
        else
            fail "custom_exclude" "Expected files not found in output"
        fi
    else
        fail "custom_exclude" "Script execution failed"
    fi
}

# Test: Redaction functionality
test_redaction() {
    test_header "Test: Sensitive Data Redaction"

    local fixture="$TEST_FIXTURES_DIR/redaction_test"
    local output="$TMP_OUTPUT_DIR/redaction_output.txt"

    # Run summarise.sh
    "$SUMMARISE_SCRIPT" \
        "$fixture/project_files" \
        "$output" 2>/dev/null

    if [[ -f "$output" && -s "$output" ]]; then

        # Check that sensitive values are redacted
        local all_redacted=true

        # Check for REDACTED markers
        if ! grep -q '"password": "REDACTED"' "$output"; then
            all_redacted=false
        fi
        if ! grep -q '"key": "REDACTED"' "$output"; then
            all_redacted=false
        fi
        if ! grep -q 'DATABASE_PASSWORD=REDACTED' "$output"; then
            all_redacted=false
        fi

        # Check that actual secrets are NOT present
        if grep -q 'super_secret_123' "$output" || \
           grep -q 'my_secure_password_456' "$output"; then
            all_redacted=false
        fi

        if [ "$all_redacted" = true ]; then
            pass "redaction: All sensitive data redacted"
        else
            fail "redaction" "Some sensitive data not properly redacted"
        fi
    else
        fail "redaction" "Script execution failed"
    fi
}

# Test: Git repository handling
test_git_repo() {
    test_header "Test: Git Repository Handling"

    local fixture="$TEST_FIXTURES_DIR/git_repo_test"
    local output="$TMP_OUTPUT_DIR/git_repo_output.txt"

    # Skip if git is not available
    if ! command -v git >/dev/null 2>&1; then
        echo -e "${YELLOW}⊘ SKIP${NC}: git_repo (git command not available)"
        return 0
    fi

    # Run summarise.sh with verbose to check for git usage
    local stderr_output
    stderr_output=$(VERBOSE=1 "$SUMMARISE_SCRIPT" \
        "$fixture/project_files" \
        "$output" 2>&1)

    if echo "$stderr_output" | grep -q "using 'git ls-files'" && [[ -f "$output" ]]; then

        # Check if committed files are included
        if grep -q "=== FILE: README.md ===" "$output" && \
           grep -q "=== FILE: src/main.py ===" "$output"; then

            # Check if .log file is excluded (via .gitignore)
            if ! grep -q "=== FILE: debug.log ===" "$output"; then
                pass "git_repo: Git repository processed correctly"
            else
                fail "git_repo" ".gitignore patterns not respected"
            fi
        else
            fail "git_repo" "Expected files not found in output"
        fi
    else
        fail "git_repo" "Script did not use git ls-files"
    fi
}

# Test: Test-list-files mode
test_list_files_mode() {
    test_header "Test: --test-list-files Mode"

    local fixture="$TEST_FIXTURES_DIR/custom_exclude"

    # Run in test-list-files mode
    local output
    output=$("$SUMMARISE_SCRIPT" --test-list-files \
        "$fixture/project_files" \
        "$fixture/custom_ignores.txt" 2>&1 | grep -v "^LOG:")

    # Check if expected files are listed
    if echo "$output" | grep -q "file_to_include.txt" && \
       echo "$output" | grep -q "subdir/another_to_include.md"; then

        # Check if excluded file is NOT listed
        if ! echo "$output" | grep -q "file_to_exclude.log"; then
            pass "test_list_files: Files listed correctly"
        else
            fail "test_list_files" "Excluded file appeared in list"
        fi
    else
        fail "test_list_files" "Expected files not listed"
    fi
}

# Test: Error handling - non-existent directory
test_error_handling() {
    test_header "Test: Error Handling"

    local output
    output=$("$SUMMARISE_SCRIPT" \
        "/nonexistent/directory" \
        "$TMP_OUTPUT_DIR/output.txt" 2>&1 || true)

    if echo "$output" | grep -q "ERROR.*not found"; then
        pass "error_handling: Proper error for non-existent directory"
    else
        fail "error_handling" "Expected error message not found"
    fi
}

# Test: Help/usage output
test_usage() {
    test_header "Test: Usage Information"

    local output
    output=$("$SUMMARISE_SCRIPT" 2>&1 || true)

    if echo "$output" | grep -q "Usage:"; then
        pass "usage: Help message displayed"
    else
        fail "usage" "Usage message not displayed"
    fi
}

# Main test execution
main() {
    echo ""
    echo "╔═══════════════════════════════════════════════════════════╗"
    echo "║                                                           ║"
    echo "║        Summarise Script Test Suite (Bash Runner)         ║"
    echo "║                                                           ║"
    echo "╚═══════════════════════════════════════════════════════════╝"

    # Verify script exists
    if [[ ! -x "$SUMMARISE_SCRIPT" ]]; then
        echo -e "${RED}ERROR${NC}: summarise.sh not found or not executable at: $SUMMARISE_SCRIPT"
        exit 1
    fi

    # Run tests
    test_custom_exclude
    test_redaction
    test_git_repo
    test_list_files_mode
    test_error_handling
    test_usage

    # Summary
    echo ""
    echo "═══════════════════════════════════════════════════════════"
    echo "  Test Summary"
    echo "═══════════════════════════════════════════════════════════"
    echo "  Total tests: $TESTS_RUN"
    echo -e "  ${GREEN}Passed: $TESTS_PASSED${NC}"
    echo -e "  ${RED}Failed: $TESTS_FAILED${NC}"
    echo ""

    if [ $TESTS_FAILED -eq 0 ]; then
        echo -e "${GREEN}✓ All tests passed!${NC}"
        exit 0
    else
        echo -e "${RED}✗ Some tests failed!${NC}"
        exit 1
    fi
}

# Run main if script is executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
