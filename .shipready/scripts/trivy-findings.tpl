{{- range . -}}
{{- $target := .Target -}}
{{- range .Vulnerabilities }}
{{ $target }} {{ .VulnerabilityID }} {{ .Severity }} {{ .PkgName }} {{ .InstalledVersion }}{{ if .FixedVersion }} fixed in {{ .FixedVersion }}{{ end }}
{{- end -}}
{{- range .Misconfigurations }}{{ if eq .Status "FAIL" }}
{{ $target }} {{ .ID }} {{ .Severity }} {{ .Title }}
{{- end }}{{ end -}}
{{- end }}
