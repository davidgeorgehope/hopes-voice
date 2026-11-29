package com.davidgeorgehope.hopesvoice.speech

/** Speaks text with the on-device voice. The app never calls an AI provider. */
interface Speaker {
    fun speak(text: String)
    fun stop()
}

class RecordingSpeaker : Speaker {
    val spoken: MutableList<String> = mutableListOf()

    override fun speak(text: String) {
        if (text.isNotBlank()) spoken += text
    }

    override fun stop() = Unit
}
