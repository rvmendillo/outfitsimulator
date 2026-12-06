<p align="center">
  <img src="App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="128" alt="OutfitSim icon">
</p>

<h1 align="center">OutfitSim</h1>
<p align="center"><em>Your closet, on you.</em></p>

OutfitSim is an iOS app (iPhone, iOS 17+) that turns photos of your clothes into a digital closet,
lets you remix the pieces into unlimited outfits, and shows them on an avatar wearing **your face,
scaled to your real proportions**. Everything runs on-device.

## Features

- **One upload, finished outfits.** Add photos of outfits you're wearing (full body) or clothes laid
  flat, plus a selfie, and tap *Create my outfits*. Everything after that is automatic:
  - every piece is separated by an on-device Core ML clothing parser (top, trousers, skirt, dress,
    shoes, hat, sunglasses, bag, scarf, belt), with edges refined by Apple Vision; flat-lays use
    Vision subject lifting (with a background-keying fallback);
  - each piece is cleaned up automatically: stray shapes (hands, neck, ankles, slivers of background)
    are removed, and fabric hidden behind an arm or a hand is repainted from the surrounding fabric,
    so pieces look whole;
  - pieces go straight into the closet, named by colour and category;
  - each photo of a person is re-dressed on your avatar *as photographed*, and the closet is mixed
    into new complete outfits (top + bottom or dress, shoes, layers, accessories) that use the new
    pieces, ranked by colour harmony;
  - the new outfits open immediately, on your face, in true proportion.
- **No manual placement.** Pieces are positioned and sized from your proportions; there is nothing to
  drag, pinch or resize.
- **Mix** swaps pieces by tapping them (placement stays automatic); **Mix my closet** generates more
  combinations, optionally built around chosen pieces.
- **Your face, in proportion.** The head and hair are cut out, the eye line is levelled, and the head
  is scaled to exactly one anthropometric head height for *your* stature.

## How proportions stay aligned

All placement happens in *body space*: one unit = your height, `y = 0` the top of the head, `y = 1`
the floor.

| Piece | Aligned by |
| --- | --- |
| Avatar body | Drillis & Contini segment ratios (shoulder 0.818 H, hip 0.530 H, knee 0.285 H, …); head height grows allometrically with stature (22.75 cm × (H/175)^0.4), so a 150 cm person is ~7.0 heads tall and a 190 cm person ~8.1 |
| Your face | Eye line levelled; eye-to-chin height = half a head (pupil distance can only make the head smaller, since it shrinks on turned heads); chin pinned to the neck; uniform scale only, so the face is never distorted; landmarks are validated against the face box and mouth, with geometric fallbacks |
| Tops, coats, dresses | Shoulder seams → avatar shoulders (from body-pose joints for worn photos, from the garment outline for flat-lays) |
| Trousers, skirts | Waistband (or hips) → avatar waist; full-length pieces also hem → ankle, with at most 15% anisotropy |
| Shoes, bags, belts, scarves | Soles on the floor / handle at the hand / waist / neck; pieces cut from a photo of a person keep their size relative to that person's shoulders |
| Hats, glasses | Brim / eye line on the head; sized from head width, adjusted (−25%/+50% at most) by the photographed person's head size |

Garments photographed on a person keep that person's pose, so the avatar adapts underneath: its arms
are hidden under tops, its legs under full-length trousers, its torso narrows slightly under clothes,
and the neutral base layer only shows where nothing covers it.

Every placement is a pure function in `OutfitCore` with unit tests (e.g. the placed head is one head
height tall for every stature and photo resolution; trouser hems land at the ankle; soles touch the
floor). Implausible measurements are clamped to realistic sizes.

## Install the IPA

Each CI run on GitHub Actions produces an **unsigned** `OutfitSim-unsigned.ipa` artifact
(Actions → latest run → *OutfitSim-ipa*). Unsigned IPAs must be signed when installed:

- **Sideloadly** or **AltStore** (free Apple ID; apps expire after 7 days), or
- your own Apple Developer account (see below), or a re-signing tool of your choice.

### Signed builds from CI (optional)

Add these repository secrets and CI also produces `OutfitSim-signed.ipa`:

| Secret | Value |
| --- | --- |
| `IOS_CERTIFICATE_P12` | base64 of your signing certificate + private key (`.p12`) |
| `IOS_CERTIFICATE_PASSWORD` | the `.p12` password |
| `IOS_PROVISIONING_PROFILE` | base64 of the `.mobileprovision` |
| `IOS_TEAM_ID` | your Apple Developer team ID |

Optional repository variables: `IOS_BUNDLE_ID` (must match the profile) and `IOS_EXPORT_METHOD`
(`release-testing` default, `debugging`, `app-store-connect`, `enterprise`).

## Build from source (Mac)

Requirements: Xcode 26, Python 3.12, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
scripts/bootstrap.sh          # converts the clothing parser to Core ML, generates the Xcode project
open OutfitSimulator.xcodeproj
```

The model conversion (`Models/convert_clothing_parser.py`) downloads a pinned revision of
`mattmdjaga/segformer_b2_clothes`, bakes in normalisation and argmax, quantises weights to 8 bits
(~27 MB) and can validate Core ML against PyTorch (`--validate-image photo.jpg`; CI requires ≥ 97%
pixel agreement — it measures 99.97%).

## Tests

| Suite | Where | What |
| --- | --- | --- |
| `OutfitCoreTests` | Linux + macOS (`swift test --package-path Packages/OutfitKit`) | geometry, anthropometry, garment & face fitting, masks/brushes, anchor estimation, colour, generator, automatic outfit assembly, scene, persistence |
| `OutfitKitTests` | macOS and iOS Simulator | ImageIO/orientation, rendering, background keying, the clothing parser on real photos, garment extraction (worn + flat-lay), face landmarks and their validation, head cut-out alignment, realistic accessory sizes, full composites |
| `OutfitSimulatorUITests` | iOS Simulator | full journey: onboarding → one upload (clothes + selfie) → outfits assembled and shown automatically → closet → mix → generator → profile, with screenshots |

CI (`.github/workflows/ci.yml`) runs all of them, uploads UI screenshots and preview renders, and
packages the IPA (checking that the model is bundled and test photos are not).

## Project layout

```
App/                    SwiftUI app (brand, model, views, assets)
Packages/OutfitKit/
  Sources/OutfitCore/   platform-independent logic (fitting, avatar, generator, store)
  Sources/OutfitKit/    Vision / Core ML / Core Graphics layer
Models/                 clothing-parser conversion script
UITests/                end-to-end UI test
scripts/                bootstrap, IPA packaging and signing
project.yml             XcodeGen project definition
```

## Privacy

Photos are processed on the device and stored in the app's private container. Nothing is uploaded.

## Licences and notices

- The clothing parser is derived from **SegFormer** (© NVIDIA, *NVIDIA Source Code License — non-commercial
  use only*) fine-tuned on the **ATR** human-parsing dataset (research use). The converted model is
  generated at build time and is not stored in this repository. Commercial distribution of the app
  would require replacing this model with one licensed for commercial use.
- Test photos: see `Packages/OutfitKit/Tests/OutfitKitTests/Fixtures/LICENSES.md` (CC0 and Unsplash
  License). Copies are bundled in Debug builds only, for UI tests.
