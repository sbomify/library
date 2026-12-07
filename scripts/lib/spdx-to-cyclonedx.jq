# spdx-to-cyclonedx.jq - Convert an SPDX 2.x JSON SBOM to CycloneDX 1.6 JSON
#
# Used only where upstream publishes nothing but SPDX (Docker and Chainguard
# image attestations). Every package is kept; what CycloneDX has no place for
# is listed in the "sbomify:conversion:dropped" property of the output.
#
# Package fields:  name, versionInfo, purl and CPE refs, licenseDeclared (or
#                  licenseConcluded), supplier, originator, checksums,
#                  description, homepage, downloadLocation, copyrightText,
#                  primaryPackagePurpose, sourceInfo
# Relationships:   DEPENDS_ON, DEPENDENCY_OF and package-to-package CONTAINS
#                  become "dependencies"; GENERATED_FROM (binary built from a
#                  source package) is kept as a property
# Non-IRI URLs:    scp-style git remotes become ssh:// URLs; other values that
#                  aren't URLs (e.g. "owner/repo") are kept as properties
# Dropped:         files and every relationship involving a file ("OTHER"
#                  evident-by, package CONTAINS file), SPDX annotations,
#                  packageVerificationCode, and the concluded license when a
#                  different declared license is present
#
# Usage: jq -f spdx-to-cyclonedx.jq sbom.spdx.json > sbom.cdx.json

def present: . != null and . != "" and . != "NOASSERTION" and . != "NONE";

# Docker's attestations double-escape "<" and ">" in "Person: Name <email>"
def unescape: gsub("\\\\u003c"; "<") | gsub("\\\\u003e"; ">");

# "Organization: Docker, Inc" / "Person: Jane <jane@example.com>" -> {name, email?}
def entity:
  unescape
  | sub("^(Organization|Person|Tool):\\s*"; "")
  | if test("<[^>]*>\\s*$") then
      {name: (sub("\\s*<[^>]*>\\s*$"; "")), email: (capture("<(?<e>[^>]*)>\\s*$").e)}
      # Upstream sometimes puts a URL in the email slot; CycloneDX requires an email
      | if (.email | test("^[^@\\s]+@[^@\\s]+$")) then . else del(.email) end
    else {name: .} end;

# CycloneDX URLs must be IRIs. Rewrite scp-style git remotes (git@host:path);
# anything else that isn't one (e.g. a bare "owner/repo") yields nothing.
def iri:
  if test("^[^@:/\\s]+@[^:/\\s]+:[^\\s]+$") then
    capture("^(?<u>[^@]+)@(?<h>[^:]+):(?<p>.*)$") | "ssh://\(.u)@\(.h)/\(.p)"
  elif test("^[A-Za-z][A-Za-z0-9+.-]*:[^\\s]*$") then .
  else empty end;

# CycloneDX organizationalEntity: an email goes in a contact
def org_entity: entity | if .email then {name, contact: [{name, email}]} else . end;

def hash_alg:
  {"SHA1": "SHA-1", "SHA256": "SHA-256", "SHA384": "SHA-384", "SHA512": "SHA-512",
   "SHA3-256": "SHA3-256", "SHA3-384": "SHA3-384", "SHA3-512": "SHA3-512",
   "BLAKE2b-256": "BLAKE2b-256", "BLAKE2b-384": "BLAKE2b-384", "BLAKE2b-512": "BLAKE2b-512",
   "BLAKE3": "BLAKE3", "MD5": "MD5"}[.];

def component_type:
  {"APPLICATION": "application", "FRAMEWORK": "framework", "LIBRARY": "library",
   "CONTAINER": "container", "OPERATING-SYSTEM": "operating-system",
   "OPERATING_SYSTEM": "operating-system", "DEVICE": "device", "FIRMWARE": "firmware",
   "FILE": "file", "INSTALL": "application", "ARCHIVE": "file", "SOURCE": "library"}[. // ""]
  // "library";

def license_of:
  if (.licenseDeclared | present) then
    [{expression: .licenseDeclared, acknowledgement: "declared"}]
  elif (.licenseConcluded | present) then
    [{expression: .licenseConcluded, acknowledgement: "concluded"}]
  else null end;

def component($generated_from):
  . as $p
  | ([$p.externalRefs[]? | select(.referenceType == "purl") | .referenceLocator]) as $purls
  | ([$p.externalRefs[]? | select(.referenceType == "cpe23Type" or .referenceType == "cpe22Type")
      | .referenceLocator]) as $cpes
  | {
      type: ($p.primaryPackagePurpose | component_type),
      "bom-ref": $p.SPDXID,
      name: $p.name,
      version: (if ($p.versionInfo | present) then $p.versionInfo else null end),
      description: (if ($p.description | present) then $p.description else null end),
      supplier: (if ($p.supplier | present) then ($p.supplier | org_entity) else null end),
      authors: (if ($p.originator | present) then [($p.originator | entity)] else null end),
      copyright: (if ($p.copyrightText | present) then $p.copyrightText else null end),
      licenses: ($p | license_of),
      purl: $purls[0],
      cpe: $cpes[0],
      hashes: ([$p.checksums[]? | {alg: (.algorithm | hash_alg), content: .checksumValue}
                | select(.alg != null)] | if length == 0 then null else . end),
      externalReferences: ([
        (if ($p.homepage | present) then ($p.homepage | iri | {type: "website", url: .})
         else empty end),
        (if ($p.downloadLocation | present) then ($p.downloadLocation | iri | {type: "distribution", url: .})
         else empty end)
      ] | if length == 0 then null else . end),
      properties: ([
        ($purls[1:][] | {name: "sbomify:spdx:purl", value: .}),
        ($cpes[1:][] | {name: "sbomify:spdx:cpe", value: .}),
        (if ($p.sourceInfo | present) then {name: "sbomify:spdx:sourceInfo", value: $p.sourceInfo}
         else empty end),
        (if ($p.downloadLocation | present) and ([$p.downloadLocation | iri] | length == 0)
         then {name: "sbomify:spdx:downloadLocation", value: $p.downloadLocation} else empty end),
        (if ($p.homepage | present) and ([$p.homepage | iri] | length == 0)
         then {name: "sbomify:spdx:homepage", value: $p.homepage} else empty end),
        (if ($p.licenseDeclared | present) and ($p.licenseConcluded | present)
            and $p.licenseConcluded != $p.licenseDeclared
         then {name: "sbomify:spdx:licenseConcluded", value: $p.licenseConcluded} else empty end),
        ($generated_from[$p.SPDXID] // [] | .[] | {name: "sbomify:spdx:generatedFrom", value: .}),
        {name: "sbomify:spdx:id", value: $p.SPDXID}
      ] | if length == 0 then null else . end)
    }
  | with_entries(select(.value != null));

. as $doc
| ([$doc.packages[]?.SPDXID] | map({(.): true}) | add // {}) as $is_pkg
| ([$doc.relationships[]? | select(.relationshipType == "DESCRIBES") | .relatedSpdxElement]
   + ($doc.documentDescribes // [])) as $described
| ($described | map(select($is_pkg[.])) | .[0]) as $root_id
| ($doc.packages | map({(.SPDXID): .name}) | add // {}) as $names
| (reduce ($doc.relationships[]? | select(.relationshipType == "GENERATED_FROM")
           | select($is_pkg[.spdxElementId] and $is_pkg[.relatedSpdxElement])) as $r
     ({}; .[$r.spdxElementId] += [$names[$r.relatedSpdxElement]])) as $generated_from
| ([$doc.relationships[]?
    | select($is_pkg[.spdxElementId] and $is_pkg[.relatedSpdxElement])
    | if .relationshipType == "DEPENDS_ON" or .relationshipType == "CONTAINS" then
        {ref: .spdxElementId, on: .relatedSpdxElement}
      elif .relationshipType == "DEPENDENCY_OF" then
        {ref: .relatedSpdxElement, on: .spdxElementId}
      else empty end
    | select(.ref != .on)]
   | group_by(.ref) | map({ref: .[0].ref, dependsOn: (map(.on) | unique)})) as $deps
| {
    bomFormat: "CycloneDX",
    specVersion: "1.6",
    version: 1,
    metadata: ({
      timestamp: $doc.creationInfo.created,
      tools: {components: [$doc.creationInfo.creators[]? | select(startswith("Tool:"))
                           | {type: "application", name: (entity | .name)}]},
      supplier: ([$doc.creationInfo.creators[]? | select(startswith("Organization:")) | org_entity]
                 | .[0]),
      # Some documents describe only themselves; they then have no metadata.component
      component: ([$doc.packages[]? | select(.SPDXID == $root_id) | component($generated_from)] | .[0]),
      properties: [
        {name: "sbomify:conversion:source", value: ($doc.spdxVersion // "SPDX")},
        {name: "sbomify:conversion:sourceNamespace", value: ($doc.documentNamespace // "")},
        {name: "sbomify:conversion:dropped",
         value: ("files (\($doc.files // [] | length)), file relationships, SPDX annotations, "
                 + "packageVerificationCode, concluded license when a declared one differs")}
      ]
    } | with_entries(select(.value != null))),
    components: [$doc.packages[]? | select(.SPDXID != $root_id) | component($generated_from)],
    dependencies: $deps
  }
