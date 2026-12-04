# Unhinged

A privacy-first iOS app for finding adventure friends (KIP Mini-Challenge, FHNW, Fall 2026).
See [`docs/02_Unhinged_Expose.pdf`](docs/02_Unhinged_Expose.pdf).

## Layout

| Path | Contents |
|---|---|
| `Sources/UnhingedCore` | Shared DTOs (iOS app, backend, harness) |
| `Sources/RegionKit` | Region mechanism ("cloaked reach") |
| `Sources/ContentFilter` | Restricted-term filter |
| `Sources/App`, `Sources/Run` | Vapor backend |
| `Sources/AgentHarness` | Agent-based app test |
| `ios/` | SwiftUI app (XcodeGen `project.yml`; generate with `xcodegen generate`) |
| `scripts/` | CI helpers |
| `docs/` | ADRs, journal, risk register, literature, evaluation data, prompt log |

## Setup (Ubuntu)

```bash
# Swift toolchain
curl -O https://download.swift.org/swiftly/linux/swiftly-$(uname -m).tar.gz
tar zxf swiftly-$(uname -m).tar.gz && ./swiftly init
sudo apt-get install -y binutils-gold gnupg2 libcurl4-openssl-dev libpython3-dev \
  libxml2-dev libncurses-dev libz3-dev pkg-config zlib1g-dev

# Database (PostGIS). First start also creates <DATABASE_NAME>_test for the tests.
cp .env.example .env            # then set DATABASE_PASSWORD
docker compose up -d
swift run Run migrate --yes

# Build and test (tests need the database; each test uses its own schema)
swift build
swift test

# Run the backend (http://localhost:8080/health)
swift run Run serve
```

Tests read `.env.testing` (database name only) on top of `.env`, and refuse to run against a
database whose name does not end in `_test`.

Git hooks: `uv tool install pre-commit && pre-commit install`.

## CI

| Workflow | Runs on | What |
|---|---|---|
| `linux.yml` | push to main, PRs | `swift format lint --strict`, `swift build` + `swift test` with PostGIS; release build must not contain test-only code |
| `ios.yml` | PRs into main, manual | XcodeGen + `xcodebuild test` on smallest and largest iPhone simulator |
| `gitleaks.yml` | push to main, PRs | secret scan of full history |
| Dependabot | weekly | update PRs for Swift packages and GitHub Actions (`.github/dependabot.yml`) |

## Conventions

- AI-assisted commits end with the trailer `AI-Assisted: yes`.
- AI first drafts of security-critical modules are tagged `ai-draft/<module>` (see ADR-0001).
- Rules that must never be broken, and the checks that enforce them: [`AGENTS.md`](AGENTS.md).
