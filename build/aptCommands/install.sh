#!/bin/bash

#######################################################################################################################
#
# 	 Install built raspiBackup Debian package
#
#######################################################################################################################
#
#    Copyright (c) 2026 framp at linux-tips-and-tricks dot de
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

set -euo pipefail

# shellcheck disable=1091
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../scripts/common.sh"
LOG_FILE=$(cut -d'.' -f1 <<< "$(basename "$0")").log
readonly LOG_FILE

cleanup() {
	show "Cleaning up"
	if (( $1 == 0 )); then
		rm -f "$LOG_FILE"
	else
		echo "??? Installation failed"
		echo "Check $LOG_FILE for details"
	fi
}

trap 'err $?' ERR
#trap 'cleanup $?' SIGINT SIGTERM SIGHUP EXIT

exec 1> >(stdbuf -i0 -o0 -e0 tee -ia "$LOG_FILE")
exec 2> >(stdbuf -i0 -o0 -e0 tee -ia "$LOG_FILE" >&2)

# if no option was used don't delete old raspiBackup package
cmd=${1:-i}
# option ca will delete raspiBackup and rsync packages to test whether dependent packages will also be installed
# option c only raspiBackup
if [[ $cmd =~ ^-c ]]; then
	if [[ $cmd =~ a$ ]]; then
		show "Clean installation of raspiBackup and rsync"
		sudo apt remove -y raspibackup rsync || true
		echo ""
		echo "******************************************************************"
		echo "Attention: Might have uninstalled packages depending on rsync too!"
		echo "           Please check the output..."
		echo "           ... and reinstall needed packages afterwards manually!"
		echo "******************************************************************"
		echo ""
	else
		show "Removing raspiBackup ..."
		sudo apt purge -y raspibackup || true
	fi
fi

DEB="$(realpath "$DEB_TGT/raspibackup$(cat "$DEB_TGT/VERSION").deb")"

show "Package verification"
gpg --verbose --verify "$DEB".sig "$DEB"

show "Install package and all dependencies"
sudo apt-get install --allow-downgrades -y "$DEB"

show "Show installation result"
apt-cache policy raspibackup

show "Files provided"
dpkg -L raspibackup

dpkg --list | grep raspibackup
