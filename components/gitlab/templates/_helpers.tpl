{{/*
Apps subdomain. An explicit cluster.subdomain wins; otherwise the pattern
injects global.localClusterDomain.
*/}}
{{- define "gitlab.subdomain" -}}
{{- $global := .Values.global | default dict }}
{{- $sub := .Values.cluster.subdomain | default ($global.localClusterDomain | default "") }}
{{- required "Set cluster.subdomain or global.localClusterDomain" $sub }}
{{- end }}

{{/*
Pattern git repo the seeding job clones. bootstrap used to pass this; the
pattern injects global.repoURL and global.targetRevision.
*/}}
{{- define "gitlab.repoUrl" -}}
{{- $global := .Values.global | default dict }}
{{- .Values.gitops.repoUrl | default ($global.repoURL | default "") }}
{{- end }}

{{- define "gitlab.revision" -}}
{{- $global := .Values.global | default dict }}
{{- .Values.gitops.revision | default ($global.targetRevision | default "main") }}
{{- end }}

{{/*
Public GitLab hostname. Explicit `gitlab.host` wins; otherwise derive the name
the OpenShift router assigns to the `gitlab` Route in this namespace.
*/}}
{{- define "gitlab.host" -}}
{{- if .Values.gitlab.host -}}
{{- .Values.gitlab.host -}}
{{- else -}}
{{- printf "gitlab-%s.%s" .Release.Namespace (include "gitlab.subdomain" .) -}}
{{- end -}}
{{- end }}

{{/*
SSH hostname. Only used in GITLAB_SSH_HOST (the clone URL GitLab advertises);
the demo clones over HTTPS, so this is cosmetic.
*/}}
{{- define "gitlab.sshHost" -}}
{{- if .Values.gitlab.ssh.host -}}
{{- .Values.gitlab.ssh.host -}}
{{- else -}}
{{- printf "gitlab-ssh-%s.%s" .Release.Namespace (include "gitlab.subdomain" .) -}}
{{- end -}}
{{- end }}

{{/*
User password
*/}}
{{- define "gitlab-user.password" -}}
{{- if .Values.gitlab.users.password }}
{{- .Values.gitlab.users.password }}
{{- else }}
{{- randAlpha 8 }}
{{- end }}
{{- end }}

{{ define "gitlab.repo.check-pipeline" -}}
{{- $arg := . }}
{{- if $arg.properties }}
{{- if $arg.properties.onlyMergeWhenPipelineSucceeds }}
{{- $arg.properties.onlyMergeWhenPipelineSucceeds }}
{{- else }}
{{- false }}
{{- end }}
{{- else }}
{{- false }}
{{- end }}
{{- end }}
