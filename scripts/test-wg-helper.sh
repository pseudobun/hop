#!/bin/bash
# Checks the WireGuard helper's argument and config validation without root: extracts the
# script from WireGuardPrivilege.swift, points it at a temp dir owned by you, fakes wg-quick.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/conf" "$tmp/tools"
uid=$(id -u)
sed -n '/static let controlScript = #"""/,/^    """#/p' hop/Plugins/WireGuard/WireGuardPrivilege.swift | sed '1d;$d' | sed 's/^    //' |
    sed -e "s|configs=/private/etc/wireguard|configs=$tmp/conf|" -e "s|here=/Library/PrivilegedHelperTools/dev.pseudobun.hop.wg|here=$tmp|" \
        -e "s|%u \"\$p\")\" == 0|%u \"\$p\")\" == $uid|" > "$tmp/control"
printf '#!/bin/sh\nexec /opt/homebrew/opt/bash/bin/bash "$@"\n' > "$tmp/tools/bash"
printf '#!/bin/bash\necho "RAN $*"\n' > "$tmp/tools/wg-quick"
printf '#!/bin/bash\necho "wireguard-tools v1.0.1 - x"\n' > "$tmp/tools/wg"
chmod 700 "$tmp/tools"/*
echo "[Interface]" > "$tmp/conf/good.conf"; chmod 600 "$tmp/conf/good.conf"
echo x > "$tmp/conf/loose.conf"; chmod 666 "$tmp/conf/loose.conf"
ln -s good.conf "$tmp/conf/link.conf"

fails=0
expect() { # <want rc> <args…>
    local want=$1; shift
    local rc=0 out
    out=$(/bin/bash "$tmp/control" "$@" 2>&1) || rc=$?
    if [[ $rc != "$want" ]]; then echo "FAIL control $* -> $rc (want $want): $out"; fails=$((fails + 1)); else echo "ok   control $*"; fi
    if [[ $want != 0 && "$out" == RAN* ]]; then echo "FAIL control $* ran wg-quick"; fails=$((fails + 1)); fi
}
expect 0 up good
expect 0 down good
expect 2 up ../x
expect 2 up 'a;b'
expect 2 up '$(id)'
expect 2 up 1234567890123456
expect 2 up missing
expect 2 up loose
expect 2 up link
expect 2 down good extra
expect 2 rm good
expect 0 list
expect 0 version
[[ $(/bin/bash "$tmp/control" version) == 1.0.1 ]] || { echo "FAIL version"; fails=$((fails + 1)); }
(( fails == 0 )) && echo "helper checks passed"
exit $fails
