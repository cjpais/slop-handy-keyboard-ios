# handy keyboard

an ios keyboard that does local speech-to-text. you tap a mic button, talk, tap again, and it transcribes what you said and types it out. all on-device, nothing sent to the cloud.

this is a mess and not meant for production. but if you wanted to see how you'd build something like this, it might be useful as a reference.

## how it works

there are two targets: the main app and the keyboard extension.

the keyboard extension can't record audio because ios sandboxes extensions pretty hard. so the workaround is: the extension opens the containing app via a custom url scheme (`handykeyboard://dictation`), the app records audio and runs transcription, and passes the result back through shared UserDefaults using an app group. both sides poll every ~250ms. it's not elegant but it works.

the flow basically goes:

1. user taps mic in the keyboard
2. extension opens the containing app (or sends a command if the app already has a session going)
3. app captures audio with AVAudioEngine
4. user taps mic again, extension sends a stop command
5. app transcribes the audio and writes the text to shared UserDefaults
6. extension picks it up and inserts it

`DictationBridge.swift` handles all the IPC. it's just a wrapper around UserDefaults with a state machine (idle, recording, transcribing, done, error). there's an identical copy in both targets because extensions can't share source files the normal way.

## transcription

uses [moonshine](https://github.com/usefulsensors/moonshine), a small speech-to-text model. runs via ONNX. the models (tiny and small) live in `Models/` and get bundled into the app. audio is 16khz mono pcm. all inference is local.

the app also has a standalone transcribe tab for testing without the keyboard.

## project layout

```
Handy Keyboard/          -- the containing app (swiftui)
HandyKeyboardExtension/  -- the keyboard extension (uikit)
Models/                  -- onnx model files (gitignored)
```

## building

```
xcodebuild -scheme "Handy Keyboard" -destination "generic/platform=iOS"
```

you need the moonshine swift package at `../../tmp/moonshine/swift` relative to this project, or update the package reference in xcode. the model files in `Models/` aren't checked in so you'll need to grab those yourself.
