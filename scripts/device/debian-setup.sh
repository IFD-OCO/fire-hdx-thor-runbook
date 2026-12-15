#!/bin/bash
# Configure networking inside the Debian chroot on LineageOS 14.1.
set -euo pipefail
resolver=${1:?Supply the IPv4 address of the DNS resolver}
[[ $resolver =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]
IFS=. read -r -a octets <<< "$resolver"
for octet in "${octets[@]}"; do
  (( 10#$octet <= 255 ))
done

# Android controls network privileges with these numeric groups.
for entry in aid_inet:3003 aid_net_raw:3004 aid_net_admin:3005; do
  name=${entry%:*}
  gid=${entry#*:}
  if group=$(getent group "$name"); then
    [[ $(cut -d: -f3 <<< "$group") = "$gid" ]]
  else
    groupadd -g "$gid" "$name"
  fi
done
usermod -a -G aid_inet,aid_net_raw root
if id _apt >/dev/null 2>&1; then
  usermod -g aid_inet _apt
fi
printf '%s\n' 'APT::Sandbox::User "root";' > /etc/apt/apt.conf.d/01-android-sandbox

# Replace the image's resolver symlink without following it.
temp_resolver=$(mktemp /etc/resolv.conf.XXXXXXXX)
printf 'nameserver %s\n' "$resolver" > "$temp_resolver"
chmod 644 "$temp_resolver"
mv -Tf "$temp_resolver" /etc/resolv.conf
