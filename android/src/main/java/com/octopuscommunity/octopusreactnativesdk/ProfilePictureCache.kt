package com.octopuscommunity.octopusreactnativesdk

import java.io.File
import java.security.MessageDigest

/** Stable URIs avoid re-uploading identical inline pictures. In-flight files stay pinned. */
internal class ProfilePictureCache(private val directory: File) {
  private val active = mutableMapOf<File, Int>()
  private val created = mutableSetOf<File>()
  private var current: File? = null
  private var revision = 0L

  @Synchronized
  fun store(data: ByteArray): File {
    check(directory.isDirectory || directory.mkdirs()) { "Cannot create profile picture cache" }
    val hash = MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
    val target = File(directory, "$hash.img")
    if (!target.isFile) {
      val staging = File.createTempFile("picture-", ".tmp", directory)
      try {
        staging.writeBytes(data)
        check(staging.renameTo(target)) { "Cannot store profile picture" }
        created += target
      } finally {
        staging.delete()
      }
    }
    active[target] = (active[target] ?: 0) + 1
    return target
  }

  /** Capture the current avatar before teardown. Invoke only after a successful transition. */
  @Synchronized
  fun cleanupAfterSession(): () -> Unit {
    val previous = revision
    return {
      synchronized(this) {
        // A connection completed during native teardown. Its own success already rotated the cache.
        if (revision == previous) finish(null, connected = true)
      }
    }
  }

  /** Rotate only after a successful connection, keeping the old avatar on failed attempts. */
  @Synchronized
  fun finish(file: File?, connected: Boolean, handedToSdk: Boolean = false) {
    // The native SDK can commit the URI before returning a failure or observing cancellation.
    if (!connected && handedToSdk && file != null) {
      created.remove(file)
      revision++
    }
    file?.let {
      val count = (active[it] ?: 1) - 1
      if (count == 0) active.remove(it) else active[it] = count
    }
    if (connected) {
      revision++
      current = file
      // Active readers finish later; mark their files for deletion even after a process restart.
      created += active.keys.filter { it != current }
      directory.listFiles()?.filter { it.extension == "img" && it != current && it !in active }
        ?.forEach { if (it.delete()) created.remove(it) }
    } else if (file != null && file in created && file != current && file !in active) {
      if (file.delete()) created.remove(file)
    }
  }

  companion object {
    // React runtimes may overlap while an old image loader finishes. Share their file pins.
    private var shared: ProfilePictureCache? = null

    @Synchronized
    fun shared(directory: File): ProfilePictureCache =
      shared?.takeIf { it.directory == directory } ?: ProfilePictureCache(directory).also { shared = it }
  }
}
