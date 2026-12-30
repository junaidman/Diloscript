#!/bin/sh
# Run the existing native regression suites from one entry point.
set -eu

if [ "$#" -ne 0 ]; then
    printf 'Usage: sh tests/check-all.sh\n' >&2
    exit 2
fi

cd "$(dirname "$0")/.."
if ! command -v python3 >/dev/null 2>&1; then
    printf 'The test drivers require Python 3.10 or newer.\n' >&2
    exit 2
fi
export PYTHONDONTWRITEBYTECODE=1
python3 -c 'import platform, sys
if platform.system() != "Linux" or platform.machine() != "x86_64":
    sys.exit("The full suite requires native Linux x86-64.")
if sys.version_info < (3, 10):
    sys.exit("The test drivers require Python 3.10 or newer.")'

failed=0
run_suite() {
    name=$1
    shift
    printf '\n== %s ==\n' "$name"
    if "$@"; then
        printf 'PASS: %s\n' "$name"
    else
        status=$?
        printf 'FAIL: %s (exit %s)\n' "$name" "$status" >&2
        failed=1
    fi
}

run_suite 'Bootstrap, shell tests and compiler conformance' \
    python3 tests/conformance/run.py --existing --iterations 256
run_suite 'AST wire format' python3 tests/ast-wire/check.py
run_suite 'Generated AST shapes (seed 62026)' \
    python3 tests/ast-wire/shapes.py --seed 62026 --iterations 256
run_suite 'Generated AST shapes (seed 20261229)' \
    python3 tests/ast-wire/shapes.py --seed 20261229 --iterations 256
run_suite 'Semantic fixture baseline' python3 tests/semantic-fixtures/check.py

if [ "$failed" -ne 0 ]; then
    printf '\nOne or more regression suites failed.\n' >&2
    exit 1
fi
printf '\nAll five regression invocations passed.\n'
