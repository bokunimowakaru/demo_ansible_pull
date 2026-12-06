#!/bin/bash
###############################################################################
# 更新用ツール update.sh for Ansible
#
#                                             (c) 2026 by 国野亘 <bokunimo.net>
###############################################################################

target="pb04_ota_rollback/site.yml"
log_label="[Updater][pb04]: "
sleep_max=60
safe_path="/usr/sbin:/usr/bin:/sbin:/bin"

set -Eeuo pipefail
PATH="$safe_path"
export PATH
umask 077

fail() {
    printf '%s\n' "$1" >&2
    exit 1
}

if [[ $EUID -ne 0 ]]; then
    fail "This updater must be run through sudo."
fi

if [[ ! ${SUDO_UID:-} =~ ^[1-9][0-9]*$ ]]; then
    fail "Could not identify the sudo caller."
fi

passwd_entry="$(/usr/bin/getent passwd "$SUDO_UID")" || fail "Could not look up the sudo caller."
IFS=: read -r sudo_user _ _ _ _ user_home _ <<< "$passwd_entry"
if [[ -z $sudo_user || $user_home != /* ]]; then
    fail "Could not determine the sudo caller's home directory."
fi

if (( $# > 1 )); then
    fail "Usage: update.sh [${user_home}/ota-log/demo_ansible.log]"
fi
expected_log_path="${user_home}/ota-log/demo_ansible.log"
requested_log_path="${1:-$expected_log_path}"
if [[ $requested_log_path != "$expected_log_path" ]]; then
    fail "The log path must be ${expected_log_path}."
fi
log_path="$expected_log_path"

log() {
    printf '%s %s%s\n' "$(/usr/bin/date '+%Y/%m/%d %R')" "$log_label" "$1" |
        /usr/sbin/runuser -u "$sudo_user" -- /usr/bin/tee -a -- "$log_path"
}

log "Started"
log "target    = ${target}"
log "log_path  = ${log_path}"
log "sleep_max = ${sleep_max} secs"
/usr/bin/sleep "$(( RANDOM % sleep_max ))"
log "Start ansible-pull"

cd /
if /usr/bin/env -i \
    HOME=/root \
    USER=root \
    LOGNAME=root \
    PATH="$safe_path" \
    LC_ALL=C \
    /usr/bin/ansible-pull -o \
        -U https://bokunimo.net/git/demo_ansible_pull.git \
        -c local \
        "$target" 2>&1 |
    /usr/sbin/runuser -u "$sudo_user" -- /usr/bin/tee -a -- "$log_path"; then
    log "Done jobs"
else
    status=$?
    log "ansible-pull failed with status ${status}"
    exit "$status"
fi

exit 0
