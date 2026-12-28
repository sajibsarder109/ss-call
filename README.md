# SS Call — ফ্রি ভিডিও ও অডিও কল

imo-র মতো private free video/audio call অ্যাপ। **Coin নেই, login নেই।**
লিংক বা কোড দিয়ে পরিচিতদের সঙ্গে কল করুন। Original code and branding.

A private, free video/audio calling app in the style of imo: create a
call, share the invite link/code, and the other person joins — no
coins, no account, no random strangers.

## ফিচার / Features

- ভিডিও কল ও অডিও কল শুরু করা (এক ট্যাপে)
- Invite লিংক + কোড শেয়ার (Android share sheet, copy)
- কোড বা পুরো লিংক বসিয়ে কলে যোগ দেওয়া
- কলের ভিতরে mute, camera on/off, chat, hang up (call server-এর UI)
- নিজের নাম সেভ থাকে, সাম্প্রতিক কল (recent calls) ফোনেই সেভ থাকে
- কল সার্ভার বেছে নেওয়া: Fairmeeting (default, login ছাড়া),
  Greenhost (login ছাড়া বিকল্প), Jitsi official (host login লাগবে)
- Room code 128-bit random — অনুমান করে ঢোকা যায় না
- অ্যাপের ভিতর থেকে সরাসরি GitHub আপডেট
- বাংলা-প্রথম, সহজ imo-ধাঁচের UI (bottom navigation)

## ডাউনলোড ও ইনস্টল / Download & install

1. [Releases](https://github.com/sajibsarder109/ss-call/releases) থেকে
   সর্বশেষ `SSCall-v<version>-arm64-v8a.apk` ডাউনলোড করুন
   (বেশিরভাগ আধুনিক ফোনে arm64-v8a; পুরনো ফোনে armeabi-v7a)।
2. APK ফাইলটা খুলে Install করুন। Android "অজানা অ্যাপ" অনুমতি চাইলে
   আপনার browser/file manager-কে অনুমতি দিন।
3. অ্যাপ খুলে নাম লিখুন, "ভিডিও কল শুরু" চাপুন, লিংকটা পাঠান।
   অন্য জন লিংকটা ব্রাউজারে খুললেই বা SS Call-এ কোড বসালেই
   কলে যোগ দিতে পারবে।

## সীমাবদ্ধতা / Honest limits

- **ইন্টারনেট লাগবে।** কল ফ্রি, কিন্তু data খরচ হবে।
- **অ্যাপ বন্ধ থাকলে কল বাজবে না।** imo/WhatsApp-এর মতো incoming
  ring নেই — অন্য জনকে লিংকটা খুলতে বা কোড বসাতে হবে।
  No incoming ring when the app is closed; the other person must
  open the link/app.
- ফোন নম্বর দিয়ে login নেই, contacts sync হয় না। অপরিচিতদের সঙ্গে
  random match-ও নেই — শুধু যাকে লিংক/কোড দেবেন, সে-ই যোগ দিতে পারবে।
- **লিংক/কোড শুধু বিশ্বস্ত মানুষকে দিন** — যার কাছে লিংক থাকবে,
  সে-ই কলে ঢুকতে পারবে।
- কল চলে **তৃতীয় পক্ষের ফ্রি সার্ভারের** মাধ্যমে
  (Fairmeeting / Greenhost / Jitsi, Jitsi Meet ভিত্তিক SFU)।
  সার্ভার বদলাতে, সীমা বসাতে বা বন্ধ হতে পারে; তখন সেটিংস থেকে
  অন্য সার্ভার বেছে নিন। Fairmeeting-এ fair-use হিসেবে ব্যক্তিগত
  ব্যবহারে এক কলে প্রায় ১ ঘণ্টা পর্যন্ত ফ্রি; নিয়মিত/বাণিজ্যিক
  ব্যবহারে তাদের pro plan লাগতে পারে। meet.jit.si-তে host-কে
  login করতে হয় এবং এক কলে সর্বোচ্চ ৯৫ মিনিট।
- Signing keystore repo-তে base64 হিসেবে আছে (CI-র জন্য), অর্থাৎ
  কার্যত public — Play Store-এ দেওয়ার আগে নতুন key দিয়ে rotate
  করতে হবে।

## Build

GitHub Actions (`.github/workflows/build-apk.yml`) builds split APKs
`SSCall-v<version>-<abi>.apk` on push/tag, after `flutter analyze`
and `flutter test`. Local: `flutter analyze`, `flutter test`.

Package: `com.sajibsarder.ss_call` • Min SDK 24 • Flutter + native
Android WebView call screen (Kotlin)

## License

MIT — see [LICENSE](LICENSE). Call servers run Jitsi Meet
(Apache-2.0) operated by their respective owners; SS Call is not
affiliated with imo, Chamet, Jitsi or 8x8.
