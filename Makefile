# MIT License
#
# Copyright (c) 2023 Ad Noctem Collective
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.

DBG_MAKEFILE ?=
ifeq ($(DBG_MAKEFILE),1)
$(warning ***** starting Makefile for goal(s) "$(MAKECMDGOALS)")
$(warning ***** $(shell date))
else
# If we're not debugging the Makefile, don't echo recipes.
MAKEFLAGS += -s
endif

# #####################################
# CONFIGURATION
# #####################################

SHELL := /usr/bin/env bash -o errexit -o pipefail -o nounset

VIRTUAL_ENV := $(PWD)/.venv

export ROOT_DIR = $(shell git rev-parse --show-toplevel)

# Only export variables from here since we do not want to mix the top-level
# Makfile's notion of 'SOURCES' with the different sub-makes
export

# BUILD OUTPUT
OUT_DIR := $(ROOT_DIR)/dist

SCRIPT_DIR := $(ROOT_DIR)/scripts

DOCS_DIR := $(ROOT_DIR)/docs
GIT_CLIFF_CONFIG := $(DOCS_DIR)/cliff.toml

DATE := $(shell date '+%d.%m.%y-%T')

# #####################################
# GENERAL VARIABLES
# #####################################
PRINT_HELP ?=
WHAT ?=

# #####################################
# CUSTOM FUNCTIONS
# #####################################

define log
 @case ${2} in \
  gray)    echo -e "\e[90m${1}\e[0m" ;; \
  red)     echo -e "\e[91m${1}\e[0m" ;; \
  green)   echo -e "\e[92m${1}\e[0m" ;; \
  yellow)  echo -e "\e[93m${1}\e[0m" ;; \
  *)       echo -e "\e[97m${1}\e[0m" ;; \
 esac
endef

define log_info
 $(call log, $(1), "gray")
endef

define log_success
 $(call log, $(1), "green")
endef

define log_notice
 $(call log, $(1), "yellow")
endef

define log_attention
 $(call log, $(1), "red")
endef


# #####################################
# TARGETS
# #####################################

# make / make all - Build code
define ALL_HELP_INFO
# Build all or some Ansible collections/roles.
#
# Arguments:
#   WHAT: The directory names to build. If the given name includes either the word
#      'collections' or 'roles' the corresponding distribution directories will be
#      created also.
endef
.PHONY: all
ifeq ($(PRINT_HELP),1)
all:
	echo "$$ALL_HELP_INFO"
else
all: create-dist
	$(call log_notice, "Building artifact for: $(WHAT)")
	$(MAKE) -C $(WHAT) build
	$(call log_success, "Built artifact for $(WHAT)!")
endif

# make test - Test code
define TEST_HELP_INFO
# Test all or some Ansible collections/roles.
#
# Arguments:
#   WHAT: ...
#   TESTS: ...
endef
.PHONY: test
ifeq ($(PRINT_HELP),1)
test:
	echo "$$TEST_HELP_INFO"
else
test:
	$(call log_notice, "Testing $(WHAT)")
	$(MAKE) -C $(WHAT) test
	$(call log_success, "Test for $(WHAT) succeeded!")
endif

# make changelog - Generate CHANGELOG documents
define CHANGELOG_HELP_INFO
# Generate CHANGELOG documents for all or some Ansible collections/roles.
#
# Arguments:
#   WHAT: ...
endef
.PHONY: changelog
ifeq ($(PRINT_HELP),1)
changelog:
	echo "$$CHANGELOG_HELP_INFO"
else
changelog:
	$(call log_notice, "Generating CHANGELOG's for: $(WHAT)")
	$(MAKE) -C $(WHAT) changelog
	$(call log_success, "CHANGELOG generation for $(WHAT) succeeded!")
endif

# make clean - Clean up after builds
.PHONY: clean
clean:
	@echo Removing temporary distribution directories..
	@rm -rf $(OUT_DIR)

# #####################################
# DEPENDANT RECIPES
# #####################################

create-dist:
	$(call log_success, "Building collection into distribution directory: $(VIRTUAL_ENV)")
	ansible-galaxy collection build --output-path=./dist

# Python recipes
$(VIRTUAL_ENV):
	$(call log_success, "Creating Python virtual environment at: $(VIRTUAL_ENV)")
	python3 -m venv $(VIRTUAL_ENV)

py-install: $(VIRTUAL_ENV)
	$(call log_notice, "Sourcing new Python venv and installing dependencies..")
	source $(VIRTUAL_ENV)/bin/activate && \
		pip install -r requirements.txt

py-clean:
	$(call log_attention, "Removing Python test cache dirs and venv at: $(VIRTUAL_ENV)")
	[[ -d $(VIRTUAL_ENV) ]] && rm -rf $(VIRTUAL_ENV) || true
	[[ -d .pytest_cache ]] && rm -rf .pytest_cache || true
