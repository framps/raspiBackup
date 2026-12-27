#!/bin/bash
########################################################################################################################
#
# Sample plugin for raspiBackup.sh
# called before a backup is started
#
# Function: Display CPU temperature
#
# See http://www.linux-tips-and-tricks.de/raspiBackup for additional information
#
#######################################################################################################################
#
#    Copyright (c) 2015,2021 framp at linux-tips-and-tricks dot de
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
#    along with this program.  If not, see <http://www.gnu.org/licenses/>.#
#
#######################################################################################################################

GIT_DATE="$Date: 2026-08-13 20:34:20 +0200$"
GIT_COMMIT="$Sha1: 2f5493d$"

# define functions needed
# use local for all variables so the script namespace is not polluted

function getCPUTemp() {

	DEC_POINT=$(locale decimal_point 2>/dev/null)
	DEC_POINT=${DEC_POINT:-.}

	local temp=$(vcgencmd measure_temp | cut -d '=' -f 2)
	temp="${temp/./$DEC_POINT}"
	echo "$(echo $temp)"
}

# set any variables and prefix all names with ext_ and some unique prefix to use a different namespace than the script
ext_CPUTemp_pre=$(getCPUTemp)

