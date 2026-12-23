# Changelog

## [2.0.0](https://github.com/nickjvandyke/opencode.nvim/compare/v1.0.2...v2.0.0) (2026-12-23)


### ⚠ BREAKING CHANGES

* remove legacy surface
* migrate to OpenCode v2

### Features

* **editor:** add IDE WebSocket server and mention bridge ([@nickjvandyke](https://github.com/nickjvandyke)) ([74ae4af](https://github.com/nickjvandyke/opencode.nvim/commit/74ae4afc5dda447d19c2abf0cb54df1633468319))
* **health:** add editor, registration, and connection diagnostics ([@nickjvandyke](https://github.com/nickjvandyke)) ([171a7af](https://github.com/nickjvandyke/opencode.nvim/commit/171a7afef0aafe6299383286a9cde8fae9b14297))
* migrate to OpenCode v2 ([@nickjvandyke](https://github.com/nickjvandyke)) ([d512228](https://github.com/nickjvandyke/opencode.nvim/commit/d5122284835d88ff47197863722ee6f89b1a001f))
* **quickfix:** populate per-turn hunk list ([@nickjvandyke](https://github.com/nickjvandyke)) ([0bc99b7](https://github.com/nickjvandyke/opencode.nvim/commit/0bc99b77964407cefeb19a7f1df23f452c335cc1))
* **server:** add KnownEvent union and EventPayload ([@nickjvandyke](https://github.com/nickjvandyke)) ([d035718](https://github.com/nickjvandyke/opencode.nvim/commit/d03571811c49c0e09a49f5985a6193948c6c16be))
* **server:** attach scoped SSE on initialize with bounded retries ([@nickjvandyke](https://github.com/nickjvandyke)) ([aef06f7](https://github.com/nickjvandyke/opencode.nvim/commit/aef06f737f02f5a661581caa9c5055d4739bc632))
* **statusline:** track per-session status by priority ([@nickjvandyke](https://github.com/nickjvandyke)) ([0869f4d](https://github.com/nickjvandyke/opencode.nvim/commit/0869f4df9823efe3ec79371af6613d36feacb318))


### Bug Fixes

* **context:** capture editor context before server start loses it ([#351](https://github.com/nickjvandyke/opencode.nvim/issues/351)) ([@george-tk](https://github.com/george-tk)) ([ba6ba8e](https://github.com/nickjvandyke/opencode.nvim/commit/ba6ba8efe67da891499e34901f568281f2d861fd))
* **health:** handle invalid optional registration metadata ([@nickjvandyke](https://github.com/nickjvandyke)) ([c944a69](https://github.com/nickjvandyke/opencode.nvim/commit/c944a699f88c02e6025b1caf275b111595ec19ff))
* **health:** remove false warnings and version gaps ([@nickjvandyke](https://github.com/nickjvandyke)) ([d48aa8c](https://github.com/nickjvandyke/opencode.nvim/commit/d48aa8ccb0110efbb8f9bcb553215d8bde61cb71))
* **promise:** ignore repeated settlement ([@nickjvandyke](https://github.com/nickjvandyke)) ([ed74fbb](https://github.com/nickjvandyke/opencode.nvim/commit/ed74fbbd9c79d5ee5515cdbccaefe2c8e984c2ac))
* **promise:** reject when the executor throws ([@nickjvandyke](https://github.com/nickjvandyke)) ([beef433](https://github.com/nickjvandyke/opencode.nvim/commit/beef43384055821ca9f0665c2528906edf977aaf))
* **promise:** run finally callback once when it throws ([@nickjvandyke](https://github.com/nickjvandyke)) ([672a18f](https://github.com/nickjvandyke/opencode.nvim/commit/672a18fb16af572e46a33d17c15df218b10fcf20))
* **reload:** warn once when autoread is off ([@nickjvandyke](https://github.com/nickjvandyke)) ([27d83db](https://github.com/nickjvandyke/opencode.nvim/commit/27d83db3018fe8dd1c4d185f778e25125fc8920a))
* **server:** discover channel-suffixed service registrations ([#338](https://github.com/nickjvandyke/opencode.nvim/issues/338)) ([@taekop](https://github.com/taekop)) ([dccbd55](https://github.com/nickjvandyke/opencode.nvim/commit/dccbd5561abe80c1bcff61ec0826417c16ae14ed))
* **server:** heartbeat deadline shorter than heartbeat interval ([#340](https://github.com/nickjvandyke/opencode.nvim/issues/340)) ([@vilari-mickopf](https://github.com/vilari-mickopf)) ([4d3580a](https://github.com/nickjvandyke/opencode.nvim/commit/4d3580a0ebb060cfdd41fa93784a046706a728cf))
* **server:** send x-opencode-directory: nvim-cwd on every request ([#239](https://github.com/nickjvandyke/opencode.nvim/issues/239)) ([@juanperi](https://github.com/juanperi)) ([71fb506](https://github.com/nickjvandyke/opencode.nvim/commit/71fb506ef1898048bc548668f31f495ad6c29453))
* **server:** unclosed timer when connecting to server fails ([@nickjvandyke](https://github.com/nickjvandyke)) ([f8e8cf0](https://github.com/nickjvandyke/opencode.nvim/commit/f8e8cf02be7340489df1b67b518ce2842c65520f))


### Code Refactoring

* remove legacy surface ([@nickjvandyke](https://github.com/nickjvandyke)) ([f123e9b](https://github.com/nickjvandyke/opencode.nvim/commit/f123e9b10d1439fb293939922cf53f267d6ed599))

## [1.0.2](https://github.com/nickjvandyke/opencode.nvim/compare/v1.0.1...v1.0.2) (2026-09-14)


### Bug Fixes

* **windows:** error when discovering servers ([#327](https://github.com/nickjvandyke/opencode.nvim/issues/327)) ([618c91a](https://github.com/nickjvandyke/opencode.nvim/commit/618c91ad5fe2fe3761108205c3d793a5aae0d76f))

## [1.0.1](https://github.com/nickjvandyke/opencode.nvim/compare/v1.0.0...v1.0.1) (2026-09-11)


### Bug Fixes

* **edits:** diff new files ([#324](https://github.com/nickjvandyke/opencode.nvim/issues/324)) ([df1a05f](https://github.com/nickjvandyke/opencode.nvim/commit/df1a05f5345ad072d6c91a020ae2a27f7c952e47))

## [1.0.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.14.0...v1.0.0) (2026-08-20)

This release signifies my confidence in the plugin's stability. Thanks to everyone who contributed along the way! I hope I've made your dev life easier.

### Features

* **health:** simplify `opencode` version check to minimum version ([3f9e5f1](https://github.com/nickjvandyke/opencode.nvim/commit/3f9e5f13e7f45f0e759300c8a2b517df20442268))


### Miscellaneous Chores

* trigger 1.0.0 release ([d3a7eec](https://github.com/nickjvandyke/opencode.nvim/commit/d3a7eece9278657bf8f3205397bf441a49ed4cf9))

## [0.14.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.13.4...v0.14.0) (2026-07-27)


### ⚠ BREAKING CHANGES

* **config:** nest `opts.events.reload.enabled`
* **select:** rename "server.select" item to "server.connect"

### Features

* **reload:** automatically set `vim.o.autoread` if user hasn't set ([c0d0122](https://github.com/nickjvandyke/opencode.nvim/commit/c0d01222492b6fdfd58fb4efc1780c6970a608f4))
* **select:** rename "server.select" item to "server.connect" ([9971caa](https://github.com/nickjvandyke/opencode.nvim/commit/9971caa6ab302070a6478771da1ac18dd7dd4e41))
* **server:** add server.disconnect to select menu ([f8ef811](https://github.com/nickjvandyke/opencode.nvim/commit/f8ef811dcafe4094aa50f733a0ba3c53ee1caafa))
* **server:** support disabling auto-connecting ([ead89d4](https://github.com/nickjvandyke/opencode.nvim/commit/ead89d4b04313112f8db09c9df38024ea9ef0f0f))


### Bug Fixes

* **permissions:** error when replying ([259ac3d](https://github.com/nickjvandyke/opencode.nvim/commit/259ac3d3115cc16f29d6df9b7697add0c8b7cab4))
* **permissions:** nil concat error when reply UI cancelled ([c181a9a](https://github.com/nickjvandyke/opencode.nvim/commit/c181a9ac19a7f4c4b728abf3bd16b50ad56dad69))
* **permissions:** properly chain promises for better error propagation ([8d13938](https://github.com/nickjvandyke/opencode.nvim/commit/8d139381cbd436599af31e78608b4a41402d1c0f))
* **select:** use `vim.g.opencode_opts.select.server` descriptions ([ca33385](https://github.com/nickjvandyke/opencode.nvim/commit/ca33385719f292ca4c375db350d6ca2f59c1501d))


### Code Refactoring

* **config:** nest `opts.events.reload.enabled` ([7749a03](https://github.com/nickjvandyke/opencode.nvim/commit/7749a034db61258ece828df70a89ff31bb27ff47))

## [0.13.4](https://github.com/nickjvandyke/opencode.nvim/compare/v0.13.3...v0.13.4) (2026-06-26)


### Bug Fixes

* **server:** heartbeat timer disconnect ([#305](https://github.com/nickjvandyke/opencode.nvim/issues/305)) ([43adb10](https://github.com/nickjvandyke/opencode.nvim/commit/43adb10f21403adeec5980e73305fff29195e36b))

## [0.13.3](https://github.com/nickjvandyke/opencode.nvim/compare/v0.13.2...v0.13.3) (2026-06-23)


### Features

* **api:** remove public `start` wrapper (config option remains) ([49b3418](https://github.com/nickjvandyke/opencode.nvim/commit/49b34182ad6ba870bf19173b64ea0662b2fddc00))
* **ask:** submit even when input is empty ([20c28c8](https://github.com/nickjvandyke/opencode.nvim/commit/20c28c8860e3b9ab7bb79123680b2f314083c708))
* **context:** format paths relative to server's CWD ([b9307e5](https://github.com/nickjvandyke/opencode.nvim/commit/b9307e5074ddec537e6587e86e2767df0290512f))

## [0.13.2](https://github.com/nickjvandyke/opencode.nvim/compare/v0.13.1...v0.13.2) (2026-06-19)


### Features

* **prompt:** consistently open in `ask()` when prompt ends with "..." ([a7380bf](https://github.com/nickjvandyke/opencode.nvim/commit/a7380bf08cf7a2d1d600a7fa2eedee288907524d))
* **select:** granular control of included server items ([2322752](https://github.com/nickjvandyke/opencode.nvim/commit/2322752a4c76e9e0cf2286ed255db53c7f24e9ad))

## [0.13.1](https://github.com/nickjvandyke/opencode.nvim/compare/v0.13.0...v0.13.1) (2026-06-12)


### Bug Fixes

* **edits:** E816 malformed diffpatch ([#287](https://github.com/nickjvandyke/opencode.nvim/issues/287)) ([d0ad9f3](https://github.com/nickjvandyke/opencode.nvim/commit/d0ad9f3f603d10b767253d0391d1c6d90dddac24))

## [0.13.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.12.0...v0.13.0) (2026-06-12)


### ⚠ BREAKING CHANGES

* **context:** remove `@diff` context and prompt

### Features

* **context:** remove `[@diff](https://github.com/diff)` context and prompt ([7106214](https://github.com/nickjvandyke/opencode.nvim/commit/7106214840d5a9d26f0e37f372fdcba8920f7c50))
* **discovery:** make process-finding async, catch + surface executor errors ([9aa4f03](https://github.com/nickjvandyke/opencode.nvim/commit/9aa4f03f1dff0521ca9f79d9e1fd4df121f5a0ee))

## [0.12.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.11.0...v0.12.0) (2026-06-11)


### ⚠ BREAKING CHANGES

* **snacks.picker:** the `snacks.picker` send action has moved from plugin code to a README snippet. please copy the snippet into your config to continue using it.

### Features

* **snacks.picker:** move from plugin code to README snippet, export + improve `format()` ([82958e2](https://github.com/nickjvandyke/opencode.nvim/commit/82958e22981eaf92cb317beac36469c1b1c3e14d))


### Bug Fixes

* **context:** `[@this](https://github.com/this)` context wrongly used 0-based cols ([ab91312](https://github.com/nickjvandyke/opencode.nvim/commit/ab9131238e5b35274421e2041d770d31b46fabc2))

## [0.11.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.10.2...v0.11.0) (2026-06-09)


### ⚠ BREAKING CHANGES

* **lsp:** remove
* **context:** remove `grapple` default
* **api:** public `prompt` and `ask` no longer accept an `opts` (only used for context). public methods no longer return their promises.
* **server:** `server.toggle` and `server.stop` config options and their corresponding public API methods are removed. the bundled terminal manager is removed and the default `server.start` now uses native `term://`. for toggle behavior, see the README section on user-land alternatives using e.g. `snacks.terminal`. sorry for the inconvenience!

### Features

* **context:** filter `[@diagnostics](https://github.com/diagnostics)` by range if present ([606b22f](https://github.com/nickjvandyke/opencode.nvim/commit/606b22f9db8bbcccb7c4a69a8e108a4d341f1f57))
* **context:** remove `grapple` default ([00edfd3](https://github.com/nickjvandyke/opencode.nvim/commit/00edfd3798c4208a200b95ddbc11bb0f5f2d011b))
* **context:** return inline text for buffers not backed by a file ([248208f](https://github.com/nickjvandyke/opencode.nvim/commit/248208f73d973736d8f59d9a2e7b7cf43b1179ba))
* **lsp:** remove ([8532183](https://github.com/nickjvandyke/opencode.nvim/commit/85321834ec43b0dad69e65d45c4d9ef8bb16a7e8))
* **select:** remove session.share default, shorten descs ([bc21b03](https://github.com/nickjvandyke/opencode.nvim/commit/bc21b034e75522d5b62c418d7ff945eb83f542d5))
* **server:** always include configured server in selection options ([b8be0de](https://github.com/nickjvandyke/opencode.nvim/commit/b8be0de4e2e178037a310ef8a8015222e3fc54b5))
* **server:** drop `stop` and `toggle`, simplify `start` to native `term://` ([a7c4dd7](https://github.com/nickjvandyke/opencode.nvim/commit/a7c4dd70f80c87380244af826c2e870bd8fb2ec3))


### Bug Fixes

* **command:** double-send "session.interrupt" to actually interrupt ([1d37976](https://github.com/nickjvandyke/opencode.nvim/commit/1d379765df2b2e66c271776ed692a06e61247d59))
* **edits:** wipeout new buffer when done, escape edited filepath ([e4e5894](https://github.com/nickjvandyke/opencode.nvim/commit/e4e5894f0d115365c977fddb3081e1d26912aed8))
* **lsp:** duplicated filepath on diagnostic code action prompt ([db9b870](https://github.com/nickjvandyke/opencode.nvim/commit/db9b8706834b9a8b802aef68aaed741e487e64f2))
* **snacks.picker:** append instead of submit the item, concat with comma ([db2a543](https://github.com/nickjvandyke/opencode.nvim/commit/db2a5430b63825109a3bd0ca36b421cd1eac58e1))


### Code Refactoring

* **api:** thread server through modules and call internal modules directly ([a751647](https://github.com/nickjvandyke/opencode.nvim/commit/a751647a9c9cb927a7e105a88eee9ffce2ec6c69))

## [0.10.2](https://github.com/nickjvandyke/opencode.nvim/compare/v0.10.1...v0.10.2) (2026-06-04)


### Features

* **ask:** change cmp documentation to plaintext ([4999c69](https://github.com/nickjvandyke/opencode.nvim/commit/4999c69b8b630fd525c8986b163635238bb6cc92))
* **permissions:** remove wait for idle ([315f6e0](https://github.com/nickjvandyke/opencode.nvim/commit/315f6e0106102734f55d885eaee28f19b9c7a125))
* **server:** call `opts.server.stop` on exit ([34d1283](https://github.com/nickjvandyke/opencode.nvim/commit/34d12838f331ab813232dcf2a73a40b494beee48))


### Bug Fixes

* **health:** log specific error when can't capture `opencode.nvim` hash ([1f6442f](https://github.com/nickjvandyke/opencode.nvim/commit/1f6442f4b0bb140ac3e87a37c53729a72605a1c3))
* **select:** actually select chosen session ([a28aa15](https://github.com/nickjvandyke/opencode.nvim/commit/a28aa1580a94b704d3ad83f16ed4e3e2eb4ee5a5))
* **server:** propagate _all_ API errors ([fb12acb](https://github.com/nickjvandyke/opencode.nvim/commit/fb12acb1a071935a1027ba3e3386f7072fefc37c))
* **terminal:** don't close native `ask` on start ([fbb0a9d](https://github.com/nickjvandyke/opencode.nvim/commit/fbb0a9d2fa444e4bf4ef4fd4e12d1716f7910a5b))

## [0.10.1](https://github.com/nickjvandyke/opencode.nvim/compare/v0.10.0...v0.10.1) (2026-05-23)


### Bug Fixes

* **context:** don't shorten to home directory for more reliable READs ([985764e](https://github.com/nickjvandyke/opencode.nvim/commit/985764ebd36387a193550afd05d03d23a394a946))
* **select:** only include server fns when they're configured ([47ce749](https://github.com/nickjvandyke/opencode.nvim/commit/47ce74944142d2f2e8e52a8f93801ed9eee68497))
* **status:** improve reliability and simplicity ([677dddb](https://github.com/nickjvandyke/opencode.nvim/commit/677dddb6be04d5d8a7b380278613219b0384c6b7))

## [0.10.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.9.0...v0.10.0) (2026-05-17)


### ⚠ BREAKING CHANGES

* **server:** support arbitrary and remote URLs

### Features

* **server:** support arbitrary and remote URLs ([6151568](https://github.com/nickjvandyke/opencode.nvim/commit/6151568e08b507edc2f471b50ad9eeb31d387bf4))


### Bug Fixes

* **operator:** remove duplicate line number when operating on a single line ([6b5acdc](https://github.com/nickjvandyke/opencode.nvim/commit/6b5acdcb4b2268c3a2b4b791457bf5b12e38e1bb))
* **server:** inverted initial SSE connection error propagation ([0a21de6](https://github.com/nickjvandyke/opencode.nvim/commit/0a21de6f00a6b84c3e9903b0aee967492e233c00))
* **server:** propagate `start` error rather than original error ([ae67311](https://github.com/nickjvandyke/opencode.nvim/commit/ae67311268cc3a8aa57e23d6ad6cda5976be6bbe))
* **server:** propagate initial SSE connection success and error ([140c895](https://github.com/nickjvandyke/opencode.nvim/commit/140c8959719b0510f5ab32afc6ea3fa27f27138a))

## [0.9.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.8.3...v0.9.0) (2026-05-16)


### ⚠ BREAKING CHANGES

* **config:** move `opts.prompts` to `opts.select.prompts`, unnest `opts.select.sections`
* **prompts:** simplify `opts.prompts` to string, use postfixes for ask and append
* **api:** only expose select server and session in `select` menu, not API

### Features

* **api:** only expose select server and session in `select` menu, not API ([fcfd017](https://github.com/nickjvandyke/opencode.nvim/commit/fcfd017a908a820085c04e8aba06153d76e55c92))
* **config:** move `opts.prompts` to `opts.select.prompts`, unnest `opts.select.sections` ([e2288db](https://github.com/nickjvandyke/opencode.nvim/commit/e2288db06c3865b0703d93c1d434a870ca119e43))
* **prompt:** replace `opts.submit` with ending space ([f6e1efd](https://github.com/nickjvandyke/opencode.nvim/commit/f6e1efd3455f0c56d8e45c517d148406f7cb19e3))
* **prompts:** simplify `opts.prompts` to string, use postfixes for ask and append ([48d0965](https://github.com/nickjvandyke/opencode.nvim/commit/48d09650dad64677c1318eab8de5458211b98835))
* **select:** clarify server item descriptions ([f7cd638](https://github.com/nickjvandyke/opencode.nvim/commit/f7cd63801da202b345cf030ee4acec3cec260d90))


### Bug Fixes

* **context:** highlighting visual block mode ([82ba668](https://github.com/nickjvandyke/opencode.nvim/commit/82ba6686ff7acdc39cb2ed019908d20f7a52b66d))
* **select:** override prompts and commands with passed opts ([bbed2b7](https://github.com/nickjvandyke/opencode.nvim/commit/bbed2b758c652e2b6262fede6ea5b298e852143e))

## [0.8.3](https://github.com/nickjvandyke/opencode.nvim/compare/v0.8.2...v0.8.3) (2026-05-15)


### Features

* **server:** support auth ([0dd8824](https://github.com/nickjvandyke/opencode.nvim/commit/0dd88243b151b25e291e714d572d303a694b5f7c))


### Bug Fixes

* **config:** ensure all config type defs can be found by Lua LSP ([03da482](https://github.com/nickjvandyke/opencode.nvim/commit/03da4820f30e8a6dce6d4f366e59eaa8f1f6d130))

## [0.8.2](https://github.com/nickjvandyke/opencode.nvim/compare/v0.8.1...v0.8.2) (2026-05-06)


### Bug Fixes

* **context:** reference file-backed bufs with non-empty buftype ([f77904d](https://github.com/nickjvandyke/opencode.nvim/commit/f77904d53bee4618e0b1e92796db4f154739777d))

## [0.8.1](https://github.com/nickjvandyke/opencode.nvim/compare/v0.8.0...v0.8.1) (2026-05-01)


### Bug Fixes

* **server:** correctly detect and discard discovered non-servers ([#244](https://github.com/nickjvandyke/opencode.nvim/issues/244)) ([97fbb2a](https://github.com/nickjvandyke/opencode.nvim/commit/97fbb2afde37d48d4bf4f222af559f179f54a043))
* **server:** process discovery on NixOS ([#245](https://github.com/nickjvandyke/opencode.nvim/issues/245)) ([840b2fa](https://github.com/nickjvandyke/opencode.nvim/commit/840b2fa8c3c03d716a4018a736797b9c6aed046b))

## [0.8.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.7.0...v0.8.0) (2026-04-29)


### ⚠ BREAKING CHANGES

* **ask:** trigger append on space suffix instead of \n; remove snacks.input append keymap
* **prompts:** remove resolving named prompts in `prompt()`

### Features

* **ask:** trigger append on space suffix instead of \n; remove snacks.input append keymap ([ceb0371](https://github.com/nickjvandyke/opencode.nvim/commit/ceb03717b7bb2060d8d3504b8d56017035f0edcc))
* **lsp:** attach to connected server (if any) for hover ([f5a8413](https://github.com/nickjvandyke/opencode.nvim/commit/f5a841314dd5a189fe2d34630cf7d3e6386d731d))
* **prompts:** remove resolving named prompts in `prompt()` ([16e2243](https://github.com/nickjvandyke/opencode.nvim/commit/16e2243ae66aee81b397e9799cb5e272bdaa6d32))
* **server:** don't auto-select servers that don't overlap CWD ([ad48ee2](https://github.com/nickjvandyke/opencode.nvim/commit/ad48ee24c7e2f90305134ca7762ca00c639a18e3))


### Bug Fixes

* **server:** emit one process entry per (PID, port) pair ([#242](https://github.com/nickjvandyke/opencode.nvim/issues/242)) ([0e3ae21](https://github.com/nickjvandyke/opencode.nvim/commit/0e3ae21c6c4c8def63e3503b238870f1251288e4))
* **server:** poll for 5s to account for slow `opencode` startup ([4002092](https://github.com/nickjvandyke/opencode.nvim/commit/4002092d701007acbb5b8fb1a47924ea719241b0))
* **terminal:** don't override focus behavior of other terminal integrations ([b3cdd74](https://github.com/nickjvandyke/opencode.nvim/commit/b3cdd746a5ca321b6884badefa0ba22c86c3d45e))

## [0.7.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.6.0...v0.7.0) (2026-04-07)


### ⚠ BREAKING CHANGES

* **config:** remove undocumented ability to clear built-in contexts and prompts
* remove buggy `opts.clear` from `ask` and `prompt`

### Bug Fixes

* remove buggy `opts.clear` from `ask` and `prompt` ([3a0b484](https://github.com/nickjvandyke/opencode.nvim/commit/3a0b484831f9edb1aac6423b30093a03335672f2))
* **terminal:** fallback win opts for backwards-compat ([fd7b4e5](https://github.com/nickjvandyke/opencode.nvim/commit/fd7b4e5899a4ade903e8bee4305ac72c1a36f522))


### Code Refactoring

* **config:** remove undocumented ability to clear built-in contexts and prompts ([78b720d](https://github.com/nickjvandyke/opencode.nvim/commit/78b720dfa6a55c3e2d167165320adc5c0ae87471))

## [0.6.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.5.2...v0.6.0) (2026-03-29)


### Features

* diff and accept/reject `opencode` edits ([8b4ec07](https://github.com/nickjvandyke/opencode.nvim/commit/8b4ec075cbaf869bb86f1a52e78f1478ea525000))
* **edits:** allow separately disabling edit permissions ([8804ffb](https://github.com/nickjvandyke/opencode.nvim/commit/8804ffb81f9784dcd0e9af43a2068fb55282c4dd))
* **permissions:** fallback to generic permissions for edits when edits disabled ([53014bc](https://github.com/nickjvandyke/opencode.nvim/commit/53014bc40fbe529a26c6feafbe395ffe5e3acda5))
* **server:** support arbitrary port discovery ([5067c80](https://github.com/nickjvandyke/opencode.nvim/commit/5067c80ee1f37b5f8a54244e184df44944175a84))


### Bug Fixes

* **checkhealth:** check `opencode` patch version only when minor matches ([#217](https://github.com/nickjvandyke/opencode.nvim/issues/217)) ([ecd6e9b](https://github.com/nickjvandyke/opencode.nvim/commit/ecd6e9b50d732280ef63f325ec29ec206f78be71))
* **context:** use only listed buffers for `[@buffers](https://github.com/buffers)` ([#213](https://github.com/nickjvandyke/opencode.nvim/issues/213)) ([e64a4a1](https://github.com/nickjvandyke/opencode.nvim/commit/e64a4a1172401a9dffd732bf61f032d038fd947c))
* **diff:** don't close the diff after accepting/rejecting a single hunk ([c7adcfe](https://github.com/nickjvandyke/opencode.nvim/commit/c7adcfe997535add53ac094a564a15348ab0c0de))
* empty err notification when `command` server selection is cancelled ([9db5914](https://github.com/nickjvandyke/opencode.nvim/commit/9db59145730ff9b8029b3dc9c5c6e714cd5485a8))
* **permissions:** error when replying to request ([931f94b](https://github.com/nickjvandyke/opencode.nvim/commit/931f94b99a6f70af43f5f7bce897a9e127b167c0))
* **status:** handle new event types for busy and idle states, update permission event type ([3d07744](https://github.com/nickjvandyke/opencode.nvim/commit/3d07744a05cc682c6706db21d90e43e513702dc4))
* **terminal:** exclude from session ([f8c46ed](https://github.com/nickjvandyke/opencode.nvim/commit/f8c46edbc1a905f35db3c076ee6cee73eab3df65))
* **terminal:** prevent appearing in bufferline ([#214](https://github.com/nickjvandyke/opencode.nvim/issues/214)) ([4f4ff2c](https://github.com/nickjvandyke/opencode.nvim/commit/4f4ff2c2a4bd979bf8f20a90e44be1b86855cfea))

## [0.5.2](https://github.com/nickjvandyke/opencode.nvim/compare/v0.5.1...v0.5.2) (2026-03-06)


### Bug Fixes

* **server:** error correctly when no processes found on Unix ([df98bfb](https://github.com/nickjvandyke/opencode.nvim/commit/df98bfba94190ca3584f862f5f0526c6dcd016fc))
* **terminal:** rare error when exiting Neovim and killing `opencode` ([c451511](https://github.com/nickjvandyke/opencode.nvim/commit/c451511a27d1a9c05bab173c919ef882cd6f72f3))

## [0.5.1](https://github.com/nickjvandyke/opencode.nvim/compare/v0.5.0...v0.5.1) (2026-03-03)


### Bug Fixes

* **server:** sometimes returned processes without ports ([#195](https://github.com/nickjvandyke/opencode.nvim/issues/195)) ([12a7c4e](https://github.com/nickjvandyke/opencode.nvim/commit/12a7c4e5496cd6a2c38533356c37bb7f3ee6d4d7))

## [0.5.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.4.0...v0.5.0) (2026-03-02)


### ⚠ BREAKING CHANGES

* **provider:** replace providers with simpler, more maintainable server option

### Features

* **server:** allow _all_ servers (but prioritize sharing CWD still) ([6d00f30](https://github.com/nickjvandyke/opencode.nvim/commit/6d00f3094af83748f94224647f62a215bca6a920))


### Bug Fixes

* **ask:** preserve formatting in completion docs ([9048f10](https://github.com/nickjvandyke/opencode.nvim/commit/9048f10130f76a39c4b5d0ba77890ec5031bb543))
* **client:** prevent hanging when `opencode` is suspended ([#183](https://github.com/nickjvandyke/opencode.nvim/issues/183)) ([c1afcf5](https://github.com/nickjvandyke/opencode.nvim/commit/c1afcf5ab4dce992ee41108fb056522db7385dd6))
* **context:** always pick the longer of overlapping placeholders ([e4f7555](https://github.com/nickjvandyke/opencode.nvim/commit/e4f755591db3ddf7b9ff6dcb4ae469faa36926b6))
* **context:** diagnostics context error ([a4dff90](https://github.com/nickjvandyke/opencode.nvim/commit/a4dff90c1a13b0bc5fdfc750feeba4e2501f5ef5))
* **context:** remove filename space suffix when no location, use `:`, join list contexts with `, ` ([8992d0c](https://github.com/nickjvandyke/opencode.nvim/commit/8992d0c6168ad28f91b03f7dcdb98b5ebb675c32))
* **health:** error when opts.server isn't configured ([37468a4](https://github.com/nickjvandyke/opencode.nvim/commit/37468a41d87fd71b4cc6180c5811d6719442f525))
* **server:** cache connected server even when events are disabled ([6b3eed0](https://github.com/nickjvandyke/opencode.nvim/commit/6b3eed0bce4c4cff928a8ef7222a0513382adcfc))
* **server:** don't needlessly reconnect to server ([1b90ae8](https://github.com/nickjvandyke/opencode.nvim/commit/1b90ae8936245255786b7789496f7d910ab8434d))
* **server:** more reliably detect server disappearing ([67a09c8](https://github.com/nickjvandyke/opencode.nvim/commit/67a09c88ca2326c12e6ca02ffa669f716341ddf1))
* **server:** race condition that'd disconnect from newly selected server ([c72a7bf](https://github.com/nickjvandyke/opencode.nvim/commit/c72a7bf28ac13fc54e3f12a99554b2309d0da175))


### Code Refactoring

* **provider:** replace providers with simpler, more maintainable server option ([82332cf](https://github.com/nickjvandyke/opencode.nvim/commit/82332cf924458dc9b6fcaecf25f52111544a1663))

## [0.4.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.3.0...v0.4.0) (2026-02-20)


### Features

* **lsp:** add code action to explain diagnostic under cursor ([8d95230](https://github.com/nickjvandyke/opencode.nvim/commit/8d9523081e89dc1775a2ac91ae1c2922d8293bd8))
* **lsp:** add hover functionality. disable lsp by default for stability. ([7d410cc](https://github.com/nickjvandyke/opencode.nvim/commit/7d410cc2c2f4d708fc79491c9d8ab0ff46a04116))
* **lsp:** add persistent in-process LSP, and code action to fix diagnostics ([a841138](https://github.com/nickjvandyke/opencode.nvim/commit/a841138e056f337c6ee7ad0aad0cc18b36806deb))
* **lsp:** allow configuring model ([bdb59d8](https://github.com/nickjvandyke/opencode.nvim/commit/bdb59d85ab8d1f323c4596dac9efc0229ab74fec))


### Bug Fixes

* **ask:** blink.cmp error when highlighting ([0a5306e](https://github.com/nickjvandyke/opencode.nvim/commit/0a5306ecd0e3d3a9358e8a6b15b55da12d611278))
* **provider:** more reliable autocmd for calling stop on exit ([1e31bbc](https://github.com/nickjvandyke/opencode.nvim/commit/1e31bbcea06966c004eb3b41e54e1c74136227c8))
* **provider:** reliably kill orphaned `opencode` in terminal, snacks, and tmux providers ([#168](https://github.com/nickjvandyke/opencode.nvim/issues/168)) ([125c7dc](https://github.com/nickjvandyke/opencode.nvim/commit/125c7dc991996446f4529ed6aa9e58965dbb9d01))
* **tmux:** cleanly shutdown `opencode` ([#178](https://github.com/nickjvandyke/opencode.nvim/issues/178)) ([1d1b39f](https://github.com/nickjvandyke/opencode.nvim/commit/1d1b39fd0f4a3951b048be944ed2a65348aad3f8))

## [0.3.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.2.0...v0.3.0) (2026-02-18)


### Features

* **ask:** end prompt with `\n` or press `<C-CR>` to append instead of submit ([65ce845](https://github.com/nickjvandyke/opencode.nvim/commit/65ce8453a9e73fc259c6d1899b3b99778e754108))
* **ask:** send actual newline to `opencode` when used to make ask append ([7cffee3](https://github.com/nickjvandyke/opencode.nvim/commit/7cffee32e5b7ab8cfbe5a8217ae563555f973220))
* **ask:** support all completion plugins via in-process LSP :D ([55ae1e5](https://github.com/nickjvandyke/opencode.nvim/commit/55ae1e5a75d46fadf450699f7b267a0be12940f3))
* **ask:** use `<S-CR>` instead of `<C-CR>` to append - more standard ([72e85ae](https://github.com/nickjvandyke/opencode.nvim/commit/72e85ae13a37213195d35b334739de6f3bc8f4b4))
* **snacks:** add `snacks.picker` action to send items to `opencode` ([#152](https://github.com/nickjvandyke/opencode.nvim/issues/152)) ([e478fce](https://github.com/nickjvandyke/opencode.nvim/commit/e478fce4a7d05e1ee0e0aed8cb582f0501228183))


### Bug Fixes

* **ask:** locate LSP module where it can reliably be found ([5336d93](https://github.com/nickjvandyke/opencode.nvim/commit/5336d93b4895b9c25940ca5e8194291ae16e59ed))
* **server:** do not search for other servers when port is configured ([#175](https://github.com/nickjvandyke/opencode.nvim/issues/175)) ([9fa26f0](https://github.com/nickjvandyke/opencode.nvim/commit/9fa26f0146fa00801f2c0eaefb4b75f0051d7292))

## [0.2.0](https://github.com/nickjvandyke/opencode.nvim/compare/v0.1.0...v0.2.0) (2026-02-09)


### Features

* **provider:** normal mode keymaps for navigating messages ([#151](https://github.com/nickjvandyke/opencode.nvim/issues/151)) ([a847e5e](https://github.com/nickjvandyke/opencode.nvim/commit/a847e5e5a6b738ed56b30c9dbb66d161914bb27c))
* select from available `opencode` servers ([fa26e86](https://github.com/nickjvandyke/opencode.nvim/commit/fa26e865200ceb0841284c9f2e86ffbd2d353233))


### Bug Fixes

* **select:** dont error when not in a git repository ([5de2380](https://github.com/nickjvandyke/opencode.nvim/commit/5de2380a4e87d493149838eab6599cf9f4b33a3e))
