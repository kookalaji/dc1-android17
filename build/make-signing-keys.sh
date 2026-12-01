#!/usr/bin/env bash
# Generate a set of release signing keys for build/sign.sh into OUTDIR, which should be a RAM disk: the private keys
# must never touch persistent storage unencrypted. Run once and keep the set safe and backed up offline: a new key
# set means every tablet must be wiped to move to it.
# Per the LineageOS signing guide (lineage_wiki pages/signing_builds.md), as make_key would, but without passwords:
# protect the keys by where you keep them. Only .pk8 + .x509.pem are kept; the APEX payload .pem is derived from
# apex.pk8 at signing time.
set -euo pipefail
OUT=${1:?usage: make-signing-keys.sh OUTDIR (a RAM disk)}
OPENSSL=${OPENSSL:-openssl}
[ -d "$OUT" ] && [ -z "$(ls -A "$OUT")" ] || { echo "$OUT must be an existing, empty directory" >&2; exit 1; }
umask 077

# Platform certificates (2048-bit, as make_key's default).
CERTS="bluetooth cyngn-app media networkstack nfc platform releasekey sdk_sandbox shared testcert verity"
# One APEX key (4096-bit: APEX payloads only accept SHA256_RSA4096), used for every APEX's container and payload.
# The guide makes one per APEX (75), but they'd all live in the same place, so separate keys add little isolation.
# build/sign.sh maps every APEX to it.
key() {   # name bits → name.pk8 (PKCS#8 DER, unencrypted) + name.x509.pem (self-signed, SHA-256, ~27 years)
  local name=$1 bits=$2 tmp
  tmp=$(mktemp "$OUT/.key.XXXXXX")
  "$OPENSSL" genrsa -out "$tmp" "$bits" 2>/dev/null
  "$OPENSSL" pkcs8 -topk8 -inform PEM -outform DER -nocrypt -in "$tmp" -out "$OUT/$name.pk8"
  "$OPENSSL" req -new -x509 -sha256 -days 10000 -key "$tmp" -out "$OUT/$name.x509.pem" \
    -subj "${DC1_CERT_SUBJECT:-/O=dc1-lineage/OU=release}/CN=$name" 2>/dev/null
  rm -f "$tmp"
}

n=0
for c in $CERTS; do key "$c" 2048; n=$((n + 1)); done
key apex 4096; n=$((n + 1))
# The guide links testkey to releasekey so anything left on testkey is signed with ours.
ln -sf releasekey.x509.pem "$OUT/testkey.x509.pem"
ln -sf releasekey.pk8 "$OUT/testkey.pk8"
echo "generated $n key pairs in $OUT"
