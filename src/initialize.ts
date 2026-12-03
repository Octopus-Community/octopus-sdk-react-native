import { OctopusReactNativeSdk } from './internals/nativeModule';
import { sdkVersion } from './internals/sdkVersion';
import type { UserProfileField } from './types/userProfileField';
import type { ImageResolvedAssetSource } from 'react-native';
import { Appearance, Platform } from 'react-native';
import { colorSchemeManager } from './internals/colorSchemeManager';
import { parseFontConfig, type ParsedFontConfig } from './internals/fontParser';
import { normalizeThemeColors } from './internals/colorValidator';
import {
  flattenIconOverridesWithScales,
  withValidScale,
} from './internals/iconOverrides';
import type { OctopusIcons } from './types/octopusIcons';
import {
  beginSessionStartup,
  publishIsInitialised,
  refreshStateSnapshot,
} from './internals/stateChannels';
import type { ApiServer } from './types/apiServer';
import { setIsInitialised } from './internals/initialisationState';

/**
 * Color set for a specific appearance mode (light or dark).
 *
 * Every color is an optional hex string in one of these forms, with or without the
 * leading `#`: `#RRGGBB`, the `#RGB` shorthand, or `#AARRGGBB` to carry alpha.
 * **Alpha comes first**, as both native SDKs read it — an 8-digit value is *not* the
 * `#RRGGBBAA` of CSS. Whichever form you use is rewritten to `#RRGGBB` / `#AARRGGBB`
 * before it reaches the native layer, so the same input renders the same color on
 * Android and on iOS. A value that is not a parseable hex string is dropped, the SDK
 * default applies, and a warning is logged by `initialize`.
 */
export interface OctopusColorSet {
  /** Primary color set for branding (hex format: #FF6B35 or FF6B35) */
  primary?: string;
  /** Primary low contrast color (lighter variation of primary) (hex format: #FF6B35 or FF6B35) */
  primaryLowContrast?: string;
  /** High contrast variation of primary color (hex format: #FF6B35 or FF6B35) */
  primaryHighContrast?: string;
  /** Color for content displayed over the primary color (hex format: #FF6B35 or FF6B35) */
  onPrimary?: string;
  /**
   * Color of links, i.e. URLs rendered inside posts and comments
   * (hex format: #FF6B35 or FF6B35).
   *
   * Cosmetic only — it does not change how a link is opened. Omit it to keep the
   * native default.
   */
  link?: string;
  /**
   * Background color of the community screens (hex format: #FF6B35 or FF6B35).
   *
   * Omit it to keep the native default: the Octopus light/dark scheme background on
   * Android, the system background on iOS.
   */
  background?: string;
  /**
   * **Android only.** First step of the native SDK's neutral gray ramp, the one nearest the
   * page: snackbar and tooltip ink, and the default page background in dark mode
   * (hex format: #FF6B35 or FF6B35). Overriding it does not move the page background:
   * set {@link background} for that.
   *
   * The four `gray*` keys let a host move the community's neutral surfaces, hairlines and
   * body text onto its own ladder — a navy dark theme rather than the default neutral
   * grays. Each one is optional and independent: an omitted key keeps the native default,
   * so a theme that sets none of them renders exactly as before.
   *
   * Unlike {@link link} and {@link background}, a gray given in one mode of a
   * `{ light, dark }` set is **not** applied to the other mode: the ramp is tuned per
   * appearance, and a dark gray reused in light mode would invert the contrast. A single
   * color set still applies to both modes, as every other key does.
   *
   * Ignored on iOS, whose native SDK does not expose its gray ramp for customization.
   */
  gray100?: string;
  /**
   * **Android only.** Second step of the native gray ramp: low-contrast fills such as poll
   * bars and disabled content (hex format: #FF6B35 or FF6B35). Same rules as
   * {@link gray100}.
   */
  gray200?: string;
  /**
   * **Android only.** Third step of the native gray ramp: hairlines, dividers and borders,
   * and the default `disabled` color (hex format: #FF6B35 or FF6B35). Same rules as
   * {@link gray100}; overriding it does not move `disabled`.
   */
  gray300?: string;
  /**
   * **Android only.** Secondary-text step of the native gray ramp: post metadata,
   * counters and toggles (hex format: #FF6B35 or FF6B35). Same rules as {@link gray100}.
   */
  gray700?: string;
}

/**
 * Font type options for unified cross-platform font configuration.
 */
export type OctopusFontType = 'serif' | 'monospace' | 'default';

/**
 * Font size configuration for different text types.
 */
export interface OctopusFontSize {
  /** Font size in points (will be converted to platform-specific units) */
  size?: number;
}

/**
 * Font configuration for a specific text type.
 */
export interface OctopusTextStyle {
  /**
   * Font type: serif, monospace, or default (uses system default).
   *
   * This is the narrow, per-style knob: it can only pick one of the three
   * *system* font designs. To use a font of your own, set
   * {@link OctopusFonts.fontFamily} on the theme instead — a resolved
   * `fontFamily` takes precedence over `fontType` on every style (see its
   * documentation for the full precedence rule).
   */
  fontType?: OctopusFontType;
  /** Font size configuration */
  fontSize?: OctopusFontSize;
}

/**
 * Font configuration for customizing the Octopus UI typography.
 */
export interface OctopusFonts {
  /**
   * Custom font family applied to all SDK text (titles, body text, captions,
   * navigation-bar items).
   *
   * **This name is not resolved from the JavaScript bundle.** A font linked with
   * `react-native-asset` / `react-native.config.js` is registered with the *host
   * app*, and that is exactly what is needed here: both native SDKs render their
   * screens natively (Compose on Android, SwiftUI on iOS), so the font must exist
   * as a **native** resource under this exact name:
   *
   * - **Android**: the resource name of a font file, or of an XML
   *   `<font-family>`, under `android/app/src/main/res/font/` in the host app —
   *   `res/font/my_brand_font.ttf` is passed as `'my_brand_font'` (resource names
   *   are lowercase with underscores only, no extension).
   * - **iOS**: the exact **PostScript name** of a font added to the Xcode project
   *   and declared under `UIAppFonts` in `Info.plist`. This is often *not* the
   *   filename — check it with Font Book.
   *
   * If the name does not resolve, the SDK logs a native warning and keeps its own
   * default font.
   *
   * **Precedence over {@link OctopusTextStyle.fontType}**: these two are not
   * competing mechanisms — `fontFamily` names an arbitrary registered family for
   * the whole theme, `fontType` picks one of three *system* designs for one style.
   * A `fontFamily` that resolves natively wins on every style, and `fontType` is
   * ignored; if it does not resolve, each style falls back to its `fontType` (and
   * then to the system default), so a `fontType` set alongside still works as the
   * fallback it now is. Setting both logs a warning at `initialize` naming the
   * styles whose `fontType` is being superseded.
   *
   * **Android navigation-bar side effect**: setting this (or {@link fontWeight})
   * also sets the Android navigation-bar title to the size of the `body1` style,
   * which is smaller than the title size used with no font override. The native
   * top-app-bar title has no typography role of its own and the style we pass
   * replaces the ambient one rather than merging with it, so a complete style has
   * to be supplied. Use {@link navBarTitle} to override the title independently, or
   * `textStyles.body1.fontSize` to control that base size.
   *
   * Omit it to keep each native SDK's own default font.
   */
  fontFamily?: string;
  /**
   * Custom font weight applied to all SDK text, on a 100 (thinnest) - 900
   * (boldest) scale — the same scale as CSS `font-weight` and React Native's own
   * numeric `fontWeight`.
   *
   * Unlike {@link fontFamily} this needs no native registration: it is applied on
   * top of whichever family is in effect (custom or default), and native rendering
   * picks the closest weight the font actually has a face for. iOS buckets the
   * value to the nearest of SwiftUI's nine named weights, which have no
   * arbitrary-integer initializer.
   *
   * Must be a whole number within 100-900. Anything else is dropped with a warning
   * at `initialize` and the native default weight applies.
   *
   * Setting this also triggers the Android navigation-bar side effect described on
   * {@link fontFamily}.
   *
   * Omit it to keep each native SDK's own default weight.
   */
  fontWeight?: number;
  /**
   * Android only. Overrides the text title font of every Octopus navigation bar.
   * On iOS the title follows your app's navigation bar appearance; this is ignored.
   *
   * Each omitted property keeps the bar's current style, including any global
   * fontFamily / fontWeight override. Logos and back / close buttons are unchanged.
   * The main-feed title requires native Android SDK 1.16 or later.
   */
  navBarTitle?: {
    /** Android res/font resource name, without extension, as for fontFamily. */
    fontFamily?: string;
    /** Positive size in sp. Invalid or non-positive values are ignored. */
    fontSize?: OctopusFontSize;
  };
  /**
   * Unified font configuration for different text types.
   */
  textStyles?: {
    /** Configuration for title1 text */
    title1?: OctopusTextStyle;
    /** Configuration for title2 text */
    title2?: OctopusTextStyle;
    /** Configuration for body1 text */
    body1?: OctopusTextStyle;
    /** Configuration for body2 text */
    body2?: OctopusTextStyle;
    /** Configuration for caption1 text */
    caption1?: OctopusTextStyle;
    /** Configuration for caption2 text */
    caption2?: OctopusTextStyle;
    /**
     * Configuration for navigation-bar items (back / close labels, bar actions).
     *
     * **iOS only.** The native iOS theme has a dedicated `navBarItem` font slot,
     * but the native Android typography has no counterpart, so this style has no
     * effect on Android.
     *
     * Omit it to keep the previous behaviour: nav-bar items follow `body1`.
     * If `body1` is omitted too, the slot falls back to a 17pt system font —
     * *not* to the native iOS default of `.body`: as soon as `textStyles`
     * carries any entry, the bridge builds all seven slots explicitly, so the
     * native per-slot defaults no longer apply. Passing no `fonts` block at all
     * is what leaves the native theme untouched.
     */
    navBarItem?: OctopusTextStyle;
  };
  /**
   * Pre-processed font configuration for native platforms.
   * This is automatically generated and should not be set manually.
   */
  parsedConfig?: ParsedFontConfig | null;
}

/**
 * Theme configuration for customizing the Octopus UI appearance.
 *
 * Supports two approaches:
 * 1. Single color set (backward compatible) - colors are applied to both light and dark modes
 * 2. Dual mode colors - separate color sets for light and dark modes
 */
export interface OctopusTheme {
  /**
   * Color customization options.
   *
   * For backward compatibility, you can pass a single color set that will be used for both light and dark modes.
   * For enhanced theming, you can pass separate color sets for light and dark modes.
   */
  colors?:
    | OctopusColorSet
    | {
        /** Colors for light mode */
        light: OctopusColorSet;
        /** Colors for dark mode */
        dark: OctopusColorSet;
      };
  /** Font customization options */
  fonts?: OctopusFonts;
  /** Logo customization */
  logo?: {
    /** Local image resource - use Image.resolveAssetSource(require('./path/to/image.png')) */
    image?: ImageResolvedAssetSource;
  };
  /**
   * Icon overrides. Every slot is optional: an absent slot keeps the native default icon,
   * and omitting `icons` leaves the native icon set untouched. Icons are tinted with the
   * theme colors (reactions and screen-state illustrations excepted). See {@link OctopusIcons} for the slots and the
   * image guidelines.
   */
  icons?: OctopusIcons;
}

/**
 * Customizes the main-feed navigation bar (TopAppBar).
 *
 * Set globally via {@link InitializeParams.topAppBar}. Applies to both the
 * modal (`openUI()`) and the embedded `<OctopusUIView>`.
 */
export interface OctopusTopAppBar {
  /**
   * What to show as the title.
   * - `{ type: 'logo' }` — uses `theme.logo` (the default when omitted)
   * - `{ type: 'text', text }` — custom text (keep under ~18 characters)
   * @default { type: 'logo' }
   */
  title?: { type: 'logo' } | { type: 'text'; text: string };

  /**
   * Title alignment.
   * @default 'leading'
   */
  alignment?: 'leading' | 'center';

  /**
   * Use the theme's primary color as the nav-bar background.
   * On iOS this requires iOS 16+ (ignored on earlier versions).
   * @default false
   */
  coloredBackground?: boolean;
}

/**
 * UI customization options for platform-specific layout adjustments.
 */
export interface OctopusUIOptions {
  /**
   * Bottom padding reserved below the Octopus UI, in points on iOS and dp on Android.
   *
   * Its meaning depends on how the UI is presented, and is the same on both platforms:
   *
   * - In an embedded `<OctopusUIView>`, it is the **total** bottom padding. Each bridge
   *   removes the system safe area from the equation first — Android by consuming the
   *   system insets before mounting, iOS by subtracting the safe area the embedded view
   *   sits in — so the same value renders the same band on both. On iOS the result is
   *   therefore `max(value, safeArea)`: a system safe area already larger than the
   *   requested padding satisfies the request on its own and nothing is added.
   * - In the fullscreen UI opened by `openUI()`, it is an **additional** inset applied on
   *   top of the system safe area (navigation bar on Android, home indicator on iOS).
   *
   * Values of `0` or less reserve nothing on Android in the fullscreen UI, and nothing on iOS
   * except the native margin of a window with no bottom safe area (see below).
   *
   * **iOS — no bottom safe area.** When the community home screen reaches the bottom edge of a
   * window that has no bottom safe area there (a device with a home button and no host chrome
   * below the UI, a floating iPad window), the native iOS SDK adds 16 pt on top of whatever
   * this option resolves to, `0` and an absent value included, so the profile bubble and
   * create-post button do not touch the screen edge. Nothing is added above a home indicator or
   * above host bottom chrome. This margin applies to every initial screen, including
   * `initialScreen: { type: 'profile' }`. On iOS the profile initial screen ignores the
   * configured inset (it stays `0`), but still receives this native 16 pt screen-edge margin
   * when the window has no bottom safe area.
   *
   * **iOS caveat — hardware keyboards, embedded `<OctopusUIView>`, value above `0`.** While a
   * keyboard is up, the native SDK stops reserving the band once the keyboard height it is
   * told about exceeds the very number it reserves with, and for an embedded view that number
   * is `value` minus the safe area (see above). For requested insets below the software
   * keyboard's reported height, a full-height software keyboard is above either threshold and
   * is unaffected. A **hardware** keyboard (iPad, or Bluetooth on iPhone)
   * reports only its accessory bar, so a reported height between `value - safeArea` and `value`
   * drops the band where `value` alone would have kept it, and bottom chrome of the host
   * can overlap the composer while typing. One native parameter drives both the reserved height
   * and that threshold, so the bridge cannot separate them. The fullscreen UI forwards the
   * value as is and keeps the native threshold.
   *
   * **In an embedded `<OctopusUIView>`, leaving this option out entirely is not the same as
   * passing `0`, on either platform.** Each bridge applies its own default when the option
   * is absent:
   *
   * - Android resolves it from where the view is actually mounted. Since the bridge consumes
   *   the system insets before mounting (see above), nothing else would reserve the
   *   navigation bar on an edge-to-edge device (API 35+) if the default were "no extra
   *   padding" — so it reserves whatever portion of the navigation-bar inset overlaps the
   *   view's own on-screen position, and nothing when the host has already lifted the view
   *   above the navigation bar.
   * - iOS applies a fixed **additional** 10 pt on top of the safe area the embedded view
   *   sits in — the same default the Flutter bridge applies in that state — so the profile
   *   bubble and create-post button never sit flush against the bottom edge of the view.
   *
   * Pass an explicit `0` on either platform to opt back out and reserve nothing (on iOS, the
   * native margin of a window with no bottom safe area aside, see above). Neither
   * default applies to the fullscreen UI, where an absent value has always meant "reserve
   * nothing" and continues to, apart from that same iOS native margin.
   */
  bottomSafeAreaInset?: number;
}

/**
 * Configuration params for initializing the Octopus SDK.
 */
export interface InitializeParams {
  /** Your Octopus API key obtained from the Octopus dashboard */
  apiKey: string;
  /** SSO configuration. Your app owns sign-in and supplies backend-issued tokens. */
  connectionMode: {
    /** Single Sign-On with your existing user system. */
    type: 'sso';
    /** List of user profile fields that your app manages directly. */
    appManagedFields: UserProfileField[];
  };
  /** Optional theme customization for the Octopus UI */
  theme?: OctopusTheme;
  /** Optional UI customization for layout-related tweaks */
  ui?: OctopusUIOptions;
  /** Optional main-feed navigation bar (TopAppBar) customization. */
  topAppBar?: OctopusTopAppBar;
  /**
   * Optional custom server endpoint the SDK routes its gRPC traffic to. Omit it to use
   * the Octopus default endpoint. See {@link ApiServer} for the validation rules — an
   * invalid value rejects this call with a native error.
   */
  apiServer?: ApiServer;
  /**
   * iOS only. When `true`, the SDK does not configure `AVAudioSession`; the host app
   * owns its configuration and activation during community video playback.
   * Defaults to `false`. Has no effect on Android.
   *
   * Community switches, including after `stop()`, retain the value from the last
   * successful initialization. Call `initialize()` again to change it.
   */
  appManagedAudioSession?: boolean;
}

/**
 * Initializes the Octopus SDK with the provided configuration.
 *
 * This function must be called before using any other Octopus SDK features. It sets up the SDK
 * with your API key, SSO configuration, and optional theme
 * and UI options. For SSO, you also need to set up a token provider with `useUserTokenProvider` or
 * `addUserTokenRequestListener` before calling `connectUser`.
 *
 * @param params - See {@link InitializeParams} (including `theme`, `ui`, `topAppBar`). For theming guide see the main README.
 * @see {@link connectUser} – connect a user after initialization (SSO mode).
 *
 * @example
 * ```typescript
 * await initialize({
 *   apiKey: 'your-api-key',
 *   connectionMode: { type: 'sso', appManagedFields: ['username', 'profilePicture'] }
 * });
 * await initialize({
 *   apiKey: 'your-api-key',
 *   connectionMode: { type: 'sso', appManagedFields: [] }
 * });
 * ```
 */
export function initialize(params: InitializeParams): Promise<void> {
  // Rewrite every color to the one hex shape both bridges parse, and warn for the
  // unparseable ones: each bridge falls back to the native default on its own and has
  // no way to report that back to JS.
  const themeWithCanonicalColors = normalizeThemeColors(params.theme);

  // iOS treats the presence of a fonts map as a request to build a theme, even
  // when parsedConfig is null. Remove the Android-only option from the raw map
  // too, and omit the map entirely if no shared font options remain.
  let platformFonts = themeWithCanonicalColors?.fonts;
  if (platformFonts && Platform.OS !== 'android') {
    platformFonts = { ...platformFonts };
    delete platformFonts.navBarTitle;
    if (Object.keys(platformFonts).length === 0) {
      platformFonts = undefined;
    }
  }

  // Automatically detect the current color scheme and add it to the params
  const colorScheme = Appearance.getColorScheme();

  // Pre-process font configuration to avoid duplication in native layers, and flatten the
  // icon overrides into the `slot path -> uri` map both bridges read (`iconOverrides`), with
  // a parallel `slot path -> scale` map (`iconOverrideScales`) iOS uses to draw a downloaded
  // icon at its real density. The nested `icons` object itself never crosses the bridge.
  const { icons, ...themeWithoutIcons } = themeWithCanonicalColors ?? {};
  const flatIcons = flattenIconOverridesWithScales(icons);
  const processedTheme = themeWithCanonicalColors
    ? {
        ...themeWithoutIcons,
        ...(themeWithCanonicalColors.logo?.image != null && {
          logo: {
            ...themeWithCanonicalColors.logo,
            image: withValidScale(themeWithCanonicalColors.logo.image),
          },
        }),
        fonts: platformFonts
          ? {
              ...platformFonts,
              parsedConfig: parseFontConfig(platformFonts),
            }
          : undefined,
        ...(flatIcons && {
          iconOverrides: flatIcons.uris,
          ...(Object.keys(flatIcons.scales).length > 0 && {
            iconOverrideScales: flatIcons.scales,
          }),
        }),
      }
    : undefined;

  const paramsWithColorScheme = {
    ...params,
    sdkVersion,
    appManagedAudioSession: params.appManagedAudioSession ?? false,
    theme: processedTheme,
    // A force set through setThemeMode() before initialize() is the scheme the native side
    // must start from — the Android theme config is built from this value, and a system value
    // here would overwrite the force one native call after it was pushed.
    colorScheme:
      colorSchemeManager.getForcedColorScheme() ?? (colorScheme || undefined),
  };

  // Set the theme in the color scheme manager for dual-mode support
  colorSchemeManager.setTheme(processedTheme || null);

  // Start listening to color scheme changes for automatic updates
  colorSchemeManager.startListening();

  // Start tracking the reactive state channels (profile, groups, connection state, initialization)
  // before handing over to the native side, so a value published *during* initialization is
  // captured rather than missed. This is the counterpart of the Flutter wrapper calling
  // `_initializeEventChannel()` on entry to `initialize()`.
  beginSessionStartup();

  return OctopusReactNativeSdk.initialize(paramsWithColorScheme).then(() => {
    // Re-push an active setThemeMode() force now that the native side exists (iOS holds the
    // override outside of initialize; a re-initialize() rebuilt the Android config).
    colorSchemeManager.pushForcedColorScheme();
    // Parity wave — lifecycle: client-side, optimistic mirror consumed synchronously by
    // `isInitialised()` — see `internals/initialisationState.ts`.
    setIsInitialised(true);
    // Parity wave — state streams: Flutter sets `_lastIsInitialised = true` right after its own
    // await, without waiting for the native event. Do the same: the native sides disagree on
    // whether `isInitialisedChanged(true)` reaches JS before or after this promise resolves, and
    // publishing here makes the `addIsInitialisedListener` channel deterministic on both. A
    // native event carrying the same value is collapsed as a duplicate.
    publishIsInitialised(true);
    refreshStateSnapshot();
  });
}
