# huddle-containers

Sandbox toolbox images for huddle agent sessions. Each folder is one image type, a plain Debian toolbox with the tools a kind of task needs. The huddle harness is not part of any image: it is a self-contained CLI injected at launch (see below). A project's image catalog (IMM-2481) lets a project allow an image and a session pick one.

| folder | image | for |
|---|---|---|
| `coding/` | `huddle-go-harness-coding` | writing code and running tests: git, Go, Python with uv, Node with pnpm, yarn and TypeScript, build tools, AWS CLI, kubectl, helm, gh, database clients, and the issue-flow scripts (`flow/`, `cline-check.sh`) |
| `media/` | `huddle-go-harness-media` | audio, video and images: ffmpeg, sox, ImageMagick, mediainfo, exiftool, flac, lame, opus, mkvtoolnix, chromaprint, beets, yt-dlp, mutagen |
| `browser/` | `huddle-go-harness-browser` | reading websites like a person: Playwright (Node and Python) with Chromium and Noto fonts, and the `browse` CLI. `smoke/smoke.sh` is the offline smoke test |
| `ops/` | `huddle-go-harness-ops` | cluster and infrastructure: kubectl, helm, kustomize, k9s, argocd, flux, sops, age, kubeseal, terraform, AWS CLI, gh, yq |

The image names keep the old `huddle-go-harness-<type>` prefix until the cutover (IMM-3091) decides otherwise.

## CI

PR checks run on GitHub Actions; Woodpecker only builds and pushes on main. Woodpecker never runs a `pull_request` event (IMM-2984, `docs/ci-fork-prs.md` in the huddle repo): a fork's PR ships its own `.woodpecker.yml`, which would run on the trusted shared agents with access to buildkitd and the cluster, and no `when:` filter can restrict that.

| where | event | job or step | what it does |
|---|---|---|---|
| GitHub Actions (`.github/workflows/pr.yml`) | pull request | `build-check` (one per type) | builds `<type>/Dockerfile` with buildx, nothing pushed, no registry login |
| GitHub Actions | pull request | `cline-check` | `coding/cline-check.sh` (the huddle-coupled checks SKIP without `HUDDLE_REPO`) |
| Woodpecker (`.woodpecker.yml`) | push to `main` | `build-images` | builds every `<type>/Dockerfile` on the cluster's shared buildkitd through `ci/build-images.sh`, pushes `huddle-go-harness-<type>:<commit sha>` and `:main` (one build, one digest), prints `pushed <image>@<digest>` and lists `type=digest` in `digests.txt` |
| Woodpecker | push to `main` | `cline-check` | `coding/cline-check.sh` |

One failing type does not stop the others in `build-images`; the step fails at the end. The PR workflow has no secrets and a read-only token.

`browser/smoke/smoke.sh` runs inside the browser image build, so `build-check` covers it. A separate run-time smoke step is a TODO in `.woodpecker.yml`: it needs the built image.

Woodpecker step images are pinned by digest. Only `build-images` gets the repo secret `huddle_go_registry` (the registry `host:port`).

## Build and push by hand

```sh
HUDDLE_REGISTRY=<registry host:port> ./build.sh coding
```

The script builds `<type>/Dockerfile`, pushes `$HUDDLE_REGISTRY/huddle-go-harness-<type>:<UTC timestamp>` and prints the digest-pinned reference (`...@sha256:...`) for the catalog. It needs docker with buildx and host `python3` (it parses the buildx metadata).

`coding/cline-check.sh` runs two checks against the huddle repo only when `HUDDLE_REPO` points at a checkout. Without it, both are reported as SKIP: the `coding/scrub-names` vs `docs/issue-flow.md` check and the `PNPM_REPO_VERSION` vs `ui/package.json` check.

## The toolbox contract

A Dockerfile here must keep these, or sessions on the image fail to start or misbehave:

- `FROM debian:bookworm-slim@sha256:...`, pinned by digest (glibc, never musl or Alpine: the injected harness and most tools need glibc). Bump the digest deliberately, in every Dockerfile.
- The harness user: group and user `harness`, uid and gid 10001, shell `/usr/sbin/nologin`, no home directory created.
- `/sessions/home` exists and is owned by 10001:10001, with `ENV HOME=/sessions/home`. `/workspace` exists, owned by 10001:10001.
- End with `USER 10001:10001` and `WORKDIR /workspace`. Install as root before that.
- `git`, `curl` and `ca-certificates` are installed (the stock harness image provided them and agents reach for them first). Node 22 is installed where tools need it (`coding/`, `browser/`), copied from the official `node` image.
- `libstdc++6` and `libgcc-s1` are provided, because the injected harness ships its own Node, which needs them. `debian:bookworm-slim` already has them.
- No `ENTRYPOINT` or `CMD`. The launcher supplies the command that runs the injected harness.
- No harness code, and no credentials: AWS keys, a kubeconfig or a GitHub token come from the project's secrets as environment variables.
- The pod's root filesystem is read-only. Only `/workspace` (the project's files), `/sessions` (persistent per project; `HOME` is `/sessions/home`) and `/tmp` are writable, so caches and user installs belong under `HOME`, and anything a tool downloads on first use should be fetched at build time.

The harness launcher, not the toolbox, must set `CLAUDE_CONFIG_DIR` and `NODE_ENV`, and mount the agent docs at `/usr/share/huddle/agent-docs` (tracked by the harness injection issue IMM-3087 and the cutover IMM-3091).

At runtime an agent reaches only the model API and the cluster Services on its project's allow-list (the Network tab), so bake in what a task always needs.

## How the harness gets injected

Per the epic decision (IMM-3084), the harness is built as a self-contained CLI and mounted read-only into the sandbox pod at launch, then run as the command. That is why an image carries no harness and no entrypoint: any image that meets the contract above can run a session. The harness expects the launch environment (hub address, token, launch id) as container env, plus `CLAUDE_CONFIG_DIR=/sessions`, which the launcher sets; images do not. The mount path and launch command are defined by the huddle repo (IMM-3091 cutover).

## Adding a type

Copy `coding/` (or the smallest folder, `media/`) to a new folder, trim or extend it, keep the base block at the top of the Dockerfile as is, and add a row to the table above and an entry to `llms.txt` if it ships docs. The folder name must be lowercase letters, digits and single hyphens; it becomes the image name `huddle-go-harness-<type>`. Build it with `./build.sh <type>`.

## The browser image: what the free verbs can still do

`browse` is at `/opt/huddle-browser/browse` (root-owned, not writable by uid 10001); the permission rules for its safe verbs match that absolute path only, because `/sessions/home/.local/bin` comes first on PATH and an agent can write there. The `/usr/local/bin/browse` link is for convenience and its calls prompt. Residual risks of the verbs that need no prompt:

- `go` follows any plain GET link. On some sites that link can add to a cart, log out or confirm something.
- `open` and `go` reach whatever the pod's egress allows, including cluster Services on the allow-list.
- A URL can carry data out: the agent can put text it has read in a query string and `open` it.
- `search` sends Enter to a search box. With an enclosing form it must be a GET form with no other editable field; with no form, what Enter does is up to the page's own script.
- Chromium runs with `--no-sandbox` (a non-root pod has no user namespaces); the pod is the isolation boundary.
