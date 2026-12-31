# Chotu-TTS v0.3 spike (30 Dec 2026)

Verdict: works on macOS arm64 in both voices, fully offline. Not yet built for iPhone.

- Sources: huggingface.co/KingNish/Chotu-TTS-v0.3 (int8 `.ctts`, `vocab.json`, `voices_ctts/af_heart`, `voices_ctts/am_michael`), github.com/KingNish24/chotu-tts (`native/ctts_engine.cpp/.hpp`, `ctts_capi.cpp`), phonemes by uccharan 1.2.2 (Rust, C API; dictionary plus letter-to-sound rules).
- Speed, one thread on a busy Mac: first audio 16-30 ms at -O3, 5-6 ms with relaxed float maths; real-time factor 0.01-0.05; about 34 MB peak.
- App size: about 7.4 MB (4.4 MB zipped). Engine about 150 KB, model 891 KB, uccharan about 3.7 MB, dictionaries 1.9 MB + 0.7 MB.
- Licences: model, engine, uccharan Apache-2.0; CMUdict BSD-2 (notice needed); misaki dictionary Apache-2.0 but its original source is undocumented (owner to check). uccharan NOTICE must ship. Nothing GPL or non-commercial found in what would be bundled.
- iPhone build needs `rustup target add aarch64-apple-ios aarch64-apple-ios-sim` (changes the owner's Rust install: ask first). JavaScriptCore running the JS phoneme build works on macOS, untested on iOS.
- Phoneme gaps: "3:00 PM", "5h 20m", "&" are misread, so `SpokenText` spells them out; some names (Siobhan, Saoirse) are wrong; non-Latin and emoji-only lines throw, so the system voice takes them.
- Nobody has judged the sound yet: `Heart-sample.wav`, `Michael-sample.wav`. `Speaker.swift.txt` and `ctts.h.txt` are the working macOS wrapper sketch.
- The working folder (/private/tmp/…/scratchpad/chotu, 522 MB) is temporary and may be gone.
