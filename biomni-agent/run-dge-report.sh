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

# load a previously saved key, if any
if [ -f "${script_dir}/.env" ]; then
	set -a
	# shellcheck disable=SC1091
	source "${script_dir}/.env"
	set +a
fi

# API key check (skip for --dry-run and --help, which never call the LLM)
if [[ " $* " != *" --dry-run "* && " $* " != *" --help "* && -z "${ANTHROPIC_API_KEY:-}" && -z "${OPENAI_API_KEY:-}" ]]; then
	if [ -t 0 ]; then
		echo "No LLM API key found (checked ANTHROPIC_API_KEY, OPENAI_API_KEY, ${script_dir}/.env)."
		echo "You can create one at https://console.anthropic.com/settings/keys"
		read -r -s -p "Enter your Anthropic API key (input hidden): " ANTHROPIC_API_KEY
		echo
		if [ -z "${ANTHROPIC_API_KEY}" ]; then
			echo "ERROR: no API key entered." >&2
			exit 1
		fi
		export ANTHROPIC_API_KEY
		read -r -p "Save it to ${script_dir}/.env for future runs? [y/N] " save_key
		if [[ "${save_key}" =~ ^[Yy]$ ]]; then
			printf 'ANTHROPIC_API_KEY=%s\n' "${ANTHROPIC_API_KEY}" > "${script_dir}/.env"
			chmod 600 "${script_dir}/.env"
			echo "Saved (file is gitignored and readable only by you)."
		fi
	else
		echo "ERROR: no LLM API key found. Set ANTHROPIC_API_KEY (or OPENAI_API_KEY)," >&2
		echo "or place it in ${script_dir}/.env, or run interactively to be prompted." >&2
		exit 1
	fi
fi

# resolve the CSV path relative to the caller's directory before changing dirs
csv_arg=$1
shift
if [[ "$csv_arg" != /* && "$csv_arg" != -* ]]; then
	csv_arg="$(pwd)/${csv_arg}"
fi

cd "$script_dir"
pixi run python dge-report.py "$csv_arg" "$@"
