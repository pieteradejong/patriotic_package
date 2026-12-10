# Decisions

Append-only. Supersede an entry with a new one that links back.

## 1. A static Astro site, the same stack as astropieter
**Date:** 2026-10-20
**Context:** The repo was a Markdown list in the README. Pieter wanted it at a URL on Vercel with
real CI/CD.
**Decision:** Astro 7, static output. Each item is a Markdown file in `src/content/items/`, and a
schema (`src/content.config.ts`) fails the build on a bad entry. The setup copies astropieter
(`test.sh` harness, Playwright, the CI shape), so one way of working covers both sites.
Rejected:
- Plain HTML with no build: simplest, but no schema, and every new field means editing markup by
  hand.
- Next.js (`templates/vercel-stack`): server runtime, auth and database plumbing that a list page
  does not use. Reopen if the site starts taking orders or needs accounts.
**Verified:** `./test.sh` on 2026-10-20 → `38 passed, 0 failed, 0 warnings, 0 skipped` (build, 10
items rendered, meta, contrast, weight, hygiene, Playwright at 1280px and 375px). A file with
`category: spaceship` failed `astro build` with `InvalidContentEntryDataError … expected one of
"document"|"book"|"coin"|"keepsake"`.

## 2. Vercel's Git integration deploys; GitHub Actions only checks
**Date:** 2026-10-20
**Context:** "Great CI/CD" needs previews, a gate before merge, and proof that production works,
with no deploy credentials stored in GitHub.
**Decision:** Vercel project `patriot-package` (team `pieteradejongs-projects`) is connected to the
repo. A push to `main` deploys production, and every other branch and pull request gets a preview
URL. GitHub Actions never deploys. Workflow `site` runs `./test.sh` on every push and PR, and
`./test.sh --live` after each successful production deployment. That live run also checks that the
served build is the deployed commit (`<meta name="build-commit">`). `security` runs the reusable
gitleaks + gate workflow.
Rejected: `vercel deploy --prebuilt` from Actions with a `VERCEL_TOKEN` secret. It gates the deploy
on the tests, but it puts a long-lived deploy token in GitHub and duplicates what the integration
does. Branch protection gives the same gate for pull requests.
The CLI created the project with `gitProviderOptions.createDeployments: disabled`. With that
setting Vercel posts commit statuses but no GitHub Deployments, so `deployment_status` never fires
and `live` never runs on its own. It is now `enabled`, the same as `padj`.
**Verified:** 2026-10-20:
- Push `7642e36` → `vercel ls patriot-package` showed `● Ready  Production`, and
  `curl -sI https://patriot-package.vercel.app` → `HTTP/2 200`.
- `site/tests` run 39419198454 → success. `security / gitleaks` and `security / gate` → success.
- `./test.sh --live https://patriot-package.vercel.app` → `17 passed, 0 failed, 0 warnings,
  0 skipped`, including `live site is built from 7642e36…`.
- `live` job by `workflow_dispatch` (run 39419382119) → success.
- `vercel api /v9/projects/patriot-package` → `"createDeployments":"enabled"`.
- Push `e333c03` → GitHub deployment `Production e333c03`. `site` run 39419777772, started by
  `deployment_status`: `live success`. `site` (push) and `security` (push) → success.

## 3. CC0 covers the code as well as the list
**Date:** 2026-10-20
**Context:** The repo was CC0-1.0 when it held only data. It now has site code.
**Decision:** Keep CC0-1.0 for everything. The code is small and has nothing worth protecting with
attribution. Rejected: MIT for the code and CC0 for the content, which means two licenses for a
repo this size.
LICENSE starts with CC0's dedication notice naming Pieter de Jong, because the public-repo gate
requires the canonical holder (`license-holder`) and the bare legal code names nobody.
**Verified:** `head -1 LICENSE` → `To the extent possible under law, Pieter de Jong has waived …`;
`grep -c 'CC0 1.0 Universal' LICENSE` → `2`; `jq -r .license package.json` → `CC0-1.0`.

## 4. Required checks on `main`, with admins exempt
**Date:** 2026-10-20
**Context:** Branch protection gates pull requests on CI. Pieter also pushes straight to `main`.
**Decision:** `main` requires `tests`, `security / gitleaks` and `security / gate`, and blocks force
pushes and deletion. `enforce_admins` is off, so Pieter's direct pushes still land and deploy, and
the checks run on them afterwards. Rejected:
- `enforce_admins` on: every change would need a PR, which is too heavy for one person editing a list.
- Requiring `live`: it runs after the deploy, so it cannot gate one.
**Verified:** `gh api repos/pieteradejong/patriotic_package/branches/main/protection` →
`{"admins":false,"checks":["tests","security / gitleaks","security / gate"],"force":false}`.

## 5. Category navigation is a sticky row of chips
**Date:** 2026-10-20
**Context:** On a 375px phone the page is about 5,000px tall, with 10 cards in 4 sections.
**Decision:** A `<nav>` of category chips under the header, built from the same groups as the
page. On phones it sticks to the top and scrolls sideways inside itself. From 481px it is a plain
row. Section headings carry `scroll-margin-top`, so a jump lands below the bar. Rejected:
- A hamburger menu: it hides four links behind a tap.
- Collapsible `<details>` sections: they hide the list, which is the page.
**Verified:** `./test.sh` → `59 passed, 0 failed, 0 warnings, 1 skipped`, including:
- `jump nav has one link per section and lands below the sticky bar` at 1280, 375 and 320px
- `jump nav stays at the top on phones` at 375 and 320px (skipped on desktop by design)
- `no horizontal scroll` at all three widths

## 6. Real public-domain photos, committed and small
**Date:** 2026-10-20
**Context:** Pieter asked for product pictures and chose real photos over drawn SVG or hotlinked
images. The workspace rule is "no media or large binaries in git".
**Decision:** Ten images from Wikimedia Commons, all public domain, CC0 or "No restrictions". They
are cropped to 800×600 (the eagle 320×320), WebP, 11–108 KB each, about 0.6 MB in total, and
committed in `src/assets/`. Astro builds 400px and 800px variants. Small optimized stills fit the
rule's intent, which targets video, audio, weights and datasets. Sources and licenses are in
`CREDITS.md`. Rejected:
- CC BY / BY-SA photos: they would add attribution and share-alike terms to a CC0 repo.
- Hotlinking Commons: a third-party dependency, visitors' requests going to Wikimedia, and links
  that can break.
- The Great Seal for the header eagle: its display is restricted (18 U.S.C. § 713). A USFWS bald
  eagle photo is used instead.
- An image for "250 Years of American History": it is not yet a specific book, so there is no
  cover to show.
Product links point to official pages only. usmint.gov and america250.org answer automated
requests with a Cloudflare challenge (403), so those two paths come from search-indexed results.
They are not fetched by CI.
**Verified:**
- `du -ch src/assets/eagle.webp src/assets/items/*.webp | tail -1` → `584K total`.
- Commons API `LicenseShortName` for all ten: `Public domain` ×9, `No restrictions` ×1 (CREDITS.md).
- `curl -L -w '%{http_code}'` → `200` for archives.gov ×2, guides.loc.gov, nps.gov, aoc.gov ×2 and
  en.wikipedia.org.
- `./test.sh`: `photos load, have alt text and fit their card` and `every item links out over https`
  pass at all three widths.

## 7. The outbound link check runs on demand, not in CI
**Date:** 2026-10-20
**Context:** `./test.sh` gained a check that every product link and image source answers. CI could
run it on every push.
**Decision:** It sits behind `./test.sh --network` and does not run in CI. Three of the
official hosts (usmint.gov ×2, america250.org) answer automated requests with a Cloudflare
challenge, and any third-party outage would fail an unrelated push. Challenged hosts are reported
as SKIP with a reason, never as PASS. Rejected:
- In CI on every push: it fails on someone else's outage.
- A weekly scheduled job like astropieter's link report: worth adding once the list stops
  changing (TODO.md).
**Verified:** `./test.sh --quick --network`: 17 links `200`, 3 `SKIP … answers a bot challenge`,
0 failed. Its first run found four `CREDITS.md` links broken by unencoded parentheses (404), which
are now fixed.

## 8. `./test.sh` checks every link by default; CI checks them weekly (supersedes #7)
**Date:** 2026-10-20
**Context:** Pieter asked for `test.sh` to include the links working. #7 had put the outbound check
behind `--network`.
**Decision:**
- A plain `./test.sh` checks every link. A new "Links in the page" section (offline, after every
  build) checks that each anchor has its target, each local path is a built file, the 404 page
  links home, and each card links to exactly the URL in its item file.
- The outbound check now reads the built page, the URLs visitors actually click, plus every
  `CREDITS.md` source, with one retry on a network error or 5xx. `--offline` skips only the
  outbound check.
- CI per push runs `./test.sh --offline`. A new weekly workflow (`links.yml`, Mondays 13:00 UTC)
  runs the full `./test.sh`, so a dead product page fails within a week without an outside site's
  outage failing an unrelated push.
- Hosts that answer bots with a Cloudflare challenge (usmint.gov ×2, america250.org) stay SKIP with
  that reason. No script can see past it.

Rejected: the outbound check on every push. It is the same reason as in #7.
**Verified:**
- `./test.sh` → `129 passed, 0 failed, 2 warnings, 4 skipped`, including `22 outbound URLs checked
  (from the built page and CREDITS.md)` and 3 Cloudflare SKIPs.
- `./test.sh --offline` → `109 passed, 0 failed`, with `SKIP --offline: outbound links not checked`.
- Deliberate breaks in `dist/index.html` were each caught:
  - anchor `#h-coins`: `anchors with no target`
  - a card URL changed to `…federalist-paperz`: `card links differ from the item files`, and
    `404 https://guides.loc.gov/federalist-paperz`
- `links.yml` run 39468086901 (workflow_dispatch on `a25afd6`) → success, `130 passed, 0 failed, 1 warnings, 4 skipped`. Per-push `site`, `security` and post-deploy `live` → success.

## 9. An eagle banner across the top replaces the round portrait
**Date:** 2026-10-20
**Context:** Pieter asked for an eagle at the top. The 88px round portrait beside the title read
as too small.
**Decision:** A full-width banner of a bald eagle in flight: USFWS, public domain, 2000×720 WebP,
17 KB. It keeps its shape up to 1280px; beyond that the sky colour (`#c9cbdb`) fills both sides and
the photo's edges are faded in, so the eagle never grows past about 460px tall. On phones it keeps
at least 150px of height and loses sky at the sides, not the eagle. The portrait is removed:
two eagles at the top would compete. Rejected:
- A bigger portrait above the title.
- An SVG emblem in the top stripe.
- The Great Seal: its display is restricted, as in #6.
**Verified:** `./test.sh` → `132 passed, 0 failed`, including `the eagle banner spans the top of
the page` at 1280, 375 and 320px and `src/assets/eagle-banner.webp (17 KB)`. Screenshots at 375,
1280 and 1920px show the whole eagle, wingtips to tail, with no seam at 1920.

## 10. Header bunting is a drawn SVG, not the reference photo
**Date:** 2026-10-20
**Context:** Pieter shared a photo of pleated half-fan bunting and asked for a ribbon like it in
the header. The photo looks like a retailer's product shot, and its license is unknown.
**Decision:** `public/bunting.svg`, drawn for the site. Bands run red, cream, navy with 13 white
stars, cream, then a red centre. Each of 16 pleats is shaded light and dark, and the hem is gently
scalloped. A CSS `repeat-x` hangs a row of fans across the top of every page, replacing the
dashed stripe. Rejected:
- Using the reference photo: unknown license, and a raster file that would blur when scaled.
- A single large fan: it competes with the eagle banner directly below.
**Verified:** `./test.sh` → `bunting hangs across the top of every page` passes on `/` and the 404
page at 1280, 375 and 320px, and `dist/bunting.svg` is present. Screenshots at 375 and 1280px show
an unbroken garland above the banner.

## 11. The eagle banner is a short fixed band (supersedes #9's sizing)
**Date:** 2026-10-20
**Context:** Pieter: the header banner needs to be less tall. At 1280px it was about 460px, which
pushed the title below the first screen.
**Decision:** `.banner-wrap` is `clamp(130px, 20vw, 260px)` tall. The photo is shown whole at that
height (`object-fit: contain`), centred on its sky colour with 10% faded edges at every width.
Rejected: cropping the photo shorter. In a 1280×260 frame that cuts the wingtips or the tail, and
the eagle is the point.
**Verified:** `./test.sh` → `the eagle banner spans the page directly under the bunting` passes at
1280, 375 and 320px. It asserts a height between 130 and 265px and `object-fit: contain`, which
never crops. Screenshots: 130px at 375, 256px at 1280, whole eagle in
both.

## 12. The site sells nothing itself; items come from other shops
**Date:** 2026-10-20
**Context:** Pieter: the items are offered by other shops (the silver coin by APMEX and others).
The goal is to make sending a package to a friend or relative as frictionless as possible.
**Decision:** No own stock and no own store. Shoppable means coordinating purchases at the shops
that sell each item: buy links with offers, then a guided checklist, then a hand-run concierge
pilot. The approaches and the path are in `docs/shoppable.md`. Rejected: the stock-holding options
in the first `docs/package-builder.md` draft (own checkout for stocked items, a hosted store
holding inventory).
**Verified:** `grep -c '^## ' docs/shoppable.md` → `6` sections, starting with "The goal".
`docs/package-builder.md` § Buying and sending points to it, and the stock options are removed
(`grep -c 'Checkout for stocked items' docs/package-builder.md` → `0`).

## 13. The book shows the seller's photo, loaded from their site (supersedes #6 for this item)
**Date:** 2026-10-21
**Context:** The book is now a specific one: Andrew Prescott's "250 Years of American History", sold
by Proud Patriots. It has no public-domain cover or interior image. Pieter chose to override #6 for
it.
**Decision:** The card shows one interior illustration from the seller's product page, loaded from
their Shopify CDN with a plain `<img>` (`srcset` at `&width=400` and `&width=800`, lazy,
`referrerpolicy="no-referrer"`). It is not committed and not passed through Astro's `<Image>`, which
would download it at build time and serve a copy from this site. A new `imageUrl` field holds it,
and the schema allows it only on hosts in `HOTLINK_HOSTS` (`src/consts.ts`). It is credited in
`CREDITS.md` under its own section, as all rights reserved. Every other photo stays under #6. Only
the seller's public product facts are published. The purchase record that came with the details
stays out of the repo and off the site. Rejected:
- Committing a copy: it would put a copyrighted image inside a public CC0 repo.
- No image: Pieter wanted the book shown.
Costs accepted: visitors' browsers request the image from the seller's CDN, and the photo breaks if
the seller renames or removes it. The weekly link check fetches the image URL from `CREDITS.md`, so
a dead image fails within a week.
**Verified:**
- `./test.sh` → `140 passed, 0 failed, 1 warnings, 4 skipped`, including `photos load, have alt
  text and fit their card` at all three widths, `american-history-book: hotlinked photo is
  credited`, and `200` for the image URL.
- `curl` of the image with `Accept: image/webp` → WebP, 800×598.

## 14. A card may carry a second link, to background on the item
**Date:** 2026-10-21
**Context:** The book needs both a buy link (Proud Patriots, per #12) and the america250.org
background page it already had. Cards had exactly one link.
**Decision:** A new optional `about` field (`url`, `label`, the same shape as `link`) renders a
second `a.more` after the buy link. The link check in `scripts/checks.mjs` now expects a card's
links to equal `[link, about]` in that order. The outbound check treats a Cloudflare `429` like the
existing `403`, as a SKIP: proudpatriots.com answered `curl` with `429` and `server: cloudflare`
once. Rejected: putting the second link in the Markdown body, which the link check doesn't see.
**Verified:**
- `./test.sh --offline` → `118 passed, 0 failed`.
- Changing the about URL in `dist/index.html` → `FAIL card links differ from the item files:
  american-history-book: …`. Restored → `PASS every card links to the URLs in its item file`.

## 15. The header is a cut-out eagle on a drawn flag; the bunting is removed (supersedes #9–#11)
**Date:** 2026-10-21
**Context:** Pieter: the repeated bunting fans at the top looked amateurish, and the eagle looked
meager. Pieter's reference was a painted eagle, wings spread toward the viewer, over a weathered
flag: the cover art of the Prescott book (#13).
**Decision:** Two layers in one band, `clamp(140px, 22vw, 280px)` tall:
- `src/assets/header-flag.webp` (2000×720): a US flag drawn by `scripts/header/make.sh`. Folds
  come from sine waves, with shading, mottling, grain and a vignette. It fills the band with
  `object-fit: cover`, canton at the left.
- `src/assets/header-eagle.webp` (1600×648, alpha): "Bald Eagle on Seedskadee NWR", Tom
  Koerner/USFWS, public domain. It is the closest Commons match to the reference: wings spread,
  nearly facing the viewer, talons down. macOS Vision cut it out of its sky. The script then
  makes sky-blue edge pixels transparent. It is shown whole (`contain`) at 92% of the band's
  height, with a drop shadow.
The bunting (`public/bunting.svg`) and the old banner photo are deleted. Rejected:
- Using the reference image: it is the book's copyrighted art (#6).
- A drawn or vector eagle: the CC0 one on Commons is a flat silhouette, which reads as clip art.
- Keeping the bunting above the new banner: it was the part Pieter called amateurish, and two
  flag motifs stacked compete.
- One composite image: a wide crop that keeps the eagle whole on desktop cuts its wings on phones.
  With two layers, only the flag is cropped.
**Verified:**
- `./test.sh` → `137 passed, 0 failed, 1 warnings, 4 skipped`, including `the eagle-and-flag
  banner spans the top of the page` at 1280, 375 and 320px. That test checks the eagle sits
  whole inside the band at ≥ 85% of its height. Also `src/assets/header-flag.webp (40 KB)` and
  `src/assets/header-eagle.webp (56 KB)` at their expected sizes.
- `scripts/header/make.sh` rebuilds both files in about 11 s. `shellcheck` is clean.
- Screenshots at 375, 1280 and 1920px show the whole eagle, wingtips to talons, on the flag.

## 16. The header eagle faces the viewer and is larger (supersedes #15's photo and sizing)
**Date:** 2026-10-21
**Context:** Pieter: the eagle should look you in the eye, be somewhat larger, and have its wings
spread. The #15 photo shows it in three-quarter view, head turned away.
**Decision:** "Bald eagle in flight" (51080613667), Lisa Hupp/USFWS, Public Domain Mark. It is
photographed from below, flying at the camera, both eyes on the lens, wings fully spread. The
search covered 752 files in five Commons eagle-in-flight categories; 86 were public domain or CC0
at 1500px or wider. `scripts/header/make.sh` cuts it out and keys the sky. It keys only along the
outline, plus pixels both bright and strongly blue (blue minus red > 0.25), because skylight
turns the underwing and the white neck blue. It turns the bird 14° so the wings are level. The
band grows to `clamp(160px, 25vw, 320px)` and the eagle to 96% of it. #15's flag, layering and
cover/contain split stand. Rejected:
- "Ready to Take Flight" (4819447648), a perched eagle staring into the camera with wings raised:
  the strongest stare, but it is credited to a contractor (Rich Keen, DPRA Inc.) and also tagged
  CC BY 2.0, so its public-domain status is doubtful (#6).
- "Bald Eagle" (8601174760), head-on with wings in a V: 1979px with a small bird, head turned
  slightly away.
**Verified:**
- `./test.sh` → `137 passed, 0 failed, 1 warnings, 4 skipped`, including `the eagle-and-flag
  banner spans the top of the page` at 1280, 375 and 320px (band 160–325px, eagle whole and
  ≥ 85% of its height), and `src/assets/header-eagle.webp (82 KB)` at 1600×636.
- Commons wikitext for the new photo: `{{PD-USGov-FWS}}`, FlickreviewR `Public Domain Mark`,
  credit `Lisa Hupp/USFWS`.
- Screenshots at 375, 1280 and 1920px show the whole eagle, level, facing the viewer, eyes and
  beak sharp.

## 17. The silver coin is bought at Money Metals, random year, with no price on the card
**Date:** 2026-12-10
**Context:** Pieter picked a shop for the silver coin: Money Metals' "1 oz American Silver Eagle
(Random Year)". The card linked only to the U.S. Mint, which does not sell bullion Eagles to the
public (#12).
**Decision:** `silver-coin.md` gets the Money Metals page as its buy `link` and keeps the U.S. Mint
page as `about` (#14), with `source: Money Metals` and a byline. No `priceUsd`: a bullion coin's
price follows silver every day, so a number on the card would be wrong within a day
(`docs/package-builder.md` § Constraints). The public-domain Mint photo stays (#6). moneymetals.com
answers scripts with a DataDome 403 (`x-datadome: protected`), so the outbound check now treats a
403 or 429 that carries `x-datadome` as a bot challenge and gives it a SKIP, the same way it handles Cloudflare (#14).
The wrapped `.meta` row loses its 1 rem row gap, so two stacked links don't leave a hole in
the card. Rejected:
- APMEX, named as an example in #12: Pieter chose Money Metals.
- A fixed `priceUsd`: it goes stale.
- Allowing a plain 403 from any host: that would hide a link that has really gone dead.
**Verified:**
- `./test.sh` → `137 passed, 0 failed, 1 warnings, 5 skipped`, including `SKIP
  https://www.moneymetals.com/1-oz-american-silver-eagle-random-year/262 (page) answers a bot
  challenge` and `PASS every card links to the URLs in its item file`.
- `curl -I` of the Money Metals URL → `403` with `x-datadome: protected`.
- Mobile audit on the home page, 6 device profiles → exit 0, `0 FAIL · 5 WARN` (the footer links,
  unchanged). iPad and iPhone SE screenshots show the card with both links.
- In a browser: NOT YET (`TODO.md`).
