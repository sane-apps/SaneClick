#!/bin/bash
# Setapp build only (SaneClickSetapp target). Refuses to build without SaneClick's own
# Setapp public key, then copies it into the app's Resources, where the Setapp
# framework looks for it.
#
# Setapp issues the key when the SaneClick app slot is created in the Setapp portal.
# Download it from the version page ("Download public key") and save it as
# Setapp/setappPublicKey.pem. Never copy another app's key: each Setapp app has its own.
#
# Usage: setapp_public_key_check.sh <key.pem> [destination.pem]
set -euo pipefail

KEY="${1:?usage: setapp_public_key_check.sh <key.pem> [destination.pem]}"
DEST="${2:-}"

fail() {
  echo "error: Setapp public key: $*" >&2
  echo "error: Save SaneClick's key from the Setapp portal as Setapp/setappPublicKey.pem, then build again." >&2
  exit 1
}

[ -f "${KEY}" ] || fail "missing ${KEY}"

# Marker SaneProcess uses for a committed placeholder key (setapp_upload.rb).
if /usr/bin/grep -q "SETAPP-PUBLIC-KEY-PLACEHOLDER" "${KEY}"; then
  fail "${KEY} is the placeholder, not the key the Setapp portal issued"
fi

/usr/bin/openssl pkey -pubin -in "${KEY}" -noout >/dev/null 2>&1 \
  || fail "${KEY} is not a PEM public key"

BITS="$(/usr/bin/openssl pkey -pubin -in "${KEY}" -noout -text 2>/dev/null | /usr/bin/sed -n 's/.*Public-Key: (\([0-9]*\) bit).*/\1/p' | /usr/bin/head -1)"
[ -n "${BITS}" ] && [ "${BITS}" -ge 2048 ] || fail "${KEY} is not an RSA key of at least 2048 bits"

# Keys Setapp issued to our other apps. A copy of one of these would build, but
# Setapp would reject every SaneClick membership check.
SHA="$(/usr/bin/shasum -a 256 "${KEY}" | /usr/bin/cut -d' ' -f1)"
case "${SHA}" in
  0060bda18f2078a1374f3584aeedaee0383d1c7792828128faeedd9d0a6c76e9) fail "${KEY} is SaneBar's key (app 1848), not SaneClick's" ;;
  b411699f9d7e98df60e4778e40666ddf3eb58dd5516a5987feed673e15bc0ee9) fail "${KEY} is SaneHosts' key (app 2200), not SaneClick's" ;;
  2abe5ed68ab41580c571b75bd0b8047a0c5d31d6dd3c5316527882bf6e860768) fail "${KEY} is SaneClip's Mac key, not SaneClick's" ;;
  bcd5de7669bbd777b316fa374c238195cfe5bf02cedad9bfee898b9ec6a9c49c) fail "${KEY} is SaneClip's iOS key, not SaneClick's" ;;
esac

echo "Setapp public key OK: ${BITS}-bit RSA, sha256 ${SHA}"

if [ -n "${DEST}" ]; then
  /bin/mkdir -p "$(/usr/bin/dirname "${DEST}")"
  /bin/cp "${KEY}" "${DEST}"
  echo "Copied to ${DEST}"
fi
