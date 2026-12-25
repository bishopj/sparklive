# SparkLive Development Environment

## 1. Overview

This development configuration supports modifying and testing SparkLive on an NVIDIA DGX Spark without altering the reference installation.

Two Git worktrees share a repository:

| Directory | Purpose |
|---|---|
| `/workspace/sparklive` | Reference installation |
| `/workspace/sparklive-next` | Active development worktree |

The reference installation tracks the stable branch of the user's fork. Development takes place on feature branches.

Both installations share the model-pack directory but maintain independent runtime state and generated assets.

## 2. Repository configuration

The Git remotes are:

- `origin`: `https://github.com/bishopj/sparklive.git`
- `upstream`: `https://github.com/Enntity/sparklive.git`

The development worktree was created using:

```bash
git worktree add \
  -b integration/upstream \
  /workspace/sparklive-next \
  origin/main
```

Subsequent development takes place on feature branches.

To inspect the worktrees:

```bash
git worktree list
```

## 3. Docker architecture

The development stack consists of two services:

| Service | Image | Container |
|---|---|---|
| Glitter inference engine | `sparklive-glitter:dev` | `sparklive-glitter-dev` |
| Gateway and development tools | `sparklive-gateway:dev-tools` | `sparklive-gateway-dev` |

The gateway contains Python 3.12, Git and development utilities.

The gateway application runs as root. VS Code attaches using the `developer` account (UID 1000).

## 4. Building the images

Run these commands from the development worktree on the DGX host.

Build Glitter:

```bash
docker build \
  -f deploy/Dockerfile.glitter \
  -t sparklive-glitter:dev \
  deploy
```

Build the gateway runtime:

```bash
docker build \
  -f deploy/Dockerfile.gateway \
  -t sparklive-gateway:dev \
  .
```

Build the development tools image:

```bash
docker build \
  -f scripts/dev/Dockerfile.gateway.dev \
  -t sparklive-gateway:dev-tools \
  .
```

The development tools image extends the gateway runtime image.

Changes to Python or web source files do not ordinarily require rebuilding the images because the source directories are bind-mounted.

Python application changes generally require restarting the gateway process or container.

## 5. Development configuration

Create `deploy/.env` from `deploy/.env.example`.

Configure the development environment:

```dotenv
SPARKLIVE_PACKS_DIR=/workspace/sparklive/deploy/packs
SPARKLIVE_STATE_DIR=./state
SPARKLIVE_ASSETS_DIR=./assets

SPARKLIVE_GLITTER_IMAGE=sparklive-glitter:dev
SPARKLIVE_GATEWAY_IMAGE=sparklive-gateway:dev-tools

SPARKLIVE_PORT=8890
SPARKLIVE_ENGINE_PORT=8891
SPARKLIVE_HTTPS_PORT=8892

SPARKLIVE_BUNDLE=sparklive-single-box.json
```

The model packs are shared with the reference installation. Avatar state and generated assets remain separate.

Do not run the model-pack installer from development without considering its effect on the shared model directory.

For the tracked Compose override, also supply `SPARKLIVE_DEV_ROOT` and `SPARKLIVE_GIT_ROOT` as described in the startup scripts. Those scripts derive the values from the worktree layout.

## 6. Starting and stopping development

Start:

```bash
./scripts/dev/sparkstart.sh
```

Stop:

```bash
./scripts/dev/sparkstop.sh
```

These scripts derive the development repository and shared Git metadata locations automatically.

They use the Compose project name:

```text
sparklive-dev
```

The reference installation uses separate scripts and container names.

## 7. Network endpoints

| Service | Port |
|---|---:|
| Development HTTP gateway | 8890 |
| Development Glitter API | 8891 |
| Development HTTPS gateway | 8892 |

The HTTPS gateway generates a self-signed certificate in the development state directory.

The development browser was successfully accessed using:

```text
https://192.168.1.205:8892
```

The browser may require accepting a certificate warning.

## 8. VS Code development

Connect to the DGX host using VS Code Remote SSH.

Select **Dev Containers: Attach to Running Container** and choose:

```text
sparklive-gateway-dev
```

Open:

```text
/workspace/sparklive-next
```

Configure the attached container:

```json
{
  "remoteUser": "developer",
  "workspaceFolder": "/workspace/sparklive-next"
}
```

Reload the VS Code window.

Verify:

```bash
id
git status -sb
```

The user should be UID 1000 (`developer`).

The complete development worktree is mounted read-write. Git metadata is also available inside the container.

## 9. Importing avatars

The development environment has independent avatar state.

To import an avatar from the reference installation:

```bash
./scripts/dev/import-avatar.sh alice
```

The script copies:

- Avatar source files and manifest.
- Voice and motion banks.
- Dynamic gesture caches.
- The corresponding mind configuration.

It preserves alphabetical ordering in `minds.json` and does not overwrite an existing mind entry.

SparkLive has been observed to recognise imported avatars without restarting its containers.

## 10. Git workflow

Development occurs on feature branches.

The current branch structure includes:

- `main`: Stable baseline.
- `integration/upstream`: Upstream integration.
- `feature/dev-infrastructure`: Development infrastructure.
- `feature/qwen4-abliterated`: Custom model integration.
- `feature/ui-enhancements`: UI enhancement planning and development.

GitHub Copilot may create local commits.

Pushing branches and merging into `main` remain deliberate, user-controlled operations.

## 11. Recovery

The original SparkLive 0.4.2 source is preserved by:

```text
backup/sparklive-0.4.2
```

A separate filesystem backup preserves the reference installation's model packs, assets, state and configuration.

Git restores tracked source code, but does not automatically restore ignored deployment assets.

## 12. Known limitations and future improvements

- Development UID/GID values are currently fixed at 1000.
- Playwright browser automation has not yet been installed.
- The development HTTPS certificate has exhibited hostname-specific browser validation behaviour.
- Custom Qwen4 Abliterated bundle selection remains a planned feature.
- Development and reference model packs share writable storage.
- Runtime and development Python dependencies should be tracked separately as development progresses.
