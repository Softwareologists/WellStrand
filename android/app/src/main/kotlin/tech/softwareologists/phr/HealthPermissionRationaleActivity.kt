package tech.softwareologists.phr

import android.app.Activity
import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Bundle

class HealthPermissionRationaleActivity : Activity() {
    private var dialog: AlertDialog? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        dialog = AlertDialog.Builder(this, R.style.HealthDialogTheme)
            .setTitle("WellStrand health permissions")
            .setMessage(
                "WellStrand copies the health data you allow into the profile you pick. " +
                    "Health Connect holds the phone owner's data, so pick the right " +
                    "profile first. Export writes back to Health Connect only the types " +
                    "you turn on. WellStrand uses menstrual data only to show the cycle day " +
                    "next to hormone and iron results.\n\n" +
                    "WellStrand's use of information received from Health Connect follows " +
                    "the Health Connect Permissions policy, including its Limited Use " +
                    "requirements. Data stays on this device unless you choose to export " +
                    "it, share it via unencrypted QR transfer, or turn on automatic " +
                    "encrypted cloud backup. You can change these permissions in Health " +
                    "Connect or turn off sync in WellStrand at any time."
            )
            .setNeutralButton("Full privacy policy") { _, _ ->
                openPrivacyPolicy()
                finish()
            }
            .setPositiveButton("Close") { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .show()
    }

    override fun onDestroy() {
        dialog?.dismiss()
        dialog = null
        super.onDestroy()
    }

    private fun openPrivacyPolicy() {
        val intent = Intent(
            Intent.ACTION_VIEW,
            Uri.parse("https://softwareologists.github.io/WellStrand/privacy.html"),
        )
        try {
            startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            // No browser installed to open external policy URL.
        }
    }
}
