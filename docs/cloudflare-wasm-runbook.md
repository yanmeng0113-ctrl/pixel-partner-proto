# Cloudflare Pages WASM transport — isolated candidate
The official source/game build remains unchanged. Cloudflare Pages caps each file at 25 MiB. Use the exact GitHub Pages Actions web artifact, not an unpinned Godot rebuild or old release ZIP.

## Prepare and verify
1. Confirm current main and deployed GitHub Pages source SHA. For this candidate: `a30efeed29ef2c60781eb02338cccd8c0646e2d3`, deploy run `49222015303`, artifact `16722130488`, Godot 4.4.1. Keep the source build receipt.
2. Compare the original build-info.json with GitHub Pages; verify all original files, including logical WASM and PCK.
3. Run `python3 qa/cloudflare_package.py --source OFFICIAL/web --output CF_CANDIDATE --expected-source FULL_SHA`.
4. Run `node qa/cloudflare_transport_test.cjs CF_CANDIDATE OFFICIAL/web results.json` and `node qa/check-export-html.js CF_CANDIDATE/index.html`. The Cloudflare schema-2 build-info.json describes the derived deployable files; source-build-info.json is the unchanged schema-1 manifest from the official artifact. Do not confuse them or rewrite the original manifest.
5. Confirm each file <= 25 MiB; normal gzip / small recovery chunks untouched; raw WASM six pieces are separately content-addressed, byte-verified, and never request the absent full index.wasm. The PCK and game data are identical, save confirmation and IDBFS code are unchanged. No global fetch replacement.

## Preview and approval gate
Use a unique non-production branch name for the Cloudflare direct upload; confirm canonical production deployment stays unchanged before and after. No production action until the owner approves the exact candidate manifest and scope. Verify all remotely served file hashes and normal/slow/failure-path startup, actual UI, save reload/import/export and old-origin migration in a disposable browser profile. A separate preview origin does not prove migration of existing production-origin saves. No live photo upload or use of real user saves in QA.
- Current production rollback anchor as initially inspected: deployment `428bc77e-8108-4eef-a528-23b438713c04`, source `6d4cf67848bd7c40f5c12f789b1ae3c1d4b4f46f`.
- Re-read production and main before any future release. Keep candidate binary and manifest unchanged between preview and approved production. Never push gameplay or deploy GitHub Pages as part of this repair.
- If deployment fail occurs before any new user writes, roll back to the verified last successful production deployment. After users may have made newer saves, rollback of static files does not roll back IndexedDB and older code may not read newer save schemas. Do not clear site data; preserve/export affected saves and validate backward readability or use a forward-fix on the same PCK. No blind destructive rollback.
