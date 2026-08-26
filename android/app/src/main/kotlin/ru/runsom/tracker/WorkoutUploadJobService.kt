package ru.runsom.tracker

import android.app.job.JobParameters
import android.app.job.JobService
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import java.net.URL
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import javax.net.ssl.SSLException

class WorkoutUploadJobService : JobService() {
    override fun onStartJob(params: JobParameters?): Boolean {
        Thread {
            val shouldRetry = RunsomApiSynchronizer.sync(this)
            jobFinished(params, shouldRetry)
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean = true
}

object RunsomApiSynchronizer {
    @Synchronized
    fun disconnect(context: android.content.Context) {
        val root = SecureStorage.load(context)?.let {
            try { JSONObject(it) } catch (_: Exception) { null }
        } ?: return
        val settings = root.optJSONObject("settings") ?: JSONObject().also {
            root.put("settings", it)
        }
        settings.put("api_token", "")
        settings.put("is_authorized", false)

        // A different server must never receive records created for the old
        // connection. Keep only activities whose entire server flow is done.
        val current = root.optJSONArray("activities") ?: org.json.JSONArray()
        val completed = org.json.JSONArray()
        for (index in 0 until current.length()) {
            val activity = current.optJSONObject(index) ?: continue
            if (activity.optString("delivery_status") == "complete") {
                completed.put(activity)
            }
        }
        root.put("activities", completed)
        root.remove("history_cache")
        root.remove("wallet_cache")
        SecureStorage.save(context, root.toString())
    }

    fun fetchWalletBalance(context: android.content.Context): Map<String, Any?> =
        authenticatedGet(context, "wallet")

    fun fetchActivityHistory(
        context: android.content.Context,
        page: Int,
        pageSize: Int,
    ): Map<String, Any?> {
        if (page < 1 || pageSize !in 1..100) {
            return mapOf(
                "httpStatus" to 400,
                "networkFailure" to false,
                "errorCode" to "invalid_request",
                "errorMessage" to "Invalid pagination parameters",
            )
        }
        return authenticatedGet(
            context,
            "activities?page=$page&page_size=$pageSize",
        )
    }

    fun fetchActivityDetail(
        context: android.content.Context,
        id: String,
    ): Map<String, Any?> {
        if (!id.matches(Regex("^[0-9a-fA-F-]{36}$"))) {
            return mapOf(
                "httpStatus" to 400,
                "networkFailure" to false,
                "errorCode" to "invalid_request",
                "errorMessage" to "Invalid activity ID",
            )
        }
        return authenticatedGet(context, "activities/$id")
    }

    @Synchronized
    private fun authenticatedGet(
        context: android.content.Context,
        path: String,
    ): Map<String, Any?> {
        val root = SecureStorage.load(context)?.let {
            try { JSONObject(it) } catch (_: Exception) { null }
        }
        val settings = root?.optJSONObject("settings")
        val baseUrl = settings?.optString("server_url")?.trim()?.trimEnd('/').orEmpty()
        val token = settings?.optString("api_token")?.trim().orEmpty()
        if (root == null || settings == null || baseUrl.isBlank() || token.isBlank()) {
            return mapOf(
                "httpStatus" to 401,
                "networkFailure" to false,
                "errorCode" to "unauthorized",
                "errorMessage" to "Runsom connection is not configured",
            )
        }

        val result = request(
            method = "GET",
            url = apiUrl(baseUrl, path),
            body = null,
            token = token,
        )
        if (result.code == 401) {
            settings.put("is_authorized", false)
            SecureStorage.save(context, root.toString())
        }
        return mapOf(
            "httpStatus" to result.code.takeIf { it > 0 },
            "body" to result.json?.toString(),
            "networkFailure" to result.networkFailure,
            "errorCode" to result.errorCode,
            "errorMessage" to result.errorMessage,
        )
    }

    fun checkConnection(baseUrl: String, token: String): Map<String, Any?> {
        val result = request(
            method = "GET",
            url = apiUrl(baseUrl.trim().trimEnd('/'), "auth/check"),
            body = null,
            token = token.trim(),
        )
        val status = when {
            result.code in 200..299 -> "success"
            result.code == 401 -> "unauthorized"
            result.code == 404 -> "incompatible"
            result.networkFailure || result.code in setOf(502, 503, 504) -> "unavailable"
            else -> "serverError"
        }
        return mapOf(
            "status" to status,
            "httpStatus" to result.code.takeIf { it > 0 },
            "technicalMessage" to result.errorMessage,
        )
    }

    @Synchronized
    fun retryActivity(context: android.content.Context, id: String) {
        val root = SecureStorage.load(context)?.let {
            try { JSONObject(it) } catch (_: Exception) { null }
        } ?: return
        val activities = root.optJSONArray("activities") ?: return
        for (index in 0 until activities.length()) {
            val activity = activities.optJSONObject(index) ?: continue
            if (activity.optString("id") != id) continue
            activity.put("delivery_status", "pending")
            activity.put("last_delivery_error", JSONObject.NULL)
            activity.put("last_error_message", JSONObject.NULL)
            SecureStorage.save(context, root.toString())
            return
        }
    }

    @Synchronized
    fun saveFromFlutter(context: android.content.Context, incomingRaw: String) {
        val incoming = try {
            JSONObject(incomingRaw)
        } catch (_: Exception) {
            SecureStorage.save(context, incomingRaw)
            return
        }
        val existing = try {
            SecureStorage.load(context)?.let(::JSONObject)
        } catch (_: Exception) {
            null
        }
        if (incoming.optInt("schema_version", 0) < 2 ||
            existing == null || existing.optInt("schema_version", 0) < 2
        ) {
            SecureStorage.save(context, incoming.toString())
            return
        }

        // Local activity fields are immutable. Preserve any newer delivery,
        // decision and payout state written by a concurrent background job,
        // while accepting newly completed activities and current settings.
        val existingActivities = existing.optJSONArray("activities") ?: org.json.JSONArray()
        val existingById = mutableMapOf<String, JSONObject>()
        for (index in 0 until existingActivities.length()) {
            existingActivities.optJSONObject(index)?.let { item ->
                existingById[item.optString("id")] = item
            }
        }
        val incomingActivities = incoming.optJSONArray("activities") ?: org.json.JSONArray()
        val merged = org.json.JSONArray()
        for (index in 0 until incomingActivities.length()) {
            val item = incomingActivities.optJSONObject(index) ?: continue
            merged.put(existingById.remove(item.optString("id")) ?: item)
        }
        existingById.values.forEach(merged::put)
        incoming.put("activities", merged)
        SecureStorage.save(context, incoming.toString())
    }

    @Synchronized
    fun sync(context: android.content.Context): Boolean {
        val raw = SecureStorage.load(context) ?: return false
        val root = try {
            JSONObject(raw)
        } catch (_: Exception) {
            return false
        }
        if (root.optInt("schema_version", 0) < 2) return false
        val settings = root.optJSONObject("settings") ?: return false
        if (!settings.optBoolean("is_authorized", false)) return false
        val baseUrl = settings.optString("server_url").trim().trimEnd('/')
        val token = settings.optString("api_token").trim()
        if (baseUrl.isBlank() || token.isBlank()) return false

        val activities = root.optJSONArray("activities") ?: return false
        var shouldRetry = false
        for (index in 0 until activities.length()) {
            val activity = activities.optJSONObject(index) ?: continue
            val delivery = activity.optString("delivery_status", "pending")
            if (delivery == "complete" || delivery == "failedPermanently") continue

            if (delivery == "pending" || delivery == "sending") {
                activity.put("delivery_status", "sending")
                activity.put("last_delivery_attempt_at", now())
                activity.put("last_delivery_error", JSONObject.NULL)
                SecureStorage.save(context, root.toString())

                val postUrl = apiUrl(baseUrl, "activities")
                val post = request(
                    method = "POST",
                    url = postUrl,
                    body = activityPayload(activity),
                    token = token,
                )
                recordDiagnostic(activity, "POST", postUrl, post)
                when {
                    post.code == 202 -> {
                        activity.put("delivery_status", "delivered")
                        activity.put("server_status", post.json?.optString("status", "processing") ?: "processing")
                        activity.put("received_at", nullable(post.json?.optString("received_at")))
                    }
                    post.code == 409 && post.errorCode == "duplicate_activity" -> {
                        activity.put("delivery_status", "delivered")
                    }
                    post.code == 400 || post.code == 422 -> {
                        activity.put("delivery_status", "failedPermanently")
                        activity.put("last_delivery_error", post.errorCode ?: "invalid_request")
                        SecureStorage.save(context, root.toString())
                        continue
                    }
                    post.code == 401 -> {
                        settings.put("is_authorized", false)
                        activity.put("delivery_status", "pending")
                        activity.put("last_delivery_error", "unauthorized")
                        SecureStorage.save(context, root.toString())
                        continue
                    }
                    post.isRetryable -> {
                        activity.put("delivery_status", "pending")
                        activity.put("last_delivery_error", post.errorCode ?: "network_error")
                        shouldRetry = true
                        SecureStorage.save(context, root.toString())
                        continue
                    }
                    else -> {
                        activity.put("delivery_status", "failedPermanently")
                        activity.put("last_delivery_error", post.errorCode ?: "http_${post.code}")
                        SecureStorage.save(context, root.toString())
                        continue
                    }
                }
                SecureStorage.save(context, root.toString())
            }

            val getUrl = apiUrl(baseUrl, "activities/${activity.optString("id")}")
            val get = request(
                method = "GET",
                url = getUrl,
                body = null,
                token = token,
            )
            recordDiagnostic(activity, "GET", getUrl, get)
            when {
                get.code in 200..299 && get.json != null -> {
                    applyServerState(activity, get.json)
                    activity.put("last_delivery_error", JSONObject.NULL)
                }
                get.code == 401 -> {
                    settings.put("is_authorized", false)
                    activity.put("last_delivery_error", "unauthorized")
                }
                get.code == 404 -> {
                    activity.put("last_delivery_error", "not_found_after_delivery")
                    shouldRetry = true
                }
                get.isRetryable -> {
                    activity.put("last_delivery_error", get.errorCode ?: "network_error")
                    shouldRetry = true
                }
                else -> {
                    activity.put("last_delivery_error", get.errorCode ?: "http_${get.code}")
                }
            }
            SecureStorage.save(context, root.toString())
        }
        return shouldRetry
    }

    private fun activityPayload(activity: JSONObject): JSONObject = JSONObject().apply {
        put("id", activity.getString("id"))
        put("started_at", apiTimestamp(activity.getString("started_at")))
        put("finished_at", apiTimestamp(activity.getString("finished_at")))
        put("active_duration_seconds", activity.optInt("active_duration_seconds"))
        put("total_duration_seconds", activity.optInt("total_duration_seconds"))
        put("steps", activity.optInt("steps", 0))
        val normalizedPauses = org.json.JSONArray()
        val pauses = activity.optJSONArray("pauses") ?: org.json.JSONArray()
        for (index in 0 until pauses.length()) {
            val pause = pauses.optJSONObject(index) ?: continue
            normalizedPauses.put(JSONObject().apply {
                put("started_at", apiTimestamp(pause.getString("started_at")))
                put("finished_at", apiTimestamp(pause.getString("finished_at")))
            })
        }
        put("pauses", normalizedPauses)
        put("device_timezone", activity.optString("device_timezone", "UTC"))
        put("schema_version", 1)
    }

    private fun apiTimestamp(raw: String): String = try {
        OffsetDateTime.parse(raw).toString()
    } catch (_: Exception) {
        LocalDateTime.parse(raw).atZone(ZoneId.systemDefault()).toOffsetDateTime().toString()
    }

    private fun applyServerState(activity: JSONObject, server: JSONObject) {
        val serverStatus = server.optString("status", "unknown")
        activity.put("server_status", serverStatus)
        activity.put("server_active_duration_seconds", nullable(server.opt("server_active_duration_seconds")))
        activity.put("decision", nullable(server.opt("decision")))
        activity.put("received_at", nullable(server.opt("received_at")))
        activity.put("last_synced_at", now())

        val payout = server.optJSONObject("payout")
        if (payout == null) {
            activity.put("payout_status", "unknown")
            activity.put("payout_amount_kopecks", JSONObject.NULL)
            activity.put("credited_amount_kopecks", JSONObject.NULL)
            activity.put("payout_failure_reason", JSONObject.NULL)
        } else {
            activity.put(
                "payout_status",
                when (payout.optString("status", "unknown")) {
                    "not_paid" -> "notPaid"
                    "pending", "prepared", "processing", "succeeded" -> payout.getString("status")
                    else -> "unknown"
                },
            )
            activity.put("payout_amount_kopecks", nullable(payout.opt("amount_kopecks")))
            activity.put("credited_amount_kopecks", nullable(payout.opt("credited_amount_kopecks")))
            activity.put("payout_failure_reason", nullable(payout.opt("failure_reason")))
        }

        val payoutStatus = activity.optString("payout_status", "unknown")
        val terminal = serverStatus == "rejected" ||
            serverStatus == "simulated" ||
            (serverStatus == "accepted" && (payoutStatus == "succeeded" || payoutStatus == "notPaid"))
        activity.put("delivery_status", if (terminal) "complete" else "syncing")
    }

    private fun apiUrl(baseUrl: String, path: String): String {
        val clean = baseUrl.trimEnd('/')
        return if (clean.endsWith("/api/v1")) "$clean/$path" else "$clean/api/v1/$path"
    }

    private fun recordDiagnostic(
        activity: JSONObject,
        method: String,
        url: String,
        result: HttpResult,
    ) {
        activity.put("last_request_method", method)
        activity.put("last_request_url", url)
        activity.put("last_http_status", if (result.code > 0) result.code else JSONObject.NULL)
        activity.put("last_error_message", nullable(result.errorMessage))
    }

    private fun request(method: String, url: String, body: JSONObject?, token: String): HttpResult {
        var connection: HttpURLConnection? = null
        return try {
            connection = URL(url).openConnection() as HttpURLConnection
            connection.requestMethod = method
            connection.connectTimeout = 15_000
            connection.readTimeout = 20_000
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.setRequestProperty("Accept", "application/json")
            connection.setRequestProperty("Content-Type", "application/json")
            if (body != null) {
                connection.doOutput = true
                connection.outputStream.use {
                    it.write(body.toString().toByteArray(Charsets.UTF_8))
                }
            }
            val code = connection.responseCode
            val stream = if (code in 200..399) connection.inputStream else connection.errorStream
            val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            val json = if (text.isBlank()) null else try {
                JSONObject(text)
            } catch (_: Exception) {
                null
            }
            val serverMessage = json?.optJSONObject("error")
                ?.optString("message")
                ?.takeIf { it.isNotBlank() }
                ?: text.takeIf { it.isNotBlank() && json == null }?.take(500)
            HttpResult(
                code = code,
                json = json,
                networkFailure = false,
                errorMessage = serverMessage,
            )
        } catch (exception: Exception) {
            val kind = when (exception) {
                is UnknownHostException -> "DNS"
                is SocketTimeoutException -> "Timeout"
                is SSLException -> "TLS"
                else -> exception.javaClass.simpleName
            }
            val detail = exception.message?.take(400)?.takeIf { it.isNotBlank() }
            HttpResult(
                code = 0,
                json = null,
                networkFailure = true,
                errorMessage = if (detail == null) kind else "$kind: $detail",
                networkErrorCode = when (exception) {
                    is UnknownHostException -> "dns_error"
                    is SocketTimeoutException -> "timeout"
                    is SSLException -> "tls_error"
                    else -> "network_error"
                },
            )
        } finally {
            connection?.disconnect()
        }
    }

    private fun nullable(value: Any?): Any =
        if (value == null || value == JSONObject.NULL || value == "") JSONObject.NULL else value

    private fun now(): String = OffsetDateTime.now().toString()

    private data class HttpResult(
        val code: Int,
        val json: JSONObject?,
        val networkFailure: Boolean,
        val errorMessage: String? = null,
        val networkErrorCode: String? = null,
    ) {
        val errorCode: String?
            get() = networkErrorCode
                ?: json?.optJSONObject("error")?.optString("code")?.takeIf { it.isNotBlank() }

        val isRetryable: Boolean
            get() = networkFailure || code == 408 || code == 429 || code in setOf(500, 502, 503, 504)
    }
}
