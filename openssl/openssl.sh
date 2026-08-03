#!/bin/bash
#
#                         License
#
#=================================================
# Copyright (C) July 9, 2026  David Valin dvalin@redhat.com
#=================================================
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.
#
# This script automates the execution of openssl.  It will determine the
# set of default run parameters based on the system configuration.
#

#=================================================
openssl_wrapper_version="v1.00"
test_name=openssl
#=================================================
results_file="results_${test_name}.csv"
arguments="$@"
script_dir=$(realpath $(dirname $0))
pcpdir=""
threads=""
run_time=60
tests="chacha20-poly1305 sha256 sha512 chacha20 rsa4096 aes-128-gcm aes-256-gcm"
test_list=""
# rsa4096 no -evp option

exit_out()
{
	echo $1
	exit $2
}

if [ ! -f "/tmp/${test_name}.out" ]; then
	command="${0} $@"
	echo $command
	$command &> /tmp/${test_name}.out
	rtc=$?
	cat /tmp/${test_name}.out
	rm /tmp/${test_name}.out
	exit $rtc 
fi

curdir=$(dirname $(realpath $0))
if [[ $0 == "./"* ]]; then
	chars=`echo $0 | awk -v RS='/' 'END{print NR-1}'`
	if [[ $chars == 1 ]]; then
		run_dir=`pwd`
	else
		run_dir=`echo $0 | cut -d'/' -f 1-${chars} | cut -d'.' -f2-`
		run_dir="${curdir}${run_dir}"
	fi
elif [[ $0 != "/"* ]]; then
	dir=`echo $0 | rev | cut -d'/' -f2- | rev`
	run_dir="${curdir}/${dir}"
else
	chars=`echo $0 | awk -v RS='/' 'END{print NR-1}'`
	run_dir=`echo $0 | cut -d'/' -f 1-${chars}`
	if [[ $run_dir != "/"* ]]; then
		run_dir=${curdir}/${run_dir}
	fi
fi
cd $run_dir

show_usage=0

TOOLS_BIN="$HOME/test_tools"
export TOOLS_BIN

usage()
{
	echo "Usage $1:"
	echo "--run_time x: run tests for x seconds, default is ${run_time}"
	echo "--threads y:  comma seprated list of the number of threads to run.  Default is"
	echo "  1 to the number of cpus, 4 intervals."
	echo "--tests y: comma seprated list of tests to run, default is ${tests}."
	echo "--usage: This usage message"
	source $TOOLS_BIN/general_setup --usage
	exit $E_USAGE
}


attempt_tools_generic()
{
	method="$1"
	if [[ ! -d "$TOOLS_BIN" ]]; then
		$method ${tools_git}/archive/refs/heads/main.zip
		if [[ $? -eq 0 ]]; then
			unzip -q main.zip
			mv test_tools-wrappers-main ${TOOLS_BIN}
			rm main.zip
	fi
fi
}

attempt_tools_git()
{
	if [[ ! -d "$TOOLS_BIN" ]]; then
		git clone $tools_git "$TOOLS_BIN"
		if [ $? -ne 0 ]; then
			exit_out "Error: pulling git $tools_git failed." 101
		fi
	fi
}

install_test_tools()
{
	#
	# Clone the repo that contains the common code and tools
	#
	tools_git=https://github.com/redhat-performance/test_tools-wrappers
	found=0
	for arg in "$@"; do
		if [ $found -eq 1 ]; then
			tools_git=$arg
			found=0
		fi
		if [[ $arg == "--tools_git" ]]; then
			found=1
		fi

		#
		# We do the usage check here, as we do not want to be calling
		# the common parsers then checking for usage here.  Doing so will
		# result in the script exiting with out giving the test options.
		#
		if [[ $arg == "--usage" ]]; then
			show_usage=1
		fi
	done

	#
	# Check to see if the test tools directory exists.  If it does, we do not need to
	# clone the repo.
	#
	attempt_tools_generic "wget"
	attempt_tools_generic "curl -L -O "
	attempt_tools_git

	if [ $show_usage -eq 1 ]; then
		usage $1
	fi
}

install_test_tools "$@"

#
# Variables set by general setup.
#
# TOOLS_BIN: points to the tool directory
# to_home_root: home directory
# to_configuration: configuration information
# to_times_to_run: number of times to run the test
# to_run_label: Label for the run
# to_user: User on the test system running the test
# to_sys_type: for results info, basically aws, azure or local
# to_sysname: name of the system
# to_tuned_setting: tuned setting
#

pushd $curdir 2> /dev/null
source "$TOOLS_BIN/general_setup" "$@"
popd 2> /dev/null
# Gather hardware information
$TOOLS_BIN/gather_data ${curdir}

execute_openssl()
{
	iteration=$1
	for thrds in $threads; do
		out_file=results_${iteration}_iter_${thrds}_threads.data
		if [[ -f $out_file ]]; then
			continue
		fi
		for tst in $test_list; do
			if [[ $to_use_pcp -eq 1 ]]; then
				start_pcp_subset
				results2pcp_multiple "iteration:${iteration},numthreads:${thrds}"
			fi
			if [[ $tst == rsa4096 ]]; then
				options="-seconds $run_time -multi $thrds"
			else
				options="-seconds $run_time -multi $thrds -evp"
			fi
			file=results_${iteration}_iter_${thrds}_threads.data
			start_time=$(retrieve_time_stamp)
			openssl speed ${options} $tst &>> $file
			end_time=$(retrieve_time_stamp)
			echo start_time_${tst} $start_time >> $file
			echo end_time_${tst} $end_time  >> $file
			if [[ $tst != "rsa4096" ]]; then
				tst_out=$(echo $tst | sed "s/-/_/g")
				value=$(grep -i ^"$tst " $file | rev | cut -d' ' -f 1 | rev | sed "s/k//g")
				if [[ $to_use_pcp -eq 1 ]]; then
					results2pcp_multiple  "$tst_out:$value"
				fi
			else
				value=$(grep -i "^rsa " $file | rev | cut -d' ' -f 1 | rev)
				if [[ $to_use_pcp -eq 1 ]]; then
					results2pcp_add_value "rsa4096_decr:$value"
				fi
				value=$(grep -i "^rsa " $file | tr -s ' ' | rev | cut -d' ' -f 2 | rev)
				if [[ $to_use_pcp -eq 1 ]]; then
					results2pcp_add_value "rsa4096_encr:$value"
				fi
				value=$(grep -i "^rsa " $file | tr -s ' ' | rev | cut -d' ' -f 3 | rev)
				if [[ $to_use_pcp -eq 1 ]]; then
					results2pcp_add_value "rsa4096_verify:$value"
				fi
				value=$(grep -i "^rsa " $file | tr -s ' ' | rev | cut -d' ' -f 4 | rev)
				if [[ $to_use_pcp -eq 1 ]]; then
					results2pcp_add_value "rsa4096_sign:$value"
					results2pcp_add_value_commit
				fi
			fi
			if [[ $to_use_pcp -eq 1 ]]; then
				reset_pcp_om
				stop_pcp_subset
			fi
		done
	done
}

create_csv_file()
{
	$TOOLS_BIN/test_header_info --front_matter --results_file $results_file --host $to_configuration --sys_type $to_sys_type --tuned $to_tuned_setting --results_version $GIT_VERSION --test_name $test_name --field_header "Test,threads,ops_per_sec"
	for thr in $threads; do
		files=$(ls results_*_iter_${thr}_threads.data)
		for test in ${test_list}; do
			test_out=$(echo $test | sed "s/-/_/g")
			#
			# Time stamp for multiple runs are meaningless in the csv file, but we add it to keep the time fields
			# present across all wrapper csv files.
			#
			start_time=$(grep "start_time_$test" results_1_iter_${thr}_threads.data | cut -d' ' -f 2  | tail -1 )
			end_time=$(grep "end_time_$test" results_1_iter_${thr}_threads.data | cut -d' ' -f 2  | tail -1 )
			if [[ $test != "rsa4096" ]]; then
				value=$(grep -i ^"$test " $files | rev | cut -d' ' -f 1 | rev | sed "s/k//g" | paste -sd '+' - | bc)
				value=$(echo "($value/${to_times_to_run})*1000" | bc)
				echo $test_out,$thr,$value,$start_time,$end_time >> $results_file
			else
				value=$(grep -i "^rsa " $files | rev | cut -d' ' -f 1 | rev | paste -sd '+' - | bc)
				decr_sec=$(echo "$value/${to_times_to_run}" | bc)
				worker=$(grep -i "^rsa " $files | tr -s ' ' | rev)
				value=$(echo $worker | cut -d' ' -f 2 | rev | paste -sd '+' - | bc)
				encr_sec=$(echo "$value/${to_times_to_run}" | bc)
				value=$(echo $worker | cut -d' ' -f 3 | rev | paste -sd '+' - | bc)
				verify_sec=$(echo "$value/${to_times_to_run}" | bc)
				value=$(echo $worker | cut -d' ' -f 4 | rev | paste -sd '+' - | bc)
				sign_sec=$(echo "$value/${to_times_to_run}" | bc)
				echo ${test_out}_sign,$thr,$sign_sec,$start_time,$end_time >> $results_file
				echo ${test_out}_verify,$thr,$verify_sec,$start_time,$end_time >> $results_file
				echo ${test_out}_encr,$thr,$encr_sec,$start_time,$end_time >> $results_file
				echo ${test_out}_decr,$thr,$decr_sec,$start_time,$end_time >> $results_file
			fi
		done
	done
}

ARGUMENT_LIST=(
	"run_time"
	"threads"
	"tests"
)

NO_ARGUMENTS=(
	"usage"
)

# read arguments
opts=$(getopt \
	--longoptions "$(printf "%s:," "${ARGUMENT_LIST[@]}")" \
	--longoptions "$(printf "%s," "${NO_ARGUMENTS[@]}")" \
	--name "$(basename "$0")" \
	--options "h" \
	-- "$@"
)

eval set --$opts

while [[ $# -gt 0 ]]; do
	case "$1" in
		--run_time)
			run_time=$2
			shift 2
		;;
		--threads)
			threads=$2
			shift 2
		;;
		--tests)
			tests=$2
			shift 2
		;;
		--usage)
			usage $0
		;;
		-h)
			usage $0
		;;
		--)
			break
		;;
		*)
			echo option not found $1
			usage $0
		;;
	esac
done

if [[ $threads == "" ]]; then
	cpus=$(nproc)
	if [[ $cpus -lt 8 ]]; then
		intervals=$cpus
	else
		intervals=8
	fi
	threads=$(${TOOLS_BIN}/generate_intervals --interval $intervals --max_value $cpus)
fi
threads=$(echo $threads | sed "s/,/ /g")

package_tool --no_packages $to_no_pkg_install --wrapper_config $curdir/../openssl.json

# Get PCP setup if we're using it
if [[ $to_use_pcp -eq 1 ]]; then
	source $TOOLS_BIN/pcp/pcp_commands.inc
	setup_pcp
	pcp_cfg=$TOOLS_BIN/pcp/default.cfg
	pcpdir=/tmp/pcp_`date "+%Y.%m.%d-%H.%M.%S"`
	echo "Start PCP"
	echo start_pcp ${pcpdir}/ ${test_name} $pcp_cfg
	start_pcp ${pcpdir}/ ${test_name} $pcp_cfg
	echo returned from start_pcp
fi

rm -rf *csv res*data
if [[ $test_list == "" ]]; then
	test_list="$tests"
else
	test_list=$(echo "$test_list" | sed "s/,/ /g")
fi
for iter in $(seq 1 1 $to_times_to_run); do
	execute_openssl $iter
done
create_csv_file

# Shutdown PCP and clean up after ourselves
if [[ $to_use_pcp -eq 1 ]]; then
	stop_pcp
	shutdown_pcp
fi
$TOOLS_BIN/csv_to_json $to_json_flags --csv_file ${results_file} --output_file results_${test_name}.json
$TOOLS_BIN/verify_results $to_verify_flags --schema_file $script_dir/results_schema.py --class_name openssl_Results --file results_${test_name}.json

echo ${TOOLS_BIN}/save_results --curdir $curdir --home_root $to_home_root --other_files "*_summary,run*log,test_results_report,${pcpdir}" --results $results_file --test_name $test_name --tuned_setting=$to_tuned_setting --version $openssl_wrapper_version --user $to_user
${TOOLS_BIN}/save_results --curdir $curdir --home_root $to_home_root --other_files "*_summary,run*log,test_results_report,${pcpdir}" --results $results_file --test_name $test_name --tuned_setting=$to_tuned_setting --version $openssl_wrapper_version --user $to_user
exit $E_SUCCESS
