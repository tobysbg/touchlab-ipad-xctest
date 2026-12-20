# TouchLab · runner test branch

Experimental XCTest test runner for iPad, based on the pinned OpenMinis/iCTRL tree and Apache 2.0 notices in licenses. Restricts the loopback interface to the built-in calculator and the local test fixture. Only a paired TouchLab test window can request its own local screen and selected test buttons without extra prompts. Each operation requires a fresh visible accessibility marker for that session and action. All other supported actions require explicit notification approval. Only use with non-sensitive data. Stopping cannot retract already delivered input. Screen masks do not guarantee privacy.

The SwiftUI three-button client on main uses the previous RPC profile and is incompatible with this test branch. This build checks the runner only. It never signs into a user account. Profile, consent behavior, stop and screen privacy need independent device testing before use.
