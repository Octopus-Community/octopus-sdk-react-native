package com.octopuscommunity.octopusreactnativesdk

import android.util.Log
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/** Rebuild each active flow from the new repositories when the SDK changes community. */
internal class RepositoryObservations(private val scope: CoroutineScope) {
  // Null identifies the one member observation; each post subscription has its own JS id.
  private class Observation(val collect: () -> Job) {
    var job: Job? = null
  }
  private val active = mutableMapOf<String?, Observation>()
  private var waitingForSdk: Job? = null
  private var paused = false
  private var generation = 0L

  @Synchronized
  fun <T> start(id: String?, source: () -> Flow<T>, emit: (T) -> Unit) {
    val observation = Observation {
      val flow = source() // Eager lookup can throw before the JS start promise resolves.
      scope.launch {
        try {
          flow.collect { value ->
            // RN can remove this observation on its native-modules queue during delivery.
            synchronized(this@RepositoryObservations) {
              if (isActive) emit(value)
            }
          }
        } catch (e: CancellationException) {
          throw e
        } catch (e: Exception) {
          Log.e(OctopusReactModule.NAME, "Repository observation failed", e)
        }
      }
    }
    if (!paused) observation.job = observation.collect()
    active.put(id, observation)?.job?.cancel()
  }

  @Synchronized
  fun remove(id: String?) {
    active.remove(id)?.job?.cancel()
  }

  @Synchronized
  fun pause(): Long {
    waitingForSdk?.cancel()
    waitingForSdk = null
    generation++
    paused = true
    for (observation in active.values) {
      observation.job?.cancel()
      observation.job = null
    }
    return generation
  }

  @Synchronized
  fun resumeWhenReady(change: Long, ready: StateFlow<Boolean>) {
    if (!paused || change != generation) return
    if (ready.value) {
      resume(change)
    } else {
      // With a retiring Koin graph, initialize can return before the new graph is ready.
      waitingForSdk = scope.launch {
        ready.first { it }
        resume(change)
      }
    }
  }

  @Synchronized
  private fun resume(change: Long) {
    if (!paused || change != generation) return
    paused = false
    for (observation in active.values) {
      try {
        observation.job = observation.collect()
      } catch (e: Exception) {
        Log.e(OctopusReactModule.NAME, "Could not reconnect repository observation", e)
      }
    }
  }

  @Synchronized
  fun clear() {
    pause()
    active.clear()
    paused = false
  }
}
