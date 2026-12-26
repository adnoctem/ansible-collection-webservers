# Ansible Role: `adnoctem.webservers.nginx`

Installs nginx from nginx.org on Debian 13 and Ubuntu 24.04 and 26.04 and serves sites that redirect or pass requests to a
backend, with optional TLS. nginx checks each file before it replaces the one in use.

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

The [usage guide][usage] describes redirects, HTTPS and the messages the role stops with. Every variable is described in the role's argument
specification, which `ansible-doc` prints:

```shell
ansible-doc --type role adnoctem.webservers.nginx
```

<!-- File references -->

[usage]: ../../docs/USAGE.md#common-tasks
