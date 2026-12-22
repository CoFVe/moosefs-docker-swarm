#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="${DOCKERHUB_NAMESPACE:-gerardogve}"
IMAGE="${NAMESPACE}/moosefs-chunkserver"
VERSION_TAG="${VERSION_TAG:-2.1}"
PLATFORMS="${PLATFORMS:-linux/amd64,linux/arm64}"
CONTEXT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

BUILDX_ARGS=()
if [ -n "${BUILDER:-}" ]; then
  BUILDX_ARGS+=(--builder "${BUILDER}")
fi

docker buildx build \
  "${BUILDX_ARGS[@]}" \
  --platform "${PLATFORMS}" \
  --provenance=false \
  --sbom=false \
  -f "${CONTEXT_DIR}/Dockerfile" \
  -t "${IMAGE}:${VERSION_TAG}" \
  -t "${IMAGE}:latest" \
  --push \
  "${CONTEXT_DIR}"
