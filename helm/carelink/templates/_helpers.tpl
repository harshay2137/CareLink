{{- define "carelink.labels" -}}
app.kubernetes.io/part-of: carelink
data-classification: phi
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end }}

{{- define "carelink.podSecurity" -}}
securityContext:
  allowPrivilegeEscalation: false
  runAsNonRoot: true
  capabilities:
    drop: ["ALL"]
{{- end }}

{{/* HTTPS is on when a certificate is configured; the auth cookie is then marked Secure */}}
{{- define "carelink.tls" -}}
{{- if .Values.ingress.certificateArn }}true{{ else }}false{{ end }}
{{- end }}
