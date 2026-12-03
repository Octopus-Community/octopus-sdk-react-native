package com.octopuscommunity.octopusreactnativesdk

import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class RepositoryObservationsTest {
  @Test fun `a switch cancels retired repositories and rebinds only active observations`() {
    val observations = RepositoryObservations(CoroutineScope(Dispatchers.Unconfined))
    val old = MutableStateFlow(1)
    val replacement = MutableStateFlow(3)
    var repository = old
    val member = mutableListOf<Int>()
    val post = mutableListOf<Int>()
    val removed = mutableListOf<Int>()
    observations.start(null, { repository }) { member.add(it) }
    observations.start("post", { repository }) { post.add(it) }
    observations.start("removed", { repository }) { removed.add(it) }
    val first = observations.pause()
    old.value = 2
    observations.remove("removed")
    val second = observations.pause()
    val ready = MutableStateFlow(false)
    observations.resumeWhenReady(first, ready)
    assertEquals(listOf(1), member)
    repository = replacement
    observations.resumeWhenReady(second, ready)
    assertEquals(listOf(1), member)
    ready.value = true
    old.value = 4
    replacement.value = 5
    observations.clear()
    replacement.value = 6
    assertEquals(listOf(1, 3, 5), member)
    assertEquals(listOf(1, 3, 5), post)
    assertEquals(listOf(1), removed)
  }

  @Test fun `removal completes only after an in-flight delivery finishes`() {
    val observations = RepositoryObservations(CoroutineScope(Dispatchers.Default))
    val entered = CountDownLatch(1)
    val release = CountDownLatch(1)
    val events = CopyOnWriteArrayList<String>()
    observations.start(null, { MutableStateFlow(1) }) {
      entered.countDown()
      release.await(5, TimeUnit.SECONDS)
      events.add("delivered")
    }
    try {
      assertTrue(entered.await(5, TimeUnit.SECONDS))
      val remover = thread {
        observations.remove(null)
        events.add("removed")
      }
      // Wait until remove has either completed or reached the delivery lock.
      val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
      while (remover.isAlive && remover.state != Thread.State.BLOCKED && System.nanoTime() < deadline) {
        Thread.yield()
      }
      release.countDown()
      remover.join(5000)
      assertEquals(listOf("delivered", "removed"), events.toList())
    } finally {
      release.countDown()
      observations.clear()
    }
  }
}
