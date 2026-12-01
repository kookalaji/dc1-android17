#!/usr/bin/env bash
# `repo`, with `repo sync` held to DC1_SYNC_JOBS parallel fetches (default 4) and retries. Google's AOSP git
# server answers HTTP 429 to large -j values.
# Everything else passes through to the distro's repo launcher.
if [ "${1:-}" = sync ]; then
  shift; args=()
  for a in "$@"; do [[ $a == -j* ]] || args+=("$a"); done
  exec /usr/bin/repo sync -j"${DC1_SYNC_JOBS:-4}" --retry-fetches=5 "${args[@]}"
fi
exec /usr/bin/repo "$@"
