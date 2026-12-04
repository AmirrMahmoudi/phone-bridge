package com.phonebridge.gateway.data

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.database.Cursor
import android.provider.Telephony
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject

/** Reads the Android SMS provider for initial and catch-up synchronization. */
class SmsHistoryManager(private val context: Context) {
    fun getRecentMessages(limit: Int = 300): List<JSONObject> {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_SMS) != PackageManager.PERMISSION_GRANTED) {
            throw SecurityException("READ_SMS permission is not granted")
        }

        val projection = arrayOf(
            Telephony.Sms._ID,
            Telephony.Sms.ADDRESS,
            Telephony.Sms.BODY,
            Telephony.Sms.DATE,
            Telephony.Sms.TYPE,
            Telephony.Sms.READ
        )
        val result = mutableListOf<JSONObject>()
        val cursor: Cursor? = context.contentResolver.query(
            Telephony.Sms.CONTENT_URI,
            projection,
            null,
            null,
            "${Telephony.Sms.DATE} DESC"
        )

        cursor?.use { rows ->
            val idIndex = rows.getColumnIndex(Telephony.Sms._ID)
            val addressIndex = rows.getColumnIndex(Telephony.Sms.ADDRESS)
            val bodyIndex = rows.getColumnIndex(Telephony.Sms.BODY)
            val dateIndex = rows.getColumnIndex(Telephony.Sms.DATE)
            val typeIndex = rows.getColumnIndex(Telephony.Sms.TYPE)
            val readIndex = rows.getColumnIndex(Telephony.Sms.READ)
            while (rows.moveToNext() && result.size < limit) {
                val id = if (idIndex >= 0) rows.getLong(idIndex) else continue
                val address = if (addressIndex >= 0) rows.getString(addressIndex).orEmpty() else ""
                val body = if (bodyIndex >= 0) rows.getString(bodyIndex).orEmpty() else ""
                val timestamp = if (dateIndex >= 0) rows.getLong(dateIndex) else 0L
                val type = if (typeIndex >= 0) rows.getInt(typeIndex) else Telephony.Sms.MESSAGE_TYPE_INBOX
                val direction = when (type) {
                    Telephony.Sms.MESSAGE_TYPE_SENT,
                    Telephony.Sms.MESSAGE_TYPE_OUTBOX,
                    Telephony.Sms.MESSAGE_TYPE_QUEUED -> "outgoing"
                    else -> "incoming"
                }
                val status = when (type) {
                    Telephony.Sms.MESSAGE_TYPE_FAILED -> "failed"
                    Telephony.Sms.MESSAGE_TYPE_OUTBOX,
                    Telephony.Sms.MESSAGE_TYPE_QUEUED -> "pending"
                    else -> "sent"
                }
                result += JSONObject().apply {
                    put("id", id.toString())
                    put("address", address)
                    put("body", body)
                    put("timestamp", timestamp)
                    put("direction", direction)
                    put("status", status)
                    put("read", readIndex >= 0 && rows.getInt(readIndex) != 0)
                }
            }
        }
        return result
    }

    fun chunk(items: List<JSONObject>, index: Int, total: Int): String = JSONObject().apply {
        put("type", "SMS_HISTORY_CHUNK")
        put("chunkIndex", index)
        put("totalChunks", total)
        put("items", JSONArray(items))
    }.toString()
}
