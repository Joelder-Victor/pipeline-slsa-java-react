{{- define "app.labels" -}}
app.kubernetes.io/name: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "app.image" -}}
{{- $repo := required "image.repository é obrigatório" .Values.image.repository -}}
{{- $digest := required "image.digest é obrigatório" .Values.image.digest -}}
{{- if not (regexMatch "^sha256:[0-9a-f]{64}$" $digest) -}}
{{- fail "image.digest deve ser sha256:<64 hex> (deploy somente por digest)" -}}
{{- end -}}
{{ $repo }}@{{ $digest }}
{{- end }}
