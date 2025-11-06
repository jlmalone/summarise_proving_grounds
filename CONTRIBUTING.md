# Contributing to Summarise Script Proving Grounds

Thank you for your interest in contributing! This document provides guidelines for contributing to this project.

## Table of Contents

- [Code of Conduct](#code-of-conduct)
- [Getting Started](#getting-started)
- [Development Workflow](#development-workflow)
- [Testing](#testing)
- [Code Style](#code-style)
- [Submitting Changes](#submitting-changes)

## Code of Conduct

This project follows a simple code of conduct: Be respectful, be constructive, and be collaborative.

## Getting Started

### Prerequisites

- Bash 4.0 or later
- Git
- Java JDK 17+ (for running Kotlin tests)
- Gradle (wrapper included, or use system Gradle)

### Initial Setup

1. **Fork and clone the repository**:
   ```bash
   git clone https://github.com/yourusername/summarise_proving_grounds.git
   cd summarise_proving_grounds
   ```

2. **Make scripts executable**:
   ```bash
   chmod +x summarise.sh capture_test_case.sh
   ```

3. **Run existing tests** to verify your setup:
   ```bash
   # Using Gradle (if available)
   ./gradlew test

   # Or using the bash test runner
   ./run_tests.sh
   ```

## Development Workflow

### Making Changes

1. **Create a feature branch**:
   ```bash
   git checkout -b feature/your-feature-name
   ```

2. **Make your changes** to `summarise.sh`, `capture_test_case.sh`, or test files

3. **Test your changes** frequently:
   ```bash
   # Test manually
   VERBOSE=1 ./summarise.sh <test_dir> <output_file>

   # Run test suite
   ./run_tests.sh
   ```

4. **Add tests** for new functionality:
   - Create a new test fixture using `capture_test_case.sh`
   - Add corresponding test methods in `SummariseScriptTests.kt`
   - Or add bash-based tests to `run_tests.sh`

5. **Document your changes** in code comments and README if applicable

### Adding New Features

When adding new features to `summarise.sh`:

1. **Add function documentation**:
   ```bash
   #
   # function_name - Brief description
   #
   # Arguments:
   #   $1 - First argument description
   #   $2 - Second argument description
   #
   # Returns:
   #   0 - Success
   #   1 - Failure
   #
   function_name() {
       # Implementation
   }
   ```

2. **Follow existing patterns**:
   - Use `log()` for debug output
   - Use `error()` for error messages
   - Add proper input validation
   - Handle edge cases

3. **Create comprehensive tests**:
   - Test happy path
   - Test edge cases
   - Test error conditions
   - Test with both git and non-git directories

## Testing

### Test Fixtures

Test fixtures are located in `src/test/resources/test_fixtures/`. Each fixture contains:
- `project_files/` - The file structure to test
- `custom_ignores.txt` - Custom ignore patterns for this test
- `manifest.txt` - List of all files in the fixture

### Creating New Test Fixtures

Use the `capture_test_case.sh` utility:

```bash
./capture_test_case.sh \
    /path/to/source/project \
    /path/to/custom_ignore.txt \
    new_fixture_name
```

This creates a new fixture in `src/test/resources/test_fixtures/new_fixture_name/`.

### Running Tests

**Kotlin Tests (Gradle)**:
```bash
./gradlew test

# View HTML report
open build/reports/tests/test/index.html
```

**Bash Tests**:
```bash
./run_tests.sh

# Run specific test
./run_tests.sh test_redaction
```

### Test Coverage Areas

Ensure your changes maintain coverage in these areas:
- File inclusion/exclusion logic
- Pattern matching (gitignore-style patterns)
- Redaction of sensitive data
- Git repository handling
- Non-git directory handling
- Binary file detection
- Empty file handling
- Error conditions

## Code Style

### Bash Script Style

- **Indentation**: 4 spaces (no tabs)
- **Variables**: Use lowercase with underscores (`my_variable`)
- **Constants**: Use uppercase with underscores (`MY_CONSTANT`)
- **Functions**: Use lowercase with underscores (`my_function`)
- **Quoting**: Always quote variables: `"$my_var"`
- **Local variables**: Always declare with `local`
- **Error handling**: Use `set -euo pipefail` at script start
- **Comments**: Add function documentation blocks

### Example:

```bash
#
# process_file - Process a single file with validation
#
# Arguments:
#   $1 - File path to process
#
# Returns:
#   0 - File processed successfully
#   1 - File processing failed
#
process_file() {
    local file_path="$1"

    # Validate input
    if [[ ! -f "$file_path" ]]; then
        error "File not found: $file_path"
        return 1
    fi

    # Process file
    log "Processing: $file_path"
    # ... implementation ...

    return 0
}
```

### Kotlin Test Style

- Follow standard Kotlin conventions
- Use descriptive test names with backticks: `` `test name with spaces` ``
- Use JUnit 5 assertions
- Add helpful error messages to assertions

## Submitting Changes

### Before Submitting

1. **Run all tests** and ensure they pass:
   ```bash
   ./gradlew test
   ./run_tests.sh
   ```

2. **Verify your changes** manually:
   ```bash
   VERBOSE=1 ./summarise.sh <test_dir> /tmp/output.txt
   ```

3. **Check for unintended changes**:
   ```bash
   git diff
   ```

4. **Commit with clear messages**:
   ```bash
   git add -A
   git commit -m "Add feature: descriptive commit message"
   ```

### Pull Request Process

1. **Push your branch**:
   ```bash
   git push origin feature/your-feature-name
   ```

2. **Create a Pull Request** on GitHub with:
   - Clear title describing the change
   - Description of what changed and why
   - Reference to any related issues
   - Screenshots/examples if applicable

3. **Address review feedback**:
   - Make requested changes
   - Push updates to the same branch
   - Respond to comments

4. **Squash commits** if requested before merging

### Commit Message Guidelines

- Use present tense: "Add feature" not "Added feature"
- Use imperative mood: "Fix bug" not "Fixes bug"
- First line should be 50 characters or less
- Add detailed description after blank line if needed

**Good examples**:
- `Add support for custom ignore patterns`
- `Fix binary file detection for large files`
- `Improve error handling in pattern matching`
- `Add test fixture for git repository handling`

**Bad examples**:
- `Fixed stuff`
- `WIP`
- `Updated code`

## Questions?

If you have questions about contributing:
- Open an issue on GitHub
- Review existing issues and PRs
- Check the README for project documentation

Thank you for contributing!
