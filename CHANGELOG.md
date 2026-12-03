# @octopus-community/react-native

## 1.16.1

### Patch Changes

- c7a013d: Android: bump the native SDK to 1.16.1. With a locale set through `overrideDefaultLocale`, opening the community no longer emits a `sessionStopped` SDK event followed by a second `sessionStarted`, and applying or changing the locale while the community is displayed keeps the screen's state.
- daf5d9b: Document where an AI coding assistant finds the public SDK sources: the per-platform source index on doc.octopuscommunity.com, the doc `llms.txt`, and the package copy in `node_modules`.
- c0bfece: Document the fixed, non-configurable 60 s SSO token-request timeout, the requirement to register a token provider before `connectUser`, and the iOS anonymous fallback that can resolve the promise after the timeout.
- a97202c: Await logout on iOS and prevent an earlier sign-in from reconnecting the user. Remove cached inline avatars on Android after logout or profile replacement, while keeping the stored avatar available across restarts. On both platforms, an open editor can immediately proceed unsigned after its signing listener is removed.
- b37e265: The iOS example builds with Xcode 27: pod targets that still declare a deployment target below the app's minimum are raised to it. Sample only.
- a97202c: Reconnect member and post listeners when switching communities on both platforms. Keep iOS subscriptions active after a failed reinitialization. On Android, reject member observations while stopped and release event registrations when the React runtime is destroyed.
- fb24945: Reject Android notification badge refreshes with `UPDATE_ERROR` when the native SDK reports a failure.
- a97202c: On iOS, retain embedded navigation when returning from fullscreen, restore the visible screen's link and profile tap handlers, and finish fullscreen dismissal before resolving `stop()`. On Android, limit the memory retained by theme images and resize remote logos and icons for their display slots.
- a97202c: Clear profile, group and connection state after stopping the SDK. Replay the current community's state to listeners added after a community switch.

## 1.16.0

### Minor Changes

- ffe4cd0: **Added:** `addCommunityAccessDeniedReasonListener` tells why the user cannot access the community, as a `CommunityAccessDeniedReason` (`'notInCohort'`, `'communityTemporarilyDisabled'`, `'communityClosed'`, `'memberExcluded'`, `'accountBanned'`, `'accountDeleted'`, `'unknown'`), or `null` when the access is granted or not known yet. Like `addHasAccessToCommunityListener`, register it before `initialize()` when the first value matters. A reason a newer native SDK adds is reported as `'unknown'`. With `'accountDeleted'`, your app can disconnect the member on its side; `connectUser` keeps reporting a banned member as banned.

  **Added:** the `'communityAccessDenied'` `ScreenType`, reported by the `screenDisplayed` SDK event when the access denied screen is displayed, on Android and iOS. This screen was reported as `'unknown'` before; a `Record<ScreenType, …>` or an exhaustive `switch` over `ScreenType` needs the new member.

  **Changed:** native 1.16 replaces the community with a dedicated screen when the user cannot access it: an icon, a title for the reason and the server's message. A banned member reads which policy they broke and who to contact; a member whose account was deleted can access the community again from the screen. On iOS, the `profile` initial screen of `openUI` and `OctopusUIView` no longer uses the native `OctopusProfileScreen`, deprecated in native 1.16: it opens `OctopusHomeScreen` on its `.profile` initial screen, which, like every initial screen, shows the access denied screen.

- 8f4567b: **Added:** With native SDK 1.16.0, community-data lookups and observations return the member's total points in `OctopusGamification.score` on Android and iOS. A total of zero is returned as `0`. The score is `null` when the server omits the total. The entire `gamification` field is `null` for profiles tagged as admins or when gamification is disabled.
- 6a5b84b: **Added:** a post carries up to 10 photos (`OCTOPUS_POST_MAX_IMAGE_COUNT`).
  - `OctopusPrefilledPost.imageUris` prefills the editor with several photos, in display order, for `navigateToOctopusCreatePost` and the `createPost` initial screen of `openUI` and `OctopusUIView`. Blank entries are dropped. More than 10 are refused with the new `OctopusPrefilledPostTooManyImagesError` (`max`, `count`), which carries no `code`: `isNavigateToOctopusCreatePostError` returns `false` for it, so an exhaustive `switch` over `NavigateToOctopusCreatePostErrorCode` keeps compiling. `navigateToOctopusCreatePost` rejects with it; `openUI` and `OctopusUIView` throw it synchronously, like their other `initialScreen` checks.
  - `ClientPost.medias` attaches several local or remote images to a post created by `fetchOrCreateClientObjectRelatedPost`. More than 10 are refused by the native SDK with `CLIENT_POST_ERROR`, before the post is created.

  **Deprecated:**
  - `OctopusPrefilledPost.imageUri`, replaced by `imageUris`. It still works as a one-element `imageUris`; setting both `imageUri` and a non-empty `imageUris` is refused with a plain `Error`.
  - `ClientPost.attachment`, replaced by `medias`. It still works; setting both `attachment` and a non-empty `medias` makes `fetchOrCreateClientObjectRelatedPost` reject with `INVALID_ARGS`, before any native call.

  See the 1.16.0 section of `MIGRATING.md`.

- 6a5b84b: Bump the wrapped native Octopus SDKs to **1.16.0** on both platforms (Android from 1.15.3, iOS from 1.15.1). The native SDKs bring posts with several photos and a fullscreen photo viewer.

  **Android build requirement:** the native Android SDK 1.16 compiles against Android 16 (API 36), so Android host apps now need `compileSdk` 36 or later and Android Gradle Plugin 8.9.1 or later. React Native 0.81 projects created from its template already use both; `minSdk` stays at 24 and no `targetSdk` change is required. See the 1.16.0 section of `MIGRATING.md`.

  Other changes the native SDKs bring to the community screens, with no TypeScript change (see the native [Android](https://github.com/Octopus-Community/octopus-sdk-android/releases/tag/v1.16.0) and [iOS](https://github.com/Octopus-Community/octopus-sdk-swift/releases/tag/v1.16.0) release notes for the full list):
  - **Informal tone per language.** A community can address its members informally ("tu" rather than "vous"), language by language, from its settings. On Android, a host that overrides member-addressing strings must now override both their `_formal` and `_informal` resources (see the 1.16.0 section of `MIGRATING.md`).
  - **Photos.** The fullscreen viewer swipes between a post's photos, and a pinch zooms inline on photos and videos.
  - **Feeds.** A compact one-line post footer, short timestamps ("8m", "3h", "2d"), and the translation toggle sits above the translated content.
  - **Access and sessions.** A closed community pauses the SDK's calls until it reopens; on Android, an expired member session falls back to a guest until `connectUser` is called again.
  - **Nickname choice.** Members can close the nickname choice screen and return to their draft.
  - **Android alignment with iOS.** Denying community access pops the Octopus screens pushed over the community to show the access denied screen (your app's screens are never popped); the default palette and navigation bar title styling match iOS, with your theme overrides keeping priority; and a call-to-action button alone no longer shows the "see original" toggle.
  - **Slovak** translations.

- 423b601: Add an optional per-call `tokenProvider` to `fetchOrCreateClientObjectRelatedPost`. Concurrent calls route signing requests to their own provider, released when the call ends. Calls without a provider keep using the global bridge-share token listener.
  In TypeScript, point-free callbacks such as `.map(fetchOrCreateClientObjectRelatedPost)` should become `.map((p) => fetchOrCreateClientObjectRelatedPost(p))` so the array index is not passed as the optional `tokenProvider` (see the 1.16.0 section of `MIGRATING.md`); non-function values keep using the global listener at runtime.
- da4a66e: **Added:** the button labels of a bridge post and of a prefilled post's call to action can be given per language, with the new `OctopusLocalizedText` (`OctopusLocalizedText.perLanguage(texts, defaultLanguage)` or `OctopusLocalizedText.autoTranslated(text)`). Languages are BCP 47 tags (`'en'`, `'pt-BR'`, `'zh-Hant-TW'`), sent as given: the bridges only read an underscore as a hyphen (`'pt_BR'` is `'pt-BR'`), the same on Android and iOS. A reader whose language is listed sees that label as is; any other reader sees an automatic translation of the default language's label.
  - `ClientPost.viewObjectButton` for `fetchOrCreateClientObjectRelatedPost`. Like the rest of the content, it is taken when the post is created only.
  - `OctopusPostCTA.localizedLabel` for `navigateToOctopusCreatePost` and the `createPost` initial screen of `openUI` and `OctopusUIView`.

  The wrapper does not check a per-language label: the native SDKs validate it when the call reaches them, the same way on Android and iOS. A refused one rejects with one of five new codes, added to `ClientPostErrorCode` and `NavigateToOctopusCreatePostErrorCode`: `LOCALIZED_TEXT_EMPTY_TEXTS`, `LOCALIZED_TEXT_BLANK_TEXT`, `LOCALIZED_TEXT_EMPTY_LANGUAGE`, `LOCALIZED_TEXT_DUPLICATE_LANGUAGE` and `LOCALIZED_TEXT_DEFAULT_LANGUAGE_MISSING`. `ClientPostError` and `NavigateToOctopusCreatePostError` gain an optional `languageCode`, set when the reason names a language. An exhaustive `switch` over either code union needs the new members.

  **Deprecated:**
  - `ClientPost.viewObjectButtonText`, replaced by `viewObjectButton`. It still works, as an auto-translated label; setting both makes `fetchOrCreateClientObjectRelatedPost` reject with `INVALID_ARGS`, before any native call.
  - `OctopusPostCTA.label`, replaced by `localizedLabel`. It still works as an auto-translated label. Setting both is refused with a plain `Error` before any native call.

  **Type-level change:** `OctopusPostCTA.label` is now optional. Code that reads it needs `?? ''` or a narrowing check.

  **Example:** the bridge and create-post scenarios take per-language labels: a switch, a default label with its language (prefilled `en`) and any number of language and label rows.

  See the 1.16.0 section of `MIGRATING.md`.

- b8ff57d: Add optional `post.imageTapOpensPost` and `post.groupNameTapOpensGroup` flags to the debug content-options override, both defaulting to `false`. Forward them to both native SDKs and add sample presets for image taps, group-name taps, and both together.

### Patch Changes

- 88cb963: Add Android-only `theme.fonts.navBarTitle` with optional `fontFamily` (host `res/font/` resource name) and `fontSize: { size }` (positive sp). Each property overrides only that part of the bar's current title style, including any existing global font settings. An unresolved font logs a native warning, keeps the current family and still applies a requested size. Logos and back/close buttons are unchanged. On iOS this option is ignored; titles follow the host app's navigation bar appearance.

  The main-feed title honours this style with native Android SDK 1.16 or later. An explicit non-empty home text title (`topAppBar.title` or the `navBarTitle` prop of `<OctopusUIView>`) now takes precedence over a theme logo on Android, matching the iOS bridge; an empty one keeps the logo. Without a theme logo, an empty home title now shows the default title instead of an empty bar, also matching iOS: passing `""` no longer hides the title on Android.

- e3e48d9: Cancel pending Android sign-in and token requests when the session ends or React Native reloads, so an earlier avatar load cannot sign in to a new session. Document how to bind retained embedded views to React Navigation route focus to keep hidden screens from handling Android Back.

  Preserve pending sign-in when initialization repeats the same configuration. Keep logout cancellation errors consistent across platforms and let overlapping logout calls complete reliably.

  Wait for pending logout before signing in another user, and ensure a later logout disconnects that new user instead of reusing an earlier session's logout.

  Allow sign-in after a failed logout while still reporting the logout error to its caller.

- 677be92: When the `openUI` `onBackRequested` callback throws, the bridge now logs only the error's `name` and `message`, like the other host callbacks, instead of the whole error object with its extra fields and nested causes.
- 4359a46: On iOS, declining a bridge share signature now sends the prefilled post unsigned, as Android already did, instead of failing the publish in the editor. When the `useBridgeShareTokenProvider` / `addBridgeShareTokenRequestListener` callback returns `null`, throws, or does not answer within 60 seconds, the server decides on both platforms: a community that allows member pictures publishes the post with its images, one that forbids them refuses it and the editor shows an error. Return a token for every share that must be published in a community that forbids member pictures. The bundled native iOS SDK 1.16 brings the unsigned send.
- 8dd125d: The example app adds a scenario that detaches and re-attaches an embedded community view repeatedly inside a native-stack navigator. Sample only.
- 6a5b84b: Example: the create-post scenario prefills with `imageUris`, offers a "10 bundled photos" attachment and an "11 bundled photos (refused)" preset that shows the too-many-images error, and the bridge scenario gains a "Random product" preset creating a fresh post with a remote and a bundled photo through `medias`. Sample only.
- 36337d4: iOS: `overrideDefaultLocale` no longer crashes the app while the community UI is shown, in Swift 6 builds of the native SDK (the experimental Swift Package Manager install; from 1.16.0, every install builds it this way, since the pod fetches the native SDK as a Swift package). The call now reaches the native SDK on the main thread, and its promise resolves once the locale is applied.
- b44f530: iOS: the native Octopus SDK is now fetched with Swift Package Manager instead of CocoaPods
  trunk, which stops accepting new publications on December 2, 2026. The podspec attaches the
  `octopus-sdk-swift` package (same exact version as before) to the `OctopusReactNativeSdk` pod
  through React Native's `spm_dependency` helper, so a standard React Native or Expo app keeps
  its CocoaPods setup and only re-runs `pod install`. The `OctopusCommunity*` pods are no
  longer installed. MIGRATING.md lists the setups that need an edit.
- e2249d4: A post text no longer has a 10-character minimum: one visible character is enough, so a member can publish "Bravo !". `ClientPost.text` is now documented as at least one visible character and at most 5000, and `TEXT_TOO_SHORT` stays in `NavigateToOctopusCreatePostErrorCode` so exhaustive switches keep compiling. The bundled native SDKs 1.16 accept it.
- de8c51e: Add `theme.icons.content.translation` to customize the "See original" / "See translation" toggle icon of translated posts, comments and replies on Android and iOS. The example's custom icon set exercises this slot.

## 1.15.3

### Patch Changes

- 5401eee: Android: no longer adds an empty band above the community top bar on devices with a display cutout when the view is hosted in a modal or sheet.
- ad1fe0a: Android: bumps the native Android SDK to 1.15.3. `sessionStopped` now fires when the community UI is closed or hidden, as on iOS: closing the screen that renders `<OctopusUIView>`, or hiding a retained one with `isVisible={false}`, ends the session, and a retained view that is hidden this way or detached no longer starts a session before it is shown. Navigating inside the community keeps the session, and it still stops when the app goes to the background and starts again on return. Calling `initialize()` again with an unchanged configuration while `<OctopusUIView>` is mounted no longer restarts the native SDK, which could crash the app (`Can't get Koin scope ... is closed`).
- 034b423: On Android, a missing `connectionMode` now rejects with the same message as iOS: `Failed to initialize Octopus SDK: Connection mode is required` from `initialize` and `connectionMode is required` from `switchCommunity` (codes unchanged). It used to reuse the message for a removed or unknown mode, which still applies when `connectionMode.type` is not `'sso'`. Only untyped JavaScript callers can reach this. `MIGRATING.md` now also covers the 1.15.0 Android `fetchCommunityData` rejection with `SERVER_ERROR`.
- fbd9f5e: An unknown `initialScreen` type that reaches the native module directly is no longer copied into the Android Logcat or iOS console warning; the warning now says "unknown type" and the UI still falls back to the main feed.
- a95432b: Bump the wrapped iOS SDK from 1.15.0 to 1.15.1 (iOS). On iOS 15+, when the community home screen (every initial screen but `profile`) reaches the bottom edge of a window with no bottom safe area — a device with a home button and no tab bar below the UI, or a floating iPad window — the native SDK now adds 16 pt on top of the bottom inset it is given, so the "Write a post" button and the profile bubble no longer touch the edge; nothing changes above a tab bar, host bottom chrome, the bottom of a sheet or a home indicator. On such a device this adds to `bottomSafeAreaInset`, including the 10 pt default of an embedded `<OctopusUIView>` and an explicit `0`. Also fixed natively: apps that opt out of the glass effect on iOS 26+ get an opaque navigation bar, pinned tabs and bar buttons, and a background behind the floating Explore Groups button; the groups list and profile edition navigation bars keep the community background instead of turning white; the Comment and Reply icons no longer bounce when the app returns to the foreground; text typed in multi-line fields follows a switch to dark mode immediately; the Report and Block menu icons stay red under a host tint; images open in zoom from a profile's Comments tab; and repeated images no longer go blank.
- fea269c: Docs: `bottomSafeAreaInset` no longer says `0` or an absent fullscreen value reserves nothing on iOS without qualification; both now point to the 16 pt native margin of iOS 1.15.1 on a window with no bottom safe area, which applies to the community home screen and not to `initialScreen: { type: 'profile' }`. `OctopusUIView`'s `onBackRequested` says that cancelling a root editor calls it after any discard confirmation, and `addUserTokenRequestListener` says what it logs when the token callback fails. Docs only.

## 1.15.2

### Patch Changes

- b18dd7f: Android: every `initialScreen` (post, group, activity, profile) is now the navigation root, as on iOS, both in `openUI` and in an embedded `OctopusUIView` that sets `onBackRequested`. The back icon and system back on that screen call `onBackRequested` (embedded) or close the UI (`openUI`), instead of revealing the main feed underneath. An embedded view without `onBackRequested` keeps the previous behaviour. The root screen also no longer goes blank while the host dismisses it.
- e01014c: Bump the wrapped Android SDK from 1.15.0 to 1.15.2: reopening the community after closing it no longer crashes, and the "Illegal activities or products" report reason now reaches moderation instead of being filed as spam (Android). iOS stays on 1.15.0.
- eb50e50: Remove unused private Android helpers (`parseColor`, `parseFontsConfig`, `parsePreProcessedFontsConfig`, `extractResourceNameFromUri`). Internal cleanup, no behavior change.
- b18dd7f: Android: on the main feed of an embedded `OctopusUIView` that shows a back or close icon (`showBackButton` or `navBarLeadingAction`) and has an `onBackRequested` handler, system back now calls `onBackRequested`, just like tapping the icon. Before, system back did nothing there when the host screen was presented as a full-screen modal.
- ee38fe0: Redact sensitive bridge logs, protect Android close broadcasts, clarify profile-picture failures and improve system-bar contrast.
- 592386e: Example: the Scenarios "Tab" and "Full screen" launch buttons no longer change the Settings display mode, so the Community tab keeps opening the way Settings says. Sample only.
- f07d754: iOS: an `OctopusUIView` with `showBackButton` or `navBarLeadingAction` now closes only through `onBackRequested`. Publishing from a root post editor (`initialScreen: { type: 'createPost' }`) calls `onBackRequested`, as on Android, and the `postCreated` event is still emitted. The SDK no longer adds its own "Close" button to the root screen, and never dismisses or pops the screen hosting the view, such as a React Navigation modal.
- 14baeba: The npm package no longer ships TypeScript declarations for the repository's own maintenance scripts (`lib/typescript/scripts/`). Nothing imported them; the package's public types are unchanged.

## 1.15.1

### Patch Changes

- 9f6ec35: Document how to intercept profile taps when the post editor is the first screen: `openUI({ initialScreen: { type: 'createPost' }, interceptProfileTaps: true })`. The `navigateToOctopusCreatePost()` shorthand takes no interception option.
- 9f6ec35: Make an initial Android post editor the navigation root in fullscreen and embedded views. Cancelling, pressing system back, or publishing successfully now leaves through the root back callback instead of revealing the feed. Also open a blank editor when `navigateToOctopusCreatePost()` is called without prefill.
- 38ac695: Fix Android embedded content overlapping the status bar, keeping its close button accessible without host padding. Apply only the top system-bar area that overlaps the view, so existing host safe-area padding is not added twice.
- 38ac695: Fix an Android embedded view crash when returning from a host screen. Keep embedded navigation and ViewModels alive across temporary detachment, and release them when React removes the view.
- b56eeee: Read the Prettier options in ESLint from `package.json` instead of a duplicated copy in `eslint.config.mjs`. Development tooling only.
- 258bbed: Enable the Gradle build cache in the example's Android build, so unchanged tasks are restored instead of re-run. Sample only.
- 1dc8004: Remove two unused example components (`ConfigSummaryCard`, `ServerStateCard`) and the example's unused `jest.config.js`; the root Jest config already runs the example's tests. Sample only.
- 56cf453: Improve example navigation, presentation recovery, accessibility, and dark theme controls. Sample only.
- 85fb0d5: Mark the generated `docs/api/` reference as `linguist-generated` so GitHub collapses it in diffs. Development tooling only.
- 4f4f98f: Add `scripts/bumpNativePins.mjs`, which moves the native SDK pins (Gradle property, podspec, Swift package manifest, README badges and table) in one step and refuses a malformed version or a broken `MAJOR.MINOR` lockstep without writing anything. Development tooling only.
- e353afb: Development tooling only.
- 72036ca: Let CI skip an unchanged native build of the example: write `google-services.json` before the turbo cache probe so it stays a hashed build input, and leave the runner-specific `.xcode.env.local` out of the iOS hash. CI only.

## 1.15.0

### Minor Changes

- 8d2c85a: Bump the wrapped native Octopus SDKs to **1.15.0** on both platforms (Android from 1.14.2, iOS from 1.14.0), and add the native 1.15 debug configuration APIs: optional text for image posts, forced nickname choice and its config snapshot, the `common.clearText` icon override, and community consent wordings with their config snapshot.

  Declare the React Native SDK family with the wrapper package version on initialization and community switches. Android community-data lookups now reject with `SERVER_ERROR` on native failures and resolve `null` only when a member is unknown, matching iOS. Correct the retired settings-screen event documentation and migration link, and document the reacting-members lookup deferral pending iOS support.

- 8d2c85a: **Breaking — the `octopus` connection mode is removed.** Authentication is now SSO-only, following the native SDKs 1.15, which removed Octopus-owned authentication.

  **Removed:** `connectionMode: { type: 'octopus', deepLink? }` from `initialize` and `switchCommunity`, together with Octopus-owned email Magic Link sign-in and the native account settings, account deletion and logout screens. `connectionMode` stays required and accepts only `{ type: 'sso', appManagedFields: [...] }`; a caller still passing the removed mode is rejected with `INITIALIZE_ERROR` or `SWITCH_COMMUNITY_ERROR`, without falling back to SSO.

  To migrate, pass the SSO object, handle the host login callback, and call `connectUser` with a backend token provider registered through `addUserTokenRequestListener` or `useUserTokenProvider`. The example no longer offers an authentication-mode selector. Before/after code is in the 1.15.0 section of `MIGRATING.md`.

### Patch Changes

- 8d2c85a: Android: keep the 1.14 horizontal slide between SDK screens. Native Android 1.15 lets SDK screens
  inherit the host `NavHost` transitions, and the bridge's `NavHost` sets none, so they would have
  cross-faded instead of matching the iOS navigation push. No JavaScript or bridge API change.
- 54de12d: Android: stop forwarding the deprecated `profile.emptyNotifications` icon to the native notifications icon group, where it had no visible effect. As on iOS, an empty notification list draws `screenStates.emptyNotifications`.
- b4c20aa: Fix Android `OctopusUIView` crashing inside React Native modals and sheets when their window does not supply a ViewModelStoreOwner. Preserve owners provided by the host view tree and fall back to the host Activity for missing view-model and saved-state owners.
- fd4035e: Keep the embedded Android community's navigation stack when React Native temporarily
  detaches and re-attaches its native view, while pausing its system back handling during
  detachment. Dispose the retained composition when React Native unmounts the view or the
  host Activity is destroyed.
- b5e3a2c: Added the iOS-only `appManagedAudioSession` initialization option (default `false`). Set it to `true` to let the host app own `AVAudioSession` configuration and activation during community video playback. Community switches, including after `stop()`, retain the value from the last successful initialization. Android ignores the option.
- 69bbd25: Refresh the TSDoc caveats on icons and the activity screen for the native 1.14.x SDKs, note the platform decoder limits on inline HEIF/AVIF profile pictures in `connectUser`, and drop a `files` entry that pointed at a script that does not exist.
- 8d2c85a: **Deprecated:** the `settings.account`, `settings.logout` and `settings.deleteAccountWarning` icon slots, matching both native SDKs 1.15. The screens that drew them were removed with Octopus-owned authentication, so they remain accepted for compatibility but have no visible effect on either platform; they will be removed in a future major version together with the native SDKs. The TSDoc caveats on the other icon slots are re-checked against the native 1.15.0 sources, and `settings.help`, which neither native 1.15 SDK draws, now says so.
- 39c3c47: Deprecate the five legacy empty-state icon slots: `content.post.emptyFeedInGroups`,
  `content.post.emptyFeedInCurrentUserProfile`, `content.post.emptyFeedInOtherUserProfile`,
  `content.comment.emptyFeed` and `profile.emptyNotifications`. They remain accepted for
  compatibility but have no visible effect on either platform. They will be removed in
  a future major version together with the native SDKs. Use
  `theme.icons.screenStates.emptyContent` for empty post and comment lists, and
  `theme.icons.screenStates.emptyNotifications` for empty notification lists instead.
- 87d188a: Persist the example app's Community presentation preference, preserve its navigation across tab switches and host callbacks, and route notification taps once after startup. Sample only.
- 3d2b2f1: Allow the host Edit profile screen to edit nickname and bio as well as the avatar through `connectUser`, retaining previous host profile values when editing a single field. Host app integration can configure the SSO app-managed fields on restart, keeping only the avatar managed by default. Restart preserves the host connection when the managed fields are unchanged; changing them disconnects the user before applying the new set. The editor honors the requested field and keeps community-managed fields read-only with an explanation. Sample only.
- 87d188a: Wait for the internal feedback sheet to finish closing before routing a notification tap in the example app. Sample only.
- fca9ff3: The sample now answers the SDK's host callbacks with real host screens instead of routing through Settings: `loginRequired` opens a host "Sign in" screen (SSO connect, visible error, back to the community on success), `editUser` opens a host "Edit profile" screen that saves the avatar through `connectUser`, and `navigateToProfile` opens the host "Client profile" screen, now showing the known host account data. Back preserves the embedded Community tab or Scenarios preview; it reopens the fullscreen community only when fullscreen mode is selected and the callback came from outside the Scenarios preview, after a successful SDK close. Sample only.
- 55e04f0: Document scene reconnection and inbound URL forwarding in the iOS example, and log scene setup failures instead of returning silently. Sample only.
- beea32e: Adopt the UIScene life cycle in the iOS example app, which apps built with the iOS 27 SDK (Xcode 27) require. Sample only.
- 555e717: Ship the A3 launcher icon on the example app: the Octopus app symbol with its three dots and the React logo, as Android vector layers with a themed monochrome layer, legacy and Play Store rasters, and an opaque iOS app icon. Sample only.
- cc5df3e: Mask the API key wherever the example app shows, logs or copies it, and reflow its settings rows at large text sizes. Sample only.
- e300275: The example app's Metro cache key now includes the native SDK pin files, so a pin bump invalidates the internal-feedback Babel transform that injects both pins into `index.js` when `OCTOPUS_INTERNAL_FEEDBACK=true`, and its Theme panel gains a `70pt` bottom-inset preset that sits above a home-indicator iPhone's safe area. Sample only.
- 7f8289f: Align the Scenarios tab with the Android sample, add modal and sheet community containers, and expose the available bridge scenarios with outcome wording and live state. Sample only.
- 1dc5c2b: Keep example API keys out of error panels and console diagnostics, cover non-JSON key formats, and register pasted keys only when starting an SDK session. Preserve error names, codes and stacks in redacted logs, distinguish key provenance from community labels, and disable autofill for key inputs. Sample only.
- 2926623: Wait for iOS fullscreen dismissal, including any presented sheets, to complete before resolving `closeUI()`, so a host can present a React Native `Modal` immediately after `await closeUI()` without retrying. Concurrent close requests share the dismissal, including one already started by the SDK's back arrow. Android keeps its existing immediate resolution after requesting closure. Calls with no fullscreen UI keep their existing platform-specific result.
- 8fc0bc6: Bump the wrapped Android Octopus SDK to **1.14.2** (iOS stays on 1.14.0). A fix-only patch: a
  banned SSO user browsing as a guest now sees the ban before posting, commenting or opening a
  profile; SSO profile sync no longer overwrites the nickname; SSO login no longer fails on an
  avatar that cannot be encoded; concurrent `initialize()` / `stop()` calls are safe; and the
  gamification rules sheet shows once. No JavaScript or bridge API change.
- 1f1722e: Fix profile picture parsing on Android and iOS (#318). Trim surrounding whitespace before recognizing HTTP/HTTPS URLs case-insensitively. URLs require a host and URL-encoded paths. Accept canonical standard base64 with an optional image data URI prefix, missing padding or line breaks. URL-safe base64 is rejected; the bridge imposes no base64 size limit. Decoded base64 must be recognized by the platform image decoder on both platforms, rather than a fixed image-signature list. Android local files, drawables (including vectors) and assets remain supported when readable, with decoding delegated to the native SDK. iOS validates local and remote bytes with its image decoder as well.

  Invalid picture syntax, undecodable base64 or missing/unreadable local inputs now reject `connectUser` with the existing `CONNECT_USER_ERROR` code before calling the native SDK, preserving the stored avatar. Android passes valid remote URLs directly to the native SDK without a bridge download. iOS still downloads remote bytes before connecting, and failed downloads, non-2xx HTTP responses or undecodable bytes reject with `CONNECT_USER_ERROR` before any avatar update. Android hosts must now handle a rejected connection for malformed picture inputs or unreadable local pictures, where Android previously kept the avatar silently. Empty and whitespace-only values still mean no picture. Android inline pictures use a content-hash cache URI, reused for identical data; a successful replacement removes the previous cached file.

- 5f1372d: Fix retained Android `OctopusUIView` instances consuming system Back while hidden. Set `isVisible={false}` for an inactive tab or covered host screen to cap the view's lifecycle at `CREATED` without losing navigation history. Hiding a resumed view sends `ON_PAUSE`/`ON_STOP`: Back handlers stop intercepting, video pauses, and gamification marks the screen as hidden. Showing it again follows the host lifecycle, sending `ON_RESUME` when the host is resumed and rerunning screen resume-driven refreshes. The example forwards its tab visibility to the community view. The prop defaults to `true` and is a no-op on iOS.
- cdfaaaa: Clarify the member activity screen, default colors and fonts for icons-only themes, the Android checkbox override caveat, and the embedded iOS keyboard threshold. Remove unused package file entries.
- d6ff068: Clarify automatic version pull request creation and the lint/type checks performed by pre-commit hooks in the contributor guide.
- cd8a781: Align the sample's shared controls, screen layouts and light/dark colour roles with the Android sample design system.
- 3d937d7: Refresh the example app with a three-tab shell, shared accessible design tokens, and platform launcher icons. The published SDK API and native bridge are unchanged.
- a0aa4cf: Add experimental iOS Swift Package Manager support for React Native 0.87 and later alongside the existing CocoaPods podspec. Both installation paths pin the same native Octopus SDK version.
- 07ec7fa: Harden the loading of `theme.logo` and `theme.icons`. One slow or failing image no longer holds back the others: the logo is applied as soon as it loads instead of waiting for every icon, and a remote image that cannot be reached falls back to its default after a short timeout (connect and read timeouts on Android, request and resource timeouts on iOS) instead of blocking every override. On iOS, an icon or logo downloaded from a URL (a Metro dev server or any remote `http(s)` source) is now drawn at the pixel density of its image source, where it used to appear two to three times too large. `initialize()` sends that density to the native side as `theme.iconOverrideScales`.
- af6bf9a: Document three platform gaps in the TSDoc and the theming guide: the iOS SDK does not read the `settings.account` / `settings.help` icon slots, the Android SDK never draws `profile.notConnected`, and on iOS a hardware keyboard can make an embedded `bottomSafeAreaInset` drop its band earlier than the value alone would suggest. Also note that a theme carrying only `icons` renders the SDK's default fonts. Documentation only, no behavior change.
- ab30936: Restrict launcher-test secret-scan exemptions to known synthetic values so unrelated secrets in the same file remain detectable. Development tooling only.

## 1.14.0

### Minor Changes

- bfb6801: Add four optional, Android-only theme colors — `gray100`, `gray200`, `gray300` and `gray700` on `OctopusColorSet` — that override steps of the native neutral ramp the community UI paints its surfaces, borders and secondary text with. Each mode of a `{ light, dark }` theme keeps its own grays; an omitted key keeps the native default, so existing themes render unchanged. iOS ignores them (its native ramp is not overridable).

  The example app now hands its dark navy ladder to the SDK through these keys, and its dark theme glows from the top-right corner: a brand-blue radial halo fixed behind a transparent header on every example-owned screen, never over the embedded community view. The Home action dock is no longer an opaque band in dark: it lets the page through, with a short fade where the list is clipped.

- 7bd58a5: Bump the wrapped native Octopus SDKs to **1.14.0** on both platforms (Android from 1.13.4,
  iOS from 1.13.2). The embedded community gains, with no JavaScript change: a "who reacted"
  list behind the reaction counters, a Comments tab on the profile and Activity screens, and
  empty / loading / error states with Retry on every list and detail screen. Android 1.14.0
  also fixes a crash when the notifications token is registered before `initialize()`, and
  makes links in feed bodies tappable. iOS 1.14.0 ships a privacy manifest, and its
  installation id now survives deleting and reinstalling the app (Android is unchanged) — see
  `MIGRATING.md` for the host-side follow-ups.
- 7b1d0d7: `PostCreatedEvent` gains a non-null `groupId`, the id of the group the post was created in,
  matching the field name of both native SDKs (iOS renamed it in 1.11).

  **Deprecated:** `PostCreatedEvent.topicId`. It still carries the same value as `groupId` on both
  platforms, so nothing breaks today; read `groupId` instead. It will be removed in a future major
  version.

- 01cc86a: Let hosts override the SDK icons through a new, optional `theme.icons` passed to `initialize()`
  (additive: a theme without it renders exactly as before). Groups and slot names follow the iOS SDK
  (`OctopusTheme.Assets.Icons`) and the bridge maps each one onto its Android counterpart; only slots
  both native SDKs expose are available, including single images and the `radio`, `checkbox` and
  `toggle` on/off pairs, which take both images or none. Every slot is optional and an absent one keeps the
  native default. Icons are tinted with the theme colors, reactions and screen-state illustrations excepted. An invalid value or
  an unknown key is dropped at `initialize` with a warning, the rest still applies. The native 1.14
  empty and failed-load illustrations are overridable through `screenStates`.

  The package's `exports["."]` now lists a `source` condition first, pointing at the TypeScript
  sources in `src/`. Only a toolchain that explicitly requests `source` resolves it; default React
  Native, Expo, Jest and TypeScript setups still resolve the built `lib/` output.

  The example app sends two action icon overrides and an empty-content illustration alongside its custom logo.

### Patch Changes

- da0e8f3: Stop a failed `updateColorScheme` from taking the host app down. The internal color-scheme
  manager only caught a _synchronous_ throw from the bridge, so a native rejection escaped as
  an unhandled rejection on a path nothing awaits — including the one a persisted appearance
  replays at every cold start (#257). The rejection is now logged through the SDK logger and
  swallowed, and the observers stay attached so the next appearance change retries.

  `updateColorScheme` also gained a failure path on both natives: a forced scheme that is
  neither `light` nor `dark` is rejected with `INVALID_ARGS` instead of being silently
  degraded to "follow the system", and iOS now resolves from inside the main-queue hop, once
  the interface-style override is actually on the hosting controllers.

- 1ce9bcb: Target default demo community content in the sample post, notification, member and group scenarios, with optional environment overrides. Sample only.
- dbab970: Make the Android hardware Back pop the sample's own navigation first: a Settings page, a Scenario route or the Config revisit goes back one level, a root tab returns to Home, and Back on Home backgrounds the app instead of finishing it. The embedded community still pops its own screens first. Sample only.
- d6b4575: Declare the sample's iOS export compliance in its Info.plist, so a TestFlight upload is testable without a manual compliance answer. Sample only.
- 9d5f6b9: Example app: links that name one setting now land on it — Config opens scrolled to the requested section, Scenarios opens the requested section, Community's Connect and the SDK's host callbacks land on Settings › Account, and Developer tools' Events log and Debug info open two distinct views. Wrong pointers in the Settings and Scenarios hints are fixed.
- ef5a671: Move the sample's Unified Profile override to Scenarios › Sign-in & user, as on Android: a collapsed "Unified Profile (exposeClientUserId)" section with "Use backend value" / "Force active" / "Force inactive", applied live without restarting the SDK, and a read-out of the effective flag. A profile tap now lands on a host "Client profile" screen showing `fetchCommunityData(clientUserId)`. Sample only.
- cd22478: Announce a new sample build with a snackbar carrying an Update action that starts the Play in-app update flow, instead of a toast pointing at Settings. Sample only, Android only.
- 23b0e8d: Make the Android hardware Back in the sample's in-app WebView behave like a browser tab: it goes back one page while the WebView has history, and closes the modal only once that history is empty. The app bar's close button still closes straight away. Sample only.
- a576f50: Docs: iOS frameworks must be linked statically (`use_frameworks! :linkage => :static`); the README no longer offers `:dynamic`, with which the first Octopus screen crashes on a missing resource bundle. Troubleshooting documents that crash and the gRPC link conflict with Firebase Firestore, fixed by the `gRPC-Swift.podspec.json` override from the native SDK repository. Docs only.
- 06f3713: `MIGRATING.md`: the 1.13.0 and 1.14.0 sections now carry their release numbers instead of
  "Unreleased". The 1.13.0 section states the `ScreenType` union break against the native
  **1.13.0** boundary that caused it, instead of against a pinned **1.13.2** that the per-platform
  pin policy has since made false for Android (1.13.3, #236). The 1.14.0 section adds the
  `PostCreatedEvent.topicId` deprecation and the iOS installation id that now survives a reinstall.
- 3e4722f: Bump the wrapped Android Octopus SDK to **1.14.1** (iOS stays on 1.14.0). A single-fix patch:
  stopping the SDK, switching community or initializing it again while it is still starting up no
  longer closes the app (present since native 1.12). No JavaScript or native API change.
- 9b6d92b: Rework the example app's dark theme on the octopuscommunity.com navy ladder: navy cards and inset surfaces instead of neutral greys, brighter text, blue-tinted badges, a stronger frame on the current-configuration block, and an explicit SDK background with a distinct `primaryLowContrast` container. The dark-mode halo is described with the gray-ramp change. Light mode is unchanged.
- dddbf55: Rework the README for a quick evaluation (requirements, quickstart, sample app) and move the detailed integration material to `docs/integration-guide.md`.
- e9a0545: Sample: scenario Customize mode with Reset to preset, "You will see" and Result zones, Copy log on the debug console, and optional Send feedback / Design reference rows (hidden unless configured).
- 006d02d: Android: the fullscreen UI now measures a translucent top-bar colour over the background it is
  drawn on before choosing light or dark status-bar icons, instead of ignoring its alpha. The
  light/dark crossover is now the exact WCAG value (0.1791 instead of 0.179), so a handful of
  opaque colours whose luminance sits between the two now get light icons, which contrast
  slightly better there.
- 826e727: Android: the fullscreen Octopus screen now colors the status and navigation bars from the resolved SDK theme, so bar icons stay legible when the app forces a theme opposite to the system one.

## 1.13.3

### Patch Changes

- d8a3694: Report the five `screenDisplayed` screens that both native bridges were flattening to
  `'unknown'`: `mainFeed` (with its `feedId`), `groups`, `groupDetail` (with its `groupId`),
  `otherUserPosts` (with its `profileId`), and — Android only — `activity`. `ScreenType` gains
  those five members and `ScreenInfo` a `groupId?`; nothing was renamed, narrowed or removed, so
  a host that already groups unmodelled screens under a catch-all keeps compiling.

  `'activity'` is the connected user's own Unified Profile activity screen. The native iOS SDK
  models no separate screen for it and reports `.profile`, so the same user action yields
  `'activity'` on Android and `'profile'` on iOS — named in the `ScreenType` TSDoc rather than
  flattened away, since flattening would discard what Android does know and would silently
  change tag the day iOS gains the case. The `groupDetail` native `source` is deliberately not
  bridged yet: the two platforms name it differently (`BRIDGE`/`COMMUNITY` against
  `clientApp`/`community`), which is a wire-naming decision of its own.

- 53276ce: Bump the pinned Android native Octopus SDK from 1.13.3 to 1.13.4. It carries two fixes for
  host apps:
  - The Octopus UI no longer brings the app down when Android re-creates a host activity from
    its saved task state — after a low-memory kill, for instance — before `initialize()` has
    run. It now logs a warning and renders nothing until the host initialises the SDK, then the
    content appears on its own. Apps that initialise before showing Octopus UI see no
    difference.
  - The SDK no longer fails at `initialize()` in a host app that minifies its release build.
    The Guava keep rules the SDK's gRPC transport needs at runtime now ship with the SDK
    itself, so there is nothing to add on the host side. Hosts that do not minify were never
    affected.

  The iOS pin stays on 1.13.2: neither fix has an iOS counterpart, and the two pins still share
  `MAJOR.MINOR`. No API change on either platform.

- 9454e18: Add an `onBackRequested` callback to `openUI()` and `openNotification()`, fired when the
  fullscreen UI leaves its root screen at the user's request — the top app bar's leading icon,
  or an equivalent SDK affordance routing through it. The fullscreen counterpart of the embedded
  `<OctopusUIView>` prop. The UI still closes itself, so the callback is a notification, not a
  delegation: no `closeUI()` needed, and a host that passes nothing keeps today's behaviour
  exactly. On iOS it is a best-effort signal: the community feed root always carries the SDK's
  own trailing Close button, which dismisses without notifying, whether or not a
  `navBarLeadingAction` is passed.

## 1.13.2

### Patch Changes

- fdf0359: Android: bump the wrapped native Octopus SDK to 1.13.3, which fixes `OctopusActivity` crashing
  on text-selection "process text" actions and on the fullscreen image viewer when
  `overrideDefaultLocale` is set. No native API change. iOS stays on 1.13.2 (no 1.13.3 was
  released there); the two native pins now only need to agree on `MAJOR.MINOR`, so a platform
  that needs a fix the other does not can be re-pinned on its own. The README compatibility
  table names each platform's pin instead of one shared number.
- 4d0ed0c: Fix the `OctopusUIOptions.bottomSafeAreaInset` TSDoc, which still described the absent-value
  behaviour of an embedded `<OctopusUIView>` as Android-only. Since 1.13.1, iOS applies an
  additional 10 pt when the option is left out, and an explicit `0` still reserves nothing;
  the documentation now describes both platforms' defaults.
- ab9deda: Fix an Android crash (`UninitializedPropertyAccessException` in `OctopusSDK.getKoinApp`) when
  Android restores the fullscreen Octopus UI in a process where the SDK was never initialised —
  after a process death (low memory, another crash, "Don't keep activities") with the Octopus UI in
  the foreground. `OctopusActivity` now finishes itself instead of rendering, handing control back
  to the host app as the OS restored it. On Android, the embedded `<OctopusUIView>` renders an
  empty placeholder until `initialize()` has resolved and fills in on its own once it has, so
  mounting it before initialization completes no longer crashes (on iOS such a view stays empty, as
  before — call `initialize()` first). Also on Android, `openUI()` called before `initialize()` now
  rejects with `OPEN_UI_ERROR` and the same message as iOS, instead of resolving and then crashing
  the host app the same way.

## 1.13.1

### Patch Changes

- 9325d66: Android: fix the unread-notification highlight (and every other palette slot the host did not
  set) coming out near-black on a light community when the device is in dark mode. The wrapper
  picked its light/dark base palette from the system setting alone, so a host passing a light
  `theme.colors.background` on a dark-mode device got the dark palette's `primaryLow` (`#303030`)
  behind unread notifications and gray text tuned for a dark surface, painted over its light
  background. The base palette now follows the host background's luminance when one is given —
  the same rule the native Android SDK applies since 1.12.1 to hosts that pass no palette, which
  this wrapper bypasses by always passing an explicit one. Hosts that set no `background` are
  unaffected; a dual-mode theme (`colors.light` / `colors.dark`) whose background agrees with the
  mode it is declared for is unaffected too. An explicit `primaryLowContrast` still wins.
- f2a0630: Android: fix `setThemeMode()` and system appearance changes leaving a dual-mode theme on the
  set picked at `initialize()`. The wrapper selected the `theme.colors.light` / `dark` set once,
  for the scheme known at init, and a later mode change only moved the base palette — so a host
  in dark mode kept its light `primaryLowContrast` behind unread notifications (#215). Both sets
  are now kept and the matching one is re-selected at render time for the mode in effect; the
  selection also applies live to an Octopus screen already open, and a `setThemeMode()` with no
  `theme` at all now forces the base palette instead of being dropped.
- 9325d66: Android: the wrapper's standalone `compileSdk`/`targetSdk` fallback (used only when the host app sets no `rootProject.ext.compileSdkVersion`) is now 36, with the matching AGP 8.11.0. Consumers overriding these through `rootProject.ext` are unaffected.
- 9325d66: Add a source-level test harness pinning the iOS bottom-inset invariants introduced with the
  embedded bottom-inset normalization; no runtime change. The new files live under
  `src/__tests__`, which npm's `files` allowlist excludes from the published package, but the
  public mirror's `sync-public.yml` allowlists `src` recursively with no `__tests__` exclude, so
  they do reach `octopus-sdk-react-native` on the next sync.
- 9325d66: Add `debugGetCommunityConfig`, a debug-only read of the community config the backend
  currently serves (GetConfig), on both platforms. It resolves the effective flags the SDK UI
  consumes — `exposeClientUserId`, `forceLoginOnStrongActions`, `displayAccountAge`,
  `termsAcceptanceMode` — or `null` while no config has been fetched yet. Not part of the
  stable public API surface and not for use in production apps — it exists so a test app can
  show the live server state next to the API key it runs on. The example app gains a matching
  "Server state (debug)" card on the Home tab displaying the effective API key and these
  values, with a Refresh button.
- 9325d66: Add `debugOverrideExposeClientUserId`, a debug-only binding over the native SDKs' internal
  test override for the `exposeClientUserId` community flag (Unified Profile activation), on
  both platforms. Pass a boolean to force the flag locally, or `null` to restore the
  backend-provided config. Not part of the stable public API surface and not for use in
  production apps — it exists so Unified Profile profile-tap routing can be exercised before
  the backend serves the flag. The example app gains a matching "Force exposeClientUserId"
  toggle in the Config screen's Host callbacks section.
- 9325d66: Add an `onBackRequested` callback prop to `OctopusUIView`, fired when the embedded top app
  bar's leading icon (back arrow or close) is tapped on the SDK's root screen — where the
  SDK's internal navigation has nothing left to pop. This closes the previously documented
  "inert tap" gap on `showBackButton` and `navBarLeadingAction`: hosts can now dismiss their
  own container (pop a route, close a modal) from the embedded view, the RN analog of the
  Flutter `OctopusHomeScreen` widget's `onBack` callback. On the SDK's sub-screens the icon
  still pops the SDK's internal stack itself; hosts that pass no callback keep the previous
  behaviour unchanged.
- 9325d66: Add an "Embedded Back Button" scenario to the example app, the QA surface for the embedded
  view's `showBackButton` / `navBarLeadingAction` / `onBackRequested` trio — until now no
  screen of the sample mounted any of the three, so the root-screen back tap had no route to
  exercise it on a device. Run opens a host route holding an embedded `OctopusUIView`, and the
  callback pops that route back to the scenario, which is the effect a host is expected to
  implement. No runtime change to the package itself; the example is on the public mirror's
  allowlist, so it reaches `octopus-sdk-react-native` on the next sync.
- 9325d66: iOS embedded view: when the host passes no `ui.bottomSafeAreaInset` at all, apply the
  same additive 10 pt bottom padding the Flutter bridge has always applied in that state,
  instead of forwarding 0 — which left the native `> 0` inset gate off and glued the
  profile bubble and create-post button to the very bottom of `<OctopusUIView>`. An
  explicit `0` still means "reserve nothing" (edge-to-edge opt-out), and explicit positive
  values keep the existing live total→additive normalization.
- 9325d66: Fix all native→JS events being silently dropped on iOS under the New Architecture
  (bridgeless, the React Native default since 0.74). `sendEvent` gated emission on
  `bridge.isValid`, but a legacy `RCTBridgeModule` is handed an `RCTBridgeProxy` there,
  whose `valid` returns `NO` by design for the whole lifetime of the app — so
  `navigateToProfile` (Unified Profile routing) and every state stream
  (`isInitialisedChanged`, `connectionStateChanged`, `profileChanged`,
  `notSeenNotificationsCountChanged`, …) never reached JS. Regressed in 1.13.0.
- 9325d66: Add a golden round-trip test pinning the `sdkEvent` wire contract: every member of the
  `SDKEvent` union and every `ScreenType` gets a fully-populated golden, an exhaustive inverse
  that TypeScript refuses to let drift, and a source-level anchor asserting the golden key sets
  against the tags the Android and iOS event serializers actually emit. No runtime change. The
  new file lives under `src/__tests__`, which npm's `files` allowlist excludes from the
  published package, but the public mirror's `sync-public.yml` allowlists `src` recursively with
  no `__tests__` exclude, so it does reach `octopus-sdk-react-native` on the next sync.
- f2a0630: iOS: `setThemeMode('light' | 'dark')` now has a visible effect. The forced scheme is applied
  as an interface-style override on the SDK's own screens — fullscreen and embedded, live — so
  the theme's adaptive colors resolve against it while the host app's appearance stays untouched;
  `setThemeMode('system')` hands control back to the trait collection.
- 9325d66: Internal test-configuration change only — no runtime behaviour, and no public API, changes.
  The repository's Jest and ESLint scans now skip the `.claude/` directory, so local agent
  worktrees no longer contribute duplicated suites and file-name collisions to the test run.
- 9325d66: Add a data-driven Lifecycle scenario to the example app, exercising `switchCommunity` at
  runtime. The target communities are the key sets the build injects through
  `OCTOPUS_NAMED_API_KEYS`, so the scenario enumerates none of them itself: a key added to
  the build's table becomes a preset with no edit to the sample, and a build that offers
  nothing to switch to — no named key set, or only the one already in force — falls back to a
  free-text field to paste a key into. A switch clears the session
  state that belonged to the community being left, remounts every embedded `OctopusUIView`
  (which the SDK requires after a switch), and is folded back into the sample's own
  configuration so the Home dashboard and the Settings summary keep naming the community the
  SDK is actually on. Package API unchanged.

## 1.13.0

### Minor Changes

- 0cafe33: Add `useBridgeShareTokenProvider` / `addBridgeShareTokenRequestListener`, so a host can sign
  the posts it prefills through `navigateToOctopusCreatePost`.

  A community can be configured to forbid member pictures. In that configuration the server
  refuses an image posted by a member — including one the host prefilled, which defeats Bridge
  and share-to-community flows. The native SDKs let the host authorize such a share: at publish
  time they compute a SHA-256 fingerprint of the final content (text + CTA + image) and ask for a
  JWT signed over it, with the same shared secret as SSO tokens. This release bridges that hook
  to JS, following the shape `useUserTokenProvider` already established — the host answers a
  request on demand, asynchronously.

  ```ts
  useBridgeShareTokenProvider(async (bridgeFingerprint) => {
    const response = await fetch(
      'https://your-backend.example/octopus/bridge-share-token',
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ bridgeFingerprint }),
      }
    );
    const { token } = await response.json();
    return token;
  });
  ```

  Sign on your backend. The signing secret must never be shipped in the app bundle.

  Nothing changes for hosts that do not register a provider: the native signing hook is only
  wired when one is, so prefilled shares keep being published unsigned. Registration is
  announced to the native side explicitly rather than inferred from the event subscription —
  `NativeEventEmitter` cannot report whether a listener for one specific event name is still
  live.

  Returning `null` (or throwing) declines the signature, and the two platforms then differ
  because their native APIs do: Android publishes the post unsigned and lets the server refuse
  it, while iOS has no unsigned channel on its signing closure and fails the publish
  client-side. The same divergence exists in the Flutter SDK; it lives in the native APIs, not
  in the bridges. On both platforms a request left unanswered for 60 s stops waiting and is
  treated as declined.

- deeb0e4: Bump the wrapped native Octopus SDK from 1.11.0 to 1.13.2 on both platforms
  (`android/gradle.properties` → `OctopusReactNativeSdk_octopusCommunityVersion`,
  and the single `octopus_version` local that drives all six `OctopusCommunity*`
  pods in `OctopusReactNativeSdk.podspec`). A native minor bump forces a package
  minor bump even when the wrapper's own surface barely moves: the package number
  is a claim about which native feature set is inside it.

  Most of the 1.12/1.13 native work is inherited with no wrapper change: **24 SDK
  languages** (15 new, including Arabic with RTL), **large-screen content width**
  (content capped and centered on tablets instead of stretching edge to edge), a
  **"View group" entry in the post menu**, explicit terms acceptance driven by the
  community configuration, per-field profile lock, per-content-type media and poll
  gating, and design-system polish. Android 1.13.x additionally fixes **in-app
  browser theming** (a link the SDK opens no longer mixes a toolbar from one color
  scheme with content from the other, and a translucent color slot is dropped
  instead of rendering as a see-through toolbar), **text legibility on hosts that
  darken `background` without redefining its content colors** — most visibly the
  profile overflow menu, whose labels were invisible — and dropdown menus
  rendering transparent. iOS 1.13.x brings Xcode 27 compatibility, the community
  background color applied on every native screen, and a fix for a banned user
  being logged out under a non-English locale.

  **Breaking — `'settingsAbout'` removed from `ScreenType`.** The native SDKs
  removed the "About the community" screen in 1.13.0 (its three legal links were
  already duplicated in the Activity and Profile overflow menus), so neither
  platform emits that screen-displayed event anymore and the bridge can no longer
  produce it. This only breaks code that names the literal — a lookup table keyed
  by `ScreenType`, or a `switch` the compiler checks for exhaustiveness. Delete
  the `'settingsAbout'` branch; nothing replaces it. There is no runtime change to
  handle: the event stopped being emitted when the native screen was removed.

  **Breaking — `'unknown'` added to `ScreenType`.** Both event serializers have
  always been able to emit `{"type": "unknown"}` for a native screen the wrapper
  does not model yet, but the union did not contain the literal — so an exhaustive
  `switch` type-checked and then fell through at runtime. Adding it breaks the same
  code the `'settingsAbout'` removal breaks (`Record<ScreenType, …>`, checked
  `switch`), so it ships in the same release rather than costing hosts a second
  migration. Treat it as a permanent forward-compatibility branch;
  `ReactionKind` already works this way.

  **`'settingsList'` becomes Android-only.** Native iOS 1.13 deleted its
  settings-list screen, and although the `settingsList` case remains in the native
  iOS event enum (so nothing in the bridge fails to compile), no iOS emission site
  survives. Android still emits it. A host that upgrades will see
  `{"type": "settingsList"}` keep arriving on Android and silently stop arriving on
  iOS — no wrapper-side change is possible, but it will show up as an iOS
  screen-view count dropping to zero.

  The two Unified Profile screen events added natively in 1.13 (`Activity`, and a
  member's posts list) are serialized as `'unknown'`, the same deferral the bridge
  already applies to `mainFeed`, `groups` and `groupDetail`. The wrapper exposes no
  Unified Profile surface yet, so typed support belongs with that work.

- 838b27d: Bridge the client-object APIs to JS: fetch-or-create a post for one of your objects, observe it
  reactively, and route the "view object" button back into your own navigation.

  This is the **Bridge** feature — the one that links community discussion to your app's own
  content (an article, a product, a recipe, an event). The native SDKs and the Flutter plugin have
  had it for a while; React Native had the pieces but no entry point. Four additions:
  - `fetchOrCreateClientObjectRelatedPost(clientPost)` returns the Octopus post linked to
    `clientPost.objectId`, creating it from the supplied content if none exists yet. When a post
    already exists it is returned as-is and the content you pass is ignored. Use the returned
    `id` to open the post in the embedded UI.
  - `addClientObjectRelatedPostListener(clientObjectId, callback)` observes that post reactively —
    the current value first, then every change (new reactions, comment count, and the creation
    itself). Each call drives **its own** native observation, so two places can watch the same
    object independently; `remove()` on the returned subscription tears down both the JS listener
    and the native observation.
  - `setNavigateToClientObjectCallback(callback)` receives the `objectId` when a member taps the
    "view object" button on such a post. The SDK never navigates for you. It returns an
    identity-guarded unregister handle — `return setNavigateToClientObjectCallback(...)` straight
    out of a `useEffect` — so a late cleanup cannot wipe a newer registration.
  - `formatOctopusCompactCount(count, { locale })` renders a count the way the embedded feed does
    (`1.2K`, `9.9M`, `1,5B` in a comma-decimal locale) — a pure helper, no native call, so counts
    read from `OctopusPost` match what the UI next to them shows.

  New public types: `ClientPost`, `OctopusClientPostAttachment` (`OctopusLocalImageAttachment` /
  `OctopusRemoteImageAttachment`), `OctopusPost`, `OctopusReactionCount`, `ClientPostErrorCode`,
  `ClientPostError`, `isClientPostError`, `NavigateToClientObjectCallback`,
  `ClientObjectRelatedPostSubscription`, `ClientObjectRelatedPostListenerCallback`,
  `FormatOctopusCompactCountOptions`.

  Four things worth knowing before you integrate:
  - **The bridge signature reuses the existing global provider.** Where Flutter takes a
    `tokenProvider` argument per call, this SDK reads the one already registered through
    `useBridgeShareTokenProvider` / `addBridgeShareTokenRequestListener`. That hook shipped
    without a consumer; this release gives it one. Register a provider only if your community
    requires bridge signatures — without one, posts are created unsigned exactly as before, and
    for _this_ API declining a signature is expressible on both platforms (unlike the prefilled
    share, where iOS has no unsigned channel).
  - **A local attachment is a URI, not bytes.** `{ type: 'localImage', uri }` takes what an image
    picker or a bundled asset gives you and both native sides resolve it; Flutter's equivalent
    carries a `Uint8List`, which the React Native bridge cannot marshal cheaply. Only `file:`
    URIs and bundled names are accepted — a web image belongs in `{ type: 'remoteImage', url }`.
    An attachment the bridge cannot resolve rejects the call with `INVALID_ARGS` and **no post is
    created**: this post is written once and never rewritten, so a silently dropped image would
    be permanent.
  - **Error codes are not symmetric.** Android produces the full set (16 content codes on top of
    the connection-level ones); iOS keeps its validation detail internal and reports
    `CLIENT_POST_ERROR` with the native description. `ClientPostErrorCode` documents which
    platform emits which — write the `catch` against `CLIENT_POST_ERROR` and treat the
    fine-grained codes as extra information you get on Android.
  - **Register the navigation callback at app start.** On Android the button's visibility is read
    when the Octopus UI is composed, so a late registration leaves it hidden until the UI is
    reopened; on iOS the native setter is not optional, so unregistering silences your callback
    but leaves the button on screen in a UI that is already running.

  A community switch does not migrate an open post observation: cancel the subscription and
  re-subscribe afterwards, as on the other platforms.

- c22fd52: Forward the native `groupFollowingChanged` SDK event to JS. Both event serializers
  (`OctopusEventSerializer` on Android and iOS) fell through to their catch-all branch for
  this event and silently returned `nil`/`null`, so a consumer subscribing to `sdkEvent`
  could never observe a group follow/unfollow. The new `GroupFollowingChangedEvent`
  (`type: 'groupFollowingChanged'`, `groupId: string`, `followed: boolean`) is now part of
  the `SDKEvent` union.
- 1ae09d1: Add the lifecycle/init parity APIs: `apiServer` and `deepLink` on `initialize`, `switchCommunity`, `reset`, `stop`, and a synchronous `isInitialised()` getter.

  **Behaviour change (Android):** a fix to `parseConnectionMode` is bundled in this release. Before it, an Android host passing `connectionMode: { type: 'octopus' }` was silently placed in `ConnectionMode.SSO(appManagedFields = emptySet())` instead of Octopus-managed auth — those hosts were receiving `loginRequired` callbacks and never got the magic-link flow. After this fix, `loginRequired` will **never fire again** on Android for hosts using `{ type: 'octopus' }`, and the Octopus-managed magic-link flow runs instead. This is a fix, not an intentional API change — the documented contract was always Octopus-managed auth for that mode — but it is a real runtime behaviour change for any integration that had adapted to the broken state, so it ships as its own bullet rather than buried below.
  - `initialize({ apiServer })` targets a custom backend endpoint (`{ host, port? }`), mirroring the native SDKs' `ApiServer`/`Configuration` type.
  - `initialize({ connectionMode: { type: 'octopus', deepLink } })` forwards a deep link the backend can hand back after an Octopus-managed auth flow, matching iOS's `ConnectionMode.octopus(deepLink:)`. On Android this is plumbed through `deepLinksBasePaths`, since `ConnectionMode` has no such field there. **The value itself is not passed through unchanged on Android**: the backend receives `<deepLink>/<magic-link-confirmation-sub-path>`, not `<deepLink>` as given — register the platform-correct URL in your manifest/`Info.plist`.
  - `switchCommunity({ apiKey, connectionMode, apiServer? })` re-targets the SDK at a different community without restarting the app. Unlike the Flutter SDK's separate `switchCommunity`/`switchCommunityOctopusAuth`, this ports as a single function reusing `initialize`'s `connectionMode` union — after it resolves, remount `<OctopusUIView>` by changing its `key` prop, since the underlying native views are tied to the old community. On Android, this now also (re-)starts the SDK's reactive-event bridging, so a `switchCommunity` call with no prior `initialize()` still delivers notification-count/community-access/SDK events.
  - `reset()` and `stop()` are thin passthroughs to the native SDKs. iOS has no native equivalent of either; the bridge approximates both with `disconnectUser()` (`reset`) and a full teardown of the bridge's SDK instance and observers (`stop`), awaiting the disconnect before resolving so both calls only complete once the underlying work has actually finished. iOS's local Core Data caches are not cleared by `reset()` — only Android's local cache is (the caches themselves do exist on both platforms).
  - `isInitialised()` is a synchronous, client-side flag (flipped after `initialize`/`switchCommunity` resolve, and after `stop` resolves) — it does not call across the bridge. The reactive `isInitialised` event/flow is a separate parity effort and is not part of this change.

- b471ca4: Add `initialScreen` to `openUI`: open the Octopus UI directly on a specific screen — the main feed, a post or a group (bridge mode), one member's posts (`activity`) or profile (`profile`, or the connected user's own editable profile with no id), or the post editor (`createPost`, optionally prefilled). Mirrors the iOS `OctopusInitialScreen` enum and the Flutter API of the same name. A `notification` passed alongside always wins: the deep link is followed and the initial screen is dropped with a warning.
- ec7f3e7: Add groups and entitlements APIs, closing a parity gap with the Flutter and Android SDKs.

  New public API:
  - `fetchGroups()` returns the full list of `OctopusGroup` (`id`, `name`, `isFollowed`,
    `canChangeFollowStatus`, `canAccess`, `canCreateChildren`).
  - `followGroup(groupId)` / `unfollowGroup(groupId)` reject with a `GroupFollowUnfollowError`
    (`GroupFollowUnfollowErrorCode` + `isGroupFollowUnfollowError`) instead of resolving on a
    refused change. `LAST_FOLLOWED_GROUP` is Android-only: the native SDK there refuses to
    unfollow a user's last remaining group, a rule iOS does not enforce.
  - `setGroupAccessDeniedCallback(callback)` registers a single last-write-wins callback invoked
    whenever the native SDK denies access to a group's content — replacing any callback set
    before it, not stacking a second native listener. It returns an identity-guarded unregister
    handle (`() => void`), matching Flutter's own `VoidCallback` return.
  - `refreshEntitlements()` rejects with a `RefreshEntitlementsError`
    (`RefreshEntitlementsErrorCode` + `isRefreshEntitlementsError`, 5 cases). It only makes sense
    in `.sso` connection mode; `NO_CLIENT_TOKEN_PROVIDER` is the guard for calling it otherwise.
  - `overrideCommunityAccess` keeps its existing `Promise<void>` signature (no breaking change),
    but now has a typed rejection alongside it: `OverrideCommunityAccessError` and
    `isOverrideCommunityAccessError`.

  On iOS, `followGroup`/`unfollowGroup` bridge onto the native `syncFollowGroups(actions:)` call
  with a single action, mirroring how the Flutter iOS plugin exposes the same two methods on top
  of the same native API — iOS has no native per-group follow/unfollow call of its own.

- c522678: Port navigation & theme APIs from the Flutter SDK (issue #36, partially — see the PR's Port inventory):
  - `openUI({ navigationMode })` / `<OctopusUIView navigationMode>`: choose between the legacy `NavigationView` (`'automatic'`) and the modern `NavigationStack` (`'navigationStack'`, the default on both entry points) the native iOS SDK hosts its screens in — the legacy container has a bug where a push made while modally presented or reparented can be silently dropped, which is exactly the hosting shape both RN entry points use, so both default away from it. iOS only; accepted on Android for API parity but ignored (no-op), since the Compose `NavHost` it always uses is unaffected.
  - `openUI({ navBarLeadingAction })` / `<OctopusUIView navBarLeadingAction>`: override the top app bar's leading icon with `'close'` or `'back'`, regardless of the platform default. Supported on both platforms (native Android SDK 1.12.1+, native iOS SDK 1.12.2+). On `openUI()` tapping it closes the UI, exactly like the default icon. On the embedded `<OctopusUIView>` tapping it is currently inert — a known gap, see the type's TSDoc.
  - `<OctopusUIView>`: new per-view top app bar props — `showBackButton`, `showNavBar`, `navBarTitle`, `navBarPrimaryColor`, `titleCentered` — overriding, for that view only, what was previously only configurable globally via `initialize({ topAppBar })`. `showNavBar: false` is Android-only for now — the native iOS SDK has no way to hide its top app bar yet (matching Flutter's own gap there), so the prop is accepted on iOS for API parity but has no visible effect.
  - `setThemeMode('light' | 'dark' | 'system')`: forces the Octopus UI's color scheme independently of the device's system appearance, or releases the force back to following it. Supported on Android — takes effect the next time the Octopus UI mounts or recreates its view, not on an already-mounted one; a no-op if no theme was ever configured. Accepted on iOS for API parity but has no visible effect yet (the native iOS SDK has no public entry point to force a scheme independently of its own adaptive colors). A standalone setter rather than a field of the theme object, unlike Flutter — see the PR's Port inventory for the divergence and its rationale.

- a3d888d: Add reactive state channels for the profile, the followed groups, the connection state and the
  SDK's initialisation, closing the gap with the Flutter wrapper's streams.

  Until now the bridge emitted only _notifications_ — nine one-shot events, none of them carrying
  state — so a host could not observe the SDK's current state at all. It had to poll, or rebuild it
  from unrelated events. Five channels are added, each exposing the same pair: a listener returning
  a subscription with a `remove()` method — the same contract as every other `addXxxListener` in this
  package — and a getter for the value known right now.

  ```ts
  import {
    addProfileListener,
    addGroupsListener,
    addConnectionStateListener,
    addIsUserConnectedListener,
    addIsInitialisedListener,
    getProfile,
    getGroups,
    getConnectionState,
    isUserConnected,
    isInitialised,
  } from '@octopus-community/react-native';

  const subscription = addConnectionStateListener((state) => {
    setBadgeVisible(state.connected && !state.isGuest);
  });
  // …later
  subscription.remove();
  ```

  **The last value is replayed to every new subscriber**, as the Flutter streams do: a listener
  added after the native side published gets that value synchronously, before `addXxxListener`
  returns, so there is no window in which the host renders from a state it never received. Two
  consecutive identical values are collapsed into one call — Android's flows and iOS's `@Published`
  properties do not agree on how often they re-emit an unchanged value, and the host should not have
  to care.

  `getProfile()` returns `null` until a profile is known, `getGroups()` an empty array,
  `getConnectionState()` `{ connected: false }` and `isInitialised()` `false` — the same starting
  points the native SDKs use. `isInitialised()` flips to `true` the moment `initialize()` resolves,
  without waiting for a native round-trip, so a host that subscribes after initialization is never
  called back with a stale `false` first. The listener covers every lifecycle transition the same
  way: `stop()` publishes `false` and `switchCommunity()` publishes `true` as they resolve, exactly
  as the Flutter `isInitialisedFlow` reports them.

  `OctopusGroup` (`id`, `name`, `isFollowed`, `canChangeFollowStatus`, `canAccess`,
  `canCreateChildren`) and `OctopusProfile` (`entitlements`, `clientUserId`) are the wrapper-level
  models, identical to the Flutter ones: the narrow projection the wrappers expose, not the richer
  native types. `OctopusConnectionState` is a discriminated union on `connected`, so a TypeScript
  host that has narrowed on `state.connected === true` reads `state.isGuest` without a cast.

  iOS has no native connection state and no native initialisation flag; both are derived exactly as
  the Flutter iOS plugin derives them — from the published profile and its `isGuest` flag, and from
  the SDK instance existing.

  The channels start tracking from `initialize()` — as the Flutter wrapper does — and ask the native
  side once to re-emit what it currently holds. That request is the bridge's equivalent of the
  Flutter `EventChannel` `onListen` snapshot: `NativeEventEmitter` gives the native module no honest
  signal that a listener for one event name is live, so the JS side asks explicitly instead of the
  native side guessing. A getter or listener touched before `initialize()` attaches its channel on
  the spot.

- 43bc9b9: Report a refused `connectUser` to JS instead of resolving as if it had succeeded.

  Both bridges discarded the native outcome: Android dropped the
  `OctopusResult` the native SDK returns, and iOS called the fire-and-forget
  `connectUser` overload, which only logs a failure natively. A banned user, a
  JWT the backend rejects, or a missing token therefore resolved the promise —
  the host app believed the user was connected while the SDK kept them
  anonymous, which shows up as a login screen that appears to do nothing.

  `connectUser` now rejects with an error carrying a stable `code`. New public
  API: the `ConnectUserErrorCode` union, the `ConnectUserError` interface, and
  the `isConnectUserError` type guard. `USER_BANNED` carries the backend's own
  message and is meant to be displayed; the other codes are diagnostics. Codes
  are not symmetric across platforms — the reference lists which platform emits
  which, so keep a default branch.

  Three behaviour notes for existing integrations:
  - A rejection now needs handling. An unhandled one surfaces as an unhandled
    promise rejection where the call previously stayed silent.
  - On iOS the promise now settles on the connection outcome rather than on the
    call being accepted, so it waits for the `userTokenRequest` round-trip and a
    token provider must already be registered when it is called. Android already
    waited for that outcome; only the discarded result changes there.
  - An unanswered `userTokenRequest` no longer leaves the promise pending: both
    platforms bound the wait at 60 s and reject with `TOKEN_REQUEST_TIMEOUT`.

  The rejection covers the initial attempt only; a token provider that fails
  later on a refresh has no promise to reject. And on iOS a failing token
  request is not guaranteed to reject: when nothing is connected yet, the native
  SDK falls back to an anonymous connection and reports success, so a resolved
  promise means the SDK is usable rather than the user being authenticated.

- af0feaf: Expose a theme-wide custom font family and font weight.

  `theme.fonts` gains two optional keys, forwarded to the native theme on both
  platforms and applied to every text style, navigation-bar items included:
  - `fontFamily`: an arbitrary font family name. It is **not** resolved from the
    JavaScript bundle — the SDK's screens are native (Compose on Android, SwiftUI on
    iOS), so the font must be registered with the host app, which is what linking it
    with `react-native-asset` does: an Android `res/font/` resource name
    (`res/font/my_brand_font.ttf` → `'my_brand_font'`), or the exact iOS PostScript
    name of a font declared under `UIAppFonts`. When the name does not resolve, both
    bridges log a warning and keep the SDK's own font instead of failing silently.
  - `fontWeight`: a whole number on the 100-900 CSS scale. It needs no native
    registration and applies on top of whichever family is in effect. Out-of-range
    and non-integer values are dropped with a warning at `initialize`; iOS buckets
    the value to the nearest of SwiftUI's nine named weights, which have no
    arbitrary-integer initializer.

  `fontFamily` **takes precedence over the per-style `fontType`**, and the two are
  documented as one mechanism rather than two: `fontType` picks one of three _system_
  designs for a single style, `fontFamily` names an arbitrary registered family for
  the whole theme, so the family is the more specific request and wins everywhere.
  When it does not resolve natively, each style falls back to its `fontType` — which
  is why the bridges still receive both. Setting both logs a warning naming the
  superseded styles. No existing theme changes behaviour: with neither key set, the
  `fontType` path is exactly what it was.

  Known Android side effect, identical to Flutter's: setting either key also sets the
  Android navigation-bar title to the size of `body1`, smaller than the title size
  used with no font override. The native top-app-bar title has no typography role of
  its own and the style passed to it replaces the ambient one instead of merging with
  it, so a complete style has to be supplied and the ambient size cannot be read from
  that call site. `textStyles.body1.fontSize` is the knob to take it back. iOS is
  unaffected.

  This ports the pair Flutter exposes as `OctopusTheme.fontFamily` /
  `OctopusTheme.fontWeight` (`lib/src/octopus_theme.dart`, fields at lines 133 and
  151, the 100-900 assert at line 209, wire keys at lines 267-268), which itself
  follows the native iOS 1.13.2 `Font.custom(_:size:).weight(_:)` application.

- de918d7: Expose the link (URL) and community background colors in the theme.

  `OctopusColorSet` gains two optional hex keys, `link` and `background`, forwarded to the
  native theme on both platforms — `link` colors URLs rendered in posts and comments,
  `background` the community screens. Both work in the single color set and in the
  light/dark dual-mode form, and a value given for one mode only applies to both. Omitting
  a key keeps the native default, so nothing changes for an existing theme.

  Theme colors are also normalized before they reach the native layer, which fixes a
  pre-existing divergence on all six colors: iOS accepted 3-, 6- and 8-digit hex with or
  without the leading `#`, while Android required a `#` and exactly 6 or 8 digits, so
  `'1D9BD1'` or `'#F63'` was honored on iOS and silently dropped to the native default on
  Android. Every accepted form is now rewritten to `#RRGGBB` / `#AARRGGBB` (alpha first, as
  both natives read it), so one input means one color on both platforms.

  Two guards are fixed along the way. A theme carrying no `primary` was dropped wholesale
  by the iOS bridge, so a theme made only of `link` and/or `background` — or only of
  `onPrimary` — now applies instead of being silently ignored; the Android guard was
  widened the same way. And a color that is not a parseable hex string now logs a warning
  naming the offending key at `initialize`, on both platforms, instead of falling back to
  the default in silence.

- af0feaf: Expose the navigation-bar item font in the theme.

  `OctopusFonts.textStyles` gains an optional `navBarItem` entry (same
  `fontType`/`fontSize` shape as the six existing styles) that styles the
  navigation-bar items — back/close labels and bar actions.

  **iOS only**: the native iOS theme has a dedicated `navBarItem` font slot and
  the native Android typography has no counterpart, so the Android bridge
  documents the key as ignored rather than approximating it by resizing another
  slot. Omitting it keeps the previous behaviour — nav-bar items follow `body1` —
  so nothing changes for an existing theme. If `body1` is omitted too, the slot
  falls back to a 17pt system font rather than to the native iOS `.body` default:
  any `textStyles` entry makes the bridge build all seven slots explicitly, so the
  native per-slot defaults only apply when no `fonts` block is passed at all.

  No native change is involved: iOS `Theme.swift` has exposed `navBarItem: Font`
  since 1.0.3, and the wrapper had simply been hardwiring it to `body1`. What this
  completes is the wrapper-side catch-up the `link` and `background` theme colors
  started — Flutter exposed the same slot as `fontSizeNavBarItem`, while the React
  Native port had only shipped the colors half.

- b471ca4: Add `initialScreen` to the embedded `<OctopusUIView>`, so a host that embeds the community instead of opening it fullscreen can mount it directly on a post, a group, a member's posts or profile, or the post editor. Same `OctopusInitialScreen` union, same normalization and same notification-wins precedence as `openUI({ initialScreen })`. The prop is read on mount on both platforms — remount with a `key` to target a different screen — and, because a prop cannot reject a promise, a `createPost` prefill that fails native validation opens a blank editor with a native log instead of throwing a `NavigateToOctopusCreatePostError`.
- c8869ad: Add the Unified Profile navigation binding, so a host can show its own profile screen when a
  member is tapped inside the community UI.

  `addNavigateToProfileListener((event: { clientUserId: string }) => void)` fires with the id
  your app knows that member by, named after the iOS reference surface.

  Taking profile taps over is an explicit opt-in, mirroring `interceptUrls`: pass
  `interceptProfileTaps` to `openUI(options)` or as a prop on `<OctopusUIView>`. It is off by
  default, so nothing changes for a host that does not ask for it — and that matters here,
  because the native SDKs key the whole feature on the callback being set, so wiring it
  speculatively would replace their own profile screens with a dead end. With the flag on, iOS
  also gets `onNavigateToProfileEditCallback`, the mode-agnostic edit hook the Android bridge
  already routed, which is what makes the "Edit my profile" action appear on a member's own
  profile.

  The feature additionally requires a community configured to expose client user ids; without
  that, taps keep opening the SDK's own profile screens.

### Patch Changes

- e2772bf: Fix the comment composer and the "create post" editor floating above the Android keyboard
  instead of sitting directly on top of it, inside an embedded `<OctopusUIView>`.

  The SDK's own comment and post-editor screens size their keyboard-avoidance padding from
  `WindowInsets.ime`, which Android always reports relative to the window's bottom edge. That is
  correct only when the composable extends all the way to that edge. On the embedded path it
  often does not: a host laying out `<OctopusUIView>` as a flex sibling of its own bottom
  navigation/tab bar stops short of the window's true bottom by that sibling's height, and the
  SDK has no way to know it — so the padding was oversized by exactly that shortfall while the
  keyboard was visible, floating the composer above it by a fixed, keyboard-height-independent
  gap.

  The embedded view manager now resolves that shortfall from where `<OctopusUIView>` is actually
  mounted, the same way it already does for the Android navigation bar, and cancels out exactly
  that much of the keyboard padding. The fullscreen presentation (`OctopusActivity`) was already
  unaffected, since it always occupies the full window.

- 540c778: Document the `SyncFollowGroupAction` and `SyncFollowGroupResult` types and their
  `groupId` and `status` members with TSDoc. Both types were exported without any
  comment, so their generated API reference pages shipped with an empty
  description.
- 6da3c99: Fix `<OctopusUIView>` rendering its "create post" bar under the Android system navigation bar
  on an edge-to-edge host (API 35+) that never configured `ui.bottomSafeAreaInset`. The embedded
  view manager consumes the system-bar insets so a configured value can be a _total_ bottom
  padding rather than an additive one; when the host configured nothing at all, nothing else
  reserved the navigation bar, so the bar rendered behind it with no configuration a host could
  have been expected to supply.

  Android now resolves that case from where `<OctopusUIView>` is actually mounted: it reserves
  whatever portion of the system navigation-bar inset geometrically overlaps the view's own
  on-screen position, and nothing when the host has already lifted the view above the navigation
  bar (its own bottom chrome underneath). The resolution updates across a rotation or a
  navigation-mode change (gesture vs. 3-button).

  This is Android-only, deliberately: on iOS the embedded view already sits inside the safe area,
  so there was nothing to fix there. An explicit `ui.bottomSafeAreaInset`, including an explicit
  `0`, is unaffected on both platforms and keeps behaving exactly as before — only the case where
  the host configured nothing at all changes on Android.

  **Opt-out:** hosts that relied on an absent `ui.bottomSafeAreaInset` reserving nothing at all
  in an embedded `<OctopusUIView>` on Android should now pass an explicit `0` to get that
  behaviour back.

- 81ce5f4: Make `ui.bottomSafeAreaInset` reserve the same bottom band on both platforms in an embedded
  `<OctopusUIView>`. The option is documented as a bottom padding, and that is what Android
  renders: its view manager consumes the system insets before mounting, so the host's value is
  the only bottom padding applied. The iOS bridge forwarded the value untouched to
  `OctopusHomeScreen(bottomSafeAreaInset:)`, whose contract is _additive_ — the native SDK
  stacks it on top of the safe area the view already sits in — so the same value reserved
  roughly twice the documented band on a device with a home indicator.

  The iOS bridge now converts the host's total into the additive value the native SDK expects,
  by subtracting the safe area the embedded view is actually laid out in, and keeps that
  conversion current as the container's geometry changes (first layout, rotation, iPad
  multitasking). iOS therefore lands on `max(value, safeArea)` where Android lands on `value` —
  content cannot be pushed under the home indicator. Hosts that pass no value, or a
  non-positive one, are unaffected, and the fullscreen UI opened by `openUI()` is unchanged:
  there the value is additive on both platforms already. Hosts that had lowered the value to
  compensate for the iOS doubling should restore the total they actually want, since iOS now
  reserves that total rather than adding to the safe area.

  One divergence is documented rather than hidden: the native SDK compares the reported
  keyboard height against the same scalar it uses as a reserved height, so normalizing moves
  that threshold. Only a hardware keyboard (iPad, or Bluetooth on iPhone) reports a height
  small enough to fall in the affected band — a full-height software keyboard does not, for
  any realistic bottom chrome. Fixing it properly requires the native SDK to take the total
  and the threshold separately.

- 7a62910: Stop gating native → JS events on a listener tally, on both platforms. `OctopusEventEmitter`
  (Android) and `OctopusEventManager` (iOS) each kept one integer covering all seven event
  names, maintained from the `addListener` / `removeListeners` callbacks `NativeEventEmitter`
  makes. That tally cannot be kept honest: `removeListeners` carries no event name, so a count
  can never be attributed to one, and `removeAllListeners(event)` forwards a count over a
  globally scoped event name that also covers listeners registered outside this module. It
  could therefore reach zero while a listener was still live, silently starving it until the
  next `addListener` — and on Android, where the subtraction had no lower bound, a count driven
  below zero would have latched the channel shut for the rest of the process.

  Both sides now gate on whether their transport to JS is still usable — Android on
  `hasActiveReactInstance()`, iOS on bridge validity. Emitting to a JS side that has no
  listener is harmless, so nothing is lost by dropping the count. No supported code path
  reached either state, since the emitter is internal and nothing calls `removeAllListeners`,
  so this removes a latent trap rather than fixing observed behaviour.

- c8b9c92: Fix the compatibility table in the README. The announced minimums were stale:
  Android is 7.0+ (API 24) and not 5.0+, iOS is 15.1+ and not 14.0+, Xcode is
  16.1+ and not 16.0+, and the announced Octopus native SDK was still 1.9 while
  the pins had moved on. The table now names the version actually pinned. The iOS
  and Android minimums are the ones React Native itself requires, so they move
  with the React Native version you use.
- 7fcbf55: Lock the package's `MAJOR.MINOR` to the native SDK pins' `MAJOR.MINOR`; `PATCH` stays free
  on all three. A package version is a claim about which native feature set is inside it, so
  `@octopus-community/react-native@1.13.x` pins native 1.13.y on Android and iOS — and a
  native minor bump moves the package minor even when the TypeScript surface does not change.
  The rule is enforced on every pull request, against the version a tree will actually
  release, so the package can neither trail nor lead the pins at publish time.

  Nothing in the public API changes.

- 4e9d6eb: Regenerate the committed `docs/api` reference, which had drifted to a v1.9.2
  stamp while the package was on 1.11.1. Ten public API pages were missing from
  the repository entirely — including `syncFollowGroups`, `openNotification`,
  `registerPushNotificationToken` and the `OctopusTopAppBar` interface — so the
  README linked to pages that did not exist on the published mirror. Also restore
  the TSDoc on `openUI` and `OctopusUIView` (parameter descriptions, return
  description and usage examples) that was dropped when the `notification` option
  was introduced, and fix a broken link to the push-notifications guide in the
  docs index. Pin the Prettier config used to format the generated pages, so the
  same commit no longer produces different output depending on where the
  repository is checked out.
- cd9e90f: Remove the internal `updateTheme` bridge method. It was never part of the public API —
  no export from `src/index.ts` and no wrapper — so the only way to call it was to reach
  into `NativeModules` directly, and it could not deliver runtime theme switching: the
  module stores the theme in a plain holder that is read only when the UI is created, so
  the call does not restyle a UI that is already visible and the new theme surfaces
  unpredictably, on the next UI open or on an Android activity recreation. On Android it
  also replaced the whole stored configuration, so a call carrying only colours dropped
  the logo and the fonts and reset the colour scheme that the automatic light/dark
  tracking maintains.

  Theme configuration continues to be supplied through `initialize()`, and the automatic
  light/dark tracking is unaffected. To change the theme at runtime, re-initialize the SDK
  with the new configuration — see "Dynamic Theme Switching" in the README.

## 1.11.1

### Patch Changes

- b415688: Fix post/comment links not opening on Android. When `interceptUrls` is `false`, the embedded and full-screen community UI now open tapped URLs themselves in a Chrome Custom Tab (with an `ACTION_VIEW` fallback) instead of assuming the native SDK would — the wrapper's own Compose `NavHost` never installed the SDK's URL handler, so links did nothing regardless of the native SDK version. The `interceptUrls: true` flow (`navigateToUrl` event + `handleUrlStrategy`) is unchanged. iOS is unaffected: the pinned native SDK (1.11) already opens links there.
- f202786: Fix embedded `OctopusUIView` ignoring `interceptUrls` prop updates on Android: the value was stored on the ViewManager singleton and read without snapshot-state observation, so updates after the first composition were dropped (and multiple view instances overwrote each other). Both `interceptUrls` and `notification.linkPath` are now per-view Compose state.

All notable changes to this package are documented here. From `1.11.0` onward
this file is **managed by [Changesets](https://github.com/changesets/changesets)** —
add a changeset in your PR (`yarn changeset`) rather than editing this file by
hand. Entries follow the spirit of [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the project uses [Semantic Versioning](https://semver.org/).

For releases before `1.11.0`, see the
[GitHub Releases](https://github.com/Octopus-Community/octopus-sdk-react-native/releases)
page.

## 1.11.0

### New Features

- **Push notifications**: end-to-end push-tap support on iOS and Android.
  New API:
  - `registerPushNotificationToken(token)`
  - `isOctopusNotification(payload)` and `getOctopusNotification(payload)`
  - Typed `OctopusNotification` (`title`, `body`, `linkPath`, `postId?`,
    `commentId?`, `replyId?`, `rawPayload`)
  - `openNotification(notification)` — opens the modal at the deep-linked
    content
  - `<OctopusUIView notification={...}>` — embedded surface accepts the same
    deep-link
    See `docs/push-notifications-with-firebase.md`.

- **`syncFollowGroups`**: batch follow/unfollow groups in one round-trip via
  `syncFollowGroups([...])`. Returns per-action `SyncFollowGroupResult` with
  a `SyncFollowGroupStatus` enum (with `UnknownError` fallback for forward
  compatibility). See `docs/sync-follow-groups.md`.

### Dependencies

- Android Octopus SDK: 1.9.1 → 1.11.0
- iOS Octopus SDK: 1.9.3 → 1.11.0
