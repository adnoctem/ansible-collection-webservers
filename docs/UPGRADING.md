# Upgrading `ansible-collection-webservers`

The collection needs ansible-core 2.21 or later on the machine that runs Ansible, and its roles support Debian 13, Ubuntu 24.04 and Ubuntu 26.04.

## Before you upgrade

1. Back up the hosts the roles manage, or at least the configuration files the roles write.
2. Change the version in your `collections/requirements.yml` to the tag of the new release.
3. Install it with `ansible-galaxy collection install --force -r collections/requirements.yml`, apply your playbook to a host outside
   production, and check the result before it reaches the others.

No version has needed any changes so far.
