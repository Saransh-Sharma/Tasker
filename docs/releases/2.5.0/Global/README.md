# LifeBoard 2.5.0 · Storefronts

[Review the regional pages](https://lifeboard-folio-review.feistypark.chatgpt.site/markets/) · [Territory map](markets.json) · [Localized copy](listings) · [800 export hashes](SHA256SUMS)

**Prepared for build 12.** These files are drafts. Apple approval, app availability and App Store Connect upload are separate from the checks below. Build 12 contains English app resources. Each listing discloses this near the top. The screenshot headlines and Eva’s speech are localized. The app UI remains exactly as captured. Replace the disclosure and capture real localized interfaces when a translated binary is available.

## What a customer sees

Apple offers 50 metadata localizations across 175 territories. The first entry after each country name in [the map](markets.json) is the default code. The others are additional supported localizations. The storefront, supported languages and customer preferences affect the result. One metadata locale can serve several countries. Changes to it travel together. This mapping says nothing about which territories the developer has enabled for sale.

| Example | Lead idea | Vocabulary and scope |
| --- | --- | --- |
| [US English](listings/en-US.json) | The family photo that keeps moving to tomorrow | Retain the AI daily planner term and explain limits. Pair it with to-do list, habits and calendar. The first three frames show a plan, a gap and repeat walks. |
| [UK English](listings/en-GB.json) | A birthday is Friday. When can you get the print? | Diary, organiser and time before lunch. Apple also uses this page as the default in India. |
| [Hindi](listings/hi.json) | Filling in a school form before a meeting | One of 11 additional language options in India. Use the actual Apple key for each one. |
| [Canada](listings/fr-CA.json) · [France](listings/fr-FR.json) | A half hour before lunch | Dîner and horaire in Canada, déjeuner and créneau in France. Canadian English is separate too. |
| [Mexico](listings/es-MX.json) · [Spain](listings/es-ES.json) | Finding time in a full week | Pendientes and gráfica in Mexico. Hueco and cita in Spain. Spanish for Mexico also serves other territories. |
| [Brazil](listings/pt-BR.json) · [Portugal](listings/pt-PT.json) | Make the present happen | Tela and toque e segure in Brazil. Ecrã and telemóvel in Portugal. |
| [Japan](listings/ja.json) | Time to finish a borrowed book before returning it | Local task and schedule language. Short Japanese captions flow together on iPad. |
| [Arabic](listings/ar-SA.json) | A quick view of the day | Right-to-left title and bubble positioning. Hebrew and Urdu follow the same reading direction. |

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

[Original English campaign](../README.md) · [Native captures](../Sources) · [Pose and scene order](../screenshots.json) · [Public capability matrix](../../../product/PUBLIC_CAPABILITY_MATRIX.md)

## Apple handoff

1. Review each language with a native speaker. Test brand pronunciation, tone, name availability and actual search suggestions. The automated checks flag two shared function words in Punjabi and Urdu. These are grammatically useful. They are absent from the keyword lists as standalone terms.
2. Confirm the app and editable version in App Store Connect. Retain the live version, territories, pricing, privacy policy and manual release. Confirm build 12 can be selected and resolve export compliance before replacing build 11. If Apple’s status has changed, re-evaluate the available actions.
3. For each localization set the name and subtitle in App Information. On the iOS version enter the description, keywords, promotional text and release notes. The JSON keys `interface` and `screens` are editorial reference data. Leave the English disclosure inside the description. Verify the existing support, marketing and privacy links open and stay accurate in each territory.
4. Upload both device sets per locale. Check order, clipping, contrast and the Apple preview. Check that Apple retained every localized value after saving and that localized screenshots override inherited English art. The earlier English habit caption gave an unsupported count. Use the new neutral habit copy.
5. Confirm the iPad check, build assignment, manual release option and review submission receipt. Keep release held after approval. Record the real timestamps separately.

## First free experiment

Use the current planner-led story as the baseline. Once the page is live, try one [product page optimization](https://developer.apple.com/app-store/product-page-optimization/) treatment that swaps only frames 1 and 2, so the half-hour opening leads. Target a language with enough impressions. Use Apple’s duration estimate, one treatment and an even allocation. Keep the app icon and remaining six shots fixed.

Record the test ID, dates, participating languages, traffic allocation, app version, impressions, conversion and Apple’s confidence assessment for each arm. If the test lacks volume, record an inconclusive result. Compare first-time downloads, product page views and search traffic by territory and source over matching 28-day windows. Watch retention and crash reports separately. Territory is an imperfect proxy for language, and a change in downloads alone cannot establish the effect of the copy. No test or ad spend was started.

## Research

[Apple country and language mappings](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations/) · [Apple locale shortcodes](https://developer.apple.com/documentation/appstoreconnectapi/managing-metadata-in-your-app-by-using-locale-shortcodes) · [Localizing metadata](https://developer.apple.com/help/app-store-connect/manage-app-information/localize-app-information/) · [Field limits](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/) · [Product page guidance](https://developer.apple.com/app-store/product-page/)

Public listings provided examples of local category vocabulary. In particular, compare [Mexico](https://apps.apple.com/mx/app/ticktick-listas-de-tareas/id626144601), [Brazil](https://apps.apple.com/br/app/structured-agenda-di%C3%A1ria/id1499198946), [France](https://apps.apple.com/fr/app/structured-planning-agenda/id1499198946), [Germany](https://apps.apple.com/de/app/structured-tagesplaner-todo/id1499198946), [Japan](https://apps.apple.com/jp/app/id1499198946) and [India](https://apps.apple.com/in/app/ticktick-to-do-list-calendar/id626144601). These sources give no private search volumes or forecast of ranking.
