#!/usr/bin/env bash
# Build every package in packages.tsv that is not in out/ yet, in Fedora containers.
#   CPUS=12 build-all.sh     share this many processors between the three stages (default: all)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${OMARCHY_BUILDER_IMAGE:-omarchy-fedora-builder:45}"
CPUS="${CPUS:-$(nproc)}"
mkdir -p "$ROOT/cache" "$ROOT/out" "$ROOT/dist"

docker build -q -t "$IMAGE" -f "$ROOT/docker/Dockerfile.builder" "$ROOT/docker"

# None needs another's packages, so they run side by side.
pids=()
each=$(( CPUS / 3 > 0 ? CPUS / 3 : 1 ))
for stage in hyprland-stack quickshell omarchy-apps; do
  docker run --rm --name "omarchy-fedora-$stage" --cpus "$each" -e JOBS="$each" \
    -v "$ROOT/scripts:/scripts:ro,z" -v "$ROOT/patches:/patches:ro,z" -v "$ROOT/cache:/cache:z" -v "$ROOT/out:/out:z" \
    "$IMAGE" bash -c "/scripts/build-$stage.sh; status=\$?; chown -R $(id -u):$(id -g) /cache /out; exit \$status" >"$ROOT/dist/build-$stage.log" 2>&1 &
  pids+=("$!:$stage")
done
failed=0
for entry in "${pids[@]}"; do
  if wait "${entry%%:*}"; then echo "OK: ${entry#*:}"; else
    echo "FAILED: ${entry#*:}, see dist/build-${entry#*:}.log"; tail -20 "$ROOT/dist/build-${entry#*:}.log"; failed=1
  fi
done
(( ! failed )) || exit 1

# install.sh uses these packages only when they were built for its version.
cp "$ROOT/../../VERSION" "$ROOT/out/.version"
ls -lh "$ROOT/out"
