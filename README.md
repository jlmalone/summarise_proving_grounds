# Summarise Script Proving Grounds

<p align="center">
  <img src="./summarise.png" alt="Summarise Logo" width="200"/>
</p>

This repository serves as the development and testing environment for the `summarise.sh` Bash script. The primary goal is to robustly test the script's ability to flatten a code repository into a single text file, respecting various ignore patterns and redacting sensitive information.

The finalised `summarise.sh` script is typically exported/updated to the Gist found at:
[https://gist.github.com/jlmalone/1858084a3a15b98e3758355e0a38bc28](https://gist.github.com/jlmalone/1858084a3a15b98e3758355e0a38bc28)

## Core Components

1.  **`summarise.sh`**: The main Bash script that performs the summarisation. It takes a directory, an output file path, and an optional custom ignore file path. It traverses the directory, concatenates text files, and applies redaction rules.

    **Key Features:**
    - Automatic `.gitignore` pattern handling via `git ls-files` (when available)
    - Fallback to `find` for non-git directories
    - Configurable ignore patterns (default + custom)
    - Sensitive data redaction (passwords, tokens, secrets, keys)
    - Binary file detection and exclusion
    - Empty file skipping
    - Special `--test-list-files` mode for testing

2.  **`capture_test_case.sh`**: A utility script to create test fixtures. When `summarise.sh` behaves unexpectedly on a project, this script can capture the relevant project state (files, custom ignores) into a new test fixture directory. This makes regression testing easy.

3.  **Kotlin Test Harness (Gradle Project)**:
    *   Located in `src/test/kotlin/`.
    *   Uses JUnit 5 to execute tests against `summarise.sh`.
    *   Tests are designed around "fixtures" stored in `src/test/resources/test_fixtures/`. Each fixture represents a specific scenario with a captured file structure and ignore rules.
    *   Two main testing approaches:
        *   **File Inclusion/Exclusion Tests**: Verifies that `summarise.sh` correctly identifies which files to include or exclude based on `.gitignore` files, default ignores, and custom ignore patterns. This uses a special `--test-list-files` mode of `summarise.sh`.
        *   **Full Summarisation Tests**: Runs the complete `summarise.sh` script and checks the content of the generated summary file for correct file inclusion, content integrity, and redaction.

## Redaction Patterns

The script automatically redacts sensitive information using the following patterns:

- **JSON-style**: `"password": "value"` → `"password": "REDACTED"`
- **Assignment-style**: `password=value` → `password=REDACTED`
- **Colon-style**: `password: value` → `password: REDACTED`

Redacted fields include: `key`, `password`, `token`, `secret` (case-insensitive)

## Default Ignore Patterns

By default, the script ignores:
- `.git/` directories
- `*.log` files
- `.gitignore` files themselves
- Binary files
- Empty files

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

## Getting Started

### Prerequisites

*   Bash (for running the scripts)
*   Java JDK (version 17 or later recommended for Gradle)
*   Git (optional, but `summarise.sh` can leverage it if a `.git` directory is present)
*   (Optional) `rsync` for faster/better file copying in `capture_test_case.sh`.

### Setup

1.  Clone the repository.
2.  The Gradle wrapper (`gradlew`) is included. No separate Gradle installation is required.
3.  Ensure `summarise.sh` and `capture_test_case.sh` are executable:
    ```bash
    chmod +x summarise.sh capture_test_case.sh
    ```
    Alternatively, you can run the Gradle task:
    ```bash
    ./gradlew makeScriptsExecutable
    ```

### Running Tests

To run the Kotlin test suite:

```bash
./gradlew test
```

Test reports can be found in `build/reports/tests/test/index.html`.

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

1.  Modify `summarise.sh` with new features or bug fixes.
2.  Run `./gradlew test` to ensure existing tests pass.
3.  If a test fails or new behavior needs to be verified, create a new test fixture using `capture_test_case.sh`.
4.  Add corresponding tests in `SummariseScriptTests.kt`.
5.  Iterate until all tests pass and the script behaves as desired.
6.  Once satisfied, the updated `summarise.sh` can be copied/pushed to its Gist or other distribution points.

## Troubleshooting

### Common Issues

#### "ERROR: Input directory not found"
- Ensure the directory path is correct and accessible
- Try using an absolute path instead of a relative path

#### Tests failing with Gradle
- Ensure Java JDK 17 or later is installed: `java -version`
- Initialize the Gradle wrapper: `gradle wrapper`
- Try using the bash test runner instead: `./run_tests.sh`

#### Script not finding git repositories
- Verify git is installed: `git --version`
- Check that `.git` directory exists in the target folder
- The script will fallback to `find` if git is unavailable

#### Binary files included in output
- The script uses `grep -I` to detect binary files
- Some binary files might be misdetected as text
- Add them to your custom ignore file if needed

#### Sensitive data not redacted
- Current patterns match: `key`, `password`, `token`, `secret`
- Check the exact format in your files
- Patterns are case-insensitive
- Supported formats:
  - JSON: `"password": "value"`
  - Assignment: `password=value`
  - Colon: `password: value`

### Performance Considerations

- **Large repositories**: The script processes all text files, which can take time for large codebases
- **Git repos**: Using git repositories is faster as it leverages `git ls-files`
- **Custom ignores**: More ignore patterns slightly slow down processing
- **Redaction**: Sed-based redaction adds minimal overhead

### Getting Help

- Check existing [GitHub Issues](../../issues)
- Review the [Contributing Guide](CONTRIBUTING.md)
- Run with `VERBOSE=1` for detailed logging
- Test with a small directory first

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.