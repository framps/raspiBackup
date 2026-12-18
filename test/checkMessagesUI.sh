#!/bin/bash

#######################################################################################################################
#
# 	Check if there are unused or undefined messaged messages in raspiBackupConfig
#
#######################################################################################################################
#
#    Copyright (c) 2022 framp at linux-tips-and-tricks dot de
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

echo "Searching for message constants not used..."

messages=0

grep -E '^.*=\$\(\(SCNT\+\+\)\)' ../installation/raspiBackupConfig.messages > messages.dat
echo "" > msg.dat

while read line; do
	if [[ "$line" =~ (.*)=\$\(\(SCNT\+\+\)\) ]]; then
		name=${BASH_REMATCH[1]}
	fi
    echo $name >> msg.dat
    (( messages ++))
done < messages.dat

while read line; do
   [[ "$line" == MSG_UNDEFINED ]] && continue    # used by getMessageText as message 0 for an undefined message constant
   cnt=$(grep -c "[^\[]\$$line" ../installation/raspiBackupConfig.sh)
   if [[ $cnt == 0 ]]; then
   	echo "$line: $cnt"
   fi
done < msg.dat | uniq

echo "Found messages: $messages"

rm msg.dat
rm messages.dat
