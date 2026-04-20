# Deploy `apigw-hello` with SST

End-to-end walkthrough for a minimal HTTP API Lambda in MetaScript.
Deployed via [SST v3 (Ion)](https://sst.dev/) to `provided.al2023` on
Graviton (arm64) — cheapest + fastest cold start.

## Prerequisites

- `msc` v0.2.10+ with lambda-runtime on the path
- `bun` (SST v3 runs on bun)
- AWS credentials configured (`aws configure`, or `AWS_PROFILE=...`)
- First-time SST deploys will prompt for stage name + confirm

## 1. Build the bootstrap binary

From this directory:

```bash
mkdir -p build
msc build index.ms \
  --target=c --os=linux --cpu=arm64 \
  --release --strip \
  --output=build/bootstrap
chmod +x build/bootstrap
```

Or via the npm script:

```bash
bun run build
```

Result: standalone `build/bootstrap` executable. A plain-HTTP handler
comes in around **80 KB** (measured, stripped, release). Calling `fetch`
or `std/https` pulls mbedtls → ~4 MB.

> **Why `build/`?** SST zips the `bundle` directory as-is. Pointing
> `bundle: "."` would also zip `node_modules/` and blow past Lambda's
> 250 MB unzipped limit. Keeping the bootstrap alone in `build/` sidesteps
> that.

## 2. Install SST

One-time per checkout:

```bash
bun install
```

## 3. Deploy

### Dev stage

```bash
bun run deploy
# → bun run build && sst deploy
```

Or more directly:

```bash
bun sst deploy --stage dev
```

SST outputs the HTTP API URL:

```
✓  Complete
   Url: https://abc123xyz.execute-api.us-east-1.amazonaws.com
```

### Production stage

```bash
bun run deploy:prod
# → bun run build && sst deploy --stage production
```

Production stage has `removal: "retain"` in `sst.config.ts` — `sst
remove` on prod is a no-op guard against accidents.

## 4. Smoke test

```bash
URL=$(bun sst shell --stage dev --print | jq -r '.Url')
curl "$URL/hi"
```

Or invoke the Lambda directly via AWS CLI:

```bash
aws lambda invoke --function-name metascript-apigw-hello-Hello \
  --cli-binary-format raw-in-base64-out \
  --payload '{"version":"2.0","rawPath":"/hi","headers":{"x-test":"abc"},"body":"","isBase64Encoded":false,"requestContext":{"requestId":"r-demo","http":{"method":"GET","path":"/hi"}}}' \
  response.json
cat response.json
```

Expected response:

```json
{
  "statusCode": 200,
  "headers": { "content-type": "application/json" },
  "body": "{\"method\":\"GET\",\"path\":\"/hi\",\"requestId\":\"r-demo\"}"
}
```

## 5. Update

After code changes, re-run:

```bash
bun run deploy
```

SST diffs the stack and updates only changed resources.

## 6. Teardown

Dev stage:

```bash
bun sst remove --stage dev
```

Production retained by `removal: "retain"` — have to remove manually
via AWS console or CLI if really needed.

## Troubleshooting

| Symptom | Cause |
|--|--|
| `Runtime.InvalidEntrypoint` | `bootstrap` missing or not executable. Re-run `bun run build`. |
| `Task timed out after Xs` | Handler exceeded 10s timeout. Bump in `sst.config.ts` or optimize. |
| `504 Gateway Timeout` (APIGw) | Cold start + handler > 29s. Provision concurrency or reduce work. |
| Binary too big | Check `ls -lh bootstrap`. Plain HTTP ≈ 1 MB; calling `fetch` adds mbedtls (~4 MB). |
| `sst.config.ts` TS errors in IDE | `.sst/platform/config.d.ts` is generated on first `sst deploy`. Benign before that. |

## Benchmark (measured 2026-04-21, us-east-1, 128 MB, arm64)

Over 59 invocations with 4 cold starts (client outside us-east-1 —
numbers below are from Lambda's own CloudWatch `REPORT` lines, which
exclude client network RTT):

| Metric | Value |
|--|--|
| Cold start init | 6.05–6.94 ms (mean 6.46 ms, n=4) |
| Warm invocation p50 | 1.33 ms |
| Warm invocation p95 | 19.6 ms |
| Warm invocation max | 35.5 ms |
| Max memory used | 14 MB / 128 MB (11 %) |
| Bootstrap size | 81 KB stripped |

Cold-start init is comparable to Rust/Go Lambda (10–30 ms); warm
invocation is dominated by the POST `/response` syscall to the Runtime
API, not handler work. Occasional p95 spikes at ~20 ms likely come from
container shuffling inside AWS — would need X-Ray to confirm.

End-to-end wall clock from a high-RTT client (>800 ms RTT to us-east-1)
measured ~800 ms warm / ~1.15 s cold — that's almost entirely network.

## Files

```
.
├── index.ms           MetaScript handler source
├── sst.config.ts      SST deploy config (Function + HTTP API)
├── package.json       devDep: sst
├── build/bootstrap    built binary (gitignored, regenerated per deploy)
└── deploy.md          this file
```
