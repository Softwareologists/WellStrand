package tech.softwareologists.phr

internal data class HealthConnectCursor(
    val version: Int,
    val key: String,
    val kind: String,
    val token: String,
    val hasHistory: Boolean = false,
    val since: String? = null,
    val until: String? = null,
    val page: String? = null,
) {
    fun shouldExpireForHistory(grantedHistory: Boolean): Boolean =
        grantedHistory && !hasHistory

    fun toJsonMap(): Map<String, Any?> = buildMap {
        put("version", version)
        put("key", key)
        put("kind", kind)
        put("token", token)
        put("history", hasHistory)
        if (since != null) put("since", since)
        if (until != null) put("until", until)
        if (page != null) put("page", page)
    }

    companion object {
        fun fromFields(
            version: Int,
            key: String,
            kind: String,
            token: String,
            hasHistory: Boolean,
            since: String? = null,
            until: String? = null,
            page: String? = null,
        ): HealthConnectCursor = HealthConnectCursor(
            version = version,
            key = key,
            kind = kind,
            token = token,
            hasHistory = hasHistory,
            since = since,
            until = until,
            page = page,
        )
    }
}
