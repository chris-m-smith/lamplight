package com.etducky.lamplight.data

import org.junit.Assert.assertEquals
import org.junit.Test

class OptionsTest {
    @Test
    fun `a list of choices folds up once it is longer than four`() {
        assertEquals(listOf(false, false, true, true), listOf(0, 4, 5, 12).map { foldsUp(it) })
        assertEquals(4, OPEN_LIST_LIMIT)
    }

    @Test
    fun `a folded list shows only the choice in effect until it is opened`() {
        val short = listOf("a", "b", "c", "d")
        val long = short + "e"
        assertEquals(short, shownChoices(short, open = false) { it == "b" })
        assertEquals(short, shownChoices(short, open = true) { it == "b" })
        assertEquals(listOf("b"), shownChoices(long, open = false) { it == "b" })
        assertEquals(long, shownChoices(long, open = true) { it == "b" })
        assertEquals(emptyList<String>(), shownChoices(long, open = false) { false })
    }

    @Test
    fun `the button of a folded list says what pressing it does`() {
        assertEquals("Show all 12", foldLabel(open = false, choices = 12))
        assertEquals("Show fewer", foldLabel(open = true, choices = 12))
    }
}
