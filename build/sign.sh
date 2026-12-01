#!/usr/bin/env bash
# Sign one DC-1 user build with your release keys. Run by `build/dc1.sh sign` in its own container with NO network:
# /in = the build's target_files.zip + otatools.zip (read-only), /keys = your key directory (read-only: <name>.pk8 +
# <name>.x509.pem for releasekey platform shared media networkstack nfc sdk_sandbox bluetooth apex, as made by
# build/make-signing-keys.sh), /out = an empty output directory, /opt/aosp-testcerts = build/testcerts (public AOSP
# test certificates, no keys). Keys are copied to /dev/shm only and removed on exit. System tools are called by absolute path, and
# otatools goes LAST on PATH, so build-produced binaries can't stand in for system tools while keys are present.
# Output: /out/system.img (signed), /out/ota.zip (system-only A/B OTA) + sha256sums.txt.
# LineageOS signing guide: sign_target_files_apks (APKs with our certs; every APEX container + payload with one apex
# key), then images regenerated from the signed target files.
# otatools runs while the keys are present. The build's own otatools.zip works, but for images you publish, build
# otatools-package from a separate, unpatched LineageOS checkout at the same revisions and pass that zip instead
# (build/dc1.sh sign <out> <keys> <trusted otatools.zip>).
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
IN=/in OUTD=/out SRCKEYS=/keys
[ -f "$SRCKEYS/releasekey.pk8" ] && [ -f "$SRCKEYS/apex.pk8" ] || { echo "sign.sh: no keys in $SRCKEYS" >&2; exit 1; }
[ -f "$IN/target_files.zip" ] && [ -f "$IN/otatools.zip" ] || { echo "sign.sh: $IN incomplete" >&2; exit 1; }

T=$(/usr/bin/mktemp -d /tmp/otatools.XXXXXX)
/usr/bin/unzip -q "$IN/otatools.zip" -d "$T"
KEYS=$(/usr/bin/mktemp -d /dev/shm/dc1keys.XXXXXX)
trap '/usr/bin/rm -rf "$KEYS" "$T"' EXIT
umask 077
/usr/bin/cp -P "$SRCKEYS"/*.pk8 "$SRCKEYS"/*.x509.pem "$KEYS"/
/usr/bin/openssl pkcs8 -in "$KEYS/apex.pk8" -inform DER -nocrypt -out "$KEYS/apex.pem"
# Only now, and last: the build's signing tools (signapk, avbtool, …) for what the system doesn't provide.
export PATH="$PATH:$T/bin"

# From the LineageOS signing guide (lineage-23.x).
APEXAPKS="com.android.appsearch.apk AdServicesApk FederatedCompute HalfSheetUX HealthConnectBackupRestore
HealthConnectController OsuLogin SafetyCenterResources ServiceConnectivityResources ServiceUwbResources
ServiceWifiResources TelecomServiceResources TelecomUi WebAppService WifiDialog"
# Every APEX the build lists in META/apexkeys.txt gets our apex key (container + payload), except PRESIGNED ones
# (com.android.apex.cts.shim stays as shipped). A hardcoded list misses the GSI's prebuilt VNDK APEXes. Names come
# from build output, so only plain names are accepted.
APEXES=$(/usr/bin/unzip -p "$IN/target_files.zip" META/apexkeys.txt | /usr/bin/grep -v PRESIGNED \
  | /usr/bin/sed -nE 's/^name="([A-Za-z0-9._-]+)\.c?apex".*/\1/p')
[ -n "$APEXES" ] || { echo "sign.sh: no APEXes in META/apexkeys.txt" >&2; exit 1; }
echo ">> $(echo "$APEXES" | wc -w) APEXes to sign"
# Key paths in the arguments are relative ($K, under the signing directory below): sign_target_files_apks names
# the OTA cert inside otacerts.zip by the path it was given, and an absolute one would put the signer's temp path
# in the image.
K=keys
args=()
# "$a.apk", exactly as the LineageOS guide: com.android.appsearch.apk → com.android.appsearch.apk.apk (the real name in the
# AppSearch APEX). Stripping .apk first left it unmapped, and signapk fell back to an AOSP default key path (2026-10-23).
for a in $APEXAPKS; do args+=(--extra_apks "$a.apk=$K/releasekey"); done
# APKs inside APEXes whose default key isn't releasekey: they share a UID with system apps signed by that key.
args+=(--extra_apks "NfcNciApex.apk=$K/nfc")   # com.android.nfcservices (android.uid.nfc), lineage-23.2
# -d maps only releasekey/platform/shared/media/networkstack/sdk_sandbox/bluetooth, so the nfc cert in SELinux
# mac_permissions kept the test cert while the app above got ours (caught by the mac_permissions check, 2026-10-25).
args+=(-k "build/make/target/product/security/nfc=$K/nfc")
# -o replaces the OTA keys (META/otakeys.txt), which include LineageOS's own updater key: map it to ours, so the
# image trusts updates signed with our releasekey only.
args+=(-k "vendor/lineage/build/target/product/security/lineage=$K/releasekey")
for a in $APEXES; do args+=(--extra_apks "$a.apex=$K/apex" --extra_apex_payload_key "$a.apex=$K/apex.pem"); done

# sign_target_files_apks rewrites the certs in SELinux mac_permissions.xml by reading the OLD (test) certs at their
# source-tree paths, relative to the working directory, and silently skips any it can't find: without them every
# platform app kept the AOSP test cert's seinfo and the signed build booted to a blank screen (2026-10-25). The
# container gets the public AOSP test certs (build/testcerts, from lineage-24.0 build/make) at those paths; pinned here
# by their DER sha256.
TC=/opt/aosp-testcerts
for pin in platform:c8a2e9bccf597c2fb6dc66bee293fc13f2fc47ec77bc6b2b0d52c11f51192ab8 media:465983f7791f2abeb43ea2cbdc7f21a8260b72bc08a55c839fc1a43bc741a81e \
           shared:28bbfe4a7b97e74681dc55c2fbb6ccb8d6c74963733f6af6ae74d8c3a6e879fd networkstack:e1dbadce60dc080d15b58a014b0dcf9400e24de23fa00b287a5a982bfebda2ee \
           nfc:fae9122a8721d6e2a196d2224dffcf773c9127e2bb956cbddb40b009192ffdfd sdk_sandbox:abf21f9e2af1d881cc673fddcefa6ed9c269a437bd64b279cf45844cfd589126 \
           bluetooth:a6ccc500ff0e7421200eb66a7fe174ef1b00e52ca91727070cbedf061ff76c35 testkey:a40da80a59d170caa950cf15c18c454d47a39b26989d8b640ecd745ba71bf5dc; do  # gitleaks:allow (sha256 of public AOSP test certificates, not secrets)
  k=${pin%%:*} h=${pin#*:}
  got=$(/usr/bin/openssl x509 -in "$TC/build/make/target/product/security/$k.x509.pem" -outform DER | /usr/bin/sha256sum | cut -c1-${#h})
  [ "$got" = "$h" ] || { echo "sign.sh: test cert $k doesn't match its pin" >&2; exit 1; }
done
W=$(/usr/bin/mktemp -d /tmp/sign.XXXXXX)
echo ">> signing"
/usr/bin/ln -s "$TC/build" "$W/build" && /usr/bin/ln -s "$KEYS" "$W/$K"
( cd "$W" && "$T/bin/sign_target_files_apks" -o -d "$K" "${args[@]}" "$IN/target_files.zip" "$W/signed-target_files.zip" )
echo ">> regenerating images"
"$T/bin/img_from_target_files" "$W/signed-target_files.zip" "$W/signed-img.zip"
/usr/bin/unzip -o -q "$W/signed-img.zip" system.img -d "$W"

# Proof: framework-res in the signed target files carries our platform certificate.
want=$(/usr/bin/openssl x509 -in "$KEYS/platform.x509.pem" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':' | tr 'A-F' 'a-f')
/usr/bin/unzip -o -q "$W/signed-target_files.zip" 'SYSTEM/framework/framework-res.apk' -d "$W/check"
if command -v apksigner >/dev/null; then
  got=$(apksigner verify --print-certs "$W/check/SYSTEM/framework/framework-res.apk" | sed -n 's/.*certificate SHA-256 digest: //p' | head -1)
else
  got=$(keytool -printcert -jarfile "$W/check/SYSTEM/framework/framework-res.apk" | sed -n 's/.*SHA256: //p' | head -1 | tr -d ':' | tr 'A-F' 'a-f')
fi
[ "$got" = "$want" ] || { echo "sign.sh: framework-res is not signed with our platform key (${got:-none})" >&2; exit 1; }
echo ">> framework-res signed with our platform key (${got:0:16}…)"

# Proof: the image's OTA cert list names only our releasekey, by its relative path (no signer paths in the image).
/usr/bin/unzip -o -q "$W/signed-target_files.zip" 'SYSTEM/etc/security/otacerts.zip' -d "$W/check"
ota=$(/usr/bin/unzip -Z1 "$W/check/SYSTEM/etc/security/otacerts.zip")
[ "$ota" = "$K/releasekey.x509.pem" ] || { echo "sign.sh: unexpected otacerts.zip entries: $ota" >&2; exit 1; }

# Proof: every SELinux mac_permissions.xml in the signed target files maps seinfo "platform" to our platform cert and
# holds none of the AOSP test certs.
/usr/bin/python3 - "$W/signed-target_files.zip" "$KEYS" "$TC/build/make/target/product/security" <<'PY2' || { echo "sign.sh: SELinux mac_permissions still name test certs, refusing" >&2; exit 1; }
import glob, os, re, subprocess, sys, zipfile
tf, keys, tc = sys.argv[1:4]
der = lambda p: subprocess.run(["/usr/bin/openssl", "x509", "-in", p, "-outform", "DER"], check=True, capture_output=True).stdout.hex()
ours = der(os.path.join(keys, "platform.x509.pem"))
tests = {os.path.basename(p): der(p) for p in glob.glob(os.path.join(tc, "*.x509.pem"))}
z = zipfile.ZipFile(tf); bad = []; plat = 0
for n in z.namelist():
    if not n.endswith("mac_permissions.xml"):
        continue
    x = z.read(n).decode(errors="replace").lower()
    bad += [f"{n}: {k}" for k, h in tests.items() if h in x]
    for sig, seinfo in re.findall(r'signature="([0-9a-f]+)".*?seinfo value="([^"]+)"', x, re.S):
        if seinfo == "platform":
            plat += 1
            if sig != ours:
                bad.append(f"{n}: platform seinfo isn't our platform cert")
print(f"   mac_permissions: {plat} platform entries, {len(bad)} problems" + (": " + "; ".join(bad) if bad else ""))
sys.exit(1 if bad or not plat else 0)
PY2

# OTA package: system only, signed with releasekey. A GSI's target files have no
# META/ab_partitions.txt (ota_from_target_files needs it even with --partial), so a copy gets one naming system;
# --partial keeps vbmeta out (the DC-1 boots with verification disabled in its own vbmeta).
echo ">> building the OTA package"
/usr/bin/cp "$W/signed-target_files.zip" "$W/ota-tf.zip"
/usr/bin/mkdir -p "$W/abp/META" && echo system >"$W/abp/META/ab_partitions.txt"
( cd "$W/abp" && /usr/bin/zip -q -u "$W/ota-tf.zip" META/ab_partitions.txt )
( cd "$W" && "$T/bin/ota_from_target_files" -k "$K/releasekey" --partial system "$W/ota-tf.zip" "$W/ota.zip" ) >"$W/ota.log" 2>&1 \
  || { /usr/bin/tail -20 "$W/ota.log" >&2; echo "sign.sh: ota_from_target_files failed" >&2; exit 1; }
/usr/bin/rm -f "$W/ota-tf.zip"
# The OTA comes from the build's otatools, which also held the keys, and its payload is compressed, so scanning its raw
# bytes alone proves little. So: only the entries an A/B OTA has, every byte of the zip a known structure, our otacert,
# and the payload rebuilt operation by operation must be byte-identical to the system.img scanned below (each block
# written once, every byte of its data area an operation's data or the signature, no trailing compressed data, no
# unknown manifest fields). The rest (headers, extras, directory, comment, small entries decompressed, manifest,
# signatures) goes to the key scan as ota-parts.bin, along with the raw ota.zip.
/usr/bin/python3 - "$W/ota.zip" "$W/system.img" "$W" "$KEYS/releasekey.x509.pem" <<'PY3' || { echo "sign.sh: OTA package check failed, refusing" >&2; exit 1; }
import bz2, hashlib, lzma, os, struct, subprocess, sys, zipfile, zlib
ota, img, work, cert = sys.argv[1:5]
ENTRIES = {"payload.bin", "payload_properties.txt", "apex_info.pb", "care_map.pb", "META-INF/com/android/metadata",
           "META-INF/com/android/metadata.pb", "META-INF/com/android/otacert"}
raw = open(ota, "rb").read()
z = zipfile.ZipFile(ota)
infos = sorted(z.infolist(), key=lambda i: i.header_offset)
names = [i.filename for i in infos]
if len(names) != len(set(names)) or not set(names) <= ENTRIES or "payload.bin" not in names:
    sys.exit(f"unexpected OTA entries: {sorted(names)}")
if len(z.comment) > 8192:
    sys.exit("oversized zip comment")
# Every byte of the zip is a local header, member data, a data descriptor, the central directory or the end record
# (with its comment): no unexplained space. Headers, extras, directory and comment go to the scan as they are.
scan = bytearray()
pos = 0
for i in infos:
    if i.header_offset != pos: sys.exit(f"zip: gap or overlap before {i.filename}")
    h = raw[pos:pos + 30]
    if h[:4] != b"PK\x03\x04": sys.exit(f"zip: bad local header for {i.filename}")
    flags, method = struct.unpack("<HH", h[6:10])
    nlen, xlen = struct.unpack("<HH", h[26:30])
    lextra = raw[pos + 30 + nlen:pos + 30 + nlen + xlen]
    if xlen > 64 or len(i.extra) > 64: sys.exit(f"zip: oversized extra field for {i.filename}")
    scan += raw[pos:pos + 30 + nlen + xlen]
    pos += 30 + nlen + xlen + i.compress_size
    if flags & 0x08:
        d = 16 if raw[pos:pos + 4] == b"PK\x07\x08" else 12
        scan += raw[pos:pos + d]; pos += d
    if i.filename != "payload.bin":
        data = raw[i.header_offset + 30 + nlen + xlen:i.header_offset + 30 + nlen + xlen + i.compress_size]
        if method == 8:
            d = zlib.decompressobj(-15); plain = d.decompress(data)
            if not d.eof or d.unused_data: sys.exit(f"zip: trailing data in {i.filename}")
        elif method == 0: plain = data
        else: sys.exit(f"zip: compression {method} in {i.filename}")
        if zlib.crc32(plain) != i.CRC or len(plain) != i.file_size: sys.exit(f"zip: bad data for {i.filename}")
        scan += plain
    elif method != 0: sys.exit("zip: payload.bin is compressed")
eocd = raw.rfind(b"PK\x05\x06")
cd_size, cd_off = struct.unpack("<II", raw[eocd + 12:eocd + 20])
if cd_off != pos or cd_off + cd_size != eocd or eocd + 22 + len(z.comment) != len(raw):
    sys.exit("zip: unexplained bytes around the central directory")
scan += raw[cd_off:]
der = lambda pem: subprocess.run(["/usr/bin/openssl", "x509", "-outform", "DER"], input=pem, check=True,
                                 capture_output=True).stdout
if der(z.read("META-INF/com/android/otacert")) != der(open(cert, "rb").read()):
    sys.exit("otacert is not our releasekey")
meta = dict(l.split("=", 1) for l in z.read("META-INF/com/android/metadata").decode().splitlines() if "=" in l)
if meta.get("ota-type") != "AB":
    sys.exit(f"ota-type {meta.get('ota-type')}")

# The payload, rebuilt operation by operation, must be byte-identical to the scanned system.img: each destination
# block written exactly once and the partition covered exactly, every byte of the data area an operation's data or
# the signature, compressed streams with nothing after them. Manifest and signatures go to the scan.
def varint(b, i):
    n = s = 0
    while True:
        c = b[i]; i += 1; n |= (c & 0x7f) << s; s += 7
        if c < 0x80: return n, i
def fields(b):
    i = 0
    while i < len(b):
        k, i = varint(b, i); fn, wt = k >> 3, k & 7
        if wt == 0: v, i = varint(b, i)
        elif wt == 1: v = b[i:i+8]; i += 8
        elif wt == 5: v = b[i:i+4]; i += 4
        elif wt == 2: l, i = varint(b, i); v = b[i:i+l]; i += l
        else: sys.exit(f"payload manifest: wire type {wt}")
        yield fn, v
def one(fs, n, default=None):
    vals = [v for f, v in fs if f == n]
    if len(vals) > 1: sys.exit(f"payload manifest: field {n} repeated")
    return vals[0] if vals else default
p = z.open("payload.bin")
head = p.read(24)
if head[:4] != b"CrAU": sys.exit("payload.bin: bad magic")
ver, msize, metasig = struct.unpack(">QQI", head[4:24])
if ver != 2 or msize > 1 << 20 or metasig > 2048: sys.exit("payload header out of bounds")
manifest = p.read(msize); scan += head + manifest + p.read(metasig)
blob_start = 24 + msize + metasig
blob_len = z.getinfo("payload.bin").file_size - blob_start
mf = list(fields(manifest))
# block_size, signatures offset/size, minor_version, partitions, max_timestamp, dynamic partition metadata,
# partial_update, apex_info, security_patch_level
if {f for f, _ in mf} - {3, 4, 5, 12, 13, 14, 15, 16, 17, 18}:
    sys.exit(f"payload manifest: unexpected fields {sorted({f for f, _ in mf} - {3, 4, 5, 12, 13, 14, 15, 16, 17, 18})}")
bs = one(mf, 3, 4096)
sig_off, sig_len = one(mf, 4, 0), one(mf, 5, 0)
if not 0 < sig_len <= 2048: sys.exit("payload signature size out of bounds")
parts = [list(fields(v)) for f, v in mf if f == 13]
if [one(pt, 1).decode() for pt in parts] != ["system"]: sys.exit("payload must hold exactly one partition, system")
pt = parts[0]
# name, new_partition_info, operations, fec_roots, version
if {f for f, _ in pt} - {1, 7, 8, 16, 17}:
    sys.exit(f"system update: unexpected fields {sorted({f for f, _ in pt} - {1, 7, 8, 16, 17})}")
info = list(fields(one(pt, 7)))
size, want_hash = one(info, 1), one(info, 2)
if size % bs: sys.exit("partition size not a whole number of blocks")
nblocks = size // bs
written = bytearray(nblocks)
ops = [list(fields(v)) for f, v in pt if f == 8]
spans = [(sig_off, sig_len)]
p.seek(blob_start + sig_off); scan += p.read(sig_len)
out = os.path.join(work, "payload-system.img")
with open(out, "wb") as o:
    o.truncate(size)
    for op in ops:
        typ, off, ln = one(op, 1, 0), one(op, 2, 0), one(op, 3, 0)
        if {f for f, _ in op} - {1, 2, 3, 6, 8}: sys.exit("operation with unexpected fields (source ops?)")
        dst = [dict(fields(v)) for f, v in op if f == 6]
        for e in dst:
            s0, n = e.get(1, 0), e.get(2, 0)
            if n == 0 or s0 + n > nblocks: sys.exit("extent outside the partition")
            if any(written[s0:s0 + n]): sys.exit("a block is written twice")
            written[s0:s0 + n] = b"\x01" * n
        dst_bytes = sum(e.get(2, 0) for e in dst) * bs
        if typ == 6:
            if ln: sys.exit("ZERO operation with data")
            continue
        if typ not in (0, 1, 8): sys.exit(f"operation type {typ} not allowed")
        spans.append((off, ln))
        p.seek(blob_start + off); data = p.read(ln)
        h = one(op, 8)
        if h is None or hashlib.sha256(data).digest() != h: sys.exit("operation data hash mismatch")
        if typ == 0: plain = data
        else:
            d = bz2.BZ2Decompressor() if typ == 1 else lzma.LZMADecompressor(format=lzma.FORMAT_XZ)
            plain = d.decompress(data)
            if not d.eof or d.unused_data: sys.exit("compressed data has trailing bytes")
        if len(plain) != dst_bytes: sys.exit("operation output doesn't fill its extents")
        pos = 0
        for e in dst:
            n = e.get(2, 0) * bs; o.seek(e.get(1, 0) * bs); o.write(plain[pos:pos + n]); pos += n
if written.count(0): sys.exit(f"{written.count(0)} blocks of the partition aren't written")
spans.sort(); end = 0
for off, ln in spans:
    if off != end: sys.exit(f"payload data has a gap or overlap at {off}")
    end = off + ln
if end != blob_len: sys.exit(f"payload data has {blob_len - end} unaccounted bytes")
def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""): h.update(b)
    return h.digest()
got = sha(out); os.remove(out)
if got != want_hash: sys.exit("rebuilt partition doesn't match the manifest's hash")
if os.path.getsize(img) != size or sha(img) != got: sys.exit("rebuilt partition isn't the scanned system.img")
open(os.path.join(work, "ota-parts.bin"), "wb").write(scan)
print(f"   OTA {meta.get('post-build')}: payload rebuilds system.img exactly ({len(ops)} operations, {nblocks} blocks "
      f"each written once, {blob_len} data bytes, none unaccounted); zip fully accounted for")
PY3

# Tripwire: otatools comes from the (untrusted) build and runs while the keys are present. Before the image leaves this
# container, check with the system's own python (absolute path) that no private key appears in it in plain form: raw
# PKCS#8 DER, any 48-byte window of it, its base64 (PEM body lines) or a PEM private-key header. This catches naive
# embedding only; an obfuscating otatools would pass, so building otatools from trusted source is a release gate
# for published images.
# Windows that fall in the public part of the key (an RSA DER's modulus: offset 64, base64 64 and 576) are dropped: every
# APK signed with that key carries its certificate, so they're in a correctly signed image (7 false hits, 2026-10-25).
# A PEM header alone isn't a key (PEM-parsing code has it as a dex string: ThemePicker's classes4.dex, 2026-10-25), so
# the generic check wants a private-key header (any label, optional Proc-Type/DEK-Info lines) followed by 100 base64
# characters, with whitespace or escaped \n between them: anyone's key, ours or not, even without its END line.
# Our own keys' base64 is matched as 32-character windows every 128, so any line width (64, 76, unwrapped) is caught.
# The OTA is covered through ota-parts.bin and its raw bytes; its payload was proven above to rebuild exactly this
# system.img.
echo ">> scanning the signed image and OTA package for key material"
/usr/bin/python3 - "$KEYS" "$W/system.img" "$W/ota-parts.bin" "$W/ota.zip" <<'PY' || { echo "sign.sh: key material found in the signed image, refusing" >&2; exit 1; }
import base64, glob, mmap, os, re, subprocess, sys
keys, imgs = sys.argv[1], sys.argv[2:]
pem = re.compile(rb"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----(?:\s|\\[rn]|[A-Za-z-]+: [^\r\n\\]*)*"
                 rb"(?:[A-Za-z0-9+/=](?:\s|\\[rn])*){100}")
pats = []
for k in sorted(glob.glob(os.path.join(keys, "*.pk8"))):
    if os.path.islink(k):
        continue
    name = os.path.basename(k)
    der = open(k, "rb").read()
    pub = subprocess.run(["/usr/bin/openssl", "pkey", "-inform", "DER", "-in", k, "-pubout", "-outform", "DER"],
                         check=True, capture_output=True).stdout
    mid = len(der) // 2
    cand = [(f"{name}:der", der, der)]
    cand += [(f"{name}:der@{i}", der[i:i + 48], der[i:i + 48]) for i in (64, mid, len(der) - 112)]
    b64 = base64.b64encode(der)
    cand += [(f"{name}:b64@{i}", b64[i:i + 32], base64.b64decode(b64[i:i + 32])) for i in range(64, len(b64) - 32, 128)]
    private = [(label, p) for label, p, raw in cand if raw not in pub]
    if len(private) < 4:
        sys.exit(f"dc1-sign: only {len(private)} private-only windows for {name}")
    pats += private
hits = []
for img in imgs:
    with open(img, "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as m:
        hits += [f"{os.path.basename(img)}:{label}" for label, p in pats if m.find(p) != -1]
        if pem.search(m):
            hits.append(f"{os.path.basename(img)}:pem-block")
print(f"   {len(pats)} patterns x {len(imgs)} files, {len(hits)} hits" + (f": {', '.join(hits)}" if hits else ""))
sys.exit(1 if hits else 0)
PY

/usr/bin/mv "$W/system.img" "$OUTD/system.img"
/usr/bin/mv "$W/ota.zip" "$OUTD/ota.zip"
( cd "$OUTD" && /usr/bin/sha256sum system.img ota.zip >sha256sums.txt )
echo ">> signed: $OUTD/system.img, $OUTD/ota.zip"
