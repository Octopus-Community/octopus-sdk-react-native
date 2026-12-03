# Octopus Community SDK for React Native

[![npm package](https://img.shields.io/npm/v/@octopus-community/react-native.svg)](https://www.npmjs.com/package/@octopus-community/react-native)
[![Platforms](https://img.shields.io/badge/platforms-Android_7.0%2B_%7C_iOS_15.1%2B-lightgrey)](#requirements)
[![Android SDK](https://img.shields.io/badge/Android_SDK-1.16.1-34a853?logo=android&logoColor=white)](https://github.com/Octopus-Community/octopus-sdk-android)
[![iOS SDK](https://img.shields.io/badge/iOS_SDK-1.16.0-f05138?logo=apple&logoColor=white)](https://github.com/Octopus-Community/octopus-sdk-swift)
[![License](https://img.shields.io/badge/license-Octopus_SDK_License-lightgrey)](LICENSE.md)

Add a branded community (feed, posts, comments, reactions, profiles, groups) to your React Native
app. The module wraps the native Octopus [Android](https://github.com/Octopus-Community/octopus-sdk-android)
and [iOS](https://github.com/Octopus-Community/octopus-sdk-swift) SDKs behind one TypeScript API.

<img src="https://raw.githubusercontent.com/Octopus-Community/octopus-sdk-android/main/docs/images/fullscreen.png" width="280" alt="The Octopus community feed, as rendered by the native Android SDK">

## What you get

- **Native UI, no webview**: the community screens are the native SDKs' own (Jetpack Compose on
  Android, SwiftUI on iOS), opened fullscreen with `openUI()` or embedded with the
  `OctopusUIView` component.
- **Your brand**: colors (single set or light/dark pairs), fonts, logo, icons, screen-state illustrations and top app bar,
  all passed to `initialize()`. See the [theming guide](./docs/theming.md).
- **Your accounts**: your app owns sign-in and connects its users through SSO with a JWT signed on your backend.
- **Nothing to host**: Octopus runs the backend and storage, the moderation, and the web dashboard
  for moderation, animation and analytics.
- **Hooks into your app**: unread-notification count, typed SDK events, URL and profile-tap
  interception, push notifications and custom analytics events.

## Requirements

### Compatibility table

| React Native version(s) | Android       | iOS   | Old arch | New arch      | Octopus native SDK          |
| ----------------------- | ------------- | ----- | -------- | ------------- | --------------------------- |
| v0.81.x (tested 0.81.4) | 7.0+ (API 24) | 15.1+ | ✅       | Interop layer | Android 1.16.1 · iOS 1.16.0 |

* Older React Native versions (e.g. v0.78+) may work but are untested
* New architecture is supported via the React Native interoperability layer
* The minimum iOS and Xcode versions are the ones React Native itself requires, so they move with
  the React Native version you use
* Other requirements:
  * **Android**: Kotlin 2.x, `compileSdk` 36+ and Android Gradle Plugin 8.9.1+
  * **iOS**: Xcode 16.1+, CocoaPods with `use_frameworks!` and React Native's `spm_dependency`
    helper, present in every React Native 0.75+ app (see below)
* Package `MAJOR.MINOR` tracks the native SDKs (1.13.x wraps native 1.13.x), so a breaking
  TypeScript change can ship in a minor; each one is documented in [MIGRATING.md](./MIGRATING.md).
  Details in the [integration guide](./docs/integration-guide.md#versioning).

## Installation

```sh
npm install @octopus-community/react-native
```

**iOS**: `pod install` fetches the native Octopus SDK as a Swift package
([`octopus-sdk-swift`](https://github.com/Octopus-Community/octopus-sdk-swift), at the exact
version this package pins) and attaches it to the `OctopusReactNativeSdk` pod through React
Native's `spm_dependency` helper — no Octopus pod comes from CocoaPods trunk. Your `Podfile` must
load `react-native/scripts/react_native_pods.rb`, as every React Native and Expo template does,
and Xcode resolves the package on the first build, so the build machine needs access to
`github.com`. Link the pods as static frameworks, the configuration the example app is built and
tested with, then run `pod install`:

```ruby
# Podfile
use_frameworks! :linkage => :static
```

CocoaPods applies this to every pod of the target. `pod install` then warns that `OctopusReactNativeSdk` uses Swift packages with static linking and
suggests dynamic frameworks: the example app builds and runs with static frameworks, so the
warning needs no action.

**Expo**: set the same option through `expo-build-properties`:

```json
["expo-build-properties", { "ios": { "useFrameworks": "static" } }]
```

### Installing with Swift Package Manager (experimental, RN >= 0.87)

React Native 0.87 adds an experimental SwiftPM integration. Install this npm package
as usual, then run the setup command in your app:

```sh
cd ios
npx react-native spm --deintegrate
```

Open your app's `.xcodeproj` and build. React Native autolinks the root `Package.swift`,
which resolves `Octopus` and `OctopusUI` at the same exact version as the podspec.
SwiftPM uses Swift 6 tools; the bridge has separate Swift and Objective-C targets.
Run `npx react-native spm` once after a fresh clone or in CI before building. The
manifest depends on React Native's generated app-local headers package and is intended
for RN autolinking, rather than adding the wrapper directly through Xcode's package UI.
See the [React Native setup instructions](https://reactnative.dev/blog/2026/08/11/react-native-0.87#experimental-swift-package-manager-support-for-ios).

This path is experimental and is not recommended for production by React Native.
CocoaPods remains supported through the existing podspec and installation steps above.

## Quickstart

```tsx
import { Button } from 'react-native';
import { initialize, openUI } from '@octopus-community/react-native';

// 1. Once, at app start. Your app owns sign-in; configure the token provider described in the SSO guide.
initialize({
  apiKey: 'YOUR_API_KEY',
  connectionMode: { type: 'sso', appManagedFields: [] },
}).catch(console.error);

// 2. Open the community from anywhere in your UI.
export function CommunityButton() {
  return <Button title="Community" onPress={() => openUI()} />;
}
```

To connect your users, register the host login callback and a backend token provider, then call
`connectUser` after sign-in. Follow [Single Sign-On](./docs/integration-guide.md#single-sign-on-sso): the JWT is signed on
your backend ([how](https://doc.octopuscommunity.com/backend/sso)), and `connectUser` rejections
must be handled ([error codes](./docs/integration-guide.md#handling-a-refused-connection)).

Register `useUserTokenProvider` or `addUserTokenRequestListener` **before** calling
`connectUser`: a token request emitted while nothing is listening is dropped. An unanswered
token request fails after a fixed **60 s**; this timeout is not configurable.

On iOS, when nothing is connected yet, the native SDK can fall back to an anonymous
connection after the timeout and resolve `connectUser` instead of rejecting with
`TOKEN_REQUEST_TIMEOUT`. A resolved promise does not guarantee that your user is authenticated.

Initialization also accepts optional `theme`, `ui`, `topAppBar`, `apiServer`, and
`appManagedAudioSession` settings; see [`InitializeParams`](./docs/api/interfaces/InitializeParams.md).
`appManagedAudioSession` defaults to `false` and has no effect on Android. On iOS, set it to
`true` when your host app owns `AVAudioSession`: the SDK leaves its configuration and activation
to your app during community video playback. Community switches, including after `stop()`,
retain the value from the last successful `initialize()` call.

To open the post editor with profile-tap interception, use
`openUI({ initialScreen: { type: 'createPost' }, interceptProfileTaps: true })`.
`navigateToOctopusCreatePost(prefilledPost?)` accepts prefill fields only. Every initial
screen (post, group, activity, profile or editor) is the navigation root, with no main feed
underneath, on Android as on iOS. Its back icon closes the fullscreen UI; on Android, so does
system back. An initial editor also closes it when cancelled (after confirming any discard) or
after a successful publish. In an embedded `OctopusUIView`, these actions fire
`onBackRequested` so the host can dismiss its own view. On Android, an embedded view without
`onBackRequested` keeps the main feed under a non-editor initial screen, so system back still
reaches the host.

On Android, an embedded `OctopusUIView` whose main feed shows a leading icon (`showBackButton`
or `navBarLeadingAction`) and that has an `onBackRequested` handler forwards system back on
that feed to `onBackRequested`, exactly like tapping the icon. This holds whether the host
screen is pushed or presented as a modal.

## Retaining an embedded view in a tab

On Android, pass `isVisible={false}` to an `OctopusUIView` while its tab is inactive
or a host screen covers it. Hiding a mounted view with opacity alone leaves its
native system Back handlers active. The prop pauses the view's lifecycle without
discarding its navigation stack; set it back to `true` when the view becomes active.
It defaults to `true` and is a no-op on iOS.

With React Navigation, bind `isVisible` to the route's focus. The SDK does not
read your navigator's state: an unfocused route can remain attached and laid out,
especially in a tab navigator with `detachInactiveScreens={false}`. Attachment,
opacity and the app's foreground state cannot tell the SDK which route is active.

```tsx
import { useIsFocused } from '@react-navigation/native';
import { OctopusUIView } from '@octopus-community/react-native';

function CommunityScreen() {
  const isFocused = useIsFocused();
  return <OctopusUIView isVisible={isFocused} style={{ flex: 1 }} />;
}
```

Use this screen as the tab or stack route. When another route covers it, focus
becomes `false`, so Android Back acts on the visible host route. Returning to the
community restores its existing navigation stack. React Navigation belongs to
the host app; the SDK does not require it as a dependency.

For a custom tab or overlay that does not change route focus, derive visibility
from your own active tab and overlay state:

```tsx
<View
  style={{ flex: 1, opacity: communityIsActive ? 1 : 0 }}
  pointerEvents={communityIsActive ? 'auto' : 'none'}
  accessibilityElementsHidden={!communityIsActive}
  importantForAccessibility={communityIsActive ? 'auto' : 'no-hide-descendants'}
>
  <OctopusUIView isVisible={communityIsActive} />
</View>
```

Keep the view mounted in the same position in your layout tree. The host still owns
visual visibility, touches and accessibility. React Native `Modal` intercepts Android
Back through `onRequestClose`; this prop does not forward that press to the embedded
native navigation stack. A sheet built with `Modal` has the same limitation.

## Sample app

The [`example/`](./example) app exercises the whole SDK surface: SSO and Octopus sign-in,
theming, fullscreen and embedded display, events, push and groups. From the repository root:

```sh
yarn                                  # install the library and the example app
cp example/.env.dist example/.env     # then set OCTOPUS_COMMUNITY_API_KEY
yarn example android                  # iOS: yarn example ios:pod && yarn example ios
```

You need an API key: [request a sandbox key](https://doc.octopuscommunity.com/getting_started#1-get-an-api-key)
with the form in the Octopus Developer Guide. Left unset, `OCTOPUS_API_HOST` points the sample at
the Octopus demo backend; a key issued for production needs `OCTOPUS_API_HOST=api.8pus.io`. The
[example README](./example/README.md) covers the other variables and the first iOS run
(`bundle install`).

## Reading this SDK with an AI assistant

The React Native SDK sources are public, and every file has an absolute URL your coding assistant
can open, including assistants that only follow links they have already seen (claude.ai,
ChatGPT):

- [Source index for this SDK](https://doc.octopuscommunity.com/source-index/react-native.md) — entry
  points first, then one page per directory with a plain-text URL for every source file, pinned
  to the latest indexed release.
- [Documentation index](https://doc.octopuscommunity.com/llms.txt) — every guide page as Markdown.

Paste one of these URLs into the conversation to point the assistant at the code. Assistants with a
shell (Claude Code, Codex, Cursor, Copilot) can also clone this repository or read the package
sources on your machine: `node_modules/@octopus-community/react-native/` (TypeScript in `src/`,
native bridges in `android/` and `ios/`).

## Links

- [Octopus Developer Guide](https://doc.octopuscommunity.com/): concepts, SSO backend setup, the
  [React Native setup guide](https://doc.octopuscommunity.com/SDK/sso?platform=react-native)
- [Integration guide](./docs/integration-guide.md): feature map, SSO and connection errors,
  display modes, theming, versioning, troubleshooting
- [API reference](./docs/api/README.md) · [Theming](./docs/theming.md) ·
  [Push notifications](./docs/push-notifications.md) · [Sync follow groups](./docs/sync-follow-groups.md)
- [CHANGELOG](./CHANGELOG.md) · [MIGRATING](./MIGRATING.md) · [Contributing](./CONTRIBUTING.md)

Other Octopus SDKs: [Android](https://github.com/Octopus-Community/octopus-sdk-android) ·
[iOS](https://github.com/Octopus-Community/octopus-sdk-swift) ·
[Flutter](https://github.com/Octopus-Community/octopus-sdk-flutter) ·
[Unity](https://github.com/Octopus-Community/octopus-sdk-unity)

## License

Use of this SDK is governed by the [Octopus Community Mobile SDK License Agreement](LICENSE.md).
