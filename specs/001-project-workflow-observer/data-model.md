# Data model

| Entity | Identity and fields | Lifetime |
| --- | --- | --- |
| Discovery request | Explicitly selected directory, resolved root, visited paths, errors | One invocation |
| Registry entry | Canonical checkout path, display name derived from folder name | Survives restart until explicitly removed |
| Project observation | Registry path, project constitution if present, observed features, read errors, last successful observation time | Current session |
| Feature observation | Checkout path plus feature directory name, artifact inventory, phase label, reason, observation time | Replaced by a successful read |
| Artifact | Owning project or feature, relative path, presence, readability, content state | Part of an observation |

Store membership at `stdpath('state')/specforge/projects/<sha256-of-canonical-path>.json`. Each record contains its path and schema version. Validate key and record on read. Publish registration by same-directory temporary file and atomic rename. Removal unlinks only the exact membership record. Duplicate add or repeated remove is idempotent. Ignore temporary records; surface a corrupt record without hiding other entries. Store and remove the registered path even if the checkout later disappears.

Opening the dashboard reloads membership and starts one refresh. A successful read replaces the corresponding observation and timestamp. On failure, retain last successful data, label it outdated and give the reason. With no prior data, show unavailable and the error. Partial failures apply to the affected scope. An absent file confirmed by a successful directory read is missing. An inaccessible folder cannot establish absence.

Publish results only for the current refresh and still-registered checkout. Ignore late results after close, removal or superseding refresh. Execution status is always unavailable in this slice.
