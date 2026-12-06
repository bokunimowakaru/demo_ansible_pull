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
signing_fingerprint="8E8AA51206B067F5ABEB0F8A64DF05D17D3E2866"
gnupg_home="/etc/ota-demo/update-gnupg"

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

if [[ ! -d $gnupg_home || -L $gnupg_home || ! -O $gnupg_home ]]; then
    fail "The trusted GPG keyring is missing or is not owned by root: ${gnupg_home}"
fi
gnupg_mode="$(/usr/bin/stat -c '%a' -- "$gnupg_home")" ||
    fail "Could not inspect the trusted GPG keyring."
if [[ $gnupg_mode != 700 ]]; then
    fail "The trusted GPG keyring must have mode 0700: ${gnupg_home}"
fi
key_fingerprints="$(
    GNUPGHOME="$gnupg_home" /usr/bin/gpg --batch --with-colons --list-keys |
        /usr/bin/awk -F: '$1 == "pub" { primary = 1; next } primary && $1 == "fpr" { print toupper($10); primary = 0 }'
)" || fail "Could not read the trusted GPG keyring."
if [[ $key_fingerprints != "$signing_fingerprint" ]]; then
    fail "The trusted GPG keyring must contain only the configured signing key."
fi

cd /
if /usr/bin/env -i \
    HOME=/root \
    USER=root \
    LOGNAME=root \
    PATH="$safe_path" \
    GNUPGHOME="$gnupg_home" \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    /usr/bin/ansible-pull -o \
        --verify-commit \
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
