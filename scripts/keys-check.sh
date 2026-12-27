#!/usr/bin/env bash
# Copyright Ad Noctem Collective
# SPDX-License-Identifier: MIT
#
# Check the apt signing keys the roles ship against their vendors.
#
# For every key .github/signing-keys.txt lists, the script
#   - checks that the shipped key still verifies the vendor's current
#     InRelease file, which is what apt does on a host;
#   - compares the key's fingerprints and expiry dates with the key the
#     vendor publishes now;
#   - warns when the key that signs InRelease expires within --warn-days.
# With --update it writes the vendor's key into the role when it differs and
# verifies InRelease as well. It never trusts a key the host would not: every
# download goes over HTTPS with verification, into a temporary keyring.
#
# Exit status: 0 every key is current, 3 a vendor's key differs (and was
# written with --update), 1 a key failed to verify or could not be fetched,
# 2 wrong usage.
# Requires libsh (see scripts/libsh.sh for the version), curl, gpg and gpgv.

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
ROOT_DIR=$(cd -- "${SCRIPT_DIR}/.." && pwd)

# shellcheck source=scripts/libsh.sh
. "${SCRIPT_DIR}/libsh.sh"
libsh::require lib::opt::parse lib::os::is_executable \
  lib::log::print_info lib::log::print_success lib::log::print_notice lib::log::print_error

readonly EXIT_CHANGED=3

# -------------------------
#   Flag spec
# -------------------------

# shellcheck disable=SC2034 # read by the option parser
OPTS=(
  "--list:list:1:optional"
  "--update:update:0:optional"
  "--report:report:1:optional"
  "--warn-days:warn_days:1:optional"
  "-h,--help:help:0:optional"
)

# shellcheck disable=SC2034 # read by the option parser
declare -A OPTS_HELP=(
  [list]="The list of keys; .github/signing-keys.txt when not given"
  [update]="Write a vendor's key into its role when it differs from the shipped one"
  [report]="Also write the results as Markdown to this file"
  [warn_days]="Warn when the key that signs InRelease expires within this many days; 60 when not given"
  [help]="Show this help message and exit"
)

declare -A OPTS_VALUES=()

# Set in main.
WORK_DIR=''
REPORT=''

#######################################
# Print a GitHub Actions annotation when running there.
# Arguments:
#   1 - warning or error
#   2 - the message
# Outputs:
#   The annotation on stdout, or nothing outside GitHub Actions.
#######################################
function keys_check::annotate() {
  if [[ ${GITHUB_ACTIONS:-} == true ]]; then
    printf '::%s::%s\n' "$1" "$2"
  fi
}

#######################################
# Append a line to the Markdown report, if one was asked for.
# Globals:
#   REPORT (read)
# Arguments:
#   1 - the line
#######################################
function keys_check::report() {
  if [[ -n ${REPORT} ]]; then
    printf '%s\n' "$1" >>"${REPORT}"
  fi
}

#######################################
# Download a URL over HTTPS with certificate verification.
# Arguments:
#   1 - the URL, which has to start with https://
#   2 - the file to write
# Returns:
#   0 on success, 1 otherwise.
#######################################
function keys_check::fetch() {
  local url=$1 file=$2

  if [[ ${url} != https://* ]]; then
    lib::log::print_error "Refusing ${url}: keys and InRelease files are fetched over HTTPS only."
    return 1
  fi
  curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --max-time 60 --output "${file}" -- "${url}"
}

#######################################
# Import key files into a new, empty GnuPG home and export them as one
# binary keyring for gpgv.
# Arguments:
#   1 - the GnuPG home to create
#   2+ - the key files, armored or binary
# Outputs:
#   The keyring at <home>/keyring.gpg.
# Returns:
#   0 on success, 1 if gpg could not import the files.
#######################################
function keys_check::keyring() {
  local home=$1
  shift

  mkdir -m 0700 -- "${home}"
  gpg --homedir "${home}" --batch --quiet --import -- "$@" 2>/dev/null || return 1
  gpg --homedir "${home}" --batch --export >"${home}/keyring.gpg"
  [[ -s ${home}/keyring.gpg ]]
}

#######################################
# Describe the keys and subkeys of a keyring, one per line, as
# "<fingerprint> <expiry date or never>", sorted.
# Arguments:
#   1 - the GnuPG home
# Outputs:
#   The lines on stdout.
#######################################
function keys_check::describe() {
  gpg --homedir "$1" --batch --with-colons --fixed-list-mode --list-keys 2>/dev/null |
    awk -F: '
      $1 == "pub" || $1 == "sub" { expires = $7; want = 1; next }
      $1 == "fpr" && want {
        print $10, (expires == "" ? "never" : strftime("%Y-%m-%d", expires, 1))
        want = 0
      }' | sort
}

#######################################
# Verify an InRelease file with a keyring, as apt does: at least one
# signature is good and none is bad, which means made with the key but not
# matching the file. A vendor that rotates its key signs with
# the old and the new one for a while, and gpgv fails on the signature whose
# key it does not have, so its exit status is not the answer.
# Arguments:
#   1 - the binary keyring
#   2 - the InRelease file
# Outputs:
#   The fingerprint of the (sub)key that made a good signature, on stdout.
#   The key IDs of signatures no key in the keyring can check, on stderr.
# Returns:
#   0 if a signature is good and none is bad, 1 otherwise.
#######################################
function keys_check::verify() {
  local status
  status=$(gpgv --keyring "$1" --status-fd 1 -- "$2" 2>/dev/null) || true
  awk '
    $2 == "VALIDSIG" && !good { good = $3 }
    $2 == "BADSIG" { bad = 1 }
    $2 == "NO_PUBKEY" { print $3 > "/dev/stderr" }
    END { if (good && !bad) print good; exit !(good && !bad) }' <<<"${status}"
}

#######################################
# Read the expiry of one (sub)key in a GnuPG home.
# Arguments:
#   1 - the GnuPG home
#   2 - the fingerprint
# Outputs:
#   The expiry as seconds since the epoch, or nothing if it never expires.
#######################################
function keys_check::expiry() {
  gpg --homedir "$1" --batch --with-colons --fixed-list-mode --list-keys 2>/dev/null |
    awk -F: -v fpr="$2" '
      $1 == "pub" || $1 == "sub" { expires = $7; next }
      $1 == "fpr" && $10 == fpr { print expires; exit }'
}

#######################################
# Check one shipped key.
# Arguments:
#   1 - the key file, relative to the repository
#   2 - the vendor's InRelease URL
#   3+ - the URLs the vendor publishes the key at
# Returns:
#   0 current, 1 failed, 3 the vendor's key differs.
#######################################
function keys_check::one() {
  local file=$1 inrelease_url=$2
  shift 2
  local -a key_urls=("$@")
  local dir="${WORK_DIR}/${file//\//_}"
  local result=0 signer expires days url index

  mkdir -p -- "${dir}"
  keys_check::report ""
  keys_check::report "## \`${file}\`"
  keys_check::report ""

  if [[ ! -f ${ROOT_DIR}/${file} ]]; then
    lib::log::print_error "${file} does not exist."
    keys_check::report "- **Failed:** the file does not exist."
    return 1
  fi

  if ! keys_check::fetch "${inrelease_url}" "${dir}/InRelease"; then
    lib::log::print_error "Could not fetch ${inrelease_url} for ${file}."
    keys_check::annotate error "Could not fetch ${inrelease_url} for ${file}."
    keys_check::report "- **Failed:** could not fetch ${inrelease_url}."
    return 1
  fi

  if ! keys_check::keyring "${dir}/shipped" "${ROOT_DIR}/${file}"; then
    lib::log::print_error "gpg could not read ${file}."
    keys_check::report "- **Failed:** gpg could not read the shipped key."
    return 1
  fi

  if signer=$(keys_check::verify "${dir}/shipped/keyring.gpg" "${dir}/InRelease" 2>"${dir}/unknown"); then
    lib::log::print_success "${file} verifies ${inrelease_url}."
    keys_check::report "- The shipped key verifies ${inrelease_url}, signed by \`${signer}\`."
    if [[ -s ${dir}/unknown ]]; then
      lib::log::print_info "${inrelease_url} is also signed by $(tr '\n' ' ' <"${dir}/unknown")which ${file} does not hold."
      keys_check::report "- It is also signed by key $(tr '\n' ' ' <"${dir}/unknown")which the shipped file does not hold, as during a key rotation."
    fi

    expires=$(keys_check::expiry "${dir}/shipped" "${signer}")
    if [[ -n ${expires} ]]; then
      days=$(((expires - $(date +%s)) / 86400))
      if ((days < WARN_DAYS)); then
        lib::log::print_notice "The key that signs ${inrelease_url} expires in ${days} days."
        keys_check::annotate warning "${file}: the key that signs ${inrelease_url} expires in ${days} days."
        keys_check::report "- **Warning:** the signing key expires in ${days} days."
      fi
    fi
  else
    lib::log::print_error "${file} no longer verifies ${inrelease_url}. apt on a host refuses the repository with it."
    keys_check::annotate error "${file} no longer verifies ${inrelease_url}."
    keys_check::report "- **Failed:** the shipped key does not verify ${inrelease_url}. apt on a host refuses the repository with it."
    result=1
  fi

  index=0
  for url in "${key_urls[@]}"; do
    index=$((index + 1))
    if ! keys_check::fetch "${url}" "${dir}/vendor-${index}.key"; then
      lib::log::print_error "Could not fetch ${url} for ${file}."
      keys_check::annotate error "Could not fetch ${url} for ${file}."
      keys_check::report "- **Failed:** could not fetch ${url}."
      return 1
    fi
  done

  if ! keys_check::keyring "${dir}/vendor" "${dir}"/vendor-*.key; then
    lib::log::print_error "gpg could not read the key published at ${key_urls[*]}."
    keys_check::report "- **Failed:** gpg could not read the key published at ${key_urls[*]}."
    return 1
  fi

  local shipped vendor
  shipped=$(keys_check::describe "${dir}/shipped")
  vendor=$(keys_check::describe "${dir}/vendor")

  if [[ ${shipped} == "${vendor}" ]]; then
    lib::log::print_info "${file} matches the key published at ${key_urls[*]}."
    keys_check::report "- It matches the key published at ${key_urls[*]}."
    return "${result}"
  fi

  lib::log::print_notice "${file} differs from the key published at ${key_urls[*]}."
  keys_check::annotate warning "${file} differs from the key its vendor publishes."
  keys_check::report "- **Changed:** the key published at ${key_urls[*]} differs."
  keys_check::report ""
  keys_check::report "| Shipped: fingerprint and expiry | Published: fingerprint and expiry |"
  keys_check::report "| --- | --- |"
  keys_check::report "| ${shipped//$'\n'/<br>} | ${vendor//$'\n'/<br>} |"
  keys_check::report ""

  if ! keys_check::verify "${dir}/vendor/keyring.gpg" "${dir}/InRelease" >/dev/null; then
    lib::log::print_error "The published key does not verify ${inrelease_url} either; nothing was written."
    keys_check::report "- **Failed:** the published key does not verify ${inrelease_url} either, so it was not written."
    return 1
  fi
  keys_check::report "- The published key verifies ${inrelease_url}."

  if [[ -n ${OPTS_VALUES[update]:-} ]]; then
    gpg --homedir "${dir}/vendor" --batch --armor --export >"${ROOT_DIR}/${file}"
    lib::log::print_success "Wrote the published key to ${file}."
    keys_check::report "- The published key was written to \`${file}\`."
  fi

  if ((result == 0)); then
    result=${EXIT_CHANGED}
  fi
  return "${result}"
}

#######################################
# Main
#######################################
function keys_check::main() {
  lib::opt::parse "$@"

  # The parser has printed the usage already.
  if [[ -n ${OPTS_VALUES[help]:-} ]]; then
    return 0
  fi

  local list="${OPTS_VALUES[list]:-${ROOT_DIR}/.github/signing-keys.txt}"
  REPORT="${OPTS_VALUES[report]:-}"
  WARN_DAYS="${OPTS_VALUES[warn_days]:-60}"
  if [[ ! ${WARN_DAYS} =~ ^[0-9]+$ ]]; then
    lib::log::print_error "--warn-days takes a number of days."
    return 2
  fi
  if [[ ! -r ${list} ]]; then
    lib::log::print_error "Cannot read the list of keys, ${list}."
    return 2
  fi

  local prerequisite
  for prerequisite in curl gpg gpgv awk; do
    if ! lib::os::is_executable "${prerequisite}"; then
      lib::log::print_error "Could not find '${prerequisite}' in PATH. Please install it to proceed!"
      return 2
    fi
  done

  WORK_DIR=$(mktemp -d)
  # shellcheck disable=SC2064 # the path is fixed now, on purpose
  trap "rm -rf -- '${WORK_DIR}'" EXIT
  if [[ -n ${REPORT} ]]; then
    printf '# Signing keys\n' >"${REPORT}"
  fi

  local status=0 checked=0 result line file inrelease
  local -a fields
  while IFS= read -r line || [[ -n ${line} ]]; do
    [[ ${line} =~ ^[[:space:]]*(#|$) ]] && continue
    read -r -a fields <<<"${line}"
    if ((${#fields[@]} < 3)); then
      lib::log::print_error "Each line of ${list##*/} names a key file, an InRelease URL and at least one key URL: ${line}"
      return 2
    fi
    file=${fields[0]}
    inrelease=${fields[1]}
    if [[ ${file} != roles/*/files/*.asc || ${file} == *..* ]]; then
      lib::log::print_error "Key files lie in roles/<role>/files/ and end in .asc: ${file}"
      return 2
    fi

    checked=$((checked + 1))
    result=0
    keys_check::one "${file}" "${inrelease}" "${fields[@]:2}" || result=$?
    if ((result == 1)); then
      status=1
    elif ((result == EXIT_CHANGED && status == 0)); then
      status=${EXIT_CHANGED}
    fi
  done <"${list}"

  if ((checked == 0)); then
    lib::log::print_info "${list##*/} lists no keys."
    keys_check::report ""
    keys_check::report "The roles ship no signing keys."
  elif ((status == 0)); then
    lib::log::print_success "All ${checked} keys are current."
  fi
  return "${status}"
}

keys_check::main "$@"
