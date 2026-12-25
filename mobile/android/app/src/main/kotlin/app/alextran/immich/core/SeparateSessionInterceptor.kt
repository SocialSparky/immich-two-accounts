package app.alextran.immich.core

import okhttp3.Interceptor
import okhttp3.Response

/** Marks a request that authenticates as another account than the one signed in to the app. */
const val SEPARATE_SESSION_HEADER = "x-immich-app-separate-session"

/**
 * Keeps requests made for another account apart from the main session.
 *
 * The cookie jar is shared by the whole app and holds the session of the signed-in user. Requests carrying
 * [SEPARATE_SESSION_HEADER] never send those auth cookies, and auth cookies the server sets in return never reach
 * the jar, where they would replace the main session. Other cookies, e.g. from a reverse proxy, are left alone.
 *
 * Must be added as a network interceptor, as those run between the cookie jar and the network.
 */
class SeparateSessionInterceptor(private val authCookieNames: Set<String>) : Interceptor {
  override fun intercept(chain: Interceptor.Chain): Response {
    val request = chain.request()
    if (request.header(SEPARATE_SESSION_HEADER) == null) {
      return chain.proceed(request)
    }

    val requestBuilder = request.newBuilder().removeHeader(SEPARATE_SESSION_HEADER).removeHeader("Cookie")
    val cookies = request.headers("Cookie").flatMap { it.split(";") }.map { it.trim() }
      .filter { it.isNotEmpty() && !isAuthCookie(it) }
    if (cookies.isNotEmpty()) {
      requestBuilder.header("Cookie", cookies.joinToString("; "))
    }

    val response = chain.proceed(requestBuilder.build())
    val responseBuilder = response.newBuilder().removeHeader("Set-Cookie")
    response.headers("Set-Cookie").filterNot(::isAuthCookie).forEach { responseBuilder.addHeader("Set-Cookie", it) }
    return responseBuilder.build()
  }

  private fun isAuthCookie(cookie: String) = cookie.substringBefore('=').trim() in authCookieNames
}
