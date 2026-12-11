# Project workflow

This is a personal native iPhone reader. The current display name is Paper; preserve the technical project name and existing storage/bundle identity unless a migration is intentional.

- Deliver completed changes, meaningful checks and concise user-facing results.
- For every completed update, update CHANGELOG.md and relevant documentation, commit the source and push to the configured GitHub remote. Keep history accurate; never invent earlier commits or claim unrun device checks.
- Never commit LocalSigning.xcconfig, credentials, provisioning profiles, signed apps, imported books/fonts, user data or build artifacts. Main model assets are fetched by Tools/setup-models.py and verified by MODEL-SHA256.txt.
- Keep dependencies' licenses and source notices. Mark changes to vendored files.
- Build for a generic iOS device when no phone is available. Do not download a simulator merely to verify a build. Install only when the user asks and a phone is available.
- Never inspect, open or change the user's VPN without explicit permission.
- Keep playback/ambience offline, using native system UI and Liquid Glass where supported. Do not add a bookstore or account requirement.
