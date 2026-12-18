# Decisions awaiting review

| Timestamp | Decision | Why | Waiting for |
| --- | --- | --- | --- |
| 2026-12-18 17:00 | The presence of the exact-release tag (e.g. `8.4.29`) on Docker Hub is the only record of what was built; there is no state file in the repository. | Stateless, survives manual publishing, and gives users pinnable tags. | |
| 2026-12-18 17:00 | A release is built only once the official `php:<version>-fpm` image exists; until then it is reported as pending and retried on the next run. | php.net announces releases hours before the official Docker images are published. | |
| 2026-12-18 17:00 | Builds use no cache from previous runs. | Every rebuild must pick up current Debian security updates and extension sources. | |
| 2026-12-18 17:00 | Each architecture is built on a native runner and pushed by digest; tags are created only when both architectures succeeded. | QEMU emulation makes extension builds very slow; tags must never point to a partial image. | |
| 2026-12-18 17:00 | The Alpine variant is kept but not built by CI. | It was never published and has known issues (build dependencies are not removed). | |
