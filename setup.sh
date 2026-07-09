#!/bin/bash

##
## SNS-EXT setup script for Minerva HPC.
## Run once per user account after cloning the repository.
##
## Usage: bash setup.sh
##

set -uo pipefail

SNS_DIR=$(dirname "$(readlink -f "$0")")

echo ""
echo "=========================================="
echo "  SNS-EXT SETUP"
echo "=========================================="
echo ""

# ── Prerequisite checks ───────────────────────────────────────────────────────

# Check pixi is installed
if ! command -v pixi &>/dev/null; then
    echo "ERROR: pixi is not installed or not in PATH."
    echo ""
    echo "Install pixi first:"
    echo "  curl -fsSL https://pixi.sh/install.sh | bash"
    echo "  source ~/.bashrc"
    echo ""
    exit 1
fi

# Warn if running on a login node (hostname starts with li or lc on Minerva)
hostname=$(hostname -s)
if [[ "$hostname" =~ ^(li|lc) ]]; then
    echo "WARNING: You appear to be on a login node ($hostname)."
    echo "  pixi install downloads ~10-20 GB and should run on a compute node."
    echo ""
    echo "  Allocate an interactive job first:"
    echo "    bsub -Is -P <account> -q premium -n 4 -W 4:00 -R 'rusage[mem=64000]' -R span[hosts=1] bash"
    echo ""
    read -r -p "Continue anyway? [y/N] " confirm
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        exit 0
    fi
    echo ""
fi

# Warn if proxies module is not loaded (needed for internet access on compute nodes)
if ! module list 2>&1 | grep -q proxies; then
    echo "WARNING: The 'proxies' module does not appear to be loaded."
    echo "  Internet access is required for pixi install."
    echo "  Load it with: module load proxies"
    echo ""
    read -r -p "Continue anyway? [y/N] " confirm
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        exit 0
    fi
    echo ""
fi

# ── Collect user inputs ───────────────────────────────────────────────────────

echo "This script will configure your pixi environment and install all"
echo "pipeline dependencies. It needs two pieces of information from you."
echo ""

# 1. LSF project account
echo "--- Step 1 of 2: LSF Project Account ---"
echo ""
echo "  Your LSF project account is used to submit jobs to the Minerva cluster."
echo "  It is typically in the format: acc_<labname>"
echo "  Example: acc_naiklab"
echo ""
read -r -p "  Enter your LSF project account: " lsf_account
if [[ -z "$lsf_account" ]]; then
    echo "ERROR: LSF project account cannot be empty."
    exit 1
fi
echo ""

# 2. Project directory
echo "--- Step 2 of 2: Project Directory ---"
echo ""
echo "  Your project directory is the base folder in Minerva's project space"
echo "  where your data, reference files, and pipeline cache will be stored."
echo "  It should be a path under /sc/arion/projects/."
echo "  Example: /sc/arion/projects/naiklab/\$USER"
echo ""
read -r -p "  Enter your project directory: " project_dir
if [[ -z "$project_dir" ]]; then
    echo "ERROR: Project directory cannot be empty."
    exit 1
fi
if [[ ! -d "$project_dir" ]]; then
    echo "ERROR: Directory does not exist: $project_dir"
    echo "  Please create it first or check the path."
    exit 1
fi
project_dir=$(readlink -f "$project_dir")
echo ""

# ── Summary and confirmation ──────────────────────────────────────────────────

pixi_cache_dir="${project_dir}/pixi-cache"

echo "=========================================="
echo "  SETUP SUMMARY"
echo "=========================================="
echo ""
echo "  SNS-EXT location : $SNS_DIR"
echo "  LSF account      : $lsf_account"
echo "  Project directory: $project_dir"
echo "  Pixi cache       : $pixi_cache_dir"
echo "  Pixi config      : ~/.config/pixi/config.toml"
echo ""
read -r -p "Proceed with setup? [y/N] " confirm
if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
    echo "Setup cancelled."
    exit 0
fi
echo ""

# ── Configure pixi cache ──────────────────────────────────────────────────────

echo "--- Configuring pixi cache ---"

mkdir -p "$pixi_cache_dir"

mkdir -p ~/.config/pixi
existing_root=$(pixi config get cache.root --global 2>/dev/null || true)
if [[ -n "$existing_root" ]]; then
    echo "  cache.root already set to: $existing_root"
    echo "  Leaving it unchanged."
else
    pixi config set --global cache.root "$pixi_cache_dir"
    echo "  Set cache.root = $pixi_cache_dir"
fi
echo ""

# ── Write run config for the pipeline ────────────────────────────────────────

run_config="${SNS_DIR}/.run-config"
cat > "$run_config" << EOF
LSF_ACCOUNT=${lsf_account}
PROJECT_DIR=${project_dir}
EOF
echo "--- Saved pipeline config to .run-config ---"
echo "  LSF_ACCOUNT=${lsf_account}"
echo "  PROJECT_DIR=${project_dir}"
echo ""

# ── Enable post-link scripts ──────────────────────────────────────────────────

# Required for Bioconductor annotation packages (org.Mm.eg.db, TxDb.*) to install correctly.
# These packages use post-link scripts to create SQLite databases — without this they are
# silently absent from the R library after pixi install.
echo "--- Enabling post-link scripts ---"
pixi config set --local run-post-link-scripts insecure --manifest-path "${SNS_DIR}/pixi.toml"
echo "  Done."
echo ""

# ── Install pixi environment ──────────────────────────────────────────────────

echo "--- Installing pixi environment ---"
echo "  This will download and install all pipeline dependencies (~10-20 GB)."
echo "  This may take 10-30 minutes depending on network speed."
echo ""

if ! pixi install --manifest-path "${SNS_DIR}/pixi.toml"; then
    echo ""
    echo "ERROR: pixi install failed."
    echo "  If you see 'failed to collect prefix records', run:"
    echo "    pixi clean && pixi install"
    echo "  If you see 'Quota exceeded', check that your pixi cache is set correctly:"
    echo "    cat ~/.config/pixi/config.toml"
    exit 1
fi
echo ""

# ── Set permissions ───────────────────────────────────────────────────────────

echo "--- Setting script permissions ---"
chmod -R 755 "$SNS_DIR"
echo "  Done."
echo ""

# ── Install Bioconductor annotation data packages ─────────────────────────────

# Bioconductor annotation/data packages (GenomeInfoDbData, TxDb.*, org.*) are delivered
# by bioconda as "data packages": a post-link script (installBiocDataPackage.sh) downloads
# a tarball and R CMD INSTALLs it into the R library at link time. On Minerva this silently
# fails during `pixi install`:
#   - the helper stages into "$PREFIX/share", but $PREFIX is unset outside pixi's own
#     installer, so it falls back to /share and hits "permission denied"; and
#   - the download is a network round-trip that can flake behind the compute-node proxy.
# When GenomeInfoDbData (a hard dependency of every TxDb) fails this way, all TxDb installs
# cascade-fail and the packages end up silently absent from the R library.
#
# Repair it deterministically: re-run each vendor post-link script with PREFIX pointed at the
# env, GenomeInfoDbData FIRST (dependency order), for any package still missing. The helper
# re-downloads and self-cleans, so this is idempotent and safe to re-run.
echo "--- Installing Bioconductor annotation data packages ---"
pixi_env="${SNS_DIR}/.pixi/envs/default"
pixi_r_lib="${pixi_env}/lib/R/library"

# conda data-package name  ->  R library directory it should create (keep in dependency order)
bioc_data_pkgs=(
    "genomeinfodbdata:GenomeInfoDbData"
    "org.mm.eg.db:org.Mm.eg.db"
    "txdb.hsapiens.ucsc.hg38.knowngene:TxDb.Hsapiens.UCSC.hg38.knownGene"
    "txdb.mmusculus.ucsc.mm10.knowngene:TxDb.Mmusculus.UCSC.mm10.knownGene"
    "txdb.mmusculus.ucsc.mm39.knowngene:TxDb.Mmusculus.UCSC.mm39.knownGene"
)
for entry in "${bioc_data_pkgs[@]}"; do
    conda_pkg="${entry%%:*}"
    r_dir="${entry##*:}"
    [[ -d "${pixi_r_lib}/${r_dir}" ]] && continue
    postlink=$(ls "${pixi_env}"/bin/.bioconductor-"${conda_pkg}"-post-link.sh 2>/dev/null | head -1)
    if [[ -z "$postlink" ]]; then
        echo "  ${r_dir}: no post-link script in env (skipping)."
        continue
    fi
    echo "  Installing ${r_dir} ..."
    pixi run --manifest-path "${SNS_DIR}/pixi.toml" \
        bash -c "export PREFIX='${pixi_env}'; bash '${postlink}'" \
        || echo "  WARNING: ${r_dir} install failed — see output above (needs internet + proxies)."
done
echo ""

# ── Verify environment ────────────────────────────────────────────────────────

echo "--- Verifying environment ---"
echo ""
if bash "${SNS_DIR}/test-pixi-env.sh"; then
    echo ""
    echo "=========================================="
    echo "  SETUP COMPLETE"
    echo "=========================================="
    echo ""
    echo "  To run the pipeline:"
    echo "    cd /path/to/your/project"
    echo "    ${SNS_DIR}/generate-settings hg38   # or mm39"
    echo "    ${SNS_DIR}/gather-fastqs /path/to/fastqs"
    echo "    ${SNS_DIR}/run rna-star"
    echo ""
else
    echo ""
    echo "=========================================="
    echo "  SETUP COMPLETED WITH WARNINGS"
    echo "=========================================="
    echo ""
    echo "  Some environment checks failed — see output above."
    echo "  The pipeline may not work correctly until these are resolved."
    echo ""
    exit 1
fi
