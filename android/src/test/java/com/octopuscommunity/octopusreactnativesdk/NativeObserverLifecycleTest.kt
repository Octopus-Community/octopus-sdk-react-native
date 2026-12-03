package com.octopuscommunity.octopusreactnativesdk

import com.facebook.react.bridge.BridgeReactContext
import com.facebook.react.bridge.Promise
import java.lang.reflect.Proxy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [34])
@LooperMode(LooperMode.Mode.PAUSED)
class NativeObserverLifecycleTest {
  private fun module() = OctopusReactModule(BridgeReactContext(RuntimeEnvironment.getApplication()))

  private fun promise(settled: (String, Any?) -> Unit = { _, _ -> }): Promise =
    Proxy.newProxyInstance(Promise::class.java.classLoader, arrayOf(Promise::class.java)) { _, method, args ->
      settled(method.name, args?.firstOrNull())
      null
    } as Promise

  @Test
  fun `an uninitialised module rejects both kinds of member observation`() {
    val module = module()
    try {
      val calls = mutableListOf<Pair<String, Any?>>()
      val result = promise { method, value -> calls += method to value }
      module.startObservingCommunityData("member", null, result)
      module.startObservingCommunityData(null, "member", result)
      assertEquals(List(2) { "reject" to "START_OBSERVING_COMMUNITY_DATA_ERROR" }, calls)
    } finally {
      module.invalidate()
    }
  }

  @Test
  fun `only the current runtime owns the emitter and JS registrations`() {
    val old = module()
    old.registerNavigateToClientObjectCallback(promise())
    old.registerBridgeShareTokenProvider(promise())
    val current = module()
    try {
      assertFalse(ClientObjectBridge.isNavigateCallbackRegistered)
      assertFalse(BridgeShareTokenBroker.isProviderRegistered)
      val emitter = OctopusEventEmitter.instance
      current.registerNavigateToClientObjectCallback(promise())
      current.registerBridgeShareTokenProvider(promise())
      old.unregisterNavigateToClientObjectCallback(promise())
      old.unregisterBridgeShareTokenProvider(promise())
      old.invalidate()
      assertSame(emitter, OctopusEventEmitter.instance)
      assertTrue(ClientObjectBridge.isNavigateCallbackRegistered)
      assertTrue(BridgeShareTokenBroker.isProviderRegistered)
    } finally {
      current.invalidate()
    }
    assertNull(OctopusEventEmitter.instance)
    assertFalse(ClientObjectBridge.isNavigateCallbackRegistered)
    assertFalse(BridgeShareTokenBroker.isProviderRegistered)
  }
}
