# 0001. Ship the macOS client as a standalone, unofficial repository

Status: Accepted
Date: 2026-12-15

## Context

The native macOS client was first built inside a local checkout of Luvus
(`apps/macos/`), together with a Rust test in Luvus's `src/ipc/protocol.rs`
that writes wire fixtures for the Swift tests. Luvus is a third-party project
(https://github.com/RizRiyz/luvus) under Apache-2.0. We want to publish the
client on GitHub without changing Luvus and without implying that the Luvus
authors made or endorse it. Apache-2.0 grants no rights to the Luvus name or
logo.

## Decision

- Publish the client as its own repository, separate from Luvus.
- Name it "Luvus Mac Client (unofficial)", state that it is not affiliated
  with Luvus in the README and NOTICE, and use our own icon instead of the
  Luvus logo. The default bundle identifier is `local.luvus-mac-client`;
  publishers set `BUNDLE_ID` for their own namespace.
- License the client under Apache-2.0, matching Luvus, with a NOTICE that
  credits Luvus for the fixture test.
- Keep the Rust fixture generator as `tools/luvus-fixture-test.patch`, applied
  to a Luvus checkout on demand. It writes fixtures only when
  `LUVUS_SWIFT_FIXTURES` names an output file, and is a no-op otherwise.
  `scripts/regen-fixtures.sh` runs it.

## Alternatives considered

- **Pull request to Luvus (`apps/macos/`).** Keeps the client next to the
  protocol and lets Luvus CI catch drift, but depends on upstream accepting
  and maintaining a Swift app. Not chosen for now; still possible later.
- **Public fork of Luvus with the app added.** Republishes the whole Luvus
  codebase and its branding under a new owner for one added folder, and
  diverges from upstream on every release.
- **Keep the Luvus name and logo.** Simplest, but reads as official and needs
  the upstream owner's permission.

## Consequences

- Protocol drift is no longer caught by Luvus CI. It is caught when fixtures
  are regenerated from a newer Luvus checkout and the Swift tests fail.
- The patch can stop applying when Luvus changes `src/ipc/protocol.rs`; it
  then needs a manual rebase.
- Supported protocol versions (22 and 20) must be updated by hand as Luvus
  releases move on.
