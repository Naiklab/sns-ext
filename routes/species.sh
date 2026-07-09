#!/bin/bash


##
## Identify species corresponding to the sequencing reads
##


# script filename
script_path="${BASH_SOURCE[0]}"
script_name=$(basename "$script_path")
route_name=${script_name/%.sh/}
echo -e "\n ========== ROUTE: $route_name ========== \n" >&2

# check for correct number of arguments
if [ ! $# == 2 ] ; then
	echo -e "\n $script_name ERROR: WRONG NUMBER OF ARGUMENTS SUPPLIED \n" >&2
	echo -e "\n USAGE: $script_name project_dir sample_name \n" >&2
	exit 1
fi

# standard route arguments
proj_dir=$(readlink -f "$1")
sample=$2

# paths
code_dir=$(dirname $(dirname "$script_path"))

# activate pixi environment for access to bioinformatics tools
eval "$(pixi shell-hook --manifest-path ${code_dir}/pixi.toml)"

# reserve a thread for overhead
threads=$LSB_DJOB_NUMPROC
threads=$(( threads - 1 ))

# display settings
echo
echo " * proj_dir: $proj_dir "
echo " * sample: $sample "
echo " * code_dir: $code_dir "
echo " * bsub threads: $LSB_DJOB_NUMPROC "
echo " * command threads: $threads "
echo

# specify maximum runtime for bsub job
# SBATCHTIME=6:00:00


#########################


# segments

# rename and/or merge raw input FASTQs
segment_fastq_clean="fastq-clean"
fastq_R1=$(grep -s -m 1 "^${sample}," "${proj_dir}/samples.${segment_fastq_clean}.csv" | cut -d ',' -f 2)
fastq_R2=$(grep -s -m 1 "^${sample}," "${proj_dir}/samples.${segment_fastq_clean}.csv" | cut -d ',' -f 3)
if [ -z "$fastq_R1" ] ; then
	bash_cmd="bash ${code_dir}/segments/${segment_fastq_clean}.sh $proj_dir $sample"
	($bash_cmd)
	fastq_R1=$(grep -m 1 "^${sample}," "${proj_dir}/samples.${segment_fastq_clean}.csv" | cut -d ',' -f 2)
	fastq_R2=$(grep -m 1 "^${sample}," "${proj_dir}/samples.${segment_fastq_clean}.csv" | cut -d ',' -f 3)
fi

# if FASTQ is not set, there was a problem
if [ -z "$fastq_R1" ] ; then
	echo -e "\n $script_name ERROR: SEGMENT $segment_fastq_clean DID NOT FINISH \n" >&2
	exit 1
fi

# species using Centrifuge (a scan of the NCBI nt database)
# separate job due to memory requirements (200G, OOM observed at 150G in 3/2024)
segment_species="species-centrifuge"
bash_cmd="bash ${code_dir}/segments/${segment_species}.sh $proj_dir $sample 4 $fastq_R1"
bsub_perf="-W 4:00 -R rusage[mem=40000] -R span[hosts=1] -R himem -P acc_naiklab -n 5 -q premium"
bsub_mail="-u ${USER}@mssm.edu"
bsub_name="-J sns.${segment_species}.${sample}"
bsub_cmd="bsub ${bsub_perf} ${bsub_name} ${bsub_mail} -o %J.out -e %J.err -L /bin/bash '${bash_cmd}'"
echo "CMD: $bsub_cmd"
(eval $bsub_cmd)

# species using FastQ Screen (a quick scan of a small set of pre-defined common species)
segment_species="species-fastqscreen"
bash_cmd="bash ${code_dir}/segments/${segment_species}.sh $proj_dir $sample $threads $fastq_R1"
($bash_cmd)


#########################


date



# end
