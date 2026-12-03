import Foundation

extension CardStore {
    /// With a Kokoro voice selected, renders the words on screen into the audio cache in the
    /// background (low priority), so the first tap on each is already instant.
    func prerenderNeuralVoice() {
        let voice = settings.voice
        guard KokoroRuntime.isSelected(voice) else { return }
        KokoroRuntime.warmUp()
        var texts: [String] = []
        let shown = currentItems.compactMap { item -> Card? in
            if case .word(let card) = item { return card }
            return nil
        }
        for card in shown + coreCards {
            texts.append(SpeechPlayer.customSpeech(for: card, spokenText: speakText(for: card)) ?? card.word)
        }
        KokoroRuntime.prerender(texts, voice: voice)
    }
}
