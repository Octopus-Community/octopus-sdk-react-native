import Octopus
import OctopusUI
import SwiftUI
import UIKit
import React

class OctopusUIManager {
  /// Additive bottom padding an *embedded* view applies when the host passed no
  /// `ui.bottomSafeAreaInset` at all — the same historical 10 pt default the Flutter
  /// bridge applies in that state (`SafeHostingContainerView`), so the profile bubble
  /// and create-post button never sit flush against the bottom of the embedded view.
  /// An explicit 0 from the host still means "reserve nothing" and bypasses it (the native
  /// SDK's own screen-edge margin aside — see `addEmbeddedView`).
  static let embeddedDefaultBottomInset: CGFloat = 10

  private weak var presentedViewController: UIViewController?
  private var closeUICompletions: [ObjectIdentifier: [() -> Void]] = [:]

  /// Hosting controllers created by `addEmbeddedView` and still alive, so a later
  /// `setForcedInterfaceStyle` reaches every mounted `<OctopusUIView>`, not only the
  /// fullscreen one.
  private let embeddedHostingControllers = NSHashTable<UIViewController>.weakObjects()

  /// The interface style `setThemeMode()` forces, `.unspecified` while following the system.
  /// Applied to every hosting controller at creation and, live, to the ones already on screen.
  /// The theme's adaptive colors resolve against the controller's trait collection, so
  /// overriding it re-selects the dual-mode set with no theme rebuild — and it is scoped to
  /// the SDK's own controllers, the host app's appearance is untouched.
  private var forcedInterfaceStyle: UIUserInterfaceStyle = .unspecified

  @MainActor func setForcedInterfaceStyle(_ style: UIUserInterfaceStyle) {
    forcedInterfaceStyle = style
    OctopusInterfaceStyleStore.shared.colorScheme = style.forcedColorScheme
    presentedViewController?.overrideUserInterfaceStyle = style
    for controller in embeddedHostingControllers.allObjects {
      controller.overrideUserInterfaceStyle = style
    }
  }

  @MainActor func openUI(
    octopus: OctopusSDK,
    theme: OctopusUI.OctopusTheme?,
    logoSource: [String: Any]?,
    iconSources: [String: OctopusIconSource]? = nil,
    fontConfiguration: [String: Any]?,
    uiConfiguration: OctopusUIConfiguration?,
    applyInterception: @escaping () -> Void,
    notificationUserInfo: [AnyHashable: Any]? = nil,
    topAppBar: OctopusTopAppBarConfig? = nil,
    initialScreen: BridgeInitialScreen = .home(.mainFeed),
    // Parity wave — navigation & theme
    navigationMode: OctopusNavigationMode = .automatic,
    navBarLeadingAction: OctopusNavBarLeadingAction? = nil
  ) throws {
    guard let presentingViewController = RCTPresentedViewController() else {
      throw NSError(domain: "OPEN_UI_ERROR", code: 0, userInfo: [NSLocalizedDescriptionKey: "Could not find presenting view controller"])
    }

    applyInterception()

    // Create custom theme with font configuration
    let customTheme = createCustomTheme(baseTheme: theme, fontConfiguration: fontConfiguration)
    let bottomSafeAreaInset = uiConfiguration?.bottomSafeAreaInset
    let initialTheme = (theme != nil || fontConfiguration != nil) ? customTheme : nil

    let hostingController = OctopusHostingController(
      rootView: OctopusThemedRoot {
        makeHomeScreenView(octopus: octopus, theme: initialTheme, bottomSafeAreaInset: bottomSafeAreaInset, notificationUserInfo: notificationUserInfo, topAppBar: topAppBar, initialScreen: initialScreen, navigationMode: navigationMode, navBarLeadingAction: navBarLeadingAction)
      }
    )
    hostingController.onAppear = applyInterception
    hostingController.modalPresentationStyle = .fullScreen
    hostingController.overrideUserInterfaceStyle = forcedInterfaceStyle

    // Apply theme if provided
    if let _ = theme {
      // Apply theme immediately (without logo) to avoid delay
      hostingController.rootView = OctopusThemedRoot {
        self.makeHomeScreenView(
          octopus: octopus,
          theme: customTheme,
          bottomSafeAreaInset: bottomSafeAreaInset,
          notificationUserInfo: notificationUserInfo,
          topAppBar: topAppBar,
          initialScreen: initialScreen,
          navigationMode: navigationMode,
          navBarLeadingAction: navBarLeadingAction
        )
      }

      // Then load the logo and icon overrides asynchronously and update the theme with them
      if hasAssetOverrides(logoSource: logoSource, iconSources: iconSources) {
        loadAssets(logoSource: logoSource, iconSources: iconSources) { [weak hostingController] assets in
          DispatchQueue.main.async {
            if let assets = assets {
              let updatedTheme = OctopusUI.OctopusTheme(
                colors: customTheme.colors,
                fonts: customTheme.fonts,
                assets: assets
              )
              hostingController?.rootView = OctopusThemedRoot {
                self.makeHomeScreenView(
                  octopus: octopus,
                  theme: updatedTheme,
                  bottomSafeAreaInset: bottomSafeAreaInset,
                  notificationUserInfo: notificationUserInfo,
                  topAppBar: topAppBar,
                  initialScreen: initialScreen,
                  navigationMode: navigationMode,
                  navBarLeadingAction: navBarLeadingAction
                )
              }
            } else {
              // Theme is already applied, no need to do anything
            }
          }
        }
      }
    } else if hasAssetOverrides(logoSource: logoSource, iconSources: iconSources) {
      // No theme but there's a logo or icon overrides - load them and create a theme with just those
      loadAssets(logoSource: logoSource, iconSources: iconSources) { [weak hostingController] assets in
        DispatchQueue.main.async {
          if let assets = assets {
            let logoTheme = OctopusUI.OctopusTheme(
              colors: OctopusUI.OctopusTheme.Colors(),
              fonts: OctopusUI.OctopusTheme.Fonts(),
              assets: assets
            )
            hostingController?.rootView = OctopusThemedRoot {
              self.makeHomeScreenView(
                octopus: octopus,
                theme: logoTheme,
                bottomSafeAreaInset: bottomSafeAreaInset,
                notificationUserInfo: notificationUserInfo,
                topAppBar: topAppBar,
                initialScreen: initialScreen,
                navigationMode: navigationMode,
                navBarLeadingAction: navBarLeadingAction
              )
            }
          }
        }
      }
    }

    presentedViewController = hostingController

    presentingViewController.present(hostingController, animated: true)
  }
  
  private func hasAssetOverrides(logoSource: [String: Any]?, iconSources: [String: OctopusIconSource]?) -> Bool {
    logoSource != nil || !(iconSources?.isEmpty ?? true)
  }

  /// Loads the custom logo and every icon override concurrently and reports the theme assets
  /// built from whatever loaded so far.
  ///
  /// Nothing waits for anything else: `onUpdate` is called after the logo and after each icon
  /// that loads, always with the cumulative assets, so a fast image is on screen while a slow
  /// one is still downloading. Updates that land close together are coalesced into one, since
  /// every update rebuilds the themed root view. An image that fails or times out (see
  /// `imageSession`) keeps its SDK default (see `octopusIcons(from:)`) and costs the others
  /// nothing. Nothing is reported when nothing loaded, so the theme already on screen is kept.
  /// All the state below lives on the main queue — each completion hops there before touching
  /// it — and `onUpdate` is always called on the main queue, in order.
  private func loadAssets(
    logoSource: [String: Any]?,
    iconSources: [String: OctopusIconSource]?,
    onUpdate: @escaping (OctopusUI.OctopusTheme.Assets?) -> Void
  ) {
    var logoImage: UIImage?
    var iconImages: [String: UIImage] = [:]
    var publishScheduled = false

    // Main queue only. A short delay batches the icons that finish together (a warm cache
    // resolves dozens in the same instant) into a single theme rebuild.
    func schedulePublish() {
      guard !publishScheduled else { return }
      publishScheduled = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
        publishScheduled = false
        onUpdate(OctopusUI.OctopusTheme.Assets(logo: logoImage, icons: octopusIcons(from: iconImages)))
      }
    }

    if let logoSource = logoSource, let uri = logoSource["uri"] as? String {
      let scale = (logoSource["scale"] as? NSNumber).map { CGFloat($0.doubleValue) }
      loadImage(uri: uri, scale: scale) { image in
        guard let image = image else { return }
        DispatchQueue.main.async {
          logoImage = image
          schedulePublish()
        }
      }
    }

    for (path, source) in iconSources ?? [:] {
      loadImage(uri: source.uri, scale: source.scale) { image in
        guard let image = image else { return }
        DispatchQueue.main.async {
          iconImages[path] = image
          schedulePublish()
        }
      }
    }
  }

  /// Session for the remote images of the theme. The default `URLSession.shared` waits up to
  /// 60 s for a stalled request and 7 days for a slow one, which would leave the affected icon
  /// (and the batch it belongs to) at its default for that long. Short timeouts turn a hung
  /// host into a plain load failure.
  private static let imageSession: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 10
    configuration.timeoutIntervalForResource = 20
    return URLSession(configuration: configuration)
  }()

  /// Loads one image, from a remote URL or from the app bundle / file system.
  ///
  /// `scale` is the pixel density of the source (`Image.resolveAssetSource().scale`). Bytes
  /// downloaded from a URL carry no density, and `UIImage(data:)` would assume 1, so a `@3x`
  /// asset served by Metro would be drawn three times too large; the given scale is applied to
  /// them. A local file keeps the density its own file name (`@2x`, `@3x`) declares. A missing,
  /// non-finite or non-positive `scale` means 1, the previous behaviour.
  private func loadImage(uri: String, scale: CGFloat?, completion: @escaping (UIImage?) -> Void) {
    // Remote URL
    if uri.hasPrefix("http") {
      guard let url = URL(string: uri) else {
        completion(nil)
        return
      }

      let imageScale = scale.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
      Self.imageSession.dataTask(with: url) { data, response, error in
        guard let data = data, error == nil else {
          completion(nil)
          return
        }

        completion(UIImage(data: data, scale: imageScale))
      }.resume()
    } else {
      // Local file path (from Image.resolveAssetSource)
      completion(loadImageFromLocalPath(uri))
    }
  }

  private func loadImageFromLocalPath(_ path: String) -> UIImage? {
    // Handle absolute file URLs (file://) first
    if path.hasPrefix("file://"), let url = URL(string: path),
       let image = UIImage(contentsOfFile: url.path) {
        return image
    }

    // Try raw absolute path next
    if path.hasPrefix("/"), FileManager.default.fileExists(atPath: path),
      let image = UIImage(contentsOfFile: path) {
      return image
    }

    // For React Native bundled assets the path is relative (e.g. assets/assets/logo.png)
    let nsPath = path as NSString
    let directory = nsPath.deletingLastPathComponent
    let filename = nsPath.lastPathComponent
    let nameWithoutExtension = (filename as NSString).deletingPathExtension
    let fileExtension = (filename as NSString).pathExtension

    if let bundlePath = Bundle.main.path(forResource: nameWithoutExtension, ofType: fileExtension.isEmpty ? nil : fileExtension, inDirectory: directory.isEmpty ? nil : directory) ,
      let image = UIImage(contentsOfFile: bundlePath) {
        return image
    }

    // Final fallback: let UIKit try to resolve it by name (works for assets catalog entries)
    return UIImage(named: nameWithoutExtension)
  }

  @MainActor func closeUI(animated: Bool = true, completion: @escaping () -> Void = {}) throws {
    guard let presentedVC = presentedViewController else {
      throw NSError(domain: "CLOSE_UI_ERROR", code: 0, userInfo: [NSLocalizedDescriptionKey: "No UI is currently presented"])
    }

    // Concurrent requests share one dismissal and are completed together.
    let controllerID = ObjectIdentifier(presentedVC)
    if closeUICompletions[controllerID] != nil {
      closeUICompletions[controllerID]?.append(completion)
      return
    }
    closeUICompletions[controllerID] = [completion]
    dismissFullscreenUI(presentedVC, animated: animated)
  }

  @MainActor private func dismissFullscreenUI(
    _ presentedVC: UIViewController,
    animated: Bool,
    deadline: DispatchTime? = nil
  ) {
    // cleanup() may already have settled this request while we were waiting.
    guard closeUICompletions[ObjectIdentifier(presentedVC)] != nil else { return }
    // stop() resolves only from these completions, and it holds the session queue until then,
    // so a request UIKit drops must still settle: give the whole close a bounded budget.
    let deadline = deadline ?? .now() + Self.closeUIBudget

    if presentedVC.isBeingDismissed || presentedVC.isBeingPresented, DispatchTime.now() < deadline {
      // The SDK's default back arrow can dismiss without going through closeUI, and openUI's own
      // presentation may still be animating. UIKit ignores a dismiss issued during either
      // transition and never calls its completion, so wait for it to finish. Checking again also
      // handles a cancelled transition and a missing coordinator.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
        self.dismissFullscreenUI(presentedVC, animated: animated, deadline: deadline)
      }
      return
    }

    guard let presenter = presentedVC.presentingViewController else {
      completeCloseUI(presentedVC)
      return
    }
    // Dismiss from the parent so Octopus and any sheet it presented both close.
    presenter.dismiss(animated: animated) {
      self.completeCloseUI(presentedVC)
    }
    // Watchdog for a dismiss UIKit refused without calling its completion: settle once the
    // controller is gone, retry while the budget lasts, then settle anyway rather than leave
    // stop() and every queued lifecycle call waiting.
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.closeUIWatchdogDelay) {
      guard self.closeUICompletions[ObjectIdentifier(presentedVC)] != nil else { return }
      if presentedVC.presentingViewController != nil, DispatchTime.now() < deadline {
        self.dismissFullscreenUI(presentedVC, animated: animated, deadline: deadline)
      } else {
        self.completeCloseUI(presentedVC)
      }
    }
  }

  /// Upper bound for one closeUI/cleanup request, transitions and retries included.
  private static let closeUIBudget: DispatchTimeInterval = .seconds(5)
  /// Longer than a standard dismissal animation, so a normal close settles from its completion.
  private static let closeUIWatchdogDelay: DispatchTimeInterval = .seconds(1)

  @MainActor private func completeCloseUI(_ presentedVC: UIViewController) {
    if presentedViewController === presentedVC {
      presentedViewController = nil
    }
    let completions = closeUICompletions.removeValue(forKey: ObjectIdentifier(presentedVC)) ?? []
    completions.forEach { $0() }
  }

  @MainActor func cleanup(completion: @escaping () -> Void) {
    do {
      try closeUI(animated: false, completion: completion)
    } catch {
      // There is no fullscreen presentation to dismiss.
      completion()
    }
  }

  /// Embeds the Octopus UI into the given container view (for use in ViewManager / non-fullscreen).
  ///
  /// `initialScreen` is the screen the embedded view mounts on, already decoded by the caller
  /// (the `initialScreen` prop of `OctopusUIView`) — `.home(.mainFeed)` is the default and what
  /// every pre-existing caller gets.
  @MainActor func addEmbeddedView(
    to container: OctopusEmbeddedContainerView,
    octopus: OctopusSDK,
    theme: OctopusUI.OctopusTheme?,
    logoSource: [String: Any]?,
    iconSources: [String: OctopusIconSource]? = nil,
    fontConfiguration: [String: Any]?,
    uiConfiguration: OctopusUIConfiguration?,
    applyInterception: @escaping () -> Void,
    notificationUserInfo: [AnyHashable: Any]? = nil,
    topAppBar: OctopusTopAppBarConfig? = nil,
    initialScreen: BridgeInitialScreen = .home(.mainFeed),
    // Parity wave — navigation & theme
    navigationMode: OctopusNavigationMode = .automatic,
    navBarLeadingAction: OctopusNavBarLeadingAction? = nil
  ) {
    // A host can opt out of UIKit's automatic child appearance forwarding.
    // Mounts still apply their policy, except while fullscreen owns the callbacks.
    let activateEmbedded = { [weak self] in
      if let fullscreen = self?.presentedViewController,
         fullscreen.viewIfLoaded?.window != nil, !fullscreen.isBeingDismissed { return }
      applyInterception()
    }
    container.onAttach = activateEmbedded
    let customTheme = createCustomTheme(baseTheme: theme, fontConfiguration: fontConfiguration)
    let requestedBottomInset = uiConfiguration?.bottomSafeAreaInset
    let initialTheme = (theme != nil || fontConfiguration != nil) ? customTheme : nil

    // For an embedded view the host-facing `bottomSafeAreaInset` is a *total* bottom
    // padding — that is what the Android bridge renders, since it consumes the system
    // insets before mounting — while the native iOS SDK applies its value *on top of* the
    // safe area the view already sits in. Only the container knows that safe area, so it
    // owns the conversion and keeps it current as its geometry changes.
    //
    // Three host states, matching the Flutter bridge (`SafeHostingContainerView`):
    //  - a value > 0 is a *total*: the container normalizes it live below;
    //  - an explicit 0 is the edge-to-edge opt-out: 0 forwarded, no inset of the host's;
    //  - no key at all means "the host expressed no preference": the embedded view
    //    then keeps the additive 10 pt default the Flutter bridge has always applied,
    //    instead of forwarding 0 — which adds no inset and glues the profile bubble and
    //    create-post button to the very bottom of the view.
    //    The 10 pt is constant and additive (no normalization), exactly as on Flutter.
    // From native iOS SDK 1.15.1, `OctopusHomeScreen` adds its own 16 pt on top of whatever
    // is forwarded (0 included) when it reaches the bottom edge of a window with no bottom
    // safe area — a device with a home button, a floating iPad window — so on such a device
    // the three states above render 16 pt taller there. Nothing is added above a home
    // indicator, or when the view ends above host chrome.
    // The `.profile` initial screen is mounted with the parameters of the native profile entry
    // point, which leave the bottom inset at 0 and therefore ignore the store entirely — see
    // `makeHomeScreenView`. It still receives the native 16 pt screen-edge margin above, like
    // every initial screen. The normalization below still runs (harmlessly) so a host that
    // later remounts on the home screen finds an already-converged value.
    let bottomSafeAreaInset = requestedBottomInset ?? Self.embeddedDefaultBottomInset
    let bottomInsetStore: OctopusBottomInsetStore? = {
      guard let requested = requestedBottomInset,
            requested > 0
      else { return nil }
      container.startNormalizingBottomInset(totalRequested: requested)
      return container.bottomInsetStore
    }()

    let hostingController = OctopusHostingController(
      rootView: OctopusThemedRoot {
        makeHomeScreenView(octopus: octopus, theme: initialTheme, bottomSafeAreaInset: bottomSafeAreaInset, bottomInsetStore: bottomInsetStore, notificationUserInfo: notificationUserInfo, topAppBar: topAppBar, initialScreen: initialScreen, navigationMode: navigationMode, navBarLeadingAction: navBarLeadingAction)
      }
    )
    // Set before the view joins the hierarchy: SwiftUI reads the presentation context as soon
    // as the tree is evaluated. A host-supplied leading action (`showBackButton` or
    // `navBarLeadingAction`) is the only exit the host wants — see the class doc.
    hostingController.isolatesHostPresentation = navBarLeadingAction != nil
    hostingController.overrideUserInterfaceStyle = forcedInterfaceStyle
    embeddedHostingControllers.add(hostingController)
    hostingController.view.backgroundColor = .clear
    hostingController.onAppear = activateEmbedded
    container.attachHostingController(hostingController)

    let hasAssets = hasAssetOverrides(logoSource: logoSource, iconSources: iconSources)
    if let _ = theme, hasAssets {
      loadAssets(logoSource: logoSource, iconSources: iconSources) { [weak hostingController] assets in
        DispatchQueue.main.async {
          if let assets = assets {
            let updatedTheme = OctopusUI.OctopusTheme(
              colors: customTheme.colors,
              fonts: customTheme.fonts,
              assets: assets
            )
            hostingController?.rootView = OctopusThemedRoot {
              self.makeHomeScreenView(
                octopus: octopus,
                theme: updatedTheme,
                bottomSafeAreaInset: bottomSafeAreaInset,
                bottomInsetStore: bottomInsetStore,
                notificationUserInfo: notificationUserInfo,
                topAppBar: topAppBar,
                initialScreen: initialScreen,
                navigationMode: navigationMode,
                navBarLeadingAction: navBarLeadingAction
              )
            }
          }
        }
      }
    } else if hasAssets {
      loadAssets(logoSource: logoSource, iconSources: iconSources) { [weak hostingController] assets in
        DispatchQueue.main.async {
          if let assets = assets {
            let logoTheme = OctopusUI.OctopusTheme(
              colors: OctopusUI.OctopusTheme.Colors(),
              fonts: OctopusUI.OctopusTheme.Fonts(),
              assets: assets
            )
            hostingController?.rootView = OctopusThemedRoot {
              self.makeHomeScreenView(
                octopus: octopus,
                theme: logoTheme,
                bottomSafeAreaInset: bottomSafeAreaInset,
                bottomInsetStore: bottomInsetStore,
                notificationUserInfo: notificationUserInfo,
                topAppBar: topAppBar,
                initialScreen: initialScreen,
                navigationMode: navigationMode,
                navBarLeadingAction: navBarLeadingAction
              )
            }
          }
        }
      }
    }
  }

  /// Builds the SwiftUI tree handed to a `UIHostingController`.
  ///
  /// `bottomSafeAreaInset` drives the fullscreen path, where the value is forwarded as-is:
  /// the native SDK adds it on top of the system safe area, which is also what the Android
  /// `OctopusActivity` does (its scaffold applies the safe-drawing insets and the host's
  /// `contentPadding` on top), so both platforms already agree there.
  ///
  /// `bottomInsetStore`, when non-nil, replaces it with a live value for the embedded path —
  /// see `OctopusEmbeddedContainerView` for why that conversion is needed and why the value
  /// must keep tracking the container's geometry.
  private func makeHomeScreenView(
    octopus: OctopusSDK,
    theme: OctopusUI.OctopusTheme?,
    bottomSafeAreaInset: CGFloat?,
    bottomInsetStore: OctopusBottomInsetStore? = nil,
    notificationUserInfo: [AnyHashable: Any]? = nil,
    topAppBar: OctopusTopAppBarConfig? = nil,
    initialScreen: BridgeInitialScreen = .home(.mainFeed),
    // Parity wave — navigation & theme
    navigationMode: OctopusNavigationMode = .automatic,
    navBarLeadingAction: OctopusNavBarLeadingAction? = nil
  ) -> AnyView {
    // The `profile` initial screen is mounted exactly as the native profile entry point does:
    // `OctopusHomeScreen` on its `.profile` initial screen, which is what the deprecated native
    // `OctopusProfileScreen` builds, and which (like every initial screen) is replaced by the
    // access denied screen when the user cannot access the community. Only `navigationMode` and
    // `navBarLeadingAction` are forwarded: no `bottomSafeAreaInset` (it stays 0), no main-feed
    // nav-bar title, and no notification deep-link input — so none of the home-screen wiring
    // below applies to it, only the theme environment. The native 16 pt screen-edge margin
    // still applies when the window has no bottom safe area, like every initial screen.
    if case let .profile(clientUserId) = initialScreen {
      // Parity wave — navigation & theme. Dropping these two silently discarded
      // `navBarLeadingAction` (no leading icon at all on this path, including the
      // `showBackButton` embedded backfill below) and mis-documented this path's default:
      // unlike `OctopusHomeScreen`'s `.automatic`, the profile's native default is
      // `.navigationStack`, so an explicit `.automatic` was silently ignored too.
      let profile: OctopusInitialScreen.ProfileScreenInfo =
        clientUserId.map { .init(clientUserId: $0) } ?? .currentUser
      let screen = OctopusHomeScreen(
        octopus: octopus,
        initialScreen: .profile(profile),
        navigationMode: navigationMode,
        navBarLeadingAction: navBarLeadingAction
      )
      if let theme {
        return AnyView(screen.environment(\.octopusTheme, theme))
      }
      return AnyView(screen)
    }
    guard case let .home(homeInitialScreen) = initialScreen else {
      // Unreachable: the only non-`home` case returned above.
      return AnyView(EmptyView())
    }
    // Native SDK reads userInfo["data"][...], so the flat rawPayload from JS
    // (Android-FCM-shaped: keys at top level) needs wrapping under "data"
    // before being handed to OctopusHomeScreen. If the caller already supplied
    // a "data" envelope (full APNs userInfo passed through), honor it.
    let wrapped: [AnyHashable: Any]? = {
      guard let raw = notificationUserInfo, !raw.isEmpty else { return nil }
      if raw["data"] is [AnyHashable: Any] || raw["data"] is [String: Any] {
        return raw
      }
      return ["data": raw]
    }()

    // Build the nav-bar title from config (defaults: logo, leading).
    let placement: OctopusMainFeedTitle.Placement =
      (topAppBar?.centered == true) ? .center : .leading
    let mainFeedTitle: OctopusMainFeedTitle = {
      if topAppBar?.titleType == "text", let text = topAppBar?.titleText, !text.isEmpty {
        return OctopusMainFeedTitle(content: .text(.init(text: text)), placement: placement)
      }
      return OctopusMainFeedTitle(content: .logo, placement: placement)
    }()
    let coloredNavBar = topAppBar?.coloredBackground ?? false

    // Single canonical 1.11 init for every path. `notificationUserInfo` is
    // `.constant(nil)` when there is no push deep-link.
    let makeScreen = { (inset: CGFloat) in
      OctopusHomeScreen(
        octopus: octopus,
        bottomSafeAreaInset: inset,
        mainFeedNavBarTitle: mainFeedTitle,
        mainFeedColoredNavBar: coloredNavBar,
        initialScreen: homeInitialScreen,
        // Parity wave — navigation & theme
        navigationMode: navigationMode,
        navBarLeadingAction: navBarLeadingAction,
        notificationUserInfo: .constant(wrapped)
      )
    }

    if let bottomInsetStore {
      let reactive = OctopusBottomInsetHost(store: bottomInsetStore, content: makeScreen)
      if let theme {
        return AnyView(reactive.environment(\.octopusTheme, theme))
      }
      return AnyView(reactive)
    }

    let screen = makeScreen(bottomSafeAreaInset ?? 0)

    if let theme {
      return AnyView(screen.environment(\.octopusTheme, theme))
    }
    return AnyView(screen)
  }
  
  private func createCustomTheme(baseTheme: OctopusUI.OctopusTheme?, fontConfiguration: [String: Any]?) -> OctopusUI.OctopusTheme {
    // If no font configuration, return the base theme or default
    guard let fontConfig = fontConfiguration else {
      return baseTheme ?? OctopusUI.OctopusTheme()
    }
    
    // Use pre-processed configuration from TypeScript layer
    if let parsedConfig = fontConfig["parsedConfig"] as? [String: Any],
       let textStyles = parsedConfig["textStyles"] as? [String: [String: Any]] {

      // Theme-wide overrides. `fontFamily` is resolved once here rather than per
      // slot: `UIFont(name:size:)` is the only existence check available and the
      // warning it guards must be logged once, not six times.
      let requestedFamily = (parsedConfig["fontFamily"] as? String).flatMap { $0.isEmpty ? nil : $0 }
      let fontFamily = resolveFontFamily(requestedFamily)
      // Read through `NSNumber` rather than `as? Int`: the bridge hands JS numbers over as
      // `NSNumber`, and the TypeScript layer has already rejected anything non-integral.
      let fontWeight = resolveFontWeight(from: (parsedConfig["fontWeight"] as? NSNumber)?.intValue)

      let customFonts = OctopusUI.OctopusTheme.Fonts(
        title1: createFontFromPreProcessedStyle(textStyles["title1"], defaultSize: 26, family: fontFamily, weight: fontWeight),
        title2: createFontFromPreProcessedStyle(textStyles["title2"], defaultSize: 22, family: fontFamily, weight: fontWeight),
        body1: createFontFromPreProcessedStyle(textStyles["body1"], defaultSize: 18, family: fontFamily, weight: fontWeight),
        body2: createFontFromPreProcessedStyle(textStyles["body2"], defaultSize: 16, family: fontFamily, weight: fontWeight),
        caption1: createFontFromPreProcessedStyle(textStyles["caption1"], defaultSize: 14, family: fontFamily, weight: fontWeight),
        caption2: createFontFromPreProcessedStyle(textStyles["caption2"], defaultSize: 12, family: fontFamily, weight: fontWeight),
        // The native theme has exposed a dedicated `navBarItem` font since
        // 1.0.3; this wrapper had simply been hardwiring it to body1. Honour an
        // explicit style when the host sets one, and otherwise keep that
        // long-standing fallback: nav-bar items follow the body1 style.
        navBarItem: createFontFromPreProcessedStyle(textStyles["navBarItem"] ?? textStyles["body1"], defaultSize: 17, family: fontFamily, weight: fontWeight)
      )

      return OctopusUI.OctopusTheme(
        colors: baseTheme?.colors ?? OctopusUI.OctopusTheme.Colors(),
        fonts: customFonts,
        assets: baseTheme?.assets ?? OctopusUI.OctopusTheme.Assets()
      )
    }
    
    return baseTheme ?? OctopusUI.OctopusTheme()
  }
  
  /// Checks that a theme-wide `fontFamily` names a font this process can actually use,
  /// returning it only then.
  ///
  /// The name is **never** resolved from the JavaScript bundle: the SDK's screens are a
  /// native SwiftUI tree, so the font must be the exact PostScript name of a font added
  /// to the Xcode project and declared under `UIAppFonts` in `Info.plist` — which is what
  /// linking it with `react-native-asset` does. `UIFont(name:size:)` doubles as the
  /// existence check `getIdentifier` serves on the Android side; when it fails we log a
  /// warning and keep the system font rather than silently ignoring the request.
  private func resolveFontFamily(_ family: String?) -> String? {
    guard let family = family else { return nil }
    // The probe size is irrelevant — only whether the name resolves at all.
    if UIFont(name: family, size: 12) != nil {
      return family
    }
    NSLog(
      "[OctopusReactNative] theme.fonts.fontFamily '\(family)' is not a registered " +
      "PostScript name (add the font to the Xcode project and declare it under " +
      "UIAppFonts in Info.plist); keeping the default SDK font."
    )
    return nil
  }

  /// Resolves a `Font.Weight` from the 100 (thinnest) - 900 (boldest) scale, bucketing to
  /// the nearest of SwiftUI's fixed named cases: `Font.Weight` — unlike Android's
  /// `FontWeight` — has no arbitrary-Int initializer. The range itself is validated in the
  /// TypeScript layer, so an out-of-range value never reaches here.
  private func resolveFontWeight(from value: Int?) -> Font.Weight? {
    guard let value = value else { return nil }
    switch value {
    case ..<150: return .ultraLight
    case ..<250: return .thin
    case ..<350: return .light
    case ..<450: return .regular
    case ..<550: return .medium
    case ..<650: return .semibold
    case ..<750: return .bold
    case ..<850: return .heavy
    default: return .black
    }
  }

  /// Builds the `Font` for one slot from its pre-processed style plus the theme-wide
  /// family/weight overrides.
  ///
  /// `family` is already known to resolve (see `resolveFontFamily`), and it wins over the
  /// style's own `fontType`: `fontType` can only name one of three *system* designs, so a
  /// custom family is the more specific request. When the family did not resolve, `family`
  /// arrives as `nil` and each slot falls back to its `fontType` exactly as before, which
  /// is why a `fontType` set alongside a `fontFamily` is still worth reading.
  private func createFontFromPreProcessedStyle(
    _ textStyle: [String: Any]?, defaultSize: CGFloat, family: String? = nil,
    weight: Font.Weight? = nil
  ) -> Font {
    let fontSize = (textStyle?["fontSize"] as? Double).map { CGFloat($0) } ?? defaultSize

    if let family = family {
      // `fixedSize:`, not `size:` — the plain `Font.custom(_:size:)` scales with Dynamic
      // Type relative to `.body`, while every `Font.system(size:)` path below is fixed.
      return applyWeight(Font.custom(family, fixedSize: fontSize), weight)
    }

    switch textStyle?["fontType"] as? String {
    case "serif":
      return applyWeight(Font.system(size: fontSize, design: .serif), weight)
    case "monospace":
      return applyWeight(Font.system(size: fontSize, design: .monospaced), weight)
    default:
      return applyWeight(Font.system(size: fontSize), weight)
    }
  }

  private func applyWeight(_ font: Font, _ weight: Font.Weight?) -> Font {
    guard let weight = weight else { return font }
    return font.weight(weight)
  }

}

// MARK: - Helper to find parent view controller for embedding
extension UIView {
  func findViewController() -> UIViewController? {
    if let nextResponder = self.next as? UIViewController {
      return nextResponder
    }
    if let nextResponder = self.next as? UIView {
      return nextResponder.findViewController()
    }
    return nil
  }
}

// MARK: - Forced color scheme (setThemeMode)

/// The color scheme `setThemeMode()` forces, `nil` while following the system. Observed by
/// `OctopusThemedRoot` so a change re-renders every SDK root already on screen.
final class OctopusInterfaceStyleStore: ObservableObject {
  static let shared = OctopusInterfaceStyleStore()
  @Published var colorScheme: ColorScheme?
}

/// Wraps an SDK root view and pins its SwiftUI `colorScheme` environment to the forced scheme.
/// `overrideUserInterfaceStyle` on the hosting controller covers the controller's own hierarchy
/// but not what it *presents* — UIKit presentations do not inherit the override — whereas the
/// SwiftUI environment does flow into sheets and full-screen covers the SDK opens (post
/// composer, image viewer…). Both are applied so the forced scheme holds everywhere the SDK
/// draws. Same modifier in both states — `nil` falls back to the ambient scheme — so toggling
/// never changes the view identity and never resets navigation state.
struct OctopusThemedRoot<Content: View>: View {
  @ObservedObject private var store = OctopusInterfaceStyleStore.shared
  @Environment(\.colorScheme) private var ambientColorScheme
  private let content: Content

  init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  var body: some View {
    content.environment(\.colorScheme, store.colorScheme ?? ambientColorScheme)
  }
}

extension UIUserInterfaceStyle {
  /// `.light` / `.dark` as a SwiftUI scheme, `nil` for `.unspecified` (follow the system).
  var forcedColorScheme: ColorScheme? {
    switch self {
    case .light: return .light
    case .dark: return .dark
    default: return nil
    }
  }
}

/// Hosting controller of an embedded `OctopusUIView`.
///
/// The native SDK decides whether it may close itself from SwiftUI's
/// `presentationMode.isPresented`, and closes through `presentationMode.dismiss()`:
/// - the root feed adds a text "Close" button (`MainRootFeedView`) and the root screens get
///   `canClose: true`;
/// - the post editor calls `dismiss()` after a successful publish (`CreatePostView`).
///
/// A plain `UIHostingController` added as a child of a host screen inherits that screen's
/// context. Inside a host modal, `isPresented` is true and `dismiss()` dismisses the host's own
/// modal — without `onBackRequested`, and a dismissed `fullScreenModal` route leaves the host's
/// navigator out of sync. Inside a host navigation stack, `dismiss()` pops the host screen.
///
/// When the host supplied its own exit (`showBackButton` or `navBarLeadingAction`, both routed
/// to `onBackRequested`), this controller reports no presenting controller and no navigation
/// controller. SwiftUI then sees a root that is neither presented nor pushed: `isPresented` is
/// false, the SDK shows no "Close" of its own, and a root `dismiss()` is a no-op, so the host
/// controller is never dismissed or popped behind the host's back. Measured on iOS 18.6, 26.4
/// and 27.0 with the host screen presented full screen, as a page sheet and pushed. The SDK's own
/// presentations (sheets, alerts) and pushes keep working: they are presented from, or
/// contained in, this controller, not its host. A post published from a root editor is routed
/// to `onBackRequested` by `OctopusEmbeddedContainerView` instead.
///
/// Without a host exit nothing changes: the SDK keeps its own "Close" button, which is then
/// the only way out of a host modal.
final class OctopusHostingController<Content: View>: UIHostingController<Content> {
  // The native SDK shares one set of navigation callbacks across all its screens.
  // UIKit forwards appearances both for closeUI() and for the SDK's own dismiss.
  var onAppear: (() -> Void)?

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    onAppear?()
  }

  /// Hides the host's presentation and navigation context from SwiftUI. Set once, before the
  /// view joins the hierarchy.
  var isolatesHostPresentation = false

  override var presentingViewController: UIViewController? {
    isolatesHostPresentation ? nil : super.presentingViewController
  }

  override var navigationController: UINavigationController? {
    isolatesHostPresentation ? nil : super.navigationController
  }
}
