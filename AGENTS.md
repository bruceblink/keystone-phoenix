# Keystone Phoenix coding constraints

Development freeze (2026-12-14): follow [development freeze and retirement policy](docs/development-freeze.md). No new features or independent roadmap work. Only documented critical security, production recovery, migration compatibility or evidence-preservation changes are permitted; existing CI gates remain mandatory. New product work belongs in bruceblink/Keylo. Do not retire existing services or archive before migration acceptance.

All source code files in this repository must stay at 600 lines or fewer. Split oversized files by functional module and verify the limit before each commit.
