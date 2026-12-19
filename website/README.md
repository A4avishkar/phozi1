# MyCloudList

The static web app is deployed from public/ only. Never put client secrets or account tokens in that directory.

## Hosting and Google access

- Worker URL is https://mycloudlist.afororacle.workers.dev
- In Google Cloud, enable Drive API and add the Worker origin and https://mycloudlist.com to Authorized JavaScript origins on the web OAuth client referenced in public/app.mjs. The browser uses Google's popup token flow. It sends Drive requests directly to Google. Tokens expire and are held only in memory. External projects in Testing must list each test user.
- The production Worker is bound to mycloudlist.com. Keep the custom domain route and workers.dev fallback in wrangler.jsonc. The www record is managed separately.
- The Flutter client still uses the existing avishkar.site backend. Keep that domain under your control until you have moved the mobile redirect and both token endpoints, updated the registered Google redirect URI, and migrated installed clients. This static site does not expose token endpoints.

## Files and testing

Use npm install and npm test from this directory with Node 22 and Edge. The browser check covers local encryption, decryption, simulated account connection and storage. Use npm test -- https://mycloudlist.afororacle.workers.dev for a deployed check. Google sign-in is mocked in both tests. Use npm run deploy to publish changes.

The workspace shows owned files in batches of 500. Load more before searching an entire large account. Duplicate detection compares available MD5 metadata for loaded files. Storage usage includes other services counted against the Google account quota.

The Vault toggle applies to web uploads and manual mobile Drive uploads. Use the same password to decrypt on either device. No password reset is possible. Folders, timestamps and ciphertext size remain visible. Automatic backups and Google Photos are separate and do not use vault encryption. MCL1 files are capped at 32 MiB of plaintext. Run flutter test from the repository root to exercise the cross-platform fixture.
