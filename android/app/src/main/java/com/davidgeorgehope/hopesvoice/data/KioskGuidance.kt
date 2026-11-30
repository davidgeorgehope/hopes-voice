package com.davidgeorgehope.hopesvoice.data

/**
 * Caregiver guidance for keeping the child's board on screen (Android screen pinning)
 * and for TalkBack-friendly controls: large targets and a spoken name on every control.
 */
object KioskGuidance {
    const val TITLE = "Keep the board on screen"
    const val INTRO =
        "Android can pin Hope's Voice so the child stays in the app. This uses the built-in Screen pinning setting. It does not install a special kiosk mode or change other apps."

    val STEPS: List<String> = listOf(
        "Open Android Settings, then Security (or Security and privacy).",
        "Turn on Screen pinning (sometimes called App pinning). You can ask Android to ask for a PIN when unpinning.",
        "Return to Hope's Voice. Open Overview (the square or recent-apps button) and pin this app, or use Start pinning in Settings here.",
        "To unpin, hold Back and Overview together, or follow the on-screen prompt.",
    )

    const val START_LABEL = "Start pinning"
    const val START_HELP =
        "Starts Android screen pinning if this tablet allows it. If nothing happens, turn on Screen pinning in Android Settings first, then pin Hope's Voice from Overview."

    const val TALKBACK_TITLE = "TalkBack and large buttons"
    const val TALKBACK_INTRO =
        "Every board button, message-bar control, and Settings control has a spoken name. Buttons stay large enough for a finger. Turn on TalkBack in Android Settings, then Accessibility, if the child or a caregiver uses spoken feedback."

    val ACCESSIBILITY_NOTES: List<String> = listOf(
        "The board title says Hope's Voice. Hold it to open caregiver tools.",
        "Each word and folder button speaks its name. Folders are announced as folders.",
        "Speak, Backspace, Clear, Home, Back, Keyboard, History, and Search all have spoken names.",
        "The Recents row is announced as Recents, with each recent word named.",
        "A switch-scan highlight is announced when scanning is on.",
    )

    fun descriptionForTile(isFolder: Boolean, label: String): String =
        if (isFolder) "Folder $label" else label

    fun descriptionForChip(label: String): String = "Message word $label"

    fun minimumTouchTargetDp(): Int = 48
}
