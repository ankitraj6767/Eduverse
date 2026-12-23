# Synthetic signed-out Web performance smoke

This opt-in, one-commit hosted qualification is a bounded local observation, not
a throughput benchmark, a capacity estimate, an SLO, an accessibility test or
a production release gate.

The separate workflow freezes an exact previously reviewed product tree and
literal activation parent. It retains the historical signed-out Web liveness
controls, pinned image build and official Linux/amd64 base provenance, and
uses an owned non-root packaged Next service with no host ports, network-none,
read-only root, temporary mounts, two configured CPUs, 640 MiB memory and 128
PID limit. No real school, user, provider, auth, API or database is connected.
The existing packaged health check is HEAD /; the existing exact signed-out
probe reads the homepage and private workspace before measuring.

The new probe measures only 48 body-complete GET requests to literal
`http://127.0.0.1:3000/` and `http://127.0.0.1:3000/workspace`, at sequential
phases of 1, 2 and 4 concurrent requests, exactly eight attempts per route in
each phase. There is no configurable target, redirect, cookie, payload, retry
or arbitrary request. A bounded body and exact signed-out content/cache proof
are mandatory for every successful observation. A request has a 5s abort
deadline; the measurement uses a 59s internal deadline and 60s outer process
timeout. The two unchanged preflight GETs are separate; packaged health HEADs
are startup/runtime checks, not measured workload.

For each route and concurrency phase, the report has attempts, successes,
errors, and nearest-rank p50/p95 milliseconds of successful body-complete
requests; with eight samples, p95 is simply the slowest sample. Failures are not
included in latency quantiles and any failure makes qualification unsuccessful.
The measured phase's total elapsed milliseconds and configured resource caps
are reported; a post-check requires running/healthy and not OOM-killed. These
caps and a final status are not peak resource utilization or bottleneck
measurements. No latency threshold other than safety deadlines is asserted.

The exact one-shot push must contain just the workflow, probe, mock test and
this document as additions. The test uses injected synthetic responses only;
it does not contact a service. The workflow validates the report's bounded
closed shape before emitting numeric aggregate evidence. Raw bodies, logs,
IDs of people, secrets and environment contents are not emitted. Owned
containers, qualification image tag and scratch inputs are removed by the
existing strict teardown before success. Nothing is deployed, published, or
sent to an external service. Separate source review, actual qualification and
a real deployment's authenticated, representative load policy and SLOs are
required.
