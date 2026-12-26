#!/usr/bin/env bash
# Copyright Ad Noctem Collective
# SPDX-License-Identifier: MIT
#
# Prepare a release of the collection: write the release version into
# galaxy.yml and build dist/<namespace>-<name>-<version>.tar.gz with
# `make build`. The namespace and name come from galaxy.yml, so the script is
# the same in every collection repository.
#
# semantic-release works out the version and runs this script from .releaserc
# before it tags; the Release workflow's bootstrap path runs it for 0.1.0.
# Requires libsh 0.8.0 (LIBSH_DIR), Git, GNU make and uv.
#
# It publishes nothing: semantic-release commits galaxy.yml and attaches the
# archive to the GitHub release, and nothing here talks to Ansible Galaxy.

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
ROOT_DIR=$(cd -- "${SCRIPT_DIR}/.." && pwd)

# libsh is installed on the machine, not vendored: see docs/CONTRIBUTING.md
if [[ -z ${LIBSH_DIR:-} || ! -r ${LIBSH_DIR}/lib.sh ]]; then
	printf 'Cannot read libsh at %s/lib.sh; install libsh 0.8.0 and export LIBSH_DIR (see docs/CONTRIBUTING.md).\n' "${LIBSH_DIR:-<unset>}" >&2
	exit 1
fi
LIBSH_DIR=$(cd -P -- "${LIBSH_DIR}" && pwd)
# shellcheck source=/dev/null
. "${LIBSH_DIR}/lib.sh"
for __release_create_function in lib::opt::parse lib::log::print_notice lib::core::semver_validate lib::os::is_executable; do
	if ! declare -F "${__release_create_function}" >/dev/null; then
		printf 'Incompatible libsh at %s: this script needs %s from libsh 0.8.0.\n' "${LIBSH_DIR}" "${__release_create_function}" >&2
		exit 1
	fi
done
unset __release_create_function

readonly GALAXY_FILE="${ROOT_DIR}/galaxy.yml"
readonly OUT_DIR="${ROOT_DIR}/dist"

# -------------------------
#   Flag spec
# -------------------------

# shellcheck disable=SC2034 # read by the dynamically loaded option parser
OPTS=(
	"-v,--version:version:1:optional"
	"--check-prerequisites:check_prerequisites:0:optional"
	"--dry-run:dry_run:0:optional"
	"-h,--help:help:0:optional"
)

# shellcheck disable=SC2034 # read by the dynamically loaded option parser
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
# Check the version against the release policy.
#
# The collection is in 0.x: a breaking change takes the minor version, and
# there is no 1.0.0 until the roles' variables are reviewed as stable. The
# check is here as well as in .releaserc because this script is also what a
# person runs by hand, without a commit analyzer to refuse a version.
# Arguments:
#   1 - the version to check
# Outputs:
#   An explanation on rejection.
# Returns:
#   0 if the version may be released, 1 otherwise.
#######################################
function release_create::check_version() {
	local version=$1

	if ! lib::core::semver_validate "${version}" || [[ ! ${version} =~ ^0\.[0-9]+\.[0-9]+$ ]]; then
		lib::log::print_error "Refusing to release '${version}': the collection is in 0.x and this script accepts only a plain 0.x.y."
		lib::log::plain "A breaking change takes the minor version. Review the policy in docs/CONTRIBUTING.md before releasing 1.0.0."
		return 1
	fi

	if [[ ${version} == 0.0.* ]]; then
		lib::log::print_error "Refusing to release '${version}': the first release is 0.1.0."
		return 1
	fi

	lib::log::print_info "Version '${version}' satisfies the 0.x policy."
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
# Write a version into the top-level 'version' key of a YAML file.
#
# Kept apart from the rest of the script so that it can move into libsh as it
# is. The version is validated before, so it holds no character sed would
# read as part of the expression.
# Arguments:
#   1 - the file
#   2 - the version
# Outputs:
#   None.
# Returns:
#   0 if the file now holds exactly that version, 1 otherwise.
#######################################
function release_create::write_version() {
	local file=$1 version=$2

	if [[ $(grep -c -E '^version:' "${file}") -ne 1 ]]; then
		lib::log::print_error "${file##*/} must hold exactly one top-level 'version' key."
		return 1
	fi

	sed -i -E "s/^version:.*/version: ${version}/" "${file}"
	grep -q -x "version: ${version}" "${file}"
}

#######################################
# Build the collection archive with `make build`.
# Arguments:
#   1 - the output directory
#   2 - the archive's expected file name
# Outputs:
#   make's and ansible-galaxy's own output.
# Returns:
#   0 if the archive exists afterwards, 1 otherwise.
#######################################
function release_create::build() {
	local output=$1 archive=$2

	make --no-print-directory -C "${ROOT_DIR}" build OUT_DIR="${output}"

	if [[ ! -f "${output}/${archive}" ]]; then
		lib::log::print_error "The build did not produce ${archive} in ${output}."
		return 1
	fi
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
	release_create::check_version "${version}"

	local namespace name
	namespace=$(release_create::galaxy_key namespace)
	name=$(release_create::galaxy_key name)

	if [[ -n ${OPTS_VALUES[dry_run]:-} ]]; then
		local current staging
		current=$(sed -n -E 's/^version:[[:space:]]*([^[:space:]]+)[[:space:]]*$/\1/p' "${GALAXY_FILE}")
		staging=$(mktemp -d)
		# shellcheck disable=SC2064 # the path is fixed now, on purpose
		trap "rm -rf '${staging}'" EXIT

		lib::log::print_info "Dry run: galaxy.yml stays at ${current}; building that version into a temporary directory."
		release_create::build "${staging}" "${namespace}-${name}-${current}.tar.gz"
		lib::log::print_success "Dry run complete: a release would write ${version} into galaxy.yml and build ${namespace}-${name}-${version}.tar.gz."
		return 0
	fi

	release_create::write_version "${GALAXY_FILE}" "${version}"
	lib::log::print_info "Wrote version ${version} into galaxy.yml."

	release_create::build "${OUT_DIR}" "${namespace}-${name}-${version}.tar.gz"
	lib::log::print_success "Release ${version} prepared in dist/${namespace}-${name}-${version}.tar.gz."
}

release_create::main "$@"
