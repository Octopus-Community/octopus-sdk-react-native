package com.octopuscommunity.octopusreactnativesdk

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.util.Log
import android.util.LruCache
import androidx.activity.compose.BackHandler
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.painter.BitmapPainter
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.graphics.toColorInt
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.NavGraphBuilder
import androidx.navigation.createGraph
import com.octopuscommunity.sdk.InternalOctopusApi
import com.octopuscommunity.sdk.OctopusSDK
import com.octopuscommunity.sdk.domain.model.CreatePostScreenInfo
import com.octopuscommunity.sdk.ui.OctopusImagesDefaults
import com.octopuscommunity.sdk.ui.OctopusTheme
import com.octopuscommunity.sdk.ui.OctopusTransitionsDefaults
import com.octopuscommunity.sdk.ui.OctopusTypography
import com.octopuscommunity.sdk.ui.OctopusTypographyDefaults
import com.octopuscommunity.sdk.ui.components.NavigationIconType
import com.octopuscommunity.sdk.ui.components.OctopusTopAppBarDefaults
import com.octopuscommunity.sdk.ui.components.UrlOpeningStrategy
import com.octopuscommunity.sdk.ui.home.OctopusHomeContent
import com.octopuscommunity.sdk.ui.home.OctopusHomeDefaults
import com.octopuscommunity.sdk.ui.home.OctopusHomeScreen
import com.octopuscommunity.sdk.ui.octopusComposables
import com.octopuscommunity.sdk.ui.octopusDarkColorScheme
import com.octopuscommunity.sdk.ui.octopusLightColorScheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.net.URI
import kotlin.math.roundToInt

private data class ThemeImageKey(val uri: String, val width: Int, val height: Int)

// The theme holds its visible painters separately. Only retain a bounded set for reuse.
private val imageCache by lazy {
  object : LruCache<ThemeImageKey, Bitmap>(4 * 1024 * 1024) {
    override fun sizeOf(key: ThemeImageKey, value: Bitmap) = value.allocationByteCount
  }
}

// Cache for drawable resources list to avoid repeated reflection
private var cachedDrawableResources: List<String>? = null

/** Never log credentials, paths, query parameters or fragments from a host URL. */
private fun redactedUrlForLog(value: String): String = try {
  val uri = URI(value)
  val scheme = uri.scheme
  val host = uri.host
  when {
    scheme == null -> "[redacted]"
    host == null -> "$scheme:[redacted]"
    else -> "$scheme://$host"
  }
} catch (_: Exception) {
  "[redacted]"
}

/**
 * A valid Android resource name (lowercase letters, digits and underscores) is safe to log
 * and helps the integrator spot a typo; anything else — a URL, a path, a file name — is
 * never echoed back.
 */
internal fun fontNameForLog(name: String): String =
  if (name.matches(Regex("[a-z][a-z0-9_]*"))) "'$name'" else "[redacted]"

/**
 * Ouvre une URL externe par défaut, en Custom Tab (parité avec l'ouvreur natif du SDK).
 * Fallback ACTION_VIEW si aucune app compatible Custom Tabs, puis échec silencieux
 * si aucune app ne peut ouvrir l'URL (comportement aligné sur OctopusUIController.openUrlInBrowser).
 */
private fun openUrlInCustomTab(context: Context, url: String) {
  val uri = Uri.parse(url)
  try {
    CustomTabsIntent.Builder().build().launchUrl(context, uri)
  } catch (e: Exception) {
    try {
      context.startActivity(
        Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
      )
    } catch (e2: Exception) {
      Log.w("OctopusContent", "No app can open URL: ${redactedUrlForLog(url)} (${e2.javaClass.simpleName})")
    }
  }
}

/**
 * Whether system back on the embedded root feed goes to the host's `onBack`: only when the host
 * listens ([hostHandlesBack]) and the feed paints a leading icon wired to `onBack` — a back arrow
 * ([backButton]) or an explicit [navBarLeadingAction], and only with a top app bar
 * ([showNavBar]). Otherwise system back stays with the host's own handling.
 */
internal fun forwardsRootFeedBack(
  hostHandlesBack: Boolean,
  showNavBar: Boolean,
  backButton: Boolean,
  navBarLeadingAction: NavigationIconType?,
): Boolean = hostHandlesBack && showNavBar && (backButton || navBarLeadingAction != null)

/** Shared composable for both fullscreen Activity and embedded ViewManager. */
@OptIn(ExperimentalMaterial3Api::class, InternalOctopusApi::class)
@Composable
internal fun OctopusContent(
  modifier: Modifier = Modifier,
  backButton: Boolean = false,
  interceptUrls: Boolean = false,
  interceptProfileTaps: Boolean = false,
  onBack: () -> Unit = {},
  linkPath: String? = null,
  createPostInfo: CreatePostScreenInfo? = null,
  initialScreen: BridgeInitialScreen? = null,
  // Embedded-path-only fallback (see OctopusUIViewManager / OctopusBottomInsetResolver, issue
  // #120): the bottom inset that overlaps the mount point, in pixels. Ignored whenever the host
  // configured `ui.bottomSafeAreaInset` at all (OctopusUIConfigurationManager), including an
  // explicit 0 — an absent configuration is what makes this fallback apply, not a small one.
  // The fullscreen path (OctopusActivity) never passes this, so it stays additive as before.
  mountPointBottomInsetPx: Int = 0,

  // Parity wave — navigation & theme. Per-call overrides for the embedded path (RN's analog
  // of Flutter's embeddedView); the fullscreen path (OctopusActivity) never passes these, so
  // it keeps relying on the global OctopusTopAppBarManager config as before.
  /**
   * `null` (default) falls back to the global `topAppBar` title configured at `initialize()`,
   * then to the community name — unchanged from before this wave. A non-null value overrides
   * both for this call only.
   */
  navBarTitleOverride: String? = null,
  /** `null` (default) falls back to the global `topAppBar` config, then to `false`. */
  titleCenteredOverride: Boolean? = null,
  /** `null` (default) falls back to the global `topAppBar` config, then to `false`. */
  navBarPrimaryColorOverride: Boolean? = null,
  /**
   * When `false`, mounts the no-chrome [OctopusHomeContent] instead of [OctopusHomeScreen] —
   * the host is then expected to render its own title chrome. Mirrors the Flutter Android
   * embedding's `showNavBar`. Not consulted by the fullscreen path, which always shows a top
   * app bar.
   */
  showNavBar: Boolean = true,
  /**
   * Overrides the top app bar's leading icon regardless of [backButton]. `null` (default)
   * keeps the native default: a back arrow gated by [backButton]. Has no effect when
   * [showNavBar] is `false` — [OctopusHomeContent] renders no top app bar to put an icon on.
   */
  navBarLeadingAction: NavigationIconType? = null,
  /**
   * Embedded path only: the host listens for [onBack] (`onBackRequested` is bound in JS). When
   * it is, and the root feed shows a leading back/close icon, system back on that root feed does
   * what the icon does — it calls [onBack] — instead of depending on the host's JS
   * `hardwareBackPress` chain, which a host modal can leave unanswered. Sub-screens and initial
   * screens already get this from the native SDK's own root back handling. `false` keeps system
   * back untouched, which the fullscreen path relies on (its activity finishes by itself).
   */
  hostHandlesBack: Boolean = false,
  /**
   * Whether a non-editor [initialScreen] is the NavHost root (no main feed underneath, iso iOS),
   * so its back icon and system back call [onBack]. The fullscreen path always wants this. The
   * embedded path wants it only when the host listens for [onBack]: otherwise the screen is
   * pushed over the main feed, so system back pops to the feed and then reaches the host's own
   * handling instead of firing an unheard event. Read once per [initialScreen]. The editor
   * ([createPostInfo]) is always the root. Its live value also says whether anything consumes
   * [onBack], which gates restoring the root the native SDK pops at its root (see
   * `restoreBridgeRoot`).
   */
  initialScreenAsRoot: Boolean = true,
  // Only the fullscreen owner may style a window; embedded content belongs to its host.
  onSystemBarColors: ((Color, Color) -> Unit)? = null,
) {
  val context = LocalContext.current

  // Snapshot-state read: a setThemeMode() / system change or a re-initialize() while this UI is
  // on screen recomposes it with the new config.
  val storedThemeConfig = OctopusThemeManager.getThemeConfig()

  // Function to detect if system is in dark mode
  fun isSystemInDarkTheme(): Boolean {
    return (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
  }

  // The scheme JS sent (forced by setThemeMode, else the one it observes) wins; the Activity's
  // configuration is the fallback. A dual-mode theme is re-selected for that mode here, at
  // render time — parseThemeConfig picked a set once at initialize(), which is exactly what
  // went stale after a mode change (rn#215).
  val isDarkMode = when (storedThemeConfig?.colorScheme) {
    "dark" -> true
    "light" -> false
    else -> isSystemInDarkTheme()
  }
  val themeConfig = storedThemeConfig?.resolvedFor(isDarkMode)

  // Handle logo loading using built-in Android capabilities
  var logoPainter by remember { mutableStateOf<Painter?>(null) }

  LaunchedEffect(themeConfig?.logoSource) {
    themeConfig?.logoSource?.let { logoSource ->
      val uri = logoSource.getString("uri")
      if (uri != null) {
        logoPainter = loadImageFromUri(uri, context, isLogo = true)
      } else {
        logoPainter = null
      }
    } ?: run {
      // No theme config or no logo source
      logoPainter = null
    }
  }

  // `theme.icons` overrides: each one loads off the main thread on its own coroutine and joins
  // the map as soon as it is ready, so one slow or failing icon never holds back the others
  // (nor the logo, which has its own effect above). Keyed on the (value-equal) source map so a
  // recomposition never reloads them. Until an icon arrives — and for any override that fails
  // to load — the native default icon is shown. A remote load is bounded by connect/read
  // timeouts and an overall deadline (see `fetchRemote`), so a hung host ends as a plain failure.
  var iconPainters by remember { mutableStateOf<Map<String, Painter>>(emptyMap()) }

  LaunchedEffect(themeConfig?.iconSources) {
    val sources = themeConfig?.iconSources
    iconPainters = emptyMap()
    if (!sources.isNullOrEmpty()) {
      coroutineScope {
        for ((path, uri) in sources) {
          launch {
            val painter = loadImageFromUri(uri, context, isLogo = false) ?: return@launch
            // Resumes on the effect's dispatcher (main), so this read-modify-write is never
            // interleaved with another icon's.
            iconPainters = iconPainters + (path to painter)
          }
        }
      }
    }
  }

  // Create images based on theme config
  val currentLogo = logoPainter
  val currentIconPainters = iconPainters
  val icons = remember(currentIconPainters) { octopusIconsWithOverrides(currentIconPainters) }
  val images = if (currentLogo != null) {
    OctopusImagesDefaults.images(logo = { currentLogo }, icons = icons)
  } else {
    OctopusImagesDefaults.images(icons = icons)
  }

  // Resolve the theme-wide font overrides once: the family is a `res/font/` resource
  // name that only this context can look up, and both are needed twice below — for the
  // typography and for the nav-bar title style.
  val resolvedFontFamily = resolveFontFamily(themeConfig?.fonts?.fontFamily, context)
  val resolvedFontWeight = themeConfig?.fonts?.fontWeight?.let { FontWeight(it.coerceIn(100, 900)) }

  // Create typography based on theme config
  val typography = createCustomTypography(themeConfig, resolvedFontFamily, resolvedFontWeight)
  val uiConfiguration = OctopusUIConfigurationManager.getUIConfiguration()
  val topAppBarConfig = OctopusTopAppBarManager.getConfig()

  // An explicit host configuration always wins, including an explicit 0 (see
  // OctopusSDKInitializer.parseUIConfiguration: a `0` reaches here as a non-null
  // OctopusUIConfiguration, distinct from an absent one). Only when the host configured
  // nothing at all do we fall back to the geometric mount-point resolution — issue #120.
  val bottomContentPadding = uiConfiguration?.bottomContentPadding?.toFloat()?.dp
    ?: mountPointBottomInsetPx.takeIf { it > 0 }?.let { with(LocalDensity.current) { it.toDp() } }

  // Unified Profile activation switch. The native SDK keys the feature on this callback
  // being non-null, so it stays null unless the host asked to take profile taps over:
  // handing it a callback that emits into a JS side with no listener would replace the
  // SDK's own profile screens with a dead end.
  val onNavigateToProfile: ((clientUserId: String) -> Unit)? = if (interceptProfileTaps) {
    { clientUserId -> OctopusEventEmitter.instance?.emitNavigateToProfile(clientUserId) }
  } else {
    null
  }

  // Parity wave — client-object bridge. Same activation switch as `onNavigateToProfile`
  // above: the native SDK keys the bridge post's "view object" button on this callback being
  // non-null, so it stays null until JS registers a handler
  // (`setNavigateToClientObjectCallback`). Read here, at composition — a registration made
  // while the UI is already on screen only takes effect the next time it opens, which is what
  // the JS doc says.
  val onNavigateToClientObject: ((String) -> Unit)? = ClientObjectBridge.navigateCallbackOrNull()

  // Resolve the final color scheme (base + custom overrides) once, so it can be
  // reused for both the theme colors and the colored nav-bar background.
  //
  // The base palette is picked from the *host background* when there is one, and only
  // otherwise from the requested / system color scheme. This mirrors the native SDK's own
  // fallback resolution (Android SDK 1.12.1+, `ColorScheme.toOctopusColorScheme`), which
  // this wrapper bypasses by always handing `OctopusTheme` an explicit palette: keyed on
  // the system setting alone, a light-only host running on a device in dark mode got the
  // dark palette — near-black `primaryLow` behind unread notifications, gray-based text
  // tuned for a dark surface — painted over its light background. Tracking the background
  // keeps every slot the host did not set in contrast with the surface it is drawn on.
  // Hosts passing a background per mode are unaffected: their background already agrees
  // with the scheme it was declared for.
  //
  // The 0.5 threshold is deliberately NOT the WCAG crossover used for the system-bar icons
  // (SystemBarContrast.kt): it is the native SDK's own cut-off in `toOctopusColorScheme`, and
  // matching it is what makes a host background resolve to the same palette through this
  // wrapper as in a native app. A background between the two thresholds therefore gets the
  // dark palette with dark bar icons — the icons pick whichever of black or white contrasts
  // more, the palette follows the native SDK. `luminance()` ignores alpha: `backgroundColor`
  // is expected opaque here, as it is by the native SDK.
  val hostBackground = themeConfig?.backgroundColor?.let { Color(it.toColorInt()) }
  val baseColorScheme = when {
    hostBackground != null ->
      if (hostBackground.luminance() < 0.5f) octopusDarkColorScheme() else octopusLightColorScheme()
    isDarkMode -> octopusDarkColorScheme()
    else -> octopusLightColorScheme()
  }
  val resolvedColorScheme = baseColorScheme.copy(
    primary = themeConfig?.primaryColor?.let { Color(it.toColorInt()) } ?: baseColorScheme.primary,
    primaryLow = themeConfig?.primaryLowContrastColor?.let { Color(it.toColorInt()) } ?: baseColorScheme.primaryLow,
    primaryHigh = themeConfig?.primaryHighContrastColor?.let { Color(it.toColorInt()) } ?: baseColorScheme.primaryHigh,
    onPrimary = themeConfig?.onPrimaryColor?.let { Color(it.toColorInt()) } ?: baseColorScheme.onPrimary,
    link = themeConfig?.linkColor?.let { Color(it.toColorInt()) } ?: baseColorScheme.link,
    background = hostBackground ?: baseColorScheme.background,
    gray100 = themeConfig?.grays?.gray100?.let { Color(it.toColorInt()) } ?: baseColorScheme.gray100,
    gray200 = themeConfig?.grays?.gray200?.let { Color(it.toColorInt()) } ?: baseColorScheme.gray200,
    gray300 = themeConfig?.grays?.gray300?.let { Color(it.toColorInt()) } ?: baseColorScheme.gray300,
    gray700 = themeConfig?.grays?.gray700?.let { Color(it.toColorInt()) } ?: baseColorScheme.gray700
  )

  // The top app bar title has no dedicated typography role of its own: the SDK renders it
  // with the ambient `LocalTextStyle` unless a style is passed explicitly, and the style
  // we pass REPLACES that ambient style instead of merging with it. A bare
  // `TextStyle(fontFamily = ...)` would therefore drop the ambient font size too, so a
  // complete style has to be supplied — and the ambient one is not readable from this call
  // site, only from inside the title slot.
  //
  // Known consequence, matching Flutter: basing the style on the resolved `body1` means a
  // host that sets only a font override also gets the nav-bar title at body1's size,
  // smaller than the default title size. `textStyles.body1.fontSize` is the knob to take
  // it back. Documented on `OctopusFonts.fontFamily` and in the changeset.
  //
  // Only build an explicit style at all when a font override is requested, so the default
  // path keeps the ambient style untouched.
  val navBarTitleTextStyle = if (resolvedFontFamily != null || resolvedFontWeight != null) {
    typography.body1.copy(
      fontFamily = resolvedFontFamily ?: typography.body1.fontFamily,
      fontWeight = resolvedFontWeight ?: typography.body1.fontWeight
    )
  } else {
    null
  }
  val navBarTitleConfig = themeConfig?.fonts?.navBarTitle
  val resolvedTitleFamily = remember(navBarTitleConfig?.fontFamily, context) {
    resolveFontFamily(
      navBarTitleConfig?.fontFamily, context, "theme.fonts.navBarTitle.fontFamily", "current title font"
    )
  }
  val octopusTopAppBarTitle: (@Composable (String?) -> Unit)? = if (navBarTitleConfig != null) {
    { text ->
      // Read inside Material's title slot: outside it LocalTextStyle is body text.
      val base = navBarTitleTextStyle ?: LocalTextStyle.current
      OctopusTopAppBarDefaults.title(
        textStyle = resolveNavBarTitleStyle(base, navBarTitleConfig, resolvedTitleFamily)
      )(text)
    }
  } else {
    // Preserve the existing path exactly when the title override is absent.
    navBarTitleTextStyle?.let { OctopusTopAppBarDefaults.title(textStyle = it) }
  }

  // Parity wave — navigation & theme: a per-call override wins over the global topAppBar
  // config, which wins over the plain default — same precedence for all three overrides.
  val effectiveColoredBackground = navBarPrimaryColorOverride ?: topAppBarConfig?.coloredBackground ?: false

  SideEffect {
    onSystemBarColors?.invoke(
      if (effectiveColoredBackground) resolvedColorScheme.primary else resolvedColorScheme.background,
      resolvedColorScheme.background
    )
  }

  // Build a primary-colored top app bar when requested; otherwise use the default.
  val octopusTopAppBar = if (effectiveColoredBackground) {
    OctopusTopAppBarDefaults.topAppBar(
      title = octopusTopAppBarTitle ?: OctopusTopAppBarDefaults.title(),
      colors = TopAppBarDefaults.topAppBarColors(
        containerColor = resolvedColorScheme.primary,
        titleContentColor = resolvedColorScheme.onPrimary,
        navigationIconContentColor = resolvedColorScheme.onPrimary,
        actionIconContentColor = resolvedColorScheme.onPrimary
      )
    )
  } else {
    OctopusTopAppBarDefaults.topAppBar(
      title = octopusTopAppBarTitle ?: OctopusTopAppBarDefaults.title()
    )
  }

  // Apply theme with custom colors, logo, typography, content padding, and top app bar
  OctopusTheme(
    colorScheme = resolvedColorScheme,
    images = images,
    typography = typography,
    topAppBar = octopusTopAppBar
  ) {
    val navController = rememberNavController()

    // Latched per initial screen, so a later `onBackRequested` change never rebuilds the graph.
    val initialScreenIsRoot = remember(initialScreen) { initialScreenAsRoot }
    val rootInitialScreen = initialScreen.takeIf { initialScreenIsRoot }
    val pushedInitialScreen = initialScreen.takeUnless { initialScreenIsRoot }
    val startRoute = remember(createPostInfo, rootInitialScreen) {
      bridgeStartRoute(createPostInfo, rootInitialScreen)
    }
    // The native SDK empties the back stack at its root before calling `onBack` (see
    // restoreBridgeRoot): put the root back so the view never goes blank. Only when something
    // consumes `onBack` — without a listener the restored root would swallow system back for
    // good, and bring a just-published editor back prefilled.
    val onBackIsConsumed by rememberUpdatedState(initialScreenAsRoot)
    val delegateBack: () -> Unit = {
      if (onBackIsConsumed) navController.restoreBridgeRoot(startRoute)
      onBack()
    }

    val graphBuilder: NavGraphBuilder.() -> Unit = {
      composable(route = BRIDGE_HOME_ROUTE) { homeEntry ->
        // OctopusHomeScreen has no system-back handling of its own at the root (the SDK's
        // detail screens do, see OctopusSystemBackHandler), so the embedded root feed mirrors it
        // here: only while the feed is the visible root and a leading icon wired to `onBack` is
        // shown. Lifecycle-scoped through the entry, so a hidden (`isVisible = false`) or
        // detached view never takes back from the host.
        if (forwardsRootFeedBack(hostHandlesBack, showNavBar, backButton, navBarLeadingAction)) {
          val currentEntry by navController.currentBackStackEntryAsState()
          val isVisibleRoot = currentEntry?.id == homeEntry.id &&
            navController.previousBackStackEntry == null
          BackHandler(enabled = isVisibleRoot, onBack = delegateBack)
        }
        val contentPadding = if (bottomContentPadding != null) {
          OctopusHomeDefaults.contentPadding(bottom = bottomContentPadding)
        } else {
          OctopusHomeDefaults.contentPadding()
        }
        val resolvedOnNavigateToUrl = { url: String ->
          if (interceptUrls) {
            OctopusEventEmitter.instance?.emitNavigateToUrl(url)
            UrlOpeningStrategy.HandledByApp
          } else {
            openUrlInCustomTab(context, url)
            UrlOpeningStrategy.HandledByApp
          }
        }
        if (showNavBar) {
          val homeTitle = homeTitleText(
            navBarTitleOverride ?: topAppBarConfig?.takeIf { it.titleType == "text" }?.titleText
          )
          // Native 1.16 lets any non-null title win over the theme logo. Apply the
          // iOS precedence (non-empty text hides the logo) to this home screen only,
          // preserving logos on other bars.
          OctopusTheme(images = homeImagesForTitle(OctopusTheme.images, homeTitle)) {
            OctopusHomeScreen(
              navController = navController,
              titleText = homeTitle,
              titleCentered = titleCenteredOverride ?: topAppBarConfig?.centered ?: false,
              contentPadding = contentPadding,
              backIcon = backButton,
              leadingNavigationIcon = navBarLeadingAction,
              onBack = delegateBack,
              onNavigateToLogin = {
                OctopusEventEmitter.instance?.emitLoginRequired()
              },
              onNavigateToProfileEdit = { fieldToEdit ->
                OctopusEventEmitter.instance?.emitEditUser(fieldToEdit)
              },
              onNavigateToUrl = resolvedOnNavigateToUrl,
              onNavigateToProfile = onNavigateToProfile,
              onNavigateToClientObject = onNavigateToClientObject
            )
          }
        } else {
          // Mirrors the Flutter Android embedding's `showNavBar = false` branch: no top app
          // bar at all, so titleText/titleCentered/backIcon/navBarLeadingAction have nothing
          // to apply to and are dropped here on purpose.
          OctopusHomeContent(
            navController = navController,
            contentPadding = contentPadding,
            onNavigateToLogin = {
              OctopusEventEmitter.instance?.emitLoginRequired()
            },
            onNavigateToProfileEdit = { fieldToEdit ->
              OctopusEventEmitter.instance?.emitEditUser(fieldToEdit)
            },
            onNavigateToUrl = resolvedOnNavigateToUrl,
            onNavigateToProfile = onNavigateToProfile,
            onNavigateToClientObject = onNavigateToClientObject
          )
        }
      }
      octopusComposables(
        navController = navController,
        // Since native 1.15 the SDK destinations inherit the host NavHost transitions, and this
        // NavHost sets none (cross-fade). Keep the 1.14 horizontal slide, the Android match for
        // the iOS navigation push.
        transitions = OctopusTransitionsDefaults(),
        // Propagate the host bottom content padding to the SDK sub-screens too
        // (post/comment detail, create-post, …), not just the main feed above. The
        // embedded platform view consumes the system-bar insets, so without this the
        // post-detail's bottom comment composer renders inside the gesture nav area
        // and gets clipped — same gap Flutter fixed in flutter#147 (issue #54).
        container = { _, content ->
          OctopusTheme {
            // Gate on > 0 like Flutter does: an explicit host 0 must stay a true
            // no-op, not a zero-padding Box wrapping the screen.
            val subScreenBottomPadding = bottomContentPadding?.takeIf { it > 0.dp }
            if (subScreenBottomPadding != null) {
              Box(Modifier.padding(bottom = subScreenBottomPadding)) {
                content()
              }
            } else {
              content()
            }
          }
        },
        onBack = delegateBack,
        onNavigateToLogin = {
          OctopusEventEmitter.instance?.emitLoginRequired()
        },
        onNavigateToProfileEdit = { fieldToEdit ->
          OctopusEventEmitter.instance?.emitEditUser(fieldToEdit)
        },
        onNavigateToUrl = { url: String ->
          if (interceptUrls) {
            OctopusEventEmitter.instance?.emitNavigateToUrl(url)
            UrlOpeningStrategy.HandledByApp
          } else {
            openUrlInCustomTab(context, url)
            UrlOpeningStrategy.HandledByApp
          }
        },
        onNavigateToProfile = onNavigateToProfile,
        onNavigateToClientObject = onNavigateToClientObject
      )
    }

    // Set the real start destination before attaching the graph: there must be no feed entry
    // underneath an initial screen (iso iOS, where every initial screen is the SDK's root). At
    // that root the native SDK delegates its top-bar back icon and system back — and, for the
    // editor, cancel, confirmed discard and successful publication — to `onBack`.
    val graph = remember(navController, createPostInfo, rootInitialScreen, graphBuilder) {
      navController.createGraph(startDestination = BRIDGE_HOME_ROUTE, builder = graphBuilder)
        .apply { setBridgeInitialDestination(createPostInfo, rootInitialScreen) }
    }
    NavHost(modifier = modifier, navController = navController, graph = graph)

    linkPath?.takeIf { it.isNotBlank() }?.let { link ->
      LaunchedEffect(link) {
        try {
          navController.navigate(Uri.parse("octopus-sdk://$link"))
        } catch (e: Exception) {
          Log.w("OctopusContent", "Deep link navigation failed: ${redactedUrlForLog("octopus-sdk://$link")} (${e.javaClass.simpleName})")
        }
      }
    }

    createPostInfo?.let { info ->
      LaunchedEffect(info) {
        // The signer cannot ride serialized route arguments. Keep the SDK helper's session
        // registration even though starting on the editor no longer calls navigateTo… .
        OctopusSDK.setBridgeShareTokenProvider(info.bridgeShareTokenProvider)
      }
    }

    // Embedded view without `onBackRequested` (see `initialScreenAsRoot`): the initial screen
    // keeps the main feed underneath it.
    pushedInitialScreen?.let { screen ->
      LaunchedEffect(screen) { navController.pushBridgeInitialScreen(screen) }
    }
  }
}

/**
 * Resolves a theme-wide `fontFamily` from a native Android font resource.
 *
 * The name is never resolved from the JavaScript bundle: the SDK's screens are a Compose
 * tree, so the font has to be a resource the host app ships under `res/font/` — which is
 * what linking it with `react-native-asset` does. `res/font/my_brand_font.ttf` is passed
 * as `'my_brand_font'`. When nothing matches, log a warning and keep the SDK's own font
 * rather than dropping the request silently.
 */
internal fun resolveFontFamily(
  name: String?,
  context: Context,
  property: String = "theme.fonts.fontFamily",
  fallback: String = "default SDK font"
): FontFamily? {
  if (name.isNullOrBlank()) return null
  return try {
    val resId = context.resources.getIdentifier(name, "font", context.packageName)
    if (resId != 0) {
      FontFamily(Font(resId))
    } else {
      Log.w(
        "OctopusContent",
        "$property ${fontNameForLog(name)} was not found under res/font/ in the host app; " +
          "keeping the $fallback. Resource names are lowercase with underscores " +
          "only, and carry no file extension."
      )
      null
    }
  } catch (e: Exception) {
    Log.w("OctopusContent", "$property ${fontNameForLog(name)} could not be resolved (${e.javaClass.simpleName})")
    null
  }
}

private fun createCustomTypography(
  themeConfig: OctopusThemeConfig?,
  fontFamily: FontFamily?,
  fontWeight: FontWeight?
): OctopusTypography {
  val defaultTypography = OctopusTypographyDefaults.typography()

  if (themeConfig?.fonts == null) {
    return defaultTypography
  }

  val fontsConfig = themeConfig.fonts!!
  val textStyles = fontsConfig.textStyles

  // Create custom typography based on new unified font configuration. A theme-wide
  // family/weight is enough on its own: it applies to every slot, with or without a
  // per-style entry.
  if ((textStyles != null && textStyles.isNotEmpty()) || fontFamily != null || fontWeight != null) {
    return OctopusTypographyDefaults.typography(
      title1 = createTextStyle(textStyles?.get("title1"), defaultTypography.title1, fontFamily, fontWeight),
      title2 = createTextStyle(textStyles?.get("title2"), defaultTypography.title2, fontFamily, fontWeight),
      body1 = createTextStyle(textStyles?.get("body1"), defaultTypography.body1, fontFamily, fontWeight),
      body2 = createTextStyle(textStyles?.get("body2"), defaultTypography.body2, fontFamily, fontWeight),
      caption1 = createTextStyle(textStyles?.get("caption1"), defaultTypography.caption1, fontFamily, fontWeight),
      caption2 = createTextStyle(textStyles?.get("caption2"), defaultTypography.caption2, fontFamily, fontWeight)
    )
  }

  return defaultTypography
}

/**
 * Builds one typography slot from its per-style config plus the theme-wide overrides.
 *
 * A resolved theme-wide [fontFamily] wins over the style's own `fontType`: `fontType` can
 * only name one of three *system* families, so an arbitrary registered family is the more
 * specific request. When the family did not resolve, [fontFamily] arrives null and the
 * slot falls back to its `fontType` exactly as before.
 */
private fun createTextStyle(
  textStyleConfig: OctopusTextStyleConfig?,
  defaultStyle: TextStyle,
  fontFamily: FontFamily? = null,
  fontWeight: FontWeight? = null
): TextStyle {
  if (textStyleConfig == null && fontFamily == null && fontWeight == null) {
    return defaultStyle
  }

  val resolvedFontFamily = when {
    fontFamily != null -> fontFamily
    // No per-style config at all: only a theme-wide weight brought us here, so leave the
    // default slot's family untouched.
    textStyleConfig == null -> defaultStyle.fontFamily
    else -> when (textStyleConfig.fontType) {
      "serif" -> FontFamily.Serif
      "monospace" -> FontFamily.Monospace
      "default" -> FontFamily.Default
      else -> FontFamily.Default
    }
  }

  val fontSize = textStyleConfig?.fontSize?.let {
    // Use points directly as sp (1 point ≈ 1 sp on Android)
    it.sp
  } ?: defaultStyle.fontSize

  return defaultStyle.copy(
    fontFamily = resolvedFontFamily,
    fontSize = fontSize,
    fontWeight = fontWeight ?: defaultStyle.fontWeight
  )
}

internal suspend fun loadImageFromUri(uri: String, context: Context, isLogo: Boolean): Painter? {
  val metrics = context.resources.displayMetrics
  // A logo can span the app bar; icon slots are square. Allow 64 dp on the
  // short edge (the SDK draws its app-bar logo at 32 dp).
  val height = (64 * metrics.density).roundToInt().coerceAtLeast(1)
  val width = if (isLogo) metrics.widthPixels.coerceAtLeast(height) else height
  val key = ThemeImageKey(uri, width, height)
  imageCache.get(key)?.let { return BitmapPainter(it.asImageBitmap()) }

  return withContext(Dispatchers.IO) {
    try {
      val bitmap = if (uri.startsWith("http://", ignoreCase = true) ||
        uri.startsWith("https://", ignoreCase = true)) {
        loadFromNetwork(uri, context, width, height)
      } else {
        loadReactNativeAsset(uri, context)
      }
      bitmap?.let {
        imageCache.put(key, it)
        BitmapPainter(it.asImageBitmap())
      }
    } catch (e: Exception) {
      Log.w("OctopusActivity", "Failed to load image from URI: ${redactedUrlForLog(uri)} (${e.javaClass.simpleName})")
      null
    }
  }
}

private suspend fun loadFromNetwork(url: String, context: Context, width: Int, height: Int): Bitmap? {
  // Spool once: inspecting dimensions and decoding need separate passes, and
  // the compressed body itself may be too large to buffer in host memory.
  val bitmap = fetchRemote(url) { input ->
    val file = File.createTempFile("octopus-theme-", null, context.cacheDir)
    try {
      file.outputStream().use { output -> input.copyTo(output) }
      val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
      BitmapFactory.decodeFile(file.path, bounds)
      val factor = maxOf(bounds.outWidth / width, bounds.outHeight / height, 1)
      val options = BitmapFactory.Options().apply { inSampleSize = Integer.highestOneBit(factor) }
      BitmapFactory.decodeFile(file.path, options)
    } finally {
      file.delete()
    }
  }
  if (bitmap == null) Log.w("OctopusActivity", "Failed to load image from network: ${redactedUrlForLog(url)}")
  return bitmap
}

private fun loadReactNativeAsset(assetName: String, context: Context): Bitmap? {
  return try {
    // First try: Direct drawable resource lookup (most common case)
    val drawableResult = loadFromDrawableResources(assetName, context)
    if (drawableResult != null) {
      return drawableResult
    }

    // Second try: Assets folder with strategic path checking
    loadFromAssetsFolder(assetName, context)
  } catch (e: Exception) {
    Log.w("OctopusActivity", "Failed to load asset: ${redactedUrlForLog(assetName)} (${e.javaClass.simpleName})")
    null
  }
}

private fun loadFromAssetsFolder(assetName: String, context: Context): Bitmap? {
  // Check if assetName already has extension
  val hasExtension = assetName.contains(".")
  val extensions = if (hasExtension) listOf("") else listOf("png", "jpg", "jpeg", "webp")

  val folders = listOf(
    "",
    "drawable-mdpi",
    "drawable-hdpi",
    "drawable-xhdpi",
    "drawable-xxhdpi",
    "drawable-xxxhdpi",
    "drawable"
  )

  for (folder in folders) {
    for (ext in extensions) {
      val filename = if (ext.isEmpty()) assetName else "$assetName.$ext"
      val path = if (folder.isEmpty()) filename else "$folder/$filename"

      try {
        context.assets.open(path).use { inputStream ->
          val bitmap = BitmapFactory.decodeStream(inputStream)
          if (bitmap != null) {
            return bitmap
          }
        }
      } catch (e: Exception) {
        // Continue to next path
      }
    }
  }

  return null
}

private fun loadFromDrawableResources(assetName: String, context: Context): Bitmap? {
  return try {
    // Try exact match first
    val resourceId = context.resources.getIdentifier(
      assetName, "drawable", context.packageName
    )
    if (resourceId != 0) {
      return loadBitmapFromResource(context, resourceId)
    }

    // Fallback: fuzzy search (only if exact match fails)
    val drawableResources = getAllDrawableResources(context)
    for (resourceName in drawableResources) {
      if (isResourceNameMatch(resourceName, assetName)) {
        val resId = context.resources.getIdentifier(
          resourceName, "drawable", context.packageName
        )
        if (resId != 0) {
          return loadBitmapFromResource(context, resId)
        }
      }
    }

    null
  } catch (e: Exception) {
    null
  }
}

private fun loadBitmapFromResource(context: Context, resourceId: Int): Bitmap? {
  return try {
    BitmapFactory.decodeResource(context.resources, resourceId)
  } catch (e: Exception) {
    null
  }
}

private fun getAllDrawableResources(context: Context): List<String> {
  // Return cached result if available
  cachedDrawableResources?.let { return it }

  return try {
    val packageName = context.packageName
    val drawableResources = mutableListOf<String>()

    // Get all drawable resources by scanning the R.drawable class
    val drawableClass = Class.forName("$packageName.R\$drawable")
    val fields = drawableClass.declaredFields

    for (field in fields) {
      if (field.type == Int::class.javaPrimitiveType) {
        drawableResources.add(field.name)
      }
    }

    // Cache for future use
    cachedDrawableResources = drawableResources
    drawableResources
  } catch (e: Exception) {
    Log.w("OctopusActivity", "Failed to get drawable resources", e)
    emptyList()
  }
}

private fun isResourceNameMatch(resourceName: String, assetName: String): Boolean {
  val normalizedResourceName = resourceName.lowercase()
  val normalizedAssetName = assetName.lowercase()

  // Only check if one contains the other - removed dangerous generic patterns
  return normalizedResourceName.contains(normalizedAssetName) ||
    normalizedAssetName.contains(normalizedResourceName)
}
