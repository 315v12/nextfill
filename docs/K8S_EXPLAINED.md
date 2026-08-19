# Understanding the Kubernetes config

Written to be *studied*, not skimmed. If you can explain everything in this
file, you can defend this project in an SRE interview.

---

## 1. The one mental model everything else hangs off

**Kubernetes is a set of control loops reconciling desired state against actual
state.** That is the whole thing. Everything below is a consequence.

You never tell Kubernetes to *do* something. You declare what should be true,
and controllers continuously work to make reality match:

```
    You write:  "I want 1 pod running image nextfill:latest"
                              │
                              ▼
    Deployment controller: observes 0 pods → creates a ReplicaSet
    ReplicaSet controller: observes 0 pods, wants 1 → creates a Pod
    Scheduler:             observes unassigned Pod → binds it to a node
    Kubelet (on node):     observes assigned Pod → pulls image, starts container
                              │
                              ▼
    Pod dies at 3am → ReplicaSet observes 0 ≠ 1 → creates another. No human.
```

**Say this in an interview:** "Kubernetes is declarative and level-triggered.
I declare desired state, controllers reconcile continuously. That's why a pod
crash self-heals without anyone paging me, and it's also why `kubectl apply` is
idempotent — I'm not issuing a command, I'm updating a record of intent."

The practical consequence for debugging: **when something is wrong, ask which
controller is failing to reconcile, and why.** That question leads you straight
to `kubectl describe`, where controllers write their complaints.

---

## 2. The object graph

```
  Namespace: nextfill                    ← a naming/RBAC boundary, nothing more
      │
      ├── ConfigMap: nextfill-config     ← non-secret env vars
      ├── Secret: nextfill-portal        ← credentials (base64, NOT encrypted)
      │
      ├── Deployment: nextfill           ← declares "1 pod like this"
      │       └── owns → ReplicaSet      ← maintains the count
      │               └── owns → Pod     ← the actual running container
      │                                     labels: app=nextfill
      │
      ├── Service: nextfill              ← stable IP+DNS, finds pods BY LABEL
      │       selector: app=nextfill  ──────────┘
      │
      ├── ServiceMonitor: nextfill       ← CRD: tells Prometheus to scrape ^
      └── PrometheusRule: nextfill-rules ← CRD: alert + recording rules
```

Two things to notice, because both are interview material:

**The ownership chain is Deployment → ReplicaSet → Pod.** You do not create
pods. When you change the image, the Deployment creates a *new* ReplicaSet and
scales the old one down. That is what makes `kubectl rollout undo` possible —
the old ReplicaSet is still there at zero replicas, holding the previous spec.

```bash
kubectl -n nextfill get rs        # see old and new ReplicaSets
kubectl -n nextfill rollout history deployment/nextfill
```

**Labels are the only glue.** The Service does not know the Deployment exists.
It matches pods whose labels satisfy its selector. That indirection is powerful
— it's how blue/green and canary work — and it is the #1 source of silent
breakage, because a typo'd label produces no error, just a Service with zero
endpoints.

---

## 3. File by file

### `namespace.yaml`

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: nextfill
```

A namespace is a scope for names, plus an attachment point for RBAC, quotas,
and NetworkPolicies. It is **not** a security boundary by itself — pods in
different namespaces can reach each other over the network unless a
NetworkPolicy says otherwise.

> **Asked in interviews:** "Do namespaces isolate workloads?"
> **Answer:** "They isolate *names* and give you a scope for policy. Actual
> isolation needs NetworkPolicies for traffic and RBAC for API access.
> Assuming a namespace is a firewall is a common mistake."

### `configmap.yaml` and the Secret

```yaml
envFrom:
  - configMapRef:
      name: nextfill-config
  - secretRef:
      name: nextfill-portal
      optional: true
```

`envFrom` injects **every key** as an environment variable. The alternative,
`env` with `valueFrom`, injects one at a time — more verbose, but explicit
about what the app consumes.

`optional: true` matters: without it, the pod refuses to start when the secret
is absent. With it, the demo provider runs with no credentials at all.

> **Asked in interviews:** "Are Kubernetes Secrets encrypted?"
> **Answer:** "No — by default they're base64-encoded in etcd, which is
> encoding, not encryption. Anyone with API read access to the namespace or
> access to etcd can read them. Real options are encryption-at-rest with a KMS
> provider, or an external store like AWS Secrets Manager or Vault via the
> External Secrets Operator. I documented this as a known gap rather than
> pretending base64 was security."

That last sentence is worth a lot. Knowing the limitation beats not knowing it.

**Important gotcha:** env vars are injected **at pod start**. Editing a
ConfigMap does *not* update a running pod. You must restart:

```bash
kubectl -n nextfill rollout restart deployment/nextfill
```

(Mounted-as-volume ConfigMaps *do* update in place, but with a delay, and your
app has to re-read the file.)

### `deployment.yaml` — the important one

**Labels and selector:**

```yaml
spec:
  selector:
    matchLabels:
      app: nextfill        # which pods this Deployment owns
  template:
    metadata:
      labels:
        app: nextfill      # labels stamped on created pods — MUST match above
```

If these disagree, the API rejects it. `selector` is also **immutable** after
creation — you must delete and recreate the Deployment to change it.

**Probes — the classic interview question:**

```yaml
livenessProbe:              # failing → kubelet KILLS and restarts the container
  httpGet: {path: /healthz, port: http}
readinessProbe:             # failing → pod REMOVED from Service endpoints
  httpGet: {path: /readyz, port: http}
```

| | Liveness | Readiness |
|---|---|---|
| Question | "Is this process wedged?" | "Can it serve traffic right now?" |
| On failure | Restart container | Stop sending traffic; keep running |
| Should it check dependencies? | **No** | Yes |

**Why liveness must not check dependencies:** if `/healthz` returned 503 when
the portal was down, every pod would restart in a loop during a portal outage —
turning someone else's outage into your outage. So in NextFill, `/healthz` is
always 200 if the process is alive, and `/readyz` returns 503 until a good
scrape lands.

> **Say this:** "I deliberately split them. Liveness is process-local so an
> upstream outage can't cause a restart storm. Readiness reflects whether we've
> got trustworthy data yet — on a fresh pod it's 503 until the first successful
> poll, so nothing scrapes a pod that would report empty metrics."

**Resources — the second classic question:**

```yaml
resources:
  requests: {memory: "96Mi", cpu: "50m"}    # scheduling
  limits:   {memory: "256Mi", cpu: "300m"}  # enforcement
```

- **requests** = what the scheduler reserves. Determines *which node* the pod
  lands on. Never enforced at runtime.
- **limits** = the ceiling. CPU over limit is **throttled** (slow). Memory over
  limit is **OOMKilled** (dead).
- `50m` = 50 millicores = 5% of one core.

> **Asked:** "What happens if a container exceeds its memory limit?"
> **Answer:** "It's OOMKilled — the kernel kills it and the kubelet restarts
> it, showing `OOMKilled` in the last state. CPU behaves differently: it's
> throttled via cgroup quota, not killed. So memory limits are a correctness
> question and CPU limits are a latency question."

**QoS class** falls out of this: requests == limits gives `Guaranteed`,
requests < limits gives `Burstable` (ours), neither gives `BestEffort`. Under
node memory pressure, BestEffort is evicted first, Guaranteed last.

**securityContext:**

```yaml
securityContext:
  runAsNonRoot: true
  runAsUser: 10001
containers:
  - securityContext:
      allowPrivilegeEscalation: false
      readOnlyRootFilesystem: true
      capabilities: {drop: ["ALL"]}
```

Defense in depth: if the app is compromised, the attacker is a non-root user in
a container that cannot write to its own filesystem or escalate privileges.

This is why `/tmp` is an `emptyDir` volume — with a read-only root filesystem,
Python cannot write anywhere, so `/tmp` has to be mounted explicitly. **That
causal chain is a good thing to be able to explain**, because it shows you hit
the consequence and understood it rather than copying a snippet.

**Strategy:**

```yaml
strategy:
  type: Recreate     # kill the old pod BEFORE starting the new one
```

Default is `RollingUpdate` (new pod up before old comes down — zero downtime).
We chose `Recreate` deliberately: the poller runs in-process, so two pods would
mean two concurrent logins to the ATM portal. A few seconds of gap is budgeted
in the SLO; two sessions fighting over a portal login is not acceptable.

> **Say this:** "I used Recreate over RollingUpdate because the workload is a
> singleton — concurrent replicas would double-login to a third-party portal.
> I traded a few seconds of monitoring downtime for correctness, and documented
> it in an ADR with the migration path if it ever needs to scale."

### `service.yaml`

```yaml
spec:
  selector:
    app: nextfill      # matches POD labels — not the Deployment
  ports:
    - port: 80         # what clients call
      targetPort: 8080 # what the container listens on
```

A Service gives you a **stable virtual IP and DNS name** in front of pods whose
IPs change on every restart. DNS name inside the cluster:

```
nextfill.nextfill.svc.cluster.local
└─service─┘ └─ns──┘
```

No `type:` means `ClusterIP` — reachable inside the cluster only. Deliberate:
this exposes ATM cash data and should never be internet-facing.

**How it actually works:** the endpoints controller watches for pods matching
the selector and maintains an EndpointSlice. kube-proxy programs iptables (or
IPVS) rules on every node to DNAT the virtual IP to a real pod IP.

**The single most useful debugging command in Kubernetes:**

```bash
kubectl -n nextfill get endpoints nextfill
```

If that shows `<none>`, your Service selector doesn't match any ready pod. That
covers a large fraction of "my service isn't working" cases, and it fails
*silently* — no error anywhere, just no traffic.

### `servicemonitor.yaml` and `prometheus-rules.yaml`

These are **Custom Resource Definitions** — `kind`s that don't exist in vanilla
Kubernetes. The Prometheus Operator installs them and watches for them.

```yaml
metadata:
  labels:
    release: prometheus     # ← the operator's ruleSelector must match this
```

**This is the failure that will cost you an hour.** If the label doesn't match
what your Prometheus instance selects on, the resource is simply ignored. No
error, no event, no log line. Your alerts just silently don't exist.

```bash
kubectl -n monitoring get prometheus -o jsonpath='{.items[0].spec.ruleSelector}'
kubectl -n monitoring get prometheus -o jsonpath='{.items[0].spec.serviceMonitorSelector}'
```

> **Say this:** "CRDs extend the API — the Prometheus Operator watches
> ServiceMonitor and PrometheusRule objects and rewrites Prometheus's config.
> The gotcha is that selection is label-based and a mismatch fails silently, so
> I verify with `/rules` and `/targets` in the Prometheus UI rather than
> assuming `kubectl apply` succeeding means it worked."

---

## 4. Trace a request end to end

Be able to narrate this. It demonstrates you understand the system rather than
the YAML.

**Prometheus scraping NextFill:**

1. Operator sees the ServiceMonitor, generates a scrape config for Prometheus.
2. Prometheus resolves the Service's EndpointSlice → a list of pod IPs.
3. It GETs `http://<pod-ip>:8080/metrics` every 60s.
4. Only **ready** pods appear in endpoints — a pod failing readiness is not
   scraped, which is why `/readyz` returns 503 before the first good poll.
5. Metrics land in the TSDB. Rules evaluate every 30s.
6. A rule true for its `for:` duration → alert fires → Alertmanager.

**Your own traffic via port-forward:**

```bash
kubectl -n nextfill port-forward svc/nextfill 8080:80
```

kubectl opens a tunnel through the API server to a pod behind the Service.
`8080:80` is local:service. Note this **bypasses kube-proxy** — if port-forward
works but Service traffic doesn't, your problem is the Service or its
endpoints, not the app. That's a genuinely useful bisect.

---

## 5. Troubleshooting: the ladder

Always in this order. Each step narrows the search.

```bash
# 1. What is the state?
kubectl -n nextfill get pods

# 2. WHY is it that state?  ← Events at the bottom are the payload
kubectl -n nextfill describe pod -l app=nextfill

# 3. What did the app say?
kubectl -n nextfill logs -l app=nextfill --tail=100
kubectl -n nextfill logs -l app=nextfill --previous    # the crashed container

# 4. Is it reachable?
kubectl -n nextfill get endpoints nextfill
kubectl -n nextfill port-forward svc/nextfill 8080:80

# 5. Get inside
kubectl -n nextfill exec -it deploy/nextfill -- sh
```

**`describe` before `logs`.** If a pod never started, there are no logs, and the
answer is in Events — scheduling failures, image pull errors, and mount failures
all appear there and nowhere else. Reaching for logs first is the most common
novice pattern, and reversing it is a small thing that reads as experience.

### Failure states

| `get pods` shows | Meaning | First command | Usual cause |
|---|---|---|---|
| `Pending` | Not scheduled | `describe pod` | No node has capacity for requests; unschedulable taints |
| `ContainerCreating` (stuck) | Kubelet can't start it | `describe pod` | Missing ConfigMap/Secret, volume won't mount |
| `ImagePullBackOff` | Can't fetch image | `describe pod` | Wrong tag, private registry, no imagePullSecret |
| `CrashLoopBackOff` | Starts then exits repeatedly | `logs --previous` | App config error; the backoff is exponential up to 5 min |
| `Running` but `0/1 READY` | Readiness failing | `logs`, curl `/readyz` | Dependency unavailable — **the pod is fine, its dependency isn't** |
| `OOMKilled` in describe | Exceeded memory limit | `describe pod` | Limit too low, or a leak |
| `Completed` | Container exited 0 | — | Your command isn't a long-running process |
| `Terminating` (stuck) | Won't die | `describe`, then `--force` | Finalizer, or the app ignores SIGTERM |

**The distinction worth internalizing:** `CrashLoopBackOff` means the app is
broken. `Running but not Ready` means the app is fine and something it depends
on is not. Those get diagnosed in opposite directions, and mixing them up sends
you down the wrong path for twenty minutes.

### NextFill-specific troubleshooting

| Symptom | Diagnosis |
|---|---|
| Pod ready but Grafana empty | `get endpoints`; check Prometheus `/targets` |
| Target DOWN in Prometheus | NetworkPolicy, wrong port name, or app not listening on 0.0.0.0 |
| Alerts missing from `/rules` | `release:` label mismatch — the silent one |
| `readyz` 503 forever | Read `last_error` in the response body; it's the provider |
| Metrics present, all zero | Scrape succeeded but parsed nothing — check provider logs |

---

## 6. Interview questions you should be able to answer cold

**"Walk me through what happens when you run `kubectl apply -f deployment.yaml`."**

kubectl POSTs the manifest to the API server. It authenticates, authorizes via
RBAC, runs admission controllers, validates, and persists to etcd. The
Deployment controller notices a Deployment with no matching ReplicaSet and
creates one. The ReplicaSet controller sees 0 pods against a desired 1 and
creates a Pod object. The scheduler sees an unbound pod, filters nodes by
resource requests and constraints, scores them, and binds it. The kubelet on
that node sees a pod bound to it, pulls the image, and starts the container.
The kubelet then reports status back, and probes begin.

**"A pod is CrashLoopBackOff. Walk me through it."**

`describe` first for Events and the last state — was it OOMKilled, or did it
exit non-zero? Then `logs --previous`, because the current container may not
have gotten far enough to log. Exit code narrows it: 137 is SIGKILL (usually
OOM or a failed liveness probe), 1 is an application error. If logs are empty,
the process is dying before logging — usually bad config or a missing env var,
so I'd check whether the referenced ConfigMap and Secret exist.

**"How do you expose a service to the internet?"**

ClusterIP is internal-only. NodePort opens a high port on every node. LoadBalancer
provisions a cloud LB. Ingress is an L7 router that terminates TLS and routes by
host/path to multiple Services, which is what you'd normally use for HTTP. For
this project I deliberately did none of it — the dashboard is reachable over an
SSH tunnel, because it displays ATM cash levels.

**"Why one replica? That's not highly available."**

Correct, and deliberate. The poller is stateful in-process — two replicas means
two concurrent logins to a third-party portal and two divergent metric
registries. And the failure mode is mild: monitoring downtime delays observation
without affecting any ATM. I wrote it up in an ADR with the migration path:
extract the poller into a CronJob, then the read path scales freely. I'd rather
ship a documented singleton than an undocumented race condition.

**"What would you do differently at scale?"**

Poller into a CronJob writing to shared state; Prometheus to Amazon Managed
Prometheus or Thanos for retention and HA; secrets to Secrets Manager via the
External Secrets Operator instead of base64 in etcd; HPA on the read path once
it's stateless; PodDisruptionBudget and multi-AZ once there's more than one
node. I listed the known gaps in the Well-Architected doc rather than waiting to
be asked.

---

## 7. How to talk about this honestly

The strongest version of this project in an interview is **not** "I run ATM
monitoring infrastructure in production." It's:

> "I run a small ATM route, and I got tired of not knowing which machines
> needed cash. So I built a monitoring platform for it — Prometheus exporter,
> alert rules, K3s, Terraform. The interesting problem wasn't the scraping, it
> was that a broken scraper and a fully-stocked route look identical on a
> dashboard. So the whole design is organized around making silence loud:
> validation that turns an empty result into an exception, freshness as the
> primary SLI instead of uptime, and readiness that fails until there's
> trustworthy data."

That's a better answer than a feature list, because it shows you found the
non-obvious failure mode. Then when they push — and they will — you have SLOs,
runbooks, ADRs, and a known-gaps list to push back with.

**Do not claim scale, uptime, or team usage you don't have.** A good interviewer
finds the edge of your knowledge in about two questions, and the *only* bad
outcome is being caught overstating. "One node, one operator, and here's exactly
what would break at 100x" is a strong answer. Saying "production-grade" about a
single-replica deployment is not.

**Know your own gaps before they ask.** Read
[WELL-ARCHITECTED.md](WELL-ARCHITECTED.md) — no automated rollback, no image
scanning, no HA, no load testing, no billing alarm. Volunteering those makes
every other claim more credible.

---

## 8. Describing how you built it

### Lead with what's already yours

Terraform and AWS are your day job. That's not the project's novelty, it's your
**baseline** — say so, and it changes how everything after it lands:

> "I use Terraform and AWS at work, so the IaC and the cloud side were familiar.
> What was new for me was Kubernetes and the observability stack — Prometheus,
> alert rules, SLOs. I built this to get real reps on that."

Being precise about which parts were new *raises* your credibility. Claiming
everything was new undersells your actual experience; claiming nothing was new
gets caught the moment they ask a follow-up.

### The build sequence is the story

Tell it in the order it happened:

1. **Manual Kubernetes first.** Hand-wrote the manifests, applied them, broke
   them, fixed them. Learned what a Service actually does by watching one route
   to nothing because of a label typo.
2. **Then Terraform + AWS.** Once it worked, codified the infrastructure so it
   was reproducible rather than a snowflake I'd built by hand.
3. **Then the operational layer.** SLOs, runbooks, alert unit tests — because a
   monitoring system nobody can operate is just a dashboard.

> "I deliberately did it manually first. If I'd started with Terraform I'd have
> had working infrastructure I didn't understand. Doing it by hand meant that
> when I codified it, I knew what every resource was for and why it was there."

That answer is strong because it shows a *choice about how to learn*, not just
a result.

### On using AI

**Disclose it, briefly and without apology.** In 2026 every engineer uses AI
tooling; pretending otherwise is the risk, not the use itself. The wrong move
is hiding it and then failing to explain something you shipped.

> "I used AI as a pair — mostly for boilerplate and to move faster on the parts
> I already understood. The design decisions are mine and I can defend all of
> them. Where I couldn't explain something it generated, I either learned it or
> rewrote it."

Then make that true. **The bar in an interview is not who typed the YAML — it
is whether you can defend the decisions.** Nobody asks "did you write this line
by hand." They ask "why one replica," "why Recreate over RollingUpdate," "what
happens when this pod OOMs." Those are answerable regardless of how the file got
written — *if* you actually understand it.

**What separates good AI-assisted work from bad:** the good version has choices
in it. Yours does — `Recreate` over `RollingUpdate` because the poller is a
singleton; K3s over EKS because $73/month of idle control plane wasn't
justified; no database because Prometheus already stores time series; fail-loud
validation because a broken scraper and a full route look identical otherwise.
Those are the four ADRs. **Read them before any interview.** They are the
answers to the questions you'll actually be asked.

### What to say if asked directly

> **"How much of this did AI write?"**
>
> "A lot of the boilerplate. I directed the architecture and made the tradeoff
> calls, and I documented the reasoning in ADRs. Happy to walk through any of
> them — for example, I went with a single replica and Recreate strategy, which
> is technically not HA, and there's a specific reason: the poller holds an
> authenticated session to a third-party portal, so two replicas would mean two
> concurrent logins fighting each other. I wrote up the migration path for when
> that stops being acceptable."

That answer ends with you demonstrating depth, which is the point. The question
about AI is rarely the real question — they're checking whether there's
substance underneath.

### The one thing that will sink you

Shipping something you can't explain. If an interviewer asks about a manifest
line and you say "that's just what you do," the conversation is over — not
because you used AI, but because you shipped something you didn't understand.

**Before any interview, go through the repo and find anything you can't explain
in your own words. Then either learn it or delete it.** A smaller project you
fully understand beats a larger one you don't, every time.
