# ssc-demo platform — GitOps install

Everything the supply-chain demo needs, other than Artifactory, is a Validated
Pattern. `./pattern.sh make install` installs OpenShift GitOps, Vault and
External Secrets, then Argo CD syncs the clustergroup in
`variants/ssc/values-ssc.yaml`.

| Component | Chart | What it gives the demo |
|---|---|---|
| OpenShift Pipelines operator | clustergroup subscription | the Tekton CRDs |
| `charts/pipelines` | this repo | cluster-defaults Job and the `tpa-secret` ExternalSecret |
| `pipelines/` (repo root) | kustomize | the demo's Tasks, Pipelines, issue-comment Triggers and `ai-agent-config` |
| `charts/keycloak` | vendored from `redhat-ads-tech/ocp-app-platform-demo-helm` v1.4.2 | the `backstage` realm; `tpa-cli` / `tpa-frontend` / `trusted-artifact-signer` clients |
| `charts/gitlab` | vendored from the same, heavily reworked | the application repository, the CVE issue board, the `/remediate` webhook, and the pipeline's SCM credential |
| `charts/quay` | vendored from the same, plus the robot-account wiring | the registry application images are published to, and the `quay-push` credential the pipelines push with |
| `charts/rhtas` | vendored from the same | Fulcio / Rekor / CTlog / TSA / TUF for keyless signing |
| `charts/tpa-prerequisites` | vendored from the same | RHTPA's Postgres, OIDC secret and S3 bucket |
| `charts/rhtpa` | RHTPA operator (`TrustedProfileAnalyzer`, `rhtpa.io/v1`), channel `stable-v3` | SBOM ingest, vulnerability analysis, backport/fix-version lookup |
| `artifactory/` | `https://charts.jfrog.io`, chart `artifactory-oss` | the Maven mirror. **Separate install — see `artifactory/INSTALL.md`.** |

Artifactory stays out of the pattern: it has its own runbook, its own secrets
and its own `oc apply` ordering.

## The Tekton layer

The operator is a clustergroup Subscription. The demo's own Tekton resources
are kustomize directories at the repo root — the same files
`pipelines/README.md` documents, not a copy. Four Applications, one per
directory:

| Application | Source | Wave |
|---|---|---|
| `tekton-tasks` | `pipelines/tasks/` | 3 |
| `tekton-config` | `pipelines/config/` — agent skills and `ai-agent-config` | 3 |
| `tekton-pipelines` | `pipelines/pipelines/` — the agentic pipelines, `ci-build-publish` and the gitops promotions | 4 |
| `tekton-triggers` | `pipelines/triggers/` — EventListener, bindings, templates, RBAC, Route | 5 |

**`pipelineNamespace` is fixed at `tssc-app-ci`.**
`pipelines/triggers/agentic-issue-triggers.yaml` hardcodes that namespace as
the `ClusterRoleBinding` subject. A kustomize Application cannot template it,
so changing the namespace in `variants/ssc/values-ssc.yaml` without editing
that file installs an EventListener that cannot reach the `cel` and `gitlab`
ClusterInterceptors.

**Two secrets stay out of git.** `ai-agent-secret` and `maven-settings` are
created by hand (steps 5 and 6 below). `tpa-secret` is an ExternalSecret in
`charts/pipelines`, filled from Vault. `scm-auth-secret`,
`scm-auth-gitops-secret` and `gitlab-webhook-secret` are minted by the GitLab
seeding job. `pipelines/secrets/*.example.yaml` is not part of any kustomization.

## Where this came from

The reference cluster this reproduces is not built from this repository. Its
platform comes from `redhat-ads-tech/ocp-app-platform-demo-helm` at tag
`v1.4.2` — a Red Hat workshop environment that also ships Developer Hub, Vault,
DevSpaces, Quay and an orchestrator. The charts here are that upstream with
everything ssc-demo does not use removed, the per-cluster values collapsed onto
a single `deployer.domain`, and three things added that the reference cluster
still had wired by hand:

* the GitLab group, imported application and gitops repositories, and the CVE
  labels,
* the issue-comment webhook that drives `agentic-cve-remediation`,
* the GitLab project access tokens the pipelines push and open MRs with,
  written straight into the pipeline namespace as `scm-auth-secret`
  (application repository) and `scm-auth-gitops-secret` (gitops repository).

Per-component deviations are documented at the top of each chart's
`values.yaml`.

## Prerequisites

* `oc` logged in as cluster-admin, and `podman` on the workstation
  (`pattern.sh` runs the install inside the Validated Patterns utility
  container).
* The branch you are installing is pushed. Argo CD reads origin, not your
  working copy.
* A default RWO StorageClass. The install provisions PVCs for GitLab (10Gi),
  its Postgres and Redis, Keycloak's Postgres (5Gi) and RHTPA's Postgres
  (20Gi).
* **OpenShift Data Foundation.** Two components want NooBaa buckets: RHTPA's
  default S3 storage, and Quay's managed object storage. See *Storage* below
  for RHTPA's alternative; Quay has none short of turning it off.
* Egress to `charts.validatedpatterns.io`, `charts.openshift.io`,
  `registry.redhat.io`, `quay.io`, `github.com` (the GitLab import and two of
  RHTPA's importers clone from there) and `redhat.com` (the CSAF importer).

## Install

> **Standing a cluster up from nothing?** Use **[`RUNBOOK.md`](RUNBOOK.md)**
> instead. It is the same install with Artifactory, the AI-backend choice, the
> RHTPA demo data and a smoke test folded into one ordered sequence. The steps
> below are the platform-only subset, kept here because the rest of this file
> explains them.

### 1. Secrets

Copy the template. Blank fields are generated into Vault on install. The copy
stays outside the repo (`values-secret*` is gitignored; the template is not).

```sh
cp values-secret.yaml.template ~/values-secret-ssc-demo.yaml
chmod 600 ~/values-secret-ssc-demo.yaml
```

That file holds the Keycloak database password, the GitLab root password, the
RHTPA database password, the Quay admin password, and the `tpa-cli` client
secret. The cluster apps domain is discovered at install time and injected as
`global.localClusterDomain`; nothing in the secret file sets it.

### 2. Install the pattern

```sh
./pattern.sh make install
./pattern.sh make display-secrets-info
```

`display-secrets-info` prints the generated passwords. GitLab's root password
is `gitlab` / `root-password`. Quay's `quayadmin` password is `quay` /
`admin-password`.

The waves then run themselves: Vault, External Secrets and the pipelines
operator (0) → Tekton tasks + config (3) → Tekton pipelines and the Keycloak
operator (4) → keycloak + Tekton triggers (5) → gitlab and the Quay and RHTAS
operators (8) → quay + rhtas + tpa-prerequisites (10) → rhtpa (15) → the
example application's dev/qa/prod Applications (16). A wave does not start
until the previous one is Healthy, so an Application stuck in Progressing
blocks everything after it.

The dev/qa/prod Applications sit ImagePullBackOff until the first build
publishes an image. They are annotated `ignore-healthcheck`, so that does not
block the pattern.

```sh
oc -n openshift-gitops get applications -l validatedpatterns.io/pattern=ssc-demo
```

Expect 20–30 minutes for the operators and GitLab, then hours for RHTPA's
first full ingest of the CVE, OSV and CSAF feeds.

### 3. Check what the seeding jobs wrote

Two Applications write credentials into the pipeline namespace for you.
`tpa-secret` is written by the pipelines chart. What is left to create by
hand is `ai-agent-secret` and `maven-settings`.

```sh
oc -n gitlab        get job initialize-gitlab
oc -n quay-registry get job quay-noobaa quay-config
oc -n tssc-app-ci   get secret scm-auth-secret scm-auth-gitops-secret gitlab-webhook-secret quay-push
oc -n tssc-app-ci   get sa pipeline -o jsonpath='{.secrets[*].name}{"\n"}'
```

`scm-auth-secret` holds a GitLab **project** access token scoped to the one
application repository, not the root PAT. `scm-auth-gitops-secret` holds a
second one scoped to the gitops repository: a GitLab project-bot user is a
member of exactly one project and cannot be added to another, so the gitops
repo (which `gitops-cd-dev` pushes promotion branches to) needs its own token.
If either Secret already exists and holds a real token, the Job leaves it
alone — so re-running the seeding does not invalidate a credential a pipeline
is mid-run with. The seeding also imports the gitops repository itself and
retargets its chart's `image.repository` at this cluster's Quay (workshop
clusters get a new domain on every rebuild, and the promotion pipeline only
ever rewrites `image.tag`).

`quay-push` holds the `tssc+remediation` robot account's token, and the last
command should list it on the `pipeline` ServiceAccount. That link is what lets
a PipelineRun set `output-image` and have `buildah-rhtap` push without naming a
credential. Images land at
`quay.<domain>/tssc/<component>:<revision>`; sign in to the console at
`https://quay.<domain>` as `quayadmin` with the `quay` / `admin-password`
value from `./pattern.sh make display-secrets-info`.

### 5. Confirm `tpa-secret`

`charts/pipelines` writes `tpa-secret` in `tssc-app-ci` from Vault
(`secret/data/global/tpa-cli`, field `client-secret`). The same value is
written into `oidc-tpa-cli` for RHTPA. A Job in the Keycloak chart copies it
onto the `tpa-cli` client, because the realm import fills an empty client
secret with a random value and Argo is told to ignore that field.

```sh
oc -n tssc-app-ci get secret tpa-secret
```

A wrong `oidc_client_secret` is invisible until a build reaches the upload
step and the token request comes back 401.

### 6. Create the AI backend credential

`ai-agent-config` (the provider/model switch) is synced by
`ssc-tekton-config`; the key it authenticates with is not.

```sh
oc -n tssc-app-ci create secret generic ai-agent-secret \
  --from-literal=ANTHROPIC_API_KEY='<your key>'
```

Use the key your `AI_PROVIDER` needs — see *Swapping the AI backend* in
`pipelines/README.md` if you are not on the default `anthropic`.

### 7. Create the Maven settings Secret

Every build resolves through the Artifactory `maven` virtual repo, and
Artifactory OSS has anonymous access off, so `settings.xml` carries a
credential and this must be a Secret rather than a ConfigMap. Point the mirror
at the in-cluster Service, not the Route:

```sh
oc -n tssc-app-ci create secret generic maven-settings \
  --from-file=settings.xml=./settings.xml
```

See `pipelines/secrets/maven-settings-secret.example.yaml`. Create it before
the first run: a secret-backed workspace whose Secret is missing leaves the
pod in `PodInitializing` indefinitely — it never errors, it just hangs.

### 8. Verify the Tekton layer

```sh
oc -n tssc-app-ci get tasks | wc -l           # 23 + header
oc -n tssc-app-ci get pipelines               # 4 agentic + maven-build-ci
oc -n tssc-app-ci get eventlistener agentic-issue-commands   # ADDRESS populated
oc get clusterinterceptors                    # at least: cel, gitlab
```

The webhook itself needs nothing further: the GitLab seeding job registered it
against the Route this layer creates, using the token in
`gitlab-webhook-secret`. Comment `/remediate` on a CVE issue to exercise it.

## Storage

RHTPA stores SBOMs and advisory documents in object storage, and the reference
cluster uses ODF: the prerequisites chart creates an `ObjectBucketClaim`
against `openshift-storage.noobaa.io`, and RHTPA reads the resulting Secret.
That is the default here.

Quay wants a NooBaa bucket too, raised by its operator from the managed
`objectstorage` component. Unlike RHTPA it has no filesystem fallback worth
having, so on a cluster without ODF disable
the `quay` subscription and the `quay` application in
`variants/ssc/values-ssc.yaml`, plus an `output-image` on some other registry.
Quay's Application also ships a pre-flight Job that raises the default
BackingStore's memory from ODF's 256Mi to 1Gi — below ~400Mi the agent pod is
rejected and no bucket is ever provisioned. See `charts/quay/README.md`.

Without ODF, switch to filesystem storage **in both charts at once**.
`charts/rhtpa` `trustedProfileAnalyzer.storage.type` and
`charts/tpa-prerequisites` `storage.type` must agree, because the prerequisites
chart only skips the bucket when it sees `filesystem`:

```yaml
storage:
  type: filesystem
```

Be aware of what you are accepting. Chart 1.2.6 mounts one PVC, named
`storage`, into **both** the server and the importer Deployment — and
hardcodes `accessModes: [ReadWriteOnce]` on it, with no value to override.
An RWX-capable storage class does not help: the claim still requests RWO, so
Kubernetes will only schedule the two pods together, and the second stays
Pending whenever it cannot land on the first one's node. Filesystem mode works
for a single-node-ish demo and is fragile anywhere else.

S3 is the path the reference cluster uses and the one to prefer.

## Timeouts

Two routes in this platform need HAProxy's `timeout server` raised from its
30 s default, for reasons documented where they are set:

* **RHTPA** (`charts/rhtpa/values.yaml`, `trustedProfileAnalyzer.routeTimeout`) —
  `/purl/recommend` cannot complete inside 30 s at any batch size. RHTPA's
  Route is generated from an Ingress by the ingress-to-route controller and
  carries an `ownerReference`, so annotating the Route directly is reverted;
  the annotation goes on the Ingress through the chart's
  `ingress.additionalAnnotations`.
* **GitLab** (`charts/gitlab/templates/rt-gitlab.yaml`) — the seeding job's
  repository import is a server-side clone of a GitHub repository held open on
  the API connection, and the pipeline pushes remediation branches through the
  same Route. This Route is created directly, so the annotation sits on it.

Artifactory has the same problem and solves it differently — the pipeline
talks to its in-cluster Service and skips the router entirely. See the
Artifactory note in `pipelines/README.md`.

## Things to know before you edit

* **Every Application has `selfHeal: true`.** An `oc edit` or `oc annotate`
  against a managed resource is reverted on the next reconcile. Change the
  chart.
* **The Keycloak realm re-randomises on every render.** Unset client secrets
  default to a fresh `randAlphaNum 32` and resource ids to a fresh `uuidv4`,
  so the rendered `KeycloakRealmImport` never matches the live one. The
  Application ignores differences on `.id`, `.containerId` and `.secret`;
  without that, selfHeal would rotate the secret of every client in use.
* **The GitLab and Quay seeding Jobs are `Replace=true`.** A Job's pod template
  is immutable, so editing a playbook would otherwise fail the sync with "field
  is immutable" and silently keep the old seeding. Replace is also how you
  re-seed: change the ConfigMap and sync. The corollary is that those playbooks
  re-run on every chart edit, so every API call in them has to tolerate its own
  previous success.
* **`quay-admin-token` is the only copy of a token that cannot be reissued.**
  Quay's `/api/v1/user/initialize` works exactly once, while the user table is
  empty. The seeding job stores the token it returns in that Secret; nothing
  renders it from the chart, so Argo does not track it and will not prune it.
  Delete it on a live registry and the job can no longer authenticate — it
  fails with instructions to mint a replacement in the Quay UI.
* **The Tekton Applications sync plain YAML from `pipelines/`**, so nothing
  about them is templated — editing a Task or Pipeline there changes what the
  cluster runs on the next reconcile, with no Helm values in between. The flip
  side is that `selfHeal` will revert a `oc edit task ...`, and anything that
  needs to vary per cluster (the hardcoded trigger namespace, the stale RHTAS
  defaults on `maven-build-ci-pipeline-ai.yaml`) has to be fixed in the file.
* **`charts/lightwell-repo`** is the older Nexus-based artifact repository.
  Its Application is `disabled: true` in `variants/ssc/values-ssc.yaml` —
  Artifactory replaced it — and is left in the tree only for reference.
