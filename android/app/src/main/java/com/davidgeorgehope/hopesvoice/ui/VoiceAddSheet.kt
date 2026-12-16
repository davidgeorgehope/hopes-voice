package com.davidgeorgehope.hopesvoice.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import com.davidgeorgehope.hopesvoice.board.BoardUiState
import java.util.Locale
import com.davidgeorgehope.hopesvoice.ui.theme.Ink

@Composable
fun VoiceConfirmSheet(
    state: BoardUiState,
    onWordChange: (String) -> Unit,
    onAdd: () -> Unit,
    onClose: () -> Unit,
) {
    OverlaySheet(tag = "voiceConfirmSheet", onClose = onClose) {
        Text("Add a word", fontWeight = FontWeight.Bold, fontSize = 20.sp, color = sheetInk)
        Text(
            "Check the word, change it if you need to, then add it to this board.",
            color = sheetInk.copy(alpha = 0.7f),
            modifier = Modifier.padding(top = 4.dp, bottom = 12.dp),
        )
        OutlinedTextField(
            colors = sheetTextFieldColors(),
            value = state.voiceConfirmWord,
            onValueChange = onWordChange,
            modifier = Modifier.fillMaxWidth().testTag("voiceConfirmField"),
            singleLine = true,
            label = { Text("Word") },
        )
        Row(
            modifier = Modifier.fillMaxWidth().padding(top = 12.dp),
            horizontalArrangement = Arrangement.End,
        ) {
            TextButton(onClick = onClose, modifier = Modifier.testTag("cancelVoiceAddButton")) {
                Text("Cancel", fontWeight = FontWeight.SemiBold, color = sheetInk)
            }
            Button(
                onClick = onAdd,
                modifier = Modifier.heightIn(min = 48.dp).testTag("confirmVoiceAddButton"),
            ) {
                Text("Add")
            }
        }
    }
}

@Composable
fun VoiceMicButton(
    listening: Boolean,
    onStart: () -> Unit,
    onTranscript: (String) -> Unit,
    onEnded: () -> Unit,
    onError: (String) -> Unit,
) {
    val context = LocalContext.current
    var recognizer by remember { mutableStateOf<SpeechRecognizer?>(null) }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) startListening(context, recognizerSetter = { recognizer = it }, onStart, onTranscript, onEnded, onError)
        else onError("Microphone permission is needed to add a word by voice.")
    }

    DisposableEffect(Unit) {
        onDispose {
            recognizer?.cancel()
            recognizer?.destroy()
            recognizer = null
        }
    }

    TextButton(
        onClick = {
            if (listening) {
                recognizer?.cancel()
                onEnded()
                return@TextButton
            }
            val granted = ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
            if (granted) startListening(context, recognizerSetter = { recognizer = it }, onStart, onTranscript, onEnded, onError)
            else permission.launch(Manifest.permission.RECORD_AUDIO)
        },
        modifier = Modifier
            .heightIn(min = 48.dp)
            .testTag("voiceAddButton")
            .semantics { contentDescription = if (listening) "Stop listening" else "Add a word by voice" },
    ) {
        Text(if (listening) "Listening…" else "Mic", fontWeight = FontWeight.SemiBold, color = sheetInk)
    }
}

private fun startListening(
    context: android.content.Context,
    recognizerSetter: (SpeechRecognizer?) -> Unit,
    onStart: () -> Unit,
    onTranscript: (String) -> Unit,
    onEnded: () -> Unit,
    onError: (String) -> Unit,
) {
    if (!SpeechRecognizer.isRecognitionAvailable(context)) {
        onError("Voice input is not available on this device.")
        return
    }
    val recognizer = SpeechRecognizer.createSpeechRecognizer(context)
    recognizerSetter(recognizer)
    recognizer.setRecognitionListener(object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) = Unit
        override fun onBeginningOfSpeech() = Unit
        override fun onRmsChanged(rmsdB: Float) = Unit
        override fun onBufferReceived(buffer: ByteArray?) = Unit
        override fun onEndOfSpeech() = Unit
        override fun onError(error: Int) {
            recognizer.destroy()
            recognizerSetter(null)
            if (error == SpeechRecognizer.ERROR_CLIENT || error == SpeechRecognizer.ERROR_NO_MATCH) {
                onError("I didn't catch a word. Try again.")
            } else {
                onError("Voice input could not start. You can type the word instead.")
            }
        }
        override fun onResults(results: Bundle?) {
            val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()
            recognizer.destroy()
            recognizerSetter(null)
            if (text.isBlank()) onError("I didn't catch a word. Try again.")
            else onTranscript(text)
        }
        override fun onPartialResults(partialResults: Bundle?) = Unit
        override fun onEvent(eventType: Int, params: Bundle?) = Unit
    })
    val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.US.toLanguageTag())
        putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
    }
    onStart()
    recognizer.startListening(intent)
}
