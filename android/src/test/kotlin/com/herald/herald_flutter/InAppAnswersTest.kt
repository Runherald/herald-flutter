package com.herald.herald_flutter

import com.herald.sdk.InAppDisplayDecision
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class InAppAnswersTest {
    private val later = InAppDisplayDecision.LATER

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
}
