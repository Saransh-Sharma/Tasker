# Adaptive Depth in LifeBoard

Start with the [Home, contrast and frame delivery review](home-relevance/README.md) for the latest changes and failed trials.
Use the [earlier screen gallery](current/README.md) for composition, the
[design contract](../../../DESIGN.md#adaptive-depth) for interaction and
material choices, and the [simulator follow-up](depth-review.md) for performance.
The [Eva starter review](eva-starters.md) covers draft protection and the
new frame timing fields in Debug. The [interaction matrix](interaction-matrix.md) records what to check when
a scene is touched, covered or resumed. [Hardware acceptance](validation.md#hardware-checks-still-required-before-rollout)
remains a separate release decision.

LifeBoard combines an offline 3D scene with a small real-time renderer. A frame
starts with Blender light and material data. Metal updates the reflected sky and
lake. Retained layers position the clouds, flock, stars and celestial body. SwiftUI
and UIKit lay out native controls and content. They can keep scrolling, accepting
input and responding to accessibility changes independently of the scenery.

## Follow one frame

| Stage | Owner | Output and invariant |
|---|---|---|
| Geometry and lighting | [Studio](../../../scripts/scene_art/studio.py), [valley](../../../scripts/scene_art/valley.py), [daylight](../../../scripts/scene_art/daylight.py) | A consistent camera, contact shadows, terrain reflections, direct light and linear color. Keep the sun or moon independently positionable. |
| Packaging | [Catalog packager](../../../scripts/scene_art/package.py) and [lighting installer](../../../scripts/scene_art/install_light.py) | Display images, raw lighting fields and response images with matching names and appearances. Install each change alongside its checksums. |
| Policy and layout | [Atmosphere renderer](../../../LifeBoard/Foundation/Design/LifeBoardAtmosphereRenderer.swift) and [placement](../../../LifeBoard/Foundation/Design/AtmospherePlacement.swift) | Select the daypart, comfort and power policy, visible surface, and portrait crop. A missing Metal path still has a complete base image. |
| Frame scheduling | [Activity clock and budget](../../../LifeBoard/Foundation/Design/AdaptiveAtmosphereMotion.swift) and [scenic surface](../../../LifeBoard/Foundation/Design/ScenicSurface.swift) | One timestamp for the sky, disc, reflected light and scroll offset. Keep temporal history private to one renderer generation. |
| Lighting and resolve | [Metal kernel](../../../LifeBoard/Foundation/Design/ScenicPass.metal) | Update reflection and ripple velocity, resolve history, apply highlights and convert into display color. UI pixels never enter the history textures. |
| Native foreground | [Home tiles](../../../LifeBoard/DesignSystem/HomeCards/HomeTileSurface.swift) and [glass](../../../LifeBoard/DesignSystem/HeroSurface.swift) | Keep the landscape visible through Home tiles. Controls own their hit areas and never inherit camera blur. |

### A cloud crossing the sun

Follow the change from the sky to the foreground when reviewing a new material.
The clock supplies cover and wind to the landscape. The water samples the moving
sky in reflection space. The disc and halo respond to the same cover value.
Visible illustrated surfaces blend toward a second render of their own subject
under a weaker key. Glass catches a quieter highlight along its upper edge.
The title, numbers and chart marks keep their semantic colors.

The landing page and detail pages can share the same light without giving each
widget a clock. A newly visible card asks for a prepared image by subject and
appearance. Its shaded response is loaded only while eligible. Changing light
does not start another decode. A hidden tab releases continuous work. A sheet
that leaves the underlying scene visible can share its motion.

## Art direction and source files

Open [Daylight.blend](../../../DesignAssets/Blender/Scenes/Daylight.blend) for the lake and mountains, [journal-light-card.blend](../../../DesignAssets/Blender/Scenes/journal-light-card.blend) for the still life or [LifeBoardMark.blend](../../../DesignAssets/Blender/Scenes/LifeBoardMark.blend) for the app icon. The [editable scenes](../../../DesignAssets/Blender/Scenes) include packed environment textures. The scripts in [scene_art](../../../scripts/scene_art/) generate all other views. To export any additional editable scene use `SCENE_ONLY=1` with the appropriate Blender command below.

The landscape uses a shared camera and horizon for the six solar phases, ridges with increasing aerial perspective, forest silhouettes, moving light sources composited separately, and a reflective lake. The still lifes use glazed ceramics, brass, plants, paper and soft-edged plinths. Cycles renders direct and indirect lighting, shadows and glossy reflections. Noise maps drive bump normals and roughness in the Principled BSDF. These are procedural maps. The camera uses AgX with medium high contrast. Environment maps are from the Blender 5.3 studio lights, CC0 by Greg Zaal at Poly Haven.

The original character silhouettes, mood expressions and atlas cells are maintained with a Blender Python relief bake. It derives normals from coverage and pigment, samples the studio HDR environment and preserves alpha. Small tinted symbols retain their coverage. Button PDFs come from Blender curves. The two vector animations retain their paths and timing with updated colors. The welcome movie is a sequencer finish of the supplied shot with glow and color grading. It retains 313 frames of silent H.264 at 24 fps.

[Runtime inventory](runtime.json) records checksums for the 444 delivered files and their associated masters. The older ambient and card manifests retain the historical prompt, art and review records. Only their runtime export metadata points to the new Blender renders. Historical UI reference approval is independent of runtime coverage.

## Adaptive Depth

The [screen inventory](surfaces.json) separates route declarations from screenshots. The [lighting manifest](lighting.json) lists the 88 additional data assets used by the landscape and the illustrated surfaces. There are 444 other runtime files. Scales and appearances are counted separately.

The renderer combines ray-traced static geometry with a live sky and water pass. Cycles uses the bundled studio HDR environments, a directional key, physically based finishes, surface relief, roughness variation and bounced contact shading. The six cameras share an orthographic view of the valley. The mobile lake uses a dielectric base with IOR 1.333. Its terrain reflection is baked. The additional sky reflection is a screen-space approximation driven by the projected celestial body, cloud texture and animated slopes. The app does not trace new geometry per frame.

The [reservoir bake](../../../DesignAssets/Blender/Scenes/Reservoir.blend) packs a periodic 256 × 256 wave field. Red and green encode the horizontal components of a normalized surface normal remapped into [0,1]. Blue contains roughness. Alpha contains the wave height. Two advected samples drive reflection, reprojection, highlights and a short response to touch. Only elapsed time enters the shader. No touch coordinates or event data are stored. The solar and lunar masters in the same directory use a view-dependent emission gradient and a mineral surface lit from two directions, respectively.

The six 768 × 1551 plates contain RGB log-encoded linear radiance and a direct-light fraction in alpha. Decode each channel with `(2^(10x)-1)/64`. A shared four-channel data texture contains water, sky, normalized camera depth and an eroded ripple mask. The film table is a 32³ Blender AgX transform indexed in the same log space. It includes the display transfer, so the output is BGRA8Unorm tagged sRGB. Treat the masks and look-up tables as data. Use the upper left as the raster origin after the offline EXR flip.

Each illustrated subject has a second, lower-resolution Cycles render under reduced key lighting. A window-local clock drives scenic lighting and publishes the card response at most twice a second. The cards blend display-rendered endpoints. They do not run independent Metal or animation loops. Icons, launch media, the two Journal catalogs and character sprites retain their authored lighting and timing. Native text and user photographs stay outside the effects.

## Regenerate

Use the repository root on macOS with Blender 5.3.1 on PATH and a Python virtual environment at `.venv` with Pillow and NumPy. Keep Git revision `27fd56813c8afd3f6fad3ed91b3eed738b0c4908` available locally as the source for the original media. The app builds directly from the checked-in exports. Only regeneration needs Blender. No remote art service is used. The reference build uses CPU Cycles with eight samples for studio images and five for terrain, plus denoising.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install Pillow numpy
bash scripts/scene_art/rebuild.sh --install
.venv/bin/python scripts/scene_art/package.py --verify
.venv/bin/python scripts/scene_art/check_sources.py
.venv/bin/python scripts/scene_art/verify_lighting.py
python3 scripts/scene_art/screen_audit.py
python3 scripts/validate_ambient_surfaces.py
python3 scripts/validate_home_card_design.py
xcrun swift scripts/scene_art/check_metal.swift
```

Rebuild stages output under `build/ArtProof`. The wrapper restores source media from the pinned revision to prevent cumulative relighting. Installation writes the catalog and refreshes checksums. For an individual card or header, render into the staging area and install its catalog only. A fresh checkout uses the checked-in masters for the rest of that catalog. Use Pillow in the interpreter running the legacy packaging wrappers as well.

```sh
bash scripts/scene_art/lighting.sh
.venv/bin/python scripts/scene_art/install_light.py sky props
for catalog in CelestialAtmospheres HomeCardScenes AmbientSurfaces
do
    .venv/bin/python scripts/scene_art/package.py --install --catalog "$catalog"
done
.venv/bin/python scripts/scene_art/verify_lighting.py
```

## Runtime and verification

See the [current evidence and release checks](validation.md) for device results, comparison controls and remaining measurements.

The Metal landscape uses linear-light samples, a four-position subpixel jitter sequence, velocity reprojection, neighborhood clamping and luminance rejection. The history buffer stores the unblurred image. A bounded shutter integrates ripple and scroll velocity, with local highlight spread after the resolve. A phase or size change invalidates history. The app never applies camera blur to text, buttons, charts, the keyboard or the mascot atlas.

In development builds Depth is the default when no valid tier is saved. Release keeps the earlier Atmosphere default pending [device acceptance](validation.md). Define `LIFEBOARD_ADAPTIVE_DEPTH_DEFAULT` in both app and test targets once those checks pass. A saved preference always takes precedence outside the explicit debug preview. Interactive roots request 30 Hz. After five quiet seconds, Depth switches to one 45 ms timer with 1 ms leeway. Simplified placements can use that schedule from the start. Atmosphere requests 20 Hz at idle. Low Power Mode and streaming EVA replies keep the inexpensive layers alive at 10 Hz. Still, Calm, disabled app motion, Reduce Motion, serious heat and hidden scenes pause movement. These decisions never overwrite the saved choice.

### Frame ownership and recovery

The window's activity clock owns a single display link or idle timer. The
Look & feel preview and the main background receive the same timestamp. Each
keeps its own renderer, drawable queue and temporal history. Removing the last
listener stops the scheduler. The preview writes separate inset receipts so a
small preview cannot qualify the main viewport.

Each surface uses up to 800,000 landscape pixels, three display drawables and two
RGBA8 history textures. If rounding to the nearest pixel exceeds the cap, round
both dimensions down. A 430 × 932 point viewport at 3× now requests 607 × 1316
pixels at full detail and 430 × 932 on the reduced path. These are predictions
from the size policy. Read actual dimensions from the current run.
The display may retain the previous pair of drawables.
One GPU command at a time owns the history. While it runs, a mailbox keeps the
latest waiting pose. Completion starts that pose on a serial worker without
waiting for UIKit to acknowledge the previous frame. No frame queue grows with
the duration of a stall.

Reject history after a phase or size change, a gap of at least 180 ms, a
nonpositive time step, or a translation jump of at least 24 points. A newly
attached surface therefore starts from valid current pixels. An old completion
cannot reveal a replacement view. The normal path keeps bloom, temporal resolve
and ripple or scroll shutter enabled.

Eight GPU samples over 8 ms in the last twelve trigger reduced detail. A second
sustained overload withdraws the Metal pass. Recovery to full detail requires
ten seconds of samples below 4 ms while promotion is allowed. A failed renderer
has one delayed retry. Memory warnings retire the renderer and purge the texture
pool. The prepared base and shaded image caches have independent cost limits of
32 and 16 MiB.

### Diagnostics

Independent launch switches are `-LIFEBOARD_DISABLE_SCENE_GPU`, `-LIFEBOARD_DISABLE_TAA`, `-LIFEBOARD_DISABLE_BLOOM` and `-LIFEBOARD_DISABLE_SHUTTER`. The debug preview switch `-LIFEBOARD_PREVIEW_DEPTH` selects Depth for the current launch and writes anonymous device receipts in Library/Caches. It does not reset app data or change the stored tier.

Use a dedicated test simulator. The runner resets the app workspace on that device. Install the selected build, capture into a new directory, then repeat with the other build. The gallery uses the original screenshots and computes a separate 320-pixel-wide comparison. The reported area is the fraction where mean absolute RGB change reaches 20 of 255. This is a diagnostic and includes changes in dynamic content.

```sh
.venv/bin/python scripts/scene_art/capture.py "$UDID" build/Proof/before home home:night:dark track:twilight:light
.venv/bin/python scripts/scene_art/capture.py "$UDID" build/Proof/after home home:night:dark track:twilight:light
.venv/bin/python scripts/scene_art/gallery.py build/Proof
python3 scripts/scene_art/phone_gallery.py build/Proof
.venv/bin/python scripts/scene_art/capture.py "$UDID" build/Proof/motion home eva:dawn --motion --duration 93 --verify
.venv/bin/python scripts/scene_art/check_motion.py build/Proof/motion/*-mixed.png
.venv/bin/python scripts/scene_art/inspect_headers.py build/Proof/motion
```


For the extended review, capture the extra scenes into `build/Proof/extra-final` and use `python3 scripts/scene_art/route_gallery.py build/Proof/extra-final`. Store the three bundle hashes in each capture directory’s sibling `.sha` file, using `baseline.sha` for the older build and `after.sha` for the matched build. The full 32-pair verification command is `python3 scripts/scene_art/verify_review.py build/Proof`. It requires both motion recordings, the per-scene motion reports and glass receipts.

## Checks and limitations

The [offscreen timings](metal-timings.txt) are from an Apple M4 Mac while Xcode was running. Each row excludes warm-up and covers 60 command buffers. The spatial diagnostic disables history and jitter. The temporal diagnostic includes water displacement and history. The shutter diagnostic adds a three-pixel scroll delta. At both sizes the diagnostic checks opacity, a changing image and exact equality between a cold frame and a frame with invalidated history. These numbers exclude UIKit and SwiftUI, presentation, thermal effects and input latency. The test is useful for sizing a shader budget. It cannot establish a phone's frame rate.

The personal photo library, user attachments, system symbols, live data, accessibility labels, app copy and navigation models remain native. Life Map continues to use its existing single looping video player. Focus and the orbit canvas retain their native geometry and interaction. There is no global TAA or blur on the app window.

For the local art review run `.venv/bin/python scripts/scene_art/catalog.py build/Proof/library`. For the four-way experiment, pass the test UDID, original and updated unsigned simulator bundles, an empty scratch directory on the same APFS volume and the comparison directory to `bash scripts/scene_art/controls.sh`. Run `.venv/bin/python scripts/scene_art/review_controls.py build/Proof` with the matching original and combined bundle hashes in the comparison directory. The experiment changes only the main Assets.car. Content outside that catalog, such as the welcome movie, is not part of the experiment.

The Home validator reads archived references. For a sparse checkout include `docs/design/home-cards/native-specifications`, `docs/design/home-cards/references` and `docs/design/home-cards/structural-canvases`. The validator reports existing unfinished design-reference approvals separately from runtime export errors.


## Earlier artwork review

The [earlier phone gallery](phone/index.html) holds 22 unmodified pairs across 16 routes. Home at golden hour, Home at twilight and Insights show matching foreground content. The [four-way comparison](phone/experiment/controls.html) records the intermediate visibility pass, before the final ten detail screens were reframed. The revised code with the old catalog and the same code with Blender assets differed over 57% of the Insights image at 320 pixels wide. This figure quantifies visible change only.

The gallery's [pair index](phone/pairs.json) associates each revised capture with the installed executable, Metal library and asset-catalog hashes. The last build changed only the position and strength of the artwork on the ten secondary screens. The main catalog decreased from 53,803,048 to 50,771,608 bytes. The debug app grew from about 413 to 416 MiB including the re-encoded movie. The [Depth](phone/depth.mp4) and [fallback](phone/fallback.mp4) clips use the same installation with a different launch argument. The [presentation log](phone/depth.log.txt) confirms the live layer rendered.

The production fixture could still show different active tasks in Home, and Plan's running time marker moved. New Task was excluded because the system keyboard tutorial covered one capture. The [original](phone/accessibility/home-before.png) and [revised](phone/accessibility/home-after.png) maximum Dynamic Type screens both put the Home greeting under the status bar and break the date across multiple lines. The [Sleep capture](phone/accessibility/sleep.png) shows the artwork suppression at this size. The simulator reported a data migration failure on boot but subsequently launched the app. No physical phone, tablet, battery, heat, full interaction suite or complete per-placement verification is claimed.
