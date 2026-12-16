#!/bin/bash
#######################################################################################################################
#
# raspiBackup regression test constants
#
#######################################################################################################################
#
#    Copyright (C) 2013-2019 framp at linux-tips-and-tricks dot de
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

BACKUPTYPE_DD="dd"
BACKUPTYPE_DDZ="ddz"
BACKUPTYPE_TAR="tar"
BACKUPTYPE_TGZ="tgz"
BACKUPTYPE_RSYNC="rsync"

BOOTMODE_DD="-B-"
BOOTMODE_TAR="-B+"

# MOUNT_HOST and DEPLOYED_IP can be set outside, e.g. for QEMU user networking (RPI_EMU_NETWORK=user):
# MOUNT_HOST=10.0.2.2 (the host as seen from the VM) and DEPLOYED_IP an ssh host alias for localhost port 2222
MOUNT_HOST=${MOUNT_HOST:-192.168.0.194}	# host used to mount remote backup dir
DEPLOYED_IP=${DEPLOYED_IP:-192.168.0.191}	# IP of simulated Raspberry
EXPORT_DIR="/nfs/backup"	# backup directory on host which holds the backups and is exported
BACKUP_DIR="regression"		# -> /nfs/regression_N and /nfs/regression_P

LOG_REGRESSION="raspiBackupRegression.log"
LOG_COMPLETED="raspiBackupRegressionCompleted.log"

EXIT_ON_FAILURE=1		# exit tests on failure

# VM reachable? With a bridged network (tap) by ping, with QEMU user networking the VM can't be pinged
# from the host, so ssh is used
function isVMUp() {
	if [[ ${RPI_EMU_NETWORK:-tap} == "user" ]]; then
		ssh -o ConnectTimeout=5 -o BatchMode=yes "root@$DEPLOYED_IP" true &>/dev/null
	else
		ping -c 1 "$DEPLOYED_IP" &>/dev/null
	fi
}
