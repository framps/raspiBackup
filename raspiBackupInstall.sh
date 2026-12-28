#!/bin/bash
# vim: set ts=4 sts=4 expandtab:
#######################################################################################################################
#
# Script to install raspiBackup from its signed apt repository
#
# Visit http://www.linux-tips-and-tricks.de/raspiBackup for latest code and other details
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

set -eo pipefail

LOG_FILE=$(cut -d'.' -f1 <<< "$(basename "$0")").log
readonly LOG_FILE

readonly REPO_OWNER="${REPO_OWNER:-framps}"
# The trust anchor: Only a repository signed with this key is accepted
readonly REPO_OWNER_GPG_FINGERPRINT="${REPO_OWNER_GPG_FINGERPRINT:-23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24}"
# page apart from GitHub with the key and the steps to verify the signature of this script (raspiBackupInstall.sh.asc)
readonly VERIFY_URL="https://linux-tips-and-tricks.de/gpg/"

readonly RASPIBACKUP=raspiBackup
readonly PACKAGE_NAME=raspibackup

# readonly after the options are parsed, -d sets another download location
REPO_URL="${REPO_URL:-https://${REPO_OWNER}.github.io/${RASPIBACKUP}}"
readonly REPO_SUITE="${REPO_SUITE:-stable}"
readonly REPO_PRE_RELEASE_SUITE="${REPO_PRE_RELEASE_SUITE:-prerelease}"
readonly REPO_COMPONENT="${REPO_COMPONENT:-main}"

readonly KEYRING="/usr/share/keyrings/${PACKAGE_NAME}-archive-keyring.gpg"
# installed by former installations without apt, e.g. raspiBackupInstallUI.sh
readonly LEGACY_SCRIPT="/usr/local/bin/${RASPIBACKUP}.sh"
readonly LEGACY_CONFIG="/usr/local/etc/${RASPIBACKUP}.conf"
readonly SOURCES="/etc/apt/sources.list.d/${PACKAGE_NAME}.sources"
# apt-get and apt-mark wait for the locks of apt and dpkg instead of failing at once, e.g. while apt-daily or unattended-upgrades run
readonly APT_LOCK_TIMEOUT=300   # seconds
readonly APT_LOCK_RETRY=15      # seconds between the checks of the locks, the user is told about each one

# Messages the user has to act on are shown in the system language, if it's one of raspiBackup's languages.
# The other output is English, like the output of apt. raspiBackupConfig of the package has all messages.
LANGUAGE_SYSTEM="${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"
LANGUAGE_SYSTEM="${LANGUAGE_SYSTEM:0:2}"
readonly LANGUAGE_SYSTEM="${LANGUAGE_SYSTEM^^}"
declare -A MESSAGES=(
    [EN:verify_installer]="To verify that this script is signed by framp before it installs anything, follow the steps on %s"
    [DE:verify_installer]="Um zu prüfen, dass dieses Script von framp signiert ist, bevor es etwas installiert, folge den Schritten auf %s"
    [FI:verify_installer]="Jos haluat tarkistaa ennen asennusta, että framp on allekirjoittanut tämän skriptin, noudata ohjeita osoitteessa %s"
    [FR:verify_installer]="Pour vérifier que ce script est signé par framp avant qu'il installe quoi que ce soit, suivez les étapes sur %s"
    [ZH:verify_installer]="如需在安装任何内容之前验证此脚本由 framp 签名, 请按照 %s 上的步骤操作"
    [ES:verify_installer]="Para verificar que este script está firmado por framp antes de que instale algo, siga los pasos en %s"
    [IT:verify_installer]="Per verificare che questo script sia firmato da framp prima che installi qualcosa, seguire i passaggi su %s"

    [EN:verify_continue]="Continue the installation without verifying the script?"
    [DE:verify_continue]="Installation fortsetzen, ohne das Script zu prüfen?"
    [FI:verify_continue]="Jatketaanko asennusta tarkistamatta skriptiä?"
    [FR:verify_continue]="Continuer l'installation sans vérifier le script ?"
    [ZH:verify_continue]="不验证脚本继续安装吗?"
    [ES:verify_continue]="¿Continuar la instalación sin verificar el script?"
    [IT:verify_continue]="Continuare l'installazione senza verificare lo script?"

    [EN:verify_cancelled]="Installation cancelled. Verify the script as described on %s and run it again."
    [DE:verify_cancelled]="Installation abgebrochen. Prüfe das Script wie auf %s beschrieben und starte es noch einmal."
    [FI:verify_cancelled]="Asennus peruutettu. Tarkista skripti osoitteen %s ohjeiden mukaan ja käynnistä se uudelleen."
    [FR:verify_cancelled]="Installation annulée. Vérifiez le script comme décrit sur %s et relancez-le."
    [ZH:verify_cancelled]="安装已取消. 请按照 %s 上的说明验证脚本, 然后重新运行."
    [ES:verify_cancelled]="Instalación cancelada. Verifique el script como se describe en %s y vuelva a ejecutarlo."
    [IT:verify_cancelled]="Installazione annullata. Verificare lo script come descritto su %s ed eseguirlo di nuovo."

    [EN:confirm]="Installing %s %s. Are you sure?"
    [DE:confirm]="%s %s wird installiert. Bist du sicher?"
    [FI:confirm]="Asennetaan %s %s. Oletko varma?"
    [FR:confirm]="Installation de %s %s. Êtes-vous sûr ?"
    [ZH:confirm]="正在安装 %s %s. 确定吗?"
    [ES:confirm]="Instalando %s %s. ¿Está seguro?"
    [IT:confirm]="Installazione di %s %s. Si è sicuri?"

    [EN:already_installed]="%s %s is already installed."
    [DE:already_installed]="%s %s ist bereits installiert."
    [FI:already_installed]="%s %s on jo asennettu."
    [FR:already_installed]="%s %s est déjà installé."
    [ZH:already_installed]="%s %s 已经安装."
    [ES:already_installed]="%s %s ya está instalado."
    [IT:already_installed]="%s %s è già installato."

    [EN:not_in_repository]="%s %s is installed but isn't in the repository. It's replaced by %s."
    [DE:not_in_repository]="%s %s ist installiert, aber nicht im Repository. Es wird durch %s ersetzt."
    [FI:not_in_repository]="%s %s on asennettu, mutta sitä ei ole pakettivarastossa. Se korvataan versiolla %s."
    [FR:not_in_repository]="%s %s est installé mais n'est pas dans le dépôt. Il est remplacé par %s."
    [ZH:not_in_repository]="%s %s 已安装, 但不在软件仓库中. 将由 %s 替换."
    [ES:not_in_repository]="%s %s está instalado pero no está en el repositorio. Se sustituye por %s."
    [IT:not_in_repository]="%s %s è installato ma non è nel repository. Viene sostituito da %s."

    [EN:cancelled]="Installation of %s %s cancelled by user."
    [DE:cancelled]="Installation von %s %s vom Benutzer abgebrochen."
    [FI:cancelled]="Käyttäjä peruutti kohteen %s %s asennuksen."
    [FR:cancelled]="Installation de %s %s annulée par l'utilisateur."
    [ZH:cancelled]="用户已取消 %s %s 的安装."
    [ES:cancelled]="Instalación de %s %s cancelada por el usuario."
    [IT:cancelled]="Installazione di %s %s annullata dall'utente."

    [EN:hold]="Package %s is on hold (apt-mark hold) and can't be changed"
    [DE:hold]="Das Paket %s ist gesperrt (apt-mark hold) und kann nicht geändert werden"
    [FI:hold]="Paketti %s on pidossa (apt-mark hold), eikä sitä voi muuttaa"
    [FR:hold]="Le paquet %s est bloqué (apt-mark hold) et ne peut pas être modifié"
    [ZH:hold]="软件包 %s 已被锁定 (apt-mark hold), 无法更改"
    [ES:hold]="El paquete %s está retenido (apt-mark hold) y no se puede cambiar"
    [IT:hold]="Il pacchetto %s è bloccato (apt-mark hold) e non può essere modificato"

    [EN:hold_release]="Release the hold of %s now?"
    [DE:hold_release]="Die Sperre von %s jetzt aufheben?"
    [FI:hold_release]="Vapautetaanko kohteen %s pito nyt?"
    [FR:hold_release]="Débloquer %s maintenant ?"
    [ZH:hold_release]="现在解除 %s 的锁定吗?"
    [ES:hold_release]="¿Liberar la retención de %s ahora?"
    [IT:hold_release]="Sbloccare %s adesso?"

    [EN:hold_cancelled]="Installation cancelled. Release the hold with '%s' and try again."
    [DE:hold_cancelled]="Installation abgebrochen. Hebe die Sperre mit '%s' auf und versuche es noch einmal."
    [FI:hold_cancelled]="Asennus peruutettu. Vapauta pito komennolla '%s' ja yritä uudelleen."
    [FR:hold_cancelled]="Installation annulée. Débloquez le paquet avec '%s' et réessayez."
    [ZH:hold_cancelled]="安装已取消. 请使用 '%s' 解除锁定后重试."
    [ES:hold_cancelled]="Instalación cancelada. Libere la retención con '%s' e inténtelo de nuevo."
    [IT:hold_cancelled]="Installazione annullata. Sbloccare con '%s' e riprovare."

    [EN:legacy_found]="Found %s %s installed without apt in %s"
    [DE:legacy_found]="%s %s ist ohne apt in %s installiert"
    [FI:legacy_found]="%s %s on asennettu ilman apt:ia kohteeseen %s"
    [FR:legacy_found]="%s %s est installé sans apt dans %s"
    [ZH:legacy_found]="发现未通过 apt 安装的 %s %s, 位于 %s"
    [ES:legacy_found]="%s %s está instalado sin apt en %s"
    [IT:legacy_found]="%s %s è installato senza apt in %s"

    [EN:legacy_migrated]="It's migrated to the package %s. Kept are:"
    [DE:legacy_migrated]="Es wird auf das Paket %s migriert. Erhalten bleiben:"
    [FI:legacy_migrated]="Se siirretään pakettiin %s. Säilytetään:"
    [FR:legacy_migrated]="Il est migré vers le paquet %s. Sont conservés :"
    [ZH:legacy_migrated]="它将迁移到软件包 %s. 保留以下内容:"
    [ES:legacy_migrated]="Se migra al paquete %s. Se conservan:"
    [IT:legacy_migrated]="Viene migrato al pacchetto %s. Vengono mantenuti:"

    [EN:legacy_config]="the configuration %s, new options are added"
    [DE:legacy_config]="die Konfiguration %s, neue Optionen werden hinzugefügt"
    [FI:legacy_config]="asetukset %s, uudet valinnat lisätään"
    [FR:legacy_config]="la configuration %s, les nouvelles options sont ajoutées"
    [ZH:legacy_config]="配置 %s, 将添加新选项"
    [ES:legacy_config]="la configuración %s, se añaden las opciones nuevas"
    [IT:legacy_config]="la configurazione %s, vengono aggiunte le nuove opzioni"

    [EN:legacy_extensions]="the extensions in %s"
    [DE:legacy_extensions]="die Erweiterungen in %s"
    [FI:legacy_extensions]="laajennukset kohteessa %s"
    [FR:legacy_extensions]="les extensions dans %s"
    [ZH:legacy_extensions]="%s 中的扩展"
    [ES:legacy_extensions]="las extensiones en %s"
    [IT:legacy_extensions]="le estensioni in %s"

    [EN:legacy_timer]="the backup timer (systemd or cron), %s is still available"
    [DE:legacy_timer]="der Backup-Timer (systemd oder cron), %s ist weiterhin verfügbar"
    [FI:legacy_timer]="varmuuskopioajastin (systemd tai cron), %s on edelleen käytettävissä"
    [FR:legacy_timer]="le minuteur de sauvegarde (systemd ou cron), %s reste disponible"
    [ZH:legacy_timer]="备份定时器 (systemd 或 cron), %s 仍然可用"
    [ES:legacy_timer]="el temporizador de copia de seguridad (systemd o cron), %s sigue disponible"
    [IT:legacy_timer]="il timer di backup (systemd o cron), %s resta disponibile"

    [EN:legacy_revert]="The former installation is saved and the migration can be reverted with"
    [DE:legacy_revert]="Die bisherige Installation wird gesichert und die Migration kann rückgängig gemacht werden mit"
    [FI:legacy_revert]="Aiempi asennus tallennetaan, ja siirron voi perua komennolla"
    [FR:legacy_revert]="L'installation précédente est sauvegardée et la migration peut être annulée avec"
    [ZH:legacy_revert]="之前的安装已保存, 可以使用以下命令撤销迁移"
    [ES:legacy_revert]="La instalación anterior se guarda y la migración se puede deshacer con"
    [IT:legacy_revert]="L'installazione precedente viene salvata e la migrazione può essere annullata con"

    [EN:installed]="%s %s installed successfully"
    [DE:installed]="%s %s erfolgreich installiert"
    [FI:installed]="%s %s asennettu onnistuneesti"
    [FR:installed]="%s %s installé avec succès"
    [ZH:installed]="%s %s 安装成功"
    [ES:installed]="%s %s instalado correctamente"
    [IT:installed]="%s %s installato correttamente"

    [EN:configure_later]="To configure %s for individual needs use"
    [DE:configure_later]="Um %s individuell zu konfigurieren, verwende"
    [FI:configure_later]="Määritä %s omiin tarpeisiisi komennolla"
    [FR:configure_later]="Pour configurer %s selon vos besoins, utilisez"
    [ZH:configure_later]="如需按个人需求配置 %s, 请使用"
    [ES:configure_later]="Para configurar %s según sus necesidades use"
    [IT:configure_later]="Per configurare %s secondo le proprie esigenze usare"

    [EN:configure_now]="Starting raspiBackupConfig to configure %s for individual needs"
    [DE:configure_now]="raspiBackupConfig wird gestartet, um %s individuell zu konfigurieren"
    [FI:configure_now]="Käynnistetään raspiBackupConfig, jotta %s voidaan määrittää omiin tarpeisiisi"
    [FR:configure_now]="Démarrage de raspiBackupConfig pour configurer %s selon vos besoins"
    [ZH:configure_now]="正在启动 raspiBackupConfig, 按个人需求配置 %s"
    [ES:configure_now]="Iniciando raspiBackupConfig para configurar %s según sus necesidades"
    [IT:configure_now]="Avvio di raspiBackupConfig per configurare %s secondo le proprie esigenze"

    [EN:failed]="Installation failed (or has been cancelled)"
    [DE:failed]="Installation fehlgeschlagen (oder abgebrochen)"
    [FI:failed]="Asennus epäonnistui (tai se peruutettiin)"
    [FR:failed]="L'installation a échoué (ou a été annulée)"
    [ZH:failed]="安装失败 (或已被取消)"
    [ES:failed]="La instalación ha fallado (o se ha cancelado)"
    [IT:failed]="Installazione non riuscita (o annullata)"

    [EN:check_log]="Check %s for details"
    [DE:check_log]="Details stehen in %s"
    [FI:check_log]="Katso lisätietoja tiedostosta %s"
    [FR:check_log]="Consultez %s pour plus de détails"
    [ZH:check_log]="详情请查看 %s"
    [ES:check_log]="Consulte %s para más detalles"
    [IT:check_log]="Consultare %s per i dettagli"
)
readonly MESSAGES

msg() { # key [parameters] - message in the system language, English if it isn't supported
    local text="${MESSAGES[${LANGUAGE_SYSTEM}:$1]:-${MESSAGES[EN:$1]}}"
    shift
    # shellcheck disable=SC2059 # the format is a message of the table above
    printf "${text}\n" "$@"
}


usage() {
    cat <<-EOF_USAGE
Usage: raspiBackupInstall.sh [options] [<file.deb>]

Installs ${RASPIBACKUP} as Debian package from its signed apt repository. An installation of
${RASPIBACKUP} without apt is migrated to the package.

    curl -fsSL https://${REPO_OWNER}.github.io/${RASPIBACKUP}/raspiBackupInstall.sh | bash
    curl -fsSL https://${REPO_OWNER}.github.io/${RASPIBACKUP}/raspiBackupInstall.sh | bash -s -- <options>

Options:

    -p, --prerelease          install the most current pre-release (beta or release candidate)
                              instead of the current release, like 'raspiBackupConfig -p'
    -y, --yes                 don't ask for confirmation
    -d, --download-url <url>  download the key and the package from <url> instead of GitHub,
                              e.g. from a mirror, and use it as apt source
    -v, --verbose             display the commands of each step
    -h, --help                display this help

Argument:

    <file.deb>                install this downloaded package instead of adding the repository.
                              Its signature <file.deb>.sig is verified against the key below.
                              Updates have to be installed manually then

Examples:

    ... | bash -s -- -y            install the current release without any question
    ... | bash -s -- -p            install the most current pre-release
    ... | bash -s -- -d <url>      install from a mirror at <url>
    ./raspiBackupInstall.sh ${PACKAGE_NAME}_<version>_all.deb
                                   install a downloaded package

Steps:

    1. download the public key of framp and accept it only with the fingerprint
       ${REPO_OWNER_GPG_FINGERPRINT}, wherever it's downloaded from
    2. store it in ${KEYRING}
    3. add the repository in ${SOURCES},
       trusting only this key (Signed-By)
    4. install the package ${PACKAGE_NAME} with apt, which verifies the signature of the
       repository and the checksum of the package

After the installation:

    sudo raspiBackupConfig        configure ${RASPIBACKUP}
    sudo raspiBackupConfig -U     update to the latest version (menu M3)
    sudo raspiBackupConfig -p     install the most current pre-release
    sudo raspiBackupConfig -S     revert a pre-release to the current release
    sudo raspiBackupConfig -u     uninstall ${RASPIBACKUP} and remove the repository

Environment (default value):

    REPO_OWNER                    framps
    REPO_OWNER_GPG_FINGERPRINT    23A2E977F377FC31CE44DC9C4B9E02DBACA4DD24
    REPO_URL                      https://<REPO_OWNER>.github.io/${RASPIBACKUP}, -d takes precedence
    REPO_SUITE                    stable
    REPO_PRE_RELEASE_SUITE        prerelease
    REPO_COMPONENT                main

EOF_USAGE
}


err() {
    local rc="$1"
    echo ""
    echo "??? Unexpected error occured with RC $rc"
    local i=0
    local FRAMES=${#BASH_LINENO[@]}
    for ((i = FRAMES - 2; i >= 0; i--)); do
        echo '  File' \""${BASH_SOURCE[i + 1]}"\", line ${BASH_LINENO[i]}, in "${FUNCNAME[i + 1]}"
        sed -n "${BASH_LINENO[i]}{s/^/    /;p}" "${BASH_SOURCE[i + 1]}"
    done
    exit 42
}

ask_yes_no() {
    # $1 -n  set "no" as default, else it's "yes"
    # $2.. prompt
    local default choices answer
    default=y
    choices="Yn"
    if [[ "$1" == -n ]] ; then
        shift
        default=n
        choices="yN"
    fi

    if (( ASSUME_YES )) ; then
        echo "$* [${choices}] y"
        return 0
    fi

    # read from terminal, stdin might be the script itself (curl ... | bash)
    read -r -s -n 1 -p "$* [${choices}] " answer < /dev/tty

    # The -s above and the following echo "..." handle
    #   - a single 'Enter' keystroke with its newline
    #   - compared to the missing newline otherwise
    echo "${answer}"
    if [[ "${answer}" =~ [yYjJ] ]] || [[ "${answer}${default}" == "y" ]]; then
        true
    else
        false
    fi
}

cleanup() {
    rm -rf "${TMP_DIR}"
    if (( $1 == 0 || CANCELLED )); then
        # a cancel by the user was already reported, it's no failure
        : rm -f "$LOG_FILE"
    else
        echo ""
        echo "??? $(msg failed)"
        echo "!!! $(msg check_log "$LOG_FILE")"
    fi
}

apt_lock_holder() {
    # writes the pid of a process holding a lock of apt or dpkg, false if none is held
    # /proc/locks: '1: POSIX  ADVISORY  WRITE <pid> <major>:<minor>:<inode> 0 EOF', waiting processes have '->' as 2nd field
    local f dev ino
    for f in /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock /var/cache/apt/archives/lock; do
        read -r dev ino < <(stat -c '%d %i' "$f" 2>/dev/null) || continue
        awk -v id="$(printf '%02x:%02x:%d' $(( (dev >> 8) & 0xfff )) $(( (dev & 0xff) | ((dev >> 12) & 0xfff00) )) "$ino")" \
            '$2 != "->" && $6 == id { print $5; found=1; exit } END { exit !found }' /proc/locks && return 0
    done
    return 1
}

apt_run() {
    # apt-get or apt-mark with its arguments. Waits up to APT_LOCK_TIMEOUT seconds while another process uses apt,
    # e.g. apt-daily or unattended-upgrades: apt-get update doesn't wait for its lock at all, the others only with
    # DPkg::Lock::Timeout and then write a line each second. Messages go to stderr, some apt calls discard stdout.
    local pid name waited=0
    while pid="$(apt_lock_holder)"; do
        name="$(cat "/proc/${pid}/comm" 2>/dev/null || echo "?")"
        if (( waited >= APT_LOCK_TIMEOUT )); then
            echo "??? apt is still in use by process ${pid} (${name}) after ${waited} seconds. Try again later." >&2
            exit 42
        fi
        echo "--- apt is in use by process ${pid} (${name}). Retrying in ${APT_LOCK_RETRY} seconds (waited ${waited} of at most ${APT_LOCK_TIMEOUT} seconds)" >&2
        sleep "${APT_LOCK_RETRY}"
        (( waited += APT_LOCK_RETRY ))
    done
    # the short time between the check and apt locking
    $SUDO "$1" -o DPkg::Lock::Timeout="${APT_LOCK_RETRY}" "${@:2}"
}

check_required_tools() {
    local req_cmd cmd pkg is_debian

    # And what about 'apt/apt-get'? Is this a Debian system?
    is_debian=y
    command -v apt-get > /dev/null || is_debian=n
    grep -e "^ID=" -e "^ID_LIKE=" /etc/os-release | grep "debian" > /dev/null || is_debian=n
    if [[ "$is_debian" != y ]] ; then
        echo "Doesn't seem to be a Debian system. This script won't work!"
        return 42
    fi

    for req_cmd in  curl@curl  gpg@gnupg ; do
        cmd="${req_cmd%@*}"
        pkg="${req_cmd#*@}"
        if ! command -v "${cmd}" > /dev/null ; then
            echo ""
            echo "Problem: Required command '${cmd}' is not installed!"
            ask_yes_no -n "Should '${cmd}' from package '${pkg}' being installed now (otherwise you have to do it manually)?" || return 42
            echo "--- Installing '${pkg}'"
            apt_run apt-get install -y "${pkg}"
        fi
    done
}

get_gpg_key() {
    # Download the key and keep only the key with the expected fingerprint.
    # Uses a temporary GPG home, the user's keyring isn't touched.
    local keyfile="${TMP_DIR}/${PACKAGE_NAME}-archive-keyring.gpg"
    local validity

    echo ""
    echo "--- Retrieving ${REPO_OWNER}'s GPG key from ${REPO_URL}"
    if (( VERBOSE )) ; then
        echo "    > using command:"
        echo "    >     curl -fsSL ${REPO_URL}/${PACKAGE_NAME}-archive-keyring.gpg"
    fi
    curl -fsSL "${REPO_URL}/${PACKAGE_NAME}-archive-keyring.gpg" -o "${keyfile}" || return 42

    export GNUPGHOME="${TMP_DIR}/gnupg"
    mkdir -m 700 "${GNUPGHOME}"
    gpg --batch --quiet --import "${keyfile}" 2>/dev/null || true

    # The fingerprint has to be the one of the primary key (the fpr record right after pub), and no other key may
    # contain it: a key of somebody else with the public key as subkey has the same fingerprint, and the export
    # below would contain that key too
    if ! gpg --batch --with-colons --list-keys "${REPO_OWNER_GPG_FINGERPRINT}" 2>/dev/null \
            | awk -F: -v fpr="${REPO_OWNER_GPG_FINGERPRINT}" '$1 == "pub" { keys++; primary = 1; next }
                $1 == "fpr" && primary && $10 == fpr { found = 1 } { primary = 0 } END { exit !(keys == 1 && found) }' ; then
        echo ""
        echo "??? The downloaded key doesn't have the expected fingerprint ${REPO_OWNER_GPG_FINGERPRINT}"
        echo "??? Somebody might have tampered with the key. Installation aborted!"
        echo ""
        gpg --show-keys --list-options no-show-uid-validity "${keyfile}" || true
        return 42
    fi

    # The fingerprint matches, so trust the key in the temporary GNUPGHOME. Otherwise gpg reports
    # its validity as "unknown" and warns that the key isn't certified, which only confuses users.
    echo "${REPO_OWNER_GPG_FINGERPRINT}:6:" | gpg --batch --quiet --import-ownertrust 2>/dev/null || true
    gpg --batch --quiet --check-trustdb 2>/dev/null || true

    validity="$(gpg --batch --with-colons --list-keys "${REPO_OWNER_GPG_FINGERPRINT}" | awk -F: '$1 == "pub" { print $2 }')"
    if [[ "${validity}" =~ [rei] ]] ; then
        echo "??? The key ${REPO_OWNER_GPG_FINGERPRINT} is revoked, expired or invalid. Installation aborted!"
        return 42
    fi

    # export just this key, anything else contained in the download is dropped
    gpg --batch --export "${REPO_OWNER_GPG_FINGERPRINT}" > "${TMP_DIR}/keyring.gpg"

    echo "--- Key accepted:"
    gpg --batch --list-keys --keyid-format long --list-options no-show-uid-validity "${REPO_OWNER_GPG_FINGERPRINT}" | sed -e 's/^/    /'
}

add_repository() {
    echo "--- Installing key in ${KEYRING}"
    $SUDO install -m 644 -D "${TMP_DIR}/keyring.gpg" "${KEYRING}"

    echo "--- Adding repository ${REPO_URL} in ${SOURCES}"
    $SUDO tee "${SOURCES}" > /dev/null <<-EOF_SOURCES
Types: deb
URIs: ${REPO_URL}
Suites: ${REPO_SUITE} ${REPO_PRE_RELEASE_SUITE}
Components: ${REPO_COMPONENT}
Signed-By: ${KEYRING}
EOF_SOURCES
    $SUDO chmod 644 "${SOURCES}"
    if (( VERBOSE )) ; then
        sed -e 's/^/    > /' "${SOURCES}"
        echo "    > Signed-By: apt accepts this repository only if it's signed with the key in ${KEYRING}"
        echo "    >            and that key isn't trusted for any other repository."
    fi

    echo ""
    echo "--- Updating package lists (verifies the repository signature)"
    # Only refresh the raspiBackup repository, the system ones don't matter here
    mkdir -p "${TMP_DIR}/empty"
    if ! apt_run apt-get update \
            -o Dir::Etc::sourcelist="${SOURCES}" \
            -o Dir::Etc::sourceparts="${TMP_DIR}/empty" \
            -o APT::Get::List-Cleanup="0" ; then
        echo "??? The repository couldn't be read or its signature isn't valid"
        return 42
    fi
}

ask_verified() {
    # Before anything is installed or any key is stored: who doubts this script is signed by framp can stop and verify
    # it with the steps on VERIFY_URL. A modified script can drop the question, but the steps on the page don't depend on it
    echo ""
    echo "--- $(msg verify_installer "${VERIFY_URL}")"
    if ! ask_yes_no "--- $(msg verify_continue)" ; then
        echo "!!! $(msg verify_cancelled "${VERIFY_URL}")"
        CANCELLED=1
        return 42
    fi
}

release_hold() {
    # apt-get install -y refuses to change a held package
    # no pipe: with pipefail grep -q can fail the pipe (SC2337)
    if ! grep -qx "${PACKAGE_NAME}" < <(apt-mark showhold 2>/dev/null) ; then
        return 0
    fi

    echo ""
    echo "!!! $(msg hold "${PACKAGE_NAME}")"
    if ! ask_yes_no -n "--- $(msg hold_release "${PACKAGE_NAME}")" ; then
        echo "!!! $(msg hold_cancelled "sudo apt-mark unhold ${PACKAGE_NAME}")"
        CANCELLED=1
        return 42
    fi
    if (( VERBOSE )) ; then
        echo "    > using command:"
        echo "    >     sudo apt-mark unhold ${PACKAGE_NAME}"
    fi
    apt_run apt-mark unhold "${PACKAGE_NAME}" || return 42
}

repository_versions() {
    # "<suite> <version>" of every version of the package in the repository, the installed one only if it's listed there
    apt-cache madison "${PACKAGE_NAME}" \
        | awk -F' [|] ' '{ gsub(/ /, "", $2); split($3, u, " "); split(u[2], s, "/"); if (s[1] != "") print s[1], $2 }' | sort -u
}

installed_version() {
    # version of the installed package, empty if it isn't installed (also if only its configuration files are left)
    dpkg-query -W -f '${Status} ${Version}\n' "${PACKAGE_NAME}" 2>/dev/null | awk '$3 == "installed" { print $4 }'
}

latest_release() {
    # the highest version of the release suite
    local suite v max=""
    while read -r suite v ; do
        [[ "${suite}" == "${REPO_SUITE}" ]] || continue
        if [[ -z "${max}" ]] || dpkg --compare-versions "${v}" gt "${max}" ; then
            max="${v}"
        fi
    done < <(repository_versions)
    echo "${max}"
}

latest_pre_release() {
    # The most current pre-release, like raspiBackupConfig -p: the highest version of the pre-release suite newer than
    # the latest release. Of the same version a release candidate comes before a beta
    local suite v latest_release="" max=""
    while read -r suite v ; do
        if [[ "${suite}" == "${REPO_SUITE}" ]] ; then
            if [[ -z "${latest_release}" ]] || dpkg --compare-versions "${v}" gt "${latest_release}" ; then
                latest_release="${v}"
            fi
        elif [[ "${suite}" == "${REPO_PRE_RELEASE_SUITE}" && "${v}" == *"~"* ]] ; then
            if [[ -z "${max}" ]] || dpkg --compare-versions "${v}" gt "${max}" ; then
                max="${v}"
            fi
        fi
    done < <(apt-cache madison "${PACKAGE_NAME}" \
        | awk -F' [|] ' '{ gsub(/ /, "", $2); split($3, u, " "); split(u[2], s, "/"); print s[1], $2 }')
    if [[ -n "${max}" && -n "${latest_release}" ]] && ! dpkg --compare-versions "${max}" gt "${latest_release}" ; then
        max=""
    fi
    echo "${max}"
}

install_from_repository() {
    local version pre_release installed
    local -a apt_options=()
    version="$(LC_ALL=C apt-cache policy "${PACKAGE_NAME}" | awk '$1 == "Candidate:" { print $2 }')"
    if (( PRE_RELEASE )) ; then
        pre_release="$(latest_pre_release)"
        # without a pre-release newer than the latest release the current version is installed
        if [[ -n "${pre_release}" ]] ; then
            version="${pre_release}"
        else
            echo "--- No pre-release newer than the current version available, installing the current version"
        fi
    fi

    # apt never downgrades by itself: the candidate is the installed version if it's higher than every version of the
    # repository, e.g. because it was removed from the repository or is a fix for one tester, which is in no suite
    installed="$(installed_version)"
    if [[ -n "${installed}" && "${version}" == "${installed}" ]] ; then
        if awk -v v="${installed}" '$2 == v { found = 1 } END { exit !found }' < <(repository_versions) ; then
            echo ""
            echo "--- $(msg already_installed "${RASPIBACKUP}" "${installed}")"
            ALREADY_INSTALLED=1
            return 0
        fi
        version="$(latest_release)"
        (( PRE_RELEASE )) && [[ -n "${pre_release}" ]] && version="${pre_release}"
        if [[ -n "${version}" ]] ; then
            echo ""
            echo "!!! $(msg not_in_repository "${RASPIBACKUP}" "${installed}" "${version}")"
            apt_options+=(--allow-downgrades)
        fi
    fi

    if [[ -z "${version}" || "${version}" == "(none)" ]] ; then
        echo "??? Package ${PACKAGE_NAME} not found in repository ${REPO_URL}"
        return 42
    fi

    echo ""
    if ! ask_yes_no -n "--- $(msg confirm "${RASPIBACKUP}" "${version}")" ; then
        echo "!!! $(msg cancelled "${RASPIBACKUP}" "${version}")"
        CANCELLED=1
        return 42
    fi

    release_hold || return $?

    echo ""
    echo "--- Installing ${RASPIBACKUP} package and all dependencies"
    if (( VERBOSE )) ; then
        echo "    > using command:"
        echo "    >     sudo apt-get install -y ${apt_options[*]:+${apt_options[*]} }${PACKAGE_NAME}=${version}"
    fi
    # dependencies come from the system repositories which might be outdated
    apt_run apt-get update > /dev/null || true
    apt_run apt-get install -y "${apt_options[@]}" "${PACKAGE_NAME}=${version}" || return 42
}

verify_local_package() {
    # $1 deb file, signature in $1.sig
    local deb="$1" signer
    echo ""
    echo "--- Verifying $(basename "${deb}") was created by framp"

    if [[ ! -f "${deb}.sig" ]] ; then
        echo "??? Signature file ${deb}.sig not found"
        return 42
    fi

    if (( VERBOSE )) ; then
        echo "    > using command:"
        echo "    >     gpg --verify ${deb}.sig ${deb}"
        gpg --batch --verify-options no-show-uid-validity --verify "${deb}.sig" "${deb}" 2>&1 | sed -e 's/^/    > /' || true
    fi

    # VALIDSIG <signing key fpr> ... <primary key fpr>, only the downloaded key is in GNUPGHOME
    signer="$(gpg --batch --status-fd 1 --verify "${deb}.sig" "${deb}" 2>/dev/null \
        | awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print $NF }')" || true

    if [[ "${signer}" != "${REPO_OWNER_GPG_FINGERPRINT}" ]] ; then
        echo "??? SIGNATURE IS NOT VALID. The package wasn't created by ${REPO_OWNER} or was modified!"
        if ! (( VERBOSE )) ; then
            gpg --batch --verify-options no-show-uid-validity --verify "${deb}.sig" "${deb}" || true
        fi
        return 42
    fi
    echo "--- Signature is valid"
}

install_local_package() {
    local deb version
    deb="$(realpath "$1")"
    version="$(dpkg-deb -f "${deb}" Version)"

    echo ""
    if ! ask_yes_no -n "--- $(msg confirm "${RASPIBACKUP}" "${version}")" ; then
        echo "!!! $(msg cancelled "${RASPIBACKUP}" "${version}")"
        CANCELLED=1
        return 42
    fi

    release_hold || return $?

    echo ""
    echo "--- Installing ${RASPIBACKUP} package and all dependencies"
    if (( VERBOSE )) ; then
        echo "    > using command:"
        echo "    >     sudo apt-get install --allow-downgrades -y ${deb}"
    fi
    apt_run apt-get update > /dev/null || true
    apt_run apt-get install --allow-downgrades -y "${deb}" || return 42
}

report_legacy_installation() {
    # A former installation without apt is replaced by the package. dpkg overwrites its files
    # raspiBackup.sh and raspiBackupInstallUI.sh, postinst adds new options to the configuration.
    if grep -q " installed$" < <(dpkg-query -W -f '${Status}' "${PACKAGE_NAME}" 2>/dev/null) ; then
        return 0
    fi
    if [[ ! -f "${LEGACY_SCRIPT}" || -L "${LEGACY_SCRIPT}" ]] ; then
        return 0
    fi

    echo ""
    echo "--- $(msg legacy_found "${RASPIBACKUP}" "$(grep -m1 -oP '^VERSION="\K[^"]*' "${LEGACY_SCRIPT}" 2>/dev/null || true)" "${LEGACY_SCRIPT}")"
    echo "--- $(msg legacy_migrated "${PACKAGE_NAME}")"
    [[ -f "${LEGACY_CONFIG}" ]] && echo "    - $(msg legacy_config "${LEGACY_CONFIG}")"
    echo "    - $(msg legacy_extensions "$(dirname "${LEGACY_SCRIPT}")")"
    echo "    - $(msg legacy_timer "${LEGACY_SCRIPT}")"
    echo "--- $(msg legacy_revert)"
    echo "    sudo raspiBackupConfig -M"
}

finish() {
    (( ALREADY_INSTALLED )) || echo "--- $(msg installed "${RASPIBACKUP}" "$(dpkg-query -W -f '${Version}' "${PACKAGE_NAME}")")"

    # Due to systemd components in the installed debian package there is the following warning shown by apt-get:
    #
    #   Warning: The unit file, source configuration file or drop-ins of raspiBackup.service changed on disk.
    #            Run 'systemctl daemon-reload' to reload units.
    #
    # So doing as advised now:
    if command -v systemctl > /dev/null ; then
        echo "--- Reload systemd units"
        $SUDO systemctl daemon-reload || true
    fi
}


VERBOSE=0
ASSUME_YES=0
PRE_RELEASE=0
ALREADY_INSTALLED=0     # install_from_repository found the version to install installed already
while (( $# > 0 )) ; do
    case "$1" in
           -h|--help) usage
                      exit 0
                      ;;
        -v|--verbose) VERBOSE=1
                      shift
                      continue
                      ;;
            -y|--yes) ASSUME_YES=1
                      shift
                      continue
                      ;;
     -p|--prerelease) PRE_RELEASE=1
                      shift
                      continue
                      ;;
   -d|--download-url) if [[ ! "$2" =~ ^(https?|file):// ]] ; then
                          echo "Error: Option '$1' needs the URL of the repository, e.g. https://framps.github.io/${RASPIBACKUP}"
                          exit 42
                      fi
                      REPO_URL="${2%/}"
                      shift 2
                      continue
                      ;;
    esac

    if [[ "$1" =~ ^- ]] ; then
        echo "Error: Unknown option '$1'!"
        exit 42
    fi

    break
done
readonly REPO_URL

LOCAL_DEB="$1"
if [[ -n "${LOCAL_DEB}" && ! -f "${LOCAL_DEB}" ]] ; then
    echo "Error: Package file '${LOCAL_DEB}' not found!"
    exit 42
fi

SUDO=""
if (( EUID != 0 )) ; then
    SUDO="sudo"
fi

TMP_DIR="$(mktemp -d)"
# set when the user answers no, cleanup doesn't report a failure then
CANCELLED=0

trap 'err $?' ERR
trap 'cleanup $?' SIGINT SIGTERM SIGHUP EXIT

# enable logging
rm -f "$LOG_FILE"
exec 1> >(stdbuf -i0 -o0 -e0 tee -ia "$LOG_FILE")
exec 2> >(stdbuf -i0 -o0 -e0 tee -ia "$LOG_FILE" >&2)

ask_verified || exit $?
check_required_tools || exit $?
get_gpg_key || exit $?

# Handle errors manually from here on. Seems to be better (for the user...)
trap '' ERR

if [[ -n "${LOCAL_DEB}" ]] ; then
    verify_local_package "${LOCAL_DEB}" || exit $?
else
    add_repository || exit $?
fi
report_legacy_installation
if [[ -n "${LOCAL_DEB}" ]] ; then
    install_local_package "${LOCAL_DEB}" || exit $?
else
    install_from_repository || exit $?
fi
finish

if (( ASSUME_YES )) ; then
    cat <<EOF_RBC

$(msg configure_later "${RASPIBACKUP}")

    sudo raspiBackupConfig
EOF_RBC
else
    echo ""
    echo "--- $(msg configure_now "${RASPIBACKUP}")"
    # use the terminal directly, stdout and stderr are piped into the log.
    # Use the real terminal device and not /dev/tty: sudo with use_pty doesn't
    # detect /dev/tty as the user's terminal and doesn't switch it into raw mode,
    # so whiptail doesn't receive any keystrokes
    tty_dev="/dev/$(ps -o tty= -p $$ | tr -d ' ')"
    [[ -c "${tty_dev}" ]] || tty_dev=/dev/tty
    $SUDO raspiBackupConfig < "${tty_dev}" > "${tty_dev}" 2> "${tty_dev}" || true
fi
