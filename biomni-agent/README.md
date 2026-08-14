# Biomni AI Agent Add-on (optional)

An optional interpretation layer for SNS-EXT results using the
[Biomni](https://github.com/snap-stanford/biomni) biomedical AI agent.
It takes finished pipeline outputs (currently: DESeq2 differential expression
tables) and generates a literature-grounded interpretation report — pathways,
candidate regulators, disease associations, and testable hypotheses.

## Isolation from the main pipeline

This directory is a **separate pixi project** with its own `pixi.toml`,
lockfile, and `.pixi/` environment. Installing or updating it has **no effect**
on the main sns-ext environment or `pixi.lock` in the repository root. The
core pipeline never imports or depends on anything here — if you delete this
directory, nothing else changes.

## Setup

```bash
cd biomni-agent
pixi install
```

On Minerva, run this on a compute node with proxies loaded (same as the main
pipeline install):

```bash
bsub -Is -P <your-lsf-account> -q premium -n 4 -W 2:00 -R 'rusage[mem=16000]' bash
module load proxies
cd biomni-agent && pixi install
```

No API key setup is required up front: if no key is found when you run the
report script, it will ask which provider you want to use — Anthropic (Claude)
or OpenAI — prompt for that provider's API key (input hidden), and offer to
save it to `biomni-agent/.env` (gitignored, `chmod 600`) so you are only asked
once. When only an OpenAI key is available, the report defaults to an OpenAI
model automatically (override with `--llm`). You can also set a key yourself
ahead of time:

```bash
export ANTHROPIC_API_KEY=...   # or OPENAI_API_KEY=..., or put it in biomni-agent/.env
```

## Usage

After an `rna-star-groups-dge` run finishes:

```bash
./biomni-agent/run-dge-report.sh \
    <analysis-dir>/DGE-DESeq2-.../dge.GroupA-vs-GroupB.csv \
    --context "mouse liver, knockout vs wildtype, 3 replicates per group"
```

The report is written next to the input as `*.biomni-report.md`.

Useful options:

| Option | Meaning |
|---|---|
| `--context "..."` | Experimental context; strongly recommended for a better report |
| `--dry-run` | Print the prompt that would be sent, without calling the LLM |
| `--padj 0.05` | Significance cutoff for genes included in the prompt |
| `--max-genes 100` | Max genes per direction sent to the agent |
| `--llm <model>` | Any model Biomni supports (Claude, OpenAI, local Ollama) |

## Things to know before running

- **First run downloads ~11GB.** Biomni fetches its curated biomedical data
  lake into `biomni-agent/data/` on first agent run (one-time, gitignored).
- **The agent executes LLM-generated code.** Biomni runs the code it writes
  with your privileges. Run it inside a compute job with a scoped working
  directory — never on a login node — and review reports before acting on them.
- **Data governance.** Only gene symbols and statistics from the DGE table are
  sent to the LLM API. Do not point it at patient-identifiable data unless your
  API data-handling agreements cover it; for sensitive projects use a local
  model via Ollama (`--llm ollama:<model>`).
- **Reports are hypotheses, not results.** Treat the output as a starting point
  for reading and experiments, not as ground truth.
