#!/bin/bash


##
## whole genome/exome/targeted sequencing somatic single/simple/short nucleotide variant calling
##


# script filename
script_path="${BASH_SOURCE[0]}"
script_name=$(basename "$script_path")
route_name=${script_name/%.sh/}
echo -e "\n ========== ROUTE: $route_name ========== \n" >&2

# check for correct number of arguments
if [ ! $# == 3 ] ; then
	echo -e "\n $script_name ERROR: WRONG NUMBER OF ARGUMENTS SUPPLIED \n" >&2
	echo -e "\n USAGE: $script_name project_dir tumor_sample_name normal_sample_name \n" >&2
	exit 1
fi

# standard comparison route arguments
proj_dir=$(readlink -f "$1")
sample_t=$2
sample_n=$3
sample_clean="${sample_t}-${sample_n}"

# paths
code_dir=$(dirname $(dirname "$script_path"))

# activate pixi environment for access to bioinformatics tools
eval "$(pixi shell-hook --manifest-path ${code_dir}/pixi.toml)"

# display settings
echo
echo " * proj_dir: $proj_dir "
echo " * tumor sample: $sample_t "
echo " * normal sample: $sample_n "
echo " * code_dir: $code_dir "
echo

# specify maximum runtime for bsub job
# SBATCHTIME=0:05:00


#########################


# check that inputs exist

if [ ! -d "$proj_dir" ] ; then
	echo -e "\n $script_name ERROR: DIR $proj_dir DOES NOT EXIST \n" >&2
	exit 1
fi

# get GATK-processed BAMs corresponding to sample names
segment_gatk="bam-ra-rc-gatk"
bam_t=$(grep -s -m 1 "^${sample_t}," "${proj_dir}/samples.${segment_gatk}.csv" | cut -d ',' -f 2)
bam_n=$(grep -s -m 1 "^${sample_n}," "${proj_dir}/samples.${segment_gatk}.csv" | cut -d ',' -f 2)

if [ ! -s "$bam_t" ] ; then
	echo -e "\n $script_name ERROR: BAM $bam_t DOES NOT EXIST \n" >&2
	exit 1
fi

if [ ! -s "$bam_n" ] ; then
	echo -e "\n $script_name ERROR: BAM $bam_n DOES NOT EXIST \n" >&2
	exit 1
fi


#########################


# segments

# common bsub settings (72h, 5 CPUs, 8G/slot = 40G total; sufficient for WES, may need more for WGS)
bsub_perf="-W 72:00 -R rusage[mem=8000] -R span[hosts=1] -R himem -P acc_naiklab -n 5 -q premium"
bsub_mail="-u ${USER}@mssm.edu"

sleep 5

# Mutect2
segment_mutect2="snvs-mutect2"
bash_cmd="bash ${code_dir}/segments/${segment_mutect2}.sh $proj_dir $sample_t $bam_t $sample_n $bam_n 4"
bsub_name="-J sns.${segment_mutect2}.${sample_clean}"
bsub_cmd="bsub ${bsub_perf} ${bsub_name} ${bsub_mail} -o %J.out -e %J.err -L /bin/bash '${bash_cmd}'"
echo "CMD: $bsub_cmd"
(eval $bsub_cmd)

sleep 5

# Strelka
segment_strelka="snvs-strelka"
bash_cmd="bash ${code_dir}/segments/${segment_strelka}.sh $proj_dir $sample_t $bam_t $sample_n $bam_n 4"
bsub_name="-J sns.${segment_strelka}.${sample_clean}"
bsub_cmd="bsub ${bsub_perf} ${bsub_name} ${bsub_mail} -o %J.out -e %J.err -L /bin/bash '${bash_cmd}'"
echo "CMD: $bsub_cmd"
(eval $bsub_cmd)


#########################


date



# end
