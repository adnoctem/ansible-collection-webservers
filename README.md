# Ansible collection: Web servers

Ansible collection for web servers, published as `adnoctem.webservers`.

> [!WARNING]
> The roles date from 2023 and have not been tested since. Do not use them on a server yet.

## Roles

| Role     | What it does                                                                      |
| -------- | --------------------------------------------------------------------------------- |
| `apache` | Installs and configures the Apache HTTP Server with its modules and virtual hosts |
| `nginx`  | Installs and configures Nginx with its virtual hosts                              |

The repository still contains older roles that will be removed: `apache-OLD`.

## Installation

The collection is not on Ansible Galaxy yet. Install it from this repository:

```shell
ansible-galaxy collection install git+ssh://git@github.com/adnoctem/ansible-collection-webservers.git,main
```

## Usage

```yaml
- hosts: all
  become: true
  roles:
    - role: adnoctem.webservers.apache
```

The variables of a role and their default values are in its `defaults/main.yml`.

## Contributing

See [CONTRIBUTING.md](docs/CONTRIBUTING.md) for the commit message format.

## License

[MIT](LICENSE)
