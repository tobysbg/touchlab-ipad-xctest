# TouchLab

A small SwiftUI and XCTest experiment for iPad. Three buttons in the foreground test app report their own activation. The client talks only to a local runner on the same device. The client has a German interface. No remote AI service, audio recording or account login is included.

Build the SwiftUI client with `bash tools/build-client.sh` on macOS with Xcode 27. Build the restricted runner with XcodeGen and `bash patches/build-runner.sh --build`. The latter fetches a pinned [OpenMinis/iCTRL](https://github.com/OpenMinis/iCTRL/tree/bd053710b614963fe9dfd50862b596ec791bc7f6) checkout and checks the patched tree. See the [Apache license](licenses/iCTRL-LICENSE) and [upstream notices](licenses/iCTRL-NOTICE.md). Changes include the restricted RPC interface, loopback listener, session handling, a minimal test host and the test bundle identifier.

The manual workflow uses a standard hosted runner on public repositories only. It accepts a temporary public age recipient. Never supply a private key. Both packages require local signing. Use only on a test device under your supervision. XCTest and private framework behavior can change between OS versions.

A client-only compatibility build for the existing runner is also available on main. The commit subject must be exactly `TouchLab client build <public age recipient>`. Normal commits do not run the job. No Apple signing identity is used.
