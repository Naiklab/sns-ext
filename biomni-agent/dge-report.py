#!/usr/bin/env python
"""
Generate an AI interpretation report for SNS-EXT differential expression results.

Reads a DESeq2 results CSV produced by the rna-star-groups-dge route
(columns: gene, baseMean, log2FC, log2FCunshrunk, pvalue, padj), extracts the
significant genes, and asks the Biomni A1 agent for a literature-grounded
interpretation: enriched pathways, disease associations, candidate upstream
regulators, and testable hypotheses.

Usage:
  python dge-report.py results.csv --context "mouse liver, KO vs WT" -o report.md
  python dge-report.py results.csv --dry-run   # print the prompt, no LLM call
"""

import argparse
import csv
import sys
from pathlib import Path


def read_dge_csv(csv_path, padj_cutoff, max_genes):
    """Return (up, down) lists of (gene, log2FC, padj) passing the padj cutoff."""
    up, down = [], []
    with open(csv_path, newline="") as f:
        reader = csv.DictReader(f)
        cols = reader.fieldnames or []
        gene_col = next((c for c in cols if c.lower() in ("gene", "genes", "symbol")), None)
        fc_col = next((c for c in cols if c.lower() in ("log2fc", "log2foldchange")), None)
        padj_col = next((c for c in cols if c.lower() in ("padj", "qvalue", "fdr")), None)
        if not (gene_col and fc_col and padj_col):
            sys.exit(f"ERROR: could not find gene/log2FC/padj columns in {csv_path} (found: {cols})")
        for row in reader:
            try:
                fc = float(row[fc_col])
                padj = float(row[padj_col])
            except (ValueError, TypeError):
                continue  # NA rows
            if padj < padj_cutoff:
                (up if fc > 0 else down).append((row[gene_col], fc, padj))
    up.sort(key=lambda x: x[2])
    down.sort(key=lambda x: x[2])
    return up[:max_genes], down[:max_genes]


def format_gene_table(genes):
    lines = ["gene\tlog2FC\tpadj"]
    lines += [f"{g}\t{fc:.2f}\t{p:.2e}" for g, fc, p in genes]
    return "\n".join(lines)


def build_prompt(up, down, context, padj_cutoff):
    context_line = f"Experimental context: {context}\n\n" if context else ""
    return f"""You are analyzing differential gene expression results from a bulk RNA-seq
experiment processed with DESeq2 (SNS-EXT pipeline).

{context_line}Significant genes at padj < {padj_cutoff}
({len(up)} top upregulated and {len(down)} top downregulated shown, sorted by padj):

UPREGULATED:
{format_gene_table(up)}

DOWNREGULATED:
{format_gene_table(down)}

Please produce a structured interpretation report with these sections:
1. Biological summary — the dominant biological themes in these changes.
2. Pathways and processes — enriched pathways/GO processes, noting which of the
   listed genes drive each call.
3. Candidate upstream regulators — transcription factors or signaling pathways
   that could explain the coordinated changes.
4. Disease and phenotype associations — known links from the literature or
   association databases relevant to the experimental context.
5. Testable hypotheses — 3-5 specific, falsifiable follow-up experiments.
6. Caveats — anything about this gene list that warrants caution.

Ground claims in the retrieved data or literature where possible, and clearly
mark speculation as such."""


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("dge_csv", help="DESeq2 results CSV from the dge route (gene,baseMean,log2FC,...,padj)")
    p.add_argument("-o", "--output", default=None, help="Output report file (default: <input>.biomni-report.md)")
    p.add_argument("--context", default="", help="Free-text experimental context (organism, tissue, comparison)")
    p.add_argument("--padj", type=float, default=0.05, help="Adjusted p-value cutoff (default: 0.05)")
    p.add_argument("--max-genes", type=int, default=100, help="Max genes per direction in the prompt (default: 100)")
    p.add_argument("--llm", default="claude-sonnet-5", help="LLM model for the agent (default: claude-sonnet-5)")
    p.add_argument("--data-path", default=str(Path(__file__).parent / "data"),
                   help="Biomni data lake location (~11GB, downloaded on first run)")
    p.add_argument("--dry-run", action="store_true", help="Print the prompt and exit without calling the agent")
    args = p.parse_args()

    up, down = read_dge_csv(args.dge_csv, args.padj, args.max_genes)
    if not up and not down:
        sys.exit(f"ERROR: no genes with padj < {args.padj} in {args.dge_csv}")
    print(f"Loaded {len(up)} upregulated and {len(down)} downregulated genes (padj < {args.padj})")

    prompt = build_prompt(up, down, args.context, args.padj)
    if args.dry_run:
        print("\n----- PROMPT -----\n")
        print(prompt)
        return

    from biomni.agent import A1  # deferred: heavy import, triggers env checks
    agent = A1(path=args.data_path, llm=args.llm)
    result = agent.go(prompt)

    # A1.go() has returned (log, final_message) in some versions and just a log in
    # others; take the final text either way
    if isinstance(result, tuple):
        report = result[-1]
    elif isinstance(result, list):
        report = result[-1] if result else ""
    else:
        report = result
    report = str(report)

    out = Path(args.output) if args.output else Path(args.dge_csv).with_suffix(".biomni-report.md")
    out.write_text(report)
    print(f"\nReport written to: {out}")


if __name__ == "__main__":
    main()
