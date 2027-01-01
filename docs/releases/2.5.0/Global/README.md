# LifeBoard 2.5.0 · Storefronts

[Review the regional pages](https://lifeboard-folio-review.feistypark.chatgpt.site/markets/) · [Territory map](markets.json) · [Localized copy](listings) · [800 export hashes](SHA256SUMS)

**2.5.0 (12) · Plan your day with Eva.** The store copy, headlines and Eva’s speech are localized. The app interface stays in English. Each non-English description discloses this near the top. Replace that disclosure and capture the translated screens when the binary supports them.

## What a customer sees

Apple offers 50 metadata localizations across 175 territories. The first entry after each country name in [the map](markets.json) is the default code. The others are additional supported localizations. The storefront, supported languages and customer preferences affect the result. One metadata locale can serve several countries. Changes to it travel together. This mapping says nothing about which territories the developer has enabled for sale.

Eva helps fit a proposal and budget check around lunch with Maya. The first three screenshots show Home, the calendar gap and the Focus timer. The remaining frames show the week, morning walks, a journal entry, layouts and Sidekick finishes. Compare [US English](listings/en-US.json) with [UK English](listings/en-GB.json), [Canadian French](listings/fr-CA.json) with [French](listings/fr-FR.json) and [Spain](listings/es-ES.json) with [Mexico](listings/es-MX.json). Review right-to-left artwork in [Arabic](listings/ar-SA.json).

## Restore the upload files

Run in this folder with Node 24 and Python 3. A full export needs about 2.1 GiB. For a smaller export, append space-separated locale codes to the Node command and omit the comparison with the full manifest.

```sh
python3 -B check.py
out="$(mktemp -d)"
node export.mjs "$out"
cmp SHA256SUMS "$out/SHA256SUMS"
(cd "$out" && shasum -a 256 -c --quiet SHA256SUMS)
echo "$out"
```

Each locale has eight iPhone files at 1320 × 2868 and eight iPad files at 2064 × 2752. Upload the complete PNGs in numerical order. The checked-in 16 device bodies and 800 packed headers are lossless storage components. The exporter validates CRCs, hashes, dimensions and RGB color, then assembles full opaque images. The reference hashes use Node 24.24.0. Different zlib builds may encode equivalent pixels differently. The private site serves smaller JPEG previews.

To change the design, edit the JSON and the HTML renderer. Start at the repository revision with the same simulator captures, terrain and Botijo library. Use macOS with the matching fonts, Playwright 1.58 and its Chromium. The fresh pose is sampled during the specified gesture, so a new render can change the pixel hashes. Inspect both devices, re-pack all headers and update SHA256SUMS only after verification. Use the packed data to reproduce approved pixels.

```sh
uv run --no-project --with playwright==1.58.0 python -m playwright install chromium
uv run --no-project --with playwright==1.58.0 python render.py
node export.mjs --pack
swift proofs.swift "$out/review"
```

[English campaign](../README.md) · [Native captures](../Sources) · [Pose and scene order](../screenshots.json) · [Public capability matrix](../../../product/PUBLIC_CAPABILITY_MATRIX.md)

## Release checks

Check App Information and version metadata separately. Compare the saved fields and release notes with each listing, then match every processed screenshot by checksum and order across 100 device sets. The keys `interface` and `screens` are editorial references. Build 12 replaces build 11 with automatic release after approval. Native-speaker review remains an opportunity to refine regional tone.

## First free experiment

Use the current planner-led story as the baseline. Once the page is live, try one [product page optimization](https://developer.apple.com/app-store/product-page-optimization/) treatment that swaps only frames 1 and 2, so the 45-minute opening leads. Target a language with enough impressions. Use Apple’s duration estimate, one treatment and an even allocation. Keep the app icon and remaining six shots fixed.

Record the test ID, dates, participating languages, traffic allocation, app version, impressions, conversion and Apple’s confidence assessment for each arm. If the test lacks volume, record an inconclusive result. Compare first-time downloads, product page views and search traffic by territory and source over matching 28-day windows. Watch retention and crash reports separately. Territory is an imperfect proxy for language, and a change in downloads alone cannot establish the effect of the copy. No test or ad spend was started.

## Research

[Apple country and language mappings](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations/) · [Apple locale shortcodes](https://developer.apple.com/documentation/appstoreconnectapi/managing-metadata-in-your-app-by-using-locale-shortcodes) · [Localizing metadata](https://developer.apple.com/help/app-store-connect/manage-app-information/localize-app-information/) · [Field limits](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/) · [Product page guidance](https://developer.apple.com/app-store/product-page/)

Public listings provided examples of local category vocabulary. In particular, compare [Mexico](https://apps.apple.com/mx/app/ticktick-listas-de-tareas/id626144601), [Brazil](https://apps.apple.com/br/app/structured-agenda-di%C3%A1ria/id1499198946), [France](https://apps.apple.com/fr/app/structured-planning-agenda/id1499198946), [Germany](https://apps.apple.com/de/app/structured-tagesplaner-todo/id1499198946), [Japan](https://apps.apple.com/jp/app/id1499198946) and [India](https://apps.apple.com/in/app/ticktick-to-do-list-calendar/id626144601). These sources give no private search volumes or forecast of ranking.
