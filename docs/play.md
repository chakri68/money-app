# Google Play: the capture app

The capture app (`app.money.money_app`) goes on Play, **in India only**. The core
app stays on GitHub. If Play refuses SMS access, both stay on GitHub only.
Decided 2026-12-21. Policy as read that day:
[SMS and Call Log permissions](https://support.google.com/googleplay/android-developer/answer/10208820),
[the declaration form](https://support.google.com/googleplay/android-developer/answer/9214102).

Nothing below is done in Play Console by an agent: the owner clicks each step.

## The policy, in short

- Reading SMS is allowed only for listed uses. Ours is **"SMS-based money
  management"** ("apps that track and manage budget"), which allows READ_SMS and
  RECEIVE_SMS. We don't use SEND_SMS.
- The store description must say plainly that the app reads SMS.
- The app has to show its own disclosure before Android's prompt (first run and
  Settings, `lib/features/setup/sms_disclosure.dart`).
- Budgeting apps may not export or share non-financial SMS. We keep nothing
  that isn't from a business sender with an amount (`SmsFilter.kt`), and the
  release app has no INTERNET permission.
- Google reviews every release that declares these permissions. A review can
  take several weeks.

## Builds

- The release workflow (`.github/workflows/release-apk.yml`) also builds the
  capture app's AAB, with the same version code (the run number) as the GitHub
  APKs. It's kept as the run's `play-bundle-<tag>` artifact and, once the
  Play key is set up (below), uploaded to Play by the same run.

## Releasing from CI

A `v*` tag uploads the AAB to the closed testing track (`alpha`) with its
"What's new", status completed, sent for review: no Console steps. The
upload runs after the GitHub release, so a Play failure never holds that back
(re-run the job, or upload the `play-bundle` artifact by hand). To skip it,
set the repository variable `PLAY_UPLOAD` to `off`.

No key or secret: the thingsintheory.com organisation blocks service account
keys (`iam.managed.disableServiceAccountKeyCreation`, left on). Instead the
run signs in with GitHub's OIDC token through Workload Identity Federation
(set up 2026-12-22, all free):

- Google Cloud project `money-play-ci` (number 670366787940), with the
  Google Play Android Developer API and the IAM Service Account Credentials
  API on (the sign-in needs the second).
- Service account `play-release@money-play-ci.iam.gserviceaccount.com`, no
  Cloud roles. Play Console → Users and permissions gives it release rights on
  money. only.
- Pool `github`, OIDC provider `money-app` (issuer
  `https://token.actions.githubusercontent.com`), mapping `google.subject =
  assertion.sub`, `attribute.repository = assertion.repository`, condition
  `assertion.repository == 'chakri68/money-app'`.
- The pool's principals with `attribute.repository/chakri68/money-app` may act
  as play-release (Workload Identity User on the service account).

Both actions (`google-github-actions/auth`, `r0adkll/upload-google-play`)
are pinned to commits, since they handle the credentials; bump the pins
deliberately. A run started by hand (Actions → Release APKs → Run workflow)
can set the **in-app update priority** (0–5) and the track.

## Release notes

One changelog, [`CHANGELOG.md`](../CHANGELOG.md), for GitHub, the website and
Play; see its header for how to write it.

- Before tagging, give the version its date (`## 1.2.3 (22 December 2026)`
  instead of `(unreleased)`). The workflow refuses a tag whose section is
  missing or undated.
- The workflow uses the section as the GitHub release body and writes Play's
  "What's new" to `whatsnew-en-US.txt` in the same `play-bundle-<tag>`
  artifact as the AAB (`scripts/changelog.py whatsnew`: the lines as
  bullets, at most 500 characters; if they don't all fit, whole lines and a
  link to the changes page).
- The Play upload from CI sends that file as the release notes. Uploading by
  hand instead, paste its text between `<en-US>` and `</en-US>`.
- Website: regenerate the page with `python3 scripts/changelog.py html
  <site repo>/public/money/changes/index.html` and deploy the site.
- `python3 scripts/changelog.py check` checks the file (and the script).

## Signing: the GitHub key stays the app's key

Installed GitHub copies update from Play with their data, because Play signs
with the same key (SHA-256 `7C:38:…:FD:0D`, verified for developer verification
2026-12-21).

1. Create the app in Play Console. Under **Test and release → App integrity →
   App signing**, choose **Use a different key → Export and upload a key from
   Java keystore**.
2. Download Google's `pepk.jar` and the encryption public key from that page.
   Run, on your machine (it asks for the passwords; never paste them anywhere):
   `java -jar pepk.jar --keystore=$HOME/.money-release/money-release.jks --alias=money --output=money-signing-key.zip --include-cert --rsa-aes-encryption --encryption-key-path=encryption_public_key.pem`
3. Upload `money-signing-key.zip`, then delete it.
4. Upload key: the simplest choice is the same key, so the CI-built AAB uploads
   as it is. Play can reset a lost upload key, but not a leaked app key, so a
   separate upload key (`keytool -genkeypair -keystore
   ~/.money-release/money-upload.jks -alias upload -keyalg RSA -keysize 4096
   -validity 10000`) is safer. If you use one, the workflow needs it as
   another secret.
5. Every Play version code must be above every GitHub one, and the other way
   round. One sequence (the workflow's run number) keeps it that way. Never
   build a Play AAB by hand with a lower number.

## Store listing (draft)

- Name: **money.**
- Short description: "Your spending, read from bank SMS on your phone. No
  internet access."
- Full description, opening (the SMS use must come first):
  "money. records your payments from the SMS your banks, cards and wallets send,
  and shows where your money goes. It reads those messages on your phone only:
  the app has no internet access, so nothing is uploaded. One-time passwords
  and messages from people are skipped and never saved."
  Then: monthly spending, categories, splits with friends, receipts, encrypted
  backups, and the on-device model you choose.
- Category: Finance. Countries: India. Price: free. No ads.
- Screenshots: from the preview build (`flutter run -d chrome -t
  lib/main_preview.dart`, sample data only), 390 px wide at 3×. Never from the
  phone.
- Privacy policy: https://thingsintheory.com/money/privacy/ (the
  thingsintheory site repo, `public/money/privacy/`).
- Contact email: Play requires one and shows it publicly. Choose an address
  you're happy to publish.

## App content forms

- **Data safety**: no data collected, no data shared. Everything is processed
  on the phone, and the app can't connect to the internet. Data is encrypted
  (at rest). Users can delete it by uninstalling.
- **Financial features**: personal finance tracking only. No loans, payments,
  trading or banking.
- **Target audience**: 18 and over. **Ads**: none. **Content rating**: the
  questionnaire, nothing to declare.
- **Sensitive permissions → SMS**: use case "SMS-based money management".
  Explain that the app reads bank, card and wallet alerts to record payments,
  on the phone, with no network, that it skips OTPs and messages from people,
  and that it's the app's core function with no alternative (banks in India
  send alerts by SMS). Add the demo video link and the reviewer steps below.

## Demo video (for the declaration)

Record on an emulator (release build, capture), with made-up messages only:

1. Fresh install → first run → the SMS step's disclosure → Allow → Android's
   prompt.
2. Send a made-up bank alert from a business-style sender:
   `adb emu sms send AXDEMOBK "Rs 450.00 debited from a/c XX0000 to DEMO CAFE on 21-12-26"`
   If the emulator refuses a letters-only sender, check the emulator console's
   `sms` command for another way before recording.
3. The payment shows on Overview and Activity.
4. Send a made-up OTP and a message from a phone number. Neither shows anywhere.
5. Settings → Messages, and Android's app settings → turn SMS access off.

Upload to YouTube as **unlisted**. Reviewer steps: no sign-in needed; the
model is optional (payments are recorded without one).

## Forcing an update

The capture app asks Play for its own updates (Google Play in-app updates,
`lib/app/updates/app_updates.dart`, `InAppUpdates.kt`), so testers don't need
a message each release. Only a copy installed from Play is offered one; a
GitHub copy gets "unavailable" from Play and shows nothing. The core app
has none of it. Play answers over IPC to the Play Store app: no permission
is added (the merged-manifest test pins the list).

- **Flexible** (the default): a small bar above the tab bar, "Update ready",
  with Update. Play downloads in the background; then "Update downloaded",
  with Restart. Restart is always the tester's tap, and the bar sits under
  open sheets, so nothing typed is lost. "Not now" hides it for the session.
- **Forced** (Play's full-screen flow) when the release's in-app update
  priority is **4 or 5**, or when the update has waited **3 days** on that
  phone (Play's `clientVersionStalenessDays`). It waits until no sheet or page
  is open over the tabs. Cancelled, it asks again the next time the app comes
  back to the foreground.
- Checked when the tabs show and on resume, at most once an hour.

**Marking a release urgent.** The priority (0–5, default 0) is set only
through the Play Developer API, when the release is created, and can't be
changed afterwards; Play Console has no field for it. Use CI: Actions →
Release APKs → Run workflow, the tag, and `update_priority` 4 or 5. (The
calls below are what it amounts to; by hand they need a key file, which the
organisation's policy blocks, so they're kept only for reference.)

```sh
gcloud auth activate-service-account --key-file="$HOME/.money-release/play-api.json"
TOKEN=$(gcloud auth print-access-token --scopes=https://www.googleapis.com/auth/androidpublisher)
API=https://androidpublisher.googleapis.com/androidpublisher/v3/applications/app.money.money_app
UPLOAD=https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications/app.money.money_app
EDIT=$(curl -s -X POST -H "Authorization: Bearer $TOKEN" "$API/edits" | jq -r .id)
# The workflow's play-bundle AAB; note the versionCode it answers with.
curl -s -X POST -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/octet-stream" \
  --data-binary @app-capture-release.aab "$UPLOAD/edits/$EDIT/bundles?uploadType=media"
# TRACK: the closed track's id ("alpha" for the default closed track; list
# them with GET "$API/edits/$EDIT/tracks"). 4 or 5 forces the update.
curl -s -X PUT -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"track":"alpha","releases":[{"versionCodes":["VERSION_CODE"],"status":"completed","inAppUpdatePriority":5}]}' \
  "$API/edits/$EDIT/tracks/alpha"
curl -s -X POST -H "Authorization: Bearer $TOKEN" "$API/edits/$EDIT:commit"
```

The release then goes to review like any other. Without a priority, the
3-day rule still forces every update in the end.

**Testing it.** In-app updates work only in a copy installed by Play: install
a build from the closed track (or internal app sharing), then publish a
higher version code to the same track and open the app (Play may take a
while to see the new version; clearing the Play Store's cache speeds it up).

## Closed test (new personal account)

At least 12 testers must stay opted in for 14 days in a row before production
can be requested. Invite 14–15 friends and the owner. Don't count the owner
toward the 12, so one dropout doesn't restart the clock. Testers join by
Google account email on the closed track, keep the app installed and open it
now and then. Play may want the SMS declaration before a closed-track build that
reads SMS goes out; submit it with the first upload either way.

## If SMS is refused

Appeal with more detail (the video, the filter, no network). Meanwhile both
apps stay on GitHub. We don't ship a Play build without SMS.
