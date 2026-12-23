# Third-party notices

## BlueBand Map

Copyright 2026 LordierClaw. Licensed under Apache-2.0. See [license](Sources/TurnBitMotoBand/BlueBand/LICENSE).
The original sources are pinned at [f470c6208bc390f40659019fbaafc555a88468ff](https://github.com/LordierClaw/blueband-map/tree/f470c6208bc390f40659019fbaafc555a88468ff/packages/BlueBandKit).

`BlueBand/*.swift` incorporates the SPP transport, authentication, session crypto, and protobuf/RPK codecs. Modified for TurnBitMoto's app module and Apple cryptography APIs, with upstream instrumentation and unrelated commands removed. Changes are noted in the source files. The Band RPK client follows the upstream authenticated, manual-launch session flow and pins the RPK fingerprint on first use.

`Tests/TurnBitMotoBandTests/BandProtocolTests.swift` and `Tests/TurnBitMotoBandTests/BandAuthenticatorTests.swift` adapt the upstream synthetic authentication transcript, public cryptographic test vectors, and synthetic codec fixtures for XCTest and CommonCrypto.

## Freeband

`MiFitnessKeyLoader.swift` adapts the SQLite and register-list decoding from
[Freeband's KeyLoader](https://github.com/cobanov/freeband/blob/main/ios/Freeband/Band/KeyStore.swift).
TurnBitMoto validates the decoded key with its existing AuthKey type and omits
MAC addresses and raw SQLite diagnostics from the results.

MIT License

Copyright (c) 2026 Mert Cobanov

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## Swift Crypto

Linux builds use [Swift Crypto](https://github.com/apple/swift-crypto), licensed
under Apache-2.0. Its source distribution includes the BoringSSL license notices.

## Vela app

See [band/THIRD_PARTY_NOTICES.md](band/THIRD_PARTY_NOTICES.md) for BlueBand Map
and the Xiaomi Vela development tools used by the band app.
