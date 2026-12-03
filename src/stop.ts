// Parity wave — lifecycle
import { OctopusReactNativeSdk } from './internals/nativeModule';
import { setIsInitialised } from './internals/initialisationState';
import { prepareStoppedState } from './internals/stateChannels';

/**
 * Fully stops the Octopus SDK: disconnects the current user and releases every native
 * resource the SDK holds. After this resolves, {@link isInitialised} returns `false` and
 * the SDK must be re-created with {@link initialize} (or {@link switchCommunity}) before
 * it can be used again.
 *
 * **Platform note on bridge subscriptions — this differs by platform, not just by
 * mechanism:**
 * - On iOS, this cancels the bridge's own Combine subscriptions (there is no matching
 *   native teardown to run underneath — iOS has no native `stop` primitive, so this call
 *   is a best-effort approximation: disconnect the user, then release the bridge's own SDK
 *   instance).
 * - On Android, SDK-wide collections (notification counts, community-access state and SDK
 *   events) stop emitting until the SDK is initialised again. Both platforms cancel targeted
 *   member and post observations. Start those again after creating the next session.
 *
 * Once this resolves, the cached profile is null, the groups are empty, and the user is
 * disconnected. State listeners receive the cleared values, including `false` for initialisation.
 *
 * @returns A promise that resolves when the SDK has stopped.
 * @throws An error if the call fails.
 * @see {@link initialize}
 * @see {@link switchCommunity}
 * @see {@link reset}
 */
export async function stop(): Promise<void> {
  const publishStoppedState = prepareStoppedState();
  // A new iOS instance may have started while the previous user's disconnect was pending.
  if ((await OctopusReactNativeSdk.stop()) === false) return;
  setIsInitialised(false);
  publishStoppedState();
}
