#!/bin/bash
# VERSION (line 1 version, line 2 build) and project.yml must agree, or the
# download and the App Store build would ship under different numbers.
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(sed -n 1p VERSION)" build="$(sed -n 2p VERSION)"
project_version="$(sed -nE 's/^ *MARKETING_VERSION: "(.*)"$/\1/p' project.yml)"
project_build="$(sed -nE 's/^ *CURRENT_PROJECT_VERSION: "(.*)"$/\1/p' project.yml)"

if [[ -z "${version}" || "${version}" != "${project_version}" || "${build}" != "${project_build}" ]]; then
  echo "✗ VERSION says ${version} (${build}) but project.yml says ${project_version} (${project_build})." >&2
  exit 1
fi
echo "✓ Version ${version} (build ${build})"
