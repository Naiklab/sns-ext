#!/bin/bash
##
## Run the Biomni DGE interpretation report using the isolated biomni-agent
## pixi environment. Safe to run from anywhere; does not touch the main
## sns-ext pixi environment.
##
## Usage: ./run-dge-report.sh <dge-results.csv> [options passed to dge-report.py]
##

set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

if [ $# -lt 1 ]; then
	echo "Usage: $0 <dge-results.csv> [options]" >&2
	echo "Run '$0 --help' to see all options." >&2
	exit 1
fi

if ! command -v pixi >/dev/null 2>&1; then
	echo "ERROR: pixi not found. Install it first: https://pixi.sh" >&2
	exit 1
fi

# API key check (skip for --dry-run and --help, which never call the LLM)
if [[ " $* " != *" --dry-run "* && " $* " != *" --help "* && -z "${ANTHROPIC_API_KEY:-}" && -z "${OPENAI_API_KEY:-}" ]]; then
	echo "ERROR: no LLM API key found. Set ANTHROPIC_API_KEY (or OPENAI_API_KEY)," >&2
	echo "or place it in ${script_dir}/.env" >&2
	exit 1
fi

# resolve the CSV path relative to the caller's directory before changing dirs
csv_arg=$1
shift
if [[ "$csv_arg" != /* && "$csv_arg" != -* ]]; then
	csv_arg="$(pwd)/${csv_arg}"
fi

cd "$script_dir"
pixi run python dge-report.py "$csv_arg" "$@"
