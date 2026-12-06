# QR Scanner review instructions

## What to expect

No app account is required. Camera access allows live scanning. Photo access allows scanning of an image you select. Scan decoding and history storage happen on your device. Apple or Google handles billing and RevenueCat verifies purchase metadata. Choose and confirm a browser lookup before a search provider receives the query.

## Reproduce core flows

1. Install the signed test build on an iPhone and on an Android device. Open the scanner and grant camera access, then scan a printed sample QR code and a supported linear barcode. Retry with permission denied, follow the prompt to allow access in device settings, then select **Retry camera**.
2. Select a photo containing two codes and pick the intended result. Repeat by sharing the image from a host app. On iOS choose **QR Scanner** from the share sheet, select **Save to app**, and open the scanner to pick a result from the inbox. On Android send one image and then multiple images to QR Scanner and check the picker.
3. Create a QR code using the URL form and export its PNG. Enable History capture in Settings and scan a sample code. Search for it, favorite it, export records, delete a record and clear history. Start a batch, scan a label twice using **Count again**, review the quantity and export CSV.
4. Repeat navigation with VoiceOver or TalkBack and large text. Check that scanner controls, result actions and review choices are reachable without a gesture-only path.

## Verify purchases

1. In each store's test environment, open the paywall using a test account that is eligible for the selected offer. An eligible seven-day free trial should appear only when the store confirms eligibility. Check the localized price at checkout and confirm that the subscription automatically renews unless you cancel before renewal. US baseline prices are $1.99 weekly, $4.99 monthly and $29.99 annually.
2. Repeat with an ineligible account and on an interrupted checkout. Verify access remains gated until a purchase is verified.
3. Use **Manage subscription** to cancel in the original store. Use **Restore purchases** with the original store account and check that an active subscription is recognized on that platform.
4. Turn on airplane mode and test verified access through the paid-through time. Allow the test subscription to expire, confirm the ability to view, export and delete existing records, then reconnect and verify access after reactivation. Exercise refund and revocation in the store test environment.

## Store declarations and release checklist

- [ ] Publish the reviewed privacy policy, terms and support contact. Supply the real operator details and effective date. Configure `QRSCANNER_PRIVACY_URL`, `QRSCANNER_TERMS_URL`, and `QRSCANNER_SUPPORT_URL` for the signing workflow. Use working links in both store consoles.
- [ ] Complete Apple App Privacy and Google Play Data safety against the signed build and installed SDK versions. Review on-device processing, purchase history or identifiers handled by the billing SDK, and the purpose, retention and sharing of each reported data type. Confirm camera and selected-image permissions, backup exclusion, and cleanup of private temporary images and exports on both OSes. [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) · [Google Play Data safety](https://support.google.com/googleplay/android-developer/answer/10787469)
- [ ] Register app records and the iOS App Group. Register all three store plans and introductory offers and map them to the RevenueCat `full_access` entitlement. Confirm actual localized pricing, eligibility and post-trial renewal disclosures in each storefront. [Apple subscriptions](https://developer.apple.com/app-store/subscriptions/) · [Google Play subscriptions](https://support.google.com/googleplay/android-developer/answer/9900533)
- [ ] Record camera startup and decode latency, low-light and format coverage, zoom, torch, Wi-Fi settings and permission-denial behavior on representative physical devices. Capture the listing screenshots using fictional records.
- [ ] Sign the approved commit in the private release mirror. Verify the application and extension signing identities. Run TestFlight and Play closed testing with the steps above. Share reviewer access details through the store consoles.
- [ ] Review legal copy, support and diagnostics ownership, staged rollout settings and a corrective rollout before authorized submission. Monitor store diagnostics and aggregate subscription health after launch.
