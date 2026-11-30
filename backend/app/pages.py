"""Plain public pages: privacy policy and support. No scripts, no trackers, no external links."""

from __future__ import annotations

from html import escape

CONTACT_EMAIL = "email.djhope@gmail.com"
UPDATED = "November 30, 2026"

_STYLE = """
body{font:17px/1.55 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;max-width:720px;margin:0 auto;padding:24px 20px 64px;color:#1d1d1f;background:#fff}
h1{font-size:28px;margin:8px 0 4px}h2{font-size:20px;margin:28px 0 6px}
p,li{margin:6px 0}ul{padding-left:22px}.muted{color:#6e6e73;font-size:15px}
a{color:#0066cc}nav{font-size:15px;margin-bottom:12px}
@media (prefers-color-scheme:dark){body{background:#111;color:#f2f2f2}.muted{color:#a1a1a6}a{color:#4da3ff}}
"""


def _page(title: str, body: str) -> str:
    return (
        "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\">"
        "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
        f"<title>{escape(title)}</title><style>{_STYLE}</style></head><body>"
        "<nav><a href=\"/support\">Support</a> · <a href=\"/privacy\">Privacy</a></nav>"
        f"{body}</body></html>"
    )


PRIVACY_HTML = _page(
    "Hope's Voice — Privacy Policy",
    f"""
<h1>Privacy Policy</h1>
<p class="muted">Hope's Voice · Last updated {UPDATED}</p>

<p>Hope's Voice is a free picture-talking app (AAC) for children who need help speaking,
and for the grown-ups who set it up. It has no accounts, no ads, no analytics, no tracking,
and no third-party SDKs. We do not sell or share data with advertisers or data brokers.</p>

<h2>What stays on your device</h2>
<ul>
<li>Your boards, button labels, hidden buttons, layout, settings, and message history.</li>
<li>Photos you take or choose for a button, and voice recordings you make for a button.</li>
<li>The caregiver PIN (stored as a one-way hash) and Face ID, which iOS handles; we never see either.</li>
<li>Speech recognition for "add a word by voice" runs on the device. Your voice is not sent to us.</li>
<li>Buttons are spoken with the device's built-in voice or with voice clips the app has already downloaded.</li>
</ul>
<p>Kid mode never uses the microphone or the camera. Those are caregiver-only tools.</p>

<h2>What is sent to our server</h2>
<p>Our server (hopesvoice.davidgeorgehope.com) makes the pictures and spoken voices for new buttons.
When a caregiver adds a word, the app sends:</p>
<ul>
<li>the word, and an optional short meaning hint (for example "can" meaning "able to");</li>
<li>a random install ID that the app creates on first launch. It is not linked to your name, email,
Apple ID, or device identifiers. It lets the server keep your board's list of buttons and folders
separate from everyone else's;</li>
<li>your IP address, which any web request includes. We use it only to stop abuse (daily limits).
We store a one-way hash of it with daily counts, not the address itself.</li>
</ul>
<p>The server sends the word and hint to xAI (the Grok API) to draw a picture and record a voice clip.
xAI receives only that text, never your install ID, IP address, photos, or recordings.
Words that are clearly abusive are refused before anything is generated.</p>
<p>Generated pictures and voice clips go into a shared library, so the next family who adds the same word
gets the same picture without waiting. Your board itself (which buttons and folders you have) is kept
under your install ID and is not shown to other families. Please don't type private information
(such as full names or addresses) as a button word if you don't want a picture made for it; you can
use your own photo instead, which stays on your device.</p>

<h2>Optional sync</h2>
<p>Sync between devices is off unless you paste a sync token from someone who runs a Hope's Voice server.
With sync on, your board, settings, photos, and recordings are uploaded to that server so your other devices
can download them. Without a token, nothing beyond what is listed above leaves your device.</p>

<h2>Children</h2>
<p>Hope's Voice is set up and managed by parents, carers, and therapists. We do not knowingly collect
personal information from children: there are no accounts, no profiles on our server, no chat, and no ads.
Profile names you type stay on the device.</p>

<h2>Keeping and deleting data</h2>
<ul>
<li>Delete the app to remove everything stored on the device.</li>
<li>Your board on our server is tied only to the random install ID. If you'd like it removed,
email us with roughly when you used the app and a few of the words you added, and we will delete it.</li>
<li>Daily usage counts are kept for up to 90 days for spotting abuse and controlling cost.</li>
</ul>

<h2>Contact</h2>
<p>Questions or requests: <a href="mailto:{CONTACT_EMAIL}">{CONTACT_EMAIL}</a>.
If this policy changes, we will update the date above.</p>
""",
)


SUPPORT_HTML = _page(
    "Hope's Voice — Support",
    f"""
<h1>Hope's Voice Support</h1>
<p>Hope's Voice is a free picture-talking (AAC) app for iPhone and iPad. Tap pictures to build a sentence,
then tap the message bar to say it out loud.</p>

<h2>Getting started</h2>
<ul>
<li><b>Talk:</b> tap a picture to add its word to the message bar. Tap the bar to speak the whole sentence.</li>
<li><b>Caregiver mode:</b> press and hold <b>Hold to edit</b> until the 3-2-1 countdown finishes.
You can set an optional 4-digit PIN in Settings.</li>
<li><b>Add a word:</b> in caregiver mode, tap Add, type a word (or say it), and the app makes a picture and a voice for it.
You can also take or choose your own photo.</li>
<li><b>Hide words</b> a child isn't ready for, rearrange buttons, and add folders from caregiver mode.</li>
<li><b>Offline:</b> the starter words work without the internet. Making new pictures needs a connection.</li>
</ul>

<h2>Common questions</h2>
<p><b>A new picture didn't appear.</b> Check the internet connection and try again. There is a daily limit on new
pictures to keep the service free; if you hit it, try again tomorrow or use your own photo.</p>
<p><b>The voice is too quiet.</b> Check the device volume and the mute switch, then the voice settings in caregiver mode.</p>
<p><b>Will I lose my board if I update the app?</b> No. Your board stays on the device and updates keep it.</p>

<h2>Contact us</h2>
<p>Email <a href="mailto:{CONTACT_EMAIL}">{CONTACT_EMAIL}</a>. We usually reply within a few days.</p>
<p>Read our <a href="/privacy">privacy policy</a>.</p>
""",
)
