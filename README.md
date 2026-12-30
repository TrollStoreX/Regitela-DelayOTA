<p align="center">
  <img src="Regitela/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="128" alt="Regitela icon">
</p>

<h1 align="center">Regitela — Supervised + Delayed OTA</h1>

<p align="center">
  A trimmed fork of <a href="https://github.com/ichitaso/Regitela">ichitaso/Regitela</a> 1.2.0.
  Only the Supervised Mode switch is kept; every other upstream feature was removed.
</p>

## Features

- **Home**
  - Delayed OTA deadline countdown for iOS 27.0.1 and iOS 26.7.1
  - Supervised Mode on/off switch
  - Delayed OTA resources for iOS / iPadOS devices supporting iOS 27
  - Export log button in the top-right corner
- **Old Versions** — all other delayed OTA categories, collapsed by category
- **About** — usage notes and credits

Delayed OTA data is fetched live from
[dhinakg.github.io/delayed-otas.html](https://dhinakg.github.io/delayed-otas.html).
Apple may pull a version at any time, and expiration dates are estimates.
Delayed OTA profiles are **not supported on iOS 27 and above**.

The interface uses native Liquid Glass on iOS 26+, with a frosted-material
fallback on older systems.

## Installation

> [!IMPORTANT]
> **Install the IPA with [iLoader](https://github.com/nab138/iloader) or
> [AltStore Classic](https://altstore.io). It does not work when installed
> with Sideloadly**, because Sideloadly signs the app without its App Group
> entitlement.

1. Download `Regitela_<version>.ipa` from the Releases page.
2. Install it with iLoader or AltStore Classic.
3. Open Regitela. If the exported log shows `app group: none`, the App Group
   was lost while signing; reinstall with iLoader or AltStore Classic.

## Before You Begin

> [!WARNING]
> **Use at your own risk. Back up your device first.** Supervised Mode edits
> `CloudConfigurationDetails.plist`. Don't enable it on a device that is
> already managed by MDM. Quit the Settings app to apply the change.

## Building

GitHub Actions builds an unsigned IPA on every push to `main`
(`.github/workflows/build.yml`) and publishes it as a Release.

Locally, with Theos and Xcode 26:

```
make package
```

This creates the IPA in `packages/`.

## Credits

- [ichitaso](https://github.com/ichitaso): Regitela
- [dhinakg](https://dhinakg.github.io/delayed-otas.html): Delayed OTAs data
- forcequit (Taj C): [worse_query](https://github.com/forcequitOS/worse_query)
- Simon Münch (lostfnm): [hotd0g](https://github.com/lostfnm/hotd0g), the
  sandbox escape used to reach ConfigurationProfiles
- LinkPass888: [AirBeep](https://github.com/LinkPass888/AirBeep), the vendored
  hotd0g shim

## License

GPL-3.0, the same license as upstream Regitela.
