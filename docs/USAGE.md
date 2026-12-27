# `ansible-collection-webservers` Usage

The collection `adnoctem.webservers` runs nginx or Apache in front of applications. Its roles serve sites that redirect or pass requests to a
backend, with optional TLS. This guide covers installing the collection, the kinds of sites, and what to do when the role refuses a site.

See the [README][readme] for an overview. Review the [security policy][security] before sharing diagnostics.

- [Get started][get_started]
- [Configure the roles][configure_the_roles]
- [Common tasks][common_tasks]
- [Advanced use][advanced_use]
- [Troubleshooting and recovery][troubleshooting_and_recovery]

## Get started

**On the machine that runs Ansible** you need ansible-core 2.21 or 2.22, the releases the roles are tested on, and SSH access to the hosts.

**On each host** you need one of the supported systems with systemd, Python 3 and a user that may become root:

| System       | Codename   |
| ------------ | ---------- |
| Debian 13    | `trixie`   |
| Ubuntu 24.04 | `noble`    |
| Ubuntu 26.04 | `resolute` |

Install the collection from its repository. It is not published on Ansible Galaxy:

```shell
ansible-galaxy collection install git+ssh://git@github.com/adnoctem/ansible-collection-webservers.git,main
```

In a project, list it in `collections/requirements.yml` instead, pinned to a release tag once one exists:

```yaml
collections:
  - name: git@github.com:adnoctem/ansible-collection-webservers.git
    type: git
    version: main
```

Use one of the two roles on a host; both listen on ports 80 and 443. A playbook that serves an application listening on port 8080 under
`app.example.com` with nginx:

```yaml
- name: Serve a reverse proxy
  hosts: web
  become: true
  roles:
    - role: adnoctem.webservers.nginx
      vars:
        nginx_sites:
          - name: app
            server_names: [app.example.com]
            proxy_pass: http://127.0.0.1:8080
```

```shell
ansible-playbook --inventory inventory.yml web.yml
```

`curl --header 'Host: app.example.com' http://<host>/` on another machine returns the application's answer. Running the playbook a second time
reports no changes. For Apache, use `adnoctem.webservers.apache` and `apache_sites` with the same keys.

## Configure the roles

Each role checks its variables against its argument specification before it changes anything, and stops with the name of a variable that has the
wrong type or value. The specification is the reference for every variable, its default and what it does:

```shell
ansible-doc --type role adnoctem.webservers.nginx
ansible-doc --type role adnoctem.webservers.apache
```

Set the variables where Ansible's precedence puts them for your inventory, usually in `group_vars/` or in the play. The roles take no secrets.

## Common tasks

### Redirect a domain

```yaml
nginx_sites:
  - name: old-domain
    server_names: [old.example.com, www.old.example.com]
    redirect: https://www.example.com
```

The path and query are kept: `http://old.example.com/a?b=1` goes to `https://www.example.com/a?b=1`. Set `redirect_keep_path: false` to send
every request to the target itself, and `redirect_code` to 302 or 307 while the redirect is not final, because browsers remember 301 and 308.

### Serve a site over HTTPS

Request the certificate with the `adnoctem.encryption.certbot` role, using the webroot the site serves for the challenge, then name the files:

```yaml
nginx_sites:
  - name: app
    server_names: [app.example.com]
    proxy_pass: http://127.0.0.1:8080
    acme_webroot: /var/www/acme
    tls_certificate: /etc/letsencrypt/live/app/fullchain.pem
    tls_certificate_key: /etc/letsencrypt/live/app/privkey.pem
```

For the first request the certificate does not exist yet. Apply the site without the two `tls_` keys, request the certificate, then add them.
Port 80 then redirects to HTTPS except for the challenge path. List the web server in `certbot_reload_services` so that it loads renewed
certificates.

### Remove a site

```yaml
nginx_sites:
  - name: old-domain
    state: absent
```

Removing a site from the list leaves its file in place.

## Advanced use

### Add directives the roles do not cover

`extra_config` is added to the site's server block as it is written, and `nginx_http_extra_config` or `apache_extra_config` to the server-wide
configuration. The web server checks them before use. A site with only `extra_config` and no `redirect` or `proxy_pass` serves whatever its
directives say:

```yaml
nginx_sites:
  - name: health
    server_names: [health.example.com]
    extra_config: |
      location / {
          return 200 "ok\n";
      }
```

### Choose nginx's branch

The role installs nginx.org's mainline branch, which nginx recommends. Set `nginx_branch` to `stable` for the stable branch,
in the inventory or where the role is applied:

```yaml
- name: Serve the sites
  hosts: web
  become: true
  roles:
    - role: adnoctem.webservers.nginx
      vars:
        nginx_branch: stable
```

On a host that already runs nginx.org's nginx from the other branch, the role installs the newest version of the chosen branch
and restarts nginx before it writes the configuration. The restart closes open connections.

A move from mainline to stable installs an older nginx, so the role stops before any change unless
`nginx_allow_downgrade: true` is set as well. Remove that setting after the move: the role installs a stable version only
when the branch changes, so it is not needed again.

## Troubleshooting and recovery

### The role stops on the first task

`Stop unless the host runs a supported release with systemd` names the system it found. The roles support only the systems in
[Get started][get_started]; on any other they stop before changing anything.

### The nginx role stops before installing an older nginx

The host runs mainline and `nginx_branch` is `stable`. Set `nginx_allow_downgrade: true` for that run to make the move, as
[Choose nginx's branch](#choose-nginxs-branch) describes, or set `nginx_branch: mainline`.

### The nginx role stops because the distribution's nginx is installed

nginx.org's package replaces the distribution's and does not read `sites-enabled/`. Move the sites into `nginx_sites`, then remove the
distribution's packages with `sudo apt purge nginx nginx-common` and run the role again.

### A site is malformed

`Stop if a site is malformed` names the site. Check that it has a server name, exactly one of `redirect` and `proxy_pass` or else
`extra_config`, URLs that start with `http://` or `https://` and contain no spaces, quotes or semicolons, and both TLS paths or neither.

### The web server rejects a site

`Write the sites` fails with the web server's message, such as `unknown directive`, and the file in use stays as it was; the web server keeps
running. Fix the site, usually its `extra_config`, and run the role again. If `Check the whole configuration` fails instead, two files clash,
for example two sites with the same name; the message names the files.

<!-- INTERNAL REFERENCES -->

<!-- File references -->

[get_started]: #get-started
[configure_the_roles]: #configure-the-roles
[common_tasks]: #common-tasks
[advanced_use]: #advanced-use
[troubleshooting_and_recovery]: #troubleshooting-and-recovery
[readme]: ../README.md
[security]: SECURITY.md
