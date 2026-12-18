# Architecture decisions

| ID | Date | Decision | Rationale |
| --- | --- | --- | --- |
| ADR01 | 2026-12-18 | Published images are never deleted, including those of PHP versions that reached end of life; the Docker Hub token has no Delete scope. | Products may still be built on old images (for example PHP 7.x). |
| ADR02 | 2026-12-18 | Build an image for every minor version listed as active on php.net, discovered at run time rather than configured. | New PHP branches must be covered without anyone editing the repository. |
