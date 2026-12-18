package com.etducky.lamplight.data

/** The longest list of choices the options panel shows in full. A longer one is folded up until it is opened. */
const val OPEN_LIST_LIMIT = 4

/** Whether a list of this many choices is folded up, so the options below it stay within reach. */
fun foldsUp(choices: Int): Boolean = choices > OPEN_LIST_LIMIT

/**
 * The choices of a list that are shown: all of them when the list is short or has been opened, and
 * otherwise only the one in effect.
 */
fun <T> shownChoices(choices: List<T>, open: Boolean, inEffect: (T) -> Boolean): List<T> =
    if (open || !foldsUp(choices.size)) choices else choices.filter(inEffect)

/** What the button that opens and closes a folded list says. */
fun foldLabel(open: Boolean, choices: Int): String = if (open) "Show fewer" else "Show all $choices"
