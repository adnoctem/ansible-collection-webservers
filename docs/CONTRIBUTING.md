# Ad Noctem Collective - `ansible-collection-webservers` Repository Contributing Guidelines

How to build, test and change `ansible-collection-webservers`. Read the [Architecture][architecture] for how the project is put together.

## 🧰 Prerequisites

- [pre-commit][precommit] and [Bun][bun], for the hooks every commit runs.
- [uv][uv], which installs the locked test tools and a Python between 3.13 and 3.14 if none is installed.
- [Docker][docker], for the test systems. Docker Desktop with WSL 2 and Docker Engine on Linux both work.
- [libsh][libsh] 0.9.0, for the shell scripts, with `LIBSH_DIR` set to its `lib` directory. The Makefile works without it and then prints plain text.
- curl, gpg and gpgv, for `make keys-check`.

The scripts in `scripts/` load libsh through `scripts/libsh.sh`, which names the version and stops with a message when `LIBSH_DIR` is unset or a
function is missing. `scripts/release-create.sh` also needs libsh's `release` extension, which a clone of the release has beside `lib/`. Clone the
tag the loader names, as the workflows do, rather than `main`, because libsh is 0.x and its minor releases may break compatibility:

```shell
version=$(sed -n 's/^LIBSH_EXPECTED_VERSION=//p' scripts/libsh.sh)
git clone --quiet --depth 1 --branch "v${version}" https://github.com/adnoctem/libsh.git "${HOME}/.local/share/libsh-${version}"
export LIBSH_DIR="${HOME}/.local/share/libsh-${version}/lib"
scripts/release-create.sh --check-prerequisites
```

## 🗂️ Repository Layout

| Path                     | Holds                                                                  |
| ------------------------ | ---------------------------------------------------------------------- |
| `roles/`                 | One directory per role                                                 |
| `extensions/molecule/`   | The Molecule configuration, the test systems and one scenario per role |
| `tests/requirements.yml` | The collections the tests need                                         |
| `tests/runner/`          | Playbooks that only a GitHub-hosted runner may run                     |
| `scripts/`               | Release tooling, the signing key check and the libsh loader            |
| `docs/`                  | The documents, this one included                                       |
| `.github/`               | Workflows, linter configuration and the Renovate configuration         |

## ⚒️ Building and Testing

Run `make help` for every target. `make env` sets up the development environment and `make teardown` removes it; `make lint` and `make format` run the
linting and formatting hooks. Before committing, run `pre-commit run --all-files`, and run it again after a hook modifies files until two runs in a row are
clean.

| Task                                               | Command                                               |
| -------------------------------------------------- | ----------------------------------------------------- |
| Install the test tools and the Git hook            | `make env`                                            |
| Test every scenario with ansible-core 2.22         | `make test`                                           |
| Test one scenario with ansible-core 2.21           | `make test SCENARIO=nginx ANSIBLE_CORE=2.21`          |
| Test every scenario on every tested release        | `make test-all`                                       |
| Build the collection archive into `dist/`          | `make build`                                          |
| Run `tests/runner/`, on a GitHub runner only       | `make test-runner`                                    |
| Check a release without changing anything          | `scripts/release-create.sh --version 0.2.0 --dry-run` |
| Compare the shipped signing keys with the vendors' | `make keys-check`                                     |

A scenario starts its containers, `molecule-<scenario>-<system>`, and removes them with their volumes at the end, also when it fails. `make test`
keeps everything Ansible and Molecule install in `.cache/`; `make teardown` deletes it with `.venv/`. The first run pulls the three test images,
which take about 5 GB of disk space once unpacked.

To look into a failing scenario, run its steps one by one, which leaves the containers running:

```shell
make env
export ANSIBLE_HOME="$PWD/.cache/ansible"
uv run molecule converge --scenario-name nginx
docker exec --interactive --tty molecule-nginx-debian13 bash
uv run molecule destroy --scenario-name nginx
```

## ➕ Adding a Role

1. Create `roles/<role>/` with the files every role has: `meta/argument_specs.yml`, `meta/main.yml`, `defaults/main.yml`, `vars/main.yml`,
   `tasks/main.yml` importing `preflight.yml` first, and a `README.md` that links to the usage guide. The [Architecture][architecture] describes what
   each holds.
2. Create `extensions/molecule/<role>/` with an empty-but-licensed `molecule.yml`, a `converge.yml` that includes `adnoctem.webservers.<role>`, and a
   `verify.yml` that checks the result on the system and that the role refuses wrong input. Add a `prepare.yml`, and point `ansible.playbooks.prepare`
   at it in `molecule.yml`, when the role needs a starting state.
3. Give required secrets no default, and use synthetic values in the tests: no real address, name, password or hash.
4. Document the user tasks in `docs/USAGE.md` and the design in `docs/ARCHITECTURE.md`, add the role to the README's table, and add its scope below.
5. Run `make test SCENARIO=<role>` with both ansible-core releases.

## ℹ️ Commit Message Format

Commits follow [Conventional Commits][conventional_commits], with one addition: the body opens with objective bullet points. Every line wraps at 72
columns.

```text
<type>(<scope>): <summary>

- <objective change>
- <objective change>

<one objective paragraph: why the change was needed>

Fixes #<issue>
BREAKING CHANGE: <what breaks and how to migrate>
```

### Header

The type is lowercase, the summary imperative and lowercase, with no trailing period.

| Type       | Use                                  |
| ---------- | ------------------------------------ |
| `feat`     | A new feature                        |
| `fix`      | A bug fix                            |
| `docs`     | Documentation only                   |
| `refactor` | A change that neither fixes nor adds |
| `test`     | Tests only                           |
| `build`    | The build system or dependencies     |
| `ci`       | The CI configuration                 |
| `chore`    | Anything else that does not release  |

The type decides the release: `feat` releases a minor version and `fix` a patch, and while the project is 0.x a breaking change releases a minor version.
Split mixed work into separate commits.

### Scopes

| Scope      | Covers                                                                 |
| ---------- | ---------------------------------------------------------------------- |
| `nginx`    | The `nginx` role and its scenario                                      |
| `apache`   | The `apache` role and its scenario                                     |
| `molecule` | The shared Molecule configuration, test systems and `default` scenario |
| `deps`     | `pyproject.toml`, `uv.lock` and `tests/requirements.yml`               |
| `actions`  | The workflows                                                          |
| `release`  | Release tooling and `galaxy.yml`                                       |

A change to the repository as a whole, such as a linter configuration, takes no scope.

### Body

Required for every type except `docs`. The bullets state what changed; the closing paragraph states why. Neither narrates how the change was found.

### Footer

Footers hold only `Fixes #<issue>` and `Closes #<issue>` references and `BREAKING CHANGE: <what breaks and how to migrate>`.

## ✅ How to Contribute

1. Open an issue describing the problem before a large change.
2. Fork the repository and create a branch for one logical unit of work.
3. Make the change, update the documentation in the same commit, and run the checks above.
4. Open a pull request whose title is a valid commit header. Add commits rather than force-pushing while it is under review.

<!-- File references -->

[architecture]: ARCHITECTURE.md

<!-- Third-party -->

[precommit]: https://pre-commit.com/
[bun]: https://bun.sh/
[uv]: https://docs.astral.sh/uv/
[docker]: https://docs.docker.com/engine/
[libsh]: https://github.com/adnoctem/libsh
[conventional_commits]: https://www.conventionalcommits.org/en/v1.0.0/
