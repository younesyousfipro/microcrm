#!/usr/bin/env bash
# Runs the unit tests of the front or the back, with code coverage.
#
# Why this script: the pipeline and the developer run the exact same command,
# so "it passes on my laptop" means "it passes in the pipeline".
#
# Usage:   scripts/run-tests.sh front
#          scripts/run-tests.sh back
#
# What you get, in test-results/<app>/ (read by GitLab CI and SonarQube):
#   - one XML file per test suite: the list of passed / failed tests
#   - the coverage file: which lines of code the tests went through
#     (front: lcov.info; back: jacocoTestReport.csv, plus .xml for SonarQube)
# And on screen, a line "Line coverage: X%" that GitLab picks up.
#
# How it ends:
#   0       all tests passed
#   2       the script itself could not run (missing tool, missing report...)
#   other   some tests failed (exit code of npm or Gradle, passed through)
set -euo pipefail


# ---------------------------------------------------------------------------
# 1. Small helpers
# ---------------------------------------------------------------------------

# Stop with a message. Exit code 2 means "the script broke", not "a test failed".
die() {
  echo "ERROR: $*" >&2
  exit 2
}

# Stop early with a clear message if a tool is not installed.
require() {
  command -v "$1" >/dev/null 2>&1 || die "'$1' not found in PATH"
}

# Turn a coverage file into one number: the percentage of lines tested.
# The front (Karma) writes an lcov file, the back (JaCoCo) writes a CSV file.
line_coverage() {
  case "$1" in
    # lcov: sum the "lines found" (LF) and "lines hit" (LH) of every file
    *.info) awk -F: '/^LF:/ {f += $2} /^LH:/ {h += $2}
                     END {if (f > 0) printf "%.1f", 100 * h / f}' "$1" ;;
    # JaCoCo: sum columns 8 (lines missed) and 9 (lines covered), skip header
    *.csv)  awk -F, 'NR > 1 {m += $8; c += $9}
                     END {if (m + c > 0) printf "%.1f", 100 * c / (m + c)}' "$1" ;;
  esac
}


# ---------------------------------------------------------------------------
# 2. Check the argument and move into the application folder
# ---------------------------------------------------------------------------

app="${1:-}"
[[ "$app" == "front" || "$app" == "back" ]] || die "usage: $0 front|back"

# Find the repository root from the script location, so the script works
# whatever folder it is called from.
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
results_dir="$repo_root/test-results/$app"
cd "$repo_root/$app"

# Start clean: no report left over from a previous run.
rm -rf "$results_dir"


# ---------------------------------------------------------------------------
# 3. Run the tests
# ---------------------------------------------------------------------------
# A test failure must not stop the script here: we still want to collect the
# reports (step 4). So we keep the exit code in "status" and go on.

status=0

case "$app" in
  front)
    require node
    require npm

    # First run on a fresh clone: install the dependencies.
    if [[ ! -d node_modules ]]; then
      echo "node_modules missing, installing dependencies with npm ci"
      npm ci || die "dependency installation failed (npm ci)"
    fi

    # Where Karma writes its reports (set in karma.conf.js).
    junit_src="reports"
    coverage_file="coverage/microcrm/lcov.info"
    rm -rf "$junit_src" coverage

    # Run once and stop (no watch mode), in a Chrome without a window.
    npm test -- --no-watch --no-progress --code-coverage \
      --browsers=ChromeHeadlessNoSandbox || status=$?
    ;;

  back)
    require java

    # Where Gradle writes its reports. The coverage report is produced by
    # JaCoCo, which build.gradle runs automatically after the tests.
    junit_src="build/test-results/test"
    coverage_file="build/reports/jacoco/test/jacocoTestReport.csv"
    # Same coverage in XML: the format SonarQube reads for Java
    sonar_coverage_file="build/reports/jacoco/test/jacocoTestReport.xml"

    ./gradlew clean test || status=$?
    ;;
esac


# ---------------------------------------------------------------------------
# 4. Collect the reports into test-results/<app>/
# ---------------------------------------------------------------------------
# Done even when tests failed: that is exactly when GitLab must show which ones.

mkdir -p "$results_dir"

# Test results: no XML file at all means the tests did not even start.
cp "$junit_src"/*.xml "$results_dir"/ 2>/dev/null \
  || die "no JUnit report found in $app/$junit_src/ (tests exit code: $status)"

# Coverage: missing after a failed run is normal (the tool may stop before
# writing it); missing after a successful run means something is misconfigured.
if [[ -f "$coverage_file" ]]; then
  case "$app" in
    # Start file paths with front/, so SonarQube finds the files
    front) sed 's|^SF:|SF:front/|' "$coverage_file" > "$results_dir/lcov.info" ;;
    back)  cp "$coverage_file" "$sonar_coverage_file" "$results_dir"/ ;;
  esac
  echo "Line coverage: $(line_coverage "$coverage_file")%"
elif [[ "$status" -eq 0 ]]; then
  die "tests passed but no coverage report found at $app/$coverage_file"
fi


# ---------------------------------------------------------------------------
# 5. Verdict
# ---------------------------------------------------------------------------

if [[ "$status" -ne 0 ]]; then
  echo "Tests FAILED (exit code $status), reports in test-results/$app/"
else
  echo "Tests passed, reports in test-results/$app/"
fi
exit "$status"
