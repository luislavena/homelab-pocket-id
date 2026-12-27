# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## v0.9.0 - 2026-12-23

### Changed

- Upgrade Pocket ID from 2.19.3 to 3.3.0. The database migration is one way, back up the data volume and read the upgrade notes in the README first

### Internal

- Add an end-to-end test for upgrades and restores, and run it on each pull request

## v0.8.0 - 2026-11-27

### Changed

- Upgrade Alpine Linux from 3.24.2 to 3.24.4
- Upgrade Pocket ID from 2.19.2 to 2.19.3

## v0.7.1 - 2026-11-05

### Fixed

- Allow APP_NAME to set the Pocket ID app name

## v0.7.0 - 2026-11-05

### Changed

- Upgrade Pocket ID from 2.18.0 to 2.19.2

## v0.6.0 - 2026-10-19

### Changed

- Upgrade Alpine Linux from 3.24.1 to 3.24.2
- Upgrade Pocket ID from 2.11.0 to 2.18.0

## v0.5.0 - 2026-07-26

### Changed

- Upgrade Alpine Linux from 3.23.3 to 3.24.1
- Upgrade Pocket ID from 2.3.0 to 2.11.0

### Fixed

- Upgrade to Litestream 0.3.14, fixing a panic during database restore
- Take Litestream snapshots hourly to shorten database restores
- Persist MinIO replica data in the example Compose stack

### Internal

- Rewrite README with usage, configuration, and deployment details

## v0.4.0 - 2026-03-05

### Added

- Add DISABLE_REPLICATION option to skip Litestream replication

### Changed

- Upgrade Alpine Linux from 3.22.1 to 3.23.3
- Upgrade Pocket ID from 1.12.0 to 2.3.0
- Use database for file storage instead of filesystem

### Internal

- Add AI agent guidelines for repository contribution
- Document pull request conventions in AGENTS.md

## v0.3.0 - 2025-10-04

### Changed

- Updated Pocket ID to version 1.12.0

## v0.2.0 - 2025-09-30

### Changed

- Upgrade Pocket ID to v1.11.2
- Swtich Pocket ID logging to WARN

### Internal

- Use Bitnami legacy Minio image

## v0.1.3 - 2025-09-13

### Internal

- Fix release notes gathering in CI
- Fix CHANGELOG heading spacing
- Add keys to changes kinds to ease CLI usage
- Apply changie kind renames

## v0.1.2 - 2025-09-13

### Internal

- Fixes double version tags references
- Skip Tip release when pushing a new release
- Include kind and changes in release notes

## v0.1.1 - 2025-09-13

## 0.1.0 - 2025-09-13

### Added

- Initial containerized deployment of Pocket ID 1.10.0 with Litestream
- Pre-configured Litestream replicas for data backup
- Non-root container execution for security
- Automated container image building and release process
- License file included for clarity
