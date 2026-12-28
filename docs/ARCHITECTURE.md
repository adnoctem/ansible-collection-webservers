# `ansible-collection-webservers` Architecture

`adnoctem.webservers` is an Ansible collection of roles that run web servers. Each role configures one piece of software on a host
and is tested on its own, in containers that boot systemd, by a Molecule scenario of the same name. The collection has no plugins or modules and no
runtime dependencies on other collections.

## Repository Layout

| Path                     | Holds                                                                                                               |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------- |
| `roles/`                 | One directory per role                                                                                              |
| `extensions/molecule/`   | The Molecule configuration, the test systems and one scenario per role                                              |
| `tests/requirements.yml` | The collections the tests need and the roles do not                                                                 |
| `tests/runner/`          | Playbooks that test on a GitHub-hosted runner what containers cannot                                                |
| `meta/runtime.yml`       | The oldest ansible-core release the collection supports                                                             |
| `galaxy.yml`             | The collection's name, version and what its archive leaves out                                                      |
| `scripts/`               | The libsh loader, `release-create.sh`, which writes the release version and builds the archive, and `keys-check.sh` |
| `pyproject.toml`         | The test tools and the tested ansible-core releases, locked in `uv.lock`                                            |
| `docs/`                  | Usage and upgrade guides, architecture, contributing guidelines, security policy, code of conduct and TODOs         |
| `.github/`               | Workflows, linter configuration and the Renovate configuration                                                      |

## Roles

Every role follows the same shape, so that the next one is written and reviewed the same way:

- **`meta/argument_specs.yml`** describes every variable, its type, default and meaning. Ansible checks a play's values against it before the
  role's first task, and `ansible-doc --type role adnoctem.webservers.<role>` prints it. It is the only reference for the variables; READMEs link to
  it instead of repeating it.
- **`defaults/main.yml`** holds the defaults the specification describes. A secret has no default and is marked required, so a missing one stops the
  role before it changes anything.
- **`vars/main.yml`** holds the values a user does not change: supported releases, package names, file paths. Its variables start with `__<role>_`.
- **`tasks/main.yml`** imports one file per stage, starting with `preflight.yml`, which checks the host and whatever the argument specification cannot,
  and stops with a message naming what is wrong.
- **Handlers** restart a service once at the end of the play, however many tasks changed its configuration.

A role supports exactly the systems it is tested on and checks for them by release codename. Support for another family, such as Red Hat, would add
its codenames, a task file per stage that differs, such as the package repository, and a test system in the inventory; nothing in a role assumes
there is only one family beyond the stage files that call apt.

## Sites

Both roles take a list of sites with the same keys: `name`, `server_names`, then `redirect` or `proxy_pass` or only `extra_config`, optional
`tls_certificate` and `tls_certificate_key`, `acme_webroot`, and `state`. A site with a certificate is served on port 443 with HTTP/2, and its
port 80 redirects to HTTPS except for the ACME challenge path. A proxied site passes the original host, the client address in `X-Real-IP` and
`X-Forwarded-For`, the scheme in `X-Forwarded-Proto` and WebSocket upgrades. Every value that ends up in the configuration is checked against a
pattern that rejects whitespace, quotes, semicolons and the characters that would start another directive; `extra_config` is written as it is
and left to the web server's check.

**Checked before use.** Each file is written through the module's `validate` step: the web server loads the new file on its own and the old one
stays in place when that fails. After all files are written, the whole configuration is checked before the handler reloads the server, so a
clash between two files stops the role while the server keeps running with what it loaded.

**Unknown names.** By default each role answers names no site serves with a refusal instead of with the first site.

## `nginx`

Installs nginx from nginx.org's repository, mainline by default. The repository's three signing keys are shipped in `files/nginx.asc` and
written into the sources file as `Signed-By`, so apt trusts them for that repository only; their fingerprints, 573BFD6B3D8FBC641079A6ABABF5BD827BD9BF62,
8540A6F18833A80E9C1653A42FD21310B49F6B46 and 9E9BE90EACBCDE69FE9B204CBCDCD8A38D88A2B3, are the ones nginx.org publishes. An apt preference pins
nginx to nginx.org, whose package uses `/etc/nginx/conf.d/` and the `nginx` user. The role stops if the distribution's nginx is installed,
because nginx.org's package would replace it and drop its `sites-enabled/` sites.

`/usr/local/sbin/ansible-nginx-check-site` checks one site file inside an otherwise empty configuration; it is a plain shell script. The server
for unknown names closes the connection on port 80 and refuses the TLS handshake on port 443 without a certificate.

## `apache`

Installs Apache from the distribution, which apt verifies; there is no vendor repository. The role enables `rewrite`, `headers`, `proxy` and
`proxy_http`, and `ssl` and `http2` only when a site has a certificate, because `ssl` alone opens a listener on port 443 that stops Apache from
starting without one. Each file is checked with `apache2ctl -t -c "Include <file>"` against the configuration in use. The server settings in
`conf-enabled/zz-ansible.conf` load after the distribution's `security.conf` and hide the version. Requests for unknown names get 403 from the
site `000-ansible-default`, which sorts first; Apache has no way to close the connection without an answer, and for TLS the first site on port
443 still answers unknown names.

## Tests

### Molecule scenarios

The tests use Molecule's ansible-native configuration in `extensions/molecule/`. There is no Molecule driver: the playbooks in `resources/` start
and remove the test systems with `community.docker.docker_container`, and Ansible reaches them with the `community.docker.docker` connection.

- **`config.yml`** is shared by every scenario. It names the inventory and the shared playbooks and sets the sequence: destroy, syntax, create,
  prepare, converge, idempotence, verify, destroy. Idempotence applies the role a second time and fails on any task that reports a change.
- **`inventory.yml`** lists the test systems and their images, pinned by digest. Every scenario starts its own containers, named
  `molecule-<scenario>-<system>`, so no role sees another's changes.
- **`default/`** tests the test systems themselves: systemd boots, cgroup v2 is mounted and `systemd-modules-load` is the only failed unit.
- **`<role>/`** holds a role's `converge.yml` and `verify.yml`, and a `prepare.yml` when the role needs a starting state. `verify.yml` checks the
  result on the system - services, files, the software working - and that the role refuses wrong input without changing anything.

The three systems of a scenario run side by side in one Ansible run. `make test` sets `ANSIBLE_HOME` to `.cache/ansible`, so the collection
Molecule installs for a run stays inside the repository and never reaches the collection path of the machine's own playbooks.

### Test systems

The images are Jeff Geerling's `docker-<system>-ansible` images, which boot systemd as PID 1. They run privileged, with a private cgroup namespace,
and with a command that makes systemd start on every Docker host:

```shell
[ "$(stat -fc %T /sys/fs/cgroup)" = cgroup2fs ] || umount /sys/fs/cgroup; exec /lib/systemd/systemd
```

The images declare `/sys/fs/cgroup` as a volume. In a private cgroup namespace Docker mounts the container's cgroup2 file system there, and the
empty volume then covers it: systemd finds no cgroup2, tries cgroup v1 and exits with 255. The command removes the volume's mount when it covers
the cgroup2 file system and does nothing otherwise. The images' own instructions bind the host's `/sys/fs/cgroup` with the host's cgroup namespace
instead, which fails on Docker Desktop, because its cgroup tree has no directory for the container. The private namespace also keeps the
container's cgroups out of the host's tree.

`/var/lib/docker` and `/var/lib/containerd` are volumes, so a Docker Engine under test keeps its data outside the container's overlay file system.

### What containers cannot test

A privileged container shares the kernel with every other container on the same Docker host, including Docker Desktop's other workloads. A test
must therefore not change kernel settings, load modules or write packet filter rules that reach beyond its container. Settings of the container's
own network namespace, such as its packet filter rules and forwarding, stay inside it; the kernel may still load a module a test asks for, such as
a netfilter module, and a loaded module is shared with the whole Docker host.

Containers do not test a reboot, real packet filtering on the host's interfaces, kernel parameters or a network outside the Docker host; the
runner tests below cover the second and third.

The `nginx` and `apache` scenarios run a small backend in each test system that echoes the headers it receives, a self-signed certificate for the
TLS site, and test names pointing at the system itself. They check the redirect, the proxied request and its headers, the ACME path, HTTPS with
verification against the test certificate, the refusal of unknown names, and that a site the web server cannot load is refused while the old one
keeps serving.

### Runner tests

What only a machine of its own can prove - kernel parameters, packet filter rules on the host's interfaces - is tested by the playbooks in
`tests/runner/`, when a repository has any. `make test-runner` builds and installs the collection, applies each playbook to the machine it runs
on, applies it a second time and fails if that run changes anything. The Testing workflow runs it in the `runner` job on a GitHub-hosted runner,
a virtual machine that is discarded after the job.

Both the target and `tests/runner/guard.yml`, which every playbook imports first, refuse to run anywhere else: the target unless
`GITHUB_ACTIONS` is `true` and `RUNNER_ENVIRONMENT` is `github-hosted`, the guard also in a container, in WSL and on a machine that hosts
virtual machines. A repository without such playbooks passes the job at once.

## Build and Distribution

`make build` builds `dist/adnoctem-webservers-<version>.tar.gz` with `ansible-galaxy collection build`; `build_ignore` in `galaxy.yml` leaves out
the tests, the development tools and the contributor documents.

A release is a GitHub release with that archive and `CHECKSUMS_SHA256.txt` attached. Testing dispatches the Release workflow after a green
push. Release checks for an existing version first: with none it publishes nothing and says so, and the first version, 0.1.0, is published by
dispatching it by hand with `bootstrap`. After that, semantic-release works out the next version from the commits and hands it to
`scripts/release-create.sh`, which refuses any version outside `0.x`, writes it into `galaxy.yml`, builds the archive and lists its checksum;
semantic-release then commits `galaxy.yml` and `CHANGELOG.md`. The script reads the collection's namespace and name from `galaxy.yml` and is the
same in every `ansible-collection-*` repository. It is built on [libsh][libsh], which the workflows clone at the pinned tag and check against the
commit it points at. The collection is not published to Ansible Galaxy.

### Signing keys

`.github/signing-keys.txt` lists the apt signing keys the roles ship, with the vendor's `InRelease` file each has to verify and the URLs the vendor
publishes it at. Every week the Signing keys workflow runs `scripts/keys-check.sh`, which checks that each shipped key still verifies the current
`InRelease` file, as apt on a host does, compares its fingerprints and expiry dates with the published key, and warns when the signing key expires
within 60 days. A published key that differs and verifies the repository is proposed in a pull request with both sets of fingerprints, for a person
to review; a shipped key that no longer verifies fails the run. `make keys-check` runs the same check locally without changing anything.

<!-- Third-party -->

[libsh]: https://github.com/adnoctem/libsh
