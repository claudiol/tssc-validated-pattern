# TSSC Validated Pattern

Automated remediation of application CVEs, as an RHDP field-sourced-content
deployment: analysis of a containerized Java project finds vulnerable CVEs
and recommends a fix; issue-tracker work items are opened automatically; CVEs
are remediated by an AI agent; regression tests are generated; images are
promoted through gitops to dev, qa and production.

Patched CVE packages are sourced from Red Hat Lightwell
(https://www.redhat.com/en/lightwell) and upstream (Maven Central):

| Repository | URL |
| --- | --- |
| Java Validated | https://packages.redhat.com/lightwell/public-lightwell-demo/java/validated/ |
| Java Remediated | https://packages.redhat.com/lightwell/public-lightwell-demo/java/remediated/ |
| Java OSV Advisories | https://packages.redhat.com/api/pulp-content/public-lightwell-demo/osv/java/remediated/ |

## Layout

This repository is a [Validated Pattern](https://validatedpatterns.io/).
`./pattern.sh make install` renders `variants/tssc/values-tssc.yaml` through
the clustergroup chart and commits that Application set to the cluster.
Component charts stay under `components/`; the pattern points at them.

```
pattern.sh              Validated Patterns installer
values-global.yaml      Pattern-wide settings (secret loader disabled)
variants/tssc/          The tssc clustergroup: namespaces and Applications
components/             One Helm chart per component
components/app-environments/
                        The six GitLab-hosted environment Applications
pipelines/              Tekton Tasks, Pipelines, config and triggers,
                        each with a kustomization.yaml
agent-skills/           SKILL.md playbooks the AI agent tasks load
RUNBOOK.md              What the deployer must provide, and how to verify
```

Operator Subscriptions stay inside the component charts. The pattern does
not subscribe them again.

## Install

The cluster must already have OpenShift GitOps. From a checkout of this
repo, logged in to the cluster:

```
./pattern.sh make install
```

That replaces the old `bootstrap/` Helm app-of-apps. An RHDP order form
whose GitOps path is `bootstrap` will not install this branch until that
catalog item points at the pattern instead.

## What the target cluster already provides

The install assumes the cluster ships, and installs none of:

* **OpenShift GitOps** (Argo CD in `openshift-gitops`)
* **Keycloak** — the `keycloak-clients` component provisions only the
  tpa-* roles/scopes/clients into the `backstage` realm
* **ODF object storage** — NooBaa backs Quay and RHTPA's s3 mode
* **Vault is installed by this pattern** (single-node, namespace `vault`).
  `vault-secrets` generates every credential into Vault KV v2 at
  `secret/tssc-validated-pattern/<name>`, and External Secrets reads them
  back. Nothing is committed.
* **an AI API key** for the `gpt-oss-120b-a5b` model. Pre-load Vault entry
  `ai-api-key` before the pipelines need it. The pattern does not take the
  key as a Helm value.


## Cluster shape

The demo is sized for the same cluster the RHDP order form used to request:

* Cloud Provider: CNV
* Cluster Size: Multinode
* OpenShift Worker Count: 4
* OpenShift Worker memory: 32Gi
* OpenShift Worker CPU: 16
* Model: gpt-oss-120b-a5b


## Quick Start  

1. Confirm demo installation is finished/complete by checking the ArgoCD applications:  

```
$ oc get application -A
NAMESPACE          NAME                       SYNC STATUS   HEALTH STATUS
openshift-gitops   app-environments           Synced        Healthy
openshift-gitops   artifactory                Synced        Healthy
openshift-gitops   artifactory-extras         Synced        Healthy
openshift-gitops   external-secrets           Synced        Healthy
openshift-gitops   gitlab                     Synced        Healthy
openshift-gitops   keycloak-clients           Synced        Healthy
openshift-gitops   lightwell-java-demo-dev    Synced        Healthy
openshift-gitops   lightwell-java-demo-prod   Synced        Healthy
openshift-gitops   lightwell-java-demo-qa     Synced        Healthy
openshift-gitops   ops                        Synced        Healthy
openshift-gitops   orchestrator               Synced        Healthy
openshift-gitops   pipelines                  Synced        Healthy
openshift-gitops   quay                       Synced        Healthy
openshift-gitops   rhtas                      Synced        Healthy
openshift-gitops   rhtpa-operator             Synced        Healthy
openshift-gitops   rhtpa-prerequisites        Synced        Healthy
openshift-gitops   spring-boot-example-dev    Synced        Healthy
openshift-gitops   spring-boot-example-prod   Synced        Healthy
openshift-gitops   spring-boot-example-qa     Synced        Healthy
openshift-gitops   tekton-config              Synced        Healthy
openshift-gitops   tekton-pipelines           Synced        Healthy
openshift-gitops   tekton-tasks               Synced        Healthy
openshift-gitops   tekton-triggers            Synced        Healthy
openshift-gitops   vault                      Synced        Healthy
openshift-gitops   vault-secrets              Synced        Healthy
```


2. To manually run the agentic-cve-analysis pipeline for both example applications (spring-boot-example-application and lightwell-java-demo-app). This can be done at any point to reset the demo with fresh issues (old issues must be closed before new ones will be created for the same app/CVE):

```

export CLUSTER_DOMAIN=<cluster domain>

cat > /tmp/ws.yaml <<'EOF'
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 5Gi
EOF

tkn pipeline start agentic-cve-analysis -n tssc-app-ci \
  --use-param-defaults \
  --prefix-name cve-analysis-spring-boot- \
  --pipeline-timeout 3h \
  -p component-name=spring-boot-example-application \
  -p git-url=https://gitlab-gitlab.apps.$CLUSTER_DOMAIN/development/spring-boot-example-application.git \
  -p revision=main \
  -p output-image=quay.apps.$CLUSTER_DOMAIN/tssc/spring-boot-example-application:analysis \
  -p git-host=gitlab-gitlab.apps.$CLUSTER_DOMAIN \
  -p scm-provider=gitlab \
  -p scm-secret-name=scm-auth-secret \
  -w name=workspace,volumeClaimTemplateFile=/tmp/ws.yaml \
  -w name=maven-settings,secret=maven-settings \
  -w name=git-auth,secret=scm-auth-secret

tkn pipeline start agentic-cve-analysis -n tssc-app-ci \
  --use-param-defaults \
  --prefix-name cve-analysis-lightwell- \
  --pipeline-timeout 3h \
  -p component-name=lightwell-java-demo-app \
  -p git-url=https://gitlab-gitlab.apps.$CLUSTER_DOMAIN/development/lightwell-java-demo-app.git \
  -p revision=main \
  -p output-image=quay.apps.$CLUSTER_DOMAIN/tssc/lightwell-java-demo-app:analysis \
  -p git-host=gitlab-gitlab.apps.$CLUSTER_DOMAIN \
  -p scm-provider=gitlab \
  -p scm-secret-name=scm-auth-lightwell-secret \
  -w name=workspace,volumeClaimTemplateFile=/tmp/ws.yaml \
  -w name=maven-settings,secret=maven-settings \
  -w name=git-auth,secret=scm-auth-lightwell-secret
```

2. Retrieve credentials for the demo components. All credentials are generated during the demo install. Most are stored in Vault and propogated to target namespaces via the External Secrets Operator. Exceptions are Ansible Orchestator, where the operator generates and manages the credential; and RHTPA, where access is handled by Keycloak.

```
# GitLab root user
oc get secret tssc-gitlab-root-password -n gitlab -o jsonpath='{.data.password}' | base64 -d; echo

# Automation Orchestrator admin user
oc get secret automationorchestrator-demo-initial-admin-password \
  -n automation-orchestrator-operator-system \
  -o jsonpath='{.data.password}' | base64 -d; echo

# Artifactory admin user (trim off 'admin@*=')
oc get secret artifactory-admin -n artifactory -o jsonpath='{.data.password}' | base64 -d; echo

# RHTPA console (the "demo" Keycloak user)
oc get secret tssc-rhtpa-ui-password -n keycloak -o jsonpath='{.data.password}' | base64 -d; echo

# Vault root token (paste into the Vault UI's token method)
oc get secret vault-token -n vault -o jsonpath='{.data.token}' | base64 -d; echo
```

3. Access UI components:  

Retrieve routes and use above credentials to login:  
```
# GitLab
oc -n gitlab get route

# Automation Orchestrator
oc -n automation-orchestrator-operator-system get route

# Artifactory
oc -n artifactory get route

# RHTPA
oc -n trusted-profile-analyzer get route
```

Optional: To login to the Vault UI (intentionally not exposed through a route):  

```
# Terminal 1: forward the Vault service to your laptop
oc -n vault port-forward svc/vault 8200:8200

# Terminal 2 (or a browser): open the UI
open http://localhost:8200

# Token 
oc -n vault get secret vault-token -o jsonpath='{.data.token}' | base64 -d
```

