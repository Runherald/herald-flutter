package com.herald.herald_flutter

import com.herald.sdk.ContentCard
import com.herald.sdk.ContentCardType
import com.herald.sdk.InAppDisplayDecision
import com.herald.sdk.MediaCredit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class InAppAnswersTest {
    private val later = InAppDisplayDecision.LATER

    @Test
    fun anchorRectInLogicalPixelsBecomesWindowPixels() {
        val px = HeraldFlutterPlugin.pixels(12.0, 340.5, 96.0, 44.0, 2.75f)
        assertEquals(listOf(33, 936, 264, 121), px.toList())
    }

    @Test
    fun anchorProxySitsAtTheFlutterViewOffsetFromTheLeftEvenInRtl() {
        // A Flutter view 63 px below the window's top and 0 px from its left.
        val p = AnchorProxies.params(intArrayOf(33, 936, 264, 121), 0, 63)
        assertEquals(android.view.Gravity.TOP or android.view.Gravity.LEFT, p.gravity)
        assertEquals(33, p.leftMargin)
        assertEquals(999, p.topMargin)
    }

    @Test
    fun firstOfferAsksOnceAndWaits() {
        val a = InAppAnswers()
        assertEquals(later to true, a.offer("m"))
        assertEquals(later to false, a.offer("m")) // still deciding: no second prompt
    }

    @Test
    fun displayAnswerIsUsedOnceThenAsksAgain() {
        val a = InAppAnswers()
        a.offer("m")
        assertTrue(a.reply("m", "display"))
        assertEquals(InAppDisplayDecision.DISPLAY to false, a.offer("m"))
        assertEquals(later to true, a.offer("m"))
    }

    @Test
    fun discardIsStoredAndLaterIsNot() {
        val a = InAppAnswers()
        a.offer("m")
        assertTrue(a.reply("m", "discard"))
        assertEquals(InAppDisplayDecision.DISCARD to false, a.offer("m"))
        a.offer("n")
        assertFalse(a.reply("n", "later"))
        assertEquals(later to true, a.offer("n"))
    }

    @Test
    fun unknownOrMissingReplyDisplays() {
        val a = InAppAnswers()
        a.offer("m")
        assertTrue(a.reply("m", null))
        assertEquals(InAppDisplayDecision.DISPLAY to false, a.offer("m"))
    }

    @Test
    fun wholeNumbersInExtrasBecomeLongs() {
        assertEquals(
            mapOf("n" to 3L, "f" to 1.5, "i" to 2, "l" to listOf(4L), "o" to mapOf("x" to 0L), "s" to "a"),
            HeraldFlutterPlugin.plain(mapOf("n" to 3.0, "f" to 1.5, "i" to 2, "l" to listOf(4.0), "o" to mapOf("x" to 0.0), "s" to "a")),
        )
    }

    // Audit K2-02: 45 s used to floor to 0 minutes, which starts a new session on every call.
    @Test
    fun sessionTimeoutSecondsRoundUpToMinutes() {
        val o = HeraldFlutterPlugin.options(mapOf("foregroundSessionTimeout" to 45, "backgroundSessionTimeout" to 120))
        assertEquals(1L, o.foregroundSessionTimeoutMinutes)
        assertEquals(2L, o.backgroundSessionTimeoutMinutes)
    }

    // Audit K2-01: the card map carries the video poster and the media credit.
    @Test
    fun cardMapCarriesPosterAndCredit() {
        val card = ContentCard(
            id = "c1", type = ContentCardType.CLASSIC, title = null, body = null, imageUrl = null, cta = null, url = null,
            extras = emptyMap(), pinned = false, dismissible = true, categories = emptyList(), createdAt = 1L,
            expiresAt = null, viewed = false, clicked = false, dismissed = false, decisionId = null,
            videoUrl = "https://v", videoPosterUrl = "https://p", credit = MediaCredit("Ana", null, "https://s"),
        )
        val m = HeraldFlutterPlugin.cardMap(card)
        assertEquals("https://p", m["videoPosterUrl"])
        assertEquals(mapOf("name" to "Ana", "profileUrl" to null, "sourceUrl" to "https://s"), m["credit"])
        assertEquals(null, HeraldFlutterPlugin.cardMap(card.copy(credit = null))["credit"])
    }
}
