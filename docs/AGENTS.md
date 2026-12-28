# AGENTS.md - `ansible-collection-webservers`

`ansible-collection-webservers` is the Ansible collection `adnoctem.webservers`, roles that run nginx and Apache as redirecting servers and
reverse proxies on Debian and Ubuntu. It is MIT licensed. This file records what an agent otherwise gets wrong here; `docs/CONTRIBUTING.md` is the detailed guide.

## Repository tasks

| Task                              | Command                                         |
| --------------------------------- | ----------------------------------------------- |
| Check the required tools          | `make tools-check`                              |
| Set up the environment            | `make env`                                      |
| Run the linting hooks             | `make lint`                                     |
| Run the formatting hooks          | `make format`                                   |
| Test every scenario               | `make test` (`ANSIBLE_CORE=2.21` for the other) |
| Test one role                     | `make test SCENARIO=<role>`                     |
| Test on every tested ansible-core | `make test-all`                                 |
| Build the collection archive      | `make build`                                    |
| Check the shipped signing keys    | `make keys-check`                               |
| Runner tests (GitHub runner only) | `make test-runner`, in CI only                  |
| Remove the environment            | `make teardown`                                 |
| Full gate before a commit         | `pre-commit run --all-files`                    |

Run the full gate before every commit and run it again after a hook modifies files, until two runs in a row are clean.

## Conventions

- Edit this file, `docs/AGENTS.md`. The root `AGENTS.md` is a symbolic link to it.
- Commits are Conventional Commits: a header, objective bullet points of the changes, one paragraph giving the reason, and footers only for `Fixes #<issue>`,
  `Closes #<issue>` and `BREAKING CHANGE:`. Lines wrap at 72 columns, and no message carries an AI co-author trailer. The scopes are listed in
  `docs/CONTRIBUTING.md`.
- Commit locally as you go. Never push, tag, release or publish without explicit authorization for that act. Never publish to Ansible Galaxy: a
  published version can never be changed or deleted.
- Ask before adding any dependency, with its version, license, transitive cost and the standard-library alternative.
- Documents describe the project as it is. Maintainer history and decision narratives do not belong in this repository.
- Keep user procedures together in `docs/USAGE.md`. Link to the relevant heading from the README and update the guide with the behavior.
- American English throughout.
- The `ansible-collection-*` repositories share everything that is not specific to their roles: documents, linters, hooks, workflows,
  Makefile and the Molecule setup. Keep a change to the shared parts identical in form, so that it can be carried to the others.

## Readable code

A person has to be able to read and audit everything here.

- Write for the next reader. Plain beats clever, and nothing is abstracted before a second use needs it.
- One function does one thing, and its name says what. Nest at most three levels deep and return early.
- Comments explain why, not what.
- Keep changes small enough to review in one sitting. Nothing is merged until a person has read and understood it.
- Indent with two spaces in data, configuration, shell and web files, and with four in other programming languages. Use tabs only where a tool requires them.
- For everything else, follow the Google Style Guides, or the language's community standard where Google has none.

## Testing rules

- Never apply a role to a real server, to the development machine or to its WSL system. Roles run only against the Molecule containers.
- Run Molecule through `make test`, or with `ANSIBLE_HOME` set to `.cache/ansible`. Without it, Molecule installs this collection into
  `~/.ansible/collections`, where the machine's own playbooks would pick up the test copy.
- Stop and remove only containers named `molecule-*` that a test started. Other containers on the Docker host belong to someone else.
- The test containers are privileged and share the kernel with the Docker host. A test must not change kernel settings, load modules or write
  packet filter rules outside its container; whatever needs that is tested elsewhere and recorded in `docs/TODO.md`.
- A role scenario checks the result on the system, not only that the role ran, and runs the role a second time without changes.
- Never run `make test-runner` or a playbook in `tests/runner/` outside a GitHub-hosted runner, and never fake the variables its guard reads.

## Security review rules

- No secret is accepted as a flag or passed as a process argument, and none is written to a log. A task that handles one sets `no_log: true`.
- A required secret has no default; the argument specification marks it required, so the role stops before its first change when it is missing.
- TLS verification is never disabled to get past a failure.
- Downloaded executables and signing keys are verified against a trusted hash, signature or fingerprint before they are used; no code evaluates a
  constructed command string.
- Fixtures are synthetic: no real address, name, password or hash in defaults, examples or tests. Nothing from the gitignored `secrets/` directory is
  quoted in commits or issues.
- Pin every action, hook, image and downloaded collection to a verified commit or digest, with a comment naming its version.

## Layout

| Path                     | Holds                                                                                                    |
| ------------------------ | -------------------------------------------------------------------------------------------------------- |
| `roles/`                 | One directory per role                                                                                   |
| `extensions/molecule/`   | The Molecule configuration, the test systems and one scenario per role                                   |
| `tests/requirements.yml` | The collections the tests need                                                                           |
| `tests/runner/`          | Playbooks that only a GitHub-hosted runner may run                                                       |
| `scripts/`               | Release tooling, the signing key check and the libsh loader                                              |
| `docs/`                  | Usage and upgrade guides, architecture, contributing guidelines, security policy, code of conduct, TODOs |
| `.github/`               | Workflows, linter configuration and the Renovate configuration                                           |
| `secrets/`               | Local-only material; gitignored and never read into commits                                              |
