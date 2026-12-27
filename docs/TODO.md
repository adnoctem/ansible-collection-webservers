# ✅ TODOs - `ansible-collection-webservers`

## ➕ Additions

## ✏️ Planned Changes

- [ ] In a later update or review after first publication, retire the Release workflow's `bootstrap` input and narrow the Checkov `CKV_GHA_7`
      suppression in `.github/linters/.checkov.yaml` to the remaining `sha` input.
- [ ] Confirm on the first GitHub Actions run that the test systems boot on GitHub's runners as they do on Docker Desktop with WSL 2, and record the
      duration of a Molecule job.
- [ ] Apply the collection from AWX once it runs, with the collection listed in the project's `collections/requirements.yml`.
- [ ] Remove the `meta-runtime[unsupported-version]` skip in `.github/linters/.ansible-lint.yml` once ansible-lint knows ansible-core 2.21.
- [ ] Support the Red Hat family once it is needed and tested: its codenames, a repository task file for dnf and a test system.
- [ ] Serve a TLS refusal for unknown names in the `apache` role, which needs a certificate of its own.

## 💡 Ideas

- [ ] Static sites served from a directory.
- [ ] Rate limits and access lists per site.

## 🔗 Links
