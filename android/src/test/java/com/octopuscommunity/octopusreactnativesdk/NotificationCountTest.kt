package com.octopuscommunity.octopusreactnativesdk

import com.facebook.react.bridge.Promise
import com.octopuscommunity.sdk.domain.network.OctopusResult
import java.lang.reflect.Proxy
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Test

class NotificationCountTest {
  private fun outcome(result: OctopusResult<Int, Nothing>): List<Any?> {
    val calls = mutableListOf<Any?>()
    val promise = Proxy.newProxyInstance(
      Promise::class.java.classLoader, arrayOf(Promise::class.java)
    ) { _, method, args ->
      calls.add(method.name)
      calls.add(args?.firstOrNull())
      null
    } as Promise
    runBlocking { refreshNotificationCount(promise) { result } }
    return calls
  }

  @Test
  fun `a network failure rejects the badge refresh`() {
    assertEquals(listOf("reject", "UPDATE_ERROR"), outcome(OctopusResult.Failure.NoNetwork))
  }

  @Test
  fun `a successful badge refresh resolves without a value`() {
    assertEquals(listOf("resolve", null), outcome(OctopusResult.Success(3)))
  }
}
