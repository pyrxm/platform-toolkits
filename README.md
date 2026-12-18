# Platform Toolkits

Some containers images that I build, which I find useful for debugging stuff from a Kubernetes Cluster.

## Toolkits

Below is a list of available toolkits and a brief description of what the use case is.

You can pull each one from `ghcr.io/pyrxm/ptk-${flavor}-toolkit:latest`, where `${flavor}` is identified from the below:

### Alpine Linux based

 - `network` - Network debugging tools such as `tshark`, `mtr`, `iperf` `nmap`, inspired by [nicolaka/netshoot](https://github.com/nicolaka/netshoot).
 - `proxy` - Runs [Microsocks](https://github.com/rofl0r/microsocks) to provide a lightweight SOCKS5 proxy (@TODO: Add support for `mitmproxy`)
 - `data` - Database client tools such as `mysql`, `psql` and `redis-cli`, bundled with some basic network tools to check connectivity and name resolution.

 ### Fedora Linux based

 - `platform` - Container image shipped with `chezmoi`, `mise`, `soar` and `devbox`/`nix` and a wrapper `/entrypoint.sh` script to install tools and local configuration at runtime.
 - `platform-lite` - The `platform` image without `devbox`/`nix`: ships `chezmoi`, `mise` and `soar`, so `devbox.json` configuration is not supported.

> [!WARNING]
> The `platform` and `platform-lite` images are a lot more powerful than the other images (passwordless `sudo`, tools installed from the internet), they are intended for extremely short-lived pods troubleshooting highly specific scenarios where specialised tools are required. Never leave these pods running for longer than needed!

## Configuring the platform images

On first start `/entrypoint.sh` sets up the environment, then runs the container command. It is configured with environment variables:

| Variable | Purpose |
|---|---|
| `PLATFORM_TOOLKIT_CONFIG_PATH` | Folder holding any of `devbox.json`, `devbox.lock`, `mise.toml` and `.tool-versions`; they are linked into the home directory and installed. Defaults to `/tmp` (the Helm chart sets `/.tools`). |
| `PLATFORM_TOOLKIT_CHEZMOI_REPO` | Dotfiles repository to apply with `chezmoi init --apply`. |
| `PLATFORM_TOOLKIT_INSTALL_OMZ` | Set to `true` to install [oh-my-zsh](https://ohmyz.sh). |

Setup is only marked as done when every step succeeds, so a failed setup (e.g. a download error) runs again on the next start. A `devbox.json` needs the `platform` image; `platform-lite` stops setup with a "Missing dependency ... devbox" error.

To bake your tools into an image instead of installing them at start-up, build `FROM` a platform image, copy your config files into `PLATFORM_TOOLKIT_CONFIG_PATH` and `RUN /entrypoint.sh` (see [`tests/Dockerfile`](tests/Dockerfile)).

## Helm chart

The chart is published to `oci://ghcr.io/pyrxm/platform-toolkit` and runs one toolkit as a StatefulSet (one replica by default):

```sh
helm install debug oci://ghcr.io/pyrxm/platform-toolkit \
  --set toolkit.name=platform-lite \
  --set config.chezmoiRepo=https://github.com/<you>/dotfiles.git \
  --set-file config.platform.mise_toml=./mise.toml
```

 - Each pod starts with its image's own command, so `proxy` runs Microsocks and the platform images run `/entrypoint.sh`. Set `exec.command`/`exec.args` only to override this.
 - `config.platform` (`mise_toml`, `devbox_json`, `tool_versions`) is mounted read-only at `config.mountPath` (default `/.tools`). `config.chezmoiRepo` works with or without it.

> [!WARNING]
> The `proxy` toolkit's SOCKS5 proxy on port `1080` has no authentication: anything that can reach the pod can use it.

Upgrading from chart `0.3.x`: drop any `exec.command: ["/entrypoint.sh"]` override (no longer needed), and note `config.mountPath` moved from `/tmp`, which was hidden by the read-only mount.

## Development

 - Every package list and every pinned version lives in [`toolkits.yaml`](toolkits.yaml); only the default shell (`DEFAULT_SHELL`, plus `git` when it is zsh) and build-only packages stay in the template. Quote each version (YAML reads `3.20` as `3.2`; the render rejects unquoted ones), and changing `microsocks` needs its new `microsocks_sha256` too.
 - The `Dockerfile` is generated from `toolkits.yaml` and [`templates/Dockerfile.j2`](templates/Dockerfile.j2) by [jordplate](https://github.com/pyrxm/jordplate) and is not committed. `just render` writes it; the build recipes and CI run it first. On a fresh clone, run `mise install` (installs `just` and `jordplate` from `.config/mise.toml`) before `just render` or a plain `podman build .`.
 - Build an image locally with `just build-image <flavor>` (e.g. `just build-image platform-lite`); run `just` to list all recipes.
 - Pull requests build every image; Trivy scans all but the platform images.
 - GitHub Actions are pinned to commit SHAs and updated weekly by Dependabot.
