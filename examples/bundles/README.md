# Custom SparkLive Bundles

SparkLive supports custom Glitter bundles that select alternative model packs.

## Qwen4 Abliterated

The example `sparklive-single-box-abliterated.json` replaces the standard Qwen4 model with a locally installed abliterated variant. The other models required by the `single-box` profile remain unchanged.

### Required model pack

The custom Sparkle pack must already exist at:

```text
${SPARKLIVE_PACKS_DIR}/sprkaqwen/
```

Its `sparkle.json` identifies:

- Architecture: `sparkqwen`
- Pack name: `sprkaqwen`
- Source: `Qwen4-35B-A3B-NVFP4-Abliterated`
- Weights: `qwen4-35b-a3b.glit`

The model binaries are **not included** in this repository.

### Installing the bundle definition

Copy `examples/bundles/sparklive-single-box-abliterated.json` into the directory configured by `SPARKLIVE_PACKS_DIR` if the bundle is not already there.

In the current DGX setup, the development worktree shares the reference installation's packs directory:

```text
/workspace/sparklive/deploy/packs/
```

The bundle is already installed there, so **no additional copy is necessary**. Do not create a duplicate `deploy/packs/` directory in the development worktree.

### Starting SparkLive

For a standard deployment using the base Compose configuration:

```bash
./bin/sparklive up --bundle sparklive-single-box-abliterated.json
```

For the development environment, use its tracked startup script to preserve the development image tags, container names, ports and source mounts:

```bash
./scripts/dev/sparkstart.sh sparklive-single-box-abliterated.json
```

The `--bundle` option selects an existing bundle at startup. It does **not** install missing model packs.

### Model identification

Glitter reports the inference architecture as `sparkqwen` and may log the model family as `Qwen4-35B-A3B`. Those identifiers do not distinguish the standard and abliterated variants.

To check the bundle selected by the development container:

```bash
docker inspect sparklive-glitter-dev \
  --format '{{json .Config.Cmd}}'
```

The command should reference:

```text
/packs/sparklive-single-box-abliterated.json
```

That bundle selects the uniquely named `sprkaqwen` pack. This confirms the requested bundle, not an independent measurement of the loaded weights.

### Notes

- The bundle definition does not contain model weights.
- Keep the `sparkqwen` architecture identifier unchanged.
- The standard SparkLive profile installer does not download this custom pack.
- The bundle and model pack must be present in the configured packs directory before startup.
