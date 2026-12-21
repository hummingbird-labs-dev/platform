{{- define "nextjs.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "nextjs.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := include "nextjs.name" . }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "nextjs.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | quote }}
app.kubernetes.io/name: {{ include "nextjs.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: web
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "nextjs.selectorLabels" -}}
app.kubernetes.io/name: {{ include "nextjs.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "nextjs.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "nextjs.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- required "serviceAccount.name is required when serviceAccount.create is false" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "nextjs.secretName" -}}
{{- default (printf "%s-secret" (include "nextjs.fullname" .)) .Values.infisical.secretName }}
{{- end }}

{{/* Cluster domain: explicit ingress.domain, else DOMAIN from the cluster-vars ConfigMap (flux-system). */}}
{{- define "nextjs.domain" -}}
{{- if .Values.ingress.domain -}}
{{- .Values.ingress.domain -}}
{{- else -}}
{{- $cm := lookup "v1" "ConfigMap" .Values.ingress.domainConfigMap.namespace .Values.ingress.domainConfigMap.name -}}
{{- if and $cm $cm.data (hasKey $cm.data "DOMAIN") -}}
{{- index $cm.data "DOMAIN" -}}
{{- end -}}
{{- end -}}
{{- end }}

{{/* Ingress host: explicit host, else <subdomain>.<domain>, else read from the Infisical-synced Secret when it already exists. */}}
{{- define "nextjs.ingressHost" -}}
{{- if .Values.ingress.host -}}
{{- .Values.ingress.host -}}
{{- else if .Values.ingress.subdomain -}}
{{- $domain := include "nextjs.domain" . -}}
{{- if and .Values.ingress.enabled (not $domain) -}}
{{- fail "ingress.subdomain needs a domain: set ingress.domain or create the cluster-vars ConfigMap" -}}
{{- end -}}
{{- printf "%s.%s" .Values.ingress.subdomain $domain -}}
{{- else if .Values.ingress.hostFromSecretKey -}}
{{- $s := lookup "v1" "Secret" .Release.Namespace (include "nextjs.secretName" .) -}}
{{- if and $s $s.data (hasKey $s.data .Values.ingress.hostFromSecretKey) -}}
{{- index $s.data .Values.ingress.hostFromSecretKey | b64dec -}}
{{- end -}}
{{- end -}}
{{- end }}
