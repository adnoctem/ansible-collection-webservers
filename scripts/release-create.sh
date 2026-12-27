#!/usr/bin/env bash
# Copyright Ad Noctem Collective
# SPDX-License-Identifier: MIT
#
# Prepare a release of the collection: write the release version into
# galaxy.yml, build dist/<namespace>-<name>-<version>.tar.gz with
# `make build` and list its checksum in dist/CHECKSUMS_SHA256.txt. The
# namespace and name come from galaxy.yml, so the script is the same in every
# collection repository.
#
# semantic-release works out the version and runs this script from .releaserc
# before it tags; the Release workflow's bootstrap path runs it for 0.1.0.
# Requires libsh with its release extension (see scripts/libsh.sh for the
# version), Git, GNU make and uv.
#
# It publishes nothing: semantic-release commits galaxy.yml and attaches the
# files to the GitHub release, and nothing here talks to Ansible Galaxy.

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
ROOT_DIR=$(cd -- "${SCRIPT_DIR}/.." && pwd)

# shellcheck source=scripts/libsh.sh
. "${SCRIPT_DIR}/libsh.sh"
libsh::require lib::opt::parse lib::load_extensions lib::os::is_executable \
  lib::log::print_info lib::log::print_success lib::log::print_error
lib::load_extensions release
libsh::require ext::release::validate_version ext::release::write_version ext::release::write_checksums

readonly GALAXY_FILE="${ROOT_DIR}/galaxy.yml"
readonly OUT_DIR="${ROOT_DIR}/dist"

# -------------------------
#   Flag spec
# -------------------------

# shellcheck disable=SC2034 # read by the option parser
OPTS=(
  "-v,--version:version:1:optional"
  "--check-prerequisites:check_prerequisites:0:optional"
  "--dry-run:dry_run:0:optional"
  "-h,--help:help:0:optional"
)

# shellcheck disable=SC2034 # read by the option parser
declare -A OPTS_HELP=(
  [version]="The release version, a plain 0.x.y without a leading v; required unless --check-prerequisites is given"
  [check_prerequisites]="Check that the required commands are installed, then exit"
  [dry_run]="Check the version and build the archive at the current version into a temporary directory, changing nothing"
  [help]="Show this help message and exit"
)

declare -A OPTS_VALUES=()

#######################################
# Check that the commands the release needs are installed.
# Arguments:
#   None
# Outputs:
#   One line per prerequisite.
# Returns:
#   0 if all were found, 1 otherwise.
#######################################
function release_create::prerequisites() {
  local prerequisites=('git' 'make' 'sed' 'uv')
  local prerequisite

  for prerequisite in "${prerequisites[@]}"; do
    if ! lib::os::is_executable "${prerequisite}"; then
      lib::log::print_error "Could not find '${prerequisite}' in PATH. Please install it to proceed!"
      return 1
    fi
    lib::log::print_info "Found '${prerequisite}' in PATH."
  done

  lib::log::print_success "Found all prerequisites: '${prerequisites[*]}'."
}

#######################################
# Read a top-level key of galaxy.yml whose value is a collection identifier.
# Arguments:
#   1 - the key, such as 'namespace' or 'name'
# Outputs:
#   The value on stdout.
# Returns:
#   0 on success, 1 if the key is missing or not an identifier.
#######################################
function release_create::galaxy_key() {
  local key=$1
  local value

  value=$(sed -n -E "s/^${key}:[[:space:]]*([a-z][a-z0-9_]*)[[:space:]]*$/\1/p" "${GALAXY_FILE}")
  if [[ -z ${value} || ${value} == *$'\n'* ]]; then
    lib::log::print_error "galaxy.yml has no single top-level '${key}' holding a collection identifier."
    return 1
  fi

  printf '%s\n' "${value}"
}

#######################################
# Build the collection archive with `make build` and list its checksum.
# Arguments:
#   1 - the output directory, emptied of earlier archives first
#   2 - the archive's expected file name
# Outputs:
#   make's and ansible-galaxy's own output.
# Returns:
#   0 if the archive and its checksum exist afterwards, 1 otherwise.
#######################################
function release_create::build() {
  local output=$1 archive=$2

  mkdir -p -- "${output}"
  rm -f -- "${output}"/*.tar.gz "${output}/CHECKSUMS_SHA256.txt"
  make --no-print-directory -C "${ROOT_DIR}" build OUT_DIR="${output}"

  if [[ ! -f "${output}/${archive}" ]]; then
    lib::log::print_error "The build did not produce ${archive} in ${output}."
    return 1
  fi

  ext::release::write_checksums "${output}"
}

#######################################
# Main
#######################################
function release_create::main() {
  lib::opt::parse "$@"

  # The parser has printed the usage already.
  if [[ -n ${OPTS_VALUES[help]:-} ]]; then
    return 0
  fi

  if [[ -n ${OPTS_VALUES[check_prerequisites]:-} ]]; then
    release_create::prerequisites
    return $?
  fi

  local version="${OPTS_VALUES[version]:-}"
  if [[ -z ${version} ]]; then
    lib::log::print_error "No version given. Pass --version <0.x.y>; semantic-release passes the next one."
    return 1
  fi

  release_create::prerequisites
  # The collection is in 0.x, where a breaking change takes the minor version.
  ext::release::validate_version "${version}"

  local namespace name
  namespace=$(release_create::galaxy_key namespace)
  name=$(release_create::galaxy_key name)

  if [[ -n ${OPTS_VALUES[dry_run]:-} ]]; then
    local current staging
    current=$(sed -n -E 's/^version:[[:space:]]*([^[:space:]]+)[[:space:]]*$/\1/p' "${GALAXY_FILE}")
    staging=$(mktemp -d)
    # shellcheck disable=SC2064 # the path is fixed now, on purpose
    trap "rm -rf '${staging}'" EXIT

    ext::release::write_version "${GALAXY_FILE}" "${version}" yaml --dry-run
    lib::log::print_info "Dry run: galaxy.yml stays at ${current}; building that version into a temporary directory."
    release_create::build "${staging}" "${namespace}-${name}-${current}.tar.gz"
    lib::log::print_success "Dry run complete: a release would write ${version} into galaxy.yml and build ${namespace}-${name}-${version}.tar.gz."
    return 0
  fi

  ext::release::write_version "${GALAXY_FILE}" "${version}" yaml
  release_create::build "${OUT_DIR}" "${namespace}-${name}-${version}.tar.gz"
  lib::log::print_success "Release ${version} prepared in dist/: ${namespace}-${name}-${version}.tar.gz and CHECKSUMS_SHA256.txt."
}

release_create::main "$@"
