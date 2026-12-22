# 02: Test macOS notifications

**What to build:** We know if macOS shows a notification from this app while the app is closed. This Mac has no code signing certificate, so the answer is not certain. The result decides if the Reminder ticket can start as planned.

**Blocked by:** 01: Show task files as a board

**Status:** done

**Test cases:** [02-test-macos-notifications](../../.claude/test-cases/02-test-macos-notifications.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [x] A temporary build asks for permission and plans one notification
- [x] The notification shows after the app is closed, or the failure is written down with its error
- [x] When it fails, the person gets a recommendation, for example a free Apple Development certificate
- [x] The result is written in this ticket
- [x] The temporary code is removed

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Notification test

- Make a temporary build that asks for permission and plans one notification 10 seconds ahead with `UNUserNotificationCenter`.
- Install it with `./build.sh --install`, start it, allow notifications, close it, and wait.
- Write the result, the macOS version and each error in `.claude/test-cases/results/02.md`.
- When macOS refuses the notification, stop and tell the person. The first recommendation is a free Apple Development certificate in Xcode.
- Remove the temporary code. This ticket changes no product file.

## Result

Tested on 2026-12-22 with macOS 27.2.1 (26B131). The Reminder ticket can start as planned. An Apple Development certificate is not necessary.

- macOS shows a notification of the closed app, also with an ad hoc signature.
- The permission stays after a new build with a different signature.
- A click on the notification starts the closed app, and the app receives the ID of the notification.

Facts for ticket 15:

- When the permission is off, `requestAuthorization` gives `UNErrorDomain` code 1, but `add` gives no error. The app must read the authorization status, and must not use the result of `add`.
- The status became `denied` after a first start that closed 100 seconds after the question. The cause is not known. The person can turn the permission on in System Settings, Notifications, Chhok Board.
- When a second copy with the same bundle ID is open, a click can show that copy.
