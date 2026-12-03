package io.github.puzzle4286svg.anki_gate

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import org.json.JSONArray

/** Thin wrapper around AnkiDroid's public ContentProvider API (FlashCardsContract). */
object AnkiApi {
    const val PACKAGE = "com.ichi2.anki"
    const val PERMISSION = "com.ichi2.anki.permission.READ_WRITE_DATABASE"

    private val DECKS: Uri = Uri.parse("content://com.ichi2.anki.flashcards/decks")
    private val SCHEDULE: Uri = Uri.parse("content://com.ichi2.anki.flashcards/schedule")

    data class Deck(val id: Long, val name: String, val learn: Int, val review: Int, val new: Int) {
        val due get() = learn + review + new
    }

    fun isInstalled(ctx: Context): Boolean = try {
        ctx.packageManager.getPackageInfo(PACKAGE, 0); true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    fun hasPermission(ctx: Context): Boolean =
        ctx.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED

    fun decks(ctx: Context): List<Deck> {
        val out = mutableListOf<Deck>()
        ctx.contentResolver.query(
            DECKS, arrayOf("deck_id", "deck_name", "deck_count"), null, null, null
        )?.use { c ->
            val idCol = c.getColumnIndexOrThrow("deck_id")
            val nameCol = c.getColumnIndexOrThrow("deck_name")
            val countCol = c.getColumnIndexOrThrow("deck_count")
            while (c.moveToNext()) {
                // deck_count is a JSON array: [learn, review, new]
                val counts = runCatching { JSONArray(c.getString(countCol)) }.getOrNull()
                out += Deck(
                    id = c.getLong(idCol),
                    name = c.getString(nameCol),
                    learn = counts?.optInt(0) ?: 0,
                    review = counts?.optInt(1) ?: 0,
                    new = counts?.optInt(2) ?: 0,
                )
            }
        }
        return out.sortedBy { it.name.lowercase() }
    }

    /**
     * Whether the deck has a card that can be studied right now.
     *
     * Asks the scheduler for the next card first (this excludes learning cards that are
     * due later today, which the deck counts would still include). Falls back to the deck
     * counts. If AnkiDroid can't be asked at all, answers true so the gate fails closed;
     * if the deck no longer exists, answers false so a deleted deck can't lock you out.
     */
    fun hasCardDueNow(ctx: Context, deckId: Long): Boolean {
        val decks = runCatching { decks(ctx) }.getOrNull() ?: return true
        val deck = decks.firstOrNull { it.id == deckId } ?: return false

        val fromScheduler = runCatching {
            ctx.contentResolver.query(
                SCHEDULE, null, "limit=?,deckID=?", arrayOf("1", deckId.toString()), null
            )?.use { it.count > 0 }
        }.getOrNull()
        return fromScheduler ?: (deck.due > 0)
    }

    /** Opens AnkiDroid's reviewer on the deck, replacing whatever Anki was showing. */
    fun reviewIntent(deckId: Long): Intent =
        Intent(Intent.ACTION_VIEW)
            .setClassName(PACKAGE, "$PACKAGE.IntentHandler")
            .putExtra("EXTRA_DECK_ID", deckId)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
}
