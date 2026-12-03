@_spi(OctopusInternalTesting) import Octopus
import OctopusCore
import OctopusUI
import SwiftUI
import UIKit
import React
import Combine

@objc(OctopusReactNativeSdk)
class OctopusReactNativeSdk: NSObject, RCTBridgeModule {

  // MARK: - Properties

  private var octopusSDK: OctopusSDK?
  private let uiManager = OctopusUIManager()
  private lazy var eventManager = OctopusEventManager(bridge: bridge)
  private let sdkInitializer = OctopusSDKInitializer()
  // Snapshot of the last successful initialization, retained through stop/community switches.
  private var initializedAppManagedAudioSession = false
  private var ssoAuthenticator: OctopusSSOAuthenticator? {
    didSet { oldValue?.endSession {} }
  }
  private lazy var bridgeShareTokenBroker = OctopusBridgeShareTokenBroker(
    eventManager: eventManager
  )
  private var theme: OctopusTheme?
  private var logoSource: [String: Any]?
  private var iconSources: [String: OctopusIconSource]?
  private var fontConfiguration: [String: Any]?
  private var uiConfiguration: OctopusUIConfiguration?
  private var topAppBar: OctopusTopAppBarConfig?
  private var cancellables = Set<AnyCancellable>()
  // Member/post publishers capture repositories, which switchCommunity replaces in place.
  private let observationSDK = CurrentValueSubject<OctopusSDK?, Never>(nil)
  private var communityDataCancellable: AnyCancellable?

  // Parity wave — client-object bridge
  /// One cancellable per `addClientObjectRelatedPostListener` subscription, keyed by the
  /// `observationId` JS minted. Not the single-value shape `communityDataCancellable` uses: a
  /// host legitimately watches several client objects at once (a list of articles, say), and a
  /// second subscription must not silently unsubscribe the first.
  private var clientObjectPostCancellables: [String: AnyCancellable] = [:]
  /// Whether JS registered a `setNavigateToClientObjectCallback`. Kept because the native
  /// callback is applied at `initialize()` too — JS may register before the SDK exists.
  private var isNavigateToClientObjectRegistered = false

  // MARK: - RCTBridgeModule
  
  @objc var bridge: RCTBridge!
  
  @objc static func moduleName() -> String! {
    return "OctopusReactNativeSdk"
  }
  
  @objc static func requiresMainQueueSetup() -> Bool {
    return false
  }

  // Each native SDK instance uses the same persistent stores. Admit a replacement only
  // after the preceding session has finished its writes and dismissed its presentation.
  private typealias SessionWork = @MainActor (@escaping () -> Void) -> Void
  private var sessionBusy = false
  private var pendingSessionWork: [SessionWork] = []

  private func enqueueSessionWork(_ work: @escaping SessionWork) {
    let enqueue = { @MainActor in
      self.pendingSessionWork.append(work)
      if !self.sessionBusy { self.runNextSessionWork() }
    }
    // Keep the bridge's serial call order when a host calls initialize and openUI back to back.
    if Thread.isMainThread { MainActor.assumeIsolated(enqueue) }
    else { DispatchQueue.main.sync { enqueue() } }
  }

  @MainActor private func runNextSessionWork() {
    guard !pendingSessionWork.isEmpty else {
      sessionBusy = false
      return
    }
    sessionBusy = true
    let work = pendingSessionWork.removeFirst()
    work { DispatchQueue.main.async { self.runNextSessionWork() } }
  }

  private func performTransition(
    _ resolve: @escaping RCTPromiseResolveBlock,
    _ reject: @escaping RCTPromiseRejectBlock,
    _ work: @escaping @MainActor (@escaping RCTPromiseResolveBlock, @escaping RCTPromiseRejectBlock) -> Void
  ) {
    enqueueSessionWork { finish in
      work({ value in resolve(value); finish() },
           { code, message, error in reject(code, message, error); finish() })
    }
  }

  // MARK: - Initialization

  @objc(initialize:withResolver:withRejecter:)
  func initialize(options: [String: Any], resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {
    performTransition(resolve, reject) { [self] resolve, reject in
      @MainActor func install() {
        do {
          let replacement = try sdkInitializer.initialize(options: options, eventManager: eventManager)
          cancellables.removeAll()
          self.octopusSDK = replacement
          self.initializedAppManagedAudioSession = options["appManagedAudioSession"] as? Bool ?? false
          self.ssoAuthenticator = OctopusSSOAuthenticator(octopusSDK: replacement, eventManager: eventManager)
          self.theme = sdkInitializer.parseTheme(from: options)
          self.logoSource = sdkInitializer.getLogoSource(from: options)
          self.iconSources = sdkInitializer.getIconSources(from: options)
          self.fontConfiguration = sdkInitializer.getFontConfiguration(from: options)
          self.uiConfiguration = sdkInitializer.parseUIConfiguration(from: options)
          self.topAppBar = sdkInitializer.parseTopAppBar(from: options)

          // Start observing reactive events after SDK initialization
          startObservingReactiveEvents()
          // Re-apply a navigate-to-client-object registration made before the SDK existed.
          applyNavigateToClientObjectCallback()

          observationSDK.send(replacement)
          resolve(nil)
        } catch InitializationError.invalidConnectionModeType {
          reject("INITIALIZE_ERROR", InitializationError.invalidConnectionModeType.localizedDescription, nil)
        } catch {
          reject("INITIALIZE_ERROR", "Failed to initialize Octopus SDK: \(error.localizedDescription)", error)
        }
      }
      if let previous = ssoAuthenticator {
        let drained = previous.endSession {}
        Task { @MainActor in
          _ = await drained.result
          install()
        }
      } else {
        install()
      }
    }
  }

  // MARK: - User authentication

  private func endSSOSession(_ transition: @escaping () async throws -> Void) -> Task<Void, Error> {
    if let ssoAuthenticator { return ssoAuthenticator.endSession(transition) }
    return Task { try await transition() }
  }

  @objc(connectUser:withResolver:withRejecter:)
  func connectUser(params: [String: Any], resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {
    enqueueSessionWork { [self] finish in
      defer { finish() }
      guard let authenticator = ssoAuthenticator else {
        reject("CONNECT_USER_ERROR", "SDK not initialized. Call initialize() first.", nil)
        return
      }

      let generation = authenticator.generation
      Task {
        do {
          try await authenticator.connectUser(params: params, generation: generation)
          resolve(nil)
        } catch let error as ConnectUserBridgeError {
          // Classified failure: reject with the shared code so JS can tell a ban from a bad token.
          reject(error.code, error.message, error)
        } catch {
          reject("CONNECT_USER_ERROR", "Failed to connect user: \(error.localizedDescription)", error)
        }
      }
    }
  }

  @objc(completeUserTokenRequest:withToken:withResolver:withRejecter:)
  func completeUserTokenRequest(requestId: String, token: String, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {
    guard let authenticator = ssoAuthenticator else {
      reject("PROVIDE_TOKEN_ERROR", "SDK not initialized", nil)
      return
    }

    authenticator.completeTokenRequest(requestId: requestId, token: token)
    resolve(nil)
  }

  @objc(cancelUserTokenRequest:withResolver:withRejecter:)
  func cancelUserTokenRequest(requestId: String, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {
    guard let authenticator = ssoAuthenticator else {
      reject("PROVIDE_TOKEN_ERROR", "SDK not initialized", nil)
      return
    }

    authenticator.cancelTokenRequest(requestId: requestId)
    resolve(nil)
  }

  // MARK: - Bridge share signing

  /// Declares that JS can answer `bridgeShareTokenRequest`. Not a listener tally — see
  /// `nativeEventGate.test.ts` for why one cannot be kept honest; this is an explicit,
  /// idempotent statement from `addBridgeShareTokenRequestListener`.
  @objc(registerBridgeShareTokenProvider:withRejecter:)
  func registerBridgeShareTokenProvider(
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    bridgeShareTokenBroker.registerProvider()
    resolve(nil)
  }

  @objc(unregisterBridgeShareTokenProvider:withRejecter:)
  func unregisterBridgeShareTokenProvider(
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    bridgeShareTokenBroker.unregisterProvider()
    resolve(nil)
  }

  /// Answers one `bridgeShareTokenRequest`. A `nil` `token` means "do not sign", which lets the
  /// publish proceed unsigned, as on Android.
  @objc(completeBridgeShareTokenRequest:withToken:withResolver:withRejecter:)
  func completeBridgeShareTokenRequest(
    requestId: String,
    token: String?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    bridgeShareTokenBroker.completeRequest(requestId: requestId, token: token)
    resolve(nil)
  }

  @objc(disconnectUser:withRejecter:)
  func disconnectUser(resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {
    performTransition(resolve, reject) { [self] resolve, reject in
      guard let authenticator = ssoAuthenticator else {
        reject("DISCONNECT_USER_ERROR", "SDK not initialized. Call initialize() first.", nil)
        return
      }

      let operation = authenticator.disconnectUser()
      Task {
        do {
          try await operation.value
          resolve(nil)
        } catch {
          reject("DISCONNECT_USER_ERROR", "Failed to disconnect user: \(error.localizedDescription)", error)
        }
      }
    }
  }

  // MARK: - UI management

  @objc(openUI:withResolver:withRejecter:)
  func openUI(options: NSDictionary?, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {

    let interceptUrls = (options as? [String: Any])?["interceptUrls"] as? Bool ?? false
    let interceptProfileTaps =
      (options as? [String: Any])?["interceptProfileTaps"] as? Bool ?? false

    var notificationUserInfo: [AnyHashable: Any]? = nil
    if let dict = options as? [String: Any],
       let notif = dict["notification"] as? [String: Any],
       let rawPayload = notif["rawPayload"] as? [String: Any],
       !rawPayload.isEmpty {
      var converted: [AnyHashable: Any] = [:]
      for (k, v) in rawPayload { converted[k as AnyHashable] = v }
      notificationUserInfo = converted
    }

    var initialScreen: BridgeInitialScreen = .home(.mainFeed)
    if let dict = options as? [String: Any],
       let initialScreenMap = dict["initialScreen"] as? [String: Any] {
      if notificationUserInfo != nil {
        // The JS layer already enforces this precedence (it drops the initial screen with a
        // warning before calling the bridge); this is the native-side guard for symmetry with
        // Android, so a payload carrying both can never follow two navigations.
        NSLog(
          "[OctopusReactNativeSdk] openUI: both notification and initialScreen were provided — "
            + "following the notification deep link and dropping the initial screen"
        )
      } else if (initialScreenMap["type"] as? String) == "createPost" {
        // Decoded here rather than in decodeBridgeInitialScreen so an invalid prefill rejects
        // the promise with the same error codes as navigateToOctopusCreatePost, instead of
        // silently folding to the main feed. No prefill fields at all means a blank editor.
        let rawPrefilledPost = RawPrefilledPost(initialScreenMap)
        if !rawPrefilledPost.isEmpty {
          do {
            let prefilledPost = try rawPrefilledPost.build()
            initialScreen = .home(.createPost(.init(prefilledPost: prefilledPost)))
          } catch let error as OctopusPrefilledPost.ValidationError {
            reject(error.toBridgeErrorCode(), error.debugDescription, error)
            return
          } catch let validationError as OctopusLocalizedText.ValidationError {
            let (code, error) = validationError.bridgeRejection(
              fallbackCode: "NAVIGATE_TO_CREATE_POST_ERROR")
            reject(code, error.localizedDescription, error)
            return
          } catch {
            reject("NAVIGATE_TO_CREATE_POST_ERROR", error.localizedDescription, error)
            return
          }
        } else {
          initialScreen = .home(.createPost(.init(prefilledPost: nil)))
        }
      } else {
        initialScreen = decodeBridgeInitialScreen(initialScreenMap)
      }
    }

    // Parity wave — navigation & theme. `navigationMode` defaults to `.navigationStack` — the
    // TS layer always sends a concrete value (see `openUI.ts`'s `?? 'navigationStack'`), and
    // `decodeNavigationMode`'s own nil/unrecognized fallback matches, deliberately not the
    // native SDK's own `.automatic` default (iso with Flutter — see the type's TSDoc for why).
    // The leading-action tap notifies JS and then dismisses the fullscreen UI exactly like the
    // native default back arrow does — mirroring Android's `onSdkBackRequested`, which is
    // unconditionally wired regardless of icon variant. Notify-then-close, in that order and
    // deliberately not delegated to JS: the container is the SDK's own full-screen modal, which
    // a user has no system gesture out of, so a host that registered no `onBackRequested` — or
    // one whose handler forgets `closeUI()` — must not be able to strand them in it.
    // `OpenUIOptions.onBackRequested`'s TSDoc states the same contract for hosts.
    let navigationMode = decodeNavigationMode(
      (options as? [String: Any])?["navigationMode"] as? String
    )
    enqueueSessionWork { finish in
      defer { finish() }
      guard let octopus = self.octopusSDK else {
        reject("OPEN_UI_ERROR", "SDK not initialized. Call initialize() first.", nil)
        return
      }
      let navBarLeadingAction = self.decodeNavBarLeadingAction(
        (options as? [String: Any])?["navBarLeadingAction"] as? String,
        onTap: { [weak self] in
          self?.eventManager.emitFullscreenBackRequested()
          try? self?.uiManager.closeUI()
        }
      )
      do {
        try self.uiManager.openUI(
          octopus: octopus,
          theme: self.theme,
          logoSource: self.logoSource,
          iconSources: self.iconSources,
          fontConfiguration: self.fontConfiguration,
          uiConfiguration: self.uiConfiguration,
          applyInterception: { [weak self] in
            self?.applyInterception(urls: interceptUrls, profileTaps: interceptProfileTaps, on: octopus)
          },
          notificationUserInfo: notificationUserInfo,
          topAppBar: self.topAppBar,
          initialScreen: initialScreen,
          navigationMode: navigationMode,
          navBarLeadingAction: navBarLeadingAction
        )
        resolve(nil)
      } catch {
        reject("OPEN_UI_ERROR", error.localizedDescription, error)
      }
    }
  }

  // MARK: - Navigation & theme parity helpers

  /// `nil` or an unrecognized wire value both fall back to `.navigationStack` — RN's own
  /// documented default on both entry points (deliberately not the native SDK's own
  /// `.automatic`, which the JS layer always overrides by sending a concrete value; this
  /// fallback only guards against that contract being bypassed, e.g. a stale JS bundle). Same
  /// permissiveness as the rest of this file's string-keyed option decoding: an unrecognized
  /// string is treated the same as absent, rather than rejected.
  private func decodeNavigationMode(_ raw: String?) -> OctopusNavigationMode {
    raw == "automatic" ? .automatic : .navigationStack
  }

  private func decodeNavBarLeadingAction(
    _ raw: String?, onTap: @escaping () -> Void
  ) -> OctopusNavBarLeadingAction? {
    switch raw {
    case "close": return .close(onTap: onTap)
    case "back": return .back(onTap: onTap)
    default: return nil
    }
  }

  /// Same decode as `decodeNavBarLeadingAction`, plus the `showBackButton` backfill
  /// `OctopusUIView` needs and `openUI` does not: `OctopusHomeScreen` only shows its native
  /// default leading icon when `presentationMode.wrappedValue.isPresented` — true for
  /// `openUI`'s modally-presented `UIHostingController`, but false for an embedded view that
  /// has a host exit: `OctopusHostingController` hides the host's presentation from
  /// SwiftUI then. Without this backfill, `showBackButton: true` would render no icon at all
  /// on the embedded view.
  /// Matches the Flutter iOS bridge's own backfill for the same reason.
  ///
  /// The tap closure forwards to the view's `onBackRequested` direct event (issue #36) — the
  /// RN analog of Flutter's Dart-level `onBack`, wired per-view through
  /// `OctopusEmbeddedContainerView`. The native SDK only invokes it on its root screen (its
  /// internal navigation pops sub-screens itself), so the event fires exactly when the host
  /// is the only party left able to react.
  private func embeddedNavBarLeadingAction(
    raw: String?, showBackButton: Bool, onTap: @escaping () -> Void
  ) -> OctopusNavBarLeadingAction? {
    if let action = decodeNavBarLeadingAction(raw, onTap: onTap) {
      return action
    }
    return showBackButton ? .back(onTap: onTap) : nil
  }

  /// Merges a per-view top-app-bar override onto the global `topAppBar` config from
  /// `initialize()`, mirroring the Android bridge's `OctopusContent` precedence: an explicit
  /// override always wins, an unset one falls back to the global config, which itself falls
  /// back to the native default. A non-nil `titleOverride` always switches the merged config
  /// to text mode, regardless of the global config's own `titleType` — matching Android's
  /// `navBarTitleOverride ?: topAppBarConfig?.takeIf { it.titleType == "text" }?.titleText`
  /// only in effect, not literally: there, a title override is unconditional too.
  private func mergedTopAppBar(
    titleOverride: String?, primaryColorOverride: NSNumber?, centeredOverride: NSNumber?
  ) -> OctopusTopAppBarConfig? {
    guard titleOverride != nil || primaryColorOverride != nil || centeredOverride != nil else {
      return topAppBar
    }
    return OctopusTopAppBarConfig(
      titleType: titleOverride != nil ? "text" : topAppBar?.titleType,
      titleText: titleOverride ?? topAppBar?.titleText,
      centered: centeredOverride?.boolValue ?? topAppBar?.centered ?? false,
      coloredBackground: primaryColorOverride?.boolValue ?? topAppBar?.coloredBackground ?? false
    )
  }

  @objc(handleUrlStrategy:withStrategy:)
  func handleUrlStrategy(url: String, strategy: String) -> Void {
    guard strategy == "handledByOctopus" else { return }
    guard let urlObj = URL(string: url) else { return }
    DispatchQueue.main.async {
      UIApplication.shared.open(urlObj)
    }
  }

  @objc(closeUI:withRejecter:)
  func closeUI(resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {
    DispatchQueue.main.async {
      do {
        try self.uiManager.closeUI {
          resolve(nil)
        }
      } catch {
        reject("CLOSE_UI_ERROR", error.localizedDescription, error)
      }
    }
  }

  private func applyInterception(urls: Bool, profileTaps: Bool, on octopus: OctopusSDK) {
    if urls {
      octopus.set(onNavigateToURLCallback: { [weak self] url in
        self?.eventManager.emitNavigateToUrl(url: url.absoluteString)
        return .handledByApp
      })
    } else {
      octopus.set(onNavigateToURLCallback: nil)
    }
    applyProfileTapInterception(profileTaps, on: octopus)
  }

  /// Wires — or unwires — the Unified Profile callbacks on the native SDK.
  ///
  /// Both callbacks are keyed on the same host opt-in (`interceptProfileTaps`), and the opt-in
  /// is what the bridge has instead of a listener count: the native SDK treats a non-nil
  /// callback as the *activation switch* for Unified Profile, so wiring one speculatively
  /// would replace the SDK's own profile screens with a dead end for every host that never
  /// asked for the feature. `NativeEventEmitter` cannot tell us whether a JS listener is live
  /// (see `OctopusEventManager.sendEvent`), so the host says so explicitly.
  ///
  /// `onNavigateToProfileEditCallback` rides along because the Android bridge already routes
  /// profile-edit at every Compose entry point it mounts. Without it, the "Edit my profile"
  /// action on the Unified Profile activity screen would be handled on Android and hidden on
  /// iOS — and the same host code would behave differently per platform. It emits the existing
  /// `editUser` event, so no new JS surface is needed.
  private func applyProfileTapInterception(_ intercept: Bool, on octopus: OctopusSDK) {
    guard intercept else {
      octopus.set(onNavigateToProfileCallback: nil)
      octopus.set(onNavigateToProfileEditCallback: nil)
      return
    }
    octopus.set(onNavigateToProfileCallback: { [weak self] clientUserId in
      self?.eventManager.emitNavigateToProfile(clientUserId: clientUserId)
    })
    octopus.set(onNavigateToProfileEditCallback: { [weak self] fieldToEdit in
      self?.eventManager.emitEditUser(profileField: fieldToEdit)
    })
  }

  /// Called by OctopusUIViewManager's container view to embed the native UI (non-fullscreen).
  @MainActor
  @objc func addEmbeddedView(
    containerView: OctopusEmbeddedContainerView,
    interceptUrls: Bool,
    interceptProfileTaps: Bool,
    notification: [String: Any]? = nil,
    initialScreen initialScreenMap: [String: Any]? = nil,
    // Parity wave — navigation & theme
    showBackButton: Bool = false,
    showNavBar: Bool = true,
    navBarTitle: String? = nil,
    navBarPrimaryColor: NSNumber? = nil,
    titleCentered: NSNumber? = nil,
    navigationMode: String? = nil,
    navBarLeadingAction: String? = nil,
    onBackTap: (() -> Void)? = nil
  ) {
    guard let octopus = octopusSDK else { return }
    var notificationUserInfo: [AnyHashable: Any]? = nil
    if let rawPayload = notification?["rawPayload"] as? [String: Any], !rawPayload.isEmpty {
      var converted: [AnyHashable: Any] = [:]
      for (k, v) in rawPayload { converted[k as AnyHashable] = v }
      notificationUserInfo = converted
    }

    // Same decode as openUI, minus the promise: a view prop has nothing to reject into, so an
    // invalid createPost prefill degrades to a blank editor with a log instead of surfacing a
    // NavigateToOctopusCreatePostError. Hosts that need that error use
    // navigateToOctopusCreatePost. Matches the Android embedded prop setter and the Flutter
    // embedded platform view.
    var initialScreen: BridgeInitialScreen = .home(.mainFeed)
    if let initialScreenMap {
      if notificationUserInfo != nil {
        // The JS layer already drops the initial screen with a warning before it reaches the
        // bridge; this is the native-side guard, for symmetry with Android and with openUI.
        NSLog(
          "[OctopusReactNativeSdk] OctopusUIView: both notification and initialScreen were "
            + "provided — following the notification deep link and dropping the initial screen"
        )
      } else if (initialScreenMap["type"] as? String) == "createPost" {
        let rawPrefilledPost = RawPrefilledPost(initialScreenMap)
        if !rawPrefilledPost.isEmpty {
          do {
            let prefilledPost = try rawPrefilledPost.build()
            initialScreen = .home(.createPost(.init(prefilledPost: prefilledPost)))
          } catch {
            NSLog(
              "[OctopusReactNativeSdk] OctopusUIView: initialScreen.createPost prefill rejected "
                + "(\(error)) — opening a blank editor"
            )
            initialScreen = .home(.createPost(.init(prefilledPost: nil)))
          }
        } else {
          initialScreen = .home(.createPost(.init(prefilledPost: nil)))
        }
      } else {
        initialScreen = decodeBridgeInitialScreen(initialScreenMap)
      }
    }

    // Parity wave — navigation & theme. `showNavBar: false` has no native counterpart here —
    // OctopusHomeScreen's public init takes no such parameter — so it degrades to a warning
    // instead of hiding anything, matching Flutter's own pre-existing "not yet supported on
    // iOS" gap for the same prop.
    if !showNavBar {
      NSLog(
        "[OctopusReactNativeSdk] OctopusUIView: showNavBar: false is not supported on iOS — "
          + "the native top app bar is always shown"
      )
    }

    let leadingAction = embeddedNavBarLeadingAction(
      raw: navBarLeadingAction, showBackButton: showBackButton, onTap: { onBackTap?() }
    )
    // A root post editor with a host exit closes through the host on publish, like on
    // Android: the native editor's own close after a publish is neutralized by
    // `OctopusHostingController` (it would dismiss or pop the host's controller).
    if leadingAction != nil, case .home(.createPost) = initialScreen {
      containerView.routePublishToBackRequested(
        octopus.eventPublisher
          .compactMap { event -> Void? in
            if case .postCreated = event { return () }
            return nil
          }
          .eraseToAnyPublisher()
      )
    }

    uiManager.addEmbeddedView(
      to: containerView,
      octopus: octopus,
      theme: theme,
      logoSource: logoSource,
      iconSources: iconSources,
      fontConfiguration: fontConfiguration,
      uiConfiguration: uiConfiguration,
      applyInterception: { [weak self] in
        self?.applyInterception(urls: interceptUrls, profileTaps: interceptProfileTaps, on: octopus)
      },
      notificationUserInfo: notificationUserInfo,
      topAppBar: mergedTopAppBar(
        titleOverride: navBarTitle,
        primaryColorOverride: navBarPrimaryColor,
        centeredOverride: titleCentered
      ),
      initialScreen: initialScreen,
      navigationMode: decodeNavigationMode(navigationMode),
      navBarLeadingAction: leadingAction
    )
  }

  @objc(updateColorScheme:forced:withResolver:withRejecter:)
  func updateColorScheme(colorScheme: String?, forced: Bool, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {
    // The theme's adaptive colors follow the trait collection on their own, so the system path
    // needs nothing here. A scheme forced through setThemeMode() is applied as an
    // interface-style override on the SDK's own hosting controllers — live, and without
    // touching the host app's appearance.
    let style: UIUserInterfaceStyle
    switch (forced, colorScheme) {
    case (true, "dark"): style = .dark
    case (true, "light"): style = .light
    case (true, _):
      // A forced scheme that is neither "light" nor "dark" used to fall into the `default`
      // arm and silently become `.unspecified`: the caller was told the force had been
      // applied while the UI kept following the system. Reported instead, with the same
      // (code, message, error) triple every other rejection here uses and the same
      // INVALID_ARGS code Android answers with — `RCTPromiseRejectBlock` is
      // `(NSString *code, NSString *message, NSError *error)`, and anything else in the
      // third slot aborts inside `RCTJSErrorFromCodeMessageAndNSError` (issue #257).
      reject(
        "INVALID_ARGS",
        "Unknown color scheme: \(colorScheme ?? "null"). Expected \"light\" or \"dark\" when forced.",
        nil
      )
      return
    default: style = .unspecified
    }
    // Resolved from inside the hop, so the promise settles once the override is actually on
    // the hosting controllers rather than one run loop before it.
    DispatchQueue.main.async {
      self.uiManager.setForcedInterfaceStyle(style)
      resolve(nil)
    }
  }

  // MARK: - Notification management

  @objc(updateNotSeenNotificationsCount:withRejecter:)
  func updateNotSeenNotificationsCount(resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {
    guard let octopus = octopusSDK else {
      reject("UPDATE_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }

    Task {
      do {
        try await octopus.updateNotSeenNotificationsCount()
        resolve(nil)
      } catch {
        reject("UPDATE_ERROR", error.localizedDescription, error)
      }
    }
  }

  @objc(registerPushNotificationToken:withResolver:withRejecter:)
  func registerPushNotificationToken(
    token: NSString,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("REGISTER_TOKEN_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    let trimmed = (token as String).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      reject("INVALID_ARGS", "token is required and must be non-empty", nil)
      return
    }
    octopus.set(notificationDeviceToken: trimmed)
    resolve(nil)
  }

  // MARK: - Analytics (custom events)

  @objc(trackCustomEvent:withProperties:withResolver:withRejecter:)
  func trackCustomEvent(
    name: String,
    properties: NSDictionary?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("TRACK_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedName.isEmpty else {
      reject("INVALID_ARGS", "name is required and must be non-empty", nil)
      return
    }
    let props = dictionaryToStringMap(properties) ?? [:]
    let customEvent = CustomEvent(
      name: trimmedName,
      properties: props.mapValues { Octopus.CustomEvent.PropertyValue(value: $0) }
    )
    Task {
      do {
        try await octopus.track(customEvent: customEvent)
        resolve(nil)
      } catch {
        reject("TRACK_ERROR", error.localizedDescription, error)
      }
    }
  }

  /// Converts NSDictionary to [String: String]. Only string values are included.
  private func dictionaryToStringMap(_ dict: NSDictionary?) -> [String: String]? {
    guard let dict = dict as? [String: Any] else { return nil }
    var result: [String: String] = [:]
    for (key, value) in dict {
      if let str = value as? String {
        result[key] = str
      }
    }
    return result
  }

  // MARK: - Community access override

  @objc(overrideCommunityAccess:withResolver:withRejecter:)
  func overrideCommunityAccess(
    hasAccess: Bool,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("OVERRIDE_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    Task {
      do {
        try await octopus.overrideCommunityAccess(hasAccess)
        resolve(nil)
      } catch {
        reject("OVERRIDE_ERROR", error.localizedDescription, error)
      }
    }
  }

  // MARK: - Track community access (analytics only)

  @objc(trackCommunityAccess:withResolver:withRejecter:)
  func trackCommunityAccess(
    hasAccess: Bool,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("TRACK_ACCESS_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    octopus.track(hasAccessToCommunity: hasAccess)
    resolve(nil)
  }

  // MARK: - Sync follow groups

  @objc(syncFollowGroups:withResolver:withRejecter:)
  func syncFollowGroups(
    rawActions: NSArray,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("not_connected", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    let inputs = rawActions as? [[String: Any]] ?? []
    if inputs.isEmpty {
      resolve([] as [[String: Any]])
      return
    }
    let actions: [OctopusSyncFollowGroup.Action] = inputs.compactMap { m in
      guard let groupId = m["groupId"] as? String,
            let followed = m["followed"] as? Bool,
            let ms = m["actionDateMs"] as? NSNumber
      else {
        NSLog("[OctopusSDK] syncFollowGroups: dropping malformed action \(m). Expected groupId/followed/actionDateMs.")
        return nil
      }
      let date = Date(timeIntervalSince1970: ms.doubleValue / 1000.0)
      return OctopusSyncFollowGroup.Action(groupId: groupId, followed: followed, actionDate: date)
    }
    Task {
      do {
        let nativeResults = try await octopus.syncFollowGroups(actions: actions)
        let payload: [[String: Any]] = nativeResults.map { r in
          ["groupId": r.groupId, "status": r.status.toWireValue()]
        }
        resolve(payload)
      } catch let error as OctopusSyncFollowGroup.Error {
        let code: String
        switch error {
        case .notConnected: code = "not_connected"
        case .noNetwork:    code = "no_network"
        case .server:       code = "server"
        case .other:        code = "other"
        }
        reject(code, String(describing: error), error)
      } catch {
        reject("other", error.localizedDescription, error)
      }
    }
  }

  // MARK: - Locale override

  @objc(overrideDefaultLocale:withCountryCode:withResolver:withRejecter:)
  func overrideDefaultLocale(
    languageCode: NSString?,
    countryCode: NSString?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("LOCALE_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    let locale: Locale?
    if let lang = languageCode as String? {
      if let country = countryCode as String? {
        locale = Locale(identifier: "\(lang)-\(country)")
      } else {
        locale = Locale(identifier: lang)
      }
    } else {
      locale = nil
    }
    // The native SDK publishes the locale synchronously on the calling thread to `@MainActor`
    // UI subscribers (`LanguageManager`, the home screen view model). Built in Swift 6 mode,
    // which Swift Package Manager does, they assert the main queue: called from this module's
    // queue, a language change killed the app with `dispatch_assert_queue_fail`.
    Task { @MainActor in
      octopus.overrideDefaultLocale(with: locale)
      resolve(nil)
    }
  }

  // MARK: - Reactions

  @objc(setReaction:reaction:withResolver:withRejecter:)
  func setReaction(
    postId: String,
    reaction: String?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("SET_REACTION_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    let reactionKind: OctopusReactionKind?
    if let reaction {
      guard let mapped = ReactionKindMapper.fromReactNativeString(reaction) else {
        reject("UNKNOWN_REACTION", "Unknown reaction: \(reaction)", nil)
        return
      }
      reactionKind = mapped
    } else {
      reactionKind = nil
    }
    Task {
      do {
        try await octopus.set(reaction: reactionKind, postId: postId)
        resolve(nil)
      } catch let error as OctopusSetReactionError {
        let (code, message) = error.toBridgeError()
        reject(code, message, error)
      } catch {
        reject("SET_REACTION_ERROR", error.localizedDescription, error)
      }
    }
  }

  // MARK: - Community data

  /// `profileId` / `clientUserId` mirror the JS-facing call order (see `fetchCommunityData.ts`).
  /// The JS layer already enforces exactly one is non-null before calling the bridge
  /// (`requireExactlyOneMemberId`); this still defends against a stale/hand-rolled caller.
  @objc(fetchCommunityData:clientUserId:withResolver:withRejecter:)
  func fetchCommunityData(
    profileId: String?,
    clientUserId: String?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("FETCH_COMMUNITY_DATA_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    Task {
      do {
        let data: OctopusCommunityData?
        if let profileId, !profileId.isEmpty {
          data = try await octopus.fetchCommunityData(profileId: profileId)
        } else if let clientUserId, !clientUserId.isEmpty {
          data = try await octopus.fetchCommunityData(clientUserId: clientUserId)
        } else {
          reject("INVALID_ARGS", "One of profileId or clientUserId is required", nil)
          return
        }
        resolve(data.map { CommunityDataMapper.toDictionary($0) })
      } catch {
        reject("SERVER_ERROR", error.localizedDescription, error)
      }
    }
  }

  private func observeRepository<Value>(
    _ publisher: @escaping (OctopusSDK) -> AnyPublisher<Value, Never>,
    receiveValue: @escaping (Value) -> Void
  ) -> AnyCancellable {
    observationSDK
      .map { sdk -> AnyPublisher<Value, Never> in
        guard let sdk else { return Empty().eraseToAnyPublisher() }
        return publisher(sdk).receive(on: DispatchQueue.main).eraseToAnyPublisher()
      }
      .switchToLatest()
      .sink(receiveValue: receiveValue)
  }

  @objc(startObservingCommunityData:clientUserId:withResolver:withRejecter:)
  func startObservingCommunityData(
    profileId: String?,
    clientUserId: String?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    DispatchQueue.main.async { [self] in
      guard octopusSDK != nil else {
        reject("START_OBSERVING_COMMUNITY_DATA_ERROR", "SDK not initialized. Call initialize() first.", nil)
        return
      }
      let publisher: (OctopusSDK) -> AnyPublisher<OctopusCommunityData?, Never>
      if let profileId, !profileId.isEmpty {
        publisher = { $0.communityDataPublisher(profileId: profileId) }
      } else if let clientUserId, !clientUserId.isEmpty {
        publisher = { $0.communityDataPublisher(clientUserId: clientUserId) }
      } else {
        reject("INVALID_ARGS", "One of profileId or clientUserId is required", nil)
        return
      }
      // A new subscription replaces any previous one — only one observation is ever active,
      // mirroring the Android bridge's single-`Job` behavior.
      communityDataCancellable?.cancel()
      communityDataCancellable = observeRepository(publisher) { [weak self] data in
        self?.eventManager.emitCommunityDataChanged(data: data)
      }
      resolve(nil)
    }
  }

  @objc(stopObservingCommunityData:withRejecter:)
  func stopObservingCommunityData(
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    DispatchQueue.main.async { [self] in
      communityDataCancellable?.cancel()
      communityDataCancellable = nil
      resolve(nil)
    }
  }

  // MARK: - Debug overrides (testing only)

  @objc(debugOverrideProfileFieldsLock:withResolver:withRejecter:)
  func debugOverrideProfileFieldsLock(
    lock: NSDictionary?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("OVERRIDE_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    let mapped = DebugOverrideMappers.toProfileFieldsLock(lock)
    Task { @MainActor in
      octopus.debugOverrideProfileFieldsLock(mapped)
      resolve(nil)
    }
  }

  @objc(debugOverrideContentOptions:withResolver:withRejecter:)
  func debugOverrideContentOptions(
    options: NSDictionary?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("OVERRIDE_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    let mapped = DebugOverrideMappers.toContentOptions(options)
    Task { @MainActor in
      octopus.debugOverrideContentOptions(mapped)
      resolve(nil)
    }
  }

  @objc(debugOverrideTermsAcceptanceMode:withResolver:withRejecter:)
  func debugOverrideTermsAcceptanceMode(
    mode: String?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("OVERRIDE_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    let mapped = DebugOverrideMappers.toTermsAcceptanceMode(mode)
    if mode != nil && mapped == nil {
      reject("INVALID_ARGS", "Unknown terms acceptance mode: \(mode!)", nil)
      return
    }
    Task { @MainActor in
      octopus.debugOverrideTermsAcceptanceMode(mapped)
      resolve(nil)
    }
  }

  @objc(debugOverrideExposeClientUserId:withResolver:withRejecter:)
  func debugOverrideExposeClientUserId(
    enabled: NSDictionary?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("OVERRIDE_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    // Tri-state travels as `{ value } | nil` — a primitive bool cannot carry
    // the "clear the override" case across the bridge.
    let mapped = (enabled?["value"] as? NSNumber)?.boolValue
    Task { @MainActor in
      octopus.debugOverrideExposeClientUserId(mapped)
      resolve(nil)
    }
  }

  @objc(debugOverrideForceNicknameChoice:withResolver:withRejecter:)
  func debugOverrideForceNicknameChoice(
    enabled: NSDictionary?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("OVERRIDE_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    let mapped = (enabled?["value"] as? NSNumber)?.boolValue
    Task { @MainActor in
      octopus.debugOverrideForceNicknameChoice(mapped)
      resolve(nil)
    }
  }

  @objc(debugOverrideConsentTexts:withResolver:withRejecter:)
  func debugOverrideConsentTexts(
    texts: NSDictionary?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("OVERRIDE_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    do {
      let mapped = try DebugOverrideMappers.toConsentTexts(texts)
      Task { @MainActor in
        octopus.debugOverrideConsentTexts(mapped)
        resolve(nil)
      }
    } catch {
      reject("OVERRIDE_ERROR", error.localizedDescription, error)
    }
  }

  /// Debug-only read of the community config the backend currently serves (GetConfig), so the
  /// sample can display the live server state next to the API key it runs on. Resolves `nil`
  /// while no config has been fetched yet. Values reflect any local `debugOverride*` too —
  /// they read the same effective config the UI consumes.
  ///
  /// `OctopusSDK.core` is `package`-visible (reserved for the native UI lib), so this read
  /// goes through `Mirror`; acceptable for a debug affordance, never for shipping API.
  @objc(debugGetCommunityConfig:withRejecter:)
  func debugGetCommunityConfig(
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("CONFIG_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    Task { @MainActor in
      guard
        let core = Mirror(reflecting: octopus).children
          .first(where: { $0.label == "core" })?.value as? OctopusSDKCore
      else {
        reject("CONFIG_ERROR", "Could not reach the SDK core", nil)
        return
      }
      guard let config = core.configRepository.communityConfig else {
        resolve(nil)
        return
      }
      resolve([
        "exposeClientUserId": config.exposeClientUserId,
        "forceNicknameChoice": config.forceNicknameChoice,
        "consentTexts": DebugOverrideMappers.fromConsentTexts(config.consentTexts).map { $0 as Any } ?? NSNull(),
        "forceLoginOnStrongActions": config.forceLoginOnStrongActions,
        "displayAccountAge": config.displayAccountAge,
        "termsAcceptanceMode": String(describing: config.termsAcceptanceMode),
      ])
    }
  }

  // MARK: - Create post

  @objc(navigateToOctopusCreatePost:withResolver:withRejecter:)
  func navigateToOctopusCreatePost(
    options: NSDictionary?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    // Flat `ctaUrl` / `ctaLabel` / `ctaLabelLanguage` / `ctaLabelTexts` top-level keys — not a
    // nested `cta` dictionary. See `src/internals/prefilledPost.ts`, which always sends these
    // flat (mirrors the Android bridge's `RawPrefilledPost.read`).
    let rawPrefilledPost = RawPrefilledPost((options as? [String: Any]) ?? [:])

    let prefilledPost: OctopusPrefilledPost
    do {
      prefilledPost = try rawPrefilledPost.build(
        // `nil` unless JS registered a signer, which keeps hosts that never call
        // `addBridgeShareTokenRequestListener` on the previous unsigned behaviour.
        sign: bridgeShareTokenBroker.signClosureOrNil()
      )
    } catch let error as OctopusPrefilledPost.ValidationError {
      reject(error.toBridgeErrorCode(), error.debugDescription, error)
      return
    } catch let validationError as OctopusLocalizedText.ValidationError {
      let (code, error) = validationError.bridgeRejection(
        fallbackCode: "NAVIGATE_TO_CREATE_POST_ERROR")
      reject(code, error.localizedDescription, error)
      return
    } catch {
      reject("NAVIGATE_TO_CREATE_POST_ERROR", error.localizedDescription, error)
      return
    }

    enqueueSessionWork { finish in
      defer { finish() }
      guard let octopus = self.octopusSDK else {
        reject("NAVIGATE_TO_CREATE_POST_ERROR", "SDK not initialized. Call initialize() first.", nil)
        return
      }
      do {
        try self.uiManager.openUI(
          octopus: octopus,
          theme: self.theme,
          logoSource: self.logoSource,
          iconSources: self.iconSources,
          fontConfiguration: self.fontConfiguration,
          uiConfiguration: self.uiConfiguration,
          applyInterception: { [weak self] in
            self?.applyInterception(urls: false, profileTaps: false, on: octopus)
          },
          topAppBar: self.topAppBar,
          initialScreen: .home(.createPost(.init(prefilledPost: prefilledPost)))
        )
        resolve(nil)
      } catch {
        reject("NAVIGATE_TO_CREATE_POST_ERROR", error.localizedDescription, error)
      }
    }
  }

  // MARK: - Lifecycle management (Parity wave — lifecycle)

  /// Targets a new community using the same required SSO configuration as `initialize`.
  ///
  /// - If an SDK instance already exists, this calls the native instance-level
  ///   `switchCommunity(apiKey:connectionMode:configuration:)`, which reuses the same
  ///   instance and re-registers its state publishers. Rebind targeted observations to its
  ///   new repositories once the switch succeeds.
  /// - If no SDK instance exists yet (never initialized, or after `stop()`), this cold-starts
  ///   one exactly like `initialize()` does, minus the theme/logo/UI parsing that
  ///   `switchCommunity`'s params don't carry.
  @objc(switchCommunity:withResolver:withRejecter:)
  func switchCommunity(params: [String: Any], resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {
    performTransition(resolve, reject) { [self] resolve, reject in
      guard let apiKey = params["apiKey"] as? String else {
        reject("SWITCH_COMMUNITY_ERROR", "apiKey is required", nil)
        return
      }
      guard let connectionModeMap = params["connectionMode"] as? [String: Any] else {
        reject("SWITCH_COMMUNITY_ERROR", "connectionMode is required", nil)
        return
      }

      do {
        var options = params
        options["appManagedAudioSession"] = initializedAppManagedAudioSession
        let connectionMode = try sdkInitializer.parseConnectionMode(from: connectionModeMap, eventManager: eventManager)
        let configuration = try sdkInitializer.parseConfiguration(from: options)

        try sdkInitializer.declareSdkFamily(options: options)
        guard let octopus = octopusSDK, ssoAuthenticator != nil else {
          // Cold start: no instance to call switchCommunity on yet.
          octopusSDK = try sdkInitializer.initialize(options: options, eventManager: eventManager)
          cancellables.removeAll()
          ssoAuthenticator = OctopusSSOAuthenticator(octopusSDK: octopusSDK!, eventManager: eventManager)
          startObservingReactiveEvents()
          observationSDK.send(octopusSDK)
          resolve("cold")
          return
        }

        // The authenticator serializes transitions for this instance. Rebuilding the bridge's
        // SDK while one is suspended must publish the replacement immediately.
        let operation = endSSOSession { @MainActor in
          guard self.octopusSDK === octopus else { throw CancellationError() }
          self.observationSDK.send(nil)
          defer {
            if self.octopusSDK === octopus && self.ssoAuthenticator != nil {
              self.observationSDK.send(octopus)
            }
          }
          try await octopus.switchCommunity(apiKey: apiKey, connectionMode: connectionMode, configuration: configuration)
        }
        Task { @MainActor in
          do {
            try await operation.value
            guard self.octopusSDK === octopus && self.ssoAuthenticator != nil else { throw CancellationError() }
          } catch {
            reject("SWITCH_COMMUNITY_ERROR", error.localizedDescription, error)
            return
          }
          resolve(nil)
        }
      } catch {
        reject("SWITCH_COMMUNITY_ERROR", error.localizedDescription, error)
      }
    }
  }

  /// iOS has no native `reset()`; `disconnectUser()` is the closest approximation (clears the
  /// local user/session state) — same approximation the Flutter plugin uses. No-op if never
  /// initialized. The SDK instance itself stays alive.
  ///
  /// Parity wave — lifecycle: uses the `async throws` overload of `disconnectUser()`, awaited
  /// inside a `Task`, and resolves only once it completes — the fire-and-forget sync overload
  /// used to resolve the promise before the disconnect had actually finished, contradicting
  /// `reset()`'s TSDoc ("resolves when the reset completes").
  @objc(reset:withRejecter:)
  func reset(resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {
    performTransition(resolve, reject) { [self] resolve, reject in
      guard let octopus = octopusSDK else {
        resolve(nil)
        return
      }
      let operation = endSSOSession { try await octopus.disconnectUser() }
      Task {
        do {
          try await operation.value
          resolve(nil)
        } catch {
          reject("RESET_ERROR", error.localizedDescription, error)
        }
      }
    }
  }

  /// iOS has no native `stop()`; this tears the bridge down to an uninitialized state the same
  /// way `deinit`/`invalidate` do — same approximation the Flutter plugin uses. No-op if
  /// already stopped. Deliberately does not touch `isInitialised` event emission (owned by a
  /// different parity chantier) — this only performs the underlying teardown.
  ///
  /// Parity wave — lifecycle: same fix as `reset()` above — awaits the `async throws`
  /// `disconnectUser()` overload before tearing down and resolving, instead of the
  /// fire-and-forget sync one.
  @objc(stop:withRejecter:)
  func stop(resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) -> Void {
    performTransition(resolve, reject) { [self] resolve, reject in
      guard let octopus = octopusSDK else {
        cleanup { resolve(self.octopusSDK == nil) }
        return
      }
      let operation = endSSOSession { try await octopus.disconnectUser() }
      ssoAuthenticator = nil
      Task { @MainActor in
        do {
          try await operation.value
        } catch {
          // Matches the previous fire-and-forget behaviour's intent for `stop()`: teardown must
          // still happen even if the disconnect itself failed (e.g. already disconnected), so
          // this is logged-and-continued rather than rejected — the same "log, don't propagate"
          // choice the native fire-and-forget overload made internally.
          NSLog("[OctopusReactNativeSdk] stop(): error while disconnecting user, tearing down anyway: \(error)")
        }
        guard self.octopusSDK === octopus else {
          resolve(false)
          return
        }
        cleanup { resolve(self.octopusSDK == nil) }
      }
    }
  }

  // MARK: - Groups & entitlements (Parity wave — groups & entitlements)

  /// The four `guard let octopus = octopusSDK` checks below (`fetchGroups`, `followGroup`,
  /// `unfollowGroup`, `refreshEntitlements`) reject with a dedicated `NOT_INITIALIZED` code,
  /// unlike every pre-existing not-initialized guard elsewhere in this file, which rejects with
  /// the call's generic fallback code (`SET_REACTION_ERROR`, `OVERRIDE_ERROR`, …). A business
  /// code was used here at first (`NOT_CONNECTED` / `USER_NOT_CONNECTED`), but those are
  /// documented as "no user is connected" — a host that catches one and prompts for login would
  /// react wrongly to a missing `initialize()`. `NOT_INITIALIZED` matches the Flutter plugin's
  /// own guard for these same two calls, and Android now rejects the same condition with the
  /// same code (see `OctopusReactModule.kt`'s `fetchGroups` doc comment).
  @objc(fetchGroups:withRejecter:)
  func fetchGroups(
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("NOT_INITIALIZED", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    Task {
      do {
        try await octopus.fetchGroups()
        let payload = octopus.groups.map { $0.toDictionary() }
        resolve(payload)
      } catch {
        let (code, message) = error.toFetchGroupsBridgeError()
        reject(code, message, error)
      }
    }
  }

  /// iOS has no native per-group follow method: this delegates to the batch
  /// `syncFollowGroups` API with a single action, mirroring the approach already shipped by
  /// the Flutter SDK's own iOS plugin (`syncSingleFollowAction`).
  @objc(followGroup:withResolver:withRejecter:)
  func followGroup(
    groupId: String,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("NOT_INITIALIZED", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    Task {
      await singleGroupFollowAction(octopus: octopus, groupId: groupId, followed: true, resolve: resolve, reject: reject)
    }
  }

  /// See `followGroup` — same single-action `syncFollowGroups` bridging. iOS has no
  /// equivalent of Android's `LAST_FOLLOWED_GROUP` guard: unfollowing the user's last
  /// followed group succeeds silently here.
  @objc(unfollowGroup:withResolver:withRejecter:)
  func unfollowGroup(
    groupId: String,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("NOT_INITIALIZED", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    Task {
      await singleGroupFollowAction(octopus: octopus, groupId: groupId, followed: false, resolve: resolve, reject: reject)
    }
  }

  /// Shared by `followGroup` / `unfollowGroup` — runs a single-action `syncFollowGroups` and
  /// translates the per-action `Status` into the `GroupFollowUnfollowErrorCode` union
  /// documented on `groupFollowUnfollowError.ts`.
  private func singleGroupFollowAction(
    octopus: OctopusSDK,
    groupId: String,
    followed: Bool,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) async {
    let action = OctopusSyncFollowGroup.Action(groupId: groupId, followed: followed, actionDate: Date())
    do {
      let results = try await octopus.syncFollowGroups(actions: [action])
      guard let first = results.first else {
        reject("GROUP_FOLLOW_UNFOLLOW_ERROR", "Empty syncFollowGroups response", nil)
        return
      }
      if let (code, message) = first.status.toGroupFollowUnfollowBridgeError() {
        reject(code, message, nil)
      } else {
        resolve(nil)
      }
    } catch let error as OctopusSyncFollowGroup.Error {
      let (code, message) = error.toGroupFollowUnfollowBridgeError()
      reject(code, message, error)
    } catch {
      reject("GROUP_FOLLOW_UNFOLLOW_ERROR", error.localizedDescription, error)
    }
  }

  @objc(refreshEntitlements:withRejecter:)
  func refreshEntitlements(
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("NOT_INITIALIZED", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    Task {
      do {
        try await octopus.refreshEntitlements()
        resolve(nil)
      } catch let error as OctopusRefreshEntitlementsError {
        let (code, message) = error.toBridgeError()
        reject(code, message, error)
      } catch {
        reject("REFRESH_ENTITLEMENTS_ERROR", error.localizedDescription, error)
      }
    }
  }

  // MARK: - Parity wave — client-object bridge

  /// Fetches the bridge post linked to a client object, creating it on first call.
  ///
  /// `tokenProviderId` routes signing requests to this call's JS provider. Without it the
  /// globally registered signer is used, or the post is created unsigned if none exists.
  ///
  /// A `null` JS reply reaches `tokenProvider` as `nil`, so the post is created unsigned, as on
  /// Android.
  @objc(fetchOrCreateClientObjectRelatedPost:tokenProviderId:withResolver:withRejecter:)
  func fetchOrCreateClientObjectRelatedPost(
    clientPost: NSDictionary,
    tokenProviderId: String?,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    guard let octopus = octopusSDK else {
      reject("CLIENT_POST_ERROR", "SDK not initialized. Call initialize() first.", nil)
      return
    }
    let decoded: Octopus.ClientPost
    do {
      decoded = try ClientObjectMappers.decodeClientPost((clientPost as? [String: Any]) ?? [:])
    } catch let validationError as OctopusLocalizedText.ValidationError {
      let (code, error) = validationError.bridgeRejection(fallbackCode: "CLIENT_POST_ERROR")
      reject(code, error.localizedDescription, error)
      return
    } catch {
      reject("INVALID_ARGS", error.localizedDescription, error)
      return
    }

    let sign = bridgeShareTokenBroker.signClosureOrNil(tokenProviderId: tokenProviderId)
    let tokenProvider: @Sendable (String) async throws -> String? = { bridgeFingerprint in
      guard let sign else { return nil }
      return try await sign(bridgeFingerprint)
    }

    Task {
      defer {
        if let tokenProviderId {
          bridgeShareTokenBroker.cancelRequests(tokenProviderId: tokenProviderId)
        }
      }
      do {
        let post = try await octopus.fetchOrCreateClientObjectRelatedPost(
          content: decoded, tokenProvider: tokenProvider
        )
        resolve(ClientObjectMappers.serializeOctopusPost(post))
      } catch let error as ClientPostError {
        let (code, message) = error.toBridgeError()
        reject(code, message, error)
      } catch {
        reject("CLIENT_POST_ERROR", error.localizedDescription, error)
      }
    }
  }

  /// Starts a per-subscription observation of the bridge post for `clientObjectId`, forwarding
  /// each emission (the post, or `null`) as a `clientObjectPostChanged` event tagged with
  /// `observationId`. The first emission replays the current value to the JS listener that just
  /// subscribed.
  @objc(startObservingClientObjectRelatedPost:clientObjectId:withResolver:withRejecter:)
  func startObservingClientObjectRelatedPost(
    observationId: String,
    clientObjectId: String,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    DispatchQueue.main.async { [self] in
      guard octopusSDK != nil else {
        reject(
          "START_OBSERVING_CLIENT_OBJECT_POST_ERROR",
          "SDK not initialized. Call initialize() first.",
          nil
        )
        return
      }
      clientObjectPostCancellables.removeValue(forKey: observationId)?.cancel()
      clientObjectPostCancellables[observationId] = observeRepository(
        { $0.getClientObjectRelatedPostPublisher(clientObjectId: clientObjectId) }
      ) { [weak self] post in
        self?.eventManager.emitClientObjectPostChanged(
          observationId: observationId,
          post: post.map { ClientObjectMappers.serializeOctopusPost($0) }
        )
      }
      resolve(nil)
    }
  }

  /// Tears down the observation started under `observationId`. Unknown ids are a no-op.
  @objc(stopObservingClientObjectRelatedPost:withResolver:withRejecter:)
  func stopObservingClientObjectRelatedPost(
    observationId: String,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    DispatchQueue.main.async { [self] in
      clientObjectPostCancellables.removeValue(forKey: observationId)?.cancel()
      resolve(nil)
    }
  }

  @objc(registerNavigateToClientObjectCallback:withRejecter:)
  func registerNavigateToClientObjectCallback(
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    isNavigateToClientObjectRegistered = true
    applyNavigateToClientObjectCallback()
    resolve(nil)
  }

  /// Stops delivering `navigateToClientObject` to JS.
  ///
  /// The native callback itself stays installed: `set(displayClientObjectCallback:)` takes a
  /// **non-optional** closure, so iOS has no way to clear it. The "view object" button is keyed
  /// on that callback being non-nil, so on iOS it remains visible until the SDK is
  /// re-initialized, whereas Android hides it the next time the UI is composed. Documented on
  /// `setNavigateToClientObjectCallback`; the flag is what keeps the tap from reaching a JS
  /// callback the host has already withdrawn.
  @objc(unregisterNavigateToClientObjectCallback:withRejecter:)
  func unregisterNavigateToClientObjectCallback(
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    isNavigateToClientObjectRegistered = false
    resolve(nil)
  }

  private func applyNavigateToClientObjectCallback() {
    guard isNavigateToClientObjectRegistered, let octopus = octopusSDK else { return }
    octopus.set(displayClientObjectCallback: { [weak self] objectId in
      guard let self, self.isNavigateToClientObjectRegistered else { return }
      self.eventManager.emitNavigateToClientObject(objectId: objectId)
    })
  }

  deinit {
    ssoAuthenticator?.endSession {}
    DispatchQueue.main.async { [uiManager] in uiManager.cleanup {} }
  }

  @MainActor private func cleanup(completion: @escaping () -> Void = {}) {
    cancellables.removeAll()
    communityDataCancellable?.cancel()
    communityDataCancellable = nil
    // Parity wave — client-object bridge
    clientObjectPostCancellables.values.forEach { $0.cancel() }
    clientObjectPostCancellables.removeAll()
    observationSDK.send(nil)
    octopusSDK = nil
    uiManager.cleanup(completion: completion)
  }
  
  private func startObservingReactiveEvents() {
    startObservingNotSeenNotificationsCount()
    startObservingHasAccessToCommunity()
    startObservingCommunityAccessDeniedReason()
    startObservingEvents()
    wireGroupAccessDeniedCallback()
    startObservingProfile()
    startObservingGroups()
    // iOS has no native `isInitialisedFlow`; the presence of an SDK instance is the source of
    // truth, exactly as in the Flutter plugin's `emitIsInitialised`.
    eventManager.emitIsInitialisedChanged(isInitialised: octopusSDK != nil)
  }

  /// Parity wave — groups & entitlements. Unlike the `startObserving*` methods above, this is
  /// not a Combine subscription to cancel/restart: `OctopusSDK.set(groupAccessDeniedCallback:)`
  /// is a last-write-wins property with no unset operation, so it is simply (re-)assigned here
  /// on every `initialize()`. The event is emitted unconditionally — see
  /// `OctopusEventManager.sendEvent` and `setGroupAccessDeniedCallback.ts` for why no
  /// listener-liveness tracking is needed.
  private func wireGroupAccessDeniedCallback() {
    guard let octopus = octopusSDK else { return }
    octopus.set(groupAccessDeniedCallback: { [weak self] groupId in
      self?.eventManager.emitGroupAccessDenied(groupId: groupId)
    })
  }

  /// Observes `octopus.$profile`, which feeds two channels: `profileChanged` and — derived from the
  /// same value, see `OctopusEventManager.emitConnectionStateChanged(profile:)` —
  /// `connectionStateChanged`.
  ///
  /// One sink rather than two on the same publisher: two would let the profile and the connection
  /// state derived from it reach JS interleaved with a later value's pair, and there is nothing to
  /// gain from observing the same publisher twice.
  private func startObservingProfile() {
    guard let octopus = octopusSDK else { return }
    octopus.$profile
      .receive(on: DispatchQueue.main)
      .sink { [weak self] profile in
        self?.eventManager.emitProfileChanged(profile: profile)
        self?.eventManager.emitConnectionStateChanged(profile: profile)
      }
      .store(in: &cancellables)
  }

  private func startObservingGroups() {
    guard let octopus = octopusSDK else { return }
    octopus.$groups
      .receive(on: DispatchQueue.main)
      .sink { [weak self] groups in
        self?.eventManager.emitGroupsChanged(groups: groups)
      }
      .store(in: &cancellables)
  }

  /// Re-emits the current value of every reactive state channel — the counterpart of the Android
  /// module's method of the same name, and of the Flutter plugin re-sending its snapshot from
  /// `onListen`. `NativeEventEmitter` gives this module no usable "a listener attached" signal
  /// (see `nativeEventGate.test.ts`), so the JS layer asks explicitly the first time it attaches.
  @objc(requestStateSnapshot:withRejecter:)
  func requestStateSnapshot(
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) -> Void {
    DispatchQueue.main.async {
      self.eventManager.emitIsInitialisedChanged(isInitialised: self.octopusSDK != nil)
      if let octopus = self.octopusSDK {
        self.eventManager.emitProfileChanged(profile: octopus.profile)
        self.eventManager.emitGroupsChanged(groups: octopus.groups)
        self.eventManager.emitConnectionStateChanged(profile: octopus.profile)
      }
      resolve(self.octopusSDK != nil)
    }
  }
  
  private func startObservingNotSeenNotificationsCount() {
    guard let octopus = octopusSDK else { return }
    octopus.$notSeenNotificationsCount
      .receive(on: DispatchQueue.main)
      .sink { [weak self] count in
        self?.eventManager.emitNotSeenNotificationsCountChanged(count: count)
      }
      .store(in: &cancellables)
  }
  
  private func startObservingHasAccessToCommunity() {
    guard let octopus = octopusSDK else { return }
    octopus.$hasAccessToCommunity
      .receive(on: DispatchQueue.main)
      .sink { [weak self] hasAccess in
        self?.eventManager.emitHasAccessToCommunityChanged(hasAccess: hasAccess)
      }
      .store(in: &cancellables)
  }
  
  private func startObservingCommunityAccessDeniedReason() {
    guard let octopus = octopusSDK else { return }
    octopus.$communityAccessDeniedReason
      .receive(on: DispatchQueue.main)
      .sink { [weak self] reason in
        self?.eventManager.emitCommunityAccessDeniedReasonChanged(
          reasonName: Self.communityAccessDeniedReasonWireValue(reason))
      }
      .store(in: &cancellables)
  }

  /// The wire value of a native access denied reason: the Android enum name, `nil` for no reason.
  /// A case a newer native SDK adds goes out as `UNKNOWN`, which is also what JS maps any name it
  /// does not know to.
  static func communityAccessDeniedReasonWireValue(_ reason: OctopusCommunityAccessDeniedReason?) -> String? {
    guard let reason else { return nil }
    switch reason {
    case .notInCohort: return "NOT_IN_COHORT"
    case .communityTemporarilyDisabled: return "COMMUNITY_TEMPORARILY_DISABLED"
    case .communityClosed: return "COMMUNITY_CLOSED"
    case .memberExcluded: return "MEMBER_EXCLUDED"
    case .accountBanned: return "ACCOUNT_BANNED"
    case .accountDeleted: return "ACCOUNT_DELETED"
    case .unknown: return "UNKNOWN"
    @unknown default: return "UNKNOWN"
    }
  }

  private func startObservingEvents() {
    guard let octopus = octopusSDK else { return }
    octopus.eventPublisher
      .receive(on: DispatchQueue.main)
      .sink { [weak self] event in
        if let eventData = OctopusEventSerializer.serializeEvent(event) {
          self?.eventManager.emitSDKEvent(eventData: eventData)
        }
      }
      .store(in: &cancellables)
  }

  @objc func invalidate() {
    DispatchQueue.main.async {
      self.ssoAuthenticator = nil
      self.cleanup()
    }
  }
  
  // MARK: - Event Listener Support for NativeEventEmitter
  
  /// Required by `NativeEventEmitter`, which calls it on every `addListener`. Deliberately a
  /// no-op: the counts it reports cannot be attributed to an event name, so
  /// `OctopusEventManager` gates on bridge validity instead of tracking them. Do not delete
  /// — `NativeEventEmitter` warns at runtime when the native module lacks it.
  @objc func addListener(_ eventName: String) {
    // No-op. See the comment above, and `OctopusEventManager.sendEvent`.
  }

  /// Required by `NativeEventEmitter`. Deliberately a no-op — see `addListener(_:)`.
  @objc func removeListeners(_ count: Int) {
    // No-op. See the comment above, and `OctopusEventManager.sendEvent`.
  }
}

private extension OctopusSyncFollowGroup.Status {
  func toWireValue() -> String {
    switch self {
    case .applied:           return "applied"
    case .skipped:           return "skipped"
    case .groupNotFound:     return "group_not_found"
    case .notFollowable:     return "not_followable"
    case .notUnfollowable:   return "not_unfollowable"
    case .alreadyFollowed:   return "already_followed"
    case .alreadyUnfollowed: return "already_unfollowed"
    case .unknownError:      return "unknown_error"
    @unknown default:        return "unknown_error"
    }
  }

  /// Maps a single-action `syncFollowGroups` status to the `GroupFollowUnfollowErrorCode`
  /// union documented on `groupFollowUnfollowError.ts`. `nil` means success — `.applied` and
  /// `.skipped` are both idempotent-success statuses, matching the Flutter iOS plugin's
  /// `syncSingleFollowAction`. iOS has no equivalent of Android's `LAST_FOLLOWED_GROUP` guard.
  func toGroupFollowUnfollowBridgeError() -> (code: String, message: String)? {
    switch self {
    case .applied, .skipped:
      return nil
    case .groupNotFound:
      return ("MISSING_GROUP", "Group not found")
    case .notFollowable, .notUnfollowable:
      return ("UNFOLLOWABLE_GROUP", "Group follow state cannot be changed")
    case .alreadyFollowed:
      return ("GROUP_ALREADY_FOLLOWED", "Group is already followed")
    case .alreadyUnfollowed:
      return ("GROUP_ALREADY_UNFOLLOWED", "Group is already not followed")
    case .unknownError:
      return ("GROUP_FOLLOW_UNFOLLOW_ERROR", "Unknown server error")
    @unknown default:
      return ("GROUP_FOLLOW_UNFOLLOW_ERROR", "Unhandled status")
    }
  }
}

private extension OctopusSetReactionError {
  /// Maps to the JS-facing `SetReactionErrorCode` union documented on `setReaction`.
  func toBridgeError() -> (code: String, message: String) {
    switch self {
    case .unknownReaction:
      return ("UNKNOWN_REACTION", "Unknown reaction.")
    case .postNotFound:
      return ("POST_NOT_FOUND", "Post not found.")
    case .notConnected:
      return ("NOT_CONNECTED", "User is not connected.")
    case .noNetwork:
      return ("NO_NETWORK", "No network connection.")
    case .serverError:
      return ("SERVER_ERROR", debugDescription)
    case .other:
      return ("SET_REACTION_ERROR", debugDescription)
    }
  }
}

// MARK: - Parity wave — groups & entitlements

private extension OctopusGroup {
  /// Converts to the lean, cross-platform-shared wire shape matching `OctopusGroup` in
  /// `src/types/group.ts`.
  func toDictionary() -> [String: Any] {
    [
      "id": id,
      "name": name,
      "isFollowed": isFollowed,
      "canChangeFollowStatus": canChangeFollowStatus,
      "canAccess": canAccess,
      "canCreateChildren": canCreateChildren,
    ]
  }
}

private extension Error {
  /// `fetchGroups()` throws an untyped `Error` on iOS — no native SDK classifies this failure
  /// beyond connection-level codes. This mirrors the string-sniffing workaround already
  /// shipped by the Flutter SDK's own iOS plugin (`encodeUntypedConnectionFailure`).
  func toFetchGroupsBridgeError() -> (code: String, message: String) {
    let message = "\(self)"
    if message.range(of: "noNetwork", options: .caseInsensitive) != nil {
      return ("NO_NETWORK", "No network")
    }
    if message.range(of: "notAuthenticated", options: .caseInsensitive) != nil
      || message.range(of: "notConnected", options: .caseInsensitive) != nil
    {
      return ("NOT_CONNECTED", localizedDescription)
    }
    return ("SERVER_ERROR", localizedDescription)
  }
}

private extension OctopusSyncFollowGroup.Error {
  /// RPC-level `syncFollowGroups` failures translate to the same connection-level codes used
  /// elsewhere on this bridge, so `followGroup` / `unfollowGroup` callers handle them the same
  /// way as any other SDK call.
  func toGroupFollowUnfollowBridgeError() -> (code: String, message: String) {
    switch self {
    case .noNetwork:
      return ("NO_NETWORK", "No network connection.")
    case .notConnected:
      return ("NOT_CONNECTED", "User is not connected.")
    case .server(let underlying):
      return ("SERVER_ERROR", "\(underlying)")
    case .other(let underlying):
      return ("GROUP_FOLLOW_UNFOLLOW_ERROR", underlying.map { "\($0)" } ?? "Unknown error")
    }
  }
}

private extension OctopusRefreshEntitlementsError {
  /// Maps to the JS-facing `RefreshEntitlementsErrorCode` union documented on
  /// `refreshEntitlements`.
  func toBridgeError() -> (code: String, message: String) {
    switch self {
    case .noClientTokenProvider:
      return ("NO_CLIENT_TOKEN_PROVIDER", debugDescription)
    case .userNotConnected:
      return ("USER_NOT_CONNECTED", debugDescription)
    case .noNetwork:
      return ("NO_NETWORK", debugDescription)
    case .userBanned:
      return ("USER_BANNED", debugDescription)
    case .serverError:
      return ("SERVER_ERROR", debugDescription)
    }
  }
}

private extension OctopusPrefilledPost.ValidationError {
  /// Maps to the JS-facing `NavigateToOctopusCreatePostErrorCode` union documented on
  /// `navigateToOctopusCreatePost`.
  func toBridgeErrorCode() -> String {
    switch self {
    case .contentEmpty:       return "NAVIGATE_TO_CREATE_POST_ERROR"
    case .textTooShort:       return "TEXT_TOO_SHORT"
    case .textTooLong:        return "TEXT_TOO_LONG"
    case .imageInvalid:       return "IMAGE_INVALID"
    case .imageRatioTooLarge: return "IMAGE_RATIO_TOO_LARGE"
    case .imageTooSmall:      return "IMAGE_TOO_SMALL"
    case .ctaLabelEmpty:      return "CTA_LABEL_EMPTY"
    case .ctaUrlEmpty:        return "CTA_URL_EMPTY"
    }
  }
}
