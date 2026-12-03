// Parity wave — lifecycle
import { OctopusReactNativeSdk } from './internals/nativeModule';
import { sdkVersion } from './internals/sdkVersion';
import { setIsInitialised } from './internals/initialisationState';
import {
  beginSessionStartup,
  publishIsInitialised,
  refreshStateSnapshot,
} from './internals/stateChannels';
import type { InitializeParams } from './initialize';
import type { ApiServer } from './types/apiServer';

/**
 * Configuration params for {@link switchCommunity}.
 *
 * Reuses the same required SSO `connectionMode` object as {@link InitializeParams}.
 */
export interface SwitchCommunityParams {
  /** The API key that identifies the community to switch to. */
  apiKey: string;
  /**
   * The connection mode to use on the new community.
   * - `sso`: Use Single Sign-On with your existing user system
   */
  connectionMode: InitializeParams['connectionMode'];
  /**
   * Optional custom server endpoint the SDK routes its gRPC traffic to on the new
   * community. Omit it to use the Octopus default endpoint.
   */
  apiServer?: ApiServer;
}

/**
 * Switches the SDK to a different community (a different API key) at runtime.
 *
 * This:
 * - Resets the SDK (disconnects the user and clears all locally cached data)
 * - Reinitializes the SDK with the new community configuration
 *
 * After this resolves, the user needs to be reconnected on the new community (e.g. via
 * {@link connectUser}). This call is safe even if the SDK is not currently initialised —
 * it initialises it directly on the new community in that case, on both platforms
 * including reactive events ({@link isInitialised}'s counterparts: notification counts,
 * community-access state, SDK events all start emitting for the new community too).
 *
 * A warm switch waits for a fresh native state snapshot. When an older app binary cannot
 * confirm that snapshot, listeners receive an empty profile, group list and connection state
 * until the next native update. A confirmed cold start keeps values received during startup.
 *
 * **You must remount `<OctopusUIView>` after switching.** Change the `key` prop you pass
 * to `<OctopusUIView>` (e.g. to the new community's API key) so React re-creates the
 * native view for the new community, instead of reusing the one bound to the previous
 * community.
 *
 * **Known limitation on Android:** natively, `switchCommunity` is implemented as
 * `reset()` + `initialize()`. If the `initialize()` half throws, the SDK is left
 * uninitialised, but {@link isInitialised} on the JS side keeps whatever value it had
 * before the call (this function only flips it to `true` on success). This is a
 * best-effort tracking choice, not a bug fix target for this API — check the promise
 * rejection rather than {@link isInitialised} to detect a failed switch.
 *
 * @param params - See {@link SwitchCommunityParams}.
 * @returns A promise that resolves when the switch completes.
 * @throws An error if the call fails.
 * @see {@link initialize}
 * @see {@link reset}
 * @see {@link stop}
 *
 * @example
 * ```typescript
 * await switchCommunity({
 *   apiKey: 'new-community-api-key',
 *   connectionMode: { type: 'sso', appManagedFields: [] },
 * });
 * // Then remount the embedded UI, e.g.:
 * // <OctopusUIView key="new-community-api-key" ... />
 * await connectUser(user);
 * ```
 */
export async function switchCommunity(
  params: SwitchCommunityParams
): Promise<void> {
  const wasStopped = beginSessionStartup();
  const startup = await OctopusReactNativeSdk.switchCommunity({
    ...params,
    sdkVersion,
  });
  setIsInitialised(true);
  publishIsInitialised(true);
  // Both current bridges emit all three values before acknowledging the snapshot.
  // A confirmed cold start has no earlier community whose events could cross the switch.
  await refreshStateSnapshot(startup !== 'cold' && !wasStopped);
}
