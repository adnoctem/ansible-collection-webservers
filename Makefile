# Copyright Ad Noctem Collective
# SPDX-License-Identifier: MIT

DBG_MAKEFILE ?=
ifeq ($(DBG_MAKEFILE),1)
$(warning ***** starting Makefile for goal(s) "$(MAKECMDGOALS)")
$(warning ***** $(shell date))
else
# If we're not debugging the Makefile, don't echo recipes.
MAKEFLAGS += -s
endif

# -------------------------------------
# Configuration
# -------------------------------------

SHELL := /bin/bash

ROOT_DIR := $(shell git rev-parse --show-toplevel)
PROJ_NAME := $(notdir $(ROOT_DIR))

# The recipes print the help texts below from their environment.
export

# ---------------------------
# Constants
# ---------------------------

OUT_DIR := $(ROOT_DIR)/dist
BUILD_DIR := $(ROOT_DIR)/build
SCRIPT_DIR := $(ROOT_DIR)/scripts

# Executables
pre_commit := pre-commit
bun := bun
uv := uv
docker := docker

EXECUTABLES := $(pre_commit) $(bun) $(uv) $(docker)

# pre-commit is the one place linters and formatters are configured. These
# lists name the hooks each target runs; an ecosystem appends its own.
LINT_HOOKS := check-yaml check-executables-have-shebangs markdownlint actionlint zizmor typos gitleaks shellcheck ansible-lint
FORMAT_HOOKS := end-of-file-fixer trailing-whitespace mixed-line-ending prettier-format shfmt

# The ansible-core releases the roles are tested on, one dependency group
# each in pyproject.toml. The first is the default.
ANSIBLE_CORE_VERSIONS := 2.22 2.21

# Ansible keeps its collections, temporary files and Galaxy cache here instead
# of in ~/.ansible, so that a test run never installs this collection where a
# playbook run from the same machine would pick it up.
ANSIBLE_HOME := $(ROOT_DIR)/.cache/ansible

define USAGE
$(PROJ_NAME) Makefile

Targets:
--------
env            - Set up the development environment
teardown       - Remove the development environment again
lint           - Run the linting hooks from .pre-commit-config.yaml
format         - Run the formatting hooks from .pre-commit-config.yaml
test           - Run the Molecule scenarios on one ansible-core release
test-all       - Run the Molecule scenarios on every tested ansible-core release
test-runner    - Run tests/runner/ on a GitHub-hosted runner, and nowhere else
build          - Build the collection archive into dist/
keys-check     - Compare the shipped signing keys with the vendors' current ones
tools-check    - Check that the required tools are installed
clean          - Remove the build and distribution directories
help           - Show this list

Add PRINT_HELP=y to a target to read what it does, as in: make lint PRINT_HELP=y
endef

# ---------------------------
# User-defined variables
# ---------------------------
PRINT_HELP ?=
ANSIBLE_CORE ?= $(firstword $(ANSIBLE_CORE_VERSIONS))
SCENARIO ?=
KEYS_UPDATE ?=

# ---------------------------
# Custom functions
# ---------------------------

# Print through libsh, or as plain text where libsh is not installed. The
# message is one quoted argument without commas, which Make would split.
define log
@( . "$(SCRIPT_DIR)/libsh.sh" 2>/dev/null && libsh::require lib::log::$(1) 2>/dev/null && \
  lib::log::$(1) $(2) ) || printf '%s\n' $(2) $(3)
endef

log_info = $(call log,print_info,$(1))
log_success = $(call log,print_success,$(1))
log_notice = $(call log,print_notice,$(1))
log_attention = $(call log,print_error,$(1),>&2)

# ---------------------------
#   Development Environment
# ---------------------------

define ENV_INFO
# Install the locked test tools into .venv/ and the pre-commit hook into Git.
#
# Arguments:
#   PRINT_HELP: 'y' or 'n'
endef
.PHONY: env
ifeq ($(PRINT_HELP), y)
env:
	echo "$$ENV_INFO"
else
env: tools-check
	$(uv) sync --locked
	$(pre_commit) install
	$(call log_success,"The development environment is ready.")
endif

define TEARDOWN_INFO
# Remove the development environment that 'env' created.
#
# Arguments:
#   PRINT_HELP: 'y' or 'n'
endef
.PHONY: teardown
ifeq ($(PRINT_HELP), y)
teardown:
	echo "$$TEARDOWN_INFO"
else
teardown:
	$(pre_commit) uninstall
	rm -rf "$(ROOT_DIR)/.venv" "$(ROOT_DIR)/.cache"
	$(call log_success,"Removed .venv/ and .cache/ and the pre-commit hook.")
endif

# ---------------------------
#   Linting and Formatting
# ---------------------------

define LINT_INFO
# Run the linting hooks listed in LINT_HOOKS, one by one, over all files.
#
# Arguments:
#   PRINT_HELP: 'y' or 'n'
endef
.PHONY: lint
ifeq ($(PRINT_HELP), y)
lint:
	echo "$$LINT_INFO"
else
lint:
	for hook in $(LINT_HOOKS); do $(pre_commit) run --all-files "$$hook" || exit 1; done
endif

define FORMAT_INFO
# Run the formatting hooks listed in FORMAT_HOOKS, one by one, over all files.
#
# Arguments:
#   PRINT_HELP: 'y' or 'n'
endef
.PHONY: format
ifeq ($(PRINT_HELP), y)
format:
	echo "$$FORMAT_INFO"
else
format:
	failed=0; \
	for hook in $(FORMAT_HOOKS); do \
		$(pre_commit) run --all-files "$$hook" || $(pre_commit) run --all-files "$$hook" || failed=1; \
	done; \
	exit "$$failed"
endif

# ---------------------------
#   Testing and Building
# ---------------------------

define TEST_INFO
# Run the Molecule scenarios in extensions/molecule/ in Docker containers, on
# Debian 13, Ubuntu 24.04 and Ubuntu 26.04. Each scenario starts its own
# containers and removes them again.
#
# Arguments:
#   ANSIBLE_CORE: the ansible-core release, one of $(ANSIBLE_CORE_VERSIONS)
#   SCENARIO: one scenario, such as 'default'; every scenario when empty
#   PRINT_HELP: 'y' or 'n'
endef
.PHONY: test
ifeq ($(PRINT_HELP), y)
test:
	echo "$$TEST_INFO"
else
test:
	$(call log_info,"Testing with ansible-core $(ANSIBLE_CORE)..")
	$(uv) run --locked --no-default-groups --group test --group ansible-core-$(subst .,-,$(ANSIBLE_CORE)) \
		molecule test $(if $(SCENARIO),--scenario-name $(SCENARIO),--all)
endif

define TEST_ALL_INFO
# Run 'test' once for every ansible-core release in ANSIBLE_CORE_VERSIONS.
#
# Arguments:
#   SCENARIO: one scenario, such as 'default'; every scenario when empty
#   PRINT_HELP: 'y' or 'n'
endef
.PHONY: test-all
ifeq ($(PRINT_HELP), y)
test-all:
	echo "$$TEST_ALL_INFO"
else
test-all:
	for version in $(ANSIBLE_CORE_VERSIONS); do $(MAKE) test ANSIBLE_CORE="$$version" || exit 1; done
endif

define TEST_RUNNER_INFO
# Run every playbook in tests/runner/ against the machine itself, twice, and
# fail if the second run changes anything. They test what containers cannot,
# such as kernel parameters and packet filter rules, and change the machine
# they run on, so the target refuses to run anywhere but on a GitHub-hosted
# runner, a virtual machine that is discarded after the job. Each playbook
# checks that again before its first change.
#
# Arguments:
#   ANSIBLE_CORE: the ansible-core release, one of $(ANSIBLE_CORE_VERSIONS)
#   PRINT_HELP: 'y' or 'n'
endef
.PHONY: test-runner
ifeq ($(PRINT_HELP), y)
test-runner:
	echo "$$TEST_RUNNER_INFO"
else
test-runner:
	if [[ "$${GITHUB_ACTIONS:-}" != true || "$${RUNNER_ENVIRONMENT:-}" != github-hosted ]]; then \
		echo "tests/runner/ changes the machine it runs on and runs only on a GitHub-hosted runner." >&2; \
		exit 1; \
	fi
	shopt -s nullglob; playbooks=("$(ROOT_DIR)"/tests/runner/[!_]*.yml); playbooks=("$${playbooks[@]/*\/guard.yml}"); \
	if [[ -z "$${playbooks[*]}" ]]; then echo "No playbooks in tests/runner/."; exit 0; fi; \
	$(MAKE) build; \
	uv_run=($(uv) run --locked --no-default-groups --group test --group ansible-core-$(subst .,-,$(ANSIBLE_CORE))); \
	"$${uv_run[@]}" ansible-galaxy collection install --force "$(OUT_DIR)"/*.tar.gz; \
	for playbook in "$${playbooks[@]}"; do \
		[[ -n "$$playbook" ]] || continue; \
		echo "Applying $${playbook##*/}.."; \
		"$${uv_run[@]}" ansible-playbook --inventory localhost, "$$playbook" || exit 1; \
		echo "Applying $${playbook##*/} a second time.."; \
		output=$$("$${uv_run[@]}" ansible-playbook --inventory localhost, "$$playbook") || { echo "$$output"; exit 1; }; \
		echo "$$output"; \
		! grep -Eq ': ok=[0-9]+ +changed=[1-9]' <<<"$$output" || { echo "$${playbook##*/} changed the machine a second time." >&2; exit 1; }; \
	done
	$(call log_success,"The playbooks in tests/runner/ passed and changed nothing the second time.")
endif

define BUILD_INFO
# Build the collection archive, <namespace>-<name>-<version>.tar.gz, into
# dist/. galaxy.yml's build_ignore decides what it leaves out.
#
# Arguments:
#   PRINT_HELP: 'y' or 'n'
endef
.PHONY: build
ifeq ($(PRINT_HELP), y)
build:
	echo "$$BUILD_INFO"
else
build:
	$(uv) run --locked ansible-galaxy collection build --force --output-path "$(OUT_DIR)"
endif

define KEYS_CHECK_INFO
# Compare every signing key the roles ship, as .github/signing-keys.txt lists
# them, with the key its vendor publishes now, and check that the shipped key
# still verifies the vendor's current InRelease file. Changes nothing unless
# KEYS_UPDATE is 'y'. Needs libsh, gpg, gpgv and curl.
#
# Arguments:
#   KEYS_UPDATE: 'y' to write a changed key into its role
#   PRINT_HELP: 'y' or 'n'
endef
.PHONY: keys-check
ifeq ($(PRINT_HELP), y)
keys-check:
	echo "$$KEYS_CHECK_INFO"
else
keys-check:
	"$(SCRIPT_DIR)/keys-check.sh" $(if $(filter y,$(KEYS_UPDATE)),--update)
endif

# ---------------------------
#   Housekeeping
# ---------------------------

.PHONY: help
help:
	echo "$$USAGE"

.PHONY: tools-check
tools-check:
	missing=""; \
	for tool in $(EXECUTABLES); do \
		command -v "$$tool" >/dev/null || missing="$$missing $$tool"; \
	done; \
	if [[ -n "$$missing" ]]; then echo "Please install:$$missing" >&2; exit 1; fi
	$(call log_success,"All required tools are installed.")

.PHONY: clean
clean:
	$(call log_notice,"Removing the build and distribution directories..")
	rm -rf "$(OUT_DIR)" "$(BUILD_DIR)"
