package com.davidgeorgehope.hopesvoice.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.davidgeorgehope.hopesvoice.board.BoardUiState
import com.davidgeorgehope.hopesvoice.board.ProfileRow
import com.davidgeorgehope.hopesvoice.caregiver.CaregiverPIN
import com.davidgeorgehope.hopesvoice.ui.theme.ClearRed
import com.davidgeorgehope.hopesvoice.ui.theme.Ink
import com.davidgeorgehope.hopesvoice.ui.theme.Outline
import com.davidgeorgehope.hopesvoice.ui.theme.Paper
import com.davidgeorgehope.hopesvoice.ui.theme.SpeakGreen
import com.davidgeorgehope.hopesvoice.ui.theme.Tile

@Composable
fun CaregiverToolbar(
    state: BoardUiState,
    onOpenProfiles: () -> Unit,
    onStartSetPIN: () -> Unit,
    onClearPIN: () -> Unit,
    onLock: () -> Unit,
    onToggleEditing: () -> Unit = {},
    onOpenHistory: () -> Unit = {},
    onOpenSettings: () -> Unit = {},
    onOpenSearch: () -> Unit = {},
    onOpenKeyboard: () -> Unit = {},
    onOpenHelp: () -> Unit = {},
    onStartVoiceAdd: () -> Unit = {},
    onVoiceTranscript: (String) -> Unit = {},
    onVoiceListenEnded: () -> Unit = {},
    onVoiceError: (String) -> Unit = {},
) {
    if (!state.isCaregiver) return
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(bottom = 6.dp)
            .testTag("caregiverBar"),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = state.activeProfileName,
                fontWeight = FontWeight.SemiBold,
                color = Ink,
                fontSize = 16.sp,
                modifier = Modifier
                    .weight(1f)
                    .testTag("activeProfileName"),
            )
            CaregiverTextButton("Lock", "lockButton", onLock)
        }
        // Scrolls sideways so Settings, Profiles and PIN stay reachable on a phone.
        Row(
            modifier = Modifier.horizontalScroll(rememberScrollState()),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            CaregiverTextButton(if (state.isEditing) "Done editing" else "Edit", "editButton", onToggleEditing)
            CaregiverTextButton("History", "historyButton", onOpenHistory)
            CaregiverTextButton("Search", "searchButton", onOpenSearch)
            CaregiverTextButton("Keyboard", "keyboardButton", onOpenKeyboard)
            VoiceMicButton(
                listening = state.voiceListening,
                onStart = onStartVoiceAdd,
                onTranscript = onVoiceTranscript,
                onEnded = onVoiceListenEnded,
                onError = onVoiceError,
            )
            CaregiverTextButton("Help", "helpButton", onOpenHelp)
            CaregiverTextButton("Settings", "settingsButton", onOpenSettings)
            CaregiverTextButton("Profiles", "profilesButton", onOpenProfiles)
            if (state.hasPIN) {
                CaregiverTextButton("Clear PIN", "clearPinButton", onClearPIN)
            } else {
                CaregiverTextButton("Set PIN", "setPinButton", onStartSetPIN)
            }
        }
    }
}

@Composable
private fun CaregiverTextButton(label: String, tag: String, onClick: () -> Unit) {
    TextButton(
        onClick = onClick,
        modifier = Modifier
            .heightIn(min = 48.dp)
            .testTag(tag)
            .semantics { contentDescription = label },
    ) {
        Text(label, fontWeight = FontWeight.SemiBold, color = Ink)
    }
}

@Composable
fun PinPadOverlay(
    title: String,
    message: String?,
    confirmTwice: Boolean = false,
    onSubmit: (String) -> Unit,
    onCancel: () -> Unit,
) {
    var digits by remember { mutableStateOf("") }
    var confirm by remember { mutableStateOf<String?>(null) }
    var localMessage by remember { mutableStateOf<String?>(null) }
    val prompt = localMessage ?: message ?: title
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Ink.copy(alpha = 0.45f))
            .clickable(onClick = onCancel)
            .testTag("pinPadScrim"),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = 360.dp)
                .fillMaxWidth(0.92f)
                .clip(RoundedCornerShape(16.dp))
                .background(sheetBackground)
                .border(2.dp, sheetOutline, RoundedCornerShape(16.dp))
                .clickable(enabled = false, onClick = {})
                .padding(16.dp)
                .testTag("pinPad"),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                text = title,
                fontWeight = FontWeight.Bold,
                fontSize = 20.sp,
                color = sheetInk,
                textAlign = TextAlign.Center,
            )
            Text(
                text = prompt,
                color = sheetInk.copy(alpha = 0.75f),
                fontSize = 16.sp,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .padding(top = 8.dp, bottom = 12.dp)
                    .testTag("pinMessage"),
            )
            Row(
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.padding(bottom = 12.dp).semantics {
                    contentDescription = "${digits.length} of ${CaregiverPIN.LENGTH} digits entered"
                },
            ) {
                repeat(CaregiverPIN.LENGTH) { index ->
                    val filled = index < digits.length
                    Box(
                        modifier = Modifier
                            .height(18.dp)
                            .padding(horizontal = 2.dp)
                            .clip(RoundedCornerShape(9.dp))
                            .background(if (filled) sheetInk else Tile)
                            .border(2.dp, sheetOutline, RoundedCornerShape(9.dp))
                            .padding(9.dp),
                    )
                }
            }
            listOf(
                listOf("1", "2", "3"),
                listOf("4", "5", "6"),
                listOf("7", "8", "9"),
                listOf("Clear", "0", "⌫"),
            ).forEach { row ->
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    row.forEach { key ->
                        Button(
                            onClick = {
                                when (key) {
                                    "Clear" -> digits = ""
                                    "⌫" -> if (digits.isNotEmpty()) digits = digits.dropLast(1)
                                    else -> {
                                        if (digits.length < CaregiverPIN.LENGTH) {
                                            val next = digits + key
                                            digits = next
                                            if (next.length == CaregiverPIN.LENGTH) {
                                                if (confirmTwice) {
                                                    if (confirm == null) {
                                                        confirm = next
                                                        digits = ""
                                                        localMessage = "Enter the same PIN again."
                                                    } else if (confirm == next) {
                                                        val chosen = next
                                                        confirm = null
                                                        digits = ""
                                                        localMessage = null
                                                        onSubmit(chosen)
                                                    } else {
                                                        confirm = null
                                                        digits = ""
                                                        localMessage = "Those PINs did not match. Try again."
                                                    }
                                                } else {
                                                    digits = ""
                                                    onSubmit(next)
                                                }
                                            }
                                        }
                                    }
                                }
                            },
                            colors = ButtonDefaults.buttonColors(
                                containerColor = Tile,
                                contentColor = Ink,
                            ),
                            modifier = Modifier
                                .weight(1f)
                                .heightIn(min = 56.dp)
                                .testTag("pinKey-$key")
                                .semantics { contentDescription = if (key == "⌫") "Backspace" else key },
                        ) {
                            Text(key, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                        }
                    }
                }
                Spacer(Modifier.height(8.dp))
            }
            TextButton(
                onClick = onCancel,
                modifier = Modifier
                    .heightIn(min = 48.dp)
                    .testTag("pinCancel")
                    .semantics { contentDescription = "Cancel" },
            ) {
                Text("Cancel", fontWeight = FontWeight.SemiBold, color = sheetInk)
            }
        }
    }
}

@Composable
fun ProfilesSheet(
    state: BoardUiState,
    onSwitch: (String) -> Unit,
    onAdd: () -> Unit,
    onDuplicate: (String) -> Unit,
    onDelete: (String) -> Unit,
    onRename: (String, String) -> Unit,
    onClose: () -> Unit,
) {
    var renamingId by remember { mutableStateOf<String?>(null) }
    var renameText by remember { mutableStateOf("") }
    var pendingDelete by remember { mutableStateOf<ProfileRow?>(null) }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Ink.copy(alpha = 0.45f))
            .clickable(onClick = onClose)
            .testTag("profilesScrim"),
        contentAlignment = Alignment.BottomCenter,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp))
                .background(Paper)
                .clickable(enabled = false, onClick = {})
                .padding(16.dp)
                .testTag("profilesSheet"),
        ) {
            Text(
                text = "Profiles",
                fontWeight = FontWeight.Bold,
                fontSize = 20.sp,
                color = Ink,
            )
            Text(
                text = "Each profile keeps its own saved board and pictures on this device.",
                color = Ink.copy(alpha = 0.7f),
                fontSize = 14.sp,
                modifier = Modifier.padding(top = 4.dp, bottom = 12.dp),
            )
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 360.dp)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                state.profiles.forEach { profile ->
                    ProfileCard(
                        profile = profile,
                        canDelete = state.profiles.size > 1,
                        renaming = renamingId == profile.id,
                        renameText = renameText,
                        pendingDelete = pendingDelete?.id == profile.id,
                        onRenameText = { renameText = it },
                        onStartRename = {
                            renamingId = profile.id
                            renameText = profile.name
                            pendingDelete = null
                        },
                        onCommitRename = {
                            onRename(profile.id, renameText)
                            renamingId = null
                        },
                        onCancelRename = { renamingId = null },
                        onSwitch = { onSwitch(profile.id) },
                        onDuplicate = { onDuplicate(profile.id) },
                        onAskDelete = { pendingDelete = profile },
                        onConfirmDelete = {
                            onDelete(profile.id)
                            pendingDelete = null
                        },
                        onCancelDelete = { pendingDelete = null },
                    )
                }
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Button(
                    onClick = onAdd,
                    colors = ButtonDefaults.buttonColors(containerColor = SpeakGreen),
                    modifier = Modifier
                        .heightIn(min = 52.dp)
                        .testTag("addProfileButton")
                        .semantics { contentDescription = "Add profile" },
                ) {
                    Text("Add profile", fontWeight = FontWeight.SemiBold)
                }
                Spacer(Modifier.weight(1f))
                TextButton(
                    onClick = onClose,
                    modifier = Modifier
                        .heightIn(min = 48.dp)
                        .testTag("closeProfilesButton"),
                ) {
                    Text("Done", fontWeight = FontWeight.SemiBold, color = Ink)
                }
            }
        }
    }
}

@Composable
private fun ProfileCard(
    profile: ProfileRow,
    canDelete: Boolean,
    renaming: Boolean,
    renameText: String,
    pendingDelete: Boolean,
    onRenameText: (String) -> Unit,
    onStartRename: () -> Unit,
    onCommitRename: () -> Unit,
    onCancelRename: () -> Unit,
    onSwitch: () -> Unit,
    onDuplicate: () -> Unit,
    onAskDelete: () -> Unit,
    onConfirmDelete: () -> Unit,
    onCancelDelete: () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(Tile)
            .border(2.dp, if (profile.active) SpeakGreen else Outline, RoundedCornerShape(12.dp))
            .padding(12.dp)
            .testTag("profile-${profile.id}"),
    ) {
        Text(
            text = if (profile.active) "${profile.name} (active)" else profile.name,
            fontWeight = FontWeight.Bold,
            fontSize = 18.sp,
            color = Ink,
        )
        if (renaming) {
            OutlinedTextField(
                colors = sheetTextFieldColors(),
                value = renameText,
                onValueChange = { onRenameText(it.take(24)) },
                singleLine = true,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 8.dp)
                    .testTag("renameProfileField"),
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextButton(onClick = onCommitRename, modifier = Modifier.testTag("saveRenameButton")) {
                    Text("Save name", fontWeight = FontWeight.SemiBold, color = Ink)
                }
                TextButton(onClick = onCancelRename) { Text("Cancel", color = Ink) }
            }
        } else if (pendingDelete) {
            Text(
                text = "Remove this profile and its saved board? This cannot be undone.",
                color = ClearRed,
                modifier = Modifier.padding(top = 8.dp),
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TextButton(
                    onClick = onConfirmDelete,
                    modifier = Modifier.testTag("confirmDeleteProfileButton"),
                ) { Text("Remove", fontWeight = FontWeight.SemiBold, color = ClearRed) }
                TextButton(onClick = onCancelDelete) { Text("Keep", color = Ink) }
            }
        } else {
            Row(
                modifier = Modifier.padding(top = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                if (!profile.active) {
                    TextButton(onClick = onSwitch, modifier = Modifier.testTag("switchProfile-${profile.id}")) {
                        Text("Switch", fontWeight = FontWeight.SemiBold, color = Ink)
                    }
                }
                TextButton(onClick = onStartRename, modifier = Modifier.testTag("renameProfile-${profile.id}")) {
                    Text("Rename", color = Ink)
                }
                TextButton(onClick = onDuplicate, modifier = Modifier.testTag("duplicateProfile-${profile.id}")) {
                    Text("Duplicate", color = Ink)
                }
                if (canDelete) {
                    TextButton(onClick = onAskDelete, modifier = Modifier.testTag("deleteProfile-${profile.id}")) {
                        Text("Remove", color = ClearRed)
                    }
                }
            }
        }
    }
}
