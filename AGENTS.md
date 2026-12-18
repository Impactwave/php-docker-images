# Agent instructions

Public, MIT-licensed repository that builds the `impactwave/php-fpm-apache-with-extensions` Docker images. [README.md](README.md) describes the images, the automation, and the local scripts. Read [docs/ADRs.md](docs/ADRs.md) before changing how images are built or published, and [DECISIONS.md](DECISIONS.md) (if present) for decisions awaiting review.

- Never delete or overwrite tags of PHP versions that are no longer active on php.net; downstream products depend on them.
- The extension list in `Dockerfile` and in `scripts/smoke-test.sh` must stay in sync.
- Do not put personal or company email addresses, or other private details, in this repository: notification settings live in GitHub secrets and variables.
- Lint with `shellcheck scripts/*.sh` and `actionlint` before committing.
