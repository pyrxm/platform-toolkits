locals {
  config = yamldecode(file("toolkits.yaml"))
  # YAML reads unquoted versions like 3.20 as numbers (3.2), and an empty one would install latest
  invalid_versions = [for k, v in local.config.versions : k if type(v) != "string" || v == ""]
  # yamldecode silently keeps the last of duplicate keys, so count key lines in the raw file;
  # a key may legitimately appear once per section that holds it
  yaml_lines = split("\n", file("toolkits.yaml"))
  duplicate_keys = flatten([
    for section, entries in local.config : concat(
      length([for l in local.yaml_lines : l if startswith(l, "${section}:")]) > 1 ? [section] : [],
      [for k in keys(entries) : "${section}.${k}" if length([for l in local.yaml_lines : l if startswith(l, "  ${k}:")]) > length([for s, e in local.config : s if contains(keys(e), k)])]
    )
  ])
}

template "dockerfile" {
  source      = "templates/Dockerfile.j2"
  destination = "Dockerfile"
  values = merge(local.config, {
    # Fails the render with a message naming the keys: HCL only evaluates the chosen branch
    check            = length(local.invalid_versions) == 0 ? "ok" : file(format("ERROR: every version in toolkits.yaml must be a non-empty quoted string: %s", join(", ", local.invalid_versions)))
    check_duplicates = length(local.duplicate_keys) == 0 ? "ok" : file(format("ERROR: duplicate keys in toolkits.yaml: %s", join(", ", local.duplicate_keys)))
  })
}
