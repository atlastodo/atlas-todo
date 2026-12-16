package dev.atlas.atlas

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PersistableBundle
import androidx.credentials.CreatePublicKeyCredentialRequest
import androidx.credentials.CreatePublicKeyCredentialResponse
import androidx.credentials.CredentialManager
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetPublicKeyCredentialOption
import androidx.credentials.PublicKeyCredential
import androidx.credentials.exceptions.CreateCredentialCancellationException
import androidx.credentials.exceptions.CreateCredentialException
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.NoCredentialException
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * SY-P: passkeys through Android's Credential Manager on the `atlas/passkeys` channel. WebAuthn
 * JSON goes in and comes back as is, so the PRF extension the server's options ask for reaches the
 * passkey provider, and its output returns in `clientExtensionResults.prf.results` (read and
 * stripped on the Dart side). Credential Manager uses a domain's passkeys only when its
 * `/.well-known/assetlinks.json` names this app (the server's ANDROID_APP_PACKAGE and
 * ANDROID_APP_CERT_SHA256).
 */
class MainActivity : FlutterActivity() {
  private val scope = CoroutineScope(Dispatchers.Main)

  /** DT-1, AT-4: the bytes waiting for the "save to…" picker's answer, and who to tell. */
  private var pendingSave: Pair<ByteArray, MethodChannel.Result>? = null

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    // SY-A-15: a secret copied marked sensitive, so Android 13+ hides it from the copy preview and
    // keyboards that honour the flag keep it out of their clipboard history.
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "atlas/clipboard").setMethodCallHandler { call, result ->
      val text = call.arguments as? String
      if (call.method != "setSensitive" || text == null) {
        result.notImplemented()
        return@setMethodCallHandler
      }
      val clip = ClipData.newPlainText(null, text)
      clip.description.extras = PersistableBundle().apply {
        // ClipDescription.EXTRA_IS_SENSITIVE from API 33; the same key is read on older releases.
        val key = if (Build.VERSION.SDK_INT >= 33) ClipDescription.EXTRA_IS_SENSITIVE else "android.content.extra.IS_SENSITIVE"
        putBoolean(key, true)
      }
      (getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(clip)
      result.success(null)
    }
    // DT-1, AT-4: saves through Android's "save to…" picker (the Storage Access Framework), so
    // the file goes where the user picks (Downloads, a drive), with no storage permission.
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "atlas/files").setMethodCallHandler { call, result ->
      val name = call.argument<String>("name")
      val bytes: ByteArray? = when (call.method) {
        "saveText" -> call.argument<String>("text")?.toByteArray(Charsets.UTF_8)
        "saveBytes" -> call.argument<ByteArray>("bytes")
        else -> null
      }
      if (name == null || bytes == null) {
        result.notImplemented()
        return@setMethodCallHandler
      }
      if (pendingSave != null) {
        result.error("busy", "a save is already open", null)
        return@setMethodCallHandler
      }
      pendingSave = bytes to result
      val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
        addCategory(Intent.CATEGORY_OPENABLE)
        type = call.argument<String>("mime") ?: "application/octet-stream"
        putExtra(Intent.EXTRA_TITLE, name)
      }
      try {
        startActivityForResult(intent, SAVE_REQUEST)
      } catch (e: ActivityNotFoundException) {
        pendingSave = null
        result.error("unavailable", e.message ?: "no save dialog", null)
      }
    }
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "atlas/passkeys").setMethodCallHandler { call, result ->
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
        result.error("unsupported", "passkeys need Android 9", null)
        return@setMethodCallHandler
      }
      val json = call.arguments as? String
      if (json == null) {
        result.error("bad_request", "options JSON expected", null)
        return@setMethodCallHandler
      }
      val manager = CredentialManager.create(this)
      when (call.method) {
        "create" -> scope.launch {
          try {
            val response = manager.createCredential(this@MainActivity, CreatePublicKeyCredentialRequest(json))
            val out = (response as? CreatePublicKeyCredentialResponse)?.registrationResponseJson
            if (out == null) result.error("passkey", "unexpected credential type", null) else result.success(out)
          } catch (e: CreateCredentialCancellationException) {
            result.error("cancelled", "the passkey prompt was dismissed", null)
          } catch (e: CreateCredentialException) {
            result.error("passkey", "${e.type}: ${e.errorMessage ?: ""}", null)
          } catch (e: CancellationException) {
            throw e
          } catch (e: Throwable) {
            result.error("passkey", e.message ?: e.javaClass.simpleName, null)
          }
        }
        "get" -> scope.launch {
          try {
            val request = GetCredentialRequest(listOf(GetPublicKeyCredentialOption(json)))
            val credential = manager.getCredential(this@MainActivity, request).credential
            val out = (credential as? PublicKeyCredential)?.authenticationResponseJson
            if (out == null) result.error("passkey", "unexpected credential type", null) else result.success(out)
          } catch (e: GetCredentialCancellationException) {
            result.error("cancelled", "the passkey prompt was dismissed", null)
          } catch (e: NoCredentialException) {
            result.error("no_passkey", "no passkey for this account on this device", null)
          } catch (e: GetCredentialException) {
            result.error("passkey", "${e.type}: ${e.errorMessage ?: ""}", null)
          } catch (e: CancellationException) {
            throw e
          } catch (e: Throwable) {
            result.error("passkey", e.message ?: e.javaClass.simpleName, null)
          }
        }
        else -> result.notImplemented()
      }
    }
  }

  @Deprecated("FlutterActivity is no ComponentActivity, so no Activity Result API here")
  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    super.onActivityResult(requestCode, resultCode, data)
    if (requestCode != SAVE_REQUEST) return
    val (bytes, result) = pendingSave ?: return
    pendingSave = null
    val uri = data?.data
    if (resultCode != RESULT_OK || uri == null) {
      result.success(false)
      return
    }
    scope.launch {
      try {
        withContext(Dispatchers.IO) {
          val out = contentResolver.openOutputStream(uri, "wt") ?: throw java.io.IOException("no stream")
          out.use { it.write(bytes) }
        }
        result.success(true)
      } catch (e: Exception) {
        result.error("io", e.message, null)
      }
    }
  }

  override fun onDestroy() {
    pendingSave = null
    scope.cancel()
    super.onDestroy()
  }

  private companion object {
    const val SAVE_REQUEST = 0x5a7e
  }
}
