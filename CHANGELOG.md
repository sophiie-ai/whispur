# Changelog

## [0.40.0](https://github.com/sophiie-ai/whispur/compare/v0.39.1...v0.40.0) (2026-12-28)


### Features

* **providers:** support a custom base URL and model for Deepgram ([#180](https://github.com/sophiie-ai/whispur/issues/180)) ([1f0b435](https://github.com/sophiie-ai/whispur/commit/1f0b43543bba5bcd3ffc4876d83daed422f65ae4))


### Bug Fixes

* **audio:** recover when the microphone delivers no audio ([#181](https://github.com/sophiie-ai/whispur/issues/181)) ([e1b746a](https://github.com/sophiie-ai/whispur/commit/e1b746ae376e047d1fb7b555c0990f07ceceba30))

## [0.39.1](https://github.com/sophiie-ai/whispur/compare/v0.39.0...v0.39.1) (2026-12-23)


### Bug Fixes

* **stt:** compare languages when Groq isn't sure which one it heard ([#175](https://github.com/sophiie-ai/whispur/issues/175)) ([702b0ef](https://github.com/sophiie-ai/whispur/commit/702b0efdb62721aff3e0b07104a2865893bac057))

## [0.39.0](https://github.com/sophiie-ai/whispur/compare/v0.38.0...v0.39.0) (2026-12-22)


### Features

* **providers:** let OpenAI cleanup use its own API key ([#171](https://github.com/sophiie-ai/whispur/issues/171)) ([3d7cb30](https://github.com/sophiie-ai/whispur/commit/3d7cb3075692c4611a4882213b84629aec4608e0))


### Bug Fixes

* **onboarding:** explain Accessibility access before macOS asks for it ([#172](https://github.com/sophiie-ai/whispur/issues/172)) ([5682728](https://github.com/sophiie-ai/whispur/commit/5682728d6212aaaadc51fba8c19626b0245c900c))

## [0.38.0](https://github.com/sophiie-ai/whispur/compare/v0.37.3...v0.38.0) (2026-12-09)


### Features

* **dictionary:** ask how a term is misheard and replace respelled names by default ([#165](https://github.com/sophiie-ai/whispur/issues/165)) ([8ac38dc](https://github.com/sophiie-ai/whispur/commit/8ac38dc3a9ff563573a5b63c4e7e58af731bd859))


### Bug Fixes

* **activity:** keep the dictation footer inside the card ([#166](https://github.com/sophiie-ai/whispur/issues/166)) ([954ff5d](https://github.com/sophiie-ai/whispur/commit/954ff5d333d7a70c44532f6a0027f1be59cc70fa))
* **input:** paste and undo with the keyboard layout's V and Z ([#159](https://github.com/sophiie-ai/whispur/issues/159)) ([be65086](https://github.com/sophiie-ai/whispur/commit/be65086060de74f4f112d1525862398481b0a538))
* **pipeline:** keep "um" in Portuguese dictations ([#158](https://github.com/sophiie-ai/whispur/issues/158)) ([ab43d98](https://github.com/sophiie-ai/whispur/commit/ab43d98d437557852b9e25e2df8f9b3186caeeb9))

## [0.37.3](https://github.com/sophiie-ai/whispur/compare/v0.37.2...v0.37.3) (2026-12-03)


### Bug Fixes

* **paste:** keep the transcript on the clipboard until slow apps have read it ([#163](https://github.com/sophiie-ai/whispur/issues/163)) ([ff7cf83](https://github.com/sophiie-ai/whispur/commit/ff7cf830077775869d53563f1ad5ffddb4387042))

## [0.37.2](https://github.com/sophiie-ai/whispur/compare/v0.37.1...v0.37.2) (2026-12-02)


### Bug Fixes

* **onboarding:** show Parakeet's download on Try it and ask for speech access first ([#161](https://github.com/sophiie-ai/whispur/issues/161)) ([acb23b2](https://github.com/sophiie-ai/whispur/commit/acb23b2cb006e457de37077af43701073a291cc9))
* **parakeet:** keep the first dictation fast on a fresh Mac ([#160](https://github.com/sophiie-ai/whispur/issues/160)) ([394963d](https://github.com/sophiie-ai/whispur/commit/394963d585497ac95722f4760e7f1332edb1c195))

## [0.37.1](https://github.com/sophiie-ai/whispur/compare/v0.37.0...v0.37.1) (2026-11-24)


### Bug Fixes

* **onboarding:** show only the Accessibility guide, not the macOS alert too ([#155](https://github.com/sophiie-ai/whispur/issues/155)) ([3d5c84b](https://github.com/sophiie-ai/whispur/commit/3d5c84bcbeeb06ba5714a9223fc15037c1f4dfb8))
* **site:** serve favicon.ico and refresh cached icons ([#156](https://github.com/sophiie-ai/whispur/issues/156)) ([ae7c2f6](https://github.com/sophiie-ai/whispur/commit/ae7c2f6a09ec28824bc998d334d6ce88d789daed))

## [0.37.0](https://github.com/sophiie-ai/whispur/compare/v0.36.0...v0.37.0) (2026-11-24)


### Features

* **site:** add a blog and comparison pages ([#150](https://github.com/sophiie-ai/whispur/issues/150)) ([5ca03a3](https://github.com/sophiie-ai/whispur/commit/5ca03a37621e6a8eddf7dcb52701b4ee3eefc746))
* **site:** serve Markdown to agents and add about and contact pages ([#149](https://github.com/sophiie-ai/whispur/issues/149)) ([89cd5f6](https://github.com/sophiie-ai/whispur/commit/89cd5f6bafda01755eac3fc8d1d29fac9b6e22a7))
* **site:** tighten the hero and say bring your own API keys ([#153](https://github.com/sophiie-ai/whispur/issues/153)) ([011e5f1](https://github.com/sophiie-ai/whispur/commit/011e5f14f0501b450859649077364b4cd7029df5))


### Bug Fixes

* **onboarding:** only say all set once the shortcut really works ([#154](https://github.com/sophiie-ai/whispur/issues/154)) ([049e2bd](https://github.com/sophiie-ai/whispur/commit/049e2bd113af7fbf3554784d625d3baa56de5877))

## [0.36.0](https://github.com/sophiie-ai/whispur/compare/v0.35.0...v0.36.0) (2026-11-24)


### Features

* **audio:** warn when mic audio breaks up and never paste it ([#148](https://github.com/sophiie-ai/whispur/issues/148)) ([9d36bfa](https://github.com/sophiie-ai/whispur/commit/9d36bfad2543de5f9528d7acd1834e546a3b0634))


### Bug Fixes

* **providers:** keep dictation working on slow and flaky networks ([#146](https://github.com/sophiie-ai/whispur/issues/146)) ([b742554](https://github.com/sophiie-ai/whispur/commit/b7425541493b09a35903f5c604e3e3d6224f00ec))

## [0.35.0](https://github.com/sophiie-ai/whispur/compare/v0.34.0...v0.35.0) (2026-11-15)


### Features

* **providers:** add ElevenLabs Scribe v3 with a model picker ([#144](https://github.com/sophiie-ai/whispur/issues/144)) ([b9b63e8](https://github.com/sophiie-ai/whispur/commit/b9b63e8c44499fcc82ad9c2cfa29b77b14e81ab0))

## [0.34.0](https://github.com/sophiie-ai/whispur/compare/v0.33.0...v0.34.0) (2026-11-12)


### Features

* **diagnostics:** keep audio only for dictations that look wrong and pin failures ([#139](https://github.com/sophiie-ai/whispur/issues/139)) ([cd77573](https://github.com/sophiie-ai/whispur/commit/cd77573ca109b6c03aca3cd78a9dc360e73158e0))
* **diagnostics:** record what happened in every dictation without keeping audio ([#138](https://github.com/sophiie-ai/whispur/issues/138)) ([b2fba83](https://github.com/sophiie-ai/whispur/commit/b2fba831108adbf141509f7e35ca334756bceb44))
* **settings:** opt-in recent recordings for debugging ([#140](https://github.com/sophiie-ai/whispur/issues/140)) ([cccf0ee](https://github.com/sophiie-ai/whispur/commit/cccf0eeb0470e355a2a7fb62184d11a967cfc7be))

## [0.33.0](https://github.com/sophiie-ai/whispur/compare/v0.32.1...v0.33.0) (2026-11-05)


### Features

* **settings:** open Whispur at login, on by default ([#136](https://github.com/sophiie-ai/whispur/issues/136)) ([68ac5e2](https://github.com/sophiie-ai/whispur/commit/68ac5e2eb8b12904b55f855c2dd07908287bee4b))

## [0.32.1](https://github.com/sophiie-ai/whispur/compare/v0.32.0...v0.32.1) (2026-11-04)


### Bug Fixes

* **input:** keep Fn twice working when the keyboard sends a Globe key event ([#134](https://github.com/sophiie-ai/whispur/issues/134)) ([8cc5454](https://github.com/sophiie-ai/whispur/commit/8cc5454d2cd2b4b0f96e5630c4205c7275348c56))

## [0.32.0](https://github.com/sophiie-ai/whispur/compare/v0.31.1...v0.32.0) (2026-11-04)


### Features

* **cleanup:** default Cerebras cleanup to qwen-3.8-27b ([#132](https://github.com/sophiie-ai/whispur/issues/132)) ([7eb27ff](https://github.com/sophiie-ai/whispur/commit/7eb27ffe3c881a64d0c224f9318ef6616f83b673))

## [0.31.1](https://github.com/sophiie-ai/whispur/compare/v0.31.0...v0.31.1) (2026-11-04)


### Bug Fixes

* **release:** keep each release a draft until its download is attached ([#130](https://github.com/sophiie-ai/whispur/issues/130)) ([efbcd6e](https://github.com/sophiie-ai/whispur/commit/efbcd6eb3670c2cefa92aaffa3766d62f74c4bda))

## [0.31.0](https://github.com/sophiie-ai/whispur/compare/v0.30.0...v0.31.0) (2026-11-04)


### Features

* **insights:** add an Insights page with usage and voice highlights ([#128](https://github.com/sophiie-ai/whispur/issues/128)) ([010ce1a](https://github.com/sophiie-ai/whispur/commit/010ce1a012a7c7d831d1072f7ccba2351a07a958))
* **onboarding:** keep Whispur open after setup with a next steps card ([#124](https://github.com/sophiie-ai/whispur/issues/124)) ([05c853a](https://github.com/sophiie-ai/whispur/commit/05c853a5abe0cef3d5105d8885eb7feba029842c))
* **pipeline:** warm the cleanup connection when recording starts ([#123](https://github.com/sophiie-ai/whispur/issues/123)) ([83329be](https://github.com/sophiie-ai/whispur/commit/83329be335bb73cb2a3df53ec5053e396bd1d5ac))
* **providers:** add Cerebras for transcript cleanup ([#126](https://github.com/sophiie-ai/whispur/issues/126)) ([69ba812](https://github.com/sophiie-ai/whispur/commit/69ba8125d1fb9817341e6273aa941a818e74adc4))
* **ui:** match the menu bar panel to the main window's design ([#127](https://github.com/sophiie-ai/whispur/issues/127)) ([e587458](https://github.com/sophiie-ai/whispur/commit/e5874583836fe49bcd80199ea3734434edad75df))


### Bug Fixes

* **input:** capture audio from key-down so the first word isn't lost ([#125](https://github.com/sophiie-ai/whispur/issues/125)) ([2f68efc](https://github.com/sophiie-ai/whispur/commit/2f68efccda12c734f48e2b74ae27619167fefd5f))

## [0.30.0](https://github.com/sophiie-ai/whispur/compare/v0.29.0...v0.30.0) (2026-11-03)


### Features

* **onboarding:** add a before-and-after story and start the speech model download up front ([#119](https://github.com/sophiie-ai/whispur/issues/119)) ([827b3c5](https://github.com/sophiie-ai/whispur/commit/827b3c50e0e591b53514a9eda10207f740a85836))
* **onboarding:** preview the menu bar, restart when Accessibility needs it, and replay setup ([#118](https://github.com/sophiie-ai/whispur/issues/118)) ([fd2c60e](https://github.com/sophiie-ai/whispur/commit/fd2c60e69ae2ea690e00617030b7848f9143af50))

## [0.29.0](https://github.com/sophiie-ai/whispur/compare/v0.28.0...v0.29.0) (2026-11-02)


### Features

* **onboarding:** add a Try it test dictation step ([#115](https://github.com/sophiie-ai/whispur/issues/115)) ([2f7bfe6](https://github.com/sophiie-ai/whispur/commit/2f7bfe65f0eaba357c1c318fe74b71cca774a40b))
* **onboarding:** offer to move Whispur into Applications ([#112](https://github.com/sophiie-ai/whispur/issues/112)) ([029329e](https://github.com/sophiie-ai/whispur/commit/029329eb2d43916558eb7e203b28e5efc4754d9a))
* **onboarding:** pick a shortcut during onboarding; fix Right Option hold ([#114](https://github.com/sophiie-ai/whispur/issues/114)) ([1708d1d](https://github.com/sophiie-ai/whispur/commit/1708d1df8ac38a7807decc7403453ec7f55fa90c))
* **onboarding:** redesign onboarding as one screen per step ([#113](https://github.com/sophiie-ai/whispur/issues/113)) ([5b4cf80](https://github.com/sophiie-ai/whispur/commit/5b4cf800e1f734c84eccc14ae9889dd7afe0a708))

## [0.28.0](https://github.com/sophiie-ai/whispur/compare/v0.27.1...v0.28.0) (2026-11-02)


### Features

* **pipeline:** fix fillers, spoken symbols and quotes in code, and add smart spacing ([#108](https://github.com/sophiie-ai/whispur/issues/108)) ([e72c5ee](https://github.com/sophiie-ai/whispur/commit/e72c5ee1b73e91e99e9bd1afb0cb19727e6882ac))
* **vocabulary:** teach Whispur how dictionary terms get misheard ([#109](https://github.com/sophiie-ai/whispur/issues/109)) ([d1d281d](https://github.com/sophiie-ai/whispur/commit/d1d281d8fd0fe969b41eed45ce3ddc865a1ac3cd))

## [0.27.1](https://github.com/sophiie-ai/whispur/compare/v0.27.0...v0.27.1) (2026-11-02)


### Bug Fixes

* **pipeline:** let users turn off AI cleanup and paste the transcript as spoken ([#106](https://github.com/sophiie-ai/whispur/issues/106)) ([a0fd653](https://github.com/sophiie-ai/whispur/commit/a0fd6533b1c20e3ce3260ae1713e409af9f31a72))

## [0.27.0](https://github.com/sophiie-ai/whispur/compare/v0.26.0...v0.27.0) (2026-11-02)


### Features

* **stt:** make on-device Parakeet the default for users without speech keys ([#104](https://github.com/sophiie-ai/whispur/issues/104)) ([a1b4100](https://github.com/sophiie-ai/whispur/commit/a1b41004dc6866c61dba0b856cb316a5b0663da0))

## [0.26.0](https://github.com/sophiie-ai/whispur/compare/v0.25.0...v0.26.0) (2026-11-01)


### Features

* **evals:** add model selection to the cleanup eval and a speech-to-text benchmark ([#93](https://github.com/sophiie-ai/whispur/issues/93)) ([4fce74b](https://github.com/sophiie-ai/whispur/commit/4fce74bcb8fef1a6c1cc567c0b0ecf29222b2ca9))

## [0.25.0](https://github.com/sophiie-ai/whispur/compare/v0.24.0...v0.25.0) (2026-11-01)


### Features

* **activity:** add Use raw after paste, live words while streaming, and Mark as wrong ([#94](https://github.com/sophiie-ai/whispur/issues/94)) ([d75213f](https://github.com/sophiie-ai/whispur/commit/d75213f562e01b0c51023149233b8d8dfcf66204))
* **onboarding:** guide permission grants with a drag-to-allow panel beside System Settings ([#100](https://github.com/sophiie-ai/whispur/issues/100)) ([a290a0a](https://github.com/sophiie-ai/whispur/commit/a290a0a1ee57e21247519c76ecfd679289a32260))
* **pipeline:** apply spoken edit commands in code and sharpen self-corrections ([#95](https://github.com/sophiie-ai/whispur/issues/95)) ([f36cd5a](https://github.com/sophiie-ai/whispur/commit/f36cd5afc1310c70395ee77760b0aa60e5dc60e4))
* **pipeline:** turn spoken enumerations into numbered lists outside chat apps ([#96](https://github.com/sophiie-ai/whispur/issues/96)) ([af5d090](https://github.com/sophiie-ai/whispur/commit/af5d0908a2466f68fb77dbf4b10f94579a5d8c4f))
* **shortcuts:** add a tap or hold shortcut style ([#99](https://github.com/sophiie-ai/whispur/issues/99)) ([2ce08d8](https://github.com/sophiie-ai/whispur/commit/2ce08d8d215b07b0f56e88eb7349eb84c7d0e87c))
* **stt:** add an on-device Parakeet provider ([#101](https://github.com/sophiie-ai/whispur/issues/101)) ([9e50243](https://github.com/sophiie-ai/whispur/commit/9e50243523b5606d0ca33e17ca7b23db279a7fb6))

## [0.24.0](https://github.com/sophiie-ai/whispur/compare/v0.23.2...v0.24.0) (2026-11-01)


### Features

* **activity:** keep failed dictations' audio for a day and let users retry them ([#91](https://github.com/sophiie-ai/whispur/issues/91)) ([1c1a638](https://github.com/sophiie-ai/whispur/commit/1c1a6385a76697454a5880ab1cf421db0673af76))
* **pipeline:** shorten the default cleanup prompt and add email and URL eval cases ([#88](https://github.com/sophiie-ai/whispur/issues/88)) ([6f911df](https://github.com/sophiie-ai/whispur/commit/6f911dff934b77647761772b5c30bdefae10fcc6))
* **stt:** let users pick the languages they speak, with a script guard ([#90](https://github.com/sophiie-ai/whispur/issues/90)) ([6cb394b](https://github.com/sophiie-ai/whispur/commit/6cb394b8a834a75aa45fa95f27e3f05c44d187a8))

## [0.23.2](https://github.com/sophiie-ai/whispur/compare/v0.23.1...v0.23.2) (2026-11-01)


### Bug Fixes

* **overlay:** show the recording widget as soon as the hold arms and remove the box around it ([#86](https://github.com/sophiie-ai/whispur/issues/86)) ([416e067](https://github.com/sophiie-ai/whispur/commit/416e06794f1c2e8162d383b14f185f45ab97fe10))

## [0.23.1](https://github.com/sophiie-ai/whispur/compare/v0.23.0...v0.23.1) (2026-11-01)


### Bug Fixes

* **input:** stop hold-to-talk on Fn release after a missed key event ([#83](https://github.com/sophiie-ai/whispur/issues/83)) ([ce26c82](https://github.com/sophiie-ai/whispur/commit/ce26c824fbbd98f8e92726a8cde4516a7ba0d6ba))
* **settings:** keep the input device picker inside its row ([#84](https://github.com/sophiie-ai/whispur/issues/84)) ([c948c68](https://github.com/sophiie-ai/whispur/commit/c948c686a30bfacc42118de7065746aba0c88578))

## [0.23.0](https://github.com/sophiie-ai/whispur/compare/v0.22.1...v0.23.0) (2026-11-01)


### Features

* **settings:** add per-app writing styles ([#80](https://github.com/sophiie-ai/whispur/issues/80)) ([d88c033](https://github.com/sophiie-ai/whispur/commit/d88c033d2b2560143dabf9cbb542d60d4e8025f1))
* **settings:** add the Dictionary page with term sources ([#79](https://github.com/sophiie-ai/whispur/issues/79)) ([4195ccf](https://github.com/sophiie-ai/whispur/commit/4195ccf8579e09e149ec67ef9b8b8d4857fd351a))
* **settings:** add the settings kit, midnight sidebar and Dictation page ([#77](https://github.com/sophiie-ai/whispur/issues/77)) ([280551f](https://github.com/sophiie-ai/whispur/commit/280551f76677dd8f175205f3d2920c7c8e8adf9c))
* **settings:** restyle the remaining settings pages on the kit ([#78](https://github.com/sophiie-ai/whispur/issues/78)) ([aaaa83a](https://github.com/sophiie-ai/whispur/commit/aaaa83aebbd81d7d6e65d342f77d221b65e7309f))

## [0.22.1](https://github.com/sophiie-ai/whispur/compare/v0.22.0...v0.22.1) (2026-11-01)


### Bug Fixes

* **release:** build releases on the macOS 26 runner ([#75](https://github.com/sophiie-ai/whispur/issues/75)) ([f61c1c9](https://github.com/sophiie-ai/whispur/commit/f61c1c9e23f2a027c0d7a98b0556a0f617bb207d))

## [0.22.0](https://github.com/sophiie-ai/whispur/compare/v0.21.0...v0.22.0) (2026-11-01)


### Features

* **stt:** add Meta Muse as a speech provider with streaming ([#72](https://github.com/sophiie-ai/whispur/issues/72)) ([a5fbcfc](https://github.com/sophiie-ai/whispur/commit/a5fbcfc9f1b1f714a34fab770230a4bc6c56fdc3))
* **stt:** add Mistral Voxtral as a speech provider ([#69](https://github.com/sophiie-ai/whispur/issues/69)) ([28a2940](https://github.com/sophiie-ai/whispur/commit/28a294060bd8e7c0c5d6822adc99705cfcc7f0ce))
* **stt:** default OpenAI to gpt-transcribe and add model pickers ([#68](https://github.com/sophiie-ai/whispur/issues/68)) ([684e64d](https://github.com/sophiie-ai/whispur/commit/684e64d4998ea2b4a20a18221b0088bc634abf75))
* **stt:** stream audio while you talk, starting with ElevenLabs ([#71](https://github.com/sophiie-ai/whispur/issues/71)) ([2c2d478](https://github.com/sophiie-ai/whispur/commit/2c2d47819c43cd6f2dc724acbcda4f5b40d7f7c5))
* **stt:** use SpeechAnalyzer for Apple dictation on macOS 26 ([#70](https://github.com/sophiie-ai/whispur/issues/70)) ([c8c971a](https://github.com/sophiie-ai/whispur/commit/c8c971a3199dc8e7c663685f82112f65501a48c5))

## [0.21.0](https://github.com/sophiie-ai/whispur/compare/v0.20.1...v0.21.0) (2026-11-01)


### Features

* **pipeline:** rewrite the default cleanup prompt and add a cleanup eval set ([#66](https://github.com/sophiie-ai/whispur/issues/66)) ([a2c88c6](https://github.com/sophiie-ai/whispur/commit/a2c88c68426bc11c6423a6d70db2b5925bfa4286))


### Bug Fixes

* **pipeline:** move cleanup to current models and stop losing dictations ([#65](https://github.com/sophiie-ai/whispur/issues/65)) ([738cf86](https://github.com/sophiie-ai/whispur/commit/738cf86aa58e2e7a566477f1fc4362f1a5c73598))
* **ui:** close the menu bar window when checking for updates ([#63](https://github.com/sophiie-ai/whispur/issues/63)) ([bdb764c](https://github.com/sophiie-ai/whispur/commit/bdb764ce8910ff8ac7ceaa7e1cf3df56195251b9))

## [0.20.1](https://github.com/sophiie-ai/whispur/compare/v0.20.0...v0.20.1) (2026-10-31)


### Bug Fixes

* **input:** make Command + Fn the default hands-free shortcut again ([#61](https://github.com/sophiie-ai/whispur/issues/61)) ([fe9fa18](https://github.com/sophiie-ai/whispur/commit/fe9fa1883f0cb3b4bc50eebdd8932607f1f9bd18))

## [0.20.0](https://github.com/sophiie-ai/whispur/compare/v0.19.0...v0.20.0) (2026-10-31)


### Features

* **input:** add double-press Fn as the default hands-free shortcut ([#59](https://github.com/sophiie-ai/whispur/issues/59)) ([66473cd](https://github.com/sophiie-ai/whispur/commit/66473cd717d9a0c08c45f062d7b3f6b846880f19))

## [0.19.0](https://github.com/sophiie-ai/whispur/compare/v0.18.0...v0.19.0) (2026-10-31)


### Features

* **ui:** redesign the settings header and provider key setup ([#56](https://github.com/sophiie-ai/whispur/issues/56)) ([ea745bc](https://github.com/sophiie-ai/whispur/commit/ea745bce8c7104ca963aa1c085bead982fda84b2))


### Bug Fixes

* **ui:** give the menu bar window a cohesive canvas and fix dark-mode contrast ([#55](https://github.com/sophiie-ai/whispur/issues/55)) ([cb87e4c](https://github.com/sophiie-ai/whispur/commit/cb87e4c4fff05e00b104d899affe4b50974d3a84))

## [0.18.0](https://github.com/sophiie-ai/whispur/compare/v0.17.0...v0.18.0) (2026-10-31)


### Features

* **brand:** new speak to cursor app icon ([#52](https://github.com/sophiie-ai/whispur/issues/52)) ([fa0955f](https://github.com/sophiie-ai/whispur/commit/fa0955fec76a5a2e59d99b7ed232eec2fbeb8df7))
* **site:** revamp whispur.app with the Sophiie design system ([#50](https://github.com/sophiie-ai/whispur/issues/50)) ([5fd6fb5](https://github.com/sophiie-ai/whispur/commit/5fd6fb5f8a25790576e8e44c4f5165fad566ee8c))
* **ui:** restyle the app with the Sophiie theme ([#51](https://github.com/sophiie-ai/whispur/issues/51)) ([e4a502e](https://github.com/sophiie-ai/whispur/commit/e4a502e85e576824749c5e74f5bf1fe1e3be7687))

## [0.17.0](https://github.com/sophiie-ai/whispur/compare/v0.16.1...v0.17.0) (2026-10-20)


### Features

* custom model override for every LLM cleanup provider ([#48](https://github.com/sophiie-ai/whispur/issues/48)) ([eb8c62f](https://github.com/sophiie-ai/whispur/commit/eb8c62f21f1816eaa2951ce0f88528d252517a3c))

## [0.16.1](https://github.com/sophiie-ai/whispur/compare/v0.16.0...v0.16.1) (2026-05-26)


### Bug Fixes

* **pipeline:** harden LLM cleanup against assistant replies ([#45](https://github.com/sophiie-ai/whispur/issues/45)) ([848617d](https://github.com/sophiie-ai/whispur/commit/848617ddc26453b810393eabc3daa3d6a01bff7b))

## [0.16.0](https://github.com/sophiie-ai/whispur/compare/v0.15.1...v0.16.0) (2026-05-23)


### Features

* add compact recording overlay option ([#44](https://github.com/sophiie-ai/whispur/issues/44)) ([3ea1d7c](https://github.com/sophiie-ai/whispur/commit/3ea1d7cb861ac05b8adc78a15d95f0d41e29cd0a))
* mute system audio while recording ([#42](https://github.com/sophiie-ai/whispur/issues/42)) ([7d2fb55](https://github.com/sophiie-ai/whispur/commit/7d2fb55b0b3e92fbbce3e130d0cca857001ab38a))

## [0.15.1](https://github.com/sophiie-ai/whispur/compare/v0.15.0...v0.15.1) (2026-05-18)


### Bug Fixes

* cancel hold arm when modifier is used as a chord ([#40](https://github.com/sophiie-ai/whispur/issues/40)) ([ea407aa](https://github.com/sophiie-ai/whispur/commit/ea407aa5442123bad5855ce58720a764f6f2c928))

## [0.15.0](https://github.com/sophiie-ai/whispur/compare/v0.14.1...v0.15.0) (2026-05-17)


### Features

* stats-first menu bar with shareable weekly recap ([#38](https://github.com/sophiie-ai/whispur/issues/38)) ([597dcac](https://github.com/sophiie-ai/whispur/commit/597dcac1558a0f8b496e4aedd0f93a56a9bcedea))

## [0.14.1](https://github.com/sophiie-ai/whispur/compare/v0.14.0...v0.14.1) (2026-05-12)


### Bug Fixes

* harden OpenAI provider settings ([#33](https://github.com/sophiie-ai/whispur/issues/33)) ([1bb4f00](https://github.com/sophiie-ai/whispur/commit/1bb4f0067b3dfcee14cec49ae2e2d9bd1587e7e3))
* run cleanup for Japanese transcripts ([#32](https://github.com/sophiie-ai/whispur/issues/32)) ([00efb64](https://github.com/sophiie-ai/whispur/commit/00efb64d220439a00f504345a044a8b9522ed324))

## [0.14.0](https://github.com/sophiie-ai/whispur/compare/v0.13.4...v0.14.0) (2026-05-10)


### Features

* allow custom OpenAI-compatible base URL for STT and LLM ([#30](https://github.com/sophiie-ai/whispur/issues/30)) ([e9c9a48](https://github.com/sophiie-ai/whispur/commit/e9c9a485644448df35af7e8475e4decee08df0d2))
* let users pick which microphone Whispur records from ([#29](https://github.com/sophiie-ai/whispur/issues/29)) ([c12e61a](https://github.com/sophiie-ai/whispur/commit/c12e61a81ccf03bab25600c681dfb85a503e747a))

## [0.13.4](https://github.com/sophiie-ai/whispur/compare/v0.13.3...v0.13.4) (2026-04-17)


### Bug Fixes

* **pipeline:** tighten pre-STT voice-activity gate ([2260202](https://github.com/sophiie-ai/whispur/commit/2260202687cee556aec5acbaff4d039b8d326301))

## [0.13.3](https://github.com/sophiie-ai/whispur/compare/v0.13.2...v0.13.3) (2026-04-17)


### Bug Fixes

* **pipeline:** dismiss overlay silently on no speech ([21811a9](https://github.com/sophiie-ai/whispur/commit/21811a988c8ed81b65488bc65457f85a8fd0f0b8))

## [0.13.2](https://github.com/sophiie-ai/whispur/compare/v0.13.1...v0.13.2) (2026-04-17)


### Bug Fixes

* **pipeline:** filter known Whisper silence hallucinations ([a4ed421](https://github.com/sophiie-ai/whispur/commit/a4ed4210e9abe1faa6e56a67b265ee081acdb5ab))

## [0.13.1](https://github.com/sophiie-ai/whispur/compare/v0.13.0...v0.13.1) (2026-04-16)


### Bug Fixes

* **prompts:** reject question-shaped dictation more firmly ([a22e563](https://github.com/sophiie-ai/whispur/commit/a22e5634938112df35db972328606111c45ada0a))

## [0.13.0](https://github.com/sophiie-ai/whispur/compare/v0.12.0...v0.13.0) (2026-04-16)


### Features

* **prompts:** harden default cleanup prompt ([a1f0b3e](https://github.com/sophiie-ai/whispur/commit/a1f0b3e8ec3c80f9165f512d345528e781134671))

## [0.12.0](https://github.com/sophiie-ai/whispur/compare/v0.11.2...v0.12.0) (2026-04-16)


### Features

* **learning:** non-modal toast for vocabulary suggestions ([9ac55a6](https://github.com/sophiie-ai/whispur/commit/9ac55a64d33761677ced369fcca145a9008e2b62))
* **modes:** dictation modes with per-mode cleanup prompts ([e31e05e](https://github.com/sophiie-ai/whispur/commit/e31e05e773689835b3da161cae45411c1c6163fa))
* **rules:** per-app provider overrides ([a0c3d00](https://github.com/sophiie-ai/whispur/commit/a0c3d00e5c741dfd484b63deed9572e630fccdad))


### Performance

* **app:** defer non-critical launch work off init ([b24c09f](https://github.com/sophiie-ai/whispur/commit/b24c09ff0232ea09300c0c866f842800c2fe1187))
* **audio:** async tap writes, reusable buffers, throttled level ([b08c412](https://github.com/sophiie-ai/whispur/commit/b08c412452c2d3cd146125e5d299d384064a19a2))
* **input:** trim paste latency ([3b42c51](https://github.com/sophiie-ai/whispur/commit/3b42c512b7e91edc74dd390d23fae42950b0ffb8))
* **providers:** persistent URLSession with LLM connection warmup ([2faf94e](https://github.com/sophiie-ai/whispur/commit/2faf94e982993e99783909f26070877a27d50bad))
* **ui:** draw recording waveform via Canvas ([fcd140c](https://github.com/sophiie-ai/whispur/commit/fcd140c8033dc1163f65312f0cbdb915151b98ce))

## [0.11.2](https://github.com/sophiie-ai/whispur/compare/v0.11.1...v0.11.2) (2026-04-16)


### Bug Fixes

* honor cancellation during paste to prevent stale clipboard paste ([52ead24](https://github.com/sophiie-ai/whispur/commit/52ead24fa75e4a5e2b19c056b09788d93269f6b3))

## [0.11.1](https://github.com/sophiie-ai/whispur/compare/v0.11.0...v0.11.1) (2026-04-15)


### Bug Fixes

* single language picker with per-provider resolver ([2fa4b60](https://github.com/sophiie-ai/whispur/commit/2fa4b60d160f6b5f93ee99a3e9105a7d7d07f1bd))

## [0.11.0](https://github.com/sophiie-ai/whispur/compare/v0.10.0...v0.11.0) (2026-04-15)


### Features

* learn corrections from the user's edits (opt-in) ([cb5f54d](https://github.com/sophiie-ai/whispur/commit/cb5f54d64047f991842b504a1b4bdcfb233710c7))

## [0.10.0](https://github.com/sophiie-ai/whispur/compare/v0.9.3...v0.10.0) (2026-04-15)


### Features

* wire custom vocabulary through STT/LLM and allow cancel during post-processing ([102b2b8](https://github.com/sophiie-ai/whispur/commit/102b2b8b486004e4868218d3a7d79b8245df633c))


### Bug Fixes

* add parallel ESC monitor so cancel works inside text inputs ([9701fb6](https://github.com/sophiie-ai/whispur/commit/9701fb69d5fe8daee72c8ef1e5bc89132a1fcf4d))

## [0.9.3](https://github.com/sophiie-ai/whispur/compare/v0.9.2...v0.9.3) (2026-04-15)


### Bug Fixes

* capture audio peak before reset and restore cancel affordances ([b2ed22e](https://github.com/sophiie-ai/whispur/commit/b2ed22e40eb66f52ee13c28bd2c44b5b6c75eba2))

## [0.9.2](https://github.com/sophiie-ai/whispur/compare/v0.9.1...v0.9.2) (2026-04-15)


### Bug Fixes

* lower voice-activity threshold so quiet speech isn't rejected ([4c8e1fe](https://github.com/sophiie-ai/whispur/commit/4c8e1febaa702f9b56b8e05c3ddac62454b36e56))

## [0.9.1](https://github.com/sophiie-ai/whispur/compare/v0.9.0...v0.9.1) (2026-04-15)


### Bug Fixes

* declutter recording overlay and skip STT on silent audio ([4519993](https://github.com/sophiie-ai/whispur/commit/4519993aff152d5773c55261ed3998d7ec820677))

## [0.9.0](https://github.com/sophiie-ai/whispur/compare/v0.8.1...v0.9.0) (2026-04-14)


### Features

* add light-cleanup guardrail and uncertainty clause to default prompt ([42ba2f9](https://github.com/sophiie-ai/whispur/commit/42ba2f92a79452e8c068cda18ce92bccc55a691a))
* wire demo video + screenshots into landing page and README ([e7c65d6](https://github.com/sophiie-ai/whispur/commit/e7c65d641c9957fc5c28c57babd2042882f81033))


### Performance

* compress demo.gif 5.9MB → 1.7MB (72% smaller) ([4663cd2](https://github.com/sophiie-ai/whispur/commit/4663cd247c8c166ed545d61279015605dbd04935))

## [0.8.1](https://github.com/sophiie-ai/whispur/compare/v0.8.0...v0.8.1) (2026-04-14)


### Bug Fixes

* isolate WindowUtilities to MainActor ([3881fd5](https://github.com/sophiie-ai/whispur/commit/3881fd5ddf07a44f436f8008069e7b97ee4edf54))

## [0.8.0](https://github.com/sophiie-ai/whispur/compare/v0.7.0...v0.8.0) (2026-04-14)


### Features

* sharpen default cleanup prompt ([353a9e5](https://github.com/sophiie-ai/whispur/commit/353a9e52c665e3cf70bc7f2b05a12b73794e0b8c))
* show Dock icon while a Whispur window is open ([e81ac2b](https://github.com/sophiie-ai/whispur/commit/e81ac2b7acefd73df0ffdc5e58af5c392154d99b))


### Bug Fixes

* expand default-prompt disclosure hit target ([aa0a3bf](https://github.com/sophiie-ai/whispur/commit/aa0a3bfb933786d2335c284f75aedf7b2c325113))

## [0.7.0](https://github.com/sophiie-ai/whispur/compare/v0.6.2...v0.7.0) (2026-04-14)


### Features

* let users pick up to 3 preferred STT languages ([e07dd40](https://github.com/sophiie-ai/whispur/commit/e07dd40939986e3792b64ccf63db214e8169c11b))
* use Bedrock API key for AWS auth and wire up Bedrock LLM ([70f3b49](https://github.com/sophiie-ai/whispur/commit/70f3b492f719faa80714ae057aa2429808af9290))

## [0.6.2](https://github.com/sophiie-ai/whispur/compare/v0.6.1...v0.6.2) (2026-04-14)


### Bug Fixes

* dismiss menu bar popover and focus window on settings open ([5bb43bb](https://github.com/sophiie-ai/whispur/commit/5bb43bbc914a2a2787ecb2b1b0616474177e11da))

## [0.6.1](https://github.com/sophiie-ai/whispur/compare/v0.6.0...v0.6.1) (2026-04-14)


### Bug Fixes

* make settings sidebar rows fully clickable ([e2a2373](https://github.com/sophiie-ai/whispur/commit/e2a2373b71c25418899a86c8f440a0a5415ccbd6))

## [0.6.0](https://github.com/sophiie-ai/whispur/compare/v0.5.2...v0.6.0) (2026-04-14)


### Features

* add Fn hold threshold, ESC cancel, waveform + silence hints ([4a263ef](https://github.com/sophiie-ai/whispur/commit/4a263ef091c911644b9984154adb8336dd3a76f4))
* add Groq Whisper Large v3 as an STT provider ([55b0c6f](https://github.com/sophiie-ai/whispur/commit/55b0c6f89731e82d00d9fc18d7e349f4b9409887))

## [0.5.2](https://github.com/sophiie-ai/whispur/compare/v0.5.1...v0.5.2) (2026-04-13)


### Bug Fixes

* harden HotkeyManager state access and slow accessibility polling ([31c96fd](https://github.com/sophiie-ai/whispur/commit/31c96fd7f1e5a4c8d2c44c68bcd7d7f30e31de3e))
* log clipboard restore outcomes in TextInjector ([29f34a2](https://github.com/sophiie-ai/whispur/commit/29f34a2dfcd2c01759d61081c8bd945a28b93a72))
* replace force-unwraps in provider endpoint URLs ([ae0831a](https://github.com/sophiie-ai/whispur/commit/ae0831afe63cf5e540321dc3ed9dc6b0bf492acc))
* time out microphone permission requests after 30s ([1fdd694](https://github.com/sophiie-ai/whispur/commit/1fdd6942db0d2e84fc48e8014773a1b472199e5b))

## [0.5.1](https://github.com/sophiie-ai/whispur/compare/v0.5.0...v0.5.1) (2026-04-13)


### Performance

* reduce idle memory footprint ([7570da4](https://github.com/sophiie-ai/whispur/commit/7570da4fbc695473ed9091c001bd8e8509882ee7))

## [0.5.0](https://github.com/sophiie-ai/whispur/compare/v0.4.0...v0.5.0) (2026-04-13)


### Features

* add changelog page rendered from CHANGELOG.md ([0be33b8](https://github.com/sophiie-ai/whispur/commit/0be33b894f64a7b9847eb0c33c534ece30f0d625))
* add landing page for whispur.app ([4f416a0](https://github.com/sophiie-ai/whispur/commit/4f416a0fdea5620607d514b93dd116ac13301d07))
* add Vercel Web Analytics + Speed Insights to landing site ([07ca7c4](https://github.com/sophiie-ai/whispur/commit/07ca7c4dbf85d51a8534fdb5f4b2e149a14f28a7))


### Bug Fixes

* ESC cancels active recording + skip LLM on too-short transcripts ([287559f](https://github.com/sophiie-ai/whispur/commit/287559f7ec80ce90e9ffe1120f2a669843a4933a))
* remove incorrect SRI hash blocking marked.js on changelog page ([5baa468](https://github.com/sophiie-ai/whispur/commit/5baa468c64c7b80060fcf9045b2b3d4a1275b4b4))
* Requests tab layout compressing text into vertical letters ([824f500](https://github.com/sophiie-ai/whispur/commit/824f50082a40a64416a6ec6d7e4753c565396345))
* strip bracketed non-speech annotations from STT output ([fcc8bab](https://github.com/sophiie-ai/whispur/commit/fcc8bab3103a611dfdc726b7306b9824468696da))

## [0.4.0](https://github.com/sophiie-ai/whispur/compare/v0.3.0...v0.4.0) (2026-04-12)


### Features

* fix ElevenLabs 400 + add provider request log ([a3de65d](https://github.com/sophiie-ai/whispur/commit/a3de65dc2a4ee4c0aa4c99bbafceffff504a412f))

## [0.3.0](https://github.com/sophiie-ai/whispur/compare/v0.2.0...v0.3.0) (2026-04-12)


### Features

* app icon, About window, improved metadata and README ([3dfd808](https://github.com/sophiie-ai/whispur/commit/3dfd80848085e1d8c82aa0ad24e5bb706d4e13be))

## [0.2.0](https://github.com/sophiie-ai/whispur/compare/v0.1.0...v0.2.0) (2026-04-12)


### Features

* Sparkle auto-update, onboarding, CI release pipeline ([ff16978](https://github.com/sophiie-ai/whispur/commit/ff1697888f360145e5abc175fc922414d774df85))


### Bug Fixes

* release.yml YAML block scalar indentation ([00853f9](https://github.com/sophiie-ai/whispur/commit/00853f9e9dabead19c470486612c8a487dd0d9ad))
