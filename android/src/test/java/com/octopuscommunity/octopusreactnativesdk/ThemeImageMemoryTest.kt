package com.octopuscommunity.octopusreactnativesdk

import android.content.Context
import android.graphics.Bitmap
import java.io.ByteArrayOutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.SocketException
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(manifest = Config.NONE, sdk = [34], qualifiers = "w1024dp-mdpi")
class ThemeImageMemoryTest {
  private val context: Context get() = RuntimeEnvironment.getApplication()
  private val requests = AtomicInteger()
  private val server = ServerSocket(0, 10, InetAddress.getByName("127.0.0.1"))
  private val baseUrl get() = "http://127.0.0.1:${server.localPort}"

  @Before fun startServer() {
    val image = Bitmap.createBitmap(2048, 128, Bitmap.Config.ARGB_8888)
    val png = ByteArrayOutputStream().use {
      check(image.compress(Bitmap.CompressFormat.PNG, 100, it))
      it.toByteArray()
    }
    thread(isDaemon = true) {
      while (!server.isClosed) {
        val socket = try {
          server.accept()
        } catch (e: SocketException) {
          if (server.isClosed) return@thread else throw e
        }
        socket.use {
          val request = it.getInputStream().bufferedReader()
          while (!request.readLine().isNullOrEmpty()) Unit
          requests.incrementAndGet()
          val output = it.getOutputStream()
          output.write("HTTP/1.1 200 OK\r\nContent-Length: ${png.size}\r\nConnection: close\r\n\r\n".toByteArray())
          output.write(png)
        }
      }
    }
  }

  @After fun stopServer() = server.close()

  @Test fun `the same remote image decodes to distinct icon and logo sizes`() = runBlocking {
    val icon = requireNotNull(loadImageFromUri(baseUrl, context, isLogo = false))
    val logo = requireNotNull(loadImageFromUri(baseUrl, context, isLogo = true))
    assertEquals(64f, icon.intrinsicSize.width, 0f)
    assertTrue(logo.intrinsicSize.width > icon.intrinsicSize.width)
    assertTrue(logo.intrinsicSize.width < 2048)
  }

  @Test fun `older URLs leave the bitmap cache as new themes load`() = runBlocking {
    suspend fun load(index: Int) =
      requireNotNull(loadImageFromUri("$baseUrl/$index", context, isLogo = true))

    load(0)
    load(0)
    assertEquals(1, requests.get())
    for (index in 1..40) load(index)
    load(0)
    assertEquals(42, requests.get())
  }
}
