# Terms of Use and Privacy Policy: Pro, Ultra, Lifetime and Studio Voices

Patch for the live Terms / Privacy pages (they live in another repo). Each
block says where it goes and replaces any older wording about Lifetime or
Studio Voices ("pay once, keep Pro forever" and similar). Numbers in
brackets are the current defaults; keep them in step with the server
settings `PRO_MONTHLY_CREDITS`, `ULTRA_MONTHLY_CREDITS`, `MAX_PRO_DEVICES`.

---

## Terms of Use

### Ka-Chaow Pro and Ka-Chaow Ultra (replace the current "Ka-Chaow Pro" section)

Ka-Chaow is free to use. Two paid tiers add more:

- **Ka-Chaow Pro** is available as a monthly or yearly subscription, or as a
  one-time **Lifetime** purchase. Pro unlocks the Pro features that run on
  your device (such as exports, full reading statistics, extra fonts and
  page colors, unlimited collections and on-device recaps) and includes a
  small monthly **preview** of Studio Voices [30 credits] for as long as we
  offer the service.
- **Ka-Chaow Ultra** is available as a monthly or yearly subscription only.
  It includes everything in Pro plus a large monthly Studio Voices allowance
  [300 credits] and other online features we list in the app.

**Lifetime.** A Lifetime purchase is a single payment with no renewal. It
keeps every on-device Pro feature working for good, for as long as the app
is available on your platform. Studio Voices and any other online service
are not part of that promise: Lifetime includes the Studio Voices preview
only while we offer the service, and the preview allowance may change as
described below. Lifetime does not include Ultra.

Subscriptions renew automatically until you cancel them in your App Store or
Google Play account settings, at least 24 hours before the current period
ends.

### Studio Voices (new section)

Studio Voices are an **online service**. When you listen with a Studio
Voice, the sentences being read are sent to our server and to a third-party
speech provider, which turns them into audio. An internet connection is
needed, and the service may be unavailable at times. When it is, narration
continues with the voice built into your device.

**Monthly allowance.** Studio Voices come with a monthly allowance, counted
in credits. One credit is about one minute of listening with Standard
quality. Premium quality sounds richer and uses about twice as many credits
per minute. The app shows how much is left and when it renews.

- The allowance belongs to the **purchase**, not to a device: every device
  where you restore the same purchase shares one allowance.
- It renews on the first day of each calendar month (UTC). **Unused credits
  don't roll over.**
- If we offer extra credit packs in the future, bought credits are used after
  the monthly allowance and expire 12 months after purchase.

**Fair use and devices.** Studio Voices are for your own personal listening.
One purchase can use them on up to [5] devices that were active in the last
30 days. You can see and remove devices under **Settings → Ka-Chaow Pro →
Your devices** (or from the Studio Voices section), from any device already
on that list. A removed device can't use Studio Voices with that purchase
for 30 days. Devices you stop using leave the list by themselves after 30
days. We may pause Studio Voices for a purchase whose use looks automated,
shared beyond these limits or otherwise abusive.

**Changes.** We may change the allowances, the voices on offer, the quality
options or the service itself, or end it. Where possible we give at least 30
days' notice in the app before a change that reduces what you get. Ending or
changing Studio Voices does not affect the on-device Pro features, including
those bought with Lifetime.

### Refunds (replace or add)

Purchases are made through Apple's App Store or Google Play, and refunds are
handled by them under their policies. We can't issue refunds ourselves. For
Apple, use reportaproblem.apple.com. For Google Play, use your Google Play
order history.

---

## Privacy Policy

### Studio Voices (replace the current Studio Voices paragraph)

When you listen with a Studio Voice, the text being read is sent to our
server and to our speech provider to create the audio. Nothing else from
your library is shared. The provider processes the text to produce audio
and does not receive your name, account or the identifiers below.

To check your purchase and count your allowance, the app sends:

- your **purchase customer id**, a random id created by our in-app purchase
  service (RevenueCat) on your device; and
- a **random install id** created by the app and kept in your device's
  secure storage, plus the **device model** (for example "iPhone16,1" or
  "Pixel 8"), so you can recognize your devices in the list.

### What we keep, and for how long (new)

- **Usage counters.** One counter per purchase per month: the credits used,
  the plan and when it was last used. No text, no titles, no audio. Deleted
  about 13 months (400 days) after the purchase last used Studio Voices.
- **Device records.** For each device that used Studio Voices with a
  purchase: a one-way hash of the install id (the id itself is never
  stored), the device model, and when it was first and last used (and
  removed, if it was). Deleted 30 days after the device was last used, or
  30 days after it was removed.
- **Purchase check cache.** Whether a purchase id currently has Pro or
  Ultra, kept a few minutes for speed and deleted after 30 days.
- **Abuse alerts.** If a purchase shows signs of abuse (for example many
  devices in one day), our team gets an alert containing only a short hash
  of the purchase, the plan and counts. The record that the alert was sent
  is deleted after 2 days.
- **Rate limits.** To prevent abuse, we keep short-lived counters (for
  example account sign-ups per install, invite codes used per day). They
  hold the install id or account id only and are deleted within 2 days.

Audio you've listened to is cached on your device only, so replaying it is
free. You can clear it in the Studio Voices settings.
