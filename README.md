# Summarise Script Proving Grounds

<p align="center">
  <img src="./summarise.png" alt="Summarise Logo" width="200"/>
</p>

This repository serves as the development and testing environment for the `summarise.sh` Bash script. The primary goal is to robustly test the script's ability to flatten a code repository into a single text file, respecting various ignore patterns and redacting sensitive information.

The finalised `summarise.sh` script is typically exported/updated to the Gist found at:
[https://gist.github.com/jlmalone/1858084a3a15b98e3758355e0a38bc28](https://gist.github.com/jlmalone/1858084a3a15b98e3758355e0a38bc28)

## Table of Contents
- [Core Components](#core-components)
- [Features](#features)
- [Project Structure](#project-structure)
- [Getting Started](#getting-started)
- [Usage](#usage)
- [Configuration](#configuration)
- [Development Workflow](#development-workflow)
- [Testing](#testing)
- [License](#license)

## Features

- **Repository Flattening**: Combines all text files in a codebase into a single output file
- **Git Integration**: Uses `git ls-files` when available for efficient file traversal
- **Smart Ignore Patterns**: Respects `.gitignore` and custom ignore patterns (gitignore syntax)
- **Enhanced Binary Detection**: Multi-method binary file detection using `grep` and MIME types
- **Automatic Redaction**: Built-in redaction of sensitive data (passwords, keys, tokens)
- **YAML Configuration**: Advanced configuration via YAML for ignore patterns and custom redaction rules
- **Extensible**: Easy to add custom ignore patterns and redaction rules

## Core Components

1.  **`summarise.sh`**: The Bash script kernel. It takes a directory, an output file path, and an optional custom ignore file path. It traverses the directory, concatenates text files, and applies redaction rules.
2.  **`capture_test_case.sh`**: A utility script to create test fixtures. When `summarise.sh` behaves unexpectedly on a project, this script can capture the relevant project state (files, custom ignores) into a new test fixture directory.
3.  **Kotlin Test Harness (Gradle Project)**:
    *   Located in `src/test/kotlin/`.
    *   Uses JUnit 5 to execute tests against `summarise.sh`.
    *   Tests are designed around "fixtures" stored in `src/test/resources/test_fixtures/`. Each fixture represents a specific scenario with a captured file structure and ignore rules.
    *   Two main testing approaches:
        *   **File Inclusion/Exclusion Tests**: Verifies that `summarise.sh` correctly identifies which files to include or exclude based on `.gitignore` files, default ignores, and custom ignore patterns. This uses a special `--test-list-files` mode of `summarise.sh`.
        *   **Full Summarisation Tests**: Runs the complete `summarise.sh` script and checks the content of the generated summary file for correct file inclusion, content integrity, and redaction.

## Project Structure

```
.
├── summarise.sh             # The main script being developed/tested
├── capture_test_case.sh     # Utility to create test fixtures
├── build.gradle.kts         # Gradle build file for the Kotlin test harness
├── settings.gradle.kts      # Gradle settings
├── gradlew                  # Gradle wrapper executable (Linux/macOS)
├── gradlew.bat              # Gradle wrapper executable (Windows)
├── gradle/                  # Gradle wrapper files
└── src/
    ├── main/                # Main source (currently unused, could hold future library code)
    └── test/
        ├── kotlin/          # Kotlin test sources
        │   └── vision/salient/SummariseScriptTests.kt
        └── resources/       # Test resources
            └── test_fixtures/ # Directory for test fixtures
                └── <fixture_name>/
                    ├── project_files/    # Copied file structure for the test case
                    ├── custom_ignores.txt # Custom ignore file for this test case
                    └── manifest.txt       # List of all files in project_files/
```

## Usage

### Basic Usage

The simplest way to use `summarise.sh`:

```bash
./summarise.sh /path/to/your/project output.txt
```

This will:
1. Traverse all files in the project directory
2. Skip binary files and directories matching default ignore patterns (`.git/`, `*.log`)
3. Concatenate all text files into `output.txt`
4. Apply default redaction rules to sensitive keywords

### Using Custom Ignore File

Create a plain text file with ignore patterns (one per line, using gitignore syntax):

```bash
# custom_ignores.txt
node_modules/
*.log
.env
build/
dist/
```

Then run:

```bash
./summarise.sh /path/to/project output.txt custom_ignores.txt
```

### Using YAML Configuration

For advanced configuration including custom redaction rules, create a YAML config file:

```yaml
# summarise_config.yaml
ignore_patterns:
  - "*.log"
  - "node_modules/"
  - ".env"
  - "build/"

redaction_rules:
  - pattern: 'api[_-]?key[[:space:]]*[:=][[:space:]]*[A-Za-z0-9_-]+'
    replacement: 'api_key=REDACTED'
  - pattern: '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Z|a-z]{2,}'
    replacement: 'email@REDACTED'
```

Then run:

```bash
./summarise.sh /path/to/project output.txt summarise_config.yaml
```

**Note**: YAML configuration requires Python 3 and PyYAML:
```bash
pip3 install pyyaml
```

### Verbose Mode

Enable verbose logging to see detailed processing information:

```bash
VERBOSE=1 ./summarise.sh /path/to/project output.txt
```

### Testing File Selection

To see which files would be included without processing them:

```bash
./summarise.sh --test-list-files /path/to/project [config_file]
```

## Configuration

### Ignore Patterns

Ignore patterns follow gitignore syntax:

| Pattern | Description | Example Match |
|---------|-------------|---------------|
| `*.log` | Ignore files by extension | `debug.log`, `app.log` |
| `node_modules/` | Ignore directory (trailing slash) | `node_modules/` and all contents |
| `/build` | Ignore from root (leading slash) | Only `./build`, not `src/build` |
| `**/temp` | Ignore anywhere | `src/temp`, `lib/temp` |
| `file.txt` | Ignore specific filename anywhere | Any `file.txt` |

### Default Ignore Patterns

By default, the following patterns are always ignored:
- `.git/` - Git repository metadata
- `*.log` - Log files

### Redaction Rules

Default redaction patterns (case-insensitive):
- `password`, `secret`, `token`, `key`, `api_key`, `apikey` in JSON/config formats
- Example: `"password": "mypass"` → `"password": "REDACTED"`

Custom redaction rules (via YAML) use extended regex (sed -E syntax):
```yaml
redaction_rules:
  - pattern: 'PATTERN_REGEX'
    replacement: 'REPLACEMENT_STRING'
```

Common examples available in `summarise_config.example.yaml`.

## Getting Started

### Prerequisites

*   **Bash** - For running the scripts
*   **Java JDK** - Version 17 or later (for Gradle test harness)
*   **Git** - Optional, but recommended for efficient file traversal
*   **Python 3 + PyYAML** - Optional, required for YAML config support
*   **rsync** - Optional, for `capture_test_case.sh` file copying

### Setup

1.  **Clone the repository**:
    ```bash
    git clone <repository-url>
    cd summarise_proving_grounds
    ```

2.  **Make scripts executable**:
    ```bash
    chmod +x summarise.sh capture_test_case.sh
    ```
    Or use the Gradle task:
    ```bash
    ./gradlew makeScriptsExecutable
    ```

3.  **Install optional dependencies**:
    ```bash
    # For YAML config support
    pip3 install pyyaml

    # For enhanced binary detection (usually pre-installed)
    # file command (check with: which file)
    ```

4.  **Verify installation**:
    ```bash
    ./summarise.sh --help
    ```

## Testing

### Running the Test Suite

The project includes a comprehensive Kotlin/JUnit test harness:

```bash
./gradlew test
```

Test reports are generated at: `build/reports/tests/test/index.html`

### Test Coverage

Current tests verify:
- ✓ File inclusion/exclusion based on ignore patterns
- ✓ Plain text custom ignore files
- ✓ YAML configuration loading
- ✓ Binary file detection
- ✓ Redaction of sensitive data
- ✓ Git integration vs. fallback `find` behavior

### Running Tests with Verbose Output

```bash
VERBOSE=1 ./gradlew test --info
```

### Creating a New Test Fixture

If you encounter a scenario where `summarise.sh` doesn't behave as expected on a particular project:

1.  Use the `capture_test_case.sh` script:
    ```bash
    ./capture_test_case.sh /path/to/your/project /path/to/your/custom_ignore.txt new_fixture_name
    ```
    This will create a new fixture directory under `src/test/resources/test_fixtures/new_fixture_name/` containing the project files and your custom ignore file.

2.  Add new test methods in `SummariseScriptTests.kt` that target this `new_fixture_name`.
    *   Define the expected included files.
    *   Assert against the output of `summarise.sh --test-list-files ...` for inclusion/exclusion.
    *   Optionally, write assertions for the full summary output, checking for specific file headers and content redaction.

## Development Workflow

### Making Changes

1.  **Modify the script**:
    ```bash
    vim summarise.sh
    ```

2.  **Test your changes**:
    ```bash
    ./gradlew test
    ```

3.  **Verify with shellcheck**:
    ```bash
    shellcheck -x summarise.sh capture_test_case.sh
    ```

4.  **Test manually** on a real project:
    ```bash
    VERBOSE=1 ./summarise.sh /path/to/test/project output.txt
    ```

### Adding New Test Cases

When you encounter a bug or need to verify new behavior:

1.  **Capture a test fixture**:
    ```bash
    ./capture_test_case.sh /path/to/project /path/to/custom_ignores.txt new_fixture_name
    ```

2.  **Add a test in `SummariseScriptTests.kt`**:
    ```kotlin
    @Test
    fun `test new feature`() {
        val fixtureName = "new_fixture_name"
        // ... test implementation
    }
    ```

3.  **Run tests**:
    ```bash
    ./gradlew test
    ```

### Publishing Updates

Once satisfied with changes:

```bash
# The updated script can be copied to its Gist
# https://gist.github.com/jlmalone/1858084a3a15b98e3758355e0a38bc28
```

## Examples

### Example 1: Summarise a Node.js Project

```bash
cat > node_ignores.txt << EOF
node_modules/
*.log
.env
dist/
build/
coverage/
EOF

./summarise.sh ./my-node-app output.txt node_ignores.txt
```

### Example 2: Summarise with Custom Redactions

```yaml
# config.yaml
ignore_patterns:
  - "node_modules/"
  - "*.log"

redaction_rules:
  - pattern: 'DATABASE_URL=.*'
    replacement: 'DATABASE_URL=REDACTED'
  - pattern: 'export AWS_.*=.*'
    replacement: 'export AWS_KEY=REDACTED'
```

```bash
./summarise.sh ./my-app output.txt config.yaml
```

### Example 3: Check What Files Will Be Included

```bash
# Preview files that would be processed
./summarise.sh --test-list-files ./my-project | head -20

# Count files
./summarise.sh --test-list-files ./my-project | wc -l

# Check if specific file would be included
./summarise.sh --test-list-files ./my-project | grep "specific-file.js"
```

### Example 4: Process Large Repository with Verbose Logging

```bash
VERBOSE=1 ./summarise.sh ./large-repo output.txt config.yaml 2> processing.log
# All logs go to stderr, so redirect to file for review
```

## Troubleshooting

### "ERROR: YAML config requires Python 3"

Install Python 3 and PyYAML:
```bash
python3 --version
pip3 install pyyaml
```

### Binary Files Being Included

The script uses two methods for binary detection:
1. `grep -I` for basic text detection
2. `file` command for MIME type checking (if available)

Install `file` for better detection:
```bash
# Ubuntu/Debian
sudo apt-get install file

# macOS (usually pre-installed)
brew install file
```

### Files Not Being Ignored

Test your ignore patterns:
```bash
VERBOSE=1 ./summarise.sh --test-list-files ./project config.txt 2>&1 | grep "pattern"
```

Check pattern syntax - patterns should match gitignore format.

### Memory Issues with Large Files

The script reads entire files into memory for redaction. For very large repositories:
- Add large files to ignore patterns
- Process subdirectories separately
- Increase system memory or use a machine with more RAM

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.