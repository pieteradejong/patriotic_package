# Sessions

## 2026-12-10 — Silver coin bought at Money Metals

- **Changed:** `silver-coin.md` is now the 1 oz American Silver Eagle (random year), with Money
  Metals as its buy link and the U.S. Mint as background. No price is shown, because it follows silver.
- **Changed:** the outbound check gives DataDome bot challenges a SKIP, as it does for Cloudflare.
  moneymetals.com answers scripts with a 403.
- **Fixed:** a gap between a card's links when they wrap.
- **Tooling:** four shellcheck SC2337 warnings, which a newer local shellcheck reports (`grep -q`
  at the end of a pipe under pipefail), now read their input from here-strings or process substitution.
- **Verified:** `./test.sh` 137 passed, 0 failed. The mobile audit exits 0 (5 WARNs, all the
  unchanged footer links).
- **Unverified:** the Money Metals page in a real browser (`TODO.md`).
- **Records:** DECISIONS #17, four CHANGELOG lines, two TODO items (the push one ticked).
- **Shipped:** with Pieter's OK, `github-security-sweep.sh --apply --only dep` turned on Dependabot
  alerts for one other repo, so `--check` exits 0. Pushed `36f0921`: `site`, `security`, CodeQL and the
  post-deploy `live` run are green, and the live build-commit is `36f0921`.
