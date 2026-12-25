#ALLOW CUSTOM BUNDLES IN THE --profile SWITCH AT STARTUP

The startup command format is ./bin/sparklive up --profile mybundle

Where mybundle is currently one of a fixed set of bundle names.  When a new sparkle brain is added there is currently no way short of compose to use that bundle. Eg you currently have to do:

"
cd /workspace/sparklive

SPARKLIVE_BUNDLE=sparklive-single-box-abliterated.json \
docker compose -f deploy/docker-compose.yml up -d
"

Currently mybundle is looked up in a pre-populated list of bundles and becomes "sparklive-mybundle.json".

I think we should extend the CLI to accept an explicit bundle filename.

For example:

./bin/sparklive up \
    --bundle sparklive-single-box-abliterated.json

The implementation would be straightforward:

p_up.add_argument(
    "--bundle",
    default="",
    help="Explicit bundle filename, overriding --profile"
)

And in cmd_up():

bundle = args.bundle or f"{_bundle(args.profile)}.json"

This would preserve existing behaviour while allowing custom bundles.