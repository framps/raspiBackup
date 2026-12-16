#!/bin/bash
#######################################################################################################################
#
# raspiBackup regression test
#
#######################################################################################################################
#
#    Copyright (c) 2013, 2026 framp at linux-tips-and-tricks dot de
#
#    This program is free software: you can redistribute it and/or modify
#    it under the terms of the GNU General Public License as published by
#    the Free Software Foundation, either version 3 of the License, or
#    (at your option) any later version.
#
#    This program is distributed in the hope that it will be useful,
#    but WITHOUT ANY WARRANTY; without even the implied warranty of
#    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
#    GNU General Public License for more details.
#
#    You should have received a copy of the GNU General Public License
#    along with this program.  If not, see <http://www.gnu.org/licenses/>.
#
#######################################################################################################################

SCRIPT_DIR=$( cd "$( dirname "${BASH_SOURCE[0]}")"; pwd | xargs readlink -f)
source "$SCRIPT_DIR"/constants.sh

SMARTRECYCLE_TEST=1
BACKUP_TEST=1
UNIT_TEST=1
RESTORE_TEST=1
MESSAGE_TEST=1
KEEP_VM=0
SHELLCHECK_TEST=1

EMAIL_NOTIFICATION=1

ENVIRONMENTS_TO_TEST="usb"
TYPES_TO_TEST1=( "dd" "tar" "tgz" "rsync" )
TYPES_TO_TEST2=( "tar --tarCompressionTool lz4" "tar --tarCompressionTool zstd")
TYPES_TO_TEST=( "${TYPES_TO_TEST1[@]}" "${TYPES_TO_TEST2[@]}" )
MODES_TO_TEST="n p"
BOOTMODE_TO_TEST="d t"

if [[ "$1" == "-h" ]]; then
	echo "Environments types modes bootmodes"
	exit 42
fi

# email notifications only if an email address is configured
if [[ -f email.conf ]]; then
	NOTIFY_EMAIL="$(<email.conf)"
else
	EMAIL_NOTIFICATION=0
fi

if [[ ! -d $EXPORT_DIR/${BACKUP_DIR}_N || ! -d $EXPORT_DIR/${BACKUP_DIR}_P ]]; then
	echo "Creating target backup directies"
	sudo mkdir -p $EXPORT_DIR/${BACKUP_DIR}_N &>/dev/null
	sudo mkdir -p $EXPORT_DIR/${BACKUP_DIR}_P &>/dev/null
fi

if (( BACKUP_TEST )); then
	echo "Cleaning up backup directories"
	sudo rm -rf $EXPORT_DIR/${BACKUP_DIR}_N/* > /dev/null
	sudo rm -rf $EXPORT_DIR/${BACKUP_DIR}_P/* > /dev/null
fi

function d() {
	echo "$(date +%Y%m%d-%H%M%S)"
}

function sshexec() { # cmd
	echo "Executing $*"
	ssh "root@$DEPLOYED_IP" "$@"
}

function standardBackupTest() {

	local env type mode bootmode options

	read -r env type mode bootmode options <<< "$*"
	local rc
	echo "$(d) Starting BACKUP $env $type $mode $bootmode $options" >> $LOG_COMPLETED
	./raspiBackupTest.sh "$env" "$type" "$mode" "$bootmode" "$options"
	rc=$?
	{
		echo "@@@============================================================"
		echo "@@@================== BACKUP raspiBackup.log =================="
		echo "@@@============================================================"
		cat raspiBackup.log
		echo "@@@================================================================"
		echo "@@@================== BACKUP raspiBackupTest.log =================="
		echo "@@@================================================================"
	} >> $LOG_REGRESSION
	cat raspiBackupTest.log >> $LOG_REGRESSION

	if [[ $rc != 0 ]]; then
		echo "$(d) Failed BACKUP $env $type $mode $bootmode $options" >> $LOG_COMPLETED
		echo "??? Backup regression test failed"
		if (( $EMAIL_NOTIFICATION )); then
			echo "End: $endTime" | mailx -s "??? Backup regression test failed" "$NOTIFY_EMAIL"
		fi
		exit 127
	fi

	echo "$(d) Completed BACKUP $1 $2 $3 $4" >> $LOG_COMPLETED
	sudo losetup -D
}

function standardRestoreTest() {

	echo "$(d) Starting RESTORETEST" >> $LOG_COMPLETED
	./raspiRestoreTest.sh
	rc=$?
	{
		echo "@@@============================================================="
		echo "@@@================== RESTORE raspiBackup.log =================="
		echo "@@@============================================================="
		cat raspiBackup.log
		echo "@@@================================================================="
		echo "@@@================== RESTORE raspiBackupTest.log =================="
		echo "@@@================================================================="
	} >> $LOG_REGRESSION

	cat raspiRestoreTest.log >> $LOG_REGRESSION

	if [[ $rc != 0 ]]; then
		echo "$(d) Failed RESTORE $1 $2 $3 $4" >> $LOG_COMPLETED
		echo "??? Restore regression test failed"
		if (( $EMAIL_NOTIFICATION )); then
			echo "End: $endTime" | mailx -s "??? Restore regression test failed" "$NOTIFY_EMAIL"
		fi
		exit 127
	fi
	echo "$(d) Completed RESTORE $1 $2 $3 $4" >> $LOG_COMPLETED
	sudo losetup -D
}

function smartRecycleTest() {

	local rc

	sudo ./raspiBackup7412Test.sh
	rc=$?
	{
		echo "@@@====================================================================="
		echo "@@@================== RECYCLE raspiBackup7412Test.log =================="
		echo "@@@====================================================================="
	} >> $LOG_REGRESSION
	cat raspiBackup72412Test.log >> $LOG_REGRESSION

	if [[ $rc != 0 ]]; then
		echo "??? 7412 regression test failed" >> $LOG_COMPLETED
		if (( $EMAIL_NOTIFICATION )); then
			echo "End: $endTime" | mailx -s "??? 7412 regression test failed" "$NOTIFY_EMAIL"
		fi
		exit 127
	fi
}

#if (( $UID != 0 )); then
#	echo "Call me as root"
#	exit 1
#fi

rm -- *.log >/dev/null

if (( SHELLCHECK_TEST )); then
	echo "Executing shellsheck ..."
	if ! ./shellcheck.sh; then
		exit
	fi
fi

if (( MESSAGE_TEST )); then
	echo "Executin message test ..."
	if ! ./checkMessages.sh; then
		exit
	fi
fi

if (( UNIT_TEST )); then
	echo "Executing unit tests ..."
       sudo ./unitTests.sh
fi

if (( SMARTRECYCLE_TEST )); then
       echo "Executing msart recycle tests ..."
       smartRecycleTest
fi

startTime=$(date +%Y-%M-%d/%H:%m:%S)
echo "Start: $startTime"
if (( EMAIL_NOTIFICATION )); then
	echo "Start: $startTime" | mailx -s "--- Backup regression started" "$NOTIFY_EMAIL"
fi

if (( BACKUP_TEST )); then
	for environment in ${ENVIRONMENTS_TO_TEST[@]}; do
		for mode in ${MODES_TO_TEST[@]}; do
			for type in "${TYPES_TO_TEST[@]}"; do
				t="$(cut -f 1 -d " " <<< "$type")"
				o="$(cut -f 2- -d " " <<< "$type")"
				[[ "$t" == "$o" ]] && o="" # there is no option for type
				[[ $type =~ dd && $mode == "p" ]] && continue # dd not supported for -P
				for bootmode in ${BOOTMODE_TO_TEST[@]}; do
					[[ $bootmode == "t" &&  ( $type =~ dd || $mode == "p" ) ]] && continue # -B+ not supported for -P and dd
					standardBackupTest "$environment" "$t" "$mode" "$bootmode" "$o"
				done
			done
		done
	done
fi

if (( ! KEEP_VM )); then
	echo "Shuting down"
	sshexec "shutdown -h now"
	sudo pkill qemu
fi

if (( RESTORE_TEST )); then
	standardRestoreTest
fi

#(( $ATTACH_LOG )) && attach="-A $LOG_COMPLETED"
echo ":-) Raspibackup regression test finished successfully"
if (( EMAIL_NOTIFICATION )); then
	echo "" | mailx -s ":-) Raspibackup regression test finished sucessfully" "$NOTIFY_EMAIL"
fi
