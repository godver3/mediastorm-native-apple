# MediaStorm for Apple TV, iPhone and iPad

Native SwiftUI clients for the [MediaStorm](https://github.com/godver3/mediastorm) server: a tvOS app
and an iOS / iPadOS app (`StrmrMobile`). Playback uses [AetherEngine](https://github.com/superuser404notfound/AetherEngine).

## Building

Requires a current Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
open StrmrTV.xcodeproj
```

Set your own development team in Xcode to run on a device.

`Vendor/IrohBridge.xcframework` is the prebuilt iroh remote-access library; the open-source
crates it links are listed in `Vendor/THIRD_PARTY_LICENSES.txt`.

The iPhone / iPad app (`StrmrMobile`) casts to Chromecasts with Google's Cast SDK, which Xcode
fetches through Google's Swift package (`github.com/googlecast/google-cast-ios-sdk`) at build
time; nothing of it is kept in this repository. DLNA casting is plain SSDP and UPnP.

## Languages

The apps come in English and French, chosen in Settings › Language or by the device. The text is in
`StrmrTV/Resources/Localizable.xcstrings`, the permission prompts in each app's `InfoPlist.xcstrings`.
Write new text as a SwiftUI literal or `String(localized:)`, so Xcode adds it to the catalog when it builds.
Where one English word needs two translations, give each its own key:
`String(localized: "cast.people", defaultValue: "Cast")`.

## License

MIT. See [LICENSE](LICENSE). AetherEngine is licensed separately under the LGPL v3, and the
crates in the iroh library under their own licences. The Google Cast SDK is Google's, under
the Google APIs Terms of Service.
