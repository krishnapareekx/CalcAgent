<p align="center">
  <img src="docs/icon.png" width="120" alt="CalcAgent icon">
</p>

<h1 align="center">CalcAgent</h1>
<p align="center"><b>Live arithmetic assistant for iPhone</b><br>
Reads arithmetic questions on your screen and shows the answer in a floating Picture-in-Picture window.</p>

---

## What it does

1. You tap **Start Live Assistant** and choose **Entire Screen** in Apple's screen-sharing picker.
2. CalcAgent keeps reading the screen while you use another app.
3. When an arithmetic question appears (e.g. `54 ÷ 6`), it calculates the answer.
4. The answer shows in a floating window that stays on top of the other app and updates by itself.

Everything happens **on the device**. No screenshots are saved and nothing is uploaded.

## Features

- **Full-screen capture** with ScreenCaptureKit (iOS 27), continuing in the background.
- **On-device text recognition** with Apple's Vision framework.
- **One-line and stacked questions**, from 2 up to 10 numbers:
  ```
  3 + 44 + 6        3        54
                  + 44       ÷ 6
                  +  6
  ```
- **All four operations** with correct order (`2 + 3 × 4 = 14`), decimals, negative numbers and safe division by zero.
- **Safe parsing**: no code evaluation, only digits and `+ − × ÷`, with exact decimal maths.
- **OCR clean-up**: handles `×`/`x`/`*`, `÷`/`/`/`:`, Unicode minus signs, thousands separators, and `÷` misread as `-:`.
- **Accuracy checks**: an answer is shown only after the same question is read twice in a row; duplicates are skipped; dates such as `2026-12-14` are ignored.
- **Custom capture area**: pick a screenshot and drag a box over the question area to read only that part of the screen.
- **Floating window (PiP)** with a large, readable answer that updates automatically.
- **Setup check screen** that verifies iOS version, PiP support, Vision and Info.plist settings.

## Requirements

| | |
|---|---|
| iPhone | iOS **27.0** or later (ScreenCaptureKit on iPhone is new in iOS 27) |
| Mac | Xcode **27** or later |
| Account | A free Apple ID is enough to run it on your own iPhone |

## Getting started

1. Clone the repository and open `CalcAgent.xcodeproj`.
2. Select the **CalcAgent** target → **Signing & Capabilities**:
   - choose your **Team**
   - change the **Bundle Identifier** to something unique (e.g. `com.yourname.calcagent`)
3. Do the same for the **CalcAgentTests** target (Bundle ID ending in `.tests`).
4. Connect your iPhone, turn on **Developer Mode** (Settings → Privacy & Security), and press **⌘R**.
5. With a free Apple ID, trust the certificate on the phone:
   Settings → General → VPN & Device Management.

Run the unit tests with **⌘U**.

## How to use

1. Open CalcAgent and tap **Start Live Assistant**.
2. Choose **Entire Screen** in the picker.
3. The floating window opens. Switch to the app that shows the questions.
4. Optional: **Capture area → Choose screenshot**, drag the green box over the question, then **Save**.

If a question isn't detected, the **Reading:** line on the status card shows exactly what the text reader saw.

## Project structure

```
CalcAgent/
├── App/
│   ├── CalcAgentApp.swift          App entry point
│   ├── AppModel.swift              Connects capture → OCR → calculator → PiP
│   └── SystemCheck.swift           Setup diagnostics
├── Calculator/
│   ├── ExpressionParser.swift      Safe tokenizer and OCR symbol clean-up
│   └── CalculatorEngine.swift      Decimal maths with operator precedence
├── OCR/
│   ├── TextRecognizer.swift        Vision text recognition (+ region of interest)
│   └── ExpressionLocator.swift     Finds one-line and stacked questions
├── ScreenCapture/
│   ├── ScreenCaptureManager.swift  ScreenCaptureKit picker and stream
│   ├── FrameProcessor.swift        Throttling, stability check, duplicates
│   └── CaptureRegion.swift         Custom capture area (saved between launches)
├── PiP/
│   ├── PiPManager.swift            Picture-in-Picture controller
│   ├── PiPFrameRenderer.swift      Draws the answer card as video frames
│   ├── PiPSourceView.swift         Display layer hosted in the app
│   └── PiPDelegates.swift          AVKit delegate implementations
├── Views/                          SwiftUI screens
└── Assets.xcassets                 App icon and logo
CalcAgentTests/                     Swift Testing unit tests
```

## How it works

```
Screen (ScreenCaptureKit)
   └─▶ FrameProcessor   keeps the newest frame, analyzes ~3 per second
         └─▶ TextRecognizer (Vision OCR, optional capture area)
               └─▶ ExpressionLocator   one-line or stacked question
                     └─▶ ExpressionParser + CalculatorEngine
                           └─▶ PiPManager   renders "54 ÷ 6 = 9" into the floating window
```

The floating window always shows the **solved** equation (`54 ÷ 6 = 9`). The parser ignores solved equations, so CalcAgent never reads its own answer back as a new question.

## Limitations

- iOS 27 or later only.
- Apps that hide their content from screen recording (some banking, DRM video, exam apps) appear blank and can't be read.
- iOS allows the floating window to start only while CalcAgent is open, or automatically as you leave it.
- Text recognition can misread unusual fonts or symbols; the **Reading:** line helps diagnose this.
- Not published on the App Store.

## Privacy

Screen frames are processed in memory on the iPhone and discarded. CalcAgent stores only the capture-area setting (four numbers). It has no network code.

## Tech

Swift · SwiftUI · ScreenCaptureKit · Vision · AVKit (Picture in Picture) · AVFoundation · Core Video / Core Media · Swift Testing
